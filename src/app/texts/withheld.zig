//! Why an action of a control is not offered, the control's help while it is dimmed: a sentence of
//! at most 75 characters, with no period, that says what to do where something can be done
//! (docs/adr/0230-the-ui-machine-and-its-format.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const M = core.M;
const t = core.t;
const must = uim.must;
const plural = @import("words.zig").plural;
const operationWords = @import("words.zig").operationWords;
const remote = @import("remote.zig");
const unrelated_histories = @import("history.zig").unrelated_histories;

/// Shown only in the list of repositories over the blank slate, which offers the actions of a
/// repository with none open.
const no_repository = "No repository is open";

/// While a call of the remote runs, the user's or one in the background.
const remote_busy = "Wait for the operation with the remote to finish";
/// While a rebase waits, which leaves HEAD on no branch.
const rebase_waits = "Continue or abort the rebase first";
/// On a branch without a commit.
const no_commits = "The branch has no commits yet: commit to it first";

/// Why the remote's button is not offered: while a call of the remote runs it says what its help
/// says then, and on a detached HEAD GitHub Desktop's words of its disabled button.
pub fn remoteActionWithheld(reason: t.RemoteActionWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .busy => remote.hang_on,
        .rebasing => "Rebase in progress",
        .detached => "Cannot publish detached HEAD",
    };
}

/// Why Fetch is not offered.
pub fn fetchWithheld(reason: t.FetchWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .noRemote => "The repository has no remote to fetch from",
        .busy => remote_busy,
    };
}

/// Why Pull is not offered.
pub fn pullWithheld(reason: t.PullWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .noRemote => "The repository has no remote to pull from",
        .busy => remote_busy,
        .rebasing => rebase_waits,
        .detached => "HEAD is detached: check out a branch to pull into it",
        .unborn => "The branch has no commits yet: commit to it and publish it first",
        .unpublished => "The branch is not published: publish it first",
        .upToDate => "The branch is up to date: there is nothing to pull",
        .ahead => "The remote has no commits to pull: push yours instead",
    };
}

/// Why Push is not offered.
pub fn pushWithheld(reason: t.PushWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .rebasing => rebase_waits,
        .detached => "HEAD is detached: check out a branch to push it",
        .unborn => no_commits,
        .busy => remote_busy,
        .upToDate => "The branch is up to date: there is nothing to push",
        .behind => "The remote has commits the branch doesn't: pull them first",
        .diverged => "The branch and its remote have diverged: pull first",
    };
}

/// Why Stash All Changes is not offered, with the operation that waits and the number of files
/// still `conflicted`.
pub fn stashWithheld(a: Allocator, reason: t.StashWithheld, operation: ?t.Operation, conflicted: u32) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .noChanges => "There are no changes to stash",
        .conflicted => resolveFirst(a, conflicted),
        .waiting => continueOrAbortFirst(a, operation),
        .notOnBranch => "Changes are stashed on a branch with a commit: check one out first",
    };
}

/// Why Create Patch… or Apply Patch… is not offered, the reasons of Apply Patch… being some of
/// those of Create Patch…, with the operation that waits and the number of files still `conflicted`.
pub fn patchFilesWithheld(
    a: Allocator,
    reason: t.ChangesPatchWithheld,
    operation: ?t.Operation,
    conflicted: u32,
) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .nothingIncluded => "No changes are included: check the files the patch is to hold",
        .conflicted => resolveFirst(a, conflicted),
        .waiting => continueOrAbortFirst(a, operation),
    };
}

/// Why Stash Checked Files is not offered, as `stashWithheld` says it, or no box is checked, or
/// every one is (docs/decisions.md).
pub fn stashCheckedWithheld(
    a: Allocator,
    reason: t.StashCheckedWithheld,
    operation: ?t.Operation,
    conflicted: u32,
) []const u8 {
    return switch (reason) {
        .noneChecked => "No file is checked: check the files to stash",
        .allChecked => "Every file is checked: Stash All Changes stashes them",
        inline else => |same| stashWithheld(a, @field(t.StashWithheld, @tagName(same)), operation, conflicted),
    };
}

/// That `operation`, which waits, is to be continued or aborted first: "Continue or abort the
/// merge first". The conflicts a command left that is over, which nothing continues, are resolved.
fn continueOrAbortFirst(a: Allocator, operation: ?t.Operation) []const u8 {
    const words = operationWords(operation orelse .conflictsLeft) orelse return "Resolve the conflicted files first";
    return must(a.print("Continue or abort {s} first", .{words.object}));
}

