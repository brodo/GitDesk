//! Explores GitDesk: rounds of sessions of the app core through `uim.Host` against the fake git,
//! each on a scheduler of the simulator's (`S.exploreScheduled`) and each going on from the place
//! of a session that reached something new, with the invariants checked after every event
//! (docs/architecture-simulation.md). The test fails on a violation, a point the maker names as
//! one no round can reach and a round reached among them, and on a point no round reached that it
//! does not accept. Built by `zig build test-sim-daily`, it explores seeds of the day in place of
//! the fixed ones, says them first, and fails on a violation alone (docs/architecture-testing.md).
//! Built by `zig build test-fast`, it explores two of the fixed seeds in brief, and fails on a
//! violation alone.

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
const seeds = [_]u64{ 2, 3, 4, 5 };
const budget: S.Budget = .{ .rounds = 20_000, .messages = 100, .total_messages = 900_000 };

/// The brief exploration of `zig build test-fast`: two of the fixed seeds, a small part of their
/// budget, held to the invariants alone. A violation a step brings shows in the first messages
/// of a seed most often; what the exploration reaches is the whole run's to check.
const brief_seeds = [_]u64{ 2, 3 };
const brief_budget: S.Budget = .{ .rounds = 20_000, .messages = 100, .total_messages = 25_000 };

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

