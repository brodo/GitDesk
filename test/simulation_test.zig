//! Explores GitDesk: rounds of the app core against the fake git, each from a
//! prefix that reached something new, with the invariants checked after every
//! message (docs/architecture.md, section 5.1). The test fails on a violation,
//! on a point no round reached that it does not accept, and on a point a round
//! reached that it says none can.

const std = @import("std");
const world = @import("gitdesk_world.zig");
const M = @import("gitdesk_app").M;
const S = world.S;
const Point = S.Point;

/// The seed of the exploration `zig build test` runs, and its budget.
const seed = 1;
const budget: S.Budget = .{ .rounds = 2000, .messages = 20 };

/// The points no round can reach, by why. One that a round reaches fails the test.
const never = own_view ++ path_or_sha;

/// The points the test accepts as not reached.
const accepted = never ++ unreached;

/// An action that opens the view it is in is not available there.
const own_view = [_]Point{
    .{ .action = .{ .view = .ChangesView, .action = .@"view.changes" } },
    .{ .action = .{ .view = .HistoryView, .action = .@"view.history" } },
    .{ .action = .{ .view = .StashView, .action = .@"stash.show" } },
};

/// The actions on a file need a `path` in the view's params, and copying a
/// commit's sha a `sha`, which these views don't have.
const path_or_sha = each(&.{
    .BranchContextMenu,     .BranchListFoldout, .ChangesFilterPopover, .ChangesView,         .DiffSettingsPopover,
    .DiffTextContextMenu,   .HistoryView,       .RemoteActionMenu,     .ReorderMode,         .RepositoryContextMenu,
    .RepositoryListFoldout, .StashView,         .WorktreeContextMenu,  .WorktreeListFoldout,
}, &(file_actions ++ .{.@"commit.copySha"})) ++
    each(&.{ .ChangedFileContextMenu, .CommittedFileContextMenu, .DiffGutterContextMenu }, &.{.@"commit.copySha"}) ++
    each(&.{.CommitContextMenu}, &file_actions);

const file_actions = [_]M.Action{
    .@"file.reveal",
    .@"file.openInEditor",
    .@"file.openDefault",
    .@"file.copyPath",
    .@"file.copyRelativePath",
};

/// Points no round of this budget reached, though nothing found keeps the fake
/// git from them: actions of the worktree's context menu that need a branch
/// that is unpublished, behind or diverged, and copying a tag from it or from
/// the diff gutter's menu; amending a commit, a pushed one among them; checking
/// out a commit; removing a worktree, and a removal that fails; a checkout that
/// stashes the changes; discarding the changes of a file the last commit has; a
/// revert that succeeds, fails or stops at a conflict, and an operation
/// continued into a conflict again; a form that turns invalid under the dialog
/// that confirms a rebase or a commit; a write that fails while a repository is
/// created; and four prompts turned off. A round may reach one:
/// which of them a budget reaches changes with the app core, the machine, the
/// simulator and the fake git.
const unreached = [_]Point{
    .{ .view = .AmendRequiresForcePushDialog },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"remote.forcePush" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"remote.pull" } },
    .{ .action = .{ .view = .AmendRequiresForcePushDialog, .action = .@"dialog.submit" } },
    .{ .action = .{ .view = .AmendRequiresForcePushDialog, .action = .@"dialog.cancel" } },
    .{ .view = .ConfirmCheckoutCommitDialog },
    .{ .view = .ConfirmRemoveWorktreeDialog },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .ConfirmCheckoutCommitDialog, .action = .@"dialog.submit" } },
    .{ .action = .{ .view = .ConfirmCheckoutCommitDialog, .action = .@"dialog.cancel" } },
    .{ .action = .{ .view = .ConfirmRemoveWorktreeDialog, .action = .@"dialog.submit" } },
    .{ .action = .{ .view = .ConfirmRemoveWorktreeDialog, .action = .@"dialog.cancel" } },
    .{ .case = .{ .route = .@"Commit.Route", .case = 0 } },
    .{ .case = .{ .route = .@"Amend.Route", .case = 0 } },
    .{ .case = .{ .route = .@"Prompt.CheckoutCommit", .case = 0 } },
    .{ .case = .{ .route = .@"Prompt.RemoveWorktree", .case = 0 } },
    .{ .otherwise = .@"Checkout.Route" },
    .{ .otherwise = .@"Amend.Route" },
    .{ .otherwise = .@"Prompt.DiscardChanges" },
    .{ .otherwise = .@"Prompt.UndoCommit" },
    .{ .result = .@"Git.RestoreFile" },
    .{ .result = .@"Git.CheckoutDetached" },
    .{ .failed = .@"Git.WorktreeRemove" },
    .{ .ended = .@"Op.CheckoutCommit" },
    .{ .ended = .@"Op.AmendCommit" },
    .{ .ended = .@"Op.RevertCommit" },
    .{ .failed = .@"File.Write" },
    .{ .failed = .@"Git.Revert" },
    .{ .op_error = .{ .op = .@"Op.Commit", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.ContinueOperation", .@"error" = .@"Git.MergeConflict" } },
    .{ .op_error = .{ .op = .@"Op.Rebase", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.RevertCommit", .@"error" = .@"Git.MergeConflict" } },
    .{ .otherwise = .@"Prompt.CheckoutCommit" },
    .{ .otherwise = .@"Prompt.RemoveWorktree" },
    .{ .result = .@"Git.Revert" },
};

/// Each of `actions` in each of `views`.
fn each(comptime views: []const M.View, comptime actions: []const M.Action) [views.len * actions.len]Point {
    var out: [views.len * actions.len]Point = undefined;
    for (views, 0..) |view, i| {
        for (actions, 0..) |action, k| out[i * actions.len + k] = .{ .action = .{ .view = view, .action = action } };
    }
    return out;
}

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
