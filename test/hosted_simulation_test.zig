//! Random sessions of GitDesk through `uim.Host`, with the fake git as the executor of an effect,
//! or run by the session as the shell where a coin of the seed leaves the effect to it
//! (docs/architecture-simulation.md; docs/adr/index.md#0201): the generic invariants and
//! GitDesk's after every event. Each seed runs on a scheduler of the simulator's, where the
//! host's tasks take an order the seed gives and the seed is the failure, and a share of them on
//! the host's threads as well, in the orders the threads take
//! (docs/adr/0241-a-session-through-the-host-runs-on-a-scheduler-the-simulator-controls.md). A
//! violation prints the session's history, and what its replay finds. The sessions count the
//! points of the machine they reach, and the replay of a history counts the same
//! (docs/adr/0243-the-simulation-runs-through-the-host-alone.md); `zig build test -Dthin=N`
//! prints them by kind, and those no session reached.

const std = @import("std");
const uim = @import("uim");
const options = @import("simulation_options");
const world = @import("gitdesk_world.zig");
const S = world.S;
const Scheduled = uim.sim.Scheduled;
const Kind = std.meta.Tag(S.Point);
const kinds = world.kinds;
const countKinds = world.countKinds;

/// The seeds of the sessions, 1 to `fixed.sessions`, and the budget of each.
const fixed = @import("simulation_seeds.zig");

/// One seed in this many runs on real threads as well, 16 of the 128: what only real threads
/// show is a data race, under the thread sanitizer, and that the host's locks hold as a shell
/// uses them, which needs no seed of its own. A build that has no scheduler, and one with the
/// thread sanitizer, runs every seed on real threads.
const on_threads_one_in = if (Scheduled.supported and !@import("builtin").sanitize_thread) 8 else 1;

/// The first seeds run twice on the scheduler: the fake git and the app core take the same
/// course for a seed, as the library's test machines do. The history of each of them is
/// replayed, and counts the points its session counted.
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
    // Made shorter by replays, to what the invariant needs.
    const shrunk = try S.shrinkHosted(gpa, maker, &found, .{}) orelse
        return std.debug.print("no replay came to it again: not made shorter\n", .{});
    defer shrunk.deinit();
    std.debug.print("made shorter, {d} messages of {d}, in {d} replays: {f}\n", .{
        shrunk.messages(),
        S.messagesOf(found.history),
        shrunk.replays,
        shrunk.violation,
    });
}

/// Prints the points `reached` holds, by kind beside those of the machine, and those it lacks.
fn printPoints(what: []const u8, reached: *const S.PointSet) void {
    std.debug.print("{s}: {d} points, {d} reached; by kind, of the machine and reached:\n", .{
        what,
        S.points.len,
        reached.count(),
    });
    for (kinds, countKinds(&world.all_points), countKinds(reached)) |kind, has, got| {
        if (has != 0) std.debug.print("  {t}: {d} {d}\n", .{ kind, has, got });
    }
    for (S.points, reached.at) |p, yes| if (!yes) std.debug.print("  not reached through the host: {f}\n", .{p});
}

test "sessions through the host on a scheduler keep GitDesk's invariants, a seed the same course twice" {
    if (!Scheduled.supported) return error.SkipZigTest;
    var safe = allocator();
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("a session through the host leaked");
    const gpa = safe.allocator();
    var histories: world.Histories = .{};
    defer histories.deinit();
    const maker: world.Maker = .{ .histories = &histories };
    var reached: S.PointSet = .{};
    for (1..fixed.sessions + 1) |seed| {
        const course = try S.courseScheduled(gpa, &maker, seed, fixed.session_budget);
        reached.add(&course.reached);
        if (seed <= twice) {
            const again = try S.courseScheduled(gpa, &maker, seed, fixed.session_budget);
            defer again.deinit();
            if (!course.eql(&again)) {
                defer course.deinit();
                std.debug.print("seed {d} took another course the second time\n", .{seed});
                return error.TestUnexpectedResult;
            }
            // The replay of its history counts the points the session counted.
            var replayed: S.PointSet = .{};
            if (try S.replayHostedCounting(gpa, &maker, course.history, &replayed)) |v| {
                defer course.deinit();
                defer v.deinit();
                std.debug.print("seed {d}, replayed: {f}\n", .{ seed, v });
                return error.TestUnexpectedViolation;
            }
            if (!replayed.eql(&course.reached)) {
                defer course.deinit();
                for (S.points, course.reached.at, replayed.at) |p, in_session, in_replay| {
                    if (in_session != in_replay) std.debug.print("seed {d}: {f} is reached in the {s} alone\n", .{
                        seed,
                        p,
                        if (in_session) "session" else "replay",
                    });
                }
                return error.TestUnexpectedResult;
            }
        }
        const found = course.violation() orelse continue;
        defer found.deinit();
        try report(gpa, &maker, found);
        return error.TestUnexpectedViolation;
    }
    if (options.thin != null) printPoints("sessions through the host on a scheduler", &reached);
    // The sessions reach points of the kinds a session counts in each of its places: as an event
    // shows a view, as a message is taken, as an effect is run, and as the probe tells.
    const by_kind = countKinds(&reached);
    for ([_]Kind{ .view, .action, .asked, .result, .ended }) |kind| {
        try std.testing.expect(by_kind[@backingInt(kind)] != 0);
    }
}

test "sessions through the host on its threads keep GitDesk's invariants" {
    var safe = allocator();
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("a session through the host leaked");
    const gpa = safe.allocator();
    var histories: world.Histories = .{};
    defer histories.deinit();
    const maker: world.Maker = .{ .histories = &histories };
    var reached: S.PointSet = .{};
    const io = std.testing.io;
    // A session that ends at a violation, or at an assertion, leaves the file of its history in
    // zig-out/histories, `history-<seed>.jsonl`.
    var dir = try std.Io.Dir.cwd().createDirPathOpen(io, options.histories, .{});
    defer dir.close(io);
    const keep: S.Keep = .{ .io = io, .dir = dir, .build = @import("gitdesk_build").build };
    for (1..fixed.sessions + 1) |seed| {
        if (seed % on_threads_one_in != 0) continue;
        const budget = fixed.session_budget;
        const found = try S.simulateHostedKeeping(gpa, io, &maker, seed, budget, .{}, keep, &reached) orelse
            continue;
        defer found.deinit();
        try report(gpa, &maker, found);
        return error.TestUnexpectedViolation;
    }
    try std.testing.expect(reached.count() != 0);
}
