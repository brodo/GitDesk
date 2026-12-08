//! The executor of `CommandLineTool.Install`: the link to the command line tool the shell ships,
//! such as `/usr/local/bin/gitdesk`, made without a password first, and with the administrator's
//! where macOS needs it (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md). A
//! file there that is no link into a `GitDesk.app` stays as it is.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const shared = @import("shared.zig");
const disk = @import("disk.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// Links `asked.link` to `asked.tool`, and the folder of the link where it is not there.
pub fn install(work: *Work, asked: t.CommandLineTool) !t.ToolInstalled {
    const cwd = Io.Dir.cwd();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    if (cwd.readLink(work.io, asked.link, &buffer)) |len| {
        const target = buffer[0..len];
        if (!ours(target, asked.tool)) return .{ .installed = false, .linksTo = try work.arena.dupe(u8, target) };
    } else |e| switch (e) {
        error.FileNotFound => {},
        // A file of another's, or a folder.
        error.NotLink => return .{ .installed = false },
        else => return failed(work, asked, e),
    }
    linkHere(work.io, asked) catch |e| switch (e) {
        error.AccessDenied, error.PermissionDenied, error.ReadOnlyFileSystem => try linkAsAdministrator(work, asked),
        else => return failed(work, asked, e),
    };
    return .{ .installed = true };
}

/// Whether the link that points at `target` is one to replace: one into a `GitDesk.app`, or to the
/// tool itself.
fn ours(target: []const u8, tool: []const u8) bool {
    return std.mem.eql(u8, target, tool) or std.mem.indexOf(u8, target, "/GitDesk.app/") != null;
}

/// Makes the link with the rights of the app: the folder where it is not there, an earlier link of
/// GitDesk's taken away.
fn linkHere(io: Io, asked: t.CommandLineTool) !void {
    const cwd = Io.Dir.cwd();
    if (std.fs.path.dirname(asked.link)) |folder| try cwd.createDirPath(io, folder);
    cwd.deleteFile(io, asked.link) catch |e| switch (e) {
        error.FileNotFound => {},
        else => return e,
    };
    try cwd.symLink(io, asked.tool, asked.link, .{});
}

/// Makes the link through `osascript` with administrator privileges, which shows the system's
/// dialog for the administrator's password. Cancelled, it fails.
fn linkAsAdministrator(work: *Work, asked: t.CommandLineTool) !void {
    const folder = std.fs.path.dirname(asked.link) orelse "/";
    const script = try std.mem.concat(work.arena, u8, &.{
        "do shell script \"mkdir -p \" & quoted form of ",
        try appleScriptString(work.arena, folder),
        " & \" && ln -sfn \" & quoted form of ",
        try appleScriptString(work.arena, asked.tool),
        " & \" \" & quoted form of ",
        try appleScriptString(work.arena, asked.link),
        " with administrator privileges",
    });
    const result = std.process.run(work.arena, work.io, .{
        .exe = .{ .path = Io.Dir.cwd() },
        .argv = &.{ "/usr/bin/osascript", "-e", script },
    }) catch |e| return failed(work, asked, e);
    const code: u32 = switch (result.term) {
        .exited => |code| code,
        else => 255,
    };
    if (code == 0) return;
    // osascript says -128 where the person cancelled the dialog.
    if (std.mem.indexOf(u8, result.stderr, "-128") != null)
        return work.run.fail("the administrator's password was not given", .{});
    const said = std.mem.trim(u8, result.stderr, " \t\r\n");
    return work.run.fail("the link {s} can't be made: {s}", .{ asked.link, said });
}

/// `text` as a string of AppleScript, in quotes, its quotes and backslashes escaped.
fn appleScriptString(a: Allocator, text: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.append(a, '"');
    for (text) |c| {
        if (c == '"' or c == '\\') try out.append(a, '\\');
        try out.append(a, c);
    }
    try out.append(a, '"');
    return out.items;
}

fn failed(work: *Work, asked: t.CommandLineTool, e: anyerror) anyerror {
    const why = disk.why(e, .make) orelse return e;
    return work.run.fail("the link {s} can't be made, as {s}", .{ asked.link, why });
}

test appleScriptString {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("\"a\\\"b\\\\c\"", try appleScriptString(arena.allocator(), "a\"b\\c"));
}

test ours {
    try std.testing.expect(ours("/Applications/GitDesk.app/Contents/Helpers/gitdesk", "/elsewhere/gitdesk"));
    try std.testing.expect(ours("/x/gitdesk", "/x/gitdesk"));
    try std.testing.expect(!ours("/opt/other/bin/gitdesk", "/x/gitdesk"));
}
