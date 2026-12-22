//! Computer players.
//!
//! A pilot reads only what a person can see on the screen, notices other players
//! and shots a moment late, and acts only through the same buttons as a person.
//! It never reads the match's random state or where a dead player will return.

const std = @import("std");
const sim = @import("game.zig");
const sprites = @import("sprites.zig");

const W = sim.W;
const H = sim.H;
const scale = sim.scale;
const Entity = sim.Entity;
const Game = sim.Game;
const Input = sim.Input;
const Player = sim.Player;
const World = sim.World;
const WeaponId = sim.art.WeaponId;

/// Other players' movements are seen this many ticks late.
const reaction_ticks = 10;
const plan_ticks = 6;
const field_ticks = 24;
/// How far ahead a pilot rehearses its own movement.
const foresight_ticks = 60;
/// How far ahead a pilot predicts other players' movement.
const forecast_ticks = 160;
const rope_ticks = 11;
const melee_reach = 11;
/// Ticks needed to walk through one open cell, the unit of travel costs.
const walk_ticks = 13;
const max_threats = 40;

const mine_kind = 18;
const rope_kind = 10;
const health_kind = 32;
const supply_kind = 22;

/// Three weapons that cover close, medium and blocked lines of fire.
const loadouts = [_][3]WeaponId{
    .{ .mini_rockets, .shotgun, .fire_blaster },
    .{ .mini_rockets, .shotgun, .rocket_launcher },
    .{ .mini_rockets, .shotgun, .plasma_gun },
    .{ .mini_rockets, .shotgun, .blood_seeker },
    .{ .mini_rockets, .rocket_launcher, .chaingun },
};

/// Drives every player whose mode is CPU.
pub const Team = struct {
    pilots: [4]Pilot = @splat(.{}),

    pub fn init(seed: u32) Team {
        var team: Team = .{};
        for (&team.pilots, 1..) |*pilot, i| pilot.rng.state = seed +% @as(u32, @intCast(i)) *% 0x9e3779b9;

        return team;
    }

    /// Replaces the inputs of computer players and leaves the others alone.
    pub fn control(self: *Team, game: *const Game, inputs: *[4]Input) void {
        for (&self.pilots, game.modes, inputs, 0..) |*pilot, mode, *input, i| {
            if (mode == .cpu) input.* = pilot.decide(game, i);
        }
    }
};

const Spot = struct {
    x: i32 = 0,
    y: i32 = 0,

    fn of(body: anytype) Spot {
        return .{ .x = body.x >> sim.position_fraction_bits, .y = body.y >> sim.position_fraction_bits };
    }

    fn squared(a: Spot, b: Spot) i32 {
        const dx = a.x - b.x;
        const dy = a.y - b.y;

        return dx * dx + dy * dy;
    }

    fn distance(a: Spot, b: Spot) f32 {
        return @sqrt(@as(f32, @floatFromInt(a.squared(b))));
    }
};

/// Travel costs from everywhere on the map to the nearest goal, in open cells.
const Field = struct {
    const cell = 8;
    const columns = W / cell;
    const rows = H / cell;
    const count = columns * rows;
    const soil_toll = 4.0;
    const block_toll = 40.0;
    const climb = 1.4;
    const unreached = 1e9;

    toll: [count]f32 = undefined,
    cost: [count]f32 = undefined,

    const Goal = struct { spot: Spot, cost: f32 };

    fn index(spot: Spot) usize {
        const column = std.math.clamp(@divFloor(spot.x, cell), 0, columns - 1);
        const row = std.math.clamp(@divFloor(spot.y, cell), 0, rows - 1);

        return @intCast(row * columns + column);
    }

    fn center(at: usize) Spot {
        return .{
            .x = @intCast(at % columns * cell + cell / 2),
            .y = @intCast(at / columns * cell + cell / 2),
        };
    }

    /// The heights that a standing player occupies.
    const stature = [_]i32{ -7, -4, -1, 2, 5, 8 };

    fn tollAt(world: *const World, spot: Spot) f32 {
        var soil: f32 = 0;

        for (stature) |dy| switch (world.at(spot.x, spot.y + dy)) {
            World.air => {},
            World.soil => soil += 1,
            else => return block_toll,
        };

        return 1 + soil_toll * soil / stature.len;
    }

    fn build(self: *Field, world: *const World, goals: []const Goal) void {
        for (&self.toll, 0..) |*toll, i| toll.* = tollAt(world, center(i));

        var queue: [count]u16 = undefined;
        var queued: std.StaticBitSet(count) = .empty;
        var head: usize = 0;
        var length: usize = 0;
        self.cost = @splat(if (goals.len == 0) 0 else unreached);

        for (goals) |goal| {
            const at = index(goal.spot);
            if (goal.cost >= self.cost[at]) continue;

            self.cost[at] = goal.cost;
            if (queued.isSet(at)) continue;

            queue[(head + length) % count] = @intCast(at);
            queued.set(at);
            length += 1;
        }

        while (length > 0) {
            const at: usize = queue[head];
            head = (head + 1) % count;
            length -= 1;
            queued.unset(at);
            var steps = neighbors(at);

            while (steps.next()) |step| {
                // The player travels from the neighbor towards this cell.
                const slope: f32 = if (step.dy > 0) climb else 1;
                const toll = (self.toll[at] + self.toll[step.at]) / 2 * step.length * slope;
                const cost = self.cost[at] + toll;
                if (cost + 0.01 >= self.cost[step.at]) continue;

                self.cost[step.at] = cost;
                if (queued.isSet(step.at)) continue;

                queue[(head + length) % count] = @intCast(step.at);
                queued.set(step.at);
                length += 1;
            }
        }
    }

    const Step = struct { at: usize, dy: i32, length: f32 };

    const Neighbors = struct {
        column: i32,
        row: i32,
        next_index: usize = 0,

        const offsets = [_][2]i32{
            .{ -1, 0 },  .{ 1, 0 },  .{ 0, -1 }, .{ 0, 1 },
            .{ -1, -1 }, .{ 1, -1 }, .{ -1, 1 }, .{ 1, 1 },
        };

        fn next(self: *Neighbors) ?Step {
            while (self.next_index < offsets.len) {
                const offset = offsets[self.next_index];
                self.next_index += 1;
                const column = self.column + offset[0];
                const row = self.row + offset[1];
                if (column < 0 or column >= columns or row < 0 or row >= rows) continue;

                return .{
                    .at = @intCast(row * columns + column),
                    .dy = offset[1],
                    .length = if (offset[0] != 0 and offset[1] != 0) std.math.sqrt2 else 1,
                };
            }

            return null;
        }
    };

    fn neighbors(at: usize) Neighbors {
        return .{ .column = @intCast(at % columns), .row = @intCast(at / columns) };
    }

    /// Interpolates between cell centers so that small movements register.
    fn costAt(self: *const Field, spot: Spot) f32 {
        const x = std.math.clamp(spot.x - cell / 2, 0, (columns - 1) * cell - 1);
        const y = std.math.clamp(spot.y - cell / 2, 0, (rows - 1) * cell - 1);
        const corner: usize = @intCast(@divFloor(y, cell) * columns + @divFloor(x, cell));
        const fx = @as(f32, @floatFromInt(@mod(x, cell))) / cell;
        const fy = @as(f32, @floatFromInt(@mod(y, cell))) / cell;
        const top = std.math.lerp(self.cost[corner], self.cost[corner + 1], fx);
        const bottom = std.math.lerp(self.cost[corner + columns], self.cost[corner + columns + 1], fx);

        return std.math.lerp(top, bottom, fy);
    }
};

