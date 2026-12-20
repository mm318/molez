const std = @import("std");
const molez = @import("molez");
const original_game = @import("reference_game.zig");

const Particle = struct {
    slot: usize,
    kind: u16,
    x: i32,
    y: i32,
    vx: i32,
    vy: i32,
    frame: u16,
    raw: []const u8,
};

const PlayerState = struct {
    x: i32,
    y: i32,
    vx: i32,
    vy: i32,
    health: f32,
    weapons: []const struct {
        id: u8,
        ammo: u16,
        clips: u16,
    },
};

fn particle(reference: Particle, assets: *const molez.assets.Assets) !molez.game.Entity {
    var raw: [82]u8 = undefined;
    _ = try std.fmt.hexToBytes(&raw, reference.raw);
    var visual: molez.sprites.Sprite = .{
        .kind = reference.kind,
        .width = molez.assets.u16le(&raw, 23),
        .height = molez.assets.u16le(&raw, 25),
        .blend = raw[22],
        .period = molez.assets.u16le(&raw, 27),
        .frames = molez.assets.u16le(&raw, 29),
        .life = molez.assets.u16le(&raw, 35),
        .death = molez.assets.u16le(&raw, 37),
        .gravity = std.mem.readInt(i32, raw[39..43], .little),
        .damage = molez.assets.u32le(&raw, 43),
        .radius = raw[47],
        .impact_sound = raw[48],
        .contact_y = @bitCast(raw[49]),
        .terrain = raw[50],
        .contact = raw[51],
        .emit = raw[52],
        .bounce = raw[53],
        .bounce_sound = raw[54],
        .emit_period = molez.assets.u32le(&raw, 59),
        .emit_jitter = molez.assets.u32le(&raw, 63),
        .burst_count = raw[67],
        .burst_kind = raw[68],
        .extra = raw[69],
        .drag = raw[70],
        .light = raw[71],
        .light_color = raw[72],
        .point = molez.assets.u16le(&raw, 73),
        .special = molez.assets.u16le(&raw, 75),
    };

    const bitmap = molez.assets.u32le(&raw, 18);

    if (bitmap != 0) {
        // Interpret bitmap pointers from the independently verified reference run.
        const offset = bitmap - 0x3ad038;

        for (assets.entries, 0..) |entry, i| {
            const start = @intFromPtr(entry.ptr) - @intFromPtr(assets.archive.ptr);

            if (offset >= start and offset < start + entry.len) {
                visual.entry = @intCast(i);
                visual.bank = @intCast((offset - start) / (@as(usize, visual.width) * visual.height));
                break;
            }
        }
    }

    visual.period = molez.assets.u16le(&raw, 27);
    visual.frames = molez.assets.u16le(&raw, 29);
    visual.point = molez.assets.u16le(&raw, 73);
    visual.extra = raw[69];

    return .{
        .active = true,
        .visual = visual,
        .x = reference.x,
        .y = reference.y,
        .vx = reference.vx,
        .vy = reference.vy,
        .frame = reference.frame,
        .frame_clock = molez.assets.u16le(&raw, 33),
        .emit_clock = molez.assets.u32le(&raw, 55),
        .life = molez.assets.u16le(&raw, 35),
        .gravity = visual.gravity,
        .damage = @as(f32, @floatFromInt(visual.damage)) / 10.0,
        .radius = visual.radius,
        .owner = raw[77],
    };
}

fn configurePlayers(game: *molez.game.Game, states: []const PlayerState) void {
    game.enabled = .{ true, true, false, false };

    for (states, 0..) |state, i| {
        const p = &game.players[i];
        p.x = state.x;
        p.y = state.y;
        p.vx = state.vx;
        p.vy = state.vy;
        p.health = state.health;

        for (state.weapons, &p.weapons) |slot, *destination|
            destination.* = .{ .id = slot.id, .ammo = slot.ammo, .clips = slot.clips };
    }
}

fn checkPlayers(game: *const molez.game.Game, states: []const PlayerState) !void {
    for (states, game.players[0..states.len]) |expected, actual| {
        try std.testing.expectEqual(expected.x, actual.x);
        try std.testing.expectEqual(expected.y, actual.y);
        try std.testing.expectEqual(expected.vx, actual.vx);
        try std.testing.expectEqual(expected.vy, actual.vy);
        try std.testing.expectEqual(expected.health, actual.health);

        for (expected.weapons, actual.weapons) |a, b| {
            try std.testing.expectEqual(a.ammo, b.ammo);
            try std.testing.expectEqual(a.clips, b.clips);
        }
    }
}

