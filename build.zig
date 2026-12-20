// © 2024 Carl Åstholm
// SPDX-License-Identifier: MIT

const std = @import("std");
const builtin = @import("builtin");

const emsdk_version = "7.0.5";

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const emsdk = b.dependency("emsdk", .{});
    const system_include_path: ?std.Build.LazyPath = if (target.result.os.tag == .emscripten)
        b.option(std.Build.LazyPath, "system_include_path", "System header search path for cross-compiling") orelse
            emsdk.path("upstream/emscripten/cache/sysroot/include")
    else
        null;

    const core_mod = b.createModule(.{
        .root_source_file = b.path("src/lib.zig"),
        .target = target,
        .optimize = optimize,
    });
    addAssets(b, core_mod);
    addTracker(b, core_mod, target, optimize, system_include_path);

    const tests_mod = b.createModule(.{
        .root_source_file = b.path("tests/tests.zig"),
        .target = target,
        .optimize = optimize,
    });
    tests_mod.addImport("molez", core_mod);
    const tests = b.addTest(.{ .root_module = tests_mod });
    b.step("test", "Test asset formats and game simulation").dependOn(&b.addRunArtifact(tests).step);

    const install_sdk = sdkCommand(b, emsdk);
    install_sdk.addArgs(&.{ "install", emsdk_version });

    const activate_sdk = sdkCommand(b, emsdk);
    activate_sdk.addArgs(&.{ "activate", emsdk_version });
    activate_sdk.step.dependOn(&install_sdk.step);
    b.step("install-emsdk", "Install Emscripten " ++ emsdk_version).dependOn(&activate_sdk.step);

    if (target.result.os.tag == .emscripten) return buildWeb(b, emsdk, target, optimize, system_include_path.?);

    const app_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    addAssets(b, app_mod);
    addTracker(b, app_mod, target, optimize, system_include_path);

    const app_exe = b.addExecutable(.{
        .name = "molez",
        .root_module = app_mod,
    });

    const sdl_dep = b.dependency("sdl", .{
        .target = target,
        .optimize = optimize,
    });
    const sdl_lib = sdl_dep.artifact("SDL3");
    app_mod.linkLibrary(sdl_lib);

    const translator = b.addTranslateC(.{
        .root_source_file = b.addWriteFiles().add("c.h",
            \\#define SDL_DISABLE_OLD_NAMES
            \\#include <SDL3/SDL.h>
            \\#include <SDL3/SDL_revision.h>
            \\#define SDL_MAIN_HANDLED
            \\#include <SDL3/SDL_main.h>
        ),
        .target = target,
        .optimize = optimize,
    });
    translator.addIncludePath(sdl_lib.getEmittedIncludeTree());
    app_mod.addImport("c", translator.createModule());

    b.installArtifact(app_exe);

    const run_app = b.addRunArtifact(app_exe);
    run_app.addPassthruArgs();
    run_app.step.dependOn(b.getInstallStep());

    const run = b.step("run", "Run the app");
    run.dependOn(&run_app.step);
}

