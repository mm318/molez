const std = @import("std");
const molez = @import("molez");
const sim = molez.game;
const draw = molez.draw;

pub fn controls() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.phase = .menu;

    const order = [_]sim.MenuItem{
        .new_game,
        .scene,
        .regenerate_level,
        .info,
        .quit,
        .player1,
        .player2,
        .player3,
        .player4,
        .lives,
        .unlimited_clips,
        .music,
    };

    for (order) |item| {
        try std.testing.expectEqual(@as(usize, @backingInt(item)), game.menu_index);
        game.navigate(1);
    }

    try std.testing.expectEqual(@as(usize, 0), game.menu_index);
    game.navigate(-1);
    try std.testing.expectEqual(@as(usize, @backingInt(sim.MenuItem.music)), game.menu_index);
    game.navigate(1);

    // Left and Right change options without activating adjacent actions.
    for ([_]sim.MenuItem{ .new_game, .regenerate_level, .info, .quit }) |item| {
        game.menu_index = @backingInt(item);
        const seed = game.rng.state;
        game.adjustOption(-1);
        game.adjustOption(1);
        try std.testing.expectEqual(sim.Phase.menu, game.phase);
        try std.testing.expect(!game.requested_quit);
        try std.testing.expectEqual(seed, game.rng.state);
    }

    game.menu_index = @backingInt(sim.MenuItem.scene);
    try std.testing.expect(game.scene_choice == null);
    game.adjustOption(-1);
    try std.testing.expectEqual(@as(?usize, assets.scenes.len - 1), game.scene_choice);
    try std.testing.expectEqualStrings("World War 2", game.sceneLabel());
    game.adjustOption(1);
    try std.testing.expect(game.scene_choice == null);
    game.activate();
    try std.testing.expectEqual(@as(?usize, 0), game.scene_choice);
    try std.testing.expectEqualStrings("Lunar Playground", game.sceneLabel());

    game.menu_index = @backingInt(sim.MenuItem.player1);
    game.activate();
    try std.testing.expect(!game.enabled[0]);
    game.menu_index = @backingInt(sim.MenuItem.player2);
    game.activate();
    try std.testing.expect(game.enabled[1]);

    game.menu_index = @backingInt(sim.MenuItem.lives);
    game.adjustOption(1);
    try std.testing.expectEqual(@as(u16, 5), game.lives);
    game.adjustOption(-1);
    try std.testing.expectEqual(@as(u16, 12), game.lives);
    game.menu_index = @backingInt(sim.MenuItem.unlimited_clips);
    game.activate();
    try std.testing.expect(game.unlimited_clips);
    game.menu_index = @backingInt(sim.MenuItem.music);
    game.activate();
    try std.testing.expect(!game.music);

    game.menu_index = @backingInt(sim.MenuItem.info);
    game.activate();
    try std.testing.expectEqual(sim.Phase.help, game.phase);
    game.back();
    game.menu_index = @backingInt(sim.MenuItem.new_game);
    game.activate();
    try std.testing.expectEqual(sim.Phase.selection, game.phase);
    game.back();
    game.menu_index = @backingInt(sim.MenuItem.quit);
    game.activate();
    try std.testing.expect(game.requested_quit);
}

pub fn regeneration() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.phase = .menu;
    game.menu_index = @backingInt(sim.MenuItem.regenerate_level);
    try std.testing.expectEqual(@as(usize, 0), game.scene_index);
    try std.testing.expectEqualStrings("Lunar Playground", assets.scenes[game.scene_index].name());
    try std.testing.expect(game.scene_choice == null);
    try std.testing.expectEqualStrings("RANDOM", game.sceneLabel());
    var seen: [7]bool = @splat(false);

    for (0..21) |_| {
        game.activate();
        try std.testing.expect(game.scene_index < assets.scenes.len);
        seen[game.scene_index] = true;
        try std.testing.expect(game.scene_choice == null);
    }

    try std.testing.expect(std.mem.count(bool, &seen, &.{true}) > 1);
    game.scene_choice = 3;
    var previous: ?u64 = null;

    for (0..3) |_| {
        game.activate();
        try std.testing.expectEqual(@as(usize, 3), game.scene_index);
        try std.testing.expectEqual(@as(?usize, 3), game.scene_choice);
        const hash = std.hash.Wyhash.hash(0, &game.world.foreground);
        if (previous) |before| try std.testing.expect(before != hash);
        previous = hash;
    }
}

