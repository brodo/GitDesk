//! The repositories of the fake git (docs/adr/index.md#0159):
//! what git keeps of one, its graph of commits, branches, tags and remotes, its working tree and
//! index, and the status a reader of it gets.

const std = @import("std");
const Allocator = std.mem.Allocator;
const gitdesk_app = @import("gitdesk_app");
const M = gitdesk_app.M;
const t = gitdesk_app.t;
const eql = gitdesk_app.eql;
const world_file = @import("world.zig");
const World = world_file.World;
const Failed = World.Failed;
const Error = World.Error;
const text_file = @import("text.zig");

/// Which content a file has, by a number: two files of one number hold the same content. The text
/// of a content someone wrote is the world's (`World.texts`); that of one the fake made up is made
/// from its number when it is read (`madeText`).
pub const Blob = u32;

/// The text of a file at `path`.
pub const Text = struct {
    path: []const u8,
    text: []const u8,
};

/// A file a commit holds.
pub const Entry = struct {
    path: []const u8,
    blob: Blob,
};

/// A file of a tree set to a content, or taken out where `blob` is null.
pub const Edit = struct {
    path: []const u8,
    blob: ?Blob,
};

/// A commit, as git keeps it: it doesn't change once it is made, and git keeps it after every
/// branch left it, so its history is read by its sha.
pub const Commit = struct {
    sha: []const u8,
    /// Its place among the commits of the world, in the order they were made.
    id: u32 = 0,
    /// The places of its parents.
    parent_ids: []const u32 = &.{},
    /// The places of the commits it descends from, its own among them, as bits: what `reach`
    /// reads. A commit never changes, so they are worked out once, as it is made.
    ancestry: std.DynamicBitSetUnmanaged = .{},
    summary: []const u8,
    /// The message after the summary.
    description: []const u8 = "",
    author: t.Author = author,
    /// When it was written, which a rewrite makes later than its author wrote it. git's log shows
    /// the newest first, and of those of one time, the one it reached first.
    time: i64 = author.time,
    /// The commits it was made on, the one it continues first; none for a first commit.
    parents: []const []const u8 = &.{},
    /// The files it holds, by path.
    tree: []const Entry = &.{},
    /// What it changed against its first parent, by path: what undoing it sets back, and what
    /// picking it brings.
    files: []const t.ChangedFile = &.{},
    /// The key it is signed with, as the config of its repository signed its commits when it was
    /// made; null for one not signed.
    signed: ?t.SigningKeyId = null,

    pub fn merge(c: *const Commit) bool {
        return c.parents.len > 1;
    }
};

/// A name of a commit: a branch, a tag, or a branch of a remote as the last fetch saw it.
pub const Ref = struct {
    name: []const u8,
    sha: []const u8,
};

/// The upstream of a branch: the branch `merge` of the remote `remote`.
pub const Upstream = struct {
    branch: []const u8,
    remote: []const u8,
    merge: []const u8,
};

/// The parent a branch is stacked on, and the commit it was last on it at.
pub const Stacked = struct {
    branch: []const u8,
    parent: []const u8,
    base: []const u8,
};

/// A branch git-flow's Start made, and the branch it finishes into.
pub const FlowBase = struct {
    branch: []const u8,
    base: []const u8,
};

/// The setup of git-flow `git` keeps, as the status reads it: null unless its two branches are
/// two branches of the repository, as git-flow AVH says a repository is set up; with the bases of
/// its local branches.
pub fn gitFlowOf(a: Allocator, git: *const GitDir) !?t.GitFlow {
    var flow = git.git_flow orelse return null;
    if (eql(flow.production, flow.development)) return null;
    if (refIn(git.branches.items, flow.production) == null) return null;
    if (refIn(git.branches.items, flow.development) == null) return null;
    var bases: std.ArrayList(t.GitFlowBase) = .empty;
    for (git.flow_bases.items) |b| if (refIn(git.branches.items, b.branch) != null) {
        try bases.append(a, .{ .branch = b.branch, .base = b.base });
    };
    flow.bases = bases.items;
    return flow;
}

/// The entry of `branch` among the parents of `git`, if it has one.
pub fn stackedOf(git: *GitDir, branch: []const u8) ?*Stacked {
    for (git.parents.items) |*s| if (eql(s.branch, branch)) return s;
    return null;
}

/// Keeps `parent` as the parent of `branch`, at `base`, or with none drops its entry, as the
/// executors write and unset the keys.
pub fn keepParent(world: *World, git: *GitDir, branch: []const u8, parent: ?[]const u8, base: []const u8) !void {
    if (parent) |name| {
        if (stackedOf(git, branch)) |s| {
            s.* = .{ .branch = s.branch, .parent = try world.keep(name), .base = try world.keep(base) };
        } else try git.parents.append(world.w(), .{
            .branch = try world.keep(branch),
            .parent = try world.keep(name),
            .base = try world.keep(base),
        });
    } else for (git.parents.items, 0..) |s, i| if (eql(s.branch, branch)) {
        _ = git.parents.orderedRemove(i);
        break;
    };
}

/// A remote as the config of a repository names it, with what the last fetch saw of its branches.
pub const Link = struct {
    name: []const u8,
    url: []const u8,
    /// Its branches as the last fetch or push saw them: `refs/remotes/<name>/*`.
    tracking: std.ArrayList(Ref) = .empty,
    /// The branch `refs/remotes/<name>/HEAD` names, which a clone and a fetch set: the default
    /// branch.
    head: ?[]const u8 = null,
};

/// A repository elsewhere, at a URL, that repositories fetch from and push to.
pub const Remote = struct {
    url: []const u8,
    branches: std.ArrayList(Ref) = .empty,
    tags: std.ArrayList(Ref) = .empty,
    /// Its HEAD: the branch a clone checks out.
    head: []const u8 = "main",
    /// A hook of it declines the deletion of a branch one time in three, by the seed.
    declines: bool = false,
    /// The issues pushed to it, where any were (`issues.zig`).
    issues: ?*@import("issuez").GitSim.World = null,
};

/// What git keeps of a repository in its folder `.git` but HEAD, the index and what waits: its
/// branches, tags, stashes and remotes.
pub const GitDir = struct {
    /// In the order they were made.
    branches: std.ArrayList(Ref) = .empty,
    tags: std.ArrayList(Ref) = .empty,
    /// The stashes, the newest last: git keeps them one above the other. GitDesk's pop and drop
    /// take the newest of the current branch (ADR 0247).
    stashes: std.ArrayList(Stash) = .empty,
    remotes: std.ArrayList(Link) = .empty,
    upstreams: std.ArrayList(Upstream) = .empty,
    /// The parent each branch is stacked on, with the commit it was last on it at, as the config
    /// keeps them in `branch.<name>.gitdeskParent` and `gitdeskBase`
    /// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    parents: std.ArrayList(Stacked) = .empty,
    /// The setup of git-flow its config keeps, as Set Up writes git-flow's keys, and the base each
    /// branch a Start made keeps in `gitflow.branch.<name>.base`
    /// (docs/adr/0300-branches-follow-a-workflow.md).
    git_flow: ?t.GitFlow = null,
    flow_bases: std.ArrayList(FlowBase) = .empty,
    /// The word for which a `prepare-commit-msg` hook refuses a message, where the repository has
    /// such a hook (`hookRefuses`): it reads the message without git's comments.
    hook_refuses: ?[]const u8 = null,
    /// The issues it keeps under `refs/issues/`, where it has any (`issues.zig`).
    issues: ?*@import("issuez").GitSim.World = null,
    /// What a read of its issues answered, each once, the newest last: a window keeps what it read
    /// last, which a write of another window, or a read after a write that failed, leaves older
    /// than what it keeps now.
    issues_answered: std.ArrayList(t.Issues) = .empty,
};

/// Whether the `prepare-commit-msg` hook of `repo` refuses a commit of `summary` and
/// `description`. git runs it for each commit it makes with a message: of `git commit`, with
/// `--no-verify` too, a merge, a pick, a revert, a rebase by the sequencer and a continue of one;
/// not of `git am` or a rebase that applies patches (`test/fake_git_test.zig`, "a commit a hook
/// refuses").
pub fn hookRefuses(repo: *const Repo, summary: []const u8, description: []const u8) bool {
    const word = repo.git.hook_refuses orelse return false;
    return std.mem.find(u8, summary, word) != null or std.mem.find(u8, description, word) != null;
}

/// What git says where the `prepare-commit-msg` hook refused a commit, the hook's own words first.
pub const hook_refused = "the hook says no";

/// The changes of the working tree put away by a stash push.
pub const Stash = struct {
    /// The branch its message names with GitHub Desktop's marker, as GitDesk and GitHub Desktop
    /// make it; null for one made in a terminal without it, which is no branch's (ADR 0247).
    branch: ?[]const u8,
    /// As git lists them: the tracked files by path, then the untracked ones by path.
    files: std.ArrayList(t.ChangedFile) = .empty,
    /// The text of each of its files that is not deleted, as the working tree had it.
    texts: std.ArrayList(Text) = .empty,
    /// The commit it was made on. A pop merges the stash's changes of the files the last commit
    /// changed since with those.
    base: []const u8,
    /// What `.gitignore` held, where the stash holds a change of it.
    ignored: []const u8 = "",
    /// The new files the index held: a pop adds them to it again.
    added: std.ArrayList([]const u8) = .empty,
};

/// Who wrote a commit of the fake, and when: 2026-11-17 14:03 +0100. Those made in the app have
/// the name and email of the identity, if there is one, and the world's time as they were made.
pub const author: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794920580, .offset = 60 };

/// Who wrote some commits of the history, and those made in a terminal: 2026-11-16 09:30 -0500.
pub const other_author: t.Author = .{
    .name = "Grace Hopper",
    .email = "grace@example.com",
    .time = 1794839400,
    .offset = -300,
};

/// What git keeps of a merge, a cherry-pick or a revert that stopped while a `git am` waited.
pub const AfterAm = struct {
    operation: t.Operation,
    /// The commit a cherry-pick or a revert stopped at.
    pick: ?Pick = null,
    /// What a merge keeps: its other commit, none for a squash, and its message.
    merge_head: ?[]const u8 = null,
    merge_msg: []const u8 = "",
    merge_log: []const u8 = "",
    squashing: bool = false,
};

pub const Repo = struct {
    /// Where it is on disk: this identifies it.
    path: []const u8,
    /// Its branches, tags, stashes and remotes, which the worktrees of a repository share
    /// (docs/adr/index.md#0118).
    git: *GitDir,
    /// The branch HEAD names, which may have no commit yet; `detached` while HEAD names a commit.
    branch: []const u8 = "main",
    /// The commit HEAD names while it names no branch.
    detached_at: []const u8 = "",
    changes: std.ArrayList(t.ChangedFile) = .empty,
    /// The changed paths the index holds as the working tree has them.
    staged: std.ArrayList([]const u8) = .empty,
    /// The files written again where the index holds their deletion, which git lists untracked.
    back: std.ArrayList([]const u8) = .empty,
    /// The text of each file of the working tree that is a change or one `.gitignore` leaves out,
    /// once something wrote it; one no one wrote yet has the text the fake makes up for it
    /// (`workingText`). `.gitignore`'s is `ignored`
    /// (docs/adr/index.md#0114,
    /// docs/adr/index.md#0159).
    worktree: std.ArrayList(Text) = .empty,
    /// The text the index holds of a file not in `staged` whose lines patches added to it.
    partly: std.ArrayList(Text) = .empty,
    /// The merge, rebase, cherry-pick or revert that waits, as git keeps it. Conflicted files
    /// without one are those a command left that is over, which the status names.
    operation: ?t.Operation = null,
    /// The conflicted files, each with what each side did to it, as git names the conflict
    /// (docs/adr/index.md#0167).
    conflicts: std.ArrayList(t.Conflict) = .empty,
    /// The conflicted files that were resolved, with what each side did, which undoing brings
    /// back: git keeps what it needs for that past a commit, until the index is set back or a
    /// command stops at a conflict again. The status names them while something waits
    /// (docs/adr/index.md#0173).
    resolved: std.ArrayList(t.Conflict) = .empty,
    /// What git keeps of each conflicted file, and of each resolved one whose conflict it holds:
    /// the texts of its stages, which taking a side and making the conflict again read.
    stages: std.ArrayList(Stages) = .empty,
    /// The files that a command which stopped at a conflict changed, and were unchanged before it:
    /// giving it up sets them back.
    applied: std.ArrayList([]const u8) = .empty,
    /// How many patches the `git am` or the rebase that applies patches in progress still has to
    /// apply: continuing it stops at each.
    pending: u32 = 0,
    /// The commits the rebase, cherry-pick or revert in progress has left to apply, oldest first,
    /// as git's sequencer keeps them (`todo`).
    todo: std.ArrayList(Pick) = .empty,
    /// The commit the rebase, cherry-pick or revert in progress stopped at, whose message a
    /// continue commits the resolution with; null once it is committed or left out.
    stopped_at: ?Pick = null,
    /// The restack the rebase in progress is, if it is one.
    restack: ?Restacking = null,
    /// The commit HEAD named as the operation in progress began: giving it up goes back there.
    orig_head: ?[]const u8 = null,
    /// The branch the rebase in progress rebases, as git keeps it in `head-name`: HEAD names no
    /// branch while it runs, and the branch names the last commit once it is done. Null for a
    /// rebase started on a detached HEAD.
    head_name: ?[]const u8 = null,
    /// The commit HEAD named as the `git am` in progress last stopped (`abort-safety`): giving it
    /// up sets the index back only while HEAD names it still.
    abort_safety: ?[]const u8 = null,
    /// The summary of the commit the merge in progress makes: git's message of it.
    merge_msg: []const u8 = "",
    /// What git's message of the squash merge in progress holds after its summary, as far as its
    /// `prepare-commit-msg` hook reads it (`squashLog`).
    merge_log: []const u8 = "",
    /// A merge, a cherry-pick or a revert that stopped at a conflict while a `git am` waited, whose
    /// `MERGE_HEAD`, `CHERRY_PICK_HEAD` or `REVERT_HEAD` git keeps: it waits once the `git am` is
    /// over.
    after_am: ?AfterAm = null,
    /// The rebase in progress stopped at an `edit` step, with no conflicted file: it waits for
    /// the commit to be changed, and refuses to go on while a change git tracks is not added.
    editing: bool = false,
    /// The rebase in progress applies patches (`rebase-apply`), as `git am` does: it stops at a
    /// patch it didn't apply, and continuing doesn't skip it
    /// (docs/adr/index.md#0181).
    applies_patches: bool = false,
    /// The subject of the patch the `git am` or the rebase that applies patches in progress stopped
    /// at, as `final-commit` holds it: for a rebase, the subject of the commit picked.
    patch: []const u8 = "",
    /// Who wrote that patch, as its mail says; null for the committer.
    patch_author: ?t.Author = null,
    /// What the patches the `git am` or the rebase that applies patches in progress has left do,
    /// the first `pending` of them in turn; one past those it names conflicts
    /// (docs/adr/index.md#0177).
    patches: std.ArrayList(Patch) = .empty,
    /// The merge in progress is a squash merge, which makes a commit of one parent.
    squashing: bool = false,
    /// The commit the merge in progress brings, which its commit has as its second parent.
    merge_head: ?[]const u8 = null,
    /// What `.gitignore` at the top of its working tree holds.
    ignored: []const u8 = "",
    /// The files git doesn't track that `.gitignore` leaves out: no changes while it does.
    hidden: std.ArrayList(t.ChangedFile) = .empty,
    /// The name and email of its own git config, which its commits have; null for git's global one.
    local_identity: ?t.Identity = null,
    /// How its own git config signs, where it says anything of it; null where the global one's
    /// signing holds.
    local_signing: ?t.Signing = null,
    /// Its own git config has a pull rebase, as `pull.rebase` set to true does, and not stash the
    /// changes: a pull rebases the current branch onto what it fetched, and git refuses it over a
    /// change of a file it tracks.
    pull_rebases: bool = false,
    /// Its own git config sets `rebase.backend = apply`: a rebase that is not interactive applies
    /// each commit as a patch, as `git am --rebasing` does (`rebaseOntoCommit`).
    rebase_applies: bool = false,
    /// The empty commit with no parent a rebase from the root detaches HEAD at, as git's
    /// `squash-onto`: the first commit picked onto it takes its place, with no parent.
    squash_onto: ?[]const u8 = null,
    /// The linked worktrees, by their paths: of a main worktree, each a repository of the world
    /// whose `main` is this one; empty for a linked one.
    worktrees: std.ArrayList([]const u8) = .empty,
    /// The submodules its working tree records, as `git submodule status` lists them: those a
    /// session added, `vendor/lib` in some worlds the simulator makes, and those a test gives it.
    submodules: std.ArrayList(t.SubmoduleInfo) = .empty,
    /// The main worktree a linked one belongs to; null for a main one. A linked worktree has a
    /// working tree, an index, a HEAD and what waits of its own.
    main: ?*Repo = null,
    /// The version of the first status read of it since an effect last changed it, null until
    /// one is read. A core whose status is older has not seen the change: the read failed, or
    /// the core dropped what it read.
    read_at: ?u64 = 0,
    /// What became of the status of it since a command of git last changed it, while none was read
    /// since (`read_at` null); `read` once one is
    /// (docs/adr/index.md#0137).
    after_command: AfterCommand = .read,
    /// `disturb` changed it since a run of `Folder.Watch` on it last started `ReadChanges`.
    changed_outside: bool = false,
    /// Another git holds its index: what writes the index fails on `index.lock`.
    locked: bool = false,
    /// Its folder is gone, or is no repository: every command in it fails.
    away: ?Away = null,
    /// When it was last fetched, as git keeps it in the time `FETCH_HEAD` was written: seconds
    /// since 1970-01-01 00:00 UTC; null for never. A fetch and a pull write it, in the app or
    /// outside it; a clone and a push don't.
    fetched: ?i64 = null,
    /// Where HEAD was, oldest first, as its reflog holds it: each command of the app that moved
    /// HEAD adds an entry (`headMoved` of commands.zig).
    reflog: std.ArrayList(Moved) = .empty,
};

