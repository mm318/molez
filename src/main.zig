// SDL callback integration adapted from Carl Åstholm's Breakout example.
// © 2024 Carl Åstholm. SPDX-License-Identifier: MIT

const std = @import("std");
const c = @import("c");
const art = @import("assets.zig");
const sim = @import("game.zig");
const draw = @import("draw.zig");
const mixer = @import("audio.zig");
const presentation = @import("presentation.zig");

// Emscripten owns heap growth and must refresh its JavaScript memory views.
// A raw Wasm page allocator bypasses that bookkeeping and breaks SDL calls.
const allocator = std.heap.c_allocator;

const App = struct {
    window: ?*c.SDL_Window = null,
    renderer: ?*c.SDL_Renderer = null,
    texture: ?*c.SDL_Texture = null,
    assets: ?*art.Assets = null,
    game: ?*sim.Game = null,
    frame: ?*draw.Frame = null,
    audio: mixer.Audio = .{},
    gamepad: ?*c.SDL_Gamepad = null,
    keys: [512]bool = @splat(false),
    last_ns: u64 = 0,
    accumulator: f64 = 0,
    frames: u32 = 0,
    palette: presentation.Palette = .{},
    shown_phase: sim.Phase = .title,
    fading_out: bool = false,
    smoke_frames: u32 = 0,
    autoplay: bool = false,
};

fn sdlAppInit(appstate: *?*anyopaque, _: [][*:0]u8) !c.SDL_AppResult {
    try errify(c.SDL_SetAppMetadata("Molez", "0.1.0", "org.molez.zig"));
    try errify(c.SDL_Init(c.SDL_INIT_VIDEO | c.SDL_INIT_GAMEPAD));
    const app = try allocator.create(App);
    app.* = .{};
    appstate.* = app;

    app.window = try errify(c.SDL_CreateWindow("Molez", 1280, 800, c.SDL_WINDOW_RESIZABLE));
    app.renderer = try errify(c.SDL_CreateRenderer(app.window, null));
    try errify(c.SDL_SetRenderLogicalPresentation(
        app.renderer,
        art.width,
        art.height,
        c.SDL_LOGICAL_PRESENTATION_LETTERBOX,
    ));
    _ = c.SDL_SetRenderVSync(app.renderer, 1);
    app.texture = try errify(c.SDL_CreateTexture(
        app.renderer,
        c.SDL_PIXELFORMAT_ARGB8888,
        c.SDL_TEXTUREACCESS_STREAMING,
        art.width,
        art.height,
    ));
    try errify(c.SDL_SetTextureScaleMode(app.texture, c.SDL_SCALEMODE_NEAREST));

    const assets = try allocator.create(art.Assets);
    assets.* = art.Assets.init(allocator) catch |err| {
        allocator.destroy(assets);

        return err;
    };

    app.assets = assets;

    app.game = try allocator.create(sim.Game);
    app.game.?.* = sim.Game.init(assets);
    app.game.?.rng.state = @as(u32, @truncate(c.SDL_GetPerformanceCounter())) | 1;
    app.game.?.generate();

    app.frame = try allocator.create(draw.Frame);

    if (c.SDL_InitSubSystem(c.SDL_INIT_AUDIO)) {
        app.audio = mixer.Audio.init() catch |err| blk: {
            std.log.warn("audio unavailable: {s}: {s}", .{ @errorName(err), c.SDL_GetError() });
            break :blk .{};
        };
    }

    var count: c_int = 0;
    const pads = c.SDL_GetGamepads(&count);

    if (pads != null) {
        defer c.SDL_free(pads);
        if (count > 0) app.gamepad = c.SDL_OpenGamepad(pads[0]);
    }

    if (c.SDL_getenv("MOLEZ_SMOKE_FRAMES")) |value|
        app.smoke_frames = std.fmt.parseInt(u32, std.mem.span(value), 10) catch 0;
    app.autoplay = c.SDL_getenv("MOLEZ_AUTOPLAY") != null;

    if (app.autoplay) {
        app.game.?.generate();
        app.game.?.startMatch();
    }

    app.shown_phase = app.game.?.phase;
    app.frame.?.render(app.game.?);
    app.palette.fadeTo(assets.entries[if (app.shown_phase == .title) 21 else 0]);
    app.last_ns = c.SDL_GetTicksNS();
    std.log.info("Molez ready: SDL {d}, video {s}, renderer {s}", .{
        c.SDL_GetVersion(),
        c.SDL_GetCurrentVideoDriver(),
        c.SDL_GetRendererName(app.renderer),
    });

    return c.SDL_APP_CONTINUE;
}

