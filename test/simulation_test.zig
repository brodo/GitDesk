//! Explores GitDesk: rounds of sessions of the app core through `uim.Host` against the fake git,
//! each on a scheduler of the simulator's (`S.exploreScheduled`) and each going on from the place
//! of a session that reached something new, with the invariants checked after every event
//! (docs/architecture-simulation.md). The test fails on a violation, a point the maker names as
//! one no round can reach and a round reached among them, and on a point that neither a round
//! nor a journey reached: it runs the journeys (test/journeys_test.zig) with a counter on each
//! (`S.Counter`), and holds what they reached beside what the exploration did. Built by `zig build
//! test-sim-daily`, it explores seeds of the day in place of the fixed ones, says them first, and
//! fails on a violation alone (docs/architecture-testing.md). Built by `zig build test-fast`, it
//! explores two of the fixed seeds in brief, and fails on a violation alone. Every exploration goes
//! on from the end of each script of test/scripts.zig too, and a test runs each script alone.

const std = @import("std");
const uim = @import("uim");
const options = @import("simulation_options");
const machine = @import("gitdesk_machine");
const world = @import("gitdesk_world.zig");
const S = world.S;
const Point = S.Point;

/// The seeds of the exploration `zig build test` runs, each on a thread of its own, and the budget
/// of each (docs/adr/index.md#0180). Each round leaves out features of its own, one in three none
/// (`uim.sim.Swarm`): such a round runs longer, as it leaves out `app.quit` and the actions that
/// leave a view, and reaches more in fewer rounds.
/// The budget is in messages, those a round replays up to its last turn too, so each seed takes
/// about as long: in rounds, a seed whose prefixes are long takes twice as long as the others. No
/// seed comes to the rounds. `zig build test -Dthin=N` prints the points fewer than N seeds
/// reached, and the rounds and messages of each seed. 900000 messages a seed, in 3061 to 10489
/// rounds, reach 1643 to 1801 of the 1911 points, 1821 together, in 362 s and 1154 s of CPU in
/// Debug on 8 cores, and in 67 s and 180 s with `-Doptimize=ReleaseSafe`
/// (docs/adr/0243-the-simulation-runs-through-the-host-alone.md).
/// One round in four is replayed through its message log on a fresh app core
/// (docs/adr/0249-a-value-says-what-a-log-holds-of-it.md): a replay costs about what its round
/// does, as the brief exploration takes 14 s with none, 17 s with one in four and 27 s to 30 s
/// with every round, so one in four adds about a fifth.
const seeds = [_]u64{ 2, 3, 4, 5 };
const replay_every = 4;
const budget: S.Budget = .{
    .rounds = 20_000,
    .messages = 100,
    .total_messages = 900_000,
    .replay_every = replay_every,
};

/// The brief exploration of `zig build test-fast`: two of the fixed seeds, a small part of their
/// budget, held to the invariants alone. A violation a step brings shows in the first messages
/// of a seed most often; what the exploration reaches is the whole run's to check.
const brief_seeds = [_]u64{ 2, 3 };
const brief_budget: S.Budget = .{
    .rounds = 20_000,
    .messages = 100,
    .total_messages = 25_000,
    .replay_every = replay_every,
};

