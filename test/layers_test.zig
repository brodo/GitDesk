//! GitDesk's layers (uim/docs/architecture.md, section 1, and
//! docs/architecture.md): the machine and the app core do no IO, the
//! executors do all of it and know no app core, and only the core as a
//! library puts them together with the host and the C ABI. No part reads the
//! process it runs in (ADR 0056). The build copies `src/` beside this file,
//! so `@embedFile` reads it.

const uim = @import("uim");

const Layer = enum {
    /// The machine and its types and texts.
    machine,
    /// The pure app core.
    app,
    /// The executors, which run git.
    executors,
    /// The core as the shells link it.
    core,
};

const check = uim.layers.Layering(Layer);

fn file(comptime path: []const u8, layer: Layer) check.File {
    return .of(path, layer, @embedFile("src/" ++ path));
}

const files = [_]check.File{
    file("machine.zig", .machine),
    file("types.zig", .machine),
    file("texts.zig", .machine),
    file("app.zig", .app),
    file("app/check.zig", .app),
    file("app/dialogs.zig", .app),
    file("app/diffs.zig", .app),
    file("app/forms.zig", .app),
    file("app/held.zig", .app),
    file("app/path_index.zig", .app),
    file("app/requests.zig", .app),
    file("app/steps.zig", .app),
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
    file("exec/repositories.zig", .executors),
    file("exec/status.zig", .executors),
    file("exec/store.zig", .executors),
    file("core.zig", .core),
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

test "each layer of GitDesk keeps to its imports and its IO" {
    try check.expectNone(&files, .{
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
    });
}
