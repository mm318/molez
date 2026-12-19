//! Platform-independent Molez simulation. Known original constants are cited in
//! doc/PORTING.md; unrecovered special-weapon behavior is a port implementation.
const std = @import("std");
pub const art = @import("assets.zig");
pub const W = art.width;
pub const H = art.height;
pub const scale: i32 = 1024;
pub const tick_rate: u32 = 70;
pub const pool_size = 400;

pub const Phase = enum { title, menu, selection, playing, paused, results, help };
pub const Input = struct {
    left: bool = false,
    right: bool = false,
    up: bool = false,
    down: bool = false,
    jump: bool = false,
    fire: bool = false,
    modifier: bool = false,
    dig: bool = false,
};
pub const Sound = struct { id: usize, x: i32, volume: f32 = 0.6 };
pub const Rng = struct {
    state: u32,
    pub fn next(self: *Rng) u32 {
        var n = self.state;
        n ^= n << 13;
        n ^= n >> 17;
        n ^= n << 5;
        self.state = n;
        return n;
    }
    pub fn below(self: *Rng, n: u32) u32 {
        return if (n == 0) 0 else self.next() % n;
    }
    pub fn range(self: *Rng, lo: i32, hi: i32) i32 {
        return lo + @as(i32, @intCast(self.below(@intCast(hi - lo))));
    }
};

pub const World = struct {
    material: [art.pixels]u8,
    foreground: [art.pixels]u8,
    background: [art.pixels]u8,

    pub fn at(self: *const World, x: i32, y: i32) u8 {
        if (x < 0 or x >= W or y < 0 or y >= H) return 2;
        return self.material[@intCast(y * W + x)];
    }
    pub fn carve(self: *World, x: i32, y: i32, radius: i32) usize {
        var count: usize = 0;
        var yy = @max(1, y - radius);
        while (yy < @min(H - 1, y + radius + 1)) : (yy += 1) {
            var xx = @max(1, x - radius);
            while (xx < @min(W - 1, x + radius + 1)) : (xx += 1) {
                const dx = xx - x;
                const dy = yy - y;
                const index: usize = @intCast(yy * W + xx);
                if (dx * dx + dy * dy <= radius * radius and self.material[index] == 1) {
                    self.material[index] = 0;
                    count += 1;
                }
            }
        }
        return count;
    }
    fn stamp(self: *World, bytes: []const u8, x: i32, y: i32, material: u8) void {
        for (bytes, 0..) |pixel, i| {
            if (pixel == 0) continue;
            const xx = x + @as(i32, @intCast(i % 70));
            const yy = y + @as(i32, @intCast(i / 70));
            if (xx < 2 or xx >= W - 2 or yy < 2 or yy >= H - 2) continue;
            const index: usize = @intCast(yy * W + xx);
            self.foreground[index] = pixel;
            if (self.material[index] != 2) self.material[index] = material;
        }
    }
    pub fn generate(self: *World, scene: art.Scene, rng: *Rng) void {
        var tiles: [20]usize = undefined;
        for (&tiles) |*tile| tile.* = rng.below(@intCast(scene.soils));
        for (&self.material, &self.foreground, &self.background, 0..) |*m, *fg, *bg, i| {
            const x = i % W;
            const y = i / W;
            const tile = scene.soil(tiles[(y / 128) * 5 + x / 128]);
            fg.* = tile[(y % 128) * 128 + x % 128];
            bg.* = scene.background()[(y % 128) * 128 + x % 128];
            m.* = if (x < 2 or x >= W - 2 or y < 2 or y >= H - 2) 2 else 1;
        }
        var caves: usize = 0;
        while (caves < 26) : (caves += 1) {
            _ = self.carve(rng.range(20, W - 20), rng.range(20, H - 20), rng.range(9, 37));
        }
        for (0..scene.objects * 2) |_| self.stamp(scene.object(rng.below(@intCast(scene.objects)), false), rng.range(2, W - 72), rng.range(2, H - 52), 1);
        for (0..scene.blocks * 2) |_| self.stamp(scene.object(rng.below(@intCast(scene.blocks)), true), rng.range(2, W - 72), rng.range(2, H - 52), 2);
    }
};