/// Points few rounds reach, and every seed of this budget may miss, though nothing found keeps the
/// fake git from them, each with what a round needs to reach it and the journey that holds it.
/// `zig build test -Dthin=4` says which seeds reach them. Which of them a budget reaches changes
/// with the app core,
/// the machine, the simulator and the fake git. The
/// points no round can reach are the maker's `never`; the machine makes no point of a source on
/// twice, as each has one run, nor of a report late for an effect that ends its call
/// (docs/adr/index.md#0204).
/// Every other point is reached by a seed.
const unreached = [_]Point{
    // A continue ends with a conflict: git refuses it at its own step, by a lock another git holds
    // or with no one to commit as, and the status read after it names a conflicted file or a patch
    // not applied. Continuing is offered only while the model knows of neither, so a change from
    // outside must make one between the offer and that read. The journey "a continue git refuses at
    // its own step, over a file conflicted again, shows the conflict it left"
    // (test/journey_branches.zig) holds it.
    .{ .op_error = .{ .op = .@"Op.ContinueOperation", .@"error" = .@"Git.MergeConflict" } },
    // A switch that stashed the changes fails with nothing waiting, and the restore of the stash
    // after it conflicts (ADR 0218): a round needs a stash-and-switch whose push stashed, a switch
    // git refuses, and a pop that stops at a conflict with what the refused switch left. The
    // journey "a switch that fails and whose restore conflicts shows the conflicts, and keeps the
    // stash" (test/journey_branches.zig) holds it.
    .{ .op_error = .{ .op = .@"Op.StashAndCheckout", .@"error" = .@"Git.MergeConflict" } },
    // The comparison's button rebases over changes, and asks to stash them first (ADR 0210): a round
    // needs a comparison with commits to bring, the strategy Rebase picked in its menu, and changes
    // of the working tree when the button is pressed. The journey "the comparison's rebase over
    // changes asks to stash them first, and its merge asks nothing" (test/journey_history.zig)
    // holds it.
    .{ .case = .{ .route = .@"CompareMerge.Route", .case = 0 } },
    // A revert that stops at a conflict: a round needs a commit to revert whose lines meet a
    // change of the working tree. Three seeds of four reach it. The journey "a revert that stops at
    // a conflict shows its conflicts, and is continued or aborted" (test/journey_branches.zig)
    // holds it.
    .{ .op_error = .{ .op = .@"Op.RevertCommit", .@"error" = .@"Git.MergeConflict" } },
    // A skip of a patch not applied whose next patch stops at a conflict: a round needs a `git am`
    // or a rebase that applies patches stopped at a patch not applied, which only a session's start
    // and a change from outside make, with a next patch to apply, and a skip that the seed stops
    // at a conflict. One seed of four reaches it. The journey "a patch not applied skipped, whose
    // next patch stops at a conflict, fails as a conflict and shows it" (test/journey_changes.zig)
    // holds it.
    .{ .op_error = .{ .op = .@"Op.SkipPatch", .@"error" = .@"Git.MergeConflict" } },
    // A restore of the stash that stops at a conflict: a round needs a stash, a file of it that
    // the index or a commit since the stash changed too, and a pop the seed stops at a conflict.
    // Half of the seeds 6 to 13 reach it. The journey "a restored stash that conflicts shows the
    // changes and their banner, and ends with the last file resolved" (test/journey_branches.zig)
    // holds it.
    .{ .op_error = .{ .op = .@"Op.RestoreStash", .@"error" = .@"Git.MergeConflict" } },
    // A cherry-pick that applies, and its call that ends with it: a round needs a commit of the
    // history picked onto another branch, from its menu, by a drag or from the dialog, that branch
    // without the commit's changes, no change of the working tree in the way, and the seed not to
    // stop the pick at a conflict. With the question that overwrites a branch's stash (ADR 0247)
    // the course moved, and no seed of this budget has a pick applied. The journey "a dragged
    // commit is squashed, cherry-picked or reordered by where it lands" (test/journey_history.zig)
    // holds it.
    .{ .result = .@"Git.CherryPick" },
    .{ .ended = .@"Op.CherryPick" },
    // A commit whose message is emptied under the confirmation of a commit of filtered changes: a
    // round needs a summary typed, a filter that hides a change, the commit submitted, and the
    // summary emptied while the confirmation is up. A seed reaches it now and then. The journey "a
    // message emptied under the confirmation fails the commit, which closes over the message"
    // (test/journey_changes.zig) holds it.
    .{ .op_error = .{ .op = .@"Op.Commit", .@"error" = .@"Form.Invalid" } },
    // Remove of a repository not found that another window opened since: a round needs a
    // repository picked whose folder is gone, the folder made again from outside, another window
    // that opens it in a window of its own, and Remove in the dialog of the first. The journey
    // "Remove of a repository not found that another window opened since brings that window
    // forward" (test/journey_windows.zig) holds it.
    .{ .case = .{ .route = .@"RemoveMissing.Route", .case = 0 } },
    // A rebase whose base is no valid branch once the warning about the force push is confirmed: a
    // round needs a published branch, the rebase dialog with a base picked, the warning confirmed,
    // and the base deleted from outside or edited under the warning before it is. The journeys "a
    // base edited under the warning about the force push to one that doesn't exist fails the
    // rebase" and "a base deleted while the warning about the force push is open fails the rebase"
    // (test/journey_branches.zig) hold it.
    .{ .op_error = .{ .op = .@"Op.Rebase", .@"error" = .@"Form.Invalid" } },
    // A rebase from its dialog that stops at a conflict: a round needs a working tree without
    // changes, the rebase dialog with a base that brings commits, the warning about the force push
    // confirmed where the branch is published, and a rebase the seed stops at a conflict. A seed
    // reaches it now and then, late in its prefix. The journey "a rebase that stops at a conflict
    // fails as one, and shows the conflicts in place of its dialog" (test/journey_branches.zig)
    // holds it.
    .{ .op_error = .{ .op = .@"Op.Rebase", .@"error" = .@"Git.MergeConflict" } },
    // A report late for the removal of the remote: a round needs a save of the repository settings
    // that empties the URL and goes on to another effect the session answers as the shell, the
    // local identity or the ignored files, and a second report of the removal while the call waits
    // there; most saves go from the removal to the status alone. The thinnest of the late reports,
    // which the ends of the runs of `Folder.Watch` move the seeds' courses away from. The journey
    // "a report of the removal of the remote that comes once the save went on is refused as stale"
    // (test/journey_dialogs.zig) holds it.
    .{ .stale = .@"Git.RemoveRemote" },
    // A late report of an undo's soft reset: a round needs Undo of the last commit and a second
    // report of its reset while the call reads the status after it. The effects of a command that
    // asked (ADR 0252) moved the seeds' courses, and no seed of this budget has one. It is refused
    // as every late report is, which the journey of the late removal of the remote holds.
    .{ .stale = .@"Git.ResetSoft" },
    // Copy Tag in the menu of the gutter of a commit's diff: a round needs a commit with a tag
    // selected, a line of its diff and the menu opened on it. The effects of a command that asked
    // moved the seeds' courses away from it. The journey "the menu of the gutter of a commit's diff
    // names the commit, whose tag it copies" (test/journey_history.zig) holds it.
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"commit.copyTag" } },
    // The answer to git's question and the command given up: the world's git asks nothing, so no
    // remote effect ends with a question, and `step` asks for neither (ADR 0252). The tests of the
    // executors with the askpass helper (test/askpass_test.zig) run both.
    .{ .asked = .@"Git.Answer" },
    .{ .result = .@"Git.Answer" },
    .{ .failed = .@"Git.Answer" },
    .{ .stale = .@"Git.Answer" },
    .{ .asked = .@"Git.GiveUp" },
    .{ .result = .@"Git.GiveUp" },
    .{ .failed = .@"Git.GiveUp" },
    .{ .stale = .@"Git.GiveUp" },
};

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

