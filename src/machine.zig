//! GitDesk's UI machine: its views, the actions each accepts, and the routes
//! and operations between them (uim's docs/ui-machine-format.md). The views and
//! the operations of each area are in a file of its own, in machine/views/ and
//! machine/operations/, the functions of the conditions in
//! machine/conditions.zig and what a call keeps in machine/kept.zig, each a
//! function of `M` the library hands it. The names are those of
//! docs/ux/ui-catalog.md, and the types of the values are in types.zig. `M` is
//! the machine as the core runs it.

const uim = @import("uim");
pub const types = @import("types.zig");
pub const texts = @import("texts.zig");
pub const shipped = @import("shipped.zig");
const t = types;

/// The views and the operations of the machine, each area in a file of its own, which `machine`
/// puts together: the order of the areas there, and within each, is the order of their ids on
/// the C ABI.
const views = struct {
    const start = @import("machine/views/start.zig").views;
    const main = @import("machine/views/main.zig").views;
    const menus = @import("machine/views/menus.zig").views;
    const repositories = @import("machine/views/repositories.zig").views;
    const questions = @import("machine/views/questions.zig").views;
    const dialogs = @import("machine/views/dialogs.zig").views;
    const windows = @import("machine/views/windows.zig").views;
    const confirmations = @import("machine/views/confirmations.zig").views;
};
const operations = struct {
    const app = @import("machine/operations/app.zig").operations;
    const repositories = @import("machine/operations/repositories.zig").operations;
    const remote = @import("machine/operations/remote.zig").operations;
    const branches = @import("machine/operations/branches.zig").operations;
    const conflicts = @import("machine/operations/conflicts.zig").operations;
    const display = @import("machine/operations/display.zig").operations;
    const changes = @import("machine/operations/changes.zig").operations;
    const history = @import("machine/operations/history.zig").operations;
    const files = @import("machine/operations/files.zig").operations;
};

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
    // The deepest stack a window can hold, which the library lists: the changes with seven dialogs
    // over them, the question a pull that merges asks once it fetched among them, which opens over
    // whatever is shown, and the error of a read of the status the app's return asked for over the
    // dialog on top (docs/adr/0240-a-windows-stack-of-views-has-a-bound-the-machine-declares.md).
    .max_depth = 8,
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
        // A request from outside GitDesk: the URL the command line tool sends, or a folder the Dock
        // or `open` hands the app. The window of the repository it finds comes to the front or
        // opens, and shows what it asks for
        // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        .{ .name = .@"app.openRequest", .do = .to(.@"Op.OpenFromOutside"), .payload = t.OutsideRequest },
        .{ .name = .@"app.openFolder", .do = .to(.@"Op.OpenFromOutside"), .payload = t.Path },
    },
    // Every quit saves the windows open first, beside whatever runs, the start among it.
    .at_quit = .@"Op.SaveWindows",
    // The saved state: every effect that reads or writes it takes its turn for its step, and the
    // executors hold no lock (docs/adr/0235-what-gitdesk-saves-on-disk.md).
    .turns = &.{.SavedState},
    // What the app core states is sometimes so, which some seed or journey must reach: a call
    // refused at its turn or between its commands by what changed while it waited, one whose
    // working tree closed before its reads, the branch shown read again after a call, and a
    // history loaded past its first page.
    .sometimes = &.{
        .refused_at_its_turn,
        .refused_between_commands,
        .dropped_after_its_status,
        .branch_read_again,
        .history_past_its_first_page,
    },
    // What always holds of a window's state, which the trial of a view's actions reads and the
    // simulation holds (docs/adr/0284-a-machine-says-how-values-of-its-state-go-together.md): a
    // stash is only there while HEAD is on a branch with a commit (ADR 0247), and a file the
    // status lists as changed is a change of the repository.
    .relations = &.{ .{ .always = .stashOnBranch }, .{ .always = .changedFileIsChange } },
    // `Git.Failed`: a command of git failed. A failure whose cause lasts, which the executors find
    // by what is there and the app core words
    // (docs/adr/index.md#0165): `Git.Missing`, the
    // program the settings name can't be started; `Repository.Locked`, a command failed and the
    // git folder holds `index.lock`; `Repository.Missing`, the folder of the working tree is not
    // there or holds no repository; `Remote.Failed`, a command that talks to a remote failed;
    // `Lfs.Missing`, the working tree stores files with Git LFS, or a command of Git LFS was asked
    // for, and the search path git runs with holds no `git-lfs`. What
    // a shell fails an effect of the platform with (ADR 0065), which the app core words:
    // `Shell.Unsupported`, the shell doesn't run the effect; `Path.Missing`, what it is to open or
    // show is not there; `Shell.Refused`, the platform was asked and didn't do it;
    // `Program.Missing`, the editor or the terminal a request names is not there
    // (docs/adr/index.md#0207). `Issue.Changed`: an edit of an issue's description failed, as it
    // was edited since it was read (docs/adr/0286-issues-are-an-area-of-the-window.md). An edit of
    // the workflow states is refused, and writes nothing: `Issue.WorkflowStateInvalid`, a name is
    // not one, or the list names none; `Issue.WorkflowStateRepeated`, two are the same;
    // `Issue.NoWorkTree`, the repository has no working tree, whose `.gitissuez` holds them;
    // `Issue.WorkflowStatesOverridden`, git's config sets them, which overrides the file.
    .other_errors = &.{
        .@"Git.Failed",
        .@"Git.Missing",
        .@"Repository.Locked",
        .@"Repository.Missing",
        .@"Remote.Failed",
        .@"Lfs.Missing",
        .@"Shell.Unsupported",
        .@"Path.Missing",
        .@"Shell.Refused",
        .@"Program.Missing",
        .@"Issue.Changed",
        .@"Issue.WorkflowStateInvalid",
        .@"Issue.WorkflowStateRepeated",
        .@"Issue.NoWorkTree",
        .@"Issue.WorkflowStatesOverridden",
    },
    // Only the app core raises these. `Form.Invalid`: a submitted form is not valid;
    // `Input.Invalid`: a payload holds what its type can't rule out; `Result.Invalid`: a
    // result does; `Git.MergeConflict`: a step failed, and the status it left has conflicts, or a
    // patch that is not applied (ADR 0177);
    // `Git.TooOld`: the git the settings name is older than the oldest GitDesk runs with
    // (docs/adr/index.md#0162); `Pull.ChangesInTheWay`: a pull fetched, and merged nothing, as
    // changes of the working tree are in the way of its merge (`t.RemoteEnd.inTheWay`);
    // `Revert.ChangesInTheWay`: git refused a revert over changes in its way (`t.PickEnd.inTheWay`).
    .core_errors = &.{
        .@"Form.Invalid",
        .@"Input.Invalid",
        .@"Result.Invalid",
        .@"Git.MergeConflict",
        .@"Git.TooOld",
        .@"Pull.ChangesInTheWay",
        .@"Revert.ChangesInTheWay",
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
        .{ .name = .commitIsMerge, .of = .param(.sha), .type = bool },
        .{ .name = .commitRewritable, .of = .param(.sha), .type = bool },
        // A reorder or a squash of the commits a drag dropped writes again a commit the upstream
        // holds, by the oldest of them or the commit the drop names, or it can't be told
        // (docs/decisions.md).
        .{ .name = .commitsRewriteUpstream, .of = .param(.shas), .type = bool },
        .{ .name = .dropRewritesUpstream, .of = .param(.dropTarget), .type = bool },
        // An edit of the commit's message writes again a commit a remote holds: HEAD as an amend
        // tells it, an older commit as a reorder of it does.
        .{ .name = .messageEditRewritesPushed, .of = .param(.sha), .type = bool },
        .{ .name = .worktreeRemovable, .of = .param(.worktree), .type = bool },
        // The worktree is the one open (docs/adr/index.md#0225).
        .{ .name = .worktreeIsOpen, .of = .param(.worktree), .type = bool },
        // The submodule is one the status of the working tree open lists as initialized: its folder
        // holds a repository (docs/decisions.md).
        .{ .name = .submoduleIsInitialized, .of = .param(.submodule), .type = bool },
        // The local branch is pinned to the top of the sidebar of the repository open (ADR 0293).
        .{ .name = .branchIsPinned, .of = .param(.branch), .type = bool },
        // The repository is open in another window than the one the route is reached in.
        .{ .name = .repositoryElsewhere, .of = .param(.repository), .type = bool },
        // The file a menu is of is one its list shows: a change of the working tree, or a file of
        // the commits selected that the history lists.
        .{ .name = .pathIsChanged, .of = .param(.path), .type = bool },
        .{ .name = .pathIsOfCommits, .of = .param(.path), .type = bool },
        // The commit of a menu is one the history lists, of the branch shown or of the tab of the
        // comparison shown.
        .{ .name = .commitIsListed, .of = .param(.sha), .type = bool },
        // The commit of an entry's menu is of an entry the reflog read holds.
        .{ .name = .reflogHolds, .of = .param(.sha), .type = bool },
        // The file of a menu of the area Files is one of the tree it read.
        .{ .name = .treeHolds, .of = .param(.path), .type = bool },
        // The rows of the menu of a diff's gutter are of the diff shown: of its file, of the one
        // commit selected where the menu names one, and up to a row the diff has.
        .{ .name = .diffIsOfPath, .of = .param(.path), .type = bool },
        .{ .name = .diffIsOfCommit, .of = .param(.sha), .type = bool },
        .{ .name = .diffHasRow, .of = .param(.to), .type = bool },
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
        // The Issues and the Reflog are areas while View shows them in the sidebar, and the group
        // Milestones is listed while it shows both it and the Issues (docs/decisions.md).
        .{ .name = .areaIsIssues, .reads = &.{ .payload, .state(.@"settings.showIssues") } },
        .{ .name = .areaIsReflog, .reads = &.{ .payload, .state(.@"settings.showReflog") } },
        .{ .name = .issuesShown, .reads = &.{ .window(.repositoryOpen), .state(.@"settings.showIssues") } },
        .{ .name = .milestonesShown, .reads = &.{
            .window(.repositoryOpen),
            .state(.@"settings.showIssues"),
            .state(.@"settings.showMilestones"),
        } },
        .{ .name = .reflogShown, .reads = &.{ .window(.repositoryOpen), .state(.@"settings.showReflog") } },
        .{ .name = .areaIsFiles, .reads = &.{.payload} },
        // A condition of an action whose control is drawn dimmed while it is not offered names
        // the reasons it fails for, which the control's help says; `needs_no_reason` in
        // test/gitdesk_machine_test.zig says why each other one needs none
        // (docs/adr/0230-the-ui-machine-and-its-format.md). The remote's actions and those of the
        // current branch read what HEAD is on (`repo.tip`), and whether a rebase waits, which leaves
        // it detached.
        .{ .name = .canUseRemote, .reads = &.{
            .view,
            .window(.@"repo.remoteStatus"),
            .window(.@"repo.tip"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        }, .why = t.RemoteActionWithheld },
        .{
            .name = .canFetch,
            .reads = &.{ .view, .window(.@"repo.remoteStatus"), .window(.repositoryOpen) },
            .why = t.FetchWithheld,
        },
        .{ .name = .canPull, .reads = &.{
            .view,
            .window(.@"repo.remoteStatus"),
            .window(.@"repo.tip"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        }, .why = t.PullWithheld },
        .{ .name = .canPush, .reads = &.{
            .view,
            .window(.@"repo.remoteStatus"),
            .window(.@"repo.tip"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        }, .why = t.PushWithheld },
        .{ .name = .tipUnborn, .reads = &.{.window(.@"repo.tip")} },
        .{ .name = .remoteDiverged, .reads = &.{ .window(.@"repo.remoteStatus"), .window(.repositoryOpen) } },
        .{ .name = .branchUnpublished, .reads = &.{ .window(.@"repo.remoteStatus"), .window(.repositoryOpen) } },
        // What takes a local branch, the one of a row's menu, else the current one, is not offered
        // over a remote's branch's menu, whose branch is the remote's name of it.
        .{ .name = .actsOnLocalBranch, .reads = &.{ .view, .window(.repositoryOpen) } },
        .{ .name = .canCreateBranch, .reads = &.{
            .view,
            .window(.@"repo.tip"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        }, .why = t.CreateBranchWithheld },
        .{ .name = .canRenameBranch, .reads = &.{
            .view,
            .window(.@"repo.actsOnDefaultBranch"),
            .window(.@"repo.branchPublished"),
            .window(.@"repo.tip"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        }, .why = t.RenameBranchWithheld },
        .{ .name = .canDeleteBranch, .reads = &.{
            .view,
            .window(.@"repo.actsOnDefaultBranch"),
            .window(.@"repo.tip"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        }, .why = t.DeleteBranchWithheld },
        .{ .name = .onBranchWithCommit, .reads = &.{
            .view,
            .window(.@"repo.tip"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        }, .why = t.MergeWithheld },
        // Nothing waits beside a rebase, as git refuses one or drops what waits (docs/decisions.md).
        .{ .name = .canRebaseBranch, .reads = &.{
            .view,
            .window(.@"repo.tip"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        }, .why = t.MergeWithheld },
        .{ .name = .branchIsNotDefault, .reads = &.{
            .window(.@"repo.branchIsDefault"),
            .window(.@"repo.tip"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        } },
        // The branch of a row's menu, else the one the history shows, is there and not checked out
        // (docs/adr/index.md#0215).
        .{ .name = .selectedNotCheckedOut, .reads = &.{
            .window(.@"repo.selectedIsCurrent"),
            .window(.repositoryOpen),
        } },
        // The history shows no branch that is not checked out, and the repository has another
        // branch: the comparison is offered (ADR 0215).
        .{
            .name = .canCompareBranch,
            .reads = &.{ .window(.@"history.showsOther"), .window(.@"history.hasOtherBranch") },
            .why = t.CompareWithheld,
        },
        // The history is on top and offers the comparison: Compare to Branch opens its list.
        .{
            .name = .historyComparable,
            .reads = &.{ .view, .window(.@"history.showsOther"), .window(.@"history.hasOtherBranch") },
        },
        .{ .name = .droppedInOtherBranch, .reads = &.{ .payload, .window(.@"history.showsOther") } },
        .{ .name = .hasChanges, .reads = &.{ .window(.@"repo.hasChanges"), .window(.repositoryOpen) } },
        .{ .name = .operationInProgress, .reads = &.{ .window(.@"repo.operation"), .window(.repositoryOpen) } },
        .{ .name = .canAbort, .reads = &.{ .window(.@"repo.operation"), .window(.repositoryOpen) } },
        // The file of the menu, or the file the menu bar's item is given: the changed file
        // selected in the changes, the file of a commit in the history
        // (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
        .{ .name = .hasPath, .reads = &.{ .param(.path), .window(.repositoryOpen) } },
        // That file, and a diff tool the settings name; the merge tool they name, which opens a
        // conflicted file (docs/decisions.md).
        .{ .name = .fileForDiffTool, .reads = &.{
            .view,
            .param(.path),
            .window(.repositoryOpen),
            .window(.@"selection.diffOf"),
            .state(.@"settings.diffTool"),
        } },
        .{ .name = .mergeToolChosen, .reads = &.{.state(.@"settings.mergeTool")} },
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
            .window(.@"repo.operation"),
        }, .why = t.RevertWithheld },
        // A cherry-pick, a reorder and a squash start while nothing waits (docs/decisions.md).
        .{ .name = .canCherryPick, .reads = &.{
            .param(.sha),
            .window(.@"history.moving"),
            .window(.@"repo.operation"),
        }, .why = t.CherryPickWithheld },
        // Reorder acts on the commits the history has selected, several of them.
        .{ .name = .selectedCommitsReorderable, .reads = &.{
            .window(.@"selection.commits"),
            .window(.@"selection.commitsRewritable"),
            .window(.@"history.comparing"),
            .window(.@"history.searching"),
            .window(.@"history.ofFile"),
            .window(.@"history.byAuthor"),
            .window(.@"history.showsOther"),
            .window(.@"history.moving"),
            .window(.@"repo.operation"),
        }, .why = t.ReorderWithheld },
        // A rewrite warns of the force push it requires where it writes again a commit the
        // upstream holds, as GitHub Desktop's `warnAboutRemoteCommits` asks (docs/decisions.md).
        .{ .name = .rebaseWarnsOfForcePush, .reads = &.{
            .window(.@"repo.rebaseRewritesUpstream"),
            .state(.@"settings.prompts.forcePushing"),
        } },
        .{ .name = .compareRebaseWarnsOfForcePush, .reads = &.{
            .window(.@"history.mergeStrategy"),
            .window(.@"history.compareRebaseRewritesUpstream"),
            .state(.@"settings.prompts.forcePushing"),
        } },
        // A reorder or a squash: of the commits a drag dropped, else of those moved by the keyboard.
        .{ .name = .rewriteWarnsOfForcePush, .reads = &.{
            .projection(.commitsRewriteUpstream),
            .projection(.dropRewritesUpstream),
            .window(.@"history.moveRewritesUpstream"),
            .state(.@"settings.prompts.forcePushing"),
        } },
        // Edit Commit Message… is offered where a reorder of the one commit named is, as Tower
        // offers it on the branch checked out (docs/decisions.md); it warns of the force push as
        // an amend does for HEAD and a reorder for an older commit, and an older one over changes
        // asks to stash them first, as a reorder does. HEAD's message is amended over them.
        .{ .name = .canEditMessage, .reads = &.{
            .param(.sha),
            .projection(.commitRewritable),
            .window(.@"history.comparing"),
            .window(.@"history.searching"),
            .window(.@"history.ofFile"),
            .window(.@"history.byAuthor"),
            .window(.@"history.showsOther"),
            .window(.@"history.moving"),
            .window(.@"repo.operation"),
        }, .why = t.EditMessageWithheld },
        // Create Fixup Commit and Create Squash Commit: a commit of the changes that an autosquash
        // folds into the commit named, as Tower makes one; Autosquash folds in those of the
        // current branch, as Tower offers it in the history (docs/decisions.md).
        .{ .name = .canCommitFixup, .reads = &.{
            .param(.sha),
            .projection(.commitRewritable),
            .window(.@"history.showsOther"),
            .window(.@"history.moving"),
            .window(.@"repo.operation"),
            .window(.@"repo.amending"),
            .window(.@"repo.hasIncludedChanges"),
            .window(.@"repo.allowEmptyCommit"),
        }, .why = t.FixupWithheld },
        .{ .name = .canAutosquash, .reads = &.{
            .window(.@"history.autosquash"),
            .window(.@"history.showsOther"),
            .window(.@"history.moving"),
            .window(.@"repo.operation"),
        }, .why = t.AutosquashWithheld },
        .{ .name = .autosquashWarnsOfForcePush, .reads = &.{
            .window(.@"history.autosquashRewritesUpstream"),
            .state(.@"settings.prompts.forcePushing"),
        } },
        // Restack: the branch of a branch's menu, else the current one, and those under it onto
        // their parents, where one of them is not on its parent's tip; it warns of the force push
        // as a rebase does (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
        .{ .name = .canRestack, .reads = &.{
            .view,
            .window(.@"repo.restack"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        }, .why = t.RestackWithheld },
        .{ .name = .restackWarnsOfForcePush, .reads = &.{
            .window(.@"repo.restackRewritesUpstream"),
            .state(.@"settings.prompts.forcePushing"),
        } },
        // Branch › Git-Flow: Set Up while the repository is not set up for git-flow, Edit and the
        // Starts once it is (docs/adr/0300-branches-follow-a-workflow.md).
        .{ .name = .canSetUpGitFlow, .reads = &.{
            .window(.@"repo.gitFlowSetUp"),
            .window(.@"repo.tip"),
            .window(.repositoryOpen),
        } },
        .{ .name = .gitFlowSetUp, .reads = &.{ .window(.@"repo.gitFlowSetUp"), .window(.repositoryOpen) } },
        .{ .name = .canStartGitFlowBranch, .reads = &.{
            .window(.@"repo.gitFlowSetUp"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        } },
        // Finish, of a branch's menu and Branch › Git-Flow: the branch of the menu, else the one
        // checked out, where its name has a prefix of git-flow's.
        .{ .name = .canFinishGitFlowBranch, .reads = &.{
            .window(.@"repo.gitFlowKind"),
            .window(.@"repo.operation"),
            .window(.repositoryOpen),
        } },
        .{ .name = .editWarnsOfForcePush, .reads = &.{
            .projection(.messageEditRewritesPushed),
            .state(.@"settings.prompts.forcePushing"),
        } },
        .{ .name = .editsOlderOverChanges, .reads = &.{
            .projection(.commitIsHead),
            .view,
            .window(.@"repo.hasChanges"),
            .window(.@"repo.conflicted"),
            .window(.@"repo.operation"),
            .window(.@"repo.tip"),
            .window(.repositoryOpen),
        } },
        .{ .name = .editsHeadMessage, .reads = &.{ .param(.stashFor), .projection(.commitIsHead) } },
        // An amend of HEAD, which a remote holds, as GitHub Desktop tells a commit that is not
        // local: the upstream holds it, or without one a remote's branch does.
        .{ .name = .amendWarnsOfForcePush, .reads = &.{
            .window(.@"repo.amendRewritesPushed"),
            .state(.@"settings.prompts.forcePushing"),
        } },
        // A commit's conditions read the commit its view names (ADR 0166), by the projections of it.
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
        .{ .name = .imagesCompared, .reads = &.{
            .view,
            .window(.@"selection.diffOf"),
            .window(.@"selection.imagesCompared"),
        } },
        .{ .name = .canCommit, .reads = &.{
            .window(.@"repo.amending"),
            .window(.@"repo.hasIncludedChanges"),
            .window(.@"repo.allowEmptyCommit"),
            .window(.@"repo.unresolved"),
        }, .why = t.CommitWithheld },
        .{ .name = .canUndoCommit, .reads = &.{.window(.@"repo.canUndoCommit")} },
        .{ .name = .amending, .reads = &.{.window(.@"repo.amending")} },
        .{ .name = .comparing, .reads = &.{.window(.@"history.comparing")} },
        .{ .name = .canMergeCompared, .reads = &.{
            .window(.@"history.comparing"),
            .window(.@"history.compareBehind"),
            .window(.@"history.compareUnrelated"),
            .window(.@"history.mergeStrategy"),
            .window(.@"repo.operation"),
        }, .why = t.MergeComparedWithheld },
        .{ .name = .worktreeRemovable, .reads = &.{.projection(.worktreeRemovable)} },
        // The worktree of a row's menu is not the one open; the one `worktree.select` names is (ADR 0225).
        .{ .name = .worktreeNotOpen, .reads = &.{.projection(.worktreeIsOpen)} },
        .{ .name = .worktreeShown, .reads = &.{.projection(.worktreeIsOpen)} },
        // The submodule of a row or its menu is initialized: it opens in a window of its own.
        .{ .name = .submoduleInitialized, .reads = &.{.projection(.submoduleIsInitialized)} },
        // The branch of a row's menu is pinned, or not: Unpin or Pin is offered (ADR 0293).
        .{ .name = .branchPinned, .reads = &.{.projection(.branchIsPinned)} },
        .{ .name = .branchNotPinned, .reads = &.{.projection(.branchIsPinned)} },
        // The menu of a file is of a row its list shows, in a repository that is open: a click on
        // a row that is gone opens none, and the menu closes as its row goes.
        .{ .name = .changedFileListed, .reads = &.{ .window(.repositoryOpen), .projection(.pathIsChanged) } },
        .{ .name = .commitFileListed, .reads = &.{ .window(.repositoryOpen), .projection(.pathIsOfCommits) } },
        .{ .name = .treeFileListed, .reads = &.{ .window(.repositoryOpen), .projection(.treeHolds) } },
        .{ .name = .showsFilesAtCommit, .reads = &.{.window(.filesAtCommit)} },
        // The menu of a commit is of one the history lists, and that of a diff's gutter of rows of
        // the diff shown, as the menu of a file is of its row.
        .{ .name = .commitListed, .reads = &.{ .window(.repositoryOpen), .projection(.commitIsListed) } },
        .{ .name = .entryListed, .reads = &.{ .window(.repositoryOpen), .projection(.reflogHolds) } },
        // HEAD is reset to an entry of the reflog while nothing waits, as git refuses a reset
        // --keep in the middle of one.
        .{ .name = .nothingWaits, .reads = &.{ .window(.@"repo.operation"), .window(.repositoryOpen) } },
        // The items of an entry's menu in the menu bar: an entry is selected, and for a reset
        // nothing waits, as the menu offers them (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
        .{ .name = .entrySelected, .reads = &.{.param(.sha)}, .why = t.EntryWithheld },
        .{ .name = .canResetToEntry, .reads = &.{
            .param(.sha),
            .window(.@"repo.operation"),
        }, .why = t.ResetToEntryWithheld },
        .{ .name = .gutterRowsShown, .reads = &.{
            .window(.repositoryOpen),
            .window(.@"selection.diffOf"),
            .projection(.diffIsOfPath),
            .projection(.diffIsOfCommit),
            .projection(.diffHasRow),
        } },
        .{ .name = .historyHasMore, .reads = &.{.window(.@"history.hasMore")} },
        .{ .name = .canSearchHistory, .reads = &.{ .window(.@"history.comparing"), .window(.@"history.moving") } },
        // The history lists the commits that changed a file: Show All Commits ends it.
        .{ .name = .showsFileHistory, .reads = &.{.window(.@"history.ofFile")} },
        // The history lists the commits of one person: Show Everyone's Commits ends it.
        .{ .name = .showsAuthorHistory, .reads = &.{.window(.@"history.byAuthor")} },
        // The description of the commit the history shows, and its button.
        .{ .name = .descriptionShown, .reads = &.{.window(.@"selection.descriptionShown")} },
        .{ .name = .descriptionToggles, .reads = &.{.window(.@"selection.descriptionToggles")} },
        .{ .name = .hasStash, .reads = &.{.window(.@"repo.hasStash")} },
        // The review of the branches has a branch picked (docs/decisions.md).
        .{ .name = .reviewHasPicks, .reads = &.{.window(.@"repo.reviewPicked")} },
        // Close Issue and Reopen Issue, of the issue selected: git-native-issuez closes none with
        // an open sub-issue, and opens none under a closed one
        // (docs/adr/0286-issues-are-an-area-of-the-window.md).
        .{
            .name = .canCloseIssue,
            .reads = &.{ .window(.@"issues.selected"), .window(.@"issues.openSubIssues") },
            .why = t.CloseIssueWithheld,
        },
        .{
            .name = .canReopenIssue,
            .reads = &.{ .window(.@"issues.selected"), .window(.@"issues.closedAbove") },
            .why = t.ReopenIssueWithheld,
        },
        // Sync Issues talks to the remote, as Fetch does.
        .{ .name = .canSyncIssues, .reads = &.{.window(.@"repo.remoteStatus")}, .why = t.SyncIssuesWithheld },
        // Edit Columns writes the workflow states to `.gitissuez`: not where git's config sets
        // them, which overrides the file, as git-native-issuez's setup edits them not there.
        .{
            .name = .canEditColumns,
            .reads = &.{.window(.@"issues.workflowSource")},
            .why = t.EditColumnsWithheld,
        },
        // How values of a window's state go together, named in `relations`.
        .{ .name = .stashOnBranch, .reads = &.{ .window(.@"repo.hasStash"), .window(.@"repo.tip") } },
        .{ .name = .changedFileIsChange, .reads = &.{ .projection(.pathIsChanged), .window(.@"repo.hasChanges") } },
        // Only a branch with a commit has a stash: changes are stashed there alone, and a switch
        // from a detached HEAD brings them along (ADR 0247). Conflicted files are stashed by no
        // route, nor while an operation waits.
        .{ .name = .changesOnBranch, .reads = &.{
            .view,
            .window(.@"repo.hasChanges"),
            .window(.@"repo.conflicted"),
            .window(.@"repo.operation"),
            .window(.@"repo.tip"),
            .window(.repositoryOpen),
        }, .why = t.StashWithheld },
        // Stash File: a changed file is named, the one its menu is of or the one selected, and the
        // changes can be stashed, as `changesOnBranch` holds (docs/decisions.md).
        .{ .name = .fileStashable, .reads = &.{
            .param(.stashPath),
            .view,
            .window(.@"repo.hasChanges"),
            .window(.@"repo.conflicted"),
            .window(.@"repo.operation"),
            .window(.@"repo.tip"),
            .window(.repositoryOpen),
        } },
        // Create Patch…: changes are included, as a commit would take them, none is conflicted and
        // nothing waits; Apply Patch…: none is conflicted and nothing waits (docs/decisions.md).
        .{ .name = .changesPatchable, .reads = &.{
            .view,
            .window(.repositoryOpen),
            .window(.@"repo.hasIncludedChanges"),
            .window(.@"repo.conflicted"),
            .window(.@"repo.operation"),
        }, .why = t.ChangesPatchWithheld },
        .{ .name = .patchApplicable, .reads = &.{
            .view,
            .window(.repositoryOpen),
            .window(.@"repo.conflicted"),
            .window(.@"repo.operation"),
        }, .why = t.ApplyPatchWithheld },
        // Stash Checked Files: as `changesOnBranch`, and some boxes of the changed files are
        // checked, not all (docs/decisions.md).
        .{ .name = .checkedStashable, .reads = &.{
            .view,
            .window(.@"repo.hasChanges"),
            .window(.@"repo.conflicted"),
            .window(.@"repo.operation"),
            .window(.@"repo.tip"),
            .window(.repositoryOpen),
            .window(.@"repo.hasIncludedChanges"),
            .window(.@"repo.hasExcludedChanges"),
        }, .why = t.StashCheckedWithheld },
        .{ .name = .notOnBranch, .reads = &.{.window(.@"repo.tip")} },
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
        // git writes no patch of a merge.
        .{ .name = .commitNotMerge, .reads = &.{
            .param(.sha),
            .projection(.commitIsMerge),
            .window(.@"history.moving"),
        }, .why = t.PatchWithheld },
        .{ .name = .commitIsNotHead, .reads = &.{
            .param(.sha),
            .projection(.commitIsHead),
            .window(.@"history.moving"),
        }, .why = t.CheckoutCommitWithheld },
        .{ .name = .canContinue, .reads = &.{
            .window(.@"repo.operation"),
            .window(.@"repo.unresolved"),
            .window(.@"repo.editing"),
            .window(.@"repo.hasTrackedChanges"),
            .window(.@"repo.patchNotApplied"),
        }, .why = t.ContinueWithheld },
        .{ .name = .patchNotApplied, .reads = &.{.window(.@"repo.patchNotApplied")} },
        .{ .name = .stoppedAtConflict, .reads = &.{
            .window(.@"repo.conflicted"),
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
            .window(.@"history.searching"),
            .window(.@"history.showsOther"),
            .window(.@"repo.operation"),
        } },
        // Commits moved by the keyboard (ADR 0184).
        .{ .name = .moving, .reads = &.{.window(.@"history.moving")} },
        .{ .name = .notMoving, .reads = &.{.window(.@"history.moving")} },
        .{ .name = .dragsCommits, .reads = &.{ .window(.@"history.moving"), .window(.@"repo.operation") } },
        .{ .name = .placeCanGoUp, .reads = &.{.window(.@"history.placeUp")} },
        .{ .name = .placeCanGoDown, .reads = &.{.window(.@"history.placeDown")} },
        .{ .name = .placeByMoved, .reads = &.{.window(.@"history.placeByMoved")} },
        // A rewrite of the current branch over changes asks to stash them first (ADR 0210): the
        // comparison's button rebases over them, and what the dialog that asked was opened for.
        .{ .name = .rebasesOverChanges, .reads = &.{
            .window(.@"history.mergeStrategy"),
            .window(.@"repo.hasChanges"),
            .window(.@"repo.conflicted"),
            .window(.@"repo.operation"),
            .window(.@"repo.tip"),
        } },
        // The dialog that creates a branch was opened from the cherry-pick dialog.
        .{ .name = .picksOntoNewBranch, .reads = &.{.param(.picksCommit)} },
        .{ .name = .stashesForReorder, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForSquash, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForEditMessage, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForAutosquash, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForRestack, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForRebase, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForPull, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForCheckout, .reads = &.{.param(.stashFor)} },
        .{ .name = .stashesForRevert, .reads = &.{.param(.stashFor)} },
        // A pull that rebases over changes asks to stash them first, as a rebase does.
        .{ .name = .pullRebasesOverChanges, .reads = &.{
            .window(.@"repo.pullRebases"),
            .window(.@"repo.hasChanges"),
            .window(.@"repo.conflicted"),
            .window(.@"repo.operation"),
            .window(.@"repo.tip"),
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
        // The pane Templates has a commit template selected (ADR 0292).
        .{ .name = .templateSelected, .reads = &.{.state(.@"app.templateSelected")} },
        // The pane Repositories has a group selected (ADR 0296).
        .{ .name = .groupSelected, .reads = &.{.state(.@"app.groupSelected")} },
        // The sheet Custom Tools has a tool selected (ADR 0297).
        .{ .name = .customToolSelected, .reads = &.{.state(.@"app.customToolSelected")} },
        .{ .name = .hasRemoteAndRemoteIdle, .reads = &.{
            .window(.@"repo.hasRemote"),
            .window(.@"repo.remoteStatus"),
        } },
        .{ .name = .repositoryOpen, .reads = &.{.window(.repositoryOpen)} },
        // The window of a repository open holds none of HEAD's files, or those of another commit
        // than HEAD is now: `ReadHeadFiles` reads them.
        .{ .name = .headTreeWanted, .reads = &.{.window(.headTreeWanted)} },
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
        // The shell ships a command line tool to link, and what a request from outside GitDesk
        // asks the window to show (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        .{ .name = .shipsCommandLineTool, .reads = &.{.state(.@"app.commandLineTool")} },
        .{ .name = .arrivesInWorktree, .reads = &.{ .view, .window(.arrival) } },
        .{ .name = .arrivesInHistory, .reads = &.{ .view, .window(.arrival) } },
        .{ .name = .arrivesToAdd, .reads = &.{ .view, .window(.arrival) } },
        .{ .name = .arrivesToClone, .reads = &.{ .view, .window(.arrival) } },
        .{ .name = .arrivesInFiles, .reads = &.{ .view, .window(.arrival) } },
    },
    .holds_of = @import("machine/conditions.zig").Of,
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
        .{ .name = .CustomToolsDialog, .type = t.CustomToolFields },
        .{ .name = .CreateRepositoryDialog, .type = t.CreateRepositoryFields },
        .{ .name = .AddLocalRepositoryDialog, .type = t.PathFields },
        .{ .name = .CloneRepositoryDialog, .type = t.CloneFields },
        .{ .name = .RepositorySettingsDialog, .type = t.RemoteFields },
        .{ .name = .CreateAliasDialog, .type = t.AliasFields },
        .{ .name = .NewIssueDialog, .type = t.NewIssueFields },
        .{ .name = .IssueForm, .type = t.IssueFields },
        .{ .name = .EditColumnsDialog, .type = t.EditColumnsFields },
        .{ .name = .AddWorktreeDialog, .type = t.WorktreeFields },
        .{ .name = .CreateBranchDialog, .type = t.NameFields },
        .{ .name = .RenameBranchDialog, .type = t.NameFields },
        .{ .name = .AddRemoteDialog, .type = t.NewRemoteFields },
        .{ .name = .GitFlowSetupDialog, .type = t.GitFlowFields },
        .{ .name = .GitFlowStartDialog, .type = t.NameFields },
        .{ .name = .GitFlowFinishDialog, .type = t.GitFlowFinishFields },
        .{ .name = .AddSubmoduleDialog, .type = t.SubmoduleFields },
        .{ .name = .RenameRemoteDialog, .type = t.NameFields },
        .{ .name = .EditRemoteUrlDialog, .type = t.UrlFields },
        .{ .name = .CreateTagDialog, .type = t.NameFields },
        .{ .name = .MergeDialog, .type = t.MergeFields },
        .{ .name = .RebaseDialog, .type = t.RebaseFields },
        .{ .name = .CherryPickDialog, .type = t.CherryPickFields },
        .{ .name = .SquashDialog, .type = t.SquashFields },
        .{ .name = .EditCommitMessageDialog, .type = t.EditMessageFields },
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
        // GitDesk › Install Command Line Tool…: the link to the tool the shell ships, whose alert
        // shows in the window in front
        // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        .{
            .name = .@"commandLineTool.install",
            .do = .to(.@"Op.InstallCommandLineTool"),
            .when = .shipsCommandLineTool,
        },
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
        // A milestone of the sidebar: its issues alone, in the area Issues
        // (docs/adr/0286-issues-are-an-area-of-the-window.md).
        .{
            .name = .@"milestone.select",
            .do = .to(.@"Op.ShowIssues"),
            .when = .milestonesShown,
            .payload = t.MilestoneChoice,
        },
        // View › Show Issues in Sidebar, Show Milestones in Sidebar and Show Reflog in Sidebar,
        // each checked while its part is shown: it hides the part, or shows it again, in every
        // window, and the settings keep it. Milestones are shown or hidden while the Issues are
        // shown, as the sidebar lists none while they are hidden (docs/decisions.md).
        .{ .name = .@"sidebar.issues.toggle", .do = .to(.@"Op.ToggleSidebarSection"), .when = .repositoryOpen },
        .{ .name = .@"sidebar.milestones.toggle", .do = .to(.@"Op.ToggleSidebarSection"), .when = .issuesShown },
        .{ .name = .@"sidebar.reflog.toggle", .do = .to(.@"Op.ToggleSidebarSection"), .when = .repositoryOpen },
        // Branch › Compare to Branch: the comparison is of the history of the branch checked out,
        // which it shows (ADR 0222), and over that history it opens the list of the branches to
        // compare with, as GitHub Desktop's `showHistory(false, true)` does (docs/decisions.md).
        .{ .name = .@"branch.compare", .do = .to(.@"CompareToBranch.Route"), .when = .repositoryOpen },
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
        // A remote's row of the sidebar: a right click opens its menu, which fetches it, renames it,
        // edits its URL and removes it; Add Remote… adds one, from the button of the group's header and
        // from the Repository menu, as Tower adds one (docs/decisions.md).
        .{
            .name = .@"remote.contextMenu",
            .do = .to(.RemoteContextMenu),
            .when = .repositoryOpen,
            .payload = t.Remote,
        },
        .{ .name = .@"remote.add.open", .do = .to(.AddRemoteDialog), .when = .repositoryOpen },
        // Repository › Remotes › a remote's Rename…, Edit URL… and Remove…, which open the dialogs
        // its menu opens with the same actions, for the remote they carry
        // (docs/ux/macos-conventions.md, The menu bar).
        .{
            .name = .@"remote.rename.open",
            .do = .to(.RenameRemoteDialog),
            .when = .repositoryOpen,
            .payload = t.Remote,
        },
        .{
            .name = .@"remote.editUrl.open",
            .do = .to(.EditRemoteUrlDialog),
            .when = .repositoryOpen,
            .payload = t.Remote,
        },
        .{
            .name = .@"remote.remove.open",
            .do = .to(.ConfirmRemoveRemoteDialog),
            .when = .repositoryOpen,
            .payload = t.Remote,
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
        // A row of the sidebar's submodules: a double click opens it in a window of its own, one
        // not initialized staying, and a right click opens its menu, as Tower's sidebar does
        // (docs/decisions.md).
        .{
            .name = .@"submodule.select",
            .do = .to(.@"Submodule.Route"),
            .when = .repositoryOpen,
            .payload = t.Submodule,
        },
        .{
            .name = .@"submodule.contextMenu",
            .do = .to(.SubmoduleContextMenu),
            .when = .repositoryOpen,
            .payload = t.Submodule,
        },
        // Repository › Add Submodule… and the button of the sidebar's group, as Tower's "+" does.
        .{ .name = .@"submodule.add.open", .do = .to(.AddSubmoduleDialog), .when = .repositoryOpen },
        .{ .name = .@"repositoryList.toggle", .do = .to(.RepositoryListFoldout) },
        // View › Show Repository List
        .{ .name = .@"repositoryList.open", .do = .to(.RepositoryListFoldout) },
        .{ .name = .@"remoteMenu.toggle", .do = .to(.RemoteActionMenu), .when = .repositoryOpen },
        // Without a remote, both lead to the repository settings, which publish the branch once
        // the URL is saved: the case of their route sets publishBranch (ADR 0121).
        .{ .name = .@"remote.primary", .do = .to(.@"RemoteAction.Route"), .when = .canUseRemote },
        .{ .name = .@"remote.fetch", .do = .to(.@"Op.Fetch"), .when = .canFetch },
        // Repository › Fetch All Remotes, as Tower fetches every remote (docs/decisions.md).
        .{ .name = .@"remote.fetchAll", .do = .to(.@"Op.FetchAllRemotes"), .when = .canFetch },
        .{ .name = .@"remote.pull", .do = .to(.@"Pull.Route"), .when = .canPull },
        .{ .name = .@"remote.push", .do = .to(.@"Push.Route"), .when = .canPush },
        .{ .name = .@"remote.forcePush", .do = .to(.@"Prompt.ForcePush"), .when = .remoteDiverged },
        .{ .name = .@"branch.new.open", .do = .to(.CreateBranchDialog), .when = .canCreateBranch },
        .{ .name = .@"branch.rename.open", .do = .to(.RenameBranchDialog), .when = .canRenameBranch },
        // The default branch can't be deleted.
        .{ .name = .@"branch.delete.open", .do = .to(.DeleteBranchDialog), .when = .canDeleteBranch },
        // Branch › Review Branches…: the branches fully merged and stale, as Tower's Branches Review
        // lists them (docs/decisions.md).
        .{ .name = .@"branch.review.open", .do = .to(.BranchesReviewDialog), .when = .repositoryOpen },
        // Parent Branch, a submenu of a branch's menu and of the Branch menu for the branch checked
        // out: the branch it is stacked on, or none, kept in git's config
        // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
        .{
            .name = .@"branch.parent.set",
            .do = .to(.@"Op.SetParentBranch"),
            .when = .repositoryOpen,
            .payload = t.BranchParentPick,
        },
        // Restack, of a branch's menu, of the bar of its history and Branch › Restack: the branch
        // and those under it onto their parents, in one rebase.
        .{ .name = .@"branch.restack", .do = .to(.@"Restack.Route"), .when = .canRestack },
        // Branch › Git-Flow: git-flow's setup, and a branch of a kind started from its base
        // (docs/adr/0300-branches-follow-a-workflow.md).
        .{ .name = .@"gitflow.setup.open", .do = .to(.GitFlowSetupDialog), .when = .canSetUpGitFlow },
        .{ .name = .@"gitflow.edit.open", .do = .to(.GitFlowSetupDialog), .when = .gitFlowSetUp },
        .{
            .name = .@"gitflow.start.open",
            .do = .to(.GitFlowStartDialog),
            .when = .canStartGitFlowBranch,
            .payload = t.GitFlowStart,
        },
        .{ .name = .@"gitflow.finish.open", .do = .to(.GitFlowFinishDialog), .when = .canFinishGitFlowBranch },
        .{
            .name = .@"branch.merge.open",
            .do = .to(.MergeDialog),
            .when = .onBranchWithCommit,
            .params = .of(.{ .mergeOrSquash = .merge }),
        },
        .{
            .name = .@"branch.squashMerge.open",
            .do = .to(.MergeDialog),
            .when = .onBranchWithCommit,
            .params = .of(.{ .mergeOrSquash = .squash }),
        },
        .{ .name = .@"branch.rebase.open", .do = .to(.RebaseDialog), .when = .canRebaseBranch },
        .{
            .name = .@"branch.updateFromDefault",
            .do = .to(.@"Op.Merge"),
            .when = .branchIsNotDefault,
        },
        .{ .name = .@"changes.discardAll", .do = .to(.ConfirmDiscardAllChangesDialog), .when = .hasChanges },
        .{ .name = .@"changes.stashAll", .do = .to(.@"StashAll.Route"), .when = .changesOnBranch },
        // Branch › Create Patch… and Apply Patch…, as Tower saves and applies a patch
        // (docs/decisions.md).
        .{ .name = .@"changes.createPatch", .do = .to(.@"Op.CreatePatch"), .when = .changesPatchable },
        .{ .name = .@"changes.applyPatch", .do = .to(.@"Op.ApplyPatch"), .when = .patchApplicable },
        // The files whose boxes are checked, the others left (docs/decisions.md).
        .{
            .name = .@"changes.stashChecked",
            .do = .to(.@"StashAll.Route"),
            .when = .checkedStashable,
            .params = .of(.{ .stashChecked = true }),
        },
        .{ .name = .@"worktree.new.open", .do = .to(.AddWorktreeDialog), .when = .repositoryOpen },
        .{ .name = .@"conflicts.view", .do = .to(.ConflictsDialog), .when = .operationInProgress },
        .{ .name = .@"repository.openInEditor", .do = .to(.@"Op.OpenExternal"), .when = .repositoryOpen },
        .{ .name = .@"repository.showInFinder", .do = .to(.@"Op.OpenExternal"), .when = .repositoryOpen },
        .{ .name = .@"repository.openInTerminal", .do = .to(.@"Op.OpenExternal"), .when = .repositoryOpen },
        .{ .name = .@"repository.openWith", .do = .to(.@"Op.OpenExternal"), .when = .shellChoosesProgram },
        .{ .name = .@"file.reveal", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"file.openInEditor", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"file.openDefault", .do = .to(.@"Op.OpenExternal"), .when = .hasPath },
        .{ .name = .@"file.openInDiffTool", .do = .to(.@"Op.OpenInDiffTool"), .when = .fileForDiffTool },
        .{ .name = .@"repository.copyName", .do = .to(.@"Op.CopyToClipboard"), .when = .repositoryOpen },
        .{ .name = .@"repository.copyPath", .do = .to(.@"Op.CopyToClipboard"), .when = .repositoryOpen },
        .{ .name = .@"branch.copyName", .do = .to(.@"Op.CopyToClipboard"), .when = .repositoryOpen },
        .{ .name = .@"commit.copySha", .do = .to(.@"Op.CopyToClipboard"), .when = .hasSha },
        .{ .name = .@"file.copyPath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath },
        .{ .name = .@"file.copyRelativePath", .do = .to(.@"Op.CopyToClipboard"), .when = .hasPath },
        .{ .name = .@"file.history", .do = .to(.@"Op.ShowFileHistory"), .when = .hasPath },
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
    .views = views.start ++ views.main ++ views.menus ++ views.repositories ++ views.questions ++
        views.dialogs ++ views.windows ++ views.confirmations,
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
        // What a request from outside GitDesk shows in the window it found, once the window came
        // to the front, or opened and shows a view: first the working tree it came from, a
        // worktree or the repository's own folder, where the window has another open, which
        // comes back here once it is open; then the history it names, the file it names in the
        // area Files, or the dialog that adds or clones a repository at the folder or the URL it
        // names; else the window as it is
        // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md). None holds with a
        // dialog on top. Each closes two views but the main view first, the menus and the
        // popovers there, so that, wherever the window stands, the dialog it opens, or the error
        // of the history it can't show, makes the stack no deeper than it was.
        .{ .name = .@"Arrive.Route", .cases = &.{
            .{ .when = .arrivesInWorktree, .do = .replace(.@"Arrive.Worktree") },
            .{ .when = .arrivesInHistory, .do = .replace(.@"Arrive.History") },
            .{ .when = .arrivesToAdd, .do = .replace(.@"Arrive.Add") },
            .{ .when = .arrivesToClone, .do = .replace(.@"Arrive.Clone") },
            .{ .when = .arrivesInFiles, .do = .replace(.@"Arrive.Files") },
        }, .otherwise = .stay },
        .{ .name = .@"Arrive.Worktree", .cases = &.{}, .otherwise = .replace(.@"Op.ArriveInWorktree") },
        .{ .name = .@"Arrive.History", .cases = &.{}, .otherwise = .replace(.@"Op.Arrive") },
        .{ .name = .@"Arrive.Files", .cases = &.{}, .otherwise = .replace(.@"Op.ShowFiles") },
        .{ .name = .@"Arrive.Add", .cases = &.{}, .otherwise = .replace(.AddLocalRepositoryDialog) },
        .{ .name = .@"Arrive.Clone", .cases = &.{}, .otherwise = .replace(.CloneRepositoryDialog) },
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
        // The submodule of `submodule.select`: one initialized opens in a window of its own, as a
        // repository of the list does; one not initialized holds none, and stays.
        .{ .name = .@"Submodule.Route", .cases = &.{
            .{ .when = .submoduleInitialized, .do = .open(.Repository) },
        }, .otherwise = .stay },
        // Compare to Branch: over the history of the branch checked out, while it offers a
        // comparison, the list of the branches to compare with opens; elsewhere the history of
        // the branch checked out shows, and the list opens over it where it offers one
        // (docs/adr/0306-a-target-shows-a-view-and-opens-one-over-it.md).
        .{ .name = .@"CompareToBranch.Route", .cases = &.{
            .{ .when = .historyComparable, .do = .to(.CompareListFoldout) },
        }, .otherwise = .to(.@"Op.CompareToBranch") },
        // The list over the history `Op.CompareToBranch` showed, where it offers a comparison; the
        // history alone where it doesn't.
        .{ .name = .@"CompareList.Route", .cases = &.{
            .{ .when = .historyComparable, .do = .to(.CompareListFoldout) },
        }, .otherwise = .stay },
        // The area of `area.select`: the one shown stays, another is shown. `StashView` requires a
        // stash, and shows the changes without one
        // (docs/adr/index.md#0213).
        // History while a branch is shown goes back to the history of the branch checked out
        // (docs/adr/index.md#0222). Issues reads the issues, and shows every milestone's
        // (docs/adr/0286-issues-are-an-area-of-the-window.md).
        .{ .name = .@"Area.Route", .cases = &.{
            .{ .when = .areaShown, .do = .stay },
            .{ .when = .areaIsHistoryWhileBranchShown, .do = .to(.@"Op.ShowHistory") },
            .{ .when = .areaIsHistory, .do = .to(.HistoryView) },
            .{ .when = .areaIsStash, .do = .to(.StashView) },
            .{ .when = .areaIsIssues, .do = .to(.@"Op.ShowIssues") },
            .{ .when = .areaIsReflog, .do = .to(.@"Op.ShowReflog") },
            .{ .when = .areaIsFiles, .do = .to(.@"Op.ShowFiles") },
        }, .otherwise = .to(.ChangesView) },
        // Amend mode, a commit that takes files the filter hides, or a normal commit.
        .{ .name = .@"Commit.Route", .cases = &.{
            .{ .when = .amending, .do = .to(.@"Op.AmendCommit") },
            .{ .when = .commitHidesChangesAndPromptIsOn, .do = .to(.ConfirmCommitFilteredChangesDialog) },
        }, .otherwise = .to(.@"Op.Commit") },
        // The dialog that creates a branch: opened from the cherry-pick dialog, it makes the branch
        // and picks that dialog's commit onto it, as GitHub Desktop's
        // `startCherryPickWithBranchName` does (docs/decisions.md); else it makes the branch, which
        // is checked out next.
        .{ .name = .@"CreateBranch.Route", .cases = &.{
            .{ .when = .picksOntoNewBranch, .do = .to(.@"Op.CreateBranchAndCherryPick") },
        }, .otherwise = .to(.@"Op.CreateBranch") },
        // A pick onto a branch made for it that stops at a conflict: the cherry-pick dialog under
        // the one that made the branch closes too, and the conflicts show in their place.
        .{ .name = .@"NewBranchPickConflict.Route", .cases = &.{}, .otherwise = .replace(.ConflictsDialog) },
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
        // A reorder or a squash that writes again a commit the upstream holds warns of the force
        // push first, as `Rebase.Route` does; one over changes of the working tree asks to stash
        // them first, after that warning (docs/adr/index.md#0210), on a branch, which alone has a
        // stash (ADR 0247).
        .{ .name = .@"Reorder.Route", .cases = &.{
            .{
                .when = .rewriteWarnsOfForcePush,
                .do = .to(.ConfirmRebaseForcePushDialog),
                .params = .of(.{ .stashFor = .reorder }),
            },
            .{
                .when = .changesOnBranch,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .reorder }),
            },
        }, .otherwise = .to(.@"Op.ReorderCommits") },
        .{ .name = .@"Squash.Route", .cases = &.{
            .{
                .when = .rewriteWarnsOfForcePush,
                .do = .to(.ConfirmRebaseForcePushDialog),
                .params = .of(.{ .stashFor = .squash }),
            },
            .{
                .when = .changesOnBranch,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .squash }),
            },
        }, .otherwise = .to(.@"Op.SquashCommits") },
        // The message of the commit of the dialog: as `Squash.Route` does, but HEAD's message is
        // amended over changes, which stay.
        .{ .name = .@"EditMessage.Route", .cases = &.{
            .{
                .when = .editWarnsOfForcePush,
                .do = .to(.ConfirmRebaseForcePushDialog),
                .params = .of(.{ .stashFor = .editMessage }),
            },
            .{
                .when = .editsOlderOverChanges,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .editMessage }),
            },
        }, .otherwise = .to(.@"Op.EditCommitMessage") },
        // Autosquash: as `Reorder.Route` does.
        .{ .name = .@"Autosquash.Route", .cases = &.{
            .{
                .when = .autosquashWarnsOfForcePush,
                .do = .to(.ConfirmRebaseForcePushDialog),
                .params = .of(.{ .stashFor = .autosquash }),
            },
            .{
                .when = .changesOnBranch,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .autosquash }),
            },
        }, .otherwise = .to(.@"Op.Autosquash") },
        // Restack: as `Rebase.Route` does (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
        .{ .name = .@"Restack.Route", .cases = &.{
            .{
                .when = .restackWarnsOfForcePush,
                .do = .to(.ConfirmRebaseForcePushDialog),
                .params = .of(.{ .stashFor = .restack }),
            },
            .{
                .when = .changesOnBranch,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .restack }),
            },
        }, .otherwise = .to(.@"Op.Restack") },
        // The comparison's button: a rebase warns of the force push first, as `Rebase.Route`
        // does, and one over changes asks to stash them after it (ADR 0210).
        .{ .name = .@"CompareMerge.Route", .cases = &.{
            .{
                .when = .compareRebaseWarnsOfForcePush,
                .do = .to(.ConfirmRebaseForcePushDialog),
                .params = .of(.{ .stashFor = .rebaseOntoCompared }),
            },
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
            .{ .when = .stashesForEditMessage, .do = .to(.@"Op.StashAndEditMessage") },
            .{ .when = .stashesForAutosquash, .do = .to(.@"Op.StashAndAutosquash") },
            .{ .when = .stashesForRestack, .do = .to(.@"Op.StashAndRestack") },
            .{ .when = .stashesForPull, .do = .to(.@"Op.StashAndPull") },
            .{ .when = .stashesForRevert, .do = .to(.@"Op.StashAndRevert") },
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
            .{ .when = .stashesForEditMessage, .do = .to(.@"Op.StashAndEditMessage") },
            .{ .when = .stashesForAutosquash, .do = .to(.@"Op.StashAndAutosquash") },
            .{ .when = .stashesForRestack, .do = .to(.@"Op.StashAndRestack") },
            .{ .when = .stashesForRebase, .do = .to(.@"Op.StashAndRebase") },
            .{ .when = .stashesForPull, .do = .to(.@"Op.StashAndPull") },
            .{ .when = .stashesForRevert, .do = .to(.@"Op.StashAndRevert") },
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
        // RemoteActionButton: what the toolbar's primary remote button does right now. On a branch
        // without a commit it fetches, as GitHub Desktop's does (`push-pull-button.tsx`).
        .{ .name = .@"RemoteAction.Route", .cases = &.{
            .{
                .when = .hasNoRemote,
                .do = .to(.@"Op.LoadRepositorySettings"),
                .params = .of(.{ .publishBranch = true }),
            },
            .{ .when = .tipUnborn, .do = .to(.@"Op.Fetch") },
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
        // A revert git refused over changes in its way: it asks to stash them, and reverts once
        // they are, as `PullInTheWay.Route` does.
        .{
            .name = .@"RevertInTheWay.Route",
            .cases = &.{},
            .otherwise = .to(.StashBeforeRebaseDialog),
            .otherwise_params = .of(.{ .stashFor = .revert }),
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
        // † Amending HEAD where a remote holds it warns about force push first, where Settings ›
        // Prompts › forcePushing is on, as GitHub Desktop's `startAmendingRepositoryCore` does.
        // The commit is HEAD, the menu's or the one the menu bar's item is given (ADR 0267).
        .{ .name = .@"Amend.Route", .cases = &.{
            .{ .when = .amendWarnsOfForcePush, .do = .to(.AmendRequiresForcePushDialog) },
        }, .otherwise = .to(.@"Op.BeginAmend") },
        // † A rebase that writes again a commit the upstream holds warns about force push first,
        // where Settings › Prompts › forcePushing is on, as GitHub Desktop's `startRebase` does.
        // A rebase over changes of the working tree asks to stash them first, after that warning, so
        // the rebase is confirmed once for each: confirmed, the warning gives its place to the
        // question (docs/adr/index.md#0210).
        .{ .name = .@"Rebase.Route", .cases = &.{
            .{
                .when = .rebaseWarnsOfForcePush,
                .do = .to(.ConfirmRebaseForcePushDialog),
                .params = .of(.{ .stashFor = .rebase }),
            },
            .{
                .when = .changesOnBranch,
                .do = .to(.StashBeforeRebaseDialog),
                .params = .of(.{ .stashFor = .rebase }),
            },
        }, .otherwise = .to(.@"Op.Rebase") },
        // The warning of a force push confirmed: the question to stash takes its place, with what
        // it was opened for, else the rewrite it warned of runs. HEAD's message is amended over
        // the changes, which stay.
        .{ .name = .@"RewriteConfirmed.Route", .cases = &.{
            .{ .when = .editsHeadMessage, .do = .to(.@"Op.EditCommitMessage") },
            .{ .when = .changesOnBranch, .do = .replace(.StashBeforeRebaseDialog) },
            .{ .when = .stashesForReorder, .do = .to(.@"Op.ReorderCommits") },
            .{ .when = .stashesForSquash, .do = .to(.@"Op.SquashCommits") },
            .{ .when = .stashesForEditMessage, .do = .to(.@"Op.EditCommitMessage") },
            .{ .when = .stashesForAutosquash, .do = .to(.@"Op.Autosquash") },
            .{ .when = .stashesForRestack, .do = .to(.@"Op.Restack") },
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
    .operations = operations.app ++ operations.repositories ++ operations.remote ++ operations.branches ++
        operations.conflicts ++ operations.display ++ operations.changes ++ operations.history ++ operations.files,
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
        .{ .name = .@"State.HistoryOptions", .request = t.HistoryOptions, .turn = .SavedState },
        .{ .name = .@"State.Settings", .request = t.StateSettings, .ends_call = true, .turn = .SavedState },
        .{ .name = .@"State.PromptOff", .request = t.PromptOff, .turn = .SavedState },
        .{ .name = .@"State.Windows", .request = t.OpenWindows, .ends_call = true, .turn = .SavedState },
        // The tags of a repository that wait for its next push (ADR 0253).
        .{ .name = .@"State.TagsToPush", .request = t.RepositoryTags, .turn = .SavedState },
        // The branches of a repository pinned to the top of the sidebar (ADR 0293).
        .{ .name = .@"State.PinnedBranches", .request = t.RepositoryBranches, .turn = .SavedState },
        // The groups of the repositories, all of them (ADR 0296).
        .{ .name = .@"State.RepositoryGroups", .request = t.RepositoryGroups, .turn = .SavedState },
        // ---- git itself: the program the settings name, and its version (ADR 0162) ----
        .{ .name = .@"Git.Version", .result = t.GitVersion },
        // ---- git's global config ----
        .{ .name = .@"Git.Identity", .result = t.MaybeIdentity },
        .{ .name = .@"Git.SetGlobalConfig", .request = t.ConfigValue },
        // The keys that can sign: GPG's secret keys, and the SSH keys of `~/.ssh` and of the agent
        // (docs/decisions.md).
        .{ .name = .@"Git.SigningKeys", .result = t.SigningKeys },
        // ---- reads; the status names its repository, the others read the subject's ----
        .{ .name = .@"Git.Status", .request = t.StatusRead, .result = t.Status },
        .{ .name = .@"Git.TopLevel", .request = t.Path, .result = t.Path },
        // The working tree of a folder and what a branch or a revision is there, which it names
        // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        .{ .name = .@"Git.Locate", .request = t.LocateRequest, .result = t.Located },
        // ---- the link to the command line tool, with the administrator's password where macOS
        // asks for it ----
        .{
            .name = .@"CommandLineTool.Install",
            .request = t.CommandLineTool,
            .result = t.ToolInstalled,
            .ends_call = true,
        },
        .{ .name = .@"Git.Diff", .request = t.DiffRequest, .result = t.LoadedDiff },
        .{ .name = .@"Git.Log", .request = t.HistoryPage, .result = t.HistoryResult },
        // ---- changes of the working tree of the subject; `Git.Init` names its folder ----
        .{ .name = .@"Git.Init", .request = t.Path, .result = t.Path },
        .{ .name = .@"File.Write", .request = t.FileText },
        .{ .name = .@"File.AppendLine", .request = t.FileLine },
        // A pattern of `.gitattributes` tracked with Git LFS, or untracked.
        .{ .name = .@"Git.LfsTrack", .request = t.LfsTrackRequest },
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
        .{ .name = .@"Git.Revert", .request = t.Commit, .result = t.PickEnd },
        .{ .name = .@"Git.StashPop" },
        .{ .name = .@"Git.ResolveFile", .request = t.ResolveConflictRequest },
        .{ .name = .@"Git.Continue" },
        .{ .name = .@"Git.Skip" },
        .{ .name = .@"Git.Abort" },
        // ---- the diff and merge tools GitDesk knows, which git starts (docs/decisions.md): those
        // installed, a file compared in one, which outlives the call, and a conflicted file merged
        // in one, which ends as the tool closes ----
        .{ .name = .@"Git.CompareTools", .result = t.CompareTools },
        .{ .name = .@"Git.DiffTool", .request = t.DiffToolRequest, .ends_call = true },
        .{ .name = .@"Git.MergeTool", .request = t.MergeToolRequest },
        // ---- branches, and a commit checked out without one ----
        .{ .name = .@"Git.Branch", .request = t.CreateBranchRequest },
        .{ .name = .@"Git.Switch", .request = t.SwitchRequest },
        .{ .name = .@"Git.BranchRename", .request = t.RenameBranchRequest },
        .{ .name = .@"Git.BranchDelete", .request = t.DeleteBranchRequest, .result = t.RemoteEnd },
        .{ .name = .@"Git.CheckoutDetached", .request = t.Commit },
        // ---- bringing commits from one place to another, and setting a branch back ----
        .{ .name = .@"Git.Merge", .request = t.MergeRequest },
        .{ .name = .@"Git.Rebase", .request = t.Branch },
        .{ .name = .@"Git.CherryPick", .request = t.CherryPickRequest, .result = t.PickEnd },
        .{ .name = .@"Git.ResetMixed", .request = t.Commit },
        // HEAD's reflog, and HEAD set back to a commit of it keeping the changes (`git reset --keep`).
        .{ .name = .@"Git.Reflog", .result = t.Reflog },
        .{ .name = .@"Git.ResetKeep", .request = t.Commit },
        // The files of a commit's tree, the content of one, coloured by its language, and the
        // commit that last changed each of its lines (`git ls-tree`, `git cat-file`, `git blame`).
        .{ .name = .@"Git.Files", .request = t.FilesRequest, .result = t.FileTree },
        .{ .name = .@"Git.FileContent", .request = t.FileAt, .result = t.FileContent },
        .{ .name = .@"Git.Blame", .request = t.FileAt, .result = t.Blame },
        // ---- the stash, and tags ----
        .{ .name = .@"Git.StashPush", .result = t.Stashed },
        // A stash of some files, the others left; the change of one file of the stash brought back,
        // the stash kept (docs/decisions.md).
        .{ .name = .@"Git.StashFiles", .request = t.Paths, .result = t.Stashed },
        .{ .name = .@"Git.StashRestoreFile", .request = t.Path },
        .{ .name = .@"Git.StashDrop" },
        .{ .name = .@"Git.Tag", .request = t.TagRequest },
        .{ .name = .@"Git.TagDelete", .request = t.Tags },
        // The parent a branch is stacked on, in git's config, or none
        // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
        .{ .name = .@"Git.SetParent", .request = t.BranchParentPick },
        .{ .name = .@"Git.Restack", .request = t.RestackRequest },
        // git-flow's keys in git's config, and its development branch made where it is missing
        // (docs/adr/0300-branches-follow-a-workflow.md).
        .{ .name = .@"Git.SetUpGitFlow", .request = t.GitFlow },
        .{ .name = .@"Git.FinishGitFlowBranch", .request = t.GitFlowFinish },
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
        // The place of a file the call writes, which the person picks in the platform's save panel.
        .{ .name = .@"External.SaveAs", .request = t.SaveAs, .result = t.Path },
        // ---- files written of the subject's commits: their files as a ZIP, and their patches ----
        .{ .name = .@"Git.Archive", .request = t.ArchiveRequest, .ends_call = true },
        .{ .name = .@"Git.FormatPatch", .request = t.PatchRequest, .ends_call = true },
        // ---- a patch of the changes included written to a file, and one read from a file applied ----
        // The file a call reads, which the person picks in the platform's open panel.
        .{ .name = .@"External.PickFile", .request = t.PickFile, .result = t.Path },
        .{ .name = .@"Git.ChangesPatch", .request = t.ChangesPatchRequest, .ends_call = true },
        .{ .name = .@"Git.ApplyPatch", .request = t.Path },
        // ---- a clone, the remote's URL, worktrees, a comparison, and commits written again ----
        .{ .name = .@"Git.Clone", .request = t.CloneRequest, .result = t.RemoteEnd, .progress = t.Progress },
        .{ .name = .@"Git.SetRemote", .request = t.RemoteSettings },
        // ---- what the repository settings read and write (ADR 0121) ----
        .{ .name = .@"Git.RepositorySettings", .result = t.RepositorySettings, .ends_call = true },
        // ---- the issues the repository keeps (docs/adr/0286-issues-are-an-area-of-the-window.md) ----
        .{ .name = .@"Git.Issues", .result = t.Issues, .ends_call = true },
        // The commits of HEAD's history that may be related to an issue: the one its `Fixed-By`
        // names, and those whose message holds what names it.
        .{
            .name = .@"Git.IssueCommits",
            .request = t.IssueCommitsRequest,
            .result = t.IssueCommits,
            .ends_call = true,
        },
        // Each write is by whom git's identity names, and the issues are read again after it.
        .{ .name = .@"Git.CreateIssue", .request = t.NewIssue, .result = t.CreatedIssue },
        .{ .name = .@"Git.EditIssue", .request = t.IssueEdit },
        // The workflow states of the work tree's `.gitissuez`, and the issues of a state renamed.
        .{ .name = .@"Git.EditWorkflowStates", .request = t.WorkflowStatesEdit },
        // Merges the issues of the remote a fetch of the request's branch uses, and pushes them, as
        // `git issue sync` does; it asks as a fetch does.
        .{ .name = .@"Git.SyncIssues", .request = t.FetchRequest, .result = t.RemoteEnd, .progress = t.Progress },
        .{ .name = .@"Git.RemoveRemote", .request = t.Remote },
        .{ .name = .@"Git.RenameRemote", .request = t.RenameRemoteRequest },
        .{ .name = .@"Git.SetLocalConfig", .request = t.LocalConfig },
        .{ .name = .@"Git.SetLocalSigning", .request = t.LocalSigning },
        .{ .name = .@"Git.WorktreeAdd", .request = t.AddWorktreeRequest },
        .{ .name = .@"Git.WorktreeRemove", .request = t.Worktree },
        // `git submodule update --init --recursive` of one submodule, which may clone it.
        .{
            .name = .@"Git.SubmoduleUpdate",
            .request = t.SubmoduleUpdateRequest,
            .result = t.RemoteEnd,
            .progress = t.Progress,
        },
        // `git submodule add`, which clones the submodule.
        .{
            .name = .@"Git.SubmoduleAdd",
            .request = t.SubmoduleAddRequest,
            .result = t.RemoteEnd,
            .progress = t.Progress,
        },
        // `git submodule deinit` and `git rm` of one submodule.
        .{ .name = .@"Git.SubmoduleRemove", .request = t.SubmoduleRemoveRequest },
        .{ .name = .@"Git.Compare", .request = t.Branch, .result = t.Compared },
        // What a merge of the branch into HEAD would do, worked out without writing a file or a ref.
        .{ .name = .@"Git.MergeTree", .request = t.Branch, .result = t.Mergeability, .ends_call = true },
        .{ .name = .@"Git.Reorder", .request = t.CommitsBefore },
        .{ .name = .@"Git.Squash", .request = t.SquashRequest },
        .{ .name = .@"Git.Reword", .request = t.MessageEdit },
        .{ .name = .@"Git.Autosquash", .request = t.AutosquashRequest },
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
        // Read HEAD's files, which an issue's text completes and refers to, started beside the
        // issues as the area Issues shows (`Op.ShowIssues`), where the window holds none of HEAD
        // as it is now. Started while a read runs, it reads once more after it where HEAD moved
        // (docs/adr/0308-an-operation-or-an-action-starts-and-stops-tasks-beside-its-target.md).
        .{
            .name = .ReadHeadFiles,
            .op = .@"Op.ReadHeadFiles",
            .when = .headTreeWanted,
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

/// What a call of an operation with effects keeps between its steps, until it ends
/// (src/machine/kept.zig): `M.KeptOf(op)` of each such operation.
pub const Kept = @import("machine/kept.zig").Of(M);

/// The functions of the machine's conditions (`machine.conditions`), each taking the variables
/// its condition reads, in their order (src/machine/conditions.zig): what the machine's
/// `holds_of` gives for `M`.
pub const conditions = @import("machine/conditions.zig").Of(M);