pub fn rendering() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.phase = .menu;
    game.enabled = @splat(false);
    @memset(&game.world.material, 0);
    @memset(&game.world.background, 0);
    const actual = try allocator.create(draw.Frame);
    defer allocator.destroy(actual);
    const expected = try allocator.create(draw.Frame);
    defer allocator.destroy(expected);
    @memset(&expected.indexed, 0);

    const Row = struct {
        label: []const u8,
        y: usize,
        value: ?[]const u8 = null,
    };
    const rows = [_]Row{
        .{ .label = "NEW GAME", .y = 100 },
        .{ .label = "SCENE:", .y = 128, .value = "RANDOM" },
        .{ .label = "REGENERATE LEVEL", .y = 142 },
        .{ .label = "INFO", .y = 170 },
        .{ .label = "QUIT", .y = 198 },
        .{ .label = "PLAYER1 (KEYBOARD1):", .y = 226, .value = "OFF" },
        .{ .label = "PLAYER2 (KEYBOARD2):", .y = 240, .value = "OFF" },
        .{ .label = "PLAYER3 (GAMEPAD1):", .y = 254, .value = "OFF" },
        .{ .label = "PLAYER4 (GAMEPAD2):", .y = 268, .value = "OFF" },
        .{ .label = "LIVES:", .y = 282, .value = "12" },
        .{ .label = "UNLIMITED CLIPS:", .y = 296, .value = "OFF" },
        .{ .label = "MUSIC:", .y = 310, .value = "ON" },
    };

    actual.render(game);

    for (rows, 0..) |row, index| {
        if (row.value) |value| {
            const left: i32 = if (index == 1) 194 else 185;
            const right: i32 = if (index == 1) 446 else 455;
            expected.text(&assets, row.label, left, @intCast(row.y), 20);
            expected.text(&assets, value, right - textWidth(value), @intCast(row.y), 25);
        } else {
            expected.text(&assets, row.label, @divTrunc(640 - textWidth(row.label), 2), @intCast(row.y), 30);
        }

        // Every item uses one centered box, with equal padding above and below
        // the ten-pixel font cell, even when its text row is shorter.
        game.menu_index = index;
        actual.render(game);
        const y = row.y - 4;
        for ([_]usize{ y, y + 17 }) |edge| {
            for (actual.indexed[edge * 640 + 173 ..][0..294]) |pixel| {
                try std.testing.expectEqual(@as(u8, 18), pixel);
            }
        }

        for (y..y + 18) |edge| {
            try std.testing.expectEqual(@as(u8, 18), actual.indexed[edge * 640 + 173]);
            try std.testing.expectEqual(@as(u8, 18), actual.indexed[edge * 640 + 466]);
        }
        try expectRow(actual, expected, row.y);
    }

    for ([_]usize{ 114, 156, 184, 212 }) |y| {
        try expectRow(actual, expected, y);
    }

    for ([_]usize{ 0, 6 }) |choice| {
        game.scene_choice = choice;
        actual.render(game);
        @memset(&expected.indexed, 0);
        expected.text(&assets, "SCENE:", 194, 128, 20);
        const value = if (choice == 0) "Lunar Playground" else "World War 2";
        expected.text(&assets, value, 446 - textWidth(value), 128, 25);
        try expectRow(actual, expected, 128);
    }
}