fn inputFor(app: *App) [4]sim.Input {
    const k = &app.keys;
    var inputs: [4]sim.Input = .{
        .{
            .left = k[c.SDL_SCANCODE_D],
            .right = k[c.SDL_SCANCODE_G],
            .up = k[c.SDL_SCANCODE_R],
            .down = k[c.SDL_SCANCODE_F],
            .jump = k[c.SDL_SCANCODE_LSHIFT],
            .fire = k[c.SDL_SCANCODE_LCTRL],
            .modifier = k[c.SDL_SCANCODE_CAPSLOCK],
        },
        .{
            .left = k[c.SDL_SCANCODE_LEFT],
            .right = k[c.SDL_SCANCODE_RIGHT],
            .up = k[c.SDL_SCANCODE_UP],
            .down = k[c.SDL_SCANCODE_DOWN],
            .jump = k[c.SDL_SCANCODE_RSHIFT],
            .fire = k[c.SDL_SCANCODE_RCTRL],
            .modifier = k[c.SDL_SCANCODE_RETURN],
        },
        .{
            .left = k[c.SDL_SCANCODE_KP_4],
            .right = k[c.SDL_SCANCODE_KP_5],
            .up = k[c.SDL_SCANCODE_KP_8],
            .down = k[c.SDL_SCANCODE_KP_2],
            .jump = k[c.SDL_SCANCODE_KP_PERIOD],
            .fire = k[c.SDL_SCANCODE_KP_ENTER],
            .modifier = k[c.SDL_SCANCODE_KP_0],
        },
        .{},
    };

    if (app.gamepad) |pad| inputs[3] = .{
        .left = c.SDL_GetGamepadButton(pad, c.SDL_GAMEPAD_BUTTON_DPAD_LEFT) or
            c.SDL_GetGamepadAxis(pad, c.SDL_GAMEPAD_AXIS_LEFTX) < -12000,
        .right = c.SDL_GetGamepadButton(pad, c.SDL_GAMEPAD_BUTTON_DPAD_RIGHT) or
            c.SDL_GetGamepadAxis(pad, c.SDL_GAMEPAD_AXIS_LEFTX) > 12000,
        .up = c.SDL_GetGamepadButton(pad, c.SDL_GAMEPAD_BUTTON_DPAD_UP) or
            c.SDL_GetGamepadAxis(pad, c.SDL_GAMEPAD_AXIS_LEFTY) < -12000,
        .down = c.SDL_GetGamepadButton(pad, c.SDL_GAMEPAD_BUTTON_DPAD_DOWN) or
            c.SDL_GetGamepadAxis(pad, c.SDL_GAMEPAD_AXIS_LEFTY) > 12000,
        .jump = c.SDL_GetGamepadButton(pad, c.SDL_GAMEPAD_BUTTON_SOUTH),
        .fire = c.SDL_GetGamepadButton(pad, c.SDL_GAMEPAD_BUTTON_WEST) or
            c.SDL_GetGamepadAxis(pad, c.SDL_GAMEPAD_AXIS_RIGHT_TRIGGER) > 8000,
        .modifier = c.SDL_GetGamepadButton(pad, c.SDL_GAMEPAD_BUTTON_LEFT_SHOULDER),
        .dig = c.SDL_GetGamepadButton(pad, c.SDL_GAMEPAD_BUTTON_EAST),
    };

    return inputs;
}

