//! The main views of a repository open: its changes, its history, its stash, its reflog, its files
//! and its issues.

const uim = @import("uim");
const t = @import("../../types.zig");

/// What an item of the menu bar is given, which the item's menu holds as its param: the file
/// selected, the one commit selected (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
const file = t.MaybePath;
const commit = t.MaybeSha;

/// The main views of `showsRepository` (src/machine/conditions.zig) are shown while a repository
/// is open. A call that ends while the app decides to quit follows no target, and a removal among
/// them leaves its window with no repository under the views of one: once the quit is withdrawn,
/// the main view gives way to the blank slate, where the removal leads
/// (docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md).
const of_repository: uim.def.Requires = .{ .holds = .repositoryOpen, .otherwise = .to(.NoRepositoriesView) };

/// The lists of a diff a view shows: its rows, those of its split layout and those of its layout
/// Words, the one a shell draws as the view model's `layout` says.
const diff_lists = [_]uim.def.Typed{
    .{ .name = .diffLines, .type = t.DiffRow },
    .{ .name = .diffPairs, .type = t.DiffPair },
    .{ .name = .diffWords, .type = t.DiffRow },
};

/// How the two versions of the image whose diff a view shows are compared, as GitHub Desktop's
/// tabs over them choose (docs/decisions.md).
const compare_images: uim.def.Action = .{
    .name = .@"diff.image.compare",
    .do = .to(.@"Op.CompareImages"),
    .when = .imagesCompared,
    .payload = t.ImageCompareChoice,
};