fn textWidth(text: []const u8) i32 {
    return @as(i32, @intCast(text.len)) * 11 - 1;
}

fn expectRow(actual: *const draw.Frame, expected: *const draw.Frame, y: usize) !void {
    for (y..y + 10) |row| {
        try std.testing.expectEqualSlices(
            u8,
            expected.indexed[row * 640 + 185 ..][0..270],
            actual.indexed[row * 640 + 185 ..][0..270],
        );
    }
}

pub fn playerControls() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.phase = .help;
    @memset(&game.world.material, 0);
    @memset(&game.world.background, 0);
    const actual = try allocator.create(draw.Frame);
    defer allocator.destroy(actual);
    const expected = try allocator.create(draw.Frame);
    defer allocator.destroy(expected);
    @memset(&expected.indexed, 0);
    actual.render(game);

    expected.text(&assets, "PLAYER CONTROLS", 238, 52, 31);
    expected.text(&assets, "PLAYER 1", 266, 84, 31);
    expected.text(&assets, "PLAYER 2", 446, 84, 31);
    const rows = [_][3][]const u8{
        .{ "LEFT:", "F", "LEFT ARROW" },
        .{ "RIGHT:", "H", "RIGHT ARROW" },
        .{ "AIM UP:", "T", "UP ARROW" },
        .{ "AIM DOWN:", "G", "DOWN ARROW" },
        .{ "JUMP:", "S", "," },
        .{ "FIRE:", "A", "M" },
        .{ "DIG:", "D", "." },
        .{ "CHANGE GUN:", "Q", "J" },
        .{ "GRAPPLE:", "W", "K" },
    };

    for (rows, 0..) |row, i| {
        const y: i32 = 114 + @as(i32, @intCast(i)) * 22;
        expected.text(&assets, row[0], 60, y, 27);
        expected.text(&assets, row[1], @divTrunc(620 - textWidth(row[1]), 2), y, 27);
        expected.text(&assets, row[2], @divTrunc(980 - textWidth(row[2]), 2), y, 27);
    }

    // Matching the entire panel also checks that the old modifier, keypad,
    // player 3/4, pause and mute instructions have been removed.
    try std.testing.expectEqualSlices(
        u8,
        expected.indexed[35 * 640 .. 360 * 640],
        actual.indexed[35 * 640 .. 360 * 640],
    );
}

pub fn pausedRendering() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.phase = .paused;
    game.enabled = @splat(false);
    @memset(&game.world.material, 0);
    @memset(&game.world.background, 0);
    const actual = try allocator.create(draw.Frame);
    defer allocator.destroy(actual);
    const expected = try allocator.create(draw.Frame);
    defer allocator.destroy(expected);
    @memset(&expected.indexed, 0);
    const labels = [_][]const u8{ "RESUME", "MAIN MENU", "QUIT" };

    for (labels, 0..) |label, i| {
        const y = 181 + i * 20;
        expected.text(&assets, label, @divTrunc(640 - textWidth(label), 2), @intCast(y), 31);
    }

    for (labels, 0..) |_, i| {
        game.menu_index = i;
        actual.render(game);
        const top = 177 + i * 20;

        for ([_]usize{ top, top + 17 }) |y| {
            for (actual.indexed[y * 640 + 200 ..][0..240]) |pixel| {
                try std.testing.expectEqual(@as(u8, 28), pixel);
            }
        }

        for (top..top + 18) |y| {
            try std.testing.expectEqual(@as(u8, 28), actual.indexed[y * 640 + 200]);
            try std.testing.expectEqual(@as(u8, 28), actual.indexed[y * 640 + 439]);
        }

        for (labels, 0..) |_, row| {
            const y = 181 + row * 20;
            for (y..y + 10) |at| {
                try std.testing.expectEqualSlices(
                    u8,
                    expected.indexed[at * 640 + 201 ..][0..238],
                    actual.indexed[at * 640 + 201 ..][0..238],
                );
            }
        }
    }
}
