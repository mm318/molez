const std = @import("std");
const sim = @import("game.zig");
const art = @import("assets.zig");
const W = art.width;
const H = art.height;
const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ\x8f\x8e\x991234567890.,:\"?-!()";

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
    fn shade(self: *Frame, x: i32, y: i32, w: i32, h: i32) void {
        var yy = y;
        while (yy < y + h) : (yy += 1) {
            var xx = x;
            while (xx < x + w) : (xx += 1) if (@mod(xx + yy, 2) == 0) self.pixel(xx, yy, 0);
        }
        self.outline(x, y, w, h, 12);
    }
    fn bitmap(self: *Frame, bytes: []const u8, x: i32, y: i32, w: usize, h: usize, transparent: bool) void {
        if (bytes.len < w * h) return;
        for (0..h) |yy| for (0..w) |xx| {
            const color = bytes[yy * w + xx];
            if (!transparent or color != 0) self.pixel(x + @as(i32, @intCast(xx)), y + @as(i32, @intCast(yy)), color);
        };
    }
    pub fn text(self: *Frame, assets: *const art.Assets, string: []const u8, x: i32, y: i32, color: u8) void {
        var xx = x;
        const font = assets.entries[17];
        for (string) |raw| {
            const ch = std.ascii.toUpper(raw);
            if (std.mem.indexOfScalar(u8, chars, ch)) |index| {
                const glyph = font[2 + index * 64 ..][0..64];
                for (glyph, 0..) |v, i| if (v != 0) self.pixel(xx + @as(i32, @intCast(i % 8)), y + @as(i32, @intCast(i / 8)), color);
            }
            xx += 8;
        }
    }
    fn centered(self: *Frame, assets: *const art.Assets, string: []const u8, y: i32, color: u8) void {
        self.text(assets, string, @divTrunc(W - @as(i32, @intCast(string.len)) * 8, 2), y, color);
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
            while (xx <= radius) : (xx += 1) if (xx * xx + yy * yy <= radius * radius) self.pixel(x + xx, y + yy, color);
        }
    }

    pub fn render(self: *Frame, game: *const sim.Game) void {
        const assets = game.assets;
        if (game.phase == .title) {
            @memcpy(&self.indexed, assets.entries[22]);
            // Title artwork uses its own embedded palette.
            for (&self.rgba, self.indexed) |*out, index| out.* = assets.title_palette[index];
            return;
        }
        for (&self.indexed, game.world.material, game.world.foreground, game.world.background) |*out, m, fg, bg| out.* = if (m == 0) bg else fg;
        self.text(assets, assets.scenes[game.scene_index].name(), 2, 2, 31);
        if (game.phase == .playing or game.phase == .paused or game.phase == .results) {
            for (game.entities) |entity| {
                if (!entity.active) continue;
                const x = entity.x >> 10;
                const y = entity.y >> 10;
                switch (entity.style) {
                    .blast => {
                        const radius = @divTrunc(entity.radius * @as(i32, entity.life), 17);
                        self.circle(x, y, radius, 45);
                        self.circle(x, y, @divTrunc(radius * 2, 3), 54);
                        self.circle(x, y, @divTrunc(radius, 3), 31);
                    },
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
            const colors = [_]u8{ 79, 235, 62, 222 };
            var column: i32 = 0;
            const count = std.mem.count(bool, &game.enabled, &.{true});
            const column_width: i32 = @divTrunc(W, @as(i32, @intCast(@max(1, count))));
            for (game.players, game.enabled, 0..) |p, enabled, i| {
                if (!enabled) continue;
                if (p.health > 0) {
                    if (p.rope) self.line(p.px(), p.py(), p.anchor_x, p.anchor_y, 29);
                    var frame: usize = undefined;
                    if (@abs(p.vx) > 15 and p.grounded) {
                        frame = @as(usize, if (p.facing > 0) 20 else 0) + (p.animation / 3) % 20;
                    } else if (p.facing > 0) {
                        frame = @intCast(76 - @divTrunc(@as(i32, p.aim) * 10, 39));
                    } else {
                        frame = @intCast(75 + @divTrunc(@as(i32, p.aim) * 10, 39));
                    }
                    frame = @min(111, frame);
                    self.bitmap(assets.entries[1][(i * 112 + frame) * 396 ..][0..396], p.px() - 9, p.py() - 8, 18, 22, true);
                    const d = sim.Game.direction(p);
                    const cx = p.px() + @as(i32, @intFromFloat(d[0] * 22));
                    const cy = p.py() + @as(i32, @intFromFloat(d[1] * 22));
                    self.pixel(cx - 1, cy, colors[i]);
                    self.pixel(cx + 1, cy, colors[i]);
                    self.pixel(cx, cy - 1, colors[i]);
                    self.pixel(cx, cy + 1, colors[i]);
                }
                const x = column * column_width;
                self.box(x, 0, column_width, 27, 0);
                self.number(assets, i + 1, x + 2, 1, colors[i]);
                self.outline(x + 13, 0, 103, 6, colors[i]);
                self.box(x + 15, 2, @intFromFloat(@max(0, p.health)), 2, 76);
                const label = assets.weapons[p.weapons[p.slot].id].label();
                self.text(assets, label[0..@min(label.len, @as(usize, @intCast(column_width - 4)) / 8)], x + 3, 10, colors[i]);
                if (p.health <= 0) {
                    self.text(assets, if (p.deaths < game.lives) "RESPAWNING" else "ELIMINATED", x + 3, 20, 25);
                } else {
                    self.number(assets, p.weapons[p.slot].ammo, x + 3, 20, 31);
                    self.text(assets, ":", x + 28, 20, 20);
                    self.number(assets, p.weapons[p.slot].clips, x + 38, 20, 24);
                    if (p.reload > 0) {
                        self.text(assets, "RELOAD", x + 68, 20, 40);
                        const max = assets.weapons[p.weapons[p.slot].id].reload;
                        const bar_width: u32 = @intCast(@min(60, column_width - 150));
                        self.box(x + 120, 21, @intCast(@as(u32, p.reload) * bar_width / @max(1, max)), 3, colors[i]);
                    }
                }
                self.number(assets, game.lives -| p.deaths, x + column_width - 22, 1, colors[i]);
                column += 1;
            }
        }
        switch (game.phase) {
            .menu => self.menu(game),
            .selection => self.selection(game),
            .paused => {
                self.shade(175, 140, 290, 112);
                self.centered(assets, "PAUSED", 155, 31);
                const labels = [_][]const u8{ "RESUME", "MAIN MENU", "QUIT" };
                for (labels, 0..) |label, i| {
                    const y = 181 + @as(i32, @intCast(i)) * 20;
                    if (game.menu_index % 3 == i) self.outline(200, y - 3, 240, 14, 28);
                    self.centered(assets, label, y, 31);
                }
            },
            .results => {
                self.shade(135, 105, 370, 200);
                self.centered(assets, "MATCH RESULTS", 122, 31);
                for (game.players, game.enabled, 0..) |p, enabled, i| {
                    if (!enabled) continue;
                    const y = 151 + @as(i32, @intCast(i)) * 25;
                    self.text(assets, "PLAYER", 160, y, 31);
                    self.number(assets, i + 1, 218, y, 31);
                    self.text(assets, "KILLS", 256, y, 22);
                    self.number(assets, p.kills, 310, y, 31);
                    self.text(assets, "DEATHS", 352, y, 22);
                    self.number(assets, p.deaths, 412, y, 31);
                }
                self.centered(assets, "PRESS ENTER", 283, 31);
            },
            .help => self.help(game),
            else => {},
        }
        for (&self.rgba, self.indexed) |*out, index| out.* = assets.palette[index];
    }
    fn menu(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        self.shade(111, 43, 418, 312);
        self.centered(a, "MOLEZ V1.10", 59, 31);
        const labels = [_][]const u8{ "NEW GAME", "REGENERATE LEVEL", "SCENE", "PLAYER 1", "PLAYER 2", "PLAYER 3", "PLAYER 4", "LIVES", "UNLIMITED CLIPS", "MUSIC", "CONTROLS", "QUIT" };
        for (labels, 0..) |label, i| {
            const y = 85 + @as(i32, @intCast(i)) * 21;
            if (game.menu_index == i) self.outline(126, y - 4, 388, 17, 27);
            self.text(a, label, 144, y, if (game.menu_index == i) 31 else 24);
            if (i == 2) {
                const name = a.scenes[game.scene_index].name();
                self.text(a, name[0..@min(22, name.len)], 316, y, 31);
            } else if (i >= 3 and i <= 6) {
                self.text(a, if (game.enabled[i - 3]) "ON" else "OFF", 454, y, if (game.enabled[i - 3]) 31 else 12);
            } else if (i == 7) self.number(a, game.lives, 454, y, 31) else if (i == 8) self.text(a, if (game.unlimited_clips) "ON" else "OFF", 454, y, 31) else if (i == 9) self.text(a, if (game.music) "ON" else "OFF", 454, y, 31);
        }
        self.centered(a, "ARROWS AND ENTER TO SELECT", 376, 25);
    }
    fn selection(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        var row: i32 = 0;
        for (game.players, game.enabled, 0..) |p, enabled, i| {
            if (!enabled) continue;
            const y = 6 + row * 93;
            self.shade(7, y, 626, 89);
            self.text(a, "PLAYER", 15, y + 6, 25);
            self.number(a, i + 1, 72, y + 6, 31);
            if (p.ready) self.text(a, "READY", 15, y + 30, 31);
            for (p.weapons, 0..) |slot, j| {
                const x = 105 + @as(i32, @intCast(j)) * 173;
                if (!p.ready and p.slot == j) self.outline(x - 3, y + 4, 168, 78, 31);
                self.bitmap(a.entries[28][@as(usize, slot.id) * 5000 ..][0..5000], x + 30, y + 20, 100, 50, true);
                const name = a.weapons[slot.id].label();
                self.text(a, name, x + @divTrunc(162 - @as(i32, @intCast(name.len)) * 8, 2), y + 7, 31);
                self.number(a, a.weapons[slot.id].ammo, x + 55, y + 70, 26);
                self.text(a, ":", x + 77, y + 70, 26);
                self.number(a, a.weapons[slot.id].clips, x + 94, y + 70, 26);
            }
            row += 1;
        }
        self.centered(a, "CHOOSE THREE WEAPONS - FIRE TO READY", 382, 31);
    }
    fn help(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        self.shade(35, 35, 570, 325);
        self.centered(a, "CONTROLS", 52, 31);
        const lines = [_][]const u8{
            "              PLAYER 1     PLAYER 2",    "MOVE          D AND G      LEFT RIGHT", "AIM           R AND F      UP DOWN",
            "JUMP          LEFT SHIFT   RIGHT SHIFT", "FIRE          LEFT CTRL    RIGHT CTRL", "MODIFIER      CAPS LOCK    RETURN",
            "DIG           MOD AND FIRE",             "CHANGE GUN    MOD AND MOVE",            "GRAPPLE       MOD AND JUMP",
            "PLAYER 3      KEYPAD 4 5 8 2 . 0 ENTER", "PLAYER 4      CONNECT A GAMEPAD",       "ESCAPE PAUSES - F11 FULLSCREEN",
            "M TO MUTE - ENTER TO RETURN",
        };
        for (lines, 0..) |line_, i| self.text(a, line_, 60, 82 + @as(i32, @intCast(i)) * 19, 27);
    }
};
