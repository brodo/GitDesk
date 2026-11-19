//! The watcher of changes from outside on real working trees: a run of the source
//! `Folder.Watch`, as the host runs it, against files written and git commands run in a
//! temporary folder (docs/adr/0157-the-watcher-and-the-tick-are-sources.md,
//! docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md). The run
//! starts the task once per change; a start while a read runs makes the task run once more
//! (docs/adr/0198-a-task-asked-for-while-it-runs-runs-once-more-where-it-says-so.md).
//!
//! The test holds the run: it reads what the run starts, and turns it off. A start is waited
//! for until it comes, with a limit that only a failing test reaches; that nothing is started is
//! seen by a wait that ends at its limit. A run is known to watch once a change started the task,
//! which a status read then covers.

const std = @import("std");
const Io = std.Io;
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const Run = sandbox.Host.Run;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// How long a start takes at most to come, in a test that passes.
const at_most: Io.Duration = .fromSeconds(10);
/// How long a wait goes on in which nothing is to be started: longer than a change takes to
/// settle.
const a_while: Io.Duration = .fromMilliseconds(1500);
/// How long the events of a change take to reach the run.
const delivered: Io.Duration = .fromMilliseconds(500);
/// How often a test looks at what the run started.
const look: Io.Duration = .fromMilliseconds(20);

/// A run of `Folder.Watch` on a working tree, on a thread of its own as the host runs it.
const Watching = struct {
    s: *Sandbox,
    arena: std.heap.ArenaAllocator,
    run: Run,
    /// How many times the run started `ReadChanges`.
    starts: std.atomic.Value(u32) = .init(0),
    /// The run posted something else.
    wrong: std.atomic.Value(bool) = .init(false),
    /// The error the run ended with.
    ended: ?anyerror = null,
    future: Io.Future(void) = undefined,
    stopped: bool = false,

    /// Turns a run on for the working tree `tree`.
    fn start(s: *Sandbox, tree: []const u8) !*Watching {
        const gpa = std.testing.allocator;
        const w = try gpa.create(Watching);
        errdefer gpa.destroy(w);
        w.* = .{ .s = s, .arena = .init(gpa), .run = undefined };
        w.run = .{
            .id = 1,
            .source = .@"Folder.Watch",
            .request = .{ .@"Folder.Watch" = .{ .path = tree } },
            .arena = w.arena.allocator(),
            .io = s.io,
            .poster = .{ .ptr = w, .post = posted },
        };
        w.future = try s.io.concurrent(go, .{w});
        return w;
    }

    fn go(w: *Watching) void {
        w.s.executors.watcher.run(&w.run, w.run.request.@"Folder.Watch") catch |e| {
            w.ended = e;
        };
    }

    /// What the run posts, numbered as a host numbers its messages: the count of what it posted.
    fn posted(ptr: ?*anyopaque, _: *Run, what: Run.Posted) u64 {
        const w: *Watching = @ptrCast(@alignCast(ptr.?));
        switch (what) {
            .task => |task| if (task == .ReadChanges) {
                return w.starts.fetchAdd(1, .seq_cst) + 1;
            },
            .notification => {},
        }
        w.wrong.store(true, .seq_cst);
        return w.starts.load(.seq_cst) + 1;
    }

    /// Turns the run off, as the host does when another working tree opens, and waits until its
    /// runner returned.
    fn off(w: *Watching) void {
        if (w.stopped) return;
        w.stopped = true;
        w.run.off.set(w.s.io);
        w.future.await(w.s.io);
    }

    fn destroy(w: *Watching) void {
        w.off();
        w.arena.deinit();
        std.testing.allocator.destroy(w);
    }

    /// Whether the run started the task `n` times in all, or more, within `limit`.
    fn startedBy(w: *Watching, n: u32, limit: Io.Duration) !bool {
        defer expect(!w.wrong.load(.seq_cst)) catch @panic("the run posted what its source doesn't");
        var waited: i96 = 0;
        while (w.starts.load(.seq_cst) < n) : (waited += look.nanoseconds) {
            if (waited >= limit.nanoseconds) return false;
            try w.s.io.sleep(look, .awake);
        }
        return true;
    }

    /// The run watches: the file `file` of the sandbox is written until the run starts the task,
    /// and a status read covers the change.
    fn watches(w: *Watching, tree: []const u8, file: []const u8) !void {
        const before = w.starts.load(.seq_cst);
        var waited: i96 = 0;
        while (!try w.startedBy(before + 1, delivered)) : (waited += delivered.nanoseconds) {
            if (waited >= at_most.nanoseconds) return error.TestRunNotWatching;
            try w.s.write(file, "written\n");
        }
        _ = try w.s.status(tree);
    }
};

fn message(summary: []const u8) sandbox.t.CommitMessage {
    return .{ .summary = summary, .description = "", .amend = false, .allowEmpty = false, .options = &.{} };
}

/// A time long before a test runs, in seconds.
const long_ago = 1_700_000_000;

