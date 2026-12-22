const std = @import("std");
const molez = @import("molez");
const bot = molez.bot;
const sim = molez.game;

const Table = struct {
    assets: molez.assets.Assets,
    game: *sim.Game,
    team: *bot.Team,

    fn init(self: *Table) !void {
        const allocator = std.testing.allocator;
        self.assets = try molez.assets.Assets.init(allocator);
        errdefer self.assets.deinit();
        self.game = try allocator.create(sim.Game);
        errdefer allocator.destroy(self.game);
        self.team = try allocator.create(bot.Team);
        self.reset(1);
    }

    fn deinit(self: *Table) void {
        std.testing.allocator.destroy(self.team);
        std.testing.allocator.destroy(self.game);
        self.assets.deinit();
    }

    fn reset(self: *Table, seed: u32) void {
        self.game.* = sim.Game.initWithSeed(&self.assets, seed);
        self.team.* = bot.Team.init(seed);
    }

    /// Advances one tick and returns the inputs that were played.
    fn step(self: *Table) [4]sim.Input {
        var inputs: [4]sim.Input = @splat(.{});
        self.team.control(self.game, &inputs);
        self.game.update(inputs);
        self.game.sound_count = 0;

        return inputs;
    }
};

pub fn weaponSelection() !void {
    var table: Table = undefined;
    try table.init();
    defer table.deinit();
    const game = table.game;
    game.modes = .{ .man, .cpu, .off, .cpu };
    game.selectWeapons();

    const held: sim.Input = .{ .left = true, .fire = true };
    var inputs: [4]sim.Input = .{ held, held, held, held };
    table.team.control(game, &inputs);
    try std.testing.expectEqualDeep(held, inputs[0]);
    try std.testing.expectEqualDeep(held, inputs[2]);
    try std.testing.expect(!std.meta.eql(held, inputs[1]) and !std.meta.eql(held, inputs[3]));

    for (0..700) |_| _ = table.step();
    // The match waits for the person, who has not confirmed any weapons.
    try std.testing.expectEqual(sim.Phase.selection, game.phase);
    try std.testing.expect(!game.players[0].ready and game.players[1].ready and game.players[3].ready);

    for ([_]usize{ 1, 3 }) |i| {
        const weapons = game.players[i].weapons;
        try std.testing.expect(weapons[0].id != weapons[1].id and weapons[1].id != weapons[2].id);
    }

    game.modes[0] = .cpu;
    for (0..700) |_| {
        if (game.phase != .selection) break;
        _ = table.step();
    }
    try std.testing.expectEqual(sim.Phase.playing, game.phase);
}

pub fn hunting() !void {
    var table: Table = undefined;
    try table.init();
    defer table.deinit();
    const game = table.game;

    for ([_]u8{ sim.World.air, sim.World.soil }) |material| {
        for (1..4) |seed| {
            table.reset(@intCast(seed));
            game.modes = .{ .man, .cpu, .off, .off };
            game.phase = .playing;

            for (&game.world.material, 0..) |*pixel, i| {
                const x = i % sim.W;
                const y = i / sim.W;
                const wall = x < 2 or x >= sim.W - 2 or y < 2 or y >= 300;
                pixel.* = if (wall) sim.World.indestructible else material;
            }

            for (game.players[0..2], [_]i32{ 180, 420 }) |*player, x| {
                player.x = x * sim.scale;
                player.y = 280 * sim.scale;
                _ = game.world.carve(x, 280, 16);
            }

            const minute = 60 * sim.tick_rate;
            errdefer std.debug.print("material {d}, seed {d}\n", .{ material, seed });

            for (0..minute) |_| {
                const inputs = table.step();
                // Keyboards have no key for the modifier of the DOS version.
                try std.testing.expect(!inputs[1].modifier);
                if (game.players[0].deaths > 0) break;
            }

            try std.testing.expectEqual(@as(u16, 1), game.players[0].deaths);
            try std.testing.expectEqual(@as(i16, 1), game.players[1].kills);
        }
    }
}

pub fn computersOnly() !void {
    var table: Table = undefined;
    try table.init();
    defer table.deinit();
    const game = table.game;
    var checksums: [2]u64 = undefined;

    for (&checksums) |*checksum| {
        table.reset(7);
        game.modes = @splat(.cpu);
        game.lives = 1;
        game.selectWeapons();

        for (0..5 * 60 * sim.tick_rate) |_| {
            if (game.phase == .results) break;
            _ = table.step();
        }

        try std.testing.expectEqual(sim.Phase.results, game.phase);
        try std.testing.expect(game.players[game.winner].kills >= 1);
        checksum.* = std.hash.Wyhash.hash(game.tick, &game.world.material);
    }

    try std.testing.expectEqual(checksums[0], checksums[1]);
}

pub fn hiddenRespawns() !void {
    var table: Table = undefined;
    try table.init();
    defer table.deinit();
    const game = table.game;
    var recorded: [150][4]sim.Input = undefined;

    for ([_]i32{ 60, 580 }, 0..) |respawn_x, run| {
        table.reset(3);
        game.modes = .{ .man, .cpu, .off, .off };
        game.phase = .playing;
        game.players[1].x = 320 * sim.scale;
        game.players[1].y = 200 * sim.scale;
        _ = game.world.carve(320, 200, 16);
        game.players[0].health = 0;
        game.players[0].respawn = 200;
        game.players[0].x = respawn_x * sim.scale;
        game.players[0].y = 200 * sim.scale;

        for (&recorded) |*expected| {
            const inputs = table.step();
            if (run == 0) expected.* = inputs else try std.testing.expectEqualDeep(expected.*, inputs);
        }
    }
}
