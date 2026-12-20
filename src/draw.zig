const std = @import("std");
const sim = @import("game.zig");
const art = @import("assets.zig");
const controls = @import("controls.zig");

const W = art.width;
const H = art.height;
const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ\x8f\x8e\x991234567890.,:\"?-!()";

fn textWidth(string: []const u8) i32 {
    const glyphs = string.len - 2 * std.mem.count(u8, string, "∞");
    return @as(i32, @intCast(glyphs)) * 11 - 1;
}

pub const Frame = struct {
    indexed: [art.pixels]u8 = undefined,
    rgba: [art.pixels]u32 = undefined,

    pub fn pixel(self: *Frame, x: i32, y: i32, color: u8) void {
        if (x >= 0 and x < W and y >= 0 and y < H) self.indexed[@intCast(y * W + x)] = color;
    }

    pub fn box(self: *Frame, x: i32, y: i32, w: i32, h: i32, color: u8) void {
        var yy = @max(0, y);

        while (yy < @min(H, y + h)) : (yy += 1) {
            const x1 = @max(0, x);
            const x2 = @min(W, x + w);
            if (x1 < x2) @memset(self.indexed[@intCast(yy * W + x1)..@intCast(yy * W + x2)], color);
        }
    }

    fn outline(self: *Frame, x: i32, y: i32, w: i32, h: i32, color: u8) void {
        self.box(x, y, w, 1, color);
        self.box(x, y + h - 1, w, 1, color);
        self.box(x, y, 1, h, color);
        self.box(x + w - 1, y, 1, h, color);
    }

    pub fn shade(self: *Frame, assets: *const art.Assets, x: i32, y: i32, w: i32, h: i32) void {
        const palette = assets.entries[0];
        var yy = @max(0, y);

        while (yy < @min(H, y + h)) : (yy += 1) {
            var xx = @max(0, x);

            while (xx < @min(W, x + w)) : (xx += 1) {
                const at: usize = @intCast(yy * W + xx);
                const color: usize = self.indexed[at];
                const sum = @as(u16, palette[color * 3]) + palette[color * 3 + 1] + palette[color * 3 + 2];
                self.indexed[at] = @intCast(sum >> 4);
            }
        }
    }

    fn bitmap(self: *Frame, bytes: []const u8, x: i32, y: i32, w: usize, h: usize, transparent: bool) void {
        if (bytes.len < w * h) return;

        for (0..h) |yy| for (0..w) |xx| {
            const color = bytes[yy * w + xx];
            if (!transparent or color != 0) self.pixel(x + @as(i32, @intCast(xx)), y + @as(i32, @intCast(yy)), color);
        };
    }

    pub fn textWithFont(
        self: *Frame,
        assets: *const art.Assets,
        string: []const u8,
        x: i32,
        y: i32,
        color: u8,
        entry: usize,
    ) void {
        var xx = x;
        const font = assets.entries[entry];
        const width: usize = font[0];
        const height: usize = font[1];

        var at: usize = 0;
        while (at < string.len) : (xx += @as(i32, @intCast(width)) + 1) {
            if (std.mem.startsWith(u8, string[at..], "∞")) {
                self.infinityGlyph(xx, y, width, height, color);
                at += "∞".len;
                continue;
            }

            const raw = string[at];
            at += 1;
            const ch = std.ascii.toUpper(raw);

            if (std.mem.indexOfScalar(u8, chars, ch)) |index| {
                const glyph = font[2 + index * width * height ..][0 .. width * height];

                for (glyph, 0..) |v, i| if (v != 0) self.pixel(
                    xx + @as(i32, @intCast(i % width)),
                    y + @as(i32, @intCast(i / width)),
                    color,
                );
            }
        }
    }

    fn infinityGlyph(self: *Frame, x: i32, y: i32, width: usize, height: usize, color: u8) void {
        const glyph = [_]u10{
            0,            0,            0,
            0b0110000110, 0b1001001001, 0b1000110001,
            0b1001001001, 0b0110000110, 0,
            0,
        };

        for (0..height) |row| {
            const bits = glyph[row * glyph.len / height];
            for (0..width) |column| {
                const shift: u4 = @intCast(9 - column * 10 / width);
                if (bits & (@as(u10, 1) << shift) != 0) {
                    self.pixel(x + @as(i32, @intCast(column)), y + @as(i32, @intCast(row)), color);
                }
            }
        }
    }

    pub fn text(self: *Frame, assets: *const art.Assets, string: []const u8, x: i32, y: i32, color: u8) void {
        self.textWithFont(assets, string, x, y, color, 18);
    }

    fn centered(self: *Frame, assets: *const art.Assets, string: []const u8, y: i32, color: u8) void {
        self.centeredAt(assets, string, @divTrunc(W, 2), y, color);
    }

    fn centeredAt(self: *Frame, assets: *const art.Assets, string: []const u8, center: i32, y: i32, color: u8) void {
        const width = textWidth(string);
        self.text(assets, string, @divTrunc(center * 2 - width, 2), y, color);
    }

    fn menuOutline(
        self: *Frame,
        assets: *const art.Assets,
        y: i32,
        width: i32,
        color: u8,
        inner_color: ?u8,
    ) void {
        const padding = 4;
        const height = @as(i32, assets.entries[18][1]) + padding * 2;
        const left = @divTrunc(W - width, 2);
        self.outline(left, y - padding, width, height, color);
        if (inner_color) |inner| self.outline(left + 1, y - padding + 1, width - 2, height - 2, inner);
    }

    fn menuPanel(
        self: *Frame,
        assets: *const art.Assets,
        width: i32,
        height: i32,
        content_height: i32,
    ) i32 {
        const top = @divTrunc(H - height, 2);
        self.shade(assets, @divTrunc(W - width, 2), top, width, height);
        return top + @divTrunc(height - content_height, 2);
    }

    fn number(self: *Frame, assets: *const art.Assets, n: anytype, x: i32, y: i32, color: u8) void {
        var buf: [32]u8 = undefined;
        const str = std.fmt.bufPrint(&buf, "{d}", .{n}) catch return;
        self.text(assets, str, x, y, color);
    }

    fn line(self: *Frame, ax: i32, ay: i32, bx: i32, by: i32, color: u8) void {
        var x = ax;
        var y = ay;
        const dx: i32 = @intCast(@abs(bx - ax));
        const dy: i32 = -@as(i32, @intCast(@abs(by - ay)));
        const sx: i32 = if (ax < bx) 1 else -1;
        const sy: i32 = if (ay < by) 1 else -1;
        var err = dx + dy;

        for (0..2000) |_| {
            self.pixel(x, y, color);
            if (x == bx and y == by) break;

            const e2 = 2 * err;

            if (e2 >= dy) {
                err += dy;
                x += sx;
            }

            if (e2 <= dx) {
                err += dx;
                y += sy;
            }
        }
    }

    fn circle(self: *Frame, x: i32, y: i32, radius: i32, color: u8) void {
        var yy = -radius;

        while (yy <= radius) : (yy += 1) {
            var xx = -radius;

            while (xx <= radius) : (xx += 1)
                if (xx * xx + yy * yy <= radius * radius) self.pixel(x + xx, y + yy, color);
        }
    }

    pub fn drawSprite(
        self: *Frame,
        assets: *const art.Assets,
        sprite: @import("sprites.zig").Sprite,
        frame: u16,
        x: i32,
        y: i32,
    ) void {
        if (sprite.point != 0) {
            self.pixel(x, y, @intCast(sprite.point - 1));

            return;
        }

        if (sprite.width == 0 or sprite.height == 0) return;

        const width: usize = sprite.width;
        const height: usize = sprite.height;
        const offset = (@as(usize, frame) + sprite.bank) * width * height;
        const data = assets.entries[sprite.entry];
        if (offset + width * height > data.len) return;

        const left = x - @as(i32, @intCast(width / 2));
        const top = y - @as(i32, @intCast(height / 2));

        for (data[offset..][0 .. width * height], 0..) |color, i| {
            if (color == 0) continue;

            const xx = left + @as(i32, @intCast(i % width));
            const yy = top + @as(i32, @intCast(i / width));
            if (xx < 0 or xx >= W or yy < 0 or yy >= H) continue;

            const at: usize = @intCast(yy * W + xx);
            self.indexed[at] = switch (sprite.blend) {
                0 => color,
                1 => assets.entries[25][@as(usize, self.indexed[at]) * 256 + color],
                else => assets.entries[25][@as(usize, color) * 256 + self.indexed[at]],
            };
        }
    }

    pub fn light(
        self: *Frame,
        assets: *const art.Assets,
        world: *const sim.World,
        rng: *sim.Rng,
        x: i32,
        y: i32,
        radius: i32,
        color: u8,
    ) void {
        if (radius < 1 or color >= 4 or world.at(x, y) != 0) return;

        const step = std.math.clamp(@divTrunc(135, radius), 1, 90);
        var angle: i32 = @intCast(rng.below(@intCast(step + 1)));
        var on: i32 = 0;
        var off: i32 = 0;
        const table = assets.entries[14];
        const band = @as(usize, color) * 8192;

        while (angle < 360) : (angle += step) {
            var xx = x * 128;
            var yy = y * 128;

            if (on < 1) {
                off -= 1;

                if (off < 1) {
                    on = @as(i32, @intCast(rng.below(4))) + 1;
                    off = @as(i32, @intCast(rng.below(20))) + 4;
                }
            }

            const at: usize = @intCast(angle * 4);
            const dx = std.mem.readInt(i16, art.data.rays[at..][0..2], .little);
            const dy = std.mem.readInt(i16, art.data.rays[at + 2 ..][0..2], .little);
            var distance: i32 = 3;

            while (distance < radius) : (distance += 1) {
                xx += dx;
                yy += dy;
                const px = @divTrunc(xx, 128);
                const py = @divTrunc(yy, 128);
                if (px < 0 or px >= W or py < 0 or py >= H) break;

                const index: usize = @intCast(py * W + px);

                if (world.at(px, py) != 0) {
                    self.indexed[index] = table[band + @as(usize, self.indexed[index]) * 32 + 12];
                    break;
                }

                if (on > 0) self.indexed[index] = table[band + @as(usize, self.indexed[index]) * 32 + 6];
            }

            on -= 1;
        }
    }

    pub fn drawPlayer(self: *Frame, assets: *const art.Assets, p: sim.Player, index: usize) void {
        if (p.health <= 0) return;

        const frame: usize = if (p.walking > 0 or p.reload > 0)
            (if (p.facing > 0) @as(usize, 20) else 0) + p.animation % 20
        else if (p.facing > 0)
            @intFromFloat(76.0 - @as(f64, @floatFromInt(p.aim)) / 3.9 + 0.5)
        else
            @intFromFloat(75.0 + @as(f64, @floatFromInt(p.aim)) / 3.9 + 0.5);
        self.bitmap(assets.entries[1][(index * 112 + frame) * 396 ..][0..396], p.px() - 8, p.py() - 9, 18, 22, true);
        const direction = sim.Game.direction(p);
        const cx: i32 = @intFromFloat(@as(f32, @floatFromInt(p.px() - 2)) + direction[0] * 20);
        const cy: i32 = @intFromFloat(@as(f32, @floatFromInt(p.py() - 2)) + direction[1] * 20);
        self.bitmap(assets.entries[10], cx, cy, 5, 5, true);
        if (p.reload > 0) self.textWithFont(assets, "R", p.px() - 2, p.py() - 3, 28, 16);
    }

    pub fn muzzle(self: *Frame, game: *sim.Game, p: sim.Player, rng: *sim.Rng) void {
        if (p.health <= 0 or p.muzzle == 0) return;

        const angle: f64 = if (p.facing > 0)
            36.0 - @as(f64, @floatFromInt(p.aim)) / 3.9
        else
            35.0 + @as(f64, @floatFromInt(p.aim)) / 3.9;
        const frame: u16 = @intCast(@mod(
            @as(i32, @intFromFloat(angle + 0.5)) - 3 + @as(i32, @intCast(rng.below(7))),
            72,
        ));
        const d = sim.Game.direction(p);
        const x: i32 = @intFromFloat(@as(f64, @floatFromInt(p.px() - 7)) + @as(f64, d[0]) * 16.0);
        const y: i32 = @intFromFloat(@as(f64, @floatFromInt(p.py() - 5)) + @as(f64, d[1]) * 16.0);
        self.drawSprite(game.assets, .{
            .kind = 0,
            .entry = 33,
            .width = 14,
            .height = 12,
            .blend = 2,
        }, frame, x + 7, y + 6);
        const lx: i32 = @intFromFloat(@as(f64, @floatFromInt(p.px())) + @as(f64, d[0]) * 8.0);
        const ly: i32 = @intFromFloat(@as(f64, @floatFromInt(p.py())) + @as(f64, d[1]) * 8.0);
        self.light(game.assets, &game.world, rng, lx, ly, 17, 0);
    }

    pub fn drawHud(self: *Frame, game: *const sim.Game) void {
        const colors = [_]u8{ 113, 75, 139, 254 };

        for (game.players, game.enabled, 0..) |p, enabled, i| {
            if (!enabled) continue;

            const x: i32 = @as(i32, @intCast(i)) * 165;
            const hp: i32 = @intFromFloat(std.math.clamp(p.health / 100.0 * 120.0, 0, 120));
            self.box(x + 20, 1, hp, 3, 116);
            const slot = p.weapons[p.slot];
            const weapon = game.assets.weapons[slot.id];
            const current: f32 = @floatFromInt(if (p.reload > 0) p.reload else slot.ammo);
            const maximum: f32 = @floatFromInt(@max(1, if (p.reload > 0) game.reloadTicks(slot.id) else weapon.ammo));
            const ammo: i32 = @intFromFloat(std.math.clamp(current / maximum * 120.0, 0, 120));
            self.box(x + 20, if (p.reload > 0) 5 else 4, ammo, if (p.reload > 0) 2 else 3, 54);
            if (p.reload > 0) self.textWithFont(game.assets, "R E L O A D I N G . .", x + 40, 3, 24, 16);
            var buf: [16]u8 = undefined;
            const score = std.fmt.bufPrint(&buf, "{d}", .{p.kills}) catch unreachable;
            self.textWithFont(game.assets, score, x + 3, 0, colors[i], 17);
        }
    }

    pub fn cloud(
        self: *Frame,
        assets: *const art.Assets,
        world: *const sim.World,
        x: i32,
        y: i32,
        base_radius: i32,
        age: u16,
    ) void {
        self.cloudWithGame(assets, world, x, y, base_radius, age, null);
    }

    pub fn cloudWithGame(
        self: *Frame,
        assets: *const art.Assets,
        world: *const sim.World,
        x: i32,
        y: i32,
        base_radius: i32,
        age: u16,
        game: ?*const sim.Game,
    ) void {
        if (age >= 30) return;

        // The DOS x87 evaluates the stored 1.4 in extended precision. Its
        // truncation falls below the integer boundary at ages 7, 14, 21, 28.
        const shrink: i32 = if (age == 0) 0 else @divTrunc(@as(i32, age) * 5, 7) + 1;
        const radius = base_radius - shrink;
        if (radius < 3) return;

        const diameter = radius * 2;
        const texture = assets.entries[35];
        const blend = assets.entries[24];
        var yy = @max(0, y - radius);

        while (yy < @min(H, y + radius)) : (yy += 1) {
            const sy: usize = if (game) |g|
                g.legacyScale(diameter, yy - y + radius)
            else
                @intCast(@divTrunc((yy - y + radius) * 100, diameter));
            var xx = @max(0, x - radius);

            while (xx < @min(W, x + radius)) : (xx += 1) {
                if (world.at(xx, yy) == 2) continue;

                const sx: usize = if (game) |g|
                    g.legacyScale(diameter, xx - x + radius)
                else
                    @intCast(@divTrunc((xx - x + radius) * 100, diameter));
                const source = @as(usize, age) * 10000 + sy * 100 + sx;
                if (source >= texture.len) continue;

                const color = texture[source];
                if (color == 0) continue;

                const at: usize = @intCast(yy * W + xx);
                self.indexed[at] = blend[@as(usize, color) * 256 + self.indexed[at]];
            }
        }
    }

    pub fn render(self: *Frame, game: *sim.Game) void {
        const assets = game.assets;
        var lighting_rng = game.rng;
        defer if (game.phase == .playing or game.phase == .selection) {
            game.rng = lighting_rng;
        };

        if (game.phase == .title) {
            @memcpy(&self.indexed, assets.entries[22]);
            // Title artwork uses its own embedded palette.

            for (&self.rgba, self.indexed) |*out, index| out.* = assets.title_palette[index];

            return;
        }

        for (
            &self.indexed,
            game.world.material,
            game.world.foreground,
            game.world.background,
        ) |*out, m, fg, bg|
            out.* = if (m == 0) bg else fg;

        if (game.phase != .playing and game.phase != .paused and
            game.phase != .results and game.phase != .selection)
        {
            self.text(assets, assets.scenes[game.scene_index].name(), 3, 3, 0);
            self.text(assets, assets.scenes[game.scene_index].name(), 2, 2, 30);
        }

        if (game.phase == .playing or game.phase == .paused or game.phase == .results) {
            for (game.players, game.enabled, 0..) |p, enabled, i| {
                if (enabled) {
                    self.drawPlayer(assets, p, i);
                    self.muzzle(game, p, &lighting_rng);
                }
            }

            for (game.entities) |entity| {
                if (!entity.active) continue;

                const x = entity.x >> 10;
                const y = entity.y >> 10;

                if (entity.visual) |sprite| {
                    if (sprite.kind == 256)
                        self.cloudWithGame(assets, &game.world, x, y, sprite.radius, entity.frame, game)
                    else
                        self.drawSprite(assets, sprite, entity.frame, x, y);
                    if (sprite.light > 0) self.light(
                        assets,
                        &game.world,
                        &lighting_rng,
                        x,
                        y,
                        sprite.light,
                        sprite.light_color,
                    );
                    continue;
                }

                switch (entity.style) {
                    .blast => self.cloud(assets, &game.world, x, y, entity.radius, entity.age / 2),
                    .gas => {
                        self.circle(x, y, 3, if (entity.age % 2 == 0) 89 else 100);
                    },
                    .fire => self.circle(x, y, 2, @intCast(44 + entity.age % 12)),
                    .shot => {
                        if (entity.weapon == 3 or entity.weapon == 5 or entity.weapon == 11 or entity.weapon == 16) {
                            self.circle(x, y, 3, entity.color);
                            self.pixel(x - 1, y - 2, 31);
                        } else if (entity.weapon == 7 or entity.weapon == 15) {
                            self.circle(x, y, 3, 23);
                            self.line(x - 4, y, x + 4, y, 29);
                            self.line(x, y - 4, x, y + 4, 29);
                        } else if (entity.weapon == 2 or entity.weapon == 14) {
                            self.circle(x, y, 3, entity.color);
                            self.circle(x, y, 1, 31);
                        } else {
                            self.line(x, y, x - @divTrunc(entity.vx, 700), y - @divTrunc(entity.vy, 700), entity.color);
                            self.pixel(x, y, 31);
                        }
                    },
                    else => self.pixel(x, y, entity.color),
                }
            }

            self.drawHud(game);
        }

        switch (game.phase) {
            .menu => self.menu(game),
            .selection => self.selection(game, &lighting_rng),
            .paused => {
                const labels = [_][]const u8{ "RESUME", "MAIN MENU", "QUIT" };
                const rows_height: i32 = @intCast((labels.len - 1) * 20);
                const content_height = 26 + rows_height + assets.entries[18][1];
                const top = self.menuPanel(assets, 290, 112, content_height);
                self.centered(assets, "PAUSED", top, 31);

                for (labels, 0..) |label, i| {
                    const y = top + 26 + @as(i32, @intCast(i)) * 20;
                    if (game.menu_index % 3 == i) self.menuOutline(assets, y, 240, 28, null);
                    self.centered(assets, label, y, 31);
                }
            },
            .results => {
                const count: i32 = @intCast(std.mem.count(bool, &game.enabled, &.{true}));
                const rows_height = if (count > 0) 29 + (count - 1) * 25 else 0;
                const footer = rows_height + 32;
                const top = self.menuPanel(assets, 370, 200, footer + assets.entries[18][1]);
                self.centered(assets, "MATCH RESULTS", top, 31);
                var y = top + 29;

                for (game.players, game.enabled, 0..) |p, enabled, i| {
                    if (!enabled) continue;

                    self.text(assets, "PLAYER", 160, y, 31);
                    self.number(assets, i + 1, 232, y, 31);
                    self.text(assets, "KILLS", 256, y, 22);
                    self.number(assets, p.kills, 318, y, 31);
                    self.text(assets, "DEATHS", 352, y, 22);
                    self.number(assets, p.deaths, 426, y, 31);
                    y += 25;
                }

                self.centered(assets, "PRESS ENTER", top + footer, 31);
            },
            .help => self.help(game),
            else => {},
        }

        for (&self.rgba, self.indexed) |*out, index|
            out.* = @import("presentation.zig").rgba(assets.entries[0][@as(usize, index) * 3 ..][0..3], game.flash);
    }

    fn menu(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        var scene_chars: usize = "RANDOM".len;
        for (a.scenes) |scene| scene_chars = @max(scene_chars, scene.typeName().len);
        const scene_width = @as(i32, @intCast("SCENE:".len + 1 + scene_chars)) * 11 - 1;
        const labels = [_][]const u8{
            "NEW GAME",
            "SCENE:",
            "REGENERATE LEVEL",
            "INFO",
            "QUIT",
            "PLAYER1 (KEYBOARD1):",
            "PLAYER2 (KEYBOARD2):",
            "PLAYER3 (GAMEPAD1):",
            "PLAYER4 (GAMEPAD2):",
            "LIVES:",
            "RELOAD SPEED:",
            "UNLIMITED CLIPS:",
            "MUSIC:",
        };
        const rows_height: i32 = @intCast((labels.len - 1 + 4) * 14);
        const content_height = 30 + rows_height + a.entries[18][1];
        const top = self.menuPanel(a, 400, content_height + 40, content_height);
        self.centered(a, "MOLEZ V1.10", top, 31);
        var y = top + 30;

        for (std.enums.values(sim.MenuItem), labels) |item, label| {
            const row_width = if (item == .scene) scene_width else 270;
            const left = @divTrunc(W - row_width, 2);
            const right = left + row_width;

            switch (item) {
                .scene, .info, .quit, .player1 => y += 14,
                else => {},
            }

            if (game.menu_index == @backingInt(item)) {
                self.menuOutline(a, y, 294, 18, 11);
            }

            var buffer: [16]u8 = undefined;
            const value: ?[]const u8 = switch (item) {
                .scene => game.sceneLabel(),
                .player1, .player2, .player3, .player4 => blk: {
                    const player = @backingInt(item) - @backingInt(sim.MenuItem.player1);
                    break :blk if (game.enabled[player]) "ON" else "OFF";
                },
                .lives => if (game.lives) |limit| std.fmt.bufPrint(&buffer, "{d}", .{limit}) catch unreachable else "∞",
                .reload_speed => game.reload_speed.label(),
                .unlimited_clips => if (game.unlimited_clips) "ON" else "OFF",
                .music => if (game.music) "ON" else "OFF",
                else => null,
            };

            if (value) |text_value| {
                const value_width = textWidth(text_value);
                self.text(a, label, left, y, 20);
                self.text(a, text_value, right - value_width, y, 25);
            } else {
                self.centered(a, label, y, 30);
            }

            y += 14;
        }
    }

    pub fn selection(self: *Frame, game: *const sim.Game, rng: *sim.Rng) void {
        const a = game.assets;
        const count: i32 = @intCast(std.mem.count(bool, &game.enabled, &.{true}));
        if (count == 0) return;
        const height = count * 95 - 5;
        var y = @divTrunc(H - height, 2);

        for (game.players, game.enabled, 0..) |p, enabled, i| {
            if (!enabled) continue;

            self.shade(a, 20, y, 600, 90);
            // Ready rows contain only the weapon images and their label.
            // Editing rows also include the name, animation and ammunition.
            self.drawLoadout(game, rng, i, y + @as(i32, if (p.ready) 2 else -4));
            y += 95;
        }
    }

    pub fn drawLoadout(self: *Frame, game: *const sim.Game, rng: *sim.Rng, player: usize, y: i32) void {
        const a = game.assets;
        const p = game.players[player];
        const time: usize = game.selection_tick;

        for (p.weapons, 0..) |slot, j| {
            const x: i32 = 200 + @as(i32, @intCast(j)) * 120;
            self.bitmap(a.entries[28][@as(usize, slot.id) * 5000 ..][0..5000], x, y + 18, 100, 50, true);
            if (!p.ready and p.slot == j) self.outline(x, y + 14, 101, 59, @intCast(15 + rng.below(10)));
        }

        if (p.ready) {
            self.text(a, "READY!", 46, y + 58, 29);
        } else {
            const weapon = &a.weapons[p.weapons[p.slot].id];
            self.textWithFont(a, weapon.label(), 30, y + 10, 28, 17);
            const icon = (time * 36 / 100) * 96;
            self.bitmap(a.entries[31][icon..][0..96], 30, y + 80, 12, 8, true);
            const animation = (@as(usize, weapon.id) * 48 + time * 48 / 100) * 408;
            self.bitmap(a.entries[11][animation..][0..408], 40, y + 48, 34, 12, true);
            var buffer: [32]u8 = undefined;
            const stock = if (game.unlimited_clips)
                "UNLIMITED!"
            else
                std.fmt.bufPrint(&buffer, "{d} X {d}", .{ weapon.ammo, weapon.clips }) catch unreachable;
            self.textWithFont(a, stock, 50, y + 82, 28, 16);
        }
    }

    fn help(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        const rows_height: i32 = @intCast((controls.actions.len - 1) * 22);
        const content_height = 62 + rows_height + a.entries[18][1];
        const top = self.menuPanel(a, 570, content_height + 76, content_height);
        self.centered(a, "PLAYER CONTROLS", top, 31);

        self.centeredAt(a, "PLAYER 1", 310, top + 32, 31);
        self.centeredAt(a, "PLAYER 2", 490, top + 32, 31);

        for (controls.actions, 0..) |action, row| {
            const y: i32 = top + 62 + @as(i32, @intCast(row)) * 22;
            var buffer: [16]u8 = undefined;
            const label = std.fmt.bufPrint(&buffer, "{s}:", .{action.label()}) catch unreachable;
            self.text(a, label, 60, y, 27);

            for (controls.bindings, 0..) |layout, player| {
                const center: i32 = 310 + @as(i32, @intCast(player)) * 180;
                self.centeredAt(a, layout[row].label(), center, y, 27);
            }
        }
    }
};
