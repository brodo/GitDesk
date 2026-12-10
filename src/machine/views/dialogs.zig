//! The dialogs that act on the repository open: its alias, a new issue, a worktree, its branches,
//! a merge, a rebase, a tag, a cherry-pick, a squash, an amend, a push the remote refused, and its
//! conflicts.

const uim = @import("uim");
const t = @import("../../types.zig");

/// The app became active again: a dialog over the repository open reads its status, as the views
/// that take the global actions do, since what it shows, the conflicts among it, may have changed
/// behind the window's back. Each dialog over a repository but git's questions takes it.
pub const activated: uim.def.Action = .{
    .name = .@"app.activated",
    .do = .to(.@"Op.RefreshStatus"),
    .when = .repositoryOpen,
};

/// A branch picked in the dialog of a merge or of a rebase: the edit of its field sends it, and git
/// works out whether a merge of it would conflict (`Op.PreviewMerge`,
/// docs/adr/0298-an-edit-of-a-field-sends-an-action.md).
const preview: uim.def.Action = .{
    .name = .@"dialog.branch.select",
    .on_edit = .branch,
    .do = .to(.@"Op.PreviewMerge"),
    .payload = t.Branch,
};

pub const views: []const uim.def.View = &.{
    // † Give the repository open a display alias in the list. The field starts with the alias it
    // has (ADR 0172).
    .{
        .name = .CreateAliasDialog,
        .kind = .dialog,
        .form = .CreateAliasDialog,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.SetRepositoryAlias"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // The sheet New Issue: a title, a description, its labels, milestone, parent and the issues
    // that block it. The issue made is selected
    // (docs/adr/0286-issues-are-an-area-of-the-window.md).
    .{
        .name = .NewIssueDialog,
        .kind = .dialog,
        .form = .NewIssueDialog,
        .view_model = t.NewIssueModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.CreateIssue"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            // What the description holds before its caret, with each keystroke, which the model's
            // `completion` completes; and the list closed (docs/decisions.md).
            .{ .name = .@"issue.new.complete", .do = .to(.@"Op.Complete"), .payload = t.CompletionAt },
            .{ .name = .@"issue.new.completion.close", .do = .to(.@"Op.Complete") },
            activated,
        },
    },
    // Edit Columns: the workflow states the settings name, a column each of the board, renamed in
    // place, added, removed and moved; Save writes them to the work tree's `.gitissuez` and moves
    // the issues of a state renamed, as git-native-issuez's setup writes them (docs/decisions.md).
    .{
        .name = .EditColumnsDialog,
        .kind = .dialog,
        .form = .EditColumnsDialog,
        .view_model = t.EditColumnsModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.EditWorkflowStates"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            // + under the list: a state, last, which its row names at once.
            .{ .name = .@"issues.columns.add", .do = .to(.@"Op.EditColumns") },
            // − under the list: the row selected.
            .{ .name = .@"issues.columns.remove", .do = .to(.@"Op.EditColumns"), .payload = t.ColumnChoice },
            // Move Up, Move Down and a row dragged to a place among the others.
            .{ .name = .@"issues.columns.move", .do = .to(.@"Op.EditColumns"), .payload = t.ColumnMove },
            activated,
        },
    },
    // Worktree name, local path, branch name.
    .{
        .name = .AddWorktreeDialog,
        .kind = .dialog,
        .form = .AddWorktreeDialog,
        .params = t.MaybeBranch,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.AddWorktree"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // New branch from the current branch (or from a commit). The core sanitizes the name. Opened
    // from the cherry-pick dialog, it picks that dialog's commit onto the branch it makes.
    .{
        .name = .CreateBranchDialog,
        .kind = .dialog,
        .form = .CreateBranchDialog,
        .params = t.NewBranchParams,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"CreateBranch.Route"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Uncommitted changes: leave them on the current branch (stash) or bring them along. It
    // names the local branch that is checked out (params: branch, and the remote of a remote's).
    .{
        .name = .SwitchBranchDialog,
        .kind = .dialog,
        .params = t.CheckoutParams,
        .view_model = t.SwitchBranchModel,
        .actions = &.{
            .{
                .name = .@"branch.switch.submit",
                .do = .to(.@"SwitchBranch.Route"),
                .payload = t.SwitchBranchChoice,
            },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Rename the branch (warns that the remote branch is not renamed).
    .{
        .name = .RenameBranchDialog,
        .kind = .dialog,
        .form = .RenameBranchDialog,
        .params = t.MaybeBranch,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.RenameBranch"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Add a remote: its name, proposed as origin where the repository has none, and its URL.
    .{
        .name = .AddRemoteDialog,
        .kind = .dialog,
        .form = .AddRemoteDialog,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.AddRemote"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Set Up Git-Flow and Edit Git-Flow: git-flow's branches and prefixes, as `git flow init`
    // asks for them (docs/adr/0300-branches-follow-a-workflow.md).
    .{
        .name = .GitFlowSetupDialog,
        .kind = .dialog,
        .form = .GitFlowSetupDialog,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.SetUpGitFlow"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Start Feature and the others: the name of the branch after the prefix of its kind.
    .{
        .name = .GitFlowStartDialog,
        .kind = .dialog,
        .form = .GitFlowStartDialog,
        .params = t.GitFlowStart,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.StartGitFlowBranch"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Finish Feature and the others: the branch of the menu, else the one checked out, merged into
    // its base, and deleted where the box says so.
    .{
        .name = .GitFlowFinishDialog,
        .kind = .dialog,
        .form = .GitFlowFinishDialog,
        .params = t.MaybeBranch,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.FinishGitFlowBranch"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Add a submodule: the URL of the repository it clones, and its path in the working tree, as
    // Tower's Add Submodule asks (docs/decisions.md).
    .{
        .name = .AddSubmoduleDialog,
        .kind = .dialog,
        .form = .AddSubmoduleDialog,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.AddSubmodule"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Rename the remote of the menu it was opened from, with its branches and the upstreams on it.
    .{
        .name = .RenameRemoteDialog,
        .kind = .dialog,
        .form = .RenameRemoteDialog,
        .params = t.Remote,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.RenameRemote"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Edit the URL of the remote of the menu it was opened from, which the field opens with.
    .{
        .name = .EditRemoteUrlDialog,
        .kind = .dialog,
        .form = .EditRemoteUrlDialog,
        .params = t.Remote,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.EditRemoteUrl"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Delete the branch, optionally on the remote too.
    .{
        .name = .DeleteBranchDialog,
        .kind = .dialog,
        .params = t.MaybeBranch,
        .view_model = t.DeleteBranchModel,
        .actions = &.{
            .{ .name = .@"branch.delete.submit", .do = .to(.@"Op.DeleteBranch"), .payload = t.DeleteBranchChoice },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // The review of the branches, as Tower's Branches Review: the local branches fully merged into
    // the default one and those stale, each with a box that picks it, and a button that deletes
    // those picked; it warns where one not fully merged is (docs/decisions.md).
    .{
        .name = .BranchesReviewDialog,
        .kind = .dialog,
        .view_model = t.BranchesReviewModel,
        .actions = &.{
            .{ .name = .@"branchesReview.toggle", .do = .to(.@"Op.ToggleReviewPick"), .payload = t.Branch },
            .{ .name = .@"branchesReview.delete", .do = .to(.@"Op.DeleteBranches"), .when = .reviewHasPicks },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Pick a branch to merge into the current branch; split button picks the strategy (params:
    // mergeOrSquash). The branch picked says beforehand whether files would conflict.
    .{
        .name = .MergeDialog,
        .kind = .dialog,
        .form = .MergeDialog,
        .params = t.MergeParams,
        .view_model = t.BranchPickModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.Merge"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            preview,
            activated,
        },
    },
    // † Pick a base branch to rebase the current branch onto. The branch picked says beforehand
    // whether files would conflict.
    .{
        .name = .RebaseDialog,
        .kind = .dialog,
        .form = .RebaseDialog,
        .params = t.MaybeBranch,
        .view_model = t.BranchPickModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Rebase.Route"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            preview,
            activated,
        },
    },
    // † A rebase, a reorder or a squash will require force push (params: which, and a drag's
    // drop). Cancelling goes back to what asked for it: a move by the keyboard goes on, to a place
    // that may write nothing the upstream holds. Its box turns Settings › Prompts › Force pushing
    // off as it is confirmed, whatever follows.
    .{
        .name = .ConfirmRebaseForcePushDialog,
        .kind = .dialog,
        .params = t.StashBeforeRebaseParams,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.BeginRewrite") },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // A rebase, a reorder, a squash or a pull that rebases over changes of the working tree, or
    // a pull whose merge they are in the way of, stashes them first, and restores them after it
    // (params: what it was opened for, and a drag's drop). Cancelling
    // goes back to what asked for it; a move by the keyboard ends
    // (docs/adr/index.md#0210).
    .{
        .name = .StashBeforeRebaseDialog,
        .kind = .dialog,
        .params = t.StashBeforeRebaseParams,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"StashBeforeRebase.Route") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Tag the commit of the menu it was opened from.
    .{
        .name = .CreateTagDialog,
        .kind = .dialog,
        .form = .CreateTagDialog,
        .params = t.Commit,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.CreateTag"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Pick the target branch for the commit of the menu it was opened from.
    .{
        .name = .CherryPickDialog,
        .kind = .dialog,
        .form = .CherryPickDialog,
        .params = t.Commit,
        .view_model = t.BranchPickModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.CherryPick"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
            // A branch made for the commit, which it is picked onto (`CreateBranch.Route`).
            .{ .name = .@"branch.new.open", .do = .to(.CreateBranchDialog), .params = .of(.{ .picksCommit = true }) },
        },
    },
    // The message of the commit a squash makes, which opens with GitHub Desktop's from the
    // commits squashed (params: the commits a drag dropped and the one it dropped them on).
    .{
        .name = .SquashDialog,
        .kind = .dialog,
        .form = .SquashDialog,
        .params = t.SquashDrop,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Squash.Route"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // The message of the commit of the menu it was opened from, which it opens with (params: the
    // commit): the commit and those after it are written again.
    .{
        .name = .EditCommitMessageDialog,
        .kind = .dialog,
        .form = .EditCommitMessageDialog,
        .params = t.Commit,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"EditMessage.Route"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Amending a pushed commit will require force push. Its box turns Settings › Prompts › Force
    // pushing off as it is confirmed.
    .{
        .name = .AmendRequiresForcePushDialog,
        .kind = .dialog,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.ConfirmAmend") },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † Remote has newer commits; offer to fetch.
    .{
        .name = .PushRejectedDialog,
        .kind = .dialog,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.Fetch") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Resolve conflicts before Merge/Rebase/Cherry-pick/Revert/Applying Patches, or those a
    // command left that is over, such as a stash pop. Closing leaves them as they are (banner).
    .{
        .name = .ConflictsDialog,
        .kind = .dialog,
        .view_model = t.ConflictsModel,
        .actions = &.{
            .{ .name = .@"conflict.useHead", .do = .to(.@"Op.ResolveConflictedFile"), .payload = t.Path },
            .{ .name = .@"conflict.useIncoming", .do = .to(.@"Op.ResolveConflictedFile"), .payload = t.Path },
            .{ .name = .@"conflict.undo", .do = .to(.@"Op.ResolveConflictedFile"), .payload = t.Path },
            .{ .name = .@"conflict.openInEditor", .do = .to(.@"Op.OpenConflictExternally"), .payload = t.Path },
            .{
                .name = .@"conflict.openInMergeTool",
                .do = .to(.@"Op.OpenInMergeTool"),
                .when = .mergeToolChosen,
                .payload = t.Path,
            },
            .{ .name = .@"conflict.openDefault", .do = .to(.@"Op.OpenConflictExternally"), .payload = t.Path },
            .{ .name = .@"conflict.reveal", .do = .to(.@"Op.OpenConflictExternally"), .payload = t.Path },
            .{ .name = .@"conflict.openCommandLine", .do = .to(.@"Op.OpenConflictExternally") },
            // The conflicts a command left that is over have nothing to abort (ADR 0248).
            .{ .name = .@"operation.abort", .do = .to(.ConfirmAbortOperationDialog), .when = .canAbort },
            .{ .name = .@"operation.continue", .do = .to(.@"Op.ContinueOperation"), .when = .canContinue },
            // A patch a `git am` or a rebase that applies patches stopped at that is not
            // applied is left out (ADR 0177, ADR 0181).
            .{ .name = .@"operation.skip", .do = .to(.@"Op.SkipPatch"), .when = .patchNotApplied },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † Confirm aborting the merge/rebase/cherry-pick/revert/patches.
    .{
        .name = .ConfirmAbortOperationDialog,
        .kind = .dialog,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.AbortOperation") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
};
