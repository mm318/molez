const std = @import("std");
const molez = @import("molez");
const original_game = @import("reference_game.zig");

pub fn rendering() !void {
    const allocator = std.testing.allocator;

    const Case = struct {
        name: []const u8,
        tick: u8,
        slots: [4]usize,
        enabled: [4]bool,
        unlimited: bool,
        weapons: [4][3]u8,
        offset: usize,
        rng_after: u32,
    };

    const cases = try std.json.parseFromSlice([]const Case, allocator, @embedFile("fixtures/dos-selection.json"), .{});
    defer cases.deinit();
    const pixels = @embedFile("fixtures/dos-selection.bin");
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);
    const frame = try allocator.create(molez.draw.Frame);
    defer allocator.destroy(frame);

    for (cases.value) |case| {
        game.* = original_game.init(&assets);
        game.phase = .selection;
        @memset(&game.world.material, 1);
        @memcpy(&game.world.foreground, pixels[0..256000]);
        for (&game.modes, case.enabled) |*mode, enabled| mode.* = if (enabled) .man else .off;
        game.unlimited_clips = case.unlimited;
        game.selection_tick = case.tick;
        game.rng.state = 1;

        for (&game.players, case.weapons, case.slots) |*p, weapons, slot| {
            p.ready = slot == 3;
            p.slot = if (slot == 3) 0 else slot;

            for (&p.weapons, weapons) |*w, id| w.* = .{
                .id = id,
                .ammo = assets.weapons[id].ammo,
                .clips = assets.weapons[id].clips,
            };
        }

        // Keep the captured DOS coordinates for artwork comparisons. The live
        // selection screen centers these rows for the enabled player count.
        @memcpy(&frame.indexed, &game.world.foreground);

        for (game.modes, 0..) |mode, i| {
            if (mode == .off) continue;
            const y: i32 = 10 + @as(i32, @intCast(i)) * 95;
            frame.shade(&assets, 20, y, 600, 90);
            frame.drawLoadout(game, &game.rng, i, y);
        }
        var differences: usize = 0;
        const stock_left = 50;
        const stock_top = 82;
        const font = assets.entries[molez.assets.Entry.tiny_font];
        const original_stock_width = "UNLIMITED!".len * (font[0] + 1) - 1;

        for (frame.indexed, pixels[case.offset..][0..256000], 0..) |actual, expected, i| {
            // Ammo labels now use compact typography. Keep the artwork
            // comparison around those labels; hud.zig checks their text.
            if (i % 640 >= stock_left and i % 640 < stock_left + original_stock_width) {
                var stock_pixel = false;

                for (game.players, game.modes, 0..) |p, mode, player| {
                    const top = 10 + player * 95 + stock_top;
                    if (mode != .off and !p.ready and i / 640 >= top and i / 640 < top + font[1]) stock_pixel = true;
                }

                if (stock_pixel) continue;
            }

            if (actual != expected) {
                if (differences < 6) std.debug.print(
                    "Selection {s} pixel {d},{d}: expected {d}, got {d}\n",
                    .{ case.name, i % 640, i / 640, expected, actual },
                );
                differences += 1;
            }
        }

        if (differences > 0) {
            std.debug.print("Selection {s}: {d} different pixels\n", .{ case.name, differences });

            return error.SelectionParity;
        }

        try std.testing.expectEqual(case.rng_after, game.rng.state);
    }
}

pub fn controls() !void {
    const allocator = std.testing.allocator;

    const Step = struct {
        input: molez.game.Input,
        slots: [2]usize,
        timers: [2]u8,
        tick: u8,
        weapons: [2][3]u8,
    };

    const steps = try std.json.parseFromSlice(
        []const Step,
        allocator,
        @embedFile("fixtures/dos-selection-controls.json"),
        .{},
    );
    defer steps.deinit();
    var assets = try molez.assets.Assets.init(allocator);
    defer assets.deinit();
    const game = try allocator.create(molez.game.Game);
    defer allocator.destroy(game);
    game.* = original_game.init(&assets);
    game.phase = .selection;

    for (0..2) |i| for ([_]u8{ 5, 0, 13 }, 0..) |id, j| {
        game.players[i].weapons[j] = .{ .id = id, .ammo = assets.weapons[id].ammo, .clips = assets.weapons[id].clips };
    };

    for (steps.value, 0..) |step, tick| {
        game.update(.{
            step.input,
            .{},
            .{},
            .{},
        });
        errdefer std.debug.print("Selection controls tick {d}\n", .{tick + 1});
        try std.testing.expectEqual(molez.game.Phase.selection, game.phase);
        try std.testing.expectEqual(step.tick, game.selection_tick);

        for (game.players[0..2], step.slots, step.timers, step.weapons, 0..) |p, slot, timer, weapons, i| {
            try std.testing.expectEqual(slot, if (p.ready) @as(usize, 3) else p.slot);
            try std.testing.expectEqual(timer, game.selection_repeat[i]);

            for (p.weapons, weapons) |w, id| try std.testing.expectEqual(id, w.id);
        }
    }
}
