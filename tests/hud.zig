const std = @import("std");
const molez = @import("molez");
const art = molez.assets;
const sim = molez.game;
const draw = molez.draw;

pub fn rendering() !void {
    const allocator = std.testing.allocator;
    var assets = try art.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.enabled = @splat(true);
    const actual = try allocator.create(draw.Frame);
    defer allocator.destroy(actual);
    const expected = try allocator.create(draw.Frame);
    defer allocator.destroy(expected);
    @memset(&actual.indexed, 0);
    @memset(&expected.indexed, 0);

    const scores = [_]i16{ 7, -1, 12, -9 };
    const score_colors = [_]u8{ 113, 75, 139, 254 };
    const weapons = [_]u8{ 0, 1, 2, 13 };
    const shots = [_]u16{ 39, 3, 0, 49 };
    const clips = [_]u16{ 6, 12, 4, 0 };
    const health = [_]f32{ 100, 50, 0, 125 };
    const bar_widths = [_]i32{ 104, 52, 0, 104 };
    const stocks = [_][]const u8{ "39×6", "3×12", "0×4", "49×0" };
    const stock_widths = [_]i32{ 15, 15, 11, 15 };

    for (&game.players, 0..) |*player, i| {
        player.kills = scores[i];
        player.health = health[i];
        player.slot = i % player.weapons.len;
        player.weapons[player.slot] = .{ .id = weapons[i], .ammo = shots[i], .clips = clips[i] };
        const x: i32 = @intCast(i * 160);
        var buffer: [16]u8 = undefined;
        const score = try std.fmt.bufPrint(&buffer, "{d}", .{scores[i]});
        const score_width: i32 = @intCast(score.len * 9 - 1);
        expected.textWithFont(&assets, score, x + 20 - score_width, 7, score_colors[i], art.Entry.small_font);
        expectedIcon(expected, &assets, weapons[i], x + 24);
        expected.textWithFont(
            &assets,
            stocks[i],
            x + 13 + @divTrunc(44 - stock_widths[i], 2),
            15,
            28,
            art.Entry.tiny_font,
        );
        expected.box(x + 50, 8, bar_widths[i], 6, 54);
    }

    actual.drawHud(game);
    try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);

    // Wider values still fit the two-character column without moving or
    // overwriting the weapon, ammo text, health bar or neighboring players.
    for ([_]i16{ 100, -10, std.math.minInt(i16), std.math.maxInt(i16) }) |score| {
        game.players[0].kills = score;
        @memset(&actual.indexed, 0);
        actual.drawHud(game);
        var visible = false;

        for (actual.indexed, expected.indexed, 0..) |pixel, reference, i| {
            if (i % 640 >= 3 and i % 640 < 20 and i / 640 >= 7 and i / 640 < 15) {
                visible = visible or pixel == score_colors[0];
            } else {
                try std.testing.expectEqual(reference, pixel);
            }
        }

        try std.testing.expect(visible);
    }

    game.players[0].kills = scores[0];
    game.enabled = .{ true, false, false, true };
    expected.box(160, 0, 320, 20, 0);
    @memset(&actual.indexed, 0);
    actual.drawHud(game);
    try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);
}

pub fn reloadingAndUnlimited() !void {
    const allocator = std.testing.allocator;
    var assets = try art.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.enabled = .{ true, false, false, false };
    game.players[0].weapons[0] = .{ .id = 0, .ammo = 39, .clips = 6 };
    const actual = try allocator.create(draw.Frame);
    defer allocator.destroy(actual);
    const expected = try allocator.create(draw.Frame);
    defer allocator.destroy(expected);
    @memset(&expected.indexed, 0);
    expected.drawHud(game);

    game.unlimited_clips = true;
    expected.box(13, 15, 44, 5, 0);
    expected.textWithFont(&assets, "39×∞", 24, 15, 28, art.Entry.tiny_font);
    @memset(&actual.indexed, 0);
    actual.drawHud(game);
    try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);

    for ([_]u16{ 0, std.math.maxInt(u16) }) |clips| {
        game.players[0].weapons[0].clips = clips;
        @memset(&actual.indexed, 0);
        actual.drawHud(game);
        try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);
    }

    expected.textWithFont(&assets, "R E L O A D I N G . .", 60, 8, 24, art.Entry.tiny_font);

    for ([_]u16{ 1, 100, 400 }) |ticks| {
        game.players[0].reload = ticks;
        @memset(&actual.indexed, 0);
        actual.drawHud(game);
        try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);
    }

    game.players[0].health = 50;
    expected.box(50, 8, 104, 6, 0);
    expected.box(50, 8, 52, 6, 54);
    expected.textWithFont(&assets, "R E L O A D I N G . .", 60, 8, 24, art.Entry.tiny_font);
    @memset(&actual.indexed, 0);
    actual.drawHud(game);
    try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);

    game.players[0].reload = 0;
    expected.box(50, 8, 104, 6, 0);
    expected.box(50, 8, 52, 6, 54);
    @memset(&actual.indexed, 0);
    actual.drawHud(game);
    try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);
}