/// Terrain with the holes that a rehearsed move would dig.
const Burrow = struct {
    const radius = 11;

    world: *const World,
    holes: [2]Spot = undefined,
    count: usize = 0,

    pub fn at(self: *const Burrow, x: i32, y: i32) u8 {
        const material = self.world.at(x, y);
        if (material != World.soil) return material;

        for (self.holes[0..self.count]) |hole| {
            if (hole.squared(.{ .x = x, .y = y }) <= radius * radius) return World.air;
        }

        return material;
    }

    fn dig(self: *Burrow, spot: Spot) void {
        if (self.count == self.holes.len) return;

        self.holes[self.count] = spot;
        self.count += 1;
    }
};

const Flight = enum { moving, burst, gone };

/// Advances a projectile by one tick, with average rather than random bounces.
fn fly(shot: *Entity, world: *const World) Flight {
    const visual = &shot.visual.?;
    const spot: Spot = .of(shot.*);
    if (spot.x < 0 or spot.x >= W or spot.y < 0 or spot.y >= H) return .gone;

    const airborne = world.at(spot.x, spot.y) == World.air;

    if (!airborne) switch (visual.terrain) {
        1 => return .burst,
        2, 6 => {
            shot.vx = 0;
            shot.vy = 0;
        },
        3, 4, 5 => return .gone,
        else => {},
    };

    if (visual.bounce != 0) {
        const divisor: i32 = visual.bounce;

        if (world.at(spot.x - 1, spot.y) != 0 or world.at(spot.x + 1, spot.y) != 0) {
            shot.x -= shot.vx;
            shot.vx = @divTrunc(-shot.vx * 6, divisor);
            shot.vy = @divTrunc(shot.vy * 11, divisor);
        }

        if (world.at(spot.x, spot.y - 1) != 0 or world.at(spot.x, spot.y + 1) != 0) {
            shot.y -= shot.vy;
            shot.vx = @divTrunc(shot.vx * 11, divisor);
            shot.vy = @divTrunc(-shot.vy * 6, divisor);
        }
    }

    if (shot.life > 0) {
        shot.life -= 1;
        if (shot.life == 0) return if (visual.death == 2) .burst else .gone;
    }

    shot.glide(visual.drag, airborne);

    return .moving;
}

/// Estimates the harm done by an exploding sprite and the fragments it throws.
fn blastDamage(visual: *const sprites.Sprite, distance: f32) f32 {
    const Fragment = struct { harm: f32, reach: f32, range: f32 };
    const fragment: Fragment = switch (visual.burst_kind) {
        1 => .{ .harm = 3, .reach = 8, .range = 120 },
        20 => .{ .harm = 7, .reach = 13, .range = 45 },
        27 => .{ .harm = 12, .reach = 20, .range = 150 },
        31 => .{ .harm = 1.6, .reach = 8, .range = 45 },
        else => .{ .harm = 0, .reach = 1, .range = 0 },
    };
    const radius: f32 = @floatFromInt(visual.radius);
    var harm: f32 = if (distance < radius * 1.6) radius * 0.5 else 0;

    if (distance < fragment.range) {
        const share = if (distance <= fragment.reach) 0.7 else @min(0.7, fragment.reach / distance * 0.4);
        harm += @as(f32, @floatFromInt(visual.burst_count)) * fragment.harm * share;
    }

    return harm;
}

fn contactDamage(visual: *const sprites.Sprite) f32 {
    return @as(f32, @floatFromInt(visual.damage)) / 10.0;
}

