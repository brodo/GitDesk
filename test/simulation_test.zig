//! Explores GitDesk: rounds of the app core against the fake git, each from a
//! prefix that reached something new, with the invariants checked after every
//! message (docs/architecture.md, section 5.1). The test fails on a violation,
//! on a point no round reached that it does not accept, and on a point a round
//! reached that it says none can.

const std = @import("std");
const world = @import("gitdesk_world.zig");
const S = world.S;
const Point = S.Point;

/// The seed of the exploration `zig build test` runs, and its budget.
const seed = 2;
const budget: S.Budget = .{ .rounds = 2000, .messages = 20 };

/// The points no round can reach, by why. One that a round reaches fails the test.
const never = own_view;

/// The points the test accepts as not reached.
const accepted = never ++ unreached;

/// An action that opens the view it is in is not available there. The
/// machine has no point for one whose condition reads nothing but the view;
/// that of `stash.show` also reads whether there is a stash.
const own_view = [_]Point{
    .{ .action = .{ .view = .StashView, .action = .@"stash.show" } },
};

/// Points no round of this budget reached, though nothing found keeps the fake
/// git from them: force pushing, publishing a branch, viewing the conflicts and
/// copying a tag from a worktree's context menu; amending a commit, and
/// beginning to amend one that is not pushed; a prompt to check out a commit,
/// to undo a commit or to remove a worktree that is turned off; restoring a
/// file that ends with a result; resetting to a commit, which ends with a
/// result and ends the call; a revert that stops at a conflict; and a form
/// that turns invalid under the dialog that confirms a rebase. A round may
/// reach one: which of them a budget reaches changes with the app core, the
/// machine, the simulator and the fake git.
const unreached = [_]Point{
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"remote.forcePush" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"commit.copyTag" } },
    .{ .case = .{ .route = .@"Commit.Route", .case = 0 } },
    .{ .otherwise = .@"Amend.Route" },
    .{ .otherwise = .@"Prompt.CheckoutCommit" },
    .{ .otherwise = .@"Prompt.UndoCommit" },
    .{ .otherwise = .@"Prompt.RemoveWorktree" },
    .{ .result = .@"Git.RestoreFile" },
    .{ .result = .@"Git.ResetMixed" },
    .{ .ended = .@"Op.AmendCommit" },
    .{ .ended = .@"Op.ResetToCommit" },
    .{ .op_error = .{ .op = .@"Op.Rebase", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.RevertCommit", .@"error" = .@"Git.MergeConflict" } },
};

fn isAccepted(p: Point) bool {
    for (accepted) |a| if (std.meta.eql(a, p)) return true;
    return false;
}

test "the accepted points are points of the machine, each once" {
    for (accepted, 0..) |a, i| {
        const known = for (S.points) |p| {
            if (std.meta.eql(a, p)) break true;
        } else false;
        if (!known) std.debug.print("not a point of the machine: {f}\n", .{a});
        try std.testing.expect(known);
        for (accepted[0..i]) |b| try std.testing.expect(!std.meta.eql(a, b));
    }
}

test "an exploration keeps GitDesk's invariants and reaches every point but the accepted ones" {
    // The testing allocator records a stack trace with every allocation, which costs more than the
    // messages do. This one checks the same without the traces.
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("the exploration leaked");
    const gpa = safe.allocator();
    const maker: world.Maker = .{ .gpa = gpa };
    const found = try S.explore(gpa, &maker, seed, budget);
    defer found.coverage.deinit();
    if (found.violation) |v| {
        const short = try S.shrink(gpa, &maker, v, 400);
        defer short.deinit();
        std.debug.print("{f}\n  the shortest session found has {d} messages:\n", .{ short, short.log.len });
        for (short.log) |line| std.debug.print("  {s}\n", .{line});
        return error.TestUnexpectedViolation;
    }

    var wrong = false;
    for (found.coverage.missed) |p| if (!isAccepted(p)) {
        if (!wrong) std.debug.print("points no round reached, which the test doesn't accept:\n", .{});
        wrong = true;
        std.debug.print("    {f},\n", .{p});
    };
    var reached = false;
    for (never) |p| if (found.coverage.has(p)) {
        if (!reached) std.debug.print("points a round reached, which the test says none can:\n", .{});
        reached = true;
        std.debug.print("    {f},\n", .{p});
    };
    if (wrong or reached) {
        std.debug.print("{d} points, {d} reached\n", .{ S.points.len, found.coverage.reached.len });
        return error.TestUnexpectedCoverage;
    }
}
