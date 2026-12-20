const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const system_include_path = b.option(std.Build.LazyPath, "system_include_path", "System headers for Emscripten");
    const lto = b.option(std.zig.LtoMode, "lto", "Link time optimization mode");

    const source = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
    if (system_include_path) |path| source.addSystemIncludePath(path);
    source.addCSourceFiles(.{
        .files = &.{ "src/judass3m.c", "src/judastbl.c" },
        .flags = &.{ "-std=c99", "-funsigned-char" },
    });
    const library = b.addLibrary(.{ .name = "judas", .linkage = .static, .root_module = source });
    library.lto = lto;
    library.installHeader(b.path("src/judas.h"), "judas.h");
    library.installHeader(b.path("src/judascfg.h"), "judascfg.h");
    library.installHeader(b.path("src/judaserr.h"), "judaserr.h");
    b.installArtifact(library);

    const bindings = b.addTranslateC(.{
        .root_source_file = b.path("src/judas.h"),
        .target = target,
        .optimize = optimize,
    });
    bindings.addModule("judas").linkLibrary(library);
}
