//! Platform-independent Molez simulation with fixed-point movement and terrain.

const std = @import("std");
const sprites = @import("sprites.zig");
pub const art = @import("assets.zig");

pub const W = art.width;
pub const H = art.height;
pub const position_fraction_bits = 10;
pub const scale: i32 = 1 << position_fraction_bits;
pub const max_health: f32 = 100;
pub const tick_rate: u32 = 70;
pub const pool_size = 400;
pub const selection_cycle_ticks = 100;

pub const Phase = enum { title, menu, selection, playing, paused, results, help };

pub const MenuItem = enum {
    new_game,
    scene,
    regenerate_level,
    info,
    quit,
    player1,
    player2,
    player3,
    player4,
    lives,
    reload_speed,
    unlimited_clips,
    music,
};

pub const PlayerMode = enum {
    off,
    man,
    cpu,

    pub fn label(self: PlayerMode) []const u8 {
        return switch (self) {
            .off => "OFF",
            .man => "MAN",
            .cpu => "CPU",
        };
    }
};

pub const ReloadSpeed = enum(u3) {
    normal = 1,
    double = 2,
    quadruple = 4,

    pub fn label(self: ReloadSpeed) []const u8 {
        return switch (self) {
            .normal => "NORMAL",
            .double => "2X",
            .quadruple => "4X",
        };
    }
};

pub const Input = struct {
    left: bool = false,
    right: bool = false,
    up: bool = false,
    down: bool = false,
    jump: bool = false,
    fire: bool = false,
    // Original DOS replay inputs use this; keyboard bindings have dedicated actions.
    modifier: bool = false,
    dig: bool = false,
    change_gun: bool = false,
    grapple: bool = false,
};

pub const Sound = struct {
    id: usize,
    x: i32,
    volume: u8 = 63,
    pitch: i32 = 0,
};

pub const Rng = struct {
    state: u32,

    pub fn next(self: *Rng) u32 {
        self.state = self.state *% 0x41c64e6d +% 0x3039;

        return (self.state >> 16) & 0x7fff;
    }

    pub fn below(self: *Rng, n: u32) u32 {
        return @intCast((@as(u64, self.next()) * n) >> 15);
    }

    pub fn range(self: *Rng, lo: i32, hi: i32) i32 {
        return lo + @as(i32, @intCast(self.below(@intCast(hi - lo))));
    }
};

pub const World = struct {
    pub const air = 0;
    pub const soil = 1;
    pub const indestructible = 2;

    material: [art.pixels]u8,
    foreground: [art.pixels]u8,
    background: [art.pixels]u8,

    pub fn at(self: *const World, x: i32, y: i32) u8 {
        if (x < 0 or x >= W or y < 0 or y >= H) return indestructible;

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

                if (dx * dx + dy * dy <= radius * radius and self.material[index] == soil) {
                    self.material[index] = air;
                    count += 1;
                }
            }
        }

        return count;
    }

    pub fn carveMask(self: *World, assets: *const art.Assets, x: i32, y: i32, radius: u8, variant: u8) usize {
        if (radius == 0 or variant >= 6) return 0;

        const diameter: i32 = @as(i32, radius) * 2;
        const mask = assets.entries[20][@as(usize, variant) * 10000 ..][0..10000];
        var count: usize = 0;
        var yy: i32 = 0;

        while (yy < diameter) : (yy += 1) {
            var xx: i32 = 0;

            while (xx < diameter) : (xx += 1) {
                const px = x - radius + xx;
                const flat = (y - radius + yy) * W + px;
                if (px <= 0 or px >= W or flat <= 0 or flat >= art.pixels) continue;

                const sample: usize = @intCast(@divTrunc(yy * 100, diameter) * 100 + @divTrunc(xx * 100, diameter));
                const index: usize = @intCast(flat);

                if (mask[sample] != 0 and self.material[index] == soil) {
                    self.material[index] = air;
                    count += 1;
                }
            }
        }

        return count;
    }

    fn stamp(self: *World, bytes: []const u8, x: i32, y: i32, material: u8) void {
        self.stampRect(bytes, x, y, material, 70);
    }

    fn stampRect(self: *World, bytes: []const u8, x: i32, y: i32, material: u8, width: usize) void {
        for (bytes, 0..) |pixel, i| {
            if (pixel == 0) continue;

            const xx = x + @as(i32, @intCast(i % width));
            const yy = y + @as(i32, @intCast(i / width));
            if (xx < 0 or xx >= W or yy < 0 or yy >= H) continue;

            const index: usize = @intCast(yy * W + xx);
            self.foreground[index] = pixel;
            if (self.material[index] != indestructible) self.material[index] = material;
        }
    }

    fn shadow(self: *World, assets: *const art.Assets, bytes: []const u8, x: i32, y: i32) void {
        const palette = assets.entries[15];

        for (bytes, 0..) |pixel, i| {
            if (pixel == 0) continue;

            const xx = x + @as(i32, @intCast(i % 70));
            const yy = y + @as(i32, @intCast(i / 70));
            if (xx < 0 or xx >= W or yy < 0 or yy >= H) continue;

            const index: usize = @intCast(yy * W + xx);
            if (self.material[index] != air)
                self.foreground[index] = palette[@as(usize, self.foreground[index]) * 32 + 5];
        }
    }

    pub fn generate(self: *World, assets: *const art.Assets, scene: art.Scene, rng: *Rng) void {
        const tile = scene.soil(rng.below(@intCast(scene.soils)));

        for (&self.material, &self.foreground, &self.background, 0..) |*m, *fg, *bg, i| {
            const x = i % W;
            const y = i / W;
            fg.* = tile[(y % 128) * 128 + x % 128];
            bg.* = scene.background()[(y % 128) * 128 + x % 128];
            m.* = if (x < 2 or x >= W - 2 or y < 2 or y >= H - 3) indestructible else soil;
        }

        const cavities = rng.below(10) + 10;

        for (0..cavities) |_| {
            const radius: u8 = @intCast(rng.below(28) + 12);
            var y: i32 = @intCast(rng.below(360) + 20);
            var x: i32 = @intCast(rng.below(600) + 20);
            const n = rng.below(15) + 1;
            const count = if (n > 10) 1 else n;
            const dx = 10 - @as(i32, @intCast(rng.below(20)));
            const dy = 10 - @as(i32, @intCast(rng.below(20)));

            for (0..count) |_| {
                _ = self.carveMask(assets, x, y, radius, @intCast(rng.below(6)));
                x += dx;
                y += dy;
            }
        }

        const spacing: i32 = @intCast(rng.below(100));
        const stride = spacing + 90;
        const jitter = spacing + 30;
        var y: i32 = @intCast(rng.below(50));
        var x: i32 = @intCast(rng.below(70));
        var points: [190][2]i32 = undefined;
        var count: usize = 0;

        while (true) {
            points[count] = .{
                x - @divTrunc(jitter, 2) + @as(i32, @intCast(rng.below(@intCast(jitter)))),
                y - @divTrunc(jitter, 2) + @as(i32, @intCast(rng.below(@intCast(jitter)))),
            };

            count += 1;
            if (count == points.len) break;

            x += stride;

            if (x > W) {
                x = @intCast(rng.below(70));
                y += stride;
                if (y > H) break;
            }
        }

        for (points[0..count]) |point| {
            const block = rng.below(3) != 0;
            const bytes = scene.object(rng.below(@intCast(if (block) scene.blocks else scene.objects)), block);
            self.shadow(assets, bytes, point[0] - 30, point[1] - 20);
            self.stamp(bytes, point[0] - 35, point[1] - 25, if (block) indestructible else soil);
        }
    }
};