pub const Loadout = struct { id: u8, ammo: u16, clips: u16, reload_left: u16 = 0 };
pub const Player = struct {
    x: i32 = 0,
    y: i32 = 0,
    vx: i32 = 0,
    vy: i32 = 0,
    health: f32 = 100,
    aim: i16 = 67,
    facing: i32 = 1,
    slot: usize = 0,
    weapons: [3]Loadout = undefined,
    cooldown: u16 = 0,
    reload: u16 = 0,
    respawn: u16 = 0,
    deaths: u16 = 0,
    kills: i16 = 0,
    animation: u32 = 0,
    grounded: bool = false,
    ready: bool = false,
    rope: bool = false,
    anchor_x: i32 = 0,
    anchor_y: i32 = 0,

    pub fn px(self: Player) i32 {
        return self.x >> 10;
    }
    pub fn py(self: Player) i32 {
        return self.y >> 10;
    }
};

pub const Style = enum { shot, blood, debris, spark, smoke, fire, gas, blast, pickup };
pub const Entity = struct {
    active: bool = false,
    style: Style = .shot,
    weapon: u8 = 0,
    owner: usize = 0,
    x: i32 = 0,
    y: i32 = 0,
    vx: i32 = 0,
    vy: i32 = 0,
    life: u16 = 0,
    age: u16 = 0,
    color: u8 = 20,
    damage: f32 = 0,
    radius: i32 = 0,
    gravity: i32 = 0,
    bounce: bool = false,
    drag: bool = false,
};

pub const WeaponSpec = struct {
    speed: i32,
    pellets: u8 = 1,
    spread: f32 = 0,
    damage: f32,
    radius: i32 = 0,
    life: u16 = 200,
    gravity: i32 = 0,
    bounce: bool = false,
    color: u8 = 25,
    sound: usize,
};

// Speed and pellet counts follow the dispatch at 0x15848. Damage, fuses and
// special behavior are explicit port choices pending complete original traces.
pub const specs = [17]WeaponSpec{
    .{ .speed = 280, .damage = 8, .spread = 0.035, .sound = 6 },
    .{ .speed = 280, .pellets = 9, .spread = 0.18, .damage = 5, .sound = 5 },
    .{ .speed = 310, .damage = 30, .radius = 15, .life = 220, .color = 40, .sound = 29 },
    .{ .speed = 200, .damage = 120, .radius = 68, .life = 210, .gravity = 18, .bounce = true, .sound = 9 },
    .{ .speed = 500, .damage = 43, .radius = 24, .sound = 8, .color = 45 },
    .{ .speed = 200, .damage = 44, .radius = 25, .life = 150, .gravity = 20, .bounce = true, .sound = 30 },
    .{ .speed = 300, .damage = 24, .radius = 18, .life = 105, .gravity = 15, .bounce = true, .sound = 23 },
    .{ .speed = 180, .damage = 45, .radius = 27, .life = 1800, .gravity = 20, .bounce = true, .sound = 9 },
    .{ .speed = 300, .damage = 32, .radius = 22, .life = 170, .sound = 24, .color = 54 },
    .{ .speed = 600, .damage = 70, .sound = 25, .color = 30 },
    .{ .speed = 500, .damage = 24, .radius = 15, .sound = 8, .color = 45 },
    .{ .speed = 200, .damage = 0, .radius = 25, .life = 130, .gravity = 20, .bounce = true, .sound = 9, .color = 100 },
    .{ .speed = 280, .pellets = 24, .spread = 0.28, .damage = 4.5, .sound = 31 },
    .{ .speed = 250, .damage = 2, .life = 38, .spread = 0.14, .sound = 34, .color = 52 },
    .{ .speed = 200, .damage = 48, .radius = 21, .life = 180, .sound = 35, .color = 87 },
    .{ .speed = 240, .pellets = 6, .spread = 0.5, .damage = 15, .radius = 9, .life = 250, .gravity = 20, .bounce = true, .sound = 9 },
    .{ .speed = 200, .damage = 12, .radius = 18, .life = 130, .gravity = 20, .bounce = true, .sound = 9, .color = 52 },
};

