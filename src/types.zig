//! The types of the values GitDesk's machine describes (machine.zig): the
//! live state, the params and the view model of a view, the items of its
//! lists, the payload of an action, the request and the subject of an
//! operation, the request, the result and the progress of an effect, the
//! data of a notification, and the fields of a form.
//!
//! What a type can't say, such as a path that must not be empty, the app core
//! checks.

const std = @import("std");
const uim = @import("uim");
const texts = @import("texts.zig");

pub const Path = struct {
    path: []const u8,

    /// The extension of the file, with its dot: `.txt` of `docs/notes.txt`. A
    /// file without a dot, or whose only dot starts or ends its name, has none.
    pub fn extension(p: Path) ?[]const u8 {
        const whole = std.mem.trimEnd(u8, p.path, "/");
        const file = if (std.mem.findScalarLast(u8, whole, '/')) |slash| whole[slash + 1 ..] else whole;
        const dot = std.mem.findScalarLast(u8, file, '.') orelse return null;
        return if (dot == 0 or dot + 1 == file.len) null else file[dot..];
    }

    /// The folder the file is in, with the slash after it: `docs/api/` of `docs/api/notes.txt`.
    /// A file at the top of the working tree has none. The folder and the name make the path.
    pub fn folder(p: Path) ?[]const u8 {
        const slash = std.mem.findScalarLast(u8, p.path, '/') orelse return null;
        return p.path[0 .. slash + 1];
    }

    /// The name of the file, without its folder: `notes.txt` of `docs/api/notes.txt`.
    pub fn name(p: Path) []const u8 {
        const slash = std.mem.findScalarLast(u8, p.path, '/') orelse return p.path;
        return p.path[slash + 1 ..];
    }
};

/// What kind of file a diff is of, and so which main view shows it: a change of the working
/// tree in `ChangesView`, a file of the selected commits in `HistoryView`, a file of the stash in
/// `StashView`.
pub const FileOf = enum { working, commit, stash };

pub const Branch = struct {
    branch: []const u8,
};

/// A branch of a remote, as a row of the sidebar's Remote Branches names it: the remote, and the
/// name the remote gives it, `feature/login` of `refs/remotes/origin/feature/login`
/// (docs/adr/index.md#0215).
pub const RemoteBranch = struct {
    remote: []const u8,
    branch: []const u8,
};

pub const Commit = struct {
    sha: []const u8,
};

/// Rows of the diff of a file, as the list `diffLines` has them: `from` to `to`, the first row of
/// the list being 1 (docs/adr/index.md#0112).
pub const LineRange = struct {
    path: []const u8,
    from: u32,
    to: u32,
};

/// Rows of the diff of a file of the commit `sha`, as `LineRange` has them.
pub const CommitLines = struct {
    sha: []const u8,
    path: []const u8,
    from: u32,
    to: u32,
};

/// The params of the menu of a diff's gutter: the rows it was opened on, and over the diff of a
/// commit that commit
/// (docs/adr/index.md#0166).
pub const GutterParams = struct {
    path: []const u8,
    from: u32,
    to: u32,
    sha: ?[]const u8 = null,
};

pub const Hunk = struct {
    path: []const u8,
    hunk: u32,
};

/// A commit of the history. The executors of `Git.Status` and `Git.Log` read what git says of it;
/// the app core adds what a view shows of it, `selected` and `byline`, in what the history lists
/// (docs/adr/index.md#0097).
pub const CommitInfo = struct {
    sha: []const u8,
    summary: []const u8,
    /// A branch of a remote holds it. Without a remote, or before a fetch, none does.
    pushed: bool,
    tags: []const []const u8,
    /// A view marks it as not pushed: no branch of a remote holds it, and the repository has a
    /// remote to push it to. A result leaves it false
    /// (docs/adr/index.md#0147).
    unpushed: bool = false,
    /// Who wrote it, and when; null where the executor read none.
    author: ?Author = null,
    /// The message after the summary, without the blank line between them; null for none.
    description: ?[]const u8 = null,
    /// It has more than one parent. A reorder or a squash writes no merge again
    /// (docs/adr/index.md#0108).
    merge: bool = false,
    /// The commit is one of those selected in the history. A result leaves it false.
    selected: bool = false,
    /// A reorder or a squash can write it again: neither it nor a commit after it up to HEAD is a
    /// merge. A shell starts no reorder or squash of a commit without it, and squashes none into
    /// one. A result leaves it false.
    rewritable: bool = false,
    /// Who wrote it and how long ago, in words, from seven days on the date in the author's time
    /// zone: "Ada Lovelace · 3 hours ago", "Ada Lovelace · 2026-11-17 14:03"
    /// (docs/adr/index.md#0152). Null in a result, and where the
    /// author is not known.
    byline: ?[]const u8 = null,
    /// The initials of the author's name, for an avatar: "AL" of "Ada Lovelace". Null in a
    /// result, and where the author is not known or the name is blank.
    initials: ?[]const u8 = null,
};

/// Who wrote a commit, and when, as git keeps it.
pub const Author = struct {
    name: []const u8,
    email: []const u8,
    /// When it was written: seconds since 1970-01-01 00:00 UTC.
    time: i64,
    /// The author's time zone then, in minutes east of UTC: 60 for +0100.
    offset: i16 = 0,
};

/// The kind of a change a person sees: of a row of the changes view, and of a file of a commit or
/// of the stash
/// (docs/adr/index.md#0186).
pub const ChangeKind = enum { new, modified, deleted };

/// What git's status says of a changed path against the last commit and the index
/// (docs/adr/index.md#0186).
pub const StatusKind = enum {
    /// A file git doesn't track.
    untracked,
    /// A file the index has and the last commit has not: added whole or some of its lines, or
    /// with intent only (`git add -N`).
    added,
    modified,
    deleted,

    /// The kind a person sees of it: a file untracked or added is new.
    pub fn seen(kind: StatusKind) ChangeKind {
        return switch (kind) {
            .untracked, .added => .new,
            .modified => .modified,
            .deleted => .deleted,
        };
    }
};

/// A change of the working tree, as the status lists it.
pub const Change = struct {
    path: []const u8,
    kind: StatusKind,
};

/// A file of a commit or of the stash, and how it was changed.
pub const ChangedFile = struct {
    path: []const u8,
    kind: ChangeKind,
};

/// Why a repository has conflicted files, or waits to be continued
/// (docs/adr/index.md#0071).
pub const Operation = enum {
    merge,
    rebase,
    cherryPick,
    revert,
    /// A `git am` that stopped at a patch: the head side is the current branch, the incoming
    /// side the patch
    /// (docs/adr/index.md#0168).
    am,
    /// Conflicted files a command left that is over, such as a stash pop:
    /// nothing waits to be continued or aborted, and resolving the last one ends it
    /// (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
    conflictsLeft,
};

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
// repository open (`noRepository`). A call of the remote that runs keeps Fetch, Pull and Push out
// by itself, with no reason.

/// Why Fetch is not offered: the condition `canFetch`.
pub const FetchWithheld = enum { noRepository, noRemote };

/// Why Pull is not offered: the condition `canPull`.
pub const PullWithheld = enum { noRepository, noRemote, unpublished, upToDate, ahead };

/// Why Push is not offered: the condition `canPush`.
pub const PushWithheld = enum { noRepository, upToDate, behind, diverged };

/// Why stashing every change is not offered: the condition `changesOnBranch`. HEAD is detached,
/// or on a branch without a commit, which has no stash (ADR 0247).
pub const StashWithheld = enum { noRepository, noChanges, notOnBranch };

/// Why deleting the current branch is not offered: the condition `actsOnNonDefaultBranch`.
pub const DeleteBranchWithheld = enum { noRepository, defaultBranch };

/// Why the commit is not offered: the condition `canCommit`.
pub const CommitWithheld = enum {
    /// No changed file is included, and the commit is no amend and allows no empty one.
    nothingIncluded,
    conflicted,
};

/// Why merging the branch compared is not offered: the condition `canMergeCompared`.
pub const MergeComparedWithheld = enum { notComparing, nothingBehind };

/// Why what acts on the current branch's history is not offered while the history shows another
/// branch: the condition `notShowingOther`.
pub const OtherBranchWithheld = enum { showsOther };

// The reasons of the items of the menu Commit, which act on the commits the history has selected
// (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md): commits are moved by the keyboard
// (`moving`), the history shows a branch not checked out (`otherBranch`), a comparison is shown
// (`comparing`), and no commit or several are selected (`notOne`).

/// The condition `oneCommitSelected`.
pub const OneCommitWithheld = enum { moving, notOne };

/// The condition `oneCommitOfCurrentSelected`.
pub const RevertWithheld = enum { moving, otherBranch, notOne };

/// The condition `commitIsHead`: the commit selected is not the latest one, or none is.
pub const AmendWithheld = enum { moving, otherBranch, notHead };

/// The condition `commitIsNotHead`.
pub const CheckoutCommitWithheld = enum { moving, notOne, head };

/// The condition `commitNotPushed`.
pub const ResetWithheld = enum { moving, otherBranch, notOne, pushed };

/// The condition `selectedCommitsReorderable`: a merge commit is among those selected or after
/// them up to HEAD.
pub const ReorderWithheld = enum { moving, otherBranch, comparing, noneSelected, notRewritable };

/// The condition `commitHasTag`.
pub const TagWithheld = enum { moving, notOne, untagged };

/// How many commits a page of the history holds. A status carries the first
/// page, and `Op.LoadHistory` asks for the next ones.
pub const page_size = 50;

/// What `Status.branch` holds while HEAD is detached: a name git reads as the commit, which git
/// gives no branch.
pub const detached_head = "HEAD";

pub const Status = struct {
    /// A git status snapshot is versioned: the executor of `Git.Status` numbers the snapshots it
    /// reads, and a higher version is newer.
    version: u64,
    /// The path of the repository; this identifies it.
    repository: ?[]const u8 = null,
    branch: []const u8,
    defaultBranch: []const u8,
    branches: []const []const u8,
    published: []const []const u8,
    remote: bool,
    /// The remote that fetch, pull and push of the branch use: the one its config names, else
    /// `origin`, else the first there is
    /// (docs/adr/index.md#0148). Null without a
    /// remote, and where the executor read none.
    remoteName: ?[]const u8 = null,
    ahead: u32,
    behind: u32,
    /// How many tags made in GitDesk wait for the next push: the app core counts them, and the
    /// executor leaves 0, since it knows none of them
    /// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    unpushedTags: u32,
    /// Of the tags the read asked about (`StatusRead.tags`), those the repository lacks: deleted
    /// outside GitDesk, they wait for no push.
    goneTags: []const []const u8 = &.{},
    /// When the repository was last fetched: the time git last wrote its `FETCH_HEAD`, in seconds
    /// since 1970-01-01 00:00 UTC, by GitDesk or outside it. Null where git has not fetched
    /// (docs/adr/index.md#0152).
    lastFetched: ?i64 = null,
    /// A pull of the current branch rebases it, as `branch.<name>.rebase`, else `pull.rebase`, of
    /// git's config says, and git's rebase stashes no change itself (`rebase.autoStash`): git
    /// refuses it over a change of a file it tracks. False on a detached HEAD.
    pullRebases: bool = false,
    changes: []const Change,
    /// The current branch has a stash: the newest entry of git's stack whose message names it with
    /// GitHub Desktop's marker, `!!GitHub_Desktop<branch>`. A detached HEAD and a branch without a
    /// commit have none
    /// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
    stash: bool,
    /// The files the current branch's stash holds, its untracked ones among them; empty without one.
    stashFiles: []const ChangedFile = &.{},
    operation: ?Operation = null,
    /// A rebase waits, and the step it stopped at is an `edit`: it waits for the commit to be
    /// changed, and is continued and given up as a rebase
    /// (docs/adr/index.md#0168).
    editing: bool = false,
    /// A `git am` or a rebase that applies patches waits, no file is conflicted, and the index
    /// holds what HEAD has: none of the changes of the patch it stopped at are applied, whether it
    /// didn't apply or each conflict was resolved to the branch's side
    /// (docs/adr/index.md#0177,
    /// docs/adr/index.md#0181).
    patchNotApplied: bool = false,
    /// The subject of the patch a `git am` or a rebase that applies patches stopped at, the one git
    /// would commit it with, for a rebase the subject of the commit picked: the first line of
    /// `rebase-apply/final-commit`. Null while neither waits, and where it can't be read.
    patch: ?[]const u8 = null,
    /// The branch a rebase that waits rebases, as git keeps it in `head-name` of `rebase-merge`
    /// or `rebase-apply`, without `refs/heads/`: what the conflicts dialog names its incoming side
    /// by. Null while no rebase waits, where it started on a detached HEAD, and where it can't be
    /// read
    /// (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
    rebasedBranch: ?[]const u8 = null,
    /// The one local branch whose tip is the commit a merge that waits brings, `MERGE_HEAD`: what
    /// the conflicts dialog names its incoming side by. Null while no merge waits, for a squash
    /// merge, which keeps no `MERGE_HEAD`, and where no branch or several are at that commit
    /// (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
    mergedBranch: ?[]const u8 = null,
    /// The conflicted files, each with what each side did to it.
    conflicts: []const Conflict,
    /// The files whose conflict was resolved and git still holds, by path, which undoing makes
    /// conflicted again: read only while an operation waits or conflicts are left, and empty
    /// otherwise. A file conflicted again is not among them
    /// (docs/adr/index.md#0173).
    resolved: []const []const u8 = &.{},
    /// The newest commits, the first page of `page_size`; commits[0] is HEAD.
    commits: []const CommitInfo,
    totalCommits: u32,
    /// The working trees of the repository, as `git worktree list` lists them: the main one first,
    /// then the linked ones. The one the status is read in has the path `repository` names.
    /// Empty where the executor read none
    /// (docs/adr/index.md#0117).
    worktrees: []const WorktreeInfo = &.{},
    /// The branches of the remotes as the last fetch, push or publish of each saw them, in the
    /// order of their full refs, byte by byte, as git sorts refs: `refs/remotes/<remote>/<name>`.
    /// The ref `refs/remotes/<remote>/HEAD` is none of them; it marks the branch it names
    /// (docs/adr/index.md#0215).
    remoteBranches: []const RemoteBranchInfo = &.{},
    /// Every local branch with a commit but the current one, in git's order, with the commits it
    /// and HEAD have that the other hasn't, as GitHub Desktop's `getAheadBehind` counts them for the
    /// rows of its comparison: empty while HEAD has no commit. The read counts only the branches
    /// whose tip `StatusRead.counted` doesn't name with HEAD, and answers the counts it names of
    /// the others.
    branchCounts: []const BranchCount = &.{},

    /// Whether the file at `path` is conflicted.
    pub fn conflicted(s: Status, path: []const u8) bool {
        for (s.conflicts) |c| if (std.mem.eql(u8, c.path, path)) return true;
        return false;
    }
};

/// What one side of a conflict did to the file, as the two letters of an unmerged entry of
/// `git status --porcelain=v2` say
/// (docs/adr/index.md#0167). A side that has
/// no version of the file deleted it: taking it removes the file.
pub const SideChange = enum { modified, added, deleted };

