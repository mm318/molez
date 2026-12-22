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
        .reload_speed,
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
    try std.testing.expectEqual([4]sim.PlayerMode{ .man, .cpu, .cpu, .cpu }, game.modes);

    for ([_]sim.PlayerMode{ .cpu, .off, .man }) |mode| {
        game.adjustOption(1);
        try std.testing.expectEqual(mode, game.modes[0]);
    }

    for ([_]sim.PlayerMode{ .off, .cpu, .man }) |mode| {
        game.adjustOption(-1);
        try std.testing.expectEqual(mode, game.modes[0]);
    }

    game.activate();
    try std.testing.expectEqual([4]sim.PlayerMode{ .cpu, .cpu, .cpu, .cpu }, game.modes);

    // The last remaining player alternates between MAN and CPU.
    game.modes = .{ .off, .off, .man, .off };
    game.menu_index = @backingInt(sim.MenuItem.player3);

    for ([_]sim.PlayerMode{ .cpu, .man, .cpu }) |mode| {
        game.adjustOption(1);
        try std.testing.expectEqual(mode, game.modes[2]);
    }

    game.adjustOption(-1);
    try std.testing.expectEqual(sim.PlayerMode.man, game.modes[2]);

    game.menu_index = @backingInt(sim.MenuItem.lives);
    try std.testing.expect(game.lives == null);
    game.adjustOption(-1);
    try std.testing.expectEqual(@as(?u16, 12), game.lives);
    game.adjustOption(1);
    try std.testing.expect(game.lives == null);

    for ([_]?u16{ 1, 5, 12, null }) |lives| {
        game.adjustOption(1);
        try std.testing.expectEqual(lives, game.lives);
    }

    for ([_]?u16{ 12, 5, 1, null }) |lives| {
        game.adjustOption(-1);
        try std.testing.expectEqual(lives, game.lives);
    }

    try std.testing.expect(game.lives == null);
    game.menu_index = @backingInt(sim.MenuItem.reload_speed);
    try std.testing.expectEqual(sim.ReloadSpeed.double, game.reload_speed);
    game.adjustOption(1);
    try std.testing.expectEqual(sim.ReloadSpeed.quadruple, game.reload_speed);
    game.adjustOption(1);
    try std.testing.expectEqual(sim.ReloadSpeed.normal, game.reload_speed);
    game.adjustOption(-1);
    try std.testing.expectEqual(sim.ReloadSpeed.quadruple, game.reload_speed);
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
    game.modes = @splat(.off);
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
        .{ .label = "NEW GAME", .y = 98 },
        .{ .label = "SCENE:", .y = 126, .value = "RANDOM" },
        .{ .label = "REGENERATE LEVEL", .y = 140 },
        .{ .label = "INFO", .y = 168 },
        .{ .label = "QUIT", .y = 196 },
        .{ .label = "PLAYER1 (KEYBOARD1):", .y = 224, .value = "OFF" },
        .{ .label = "PLAYER2 (KEYBOARD2):", .y = 238, .value = "OFF" },
        .{ .label = "PLAYER3 (GAMEPAD1):", .y = 252, .value = "OFF" },
        .{ .label = "PLAYER4 (GAMEPAD2):", .y = 266, .value = "OFF" },
        .{ .label = "LIVES:", .y = 280, .value = "∞" },
        .{ .label = "RELOAD SPEED:", .y = 294, .value = "2X" },
        .{ .label = "UNLIMITED CLIPS:", .y = 308, .value = "OFF" },
        .{ .label = "MUSIC:", .y = 322, .value = "ON" },
    };

    actual.render(game);
    expected.text(&assets, "Lunar Playground", 3, 3, 0);
    expected.text(&assets, "Lunar Playground", 2, 2, 30);
    try std.testing.expectEqualSlices(u8, expected.indexed[0 .. 14 * 640], actual.indexed[0 .. 14 * 640]);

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

    for ([_]usize{ 112, 154, 182, 210 }) |y| {
        try expectRow(actual, expected, y);
    }

    for ([_]usize{ 0, 6 }) |choice| {
        game.scene_choice = choice;
        actual.render(game);
        @memset(&expected.indexed, 0);
        expected.text(&assets, "SCENE:", 194, 126, 20);
        const value = if (choice == 0) "Lunar Playground" else "World War 2";
        expected.text(&assets, value, 446 - textWidth(value), 126, 25);
        try expectRow(actual, expected, 126);
    }
}

pub fn infinityGlyph() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const frame = try allocator.create(draw.Frame);
    defer allocator.destroy(frame);
    const expected = try allocator.create(draw.Frame);
    defer allocator.destroy(expected);
    @memset(&frame.indexed, 0);
    @memset(&expected.indexed, 0);
    frame.text(&assets, "∞X", 0, 0, 25);
    expected.text(&assets, "X", 21, 0, 25);
    var visible = false;

    for (0..10) |row| {
        const row_visible = std.mem.indexOfScalar(u8, frame.indexed[row * 640 ..][0..20], 25) != null;
        try std.testing.expect(row_visible);
        visible = visible or row_visible;
        try std.testing.expectEqual(@as(u8, 0), frame.indexed[row * 640 + 20]);
        try std.testing.expectEqualSlices(
            u8,
            expected.indexed[row * 640 + 21 ..][0 .. 640 - 21],
            frame.indexed[row * 640 + 21 ..][0 .. 640 - 21],
        );
    }

    try std.testing.expect(visible);
}

