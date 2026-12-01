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

/// Which content a file has, by a number: two files of one number hold the same content. The fake
/// holds the text of a `.gitignore` alone (`World.texts`).
pub const Blob = u32;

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
};

/// Which lines of a file changed, by number, in ascending order.
pub const Lines = struct {
    path: []const u8,
    numbers: []const u32,
};

/// The changes of the working tree put away by a stash push.
pub const Stash = struct {
    /// The branch its message names with GitHub Desktop's marker, as GitDesk and GitHub Desktop
    /// make it; null for one made in a terminal without it, which is no branch's (ADR 0247).
    branch: ?[]const u8,
    /// As git lists them: the tracked files by path, then the untracked ones by path.
    files: std.ArrayList(t.ChangedFile) = .empty,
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
    /// The changed paths in the index.
    staged: std.ArrayList([]const u8) = .empty,
    /// Which lines a change of a file has changed, where a partial commit or discard left other
    /// than its own (`ownLines`)
    /// (docs/adr/index.md#0114,
    /// docs/adr/index.md#0159).
    edited: std.ArrayList(Lines) = .empty,
    /// Which changed lines of a file patches added to the index, of a file not in `staged`.
    partly: std.ArrayList(Lines) = .empty,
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
    /// The files that a command which stopped at a conflict changed, and were unchanged before it:
    /// giving it up sets them back.
    applied: std.ArrayList([]const u8) = .empty,
    /// How many commits the rebase, cherry-pick or `git am` in progress still has to apply:
    /// continuing it stops at each.
    pending: u32 = 0,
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
    /// Its own git config has a pull rebase, as `pull.rebase` set to true does, and not stash the
    /// changes: a pull rebases the current branch onto what it fetched, and git refuses it over a
    /// change of a file it tracks.
    pull_rebases: bool = false,
    /// The linked worktrees, by their paths: of a main worktree, each a repository of the world
    /// whose `main` is this one; empty for a linked one.
    worktrees: std.ArrayList([]const u8) = .empty,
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
};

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
        /// It applies, and adds the file `path`, which neither HEAD nor the working tree has.
        adds,
        /// It doesn't apply: the `git am` stops, and changes nothing.
        notApplied,
        /// It conflicts, as one applied with `--3way`.
        conflicts,
    },
    path: []const u8 = "",
};

/// The subject of a patch whose subject the fake has no other for.
pub const mailbox_patch = "Change from the mailbox";

/// The subject of a commit a rebase that applies patches picks, where the fake has no other for it.
pub const rebased_commit = "Change of the rebased branch";

pub const files = [_][]const u8{ "app.js", "notes.txt", "README.md", "src/main.zig" };

/// Files of names git and a shell must take as they are: with a space, quotes or a line end, not
/// in UTF-8, long, or differing from another by case only; and of kinds whose diff git answers
/// apart from the lines of text the fake counts (`Special`). A change from outside edits one now
/// and then.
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
    // A file that is no change has no changed lines: one changed again has its own number.
    var i: usize = 0;
    while (i < repo.edited.items.len) {
        if (changed(repo, repo.edited.items[i].path)) i += 1 else _ = repo.edited.orderedRemove(i);
    }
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
        .conflicts = try a.dupe(t.Conflict, repo.conflicts.items),
        .resolved = try resolvedOf(a, repo),
        .commits = commits,
        .totalCommits = mine.count(),
        .worktrees = try world.worktreesOf(a, repo),
        .remoteBranches = try remoteBranchesOf(a, repo),
        .branchCounts = if (tip) |head| try branchCountsOf(world, a, repo, head, mine) else &.{},
    };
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
            .deleted => .deleted,
            // Only a row of the changes view is conflicted or resolved.
            .conflicted, .resolved => unreachable,
        },
    };
    return changes;
}

