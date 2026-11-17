//! The watcher of changes from outside on real working trees: the executor of
//! `Folder.Watch` against files written and git commands run in a temporary
//! folder (docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md).
//!
//! A change is waited for until it is reported, with a limit that only a
//! failing test reaches. That nothing is reported is seen by a wait that ends
//! at its limit; a change is waited for a moment before the status is read
//! after it, so that its events reached the watcher first.

const std = @import("std");
const Io = std.Io;
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const Host = sandbox.Host;
const t = sandbox.t;
const expectEqual = std.testing.expectEqual;

const WatchJob = Host.TestJob(.@"Folder.Watch");

/// How long a change takes at most to be reported, in a test that passes.
const at_most: Io.Duration = .fromSeconds(10);
/// How long a wait goes on in which nothing is to be reported.
const a_while: Io.Duration = .fromMilliseconds(1500);
/// How long the events of a change take to reach the watcher.
const delivered: Io.Duration = .fromMilliseconds(500);

/// What `Folder.Watch` for `repository` saw, or null if nothing ended it within `limit`. The job
/// has an arena of its own, so the test may go on while it waits.
fn watch(s: *Sandbox, repository: []const u8, limit: Io.Duration) !?t.Watched {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const job = WatchJob.create(arena.allocator(), s.io, {}, .{ .repository = repository });
    return run(s, job, limit);
}

fn run(s: *Sandbox, job: *WatchJob, limit: Io.Duration) !?t.Watched {
    const executor = try s.executor(.@"Folder.Watch");
    var timer = try s.io.concurrent(cancelAfter, .{ s.io, job, executor, limit });
    defer timer.cancel(s.io);
    return job.run(executor) catch {
        if (job.job.failure.?.name == .Cancelled) return null;
        std.debug.print("Folder.Watch failed: {s}\n", .{job.job.failure.?.cause});
        return error.WatchFailed;
    };
}

fn cancelAfter(io: Io, job: *WatchJob, executor: Host.Executor, limit: Io.Duration) void {
    io.sleep(limit, .awake) catch return;
    job.cancel(executor);
}

fn message(summary: []const u8) t.CommitMessage {
    return .{ .summary = summary, .description = "", .amend = false, .allowEmpty = false, .options = &.{} };
}

test "a file changed from outside is reported once its status was read before" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    // The watcher watches the working tree whose status was read last.
    _ = try s.status(repo);
    try s.write("watched/notes.txt", "two\n");
    try expectEqual(t.Watched{ .seen = .changed }, (try watch(s, repo, at_most)).?);
    // It was told: the next wait waits for the next change, a commit in a terminal.
    try expectEqual(null, try watch(s, repo, a_while));
    _ = try s.git("watched", &.{ "commit", "--quiet", "-am", "Change notes" });
    try expectEqual(t.Watched{ .seen = .changed }, (try watch(s, repo, at_most)).?);
}

test "a change a status read began after is not reported, nor what git writes beside a change" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("watched");
    try s.commitFile("watched", "notes.txt", "one\n", "Add notes");
    _ = try s.status(repo);
    // A commit as GitDesk makes it: its commands, then the status read after them.
    try s.write("watched/notes.txt", "two\n");
    _ = try s.call(.@"Git.ResetIndex", repo, .{});
    _ = try s.call(.@"Git.Add", repo, .{ .paths = &.{"notes.txt"} });
    _ = try s.call(.@"Git.Commit", repo, message("Change notes"));
    try s.io.sleep(delivered, .awake);
    _ = try s.status(repo);
    try expectEqual(null, try watch(s, repo, a_while));
    // A lock git takes and gives back, an object it writes, and what a fetch noted.
    try s.write("watched/.git/index.lock", "");
    try s.remove("watched/.git/index.lock");
    try s.write("watched/.git/objects/ff/0000000000000000000000000000000000000", "");
    try s.write("watched/.git/FETCH_HEAD", "");
    try expectEqual(null, try watch(s, repo, a_while));
}

test "a wait ends when the status of another working tree is read" {
    const s = try Sandbox.create();
    defer s.destroy();
    const first = try s.init("first");
    try s.commitFile("first", "a.txt", "a\n", "Add a");
    const second = try s.init("second");
    try s.commitFile("second", "b.txt", "b\n", "Add b");
    _ = try s.status(first);

    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const job = WatchJob.create(arena.allocator(), s.io, {}, .{ .repository = first });
    var waiting = try s.io.concurrent(run, .{ s, job, at_most });
    // The wait has begun on the first: the read of the second moves the watcher there.
    try s.io.sleep(delivered, .awake);
    _ = try s.status(second);
    try expectEqual(t.Watched{ .seen = .moved }, (try waiting.await(s.io)).?);
    // A change of the first is not the second's.
    try s.write("first/a.txt", "changed\n");
    try expectEqual(null, try watch(s, second, a_while));
}

test "a linked worktree is told of a branch its repository makes" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("main");
    try s.commitFile("main", "a.txt", "a\n", "Add a");
    const linked = try s.path("linked");
    _ = try s.git("main", &.{ "worktree", "add", "--quiet", "--detach", linked });
    _ = try s.status(linked);
    // The branches are in the git folder the worktrees share, outside the linked one.
    _ = try s.git("main", &.{ "branch", "side" });
    try expectEqual(t.Watched{ .seen = .changed }, (try watch(s, linked, at_most)).?);
}
