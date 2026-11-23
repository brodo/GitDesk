//! Explores GitDesk: rounds of the app core against the fake git, each from a
//! prefix that reached something new, with the invariants checked after every
//! message (docs/architecture-simulation.md). The test fails on a violation,
//! a point the maker names as one no round can reach and a round reached among
//! them, and on a point no round reached that it does not accept. The same seeds
//! explore it through `uim.Host` too, each round a session on a scheduler of the
//! simulator's (`S.exploreScheduled`), held the same way.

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
/// `zig build test -Dthin=N` prints the points fewer than N seeds reached.
const seeds = [_]u64{ 2, 3, 4, 5 };
const budget: S.Budget = .{ .rounds = 6000, .messages = 100 };

/// The budget of the exploration through the host, of the same seeds: rounds of sessions through
/// `uim.Host` on a scheduler (`S.exploreScheduled`, docs/adr/0243-the-simulation-runs-through-the-host-alone.md).
/// A round of it reaches less than one on one thread: 6000 rounds a seed reach 1816 points where
/// the exploration on one thread reaches 1820, 9000 reach 1819, 12000 reach 1820, 15000 reach 1821.
/// 9000 take about the time of 6000 on one thread (442 s and 1508 s of CPU against 456 s and 1247
/// s, in Debug on 8 cores).
const scheduled_budget: S.Budget = .{ .rounds = 9000, .messages = 100 };

/// What the exploration on one thread reached, and how long it took, which `-Dthin` prints beside
/// what the exploration through the host reached: the test of the one runs before the other's.
var on_one_thread: ?Ran = null;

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
    // change of the working tree. Half the seeds reach it. The journey "a revert that stops at a
    // conflict shows its conflicts, and is continued or aborted" (test/journey_branches.zig)
    // holds it.
    .{ .op_error = .{ .op = .@"Op.RevertCommit", .@"error" = .@"Git.MergeConflict" } },
    // A skip of a patch not applied whose next patch stops at a conflict: a round needs a `git am`
    // or a rebase that applies patches stopped at a patch not applied, which only a session's start
    // and a change from outside make, with a next patch to apply, and a skip that the seed stops
    // at a conflict. Half the seeds reach it. The journey "a patch not applied skipped, whose next
    // patch stops at a conflict, fails as a conflict and shows it" (test/journey_changes.zig) holds
    // it.
    .{ .op_error = .{ .op = .@"Op.SkipPatch", .@"error" = .@"Git.MergeConflict" } },
    // A commit whose message is emptied under the confirmation of a commit of filtered changes: a
    // round needs a summary typed, a filter that hides a change, the commit submitted, and the
    // summary emptied while the confirmation is up. One seed in four reaches it. The journey "a
    // message emptied under the confirmation fails the commit, which closes over the message"
    // (test/journey_changes.zig) holds it.
    .{ .op_error = .{ .op = .@"Op.Commit", .@"error" = .@"Form.Invalid" } },
};

const WindowRoute = enum { cancel, any };

/// The route of a window an operation takes for want of one of its own error route: a cancel, or
/// any other error (`machine.takesWindowRoute`). Each would be a route of the machine's own, one
/// point for every operation, were it not for the start and the quit, which run in no window
/// (TODO.md, "Library friction"): the test accepts those an operation misses, and holds each of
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
    for (unreached_through_host, 0..) |a, i| {
        const known = for (S.points) |p| {
            if (std.meta.eql(a, p)) break true;
        } else false;
        try std.testing.expect(known and !isAccepted(a));
        for (unreached_through_host[0..i]) |b| try std.testing.expect(!std.meta.eql(a, b));
    }
}

