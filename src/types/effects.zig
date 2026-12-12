//! What a call is to do and what an effect is asked for, and what it answers: the subject of a
//! call, the requests, results and progress of the effects, git's questions and their answers,
//! and the app's saved state. The status a read answers is status.zig's, and a diff diff.zig's.

const std = @import("std");
const uim = @import("uim");
const status = @import("status.zig");
const params = @import("params.zig");
const settings = @import("settings.zig");
const diff = @import("diff.zig");
const CommitInfo = status.CommitInfo;
const Counted = status.Counted;
const RemoteBranch = params.RemoteBranch;
const MergeStrategy = params.MergeStrategy;
const StateSettings = settings.StateSettings;
const Signing = settings.Signing;
const DiffHunk = diff.DiffHunk;
const Layout = diff.Layout;

/// What two branches have that the other hasn't: the commits of each, newest first, as the
/// history lists them (docs/adr/index.md#0116).
pub const Compared = struct {
    /// The commits the branch has that the compared one hasn't.
    ahead: []const CommitInfo,
    /// The commits the compared branch has that the branch hasn't.
    behind: []const CommitInfo,
    /// What a merge of the compared branch into HEAD would do; `unknown` where it brings no commit.
    merge: Mergeability = .unknown,
};

/// What a merge of a branch into HEAD would do, as `git merge-tree --write-tree` works it out
/// without touching the working tree, the index or a ref, as GitHub Desktop's `MergeTreeResult`.
pub const Mergeability = union(enum) {
    /// It merges without a conflict.
    clean,
    /// It stops at conflicts in this many files.
    conflicts: u32,
    /// The two have no commit in common, and git refuses to merge them.
    unrelated,
    /// git can't say: one older than 2.38, which has no `merge-tree --write-tree`, a HEAD without
    /// a commit, or a read that failed.
    unknown,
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

pub const Progress = struct {
    phase: ?[]const u8 = null,
    percent: ?f64 = null,
};

/// The folder of a working tree: the request of a run of `Folder.Watch`, which watches it
/// (docs/adr/index.md#0157).
pub const Folder = struct {
    path: []const u8,
};

/// What `Git.StashPush` did: it made a stash, where `refs/stash` names another commit after it
/// than before (docs/adr/index.md#0218).
pub const Stashed = struct {
    stashed: bool,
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
    /// The branches of the repository pinned to the top of the sidebar, which the status says are
    /// gone where the repository lacks one (`Status.gonePinned`)
    /// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
    pinned: []const []const u8 = &.{},
    /// The counts of the branches the app core holds, which the status answers and doesn't count
    /// again (`Status.branchCounts`).
    counted: Counted = .{},
    /// How many of the newest commits of HEAD's history the status reads (`Status.commits`): the
    /// first page, or the commits the app core holds loaded of it where it holds more, so the tags
    /// and the marks of a remote of each are read again, as a refresh of GitHub Desktop reads its
    /// tags and the commits not pushed again (docs/decisions.md).
    commits: u32 = status.page_size,
    /// The order they are read in, the history's (`HistoryOptions.order`).
    order: status.CommitOrder = .date,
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
    /// How the history lists its commits.
    history: HistoryOptions = .{},
    /// The repositories that have another of their worktrees open in place of their own folder.
    worktrees: []const RepositoryWorktree = &.{},
    /// The app's settings; a file that holds none has the defaults.
    settings: StateSettings = .{},
    /// The tags made in GitDesk that no push has taken yet, of each repository that has any
    /// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    tagsToPush: []const RepositoryTags = &.{},
    /// The branches pinned to the top of the sidebar, of each repository that has any
    /// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
    pinnedBranches: []const RepositoryBranches = &.{},
    /// The groups the person made of the repositories, in the order of the settings' pane
    /// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
    repositoryGroups: []const settings.RepositoryGroup = &.{},
};

/// The local branches pinned to the top of the sidebar of the repository `repository`, the path
/// the list names it by, each by its whole name; `State.PinnedBranches` saves them, and an empty
/// list leaves none of it
/// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
pub const RepositoryBranches = struct {
    repository: []const u8,
    branches: []const []const u8 = &.{},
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

/// The name and email of git's global config, if it has either, the branch a new repository
/// starts on, `init.defaultBranch`, if it names one, and how its commits and tags are signed.
pub const MaybeIdentity = struct {
    identity: ?Identity = null,
    defaultBranch: ?[]const u8 = null,
    signing: Signing = .{},
};

/// A value of git's global config GitDesk writes: `user.name`, `user.email`,
/// `init.defaultBranch`, the branch a new repository starts on, and those of signing,
/// `commit.gpgSign` and `tag.gpgSign`, `true` or `false`, and `user.signingKey`, `gpg.format` and
/// `gpg.ssh.allowedSignersFile`, which an empty value unsets (docs/decisions.md).
pub const ConfigKey = enum {
    userName,
    userEmail,
    initDefaultBranch,
    commitGpgSign,
    tagGpgSign,
    userSigningKey,
    gpgFormat,
    gpgSshAllowedSignersFile,
};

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

pub const ClipboardText = struct {
    text: []const u8,
};

/// What a file saved or opened holds, which the platform's save panel and open panel offer its type
/// of.
pub const SavedFile = enum {
    /// The files of a commit, as `git archive --format=zip` writes them.
    zip,
    /// A patch: commits as `git format-patch` writes them, or changes as `git diff` writes them.
    patch,
};

/// The file a call writes, whose place the person picks in the platform's save panel: the name it
/// proposes, with its extension, and the panel's title and the button that saves, in the core's
/// words. The answer is the path picked, absolute; a cancel fails the effect as `Cancelled`.
pub const SaveAs = struct {
    name: []const u8,
    kind: SavedFile,
    /// "Export as ZIP", "Save as Patch".
    title: []const u8,
    /// "Export", "Save".
    prompt: []const u8,
};

/// The files of `rev`, a commit's sha or the full name of a ref, written to the file `path`,
/// absolute, as `git archive --format=zip` writes them.
pub const ArchiveRequest = struct {
    rev: []const u8,
    path: []const u8,
};

/// The commits `shas`, the oldest first, written to the file `path`, absolute, as
/// `git format-patch --stdout` writes each, one after the other.
pub const PatchRequest = struct {
    shas: []const []const u8,
    path: []const u8,
};

/// `Op.ExportArchive`: the files of `rev`, a commit's sha or the full name of a ref, to a file
/// the person picks, which `save` proposes.
pub const ArchiveExport = struct {
    rev: []const u8,
    save: SaveAs,
};

/// `Op.SavePatch`: the commits `shas`, the oldest first, to a file the person picks, which `save`
/// proposes.
pub const PatchExport = struct {
    shas: []const []const u8,
    save: SaveAs,
};

/// The file a call reads, which the person picks in the platform's open panel: the panel's title
/// and the button that opens, in the core's words, and the type of the files it offers. The answer
/// is the path picked, absolute; a cancel fails the effect as `Cancelled`.
pub const PickFile = struct {
    kind: SavedFile,
    /// "Apply Patch".
    title: []const u8,
    /// "Apply".
    prompt: []const u8,
};

/// The changes a commit would take written to the file `path`, absolute, as `git diff --binary`
/// writes them against the last commit: the files `paths` whole, the files git doesn't track too,
/// and the lines `lines` of those taken in part.
pub const ChangesPatchRequest = struct {
    paths: []const []const u8,
    lines: []const FilePatch = &.{},
    path: []const u8,
};

/// `Op.CreatePatch`: the changes included, the files `paths` whole and the lines `lines` of the
/// others, to a file the person picks, which `save` proposes.
pub const ChangesPatchExport = struct {
    paths: []const []const u8,
    lines: []const FilePatch = &.{},
    save: SaveAs,
};

pub const CreateBranchRequest = struct {
    name: []const u8,
    from: ?[]const u8 = null,
    /// The branch checked out, which a branch based on it is stacked on: kept in git's config with
    /// the commit the new branch starts at (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    parent: ?[]const u8 = null,
    /// A branch git-flow's Start makes: `from` is kept as its base in git-flow's key
    /// `gitflow.branch.<name>.base`, as `git flow feature start` keeps it
    /// (docs/adr/0300-branches-follow-a-workflow.md).
    gitFlow: bool = false,
};

/// What a Finish of git-flow does, as `git flow <kind> finish` does it: `branch` merged into
/// `base`, which is checked out; for a release and a hotfix, `base` tagged and the tag merged into
/// the development branch; then `branch` deleted where `deleteBranch` says so, with its key of
/// git-flow. Each step that is done already is skipped, so a Finish stopped by a conflict goes on
/// where it stopped once the merge is committed (docs/adr/0300-branches-follow-a-workflow.md).
pub const GitFlowFinish = struct {
    branch: []const u8,
    /// The branch it is merged into: for a feature or a bugfix the base its Start kept, else the
    /// development branch; for a release or a hotfix the production branch.
    base: []const u8,
    /// A release's and a hotfix's: merged with a merge commit always, then tagged.
    tag: ?GitFlowTag = null,
    deleteBranch: bool = true,
};

/// The annotated tag a Finish of a release or a hotfix makes on the production branch once the
/// branch is merged, and the branch the tag is merged into after it, as `git flow release finish`
/// merges it back.
pub const GitFlowTag = struct {
    name: []const u8,
    message: []const u8,
    /// The development branch.
    into: []const u8,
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

/// The side a conflicted file is resolved to, `head` (git's ours) or `incoming` (git's theirs),
/// or the undo of that
/// (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
pub const ConflictChoice = enum { head, incoming, undo };

pub const ResolveConflictRequest = struct {
    path: []const u8,
    choice: ConflictChoice,
};

/// A conflicted file merged in the merge tool the settings name, one GitDesk knows by its id or one
/// the person added by its command: git hands it the two sides and their base, and adds the file
/// where the tool saved it
/// (docs/decisions.md, docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
pub const MergeToolRequest = struct {
    tool: settings.CompareTool,
    path: []const u8,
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
    /// The commit fixes up an older one, or is squashed into it (`CommitMessage.fixup`).
    fixup: ?FixupOf = null,
    /// Op.Commit: the ids of the open issues its message closes, by a closing word before a link
    /// of each, each closed once the commit is made, with it as its `Fixed-By`.
    closes: []const []const u8 = &.{},
};

/// What `Git.Commit` commits: the index, with this message.
pub const CommitMessage = struct {
    summary: []const u8,
    description: []const u8,
    /// The last commit is replaced.
    amend: bool,
    allowEmpty: bool,
    options: []const CommitFlag,
    /// The commit is a `fixup!` or a `squash!` of an older one: its summary is git's, of that
    /// commit's. A fixup has no message of its own, and the summary and the description are empty;
    /// a squash has the message here, where its summary is not, after git's summary.
    fixup: ?FixupOf = null,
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

/// How a push goes beside pushing the branch and the tags of its commits. A branch with no
/// upstream on its remote is published, and tracks it from then on, of either kind.
pub const PushKind = enum {
    plain,
    /// Over what the remote has, if it is what was fetched last.
    force,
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

/// What `Git.Fetch` and `Git.Pull` fetch: the remote of `branch`, or where HEAD is on no branch,
/// null, the remote a repository has without one; a fetch, another remote or every one, as
/// `remotes` says.
pub const FetchRequest = struct {
    branch: ?[]const u8,
    /// The remotes `Git.Fetch` fetches; a pull fetches the remote of `branch` whatever it says.
    remotes: FetchedRemotes = .ofBranch,
    /// git may ask the person, through the askpass helper, where its call can ask: one the person
    /// made in a window that shows a view, which is no task's and doesn't stop. Without it the
    /// command gets no helper, and fails as git does where nothing answers
    /// (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    mayAsk: bool = false,
};

/// The remotes a fetch fetches: the remote of the request's branch, the remote of a remote's row of
/// the sidebar by its name, or every remote of the repository, one after the other, as Tower's
/// Fetch of a remote and its fetch of all remotes do (docs/decisions.md).
pub const FetchedRemotes = union(enum) {
    ofBranch,
    named: []const u8,
    all,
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
///
/// With `search`, the page is of the commits of that history found by it: the commit whose sha
/// starts with it, a unique prefix of four characters or more, first, then those whose message,
/// summary or description, holds it whatever the case of its letters, newest first; `total`
/// counts them. Such a page is asked for by the sha of the history's newest commit, or a branch's
/// full ref, whichever page it is.
///
/// With `file`, the page is of the commits of that history that changed the file at that path, as
/// `from` has it, its renames followed as `git log --follow` follows them; with `search` too, of
/// those of them it finds, the commit its sha names first.
///
/// With `author`, an e-mail address, the page is of the commits of that history whose author has
/// it, whatever the case of its letters, as `git log --author` matches the author alone; with
/// `search` or `file` too, of those of them each finds.
///
/// Without any, the commits are in the order `order`, the history's
/// (`HistoryOptions.order`); those of a search are in git's own, by date.
pub const HistoryPage = struct {
    from: []const u8,
    offset: u32,
    limit: u32,
    search: ?[]const u8 = null,
    file: ?[]const u8 = null,
    author: ?[]const u8 = null,
    order: status.CommitOrder = .date,

    /// The page is of the commits a search finds: by a text, of a file or by an author.
    pub fn searches(page: HistoryPage) bool {
        return page.search != null or page.file != null or page.author != null;
    }
};

/// A commit related to the issue selected, which the history shows selected
/// (docs/adr/0286-issues-are-an-area-of-the-window.md): the first page of a search of HEAD's
/// history by its sha, where the commits loaded of HEAD's history don't hold it, then its diff.
pub const IssueCommitShown = struct {
    page: ?HistoryPage = null,
    diff: diff.DiffRequest,
};

pub const HistoryResult = struct {
    commits: []const CommitInfo,
    total: u32,
    /// Of a page of a file's history, the path the file has in each commit, beside it; none
    /// otherwise.
    paths: []const []const u8 = &.{},
};

/// The newest entries of HEAD's reflog, newest first: where HEAD was, each a commit and what moved
/// HEAD to it. A repository without one, or whose HEAD has no commit, has none.
pub const Reflog = struct {
    entries: []const ReflogEntry = &.{},
};

/// How many entries of HEAD's reflog `Git.Reflog` reads, the newest: git keeps those of 90 days.
pub const reflog_limit: u32 = 500;

/// An entry of HEAD's reflog, `HEAD@{n}` where it is the nth of the newest first.
pub const ReflogEntry = struct {
    /// The commit HEAD was at, as the history reads one: `pushed` is left false.
    commit: CommitInfo,
    /// What moved HEAD there, in git's words: "checkout: moving from main to topic",
    /// "reset: moving to HEAD~1", "commit (amend): Fix it". Empty where git wrote none.
    subject: []const u8,
    /// When: seconds since 1970-01-01 00:00 UTC.
    time: i64,
    /// The time zone of whoever moved it then, in minutes east of UTC: 60 for +0100.
    offset: i16 = 0,
};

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

/// How a revert or a cherry-pick ended. A failure is the effect's error; where git refused it over
/// changes of the working tree, and nothing moved, it ends with them instead.
pub const PickEnd = struct {
    /// The changes of the working tree in the way of the revert or the picks, which git refused
    /// over: a changed or untracked file at a path a commit reverted or picked changed, or where it
    /// writes a folder, or in a folder where it writes a file; and any change in the index, as each
    /// writes a commit. Empty where it went through.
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

/// What `Git.SetRemote` sets: the URL of the remote `remote`, which is added where the repository
/// has none of that name.
pub const RemoteSettings = struct {
    remote: []const u8,
    /// Its URL; null leaves the remote as it is.
    remoteUrl: ?[]const u8 = null,
};

/// What `Git.RenameRemote` renames: the remote `remote`, to `name`, with its branches and the
/// upstreams of the local branches that track it.
pub const RenameRemoteRequest = struct {
    remote: []const u8,
    name: []const u8,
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
    /// How the repository's own config signs; null where it sets none of `commit.gpgSign`,
    /// `tag.gpgSign`, `user.signingKey`, `gpg.format` and `gpg.ssh.allowedSignersFile`, and git's
    /// global config says.
    signing: ?Signing = null,
};

/// The name and email of a repository's own config: `Git.SetLocalConfig` sets both, or unsets
/// both for null, so that git's global config names the author.
pub const LocalConfig = struct {
    identity: ?Identity = null,
};

/// How a repository's own config signs: `Git.SetLocalSigning` sets `commit.gpgSign`, `tag.gpgSign`,
/// the key, unsetting `user.signingKey` and `gpg.format` where it names none, and the file of the
/// allowed signers, unsetting `gpg.ssh.allowedSignersFile` where it names none; or unsets all five
/// for null, so that git's global config says.
pub const LocalSigning = struct {
    signing: ?Signing = null,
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
    /// The repository's own signing, set or unset; null leaves it.
    localSigning: ?LocalSigning = null,
    /// The branch published to the remote once its URL is set; null publishes none.
    publish: ?[]const u8 = null,
};

pub const RemoveRepositoryRequest = struct {
    /// The path of the repository GitDesk forgets.
    repository: []const u8,
    moveToTrash: bool,
};

/// What `Git.SubmoduleUpdate` updates: the submodule at `path`, relative to the top of the working
/// tree, cloned where it is not initialized, then at the commit recorded, and those within it.
pub const SubmoduleUpdateRequest = struct {
    path: []const u8,
    /// git may ask the person (`FetchRequest.mayAsk`).
    mayAsk: bool = false,
};

/// What `Git.SubmoduleAdd` adds: the repository at `url`, cloned to `path`, relative to the top of
/// the working tree.
pub const SubmoduleAddRequest = struct {
    url: []const u8,
    path: []const u8,
    /// git may ask the person (`FetchRequest.mayAsk`).
    mayAsk: bool = false,
};

/// What `Git.SubmoduleRemove` removes: the submodule at `path`, relative to the top of the working
/// tree, from the working tree, the index and `.gitmodules`.
pub const SubmoduleRemoveRequest = struct {
    path: []const u8,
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

/// The branches the review picked, deleted one by one by `Git.BranchDelete`, on no remote.
pub const DeleteBranchesRequest = struct {
    branches: []const []const u8,
};

pub const CherryPickRequest = struct {
    shas: []const []const u8,
    /// The branch the commits are picked onto.
    branch: []const u8,
};

/// What a branch made from the cherry-pick dialog does: `create` makes it, without checking it out,
/// and `pick` picks the commit onto it, which checks it out first, as GitHub Desktop's
/// `startCherryPickWithBranchName` does.
pub const NewBranchPick = struct {
    create: CreateBranchRequest,
    pick: CherryPickRequest,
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

/// How a commit made of the changes is folded into an older one by an autosquash: its changes
/// alone (`fixup!`, the older commit's message kept), or its changes and its message (`squash!`).
pub const FixupKind = enum { fixup, squash };

/// The older commit a commit made of the changes is folded into, and how: its summary is the older
/// commit's after `fixup! ` or `squash! `, as `git commit --fixup` and `--squash` write it.
pub const FixupOf = struct {
    how: FixupKind,
    sha: []const u8,
};

/// A restack: the branches of a line brought each onto its parent, the lowest first, in one rebase,
/// and the branch or the commit checked out again after it, null where the rebase ends on it
/// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub const RestackRequest = struct {
    steps: []const RestackStep,
    back: ?[]const u8 = null,
};

/// A branch of a restack, brought onto `parent` with its own commits alone: those neither `parent`
/// nor `base`, the commit it was last on its parent at, has; with none, those `parent` lacks.
pub const RestackStep = struct {
    branch: []const u8,
    parent: []const u8,
    base: ?[]const u8 = null,
};

/// The commits an autosquash folds into the commits they fix up, each into the one its summary
/// names: the commits named and those after them up to HEAD are written again, and every other
/// commit keeps its place.
pub const AutosquashRequest = struct {
    folds: []const Fold,
};

/// The commits folded into the commit `onto`, oldest first. A fixup takes its changes into it,
/// whose message stays; a squash its changes and its message, without the summary that names
/// `onto`, after the message, as git's squash writes it.
pub const Fold = struct {
    onto: []const u8,
    commits: []const Folded,
};

pub const Folded = struct {
    sha: []const u8,
    how: FixupKind,
};

/// The message a commit of the current branch is to have, as a commit's: the summary, then the
/// description after a blank line where it has one. The commit and those after it are written
/// again, HEAD by an amend of its message alone.
pub const MessageEdit = struct {
    sha: []const u8,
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
    /// The layout is Words, in the file the store writes alone, whose `layout` says `unified`
    /// there: a GitDesk without Words reads it so, where a value of `layout` it doesn't know would
    /// fail its start. The store reads it back as the layout `words`, and the app core's settings
    /// have it false (docs/adr/0289-the-diff-compares-by-words.md).
    words: bool = false,
    /// How the diff of an image that changed compares its two versions, in every window: a file
    /// without the field reads as side by side
    /// (docs/adr/0302-how-images-are-compared-is-kept-between-launches.md).
    imageCompare: diff.ImageCompare = .twoUp,
};

/// How the history lists its commits, in every window: with the graph of its branches and merges
/// beside them or without, and in which order (docs/decisions.md, "The graph of the history").
pub const HistoryOptions = struct {
    graph: bool = true,
    order: status.CommitOrder = .date,
};

pub const IgnoreRequest = struct {
    /// The line added to `.gitignore`: a path, or `*.ext`.
    pattern: []const u8,
};

/// A pattern of `.gitattributes` tracked or untracked with Git LFS.
pub const LfsTrackRequest = struct {
    /// The pattern as `.gitattributes` holds it: a file's path as Git LFS writes it (`pattern` of
    /// `src/app/lfs.zig`), or `*.ext`.
    pattern: []const u8,
    /// The file the pattern is of, which `git lfs track` is handed as a name; null for a pattern
    /// of an extension.
    file: ?[]const u8 = null,
    /// The pattern's lines are taken out of `.gitattributes`, as `git lfs untrack` takes them,
    /// where they are not added.
    untrack: bool = false,
};

/// What a request from outside GitDesk asks, read from the URL the command line tool sends or the
/// folder handed to the app: the request of `Op.OpenFromOutside`
/// (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
pub const Outside = struct {
    shows: Shows = .repository,
    /// The folder or the file, absolute, whose repository is shown; of a clone, the URL it clones.
    at: []const u8,
    /// The branch whose history is shown, or the revision of the commit selected in it; null for
    /// the history of the branch checked out, and for the repository alone.
    ref: ?[]const u8 = null,
};

/// What a request from outside GitDesk shows; `blame`, the file `at` names in the area Files, each
/// of its lines beside the commit that last changed it.
pub const Shows = enum { repository, history, commit, clone, blame };

/// What `Op.Arrive` shows in the window: the history of the branch `branch`, null for that of the
/// branch checked out, with the commit `sha` selected, null for none.
pub const ArriveRequest = struct {
    branch: ?[]const u8 = null,
    sha: ?[]const u8 = null,
};

/// What `Git.Locate` looks for: the working tree that holds the folder or the file at `path`,
/// absolute, and in it what `look` names, by `ref`
/// (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
pub const LocateRequest = struct {
    path: []const u8,
    look: Looked = .folder,
    /// The branch, by its name, or the revision, as the command line names it; null for the
    /// folder alone.
    ref: ?[]const u8 = null,
};

/// What `Git.Locate` looks for in the working tree it finds.
pub const Looked = enum {
    /// Nothing but the working tree.
    folder,
    /// Whether a local branch of the name `ref` is there.
    branch,
    /// The commit the revision `ref` names, and the local branches that hold it.
    commit,
    /// The path from the top of the working tree of the file at `path`.
    file,
};

/// What `Git.Locate` found. A folder in no working tree is found to be in none, and fails nothing.
pub const Located = struct {
    /// The top of the working tree that holds the folder, as git names it; null for none.
    top: ?[]const u8 = null,
    /// The folder of the main worktree, where `top` is a linked worktree of a repository; null
    /// where it is the main one.
    main: ?[]const u8 = null,
    /// A branch looked for: the repository has a local branch of that name.
    branch: bool = false,
    /// A revision looked for: the commit it names, by its full sha; null where it names none.
    sha: ?[]const u8 = null,
    /// HEAD holds `sha`: the history of what is checked out shows it.
    inHead: bool = false,
    /// The local branches that hold `sha`, by their names: those a history that doesn't hold it
    /// may show it in.
    holders: []const []const u8 = &.{},
    /// A file looked for: its path from the top of the working tree; null where `path` is a
    /// folder.
    file: ?[]const u8 = null,
};

/// What `CommandLineTool.Install`, which makes the link of a `CommandLineTool` (settings.zig),
/// did: the link is made, or a file of another's was there, which stays, and what it is. A link
/// there into a `GitDesk.app` is made again.
pub const ToolInstalled = struct {
    installed: bool,
    /// Not installed: where the link there points; null for a file that is no link.
    linksTo: ?[]const u8 = null,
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
    /// An address on the web, in the default browser: a page of the help, which the core names, or
    /// the address of a link of a commit's message.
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