pub const Loadout = struct {
    id: u8,
    ammo: u16,
    clips: u16,
};

pub const Player = struct {
    pub const walking_frames = 20;
    pub const max_aim = 134;
    pub const jump_velocity = -800;
    pub const dig_velocity = 350;
    pub const dig_ticks = 50;

    x: i32 = 0,
    y: i32 = 0,
    vx: i32 = 0,
    vy: i32 = 0,
    health: f32 = max_health,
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
    walking: u8 = 0,
    grounded: bool = false,
    muzzle: u8 = 0,
    ready: bool = false,

    pub fn px(self: Player) i32 {
        return self.x >> position_fraction_bits;
    }

    pub fn py(self: Player) i32 {
        return self.y >> position_fraction_bits;
    }

    /// Applies the held aiming and walking keys.
    pub fn steer(self: *Player, input: Input) void {
        if (input.modifier) self.walking = 0;
        if (input.up) self.aim = @max(0, self.aim - @as(i16, if (input.modifier) 1 else 2));
        if (input.down) self.aim = @min(max_aim, self.aim + @as(i16, if (input.modifier) 1 else 2));
        if (self.walking > 0) self.walking -= 1;
        if (input.modifier) return;

        if (input.right) {
            if (self.vx < 600) self.vx += 40;
            self.facing = 1;
            self.walking = 4;
        }

        if (input.left) {
            if (self.vx > -600) self.vx -= 40;
            self.facing = -1;
            self.walking = 4;
        }
    }

    /// Applies ceilings, gravity and friction. Returns whether the player landed hard.
    pub fn settle(self: *Player, world: anytype) bool {
        const x = self.px();
        const y = self.py();
        var landed = false;

        if (world.at(x, y - 8) != 0) {
            if (self.vy < 0) self.vy = 0;
            self.vx = @divTrunc(self.vx, 2);
        }

        self.grounded = world.at(x, y + 11) != 0;

        if (!self.grounded) {
            if (self.vy < 2048) self.vy = @intFromFloat(@as(f64, @floatFromInt(self.vy)) + 20.48);
        } else {
            landed = self.vy > 512;
            if (self.vy > 0) self.vy = 0;
        }

        if (self.walking != 0) {
            self.animation = (self.animation + 1) % walking_frames;
        } else if (self.grounded) self.vx = @intFromFloat(@as(f64, @floatFromInt(self.vx)) / 1.12);

        return landed;
    }

    /// Climbs slopes, stops at walls and moves by the current velocity.
    pub fn advance(self: *Player, world: anytype, strict_collision: bool) void {
        const x = self.px();
        const y = self.py();

        if (world.at(x, y + 10) != 0 and world.at(x, y - 8) == 0) self.y -= scale;
        const side = x + @as(i32, if (self.vx > 0) 1 else -1);
        var blocked = false;

        if (strict_collision) {
            var yy = y - 7;

            while (yy < y + 9) : (yy += 1) {
                if (world.at(side, yy) != 0) blocked = true;
            }
        } else blocked = world.at(side, y + 8) != 0 or
            world.at(side, y - 7) != 0 or
            world.at(side, y) != 0;
        if (!blocked) self.x += self.vx else self.walking = 0;
        self.y += self.vy;
        self.x = std.math.clamp(self.x, 6 * scale, 634 * scale);
        self.y = std.math.clamp(self.y, 9 * scale, 392 * scale);
    }
};

pub const Style = enum { shot, blood, debris, spark, smoke, fire, gas, blast, pickup };

pub const Entity = struct {
    visual: ?sprites.Sprite = null,
    frame: u16 = 0,
    frame_clock: u16 = 0,
    legacy_bounds: ?u32 = null,
    emit_clock: u32 = 0,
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

    /// Applies one tick of gravity, drag and motion.
    pub fn glide(self: *Entity, drag: u8, airborne: bool) void {
        if (airborne and self.vy < 2048) self.vy += self.gravity;
        self.vx = @divTrunc(self.vx * (4096 - @as(i32, drag)), 4096);
        self.vy = @divTrunc(self.vy * (8192 - @as(i32, drag)), 8192);
        self.x += self.vx;
        self.y += self.vy;
    }

    pub fn originalBytes(self: Entity, assets: *const art.Assets) [82]u8 {
        var bytes: [82]u8 = @splat(0);
        const visual = self.visual orelse return bytes;
        const bounds: u32 = self.legacy_bounds orelse if (visual.light != 0)
            visual.light
        else
            @max(visual.width, visual.height) / 2;
        std.mem.writeInt(u32, bytes[0..4], bounds, .little);
        std.mem.writeInt(u16, bytes[4..6], if (self.active) visual.kind else 0, .little);
        std.mem.writeInt(i32, bytes[6..10], self.x, .little);
        std.mem.writeInt(i32, bytes[10..14], self.y, .little);
        std.mem.writeInt(i32, bytes[14..18], self.vx, .little);
        std.mem.writeInt(i32, bytes[18..22], self.vy, .little);

        if (visual.entry != 0) {
            const relative = @intFromPtr(assets.entries[visual.entry].ptr) - @intFromPtr(assets.archive.ptr);
            const pointer: u32 = @intCast(0x3ad038 + relative + @as(usize, visual.bank) * visual.width * visual.height);
            std.mem.writeInt(u32, bytes[22..26], pointer, .little);
        }

        bytes[26] = visual.blend;
        std.mem.writeInt(u16, bytes[27..29], visual.width, .little);
        std.mem.writeInt(u16, bytes[29..31], visual.height, .little);
        std.mem.writeInt(u16, bytes[31..33], visual.period, .little);
        std.mem.writeInt(u16, bytes[33..35], visual.frames, .little);
        std.mem.writeInt(u16, bytes[35..37], self.frame, .little);
        std.mem.writeInt(u16, bytes[37..39], self.frame_clock, .little);
        std.mem.writeInt(u16, bytes[39..41], self.life, .little);
        std.mem.writeInt(u16, bytes[41..43], visual.death, .little);
        std.mem.writeInt(i32, bytes[43..47], self.gravity, .little);
        std.mem.writeInt(u32, bytes[47..51], visual.damage, .little);
        bytes[51] = visual.radius;
        bytes[52] = visual.impact_sound;
        bytes[53] = @bitCast(visual.contact_y);
        bytes[54] = visual.terrain;
        bytes[55] = visual.contact;
        bytes[56] = visual.emit;
        bytes[57] = visual.bounce;
        bytes[58] = visual.bounce_sound;
        std.mem.writeInt(u32, bytes[59..63], self.emit_clock, .little);
        std.mem.writeInt(u32, bytes[63..67], visual.emit_period, .little);
        std.mem.writeInt(u32, bytes[67..71], visual.emit_jitter, .little);
        bytes[71] = visual.burst_count;
        bytes[72] = visual.burst_kind;
        bytes[73] = visual.extra;
        bytes[74] = visual.drag;
        bytes[75] = visual.light;
        bytes[76] = visual.light_color;
        std.mem.writeInt(u16, bytes[77..79], visual.point, .little);
        std.mem.writeInt(u16, bytes[79..81], visual.special, .little);
        bytes[81] = @intCast(self.owner);

        return bytes;
    }
};