/// An entry of HEAD's reflog: the commit HEAD moved to, and what moved it there.
pub const Moved = struct { sha: []const u8, subject: []const u8 };

/// Why every command in a repository's folder fails, while it does.
pub const Away = enum {
    /// The folder is gone.
    gone,
    /// The folder is there, and is no repository.
    not_repository,
};

/// Why `repo` has conflicted files, as the status executor says it: the operation git keeps,
/// else the conflicts a command left that is over.
pub fn operationOf(repo: *const Repo) ?t.Operation {
    return repo.operation orelse if (repo.conflicts.items.len != 0) .conflictsLeft else null;
}

/// What became of the status of a working tree since a command of git in it last changed it.
pub const AfterCommand = enum {
    /// A status of it was read since, or nothing changed it since one was; or what changed it was
    /// a command in another worktree, or something outside.
    read,
    /// A command in it changed it, and no status read of it ended since.
    changed,
    /// A command in it changed it, and a status read of it failed since, which ended with no
    /// status: the core says its status is unread.
    failed,
};

/// A patch of a mailbox a `git am` has left, and what it does when it comes.
pub const Patch = struct {
    subject: []const u8,
    does: enum {
        /// It applies, and adds the file `path`, which neither HEAD nor the working tree has, holding
        /// `patched`.
        adds,
        /// It doesn't apply: the `git am` stops, and changes nothing.
        notApplied,
        /// It changes the file `path` from `before` to `after` where the file holds neither, and is
        /// applied with `--3way`: a merge of the file's lines, which conflicts where they do. One
        /// without texts changes the lines of `conflicted` that HEAD has another way.
        conflicts,
    },
    path: []const u8 = "",
    before: ?[]const u8 = null,
    after: ?[]const u8 = null,
    /// Who wrote it, and when, as its mail says: its commit's author. Null for whom git knows as
    /// the committer, now.
    author: ?t.Author = null,
};

/// What git keeps of a file a merge of three trees left conflicted: the text of its base, ours
/// and theirs, each null where that side has no such file (the stages 1 to 3 of its index), and
/// what the working tree held as the merge left it.
pub const Stages = struct {
    path: []const u8,
    base: ?[]const u8,
    ours: ?[]const u8,
    theirs: ?[]const u8,
    /// The file as the merge wrote it: both sides between git's markers, or the side that has
    /// it where the other deleted it, or ours where git merges no lines of it.
    merged: []const u8,

    /// The conflict git names of it: what each side did to the file.
    pub fn conflict(s: Stages) t.Conflict {
        return .{ .path = s.path, .head = sideOf(s.base, s.ours), .incoming = sideOf(s.base, s.theirs) };
    }

    fn sideOf(base: ?[]const u8, side: ?[]const u8) t.SideChange {
        return if (side == null) .deleted else if (base == null) .added else .modified;
    }
};

/// A commit a rebase, a cherry-pick or a revert applies, as a step of git's sequencer: picked,
/// its changes taken back, or picked and squashed into the commit before it, which then has
/// `message`; a pick with `message` is a reword, which commits it with that message.
pub const Pick = struct {
    commit: *const Commit,
    how: enum { pick, revert, squash } = .pick,
    message: ?Rewrite.Message = null,
    /// The branches of a restack whose `update-ref` and `label` follow the step: HEAD is where
    /// each goes once it is done (`Restacking`).
    marks: []const []const u8 = &.{},
};

/// A restack in progress, a rebase whose steps move the branches of a line
/// (`stack.restack`): the commit the lowest goes onto, the branches the lowest first, and where
/// HEAD was as the steps of each were done. Once the rebase ends, each but the last, which the
/// rebase moves, goes there, and each keeps where the one under it went as its base.
pub const Restacking = struct {
    onto: []const u8,
    branches: []const []const u8,
    at: std.ArrayList(Ref) = .empty,
};

/// What a merge of three trees made (`mergeTrees`): the files of each path it merged, ours where
/// one is conflicted, and the conflicted ones.
pub const TreeMerge = struct {
    tree: []const Entry,
    conflicts: []const Stages,
};

/// The merge of the trees `ours` and `theirs`, made from `base`, as git's merge makes it: a file
/// one side changed is as that side has it, one both changed alike is so, and one both changed
/// otherwise is merged line by line (`text.merge`), or conflicted where its lines conflict, one
/// side deleted it, or it is no text git merges.
pub fn mergeTrees(
    world: *World,
    a: Allocator,
    base: []const Entry,
    ours: []const Entry,
    theirs: []const Entry,
    labels: text_file.Labels,
) !TreeMerge {
    var paths: std.ArrayList([]const u8) = .empty;
    for ([_][]const Entry{ base, ours, theirs }) |tree| for (tree) |entry| {
        if (!has(paths.items, entry.path)) try paths.append(a, entry.path);
    };
    std.mem.sortUnstable([]const u8, paths.items, {}, lessThan);
    var edits: std.ArrayList(Edit) = .empty;
    var conflicting: std.ArrayList(Stages) = .empty;
    for (paths.items) |path| {
        const b = blobIn(base, path);
        const o = blobIn(ours, path);
        const th = blobIn(theirs, path);
        if (o == th or b == th) continue;
        if (b == o) {
            try edits.append(a, .{ .path = path, .blob = th });
            continue;
        }
        const stages: Stages = .{
            .path = path,
            .base = if (b) |blob| try world.blobText(a, path, blob) else null,
            .ours = if (o) |blob| try world.blobText(a, path, blob) else null,
            .theirs = if (th) |blob| try world.blobText(a, path, blob) else null,
            .merged = "",
        };
        var held = stages;
        if (stages.ours == null or stages.theirs == null) {
            held.merged = (stages.ours orelse stages.theirs).?;
        } else if (mergesLines(path)) {
            const merged = try text_file.merge(a, stages.base orelse "", stages.ours.?, stages.theirs.?, labels);
            if (merged.conflicts == 0) {
                try edits.append(a, .{ .path = path, .blob = try world.text(merged.text) });
                continue;
            }
            held.merged = merged.text;
        } else held.merged = stages.ours.?;
        try conflicting.append(a, held);
    }
    return .{ .tree = try edited(a, ours, edits.items), .conflicts = conflicting.items };
}

/// Whether git merges the lines of the file at `path`: not of a binary, a link or a submodule.
fn mergesLines(path: []const u8) bool {
    const special = specialOf(path) orelse return true;
    return switch (special) {
        .binary, .link, .submodule => false,
        .empty, .mode, .tooLong, .notUtf8 => true,
    };
}

/// How many conflicts git's markers mark in the conflicted file `c` of `repo`, as the status counts
/// them (`markedIn` of src/exec/waiting.zig): its lines that begin one, where both sides have the
/// file and it is text; null where a side deleted it, git takes it as binary, or it is not there.
pub fn markedOf(world: *const World, a: Allocator, repo: *const Repo, c: t.Conflict) !?u32 {
    if (c.head == .deleted or c.incoming == .deleted) return null;
    if (specialOf(c.path) == .binary) return null;
    const now = try world.workingText(a, repo, c.path) orelse return null;
    if (std.mem.findScalar(u8, now[0..@min(now.len, 8000)], 0) != null) return null;
    return text_file.markers(now);
}

/// The conflicted files of `repo`, each with the conflicts its markers mark.
pub fn conflictsOf(world: *const World, a: Allocator, repo: *const Repo) ![]t.Conflict {
    const out = try a.dupe(t.Conflict, repo.conflicts.items);
    for (out) |*c| c.marked = try world.markedOf(a, repo, c.*);
    return out;
}

/// What git keeps of the conflict of the file at `path` of `repo`, if it keeps one.
pub fn stagesOf(repo: *const Repo, path: []const u8) ?Stages {
    for (repo.stages.items) |s| if (eql(s.path, path)) return s;
    return null;
}

/// `repo` keeps `stages` of their file, in place of what it kept of it.
pub fn keepStages(world: *World, repo: *Repo, stages: Stages) !void {
    const kept: Stages = .{
        .path = try world.keep(stages.path),
        .base = if (stages.base) |s| try world.keep(s) else null,
        .ours = if (stages.ours) |s| try world.keep(s) else null,
        .theirs = if (stages.theirs) |s| try world.keep(s) else null,
        .merged = try world.keep(stages.merged),
    };
    for (repo.stages.items) |*held| if (eql(held.path, stages.path)) {
        held.* = kept;
        return;
    };
    try repo.stages.append(world.w(), kept);
}

/// What a file a patch adds holds.
pub const patched = "patched\n";

/// The subject of a patch whose subject the fake has no other for.
pub const mailbox_patch = "Change from the mailbox";

/// The subject of a commit a rebase that applies patches picks, where the fake has no other for it.
pub const rebased_commit = "Change of the rebased branch";

pub const files = [_][]const u8{ "app.js", "notes.txt", "README.md", "src/main.zig" };

/// Files of names git and a shell must take as they are: with a space, quotes or a line end, not
/// in UTF-8, long, or differing from another by case only; and of kinds whose diff git answers
/// apart from lines of text (`Special`). A change from outside edits one now and then.
pub const odd_files = [_][]const u8{
    "docs/read me.md",
    "say \"hi\".txt",
    "line\nend.txt",
    "latin-\xe9.txt",
    "a-name-long-enough-to-wrap-in-any-list-of-changes-and-then-some-more-of-it-" ++
        "until-it-is-far-longer-than-a-row-of-the-app-could-show.txt",
    "readme.md",
    "logo.png",
    "empty.txt",
    "run.sh",
    "link",
    "vendor/lib",
    too_long_file,
    not_utf8_file,
};

/// A file each change of which rewrites it whole, as a build does, whose patch is longer than
/// the executors read.
pub const too_long_file = "dist/bundle.min.js";

/// A file of text in Latin-1, each line of which has a byte that is not UTF-8.
pub const not_utf8_file = "legacy-latin1.txt";

/// What a file of `odd_files` is beside text: a binary, whose diff says so and has no lines; an
/// empty one, and one whose mode changed, whose diff has no lines; a symbolic link, whose diff has
/// the one line of its target; a submodule, whose diff has the line of the commit it was at and
/// the one it is at; one whose diff is too long, which has no lines; and one not in UTF-8, whose
/// diff says so where it has lines.
pub const Special = enum { binary, empty, mode, link, submodule, tooLong, notUtf8 };