/// The branch the rebase of `repo` that waits rebases, as git keeps it in `head-name`: the fake
/// keeps HEAD on the branch while it rebases. Null while none waits, and for one started on a
/// detached HEAD
/// (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
fn rebasedBranchOf(repo: *const Repo) ?[]const u8 {
    if (repo.operation != .rebase or eql(repo.branch, detached)) return null;
    return repo.branch;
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

/// HEAD of `repo` names `tip`: its branch is set to it, or, without one, HEAD itself.
pub fn setTip(world: *World, repo: *Repo, tip: []const u8) !void {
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

/// What a commit of `repo` holds whose changes are `committed`: the last commit's files, with
/// each changed one taken out or given a new content.
pub fn committedTree(world: *World, a: Allocator, repo: *Repo, committed: []const t.ChangedFile) ![]const Entry {
    const edits = try a.alloc(Edit, committed.len);
    for (edits, committed) |*e, change| e.* = .{ .path = change.path, .blob = switch (change.kind) {
        .deleted => null,
        .new, .modified => if (eql(change.path, ".gitignore")) try world.text(repo.ignored) else world.blob(),
        .conflicted, .resolved => unreachable,
    } };
    return edited(a, world.headTree(repo), edits);
}

/// A commit of `repo` of the changes `committed`, on HEAD and on `merged` where it ends a merge,
/// which HEAD names.
pub fn record(
    world: *World,
    a: Allocator,
    repo: *Repo,
    summary: []const u8,
    description: []const u8,
    committed: []const t.ChangedFile,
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
/// `origin`, else the first there is.
pub fn remoteOf(world: *const World, git: *GitDir, branch: ?[]const u8) ?*Link {
    _ = world;
    if (branch) |b| if (upstreamIn(git, b)) |up| if (linkNamed(git, up.remote)) |link| return link;
    if (linkNamed(git, "origin")) |link| return link;
    return if (git.remotes.items.len != 0) &git.remotes.items[0] else null;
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
    for (differing) |file| if (changeOf(repo, file.path)) |change| {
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
    world.dropHidden(repo, to.tree);
    if (branch) |name| {
        repo.branch = name;
        repo.detached_at = "";
    } else {
        repo.branch = detached;
        repo.detached_at = to.sha;
    }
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
/// each file that differs between them is a change against `to` as the working tree has it.
pub fn keepWorkingTree(world: *World, repo: *Repo, from: []const Entry, to: []const Entry) !void {
    const a = world.w();
    var differing: std.ArrayList([]const u8) = .empty;
    for (from) |entry| if (blobIn(to, entry.path) != entry.blob) try differing.append(a, entry.path);
    for (to) |entry| if (blobIn(from, entry.path) == null) try differing.append(a, entry.path);
    for (differing.items) |path| {
        const present = if (changeOf(repo, path)) |change| change.kind != .deleted else blobIn(from, path) != null;
        const tracked = blobIn(to, path) != null;
        const kind: ?t.ChangeKind = if (present and tracked)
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
    }
}

/// Takes the commit `merging` into HEAD of `repo` as `git merge` does: nothing where HEAD has
/// it, a fast-forward where HEAD has no commit of its own, else a merge, which may stop at a
/// conflict. A merge commit has `summary`; a squash commits the changes alone, as
/// "Squashed commit of the following:".
pub fn mergeIn(
    world: *World,
    a: Allocator,
    repo: *Repo,
    effect: M.Effect,
    merging: []const u8,
    named: []const u8,
    squash: bool,
    summary: []const u8,
) Error!void {
    // Already up to date: nothing changes, and what the index holds stays, though another git
    // holds its lock.
    if (tipOf(repo)) |ours| if (try world.isAncestor(a, merging, ours)) return;
    try world.indexFree(a, repo);
    const ours = tipOf(repo) orelse return world.moveTo(a, repo, merging, "merge");
    if (!squash and try world.isAncestor(a, ours, merging)) return world.moveTo(a, repo, merging, "merge");
    // A squash that conflicts waits as a merge, for a commit of one parent. Neither
    // overwrites a change of the working tree: git refuses first.
    if (world.conflicts(repo, effect, named)) {
        try world.untouched(repo, &.{conflicted}, "merge");
        const stopped = world.stop(repo, .merge, 0);
        repo.squashing = squash;
        if (!squash) repo.merge_head = world.commitOf(merging).?.sha;
        return stopped;
    }
    const base = try world.mergeBase(a, ours, merging);
    const head = world.commitOf(ours).?;
    const tree = try mergedTree(a, if (base) |b| b.tree else &.{}, head.tree, world.commitOf(merging).?.tree);
    try world.untouched(repo, try pathsOf(a, try diffTrees(a, head.tree, tree)), "merge");
    try world.identified(repo);
    var parents: std.ArrayList([]const u8) = .empty;
    try parents.append(a, head.sha);
    if (!squash) try parents.append(a, world.commitOf(merging).?.sha);
    const made = try world.makeCommit(.{
        .parents = parents.items,
        .tree = tree,
        .summary = if (squash) "Squashed commit of the following:" else summary,
        .author = world.madeBy(repo),
    });
    world.dropHidden(repo, tree);
    try world.setTip(repo, made.sha);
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

/// The file at `path` of the working tree of `repo` is written: a change, or a file `.gitignore`
/// leaves out that git doesn't track.
pub fn writeFile(world: *World, repo: *Repo, path: []const u8) !void {
    if (changeOf(repo, path)) |change| {
        // A file the index holds as it is differs from it again: by a line more, which the
        // index doesn't hold.
        const all = linesOf(repo, path);
        if (all.len == 0 and ownLines(path).len == 0) return;
        if (all.len == 0) return setLines(world.w(), &repo.edited, change.path, &.{1});
        if (stagedLines(repo, path).len != all.len) return;
        const more = all[all.len - 1] + 1;
        try setLines(world.w(), &repo.partly, change.path, all);
        remove(&repo.staged, path);
        try setLines(world.w(), &repo.edited, change.path, try joined(world.w(), all, &.{more}));
        return;
    }
    if (hasChange(repo.hidden.items, path)) return;
    const change: t.ChangedFile = .{ .path = try world.keep(path), .kind = world.written(repo, path) };
    try (if (change.kind == .new and ignoredBy(repo.ignored, path)) &repo.hidden else &repo.changes)
        .append(world.w(), change);
}

/// A `.gitignore` written with what the last commit holds, while the index holds nothing of it,
/// is no change: the fake knows the text of that file alone.
pub fn sameAsHead(world: *World, repo: *Repo, path: []const u8) void {
    if (!eql(path, ".gitignore") or !world.inHead(repo, path)) return;
    if (has(repo.staged.items, path) or linesIn(repo.partly.items, path) != null) return;
    if (eql(repo.ignored, world.headIgnored(repo))) unchange(repo, path);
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
    return world.inHead(repo, path) or has(repo.staged.items, path) or linesIn(repo.partly.items, path) != null;
}

pub fn changeOf(repo: *const Repo, path: []const u8) ?t.ChangedFile {
    for (repo.changes.items) |change| if (eql(change.path, path)) return change;
    return null;
}

/// How many changed lines the change of the file at `path` has.
pub fn linesOf(repo: *const Repo, path: []const u8) []const u32 {
    return linesIn(repo.edited.items, path) orelse ownLines(path);
}

/// Which changed lines of the file at `path` the index of `repo` holds: all of them where the
/// file was added whole.
pub fn stagedLines(repo: *const Repo, path: []const u8) []const u32 {
    if (has(repo.staged.items, path)) return linesOf(repo, path);
    return linesIn(repo.partly.items, path) orelse &.{};
}

/// The hunk of a change of `kind` with the changed lines `numbers`, as git reads it: the lines
/// of a new file, or of a deleted one, or removed and added lines, an odd number removed and an
/// even one added, between a first and a last line of context. A changed line says its number,
/// which a patch of it names (`numbersOf`).
pub fn hunksOf(a: Allocator, kind: t.ChangeKind, numbers: []const u32) ![]const t.DiffHunk {
    if (numbers.len == 0) return &.{};
    const lines = try a.alloc(t.DiffLine, if (kind == .modified) numbers.len + 2 else numbers.len);
    var old: u32 = 1;
    var new: u32 = 1;
    for (lines, 0..) |*line, i| {
        const edge = kind == .modified and (i == 0 or i == lines.len - 1);
        const number = if (edge) 0 else numbers[if (kind == .modified) i - 1 else i];
        const added = switch (kind) {
            .new => true,
            .deleted => false,
            .modified => number % 2 == 0,
            .conflicted, .resolved => unreachable,
        };
        line.* = if (edge)
            .{ .kind = .context, .oldLine = old, .newLine = new, .text = if (i == 0) "first" else "last" }
        else if (added)
            .{ .kind = .added, .newLine = new, .text = try a.print("new {d}", .{number}) }
        else
            .{ .kind = .removed, .oldLine = old, .text = try a.print("old {d}", .{number}) };
        if (line.oldLine != null) old += 1;
        if (line.newLine != null) new += 1;
    }
    const old_lines = old - 1;
    const new_lines = new - 1;
    const old_start: u32 = if (old_lines == 0) 0 else 1;
    const new_start: u32 = if (new_lines == 0) 0 else 1;
    return a.dupe(t.DiffHunk, &.{.{
        .header = try a.print("@@ -{d},{d} +{d},{d} @@", .{ old_start, old_lines, new_start, new_lines }),
        .oldStart = old_start,
        .oldLines = old_lines,
        .newStart = new_start,
        .newLines = new_lines,
        .lines = lines,
    }});
}

pub fn unchange(repo: *Repo, path: []const u8) void {
    remove(&repo.staged, path);
    forget(&repo.partly, path);
    forget(&repo.edited, path);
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

/// `base` with the changes of `commits`, oldest first, each file as the commit has it.
pub fn replayed(a: Allocator, base: []const Entry, commits: []const *const Commit) ![]const Entry {
    var tree = base;
    for (commits) |c| {
        const edits = try a.alloc(Edit, c.files.len);
        for (edits, c.files) |*e, file| e.* = .{ .path = file.path, .blob = blobIn(c.tree, file.path) };
        tree = try edited(a, tree, edits);
    }
    return tree;
}

/// What a merge of `theirs` into `ours` holds, from `base`, where neither stops at a conflict: a
/// file as the side that changed it has it, and as `theirs` has it where both did.
pub fn mergedTree(a: Allocator, base: []const Entry, ours: []const Entry, theirs: []const Entry) ![]const Entry {
    var edits: std.ArrayList(Edit) = .empty;
    for (theirs) |entry| if (blobIn(base, entry.path) != entry.blob) try edits.append(a, .{
        .path = entry.path,
        .blob = entry.blob,
    });
    for (base) |entry| {
        if (blobIn(theirs, entry.path) == null) try edits.append(a, .{ .path = entry.path, .blob = null });
    }
    return edited(a, ours, edits.items);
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

/// Which lines of a file a change has when nothing left others: the first two to four, by its path,
/// as of a file too long to diff and one not in UTF-8, which are text; none of a binary, an empty
/// file or one whose mode changed, the one of a link, and two of a submodule.
pub fn ownLines(path: []const u8) []const u32 {
    const first = [_]u32{ 1, 2, 3, 4 };
    if (specialOf(path)) |special| switch (special) {
        .binary, .empty, .mode => return &.{},
        .link => return first[0..1],
        .submodule => return first[0..2],
        .tooLong, .notUtf8 => {},
    };
    return first[0 .. 2 + @as(usize, @intCast(std.hash.Wyhash.hash(0, path) % 3))];
}

/// The numbers of the changed lines `hunks` hold, as the fake's diff names them ("new 2", "old
/// 3"), in ascending order; null where a changed line is not one of the fake's.
pub fn numbersOf(a: Allocator, hunks: []const t.DiffHunk) !?[]const u32 {
    var numbers: std.ArrayList(u32) = .empty;
    for (hunks) |hunk| for (hunk.lines) |line| {
        if (line.kind == .context) continue;
        const prefix = if (line.kind == .added) "new " else "old ";
        if (!std.mem.startsWith(u8, line.text, prefix)) return null;
        const n = std.fmt.parseInt(u32, line.text[prefix.len..], 10) catch return null;
        if (!hasNumber(numbers.items, n)) try numbers.append(a, n);
    };
    std.mem.sort(u32, numbers.items, {}, std.sort.asc(u32));
    return numbers.items;
}

pub fn hasNumber(numbers: []const u32, n: u32) bool {
    return std.mem.findScalar(u32, numbers, n) != null;
}

/// The numbers of `x` and of `y`, in ascending order.
pub fn joined(a: Allocator, x: []const u32, y: []const u32) ![]const u32 {
    var all: std.ArrayList(u32) = .empty;
    try all.appendSlice(a, x);
    for (y) |n| if (!hasNumber(x, n)) try all.append(a, n);
    std.mem.sort(u32, all.items, {}, std.sort.asc(u32));
    return all.items;
}

/// The numbers of `x` that `y` doesn't hold.
pub fn without(a: Allocator, x: []const u32, y: []const u32) ![]const u32 {
    var left: std.ArrayList(u32) = .empty;
    for (x) |n| if (!hasNumber(y, n)) try left.append(a, n);
    return left.items;
}

/// The lines `list` holds of the file at `path`, if it holds any.
pub fn linesIn(list: []const Lines, path: []const u8) ?[]const u32 {
    for (list) |lines| if (eql(lines.path, path)) return lines.numbers;
    return null;
}

/// `list` holds `numbers` of the file at `path`; both live as long as the list, in `a`.
pub fn setLines(a: Allocator, list: *std.ArrayList(Lines), path: []const u8, numbers: []const u32) !void {
    const kept = try a.dupe(u32, numbers);
    for (list.items) |*lines| if (eql(lines.path, path)) {
        lines.numbers = kept;
        return;
    };
    try list.append(a, .{ .path = path, .numbers = kept });
}

/// `list` holds nothing of the file at `path`.
pub fn forget(list: *std.ArrayList(Lines), path: []const u8) void {
    for (list.items, 0..) |lines, i| if (eql(lines.path, path)) {
        _ = list.orderedRemove(i);
        return;
    };
}
