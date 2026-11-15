//! The executors of the working tree and of commits: the diff of a file,
//! committing, discarding, ignoring, undoing a commit and the pages of the
//! history. Each runs in the turn of its repository and ends with a fresh
//! status snapshot.

const std = @import("std");
const Io = std.Io;
const executors = @import("executors.zig");
const git = @import("git.zig");
const status_of = @import("status.zig");
const Work = executors.Work;
const t = executors.t;

/// Paths are taken as they are, not as patterns.
const literal = "--literal-pathspecs";

// ---- diffs ----

/// How much of a diff is read. A diff that is longer is capped: it is
/// reported as one that can't be expanded.
pub const diff_cap = 4 * 1024 * 1024;

/// The lines of context around a change, and around one that was expanded.
const context = "-U3";
const more_context = "-U20";
const whole_file = "-U1000000";

/// What a patch holds, as far as a result says it.
pub const Patch = struct {
    hunks: u32 = 0,
    /// A file git shows no lines of.
    binary: bool = false,
    /// The file was added or deleted: the patch holds all of it.
    whole: bool = false,
};

/// Reads the headers of a patch `git diff` wrote.
pub fn summarize(text: []const u8) Patch {
    var read: Patch = .{};
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (starts(line, "@@ ")) {
            read.hunks += 1;
        } else if (starts(line, "Binary files ") or starts(line, "GIT binary patch")) {
            read.binary = true;
        } else if (starts(line, "new file mode ") or starts(line, "deleted file mode ")) {
            read.whole = true;
        }
    }
    return read;
}

fn starts(line: []const u8, prefix: []const u8) bool {
    return std.mem.startsWith(u8, line, prefix);
}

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

/// Loads the diff the request names. The result says which file it is of
/// and whether more context can be asked for; the lines of a diff have no
/// type in the machine yet, so they are read, measured and dropped.
pub fn loadDiff(work: *Work, request: t.DiffRequest) !t.DiffResult {
    try work.enterSubject();
    const r = &work.run;
    const whole = request.wholeFile orelse false;
    const kind = if (request.kind == .expand) request.of orelse .working else request.kind;
    const lines = if (request.kind != .expand) context else if (whole) whole_file else more_context;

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

    const can_expand = can: {
        const output = r.execLimited(args.items, diff_cap) catch |e| switch (e) {
            error.OutputTooLong => break :can false,
            else => |other| return other,
        };
        if (output.code != 0 and !(differs_from_nothing and output.code == 1)) return r.failed(args.items, output);
        const read = summarize(output.stdout);
        break :can read.hunks != 0 and !read.binary and !read.whole and !whole;
    };
    return .{
        .diff = .{ .path = request.path, .canExpand = can_expand },
        .status = try work.freshStatus(),
    };
}

/// Whether the branch has a commit.
fn hasHead(r: *git.Run) !bool {
    return r.succeeds(&.{ "rev-parse", "--verify", "--quiet", "HEAD^{commit}" });
}

// ---- commits ----

/// Commits the files of `request.paths`, and nothing else that is changed:
/// the index is set back to the last commit and the files are added to it.
/// While a merge, rebase or cherry-pick waits, the index holds its result
/// and is kept.
pub fn commit(work: *Work, request: t.CommitRequest, amend: bool) !t.StatusResult {
    try work.enterSubject();
    const r = &work.run;
    const a = work.arena;
    if (try status_of.operation(r) == null) {
        if (try hasHead(r)) {
            _ = try r.out(&.{ "reset", "--quiet", "--", "." });
        } else {
            _ = try r.out(&.{ "rm", "-r", "--cached", "--quiet", "--ignore-unmatch", "--", "." });
        }
    }
    if (request.paths.len != 0) {
        var add: std.ArrayList([]const u8) = .empty;
        try add.appendSlice(a, &.{ literal, "add", "--all", "--" });
        try add.appendSlice(a, request.paths);
        _ = try r.out(add.items);
    }
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "commit", "--quiet", "-m", request.summary });
    if (request.description.len != 0) try args.appendSlice(a, &.{ "-m", request.description });
    if (amend) try args.append(a, "--amend");
    if (request.allowEmpty) try args.append(a, "--allow-empty");
    for (request.options) |option| try args.append(a, switch (option) {
        .bypassHooks => "--no-verify",
        .signedOffBy => "--signoff",
    });
    _ = try r.out(args.items);
    return .{ .status = try work.freshStatus() };
}

