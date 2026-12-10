//! Explores GitDesk: rounds of sessions of the app core through `uim.Host` against the fake git,
//! each on a scheduler of the simulator's (`S.exploreScheduled`) and each going on from the place
//! of a session that reached something new, with the invariants checked after every event
//! (docs/architecture-simulation.md). The test fails on a violation, a point the maker names as
//! one no round can reach and a round reached among them, and on a point that neither a round
//! nor a journey reached: it runs the journeys (test/journeys_test.zig) with a counter on each
//! (`S.Counter`), and holds what they reached beside what the exploration did. Its binary runs the
//! sessions through a host of test/hosted_simulation_test.zig as well. Built by `zig build
//! test-sim-daily`, it explores seeds of the day in place of the fixed ones, says them first, and
//! fails on a violation alone (docs/architecture-testing.md). Built by `zig build test-fast`, it
//! explores two of the fixed seeds in brief, and fails on a violation alone. Every exploration goes
//! on from the end of each script of test/scripts.zig too, and a test runs each script alone.

const std = @import("std");
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const options = @import("simulation_options");
const world = @import("gitdesk_world.zig");
const S = world.S;
const fixed = @import("simulation_seeds.zig");

/// The brief exploration of `zig build test-fast`: two of the fixed seeds, a small part of their
/// budget, one round in two directed as theirs, held to the invariants alone. A violation a step
/// brings shows in the first messages of a seed most often; what the exploration reaches is the
/// whole run's to check.
const brief_seeds = fixed.seeds[0..2];
const brief_budget: S.Budget = budget: {
    var b = fixed.budget;
    b.total_messages = 25_000;
    break :budget b;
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
// that of the day hold no coverage, and build none. The sessions through a host
// (test/hosted_simulation_test.zig) are built into this binary too, on the same modules and
// options: a binary of their own would compile the world and the app core a second time.
test {
    if (!options.brief and !options.daily) {
        _ = @import("journeys_test.zig");
        _ = @import("hosted_simulation_test.zig");
    }
}

// A filter of the exploration in brief that matches no test fails the run.
test {
    try @import("test_filters.zig").expectEachMatches(options.filters);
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
    // The same change in a world that holds no call removes it.
    var other: world.World = try .init(std.testing.allocator, j.core, null);
    defer other.deinit();
    var unheld: std.Random.DefaultPrng = .init(removes);
    try other.changeOutside(a, other.find("/r/gitdesk-ux-test").?, unheld.random());
    try std.testing.expect(other.find("/r/wt-2") == null);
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

// Of the world alone. A newer call of an operation replaces one in flight of its working tree, a
// window's refresh its older one among them, and the outcome of the effect the replaced call waits
// for reaches nobody: a view may show what the newest read of the others answered, as the core got
// it.
test "a read of a call another replaced is shown nowhere, and the read before it may be" {
    const gpa = std.testing.allocator;
    const app = gitdesk_app.App.create(gpa, .every(world.started));
    defer app.destroy();
    var w: world.World = try .init(gpa, app, null);
    defer w.deinit();
    const tree = "/fake/work";
    const subject: gitdesk_app.t.Subject = .{ .repository = tree };
    const asked: gitdesk_app.t.HistoryPage = .{ .from = "refs/remotes/origin/main", .offset = 0, .limit = 50 };
    const key = world.World.readKey(tree, .{ .log = asked.from });
    const old: []const gitdesk_app.t.CommitInfo = &.{.{ .sha = "a", .summary = "Old", .pushed = true, .tags = &.{} }};
    const new: []const gitdesk_app.t.CommitInfo = &.{
        .{ .sha = "b", .summary = "New", .pushed = true, .tags = &.{} },
        old[0],
    };
    try w.heard(.@"Git.Log", 1, subject, asked, .{ .commits = old, .total = 1 });
    try w.heard(.@"Git.Log", 2, subject, asked, .{ .commits = new, .total = 2 });
    try std.testing.expectEqual(2, w.mayShow(key).?[0].len);
    // The call of the newest read was replaced: the one before it is the newest the core got.
    try w.replaced(2);
    try std.testing.expectEqual(1, w.mayShow(key).?[0].len);
    // A read of a replaced call that failed holds the view to nothing either; one the core got
    // does.
    try w.heard(.@"Git.Log", 3, subject, asked, null);
    try w.replaced(3);
    try std.testing.expectEqual(1, w.mayShow(key).?[0].len);
    try w.heard(.@"Git.Log", 4, subject, asked, null);
    try std.testing.expectEqual(null, w.mayShow(key));
}

// A file's history shown over a branch not checked out lists what the search found; Show All
// Commits lists the branch's commits again, as git gave them before the file's history: the
// property of a step holds the branch's list alone to its first page (seed 5, round 261).
test "a file's history ended over a branch not checked out lists the branch as git gave it" {
    if (!uim.sim.Scheduled.supported) return error.SkipZigTest;
    var histories: world.Histories = .{};
    defer histories.deinit();
    const maker: world.Maker = .{ .histories = &histories };
    const script: S.Script = .{ .name = "a file's history ends over feature-x", .steps = &.{
        .settle,
        .{ .send = .{ .action = .@"area.select", .payload = .{ .AreaChoice = .{ .area = .history } } } },
        .settle,
        .{ .send = .{ .action = .@"branch.show", .payload = .{ .Branch = .{ .branch = "feature-x" } } } },
        .settle,
        .{ .send = .{ .action = .@"commit.select" } },
        .settle,
        .{ .send = .{ .action = .@"commitFile.select" } },
        .settle,
        .{ .send = .{ .action = .@"file.history" } },
        .settle,
        .{ .send = .{ .action = .@"fileHistory.end" } },
        .settle,
    } };
    const course = try S.courseScript(std.testing.allocator, &maker, &script, 0, .{});
    defer course.deinit();
    if (course.problem) |problem| {
        std.debug.print("{s}\n", .{problem});
        return error.TestUnexpectedViolation;
    }
}

// A window reopened has a new model, with no notice and no sync that failed, though the model may
// be made where the one before it was: a sync of the issues behind a fetch fails, its notice says
// so, and a switch to the repository the window shows reopens it, on an allocator that hands the
// memory of the model freed to the next model it makes (seed 2, round 1877).
test "a window reopened where its model was owes no notice of a sync that failed before" {
    if (!uim.sim.Scheduled.supported) return error.SkipZigTest;
    var histories: world.Histories = .{};
    defer histories.deinit();
    const maker: world.Maker = .{ .histories = &histories };
    const script: S.Script = .{ .name = "a sync fails, and the window reopens on its repository", .steps = &.{
        .settle,
        .{ .send = .{ .action = .@"remote.primary", .window = .Repository } },
        .{ .effect = .{ .effect = .@"Git.Fetch" } },
        .{ .effect = .{ .effect = .@"Git.SyncIssues", .end = .{ .fail = .@"Issue.Changed" } } },
        .settle,
        .{ .send = .{ .action = .@"repositoryList.open", .window = .Repository } },
        .settle,
        .{ .send = .{
            .action = .@"repository.select",
            .window = .Repository,
            .payload = .{ .Repository = .{ .repository = "/r/gitdesk-ux-test" } },
        } },
        .settle,
    } };
    const course = try S.courseScript(std.heap.smp_allocator, &maker, &script, 0, .{});
    defer course.deinit();
    if (course.problem) |problem| {
        std.debug.print("{s}\n", .{problem});
        return error.TestUnexpectedViolation;
    }
}

// Edit Columns writes `.gitissuez`, a file of the working tree, which changes the repository's
// status: the window reads it after the write, so a status another window reads since is no newer
// than the one it holds. Here a new window adds the repository the first shows, and reads its
// status (seed 4, round 5952).
test "the columns written to .gitissuez leave the window no status from before the write" {
    if (!uim.sim.Scheduled.supported) return error.SkipZigTest;
    var histories: world.Histories = .{};
    defer histories.deinit();
    const maker: world.Maker = .{ .histories = &histories };
    const script: S.Script = .{ .name = "the columns are written, and another window adds the repository", .steps = &.{
        .settle,
        .{ .send = .{ .action = .@"area.select", .payload = .{ .AreaChoice = .{ .area = .issues } } } },
        .settle,
        .{ .send = .{ .action = .@"issues.columns.open", .window = .Repository } },
        .{ .send = .{ .action = .@"issues.columns.add", .window = .Repository } },
        .{ .send = .{ .action = .@"dialog.submit", .window = .Repository } },
        .settle,
        .{ .send = .{ .action = .@"window.new" } },
        .settle,
        .{ .send = .{ .action = .@"repository.addLocal.open", .window = .Repository } },
        .{ .edit = .{
            .fields = .{ .AddLocalRepositoryDialog = .{ .path = "/r/gitdesk-ux-test" } },
            .window = .Repository,
        } },
        .{ .send = .{ .action = .@"dialog.submit", .window = .Repository } },
        .settle,
    } };
    const course = try S.courseScript(std.heap.smp_allocator, &maker, &script, 0, .{});
    defer course.deinit();
    if (course.problem) |problem| {
        std.debug.print("{s}\n", .{problem});
        return error.TestUnexpectedViolation;
    }
}

test "an exploration keeps GitDesk's invariants and reaches every point but the accepted ones" {
    if (!uim.sim.Scheduled.supported) return error.SkipZigTest;
    // Under the thread sanitizer, which makes it seven times as slow, the exploration runs in
    // brief alone, in `test-fast`: its seeds on threads of their own are what the sanitizer sees.
    if (@import("builtin").sanitize_thread and !options.brief) return error.SkipZigTest;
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
    const explored = of_day orelse if (options.brief) brief_seeds else &fixed.seeds;
    // A round that ends at a violation, or at an assertion, leaves the file of its history in
    // zig-out/histories, `history-round-of-<seed>.jsonl`, with its turns and what each knew.
    const io = std.testing.io;
    var dir = try std.Io.Dir.cwd().createDirPathOpen(io, options.histories, .{});
    defer dir.close(io);
    var budget = if (options.brief) brief_budget else fixed.budget;
    budget.keep = .{ .io = io, .dir = dir, .build = @import("gitdesk_build").build };
    const since: Since = .now();
    const found = try S.exploreScheduled(gpa, io, &maker, explored, budget);
    defer found.deinit();
    const ran: Ran = .of(found.coverage, since);
    // What each seed of the day reached, the seeds beside one that ended at a violation too.
    if (of_day != null) for (found.coverage.explorations) |e| std.debug.print(
        "seed {d}: {d} points in {d} rounds, {d} messages, {d} of them replayed\n",
        .{ e.seed, e.reached, e.rounds, e.messages, e.replayed },
    );
    if (found.violation) |v| {
        std.debug.print("{f}\n", .{v});
        const again = try S.replayHosted(gpa, &maker, v.history);
        defer if (again) |each| each.deinit();
        std.debug.print("replayed: {s}\n", .{if (again) |each| each.problem else "no violation"});
        // Made shorter by replays, to what the invariant needs.
        if (try S.shrinkHosted(gpa, &maker, &v, .{})) |shrunk| {
            defer shrunk.deinit();
            std.debug.print("made shorter, {d} messages of {d}, in {d} replays: {f}\n", .{
                shrunk.messages(),
                S.messagesOf(v.history),
                shrunk.replays,
                shrunk.violation,
            });
        } else std.debug.print("no replay came to it again: not made shorter\n", .{});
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
        std.debug.print("missed:\n", .{});
        for (found.coverage.missed) |p| std.debug.print("    {f},\n", .{p});
        if (options.thin) |fewer_than| {
            var out: std.Io.Writer.Allocating = .init(gpa);
            defer out.deinit();
            try out.writer.print("points fewer than {d} of the {d} seeds reached:\n", .{ fewer_than, explored.len });
            try found.coverage.writeThin(&out.writer, fewer_than);
            std.debug.print("{s}", .{out.written()});
        }
        return;
    }

    // What the journeys reach, beside the exploration.
    var by_journeys: S.PointSet = .{};
    const journeys = try journeyPoints(&by_journeys);
    var journeys_alone: usize = 0;
    for (found.coverage.missed) |p| journeys_alone += @intFromBool(by_journeys.has(p));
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
        try w.print("points by kind: of the machine / reached\n", .{});
        const machine_kinds = world.countKinds(&world.all_points);
        for (world.kinds, machine_kinds, world.countKinds(&ran.reached)) |kind, has, reached| {
            if (has != 0) try w.print("  {t}: {d} / {d}\n", .{ kind, has, reached });
        }
        try w.print("  all: {d} / {d}\n", .{ S.points.len, ran.reached.count() });
        try w.print("rounds: {d}; wall: {d} ms; CPU: {d} ms\n", .{ ran.rounds, ran.wall, ran.cpu });
        // What the sessions through the host are read against (test/hosted_simulation_test.zig).
        for (found.coverage.missed) |p| try w.print("  not reached by the exploration: {f}\n", .{p});
        try w.print("points the journeys alone reach:\n", .{});
        for (found.coverage.missed) |p| if (by_journeys.has(p)) {
            try w.print("    {f},\n", .{p});
        };
        std.debug.print("{s}", .{out.written()});
    }

    var wrong = false;
    // A point a round missed is reached where a journey reached it. Where none did, a journey that
    // reaches it is written, or the fake git is made to reach it, or the maker names it in its
    // `never` where no round can.
    for (found.coverage.missed) |p| if (!by_journeys.has(p)) {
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