pub const WeaponSpec = struct {
    speed: i32,
    pellets: u8 = 1,
    spread_percent: u16 = 0,
    muzzle_percent: i32 = 400,
    sound: usize,
};

pub const specs = [17]WeaponSpec{
    .{
        .speed = 280,
        .spread_percent = 10,
        .muzzle_percent = 350,
        .sound = 6,
    },
    .{
        .speed = 280,
        .pellets = 9,
        .spread_percent = 15,
        .muzzle_percent = 350,
        .sound = 5,
    },
    .{ .speed = 310, .spread_percent = 25, .sound = 24 },
    .{ .speed = 200, .spread_percent = 25, .sound = 9 },
    .{ .speed = 500, .muzzle_percent = 200, .sound = 8 },
    .{
        .speed = 200,
        .spread_percent = 8,
        .muzzle_percent = 500,
        .sound = 30,
    },
    .{
        .speed = 300,
        .spread_percent = 8,
        .muzzle_percent = 350,
        .sound = 23,
    },
    .{
        .speed = 180,
        .spread_percent = 20,
        .muzzle_percent = 800,
        .sound = 9,
    },
    .{
        .speed = 300,
        .spread_percent = 25,
        .muzzle_percent = 500,
        .sound = 24,
    },
    .{ .speed = 600, .muzzle_percent = 200, .sound = 25 },
    .{ .speed = 500, .muzzle_percent = 200, .sound = 8 },
    .{ .speed = 200, .spread_percent = 8, .sound = 30 },
    .{
        .speed = 280,
        .pellets = 24,
        .spread_percent = 36,
        .muzzle_percent = 350,
        .sound = 31,
    },
    .{ .speed = 250, .spread_percent = 30, .sound = 34 },
    .{ .speed = 200, .muzzle_percent = 200, .sound = 35 },
    .{
        .speed = 240,
        .pellets = 6,
        .spread_percent = 40,
        .muzzle_percent = 450,
        .sound = 30,
    },
    .{ .speed = 200, .spread_percent = 20, .sound = 9 },
};

