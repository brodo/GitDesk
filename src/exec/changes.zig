//! The executors of the working tree and of commits: the diff of a file,
//! the pages of the history, the index, a commit, throwing changes away and
//! writing a file. Each runs in the working tree of the call's subject.

const std = @import("std");
const Io = std.Io;
const executors = @import("executors.zig");
const git = @import("git.zig");
const status_of = @import("status.zig");
const patch_of = @import("patch.zig");
const Work = executors.Work;
const t = executors.t;

/// Paths are taken as they are, not as patterns.
const literal = "--literal-pathspecs";

// ---- diffs ----

/// How much of a diff is read. A diff that is longer is capped: it is
/// reported as one that can't be expanded.
pub const diff_cap = 4 * 1024 * 1024;

/// The lines of context around a change, and a patch that holds the whole file.
const context = "-U3";
const whole_file = "-U1000000";

/// Adds the command `command` for a patch with `lines` of context, then `what` to compare.
/// Every patch is asked for without a diff program of the user's and without colours.
fn patch(
    a: std.mem.Allocator,
    args: *std.ArrayList([]const u8),
    command: []const []const u8,
    lines: []const u8,
    what: []const []const u8,
) !void {
    try args.appendSlice(a, command);
    try args.appendSlice(a, &.{ "--no-ext-diff", "--no-color", lines });
    try args.appendSlice(a, what);
}

/// Reads the diff the request names: the hunks of its file, and whether
/// more context can be asked for. A diff of commits without a file has no
/// hunks: it is of several files.
///
/// An expanded diff is cut out of the patch of the whole file: the changes,
/// the context around them and the lines the request names.
pub fn diff(work: *Work, request: t.DiffRequest) !t.LoadedDiff {
    try work.inSubject();
    const r = &work.run;
    const whole = request.wholeFile orelse false;
    const expand = request.kind == .expand;
    const kind = if (expand) request.of orelse .working else request.kind;
    const lines = if (expand) whole_file else context;

    var args: std.ArrayList([]const u8) = .empty;
    const a = work.arena;
    // A patch of a file that is not tracked ends with exit code 1: it differs from nothing.
    var differs_from_nothing = false;
    switch (kind) {
        .working => {
            const path = request.path orelse return r.fail("no file is named", .{});
            const tracked = try r.succeeds(&.{ literal, "ls-files", "--error-unmatch", "--", path });
            if (!tracked) {
                differs_from_nothing = true;
                try patch(a, &args, &.{ "diff", "--no-index" }, lines, &.{ "--", "/dev/null", path });
            } else {
                try patch(a, &args, &.{ literal, "diff" }, lines, &.{});
                try args.append(a, if (try hasHead(r)) "HEAD" else "--cached");
                try args.appendSlice(a, &.{ "--", path });
            }
        },
        .commit, .commits => {
            const shas = request.shas orelse return r.fail("no commit is named", .{});
            if (shas.len == 0) return r.fail("no commit is named", .{});
            if (shas.len == 1) {
                try patch(a, &args, &.{ literal, "show", "--format=" }, lines, &.{shas[0]});
            } else {
                // The commits as the history lists them, newest first: from before the oldest to the newest.
                const before = try a.print("{s}~1", .{shas[shas.len - 1]});
                try patch(a, &args, &.{ literal, "diff" }, lines, &.{ before, shas[0] });
            }
            if (request.path) |path| try args.appendSlice(a, &.{ "--", path });
        },
        .stash => {
            try patch(a, &args, &.{ literal, "diff" }, lines, &.{ "stash@{0}^1", "stash@{0}" });
            if (request.path) |path| try args.appendSlice(a, &.{ "--", path });
        },
        .expand => return r.fail("a diff can't be expanded as an expanded diff", .{}),
    }

    const output = r.execLimited(args.items, diff_cap) catch |e| switch (e) {
        error.OutputTooLong => return .{ .path = request.path, .canExpand = false, .content = .tooLong },
        else => |other| return other,
    };
    if (output.code != 0 and !(differs_from_nothing and output.code == 1)) return r.failed(args.items, output);
    const read = try patch_of.parse(a, output.stdout);
    var loaded: t.LoadedDiff = .{
        .path = request.path,
        .canExpand = false,
        .content = if (read.binary) .binary else .text,
    };
    // The hunks of several files are no diff of one.
    if (request.path == null or read.files > 1 or read.binary) return loaded;
    if (!expand or whole or read.whole) {
        loaded.hunks = read.hunks;
        loaded.canExpand = !expand and read.hunks.len != 0 and !read.whole;
        return loaded;
    }
    // The patch of the whole file is one hunk.
    var all: std.ArrayList(t.DiffLine) = .empty;
    for (read.hunks) |hunk| try all.appendSlice(a, hunk.lines);
    loaded.hunks = try patch_of.window(a, all.items, request.shown orelse &.{}, &loaded.canExpand);
    return loaded;
}

