//! The words of the dialogs with a form and of the dialogs that pick a branch: their titles and
//! buttons, and what they say a submit does.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const M = core.M;
const t = core.t;
const must = uim.must;
const plural = @import("words.zig").plural;
const listed = @import("words.zig").listed;
const compareMerge = @import("history.zig").compareMerge;

/// The title and the primary button of a dialog with a form, where they
/// have no values in them.
pub fn formDialog(comptime view: M.View) struct { []const u8, []const u8 } {
    return switch (view) {
        .CreateRepositoryDialog => .{ "Create a New Repository", "Create Repository" },
        .AddLocalRepositoryDialog => .{ "Add Local Repository", "Add Repository" },
        .CloneRepositoryDialog => .{ "Clone a Repository", "Clone" },
        .RepositorySettingsDialog => .{ "Repository Settings", "Save" },
        .CreateAliasDialog => .{ "Create Alias", "Create Alias" },
        .AddWorktreeDialog => .{ "Add Worktree", "Create Worktree" },
        .CreateBranchDialog => .{ "Create a Branch", "Create Branch" },
        .RenameBranchDialog => .{ "Rename Branch", "Rename" },
        .AddRemoteDialog => .{ "Add Remote", "Add Remote" },
        .AddSubmoduleDialog => .{ "Add Submodule", "Add Submodule" },
        .RenameRemoteDialog => .{ "Rename Remote", "Rename" },
        .EditRemoteUrlDialog => .{ "Edit Remote URL", "Save" },
        .CreateTagDialog => .{ "Create a Tag", "Create Tag" },
        .SquashDialog => .{ "Squash Commits", "Squash Commits" },
        .EditCommitMessageDialog => .{ "Edit Commit Message", "Save Message" },
        .GitFlowSetupDialog => .{ "Set Up Git-Flow", "Set Up" },
        .GitFlowStartDialog => .{ "Start", "Start" },
        .GitFlowFinishDialog => .{ "Finish", "Finish" },
        // Each change applies at once: no button saves.
        .CustomToolsDialog => .{ M.texts.custom_tools, "" },
        else => @compileError(@tagName(view) ++ " is no dialog with a form"),
    };
}

/// Which commit's message the dialog edits, by its name, and what saving it writes again: the
/// last commit alone, or that commit and those after it.
pub fn editMessageOf(a: Allocator, commit: []const u8, head: bool) []const u8 {
    if (head) return must(a.print("The message of {s}, the last commit, is amended.", .{commit}));
    return must(a.print("{s} and the commits after it are written again with the new message.", .{commit}));
}

/// The title and the primary button of the dialog that squashes `count` commits, the one they are
/// squashed into among them, as GitHub Desktop words its: "Squash 3 Commits".
pub fn squashCommits(a: Allocator, count: usize) []const u8 {
    return must(a.print("Squash {d} Commits", .{count}));
}

/// The primary button of the dialog that renames `branch`.
pub fn renameBranch(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("Rename {s}", .{branch}));
}

/// Where a new branch starts: at `commit`, by its name, or at the current branch, which it is
/// stacked on (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub fn newBranchBase(a: Allocator, branch: []const u8, commit: ?[]const u8) []const u8 {
    if (commit) |name| return must(a.print("Your new branch will be based on the commit {s}.", .{name}));
    return must(a.print(
        "Your new branch will be based on your currently checked out branch ({s}), and stacked on it.",
        .{branch},
    ));
}

// ---- git-flow (docs/adr/0300-branches-follow-a-workflow.md) ----

/// The title and the primary button of the setup of a repository set up for git-flow.
pub const edit_git_flow = "Edit Git-Flow";
pub const save_git_flow = "Save";

/// Where the setup is kept, and what Set Up makes.
pub const git_flow_kept = "Kept in the repository's Git config, where git flow and other apps that know " ++
    "git-flow read it. Set Up makes the development branch from the production branch where it is missing.";

/// A kind of git-flow's branches, in title case: "Feature".
pub fn gitFlowKind(kind: t.GitFlowKind) []const u8 {
    return switch (kind) {
        .feature => "Feature",
        .bugfix => "Bugfix",
        .release => "Release",
        .hotfix => "Hotfix",
    };
}

