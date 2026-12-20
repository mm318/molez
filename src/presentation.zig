//! The original VGA DAC uses six-bit channels and two levels per fade frame.

pub const Palette = struct {
    colors: [768]u8 = @splat(0),
    target: [768]u8 = @splat(0),
    remaining: u8 = 0,
    stride: u8 = 2,

    pub fn fadeTo(self: *Palette, target: []const u8) void {
        @memcpy(&self.target, target[0..768]);
        self.remaining = 32;
        self.stride = 2;
    }

    pub fn crossfade(self: *Palette, target: []const u8) void {
        self.fadeTo(target);
        self.remaining = 64;
        self.stride = 1;
    }

    pub fn step(self: *Palette) void {
        if (self.remaining == 0) return;

        for (&self.colors, self.target) |*color, target| {
            if (color.* < target) color.* = @min(target, color.* +| self.stride);
            if (color.* > target) color.* = @max(target, color.* -| self.stride);
        }

        self.remaining -= 1;
    }

    pub fn apply(self: *const Palette, indexed: []const u8, pixels: []u32, flash: u32) void {
        for (pixels, indexed) |*out, index| out.* = rgba(self.colors[@as(usize, index) * 3 ..][0..3], flash);
    }
};

pub fn rgba(rgb: []const u8, flash: u32) u32 {
    var result: u32 = 0xff000000;

    for (rgb[0..3], [_]u5{ 16, 8, 0 }) |component, shift| {
        const value: u32 = @min(63, @as(u32, component) +| flash);
        result |= ((value << 2) | (value >> 4)) << shift;
    }

    return result;
}
