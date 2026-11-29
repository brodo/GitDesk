//! The operations on the history: reset to, check out and revert a commit, reorder and squash
//! commits, create and delete a tag, and the history or the branch shown.

const uim = @import("uim");
const t = @import("../../types.zig");

/// The operations of the area, those with effects keeping `Kept` between their steps
/// (src/machine.zig).
pub fn operations(comptime Kept: type) []const uim.def.Operation {
    return &.{
        // git reset --mixed to an unpushed commit.
        .{
            .name = .@"Op.ResetToCommit",
            .effects = &.{ .@"Git.ResetMixed", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" },
            .then = .to(.ChangesView),
            .params = t.Commit,
            .request = t.Commit,
            .keeps = Kept,
            .subject = true,
        },
        // Detached checkout of a commit.
        .{
            .name = .@"Op.CheckoutCommit",
            .effects = &.{ .@"State.PromptOff", .@"Git.CheckoutDetached", .@"Git.Status", .@"Git.Diff", .@"Git.Log" },
            .then = .to(.ChangesView),
            .params = t.Commit,
            .request = t.Commit,
            .keeps = Kept,
            .subject = true,
        },
        // git revert.
        .{
            .name = .@"Op.RevertCommit",
            .effects = &.{ .@"Git.Revert", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" },
            .then = .back,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.Commit,
            .request = t.Commit,
            .keeps = Kept,
            .subject = true,
        },
        // Start moving commits by the keyboard in the history: the commit of the menu, or the
        // commits selected with it (ADR 0184).
        .{ .name = .@"Op.BeginReorder", .then = .to(.HistoryView), .mode = .concurrent, .params = t.MaybeSha },
        // The place of the commits moved goes one row up or down.
        .{ .name = .@"Op.MoveReorderPlace", .then = .stay, .mode = .concurrent },
        // The move ends, and nothing moves.
        .{ .name = .@"Op.StopReorder", .then = .stay, .mode = .concurrent },
        // Interactive rebase to move commits: those a drag dropped into the list, or those moved by
        // the keyboard, which the app core holds.
        .{
            .name = .@"Op.ReorderCommits",
            .effects = &.{ .@"Git.Reorder", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" },
            .then = .to(.HistoryView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.ReorderParams,
            .request = t.CommitsBefore,
            .keeps = Kept,
            .subject = true,
        },
        // Interactive rebase to squash commits, with the message of the squash dialog.
        .{
            .name = .@"Op.SquashCommits",
            .effects = &.{ .@"Git.Squash", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" },
            .then = .to(.HistoryView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.SquashDrop,
            .request = t.SquashRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Stash the changes, reorder or squash as `Op.ReorderCommits` and `Op.SquashCommits` do, and
        // restore them; one that stops keeps the stash (ADR 0210).
        .{
            .name = .@"Op.StashAndReorder",
            .effects = &.{
                .@"Git.StashPush",
                .@"Git.Reorder",
                .@"Git.StashPop",
                .@"Git.Status",
                .@"Git.Diff",
                .@"Git.Compare",
            },
            .then = .to(.HistoryView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
            .params = t.StashedDrop,
            .request = t.CommitsBefore,
            .keeps = Kept,
            .subject = true,
        },
        .{
            .name = .@"Op.StashAndSquash",
            .effects = &.{
                .@"Git.StashPush",
                .@"Git.Squash",
                .@"Git.StashPop",
                .@"Git.Status",
                .@"Git.Diff",
                .@"Git.Compare",
            },
            .then = .to(.HistoryView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
            .params = t.StashedDrop,
            .request = t.SquashRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git tag; the tag waits for the next push (ADR 0253).
        .{
            .name = .@"Op.CreateTag",
            .effects = &.{ .@"Git.Tag", .@"State.TagsToPush", .@"Git.Status" },
            .then = .back,
            .params = t.Commit,
            .request = t.TagRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git tag -d; a tag deleted waits for no push (ADR 0253).
        .{
            .name = .@"Op.DeleteTag",
            .effects = &.{ .@"Git.TagDelete", .@"State.TagsToPush", .@"Git.Status" },
            .then = .back,
            .params = t.DeleteTagParams,
            .request = t.Tags,
            .keeps = Kept,
            .subject = true,
        },
        // Load another page of commits for the history list.
        .{
            .name = .@"Op.LoadHistory",
            .then = .stay,
            .mode = .concurrent,
            .request = t.HistoryPage,
            .keeps = Kept,
            .subject = true,
            .reads = true,
            .effects = &.{ .@"Git.Log", .@"Git.Status" },
        },
        // Show the history of a branch the sidebar selected: its first page, read by its full ref;
        // nothing for the checked-out branch, whose history is HEAD's. A page for a branch not
        // asked for last is not shown
        // (docs/adr/index.md#0215).
        .{
            .name = .@"Op.ShowBranch",
            .then = .to(.HistoryView),
            .mode = .concurrent,
            .request = t.HistoryPage,
            .keeps = Kept,
            .subject = true,
            .reads = true,
            .effects = &.{.@"Git.Log"},
        },
        // Show the history of the branch checked out: no branch is shown, and the list is HEAD's,
        // which the app core holds
        // (docs/adr/index.md#0222).
        .{ .name = .@"Op.ShowHistory", .then = .to(.HistoryView), .mode = .concurrent },
    };
}
