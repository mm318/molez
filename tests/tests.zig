test "all seventeen DOS reload rates, ammunition and clip transitions match" {
    try @import("runtime_parity.zig").reloadRates();
}

test "DOS ongoing bleeding and pain sounds match low-health physics traces" {
    try @import("runtime_parity.zig").bleeding();
}

test "DOS selection axes, shared repeat timer and ready toggle match controls" {
    try @import("selection_parity.zig").controls();
}

test "DOS weapon selection artwork, animations and flashing highlights match pixels" {
    try @import("selection_parity.zig").rendering();
}

test "all DOS weapons preserve packed states and random order against terrain" {
    try @import("runtime_parity.zig").weaponInteractions();
}

test "DOS immediate reload refill and global timer survive weapon switching" {
    try @import("runtime_parity.zig").reloadBoundary();
}

test "DOS digging particles, contact damage and seeded match entry" {
    try @import("runtime_parity.zig").diggingAndEntry();
}

test "DOS palette fades and muzzle flashes match every reference frame" {
    try @import("runtime_parity.zig").presentation();
}

test "DOS complete control, entity, physics and timer tick ordering" {
    try @import("runtime_parity.zig").ticks();
}

test "DOS death burst, dropped supplies and respawn share original random order" {
    try @import("runtime_parity.zig").deaths();
}

const std = @import("std");
const molez = @import("molez");

const assets = molez.assets;
const sim = molez.game;
const draw = molez.draw;

test "menu navigation, actions and reversible options follow the displayed order" {
    try @import("menu.zig").controls();
}

test "random scenes vary on regeneration and named scene themes stay selected" {
    try @import("menu.zig").regeneration();
}

test "menu text is centered with blank rows and aligned option values" {
    try @import("menu.zig").rendering();
}

test "menu panels and their text are vertically centered for every player count" {
    try @import("menu.zig").verticalAlignment();
}

test "four-player HUD aligns signed frags, selected weapon previews, ammo and health" {
    try @import("hud.zig").rendering();
}

test "HUD reload text overlays health and unlimited clips preserve the shot count" {
    try @import("hud.zig").reloadingAndUnlimited();
}

test "selection ammo uses compact multiplication and legible infinity" {
    try @import("hud.zig").selectionAndInfinity();
}

test "digit one is centered within each font cell without shifting neighboring characters" {
    try @import("hud.zig").centeredOne();
}

test "reload speeds scale all weapons and preserve clips and firing boundaries" {
    try @import("settings.zig").reloadSpeeds();
}

test "infinite lives is the default and keeps respawning beyond finite limits" {
    try @import("settings.zig").infiniteLives();
}

test "suicides subtract one frag, deaths cannot score twice and opponent kills add one" {
    try @import("settings.zig").suicideScoring();
}

test "infinity matches the font height and advances ordinary text by its scaled width" {
    try @import("menu.zig").infinityGlyph();
}

test "pause menu uses a constant outline centered around each text row" {
    try @import("menu.zig").pausedRendering();
}

test "player controls page shares row labels and centers each keyboard column" {
    try @import("menu.zig").playerControls();
}

test "both keyboard layouts bind each action without modifiers or keypad players" {
    try @import("controls.zig").bindings();
}

test "dedicated gun change, grapple and dig actions work without a modifier" {
    try @import("controls.zig").actions();
}

test "computer players pick weapons with the keys and leave other inputs alone" {
    try @import("bot.zig").weaponSelection();
}

test "computer players find and defeat others across open ground and through soil" {
    try @import("bot.zig").hunting();
}

test "matches between computer players alone finish and replay identically" {
    try @import("bot.zig").computersOnly();
}

test "computer players do not know where dead players will return" {
    try @import("bot.zig").hiddenRespawns();
}

test "DOS seeded terrain, shadows and objects match all seven scenes" {
    try @import("runtime_parity.zig").worlds();
}

