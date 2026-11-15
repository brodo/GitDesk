//! One queue per repository: git commands for one repository run one after
//! the other, and those of different repositories at the same time
//! (docs/adr/0042-executors-run-the-git-command-line.md). A piece of work
//! takes the turn of its repository, runs its commands and takes its status
//! snapshot, and gives the turn back. The snapshots of a repository are
//! numbered in the order of their turns.
//!
//! Beside its turn a repository keeps the environment of git in it, built
//! once when the queue meets the repository (docs/adr/0051-*.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const builtin = @import("builtin");
const Environ = std.process.Environ;
const Git = @import("git.zig").Git;

pub const Queues = struct {
    gpa: Allocator,
    /// What the environment of a repository is built from; null builds none.
    git: ?*const Git,
    /// Guards `repositories`.
    mutex: Io.Mutex = .init,
    /// By path. An entry lives as long as the queues.
    repositories: std.StringArrayHashMapUnmanaged(*Repository) = .empty,

    pub const Repository = struct {
        /// Held by the work whose turn it is.
        turn: Io.Mutex = .init,
        /// The number of the last status snapshot. Read and written during a turn.
        version: u64 = 0,
        /// How many pieces of work are in their turn: never more than one.
        active: std.atomic.Value(u32) = .init(0),
        /// The environment of git in the repository (`Git.confinedTo`): built
        /// before the entry is published, never changed after, so any piece of
        /// work reads it, in its turn or not. Null for queues without a `git`.
        env: ?Environ.Map = null,
    };

    /// A turn of a repository. It ends with `release`.
    pub const Turn = struct {
        repository: *Repository,

        /// The number of the next status snapshot of the repository.
        pub fn nextVersion(turn: Turn) u64 {
            turn.repository.version += 1;
            return turn.repository.version;
        }

        /// The environment of git in the repository, if the queues build one.
        pub fn environ(turn: Turn) ?*const Environ.Map {
            return if (turn.repository.env) |*env| env else null;
        }

        pub fn release(turn: Turn, io: Io) void {
            const active = turn.repository.active.fetchSub(1, .acq_rel);
            std.debug.assert(active == 1);
            turn.repository.turn.unlock(io);
        }
    };

    pub const AcquireError = Allocator.Error || Io.Cancelable;

    /// Queues whose repositories get an environment built from `git`'s;
    /// `git` must outlive them.
    pub fn init(gpa: Allocator, git: ?*const Git) Queues {
        return .{ .gpa = gpa, .git = git };
    }

    pub fn deinit(q: *Queues) void {
        for (q.repositories.keys(), q.repositories.values()) |path, repository| {
            q.gpa.free(path);
            if (repository.env) |*env| env.deinit();
            q.gpa.destroy(repository);
        }
        q.repositories.deinit(q.gpa);
        q.* = undefined;
    }

    /// Waits for the turn of the repository at `path`. `error.Canceled` if
    /// the work is cancelled while it waits.
    pub fn acquire(q: *Queues, io: Io, path: []const u8) AcquireError!Turn {
        const repository = try q.entry(io, path);
        try repository.turn.lock(io);
        const active = repository.active.fetchAdd(1, .acq_rel);
        std.debug.assert(active == 0);
        return .{ .repository = repository };
    }

    /// The environment of git in the repository at `path`, without its
    /// turn; null if the queues build none. It lives as long as the queues.
    pub fn environ(q: *Queues, io: Io, path: []const u8) AcquireError!?*const Environ.Map {
        const repository = try q.entry(io, path);
        return if (repository.env) |*env| env else null;
    }

    fn entry(q: *Queues, io: Io, path: []const u8) AcquireError!*Repository {
        try q.mutex.lock(io);
        defer q.mutex.unlock(io);
        if (q.repositories.get(path)) |known| return known;
        const key = try q.gpa.dupe(u8, path);
        errdefer q.gpa.free(key);
        const repository = try q.gpa.create(Repository);
        errdefer q.gpa.destroy(repository);
        repository.* = .{};
        if (q.git) |git| repository.env = try git.confinedTo(q.gpa, path);
        errdefer if (repository.env) |*env| env.deinit();
        try q.repositories.put(q.gpa, key, repository);
        return repository;
    }
};

// ---- tests ----

