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

    // The C header of the core's ABI, for the shells, and next to it the Zig
    // types of the executors. Neither is checked in.
    const header = uim_build.addMachineHeader(b, uim_dep, "gitdesk.h", machine_file, "gd");
    const types = uim_build.addMachineTypes(b, uim_dep, "gitdesk_types", machine_file);
    const header_step = b.step(
        "header",
        "Write the C header of the core and the Zig types of its executors to zig-out/include",
    );
    header_step.dependOn(&b.addInstallHeaderFile(header, "gitdesk.h").step);
    header_step.dependOn(&b.addInstallHeaderFile(types.source, "gitdesk_types.zig").step);

    // The Python prototype reads the machine as JSON. That copy is checked in.
    const machine_json = "docs/ux/gitdesk-ui.json";
    const generated_json = uim_build.addMachineJson(
        b,
        uim_dep,
        "gitdesk-ui.json",
        machine_file,
        "../../uim/docs/ui-machine.schema.json",
    );
    const update_json = b.addUpdateSourceFiles();
    update_json.addCopyFileToSource(generated_json, machine_json);
    const json_step = b.step("json", "Write " ++ machine_json ++ " from the machine file");
    json_step.dependOn(&update_json.step);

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
                .{ .name = "gitdesk_types", .module = types.module },
                // The header as a C compiler reads it.
                .{ .name = "gitdesk_h", .module = b.addTranslateC(.{
                    .root_source_file = header,
                    .target = target,
                    .optimize = optimize,
                }).createModule() },
            },
        }),
    });
    machine_tests.root_module.addAnonymousImport("generated_json", .{ .root_source_file = generated_json });
    machine_tests.root_module.addAnonymousImport("checked_in_json", .{ .root_source_file = b.path(machine_json) });
    test_step.dependOn(&b.addRunArtifact(machine_tests).step);
}
