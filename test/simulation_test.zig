//! Explores GitDesk: rounds of the app core against the fake git, each from a
//! prefix that reached something new, with the invariants checked after every
//! message (docs/architecture.md, section 5.1). The test fails on a violation,
//! a point the maker names as one no round can reach and a round reached among
//! them, and on a point no round reached that it does not accept.

const std = @import("std");
const options = @import("simulation_options");
const world = @import("gitdesk_world.zig");
const S = world.S;
const Point = S.Point;

/// The seeds of the exploration `zig build test` runs, each on a thread of its own, and the budget
/// of each (docs/adr/0180-an-exploration-runs-several-seeds-at-once-and-a-point-any-of-them-reaches-is-reached.md).
/// `zig build test -Dthin=N` prints the points fewer than N seeds reached.
const seeds = [_]u64{ 2, 3, 4, 5 };
const budget: S.Budget = .{ .rounds = 4000, .messages = 80 };

/// Points few rounds reach, and every seed of this budget may miss, though nothing found keeps the
/// fake git from them, each with what a round needs to reach it and the journey that holds it.
/// `zig build test -Dthin=4` says which seeds reach them: the stale step of `State.Forget` all four,
/// the conflict of a continue two, the conflicts of a stash restored after a switch and the
/// comparison's rebase over changes none. Which of them a budget reaches changes with the app core,
/// the machine, the simulator and the fake git. The
/// points no round can reach are the maker's `never`; the machine makes no point of a source on
/// twice, as each has one run, nor of a report late for an effect that ends its call
/// (docs/adr/0204-a-source-says-how-many-runs-it-has-and-an-effect-whether-it-ends-its-call.md).
/// Every other point is reached by a seed.
const unreached = [_]Point{
    // A round removes a repository other than the current one, so that `State.Forget` is not the
    // call's last step: the status of the current one is read after it. Once the call went on to
    // that read, a late result or failure of `State.Forget` comes, which the runtime refuses as
    // stale. The journey "a report of the forgetting of a repository that comes
    // once the removal went on is refused as stale" (test/journey_start.zig) holds it.
    .{ .stale = .@"State.Forget" },
    // A continue ends with a conflict: git refuses it at its own step, by a lock another git holds
    // or with no one to commit as, and the status read after it names a conflicted file or a patch
    // not applied. Continuing is offered only while the model knows of neither, so a change from
    // outside must make one between the offer and that read. The journey "a continue git refuses at
    // its own step, over a file conflicted again, shows the conflict it left"
    // (test/journey_branches.zig) holds it.
    .{ .op_error = .{ .op = .@"Op.ContinueOperation", .@"error" = .@"Git.MergeConflict" } },
    // A switch that stashed the changes fails with nothing waiting, and the restore of the stash
    // after it conflicts (ADR 0218): a round needs a stash-and-switch whose push stashed, a switch git refuses, and a pop that
    // stops at a conflict with what the refused switch left. The journey "a switch that fails and
    // whose restore conflicts shows the conflicts, and keeps the stash" (test/journey_branches.zig)
    // holds it.
    .{ .op_error = .{ .op = .@"Op.StashAndCheckout", .@"error" = .@"Git.MergeConflict" } },
    // The comparison's button rebases over changes, and asks to stash them first (ADR 0210): a round
    // needs a comparison with commits to bring, the strategy Rebase picked in its menu, and changes
    // of the working tree when the button is pressed. The journey "the comparison's rebase over
    // changes asks to stash them first, and its merge asks nothing" (test/journey_history.zig)
    // holds it.
    .{ .case = .{ .route = .@"CompareMerge.Route", .case = 0 } },
};

fn isAccepted(p: Point) bool {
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
    var git: world.World = try .init(std.testing.allocator, j.app);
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
    j.send(.@"worktreeList.toggle", {});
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

test "an exploration keeps GitDesk's invariants and reaches every point but the accepted ones" {
    // The testing allocator records a stack trace with every allocation, which costs more than the
    // messages do. This one checks the same without the traces.
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("the exploration leaked");
    const gpa = safe.allocator();
    const maker: world.Maker = .{};
    const found = try S.explore(gpa, std.testing.io, &maker, &seeds, budget);
    defer found.coverage.deinit();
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
        std.debug.print("{s}", .{out.written()});
    }

    var wrong = false;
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