pub const Game = struct {
    assets: *const art.Assets,
    phase: Phase = .title,
    scene_index: usize = 0,
    enabled: [4]bool = .{ true, true, false, false },
    players: [4]Player = .{ .{}, .{}, .{}, .{} },
    world: World = undefined,
    entities: [pool_size]Entity = @splat(.{}),
    rng: Rng = .{ .state = 0x4d4f4c45 },
    tick: u32 = 0,
    previous: [4]Input = @splat(.{}),
    sounds: [64]Sound = undefined,
    sound_count: usize = 0,
    menu_index: usize = 0,
    lives: u16 = 12,
    music: bool = true,
    unlimited_clips: bool = false,
    winner: usize = 0,
    requested_quit: bool = false,
    selection_repeat: [4]u8 = @splat(0),

    pub fn init(assets: *const art.Assets) Game {
        var self: Game = .{ .assets = assets };
        self.generate();
        self.resetLoadouts();
        return self;
    }
    pub fn sound(self: *Game, id: usize, x: i32) void {
        if (self.sound_count < self.sounds.len) {
            self.sounds[self.sound_count] = .{ .id = id, .x = x };
            self.sound_count += 1;
        }
    }
    pub fn generate(self: *Game) void {
        self.world.generate(self.assets.scenes[self.scene_index], &self.rng);
        @memset(&self.entities, .{});
    }
    fn resetLoadouts(self: *Game) void {
        for (&self.players) |*p| {
            p.slot = 0;
            p.ready = false;
            for (&p.weapons) |*slot| {
                const id = self.rng.below(17);
                slot.* = .{ .id = @intCast(id), .ammo = self.assets.weapons[id].ammo, .clips = self.assets.weapons[id].clips };
            }
        }
    }
    pub fn selectWeapons(self: *Game) void {
        self.phase = .selection;
        self.resetLoadouts();
        self.previous = @splat(.{});
    }
    pub fn startMatch(self: *Game) void {
        self.phase = .playing;
        self.tick = 0;
        @memset(&self.entities, .{});
        for (&self.players, 0..) |*p, i| {
            p.deaths = 0;
            p.kills = 0;
            self.respawnPlayer(i);
        }
        self.previous = @splat(.{});
        self.sound(26, 320);
    }
    pub fn respawnPlayer(self: *Game, index: usize) void {
        const p = &self.players[index];
        var x: i32 = 0;
        var y: i32 = 0;
        for (0..80) |_| {
            x = self.rng.range(28, W - 28);
            y = self.rng.range(30, H - 35);
            if (self.world.at(x, y) != 2 and self.world.at(x - 10, y) != 2 and self.world.at(x + 10, y) != 2) break;
        }
        _ = self.world.carve(x, y, 17);
        p.x = x * scale;
        p.y = y * scale;
        p.vx = 0;
        p.vy = 0;
        p.health = 100;
        p.rope = false;
        p.respawn = 0;
        p.cooldown = 0;
        p.reload = 0;
        p.aim = 67;
        for (&p.weapons) |*slot| {
            slot.ammo = self.assets.weapons[slot.id].ammo;
            slot.clips = self.assets.weapons[slot.id].clips;
            slot.reload_left = 0;
        }
        self.sound(10, x);
    }
    pub fn back(self: *Game) void {
        self.phase = switch (self.phase) {
            .title => .menu,
            .menu => .title,
            .selection, .results, .help => .menu,
            .playing => .paused,
            .paused => .playing,
        };
        self.previous = @splat(.{});
    }
    pub fn navigate(self: *Game, delta: i32) void {
        if (self.phase == .menu or self.phase == .paused) {
            const size: i32 = if (self.phase == .paused) 3 else 12;
            self.menu_index = @intCast(@mod(@as(i32, @intCast(self.menu_index)) + delta, size));
            self.sound(16, 320);
        }
    }
    pub fn activate(self: *Game) void {
        switch (self.phase) {
            .title => self.phase = .menu,
            .menu => switch (self.menu_index) {
                0 => self.selectWeapons(),
                1 => self.generate(),
                2 => {
                    self.scene_index = (self.scene_index + 1) % self.assets.scenes.len;
                    self.generate();
                },
                3...6 => {
                    const i = self.menu_index - 3;
                    self.enabled[i] = !self.enabled[i];
                    if (std.mem.count(bool, &self.enabled, &.{true}) == 0) self.enabled[i] = true;
                },
                7 => self.lives = if (self.lives == 12) 5 else if (self.lives == 5) 1 else 12,
                8 => self.unlimited_clips = !self.unlimited_clips,
                9 => self.music = !self.music,
                10 => self.phase = .help,
                11 => self.requested_quit = true,
                else => {},
            },
            .paused => switch (self.menu_index % 3) {
                0 => self.phase = .playing,
                1 => {
                    self.phase = .menu;
                    self.menu_index = 0;
                },
                2 => self.requested_quit = true,
                else => unreachable,
            },
            .selection => {
                for (&self.players) |*p| p.ready = true;
                self.startMatch();
            },
            .results, .help => self.phase = .menu,
            .playing => {},
        }
        self.sound(15, 320);
    }

    pub fn update(self: *Game, inputs: [4]Input) void {
        defer self.previous = inputs;
        self.tick +%= 1;
        if (self.phase == .selection) {
            var all = true;
            for (&self.players, inputs, self.previous, self.enabled, 0..) |*p, input, prev, enabled, i| {
                if (!enabled) continue;
                if (input.fire and !prev.fire) p.ready = !p.ready;
                if (!p.ready) {
                    if (input.up and !prev.up) p.slot = (p.slot + 2) % 3;
                    if (input.down and !prev.down) p.slot = (p.slot + 1) % 3;
                    if (self.selection_repeat[i] > 0) self.selection_repeat[i] -= 1;
                    if (self.selection_repeat[i] == 0 and (input.left or input.right)) {
                        const delta: i32 = if (input.right) 1 else -1;
                        p.weapons[p.slot].id = @intCast(@mod(@as(i32, p.weapons[p.slot].id) + delta, 17));
                        const w = self.assets.weapons[p.weapons[p.slot].id];
                        p.weapons[p.slot].ammo = w.ammo;
                        p.weapons[p.slot].clips = w.clips;
                        self.selection_repeat[i] = 10;
                        self.sound(15, 320);
                    }
                }
                all = all and p.ready;
            }
            if (all) self.startMatch();
            return;
        }
        if (self.phase != .playing) return;
        for (&self.players, inputs, self.previous, self.enabled, 0..) |*p, input, prev, enabled, i| {
            if (!enabled) continue;
            if (p.cooldown > 0) p.cooldown -= 1;
            for (&p.weapons) |*slot| {
                if (slot.reload_left > 0) {
                    slot.reload_left -= 1;
                    if (slot.reload_left == 0) {
                        slot.ammo = self.assets.weapons[slot.id].ammo;
                        self.sound(22, p.px());
                    }
                }
            }
            p.reload = p.weapons[p.slot].reload_left;
            if (p.health <= 0) {
                if (p.respawn > 0) p.respawn -= 1;
                if (p.respawn == 0 and p.deaths < self.lives) self.respawnPlayer(i);
                continue;
            }
            if (input.modifier) {
                if ((input.left and !prev.left) or (input.right and !prev.right)) {
                    p.slot = (p.slot + @as(usize, if (input.right) 1 else 2)) % 3;
                    p.reload = p.weapons[p.slot].reload_left;
                }
                if (input.jump and !prev.jump) self.toggleRope(i);
            } else {
                if (input.up) p.aim = @min(134, p.aim + 2);
                if (input.down) p.aim = @max(0, p.aim - 2);
                if (input.right) {
                    p.vx = @min(600, p.vx + 40);
                    p.facing = 1;
                }
                if (input.left) {
                    p.vx = @max(-600, p.vx - 40);
                    p.facing = -1;
                }
                if (input.jump and !prev.jump and p.grounded) {
                    p.vy = -800;
                    self.sound(16, p.px());
                }
                if (input.fire) self.fire(i);
            }
            if (input.dig or (input.fire and input.modifier)) {
                if (p.cooldown == 0) {
                    _ = self.world.carve(p.px() + p.facing * 11, p.py() + 2, 11);
                    p.cooldown = 15;
                    self.sound(32, p.px());
                }
            }
            if (p.rope) {
                p.vx += @divTrunc(p.anchor_x * scale - p.x, 130);
                p.vy += @divTrunc(p.anchor_y * scale - p.y, 130);
                p.vx = std.math.clamp(p.vx, -2100, 2100);
                p.vy = std.math.clamp(p.vy, -2100, 2100);
            }
            self.movePlayer(i, input.left or input.right);
        }
        self.updateEntities();
        var contestants: usize = 0;
        for (self.players, self.enabled, 0..) |p, enabled, i| {
            if (enabled and p.deaths < self.lives) {
                contestants += 1;
                self.winner = i;
            }
        }
        if (contestants < 2 and std.mem.count(bool, &self.enabled, &.{true}) > 1) self.phase = .results;
    }
    fn movePlayer(self: *Game, i: usize, moving: bool) void {
        const p = &self.players[i];
        const x = p.px();
        const y = p.py();
        p.grounded = self.world.at(x - 3, y + 11) != 0 or self.world.at(x + 3, y + 11) != 0;
        if (p.grounded and p.vy > 0) p.vy = 0;
        if (!p.grounded) p.vy = @min(2048, p.vy + 20);
        if (!moving and p.grounded) p.vx = @intFromFloat(@as(f64, @floatFromInt(p.vx)) / 1.12);
        if (p.vy < 0 and self.world.at(x, y - 8) != 0) {
            p.vy = 0;
            p.vx = @divTrunc(p.vx, 2);
        }
        const nx = (p.x + p.vx) >> 10;
        const side = nx + @as(i32, if (p.vx < 0) -5 else 5);
        var blocked = false;
        var yy = y - 6;
        while (yy < y + 9) : (yy += 1) if (self.world.at(side, yy) != 0) {
            blocked = true;
            break;
        };
        if (!blocked) p.x += p.vx else if (self.world.at(side, y - 1) == 0 and self.world.at(side, y + 6) == 0) {
            p.y -= scale;
            p.x += p.vx;
        } else {
            p.vx = 0;
        }
        p.y += p.vy;
        p.x = std.math.clamp(p.x, 6 * scale, 634 * scale);
        p.y = std.math.clamp(p.y, 9 * scale, 392 * scale);
        p.animation +%= if (moving) 1 else 0;
    }
    pub fn direction(p: Player) [2]f32 {
        const angle = (@as(f32, @floatFromInt(p.aim)) - 67) * std.math.pi / 134.0;
        return .{ @cos(angle) * @as(f32, @floatFromInt(p.facing)), -@sin(angle) };
    }
    fn toggleRope(self: *Game, i: usize) void {
        const p = &self.players[i];
        if (p.rope) {
            p.rope = false;
            return;
        }
        const d = direction(p.*);
        for (12..300) |distance| {
            const f: f32 = @floatFromInt(distance);
            const x = p.px() + @as(i32, @intFromFloat(d[0] * f));
            const y = p.py() + @as(i32, @intFromFloat(d[1] * f));
            if (self.world.at(x, y) != 0) {
                p.rope = true;
                p.anchor_x = x;
                p.anchor_y = y;
                self.sound(7, x);
                break;
            }
        }
    }
    pub fn fire(self: *Game, i: usize) void {
        const p = &self.players[i];
        if (p.cooldown != 0 or p.reload != 0 or p.health <= 0) return;
        const slot = &p.weapons[p.slot];
        const w = self.assets.weapons[slot.id];
        if (slot.ammo == 0) {
            self.beginReload(i);
            return;
        }
        slot.ammo -= 1;
        p.cooldown = w.delay;
        const spec = specs[slot.id];
        const dir = direction(p.*);
        const angle = std.math.atan2(dir[1], dir[0]);
        for (0..spec.pellets) |_| {
            const jitter = @as(f32, @floatFromInt(self.rng.range(-1000, 1001))) / 1000 * spec.spread;
            const dx = @cos(angle + jitter);
            const dy = @sin(angle + jitter);
            const speed: f32 = @as(f32, @floatFromInt(spec.speed)) * 10.24;
            _ = self.spawn(.{ .active = true, .weapon = slot.id, .owner = i, .x = p.x + @as(i32, @intFromFloat(dx * 11 * scale)), .y = p.y + @as(i32, @intFromFloat(dy * 11 * scale)), .vx = @intFromFloat(dx * speed), .vy = @intFromFloat(dy * speed), .life = spec.life, .color = spec.color, .damage = spec.damage, .radius = spec.radius, .gravity = spec.gravity, .bounce = spec.bounce });
        }
        self.sound(spec.sound, p.px());
        if (slot.ammo == 0) self.beginReload(i);
    }
    pub fn beginReload(self: *Game, i: usize) void {
        const p = &self.players[i];
        const slot = &p.weapons[p.slot];
        if (slot.reload_left != 0 or (slot.clips == 0 and !self.unlimited_clips)) return;
        if (!self.unlimited_clips) slot.clips -= 1;
        p.reload = self.assets.weapons[slot.id].reload;
        slot.reload_left = p.reload;
        self.sound(21, p.px());
    }
    pub fn spawn(self: *Game, entity: Entity) bool {
        for (&self.entities) |*slot| if (!slot.active) {
            slot.* = entity;
            return true;
        };
        return false;
    }
    pub fn hurt(self: *Game, index: usize, amount: f32, owner: usize) void {
        const p = &self.players[index];
        if (p.health <= 0 or !self.enabled[index]) return;
        p.health -= amount;
        const count: usize = @intFromFloat(@min(22, amount));
        for (0..count) |_| _ = self.spawn(.{ .active = true, .style = .blood, .owner = owner, .x = p.x, .y = p.y, .vx = self.rng.range(-1100, 1100), .vy = self.rng.range(-1000, 200), .life = 160, .color = @intCast(self.rng.range(32, 42)), .gravity = 20 });
        if (p.health <= 0) {
            p.health = 0;
            p.deaths += 1;
            p.respawn = 200;
            p.rope = false;
            if (index != owner) self.players[owner].kills += 1 else p.kills -= 1;
            self.sound(11 + self.rng.below(3), p.px());
        } else self.sound(18 + self.rng.below(3), p.px());
    }
    pub fn explode(self: *Game, entity: Entity) void {
        const x = entity.x >> 10;
        const y = entity.y >> 10;
        if (entity.weapon == 11 or entity.weapon == 16) {
            for (0..28) |_| _ = self.spawn(.{ .active = true, .style = if (entity.weapon == 11) .gas else .fire, .weapon = entity.weapon, .owner = entity.owner, .x = entity.x, .y = entity.y, .vx = self.rng.range(-450, 451), .vy = self.rng.range(-500, 100), .life = @intCast(self.rng.range(100, 250)), .color = if (entity.weapon == 11) 102 else 53, .damage = 0.25, .gravity = if (entity.weapon == 11) -1 else 10 });
        } else {
            _ = self.world.carve(x, y, entity.radius);
            const radius: f32 = @floatFromInt(entity.radius + 8);
            for (self.players, self.enabled, 0..) |p, enabled, i| {
                if (!enabled or p.health <= 0) continue;
                const dx: f32 = @floatFromInt(p.px() - x);
                const dy: f32 = @floatFromInt(p.py() - y);
                const distance = @sqrt(dx * dx + dy * dy);
                if (distance < radius) {
                    self.hurt(i, entity.damage * (1 - distance / radius), entity.owner);
                    if (distance > 1) {
                        self.players[i].vx += @intFromFloat(dx / distance * 1000);
                        self.players[i].vy += @intFromFloat(dy / distance * 1000);
                    }
                }
            }
            _ = self.spawn(.{ .active = true, .style = .blast, .weapon = entity.weapon, .x = entity.x, .y = entity.y, .life = 17, .radius = entity.radius, .color = 55 });
            for (0..16) |_| _ = self.spawn(.{ .active = true, .style = .debris, .owner = entity.owner, .x = entity.x, .y = entity.y, .vx = self.rng.range(-1300, 1300), .vy = self.rng.range(-1500, 300), .life = @intCast(self.rng.range(30, 110)), .color = @intCast(self.rng.range(2, 22)), .gravity = 20 });
            if (entity.weapon == 6) {
                for (0..10) |_| _ = self.spawn(.{ .active = true, .owner = entity.owner, .weapon = 0, .x = entity.x, .y = entity.y, .vx = self.rng.range(-3000, 3000), .vy = self.rng.range(-3000, 3000), .damage = 8, .life = 70, .color = 25 });
            }
        }
        self.sound(if (entity.radius > 40) 4 else if (entity.radius > 17) 1 else 0, x);
    }
    fn updateEntities(self: *Game) void {
        for (0..pool_size) |index| {
            if (!self.entities[index].active) continue;
            var e = self.entities[index];
            self.entities[index].active = false;
            e.age +|= 1;
            if (e.life > 0) e.life -= 1;
            if (e.life == 0) {
                if (e.style == .shot and e.radius > 0) self.explode(e);
                continue;
            }
            if (e.style == .blast) {
                self.entities[index] = e;
                continue;
            }
            if (e.style == .shot and (e.weapon == 2 or e.weapon == 14)) {
                var target: ?Player = null;
                var best: i32 = 300 * 300;
                for (self.players, self.enabled, 0..) |p, enabled, i| {
                    if (!enabled or i == e.owner or p.health <= 0) continue;
                    const dx = p.px() - (e.x >> 10);
                    const dy = p.py() - (e.y >> 10);
                    const d = dx * dx + dy * dy;
                    if (d < best) {
                        target = p;
                        best = d;
                    }
                }
                if (target) |p| {
                    e.vx += @divTrunc(p.x - e.x, 900);
                    e.vy += @divTrunc(p.y - e.y, 900);
                }
            }
            if (e.style == .shot and e.weapon == 7 and e.age > 40) {
                for (self.players, self.enabled, 0..) |p, enabled, i| {
                    if (!enabled or i == e.owner or p.health <= 0) continue;
                    if (@abs(p.px() - (e.x >> 10)) < 28 and @abs(p.py() - (e.y >> 10)) < 30) {
                        e.life = 0;
                        break;
                    }
                }
                if (e.life == 0) {
                    self.explode(e);
                    continue;
                }
            }
            e.vy = std.math.clamp(e.vy + e.gravity, -8000, 8000);
            e.vx = std.math.clamp(e.vx, -8000, 8000);
            const steps: i32 = @intCast(@max(@abs(e.vx), @abs(e.vy)) / @as(u32, scale) + 1);
            var removed = false;
            var step: i32 = 0;
            while (step < steps) : (step += 1) {
                const nx = e.x + @divTrunc(e.vx, steps);
                const ny = e.y + @divTrunc(e.vy, steps);
                const x = nx >> 10;
                const y = ny >> 10;
                if (x < 2 or x > W - 3 or y < 2 or y > H - 3) {
                    removed = true;
                    break;
                }
                if (self.world.at(x, y) != 0) {
                    if (e.style == .blood or e.style == .debris) {
                        self.world.foreground[@intCast(y * W + x)] = e.color;
                        removed = true;
                        break;
                    } else if (e.style == .shot and !e.bounce) {
                        if (e.radius > 0) self.explode(e) else _ = self.world.carve(x, y, 2);
                        removed = true;
                        break;
                    } else if (e.bounce) {
                        if (self.world.at(nx >> 10, e.y >> 10) != 0) e.vx = -@divTrunc(e.vx * 3, 5);
                        if (self.world.at(e.x >> 10, ny >> 10) != 0) e.vy = -@divTrunc(e.vy * 3, 5);
                        if (e.age % 6 == 0) self.sound(33, x);
                        break;
                    } else {
                        e.vx = 0;
                        e.vy = 0;
                        break;
                    }
                }
                e.x = nx;
                e.y = ny;
                if (e.style == .shot or e.style == .gas or e.style == .fire) {
                    for (self.players, self.enabled, 0..) |p, enabled, i| {
                        if (!enabled or p.health <= 0 or (i == e.owner and e.age < 12)) continue;
                        if (@abs(p.px() - x) < 7 and @abs(p.py() - y) < 9) {
                            if (e.radius > 0) self.explode(e) else self.hurt(i, e.damage, e.owner);
                            if (e.style == .shot) removed = true;
                            break;
                        }
                    }
                }
                if (removed) break;
            }
            if (!removed) self.entities[index] = e;
        }
    }
};