/// A conflicted file of a status: its path, and what each side did to it
/// (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
pub const Conflict = struct {
    path: []const u8,
    /// What HEAD holds, git's ours, stage 2: in a rebase, the base.
    head: SideChange,
    /// What the operation brings in, git's theirs, stage 3: in a rebase, the commit applied.
    incoming: SideChange,
};

/// A working tree of a repository, as git keeps it: the main one, whose folder holds the
/// repository, or a linked one, which `git worktree add` made.
pub const WorktreeInfo = struct {
    /// Its folder, absolute: what names the worktree (`Worktree`).
    path: []const u8,
    /// The branch it has checked out; null for a detached HEAD.
    branch: ?[]const u8 = null,
    /// The sha of the commit it has checked out; null on a branch without a commit.
    head: ?[]const u8 = null,
    /// The main worktree.
    main: bool = false,
    /// git keeps it from being removed or pruned until it is unlocked.
    locked: bool = false,
    /// Its folder is gone: git forgets it at the next prune.
    prunable: bool = false,
};

/// A branch of a remote, as the status lists it.
pub const RemoteBranchInfo = struct {
    /// The remote, as `git remote` lists it: the longest of those whose name starts the ref, so a
    /// remote whose name has a slash is cut right.
    remote: []const u8,
    /// The name the remote gives it: what its ref has after `refs/remotes/<remote>/`.
    branch: []const u8,
    /// The remote's HEAD names it: it is the remote's default branch.
    head: bool = false,
    /// The local branch whose upstream it is: the current one if it is, else the first by name;
    /// null where none is.
    trackedBy: ?[]const u8 = null,
};

/// How many commits HEAD and a branch each have that the other hasn't.
pub const AheadBehind = struct {
    /// The commits HEAD has that the branch hasn't.
    ahead: u32,
    /// The commits the branch has that HEAD hasn't.
    behind: u32,
};

/// A local branch of a status, its tip, and how it stands to HEAD.
pub const BranchCount = struct {
    branch: []const u8,
    /// The sha of the commit it points to, which with HEAD's is what the counts are of.
    tip: []const u8,
    /// Null where git couldn't count them.
    counts: ?AheadBehind = null,
};

/// The counts against the commit `head` the app core holds, by the tips of the branches, which a
/// status read answers as they are and counts again only once HEAD is another commit.
pub const Counted = struct {
    head: ?[]const u8 = null,
    tips: []const TipCount = &.{},
};

/// The counts of a branch whose tip is `tip`.
pub const TipCount = struct {
    tip: []const u8,
    counts: AheadBehind,
};

/// What two branches have that the other hasn't: the commits of each, newest first, as the
/// history lists them (docs/adr/index.md#0116).
pub const Compared = struct {
    /// The commits the branch has that the compared one hasn't.
    ahead: []const CommitInfo,
    /// The commits the compared branch has that the branch hasn't.
    behind: []const CommitInfo,
};

/// What a call acts on. The runtime runs the calls of one subject one at a
/// time, so the steps of one call never interleave with those of another of
/// its subject.
pub const Subject = struct {
    /// The working tree of the repository, which identifies it.
    repository: ?[]const u8 = null,
    /// The call reads or writes git's global config, which is no repository's.
    globalConfig: bool = false,
};

/// What a shell creates the core with; not the app's settings, which are
/// `StateSettings` and the core's own. The core reads nothing of the process it runs in: what it uses
/// of the shell's environment is a field here (docs/architecture-core-abi.md).
pub const CoreSettings = struct {
    /// The folder of the app's state, absolute: where the shell's platform
    /// keeps the data of an app.
    stateDir: []const u8,
    /// The git program, by its absolute path. The core starts this file and
    /// searches no path for it.
    git: []const u8,
    /// What git and the programs it starts run with.
    gitEnvironment: GitEnvironment,
    /// What the shell can do of what a shell may lack. A case it doesn't name is one it can't, and
    /// the core offers no action that needs it; a case named twice is named once
    /// (docs/adr/index.md#0175).
    can: []const ShellCan = &.{},
    /// The askpass helper GitDesk ships, by its absolute path; null where there is none. git and
    /// ssh start it to ask for a password, a passphrase or whether to trust a host, and the effect
    /// that runs the command ends with the question
    /// (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md). With null, git asks nothing and
    /// fails as it does in no terminal.
    askpass: ?[]const u8 = null,
};

/// Something a shell may lack, which an effect of the shell's needs: a case of `CoreSettings.can`.
/// Opening a web page or a file, git's config among them, is no case: every shell can.
pub const ShellCan = enum {
    /// The `chooser` of `External.Open`: a chooser of the program a folder opens with.
    chooseProgram,
};

/// Whether the shell can, for each case of `ShellCan`: what the live state says of them.
pub const ShellCans = std.enums.EnumFieldStruct(ShellCan, bool, false);

/// The variables git and the programs it starts get, each from a variable of
/// the shell's environment. A field that is null leaves its variable out. A
/// field of one platform only is ignored on the others; the comment of each
/// says which variable of which platform it is, and the core sets the same.
pub const GitEnvironment = struct {
    /// `PATH`, on every platform: where git finds the programs it starts,
    /// such as ssh, a credential helper, gpg and hooks.
    searchPath: ?[]const u8 = null,
    /// `HOME`, on every platform: where git finds the global config.
    home: ?[]const u8 = null,
    /// The user's login name: `USER` on macOS and Linux, `USERNAME` on Windows.
    user: ?[]const u8 = null,
    /// The folder for temporary files: `TMPDIR` on macOS and Linux, `TEMP`
    /// and `TMP` on Windows.
    tempDir: ?[]const u8 = null,
    /// `SSH_AUTH_SOCK`, on every platform: the socket of the SSH agent.
    sshAgentSocket: ?[]const u8 = null,
    /// `XDG_CONFIG_HOME`, on every platform: the other place of the global config.
    xdgConfigHome: ?[]const u8 = null,
    /// `GIT_CONFIG_NOSYSTEM`, on every platform: set, git reads no system config, such as
    /// the one beside Apple's git (ADR 0250).
    noSystemConfig: ?[]const u8 = null,
    /// `USERPROFILE`, on Windows only: the user's folder.
    userProfile: ?[]const u8 = null,
    /// `APPDATA`, on Windows only.
    appData: ?[]const u8 = null,
    /// `LOCALAPPDATA`, on Windows only.
    localAppData: ?[]const u8 = null,
    /// `SYSTEMROOT`, on Windows only: the folder of Windows.
    systemRoot: ?[]const u8 = null,
    /// `PROGRAMDATA`, on Windows only: where Git for Windows keeps a config.
    programData: ?[]const u8 = null,
};

pub const Progress = struct {
    phase: ?[]const u8 = null,
    percent: ?f64 = null,
};

/// A concurrent request failed, and no dialog says so. Which call failed, and
/// with which error, the app core keeps (`Failure`, src/app.zig).
pub const Notice = struct {
    /// What failed and why, in the app's words: "Couldn't load the diff: …".
    text: []const u8,
};

/// The view model of a view that shows nothing of its own.
pub const ViewModel = struct {
    notice: ?Notice = null,
};

// The fields of the forms. A form opens with the `initial` of its type, or with every field
// null (`uim.FormStore`). The fields type of a dialog's form labels each field (ADR 0076), and
// forms of one fields type have the same labels; the header has `gd_<Form>_label(field)`. The
// title and the buttons of a dialog are its model's.

/// Where a form that makes a repository proposes to put it.
pub const default_folder = "~/Documents/GitDesk";

pub const IdentityFields = struct {
    name: ?[]const u8 = null,
    email: ?[]const u8 = null,

    pub const initial: IdentityFields = .{ .name = "", .email = "" };

    pub fn label(field: std.meta.FieldEnum(IdentityFields)) []const u8 {
        return switch (field) {
            .name => "Name",
            .email => "Email",
        };
    }
};

pub const NameFields = struct {
    name: ?[]const u8 = null,

    pub const initial: NameFields = .{ .name = "" };

    pub fn label(field: std.meta.FieldEnum(NameFields)) []const u8 {
        return switch (field) {
            .name => "Name",
        };
    }
};

pub const PathFields = struct {
    path: ?[]const u8 = null,

    pub const initial: PathFields = .{ .path = "" };

    pub fn label(field: std.meta.FieldEnum(PathFields)) []const u8 {
        return switch (field) {
            .path => "Local Path",
        };
    }
};

pub const CloneFields = struct {
    source: ?[]const u8 = null,
    path: ?[]const u8 = null,

    pub const initial: CloneFields = .{ .source = "", .path = default_folder };

    pub fn label(field: std.meta.FieldEnum(CloneFields)) []const u8 {
        return switch (field) {
            .source => "URL",
            .path => "Local Path",
        };
    }
};

/// The fields of the repository settings, which open with what the repository has
/// (docs/adr/index.md#0121).
pub const RemoteFields = struct {
    /// The URL of `origin`; blank removes it.
    remoteUrl: ?[]const u8 = null,
    /// What `.gitignore` at the top of the working tree holds.
    ignored: ?[]const u8 = null,
    /// Whose name and email the commits of the repository have.
    gitConfig: ?GitConfigScope = null,
    /// The name and email of the repository's own config, while `gitConfig` is `local`.
    name: ?[]const u8 = null,
    email: ?[]const u8 = null,

    pub const initial: RemoteFields = .{
        .remoteUrl = "",
        .ignored = "",
        .gitConfig = .global,
        .name = "",
        .email = "",
    };

    pub fn label(field: std.meta.FieldEnum(RemoteFields)) []const u8 {
        return switch (field) {
            .remoteUrl => "Primary Remote Repository (origin)",
            .ignored => "Ignored Files",
            .gitConfig => "Git Config",
            .name => "Name",
            .email => "Email",
        };
    }
};

/// Which git config names the author of a repository's commits.
pub const GitConfigScope = enum {
    global,
    local,

    /// The choice as the repository settings offer it.
    pub fn text(scope: GitConfigScope) []const u8 {
        return switch (scope) {
            .global => "Use my global Git config",
            .local => "Use a local Git config",
        };
    }
};

/// The params of the repository settings: they were opened to give the repository a remote, and
/// publish the current branch to it once it is saved.
pub const RepositorySettingsParams = struct {
    publishBranch: ?bool = null,
};

pub const AliasFields = struct {
    alias: ?[]const u8 = null,

    pub const initial: AliasFields = .{ .alias = "" };

    pub fn label(field: std.meta.FieldEnum(AliasFields)) []const u8 {
        return switch (field) {
            .alias => "Alias",
        };
    }
};

/// The fields of the dialog that signs in to a remote over HTTPS for git: the username, filled in
/// where the URL names it, and the password, a secret
/// (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
pub const SignInFields = struct {
    username: ?[]const u8 = null,
    password: ?uim.Secret = null,

    pub fn label(field: std.meta.FieldEnum(SignInFields)) []const u8 {
        return switch (field) {
            .username => "Username",
            .password => "Password",
        };
    }
};

/// The field of the dialog that asks for the passphrase of an SSH key, a secret.
pub const PassphraseFields = struct {
    passphrase: ?uim.Secret = null,

    pub fn label(field: std.meta.FieldEnum(PassphraseFields)) []const u8 {
        return switch (field) {
            .passphrase => "Passphrase",
        };
    }
};

/// The field of the dialog that shows any other question of git or ssh: a secret, since it may ask
/// for one.
pub const AnswerFields = struct {
    answer: ?uim.Secret = null,

    pub fn label(field: std.meta.FieldEnum(AnswerFields)) []const u8 {
        return switch (field) {
            .answer => "Answer",
        };
    }
};

pub const WorktreeFields = struct {
    name: ?[]const u8 = null,
    path: ?[]const u8 = null,
    branch: ?[]const u8 = null,

    pub const initial: WorktreeFields = .{ .name = "", .path = default_folder, .branch = "" };

    pub fn label(field: std.meta.FieldEnum(WorktreeFields)) []const u8 {
        return switch (field) {
            .name => "Worktree Name",
            .path => "Local Path",
            .branch => "Branch Name",
        };
    }
};

pub const CommitMessageFields = struct {
    summary: ?[]const u8 = null,
    description: ?[]const u8 = null,

    pub const initial: CommitMessageFields = .{ .summary = "", .description = "" };
};

/// The message of a squash: what the dialog that asks for it opens with is GitHub Desktop's, from
/// the commits squashed (`forms.squashMessage`).
pub const SquashFields = struct {
    summary: ?[]const u8 = null,
    description: ?[]const u8 = null,

    pub const initial: SquashFields = .{ .summary = "", .description = "" };

    pub fn label(field: std.meta.FieldEnum(SquashFields)) []const u8 {
        return switch (field) {
            .summary => "Summary",
            .description => "Description",
        };
    }
};

pub const CreateRepositoryFields = struct {
    name: ?[]const u8 = null,
    path: ?[]const u8 = null,
    description: ?[]const u8 = null,
    readme: ?bool = null,
    /// The `.gitignore` the first commit has, by a template compiled into the core
    /// (docs/adr/index.md#0120).
    gitIgnore: ?GitIgnore = null,
    /// The license the first commit has, as `LICENSE`.
    license: ?License = null,
    /// The year the license names: the core reads no clock.
    year: ?[]const u8 = null,

    pub const initial: CreateRepositoryFields = .{
        .name = "",
        .path = default_folder,
        .description = "",
        .readme = false,
        .gitIgnore = .none,
        .license = .none,
        .year = "",
    };

    pub fn label(field: std.meta.FieldEnum(CreateRepositoryFields)) []const u8 {
        return switch (field) {
            .name => "Name",
            .path => "Local Path",
            .description => "Description",
            .readme => "Initialize this repository with a README",
            .gitIgnore => "Git Ignore",
            .license => "License",
            .year => "Year of the License",
        };
    }
};

/// A `.gitignore` a new repository can start with: a template the core holds
/// (docs/adr/index.md#0120).
pub const GitIgnore = enum {
    none,
    macOS,
    node,
    python,
    rust,
    zig,

    /// The template as the popup offers it.
    pub fn text(template: GitIgnore) []const u8 {
        return switch (template) {
            .none => "None",
            .macOS => "macOS",
            .node => "Node",
            .python => "Python",
            .rust => "Rust",
            .zig => "Zig",
        };
    }
};

/// A license a new repository can start with, as `LICENSE`: a text the core holds, the official
/// one. MIT, ISC and BSD 2-Clause name the year of the form and the author of git's config;
/// Apache-2.0, GPL-3.0 and MPL-2.0 name no one.
pub const License = enum {
    none,
    mit,
    isc,
    bsd2Clause,
    apache2,
    gpl3,
    mpl2,

    /// The license as the popup offers it.
    pub fn text(license: License) []const u8 {
        return switch (license) {
            .none => "None",
            .mit => "MIT License",
            .isc => "ISC License",
            .bsd2Clause => "BSD 2-Clause License",
            .apache2 => "Apache License 2.0",
            .gpl3 => "GNU General Public License v3.0",
            .mpl2 => "Mozilla Public License 2.0",
        };
    }

    /// Its text has a line of copyright, with the year and the holder in it.
    pub fn namesHolder(license: License) bool {
        return switch (license) {
            .mit, .isc, .bsd2Clause => true,
            .none, .apache2, .gpl3, .mpl2 => false,
        };
    }
};