/// A day, as the days since 1970-01-01 in UTC: the seeds of the run of the day are drawn from it.
const Day = struct {
    days: u47,

    const epoch = std.time.epoch;

    /// Today, by the clock of the test's process.
    fn today(io: std.Io) Day {
        const now = std.Io.Clock.real.now(io).nanoseconds;
        return .{ .days = @intCast(@divFloor(now, std.time.ns_per_day)) };
    }

    /// The day `text` names as YYYY-MM-DD, or null for text that names none.
    fn parse(text: []const u8) ?Day {
        var parts = std.mem.splitScalar(u8, text, '-');
        const year = std.fmt.parseInt(epoch.Year, parts.next() orelse return null, 10) catch return null;
        const month = std.fmt.parseInt(u4, parts.next() orelse return null, 10) catch return null;
        const day = std.fmt.parseInt(u5, parts.next() orelse return null, 10) catch return null;
        if (parts.next() != null or year < epoch.epoch_year or month < 1 or month > 12 or day < 1) return null;
        if (day > epoch.getDaysInMonth(year, @fromBackingInt(month))) return null;
        var days: u47 = day - 1;
        for (epoch.epoch_year..year) |y| days += epoch.getDaysInYear(@intCast(y));
        for (1..month) |before| days += epoch.getDaysInMonth(year, @fromBackingInt(@as(u4, @intCast(before))));
        return .{ .days = days };
    }

    pub fn format(d: Day, w: *std.Io.Writer) std.Io.Writer.Error!void {
        const year_day = (epoch.EpochDay{ .day = d.days }).calculateYearDay();
        const month_day = year_day.calculateMonthDay();
        try w.print("{d}-{d:0>2}-{d:0>2}", .{ year_day.year, month_day.month.numeric(), month_day.day_index + 1 });
    }

    /// The seeds of the day: four, each its number of days and a digit, as 2026-11-23, day
    /// 20780, has 207800 to 207803.
    fn seeds(d: Day) [4]u64 {
        var out: [4]u64 = undefined;
        for (&out, 0..) |*s, i| s.* = @as(u64, d.days) * 10 + i;
        return out;
    }
};

/// The seeds of the run of the day, in `a`: those `-Dseeds` gives, or those of the day `-Ddate`
/// names, or of today, which it prints first. Null in `zig build test`, which explores `seeds`.
fn seedsOfDay(a: std.mem.Allocator, io: std.Io) !?[]const u64 {
    if (!options.daily) return null;
    var list: std.ArrayList(u64) = .empty;
    errdefer list.deinit(a);
    if (options.seeds) |given| {
        var it = std.mem.tokenizeAny(u8, given, ", ");
        while (it.next()) |each| try list.append(a, std.fmt.parseInt(u64, each, 10) catch {
            std.debug.print("-Dseeds={s}: {s} is no seed\n", .{ given, each });
            return error.NoSeed;
        });
        if (list.items.len == 0) return error.NoSeed;
        std.debug.print("the seeds given:", .{});
    } else {
        const day = if (options.date) |text| Day.parse(text) orelse {
            std.debug.print("-Ddate={s} names no day, as 2026-11-23 does\n", .{text});
            return error.NoDay;
        } else Day.today(io);
        try list.appendSlice(a, &day.seeds());
        std.debug.print("the seeds of {f}:", .{day});
    }
    for (list.items) |s| std.debug.print(" {d}", .{s});
    std.debug.print("; again by zig build test-sim-daily -Dseeds=", .{});
    for (list.items, 0..) |s, i| std.debug.print("{s}{d}", .{ if (i == 0) "" else ",", s });
    std.debug.print("\n", .{});
    return try list.toOwnedSlice(a);
}

test "a day names its seeds, and its date names it" {
    const day = Day.parse("2026-11-23").?;
    try std.testing.expectEqual(20780, day.days);
    try std.testing.expectEqual([4]u64{ 207800, 207801, 207802, 207803 }, day.seeds());
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("2026-11-23", try std.fmt.bufPrint(&buf, "{f}", .{day}));
    try std.testing.expectEqual(0, Day.parse("1970-01-01").?.days);
    try std.testing.expectEqual(20513, Day.parse("2026-03-01").?.days);
    for ([_][]const u8{ "2026-02-29", "2026-13-01", "2026-11", "2026-11-23-1", "1969-12-31", "today" }) |text| {
        try std.testing.expectEqual(null, Day.parse(text));
    }
}

/// The points an exploration reached, and its wall and CPU time in milliseconds.
const Ran = struct {
    reached: S.PointSet = .{},
    rounds: usize = 0,
    wall: i64 = 0,
    cpu: i64 = 0,

    fn of(coverage: anytype, since: Since) Ran {
        var ran: Ran = .{ .rounds = coverage.rounds };
        for (coverage.reached) |r| ran.reached.put(r.point);
        const now: Since = .now();
        ran.wall = @intCast(@divTrunc(now.wall - since.wall, std.time.ns_per_ms));
        ran.cpu = @intCast(@divTrunc(now.cpu - since.cpu, std.time.ns_per_ms));
        return ran;
    }
};

