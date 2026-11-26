//! `zig build shell-report`: prints which of the machine's views the macOS shell does not draw
//! and which of its actions no control or key of it sends (test/shell_report.zig), from the
//! machine and the `.swift` files of the folder it is given, but `UIScript.swift`, which drives
//! the app in its tests and draws nothing. It exits 0 whatever it finds.
//!
//!     shell-report <folder of the shell's .swift files>

const std = @import("std");
const report = @import("shell_report.zig");
const M = @import("gitdesk_machine").M;

/// The todo that covers a view or an action the shell does not draw or send, by its name in the
/// machine.
const todos = [_]report.Todo{
    .{ .name = "app.cli.install", .issue = "4047174" },
    .{ .name = "notifications.grantPermission", .issue = "4047174" },
    .{ .name = "repository.openWith", .issue = "4047174" },
    .{ .name = "help.open", .issue = "35ddaba" },
    .{ .name = "addRepositoryMenu.open", .issue = "8efff4e" },
    .{ .name = "AddRepositoryMenu", .issue = "8efff4e" },
    .{ .name = "branch.publish", .issue = "69c1637" },
    .{ .name = "changesFilter.close", .issue = "69c1637" },
    .{ .name = "diffSettings.close", .issue = "69c1637" },
};

/// The file of the shell that is no part of what it draws.
const apart = "UIScript.swift";

const views: []const report.View = views: {
    @setEvalBranchQuota(1_000_000);
    var out: []const report.View = &.{};
    for (M.definition.views) |v| {
        const model = if (v.view_model) |T| shortName(@typeName(T)) else "";
        out = out ++ .{report.View{ .name = @tagName(v.name), .model = model }};
    }
    break :views out;
};

const actions: []const []const u8 = actions: {
    @setEvalBranchQuota(1_000_000);
    var out: []const []const u8 = &.{};
    for (std.meta.fieldNames(M.Action)) |name| out = out ++ .{name};
    break :actions out;
};

fn shortName(comptime name: []const u8) []const u8 {
    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return name;
    return name[dot + 1 ..];
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 2) {
        std.debug.print("usage: shell-report <folder of the shell's .swift files>\n", .{});
        return 2;
    }
    var dir = try std.Io.Dir.cwd().openDir(io, args[1], .{ .iterate = true });
    defer dir.close(io);
    var shell: report.Shell = .{};
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".swift")) continue;
        if (std.mem.eql(u8, entry.name, apart)) continue;
        try shell.scan(a, try dir.readFileAlloc(io, entry.name, a, .unlimited));
    }
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &buffer);
    try report.write(a, &stdout.interface, shell, views, actions, &todos);
    try stdout.interface.flush();
    return 0;
}
