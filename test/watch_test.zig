//! The watcher of changes from outside on real working trees: a run of the source
//! `Folder.Watch`, as the host runs it, against files written and git commands run in a
//! temporary folder (docs/adr/index.md#0157,
//! docs/adr/index.md#0136). The run
//! starts the task once per change; a start while a read runs makes the task run once more
//! (docs/adr/index.md#0198).
//!
//! The test holds the run: it reads what the run starts, and turns it off. A start is waited
//! for until it comes, with a limit that only a failing test reaches; that nothing is started is
//! seen by a wait that ends at its limit. A run is known to watch once a change started the task,
//! which a status read then covers. As an event may reach the run late under load, as one of the
//! writes that found it watching, a start is held to what the run had seen as it made it: the
//! events of changes its watcher counted. A start for a change is one after the events seen before
//! it, and a wait for nothing holds against a start for the events a read covered or a start was
//! made for. A wait for nothing after what is no change, git's noise or a change of another
//! working tree, takes any start: one for an event after would be the noise's. It comes once the
//! run caught up with what the test wrote (`caughtUp`): a write seen after the others, as events
//! reach the run in their order, so no late event of the test's own is taken for the noise's. No
//! test waits for a time where it can wait for what the run saw.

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
    /// The working tree watched.
    tree: []const u8,
    /// How many times the run started `ReadChanges`.
    starts: std.atomic.Value(u32) = .init(0),
    /// The events of changes the run had seen as it made each of its first starts, by start.
    seen_at: [64]std.atomic.Value(u64) = @splat(.init(0)),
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
        w.* = .{ .s = s, .arena = .init(gpa), .run = undefined, .tree = tree };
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
                // The run posts from its one thread: what it saw is kept before the start is counted.
                const n = w.starts.load(.seq_cst);
                if (n < w.seen_at.len) w.seen_at[n].store(w.seen(), .seq_cst);
                w.starts.store(n + 1, .seq_cst);
                return n + 1;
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

    /// The events of changes the run saw so far, as the watcher counts them for its working tree.
    fn seen(w: *Watching) u64 {
        const watcher = &w.s.executors.watcher;
        watcher.mutex.lockUncancelable(w.s.io);
        defer watcher.mutex.unlock(w.s.io);
        for (watcher.watches.items) |watch| {
            if (std.mem.eql(u8, watch.tree, w.tree)) return watch.events.load(.seq_cst);
        }
        return 0;
    }

    /// The events the run had seen as it started the task within `limit` once it had seen more
    /// than `before`: for a change that reached it after it had seen `before`; null where no
    /// such start came. A start for an event before, which may reach it late under load, is not
    /// this one.
    fn startedFor(w: *Watching, before: u64, limit: Io.Duration) !?u64 {
        defer expect(!w.wrong.load(.seq_cst)) catch @panic("the run posted what its source doesn't");
        var checked: u32 = 0;
        var waited: i96 = 0;
        while (true) : (waited += look.nanoseconds) {
            const n = @min(w.starts.load(.seq_cst), w.seen_at.len);
            while (checked < n) : (checked += 1) {
                const seen_then = w.seen_at[checked].load(.seq_cst);
                if (seen_then > before) return seen_then;
            }
            if (waited >= limit.nanoseconds) return null;
            try w.s.io.sleep(look, .awake);
        }
    }

    /// The events the run had seen as it started the task for a change that reached it after it
    /// had seen `before`, which a test that passes waits for.
    fn startFor(w: *Watching, before: u64) !u64 {
        return try w.startedFor(before, at_most) orelse error.TestNothingStarted;
    }

    /// Whether the run started nothing within `limit` for what it had seen when it had seen
    /// `covered` events, which a read that began after them covers: a start that comes is for
    /// an event that reached it after them, which under load may be one of a change made
    /// before that reached it late.
    fn startsNothingFor(w: *Watching, covered: u64, limit: Io.Duration) !bool {
        defer expect(!w.wrong.load(.seq_cst)) catch @panic("the run posted what its source doesn't");
        var checked = w.starts.load(.seq_cst);
        var waited: i96 = 0;
        while (true) : (waited += look.nanoseconds) {
            const n = @min(w.starts.load(.seq_cst), w.seen_at.len);
            while (checked < n) : (checked += 1) {
                if (w.seen_at[checked].load(.seq_cst) <= covered) return false;
            }
            if (waited >= limit.nanoseconds) return true;
            try w.s.io.sleep(look, .awake);
        }
    }

    /// The run watches: the file `file` of the sandbox is written until the run starts the task,
    /// and a status read covers the change. Returns the events the run had seen as that read
    /// began, which it covers: a write that reaches the run late is one after them.
    fn watches(w: *Watching, tree: []const u8, file: []const u8) !u64 {
        const before = w.starts.load(.seq_cst);
        var waited: i96 = 0;
        while (!try w.startedBy(before + 1, delivered)) : (waited += delivered.nanoseconds) {
            if (waited >= at_most.nanoseconds) return error.TestRunNotWatching;
            try w.s.write(file, "written\n");
        }
        return w.read(tree);
    }

    /// Every event of what the test wrote before has reached the run, and a read covers it: the
    /// file `file` of the sandbox is written once more, and the run starts the task for it. The
    /// events of a folder reach the run in the order they came, so the run saw the earlier ones
    /// before that write: a wait for nothing after it takes no start for them. Returns the events
    /// the read covers.
    fn caughtUp(w: *Watching, tree: []const u8, file: []const u8) !u64 {
        const before = w.seen();
        try w.s.write(file, "caught up\n");
        _ = try w.startFor(before);
        return w.read(tree);
    }

    /// Waits until the run has seen `count` events in all, which a test that passes reaches.
    fn sees(w: *Watching, count: u64) !void {
        var waited: i96 = 0;
        while (w.seen() < count) : (waited += look.nanoseconds) {
            if (waited >= at_most.nanoseconds) return error.TestEventNotSeen;
            try w.s.io.sleep(look, .awake);
        }
    }

    /// Reads the status of the working tree `tree`, and returns the events the run had seen as
    /// the read began, which it covers.
    fn read(w: *Watching, tree: []const u8) !u64 {
        const covered = w.seen();
        _ = try w.s.status(tree);
        return covered;
    }
};

