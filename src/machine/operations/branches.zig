//! The operations on the branches: create, check out, rename and delete one; merge, rebase and
//! cherry-pick onto the one checked out.

const uim = @import("uim");
const t = @import("../../types.zig");
const asked_by_git = @import("../views/questions.zig").asked_by_git;
const kept = @import("../kept.zig");
const head_moves = @import("head_moves.zig");

/// The operations of the area, those with effects keeping what `kept.Of` gives between their
/// steps.
pub const operations: []const uim.def.Operation = &.{
    // git branch <name> [<commit>]; then check it out.
    .{
        .name = .@"Op.CreateBranch",
        .effects = &.{ .@"Git.Branch", .@"Git.Status" },
        .then = .replace(.@"Checkout.Route"),
        .params = t.MaybeStartPoint,
        .request = t.CreateBranchRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git switch, carrying uncommitted changes. A remote's branch checks out the local branch
    // that tracks it, or makes one that does (ADR 0215). Where git refuses to carry them, the
    // executor stashes them, switches and restores them, as GitHub Desktop does; a restore
    // that conflicts closes the dialogs and shows the changes with their banner
    // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
    .{
        .name = .@"Op.CheckoutBranch",
        .effects = head_moves.effects(&.{ .@"Git.Switch", .@"Git.Status", .@"Git.Diff", .@"Git.Reflog" }),
        .then = .back,
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .to(.ChangesView) }},
        .params = t.CheckoutParams,
        .request = t.SwitchRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Stash changes on the current branch, then switch. A switch that fails restores them
    // (ADR 0218); a restore that conflicts closes the dialogs and shows the changes with their
    // banner, and a notice says why the switch failed
    // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md). Done, it
    // closes the dialogs that asked, the one that overwrites the branch's stash over the
    // switch's (ADR 0247).
    .{
        .name = .@"Op.StashAndCheckout",
        .effects = head_moves.effects(&.{
            .@"Git.StashPush",
            .@"Git.Switch",
            .@"Git.StashPop",
            .@"Git.Status",
            .@"Git.Diff",
            .@"Git.Reflog",
        }),
        .then = .home,
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .to(.ChangesView) }},
        .params = t.CheckoutParams,
        .request = t.SwitchRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git branch -m; a branch pinned keeps its pin, on its new name (ADR 0293).
    .{
        .name = .@"Op.RenameBranch",
        .effects = &.{ .@"Git.BranchRename", .@"State.PinnedBranches", .@"Git.Status" },
        .then = .back,
        .params = t.MaybeBranch,
        .request = t.RenameBranchRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git branch -D (+ optional remote delete). The deletion on the remote may ask, and a call
    // that asks can be cancelled; the local deletion runs to its end once begun. A branch pinned
    // loses its pin (ADR 0293).
    .{
        .name = .@"Op.DeleteBranch",
        .effects = &.{
            .@"Git.BranchDelete",
            .@"Git.Answer",
            .@"Git.GiveUp",
            .@"State.PinnedBranches",
            .@"Git.Status",
            .@"Git.Log",
        },
        .asks = asked_by_git,
        .cancellable = true,
        .then = .back,
        .params = t.MaybeBranch,
        .request = t.DeleteBranchRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git branch -D of each branch the review of the branches picked, one after the other, on no
    // remote, as `Op.DeleteBranch` deletes one; a branch pinned loses its pin. A deletion that
    // fails ends the call, those before it done. git asks nothing where no remote is talked to;
    // a question it asked all the same is given up (docs/decisions.md).
    .{
        .name = .@"Op.DeleteBranches",
        .effects = &.{
            .@"Git.BranchDelete",
            .@"Git.GiveUp",
            .@"State.PinnedBranches",
            .@"Git.Status",
            .@"Git.Log",
        },
        .then = .back,
        .request = t.DeleteBranchesRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Tick or clear the box of a branch of the review of the branches.
    .{ .name = .@"Op.ToggleReviewPick", .then = .stay, .mode = .concurrent },
    // The branch of a row's menu pinned to the top of the sidebar, or not, in the saved state: no
    // command of git (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
    .{
        .name = .@"Op.PinBranch",
        .effects = &.{.@"State.PinnedBranches"},
        .then = .back,
        .params = t.Branch,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    .{
        .name = .@"Op.UnpinBranch",
        .effects = &.{.@"State.PinnedBranches"},
        .then = .back,
        .params = t.Branch,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // The branch a branch is stacked on, or none, in git's config
    // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    .{
        .name = .@"Op.SetParentBranch",
        .effects = &.{ .@"Git.SetParent", .@"Git.Status" },
        .then = .back,
        .request = t.BranchParentPick,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Set Up Git-Flow and Edit Git-Flow: git-flow's keys, as `git flow init` writes them
    // (docs/adr/0300-branches-follow-a-workflow.md).
    .{
        .name = .@"Op.SetUpGitFlow",
        .effects = &.{ .@"Git.SetUpGitFlow", .@"Git.Status" },
        .then = .back,
        .request = t.GitFlow,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Start Feature and the others: git branch from git-flow's base of the kind, which git-flow's
    // key keeps and the branch is stacked on; then it is checked out, as after New Branch.
    .{
        .name = .@"Op.StartGitFlowBranch",
        .effects = &.{ .@"Git.Branch", .@"Git.Status" },
        .then = .replace(.@"Checkout.Route"),
        .params = t.GitFlowStart,
        .request = t.CreateBranchRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Finish Feature and the others: the branch merged into its base, which is checked out, and
    // deleted, as git-flow finishes it; a conflict stops it as it stops a merge, and Finish again
    // goes on once the merge is committed.
    .{
        .name = .@"Op.FinishGitFlowBranch",
        .effects = head_moves.effects(&.{ .@"Git.FinishGitFlowBranch", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .home,
        .errors = &.{
            .{ .name = .@"Form.Invalid", .do = .stay },
            .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
        },
        .params = t.MaybeBranch,
        .request = t.GitFlowFinish,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Merge / squash-merge / rebase-merge the chosen branch into the current one. A comparison
    // asked for is read again after it, as after every operation that lists `Git.Compare`
    // (docs/adr/index.md#0149).
    .{
        .name = .@"Op.Merge",
        .effects = head_moves.effects(&.{ .@"Git.Merge", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .home,
        .errors = &.{
            .{ .name = .@"Form.Invalid", .do = .stay },
            .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
        },
        .request = t.MergeRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // What a merge of the branch picked in the merge or the rebase dialog into the current one
    // would do: whether files would conflict, read without writing anything, as GitHub Desktop's
    // merge dialog reads it as a branch is picked. A branch the status doesn't hold reads nothing;
    // a read that fails foresees nothing, and says nothing, as GitHub Desktop's dialog then lets
    // the merge start.
    .{
        .name = .@"Op.PreviewMerge",
        .then = .stay,
        .errors = &.{.{ .name = .any, .do = .stay, .quiet = true }},
        .mode = .concurrent,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.MergeTree"},
    },
    // The warning of a force push confirmed: its box ticked turns Settings › Prompts › Force
    // pushing off first, as GitHub Desktop's `WarnForcePushDialog` saves it as Begin is clicked,
    // and the rewrite goes on with what the warning holds.
    .{
        .name = .@"Op.BeginRewrite",
        .effects = &.{.@"State.PromptOff"},
        .then = .to(.@"RewriteConfirmed.Route"),
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Rebase the current branch onto the chosen base, or onto the compared branch once the
    // warning of a force push is confirmed.
    .{
        .name = .@"Op.Rebase",
        .effects = head_moves.effects(&.{ .@"Git.Rebase", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .home,
        // A base that is not valid any more is found only once the warning about the force push
        // is confirmed: the warning closes, and the dialog under it shows why (ADR 0093).
        .errors = &.{
            .{ .name = .@"Form.Invalid", .do = .back },
            .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
        },
        .params = t.RebaseParams,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Stash the changes, rebase the current branch onto the base of the rebase dialog or onto the
    // compared branch, and restore them. A rebase that stops keeps the stash: the pop is not run
    // (docs/adr/index.md#0210). The pop runs only where `Git.StashPush` made a stash, and also
    // after a rebase that fails without stopping (docs/adr/index.md#0218).
    .{
        .name = .@"Op.StashAndRebase",
        .effects = head_moves.effects(&.{
            .@"Git.StashPush",
            .@"Git.Rebase",
            .@"Git.StashPop",
            .@"Git.Status",
            .@"Git.Diff",
            .@"Git.Compare",
        }),
        .then = .home,
        // As `Op.Rebase`: the question closes, and the rebase dialog under it shows why; the
        // questions close, the one that overwrites the stash too (ADR 0247).
        .errors = &.{
            .{ .name = .@"Form.Invalid", .do = .replace(.@"StashRefused.Route") },
            .{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") },
        },
        .params = t.StashForParams,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Restack a branch and those under it onto their parents, in one rebase that stops at a
    // conflict as `Op.Rebase` does, and check out again the branch checked out before
    // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    .{
        .name = .@"Op.Restack",
        .effects = head_moves.effects(&.{ .@"Git.Restack", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .home,
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
        .params = t.RestackParams,
        .request = t.RestackRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Stash the changes, restack as `Op.Restack` does, and restore them; one that stops keeps the
    // stash, as `Op.StashAndRebase` does.
    .{
        .name = .@"Op.StashAndRestack",
        .effects = head_moves.effects(&.{
            .@"Git.StashPush",
            .@"Git.Restack",
            .@"Git.StashPop",
            .@"Git.Status",
            .@"Git.Diff",
            .@"Git.Compare",
        }),
        .then = .home,
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
        .params = t.RestackParams,
        .request = t.RestackRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Cherry-pick commit(s) onto a branch.
    .{
        .name = .@"Op.CherryPick",
        .effects = head_moves.effects(&.{ .@"Git.CherryPick", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .home,
        .errors = &.{
            .{ .name = .@"Form.Invalid", .do = .stay },
            .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
        },
        .params = t.CherryPickParams,
        .request = t.CherryPickRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git branch <name>, not checked out; then the cherry-pick dialog's commit picked onto it, as
    // GitHub Desktop's `startCherryPickWithBranchName` does. A branch git refuses to make picks
    // nothing.
    .{
        .name = .@"Op.CreateBranchAndCherryPick",
        .effects = head_moves.effects(&.{
            .@"Git.Branch",
            .@"Git.CherryPick",
            .@"Git.Status",
            .@"Git.Diff",
            .@"Git.Compare",
        }),
        .then = .home,
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"NewBranchPickConflict.Route") }},
        .params = t.CherryPickParams,
        .request = t.NewBranchPick,
        .keeps_of = kept.Of,
        .subject = true,
    },
};
