//! One queue per repository: git commands for one repository run one after
//! the other, and those of different repositories at the same time
//! (docs/adr/0042-executors-run-the-git-command-line.md). A piece of work
//! takes the turn of its repository, runs its commands and takes its status
//! snapshot, and gives the turn back. The snapshots of a repository are
//! numbered in the order of their turns.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

pub const Queues = struct {
    gpa: Allocator,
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
    };

    /// A turn of a repository. It ends with `release`.
    pub const Turn = struct {
        repository: *Repository,

        /// The number of the next status snapshot of the repository.
        pub fn nextVersion(turn: Turn) u64 {
            turn.repository.version += 1;
            return turn.repository.version;
        }

        pub fn release(turn: Turn, io: Io) void {
            const active = turn.repository.active.fetchSub(1, .acq_rel);
            std.debug.assert(active == 1);
            turn.repository.turn.unlock(io);
        }
    };

    pub const AcquireError = Allocator.Error || Io.Cancelable;

    pub fn init(gpa: Allocator) Queues {
        return .{ .gpa = gpa };
    }

    pub fn deinit(q: *Queues) void {
        for (q.repositories.keys(), q.repositories.values()) |path, repository| {
            q.gpa.free(path);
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

    fn entry(q: *Queues, io: Io, path: []const u8) AcquireError!*Repository {
        try q.mutex.lock(io);
        defer q.mutex.unlock(io);
        if (q.repositories.get(path)) |known| return known;
        const key = try q.gpa.dupe(u8, path);
        errdefer q.gpa.free(key);
        const repository = try q.gpa.create(Repository);
        errdefer q.gpa.destroy(repository);
        repository.* = .{};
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
    var queues: Queues = .init(std.testing.allocator);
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
    var queues: Queues = .init(std.testing.allocator);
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
    var queues: Queues = .init(std.testing.allocator);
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
