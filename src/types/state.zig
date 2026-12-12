//! The live state the machine's conditions read: the app's (`State`), with `.state(…)`, and each
//! window's (`WindowState`), with `.window(…)`; and the reasons a condition gives where it
//! withholds an action, which the app core words.

const std = @import("std");
const status = @import("status.zig");
const params = @import("params.zig");
const settings = @import("settings.zig");
const effects = @import("effects.zig");
const Operation = status.Operation;
const Tip = status.Tip;
const FileOf = params.FileOf;
const MergeStrategy = params.MergeStrategy;
const ShellCans = settings.ShellCans;
const StateSettings = settings.StateSettings;
const RepositoryAlias = effects.RepositoryAlias;
const IssueState = @import("issues.zig").IssueState;
const WorkflowSource = @import("issues.zig").WorkflowSource;

/// Why continuing what waits is not offered: the reasons of the condition `canContinue`
/// (docs/adr/index.md#0178).
pub const ContinueWithheld = enum {
    /// No operation waits.
    nothingWaits,
    /// The conflicted files are those a command left that is over: nothing waits to be continued.
    conflictsLeft,
    /// Files are still conflicted.
    conflicted,
    /// A rebase stopped at an `edit` step, and a file git tracks is changed, which git would
    /// refuse to continue with, or amend the commit with
    /// (docs/adr/index.md#0168,
    /// docs/adr/index.md#0185).
    changesAtEditStop,
    /// A `git am` or a rebase that applies patches stopped at a patch that is not applied: there
    /// is nothing to commit, and the patch is skipped by its own action
    /// (docs/adr/index.md#0177,
    /// docs/adr/index.md#0181).
    patchNotApplied,
};

// Why an action of a control is not offered, by the condition of its `when`: the reasons the
// app core words for the control's help (docs/adr/0230-the-ui-machine-and-its-format.md). A
// global action's are given in the list of repositories over the blank slate too, with no
// repository open (`noRepository`). A call of the remote that runs, the user's or a task's, keeps
// the remote's actions out with `busy`, as GitHub Desktop's `networkActionInProgress` does. What
// needs HEAD on a branch with a commit is withheld on another `Tip` (`detached`, `unborn`), and
// while a rebase waits, which leaves HEAD detached, for that (`rebasing`).

/// Why Fetch is not offered: the condition `canFetch`.
pub const FetchWithheld = enum { noRepository, noRemote, busy };

/// Why Pull is not offered: the condition `canPull`.
pub const PullWithheld = enum {
    noRepository,
    noRemote,
    busy,
    rebasing,
    detached,
    unborn,
    unpublished,
    upToDate,
    ahead,
};

/// Why Push is not offered: the condition `canPush`.
pub const PushWithheld = enum { noRepository, rebasing, detached, unborn, busy, upToDate, behind, diverged };

/// Why the remote's button is not offered: the condition `canUseRemote`. On an unborn branch it
/// fetches, as GitHub Desktop's does.
pub const RemoteActionWithheld = enum { noRepository, busy, rebasing, detached };

/// Why stashing every change is not offered: the condition `changesOnBranch`. Files are
/// conflicted, or an operation waits, as GitHub Desktop's `hasConflicts` and `rebaseInProgress`
/// say; HEAD is detached, or on a branch without a commit, which has no stash (ADR 0247).
pub const StashWithheld = enum { noRepository, noChanges, conflicted, waiting, notOnBranch };

/// Why Create Patch… is not offered: the condition `changesPatchable`. No change is included,
/// files are conflicted, or an operation waits.
pub const ChangesPatchWithheld = enum { noRepository, nothingIncluded, conflicted, waiting };

/// Why Apply Patch… is not offered: the condition `patchApplicable`. Files are conflicted, or an
/// operation waits.
pub const ApplyPatchWithheld = enum { noRepository, conflicted, waiting };

/// Why stashing the files whose boxes are checked is not offered: the condition
/// `checkedStashable`. As `StashWithheld`, or no box is checked, or every one is, which Stash All
/// Changes stashes (docs/decisions.md).
pub const StashCheckedWithheld = enum {
    noRepository,
    noChanges,
    conflicted,
    waiting,
    notOnBranch,
    noneChecked,
    allChecked,
};

/// Why creating a branch is not offered: the condition `canCreateBranch`.
pub const CreateBranchWithheld = enum { noRepository, rebasing, unborn };

/// Why renaming the current branch is not offered: the condition `canRenameBranch`.
pub const RenameBranchWithheld = enum { noRepository, rebasing, detached, unborn, defaultPublished };