/// The harm done by one well placed round.
fn potential(weapon: u8) f32 {
    const visual = &sprites.weapons[weapon];
    if (visual.contact == 1)
        return contactDamage(visual) * @as(f32, @floatFromInt(sim.specs[weapon].pellets));

    return blastDamage(visual, 0);
}

/// The number of rounds that a weapon can place while its target stays exposed.
fn volley(game: *const Game, loadout: sim.Loadout) f32 {
    const exposure = 45;
    const delay: f32 = @floatFromInt(game.assets.weapons[loadout.id].delay);

    return @min(@as(f32, @floatFromInt(loadout.ammo)), 1 + exposure / (delay + 1));
}

const Foe = struct {
    known: bool = false,
    health: f32 = 0,
    reloading: bool = false,
    path: [forecast_ticks]Spot = undefined,

    fn at(self: *const Foe, tick: usize) Spot {
        return self.path[@min(tick, forecast_ticks - 1)];
    }
};

/// A shot in the air, followed for as long as a pilot rehearses its movement.
const Threat = struct {
    track: [foresight_ticks]Spot,
    ticks: usize,
    harm: f32,
    touch: bool,
    bursts: bool,
    visual: sprites.Sprite,
};

const Tool = enum { none, rope, dig };

const Move = struct {
    direction: i32 = 0,
    jump: bool = false,
    tool: Tool = .none,
    aim: i16 = 0,
};

const Shot = struct {
    slot: usize,
    aim: i16,
    facing: i32,
    worth: f32,
    score: f32,
    /// Clears the way instead of attacking.
    breach: bool,
};

const Verdict = struct {
    worth: f32 = 0,
    harm: f32 = 0,
    /// Travel cost removed from the way ahead.
    cleared: f32 = 0,
};