fn syncPhase(app: *App) void {
    const game = app.game.?;

    if (app.palette.remaining == 0 and app.shown_phase != game.phase) {
        const pausing = (app.shown_phase == .playing and game.phase == .paused) or
            (app.shown_phase == .paused and game.phase == .playing);

        if (pausing) {
            app.shown_phase = game.phase;
        } else {
            app.fading_out = true;
            app.palette.fadeTo(&@as([768]u8, @splat(0)));
        }
    }
}

fn sdlAppIterate(state: ?*anyopaque) !c.SDL_AppResult {
    const app: *App = @ptrCast(@alignCast(state.?));
    const game = app.game.?;
    const now = c.SDL_GetTicksNS();
    app.accumulator += @min(0.2, @as(f64, @floatFromInt(now - app.last_ns)) / 1e9);
    app.last_ns = now;
    syncPhase(app);
    const step = 1.0 / @as(f64, sim.tick_rate);

    while (app.accumulator >= step) : (app.accumulator -= step) {
        var inputs = inputFor(app);

        if (app.autoplay) {
            inputs[0] = .{
                .right = game.tick % 400 < 190,
                .left = game.tick % 400 >= 200,
                .fire = true,
                .jump = game.tick % 80 == 0,
                .up = game.tick % 240 < 60,
                .down = game.tick % 240 >= 180,
                .dig = game.tick % 130 < 15,
            };

            inputs[1] = .{
                .left = game.tick % 260 < 130,
                .right = game.tick % 260 >= 130,
                .fire = true,
                .jump = game.tick % 61 == 0,
            };
        }

        syncPhase(app);

        if (app.palette.remaining > 0) {
            app.palette.step();

            if (app.palette.remaining == 0 and app.fading_out) {
                app.fading_out = false;
                app.shown_phase = game.phase;
                app.palette.fadeTo(app.assets.?.entries[if (game.phase == .title) 21 else 0]);
            }
        } else game.update(inputs);
    }

    syncPhase(app);
    app.audio.update(game);

    if (!app.fading_out) {
        if (app.palette.remaining > 0 and game.phase == .playing) {
            // DOS fades in the bare level before the first match frame.

            for (
                &app.frame.?.indexed,
                game.world.material,
                game.world.foreground,
                game.world.background,
            ) |*pixel, material, fg, bg|
                pixel.* = if (material == 0) bg else fg;
        } else app.frame.?.render(game);
    }

    app.palette.apply(&app.frame.?.indexed, &app.frame.?.rgba, game.flash);
    var pixels: ?*anyopaque = null;
    var pitch: c_int = 0;
    try errify(c.SDL_LockTexture(app.texture, null, &pixels, &pitch));
    const target: [*]u8 = @ptrCast(pixels.?);
    const source = std.mem.sliceAsBytes(&app.frame.?.rgba);

    for (0..art.height) |y| @memcpy(
        target[y * @as(usize, @intCast(pitch)) ..][0 .. art.width * 4],
        source[y * art.width * 4 ..][0 .. art.width * 4],
    );
    c.SDL_UnlockTexture(app.texture);
    try errify(c.SDL_SetRenderDrawColor(app.renderer, 0, 0, 0, 255));
    try errify(c.SDL_RenderClear(app.renderer));
    try errify(c.SDL_RenderTexture(app.renderer, app.texture, null, null));
    try errify(c.SDL_RenderPresent(app.renderer));
    app.frames += 1;
    if (game.requested_quit or (app.smoke_frames > 0 and app.frames >= app.smoke_frames)) return c.SDL_APP_SUCCESS;

    c.SDL_Delay(1);

    return c.SDL_APP_CONTINUE;
}