fn checkParticles(game: *const molez.game.Game, expected: []const Particle) !void {
    var count: usize = 0;

    for (game.entities) |e| count += @intFromBool(e.active);
    try std.testing.expectEqual(expected.len, count);

    for (expected) |reference| {
        const e = game.entities[reference.slot];
        var raw: [82]u8 = undefined;
        _ = try std.fmt.hexToBytes(&raw, reference.raw);
        try std.testing.expect(e.active);
        try std.testing.expectEqual(reference.kind, e.visual.?.kind);
        try std.testing.expectEqual(reference.x, e.x);
        try std.testing.expectEqual(reference.y, e.y);
        try std.testing.expectEqual(reference.vx, e.vx);
        try std.testing.expectEqual(reference.vy, e.vy);
        try std.testing.expectEqual(reference.frame, e.frame);
        try std.testing.expectEqual(molez.assets.u16le(&raw, 35), e.life);
        try std.testing.expectEqual(molez.assets.u16le(&raw, 33), e.frame_clock);
        try std.testing.expectEqual(molez.assets.u32le(&raw, 55), e.emit_clock);
        try std.testing.expectEqual(molez.assets.u16le(&raw, 27), e.visual.?.period);
        try std.testing.expectEqual(raw[71], e.visual.?.light);
        try std.testing.expectEqual(molez.assets.u16le(&raw, 73), e.visual.?.point);
    }
}