pub const views: []const uim.def.View = &.{
    // The Changes of the sidebar: the files changed, the commit form, and the diff of the file
    // selected, or the suggestions while nothing changed (docs/ux/ui-catalog.md, sections 5.1
    // and 5.2).
    .{
        .name = .ChangesView,
        .kind = .main,
        .global = true,
        .requires = of_repository,
        .form = .CommitMessageForm,
        .view_model = t.ChangesModel,
        // The rows of the diff, and the rows of its split layout (docs/decisions.md) and of its
        // layout Words (docs/adr/0289-the-diff-compares-by-words.md).
        .lists = &diff_lists,
        .actions = &.{
            .{
                .name = .@"changes.file.select",
                .do = .to(.@"Op.LoadDiff"),
                .when = .hasChanges,
                .payload = t.Path,
            },
            .{
                .name = .@"changes.file.toggleInclude",
                .do = .to(.@"Op.UpdatePartialSelection"),
                .when = .hasChanges,
                .payload = t.Path,
            },
            // Includes or leaves out the files that show (ADR 0153).
            .{
                .name = .@"changes.includeAll.toggle",
                .do = .to(.@"Op.UpdatePartialSelection"),
                .when = .changesShow,
            },
            .{
                .name = .@"changes.file.contextMenu",
                .do = .to(.ChangedFileContextMenu),
                .when = .hasChanges,
                .payload = t.Path,
            },
            // The items of the menu of a changed file, in the menu bar: they are given the
            // changed file selected, which the menu's conditions read
            // (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md,
            // docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
            .{
                .name = .@"changes.file.discard",
                .do = .to(.@"Prompt.DiscardChanges"),
                .when = .hasPath,
                .given = file,
            },
            .{ .name = .@"changes.file.ignore", .do = .to(.@"Op.IgnorePath"), .when = .hasPath, .given = file },
            // Given as the file the stash takes.
            .{
                .name = .@"changes.file.stash",
                .do = .to(.@"StashAll.Route"),
                .when = .fileStashable,
                .given = t.StashPath,
            },
            .{
                .name = .@"changes.file.ignoreExtension",
                .do = .to(.@"Op.IgnorePath"),
                .when = .pathHasExtension,
                .given = file,
            },
            .{ .name = .@"changes.file.lfs", .do = .to(.@"Op.TrackWithLfs"), .when = .hasPath, .given = file },
            .{
                .name = .@"changes.file.lfsExtension",
                .do = .to(.@"Op.TrackWithLfs"),
                .when = .pathHasExtension,
                .given = file,
            },
            .{ .name = .@"file.reveal", .do = .to(.@"Op.OpenExternal"), .when = .hasPath, .given = file },
            .{ .name = .@"file.openInEditor", .do = .to(.@"Op.OpenExternal"), .when = .hasPath, .given = file },
            .{ .name = .@"file.openDefault", .do = .to(.@"Op.OpenExternal"), .when = .hasPath, .given = file },
            .{
                .name = .@"file.openInDiffTool",
                .do = .to(.@"Op.OpenInDiffTool"),
                .when = .fileForDiffTool,
                .given = file,
            },
            .{ .name = .@"file.copyPath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath, .given = file },
            .{
                .name = .@"file.copyRelativePath",
                .do = .to(.@"Op.CopyToClipboard"),
                .when = .hasPath,
                .given = file,
            },
            // The commits of HEAD's history that changed the file, as Tower's menu of a file of the
            // working copy shows them (docs/decisions.md).
            .{ .name = .@"file.history", .do = .to(.@"Op.ShowFileHistory"), .when = .hasPath, .given = file },
            .{ .name = .@"changesFilter.open", .do = .to(.ChangesFilterPopover), .when = .hasChanges },
            // The text of the filter of the changed files, its param: an action sent for a view
            // stack that is gone is stale, as an edit of a form is
            // (docs/adr/index.md#0153).
            .{ .name = .@"changes.filter", .do = .to(.@"Op.FilterChanges"), .payload = t.ChangesFilter },
            .{ .name = .@"changes.filter.clear", .do = .to(.@"Op.FilterChanges"), .when = .filterHidesEveryFile },
            // What a field of the commit form holds before its caret, with each keystroke, which
            // the model's `completion` completes; and the list closed by Escape or a click
            // elsewhere (docs/decisions.md).
            .{ .name = .@"commit.complete", .do = .to(.@"Op.Complete"), .payload = t.CompletionAt },
            .{ .name = .@"commit.completion.close", .do = .to(.@"Op.Complete") },
            .{
                .name = .@"diff.expand",
                .do = .to(.@"Op.LoadDiff"),
                .when = .diffCanExpand,
                .payload = t.ExpandDiff,
            },
            // Rows of the diff, the first being 1, or a hunk by its index
            // (docs/adr/index.md#0112).
            .{
                .name = .@"diff.line.toggleInclude",
                .do = .to(.@"Op.UpdatePartialSelection"),
                .when = .diffSelectable,
                .payload = t.LineRange,
            },
            .{
                .name = .@"diff.hunk.toggleInclude",
                .do = .to(.@"Op.UpdatePartialSelection"),
                .when = .diffSelectable,
                .payload = t.Hunk,
            },
            .{
                .name = .@"diff.gutter.contextMenu",
                .do = .to(.DiffGutterContextMenu),
                .when = .diffSelectable,
                .payload = t.LineRange,
            },
            .{ .name = .@"diff.expandWholeFile", .do = .to(.@"Op.LoadDiff"), .when = .diffCanExpand },
            .{ .name = .@"diff.collapseExpanded", .do = .to(.@"Op.LoadDiff"), .when = .diffExpandedWhole },
            .{
                .name = .@"diff.text.contextMenu",
                .do = .to(.DiffTextContextMenu),
                .when = .diffShown,
                .payload = t.DiffTextSide,
            },
            .{
                .name = .@"diff.text.select",
                .do = .to(.@"Op.SelectDiffText"),
                .when = .diffShown,
                .payload = t.DiffTextSelection,
            },
            .{ .name = .@"diffSettings.open", .do = .to(.DiffSettingsPopover), .when = .diffShown },
            compare_images,
            .{ .name = .@"commitOptions.open", .do = .to(.CommitOptionsMenu) },
            .{ .name = .@"commitTemplates.open", .do = .to(.CommitTemplatesMenu) },
            .{ .name = .@"commit.submit", .do = .to(.@"Commit.Route"), .when = .canCommit, .valid_form = true },
            .{ .name = .@"commit.undo", .do = .to(.@"Prompt.UndoCommit"), .when = .canUndoCommit },
            .{ .name = .@"amend.stop", .do = .to(.@"Op.StopAmend"), .when = .amending },
        },
    },
    // The History of the sidebar, or a branch of it: the commits, of a comparison with a branch
    // where one is asked for, and the commit selected with its files and its diff
    // (docs/ux/ui-catalog.md, sections 6.1 and 6.2).
    .{
        .name = .HistoryView,
        .kind = .main,
        .global = true,
        .requires = of_repository,
        .view_model = t.HistoryModel,
        .lists = &([_]uim.def.Typed{.{ .name = .commits, .type = t.CommitInfo }} ++ diff_lists),
        .actions = &.{
            // The comparison is of the current branch's history: none while another shows, nor
            // with no other branch.
            .{
                .name = .@"compare.branch.select",
                .do = .to(.@"Op.LoadCompare"),
                .when = .canCompareBranch,
                .payload = t.Branch,
            },
            // The list of the branches to compare with, which picks one.
            .{ .name = .@"compareList.toggle", .do = .to(.CompareListFoldout), .when = .canCompareBranch },
            .{ .name = .@"compare.clear", .do = .to(.@"Op.LoadCompare"), .when = .comparing },
            .{ .name = .@"compare.tab.behind", .do = .to(.@"Op.ShowCompareTab"), .when = .comparing },
            .{ .name = .@"compare.tab.ahead", .do = .to(.@"Op.ShowCompareTab"), .when = .comparing },
            // Merges the compared branch into the current one, while it has commits to bring.
            .{ .name = .@"compare.merge", .do = .to(.@"CompareMerge.Route"), .when = .canMergeCompared },
            .{ .name = .@"mergeStrategyMenu.open", .do = .to(.MergeStrategyMenu), .when = .comparing },
            .{ .name = .@"commit.select", .do = .to(.@"Op.LoadDiff"), .payload = t.Shas },
            .{ .name = .@"commitFile.select", .do = .to(.@"Op.LoadDiff"), .payload = t.Path },
            .{
                .name = .@"diff.expand",
                .do = .to(.@"Op.LoadDiff"),
                .when = .diffCanExpand,
                .payload = t.ExpandDiff,
            },
            // Neither a commit's menu nor a drag while commits are moved by the keyboard (ADR 0184).
            .{
                .name = .@"commit.contextMenu",
                .do = .to(.CommitContextMenu),
                .when = .notMoving,
                .payload = t.Commit,
            },
            .{ .name = .@"commitFile.contextMenu", .do = .to(.CommittedFileContextMenu), .payload = t.Path },
            // The items of the menu of a file of a commit, in the menu bar: they are given the
            // file selected (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md,
            // docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
            .{ .name = .@"file.reveal", .do = .to(.@"Op.OpenExternal"), .when = .hasPath, .given = file },
            .{ .name = .@"file.openInEditor", .do = .to(.@"Op.OpenExternal"), .when = .hasPath, .given = file },
            .{ .name = .@"file.openDefault", .do = .to(.@"Op.OpenExternal"), .when = .hasPath, .given = file },
            .{
                .name = .@"file.openInDiffTool",
                .do = .to(.@"Op.OpenInDiffTool"),
                .when = .fileForDiffTool,
                .given = file,
            },
            .{ .name = .@"file.copyPath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath, .given = file },
            .{
                .name = .@"file.copyRelativePath",
                .do = .to(.@"Op.CopyToClipboard"),
                .when = .hasPath,
                .given = file,
            },
            // The commits of the history listed that changed the file, its renames followed; Show
            // All Commits lists every commit again (docs/decisions.md).
            .{ .name = .@"file.history", .do = .to(.@"Op.ShowFileHistory"), .when = .hasPath, .given = file },
            .{ .name = .@"fileHistory.end", .do = .to(.@"Op.ShowFileHistory"), .when = .showsFileHistory },
            // The commits of one person, by their e-mail address, with the search and a file's
            // history; Show Everyone's Commits ends it (docs/decisions.md).
            .{ .name = .@"history.author", .do = .to(.@"Op.ShowAuthorHistory"), .payload = t.AuthorChoice },
            .{
                .name = .@"history.author.clear",
                .do = .to(.@"Op.ShowAuthorHistory"),
                .when = .showsAuthorHistory,
            },
            // The items of the menu of a commit, in the menu bar: they are given the one commit
            // selected, with the conditions of the menu; Reorder acts on the commits selected
            // (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md, ADR 0267).
            .{ .name = .@"commit.amend", .do = .to(.@"Amend.Route"), .when = .commitIsHead, .given = commit },
            .{
                .name = .@"commit.reset",
                .do = .to(.ConfirmResetToCommitDialog),
                .when = .commitNotPushed,
                .given = commit,
            },
            .{
                .name = .@"commit.checkout",
                .do = .to(.@"Prompt.CheckoutCommit"),
                .when = .commitIsNotHead,
                .given = commit,
            },
            .{ .name = .@"commit.reorder", .do = .to(.@"Op.BeginReorder"), .when = .selectedCommitsReorderable },
            .{
                .name = .@"commit.editMessage",
                .do = .to(.EditCommitMessageDialog),
                .when = .canEditMessage,
                .given = commit,
            },
            .{
                .name = .@"commit.createFixup",
                .do = .to(.@"Op.CommitFixup"),
                .when = .canCommitFixup,
                .given = commit,
            },
            .{
                .name = .@"commit.createSquash",
                .do = .to(.@"Op.CommitFixup"),
                .when = .canCommitFixup,
                .given = commit,
            },
            .{ .name = .@"history.autosquash", .do = .to(.@"Autosquash.Route"), .when = .canAutosquash },
            .{
                .name = .@"commit.revert",
                .do = .to(.@"Op.RevertCommit"),
                .when = .oneCommitOfCurrentSelected,
                .given = commit,
            },
            .{
                .name = .@"commit.cherryPick",
                .do = .to(.CherryPickDialog),
                .when = .canCherryPick,
                .given = commit,
            },
            .{
                .name = .@"commit.createBranch",
                .do = .to(.CreateBranchDialog),
                .when = .oneCommitSelected,
                .given = t.SelectedStart,
            },
            .{
                .name = .@"commit.createTag",
                .do = .to(.CreateTagDialog),
                .when = .oneCommitSelected,
                .given = commit,
            },
            .{ .name = .@"tag.delete", .do = .to(.ConfirmDeleteTagDialog), .when = .commitHasTag, .given = commit },
            .{
                .name = .@"commit.viewFiles",
                .do = .to(.@"Op.ShowFiles"),
                .when = .oneCommitSelected,
                .given = commit,
            },
            .{
                .name = .@"commit.exportZip",
                .do = .to(.@"Op.ExportArchive"),
                .when = .oneCommitSelected,
                .given = commit,
            },
            .{ .name = .@"commit.savePatch", .do = .to(.@"Op.SavePatch"), .when = .commitNotMerge, .given = commit },
            .{
                .name = .@"commit.copySha",
                .do = .to(.@"Op.CopyToClipboard"),
                .when = .oneCommitSelected,
                .given = commit,
            },
            .{
                .name = .@"commit.copyTag",
                .do = .to(.@"Op.CopyToClipboard"),
                .when = .commitHasTag,
                .given = commit,
            },
            // The menu of the gutter of a commit's diff, which names the commit (ADR 0166), over
            // the diff of one commit only (ADR 0190).
            .{
                .name = .@"commitDiff.gutter.contextMenu",
                .do = .to(.DiffGutterContextMenu),
                .when = .diffOfOneCommitShown,
                .payload = t.CommitLines,
            },
            .{ .name = .@"diff.expandWholeFile", .do = .to(.@"Op.LoadDiff"), .when = .diffCanExpand },
            .{ .name = .@"diff.collapseExpanded", .do = .to(.@"Op.LoadDiff"), .when = .diffExpandedWhole },
            .{
                .name = .@"diff.text.contextMenu",
                .do = .to(.DiffTextContextMenu),
                .when = .diffShown,
                .payload = t.DiffTextSide,
            },
            .{
                .name = .@"diff.text.select",
                .do = .to(.@"Op.SelectDiffText"),
                .when = .diffShown,
                .payload = t.DiffTextSelection,
            },
            .{ .name = .@"diffSettings.open", .do = .to(.DiffSettingsPopover), .when = .diffShown },
            compare_images,
            // A drag reorders, squashes or cherry-picks: not while something waits.
            .{ .name = .@"commit.drag", .do = .to(.@"Drag.Route"), .when = .dragsCommits, .payload = t.CommitDrag },
            // The description of the commit shown: its button shows it whole or collapses it, and
            // the shell reports whether it is longer than its box collapsed, which only it can
            // measure, and which the button shows for, as GitHub Desktop's expander
            // (`expandable-commit-summary.tsx`, docs/decisions.md).
            .{ .name = .@"commitDescription.toggle", .do = .to(.@"Op.ShowDescription"), .when = .descriptionToggles },
            .{
                .name = .@"commitDescription.measured",
                .do = .to(.@"Op.ShowDescription"),
                .when = .descriptionShown,
                .payload = t.DescriptionMeasured,
            },
            // A link of the summary or the description of the commit shown: an address opens in
            // the browser, an issue of the area Issues is selected there (docs/decisions.md). While
            // View hides the Issues, a message links none of them.
            .{ .name = .@"commit.link.open", .do = .to(.@"Op.OpenLink"), .payload = t.MessageLinkChoice },
            .{
                .name = .@"commit.link.issue",
                .do = .to(.@"Op.ShowIssues"),
                .when = .issuesShown,
                .payload = t.MessageLinkChoice,
            },
            // A commit or a file the message names, as an issue's text does (src/app/message.zig):
            // the history shows the commit selected, the area Files HEAD's tree with the file
            // selected. A person it names sends `history.author`.
            .{ .name = .@"commit.link.commit", .do = .to(.@"Op.ShowCommit"), .payload = t.Commit },
            .{ .name = .@"commit.link.path", .do = .to(.@"Op.ShowFiles"), .payload = t.Path },
            // The list scrolled near the end of the loaded commits.
            .{ .name = .@"history.loadMore", .do = .to(.@"Op.LoadHistory"), .when = .historyHasMore },
            // The text of the search field, sent as it is typed: the list shows the commits of the
            // history found by it, the whole history searched; an empty text shows the history
            // again. Not over a comparison, nor while commits are moved.
            .{
                .name = .@"history.search",
                .do = .to(.@"Op.SearchHistory"),
                .when = .canSearchHistory,
                .payload = t.HistorySearch,
            },
            // The options of the list, in View of the menu bar: the graph beside the commits shown
            // or hidden, and the order of the commits (docs/decisions.md, "The graph of the
            // history").
            .{ .name = .@"history.graph.toggle", .do = .to(.@"Op.SaveHistoryOptions") },
            .{ .name = .@"history.order.set", .do = .to(.@"Op.SaveHistoryOptions"), .payload = t.HistoryOrder },
            // Commits moved by the keyboard: the place goes one row towards the newest commit or
            // the oldest, the commits are dropped there as a drag drops them, or the move ends
            // (docs/adr/index.md#0184).
            .{ .name = .@"reorder.up", .do = .to(.@"Op.MoveReorderPlace"), .when = .placeCanGoUp },
            .{ .name = .@"reorder.down", .do = .to(.@"Op.MoveReorderPlace"), .when = .placeCanGoDown },
            .{ .name = .@"reorder.drop", .do = .to(.@"Drop.Route"), .when = .moving },
            .{ .name = .@"reorder.cancel", .do = .to(.@"Op.StopReorder"), .when = .moving },
        },
    },
    // StashView: stashed changes of the current branch, the newest stash GitDesk or GitHub
    // Desktop made on it (ADR 0247).
    .{
        .name = .StashView,
        .kind = .main,
        .global = true,
        .view_model = t.StashModel,
        .lists = &diff_lists,
        .requires = .{ .holds = .hasStash, .otherwise = .to(.ChangesView) },
        .actions = &.{
            .{ .name = .@"stashFile.select", .do = .to(.@"Op.LoadDiff"), .payload = t.Path },
            .{ .name = .@"stashFile.contextMenu", .do = .to(.StashFileContextMenu), .payload = t.Path },
            // The item of the menu of a file of the stash, in the menu bar: it is given the file of
            // the stash selected (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
            .{ .name = .@"stashFile.restore", .do = .to(.@"Op.RestoreStashFile"), .when = .hasPath, .given = file },
            // Its text is selected and copied as in the other views; it grows by nothing.
            .{
                .name = .@"diff.text.contextMenu",
                .do = .to(.DiffTextContextMenu),
                .when = .diffShown,
                .payload = t.DiffTextSide,
            },
            .{
                .name = .@"diff.text.select",
                .do = .to(.@"Op.SelectDiffText"),
                .when = .diffShown,
                .payload = t.DiffTextSelection,
            },
            compare_images,
            .{ .name = .@"stash.restore", .do = .to(.@"Op.RestoreStash") },
            .{ .name = .@"stash.discard", .do = .to(.@"Prompt.DiscardStash") },
        },
    },
    // The Reflog of the sidebar: where HEAD was, entry by entry, the newest first, each with its
    // commit, and the details of the entry selected, as Tower's Reflog lists them; an entry's menu
    // makes a branch at it or resets the current branch to it (docs/decisions.md). View hides it,
    // and a window on it shows the History.
    .{
        .name = .ReflogView,
        .kind = .main,
        .global = true,
        .requires = .{ .holds = .reflogShown, .otherwise = .to(.HistoryView) },
        .view_model = t.ReflogModel,
        .lists = &diff_lists,
        .actions = &.{
            // A row selects its entry and its commit, whose files are read with their diff, as a
            // commit of the history is; a file of them shows its diff.
            .{ .name = .@"reflog.entry.select", .do = .to(.@"Op.LoadDiff"), .payload = t.ReflogChoice },
            .{ .name = .@"commitFile.select", .do = .to(.@"Op.LoadDiff"), .payload = t.Path },
            .{
                .name = .@"diff.expand",
                .do = .to(.@"Op.LoadDiff"),
                .when = .diffCanExpand,
                .payload = t.ExpandDiff,
            },
            .{ .name = .@"diff.expandWholeFile", .do = .to(.@"Op.LoadDiff"), .when = .diffCanExpand },
            .{ .name = .@"diff.collapseExpanded", .do = .to(.@"Op.LoadDiff"), .when = .diffExpandedWhole },
            .{
                .name = .@"diff.text.contextMenu",
                .do = .to(.DiffTextContextMenu),
                .when = .diffShown,
                .payload = t.DiffTextSide,
            },
            .{
                .name = .@"diff.text.select",
                .do = .to(.@"Op.SelectDiffText"),
                .when = .diffShown,
                .payload = t.DiffTextSelection,
            },
            .{ .name = .@"diffSettings.open", .do = .to(.DiffSettingsPopover), .when = .diffShown },
            compare_images,
            .{ .name = .@"reflog.entry.contextMenu", .do = .to(.ReflogEntryContextMenu), .payload = t.Commit },
            // The items of the menu of an entry, in the menu bar: they are given the commit of the
            // entry selected (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md, ADR 0267).
            .{
                .name = .@"reflog.createBranch",
                .do = .to(.CreateBranchDialog),
                .when = .entrySelected,
                .given = t.SelectedStart,
            },
            .{
                .name = .@"reflog.reset",
                .do = .to(.ConfirmResetToEntryDialog),
                .when = .canResetToEntry,
                .given = commit,
            },
        },
    },
    // The Files of the sidebar: the files of the last commit, or of one a commit's menu named, as a
    // tree, and the file selected with its lines, each beside the commit that last changed it, as
    // Tower's Blame and Historic File Trees show them (docs/decisions.md). The rows of both are
    // long lists, which the shell reads in ranges.
    .{
        .name = .FilesView,
        .kind = .main,
        .global = true,
        .requires = of_repository,
        .view_model = t.FilesModel,
        .lists = &.{
            .{ .name = .fileTree, .type = t.FileTreeRow },
            .{ .name = .fileLines, .type = t.FileLineRow },
        },
        .actions = &.{
            .{ .name = .@"files.file.select", .do = .to(.@"Op.ShowFile"), .payload = t.Path },
            .{ .name = .@"files.file.contextMenu", .do = .to(.TreeFileContextMenu), .payload = t.Path },
            // The commit of a line's gutter: the history shows it selected.
            .{ .name = .@"files.blame.select", .do = .to(.@"Op.ShowCommit"), .payload = t.Commit },
            // The bar over the files of a commit: HEAD's files again.
            .{ .name = .@"files.end", .do = .to(.@"Op.ShowFiles"), .when = .showsFilesAtCommit },
            // The items of the menu of a file of the tree, in the menu bar: they are given the file
            // selected (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md,
            // docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
            .{ .name = .@"file.reveal", .do = .to(.@"Op.OpenExternal"), .when = .hasPath, .given = file },
            .{ .name = .@"file.openInEditor", .do = .to(.@"Op.OpenExternal"), .when = .hasPath, .given = file },
            .{ .name = .@"file.openDefault", .do = .to(.@"Op.OpenExternal"), .when = .hasPath, .given = file },
            .{ .name = .@"file.copyPath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath, .given = file },
            .{
                .name = .@"file.copyRelativePath",
                .do = .to(.@"Op.CopyToClipboard"),
                .when = .hasPath,
                .given = file,
            },
            .{ .name = .@"file.history", .do = .to(.@"Op.ShowFileHistory"), .when = .hasPath, .given = file },
        },
    },
    // The Issues of the sidebar, or a milestone of it: the issues the filter shows, nested under
    // their parents or on a board, and the issue selected
    // (docs/adr/0286-issues-are-an-area-of-the-window.md).
    // View hides them, and a window on them shows the Changes (docs/decisions.md).
    .{
        .name = .IssuesView,
        .kind = .main,
        .global = true,
        .requires = .{ .holds = .issuesShown, .otherwise = .to(.ChangesView) },
        .form = .IssueForm,
        .view_model = t.IssuesModel,
        .actions = &.{
            // A row, or an issue the detail names or its text refers to.
            .{ .name = .@"issue.select", .do = .to(.@"Op.SelectIssue"), .payload = t.IssueChoice },
            .{ .name = .@"issues.search", .do = .to(.@"Op.FilterIssues"), .payload = t.IssueSearch },
            .{ .name = .@"issues.state", .do = .to(.@"Op.FilterIssues"), .payload = t.IssueStateChoice },
            .{ .name = .@"issues.label", .do = .to(.@"Op.FilterIssues"), .payload = t.LabelChoice },
            // The toolbar's List | Board, and View's Show as List and Show as Board.
            .{ .name = .@"issues.layout", .do = .to(.@"Op.FilterIssues"), .payload = t.IssuesLayoutChoice },
            // The toolbar's New Issue, and the button of "No issues yet".
            .{ .name = .@"issue.new.open", .do = .to(.NewIssueDialog) },
            // The board's Edit Columns…, and View's: the workflow states the settings name.
            .{ .name = .@"issues.columns.open", .do = .to(.EditColumnsDialog), .when = .canEditColumns },
            // The toolbar's Sync Issues: merges the remote's issues and pushes them.
            .{ .name = .@"issues.sync", .do = .to(.@"Op.SyncIssues"), .when = .canSyncIssues },
            // The detail's title and description, edited in place in the form: begun, written,
            // or ended unwritten.
            .{ .name = .@"issue.text.edit", .do = .to(.@"Op.EditIssueText"), .payload = t.IssueTextChoice },
            .{ .name = .@"issue.text.save", .do = .to(.@"Op.EditIssue"), .payload = t.IssueTextChoice },
            .{ .name = .@"issue.text.cancel", .do = .to(.@"Op.EditIssueText"), .payload = t.IssueTextChoice },
            // The detail's fields, each written as it is picked.
            .{ .name = .@"issue.labels", .do = .to(.@"Op.EditIssue"), .payload = t.IssueLabels },
            .{ .name = .@"issue.milestone", .do = .to(.@"Op.EditIssue"), .payload = t.IssueMilestone },
            .{ .name = .@"issue.parent", .do = .to(.@"Op.EditIssue"), .payload = t.IssueParent },
            .{ .name = .@"issue.blockedBy", .do = .to(.@"Op.EditIssue"), .payload = t.IssueBlockers },
            // A card of the board dropped in a column, at a place among its cards; and the issue
            // selected moved to a column by Move to or its workflow state's pop-up, in the list as
            // on the board (`IssueDetails.workflowStates`).
            .{ .name = .@"issue.move", .do = .to(.@"Op.EditIssue"), .payload = t.IssueMoveChoice },
            // Comment, which writes the comment the form holds, and Close Issue, Reopen Issue on a
            // closed one.
            .{ .name = .@"issue.comment", .do = .to(.@"Op.CommentOnIssue"), .valid_form = true },
            // What the description edited or the comment holds before its caret, with each
            // keystroke, which the model's `completion` completes; and the list closed
            // (docs/decisions.md).
            .{ .name = .@"issue.complete", .do = .to(.@"Op.Complete"), .payload = t.CompletionAt },
            .{ .name = .@"issue.completion.close", .do = .to(.@"Op.Complete") },
            .{ .name = .@"issue.close", .do = .to(.@"Op.CloseIssue"), .when = .canCloseIssue },
            .{ .name = .@"issue.reopen", .do = .to(.@"Op.ReopenIssue"), .when = .canReopenIssue },
            // A commit the detail lists as related to the issue, or its text refers to: the history
            // shows it selected.
            .{ .name = .@"issue.commit.select", .do = .to(.@"Op.ShowCommit"), .payload = t.Commit },
            // A person the issue names, or its text refers to: the history of HEAD shows their
            // commits.
            .{ .name = .@"history.author", .do = .to(.@"Op.ShowAuthorHistory"), .payload = t.AuthorChoice },
            // A file the text refers to: the area Files shows HEAD's tree with it selected
            // (src/app/references.zig).
            .{ .name = .@"issue.path.show", .do = .to(.@"Op.ShowFiles"), .payload = t.Path },
            // A link of the description or of a comment as read: its address opens in the browser.
            .{ .name = .@"issue.link.open", .do = .to(.@"Op.OpenLink"), .payload = t.IssueLinkChoice },
        },
    },
};