pub fn specialOf(path: []const u8) ?Special {
    const named = [_]struct { []const u8, Special }{
        .{ "logo.png", .binary },
        .{ "empty.txt", .empty },
        .{ "run.sh", .mode },
        .{ "link", .link },
        .{ "vendor/lib", .submodule },
        .{ too_long_file, .tooLong },
        .{ not_utf8_file, .notUtf8 },
    };
    for (named) |n| if (eql(n[0], path)) return n[1];
    return null;
}

/// The files of `odd_files` the first commit of the ordinary state's first repository holds
/// beside `committed_at_start`: a change of each is a modification.
pub const tracked_odd = [_][]const u8{ "logo.png", "run.sh", "vendor/lib" };

/// The files the first commit of the ordinary state's repositories adds: all of `files` but
/// `notes.txt`, which is new.
pub const committed_at_start = [_][]const u8{ "app.js", "README.md", "src/main.zig" };

/// Where a user could make or find a repository: one GitDesk knows, one it doesn't, a folder that
/// holds none, and none. The top of a working tree is found only in a folder that holds one.
pub const folders = [_][]const u8{ "/r/gitdesk-ux-test", unknown_folder, "/work/new", "" };

/// The folder of a repository of the ordinary state that GitDesk doesn't know, without a remote.
pub const unknown_folder = "/work/plain";

/// A branch someone makes outside the app.
pub const outside_branch = "side";

/// What `Repo.branch` holds while HEAD names no branch: a name git gives no branch. The status
/// says so by its tip, with no branch.
pub const detached = "HEAD";

/// A repository GitDesk knows whose folder is gone.
pub const gone = "/r/gone";

/// The URL of the remote of the ordinary state's first repository, which a remote set from
/// outside has too.
pub const demo_url = "https://example.com/ada/demo.git";

/// The file a command that stops at a conflict leaves conflicted, but for a stash pop, which
/// leaves those of the stash conflicted that it merges with other changes.
pub const conflicted = "app.js";

/// The place in `list` of the conflict of the file at `path`, if it has one.
pub fn conflictAt(list: []const t.Conflict, path: []const u8) ?usize {
    for (list, 0..) |c, i| if (std.mem.eql(u8, c.path, path)) return i;
    return null;
}

/// What a command that stopped halfway left in a folder that holds no repository: nothing, or some
/// files, which a clone into it refuses.
pub const Leftover = enum { empty, half };

/// A folder that holds what a command left, and no repository.
pub const LeftFolder = struct {
    path: []const u8,
    what: Leftover,
};

/// A commit about to be made: on `parents`, with `tree`.
pub const Made = struct {
    parents: []const []const u8 = &.{},
    tree: []const Entry,
    summary: []const u8,
    description: []const u8 = "",
    author: t.Author,
};

/// One commit of a history written again: `commit`, with the changes of `also`, oldest first,
/// taken into it.
pub const Rewrite = struct {
    commit: *const Commit,
    also: []const *const Commit = &.{},
    /// The message of the commit written again, where it is not `commit`'s: a squash's.
    message: ?Message = null,

    pub const Message = struct { summary: []const u8, description: []const u8 };
};

/// The remote `name` of `repo`, which it has at `url` where it had none of that name.
pub fn linkFor(world: *World, repo: *Repo, name: []const u8, url: []const u8) !*Link {
    if (linkNamed(repo.git, name)) |link| return link;
    try repo.git.remotes.append(world.w(), .{ .name = try world.keep(name), .url = try world.keep(url) });
    return &repo.git.remotes.items[repo.git.remotes.items.len - 1];
}

/// A linked worktree of `main` at `path`, with `branch` checked out, or the newest commit of
/// `main` without one for `detached`. It shares the main one's branches, tags, stashes and
/// remotes.
pub fn addWorktree(world: *World, main: *Repo, path: []const u8, branch: []const u8) !*Repo {
    const a = world.w();
    const linked = try a.create(Repo);
    linked.* = .{
        .path = try world.keep(path),
        .git = main.git,
        .branch = try world.keep(branch),
        .detached_at = if (eql(branch, detached)) tipOf(main) orelse "" else "",
        .main = main,
    };
    try main.worktrees.append(a, linked.path);
    try world.repos.append(a, linked);
    return linked;
}

/// The linked worktree at `path` of `main` is gone, with its folder.
pub fn dropWorktree(world: *World, main: *Repo, path: []const u8) void {
    remove(&main.worktrees, path);
    for (world.repos.items, 0..) |repo, i| if (eql(repo.path, path)) {
        _ = world.repos.orderedRemove(i);
        return;
    };
}

/// The main worktree of `repo`: itself, or the one a linked worktree belongs to.
pub fn mainOf(repo: *Repo) *Repo {
    return repo.main orelse repo;
}

/// The worktree of `main` that has `branch` checked out, by its path, if one has.
pub fn checkedOutAt(world: *World, main: *Repo, branch: []const u8) ?[]const u8 {
    if (eql(main.branch, branch)) return main.path;
    for (main.worktrees.items) |path| if (world.find(path)) |linked| {
        if (eql(linked.branch, branch)) return linked.path;
    };
    return world.rebasedAt(main, branch);
}

/// The worktree of `main` whose rebase that waits rebases `branch`, by its path, if one does:
/// git takes the branch as checked out there, and renames it not.
pub fn rebasedAt(world: *World, main: *Repo, branch: []const u8) ?[]const u8 {
    const rebases = struct {
        fn of(repo: *const Repo, name: []const u8) bool {
            const rebased = repo.head_name orelse return false;
            return repo.operation == .rebase and eql(rebased, name);
        }
    }.of;
    if (rebases(main, branch)) return main.path;
    for (main.worktrees.items) |path| if (world.find(path)) |linked| {
        if (rebases(linked, branch)) return linked.path;
    };
    return null;
}

/// A repository at `path` on `main`, whose first commit holds `tree`, with no remote.
pub fn add(world: *World, path: []const u8, tree: []const Entry) !*Repo {
    const repo = try world.addEmpty(path);
    const first = try world.makeCommit(.{ .tree = tree, .summary = "Initial commit", .author = world.at(author) });
    try setRef(world.w(), &repo.git.branches, "main", first.sha);
    return repo;
}

/// The repository elsewhere at `url`, with nothing on it.
pub fn makeRemote(world: *World, url: []const u8) !*Remote {
    const remote = try world.w().create(Remote);
    remote.* = .{ .url = try world.keep(url) };
    try world.remotes.append(world.w(), remote);
    return remote;
}

pub fn remoteAt(world: *const World, url: []const u8) ?*Remote {
    for (world.remotes.items) |remote| if (eql(remote.url, url)) return remote;
    return null;
}

/// The repository elsewhere at `url`, which is made, with nothing on it, where there was none.
pub fn remoteOrNew(world: *World, url: []const u8) !*Remote {
    return world.remoteAt(url) orelse world.makeRemote(url);
}

pub fn find(world: *World, path: []const u8) ?*Repo {
    for (world.repos.items) |repo| if (eql(repo.path, path)) return repo;
    return null;
}

/// The repository whose working tree holds the folder or the file `path`: the one at it, or the
/// one at the folder nearest above it.
pub fn holding(world: *World, path: []const u8) ?*Repo {
    var best: ?*Repo = null;
    for (world.repos.items) |repo| {
        const inside = eql(repo.path, path) or (std.mem.startsWith(u8, path, repo.path) and
            path.len > repo.path.len and path[repo.path.len] == '/');
        if (!inside) continue;
        if (best == null or repo.path.len > best.?.path.len) best = repo;
    }
    return best;
}

/// The commit the revision `name` names in `repo`: `HEAD`, a local branch, a tag, or a commit by
/// its sha or by the first seven or more characters of it; null for none.
pub fn revisionIn(world: *const World, repo: *const Repo, name: []const u8) ?[]const u8 {
    if (eql(name, "HEAD")) return tipOf(repo);
    if (refIn(repo.git.branches.items, name)) |sha| return sha;
    if (refIn(repo.git.tags.items, name)) |sha| return sha;
    if (world.commitOf(name)) |c| return c.sha;
    if (name.len < 7) return null;
    var found: ?[]const u8 = null;
    for (world.made.items) |c| if (std.mem.startsWith(u8, c.sha, name)) {
        if (found != null) return null;
        found = c.sha;
    };
    return found;
}

/// A new repository at `path`, where there must be none yet: a clone of `source`, or one with
/// a first commit.
pub fn addNew(world: *World, path: []const u8, source: ?[]const u8) !*Repo {
    // The executors refuse a folder that holds files before git is asked.
    if (path.len == 0) return world.refuse("no folder is named", .{});
    const full = "{s} already exists, and is no empty folder";
    if (world.find(path)) |found| {
        // A folder that is gone, with its repository, is made again.
        if (found.away != .gone) return world.refuse("{s} already holds a repository", .{path});
        for (world.repos.items, 0..) |repo, i| if (repo == found) {
            _ = world.repos.orderedRemove(i);
            break;
        };
    }
    // A linked worktree's folder holds its files, and a `.git` file that names the repository.
    for (world.repos.items) |repo| if (has(repo.worktrees.items, path)) return world.refuse(full, .{path});
    // A clone refuses a folder a command left files in; `git init` makes a repository of any.
    if (source != null and world.leftAt(path) == .half) return world.refuse(full, .{path});
    world.forgetLeftover(path);
    const url = source orelse {
        // `git init` starts on the branch git's global config names, else on `main`.
        const repo = try world.addEmpty(path);
        if (world.default_branch) |branch| repo.branch = try world.keep(branch);
        return repo;
    };
    try world.reachRemote(url);
    return world.cloneOf(path, url);
}

/// A repository at `path` as `git init` makes it: on `main`, which has no commit yet.
pub fn addEmpty(world: *World, path: []const u8) !*Repo {
    const a = world.w();
    const git = try a.create(GitDir);
    git.* = .{};
    const repo = try a.create(Repo);
    repo.* = .{ .path = try world.keep(path), .git = git };
    try world.repos.append(a, repo);
    return repo;
}

/// A clone of the remote at `url` in `path`: it has the remote's branches as `origin`'s and
/// its tags, and the branch of the remote's HEAD checked out, with its upstream there. A URL
/// the world holds no remote at is one with a first commit.
pub fn cloneOf(world: *World, path: []const u8, url: []const u8) !*Repo {
    const a = world.w();
    const remote = world.remoteAt(url) orelse made: {
        const remote = try world.makeRemote(url);
        const first = try world.makeCommit(.{
            .tree = &.{},
            .summary = "Initial commit",
            .author = world.at(author),
        });
        try setRef(a, &remote.branches, "main", first.sha);
        break :made remote;
    };
    const git = try a.create(GitDir);
    git.* = .{};
    const repo = try a.create(Repo);
    repo.* = .{ .path = try world.keep(path), .git = git, .branch = remote.head };
    try git.tags.appendSlice(a, remote.tags.items);
    const link = try world.linkFor(repo, "origin", url);
    try link.tracking.appendSlice(a, remote.branches.items);
    if (refIn(remote.branches.items, remote.head)) |tip| {
        link.head = remote.head;
        try setRef(a, &git.branches, remote.head, tip);
        try world.setUpstream(repo, remote.head, "origin", remote.head);
    } else if (remote.branches.items.len == 0) {
        // Of a remote with no branch, the branch of its HEAD, which has no commit, tracks the
        // branch of that name, which git's config names as for any clone.
        try world.setUpstream(repo, remote.head, "origin", remote.head);
    }
    try world.repos.append(a, repo);
    return repo;
}

/// A status read of `repo`, in `a`: a fresh snapshot, numbered after every one read before, after
/// which the reader has seen what changed it.
pub fn status(world: *World, a: Allocator, repo: *Repo) !t.Status {
    world.version += 1;
    if (repo.read_at == null) repo.read_at = world.version;
    repo.after_command = .read;
    forgetStale(repo);
    return world.snapshot(a, repo, world.version);
}

/// The status of `repo` as git reads it now, numbered `version`, in `a`, with nothing read: the
/// world stays as it is, as a check of it needs.
pub fn snapshot(world: *World, a: Allocator, repo: *Repo, version: u64) !t.Status {
    const tip = tipOf(repo);
    const tips: []const []const u8 = if (tip) |s| try a.dupe([]const u8, &.{s}) else &.{};
    const page = try world.walk(a, tips, 0, t.page_size);
    const pushed = try world.reach(a, try world.trackingTips(a, repo.git));
    const commits = try a.alloc(t.CommitInfo, page.len);
    for (commits, page) |*info, commit| info.* = try infoOf(a, repo.git, commit, pushed.has(commit));
    const on_branch = !eql(repo.branch, detached);
    const link = world.remoteOf(repo.git, if (on_branch) repo.branch else null);
    const mine = try world.reach(a, tips);
    // Counted against the upstream of the branch: without one, there is none to count.
    var ahead: u32 = 0;
    var behind: u32 = 0;
    if (tip != null and on_branch) if (trackingOf(repo.git, repo.branch)) |upstream| {
        const theirs = try world.reach(a, &.{upstream});
        ahead = countNotIn(mine, theirs);
        behind = countNotIn(theirs, mine);
    };
    return .{
        .version = version,
        .repository = repo.path,
        .tip = tipStateOf(repo),
        .branch = if (on_branch) repo.branch else "",
        .defaultBranch = try world.defaultOf(a, repo),
        .branches = try branchNames(a, repo),
        .published = try publishedOf(a, repo.git),
        .remote = link != null,
        .remoteName = if (link) |l| l.name else null,
        .ahead = ahead,
        .behind = behind,
        // The app core counts the tags that wait for a push, as the executor leaves it (ADR 0253).
        .unpushedTags = 0,
        .lastFetched = repo.fetched,
        .pullRebases = on_branch and mainOf(repo).pull_rebases,
        .changes = try statusChanges(world, a, repo),
        .stash = branchStash(repo) != null,
        .stashFiles = if (branchStash(repo)) |s| try a.dupe(t.ChangedFile, s.files.items) else &.{},
        .operation = operationOf(repo),
        .editing = repo.editing and repo.operation == .rebase,
        .patchNotApplied = patchNotApplied(repo),
        .patch = if (patchesWait(repo)) repo.patch else null,
        .rebasedBranch = rebasedBranchOf(repo),
        .mergedBranch = mergedBranchOf(repo),
        .conflicts = try world.conflictsOf(a, repo),
        .resolved = try resolvedOf(a, repo),
        .commits = commits,
        .totalCommits = mine.count(),
        .worktrees = try world.worktreesOf(a, repo),
        .submodules = try a.dupe(t.SubmoduleInfo, repo.submodules.items),
        .remoteBranches = try remoteBranchesOf(a, repo),
        .remotes = try remotesOf(a, repo.git),
        .branchCounts = if (tip) |head| try branchCountsOf(world, a, repo, head, mine) else &.{},
        .branchTips = try branchTipsOf(world, a, repo),
        .lfsPatterns = try lfsPatternsOf(a, try world.workingText(a, repo, ".gitattributes") orelse ""),
        .gitFlow = try gitFlowOf(a, repo.git),
    };
}

