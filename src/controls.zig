//! Shared keyboard bindings for gameplay and the player controls page.

const std = @import("std");
const sim = @import("game.zig");

pub const Action = enum {
    left,
    right,
    up,
    down,
    jump,
    fire,
    dig,
    change_gun,
    grapple,

    pub fn label(self: Action) []const u8 {
        return switch (self) {
            .left => "LEFT",
            .right => "RIGHT",
            .up => "AIM UP",
            .down => "AIM DOWN",
            .jump => "JUMP",
            .fire => "FIRE",
            .dig => "DIG",
            .change_gun => "CHANGE GUN",
            .grapple => "GRAPPLE",
        };
    }
};

// Names match SDL's scancode suffixes, so the platform layer can map them
// without duplicating the bindings or their labels.
pub const Key = enum {
    A,
    D,
    F,
    G,
    H,
    J,
    K,
    M,
    Q,
    S,
    T,
    W,
    COMMA,
    PERIOD,
    LEFT,
    RIGHT,
    UP,
    DOWN,

    pub fn label(self: Key) []const u8 {
        return switch (self) {
            .COMMA => ",",
            .PERIOD => ".",
            .LEFT => "LEFT ARROW",
            .RIGHT => "RIGHT ARROW",
            .UP => "UP ARROW",
            .DOWN => "DOWN ARROW",
            else => @tagName(self),
        };
    }
};

pub const actions = std.enums.values(Action);
pub const bindings = [2][actions.len]Key{
    .{ .F, .H, .T, .G, .S, .A, .D, .Q, .W },
    .{ .LEFT, .RIGHT, .UP, .DOWN, .COMMA, .M, .PERIOD, .J, .K },
};
pub const Keyboard = std.EnumSet(Key);

pub fn keyboard(held: Keyboard) [4]sim.Input {
    var inputs: [4]sim.Input = @splat(.{});

    inline for (bindings, 0..) |layout, player| {
        inline for (actions, layout) |action, key| {
            @field(inputs[player], @tagName(action)) = held.contains(key);
        }
    }

    return inputs;
}
