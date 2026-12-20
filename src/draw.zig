const std = @import("std");
const sim = @import("game.zig");
const art = @import("assets.zig");
const controls = @import("controls.zig");
const sprites = @import("sprites.zig");

const W = art.width;
const H = art.height;
const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ\x8f\x8e\x991234567890.,:\"?-!()";
const infinity_symbol = "∞";
const multiplication_symbol = "×";
const multiplication_bitmap = [_]u3{ 0b101, 0b010, 0b101 };
const letter_spacing = 1;
const font_header_size = 2;
const menu_outline_padding = 4;
const aim_degrees_per_frame = 3.9;
const infinity_bitmap = [_]u10{
    0b0110000110,
    0b1001001001,
    0b1000110001,
    0b1001001001,
    0b0110000110,
};

const Color = struct {
    const black = 0;
    const white = 31;
    const menu_action = 30;
    const menu_label = 20;
    const menu_value = 25;
    const controls = 27;
    const detail = 28;
    const ready = 29;
    const result_label = 22;
    const menu_outline = 18;
    const menu_outline_inner = 11;
    const health = 54;
    const reloading = 24;
    const player_scores = [_]u8{ 113, 75, 139, 254 };
};

const LoadoutLayout = struct {
    const margin_x = 20;
    const panel_width = W - margin_x * 2;
    const panel_height = 90;
    const panel_gap = 5;
    const panel_stride = panel_height + panel_gap;
    const preview_width = 100;
    const preview_height = 50;
    const preview_pixels = preview_width * preview_height;
    const preview_left = 200;
    const preview_top = 18;
    const preview_gap = 20;
    const preview_stride = preview_width + preview_gap;
    const outline_top_padding = 4;
    const outline_bottom_padding = 5;
    const outline_width = preview_width + 1;
    const outline_height = preview_height + outline_top_padding + outline_bottom_padding;
    const outline_color_first = 15;
    const outline_color_count = 10;
    const ready_left = 46;
    const ready_top = 58;
    const name_left = margin_x + 10;
    const name_top = 10;
    const ammo_top = 80;
    const animation_left = name_left + 10;
    const animation_top = 48;
    const animation_width = 34;
    const animation_height = 12;
    const animation_pixels = animation_width * animation_height;
    const stock_left = animation_left + 10;
    const stock_top = ammo_top + 2;
};

const HudLayout = struct {
    const player_width: i32 = @intCast(W / Color.player_scores.len);
    const margin_x = 3;
    const top = 2;
    const column_gap = -7;
    const inter_player_gap = 9;
    const score_cells = 2;
    const icon_height = sprites.effect_28.height / 2;
    const icon_width = LoadoutLayout.preview_width * icon_height / LoadoutLayout.preview_height;
    // Preserve the ammunition column's width while shrinking the image.
    const weapon_column_width = LoadoutLayout.preview_width * sprites.effect_28.height / LoadoutLayout.preview_height;
    const ammo_gap = 2;
    const health_height = 6;
    const reload_text = "R E L O A D I N G . .";
};

fn fontHeight(assets: *const art.Assets) i32 {
    return assets.entries[art.Entry.menu_font][1];
}

fn cellsWidth(assets: *const art.Assets, count: usize) i32 {
    const glyph_width: i32 = assets.entries[art.Entry.menu_font][0];
    return @as(i32, @intCast(count)) * (glyph_width + letter_spacing) - letter_spacing;
}

fn textWidth(assets: *const art.Assets, string: []const u8) i32 {
    return fontTextWidth(assets, string, art.Entry.menu_font);
}

fn fontTextWidth(assets: *const art.Assets, string: []const u8, entry: usize) i32 {
    const font = assets.entries[entry];
    const width: i32 = font[0];
    const symbol_width: i32 = @intCast(infinityWidth(font[1]));
    const multiplier_width: i32 = @intCast(multiplicationSize(font[1]));
    const infinities = std.mem.count(u8, string, infinity_symbol);
    const multiplications = std.mem.count(u8, string, multiplication_symbol);
    const glyphs: i32 = @intCast(string.len - (infinity_symbol.len - 1) * infinities -
        (multiplication_symbol.len - 1) * multiplications);
    return glyphs * (width + letter_spacing) - letter_spacing +
        @as(i32, @intCast(infinities)) * (symbol_width - width) +
        @as(i32, @intCast(multiplications)) * (multiplier_width - width);
}

fn infinityWidth(height: usize) usize {
    return height * @bitSizeOf(@TypeOf(infinity_bitmap[0])) / infinity_bitmap.len;
}

fn multiplicationSize(font_height: usize) usize {
    const inset = font_height / 4;
    return @max(multiplication_bitmap.len, font_height - inset * 2);
}