/// The patterns of the lines of `text`, a `.gitattributes`, that set `filter=lfs`, each once, as the
/// executor reads them.
pub fn lfsPatternsOf(a: Allocator, text: []const u8) ![]const []const u8 {
    var patterns: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const pattern = lfsPatternOf(line) orelse continue;
        for (patterns.items) |seen| {
            if (eql(seen, pattern)) break;
        } else try patterns.append(a, pattern);
    }
    return patterns.items;
}

/// The pattern of `line` of `.gitattributes` where it sets `filter=lfs`; null otherwise.
pub fn lfsPatternOf(line: []const u8) ?[]const u8 {
    var words = std.mem.tokenizeAny(u8, line, " \t\r");
    const pattern = words.next() orelse return null;
    if (pattern[0] == '#') return null;
    while (words.next()) |word| if (eql(word, "filter=lfs")) return pattern;
    return null;
}

/// Every branch of `repo` with a commit, in the order the status names them, with when its tip was
/// committed and whether the local default branch has every commit of it at another tip.
fn branchTipsOf(world: *World, a: Allocator, repo: *const Repo) ![]const t.BranchTip {
    const default = try world.defaultOf(a, repo);
    const target = refIn(repo.git.branches.items, default);
    const theirs = if (target) |sha| try world.reach(a, &.{sha}) else null;
    var out: std.ArrayList(t.BranchTip) = .empty;
    for (repo.git.branches.items) |ref| {
        const commit = world.commitOf(ref.sha) orelse continue;
        const merged = if (theirs) |reached|
            !eql(ref.name, default) and !eql(ref.sha, target.?) and reached.has(commit)
        else
            false;
        // Its parent, where the repository has that branch, and the commits of it the branch
        // lacks, counted where it is not the default branch (ADR 0299).
        var parent: ?[]const u8 = null;
        var base: ?[]const u8 = null;
        var behind: u32 = 0;
        // A parent the same as its branch is none, as the executor reads git's config.
        for (repo.git.parents.items) |s| if (eql(s.branch, ref.name) and !eql(s.parent, ref.name)) {
            const parent_tip = refIn(repo.git.branches.items, s.parent) orelse break;
            parent = s.parent;
            if (s.base.len != 0) base = s.base;
            if (!eql(s.parent, default))
                behind = countNotIn(try world.reach(a, &.{parent_tip}), try world.reach(a, &.{ref.sha}));
            break;
        };
        try out.append(a, .{
            .branch = ref.name,
            .committed = commit.time,
            .merged = merged,
            .parent = parent,
            .base = base,
            .behindParent = behind,
        });
    }
    return out.items;
}

/// Every branch of `repo` but the current one, with the commits it and HEAD, at `head`, which
/// reaches `mine`, each have that the other hasn't, in the order the status names them.
fn branchCountsOf(
    world: *World,
    a: Allocator,
    repo: *const Repo,
    head: []const u8,
    mine: Reached,
) ![]const t.BranchCount {
    var out: std.ArrayList(t.BranchCount) = .empty;
    for (repo.git.branches.items) |ref| {
        if (eql(ref.name, repo.branch)) continue;
        const theirs = try world.reach(a, &.{ref.sha});
        try out.append(a, .{ .branch = ref.name, .tip = ref.sha, .counts = if (eql(ref.sha, head))
            .{ .ahead = 0, .behind = 0 }
        else
            .{ .ahead = countNotIn(mine, theirs), .behind = countNotIn(theirs, mine) } });
    }
    return out.items;
}

/// The branches of the remotes of `repo` as the last fetch saw them, as the status lists them: in
/// the order of their full refs, byte by byte, each marked where the remote's HEAD names it, with
/// the local branch whose upstream it is, the current one if it is, else the first by name
/// (docs/adr/index.md#0215).
pub fn remoteBranchesOf(a: Allocator, repo: *const Repo) ![]const t.RemoteBranchInfo {
    const Keyed = struct { key: []const u8, info: t.RemoteBranchInfo };
    var keyed: std.ArrayList(Keyed) = .empty;
    for (repo.git.remotes.items) |link| for (link.tracking.items) |ref| {
        try keyed.append(a, .{ .key = try a.print("{s}/{s}", .{ link.name, ref.name }), .info = .{
            .remote = link.name,
            .branch = ref.name,
            .head = if (link.head) |head| eql(head, ref.name) else false,
            .trackedBy = trackerOf(repo, link.name, ref.name),
        } });
    };
    std.mem.sort(Keyed, keyed.items, {}, struct {
        fn lessThan(_: void, x: Keyed, y: Keyed) bool {
            return std.mem.lessThan(u8, x.key, y.key);
        }
    }.lessThan);
    const out = try a.alloc(t.RemoteBranchInfo, keyed.items.len);
    for (out, keyed.items) |*info, k| info.* = k.info;
    return out;
}

/// The local branch of `repo` whose upstream is the branch `merge` of the remote `remote`: the
/// current one if it is, else the first by name; null where none is. A branch without a commit is
/// no ref, and tracks nothing yet.
fn trackerOf(repo: *const Repo, remote: []const u8, merge: []const u8) ?[]const u8 {
    var first: ?[]const u8 = null;
    for (repo.git.upstreams.items) |up| {
        if (!eql(up.remote, remote) or !eql(up.merge, merge)) continue;
        if (refIn(repo.git.branches.items, up.branch) == null) continue;
        if (eql(up.branch, repo.branch)) return up.branch;
        if (first == null or std.mem.lessThan(u8, up.branch, first.?)) first = up.branch;
    }
    return first;
}

/// Whether the index of `repo` holds the deletion of the file at `path` and the working tree holds
/// the file.
pub fn deletedAndBack(repo: *const Repo, path: []const u8) bool {
    return has(repo.staged.items, path) and has(repo.back.items, path);
}

/// The changes of `repo` as its status lists them: a new file is added where its index holds it,
/// whole or some of its lines, and untracked where not
/// (docs/adr/index.md#0186).
fn statusChanges(world: *const World, a: Allocator, repo: *const Repo) ![]const t.Change {
    const changes = try a.alloc(t.Change, repo.changes.items.len);
    for (changes, repo.changes.items) |*change, file| change.* = .{
        .path = file.path,
        .kind = switch (file.kind) {
            .new => if (world.inIndex(repo, file.path)) .added else .untracked,
            .modified => .modified,
            // A file back beside the deletion the index holds is one git doesn't track, as the
            // executor lists it.
            .deleted => if (deletedAndBack(repo, file.path)) .untracked else .deleted,
            // Only a row of the changes view is conflicted or resolved.
            .conflicted, .resolved => unreachable,
        },
    };
    return changes;
}

/// The branch the rebase of `repo` that waits rebases, as git keeps it in `head-name`, while HEAD
/// names no branch. Null while none waits, and for one started on a detached HEAD
/// (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
fn rebasedBranchOf(repo: *const Repo) ?[]const u8 {
    if (repo.operation != .rebase) return null;
    return repo.head_name;
}

/// The one local branch of `repo` whose tip is the commit the merge that waits brings, as
/// `git for-each-ref --points-at MERGE_HEAD refs/heads/` lists it; null while no merge waits, for
/// a squash merge, which keeps no `MERGE_HEAD`, and where none or several are at that commit.
fn mergedBranchOf(repo: *const Repo) ?[]const u8 {
    if (repo.operation != .merge) return null;
    const brought = repo.merge_head orelse return null;
    var one: ?[]const u8 = null;
    for (repo.git.branches.items) |ref| if (eql(ref.sha, brought)) {
        if (one != null) return null;
        one = ref.name;
    };
    return one;
}

/// A `git am` of `repo` waits, or a rebase that applies patches: each stops at a patch, and goes on
/// with the patches it has left.
pub fn patchesWait(repo: *const Repo) bool {
    return repo.operation == .am or (repo.operation == .rebase and repo.applies_patches);
}

/// A `git am` or a rebase that applies patches of `repo` waits, no file is conflicted, and the
/// index holds what HEAD has: none of the patch it stopped at is applied.
pub fn patchNotApplied(repo: *const Repo) bool {
    return patchesWait(repo) and repo.conflicts.items.len == 0 and indexIsHead(repo);
}

/// The index of `repo` holds what HEAD has: nothing is added to it.
pub fn indexIsHead(repo: *const Repo) bool {
    return repo.staged.items.len == 0 and repo.partly.items.len == 0;
}

/// The files resolved of `repo` as the status names them, sorted by path as git lists them: none
/// while nothing waits, and none conflicted again.
pub fn resolvedOf(a: Allocator, repo: *const Repo) ![]const []const u8 {
    if (operationOf(repo) == null) return &.{};
    var paths: std.ArrayList([]const u8) = .empty;
    for (repo.resolved.items) |c| if (conflictAt(repo.conflicts.items, c.path) == null) {
        if (!has(paths.items, c.path)) try paths.append(a, c.path);
    };
    std.mem.sort([]const u8, paths.items, {}, struct {
        fn lessThan(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.lessThan(u8, x, y);
        }
    }.lessThan);
    return paths.items;
}

/// The branches of `repo`, as the status names them: a branch HEAD names without a commit
/// first, then those git keeps.
pub fn branchNames(a: Allocator, repo: *const Repo) ![]const []const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    if (!eql(repo.branch, detached) and refIn(repo.git.branches.items, repo.branch) == null)
        try names.append(a, repo.branch);
    for (repo.git.branches.items) |ref| try names.append(a, ref.name);
    return names.items;
}

/// The branches whose upstream the last fetch saw on its remote.
pub fn publishedOf(a: Allocator, git: *const GitDir) ![]const []const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    for (git.branches.items) |ref| if (trackingOf(git, ref.name) != null) try names.append(a, ref.name);
    return names.items;
}

/// The default branch of `repo`: the one the HEAD of a remote names, `origin`'s first, which
/// a clone and a fetch keep; else `main` or `master` if there is one, else the current branch,
/// else the first there is.
pub fn defaultOf(world: *const World, a: Allocator, repo: *const Repo) ![]const u8 {
    _ = world;
    var found: ?[]const u8 = null;
    for (repo.git.remotes.items) |link| if (link.head) |head| if (refIn(link.tracking.items, head) != null) {
        if (found == null or eql(link.name, "origin")) found = head;
    };
    if (found) |head| return head;
    const names = try branchNames(a, repo);
    for ([_][]const u8{ "main", "master" }) |usual| if (has(names, usual)) return usual;
    if (!eql(repo.branch, detached)) return repo.branch;
    // The first branch in git's order of refs, by byte, as the executor reads them.
    var first: ?[]const u8 = null;
    for (names) |name| if (first == null or std.mem.lessThan(u8, name, first.?)) {
        first = name;
    };
    return first orelse "main";
}

/// The worktrees of the repository of `repo`, as `git worktree list` lists them: the main one,
/// then the linked ones.
pub fn worktreesOf(world: *World, a: Allocator, repo: *Repo) ![]const t.WorktreeInfo {
    const main = mainOf(repo);
    var out: std.ArrayList(t.WorktreeInfo) = .empty;
    try out.append(a, infoOfWorktree(main));
    for (main.worktrees.items) |path| if (world.find(path)) |linked| try out.append(a, infoOfWorktree(linked));
    return out.items;
}

pub fn infoOfWorktree(repo: *const Repo) t.WorktreeInfo {
    return .{
        .path = repo.path,
        .branch = if (eql(repo.branch, detached)) null else repo.branch,
        .head = tipOf(repo),
        .main = repo.main == null,
    };
}

pub fn infoOf(a: Allocator, git: *const GitDir, commit: *const Commit, pushed: bool) !t.CommitInfo {
    var tags: std.ArrayList([]const u8) = .empty;
    for (git.tags.items) |tag| if (eql(tag.sha, commit.sha)) try tags.append(a, tag.name);
    // Names, paths and ids are unique where an unstable sort is used here: it orders them as a
    // stable one does, without the buffer of 512 items a stable sort fills in a safe build.
    std.mem.sortUnstable([]const u8, tags.items, {}, lessThan);
    return .{
        .sha = commit.sha,
        .summary = commit.summary,
        .pushed = pushed,
        .tags = tags.items,
        .author = commit.author,
        .description = if (commit.description.len != 0) commit.description else null,
        .merge = commit.merge(),
        .parents = commit.parents,
    };
}

// ---- the graph ----

pub fn commitOf(world: *const World, wanted: []const u8) ?*Commit {
    return world.commits.get(wanted);
}

/// The commit HEAD of `repo` names, if it names one.
pub fn headCommit(world: *const World, repo: *const Repo) ?*Commit {
    return world.commitOf(tipOf(repo) orelse return null);
}

/// The files the commit HEAD of `repo` names holds: none on a branch without a commit.
pub fn headTree(world: *const World, repo: *const Repo) []const Entry {
    return (world.headCommit(repo) orelse return &.{}).tree;
}

/// HEAD of `repo` names `tip`: its branch is set to it, or, without one, HEAD itself. The working
/// tree keeps what it holds.
pub fn setTip(world: *World, repo: *Repo, tip: []const u8) !void {
    try world.materialize(repo);
    if (eql(repo.branch, detached)) {
        repo.detached_at = tip;
    } else try setRef(world.w(), &repo.git.branches, repo.branch, tip);
}