/// The branch a rebase puts the current one on top of.
pub const RebaseFields = struct {
    branch: ?[]const u8 = null,

    pub fn label(field: std.meta.FieldEnum(RebaseFields)) []const u8 {
        return switch (field) {
            .branch => "Base branch",
        };
    }
};

/// The branch a cherry-pick puts the commits on.
pub const CherryPickFields = struct {
    branch: ?[]const u8 = null,

    pub fn label(field: std.meta.FieldEnum(CherryPickFields)) []const u8 {
        return switch (field) {
            .branch => "Target branch",
        };
    }
};

/// How the merge dialog brings the branch in.
pub const MergeOrSquash = enum {
    merge,
    squash,

    /// The choice of the split button, and the primary button while it is chosen.
    pub fn text(choice: MergeOrSquash) []const u8 {
        return switch (choice) {
            .merge => "Create a merge commit",
            .squash => "Squash and merge",
        };
    }
};

pub const MergeFields = struct {
    branch: ?[]const u8 = null,
    mergeOrSquash: ?MergeOrSquash = null,

    pub const initial: MergeFields = .{ .mergeOrSquash = .merge };

    /// A strategy's text is its case's (`MergeOrSquash.text`).
    pub fn label(field: std.meta.FieldEnum(MergeFields)) []const u8 {
        return switch (field) {
            .branch => "Branch to merge",
            .mergeOrSquash => "Merge strategy",
        };
    }
};

/// A confirmation that Settings › Prompts can turn off, by its key: a field of `StatePrompts`
/// (docs/adr/index.md#0119).
pub const Prompt = enum {
    removingRepositories,
    discardingChanges,
    discardingChangesPermanently,
    discardingStash,
    checkingOutCommit,
    forcePushing,
    undoCommit,
    removingWorktrees,
    committingHiddenChanges,

    /// The checkbox of the prompt in the settings, under "Show a confirmation dialog before".
    pub fn text(prompt: Prompt) []const u8 {
        return switch (prompt) {
            .removingRepositories => "Removing repositories",
            .discardingChanges => "Discarding changes",
            .discardingChangesPermanently => "Discarding changes permanently",
            .discardingStash => "Discarding the stash",
            .checkingOutCommit => "Checking out a commit",
            .forcePushing => "Force pushing",
            .undoCommit => "Undoing a commit",
            .removingWorktrees => "Removing worktrees",
            .committingHiddenChanges => "Committing changes the filter hides",
        };
    }
};

/// What happens to the changes when the branch is switched.
pub const BranchSwitchBehavior = enum {
    ask,
    bring,
    stash,

    /// The choice as the settings offer it.
    pub fn text(behavior: BranchSwitchBehavior) []const u8 {
        return switch (behavior) {
            .ask => "Ask me where I want the changes to go",
            .bring => "Always bring my changes to my new branch",
            .stash => "Always stash and leave my changes on the current branch",
        };
    }
};

/// The fields of the app's settings: the editor and the terminal, the identity of git's global
/// config, a checkbox per prompt and what a branch switch does with the changes. The form opens
/// with what the core keeps.
pub const AppSettingsFields = struct {
    /// What things open in, of the choices `FormDialogModel.editors` and `.terminals` list.
    editor: ?ProgramChoice = null,
    terminal: ?ProgramChoice = null,
    name: ?[]const u8 = null,
    email: ?[]const u8 = null,
    /// The branch a new repository starts on, `init.defaultBranch` of git's global config.
    defaultBranch: ?[]const u8 = null,
    removingRepositories: ?bool = null,
    discardingChanges: ?bool = null,
    discardingChangesPermanently: ?bool = null,
    discardingStash: ?bool = null,
    checkingOutCommit: ?bool = null,
    forcePushing: ?bool = null,
    undoCommit: ?bool = null,
    removingWorktrees: ?bool = null,
    committingHiddenChanges: ?bool = null,
    branchSwitchBehavior: ?BranchSwitchBehavior = null,

    pub const initial: AppSettingsFields = .{ .name = "", .email = "", .defaultBranch = new_repository_branch };

    /// A prompt's label is its case's (`Prompt.text`), and a behavior's text its own
    /// (`BranchSwitchBehavior.text`).
    pub fn label(field: std.meta.FieldEnum(AppSettingsFields)) []const u8 {
        return switch (field) {
            .editor => "External editor",
            .terminal => "Terminal",
            .name => "Name",
            .email => "Email",
            .defaultBranch => "Default branch name for new repositories",
            .branchSwitchBehavior => "If I have changes and I switch branches\u{2026}",
            inline else => |prompt| @field(Prompt, @tagName(prompt)).text(),
        };
    }
};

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
};

/// Which window of the kind `Repository` it is: the one of the repository at `repository`, by its
/// path in the list, or the one with none, the welcome and the blank slate
/// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
pub const RepositoryWindow = struct {
    repository: ?[]const u8 = null,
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
    repo: Repo,
    selection: Selection,
    history: History,
    filter: Filter = .{},
};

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