const Probe = struct {
    io: Io,
    queues: *Queues,
    /// How many workers are in a turn right now, and the most there ever were.
    inside: std.atomic.Value(u32) = .init(0),
    most: std.atomic.Value(u32) = .init(0),
    /// Set once two workers were in a turn at the same time.
    met: Io.Event = .unset,
    failed: std.atomic.Value(bool) = .init(false),

    const wait: Io.Timeout = .{ .duration = .{ .raw = .fromSeconds(20), .clock = .awake } };

    /// Takes the turn of `path`, stays for `stay` or until another worker
    /// is in a turn too, and leaves.
    fn work(p: *Probe, path: []const u8, stay: ?Io.Duration) void {
        const turn = p.queues.acquire(p.io, path) catch return p.failed.store(true, .release);
        defer turn.release(p.io);
        const now = p.inside.fetchAdd(1, .acq_rel) + 1;
        _ = p.most.fetchMax(now, .acq_rel);
        if (now > 1) p.met.set(p.io);
        if (stay) |time| {
            p.io.sleep(time, .awake) catch p.failed.store(true, .release);
        } else p.met.waitTimeout(p.io, wait) catch p.failed.store(true, .release);
        _ = p.inside.fetchSub(1, .acq_rel);
    }
};

test "the work of one repository runs one piece at a time" {
    const io = std.testing.io;
    var queues: Queues = .init(std.testing.allocator, null);
    defer queues.deinit();
    var probe: Probe = .{ .io = io, .queues = &queues };
    var group: Io.Group = .init;
    for (0..8) |_| try group.concurrent(io, Probe.work, .{ &probe, "/r/one", Io.Duration.fromMilliseconds(5) });
    try group.await(io);
    try std.testing.expect(!probe.failed.load(.acquire));
    try std.testing.expectEqual(1, probe.most.load(.acquire));
}

test "the work of two repositories runs at the same time" {
    const io = std.testing.io;
    var queues: Queues = .init(std.testing.allocator, null);
    defer queues.deinit();
    var probe: Probe = .{ .io = io, .queues = &queues };
    var group: Io.Group = .init;
    // Each stays in its turn until it has seen the other in its own: with one queue for both, neither would.
    try group.concurrent(io, Probe.work, .{ &probe, "/r/one", null });
    try group.concurrent(io, Probe.work, .{ &probe, "/r/two", null });
    try group.await(io);
    try std.testing.expect(!probe.failed.load(.acquire));
    try std.testing.expectEqual(2, probe.most.load(.acquire));
}

test "the snapshots of a repository are numbered per repository" {
    const io = std.testing.io;
    var queues: Queues = .init(std.testing.allocator, null);
    defer queues.deinit();
    const first = try queues.acquire(io, "/r/one");
    try std.testing.expectEqual(1, first.nextVersion());
    try std.testing.expectEqual(2, first.nextVersion());
    first.release(io);
    const other = try queues.acquire(io, "/r/two");
    try std.testing.expectEqual(1, other.nextVersion());
    other.release(io);
    const again = try queues.acquire(io, "/r/one");
    try std.testing.expectEqual(3, again.nextVersion());
    again.release(io);
}

test "a repository keeps the environment of git in it, built once" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var env: Environ.Map = .init(gpa);
    defer env.deinit();
    try env.put("PATH", "/bin");
    var git: Git = try .init(gpa, &env);
    defer git.deinit();
    var queues: Queues = .init(gpa, &git);
    defer queues.deinit();

    const first = try queues.acquire(io, "/r/one");
    const own = first.environ().?;
    first.release(io);
    try std.testing.expectEqualStrings("/r", own.get("GIT_CEILING_DIRECTORIES").?);
    try std.testing.expectEqualStrings("/bin", own.get("PATH").?);
    try std.testing.expectEqualStrings("0", own.get("GIT_TERMINAL_PROMPT").?);
    // The same map for every piece of work, in its turn or not.
    const again = try queues.acquire(io, "/r/one");
    try std.testing.expectEqual(own, again.environ().?);
    again.release(io);
    try std.testing.expectEqual(own, (try queues.environ(io, "/r/one")).?);
    try std.testing.expectEqualStrings("/s", (try queues.environ(io, "/s/two")).?.get("GIT_CEILING_DIRECTORIES").?);
}