/// The commit made of `made`, now, which the world keeps.
pub fn makeCommit(world: *World, made: Made) !*Commit {
    const a = world.w();
    const parent_tree: []const Entry = if (made.parents.len != 0) world.commitOf(made.parents[0]).?.tree else &.{};
    const commit = try a.create(Commit);
    const parent_ids = try a.alloc(u32, made.parents.len);
    for (parent_ids, made.parents) |*id, p| id.* = world.commitOf(p).?.id;
    const id: u32 = @intCast(world.made.items.len);
    var ancestry: std.DynamicBitSetUnmanaged = try .initEmpty(a, id + 1);
    ancestry.set(id);
    for (parent_ids) |p| addBits(&ancestry, world.made.items[p].ancestry);
    commit.* = .{
        .sha = try world.newSha(),
        .id = id,
        .parent_ids = parent_ids,
        .ancestry = ancestry,
        .summary = try world.keep(made.summary),
        .description = try world.keep(made.description),
        .author = made.author,
        .time = world.seconds(),
        .parents = try a.dupe([]const u8, made.parents),
        .tree = try a.dupe(Entry, made.tree),
        .files = try diffTrees(a, parent_tree, made.tree),
    };
    try world.commits.put(a, commit.sha, commit);
    try world.made.append(a, commit);
    return commit;
}

/// Who writes a commit of `repo` now: the identity of its config or git's, if there is one.
pub fn madeBy(world: *const World, repo: *Repo) t.Author {
    const who = mainOf(repo).local_identity orelse world.identity;
    return .{
        .name = if (who) |identity| identity.name else author.name,
        .email = if (who) |identity| identity.email else author.email,
        .time = world.seconds(),
        .offset = author.offset,
    };
}

/// The key a commit of `repo` is signed with now: that of its config or git's, where it signs
/// commits; null where it doesn't, or names no key, which git's fake signs nothing with.
pub fn signsCommits(world: *const World, repo: *Repo) ?t.SigningKeyId {
    const signing = mainOf(repo).local_signing orelse world.signing;
    return if (signing.commits) signing.key else null;
}

/// The key a tag of `repo` is signed with now, as `signsCommits` says of a commit.
pub fn signsTags(world: *const World, repo: *Repo) ?t.SigningKeyId {
    const signing = mainOf(repo).local_signing orelse world.signing;
    return if (signing.tags) signing.key else null;
}

/// `who`, writing now.
pub fn at(world: *const World, who: t.Author) t.Author {
    var now = who;
    now.time = world.seconds();
    return now;
}

/// A commit of `repo` on HEAD, by `who`, that changes the files `paths`: each gets a new
/// content, and one HEAD lacks is new. HEAD names it.
pub fn commitOn(world: *World, repo: *Repo, summary: []const u8, paths: []const []const u8, who: t.Author) !*Commit {
    const a = world.w();
    const edits = try a.alloc(Edit, paths.len);
    for (edits, paths) |*e, path| e.* = .{ .path = path, .blob = world.blob() };
    return world.commitEdits(repo, summary, edits, who);
}

/// A commit of `repo` on HEAD, by `who`, that makes `edits`. HEAD names it.
pub fn commitEdits(world: *World, repo: *Repo, summary: []const u8, edits: []const Edit, who: t.Author) !*Commit {
    const a = world.w();
    const parents: []const []const u8 = if (tipOf(repo)) |tip| try a.dupe([]const u8, &.{tip}) else &.{};
    const made = try world.makeCommit(.{
        .parents = parents,
        .tree = try edited(a, world.headTree(repo), edits),
        .summary = summary,
        .author = who,
    });
    try world.setTip(repo, made.sha);
    return made;
}

/// A file a commit about to be made changes: the text it holds, or none where the commit deletes
/// it.
pub const Committed = struct {
    path: []const u8,
    text: ?[]const u8,
};

/// What the index of `repo` holds of the file at `path`, which a commit takes: the working tree's
/// text where it was added whole, else the text patches added.
pub fn committedOf(world: *World, a: Allocator, repo: *const Repo, path: []const u8) !Committed {
    return .{ .path = path, .text = try world.indexText(a, repo, path) };
}

/// What a commit of `repo` holds whose changes are `committed`: the last commit's files, with
/// each changed one taken out or given what it holds.
pub fn committedTree(world: *World, a: Allocator, repo: *Repo, committed: []const Committed) ![]const Entry {
    const edits = try a.alloc(Edit, committed.len);
    for (edits, committed) |*e, file| e.* = .{
        .path = file.path,
        .blob = if (file.text) |text| try world.text(text) else null,
    };
    return edited(a, world.headTree(repo), edits);
}

/// A commit of `repo` of `committed`, on HEAD and on `merged` where it ends a merge, which HEAD
/// names.
pub fn record(
    world: *World,
    a: Allocator,
    repo: *Repo,
    summary: []const u8,
    description: []const u8,
    committed: []const Committed,
    merged_from: ?[]const u8,
) !*Commit {
    var parents: std.ArrayList([]const u8) = .empty;
    if (tipOf(repo)) |tip| try parents.append(a, tip);
    if (merged_from) |other| try parents.append(a, other);
    const made = try world.makeCommit(.{
        .parents = parents.items,
        .tree = try world.committedTree(a, repo, committed),
        .summary = summary,
        .description = description,
        .author = world.madeBy(repo),
    });
    try world.setTip(repo, made.sha);
    return made;
}

/// The commits reachable from `tips`.
pub fn reach(world: *const World, a: Allocator, tips: []const []const u8) !Reached {
    var seen: std.DynamicBitSetUnmanaged = try .initEmpty(a, world.made.items.len);
    for (tips) |tip| if (world.commitOf(tip)) |c| addBits(&seen, c.ancestry);
    return .{ .bits = seen };
}

/// Sets in `set` the bits set in `bits`, which holds no more of them.
fn addBits(set: *std.DynamicBitSetUnmanaged, bits: std.DynamicBitSetUnmanaged) void {
    std.debug.assert(bits.bit_length <= set.bit_length);
    const Mask = std.DynamicBitSetUnmanaged.MaskInt;
    const masks = (bits.bit_length + @bitSizeOf(Mask) - 1) / @bitSizeOf(Mask);
    for (set.masks[0..masks], bits.masks[0..masks]) |*m, b| m.* |= b;
}

/// The commits reachable from some tips.
pub const Reached = struct {
    bits: std.DynamicBitSetUnmanaged,

    pub fn has(r: Reached, c: *const Commit) bool {
        return c.id < r.bits.bit_length and r.bits.isSet(c.id);
    }

    pub fn count(r: Reached) u32 {
        return @intCast(r.bits.count());
    }
};

/// Whether `reached` holds the commit `wanted`.
pub fn holds(world: *const World, reached: Reached, wanted: []const u8) bool {
    return reached.has(world.commitOf(wanted) orelse return false);
}

/// The commits reachable from `tips` in the order git's log shows them, after the first `skip`
/// and at most `limit` of them: the newest first, and of those of one time, the one the walk
/// reached first, a commit's first parent before its others.
pub fn walk(world: *const World, a: Allocator, tips: []const []const u8, skip: usize, limit: usize) ![]const *Commit {
    var seen: std.DynamicBitSetUnmanaged = try .initEmpty(a, world.made.items.len);
    var queue: std.ArrayList(*Commit) = .empty;
    var out: std.ArrayList(*Commit) = .empty;
    for (tips) |tip| if (world.commitOf(tip)) |c| if (!seen.isSet(c.id)) {
        seen.set(c.id);
        try byTime(a, &queue, c);
    };
    const wanted = skip +| limit;
    while (queue.items.len != 0 and out.items.len < wanted) {
        const c = queue.orderedRemove(0);
        try out.append(a, c);
        for (c.parent_ids) |p| if (!seen.isSet(p)) {
            seen.set(p);
            try byTime(a, &queue, world.made.items[p]);
        };
    }
    return out.items[@min(skip, out.items.len)..];
}

/// The commits reachable from `tips` in the order `order`, after the first `skip` and at most
/// `limit` of them: by date as `walk` lists them, or as `git log --topo-order` does. git sorts the
/// commits `walk` lists all of: those no other of them has as a parent wait on a stack, the first
/// of them on top, and each taken from the top is listed, and its parents, the first first, put
/// on the stack once every commit listed that has them as a parent is: a merge's last parent is
/// listed right after it.
pub fn walkIn(
    world: *const World,
    a: Allocator,
    tips: []const []const u8,
    skip: usize,
    limit: usize,
    order: t.CommitOrder,
) ![]const *Commit {
    if (order == .date) return world.walk(a, tips, skip, limit);
    const all = try world.walk(a, tips, 0, std.math.maxInt(usize));
    // 1 for each commit listed, and one more for each commit listed it is a parent of; 0 for
    // the others.
    const indegree = try a.alloc(u32, world.made.items.len);
    @memset(indegree, 0);
    for (all) |c| indegree[c.id] = 1;
    for (all) |c| for (c.parent_ids) |p| if (indegree[p] != 0) {
        indegree[p] += 1;
    };
    var stack: std.ArrayList(*Commit) = .empty;
    for (all) |c| if (indegree[c.id] == 1) try stack.append(a, c);
    std.mem.reverse(*Commit, stack.items);
    var out: std.ArrayList(*Commit) = .empty;
    const wanted = skip +| limit;
    while (out.items.len < wanted) {
        const c = stack.pop() orelse break;
        for (c.parent_ids) |p| if (indegree[p] != 0) {
            indegree[p] -= 1;
            if (indegree[p] == 1) try stack.append(a, world.made.items[p]);
        };
        try out.append(a, c);
    }
    return out.items[@min(skip, out.items.len)..];
}

/// The commits of the history of `from` a search by `text` finds, as `HistoryPage.search` lists
/// them: the one whose sha starts with the text, where four hex digits or more name one commit of
/// the world and no other, first; then, in the order of the log, those whose summary or
/// description holds the text, whatever the case of its letters.
/// Of a file, `file`, the commits of that history that changed it are those searched, and
/// without a text all of them: those that are no merge whose change against their parent names
/// the file. The fake renames no file, so it has one path in each.
/// Of an author, `by`, an e-mail address, those found whose author has it, whatever the case of
/// its letters, and without a text or a file all of that history's.
pub fn searched(
    world: *const World,
    a: Allocator,
    from: *const Commit,
    text: ?[]const u8,
    file: ?[]const u8,
    by: ?[]const u8,
) ![]const *Commit {
    const found = try searchedBy(world, a, from, text, file);
    const email = by orelse return found;
    var out: std.ArrayList(*Commit) = .empty;
    for (found) |c| if (std.ascii.eqlIgnoreCase(c.author.email, email)) try out.append(a, c);
    return out.items;
}

/// The commits of `searched` found by a text and of a file, whoever wrote them.
fn searchedBy(
    world: *const World,
    a: Allocator,
    from: *const Commit,
    text: ?[]const u8,
    file: ?[]const u8,
) ![]const *Commit {
    const walked = try world.walk(a, &.{from.sha}, 0, std.math.maxInt(usize));
    const history = if (file) |path| of_file: {
        var out: std.ArrayList(*Commit) = .empty;
        for (walked) |c| {
            if (c.merge()) continue;
            for (c.files) |one| if (std.mem.eql(u8, one.path, path)) {
                try out.append(a, c);
                break;
            };
        }
        break :of_file out.items;
    } else walked;
    const searched_text = text orelse return history;
    const reached = try world.reach(a, &.{from.sha});
    var named: ?*Commit = null;
    if (shaPrefix(searched_text)) {
        var count: usize = 0;
        for (world.made.items) |c| if (std.ascii.startsWithIgnoreCase(c.sha, searched_text)) {
            count += 1;
            named = c;
        };
        if (count != 1 or !reached.has(named.?)) named = null;
        // Of a file's history, one that changed the file.
        if (named) |c| if (file != null and std.mem.findScalar(*Commit, history, c) == null) {
            named = null;
        };
    }
    var out: std.ArrayList(*Commit) = .empty;
    if (named) |c| try out.append(a, c);
    for (history) |c| {
        if (c == named) continue;
        const said = std.ascii.findIgnoreCase(c.summary, searched_text) != null or
            std.ascii.findIgnoreCase(c.description, searched_text) != null;
        if (said) try out.append(a, c);
    }
    return out.items;
}

/// The commits of the history of `from` that may be related to an issue, as `Git.IssueCommits`
/// finds them (`t.IssueCommitsRequest`): the one whose sha the `Fixed-By` starts with, as a search
/// names one, first; then, in the order of the log, those whose summary or description holds the
/// prefix, whatever the case of its letters, or `#`, zeros or none, and a number with no digit
/// after it. Returns that commit apart too.
pub fn related(
    world: *const World,
    a: Allocator,
    from: *const Commit,
    request: t.IssueCommitsRequest,
) !struct { fixed: ?*Commit, commits: []const *Commit } {
    const history = try world.walk(a, &.{from.sha}, 0, std.math.maxInt(usize));
    const reached = try world.reach(a, &.{from.sha});
    var fixed: ?*Commit = null;
    if (request.fixedBy) |text| if (shaPrefix(text)) {
        var count: usize = 0;
        for (world.made.items) |c| if (std.ascii.startsWithIgnoreCase(c.sha, text)) {
            count += 1;
            fixed = c;
        };
        if (count != 1 or !reached.has(fixed.?)) fixed = null;
    };
    var out: std.ArrayList(*Commit) = .empty;
    if (fixed) |c| try out.append(a, c);
    for (history) |c| {
        if (c == fixed) continue;
        if (holdsIssue(c.summary, request) or holdsIssue(c.description, request)) try out.append(a, c);
    }
    return .{ .fixed = fixed, .commits = out.items };
}

/// Whether `text` holds what names an issue as `request` says: its prefix, whatever the case of
/// its letters, or `#`, zeros or none, and one of its numbers with no digit after it.
fn holdsIssue(text: []const u8, request: t.IssueCommitsRequest) bool {
    if (request.prefix.len != 0 and std.ascii.findIgnoreCase(text, request.prefix) != null) return true;
    for (text, 0..) |c, hash| {
        if (c != '#') continue;
        var end = hash + 1;
        while (end < text.len and text[end] == '0') end += 1;
        const start = end;
        while (end < text.len and std.ascii.isDigit(text[end])) end += 1;
        // Zeros alone are the number 0, the last of them its digit.
        const digits = if (start == end and start > hash + 1) text[start - 1 .. end] else text[start..end];
        if (digits.len == 0) continue;
        const number = std.fmt.parseInt(u64, digits, 10) catch continue;
        if (std.mem.findScalar(u64, request.numbers, number) != null) return true;
    }
    return false;
}

/// Whether `text` can be a prefix of a sha: four hex digits or more.
fn shaPrefix(text: []const u8) bool {
    if (text.len < 4) return false;
    for (text) |ch| if (!std.ascii.isHex(ch)) return false;
    return true;
}