/// The folder of a working tree: the request of a run of `Folder.Watch`, which watches it
/// (docs/adr/index.md#0157).
pub const Folder = struct {
    path: []const u8,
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

/// The remote's button of the toolbar, as the model of a main view carries it
/// (docs/adr/index.md#0096).
pub const RemoteButton = struct {
    /// What a click does once no call of the remote runs; `remote.primary` is offered while none does.
    action: RemoteAction,
    /// A call of the remote runs: the title says which.
    busy: bool,
    /// "Fetch origin", "Push origin", "Publish branch", "Pushing to origin".
    title: []const u8,
    /// When the repository was last fetched, in words, worded as a commit's time is: "Last fetched
    /// 5 minutes ago", "Never fetched"; null without a remote
    /// (docs/adr/index.md#0152).
    fetched: ?[]const u8 = null,
    /// The commits the branch has that its upstream hasn't.
    ahead: u32,
    /// The commits its upstream has that the branch hasn't.
    behind: u32,
    /// Both counts, in words: "2↑ 1↓"; null while both are 0.
    badge: ?[]const u8 = null,
    /// What a click does, as the button's help: "Push 2 commits to origin", "Publish this branch
    /// to origin"; "Hang on…" while a call of the remote runs.
    help: []const u8,
    /// The button of the menu under it is shown: false without a remote, where the menu has no
    /// item to offer (docs/adr/index.md#0104).
    hasMenu: bool,
};

/// An item of a menu whose words have values in them.
pub const MenuItem = struct {
    title: []const u8,
    /// What the item does, in words; null for nothing.
    description: ?[]const u8 = null,
};

/// The view model of the menu under the remote's button. An item is there while the event offers
/// its action: `remote.fetch`, `remote.forcePush`.
pub const RemoteMenuModel = struct {
    notice: ?Notice = null,
    /// "Fetch origin", "Fetch the latest changes from origin".
    fetch: MenuItem,
    /// "Force push origin", "Overwrite any changes on origin with your local changes".
    forcePush: MenuItem,
};

pub const Repo = struct {
    remoteStatus: RemoteStatus,
    hasChanges: bool,
    /// The status has a change of a file git tracks: one whose kind is not `untracked`
    /// (docs/adr/index.md#0185).
    hasTrackedChanges: bool,
    hasIncludedChanges: bool,
    allowEmptyCommit: bool,
    amending: bool,
    canUndoCommit: bool,
    /// The current branch has a stash (`Status.stash`).
    hasStash: bool,
    /// HEAD is on a branch that has a commit: not detached, and not before the first commit. Only
    /// such a branch has a stash
    /// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
    onBranch: bool = false,
    /// A pull of the current branch rebases it (`Status.pullRebases`).
    pullRebases: bool = false,
    branchIsDefault: bool,
    /// The branch that branch actions act on (the one of the open BranchContextMenu, else the
    /// current one) is the default branch.
    actsOnDefaultBranch: bool,
    /// The branch selected, the one of the open BranchContextMenu or RemoteBranchContextMenu, else
    /// the one the history shows, is the current one, which a remote's branch never is; null while
    /// none is
    /// (docs/adr/index.md#0215).
    selectedIsCurrent: ?bool = null,
    branchPublished: bool,
    hasRemote: bool,
    operation: ?Operation = null,
    /// A rebase waits at an `edit` step (`Status.editing`).
    editing: bool = false,
    /// A `git am` or a rebase that applies patches waits at a patch that is not applied
    /// (`Status.patchNotApplied`).
    patchNotApplied: bool = false,
    conflictedFiles: u32,
    /// The status after a command couldn't be read: what is shown is from before it
    /// (docs/adr/index.md#0137).
    statusUnread: bool = false,
};

pub const Selection = struct {
    file: ?[]const u8 = null,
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
};

pub const History = struct {
    comparing: bool,
    hasMore: bool,
    /// The history shows a branch the sidebar selected that is not checked out: its commits are
    /// offered what leaves the current branch as it is
    /// (docs/adr/index.md#0215).
    showsOther: bool = false,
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
};

/// Which confirmations are shown, a field per `Prompt`: each is, until it is turned off.
pub const StatePrompts = struct {
    removingRepositories: bool = true,
    discardingChanges: bool = true,
    discardingChangesPermanently: bool = true,
    discardingStash: bool = true,
    checkingOutCommit: bool = true,
    forcePushing: bool = true,
    undoCommit: bool = true,
    removingWorktrees: bool = true,
    committingHiddenChanges: bool = true,
};

/// The app's settings, which the core keeps in its saved state; a first start has these defaults
/// (docs/adr/index.md#0119).
pub const StateSettings = struct {
    prompts: StatePrompts = .{},
    branchSwitchBehavior: BranchSwitchBehavior = .ask,
    /// The editor and the terminal things open in, each with the name it had when it was chosen;
    /// null for the system's default
    /// (docs/adr/index.md#0207).
    editor: ?Program = null,
    terminal: ?Program = null,
    /// The pane the settings showed last, which they open at
    /// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
    pane: SettingsPane = .integrations,
};

/// A program of the platform that a folder opens with, as the shell lists it.
pub const Program = struct {
    /// The platform's own identifier of it, such as a bundle identifier on macOS. The core keeps
    /// it, hands it back in a request and compares it with those listed, and never reads into it.
    id: []const u8,
    /// What the system calls it.
    name: []const u8,
};

/// The editors and the terminals the shell found installed, which it can open a folder with; a
/// shell that lists none answers two empty lists.
pub const Programs = struct {
    editors: []const Program = &.{},
    terminals: []const Program = &.{},
};

/// What the settings open something with: the system's default, or a program by its id.
pub const ProgramChoice = union(enum) {
    default,
    program: []const u8,
};

/// A choice of the editor or the terminal, as the settings list it: "Default" first, then the
/// programs the shell found, and a program the settings name that it didn't find.
pub const ProgramItem = struct {
    /// What picking it sets the field to.
    choice: ProgramChoice,
    /// "Default", or what the system calls the program; for one the shell didn't find, the name
    /// the settings kept with it.
    name: []const u8,
    /// The mark of a program the settings name that the shell didn't find, "Not found"; null for
    /// the others.
    mark: ?[]const u8 = null,
    /// The form holds it.
    chosen: bool = false,
};

/// A prompt a confirmation turned off, with its box "Do not show this message again".
pub const PromptOff = struct {
    prompt: Prompt,
};

/// What a change of the app's settings saves: what of git's global config waits to be written, the
/// name, the email and the branch a new repository starts on, each null where it doesn't, and the
/// settings the core keeps, null where none waits
/// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
pub const AppSettingsRequest = struct {
    name: ?[]const u8 = null,
    email: ?[]const u8 = null,
    /// `init.defaultBranch` of git's global config, written where the settings changed it, as
    /// GitHub Desktop writes it only then.
    defaultBranch: ?[]const u8 = null,
    settings: ?StateSettings = null,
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

/// What `help.open` opens: the help is the repository of GitDesk on the web. The keyboard
/// shortcuts are a window of the app (`app.keyboardShortcuts.open`).
pub const HelpTopic = enum {
    /// Help › Report Issue…: the issues of the repository.
    reportIssue,
    /// Help › GitDesk Help: the repository.
    userGuides,
};

pub const HelpOpen = struct {
    topic: HelpTopic,
};

/// A changed file, as the list of the changes shows it. Its path is the folder and the name
/// (docs/adr/index.md#0103).
pub const FileChange = struct {
    path: []const u8,
    /// The folder it is in, with the slash after it: `docs/`; null at the top of the working tree.
    folder: ?[]const u8 = null,
    /// Its name without the folder: `notes.txt`.
    name: []const u8,
    kind: ChangeKind,
    /// How much of its changes the next commit includes, as its checkbox shows it: all, some
    /// lines, or none (docs/adr/index.md#0112,
    /// docs/adr/index.md#0194).
    inclusion: Inclusion = .all,
    selected: bool,
};

/// How much the next commit includes of the changes of a file, of the changed lines of a hunk, or
/// of a changed line: all of them, some, or none. A line is included or not, never `some`.
pub const Inclusion = enum {
    all,
    some,
    none,

    /// The help of the mark that shows it, in the gutter of a diff: what the mark says, and what a
    /// click on it does (docs/adr/index.md#0141).
    pub fn text(inclusion: Inclusion) []const u8 {
        return switch (inclusion) {
            .all => "Included in the next commit: click to leave it out",
            .some => "Partly included in the next commit: click to include all of it",
            .none => "Left out of the next commit: click to include it",
        };
    }
};

pub const Layout = enum {
    unified,
    split,

    /// The layout as a choice of the diff settings.
    pub fn text(layout: Layout) []const u8 {
        return switch (layout) {
            .unified => "Unified",
            .split => "Split",
        };
    }
};

/// A layout the diff settings offer, and whether diffs are shown in it.
pub const LayoutChoice = struct {
    layout: Layout,
    selected: bool,
};

/// The view model of the diff settings: the layouts to choose from, and
/// whether white space is hidden.
pub const DiffSettingsModel = struct {
    notice: ?Notice = null,
    /// Every layout, in the order they are offered; one is selected.
    layouts: []const LayoutChoice,
    hideWhitespace: bool,
};

/// The view model of the menu of a changed file.
pub const ChangedFileMenuModel = struct {
    notice: ?Notice = null,
    /// The item that ignores every file of the file's extension, in words:
    /// "Ignore All *.txt Files (Add to .gitignore)". Null for a file without
    /// one, which the menu doesn't offer to ignore by its extension.
    ignoreExtension: ?[]const u8 = null,
};

/// The view model of the menu of a diff's gutter. Its item that discards the hunk is a text of the
/// machine (docs/adr/index.md#0141).
pub const DiffGutterMenuModel = struct {
    notice: ?Notice = null,
    /// The item that discards the changed lines of the rows, which counts them: "Discard Line…",
    /// "Discard 3 Lines…". Null where the rows hold no changed line, such as a hunk's header, and
    /// the menu offers the hunk alone; and over the diff of a commit, which discards nothing.
    discardLines: ?[]const u8 = null,
};

pub const DiffLineKind = enum { context, added, removed };

/// A line of a hunk, without the sign in front of it.
pub const DiffLine = struct {
    kind: DiffLineKind,
    /// The number of the line in the old file; an added line has none.
    oldLine: ?u32 = null,
    /// The number of the line in the new file; a removed line has none.
    newLine: ?u32 = null,
    text: []const u8,
    /// The file ends with this line, and without a line break.
    noNewline: bool = false,
};

/// A hunk of the diff of one file: where it starts in the old and the new
/// file, how many lines of each it holds, its lines, and whether it can still grow.
pub const DiffHunk = struct {
    /// The line that begins the hunk in a patch: `@@ -4,7 +4,8 @@ fn main()`.
    header: []const u8,
    oldStart: u32,
    oldLines: u32,
    newStart: u32,
    newLines: u32,
    lines: []const DiffLine,
    /// A line of the file right above the hunk is not shown: it is not at the first line, nor
    /// right under the hunk before it. False in the diff of a file that is new or deleted, which
    /// shows it whole.
    growsUp: bool = false,
    /// A line of the file right below the hunk is not shown: it is not at the last line, nor
    /// right above the hunk after it.
    growsDown: bool = false,
};

/// What a diff holds: the lines of a text file, or none, because the file
/// is binary or its patch is longer than the executor reads.
pub const DiffContent = enum { text, binary, tooLong };

pub const DiffRowKind = enum { hunk, context, added, removed };

/// The controls a hunk's header has, which stand for the lines of the file hidden above the hunk,
/// or the row after the last hunk, as GitHub Desktop has them (`DiffHunkExpansionType`,
/// docs/decisions.md). A control that grows a hunk up names the row's hunk in `diff.expand`, one
/// that grows a hunk down names the hunk `above`. Their help is `expand_up`, `expand_down` and
/// `expand_all` of the texts.
pub const HunkExpansion = enum {
    /// No line of the file is hidden above the hunk, or the view expands nothing.
    none,
    /// The first hunk, under lines that are hidden: one control, which grows it up.
    up,
    /// The row after the last hunk, over lines that are hidden: one control, which grows the last
    /// hunk down.
    down,
    /// More lines than one expansion shows (`diffs.expand_step`) are hidden between the hunk above
    /// and this one: a control that grows the hunk above down, then one that grows this one up.
    both,
    /// As many lines as one expansion shows, or fewer, are hidden between the hunk above and this
    /// one: one control, which shows them all by growing this hunk up, and it joins the hunk above.
    short,
};

/// Bytes of a line's text, `start` to before `end`, each at the start of a character.
pub const TextSpan = struct {
    start: u32,
    end: u32,
};

/// A row of a diff as a view lists it: the header of a hunk, then its lines.
pub const DiffRow = struct {
    kind: DiffRowKind,
    /// The index of the hunk the row belongs to: what the controls that grow it up name in
    /// `diff.expand`.
    hunk: u32,
    /// The controls of a hunk's header, which show the lines of the file hidden above the hunk, or
    /// of the row after the last hunk, which show those below it. None on a line, and in the
    /// stash's view, which expands nothing (docs/adr/index.md#0102).
    expansion: HunkExpansion = .none,
    /// The hunk the control that grows a hunk down names in `diff.expand`: the hunk above the
    /// header, or the last hunk on the row after it. The row's own hunk where it has no such
    /// control.
    above: u32 = 0,
    /// Where the row is in the list `diffLines`, the first being 1: what `diff.line.toggleInclude`
    /// and the menu of the gutter name it by, in either layout (`LineRange`).
    row: u32,
    oldLine: ?u32 = null,
    newLine: ?u32 = null,
    /// The header of the hunk, or the line without its sign.
    text: []const u8,
    noNewline: bool = false,
    /// How much of the row the next commit includes: of an added or a removed line `all` or
    /// `none`, of the header of a hunk how many of its changed lines. Null for a line of context,
    /// and in a diff that is not of a change of the working tree.
    inclusion: ?Inclusion = null,
    /// A click in the gutter of the row includes or leaves out what it is: the line, with
    /// `diff.line.toggleInclude`, or the hunk, with `diff.hunk.toggleInclude`. False for a line
    /// of context, and wherever the diff's `selectable` is.
    toggles: bool = false,
    /// The part of an added or a removed line that differs from the line it stands beside in the
    /// split layout: what is left between the two lines' common start and common end. Only where
    /// the run of changed lines it is in removes as many lines as it adds, and both lines are
    /// shorter than `diffs.intraline_limit`, as in GitHub Desktop; null where the part is empty
    /// (docs/decisions.md).
    changed: ?TextSpan = null,
    /// The part of the row's text the selection of the diff's text holds (`DiffTextSelection`):
    /// all of it where the selection runs on past the row both ways, which an empty line shows as
    /// an empty span. Null for a row the selection doesn't reach, or a line of the other side.
    selected: ?TextSpan = null,
};

/// A side of a diff: the old file's, its removed lines and those of context, or the new file's,
/// its added lines and those of context. The header of a hunk is of both.
pub const DiffSide = enum { old, new };

/// A place in the text of a diff: before the byte `offset` of the text of the row `row` of
/// `diffLines`, the first row being 1, at the start of a character.
pub const TextPlace = struct {
    row: u32,
    offset: u32,
};

/// Text of the diff shown, selected from `start` to before `end`, the rows between whole: of
/// every row in the unified layout, or of one side's in the split layout, as GitHub Desktop
/// selects within the column a selection starts in (docs/decisions.md). The rows are those of
/// `diffLines` in either layout. A match a search finds is text so too.
pub const DiffTextSelection = struct {
    /// The side whose lines the selection holds; null for every line.
    side: ?DiffSide = null,
    start: TextPlace,
    end: TextPlace,
};

/// The side the text of a diff is selected on, or its menu opened on: null in the unified layout.
pub const DiffTextSide = struct {
    side: ?DiffSide = null,
};

/// The rows of a diff: how many there are, and the first of them. The
/// list `diffLines` has them all.
pub const DiffRows = struct {
    total: u32,
    items: []const DiffRow,
};

/// A row of the split layout: the header of a hunk across both sides, or a line of the old file
/// on the left beside a line of the new file on the right, each a row of `diffLines`. A line of
/// context stands on both sides. In a run of changed lines between two lines of context, the
/// first removed line stands beside the first added one, the second beside the second, and the
/// lines the longer side has more beside nothing, removed ones before added ones, as in GitHub
/// Desktop (docs/decisions.md).
pub const DiffPair = struct {
    /// The header of the hunk, which runs across both sides; null for a pair of lines.
    header: ?DiffRow = null,
    /// The line of the old file: removed, or of context. Null beside an added line that replaces
    /// none, and for a header.
    left: ?DiffRow = null,
    /// The line of the new file: added, or of context. Null beside a removed line that nothing
    /// replaces, and for a header.
    right: ?DiffRow = null,
};

/// The rows of the split layout: how many there are, and the first of them. The list
/// `diffPairs` has them all.
pub const DiffPairs = struct {
    total: u32,
    items: []const DiffPair,
};

/// A diff of a text file with lines, as a view shows it: of a change, of a file of the selected
/// commits or of a file of the stash.
pub const DiffView = struct {
    /// The file the diff is of, its folder and its name, as a file row has them.
    path: []const u8,
    folder: ?[]const u8 = null,
    name: []const u8,
    layout: Layout,
    hideWhitespace: bool,
    /// The rows of the unified layout, which the actions on lines name in either layout.
    lines: DiffRows,
    /// The rows of the split layout: none while the layout is unified.
    pairs: DiffPairs = .{ .total = 0, .items = &.{} },
    /// The row after the last hunk, in either layout, where lines of the file below it are hidden:
    /// a row of the kind `hunk` without text, whose control grows the last hunk down (`down`). It
    /// is in neither list, and no action on lines names it. Null where the last hunk reaches the
    /// end of the file, and where the view expands nothing.
    end: ?DiffRow = null,
    /// Its lines and hunks can be included in the next commit and left out one by one, and
    /// discarded from the gutter's menu: in the changes view, for a file that is new or modified
    /// and not conflicted, while no operation waits and white space is shown, and whose lines are
    /// all UTF-8 (docs/adr/index.md#0112,
    /// docs/adr/index.md#0150).
    selectable: bool = false,
    /// What the rows of `diffLines` and `diffPairs` are made of, as a number: the same in two
    /// events of a window only where the rows of both lists are the same, so a shell that holds
    /// the rows of the one reads none of the other. Rows that are the same may have another one,
    /// where the diff was read again. It is made of the diff held and of what the rows say of it,
    /// the lines the next commit picks, the text selected, and whether lines toggle and hunks
    /// grow (`diffs.rowsKey`).
    rowsKey: u64,
};

/// What the diff area of the changes view, the history or the stash shows:
/// the rows of a diff, or why there are none.
pub const DiffArea = union(enum) {
    /// The working tree has no changes.
    noChanges,
    /// There are files to pick, and none of them is selected: of the changes,
    /// of the selected commits, or of the stash.
    nothingSelected,
    /// The diff of the selected file, with its rows.
    lines: DiffView,
    /// The selected file is binary.
    binary,
    /// The patch of the selected file is longer than the executor reads.
    tooLong,
    /// The diff of the selected file has no lines, such as an empty new file.
    noLinesChanged,
    /// White space is hidden, and the selected file changes nothing else.
    onlyWhitespace,
    /// The history has no commit selected.
    noCommitSelected,
    /// A call in flight reads the diff of the selected file, or the files of the selected
    /// commits, and nothing of them is shown yet.
    loading,

    /// What the diff area says in place of the rows: nothing for `lines`,
    /// which shows the rows.
    pub fn text(area: std.meta.Tag(DiffArea)) []const u8 {
        return switch (area) {
            .noChanges => "No local changes",
            .noCommitSelected => "No commit selected",
            .loading => "Loading the changes\u{2026}",
            .nothingSelected => "Select a file to see its changes",
            .lines => "",
            .binary => "This is a binary file",
            .tooLong => "This diff is too long to show",
            .noLinesChanged => "No lines changed",
            .onlyWhitespace => "Only whitespace changes found",
        };
    }
};

/// An operation that waits to be continued, or conflicted files a command left.
pub const Banner = struct {
    operation: Operation,
    /// How many files are conflicted.
    conflicts: u32,
    /// What waits and what is left to do, in words: "Resolve 2 conflicted
    /// files to continue the merge".
    text: []const u8,
};

/// Which changed files the next commit includes, as the checkbox that
/// includes them all shows it: every one whole, none, or some files or lines.
pub const IncludeAll = enum { on, off, mixed };

/// An option of the filter of the changed files. A file passes a kind of options none of whose
/// options is on, or one of whose options that are on holds for it: `included` and `excluded`
/// are one kind, `new`, `modified` and `deleted` the other
/// (docs/adr/index.md#0153).
pub const FilterOption = enum {
    /// The next commit includes the file, whole or in part.
    included,
    /// The next commit leaves the file out.
    excluded,
    new,
    modified,
    deleted,

    /// The option as the popover offers it, before its count.
    pub fn text(option: FilterOption) []const u8 {
        return switch (option) {
            .included => "Included in commit",
            .excluded => "Excluded from commit",
            .new => "New files",
            .modified => "Modified files",
            .deleted => "Deleted files",
        };
    }
};

/// An option of the filter as its popover offers it.
pub const FilterChoice = struct {
    option: FilterOption,
    /// Its words with how many files it holds for: "New files (3)".
    title: []const u8,
    /// How many changed files of the working tree it holds for, counted without the filter.
    count: u32,
    on: bool,
};

/// The view model of `ChangesFilterPopover`: the options of the filter, in the order of
/// `FilterOption`. The button under it that opens it reads `ChangesModel.filterOptionOn` of the
/// same event.
pub const ChangesFilterModel = struct {
    notice: ?Notice = null,
    options: []const FilterChoice,
};

/// The text of the filter of the changed files: what `changes.filter` sets it to.
pub const ChangesFilter = struct {
    filter: []const u8,
};

/// `changesFilter.toggle`: the option it turns on or off.
pub const FilterOptionToggle = struct {
    filterOption: FilterOption,
};

/// What `Op.FilterChanges` reads of its action: the text, or the option to toggle.
pub const FilterParams = struct {
    filter: ?[]const u8 = null,
    filterOption: ?FilterOption = null,
};

/// An area of the repository open, a row of the sidebar. Its title is `text`
/// (docs/adr/index.md#0213).
pub const Area = enum {
    changes,
    history,
    stash,

    /// The title of its row and of its item of the View menu.
    pub fn text(area: Area) []const u8 {
        return switch (area) {
            .changes => texts.changes,
            .history => texts.history,
            .stash => texts.stashed_changes,
        };
    }

    /// The help of its row.
    pub fn help(area: Area) []const u8 {
        return switch (area) {
            .changes => texts.changes_help,
            .history => texts.history_help,
            .stash => texts.stash_help,
        };
    }
};

/// The area `area.select` goes to.
pub const AreaChoice = struct {
    area: Area,
};

/// A row of the sidebar.
pub const AreaItem = struct {
    area: Area,
    /// The main view shown is this area's.
    selected: bool,
    /// The count beside the title, in words: "12" changed files; null for none.
    badge: ?[]const u8 = null,
};

/// The rows of the sidebar, in order; an area that is not listed has no row. A main view's model
/// carries it as it carries the toolbar: Changes and History while a repository is open, Stashed
/// Changes while the current branch has a stash, and none while no repository is open.
pub const Sidebar = struct {
    areas: []const AreaItem,
    /// The repository open, by its path as the list of repositories holds it, whichever of its
    /// worktrees is open: what a shell keeps of the rows, the folders open, it keeps for it
    /// (docs/adr/index.md#0215). Null while none is open.
    repository: ?[]const u8 = null,
    /// The section Branches (`texts.branches`): the local branches as a tree, a name split at each
    /// `/` into folders; empty while no repository is open
    /// (docs/adr/index.md#0215).
    branches: []const BranchRow = &.{},
    /// The section Remote Branches (`texts.remote_branches`): a row for each remote with a branch
    /// known, and under it its branches as a tree, as `branches` has the local ones; empty while no
    /// repository is open (ADR 0215).
    remoteBranches: []const BranchRow = &.{},
    /// The group Worktrees (`texts.worktrees`) under the branches: the worktrees of the repository
    /// open, in the status's order, the main one first, the one open `current`; empty while the
    /// repository has only the one it was opened in, and while none is open
    /// (docs/adr/index.md#0225).
    worktrees: []const WorktreeItem = &.{},
};

pub const BranchRowKind = enum { remote, folder, branch };

/// A row of a section of branches, in the order they show, a remote or a folder before what it
/// holds. The rows of a section are in the order of their full refs, byte by byte, as git sorts
/// refs: a folder stands where its first branch would, and its branches follow it together.
pub const BranchRow = struct {
    kind: BranchRowKind,
    /// What names the row in the sidebar: its full ref, `refs/heads/feature/login`,
    /// `refs/remotes/origin/feature/login`; of a remote or a folder, with the slash after it,
    /// `refs/remotes/origin/`, `refs/heads/feature/`.
    id: []const u8,
    /// Its title, the last part of the name: `login`, `feature`, `origin`.
    name: []const u8,
    /// The row it is in, by its place in its section; null at the top.
    parent: ?u32 = null,
    /// A branch's name, which its actions carry: a local one's, `feature/login`, or the name a
    /// remote gives it; null for a remote and a folder.
    branch: ?[]const u8 = null,
    /// The remote of a remote's row and of its branches; null in Branches.
    remote: ?[]const u8 = null,
    /// The local branch is checked out in the working tree open: the row is marked. A detached
    /// HEAD marks no row.
    current: bool = false,
    /// Marked "Default" (`texts.default_branch`): the default branch, as `BranchItem.isDefault`;
    /// in Remote Branches, the branch the remote's HEAD names.
    isDefault: bool = false,
    /// Marked "Not published" (`texts.not_published`) where false; true for every other row.
    published: bool = true,
    /// Another worktree of the repository has the local branch checked out, in words: "In wt-1",
    /// the last part of its folder, as the worktree list names it.
    worktree: ?[]const u8 = null,
    /// The local branch that tracks the remote's branch, in words: "Tracked by feature".
    trackedBy: ?[]const u8 = null,
    /// The history shows this branch.
    selected: bool = false,
};

pub const ChangesModel = struct {
    notice: ?Notice = null,
    /// The rows of the sidebar.
    sidebar: Sidebar,
    /// The repository that is open, by the name the list of repositories gives it: its alias, or
    /// the last part of its path. The toolbar's repository button shows it
    /// (docs/adr/index.md#0164).
    /// Null while none is open: after the current one was removed, until another opens; the
    /// button is shown all the same, and opens the list.
    repository: ?[]const u8 = null,
    branch: ?[]const u8 = null,
    /// The name of the worktree that is open; null while the repository has no linked worktree.
    worktree: ?[]const u8 = null,
    remote: RemoteButton,
    /// The item of the Branch menu that merges the default branch into the current one, which
    /// names it: "Update from main" (docs/adr/index.md#0123).
    updateFromDefault: []const u8,
    /// Branch › Check Out (`branch.checkoutSelected`), which names the branch the history shows:
    /// "Check Out feature/login", of a remote's "Check Out origin/feature/login", or "Check Out
    /// Branch" while it shows none
    /// (docs/adr/index.md#0215).
    checkoutSelected: []const u8 = "",
    /// Branch › Ignore All *.txt Files (Add to .gitignore), which names the extension of the
    /// changed file selected; null while no changed file with one is, and the item says
    /// `ignore_extension_of_selected`
    /// (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
    ignoreExtension: ?[]const u8 = null,
    /// Which branch the changes are on, in words: "Branch: main".
    branchLabel: ?[]const u8 = null,
    /// The changed files the filter shows.
    files: ?[]const FileChange = null,
    /// How many files changed, in words, and how many of them show while the filter hides some:
    /// "12 changed files", "3 of 12 changed files".
    filesLabel: []const u8,
    /// The text of the filter, which the field shows.
    filter: []const u8 = "",
    /// An option of the filter is on, as the button that opens its popover shows it.
    filterOptionOn: bool = false,
    /// Why no file shows while the working tree has changes and the filter hides them all, in
    /// words: "None of the 12 changed files matches the filter". `changes.filter.clear` is
    /// offered meanwhile.
    filterHidesAll: ?[]const u8 = null,
    /// Whether the next commit includes every changed file that shows, none or some; off
    /// when none shows.
    includeAll: IncludeAll,
    diff: DiffArea,
    /// The title of the commit button: what a click commits, and where to.
    commitButton: []const u8,
    /// The options of the next commit that are on, which the button of their menu shows by the
    /// commit button (docs/adr/index.md#0171).
    commitOptions: CommitOptionsOn = .{},
    /// What the commit form amends while amend mode is on, in words: "Amending: Fix it"; null
    /// otherwise. `amend.stop` is offered meanwhile, and its control is worded `cancel_amend`.
    amending: ?[]const u8 = null,
    /// The commit just made, while it can be undone, in words: "Committed: Fix it".
    lastCommit: ?[]const u8 = null,
    banner: ?Banner = null,
};

pub const Direction = enum { up, down };

pub const ExpandDiff = struct {
    hunk: u32,
    direction: ?Direction = null,
};

pub const CommitList = struct {
    total: u32,
    loaded: u32,
    /// The first page; slice reads the others.
    items: []const CommitInfo,
};

pub const CompareTab = enum { ahead, behind };

/// The comparison of the current branch with another, as the history shows it
/// (docs/adr/index.md#0116). While one is shown, the
/// history's list `commits` holds the commits of the tab shown.
pub const Compare = struct {
    comparing: bool,
    /// The branch compared with.
    compareBranch: ?[]const u8 = null,
    tab: CompareTab,
    /// The shas of the commits the current branch has that the compared one hasn't, newest first.
    ahead: []const []const u8,
    /// The shas of the commits the compared branch has that the current one hasn't.
    behind: []const []const u8,
    /// The branches to compare with, every one but the current, as the branch list has them.
    branches: []const BranchItem = &.{},
    /// What the field that picks a branch says while none is picked: "Select Branch to Compare…",
    /// or "No Branches to Compare" where there is no other branch.
    placeholder: []const u8 = "",
    /// The tabs, with their counts: "Ahead (1)", "Behind (2)"; null while nothing is compared.
    aheadLabel: ?[]const u8 = null,
    behindLabel: ?[]const u8 = null,
    /// What the tab shown says while it lists no commit: "Your branch is up to date with the
    /// compared branch (main)"; null while it lists some, or nothing is compared.
    empty: ?[]const u8 = null,
    /// The button that brings the compared branch into the current one, as the strategy picked
    /// says it: "Create a merge commit".
    mergeButton: []const u8 = "",
    /// What it does: "This will merge 2 commits from feature-x into main"; null while it would
    /// bring nothing, and `compare.merge` is not offered.
    mergeStatus: ?[]const u8 = null,
};

pub const HistoryModel = struct {
    notice: ?Notice = null,
    /// The rows of the sidebar, as `ChangesModel.sidebar`.
    sidebar: Sidebar,
    /// The repository that is open, for the toolbar, as `ChangesModel.repository`.
    repository: ?[]const u8 = null,
    /// The current branch, whose history is listed.
    branch: ?[]const u8 = null,
    /// The name of the worktree that is open, as `ChangesModel.worktree`.
    worktree: ?[]const u8 = null,
    remote: RemoteButton,
    /// The item of the Branch menu, as `ChangesModel.updateFromDefault`.
    updateFromDefault: []const u8,
    /// The item of the Branch menu, as `ChangesModel.checkoutSelected`.
    checkoutSelected: []const u8 = "",
    /// The items of the menu Commit whose words have values, for the commits selected, as the
    /// menu of a commit words them for its commit: Reorder counts the commits it moves, "Reorder
    /// Commit" with none or one selected, "Reorder 3 Commits…"; the item that deletes the tags of
    /// the one commit selected names them, and is null while it has none, or none or several are
    /// selected (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
    reorder: []const u8,
    deleteTag: ?[]const u8 = null,
    /// What the list lists, by name: the branch the sidebar selected, or of History the current
    /// branch, or for a detached HEAD "Detached at 4e99f16"
    /// (docs/adr/index.md#0215).
    title: []const u8 = "",
    /// The commits the list shows: the history of the current branch, of the branch the sidebar
    /// selected, or while a comparison is shown the commits of its tab. Null while the first page
    /// of the branch selected loads.
    commits: ?CommitList = null,
    /// How many commits the list shows, in words: "70 commits" of the history, or of the tab of the
    /// comparison shown (docs/adr/index.md#0144);
    /// "Loading…" while the first page of the branch selected loads.
    commitsLabel: []const u8,
    compare: ?Compare = null,
    /// The commit selected, when it is one and the list shows it.
    commit: ?CommitDetails = null,
    /// The files the selected commits change, as their diff without a file read them; null while
    /// the list doesn't show every commit selected, as are `filesLabel` and the diff.
    files: ?[]const CommittedFile = null,
    /// How many, in words: "3 changed files"; null while no commit is selected.
    filesLabel: ?[]const u8 = null,
    /// The diff of the selected file of the selected commits, or why there is none.
    diff: DiffArea,
    /// The commits moved by the keyboard and where they would go, while a move goes on; null
    /// otherwise.
    moving: ?Moving = null,
};

/// Commits moved by the keyboard in the history: the app core holds which and where, and a shell
/// draws the place and the hint
/// (docs/adr/index.md#0184).
pub const Moving = struct {
    /// The commits moved, newest first.
    shas: []const []const u8,
    /// Where they would go, as a drop into the list has it: right before the commit `sha`, so just
    /// under its row, or at the newest end, over the first row, without one. A shell draws it as
    /// the line a drag shows.
    place: MaybeSha,
    /// What is moved, in words: "Moving: Fix it", "Moving 3 commits". The buttons drawn with it
    /// are worded `move_here` (`reorder.drop`) and `cancel` (`reorder.cancel`).
    hint: []const u8,
};

/// A file of the selected commits or of the stash.
pub const CommittedFile = struct {
    path: []const u8,
    /// The folder it is in, with the slash after it; null at the top of the working tree.
    folder: ?[]const u8 = null,
    /// Its name without the folder.
    name: []const u8,
    kind: ChangeKind,
    /// Its diff is the one shown.
    selected: bool,
};

/// The commit selected in the history, as its details show it.
pub const CommitDetails = struct {
    sha: []const u8,
    /// The first characters of the sha.
    shortSha: []const u8,
    summary: []const u8,
    description: ?[]const u8 = null,
    /// "Ada Lovelace <ada@example.com>"; null where the history doesn't know the author.
    author: ?[]const u8 = null,
    /// The author's name and email apart, and the initials of the name, for an avatar
    /// (docs/adr/index.md#0105); null where the
    /// history doesn't know the author, and the initials where the name is blank.
    authorName: ?[]const u8 = null,
    authorEmail: ?[]const u8 = null,
    initials: ?[]const u8 = null,
    /// When it was written, in the author's time zone: "2026-11-17 14:03 +0100".
    date: ?[]const u8 = null,
    tags: []const []const u8,
};

/// The view model of the menu of a commit. Its other items are texts of the machine.
pub const CommitMenuModel = struct {
    notice: ?Notice = null,
    /// The item that starts moving commits by the keyboard (`commit.reorder`): "Reorder Commit"
    /// for the commit of the menu, "Reorder 3 Commits…" for the commits selected where it is one
    /// of them and each can be written again.
    reorder: []const u8,
    /// The item that deletes the commit's tags: "Delete Tag v1.0", "Delete Tags v1 and v2"; null for
    /// a commit without one. It sends `tag.delete`.
    deleteTag: ?[]const u8 = null,
    /// For a commit with more than one tag, an item per tag that deletes that one: it sends
    /// `tag.deleteOne` with the tag (docs/adr/index.md#0123).
    deleteTags: []const TagItem = &.{},
};

/// An item of a menu that acts on one tag: the tag its action carries, and the item's words.
pub const TagItem = struct {
    tag: []const u8,
    /// "Delete Tag v1.0".
    title: []const u8,
};

/// A tag of a commit, by its name.
pub const Tag = struct {
    tag: []const u8,
};

/// The params of the confirmation that deletes tags: the commit, and the one tag of it to delete,
/// or null for all of them.
pub const DeleteTagParams = struct {
    sha: []const u8,
    tag: ?[]const u8 = null,
};

pub const Shas = struct {
    shas: []const []const u8,
};

/// Where dragged commits were dropped.
pub const DropTarget = union(enum) {
    /// Into the list of commits: right before the commit `sha`, the one of the row above the place,
    /// so under it, or at the newest end, over the first row, without one.
    commitList: MaybeSha,
    /// On a commit, which they are squashed into.
    commit: Commit,
    /// On a branch, which they are picked onto.
    branch: Branch,
};

pub const CommitDrag = struct {
    shas: []const []const u8,
    dropTarget: DropTarget,
};

/// What a confirmation that stashes the changes of the working tree was opened for: the rewrite of
/// the current branch that runs once they are stashed
/// (docs/adr/index.md#0210), a pull that rebases among them, a pull whose merge they are in the way
/// of, and, for the one that overwrites the branch's stash, the stash alone or the switch that
/// leaves the changes
/// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
pub const StashFor = enum {
    /// The rebase of the rebase dialog, onto the base its form holds.
    rebase,
    /// The rebase onto the compared branch, which the comparison's button starts with the strategy
    /// `rebase`.
    rebaseOntoCompared,
    /// A reorder: of the commits a drag dropped into the list, or of those moved by the keyboard.
    reorder,
    /// A squash of the commits a drag dropped on a commit.
    squash,
    /// Stash All Changes: the stash and nothing after it.
    stash,
    /// A switch of branches that leaves the changes on the branch left.
    checkout,
    /// A pull that rebases the current branch (`Status.pullRebases`).
    pull,
    /// A pull that merges, which fetched and merged nothing: changes are in the way of its merge
    /// (`RemoteEnd.inTheWay`).
    pullMerge,
};

/// The params of `ConfirmOverwriteStashDialog`: what the stash is made for, the branch a switch
/// goes to, and the commits a drag dropped and where
/// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
pub const OverwriteStashParams = struct {
    stashFor: StashFor,
    branch: ?[]const u8 = null,
    remote: ?[]const u8 = null,
    shas: ?[]const []const u8 = null,
    dropTarget: ?DropTarget = null,
};

/// The params of `StashBeforeRebaseDialog`: what it was opened for, and the commits a drag dropped
/// and where, for a reorder or a squash a drag asked for. A move by the keyboard is the app core's,
/// and names neither.
pub const StashBeforeRebaseParams = struct {
    stashFor: StashFor,
    shas: ?[]const []const u8 = null,
    dropTarget: ?DropTarget = null,
};

/// What `Git.StashPush` did: it made a stash, where `refs/stash` names another commit after it
/// than before (docs/adr/index.md#0218).
pub const Stashed = struct {
    stashed: bool,
};

/// The params of `Op.StashAndRebase`: whether its base is the rebase dialog's or the compared branch.
pub const StashForParams = struct {
    stashFor: StashFor,
};

/// The params of `Op.StashAndReorder` and `Op.StashAndSquash`: the commits a drag dropped and where;
/// neither for commits moved by the keyboard.
pub const StashedDrop = struct {
    shas: ?[]const []const u8 = null,
    dropTarget: ?DropTarget = null,
};

/// The params of `SquashDialog` and `Op.SquashCommits`: the commits a drag dropped and the commit
/// it dropped them on, which every way to them gives.
pub const SquashDrop = struct {
    shas: ?[]const []const u8 = null,
    dropTarget: ?DropTarget = null,
};

pub const StashModel = struct {
    notice: ?Notice = null,
    /// The rows of the sidebar, as `ChangesModel.sidebar`.
    sidebar: Sidebar,
    /// The repository that is open, for the toolbar, as `ChangesModel.repository`.
    repository: ?[]const u8 = null,
    branch: ?[]const u8 = null,
    /// The name of the worktree that is open, as `ChangesModel.worktree`.
    worktree: ?[]const u8 = null,
    remote: RemoteButton,
    /// The item of the Branch menu, as `ChangesModel.updateFromDefault`.
    updateFromDefault: []const u8,
    /// The item of the Branch menu, as `ChangesModel.checkoutSelected`.
    checkoutSelected: []const u8 = "",
    /// The files the stash holds.
    files: ?[]const CommittedFile = null,
    /// The diff of the selected file of the stash, or why there is none.
    diff: DiffArea,
};

/// A repository of the list: its path, which tells two of one name apart, and its name, its alias
/// or the last part of its path, as the main views' `repository` names the one open.
pub const RepositoryItem = struct {
    path: []const u8,
    name: []const u8,
    /// The row's alternate, with Option held, which opens it in a window of its own: "demo in New
    /// Window".
    inNewWindow: []const u8,
};

/// The view model of the list of repositories, which the toolbar's repository button opens
/// (docs/adr/index.md#0164).
pub const RepositoryListModel = struct {
    notice: ?Notice = null,
    repositories: ?[]const RepositoryItem = null,
    /// The path of the repository that is open.
    current: ?[]const u8 = null,
};

pub const Repository = struct {
    repository: []const u8,
};

/// What a read of the status is asked: the working tree it reads in, the repository's own folder
/// or a worktree open in it, and the repository as the list names it, which is `worktree` where
/// the repository itself is read. The status names the worktree read in by `worktree`, and the
/// folder of `repository` by `repository`, which git names by its path without the links on the
/// way to it (docs/adr/0244-the-main-worktree-is-named-as-the-list-names-it.md).
pub const StatusRead = struct {
    worktree: []const u8,
    repository: []const u8,
    /// The tags of the repository that wait for its next push, which the status says are gone where
    /// the repository lacks one (`Status.goneTags`)
    /// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    tags: []const []const u8 = &.{},
    /// The counts of the branches the app core holds, which the status answers and doesn't count
    /// again (`Status.branchCounts`).
    counted: Counted = .{},
};

/// The repository a view or a call is about, or none for the current one.
pub const MaybeRepository = struct {
    repository: ?[]const u8 = null,
};

/// A branch as the comparison lists it to compare with
/// (docs/adr/index.md#0116). Its marks are texts of the
/// machine, each shown where its bool says so, both where both hold
/// (docs/adr/index.md#0192).
pub const BranchItem = struct {
    name: []const u8,
    /// It is checked out: the row has the check mark.
    current: bool,
    /// It is the default branch the status names (`Status.defaultBranch`), marked "Default"
    /// (`texts.default_branch`).
    isDefault: bool,
    /// The remote has it (`Status.published`). A row whose `published` is false is marked "Not
    /// published" (`texts.not_published`); a published one has no mark.
    published: bool,
    /// The commits the current branch has that it hasn't, and it has that the current one hasn't,
    /// as GitHub Desktop's row counts them; null while they are not counted.
    counts: ?AheadBehind = null,
    /// Both counts, behind first, as GitHub Desktop's row shows them: "0↓ 3↑"; null while they are
    /// not counted.
    badge: ?[]const u8 = null,
};

/// A worktree of the current repository, named by the absolute path of its folder, as
/// `git worktree list` names it and `WorktreeInfo.path` has it: the main one or a linked one
/// (docs/adr/index.md#0115).
pub const Worktree = struct {
    worktree: []const u8,
};

/// A worktree as a row of the sidebar shows it (docs/adr/index.md#0225).
/// Its path is its folder and its name, as a file row has them
/// (docs/adr/index.md#0103).
pub const WorktreeItem = struct {
    /// The folder of the worktree, absolute: what `worktree.select` and the menu of the row name.
    path: []const u8,
    /// The folder it is in, with the slash after it: `/r/`; null for none.
    folder: ?[]const u8 = null,
    /// The name of its folder: `wt-1`.
    name: []const u8,
    /// The branch it has checked out; null for a detached HEAD.
    branch: ?[]const u8 = null,
    /// What it has checked out, in words: the branch, or "Detached at 4e99f16".
    checkedOut: []const u8,
    /// It is the one that is open: the row has the check mark.
    current: bool,
    /// The main worktree, the repository's own folder; the others are linked ones.
    main: bool,
    /// git keeps it from being removed until it is unlocked.
    locked: bool = false,
    /// Its folder is gone.
    prunable: bool = false,
    /// The menu of the row offers removing it: a linked worktree that is not the one open.
    removable: bool = false,
};

/// The repository that is current, by its path in the list, and the working tree open in it:
/// another of its worktrees, or null for its own folder.
pub const OpenRepository = struct {
    repository: []const u8,
    worktree: ?[]const u8 = null,
};

/// A repository of the list, and the worktree of it that is open in place of its own folder.
pub const RepositoryWorktree = struct {
    repository: []const u8,
    worktree: []const u8,
};

pub const DiffLayout = struct {
    layout: Layout,
};

/// An option of the next commit, which `commitOptions.toggle` turns on or off, in the order of
/// the menu that offers them
/// (docs/adr/index.md#0171).
pub const CommitOption = enum { bypassHooks, signedOffBy, allowEmpty };

pub const CommitOptionToggle = struct {
    option: CommitOption,
};

/// An option of the next commit as its menu offers it.
pub const CommitOptionItem = struct {
    option: CommitOption,
    /// Its words: "Bypass Commit Hooks".
    label: []const u8,
    on: bool,
};

/// The view model of `CommitOptionsMenu`: an item for each option, in the order of
/// `CommitOption`.
pub const CommitOptionsModel = struct {
    notice: ?Notice = null,
    items: []const CommitOptionItem,
};

/// The options of the next commit that are on, as the commit form shows them beside the button
/// that opens their menu.
pub const CommitOptionsOn = struct {
    /// The options that are on, in the order of the menu.
    options: []const CommitOption = &.{},
    /// How many are on, in words, while one is: "1 option", "2 options".
    label: ?[]const u8 = null,
};

pub const MergeStrategy = enum {
    merge,
    squash,
    rebase,

    /// The strategy as the menu under the comparison's button offers it, and the button while it
    /// is picked.
    pub fn text(strategy: MergeStrategy) []const u8 {
        return switch (strategy) {
            .merge => "Create a merge commit",
            .squash => "Squash and merge",
            .rebase => "Rebase",
        };
    }
};

/// A strategy the menu under the comparison's button offers, and whether it is the one picked.
pub const MergeStrategyItem = struct {
    strategy: MergeStrategy,
    selected: bool,
    /// What it does with the branches of the comparison: "The commits of feature-x are combined
    /// into one commit on main" (docs/adr/index.md#0142).
    description: []const u8 = "",
};

/// The view model of the menu that picks how the comparison's button brings the compared branch in.
pub const MergeStrategyModel = struct {
    notice: ?Notice = null,
    /// Every strategy, in the order the menu offers them; one is selected.
    strategies: []const MergeStrategyItem,
};

pub const MergeStrategyChoice = struct {
    strategy: MergeStrategy,
};

pub const RemoveRepositoryChoice = struct {
    moveToTrash: ?bool = null,
};

pub const MaybeBranch = struct {
    branch: ?[]const u8 = null,
};

/// The branch a checkout goes to, as the action or the menu that asked for it names it: a local
/// one, or with `remote` a remote's, whose local branch is checked out or made; neither for the
/// one the history shows, or the one just created
/// (docs/adr/index.md#0215).
pub const CheckoutParams = struct {
    branch: ?[]const u8 = null,
    remote: ?[]const u8 = null,
};

/// A commit that may be named; what the menu bar's items of a commit are given: the one commit
/// the history has selected, null while none or several are
/// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub const MaybeSha = struct {
    sha: ?[]const u8 = null,
};

/// The commit a new branch starts at.
pub const StartPoint = struct {
    startPoint: []const u8,
};

/// The commit a new branch starts at, or none for the current branch.
pub const MaybeStartPoint = struct {
    startPoint: ?[]const u8 = null,
};

/// What Commit › Create Branch from Commit… is given: the one commit the history has selected,
/// which its condition reads, as the start of the branch; null while none or several are
/// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub const SelectedStart = struct {
    sha: ?[]const u8 = null,
    startPoint: ?[]const u8 = null,
};