/// A clone `work` of a remote it pushed its commit to and fetched from, and a linked worktree
/// `side` of it that fetched too: a fetch then brings nothing new. Their `FETCH_HEAD`s are dated
/// `long_ago`.
fn fetched(s: *Sandbox) !void {
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    _ = try s.git("", &.{ "clone", "--quiet", try s.path("origin.git"), "work" });
    try s.identify("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "push", "--quiet", "origin", "main" });
    _ = try s.git("work", &.{ "worktree", "add", "--quiet", "-b", "side", try s.path("side") });
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    _ = try s.git("side", &.{ "fetch", "--quiet", "origin" });
    const then: Io.Timestamp = .fromNanoseconds(long_ago * std.time.ns_per_s);
    for ([_][]const u8{ "work/.git/FETCH_HEAD", "work/.git/worktrees/side/FETCH_HEAD" }) |file| {
        try Io.Dir.cwd().setTimestamps(s.io, try s.path(file), .{ .modify_timestamp = .{ .new = then } });
    }
}

/// The format of `git for-each-ref` that names each reference and its commit.
const every_ref = "--format=%(refname) %(objectname)";

fn lastFetched(s: *Sandbox, tree: []const u8) !i64 {
    return (try s.status(try s.path(tree))).lastFetched.?;
}

test "a fetch that brings nothing new writes FETCH_HEAD, in the main worktree and in a linked one" {
    const s = try Sandbox.create();
    defer s.destroy();
    try fetched(s);
    try expectEqual(long_ago, try lastFetched(s, "work"));
    try expectEqual(long_ago, try lastFetched(s, "side"));
    const refs = try s.git("work", &.{ "for-each-ref", every_ref });

    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    try expect(try lastFetched(s, "work") > long_ago);
    try expectEqual(long_ago, try lastFetched(s, "side"));
    _ = try s.git("side", &.{ "fetch", "--quiet", "origin" });
    try expect(try lastFetched(s, "side") > long_ago);
    // Neither changed a reference.
    try std.testing.expectEqualStrings(refs, try s.git("work", &.{ "for-each-ref", every_ref }));
}

test "a fetch from outside that brings nothing new starts the task, and the status has its time" {
    const s = try Sandbox.create();
    defer s.destroy();
    try fetched(s);
    const repo = try s.path("work");
    const w = try Watching.start(s, repo);
    defer w.destroy();
    try w.watches(repo, "work/a.txt");
    try expectEqual(long_ago, try lastFetched(s, "work"));

    const before = w.starts.load(.seq_cst);
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    try expect(try w.startedBy(before + 1, at_most));
    try expect(try lastFetched(s, "work") > long_ago);
    try expect(!try w.startedBy(w.starts.load(.seq_cst) + 1, a_while));
}

test "a fetch in another worktree starts nothing, and one in a linked worktree starts the task for it" {
    const s = try Sandbox.create();
    defer s.destroy();
    try fetched(s);
    {
        // The main worktree is open: the linked one's FETCH_HEAD is in its git folder.
        const repo = try s.path("work");
        const w = try Watching.start(s, repo);
        defer w.destroy();
        try w.watches(repo, "work/a.txt");
        _ = try s.git("side", &.{ "fetch", "--quiet", "origin" });
        try expect(!try w.startedBy(w.starts.load(.seq_cst) + 1, a_while));
    }
    {
        // The linked one is open: its FETCH_HEAD is in the git folder the worktrees share.
        const side = try s.path("side");
        const w = try Watching.start(s, side);
        defer w.destroy();
        try w.watches(side, "side/a.txt");
        const before = w.starts.load(.seq_cst);
        _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
        try expect(!try w.startedBy(before + 1, a_while));
        _ = try s.git("side", &.{ "fetch", "--quiet", "origin" });
        try expect(try w.startedBy(before + 1, at_most));
    }
}

test "a change from outside starts the task once it settled, and a status read covers it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    const w = try Watching.start(s, repo);
    defer w.destroy();
    try w.watches(repo, "watched/notes.txt");
    // Covered: nothing is started again.
    try expect(!try w.startedBy(w.starts.load(.seq_cst) + 1, a_while));

    // A commit in a terminal, read after it.
    const before = w.starts.load(.seq_cst);
    _ = try s.git("watched", &.{ "commit", "--quiet", "-am", "Change notes" });
    try expect(try w.startedBy(before + 1, at_most));
    _ = try s.status(repo);
    try expect(!try w.startedBy(before + 2, a_while));
}