/// Why New Branch… is not offered.
pub fn createBranchWithheld(reason: t.CreateBranchWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .rebasing => rebase_waits,
        .unborn => "The branch has no commits yet: a new branch starts at a commit",
    };
}

/// Why Create Branch from Entry… and Reset to Entry… of the menu bar are not offered, with the
/// `operation` that waits.
pub fn entryWithheld(a: Allocator, comptime Reason: type, reason: Reason, operation: ?t.Operation) []const u8 {
    return switch (reason) {
        inline else => |r| if (comptime std.mem.eql(u8, @tagName(r), "waiting"))
            continueOrAbortFirst(a, operation)
        else
            "Select an entry of the reflog",
    };
}

/// Why Close Issue is not offered (docs/adr/0286-issues-are-an-area-of-the-window.md). The detail
/// shows it for an open issue alone.
pub fn closeIssueWithheld(reason: t.CloseIssueWithheld) []const u8 {
    return switch (reason) {
        .noIssue => no_issue,
        .closed => "The issue is closed",
        .openSubIssues => "A sub-issue is open: close the sub-issues first",
    };
}

/// Why Reopen Issue is not offered. The detail shows it for a closed issue alone.
pub fn reopenIssueWithheld(reason: t.ReopenIssueWithheld) []const u8 {
    return switch (reason) {
        .noIssue => no_issue,
        .open => "The issue is open",
        .closedAbove => "Its parent is closed: reopen the parent first",
    };
}

/// Why Sync Issues is not offered.
pub fn syncIssuesWithheld(reason: t.SyncIssuesWithheld) []const u8 {
    return switch (reason) {
        .noRemote => "The repository has no remote to sync the issues with",
        .busy => remote_busy,
    };
}

/// Why Edit Columns is not offered.
pub fn editColumnsWithheld(reason: t.EditColumnsWithheld) []const u8 {
    return switch (reason) {
        .unread => "The issues are not read yet",
        .overridden => "git's config sets issue.workflowStates, which overrides .gitissuez: " ++
            "edit the columns there",
    };
}

/// Shown nowhere: the detail of an issue shows only while one is selected.
const no_issue = "No issue is selected";

/// Why Rename… of the current branch is not offered.
pub fn renameBranchWithheld(reason: t.RenameBranchWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .rebasing => rebase_waits,
        .detached => "HEAD is detached: check out a branch to rename it",
        .unborn => no_commits,
        .defaultPublished => "The default branch is published and can't be renamed",
    };
}

/// Why Delete… of the current branch is not offered.
pub fn deleteBranchWithheld(reason: t.DeleteBranchWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .rebasing => rebase_waits,
        .detached => "HEAD is detached: check out a branch to delete it",
        .unborn => no_commits,
        .defaultBranch => "The default branch can't be deleted",
    };
}

/// Why Restack is not offered, with the `operation` that waits
/// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub fn restackWithheld(a: Allocator, reason: t.RestackWithheld, operation: ?t.Operation) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .waiting => continueOrAbortFirst(a, operation),
        .noParent => "The branch is stacked on no other: pick its parent in Parent Branch first",
        .inWorktree => "A branch of the stack is checked out in another worktree",
        .upToDate => "Each branch of the stack is on its parent already",
    };
}

/// Why `action`, a merge, a squash and merge or a rebase of the current branch, is not offered,
/// with the `operation` that waits.
pub fn mergeWithheld(a: Allocator, reason: t.MergeWithheld, action: M.Action, operation: ?t.Operation) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .rebasing => rebase_waits,
        .detached => if (action == .@"branch.rebase.open")
            "HEAD is detached: check out a branch to rebase it"
        else
            "HEAD is detached: check out a branch to merge into",
        .unborn => no_commits,
        .waiting => continueOrAbortFirst(a, operation),
    };
}

/// Why the commit is not offered, with the number of files still `conflicted`.
pub fn commitWithheld(a: Allocator, reason: t.CommitWithheld, conflicted: u32) []const u8 {
    return switch (reason) {
        .nothingIncluded => "Include one or more changed files to commit",
        .conflicted => resolveFirst(a, conflicted),
    };
}

/// Why continuing is not offered, for `reason`, with the number of files still `conflicted`; at a
/// patch not applied, a rebase's is a commit, as `operation` says
/// (docs/adr/index.md#0178).
pub fn continueWithheld(
    a: Allocator,
    reason: t.ContinueWithheld,
    operation: ?t.Operation,
    conflicted: u32,
) []const u8 {
    return switch (reason) {
        .nothingWaits => "Nothing waits to be continued",
        .conflictsLeft => "Nothing waits to be continued: resolving the last conflicted file ends this",
        .conflicted => resolveFirst(a, conflicted),
        .changesAtEditStop => "Commit or discard your changes to tracked files to continue the rebase",
        .patchNotApplied => if (operation == .rebase)
            "None of the commit's changes are applied: skip it instead"
        else
            "None of the patch's changes are applied: skip it instead",
    };
}

