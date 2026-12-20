const std = @import("std");
const molez = @import("molez");
const original_game = @import("reference_game.zig");

const art = molez.assets;
const sim = molez.game;
const draw = molez.draw;

const Sprite = struct {
    kind: u16,
    x: i32,
    y: i32,
    width: u16,
    height: u16,
    entry: u8,
    frame: u16,
    blend: u8,
    point: u16,
    light: u8 = 0,
    light_color: u8 = 0,
};

const Case = struct {
    name: []const u8,
    kind: []const u8,
    rect: [4]i32,
    offset: usize,
    x: i32 = 0,
    y: i32 = 0,
    font: usize = 18,
    color: u8 = 31,
    text: []const u8 = "",
    aim: i16 = 90,
    facing: i32 = 1,
    walking: u8 = 0,
    animation: u32 = 0,
    reload: u16 = 0,
    radius: i32 = 0,
    age: u16 = 0,
    variant: u8 = 0,
    rng_seed: u32 = 1,
    sprites: []const Sprite = &.{},
};

pub fn check() !void {
    const allocator = std.testing.allocator;
    var assets = try art.Assets.init(allocator);
    defer assets.deinit();
    const fixture = try std.json.parseFromSlice(
        struct { cases: []const Case },
        allocator,
        @embedFile("fixtures/dos-render.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer fixture.deinit();
    const bytes = @embedFile("fixtures/dos-render.bin");
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    const frame = try allocator.create(draw.Frame);
    defer allocator.destroy(frame);

    var different_cases: usize = 0;

    for (fixture.value.cases) |case| {
        // The redesigned HUD is covered by hud.zig rather than DOS snapshots.
        if (std.mem.eql(u8, case.kind, "hud")) continue;
        game.* = original_game.init(&assets);
        @memset(&frame.indexed, 0);
        @memset(&game.world.material, 0);
        const x: usize = @intCast(case.rect[0]);
        const y: usize = @intCast(case.rect[1]);
        const width: usize = @intCast(case.rect[2]);
        const height: usize = @intCast(case.rect[3]);
        const size = width * height;
        const input = bytes[case.offset..][0..size];
        const expected = try allocator.dupe(u8, bytes[case.offset + size ..][0..size]);
        defer allocator.free(expected);
        const material = bytes[case.offset + size * 2 ..][0..size];

        for (0..height) |row| {
            const at = (y + row) * art.width + x;
            @memcpy(frame.indexed[at..][0..width], input[row * width ..][0..width]);
            @memcpy(game.world.material[at..][0..width], material[row * width ..][0..width]);
        }

        if (std.mem.eql(u8, case.kind, "text")) {
            centerReferenceOnes(&assets, case, input, expected);
            frame.textWithFont(&assets, case.text, case.x, case.y, case.color, case.font);
        } else if (std.mem.eql(u8, case.kind, "shade")) {
            frame.shade(&assets, case.rect[0], case.rect[1], case.rect[2], case.rect[3]);
        } else if (std.mem.eql(u8, case.kind, "player")) {
            const p = &game.players[0];
            p.x = case.x * sim.scale;
            p.y = case.y * sim.scale;
            p.aim = case.aim;
            p.facing = if (case.facing == 0) -1 else 1;
            p.walking = case.walking;
            p.animation = case.animation;
            p.reload = case.reload;
            frame.drawPlayer(&assets, p.*, 0);
        } else if (std.mem.eql(u8, case.kind, "cloud")) {
            frame.cloud(&assets, &game.world, case.x, case.y, case.radius, case.age);
        } else if (std.mem.eql(u8, case.kind, "sprites")) {
            game.rng.state = case.rng_seed;

            for (case.sprites) |sprite| {
                frame.drawSprite(&assets, .{
                    .kind = sprite.kind,
                    .entry = sprite.entry,
                    .width = sprite.width,
                    .height = sprite.height,
                    .blend = sprite.blend,
                    .point = sprite.point,
                }, sprite.frame, sprite.x >> 10, sprite.y >> 10);
                if (sprite.light > 0) frame.light(
                    &assets,
                    &game.world,
                    &game.rng,
                    sprite.x >> 10,
                    sprite.y >> 10,
                    sprite.light,
                    sprite.light_color,
                );
            }
        } else if (std.mem.eql(u8, case.kind, "terrain")) {
            for (0..height) |row| {
                const at = (y + row) * art.width + x;
                @memcpy(game.world.material[at..][0..width], input[row * width ..][0..width]);
            }

            _ = game.world.carveMask(&assets, case.x, case.y, @intCast(case.radius), case.variant);
        } else return error.UnknownFixture;
        var differences: usize = 0;

        for (0..height) |row| {
            const at = (y + row) * art.width + x;
            const actual = if (std.mem.eql(u8, case.kind, "terrain"))
                game.world.material[at..][0..width]
            else
                frame.indexed[at..][0..width];

            for (actual, expected[row * width ..][0..width]) |got, want| {
                differences += @intFromBool(got != want);
            }
        }

        if (differences != 0) {
            std.debug.print("DOS fixture {s}: {d} of {d} pixels differ\n", .{ case.name, differences, size });
            different_cases += 1;
        }
    }

    if (different_cases > 0) return error.RenderParityMismatch;
}

// Preserve the captured text while applying the intentional one-pixel shift
// of digit one in the two smaller fonts. All other glyph pixels stay exact.
fn centerReferenceOnes(assets: *const art.Assets, case: Case, input: []const u8, expected: []u8) void {
    if (case.font != art.Entry.tiny_font and case.font != art.Entry.small_font) return;
    const font = assets.entries[case.font];
    const width: usize = font[0];
    const height: usize = font[1];
    const digit_one_index = 29;
    const glyph = font[2 + digit_one_index * width * height ..][0 .. width * height];

    for (case.text, 0..) |ch, cell| {
        if (ch != '1') continue;
        const left = case.x + @as(i32, @intCast(cell * (width + 1)));

        for (glyph, 0..) |pixel, i| {
            if (pixel == 0) continue;
            const x = left + @as(i32, @intCast(i % width));
            const y = case.y + @as(i32, @intCast(i / width));
            if (referencePixelOffset(case, x, y)) |at| expected[at] = input[at];
        }

        for (glyph, 0..) |pixel, i| {
            if (pixel == 0) continue;
            const x = left + @as(i32, @intCast(i % width)) + 1;
            const y = case.y + @as(i32, @intCast(i / width));
            if (referencePixelOffset(case, x, y)) |at| expected[at] = case.color;
        }
    }
}

fn referencePixelOffset(case: Case, x: i32, y: i32) ?usize {
    const left = x - case.rect[0];
    const top = y - case.rect[1];
    if (left < 0 or left >= case.rect[2] or top < 0 or top >= case.rect[3]) return null;
    return @intCast(top * case.rect[2] + left);
}

pub fn checkFire() !void {
    const allocator = std.testing.allocator;

    const Projectile = struct {
        kind: u16,
        x: i32,
        y: i32,
        vx: i32,
        vy: i32,
        gravity: i32,
        raw: []const u8,
    };

    const Shot = struct {
        weapon: u8,
        seed_before: u32,
        seed_after: u32,
        after: struct {
            vx: i32,
            vy: i32,
            cooldown: u16,
        },
        before: struct {
            x: i32,
            y: i32,
            aim: i16,
            facing: i32,
        },
        initial: []const Projectile,
    };

    const captured = try std.json.parseFromSlice(
        []const Shot,
        allocator,
        @embedFile("fixtures/dos-fire.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer captured.deinit();
    var assets = try art.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);

    for (captured.value) |shot| {
        game.* = original_game.init(&assets);
        const p = &game.players[0];
        p.x = shot.before.x;
        p.y = shot.before.y;
        p.aim = shot.before.aim;
        p.facing = if (shot.before.facing == 0) -1 else 1;
        p.weapons[0] = .{
            .id = shot.weapon,
            .ammo = assets.weapons[shot.weapon].ammo,
            .clips = assets.weapons[shot.weapon].clips,
        };

        game.rng.state = shot.seed_before;
        game.fire(0);
        var count: usize = 0;

        for (game.entities) |entity| {
            if (!entity.active) continue;

            try std.testing.expect(count < shot.initial.len);
            const original = shot.initial[count];
            try std.testing.expectEqual(original.kind, entity.visual.?.kind);
            try std.testing.expectEqual(original.x, entity.x);
            try std.testing.expectEqual(original.y, entity.y);
            try std.testing.expectEqual(original.vx, entity.vx);
            try std.testing.expectEqual(original.vy, entity.vy);
            try std.testing.expectEqual(original.gravity, entity.gravity);
            var raw: [82]u8 = undefined;
            _ = try std.fmt.hexToBytes(&raw, original.raw);
            const encoded = entity.originalBytes(&assets);
            try std.testing.expectEqualSlices(u8, raw[0..78], encoded[4..82]);
            count += 1;
        }

        try std.testing.expectEqual(shot.initial.len, count);
        try std.testing.expectEqual(shot.seed_after, game.rng.state);
        try std.testing.expectEqual(shot.after.vx, p.vx);
        try std.testing.expectEqual(shot.after.vy, p.vy);
        try std.testing.expectEqual(shot.after.cooldown, p.cooldown);
    }
}

pub fn checkEffects() !void {
    const allocator = std.testing.allocator;

    const Particle = struct {
        kind: u16,
        x: i32,
        y: i32,
        vx: i32,
        vy: i32,
        frame: u16,
        raw: []const u8,
    };

    const Sample = struct {
        kind: u8,
        initial: []const Particle,
        steps: []const struct { tick: usize, sprites: []const Particle },
    };

    const captured = try std.json.parseFromSlice(
        []const Sample,
        allocator,
        @embedFile("fixtures/dos-effects.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer captured.deinit();
    var assets = try art.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);

    for (captured.value) |sample| {
        game.* = original_game.init(&assets);
        game.enabled = @splat(false);
        @memset(&game.world.material, 0);
        const initial = sample.initial[0];
        const visual = molez.sprites.effect(sample.kind).?;
        try std.testing.expect(game.spawn(.{
            .active = true,
            .visual = visual,
            .x = initial.x,
            .y = initial.y,
            .vx = initial.vx,
            .vy = initial.vy,
            .gravity = visual.gravity,
            .life = visual.life,
        }));

        for (sample.steps) |step| {
            game.updateEntities();
            var count: usize = 0;

            for (game.entities) |entity| {
                if (!entity.active) continue;

                try std.testing.expect(count < step.sprites.len);
                const expected = step.sprites[count];
                var raw: [82]u8 = undefined;
                _ = try std.fmt.hexToBytes(&raw, expected.raw);
                try std.testing.expectEqual(expected.kind, entity.visual.?.kind);
                try std.testing.expectEqual(expected.x, entity.x);
                try std.testing.expectEqual(expected.y, entity.y);
                try std.testing.expectEqual(expected.vx, entity.vx);
                try std.testing.expectEqual(expected.vy, entity.vy);
                try std.testing.expectEqual(expected.frame, entity.frame);
                try std.testing.expectEqual(std.mem.readInt(u16, raw[35..37], .little), entity.life);
                count += 1;
            }

            try std.testing.expectEqual(step.sprites.len, count);
        }
    }
}

pub fn checkHits() !void {
    const allocator = std.testing.allocator;

    const PlayerState = struct {
        x: i32,
        y: i32,
        vx: i32,
        vy: i32,
        health: f32,
    };

    const Hit = struct {
        weapon: u8,
        initial: struct {
            x: i32,
            y: i32,
            vx: i32,
            vy: i32,
        },
        target_before: PlayerState,
        target_after: PlayerState,
    };

    const captured = try std.json.parseFromSlice(
        []const Hit,
        allocator,
        @embedFile("fixtures/dos-hits.json"),
        .{ .ignore_unknown_fields = true },
    );
    defer captured.deinit();
    var assets = try art.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);

    for (captured.value) |hit| {
        game.* = original_game.init(&assets);
        @memset(&game.world.material, 0);
        game.enabled = .{ false, true, false, false };
        const p = &game.players[1];
        p.x = hit.target_before.x;
        p.y = hit.target_before.y;
        p.vx = hit.target_before.vx;
        p.vy = hit.target_before.vy;
        p.health = hit.target_before.health;
        const visual = molez.sprites.weapons[hit.weapon];
        try std.testing.expect(game.spawn(.{
            .active = true,
            .visual = visual,
            .x = hit.initial.x,
            .y = hit.initial.y,
            .vx = hit.initial.vx,
            .vy = hit.initial.vy,
            .damage = @as(f32, @floatFromInt(visual.damage)) / 10.0,
        }));
        game.updateEntities();
        try std.testing.expectEqual(hit.target_after.health, p.health);
        try std.testing.expectEqual(hit.target_after.vx, p.vx);
        try std.testing.expectEqual(hit.target_after.vy, p.vy);
    }
}