/// Where the changes go when the branch is switched: they stay on the
/// branch, stashed, or come along.
pub const LeaveOrBring = enum {
    leave,
    bring,

    /// The choice without the branches it names, which the dialog's model words.
    pub fn text(choice: LeaveOrBring) []const u8 {
        return switch (choice) {
            .leave => "Leave my changes",
            .bring => "Bring my changes",
        };
    }
};

pub const SwitchBranchChoice = struct {
    changes: LeaveOrBring,
};

pub const DeleteBranchChoice = struct {
    deleteRemote: ?bool = null,
};

/// What the merge dialog opens with: each fills the field of its name.
pub const MergeParams = struct {
    branch: ?[]const u8 = null,
    mergeOrSquash: ?MergeOrSquash = null,
};

/// The view model of a dialog with a form. The label of a field is the
/// text `<Form>_<field>` of the machine.
pub const FormDialogModel = struct {
    notice: ?Notice = null,
    title: []const u8,
    /// The text of the primary button, which submits the form.
    primary: []const u8,
    /// What the dialog says between its title and its fields, as an alert's informative text over
    /// its text field: the question of git's it asks; null for nothing.
    message: ?[]const u8 = null,
    /// What the dialog says under its fields, such as where a new branch
    /// starts; null for nothing.
    explanation: ?[]const u8 = null,
    /// The branches its field `branch` offers to pick from, where the form has one: those of
    /// `AddWorktreeDialog` that no worktree has checked out. Null for a dialog that offers none.
    branches: ?[]const []const u8 = null,
    /// Where the form has the name and the email of a repository's own config, whether they can be
    /// edited: false while git's global config is picked, whose name and email they show
    /// read-only. Null for a dialog without them
    /// (docs/adr/index.md#0143).
    identityEditable: ?bool = null,
    /// Where the form picks the license of a new repository, whether the license picked names a
    /// year (`License.namesHolder`): a shell shows the field `year` only while it is true. Null for
    /// a dialog without a license
    /// (docs/adr/index.md#0193).
    licenseNamesYear: ?bool = null,
    /// Where the form signs in to a remote for git, whether it asks for the username: false where
    /// the URL names it, which git asks no more for, and a shell leaves the field out, as GitHub
    /// Desktop does. Null for a dialog that signs in to none
    /// (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    asksUsername: ?bool = null,
    /// Whether the dialog opens with the focus in its first empty field that shows, as one of git's
    /// question does, a sign-in, a passphrase or another answer; false where the platform starts it
    /// (docs/ux/macos-conventions.md, "Dialogs that ask for a password").
    focusesFirstEmpty: bool = false,
    /// The panes of the app's settings, in their order, each a button of the window's toolbar;
    /// null for another dialog. A pane of what the shell can't do is not among them
    /// (docs/adr/index.md#0175).
    panes: ?[]const SettingsPane = null,
    /// The pane of the app's settings shown, which titles the window; null for another dialog
    /// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
    pane: ?SettingsPane = null,
    /// The choices of the app's settings for the editor and for the terminal, "Default" first;
    /// null for another dialog
    /// (docs/adr/index.md#0207).
    editors: ?[]const ProgramItem = null,
    terminals: ?[]const ProgramItem = null,
};

