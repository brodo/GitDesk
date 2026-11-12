//! Builds GitDesk's Zig side. The UI machine library is the package in `uim`.

const std = @import("std");
const uim_build = @import("uim");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const uim_dep = b.dependency("uim", .{ .target = target, .optimize = optimize });
    const uim = uim_dep.module("uim");

    // The GitDesk machine, generated from the machine file whenever it changes.
    const machine = uim_build.addMachine(b, uim_dep, "gitdesk_machine", b.path("docs/ux/gitdesk-ui.json"));

    const gen_step = b.step("gen", "Generate the GitDesk machine and install it to zig-out/src");
    gen_step.dependOn(&b.addInstallFile(machine.source, "src/gitdesk_machine.zig").step);

    const test_step = b.step("test", "Run tests");
    const machine_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("test/gitdesk_machine_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "uim", .module = uim },
                .{ .name = "gitdesk_machine", .module = machine.module },
            },
        }),
    });
    test_step.dependOn(&b.addRunArtifact(machine_tests).step);
}
