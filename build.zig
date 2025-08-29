const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const single_threaded = b.option(bool, "single-threaded", "Set to single threaded (default true)") orelse true;
    _ = single_threaded;

    const misc = b.dependency("zig_utils", .{}).module("misc");
    const clap = b.dependency("zig_utils", .{}).module("clap");

    const mod = b.addModule("gedcom", .{
        .root_source_file = b.path("src/gedcom.zig"),
        .target = target,
    });

    //
    // gedcom2json executable
    //
    // {
    //     const exe = b.addExecutable(.{
    //         .name = "gedcom2json",
    //         .root_module = b.createModule(.{
    //             .root_source_file = b.path("src/gedcom2json.zig"),
    //             .target = target,
    //             .optimize = optimize,
    //             .single_threaded = single_threaded,
    //             .imports = &.{
    //                 .{ .name = "gedcom", .module = mod },
    //                 .{ .name = "misc", .module = misc },
    //                 .{ .name = "clap", .module = clap },
    //             },
    //         }),
    //     });

    //     b.installArtifact(exe);

    //     const run_step = b.step("gedcom2json", "Convert gedcom to json");

    //     const run_cmd = b.addRunArtifact(exe);
    //     run_step.dependOn(&run_cmd.step);

    //     run_cmd.step.dependOn(b.getInstallStep());

    //     if (b.args) |args| {
    //         run_cmd.addArgs(args);
    //     }
    // }

    //
    // gedit executable
    //
    {
        const vaxis = b.dependency("vaxis", .{}).module("vaxis");

        const exe = b.addExecutable(.{
            .name = "gedit",
            .root_module = b.createModule(.{
                .root_source_file = b.path("src/gedit.zig"),
                .target = target,
                .optimize = optimize,
                // libvaxis uses threads 🤮
                .single_threaded = false,
                .imports = &.{
                    .{ .name = "gedcom", .module = mod },
                    .{ .name = "misc", .module = misc },
                    .{ .name = "clap", .module = clap },
                    .{ .name = "vaxis", .module = vaxis },
                },
            }),
        });

        b.installArtifact(exe);

        const run_step = b.step("gedit", "Edit gedcom files");

        const run_cmd = b.addRunArtifact(exe);
        run_step.dependOn(&run_cmd.step);

        run_cmd.step.dependOn(b.getInstallStep());

        if (b.args) |args| {
            run_cmd.addArgs(args);
        }
    }
}