fn sdlAppEvent(state: ?*anyopaque, event: *c.SDL_Event) !c.SDL_AppResult {
    const app: *App = @ptrCast(@alignCast(state.?));
    const game = app.game.?;

    switch (event.type) {
        c.SDL_EVENT_QUIT => return c.SDL_APP_SUCCESS,
        c.SDL_EVENT_WINDOW_FOCUS_LOST => {
            app.keys = @splat(false);

            if (game.phase == .playing and !app.autoplay) {
                game.back();
                game.menu_index = 0;
            }
        },
        c.SDL_EVENT_KEY_DOWN, c.SDL_EVENT_KEY_UP => {
            const scan = event.key.scancode;
            if (scan >= 0 and scan < app.keys.len) app.keys[@intCast(scan)] = event.key.down;
            if (!event.key.down or event.key.repeat or app.palette.remaining > 0) return c.SDL_APP_CONTINUE;

            if (scan == c.SDL_SCANCODE_F11) {
                try errify(c.SDL_SetWindowFullscreen(
                    app.window,
                    (c.SDL_GetWindowFlags(app.window) & c.SDL_WINDOW_FULLSCREEN) == 0,
                ));
            } else if (scan == c.SDL_SCANCODE_M) {
                app.audio.muted = !app.audio.muted;
            } else if (scan == c.SDL_SCANCODE_ESCAPE) {
                game.back();
                if (game.phase == .paused) game.menu_index = 0;
            } else if (game.phase == .title) game.activate() else if (game.phase == .menu or game.phase == .paused) {
                if (scan == c.SDL_SCANCODE_UP) game.navigate(-1);
                if (scan == c.SDL_SCANCODE_DOWN) game.navigate(1);
                if (scan == c.SDL_SCANCODE_RETURN or scan == c.SDL_SCANCODE_SPACE) game.activate();
                if ((scan == c.SDL_SCANCODE_LEFT or scan == c.SDL_SCANCODE_RIGHT) and
                    game.phase == .menu and game.menu_index > 1) game.activate();
            } else if (scan == c.SDL_SCANCODE_RETURN and game.phase != .playing) game.activate();
        },
        c.SDL_EVENT_GAMEPAD_ADDED => {
            if (app.gamepad == null) app.gamepad = c.SDL_OpenGamepad(event.gdevice.which);
        },
        c.SDL_EVENT_GAMEPAD_REMOVED => {
            if (app.gamepad) |pad| if (c.SDL_GetGamepadID(pad) == event.gdevice.which) {
                c.SDL_CloseGamepad(pad);
                app.gamepad = null;
            };
        },
        c.SDL_EVENT_GAMEPAD_BUTTON_DOWN => {
            if (game.phase == .title or (game.phase != .playing and game.phase != .selection)) {
                if (event.gbutton.button == c.SDL_GAMEPAD_BUTTON_DPAD_UP) game.navigate(-1);
                if (event.gbutton.button == c.SDL_GAMEPAD_BUTTON_DPAD_DOWN) game.navigate(1);
                if (event.gbutton.button == c.SDL_GAMEPAD_BUTTON_SOUTH) game.activate();
            } else if (event.gbutton.button == c.SDL_GAMEPAD_BUTTON_START) {
                game.back();
                game.menu_index = 0;
            }
        },
        else => {},
    }

    return c.SDL_APP_CONTINUE;
}

fn sdlAppQuit(state: ?*anyopaque, result: anyerror!c.SDL_AppResult) void {
    if (result) |_| {} else |err| std.log.err("{s}: {s}", .{ @errorName(err), c.SDL_GetError() });

    if (state) |ptr| {
        const app: *App = @ptrCast(@alignCast(ptr));
        app.audio.deinit();
        if (app.gamepad) |pad| c.SDL_CloseGamepad(pad);
        if (app.texture) |texture| c.SDL_DestroyTexture(texture);
        if (app.renderer) |renderer| c.SDL_DestroyRenderer(renderer);
        if (app.window) |window| c.SDL_DestroyWindow(window);
        if (app.frame) |frame| allocator.destroy(frame);
        if (app.game) |game| allocator.destroy(game);

        if (app.assets) |assets| {
            assets.deinit();
            allocator.destroy(assets);
        }

        allocator.destroy(app);
    }

    c.SDL_Quit();
}