pub fn entities() !void {
    const allocator = std.testing.allocator;

    const Step = struct {
        tick: usize,
        sprites: []const Particle,
        players: []const PlayerState,
        rng: u32,
    };

    const Case = struct {
        name: []const u8,
        initial: Particle,
        players: []const PlayerState,
        steps: []const Step,
        foreground_sha256: []const u8,
        material_sha256: []const u8,
    };

    const fixture = try std.json.parseFromSlice(
        []const Case,
        allocator,
        @embedFile("fixtures/dos-entities.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);

    for (fixture.value) |case| {
        game.* = original_game.init(&assets);
        @memset(&game.entities, .{});
        @memset(&game.world.material, 0);
        @memset(&game.world.foreground, 12);
        @memset(game.world.material[250 * 640 .. 255 * 640], 1);

        for (180..280) |y| {
            game.world.material[y * 640 + 401] = 1;
            game.world.foreground[y * 640 + 401] = 1;
        }

        configurePlayers(game, case.players);
        game.entities[0] = try particle(case.initial, &assets);
        game.rng.state = 1;

        for (case.steps) |step| {
            game.updateEntities();
            errdefer std.debug.print(
                "Entity parity failed: {s}, tick {d}, rng {x}/{x}\n",
                .{ case.name, step.tick, game.rng.state, step.rng },
            );
            try checkParticles(game, step.sprites);
            try checkPlayers(game, step.players);
            try std.testing.expectEqual(step.rng, game.rng.state);
        }

        var hash: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(&game.world.foreground, &hash, .{});
        const foreground = std.fmt.bytesToHex(hash, .lower);
        std.crypto.hash.sha2.Sha256.hash(&game.world.material, &hash, .{});
        const material = std.fmt.bytesToHex(hash, .lower);
        errdefer std.debug.print("Entity world parity failed: {s}\n", .{case.name});
        try std.testing.expectEqualStrings(case.foreground_sha256, &foreground);
        try std.testing.expectEqualStrings(case.material_sha256, &material);
    }
}

pub fn worlds() !void {
    const allocator = std.testing.allocator;

    const Reference = struct {
        scene: []const u8,
        seed: u32,
        rng_after: u32,
        foreground_sha256: []const u8,
        material_sha256: []const u8,
    };

    const fixture = try std.json.parseFromSlice(
        []const Reference,
        allocator,
        @embedFile("fixtures/dos-worlds.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const world = try allocator.create(molez.game.World);
    defer allocator.destroy(world);

    for (fixture.value) |reference| {
        var found = false;

        for (assets.scenes) |scene| {
            if (!std.mem.eql(u8, scene.name(), reference.scene)) continue;

            found = true;
            var rng: molez.game.Rng = .{ .state = reference.seed };
            world.generate(&assets, scene, &rng);
            var hash: [32]u8 = undefined;
            std.crypto.hash.sha2.Sha256.hash(&world.foreground, &hash, .{});
            const foreground = std.fmt.bytesToHex(hash, .lower);
            std.crypto.hash.sha2.Sha256.hash(&world.material, &hash, .{});
            const material = std.fmt.bytesToHex(hash, .lower);
            errdefer std.debug.print(
                "World parity failed: {s}, seed {x}, rng {x}/{x}\n",
                .{ reference.scene, reference.seed, rng.state, reference.rng_after },
            );
            try std.testing.expectEqual(reference.rng_after, rng.state);
            try std.testing.expectEqualStrings(reference.foreground_sha256, &foreground);
            try std.testing.expectEqualStrings(reference.material_sha256, &material);
        }

        try std.testing.expect(found);
    }
}

pub fn movement() !void {
    const allocator = std.testing.allocator;

    const State = struct {
        x: i32,
        y: i32,
        vx: i32,
        vy: i32,
        health: f32,
        frame: u32 = 0,
        walking: u8 = 0,
        grounded: u8 = 0,
    };

    const Case = struct {
        name: []const u8,
        strict: bool,
        initial: State,
        steps: []const State,
    };

    const fixture = try std.json.parseFromSlice(
        struct { rectangles: []const [5]i32, cases: []const Case },
        allocator,
        @embedFile("fixtures/dos-movement.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);

    for (fixture.value.cases) |case| {
        game.* = original_game.init(&assets);
        game.strict_collision = case.strict;
        @memset(&game.world.material, 0);

        for (fixture.value.rectangles) |rect| {
            for (@intCast(rect[1])..@intCast(rect[1] + rect[3])) |y| {
                for (@intCast(rect[0])..@intCast(rect[0] + rect[2])) |x|
                    game.world.material[y * 640 + x] = @intCast(rect[4]);
            }
        }

        const p = &game.players[0];
        p.x = case.initial.x;
        p.y = case.initial.y;
        p.vx = case.initial.vx;
        p.vy = case.initial.vy;
        p.health = case.initial.health;
        p.walking = case.initial.walking;
        p.animation = case.initial.frame;

        for (case.steps, 0..) |expected, tick| {
            game.movePlayer(0, false);
            errdefer std.debug.print(
                "Movement parity failed: {s}, strict={}, tick {d}\n",
                .{ case.name, case.strict, tick },
            );
            try std.testing.expectEqual(expected.x, p.x);
            try std.testing.expectEqual(expected.y, p.y);
            try std.testing.expectEqual(expected.vx, p.vx);
            try std.testing.expectEqual(expected.vy, p.vy);
            try std.testing.expectEqual(expected.frame, p.animation);
            try std.testing.expectEqual(expected.walking, p.walking);
            try std.testing.expectEqual(expected.grounded != 0, p.grounded);
        }
    }
}

pub fn spawns() !void {
    const allocator = std.testing.allocator;

    const Spawn = struct {
        seed: u32,
        before: PlayerState,
        after: PlayerState,
        rng: u32,
        sprites: []const Particle,
    };

    const fixture = try std.json.parseFromSlice(
        []const Spawn,
        allocator,
        @embedFile("fixtures/dos-spawns.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);

    for (fixture.value) |sample| {
        game.* = original_game.init(&assets);
        @memset(&game.world.material, 0);
        @memset(game.world.material[250 * 640 .. 255 * 640], 1);

        for (180..280) |y| game.world.material[y * 640 + 401] = 1;
        configurePlayers(game, &.{ sample.before, sample.before });
        game.rng.state = sample.seed;
        game.chooseSpawn(0);
        errdefer std.debug.print("Spawn parity failed: seed {x}\n", .{sample.seed});
        try checkPlayers(game, &.{sample.after});
        try checkParticles(game, sample.sprites);
        try std.testing.expectEqual(sample.rng, game.rng.state);
        try std.testing.expectEqual(@as(u16, 200), game.players[0].respawn);
    }
}

pub fn music() !void {
    const allocator = std.testing.allocator;

    const Song = struct { name: []const u8, states: []const [132]u32 };
    const fixture = try std.json.parseFromSlice([]const Song, allocator, @embedFile("fixtures/dos-music.json"), .{});
    defer fixture.deinit();
    defer molez.tracker.deinit();

    for (fixture.value, molez.assets.data.music) |song, bytes| {
        try molez.tracker.load(bytes);
        var channels: usize = 0;

        for (bytes[64..96]) |setting| channels += @intFromBool(setting < 16);

        for (song.states, 0..) |expected, tick| {
            molez.tracker.tick();
            const actual = molez.tracker.state();
            errdefer std.debug.print("Music parity failed: {s}, tick {d}\n", .{ song.name, tick });
            try std.testing.expectEqualSlices(u32, expected[0..4], actual[0..4]);

            for (0..channels) |channel| {
                const at = 4 + channel * 4;
                errdefer std.debug.print(
                    "Music channel {d}: expected {any}, actual {any}\n",
                    .{ channel, expected[at..][0..4], actual[at..][0..4] },
                );
                try std.testing.expectEqual(expected[at + 3], actual[at + 3]);
                if (expected[at + 3] & 1 != 0)
                    try std.testing.expectEqualSlices(u32, expected[at..][0..3], actual[at..][0..3]);
            }
        }
    }
}

pub fn explosions() !void {
    const allocator = std.testing.allocator;

    const Explosion = struct {
        kind: u16,
        terrain: u8,
        initial: Particle,
        players: []const PlayerState,
        after: []const PlayerState,
        sprites: []const Particle,
        rng: u32,
        flash: u32,
        foreground_sha256: []const u8,
        material_sha256: []const u8,
    };

    const fixture = try std.json.parseFromSlice(
        []const Explosion,
        allocator,
        @embedFile("fixtures/dos-explosions.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);

    for (fixture.value) |sample| {
        game.* = original_game.init(&assets);
        @memset(&game.world.material, sample.terrain);
        @memset(&game.world.foreground, 12);
        configurePlayers(game, sample.players);
        game.rng.state = 1;
        game.entities[0] = try particle(sample.initial, &assets);
        game.explode(game.entities[0]);
        errdefer std.debug.print(
            "Explosion parity failed: kind {d}, terrain {d}, rng {x}/{x}\n",
            .{ sample.kind, sample.terrain, game.rng.state, sample.rng },
        );
        try checkParticles(game, sample.sprites);
        try checkPlayers(game, sample.after);
        try std.testing.expectEqual(sample.rng, game.rng.state);
        try std.testing.expectEqual(sample.flash, game.flash);
        var hash: [32]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(&game.world.foreground, &hash, .{});
        const foreground = std.fmt.bytesToHex(hash, .lower);
        std.crypto.hash.sha2.Sha256.hash(&game.world.material, &hash, .{});
        const material = std.fmt.bytesToHex(hash, .lower);
        try std.testing.expectEqualStrings(sample.foreground_sha256, &foreground);
        try std.testing.expectEqualStrings(sample.material_sha256, &material);
    }
}

pub fn pcm() !void {
    const allocator = std.testing.allocator;

    const Event = struct {
        chunk: usize,
        id: usize,
        x: i32,
        volume: u8,
        pitch: i32,
    };

    const Song = struct {
        name: []const u8,
        offset: usize,
        events: []const Event,
    };

    const fixture = try std.json.parseFromSlice(
        []const Song,
        allocator,
        @embedFile("fixtures/dos-pcm.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    const reference = @embedFile("fixtures/dos-pcm.bin");
    defer molez.tracker.deinit();

    for (fixture.value, molez.assets.data.music) |song, bytes| {
        try molez.tracker.load(bytes);

        for (0..8) |chunk| {
            for (song.events) |event| {
                if (event.chunk != chunk) continue;

                const pan: u8 = @intFromFloat(@as(f64, @floatFromInt(event.x)) / 2.55);
                molez.tracker.effect(
                    molez.assets.data.sounds[event.id],
                    @intCast(22050 + event.pitch),
                    event.volume,
                    pan,
                );
            }

            var samples: [1024]i16 = undefined;
            molez.tracker.mix(&samples, true);
            const expected = reference[song.offset + chunk * 2048 ..][0..2048];

            for (samples, 0..) |sample, index| {
                const value = std.mem.readInt(i16, expected[index * 2 ..][0..2], .little);
                errdefer std.debug.print(
                    "PCM parity failed: {s}, chunk {d}, sample {d}\n",
                    .{ song.name, chunk, index },
                );
                try std.testing.expectEqual(value, sample);
            }
        }
    }
}

pub fn largeClouds() !void {
    const allocator = std.testing.allocator;

    const Case = struct {
        name: []const u8,
        offset: usize,
        rect: [4]usize,
        seed: u32,
        rng_after: u32,
        sprites: []const Particle,
        inactive: Particle,
        cache_100: []const u8,
        cache_102: []const u8,
        legacy_records: []const Particle,
    };

    const fixture = try std.json.parseFromSlice(
        []const Case,
        allocator,
        @embedFile("fixtures/dos-large-clouds.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    const pixels = @embedFile("fixtures/dos-large-clouds.bin");
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);
    const frame = try allocator.create(molez.draw.Frame);
    defer allocator.destroy(frame);

    for (fixture.value) |case| {
        game.* = original_game.init(&assets);
        @memset(&game.world.material, 0);
        @memset(&game.entities, .{});
        game.entities[0] = try particle(case.inactive, &assets);
        game.entities[0].active = false;

        for (case.sprites) |p| game.entities[p.slot] = try particle(p, &assets);
        errdefer std.debug.print("Large cloud parity failed: {s}\n", .{case.name});
        var cache100: [100]u8 = undefined;
        var cache102: [102]u8 = undefined;
        _ = try std.fmt.hexToBytes(&cache100, case.cache_100);
        _ = try std.fmt.hexToBytes(&cache102, case.cache_102);

        for (case.legacy_records) |p| {
            game.entities[p.slot] = try particle(p, &assets);
            game.entities[p.slot].active = p.kind != 0;
        }

        game.entities[0].legacy_bounds = molez.assets.u32le(&cache100, 0);
        var preceding: [82]u8 = undefined;

        for (case.legacy_records) |p| {
            _ = try std.fmt.hexToBytes(&preceding, p.raw);
            game.entities[p.slot + 1].legacy_bounds = molez.assets.u32le(&preceding, 78);
        }

        for (cache100, 0..) |expected, i| try std.testing.expectEqual(expected, game.legacyScale(100, @intCast(i)));

        for (cache102, 0..) |expected, i| try std.testing.expectEqual(expected, game.legacyScale(102, @intCast(i)));
        @memset(&frame.indexed, 12);
        game.rng.state = case.seed;

        for (game.entities) |e| {
            if (!e.active) continue;

            const visual = e.visual.?;
            if (visual.kind == 256) frame.cloudWithGame(
                &assets,
                &game.world,
                e.x >> 10,
                e.y >> 10,
                visual.radius,
                e.frame,
                game,
            ) else frame.drawSprite(&assets, visual, e.frame, e.x >> 10, e.y >> 10);
            if (visual.light != 0) frame.light(
                &assets,
                &game.world,
                &game.rng,
                e.x >> 10,
                e.y >> 10,
                visual.light,
                visual.light_color,
            );
        }

        const x, const y, const w, const h = case.rect;
        const expected = pixels[case.offset + w * h ..][0 .. w * h];

        for (0..h) |row| try std.testing.expectEqualSlices(
            u8,
            expected[row * w ..][0..w],
            frame.indexed[(y + row) * 640 + x ..][0..w],
        );
        try std.testing.expectEqual(case.rng_after, game.rng.state);
    }
}

pub fn deaths() !void {
    const allocator = std.testing.allocator;

    const Case = struct {
        seed: u32,
        soil: u8,
        owner: usize,
        players: []const PlayerState,
        after: []const PlayerState,
        sprites: []const Particle,
        rng: u32,
        foreground_sha256: []const u8,
        material_sha256: []const u8,
    };

    const fixture = try std.json.parseFromSlice(
        []const Case,
        allocator,
        @embedFile("fixtures/dos-deaths.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);

    for (fixture.value) |case| {
        game.* = original_game.init(&assets);
        @memset(&game.entities, .{});
        @memset(&game.world.material, case.soil);
        @memset(&game.world.foreground, 12);
        configurePlayers(game, case.players);
        game.rng.state = case.seed;
        game.hurt(1, 100, case.owner);
        errdefer std.debug.print(
            "Death parity: seed {x}, soil {d}, owner {d}\n",
            .{ case.seed, case.soil, case.owner },
        );
        try checkPlayers(game, case.after);
        try checkParticles(game, case.sprites);
        try std.testing.expectEqual(case.rng, game.rng.state);
        try hashEqual(case.foreground_sha256, &game.world.foreground);
        try hashEqual(case.material_sha256, &game.world.material);
    }
}

fn hashEqual(expected: []const u8, bytes: []const u8) !void {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &digest, .{});
    const hex = std.fmt.bytesToHex(digest, .lower);
    try std.testing.expectEqualStrings(expected, &hex);
}

pub fn ticks() !void {
    const allocator = std.testing.allocator;

    const State = struct {
        x: i32,
        y: i32,
        vx: i32,
        vy: i32,
        health: f32,
        aim: i16,
        facing: i32,
        slot: usize,
        moving: u8,
        cooldown: u16,
        reload: u16,
        muzzle: u8,
        frame: u8,
        grounded: u8,
        respawn: u16,
    };

    const Step = struct {
        input: molez.game.Input,
        players: []const State,
        sprites: []const Particle,
        rng: u32,
    };

    const Fixture = struct {
        seed: u32,
        players: []const PlayerState,
        steps: []const Step,
    };

    const fixture = try std.json.parseFromSlice(
        Fixture,
        allocator,
        @embedFile("fixtures/dos-ticks.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);
    game.* = original_game.init(&assets);
    game.phase = .playing;
    @memset(&game.entities, .{});
    @memset(&game.world.material, 0);
    @memset(&game.world.foreground, 12);
    @memset(game.world.material[250 * 640 .. 255 * 640], 1);
    configurePlayers(game, fixture.value.players);

    for (&game.players) |*p| {
        p.aim = 67;
        p.facing = 1;
        p.grounded = true;
    }

    game.rng.state = fixture.value.seed;

    for (fixture.value.steps, 0..) |step, tick| {
        // The controlled DOS setup deliberately shares player one's keys.
        var shared = step.input;
        // Held actions reach both players; player one consumes edge latches.
        shared.jump = false;

        if (shared.modifier) {
            shared.left = false;
            shared.right = false;
        }

        game.update(.{ step.input, shared, .{}, .{} });
        errdefer std.debug.print("Full tick parity: {d}\n", .{tick + 1});

        for (step.players, game.players[0..step.players.len]) |a, b| {
            try std.testing.expectEqual(a.x, b.x);
            try std.testing.expectEqual(a.y, b.y);
            try std.testing.expectEqual(a.vx, b.vx);
            try std.testing.expectEqual(a.vy, b.vy);
            try std.testing.expectEqual(a.health, b.health);
            try std.testing.expectEqual(a.aim, b.aim);
            try std.testing.expectEqual(a.slot, b.slot);
            try std.testing.expectEqual(a.cooldown, b.cooldown);
            try std.testing.expectEqual(a.reload, b.reload);
            try std.testing.expectEqual(a.muzzle, b.muzzle);
            try std.testing.expectEqual(a.frame, b.animation);
            try std.testing.expectEqual(a.grounded, @intFromBool(b.grounded));
            try std.testing.expectEqual(a.moving, b.walking);
        }

        try checkParticles(game, step.sprites);
        try std.testing.expectEqual(step.rng, game.rng.state);
    }
}

pub fn presentation() !void {
    const allocator = std.testing.allocator;

    const Fade = struct {
        kind: []const u8,
        palette: []const u8,
        steps: []const []const u8,
    };

    const fades = try std.json.parseFromSlice([]const Fade, allocator, @embedFile("fixtures/dos-fades.json"), .{});
    defer fades.deinit();

    for (fades.value) |fade| {
        var target: [768]u8 = undefined;
        _ = try std.fmt.hexToBytes(&target, fade.palette);
        var palette: molez.presentation.Palette = .{};

        if (std.mem.eql(u8, fade.kind, "in")) palette.fadeTo(&target) else {
            palette.colors = target;
            palette.fadeTo(&@as([768]u8, @splat(0)));
        }

        for (fade.steps) |step| {
            palette.step();
            var expected: [768]u8 = undefined;
            _ = try std.fmt.hexToBytes(&expected, step);
            try std.testing.expectEqualSlices(u8, &expected, &palette.colors);
        }

        try std.testing.expectEqual(@as(u8, 0), palette.remaining);
    }

    var dac: molez.presentation.Palette = .{};

    for (&dac.colors, 0..) |*color, i| color.* = @intCast(i % 64);
    var indices: [256]u8 = undefined;

    for (&indices, 0..) |*v, i| v.* = @intCast(i);
    var output: [256]u32 = undefined;
    dac.apply(&indices, &output, 7);

    for (output, 0..) |value, i|
        try std.testing.expectEqual(molez.presentation.rgba(dac.colors[i * 3 ..][0..3], 7), value);

    const Case = struct {
        facing: i32,
        aim: i16,
        offset: usize,
        rng_after: u32,
    };

    const cases = try std.json.parseFromSlice([]const Case, allocator, @embedFile("fixtures/dos-muzzle.json"), .{});
    defer cases.deinit();
    const pixels = @embedFile("fixtures/dos-muzzle.bin");
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);
    const frame = try allocator.create(molez.draw.Frame);
    defer allocator.destroy(frame);

    for (cases.value) |case| {
        game.* = original_game.init(&assets);
        @memset(&game.world.material, 0);
        const p = &game.players[0];
        p.x = 320 * 1024;
        p.y = 200 * 1024;
        p.aim = case.aim;
        p.facing = if (case.facing == 0) -1 else 1;
        p.muzzle = 10;
        @memset(&frame.indexed, 12);
        game.rng.state = 1;
        frame.drawPlayer(&assets, p.*, 0);
        frame.muzzle(game, p.*, &game.rng);
        errdefer std.debug.print("Muzzle parity: facing {d}, aim {d}\n", .{ case.facing, case.aim });
        var differences: usize = 0;

        for (0..90) |row| for (0..90) |column| {
            const expected = pixels[case.offset + row * 90 + column];
            const actual = frame.indexed[(155 + row) * 640 + 275 + column];

            if (expected != actual) {
                if (differences < 8) std.debug.print(
                    "muzzle pixel {d},{d}: {d} != {d}\n",
                    .{ 275 + column, 155 + row, expected, actual },
                );
                differences += 1;
            }
        };

        if (differences > 0) {
            std.debug.print("muzzle differences {d}\n", .{differences});

            return error.MuzzleParity;
        }

        try std.testing.expectEqual(case.rng_after, game.rng.state);
    }
}

pub fn diggingAndEntry() !void {
    const allocator = std.testing.allocator;

    const Case = struct {
        facing: i32,
        soil: u8,
        players: []const PlayerState,
        after: []const PlayerState,
        sprites: []const Particle,
        rng: u32,
        foreground_sha256: []const u8,
        material_sha256: []const u8,
    };

    const cases = try std.json.parseFromSlice(
        []const Case,
        allocator,
        @embedFile("fixtures/dos-dig.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer cases.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);

    for (cases.value) |case| {
        game.* = original_game.init(&assets);
        @memset(&game.entities, .{});
        @memset(&game.world.material, case.soil);
        @memset(&game.world.foreground, 12);
        configurePlayers(game, case.players);
        game.players[0].facing = if (case.facing == 0) -1 else 1;
        game.rng.state = 1;
        game.dig(0);
        errdefer std.debug.print("Dig parity: facing {d}, soil {d}\n", .{ case.facing, case.soil });
        try checkPlayers(game, case.after);
        try checkParticles(game, case.sprites);
        try std.testing.expectEqual(case.rng, game.rng.state);
        try hashEqual(case.foreground_sha256, &game.world.foreground);
        try hashEqual(case.material_sha256, &game.world.material);
    }

    const Entry = struct {
        seed: u32,
        players: []const PlayerState,
        sprites: []const Particle,
        rng: u32,
    };

    const entries = try std.json.parseFromSlice(
        []const Entry,
        allocator,
        @embedFile("fixtures/dos-match-entry.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer entries.deinit();

    for (entries.value) |entry| {
        game.* = original_game.init(&assets);
        @memset(&game.entities, .{});
        @memset(&game.world.material, 1);
        configurePlayers(game, entry.players);
        game.rng.state = entry.seed;
        game.startMatch();
        try checkPlayers(game, entry.players);
        try checkParticles(game, entry.sprites);
        var rng: molez.game.Rng = .{ .state = entry.rng };
        _ = rng.below(2);
        try std.testing.expectEqual(rng.state, game.rng.state);

        for (game.players[0..2]) |p| {
            try std.testing.expectEqual(@as(u16, 200), p.respawn);
            try std.testing.expectEqual(@as(f32, 0), p.health);
        }
    }
}

pub fn reloadBoundary() !void {
    const allocator = std.testing.allocator;

    const State = struct { tick: usize, player: struct {
        reload: u16,
        cooldown: u16,
        slot: usize,
        weapons: []const struct {
            id: u8,
            ammo: u16,
            clips: u16,
        },
    } };
    const cases = try std.json.parseFromSlice(
        []const State,
        allocator,
        @embedFile("fixtures/dos-reload.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer cases.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);
    game.* = original_game.init(&assets);
    game.phase = .playing;
    game.enabled = .{ true, false, false, false };
    const p = &game.players[0];
    p.x = 320 * 1024;
    p.y = 200 * 1024;

    for (cases.value[0].player.weapons, &p.weapons) |a, *b| b.* = .{ .id = a.id, .ammo = a.ammo, .clips = a.clips };
    p.weapons[0].ammo = 1;
    p.weapons[0].clips += 1;
    game.fire(0);
    @memset(&game.entities, .{});
    var tick: usize = 0;

    for (cases.value) |case| {
        while (tick < case.tick) : (tick += 1) game.update(@splat(.{}));
        try std.testing.expectEqual(case.player.reload, p.reload);
        try std.testing.expectEqual(case.player.cooldown, p.cooldown);

        for (case.player.weapons, p.weapons) |a, b| {
            try std.testing.expectEqual(a.ammo, b.ammo);
            try std.testing.expectEqual(a.clips, b.clips);
        }

        p.slot = 1;
    }
}

pub fn weaponInteractions() !void {
    const allocator = std.testing.allocator;

    const Step = struct {
        tick: usize,
        players: []const PlayerState,
        sprites: []const Particle,
        rng: u32,
    };

    const Case = struct {
        weapon: u8,
        players: []const PlayerState,
        steps: []const Step,
    };

    const cases = try std.json.parseFromSlice(
        []const Case,
        allocator,
        @embedFile("fixtures/dos-weapon-interactions.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer cases.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);

    for (cases.value) |case| {
        game.* = original_game.init(&assets);
        @memset(&game.entities, .{});
        @memset(&game.world.material, 0);
        @memset(&game.world.foreground, 12);

        for (100..300) |y| {
            @memset(game.world.material[y * 640 + 340 ..][0..5], 1);
            @memset(game.world.foreground[y * 640 + 340 ..][0..5], 1);
        }

        configurePlayers(game, case.players);
        game.players[0].aim = 90;
        game.players[0].facing = 1;
        game.rng.state = 1;
        game.fire(0);

        for (case.steps) |step| {
            if (step.tick > 0) game.updateEntities();
            errdefer std.debug.print("Weapon interaction parity: id {d}, tick {d}\n", .{ case.weapon, step.tick });
            try checkPlayers(game, step.players);
            try checkParticles(game, step.sprites);
            try std.testing.expectEqual(step.rng, game.rng.state);

            for (step.sprites) |p| {
                var expected: [82]u8 = undefined;
                _ = try std.fmt.hexToBytes(&expected, p.raw);
                const actual = game.entities[p.slot].originalBytes(&assets);
                try std.testing.expectEqualSlices(u8, expected[0..78], actual[4..82]);
            }
        }
    }
}

pub fn bleeding() !void {
    const allocator = std.testing.allocator;

    const Step = struct {
        player: PlayerState,
        rng: u32,
        sounds: []const molez.game.Sound,
        sprites: []const Particle,
    };

    const Case = struct {
        health: f32,
        seed: u32,
        vx: i32,
        constructor_owner: usize,
        initial: PlayerState,
        steps: []const Step,
    };

    const cases = try std.json.parseFromSlice(
        []const Case,
        allocator,
        @embedFile("fixtures/dos-bleeding.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer cases.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);

    for (cases.value) |case| {
        game.* = original_game.init(&assets);
        @memset(&game.entities, .{});
        @memset(&game.world.material, 0);
        @memset(game.world.material[250 * 640 .. 255 * 640], 1);
        configurePlayers(game, &.{case.initial});
        game.players[1].health = 0;
        game.rng.state = case.seed;
        game.constructor_owner = case.constructor_owner;

        for (case.steps, 0..) |step, tick| {
            game.sound_count = 0;
            if (game.players[0].health > 0) game.movePlayer(0, false);
            errdefer std.debug.print("Bleeding parity: health {d}, tick {d}\n", .{ case.health, tick + 1 });
            try checkPlayers(game, &.{step.player});
            try checkParticles(game, step.sprites);
            try std.testing.expectEqual(step.rng, game.rng.state);
            try std.testing.expectEqual(step.sounds.len, game.sound_count);

            for (step.sounds, game.sounds[0..game.sound_count]) |expected, actual|
                try std.testing.expectEqual(expected, actual);

            for (step.sprites) |p| {
                var expected: [82]u8 = undefined;
                _ = try std.fmt.hexToBytes(&expected, p.raw);
                const actual = game.entities[p.slot].originalBytes(&assets);
                try std.testing.expectEqualSlices(u8, expected[0..78], actual[4..82]);
            }
        }
    }
}

pub fn reloadRates() !void {
    const allocator = std.testing.allocator;

    const State = struct { reload: u16, weapons: []const struct {
        id: u8,
        ammo: u16,
        clips: u16,
    } };

    const Case = struct {
        weapon: u8,
        delay: u16,
        before: State,
        after: State,
    };

    const cases = try std.json.parseFromSlice(
        []const Case,
        allocator,
        @embedFile("fixtures/dos-reload-rates.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer cases.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);

    for (cases.value) |case| {
        game.* = original_game.init(&assets);
        game.phase = .playing;
        game.enabled = .{ true, false, false, false };
        game.players[0].weapons[0] = .{ .id = case.weapon, .ammo = 0, .clips = assets.weapons[case.weapon].clips };
        game.beginReload(0);
        try std.testing.expectEqual(case.before.reload, assets.weapons[case.weapon].reload);
        try std.testing.expectEqual(case.delay, assets.weapons[case.weapon].delay);
        try std.testing.expectEqual(case.before.reload, game.players[0].reload);
        try std.testing.expectEqual(case.before.weapons[0].ammo, game.players[0].weapons[0].ammo);
        try std.testing.expectEqual(case.before.weapons[0].clips, game.players[0].weapons[0].clips);
        game.update(@splat(.{}));
        try std.testing.expectEqual(case.after.reload, game.players[0].reload);
    }
}