/// `c` joins `queue`, newest first, after those of its time.
pub fn byTime(a: Allocator, queue: *std.ArrayList(*Commit), c: *Commit) !void {
    const at_ = for (queue.items, 0..) |q, i| {
        if (q.time < c.time) break i;
    } else queue.items.len;
    try queue.insert(a, at_, c);
}

/// The commits HEAD continues, newest first: the first parent of each, down to a first commit.
pub fn firstParents(world: *const World, a: Allocator, tip: ?[]const u8) ![]const *const Commit {
    var chain: std.ArrayList(*const Commit) = .empty;
    var next = tip;
    while (next) |sha_| {
        const c = world.commitOf(sha_) orelse break;
        try chain.append(a, c);
        next = if (c.parents.len != 0) c.parents[0] else null;
    }
    return chain.items;
}

/// Whether the commit `x` is `y` or one `y` descends from.
pub fn isAncestor(world: *const World, a: Allocator, x: []const u8, y: []const u8) !bool {
    if (eql(x, y)) return true;
    return world.holds(try world.reach(a, &.{y}), x);
}

/// How many commits `mine` holds that `theirs` doesn't.
pub fn countNotIn(mine: Reached, theirs: Reached) u32 {
    var count: u32 = 0;
    var it = mine.bits.iterator(.{});
    while (it.next()) |id| {
        if (id >= theirs.bits.bit_length or !theirs.bits.isSet(id)) count += 1;
    }
    return count;
}

/// The newest commit `x` and `y` both descend from, if there is one.
pub fn mergeBase(world: *const World, a: Allocator, x: []const u8, y: []const u8) !?*Commit {
    const of_x = try world.reach(a, &.{x});
    for (try world.walk(a, &.{y}, 0, std.math.maxInt(usize))) |c| if (of_x.has(c)) return c;
    return null;
}

/// The commits the branches of the remotes of `git` name, as the last fetch saw them.
pub fn trackingTips(world: *const World, a: Allocator, git: *const GitDir) ![]const []const u8 {
    _ = world;
    var tips: std.ArrayList([]const u8) = .empty;
    for (git.remotes.items) |link| for (link.tracking.items) |ref| try tips.append(a, ref.sha);
    return tips.items;
}

/// The remote fetch, pull and push of `branch` use: the one its upstream is on, else
/// `origin`, else the first by name, as `git remote` lists them.
pub fn remoteOf(world: *const World, git: *GitDir, branch: ?[]const u8) ?*Link {
    _ = world;
    if (branch) |b| if (upstreamIn(git, b)) |up| if (linkNamed(git, up.remote)) |link| return link;
    if (linkNamed(git, "origin")) |link| return link;
    var first: ?*Link = null;
    for (git.remotes.items) |*link| {
        if (first == null or std.mem.lessThan(u8, link.name, first.?.name)) first = link;
    }
    return first;
}

/// The upstream of `branch` is the branch `merge` of the remote `remote`.
pub fn setUpstream(world: *World, repo: *Repo, branch: []const u8, remote: []const u8, merge: []const u8) !void {
    dropUpstream(repo.git, branch);
    try repo.git.upstreams.append(world.w(), .{
        .branch = try world.keep(branch),
        .remote = try world.keep(remote),
        .merge = try world.keep(merge),
    });
}

/// HEAD of `repo`, and its branch if it names one, moves to the commit `target`, with the
/// working tree, as a fast-forward does: it fails, and nothing changes, where a file that
/// differs between the two has a change, git says by `command`.
pub fn moveTo(world: *World, a: Allocator, repo: *Repo, target: []const u8, command: []const u8) Error!void {
    const to = world.commitOf(target).?;
    const differing = try diffTrees(a, world.headTree(repo), to.tree);
    try world.untouched(repo, try pathsOf(a, differing), command);
    world.dropHidden(repo, to.tree);
    try world.setTip(repo, to.sha);
}

/// Checks out `target` in `repo`, as `git switch` does: on the branch `branch`, or without one
/// for null. A change of a file that differs between the two commits makes it fail, and
/// nothing changes; the other changes come along. A file `.gitignore` leaves out is
/// overwritten.
pub fn checkout(world: *World, a: Allocator, repo: *Repo, target: []const u8, branch: ?[]const u8) Error!void {
    const to = world.commitOf(target).?;
    const differing = try diffTrees(a, world.headTree(repo), to.tree);
    // A change added whole that makes the file what `target` has is kept, as git keeps an entry of
    // the index that is the new commit's (`twoway_merge` of git's unpack-trees.c): it is no
    // change after the switch.
    var as_target: std.ArrayList([]const u8) = .empty;
    for (differing) |file| if (changeOf(repo, file.path)) |change| {
        if (has(repo.staged.items, file.path)) {
            const then = try world.treeText(a, to.tree, file.path);
            if (sameText(try world.indexText(a, repo, file.path), then) and
                sameText(try world.workingText(a, repo, file.path), then))
            {
                try as_target.append(a, change.path);
                continue;
            }
        }
        const untracked = change.kind == .new and !world.inIndex(repo, file.path);
        if (untracked) return world.fail(
            "error: The following untracked working tree files would be overwritten by checkout:\n\t{s}\n" ++
                "Please move or remove them before you switch branches.\nAborting",
            .{file.path},
        );
        return world.fail(
            "error: Your local changes to the following files would be overwritten by checkout:\n\t{s}\n" ++
                "Please commit your changes or stash them before you switch branches.\nAborting",
            .{file.path},
        );
    };
    try world.materialize(repo);
    for (as_target.items) |path| unchange(repo, path);
    world.dropHidden(repo, to.tree);
    // The index git writes keeps no conflict resolved before.
    repo.resolved.clearRetainingCapacity();
    repo.stages.clearRetainingCapacity();
    if (branch) |name| {
        repo.branch = name;
        repo.detached_at = "";
    } else {
        repo.branch = detached;
        repo.detached_at = to.sha;
    }
}

/// Whether two texts of a file are the same, or both no file.
fn sameText(x: ?[]const u8, y: ?[]const u8) bool {
    if (x == null or y == null) return x == null and y == null;
    return eql(x.?, y.?);
}

/// The files of `tree` take the place of the files of `repo` that `.gitignore` leaves out.
pub fn dropHidden(world: *World, repo: *Repo, tree: []const Entry) void {
    _ = world;
    var i: usize = 0;
    while (i < repo.hidden.items.len) {
        if (blobIn(tree, repo.hidden.items[i].path) != null) _ = repo.hidden.orderedRemove(i) else i += 1;
    }
}

/// HEAD of `repo` moved from a commit of `from` to one of `to` and the working tree stayed:
/// each file that differs between them is a change against `to` as the working tree has it, and
/// none where the working tree has it as `to` does.
pub fn keepWorkingTree(world: *World, repo: *Repo, from: []const Entry, to: []const Entry) !void {
    const a = world.w();
    try world.materialize(repo);
    var differing: std.ArrayList([]const u8) = .empty;
    for (from) |entry| if (blobIn(to, entry.path) != entry.blob) try differing.append(a, entry.path);
    for (to) |entry| if (blobIn(from, entry.path) == null) try differing.append(a, entry.path);
    // What the working tree holds of each, before any of them is a change of another kind.
    const held = try a.alloc(?[]const u8, differing.items.len);
    for (held, differing.items) |*text, path| text.* = if (changed(repo, path))
        try world.workingText(a, repo, path)
    else
        try world.treeText(a, from, path);
    for (differing.items, held) |path, text| {
        const present = text != null;
        const tracked = blobIn(to, path) != null;
        const as_to = present and tracked and eql(text.?, (try world.treeText(a, to, path)).?);
        const kind: ?t.ChangeKind = if (as_to)
            null
        else if (present and tracked)
            .modified
        else if (present)
            .new
        else if (tracked)
            .deleted
        else
            null;
        const kept_path = for (repo.changes.items) |*change| {
            if (!eql(change.path, path)) continue;
            if (kind) |k| change.kind = k else unchange(repo, path);
            break true;
        } else false;
        if (!kept_path) if (kind) |k| try repo.changes.append(a, .{ .path = path, .kind = k });
        if (kind != null and present) try world.setWorking(repo, path, text.?);
    }
}

/// Takes the commit `merging` into HEAD of `repo` as `git merge` does: nothing where HEAD has
/// it, a fast-forward where HEAD has no commit of its own, else a merge of the two trees from the
/// commit both descend from (`mergeTrees`), whose markers name the commit `label`. It stops at a
/// conflict where the files of the two conflict, as a merge that waits, a squash too, for a commit
/// of one parent. A merge commit has `summary`; a squash commits the changes alone, as
/// "Squashed commit of the following:".
pub fn mergeIn(
    world: *World,
    a: Allocator,
    repo: *Repo,
    merging: []const u8,
    label: []const u8,
    squash: bool,
    /// `--no-ff`: a merge commit where a fast-forward would do (ADR 0300).
    no_ff: bool,
    summary: []const u8,
    /// The body of the merge's message: the message of the annotated tag it merges (ADR 0300).
    description: []const u8,
) Error!void {
    // Already up to date: nothing changes, and what the index holds stays, though another git
    // holds its lock.
    if (tipOf(repo)) |ours| if (try world.isAncestor(a, merging, ours)) return;
    try world.indexFree(a, repo);
    // git forgets the conflicts resolved before a merge (`resolve_undo_clear_index`).
    repo.resolved.clearRetainingCapacity();
    repo.stages.clearRetainingCapacity();
    const ours = tipOf(repo) orelse return world.moveTo(a, repo, merging, "merge");
    if (!squash and !no_ff and try world.isAncestor(a, ours, merging)) return world.moveTo(a, repo, merging, "merge");
    const base = try world.mergeBase(a, ours, merging);
    const head = world.commitOf(ours).?;
    const theirs = world.commitOf(merging).?;
    const merged = try world.mergeTrees(a, if (base) |b| b.tree else &.{}, head.tree, theirs.tree, .{
        .ours = "HEAD",
        .theirs = label,
    });
    const tree = merged.tree;
    var touched: std.ArrayList([]const u8) = .empty;
    try touched.appendSlice(a, try pathsOf(a, try diffTrees(a, head.tree, tree)));
    for (merged.conflicts) |s| try touched.append(a, s.path);
    // Neither overwrites a change of the working tree: git refuses first.
    try world.untouched(repo, touched.items, "merge");
    const message = if (squash) squashed else try world.keep(summary);
    const log = if (squash) try squashLog(world, merging, ours) else try world.keep(description);
    if (merged.conflicts.len != 0) {
        const stopped = world.stop(repo, .merge, head.tree, merged);
        repo.orig_head = ours;
        repo.squashing = squash;
        repo.merge_head = if (squash) null else theirs.sha;
        repo.merge_msg = message;
        repo.merge_log = log;
        waitsAfterAm(repo);
        return stopped;
    }
    // A squash that brings no change is not committed: the executor resets the index, which holds
    // what HEAD has.
    if (squash and sameTree(tree, head.tree)) return;
    try world.identified(repo);
    // The merge's commit runs `prepare-commit-msg`, and so does a squash's, whose message lists the
    // commits it brings; refused, the merge waits with what it merged added and nothing conflicted,
    // as one that stopped at a conflict resolved.
    if (hookRefuses(repo, message, log)) {
        try world.stopWith(repo, .merge, head.tree, merged);
        repo.orig_head = ours;
        repo.squashing = squash;
        repo.merge_head = if (squash) null else theirs.sha;
        repo.merge_msg = message;
        repo.merge_log = log;
        waitsAfterAm(repo);
        if (squash) return world.fail(hook_refused, .{});
        return world.fail("{s}\nNot committing merge; use 'git commit' to complete the merge.", .{hook_refused});
    }
    var parents: std.ArrayList([]const u8) = .empty;
    try parents.append(a, head.sha);
    if (!squash) try parents.append(a, world.commitOf(merging).?.sha);
    const made = try world.makeCommit(.{
        .parents = parents.items,
        .tree = tree,
        .summary = message,
        .description = log,
        .author = world.madeBy(repo),
    });
    world.dropHidden(repo, tree);
    try world.setTip(repo, made.sha);
}

/// The merge `repo` stopped at waits once the `git am` that waits beside it is over, if one does.
fn waitsAfterAm(repo: *Repo) void {
    if (repo.operation != .am) return;
    repo.after_am = .{
        .operation = .merge,
        .merge_head = repo.merge_head,
        .merge_msg = repo.merge_msg,
        .merge_log = repo.merge_log,
        .squashing = repo.squashing,
    };
}

/// The summary of git's message of a squash merge.
const squashed = "Squashed commit of the following:";

/// What git's message of a squash merge of the commit `merging` into `ours` holds after its
/// summary, as far as a `prepare-commit-msg` hook that looks for a word reads it: the log of each
/// commit `merging` reaches and `ours` doesn't, with `Merge:` for one that merges, and its message.
/// The shas, authors and dates of the log are left out, which hold none of the words a sequence's
/// hook looks for (`squash_message` of git's builtin/merge.c).
fn squashLog(world: *World, merging: []const u8, ours: []const u8) ![]const u8 {
    const a = world.w();
    const theirs = try world.reach(a, &.{merging});
    const head = try world.reach(a, &.{ours});
    var out: std.ArrayList(u8) = .empty;
    for (world.made.items) |c| if (theirs.has(c) and !head.has(c)) {
        if (c.merge()) try out.appendSlice(a, "Merge:\n");
        try out.print(a, "    {s}\n    {s}\n", .{ c.summary, c.description });
    };
    return out.items;
}

/// What a merge message calls the current branch of `repo`: nothing for `main` or `master`,
/// as git leaves them out, else " into" it.
pub fn into(a: Allocator, repo: *const Repo) ![]const u8 {
    if (eql(repo.branch, "main") or eql(repo.branch, "master")) return "";
    return a.print(" into {s}", .{repo.branch});
}

/// The newest stash of `repo` is dropped, as in a terminal; the one below it, if any, is the newest.
pub fn dropStash(world: *World, repo: *Repo) Failed!void {
    if (repo.git.stashes.pop() == null) return world.fail("No stash entries found.", .{});
}

/// Where the newest stash of `branch` lies among the stashes of `repo`; null where it has none.
pub fn stashOfBranch(repo: *const Repo, branch: []const u8) ?usize {
    const stashes = repo.git.stashes.items;
    var i = stashes.len;
    while (i != 0) {
        i -= 1;
        if (stashes[i].branch) |of| if (eql(of, branch)) return i;
    }
    return null;
}

