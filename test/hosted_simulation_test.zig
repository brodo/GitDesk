//! Random sessions of GitDesk through `uim.Host`, with the fake git as the executor of every
//! effect (docs/architecture-simulation.md; docs/adr/index.md#0201): the generic invariants and
//! GitDesk's after every event. Each seed runs on a scheduler of the simulator's, where the
//! host's tasks take an order the seed gives and the seed is the failure, and a share of them on
//! the host's threads as well, in the orders the threads take
//! (docs/adr/0241-a-session-through-the-host-runs-on-a-scheduler-the-simulator-controls.md). A
//! violation prints the session's history, and what its replay finds.

const std = @import("std");
const uim = @import("uim");
const world = @import("gitdesk_world.zig");
const S = world.S;
const Scheduled = uim.sim.Scheduled;

/// The seeds of the sessions, 1 to `sessions`, and how many messages each chooses before it
/// sends a quit of its own. A session chooses `app.quit` once in `quit_weight` sends of an action
/// (docs/adr/index.md#0202): it runs a few hundred
/// messages, and some reach their budget.
const sessions = 128;
const budget = 400;

/// One seed in this many runs on real threads as well, 16 of the 128: what only real threads
/// show is a data race, under the thread sanitizer, and that the host's locks hold as a shell
/// uses them, which needs no seed of its own. A build that has no scheduler, as one with the
/// thread sanitizer, runs every seed on real threads.
const on_threads_one_in = if (Scheduled.supported) 8 else 1;

/// The first seeds run twice on the scheduler: the fake git and the app core take the same
/// course for a seed, as the library's test machines do.
const twice = 8;

/// As the exploration does, without a stack trace for each allocation.
fn allocator() std.heap.SafeAllocator {
    return .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
}

/// Prints the violation and what its history replays to.
fn report(gpa: std.mem.Allocator, maker: *const world.Maker, found: S.HostedViolation) !void {
    std.debug.print("{f}\n", .{found});
    const again = try S.replayHosted(gpa, maker, found.history);
    defer if (again) |v| v.deinit();
    std.debug.print("replayed: {s}\n", .{if (again) |v| v.problem else "no violation"});
}

test "sessions through the host on a scheduler keep GitDesk's invariants, a seed the same course twice" {
    if (!Scheduled.supported) return error.SkipZigTest;
    var safe = allocator();
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("a session through the host leaked");
    const gpa = safe.allocator();
    const maker: world.Maker = .{};
    for (1..sessions + 1) |seed| {
        const course = try S.courseScheduled(gpa, &maker, seed, budget);
        if (seed <= twice) {
            const again = try S.courseScheduled(gpa, &maker, seed, budget);
            defer again.deinit();
            if (!course.eql(&again)) {
                defer course.deinit();
                std.debug.print("seed {d} took another course the second time\n", .{seed});
                return error.TestUnexpectedResult;
            }
        }
        const found = course.violation() orelse continue;
        defer found.deinit();
        try report(gpa, &maker, found);
        return error.TestUnexpectedViolation;
    }
}

test "sessions through the host on its threads keep GitDesk's invariants" {
    var safe = allocator();
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("a session through the host leaked");
    const gpa = safe.allocator();
    const maker: world.Maker = .{};
    for (1..sessions + 1) |seed| {
        if (seed % on_threads_one_in != 0) continue;
        const found = try S.simulateHosted(gpa, std.testing.io, &maker, seed, budget) orelse continue;
        defer found.deinit();
        try report(gpa, &maker, found);
        return error.TestUnexpectedViolation;
    }
}
