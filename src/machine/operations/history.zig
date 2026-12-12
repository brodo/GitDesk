//! The operations on the history: reset to, check out and revert a commit, reorder and squash
//! commits, edit a commit's message, create and delete a tag, the history or the branch shown, and
//! its search; the reflog, and a reset to an entry of it. An entry is selected by `Op.LoadDiff`,
//! as a commit is.

const uim = @import("uim");
const t = @import("../../types.zig");
const kept = @import("../kept.zig");
const head_moves = @import("head_moves.zig");

/// A save panel cancelled closes the menu it was asked from, with no error.
const saved_cancelled: []const uim.def.ErrorRoute = &.{.{ .name = .Cancelled, .do = .back, .quiet = true }};

/// The operations of the area, those with effects keeping what `kept.Of` gives between their
/// steps.
pub const operations: []const uim.def.Operation = &.{
    // git reset --mixed to an unpushed commit.
    .{
        .name = .@"Op.ResetToCommit",
        .effects = head_moves.effects(&.{ .@"Git.ResetMixed", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .to(.ChangesView),
        .params = t.Commit,
        .request = t.Commit,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Detached checkout of a commit.
    .{
        .name = .@"Op.CheckoutCommit",
        .effects = head_moves.effects(&.{
            .@"State.PromptOff", .@"Git.CheckoutDetached", .@"Git.Status", .@"Git.Diff",
        }),
        .then = .to(.ChangesView),
        .params = t.Commit,
        .request = t.Commit,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git revert. One git refuses over changes in its way asks to stash them, as a pull whose merge
    // they are in the way of does.
    .{
        .name = .@"Op.RevertCommit",
        .effects = head_moves.effects(&.{ .@"Git.Revert", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .back,
        .errors = &.{
            .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
            .{ .name = .@"Revert.ChangesInTheWay", .do = .to(.@"RevertInTheWay.Route"), .quiet = true },
        },
        .params = t.Commit,
        .request = t.Commit,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Stash the changes, revert the commit, and restore them, for a revert git refused over changes
    // in its way. A revert that stops at a conflict keeps the stash; one that fails without stopping
    // restores it, as `Op.StashAndPull` does. Done, it closes the dialogs that asked.
    .{
        .name = .@"Op.StashAndRevert",
        .effects = head_moves.effects(&.{
            .@"Git.StashPush",
            .@"Git.Revert",
            .@"Git.StashPop",
            .@"Git.Status",
            .@"Git.Diff",
            .@"Git.Compare",
        }),
        .then = .home,
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
        .params = t.MaybeSha,
        .request = t.Commit,
        .keeps_of = kept.Of,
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
    // the keyboard, which the app core holds; by the drop, or once the warning of a force push
    // is confirmed.
    .{
        .name = .@"Op.ReorderCommits",
        .effects = head_moves.effects(&.{ .@"Git.Reorder", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .to(.HistoryView),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
        .params = t.StashedDrop,
        .request = t.CommitsBefore,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Interactive rebase to squash commits, with the message of the squash dialog.
    .{
        .name = .@"Op.SquashCommits",
        .effects = head_moves.effects(&.{ .@"Git.Squash", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .to(.HistoryView),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
        .params = t.SquashDrop,
        .request = t.SquashRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Stash the changes, reorder or squash as `Op.ReorderCommits` and `Op.SquashCommits` do, and
    // restore them; one that stops keeps the stash (ADR 0210).
    .{
        .name = .@"Op.StashAndReorder",
        .effects = head_moves.effects(&.{
            .@"Git.StashPush",
            .@"Git.Reorder",
            .@"Git.StashPop",
            .@"Git.Status",
            .@"Git.Diff",
            .@"Git.Compare",
        }),
        .then = .to(.HistoryView),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
        .params = t.StashedDrop,
        .request = t.CommitsBefore,
        .keeps_of = kept.Of,
        .subject = true,
    },
    .{
        .name = .@"Op.StashAndSquash",
        .effects = head_moves.effects(&.{
            .@"Git.StashPush",
            .@"Git.Squash",
            .@"Git.StashPop",
            .@"Git.Status",
            .@"Git.Diff",
            .@"Git.Compare",
        }),
        .then = .to(.HistoryView),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
        .params = t.StashedDrop,
        .request = t.SquashRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // The message of a commit, from the dialog that edits it: HEAD's is amended, alone; an older
    // commit's by an interactive rebase that rewords it, as a reorder writes again the commits
    // after it. A hook that refuses the message leaves the rebase waiting, as it does a squash's.
    // The commit comes from the dialog, through the warning of a force push and the question to
    // stash, which hold it as they hold a drag's commits.
    .{
        .name = .@"Op.EditCommitMessage",
        .effects = head_moves.effects(&.{ .@"Git.Reword", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .to(.HistoryView),
        .params = t.MaybeSha,
        .request = t.MessageEdit,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Stash the changes, edit an older commit's message as `Op.EditCommitMessage` does, and
    // restore them; one that stops keeps the stash (ADR 0210).
    .{
        .name = .@"Op.StashAndEditMessage",
        .effects = head_moves.effects(&.{
            .@"Git.StashPush",
            .@"Git.Reword",
            .@"Git.StashPop",
            .@"Git.Status",
            .@"Git.Diff",
            .@"Git.Compare",
        }),
        .then = .to(.HistoryView),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
        .params = t.MaybeSha,
        .request = t.MessageEdit,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // The changes included committed as a `fixup!` or a `squash!` of the commit of the menu, else
    // of the one commit selected, as `Op.Commit` commits them; a squash takes the commit form's
    // message where it has a summary (docs/decisions.md).
    .{
        .name = .@"Op.CommitFixup",
        .effects = head_moves.effects(&.{
            .@"Git.ResetIndex",
            .@"Git.Add",
            .@"Git.Apply",
            .@"Git.Commit",
            .@"Git.Status",
            .@"Git.Compare",
        }),
        .then = .back,
        .params = t.Commit,
        .request = t.CommitRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // An interactive rebase that folds the `fixup!` and `squash!` commits of the current branch's
    // loaded commits into the commits they name, whose steps GitDesk writes, as git's
    // `--autosquash` orders them (docs/decisions.md).
    .{
        .name = .@"Op.Autosquash",
        .effects = head_moves.effects(&.{ .@"Git.Autosquash", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .to(.HistoryView),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
        .request = t.AutosquashRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Stash the changes, autosquash as `Op.Autosquash` does, and restore them; one that stops
    // keeps the stash (ADR 0210).
    .{
        .name = .@"Op.StashAndAutosquash",
        .effects = head_moves.effects(&.{
            .@"Git.StashPush",
            .@"Git.Autosquash",
            .@"Git.StashPop",
            .@"Git.Status",
            .@"Git.Diff",
            .@"Git.Compare",
        }),
        .then = .to(.HistoryView),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
        .request = t.AutosquashRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git tag; the tag waits for the next push (ADR 0253).
    .{
        .name = .@"Op.CreateTag",
        .effects = &.{ .@"Git.Tag", .@"State.TagsToPush", .@"Git.Status" },
        .then = .back,
        .params = t.Commit,
        .request = t.TagRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git tag -d; a tag deleted waits for no push (ADR 0253).
    .{
        .name = .@"Op.DeleteTag",
        .effects = &.{ .@"Git.TagDelete", .@"State.TagsToPush", .@"Git.Status" },
        .then = .back,
        .params = t.DeleteTagParams,
        .request = t.Tags,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // The files of a commit, a branch or a tag as `git archive --format=zip` writes them, and
    // commits as `git format-patch` writes them, each to a file the person picks in the save panel,
    // whose name the app core proposes. A cancel of the panel writes nothing, and shows no error.
    .{
        .name = .@"Op.ExportArchive",
        .effects = &.{ .@"External.SaveAs", .@"Git.Archive" },
        .then = .back,
        .errors = saved_cancelled,
        .params = t.ExportParams,
        .request = t.ArchiveExport,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    .{
        .name = .@"Op.SavePatch",
        .effects = &.{ .@"External.SaveAs", .@"Git.FormatPatch" },
        .then = .back,
        .errors = saved_cancelled,
        .params = t.MaybeSha,
        .request = t.PatchExport,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    // Load another page of commits for the history list.
    .{
        .name = .@"Op.LoadHistory",
        .then = .stay,
        .mode = .concurrent,
        .request = t.HistoryPage,
        .keeps_of = kept.Of,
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
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.Log"},
    },
    // The history a request from outside GitDesk asks for, in the window it found: of the branch
    // checked out or of the one it names, its first page read by its full ref, with the commit it
    // names selected, the history's pages read until they hold it, and its diff read. A branch or
    // a commit that is not there is the window's error
    // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    .{
        .name = .@"Op.Arrive",
        .then = .to(.HistoryView),
        .request = t.ArriveRequest,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{ .@"Git.Log", .@"Git.Diff" },
    },
    // Search the history listed, HEAD's or the branch's shown, the whole of it: the first page of
    // the commits found by the text of the search field, whose next pages `Op.LoadHistory` loads;
    // an empty text ends the search, and reads nothing. Results asked for before another text are
    // not shown.
    .{
        .name = .@"Op.SearchHistory",
        .then = .stay,
        .mode = .concurrent,
        .request = t.HistoryPage,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.Log"},
    },
    // Show the history of a file, of its menu in the changes, in the history or in the menu bar:
    // the first page of the commits of the history listed that changed it, its renames followed,
    // whose next pages `Op.LoadHistory` loads; of the changes, the history of HEAD. Show All Commits
    // ends it, and reads the search's text again over the whole history, or nothing without one.
    .{
        .name = .@"Op.ShowFileHistory",
        .then = .to(.HistoryView),
        .mode = .concurrent,
        .params = t.MaybePath,
        .request = t.HistoryPage,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.Log"},
    },
    // Show the commits of one person, as Tower's search by author lists them: of the history listed,
    // the first page of its commits whose author has the e-mail address asked for, whose next pages
    // `Op.LoadHistory` loads, with the search's text and of a file's history where one is; from
    // another area, of HEAD's history, which History shows. It ends a comparison, as a file's
    // history does. Show Everyone's Commits ends it, and reads the search's text and the file's
    // history again over every author's commits, or nothing without them (docs/decisions.md).
    .{
        .name = .@"Op.ShowAuthorHistory",
        .then = .to(.HistoryView),
        .mode = .concurrent,
        .request = t.HistoryPage,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.Log"},
    },
    // Show the history of the branch checked out: no branch is shown, and the list is HEAD's,
    // which the app core holds
    // (docs/adr/index.md#0222).
    .{ .name = .@"Op.ShowHistory", .then = .to(.HistoryView), .mode = .concurrent },
    // Branch › Compare to Branch from another area: the history of the branch checked out, as
    // `Op.ShowHistory` shows it, and over it the list of the branches to compare with where the
    // history offers a comparison (docs/adr/0306-a-target-shows-a-view-and-opens-one-over-it.md).
    .{
        .name = .@"Op.CompareToBranch",
        .then = .over(.HistoryView, .to(.@"CompareList.Route")),
        .mode = .concurrent,
    },
    // Show the area Reflog, its newest entries read again; what was read before shows until they
    // arrive (docs/decisions.md).
    .{
        .name = .@"Op.ShowReflog",
        .then = .to(.ReflogView),
        .mode = .concurrent,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.Reflog"},
    },
    // git reset --keep to the commit of an entry of the reflog: HEAD and the branch it is on move
    // there, and the changes of the working tree stay, or nothing moves where one is in the way.
    // The reflog is read again, which holds the reset as its newest entry.
    .{
        .name = .@"Op.ResetToEntry",
        .effects = head_moves.effects(&.{ .@"Git.ResetKeep", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .back,
        .params = t.Commit,
        .request = t.Commit,
        .keeps_of = kept.Of,
        .subject = true,
    },
};