const message = sandbox.message;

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
    _ = try w.watches(repo, "work/a.txt");
    try expectEqual(long_ago, try lastFetched(s, "work"));

    // The fetch's start is the run's after it saw the fetch's change, and the read after it covers
    // what the run had seen by then.
    const before = w.seen();
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    _ = try w.startFor(before);
    const covered = w.seen();
    try expect(try lastFetched(s, "work") > long_ago);
    try expect(try w.startsNothingFor(covered, a_while));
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
        _ = try w.watches(repo, "work/a.txt");
        _ = try w.caughtUp(repo, "work/a.txt");
        _ = try s.git("side", &.{ "fetch", "--quiet", "origin" });
        try expect(!try w.startedBy(w.starts.load(.seq_cst) + 1, a_while));
    }
    {
        // The linked one is open: its FETCH_HEAD is in the git folder the worktrees share.
        const side = try s.path("side");
        const w = try Watching.start(s, side);
        defer w.destroy();
        _ = try w.watches(side, "side/a.txt");
        _ = try w.caughtUp(side, "side/a.txt");
        _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
        try expect(!try w.startedBy(w.starts.load(.seq_cst) + 1, a_while));
        const before = w.seen();
        _ = try s.git("side", &.{ "fetch", "--quiet", "origin" });
        _ = try w.startFor(before);
    }
}

test "a change from outside starts the task once it settled, and a status read covers it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    const w = try Watching.start(s, repo);
    defer w.destroy();
    // Covered: nothing is started again.
    try expect(try w.startsNothingFor(try w.watches(repo, "watched/notes.txt"), a_while));

    // A commit in a terminal, read after it. It is made whether or not `watches` had to write the
    // file to be heard: a start that came by itself leaves the working tree clean.
    const before = w.seen();
    _ = try s.git("watched", &.{ "commit", "--quiet", "--allow-empty", "-am", "Change notes" });
    _ = try w.startFor(before);
    try expect(try w.startsNothingFor(try w.read(repo), a_while));
}