fn buildWeb(
    b: *std.Build,
    emsdk: *std.Build.Dependency,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    system_include_path: std.Build.LazyPath,
) void {
    const lto: ?std.zig.LtoMode = if (optimize != .debug) .full else null;

    const app_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    addAssets(b, app_mod);
    addTracker(b, app_mod, target, optimize, system_include_path);

    const app_lib = b.addLibrary(.{
        .linkage = .static,
        .name = "molez",
        .root_module = app_mod,
        .use_llvm = true,
    });
    app_lib.lto = lto;

    app_mod.addSystemIncludePath(system_include_path);

    const sdl_dep = b.dependency("sdl", .{
        .target = target,
        .optimize = optimize,
        .system_include_path = system_include_path,
        .lto = lto,
    });
    const sdl_lib = sdl_dep.artifact("SDL3");
    app_mod.linkLibrary(sdl_lib);

    const translator = b.addTranslateC(.{
        .root_source_file = b.addWriteFiles().add("c.h",
            \\#define SDL_DISABLE_OLD_NAMES
            \\#include <SDL3/SDL.h>
            \\#include <SDL3/SDL_revision.h>
            \\#define SDL_MAIN_HANDLED
            \\#include <SDL3/SDL_main.h>
        ),
        .target = target,
        .optimize = optimize,
    });
    translator.addSystemIncludePath(system_include_path);
    translator.addIncludePath(sdl_lib.getEmittedIncludeTree());
    app_mod.addImport("c", translator.createModule());

    const run_emcc = b.addRunFile(emTool(b, emsdk, "emcc"));

    // Pass 'app_lib' and any static libraries or object files it links with as input files.
    // 'app_lib.getCompileDependencies()' will always return 'app_lib' as the first element.

    for (app_lib.getCompileDependencies(false)) |artifact| {
        if (artifact.isStaticLibrary() or artifact.kind == .obj) {
            run_emcc.addArtifactArg(artifact);
        }
    }

    if (target.result.cpu.arch == .wasm64) {
        run_emcc.addArg("-sMEMORY64");
    }

    run_emcc.addArgs(switch (optimize) {
        .debug => &.{
            "-O0",
            // Preserve DWARF debug information.
            "-g",
            // Use UBSan (full runtime).
            "-fsanitize=undefined",
        },
        .safe => &.{
            "-O3",
            // Use UBSan (minimal runtime).
            "-fsanitize=undefined",
            "-fsanitize-minimal-runtime",
        },
        .fast => &.{
            "-O3",
        },
        .small => &.{
            "-Oz",
        },
    });

    if (optimize != .debug) {
        // Perform link time optimization.
        run_emcc.addArg("-flto");
        // Minify JavaScript code.
        run_emcc.addArgs(&.{ "--closure", "1" });
    }

    run_emcc.addPrefixedFileArg("--shell-file=", b.path("web_assets/shell_minimal.html"));
    run_emcc.addArgs(&.{ "-sALLOW_MEMORY_GROWTH=1", "-sSTACK_SIZE=8388608" });

    // Configure log output.
    run_emcc.addArg("--pre-js");
    run_emcc.addFileArg(b.addWriteFiles().add("pre.js", (
        // Display messages printed to stderr.
        \\Module['printErr'] ??= Module['print'];
        // Disable ANSI escape sequences.
        \\Module['preRun'] = () => ENV['NO_COLOR'] = '1';
    )));

    run_emcc.addArg("-o");
    const app_html = run_emcc.addOutputFileArg("index.html");

    b.getInstallStep().dependOn(&b.addInstallDirectory(.{
        .source_dir = app_html.dirname(),
        .install_dir = .{ .custom = "www" },
        .install_subdir = "",
    }).step);
    b.installFile("web_assets/coi-serviceworker.js", "www/coi-serviceworker.js");

    const run_app = b.addRunFile(emTool(b, emsdk, "emrun"));
    run_app.addFileArg(.{ .relative = .{ .base = .install_prefix, .sub_path = "www/index.html" } });
    run_app.addPassthruArgs();
    run_app.step.dependOn(b.getInstallStep());
    b.step("run", "Run the app in a browser").dependOn(&run_app.step);
}

fn addAssets(b: *std.Build, app_mod: *std.Build.Module) void {
    app_mod.addAnonymousImport("data", .{ .root_source_file = b.path("assets/data.zig") });
}

fn emTool(b: *std.Build, emsdk: *std.Build.Dependency, name: []const u8) std.Build.LazyPath {
    const suffix = if (builtin.os.tag == .windows) ".bat" else "";

    return emsdk.path(b.fmt("upstream/emscripten/{s}{s}", .{ name, suffix }));
}

fn sdkCommand(b: *std.Build, emsdk: *std.Build.Dependency) *std.Build.Step.Run {
    if (builtin.os.tag == .windows) return b.addRunFile(emsdk.path("emsdk.bat"));

    const run = b.addSystemCommand(&.{"bash"});
    run.addFileArg(emsdk.path("emsdk"));

    return run;
}

fn addTracker(
    b: *std.Build,
    module: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    system_include_path: ?std.Build.LazyPath,
) void {
    const lto: ?std.zig.LtoMode = if (target.result.os.tag == .emscripten and optimize != .debug) .full else null;
    const judas = b.dependency("judas", .{
        .target = target,
        .optimize = optimize,
        .system_include_path = system_include_path,
        .lto = lto,
    });
    module.addImport("judas", judas.module("judas"));
}