/// A pane of the app's settings, with its name, which titles the window while it shows
/// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
pub const SettingsPane = enum {
    /// The editor and the terminal things open in.
    integrations,
    /// The identity of git's global config, the branch a new repository starts on, and the button
    /// that opens the file.
    git,
    /// The confirmations, and what a branch switch does with the changes.
    prompts,

    pub fn text(pane: SettingsPane) []const u8 {
        return switch (pane) {
            .integrations => "Integrations",
            .git => "Git",
            .prompts => "Prompts",
        };
    }

    /// The pane the saved state names: one this GitDesk doesn't know, which a newer one wrote, is
    /// the first, so the file still reads (docs/adr/0235-what-gitdesk-saves-on-disk.md).
    pub fn jsonParse(
        a: std.mem.Allocator,
        source: anytype,
        options: std.json.ParseOptions,
    ) std.json.ParseError(@TypeOf(source.*))!SettingsPane {
        const name = try std.json.innerParse([]const u8, a, source, options);
        return std.meta.stringToEnum(SettingsPane, name) orelse .integrations;
    }

    pub fn jsonParseFromValue(
        a: std.mem.Allocator,
        source: std.json.Value,
        options: std.json.ParseOptions,
    ) std.json.ParseFromValueError!SettingsPane {
        const name = try std.json.innerParseFromValue([]const u8, a, source, options);
        return std.meta.stringToEnum(SettingsPane, name) orelse .integrations;
    }
};

/// The pane of the settings to show, the payload of `settings.pane.select`.
pub const SettingsPanePick = struct {
    pane: SettingsPane,
};

/// A field of the app's settings, one per field of `AppSettingsFields`, in their order.
pub const SettingsField = enum {
    editor,
    terminal,
    name,
    email,
    defaultBranch,
    removingRepositories,
    discardingChanges,
    discardingChangesPermanently,
    discardingStash,
    checkingOutCommit,
    forcePushing,
    undoCommit,
    removingWorktrees,
    committingHiddenChanges,
    branchSwitchBehavior,

    comptime {
        const fields = @typeInfo(AppSettingsFields).@"struct".field_names;
        const cases = @typeInfo(SettingsField).@"enum".field_names;
        std.debug.assert(fields.len == cases.len);
        for (fields, cases) |field, case| std.debug.assert(std.mem.eql(u8, field, case));
    }
};

/// The field of the settings a control applies, the payload of `settings.apply`: a checkbox, a
/// pop-up button or a radio button as it changes, a text field as it is left or Return is pressed
/// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
pub const SettingsApply = struct {
    field: SettingsField,
};

/// The view model of `MissingRepositoryView`: the repository of the window that can't be found,
/// as GitHub Desktop says it.
pub const MissingRepositoryModel = struct {
    notice: ?Notice = null,
    /// "Can't find "demo"".
    title: []const u8,
    /// "It was last seen at /r/demo."
    details: []const u8,
};

/// The view model of `AboutDialog`: the app's name and its version, as `build.zig.zon` states it,
/// which are texts of the machine too (`about_name`, `about_version`). It offers the release notes
/// and the third-party notices, and no check for updates
/// (docs/adr/0254-gitdesk-checks-for-no-updates.md).
pub const AboutModel = struct {
    notice: ?Notice = null,
    /// "GitDesk".
    name: []const u8 = "",
    /// "Version 0.1.0".
    version: []const u8 = "",
};