test "a change starts the task once, uncovered as it stays, and the next change starts it again" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    const w = try Watching.start(s, repo);
    defer w.destroy();
    _ = try w.watches(repo, "watched/notes.txt");

    // No status read covers it: the start is the core's, which reads it. The run starts nothing
    // more for what it had seen then.
    const first = w.seen();
    try s.write("watched/notes.txt", "two\n");
    try expect(try w.startsNothingFor(try w.startFor(first), a_while));
    // An event after that start is a change of its own.
    const next = w.seen();
    try s.write("watched/notes.txt", "three\n");
    try expect(try w.startsNothingFor(try w.startFor(next), a_while));
    // A read that began after it covers it.
    try expect(try w.startsNothingFor(try w.read(repo), a_while));
}

test "a file written while ReadChanges reads is read by the call that runs once more" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    const w = try Watching.start(s, repo);
    defer w.destroy();
    _ = try w.watches(repo, "watched/notes.txt");
    _ = try w.caughtUp(repo, "watched/notes.txt");

    // A read of `ReadChanges` begins, and the file is written while it reads: that read may
    // have read the file before.
    const before = w.seen();
    s.executors.watcher.reading(s.io, repo);
    try s.write("watched/notes.txt", "two\n");
    // The run starts the task once, which the core takes while the read runs: it marks the call.
    try expect(try w.startsNothingFor(try w.startFor(before), a_while));
    // The read ends, and the call that runs once more reads the status: the file is changed.
    const covered = w.seen();
    const after = try s.status(repo);
    try expectEqual(1, after.changes.len);
    try std.testing.expectEqualStrings("notes.txt", after.changes[0].path);
    // That read covers the change: nothing is started again.
    try expect(try w.startsNothingFor(covered, a_while));
}

test "what git writes beside a change starts nothing, and GitDesk's commands read after them are covered" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    const w = try Watching.start(s, repo);
    defer w.destroy();
    _ = try w.watches(repo, "watched/notes.txt");
    _ = try w.caughtUp(repo, "watched/notes.txt");

    // A lock git takes and gives back, and an object it writes.
    const before = w.starts.load(.seq_cst);
    try s.write("watched/.git/index.lock", "");
    try s.remove("watched/.git/index.lock");
    try s.write("watched/.git/objects/ff/0000000000000000000000000000000000000", "");
    try expect(!try w.startedBy(before + 1, a_while));

    // A commit as GitDesk makes it: its commands, then the status read after them. What reached
    // the run after that read began costs a read more, which covers it once the run saw the
    // change: nothing is started then.
    const unseen = w.seen();
    try s.write("watched/notes.txt", "two\n");
    _ = try s.call(.@"Git.ResetIndex", repo, .{});
    _ = try s.call(.@"Git.Add", repo, .{ .paths = &.{"notes.txt"} });
    _ = try s.call(.@"Git.Commit", repo, message("Change notes"));
    _ = try s.status(repo);
    try w.sees(unseen + 1);
    try expect(try w.startsNothingFor(try w.read(repo), a_while));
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
    _ = try left.watches(first, "first/a.txt");
    // The second opens: the run of the first is turned off, and one of the second turned on.
    const opened = try Watching.start(s, second);
    defer opened.destroy();
    left.off();
    try expectEqual(null, left.ended);
    const told = left.starts.load(.seq_cst);
    _ = try opened.watches(second, "second/b.txt");
    _ = try opened.caughtUp(second, "second/b.txt");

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
    _ = try w.watches(linked, "linked/a.txt");
    // The branches are in the git folder the worktrees share, outside the linked one.
    const before = w.seen();
    _ = try s.git("main", &.{ "branch", "side" });
    _ = try w.startFor(before);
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