/// The wall time and the process's CPU time, in nanoseconds.
const Since = struct {
    wall: i96,
    cpu: i96,

    fn now() Since {
        const io = std.testing.io;
        return .{
            .wall = std.Io.Clock.awake.now(io).nanoseconds,
            .cpu = std.Io.Clock.cpu_process.now(io).nanoseconds,
        };
    }
};

// The journeys (test/journeys_test.zig), which the coverage test runs for the points they reach
// (`journeyPoints`), and which run as tests of their own here too. The exploration in brief and
// that of the day hold no coverage, and build none.
test {
    if (!options.brief and !options.daily) _ = @import("journeys_test.zig");
}

/// Is the test function `name` a journey's: one of a file `journey_*.zig`?
fn isJourney(name: []const u8) bool {
    return std.mem.startsWith(u8, name, "journey_");
}

/// The points the journeys reach, added to `out`: each journey of this test binary is run, as
/// its own test runs it, with a counter on its runtime (test/journey.zig). Each runs here, where
/// the exploration's test is, so the coverage is held against the journeys of the same build,
/// never against a list another build left.
fn journeyPoints(out: *S.PointSet) !usize {
    const journey = @import("journey.zig");
    journey.gathered = out;
    defer journey.gathered = null;
    var ran: usize = 0;
    for (@import("builtin").test_functions) |t| {
        if (!isJourney(t.name)) continue;
        t.func() catch |e| switch (e) {
            error.SkipZigTest => continue,
            else => {
                std.debug.print("the journey {s} failed: {t}\n", .{ t.name, e });
                return e;
            },
        };
        ran += 1;
    }
    return ran;
}

const WindowRoute = enum { cancel, any };

/// The route of a window an operation takes for want of one of its own error route: a cancel, or
/// any other error (`machine.takesWindowRoute`). Each would be a route of the machine's own, one
/// point for every operation, were it not for the start and the quit, which run in no window
/// (issue 4e7a779): the test accepts those an operation misses, and holds each of
/// the two reached by some operation.
fn windowRoute(p: Point) ?WindowRoute {
    const x = switch (p) {
        .op_error => |x| x,
        else => return null,
    };
    if (!machine.takesWindowRoute(x.op, x.@"error")) return null;
    return if (x.@"error" == null) .any else .cancel;
}

test "a change from outside spares the worktree a switch is opening" {
    const journey = @import("journey.zig");
    const j = try journey.Journey.start(.{});
    defer j.destroy();
    var git: world.World = try .init(std.testing.allocator, j.core, null);
    defer git.deinit();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // The ordinary state has the worktrees /r/wt-1 and /r/wt-2; the app opens the newest. Its
    // status is read, and the saved state doesn't name it yet.
    const listed = [_]journey.t.WorktreeInfo{
        .{ .path = journey.demo, .branch = "main", .head = "b2", .main = true },
        .{ .path = "/r/wt-2", .head = "b2" },
    };
    j.notify(.{ .status = j.status(.{ .worktrees = &listed }) });
    j.send(.@"worktree.select", .{ .worktree = "/r/wt-2" });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = j.status(.{ .repository = "/r/wt-2" }) });
    // The simulator hands the world the calls the runtime holds.
    try git.handCalls(j.rt.calls(a));
    try std.testing.expect(git.opening("/r/wt-2"));
    // A terminal adds a worktree while there are fewer than two, and else removes the newest.
    var removes: u64 = 0;
    while (true) : (removes += 1) {
        var drawn: std.Random.DefaultPrng = .init(removes);
        if (drawn.random().uintLessThan(u8, 18) == 11) break;
    }
    var prng: std.Random.DefaultPrng = .init(removes);
    try git.changeOutside(a, git.find("/r/gitdesk-ux-test").?, prng.random());
    try std.testing.expect(git.find("/r/wt-2") != null);
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    try std.testing.expectEqualStrings("/r/wt-2", j.app.workTree().?);
}

