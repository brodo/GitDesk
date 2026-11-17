//! GitDesk's layers (uim/docs/architecture.md, section 1, and
//! docs/architecture.md): the machine and the app core do no IO, the
//! executors do all of it and know no app core, and only the core as a
//! library puts them together with the host and the C ABI. No part reads the
//! process it runs in (ADR 0056). The build copies `src/` and the library's
//! `src/`, as `uim/`, beside this file, so `@embedFile` reads them, and hands
//! it the machine and the app core as modules, whose types it checks.

const std = @import("std");
const uim = @import("uim");
const gitdesk_machine = @import("gitdesk_machine");
const gitdesk_app = @import("gitdesk_app");

const Layer = enum {
    /// The machine and its types and texts.
    machine,
    /// The pure app core.
    app,
    /// The executors, which run git.
    executors,
    /// The core as the shells link it.
    core,
    /// The UI machine library, listed so that a path through `uim` is
    /// followed into it. Its own layers are its own test's.
    library,
};

const check = uim.layers.Layering(Layer);

fn file(comptime path: []const u8, layer: Layer) check.File {
    return .of(path, layer, @embedFile("src/" ++ path));
}

fn libraryFile(comptime path: []const u8) check.File {
    return .of("uim/" ++ path, .library, @embedFile("uim/" ++ path));
}

const files = [_]check.File{
    .ofModule("gitdesk_machine", "machine.zig", .machine, @embedFile("src/machine.zig")),
    file("types.zig", .machine),
    file("texts.zig", .machine),
    .ofModule("gitdesk_app", "app.zig", .app, @embedFile("src/app.zig")),
    file("app/check.zig", .app),
    file("app/dialogs.zig", .app),
    file("app/diffs.zig", .app),
    file("app/forms.zig", .app),
    file("app/held.zig", .app),
    file("app/lines.zig", .app),
    file("app/path_index.zig", .app),
    file("app/requests.zig", .app),
    file("app/steps.zig", .app),
    file("app/templates.zig", .app),
    file("app/texts.zig", .app),
    file("app/view_models.zig", .app),
    file("exec/executors.zig", .executors),
    file("exec/changes.zig", .executors),
    file("exec/git.zig", .executors),
    file("exec/patch.zig", .executors),
    file("exec/remote.zig", .executors),
    file("exec/conflicts.zig", .executors),
    file("exec/integrate.zig", .executors),
    file("exec/branches.zig", .executors),
    file("exec/stash.zig", .executors),
    file("exec/tags.zig", .executors),
    file("exec/worktrees.zig", .executors),
    file("exec/rewrite.zig", .executors),
    file("exec/repositories.zig", .executors),
    file("exec/status.zig", .executors),
    file("exec/store.zig", .executors),
    file("core.zig", .core),
    .ofModule("uim", "uim/root.zig", .library, @embedFile("uim/root.zig")),
    libraryFile("def.zig"),
    libraryFile("machine.zig"),
    libraryFile("compile.zig"),
    libraryFile("check.zig"),
    libraryFile("cabi.zig"),
    libraryFile("typed.zig"),
    libraryFile("runtime.zig"),
    libraryFile("sim.zig"),
    libraryFile("message_log.zig"),
    libraryFile("host.zig"),
    libraryFile("abi.zig"),
    libraryFile("header.zig"),
    libraryFile("form_store.zig"),
    libraryFile("layers.zig"),
    libraryFile("must.zig"),
};

/// What only the core may use of the library: the host, the C ABI and its
/// header. And the simulator, which only tests use.
const outside_the_app = [_][]const u8{
    "uim.host", "uim.Host", "uim.abi", "uim.cabi", "uim.header", "uim.sim", "uim.layers",
};
/// What executors may not use of the library: the C ABI, the simulator and
/// the runtime, which the host holds.
const outside_executors = [_][]const u8{
    "uim.abi", "uim.cabi", "uim.header", "uim.sim", "uim.layers", "uim.runtime", "uim.Runtime",
};

const rules: std.enums.EnumFieldStruct(Layer, check.Rules, null) = .{
    .machine = .{ .imports = &.{.machine}, .modules = &.{"uim"}, .io = .none, .refused = &outside_the_app },
    .app = .{
        .imports = &.{.app},
        .modules = &.{ "uim", "gitdesk_machine" },
        .io = .none,
        .refused = &outside_the_app,
    },
    .executors = .{
        .imports = &.{.executors},
        .modules = &.{ "uim", "gitdesk_machine" },
        .io = .any,
        .refused = &outside_executors,
    },
    .core = .{
        .imports = &.{.executors},
        .modules = &.{ "uim", "gitdesk_machine", "gitdesk_app" },
        .io = .any,
        .refused = &.{ "uim.sim", "uim.layers" },
    },
    .library = .{ .imports = &.{.library}, .io = .any, .reads_process = true },
};

test "each layer of GitDesk keeps to its imports and its IO" {
    try check.expectNone(&files, rules);
}

// The executors and the core may do any IO, so only the pure layers have
// types to check.
test "the types of the machine and the app core hold no IO" {
    try check.expectTypes(rules.machine, &.{ gitdesk_machine, gitdesk_machine.types, gitdesk_machine.texts });
    try check.expectTypes(rules.app, &.{ gitdesk_app, gitdesk_app.check, gitdesk_app.forms, gitdesk_app.diffs });
}