/// Why deleting the current branch is not offered: the condition `canDeleteBranch`.
pub const DeleteBranchWithheld = enum { noRepository, rebasing, detached, unborn, defaultBranch };

/// Why merging into, squashing into or rebasing the current branch is not offered: the conditions
/// `onBranchWithCommit` and `canRebaseBranch`. Something waits that git refuses to start them
/// beside, or runs them beside and drops (`waiting`).
pub const MergeWithheld = enum { noRepository, rebasing, detached, unborn, waiting };

/// Why the commit is not offered: the condition `canCommit`.
pub const CommitWithheld = enum {
    /// No changed file is included, and the commit is no amend and allows no empty one.
    nothingIncluded,
    conflicted,
};

/// Why merging the branch compared is not offered: the condition `canMergeCompared`.
pub const MergeComparedWithheld = enum { notComparing, waiting, nothingBehind, unrelated };

/// Why comparing the current branch with another is not offered: the history shows another branch,
/// or the repository has no branch but the current one. The condition `canCompareBranch`.
pub const CompareWithheld = enum { showsOther, noOtherBranch };

// The reasons of the items of the menu Commit, which act on the commits the history has selected
// (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md): commits are moved by the keyboard
// (`moving`), the history shows a branch not checked out (`otherBranch`), a comparison is shown
// (`comparing`), and no commit or several are selected (`notOne`). An operation waits, or
// conflicted files are left, which a reorder, a squash and a cherry-pick can't start beside, and a
// revert only the conflicted files (`waiting`).

/// The condition `oneCommitSelected`.
pub const OneCommitWithheld = enum { moving, notOne };

/// The condition `canCherryPick`.
pub const CherryPickWithheld = enum { moving, waiting, notOne };

/// The condition `oneCommitOfCurrentSelected`.
pub const RevertWithheld = enum { moving, waiting, otherBranch, notOne };

/// The condition `commitIsHead`: the commit selected is not the latest one, or none is.
pub const AmendWithheld = enum { moving, otherBranch, notHead };

/// The condition `commitIsNotHead`.
pub const CheckoutCommitWithheld = enum { moving, notOne, head };

/// The condition `commitNotPushed`.
pub const ResetWithheld = enum { moving, otherBranch, notOne, pushed };

/// The condition `entrySelected`, of the items of an entry of the reflog in the menu bar: no entry
/// is selected (`noEntry`).
pub const EntryWithheld = enum { noEntry };

/// The condition `canResetToEntry`: an operation waits, or conflicted files are left, which git
/// refuses a reset --keep beside (`waiting`).
pub const ResetToEntryWithheld = enum { waiting, noEntry };

/// The condition `canCommitFixup`: the commit is amended (`amending`), nothing is included to
/// commit (`nothingIncluded`), or a merge commit is the commit or after it up to HEAD, which an
/// autosquash writes no merge again past (`pastMerge`).
pub const FixupWithheld = enum { moving, waiting, otherBranch, notOne, amending, nothingIncluded, pastMerge };

/// The condition `canAutosquash`: the loaded commits of the current branch hold no `fixup!` or
/// `squash!` commit whose commit is among them (`noFixups`).
pub const AutosquashWithheld = enum { moving, waiting, otherBranch, noFixups };

/// The condition `canRestack`: what keeps a restack of the branch branch actions act on from
/// starting (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub const RestackWithheld = enum {
    noRepository,
    waiting,
    /// The branch is stacked on none.
    noParent,
    /// A branch of its line is checked out in another worktree.
    inWorktree,
    /// Every branch of its line is on its parent's tip.
    upToDate,
};

/// What the app core holds keeps a restack from starting, of the reasons of `RestackWithheld`: those
/// of the branch's line, where a repository is open and nothing waits.
pub const RestackHeld = enum { noParent, inWorktree, upToDate };

/// The condition `selectedCommitsReorderable`: a merge commit is among those selected or after
/// them up to HEAD.
pub const ReorderWithheld = enum {
    moving,
    waiting,
    otherBranch,
    comparing,
    fileHistory,
    byAuthor,
    searching,
    noneSelected,
    notRewritable,
};

/// The condition `canEditMessage`: the one commit named can't be written again, as a reorder
/// can't, or none is named.
pub const EditMessageWithheld = enum {
    moving,
    waiting,
    otherBranch,
    comparing,
    fileHistory,
    byAuthor,
    searching,
    notOne,
    afterMerge,
};

/// The condition `commitHasTag`.
pub const TagWithheld = enum { moving, notOne, untagged };

/// The condition `commitNotMerge`: git writes no patch of a merge.
pub const PatchWithheld = enum { moving, notOne, merge };