pub const Game = struct {
    assets: *const art.Assets,
    phase: Phase = .title,
    scene_index: usize = 0,
    scene_choice: ?usize = null,
    modes: [4]PlayerMode = .{ .man, .cpu, .cpu, .cpu },
    players: [4]Player = .{
        .{},
        .{},
        .{},
        .{},
    },
    world: World = undefined,
    entities: [pool_size]Entity = @splat(.{}),
    rng: Rng = .{ .state = 0x4d4f4c45 },
    tick: u32 = 0,
    flash: u32 = 0,
    // DOS retains this constructor scratch value, even for passive blood.
    constructor_owner: usize = 0,
    previous: [4]Input = @splat(.{}),
    sounds: [64]Sound = undefined,
    sound_count: usize = 0,
    menu_index: usize = 0,
    lives: ?u16 = null,
    reload_speed: ReloadSpeed = .double,
    music: bool = true,
    music_track: u8 = 1,
    strict_collision: bool = true,
    unlimited_clips: bool = false,
    winner: usize = 0,
    requested_quit: bool = false,
    selection_repeat: [4]u8 = @splat(10),
    selection_tick: u8 = 0,

    pub fn init(assets: *const art.Assets) Game {
        return initWithSeed(assets, 0x4d4f4c45);
    }

    pub fn initWithSeed(assets: *const art.Assets, seed: u32) Game {
        var self: Game = .{ .assets = assets, .rng = .{ .state = seed } };
        // The first preview is Lunar; the Random setting applies to later regenerations.
        self.world.generate(assets, assets.scenes[0], &self.rng);
        self.resetLoadouts();

        return self;
    }

    pub fn sound(self: *Game, id: usize, x: i32) void {
        self.soundWith(id, x, 63, 0);
    }

    pub fn soundWith(self: *Game, id: usize, x: i32, volume: u8, pitch: i32) void {
        if (self.sound_count < self.sounds.len) {
            self.sounds[self.sound_count] = .{
                .id = id,
                .x = x,
                .volume = volume,
                .pitch = pitch,
            };

            self.sound_count += 1;
        }
    }

    pub fn generate(self: *Game) void {
        self.scene_index = self.scene_choice orelse self.rng.below(@intCast(self.assets.scenes.len));
        self.world.generate(self.assets, self.assets.scenes[self.scene_index], &self.rng);

        for (&self.entities) |*entity| entity.active = false;
    }

    fn resetLoadouts(self: *Game) void {
        for (&self.players) |*p| {
            p.slot = 0;
            p.ready = false;

            for (&p.weapons) |*slot| {
                const id = self.rng.below(17);
                slot.* = .{
                    .id = @intCast(id),
                    .ammo = self.assets.weapons[id].ammo,
                    .clips = self.assets.weapons[id].clips,
                };
            }
        }
    }

    pub fn selectWeapons(self: *Game) void {
        self.phase = .selection;
        self.selection_tick = 0;
        self.selection_repeat = @splat(10);
        self.resetLoadouts();
        self.previous = @splat(.{});
    }

    pub fn startMatch(self: *Game) void {
        self.phase = .playing;
        self.tick = 0;

        for (&self.entities) |*entity| entity.active = false;
        self.flash = 0;
        var count: usize = 0;

        for (self.modes, 0..) |mode, i| if (mode != .off) {
            count = i + 1;
        };

        for (self.players[0..count], 0..) |_, i| {
            const p = &self.players[i];
            p.deaths = 0;
            p.kills = 0;
            p.aim = @intCast(self.rng.below(135));
            p.vx = 0;
            p.vy = 0;
            p.x = @intCast((300 + self.rng.below(40)) * scale);
            p.y = @intCast((180 + self.rng.below(40)) * scale);
            p.facing = if (self.rng.below(2) == 0) -1 else 1;
            p.health = 0;
            p.cooldown = 0;
            p.reload = 0;
            p.muzzle = 0;
            p.respawn = 200;
            p.slot = 0;
            if (self.modes[i] != .off) self.chooseSpawn(i);
        }

        self.music_track = @intCast(1 + self.rng.below(2));
        self.previous = @splat(.{});
        self.sound(26, 320);
    }

    pub fn chooseSpawn(self: *Game, index: usize) void {
        const p = &self.players[index];
        const old_x = p.x;
        const old_y = p.y;
        p.respawn = 200;

        while (true) {
            const x: i32 = @intCast(20 + self.rng.below(600));
            const y: i32 = @intCast(20 + self.rng.below(360));
            var blocked = false;

            for (0..10) |offset| {
                if (self.world.at(x, y - 5 + @as(i32, @intCast(offset))) == 2) {
                    blocked = true;
                    break;
                }
            }

            if (blocked) continue;

            p.x = x * scale;
            p.y = y * scale;
            self.constructor_owner = index;
            _ = self.spawnKind(
                28,
                .{ .owner = index },
                @divTrunc(p.x - old_x, 200),
                @divTrunc(p.y - old_y, 200),
                old_x >> position_fraction_bits,
                old_y >> position_fraction_bits,
                0,
            );

            return;
        }
    }

    pub fn respawnPlayer(self: *Game, index: usize) void {
        const p = &self.players[index];
        _ = self.world.carveMask(self.assets, p.px(), p.py(), 16, @intCast(self.rng.below(6)));
        p.vx = 0;
        p.vy = 0;
        p.health = max_health;
        p.respawn = 0;
        p.reload = 0;

        for (&p.weapons) |*slot| {
            slot.ammo = self.assets.weapons[slot.id].ammo;
            slot.clips = self.assets.weapons[slot.id].clips;
        }

        self.sound(10, p.px());
    }

    pub fn back(self: *Game) void {
        switch (self.phase) {
            .title, .menu => self.requested_quit = true,
            .playing => {
                self.phase = .paused;
                self.menu_index = 0;
            },
            .paused => self.phase = .playing,
            .selection, .results, .help => {
                self.phase = .menu;
                self.menu_index = 0;
            },
        }

        self.sound(15, 320);
    }

    pub fn navigate(self: *Game, delta: i32) void {
        if (self.phase == .menu or self.phase == .paused) {
            const size: i32 = if (self.phase == .paused) 3 else @intCast(std.enums.values(MenuItem).len);
            self.menu_index = @intCast(@mod(@as(i32, @intCast(self.menu_index)) + delta, size));
            self.sound(16, 320);
        }
    }

    pub fn playerCount(self: *const Game) usize {
        var count: usize = 0;
        for (self.modes) |mode| count += @intFromBool(mode != .off);
        return count;
    }

    pub fn sceneLabel(self: *const Game) []const u8 {
        const choice = self.scene_choice orelse return "RANDOM";
        return self.assets.scenes[choice].typeName();
    }

    pub fn adjustOption(self: *Game, delta: i32) void {
        if (self.phase != .menu or delta == 0) return;

        switch (@as(MenuItem, @fromBackingInt(@intCast(self.menu_index)))) {
            .scene => {
                const current = if (self.scene_choice) |choice| choice + 1 else 0;
                const count: i32 = @intCast(self.assets.scenes.len + 1);
                const next = @mod(@as(i32, @intCast(current)) + delta, count);
                self.scene_choice = if (next == 0) null else @intCast(next - 1);
                self.generate();
            },
            .player1, .player2, .player3, .player4 => {
                const i = self.menu_index - @backingInt(MenuItem.player1);
                const choices = std.enums.values(PlayerMode);

                // A match needs at least one player, so the last one skips OFF.
                while (true) {
                    const current: i32 = @backingInt(self.modes[i]);
                    const next: usize = @intCast(@mod(current + std.math.sign(delta), @as(i32, choices.len)));
                    self.modes[i] = choices[next];
                    if (self.playerCount() > 0) break;
                }
            },
            .lives => {
                const choices = [_]?u16{ 1, 5, 12, null };
                const current = std.mem.indexOfScalar(?u16, &choices, self.lives) orelse 0;
                const next: usize = @intCast(@mod(@as(i32, @intCast(current)) + delta, @as(i32, choices.len)));
                self.lives = choices[next];
            },
            .reload_speed => {
                const choices = std.enums.values(ReloadSpeed);
                const current = std.mem.indexOfScalar(ReloadSpeed, choices, self.reload_speed).?;
                const count: i32 = @intCast(choices.len);
                const next: usize = @intCast(@mod(@as(i32, @intCast(current)) + delta, count));
                self.reload_speed = choices[next];
            },
            .unlimited_clips => self.unlimited_clips = !self.unlimited_clips,
            .music => self.music = !self.music,
            else => return,
        }

        self.sound(15, 320);
    }

    pub fn activate(self: *Game) void {
        switch (self.phase) {
            .title => self.phase = .menu,
            .menu => switch (@as(MenuItem, @fromBackingInt(@intCast(self.menu_index)))) {
                .new_game => self.selectWeapons(),
                .regenerate_level => self.generate(),
                .info => self.phase = .help,
                .quit => self.requested_quit = true,
                else => {
                    self.adjustOption(1);
                    return;
                },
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
            self.selection_tick = (self.selection_tick + 1) % selection_cycle_ticks;
            var all = true;

            for (&self.players, inputs, self.modes, 0..) |*p, input, mode, i| {
                if (mode == .off) continue;

                self.selection_repeat[i] = @min(100, self.selection_repeat[i] + 1);

                if (input.fire and !input.modifier and self.selection_repeat[i] > 12) {
                    p.ready = !p.ready;
                    if (!p.ready) p.slot = 0;
                    self.selection_repeat[i] = 0;
                    self.sound(15, @intCast(10 + i * 200));
                }

                if (!p.ready and self.selection_repeat[i] > 12) {
                    if (!input.modifier and (input.left or input.right)) {
                        p.slot = if (input.left) p.slot -| 1 else @min(2, p.slot + 1);
                        self.selection_repeat[i] = 0;
                        self.sound(15, @intCast(10 + i * 200));
                    } else if (input.up or input.down) {
                        const delta: i32 = if (input.up) -1 else 1;
                        p.weapons[p.slot].id = @intCast(@mod(@as(i32, p.weapons[p.slot].id) + delta, 17));
                        const w = self.assets.weapons[p.weapons[p.slot].id];
                        p.weapons[p.slot].ammo = w.ammo;
                        p.weapons[p.slot].clips = w.clips;
                        self.selection_repeat[i] = 0;
                        self.sound(15, @intCast(10 + i * 200));
                    }
                }

                all = all and p.ready;
            }

            if (all) self.startMatch();

            return;
        }

        if (self.phase != .playing) return;

        for (self.players, self.modes, 0..) |p, mode, i| {
            const can_respawn = if (self.lives) |limit| p.kills < limit else true;
            if (mode != .off and p.health <= 0 and p.respawn == 0 and can_respawn) self.respawnPlayer(i);
        }

        for (&self.players, inputs, self.previous, self.modes, 0..) |*p, input, prev, mode, i| {
            if (mode == .off or p.health <= 0) continue;

            p.steer(input);

            if (input.modifier) {
                if (input.right and !prev.right) p.slot = (p.slot + 1) % 3;
                if (input.left and !prev.left) p.slot = (p.slot + 2) % 3;
            }

            if (input.change_gun and !prev.change_gun) p.slot = (p.slot + 1) % 3;
            if (input.jump and !prev.jump and !input.modifier and p.grounded) p.vy = Player.jump_velocity;
            if (((input.grapple and !prev.grapple) or
                (input.jump and !prev.jump and input.modifier)) and p.reload == 0) self.toggleRope(i);
            if (input.fire and !input.modifier) self.fire(i);

            if ((input.dig or (input.fire and input.modifier)) and p.reload == 0) {
                self.dig(i);
                p.vx = p.facing * Player.dig_velocity;
                p.walking = 1;
            }
        }

        self.updateEntities();

        for (&self.players, self.modes, 0..) |*p, mode, i| {
            if (mode == .off) continue;

            p.respawn -|= 1;
            p.muzzle -|= 1;
            p.cooldown -|= 1;
            if (p.health <= 0) continue;

            if (p.reload > 0) {
                p.reload -= 1;
                if (p.reload == 0) self.sound(22, p.px());
            }

            self.movePlayer(i, false);
        }

        self.flash -|= 1;

        if (self.lives) |limit| {
            for (self.players, self.modes, 0..) |p, mode, i| {
                if (mode != .off and p.kills >= limit and p.health <= 0) {
                    self.winner = i;
                    self.phase = .results;
                    break;
                }
            }
        }
    }

    pub fn movePlayer(self: *Game, i: usize, _: bool) void {
        const p = &self.players[i];
        const x = p.px();
        const y = p.py();

        if (p.settle(&self.world)) self.sound(14, x);

        if (p.health > 0 and p.health < 20) {
            if (self.rng.below(@intFromFloat(@as(f64, p.health) + 4.0)) == 0) {
                const py = y - 5 + @as(i32, @intCast(self.rng.below(10)));
                const px = x - 5 + @as(i32, @intCast(self.rng.below(10)));
                _ = self.spawnKind(9, .{ .owner = self.constructor_owner }, @divTrunc(p.vx, 2), 0, px, py, 0);

                if (self.rng.below(@intFromFloat(@as(f64, p.health) * 0.5 + 10.0)) == 0) {
                    const volume: u8 = @intCast(40 + self.rng.below(24));
                    self.soundWith(18 + self.rng.below(3), x, volume, 0);
                }
            }
        }

        p.advance(&self.world, self.strict_collision);
    }

    pub fn direction(p: Player) [2]f32 {
        const angle: usize = @intCast(@mod(270 + p.aim * p.facing, 360));
        const at = angle * 4;
        const dx = std.mem.readInt(i16, art.data.angles[at..][0..2], .little);
        const dy = std.mem.readInt(i16, art.data.angles[at + 2 ..][0..2], .little);

        return .{ @as(f32, @floatFromInt(dx)) / 1024.0, @as(f32, @floatFromInt(dy)) / 1024.0 };
    }

    pub fn toggleRope(self: *Game, i: usize) void {
        self.constructor_owner = i;
        const p = self.players[i];
        const d = direction(p);
        const vx: i32 = @as(i32, @intFromFloat(d[0] * 1024)) * 3;
        const vy: i32 = @as(i32, @intFromFloat(d[1] * 1024)) * 3;
        _ = self.spawnKind(
            10,
            .{ .owner = i },
            vx,
            vy,
            (p.x + vx * 3) >> position_fraction_bits,
            (p.y + vy * 3) >> position_fraction_bits,
            0,
        );
        self.soundWith(9, p.px(), 63, 30);
    }

    pub fn fire(self: *Game, i: usize) void {
        const p = &self.players[i];
        if (p.cooldown != 0 or p.reload != 0 or p.health <= 0) return;

        const slot = &p.weapons[p.slot];
        const w = self.assets.weapons[slot.id];
        if (slot.ammo == 0) return;

        self.constructor_owner = i;
        slot.ammo -= 1;
        p.walking = 0;
        p.cooldown = w.delay;
        const spec = specs[slot.id];
        const dir = direction(p.*);
        const raw_dx: i32 = @intFromFloat(dir[0] * 1024);
        const raw_dy: i32 = @intFromFloat(dir[1] * 1024);

        for (0..spec.pellets) |_| {
            const vx = self.velocitySpread(@divTrunc(raw_dx * spec.speed, 100), spec.spread_percent);
            const vy = self.velocitySpread(@divTrunc(raw_dy * spec.speed, 100), spec.spread_percent);
            const x = ((p.x + @divTrunc(vx * spec.muzzle_percent, 100)) >> position_fraction_bits) * scale;
            const y = ((p.y + @divTrunc(vy * spec.muzzle_percent, 100)) >> position_fraction_bits) * scale;
            _ = self.spawnKind(
                @intCast(sprites.weapons[slot.id].kind),
                .{ .weapon = slot.id, .owner = i },
                vx,
                vy,
                x >> position_fraction_bits,
                y >> position_fraction_bits,
                0,
            );
        }

        self.sound(spec.sound, p.px());
        const shells = [_]i8{ -6, 1, 1, 0, 0, 1, 0, 0, 0, 1, 0, 1, 2, 0, 1, 0, 0 };
        const attempts: usize = if (shells[slot.id] < 0)
            @intFromBool(self.rng.below(6) == 0)
        else
            @intCast(shells[slot.id]);
        // DOS passes fixed coordinates to its pixel-based casing allocator.
        // Allocation fails, but both jitter draws still happen.

        for (0..attempts * 2) |_| _ = self.rng.next();
        const recoil = [_]u16{ 480, 4000, 500, 0, 0, 0, 0, 0, 8000, 12000, 0, 0, 10000, 0, 0, 8000, 0 };
        const magnitude: f128 = @as(f32, @as(f32, @floatFromInt(recoil[slot.id])) / 100.0);
        p.vx = @intFromFloat(extended(
            @as(f128, @floatFromInt(p.vx)) - extended(extended(@as(f128, @floatFromInt(raw_dx)) * magnitude) / 100.0),
        ));
        p.vy = @intFromFloat(extended(
            @as(f128, @floatFromInt(p.vy)) - extended(extended(@as(f128, @floatFromInt(raw_dy)) * magnitude) / 100.0),
        ));
        const flashes = [_]u8{ 0, 0, 0, 0, 10, 0, 12, 0, 20, 0, 10, 0, 10, 4, 0, 0, 0 };
        p.muzzle = flashes[slot.id];
        if (slot.ammo == 0 and slot.clips > 0) self.beginReload(i);
    }

    fn velocitySpread(self: *Game, velocity: i32, percent: u16) i32 {
        const half = (@as(f32, @floatFromInt(percent)) / 100.0) * 1024.0;

        return self.randomVelocity(velocity, half);
    }

    fn randomVelocity(self: *Game, velocity: i32, half: f32) i32 {
        const random = self.rng.below(@intFromFloat(half * 2));

        return @intFromFloat(@as(f64, @floatFromInt(velocity)) + @as(f64, @floatFromInt(random)) - @as(f64, half));
    }

    pub fn spawnKind(self: *Game, kind: u8, parent: Entity, vx: i32, vy: i32, x: i32, y: i32, parameter: u16) bool {
        if (x < 0 or x >= W or y < 0 or y >= H) return false;

        var available = false;
        var points: usize = 0;

        for (self.entities) |entity| {
            if (!entity.active) available = true else if (entity.visual != null and entity.visual.?.point != 0) {
                points += 1;
            }
        }

        if (!available or ((kind == 5 or kind == 15 or kind == 20) and points > 150)) return false;

        var visual = sprites.effect(kind) orelse return false;

        if (kind == 8) {
            visual.period = @intCast(self.rng.below(3) + 1);
            visual.bank = @intCast(self.rng.below(3) * 36);
            visual.emit_period = self.rng.below(10) + 6;
        }

        if (kind == 27) visual.emit_period = 20 + self.rng.below(6);
        if (kind == 15) visual.point = parameter +% 1;
        if (kind == 22) visual.extra = @truncate(parameter +% 1);
        if (kind == 22 or kind == 32) visual.life = @intCast(1000 + self.rng.below(600));
        if (kind == sprites.effect_28.kind) visual.bank = @intCast(parent.owner * sprites.effect_28.frames);

        return self.spawn(.{
            .active = true,
            .visual = visual,
            .owner = parent.owner,
            .weapon = parent.weapon,
            .x = x * scale,
            .y = y * scale,
            .vx = if (kind == 13 or kind == 11) 0 else vx,
            .vy = if (kind == 13 or kind == 11) 0 else vy,
            .gravity = visual.gravity,
            .damage = @as(f32, @floatFromInt(visual.damage)) / 10.0,
            .radius = visual.radius,
            .life = visual.life,
        });
    }

    fn particle(self: *Game, visual: sprites.Sprite, parent: Entity, vx: i32, vy: i32, x: i32, y: i32) void {
        _ = self.spawnKind(@intCast(visual.kind), parent, vx, vy, x, y, if (visual.kind == 15) visual.point - 1 else 0);
    }

    fn emitParticle(self: *Game, parent: Entity, visual: sprites.Sprite) void {
        self.constructor_owner = parent.owner;
        const child = sprites.effect(visual.emit) orelse return;
        const jitter: f32 = @floatFromInt(visual.emit_jitter);
        const vx = self.randomVelocity(@divTrunc(parent.vx, 4), jitter / 100.0 * 1024.0);
        const vy = self.randomVelocity(@divTrunc(parent.vy, 4), jitter / 200.0 * 1024.0);
        self.particle(child, parent, vx, vy, parent.x >> position_fraction_bits, parent.y >> position_fraction_bits);
    }

    pub fn reloadTicks(self: *const Game, weapon: u8) u16 {
        const divisor: u32 = @backingInt(self.reload_speed);
        const duration: u32 = self.assets.weapons[weapon].reload;
        return @intCast((duration + divisor - 1) / divisor);
    }

    pub fn beginReload(self: *Game, i: usize) void {
        const p = &self.players[i];
        const slot = &p.weapons[p.slot];
        if (p.reload != 0 or (slot.clips == 0 and !self.unlimited_clips)) return;

        if (!self.unlimited_clips) slot.clips -= 1;
        p.reload = self.reloadTicks(slot.id);
        slot.ammo = self.assets.weapons[slot.id].ammo;
    }

    pub fn spawn(self: *Game, entity: Entity) bool {
        for (&self.entities) |*slot| if (!slot.active) {
            slot.* = entity;

            if (slot.legacy_bounds == null) if (slot.visual) |v| {
                slot.legacy_bounds = if (v.light != 0) v.light else @max(v.width, v.height) / 2;
            };

            return true;
        };

        return false;
    }

    fn randomScalar(self: *Game, strength: f32) f64 {
        const half: f32 = strength * scale;

        return @as(f64, @floatFromInt(self.rng.below(@intFromFloat(half * 2)))) - @as(f64, half);
    }

    pub fn dig(self: *Game, i: usize) void {
        const p = &self.players[i];
        if (p.cooldown != 0) return;

        const x = p.px();
        const y = p.py();

        for (0..100) |_| {
            const vy: i32 = @intFromFloat(self.randomScalar(0.8));
            const vx: i32 = if (p.facing > 0)
                -600
            else
                @intFromFloat(@as(f32, @floatCast(self.randomScalar(0.3) + 600.0)));
            const px = x - 11 + @as(i32, @intCast(self.rng.below(22)));
            const py = y - 10 + @as(i32, @intCast(self.rng.below(20)));

            if (self.world.at(px, py) != 0 and px >= 0 and px < W and py >= 0 and py < H) {
                _ = self.spawnKind(15, .{ .owner = i }, vx, vy, px, py, self.world.foreground[@intCast(py * W + px)]);
            }
        }

        const d = direction(p.*);
        const dx: i32 = @intFromFloat(d[0] * 3);
        const dy: i32 = @intFromFloat(d[1] * 4);
        _ = self.world.carveMask(self.assets, x + dx, y + dy + 1, 12, @intCast(self.rng.below(6)));
        const pitch = 3000 - @as(i32, @intCast(self.rng.below(6000)));
        self.soundWith(32, x, 63, pitch);
        p.cooldown = Player.dig_ticks;

        for (self.players, self.modes, 0..) |other, mode, j| {
            if (mode == .off or j == i) continue;

            const ox: f64 = @floatFromInt(other.px() - x);
            const oy: f64 = @floatFromInt(other.py() - y);
            if (@as(i32, @intFromFloat(@sqrt(ox * ox + oy * oy))) >= 12) continue;

            for (0..16) |_| {
                const vy: i32 = @intFromFloat(self.randomScalar(0.8));
                const vx: i32 = if (p.facing > 0)
                    800
                else
                    @intFromFloat(@as(f32, @floatCast(self.randomScalar(0.2) + 800.0)));
                const px: i32 = @intFromFloat(self.randomScalar(6) + @as(f32, @floatFromInt(other.x)));
                const py: i32 = @intFromFloat(self.randomScalar(6) + @as(f32, @floatFromInt(other.y)));
                _ = self.spawnKind(
                    9,
                    .{ .owner = i },
                    vx,
                    vy,
                    px >> position_fraction_bits,
                    py >> position_fraction_bits,
                    0,
                );
            }

            self.hurt(j, 30, i);
            self.sound(18 + self.rng.below(3), x);
        }
    }

    pub fn hurt(self: *Game, index: usize, amount: f32, owner: usize) void {
        const p = &self.players[index];
        if (p.health <= 0 or self.modes[index] == .off) return;

        p.health -= amount;

        if (p.health <= 0) {
            p.health = 0;
            const x = p.px();
            const y = p.py();
            const parent: Entity = .{ .owner = index };
            _ = self.world.carveMask(self.assets, x, y, 20, @intCast(self.rng.below(6)));
            const kinds = [_]u8{ 8, 5, 9 };
            const counts = [_]usize{ 22, 20, 20 };
            const strengths = [_]f32{ 1.6, 1.9, 1.6 };
            const offsets = [_]i32{ 3, 1, 2 };

            for (kinds, counts, strengths, offsets) |kind, count, strength, offset| {
                for (0..count) |_| {
                    const vx = self.randomVelocity(0, strength * scale);
                    const vy = self.randomVelocity(0, strength * scale);
                    _ = self.spawnKind(
                        kind,
                        parent,
                        vx,
                        vy,
                        x + @divTrunc(vx * offset, scale),
                        y + @divTrunc(vy * offset, scale),
                        0,
                    );
                }
            }

            const pitch = 3000 - @as(i32, @intCast(self.rng.below(6000)));
            self.soundWith(11 + self.rng.below(3), x, 63, pitch);

            if (!self.unlimited_clips) for (p.weapons) |slot| {
                const vx = self.randomVelocity(0, @as(f32, 1.2) * scale);
                const vy = self.randomVelocity(0, @as(f32, 1.2) * scale);
                _ = self.spawnKind(22, parent, vx, vy, x, y, slot.id);
            };

            const vx = self.randomVelocity(0, @as(f32, 1.2) * scale);
            const vy = self.randomVelocity(0, @as(f32, 1.2) * scale);
            _ = self.spawnKind(32, parent, vx, vy, x, y, 0);
            p.deaths += 1;
            if (index != owner) self.players[owner].kills += 1 else p.kills -= 1;
            self.chooseSpawn(index);
        }
    }

    pub fn explode(self: *Game, entity: Entity) void {
        const x = entity.x >> position_fraction_bits;
        const y = entity.y >> position_fraction_bits;
        const dust_count = 6 + self.rng.below(8);

        for (0..dust_count) |_| {
            const vx = self.randomVelocity(0, 1024.0);
            const vy = self.randomVelocity(0, 1024.0);
            const px = x + self.rng.range(-5, 5);
            const py = y + self.rng.range(-5, 5);

            if (self.world.at(px, py) == 0) {
                const color = self.world.foreground[@intCast(py * W + px)];
                _ = self.spawnKind(15, entity, vx, vy, px, py, color);
            }
        }

        const flat = (@as(i64, entity.y) * W + entity.x) >> position_fraction_bits;
        const material = if (flat >= 0 and flat < art.pixels) self.world.material[@intCast(flat)] else 0;
        const offset: i32 = if (material == 0) -1000 else if (material == 2) 4000 else 0;
        const pitch = offset + 1000 - @as(i32, @intCast(self.rng.below(2000)));
        const mask: u8 = @intCast(self.rng.below(6));
        const cut_radius: u8 = @intFromFloat(
            extended(@as(f128, @floatFromInt(entity.radius)) * @as(f128, @as(f64, 0.9))),
        );
        _ = self.world.carveMask(self.assets, x, y, cut_radius, mask);

        if (entity.radius > 28) {
            self.soundWith(4, x, 64, pitch);
            self.soundWith(4, x, 64, pitch);
            self.flash +|= @intCast(entity.radius * 2);
        } else {
            const volume: u8 = @intCast(50 + self.rng.below(14));
            const id = if (entity.radius > 12) 1 + self.rng.below(3) else 0;
            self.soundWith(id, x, volume, pitch);
            if (entity.radius > 12) self.flash +|= @intCast(@divTrunc(entity.radius, 2));
        }

        if (entity.visual) |visual| {
            if (visual.burst_kind > 0) {
                for (0..visual.burst_count) |_| {
                    self.constructor_owner = entity.owner;
                    const vx = self.randomVelocity(0, 1.6 * 1024.0);
                    const vy = self.randomVelocity(0, 1.6 * 1024.0);
                    const px = x + self.rng.range(-5, 5);
                    const py = y + self.rng.range(-5, 5);
                    if (self.world.at(px, py) == 0) _ = self.spawnKind(visual.burst_kind, entity, vx, vy, px, py, 0);
                }
            }
        }

        const radius: u8 = @intCast(@divTrunc(entity.radius * 3, 2));
        const cloud: sprites.Sprite = .{
            .kind = sprites.cloud_kind,
            .width = @as(u16, radius) * 2,
            .height = @as(u16, radius) * 2,
            .radius = radius,
            .frames = 30,
            .period = 1,
            .life = 30,
            .death = 1,
            .light = if (radius == 0) 0 else @intCast(@divTrunc(@as(u16, radius) * 6 - 1, 5)),
        };

        _ = self.spawn(.{
            .active = true,
            .style = .blast,
            .visual = cloud,
            .owner = entity.owner,
            .weapon = entity.weapon,
            .x = x * scale,
            .y = y * scale,
            .life = 30,
            .radius = radius,
        });
        const reach = extended(@as(f128, @floatFromInt(entity.radius)) * @as(f128, @as(f64, 1.6)));

        for (self.players, self.modes, 0..) |p, mode, i| {
            if (mode == .off) continue;

            const dx: f64 = @floatFromInt(p.px() - x);
            const dy: f64 = @floatFromInt(p.py() - y);
            const distance: i32 = @intFromFloat(@sqrt(dx * dx + dy * dy));

            if (@as(f128, @floatFromInt(distance)) < reach) {
                self.players[i].vx += @divTrunc(p.x - entity.x, distance + 5);
                self.players[i].vy += @divTrunc(p.y - entity.y, distance + 5);
                self.hurt(i, @as(f32, @floatFromInt(entity.radius)) * 0.5, entity.owner);
            }
        }
    }

    pub fn legacyScale(self: *const Game, diameter: i32, offset: i32) u8 {
        if (diameter < 100) return @intCast(@divTrunc(offset * 100, diameter));

        // The DOS scaler's rows >=100 overlap the packed sprite pool.
        const address: usize = @intCast(diameter * 100 + offset - 10000);
        const slot = address / 82;
        if (slot >= self.entities.len) return 0;

        const bytes = self.entities[slot].originalBytes(self.assets);

        return bytes[address % 82];
    }

    pub fn impactStamp(self: *Game, entity: Entity) void {
        const visual = entity.visual.?;
        const x = entity.x >> position_fraction_bits;
        const y = entity.y >> position_fraction_bits;

        if (visual.point != 0) {
            if (x >= 0 and x < W and y >= 0 and y < H)
                self.world.foreground[@intCast(y * W + x)] = @truncate(visual.point);
        } else if (visual.width != 0 and visual.height != 0) {
            const count = @as(usize, visual.width) * visual.height;
            const at = (@as(usize, entity.frame) + visual.bank) * count;
            const data = self.assets.entries[visual.entry];
            if (at + count <= data.len) self.world.stampRect(
                data[at..][0..count],
                x - @as(i32, visual.width / 2),
                y - @as(i32, visual.height / 2),
                1,
                visual.width,
            );
        }

        if (visual.impact_sound != 0) self.sound(visual.impact_sound, x);
    }

    fn bounceVelocity(self: *Game, velocity: i32, base: u32, divisor: u8) i32 {
        const multiplier = self.rng.below(3) + base;
        const ratio = extended(@as(f128, @floatFromInt(divisor)) / @as(f128, @floatFromInt(multiplier)));

        return @intFromFloat(extended(@as(f128, @floatFromInt(velocity)) / ratio));
    }

    fn extended(value: f128) f128 {
        // Round the software quad result to the x87's 64-bit significand.
        // This also preserves integer-boundary truncation on WebAssembly.
        const bits: u128 = @bitCast(value);
        const unit: u128 = @as(u128, 1) << 49;
        const low = bits & (unit - 1);
        var rounded = bits & ~(unit - 1);
        if (low > unit / 2 or (low == unit / 2 and rounded & unit != 0)) rounded += unit;

        return @bitCast(rounded);
    }

    fn updateSprite(self: *Game, index: usize) void {
        const e = &self.entities[index];
        var visual = e.visual.?;
        const x = e.x >> position_fraction_bits;
        const y = e.y >> position_fraction_bits;

        if (x < 0 or x >= W or y < 0 or y >= H) {
            e.active = false;

            return;
        }

        if (self.world.at(x, y) != 0) {
            switch (visual.terrain) {
                1 => {
                    self.explode(e.*);
                    e.active = false;
                },
                2 => {
                    e.vx = 0;
                    e.vy = 0;
                    visual.frames = 0;
                    e.visual = visual;
                },
                3 => {
                    self.impactStamp(e.*);
                    e.active = false;
                },
                4 => {
                    const p = &self.players[e.owner];
                    p.vx = @divTrunc(p.vx + @divTrunc(e.x - p.x, 50), 2);
                    p.vy = @divTrunc(p.vy + @divTrunc(e.y - p.y, 50), 2);
                    self.sound(7, x);
                    e.active = false;
                },
                5 => e.active = false,
                6 => {
                    e.vx = 0;
                    e.vy = 0;
                },
                else => {},
            }
        }

        if (visual.bounce != 0) {
            var bounced = false;

            if (self.world.at(x - 1, y) != 0 or self.world.at(x + 1, y) != 0) {
                e.x -= e.vx;
                e.vx = -e.vx;
                e.vx = self.bounceVelocity(e.vx, 5, visual.bounce);
                e.vy = self.bounceVelocity(e.vy, 10, visual.bounce);
                bounced = true;
            }

            if (self.world.at(x, y - 1) != 0 or self.world.at(x, y + 1) != 0) {
                e.y -= e.vy;
                e.vy = -e.vy;
                e.vx = self.bounceVelocity(e.vx, 10, visual.bounce);
                e.vy = self.bounceVelocity(e.vy, 5, visual.bounce);
                bounced = true;
            }

            if (bounced) {
                if (@abs(e.vx) > 200 or @abs(e.vy) > 200)
                    self.soundWith(visual.bounce_sound, x, @intCast(30 + self.rng.below(30)), 0);
                visual.period +%= visual.bounce >> 3;
                e.visual = visual;
            }
        }

        if (visual.contact != 0) {
            for (self.players, self.modes, 0..) |p, mode, i| {
                if (mode == .off or p.health <= 0) continue;

                const dx = p.px() - x;
                const dy = p.py() - (y + visual.contact_y);
                if (dx * dx + dy * dy >= 64) continue;
                if (visual.kind == 18 and i == e.owner) break;

                switch (visual.contact) {
                    1 => {
                        const count = self.rng.below(4) + 1;

                        for (0..count) |_| {
                            const vx: i32 = @intFromFloat(
                                @as(f64, @floatFromInt(e.vx)) /
                                    (@as(f64, @floatFromInt(self.rng.below(30))) / 10.0 + 1.0),
                            );
                            const vy: i32 = @intFromFloat(
                                @as(f64, @floatFromInt(e.vy)) /
                                    (@as(f64, @floatFromInt(self.rng.below(30))) / 10.0 + 1.0),
                            );
                            const kind: u8 = if (self.rng.below(10) == 1) 8 else 9;
                            _ = self.spawnKind(kind, e.*, vx, vy, x, y, 0);
                        }

                        self.hurt(i, e.damage, e.owner);
                        self.players[i].vx = @divTrunc(p.vx * 3 + e.vx, 4);
                        self.players[i].vy = @divTrunc(p.vy * 3 + e.vy, 4);

                        if (self.rng.below(3) == 1) {
                            const pitch = 3000 - @as(i32, @intCast(self.rng.below(6000)));
                            const sound_id = self.rng.below(3) + 18;
                            self.soundWith(sound_id, x, 60, pitch);
                        }

                        e.active = false;
                    },
                    2 => {
                        self.explode(e.*);
                        e.active = false;
                    },
                    3 => {
                        if (visual.extra >= 100) {
                            self.players[i].health = @min(
                                100,
                                p.health + @as(f32, @floatFromInt(self.rng.below(20) + 10)),
                            );
                            self.soundWith(28, x, 60, 0);
                            e.active = false;
                        } else for (&self.players[i].weapons) |*slot| {
                            if (@as(u16, slot.id) + 1 == visual.extra) {
                                slot.clips +%= @intCast(self.rng.below(8) + 2);
                                self.soundWith(28, x, 60, 0);
                                e.active = false;
                            }
                        }
                    },
                    4 => {
                        const owner = &self.players[e.owner];
                        const fx = @divTrunc(p.x - owner.x, 50);
                        const fy = @divTrunc(p.y - owner.y, 50);
                        owner.vx = @divTrunc(owner.vx + fx, 2);
                        owner.vy = @divTrunc(owner.vy + fy, 2);
                        self.players[i].vx = @divTrunc(self.players[i].vx - fx, 2);
                        self.players[i].vy = @divTrunc(self.players[i].vy - fy, 2);
                        self.soundWith(7, x, 60, 0);
                        e.active = false;
                    },
                    else => {},
                }
            }
        }

        e.age +|= 1;

        if (visual.emit > 0) {
            e.emit_clock +%= 1;

            if (e.emit_clock > visual.emit_period) {
                e.emit_clock = 0;
                self.emitParticle(e.*, visual);
            }
        }

        visual = e.visual.?;

        if (e.life > 0) {
            e.life -= 1;

            if (e.life == 0) {
                if (visual.death == 2) self.explode(e.*) else if (visual.death == 3) self.impactStamp(e.*);
                e.active = false;
            }
        }

        if (visual.special == 1) {
            for (self.players, self.modes, 0..) |p, mode, i| {
                if (mode == .off or p.health <= 0 or i == e.owner or
                    @abs(p.y - e.y) >= 3072 or @abs(p.x - e.x) >= 122880) continue;

                e.vy = 0;
                e.vx = if (p.x < e.x) -4096 else 4096;
                e.frame = if (p.x < e.x) 17 else 0;
                e.gravity = 0;
                visual.gravity = 0;
                visual.drag = 0;
                visual.terrain = 1;
                visual.emit = 13;
                visual.emit_period = 5;
                visual.special = 0;
                visual.frames = 0;
                e.x += e.vx;
                e.visual = visual;
                self.soundWith(29, e.x >> position_fraction_bits, 60, 0);
            }
        }

        e.glide(visual.drag, self.world.at(x, y) == 0);

        if (visual.frames > 0) {
            e.frame_clock +%= 1;

            if (e.frame_clock > visual.period) {
                e.frame_clock = 0;
                e.frame = (e.frame + 1) % visual.frames;
                if (visual.special == 10) e.frame = @intCast(self.rng.below(sprites.effect_28.frames));
            }
        }
    }

    pub fn updateEntities(self: *Game) void {
        for (0..pool_size) |index| {
            if (!self.entities[index].active) continue;

            var e = self.entities[index];

            if (e.visual != null) {
                self.updateSprite(index);
                continue;
            }

            e.age +|= 1;
            if (e.life > 0) e.life -= 1;

            if (e.life == 0) {
                self.entities[index].active = false;
                continue;
            }

            e.vy = std.math.clamp(e.vy + e.gravity, -8000, 8000);
            const steps: i32 = @intCast(@max(@abs(e.vx), @abs(e.vy)) / @as(u32, scale) + 1);
            var removed = false;
            var step: i32 = 0;

            while (step < steps) : (step += 1) {
                e.x += @divTrunc(e.vx, steps);
                e.y += @divTrunc(e.vy, steps);
                const x = e.x >> position_fraction_bits;
                const y = e.y >> position_fraction_bits;

                if (x < 0 or x >= W or y < 0 or y >= H) {
                    removed = true;
                    break;
                }

                if (self.world.at(x, y) != 0) {
                    if (e.style == .blood or e.style == .debris) self.world.foreground[@intCast(y * W + x)] = e.color;
                    removed = true;
                    break;
                }
            }

            if (!removed) self.entities[index] = e else self.entities[index].active = false;
        }
    }
};
