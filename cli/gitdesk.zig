//! `gitdesk`, GitDesk's command line tool
//! (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md). It reads its arguments,
//! writes what they ask as a URL only GitDesk reads, `x-gitdesk://open?path=…&show=…&ref=…` or
//! `x-gitdesk://clone?url=…`, and has `/usr/bin/open` hand it to the app it belongs to, which it
//! finds from its own path with the link to it resolved: `GitDesk.app/Contents/Helpers/gitdesk`.
//! It runs no git: what a folder holds is said in GitDesk's window. It exits with what `open`
//! exits with, and prints only what goes wrong before: a command it doesn't know, a path that
//! isn't there, an app it can't find.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const options = @import("gitdesk_cli_options");

const usage =
    \\usage: gitdesk [-C <path>] [<command>] [<arguments>]
    \\
    \\  gitdesk [<path>]            open the repository of the folder, or of the file, in GitDesk
    \\  gitdesk open <path>         the same, for a folder named like a command
    \\  gitdesk history [<branch>]  show its history, of the branch checked out or of <branch>
    \\  gitdesk commit <revision>   show its history with the commit selected
    \\  gitdesk blame <file>        show the file, each line beside the commit that last changed it
    \\  gitdesk clone <url>         show the Clone dialog with the URL filled in
    \\
    \\  -C <path>                   run the command in the repository of <path>
    \\  --help                      print this
    \\  --version                   print the version of the GitDesk the tool belongs to
    \\
;

/// What the arguments ask.
pub const Asked = union(enum) {
    help,
    version,
    /// The repository of `path`, as it was typed, and what of it is shown; of a blame, the file
    /// `ref` in the folder `path`.
    open: struct { path: []const u8, show: Show = .repository, ref: ?[]const u8 = null },
    clone: []const u8,
};

pub const Show = enum { repository, history, commit, blame };

/// Why the arguments can't be read: what is printed before the usage.
pub const Refused = struct { why: []const u8 };

/// What `args`, without the program's name, ask; the words of a refusal in `refused`.
pub fn parse(args: []const []const u8, refused: *Refused) ?Asked {
    var rest = args;
    var at: ?[]const u8 = null;
    while (rest.len != 0 and std.mem.eql(u8, rest[0], "-C")) {
        if (rest.len < 2) return refuse(refused, "-C needs a path");
        at = rest[1];
        rest = rest[2..];
    }
    const folder = at orelse ".";
    if (rest.len == 0) return .{ .open = .{ .path = folder } };
    const command = rest[0];
    const operands = rest[1..];
    if (std.mem.eql(u8, command, "--help") or std.mem.eql(u8, command, "-h")) return .help;
    if (std.mem.eql(u8, command, "--version")) return .version;
    if (std.mem.eql(u8, command, "open")) {
        if (operands.len > 1) return refuse(refused, "open takes one path");
        return .{ .open = .{ .path = if (operands.len == 1) operands[0] else folder } };
    }
    if (std.mem.eql(u8, command, "history")) {
        if (operands.len > 1) return refuse(refused, "history takes one branch");
        return .{ .open = .{ .path = folder, .show = .history, .ref = if (operands.len == 1) operands[0] else null } };
    }
    if (std.mem.eql(u8, command, "commit")) {
        if (operands.len != 1) return refuse(refused, "commit takes one revision");
        return .{ .open = .{ .path = folder, .show = .commit, .ref = operands[0] } };
    }
    if (std.mem.eql(u8, command, "blame")) {
        if (operands.len != 1) return refuse(refused, "blame takes one file");
        return .{ .open = .{ .path = folder, .show = .blame, .ref = operands[0] } };
    }
    if (std.mem.eql(u8, command, "clone")) {
        if (operands.len != 1) return refuse(refused, "clone takes one URL");
        return .{ .clone = operands[0] };
    }
    if (std.mem.startsWith(u8, command, "-")) return refuse(refused, "unknown option");
    // A path alone: its repository.
    if (operands.len != 0) return refuse(refused, "unknown command");
    if (at != null) return refuse(refused, "unknown command");
    return .{ .open = .{ .path = command } };
}