fn textWidth(text: []const u8) i32 {
    return if (std.mem.eql(u8, text, "∞")) 20 else @as(i32, @intCast(text.len)) * 11 - 1;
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

    expected.text(&assets, "PLAYER CONTROLS", 238, 76, 31);
    expected.text(&assets, "PLAYER 1", 266, 108, 31);
    expected.text(&assets, "PLAYER 2", 446, 108, 31);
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
        const y: i32 = 138 + @as(i32, @intCast(i)) * 22;
        expected.text(&assets, row[0], 60, y, 27);
        expected.text(&assets, row[1], @divTrunc(620 - textWidth(row[1]), 2), y, 27);
        expected.text(&assets, row[2], @divTrunc(980 - textWidth(row[2]), 2), y, 27);
    }

    // Matching the entire panel also checks that the old modifier, keypad,
    // player 3/4, pause and mute instructions have been removed.
    try std.testing.expectEqualSlices(
        u8,
        expected.indexed[38 * 640 .. 362 * 640],
        actual.indexed[38 * 640 .. 362 * 640],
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
    game.modes = @splat(.off);
    @memset(&game.world.material, 0);
    @memset(&game.world.background, 0);
    const actual = try allocator.create(draw.Frame);
    defer allocator.destroy(actual);
    const expected = try allocator.create(draw.Frame);
    defer allocator.destroy(expected);
    @memset(&expected.indexed, 0);
    const labels = [_][]const u8{ "RESUME", "MAIN MENU", "QUIT" };

    for (labels, 0..) |label, i| {
        const y = 188 + i * 20;
        expected.text(&assets, label, @divTrunc(640 - textWidth(label), 2), @intCast(y), 31);
    }

    for (labels, 0..) |_, i| {
        game.menu_index = i;
        actual.render(game);
        const top = 184 + i * 20;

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
            const y = 188 + row * 20;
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

pub fn verticalAlignment() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    @memset(&game.world.material, 0);
    @memset(&game.world.background, 100);
    const frame = try allocator.create(draw.Frame);
    defer allocator.destroy(frame);
    const palette = assets.entries[0];
    const shade: u8 = @intCast((@as(u16, palette[300]) + palette[301] + palette[302]) >> 4);

    const Panel = struct {
        phase: sim.Phase,
        left: usize,
        width: usize,
        top: usize,
        height: usize,
        colors: []const u8,
    };
    const panels = [_]Panel{
        .{ .phase = .menu, .left = 120, .width = 400, .top = 48, .height = 304, .colors = &.{ 20, 25, 30, 31 } },
        .{ .phase = .help, .left = 35, .width = 570, .top = 38, .height = 324, .colors = &.{ 27, 31 } },
        .{ .phase = .paused, .left = 175, .width = 290, .top = 144, .height = 112, .colors = &.{31} },
        .{ .phase = .results, .left = 135, .width = 370, .top = 100, .height = 200, .colors = &.{ 22, 31 } },
    };

    for (panels) |panel| {
        game.phase = panel.phase;

        for (1..5) |count| {
            game.modes = @splat(.off);
            @memset(game.modes[0..count], .man);
            frame.render(game);
            try std.testing.expectEqual(@as(usize, 400), panel.top * 2 + panel.height);

            // Check the panel boundaries independently of the gameplay HUD.
            for (panel.top - 1..panel.top + panel.height + 1) |y| {
                const expected: u8 = if (y >= panel.top and y < panel.top + panel.height) shade else 100;
                try std.testing.expectEqual(expected, frame.indexed[y * 640 + panel.left]);
            }

            var first: usize = 400;
            var last: usize = 0;

            for (panel.top..panel.top + panel.height) |y| {
                for (frame.indexed[y * 640 + panel.left ..][0..panel.width]) |pixel| {
                    if (std.mem.indexOfScalar(u8, panel.colors, pixel) == null) continue;
                    first = @min(first, y);
                    last = y;
                }
            }

            try std.testing.expect(first <= last);
            const above = first - panel.top;
            const below = panel.top + panel.height - last - 1;
            errdefer std.debug.print("{s}, {d} players: text padding {d}/{d}\n", .{
                @tagName(panel.phase), count, above, below,
            });
            try std.testing.expect(@max(above, below) - @min(above, below) <= 1);
        }
    }

    game.phase = .selection;
    const player_sets = [_][4]sim.PlayerMode{
        .{ .man, .off, .off, .off },
        .{ .man, .cpu, .off, .off },
        .{ .man, .man, .cpu, .off },
        .{ .cpu, .cpu, .cpu, .cpu },
        .{ .off, .man, .off, .cpu },
    };

    for (player_sets) |modes| {
        game.modes = modes;
        frame.render(game);
        const count = game.playerCount();
        const height = count * 95 - 5;
        const top = (400 - height) / 2;

        for (0..400) |y| {
            const within_panel = y >= top and y < top + height and (y - top) % 95 < 90;
            try std.testing.expectEqual(@as(u8, if (within_panel) shade else 100), frame.indexed[y * 640 + 20]);
        }
    }
}