fn ammoText(buffer: []u8, shots: u16, clips: ?u16) []const u8 {
    return if (clips) |count|
        std.fmt.bufPrint(buffer, "{d}{s}{d}", .{ shots, multiplication_symbol, count }) catch unreachable
    else
        std.fmt.bufPrint(buffer, "{d}{s}{s}", .{ shots, multiplication_symbol, infinity_symbol }) catch unreachable;
}

fn centeredGlyphOffset(glyph: []const u8, width: usize) i32 {
    var first = width;
    var last: usize = 0;

    for (glyph, 0..) |pixel, i| {
        if (pixel == 0) continue;
        first = @min(first, i % width);
        last = @max(last, i % width);
    }

    if (first == width) return 0;
    const centered_left = (width - (last - first + 1)) / 2;
    return @as(i32, @intCast(centered_left)) - @as(i32, @intCast(first));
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
        const palette = assets.entries[art.Entry.palette];
        // Match the DOS conversion from summed six-bit RGB to grayscale.
        const grayscale_shift = 4;
        var yy = @max(0, y);

        while (yy < @min(H, y + h)) : (yy += 1) {
            var xx = @max(0, x);

            while (xx < @min(W, x + w)) : (xx += 1) {
                const at: usize = @intCast(yy * W + xx);
                const color: usize = self.indexed[at];
                const sum = @as(u16, palette[color * 3]) + palette[color * 3 + 1] + palette[color * 3 + 2];
                self.indexed[at] = @intCast(sum >> grayscale_shift);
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

    fn weaponPreview(self: *Frame, assets: *const art.Assets, weapon: u8, x: i32, y: i32, height: usize) void {
        const layout = LoadoutLayout;
        const width = layout.preview_width * height / layout.preview_height;
        const source = assets.entries[art.Entry.weapon_previews][@as(usize, weapon) * layout.preview_pixels ..];

        for (0..height) |row| {
            const source_row = row * layout.preview_height / height;

            for (0..width) |column| {
                const source_column = column * layout.preview_width / width;
                const color = source[source_row * layout.preview_width + source_column];
                if (color != 0) self.pixel(x + @as(i32, @intCast(column)), y + @as(i32, @intCast(row)), color);
            }
        }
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
        while (at < string.len) {
            if (std.mem.startsWith(u8, string[at..], infinity_symbol)) {
                const glyph_width = infinityWidth(height);
                self.infinityGlyph(xx, y, glyph_width, height, color);
                xx += @as(i32, @intCast(glyph_width)) + letter_spacing;
                at += infinity_symbol.len;
                continue;
            }

            if (std.mem.startsWith(u8, string[at..], multiplication_symbol)) {
                const size = multiplicationSize(height);
                self.multiplicationGlyph(xx, y + @as(i32, @intCast((height - size) / 2)), size, color);
                xx += @as(i32, @intCast(size)) + letter_spacing;
                at += multiplication_symbol.len;
                continue;
            }

            const raw = string[at];
            at += 1;
            const ch = std.ascii.toUpper(raw);

            if (std.mem.indexOfScalar(u8, chars, ch)) |index| {
                const glyph = font[font_header_size + index * width * height ..][0 .. width * height];
                const offset = if (ch == '1') centeredGlyphOffset(glyph, width) else 0;

                for (glyph, 0..) |v, i| if (v != 0) self.pixel(
                    xx + offset + @as(i32, @intCast(i % width)),
                    y + @as(i32, @intCast(i / width)),
                    color,
                );
            }

            xx += @as(i32, @intCast(width)) + letter_spacing;
        }
    }

    fn infinityGlyph(self: *Frame, x: i32, y: i32, width: usize, height: usize, color: u8) void {
        const glyph_width = @bitSizeOf(@TypeOf(infinity_bitmap[0]));

        for (0..height) |row| {
            const bits = infinity_bitmap[row * infinity_bitmap.len / height];
            for (0..width) |column| {
                const shift: u4 = @intCast(glyph_width - 1 - column * glyph_width / width);
                if (bits & (@as(u10, 1) << shift) != 0) {
                    self.pixel(x + @as(i32, @intCast(column)), y + @as(i32, @intCast(row)), color);
                }
            }
        }
    }

    fn multiplicationGlyph(self: *Frame, x: i32, y: i32, size: usize, color: u8) void {
        const source_width = @bitSizeOf(@TypeOf(multiplication_bitmap[0]));

        for (0..size) |row| {
            const bits = multiplication_bitmap[row * multiplication_bitmap.len / size];

            for (0..size) |column| {
                const shift: u2 = @intCast(source_width - 1 - column * source_width / size);
                if (bits & (@as(u3, 1) << shift) != 0) {
                    self.pixel(x + @as(i32, @intCast(column)), y + @as(i32, @intCast(row)), color);
                }
            }
        }
    }

    pub fn text(self: *Frame, assets: *const art.Assets, string: []const u8, x: i32, y: i32, color: u8) void {
        self.textWithFont(assets, string, x, y, color, art.Entry.menu_font);
    }

    fn centered(self: *Frame, assets: *const art.Assets, string: []const u8, y: i32, color: u8) void {
        self.centeredAt(assets, string, @divTrunc(W, 2), y, color);
    }

    fn centeredAt(self: *Frame, assets: *const art.Assets, string: []const u8, center: i32, y: i32, color: u8) void {
        const width = textWidth(assets, string);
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
        const height = fontHeight(assets) + menu_outline_padding * 2;
        const left = @divTrunc(W - width, 2);
        self.outline(left, y - menu_outline_padding, width, height, color);
        if (inner_color) |inner| self.outline(left + 1, y - menu_outline_padding + 1, width - 2, height - 2, inner);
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

        // Bound the work for trails whose endpoints lie far off screen.
        const max_line_steps = 2000;
        const steps = @min(max_line_steps, @as(usize, @intCast(@max(dx, -dy) + 1)));
        for (0..steps) |_| {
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
        sprite: sprites.Sprite,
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
                sprites.Blend.unblended => color,
                sprites.Blend.destination_first => assets.entries[art.Entry.sprite_blend][
                    @as(usize, self.indexed[at]) * art.palette_size + color
                ],
                else => assets.entries[art.Entry.sprite_blend][@as(usize, color) * art.palette_size + self.indexed[at]],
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
        const intensity_levels = 32;
        const band_size = art.palette_size * intensity_levels;
        const table = assets.entries[art.Entry.lighting];
        const band_count = table.len / band_size;
        const ray_component_bytes = @sizeOf(i16);
        const ray_bytes = ray_component_bytes * 2;
        const full_turn: i32 = @intCast(art.data.rays.len / ray_bytes);
        const max_angular_step = full_turn / 4;
        const ray_spacing_radius_product = 135;
        const ray_scale = 128;
        const max_lit_rays = 4;
        const min_unlit_rays = 4;
        const unlit_ray_variation = 20;
        const first_distance = 3;
        const terrain_intensity = 12;
        const air_intensity = 6;
        if (radius < 1 or color >= band_count or world.at(x, y) != sim.World.air) return;

        const step = std.math.clamp(@divTrunc(ray_spacing_radius_product, radius), 1, max_angular_step);
        var angle: i32 = @intCast(rng.below(@intCast(step + 1)));
        var on: i32 = 0;
        var off: i32 = 0;
        const band = @as(usize, color) * band_size;

        while (angle < full_turn) : (angle += step) {
            var xx = x * ray_scale;
            var yy = y * ray_scale;

            if (on < 1) {
                off -= 1;

                if (off < 1) {
                    on = @as(i32, @intCast(rng.below(max_lit_rays))) + 1;
                    off = @as(i32, @intCast(rng.below(unlit_ray_variation))) + min_unlit_rays;
                }
            }

            const at = @as(usize, @intCast(angle)) * ray_bytes;
            const dx = std.mem.readInt(i16, art.data.rays[at..][0..ray_component_bytes], .little);
            const dy = std.mem.readInt(
                i16,
                art.data.rays[at + ray_component_bytes ..][0..ray_component_bytes],
                .little,
            );
            var distance: i32 = first_distance;

            while (distance < radius) : (distance += 1) {
                xx += dx;
                yy += dy;
                const px = @divTrunc(xx, ray_scale);
                const py = @divTrunc(yy, ray_scale);
                if (px < 0 or px >= W or py < 0 or py >= H) break;

                const index: usize = @intCast(py * W + px);
                const light_index = band + @as(usize, self.indexed[index]) * intensity_levels;

                if (world.at(px, py) != sim.World.air) {
                    self.indexed[index] = table[light_index + terrain_intensity];
                    break;
                }

                if (on > 0) {
                    self.indexed[index] = table[light_index + air_intensity];
                }
            }

            on -= 1;
        }
    }

    pub fn drawPlayer(self: *Frame, assets: *const art.Assets, p: sim.Player, index: usize) void {
        if (p.health <= 0) return;

        const sheet = sprites.effect_28;
        const frame_pixels = sheet.width * sheet.height;
        const aiming_frames = sheet.frames - sim.Player.walking_frames * 2;
        const right_aim_start: f64 = @floatFromInt(sim.Player.walking_frames * 2 + aiming_frames / 2);
        const left_aim_start = right_aim_start - 1;
        const anchor_x = sheet.width / 2 - 1;
        const anchor_y = sheet.height / 2 - 2;
        const crosshair_size = 5;
        const crosshair_origin_offset = crosshair_size / 2;
        const crosshair_distance = 20;
        const reload_marker_y_offset = 3;
        const frame: usize = if (p.walking > 0 or p.reload > 0)
            (if (p.facing > 0) @as(usize, sim.Player.walking_frames) else 0) + p.animation % sim.Player.walking_frames
        else if (p.facing > 0)
            @intFromFloat(right_aim_start - @as(f64, @floatFromInt(p.aim)) / aim_degrees_per_frame + 0.5)
        else
            @intFromFloat(left_aim_start + @as(f64, @floatFromInt(p.aim)) / aim_degrees_per_frame + 0.5);
        const offset = (index * sheet.frames + frame) * frame_pixels;
        self.bitmap(
            assets.entries[sheet.entry][offset..][0..frame_pixels],
            p.px() - anchor_x,
            p.py() - anchor_y,
            sheet.width,
            sheet.height,
            true,
        );
        const direction = sim.Game.direction(p);
        const cx: i32 = @intFromFloat(@as(f32, @floatFromInt(p.px() - crosshair_origin_offset)) +
            direction[0] * crosshair_distance);
        const cy: i32 = @intFromFloat(@as(f32, @floatFromInt(p.py() - crosshair_origin_offset)) +
            direction[1] * crosshair_distance);
        self.bitmap(assets.entries[art.Entry.crosshair], cx, cy, crosshair_size, crosshair_size, true);
        if (p.reload > 0) self.textWithFont(
            assets,
            "R",
            p.px() - crosshair_origin_offset,
            p.py() - reload_marker_y_offset,
            Color.detail,
            art.Entry.tiny_font,
        );
    }

    pub fn muzzle(self: *Frame, game: *sim.Game, p: sim.Player, rng: *sim.Rng) void {
        if (p.health <= 0 or p.muzzle == 0) return;

        const sprite: sprites.Sprite = .{
            .kind = 0,
            .entry = art.Entry.muzzle_flash,
            .width = 14,
            .height = 12,
            .blend = sprites.Blend.source_first,
        };
        const frame_count: i32 = @intCast(game.assets.entries[sprite.entry].len / (sprite.width * sprite.height));
        const right_aim_start: f64 = @floatFromInt(@divTrunc(frame_count, 2));
        const left_aim_start = right_aim_start - 1;
        const frame_jitter = 3;
        const muzzle_origin_x = sprite.width / 2;
        const muzzle_origin_y = sprite.height / 2 - 1;
        const muzzle_distance = 16.0;
        const light_distance = muzzle_distance / 2;
        const light_radius = 17;
        const light_color = 0;
        const angle: f64 = if (p.facing > 0)
            right_aim_start - @as(f64, @floatFromInt(p.aim)) / aim_degrees_per_frame
        else
            left_aim_start + @as(f64, @floatFromInt(p.aim)) / aim_degrees_per_frame;
        const frame: u16 = @intCast(@mod(
            @as(i32, @intFromFloat(angle + 0.5)) - frame_jitter +
                @as(i32, @intCast(rng.below(frame_jitter * 2 + 1))),
            frame_count,
        ));
        const d = sim.Game.direction(p);
        const origin_x: f64 = @floatFromInt(p.px() - muzzle_origin_x);
        const origin_y: f64 = @floatFromInt(p.py() - muzzle_origin_y);
        const x: i32 = @intFromFloat(origin_x + @as(f64, d[0]) * muzzle_distance);
        const y: i32 = @intFromFloat(origin_y + @as(f64, d[1]) * muzzle_distance);
        self.drawSprite(game.assets, sprite, frame, x + sprite.width / 2, y + sprite.height / 2);
        const lx: i32 = @intFromFloat(@as(f64, @floatFromInt(p.px())) + @as(f64, d[0]) * light_distance);
        const ly: i32 = @intFromFloat(@as(f64, @floatFromInt(p.py())) + @as(f64, d[1]) * light_distance);
        self.light(game.assets, &game.world, rng, lx, ly, light_radius, light_color);
    }

    fn fragCount(
        self: *Frame,
        assets: *const art.Assets,
        count: i16,
        x: i32,
        y: i32,
        width: i32,
        color: u8,
    ) void {
        var buffer: [16]u8 = undefined;
        const score = std.fmt.bufPrint(&buffer, "{d}", .{count}) catch unreachable;
        const native_width = fontTextWidth(assets, score, art.Entry.small_font);
        if (native_width <= width) {
            self.textWithFont(assets, score, x + width - native_width, y, color, art.Entry.small_font);
            return;
        }

        // Keep longer scores readable inside the space reserved for two digits.
        const font = assets.entries[art.Entry.small_font];
        const glyph_width: usize = font[0];
        const glyph_height: usize = font[1];
        const glyph_pixels = glyph_width * glyph_height;

        for (0..@intCast(width)) |column| {
            const source_column = column * @as(usize, @intCast(native_width)) / @as(usize, @intCast(width));
            const cell = source_column / (glyph_width + letter_spacing);
            const glyph_column = source_column % (glyph_width + letter_spacing);
            if (glyph_column >= glyph_width) continue;
            const index = std.mem.indexOfScalar(u8, chars, score[cell]) orelse continue;
            const glyph = font[font_header_size + index * glyph_pixels ..][0..glyph_pixels];
            const offset = if (score[cell] == '1') centeredGlyphOffset(glyph, glyph_width) else 0;
            const source_x = @as(i32, @intCast(glyph_column)) - offset;
            if (source_x < 0 or source_x >= glyph_width) continue;

            for (0..glyph_height) |row| {
                if (glyph[row * glyph_width + @as(usize, @intCast(source_x))] != 0) {
                    self.pixel(x + @as(i32, @intCast(column)), y + @as(i32, @intCast(row)), color);
                }
            }
        }
    }

    pub fn drawHud(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        const layout = HudLayout;
        const score_font = a.entries[art.Entry.small_font];
        const ammo_font = a.entries[art.Entry.tiny_font];
        const score_width: i32 = layout.score_cells * (@as(i32, score_font[0]) + letter_spacing) - letter_spacing;
        const weapon_left = layout.margin_x + score_width + layout.column_gap;
        const health_left = weapon_left + layout.weapon_column_width + layout.column_gap;
        const health_right = layout.player_width + layout.margin_x - layout.inter_player_gap;
        const health_width = health_right - health_left;
        const height = layout.icon_height + layout.ammo_gap + @as(i32, ammo_font[1]);
        const score_top = layout.top + @divTrunc(height - score_font[1], 2);
        const health_top = layout.top + @divTrunc(height - layout.health_height, 2);
        const reload_top = layout.top + @divTrunc(height - ammo_font[1], 2);
        const reload_width = fontTextWidth(a, layout.reload_text, art.Entry.tiny_font);

        for (game.players, game.enabled, 0..) |p, enabled, i| {
            if (!enabled) continue;

            const x = @as(i32, @intCast(i)) * layout.player_width;
            const slot = p.weapons[p.slot];
            self.fragCount(a, p.kills, x + layout.margin_x, score_top, score_width, Color.player_scores[i]);
            self.weaponPreview(
                a,
                slot.id,
                x + weapon_left + @divTrunc(layout.weapon_column_width - layout.icon_width, 2),
                layout.top,
                layout.icon_height,
            );
            var buffer: [32]u8 = undefined;
            const stock = ammoText(&buffer, slot.ammo, if (game.unlimited_clips) null else slot.clips);
            const stock_width = fontTextWidth(a, stock, art.Entry.tiny_font);
            self.textWithFont(
                a,
                stock,
                x + weapon_left + @divTrunc(layout.weapon_column_width - stock_width, 2),
                layout.top + layout.icon_height + layout.ammo_gap,
                Color.detail,
                art.Entry.tiny_font,
            );
            const hp: i32 = @intFromFloat(std.math.clamp(p.health / sim.max_health, 0, 1) *
                @as(f32, @floatFromInt(health_width)));
            self.box(x + health_left, health_top, hp, layout.health_height, Color.health);

            if (p.reload > 0) self.textWithFont(
                a,
                layout.reload_text,
                x + health_left + @divTrunc(health_width - reload_width, 2),
                reload_top,
                Color.reloading,
                art.Entry.tiny_font,
            );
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
        const texture_width = 100;
        const texture_height = texture_width;
        const frame_pixels = texture_width * texture_height;
        const texture = assets.entries[art.Entry.cloud];
        const frame_count = texture.len / frame_pixels;
        const minimum_radius = 3;
        const shrink_pixels_per_cycle = 5;
        const shrink_ticks_per_cycle = 7;
        if (age >= frame_count) return;

        // The DOS x87 evaluates the stored 1.4 in extended precision. Its
        // truncation falls below the integer boundary at ages 7, 14, 21, 28.
        const shrink: i32 = if (age == 0)
            0
        else
            @divTrunc(@as(i32, age) * shrink_pixels_per_cycle, shrink_ticks_per_cycle) + 1;
        const radius = base_radius - shrink;
        if (radius < minimum_radius) return;

        const diameter = radius * 2;
        const blend = assets.entries[art.Entry.cloud_blend];
        var yy = @max(0, y - radius);

        while (yy < @min(H, y + radius)) : (yy += 1) {
            const sy: usize = if (game) |g|
                g.legacyScale(diameter, yy - y + radius)
            else
                @intCast(@divTrunc((yy - y + radius) * texture_height, diameter));
            var xx = @max(0, x - radius);

            while (xx < @min(W, x + radius)) : (xx += 1) {
                if (world.at(xx, yy) == sim.World.indestructible) continue;

                const sx: usize = if (game) |g|
                    g.legacyScale(diameter, xx - x + radius)
                else
                    @intCast(@divTrunc((xx - x + radius) * texture_width, diameter));
                const source = @as(usize, age) * frame_pixels + sy * texture_width + sx;
                if (source >= texture.len) continue;

                const color = texture[source];
                if (color == 0) continue;

                const at: usize = @intCast(yy * W + xx);
                self.indexed[at] = blend[@as(usize, color) * art.palette_size + self.indexed[at]];
            }
        }
    }

    fn drawFallbackEntity(self: *Frame, game: *const sim.Game, entity: sim.Entity, x: i32, y: i32) void {
        const explosion_frame_ticks = 2;
        const gas_radius = 3;
        const gas_colors = [_]u8{ 89, 100 };
        const fire_radius = 2;
        const first_fire_color = 44;
        const fire_color_count = 12;
        const projectile_radius = 3;
        const orb_color = 23;
        const spoke_color = 29;
        const spoke_radius = projectile_radius + 1;
        const trail_velocity_divisor = 700;

        switch (entity.style) {
            .blast => self.cloud(game.assets, &game.world, x, y, entity.radius, entity.age / explosion_frame_ticks),
            .gas => self.circle(x, y, gas_radius, gas_colors[entity.age % gas_colors.len]),
            .fire => self.circle(x, y, fire_radius, @intCast(first_fire_color + entity.age % fire_color_count)),
            .shot => switch (entity.weapon) {
                @backingInt(art.WeaponId.mini_nuke),
                @backingInt(art.WeaponId.grenade_launcher),
                @backingInt(art.WeaponId.gas_grenade),
                @backingInt(art.WeaponId.mulatov_cocktail),
                => {
                    self.circle(x, y, projectile_radius, entity.color);
                    self.pixel(x - 1, y - 2, Color.white);
                },
                @backingInt(art.WeaponId.jump_mines), @backingInt(art.WeaponId.spikeball_shooter) => {
                    self.circle(x, y, projectile_radius, orb_color);
                    self.line(x - spoke_radius, y, x + spoke_radius, y, spoke_color);
                    self.line(x, y - spoke_radius, x, y + spoke_radius, spoke_color);
                },
                @backingInt(art.WeaponId.blood_seeker), @backingInt(art.WeaponId.plasma_gun) => {
                    self.circle(x, y, projectile_radius, entity.color);
                    self.circle(x, y, 1, Color.white);
                },
                else => {
                    self.line(
                        x,
                        y,
                        x - @divTrunc(entity.vx, trail_velocity_divisor),
                        y - @divTrunc(entity.vy, trail_velocity_divisor),
                        entity.color,
                    );
                    self.pixel(x, y, Color.white);
                },
            },
            else => self.pixel(x, y, entity.color),
        }
    }

    pub fn render(self: *Frame, game: *sim.Game) void {
        const assets = game.assets;
        var lighting_rng = game.rng;
        defer if (game.phase == .playing or game.phase == .selection) {
            game.rng = lighting_rng;
        };

        if (game.phase == .title) {
            @memcpy(&self.indexed, assets.entries[art.Entry.title]);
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
            out.* = if (m == sim.World.air) bg else fg;

        if (game.phase != .playing and game.phase != .paused and
            game.phase != .results and game.phase != .selection)
        {
            const label_inset = 2;
            const shadow_offset = 1;
            self.text(
                assets,
                assets.scenes[game.scene_index].name(),
                label_inset + shadow_offset,
                label_inset + shadow_offset,
                Color.black,
            );
            self.text(assets, assets.scenes[game.scene_index].name(), label_inset, label_inset, Color.menu_action);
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

                const x = entity.x >> sim.position_fraction_bits;
                const y = entity.y >> sim.position_fraction_bits;

                if (entity.visual) |sprite| {
                    if (sprite.kind == sprites.cloud_kind)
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

                self.drawFallbackEntity(game, entity, x, y);
            }

            self.drawHud(game);
        }

        switch (game.phase) {
            .menu => self.menu(game),
            .selection => self.selection(game, &lighting_rng),
            .paused => self.paused(game),
            .results => self.results(game),
            .help => self.help(game),
            else => {},
        }

        for (&self.rgba, self.indexed) |*out, index| out.* = @import("presentation.zig").rgba(
            assets.entries[art.Entry.palette][@as(usize, index) * 3 ..][0..3],
            game.flash,
        );
    }

    fn menu(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        const panel_width = 400;
        const panel_padding_y = 20;
        const option_width = 270;
        const option_padding_x = 12;
        const title_gap = 20;
        const row_gap = 4;
        const row_stride = fontHeight(a) + row_gap;
        const first_row = fontHeight(a) + title_gap;
        const section_starts = [_]sim.MenuItem{ .scene, .info, .quit, .player1 };
        var scene_chars: usize = "RANDOM".len;
        for (a.scenes) |scene| scene_chars = @max(scene_chars, scene.typeName().len);
        const scene_width = cellsWidth(a, "SCENE:".len + 1 + scene_chars);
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
        const rows_height = @as(i32, @intCast(labels.len - 1 + section_starts.len)) * row_stride;
        const content_height = first_row + rows_height + fontHeight(a);
        const top = self.menuPanel(a, panel_width, content_height + panel_padding_y * 2, content_height);
        self.centered(a, "MOLEZ V1.10", top, Color.white);
        var y = top + first_row;

        for (std.enums.values(sim.MenuItem), labels) |item, label| {
            const row_width = if (item == .scene) scene_width else option_width;
            const left = @divTrunc(W - row_width, 2);
            const right = left + row_width;

            if (std.mem.indexOfScalar(sim.MenuItem, &section_starts, item) != null) y += row_stride;

            if (game.menu_index == @backingInt(item)) {
                self.menuOutline(
                    a,
                    y,
                    option_width + option_padding_x * 2,
                    Color.menu_outline,
                    Color.menu_outline_inner,
                );
            }

            var buffer: [16]u8 = undefined;
            const value: ?[]const u8 = switch (item) {
                .scene => game.sceneLabel(),
                .player1, .player2, .player3, .player4 => blk: {
                    const player = @backingInt(item) - @backingInt(sim.MenuItem.player1);
                    break :blk if (game.enabled[player]) "ON" else "OFF";
                },
                .lives => if (game.lives) |limit|
                    std.fmt.bufPrint(&buffer, "{d}", .{limit}) catch unreachable
                else
                    infinity_symbol,
                .reload_speed => game.reload_speed.label(),
                .unlimited_clips => if (game.unlimited_clips) "ON" else "OFF",
                .music => if (game.music) "ON" else "OFF",
                else => null,
            };

            if (value) |text_value| {
                const value_width = textWidth(a, text_value);
                self.text(a, label, left, y, Color.menu_label);
                self.text(a, text_value, right - value_width, y, Color.menu_value);
            } else {
                self.centered(a, label, y, Color.menu_action);
            }

            y += row_stride;
        }
    }

    fn paused(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        const labels = [_][]const u8{ "RESUME", "MAIN MENU", "QUIT" };
        const option_width = 240;
        const panel_padding_x = 25;
        const panel_padding_y = 18;
        const title_gap = 16;
        const row_gap = 10;
        const row_stride = fontHeight(a) + row_gap;
        const first_row = fontHeight(a) + title_gap;
        const rows_height = @as(i32, @intCast(labels.len - 1)) * row_stride;
        const content_height = first_row + rows_height + fontHeight(a);
        const top = self.menuPanel(
            a,
            option_width + panel_padding_x * 2,
            content_height + panel_padding_y * 2,
            content_height,
        );
        self.centered(a, "PAUSED", top, Color.white);

        for (labels, 0..) |label, i| {
            const y = top + first_row + @as(i32, @intCast(i)) * row_stride;
            if (game.menu_index % labels.len == i) self.menuOutline(a, y, option_width, Color.detail, null);
            self.centered(a, label, y, Color.white);
        }
    }

    fn results(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        const panel_width = 370;
        const panel_height = 200;
        const title_gap = 19;
        const row_gap = 15;
        const footer_gap = 22;
        const columns = .{ .player = 160, .number = 232, .kills = 256, .score = 318, .deaths = 352, .count = 426 };
        const first_row = fontHeight(a) + title_gap;
        const row_stride = fontHeight(a) + row_gap;
        const count: i32 = @intCast(std.mem.count(bool, &game.enabled, &.{true}));
        const rows_height = if (count > 0) first_row + (count - 1) * row_stride else 0;
        const footer = rows_height + fontHeight(a) + footer_gap;
        const top = self.menuPanel(a, panel_width, panel_height, footer + fontHeight(a));
        self.centered(a, "MATCH RESULTS", top, Color.white);
        var y = top + first_row;

        for (game.players, game.enabled, 0..) |p, enabled, i| {
            if (!enabled) continue;

            self.text(a, "PLAYER", columns.player, y, Color.white);
            self.number(a, i + 1, columns.number, y, Color.white);
            self.text(a, "KILLS", columns.kills, y, Color.result_label);
            self.number(a, p.kills, columns.score, y, Color.white);
            self.text(a, "DEATHS", columns.deaths, y, Color.result_label);
            self.number(a, p.deaths, columns.count, y, Color.white);
            y += row_stride;
        }

        self.centered(a, "PRESS ENTER", top + footer, Color.white);
    }

    pub fn selection(self: *Frame, game: *const sim.Game, rng: *sim.Rng) void {
        const a = game.assets;
        const layout = LoadoutLayout;
        const count: i32 = @intCast(std.mem.count(bool, &game.enabled, &.{true}));
        if (count == 0) return;
        const height = count * layout.panel_stride - layout.panel_gap;
        var y = @divTrunc(H - height, 2);

        for (game.players, game.enabled, 0..) |p, enabled, i| {
            if (!enabled) continue;

            self.shade(a, layout.margin_x, y, layout.panel_width, layout.panel_height);
            // Ready rows contain only the weapon images and their label.
            // Editing rows also include the name, animation and ammunition.
            const content_top: i32 = if (p.ready) layout.preview_top else layout.name_top;
            const content_bottom: i32 = if (p.ready)
                @max(layout.preview_top + layout.preview_height, layout.ready_top + fontHeight(a))
            else
                @max(layout.ammo_top + sprites.effect_22.height, layout.stock_top + a.entries[art.Entry.tiny_font][1]);
            const offset = @divTrunc(layout.panel_height - (content_bottom - content_top), 2) - content_top;
            self.drawLoadout(game, rng, i, y + offset);
            y += layout.panel_stride;
        }
    }

    pub fn drawLoadout(self: *Frame, game: *const sim.Game, rng: *sim.Rng, player: usize, y: i32) void {
        const a = game.assets;
        const layout = LoadoutLayout;
        const p = game.players[player];
        const time: usize = game.selection_tick;

        for (p.weapons, 0..) |slot, j| {
            const x: i32 = layout.preview_left + @as(i32, @intCast(j)) * layout.preview_stride;
            self.weaponPreview(a, slot.id, x, y + layout.preview_top, layout.preview_height);
            if (!p.ready and p.slot == j) self.outline(
                x,
                y + layout.preview_top - layout.outline_top_padding,
                layout.outline_width,
                layout.outline_height,
                @intCast(layout.outline_color_first + rng.below(layout.outline_color_count)),
            );
        }

        if (p.ready) {
            self.text(a, "READY!", layout.ready_left, y + layout.ready_top, Color.ready);
        } else {
            const weapon = &a.weapons[p.weapons[p.slot].id];
            self.textWithFont(
                a,
                weapon.label(),
                layout.name_left,
                y + layout.name_top,
                Color.detail,
                art.Entry.small_font,
            );
            const ammo = sprites.effect_22;
            const icon_pixels = ammo.width * ammo.height;
            const icon = (time * ammo.frames / sim.selection_cycle_ticks) * icon_pixels;
            self.bitmap(
                a.entries[ammo.entry][icon..][0..icon_pixels],
                layout.name_left,
                y + layout.ammo_top,
                ammo.width,
                ammo.height,
                true,
            );
            const animations = a.entries[art.Entry.weapon_animation];
            const frames_per_weapon = animations.len / (a.weapons.len * layout.animation_pixels);
            const animation = (@as(usize, weapon.id) * frames_per_weapon +
                time * frames_per_weapon / sim.selection_cycle_ticks) * layout.animation_pixels;
            self.bitmap(
                animations[animation..][0..layout.animation_pixels],
                layout.animation_left,
                y + layout.animation_top,
                layout.animation_width,
                layout.animation_height,
                true,
            );
            var buffer: [32]u8 = undefined;
            const stock = ammoText(&buffer, weapon.ammo, if (game.unlimited_clips) null else weapon.clips);
            self.textWithFont(a, stock, layout.stock_left, y + layout.stock_top, Color.detail, art.Entry.tiny_font);
        }
    }

    fn help(self: *Frame, game: *const sim.Game) void {
        const a = game.assets;
        const panel_width = 570;
        const panel_padding_y = 38;
        const panel_padding_x = 25;
        const column_width = 180;
        const title_gap = 22;
        const heading_gap = 20;
        const row_gap = 12;
        const headings_top = fontHeight(a) + title_gap;
        const first_row = headings_top + fontHeight(a) + heading_gap;
        const row_stride = fontHeight(a) + row_gap;
        const rows_height = @as(i32, @intCast(controls.actions.len - 1)) * row_stride;
        const content_height = first_row + rows_height + fontHeight(a);
        const top = self.menuPanel(a, panel_width, content_height + panel_padding_y * 2, content_height);
        const left = @divTrunc(W - panel_width, 2) + panel_padding_x;
        const right = @divTrunc(W + panel_width, 2) - panel_padding_x;
        const keys_left = right - @as(i32, @intCast(controls.bindings.len)) * column_width;
        self.centered(a, "PLAYER CONTROLS", top, Color.white);

        for (controls.bindings, 0..) |_, player| {
            var buffer: [16]u8 = undefined;
            const label = std.fmt.bufPrint(&buffer, "PLAYER {d}", .{player + 1}) catch unreachable;
            const center = keys_left + @as(i32, @intCast(player)) * column_width + column_width / 2;
            self.centeredAt(a, label, center, top + headings_top, Color.white);
        }

        for (controls.actions, 0..) |action, row| {
            const y = top + first_row + @as(i32, @intCast(row)) * row_stride;
            var buffer: [16]u8 = undefined;
            const label = std.fmt.bufPrint(&buffer, "{s}:", .{action.label()}) catch unreachable;
            self.text(a, label, left, y, Color.controls);

            for (controls.bindings, 0..) |layout, player| {
                const center = keys_left + @as(i32, @intCast(player)) * column_width + column_width / 2;
                self.centeredAt(a, layout[row].label(), center, y, Color.controls);
            }
        }
    }
};