/// Whether the branch has a commit.
fn hasHead(r: *git.Run) !bool {
    return r.succeeds(&.{ "rev-parse", "--verify", "--quiet", "HEAD^{commit}" });
}

// ---- history ----

/// A page of the commits of the current branch.
pub fn log(work: *Work, request: t.HistoryPage) !t.HistoryResult {
    try work.inSubject();
    const r = &work.run;
    const unborn = !try hasHead(r);
    const remote_refs = try r.out(&.{ "for-each-ref", "--count=1", "--format=%(refname)", "refs/remotes" });
    const has_remote_refs = std.mem.trim(u8, remote_refs, " \r\n").len != 0;
    const history = try status_of.History.read(r, unborn, has_remote_refs, request.offset, request.limit);
    return .{ .commits = history.commits, .total = history.total };
}

// ---- the index and commits ----

/// Sets the index of `path`, or of every file, back to what the last
/// commit has: nothing, on a branch without one.
pub fn resetIndex(work: *Work, path: ?[]const u8) !void {
    try work.inSubject();
    const r = &work.run;
    const head = try hasHead(r);
    var args: std.ArrayList([]const u8) = .empty;
    // Every file is the pathspec `.`; a file is named as it is, not as a pattern.
    if (path != null) try args.append(work.arena, literal);
    try args.appendSlice(work.arena, if (head)
        &.{ "reset", "--quiet", "--" }
    else
        &.{ "rm", "-r", "--cached", "--force", "--quiet", "--ignore-unmatch", "--" });
    try args.append(work.arena, path orelse ".");
    _ = try r.out(args.items);
}

/// Adds the files of `paths` to the index as they are in the working tree, deleted ones too.
pub fn add(work: *Work, paths: []const []const u8) !void {
    try work.inSubject();
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ literal, "add", "--all", "--" });
    try args.appendSlice(work.arena, paths);
    _ = try work.run.out(args.items);
}

/// Commits the index with the message, or replaces the last commit with it.
pub fn commit(work: *Work, request: t.CommitMessage) !void {
    try work.inSubject();
    const a = work.arena;
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "commit", "--quiet", "-m", request.summary });
    if (request.description.len != 0) try args.appendSlice(a, &.{ "-m", request.description });
    if (request.amend) try args.append(a, "--amend");
    if (request.allowEmpty) try args.append(a, "--allow-empty");
    for (request.options) |option| try args.append(a, switch (option) {
        .bypassHooks => "--no-verify",
        .signedOffBy => "--signoff",
    });
    _ = try work.run.out(args.items);
}

/// Takes back the last commit: its changes are changes of the working tree again.
pub fn resetSoft(work: *Work) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "reset", "--quiet", "--soft", "HEAD~1" });
}

// ---- discarding ----

/// Sets the index and the tracked files back to the last commit: nothing is
/// tracked on a branch without one.
pub fn resetHard(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    if (try hasHead(r)) {
        _ = try r.out(&.{ "reset", "--quiet", "--hard", "HEAD" });
    } else {
        _ = try r.out(&.{ "rm", "-r", "--cached", "--force", "--quiet", "--ignore-unmatch", "--", "." });
    }
}

/// Deletes the files git doesn't track: the one at `path`, or all of them.
pub fn clean(work: *Work, path: ?[]const u8) !void {
    try work.inSubject();
    if (path) |file| {
        _ = try work.run.out(&.{ literal, "clean", "--force", "-d", "--quiet", "--", file });
    } else {
        _ = try work.run.out(&.{ "clean", "--force", "-d", "--quiet" });
    }
}

/// The file at `path` as the last commit has it.
pub fn restoreFile(work: *Work, path: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ literal, "checkout", "--quiet", "HEAD", "--", path });
}

// ---- files ----

/// Writes the file `request.path` of the working tree.
pub fn writeFile(work: *Work, request: t.FileText) !void {
    try work.inSubject();
    const path = try std.fs.path.join(work.arena, &.{ work.repository.?, request.path });
    Io.Dir.cwd().writeFile(work.io, .{ .sub_path = path, .data = request.text }) catch |e|
        return work.run.fail("{s} can't be written: {t}", .{ request.path, e });
}

/// Adds the line `request.line` at the end of the file `request.path` of the working tree.
pub fn appendLine(work: *Work, request: t.FileLine) !void {
    try work.inSubject();
    const cwd = Io.Dir.cwd();
    const path = try std.fs.path.join(work.arena, &.{ work.repository.?, request.path });
    const old = cwd.readFileAlloc(work.io, path, work.arena, .limited(16 * 1024 * 1024)) catch |e| switch (e) {
        error.FileNotFound => "",
        else => return work.run.fail("{s} can't be read: {t}", .{ request.path, e }),
    };
    const gap = if (old.len != 0 and old[old.len - 1] != '\n') "\n" else "";
    const text = try std.mem.concat(work.arena, u8, &.{ old, gap, request.line, "\n" });
    cwd.writeFile(work.io, .{ .sub_path = path, .data = text }) catch |e|
        return work.run.fail("{s} can't be written: {t}", .{ request.path, e });
}
