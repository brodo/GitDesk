//! What git's status says of a working tree (`Status`): its branch and remote, its changes and
//! conflicts, its commits, worktrees and the branches of its remotes, and how each local branch
//! stands to HEAD.

const std = @import("std");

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
    /// The shas of the commits it was made on, the one it continues first; none for a first
    /// commit, and for the commit where a shallow clone cuts the history.
    parents: []const []const u8 = &.{},
    /// Its row of the graph of the history beside the list: null in a result, while the graph is
    /// off, and in a list that is no whole history, a search's, a file's or a comparison's.
    graph: ?GraphRow = null,
};

/// A commit's row of the graph of the history: the lanes are columns, counted from 0 at the left,
/// and the row is cut in two at the middle, where the commit's dot is. Each line of the upper half
/// goes from a lane at the top edge to a lane at the middle, and each of the lower half from a
/// lane at the middle to a lane at the bottom edge: a line that passes by keeps its lane, a line
/// that joins the dot ends in its lane, and a line to a parent starts there. The lines of the
/// lower half of a row are those of the upper half of the next row, but those that join its dot.
pub const GraphRow = struct {
    /// The lane of the commit's dot.
    lane: u32,
    /// The colour of the dot, one of `graph_colors`.
    color: u32,
    above: []const GraphLine = &.{},
    below: []const GraphLine = &.{},
};

/// A line of half a row of the graph: from the lane `from` to the lane `to`, in a colour of its
/// branch, one of `graph_colors`.
pub const GraphLine = struct {
    from: u32,
    to: u32,
    color: u32,
};

/// How many colours the lines of the graph take, each a number from 0: a line that starts takes
/// the next, after the last the first again.
pub const graph_colors = 8;

