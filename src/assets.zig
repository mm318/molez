const std = @import("std");
pub const data = @import("data");

pub const width = 640;
pub const height = 400;
pub const pixels = width * height;
pub const palette_size = @as(usize, std.math.maxInt(u8)) + 1;

/// Entry numbers in the original MAIN.DAT archive.
pub const Entry = struct {
    pub const palette = 0;
    pub const players = 1;
    pub const crosshair = 10;
    pub const weapon_animation = 11;
    pub const lighting = 14;
    pub const tiny_font = 16;
    pub const small_font = 17;
    pub const menu_font = 18;
    pub const title_palette = 21;
    pub const title = 22;
    pub const cloud_blend = 24;
    pub const sprite_blend = 25;
    pub const weapon_previews = 28;
    pub const ammo_pickup = 31;
    pub const muzzle_flash = 33;
    pub const cloud = 35;
};

/// Weapon numbers stored in WEAPONS.CFG and legacy entity records.
pub const WeaponId = enum(u8) {
    chaingun,
    shotgun,
    blood_seeker,
    mini_nuke,
    rocket_launcher,
    grenade_launcher,
    larpa,
    jump_mines,
    fire_blaster,
    sniper_rifle,
    mini_rockets,
    gas_grenade,
    super_shotgun,
    flame_thrower,
    plasma_gun,
    spikeball_shooter,
    mulatov_cocktail,
};

pub fn u16le(bytes: []const u8, offset: usize) u16 {
    return std.mem.readInt(u16, bytes[offset..][0..2], .little);
}

pub fn u32le(bytes: []const u8, offset: usize) u32 {
    return std.mem.readInt(u32, bytes[offset..][0..4], .little);
}

pub fn decodeRle(allocator: std.mem.Allocator, source: []const u8) ![]u8 {
    if (source.len < 5) return error.TruncatedArchive;

    const size = u32le(source, 1);
    if (size == 0 or size > 16 * 1024 * 1024) return error.InvalidArchive;

    const out = try allocator.alloc(u8, size);
    errdefer allocator.free(out);
    var i: usize = 5;
    var j: usize = 0;

    while (i < source.len) {
        const value = source[i];
        i += 1;

        if (value == source[0]) {
            if (i + 2 > source.len) return error.TruncatedArchive;

            const count = source[i];
            if (j + count > out.len) return error.InvalidArchive;

            @memset(out[j..][0..count], source[i + 1]);
            j += count;
            i += 2;
        } else {
            if (j == out.len) return error.InvalidArchive;

            out[j] = value;
            j += 1;
        }
    }

    if (j != out.len) return error.TruncatedArchive;

    return out;
}

pub const Weapon = struct {
    id: u16,
    name: [24]u8,
    short_name: [10]u8,
    ammo: u16,
    clips: u16,
    reload: u16,
    delay: u16,

    pub fn label(self: *const Weapon) []const u8 {
        return std.mem.sliceTo(&self.name, 0);
    }
};

pub const Scene = struct {
    bytes: []const u8,
    soils: usize,
    objects: usize,
    blocks: usize,

    pub fn init(bytes: []const u8) !Scene {
        if (bytes.len < 35) return error.TruncatedScene;

        const self: Scene = .{
            .bytes = bytes,
            .soils = bytes[32],
            .objects = bytes[33],
            .blocks = bytes[34],
        };

        if (self.soils == 0 or
            bytes.len != 35 + (1 + self.soils) * 16384 + (self.objects + self.blocks) * 3500) return error.InvalidScene;

        return self;
    }

    pub fn name(self: Scene) []const u8 {
        return std.mem.sliceTo(self.bytes[0..32], 0);
    }

    pub fn typeName(self: Scene) []const u8 {
        const full_name = self.name();
        return if (std.mem.eql(u8, full_name, "World War 2 Playfield")) "World War 2" else full_name;
    }

    pub fn background(self: Scene) []const u8 {
        return self.bytes[35..][0..16384];
    }

    pub fn soil(self: Scene, n: usize) []const u8 {
        return self.bytes[35 + (1 + n % self.soils) * 16384 ..][0..16384];
    }

    pub fn object(self: Scene, n: usize, solid: bool) []const u8 {
        const index = if (solid) self.objects + n else n;

        return self.bytes[35 + (1 + self.soils) * 16384 + index * 3500 ..][0..3500];
    }
};

pub const Assets = struct {
    allocator: std.mem.Allocator,
    archive: []u8,
    entries: [45][]const u8,
    palette: [palette_size]u32,
    title_palette: [palette_size]u32,
    weapons: [17]Weapon,
    scenes: [data.scenes.len]Scene,

    pub fn init(allocator: std.mem.Allocator) !Assets {
        const archive = try decodeRle(allocator, data.main_dat);
        errdefer allocator.free(archive);
        if (data.main_idx.len != 182 or u16le(data.main_idx, 0) != 45) return error.InvalidIndex;

        var self: Assets = undefined;
        self.allocator = allocator;
        self.archive = archive;

        for (&self.entries, 0..) |*entry, i| {
            const first = u32le(data.main_idx, 2 + i * 4);
            const end = if (i == 44) archive.len else u32le(data.main_idx, 6 + i * 4);
            if (first > end or end > archive.len) return error.InvalidIndex;

            entry.* = archive[first..end];
        }

        self.palette = try readPalette(self.entries[Entry.palette]);
        self.title_palette = try readPalette(self.entries[Entry.title_palette]);
        if (data.weapons.len != 17 * 78) return error.InvalidWeapons;

        for (&self.weapons, 0..) |*weapon, i| {
            const rec = data.weapons[i * 78 ..][0..78];
            weapon.* = .{
                .id = u16le(rec, 0),
                .name = rec[2..26].*,
                .short_name = rec[26..36].*,
                .ammo = u16le(rec, 36),
                .clips = u16le(rec, 40),
                .reload = u16le(rec, 42),
                .delay = u16le(rec, 44),
            };

            if (weapon.id != i or weapon.ammo == 0) return error.InvalidWeapons;

            for (&weapon.name) |*ch| if (ch.* == 255) {
                ch.* = ' ';
            };
        }

        for (&self.scenes, data.scenes) |*scene, bytes| scene.* = try Scene.init(bytes);

        return self;
    }

    pub fn deinit(self: *Assets) void {
        self.allocator.free(self.archive);
    }
};

fn readPalette(bytes: []const u8) ![palette_size]u32 {
    if (bytes.len != palette_size * 3) return error.InvalidPalette;

    var result: [palette_size]u32 = undefined;

    for (&result, 0..) |*pixel, i| {
        var rgb: [3]u32 = undefined;

        for (&rgb, 0..) |*v, j| {
            const n: u32 = bytes[i * 3 + j];
            if (n > 63) return error.InvalidPalette;

            v.* = (n << 2) | (n >> 4);
        }

        pixel.* = 0xff000000 | (rgb[0] << 16) | (rgb[1] << 8) | rgb[2];
    }

    return result;
}