const Pilot = struct {
    rng: sim.Rng = .{ .state = 1 },
    phase: sim.Phase = .title,
    wanted: [3]u8 = @splat(0),
    seen: [reaction_ticks][4]Player = @splat(@splat(.{ .health = 0 })),
    foes: [4]Foe = @splat(.{}),
    threats: [max_threats]Threat = undefined,
    threat_count: usize = 0,
    field: Field = .{},
    field_age: u32 = field_ticks,
    route: [16]Spot = undefined,
    route_length: usize = 0,
    /// Ticks since the current plan was made.
    age: usize = plan_ticks,
    path: [foresight_ticks]Spot = @splat(.{}),
    move: Move = .{},
    shot: ?Shot = null,
    /// Whether the current plan aims at another player.
    attacking: bool = false,
    rope_wait: u8 = 0,
    /// Where the pilot last made headway, and for how long it has not since.
    anchor: Spot = .{},
    idle_ticks: u32 = 0,
    whim_ticks: u32 = 0,

    fn decide(self: *Pilot, game: *const Game, me: usize) Input {
        defer self.phase = game.phase;

        return switch (game.phase) {
            .selection => self.chooseWeapons(game, me),
            .playing => self.play(game, me),
            else => .{},
        };
    }

    /// Works through the selection screen with the same repeating keys as a person.
    fn chooseWeapons(self: *Pilot, game: *const Game, me: usize) Input {
        if (self.phase != .selection) {
            const loadout = loadouts[self.rng.below(loadouts.len)];
            for (&self.wanted, loadout) |*wanted, id| wanted.* = @backingInt(id);
        }

        const p = &game.players[me];
        if (p.ready) return .{};

        for (p.weapons, self.wanted, 0..) |loadout, wanted, slot| {
            if (loadout.id == wanted) continue;
            if (p.slot != slot) return .{ .left = p.slot > slot, .right = p.slot < slot };

            const count: i32 = @intCast(game.assets.weapons.len);
            const ahead = @mod(@as(i32, wanted) - loadout.id, count);

            return .{ .up = ahead * 2 > count, .down = ahead * 2 <= count };
        }

        return .{ .fire = true };
    }

    fn play(self: *Pilot, game: *const Game, me: usize) Input {
        const memory = &self.seen[game.tick % reaction_ticks];
        const observed = memory.*;
        memory.* = game.players;
        const p = &game.players[me];

        if (p.health <= 0) {
            self.move = .{};
            self.shot = null;
            // Pilots take turns planning so that the work spreads across ticks.
            self.age = plan_ticks - 1 - me;
            self.field_age = field_ticks;

            return .{};
        }

        self.age += 1;
        self.field_age += 1;
        self.rope_wait -|= 1;
        self.shakeLoose(.of(p.*));
        if (self.age >= plan_ticks) self.plan(game, me, &observed);

        return self.act(game, me);
    }

    /// Tries something random for a moment after getting nowhere for a while.
    fn shakeLoose(self: *Pilot, here: Spot) void {
        const headway = 14;
        const patience = 210;
        const whim = 60;
        self.whim_ticks -|= 1;

        if (here.distance(self.anchor) > headway) {
            self.anchor = here;
            self.idle_ticks = 0;
            return;
        }

        self.idle_ticks += 1;
        if (self.idle_ticks < patience) return;

        self.idle_ticks = 0;
        self.whim_ticks = whim;
        self.move = .{
            .direction = if (self.rng.below(2) == 0) -1 else 1,
            .jump = self.rng.below(2) == 0,
            .tool = if (self.rng.below(2) == 0) .rope else .dig,
            .aim = @intCast(self.rng.below(Player.max_aim)),
        };
    }

    fn plan(self: *Pilot, game: *const Game, me: usize, observed: *const [4]Player) void {
        self.age = 0;
        self.watchFoes(game, me, observed);
        self.watchThreats(game, me);

        if (self.field_age >= field_ticks) {
            self.field_age = 0;
            self.chart(game, me);
        }

        self.followRoute(game, me);
        self.coast(game, me);
        self.findShot(game, me);
        if (self.whim_ticks == 0) self.findMove(game, me);
    }

    /// Predicts that the others keep doing what they were last seen doing.
    fn watchFoes(self: *Pilot, game: *const Game, me: usize, observed: *const [4]Player) void {
        for (&self.foes, observed, game.players, game.modes, 0..) |*foe, last, now, mode, i| {
            foe.known = mode != .off and i != me and last.health > 0 and now.health > 0;
            if (!foe.known) continue;

            foe.health = last.health;
            foe.reloading = last.reload > 0;
            var body = last;
            const keys: Input = .{
                .left = last.walking > 0 and last.facing < 0,
                .right = last.walking > 0 and last.facing > 0,
            };

            for (0..reaction_ticks + forecast_ticks) |tick| {
                body.steer(keys);
                _ = body.settle(&game.world);
                body.advance(&game.world, game.strict_collision);
                if (tick >= reaction_ticks) foe.path[tick - reaction_ticks] = .of(body);
            }
        }
    }

    fn watchThreats(self: *Pilot, game: *const Game, me: usize) void {
        const notice_ticks = reaction_ticks / 2;
        const here: Spot = .of(game.players[me]);
        self.threat_count = 0;

        for (&game.entities) |*entity| {
            if (self.threat_count == max_threats) return;
            if (!entity.active or entity.age < notice_ticks) continue;

            const visual = entity.visual orelse continue;
            if (visual.kind == sprites.cloud_kind or visual.kind == rope_kind) continue;
            if (visual.kind == mine_kind and entity.owner == me) continue;

            const bursts = visual.radius > 0;
            const touch = visual.contact == 1 or visual.contact == 2;
            if (!bursts and !touch) continue;

            const speed: f32 = @floatFromInt(@max(@abs(entity.vx), @abs(entity.vy)));
            const range = 50 + speed / scale * foresight_ticks * 1.5;
            if (here.distance(.of(entity.*)) > range) continue;

            const threat = &self.threats[self.threat_count];
            self.threat_count += 1;
            threat.* = .{
                .track = undefined,
                .ticks = foresight_ticks,
                .harm = if (visual.contact == 1) contactDamage(&visual) else blastDamage(&visual, 0),
                .touch = touch,
                .bursts = false,
                .visual = visual,
            };
            var shot = entity.*;

            for (&threat.track, 0..) |*spot, tick| {
                spot.* = .of(shot);
                const flight = fly(&shot, &game.world);
                if (flight == .moving) continue;

                threat.ticks = tick + 1;
                threat.bursts = flight == .burst;
                break;
            }
        }
    }

    /// Charts the way to other players and to supplies worth collecting.
    fn chart(self: *Pilot, game: *const Game, me: usize) void {
        const p = &game.players[me];
        var goals: [32]Field.Goal = undefined;
        var count: usize = 0;

        for (&self.foes) |*foe| {
            if (!foe.known) continue;

            // Wounded and reloading players are worth a detour.
            const vigor = foe.health / sim.max_health * 8 + @as(f32, if (foe.reloading) 0 else 4);
            goals[count] = .{ .spot = foe.at(0), .cost = 20 + vigor };
            count += 1;
        }

        for (&game.entities) |*entity| {
            if (count == goals.len) break;
            if (!entity.active) continue;

            const visual = entity.visual orelse continue;
            const cost: f32 = switch (visual.kind) {
                health_kind => if (p.health > 85) continue else p.health * 0.6,
                supply_kind => for (p.weapons) |loadout| {
                    if (loadout.id + 1 == visual.extra and loadout.clips < 2 and loadout.ammo > 0) break 25;
                } else continue,
                else => continue,
            };

            goals[count] = .{ .spot = .of(entity.*), .cost = cost };
            count += 1;
        }

        self.field.build(&game.world, goals[0..count]);
    }

    /// Lists the soil between the pilot and its goal.
    fn followRoute(self: *Pilot, game: *const Game, me: usize) void {
        self.route_length = 0;
        var at = Field.index(.of(game.players[me]));

        for (0..self.route.len) |_| {
            var best = at;
            var steps = Field.neighbors(at);

            while (steps.next()) |step| {
                if (self.field.cost[step.at] < self.field.cost[best]) best = step.at;
            }

            if (best == at) return;

            at = best;
            const spot = Field.center(at);
            const toll = Field.tollAt(&game.world, spot);
            if (toll == 1 or toll == Field.block_toll) continue;

            self.route[self.route_length] = spot;
            self.route_length += 1;
        }
    }

    /// Predicts the pilot's own path while it keeps its current direction.
    fn coast(self: *Pilot, game: *const Game, me: usize) void {
        var body = game.players[me];

        for (&self.path) |*spot| {
            body.steer(.{ .left = self.move.direction < 0, .right = self.move.direction > 0 });
            _ = body.settle(&game.world);
            body.advance(&game.world, game.strict_collision);
            spot.* = .of(body);
        }
    }

    fn whereabouts(self: *const Pilot, tick: usize) Spot {
        return self.path[@min(self.age + tick, foresight_ticks - 1)];
    }

    fn nearestFoe(self: *const Pilot, here: Spot) ?Spot {
        var nearest: ?Spot = null;

        for (&self.foes) |*foe| {
            if (!foe.known) continue;

            const spot = foe.at(self.age);
            if (nearest == null or here.squared(spot) < here.squared(nearest.?)) nearest = spot;
        }

        return nearest;
    }

    /// Adds what an explosion would do to the others and to the pilot.
    fn addBlast(
        self: *const Pilot,
        verdict: *Verdict,
        visual: *const sprites.Sprite,
        spot: Spot,
        tick: usize,
        certainty: f32,
    ) void {
        for (&self.foes) |*foe| {
            if (!foe.known) continue;

            const harm = blastDamage(visual, spot.distance(foe.at(self.age + tick)));
            verdict.worth += certainty * reward(harm, foe.health);
        }

        verdict.harm += blastDamage(visual, spot.distance(self.whereabouts(tick)));
    }

    fn reward(harm: f32, health: f32) f32 {
        const kill_bonus = 25;

        return if (harm >= health) health + kill_bonus else harm;
    }

    /// Follows one round through the air, and through soil that earlier rounds of
    /// the same magazine would clear, to judge what it would achieve.
    fn appraise(
        self: *const Pilot,
        game: *const Game,
        me: usize,
        slot: usize,
        aim: i16,
        facing: i32,
        delay: usize,
    ) Verdict {
        const p = &game.players[me];
        const loadout = p.weapons[slot];
        const spec = sim.specs[loadout.id];
        const weapon = &game.assets.weapons[loadout.id];
        const direction = Game.direction(.{ .aim = aim, .facing = facing });
        const origin = if (delay == 0) Spot.of(p.*) else self.whereabouts(delay);
        const vx: i32 = @intFromFloat(direction[0] * @as(f32, @floatFromInt(spec.speed)) / 100 * scale);
        const vy: i32 = @intFromFloat(direction[1] * @as(f32, @floatFromInt(spec.speed)) / 100 * scale);
        const visual = sprites.weapons[loadout.id];
        var shot: Entity = .{
            .visual = visual,
            .x = origin.x * scale + @divTrunc(vx * spec.muzzle_percent, 100),
            .y = origin.y * scale + @divTrunc(vy * spec.muzzle_percent, 100),
            .vx = vx,
            .vy = vy,
            .gravity = visual.gravity,
            .life = visual.life,
        };
        const spread = @as(f32, @floatFromInt(spec.spread_percent)) / 100;
        const own_ticks = 14;
        const drift = 0.12;
        const flight_limit = 320;
        const patience = 140.0;
        const pellets: f32 = @floatFromInt(spec.pellets);
        var rounds = loadout.ammo;
        var verdict: Verdict = .{};
        var tick = delay;
        var flown: f32 = @as(f32, @floatFromInt(spec.muzzle_percent)) / 100;
        var tunnel: i32 = 0;
        var emit_clock: u32 = 0;

        for (0..flight_limit) |step| {
            const spot: Spot = .of(shot);
            const sight = &shot.visual.?;
            // Aim errors grow with the spread and with the time to dodge.
            const certainty = @min(1, 8 / ((spread + drift) * flown + 1)) *
                @exp(-@as(f32, @floatFromInt(tick - delay)) / patience);

            if (sight.contact == 1 or sight.contact == 2) {
                for (&self.foes) |*foe| {
                    if (!foe.known or spot.squared(foe.at(self.age + tick)) >= 64) continue;

                    if (sight.contact == 1) {
                        const harm = contactDamage(sight) * pellets;
                        verdict.worth += certainty * reward(harm, foe.health);
                        if (loadout.id != @backingInt(WeaponId.larpa)) return verdict;
                    } else self.addBlast(&verdict, sight, spot, tick, certainty);

                    return verdict;
                }

                if (step > own_ticks and sight.kind != mine_kind and
                    spot.squared(self.whereabouts(tick)) < 81)
                {
                    verdict.harm += if (sight.contact == 1) contactDamage(sight) * pellets else blastDamage(sight, 0);
                    return verdict;
                }
            }

            if (sight.special == 1) for (&self.foes) |*foe| {
                const target = foe.at(self.age + tick);
                if (!foe.known or @abs(target.y - spot.y) >= 3 or @abs(target.x - spot.x) >= 120) continue;

                // A blood seeker beside a player turns into a level rocket.
                shot.vx = if (target.x < spot.x) -4 * scale else 4 * scale;
                shot.vy = 0;
                shot.gravity = 0;
                sight.drag = 0;
                sight.terrain = 1;
                sight.special = 0;
                break;
            };

            if (sight.emit != 0) {
                emit_clock += 1;

                if (emit_clock > sight.emit_period) {
                    emit_clock = 0;
                    self.addTrail(&verdict, sight.emit, spot, tick, certainty, step > own_ticks);
                }
            }

            tick += 1;
            flown += 1;

            if (tunnel > 0) {
                // Earlier rounds have already cleared this soil.
                if (game.world.at(spot.x, spot.y) == World.indestructible) return verdict;

                tunnel -= @intCast((@max(@abs(shot.vx), @abs(shot.vy)) >> sim.position_fraction_bits) + 1);
                shot.glide(sight.drag, true);
                continue;
            }

            switch (fly(&shot, &game.world)) {
                .moving => {},
                .gone => return verdict,
                .burst => {
                    // Explosions cut nine tenths of their radius out of the soil.
                    const cut = @divTrunc(@as(i32, visual.radius) * 9, 10);
                    if (verdict.cleared == 0) verdict.cleared = self.relief(&game.world, spot, cut);
                    self.addBlast(&verdict, sight, spot, tick, certainty);
                    const inside = spot.x >= 0 and spot.x < W and spot.y >= 0 and spot.y < H;
                    if (!inside or game.world.at(spot.x, spot.y) != World.soil or rounds <= 1) return verdict;

                    rounds -= 1;
                    tick += weapon.delay;
                    tunnel = cut;
                },
            }
        }

        return verdict;
    }

    /// Adds the harm of flames, gas, plasma and falling bullets left by a shot.
    fn addTrail(
        self: *const Pilot,
        verdict: *Verdict,
        kind: u8,
        spot: Spot,
        tick: usize,
        certainty: f32,
        armed: bool,
    ) void {
        const visual = sprites.effect(kind) orelse return;
        if (visual.contact != 1) return;

        const falls = kind == 1;
        const share = 0.5;
        const harm = contactDamage(&visual) * share;

        for (&self.foes) |*foe| {
            if (foe.known and near(spot, foe.at(self.age + tick), falls)) verdict.worth += certainty * harm;
        }

        if (armed and near(spot, self.whereabouts(tick), falls)) verdict.harm += harm;
    }

    fn near(spot: Spot, target: Spot, falls: bool) bool {
        if (!falls) return spot.squared(target) < 14 * 14;

        return @abs(spot.x - target.x) < 9 and target.y > spot.y and target.y < spot.y + 70;
    }

    /// The travel cost that a round hole would remove from the route.
    fn relief(self: *const Pilot, world: *const World, hole: Spot, radius: i32) f32 {
        var saved: f32 = 0;

        for (self.route[0..self.route_length]) |spot| {
            if (spot.squared(hole) > (radius + 8) * (radius + 8)) continue;

            var dy: i32 = -8;

            // Digging downwards gains only a few pixels at a time.
            while (dy <= 10) : (dy += 2) {
                const soil: Spot = .{ .x = spot.x, .y = spot.y + dy };
                if (soil.squared(hole) > radius * radius or world.at(soil.x, soil.y) != World.soil) continue;

                saved += Field.soil_toll / 10.0;
            }
        }

        return saved;
    }

    fn findShot(self: *Pilot, game: *const Game, me: usize) void {
        const p = &game.players[me];
        const previous = self.shot;
        const reload_patience = 40;
        self.shot = null;
        if (p.reload > reload_patience) return;

        if (self.nearestFoe(.of(p.*)) == null) {
            self.shot = self.spareRound(game, me);
            return;
        }

        for (p.weapons, 0..) |loadout, slot| {
            if (loadout.ammo == 0) continue;

            for ([_]i32{ -1, 1 }) |facing| {
                // Aim keys turn by two degrees, so only half of the angles are reachable.
                var aim: i16 = @mod(p.aim, 2);
                while (aim <= Player.max_aim) : (aim += 4) self.consider(game, me, slot, aim, facing, previous);
            }
        }

        const coarse = self.shot orelse return;
        for ([_]i16{ -2, 2 }) |nudge| {
            const aim = coarse.aim + nudge;
            if (aim < 0 or aim > Player.max_aim) continue;

            self.consider(game, me, coarse.slot, aim, coarse.facing, previous);
        }
    }

    /// Reloading needs an empty magazine, so the quiet moments between fights are
    /// the time to fire off the last rounds.
    fn spareRound(self: *const Pilot, game: *const Game, me: usize) ?Shot {
        const p = &game.players[me];

        for (p.weapons, 0..) |loadout, slot| {
            const magazine = game.assets.weapons[loadout.id].ammo;
            const reloads = loadout.clips > 0 or game.unlimited_clips;
            if (loadout.ammo == 0 or loadout.ammo * 2 > magazine or !reloads) continue;

            for ([_]i32{ p.facing, -p.facing }) |facing| {
                const verdict = self.appraise(game, me, slot, p.aim, facing, 0);
                if (verdict.harm > 1) continue;

                return .{ .slot = slot, .aim = p.aim, .facing = facing, .worth = 0, .score = 0, .breach = true };
            }
        }

        return null;
    }

    fn consider(
        self: *Pilot,
        game: *const Game,
        me: usize,
        slot: usize,
        aim: i16,
        facing: i32,
        previous: ?Shot,
    ) void {
        const p = &game.players[me];
        const loadout = p.weapons[slot];
        const weapon = &game.assets.weapons[loadout.id];
        const turning: usize = @intCast(@divTrunc(@as(i32, @intCast(@abs(aim - p.aim))), 2));
        const switching = (slot + 3 - p.slot) % 3 * 2;
        const delay = @max(turning, switching, p.cooldown, p.reload);
        const verdict = self.appraise(game, me, slot, aim, facing, delay);
        const worth = verdict.worth - price(verdict.harm, p.health);
        const haste = @exp(-@as(f32, @floatFromInt(delay)) / 45);
        const minimum = 0.28;
        const steady = 1.15;
        const pain_ticks = 10;
        const plan_window = 30.0;

        if (worth >= potential(loadout.id) * minimum) {
            var score = worth * volley(game, loadout) * haste;

            if (previous) |last| {
                if (last.slot == slot and last.facing == facing and @abs(last.aim - aim) <= 4) score *= steady;
            }

            if (self.shot == null or self.shot.?.breach or self.shot.?.score < score) {
                self.shot = .{
                    .slot = slot,
                    .aim = aim,
                    .facing = facing,
                    .worth = worth,
                    .score = score,
                    .breach = false,
                };
            }

            return;
        }

        if (verdict.cleared == 0 or (self.shot != null and !self.shot.?.breach)) return;

        // Shooting through soil pays off when it is quicker than digging, and
        // reloading afterwards counts because it leaves the pilot helpless.
        const lock: f32 = @floatFromInt(if (loadout.ammo > 1) weapon.delay else game.reloadTicks(loadout.id));
        const rounds = @min(@as(f32, @floatFromInt(loadout.ammo)), @max(1, plan_window / (lock + 1)));
        const gain = verdict.cleared * walk_ticks - lock - verdict.harm * pain_ticks;
        const profit = gain * haste * @sqrt(rounds);
        if (profit <= 0 or (self.shot != null and self.shot.?.score >= profit)) return;

        self.shot = .{
            .slot = slot,
            .aim = aim,
            .facing = facing,
            .worth = verdict.cleared,
            .score = profit,
            .breach = true,
        };
    }

    /// Weighs harm to the pilot itself, above all when it would be fatal.
    fn price(harm: f32, health: f32) f32 {
        const caution = 1.3;
        const suicide = 80;

        return harm * caution + @as(f32, if (harm * 1.2 >= health) suicide else 0);
    }

    /// The distance to keep from the target, in open cells.
    fn comfort(self: *const Pilot, game: *const Game, me: usize) f32 {
        const p = &game.players[me];
        const retreat = 45;
        if (p.reload > 60) return retreat;

        const shot = self.shot orelse return 20;
        if (shot.breach) return 20;

        // The target itself starts with a cost that reflects its strength.
        return 28 + @as(f32, switch (@as(WeaponId, @fromBackingInt(p.weapons[shot.slot].id))) {
            .flame_thrower => 3,
            .super_shotgun, .shotgun => 5,
            .spikeball_shooter, .chaingun => 9,
            else => 12,
        });
    }

    fn findMove(self: *Pilot, game: *const Game, me: usize) void {
        const p = &game.players[me];
        const comfortable = self.comfort(game, me);
        var best: f32 = -std.math.inf(f32);
        var path: [foresight_ticks]Spot = undefined;
        var choices: [48]Move = undefined;
        var count: usize = 0;

        for ([_]i32{ 0, -1, 1 }) |direction| {
            for ([_]bool{ false, true }) |jump| {
                choices[count] = .{ .direction = direction, .jump = jump };
                count += 1;
            }

            if (p.reload > plan_ticks) continue;

            for ([_]i16{ 0, 20, 40, 60, 80 }) |aim| {
                choices[count] = .{ .direction = direction, .tool = .rope, .aim = aim };
                count += 1;
            }

            for ([_]i16{ 20, 55, 90, 130 }) |aim| {
                choices[count] = .{ .direction = direction, .tool = .dig, .aim = aim };
                count += 1;
            }
        }

        const previous = self.move;
        // Turning the aim takes several plans, so changing course has to pay off.
        const resolve = 1.2;
        const shooting = if (self.shot) |shot| !shot.breach and self.attacking else false;
        self.attacking = false;

        for (choices[0..count]) |move| {
            var score = self.rehearse(game, me, move, comfortable, &path);

            if (self.shot) |shot| {
                const distraction: f32 = if (shot.breach) @min(6, shot.score / walk_ticks) else 2.5;
                if (move.tool != .none) score -= distraction + @as(f32, if (shooting) resolve else 0);
                if (move.direction == -shot.facing) score -= if (shot.breach) 0.1 else 0.6;
            }

            if (std.meta.eql(move, previous)) score += if (move.tool == .none) 0.3 else resolve;
            if (score <= best) continue;

            best = score;
            self.move = move;
            self.path = path;
        }

        if (self.shot) |shot| self.attacking = !shot.breach and self.move.tool == .none;
    }

    /// Plays one move through the match's own physics and scores where it leads.
    fn rehearse(
        self: *const Pilot,
        game: *const Game,
        me: usize,
        move: Move,
        comfortable: f32,
        path: *[foresight_ticks]Spot,
    ) f32 {
        const Hook = struct { spot: Spot, tick: usize };
        const dread = 0.25;
        var body = game.players[me];
        var burrow: Burrow = .{ .world = &game.world };
        var hooks: [8]Hook = undefined;
        var hook_count: usize = 0;
        var rope_wait = self.rope_wait;
        var hurt: f32 = 0;
        var spent: std.StaticBitSet(max_threats) = .empty;

        for (&game.entities) |*entity| {
            if (!entity.active or entity.owner != me or hook_count == hooks.len) continue;

            const visual = entity.visual orelse continue;
            if (visual.kind != rope_kind) continue;

            if (castHook(game, entity.*)) |hook| {
                hooks[hook_count] = .{ .spot = hook.spot, .tick = hook.tick };
                hook_count += 1;
            }
        }

        for (path, 0..) |*spot, tick| {
            var keys: Input = .{ .left = move.direction < 0, .right = move.direction > 0 };
            if (move.tool != .none) turn(&keys, body.aim, move.aim);
            body.steer(keys);
            if (move.jump and body.grounded) body.vy = Player.jump_velocity;
            const ready = move.tool != .none and body.reload == 0 and aligned(body.aim, move.aim);
            rope_wait -|= 1;

            if (ready and move.tool == .rope and rope_wait == 0) {
                rope_wait = rope_ticks;

                if (hook_count < hooks.len) if (castHook(game, ropeFrom(body))) |hook| {
                    hooks[hook_count] = .{ .spot = hook.spot, .tick = tick + hook.tick };
                    hook_count += 1;
                };
            }

            if (ready and move.tool == .dig and body.cooldown == 0) {
                const direction = Game.direction(body);
                const at: Spot = .of(body);
                burrow.dig(.{
                    .x = at.x + @as(i32, @intFromFloat(direction[0] * 3)),
                    .y = at.y + @as(i32, @intFromFloat(direction[1] * 4)) + 1,
                });
                body.vx = body.facing * Player.dig_velocity;
                body.walking = 1;
                body.cooldown = Player.dig_ticks;
            }

            for (hooks[0..hook_count]) |hook| {
                if (hook.tick != tick) continue;

                body.vx = @divTrunc(body.vx + @divTrunc(hook.spot.x * scale - body.x, 50), 2);
                body.vy = @divTrunc(body.vy + @divTrunc(hook.spot.y * scale - body.y, 50), 2);
            }

            body.cooldown -|= 1;
            body.reload -|= 1;
            _ = body.settle(&burrow);
            body.advance(&burrow, game.strict_collision);
            spot.* = .of(body);

            for (self.threats[0..self.threat_count], 0..) |*threat, i| {
                if (tick >= threat.ticks or spent.isSet(i)) continue;

                const at = threat.track[tick];

                if (threat.touch and at.squared(spot.*) < 100) {
                    hurt += threat.harm;
                    spent.set(i);
                } else if (threat.bursts and tick + 1 == threat.ticks) {
                    hurt += blastDamage(&threat.visual, at.distance(spot.*));
                }
            }
        }

        const midway = @abs(self.field.costAt(path[foresight_ticks / 2]) - comfortable);
        const finally = @abs(self.field.costAt(path[foresight_ticks - 1]) - comfortable);

        var saved: f32 = 0;
        for (burrow.holes[0..burrow.count]) |hole| saved += self.relief(&game.world, hole, Burrow.radius);

        return -0.35 * midway - 0.65 * finally + saved - dread * hurt;
    }

    const Landing = struct { spot: Spot, tick: usize };

    fn ropeFrom(p: Player) Entity {
        const direction = Game.direction(p);
        const vx = @as(i32, @intFromFloat(direction[0] * scale)) * 3;
        const vy = @as(i32, @intFromFloat(direction[1] * scale)) * 3;

        return .{
            .visual = sprites.effect_10,
            .x = p.x + vx * 3,
            .y = p.y + vy * 3,
            .vx = vx,
            .vy = vy,
        };
    }

    fn castHook(game: *const Game, rope: Entity) ?Landing {
        var hook = rope;

        for (0..foresight_ticks) |tick| {
            const spot: Spot = .of(hook);
            if (spot.x < 0 or spot.x >= W or spot.y < 0 or spot.y >= H) return null;
            if (game.world.at(spot.x, spot.y) != World.air) return .{ .spot = spot, .tick = tick };

            hook.glide(sprites.effect_10.drag, true);
        }

        return null;
    }

    fn aligned(aim: i16, wanted: i16) bool {
        return @abs(aim - wanted) < 2;
    }

    fn turn(keys: *Input, aim: i16, wanted: i16) void {
        if (aligned(aim, wanted)) return;

        keys.up = wanted < aim;
        keys.down = wanted > aim;
    }

    fn face(keys: *Input, facing: i32) void {
        keys.left = facing < 0;
        keys.right = facing > 0;
    }

    fn act(self: *Pilot, game: *const Game, me: usize) Input {
        const p = &game.players[me];
        const last = &game.previous[me];
        const ready = p.reload == 0;
        var keys: Input = .{
            .left = self.move.direction < 0,
            .right = self.move.direction > 0,
            .jump = self.move.jump and p.grounded and !last.jump,
        };
        const tool = self.move.tool;
        const foe = self.nearestFoe(.of(p.*));

        if (foe) |spot| {
            const outgunned = if (self.shot) |shot| shot.breach or shot.worth < 30 else true;

            if (ready and p.cooldown == 0 and outgunned and spot.distance(.of(p.*)) < melee_reach) {
                keys.dig = true;
                return keys;
            }
        }

        // A tool that the plan prefers over an open shot borrows the aim.
        if (tool != .none) {
            turn(&keys, p.aim, self.move.aim);

            if (ready and aligned(p.aim, self.move.aim)) switch (tool) {
                .rope => if (self.rope_wait == 0 and !last.grapple) {
                    keys.grapple = true;
                    self.rope_wait = rope_ticks;
                },
                .dig => keys.dig = p.cooldown == 0,
                .none => unreachable,
            };

            return keys;
        }

        if (self.shot) |shot| {
            turn(&keys, p.aim, shot.aim);

            if (p.slot != shot.slot) {
                keys.change_gun = !last.change_gun;
            } else if (ready and p.cooldown == 0 and self.trigger(game, me, shot, keys)) {
                keys.fire = true;
                face(&keys, shot.facing);
                if (!shot.breach) self.idle_ticks = 0;
            }

            return keys;
        }

        // Track the nearest player so that an opening finds the gun ready.
        if (foe) |spot| turn(&keys, p.aim, aimAt(.of(p.*), spot));

        return keys;
    }

    /// Decides whether the current aim is good enough to fire on this tick.
    fn trigger(self: *const Pilot, game: *const Game, me: usize, shot: Shot, keys: Input) bool {
        const p = &game.players[me];
        const settled = 0.8;
        // The aim keys take effect before the shot leaves the barrel.
        var body = p.*;
        body.steer(keys);
        const verdict = self.appraise(game, me, shot.slot, body.aim, shot.facing, 0);

        if (shot.breach) return verdict.harm < 5 and verdict.cleared >= shot.worth * settled;

        return verdict.worth - price(verdict.harm, p.health) >= shot.worth * settled;
    }

    fn aimAt(from: Spot, to: Spot) i16 {
        const dx: f32 = @floatFromInt(@abs(to.x - from.x));
        const dy: f32 = @floatFromInt(to.y - from.y);
        const degrees = std.math.radiansToDegrees(std.math.atan2(dx, -dy));

        return @intFromFloat(std.math.clamp(degrees, 0, Player.max_aim));
    }
};