test "a change from outside spares the worktree a switch is opening" {
    const journey = @import("journey.zig");
    const j = try journey.Journey.start(.{});
    defer j.destroy();
    var git: world.World = try .init(std.testing.allocator, j.core);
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
    var git: world.World = try .init(std.testing.allocator, j.core);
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

test "an exploration keeps GitDesk's invariants and reaches every point but the accepted ones" {
    // The testing allocator records a stack trace with every allocation, which costs more than the
    // messages do. This one checks the same without the traces.
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("the exploration leaked");
    const gpa = safe.allocator();
    const maker: world.Maker = .{};
    const since: Since = .now();
    const found = try S.explore(gpa, std.testing.io, &maker, &seeds, budget);
    defer found.coverage.deinit();
    on_one_thread = .of(found.coverage, since);
    if (found.violation) |v| {
        const short = try S.shrink(gpa, &maker, v, 400);
        defer short.deinit();
        std.debug.print("{f}\n  the shortest session found has {d} messages:\n", .{ short, short.log.len });
        for (short.log) |line| std.debug.print("  {s}\n", .{line});
        return error.TestUnexpectedViolation;
    }

    if (options.thin) |fewer_than| {
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        const w = &out.writer;
        try w.print("points fewer than {d} of the {d} seeds reached:\n", .{ fewer_than, seeds.len });
        try found.coverage.writeThin(w, fewer_than);
        for (found.coverage.explorations) |e|
            try w.print("seed {d}: {d} points in {d} rounds\n", .{ e.seed, e.reached, e.rounds });
        try w.print("{d} points, {d} reached\n", .{ S.points.len, found.coverage.reached.len });
        // What the sessions through the host are read against (test/hosted_simulation_test.zig).
        for (found.coverage.missed) |p| try w.print("  not reached by the exploration: {f}\n", .{p});
        std.debug.print("{s}", .{out.written()});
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

const Kind = std.meta.Tag(Point);
const kinds = std.enums.values(Kind);

/// How many points of each kind `reached` holds.
fn countKinds(reached: *const S.PointSet) [kinds.len]usize {
    var out: [kinds.len]usize = @splat(0);
    for (S.points, reached.at) |p, yes| out[@backingInt(std.meta.activeTag(p))] += @intFromBool(yes);
    return out;
}

test "an exploration through the host keeps GitDesk's invariants and reaches what the one on one thread reaches" {
    if (!uim.sim.Scheduled.supported) return error.SkipZigTest;
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("the exploration through the host leaked");
    const gpa = safe.allocator();
    const maker: world.Maker = .{};
    const since: Since = .now();
    const found = try S.exploreScheduled(gpa, std.testing.io, &maker, &seeds, scheduled_budget);
    defer found.deinit();
    const ran: Ran = .of(found.coverage, since);
    if (found.violation) |v| {
        std.debug.print("{f}\n", .{v});
        const again = try S.replayHosted(gpa, &maker, v.history);
        defer if (again) |each| each.deinit();
        std.debug.print("replayed: {s}\n", .{if (again) |each| each.problem else "no violation"});
        return error.TestUnexpectedViolation;
    }

    if (options.thin) |fewer_than| {
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        const w = &out.writer;
        try w.print("through the host, points fewer than {d} of the {d} seeds reached:\n", .{ fewer_than, seeds.len });
        try found.coverage.writeThin(w, fewer_than);
        for (found.coverage.explorations) |e|
            try w.print("seed {d} through the host: {d} points in {d} rounds\n", .{ e.seed, e.reached, e.rounds });
        var all: S.PointSet = .{};
        for (S.points) |p| all.put(p);
        const one: Ran = on_one_thread orelse .{};
        try w.print("points by kind: of the machine / on one thread / through the host\n", .{});
        for (kinds, countKinds(&all), countKinds(&one.reached), countKinds(&ran.reached)) |kind, has, a, b| {
            if (has != 0) try w.print("  {t}: {d} / {d} / {d}\n", .{ kind, has, a, b });
        }
        try w.print("  all: {d} / {d} / {d}\n", .{ S.points.len, one.reached.count(), ran.reached.count() });
        try w.print("rounds: {d} / {d}; wall: {d} ms / {d} ms; CPU: {d} ms / {d} ms\n", .{
            one.rounds, ran.rounds, one.wall, ran.wall, one.cpu, ran.cpu,
        });
        for (S.points, one.reached.at, ran.reached.at) |p, a, b| if (a != b) {
            try w.print("  {s} alone: {f}\n", .{ if (a) "on one thread" else "through the host", p });
        };
        std.debug.print("{s}", .{out.written()});
    }

    var wrong = false;
    for (found.coverage.missed) |p| if (!isAccepted(p) and !missedThroughHost(p)) {
        if (!wrong) std.debug.print("points no round through the host reached, which the test doesn't accept:\n", .{});
        wrong = true;
        std.debug.print("    {f},\n", .{p});
    };
    if (wrong) {
        std.debug.print("{d} points, {d} reached through the host\n", .{ S.points.len, found.coverage.reached.len });
        return error.TestUnexpectedCoverage;
    }
}

/// Points the exploration through the host may miss in its budget beside those `unreached` and
/// `windowRoute` accept, each reached by the exploration on one thread, with why.
const unreached_through_host = [_]Point{
    // The removal of the open repository's alias from the menu bar, while the menu of a diff's
    // gutter or the popover of the diff settings is open: a round needs an alias given to the
    // open repository, a diff shown, and that menu or popover opened over it. A host can reach
    // both: with this budget and with 12000 rounds a seed none does, with 15000 and 18000 the
    // popover's is reached and the menu's is not. The exploration on one thread reaches them.
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"repository.alias.remove" } },
    .{ .action = .{ .view = .DiffSettingsPopover, .action = .@"repository.alias.remove" } },
};

fn missedThroughHost(p: Point) bool {
    for (unreached_through_host) |a| if (std.meta.eql(a, p)) return true;
    return false;
}