/// Where the stash of the current branch of `repo` lies: the newest of its name, where HEAD is on a
/// branch with a commit; null otherwise (ADR 0247).
pub fn branchStashIndex(repo: *const Repo) ?usize {
    if (eql(repo.branch, detached) or tipOf(repo) == null) return null;
    return stashOfBranch(repo, repo.branch);
}

/// The stash of the current branch of `repo`, which GitDesk shows, pops and drops.
pub fn branchStash(repo: *Repo) ?*Stash {
    return &repo.git.stashes.items[branchStashIndex(repo) orelse return null];
}

/// The stash of the current branch of `repo`, as the executors find it, or their failure: HEAD is
/// detached, or the branch has none, which they refuse before git is asked.
pub fn foundBranchStash(world: *World, repo: *Repo) Failed!usize {
    if (eql(repo.branch, detached)) return world.refuse("HEAD is detached: only a branch has a stash", .{});
    return stashOfBranch(repo, repo.branch) orelse world.refuse("{s} has no stash", .{repo.branch});
}

/// `changes` are put away on a new stash of `repo`, as git lists them: those git tracks by
/// path, then the untracked ones by path. It names `branch` with GitHub Desktop's marker, or none.
pub fn putAway(world: *World, repo: *Repo, changes: []const t.ChangedFile, branch: ?[]const u8) !void {
    const a = world.w();
    var stash: Stash = .{
        .branch = if (branch) |b| try world.keep(b) else null,
        .ignored = repo.ignored,
        .base = tipOf(repo) orelse "",
    };
    for ([_]bool{ false, true }) |untracked_part| for (changes) |file| {
        const untracked = file.kind == .new and !world.inIndex(repo, file.path);
        if (untracked == untracked_part) try stash.files.append(a, file);
    };
    const tracked = for (stash.files.items, 0..) |file, i| {
        if (file.kind == .new and !world.inIndex(repo, file.path)) break i;
    } else stash.files.items.len;
    for (stash.files.items[0..tracked]) |file| if (file.kind == .new) try stash.added.append(a, file.path);
    std.mem.sort(t.ChangedFile, stash.files.items[0..tracked], {}, byPath);
    std.mem.sort(t.ChangedFile, stash.files.items[tracked..], {}, byPath);
    // What each file holds: as the working tree has it, or, for one the working tree has no such
    // change of, as one of that kind no one wrote what it holds.
    for (stash.files.items) |file| if (file.kind != .deleted) {
        const text = if (changeOf(repo, file.path)) |change| if (change.kind == file.kind)
            try world.workingText(a, repo, file.path)
        else
            null else null;
        try stash.texts.append(a, .{
            .path = file.path,
            .text = text orelse try world.madeChange(a, repo, file.path, file.kind),
        });
    };
    try repo.git.stashes.append(a, stash);
}

// ---- the working tree and the index ----

pub fn changed(repo: *const Repo, path: []const u8) bool {
    return changeOf(repo, path) != null;
}

/// Whether the last commit of `repo` has the file at `path`.
pub fn inHead(world: *const World, repo: *const Repo, path: []const u8) bool {
    return blobIn(world.headTree(repo), path) != null;
}

/// What the `.gitignore` of the last commit of `repo` holds.
pub fn headIgnored(world: *const World, repo: *const Repo) []const u8 {
    const kept = blobIn(world.headTree(repo), ".gitignore") orelse return "";
    return world.texts.get(kept) orelse "";
}

/// The change a write of the file at `path` makes, where it was none: of a file the last
/// commit has, or a new one.
pub fn written(world: *const World, repo: *const Repo, path: []const u8) t.ChangeKind {
    return if (world.inHead(repo, path)) .modified else .new;
}

/// The text of the content `blob` of the file at `path`, in `a`: what someone wrote, or what the
/// fake makes up for it.
pub fn blobText(world: *const World, a: Allocator, path: []const u8, blob: Blob) Allocator.Error![]const u8 {
    return world.texts.get(blob) orelse madeText(a, path, blob);
}

/// The text the commit with `tree` has of the file at `path`; null where it has none.
pub fn treeText(world: *const World, a: Allocator, tree: []const Entry, path: []const u8) !?[]const u8 {
    return try world.blobText(a, path, blobIn(tree, path) orelse return null);
}

/// The text the last commit of `repo` has of the file at `path`; null where it has none.
pub fn headText(world: *const World, a: Allocator, repo: *const Repo, path: []const u8) !?[]const u8 {
    return world.treeText(a, world.headTree(repo), path);
}

/// What the file at `path` of `repo` holds as a change of `kind` no one wrote what it holds: the
/// last commit's text edited, or the text of a new file.
pub fn madeChange(
    world: *const World,
    a: Allocator,
    repo: *const Repo,
    path: []const u8,
    kind: t.ChangeKind,
) ![]const u8 {
    if (kind == .modified) if (try world.headText(a, repo, path)) |base| return editedText(a, path, base);
    return newText(a, path);
}

/// The text of the file at `path` in the working tree of `repo`, in `a`; null where it has none.
/// A change, or a file `.gitignore` leaves out, holds what was written, or what the fake makes up
/// for it where nothing was (`madeChange`); any other file what the last commit has.
pub fn workingText(world: *const World, a: Allocator, repo: *const Repo, path: []const u8) !?[]const u8 {
    const change = changeOf(repo, path);
    if (change) |c| if (c.kind == .deleted) return null;
    if (eql(path, ".gitignore")) return if (change != null or world.inHead(repo, path)) repo.ignored else null;
    if (change == null and !hasChange(repo.hidden.items, path)) return world.headText(a, repo, path);
    if (textIn(repo.worktree.items, path)) |text| return text;
    return try world.madeChange(a, repo, path, if (change) |c| c.kind else .new);
}

/// The text the index of `repo` holds of the file at `path`, in `a`; null where it holds none.
pub fn indexText(world: *const World, a: Allocator, repo: *const Repo, path: []const u8) !?[]const u8 {
    if (has(repo.staged.items, path)) return world.workingText(a, repo, path);
    if (textIn(repo.partly.items, path)) |text| return text;
    return world.headText(a, repo, path);
}

/// The working tree of `repo` holds `text` of the file at `path`, a change or one `.gitignore`
/// leaves out: of `.gitignore`, what it leaves out.
pub fn setWorking(world: *World, repo: *Repo, path: []const u8, text: []const u8) !void {
    if (eql(path, ".gitignore")) return world.ignore(repo, try world.keep(text));
    try setText(world.w(), &repo.worktree, try world.keep(path), try world.keep(text));
}

/// Each change of `repo` holds what the fake makes up for it as the last commit is now, which a
/// command that moves HEAD would change: the working tree keeps what it holds.
pub fn materialize(world: *World, repo: *Repo) !void {
    forgetStale(repo);
    for (repo.changes.items) |change| {
        if (change.kind == .deleted or eql(change.path, ".gitignore")) continue;
        if (textIn(repo.worktree.items, change.path) != null) continue;
        const text = try world.madeChange(world.w(), repo, change.path, change.kind);
        try repo.worktree.append(world.w(), .{ .path = change.path, .text = text });
    }
}

/// The working tree and the index of `repo` hold no text of a file that is neither a change nor
/// one `.gitignore` leaves out.
pub fn forgetStale(repo: *Repo) void {
    var i: usize = 0;
    while (i < repo.worktree.items.len) {
        const path = repo.worktree.items[i].path;
        if (changed(repo, path) or hasChange(repo.hidden.items, path)) i += 1 else _ = repo.worktree.orderedRemove(i);
    }
    i = 0;
    while (i < repo.partly.items.len) {
        if (changed(repo, repo.partly.items[i].path)) i += 1 else _ = repo.partly.orderedRemove(i);
    }
}

/// The file at `path` of the working tree of `repo` is written with `text`: a change where it
/// differs from what the last commit or the index holds, or a file `.gitignore` leaves out that git
/// doesn't track. Written as the last commit has it, while the index holds nothing else, it is no
/// change. The index keeps what it held of a file it holds as the working tree had it; a deletion
/// the index holds stays as it is.
pub fn writeText(world: *World, repo: *Repo, path: []const u8, text: []const u8) !void {
    const a = world.w();
    if (changeOf(repo, path)) |change| {
        const staged = has(repo.staged.items, path);
        if (change.kind == .deleted) {
            // The file is back beside the deletion the index holds: git lists it untracked.
            if (staged) {
                if (!has(repo.back.items, change.path)) try repo.back.append(a, change.path);
                return world.setWorking(repo, change.path, text);
            }
            for (repo.changes.items) |*c| if (eql(c.path, path)) {
                c.kind = world.written(repo, path);
            };
        } else if (staged) {
            try setText(a, &repo.partly, change.path, (try world.workingText(a, repo, path)).?);
            remove(&repo.staged, path);
        }
        try world.setWorking(repo, change.path, text);
        const head = try world.headText(a, repo, path);
        const as_head = if (head) |h| eql(h, text) else false;
        if (as_head and textIn(repo.partly.items, path) == null) unchange(repo, path);
        return;
    }
    if (hasChange(repo.hidden.items, path)) return world.setWorking(repo, path, text);
    const kind = world.written(repo, path);
    if (kind == .modified and eql((try world.headText(a, repo, path)).?, text)) return;
    const change: t.ChangedFile = .{ .path = try world.keep(path), .kind = kind };
    if (eql(path, ".gitignore")) {
        try repo.changes.append(a, change);
        return world.setWorking(repo, path, text);
    }
    try (if (change.kind == .new and ignoredBy(repo.ignored, path)) &repo.hidden else &repo.changes).append(a, change);
    try world.setWorking(repo, path, text);
}

/// The file at `path` of the working tree of `repo` is changed from outside, where no one wrote
/// what it holds: a file that is no change is edited (`editedText`), or made (`newText`), and one
/// that is a change, or one `.gitignore` leaves out, changed once more (`editedAgain`). A file
/// whose mode alone changes holds what the last commit has.
pub fn writeFile(world: *World, repo: *Repo, path: []const u8) !void {
    const a = world.w();
    const is_change = changed(repo, path) or hasChange(repo.hidden.items, path);
    if (!is_change and specialOf(path) == .mode and world.inHead(repo, path)) {
        return repo.changes.append(a, .{ .path = try world.keep(path), .kind = .modified });
    }
    const text = if (!is_change)
        try world.madeChange(a, repo, path, world.written(repo, path))
    else if (try world.workingText(a, repo, path)) |now|
        try editedAgain(a, path, now) orelse return
    else
        try world.madeChange(a, repo, path, world.written(repo, path));
    try world.writeText(repo, path, text);
}

/// The file at `path` of the working tree of `repo` has the white space of a line changed from
/// outside, and nothing else (`respaced`); a file that is not there is left as it is.
pub fn writeSpaces(world: *World, repo: *Repo, path: []const u8) !void {
    const a = world.w();
    const now = try world.workingText(a, repo, path) orelse return;
    try world.writeText(repo, path, try respaced(a, path, now) orelse return);
}

/// `.gitignore` of the working tree of `repo` holds `text`: the files git doesn't track that it
/// leaves out are no changes, and those it no longer leaves out are.
pub fn ignore(world: *World, repo: *Repo, ignored: []const u8) !void {
    repo.ignored = ignored;
    var i: usize = 0;
    while (i < repo.changes.items.len) {
        const change = repo.changes.items[i];
        const untracked = change.kind == .new and !world.inIndex(repo, change.path);
        if (untracked and !eql(change.path, ".gitignore") and ignoredBy(ignored, change.path)) {
            try repo.hidden.append(world.w(), repo.changes.orderedRemove(i));
        } else i += 1;
    }
    i = 0;
    while (i < repo.hidden.items.len) {
        if (ignoredBy(ignored, repo.hidden.items[i].path)) {
            i += 1;
        } else try repo.changes.append(world.w(), repo.hidden.orderedRemove(i));
    }
}

/// What `.gitignore` of `repo` holds follows the file: without a change of it, it is as the last
/// commit has it, or gone. A command that set it back runs this after it.
pub fn settle(world: *World, repo: *Repo) !void {
    if (changed(repo, ".gitignore")) return;
    const committed = world.headIgnored(repo);
    if (!eql(committed, repo.ignored)) try world.ignore(repo, committed);
}

/// Whether the index of `repo` holds the file at `path`: the last commit has it, or it was added,
/// whole or some of its lines.
pub fn inIndex(world: *const World, repo: *const Repo, path: []const u8) bool {
    return world.inHead(repo, path) or has(repo.staged.items, path) or textIn(repo.partly.items, path) != null;
}

pub fn changeOf(repo: *const Repo, path: []const u8) ?t.ChangedFile {
    for (repo.changes.items) |change| if (eql(change.path, path)) return change;
    return null;
}

/// The file at `path` of `repo` is as the last commit has it, in the working tree and the index.
pub fn unchange(repo: *Repo, path: []const u8) void {
    remove(&repo.staged, path);
    remove(&repo.back, path);
    forget(&repo.partly, path);
    forget(&repo.worktree, path);
    for (repo.changes.items, 0..) |change, i| if (eql(change.path, path)) {
        _ = repo.changes.orderedRemove(i);
        return;
    };
}

/// Does a `.gitignore` that holds `text` leave out `path`?
pub fn ignoredBy(text: []const u8, path: []const u8) bool {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| if (ignores(line, path)) return true;
    return false;
}

/// Does the line `pattern` of a `.gitignore` leave out `path`? It is a path, or `*.ext`.
pub fn ignores(pattern: []const u8, path: []const u8) bool {
    if (std.mem.startsWith(u8, pattern, "*")) return std.mem.endsWith(u8, path, pattern[1..]);
    return eql(pattern, path);
}

// ---- refs, trees and the config of a repository ----

/// What HEAD of `repo` is on, as git's status says it: no branch, a branch without a commit, or
/// one with a commit.
pub fn tipStateOf(repo: *const Repo) t.Tip {
    if (eql(repo.branch, detached)) return .detached;
    return if (tipOf(repo) == null) .unborn else .branch;
}

/// The commit HEAD of `repo` names: that of its branch, or the one it names without a branch. A
/// branch without a commit names none.
pub fn tipOf(repo: *const Repo) ?[]const u8 {
    if (eql(repo.branch, detached)) return if (repo.detached_at.len != 0) repo.detached_at else null;
    return refIn(repo.git.branches.items, repo.branch);
}