fn refuse(refused: *Refused, why: []const u8) ?Asked {
    refused.why = why;
    return null;
}

/// The URL of `asked`, with `path` absolute, its values percent-encoded; of a blame, `path` is the
/// file's.
pub fn urlOf(a: Allocator, asked: Asked, path: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    switch (asked) {
        .help, .version => unreachable,
        .clone => |url| {
            try out.appendSlice(a, "x-gitdesk://clone?url=");
            try encode(a, &out, url);
        },
        .open => |open| {
            try out.appendSlice(a, "x-gitdesk://open?path=");
            try encode(a, &out, path);
            if (open.show != .repository) {
                try out.appendSlice(a, "&show=");
                try out.appendSlice(a, @tagName(open.show));
            }
            // A blame's file is its path.
            if (open.show == .blame) return out.items;
            if (open.ref) |ref| {
                try out.appendSlice(a, "&ref=");
                try encode(a, &out, ref);
            }
        },
    }
    return out.items;
}

/// `text` percent-encoded: each byte but a letter, a digit, `-`, `.`, `_`, `~` and `/`.
fn encode(a: Allocator, out: *std.ArrayList(u8), text: []const u8) Allocator.Error!void {
    for (text) |c| switch (c) {
        'A'...'Z', 'a'...'z', '0'...'9', '-', '.', '_', '~', '/' => try out.append(a, c),
        else => try out.print(a, "%{X:0>2}", .{c}),
    };
}

/// The app the tool at `tool`, with its link resolved, belongs to: the bundle three folders above
/// it, `GitDesk.app/Contents/Helpers/gitdesk`; null where it is in none.
pub fn appOf(tool: []const u8) ?[]const u8 {
    const helpers = std.fs.path.dirname(tool) orelse return null;
    const contents = std.fs.path.dirname(helpers) orelse return null;
    const app = std.fs.path.dirname(contents) orelse return null;
    if (!std.mem.eql(u8, std.fs.path.basename(helpers), "Helpers")) return null;
    if (!std.mem.eql(u8, std.fs.path.basename(contents), "Contents")) return null;
    if (!std.mem.endsWith(u8, app, ".app")) return null;
    return app;
}

pub fn main(init: std.process.Init) u8 {
    return run(init) catch |e| {
        say(init.io, "gitdesk: {s}\n", .{@errorName(e)});
        return 1;
    };
}

fn run(init: std.process.Init) !u8 {
    const io = init.io;
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    var refused: Refused = .{ .why = "" };
    const asked = parse(if (args.len > 0) args[1..] else args, &refused) orelse {
        say(io, "gitdesk: {s}\n\n" ++ usage, .{refused.why});
        return 2;
    };
    switch (asked) {
        .help => {
            var buffer: [1024]u8 = undefined;
            var w = Io.File.stdout().writer(io, &buffer);
            try w.interface.writeAll(usage);
            try w.interface.flush();
            return 0;
        },
        .version => {
            var buffer: [256]u8 = undefined;
            var w = Io.File.stdout().writer(io, &buffer);
            try w.interface.print("gitdesk {s}\n", .{options.version});
            try w.interface.flush();
            return 0;
        },
        else => {},
    }
    const path = switch (asked) {
        .open => |open| blk: {
            // A blame's file is in the folder `-C` names, or the working folder.
            const named = if (open.show == .blame) open.ref.? else open.path;
            const parts: []const []const u8 = if (open.show == .blame) &.{ open.path, named } else &.{named};
            break :blk try absolute(io, a, parts) orelse {
                say(io, "gitdesk: {s} doesn't exist\n", .{named});
                return 1;
            };
        },
        else => "",
    };
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const tool = buffer[0..try std.process.executablePath(io, &buffer)];
    const app = appOf(tool) orelse {
        say(io, "gitdesk: {s} is in no GitDesk.app\n", .{tool});
        return 1;
    };
    const url = try urlOf(a, asked, path);
    var child = try std.process.spawn(io, .{
        .exe = .{ .path = Io.Dir.cwd() },
        .argv = &.{ "/usr/bin/open", "-a", app, url },
    });
    return switch (try child.wait(io)) {
        .exited => |code| code,
        else => 1,
    };
}