/// Converts the return value of an SDL function to an error union.
inline fn errify(value: anytype) error{SdlError}!switch (@typeInfo(@TypeOf(value))) {
    .bool => void,
    .pointer, .optional => @TypeOf(value.?),
    .int => |info| switch (info.signedness) {
        .signed => @TypeOf(@max(0, value)),
        .unsigned => @TypeOf(value),
    },
    else => @compileError("unerrifiable type: " ++ @typeName(@TypeOf(value))),
} {
    return switch (@typeInfo(@TypeOf(value))) {
        .bool => if (!value) error.SdlError,
        .pointer, .optional => value orelse error.SdlError,
        .int => |info| switch (info.signedness) {
            .signed => if (value >= 0) @max(0, value) else error.SdlError,
            .unsigned => if (value != 0) value else error.SdlError,
        },
        else => comptime unreachable,
    };
}

//#region SDL main callbacks boilerplate

pub fn main() !u8 {
    var empty_argv: [0:null]?[*:0]u8 = .{};
    const status: u8 = @truncate(@as(
        c_uint,
        @bitCast(c.SDL_RunApp(empty_argv.len, @ptrCast(&empty_argv), sdlMainC, null)),
    ));

    return app_err.load() orelse status;
}

fn sdlMainC(argc: c_int, argv: ?[*:null]?[*:0]u8) callconv(.c) c_int {
    return c.SDL_EnterAppMainCallbacks(argc, @ptrCast(argv), sdlAppInitC, sdlAppIterateC, sdlAppEventC, sdlAppQuitC);
}

fn sdlAppInitC(appstate: ?*?*anyopaque, argc: c_int, argv: ?[*:null]?[*:0]u8) callconv(.c) c.SDL_AppResult {
    return sdlAppInit(appstate.?, @ptrCast(argv.?[0..@intCast(argc)])) catch |err| app_err.store(err);
}

fn sdlAppIterateC(appstate: ?*anyopaque) callconv(.c) c.SDL_AppResult {
    return sdlAppIterate(appstate) catch |err| app_err.store(err);
}

fn sdlAppEventC(appstate: ?*anyopaque, event: ?*c.SDL_Event) callconv(.c) c.SDL_AppResult {
    return sdlAppEvent(appstate, event.?) catch |err| app_err.store(err);
}

fn sdlAppQuitC(appstate: ?*anyopaque, result: c.SDL_AppResult) callconv(.c) void {
    sdlAppQuit(appstate, app_err.load() orelse result);
}

var app_err: ErrorStore = .{};

const ErrorStore = struct {
    const status_not_stored = 0;
    const status_storing = 1;
    const status_stored = 2;

    status: c.SDL_AtomicInt = .{ .value = status_not_stored },
    err: anyerror = undefined,
    trace_index: usize = undefined,
    trace_addrs: [32]usize = undefined,

    fn store(es: *ErrorStore, err: anyerror) c.SDL_AppResult {
        if (c.SDL_CompareAndSwapAtomicInt(&es.status, status_not_stored, status_storing)) {
            es.err = err;

            if (@errorReturnTrace()) |src_trace| {
                es.trace_index = src_trace.index;
                const len = @min(es.trace_addrs.len, src_trace.instruction_addresses.len);
                @memcpy(es.trace_addrs[0..len], src_trace.instruction_addresses[0..len]);
            }

            _ = c.SDL_SetAtomicInt(&es.status, status_stored);
        }

        return c.SDL_APP_FAILURE;
    }

    fn load(es: *ErrorStore) ?anyerror {
        if (c.SDL_GetAtomicInt(&es.status) != status_stored) return null;

        if (@errorReturnTrace()) |dst_trace| {
            dst_trace.index = es.trace_index;
            const len = @min(dst_trace.instruction_addresses.len, es.trace_addrs.len);
            @memcpy(dst_trace.instruction_addresses[0..len], es.trace_addrs[0..len]);
        }

        return es.err;
    }
};

//#endregion SDL main callbacks boilerplate