test "a fetch told to stop is killed at a stage the seed draws: before it fetched, or after" {
    const journey = @import("journey.zig");
    const repo_file = @import("fake_git/repository.zig");
    const j = try journey.Journey.start(.{});
    defer j.destroy();
    var git: world.World = try .init(std.testing.allocator, j.core, null);
    defer git.deinit();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const repo = git.find("/r/gitdesk-ux-test").?;
    var prng: std.Random.DefaultPrng = .init(1);
    try git.pushedElsewhere(git.upstreamRemote(repo).?, "Pushed elsewhere", prng.random());
    const before = repo_file.trackingOf(repo.git, "main").?;
    var request: S.Rt.Request = .{
        .call = undefined,
        .request = undefined,
        .cancellable = true,
        .subject = .{ .repository = repo.path },
        .effect = .{ .@"Git.Fetch" = .{ .branch = "main" } },
        .stopping = true,
    };
    // Each try is drawn anew, as the session goes on; the first leaves nothing, a later one has
    // fetched, and each ends as killed.
    var killed_before: u32 = 0;
    for (0..64) |n| {
        git.version = n;
        var job: S.Job = .{ .request = &request, .told_to_stop = true };
        try std.testing.expectError(error.OpFailed, git.execute(a, .@"Git.Fetch", &job));
        try std.testing.expectEqual(.Cancelled, job.failure.?.name);
        if (std.mem.eql(u8, repo_file.trackingOf(repo.git, "main").?, before)) killed_before += 1 else break;
    } else return error.NeverFetched;
    try std.testing.expect(killed_before != 0);
}

// Each script takes every step against the fake git, or fails naming the step it can't take
// and what was shown instead (test/scripts.zig).
test "every script takes its steps against the fake git" {
    if (!uim.sim.Scheduled.supported) return error.SkipZigTest;
    var histories: world.Histories = .{};
    defer histories.deinit();
    const maker: world.Maker = .{ .histories = &histories };
    var failed = false;
    for (&world.Maker.scripts) |*script| {
        const course = try S.courseScript(std.testing.allocator, &maker, script, 0, .{});
        defer course.deinit();
        if (course.problem) |problem| {
            std.debug.print("{s}\n", .{problem});
            failed = true;
        }
    }
    if (failed) return error.TestUnexpectedViolation;
}

const Kind = std.meta.Tag(Point);
const kinds = std.enums.values(Kind);

/// How many points of each kind `reached` holds.
fn countKinds(reached: *const S.PointSet) [kinds.len]usize {
    var out: [kinds.len]usize = @splat(0);
    for (S.points, reached.at) |p, yes| out[@backingInt(std.meta.activeTag(p))] += @intFromBool(yes);
    return out;
}