pub const App = struct {
    welcomeCompleted: bool,
    hasRepositories: bool,
    /// A window has a working tree open: the minute is posted while one has
    /// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
    repositoryOpen: bool = false,
    /// The app's saved state could not be loaded at start: the window the start opens shows why.
    startFailed: bool = false,
    /// What the shell can do, as the settings the app core was created with say (ADR 0175).
    can: ShellCans = .{},
    /// The pane Templates of the settings has a commit template selected, which − removes
    /// (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
    templateSelected: bool = false,
    /// The pane Repositories of the settings has a group selected, which − removes
    /// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
    groupSelected: bool = false,
    /// The sheet Custom Tools has a tool selected, which − removes
    /// (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
    customToolSelected: bool = false,
    /// The shell ships a command line tool, which Install Command Line Tool… links
    /// (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    commandLineTool: bool = false,
};

/// What a window is to show once it opened or came to the front for a request from outside GitDesk,
/// the command line tool's or a folder the Dock or `open` hands the app; none where it got no such
/// request, or showed it already
/// (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
pub const Arrival = enum {
    none,
    /// The working tree of the repository the request came from, a worktree of it or its own
    /// folder, which the window has not open: `Op.ArriveInWorktree` opens it, as Repository ›
    /// Worktrees does, before the window shows the rest.
    worktree,
    /// The history, of the branch checked out or of a branch the request named, or with a commit
    /// selected: `Op.Arrive` loads and selects it.
    history,
    /// The dialog that adds a repository, at a folder that is none of the list.
    addLocal,
    /// The dialog that clones a repository, at a URL.
    clone,
    /// The area Files, with the file the request named selected: `Op.ShowFiles` reads and
    /// selects it.
    files,
};

/// The live state of a window: its repository's, which the conditions read with `.window(…)`. A
/// window of the settings or of About has none open.
pub const WindowState = struct {
    /// A working tree is open in the window: its repository's, or a worktree of it.
    repositoryOpen: bool = false,
    /// The repositories that have an alias, and the window's, which the conditions of removing one
    /// look a repository up in.
    aliases: KnownAliases = .{},
    /// A clone, a create or an add of the window made, since its dialog opened, what another
    /// window has open, which came to the front: the dialog closes.
    made: bool = false,
    /// The dialog that creates a repository is open and names a folder that holds a repository
    /// GitDesk knows, which its field `name` says: the dialog offers to open it instead.
    createsKnown: bool = false,
    /// The repository the window was opened for couldn't be opened: its folder is gone, or holds
    /// no repository.
    missing: bool = false,
    /// What the window is to show for a request from outside GitDesk.
    arrival: Arrival = .none,
    /// The area Files shows the files of a commit a commit's menu named, not HEAD's.
    filesAtCommit: bool = false,
    /// A repository is open and the window holds none of HEAD's files, or those of another commit
    /// than HEAD is now: an issue's text completes and refers to the changed files alone.
    headTreeWanted: bool = false,
    repo: Repo,
    selection: Selection,
    history: History,
    filter: Filter = .{},
    issues: IssuesLive = .{},
};

/// What the area Issues says of the issue selected, which Close Issue and Reopen Issue read
/// (docs/adr/0286-issues-are-an-area-of-the-window.md).
pub const IssuesLive = struct {
    /// Open or closed; null while no issue the issues read hold is selected.
    selected: ?IssueState = null,
    /// A sub-issue of it, or of one under it, is open: git-native-issuez closes it not.
    openSubIssues: bool = false,
    /// Its parent, or one above that, is closed: git-native-issuez opens it not again.
    closedAbove: bool = false,
    /// Where the workflow states of the issues read come from, which Edit Columns reads; null
    /// while none were read.
    workflowSource: ?WorkflowSource = null,
};

/// Why Edit Columns is not offered: the condition `canEditColumns`.
pub const EditColumnsWithheld = enum {
    /// The issues are not read yet, nor where their workflow states come from.
    unread,
    /// git's config sets the workflow states, which overrides `.gitissuez`.
    overridden,
};

/// Why Close Issue is not offered: the condition `canCloseIssue`.
pub const CloseIssueWithheld = enum { noIssue, closed, openSubIssues };

/// Why Reopen Issue is not offered: the condition `canReopenIssue`.
pub const ReopenIssueWithheld = enum { noIssue, open, closedAbove };

/// Why Sync Issues is not offered: the condition `canSyncIssues`.
pub const SyncIssuesWithheld = enum { noRemote, busy };

