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
const never = welcome ++ form_invalid ++ conflicts ++ prompts ++ own_view ++ path_or_sha;

/// The points the test accepts as not reached.
const accepted = never ++ unreached;

/// The fake git has finished the welcome and knows who the user is, so the
/// welcome never shows.
const welcome = [_]Point{
    .{ .view = .WelcomeConfigureGit },
    .{ .action = .{ .view = .WelcomeConfigureGit, .action = .@"app.quit" } },
    .{ .action = .{ .view = .WelcomeConfigureGit, .action = .@"dialog.submit" } },
    .{ .case = .{ .route = .@"App.Route", .case = 0 } },
    .{ .asked = .@"State.Welcomed" },
    .{ .result = .@"State.Welcomed" },
    .{ .failed = .@"State.Welcomed" },
    .{ .ended = .@"Op.CompleteWelcome" },
    .{ .op_error = .{ .op = .@"Op.CompleteWelcome", .@"error" = .@"Form.Invalid" } },
};

/// An action that submits a form is available only while the form is valid,
/// and nothing changes it before the app core checks it again.
const form_invalid = [_]Point{
    .{ .op_error = .{ .op = .@"Op.AddLocalRepository", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.AddWorktree", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.AmendCommit", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.CherryPick", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.CloneRepository", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.CreateBranch", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.CreateRepository", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.CreateTag", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.Merge", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.Rebase", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.RenameBranch", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.SaveAppSettings", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.SaveRepositorySettings", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.SetRepositoryAlias", .@"error" = .@"Form.Invalid" } },
};

/// Only a merge of the branch `side` stops at a conflict in the fake git, and
/// a merge in progress can only be continued without conflicts.
const conflicts = [_]Point{
    .{ .op_error = .{ .op = .@"Op.CherryPick", .@"error" = .@"Git.MergeConflict" } },
    .{ .op_error = .{ .op = .@"Op.ContinueOperation", .@"error" = .@"Git.MergeConflict" } },
    .{ .op_error = .{ .op = .@"Op.Pull", .@"error" = .@"Git.MergeConflict" } },
    .{ .op_error = .{ .op = .@"Op.Rebase", .@"error" = .@"Git.MergeConflict" } },
    .{ .op_error = .{ .op = .@"Op.ReorderCommits", .@"error" = .@"Git.MergeConflict" } },
    .{ .op_error = .{ .op = .@"Op.RestoreStash", .@"error" = .@"Git.MergeConflict" } },
    .{ .op_error = .{ .op = .@"Op.RevertCommit", .@"error" = .@"Git.MergeConflict" } },
    .{ .op_error = .{ .op = .@"Op.SquashCommits", .@"error" = .@"Git.MergeConflict" } },
};

/// The world's changes from outside turn off four prompts, and these three
/// stay on.
const prompts = [_]Point{
    .{ .otherwise = .@"Prompt.CheckoutCommit" },
    .{ .otherwise = .@"Prompt.DiscardStash" },
    .{ .otherwise = .@"Prompt.RemoveWorktree" },
};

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
/// git from them: most need a state of the repository, such as a tag on the
/// selected commit, a merge in progress or an unpublished branch, while a
/// rarely opened view is open, and rounds reach most of them with ten times the
/// budget, which `zig build test` doesn't run. A round may reach one: which of
/// them a budget reaches changes with the app core, the machine and the simulator.
const unreached = [_]Point{
    .{ .action = .{ .view = .BranchContextMenu, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .BranchContextMenu, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .BranchContextMenu, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .BranchContextMenu, .action = .@"remote.forcePush" } },
    .{ .action = .{ .view = .BranchContextMenu, .action = .@"stash.show" } },
    .{ .action = .{ .view = .ChangedFileContextMenu, .action = .@"branch.delete.open" } },
    .{ .action = .{ .view = .ChangedFileContextMenu, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .ChangedFileContextMenu, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .ChangedFileContextMenu, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .ChangedFileContextMenu, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .ChangedFileContextMenu, .action = .@"remote.forcePush" } },
    .{ .action = .{ .view = .ChangesFilterPopover, .action = .@"branch.delete.open" } },
    .{ .action = .{ .view = .ChangesFilterPopover, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .ChangesFilterPopover, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .ChangesFilterPopover, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .ChangesFilterPopover, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .ChangesFilterPopover, .action = .@"remote.forcePush" } },
    .{ .action = .{ .view = .ChangesFilterPopover, .action = .@"stash.show" } },
    .{ .action = .{ .view = .ChangesView, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .CommitContextMenu, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .CommitContextMenu, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .CommitContextMenu, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .CommittedFileContextMenu, .action = .@"branch.delete.open" } },
    .{ .action = .{ .view = .CommittedFileContextMenu, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .CommittedFileContextMenu, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .CommittedFileContextMenu, .action = .@"stash.show" } },
    .{ .action = .{ .view = .CreateAliasDialog, .action = .@"dialog.submit" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"branch.delete.open" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"remote.forcePush" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"remote.pull" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"remote.push" } },
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"stash.show" } },
    .{ .action = .{ .view = .DiffSettingsPopover, .action = .@"branch.delete.open" } },
    .{ .action = .{ .view = .DiffSettingsPopover, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .DiffSettingsPopover, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .DiffSettingsPopover, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .DiffSettingsPopover, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .DiffTextContextMenu, .action = .@"branch.delete.open" } },
    .{ .action = .{ .view = .DiffTextContextMenu, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .DiffTextContextMenu, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .DiffTextContextMenu, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .RemoteActionMenu, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .ReorderMode, .action = .@"branch.delete.open" } },
    .{ .action = .{ .view = .ReorderMode, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .ReorderMode, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .ReorderMode, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .ReorderMode, .action = .@"stash.show" } },
    .{ .action = .{ .view = .RepositoryContextMenu, .action = .@"branch.delete.open" } },
    .{ .action = .{ .view = .RepositoryContextMenu, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .RepositoryContextMenu, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .RepositoryContextMenu, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .RepositoryContextMenu, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .RepositoryContextMenu, .action = .@"remote.forcePush" } },
    .{ .action = .{ .view = .RepositoryContextMenu, .action = .@"remote.push" } },
    .{ .action = .{ .view = .StashView, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"branch.delete.open" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"branch.publish" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"branch.updateFromDefault" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"commit.copyTag" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"conflicts.view" } },
    .{ .action = .{ .view = .WorktreeContextMenu, .action = .@"remote.forcePush" } },
    .{ .action = .{ .view = .WorktreeListFoldout, .action = .@"conflicts.view" } },
    .{ .asked = .@"File.Write" },
    .{ .asked = .@"State.Rename" },
    .{ .case = .{ .route = .@"Commit.Route", .case = 0 } },
    .{ .ended = .@"Op.AmendCommit" },
    .{ .ended = .@"Op.SetRepositoryAlias" },
    .{ .failed = .@"File.Write" },
    .{ .failed = .@"State.Rename" },
    .{ .op_error = .{ .op = .@"Op.Commit", .@"error" = .@"Form.Invalid" } },
    .{ .otherwise = .@"Amend.Route" },
    .{ .otherwise = .@"Prompt.DiscardChanges" },
    .{ .otherwise = .@"Prompt.ForcePush" },
    .{ .otherwise = .@"Rebase.Route" },
    .{ .result = .@"File.Write" },
    .{ .result = .@"State.Rename" },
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