/// Takes back the last commit: its changes are changes of the working tree
/// again. The message is the summary of the commit, for the commit form.
pub fn undoCommit(work: *Work) !t.UndoCommitResult {
    try work.enterSubject();
    const r = &work.run;
    if (!try r.succeeds(&.{ "rev-parse", "--verify", "--quiet", "HEAD~1^{commit}" }))
        return r.fail("there is no commit to undo", .{});
    const message = try r.line(&.{ "log", "-1", "--format=%s", "HEAD" });
    _ = try r.out(&.{ "reset", "--quiet", "--soft", "HEAD~1" });
    return .{ .status = try work.freshStatus(), .message = message };
}

// ---- discarding and ignoring ----

/// Throws changes away for good: all of them, or those of one file.
pub fn discard(work: *Work, request: t.DiscardRequest) !t.StatusResult {
    try work.enterSubject();
    const r = &work.run;
    const head = try hasHead(r);
    switch (request.scope) {
        .all => {
            if (head) {
                _ = try r.out(&.{ "reset", "--quiet", "--hard", "HEAD" });
            } else {
                _ = try r.out(&.{ "rm", "-r", "--cached", "--force", "--quiet", "--ignore-unmatch", "--", "." });
            }
            _ = try r.out(&.{ "clean", "--force", "-d", "--quiet" });
        },
        .file => {
            const path = request.path orelse return r.fail("no file is named", .{});
            // The file leaves the index as the last commit has it; then the working tree follows.
            const committed = head and try r.succeeds(&.{
                "cat-file", "-e", try work.arena.print("HEAD:{s}", .{path}),
            });
            if (head) {
                _ = try r.out(&.{ literal, "reset", "--quiet", "--", path });
            } else {
                _ = try r.out(&.{ literal, "rm", "--cached", "--force", "--quiet", "--ignore-unmatch", "--", path });
            }
            if (committed) {
                _ = try r.out(&.{ literal, "checkout", "--quiet", "HEAD", "--", path });
            } else {
                _ = try r.out(&.{ literal, "clean", "--force", "-d", "--quiet", "--", path });
            }
        },
        .lines, .hunk => return r.fail("discarding single lines of a file is not implemented", .{}),
    }
    return .{ .status = try work.freshStatus() };
}

/// Adds the line `request.pattern` to the `.gitignore` at the top of the working tree.
pub fn ignore(work: *Work, request: t.IgnoreRequest) !t.StatusResult {
    try work.enterSubject();
    const r = &work.run;
    const cwd = Io.Dir.cwd();
    const path = try std.fs.path.join(work.arena, &.{ work.repository.?, ".gitignore" });
    const old = cwd.readFileAlloc(work.io, path, work.arena, .limited(16 * 1024 * 1024)) catch |e| switch (e) {
        error.FileNotFound => "",
        else => return r.fail(".gitignore can't be read: {t}", .{e}),
    };
    const gap = if (old.len != 0 and old[old.len - 1] != '\n') "\n" else "";
    const text = try std.mem.concat(work.arena, u8, &.{ old, gap, request.pattern, "\n" });
    cwd.writeFile(work.io, .{ .sub_path = path, .data = text }) catch |e|
        return r.fail(".gitignore can't be written: {t}", .{e});
    return .{ .status = try work.freshStatus() };
}

// ---- history ----

/// A page of the commits of the current branch, with the status it was read with.
pub fn loadHistory(work: *Work, request: t.HistoryPage) !t.HistoryResult {
    try work.enterSubject();
    const snapshot = try work.snapshot();
    return .{
        .commits = try snapshot.history.page(&work.run, request.offset, request.limit),
        .total = snapshot.history.total,
        .status = snapshot.status,
    };
}

// ---- tests ----

test "the headers of a patch say how many hunks it has and whether it holds the whole file" {
    const expectEqual = std.testing.expectEqual;
    const modified = summarize(
        \\diff --git a/a.txt b/a.txt
        \\index 1..2 100644
        \\--- a/a.txt
        \\+++ b/a.txt
        \\@@ -1,3 +1,3 @@
        \\ one
        \\-two
        \\+2
        \\@@ -10,2 +10,3 @@
        \\+ten
        \\
    );
    try expectEqual(.{ 2, false, false }, .{ modified.hunks, modified.binary, modified.whole });
    const added = summarize("diff --git a/n b/n\nnew file mode 100644\n--- /dev/null\n+++ b/n\n@@ -0,0 +1 @@\n+x\n");
    try expectEqual(.{ 1, false, true }, .{ added.hunks, added.binary, added.whole });
    const binary = summarize("diff --git a/i.png b/i.png\nBinary files a/i.png and b/i.png differ\n");
    try expectEqual(.{ 0, true, false }, .{ binary.hunks, binary.binary, binary.whole });
    try expectEqual(0, summarize("").hunks);
}