/// The repositories shown under an alias, by their path, and the one open, as the conditions of
/// removing an alias read them
/// (docs/adr/index.md#0172).
pub const KnownAliases = struct {
    /// The current repository; null while none is open.
    open: ?[]const u8 = null,
    held: []const RepositoryAlias = &.{},

    /// Whether the repository at `path` has an alias.
    pub fn has(known: KnownAliases, path: []const u8) bool {
        for (known.held) |alias| if (std.mem.eql(u8, alias.repository, path)) return true;
        return false;
    }

    /// Whether a repository is open and has an alias.
    pub fn openHasOne(known: KnownAliases) bool {
        return known.has(known.open orelse return false);
    }
};

pub const RemoteStatus = enum { noRemote, unpublishedBranch, upToDate, ahead, behind, diverged, busy };

/// What the remote's button does when it is clicked: the way `RemoteAction.Route` takes.
pub const RemoteAction = enum {
    /// Opens the repository settings, where the URL of a remote is entered.
    addRemote,
    publish,
    push,
    pull,
    fetch,
};

pub const Repo = struct {
    remoteStatus: RemoteStatus,
    hasChanges: bool,
    /// The status has a change of a file git tracks: one whose kind is not `untracked`
    /// (docs/adr/index.md#0185).
    hasTrackedChanges: bool,
    hasIncludedChanges: bool,
    /// A changed file is left out of the next commit: its box is not checked.
    hasExcludedChanges: bool,
    allowEmptyCommit: bool,
    amending: bool,
    canUndoCommit: bool,
    /// The current branch has a stash (`Status.stash`).
    hasStash: bool,
    /// The review of the branches has a branch picked that it lists (docs/decisions.md).
    reviewPicked: bool = false,
    /// What HEAD is on. Only a branch that has a commit has a stash
    /// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
    tip: Tip = .unborn,
    /// A pull of the current branch rebases it (`Status.pullRebases`).
    pullRebases: bool = false,
    branchIsDefault: bool,
    /// The branch that branch actions act on (the one of the open BranchContextMenu, else the
    /// current one) is the default branch.
    actsOnDefaultBranch: bool,
    /// What keeps a restack of the branch that branch actions act on from starting; null where
    /// nothing does (`RestackHeld`).
    restack: ?RestackHeld = null,
    /// A restack of that branch writes again a branch of its line that a remote has: it warns of
    /// the force push it requires.
    restackRewritesUpstream: bool = false,
    /// The repository is set up for git-flow (`Status.gitFlow`)
    /// (docs/adr/0300-branches-follow-a-workflow.md).
    gitFlowSetUp: bool = false,
    /// The kind of git-flow's the branch that branch actions act on is of, which a Finish
    /// finishes; null for a branch of none, or where git-flow is not set up.
    gitFlowKind: ?status.GitFlowKind = null,
    /// The branch selected, the one of the open BranchContextMenu or RemoteBranchContextMenu, else
    /// the one the history shows, is the current one, which a remote's branch never is; null while
    /// none is
    /// (docs/adr/index.md#0215).
    selectedIsCurrent: ?bool = null,
    branchPublished: bool,
    /// The rebase onto the base the rebase dialog holds writes again a commit the upstream of the
    /// current branch holds, or it can't be told: it warns of the force push it requires
    /// (docs/decisions.md).
    rebaseRewritesUpstream: bool = false,
    /// An amend of HEAD writes again a commit a remote holds: the upstream, or without one a
    /// remote's branch. It warns of the force push it requires (docs/decisions.md).
    amendRewritesPushed: bool = false,
    hasRemote: bool,
    operation: ?Operation = null,
    /// A rebase waits at an `edit` step (`Status.editing`).
    editing: bool = false,
    /// A `git am` or a rebase that applies patches waits at a patch that is not applied
    /// (`Status.patchNotApplied`).
    patchNotApplied: bool = false,
    /// A file is conflicted, resolved by hand or not: git holds its conflict, and stashes nothing.
    conflicted: bool,
    /// A conflicted file is not resolved by hand (`Conflict.resolvedByHand`): neither a continue
    /// nor a commit is offered.
    unresolved: bool = false,
    /// The status after a command couldn't be read: what is shown is from before it
    /// (docs/adr/index.md#0137).
    statusUnread: bool = false,
};