test "DOS player gravity, collision, friction and rounding match step traces" {
    try @import("runtime_parity.zig").movement();
}

test "DOS bouncing, seeker, hooks, blood and pickup interactions match state traces" {
    try @import("runtime_parity.zig").entities();
}

test "DOS spawning and traveling ghost match seeded original states" {
    try @import("runtime_parity.zig").spawns();
}

test "original tracker modules load and generate live music" {
    defer molez.tracker.deinit();

    for (assets.data.music) |music| {
        try molez.tracker.load(music);
        var samples: [4096]i16 = undefined;
        var audible = false;

        for (0..32) |_| {
            molez.tracker.mix(&samples, true);

            for (samples) |value| audible = audible or value != 0;
        }

        errdefer std.debug.print("Tracker state: {any}\n", .{molez.tracker.state()});
        try std.testing.expect(audible);
    }
}

test "live tracker sequences match original DOS channel states" {
    try @import("runtime_parity.zig").music();
}

test "tracker rejects incomplete headers and oversized module tables, then reloads" {
    defer molez.tracker.deinit();
    const music = assets.data.music[0];
    try std.testing.expectError(error.InvalidModule, molez.tracker.load(music[0..95]));
    var invalid: [96]u8 = music[0..96].*;
    invalid[44] = 0;
    try std.testing.expectError(error.InvalidModule, molez.tracker.load(&invalid));

    for ([_]usize{ 32, 34, 36 }) |offset| {
        invalid = music[0..96].*;
        std.mem.writeInt(u16, invalid[offset..][0..2], if (offset == 32) 257 else 101, .little);
        try std.testing.expectError(error.InvalidModule, molez.tracker.load(&invalid));
    }

    try molez.tracker.load(music);
    var samples: [4096]i16 = undefined;
    molez.tracker.mix(&samples, true);
    try std.testing.expect(std.mem.indexOfNone(i16, &samples, &.{0}) != null);
}

test "muted music advances sequencing while sound effects remain audible" {
    defer molez.tracker.deinit();
    try molez.tracker.load(assets.data.music[0]);
    const before = molez.tracker.state();
    var samples: [4096]i16 = undefined;
    molez.tracker.mix(&samples, false);
    try std.testing.expectEqualSlices(i16, &@as([4096]i16, @splat(0)), &samples);
    try std.testing.expect(!std.mem.eql(u32, &before, &molez.tracker.state()));
    molez.tracker.effect(assets.data.sounds[0], 22050, 64, 128);
    molez.tracker.mix(&samples, false);
    try std.testing.expect(std.mem.indexOfNone(i16, &samples, &.{0}) != null);
    molez.tracker.deinit();
    molez.tracker.mix(&samples, true);
    try std.testing.expectEqualSlices(i16, &@as([4096]i16, @splat(0)), &samples);
}

test "DOS explosion composition, material masks, impulses and random order" {
    try @import("runtime_parity.zig").explosions();
}

test "live music and timed effects match original mixed PCM samples" {
    try @import("runtime_parity.zig").pcm();
}

test "large DOS nuclear clouds preserve scaler quirks, lighting and clipping" {
    try @import("runtime_parity.zig").largeClouds();
}

test "DOS renderer reference pixels: fonts, shade, aim, animation and clouds" {
    try @import("render_parity.zig").check();
}

test "all seventeen DOS firing dispatches match seeded projectile records" {
    try @import("render_parity.zig").checkFire();
}

test "DOS smoke, gas and plasma motion, lifetime and animation over 27 ticks" {
    try @import("render_parity.zig").checkEffects();
}

test "DOS direct hit damage and momentum for chaingun, rifle and flamer" {
    try @import("render_parity.zig").checkHits();
}

