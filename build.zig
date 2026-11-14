//! Builds GitDesk's Zig side. The UI machine library is the package in `uim`.

const std = @import("std");
const uim_build = @import("uim");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const uim_dep = b.dependency("uim", .{ .target = target, .optimize = optimize });
    const uim = uim_dep.module("uim");

    // The GitDesk machine, generated from the machine file whenever it changes.
    const machine_file = b.path("docs/ux/gitdesk-ui.ziggy");
    const machine = uim_build.addMachine(b, uim_dep, "gitdesk_machine", machine_file);

    const gen_step = b.step("gen", "Generate the GitDesk machine and install it to zig-out/src");
    gen_step.dependOn(&b.addInstallFile(machine.source, "src/gitdesk_machine.zig").step);

    // The C header of the core's ABI, for the shells. It isn't checked in.
    const header = uim_build.addMachineHeader(b, uim_dep, "gitdesk.h", machine_file, "gd");
    const header_step = b.step("header", "Write the C header of the core to zig-out/include");
    header_step.dependOn(&b.addInstallHeaderFile(header, "gitdesk.h").step);

    // The machine file as `ziggy fmt` lays it out.
    const fmt_step = b.step("fmt", "Lay out the machine file with ziggy fmt");
    fmt_step.dependOn(uim_build.addMachineFmt(b, uim_dep, &.{machine_file}, false));

    const test_step = b.step("test", "Run tests");
    test_step.dependOn(uim_build.addMachineFmt(b, uim_dep, &.{machine_file}, true));
    const machine_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("test/gitdesk_machine_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "uim", .module = uim },
                .{ .name = "gitdesk_machine", .module = machine.module },
                // The header as a C compiler reads it.
                .{ .name = "gitdesk_h", .module = b.addTranslateC(.{
                    .root_source_file = header,
                    .target = target,
                    .optimize = optimize,
                }).createModule() },
            },
        }),
    });
    test_step.dependOn(&b.addRunArtifact(machine_tests).step);
}