/// The path of `parts`, each from the one before, made absolute against the working folder,
/// without `.` and `..`; null where nothing is there.
fn absolute(io: Io, a: Allocator, parts: []const []const u8) !?[]const u8 {
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const cwd = buffer[0..try std.process.currentPath(io, &buffer)];
    const full = try std.fs.path.resolve(a, try std.mem.concat(a, []const u8, &.{ &.{cwd}, parts }));
    Io.Dir.cwd().access(io, full, .{}) catch return null;
    return full;
}

fn say(io: Io, comptime fmt: []const u8, args: anytype) void {
    var buffer: [1024]u8 = undefined;
    var w = Io.File.stderr().writer(io, &buffer);
    w.interface.print(fmt, args) catch return;
    w.interface.flush() catch return;
}

test parse {
    var refused: Refused = .{ .why = "" };
    try std.testing.expectEqualDeep(Asked{ .open = .{ .path = "." } }, parse(&.{}, &refused).?);
    try std.testing.expectEqualDeep(Asked{ .open = .{ .path = "src" } }, parse(&.{"src"}, &refused).?);
    try std.testing.expectEqualDeep(
        Asked{ .open = .{ .path = "history" } },
        parse(&.{ "open", "history" }, &refused).?,
    );
    try std.testing.expectEqualDeep(
        Asked{ .open = .{ .path = "../app", .show = .history, .ref = "feature/x" } },
        parse(&.{ "-C", "../app", "history", "feature/x" }, &refused).?,
    );
    try std.testing.expectEqualDeep(
        Asked{ .open = .{ .path = ".", .show = .commit, .ref = "HEAD~3" } },
        parse(&.{ "commit", "HEAD~3" }, &refused).?,
    );
    try std.testing.expectEqualDeep(Asked{ .clone = "https://example.com/a.git" }, parse(&.{
        "clone",
        "https://example.com/a.git",
    }, &refused).?);
    try std.testing.expectEqual(Asked.help, parse(&.{"--help"}, &refused).?);
    try std.testing.expectEqual(Asked.version, parse(&.{"--version"}, &refused).?);
    try std.testing.expect(parse(&.{"commit"}, &refused) == null);
    try std.testing.expectEqualStrings("commit takes one revision", refused.why);
    try std.testing.expect(parse(&.{"--frobnicate"}, &refused) == null);
    try std.testing.expect(parse(&.{"-C"}, &refused) == null);
    try std.testing.expectEqualDeep(
        Asked{ .open = .{ .path = "../app", .show = .blame, .ref = "src/a.txt" } },
        parse(&.{ "-C", "../app", "blame", "src/a.txt" }, &refused).?,
    );
    try std.testing.expect(parse(&.{"blame"}, &refused) == null);
    try std.testing.expectEqualStrings("blame takes one file", refused.why);
}

test urlOf {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings(
        "x-gitdesk://open?path=/Users/ada/my%20app&show=commit&ref=HEAD~3",
        try urlOf(a, .{ .open = .{ .path = "", .show = .commit, .ref = "HEAD~3" } }, "/Users/ada/my app"),
    );
    try std.testing.expectEqualStrings(
        "x-gitdesk://open?path=/r&show=history&ref=a%26b%3Dc%2B",
        try urlOf(a, .{ .open = .{ .path = "", .show = .history, .ref = "a&b=c+" } }, "/r"),
    );
    try std.testing.expectEqualStrings(
        "x-gitdesk://open?path=/r/src/a.txt&show=blame",
        try urlOf(a, .{ .open = .{ .path = "/r", .show = .blame, .ref = "src/a.txt" } }, "/r/src/a.txt"),
    );
    try std.testing.expectEqualStrings(
        "x-gitdesk://clone?url=https%3A//example.com/a.git",
        try urlOf(a, .{ .clone = "https://example.com/a.git" }, ""),
    );
}

test appOf {
    try std.testing.expectEqualStrings(
        "/Applications/GitDesk.app",
        appOf("/Applications/GitDesk.app/Contents/Helpers/gitdesk").?,
    );
    try std.testing.expect(appOf("/usr/local/bin/gitdesk") == null);
}