fn isAccepted(p: Point) bool {
    if (windowRoute(p) != null) return true;
    for (unreached) |a| if (std.meta.eql(a, p)) return true;
    return false;
}

test "the points the budget leaves out are points of the machine, each once" {
    for (unreached, 0..) |a, i| {
        const known = for (S.points) |p| {
            if (std.meta.eql(a, p)) break true;
        } else false;
        if (!known) std.debug.print("not a point of the machine: {f}\n", .{a});
        try std.testing.expect(known);
        for (unreached[0..i]) |b| try std.testing.expect(!std.meta.eql(a, b));
    }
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
        std.debug.print("{s}", .{out.written()});
    }

    // Seeds other than the fixed ones are held to the invariants alone: `unreached` is the list
    // of the fixed seeds. What they reached of the points the fixed seeds may miss, and what
    // they missed of those the fixed seeds reach, is printed.
    if (of_day != null) {
        std.debug.print("{d} of {d} points reached, in {d} rounds; {d} ms, {d} ms of CPU\n", .{
            found.coverage.reached.len,
            S.points.len,
            ran.rounds,
            ran.wall,
            ran.cpu,
        });
        var routes: usize = 0;
        std.debug.print("reached of `unreached`, which the fixed seeds may miss:\n", .{});
        for (found.coverage.reached) |r| {
            if (windowRoute(r.point) != null) {
                routes += 1;
            } else if (isAccepted(r.point)) std.debug.print("    {f},\n", .{r.point});
        }
        std.debug.print("routes of a window an operation takes: {d} reached\n", .{routes});
        std.debug.print("missed, which the fixed seeds reach:\n", .{});
        for (found.coverage.missed) |p| if (!isAccepted(p)) std.debug.print("    {f},\n", .{p});
        return;
    }

    var wrong = false;
    var routed: std.EnumSet(WindowRoute) = .empty;
    for (found.coverage.reached) |r| if (windowRoute(r.point)) |route| routed.insert(route);
    if (routed.count() != 2) {
        std.debug.print("no operation reached a route of a window: {d} of the 2 were\n", .{routed.count()});
        wrong = true;
    }
    for (found.coverage.missed) |p| if (!isAccepted(p)) {
        if (!wrong) std.debug.print("points no round reached, which the test doesn't accept:\n", .{});
        wrong = true;
        std.debug.print("    {f},\n", .{p});
    };
    if (wrong) {
        std.debug.print("{d} points, {d} reached\n", .{ S.points.len, found.coverage.reached.len });
        return error.TestUnexpectedCoverage;
    }
}