test "original archive, palette, all scenes and weapon configuration" {
    var a = try assets.Assets.init(std.testing.allocator);
    defer a.deinit();
    try std.testing.expectEqual(@as(usize, 1517491), a.archive.len);
    try std.testing.expectEqual(@as(usize, 177408), a.entries[1].len);
    try std.testing.expectEqual(@as(usize, 7), a.scenes.len);
    try std.testing.expectEqualStrings("Lunar Playground", a.scenes[0].name());
    try std.testing.expectEqual(@as(u16, 4), a.weapons[5].ammo);
    try std.testing.expectEqual(@as(u16, 50), a.weapons[5].delay);
    try std.testing.expectEqualStrings("Blood Seeker", a.weapons[2].label());
    try std.testing.expectEqual(@as(u32, 0xff000000), a.palette[0]);
}

test "recorded original grenade launcher transition and reload boundary" {
    var a = try assets.Assets.init(std.testing.allocator);
    defer a.deinit();
    const game = try std.testing.allocator.create(sim.Game);
    defer std.testing.allocator.destroy(game);
    game.* = sim.Game.init(&a);
    game.reload_speed = .normal;
    game.startMatch();

    for (0..201) |_| game.update(@splat(.{}));
    game.players[0].weapons[0] = .{ .id = 5, .ammo = 4, .clips = 7 };
    // DOSBox-X captures at 0x15848 / 0x158b6 recorded 4 -> 3, 0 -> 50.
    game.fire(0);
    try std.testing.expectEqual(@as(u16, 3), game.players[0].weapons[0].ammo);
    try std.testing.expectEqual(@as(u16, 50), game.players[0].cooldown);
    game.fire(0);
    try std.testing.expectEqual(@as(u16, 3), game.players[0].weapons[0].ammo);
    game.players[0].cooldown = 0;
    game.players[0].weapons[0].ammo = 1;
    game.fire(0);
    try std.testing.expectEqual(@as(u16, 400), game.players[0].reload);
    try std.testing.expectEqual(@as(u16, 6), game.players[0].weapons[0].clips);
    @memset(&game.entities, .{});

    for (0..399) |_| game.update(@splat(.{}));
    try std.testing.expectEqual(@as(u16, 4), game.players[0].weapons[0].ammo);
    try std.testing.expectEqual(@as(u16, 1), game.players[0].reload);
    game.update(@splat(.{}));
    try std.testing.expectEqual(@as(u16, 4), game.players[0].weapons[0].ammo);
}

test "destruction preserves indestructible material and bounded entity pool" {
    var a = try assets.Assets.init(std.testing.allocator);
    defer a.deinit();
    const game = try std.testing.allocator.create(sim.Game);
    defer std.testing.allocator.destroy(game);
    game.* = sim.Game.init(&a);
    @memset(&game.world.material, 1);
    game.world.material[200 * 640 + 320] = 2;
    const removed = game.world.carve(320, 200, 20);
    try std.testing.expect(removed > 1200);
    try std.testing.expectEqual(@as(u8, 2), game.world.at(320, 200));
    try std.testing.expectEqual(@as(u8, 0), game.world.at(321, 200));
    try std.testing.expectEqual(@as(u8, 2), game.world.at(-1, 0));

    for (0..400) |_| try std.testing.expect(game.spawn(.{ .active = true, .life = 100 }));
    try std.testing.expect(!game.spawn(.{ .active = true }));
}