/// The title and the primary button of a Start of `kind`: "Start Feature".
pub fn startGitFlow(a: Allocator, kind: t.GitFlowKind) []const u8 {
    return must(a.print("Start {s}", .{gitFlowKind(kind)}));
}

/// Where a branch git-flow starts is made, `branch` while the sheet names it, and what follows.
pub fn gitFlowStarts(a: Allocator, branch: ?[]const u8, base: []const u8) []const u8 {
    const named = branch orelse "The branch";
    return must(a.print("{s} will be made from {s}, stacked on it, and checked out.", .{ named, base }));
}

/// The primary button of a Finish of `kind`: "Finish Feature".
pub fn finishGitFlow(a: Allocator, kind: t.GitFlowKind) []const u8 {
    return must(a.print("Finish {s}", .{gitFlowKind(kind)}));
}

/// The title of a Finish of the branch of `kind` named `name` after its prefix: "Finish Feature
/// “login”", as Tower names it.
pub fn finishGitFlowBranch(a: Allocator, kind: t.GitFlowKind, name: []const u8) []const u8 {
    return must(a.print("Finish {s} \u{201c}{s}\u{201d}", .{ gitFlowKind(kind), name }));
}

/// The item of a menu that opens that Finish: "Finish Feature “login”…".
pub fn finishGitFlowItem(a: Allocator, kind: t.GitFlowKind, name: []const u8) []const u8 {
    return must(a.print("{s}\u{2026}", .{finishGitFlowBranch(a, kind, name)}));
}

/// What a Finish does: `branch` merged into `base`; for a release and a hotfix, `base` tagged and
/// the tag merged into `tagInto`; and the branch deleted where `deletes` says so.
pub fn gitFlowFinishes(
    a: Allocator,
    branch: []const u8,
    base: []const u8,
    tagInto: ?[]const u8,
    deletes: bool,
) []const u8 {
    const into = tagInto orelse {
        if (deletes) return must(a.print("Merges {s} into {s} and deletes it.", .{ branch, base }));
        return must(a.print("Merges {s} into {s}.", .{ branch, base }));
    };
    const then = if (deletes) ", and deletes the branch" else "";
    return must(a.print("Merges {s} into {s} and tags it, merges the tag into {s}{s}.", .{ branch, base, into, then }));
}

/// That renaming the published `branch` leaves the branch of the remote as it is.
pub fn renameKeepsRemote(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("{s} is on the remote. Renaming it here doesn't rename the branch on the remote.", .{branch}));
}

/// What renaming the remote `remote` renames with it.
pub fn renameRemote(a: Allocator, remote: []const u8) []const u8 {
    return must(a.print(
        "The branches of {s}, and the local branches that track them, follow it to its new name.",
        .{remote},
    ));
}

/// Which remote's URL the dialog edits, and what uses it.
pub fn remoteUrlOf(a: Allocator, remote: []const u8) []const u8 {
    return must(a.print("The URL {s} is fetched from and pushed to.", .{remote}));
}

/// Which commit a new tag is added to, by its name.
pub fn tagAt(a: Allocator, commit: []const u8) []const u8 {
    return must(a.print("The tag will be added to {s}.", .{commit}));
}

/// Why the repository settings matter while the repository has no remote.
pub const no_remote = "This repository has no remote. Enter the URL of one to push and pull.";

/// Why the repository settings opened from the remote's button or Push, where the repository has
/// no remote: `branch` is published once its URL is saved.
pub fn noRemoteToPublish(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print(
        "This repository has no remote. Enter the URL of one, and {s} is published to it once you save.",
        .{branch},
    ));
}

/// The primary button of the repository settings that publish the branch once they are saved.
pub const save_and_publish = "Save and Publish Branch";

/// The title and the primary button of the alias dialog, for a repository that has an alias
/// (docs/adr/index.md#0172).
pub const edit_alias = "Edit Alias";
pub const save_alias = "Save";

/// The title of a dialog that picks a branch for `current`.
pub fn mergeInto(a: Allocator, current: []const u8) []const u8 {
    return must(a.print("Merge into {s}", .{current}));
}

pub fn rebaseTitle(a: Allocator, current: []const u8) []const u8 {
    return must(a.print("Rebase {s}", .{current}));
}

pub const start_rebase = "Start Rebase";