/// The commit `list` names `name`, if it names one.
pub fn refIn(list: []const Ref, name: []const u8) ?[]const u8 {
    for (list) |ref| if (eql(ref.name, name)) return ref.sha;
    return null;
}

/// `name` as `list` keeps it, if it has it.
pub fn refName(list: []const Ref, name: []const u8) ?[]const u8 {
    for (list) |ref| if (eql(ref.name, name)) return ref.name;
    return null;
}

/// The names of `list`.
pub fn refNames(a: Allocator, list: []const Ref) ![]const []const u8 {
    const names = try a.alloc([]const u8, list.len);
    for (names, list) |*name, ref| name.* = ref.name;
    return names;
}

/// The commits of `list`.
pub fn refShas(a: Allocator, list: []const Ref) ![]const []const u8 {
    const shas = try a.alloc([]const u8, list.len);
    for (shas, list) |*s, ref| s.* = ref.sha;
    return shas;
}

/// `list` names `sha` `name`, which lives as long as the list.
pub fn setRef(a: Allocator, list: *std.ArrayList(Ref), name: []const u8, sha: []const u8) !void {
    for (list.items) |*ref| if (eql(ref.name, name)) {
        ref.sha = sha;
        return;
    };
    try list.append(a, .{ .name = name, .sha = sha });
}

pub fn dropRef(list: *std.ArrayList(Ref), name: []const u8) void {
    for (list.items, 0..) |ref, i| if (eql(ref.name, name)) {
        _ = list.orderedRemove(i);
        return;
    };
}

/// A tag of `git` on the commit `sha`, if it has one.
pub fn tagOf(git: *const GitDir, sha: []const u8) ?[]const u8 {
    for (git.tags.items) |tag| if (eql(tag.sha, sha)) return tag.name;
    return null;
}

pub fn linkNamed(git: *GitDir, name: []const u8) ?*Link {
    for (git.remotes.items) |*link| if (eql(link.name, name)) return link;
    return null;
}

/// `git remote remove`: the remote `name` goes, with what git knew of its branches and the
/// upstreams on it. False where `git` has none of that name.
pub fn removeLink(git: *GitDir, name: []const u8) bool {
    for (git.remotes.items, 0..) |link, place| if (eql(link.name, name)) {
        var i: usize = 0;
        while (i < git.upstreams.items.len) {
            if (eql(git.upstreams.items[i].remote, name))
                _ = git.upstreams.orderedRemove(i)
            else
                i += 1;
        }
        _ = git.remotes.orderedRemove(place);
        return true;
    };
    return false;
}

/// `git remote rename`: the remote `link` of `git` is called `name`, `kept` by the world, and so
/// are the upstreams on it.
pub fn renameLink(git: *GitDir, link: *Link, name: []const u8) void {
    for (git.upstreams.items) |*up| if (eql(up.remote, link.name)) {
        up.remote = name;
    };
    link.name = name;
}

/// The remotes of `git` as the status lists them: by name, each with its URL and the local
/// branches whose upstream is on it, by name.
pub fn remotesOf(a: Allocator, git: *const GitDir) ![]const t.RemoteInfo {
    var out: std.ArrayList(t.RemoteInfo) = .empty;
    for (git.remotes.items) |link| {
        var tracking: std.ArrayList([]const u8) = .empty;
        for (git.upstreams.items) |up| if (eql(up.remote, link.name)) try tracking.append(a, up.branch);
        std.mem.sort([]const u8, tracking.items, {}, lessThan);
        try out.append(a, .{ .name = link.name, .url = link.url, .trackedBy = tracking.items });
    }
    std.mem.sort(t.RemoteInfo, out.items, {}, struct {
        fn byName(_: void, x: t.RemoteInfo, y: t.RemoteInfo) bool {
            return std.mem.lessThan(u8, x.name, y.name);
        }
    }.byName);
    return out.items;
}

pub fn upstreamIn(git: *const GitDir, branch: []const u8) ?Upstream {
    for (git.upstreams.items) |up| if (eql(up.branch, branch)) return up;
    return null;
}

pub fn dropUpstream(git: *GitDir, branch: []const u8) void {
    for (git.upstreams.items, 0..) |up, i| if (eql(up.branch, branch)) {
        _ = git.upstreams.orderedRemove(i);
        return;
    };
}

/// The commit the upstream of `branch` names as the last fetch saw it: null without an upstream,
/// and where the remote no longer had it.
pub fn trackingOf(git: *const GitDir, branch: []const u8) ?[]const u8 {
    const up = upstreamIn(git, branch) orelse return null;
    for (git.remotes.items) |link| if (eql(link.name, up.remote)) return refIn(link.tracking.items, up.merge);
    return null;
}

/// Where the commit `wanted` is in `chain`.
pub fn placeIn(chain: []const *const Commit, wanted: []const u8) ?usize {
    for (chain, 0..) |c, i| if (eql(c.sha, wanted)) return i;
    return null;
}

pub fn blobIn(tree: []const Entry, path: []const u8) ?Blob {
    for (tree) |entry| if (eql(entry.path, path)) return entry.blob;
    return null;
}

pub fn entryByPath(_: void, x: Entry, y: Entry) bool {
    return std.mem.lessThan(u8, x.path, y.path);
}

/// `tree` with `edits` made, by path.
pub fn edited(a: Allocator, tree: []const Entry, edits: []const Edit) ![]const Entry {
    var out: std.ArrayList(Entry) = .empty;
    try out.appendSlice(a, tree);
    for (edits) |e| {
        const found = for (out.items, 0..) |entry, i| {
            if (eql(entry.path, e.path)) break i;
        } else null;
        if (e.blob) |b| {
            if (found) |i| out.items[i].blob = b else try out.append(a, .{ .path = e.path, .blob = b });
        } else if (found) |i| _ = out.orderedRemove(i);
    }
    std.mem.sortUnstable(Entry, out.items, {}, entryByPath);
    return out.items;
}

pub fn sameTree(x: []const Entry, y: []const Entry) bool {
    if (x.len != y.len) return false;
    for (x, y) |p, q| if (!eql(p.path, q.path) or p.blob != q.blob) return false;
    return true;
}

/// The files that differ from `from` in `to`, as changes, by path.
pub fn diffTrees(a: Allocator, from: []const Entry, to: []const Entry) ![]const t.ChangedFile {
    var out: std.ArrayList(t.ChangedFile) = .empty;
    for (from) |entry| if (blobIn(to, entry.path)) |b| {
        if (b != entry.blob) try out.append(a, .{ .path = entry.path, .kind = .modified });
    } else try out.append(a, .{ .path = entry.path, .kind = .deleted });
    for (to) |entry| if (blobIn(from, entry.path) == null) try out.append(a, .{ .path = entry.path, .kind = .new });
    std.mem.sortUnstable(t.ChangedFile, out.items, {}, byPath);
    return out.items;
}

pub fn indexOf(list: []const []const u8, item: []const u8) ?usize {
    for (list, 0..) |x, i| if (eql(x, item)) return i;
    return null;
}

pub fn has(list: []const []const u8, item: []const u8) bool {
    return indexOf(list, item) != null;
}

pub fn lessThan(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.lessThan(u8, x, y);
}

pub fn byPath(_: void, x: t.ChangedFile, y: t.ChangedFile) bool {
    return std.mem.lessThan(u8, x.path, y.path);
}

pub fn pathsOf(a: Allocator, changes: []const t.ChangedFile) ![]const []const u8 {
    const paths = try a.alloc([]const u8, changes.len);
    for (paths, changes) |*path, change| path.* = change.path;
    return paths;
}

pub fn hasChange(list: []const t.ChangedFile, path: []const u8) bool {
    for (list) |c| if (eql(c.path, path)) return true;
    return false;
}

pub fn remove(list: *std.ArrayList([]const u8), item: []const u8) void {
    if (indexOf(list.items, item)) |i| _ = list.orderedRemove(i);
}

// ---- texts the fake makes up ----

/// The text of the content `blob` of the file at `path` that no one wrote: the fake makes it up
/// from the number, so that two contents of a file differ in a few lines and in how long they
/// are. Twenty to thirty-two lines, every seventh one that starts with a letter, which git names a
/// hunk by, and two of them that say the number. A binary, an empty file, a link without a line
/// end and a submodule have what git sees of such a file; a file not in UTF-8 has a byte of
/// Latin-1 on each line.
pub fn madeText(a: Allocator, path: []const u8, blob: Blob) Allocator.Error![]const u8 {
    const special = specialOf(path);
    if (special) |kind| switch (kind) {
        .empty => return "",
        .binary => return a.print("\x89PNG {d}\n", .{blob}),
        .link => return a.print("../target-{d}", .{blob}),
        .submodule => return a.print("Subproject commit {x:0>40}\n", .{blob}),
        .mode, .tooLong, .notUtf8 => {},
    };
    const h = std.hash.Wyhash.hash(blob, "lines");
    const count = 20 + h % 13;
    const variants = [_]u64{ 1 + (h >> 8) % count, 1 + (h >> 24) % count };
    var out: std.ArrayList(u8) = .empty;
    for (1..count + 1) |k| {
        if (k % 7 == 1) try out.print(a, "section {d}", .{k}) else try out.print(a, "    line {d}", .{k});
        if (special == .notUtf8) try out.appendSlice(a, " caf\xe9");
        if (k == variants[0] or k == variants[1]) try out.print(a, ", as of {d}", .{blob});
        try out.append(a, '\n');
    }
    return out.items;
}

/// The text of the file at `path` someone changed from `base`, where no one wrote what: two to four
/// lines of it, by its path, edited, the first of them the second line, and the others eight lines
/// apart, so that they are hunks of their own; a line added past the end for each edit the text is
/// too short for. A binary is another binary, an empty file stays empty and so does one whose mode
/// alone changed, a link names another target, and a submodule is at another commit.
pub fn editedText(a: Allocator, path: []const u8, base: []const u8) Allocator.Error![]const u8 {
    if (specialOf(path)) |special| switch (special) {
        .binary => return a.print("{s}edited\n", .{base}),
        .empty, .mode => return base,
        .link => return "../elsewhere",
        .submodule => return "Subproject commit 0123456789abcdef0123456789abcdef01234567\n",
        .tooLong, .notUtf8 => {},
    };
    var lines: std.ArrayList(text_file.Line) = .empty;
    try lines.appendSlice(a, try text_file.split(a, base));
    const edits = 2 + std.hash.Wyhash.hash(0, path) % 3;
    for (0..edits) |n| {
        const place = 1 + 8 * n;
        if (place < lines.items.len) {
            lines.items[place].text = try a.print("{s} // edited", .{lines.items[place].text});
        } else {
            if (lines.items.len != 0) lines.items[lines.items.len - 1].end = true;
            try lines.append(a, .{ .text = try a.print("edited {d}", .{n + 1}) });
        }
    }
    return text_file.join(a, lines.items);
}

/// The text of a new file at `path` that no one wrote what it holds: two to four lines, by its
/// path, of what a binary, an empty file, a link or a submodule holds where it is one.
pub fn newText(a: Allocator, path: []const u8) Allocator.Error![]const u8 {
    const special = specialOf(path);
    if (special) |kind| switch (kind) {
        .binary => return "\x89PNG new\n",
        .empty => return "",
        .link => return "../target",
        .submodule => return "Subproject commit 89abcdef0123456789abcdef0123456789abcdef\n",
        .mode, .tooLong, .notUtf8 => {},
    };
    var out: std.ArrayList(u8) = .empty;
    const count = 2 + std.hash.Wyhash.hash(0, path) % 3;
    const name = std.fs.path.basename(path);
    for (1..count + 1) |k| {
        try out.print(a, "{s}, line {d}", .{ name, k });
        if (special == .notUtf8) try out.appendSlice(a, " caf\xe9");
        try out.append(a, '\n');
    }
    return out.items;
}

/// The text of the file at `path` changed once more from `now`, where no one wrote what: a line
/// added at its end. Null for a file that can't change so: an empty file, one whose mode alone
/// changed, a link and a submodule.
pub fn editedAgain(a: Allocator, path: []const u8, now: []const u8) Allocator.Error!?[]const u8 {
    if (specialOf(path)) |special| switch (special) {
        .binary => return try a.print("{s}more\n", .{now}),
        .empty, .mode, .link, .submodule => return null,
        .tooLong, .notUtf8 => {},
    };
    const lines = try text_file.split(a, now);
    const ends = now.len == 0 or now[now.len - 1] == '\n';
    return try a.print("{s}{s}    added as line {d}\n", .{ now, if (ends) "" else "\n", lines.len + 1 });
}

/// `now` with the white space of its second line alone changed, or of its first where it has one
/// line: the line indented by two spaces more. Null for an empty text, and for a file whose text
/// is no lines of text: a binary, a link and a submodule.
pub fn respaced(a: Allocator, path: []const u8, now: []const u8) Allocator.Error!?[]const u8 {
    if (specialOf(path)) |special| switch (special) {
        .binary, .link, .submodule => return null,
        .empty, .mode, .tooLong, .notUtf8 => {},
    };
    var lines: std.ArrayList(text_file.Line) = .empty;
    try lines.appendSlice(a, try text_file.split(a, now));
    if (lines.items.len == 0) return null;
    const line = &lines.items[@min(1, lines.items.len - 1)];
    line.text = try a.print("  {s}", .{line.text});
    return try text_file.join(a, lines.items);
}

/// The text `list` holds of the file at `path`, if it holds one.
pub fn textIn(list: []const Text, path: []const u8) ?[]const u8 {
    for (list) |held| if (eql(held.path, path)) return held.text;
    return null;
}

/// `list` holds `text` of the file at `path`; both live as long as the list.
pub fn setText(a: Allocator, list: *std.ArrayList(Text), path: []const u8, text: []const u8) !void {
    for (list.items) |*held| if (eql(held.path, path)) {
        held.text = text;
        return;
    };
    try list.append(a, .{ .path = path, .text = text });
}

/// `list` holds nothing of the file at `path`.
pub fn forget(list: *std.ArrayList(Text), path: []const u8) void {
    for (list.items, 0..) |held, i| if (eql(held.path, path)) {
        _ = list.orderedRemove(i);
        return;
    };
}