/// The view model of `KeyboardShortcutsDialog`, the view of the window Keyboard Shortcuts: its
/// title. The shell lists in it the items of its menus that have a key, by the titles and with
/// the keys its menus are made with: the keys are the shell's, and the core holds none of them.
pub const KeyboardShortcutsModel = struct {
    notice: ?Notice = null,
    /// "Keyboard Shortcuts".
    title: []const u8 = "",
};

/// The view model of a dialog that shows a text the app ships, `ReleaseNotesDialog` and
/// `ThirdPartyNoticesDialog`: its title, and the text, Markdown the shell shows as plain text
/// (`src/shipped.zig`).
pub const ShippedTextModel = struct {
    notice: ?Notice = null,
    /// "Release Notes".
    title: []const u8 = "",
    text: []const u8 = "",
};

/// The view model of `ErrorDialog`, worded from the error the dialog holds: its title says what
/// failed, as "Couldn't Push", and its message why, the error's cause.
pub const ErrorModel = struct {
    notice: ?Notice = null,
    title: []const u8 = "",
    message: []const u8 = "",
};

/// The model of the app's error, which no window shows: an alert's title, which says what failed,
/// as "Couldn't Open the Page", and its informative text, the error's cause
/// (docs/adr/0270-the-apps-error-has-a-model-the-app-core-builds.md).
pub const AppErrorModel = struct {
    title: []const u8,
    text: []const u8,
};

/// The view model of a dialog that picks a branch: to merge into the current
/// one, to rebase it onto, or to pick a commit onto.
pub const BranchPickModel = struct {
    notice: ?Notice = null,
    /// "Merge into main".
    title: []const u8,
    /// The text of the primary button, which submits the form.
    primary: []const u8,
    /// The branches to pick from: every branch but the current one.
    branches: []const []const u8,
    /// What a submit does with the branch picked: "This will merge
    /// feature-x into main". Null while no branch to pick is picked.
    status: ?[]const u8 = null,
};

/// What a dialog that asks before it acts says, and how its primary button
/// looks. Cancel is the shell's word.
pub const Confirmation = struct {
    title: []const u8,
    /// What the dialog asks or warns of, with what it names in it: a path,
    /// lines, a commit, a tag, a worktree, a branch or the operation.
    message: []const u8,
    /// The text of the primary button, which submits.
    primary: []const u8,
    /// The primary button destroys what can't be got back: no button is the
    /// default, so people read before they confirm. Otherwise the primary
    /// button is the default.
    destructive: bool,
};

/// The view model of a dialog that asks before it acts. The submit of
/// `RemoveRepositoryDialog` carries whether the repository goes to the trash,
/// the state of the box `moveToTrash` words (ADR 0256).
pub const ConfirmModel = struct {
    notice: ?Notice = null,
    confirmation: Confirmation,
    /// The box of `RemoveRepositoryDialog` that also moves the folder to the trash: "Also move this
    /// repository to the Trash", with the name of the trash of the platform the core is built for;
    /// null for any other confirmation (ADR 0256). A confirmation that has it submits with
    /// `repository.remove.submit` and the box's state, any other with `dialog.submit`.
    moveToTrash: ?[]const u8 = null,
    /// The box "Do not show this message again", for a confirmation a setting can turn off; null
    /// for one that has no setting
    /// (docs/adr/index.md#0119).
    dontShowAgain: ?DontShowAgain = null,
};

/// The box of a confirmation that turns its prompt off once the dialog is confirmed.
pub const DontShowAgain = struct {
    /// The setting the box turns off.
    prompt: Prompt,
    /// "Do not show this message again".
    text: []const u8,
    /// The box is ticked: `prompt.dontShowAgain.toggle` ticks it and clears it.
    checked: bool,
};

/// The view model of the dialog that deletes a branch.
pub const DeleteBranchModel = struct {
    notice: ?Notice = null,
    confirmation: Confirmation,
    /// The remote has a branch of the name: only then the dialog shows the
    /// box whose state the submit carries as `deleteRemote`.
    remoteBranchExists: bool,
    /// The text of that box.
    deleteRemote: []const u8,
};

/// A choice of the dialog that switches branches with changes, in words
/// that name the branches.
pub const LeaveOrBringChoice = struct {
    changes: LeaveOrBring,
    /// "Leave my changes on main", "Bring my changes to feature-x".
    text: []const u8,
    /// What the choice overwrites, shown under it while it is chosen: the branch's stash, which
    /// leaving the changes overwrites; null where it overwrites nothing
    /// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
    warning: ?[]const u8 = null,
};

/// The view model of the dialog that asks where the changes go when the
/// branch is switched.
pub const SwitchBranchModel = struct {
    notice: ?Notice = null,
    confirmation: Confirmation,
    /// What the submit can carry as `changes`, in the order the dialog
    /// offers them; the first is chosen when it opens.
    changes: []const LeaveOrBringChoice,
};

/// A conflicted file, as a row of the conflicts dialog shows it: what the conflict is, and the
/// choices of a side, each worded by what that side did to the file
/// (docs/adr/index.md#0167).
pub const ConflictedFile = struct {
    path: []const u8,
    /// The folder it is in, with the slash after it; null at the top of the working tree.
    folder: ?[]const u8 = null,
    /// Its name without the folder.
    name: []const u8,
    /// What each side did to it: "Modified on main, deleted on the merged branch".
    conflict: []const u8,
    /// The choice that takes the head side (`conflict.useHead`): "Use the modified file from
    /// main", "Use the added file from main", "Delete the file, as main did". Where both sides
    /// deleted the file, the one choice the row offers: "Delete the file"
    /// (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
    useHead: []const u8,
    /// The choice that takes the incoming side (`conflict.useIncoming`), worded as `useHead`;
    /// null where both sides deleted the file, and `useHead` is the one choice.
    useIncoming: ?[]const u8 = null,
};

/// A file whose conflict was resolved, as a row of the conflicts dialog shows it under the
/// conflicted ones: it offers `conflict.undo` with its path, and nothing else
/// (docs/adr/index.md#0173).
pub const ResolvedFile = struct {
    path: []const u8,
    /// The folder it is in, with the slash after it; null at the top of the working tree.
    folder: ?[]const u8 = null,
    /// Its name without the folder.
    name: []const u8,
    /// What it is: "Resolved".
    resolution: []const u8,
};

/// The view model of the conflicts dialog: the conflicted files, the files resolved, and the
/// words that name the operation.
pub const ConflictsModel = struct {
    notice: ?Notice = null,
    operation: ?Operation = null,
    /// The files that are still conflicted, a row each.
    conflicts: ?[]const ConflictedFile = null,
    /// The files whose conflict was resolved while the operation waits, a row each under the
    /// conflicted ones.
    resolved: []const ResolvedFile = &.{},
    /// "Resolve conflicts before Merge".
    title: []const u8,
    /// How many files are left: "2 conflicted files", "All conflicted files have been resolved"
    /// where files were and all are, as `resolved` lists them; what a patch not applied is. Null
    /// where no file was conflicted and no patch is not applied: at an `edit` step, and at a pick
    /// that brings nothing
    /// (docs/adr/index.md#0188).
    summary: ?[]const u8 = null,
    /// "Resolve the files with your tool of choice, or close this dialog to resolve them later.",
    /// while `conflicts` has a row; null otherwise.
    elsewhere: ?[]const u8 = null,
    /// The button that aborts: "Abort Merge"; null where nothing waits, and for the conflicts a
    /// command left that is over, which have nothing to abort
    /// (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
    abortButton: ?[]const u8 = null,
    /// The button that continues: "Continue Merge"; null where nothing waits
    /// to be continued, and while the patch a `git am` stopped at is not applied.
    continueButton: ?[]const u8 = null,
    /// The button that skips the patch a `git am` or a rebase that applies patches stopped at
    /// (`operation.skip`): "Skip Patch", or "Skip Commit" for a rebase, while it is not applied;
    /// null otherwise
    /// (docs/adr/index.md#0177,
    /// docs/adr/index.md#0181).
    skipButton: ?[]const u8 = null,
};

pub const DiscardParams = struct {
    path: ?[]const u8 = null,
    from: ?u32 = null,
    to: ?u32 = null,
    /// The whole hunk around the lines `from` to `to` is meant, not the lines alone.
    wholeHunk: ?bool = null,
};

/// A changed file whose changes a discard throws away.
pub const DiscardFile = struct {
    path: []const u8,
    /// The last commit has the file: it is restored from there, not deleted.
    committed: bool,
};

/// How much of the changes a discard throws away.
pub const DiscardRequest = union(enum) {
    /// Every change of the working tree.
    all,
    /// The changes of a file.
    file: DiscardFile,
    /// Some changed lines of a file, those of the gutter's lines or of its hunk: the patch that
    /// is taken back out of the working tree.
    lines: FilePatch,
};

/// Changed lines of one file, as hunks of its diff against the last commit: a patch. Its hunks
/// have the numbers of the patch git applies; the numbers of their lines are not read
/// (docs/adr/index.md#0113).
pub const FilePatch = struct {
    /// Relative to the top of the working tree.
    path: []const u8,
    hunks: []const DiffHunk,
};

/// What `Git.Apply` does with a patch.
pub const PatchAction = enum {
    /// Adds it to the index, which holds the last commit: the lines a commit takes of a file.
    /// A file git doesn't track is added as one it is to track first.
    stage,
    /// Takes it back out of the working tree: the lines a discard throws away.
    discard,
};

/// A patch of one or more files, and what `Git.Apply` does with it.
pub const Patch = struct {
    files: []const FilePatch,
    action: PatchAction,
};

/// The app's state that survives a restart, as `State.Read` reads it.
pub const SavedState = struct {
    welcomeCompleted: bool,
    /// The working trees GitDesk knows, in the order they were added.
    repositories: []const []const u8,
    /// The repositories open in windows at the last quit, the one in front last: the windows the
    /// start opens again
    /// (docs/adr/0235-what-gitdesk-saves-on-disk.md).
    windows: []const []const u8 = &.{},
    /// The repositories that are shown under another name than the last part of their path.
    aliases: []const RepositoryAlias = &.{},
    diff: DiffSettings,
    /// The repositories that have another of their worktrees open in place of their own folder.
    worktrees: []const RepositoryWorktree = &.{},
    /// The app's settings; a file that holds none has the defaults.
    settings: StateSettings = .{},
    /// The tags made in GitDesk that no push has taken yet, of each repository that has any
    /// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    tagsToPush: []const RepositoryTags = &.{},
};

/// The tags made in GitDesk that wait for the next push of the repository `repository`, the
/// path the list names it by, in the order they were made; `State.TagsToPush` saves them, and an
/// empty list leaves none of it
/// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
pub const RepositoryTags = struct {
    repository: []const u8,
    tags: []const []const u8 = &.{},
};

/// The three numbers of a version of git: `2.54.0`.
pub const Version = struct {
    major: u32,
    minor: u32,
    patch: u32,

    /// How `a` is ordered against `b`: by the major number, then the minor one, then the patch.
    pub fn order(a: Version, b: Version) std.math.Order {
        const pairs = [_][2]u32{ .{ a.major, b.major }, .{ a.minor, b.minor }, .{ a.patch, b.patch } };
        for (pairs) |pair| switch (std.math.order(pair[0], pair[1])) {
            .eq => {},
            else => |o| return o,
        };
        return .eq;
    }

    /// The three numbers, with dots between them.
    pub fn format(v: Version, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("{d}.{d}.{d}", .{ v.major, v.minor, v.patch });
    }
};

/// The git the executors run: the path of the program the settings name, and its version as
/// `git --version` prints it, without what follows the numbers
/// (docs/adr/index.md#0162). The
/// result of `Git.Version`, and the data of `Git.TooOld`.
pub const GitVersion = struct {
    program: []const u8,
    version: Version,
};

/// The name and email of git's global config, if it has either, and the branch a new repository
/// starts on, `init.defaultBranch`, if it names one.
pub const MaybeIdentity = struct {
    identity: ?Identity = null,
    defaultBranch: ?[]const u8 = null,
};

/// The branch a repository GitDesk makes starts on where git's global config names none, as
/// GitHub Desktop's `DefaultBranchInDesktop`.
pub const new_repository_branch = "main";

/// A value of git's global config GitDesk writes: `user.name`, `user.email`, and
/// `init.defaultBranch`, the branch a new repository starts on.
pub const ConfigKey = enum { userName, userEmail, initDefaultBranch };

pub const ConfigValue = struct {
    key: ConfigKey,
    value: []const u8,
};

/// GitDesk forgets a repository.
pub const ForgetRepository = struct {
    repository: []const u8,
};

/// What a quit saves: the repositories open in windows, the one in front last
/// (docs/adr/0235-what-gitdesk-saves-on-disk.md).
pub const OpenWindows = struct {
    windows: []const []const u8,
};

pub const RepositoryAlias = struct {
    /// The path of the repository.
    repository: []const u8,
    alias: []const u8,
};

/// What `State.Rename` saves of a repository: the alias it is shown under, or none, which names it
/// by the last part of its path
/// (docs/adr/index.md#0172).
pub const RepositoryRename = struct {
    /// The path of the repository.
    repository: []const u8,
    alias: ?[]const u8 = null,
};

pub const Identity = struct {
    name: []const u8,
    email: []const u8,
};

pub const OpenExternalParams = struct {
    path: ?[]const u8 = null,
    worktree: ?[]const u8 = null,
};

pub const CopyParams = struct {
    path: ?[]const u8 = null,
    sha: ?[]const u8 = null,
    branch: ?[]const u8 = null,
    /// The remote of the branch of a remote's row menu: its name is copied as `origin/feature`.
    remote: ?[]const u8 = null,
};

pub const ClipboardText = struct {
    text: []const u8,
};

pub const CreateBranchRequest = struct {
    name: []const u8,
    from: ?[]const u8 = null,
};

pub const MergeRequest = struct {
    branch: []const u8,
    strategy: MergeStrategy,
};

/// What `Git.Switch` checks out: the local branch `branch`; with `track`, a branch of that name
/// made from the remote's branch and tracking it, in one command, which git refuses where the
/// name is taken or the remote's branch is not there
/// (docs/adr/index.md#0215).
pub const SwitchRequest = struct {
    branch: []const u8,
    track: ?RemoteBranch = null,
};

pub const CherryPickParams = struct {
    sha: ?[]const u8 = null,
    shas: ?[]const []const u8 = null,
};

/// The side a conflicted file is resolved to, `head` (git's ours) or `incoming` (git's theirs),
/// or the undo of that
/// (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
pub const ConflictChoice = enum { head, incoming, undo };

pub const ResolveConflictRequest = struct {
    path: []const u8,
    choice: ConflictChoice,
};

/// A file that may be named; what the menu bar's items of a file are given: the changed file
/// selected in the changes, the file of a commit selected in the history, null while none is
/// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub const MaybePath = struct {
    path: ?[]const u8 = null,
};

/// Where the dialog that creates a repository starts, its folder and its name, from the path the
/// dialog that adds one holds, which its "create a repository" takes the place of; and what that
/// action is given (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub const NewRepositoryAt = struct {
    name: ?[]const u8 = null,
    path: ?[]const u8 = null,
};

