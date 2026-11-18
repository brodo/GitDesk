//! GitDesk's layers (uim/docs/architecture.md, section 1, and
//! docs/architecture.md): the machine and the app core do no IO, the
//! executors do all of it and know no app core, and only the core as a
//! library puts them together with the host and the C ABI. No part reads the
//! process it runs in (ADR 0056). The build copies `src/` and the library's
//! `src/`, as `uim/`, beside this file, so `@embedFile` reads them and the
//! check reads their folders by the path `sources` gives it, and hands it the
//! machine and the app core as modules, whose types it checks.

const std = @import("std");
const uim = @import("uim");
const gitdesk_machine = @import("gitdesk_machine");
const gitdesk_app = @import("gitdesk_app");
const sources = @import("layers_paths").sources;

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
    /// followed into it. Its own layers are its own test's. Its folder holds
    /// `uim-gen` too, which imports the library and a machine as modules.
    library,
};

const check = uim.layers.Layering(Layer);

fn file(comptime path: []const u8, layer: Layer) check.File {
    return .of(path, layer, @embedFile("src/" ++ path));
}

/// The files of `src/` that are not in a folder of one layer.
const files = [_]check.File{
    .ofModule("gitdesk_machine", "machine.zig", .machine, @embedFile("src/machine.zig")),
    file("types.zig", .machine),
    file("texts.zig", .machine),
    .ofModule("gitdesk_app", "app.zig", .app, @embedFile("src/app.zig")),
    file("core.zig", .core),
};

/// The folders whose files are all of one layer, as `sources` holds them.
const folders = [_]check.Folder{
    .{ .dir = "src/app", .path = "app", .layer = .app },
    .{ .dir = "src/exec", .path = "exec", .layer = .executors },
    .{ .dir = "uim", .path = "uim", .layer = .library, .root = .{ .module = "uim", .path = "root.zig" } },
};

/// Every file the check knows: `files` and those of `folders`.
fn everyFile(arena: std.mem.Allocator) ![]const check.File {
    var all: std.ArrayList(check.File) = .empty;
    try all.appendSlice(arena, &files);
    var dir = try std.Io.Dir.cwd().openDir(std.testing.io, sources, .{});
    defer dir.close(std.testing.io);
    for (folders) |folder| try all.appendSlice(arena, try check.readFolder(arena, std.testing.io, dir, folder));
    return all.items;
}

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
    .machine = .{
        .imports = &.{.machine},
        // The build's options, which hold the version
        // (docs/adr/0183-a-machines-header-is-generated-with-the-modules-its-build-names.md).
        .modules = &.{ "uim", "gitdesk_options" },
        .io = .none,
        .refused = &outside_the_app,
    },
    .app = .{
        .imports = &.{.app},
        .modules = &.{ "uim", "gitdesk_machine" },
        .io = .none,
        .refused = &outside_the_app,
    },
    .executors = .{
        .imports = &.{.executors},
        // The file watcher (docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md).
        .modules = &.{ "uim", "gitdesk_machine", "nightwatch" },
        .io = .any,
        .refused = &outside_executors,
    },
    .core = .{
        .imports = &.{.executors},
        .modules = &.{ "uim", "gitdesk_machine", "gitdesk_app" },
        .io = .any,
        .refused = &.{ "uim.sim", "uim.layers" },
    },
    .library = .{ .imports = &.{.library}, .modules = &.{ "uim", "machine" }, .io = .any, .reads_process = true },
};

test "each layer of GitDesk keeps to its imports and its IO" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try check.expectNone(try everyFile(arena.allocator()), rules);
}

test "every file of GitDesk has its layer" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const all = try everyFile(arena.allocator());
    var dir = try std.Io.Dir.cwd().openDir(std.testing.io, sources, .{});
    defer dir.close(std.testing.io);
    const read = try check.readFolder(arena.allocator(), std.testing.io, dir, .{
        .dir = "src",
        .path = "src",
        .layer = .core,
    });
    var missing = false;
    for (read) |found| {
        const path = found.path["src/".len..];
        for (all) |f| {
            if (std.mem.eql(u8, f.path, path)) break;
        } else {
            std.debug.print("src/{s} has no layer\n", .{path});
            missing = true;
        }
    }
    if (missing) return error.LayerViolated;
}

/// The library, whose types the check by type knows by their path, so that a
/// refused path of `uim` is found by type.
const library = [_]uim.layers.Module{.{ .name = "uim", .root = uim }};

// The executors and the core may do any IO, so only the pure layers have
// types to check. The app core's own files are imported from the copy of its
// source, so that the namespaces its root doesn't make public are checked too.
test "the types of the machine and the app core hold no IO" {
    try check.expectTypesKnowing(rules.machine, &library, &.{
        gitdesk_machine,
        gitdesk_machine.types,
        gitdesk_machine.texts,
    });
    try check.expectTypesKnowing(rules.app, &library, &.{
        gitdesk_app,
        @import("src/app/check.zig"),
        @import("src/app/commit_list.zig"),
        @import("src/app/dialogs.zig"),
        @import("src/app/diffs.zig"),
        @import("src/app/forms.zig"),
        @import("src/app/held.zig"),
        @import("src/app/lines.zig"),
        @import("src/app/path_index.zig"),
    });
    // In a walk of its own: one walk of every namespace of the app core outgrows the library's
    // budget of branches at compile time (TODO.md, "Library friction").
    try check.expectTypesKnowing(rules.app, &library, &.{
        @import("src/app/requests.zig"),
        @import("src/app/steps.zig"),
        @import("src/app/templates.zig"),
        @import("src/app/texts.zig"),
        @import("src/app/view_models.zig"),
    });
}