/// The title of the dialog that picks the commit of its menu onto a branch, and its button, in
/// title case as a dialog's title is in macOS, with GitHub Desktop's "Cherry-pick" of its macOS
/// menus.
pub const cherry_pick_title = "Cherry-pick 1 Commit to a Branch";
pub const cherry_pick_button = "Cherry-pick 1 Commit";

/// What a merge of `picked` into `current` does, as `how` says, with the commits `counts` says
/// `picked` brings, as GitHub Desktop's `MergeChooseBranchDialog` counts them; without counts, what
/// it does alone.
pub fn mergeStatus(
    a: Allocator,
    how: t.MergeOrSquash,
    picked: []const u8,
    current: []const u8,
    counts: ?t.AheadBehind,
) []const u8 {
    const counted = counts orelse return switch (how) {
        .merge => must(a.print("This will merge {s} into {s}", .{ picked, current })),
        .squash => must(a.print("This will squash the commits of {s} into one commit on {s}", .{ picked, current })),
    };
    if (counted.behind == 0) return upToDate(a, current, picked);
    return compareMerge(a, switch (how) {
        .merge => .merge,
        .squash => .squash,
    }, counted.behind, counted.ahead, picked, current);
}

/// What a rebase of `current` onto `base` does, with the commits `counts` says each has, as GitHub
/// Desktop's `RebaseChooseBranchDialog` words it; without counts, what it does alone.
pub fn rebaseStatus(a: Allocator, current: []const u8, base: []const u8, counts: ?t.AheadBehind) []const u8 {
    const counted = counts orelse
        return must(a.print("This will update {s} by applying its commits on top of {s}", .{ current, base }));
    if (counted.behind == 0) return upToDate(a, current, base);
    if (counted.ahead == 0) return must(a.print("This will fast-forward {s} by {d} {s} to match {s}", .{
        current, counted.behind, plural(counted.behind, "commit", "commits"), base,
    }));
    return must(a.print("This will update {s} by applying its {d} {s} on top of {s}", .{
        current, counted.ahead, plural(counted.ahead, "commit", "commits"), base,
    }));
}

/// `current` has every commit of `other`: "main is already up to date with feature".
pub fn upToDate(a: Allocator, current: []const u8, other: []const u8) []const u8 {
    return must(a.print("{s} is already up to date with {s}", .{ current, other }));
}

/// What picking `commit`, by its name, onto `branch` does.
pub fn cherryPickStatus(a: Allocator, commit: []const u8, branch: []const u8) []const u8 {
    return must(a.print("This will apply {s} to {s}", .{ commit, branch }));
}

// ---- the review of the branches ----

/// The title of the dialog that reviews the branches, as Tower names its Branches Review, in the
/// words of the menu's item (docs/decisions.md).
pub const review_branches = "Review Branches";

/// What the review lists, and what deleting does: the branches fully merged into `default`, and
/// those without a commit for six months; a branch is deleted here, and its branch on a remote
/// stays.
pub fn reviewMessage(a: Allocator, default: []const u8) []const u8 {
    return must(a.print(
        "These branches are fully merged into {s}, or have had no commit for six months. " ++
            "The branches picked are deleted here; a branch of a remote stays.",
        .{default},
    ));
}

/// What the review says where it lists no branch.
pub fn reviewEmpty(a: Allocator, default: []const u8) []const u8 {
    return must(a.print("No branch is fully merged into {s}, and none is stale.", .{default}));
}

/// The primary button of the review, with `count` branches picked: "Delete 2 Branches".
pub fn deleteBranches(a: Allocator, count: usize) []const u8 {
    if (count == 0) return "Delete Branches";
    return must(a.print("Delete {d} {s}", .{ count, plural(count, "Branch", "Branches") }));
}

/// The warning under the review's list while branches not fully merged into `default`,
/// `unmerged`, are picked: deleting them loses what `default` lacks of them, as GitDesk's
/// confirmation of a branch's deletion says it can't be undone.
pub fn reviewUnmerged(a: Allocator, unmerged: []const []const u8, default: []const u8) []const u8 {
    return must(a.print("{s} {s} not fully merged into {s}: deleting {s} loses the commits {s} " ++
        "doesn't have. This action cannot be undone.", .{
        listed(a, unmerged),
        plural(unmerged.len, "is", "are"),
        default,
        plural(unmerged.len, "it", "them"),
        default,
    }));
}
