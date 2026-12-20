const std = @import("std");
const molez = @import("molez");
const controls = molez.controls;
const sim = molez.game;

pub fn bindings() !void {
    const actions_expected = [_]controls.Action{ .left, .right, .up, .down, .jump, .fire, .dig, .change_gun, .grapple };
    const keys_expected = [2][9]controls.Key{
        .{ .F, .H, .T, .G, .S, .A, .D, .Q, .W },
        .{ .LEFT, .RIGHT, .UP, .DOWN, .COMMA, .M, .PERIOD, .J, .K },
    };

    inline for (keys_expected, 0..) |layout, player| {
        inline for (actions_expected, layout) |action, key| {
            var expected: [4]sim.Input = @splat(.{});
            @field(expected[player], @tagName(action)) = true;
            const actual = controls.keyboard(.initOne(key));
            try std.testing.expectEqualDeep(expected, actual);
        }
    }

    const simultaneous = controls.keyboard(.initMany(&.{ .H, .A, .D, .Q, .W, .LEFT, .M, .PERIOD, .J, .K }));
    try std.testing.expect(simultaneous[0].right and simultaneous[0].fire and simultaneous[0].dig);
    try std.testing.expect(simultaneous[0].change_gun and simultaneous[0].grapple and !simultaneous[0].modifier);
    try std.testing.expect(simultaneous[1].left and simultaneous[1].fire and simultaneous[1].dig);
    try std.testing.expect(simultaneous[1].change_gun and simultaneous[1].grapple and !simultaneous[1].modifier);
    try std.testing.expectEqualDeep(@as(sim.Input, .{}), simultaneous[2]);
    try std.testing.expectEqualDeep(@as(sim.Input, .{}), simultaneous[3]);
}

pub fn actions() !void {
    const allocator = std.testing.allocator;
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(sim.Game);
    defer allocator.destroy(game);
    game.* = sim.Game.init(&assets);
    game.phase = .playing;
    game.enabled = .{ true, false, false, false };
    @memset(&game.world.material, 0);
    const player = &game.players[0];
    player.x = 320 * sim.scale;
    player.y = 180 * sim.scale;
    player.health = 100;
    player.slot = 0;

    for ([_]usize{ 1, 2, 0 }) |slot| {
        game.update(controls.keyboard(.initOne(.Q)));
        try std.testing.expectEqual(slot, player.slot);
        game.update(controls.keyboard(.initOne(.Q)));
        try std.testing.expectEqual(slot, player.slot);
        game.update(@splat(.{}));
    }

    game.sound_count = 0;
    game.update(controls.keyboard(.initOne(.W)));
    try std.testing.expectEqual(@as(usize, 1), grappleSounds(game));
    game.update(controls.keyboard(.initOne(.W)));
    try std.testing.expectEqual(@as(usize, 1), grappleSounds(game));
    game.update(@splat(.{}));
    game.update(controls.keyboard(.initOne(.W)));
    try std.testing.expectEqual(@as(usize, 2), grappleSounds(game));

    @memset(&game.entities, .{});
    @memset(&game.world.material, 1);
    const before = std.hash.Wyhash.hash(0, &game.world.material);
    const ammo = player.weapons[player.slot].ammo;
    game.update(controls.keyboard(.initOne(.D)));
    try std.testing.expect(before != std.hash.Wyhash.hash(0, &game.world.material));
    try std.testing.expectEqual(ammo, player.weapons[player.slot].ammo);
}

fn grappleSounds(game: *const sim.Game) usize {
    var count: usize = 0;
    for (game.sounds[0..game.sound_count]) |sound| count += @intFromBool(sound.id == 9);
    return count;
}
