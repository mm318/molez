const std = @import("std");
const molez = @import("molez");
const sim = molez.game;

pub fn reloadSpeeds() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    try std.testing.expectEqual(sim.ReloadSpeed.double, game.reload_speed);
    game.phase = .playing;
    game.enabled = .{ true, false, false, false };
    @memset(&game.world.material, 0);
    const frame = try allocator.create(molez.draw.Frame);
    defer allocator.destroy(frame);
    const player = &game.players[0];
    player.x = 320 * sim.scale;
    player.y = 180 * sim.scale;
    player.slot = 0;

    const speeds = [_]sim.ReloadSpeed{ .normal, .double, .quadruple };
    const divisors = [_]u16{ 1, 2, 4 };
    const grenade_ticks = [_]u16{ 400, 200, 100 };

    for (speeds, divisors, grenade_ticks) |speed, divisor, duration| {
        game.reload_speed = speed;

        for (assets.weapons, 0..) |weapon, id| {
            player.reload = 0;
            player.weapons[0] = .{ .id = @intCast(id), .ammo = 0, .clips = 7 };
            game.beginReload(0);
            try std.testing.expectEqual(std.math.divCeil(u16, weapon.reload, divisor) catch unreachable, player.reload);
            try std.testing.expectEqual(weapon.ammo, player.weapons[0].ammo);
            try std.testing.expectEqual(@as(u16, 6), player.weapons[0].clips);
        }

        player.reload = 0;
        player.cooldown = 0;
        player.weapons[0] = .{ .id = 5, .ammo = 0, .clips = 7 };
        game.beginReload(0);
        try std.testing.expectEqual(duration, player.reload);
        @memset(&frame.indexed, 0);
        frame.drawHud(game);
        try std.testing.expectEqual(@as(u8, 54), frame.indexed[5 * 640 + 139]);
        try std.testing.expectEqual(@as(u8, 0), frame.indexed[5 * 640 + 140]);

        for (0..duration - 1) |_| game.update(@splat(.{}));
        try std.testing.expectEqual(@as(u16, 1), player.reload);
        game.fire(0);
        try std.testing.expectEqual(@as(u16, 4), player.weapons[0].ammo);
        game.update(@splat(.{}));
        try std.testing.expectEqual(@as(u16, 0), player.reload);
        game.fire(0);
        try std.testing.expectEqual(@as(u16, 3), player.weapons[0].ammo);
        @memset(&game.entities, .{});
    }
}

pub fn infiniteLives() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    try std.testing.expect(game.lives == null);
    game.phase = .playing;
    game.enabled = .{ true, false, false, false };
    @memset(&game.world.material, 0);
    const player = &game.players[0];
    player.health = 0;
    player.kills = 100;
    player.deaths = 100;
    player.respawn = 10;
    game.update(@splat(.{}));
    try std.testing.expectEqual(sim.Phase.playing, game.phase);
    try std.testing.expectEqual(@as(f32, 0), player.health);
    try std.testing.expectEqual(@as(u16, 9), player.respawn);

    for (0..3) |_| {
        player.respawn = 0;
        @memset(&game.entities, .{});
        game.update(@splat(.{}));
        try std.testing.expectEqual(sim.Phase.playing, game.phase);
        try std.testing.expectEqual(@as(f32, 100), player.health);
        game.hurt(0, 100, 0);
    }

    try std.testing.expectEqual(@as(i16, 97), player.kills);
    try std.testing.expectEqual(@as(u16, 103), player.deaths);
}

pub fn suicideScoring() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.phase = .playing;
    game.enabled = .{ true, true, false, false };
    @memset(&game.world.material, 0);

    for (&game.players) |*player| {
        player.health = 100;
        player.kills = 0;
        player.x = 320 * sim.scale;
        player.y = 180 * sim.scale;
    }

    game.hurt(0, 100, 0);
    try std.testing.expectEqual(@as(i16, -1), game.players[0].kills);
    try std.testing.expectEqual(@as(i16, 0), game.players[1].kills);
    game.hurt(0, 100, 0);
    try std.testing.expectEqual(@as(i16, -1), game.players[0].kills);

    game.hurt(1, 100, 0);
    try std.testing.expectEqual(@as(i16, 0), game.players[0].kills);
    try std.testing.expectEqual(@as(i16, 0), game.players[1].kills);
    try std.testing.expectEqual(@as(u16, 1), game.players[0].deaths);
    try std.testing.expectEqual(@as(u16, 1), game.players[1].deaths);
}
