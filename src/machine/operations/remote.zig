//! The operations that talk to the remote: fetch, of one remote or of all, pull, push, force push
//! and publish; and those
//! that add, rename and remove a remote, and edit its URL.

const uim = @import("uim");
const t = @import("../../types.zig");
const asked_by_git = @import("../views/questions.zig").asked_by_git;
const kept = @import("../kept.zig");
const head_moves = @import("head_moves.zig");

/// The operations of the area, those with effects keeping what `kept.Of` gives between their
/// steps.
pub const operations: []const uim.def.Operation = &.{
    // git fetch the tracking remote. This and the other operations that list `Git.Log` read the
    // first page of the branch the history shows again after their status, where it is not
    // checked out (docs/adr/index.md#0215). A fetch, a pull and a push that went through, the
    // background's fetch too, sync the issues with their remote, and read them again last; a sync
    // that fails leaves the fetch, the pull or the push done, and a notice says why the issues were
    // not synced, as a failed fetch says why.
    .{
        .name = .@"Op.Fetch",
        .effects = &.{
            .@"Git.Fetch",  .@"Git.Answer", .@"Git.GiveUp", .@"Git.SyncIssues",
            .@"Git.Status", .@"Git.Log",    .@"Git.Issues",
        },
        .asks = asked_by_git,
        .then = .back,
        .mode = .detached,
        .cancellable = true,
        .request = t.HeadBranch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git fetch one remote, from the menu of its row in the sidebar, and every remote, one after the
    // other, from Repository › Fetch All Remotes, as Tower fetches them (docs/decisions.md). Each
    // reads again what a fetch reads, and syncs no issues: their remote is the one Fetch fetches.
    .{
        .name = .@"Op.FetchRemote",
        .effects = &.{ .@"Git.Fetch", .@"Git.Answer", .@"Git.GiveUp", .@"Git.Status", .@"Git.Log" },
        .asks = asked_by_git,
        .then = .back,
        .mode = .detached,
        .cancellable = true,
        .params = t.Remote,
        .request = t.Remote,
        .keeps_of = kept.Of,
        .subject = true,
    },
    .{
        .name = .@"Op.FetchAllRemotes",
        .effects = &.{ .@"Git.Fetch", .@"Git.Answer", .@"Git.GiveUp", .@"Git.Status", .@"Git.Log" },
        .asks = asked_by_git,
        .then = .back,
        .mode = .detached,
        .cancellable = true,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git pull (merge or rebase per config). A merge that changes of the working tree are in
    // the way of is not run: the pull fetched, and asks to stash them, as one that rebases asks
    // before it.
    .{
        .name = .@"Op.Pull",
        .effects = head_moves.effects(&.{
            .@"Git.Pull", .@"Git.Answer",  .@"Git.GiveUp", .@"Git.SyncIssues", .@"Git.Status",
            .@"Git.Diff", .@"Git.Compare", .@"Git.Issues",
        }),
        .asks = asked_by_git,
        .then = .back,
        .errors = &.{
            .{ .name = .@"Git.MergeConflict", .do = .to(.ConflictsDialog) },
            .{ .name = .@"Pull.ChangesInTheWay", .do = .to(.@"PullInTheWay.Route"), .quiet = true },
        },
        .mode = .detached,
        .cancellable = true,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Stash the changes, pull, and restore them, for a pull that rebases, which git refuses over
    // changes, and for one whose merge they are in the way of. It blocks the window while the
    // changes are stashed. A pull that stops at a conflict keeps the stash
    // (docs/adr/index.md#0210); one that fails without stopping, is cancelled or whose question
    // is given up restores it (docs/adr/index.md#0218). A restore that conflicts closes the
    // dialogs and shows the changes with their banner, and a notice says why the pull failed
    // where it did (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md). Done, it
    // closes the dialogs that asked, the one that overwrites the branch's stash over the
    // question's (ADR 0247).
    .{
        .name = .@"Op.StashAndPull",
        .effects = head_moves.effects(&.{
            .@"Git.StashPush",  .@"Git.Pull",   .@"Git.Answer", .@"Git.GiveUp",  .@"Git.StashPop",
            .@"Git.SyncIssues", .@"Git.Status", .@"Git.Diff",   .@"Git.Compare", .@"Git.Issues",
        }),
        .asks = asked_by_git,
        .then = .home,
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
        .cancellable = true,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git push (commits and tags). A push that succeeds takes the tags that wait (ADR 0253).
    .{
        .name = .@"Op.Push",
        .effects = &.{
            .@"Git.Push",   .@"Git.Answer", .@"Git.GiveUp", .@"State.TagsToPush", .@"Git.SyncIssues",
            .@"Git.Status", .@"Git.Log",    .@"Git.Issues",
        },
        .asks = asked_by_git,
        .then = .back,
        .errors = &.{
            .{ .name = .@"Git.PushRejected", .do = .to(.PushRejectedDialog) },
        },
        .mode = .detached,
        .cancellable = true,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git push --force-with-lease.
    .{
        .name = .@"Op.ForcePush",
        .effects = &.{
            .@"State.PromptOff", .@"Git.Push",         .@"Git.Answer",
            .@"Git.GiveUp",      .@"State.TagsToPush", .@"Git.SyncIssues",
            .@"Git.Status",      .@"Git.Log",          .@"Git.Issues",
        },
        .asks = asked_by_git,
        .then = .back,
        .mode = .detached,
        .cancellable = true,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git push -u for a new branch. The remote refuses it when it kept a branch of the name
    // with commits this one lacks (ADR 0109).
    .{
        .name = .@"Op.PublishBranch",
        .effects = &.{
            .@"Git.Push",   .@"Git.Answer", .@"Git.GiveUp", .@"State.TagsToPush", .@"Git.SyncIssues",
            .@"Git.Status", .@"Git.Log",    .@"Git.Issues",
        },
        .asks = asked_by_git,
        .then = .back,
        .errors = &.{
            .{ .name = .@"Git.PushRejected", .do = .to(.PushRejectedDialog) },
        },
        .mode = .detached,
        .cancellable = true,
        .request = t.Branch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git remote add, which fetches nothing, as GitHub Desktop's `addRemote` does: the remote's
    // menu fetches it.
    .{
        .name = .@"Op.AddRemote",
        .effects = &.{ .@"Git.SetRemote", .@"Git.Status" },
        .then = .back,
        .request = t.RemoteSettings,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git remote set-url.
    .{
        .name = .@"Op.EditRemoteUrl",
        .effects = &.{ .@"Git.SetRemote", .@"Git.Status" },
        .then = .back,
        .params = t.Remote,
        .request = t.RemoteSettings,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git remote rename, which renames its branches and the upstreams on it. A branch of it the
    // history showed is gone by its old name, and History is selected, as after a fetch that pruned
    // it.
    .{
        .name = .@"Op.RenameRemote",
        .effects = &.{ .@"Git.RenameRemote", .@"Git.Status" },
        .then = .back,
        .params = t.Remote,
        .request = t.RenameRemoteRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git remote remove, which deletes its branches and the upstreams on it.
    .{
        .name = .@"Op.RemoveRemote",
        .effects = &.{ .@"Git.RemoveRemote", .@"Git.Status" },
        .then = .back,
        .params = t.Remote,
        .request = t.Remote,
        .keeps_of = kept.Of,
        .subject = true,
    },
};
