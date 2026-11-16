//! GitDesk's UI machine: its views, the actions each accepts, and the routes
//! and operations between them (uim/docs/ui-machine-format.md). The names
//! are those of docs/ux/ui-catalog.md, and the types of the values are in
//! types.zig. `M` is the machine as the core runs it.

const uim = @import("uim");
pub const types = @import("types.zig");
pub const texts = @import("texts.zig");
const t = types;
const State = t.State;

pub const machine: uim.Machine = .{
    .start = .to(.@"Op.LoadAppState"),
    .state = t.State,
    .texts = texts,
    // `Git.Failed`: a command of git failed. What a shell fails an effect of the platform with
    // (ADR 0065), which the app core words: `Shell.Unsupported`, the shell doesn't run the effect;
    // `Path.Missing`, what it is to open or show is not there; `Shell.Refused`, the platform was
    // asked and didn't do it.
    .other_errors = &.{ .@"Git.Failed", .@"Shell.Unsupported", .@"Path.Missing", .@"Shell.Refused" },
    // Only the app core raises these. `Form.Invalid`: a submitted form is not valid;
    // `Input.Invalid`: a payload holds what its type can't rule out; `Result.Invalid`: a
    // result does; `Git.MergeConflict`: a step failed, and the status it left has conflicts.
    .core_errors = &.{ .@"Form.Invalid", .@"Input.Invalid", .@"Result.Invalid", .@"Git.MergeConflict" },
    .conditions = conditions,
    .errors = &.{ .{ .name = .Cancelled, .do = .stay }, .{ .name = .any, .do = .to(.ErrorDialog) } },
    .notifications = &.{
        .{ .name = .status, .type = t.Status },
        .{ .name = .settings, .type = t.Settings },
    },
    .forms = &.{
        .{ .name = .WelcomeConfigureGit, .type = t.IdentityFields },
        .{ .name = .AppSettingsDialog, .type = t.IdentityFields },
        .{ .name = .CreateRepositoryDialog, .type = t.CreateRepositoryFields },
        .{ .name = .AddLocalRepositoryDialog, .type = t.PathFields },
        .{ .name = .CloneRepositoryDialog, .type = t.CloneFields },
        .{ .name = .RepositorySettingsDialog, .type = t.RemoteFields },
        .{ .name = .CreateAliasDialog, .type = t.AliasFields },
        .{ .name = .AddWorktreeDialog, .type = t.WorktreeFields },
        .{ .name = .CreateBranchDialog, .type = t.NameFields },
        .{ .name = .RenameBranchDialog, .type = t.NameFields },
        .{ .name = .CreateTagDialog, .type = t.NameFields },
        .{ .name = .MergeDialog, .type = t.MergeFields },
        .{ .name = .RebaseDialog, .type = t.BranchPickFields },
        .{ .name = .CherryPickDialog, .type = t.BranchPickFields },
        .{ .name = .CommitMessageForm, .type = t.CommitMessageFields },
    },
    .global = &.{
        .{ .name = .@"app.settings.open", .do = .to(.AppSettingsDialog) },
        .{ .name = .@"app.about.open", .do = .to(.AboutDialog) },
        .{ .name = .@"app.cli.install", .do = .to(.@"Op.InstallCLI") },
        .{ .name = .@"app.quit", .do = .quit },
        // The app became active again: the working tree may have changed behind its back.
        .{ .name = .@"app.activated", .do = .to(.@"Op.RefreshStatus") },
        .{ .name = .@"repository.create.open", .do = .to(.CreateRepositoryDialog) },
        .{ .name = .@"repository.addLocal.open", .do = .to(.AddLocalRepositoryDialog) },
        .{ .name = .@"repository.clone.open", .do = .to(.CloneRepositoryDialog) },
        .{ .name = .@"repository.remove.open", .do = .to(.@"Prompt.RemoveRepository") },
        .{ .name = .@"repository.settings.open", .do = .to(.RepositorySettingsDialog) },
        .{ .name = .@"view.changes", .do = .to(.ChangesView), .when = .notInChangesView },
        .{ .name = .@"view.history", .do = .to(.HistoryView), .when = .notInHistoryView },
        .{ .name = .@"branch.compare", .do = .to(.HistoryView) },
        .{ .name = .@"stash.show", .do = .to(.StashView), .when = .hasStashAndNotInStashView },
        .{ .name = .@"repositoryList.toggle", .do = .to(.RepositoryListFoldout) },
        .{ .name = .@"branchList.toggle", .do = .to(.BranchListFoldout) },
        .{ .name = .@"worktreeList.toggle", .do = .to(.WorktreeListFoldout) },
        // View › Show Repository List
        .{ .name = .@"repositoryList.open", .do = .to(.RepositoryListFoldout) },
        // View › Show Branches List
        .{ .name = .@"branchList.open", .do = .to(.BranchListFoldout) },
        // View › Show Worktrees List
        .{ .name = .@"worktreeList.open", .do = .to(.WorktreeListFoldout) },
        .{ .name = .@"remoteMenu.toggle", .do = .to(.RemoteActionMenu) },
        .{ .name = .@"remote.primary", .do = .to(.@"RemoteAction.Route"), .when = .remoteIdle },
        .{ .name = .@"remote.fetch", .do = .to(.@"Op.Fetch"), .when = .canFetch },
        .{ .name = .@"remote.pull", .do = .to(.@"Op.Pull"), .when = .canPull },
        .{ .name = .@"remote.push", .do = .to(.@"Push.Route"), .when = .canPush },
        .{ .name = .@"remote.forcePush", .do = .to(.@"Prompt.ForcePush"), .when = .remoteDiverged },
        .{ .name = .@"branch.publish", .do = .to(.@"Op.PublishBranch"), .when = .branchUnpublished },
        .{ .name = .@"branch.new.open", .do = .to(.CreateBranchDialog) },
        .{ .name = .@"branch.rename.open", .do = .to(.RenameBranchDialog) },
        // The default branch can't be deleted.
        .{ .name = .@"branch.delete.open", .do = .to(.DeleteBranchDialog), .when = .actsOnNonDefaultBranch },
        .{ .name = .@"branch.merge.open", .do = .to(.MergeDialog), .params = .of(.{ .mergeOrSquash = .merge }) },
        .{
            .name = .@"branch.squashMerge.open",
            .do = .to(.MergeDialog),
            .params = .of(.{ .mergeOrSquash = .squash }),
        },
        .{ .name = .@"branch.rebase.open", .do = .to(.RebaseDialog) },
        .{
            .name = .@"branch.updateFromDefault",
            .do = .to(.@"Op.Merge"),
            .when = .branchIsNotDefault,
        },
        .{ .name = .@"changes.discardAll", .do = .to(.ConfirmDiscardAllChangesDialog), .when = .hasChanges },
        .{ .name = .@"changes.stashAll", .do = .to(.@"Op.StashAll"), .when = .hasChanges },
        .{ .name = .@"worktree.new.open", .do = .to(.AddWorktreeDialog) },
        .{ .name = .@"conflicts.view", .do = .to(.ConflictsDialog), .when = .operationInProgress },
        .{ .name = .@"repository.openInEditor", .do = .to(.@"Op.OpenExternal") },
        .{ .name = .@"repository.showInFinder", .do = .to(.@"Op.OpenExternal") },
        .{ .name = .@"repository.openInTerminal", .do = .to(.@"Op.OpenExternal") },
        .{ .name = .@"repository.openWith", .do = .to(.@"Op.OpenExternal") },
        .{ .name = .@"file.reveal", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"file.openInEditor", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"file.openDefault", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"help.open", .do = .to(.@"Op.OpenExternal"), .payload = t.HelpOpen },
        .{ .name = .@"repository.copyName", .do = .to(.@"Op.CopyToClipboard") },
        .{ .name = .@"repository.copyPath", .do = .to(.@"Op.CopyToClipboard") },
        .{ .name = .@"branch.copyName", .do = .to(.@"Op.CopyToClipboard") },
        .{ .name = .@"commit.copySha", .do = .to(.@"Op.CopyToClipboard"), .when = .hasSha },
        .{ .name = .@"file.copyPath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath },
        .{ .name = .@"file.copyRelativePath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath },
        .{ .name = .@"diff.copy", .do = .to(.@"Op.CopyToClipboard") },
        .{ .name = .@"commit.copyTag", .do = .to(.@"Op.CopyToClipboard"), .when = .commitHasTag },
    },
    .views = &.{
        // † Onboarding on the first run: Git author name and email.
        .{
            .name = .WelcomeConfigureGit,
            .kind = .main,
            .form = .WelcomeConfigureGit,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CompleteWelcome"), .valid_form = true },
                .{ .name = .@"app.quit", .do = .quit },
            },
        },
        // GitDesk's own: the app's state could not be loaded at start. Shows the error; the user
        // can try again or quit.
        .{
            .name = .StartErrorView,
            .kind = .main,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"start.retry", .do = .to(.@"Op.LoadAppState") },
                .{ .name = .@"app.quit", .do = .quit },
            },
        },
        // † Blank slate: create, clone or add a repository.
        .{
            .name = .NoRepositoriesView,
            .kind = .main,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"repository.create.open", .do = .to(.CreateRepositoryDialog) },
                .{ .name = .@"repository.clone.open", .do = .to(.CloneRepositoryDialog) },
                .{ .name = .@"repository.addLocal.open", .do = .to(.AddLocalRepositoryDialog) },
                .{ .name = .@"app.settings.open", .do = .to(.AppSettingsDialog) },
                .{ .name = .@"app.about.open", .do = .to(.AboutDialog) },
                .{ .name = .@"app.quit", .do = .quit },
            },
        },
        // ChangesTab active. Main pane shows NoChangesView (with SuggestionCards) or
        // WorkingDiffView.
        .{
            .name = .ChangesView,
            .kind = .main,
            .global = true,
            .form = .CommitMessageForm,
            .view_model = t.ChangesModel,
            .lists = &.{.{ .name = .diffLines, .type = t.DiffRow }},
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
                .{
                    .name = .@"changes.includeAll.toggle",
                    .do = .to(.@"Op.UpdatePartialSelection"),
                    .when = .hasChanges,
                },
                .{
                    .name = .@"changes.file.contextMenu",
                    .do = .to(.ChangedFileContextMenu),
                    .when = .hasChanges,
                    .payload = t.Path,
                },
                .{ .name = .@"changesFilter.open", .do = .to(.ChangesFilterPopover), .when = .hasChanges },
                .{
                    .name = .@"diff.expand",
                    .do = .to(.@"Op.LoadDiff"),
                    .when = .diffCanExpand,
                    .payload = t.ExpandDiff,
                },
                .{
                    .name = .@"diff.line.toggleInclude",
                    .do = .to(.@"Op.UpdatePartialSelection"),
                    .when = .diffShown,
                    .payload = t.LineRange,
                },
                .{
                    .name = .@"diff.hunk.toggleInclude",
                    .do = .to(.@"Op.UpdatePartialSelection"),
                    .when = .diffShown,
                    .payload = t.Hunk,
                },
                .{
                    .name = .@"diff.gutter.contextMenu",
                    .do = .to(.DiffGutterContextMenu),
                    .when = .diffShown,
                    .payload = t.LineRange,
                },
                .{ .name = .@"diff.text.contextMenu", .do = .to(.DiffTextContextMenu), .when = .diffShown },
                .{ .name = .@"diffSettings.open", .do = .to(.DiffSettingsPopover), .when = .diffShown },
                .{ .name = .@"commitOptions.open", .do = .to(.CommitOptionsMenu) },
                .{
                    .name = .@"commit.submit",
                    .do = .to(.@"Commit.Route"),
                    .when = .canCommit,
                    .valid_form = true,
                    .payload = t.CommitSubmit,
                },
                .{ .name = .@"commit.undo", .do = .to(.@"Prompt.UndoCommit"), .when = .canUndoCommit },
                .{ .name = .@"amend.stop", .do = .to(.@"Op.StopAmend"), .when = .amending },
            },
        },
        // HistoryTab active. Commit list (optionally comparing to a branch) and CommitDetailsView.
        .{
            .name = .HistoryView,
            .kind = .main,
            .global = true,
            .view_model = t.HistoryModel,
            .lists = &.{.{ .name = .commits, .type = t.CommitInfo }},
            .actions = &.{
                .{ .name = .@"compare.branch.select", .do = .to(.@"Op.LoadCompare"), .payload = t.Branch },
                .{ .name = .@"compare.clear", .do = .to(.@"Op.LoadCompare"), .when = .comparing },
                .{ .name = .@"compare.tab.behind", .do = .to(.@"Op.LoadCompare"), .when = .comparing },
                .{ .name = .@"compare.tab.ahead", .do = .to(.@"Op.LoadCompare"), .when = .comparing },
                .{ .name = .@"compare.merge", .do = .to(.@"Op.Merge"), .when = .comparing },
                .{ .name = .@"mergeStrategyMenu.open", .do = .to(.MergeStrategyMenu), .when = .comparing },
                .{ .name = .@"commit.select", .do = .to(.@"Op.LoadDiff"), .payload = t.Shas },
                .{ .name = .@"commitFile.select", .do = .to(.@"Op.LoadDiff"), .payload = t.Path },
                .{
                    .name = .@"diff.expand",
                    .do = .to(.@"Op.LoadDiff"),
                    .when = .diffCanExpand,
                    .payload = t.ExpandDiff,
                },
                .{ .name = .@"commit.contextMenu", .do = .to(.CommitContextMenu), .payload = t.Commit },
                .{ .name = .@"commitFile.contextMenu", .do = .to(.CommittedFileContextMenu), .payload = t.Path },
                .{ .name = .@"diff.text.contextMenu", .do = .to(.DiffTextContextMenu), .when = .diffShown },
                .{ .name = .@"diffSettings.open", .do = .to(.DiffSettingsPopover), .when = .diffShown },
                .{ .name = .@"commit.drag", .do = .to(.@"Drag.Route"), .payload = t.CommitDrag },
                // The list scrolled near the end of the loaded commits.
                .{ .name = .@"history.loadMore", .do = .to(.@"Op.LoadHistory"), .when = .historyHasMore },
            },
        },
        // StashView: stashed changes of the current branch.
        .{
            .name = .StashView,
            .kind = .main,
            .global = true,
            .view_model = t.StashModel,
            .requires = .{ .holds = .hasStash, .otherwise = .to(.ChangesView) },
            .actions = &.{
                .{ .name = .@"stashFile.select", .do = .to(.@"Op.LoadDiff"), .payload = t.Path },
                .{ .name = .@"stash.restore", .do = .to(.@"Op.RestoreStash") },
                .{ .name = .@"stash.discard", .do = .to(.@"Prompt.DiscardStash") },
            },
        },
        // † Reorder mode entered from 'Reorder Commit': drag a commit to its new position.
        .{
            .name = .ReorderMode,
            .kind = .main,
            .global = true,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"reorder.drag", .do = .to(.@"Op.ReorderCommits"), .payload = t.ReorderDrag },
                .{ .name = .@"reorder.cancel", .do = .to(.HistoryView) },
            },
        },
        // Repository picker under RepositoryButton.
        .{
            .name = .RepositoryListFoldout,
            .kind = .foldout,
            .global = true,
            .view_model = t.RepositoryListModel,
            .actions = &.{
                .{ .name = .@"repository.select", .do = .to(.@"Op.SwitchRepository"), .payload = t.Repository },
                .{ .name = .@"addRepositoryMenu.open", .do = .to(.AddRepositoryMenu) },
                .{ .name = .@"repository.contextMenu", .do = .to(.RepositoryContextMenu), .payload = t.Repository },
                .{ .name = .@"repositoryList.toggle", .do = .back },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Branch picker under BranchButton.
        .{
            .name = .BranchListFoldout,
            .kind = .foldout,
            .global = true,
            .view_model = t.BranchListModel,
            .actions = &.{
                .{ .name = .@"branch.checkout", .do = .to(.@"Checkout.Route"), .payload = t.Branch },
                .{ .name = .@"branch.contextMenu", .do = .to(.BranchContextMenu), .payload = t.Branch },
                .{ .name = .@"branchList.toggle", .do = .back },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Worktree picker under WorktreeButton.
        .{
            .name = .WorktreeListFoldout,
            .kind = .foldout,
            .global = true,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"worktree.select", .do = .to(.@"Op.SwitchWorktree"), .payload = t.Worktree },
                .{ .name = .@"worktree.contextMenu", .do = .to(.WorktreeContextMenu), .payload = t.Worktree },
                .{ .name = .@"worktreeList.toggle", .do = .back },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Drop-down under RemoteActionMenuButton: Fetch, Force push (when diverged).
        .{
            .name = .RemoteActionMenu,
            .kind = .menu,
            .global = true,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .dismiss, .do = .back },
            },
        },
        // 'Add ▾' menu in RepositoryListFoldout.
        .{
            .name = .AddRepositoryMenu,
            .kind = .menu,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"repository.clone.open", .do = .to(.CloneRepositoryDialog) },
                .{ .name = .@"repository.create.open", .do = .to(.CreateRepositoryDialog) },
                .{ .name = .@"repository.addLocal.open", .do = .to(.AddLocalRepositoryDialog) },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on a RepositoryRow (params: repository).
        .{
            .name = .RepositoryContextMenu,
            .kind = .menu,
            .global = true,
            .params = t.Repository,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"repository.alias.create", .do = .to(.CreateAliasDialog) },
                .{ .name = .@"worktreeList.open", .do = .to(.WorktreeListFoldout) },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on a BranchRow (params: branch).
        .{
            .name = .BranchContextMenu,
            .kind = .menu,
            .global = true,
            .params = t.Branch,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"branch.checkoutInWorktree", .do = .to(.AddWorktreeDialog) },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // † Right-click on a WorktreeRow (params: worktree).
        .{
            .name = .WorktreeContextMenu,
            .kind = .menu,
            .global = true,
            .params = t.Worktree,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"worktree.remove", .do = .to(.@"Prompt.RemoveWorktree") },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on a ChangedFileRow (params: path).
        .{
            .name = .ChangedFileContextMenu,
            .kind = .menu,
            .global = true,
            .params = t.Path,
            .view_model = t.ChangedFileMenuModel,
            .actions = &.{
                .{ .name = .@"changes.file.discard", .do = .to(.@"Prompt.DiscardChanges") },
                .{ .name = .@"changes.file.ignore", .do = .to(.@"Op.IgnorePath") },
                .{
                    .name = .@"changes.file.ignoreExtension",
                    .do = .to(.@"Op.IgnorePath"),
                    .when = .pathHasExtension,
                },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on a CommittedFileRow (params: path).
        .{
            .name = .CommittedFileContextMenu,
            .kind = .menu,
            .global = true,
            .params = t.Path,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click in the gutter of a working-tree diff (params: path, from, to).
        .{
            .name = .DiffGutterContextMenu,
            .kind = .menu,
            .global = true,
            .params = t.LineRange,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"diff.line.discard", .do = .to(.@"Prompt.DiscardChanges") },
                .{
                    .name = .@"diff.hunk.discard",
                    .do = .to(.@"Prompt.DiscardChanges"),
                    .params = .of(.{ .wholeHunk = true }),
                },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on diff text: Copy, Select All, Expand Whole File.
        .{
            .name = .DiffTextContextMenu,
            .kind = .menu,
            .global = true,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"diff.expandWholeFile", .do = .to(.@"Op.LoadDiff"), .when = .diffCanExpand },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on a CommitRow (params: sha).
        .{
            .name = .CommitContextMenu,
            .kind = .menu,
            .global = true,
            .params = t.Commit,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"commit.amend", .do = .to(.@"Amend.Route"), .when = .commitIsHead },
                .{
                    .name = .@"commit.reset",
                    .do = .to(.ConfirmResetToCommitDialog),
                    .when = .commitNotPushed,
                },
                .{
                    .name = .@"commit.checkout",
                    .do = .to(.@"Prompt.CheckoutCommit"),
                    .when = .commitIsNotHead,
                },
                .{ .name = .@"commit.reorder", .do = .to(.ReorderMode) },
                .{ .name = .@"commit.revert", .do = .to(.@"Op.RevertCommit") },
                .{ .name = .@"commit.createBranch", .do = .to(.CreateBranchDialog), .payload = t.StartPoint },
                .{ .name = .@"commit.createTag", .do = .to(.CreateTagDialog) },
                .{ .name = .@"tag.delete", .do = .to(.ConfirmDeleteTagDialog), .when = .commitHasTag },
                .{ .name = .@"commit.cherryPick", .do = .to(.CherryPickDialog) },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Filter options: included/excluded/new/modified/deleted (view-local state).
        .{
            .name = .ChangesFilterPopover,
            .kind = .popover,
            .global = true,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"changesFilter.close", .do = .back },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Diff settings: hide whitespace, unified/split.
        .{
            .name = .DiffSettingsPopover,
            .kind = .popover,
            .global = true,
            .view_model = t.DiffSettingsModel,
            .actions = &.{
                .{ .name = .@"diffSettings.hideWhitespace.toggle", .do = .to(.@"Op.SaveDiffSettings") },
                .{ .name = .@"diffSettings.layout.set", .do = .to(.@"Op.SaveDiffSettings"), .payload = t.DiffLayout },
                .{ .name = .@"diffSettings.close", .do = .back },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Commit options: bypass hooks, signed-off-by trailer, allow empty commit.
        .{
            .name = .CommitOptionsMenu,
            .kind = .menu,
            .view_model = t.ViewModel,
            .actions = &.{
                .{
                    .name = .@"commitOptions.toggle",
                    .do = .to(.@"Op.SetCommitOption"),
                    .payload = t.CommitOptionToggle,
                },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Merge commit / Squash and merge / Rebase (History compare footer).
        .{
            .name = .MergeStrategyMenu,
            .kind = .menu,
            .view_model = t.ViewModel,
            .actions = &.{
                .{
                    .name = .@"merge.strategy.select",
                    .do = .to(.@"Op.SetMergeStrategy"),
                    .payload = t.MergeStrategyChoice,
                },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // File › New Repository…: name, path, description, README, .gitignore, license.
        .{
            .name = .CreateRepositoryDialog,
            .kind = .dialog,
            .form = .CreateRepositoryDialog,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CreateRepository"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // File › Add Local Repository…: path picker.
        .{
            .name = .AddLocalRepositoryDialog,
            .kind = .dialog,
            .form = .AddLocalRepositoryDialog,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.AddLocalRepository"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
                .{ .name = .@"repository.create.open", .do = .to(.CreateRepositoryDialog) },
            },
        },
        // File › Clone Repository…: URL and local path.
        .{
            .name = .CloneRepositoryDialog,
            .kind = .dialog,
            .form = .CloneRepositoryDialog,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CloneRepository"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Remote URL, .gitignore editor, local/global git config.
        .{
            .name = .RepositorySettingsDialog,
            .kind = .dialog,
            .form = .RepositorySettingsDialog,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.SaveRepositorySettings"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Remove from GitDesk, optionally move the folder to Trash.
        .{
            .name = .RemoveRepositoryDialog,
            .kind = .dialog,
            .params = t.MaybeRepository,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{
                    .name = .@"repository.remove.submit",
                    .do = .to(.@"Op.RemoveRepository"),
                    .payload = t.RemoveRepositoryChoice,
                },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Give a repository a display alias in the list.
        .{
            .name = .CreateAliasDialog,
            .kind = .dialog,
            .form = .CreateAliasDialog,
            .params = t.Repository,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.SetRepositoryAlias"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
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
            },
        },
        // New branch from the current branch (or from a commit). The core sanitizes the name.
        .{
            .name = .CreateBranchDialog,
            .kind = .dialog,
            .form = .CreateBranchDialog,
            .params = t.MaybeStartPoint,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CreateBranch"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Uncommitted changes: leave them on the current branch (stash) or bring them along.
        .{
            .name = .SwitchBranchDialog,
            .kind = .dialog,
            .params = t.MaybeBranch,
            .view_model = t.SwitchBranchModel,
            .actions = &.{
                .{
                    .name = .@"branch.switch.submit",
                    .do = .to(.@"SwitchBranch.Route"),
                    .payload = t.SwitchBranchChoice,
                },
                .{ .name = .@"dialog.cancel", .do = .back },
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
            },
        },
        // Pick a branch to merge into the current branch; split button picks the strategy (params:
        // mergeOrSquash).
        .{
            .name = .MergeDialog,
            .kind = .dialog,
            .form = .MergeDialog,
            .params = t.MergeParams,
            .view_model = t.BranchPickModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.Merge"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Pick a base branch to rebase the current branch onto.
        .{
            .name = .RebaseDialog,
            .kind = .dialog,
            .form = .RebaseDialog,
            .params = t.MaybeBranch,
            .view_model = t.BranchPickModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Rebase.Route"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Rebase will require force push.
        .{
            .name = .ConfirmRebaseForcePushDialog,
            .kind = .dialog,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.Rebase") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Tag the selected commit.
        .{
            .name = .CreateTagDialog,
            .kind = .dialog,
            .form = .CreateTagDialog,
            .params = t.MaybeSha,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CreateTag"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Pick the target branch for the selected commit(s).
        .{
            .name = .CherryPickDialog,
            .kind = .dialog,
            .form = .CherryPickDialog,
            .params = t.Commit,
            .view_model = t.BranchPickModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CherryPick"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
                .{ .name = .@"branch.new.open", .do = .to(.CreateBranchDialog) },
            },
        },
        // Amending a pushed commit will require force push.
        .{
            .name = .AmendRequiresForcePushDialog,
            .kind = .dialog,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.BeginAmend") },
                .{ .name = .@"dialog.cancel", .do = .back },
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
            },
        },
        // Resolve conflicts before Merge/Rebase/Cherry-pick/Revert, or those a command left that is
        // over, such as a stash pop. Closing leaves them as they are (banner).
        .{
            .name = .ConflictsDialog,
            .kind = .dialog,
            .view_model = t.ConflictsModel,
            .actions = &.{
                .{ .name = .@"conflict.useOurs", .do = .to(.@"Op.ResolveConflictedFile"), .payload = t.Path },
                .{ .name = .@"conflict.useTheirs", .do = .to(.@"Op.ResolveConflictedFile"), .payload = t.Path },
                .{ .name = .@"conflict.undo", .do = .to(.@"Op.ResolveConflictedFile"), .payload = t.Path },
                .{ .name = .@"conflict.openInEditor", .do = .to(.@"Op.OpenConflictExternally"), .payload = t.Path },
                .{ .name = .@"conflict.openDefault", .do = .to(.@"Op.OpenConflictExternally"), .payload = t.Path },
                .{ .name = .@"conflict.reveal", .do = .to(.@"Op.OpenConflictExternally"), .payload = t.Path },
                .{ .name = .@"conflict.openCommandLine", .do = .to(.@"Op.OpenConflictExternally") },
                .{
                    .name = .@"operation.abort",
                    .do = .to(.ConfirmAbortOperationDialog),
                    .when = .operationInProgress,
                },
                .{ .name = .@"operation.continue", .do = .to(.@"Op.ContinueOperation"), .when = .canContinue },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Confirm aborting the merge/rebase/cherry-pick/revert, or giving up the conflicts left.
        .{
            .name = .ConfirmAbortOperationDialog,
            .kind = .dialog,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.AbortOperation") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Settings: Integrations, Git, Appearance, Notifications, Prompts, Advanced, Accessibility.
        .{
            .name = .AppSettingsDialog,
            .kind = .dialog,
            .form = .AppSettingsDialog,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.SaveAppSettings"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
                .{ .name = .@"notifications.grantPermission", .do = .to(.@"Op.RequestNotificationPermission") },
                .{ .name = .@"git.config.edit", .do = .to(.@"Op.OpenExternal"), .then = .stay },
            },
        },
        // † Version, release notes, check for updates.
        .{
            .name = .AboutDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"about.checkForUpdates", .do = .to(.@"Op.CheckForUpdates") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Generic error from an operation (the Shown event carries the error).
        .{
            .name = .ErrorDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .back },
                .{ .name = .@"dialog.cancel", .do = .back },
                .{ .name = .@"error.openInTerminal", .do = .to(.@"Op.OpenExternal") },
            },
        },
        // Confirm discarding file/line/hunk changes (moved to Trash).
        .{
            .name = .ConfirmDiscardChangesDialog,
            .kind = .dialog,
            .params = t.DiscardParams,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.DiscardChanges") },
                .{ .name = .@"dialog.cancel", .do = .back },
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
            },
        },
        // † Confirm dropping the stash.
        .{
            .name = .ConfirmDiscardStashDialog,
            .kind = .dialog,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.DiscardStash") },
                .{ .name = .@"dialog.cancel", .do = .back },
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
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Are you sure you want to force push?
        .{
            .name = .ConfirmForcePushDialog,
            .kind = .dialog,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.ForcePush") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Confirm undoing the last commit.
        .{
            .name = .ConfirmUndoCommitDialog,
            .kind = .dialog,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.UndoCommit") },
                .{ .name = .@"dialog.cancel", .do = .back },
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
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Some included changes are hidden by the filter.
        .{
            .name = .ConfirmCommitFilteredChangesDialog,
            .kind = .dialog,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.Commit") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Reset the branch to the selected (unpushed) commit.
        .{
            .name = .ConfirmResetToCommitDialog,
            .kind = .dialog,
            .params = t.Commit,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.ResetToCommit") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Delete a local tag.
        .{
            .name = .ConfirmDeleteTagDialog,
            .kind = .dialog,
            .params = t.MaybeSha,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.DeleteTag") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
    },
    .routes = &.{
        // First run shows onboarding, then the blank slate until a repository exists.
        .{ .name = .@"App.Route", .cases = &.{
            .{ .when = .welcomePending, .do = .to(.WelcomeConfigureGit) },
            .{ .when = .noRepositories, .do = .to(.NoRepositoriesView) },
        }, .otherwise = .to(.ChangesView) },
        // Amend mode, filtered-out changes, or a normal commit.
        .{ .name = .@"Commit.Route", .cases = &.{
            .{ .when = .amending, .do = .to(.@"Op.AmendCommit") },
            .{ .when = .commitHidesChangesAndPromptIsOn, .do = .to(.ConfirmCommitFilteredChangesDialog) },
        }, .otherwise = .to(.@"Op.Commit") },
        // † Commit drag and drop: reorder within the list, squash onto a commit, cherry-pick onto
        // a branch.
        .{ .name = .@"Drag.Route", .cases = &.{
            .{ .when = .droppedOnCommitList, .do = .to(.@"Op.ReorderCommits") },
            .{ .when = .droppedOnCommit, .do = .to(.@"Op.SquashCommits") },
        }, .otherwise = .to(.@"Op.CherryPick") },
        // RemoteActionButton: what the toolbar's primary remote button does right now.
        .{ .name = .@"RemoteAction.Route", .cases = &.{
            .{ .when = .hasNoRemote, .do = .to(.RepositorySettingsDialog) },
            .{ .when = .branchUnpublished, .do = .to(.@"Op.PublishBranch") },
            .{ .when = .remoteAhead, .do = .to(.@"Op.Push") },
            .{ .when = .canPull, .do = .to(.@"Op.Pull") },
        }, .otherwise = .to(.@"Op.Fetch") },
        // Repository › Push (⌘P): asks for the remote if there is none, publishes an unpublished
        // branch, otherwise pushes.
        .{ .name = .@"Push.Route", .cases = &.{
            .{ .when = .hasNoRemote, .do = .to(.RepositorySettingsDialog) },
            .{ .when = .branchUnpublished, .do = .to(.@"Op.PublishBranch") },
        }, .otherwise = .to(.@"Op.Push") },
        // Checking out with uncommitted changes asks, brings or stashes (Settings › Prompts).
        .{ .name = .@"Checkout.Route", .cases = &.{
            .{ .when = .noChanges, .do = .to(.@"Op.CheckoutBranch") },
            .{ .when = .asksOnBranchSwitch, .do = .to(.SwitchBranchDialog) },
            .{ .when = .bringsChangesOnBranchSwitch, .do = .to(.@"Op.CheckoutBranch") },
        }, .otherwise = .to(.@"Op.StashAndCheckout") },
        // Choice made in SwitchBranchDialog.
        .{ .name = .@"SwitchBranch.Route", .cases = &.{
            .{ .when = .choseToLeaveChanges, .do = .to(.@"Op.StashAndCheckout") },
        }, .otherwise = .to(.@"Op.CheckoutBranch") },
        // Amending a pushed commit warns about force push first.
        .{ .name = .@"Amend.Route", .cases = &.{
            .{ .when = .commitPushed, .do = .to(.AmendRequiresForcePushDialog) },
        }, .otherwise = .to(.@"Op.BeginAmend") },
        // † Rebasing a published branch warns about force push first.
        .{ .name = .@"Rebase.Route", .cases = &.{
            .{ .when = .branchPublished, .do = .to(.ConfirmRebaseForcePushDialog) },
        }, .otherwise = .to(.@"Op.Rebase") },
        // Settings › Prompts › discardingChanges: confirm first, or run straight away.
        .{ .name = .@"Prompt.DiscardChanges", .cases = &.{
            .{ .when = .promptsDiscardingChanges, .do = .to(.ConfirmDiscardChangesDialog) },
        }, .otherwise = .to(.@"Op.DiscardChanges") },
        // Settings › Prompts › discardingStash: confirm first, or run straight away.
        .{ .name = .@"Prompt.DiscardStash", .cases = &.{
            .{ .when = .promptsDiscardingStash, .do = .to(.ConfirmDiscardStashDialog) },
        }, .otherwise = .to(.@"Op.DiscardStash") },
        // Settings › Prompts › checkingOutCommit: confirm first, or run straight away.
        .{ .name = .@"Prompt.CheckoutCommit", .cases = &.{
            .{ .when = .promptsCheckingOutCommit, .do = .to(.ConfirmCheckoutCommitDialog) },
        }, .otherwise = .to(.@"Op.CheckoutCommit") },
        // Settings › Prompts › forcePushing: confirm first, or run straight away.
        .{ .name = .@"Prompt.ForcePush", .cases = &.{
            .{ .when = .promptsForcePushing, .do = .to(.ConfirmForcePushDialog) },
        }, .otherwise = .to(.@"Op.ForcePush") },
        // Settings › Prompts › undoCommit: confirm first, or run straight away.
        .{ .name = .@"Prompt.UndoCommit", .cases = &.{
            .{ .when = .promptsUndoCommit, .do = .to(.ConfirmUndoCommitDialog) },
        }, .otherwise = .to(.@"Op.UndoCommit") },
        // Settings › Prompts › removingWorktrees: confirm first, or run straight away.
        .{ .name = .@"Prompt.RemoveWorktree", .cases = &.{
            .{ .when = .promptsRemovingWorktrees, .do = .to(.ConfirmRemoveWorktreeDialog) },
        }, .otherwise = .to(.@"Op.RemoveWorktree") },
        // Settings › Prompts › removingRepositories: confirm first, or run straight away.
        .{ .name = .@"Prompt.RemoveRepository", .cases = &.{
            .{ .when = .promptsRemovingRepositories, .do = .to(.RemoveRepositoryDialog) },
        }, .otherwise = .to(.@"Op.RemoveRepository") },
    },
    // What a call acts on: a repository, or git's global config. The calls of one subject run
    // one at a time.
    .subject = t.Subject,
    .settings = t.CoreSettings,
    // An operation lists the effects its steps ask for; the app core orders them (src/app/steps.zig).
    .operations = &.{
        // Load repositories, settings and the last selected repository.
        .{
            .name = .@"Op.LoadAppState",
            .then = .to(.@"App.Route"),
            .errors = &.{.{ .name = .any, .do = .to(.StartErrorView) }},
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"State.Read", .@"Git.Identity", .@"Git.Status" },
        },
        // Write git user.name/user.email and mark onboarding complete.
        .{
            .name = .@"Op.CompleteWelcome",
            .effects = &.{ .@"Git.SetGlobalConfig", .@"State.Welcomed" },
            .then = .to(.@"App.Route"),
            .request = t.Identity,
            .keeps = Kept,
            .subject = true,
        },
        // Persist application settings and global git config.
        .{
            .name = .@"Op.SaveAppSettings",
            .effects = &.{.@"Git.SetGlobalConfig"},
            .then = .back,
            .request = t.Identity,
            .keeps = Kept,
            .subject = true,
        },
        // Ask the OS for notification permission.
        .{
            .name = .@"Op.RequestNotificationPermission",
            .then = .stay,
            .keeps = Kept,
            .subject = true,
            .effects = &.{.@"Notifications.RequestPermission"},
        },
        // Check for a newer app version.
        .{
            .name = .@"Op.CheckForUpdates",
            .then = .stay,
            .keeps = Kept,
            .subject = true,
            .effects = &.{.@"Updates.Check"},
        },
        // Install the command-line helper.
        .{ .name = .@"Op.InstallCLI", .then = .back, .keeps = Kept, .subject = true, .effects = &.{.@"CLI.Install"} },
        // Open in editor/terminal/Finder/browser/default program (what, from the action and params).
        .{
            .name = .@"Op.OpenExternal",
            .effects = &.{.@"External.Open"},
            .then = .back,
            .params = t.OpenExternalParams,
            .request = t.OpenRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Copy a name, path, SHA, tag or diff text (what from params).
        .{
            .name = .@"Op.CopyToClipboard",
            .effects = &.{.@"Clipboard.Copy"},
            .then = .back,
            .params = t.CopyParams,
            .request = t.ClipboardText,
            .keeps = Kept,
            .subject = true,
        },
        // git init + optional README/.gitignore/LICENSE + initial commit.
        .{
            .name = .@"Op.CreateRepository",
            .effects = &.{ .@"Git.Init", .@"File.Write", .@"Git.Add", .@"Git.Commit", .@"State.Open", .@"Git.Status" },
            .then = .to(.ChangesView),
            .request = t.CreateRepositoryRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Register an existing working tree.
        .{
            .name = .@"Op.AddLocalRepository",
            .effects = &.{ .@"Git.TopLevel", .@"State.Open", .@"Git.Status" },
            .then = .to(.ChangesView),
            .request = t.Path,
            .keeps = Kept,
            .subject = true,
        },
        // git clone with progress.
        .{
            .name = .@"Op.CloneRepository",
            .effects = &.{ .@"Git.Clone", .@"State.Open", .@"Git.Status" },
            .then = .to(.ChangesView),
            .cancellable = true,
            .request = t.CloneRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Write remote URL, .gitignore, local git config.
        .{
            .name = .@"Op.SaveRepositorySettings",
            .effects = &.{ .@"Git.SetRemote", .@"Git.Status" },
            .then = .back,
            .request = t.RemoteSettings,
            .keeps = Kept,
            .subject = true,
        },
        // Forget the repository (optionally trash the folder).
        .{
            .name = .@"Op.RemoveRepository",
            .then = .to(.@"App.Route"),
            .params = t.MaybeRepository,
            .request = t.RemoveRepositoryRequest,
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"State.Forget", .@"Git.Status" },
        },
        // Store a display alias.
        .{
            .name = .@"Op.SetRepositoryAlias",
            .effects = &.{ .@"State.Rename", .@"Git.Status" },
            .then = .back,
            .params = t.Repository,
            .request = t.RepositoryAlias,
            .keeps = Kept,
            .subject = true,
        },
        // Select another repository.
        .{
            .name = .@"Op.SwitchRepository",
            .effects = &.{ .@"State.Open", .@"Git.Status" },
            .then = .to(.ChangesView),
            .params = t.Repository,
            .request = t.Repository,
            .keeps = Kept,
            .subject = true,
        },
        // Select another worktree of the repository.
        .{
            .name = .@"Op.SwitchWorktree",
            .effects = &.{ .@"Worktree.Open", .@"Git.Status" },
            .then = .to(.ChangesView),
            .params = t.Worktree,
            .request = t.Worktree,
            .keeps = Kept,
            .subject = true,
        },
        // git worktree add.
        .{
            .name = .@"Op.AddWorktree",
            .effects = &.{ .@"Git.WorktreeAdd", .@"Git.Status" },
            .then = .back,
            .request = t.AddWorktreeRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git worktree remove.
        .{
            .name = .@"Op.RemoveWorktree",
            .effects = &.{ .@"Git.WorktreeRemove", .@"Git.Status" },
            .then = .back,
            .params = t.Worktree,
            .request = t.Worktree,
            .keeps = Kept,
            .subject = true,
        },
        // git fetch the tracking remote.
        .{
            .name = .@"Op.Fetch",
            .effects = &.{ .@"Git.Fetch", .@"Git.Status" },
            .then = .back,
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // git pull (merge or rebase per config).
        .{
            .name = .@"Op.Pull",
            .effects = &.{ .@"Git.Pull", .@"Git.Status" },
            .then = .back,
            .errors = &.{
                .{ .name = .@"Git.MergeConflict", .do = .to(.ConflictsDialog) },
            },
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // git push (commits and tags).
        .{
            .name = .@"Op.Push",
            .effects = &.{ .@"Git.Push", .@"Git.Status" },
            .then = .back,
            .errors = &.{
                .{ .name = .@"Git.PushRejected", .do = .to(.PushRejectedDialog) },
            },
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // git push --force-with-lease.
        .{
            .name = .@"Op.ForcePush",
            .effects = &.{ .@"Git.Push", .@"Git.Status" },
            .then = .back,
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // git push -u for a new branch.
        .{
            .name = .@"Op.PublishBranch",
            .effects = &.{ .@"Git.Push", .@"Git.Status" },
            .then = .back,
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // git branch <name> [<commit>]; then check it out.
        .{
            .name = .@"Op.CreateBranch",
            .effects = &.{ .@"Git.Branch", .@"Git.Status" },
            .then = .replace(.@"Checkout.Route"),
            .params = t.MaybeStartPoint,
            .request = t.CreateBranchRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git switch, carrying uncommitted changes.
        .{
            .name = .@"Op.CheckoutBranch",
            .effects = &.{ .@"Git.Switch", .@"Git.Status" },
            .then = .back,
            .params = t.MaybeBranch,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // Stash changes on the current branch, then switch.
        .{
            .name = .@"Op.StashAndCheckout",
            .effects = &.{ .@"Git.StashPush", .@"Git.Switch", .@"Git.Status" },
            .then = .back,
            .params = t.MaybeBranch,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // git branch -m.
        .{
            .name = .@"Op.RenameBranch",
            .effects = &.{ .@"Git.BranchRename", .@"Git.Status" },
            .then = .back,
            .params = t.MaybeBranch,
            .request = t.RenameBranchRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git branch -D (+ optional remote delete).
        .{
            .name = .@"Op.DeleteBranch",
            .effects = &.{ .@"Git.BranchDelete", .@"Git.Status" },
            .then = .back,
            .params = t.MaybeBranch,
            .request = t.DeleteBranchRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Merge / squash-merge / rebase-merge the chosen branch into the current one.
        .{
            .name = .@"Op.Merge",
            .effects = &.{ .@"Git.Merge", .@"Git.Status" },
            .then = .home,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .request = t.MergeRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Rebase the current branch onto the chosen base.
        .{
            .name = .@"Op.Rebase",
            .effects = &.{ .@"Git.Rebase", .@"Git.Status" },
            .then = .home,
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .stay },
                .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
            },
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // Cherry-pick commit(s) onto a branch.
        .{
            .name = .@"Op.CherryPick",
            .effects = &.{ .@"Git.CherryPick", .@"Git.Status" },
            .then = .home,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.CherryPickParams,
            .request = t.CherryPickRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Take ours/theirs for a file, or undo that choice.
        .{
            .name = .@"Op.ResolveConflictedFile",
            .effects = &.{ .@"Git.ResolveFile", .@"Git.Status" },
            .then = .stay,
            .params = t.Path,
            .request = t.ResolveConflictRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Open a conflicted file in an editor/Finder/terminal.
        .{
            .name = .@"Op.OpenConflictExternally",
            .effects = &.{.@"External.Open"},
            .then = .stay,
            .params = t.MaybePath,
            .request = t.OpenRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Commit the merge / continue the rebase, cherry-pick or revert.
        .{
            .name = .@"Op.ContinueOperation",
            .effects = &.{ .@"Git.Continue", .@"Git.Status" },
            .then = .home,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .keeps = Kept,
            .subject = true,
        },
        // Abort the merge/rebase/cherry-pick/revert, or give up the conflicts a command left: the
        // index and the files it changed go back to the last commit.
        .{
            .name = .@"Op.AbortOperation",
            .then = .home,
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.Abort", .@"Git.Status" },
        },
        // Load the diff for the selected file, commit(s) or stash file; expand context.
        .{
            .name = .@"Op.LoadDiff",
            .then = .back,
            .mode = .concurrent,
            .params = t.LoadDiffParams,
            .request = t.DiffRequest,
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.Diff", .@"Git.Status" },
        },
        // Read the status of the repository again, and the diff that is shown.
        .{
            .name = .@"Op.RefreshStatus",
            .then = .stay,
            .mode = .concurrent,
            .request = t.RefreshRequest,
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.Status", .@"Git.Diff" },
        },
        // Compute ahead/behind commit lists against the compare branch.
        .{
            .name = .@"Op.LoadCompare",
            .then = .stay,
            .mode = .concurrent,
            .params = t.MaybeBranch,
            .request = t.MaybeBranch,
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.Compare", .@"Git.Status" },
        },
        // Update which files/hunks/lines are included in the next commit.
        .{ .name = .@"Op.UpdatePartialSelection", .then = .stay, .mode = .concurrent, .params = t.MaybePath },
        // Persist hide-whitespace and unified/split.
        .{
            .name = .@"Op.SaveDiffSettings",
            .effects = &.{ .@"State.ShowDiffs", .@"Git.Status" },
            .then = .stay,
            .params = t.SaveDiffSettingsParams,
            .request = t.DiffSettings,
            .keeps = Kept,
            .subject = true,
        },
        // Toggle a commit option (bypass hooks, signed-off-by, allow empty).
        .{ .name = .@"Op.SetCommitOption", .then = .back, .mode = .concurrent, .params = t.SetCommitOptionParams },
        // Choose the strategy for the compare-view merge button.
        .{ .name = .@"Op.SetMergeStrategy", .then = .back, .mode = .concurrent, .params = t.SetMergeStrategyParams },
        // Discard file/line/hunk changes, or all changes (to Trash).
        .{
            .name = .@"Op.DiscardChanges",
            .effects = &.{ .@"Git.ResetHard", .@"Git.Clean", .@"Git.ResetIndex", .@"Git.RestoreFile", .@"Git.Status" },
            .then = .back,
            .params = t.DiscardParams,
            .request = t.DiscardRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Append a path or extension pattern to .gitignore.
        .{
            .name = .@"Op.IgnorePath",
            .effects = &.{ .@"File.AppendLine", .@"Git.Status" },
            .then = .back,
            .params = t.Path,
            .request = t.IgnoreRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git commit with summary, description, co-author trailers and commit options.
        .{
            .name = .@"Op.Commit",
            .effects = &.{ .@"Git.ResetIndex", .@"Git.Add", .@"Git.Commit", .@"Git.Status" },
            .then = .back,
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .request = t.CommitRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git commit --amend.
        .{
            .name = .@"Op.AmendCommit",
            .effects = &.{ .@"Git.ResetIndex", .@"Git.Add", .@"Git.Commit", .@"Git.Status" },
            .then = .back,
            .request = t.CommitRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Enter amend mode: prefill the message from HEAD.
        .{ .name = .@"Op.BeginAmend", .then = .to(.ChangesView), .mode = .concurrent },
        // Leave amend mode.
        .{ .name = .@"Op.StopAmend", .then = .stay, .mode = .concurrent },
        // Soft-reset HEAD~1, restoring the message into the form.
        .{
            .name = .@"Op.UndoCommit",
            .then = .back,
            .request = t.UndoCommitRequest,
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.ResetSoft", .@"Git.Status" },
        },
        // git stash for the current branch.
        .{
            .name = .@"Op.StashAll",
            .then = .to(.ChangesView),
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.StashPush", .@"Git.Status" },
        },
        // git stash pop.
        .{
            .name = .@"Op.RestoreStash",
            .effects = &.{ .@"Git.StashPop", .@"Git.Status" },
            .then = .to(.ChangesView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .keeps = Kept,
            .subject = true,
        },
        // git stash drop.
        .{
            .name = .@"Op.DiscardStash",
            .then = .to(.ChangesView),
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.StashDrop", .@"Git.Status" },
        },
        // git reset --mixed to an unpushed commit.
        .{
            .name = .@"Op.ResetToCommit",
            .effects = &.{ .@"Git.ResetMixed", .@"Git.Status" },
            .then = .to(.ChangesView),
            .params = t.Commit,
            .request = t.Commit,
            .keeps = Kept,
            .subject = true,
        },
        // Detached checkout of a commit.
        .{
            .name = .@"Op.CheckoutCommit",
            .effects = &.{ .@"Git.CheckoutDetached", .@"Git.Status" },
            .then = .to(.ChangesView),
            .params = t.Commit,
            .request = t.Commit,
            .keeps = Kept,
            .subject = true,
        },
        // git revert.
        .{
            .name = .@"Op.RevertCommit",
            .effects = &.{ .@"Git.Revert", .@"Git.Status" },
            .then = .back,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.Commit,
            .request = t.Commit,
            .keeps = Kept,
            .subject = true,
        },
        // Interactive rebase to move commits.
        .{
            .name = .@"Op.ReorderCommits",
            .effects = &.{ .@"Git.Reorder", .@"Git.Status" },
            .then = .to(.HistoryView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.CommitsOnto,
            .request = t.CommitsOnto,
            .keeps = Kept,
            .subject = true,
        },
        // Interactive rebase to squash commits.
        .{
            .name = .@"Op.SquashCommits",
            .effects = &.{ .@"Git.Squash", .@"Git.Status" },
            .then = .to(.HistoryView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.Shas,
            .request = t.SquashRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git tag.
        .{
            .name = .@"Op.CreateTag",
            .effects = &.{ .@"Git.Tag", .@"Git.Status" },
            .then = .back,
            .params = t.MaybeSha,
            .request = t.TagRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git tag -d.
        .{
            .name = .@"Op.DeleteTag",
            .effects = &.{ .@"Git.TagDelete", .@"Git.Status" },
            .then = .back,
            .params = t.MaybeSha,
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
            .effects = &.{ .@"Git.Log", .@"Git.Status" },
        },
    },
    // The effects: each one git command, one read of several such as the status, or one change of
    // the app's saved state. Those `src/exec/` has no executor of are the shell's.
    .effects = &.{
        // ---- the app's saved state (src/exec/store.zig) ----
        .{ .name = .@"State.Read", .result = t.SavedState },
        .{ .name = .@"State.Welcomed" },
        .{ .name = .@"State.Open", .request = t.Repository },
        .{ .name = .@"State.Forget", .request = t.ForgetRepository },
        .{ .name = .@"State.Rename", .request = t.RepositoryAlias },
        .{ .name = .@"State.ShowDiffs", .request = t.DiffSettings },
        // ---- git's global config ----
        .{ .name = .@"Git.Identity", .result = t.MaybeIdentity },
        .{ .name = .@"Git.SetGlobalConfig", .request = t.ConfigValue },
        // ---- reads; the status names its repository, the others read the subject's ----
        .{ .name = .@"Git.Status", .request = t.Repository, .result = t.Status },
        .{ .name = .@"Git.TopLevel", .request = t.Path, .result = t.Path },
        .{ .name = .@"Git.Diff", .request = t.DiffRequest, .result = t.LoadedDiff },
        .{ .name = .@"Git.Log", .request = t.HistoryPage, .result = t.HistoryResult },
        // ---- changes of the working tree of the subject; `Git.Init` names its folder ----
        .{ .name = .@"Git.Init", .request = t.Path, .result = t.Path },
        .{ .name = .@"File.Write", .request = t.FileText },
        .{ .name = .@"File.AppendLine", .request = t.FileLine },
        .{ .name = .@"Git.ResetIndex", .request = t.MaybePath },
        .{ .name = .@"Git.Add", .request = t.Paths },
        .{ .name = .@"Git.Commit", .request = t.CommitMessage },
        .{ .name = .@"Git.ResetHard" },
        .{ .name = .@"Git.Clean", .request = t.MaybePath },
        .{ .name = .@"Git.RestoreFile", .request = t.Path },
        .{ .name = .@"Git.ResetSoft" },
        // ---- commands that can stop at a conflict, and what follows one ----
        .{ .name = .@"Git.Revert", .request = t.Commit },
        .{ .name = .@"Git.StashPop" },
        .{ .name = .@"Git.ResolveFile", .request = t.ResolveConflictRequest },
        .{ .name = .@"Git.Continue" },
        .{ .name = .@"Git.Abort" },
        // ---- branches, and a commit checked out without one ----
        .{ .name = .@"Git.Branch", .request = t.CreateBranchRequest },
        .{ .name = .@"Git.Switch", .request = t.Branch },
        .{ .name = .@"Git.BranchRename", .request = t.RenameBranchRequest },
        .{ .name = .@"Git.BranchDelete", .request = t.DeleteBranchRequest },
        .{ .name = .@"Git.CheckoutDetached", .request = t.Commit },
        // ---- bringing commits from one place to another, and setting a branch back ----
        .{ .name = .@"Git.Merge", .request = t.MergeRequest },
        .{ .name = .@"Git.Rebase", .request = t.Branch },
        .{ .name = .@"Git.CherryPick", .request = t.CherryPickRequest },
        .{ .name = .@"Git.ResetMixed", .request = t.Commit },
        // ---- the stash, and tags ----
        .{ .name = .@"Git.StashPush" },
        .{ .name = .@"Git.StashDrop" },
        .{ .name = .@"Git.Tag", .request = t.TagRequest },
        .{ .name = .@"Git.TagDelete", .request = t.Tags },
        // ---- the remote ----
        .{ .name = .@"Git.Fetch", .request = t.Branch, .progress = t.Progress },
        .{ .name = .@"Git.Pull", .request = t.Branch, .progress = t.Progress },
        .{ .name = .@"Git.Push", .request = t.PushRequest, .progress = t.Progress },
        // ---- the shell's: the platform ----
        .{ .name = .@"Notifications.RequestPermission" },
        .{ .name = .@"Updates.Check" },
        .{ .name = .@"CLI.Install" },
        .{ .name = .@"External.Open", .request = t.OpenRequest },
        .{ .name = .@"Clipboard.Copy", .request = t.ClipboardText },
        // ---- the shell's: git commands the core has no executor of yet ----
        .{ .name = .@"Git.Clone", .request = t.CloneRequest, .progress = t.Progress },
        .{ .name = .@"Git.SetRemote", .request = t.RemoteSettings },
        .{ .name = .@"Worktree.Open", .request = t.Worktree },
        .{ .name = .@"Git.WorktreeAdd", .request = t.AddWorktreeRequest },
        .{ .name = .@"Git.WorktreeRemove", .request = t.Worktree },
        .{ .name = .@"Git.Compare", .request = t.Branch, .result = t.Compared },
        .{ .name = .@"Git.Reorder", .request = t.CommitsOnto },
        .{ .name = .@"Git.Squash", .request = t.SquashRequest },
    },
    .tasks = &.{
        // Fetch the tracking remote in the background (the host starts it on a timer). Never
        // navigates.
        .{ .name = .AutoFetch, .op = .@"Op.Fetch", .when = .hasRemoteAndRemoteIdle },
    },
};

/// The machine as the runtime, the host and the C ABI run it. A machine with
/// a mistake doesn't compile.
pub const M = uim.Compiled(machine);

pub const View = M.View;
pub const ViewParams = M.ViewParams;
pub const Context = M.Context;
pub const Payload = M.Payload;

/// What a call of an operation with effects keeps between its steps, until it
/// ends: what the app core's `step` found on the way (src/app/steps.zig). It
/// stays in the core. What it points to is allocated with the call's `keep`.
pub const Kept = struct {
    /// How many of its commands ended with a result.
    taken: u32 = 0,
    /// The status that ends the call was read.
    status_read: bool = false,
    /// The error a command failed with: the operation fails with it once the status is read.
    failure: ?M.OpError = null,
    /// The working tree the call found or made: the top of a folder, a new repository.
    top: ?[]const u8 = null,
    /// Op.LoadAppState and Op.RemoveRepository: the repositories that may still open, the first
    /// of them being read.
    candidates: []const []const u8 = &.{},
};

/// The conditions the machine names. Each takes what it reads, in the order
/// state, top view, params, payload, error.
pub const conditions = struct {
    /// Does the top view hold the param `name`?
    fn holds(comptime param: @TypeOf(.name), params: ViewParams) bool {
        const name = @tagName(param);
        switch (params) {
            inline else => |p| {
                if (@TypeOf(p) == void or !@hasField(@TypeOf(p), name)) return false;
                const value = @field(p, name);
                return if (@typeInfo(@TypeOf(value)) == .optional) value != null else true;
            },
        }
    }

    pub fn hasNoRemote(s: *const State) bool {
        return s.repo.remoteStatus == .noRemote;
    }

    pub fn notInChangesView(_: *const State, view: View) bool {
        return view != .ChangesView;
    }

    pub fn notInHistoryView(_: *const State, view: View) bool {
        return view != .HistoryView;
    }

    pub fn hasStashAndNotInStashView(s: *const State, view: View) bool {
        return s.repo.hasStash and view != .StashView;
    }

    pub fn remoteIdle(s: *const State) bool {
        return s.repo.remoteStatus != .busy;
    }

    pub fn canFetch(s: *const State) bool {
        return !(s.repo.remoteStatus == .noRemote or s.repo.remoteStatus == .busy);
    }

    pub fn canPull(s: *const State) bool {
        return s.repo.remoteStatus == .behind or s.repo.remoteStatus == .diverged;
    }

    pub fn canPush(s: *const State) bool {
        return switch (s.repo.remoteStatus) {
            .ahead, .unpublishedBranch, .noRemote => true,
            else => false,
        };
    }

    pub fn remoteDiverged(s: *const State) bool {
        return s.repo.remoteStatus == .diverged;
    }

    pub fn branchUnpublished(s: *const State) bool {
        return s.repo.remoteStatus == .unpublishedBranch;
    }

    pub fn actsOnNonDefaultBranch(s: *const State) bool {
        return !s.repo.actsOnDefaultBranch;
    }

    pub fn branchIsNotDefault(s: *const State) bool {
        return !s.repo.branchIsDefault;
    }

    pub fn hasChanges(s: *const State) bool {
        return s.repo.hasChanges;
    }

    pub fn operationInProgress(s: *const State) bool {
        return s.repo.operation != null;
    }

    pub fn hasPath(_: *const State, _: View, params: ViewParams) bool {
        return holds(.path, params);
    }

    /// The file of the menu of a changed file has an extension to ignore.
    pub fn pathHasExtension(_: *const State, _: View, file: t.Path) bool {
        return file.extension() != null;
    }

    pub fn branchPublished(s: *const State) bool {
        return s.repo.branchPublished;
    }

    pub fn commitPushed(s: *const State) bool {
        return s.selection.commitPushed;
    }

    pub fn hasSha(_: *const State, _: View, params: ViewParams) bool {
        return holds(.sha, params);
    }

    pub fn commitHasTag(s: *const State) bool {
        return s.selection.commitHasTag;
    }

    pub fn diffCanExpand(s: *const State) bool {
        return s.selection.diffCanExpand;
    }

    pub fn diffShown(s: *const State) bool {
        return s.selection.diffShown;
    }

    pub fn canCommit(s: *const State) bool {
        return s.repo.amending or s.repo.hasIncludedChanges or s.repo.allowEmptyCommit;
    }

    pub fn canUndoCommit(s: *const State) bool {
        return s.repo.canUndoCommit;
    }

    pub fn amending(s: *const State) bool {
        return s.repo.amending;
    }

    pub fn comparing(s: *const State) bool {
        return s.history.comparing;
    }

    pub fn historyHasMore(s: *const State) bool {
        return s.history.hasMore;
    }

    pub fn hasStash(s: *const State) bool {
        return s.repo.hasStash;
    }

    pub fn commitIsHead(s: *const State) bool {
        return s.selection.commitIsHead;
    }

    pub fn commitNotPushed(s: *const State) bool {
        return !s.selection.commitPushed;
    }

    pub fn commitIsNotHead(s: *const State) bool {
        return !s.selection.commitIsHead;
    }

    /// A merge, rebase, cherry-pick or revert waits, and no file is conflicted.
    pub fn canContinue(s: *const State) bool {
        const operation = s.repo.operation orelse return false;
        return operation != .conflictsLeft and s.repo.conflictedFiles == 0;
    }

    pub fn welcomePending(s: *const State) bool {
        return !s.app.welcomeCompleted;
    }

    pub fn noRepositories(s: *const State) bool {
        return !s.app.hasRepositories;
    }

    pub fn commitHidesChangesAndPromptIsOn(s: *const State, _: ?View, _: Context, payload: Payload) bool {
        return (switch (payload) {
            .CommitSubmit => |p| p.hasChangesHiddenByFilter == true,
            else => false,
        }) and s.settings.prompts.committingHiddenChanges;
    }

    pub fn droppedOnCommitList(_: *const State, _: ?View, _: Context, payload: Payload) bool {
        return (switch (payload) {
            .CommitDrag => |p| p.dropTarget == .commitList,
            else => false,
        });
    }

    pub fn droppedOnCommit(_: *const State, _: ?View, _: Context, payload: Payload) bool {
        return (switch (payload) {
            .CommitDrag => |p| p.dropTarget == .commit,
            else => false,
        });
    }

    pub fn remoteAhead(s: *const State) bool {
        return s.repo.remoteStatus == .ahead;
    }

    pub fn noChanges(s: *const State) bool {
        return !s.repo.hasChanges;
    }

    pub fn asksOnBranchSwitch(s: *const State) bool {
        return s.settings.branchSwitchBehavior == .ask;
    }

    pub fn bringsChangesOnBranchSwitch(s: *const State) bool {
        return s.settings.branchSwitchBehavior == .bring;
    }

    pub fn choseToLeaveChanges(_: *const State, _: ?View, _: Context, payload: Payload) bool {
        return (switch (payload) {
            .SwitchBranchChoice => |p| p.changes == .leave,
            else => false,
        });
    }

    pub fn promptsDiscardingChanges(s: *const State) bool {
        return s.settings.prompts.discardingChanges;
    }

    pub fn promptsDiscardingStash(s: *const State) bool {
        return s.settings.prompts.discardingStash;
    }

    pub fn promptsCheckingOutCommit(s: *const State) bool {
        return s.settings.prompts.checkingOutCommit;
    }

    pub fn promptsForcePushing(s: *const State) bool {
        return s.settings.prompts.forcePushing;
    }

    pub fn promptsUndoCommit(s: *const State) bool {
        return s.settings.prompts.undoCommit;
    }

    pub fn promptsRemovingWorktrees(s: *const State) bool {
        return s.settings.prompts.removingWorktrees;
    }

    pub fn promptsRemovingRepositories(s: *const State) bool {
        return s.settings.prompts.removingRepositories;
    }

    pub fn hasRemoteAndRemoteIdle(s: *const State) bool {
        return s.repo.hasRemote and s.repo.remoteStatus != .busy;
    }
};

// Every field of a dialog's form has a label among the texts, `<Form>_<field>`: a machine whose
// dialog has a field without one doesn't compile.
comptime {
    for (machine.views) |view| {
        const form = if (view.kind == .dialog) view.form orelse continue else continue;
        for (@typeInfo(M.FieldsOf(@field(M.Form, @tagName(form)))).@"struct".field_names) |field| {
            const label = @tagName(form) ++ "_" ++ field;
            if (!@hasDecl(texts, label)) @compileError("no text " ++ label ++ " labels a field of a dialog");
        }
    }
}