pub const LoadDiffParams = struct {
    path: ?[]const u8 = null,
    shas: ?[]const []const u8 = null,
    hunk: ?u32 = null,
    direction: ?Direction = null,
};

/// A file of the selected commits.
pub const CommitsFile = struct {
    shas: []const []const u8,
    path: []const u8,
};

/// Whose diff: a file of the working tree, a file of the selected commits,
/// the selected commits with all their files, or a file of the stash.
pub const DiffOf = union(enum) {
    working: Path,
    commit: CommitsFile,
    commits: Shas,
    stash: Path,

    /// The file the diff is of; null for the diff of commits with all their files.
    pub fn path(of: DiffOf) ?[]const u8 {
        return switch (of) {
            .working, .stash => |file| file.path,
            .commit => |file| file.path,
            .commits => null,
        };
    }
};

/// A diff that shows more of its file than the context around its changes.
pub const ExpandedDiff = struct {
    of: DiffOf,
    /// The lines of the new file to show beside the changes and the context around them.
    shown: []const LineSpan,
};

/// The diff to read and how much of its file it shows.
pub const DiffExtent = union(enum) {
    /// The changes and the context around them.
    plain: DiffOf,
    /// The changes, the context around them, and more lines of the file.
    expanded: ExpandedDiff,
    /// The whole file.
    wholeFile: DiffOf,
};

/// The diff to read, how much of its file it shows, and whether it hides white space.
pub const DiffRequest = struct {
    extent: DiffExtent,
    /// A change of white space alone is no change, as `git diff -w` reads it: a line whose white
    /// space alone changed is a line of context, as the new file has it
    /// (docs/decisions.md, "Hide Whitespace").
    hideWhitespace: bool = false,

    /// Whose diff it is.
    pub fn of(request: DiffRequest) DiffOf {
        return switch (request.extent) {
            .plain, .wholeFile => |diff| diff,
            .expanded => |diff| diff.of,
        };
    }
};

/// The lines `from` to `to` of a file, counted from 1.
pub const LineSpan = struct {
    from: u32,
    to: u32,
};

/// The diff of one file. A diff of commits without a file has no hunks.
pub const LoadedDiff = struct {
    path: ?[]const u8 = null,
    content: DiffContent = .text,
    hunks: []const DiffHunk = &.{},
    /// The files a diff of commits without a file changes, in the order git lists them; empty for
    /// the diff of a file.
    files: []const ChangedFile = &.{},
    /// A line of it is not UTF-8: its text has U+FFFD in place of the bytes that are not, so its
    /// lines are no patch git applies, and none of them can be picked
    /// (docs/adr/index.md#0150).
    notUtf8: bool = false,
    /// It was read hiding white space, and the file changes nothing but white space: it has no
    /// hunks (docs/decisions.md, "Hide Whitespace").
    onlyWhitespace: bool = false,

    /// A line of the file is not shown: a hunk can still grow up or down.
    pub fn canExpand(diff: LoadedDiff) bool {
        for (diff.hunks) |hunk| if (hunk.growsUp or hunk.growsDown) return true;
        return false;
    }
};

pub const SaveDiffSettingsParams = struct {
    layout: ?Layout = null,
};

pub const SetCommitOptionParams = struct {
    option: CommitOption,
};

pub const SetMergeStrategyParams = struct {
    strategy: MergeStrategy,
};

pub const CommitFlag = enum { bypassHooks, signedOffBy };

pub const CommitRequest = struct {
    summary: []const u8,
    description: []const u8,
    /// The files the commit takes whole.
    paths: []const []const u8,
    /// The files it takes some lines of: the patch of those lines, added to the index after
    /// `paths` (docs/adr/index.md#0113).
    lines: []const FilePatch = &.{},
    allowEmpty: bool,
    options: []const CommitFlag,
    /// The status names an operation: the index holds its result, and is not set back.
    keepIndex: bool = false,
};

/// What `Git.Commit` commits: the index, with this message.
pub const CommitMessage = struct {
    summary: []const u8,
    description: []const u8,
    /// The last commit is replaced.
    amend: bool,
    allowEmpty: bool,
    options: []const CommitFlag,
};

pub const Paths = struct {
    paths: []const []const u8,
};

/// A file of the working tree of the call's subject, and all it holds.
pub const FileText = struct {
    /// Relative to the top of the working tree.
    path: []const u8,
    text: []const u8,
};

/// A line to add at the end of a file of the working tree of the call's subject.
pub const FileLine = struct {
    /// Relative to the top of the working tree.
    path: []const u8,
    line: []const u8,
};

/// What undoing the last commit puts back into the commit form.
pub const UndoCommitRequest = struct {
    /// The summary of the commit that is undone.
    message: []const u8,
    /// Its description, empty where it has none or the history doesn't know it.
    description: []const u8 = "",
    /// The commit undone where it is the first of its branch, which has no parent to go back
    /// to: the branch's ref is deleted, and HEAD is on the branch without a commit. Null where
    /// HEAD has a parent, which a soft reset goes back to
    /// (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md).
    first: ?[]const u8 = null,
};

/// How a push goes beside pushing the branch and the tags of its commits.
pub const PushKind = enum {
    plain,
    /// Over what the remote has, if it is what was fetched last.
    force,
    /// The branch is new on the remote, and tracks it from now on.
    publish,
};

pub const PushRequest = struct {
    branch: []const u8,
    kind: PushKind,
    /// The tags made in GitDesk that wait for the push, which it names after the branch, whatever
    /// their commit and their kind
    /// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    tags: []const []const u8 = &.{},
    /// git may ask the person (`FetchRequest.mayAsk`).
    mayAsk: bool = false,
};

/// What `Git.Fetch` and `Git.Pull` fetch: the remote of `branch`.
pub const FetchRequest = struct {
    branch: []const u8,
    /// git may ask the person, through the askpass helper, where its call can ask: one the person
    /// made in a window that shows a view, which is no task's and doesn't stop. Without it the
    /// command gets no helper, and fails as git does where nothing answers
    /// (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    mayAsk: bool = false,
};

/// The params of a reorder: the commits a drag moves. Commits moved by the keyboard are those the
/// app core holds
/// (docs/adr/index.md#0184).
pub const ReorderParams = struct {
    shas: ?[]const []const u8 = null,
};

/// The commits a reorder moves and their place: right before the commit `before`, the one above
/// the place, which becomes the child of the newest of them, or at the newest end without one.
/// Every place has a commit loaded to name, the one under the last row and the one under the
/// first commit too.
pub const CommitsBefore = struct {
    shas: []const []const u8,
    before: ?[]const u8 = null,
};

/// A page of the history of `from`: the `limit` commits after its first `offset`, newest first.
/// `from` is the sha of the newest commit loaded, so the page continues the history loaded whatever
/// HEAD is when it is read, or a branch's full ref, `refs/heads/feature`, for the first page of a
/// branch, so a tag of its name is not read
/// (docs/adr/index.md#0215).
pub const HistoryPage = struct {
    from: []const u8,
    offset: u32,
    limit: u32,
};

pub const HistoryResult = struct {
    commits: []const CommitInfo,
    total: u32,
};

// ---- requests: what a call is to do, and what an effect is asked for ----

pub const CreateRepositoryRequest = struct {
    /// Where the repository is created: the folder of the form and the name in it.
    path: []const u8,
    description: []const u8,
    readme: bool,
    /// What `.gitignore` holds, from the template picked; null for none.
    gitIgnore: ?[]const u8 = null,
    /// What `LICENSE` holds, the license picked with its year and author; null for none.
    license: ?[]const u8 = null,
};

pub const CloneRequest = struct {
    /// The URL git clones from.
    source: []const u8,
    /// Where the clone goes: the folder of the form and the last part of the source in it.
    path: []const u8,
    /// git may ask the person (`FetchRequest.mayAsk`): set by the step that clones.
    mayAsk: bool = false,
};

/// How a command that talks to a remote ended: a clone, a fetch, a pull, a push, a deletion of a
/// branch on its remote, or the answer that let one go on. `prompt` is null where it ended; else
/// git or ssh asked it, and the command waits for the answer in the executors, kept by the id of
/// the call, until `Git.Answer` or `Git.GiveUp`
/// (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md). A failure is the effect's error, as
/// without a question.
pub const RemoteEnd = struct {
    prompt: ?GitPrompt = null,
    /// A pull that merges fetched, and merged nothing: these changes of the working tree are in the
    /// way of its merge, which git would refuse over them. Each is a changed or untracked file at a
    /// path the merge writes, or where it writes a folder, or in a folder where it writes a file;
    /// for a merge that is no fast-forward, also a change in the index. Empty for any other end.
    inTheWay: []const []const u8 = &.{},
};

/// What git or ssh asked of the person, as the executors read the question
/// (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
pub const GitPrompt = union(enum) {
    /// The username and the password of a remote over HTTPS.
    credentials: CredentialsPrompt,
    /// The passphrase of an SSH key.
    passphrase: PassphrasePrompt,
    /// An SSH host seen for the first time.
    host: HostPrompt,
    /// Any other question, as git or ssh worded it.
    other: OtherPrompt,
};

pub const CredentialsPrompt = struct {
    /// The host git names, with its port where the URL has one: `example.com`, `127.0.0.1:8080`.
    host: []const u8,
    /// The username the URL names, which git asks no more for; null where git asks for it too.
    username: ?[]const u8 = null,
};

pub const PassphrasePrompt = struct {
    /// The path of the key, as ssh names it: no more than its first 100 characters.
    key: []const u8,
};

pub const HostPrompt = struct {
    /// The host of the remote the command talks to, with its port where its URL has one.
    host: []const u8,
    /// The key's type, as ssh prints it: `ED25519`.
    keyType: []const u8,
    /// The key's fingerprint, as ssh prints it: `SHA256:…`.
    fingerprint: []const u8,
};

pub const OtherPrompt = struct {
    /// The question, its lines as git or ssh wrote them.
    text: []const u8,
};

/// What `Git.Answer` hands to the question a command waits on.
pub const Answer = union(enum) {
    /// To `credentials`: the username, where git asks for it, and the password. git asks for each
    /// apart; the executors hand it the password at its second question.
    credentials: CredentialsAnswer,
    /// To `passphrase` and `other`: what was typed.
    secret: uim.Secret,
    /// To `host`: trust it, "yes".
    trust,
};

pub const CredentialsAnswer = struct {
    username: []const u8,
    password: uim.Secret,
};

/// What `Git.SetRemote` sets.
pub const RemoteSettings = struct {
    /// The URL of origin; null leaves the remote as it is.
    remoteUrl: ?[]const u8 = null,
};

/// What the repository settings start with, as git and the working tree of the call's subject have
/// it (docs/adr/index.md#0121).
pub const RepositorySettings = struct {
    /// The URL of `origin`; null where the repository has no remote of that name.
    remoteUrl: ?[]const u8 = null,
    /// What `.gitignore` at the top of the working tree holds; empty where there is none.
    ignored: []const u8 = "",
    /// The name and email of the repository's own config; null where it sets neither, and
    /// git's global config names the author. One it doesn't set is empty.
    identity: ?Identity = null,
};

/// The name and email of a repository's own config: `Git.SetLocalConfig` sets both, or unsets
/// both for null, so that git's global config names the author.
pub const LocalConfig = struct {
    identity: ?Identity = null,
};

/// What saving the repository settings changes: only what differs from what they started with.
pub const RepositorySettingsRequest = struct {
    /// The URL origin is set to, and added with where there is none; null leaves it.
    remoteUrl: ?[]const u8 = null,
    /// origin is removed: the URL was emptied.
    removeRemote: bool = false,
    /// What `.gitignore` is written with; null leaves the file as it is.
    ignored: ?[]const u8 = null,
    /// The repository's own name and email, set or unset; null leaves them.
    localConfig: ?LocalConfig = null,
    /// The branch published to the remote once its URL is set; null publishes none.
    publish: ?[]const u8 = null,
};

pub const RemoveRepositoryRequest = struct {
    /// The path of the repository GitDesk forgets.
    repository: []const u8,
    moveToTrash: bool,
};

pub const AddWorktreeRequest = struct {
    /// Where the worktree is created: the folder of the form and the name in it.
    path: []const u8,
    /// The branch it checks out.
    branch: []const u8,
};

pub const RenameBranchRequest = struct {
    branch: []const u8,
    /// Its new name.
    name: []const u8,
};

pub const DeleteBranchRequest = struct {
    branch: []const u8,
    deleteRemote: bool,
    /// git may ask the person where it deletes the branch on its remote (`FetchRequest.mayAsk`):
    /// set by the step that deletes.
    mayAsk: bool = false,
};

pub const CherryPickRequest = struct {
    shas: []const []const u8,
    /// The branch the commits are picked onto.
    branch: []const u8,
};

pub const SquashRequest = struct {
    shas: []const []const u8,
    /// The commit they are squashed into.
    onto: []const u8,
    /// The message of the commit they make, as a commit's: the summary, then the description after
    /// a blank line where it has one.
    summary: []const u8,
    description: []const u8,
};

pub const TagRequest = struct {
    name: []const u8,
    /// The commit that is tagged.
    sha: []const u8,
};

pub const Tags = struct {
    tags: []const []const u8,
};

/// How a diff is shown.
pub const DiffSettings = struct {
    layout: Layout,
    hideWhitespace: bool,
};

pub const IgnoreRequest = struct {
    /// The line added to `.gitignore`: a path, or `*.ext`.
    pattern: []const u8,
};

/// What is opened outside GitDesk, and with what: a case per target, with the
/// value the target needs (docs/adr/index.md#0040).
pub const OpenRequest = union(enum) {
    /// The folder or file in the editor or in a terminal the settings name
    /// (docs/adr/index.md#0207).
    editor: OpenIn,
    terminal: OpenIn,
    /// The folder or file, absolute, in the file manager (a file is revealed), with the default
    /// program of its type, or with a program the user picks.
    fileManager: []const u8,
    defaultProgram: []const u8,
    chooser: []const u8,
    /// An address on the web, in the default browser: a page of the help, which the core names.
    web: []const u8,
    /// The global git config file, in the editor the settings name.
    gitConfig: GitConfigIn,
};

/// What an editor or a terminal opens, and which one: the program the settings name, by the id the
/// shell gave it, or null for the system's default.
pub const OpenIn = struct {
    /// The folder or file, absolute.
    path: []const u8,
    program: ?[]const u8 = null,
};

/// Git's global config and the editor it opens in: the program the settings name, by the id the
/// shell gave it, or null for the system's default.
pub const GitConfigIn = struct {
    /// The files git keeps its global config in, absolute, in git's order: the first that is
    /// there is the one git writes, and the one opened; where none is, the request fails with
    /// `Path.Missing`. Empty where the settings name no home for git, and the request fails.
    paths: []const []const u8 = &.{},
    program: ?[]const u8 = null,
};

/// What an open request opens something with.
pub const ExternalTarget = std.meta.Tag(OpenRequest);
