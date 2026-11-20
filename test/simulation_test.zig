//! Explores GitDesk: rounds of the app core against the fake git, each from a
//! prefix that reached something new, with the invariants checked after every
//! message (docs/architecture-simulation.md). The test fails on a violation,
//! a point the maker names as one no round can reach and a round reached among
//! them, and on a point no round reached that it does not accept.

const std = @import("std");
const options = @import("simulation_options");
const machine = @import("gitdesk_machine");
const world = @import("gitdesk_world.zig");
const S = world.S;
const Point = S.Point;

/// The seeds of the exploration `zig build test` runs, each on a thread of its own, and the budget
/// of each (docs/adr/index.md#0180).
/// `zig build test -Dthin=N` prints the points fewer than N seeds reached.
const seeds = [_]u64{ 2, 3, 4, 5 };
const budget: S.Budget = .{ .rounds = 10000, .messages = 100 };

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
    // The menu of the gutter of a commit's diff: a round needs a file of the commit selected in the
    // history, whose path the world draws from the changes of the working tree, so a commit of a
    // change first, then the commit, then its file. The actions of windows, their opening, closing
    // and the settings and About among them, spread the budget, and no seed of it reaches the menu.
    // The journey "the menu of the gutter of a commit's diff names the commit, whose tag it copies"
    // (test/journey_history.zig) holds the menu and the copies of the commit; the actions every
    // menu of the window offers are held over other views, an alias removed by "the Repository
    // menu gives the repository open an alias, and removes it" (test/journey_dialogs.zig), the
    // branch shown checked out by "a branch shown is checked out by the menu bar, follows a switch
    // away, a rename and a deletion" (test/journey_history.zig).
    .{ .action = .{ .view = .HistoryView, .action = .@"commitDiff.gutter.contextMenu" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"commit.copySha" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"repository.alias.remove" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"branch.checkoutSelected" } },
    // A restore of a stash and a revert that stop at a conflict: a round needs a stash, or a commit
    // to revert, whose lines meet a change of the working tree, which the same thinning leaves to
    // the journeys "a restored stash that conflicts leaves conflicts, which end with the last one
    // resolved" and "a revert that stops at a conflict shows its conflicts, and is continued or
    // aborted" (test/journey_branches.zig).
    .{ .op_error = .{ .op = .@"Op.RestoreStash", .@"error" = .@"Git.MergeConflict" } },
    .{ .op_error = .{ .op = .@"Op.RevertCommit", .@"error" = .@"Git.MergeConflict" } },
    // A clone, a create or an add opens in the window it was made in (ADR 0239), so a round that
    // makes one leaves the history it built there, and fewer rounds go deep. A rebase confirmed
    // over a base that went while its warning was open, and a reorder dragged in the history that
    // stops at a conflict, are left to the journeys "a base edited under the warning about the
    // force push to one that doesn't exist fails the rebase" (test/journey_branches.zig) and "a
    // reorder that stops at a conflict shows the conflicts it left" (test/journey_history.zig).
    .{ .op_error = .{ .op = .@"Op.Rebase", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.ReorderCommits", .@"error" = .@"Git.MergeConflict" } },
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
