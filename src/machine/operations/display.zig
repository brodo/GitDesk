//! The operations on what the views show: the diff, the status, the comparison and the filter,
//! the issues, what writes them and what syncs them, and the options of the diff, the next commit and the merge.

const uim = @import("uim");
const t = @import("../../types.zig");
const kept = @import("../kept.zig");
const head_moves = @import("head_moves.zig");
const asked_by_git = @import("../views/questions.zig").asked_by_git;

/// The operations of the area, those with effects keeping what `kept.Of` gives between their
/// steps.
pub const operations: []const uim.def.Operation = &.{
    // Load the diff for the selected file, commit(s) or stash file; expand context.
    .{
        .name = .@"Op.LoadDiff",
        .then = .back,
        .mode = .concurrent,
        .request = t.DiffRequest,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{ .@"Git.Diff", .@"Git.Status" },
    },
    // Read the status of the repository again, the diff that is shown, the reflog where it was
    // read, what a change from outside that moved HEAD changed, and last the issues
    // (docs/adr/0286-issues-are-an-area-of-the-window.md).
    .{
        .name = .@"Op.RefreshStatus",
        .then = .stay,
        .mode = .concurrent,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = head_moves.effects(&.{
            .@"Git.Status", .@"Git.Diff", .@"Git.Compare", .@"Git.Issues",
        }),
    },
    // Read the issues and milestones the repository keeps, as a window opens a working tree, once
    // the status shows: the window shows its views at once, and a read that fails says nothing
    // (docs/adr/0286-issues-are-an-area-of-the-window.md).
    .{
        .name = .@"Op.ReadIssues",
        .then = .to(.@"App.Route"),
        .mode = .concurrent,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.Issues"},
    },
    // The same, once the window opened the worktree a request from outside GitDesk came from: the
    // window goes on to show what the request asks for
    // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    .{
        .name = .@"Op.ReadArrivedIssues",
        .then = .to(.@"Arrive.Route"),
        .mode = .concurrent,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.Issues"},
    },
    // Show the area Issues, of every milestone or of the one the sidebar selected; where no issues
    // were read in the working tree open, read them, and say why where that fails; beside them,
    // HEAD's files (`ReadHeadFiles`); then the commits related to the issue selected. A milestone
    // the issues read hold none of shows nothing, and says nothing
    // (docs/adr/0286-issues-are-an-area-of-the-window.md).
    .{
        .name = .@"Op.ShowIssues",
        .then = .to(.@"Op.ReadIssueCommits"),
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .mode = .concurrent,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.Issues"},
        .starts = &.{.ReadHeadFiles},
    },
    // Read the files of HEAD's tree, which an issue's text completes after `\` and refers to as a
    // path, as the task `ReadHeadFiles`; a read that fails says nothing
    // (docs/adr/0308-an-operation-or-an-action-starts-and-stops-tasks-beside-its-target.md).
    .{
        .name = .@"Op.ReadHeadFiles",
        .then = .stay,
        .mode = .concurrent,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.Files"},
    },
    // Select an issue, of the list or one the detail names; one the issues read hold none of
    // selects nothing, and says nothing.
    .{
        .name = .@"Op.SelectIssue",
        .then = .to(.@"Op.ReadIssueCommits"),
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .mode = .concurrent,
    },
    // Read the commits of HEAD's history related to the issue selected, as it is selected and as
    // the area is shown: one search of the whole history, whose commits the detail lists. With no
    // issue selected, or no commit to search from, it reads nothing, and says nothing
    // (docs/adr/0286-issues-are-an-area-of-the-window.md).
    .{
        .name = .@"Op.ReadIssueCommits",
        .then = .to(.IssuesView),
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .to(.IssuesView), .quiet = true }},
        .mode = .concurrent,
        .request = t.IssueCommitsRequest,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{.@"Git.IssueCommits"},
    },
    // A commit the detail of an issue lists, or the blame of the file the area Files shows names,
    // selected in the history of the branch checked out, with its diff: where the commits loaded
    // don't hold it, the history is searched by its sha, which lists it. One neither names selects
    // nothing, and says nothing.
    .{
        .name = .@"Op.ShowCommit",
        .then = .to(.HistoryView),
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .mode = .concurrent,
        .request = t.IssueCommitShown,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{ .@"Git.Log", .@"Git.Diff" },
    },
    // Set the search text of the issues, which of them the list shows, Open or Closed, or the
    // label they have, or lay them out as a list or as a board; a label the issues read have none
    // of filters nothing, and says nothing.
    .{
        .name = .@"Op.FilterIssues",
        .then = .stay,
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .mode = .concurrent,
    },
    // Write the issue of the sheet New Issue, and read the issues again, whether the write failed
    // or not; the issue made is selected. The sheet stays open where its form is not valid, and
    // shows why.
    .{
        .name = .@"Op.CreateIssue",
        .then = .back,
        .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
        .request = t.NewIssue,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"Git.CreateIssue", .@"Git.Issues" },
    },
    // Begin to edit the title or the description of the issue selected in place, or end it
    // unwritten. With no issue selected it does nothing, and says nothing.
    .{
        .name = .@"Op.EditIssueText",
        .then = .stay,
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .mode = .concurrent,
    },
    // Write a change of the issue selected: the title or the description edited, its labels, its
    // milestone, its parent or what blocks it; or move the issue of a card of the board to a place
    // in a column, which shows there while the call runs; then read the issues again, whether the
    // write failed or not. A title that is not valid stays in its field, which says why; a change
    // that names what the issues read hold none of, or changes nothing, and a move where the card
    // can't land or would land where it is, do nothing, and say nothing.
    .{
        .name = .@"Op.EditIssue",
        .then = .stay,
        .errors = &.{
            .{ .name = .@"Form.Invalid", .do = .stay },
            .{ .name = .@"Input.Invalid", .do = .stay, .quiet = true },
        },
        .request = t.IssueEdit,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"Git.EditIssue", .@"Git.Issues" },
    },
    // Add a row to the list of the dialog Edit Columns, remove one or move one; a row the list has
    // not, or a move where it is, does nothing, and says nothing.
    .{
        .name = .@"Op.EditColumns",
        .then = .stay,
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .mode = .concurrent,
    },
    // Write the workflow states the dialog Edit Columns holds to the work tree's `.gitissuez`, and
    // move the issues of a state renamed; then read the status, which lists the file, the diff
    // shown, and the issues again, whether the write failed or not. The dialog stays open where its
    // form is not valid, and shows why.
    .{
        .name = .@"Op.EditWorkflowStates",
        .then = .back,
        .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
        .request = t.WorkflowStatesEdit,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"Git.EditWorkflowStates", .@"Git.Status", .@"Git.Diff", .@"Git.Issues" },
    },
    // Write the comment "Add a comment" holds on the issue selected, and read the issues again;
    // done, the field is empty again.
    .{
        .name = .@"Op.CommentOnIssue",
        .then = .stay,
        .errors = &.{
            .{ .name = .@"Form.Invalid", .do = .stay },
            .{ .name = .@"Input.Invalid", .do = .stay, .quiet = true },
        },
        .request = t.IssueEdit,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"Git.EditIssue", .@"Git.Issues" },
    },
    // Close the issue selected, or open it again, and read the issues again.
    .{
        .name = .@"Op.CloseIssue",
        .then = .stay,
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .request = t.IssueEdit,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"Git.EditIssue", .@"Git.Issues" },
    },
    .{
        .name = .@"Op.ReopenIssue",
        .then = .stay,
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .request = t.IssueEdit,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"Git.EditIssue", .@"Git.Issues" },
    },
    // Merge the issues of the remote a fetch uses, and push them, as `git issue sync` does, then read
    // the issues again, whether the sync failed or not. It asks as a fetch does, and is cancelled
    // as one is.
    .{
        .name = .@"Op.SyncIssues",
        .effects = &.{ .@"Git.SyncIssues", .@"Git.Answer", .@"Git.GiveUp", .@"Git.Issues" },
        .asks = asked_by_git,
        .then = .back,
        .mode = .detached,
        .cancellable = true,
        .request = t.HeadBranch,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Compute ahead/behind commit lists against the compare branch, or clear them. A name that no
    // branch to compare with has compares nothing, and says nothing.
    .{
        .name = .@"Op.LoadCompare",
        .then = .stay,
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .mode = .concurrent,
        .params = t.MaybeBranch,
        .request = t.MaybeBranch,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{ .@"Git.Compare", .@"Git.Status" },
    },
    // Show the commits ahead or behind of the comparison, which holds both.
    .{ .name = .@"Op.ShowCompareTab", .then = .stay, .mode = .concurrent },
    // Show the description of the commit shown whole or collapse it, or take what the shell
    // measured of it collapsed.
    .{ .name = .@"Op.ShowDescription", .then = .stay, .mode = .concurrent },
    // Compare the two versions of the image shown otherwise: side by side, by a swipe, one over the
    // other, or by their difference. It writes the app's saved state, in that turn, as the layout of
    // a diff is written, and reads nothing
    // (docs/adr/0302-how-images-are-compared-is-kept-between-launches.md).
    .{
        .name = .@"Op.CompareImages",
        .then = .stay,
        .mode = .concurrent,
        .effects = &.{.@"State.ShowDiffs"},
        .request = t.DiffSettings,
        .keeps_of = kept.Of,
    },
    // Select text of the diff shown, or all of it; from its menu, the menu closes. A selection
    // of rows a diff read again no longer has selects nothing, and says nothing.
    .{
        .name = .@"Op.SelectDiffText",
        .then = .back,
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .mode = .concurrent,
    },
    // Update which files/hunks/lines are included in the next commit.
    .{ .name = .@"Op.UpdatePartialSelection", .then = .stay, .mode = .concurrent, .params = t.MaybePath },
    // Set the text of the filter of the changed files, toggle one of its options, or clear it.
    .{ .name = .@"Op.FilterChanges", .then = .stay, .mode = .concurrent, .params = t.FilterParams },
    // Set the text of the filter of the list of repositories, which the window keeps, unsaved,
    // while it is open.
    .{ .name = .@"Op.FilterRepositories", .then = .stay, .mode = .concurrent },
    // Set the text of the filter of the branches to compare with, which the window keeps, unsaved,
    // while it is open.
    .{ .name = .@"Op.FilterCompareBranches", .then = .stay, .mode = .concurrent },
    // Hold what a field of the commit form, of an issue's detail or of the sheet New Issue has
    // before its caret, which the list of its view completes the word at the end of, or close the
    // list.
    .{ .name = .@"Op.Complete", .then = .stay, .mode = .concurrent, .params = t.CompletionParams },
    // Persist hide-whitespace and unified/split; white space hidden or shown reads the status and
    // the diff shown again, and a layout reads nothing. It changes no repository: it writes the
    // app's saved state, in that turn, and waits for no writer of the repository.
    .{
        .name = .@"Op.SaveDiffSettings",
        .effects = &.{ .@"State.ShowDiffs", .@"Git.Status", .@"Git.Diff" },
        .then = .stay,
        .params = t.SaveDiffSettingsParams,
        .request = t.DiffSettings,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    // Persist the history's graph on or off and the order of its commits, in every window; the
    // order reads the status again, with the commits loaded of HEAD's history in it, and the
    // first page of the branch shown, and the graph reads nothing. It writes the app's saved
    // state, in that turn, and waits for no writer of the repository
    // (docs/decisions.md, "The graph of the history").
    .{
        .name = .@"Op.SaveHistoryOptions",
        .effects = &.{ .@"State.HistoryOptions", .@"Git.Status", .@"Git.Log" },
        .then = .stay,
        .params = t.SaveHistoryOptionsParams,
        .request = t.HistoryOptions,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    // Toggle a commit option (bypass hooks, signed-off-by, allow empty).
    .{ .name = .@"Op.SetCommitOption", .then = .back, .mode = .concurrent, .params = t.SetCommitOptionParams },
    // Fill the commit form with a commit template, in place of what it held
    // (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
    .{ .name = .@"Op.PickCommitTemplate", .then = .back, .mode = .concurrent, .params = t.CommitTemplatePick },
    // Choose the strategy for the compare-view merge button.
    .{ .name = .@"Op.SetMergeStrategy", .then = .back, .mode = .concurrent, .params = t.SetMergeStrategyParams },
};