test "a change starts the task once, uncovered as it stays, and the next change starts it again" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    const w = try Watching.start(s, repo);
    defer w.destroy();
    try w.watches(repo, "watched/notes.txt");

    // No status read covers it: the start is the core's, which reads it.
    const before = w.starts.load(.seq_cst);
    try s.write("watched/notes.txt", "two\n");
    try expect(try w.startedBy(before + 1, at_most));
    try expect(!try w.startedBy(before + 2, a_while));
    // An event after that start is a change of its own.
    try s.write("watched/notes.txt", "three\n");
    try expect(try w.startedBy(before + 2, at_most));
    try expect(!try w.startedBy(before + 3, a_while));
    // A read that began after it covers it.
    _ = try s.status(repo);
    try expect(!try w.startedBy(w.starts.load(.seq_cst) + 1, a_while));
}

test "a file written while ReadChanges reads is read by the call that runs once more" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    const w = try Watching.start(s, repo);
    defer w.destroy();
    try w.watches(repo, "watched/notes.txt");
    _ = try s.status(repo);
    try s.io.sleep(delivered, .awake);
    _ = try s.status(repo);

    // A read of `ReadChanges` begins, and the file is written while it reads: that read may
    // have read the file before.
    const before = w.starts.load(.seq_cst);
    s.executors.watcher.reading(s.io, repo);
    try s.write("watched/notes.txt", "two\n");
    // The run starts the task once, which the core takes while the read runs: it marks the call.
    try expect(try w.startedBy(before + 1, at_most));
    try expect(!try w.startedBy(before + 2, a_while));
    // The read ends, and the call that runs once more reads the status: the file is changed.
    const after = try s.status(repo);
    try expectEqual(1, after.changes.len);
    try std.testing.expectEqualStrings("notes.txt", after.changes[0].path);
    // That read covers the change: nothing is started again.
    try expect(!try w.startedBy(before + 2, a_while));
}

test "what git writes beside a change starts nothing, and GitDesk's commands read after them are covered" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    const w = try Watching.start(s, repo);
    defer w.destroy();
    try w.watches(repo, "watched/notes.txt");

    // A lock git takes and gives back, and an object it writes.
    const before = w.starts.load(.seq_cst);
    try s.write("watched/.git/index.lock", "");
    try s.remove("watched/.git/index.lock");
    try s.write("watched/.git/objects/ff/0000000000000000000000000000000000000", "");
    try expect(!try w.startedBy(before + 1, a_while));

    // A commit as GitDesk makes it: its commands, then the status read after them. What reached
    // the run after that read began costs a read more, which covers it: nothing is started then.
    try s.write("watched/notes.txt", "two\n");
    _ = try s.call(.@"Git.ResetIndex", repo, .{});
    _ = try s.call(.@"Git.Add", repo, .{ .paths = &.{"notes.txt"} });
    _ = try s.call(.@"Git.Commit", repo, message("Change notes"));
    _ = try s.status(repo);
    try s.io.sleep(delivered, .awake);
    _ = try s.status(repo);
    try expect(!try w.startedBy(w.starts.load(.seq_cst) + 1, a_while));
}

test "a run turned off for another working tree starts nothing, and the run of that one watches it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const first = try s.init("first");
    try s.commitFile("first", "a.txt", "a\n", "Add a");
    const second = try s.init("second");
    try s.commitFile("second", "b.txt", "b\n", "Add b");

    const left = try Watching.start(s, first);
    defer left.destroy();
    try left.watches(first, "first/a.txt");
    // The second opens: the run of the first is turned off, and one of the second turned on.
    const opened = try Watching.start(s, second);
    defer opened.destroy();
    left.off();
    try expectEqual(null, left.ended);
    const told = left.starts.load(.seq_cst);
    try opened.watches(second, "second/b.txt");

    // A change of the first is the run's that is off: it reports nothing late.
    try s.write("first/a.txt", "changed\n");
    try expect(!try opened.startedBy(opened.starts.load(.seq_cst) + 1, a_while));
    try expectEqual(told, left.starts.load(.seq_cst));
    // Nor does a post of it once it is off reach anyone.
    // Nothing is sent, so the start has no number.
    try expectEqual(0, left.run.start(.ReadChanges));
    try expectEqual(told, left.starts.load(.seq_cst));
}

test "a linked worktree is told of a branch its repository makes" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("main");
    try s.commitFile("main", "a.txt", "a\n", "Add a");
    const linked = try s.path("linked");
    _ = try s.git("main", &.{ "worktree", "add", "--quiet", "--detach", linked });
    const w = try Watching.start(s, linked);
    defer w.destroy();
    try w.watches(linked, "linked/a.txt");
    // The branches are in the git folder the worktrees share, outside the linked one.
    const before = w.starts.load(.seq_cst);
    _ = try s.git("main", &.{ "branch", "side" });
    try expect(try w.startedBy(before + 1, at_most));
}

test "a run on a folder that is no working tree ends with why" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.write("plain/a.txt", "a\n");
    const w = try Watching.start(s, try s.path("plain"));
    defer w.destroy();
    w.future.await(s.io);
    w.stopped = true;
    try expectEqual(error.OpFailed, w.ended.?);
    try expectEqual(.@"Git.Failed", w.run.failure.?.name);
    try expectEqual(0, w.starts.load(.seq_cst));
}
