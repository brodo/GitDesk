//! GitDesk's UI machine: its views, the actions each accepts, and the routes
//! and operations between them (uim/docs/ui-machine-format.md). The names
//! are those of docs/ux/ui-catalog.md, and the types of the values are in
//! types.zig. `M` is the machine as the core runs it.

const std = @import("std");
const uim = @import("uim");
pub const types = @import("types.zig");
pub const texts = @import("texts.zig");
pub const shipped = @import("shipped.zig");
const t = types;
const State = t.State;
/// What an item of the menu bar is given, which the item's menu holds as its param: the file
/// selected, the one commit selected (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
const file = t.MaybePath;
const commit = t.MaybeSha;

pub const machine: uim.Machine = .{
    // The start runs in no window: it loads the app's state, then opens the windows a quit saved
    // (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
    .start = .to(.@"Op.LoadAppState"),
    .state = t.State,
    .texts = texts,
    // A repository opens in a window of its own, one window at most per repository; the window of
    // none is the welcome and the blank slate. The settings and About are windows of their own.
    // Every kind has the state of a window, which the views shown in each read
    // (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md). A kind whose
    // windows run operations takes the error routes of a window for an error an operation routes
    // none of (docs/adr/0268-an-error-falls-back-to-the-routes-of-where-its-call-runs.md).
    .windows = &.{
        .{
            .name = .Repository,
            .params = t.RepositoryWindow,
            .state = t.WindowState,
            .start = .to(.@"Op.OpenWindow"),
            .errors = window_errors,
        },
        // No operation of a settings window is cancellable, so it routes no cancel.
        .{
            .name = .Settings,
            .state = t.WindowState,
            .start = .to(.@"Op.ListPrograms"),
            .errors = &.{.{ .name = .any, .do = .to(.ErrorDialog) }},
        },
        .{ .name = .About, .state = t.WindowState, .start = .to(.AboutDialog) },
        .{ .name = .KeyboardShortcuts, .state = t.WindowState, .start = .to(.KeyboardShortcutsDialog) },
    },
    // The deepest stack a window can hold, which the library lists: the changes with six dialogs
    // over them, the question a pull that merges asks once it fetched among them, which opens over
    // whatever is shown (docs/adr/0240-a-windows-stack-of-views-has-a-bound-the-machine-declares.md).
    .max_depth = 7,
    // The app's own, offered whatever window is in front and with none. The quit is taken whatever
    // blocks, the start among it: it saves the windows open first (`at_quit`), then waits for the
    // calls that run (docs/adr/0235-what-gitdesk-saves-on-disk.md,
    // docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md).
    .app = &.{
        .{ .name = .@"app.quit", .do = .quit },
        .{ .name = .@"app.settings.open", .do = .open(.Settings) },
        .{ .name = .@"app.about.open", .do = .open(.About) },
        // File › New Window: the window of no repository, which comes to the front if it is open.
        .{ .name = .@"window.new", .do = .open(.Repository) },
        // Help › GitDesk Help and Report Issue…: the page of the web of the topic, whatever window
        // is in front; a page that doesn't open is the app's error, which its OK clears
        // (`app.error.dismiss`).
        .{ .name = .@"help.open", .do = .to(.@"Op.OpenHelp"), .payload = t.HelpOpen },
        .{ .name = .@"app.error.dismiss", .do = .stay },
        // Help › Show Keyboard Shortcuts: the window that lists the menus' items with their keys,
        // which comes to the front if it is open.
        .{ .name = .@"app.keyboardShortcuts.open", .do = .open(.KeyboardShortcuts) },
    },
    // Every quit saves the windows open first, beside whatever runs, the start among it.
    .at_quit = .@"Op.SaveWindows",
    // The saved state: every effect that reads or writes it takes its turn for its step, and the
    // executors hold no lock (docs/adr/0235-what-gitdesk-saves-on-disk.md).
    .turns = &.{.SavedState},
    // `Git.Failed`: a command of git failed. A failure whose cause lasts, which the executors find
    // by what is there and the app core words
    // (docs/adr/index.md#0165): `Git.Missing`, the
    // program the settings name can't be started; `Repository.Locked`, a command failed and the
    // git folder holds `index.lock`; `Repository.Missing`, the folder of the working tree is not
    // there or holds no repository; `Remote.Failed`, a command that talks to a remote failed. What
    // a shell fails an effect of the platform with (ADR 0065), which the app core words:
    // `Shell.Unsupported`, the shell doesn't run the effect; `Path.Missing`, what it is to open or
    // show is not there; `Shell.Refused`, the platform was asked and didn't do it;
    // `Program.Missing`, the editor or the terminal a request names is not there
    // (docs/adr/index.md#0207).
    .other_errors = &.{
        .@"Git.Failed",
        .@"Git.Missing",
        .@"Repository.Locked",
        .@"Repository.Missing",
        .@"Remote.Failed",
        .@"Shell.Unsupported",
        .@"Path.Missing",
        .@"Shell.Refused",
        .@"Program.Missing",
    },
    // Only the app core raises these. `Form.Invalid`: a submitted form is not valid;
    // `Input.Invalid`: a payload holds what its type can't rule out; `Result.Invalid`: a
    // result does; `Git.MergeConflict`: a step failed, and the status it left has conflicts, or a
    // patch that is not applied (ADR 0177);
    // `Git.TooOld`: the git the settings name is older than the oldest GitDesk runs with
    // (docs/adr/index.md#0162); `Pull.ChangesInTheWay`: a pull fetched, and merged nothing, as
    // changes of the working tree are in the way of its merge (`t.RemoteEnd.inTheWay`).
    .core_errors = &.{
        .@"Form.Invalid",
        .@"Input.Invalid",
        .@"Result.Invalid",
        .@"Git.MergeConflict",
        .@"Git.TooOld",
        .@"Pull.ChangesInTheWay",
    },
    // `Git.TooOld` comes with the git found: its program and its version.
    .error_data = &.{.{ .name = .@"Git.TooOld", .type = t.GitVersion }},
    // What the model says of the commit or the worktree a view names, which the app core answers
    // for the param of the top view: a remote holds the commit, a tag points at it, it is HEAD, a
    // reorder can write it again; the worktree can be removed. A commit neither the history nor
    // the comparison shown has loaded is none of them
    // (docs/adr/index.md#0196).
    .projections = &.{
        .{ .name = .commitPushed, .of = .param(.sha), .type = bool },
        .{ .name = .commitTagged, .of = .param(.sha), .type = bool },
        .{ .name = .commitIsHead, .of = .param(.sha), .type = bool },
        .{ .name = .commitRewritable, .of = .param(.sha), .type = bool },
        .{ .name = .worktreeRemovable, .of = .param(.worktree), .type = bool },
        // The worktree is the one open (docs/adr/index.md#0225).
        .{ .name = .worktreeIsOpen, .of = .param(.worktree), .type = bool },
        // The repository is open in another window than the one the route is reached in.
        .{ .name = .repositoryElsewhere, .of = .param(.repository), .type = bool },
    },
    // The conditions of the global actions that act on the repository open read whether one is
    // open: over the blank slate, the list of repositories offers none of them
    // (docs/adr/index.md#0191).
    .conditions = &.{
        .{ .name = .hasNoRemote, .reads = &.{.window(.@"repo.remoteStatus")} },
        // The area `area.select` names is the main view shown, and which area it names
        // (docs/adr/index.md#0213).
        // History is the area shown only while no branch is
        // (docs/adr/index.md#0222).
        .{ .name = .areaShown, .reads = &.{ .payload, .view, .window(.@"history.showsBranch") } },
        .{ .name = .areaIsHistory, .reads = &.{.payload} },
        .{ .name = .areaIsHistoryWhileBranchShown, .reads = &.{ .payload, .window(.@"history.showsBranch") } },
        .{ .name = .areaIsStash, .reads = &.{.payload} },
        .{ .name = .remoteIdle, .reads = &.{ .window(.@"repo.remoteStatus"), .window(.repositoryOpen) } },
        // A condition of an action whose control is drawn dimmed while it is not offered names
        // the reasons it fails for, which the control's help says; `needs_no_reason` in
        // test/gitdesk_machine_test.zig says why each other one needs none
        // (docs/adr/0230-the-ui-machine-and-its-format.md).
        .{
            .name = .canFetch,
            .reads = &.{ .view, .window(.@"repo.remoteStatus"), .window(.repositoryOpen) },
            .why = t.FetchWithheld,
        },
        .{
            .name = .canPull,
            .reads = &.{ .view, .window(.@"repo.remoteStatus"), .window(.repositoryOpen) },
            .why = t.PullWithheld,
        },
        .{
            .name = .canPush,
            .reads = &.{ .view, .window(.@"repo.remoteStatus"), .window(.repositoryOpen) },
            .why = t.PushWithheld,
        },
        .{ .name = .remoteDiverged, .reads = &.{ .window(.@"repo.remoteStatus"), .window(.repositoryOpen) } },
        .{ .name = .branchUnpublished, .reads = &.{ .window(.@"repo.remoteStatus"), .window(.repositoryOpen) } },
        // What takes a local branch, the one of a row's menu, else the current one, is not offered
        // over a remote's branch's menu, whose branch is the remote's name of it.
        .{ .name = .actsOnLocalBranch, .reads = &.{ .view, .window(.repositoryOpen) } },
        .{ .name = .actsOnNonDefaultBranch, .reads = &.{
            .view,
            .window(.@"repo.actsOnDefaultBranch"),
            .window(.repositoryOpen),
        }, .why = t.DeleteBranchWithheld },
        .{ .name = .branchIsNotDefault, .reads = &.{
            .window(.@"repo.branchIsDefault"),
            .window(.repositoryOpen),
        } },
        // The branch of a row's menu, else the one the history shows, is there and not checked out
        // (docs/adr/index.md#0215).
        .{ .name = .selectedNotCheckedOut, .reads = &.{
            .window(.@"repo.selectedIsCurrent"),
            .window(.repositoryOpen),
        } },
        // The history shows no branch that is not checked out: what writes on the current branch
        // from where a commit is in it, and the comparison, are offered (ADR 0215).
        .{ .name = .notShowingOther, .reads = &.{.window(.@"history.showsOther")}, .why = t.OtherBranchWithheld },
        .{ .name = .droppedInOtherBranch, .reads = &.{ .payload, .window(.@"history.showsOther") } },
        .{ .name = .hasChanges, .reads = &.{ .window(.@"repo.hasChanges"), .window(.repositoryOpen) } },
        .{ .name = .operationInProgress, .reads = &.{ .window(.@"repo.operation"), .window(.repositoryOpen) } },
        .{ .name = .canAbort, .reads = &.{ .window(.@"repo.operation"), .window(.repositoryOpen) } },
        // The file of the menu, or the file the menu bar's item is given: the changed file
        // selected in the changes, the file of a commit in the history
        // (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
        .{ .name = .hasPath, .reads = &.{ .param(.path), .window(.repositoryOpen) } },
        .{ .name = .pathHasExtension, .reads = &.{.param(.path)} },
        // The commit of the menu, or the one commit the history has selected, which the menu bar's
        // item is given, null while none or several are (ADR 0267): not while commits are moved by
        // the keyboard, which offers no menu of a commit either.
        .{ .name = .oneCommitSelected, .reads = &.{
            .param(.sha),
            .window(.@"history.moving"),
        }, .why = t.OneCommitWithheld },
        .{ .name = .oneCommitOfCurrentSelected, .reads = &.{
            .param(.sha),
            .window(.@"history.showsOther"),
            .window(.@"history.moving"),
        }, .why = t.RevertWithheld },
        // Reorder acts on the commits the history has selected, several of them.
        .{ .name = .selectedCommitsReorderable, .reads = &.{
            .window(.@"selection.commits"),
            .window(.@"selection.commitsRewritable"),
            .window(.@"history.comparing"),
            .window(.@"history.showsOther"),
            .window(.@"history.moving"),
        }, .why = t.ReorderWithheld },
        .{ .name = .branchPublished, .reads = &.{.window(.@"repo.branchPublished")} },
        // A commit's conditions read the commit its view names (ADR 0166), by the projections of it.
        .{ .name = .commitPushed, .reads = &.{.projection(.commitPushed)} },
        .{ .name = .hasSha, .reads = &.{ .param(.sha), .window(.repositoryOpen) } },
        .{ .name = .linesOfWorkingTree, .reads = &.{.param(.sha)} },
        .{ .name = .commitHasTag, .reads = &.{
            .param(.sha),
            .projection(.commitTagged),
            .window(.@"history.moving"),
        }, .why = t.TagWithheld },
        .{ .name = .diffCanExpand, .reads = &.{
            .view,
            .window(.@"selection.diffOf"),
            .window(.@"selection.diffCanExpand"),
        } },
        .{ .name = .diffExpandedWhole, .reads = &.{
            .view,
            .window(.@"selection.diffOf"),
            .window(.@"selection.diffExpandedWhole"),
        } },
        .{ .name = .diffShown, .reads = &.{ .view, .window(.@"selection.diffOf") } },
        .{ .name = .diffTextShown, .reads = &.{ .view, .window(.@"selection.diffOf") } },
        .{ .name = .diffTextSelected, .reads = &.{
            .view,
            .window(.@"selection.diffOf"),
            .window(.@"selection.diffTextSelected"),
        } },
        .{ .name = .diffOfOneCommitShown, .reads = &.{
            .view,
            .window(.@"selection.diffOf"),
            .window(.@"selection.diffOfOneCommit"),
        } },
        .{ .name = .diffSelectable, .reads = &.{ .view, .window(.@"selection.diffSelectable") } },
        .{ .name = .canCommit, .reads = &.{
            .window(.@"repo.amending"),
            .window(.@"repo.hasIncludedChanges"),
            .window(.@"repo.allowEmptyCommit"),
            .window(.@"repo.conflictedFiles"),
        }, .why = t.CommitWithheld },
        .{ .name = .canUndoCommit, .reads = &.{.window(.@"repo.canUndoCommit")} },
        .{ .name = .amending, .reads = &.{.window(.@"repo.amending")} },
        .{ .name = .comparing, .reads = &.{.window(.@"history.comparing")} },
        .{ .name = .canMergeCompared, .reads = &.{
            .window(.@"history.comparing"),
            .window(.@"history.compareBehind"),
        }, .why = t.MergeComparedWithheld },
        .{ .name = .worktreeRemovable, .reads = &.{.projection(.worktreeRemovable)} },
        // The worktree of a row's menu is not the one open; the one `worktree.select` names is (ADR 0225).
        .{ .name = .worktreeNotOpen, .reads = &.{.projection(.worktreeIsOpen)} },
        .{ .name = .worktreeShown, .reads = &.{.projection(.worktreeIsOpen)} },
        .{ .name = .historyHasMore, .reads = &.{.window(.@"history.hasMore")} },
        .{ .name = .hasStash, .reads = &.{.window(.@"repo.hasStash")} },
        // Only a branch with a commit has a stash: changes are stashed there alone, and a switch
        // from a detached HEAD brings them along (ADR 0247).
        .{ .name = .changesOnBranch, .reads = &.{
            .view,
            .window(.@"repo.hasChanges"),
            .window(.@"repo.onBranch"),
            .window(.repositoryOpen),
        }, .why = t.StashWithheld },
        .{ .name = .notOnBranch, .reads = &.{.window(.@"repo.onBranch")} },
        // The top view is the question that stashes the changes before a rewrite (ADR 0247).
        .{ .name = .askedToStash, .reads = &.{.view} },
        // The conflicted files are those a restore of the stash left (ADR 0248).
        .{ .name = .restoreConflicted, .reads = &.{.window(.@"repo.operation")} },
        .{ .name = .leavesChangesOverStash, .reads = &.{ .payload, .window(.@"repo.hasStash") } },
        // A commit of a branch not checked out is neither amended nor reset to, whatever it is
        // (ADR 0215).
        // Each reads the commit of the menu, or the one the menu bar's item is given (ADR 0267).
        .{ .name = .commitIsHead, .reads = &.{
            .param(.sha),
            .projection(.commitIsHead),
            .window(.@"history.showsOther"),
            .window(.@"history.moving"),
        }, .why = t.AmendWithheld },
        .{ .name = .commitNotPushed, .reads = &.{
            .param(.sha),
            .projection(.commitPushed),
            .window(.@"history.showsOther"),
            .window(.@"history.moving"),
        }, .why = t.ResetWithheld },
        .{ .name = .commitIsNotHead, .reads = &.{
            .param(.sha),
            .projection(.commitIsHead),
            .window(.@"history.moving"),
        }, .why = t.CheckoutCommitWithheld },
        .{ .name = .canContinue, .reads = &.{
            .window(.@"repo.operation"),
            .window(.@"repo.conflictedFiles"),
            .window(.@"repo.editing"),
            .window(.@"repo.hasTrackedChanges"),
            .window(.@"repo.patchNotApplied"),
        }, .why = t.ContinueWithheld },
        .{ .name = .patchNotApplied, .reads = &.{.window(.@"repo.patchNotApplied")} },
        .{ .name = .stoppedAtConflict, .reads = &.{
            .window(.@"repo.conflictedFiles"),
            .window(.@"repo.patchNotApplied"),
        } },
        .{ .name = .welcomePending, .reads = &.{.state(.@"app.welcomeCompleted")} },
        .{ .name = .welcomeDone, .reads = &.{.state(.@"app.welcomeCompleted")} },
        .{ .name = .startFailed, .reads = &.{.state(.@"app.startFailed")} },
        .{ .name = .anyRepositoryOpen, .reads = &.{.state(.@"app.repositoryOpen")} },
        .{ .name = .repositoryElsewhere, .reads = &.{.projection(.repositoryElsewhere)} },
        // What a dialog that makes or adds a repository made is open in another window, which came
        // to the front: the dialog closes
        // (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
        .{ .name = .notMade, .reads = &.{.window(.made)} },
        // The dialog that creates a repository names a folder that holds one GitDesk knows.
        .{ .name = .createsKnown, .reads = &.{.window(.createsKnown)} },
        .{ .name = .repositoryMissing, .reads = &.{.window(.missing)} },
        .{ .name = .noRepositoryOpen, .reads = &.{.window(.repositoryOpen)} },
        .{ .name = .hasRepositories, .reads = &.{.state(.@"app.hasRepositories")} },
        .{ .name = .commitHidesChangesAndPromptIsOn, .reads = &.{
            .window(.@"filter.hidesIncluded"),
            .state(.@"settings.prompts.committingHiddenChanges"),
        } },
        .{ .name = .changesShow, .reads = &.{ .window(.@"repo.hasChanges"), .window(.@"filter.hidesEveryFile") } },
        .{ .name = .filterHidesEveryFile, .reads = &.{.window(.@"filter.hidesEveryFile")} },
        .{ .name = .filterOptionOn, .reads = &.{.window(.@"filter.optionOn")} },
        .{ .name = .droppedOnCommitList, .reads = &.{.payload} },
        .{ .name = .droppedOnCommit, .reads = &.{.payload} },
        .{ .name = .droppedOnItself, .reads = &.{ .payload, .window(.@"history.branch") } },
        .{ .name = .commitReorderable, .reads = &.{
            .projection(.commitRewritable),
            .window(.@"history.comparing"),
            .window(.@"history.showsOther"),
        } },
        // Commits moved by the keyboard (ADR 0184).
        .{ .name = .moving, .reads = &.{.window(.@"history.moving")} },
        .{ .name = .notMoving, .reads = &.{.window(.@"history.moving")} },
        .{ .name = .placeCanGoUp, .reads = &.{.window(.@"history.placeUp")} },
        .{ .name = .placeCanGoDown, .reads = &.{.window(.@"history.placeDown")} },
        .{ .name = .placeByMoved, .reads = &.{.window(.@"history.placeByMoved")} },
        // A rewrite of the current branch over changes asks to stash them first (ADR 0210): the
        // comparison's button rebases over them, and what the dialog that asked was opened for.
        .{ .name = .rebasesOverChanges, .reads = &.{
            .window(.@"history.mergeStrategy"),
            .window(.@"repo.hasChanges"),
            .window(.@"repo.onBranch"),
        } },
        .{ .name = .stashesForReorder, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForSquash, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForRebase, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForPull, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForCheckout, .reads = &.{.param(.stashFor)} },
        // A pull that rebases over changes asks to stash them first, as a rebase does.
        .{ .name = .pullRebasesOverChanges, .reads = &.{
            .window(.@"repo.pullRebases"),
            .window(.@"repo.hasChanges"),
            .window(.@"repo.onBranch"),
        } },
        .{ .name = .remoteAhead, .reads = &.{.window(.@"repo.remoteStatus")} },
        .{ .name = .noChanges, .reads = &.{.window(.@"repo.hasChanges")} },
        .{ .name = .asksOnBranchSwitch, .reads = &.{.state(.@"settings.branchSwitchBehavior")} },
        .{ .name = .bringsChangesOnBranchSwitch, .reads = &.{.state(.@"settings.branchSwitchBehavior")} },
        .{ .name = .choseToLeaveChanges, .reads = &.{.payload} },
        .{ .name = .promptsDiscardingChanges, .reads = &.{.state(.@"settings.prompts.discardingChanges")} },
        .{ .name = .promptsDiscardingStash, .reads = &.{.state(.@"settings.prompts.discardingStash")} },
        .{ .name = .promptsCheckingOutCommit, .reads = &.{.state(.@"settings.prompts.checkingOutCommit")} },
        .{ .name = .promptsForcePushing, .reads = &.{.state(.@"settings.prompts.forcePushing")} },
        .{ .name = .promptsUndoCommit, .reads = &.{.state(.@"settings.prompts.undoCommit")} },
        .{ .name = .promptsRemovingWorktrees, .reads = &.{.state(.@"settings.prompts.removingWorktrees")} },
        .{ .name = .promptsRemovingRepositories, .reads = &.{.state(.@"settings.prompts.removingRepositories")} },
        .{ .name = .hasRemoteAndRemoteIdle, .reads = &.{
            .window(.@"repo.hasRemote"),
            .window(.@"repo.remoteStatus"),
        } },
        .{ .name = .repositoryOpen, .reads = &.{.window(.repositoryOpen)} },
        // The error the dialog holds is a failure of a command of git in the working tree open,
        // which a terminal there can look into.
        .{ .name = .failedInGit, .reads = &.{ .@"error", .window(.repositoryOpen) } },
        // The open repository has an alias (ADR 0172).
        .{ .name = .openRepositoryHasAlias, .reads = &.{ .window(.aliases), .window(.repositoryOpen) } },
        .{ .name = .statusUnread, .reads = &.{.window(.@"repo.statusUnread")} },
        // What the shell can do, as the settings it created the core with say
        // (docs/adr/index.md#0175).
        // The shell chooses the program to open the repository open with.
        .{ .name = .shellChoosesProgram, .reads = &.{
            .state(.@"app.can.chooseProgram"),
            .window(.repositoryOpen),
        } },
    },
    .holds = conditions,
    // What runs in no window leaves an error to the machine's routes alone: it stays the app's
    // error, which no window shows. The start routes every error itself, and the save a quit runs
    // first has no routes.
    .errors = &.{.{ .name = .any, .do = .stay }},
    // The app's error has a model the app core words by what failed, an alert's title over the
    // cause (docs/adr/0270-the-apps-error-has-a-model-the-app-core-builds.md).
    .app_error_model = t.AppErrorModel,
    // A status from outside, which needs no call. The settings are the core's: they
    // come with its saved state (docs/adr/index.md#0119).
    .notifications = &.{
        .{ .name = .status, .type = t.Status },
        // A minute passed, posted by `Clock.Minute` with the time, which the times worded by how
        // long ago are worded against (docs/adr/index.md#0157,
        // docs/adr/index.md#0158).
        .{ .name = .minute, .type = uim.Instant },
    },
    .forms = &.{
        .{ .name = .WelcomeConfigureGit, .type = t.IdentityFields },
        .{ .name = .AppSettingsDialog, .type = t.AppSettingsFields },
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
        .{ .name = .RebaseDialog, .type = t.RebaseFields },
        .{ .name = .CherryPickDialog, .type = t.CherryPickFields },
        .{ .name = .SquashDialog, .type = t.SquashFields },
        .{ .name = .CommitMessageForm, .type = t.CommitMessageFields },
        .{ .name = .SignInDialog, .type = t.SignInFields },
        .{ .name = .PassphraseDialog, .type = t.PassphraseFields },
        .{ .name = .GitQuestionDialog, .type = t.AnswerFields },
    },
    // The app's own and the list of repositories are offered whether a repository is open
    // or not; those that act on the repository open, only while one is
    // (docs/adr/index.md#0191). A row of the list has no
    // menu: what is done to a repository is done to the one open
    // (docs/adr/index.md#0223).
    .global = &.{
        // Closes the window: taken on every view, whatever is on top and whatever call blocks, and
        // waits for the calls of the window
        // (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
        .{ .name = .@"window.close", .do = .close },
        // The app became active again: the working tree of the window may have changed behind its
        // back.
        .{ .name = .@"app.activated", .do = .to(.@"Op.RefreshStatus"), .when = .repositoryOpen },
        .{ .name = .@"repository.create.open", .do = .to(.CreateRepositoryDialog) },
        .{ .name = .@"repository.addLocal.open", .do = .to(.AddLocalRepositoryDialog) },
        .{ .name = .@"repository.clone.open", .do = .to(.CloneRepositoryDialog) },
        .{ .name = .@"repository.remove.open", .do = .to(.@"Prompt.RemoveRepository"), .when = .repositoryOpen },
        // The settings start with what the repository has, which is read first (ADR 0121).
        .{
            .name = .@"repository.settings.open",
            .do = .to(.@"Op.LoadRepositorySettings"),
            .when = .repositoryOpen,
        },
        // Repository › Edit Alias… and Remove Alias, for the repository open
        // (docs/adr/index.md#0172).
        .{ .name = .@"repository.alias.edit", .do = .to(.CreateAliasDialog), .when = .repositoryOpen },
        .{ .name = .@"repository.alias.remove", .do = .to(.@"Op.RemoveAlias"), .when = .openRepositoryHasAlias },
        // A row of the sidebar, or its item of the View menu: the area it names
        // (docs/adr/index.md#0213).
        .{ .name = .@"area.select", .do = .to(.@"Area.Route"), .when = .repositoryOpen, .payload = t.AreaChoice },
        // The comparison is of the history of the branch checked out, which it shows (ADR 0222).
        .{ .name = .@"branch.compare", .do = .to(.@"Op.ShowHistory"), .when = .repositoryOpen },
        // A row of the sidebar's branches: a click shows its history, and touches nothing of the
        // working tree; a double click checks it out, and a right click opens its menu. The row's
        // menu and Branch › Check Out check out the branch of the menu, else the one the history
        // shows (docs/adr/index.md#0215).
        .{ .name = .@"branch.show", .do = .to(.@"Op.ShowBranch"), .when = .repositoryOpen, .payload = t.Branch },
        .{
            .name = .@"branch.checkout",
            .do = .to(.@"Checkout.Route"),
            .when = .actsOnLocalBranch,
            .payload = t.Branch,
        },
        .{ .name = .@"branch.checkoutSelected", .do = .to(.@"Checkout.Route"), .when = .selectedNotCheckedOut },
        .{
            .name = .@"branch.contextMenu",
            .do = .to(.BranchContextMenu),
            .when = .repositoryOpen,
            .payload = t.Branch,
        },
        // A row of the sidebar's remote branches, as a local branch's row: its checkout checks out
        // the local branch that tracks it, or makes one (ADR 0215).
        .{
            .name = .@"remoteBranch.show",
            .do = .to(.@"Op.ShowBranch"),
            .when = .repositoryOpen,
            .payload = t.RemoteBranch,
        },
        .{
            .name = .@"remoteBranch.checkout",
            .do = .to(.@"Checkout.Route"),
            .when = .repositoryOpen,
            .payload = t.RemoteBranch,
        },
        .{
            .name = .@"remoteBranch.contextMenu",
            .do = .to(.RemoteBranchContextMenu),
            .when = .repositoryOpen,
            .payload = t.RemoteBranch,
        },
        // A row of the sidebar's worktrees: a double click switches to its worktree, the one open
        // staying, and a right click opens its menu (docs/adr/index.md#0225).
        .{ .name = .@"worktree.select", .do = .to(.@"Worktree.Route"), .when = .repositoryOpen, .payload = t.Worktree },
        .{
            .name = .@"worktree.contextMenu",
            .do = .to(.WorktreeContextMenu),
            .when = .repositoryOpen,
            .payload = t.Worktree,
        },
        .{ .name = .@"repositoryList.toggle", .do = .to(.RepositoryListFoldout) },
        // View › Show Repository List
        .{ .name = .@"repositoryList.open", .do = .to(.RepositoryListFoldout) },
        .{ .name = .@"remoteMenu.toggle", .do = .to(.RemoteActionMenu), .when = .repositoryOpen },
        // Without a remote, both lead to the repository settings, which publish the branch once
        // the URL is saved: the case of their route sets publishBranch (ADR 0121).
        .{ .name = .@"remote.primary", .do = .to(.@"RemoteAction.Route"), .when = .remoteIdle },
        .{ .name = .@"remote.fetch", .do = .to(.@"Op.Fetch"), .when = .canFetch },
        .{ .name = .@"remote.pull", .do = .to(.@"Pull.Route"), .when = .canPull },
        .{ .name = .@"remote.push", .do = .to(.@"Push.Route"), .when = .canPush },
        .{ .name = .@"remote.forcePush", .do = .to(.@"Prompt.ForcePush"), .when = .remoteDiverged },
        .{ .name = .@"branch.new.open", .do = .to(.CreateBranchDialog), .when = .actsOnLocalBranch },
        .{ .name = .@"branch.rename.open", .do = .to(.RenameBranchDialog), .when = .actsOnLocalBranch },
        // The default branch can't be deleted.
        .{ .name = .@"branch.delete.open", .do = .to(.DeleteBranchDialog), .when = .actsOnNonDefaultBranch },
        .{
            .name = .@"branch.merge.open",
            .do = .to(.MergeDialog),
            .when = .repositoryOpen,
            .params = .of(.{ .mergeOrSquash = .merge }),
        },
        .{
            .name = .@"branch.squashMerge.open",
            .do = .to(.MergeDialog),
            .when = .repositoryOpen,
            .params = .of(.{ .mergeOrSquash = .squash }),
        },
        .{ .name = .@"branch.rebase.open", .do = .to(.RebaseDialog), .when = .repositoryOpen },
        .{
            .name = .@"branch.updateFromDefault",
            .do = .to(.@"Op.Merge"),
            .when = .branchIsNotDefault,
        },
        .{ .name = .@"changes.discardAll", .do = .to(.ConfirmDiscardAllChangesDialog), .when = .hasChanges },
        .{ .name = .@"changes.stashAll", .do = .to(.@"StashAll.Route"), .when = .changesOnBranch },
        .{ .name = .@"worktree.new.open", .do = .to(.AddWorktreeDialog), .when = .repositoryOpen },
        .{ .name = .@"conflicts.view", .do = .to(.ConflictsDialog), .when = .operationInProgress },
        .{ .name = .@"repository.openInEditor", .do = .to(.@"Op.OpenExternal"), .when = .repositoryOpen },
        .{ .name = .@"repository.showInFinder", .do = .to(.@"Op.OpenExternal"), .when = .repositoryOpen },
        .{ .name = .@"repository.openInTerminal", .do = .to(.@"Op.OpenExternal"), .when = .repositoryOpen },
        .{ .name = .@"repository.openWith", .do = .to(.@"Op.OpenExternal"), .when = .shellChoosesProgram },
        .{ .name = .@"file.reveal", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"file.openInEditor", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"file.openDefault", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"repository.copyName", .do = .to(.@"Op.CopyToClipboard"), .when = .repositoryOpen },
        .{ .name = .@"repository.copyPath", .do = .to(.@"Op.CopyToClipboard"), .when = .repositoryOpen },
        .{ .name = .@"branch.copyName", .do = .to(.@"Op.CopyToClipboard"), .when = .repositoryOpen },
        .{ .name = .@"commit.copySha", .do = .to(.@"Op.CopyToClipboard"), .when = .hasSha },
        .{ .name = .@"file.copyPath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath },
        .{ .name = .@"file.copyRelativePath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath },
        // The text selected of the diff shown, and all of it, by Edit › Copy and Select All and the
        // menu over the text; Select All selects the lines of the side its payload names.
        .{ .name = .@"diff.copy", .do = .to(.@"Op.CopyToClipboard"), .when = .diffTextSelected },
        .{
            .name = .@"diff.text.selectAll",
            .do = .to(.@"Op.SelectDiffText"),
            .when = .diffTextShown,
            .payload = t.DiffTextSide,
        },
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
            },
        },
        // GitDesk's own: the app's state could not be loaded at start. Shows the error; the user
        // can try again, or quit with its button, which sends `app.quit`: a start that failed
        // loaded no windows to save.
        .{
            .name = .StartErrorView,
            .kind = .main,
            .view_model = t.ViewModel,
            // Loaded once more, the app opens the windows a quit saved, and this one shows what a
            // window of no repository shows.
            .requires = .{ .holds = .startFailed, .otherwise = .to(.NoRepositoriesView) },
            .actions = &.{
                .{ .name = .@"start.retry", .do = .to(.@"Op.LoadAppState") },
            },
        },
        // † Blank slate, while no repository is open: create, clone or add a repository, or open
        // the list of the repositories kept, where one whose folder is gone is removed
        // (docs/adr/index.md#0191).
        .{
            .name = .NoRepositoriesView,
            .kind = .main,
            .view_model = t.ViewModel,
            .requires = .{ .holds = .welcomeDone, .otherwise = .to(.WelcomeConfigureGit) },
            .actions = &.{
                .{ .name = .@"repository.create.open", .do = .to(.CreateRepositoryDialog) },
                .{ .name = .@"repository.clone.open", .do = .to(.CloneRepositoryDialog) },
                .{ .name = .@"repository.addLocal.open", .do = .to(.AddLocalRepositoryDialog) },
                .{ .name = .@"repositoryList.open", .do = .to(.RepositoryListFoldout), .when = .hasRepositories },
            },
        },
        // The window's repository can't be found as it opens, its folder gone or holding no
        // repository: Check Again opens the window anew, Remove forgets the repository, and the
        // window shows none, as GitHub Desktop's view of a missing repository does
        // (docs/decisions.md).
        .{
            .name = .MissingRepositoryView,
            .kind = .main,
            .view_model = t.MissingRepositoryModel,
            .actions = &.{
                .{ .name = .@"missing.checkAgain", .do = .reopen(.Repository) },
                .{ .name = .@"missing.remove", .do = .to(.@"Op.RemoveRepository") },
                .{ .name = .@"repositoryList.open", .do = .to(.RepositoryListFoldout), .when = .hasRepositories },
            },
        },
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
            // The rows of the diff, and the rows of its split layout (docs/decisions.md).
            .lists = &.{ .{ .name = .diffLines, .type = t.DiffRow }, .{ .name = .diffPairs, .type = t.DiffPair } },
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
                .{
                    .name = .@"changes.file.ignoreExtension",
                    .do = .to(.@"Op.IgnorePath"),
                    .when = .pathHasExtension,
                    .given = file,
                },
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
                .{ .name = .@"changesFilter.open", .do = .to(.ChangesFilterPopover), .when = .hasChanges },
                // The text of the filter of the changed files, its param: an action sent for a view
                // stack that is gone is stale, as an edit of a form is
                // (docs/adr/index.md#0153).
                .{ .name = .@"changes.filter", .do = .to(.@"Op.FilterChanges"), .payload = t.ChangesFilter },
                .{ .name = .@"changes.filter.clear", .do = .to(.@"Op.FilterChanges"), .when = .filterHidesEveryFile },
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
                .{ .name = .@"commitOptions.open", .do = .to(.CommitOptionsMenu) },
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
            .lists = &.{
                .{ .name = .commits, .type = t.CommitInfo },
                .{ .name = .diffLines, .type = t.DiffRow },
                .{ .name = .diffPairs, .type = t.DiffPair },
            },
            .actions = &.{
                // The comparison is of the current branch's history: none while another shows.
                .{
                    .name = .@"compare.branch.select",
                    .do = .to(.@"Op.LoadCompare"),
                    .when = .notShowingOther,
                    .payload = t.Branch,
                },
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
                .{ .name = .@"file.copyPath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath, .given = file },
                .{
                    .name = .@"file.copyRelativePath",
                    .do = .to(.@"Op.CopyToClipboard"),
                    .when = .hasPath,
                    .given = file,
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
                    .name = .@"commit.revert",
                    .do = .to(.@"Op.RevertCommit"),
                    .when = .oneCommitOfCurrentSelected,
                    .given = commit,
                },
                .{
                    .name = .@"commit.cherryPick",
                    .do = .to(.CherryPickDialog),
                    .when = .oneCommitSelected,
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
                .{ .name = .@"commit.drag", .do = .to(.@"Drag.Route"), .when = .notMoving, .payload = t.CommitDrag },
                // The list scrolled near the end of the loaded commits.
                .{ .name = .@"history.loadMore", .do = .to(.@"Op.LoadHistory"), .when = .historyHasMore },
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
            .lists = &.{ .{ .name = .diffLines, .type = t.DiffRow }, .{ .name = .diffPairs, .type = t.DiffPair } },
            .requires = .{ .holds = .hasStash, .otherwise = .to(.ChangesView) },
            .actions = &.{
                .{ .name = .@"stashFile.select", .do = .to(.@"Op.LoadDiff"), .payload = t.Path },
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
                .{ .name = .@"stash.restore", .do = .to(.@"Op.RestoreStash") },
                .{ .name = .@"stash.discard", .do = .to(.@"Prompt.DiscardStash") },
            },
        },
        // Repository picker under RepositoryButton: a row switches to its repository, and has no menu
        // (docs/adr/index.md#0223).
        .{
            .name = .RepositoryListFoldout,
            .kind = .foldout,
            .global = true,
            .view_model = t.RepositoryListModel,
            .actions = &.{
                // The repository opens in this window, in place of the one it shows; one open in
                // another window comes to the front
                // (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
                .{ .name = .@"repository.select", .do = .to(.@"Select.Route"), .payload = t.Repository },
                // The repository opens in a window of its own.
                .{ .name = .@"repository.openInNewWindow", .do = .open(.Repository), .payload = t.Repository },
                .{ .name = .@"repositoryList.toggle", .do = .back },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Drop-down under RemoteActionMenuButton: Fetch, Force push (when diverged), both global.
        .{
            .name = .RemoteActionMenu,
            .kind = .menu,
            .global = true,
            .requires = over_repository,
            .view_model = t.RemoteMenuModel,
            .actions = &.{
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on a BranchRow (params: branch).
        .{
            .name = .BranchContextMenu,
            .kind = .menu,
            .global = true,
            .requires = over_repository,
            .params = t.Branch,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"branch.checkoutInWorktree", .do = .to(.AddWorktreeDialog) },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on a row of a remote's branch (params: remote, branch). Its items are global:
        // Check Out (`branch.checkoutSelected`) and Copy Branch Name (`branch.copyName`), which act
        // on its branch while it is open (ADR 0215).
        .{
            .name = .RemoteBranchContextMenu,
            .kind = .menu,
            .global = true,
            .requires = over_repository,
            .params = t.RemoteBranch,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .dismiss, .do = .back },
            },
        },
        // † Right-click on a WorktreeRow (params: worktree).
        .{
            .name = .WorktreeContextMenu,
            .kind = .menu,
            .global = true,
            .requires = over_repository,
            .params = t.Worktree,
            .view_model = t.ViewModel,
            .actions = &.{
                // Switch to Worktree, as a double click on the row (ADR 0225).
                .{ .name = .@"worktree.switch", .do = .to(.@"Op.SwitchWorktree"), .when = .worktreeNotOpen },
                // Neither the main worktree nor the one that is open is removed
                // (docs/adr/index.md#0117).
                .{ .name = .@"worktree.remove", .do = .to(.@"Prompt.RemoveWorktree"), .when = .worktreeRemovable },
                .{ .name = .@"worktree.showInFinder", .do = .to(.@"Op.OpenExternal") },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on a ChangedFileRow (params: path).
        .{
            .name = .ChangedFileContextMenu,
            .kind = .menu,
            .global = true,
            .requires = over_repository,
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
            .requires = over_repository,
            .params = t.Path,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click in the gutter of a diff (params: path, the rows from, to, and the sha over the
        // diff of a commit). The lines of a change of the working tree are discarded; a commit's
        // tag is copied (ADR 0166).
        .{
            .name = .DiffGutterContextMenu,
            .kind = .menu,
            .global = true,
            .requires = over_repository,
            .params = t.GutterParams,
            .view_model = t.DiffGutterMenuModel,
            .actions = &.{
                .{ .name = .@"diff.line.discard", .do = .to(.@"Prompt.DiscardChanges"), .when = .linesOfWorkingTree },
                .{
                    .name = .@"diff.hunk.discard",
                    .do = .to(.@"Prompt.DiscardChanges"),
                    .when = .linesOfWorkingTree,
                    .params = .of(.{ .wholeHunk = true }),
                },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on diff text (params: the side clicked in the split layout): Copy and Select
        // All, global; Expand Whole File, or Collapse Expanded Lines once it is, as GitHub Desktop
        // offers them (docs/decisions.md).
        .{
            .name = .DiffTextContextMenu,
            .kind = .menu,
            .global = true,
            .requires = over_repository,
            .params = t.DiffTextSide,
            .view_model = t.ViewModel,
            .actions = &.{
                .{ .name = .@"diff.expandWholeFile", .do = .to(.@"Op.LoadDiff"), .when = .diffCanExpand },
                .{ .name = .@"diff.collapseExpanded", .do = .to(.@"Op.LoadDiff"), .when = .diffExpandedWhole },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Right-click on a CommitRow (params: sha).
        .{
            .name = .CommitContextMenu,
            .kind = .menu,
            .global = true,
            .requires = over_repository,
            .params = t.Commit,
            .view_model = t.CommitMenuModel,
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
                // A merge from the commit up to HEAD is not written again (ADR 0108). It starts a move
                // of commits by the keyboard in the history (ADR 0184).
                .{ .name = .@"commit.reorder", .do = .to(.@"Op.BeginReorder"), .when = .commitReorderable },
                // The conditions of the menu bar's items, which are given the commit selected, read
                // the menu's commit (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
                .{ .name = .@"commit.revert", .do = .to(.@"Op.RevertCommit"), .when = .oneCommitOfCurrentSelected },
                // It is given its commit as the start of the branch.
                .{
                    .name = .@"commit.createBranch",
                    .do = .to(.CreateBranchDialog),
                    .when = .oneCommitSelected,
                    .given = t.StartPoint,
                },
                .{ .name = .@"commit.createTag", .do = .to(.CreateTagDialog), .when = .oneCommitSelected },
                .{ .name = .@"tag.delete", .do = .to(.ConfirmDeleteTagDialog), .when = .commitHasTag },
                // One tag of a commit with several
                // (docs/adr/index.md#0123).
                .{
                    .name = .@"tag.deleteOne",
                    .do = .to(.ConfirmDeleteTagDialog),
                    .when = .commitHasTag,
                    .payload = t.Tag,
                },
                .{ .name = .@"commit.cherryPick", .do = .to(.CherryPickDialog), .when = .oneCommitSelected },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // The options of the filter of the changed files: included, excluded, new, modified and
        // deleted, which the app core keeps. A toggle leaves the popover open
        // (docs/adr/index.md#0153).
        .{
            .name = .ChangesFilterPopover,
            .kind = .popover,
            .global = true,
            .requires = over_repository,
            .view_model = t.ChangesFilterModel,
            .actions = &.{
                .{ .name = .@"changesFilter.toggle", .do = .to(.@"Op.FilterChanges"), .payload = t.FilterOptionToggle },
                .{ .name = .@"changes.filter.clear", .do = .to(.@"Op.FilterChanges"), .when = .filterOptionOn },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // Diff settings: hide whitespace, unified/split.
        .{
            .name = .DiffSettingsPopover,
            .kind = .popover,
            .global = true,
            .requires = over_repository,
            .view_model = t.DiffSettingsModel,
            .actions = &.{
                .{ .name = .@"diffSettings.hideWhitespace.toggle", .do = .to(.@"Op.SaveDiffSettings") },
                .{ .name = .@"diffSettings.layout.set", .do = .to(.@"Op.SaveDiffSettings"), .payload = t.DiffLayout },
                .{ .name = .dismiss, .do = .back },
            },
        },
        // The options of the next commit: bypass hooks, signed-off-by trailer, allow empty commit,
        // each with whether it is on, which the app core keeps
        // (docs/adr/index.md#0171).
        .{
            .name = .CommitOptionsMenu,
            .kind = .menu,
            .view_model = t.CommitOptionsModel,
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
            .view_model = t.MergeStrategyModel,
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
        // It, the dialog that adds a repository and the one that clones one close where what they
        // made is open in another window, which comes to the front; else their window opens it.
        .{
            .name = .CreateRepositoryDialog,
            .kind = .dialog,
            .form = .CreateRepositoryDialog,
            // Where it starts, which fills its fields of those names.
            .params = t.NewRepositoryAt,
            .view_model = t.FormDialogModel,
            .requires = .{ .holds = .notMade, .otherwise = .back },
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CreateRepository"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
                // Where the folder holds a repository GitDesk knows, Open Repository opens it as Add
                // opens a repository GitDesk knows: its window comes to the front, else this window
                // opens it (docs/decisions.md).
                .{ .name = .@"repository.openKnown", .do = .to(.@"Op.AddLocalRepository"), .when = .createsKnown },
            },
        },
        // File › Add Local Repository…: path picker.
        .{
            .name = .AddLocalRepositoryDialog,
            .kind = .dialog,
            .form = .AddLocalRepositoryDialog,
            .view_model = t.FormDialogModel,
            .requires = .{ .holds = .notMade, .otherwise = .back },
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.AddLocalRepository"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
                // The dialog that creates one takes this one's place, given the path typed so far:
                // its last part is the name, the folder around it the path (docs/decisions.md,
                // docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
                .{
                    .name = .@"repository.create.open",
                    .do = .replace(.CreateRepositoryDialog),
                    .given = t.NewRepositoryAt,
                },
            },
        },
        // File › Clone Repository…: URL and local path.
        .{
            .name = .CloneRepositoryDialog,
            .kind = .dialog,
            .form = .CloneRepositoryDialog,
            .view_model = t.FormDialogModel,
            .requires = .{ .holds = .notMade, .otherwise = .back },
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.CloneRepository"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Remote URL, .gitignore editor, local/global git config; opened to give the repository a
        // remote, it publishes the branch once the URL is saved (params: publishBranch).
        .{
            .name = .RepositorySettingsDialog,
            .kind = .dialog,
            .form = .RepositorySettingsDialog,
            .params = t.RepositorySettingsParams,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"Op.SaveRepositorySettings"), .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Remove the repository open from GitDesk, optionally move the folder to Trash.
        .{
            .name = .RemoveRepositoryDialog,
            .kind = .dialog,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{
                    .name = .@"repository.remove.submit",
                    .do = .to(.@"Op.RemoveRepository"),
                    .payload = t.RemoveRepositoryChoice,
                },
                .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // A repository picked from the list that can't be opened, as its folder is gone or holds no
        // repository, asks whether to remove it from GitDesk (params: repository). Remove forgets
        // it, Cancel keeps it (docs/adr/index.md#0223). One that another window opened since is
        // not forgotten: Remove brings its window forward (`RemoveMissing.Route`).
        .{
            .name = .RemoveMissingRepositoryDialog,
            .kind = .dialog,
            .params = t.Repository,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .to(.@"RemoveMissing.Route") },
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // git's questions, which a call that talks to a remote asks while git waits for the answer,
        // over whatever its window shows: only such a call opens them (`asked_by_git`). Sign In,
        // Unlock, Trust and OK hand the answer on, Cancel gives git up and ends the call as its own
        // Cancel does (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
        // The username and the password of a remote over HTTPS (params: the host, and the username
        // git named, which fills its field).
        .{
            .name = .SignInDialog,
            .kind = .dialog,
            .form = .SignInDialog,
            .params = t.CredentialsPrompt,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .answer, .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .cancel },
            },
        },
        // The passphrase of an SSH key (params: the key's path, as ssh names it).
        .{
            .name = .PassphraseDialog,
            .kind = .dialog,
            .form = .PassphraseDialog,
            .params = t.PassphrasePrompt,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .answer, .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .cancel },
            },
        },
        // An SSH host seen for the first time (params: the host, its key's type and fingerprint).
        .{
            .name = .TrustHostDialog,
            .kind = .dialog,
            .params = t.HostPrompt,
            .view_model = t.ConfirmModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .answer },
                .{ .name = .@"dialog.cancel", .do = .cancel },
            },
        },
        // Any other question of git or ssh, with its text and one field, secret since it may ask
        // for one (params: the text).
        .{
            .name = .GitQuestionDialog,
            .kind = .dialog,
            .form = .GitQuestionDialog,
            .params = t.OtherPrompt,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .answer, .valid_form = true },
                .{ .name = .@"dialog.cancel", .do = .cancel },
            },
        },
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
                .{ .name = .@"dialog.submit", .do = .to(.@"RebaseConfirmed.Route") },
                .{ .name = .@"dialog.cancel", .do = .back },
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
                .{ .name = .@"branch.new.open", .do = .to(.CreateBranchDialog) },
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
            },
        },
        // The view of the window of the settings: a pane each for Integrations, Git and Prompts, the
        // one shown picked by the window's toolbar. A change applies at once, and nothing saves or
        // cancels: the window's close closes it
        // (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md). It asks for no
        // permission to notify, as GitDesk shows no notification (ADR 0257).
        .{
            .name = .AppSettingsDialog,
            .kind = .main,
            .form = .AppSettingsDialog,
            .view_model = t.FormDialogModel,
            .actions = &.{
                .{
                    .name = .@"settings.pane.select",
                    .do = .to(.@"Op.ShowSettingsPane"),
                    .payload = t.SettingsPanePick,
                },
                .{ .name = .@"settings.apply", .do = .to(.@"Op.ApplySetting"), .payload = t.SettingsApply },
                .{ .name = .@"git.config.edit", .do = .to(.@"Op.OpenExternal"), .then = .stay },
            },
        },
        // † The view of the window About: the app's name and version, and the release notes and
        // the third-party notices the app ships, each read in a dialog over it. It checks for no
        // updates (ADR 0254).
        .{
            .name = .AboutDialog,
            .kind = .main,
            .view_model = t.AboutModel,
            .actions = &.{
                .{ .name = .@"dialog.cancel", .do = .close },
                .{ .name = .@"about.releaseNotes.open", .do = .to(.ReleaseNotesDialog) },
                .{ .name = .@"about.notices.open", .do = .to(.ThirdPartyNoticesDialog) },
            },
        },
        // † The view of the window Keyboard Shortcuts: its title, under which the shell lists the
        // items of its menus with their keys; the keys are the shell's. It offers only its close.
        .{
            .name = .KeyboardShortcutsDialog,
            .kind = .main,
            .view_model = t.KeyboardShortcutsModel,
            .actions = &.{
                .{ .name = .@"dialog.cancel", .do = .close },
            },
        },
        .{
            .name = .ReleaseNotesDialog,
            .kind = .dialog,
            .view_model = t.ShippedTextModel,
            .actions = &.{
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        .{
            .name = .ThirdPartyNoticesDialog,
            .kind = .dialog,
            .view_model = t.ShippedTextModel,
            .actions = &.{
                .{ .name = .@"dialog.cancel", .do = .back },
            },
        },
        // Generic error from an operation: it holds the error that opened it, which words it.
        .{
            .name = .ErrorDialog,
            .kind = .dialog,
            .view_model = t.ErrorModel,
            .actions = &.{
                .{ .name = .@"dialog.submit", .do = .back },
                .{ .name = .@"dialog.cancel", .do = .back },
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
                .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
                .{ .name = .@"dialog.cancel", .do = .back },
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
            },
        },
    },
    .routes = &.{
        // First run shows onboarding, then the blank slate while no repository is open
        // (docs/adr/index.md#0191).
        // A start that failed shows why in the window it opened.
        .{ .name = .@"App.Route", .cases = &.{
            .{ .when = .startFailed, .do = .to(.StartErrorView) },
            .{ .when = .welcomePending, .do = .to(.WelcomeConfigureGit) },
            .{ .when = .repositoryMissing, .do = .to(.MissingRepositoryView) },
            .{ .when = .noRepositoryOpen, .do = .to(.NoRepositoriesView) },
        }, .otherwise = .to(.ChangesView) },
        // A repository picked from the list: one open in another window comes to the front, else it
        // opens in this one (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
        // The list closes first, in this window, as it does when a row opens a repository here.
        .{ .name = .@"Select.Route", .cases = &.{
            .{ .when = .repositoryElsewhere, .do = .replace(.@"Front.Route") },
        }, .otherwise = .to(.@"Op.SwitchRepository") },
        .{ .name = .@"Front.Route", .cases = &.{}, .otherwise = .open(.Repository) },
        // Remove of a repository that couldn't be opened: one another window opened since, its
        // folder there again, is not one to forget, and its window comes to the front, as
        // when it is picked from the list. The dialog closes.
        .{ .name = .@"RemoveMissing.Route", .cases = &.{
            .{ .when = .repositoryElsewhere, .do = .replace(.@"Front.Route") },
        }, .otherwise = .to(.@"Op.RemoveRepository") },
        // The worktree of `worktree.select`: the one open stays, as the area shown does; another is
        // switched to (docs/adr/index.md#0225).
        .{ .name = .@"Worktree.Route", .cases = &.{
            .{ .when = .worktreeShown, .do = .stay },
        }, .otherwise = .to(.@"Op.SwitchWorktree") },
        // The area of `area.select`: the one shown stays, another is shown. `StashView` requires a
        // stash, and shows the changes without one
        // (docs/adr/index.md#0213).
        // History while a branch is shown goes back to the history of the branch checked out
        // (docs/adr/index.md#0222).
        .{ .name = .@"Area.Route", .cases = &.{
            .{ .when = .areaShown, .do = .stay },
            .{ .when = .areaIsHistoryWhileBranchShown, .do = .to(.@"Op.ShowHistory") },
            .{ .when = .areaIsHistory, .do = .to(.HistoryView) },
            .{ .when = .areaIsStash, .do = .to(.StashView) },
        }, .otherwise = .to(.ChangesView) },
        // Amend mode, a commit that takes files the filter hides, or a normal commit.
        .{ .name = .@"Commit.Route", .cases = &.{
            .{ .when = .amending, .do = .to(.@"Op.AmendCommit") },
            .{ .when = .commitHidesChangesAndPromptIsOn, .do = .to(.ConfirmCommitFilteredChangesDialog) },
        }, .otherwise = .to(.@"Op.Commit") },
        // † Commit drag and drop: reorder within the list, squash onto a commit, cherry-pick onto
        // a branch. Commits dropped next to or onto themselves, or on the row of the branch the
        // history lists, stay where they are (ADR 0108), and so do those of a branch not checked
        // out dropped into the list or on a commit (ADR 0215).
        .{ .name = .@"Drag.Route", .cases = &.{
            .{ .when = .droppedInOtherBranch, .do = .stay },
            .{ .when = .droppedOnItself, .do = .stay },
            .{ .when = .droppedOnCommitList, .do = .to(.@"Reorder.Route") },
            .{ .when = .droppedOnCommit, .do = .to(.SquashDialog) },
        }, .otherwise = .to(.@"Op.CherryPick") },
        // Commits moved by the keyboard, dropped where a drag drops them: dropped next to one of
        // themselves, nothing moves and the move ends (ADR 0184).
        .{ .name = .@"Drop.Route", .cases = &.{
            .{ .when = .placeByMoved, .do = .to(.@"Op.StopReorder") },
        }, .otherwise = .to(.@"Reorder.Route") },
        // A reorder or a squash over changes of the working tree asks to stash them first
        // (docs/adr/index.md#0210), on a branch, which alone has a stash (ADR 0247).
        .{ .name = .@"Reorder.Route", .cases = &.{
            .{
                .when = .changesOnBranch,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .reorder }),
            },
        }, .otherwise = .to(.@"Op.ReorderCommits") },
        .{ .name = .@"Squash.Route", .cases = &.{
            .{
                .when = .changesOnBranch,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .squash }),
            },
        }, .otherwise = .to(.@"Op.SquashCommits") },
        // The comparison's button: a rebase over changes asks to stash them first (ADR 0210).
        .{ .name = .@"CompareMerge.Route", .cases = &.{
            .{
                .when = .rebasesOverChanges,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .rebaseOntoCompared }),
            },
        }, .otherwise = .to(.@"Op.Merge") },
        // What the stash is made before, as the dialog that asked was opened for (ADR 0210). Where
        // the branch has a stash, it asks first to overwrite it (ADR 0247).
        .{ .name = .@"StashBeforeRebase.Route", .cases = &.{
            .{ .when = .hasStash, .do = .to(.ConfirmOverwriteStashDialog) },
            .{ .when = .stashesForReorder, .do = .to(.@"Op.StashAndReorder") },
            .{ .when = .stashesForSquash, .do = .to(.@"Op.StashAndSquash") },
            .{ .when = .stashesForPull, .do = .to(.@"Op.StashAndPull") },
        }, .otherwise = .to(.@"Op.StashAndRebase") },
        // Stash All Changes: where the branch has a stash, it asks first to overwrite it (ADR 0247).
        .{ .name = .@"StashAll.Route", .cases = &.{
            .{ .when = .hasStash, .do = .to(.ConfirmOverwriteStashDialog), .params = .of(.{ .stashFor = .stash }) },
        }, .otherwise = .to(.@"Op.StashAll") },
        // The stash that overwrites the branch's, made for what the dialog that asked was opened for
        // (ADR 0247).
        .{ .name = .@"OverwriteStash.Route", .cases = &.{
            .{ .when = .stashesForReorder, .do = .to(.@"Op.StashAndReorder") },
            .{ .when = .stashesForSquash, .do = .to(.@"Op.StashAndSquash") },
            .{ .when = .stashesForRebase, .do = .to(.@"Op.StashAndRebase") },
            .{ .when = .stashesForPull, .do = .to(.@"Op.StashAndPull") },
            .{ .when = .stashesForCheckout, .do = .to(.@"Op.StashAndCheckout") },
        }, .otherwise = .to(.@"Op.StashAll") },
        // A rewrite or a pull that stashed stops at a conflict, once the top view closed. Where its restore
        // left the conflicts, every dialog closes and the changes show them with their banner, as
        // after a Restore
        // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
        // Where the rewrite stopped, and the top view was the question that overwrites the
        // branch's stash, the question under it closes too, as it does without it, and the
        // conflicts show in its place (ADR 0247).
        .{ .name = .@"StashConflict.Route", .cases = &.{
            .{ .when = .restoreConflicted, .do = .to(.ChangesView) },
            .{ .when = .askedToStash, .do = .replace(.ConflictsDialog) },
        }, .otherwise = .to(.ConflictsDialog) },
        // A rebase whose base is not valid any more, once the top view closed: the question to
        // stash under the one that overwrites closes too, and the rebase dialog shows why (ADR 0247).
        .{ .name = .@"StashRefused.Route", .cases = &.{
            .{ .when = .askedToStash, .do = .back },
        }, .otherwise = .stay },
        // RemoteActionButton: what the toolbar's primary remote button does right now.
        .{ .name = .@"RemoteAction.Route", .cases = &.{
            .{
                .when = .hasNoRemote,
                .do = .to(.@"Op.LoadRepositorySettings"),
                .params = .of(.{ .publishBranch = true }),
            },
            .{ .when = .branchUnpublished, .do = .to(.@"Op.PublishBranch") },
            .{ .when = .remoteAhead, .do = .to(.@"Op.Push") },
            .{ .when = .canPull, .do = .to(.@"Pull.Route") },
        }, .otherwise = .to(.@"Op.Fetch") },
        // A pull that rebases over changes of the working tree asks to stash them first, as a
        // rebase does (docs/adr/index.md#0210), on a branch, which alone has a stash (ADR 0247).
        .{ .name = .@"Pull.Route", .cases = &.{
            .{
                .when = .pullRebasesOverChanges,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .pull }),
            },
        }, .otherwise = .to(.@"Op.Pull") },
        // A pull that merges fetched, and merged nothing, as changes are in the way of its merge:
        // it asks to stash them, and pulls again once they are, as GitHub Desktop's
        // `localChangesOverwrittenHandler` does where git refused it.
        .{
            .name = .@"PullInTheWay.Route",
            .cases = &.{},
            .otherwise = .to(.StashBeforeRebaseDialog),
            .otherwise_params = .of(.{ .stashFor = .pullMerge }),
        },
        // Repository › Push, which says Push whatever it does, as GitHub Desktop's does: asks for
        // the remote if there is none, publishes an unpublished branch, otherwise pushes.
        .{ .name = .@"Push.Route", .cases = &.{
            .{
                .when = .hasNoRemote,
                .do = .to(.@"Op.LoadRepositorySettings"),
                .params = .of(.{ .publishBranch = true }),
            },
            .{ .when = .branchUnpublished, .do = .to(.@"Op.PublishBranch") },
        }, .otherwise = .to(.@"Op.Push") },
        // Checking out with uncommitted changes asks, brings or stashes (Settings › Prompts). Off a
        // branch, which has no stash, they come along; a stash that overwrites the branch's asks
        // first (ADR 0247).
        .{ .name = .@"Checkout.Route", .cases = &.{
            .{ .when = .noChanges, .do = .to(.@"Op.CheckoutBranch") },
            .{ .when = .notOnBranch, .do = .to(.@"Op.CheckoutBranch") },
            .{ .when = .asksOnBranchSwitch, .do = .to(.SwitchBranchDialog) },
            .{ .when = .bringsChangesOnBranchSwitch, .do = .to(.@"Op.CheckoutBranch") },
            .{ .when = .hasStash, .do = .to(.ConfirmOverwriteStashDialog), .params = .of(.{ .stashFor = .checkout }) },
        }, .otherwise = .to(.@"Op.StashAndCheckout") },
        // Choice made in SwitchBranchDialog.
        .{ .name = .@"SwitchBranch.Route", .cases = &.{
            .{
                .when = .leavesChangesOverStash,
                .do = .to(.ConfirmOverwriteStashDialog),
                .params = .of(.{ .stashFor = .checkout }),
            },
            .{ .when = .choseToLeaveChanges, .do = .to(.@"Op.StashAndCheckout") },
        }, .otherwise = .to(.@"Op.CheckoutBranch") },
        // Amending a pushed commit warns about force push first.
        // The commit is the menu's, or the one the menu bar's item is given (ADR 0267).
        .{ .name = .@"Amend.Route", .cases = &.{
            .{ .when = .commitPushed, .do = .to(.AmendRequiresForcePushDialog) },
        }, .otherwise = .to(.@"Op.BeginAmend") },
        // † Rebasing a published branch warns about force push first. A rebase over changes of the
        // working tree asks to stash them first, after that warning, so the rebase is confirmed once
        // for each: confirmed, the warning gives its place to the question
        // (docs/adr/index.md#0210).
        .{ .name = .@"Rebase.Route", .cases = &.{
            .{ .when = .branchPublished, .do = .to(.ConfirmRebaseForcePushDialog) },
            .{
                .when = .changesOnBranch,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .rebase }),
            },
        }, .otherwise = .to(.@"Op.Rebase") },
        .{ .name = .@"RebaseConfirmed.Route", .cases = &.{
            .{
                .when = .changesOnBranch,
                .do = .replace(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .rebase }),
            },
        }, .otherwise = .to(.@"Op.Rebase") },
        // After a continue or a skip: the conflicts dialog shows the next stop where something is
        // left to resolve or skip; otherwise everything closes, as when the operation is over or
        // a rebase stopped to edit (ADR 0187).
        .{ .name = .@"Stopped.Route", .cases = &.{
            .{ .when = .stoppedAtConflict, .do = .replace(.ConflictsDialog) },
        }, .otherwise = .home },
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
    // What a call acts on: a repository, or git's global config. The calls of one subject that
    // change it run one at a time; an operation with `reads` changes nothing of its subject, and
    // its calls run beside them (ADR 0081).
    .subject = t.Subject,
    .settings = t.CoreSettings,
    // An operation lists the effects its steps ask for; the app core orders them (src/app/steps.zig).
    // One that can change the working tree, the index, HEAD or the stash lists `Git.Diff` after its
    // `Git.Status`: it reads the diff that is shown again once its commands are done. An error it
    // routes none of falls back to the routes of the kind of the window its call was made in.
    .operations = &.{
        // Check git's version, then load the repositories, the settings and the identity, and open
        // the windows the last quit saved.
        .{
            .name = .@"Op.LoadAppState",
            .then = .openEach(.Repository),
            // A git too old, and any other failure, end on the view of a start that failed, in the
            // window of no repository.
            .errors = &.{
                .{ .name = .@"Git.TooOld", .do = .open(.Repository) },
                .{ .name = .any, .do = .open(.Repository) },
            },
            .keeps = Kept,
            .subject = true,
            .reads = true,
            // git's version comes before any other effect of git
            // (docs/adr/index.md#0162).
            .effects = &.{ .@"Git.Version", .@"State.Read", .@"Git.Identity" },
        },
        // Open the repository of a window as it opens: the worktree it had open, else its own
        // folder; one whose folder is gone leaves the window with none, and opens once it is back.
        // A repository a call of another window read for it opens with what that call read
        // (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
        .{
            .name = .@"Op.OpenWindow",
            .then = .to(.@"App.Route"),
            .errors = &.{.{ .name = .any, .do = .to(.@"App.Route") }},
            .params = t.RepositoryWindow,
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.Status", .@"State.Open" },
        },
        // Save the repositories open in windows, then quit: a quit runs it first, and nothing
        // else saves them; the quit goes on once it is done or failed, and is withdrawn where it
        // ends `Cancelled`
        // (docs/adr/0235-what-gitdesk-saves-on-disk.md,
        // docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md).
        .{
            .name = .@"Op.SaveWindows",
            .then = .quit,
            .request = t.OpenWindows,
            .keeps = Kept,
            .effects = &.{.@"State.Windows"},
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
        // Read the editors and the terminals the shell finds installed, which the settings list
        // (docs/adr/index.md#0207).
        .{
            .name = .@"Op.ListPrograms",
            .effects = &.{.@"External.Programs"},
            .then = .to(.AppSettingsDialog),
            .keeps = Kept,
        },
        // A field of the settings applied, or a pane shown: what waits to be saved takes it, and the
        // settings are saved with it
        // (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
        .{ .name = .@"Op.ApplySetting", .then = .to(.@"Op.SaveSettings"), .mode = .concurrent },
        .{ .name = .@"Op.ShowSettingsPane", .then = .to(.@"Op.SaveSettings"), .mode = .concurrent },
        // Write what waits of git's global identity, then save the app's settings with the core's
        // state (ADR 0119). A call that replaces one in flight writes what that one would have.
        .{
            .name = .@"Op.SaveSettings",
            .effects = &.{ .@"Git.SetGlobalConfig", .@"State.Settings" },
            .then = .stay,
            .mode = .concurrent,
            .request = t.AppSettingsRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Tick or clear the box "Do not show this message again" of the confirmation shown.
        .{ .name = .@"Op.ToggleDontShowAgain", .then = .stay, .mode = .concurrent },
        // Open in editor/terminal/Finder/browser/default program (what, from the action and params).
        .{
            .name = .@"Op.OpenExternal",
            .effects = &.{.@"External.Open"},
            .then = .back,
            .params = t.OpenExternalParams,
            .request = t.OpenRequest,
            .keeps = Kept,
            .subject = true,
            .reads = true,
        },
        // Open the page of the web of a topic of the help, in no window: a failure is the app's
        // error, which no window shows (the machine's `errors`).
        .{
            .name = .@"Op.OpenHelp",
            .effects = &.{.@"External.Open"},
            .then = .stay,
            .params = t.HelpOpen,
            .request = t.OpenRequest,
            .keeps = Kept,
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
            .reads = true,
        },
        // git init + optional README/.gitignore/LICENSE + initial commit (ADR 0120). What it makes,
        // the one that adds and the one that clones open in the window they were made in, with the
        // status they read, as one picked from the list does; one open in another window brings
        // that window forward (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
        .{
            .name = .@"Op.CreateRepository",
            .effects = &.{ .@"Git.Init", .@"File.Write", .@"Git.Add", .@"Git.Commit", .@"State.Open", .@"Git.Status" },
            .then = .reopenWith(.Repository),
            .request = t.CreateRepositoryRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Register an existing working tree: the path of the dialog that adds one, or the folder the
        // dialog that creates one names, where GitDesk knows it already and only opens it.
        .{
            .name = .@"Op.AddLocalRepository",
            .effects = &.{ .@"Git.TopLevel", .@"State.Open", .@"Git.Status" },
            .then = .reopenWith(.Repository),
            .request = t.Path,
            .keeps = Kept,
            .subject = true,
        },
        // git clone with progress.
        .{
            .name = .@"Op.CloneRepository",
            .effects = &.{ .@"Git.Clone", .@"Git.Answer", .@"Git.GiveUp", .@"State.Open", .@"Git.Status" },
            .asks = asked_by_git,
            .then = .reopenWith(.Repository),
            .cancellable = true,
            .request = t.CloneRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Read what the repository settings start with: the URL of origin, .gitignore, and the
        // repository's own identity (docs/adr/index.md#0121).
        .{
            .name = .@"Op.LoadRepositorySettings",
            .effects = &.{.@"Git.RepositorySettings"},
            .then = .to(.RepositorySettingsDialog),
            .keeps = Kept,
            .subject = true,
            .reads = true,
        },
        // Write what changed of the remote URL, .gitignore and the local git config; publish the
        // branch once a remote is set, where the dialog was opened to give it one.
        .{
            .name = .@"Op.SaveRepositorySettings",
            .effects = &.{
                .@"Git.SetRemote",
                .@"Git.RemoveRemote",
                .@"File.Write",
                .@"Git.SetLocalConfig",
                .@"Git.Push",
                .@"Git.Answer",
                .@"Git.GiveUp",
                .@"State.TagsToPush",
                .@"Git.Status",
            },
            .asks = asked_by_git,
            .then = .back,
            .errors = &.{
                .{ .name = .@"Git.PushRejected", .do = .replace(.PushRejectedDialog) },
            },
            .cancellable = true,
            .params = t.RepositorySettingsParams,
            .request = t.RepositorySettingsRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Forget the repository the params name, else the one open, and move its folder to the trash
        // if the box says so: the shell's effect
        // (docs/adr/index.md#0122). The window of the one open shows none afterwards.
        .{
            .name = .@"Op.RemoveRepository",
            .then = .to(.@"App.Route"),
            .params = t.MaybeRepository,
            .request = t.RemoveRepositoryRequest,
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"State.PromptOff", .@"Folder.Trash", .@"State.Forget", .@"Git.Status" },
        },
        // Store a display alias of the repository open.
        .{
            .name = .@"Op.SetRepositoryAlias",
            .effects = &.{ .@"State.Rename", .@"Git.Status" },
            .then = .back,
            .request = t.RepositoryAlias,
            .keeps = Kept,
            .subject = true,
        },
        // Forget the display alias of the repository open: it is named by the last part of its path
        // (ADR 0172).
        .{
            .name = .@"Op.RemoveAlias",
            .effects = &.{ .@"State.Rename", .@"Git.Status" },
            .then = .back,
            .request = t.Repository,
            .keeps = Kept,
            .subject = true,
        },
        // Select another repository, with the worktree it had open. One whose folder is gone, or
        // holds no repository, asks whether to remove it; the error is not shown, as the dialog says
        // it (docs/adr/index.md#0223). The window then takes the repository for its own, and opens
        // it with the status read
        // (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
        .{
            .name = .@"Op.SwitchRepository",
            .effects = &.{ .@"State.Open", .@"Git.Status" },
            .then = .reopen(.Repository),
            .errors = &.{.{ .name = .@"Repository.Missing", .do = .to(.RemoveMissingRepositoryDialog), .quiet = true }},
            .params = t.Repository,
            .request = t.OpenRepository,
            .keeps = Kept,
            .subject = true,
        },
        // Open another worktree of the current repository in its place
        // (docs/adr/index.md#0115).
        .{
            .name = .@"Op.SwitchWorktree",
            .effects = &.{ .@"State.Open", .@"Git.Status" },
            .then = .to(.ChangesView),
            .params = t.Worktree,
            .request = t.OpenRepository,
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
            .effects = &.{ .@"State.PromptOff", .@"Git.WorktreeRemove", .@"Git.Status" },
            .then = .back,
            .params = t.Worktree,
            .request = t.Worktree,
            .keeps = Kept,
            .subject = true,
        },
        // git fetch the tracking remote. This and the other operations that list `Git.Log` read the
        // first page of the branch the history shows again after their status, where it is not
        // checked out (docs/adr/index.md#0215).
        .{
            .name = .@"Op.Fetch",
            .effects = &.{ .@"Git.Fetch", .@"Git.Answer", .@"Git.GiveUp", .@"Git.Status", .@"Git.Log" },
            .asks = asked_by_git,
            .then = .back,
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // git pull (merge or rebase per config). A merge that changes of the working tree are in
        // the way of is not run: the pull fetched, and asks to stash them, as one that rebases asks
        // before it.
        .{
            .name = .@"Op.Pull",
            .effects = &.{
                .@"Git.Pull", .@"Git.Answer",  .@"Git.GiveUp", .@"Git.Status",
                .@"Git.Diff", .@"Git.Compare", .@"Git.Log",
            },
            .asks = asked_by_git,
            .then = .back,
            .errors = &.{
                .{ .name = .@"Git.MergeConflict", .do = .to(.ConflictsDialog) },
                .{ .name = .@"Pull.ChangesInTheWay", .do = .to(.@"PullInTheWay.Route"), .quiet = true },
            },
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .keeps = Kept,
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
            .effects = &.{
                .@"Git.StashPush", .@"Git.Pull", .@"Git.Answer",  .@"Git.GiveUp", .@"Git.StashPop",
                .@"Git.Status",    .@"Git.Diff", .@"Git.Compare", .@"Git.Log",
            },
            .asks = asked_by_git,
            .then = .home,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") }},
            .cancellable = true,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // git push (commits and tags). A push that succeeds takes the tags that wait (ADR 0253).
        .{
            .name = .@"Op.Push",
            .effects = &.{
                .@"Git.Push",   .@"Git.Answer", .@"Git.GiveUp", .@"State.TagsToPush",
                .@"Git.Status", .@"Git.Log",
            },
            .asks = asked_by_git,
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
            .effects = &.{
                .@"State.PromptOff", .@"Git.Push",         .@"Git.Answer",
                .@"Git.GiveUp",      .@"State.TagsToPush", .@"Git.Status",
                .@"Git.Log",
            },
            .asks = asked_by_git,
            .then = .back,
            .mode = .detached,
            .cancellable = true,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // git push -u for a new branch. The remote refuses it when it kept a branch of the name
        // with commits this one lacks (ADR 0109).
        .{
            .name = .@"Op.PublishBranch",
            .effects = &.{
                .@"Git.Push",   .@"Git.Answer", .@"Git.GiveUp", .@"State.TagsToPush",
                .@"Git.Status", .@"Git.Log",
            },
            .asks = asked_by_git,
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
        // git switch, carrying uncommitted changes. A remote's branch checks out the local branch
        // that tracks it, or makes one that does (ADR 0215). Where git refuses to carry them, the
        // executor stashes them, switches and restores them, as GitHub Desktop does; a restore
        // that conflicts closes the dialogs and shows the changes with their banner
        // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
        .{
            .name = .@"Op.CheckoutBranch",
            .effects = &.{ .@"Git.Switch", .@"Git.Status", .@"Git.Diff", .@"Git.Log" },
            .then = .back,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .to(.ChangesView) }},
            .params = t.CheckoutParams,
            .request = t.SwitchRequest,
            .keeps = Kept,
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
            .effects = &.{
                .@"Git.StashPush",
                .@"Git.Switch",
                .@"Git.StashPop",
                .@"Git.Status",
                .@"Git.Diff",
                .@"Git.Log",
            },
            .then = .home,
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .to(.ChangesView) }},
            .params = t.CheckoutParams,
            .request = t.SwitchRequest,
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
        // git branch -D (+ optional remote delete). The deletion on the remote may ask, and a call
        // that asks can be cancelled; the local deletion runs to its end once begun.
        .{
            .name = .@"Op.DeleteBranch",
            .effects = &.{ .@"Git.BranchDelete", .@"Git.Answer", .@"Git.GiveUp", .@"Git.Status", .@"Git.Log" },
            .asks = asked_by_git,
            .cancellable = true,
            .then = .back,
            .params = t.MaybeBranch,
            .request = t.DeleteBranchRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Merge / squash-merge / rebase-merge the chosen branch into the current one. A comparison
        // asked for is read again after it, as after every operation that lists `Git.Compare`
        // (docs/adr/index.md#0149).
        .{
            .name = .@"Op.Merge",
            .effects = &.{ .@"Git.Merge", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" },
            .then = .home,
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .stay },
                .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
            },
            .request = t.MergeRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Rebase the current branch onto the chosen base.
        .{
            .name = .@"Op.Rebase",
            .effects = &.{ .@"Git.Rebase", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" },
            .then = .home,
            // A base that is not valid any more is found only once the warning about the force push
            // is confirmed: the warning closes, and the dialog under it shows why (ADR 0093).
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .back },
                .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
            },
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // Stash the changes, rebase the current branch onto the base of the rebase dialog or onto the
        // compared branch, and restore them. A rebase that stops keeps the stash: the pop is not run
        // (docs/adr/index.md#0210). The pop runs only where `Git.StashPush` made a stash, and also
        // after a rebase that fails without stopping (docs/adr/index.md#0218).
        .{
            .name = .@"Op.StashAndRebase",
            .effects = &.{
                .@"Git.StashPush",
                .@"Git.Rebase",
                .@"Git.StashPop",
                .@"Git.Status",
                .@"Git.Diff",
                .@"Git.Compare",
            },
            .then = .home,
            // As `Op.Rebase`: the question closes, and the rebase dialog under it shows why; the
            // questions close, the one that overwrites the stash too (ADR 0247).
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .replace(.@"StashRefused.Route") },
                .{ .name = .@"Git.MergeConflict", .do = .replace(.@"StashConflict.Route") },
            },
            .params = t.StashForParams,
            .request = t.Branch,
            .keeps = Kept,
            .subject = true,
        },
        // Cherry-pick commit(s) onto a branch.
        .{
            .name = .@"Op.CherryPick",
            .effects = &.{ .@"Git.CherryPick", .@"Git.Status", .@"Git.Diff", .@"Git.Compare", .@"Git.Log" },
            .then = .home,
            .errors = &.{
                .{ .name = .@"Form.Invalid", .do = .stay },
                .{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) },
            },
            .params = t.CherryPickParams,
            .request = t.CherryPickRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Take the head or the incoming side of a file, or undo that choice.
        .{
            .name = .@"Op.ResolveConflictedFile",
            .effects = &.{ .@"Git.ResolveFile", .@"Git.Status", .@"Git.Diff" },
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
            .reads = true,
        },
        // Commit the merge / continue the rebase, cherry-pick or revert; one that stops at the
        // next step has done what it was asked (ADR 0187).
        .{
            .name = .@"Op.ContinueOperation",
            .effects = &.{ .@"Git.Continue", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" },
            .then = .to(.@"Stopped.Route"),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .keeps = Kept,
            .subject = true,
        },
        // Leave out the patch a `git am` or a rebase that applies patches stopped at, which is not
        // applied: the next one is applied, or stops, or the operation is over
        // (docs/adr/index.md#0177,
        // docs/adr/index.md#0181,
        // docs/adr/index.md#0187).
        .{
            .name = .@"Op.SkipPatch",
            .effects = &.{ .@"Git.Skip", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" },
            .then = .to(.@"Stopped.Route"),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
            .keeps = Kept,
            .subject = true,
        },
        // Abort the merge/rebase/cherry-pick/revert/patches: the branch, the index and the files it
        // changed go back to where it began.
        .{
            .name = .@"Op.AbortOperation",
            .then = .home,
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.Abort", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" },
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
            .reads = true,
            .effects = &.{ .@"Git.Diff", .@"Git.Status" },
        },
        // Read the status of the repository again, and the diff that is shown.
        .{
            .name = .@"Op.RefreshStatus",
            .then = .stay,
            .mode = .concurrent,
            .keeps = Kept,
            .subject = true,
            .reads = true,
            .effects = &.{ .@"Git.Status", .@"Git.Diff", .@"Git.Compare", .@"Git.Log" },
        },
        // Compute ahead/behind commit lists against the compare branch, or clear them. A name typed
        // into the field that no branch to compare with has compares nothing, and says nothing.
        .{
            .name = .@"Op.LoadCompare",
            .then = .stay,
            .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
            .mode = .concurrent,
            .params = t.MaybeBranch,
            .request = t.MaybeBranch,
            .keeps = Kept,
            .subject = true,
            .reads = true,
            .effects = &.{ .@"Git.Compare", .@"Git.Status" },
        },
        // Show the commits ahead or behind of the comparison, which holds both.
        .{ .name = .@"Op.ShowCompareTab", .then = .stay, .mode = .concurrent },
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
        // Persist hide-whitespace and unified/split; white space hidden or shown reads the diff
        // shown again.
        .{
            .name = .@"Op.SaveDiffSettings",
            .effects = &.{ .@"State.ShowDiffs", .@"Git.Status", .@"Git.Diff" },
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
        // Discard the changes of a file, of some of its lines, or all changes.
        .{
            .name = .@"Op.DiscardChanges",
            .effects = &.{
                .@"State.PromptOff",
                .@"Git.ResetHard",
                .@"Git.Clean",
                .@"Git.ResetIndex",
                .@"Git.RestoreFile",
                .@"Git.Apply",
                .@"Git.Status",
                .@"Git.Diff",
            },
            .then = .back,
            .params = t.DiscardParams,
            .request = t.DiscardRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Append a path or extension pattern to .gitignore.
        .{
            .name = .@"Op.IgnorePath",
            .effects = &.{ .@"File.AppendLine", .@"Git.Status", .@"Git.Diff" },
            .then = .back,
            .params = t.Path,
            .request = t.IgnoreRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git commit with summary, description, co-author trailers and commit options: the files
        // included whole, then the lines of those included in part. A command that fails sets
        // the index back before the status is read (ADR 0113).
        .{
            .name = .@"Op.Commit",
            .effects = &.{
                .@"State.PromptOff",
                .@"Git.ResetIndex",
                .@"Git.Add",
                .@"Git.Apply",
                .@"Git.Commit",
                .@"Git.Status",
                .@"Git.Compare",
            },
            .then = .back,
            // A message that is not valid any more is found only once the confirmation about the
            // changes the filter hides is confirmed: it closes over the message (ADR 0093).
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .back }},
            .request = t.CommitRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git commit --amend.
        .{
            .name = .@"Op.AmendCommit",
            .effects = &.{
                .@"Git.ResetIndex", .@"Git.Add", .@"Git.Apply", .@"Git.Commit", .@"Git.Status", .@"Git.Compare",
            },
            .then = .back,
            .request = t.CommitRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Enter amend mode: prefill the message from HEAD.
        .{ .name = .@"Op.BeginAmend", .then = .to(.ChangesView), .mode = .concurrent },
        // Leave amend mode.
        .{ .name = .@"Op.StopAmend", .then = .stay, .mode = .concurrent },
        // Soft-reset HEAD~1, or delete the branch of a first commit, restoring the message into the
        // form (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md).
        .{
            .name = .@"Op.UndoCommit",
            .then = .back,
            .request = t.UndoCommitRequest,
            .keeps = Kept,
            .subject = true,
            .effects = &.{
                .@"State.PromptOff", .@"Git.ResetSoft", .@"Git.UndoFirstCommit", .@"Git.Status", .@"Git.Diff",
                .@"Git.Compare",
            },
        },
        // git stash for the current branch, in place of the stash it had (ADR 0247).
        .{
            .name = .@"Op.StashAll",
            .then = .to(.ChangesView),
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.StashPush", .@"Git.Status", .@"Git.Diff" },
        },
        // git stash pop. One that conflicts drops the stash and shows the changes, whose banner
        // opens the conflicts, as GitHub Desktop shows the changes with no dialog
        // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
        .{
            .name = .@"Op.RestoreStash",
            .effects = &.{ .@"Git.StashPop", .@"Git.Status", .@"Git.Diff" },
            .then = .to(.ChangesView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .to(.ChangesView) }},
            .keeps = Kept,
            .subject = true,
        },
        // git stash drop.
        .{
            .name = .@"Op.DiscardStash",
            .then = .to(.ChangesView),
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"State.PromptOff", .@"Git.StashDrop", .@"Git.Status", .@"Git.Diff" },
        },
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
    },
    // The effects: each one git command, one read of several such as the status, or one change of
    // the app's saved state. Those `src/exec/` has no executor of are the shell's. One that is the
    // last step of every call that asks for it ends its call
    // (docs/adr/index.md#0204).
    .effects = &.{
        // ---- the app's saved state (src/exec/store.zig), each step of it in its turn ----
        .{ .name = .@"State.Read", .result = t.SavedState, .turn = .SavedState },
        .{ .name = .@"State.Welcomed", .ends_call = true, .turn = .SavedState },
        // Saved once the status of what a call opens was read (ADR 0138): nothing follows it.
        .{ .name = .@"State.Open", .request = t.OpenRepository, .ends_call = true, .turn = .SavedState },
        .{ .name = .@"State.Forget", .request = t.ForgetRepository, .turn = .SavedState },
        .{ .name = .@"State.Rename", .request = t.RepositoryRename, .turn = .SavedState },
        .{ .name = .@"State.ShowDiffs", .request = t.DiffSettings, .turn = .SavedState },
        .{ .name = .@"State.Settings", .request = t.StateSettings, .ends_call = true, .turn = .SavedState },
        .{ .name = .@"State.PromptOff", .request = t.PromptOff, .turn = .SavedState },
        .{ .name = .@"State.Windows", .request = t.OpenWindows, .ends_call = true, .turn = .SavedState },
        // The tags of a repository that wait for its next push (ADR 0253).
        .{ .name = .@"State.TagsToPush", .request = t.RepositoryTags, .turn = .SavedState },
        // ---- git itself: the program the settings name, and its version (ADR 0162) ----
        .{ .name = .@"Git.Version", .result = t.GitVersion },
        // ---- git's global config ----
        .{ .name = .@"Git.Identity", .result = t.MaybeIdentity },
        .{ .name = .@"Git.SetGlobalConfig", .request = t.ConfigValue },
        // ---- reads; the status names its repository, the others read the subject's ----
        .{ .name = .@"Git.Status", .request = t.StatusRead, .result = t.Status },
        .{ .name = .@"Git.TopLevel", .request = t.Path, .result = t.Path },
        .{ .name = .@"Git.Diff", .request = t.DiffRequest, .result = t.LoadedDiff },
        .{ .name = .@"Git.Log", .request = t.HistoryPage, .result = t.HistoryResult },
        // ---- changes of the working tree of the subject; `Git.Init` names its folder ----
        .{ .name = .@"Git.Init", .request = t.Path, .result = t.Path },
        .{ .name = .@"File.Write", .request = t.FileText },
        .{ .name = .@"File.AppendLine", .request = t.FileLine },
        .{ .name = .@"Git.ResetIndex", .request = t.MaybePath },
        .{ .name = .@"Git.Add", .request = t.Paths },
        .{ .name = .@"Git.Apply", .request = t.Patch },
        .{ .name = .@"Git.Commit", .request = t.CommitMessage },
        .{ .name = .@"Git.ResetHard" },
        .{ .name = .@"Git.Clean", .request = t.MaybePath },
        .{ .name = .@"Git.RestoreFile", .request = t.Path },
        .{ .name = .@"Git.ResetSoft" },
        .{ .name = .@"Git.UndoFirstCommit", .request = t.Commit },
        // ---- commands that can stop at a conflict, and what follows one ----
        .{ .name = .@"Git.Revert", .request = t.Commit },
        .{ .name = .@"Git.StashPop" },
        .{ .name = .@"Git.ResolveFile", .request = t.ResolveConflictRequest },
        .{ .name = .@"Git.Continue" },
        .{ .name = .@"Git.Skip" },
        .{ .name = .@"Git.Abort" },
        // ---- branches, and a commit checked out without one ----
        .{ .name = .@"Git.Branch", .request = t.CreateBranchRequest },
        .{ .name = .@"Git.Switch", .request = t.SwitchRequest },
        .{ .name = .@"Git.BranchRename", .request = t.RenameBranchRequest },
        .{ .name = .@"Git.BranchDelete", .request = t.DeleteBranchRequest, .result = t.RemoteEnd },
        .{ .name = .@"Git.CheckoutDetached", .request = t.Commit },
        // ---- bringing commits from one place to another, and setting a branch back ----
        .{ .name = .@"Git.Merge", .request = t.MergeRequest },
        .{ .name = .@"Git.Rebase", .request = t.Branch },
        .{ .name = .@"Git.CherryPick", .request = t.CherryPickRequest },
        .{ .name = .@"Git.ResetMixed", .request = t.Commit },
        // ---- the stash, and tags ----
        .{ .name = .@"Git.StashPush", .result = t.Stashed },
        .{ .name = .@"Git.StashDrop" },
        .{ .name = .@"Git.Tag", .request = t.TagRequest },
        .{ .name = .@"Git.TagDelete", .request = t.Tags },
        // ---- the remote: each command that talks to one ends with git's question while git waits
        // for the answer, which `Git.Answer` hands it, or `Git.GiveUp` refuses (ADR 0252) ----
        .{ .name = .@"Git.Fetch", .request = t.FetchRequest, .result = t.RemoteEnd, .progress = t.Progress },
        .{ .name = .@"Git.Pull", .request = t.FetchRequest, .result = t.RemoteEnd, .progress = t.Progress },
        .{ .name = .@"Git.Push", .request = t.PushRequest, .result = t.RemoteEnd, .progress = t.Progress },
        .{ .name = .@"Git.Answer", .request = t.Answer, .result = t.RemoteEnd, .progress = t.Progress },
        .{ .name = .@"Git.GiveUp" },
        // ---- the shell's: the platform ----
        .{ .name = .@"External.Open", .request = t.OpenRequest, .ends_call = true },
        // The editors and the terminals installed (ADR 0207).
        .{ .name = .@"External.Programs", .result = t.Programs, .ends_call = true },
        .{ .name = .@"Clipboard.Copy", .request = t.ClipboardText, .ends_call = true },
        // A repository's folder moved to the trash of the platform (ADR 0122).
        .{ .name = .@"Folder.Trash", .request = t.Path },
        // ---- a clone, the remote's URL, worktrees, a comparison, and commits written again ----
        .{ .name = .@"Git.Clone", .request = t.CloneRequest, .result = t.RemoteEnd, .progress = t.Progress },
        .{ .name = .@"Git.SetRemote", .request = t.RemoteSettings },
        // ---- what the repository settings read and write (ADR 0121) ----
        .{ .name = .@"Git.RepositorySettings", .result = t.RepositorySettings, .ends_call = true },
        .{ .name = .@"Git.RemoveRemote" },
        .{ .name = .@"Git.SetLocalConfig", .request = t.LocalConfig },
        .{ .name = .@"Git.WorktreeAdd", .request = t.AddWorktreeRequest },
        .{ .name = .@"Git.WorktreeRemove", .request = t.Worktree },
        .{ .name = .@"Git.Compare", .request = t.Branch, .result = t.Compared },
        .{ .name = .@"Git.Reorder", .request = t.CommitsBefore },
        .{ .name = .@"Git.Squash", .request = t.SquashRequest },
    },
    .tasks = &.{
        // Fetch the tracking remote in the background, started by `Fetch.Due`. Never navigates.
        // A fetch due while another runs is covered by it.
        .{ .name = .AutoFetch, .op = .@"Op.Fetch", .when = .hasRemoteAndRemoteIdle, .window = .Repository },
        // Read what a refresh reads once the working tree changed from outside, started by
        // `Folder.Watch` (docs/adr/index.md#0157). Started while
        // a read runs, which may have begun before the change, it reads once more after it
        // (docs/adr/index.md#0198).
        .{
            .name = .ReadChanges,
            .op = .@"Op.RefreshStatus",
            .when = .repositoryOpen,
            .while_running = .once_more,
            .window = .Repository,
        },
    },
    // What comes by itself (docs/adr/index.md#0156):
    // the interval of the fetch, with the condition of its task; the watcher of the working tree
    // open, whose run is the executors' (ADR 0136); and the minute. Each has one run, whose
    // request the app core's `sources` gives (docs/adr/index.md#0157). The fetch and the watcher
    // are on in each window of a repository; the minute is the app's, while a window has one open.
    .sources = &.{
        .{
            .name = .@"Fetch.Due",
            .starts = &.{.AutoFetch},
            .when = .hasRemoteAndRemoteIdle,
            .request = uim.Every,
            .window = .Repository,
        },
        .{
            .name = .@"Folder.Watch",
            .starts = &.{.ReadChanges},
            .when = .repositoryOpen,
            .request = t.Folder,
            .window = .Repository,
        },
        .{ .name = .@"Clock.Minute", .posts = &.{.minute}, .when = .anyRepositoryOpen, .request = uim.Every },
    },
};

/// The dialogs a call that talks to a remote asks git's questions with: the operations that list
/// `Git.Answer` name them in `asks` (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
const asked_by_git: []const uim.def.Name = &.{ .SignInDialog, .PassphraseDialog, .TrustHostDialog, .GitQuestionDialog };

/// The views of `showsRepository` are shown while a repository is open. A call that ends while the
/// app decides to quit follows no target, and a removal among them leaves its window with no
/// repository under the views of one: once the quit is withdrawn, a menu or a popover over them
/// closes, and the main view gives way to the blank slate, where the removal leads
/// (docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md).
const of_repository: uim.def.Requires = .{ .holds = .repositoryOpen, .otherwise = .to(.NoRepositoriesView) };
const over_repository: uim.def.Requires = .{ .holds = .repositoryOpen, .otherwise = .back };

/// What a call made in a window does with an error its operation has no route of its own for: a
/// cancel shows no error, and the view the call was made from comes back as it was
/// (docs/adr/index.md#0208); any other shows the error in its dialog.
const window_errors: []const uim.def.ErrorRoute = &.{
    .{ .name = .Cancelled, .do = .stay, .quiet = true },
    .{ .name = .any, .do = .to(.ErrorDialog) },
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
    /// How many of its commands ended with a result. The answer to a command's question ends that
    /// command; giving it up ends none.
    taken: u32 = 0,
    /// The status that ends the call was read.
    status_read: bool = false,
    /// The error a command failed with: the operation fails with it once the status is read, and
    /// the diff that is shown after it.
    failure: ?M.OpError = null,
    /// The number of the diff the call asked for last: diffs are numbered as they are asked for
    /// (`Window.diff_reads`), and one asked for later is newer.
    diff_read: u64 = 0,
    /// The working tree the call found or made: the top of a folder, a new repository.
    top: ?[]const u8 = null,
    /// Op.CloneRepository, Op.CreateRepository and Op.AddLocalRepository: the repository the
    /// window of the call takes once it is done, what it made or added, as its status names it
    /// (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
    opens: ?[]const u8 = null,
    /// Op.LoadAppState, Op.RemoveRepository and Op.SwitchRepository: the repositories that may
    /// still open, each with the worktree to open, the first of them being read.
    candidates: []const t.OpenRepository = &.{},
    /// The prompt the call turns off first: it was made from a confirmation whose box "Do not
    /// show this message again" was ticked.
    prompt_off: ?t.Prompt = null,
    /// The status after a command failed to be read once, and is read again; once that fails
    /// too, the call says the status is not read, and why
    /// (docs/adr/index.md#0137).
    status_retried: bool = false,
    status_unread: ?[]const u8 = null,
    /// What the saved state names as the current working tree, as far as the call knows: what it
    /// read, or what it saved; null where it names none or another than the call opens
    /// (docs/adr/index.md#0138).
    saved: ?t.OpenRepository = null,
    /// The status of the working tree an operation of `isRepositoryOp` opens, held while the saved
    /// state is made to name it: the model takes it once that is done.
    held: ?t.Status = null,
    /// The call's `Git.StashPush` made a stash: only then is it restored (ADR 0218).
    stashed: bool = false,
    /// The command after the push failed without stopping, or was refused, and the stash it made
    /// is restored before the status is read again (ADR 0218).
    restoring: bool = false,
    /// Op.CreateTag, Op.DeleteTag and the pushes: the repository of the list the call acts on,
    /// the tags of it that wait for a push as the call started, and those that wait once it is done;
    /// null where the call changes none of them
    /// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    tags_of: ?[]const u8 = null,
    tags_waiting: []const []const u8 = &.{},
    tags_after: ?[]const []const u8 = null,
};

/// The functions of the machine's conditions (`machine.conditions`). Each
/// takes the variables its condition reads, in their order.
pub const conditions = struct {
    pub fn hasNoRemote(remoteStatus: t.RemoteStatus) bool {
        return remoteStatus == .noRemote;
    }

    // The conditions of the global actions that act on the repository open hold only while one is
    // (docs/adr/index.md#0191).

    /// The area `area.select` names is the one whose main view is on top; History only while the
    /// history shows no branch the sidebar selected (ADR 0222).
    pub fn areaShown(payload: Payload, view: ?View, showsBranch: bool) bool {
        const area = areaOf(payload) orelse return false;
        if (area == .history and showsBranch) return false;
        return view == @as(View, switch (area) {
            .changes => .ChangesView,
            .history => .HistoryView,
            .stash => .StashView,
        });
    }

    pub fn areaIsHistory(payload: Payload) bool {
        return areaOf(payload) == .history;
    }

    pub fn areaIsHistoryWhileBranchShown(payload: Payload, showsBranch: bool) bool {
        return showsBranch and areaOf(payload) == .history;
    }

    pub fn areaIsStash(payload: Payload) bool {
        return areaOf(payload) == .stash;
    }

    pub fn remoteIdle(remoteStatus: t.RemoteStatus, open: bool) bool {
        return open and remoteStatus != .busy;
    }

    // Fetch, Pull and Push hold while a call of the remote runs (`busy`): the call keeps each out
    // by itself, as each leads to a detached operation, and the status of the remote is not known
    // meanwhile.
    //
    // A condition with reasons of a global action gives `noRepository` in the list of repositories
    // alone: every other view that accepts the global actions shows a repository, which is open
    // there (`showsRepository`), so no reason is given there that can't be.

    /// No repository is open in the window of `view`: the list of repositories over the blank
    /// slate, or a route reached with no view open yet. A route reads some of these conditions too.
    fn noneOpen(view: ?View, open: bool) bool {
        return !open and !(if (view) |shown| showsRepository(shown) else false);
    }

    pub fn canFetch(view: ?View, remoteStatus: t.RemoteStatus, open: bool) uim.Holds(t.FetchWithheld) {
        if (noneOpen(view, open)) return .{ .no = .noRepository };
        if (remoteStatus == .noRemote) return .{ .no = .noRemote };
        return .yes;
    }

    pub fn canPull(view: ?View, remoteStatus: t.RemoteStatus, open: bool) uim.Holds(t.PullWithheld) {
        if (noneOpen(view, open)) return .{ .no = .noRepository };
        return switch (remoteStatus) {
            .behind, .diverged, .busy => .yes,
            .noRemote => .{ .no = .noRemote },
            .unpublishedBranch => .{ .no = .unpublished },
            .upToDate => .{ .no = .upToDate },
            .ahead => .{ .no = .ahead },
        };
    }

    pub fn canPush(view: ?View, remoteStatus: t.RemoteStatus, open: bool) uim.Holds(t.PushWithheld) {
        if (noneOpen(view, open)) return .{ .no = .noRepository };
        return switch (remoteStatus) {
            .ahead, .unpublishedBranch, .noRemote, .busy => .yes,
            .upToDate => .{ .no = .upToDate },
            .behind => .{ .no = .behind },
            .diverged => .{ .no = .diverged },
        };
    }

    pub fn remoteDiverged(remoteStatus: t.RemoteStatus, open: bool) bool {
        return open and remoteStatus == .diverged;
    }

    pub fn branchUnpublished(remoteStatus: t.RemoteStatus, open: bool) bool {
        return open and remoteStatus == .unpublishedBranch;
    }

    pub fn actsOnLocalBranch(view: View, open: bool) bool {
        return open and view != .RemoteBranchContextMenu;
    }

    /// The default branch can't be deleted. Over the menu of a remote's branch the condition can't
    /// hold, so its function is not called there, and Delete… is absent with no reason.
    pub fn actsOnNonDefaultBranch(
        view: View,
        actsOnDefaultBranch: bool,
        open: bool,
    ) uim.Holds(t.DeleteBranchWithheld) {
        if (noneOpen(view, open)) return .{ .no = .noRepository };
        if (actsOnDefaultBranch or view == .RemoteBranchContextMenu) return .{ .no = .defaultBranch };
        return .yes;
    }

    pub fn branchIsNotDefault(branchIsDefault: bool, open: bool) bool {
        return open and !branchIsDefault;
    }

    /// A branch is selected, by a row's menu or by the history, and it is not the current one.
    pub fn selectedNotCheckedOut(selectedIsCurrent: ?bool, open: bool) bool {
        return open and selectedIsCurrent == false;
    }

    pub fn notShowingOther(showsOther: bool) uim.Holds(t.OtherBranchWithheld) {
        return if (showsOther) .{ .no = .showsOther } else .yes;
    }

    /// Commits of a branch not checked out were dropped into the list or on a commit: a reorder or
    /// a squash would write the current branch, which is not the one they are on (ADR 0215).
    pub fn droppedInOtherBranch(payload: Payload, showsOther: bool) bool {
        if (!showsOther) return false;
        return switch (payload) {
            .CommitDrag => |p| p.dropTarget != .branch,
            else => false,
        };
    }

    pub fn hasChanges(value: bool, open: bool) bool {
        return open and value;
    }

    pub fn operationInProgress(operation: ?t.Operation, open: bool) bool {
        return open and operation != null;
    }

    /// A merge, rebase, cherry-pick, revert or `git am` waits: the conflicts a command left that
    /// is over, such as a stash pop, have nothing to abort, as GitHub Desktop offers none for them
    /// (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
    pub fn canAbort(operation: ?t.Operation, open: bool) bool {
        const waiting = operation orelse return false;
        return open and waiting != .conflictsLeft;
    }

    /// The top view holds a path, of the repository open: one that holds none, or holds it null,
    /// doesn't call it.
    pub fn hasPath(_: []const u8, open: bool) bool {
        return open;
    }

    /// The file of the menu of a changed file has an extension to ignore.
    pub fn pathHasExtension(path: []const u8) bool {
        const named: t.Path = .{ .path = path };
        return named.extension() != null;
    }

    // What fails for the whole history comes first, the commit last: commits moved by the
    // keyboard, then the history of a branch not checked out, then the comparison. The commit is
    // the menu's, or the one the history has selected, which the menu bar's item is given: none
    // while none or several are (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).

    /// A commit is named, and none is moved by the keyboard.
    pub fn oneCommitSelected(sha: ?[]const u8, isMoving: bool) uim.Holds(t.OneCommitWithheld) {
        if (isMoving) return .{ .no = .moving };
        if (sha == null) return .{ .no = .notOne };
        return .yes;
    }

    /// A commit is named, of the history of the current branch.
    pub fn oneCommitOfCurrentSelected(sha: ?[]const u8, showsOther: bool, isMoving: bool) uim.Holds(t.RevertWithheld) {
        if (isMoving) return .{ .no = .moving };
        if (showsOther) return .{ .no = .otherBranch };
        if (sha == null) return .{ .no = .notOne };
        return .yes;
    }

    /// The commits selected can be moved by the keyboard, as `commitReorderable` holds of the
    /// commit of a menu.
    pub fn selectedCommitsReorderable(
        commits: u32,
        rewritable: bool,
        isComparing: bool,
        showsOther: bool,
        isMoving: bool,
    ) uim.Holds(t.ReorderWithheld) {
        if (isMoving) return .{ .no = .moving };
        if (showsOther) return .{ .no = .otherBranch };
        if (isComparing) return .{ .no = .comparing };
        if (commits == 0) return .{ .no = .noneSelected };
        if (!rewritable) return .{ .no = .notRewritable };
        return .yes;
    }

    pub fn branchPublished(value: bool) bool {
        return value;
    }

    /// A remote holds the commit of the view.
    pub fn commitPushed(pushed: bool) bool {
        return pushed;
    }

    /// The top view holds a commit's sha, of the repository open: one that holds none doesn't call
    /// it.
    pub fn hasSha(_: []const u8, open: bool) bool {
        return open;
    }

    /// The menu of a diff's gutter is over a change of the working tree: it names no commit.
    pub fn linesOfWorkingTree(sha: ?[]const u8) bool {
        return sha == null;
    }

    /// A tag points at the commit named.
    pub fn commitHasTag(sha: ?[]const u8, tagged: ?bool, isMoving: bool) uim.Holds(t.TagWithheld) {
        if (isMoving) return .{ .no = .moving };
        if (sha == null) return .{ .no = .notOne };
        if (tagged != true) return .{ .no = .untagged };
        return .yes;
    }

    /// The diff of a file is shown in this view, and lines of its file it doesn't show can be shown
    /// there: in the view that shows it, or in the menu over its text. The stash view expands
    /// nothing (docs/adr/index.md#0102).
    pub fn diffCanExpand(view: View, of: ?t.FileOf, canExpand: bool) bool {
        const shown = of orelse return false;
        if (!canExpand or shown == .stash) return false;
        return view == .DiffTextContextMenu or showsDiffOf(view, shown);
    }

    /// The diff shown was asked for whole, and the lines around its hunks can be hidden again: in
    /// the view that shows it, or in the menu over its text, as `diffCanExpand`.
    pub fn diffExpandedWhole(view: View, of: ?t.FileOf, whole: bool) bool {
        return diffCanExpand(view, of, whole);
    }

    /// The diff of a file is shown in this view, the one of the file's kind.
    pub fn diffShown(view: View, of: ?t.FileOf) bool {
        return showsDiffOf(view, of orelse return false);
    }

    /// The text of the diff of a file is in this view: the view that shows it, or the menu over
    /// its text.
    pub fn diffTextShown(view: View, of: ?t.FileOf) bool {
        const shown = of orelse return false;
        return view == .DiffTextContextMenu or showsDiffOf(view, shown);
    }

    /// Text of the diff of a file is selected, in the view that shows it or the menu over its text.
    pub fn diffTextSelected(view: View, of: ?t.FileOf, selected: bool) bool {
        return selected and diffTextShown(view, of);
    }

    /// The diff of a file of one commit is shown in this view, the history: the menu of its gutter
    /// names that commit
    /// (docs/adr/index.md#0190).
    pub fn diffOfOneCommitShown(view: View, of: ?t.FileOf, oneCommit: bool) bool {
        return oneCommit and of == .commit and showsDiffOf(view, .commit);
    }

    /// The lines of the diff of a change can be picked, and the changes view shows it
    /// (docs/adr/index.md#0112).
    pub fn diffSelectable(view: View, selectable: bool) bool {
        return selectable and view == .ChangesView;
    }

    /// There is something to commit, and no file is conflicted: git commits no index that holds
    /// one (docs/adr/index.md#0107).
    pub fn canCommit(
        isAmending: bool,
        hasIncludedChanges: bool,
        allowEmptyCommit: bool,
        conflictedFiles: u32,
    ) uim.Holds(t.CommitWithheld) {
        if (conflictedFiles != 0) return .{ .no = .conflicted };
        if (!(isAmending or hasIncludedChanges or allowEmptyCommit)) return .{ .no = .nothingIncluded };
        return .yes;
    }

    pub fn canUndoCommit(value: bool) bool {
        return value;
    }

    pub fn amending(value: bool) bool {
        return value;
    }

    pub fn comparing(value: bool) bool {
        return value;
    }

    /// A comparison is shown, and the compared branch has commits to bring into the current one.
    pub fn canMergeCompared(isComparing: bool, compareBehind: bool) uim.Holds(t.MergeComparedWithheld) {
        if (!isComparing) return .{ .no = .notComparing };
        if (!compareBehind) return .{ .no = .nothingBehind };
        return .yes;
    }

    pub fn worktreeRemovable(removable: bool) bool {
        return removable;
    }

    /// The worktree of a row's menu is not the one open: Switch to Worktree is offered (ADR 0225).
    pub fn worktreeNotOpen(open: bool) bool {
        return !open;
    }

    /// The worktree `worktree.select` names is the one open: nothing changes (ADR 0225).
    pub fn worktreeShown(open: ?bool) bool {
        return open == true;
    }

    pub fn historyHasMore(hasMore: bool) bool {
        return hasMore;
    }

    pub fn hasStash(value: bool) bool {
        return value;
    }

    /// The working tree has changes, and HEAD is on a branch with a commit, which alone has a stash
    /// (ADR 0247).
    pub fn changesOnBranch(view: ?View, changes: bool, onBranch: bool, open: bool) uim.Holds(t.StashWithheld) {
        if (noneOpen(view, open)) return .{ .no = .noRepository };
        if (!changes) return .{ .no = .noChanges };
        if (!onBranch) return .{ .no = .notOnBranch };
        return .yes;
    }

    /// HEAD is detached, or on a branch without a commit: no stash is made (ADR 0247).
    pub fn notOnBranch(onBranch: bool) bool {
        return !onBranch;
    }

    /// The switch dialog's choice leaves the changes, and the branch has a stash, which the new one
    /// overwrites (ADR 0247).
    pub fn leavesChangesOverStash(payload: Payload, stash: bool) bool {
        return stash and choseToLeaveChanges(payload);
    }

    /// The top view is the question that stashes the changes before a rewrite (ADR 0247).
    pub fn askedToStash(view: ?View) bool {
        return view == .StashBeforeRebaseDialog;
    }

    /// The conflicted files are those a restore of the stash left, and nothing waits
    /// (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
    pub fn restoreConflicted(operation: ?t.Operation) bool {
        return operation == .conflictsLeft;
    }

    /// The commit named is HEAD, of the history of the current branch: it is amended.
    pub fn commitIsHead(sha: ?[]const u8, head: ?bool, showsOther: bool, isMoving: bool) uim.Holds(t.AmendWithheld) {
        if (isMoving) return .{ .no = .moving };
        if (showsOther) return .{ .no = .otherBranch };
        if (sha == null or head != true) return .{ .no = .notHead };
        return .yes;
    }

    /// No remote holds the commit named, of the history of the current branch: it is reset to.
    pub fn commitNotPushed(
        sha: ?[]const u8,
        pushed: ?bool,
        showsOther: bool,
        isMoving: bool,
    ) uim.Holds(t.ResetWithheld) {
        if (isMoving) return .{ .no = .moving };
        if (showsOther) return .{ .no = .otherBranch };
        if (sha == null) return .{ .no = .notOne };
        if (pushed == true) return .{ .no = .pushed };
        return .yes;
    }

    /// The commit named is not HEAD: it is checked out.
    pub fn commitIsNotHead(sha: ?[]const u8, head: ?bool, isMoving: bool) uim.Holds(t.CheckoutCommitWithheld) {
        if (isMoving) return .{ .no = .moving };
        if (sha == null) return .{ .no = .notOne };
        if (head == true) return .{ .no = .head };
        return .yes;
    }

    /// A merge, rebase, cherry-pick, revert or `git am` waits, and no file is conflicted; a rebase
    /// stopped at an `edit` step, once no file git tracks is changed: an untracked file stays
    /// untracked past the continue
    /// (docs/adr/index.md#0168,
    /// docs/adr/index.md#0185);
    /// a `git am` or a rebase that applies patches, once the patch it stopped at is applied
    /// (docs/adr/index.md#0177,
    /// docs/adr/index.md#0181).
    /// Each way it fails is a reason, which the app core words
    /// (docs/adr/index.md#0178).
    pub fn canContinue(
        operation: ?t.Operation,
        conflictedFiles: u32,
        editing: bool,
        trackedChanges: bool,
        notApplied: bool,
    ) uim.Holds(t.ContinueWithheld) {
        const waiting = operation orelse return .{ .no = .nothingWaits };
        if (waiting == .conflictsLeft) return .{ .no = .conflictsLeft };
        if (conflictedFiles != 0) return .{ .no = .conflicted };
        if (editing and trackedChanges) return .{ .no = .changesAtEditStop };
        if (notApplied) return .{ .no = .patchNotApplied };
        return .yes;
    }

    /// A `git am` or a rebase that applies patches waits at a patch that is not applied: skipping
    /// it is offered.
    pub fn patchNotApplied(notApplied: bool) bool {
        return notApplied;
    }

    /// What waits stopped where something is left to resolve or skip: a file is conflicted, or a
    /// patch is not applied
    /// (docs/adr/index.md#0187).
    pub fn stoppedAtConflict(conflictedFiles: u32, notApplied: bool) bool {
        return conflictedFiles != 0 or notApplied;
    }

    pub fn welcomePending(welcomeCompleted: bool) bool {
        return !welcomeCompleted;
    }

    pub fn welcomeDone(welcomeCompleted: bool) bool {
        return welcomeCompleted;
    }

    pub fn startFailed(failed: bool) bool {
        return failed;
    }

    /// A window has a working tree open.
    pub fn anyRepositoryOpen(open: bool) bool {
        return open;
    }

    /// The repository picked is open in another window.
    pub fn repositoryElsewhere(elsewhere: bool) bool {
        return elsewhere;
    }

    pub fn notMade(made: bool) bool {
        return !made;
    }

    pub fn createsKnown(known: bool) bool {
        return known;
    }

    pub fn repositoryMissing(missing: bool) bool {
        return missing;
    }

    pub fn noRepositoryOpen(open: bool) bool {
        return !open;
    }

    /// GitDesk keeps a repository, open or not.
    pub fn hasRepositories(value: bool) bool {
        return value;
    }

    /// The commit takes a file the filter hides, and asks first
    /// (docs/adr/index.md#0153).
    pub fn commitHidesChangesAndPromptIsOn(hidesIncluded: bool, promptIsOn: bool) bool {
        return hidesIncluded and promptIsOn;
    }

    /// The working tree has changes, and the filter shows some of them.
    pub fn changesShow(changes: bool, hidesEveryFile: bool) bool {
        return changes and !hidesEveryFile;
    }

    pub fn filterHidesEveryFile(value: bool) bool {
        return value;
    }

    pub fn filterOptionOn(value: bool) bool {
        return value;
    }

    pub fn droppedOnCommitList(payload: Payload) bool {
        return (switch (payload) {
            .CommitDrag => |p| p.dropTarget == .commitList,
            else => false,
        });
    }

    pub fn droppedOnCommit(payload: Payload) bool {
        return (switch (payload) {
            .CommitDrag => |p| p.dropTarget == .commit,
            else => false,
        });
    }

    /// The dragged commits were dropped into the list just under one of themselves, onto the one
    /// commit dragged (docs/adr/index.md#0108), or on the row of the branch the history is of
    /// (`history.branch`): the current one in History and in a comparison, where GitHub Desktop
    /// does nothing either (docs/decisions.md, docs/adr/index.md#0215). Nothing moves.
    pub fn droppedOnItself(payload: Payload, listed: ?[]const u8) bool {
        return switch (payload) {
            .CommitDrag => |p| switch (p.dropTarget) {
                .commitList => |place| if (place.sha) |sha| contains(p.shas, sha) else false,
                .commit => |target| for (p.shas) |sha| {
                    if (!eql(sha, target.sha)) break false;
                } else true,
                .branch => |target| if (listed) |branch| eql(target.branch, branch) else false,
            },
            else => false,
        };
    }

    /// A reorder can write the commit of the view again: it is no merge and none comes after it up
    /// to HEAD. Commits are moved by the keyboard in the history, and not in a comparison, whose
    /// list is not the history the place moves in
    /// (docs/adr/index.md#0184),
    /// nor in the history of a branch not checked out (ADR 0215).
    pub fn commitReorderable(rewritable: bool, isComparing: bool, showsOther: bool) bool {
        return !isComparing and !showsOther and rewritable;
    }

    pub fn moving(value: bool) bool {
        return value;
    }

    pub fn notMoving(value: bool) bool {
        return !value;
    }

    pub fn placeCanGoUp(value: bool) bool {
        return value;
    }

    pub fn placeCanGoDown(value: bool) bool {
        return value;
    }

    pub fn placeByMoved(value: bool) bool {
        return value;
    }

    /// The comparison's button rebases, and the working tree has changes on a branch, which can
    /// stash them
    /// (docs/adr/index.md#0210, ADR 0247).
    pub fn rebasesOverChanges(strategy: t.MergeStrategy, changes: bool, onBranch: bool) bool {
        return strategy == .rebase and changes and onBranch;
    }

    /// The dialog that stashes the changes first was opened for a reorder.
    pub fn stashesForReorder(stashFor: t.StashFor) bool {
        return stashFor == .reorder;
    }

    /// The dialog that stashes the changes first was opened for a squash.
    pub fn stashesForSquash(stashFor: t.StashFor) bool {
        return stashFor == .squash;
    }

    /// The dialog that stashes the changes was opened for a rebase, onto a base or the compared branch.
    pub fn stashesForRebase(stashFor: t.StashFor) bool {
        return stashFor == .rebase or stashFor == .rebaseOntoCompared;
    }

    /// The dialog that stashes the changes was opened for a pull: one that rebases, or one whose
    /// merge they are in the way of.
    pub fn stashesForPull(stashFor: t.StashFor) bool {
        return stashFor == .pull or stashFor == .pullMerge;
    }

    /// A pull of the current branch rebases it, which git refuses over changes, and the working
    /// tree has changes on a branch with a commit, which alone has a stash
    /// (docs/adr/index.md#0210, ADR 0247).
    pub fn pullRebasesOverChanges(rebases: bool, changes: bool, onBranch: bool) bool {
        return rebases and changes and onBranch;
    }

    /// The dialog that stashes the changes was opened for a switch that leaves them (ADR 0247).
    pub fn stashesForCheckout(stashFor: t.StashFor) bool {
        return stashFor == .checkout;
    }

    pub fn remoteAhead(remoteStatus: t.RemoteStatus) bool {
        return remoteStatus == .ahead;
    }

    pub fn noChanges(changes: bool) bool {
        return !changes;
    }

    pub fn asksOnBranchSwitch(behavior: t.BranchSwitchBehavior) bool {
        return behavior == .ask;
    }

    pub fn bringsChangesOnBranchSwitch(behavior: t.BranchSwitchBehavior) bool {
        return behavior == .bring;
    }

    pub fn choseToLeaveChanges(payload: Payload) bool {
        return (switch (payload) {
            .SwitchBranchChoice => |p| p.changes == .leave,
            else => false,
        });
    }

    pub fn promptsDiscardingChanges(value: bool) bool {
        return value;
    }

    pub fn promptsDiscardingStash(value: bool) bool {
        return value;
    }

    pub fn promptsCheckingOutCommit(value: bool) bool {
        return value;
    }

    pub fn promptsForcePushing(value: bool) bool {
        return value;
    }

    pub fn promptsUndoCommit(value: bool) bool {
        return value;
    }

    pub fn promptsRemovingWorktrees(value: bool) bool {
        return value;
    }

    pub fn promptsRemovingRepositories(value: bool) bool {
        return value;
    }

    pub fn hasRemoteAndRemoteIdle(hasRemote: bool, remoteStatus: t.RemoteStatus) bool {
        return hasRemote and remoteStatus != .busy;
    }

    pub fn repositoryOpen(open: bool) bool {
        return open;
    }

    /// A failure of a command of git in the working tree: git failed or stopped at conflicts, its
    /// index is locked, its remote failed, or changes are in the way of a pull. Git that can't be
    /// started, a repository that is gone, and the platform's failures are not.
    pub fn failedInGit(err: ?M.ErrorInfo, open: bool) bool {
        const failed = err orelse return false;
        return open and switch (failed.name) {
            .@"Git.Failed",
            .@"Git.MergeConflict",
            .@"Repository.Locked",
            .@"Remote.Failed",
            .@"Pull.ChangesInTheWay",
            => true,
            else => false,
        };
    }

    pub fn openRepositoryHasAlias(aliases: t.KnownAliases, open: bool) bool {
        return open and aliases.openHasOne();
    }

    pub fn statusUnread(unread: bool) bool {
        return unread;
    }

    // What the shell can do (ADR 0175). An action whose effect needs a case the shell can't is
    // absent, with no reason: it is not withheld, and no model shows it.

    /// The shell chooses a program, and a repository is open to open with it.
    pub fn shellChoosesProgram(can: bool, open: bool) bool {
        return can and open;
    }
};

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn contains(list: []const []const u8, wanted: []const u8) bool {
    for (list) |item| if (eql(item, wanted)) return true;
    return false;
}

/// The area a payload of `area.select` names; null for another payload.
fn areaOf(payload: Payload) ?t.Area {
    return switch (payload) {
        .AreaChoice => |choice| choice.area,
        else => null,
    };
}

/// Whether `view` shows the repository open in its window: a main view of it, or a menu or a
/// popover over one. Of the views that accept the global actions, the list of repositories alone
/// shows over the blank slate too, with none open (test/gitdesk_invariants.zig). Each requires a
/// repository open (`of_repository`, `over_repository`), the stash by its stash.
pub fn showsRepository(view: View) bool {
    return switch (view) {
        .ChangesView,
        .HistoryView,
        .StashView,
        .RemoteActionMenu,
        .BranchContextMenu,
        .RemoteBranchContextMenu,
        .WorktreeContextMenu,
        .ChangedFileContextMenu,
        .CommittedFileContextMenu,
        .DiffGutterContextMenu,
        .DiffTextContextMenu,
        .CommitContextMenu,
        .ChangesFilterPopover,
        .DiffSettingsPopover,
        => true,
        else => false,
    };
}

/// Whether `view` is the main view that shows the diff of a file of the kind `of`.
pub fn showsDiffOf(view: View, of: t.FileOf) bool {
    return switch (of) {
        .working => view == .ChangesView,
        .commit => view == .HistoryView,
        .stash => view == .StashView,
    };
}
