//! GitDesk's layers, checked from the source, by the rules of `gitdesk_layers`
//! (tools/layers.zig). The build copies the `.zig` files of `src/`, of
//! `askpass/`, of the library's `src/`, as `uim/`, of the file watcher's, as
//! `nightwatch/`, and of git-native-issuez's module, as `issuez/`, beside this
//! file, so `@embedFile` reads them and
//! the check reads their folders by the path `sources` gives it. It checks the
//! machine by type, whose root makes its namespaces public; the app core checks
//! its own files by type, from `src/app_types_test.zig` (ADR 0197), which this
//! file checks imports every file of `app/`.

const std = @import("std");
const gitdesk_machine = @import("gitdesk_machine");
const layers = @import("gitdesk_layers");
const sources = @import("layers_paths").sources;

const Layer = layers.Layer;
const check = layers.check;
const rules = layers.rules;

fn file(comptime path: []const u8, layer: Layer) check.File {
    return .of(path, layer, @embedFile("src/" ++ path));
}

/// The files of `src/` that are not in a folder of one layer.
const files = [_]check.File{
    .ofModule("gitdesk_machine", "machine.zig", .machine, @embedFile("src/machine.zig")),
    file("types.zig", .machine),
    file("texts.zig", .machine),
    file("shipped.zig", .machine),
    .ofModule("gitdesk_app", "app.zig", .app, @embedFile("src/app.zig")),
    file("app_types_test.zig", .checks),
    file("core.zig", .core),
    .ofModule("gitdesk_issues", "issues.zig", .issue_types, @embedFile("src/issues.zig")),
    // The root files of the modules the build makes, so that what they re-export is followed.
    .ofModule("gitdesk_options", "modules/gitdesk_options.zig", .machine, @embedFile("modules/gitdesk_options.zig")),
    .ofModule("gitdesk_build", "modules/gitdesk_build.zig", .core, @embedFile("modules/gitdesk_build.zig")),
    .ofModule(
        "gitdesk_grammars",
        "modules/gitdesk_grammars.zig",
        .executors,
        @embedFile("modules/gitdesk_grammars.zig"),
    ),
    .ofModule("gitdesk_layers", "modules/gitdesk_layers.zig", .checks, @embedFile("modules/gitdesk_layers.zig")),
};

/// The folders whose files are all of one layer, as `sources` holds them.
const folders = [_]check.Folder{
    .{ .dir = "src/machine", .path = "machine", .layer = .machine },
    .{ .dir = "src/types", .path = "types", .layer = .machine },
    .{ .dir = "src/app", .path = "app", .layer = .app },
    .{ .dir = "src/exec", .path = "exec", .layer = .executors },
    .{
        .dir = "src/markdown",
        .path = "markdown",
        .layer = .markdown,
        .root = .{ .module = "gitdesk_markdown", .path = "markdown.zig" },
    },
    .{
        .dir = "src/syntax",
        .path = "syntax",
        .layer = .syntax,
        .root = .{ .module = "gitdesk_syntax", .path = "syntax.zig" },
    },
    .{
        .dir = "askpass",
        .path = "askpass",
        .layer = .askpass,
        .root = .{ .module = "gitdesk_askpass", .path = "askpass.zig" },
    },
    .{ .dir = "uim", .path = "uim", .layer = .library, .root = .{ .module = "uim", .path = "root.zig" } },
    .{
        .dir = "nightwatch",
        .path = "nightwatch",
        .layer = .watcher,
        .root = .{ .module = "nightwatch", .path = "nightwatch.zig" },
    },
    .{ .dir = "issuez", .path = "issuez", .layer = .issues, .root = .{ .module = "issuez", .path = "root.zig" } },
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

test "the app core's check by type imports every file of app/" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const listed = @embedFile("src/app_types_test.zig");
    var missing = false;
    for (try everyFile(a)) |found| {
        if (!std.mem.startsWith(u8, found.path, "app/")) continue;
        const import = try std.fmt.allocPrint(a, "@import(\"{s}\")", .{found.path});
        if (std.mem.find(u8, listed, import) != null) continue;
        std.debug.print("src/app_types_test.zig doesn't import src/{s}\n", .{found.path});
        missing = true;
    }
    if (missing) return error.LayerViolated;
}

// The executors and the core may do any IO, so only the pure layers have types to check.
test "the types of the machine hold no IO" {
    try check.expectTypesKnowing(rules.machine, &layers.library, &.{
        gitdesk_machine,
        gitdesk_machine.types,
        gitdesk_machine.texts,
    });
}