/// The order of the commits of the history, as `git log` lists them, newest first either way
/// (docs/decisions.md, "The graph of the history").
pub const CommitOrder = enum {
    /// By the time each was committed, as `git log` lists them by default: the branches that
    /// went on side by side have their commits between each other's.
    date,
    /// Each branch's commits together, as `git log --topo-order` lists them: after a merge, the
    /// commits it brought, then those of the branch it was made on.
    topology,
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
/// (docs/adr/index.md#0186). Only a row of the changes view is conflicted or resolved, as
/// GitHub Desktop's `mapStatus` says of a file its status holds conflicted (docs/decisions.md).
pub const ChangeKind = enum {
    new,
    modified,
    deleted,
    /// A file git holds conflicted, with a conflict left to resolve.
    conflicted,
    /// A file whose conflict was resolved while an operation waits or conflicts are left: a side
    /// was taken, or its markers were all edited out.
    resolved,

    /// The words of the mark of the kind, its help and what VoiceOver says of it, in GitHub
    /// Desktop's words.
    pub fn text(kind: ChangeKind) []const u8 {
        return switch (kind) {
            .new => "New",
            .modified => "Modified",
            .deleted => "Deleted",
            .conflicted => "Conflicted",
            .resolved => "Resolved",
        };
    }
};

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

/// How many commits a page of the history holds. A status carries the first
/// page, and `Op.LoadHistory` asks for the next ones.
pub const page_size = 50;

/// What HEAD is on, the three states of the tip GitHub Desktop tells apart (`TipState`): a branch
/// with a commit, a branch without one, and no branch
/// (docs/adr/0277-the-status-says-what-head-is-on.md).
pub const Tip = enum {
    branch,
    /// A branch without a commit: a repository made and not committed to, or an orphan branch.
    unborn,
    /// No branch: a commit or a tag is checked out, or a rebase waits.
    detached,
};

pub const Status = struct {
    /// A git status snapshot is versioned: the executor of `Git.Status` numbers the snapshots it
    /// reads, and a higher version is newer.
    version: u64,
    /// The path of the repository; this identifies it.
    repository: ?[]const u8 = null,
    /// What HEAD is on, as git's status says it. A status recorded without it reads as a branch.
    tip: Tip = .branch,
    /// The branch HEAD is on, with a commit or without one; empty while the tip is detached.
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
    /// Of the branches pinned the read asked about (`StatusRead.pinned`), those the repository
    /// lacks: deleted or renamed outside GitDesk, they are pinned no more
    /// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
    gonePinned: []const []const u8 = &.{},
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
    /// The newest commits, as many as the read asked for (`StatusRead.commits`); commits[0] is
    /// HEAD. The app core holds the first page of `page_size` of them, and the commits after it
    /// where they are those it has loaded.
    commits: []const CommitInfo,
    /// The order `commits` are in, the one the read asked for (`StatusRead.order`).
    order: CommitOrder = .date,
    totalCommits: u32,
    /// The working trees of the repository, as `git worktree list` lists them: the main one first,
    /// then the linked ones. The one the status is read in has the path `repository` names.
    /// Empty where the executor read none
    /// (docs/adr/index.md#0117).
    worktrees: []const WorktreeInfo = &.{},
    /// The submodules of the working tree, as `git submodule status` lists them, by their paths:
    /// those `.gitmodules` names at the top, not those within them. Empty where the working tree
    /// has no `.gitmodules`.
    submodules: []const SubmoduleInfo = &.{},
    /// The branches of the remotes as the last fetch, push or publish of each saw them, in the
    /// order of their full refs, byte by byte, as git sorts refs: `refs/remotes/<remote>/<name>`.
    /// The ref `refs/remotes/<remote>/HEAD` is none of them; it marks the branch it names
    /// (docs/adr/index.md#0215).
    remoteBranches: []const RemoteBranchInfo = &.{},
    /// The remotes of the repository, as `git remote` lists them, by name, each with its URL and
    /// the local branches that track it: one without a branch known too.
    remotes: []const RemoteInfo = &.{},
    /// Every local branch with a commit but the current one, in git's order, with the commits it
    /// and HEAD have that the other hasn't, as GitHub Desktop's `getAheadBehind` counts them for the
    /// rows of its comparison: empty while HEAD has no commit. The read counts only the branches
    /// whose tip `StatusRead.counted` doesn't name with HEAD, and answers the counts it names of
    /// the others.
    branchCounts: []const BranchCount = &.{},
    /// Every local branch with a commit, in git's order, with when its tip was committed and
    /// whether it is fully merged into the default branch: what marks its row "Fully Merged" or
    /// "Stale" (docs/decisions.md).
    branchTips: []const BranchTip = &.{},
    /// What the file git's `commit.template` names holds, which an empty commit form starts from,
    /// as `git commit` fills its editor with it. Null where none is named, and where it can't be
    /// read.
    commitTemplate: ?[]const u8 = null,
    /// The patterns of the files the working tree stores with Git LFS, as its top `.gitattributes`
    /// writes them on the lines that set `filter=lfs`, in their order, each once: what a changed
    /// file's menu tracks or untracks.
    lfsPatterns: []const []const u8 = &.{},
    /// The repository's setup of git-flow, as git-flow's keys in git's config keep it; null where
    /// git-flow AVH would not call the repository set up
    /// (docs/adr/0300-branches-follow-a-workflow.md).
    gitFlow: ?GitFlow = null,

    /// Whether the file at `path` is conflicted.
    pub fn conflicted(s: Status, path: []const u8) bool {
        for (s.conflicts) |c| if (std.mem.eql(u8, c.path, path)) return true;
        return false;
    }

    /// How many conflicted files are not resolved by hand (`Conflict.resolvedByHand`): what is
    /// left to resolve before a continue or a commit.
    pub fn unresolved(s: Status) u32 {
        var left: u32 = 0;
        for (s.conflicts) |c| left += @intFromBool(!c.resolvedByHand());
        return left;
    }
};

/// The setup of git-flow in git's config: `gitflow.branch.master` and `gitflow.branch.develop`,
/// and the prefixes `gitflow.prefix.<kind>` (docs/adr/0300-branches-follow-a-workflow.md).
pub const GitFlow = struct {
    /// The branch of the releases, git-flow's `master`.
    production: []const u8,
    /// The branch the features are merged into, git-flow's `develop`.
    development: []const u8,
    prefixes: GitFlowPrefixes,
    /// The branch each local branch a Start made finishes into, git-flow's
    /// `gitflow.branch.<name>.base`.
    bases: []const GitFlowBase = &.{},

    /// The branch git-flow starts a branch of `kind` from: the production branch for a hotfix, the
    /// development branch for the others, as `git flow <kind> start` does.
    pub fn baseOf(flow: GitFlow, kind: GitFlowKind) []const u8 {
        return if (kind == .hotfix) flow.production else flow.development;
    }

    /// The kind of `branch`, by the longest prefix its name starts with and goes on after; null
    /// for a branch of none, and for the production and the development branch.
    pub fn kindOf(flow: GitFlow, branch: []const u8) ?GitFlowKind {
        if (std.mem.eql(u8, branch, flow.production) or std.mem.eql(u8, branch, flow.development)) return null;
        var found: ?GitFlowKind = null;
        var longest: usize = 0;
        for (std.enums.values(GitFlowKind)) |kind| {
            const prefix = flow.prefixes.of(kind);
            if (prefix.len == 0 or prefix.len <= longest or branch.len <= prefix.len) continue;
            if (!std.mem.startsWith(u8, branch, prefix)) continue;
            found = kind;
            longest = prefix.len;
        }
        return found;
    }

    /// The branch `branch` is merged into as it finishes: for a release and a hotfix the
    /// production branch, as `git flow release finish` merges it, its tag merged into the
    /// development branch after; for another the base its Start kept, else the development branch,
    /// as `git flow feature finish` takes it.
    pub fn finishesInto(flow: GitFlow, branch: []const u8) []const u8 {
        if (flow.kindOf(branch)) |kind| if (kind.released()) return flow.production;
        for (flow.bases) |b| if (std.mem.eql(u8, b.branch, branch)) return b.base;
        return flow.development;
    }
};

/// A branch a Start made, and the branch it finishes into.
pub const GitFlowBase = struct {
    branch: []const u8,
    base: []const u8,
};

/// The prefix of each kind of git-flow's branches, and of the tags of its releases. `support`
/// has no item of GitDesk's; Set Up keeps it, as `git flow init` writes it.
pub const GitFlowPrefixes = struct {
    feature: []const u8 = "feature/",
    bugfix: []const u8 = "bugfix/",
    release: []const u8 = "release/",
    hotfix: []const u8 = "hotfix/",
    support: []const u8 = "support/",
    versionTag: []const u8 = "",

    /// The prefix of the branches of `kind`.
    pub fn of(prefixes: GitFlowPrefixes, kind: GitFlowKind) []const u8 {
        return switch (kind) {
            inline else => |k| @field(prefixes, @tagName(k)),
        };
    }
};

/// The kinds of git-flow's branches GitDesk starts and finishes.
pub const GitFlowKind = enum {
    feature,
    bugfix,
    release,
    hotfix,

    /// Whether a branch of the kind is named by a version and finished into the production
    /// branch with a tag.
    pub fn released(kind: GitFlowKind) bool {
        return kind == .release or kind == .hotfix;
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
    /// How many conflicts git's markers mark in the file of the working tree: its lines that
    /// start with `<<<<<<<`, which begins each, 0 once they are all gone. Null where the file has
    /// none to count: a side deleted it, git takes it as binary, or the working tree lacks it.
    marked: ?u32 = null,

    /// Its markers were all edited out: git holds it conflicted still, and it counts as resolved,
    /// as GitHub Desktop's `hasUnresolvedConflicts` takes it. A continue or a commit adds it as it
    /// is. A file with none to count is not, and one whose markers come back is conflicted again.
    pub fn resolvedByHand(c: Conflict) bool {
        return c.marked == 0;
    }

    /// Both sides have the file, which a merge tool merges: of one a side deleted, `git mergetool`
    /// asks on a terminal whether to keep it, and starts no tool (docs/decisions.md).
    pub fn mergeable(c: Conflict) bool {
        return c.head != .deleted and c.incoming != .deleted;
    }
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

/// Where a submodule stands against the commit the repository records for it, as the first
/// character of its line of `git submodule status` says.
pub const SubmoduleState = enum {
    /// It has the commit recorded checked out: a space.
    current,
    /// It was never cloned into its folder, or was deinitialized: `-`.
    notInitialized,
    /// It has another commit checked out than the one recorded: `+`.
    newCommits,
    /// A merge left its commit conflicted: `U`.
    conflicted,
};

/// A submodule of the working tree, as `git submodule status` lists it.
pub const SubmoduleInfo = struct {
    /// Its folder, relative to the top of the working tree, with `/` between its parts.
    path: []const u8,
    /// The sha of the commit it has checked out; of one not initialized, the commit recorded.
    sha: []const u8,
    state: SubmoduleState,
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

/// A remote of a repository, as the status lists it.
pub const RemoteInfo = struct {
    name: []const u8,
    /// The URL a fetch of it uses, the first `remote.<name>.url` of git's config; null where none
    /// is set.
    url: ?[]const u8 = null,
    /// The local branches whose config names it as their remote (`branch.<name>.remote`), by name,
    /// which a removal of it leaves without an upstream.
    trackedBy: []const []const u8 = &.{},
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

/// A local branch with a commit, as the marks of its row read it.
pub const BranchTip = struct {
    branch: []const u8,
    /// When the commit it points to was committed, in seconds since 1970-01-01 00:00 UTC; 0 where
    /// git said none.
    committed: i64,
    /// The default branch, a local one, has every commit of it, and points to another commit: it
    /// is fully merged into it, as `git branch --merged` says. The default branch is not, nor is a
    /// branch at its tip, as one just made is.
    merged: bool = false,
    /// The local branch it is stacked on, as git's config names it (`branch.<name>.gitdeskParent`),
    /// where the repository has that branch; null for none
    /// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    parent: ?[]const u8 = null,
    /// The commit it was last on its parent at, as git's config names it
    /// (`branch.<name>.gitdeskBase`), which a restack leaves out with the parent's commits; null
    /// for none.
    base: ?[]const u8 = null,
    /// The commits of `parent` it lacks, which mark its row "Behind parent": counted where the
    /// parent is another branch than the default one, 0 otherwise.
    behindParent: u32 = 0,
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
