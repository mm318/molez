//! Indexed sprite formats and animation parameters.
pub const Sprite = struct {
    kind: u16,
    entry: u8 = 0,
    width: u16 = 0,
    height: u16 = 0,
    blend: u8 = 0,
    period: u16 = 0,
    frames: u16 = 0,
    life: u16 = 0,
    death: u16 = 0,
    gravity: i32 = 0,
    damage: u32 = 0,
    radius: u8 = 0,
    terrain: u8 = 0,
    contact: u8 = 0,
    emit: u8 = 0,
    bounce: u8 = 0,
    emit_period: u32 = 0,
    emit_jitter: u32 = 0,
    burst_count: u8 = 0,
    burst_kind: u8 = 0,
    drag: u8 = 0,
    light: u8 = 0,
    light_color: u8 = 0,
    point: u16 = 0,
    special: u16 = 0,
};
pub const weapons = [17]Sprite{
    .{ .kind = 1, .width = 1, .height = 1, .gravity = 8, .damage = 25, .radius = 8, .terrain = 1, .contact = 1, .point = 16 },
    .{ .kind = 1, .width = 1, .height = 1, .gravity = 8, .damage = 25, .radius = 8, .terrain = 1, .contact = 1, .point = 16 },
    .{ .kind = 2, .entry = 34, .width = 10, .height = 8, .period = 1, .frames = 36, .life = 4200, .death = 2, .gravity = 40, .radius = 8, .terrain = 2, .contact = 2, .burst_count = 8, .burst_kind = 1, .drag = 20, .special = 1 },
    .{ .kind = 26, .entry = 38, .width = 10, .height = 8, .period = 1, .frames = 30, .life = 300, .death = 2, .gravity = 60, .radius = 34, .bounce = 12, .burst_count = 32, .burst_kind = 27, .drag = 20 },
    .{ .kind = 12, .entry = 7, .width = 14, .height = 12, .radius = 22, .terrain = 1, .contact = 2, .emit = 13, .emit_period = 4, .emit_jitter = 20, .burst_count = 21, .burst_kind = 1 },
    .{ .kind = 7, .entry = 19, .width = 10, .height = 8, .period = 1, .frames = 24, .life = 280, .death = 2, .gravity = 20, .radius = 15, .contact = 2, .bounce = 12, .burst_count = 20, .burst_kind = 1, .drag = 15 },
    .{ .kind = 17, .entry = 27, .width = 12, .height = 8, .life = 210, .death = 2, .gravity = 4, .damage = 120, .radius = 16, .terrain = 1, .contact = 1, .emit = 1, .emit_period = 3, .burst_count = 10, .burst_kind = 1 },
    .{ .kind = 18, .entry = 29, .width = 5, .height = 4, .period = 2, .life = 4200, .death = 2, .gravity = 40, .radius = 5, .terrain = 6, .contact = 2, .burst_count = 22, .burst_kind = 1, .drag = 20 },
    .{ .kind = 19, .entry = 30, .width = 8, .height = 6, .blend = 2, .life = 160, .death = 2, .gravity = 50, .radius = 26, .terrain = 6, .contact = 2, .emit = 29, .emit_period = 8, .emit_jitter = 20, .burst_count = 26, .burst_kind = 1, .drag = 10 },
    .{ .kind = 21, .damage = 420, .radius = 6, .terrain = 1, .contact = 1, .burst_count = 5, .burst_kind = 1, .point = 24 },
    .{ .kind = 23, .entry = 34, .width = 10, .height = 8, .radius = 14, .terrain = 1, .contact = 2, .emit = 13, .emit_period = 5, .emit_jitter = 20, .burst_count = 12, .burst_kind = 1 },
    .{ .kind = 25, .entry = 19, .width = 10, .height = 8, .period = 1, .frames = 24, .life = 280, .death = 2, .gravity = 20, .radius = 4, .emit = 24, .bounce = 12, .emit_period = 3, .emit_jitter = 50, .drag = 15 },
    .{ .kind = 1, .width = 1, .height = 1, .gravity = 8, .damage = 25, .radius = 8, .terrain = 1, .contact = 1, .point = 16 },
    .{ .kind = 29, .entry = 40, .width = 14, .height = 14, .blend = 1, .period = 3, .frames = 9, .life = 27, .death = 1, .damage = 58, .terrain = 5, .contact = 1, .light = 14, .light_color = 1 },
    .{ .kind = 30, .entry = 42, .width = 16, .height = 12, .blend = 1, .period = 1, .frames = 36, .radius = 26, .terrain = 1, .emit = 31, .emit_period = 2, .emit_jitter = 70, .burst_count = 50, .burst_kind = 31, .light = 20, .light_color = 3 },
    .{ .kind = 33, .entry = 43, .width = 13, .height = 11, .period = 2, .frames = 36, .life = 350, .death = 2, .gravity = 40, .damage = 110, .radius = 6, .contact = 1, .bounce = 12, .drag = 8 },
    .{ .kind = 34, .entry = 44, .width = 12, .height = 10, .period = 1, .frames = 36, .life = 280, .death = 2, .gravity = 18, .radius = 15, .terrain = 1, .burst_count = 16, .burst_kind = 20, .drag = 15 },
};
pub const effect_13: Sprite = .{ .kind = 13, .entry = 8, .width = 20, .height = 20, .blend = 1, .period = 3, .frames = 9, .life = 27, .death = 1, .gravity = -8 };
pub const effect_15: Sprite = .{ .kind = 15, .period = 1, .life = 60, .death = 1, .gravity = 3, .terrain = 5, .drag = 20, .point = 14 };
pub const effect_20: Sprite = .{ .kind = 20, .period = 1, .life = 30, .death = 1, .gravity = 1, .terrain = 6, .emit = 29, .bounce = 4, .emit_period = 6, .emit_jitter = 20, .point = 53 };
pub const effect_24: Sprite = .{ .kind = 24, .entry = 37, .width = 14, .height = 14, .blend = 1, .period = 3, .frames = 9, .life = 27, .death = 1, .gravity = -20, .damage = 30, .contact = 1 };
pub const effect_27: Sprite = .{ .kind = 27, .life = 170, .death = 2, .gravity = 10, .radius = 10, .emit = 24, .bounce = 12, .emit_period = 25, .emit_jitter = 30, .burst_count = 4, .burst_kind = 1, .drag = 10, .point = 18 };
pub const effect_31: Sprite = .{ .kind = 31, .period = 1, .life = 32, .death = 1, .damage = 16, .terrain = 5, .contact = 1, .point = 120 };
pub fn effect(kind: u8) ?Sprite {
    return switch (kind) {
        1 => weapons[0],
        13 => effect_13,
        15 => effect_15,
        20 => effect_20,
        24 => effect_24,
        27 => effect_27,
        31 => effect_31,
        29 => weapons[13],
        else => null,
    };
}