test "switching retains reload, pause freezes physics, scoring determines results" {
    var a = try assets.Assets.init(std.testing.allocator);
    defer a.deinit();
    const game = try std.testing.allocator.create(sim.Game);
    defer std.testing.allocator.destroy(game);
    game.* = sim.Game.init(&a);
    game.reload_speed = .normal;
    game.startMatch();

    for (0..201) |_| game.update(@splat(.{}));
    const p = &game.players[0];
    p.weapons[0] = .{ .id = 5, .ammo = 0, .clips = 7 };
    game.beginReload(0);
    var inputs: [4]sim.Input = @splat(.{});
    inputs[0] = .{ .modifier = true, .right = true };
    game.update(inputs);
    try std.testing.expectEqual(@as(usize, 1), p.slot);
    try std.testing.expectEqual(@as(u16, 4), p.weapons[0].ammo);
    try std.testing.expectEqual(@as(u16, 399), p.reload);

    for (0..399) |_| game.update(@splat(.{}));
    try std.testing.expectEqual(@as(u16, 4), p.weapons[0].ammo);
    try std.testing.expectEqual(@as(u16, 6), p.weapons[0].clips);
    const x = p.x;
    const y = p.y;
    game.back();
    try std.testing.expectEqual(sim.Phase.paused, game.phase);

    for (0..100) |_| game.update(@splat(.{ .left = true, .fire = true }));
    try std.testing.expectEqual(x, p.x);
    try std.testing.expectEqual(y, p.y);
    game.back();
    game.lives = 1;
    game.hurt(1, 100, 0);
    game.hurt(0, 100, 1);
    game.update(@splat(.{}));
    try std.testing.expectEqual(sim.Phase.results, game.phase);
    try std.testing.expectEqual(@as(usize, 0), game.winner);
    try std.testing.expectEqual(@as(i16, 1), p.kills);
}

test "all weapons, scenes and screens survive deterministic replay" {
    var a = try assets.Assets.init(std.testing.allocator);
    defer a.deinit();
    const game = try std.testing.allocator.create(sim.Game);
    defer std.testing.allocator.destroy(game);
    const frame = try std.testing.allocator.create(draw.Frame);
    defer std.testing.allocator.destroy(frame);
    var checksums: [2]u64 = undefined;

    for (&checksums) |*checksum| {
        game.* = sim.Game.init(&a);
        game.modes = @splat(.man);
        game.lives = 100;

        for (0..a.scenes.len) |scene| {
            game.scene_choice = scene;
            game.generate();
            game.startMatch();

            for (0..201) |_| game.update(@splat(.{}));

            for (0..17) |id| {
                game.startMatch();

                for (0..201) |_| game.update(@splat(.{}));

                for (&game.players) |*p| {
                    p.weapons[0] = .{ .id = @intCast(id), .ammo = a.weapons[id].ammo, .clips = a.weapons[id].clips };
                    p.slot = 0;
                    p.cooldown = 0;
                    p.reload = 0;
                }

                game.fire(0);
                try std.testing.expectEqual(
                    if (a.weapons[id].ammo == 1) a.weapons[id].ammo else a.weapons[id].ammo - 1,
                    game.players[0].weapons[0].ammo,
                );
                var spawned = false;

                for (game.entities) |entity| if (entity.active and entity.weapon == id) {
                    spawned = true;
                };

                try std.testing.expect(spawned);

                for (0..400) |tick| {
                    const inputs: [4]sim.Input = @splat(.{
                        .right = tick % 80 < 40,
                        .left = tick % 80 >= 40,
                        .up = tick % 90 < 45,
                        .down = tick % 90 >= 45,
                        .fire = true,
                        .jump = tick % 20 == 0,
                    });
                    game.update(inputs);
                    game.sound_count = 0;
                }

                frame.render(game);
            }
        }

        for (std.enums.values(sim.Phase)) |phase| {
            game.phase = phase;
            frame.render(game);
        }

        checksum.* = std.hash.Wyhash.hash(0, &game.world.material) ^
            std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(&frame.rgba));
    }

    try std.testing.expectEqual(checksums[0], checksums[1]);
    try std.testing.expect(checksums[0] != 0);
}

test "corrupt compressed assets are rejected without leaking" {
    try std.testing.expectError(
        error.TruncatedArchive,
        assets.decodeRle(std.testing.allocator, &.{ 70, 2, 0, 0, 0, 70 }),
    );
    try std.testing.expectError(
        error.InvalidArchive,
        assets.decodeRle(std.testing.allocator, &.{ 70, 2, 0, 0, 0, 70, 3, 0 }),
    );
    try std.testing.expectError(error.InvalidScene, assets.Scene.init(&@as([35]u8, @splat(0))));
}