/// That the `conflicted` files are to be resolved first.
fn resolveFirst(a: Allocator, conflicted: u32) []const u8 {
    return must(a.print("Resolve {d} conflicted {s} first", .{ conflicted, plural(conflicted, "file", "files") }));
}

/// Why merging the branch compared is not offered, with the `operation` that waits.
pub fn mergeComparedWithheld(a: Allocator, reason: t.MergeComparedWithheld, operation: ?t.Operation) []const u8 {
    return switch (reason) {
        .notComparing => "Choose a branch to compare first",
        .waiting => continueOrAbortFirst(a, operation),
        .nothingBehind => "The current branch has every commit of the branch compared",
        .unrelated => unrelated_histories,
    };
}

/// Why comparing the current branch with another is not offered.
pub fn compareWithheld(reason: t.CompareWithheld) []const u8 {
    return switch (reason) {
        .showsOther => "Check out the branch shown to compare it with another",
        .noOtherBranch => "The repository has no other branch to compare with",
    };
}

/// Why an item of the menu Commit is not offered, for a reason of any of the conditions of the
/// commits selected, whose cases share their names (`t.ReorderWithheld` and the others), with the
/// `operation` that waits.
pub fn selectedCommitsWithheld(
    a: Allocator,
    comptime Reason: type,
    reason: Reason,
    operation: ?t.Operation,
) []const u8 {
    return switch (reason) {
        inline else => |r| if (comptime std.mem.eql(u8, @tagName(r), "waiting"))
            continueOrAbortFirst(a, operation)
        else
            comptime selectedCommitsWords(@tagName(r)),
    };
}

fn selectedCommitsWords(comptime name: []const u8) []const u8 {
    const words = .{
        .{ "moving", "Finish moving the commits first" },
        .{ "otherBranch", "Check out the branch shown to change its commits" },
        .{ "comparing", "Clear the comparison to change the history's commits" },
        .{ "searching", "Clear the search to change the history's commits" },
        .{ "fileHistory", "Show all commits to change the history's commits" },
        .{ "byAuthor", "Show everyone's commits to change the history's commits" },
        .{ "notOne", "Select one commit" },
        .{ "noneSelected", "Select the commits to reorder" },
        .{ "notHead", "Only the latest commit of the branch can be amended" },
        .{ "head", "The latest commit of the branch is checked out already" },
        .{ "pushed", "The remote has this commit: reset to one that is not pushed" },
        .{ "notRewritable", "A merge commit is in the way: reorder commits after the last merge" },
        .{ "afterMerge", "A merge commit is in the way: edit the message of a commit after the last merge" },
        .{ "untagged", "The commit has no tag" },
        .{ "merge", "A merge commit has no patch to save" },
        .{ "amending", "Finish amending the last commit first" },
        .{ "nothingIncluded", "Include one or more changed files to commit" },
        .{ "pastMerge", "A merge commit is in the way: fix up a commit after the last merge" },
        .{ "noFixups", "The branch has no fixup or squash commit to fold in" },
    };
    for (words) |w| if (std.mem.eql(u8, w[0], name)) return w[1];
    @compileError("no words for the reason " ++ name);
}

test "why continuing is not offered is worded for each reason, with the files still conflicted" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Nothing waits to be continued", continueWithheld(a, .nothingWaits, null, 0));
    try expectEqualStrings(
        "Nothing waits to be continued: resolving the last conflicted file ends this",
        continueWithheld(a, .conflictsLeft, .conflictsLeft, 1),
    );
    try expectEqualStrings("Resolve 1 conflicted file first", continueWithheld(a, .conflicted, .merge, 1));
    try expectEqualStrings("Resolve 3 conflicted files first", continueWithheld(a, .conflicted, .merge, 3));
    try expectEqualStrings(
        "Commit or discard your changes to tracked files to continue the rebase",
        continueWithheld(a, .changesAtEditStop, .rebase, 0),
    );
    try expectEqualStrings(
        "None of the patch's changes are applied: skip it instead",
        continueWithheld(a, .patchNotApplied, .am, 0),
    );
    try expectEqualStrings(
        "None of the commit's changes are applied: skip it instead",
        continueWithheld(a, .patchNotApplied, .rebase, 0),
    );
}