pub fn selectionAndInfinity() !void {
    const allocator = std.testing.allocator;
    var assets = try art.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.players[0].weapons[0].id = 13;
    const actual = try allocator.create(draw.Frame);
    defer allocator.destroy(actual);
    const expected = try allocator.create(draw.Frame);
    defer allocator.destroy(expected);

    for ([_]bool{ false, true }) |unlimited| {
        game.unlimited_clips = unlimited;
        @memset(&actual.indexed, 0);
        @memset(&expected.indexed, 0);
        actual.drawLoadout(game, &game.rng, 0, 0);
        expected.textWithFont(&assets, if (unlimited) "50×∞" else "50×5", 50, 82, 28, art.Entry.tiny_font);

        for (82..87) |row| {
            try std.testing.expectEqualSlices(
                u8,
                expected.indexed[row * 640 + 50 ..][0..50],
                actual.indexed[row * 640 + 50 ..][0..50],
            );
        }
    }

    @memset(&actual.indexed, 0);
    @memset(&expected.indexed, 0);
    actual.textWithFont(&assets, "∞X", 0, 0, 28, art.Entry.tiny_font);
    expected.textWithFont(&assets, "X", 11, 0, 28, art.Entry.tiny_font);
    const infinity = [_][]const u8{ ".##....##.", "#..#..#..#", "#...##...#", "#..#..#..#", ".##....##." };

    for (infinity, 0..) |row, y| {
        for (row, 0..) |pixel, x| {
            if (pixel == '#') expected.pixel(@intCast(x), @intCast(y), 28);
        }
    }

    try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);

    @memset(&actual.indexed, 0);
    @memset(&expected.indexed, 0);
    actual.textWithFont(&assets, "1×2", 0, 0, 28, art.Entry.tiny_font);
    expected.textWithFont(&assets, "1", 0, 0, 28, art.Entry.tiny_font);
    expected.textWithFont(&assets, "2", 8, 0, 28, art.Entry.tiny_font);
    const multiplication = [_][]const u8{ "#.#", ".#.", "#.#" };

    for (multiplication, 0..) |row, y| {
        for (row, 0..) |pixel, x| {
            if (pixel == '#') expected.pixel(4 + @as(i32, @intCast(x)), 1 + @as(i32, @intCast(y)), 28);
        }
    }

    try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);
}

pub fn centeredOne() !void {
    const allocator = std.testing.allocator;
    var assets = try art.Assets.init(allocator);
    defer assets.deinit();
    const actual = try allocator.create(draw.Frame);
    defer allocator.destroy(actual);
    const expected = try allocator.create(draw.Frame);
    defer allocator.destroy(expected);
    const fonts = [_]usize{ art.Entry.tiny_font, art.Entry.small_font, art.Entry.menu_font };
    const offsets = [_]i32{ 1, 1, 0 };

    for (fonts, offsets) |entry, offset| {
        @memset(&actual.indexed, 0);
        @memset(&expected.indexed, 0);
        actual.textWithFont(&assets, "101", 5, 3, 28, entry);
        const font = assets.entries[entry];
        const width: usize = font[0];
        const height: usize = font[1];

        for ("101", 0..) |ch, cell| {
            const digit_index: usize = if (ch == '1') 29 else 38;
            const glyph = font[2 + digit_index * width * height ..][0 .. width * height];

            for (glyph, 0..) |pixel, i| {
                if (pixel == 0) continue;
                expected.pixel(
                    5 + @as(i32, @intCast(cell * (width + 1) + i % width)) + if (ch == '1') offset else 0,
                    3 + @as(i32, @intCast(i / width)),
                    28,
                );
            }
        }

        try std.testing.expectEqualSlices(u8, &expected.indexed, &actual.indexed);
    }
}

fn expectedIcon(frame: *draw.Frame, assets: *const art.Assets, weapon: u8, x: i32) void {
    const source = assets.entries[art.Entry.weapon_previews][@as(usize, weapon) * 5000 ..][0..5000];

    for (0..11) |row| {
        for (0..22) |column| {
            const color = source[(row * 50 / 11) * 100 + column * 100 / 22];
            frame.pixel(x + @as(i32, @intCast(column)), 2 + @as(i32, @intCast(row)), color);
        }
    }
}
