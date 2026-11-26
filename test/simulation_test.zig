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
    // A switch that stashed the changes fails with nothing waiting, and the restore of the stash
    // after it conflicts (ADR 0218): a round needs a stash-and-switch whose push stashed, a switch
    // git refuses, and a pop that stops at a conflict with what the refused switch left. The
    // journey "a switch that fails and whose restore conflicts shows the conflicts, and keeps the
    // stash" (test/journey_branches.zig) holds it.
    .{ .op_error = .{ .op = .@"Op.StashAndCheckout", .@"error" = .@"Git.MergeConflict" } },
    // A skip of a patch not applied whose next patch stops at a conflict: a round needs a `git am`
    // or a rebase that applies patches stopped at a patch not applied, which only a session's start
    // and a change from outside make, with a next patch to apply, and a skip that the seed stops
    // at a conflict. One seed of four reaches it. The journey "a patch not applied skipped, whose
    // next patch stops at a conflict, fails as a conflict and shows it" (test/journey_changes.zig)
    // holds it.
    .{ .op_error = .{ .op = .@"Op.SkipPatch", .@"error" = .@"Git.MergeConflict" } },
    // Remove of a repository not found that another window opened since: a round needs a
    // repository picked whose folder is gone, the folder made again from outside, another window
    // that opens it in a window of its own, and Remove in the dialog of the first. The journey
    // "Remove of a repository not found that another window opened since brings that window
    // forward" (test/journey_windows.zig) holds it.
    .{ .case = .{ .route = .@"RemoveMissing.Route", .case = 0 } },
    // The questions of the save of the repository settings that publishes the branch: a round needs
    // the settings opened from Publish or the remote's button over a repository with no remote, a
    // URL saved, a session whose git asks (one in three), a push that asks with the dialog of the
    // point, and that dialog answered or cancelled; no seed of this budget has the save's push ask,
    // where the questions of the other commands are reached. The journey "every command of the
    // remote the person starts may ask, and asks with the dialog of the question"
    // (test/journey_asking.zig) holds a question of it, answered and cancelled.
    .{ .question = .{ .op = .@"Op.SaveRepositorySettings", .view = .SignInDialog } },
    .{ .question = .{ .op = .@"Op.SaveRepositorySettings", .view = .PassphraseDialog } },
    .{ .question = .{ .op = .@"Op.SaveRepositorySettings", .view = .TrustHostDialog } },
    .{ .question = .{ .op = .@"Op.SaveRepositorySettings", .view = .GitQuestionDialog } },
    .{ .answered = .{ .op = .@"Op.SaveRepositorySettings", .view = .SignInDialog } },
    .{ .answered = .{ .op = .@"Op.SaveRepositorySettings", .view = .PassphraseDialog } },
    .{ .answered = .{ .op = .@"Op.SaveRepositorySettings", .view = .TrustHostDialog } },
    .{ .answered = .{ .op = .@"Op.SaveRepositorySettings", .view = .GitQuestionDialog } },
    .{ .question_cancelled = .{ .op = .@"Op.SaveRepositorySettings", .view = .SignInDialog } },
    .{ .question_cancelled = .{ .op = .@"Op.SaveRepositorySettings", .view = .PassphraseDialog } },
    .{ .question_cancelled = .{ .op = .@"Op.SaveRepositorySettings", .view = .TrustHostDialog } },
    .{ .question_cancelled = .{ .op = .@"Op.SaveRepositorySettings", .view = .GitQuestionDialog } },
    // Sign In of a push or a force push answered: a round needs one that asks for a username and a
    // password, a username and a password typed in, and Sign In, where most rounds edit one field,
    // cancel or leave the dialog. The journeys "a username the URL names fills its field, which the
    // dialog doesn't ask for" and "a fetch that asks for a username and a password asks in a dialog
    // over the view, and goes on with them" (test/journey_asking.zig) hold it.
    .{ .answered = .{ .op = .@"Op.Push", .view = .SignInDialog } },
    .{ .answered = .{ .op = .@"Op.ForcePush", .view = .SignInDialog } },
    // Sign In, the passphrase and the trust of a host of a deletion of a branch on its remote
    // answered: a round needs the deletion dialog of a branch that is published, its box that
    // deletes it on the remote ticked, a session whose git asks (one in three), the question of the
    // dialog of the point, and its field filled and submitted. The journey "a deletion of a branch
    // on its remote that asks goes on with a password, a passphrase, or a host trusted"
    // (test/journey_asking.zig) holds the three.
    .{ .answered = .{ .op = .@"Op.DeleteBranch", .view = .SignInDialog } },
    .{ .answered = .{ .op = .@"Op.DeleteBranch", .view = .PassphraseDialog } },
    .{ .answered = .{ .op = .@"Op.DeleteBranch", .view = .TrustHostDialog } },
    // Remove Alias taken from the menu of a diff's gutter: a round needs a repository with an alias
    // (one session in four), a diff shown, its gutter's menu open, and the global action of the menu
    // bar taken over it. The journey "Remove Alias of the menu bar acts over the menu of a diff's
    // gutter" (test/journey_changes.zig) holds it.
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"repository.alias.remove" } },
    // The comparison's button over changes with the strategy Rebase (ADR 0210): a round needs a
    // branch compared that has commits to bring, the strategy Rebase picked from its menu, and changes
    // in the working tree as the button is clicked. The journey "a rebase from the comparison over
    // changes asks to stash them first, and rebases onto the compared branch"
    // (test/journey_history.zig) holds it.
    .{ .case = .{ .route = .@"CompareMerge.Route", .case = 0 } },
    // A late report of the forgetting of a repository, and of the save of the diff settings: a round
    // needs the step of one of them reported again once its call went on, which the session does
    // now and then of a step its call left. The journeys "a report of the forgetting of a repository
    // that comes once the removal went on is refused as stale" (test/journey_start.zig) and "a report
    // of the save of the diff settings that comes once the call went on is refused as stale"
    // (test/journey_dialogs.zig) hold them.
    .{ .stale = .@"State.Forget" },
    .{ .stale = .@"State.ShowDiffs" },
    // A continue whose git fails and leaves a file conflicted: a round needs an operation that
    // waits with its conflicts resolved, a continue that the seed fails, and the file conflicted
    // again meanwhile. The journey "a continue git refuses at its own step, over a file conflicted
    // again, shows the conflict it left" (test/journey_branches.zig) holds it.
    .{ .op_error = .{ .op = .@"Op.ContinueOperation", .@"error" = .@"Git.MergeConflict" } },
    // A rebase over changes whose base is gone once the question of the stash is confirmed: a round
    // needs the rebase dialog with a branch picked, changes, the question of the stash open, and the
    // branch deleted from outside before its submit. The journey "a base deleted while the question
    // of the stash is open fails the rebase before anything is stashed" (test/journey_branches.zig)
    // holds it.
    .{ .case = .{ .route = .@"StashRefused.Route", .case = 0 } },
    // A commit whose message is emptied once it is asked for: a round needs a commit over a filter
    // that hides changes, its confirmation open, and the summary emptied under it. The journey "a
    // message emptied under the confirmation fails the commit, which closes over the message"
    // (test/journey_changes.zig) holds it.
    .{ .op_error = .{ .op = .@"Op.Commit", .@"error" = .@"Form.Invalid" } },
    // The questions of a deletion of a branch on its remote, as the answered ones above: a round
    // needs a published branch's deletion dialog with its remote box ticked and a session whose git
    // asks (one in three), and then the dialog of the point, shown, answered or cancelled. The
    // journeys "every command of the remote the person starts may ask, and asks with the dialog of
    // the question" (Sign In cancelled) and "a deletion of a branch on its remote that git asks
    // another question goes on with OK, or gives up" (test/journey_asking.zig) hold them.
    .{ .question = .{ .op = .@"Op.DeleteBranch", .view = .SignInDialog } },
    .{ .question = .{ .op = .@"Op.DeleteBranch", .view = .GitQuestionDialog } },
    .{ .answered = .{ .op = .@"Op.DeleteBranch", .view = .GitQuestionDialog } },
    .{ .question_cancelled = .{ .op = .@"Op.DeleteBranch", .view = .SignInDialog } },
    .{ .question_cancelled = .{ .op = .@"Op.DeleteBranch", .view = .GitQuestionDialog } },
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
