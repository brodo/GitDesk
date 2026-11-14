//! GitDesk's UI machine: its views, the actions each accepts, and the routes
//! and operations between them (uim/docs/ui-machine-format.md). The names
//! are those of docs/ux/ui-catalog.md, and the types of the values are in
//! types.zig. `M` is the machine as the core runs it.

const std = @import("std");
const uim = @import("uim");
pub const types = @import("types.zig");
const t = types;
const State = t.State;

pub const machine: uim.Machine = .{
    .start = .to(.@"Op.LoadAppState"),
    .state = t.State,
    // `Input.Invalid`: the app core refuses a payload that holds what its type can't rule out.
    .other_errors = &.{ .@"Git.Failed", .@"Input.Invalid" },
    .conditions = conditions,
    .errors = &.{ .{ .name = .Cancelled, .do = .stay }, .{ .name = .any, .do = .to(.ErrorDialog) } },
    .error_data = &.{
        .{ .name = .@"Git.MergeConflict", .type = t.StatusResult },
        .{ .name = .@"Git.PushRejected", .type = t.StatusResult },
    },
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
        .{ .name = .PublishRepositoryDialog, .type = t.PublishRepositoryFields },
        .{ .name = .RepositorySettingsDialog, .type = t.RemoteFields },
        .{ .name = .CreateAliasDialog, .type = t.AliasFields },
        .{ .name = .AddWorktreeDialog, .type = t.WorktreeFields },
        .{ .name = .CreateBranchDialog, .type = t.NameFields },
        .{ .name = .RenameBranchDialog, .type = t.NameFields },
        .{ .name = .CreateTagDialog, .type = t.NameFields },
        .{ .name = .MergeDialog, .type = t.MergeFields },
        .{ .name = .RebaseDialog, .type = t.BranchPickFields },
        .{ .name = .CherryPickDialog, .type = t.BranchPickFields },
        .{ .name = .SignInDialog, .type = t.SignInFields },
        .{ .name = .CommitMessageForm, .type = t.CommitMessageFields },
    },
    .global = &.{
        .{ .name = .@"app.settings.open", .do = .to(.AppSettingsDialog) },
        .{ .name = .@"app.about.open", .do = .to(.AboutDialog) },
        .{ .name = .@"app.cli.install", .do = .to(.@"Op.InstallCLI") },
        .{ .name = .@"app.quit", .do = .quit },
        .{ .name = .@"repository.create.open", .do = .to(.CreateRepositoryDialog) },
        .{ .name = .@"repository.addLocal.open", .do = .to(.AddLocalRepositoryDialog) },
        .{ .name = .@"repository.clone.open", .do = .to(.CloneRepositoryDialog) },
        .{
            .name = .@"repository.publish.open",
            .do = .to(.PublishRepositoryDialog),
            .when = .repositoryUnpublished,
        },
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
        .{ .name = .@"branch.merge.open", .do = .to(.MergeDialog), .params = .of(.{ .strategy = .merge }) },
        .{ .name = .@"branch.squashMerge.open", .do = .to(.MergeDialog), .params = .of(.{ .strategy = .squash }) },
        .{ .name = .@"branch.rebase.open", .do = .to(.RebaseDialog) },
        .{
            .name = .@"branch.updateFromDefault",
            .do = .to(.@"Op.Merge"),
            .when = .branchIsNotDefault,
            .params = .of(.{ .mergeFrom = .default }),
        },
        .{ .name = .@"changes.discardAll", .do = .to(.ConfirmDiscardAllChangesDialog), .when = .hasChanges },
        .{ .name = .@"changes.stashAll", .do = .to(.@"Op.StashAll"), .when = .hasChanges },
        .{
            .name = .@"pullRequest.preview",
            .do = .to(.PreviewPullRequestDialog),
            .when = .branchPublishedAndNotDefault,
        },
        .{ .name = .@"worktree.new.open", .do = .to(.AddWorktreeDialog) },
        .{ .name = .@"conflicts.view", .do = .to(.ConflictsDialog), .when = .operationInProgress },
        .{ .name = .@"repository.openInEditor", .do = .to(.@"Op.OpenExternal") },
        .{ .name = .@"repository.showInFinder", .do = .to(.@"Op.OpenExternal") },
        .{ .name = .@"repository.openInTerminal", .do = .to(.@"Op.OpenExternal") },
        .{ .name = .@"repository.openWith", .do = .to(.@"Op.OpenExternal") },
        .{ .name = .@"file.reveal", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"file.openInEditor", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"file.openDefault", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"repository.viewOnGitHub", .do = .to(.@"Op.OpenExternal"), .when = .hasGitHubRemote },
        .{ .name = .@"issue.create", .do = .to(.@"Op.OpenExternal"), .when = .hasGitHubRemote },
        .{ .name = .@"branch.compareOnGitHub", .do = .to(.@"Op.OpenExternal"), .when = .branchPublished },
        .{ .name = .@"branch.viewOnGitHub", .do = .to(.@"Op.OpenExternal"), .when = .branchPublished },
        .{
            .name = .@"pullRequest.create",
            .do = .to(.@"Op.OpenExternal"),
            .when = .branchPublishedAndNotDefault,
        },
        .{ .name = .@"commit.viewOnGitHub", .do = .to(.@"Op.OpenExternal"), .when = .commitPushed },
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
        // † Onboarding: sign in to GitHub.com / Enterprise or skip.
        .{
            .name = .WelcomeFlow,
            .kind = .main,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"welcome.signIn", .do = .to(.@"Op.SignIn") },
                .{ .name = .@"welcome.signInEnterprise", .do = .to(.SignInDialog) },
                .{ .name = .@"welcome.skip", .do = .to(.WelcomeConfigureGit) },
            },
        },
        // † Onboarding step 2: Git author name and email.
        .{
            .name = .WelcomeConfigureGit,
            .kind = .main,
            .form = .WelcomeConfigureGit,
            .view_model = t.IdentityModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CompleteWelcome"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .to(.WelcomeFlow) },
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
                    .name = .@"commit.message.generate",
                    .do = .to(.@"Prompt.OverrideCommitMessage"),
                    .when = .hasIncludedChanges,
                },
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
                .{ .name = .@"commit.drag", .do = .to(.@"Op.ReorderCommits"), .payload = t.ReorderDrag },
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
        // Branches / Pull Requests picker under BranchButton.
        .{
            .name = .BranchListFoldout,
            .kind = .foldout,
            .global = true,
            .view_model = t.BranchListModel,
            .actions = &.{
                .{ .name = .@"branch.checkout", .do = .to(.@"Checkout.Route"), .payload = t.Branch },
                .{ .name = .@"pullRequest.checkout", .do = .to(.@"Op.CheckoutPullRequest"), .payload = t.PullRequest },
                .{ .name = .@"pullRequestList.refresh", .do = .to(.@"Op.RefreshPullRequests") },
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
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"changes.file.discard", .do = .to(.@"Prompt.DiscardChanges") },
                .{ .name = .@"changes.file.ignore", .do = .to(.@"Op.IgnorePath") },
                .{ .name = .@"changes.file.ignoreExtension", .do = .to(.@"Op.IgnorePath") },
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
                .{ .name = .@"diff.hunk.discard", .do = .to(.@"Prompt.DiscardChanges") },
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
                .{ .name = .@"commit.createBranch", .do = .to(.CreateBranchDialog) },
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
            .view_model = t.ViewModel,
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
                .{ .name = .@"commitOptions.toggle", .do = .to(.@"Op.SetCommitOption"), .payload = t.CommitOptionToggle },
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
            .view_model = t.CreateRepositoryModel,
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
            .view_model = t.PathModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.AddLocalRepository"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
                .{ .name = .@"repository.create.open", .do = .to(.CreateRepositoryDialog) },
            },
        },
        // File › Clone Repository…: GitHub.com / Enterprise / URL tabs and local path.
        .{
            .name = .CloneRepositoryDialog,
            .kind = .dialog,
            .form = .CloneRepositoryDialog,
            .view_model = t.CloneModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CloneRepository"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
                .{ .name = .@"clone.list.refresh", .do = .to(.@"Op.RefreshRemoteRepositories") },
                .{ .name = .@"signIn.enterprise", .do = .to(.SignInDialog) },
            },
        },
        // Publish a local-only repository: name, description, private, organization.
        .{
            .name = .PublishRepositoryDialog,
            .kind = .dialog,
            .form = .PublishRepositoryDialog,
            .view_model = t.PublishRepositoryModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.PublishRepository"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
                .{ .name = .@"signIn.enterprise", .do = .to(.SignInDialog) },
            },
        },
        // Remote URL, .gitignore editor, local/global git config.
        .{
            .name = .RepositorySettingsDialog,
            .kind = .dialog,
            .form = .RepositorySettingsDialog,
            .view_model = t.RemoteModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.SaveRepositorySettings"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Remove from GitDesk, optionally move the folder to Trash.
        .{
            .name = .RemoveRepositoryDialog,
            .kind = .dialog,
            .params = t.Subject,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.RemoveRepository"), .payload = t.RemoveRepositoryChoice },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Give a repository a display alias in the list.
        .{
            .name = .CreateAliasDialog,
            .kind = .dialog,
            .form = .CreateAliasDialog,
            .params = t.Repository,
            .view_model = t.AliasModel,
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
            .view_model = t.WorktreeModel,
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
            .params = t.MaybeSha,
            .view_model = t.NameModel,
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
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"SwitchBranch.Route"), .payload = t.SwitchBranchChoice },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Rename the branch (warns that the remote branch is not renamed).
        .{
            .name = .RenameBranchDialog,
            .kind = .dialog,
            .form = .RenameBranchDialog,
            .params = t.MaybeBranch,
            .view_model = t.NameModel,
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
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.DeleteBranch"), .payload = t.DeleteBranchChoice },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Pick a branch to merge into the current branch; split button picks the strategy (params:
        // strategy).
        .{
            .name = .MergeDialog,
            .kind = .dialog,
            .form = .MergeDialog,
            .params = t.MergeParams,
            .view_model = t.MergeModel,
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
            .view_model = t.ViewModel,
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
            .view_model = t.NameModel,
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
                .{ .name = .@"branch.new.open", .do = .to(.CreateBranchDialog), .params = .of(.{ .sha = null }) },
            },
        },
        // Amending a pushed commit will require force push.
        .{
            .name = .AmendRequiresForcePushDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.BeginAmend") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Open a Pull Request: base branch picker, file list and diff, mergeability.
        .{
            .name = .PreviewPullRequestDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.OpenExternal") },
                .{ .name = .@"dialog.cancel", .do = .back },
                .{ .name = .@"pullRequest.base.select", .do = .to(.@"Op.LoadPullRequestPreview"), .payload = t.Branch },
                .{ .name = .@"commitFile.select", .do = .to(.@"Op.LoadPullRequestPreview"), .payload = t.Path },
            },
        },
        // † Remote has newer commits; offer to fetch.
        .{
            .name = .PushRejectedDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.Fetch") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Resolve conflicts before Merge/Rebase/Cherry-pick. Closing leaves the operation in
        // progress (banner).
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
                .{ .name = .@"conflict.resolveWithCopilot", .do = .to(.@"Op.ResolveConflictsWithCopilot") },
                .{ .name = .@"operation.abort", .do = .to(.ConfirmAbortOperationDialog) },
                .{
                    .name = .@"operation.continue",
                    .do = .to(.@"Op.ContinueOperation"),
                    .when = .noConflictedFiles,
                },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Confirm aborting the merge/rebase/cherry-pick.
        .{
            .name = .ConfirmAbortOperationDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.AbortOperation") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Settings: Accounts, Integrations, Copilot, Git, Appearance, Notifications, Prompts,
        // Advanced, Accessibility.
        .{
            .name = .AppSettingsDialog,
            .kind = .dialog,
            .form = .AppSettingsDialog,
            .view_model = t.IdentityModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.SaveAppSettings"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
                .{ .name = .@"account.signOut", .do = .to(.@"Op.SignOut") },
                .{ .name = .@"account.signIn", .do = .to(.SignInDialog) },
                .{ .name = .@"signIn.enterprise", .do = .to(.SignInDialog) },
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
        // † Sign in to GitHub.com (browser OAuth) or a GitHub Enterprise host.
        .{
            .name = .SignInDialog,
            .kind = .dialog,
            .form = .SignInDialog,
            .view_model = t.SignInModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.SignIn"), .valid_form = true },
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
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.DiscardChanges") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Branch › Discard All Changes…
        .{
            .name = .ConfirmDiscardAllChangesDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.DiscardChanges") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Confirm dropping the stash.
        .{
            .name = .ConfirmDiscardStashDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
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
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CheckoutCommit") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Are you sure you want to force push?
        .{
            .name = .ConfirmForcePushDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.ForcePush") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Confirm undoing the last commit.
        .{
            .name = .ConfirmUndoCommitDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.UndoCommit") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Copilot message would replace the typed message.
        .{
            .name = .ConfirmOverrideCommitMessageDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.GenerateCommitMessage") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Confirm removing a linked worktree.
        .{
            .name = .ConfirmRemoveWorktreeDialog,
            .kind = .dialog,
            .params = t.Worktree,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.RemoveWorktree") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // † Some included changes are hidden by the filter.
        .{
            .name = .ConfirmCommitFilteredChangesDialog,
            .kind = .dialog,
            .view_model = t.ViewModel,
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
            .view_model = t.ViewModel,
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
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.DeleteTag") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
    },
    .routes = &.{
        // First run shows onboarding, then the blank slate until a repository exists.
        .{ .name = .@"App.Route", .cases = &.{
            .{ .when = .welcomePending, .do = .to(.WelcomeFlow) },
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
            .{ .when = .repositoryUnpublished, .do = .to(.PublishRepositoryDialog) },
            .{ .when = .branchUnpublished, .do = .to(.@"Op.PublishBranch") },
            .{ .when = .remoteAhead, .do = .to(.@"Op.Push") },
            .{ .when = .canPull, .do = .to(.@"Op.Pull") },
        }, .otherwise = .to(.@"Op.Fetch") },
        // Repository › Push (⌘P): publishes what is unpublished, otherwise pushes.
        .{ .name = .@"Push.Route", .cases = &.{
            .{ .when = .repositoryUnpublished, .do = .to(.PublishRepositoryDialog) },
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
        // After sign-in: continue onboarding, or close the sign-in dialog.
        .{ .name = .@"SignIn.Done", .cases = &.{
            .{ .when = .welcomePending, .do = .to(.WelcomeConfigureGit) },
        }, .otherwise = .back },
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
        // Settings › Prompts › overridingCommitMessage: confirm first, or run straight away.
        .{ .name = .@"Prompt.OverrideCommitMessage", .cases = &.{
            .{ .when = .promptsOverridingCommitMessage, .do = .to(.ConfirmOverrideCommitMessageDialog) },
        }, .otherwise = .to(.@"Op.GenerateCommitMessage") },
        // Settings › Prompts › removingWorktrees: confirm first, or run straight away.
        .{ .name = .@"Prompt.RemoveWorktree", .cases = &.{
            .{ .when = .promptsRemovingWorktrees, .do = .to(.ConfirmRemoveWorktreeDialog) },
        }, .otherwise = .to(.@"Op.RemoveWorktree") },
        // Settings › Prompts › removingRepositories: confirm first, or run straight away.
        .{ .name = .@"Prompt.RemoveRepository", .cases = &.{
            .{ .when = .promptsRemovingRepositories, .do = .to(.RemoveRepositoryDialog) },
        }, .otherwise = .to(.@"Op.RemoveRepository") },
    },
    .operations = &.{
        // Load accounts, repositories, settings and the last selected repository.
        .{
            .name = .@"Op.LoadAppState",
            .then = .to(.@"App.Route"),
            .errors = &.{.{ .name = .any, .do = .to(.StartErrorView) }},
            .result = t.AppState,
            .subject = t.Subject,
        },
        // Write git user.name/user.email and mark onboarding complete.
        .{
            .name = .@"Op.CompleteWelcome",
            .then = .to(.@"App.Route"),
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .subject = t.Subject,
        },
        // Authenticate (OAuth in browser or Enterprise host).
        .{
            .name = .@"Op.SignIn",
            .then = .to(.@"SignIn.Done"),
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .subject = t.Subject,
        },
        // Remove the account token.
        .{ .name = .@"Op.SignOut", .then = .stay, .subject = t.Subject },
        // Persist application settings and global git config.
        .{
            .name = .@"Op.SaveAppSettings",
            .then = .back,
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .subject = t.Subject,
        },
        // Ask the OS for notification permission.
        .{ .name = .@"Op.RequestNotificationPermission", .then = .stay, .subject = t.Subject },
        // Check for a newer app version.
        .{ .name = .@"Op.CheckForUpdates", .then = .stay, .subject = t.Subject },
        // Install the command-line helper.
        .{ .name = .@"Op.InstallCLI", .then = .back, .subject = t.Subject },
        // Open in editor/terminal/Finder/browser/default program (target from params).
        .{ .name = .@"Op.OpenExternal", .then = .back, .params = t.OpenExternalParams, .subject = t.Subject },
        // Copy a name, path, SHA, tag or diff text (what from params).
        .{
            .name = .@"Op.CopyToClipboard",
            .then = .back,
            .params = t.CopyParams,
            .request = t.ClipboardText,
            .subject = t.Subject,
        },
        // git init + optional README/.gitignore/LICENSE + initial commit.
        .{
            .name = .@"Op.CreateRepository",
            .then = .to(.ChangesView),
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .result = t.RepositoryResult,
            .subject = t.Subject,
        },
        // Register an existing working tree.
        .{
            .name = .@"Op.AddLocalRepository",
            .then = .to(.ChangesView),
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .result = t.RepositoryResult,
            .subject = t.Subject,
        },
        // git clone with progress.
        .{
            .name = .@"Op.CloneRepository",
            .then = .to(.ChangesView),
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .stay },
                .{ .name = .@"Auth.Required", .do = .to(.SignInDialog) },
            },
            .cancellable = true,
            .result = t.RepositoryResult,
            .subject = t.Subject,
            .progress = t.Progress,
        },
        // Reload the account's repository list.
        .{
            .name = .@"Op.RefreshRemoteRepositories",
            .then = .stay,
            .errors = &.{.{ .name = .@"Auth.Required", .do = .to(.SignInDialog) }},
            .subject = t.Subject,
        },
        // Create the GitHub repository, add origin, push.
        .{
            .name = .@"Op.PublishRepository",
            .then = .back,
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .stay },
                .{ .name = .@"Auth.Required", .do = .to(.SignInDialog) },
            },
            .cancellable = true,
            .result = t.StatusResult,
            .subject = t.Subject,
            .progress = t.Progress,
        },
        // Write remote URL, .gitignore, local git config.
        .{
            .name = .@"Op.SaveRepositorySettings",
            .then = .back,
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Forget the repository (optionally trash the folder).
        .{ .name = .@"Op.RemoveRepository", .then = .to(.@"App.Route"), .params = t.Subject, .subject = t.Subject },
        // Store a display alias.
        .{
            .name = .@"Op.SetRepositoryAlias",
            .then = .back,
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .params = t.Repository,
            .request = t.RepositoryAlias,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Select another repository.
        .{
            .name = .@"Op.SwitchRepository",
            .then = .to(.ChangesView),
            .params = t.Repository,
            .result = t.RepositoryResult,
            .subject = t.Subject,
        },
        // Select another worktree of the repository.
        .{
            .name = .@"Op.SwitchWorktree",
            .then = .to(.ChangesView),
            .params = t.Worktree,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git worktree add.
        .{
            .name = .@"Op.AddWorktree",
            .then = .back,
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git worktree remove.
        .{
            .name = .@"Op.RemoveWorktree",
            .then = .back,
            .params = t.Worktree,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git fetch the tracking remote.
        .{
            .name = .@"Op.Fetch",
            .then = .back,
            .errors = &.{.{ .name = .@"Auth.Required", .do = .to(.SignInDialog) }},
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .result = t.StatusResult,
            .subject = t.Subject,
            .progress = t.Progress,
        },
        // git pull (merge or rebase per config).
        .{
            .name = .@"Op.Pull",
            .then = .back,
            .errors = &.{
                .{ .name = .@"Git.MergeConflict", .do = .to(.ConflictsDialog) },
                .{ .name = .@"Auth.Required", .do = .to(.SignInDialog) },
            },
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .result = t.StatusResult,
            .subject = t.Subject,
            .progress = t.Progress,
        },
        // git push (commits and tags).
        .{
            .name = .@"Op.Push",
            .then = .back,
            .errors = &.{
                .{ .name = .@"Git.PushRejected", .do = .to(.PushRejectedDialog) },
                .{ .name = .@"Auth.Required", .do = .to(.SignInDialog) },
            },
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .result = t.StatusResult,
            .subject = t.Subject,
            .progress = t.Progress,
        },
        // git push --force-with-lease.
        .{
            .name = .@"Op.ForcePush",
            .then = .back,
            .errors = &.{.{ .name = .@"Auth.Required", .do = .to(.SignInDialog) }},
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .result = t.StatusResult,
            .subject = t.Subject,
            .progress = t.Progress,
        },
        // git push -u for a new branch.
        .{
            .name = .@"Op.PublishBranch",
            .then = .back,
            .errors = &.{.{ .name = .@"Auth.Required", .do = .to(.SignInDialog) }},
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .result = t.StatusResult,
            .subject = t.Subject,
            .progress = t.Progress,
        },
        // git branch <name> [<commit>]; then check it out.
        .{
            .name = .@"Op.CreateBranch",
            .then = .replace(.@"Checkout.Route"),
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .params = t.MaybeSha,
            .request = t.CreateBranchRequest,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git switch, carrying uncommitted changes.
        .{
            .name = .@"Op.CheckoutBranch",
            .then = .back,
            .params = t.MaybeBranch,
            .request = t.CheckoutRequest,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Stash changes on the current branch, then switch.
        .{
            .name = .@"Op.StashAndCheckout",
            .then = .back,
            .params = t.MaybeBranch,
            .request = t.CheckoutRequest,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Fetch and check out a pull request's head branch.
        .{
            .name = .@"Op.CheckoutPullRequest",
            .then = .back,
            .errors = &.{.{ .name = .@"Auth.Required", .do = .to(.SignInDialog) }},
            .params = t.PullRequestNumber,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Reload open pull requests.
        .{
            .name = .@"Op.RefreshPullRequests",
            .then = .stay,
            .errors = &.{.{ .name = .@"Auth.Required", .do = .to(.SignInDialog) }},
            .subject = t.Subject,
        },
        // git branch -m.
        .{
            .name = .@"Op.RenameBranch",
            .then = .back,
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .params = t.MaybeBranch,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git branch -D (+ optional remote delete).
        .{
            .name = .@"Op.DeleteBranch",
            .then = .back,
            .errors = &.{.{ .name = .@"Auth.Required", .do = .to(.SignInDialog) }},
            .params = t.MaybeBranch,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Merge / squash-merge / rebase-merge the chosen branch into the current one.
        .{
            .name = .@"Op.Merge",
            .then = .home,
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .stay },
                .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
            },
            .params = t.MergeFrom,
            .request = t.MergeRequest,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Rebase the current branch onto the chosen base.
        .{
            .name = .@"Op.Rebase",
            .then = .home,
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .stay },
                .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
            },
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Cherry-pick commit(s) onto a branch.
        .{
            .name = .@"Op.CherryPick",
            .then = .home,
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .stay },
                .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
            },
            .params = t.CherryPickParams,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Take ours/theirs for a file, or undo that choice.
        .{
            .name = .@"Op.ResolveConflictedFile",
            .then = .stay,
            .params = t.Path,
            .request = t.ResolveConflictRequest,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Open a conflicted file in an editor/Finder/terminal.
        .{ .name = .@"Op.OpenConflictExternally", .then = .stay, .params = t.MaybePath, .subject = t.Subject },
        // Ask Copilot to resolve the conflicts.
        .{
            .name = .@"Op.ResolveConflictsWithCopilot",
            .then = .stay,
            .errors = &.{.{ .name = .@"Auth.Required", .do = .to(.SignInDialog) }},
            .subject = t.Subject,
        },
        // Commit the merge / continue the rebase or cherry-pick.
        .{
            .name = .@"Op.ContinueOperation",
            .then = .home,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Abort the merge/rebase/cherry-pick.
        .{ .name = .@"Op.AbortOperation", .then = .home, .result = t.StatusResult, .subject = t.Subject },
        // Load the diff for the selected file, commit(s) or stash file; expand context.
        .{
            .name = .@"Op.LoadDiff",
            .then = .back,
            .mode = .concurrent,
            .params = t.LoadDiffParams,
            .request = t.DiffRequest,
            .result = t.DiffResult,
            .subject = t.Subject,
        },
        // Compute ahead/behind commit lists against the compare branch.
        .{
            .name = .@"Op.LoadCompare",
            .then = .stay,
            .mode = .concurrent,
            .params = t.MaybeBranch,
            .result = t.CompareResult,
            .subject = t.Subject,
        },
        // Compute the PR diff against the chosen base.
        .{
            .name = .@"Op.LoadPullRequestPreview",
            .then = .stay,
            .mode = .concurrent,
            .params = t.MaybeBranch,
            .subject = t.Subject,
        },
        // Update which files/hunks/lines are included in the next commit.
        .{ .name = .@"Op.UpdatePartialSelection", .then = .stay, .mode = .concurrent, .params = t.MaybePath },
        // Persist hide-whitespace and unified/split.
        .{
            .name = .@"Op.SaveDiffSettings",
            .then = .stay,
            .params = t.SaveDiffSettingsParams,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Toggle a commit option (bypass hooks, signed-off-by, allow empty).
        .{ .name = .@"Op.SetCommitOption", .then = .back, .mode = .concurrent, .params = t.SetCommitOptionParams },
        // Choose the strategy for the compare-view merge button.
        .{ .name = .@"Op.SetMergeStrategy", .then = .back, .mode = .concurrent, .params = t.SetMergeStrategyParams },
        // Discard file/line/hunk changes, or all changes (to Trash).
        .{
            .name = .@"Op.DiscardChanges",
            .then = .back,
            .params = t.DiscardParams,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Append a path or extension pattern to .gitignore.
        .{ .name = .@"Op.IgnorePath", .then = .back, .params = t.Path, .result = t.StatusResult, .subject = t.Subject },
        // Copilot: draft summary/description from the included diff.
        .{
            .name = .@"Op.GenerateCommitMessage",
            .then = .back,
            .errors = &.{.{ .name = .@"Auth.Required", .do = .to(.SignInDialog) }},
            .subject = t.Subject,
        },
        // git commit with summary, description, co-author trailers and commit options.
        .{
            .name = .@"Op.Commit",
            .then = .back,
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .request = t.CommitRequest,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git commit --amend.
        .{
            .name = .@"Op.AmendCommit",
            .then = .back,
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Enter amend mode: prefill the message from HEAD.
        .{ .name = .@"Op.BeginAmend", .then = .to(.ChangesView), .mode = .concurrent },
        // Leave amend mode.
        .{ .name = .@"Op.StopAmend", .then = .stay, .mode = .concurrent },
        // Soft-reset HEAD~1, restoring the message into the form.
        .{ .name = .@"Op.UndoCommit", .then = .back, .result = t.UndoCommitResult, .subject = t.Subject },
        // git stash for the current branch.
        .{ .name = .@"Op.StashAll", .then = .to(.ChangesView), .result = t.StatusResult, .subject = t.Subject },
        // git stash pop.
        .{
            .name = .@"Op.RestoreStash",
            .then = .to(.ChangesView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git stash drop.
        .{ .name = .@"Op.DiscardStash", .then = .to(.ChangesView), .result = t.StatusResult, .subject = t.Subject },
        // git reset --mixed to an unpushed commit.
        .{
            .name = .@"Op.ResetToCommit",
            .then = .to(.ChangesView),
            .params = t.Commit,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Detached checkout of a commit.
        .{
            .name = .@"Op.CheckoutCommit",
            .then = .to(.ChangesView),
            .params = t.Commit,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git revert.
        .{
            .name = .@"Op.RevertCommit",
            .then = .back,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.Commit,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Interactive rebase to move commits.
        .{
            .name = .@"Op.ReorderCommits",
            .then = .to(.HistoryView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.CommitsOnto,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Interactive rebase to squash commits.
        .{
            .name = .@"Op.SquashCommits",
            .then = .to(.HistoryView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .params = t.CommitsOnto,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git tag.
        .{
            .name = .@"Op.CreateTag",
            .then = .back,
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .stay }},
            .params = t.MaybeSha,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // git tag -d.
        .{
            .name = .@"Op.DeleteTag",
            .then = .back,
            .params = t.MaybeSha,
            .result = t.StatusResult,
            .subject = t.Subject,
        },
        // Load another page of commits for the history list.
        .{
            .name = .@"Op.LoadHistory",
            .then = .stay,
            .mode = .concurrent,
            .request = t.HistoryPage,
            .result = t.HistoryResult,
            .subject = t.Subject,
        },
    },
    .tasks = &.{
        // Fetch the tracking remote in the background (the host starts it on a timer). Never
        // navigates.
        .{ .name = .AutoFetch, .op = .@"Op.Fetch", .when = .hasGitHubRemoteAndRemoteIdle },
    },
};

/// The machine as the runtime, the host and the C ABI run it. A machine with
/// a mistake doesn't compile.
pub const M = uim.Compiled(machine);
const View = M.View;
const ViewParams = M.ViewParams;
const Context = M.Context;
const Payload = M.Payload;

/// The conditions the machine names. Each takes what it reads, in the order
/// state, top view, params, payload, error.
pub const conditions = struct {
    /// Does the top view hold the param `name`?
    fn holds(params: ViewParams, comptime param: @TypeOf(.name)) bool {
        const name = @tagName(param);
        switch (params) {
            inline else => |p| {
                if (@TypeOf(p) == void or !@hasField(@TypeOf(p), name)) return false;
                const value = @field(p, name);
                return if (@typeInfo(@TypeOf(value)) == .optional) value != null else true;
            },
        }
    }

    pub fn repositoryUnpublished(s: *const State) bool {
        return s.repo.remoteStatus == .unpublishedRepository;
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
        return !(s.repo.remoteStatus == .unpublishedRepository or s.repo.remoteStatus == .busy);
    }

    pub fn canPull(s: *const State) bool {
        return s.repo.remoteStatus == .behind or s.repo.remoteStatus == .diverged;
    }

    pub fn canPush(s: *const State) bool {
        return switch (s.repo.remoteStatus) {
            .ahead, .unpublishedBranch, .unpublishedRepository => true,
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

    pub fn branchPublishedAndNotDefault(s: *const State) bool {
        return s.repo.branchPublished and !s.repo.branchIsDefault;
    }

    pub fn operationInProgress(s: *const State) bool {
        return s.repo.operation != null;
    }

    pub fn hasPath(_: *const State, _: View, params: ViewParams) bool {
        return holds(params, .path);
    }

    pub fn hasGitHubRemote(s: *const State) bool {
        return s.repo.hasGitHubRemote;
    }

    pub fn branchPublished(s: *const State) bool {
        return s.repo.branchPublished;
    }

    pub fn commitPushed(s: *const State) bool {
        return s.selection.commitPushed;
    }

    pub fn hasSha(_: *const State, _: View, params: ViewParams) bool {
        return holds(params, .sha);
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

    pub fn hasIncludedChanges(s: *const State) bool {
        return s.repo.hasIncludedChanges;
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

    pub fn noConflictedFiles(s: *const State) bool {
        return s.repo.conflictedFiles == 0;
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

    pub fn promptsOverridingCommitMessage(s: *const State) bool {
        return s.settings.prompts.overridingCommitMessage;
    }

    pub fn promptsRemovingWorktrees(s: *const State) bool {
        return s.settings.prompts.removingWorktrees;
    }

    pub fn promptsRemovingRepositories(s: *const State) bool {
        return s.settings.prompts.removingRepositories;
    }

    pub fn hasGitHubRemoteAndRemoteIdle(s: *const State) bool {
        return s.repo.hasGitHubRemote and s.repo.remoteStatus != .busy;
    }
};
