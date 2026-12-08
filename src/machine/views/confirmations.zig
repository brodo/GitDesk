//! The dialog of an error, and the confirmations asked before a change.

const uim = @import("uim");
const t = @import("../../types.zig");
const activated = @import("dialogs.zig").activated;

pub const views: []const uim.def.View = &.{
    // Generic error from an operation: it holds the error that opened it, which words it.
    .{
        .name = .ErrorDialog,
        .kind = .dialog,
        .view_model = t.ErrorModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .back },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
            .{ .name = .@"error.openInTerminal", .do = .to(.@"Op.OpenExternal"), .when = .failedInGit },
            // The status after a command couldn't be read: it is read again
            // (docs/adr/index.md#0137).
            .{
                .name = .@"status.readAgain",
                .do = .to(.@"Op.RefreshStatus"),
                .then = .back,
                .when = .statusUnread,
            },
        },
    },
    // The alert Install Command Line Tool… ends with: the link it made, or the file there it left
    // as it was (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    .{
        .name = .CommandLineToolInstalledDialog,
        .kind = .dialog,
        .view_model = t.ToolInstalledModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .back },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Confirm discarding the changes of a file, of lines or of a hunk.
    .{
        .name = .ConfirmDiscardChangesDialog,
        .kind = .dialog,
        .params = t.DiscardParams,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.DiscardChanges") },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Branch › Discard All Changes…
    .{
        .name = .ConfirmDiscardAllChangesDialog,
        .kind = .dialog,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.DiscardChanges") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † Confirm dropping the stash.
    .{
        .name = .ConfirmDiscardStashDialog,
        .kind = .dialog,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.DiscardStash") },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † A branch has one stash: stashing where it has one asks first, and overwrites it (params:
    // what the stash is made for, the branch a switch goes to, a drag's drop), as GitHub Desktop
    // does (ADR 0247).
    .{
        .name = .ConfirmOverwriteStashDialog,
        .kind = .dialog,
        .params = t.OverwriteStashParams,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"OverwriteStash.Route") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † Checking out a commit detaches HEAD.
    .{
        .name = .ConfirmCheckoutCommitDialog,
        .kind = .dialog,
        .params = t.Commit,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.CheckoutCommit") },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Are you sure you want to force push?
    .{
        .name = .ConfirmForcePushDialog,
        .kind = .dialog,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.ForcePush") },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † Confirm undoing the last commit.
    .{
        .name = .ConfirmUndoCommitDialog,
        .kind = .dialog,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.UndoCommit") },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † Confirm removing a linked worktree.
    .{
        .name = .ConfirmRemoveWorktreeDialog,
        .kind = .dialog,
        .params = t.Worktree,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.RemoveWorktree") },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Confirm removing the submodule of the menu it was opened from, as Tower's Delete Submodule
    // asks.
    .{
        .name = .ConfirmRemoveSubmoduleDialog,
        .kind = .dialog,
        .params = t.Submodule,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.RemoveSubmodule") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Remove the remote of the menu it was opened from, which names the local branches that track
    // it: they are left without an upstream.
    .{
        .name = .ConfirmRemoveRemoteDialog,
        .kind = .dialog,
        .params = t.Remote,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.RemoveRemote") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † Some included changes are hidden by the filter.
    .{
        .name = .ConfirmCommitFilteredChangesDialog,
        .kind = .dialog,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.Commit") },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † Reset the branch to the (unpushed) commit of the menu it was opened from.
    .{
        .name = .ConfirmResetToCommitDialog,
        .kind = .dialog,
        .params = t.Commit,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.ResetToCommit") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Reset the current branch, or a detached HEAD, to the commit of an entry of the reflog, which
    // keeps the changes of the working tree (docs/decisions.md).
    .{
        .name = .ConfirmResetToEntryDialog,
        .kind = .dialog,
        .params = t.Commit,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.ResetToEntry") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // † Delete a local tag.
    .{
        .name = .ConfirmDeleteTagDialog,
        .kind = .dialog,
        .params = t.DeleteTagParams,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.DeleteTag") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
};