test "an exploration keeps GitDesk's invariants and reaches every point but the accepted ones" {
    if (!uim.sim.Scheduled.supported) return error.SkipZigTest;
    // The testing allocator records a stack trace with every allocation, which costs more than the
    // messages do. This one checks the same without the traces.
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("the exploration leaked");
    const gpa = safe.allocator();
    var histories: world.Histories = .{};
    defer histories.deinit();
    const maker: world.Maker = .{ .histories = &histories };
    const of_day = try seedsOfDay(gpa, std.testing.io);
    defer if (of_day) |list| gpa.free(list);
    const explored = of_day orelse if (options.brief) &brief_seeds else &seeds;
    const since: Since = .now();
    const found = try S.exploreScheduled(gpa, std.testing.io, &maker, explored, if (options.brief)
        brief_budget
    else
        budget);
    defer found.deinit();
    const ran: Ran = .of(found.coverage, since);
    if (found.violation) |v| {
        std.debug.print("{f}\n", .{v});
        const again = try S.replayHosted(gpa, &maker, v.history);
        defer if (again) |each| each.deinit();
        std.debug.print("replayed: {s}\n", .{if (again) |each| each.problem else "no violation"});
        return error.TestUnexpectedViolation;
    }
    if (options.brief) return;

    // Seeds other than the fixed ones are held to the invariants alone. What they missed is
    // printed.
    if (of_day != null) {
        std.debug.print("{d} of {d} points reached, in {d} rounds; {d} ms, {d} ms of CPU\n", .{
            found.coverage.reached.len,
            S.points.len,
            ran.rounds,
            ran.wall,
            ran.cpu,
        });
        var routes: usize = 0;
        for (found.coverage.reached) |r| routes += @intFromBool(windowRoute(r.point) != null);
        std.debug.print("routes of a window an operation takes: {d} reached\n", .{routes});
        std.debug.print("missed:\n", .{});
        for (found.coverage.missed) |p| if (windowRoute(p) == null) std.debug.print("    {f},\n", .{p});
        return;
    }

    // What the journeys reach, beside the exploration.
    var by_journeys: S.PointSet = .{};
    const journeys = try journeyPoints(&by_journeys);
    var journeys_alone: usize = 0;
    for (found.coverage.missed) |p| journeys_alone += @intFromBool(windowRoute(p) == null and by_journeys.has(p));
    std.debug.print("{d} journeys reach {d} points; {d} of them no round reached\n", .{
        journeys,
        by_journeys.count(),
        journeys_alone,
    });

    if (options.thin) |fewer_than| {
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        const w = &out.writer;
        try w.print("points fewer than {d} of the {d} seeds reached:\n", .{ fewer_than, explored.len });
        try found.coverage.writeThin(w, fewer_than);
        for (found.coverage.explorations) |e| try w.print(
            "seed {d}: {d} points in {d} rounds, {d} messages, {d} of them replayed\n",
            .{ e.seed, e.reached, e.rounds, e.messages, e.replayed },
        );
        var all: S.PointSet = .{};
        for (S.points) |p| all.put(p);
        try w.print("points by kind: of the machine / reached\n", .{});
        for (kinds, countKinds(&all), countKinds(&ran.reached)) |kind, has, reached| {
            if (has != 0) try w.print("  {t}: {d} / {d}\n", .{ kind, has, reached });
        }
        try w.print("  all: {d} / {d}\n", .{ S.points.len, ran.reached.count() });
        try w.print("rounds: {d}; wall: {d} ms; CPU: {d} ms\n", .{ ran.rounds, ran.wall, ran.cpu });
        // What the sessions through the host are read against (test/hosted_simulation_test.zig).
        for (found.coverage.missed) |p| try w.print("  not reached by the exploration: {f}\n", .{p});
        try w.print("points the journeys alone reach:\n", .{});
        for (found.coverage.missed) |p| if (windowRoute(p) == null and by_journeys.has(p)) {
            try w.print("    {f},\n", .{p});
        };
        std.debug.print("{s}", .{out.written()});
    }

    var wrong = false;
    var routed: std.EnumSet(WindowRoute) = .empty;
    for (found.coverage.reached) |r| if (windowRoute(r.point)) |route| routed.insert(route);
    for (S.points) |p| if (windowRoute(p)) |route| if (by_journeys.has(p)) routed.insert(route);
    if (routed.count() != 2) {
        std.debug.print("no operation reached a route of a window: {d} of the 2 were\n", .{routed.count()});
        wrong = true;
    }
    // A point a round missed is reached where a journey reached it. Where none did, a journey that
    // reaches it is written, or the fake git is made to reach it, or the maker names it in its
    // `never` where no round can.
    for (found.coverage.missed) |p| if (windowRoute(p) == null and !by_journeys.has(p)) {
        if (!wrong) std.debug.print(
            "no round and no journey reached these points: write a journey that reaches each, or " ++
                "name it in the maker's `never` where no round can (test/gitdesk_world.zig)\n",
            .{},
        );
        wrong = true;
        std.debug.print("    {f},\n", .{p});
    };
    if (wrong) {
        std.debug.print("{d} points, {d} reached\n", .{ S.points.len, found.coverage.reached.len });
        return error.TestUnexpectedCoverage;
    }
}