pub const Selection = struct {
    /// How many commits the history has selected, which Commit › Reorder acts on where no menu
    /// names a commit (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
    commits: u32 = 0,
    /// The commits selected can be written again by a reorder, every one of them.
    commitsRewritable: bool = false,
    /// The kind of the file whose diff is shown, which says the view that shows it; null while
    /// none is. A diff's actions are offered in that view alone
    /// (docs/adr/index.md#0102).
    diffOf: ?FileOf = null,
    /// The diff shown has lines of its file it doesn't show.
    diffCanExpand: bool,
    /// The diff shown was asked for whole, by `diff.expandWholeFile`: the lines it shows around
    /// its hunks can be hidden again.
    diffExpandedWhole: bool = false,
    /// Text of the diff shown is selected: a selection of a character or more, not a place
    /// between two, which a click in a text view puts the insertion point at.
    diffTextSelected: bool = false,
    /// The lines of the diff shown can be picked: included one by one, and discarded. Only of a
    /// change of the working tree (`DiffView.selectable`).
    diffSelectable: bool = false,
    /// The diff shown is of a file of one commit (`DiffOf.commit` of one sha): the menu of its
    /// gutter names that commit
    /// (docs/adr/index.md#0190).
    diffOfOneCommit: bool = false,
    /// The diff shown is of an image, with its old and its new version (`ImageDiffView.compare`).
    imagesCompared: bool = false,
    /// The history shows the details of one commit, with a description.
    descriptionShown: bool = false,
    /// That description has its button: it is expanded, or longer than its box collapsed.
    descriptionToggles: bool = false,
};

pub const History = struct {
    comparing: bool,
    hasMore: bool,
    /// The history lists the commits a search found: they are not reordered, which takes the
    /// whole history.
    searching: bool = false,
    /// The history lists the commits that changed a file, which its button Show All Commits ends;
    /// a search of them is `searching` too.
    ofFile: bool = false,
    /// The history lists the commits of one person, which `history.author.clear` ends; it is
    /// `searching` too.
    byAuthor: bool = false,
    /// The history shows a branch the sidebar selected that is not checked out: its commits are
    /// offered what leaves the current branch as it is
    /// (docs/adr/index.md#0215).
    showsOther: bool = false,
    /// The repository has a local branch besides the current one, which a comparison can be with.
    hasOtherBranch: bool = false,
    /// The history shows a branch the sidebar selected, the one checked out included: the area
    /// History is not the one shown, and `area.select` of it goes back to it
    /// (docs/adr/index.md#0222).
    showsBranch: bool = false,
    /// The local branch the history is of: the branch the sidebar selected, else the current one,
    /// in a comparison too; null for a remote's branch. Commits dropped on its row stay where they
    /// are, those of the compared branch among them, as in GitHub Desktop (docs/decisions.md,
    /// docs/adr/index.md#0215).
    branch: ?[]const u8 = null,
    /// A comparison is shown, and the compared branch has commits the current one hasn't: a merge
    /// of it brings something.
    compareBehind: bool = false,
    /// A comparison is shown with a branch that has no commit in common with the current one, as
    /// git's merge-tree read it: git refuses to merge it, and rebases onto it.
    compareUnrelated: bool = false,
    /// How the comparison's button brings the compared branch in: a rebase over changes asks to
    /// stash them first (docs/adr/index.md#0210).
    mergeStrategy: MergeStrategy = .merge,
    /// Commits are moved by the keyboard: `reorder.drop` and `reorder.cancel` are offered, and
    /// neither a drag nor a commit's menu is
    /// (docs/adr/index.md#0184).
    moving: bool = false,
    /// The place of the move can go one row towards the newest commit, or towards the oldest:
    /// it stays among the loaded commits that can be written again.
    placeUp: bool = false,
    placeDown: bool = false,
    /// The place of the move is just after one of the commits moved: a drop there moves nothing.
    placeByMoved: bool = false,
    /// The rebase onto the compared branch writes again a commit the upstream of the current
    /// branch holds, or it can't be told: it warns of the force push it requires
    /// (docs/decisions.md).
    compareRebaseRewritesUpstream: bool = false,
    /// A drop of the commits moved, at their place, writes again a commit the upstream holds, or
    /// it can't be told; false while none are moved.
    moveRewritesUpstream: bool = false,
    /// The loaded commits of the current branch hold a `fixup!` or a `squash!` commit whose commit
    /// is among them, which an autosquash folds in (`fixups.zig`).
    autosquash: bool = false,
    /// The autosquash writes again a commit the upstream holds, or it can't be told.
    autosquashRewritesUpstream: bool = false,
};

/// What the filter of the changed files hides, which the app core keeps
/// (docs/adr/index.md#0153).
pub const Filter = struct {
    /// An option of the filter is on.
    optionOn: bool = false,
    /// The working tree has changes, the filter holds something, and no file shows.
    hidesEveryFile: bool = false,
    /// A file the next commit includes, whole or in part, doesn't show.
    hidesIncluded: bool = false,
};

/// The live state of the app, which the conditions read with `.state(…)`: what is no window's.
pub const State = struct {
    app: App,
    settings: StateSettings,
};
