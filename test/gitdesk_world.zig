//! GitDesk's `World` for the simulator (uim/docs/architecture.md, section
//! 5.1): a fake git that answers the effects the app core's steps ask for
//! from repositories in memory, the values a user could pick right now,
//! changes from outside the app, and the invariants that need the world.
//!
//! The fake git stands in for the executors. It answers each effect, each
//! about one git command, one read or one change of the saved state, and
//! acts on the repository of the call's subject or the one the effect
//! names, never on the current one. Like an executor, it reads what to do
//! from the effect's request alone, never from the call's request, params or
//! payload, and decides nothing that follows: which step comes next is the
//! app core's.
//!
//! It keeps git's graph (docs/adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md):
//! a commit names its parents and holds a tree of files, each with a number for its content; a
//! branch, a tag and a branch of a remote as the last fetch saw it name a commit; a remote is a
//! repository elsewhere with branches of its own. What git shows of a history, how far a branch is
//! ahead of its upstream and which commits a remote has are read from the graph.
//!
//! What the fake does at random comes from the seed the simulator starts the
//! session with (`begin`): the state it starts in, and whether a command
//! stops at a conflict, which it works out from the seed and what the command
//! names. So the steps of a session replay to the same course, in whatever
//! order its effects end. `disturb` draws from the generator of its step.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const invariants = @import("gitdesk_invariants.zig");
const App = gitdesk_app.App;
const M = gitdesk_app.M;
const t = gitdesk_app.t;
const Rt = gitdesk_app.Rt;
pub const S = uim.sim.Simulation(M);
const eql = gitdesk_app.eql;

/// Which content a file has, by a number: two files of one number hold the same content. The fake
/// holds the text of a `.gitignore` alone (`World.texts`).
const Blob = u32;

/// A file a commit holds.
const Entry = struct {
    path: []const u8,
    blob: Blob,
};

/// A file of a tree set to a content, or taken out where `blob` is null.
const Edit = struct {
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
    files: []const t.Change = &.{},

    fn merge(c: *const Commit) bool {
        return c.parents.len > 1;
    }
};

/// A name of a commit: a branch, a tag, or a branch of a remote as the last fetch saw it.
const Ref = struct {
    name: []const u8,
    sha: []const u8,
};

/// The upstream of a branch: the branch `merge` of the remote `remote`.
const Upstream = struct {
    branch: []const u8,
    remote: []const u8,
    merge: []const u8,
};

/// A remote as the config of a repository names it, with what the last fetch saw of its branches.
const Link = struct {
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
const GitDir = struct {
    /// In the order they were made.
    branches: std.ArrayList(Ref) = .empty,
    tags: std.ArrayList(Ref) = .empty,
    /// The stashes, the newest last: git keeps them one above the other, and a pop or a drop
    /// takes the newest.
    stashes: std.ArrayList(Stash) = .empty,
    remotes: std.ArrayList(Link) = .empty,
    upstreams: std.ArrayList(Upstream) = .empty,
};

/// Which lines of a file changed, by number, in ascending order.
const Lines = struct {
    path: []const u8,
    numbers: []const u32,
};

/// The changes of the working tree put away by a stash push.
const Stash = struct {
    /// As git lists them: the tracked files by path, then the untracked ones by path.
    files: std.ArrayList(t.Change) = .empty,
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
const author: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794920580, .offset = 60 };

/// Who wrote some commits of the history, and those made in a terminal: 2026-11-16 09:30 -0500.
const other_author: t.Author = .{
    .name = "Grace Hopper",
    .email = "grace@example.com",
    .time = 1794839400,
    .offset = -300,
};

pub const Repo = struct {
    /// Where it is on disk: this identifies it.
    path: []const u8,
    /// Its branches, tags, stashes and remotes, which the worktrees of a repository share
    /// (docs/adr/0118-the-fake-gits-linked-worktree-is-a-repository-its-main-one-lists.md).
    git: *GitDir,
    /// The branch HEAD names, which may have no commit yet; `detached` while HEAD names a commit.
    branch: []const u8 = "main",
    /// The commit HEAD names while it names no branch.
    detached_at: []const u8 = "",
    changes: std.ArrayList(t.Change) = .empty,
    /// The changed paths in the index.
    staged: std.ArrayList([]const u8) = .empty,
    /// Which lines a change of a file has changed, where a partial commit or discard left other
    /// than its own (`ownLines`)
    /// (docs/adr/0114-the-fake-git-counts-the-changed-lines-of-a-file.md,
    /// docs/adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md).
    edited: std.ArrayList(Lines) = .empty,
    /// Which changed lines of a file patches added to the index, of a file not in `staged`.
    partly: std.ArrayList(Lines) = .empty,
    /// The merge, rebase, cherry-pick or revert that waits, as git keeps it. Conflicted files
    /// without one are those a command left that is over, which the status names.
    operation: ?t.Operation = null,
    conflicts: std.ArrayList([]const u8) = .empty,
    /// Which side deleted a conflicted file, where one did, as git names the conflict: deleted by
    /// us or by them. A file not named here was changed by both, or added by both.
    deleted_by: std.ArrayList(DeletedBy) = .empty,
    /// The conflicted files that were resolved, which undoing brings back: git keeps what it needs
    /// for that until the index is set back.
    resolved: std.ArrayList([]const u8) = .empty,
    /// The files that a command which stopped at a conflict changed, and were unchanged before it:
    /// giving it up sets them back.
    applied: std.ArrayList([]const u8) = .empty,
    /// How many commits the rebase or cherry-pick in progress still has to apply: continuing it
    /// stops at each.
    pending: u32 = 0,
    /// The merge in progress is that of a pull.
    pulling: bool = false,
    /// The merge in progress is a squash merge, which makes a commit of one parent.
    squashing: bool = false,
    /// The commit the merge in progress brings, which its commit has as its second parent.
    merge_head: ?[]const u8 = null,
    /// What `.gitignore` at the top of its working tree holds.
    ignored: []const u8 = "",
    /// The files git doesn't track that `.gitignore` leaves out: no changes while it does.
    hidden: std.ArrayList(t.Change) = .empty,
    /// The name and email of its own git config, which its commits have; null for git's global one.
    local_identity: ?t.Identity = null,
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

const files = [_][]const u8{ "app.js", "notes.txt", "README.md", "src/main.zig" };

/// Files of names git and a shell must take as they are: with a space, quotes or a line end, not
/// in UTF-8, long, or differing from another by case only; and of kinds whose diff has no lines
/// of text the fake counts (`Special`). A change from outside edits one now and then.
const odd_files = [_][]const u8{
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
};

/// What a file of `odd_files` is beside text: a binary, whose diff says so and has no lines; an
/// empty one, and one whose mode changed, whose diff has no lines; a symbolic link, whose diff has
/// the one line of its target; a submodule, whose diff has the line of the commit it was at and
/// the one it is at.
const Special = enum { binary, empty, mode, link, submodule };

fn specialOf(path: []const u8) ?Special {
    const named = [_]struct { []const u8, Special }{
        .{ "logo.png", .binary },
        .{ "empty.txt", .empty },
        .{ "run.sh", .mode },
        .{ "link", .link },
        .{ "vendor/lib", .submodule },
    };
    for (named) |n| if (eql(n[0], path)) return n[1];
    return null;
}

/// The files of `odd_files` the first commit of the ordinary state's first repository holds
/// beside `committed_at_start`: a change of each is a modification.
const tracked_odd = [_][]const u8{ "logo.png", "run.sh", "vendor/lib" };

/// The files the first commit of the ordinary state's repositories adds: all of `files` but
/// `notes.txt`, which is new.
const committed_at_start = [_][]const u8{ "app.js", "README.md", "src/main.zig" };

/// Where a user could make or find a repository: one the world holds, a new one, and none.
const folders = [_][]const u8{ "/r/gitdesk-ux-test", "/work/new", "" };

/// A branch someone makes outside the app.
const outside_branch = "side";

/// What a detached HEAD is called as a branch, as the status of the executors calls it.
const detached = "HEAD";

/// A repository GitDesk knows whose folder is gone.
const gone = "/r/gone";

/// The URL of the remote of the ordinary state's first repository, which a remote set from
/// outside has too.
const demo_url = "https://example.com/ada/demo.git";

/// The file a command that stops at a conflict leaves conflicted, but for a stash pop, which
/// leaves those of the stash conflicted that it merges with other changes.
const conflicted = "app.js";

/// A conflicted file one side deleted, which has no version of that side.
const DeletedBy = struct {
    path: []const u8,
    side: enum { us, them },
};

/// What a command that stopped halfway left in a folder that holds no repository: nothing, or some
/// files, which a clone into it refuses.
const Leftover = enum { empty, half };

/// A folder that holds what a command left, and no repository.
const LeftFolder = struct {
    path: []const u8,
    what: Leftover,
};

/// Why the remote fails each command that reaches it, while it does.
const RemoteTrouble = enum {
    /// Its host is not found.
    unreachable_host,
    /// It refuses who asks.
    refuses,
};

/// Why every git command fails, while it does.
const GitTrouble = enum {
    /// There is no git where the app runs it.
    missing,
    /// The git there is too old for what the executors ask of it.
    too_old,
};

/// Why every command in a repository's folder fails, while it does.
const Away = enum {
    /// The folder is gone.
    gone,
    /// The folder is there, and is no repository.
    not_repository,
};

/// A commit about to be made: on `parents`, with `tree`.
const Made = struct {
    parents: []const []const u8 = &.{},
    tree: []const Entry,
    summary: []const u8,
    description: []const u8 = "",
    author: t.Author,
};

/// One commit of a history written again: `commit`, with the changes of `also`, oldest first,
/// taken into it.
const Rewrite = struct {
    commit: *const Commit,
    also: []const *const Commit = &.{},
};

/// The fake git, with the app core it is checked against.
pub const World = struct {
    /// Holds the repositories; freed with the world.
    arena: std.heap.ArenaAllocator,
    app: *App,
    /// The session's seed: what the fake does at random, it works out from it.
    seed: u64 = 0,
    /// The repositories on disk.
    repos: std.ArrayList(*Repo) = .empty,
    /// Every commit made, by its sha, and in the order they were made.
    commits: std.StringHashMapUnmanaged(*Commit) = .empty,
    made: std.ArrayList(*Commit) = .empty,
    /// The repositories elsewhere, by their URLs.
    remotes: std.ArrayList(*Remote) = .empty,
    /// What the `.gitignore` of a content holds.
    texts: std.AutoHashMapUnmanaged(Blob, []const u8) = .empty,
    /// The number of the next content a file is given.
    next_blob: Blob = 1,
    /// The folders a clone, a new repository or a worktree that failed left.
    leftovers: std.ArrayList(LeftFolder) = .empty,
    /// The working trees whose last status read failed: the core can't tell them from one whose
    /// folder is gone.
    unreadable: std.ArrayList([]const u8) = .empty,
    /// The causes that make the effects they touch fail each time, until `disturb` ends them
    /// (docs/adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md); those of one
    /// repository it holds itself.
    remote_trouble: ?RemoteTrouble = null,
    git_trouble: ?GitTrouble = null,
    /// The disk is full: what writes fails, and leaves what it did.
    disk_full: bool = false,
    /// The saved state: the repositories GitDesk knows, the current one, the names it shows
    /// some under and how it shows a diff.
    known: std.ArrayList([]const u8) = .empty,
    current: ?[]const u8 = null,
    aliases: std.ArrayList(t.RepositoryAlias) = .empty,
    diff: t.DiffSettings = .{ .layout = .unified, .hideWhitespace = false },
    /// The repositories that have another of their worktrees open, as the saved state keeps them.
    open_worktrees: std.ArrayList(t.RepositoryWorktree) = .empty,
    /// The app's settings, as the saved state keeps them.
    settings: t.StateSettings = .{},
    welcome_completed: bool = true,
    /// The name and email of git's global config, if it has them.
    identity: ?t.Identity = .{ .name = "Ada Lovelace", .email = "ada@example.com" },
    next_sha: u32 = 0x4e99f16,
    /// The number of the last tag or worktree made outside the app.
    made_outside: u32 = 0,
    /// The number of the last status snapshot.
    version: u64 = 0,
    /// Why the effect that runs failed.
    cause: []const u8 = "",
    /// The world's time, in milliseconds since 1970-01-01 00:00 UTC: when a fetch or a commit
    /// made now is made. It starts at the time Ada wrote her commits, and moves as a wall clock
    /// does each time a run of `Clock.Minute` asks for it, which posts it (`post`)
    /// (docs/adr/0158-a-source-posts-the-time-and-a-message-carries-none.md).
    now: i64,
    /// Whether a run of `Clock.Minute` was given the time yet.
    told: bool = false,
    /// An effect the simulator asked for runs: something outside may change between its stages
    /// (`midway`).
    in_flight: bool = false,

    const Failed = error{ Failed, Rejected };
    const Error = Failed || Allocator.Error;

    /// The ordinary state: two repositories, both known, the first with a
    /// history long enough to page. `begin` replaces it with the state of a seed.
    pub fn init(gpa: Allocator, app: *App) !World {
        var world: World = .{ .arena = .init(gpa), .app = app, .now = author.time * std.time.ms_per_s };
        errdefer world.arena.deinit();
        _ = try world.ordinary(false, 70);
        return world;
    }

    /// The session starts: the world is in the state `seed` gives it, and
    /// works out what it does at random from that seed.
    pub fn begin(world: *World, seed: u64) !void {
        var arena = world.arena;
        const app = world.app;
        _ = arena.reset(.free_all);
        // The commits of the state it starts in were made when Ada wrote hers.
        world.* = .{ .arena = arena, .app = app, .seed = seed, .now = author.time * std.time.ms_per_s };
        // One session in three starts in the ordinary state.
        var prng: std.Random.DefaultPrng = .init(seed);
        const r = prng.random();
        const varied = r.uintLessThan(u8, 3) != 0;
        // A repository that ignores files has its `.gitignore` from its first commit on.
        const ignoring = varied and one(r, 3);
        // Now and then a history of thousands of commits.
        const commits: usize = if (varied and one(r, 24)) 3000 else 70;
        const first = try world.ordinary(ignoring, commits);
        if (varied) try world.vary(first, r);
    }

    /// Builds the ordinary state, and returns its first repository: on `main`, which its remote
    /// has, with `feature-x` a commit ahead of it, published too, and `count` commits after the
    /// first.
    fn ordinary(world: *World, ignoring: bool, count: usize) !*Repo {
        const a = world.w();
        var start: std.ArrayList(Entry) = .empty;
        for (committed_at_start) |path| try start.append(a, .{ .path = path, .blob = world.blob() });
        const plain = try a.dupe(Entry, start.items);
        std.mem.sort(Entry, plain, {}, entryByPath);
        for (tracked_odd) |path| try start.append(a, .{ .path = path, .blob = world.blob() });
        if (ignoring) try start.append(a, .{ .path = ".gitignore", .blob = try world.text("*.log\n") });
        std.mem.sort(Entry, start.items, {}, entryByPath);
        const first = try world.add("/r/gitdesk-ux-test", start.items);
        if (ignoring) first.ignored = "*.log\n";
        for (0..count) |n| {
            const summary = try a.print("Commit {d}", .{n + 1});
            // Each changed one of the files the first commit added; the newest leave `app.js`, which
            // the working tree changes, so a commit among them is checked out with the change.
            const path = if (n + 10 < count)
                committed_at_start[n % committed_at_start.len]
            else
                committed_at_start[1 + n % 2];
            const made = try world.commitOn(first, summary, &.{path}, if (n % 3 == 1) other_author else author);
            // A release a few commits back.
            if (n + 4 == count) try setRef(a, &first.git.tags, "v1.0", made.sha);
        }
        const tip = tipOf(first).?;
        try setRef(a, &first.git.branches, "feature-x", tip);
        first.branch = "feature-x";
        _ = try world.commitOn(first, "Commit 1 of feature-x", &.{"README.md"}, other_author);
        first.branch = "main";
        try first.changes.append(a, .{ .path = "app.js", .kind = .modified });
        try first.changes.append(a, .{ .path = "notes.txt", .kind = .new });
        const origin = try world.makeRemote(demo_url);
        origin.declines = true;
        for ([_][]const u8{ "main", "feature-x" }) |branch| try world.published(first, "origin", demo_url, branch);
        try origin.tags.appendSlice(a, first.git.tags.items);
        // It was last fetched when Grace wrote her commits.
        first.fetched = other_author.time;
        const other = try world.add("/work/other", plain);
        try world.published(other, "origin", "https://example.com/ada/other.git", "main");
        try world.known.appendSlice(a, &.{ first.path, other.path });
        world.current = first.path;
        // Two linked worktrees, each at the newest commit without a branch.
        for ([_][]const u8{ "/r/wt-1", "/r/wt-2" }) |path| _ = try world.addWorktree(first, path, detached);
        return first;
    }

    /// `repo` has the remote `name` at `url`, whose branch `branch` is that of `repo`, and is its
    /// upstream, as after a clone or a push that published it.
    fn published(world: *World, repo: *Repo, name: []const u8, url: []const u8, branch: []const u8) !void {
        const a = world.w();
        const link = try world.linkFor(repo, name, url);
        const remote = try world.remoteOrNew(link.url);
        const sha = refIn(repo.git.branches.items, branch).?;
        try setRef(a, &remote.branches, branch, sha);
        try setRef(a, &link.tracking, branch, sha);
        if (link.head == null) link.head = remote.head;
        try world.setUpstream(repo, branch, name, branch);
    }

    /// The remote `name` of `repo`, which it has at `url` where it had none of that name.
    fn linkFor(world: *World, repo: *Repo, name: []const u8, url: []const u8) !*Link {
        if (linkNamed(repo.git, name)) |link| return link;
        try repo.git.remotes.append(world.w(), .{ .name = try world.keep(name), .url = try world.keep(url) });
        return &repo.git.remotes.items[repo.git.remotes.items.len - 1];
    }

    /// A linked worktree of `main` at `path`, with `branch` checked out, or the newest commit of
    /// `main` without one for `detached`. It shares the main one's branches, tags, stashes and
    /// remotes.
    fn addWorktree(world: *World, main: *Repo, path: []const u8, branch: []const u8) !*Repo {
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
    fn dropWorktree(world: *World, main: *Repo, path: []const u8) void {
        remove(&main.worktrees, path);
        for (world.repos.items, 0..) |repo, i| if (eql(repo.path, path)) {
            _ = world.repos.orderedRemove(i);
            return;
        };
    }

    /// The main worktree of `repo`: itself, or the one a linked worktree belongs to.
    fn mainOf(repo: *Repo) *Repo {
        return repo.main orelse repo;
    }

    /// The worktree of `main` that has `branch` checked out, by its path, if one has.
    fn checkedOutAt(world: *World, main: *Repo, branch: []const u8) ?[]const u8 {
        if (eql(main.branch, branch)) return main.path;
        for (main.worktrees.items) |path| if (world.find(path)) |linked| {
            if (eql(linked.branch, branch)) return linked.path;
        };
        return null;
    }

    /// Changes the ordinary state by the seed: the welcome and the identity,
    /// which repositories GitDesk knows, and what `repo`, the first of them,
    /// is in the middle of.
    fn vary(world: *World, repo: *Repo, r: std.Random) !void {
        const a = world.w();
        if (one(r, 3)) world.welcome_completed = false;
        // Without an identity, git makes no commit: one session in six has none.
        if (one(r, 6)) world.identity = null;
        switch (r.uintLessThan(u8, 8)) {
            0 => {
                world.known.clearRetainingCapacity();
                world.current = null;
            },
            1 => world.current = null,
            2 => world.current = world.repos.items[1].path,
            else => {},
        }
        if (one(r, 4)) {
            try world.known.insert(a, r.uintAtMost(usize, world.known.items.len), gone);
            if (one(r, 2)) world.current = gone;
        }

        if (one(r, 5)) {
            repo.git.remotes.clearRetainingCapacity();
            repo.git.upstreams.clearRetainingCapacity();
        }
        switch (r.uintLessThan(u8, 6)) {
            0, 1 => repo.branch = "feature-x",
            2 => {
                try setRef(a, &repo.git.branches, "topic", tipOf(repo).?);
                repo.branch = "topic";
            },
            3 => {
                repo.detached_at = tipOf(repo).?;
                repo.branch = detached;
            },
            else => {},
        }
        if (one(r, 2)) try setRef(a, &repo.git.branches, outside_branch, tipOf(repo).?);
        // A tag of a branch's name, on another commit, and a branch whose name differs from
        // another's by case only.
        if (one(r, 6)) try setRef(a, &repo.git.tags, "feature-x", world.back(repo, 3));
        if (one(r, 6)) try setRef(a, &repo.git.branches, "Feature-X", world.back(repo, 1));
        for (0..r.uintLessThan(u8, 4)) |n| {
            const summary = try a.print("Local commit {d}", .{n + 1});
            _ = try world.commitOn(repo, summary, &.{"src/main.zig"}, world.madeBy(repo));
        }
        // The remote's branch has commits the branch lacks, which a fetch saw, or one it didn't.
        if (world.upstreamRemote(repo)) |remote| switch (r.uintLessThan(u8, 4)) {
            0, 1 => {
                for (0..2) |n| try world.pushedElsewhere(remote, try a.print("Remote commit {d}", .{n + 1}), r);
                try world.fetchFrom(repo, world.remoteOf(repo.git, repo.branch).?);
            },
            2 => try world.pushedElsewhere(remote, "Remote commit", r),
            else => {},
        };
        // Releases: tags on some of the newest commits, which the remote has, but the newest now and
        // then.
        if (!one(r, 3)) {
            const newest = try world.walk(a, &.{tipOf(repo).?}, 0, 8);
            for (newest, 0..) |c, n| {
                if (one(r, 2)) try setRef(a, &repo.git.tags, try a.print("v1.{d}", .{8 - n}), c.sha);
            }
            if (world.remoteOf(repo.git, repo.branch)) |link| if (world.remoteAt(link.url)) |remote| {
                const tips = try refShas(a, remote.branches.items);
                const there = try world.reach(a, tips);
                for (repo.git.tags.items) |tag| {
                    if (world.holds(there, tag.sha)) try setRef(a, &remote.tags, tag.name, tag.sha);
                }
                if (one(r, 2)) for (newest) |c| {
                    const tag = tagOf(repo.git, c.sha) orelse continue;
                    dropRef(&remote.tags, tag);
                    break;
                };
            };
        }
        if (one(r, 2)) {
            // Now and then an older stash lies below it.
            if (one(r, 3)) try world.putAway(repo, &.{.{ .path = "notes.txt", .kind = .modified }});
            try world.putAway(repo, &.{.{ .path = "README.md", .kind = .modified }});
            // A commit since the stash changed the file the stash holds.
            if (one(r, 2)) _ = try world.commitOn(repo, "Edit the README", &.{"README.md"}, world.madeBy(repo));
        }
        if (one(r, 3)) while (repo.worktrees.items.len != 0) world.dropWorktree(repo, repo.worktrees.items[0]);
        switch (r.uintLessThan(u8, 6)) {
            0 => repo.changes.clearRetainingCapacity(),
            1 => try world.stopSomewhere(repo, r),
            else => {},
        }
        // A remote that is not called `origin`, or a second one: `upstream`, the repository it was
        // forked from, whose `main` has a commit `origin`'s lacks, and which `main` now and then
        // tracks.
        if (one(r, 4)) {
            if (linkNamed(repo.git, "origin")) |link| {
                link.name = "upstream";
                for (repo.git.upstreams.items) |*up| if (eql(up.remote, "origin")) {
                    up.remote = "upstream";
                };
            }
        } else if (repo.git.remotes.items.len != 0 and one(r, 4)) {
            const url = "https://example.com/grace/demo.git";
            const forked = try world.makeRemote(url);
            try setRef(a, &forked.branches, "main", refIn(repo.git.branches.items, "main").?);
            try world.pushedElsewhere(.{ .remote = forked, .branch = "main" }, "Commit upstream", r);
            try world.fetchFrom(repo, try world.linkFor(repo, "upstream", url));
            if (one(r, 2)) try world.setUpstream(repo, "main", "upstream", "main");
        }
        // The repository was left with a linked worktree open, which may be gone since.
        switch (r.uintLessThan(u8, 6)) {
            0 => if (repo.worktrees.items.len != 0)
                try world.open_worktrees.append(a, .{ .repository = repo.path, .worktree = repo.worktrees.items[0] }),
            1 => try world.open_worktrees.append(a, .{ .repository = repo.path, .worktree = "/r/wt-gone" }),
            else => {},
        }
        // The settings of the last session: one prompt turned off, or each of them, and how a branch
        // switch treats the changes.
        if (one(r, 2)) {
            const names = @typeInfo(t.StatePrompts).@"struct".field_names;
            const which = r.uintLessThan(usize, 2 * names.len);
            inline for (names, 0..) |name, i| {
                if (which == i or which >= names.len) @field(world.settings.prompts, name) = false;
            }
            world.settings.branchSwitchBehavior = @fromBackingInt(@intCast(r.uintLessThan(u8, 3)));
        }
        // The repository's own name and email.
        if (one(r, 4)) repo.local_identity = .{ .name = "Ada at work", .email = "ada@work.example.com" };
        // Now and then a cause that lasts is on from the start.
        if (one(r, 8)) world.toggleCause(repo, r.uintLessThan(u8, causes));
        // Now and then hundreds of branches or of changed files, or a repository without a commit
        // that is current.
        switch (r.uintLessThan(u8, 24)) {
            0 => {
                const newest = try world.walk(a, &.{tipOf(repo) orelse return}, 0, 60);
                for (0..300) |n| {
                    const name = try a.print("branch-{d}", .{n + 1});
                    try setRef(a, &repo.git.branches, name, newest[n % newest.len].sha);
                }
            },
            1 => for (0..300) |n| {
                const path = try a.print("generated/file-{d}.txt", .{n + 1});
                if (!changed(repo, path)) try repo.changes.append(a, .{ .path = path, .kind = .new });
            },
            2 => {
                const empty = try world.addEmpty("/r/empty");
                try world.known.append(a, empty.path);
                world.current = empty.path;
            },
            else => {},
        }
    }

    /// Someone pushed a commit to the branch of `remote` that the upstream names: by Grace, of a
    /// file drawn from `r`.
    fn pushedElsewhere(world: *World, remote: UpstreamRemote, summary: []const u8, r: std.Random) !void {
        const tip = refIn(remote.remote.branches.items, remote.branch) orelse return;
        const path = files[r.uintLessThan(usize, files.len)];
        const base = world.commitOf(tip).?;
        const tree = try edited(world.w(), base.tree, &.{.{ .path = path, .blob = world.blob() }});
        const made = try world.makeCommit(.{
            .parents = &.{base.sha},
            .tree = tree,
            .summary = summary,
            .author = world.at(other_author),
        });
        try setRef(world.w(), &remote.remote.branches, remote.branch, made.sha);
    }

    /// Someone pushed a commit by force to the branch `branch` of `remote`, in place of its newest:
    /// on that one's parents, by Grace.
    fn forcedElsewhere(world: *World, remote: *Remote, branch: []const u8) !void {
        const tip = world.commitOf(refIn(remote.branches.items, branch) orelse return).?;
        const tree = try edited(world.w(), tip.tree, &.{.{ .path = "README.md", .blob = world.blob() }});
        const made = try world.makeCommit(.{
            .parents = tip.parents,
            .tree = tree,
            .summary = "Rewritten elsewhere",
            .author = world.at(other_author),
        });
        try setRef(world.w(), &remote.branches, refName(remote.branches.items, branch).?, made.sha);
    }

    /// The remote changes by itself: a branch of it is pushed by force, deleted, or made, by the
    /// generator `r`. Its HEAD stays.
    fn remoteChanges(world: *World, remote: *Remote, r: std.Random) !void {
        const branches = remote.branches.items;
        switch (r.uintLessThan(u8, 3)) {
            0 => if (branches.len != 0) {
                try world.forcedElsewhere(remote, branches[r.uintLessThan(usize, branches.len)].name);
            },
            1 => if (branches.len != 0) {
                const gone_branch = branches[r.uintLessThan(usize, branches.len)].name;
                if (!eql(gone_branch, remote.head)) dropRef(&remote.branches, gone_branch);
            },
            else => if (refIn(branches, remote.head)) |tip| {
                world.made_outside += 1;
                const name = try world.w().print("elsewhere-{d}", .{world.made_outside});
                try setRef(world.w(), &remote.branches, name, tip);
            },
        }
    }

    /// Someone pushed the branch `branch` of the remote at `url` by force, as `forcedElsewhere`.
    pub fn forcePushedElsewhere(world: *World, url: []const u8, branch: []const u8) !void {
        try world.forcedElsewhere(world.remoteAt(url).?, branch);
    }

    /// A remote and one of its branches.
    const UpstreamRemote = struct { remote: *Remote, branch: []const u8 };

    /// The remote of the upstream of the current branch of `repo`, and its branch there.
    fn upstreamRemote(world: *World, repo: *Repo) ?UpstreamRemote {
        const up = upstreamIn(repo.git, repo.branch) orelse return null;
        const link = linkNamed(repo.git, up.remote) orelse return null;
        return .{ .remote = world.remoteAt(link.url) orelse return null, .branch = up.merge };
    }

    /// How many causes that last there are, which `toggleCause` numbers.
    const causes = 8;

    /// Where no cause that lasts is on, the one numbered `which` begins, the repository's of
    /// `repo`; where one is, it ends, and the folder that was gone comes back.
    fn toggleCause(world: *World, repo: *Repo, which: u8) void {
        const on = world.remote_trouble != null or world.git_trouble != null or world.disk_full or
            repo.locked or repo.away != null;
        if (on) {
            world.remote_trouble = null;
            world.git_trouble = null;
            world.disk_full = false;
            repo.locked = false;
            repo.away = null;
            return;
        }
        switch (which) {
            0 => world.remote_trouble = .unreachable_host,
            1 => world.remote_trouble = .refuses,
            2 => repo.locked = true,
            3 => world.disk_full = true,
            4 => world.git_trouble = .missing,
            5 => world.git_trouble = .too_old,
            6 => repo.away = .not_repository,
            else => repo.away = .gone,
        }
    }

    /// `repo` stops at a conflict of a merge, rebase, cherry-pick or revert, or one a stash pop
    /// left, which keeps the stash.
    fn stopSomewhere(world: *World, repo: *Repo, r: std.Random) !void {
        const operations = [_]t.Operation{ .merge, .rebase, .cherryPick, .revert, .conflictsLeft };
        const operation = operations[r.uintLessThan(usize, operations.len)];
        const pending: u32 = switch (operation) {
            .rebase, .cherryPick => r.uintLessThan(u32, 2),
            else => 0,
        };
        try world.stopAt(repo, operation, pending);
        if (operation == .conflictsLeft and repo.git.stashes.items.len == 0)
            try world.putAway(repo, &.{.{ .path = conflicted, .kind = .modified }});
    }

    /// True one time in `n`.
    fn one(r: std.Random, n: u8) bool {
        return r.uintLessThan(u8, n) == 0;
    }

    pub fn deinit(world: *World) void {
        world.arena.deinit();
        world.* = undefined;
    }

    fn w(world: *World) Allocator {
        return world.arena.allocator();
    }

    fn newSha(world: *World) ![]const u8 {
        defer world.next_sha += 1;
        return world.w().print("{x:0>7}", .{world.next_sha});
    }

    /// A content no file had.
    fn blob(world: *World) Blob {
        defer world.next_blob += 1;
        return world.next_blob;
    }

    /// The content of a `.gitignore` that holds `text`.
    fn text(world: *World, ignored: []const u8) !Blob {
        const made = world.blob();
        try world.texts.put(world.w(), made, try world.keep(ignored));
        return made;
    }

    /// `text`, for as long as the world lives.
    fn keep(world: *World, kept: []const u8) ![]const u8 {
        return world.w().dupe(u8, kept);
    }

    /// A repository at `path` on `main`, whose first commit holds `tree`, with no remote.
    fn add(world: *World, path: []const u8, tree: []const Entry) !*Repo {
        const repo = try world.addEmpty(path);
        const first = try world.makeCommit(.{ .tree = tree, .summary = "Initial commit", .author = world.at(author) });
        try setRef(world.w(), &repo.git.branches, "main", first.sha);
        return repo;
    }

    /// The repository elsewhere at `url`, with nothing on it.
    fn makeRemote(world: *World, url: []const u8) !*Remote {
        const remote = try world.w().create(Remote);
        remote.* = .{ .url = try world.keep(url) };
        try world.remotes.append(world.w(), remote);
        return remote;
    }

    fn remoteAt(world: *const World, url: []const u8) ?*Remote {
        for (world.remotes.items) |remote| if (eql(remote.url, url)) return remote;
        return null;
    }

    /// The repository elsewhere at `url`, which is made, with nothing on it, where there was none.
    fn remoteOrNew(world: *World, url: []const u8) !*Remote {
        return world.remoteAt(url) orelse world.makeRemote(url);
    }

    fn find(world: *World, path: []const u8) ?*Repo {
        for (world.repos.items) |repo| if (eql(repo.path, path)) return repo;
        return null;
    }

    /// A new repository at `path`, where there must be none yet: a clone of `source`, or one with
    /// a first commit.
    fn addNew(world: *World, path: []const u8, source: ?[]const u8) !*Repo {
        if (path.len == 0) return world.fail("no folder is named", .{});
        if (world.find(path) != null) return world.fail("{s} already holds a repository", .{path});
        // A linked worktree's folder holds its files, and a `.git` file that names the repository.
        for (world.repos.items) |repo| if (has(repo.worktrees.items, path))
            return world.fail("fatal: destination path '{s}' already exists and is not an empty directory.", .{path});
        // A clone refuses a folder a command left files in; `git init` makes a repository of any.
        if (source != null and world.leftAt(path) == .half)
            return world.fail("fatal: destination path '{s}' already exists and is not an empty directory.", .{path});
        world.forgetLeftover(path);
        const url = source orelse return world.addEmpty(path);
        return world.cloneOf(path, url);
    }

    /// A repository at `path` as `git init` makes it: on `main`, which has no commit yet.
    fn addEmpty(world: *World, path: []const u8) !*Repo {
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
    fn cloneOf(world: *World, path: []const u8, url: []const u8) !*Repo {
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

    fn fail(world: *World, comptime fmt: []const u8, args: anytype) Failed {
        world.cause = world.w().print(fmt, args) catch "out of memory";
        return error.Failed;
    }

    /// The working tree the app shows, the current repository's or a worktree open in it: what a
    /// user picks from, and what the file watcher watches.
    fn shownRepo(world: *World) ?*Repo {
        return world.find(world.app.workTree() orelse return null);
    }

    /// A number for the command `effect` that names `named` in `repo`, by the
    /// session's seed and the commit HEAD names: what such a command does at random it does again
    /// until the history changes, in whatever order the effects of a session end.
    fn chance(world: *const World, repo: *const Repo, effect: M.Effect, named: []const u8) u64 {
        var hasher: std.hash.Wyhash = .init(world.seed);
        hasher.update(@tagName(effect));
        hasher.update(named);
        hasher.update(tipOf(repo) orelse "");
        return hasher.final();
    }

    /// Does the command stop at a conflict? One in three does.
    fn conflicts(world: *const World, repo: *const Repo, effect: M.Effect, named: []const u8) bool {
        return world.chance(repo, effect, named) % 3 == 0;
    }

    /// A command stopped at a conflict: `repo` is in the middle of
    /// `operation`, which has `pending` more commits to apply. For
    /// `conflictsLeft` the command is over, and git keeps nothing of it.
    fn stopAt(world: *World, repo: *Repo, operation: t.Operation, pending: u32) !void {
        const a = world.w();
        repo.operation = if (operation == .conflictsLeft) null else operation;
        repo.pending = pending;
        repo.squashing = false;
        repo.merge_head = null;
        repo.conflicts.clearRetainingCapacity();
        repo.deleted_by.clearRetainingCapacity();
        repo.resolved.clearRetainingCapacity();
        repo.applied.clearRetainingCapacity();
        try repo.conflicts.append(a, conflicted);
        // Each way git names a conflict, by the seed: changed by both, or deleted by one side.
        switch (world.chance(repo, .@"Git.Status", @tagName(operation)) / 7 % 4) {
            0 => try repo.deleted_by.append(a, .{ .path = conflicted, .side = .us }),
            1 => try repo.deleted_by.append(a, .{ .path = conflicted, .side = .them }),
            else => {},
        }
        // The status names a conflicted file as modified, whichever side deleted it.
        if (!changed(repo, conflicted)) {
            try repo.changes.append(a, .{ .path = conflicted, .kind = .modified });
            try repo.applied.append(a, conflicted);
        }
    }

    /// The side of the conflicted file `path` of `repo` that was deleted, if one was.
    fn deletedBy(repo: *const Repo, path: []const u8) ?@FieldType(DeletedBy, "side") {
        for (repo.deleted_by.items) |d| if (eql(d.path, path)) return d.side;
        return null;
    }

    /// Does a pop of `stash` stop at a conflict in `file` of it? One time in three where the
    /// index or the commits since the stash, which changed `since`, changed the file too, if git
    /// tracks it.
    fn popConflicts(world: *const World, repo: *const Repo, since: []const t.Change, file: t.Change) bool {
        if (file.kind == .new) return false;
        if (!has(repo.staged.items, file.path) and !hasChange(since, file.path)) return false;
        return world.conflicts(repo, .@"Git.StashPop", file.path);
    }

    /// The command that runs stops at a conflict, as `stopAt` leaves it, and fails.
    fn stop(world: *World, repo: *Repo, operation: t.Operation, pending: u32) Error {
        world.stopAt(repo, operation, pending) catch |e| return e;
        return world.fail("CONFLICT (content): Merge conflict in {s}", .{conflicted});
    }

    /// The current branch of `repo` is rebased onto `branch`, which may stop at a conflict, and
    /// once more at its next commit. Changes git tracks make it refuse, untracked files don't. The
    /// commits the branch has that `branch` lacks are written again on top of it, oldest first,
    /// but those whose changes it has; a branch that has none is set to `branch`.
    fn rebaseOnto(world: *World, a: Allocator, repo: *Repo, effect: M.Effect, branch: []const u8) Error!void {
        try world.noRebase(repo);
        try world.noTrackedChanges(repo, "rebase");
        const onto = refIn(repo.git.branches.items, branch) orelse
            return world.fail("there is no branch named {s}", .{branch});
        const ours = tipOf(repo) orelse return world.fail("fatal: invalid upstream '{s}'", .{branch});
        if (try world.isAncestor(a, onto, ours)) return;
        if (try world.isAncestor(a, ours, onto)) return world.moveTo(a, repo, onto, "rebase");
        try world.identified(repo);
        const drawn = world.chance(repo, effect, branch);
        if (drawn % 3 == 0) return world.stop(repo, .rebase, @intCast(drawn / 3 % 2));
        const theirs = try world.reach(a, &.{onto});
        const mine = try world.walk(a, &.{ours}, 0, std.math.maxInt(usize));
        var parent = onto;
        var i = mine.len;
        while (i > 0) {
            i -= 1;
            const c = mine[i];
            if (theirs.has(c) or c.merge()) continue;
            const base = world.commitOf(parent).?;
            const tree = try replayed(a, base.tree, &.{c});
            if (sameTree(tree, base.tree)) continue;
            parent = (try world.makeCommit(.{
                .parents = &.{base.sha},
                .tree = tree,
                .summary = c.summary,
                .description = c.description,
                .author = c.author,
            })).sha;
        }
        try world.moveTo(a, repo, parent, "rebase");
    }

    /// Fails while `repo` has changes of files git tracks, in the index or beyond it, as a rebase
    /// does.
    fn noTrackedChanges(world: *World, repo: *const Repo, command: []const u8) Failed!void {
        for (repo.changes.items) |change| if (change.kind != .new or has(repo.staged.items, change.path)) {
            return world.fail("error: cannot {s}: You have unstaged changes.\nerror: Please commit or stash them.", .{
                command,
            });
        };
    }

    /// Fails while a rebase of `repo` waits or a file is conflicted: git starts no other rebase
    /// then. A cherry-pick or a revert that waits with nothing conflicted is no hindrance.
    fn noRebase(world: *World, repo: *const Repo) Failed!void {
        if (repo.operation == .rebase)
            return world.fail("fatal: It seems that there is already a rebase-merge directory", .{});
        try world.merged(repo);
    }

    /// Fails unless `repo` is at rest: git starts no merge, cherry-pick or revert while one of
    /// them, or a rebase, waits or a file is conflicted.
    fn atRest(world: *World, repo: *const Repo) Failed!void {
        if (repo.operation) |operation| return world.fail("a {t} is in progress", .{operation});
        try world.merged(repo);
    }

    /// Fails where git knows no one to write a commit of `repo` as: neither the repository's own
    /// config nor git's global one names someone.
    fn identified(world: *World, repo: *Repo) Failed!void {
        const who = mainOf(repo).local_identity orelse world.identity;
        if (who == null or who.?.name.len == 0)
            return world.fail("Author identity unknown\n\n*** Please tell me who you are.", .{});
    }

    /// Fails where a command that changes the files `paths` of `repo` would overwrite a change of
    /// one: git refuses, and changes nothing. `command` is the word git says it with.
    fn untouched(world: *World, repo: *const Repo, paths: []const []const u8, command: []const u8) Failed!void {
        for (paths) |path| if (changeOf(repo, path)) |change| {
            const untracked = change.kind == .new and !world.inIndex(repo, path);
            const which = if (untracked)
                "The following untracked working tree files"
            else
                "Your local changes to the following files";
            return world.fail("error: {s} would be overwritten by {s}:\n\t{s}\nAborting", .{ which, command, path });
        };
    }

    /// Why `repo` has conflicted files, as the status executor says it: the operation git keeps,
    /// else the conflicts a command left that is over.
    fn operationOf(repo: *const Repo) ?t.Operation {
        return repo.operation orelse if (repo.conflicts.items.len != 0) .conflictsLeft else null;
    }

    /// Fails while `repo` has conflicted files: git leaves no index that holds them.
    fn merged(world: *World, repo: *const Repo) Failed!void {
        if (repo.conflicts.items.len != 0) return world.fail("{s} needs merge", .{repo.conflicts.items[0]});
    }

    /// The place in `chain`, the commits HEAD continues newest first, of the oldest of the commits
    /// `named`, which a reorder or a squash writes again from: each must be a commit of it, and no
    /// commit from it on a merge. When the oldest is `kept`, the commit a reorder moves commits
    /// just after, it keeps its sha, and only those after it are written again.
    fn rewritable(
        world: *World,
        chain: []const *const Commit,
        named: []const []const u8,
        kept: ?[]const u8,
    ) Failed!usize {
        var oldest: usize = 0;
        for (named) |one_named| oldest = @max(oldest, placeIn(chain, one_named) orelse return world.fail(
            "{s} is not a commit of the current branch that can be written again",
            .{one_named},
        ));
        const keeps = if (kept) |onto| eql(chain[oldest].sha, onto) else false;
        for (chain[0 .. oldest + @intFromBool(!keeps)]) |c| if (c.merge())
            return world.fail("the commit {s} is a merge, and is not written again", .{c.sha});
        return oldest;
    }

    /// The history of `repo` that was `before`, newest first down to its first commit, is
    /// written again as `after`, which ends at the same first commit. Counted from the oldest,
    /// the commits that keep their place and their parent and take in nothing keep their sha, as
    /// git's rebase leaves them; the rest are written again, each with its own changes, and the
    /// branch names the newest.
    fn rewriteHistory(
        world: *World,
        a: Allocator,
        repo: *Repo,
        before: []const *const Commit,
        after: []const Rewrite,
    ) !void {
        var kept: usize = 0;
        while (kept < @min(before.len, after.len) and after[after.len - 1 - kept].also.len == 0 and
            before[before.len - 1 - kept] == after[after.len - 1 - kept].commit) kept += 1;
        var parent: ?[]const u8 = if (kept != 0) before[before.len - kept].sha else null;
        var i = after.len - kept;
        while (i > 0) {
            i -= 1;
            const step = after[i];
            const base: []const Entry = if (parent) |p| world.commitOf(p).?.tree else &.{};
            const taken = try a.alloc(*const Commit, step.also.len + 1);
            taken[0] = step.commit;
            @memcpy(taken[1..], step.also);
            const parents: []const []const u8 = if (parent) |p| try a.dupe([]const u8, &.{p}) else &.{};
            parent = (try world.makeCommit(.{
                .parents = parents,
                .tree = try replayed(a, base, taken),
                .summary = step.commit.summary,
                .description = step.commit.description,
                .author = step.commit.author,
            })).sha;
        }
        if (parent) |tip| try world.setTip(repo, tip);
    }

    /// A fresh status snapshot of `repo`, in `a`.
    pub fn status(world: *World, a: Allocator, repo: *Repo) !t.Status {
        world.version += 1;
        if (repo.read_at == null) repo.read_at = world.version;
        // A file that is no change has no changed lines: one changed again has its own number.
        var i: usize = 0;
        while (i < repo.edited.items.len) {
            if (changed(repo, repo.edited.items[i].path)) i += 1 else _ = repo.edited.orderedRemove(i);
        }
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
            .version = world.version,
            .repository = repo.path,
            .branch = repo.branch,
            .defaultBranch = try world.defaultOf(a, repo),
            .branches = try branchNames(a, repo),
            .published = try publishedOf(a, repo.git),
            .remote = link != null,
            .remoteName = if (link) |l| l.name else null,
            .ahead = ahead,
            .behind = behind,
            .unpushedTags = world.unpushedTags(repo, link, mine),
            .lastFetched = repo.fetched,
            .changes = try a.dupe(t.Change, repo.changes.items),
            .stash = repo.git.stashes.items.len != 0,
            .stashFiles = if (newestStash(repo)) |s| try a.dupe(t.Change, s.files.items) else &.{},
            .operation = operationOf(repo),
            .conflicts = try a.dupe([]const u8, repo.conflicts.items),
            .commits = commits,
            .totalCommits = mine.count(),
            .worktrees = try world.worktreesOf(a, repo),
        };
    }

    /// The branches of `repo`, as the status names them: a branch HEAD names without a commit
    /// first, then those git keeps.
    fn branchNames(a: Allocator, repo: *const Repo) ![]const []const u8 {
        var names: std.ArrayList([]const u8) = .empty;
        if (!eql(repo.branch, detached) and refIn(repo.git.branches.items, repo.branch) == null)
            try names.append(a, repo.branch);
        for (repo.git.branches.items) |ref| try names.append(a, ref.name);
        return names.items;
    }

    /// The branches whose upstream the last fetch saw on its remote.
    fn publishedOf(a: Allocator, git: *const GitDir) ![]const []const u8 {
        var names: std.ArrayList([]const u8) = .empty;
        for (git.branches.items) |ref| if (trackingOf(git, ref.name) != null) try names.append(a, ref.name);
        return names.items;
    }

    /// The default branch of `repo`: the one the HEAD of a remote names, `origin`'s first, which
    /// a clone and a fetch keep; else `main` or `master` if there is one, else the current branch,
    /// else the first there is.
    fn defaultOf(world: *const World, a: Allocator, repo: *const Repo) ![]const u8 {
        _ = world;
        var found: ?[]const u8 = null;
        for (repo.git.remotes.items) |link| if (link.head) |head| if (refIn(link.tracking.items, head) != null) {
            if (found == null or eql(link.name, "origin")) found = head;
        };
        if (found) |head| return head;
        const names = try branchNames(a, repo);
        for ([_][]const u8{ "main", "master" }) |usual| if (has(names, usual)) return usual;
        if (!eql(repo.branch, detached)) return repo.branch;
        return if (names.len != 0) names[0] else "main";
    }

    /// How many tags of the commits HEAD has the remote `link` lacks, by name: a push of the
    /// branch takes them along.
    fn unpushedTags(world: *World, repo: *const Repo, link: ?*Link, mine: Reached) u32 {
        const remote = world.remoteAt((link orelse return 0).url) orelse return 0;
        var count: u32 = 0;
        for (repo.git.tags.items) |tag| {
            if (world.holds(mine, tag.sha) and refIn(remote.tags.items, tag.name) == null) count += 1;
        }
        return count;
    }

    /// The worktrees of the repository of `repo`, as `git worktree list` lists them: the main one,
    /// then the linked ones.
    fn worktreesOf(world: *World, a: Allocator, repo: *Repo) ![]const t.WorktreeInfo {
        const main = mainOf(repo);
        var out: std.ArrayList(t.WorktreeInfo) = .empty;
        try out.append(a, infoOfWorktree(main));
        for (main.worktrees.items) |path| if (world.find(path)) |linked| try out.append(a, infoOfWorktree(linked));
        return out.items;
    }

    fn infoOfWorktree(repo: *const Repo) t.WorktreeInfo {
        return .{
            .path = repo.path,
            .branch = if (eql(repo.branch, detached)) null else repo.branch,
            .head = tipOf(repo),
            .main = repo.main == null,
        };
    }

    fn infoOf(a: Allocator, git: *const GitDir, commit: *const Commit, pushed: bool) !t.CommitInfo {
        var tags: std.ArrayList([]const u8) = .empty;
        for (git.tags.items) |tag| if (eql(tag.sha, commit.sha)) try tags.append(a, tag.name);
        std.mem.sort([]const u8, tags.items, {}, lessThan);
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

    fn commitOf(world: *const World, wanted: []const u8) ?*Commit {
        return world.commits.get(wanted);
    }

    /// The commit HEAD of `repo` names, if it names one.
    fn headCommit(world: *const World, repo: *const Repo) ?*Commit {
        return world.commitOf(tipOf(repo) orelse return null);
    }

    /// The files the commit HEAD of `repo` names holds: none on a branch without a commit.
    fn headTree(world: *const World, repo: *const Repo) []const Entry {
        return (world.headCommit(repo) orelse return &.{}).tree;
    }

    /// HEAD of `repo` names `tip`: its branch is set to it, or, without one, HEAD itself.
    fn setTip(world: *World, repo: *Repo, tip: []const u8) !void {
        if (eql(repo.branch, detached)) {
            repo.detached_at = tip;
        } else try setRef(world.w(), &repo.git.branches, repo.branch, tip);
    }

    /// The commit made of `made`, now, which the world keeps.
    fn makeCommit(world: *World, made: Made) !*Commit {
        const a = world.w();
        const parent_tree: []const Entry = if (made.parents.len != 0) world.commitOf(made.parents[0]).?.tree else &.{};
        const commit = try a.create(Commit);
        const parent_ids = try a.alloc(u32, made.parents.len);
        for (parent_ids, made.parents) |*id, p| id.* = world.commitOf(p).?.id;
        commit.* = .{
            .sha = try world.newSha(),
            .id = @intCast(world.made.items.len),
            .parent_ids = parent_ids,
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
    fn madeBy(world: *const World, repo: *Repo) t.Author {
        const who = mainOf(repo).local_identity orelse world.identity;
        return .{
            .name = if (who) |identity| identity.name else author.name,
            .email = if (who) |identity| identity.email else author.email,
            .time = world.seconds(),
            .offset = author.offset,
        };
    }

    /// `who`, writing now.
    fn at(world: *const World, who: t.Author) t.Author {
        var now = who;
        now.time = world.seconds();
        return now;
    }

    /// A commit of `repo` on HEAD, by `who`, that changes the files `paths`: each gets a new
    /// content, and one HEAD lacks is new. HEAD names it.
    fn commitOn(world: *World, repo: *Repo, summary: []const u8, paths: []const []const u8, who: t.Author) !*Commit {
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
    fn committedTree(world: *World, a: Allocator, repo: *Repo, committed: []const t.Change) ![]const Entry {
        const edits = try a.alloc(Edit, committed.len);
        for (edits, committed) |*e, change| e.* = .{ .path = change.path, .blob = switch (change.kind) {
            .deleted => null,
            .new, .modified => if (eql(change.path, ".gitignore")) try world.text(repo.ignored) else world.blob(),
        } };
        return edited(a, world.headTree(repo), edits);
    }

    /// A commit of `repo` of the changes `committed`, on HEAD and on `merged` where it ends a merge,
    /// which HEAD names.
    fn record(
        world: *World,
        a: Allocator,
        repo: *Repo,
        summary: []const u8,
        description: []const u8,
        committed: []const t.Change,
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
    fn reach(world: *const World, a: Allocator, tips: []const []const u8) !Reached {
        var seen: std.DynamicBitSetUnmanaged = try .initEmpty(a, world.made.items.len);
        var stack: std.ArrayList(u32) = .empty;
        for (tips) |tip| if (world.commitOf(tip)) |c| try stack.append(a, c.id);
        while (stack.pop()) |next| {
            if (seen.isSet(next)) continue;
            seen.set(next);
            for (world.made.items[next].parent_ids) |p| if (!seen.isSet(p)) try stack.append(a, p);
        }
        return .{ .bits = seen };
    }

    /// The commits reachable from some tips.
    const Reached = struct {
        bits: std.DynamicBitSetUnmanaged,

        fn has(r: Reached, c: *const Commit) bool {
            return c.id < r.bits.bit_length and r.bits.isSet(c.id);
        }

        fn count(r: Reached) u32 {
            return @intCast(r.bits.count());
        }
    };

    /// Whether `reached` holds the commit `wanted`.
    fn holds(world: *const World, reached: Reached, wanted: []const u8) bool {
        return reached.has(world.commitOf(wanted) orelse return false);
    }

    /// The commits reachable from `tips` in the order git's log shows them, after the first `skip`
    /// and at most `limit` of them: the newest first, and of those of one time, the one the walk
    /// reached first, a commit's first parent before its others.
    fn walk(world: *const World, a: Allocator, tips: []const []const u8, skip: usize, limit: usize) ![]const *Commit {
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
    fn byTime(a: Allocator, queue: *std.ArrayList(*Commit), c: *Commit) !void {
        const at_ = for (queue.items, 0..) |q, i| {
            if (q.time < c.time) break i;
        } else queue.items.len;
        try queue.insert(a, at_, c);
    }

    /// The commits HEAD continues, newest first: the first parent of each, down to a first commit.
    fn firstParents(world: *const World, a: Allocator, tip: ?[]const u8) ![]const *const Commit {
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
    fn isAncestor(world: *const World, a: Allocator, x: []const u8, y: []const u8) !bool {
        if (eql(x, y)) return true;
        return world.holds(try world.reach(a, &.{y}), x);
    }

    /// How many commits `mine` holds that `theirs` doesn't.
    fn countNotIn(mine: Reached, theirs: Reached) u32 {
        var count: u32 = 0;
        var it = mine.bits.iterator(.{});
        while (it.next()) |id| {
            if (id >= theirs.bits.bit_length or !theirs.bits.isSet(id)) count += 1;
        }
        return count;
    }

    /// The newest commit `x` and `y` both descend from, if there is one.
    fn mergeBase(world: *const World, a: Allocator, x: []const u8, y: []const u8) !?*Commit {
        const of_x = try world.reach(a, &.{x});
        for (try world.walk(a, &.{y}, 0, std.math.maxInt(usize))) |c| if (of_x.has(c)) return c;
        return null;
    }

    /// The commits the branches of the remotes of `git` name, as the last fetch saw them.
    fn trackingTips(world: *const World, a: Allocator, git: *const GitDir) ![]const []const u8 {
        _ = world;
        var tips: std.ArrayList([]const u8) = .empty;
        for (git.remotes.items) |link| for (link.tracking.items) |ref| try tips.append(a, ref.sha);
        return tips.items;
    }

    /// The remote fetch, pull and push of `branch` use: the one its upstream is on, else
    /// `origin`, else the first there is.
    fn remoteOf(world: *const World, git: *GitDir, branch: ?[]const u8) ?*Link {
        _ = world;
        if (branch) |b| if (upstreamIn(git, b)) |up| if (linkNamed(git, up.remote)) |link| return link;
        if (linkNamed(git, "origin")) |link| return link;
        return if (git.remotes.items.len != 0) &git.remotes.items[0] else null;
    }

    /// The upstream of `branch` is the branch `merge` of the remote `remote`.
    fn setUpstream(world: *World, repo: *Repo, branch: []const u8, remote: []const u8, merge: []const u8) !void {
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
    fn moveTo(world: *World, a: Allocator, repo: *Repo, target: []const u8, command: []const u8) Error!void {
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
    fn checkout(world: *World, a: Allocator, repo: *Repo, target: []const u8, branch: ?[]const u8) Error!void {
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
    fn dropHidden(world: *World, repo: *Repo, tree: []const Entry) void {
        _ = world;
        var i: usize = 0;
        while (i < repo.hidden.items.len) {
            if (blobIn(tree, repo.hidden.items[i].path) != null) _ = repo.hidden.orderedRemove(i) else i += 1;
        }
    }

    /// HEAD of `repo` moved from a commit of `from` to one of `to` and the working tree stayed:
    /// each file that differs between them is a change against `to` as the working tree has it.
    fn keepWorkingTree(world: *World, repo: *Repo, from: []const Entry, to: []const Entry) !void {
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
    fn mergeIn(
        world: *World,
        a: Allocator,
        repo: *Repo,
        effect: M.Effect,
        merging: []const u8,
        named: []const u8,
        squash: bool,
        summary: []const u8,
    ) Error!void {
        const ours = tipOf(repo) orelse return world.moveTo(a, repo, merging, "merge");
        if (try world.isAncestor(a, merging, ours)) {
            // Already up to date. A squash merge then commits what the index holds, as the
            // executor does, with no message git wrote, which git refuses.
            if (squash and (repo.staged.items.len != 0 or repo.partly.items.len != 0))
                return world.fail("Aborting commit due to empty commit message.", .{});
            return;
        }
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
    fn into(a: Allocator, repo: *const Repo) ![]const u8 {
        if (eql(repo.branch, "main") or eql(repo.branch, "master")) return "";
        return a.print(" into {s}", .{repo.branch});
    }

    /// The newest stash of `repo`, which a pop or a drop takes.
    fn newestStash(repo: *Repo) ?*Stash {
        const stashes = repo.git.stashes.items;
        if (stashes.len == 0) return null;
        return &stashes[stashes.len - 1];
    }

    /// The newest stash of `repo` is popped or dropped; the one below it, if any, is the newest.
    fn dropStash(world: *World, repo: *Repo) Failed!void {
        if (repo.git.stashes.pop() == null) return world.fail("No stash entries found.", .{});
    }

    /// `changes` are put away on a new stash of `repo`, as git lists them: those git tracks by
    /// path, then the untracked ones by path.
    fn putAway(world: *World, repo: *Repo, changes: []const t.Change) !void {
        const a = world.w();
        var stash: Stash = .{ .ignored = repo.ignored, .base = tipOf(repo) orelse "" };
        for ([_]bool{ false, true }) |untracked_part| for (changes) |file| {
            const untracked = file.kind == .new and !world.inIndex(repo, file.path);
            if (untracked == untracked_part) try stash.files.append(a, file);
        };
        const tracked = for (stash.files.items, 0..) |file, i| {
            if (file.kind == .new and !world.inIndex(repo, file.path)) break i;
        } else stash.files.items.len;
        for (stash.files.items[0..tracked]) |file| if (file.kind == .new) try stash.added.append(a, file.path);
        std.mem.sort(t.Change, stash.files.items[0..tracked], {}, byPath);
        std.mem.sort(t.Change, stash.files.items[tracked..], {}, byPath);
        try repo.git.stashes.append(a, stash);
    }

    // ---- the executor ----

    /// Runs the effect `job` waits for, the way its executor does.
    /// Whether `effect` reads the repository, or changes nothing a status holds: the saved state,
    /// git's config and the platform.
    fn keepsStatus(effect: M.Effect) bool {
        return switch (effect) {
            .@"Git.Status", .@"Git.Diff", .@"Git.Log", .@"Git.Compare", .@"Git.TopLevel" => true,
            .@"Git.RepositorySettings", .@"Git.Identity", .@"Git.SetGlobalConfig" => true,
            .@"State.Read", .@"State.Welcomed", .@"State.Open", .@"State.Forget", .@"State.Rename" => true,
            .@"State.ShowDiffs", .@"State.Settings", .@"State.PromptOff" => true,
            .@"Clipboard.Copy", .@"External.Open", .@"Notifications.RequestPermission" => true,
            .@"Updates.Check", .@"CLI.Install", .@"Folder.Trash" => true,
            else => false,
        };
    }

    /// An effect that changes what a status holds is about to change the repository of the
    /// call's subject: the status read since is no longer its.
    fn changing(world: *World, effect: M.Effect, subject: ?M.Subject) void {
        if (keepsStatus(effect)) return;
        const path = (subject orelse return).repository orelse return;
        if (world.find(path)) |repo| world.sharersChanged(repo, false);
    }

    /// What the worktrees of the repository of `repo` share may have changed: the status read
    /// of each since is no longer its. Where `outside` says a change from outside made it, `repo`
    /// reports its status, and the others are told by their file watchers, which watch the git
    /// folders they share.
    fn sharersChanged(world: *World, repo: *Repo, outside: bool) void {
        for (world.repos.items) |other| if (other.git == repo.git) {
            if (outside and other == repo) continue;
            other.read_at = null;
            if (outside) other.changed_outside = true;
        };
    }

    pub fn execute(world: *World, a: Allocator, comptime effect: M.Effect, job: *S.Job) !M.ResultOf(effect) {
        const request = @field(job.request.effect.?, @tagName(effect));
        world.changing(effect, job.request.subject);
        if (try world.lasting(a, effect, request, job.request.subject, job)) |cause| {
            if (effect == .@"Git.Status") try world.unread(request.repository);
            return job.fail(.@"Git.Failed", cause);
        }
        world.in_flight = true;
        defer world.in_flight = false;
        // Something outside may change the repository once the command started.
        if (comptime !keepsStatus(effect)) if (job.request.subject) |s| if (s.repository) |path| {
            if (world.find(path)) |repo| try world.midway(a, repo, effect, 0);
        };
        const ran = world.run(a, effect, request, job.request.subject);
        world.in_flight = false;
        try world.settleSubject(job.request.subject);
        return ran catch |e| return switch (e) {
            error.Failed => job.fail(.@"Git.Failed", world.cause),
            error.Rejected => job.fail(.@"Git.PushRejected", "the remote has newer commits"),
            else => |other| other,
        };
    }

    /// Why `effect` with `request` fails, as git words it, where a cause that lasts touches it: null
    /// where none does. A write the full disk fails leaves what it did, as one the simulator fails
    /// does (`leaveWork`), by the seed, where it is the effect of the simulator's `job`.
    fn lasting(
        world: *World,
        a: Allocator,
        comptime effect: M.Effect,
        request: M.RequestOf(effect),
        subject: ?M.Subject,
        job: ?*S.Job,
    ) !?[]const u8 {
        const repo: ?*Repo = if (subject) |s| if (s.repository) |path| world.find(path) else null else null;
        const name = @tagName(effect);
        const of_git = comptime std.mem.startsWith(u8, name, "Git.");
        if (of_git) if (world.git_trouble) |trouble| return switch (trouble) {
            .missing => "git was not found at /usr/bin/git",
            .too_old => "error: unknown option `end-of-options'",
        };
        // The repository the effect runs in: the subject's, or the one a status reads.
        const in: ?*Repo = if (effect == .@"Git.Status") world.find(request.repository) else repo;
        const in_folder = of_git or comptime std.mem.startsWith(u8, name, "File.");
        if (in_folder) if (in) |r| if (r.away) |away| {
            if (away == .gone) return try a.print("git could not be started in {s}: it doesn't exist", .{r.path});
            if (of_git) return "fatal: not a git repository (or any of the parent directories): .git";
        };
        const reaches_remote = switch (effect) {
            .@"Git.Fetch", .@"Git.Pull", .@"Git.Push", .@"Git.Clone" => true,
            .@"Git.BranchDelete" => request.deleteRemote and repo != null and
                trackingOf(repo.?.git, request.branch) != null,
            else => false,
        };
        if (reaches_remote) if (world.remote_trouble) |trouble| {
            const url = if (effect == .@"Git.Clone")
                request.source
            else if (repo) |r| if (world.remoteOf(r.git, null)) |link| link.url else "" else "";
            return switch (trouble) {
                .unreachable_host => try a.print("fatal: unable to access '{s}/': Could not resolve host", .{url}),
                .refuses => try a.print(
                    "remote: Permission denied.\nfatal: unable to access '{s}/': The requested URL returned error: 403",
                    .{url},
                ),
            };
        };
        const writes_index = switch (effect) {
            .@"Git.Add", .@"Git.ResetIndex", .@"Git.Apply", .@"Git.Commit", .@"Git.ResetHard" => true,
            .@"Git.ResetMixed", .@"Git.RestoreFile", .@"Git.Switch", .@"Git.CheckoutDetached" => true,
            .@"Git.Merge", .@"Git.Rebase", .@"Git.CherryPick", .@"Git.Revert", .@"Git.Pull" => true,
            .@"Git.StashPush", .@"Git.StashPop", .@"Git.ResolveFile", .@"Git.Continue", .@"Git.Abort" => true,
            .@"Git.Reorder", .@"Git.Squash", .@"Git.BranchDelete" => true,
            else => false,
        };
        if (writes_index) if (repo) |r| if (r.locked)
            return try a.print("fatal: Unable to create '{s}/.git/index.lock': File exists.", .{r.path});
        const writes = switch (effect) {
            .@"State.Read", .@"Git.Identity", .@"Git.RepositorySettings" => false,
            .@"Clipboard.Copy", .@"External.Open", .@"Notifications.RequestPermission" => false,
            .@"Updates.Check", .@"CLI.Install", .@"Folder.Trash" => false,
            .@"Git.Status", .@"Git.Diff", .@"Git.Log", .@"Git.Compare", .@"Git.TopLevel" => false,
            else => true,
        };
        if (writes and world.disk_full) {
            var hasher: std.hash.Wyhash = .init(world.seed);
            hasher.update(name);
            hasher.update(std.mem.asBytes(&world.version));
            var prng: std.Random.DefaultPrng = .init(hasher.final());
            const cause = "No space left on device";
            const failure: S.Rt.OpError = .{ .name = .@"Git.Failed", .cause = cause };
            if (job) |j| try world.leaveWork(a, effect, j, failure, prng.random());
            return cause;
        }
        return null;
    }

    /// What the effect `job` waits for left, which the simulator fails with `failure` or whose call
    /// it cancels (docs/adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md). An
    /// effect that changes things has stages, and what it left is drawn among them: nothing, all
    /// of it, or what a command that stops halfway leaves. One that only reads leaves nothing.
    pub fn leaveWork(
        world: *World,
        a: Allocator,
        comptime effect: M.Effect,
        job: *S.Job,
        failure: S.Rt.OpError,
        random: std.Random,
    ) !void {
        const request = @field(job.request.effect.?, @tagName(effect));
        const subject = job.request.subject;
        world.changing(effect, subject);
        const repo: ?*Repo = if (subject) |s| if (s.repository) |path| world.find(path) else null else null;
        switch (effect) {
            .@"Git.Status" => try world.unread(request.repository),
            .@"Git.Diff", .@"Git.Log", .@"Git.Compare", .@"Git.TopLevel" => {},
            .@"Git.RepositorySettings", .@"Git.Identity", .@"State.Read" => {},
            .@"Clipboard.Copy", .@"External.Open", .@"Notifications.RequestPermission" => {},
            .@"Updates.Check", .@"CLI.Install", .@"Folder.Trash" => {},
            // The saved state takes the place of the old one only once it is written whole, as
            // the store renames it into place: a write that failed leaves the old one.
            .@"State.Welcomed", .@"State.Open", .@"State.Forget", .@"State.Rename" => {},
            .@"State.ShowDiffs", .@"State.Settings", .@"State.PromptOff" => {},
            // The repository's own name set, and not its email: git sets one at a time.
            .@"Git.SetLocalConfig" => if (repo) |r| if (request.identity) |who| if (random.boolean()) {
                const main = mainOf(r);
                main.local_identity = .{
                    .name = try world.keep(who.name),
                    .email = if (main.local_identity) |was| was.email else "",
                };
            },
            // A commit a hook refused: the index stays as it was. git applies a patch whole or not
            // at all, and a file restored is one file.
            .@"Git.Commit", .@"Git.Apply", .@"Git.RestoreFile", .@"Git.ResolveFile" => {},
            // A clone or a new repository whose folder is there, empty or half filled. A cancelled
            // clone's folder goes, as the executor deletes it.
            .@"Git.Clone", .@"Git.Init" => if (failure.name != .Cancelled) switch (random.uintLessThan(u8, 3)) {
                0 => {},
                1 => try world.leave(request.path, .empty),
                else => if (effect == .@"Git.Clone") try world.leave(request.path, .half),
            },
            // A worktree whose folder is there, which git doesn't list.
            .@"Git.WorktreeAdd" => if (random.boolean()) try world.leave(request.path, .half),
            // A fetch that got the remote's commits, and a pull that fetched and merged nothing.
            .@"Git.Fetch", .@"Git.Pull" => if (repo) |r| if (world.remoteOf(r.git, request.branch)) |link| {
                if (random.boolean()) try world.fetchNow(r, link);
            },
            // A push that sent the tags and not the branch.
            .@"Git.Push" => if (repo) |r| if (world.remoteOf(r.git, request.branch)) |link| if (random.boolean()) {
                if (world.remoteAt(link.url)) |remote| if (refIn(r.git.branches.items, request.branch)) |tip| {
                    _ = try world.sendTags(a, r, remote, tip);
                };
            },
            // A discard that reached some of its files: the index is that of the last commit.
            .@"Git.ResetHard", .@"Git.Clean" => if (repo) |r| {
                var i: usize = 0;
                while (i < r.changes.items.len) {
                    const change = r.changes.items[i];
                    const untracked = change.kind == .new and !world.inIndex(r, change.path);
                    const named = if (effect == .@"Git.Clean")
                        untracked and (request.path == null or eql(request.path.?, change.path))
                    else
                        !untracked;
                    if (named and random.boolean()) unchange(r, change.path) else i += 1;
                }
                if (effect == .@"Git.ResetHard") resetIndex(r);
            },
            // A stash pop that brought back some of its files and kept the stash.
            .@"Git.StashPop" => if (repo) |r| if (newestStash(r)) |stash| {
                const brought_back = random.uintLessThan(usize, stash.files.items.len + 1);
                for (stash.files.items[0..brought_back]) |file| {
                    if (!changed(r, file.path)) try r.changes.append(world.w(), file);
                }
            },
            // A stash made, with the changes still in the working tree.
            .@"Git.StashPush" => if (repo) |r| if (random.boolean() and r.changes.items.len != 0 and tipOf(r) != null) {
                try world.putAway(r, r.changes.items);
            },
            // A cherry-pick that picked the first commit and waits with the rest.
            .@"Git.CherryPick" => if (repo) |r| if (random.boolean() and request.shas.len > 1) {
                const first: M.RequestOf(effect) = .{ .shas = request.shas[0..1], .branch = request.branch };
                world.run(a, effect, first, subject) catch |e| switch (e) {
                    error.Failed, error.Rejected => return world.settleSubject(subject),
                    else => |other| return other,
                };
                if (r.operation == null) {
                    r.operation = .cherryPick;
                    r.pending = 0;
                }
            },
            // A rebase that applied its commits and waits, for a continue to end it.
            .@"Git.Rebase", .@"Git.Reorder", .@"Git.Squash", .@"Git.Merge" => if (repo) |r| if (random.boolean()) {
                const rebases = switch (effect) {
                    .@"Git.Merge" => request.strategy == .rebase,
                    else => true,
                };
                world.run(a, effect, request, subject) catch |e| switch (e) {
                    error.Failed, error.Rejected => return world.settleSubject(subject),
                    else => |other| return other,
                };
                if (rebases and r.operation == null and r.conflicts.items.len == 0) {
                    r.operation = .rebase;
                    r.pending = 0;
                }
            },
            // The remote's branch deleted, and the local one kept.
            .@"Git.BranchDelete" => if (repo) |r| switch (random.uintLessThan(u8, 3)) {
                0 => {},
                1 => if (request.deleteRemote) if (upstreamIn(r.git, request.branch)) |up| {
                    if (linkNamed(r.git, up.remote)) |link| if (world.remoteAt(link.url)) |remote| {
                        dropRef(&remote.branches, up.merge);
                        dropRef(&link.tracking, up.merge);
                    };
                },
                else => try world.allOf(a, effect, request, subject),
            },
            // Done whole, or not at all: the saved state is written whole or not at all.
            else => if (random.boolean()) try world.allOf(a, effect, request, subject),
        }
        try world.settleSubject(subject);
    }

    /// `effect` did all it does, though it is reported as failed.
    fn allOf(
        world: *World,
        a: Allocator,
        comptime effect: M.Effect,
        request: M.RequestOf(effect),
        subject: ?M.Subject,
    ) !void {
        _ = world.run(a, effect, request, subject) catch |e| switch (e) {
            error.Failed, error.Rejected => {},
            else => |other| return other,
        };
    }

    /// The last status read of the working tree at `path` failed.
    fn unread(world: *World, path: []const u8) !void {
        if (!has(world.unreadable.items, path)) try world.unreadable.append(world.w(), try world.keep(path));
    }

    /// A folder at `path` holds no repository, but what a command left there.
    fn leave(world: *World, path: []const u8, what: Leftover) !void {
        if (path.len == 0 or world.find(path) != null) return;
        for (world.leftovers.items) |*known| if (eql(known.path, path)) {
            known.what = what;
            return;
        };
        try world.leftovers.append(world.w(), .{ .path = try world.keep(path), .what = what });
    }

    /// What a command left in the folder at `path`, if it left one.
    fn leftAt(world: *const World, path: []const u8) ?Leftover {
        for (world.leftovers.items) |known| if (eql(known.path, path)) return known.what;
        return null;
    }

    fn forgetLeftover(world: *World, path: []const u8) void {
        for (world.leftovers.items, 0..) |known, i| if (eql(known.path, path)) {
            _ = world.leftovers.orderedRemove(i);
            return;
        };
    }

    /// What `.gitignore` of the repository of the call's subject holds follows the file (`settle`).
    fn settleSubject(world: *World, subject: ?M.Subject) !void {
        const path = (subject orelse return).repository orelse return;
        try world.settle(world.find(path) orelse return);
    }

    /// The saved state names no worktree open in `repository`.
    fn forgetOpenWorktree(world: *World, repository: []const u8) void {
        for (world.open_worktrees.items, 0..) |open, i| if (eql(open.repository, repository)) {
            _ = world.open_worktrees.orderedRemove(i);
            return;
        };
    }

    /// The repository of the call's subject, which must be on disk.
    fn subjectRepo(world: *World, subject: ?M.Subject) Failed!*Repo {
        const path = (subject orelse return world.fail("no repository is open", .{})).repository orelse
            return world.fail("no repository is open", .{});
        return world.find(path) orelse world.fail("{s} is no longer there", .{path});
    }

    /// The branch `name` of `repo`, as the world keeps its name; one only a remote has is made
    /// here, with its upstream there, as git's switch does for one remote that has it.
    fn branchFor(world: *World, repo: *Repo, name: []const u8) !?[]const u8 {
        if (refName(repo.git.branches.items, name)) |kept| return kept;
        var found: ?struct { *Link, []const u8 } = null;
        for (repo.git.remotes.items) |*link| if (refIn(link.tracking.items, name)) |tip| {
            if (found != null) return null;
            found = .{ link, tip };
        };
        const link, const tip = found orelse return null;
        const kept = try world.keep(name);
        try setRef(world.w(), &repo.git.branches, kept, tip);
        try world.setUpstream(repo, kept, link.name, kept);
        return kept;
    }

    fn run(
        world: *World,
        a: Allocator,
        comptime effect: M.Effect,
        request: M.RequestOf(effect),
        subject: ?M.Subject,
    ) Error!M.ResultOf(effect) {
        switch (effect) {
            // ---- the saved state and git's global config ----
            .@"State.Read" => return .{
                .welcomeCompleted = world.welcome_completed,
                .repositories = try a.dupe([]const u8, world.known.items),
                .current = world.current,
                .aliases = try a.dupe(t.RepositoryAlias, world.aliases.items),
                .diff = world.diff,
                .worktrees = try a.dupe(t.RepositoryWorktree, world.open_worktrees.items),
                .settings = world.settings,
            },
            .@"State.Welcomed" => world.welcome_completed = true,
            .@"State.Open" => {
                const repo = world.find(request.repository) orelse
                    return world.fail("{s} is not a repository", .{request.repository});
                if (!has(world.known.items, repo.path)) try world.known.append(world.w(), repo.path);
                world.current = repo.path;
                world.forgetOpenWorktree(repo.path);
                if (request.worktree) |worktree| try world.open_worktrees.append(world.w(), .{
                    .repository = repo.path,
                    .worktree = try world.keep(worktree),
                });
            },
            .@"State.Forget" => {
                remove(&world.known, request.repository);
                world.forgetOpenWorktree(request.repository);
                world.current = if (request.current) |next| try world.keep(next) else null;
                if (request.current) |next| {
                    world.forgetOpenWorktree(next);
                    if (request.worktree) |worktree| try world.open_worktrees.append(world.w(), .{
                        .repository = try world.keep(next),
                        .worktree = try world.keep(worktree),
                    });
                }
            },
            .@"State.Rename" => {
                const alias: t.RepositoryAlias = .{
                    .repository = try world.keep(request.repository),
                    .alias = try world.keep(request.alias),
                };
                for (world.aliases.items) |*known| if (eql(known.repository, alias.repository)) {
                    known.* = alias;
                    return;
                };
                try world.aliases.append(world.w(), alias);
            },
            .@"State.ShowDiffs" => world.diff = request,
            .@"State.Settings" => world.settings = request,
            .@"State.PromptOff" => switch (request.prompt) {
                inline else => |prompt| @field(world.settings.prompts, @tagName(prompt)) = false,
            },
            .@"Git.Identity" => return .{ .identity = world.identity },
            .@"Git.SetGlobalConfig" => {
                var identity: t.Identity = world.identity orelse .{ .name = "", .email = "" };
                switch (request.key) {
                    .userName => identity.name = try world.keep(request.value),
                    .userEmail => identity.email = try world.keep(request.value),
                }
                world.identity = identity;
            },

            // ---- reads ----
            .@"Git.Status" => {
                const repo = world.find(request.repository) orelse {
                    try world.unread(request.repository);
                    return world.fail("{s} is not a repository", .{request.repository});
                };
                remove(&world.unreadable, request.repository);
                return world.status(a, repo);
            },
            .@"Git.TopLevel" => {
                if (request.path.len == 0) return world.fail("no folder is named", .{});
                // A folder a clone or a worktree left half filled is no repository git reads.
                if (world.leftAt(request.path) == .half)
                    return world.fail("fatal: not a git repository: {s}", .{request.path});
                world.forgetLeftover(request.path);
                const repo = world.find(request.path) orelse try world.add(request.path, &.{});
                return .{ .path = repo.path };
            },
            .@"Git.Diff" => {
                const repo = try world.subjectRepo(subject);
                // The diff of commits without a file names the files they changed, by path.
                const touched: []const t.Change = switch (request.of()) {
                    .commits => |picked| try world.filesBetween(a, picked.shas),
                    .working, .commit, .stash => &.{},
                };
                // A change of the working tree has its changed lines; a conflicted file has none.
                const hunks: []const t.DiffHunk = switch (request.of()) {
                    .working => |file| hunks: {
                        const change = changeOf(repo, file.path) orelse break :hunks &.{};
                        if (has(repo.conflicts.items, file.path)) break :hunks &.{};
                        break :hunks try hunksOf(a, change.kind, linesOf(repo, file.path));
                    },
                    .commits, .commit, .stash => &.{},
                };
                const binary = switch (request.of()) {
                    .working => |file| specialOf(file.path) == .binary and changed(repo, file.path),
                    .commits, .commit, .stash => false,
                };
                return .{
                    .path = request.of().path(),
                    .canExpand = request != .wholeFile,
                    .content = if (binary) .binary else .text,
                    .files = touched,
                    .hunks = hunks,
                };
            },
            .@"Git.Log" => {
                const git = (try world.subjectRepo(subject)).git;
                const from = world.commitOf(request.from) orelse
                    return world.fail("fatal: bad revision '{s}'", .{request.from});
                const page = try world.walk(a, &.{from.sha}, request.offset, request.limit);
                const commits = try a.alloc(t.CommitInfo, page.len);
                const pushed = try world.reach(a, try world.trackingTips(a, git));
                for (commits, page) |*info, c| info.* = try infoOf(a, git, c, pushed.has(c));
                return .{ .commits = commits, .total = (try world.reach(a, &.{from.sha})).count() };
            },
            // The commits each branch has that the other hasn't, each newest first, as one log of
            // both shows them.
            .@"Git.Compare" => {
                const repo = try world.subjectRepo(subject);
                const theirs = refIn(repo.git.branches.items, request.branch) orelse
                    return world.fail("fatal: bad revision 'HEAD...{s}'", .{request.branch});
                const ours = tipOf(repo);
                const of_ours = try world.reach(a, if (ours) |s| try a.dupe([]const u8, &.{s}) else &.{});
                const of_theirs = try world.reach(a, &.{theirs});
                const tips: []const []const u8 = if (ours) |s| try a.dupe([]const u8, &.{ s, theirs }) else &.{theirs};
                const pushed = try world.reach(a, try world.trackingTips(a, repo.git));
                var ahead: std.ArrayList(t.CommitInfo) = .empty;
                var behind: std.ArrayList(t.CommitInfo) = .empty;
                for (try world.walk(a, tips, 0, std.math.maxInt(usize))) |c| {
                    const mine = of_ours.has(c);
                    if (mine == of_theirs.has(c)) continue;
                    try (if (mine) &ahead else &behind).append(a, try infoOf(a, repo.git, c, pushed.has(c)));
                }
                return .{ .ahead = ahead.items, .behind = behind.items };
            },

            // ---- repositories ----
            .@"Git.Init" => return .{ .path = (try world.addNew(request.path, null)).path },
            .@"Git.Clone" => _ = try world.addNew(request.path, request.source),
            // A URL gives the repository the remote `origin` there, or sets the URL of the one it
            // has; no branch is published to it yet.
            .@"Git.SetRemote" => if (request.remoteUrl) |url| {
                const repo = try world.subjectRepo(subject);
                _ = try world.remoteOrNew(url);
                if (linkNamed(repo.git, "origin")) |link| {
                    link.url = try world.keep(url);
                } else _ = try world.linkFor(repo, "origin", url);
            },
            // origin goes, with what git knew of its branches and the upstreams on it.
            .@"Git.RemoveRemote" => {
                const repo = try world.subjectRepo(subject);
                for (repo.git.remotes.items, 0..) |link, i| if (eql(link.name, "origin")) {
                    _ = repo.git.remotes.orderedRemove(i);
                    var j: usize = 0;
                    while (j < repo.git.upstreams.items.len) {
                        if (eql(repo.git.upstreams.items[j].remote, "origin"))
                            _ = repo.git.upstreams.orderedRemove(j)
                        else
                            j += 1;
                    }
                    return;
                };
                return world.fail("error: No such remote: 'origin'", .{});
            },
            .@"Git.RepositorySettings" => {
                const repo = try world.subjectRepo(subject);
                return .{
                    .remoteUrl = if (linkNamed(repo.git, "origin")) |link| link.url else null,
                    .ignored = repo.ignored,
                    // The worktrees of a repository share its config.
                    .identity = mainOf(repo).local_identity,
                };
            },
            .@"Git.SetLocalConfig" => {
                const repo = mainOf(try world.subjectRepo(subject));
                repo.local_identity = if (request.identity) |who| .{
                    .name = try world.keep(who.name),
                    .email = try world.keep(who.email),
                } else null;
            },
            // A worktree is added from any worktree of the repository, with a branch no worktree has
            // checked out.
            .@"Git.WorktreeAdd" => {
                const main = mainOf(try world.subjectRepo(subject));
                if (has(main.worktrees.items, request.path) or world.find(request.path) != null or
                    world.leftAt(request.path) == .half)
                    return world.fail("fatal: '{s}' already exists", .{request.path});
                world.forgetLeftover(request.path);
                const branch = try world.branchFor(main, request.branch) orelse
                    return world.fail("fatal: invalid reference: {s}", .{request.branch});
                if (world.checkedOutAt(main, branch)) |at_|
                    return world.fail("fatal: '{s}' is already used by worktree at '{s}'", .{ branch, at_ });
                _ = try world.addWorktree(main, request.path, branch);
            },
            // Neither the worktree the call is in nor the main one is removed.
            .@"Git.WorktreeRemove" => {
                const repo = try world.subjectRepo(subject);
                const main = mainOf(repo);
                if (eql(request.worktree, repo.path))
                    return world.fail("{s} is the worktree that is open, and is not removed", .{request.worktree});
                if (eql(request.worktree, main.path))
                    return world.fail("fatal: '{s}' is a main working tree", .{request.worktree});
                if (!has(main.worktrees.items, request.worktree))
                    return world.fail("fatal: '{s}' is not a working tree", .{request.worktree});
                world.dropWorktree(main, request.worktree);
            },

            // ---- the working tree and commits ----
            .@"File.Write" => {
                const repo = try world.subjectRepo(subject);
                try world.writeFile(repo, request.path);
                if (eql(request.path, ".gitignore")) try world.ignore(repo, try world.keep(request.text));
                world.sameAsHead(repo, request.path);
            },
            .@"File.AppendLine" => {
                const repo = try world.subjectRepo(subject);
                try world.writeFile(repo, request.path);
                if (eql(request.path, ".gitignore"))
                    try world.ignore(repo, try world.w().print("{s}{s}\n", .{ repo.ignored, request.line }));
                world.sameAsHead(repo, request.path);
            },
            .@"Git.ResetIndex" => {
                const repo = try world.subjectRepo(subject);
                if (request.path) |path| {
                    remove(&repo.staged, path);
                    forget(&repo.partly, path);
                } else {
                    repo.staged.clearRetainingCapacity();
                    repo.partly.clearRetainingCapacity();
                }
            },
            // The changed lines of a patch, by number: added to those the index holds of a file, or
            // taken from those of the working tree. git applies all of it or nothing, and refuses
            // lines a file doesn't have, and lines the index already holds.
            .@"Git.Apply" => {
                const repo = try world.subjectRepo(subject);
                if (request.files.len == 0) return world.fail("the patch names no file", .{});
                const taken = try a.alloc([]const u32, request.files.len);
                for (request.files, taken) |file, *numbers| {
                    const refused = world.fail("error: patch failed: {s}\nerror: {s}: patch does not apply", .{
                        file.path, file.path,
                    });
                    const change = changeOf(repo, file.path) orelse
                        return world.fail("error: {s}: does not match index", .{file.path});
                    if (change.kind == .deleted or has(repo.conflicts.items, file.path)) return refused;
                    numbers.* = try numbersOf(a, file.hunks) orelse return refused;
                    const in_index = if (request.action == .discard) &.{} else stagedLines(repo, file.path);
                    for (numbers.*) |n| if (!hasNumber(linesOf(repo, file.path), n) or hasNumber(in_index, n))
                        return refused;
                }
                for (request.files, taken) |file, numbers| {
                    // As the world holds it, which outlives the request.
                    const path = changeOf(repo, file.path).?.path;
                    switch (request.action) {
                        .stage => try setLines(world.w(), &repo.partly, path, try joined(
                            a,
                            stagedLines(repo, path),
                            numbers,
                        )),
                        .discard => {
                            const left = try without(a, linesOf(repo, path), numbers);
                            if (left.len == 0 and changeOf(repo, path).?.kind != .new) {
                                unchange(repo, path);
                            } else try setLines(world.w(), &repo.edited, path, left);
                        },
                    }
                }
            },
            // A path git neither tracks nor finds in the working tree is refused, and nothing is added.
            .@"Git.Add" => {
                const repo = try world.subjectRepo(subject);
                for (request.paths) |path| if (!changed(repo, path) and !world.inHead(repo, path))
                    return world.fail("fatal: pathspec '{s}' did not match any files", .{path});
                for (request.paths) |path| {
                    if (changed(repo, path) and !has(repo.staged.items, path))
                        try repo.staged.append(world.w(), try world.keep(path));
                }
            },
            .@"Git.Commit" => {
                const repo = try world.subjectRepo(subject);
                const head = world.headCommit(repo);
                if (request.amend and head == null)
                    return world.fail("there is no commit to amend", .{});
                if (repo.conflicts.items.len != 0)
                    return world.fail("error: Committing is not possible because you have unmerged files.", .{});
                try world.identified(repo);
                // git commits the index: with nothing added it makes no commit, but where it is
                // allowed to be empty, amends one, or ends a merge.
                const staged_any = repo.staged.items.len != 0 or repo.partly.items.len != 0;
                const merge_waits = repo.operation == .merge and !repo.squashing;
                if (!staged_any and !request.amend and !request.allowEmpty and !merge_waits)
                    return world.fail("no changes added to commit", .{});
                // An amend that would leave the last commit empty is refused just the same.
                if (!staged_any and request.amend and !request.allowEmpty and head.?.files.len == 0)
                    return world.fail("You asked to amend the most recent commit, but it would be empty.", .{});
                // The commit ends a merge, and a cherry-pick or a revert with no commit left; git's
                // sequencer keeps one with commits left waiting, and a rebase waits as it did.
                repo.resolved.clearRetainingCapacity();
                repo.applied.clearRetainingCapacity();
                const merging_from = if (merge_waits) repo.merge_head else null;
                if (repo.operation) |operation| switch (operation) {
                    .merge => {
                        repo.operation = null;
                        repo.pulling = false;
                        repo.squashing = false;
                        repo.merge_head = null;
                    },
                    // Continuing goes on with the commits left.
                    .cherryPick, .revert => if (repo.pending == 0) {
                        repo.operation = null;
                    },
                    .rebase, .conflictsLeft => {},
                };
                var committed: std.ArrayList(t.Change) = .empty;
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    const change = repo.changes.items[i];
                    if (has(repo.staged.items, change.path)) {
                        try committed.append(a, repo.changes.orderedRemove(i));
                        continue;
                    }
                    i += 1;
                    // Some of its lines: the others are a change of the file the commit has.
                    const taken = stagedLines(repo, change.path);
                    if (taken.len == 0) continue;
                    try committed.append(a, change);
                    const left = try without(a, linesOf(repo, change.path), taken);
                    if (left.len == 0) {
                        i -= 1;
                        _ = repo.changes.orderedRemove(i);
                        forget(&repo.edited, change.path);
                    } else {
                        repo.changes.items[i - 1].kind = .modified;
                        try setLines(world.w(), &repo.edited, change.path, left);
                    }
                }
                repo.staged.clearRetainingCapacity();
                repo.partly.clearRetainingCapacity();
                if (request.amend) {
                    // A new commit takes the place of the last one, on its parents, by its author.
                    const old = head.?;
                    const made = try world.makeCommit(.{
                        .parents = old.parents,
                        .tree = try world.committedTree(a, repo, committed.items),
                        .summary = request.summary,
                        .description = request.description,
                        .author = old.author,
                    });
                    try world.setTip(repo, made.sha);
                } else {
                    _ = try world.record(a, repo, request.summary, request.description, committed.items, merging_from);
                }
            },
            // Every file the index or the last commit has is as the last commit has it: a new file
            // the index held is gone. The files git doesn't track stay.
            .@"Git.ResetHard" => {
                const repo = try world.subjectRepo(subject);
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    const change = repo.changes.items[i];
                    if (change.kind != .new or world.inIndex(repo, change.path)) {
                        unchange(repo, change.path);
                    } else i += 1;
                }
                resetIndex(repo);
            },
            // The files git doesn't track go, but those the index holds, of a patch among them.
            .@"Git.Clean" => {
                const repo = try world.subjectRepo(subject);
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    const change = repo.changes.items[i];
                    const named = if (request.path) |path| eql(path, change.path) else true;
                    if (named and change.kind == .new and !world.inIndex(repo, change.path)) {
                        unchange(repo, change.path);
                    } else i += 1;
                }
            },
            // The file as the last commit has it: one it doesn't have is refused.
            .@"Git.RestoreFile" => {
                const repo = try world.subjectRepo(subject);
                if (!world.inHead(repo, request.path))
                    return world.fail("error: pathspec '{s}' did not match any file(s) known to git", .{request.path});
                unchange(repo, request.path);
            },
            // HEAD goes back to the first parent, and the changes of the commit are those of the
            // index again.
            .@"Git.ResetSoft" => {
                const repo = try world.subjectRepo(subject);
                const head = world.headCommit(repo) orelse return world.fail("there is no commit before HEAD", .{});
                if (head.parents.len == 0) return world.fail("there is no commit before HEAD", .{});
                const parent = world.commitOf(head.parents[0]).?;
                try world.keepWorkingTree(repo, head.tree, parent.tree);
                for (head.files) |file| if (changed(repo, file.path) and !has(repo.staged.items, file.path))
                    try repo.staged.append(world.w(), changeOf(repo, file.path).?.path);
                try world.setTip(repo, parent.sha);
            },

            // ---- the remote ----
            .@"Git.Fetch" => {
                const repo = try world.subjectRepo(subject);
                const link = world.remoteOf(repo.git, request.branch) orelse
                    return world.fail("the repository has no remote", .{});
                try world.fetchNow(repo, link);
            },
            // git pulls the upstream of the current branch, and refuses without one, once it
            // fetched; then it merges what the remote has, which may stop at a conflict.
            .@"Git.Pull" => {
                const repo = try world.subjectRepo(subject);
                const link = world.remoteOf(repo.git, request.branch) orelse
                    return world.fail("the repository has no remote", .{});
                const upstream = if (eql(repo.branch, detached)) null else upstreamIn(repo.git, repo.branch);
                const on_link = if (upstream) |up| eql(up.remote, link.name) else false;
                if (!on_link) {
                    try world.fetchNow(repo, link);
                    if (eql(repo.branch, detached)) return world.fail("You are not currently on a branch.", .{});
                    return world.fail(
                        "You asked to pull from the remote '{s}', but did not specify\na branch.",
                        .{link.name},
                    );
                }
                try world.atRest(repo);
                try world.fetchNow(repo, link);
                // Between the fetch and the merge.
                try world.midway(a, repo, effect, 1);
                const theirs = refIn(link.tracking.items, upstream.?.merge) orelse return world.fail(
                    "Your configuration specifies to merge with the ref 'refs/heads/{s}'\n" ++
                        "from the remote, but no such ref was fetched.",
                    .{upstream.?.merge},
                );
                const summary = try a.print("Merge branch '{s}' of {s}{s}", .{
                    upstream.?.merge, link.url, try into(a, repo),
                });
                world.mergeIn(a, repo, effect, theirs, upstream.?.merge, false, summary) catch |e| {
                    if (repo.operation == .merge) repo.pulling = true;
                    return e;
                };
            },
            .@"Git.Push" => {
                const repo = try world.subjectRepo(subject);
                const link = world.remoteOf(repo.git, request.branch) orelse
                    return world.fail("{s} has no remote", .{repo.path});
                try world.push(a, repo, link, request.branch, request.kind);
            },

            // ---- branches ----
            .@"Git.Branch" => {
                const repo = try world.subjectRepo(subject);
                if (refIn(repo.git.branches.items, request.name) != null)
                    return world.fail("a branch named {s} already exists", .{request.name});
                const named = request.from orelse repo.branch;
                const at_ = if (request.from) |from| if (world.commitOf(from)) |c| c.sha else null else tipOf(repo);
                if (at_ == null) return world.fail("fatal: not a valid object name: '{s}'", .{named});
                try setRef(world.w(), &repo.git.branches, try world.keep(request.name), at_.?);
            },
            // `git switch` refuses while a file is conflicted or an operation waits.
            .@"Git.Switch" => {
                const repo = try world.subjectRepo(subject);
                try world.atRest(repo);
                try world.switchTo(a, repo, request.branch);
            },
            .@"Git.BranchRename" => {
                const repo = try world.subjectRepo(subject);
                const from = request.branch;
                const tip = refIn(repo.git.branches.items, from) orelse
                    return world.fail("there is no branch named {s}", .{from});
                // A branch renamed to its own name keeps it, and leaves its upstream as any does.
                if (eql(from, request.name)) return dropUpstream(repo.git, from);
                if (refIn(repo.git.branches.items, request.name) != null)
                    return world.fail("a branch named {s} already exists", .{request.name});
                const to = try world.keep(request.name);
                for (repo.git.branches.items) |*ref| if (eql(ref.name, from)) {
                    ref.* = .{ .name = to, .sha = tip };
                };
                // The worktree that has it checked out, this one or another, has it under its new name.
                const main = mainOf(repo);
                if (eql(main.branch, from)) main.branch = to;
                for (main.worktrees.items) |path| if (world.find(path)) |linked| {
                    if (eql(linked.branch, from)) linked.branch = to;
                };
                dropUpstream(repo.git, from);
            },
            // As the executor does: the current branch is left for the default branch first. With
            // `deleteRemote` the remote's branch goes next, if the branch has one, and a remote
            // whose hook declines, one time in three, keeps it and the local branch. Without it the
            // remote keeps its branch.
            .@"Git.BranchDelete" => {
                const repo = try world.subjectRepo(subject);
                const branch = request.branch;
                const default = try world.defaultOf(a, repo);
                if (eql(branch, default))
                    return world.fail("{s} is the default branch, and is not deleted", .{branch});
                if (refIn(repo.git.branches.items, branch) == null)
                    return world.fail("error: branch '{s}' not found", .{branch});
                if (world.checkedOutAt(mainOf(repo), branch)) |at_| if (!eql(at_, repo.path))
                    return world.fail("error: cannot delete branch '{s}' used by worktree at '{s}'", .{ branch, at_ });
                if (eql(repo.branch, branch)) {
                    try world.atRest(repo);
                    try world.switchTo(a, repo, default);
                }
                if (request.deleteRemote) if (upstreamIn(repo.git, branch)) |up| {
                    if (linkNamed(repo.git, up.remote)) |link| if (refIn(link.tracking.items, up.merge) != null) {
                        const remote = world.remoteAt(link.url);
                        if (remote != null and remote.?.declines and world.chance(repo, effect, branch) % 3 == 0)
                            return world.fail(
                                " ! [remote rejected] {s} (pre-receive hook declined)\n" ++
                                    "error: failed to push some refs to '{s}'",
                                .{ branch, link.name },
                            );
                        if (remote) |r| dropRef(&r.branches, up.merge);
                        dropRef(&link.tracking, up.merge);
                    };
                };
                dropRef(&repo.git.branches, branch);
                dropUpstream(repo.git, branch);
            },
            // Each of these stops at a conflict now and then, and leaves the repository in the
            // middle of its merge, rebase or cherry-pick.
            .@"Git.Merge" => {
                const repo = try world.subjectRepo(subject);
                if (request.strategy == .rebase) return world.rebaseOnto(a, repo, effect, request.branch);
                try world.atRest(repo);
                const theirs = refIn(repo.git.branches.items, request.branch) orelse
                    return world.fail("there is no branch named {s}", .{request.branch});
                const summary = try a.print("Merge branch '{s}'{s}", .{ request.branch, try into(a, repo) });
                try world.mergeIn(a, repo, effect, theirs, request.branch, request.strategy == .squash, summary);
            },
            .@"Git.Rebase" => {
                const repo = try world.subjectRepo(subject);
                try world.rebaseOnto(a, repo, effect, request.branch);
            },
            // As the executor does: the commits are picked oldest first, each once, onto the branch
            // the request names, which is checked out first.
            .@"Git.CherryPick" => {
                const repo = try world.subjectRepo(subject);
                if (request.shas.len == 0) return world.fail("no commit to pick is named", .{});
                var picks: std.ArrayList(*const Commit) = .empty;
                for (request.shas) |named| {
                    const c = world.commitOf(named) orelse return world.fail("fatal: bad revision '{s}'", .{named});
                    for (picks.items) |p| {
                        if (p == c) break;
                    } else try picks.append(a, c);
                }
                const depths = try a.alloc(usize, picks.items.len);
                for (depths, picks.items) |*d, c| d.* = (try world.reach(a, &.{c.sha})).count();
                std.mem.sort(*const Commit, picks.items, Depths{ .picks = picks.items, .depths = depths }, Depths.less);
                try world.atRest(repo);
                if (!eql(request.branch, repo.branch)) try world.switchTo(a, repo, request.branch);
                for (picks.items, 0..) |picked, i| {
                    const left: u32 = @intCast(picks.items.len - i - 1);
                    // Between one pick and the next.
                    if (i != 0) try world.midway(a, repo, effect, @intCast(i));
                    if (picked.merge()) return world.fail(
                        "error: commit {s} is a merge but no -m option was given.\nfatal: cherry-pick failed",
                        .{picked.sha},
                    );
                    const head = world.headCommit(repo);
                    const head_tree: []const Entry = if (head) |h| h.tree else &.{};
                    const tree = try replayed(a, head_tree, &.{picked});
                    // A commit whose changes the branch has brings nothing: git stops at it, with
                    // nothing to commit.
                    const has_it = if (head) |h| try world.isAncestor(a, picked.sha, h.sha) else false;
                    if (has_it or sameTree(tree, head_tree)) {
                        repo.operation = .cherryPick;
                        repo.pending = @min(left, 1);
                        return world.fail(
                            "The previous cherry-pick is now empty, possibly due to conflict resolution.",
                            .{},
                        );
                    }
                    if (world.conflicts(repo, effect, picked.sha)) {
                        try world.untouched(repo, &.{conflicted}, "merge");
                        return world.stop(repo, .cherryPick, @min(left, 1));
                    }
                    try world.untouched(repo, try pathsOf(a, try diffTrees(a, head_tree, tree)), "merge");
                    try world.identified(repo);
                    const parents: []const []const u8 = if (head) |h| try a.dupe([]const u8, &.{h.sha}) else &.{};
                    const made = try world.makeCommit(.{
                        .parents = parents,
                        .tree = tree,
                        .summary = picked.summary,
                        .description = picked.description,
                        .author = picked.author,
                    });
                    world.dropHidden(repo, tree);
                    try world.setTip(repo, made.sha);
                }
            },
            .@"Git.Revert" => {
                const repo = try world.subjectRepo(subject);
                try world.atRest(repo);
                const reverted = world.commitOf(request.sha) orelse
                    return world.fail("fatal: bad revision '{s}'", .{request.sha});
                if (reverted.merge()) return world.fail(
                    "error: commit {s} is a merge but no -m option was given.\nfatal: revert failed",
                    .{reverted.sha},
                );
                const before: []const Entry = if (reverted.parents.len != 0)
                    world.commitOf(reverted.parents[0]).?.tree
                else
                    &.{};
                const edits = try a.alloc(Edit, reverted.files.len);
                for (edits, reverted.files) |*e, file| e.* = .{ .path = file.path, .blob = blobIn(before, file.path) };
                const head_tree = world.headTree(repo);
                const tree = try edited(a, head_tree, edits);
                // Undoing a commit whose changes the branch no longer has leaves nothing to commit,
                // which git refuses.
                if (sameTree(tree, head_tree)) return world.fail("nothing to commit, working tree clean", .{});
                if (world.conflicts(repo, effect, request.sha)) {
                    try world.untouched(repo, &.{conflicted}, "merge");
                    return world.stop(repo, .revert, 0);
                }
                try world.untouched(repo, try pathsOf(a, try diffTrees(a, head_tree, tree)), "merge");
                try world.identified(repo);
                const parents: []const []const u8 = if (tipOf(repo)) |tip| try a.dupe([]const u8, &.{tip}) else &.{};
                const made = try world.makeCommit(.{
                    .parents = parents,
                    .tree = tree,
                    .summary = try a.print("Revert \"{s}\"", .{reverted.summary}),
                    .author = world.madeBy(repo),
                });
                world.dropHidden(repo, tree);
                try world.setTip(repo, made.sha);
            },
            // A side is taken and added, or the conflict made again from what git keeps of it, with
            // or without an operation that waits. The side of the last commit leaves the file as it
            // has it.
            .@"Git.ResolveFile" => {
                const repo = try world.subjectRepo(subject);
                // git takes a side only of a file that is conflicted, and makes the conflict again
                // only of one it keeps what it needs for.
                // A file that is neither conflicted nor resolved is not one the app core names.
                if (!has(repo.conflicts.items, request.path) and !has(repo.resolved.items, request.path))
                    return world.fail("error: pathspec '{s}' did not match any file(s) known to git", .{request.path});
                // A side that deleted the file has no version of it to take.
                if (has(repo.conflicts.items, request.path)) if (deletedBy(repo, request.path)) |side| {
                    if (side == .us and request.choice == .ours)
                        return world.fail("error: path '{s}' does not have our version", .{request.path});
                    if (side == .them and request.choice == .theirs)
                        return world.fail("error: path '{s}' does not have their version", .{request.path});
                };
                switch (request.choice) {
                    .ours, .theirs => if (indexOf(repo.conflicts.items, request.path)) |i| {
                        const path = repo.conflicts.orderedRemove(i);
                        try repo.resolved.append(world.w(), path);
                        if (request.choice == .ours) {
                            unchange(repo, path);
                        } else if (!has(repo.staged.items, path)) try repo.staged.append(world.w(), path);
                    },
                    .undo => if (indexOf(repo.resolved.items, request.path)) |i| {
                        const path = repo.resolved.orderedRemove(i);
                        try repo.conflicts.append(world.w(), path);
                        remove(&repo.staged, path);
                        if (!changed(repo, path))
                            try repo.changes.append(world.w(), .{ .path = path, .kind = .modified });
                    },
                }
            },
            // The index is committed. A merge makes its commit whatever it brings; a cherry-pick,
            // a revert or a rebase skips a commit that brings nothing, and a squash merge that
            // brings nothing ends without one.
            .@"Git.Continue" => {
                const repo = try world.subjectRepo(subject);
                const operation = repo.operation orelse return world.fail("nothing waits to be continued", .{});
                try world.merged(repo);
                const merging = operation == .merge and !repo.squashing;
                const staged_any = repo.staged.items.len != 0 or repo.partly.items.len != 0;
                if (merging or staged_any) try world.identified(repo);
                var committed: std.ArrayList(t.Change) = .empty;
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    if (has(repo.staged.items, repo.changes.items[i].path)) {
                        try committed.append(a, repo.changes.orderedRemove(i));
                    } else i += 1;
                }
                repo.staged.clearRetainingCapacity();
                repo.partly.clearRetainingCapacity();
                repo.resolved.clearRetainingCapacity();
                repo.applied.clearRetainingCapacity();
                if (merging or committed.items.len != 0) {
                    const summary = try a.print("Continued {t}", .{operation});
                    _ = try world.record(a, repo, summary, "", committed.items, if (merging) repo.merge_head else null);
                }
                // The next commit of a rebase or a cherry-pick stops at a conflict of its own.
                if (repo.pending != 0) return world.stop(repo, operation, repo.pending - 1);
                repo.operation = null;
                repo.pulling = false;
                repo.squashing = false;
                repo.merge_head = null;
            },
            // Without an operation that waits, the conflicts a command left are given up.
            .@"Git.Abort" => {
                const repo = try world.subjectRepo(subject);
                if (repo.operation != null) return over(repo);
                if (repo.conflicts.items.len == 0) return world.fail("nothing is in progress", .{});
                giveUp(repo);
            },
            // The branch goes to the commit, and what differs between it and the last commit is in
            // the working tree, as changes not added. The index is reset, so what waits ends as on
            // any reset.
            .@"Git.ResetMixed" => {
                const repo = try world.subjectRepo(subject);
                const target = world.commitOf(request.sha) orelse
                    return world.fail("there is no commit {s}", .{request.sha});
                try world.keepWorkingTree(repo, world.headTree(repo), target.tree);
                try world.setTip(repo, target.sha);
                resetIndex(repo);
            },
            // `git switch` refuses while an operation waits, as for a branch.
            .@"Git.CheckoutDetached" => {
                const repo = try world.subjectRepo(subject);
                try world.atRest(repo);
                const target = world.commitOf(request.sha) orelse
                    return world.fail("there is no commit {s}", .{request.sha});
                try world.checkout(a, repo, target.sha, null);
            },
            // As the executor does: the commits move, in the order they have in the history, to just
            // after `onto`, or to the newest end without one. The commits from the oldest named on
            // are written again, but for those that keep their place and their parent.
            .@"Git.Reorder" => {
                const repo = try world.subjectRepo(subject);
                if (request.shas.len == 0) return world.fail("no commit to move is named", .{});
                if (request.onto) |onto| if (has(request.shas, onto))
                    return world.fail("{s} is not moved next to itself", .{onto});
                const named = try a.alloc([]const u8, request.shas.len + @intFromBool(request.onto != null));
                @memcpy(named[0..request.shas.len], request.shas);
                if (request.onto) |onto| named[named.len - 1] = onto;
                const chain = try world.firstParents(a, tipOf(repo));
                _ = try world.rewritable(chain, named, request.onto);
                try world.noTrackedChanges(repo, "rebase");
                var at_moved: std.ArrayList(usize) = .empty;
                for (request.shas) |wanted| {
                    const i = placeIn(chain, wanted).?;
                    if (std.mem.findScalar(usize, at_moved.items, i) == null) try at_moved.append(a, i);
                }
                std.mem.sort(usize, at_moved.items, {}, std.sort.asc(usize));
                var after: std.ArrayList(*const Commit) = .empty;
                try after.appendSlice(a, chain);
                var moved: std.ArrayList(*const Commit) = .empty;
                for (at_moved.items) |i| try moved.append(a, chain[i]);
                var n = at_moved.items.len;
                while (n > 0) {
                    n -= 1;
                    _ = after.orderedRemove(at_moved.items[n]);
                }
                const at_ = if (request.onto) |onto| for (after.items, 0..) |c, i| {
                    if (eql(c.sha, onto)) break i;
                } else unreachable else 0;
                try after.insertSlice(a, at_, moved.items);
                // Commits that keep their order are not written again: git has nothing to do.
                const same = for (chain, after.items) |x, y| {
                    if (x != y) break false;
                } else true;
                if (same) return;
                try world.noRebase(repo);
                try world.identified(repo);
                const steps = try a.alloc(Rewrite, after.items.len);
                for (steps, after.items) |*step, c| step.* = .{ .commit = c };
                try world.rewriteHistory(a, repo, chain, steps);
                if (world.conflicts(repo, effect, request.shas[0])) return world.stop(repo, .rebase, 0);
            },
            // As the executor does: the commits become part of `onto`, which keeps its place and
            // takes their changes; it and the commits after it are written again.
            .@"Git.Squash" => {
                const repo = try world.subjectRepo(subject);
                const named = try a.alloc([]const u8, request.shas.len + 1);
                @memcpy(named[0..request.shas.len], request.shas);
                named[named.len - 1] = request.onto;
                const chain = try world.firstParents(a, tipOf(repo));
                _ = try world.rewritable(chain, named, null);
                const others = for (request.shas) |wanted| {
                    if (!eql(wanted, request.onto)) break true;
                } else false;
                if (!others) return world.fail("no commit to squash into {s} is named", .{request.onto});
                try world.noRebase(repo);
                try world.noTrackedChanges(repo, "rebase");
                try world.identified(repo);
                var squashed: std.ArrayList(*const Commit) = .empty;
                var steps: std.ArrayList(Rewrite) = .empty;
                var i = chain.len;
                // From the oldest: the squashed commits are taken into `onto` in their order.
                while (i > 0) {
                    i -= 1;
                    if (has(request.shas, chain[i].sha) and !eql(chain[i].sha, request.onto))
                        try squashed.append(a, chain[i]);
                }
                for (chain) |c| {
                    if (has(request.shas, c.sha) and !eql(c.sha, request.onto)) continue;
                    try steps.append(a, .{
                        .commit = c,
                        .also = if (eql(c.sha, request.onto)) squashed.items else &.{},
                    });
                }
                try world.rewriteHistory(a, repo, chain, steps.items);
                if (world.conflicts(repo, effect, request.onto)) return world.stop(repo, .rebase, 0);
            },

            // ---- the stash and tags ----
            .@"Git.StashPush" => {
                const repo = try world.subjectRepo(subject);
                try world.merged(repo);
                try world.stashChanges(repo);
            },
            // As in git, the stash's changes of tracked files are merged, and its untracked files
            // restored, each on its own. The merge is refused where the working tree changed a
            // file the stash holds beyond the index, and stops at a conflict, now and then, where
            // the stash and the index or the commits since both changed one. A pop that conflicts
            // brings the rest of the stash back and leaves the conflicted files with no
            // operation. Untracked files are restored only if none is in the way. A pop that
            // fails in any of these keeps the stash.
            .@"Git.StashPop" => {
                const repo = try world.subjectRepo(subject);
                try world.merged(repo);
                const stash = newestStash(repo) orelse return world.fail("No stash entries found.", .{});
                const base: []const Entry = if (world.commitOf(stash.base)) |c| c.tree else &.{};
                const since = try diffTrees(a, base, world.headTree(repo));
                const in_way = for (stash.files.items) |file| {
                    if (file.kind == .new and (changed(repo, file.path) or hasChange(repo.hidden.items, file.path)))
                        break file.path;
                } else null;
                const overwritten = for (stash.files.items) |file| {
                    if (file.kind != .new and changed(repo, file.path) and !has(repo.staged.items, file.path))
                        break file.path;
                } else null;
                const stops = overwritten == null and for (stash.files.items) |file| {
                    if (world.popConflicts(repo, since, file)) break true;
                } else false;
                if (stops) {
                    repo.deleted_by.clearRetainingCapacity();
                    repo.resolved.clearRetainingCapacity();
                    repo.applied.clearRetainingCapacity();
                }
                for (stash.files.items) |file| {
                    if (if (file.kind == .new) in_way != null else overwritten != null) continue;
                    const conflicting = world.popConflicts(repo, since, file);
                    if (conflicting and !has(repo.conflicts.items, file.path))
                        try repo.conflicts.append(world.w(), file.path);
                    // Giving the conflicts up sets back what the merge changed, a change in the
                    // index before it among them, and keeps the untracked files.
                    if (stops and file.kind != .new and (!changed(repo, file.path) or conflicting) and
                        !has(repo.applied.items, file.path)) try repo.applied.append(world.w(), file.path);
                    if (!changed(repo, file.path)) try repo.changes.append(world.w(), file);
                    if (has(stash.added.items, file.path) and !has(repo.staged.items, file.path))
                        try repo.staged.append(world.w(), file.path);
                    if (eql(file.path, ".gitignore")) try world.ignore(repo, stash.ignored);
                }
                if (overwritten == null and in_way == null and !stops) return world.dropStash(repo);
                return world.fail("{s}{s}The stash entry is kept in case you need it again.", .{
                    if (overwritten) |path| try world.w().print(
                        "error: Your local changes to the following files would be overwritten by merge:\n\t{s}\n" ++
                            "Please commit your changes or stash them before you merge.\nAborting\n",
                        .{path},
                    ) else "",
                    if (in_way) |path| try world.w().print(
                        "{s} already exists, no checkout\nerror: could not restore untracked files from stash\n",
                        .{path},
                    ) else "",
                });
            },
            .@"Git.StashDrop" => try world.dropStash(try world.subjectRepo(subject)),
            .@"Git.Tag" => {
                const repo = try world.subjectRepo(subject);
                const target = world.commitOf(request.sha) orelse
                    return world.fail("there is no commit {s}", .{request.sha});
                if (refIn(repo.git.tags.items, request.name) != null)
                    return world.fail("fatal: tag '{s}' already exists", .{request.name});
                // A tag with a message, which names who made it.
                try world.identified(repo);
                try setRef(world.w(), &repo.git.tags, try world.keep(request.name), target.sha);
            },
            .@"Git.TagDelete" => {
                const repo = try world.subjectRepo(subject);
                // A tag that is not there makes it fail, once the others are deleted.
                var missing: ?[]const u8 = null;
                for (request.tags) |tag| {
                    if (refIn(repo.git.tags.items, tag) != null) {
                        dropRef(&repo.git.tags, tag);
                    } else missing = missing orelse tag;
                }
                if (missing) |tag| return world.fail("error: tag '{s}' not found.", .{tag});
            },

            // ---- the platform: nothing the world holds changes ----
            // A folder in the trash is outside the fake: the repository stays where it was.
            .@"Notifications.RequestPermission",
            .@"Updates.Check",
            .@"CLI.Install",
            .@"External.Open",
            .@"Clipboard.Copy",
            .@"Folder.Trash",
            => {},
        }
    }

    /// Picks are ordered by how many commits lead to each: one a commit descends from first.
    const Depths = struct {
        picks: []const *const Commit,
        depths: []const usize,

        fn of(d: Depths, c: *const Commit) usize {
            for (d.picks, d.depths) |p, depth| if (p == c) return depth;
            return 0;
        }

        fn less(d: Depths, x: *const Commit, y: *const Commit) bool {
            return d.of(x) < d.of(y);
        }
    };

    /// `git switch` to the branch `name` of `repo`, or to one only a remote has, which is made.
    fn switchTo(world: *World, a: Allocator, repo: *Repo, name: []const u8) Error!void {
        const branch = try world.branchFor(repo, name) orelse
            return world.fail("fatal: invalid reference: {s}", .{name});
        if (world.checkedOutAt(mainOf(repo), branch)) |at_| if (!eql(at_, repo.path))
            return world.fail("fatal: '{s}' is already used by worktree at '{s}'", .{ branch, at_ });
        try world.checkout(a, repo, refIn(repo.git.branches.items, branch).?, branch);
    }

    /// `repo` fetches from the remote `link` now: what git knows of its branches is what it has,
    /// its tags come along, and `FETCH_HEAD` is written.
    fn fetchNow(world: *World, repo: *Repo, link: *Link) !void {
        try world.fetchFrom(repo, link);
        repo.fetched = world.seconds();
    }

    /// `repo` fetches from the remote `link`, as `git fetch --prune` does: what it knows of the
    /// remote's branches is what the remote has, the tags it lacks come along, and the remote's
    /// HEAD is kept where it kept none.
    fn fetchFrom(world: *World, repo: *Repo, link: *Link) !void {
        const remote = world.remoteAt(link.url) orelse return;
        const a = world.w();
        link.tracking.clearRetainingCapacity();
        try link.tracking.appendSlice(a, remote.branches.items);
        for (remote.tags.items) |tag| {
            if (refIn(repo.git.tags.items, tag.name) == null) try repo.git.tags.append(a, tag);
        }
        if (link.head == null and refIn(remote.branches.items, remote.head) != null) link.head = remote.head;
    }

    /// The tags of `repo` on the commits of `tip` that `remote` lacks go there, as a push with
    /// `--follow-tags` takes them. Whether the remote has one of a name on another commit, which
    /// it refuses.
    fn sendTags(world: *World, a: Allocator, repo: *Repo, remote: *Remote, tip: []const u8) !bool {
        const sent = try world.reach(a, &.{tip});
        var refused = false;
        for (repo.git.tags.items) |tag| if (world.holds(sent, tag.sha)) {
            if (refIn(remote.tags.items, tag.name)) |theirs| {
                if (!eql(theirs, tag.sha)) refused = true;
            } else try remote.tags.append(world.w(), tag);
        };
        return refused;
    }

    /// `branch` of `repo` is pushed to the remote of `link`, with the tags of its commits, as the
    /// executor pushes it: plainly, which the remote refuses where its branch has commits this one
    /// lacks; by force, which it refuses where its branch is not what the last fetch saw; or to
    /// publish it, which sets its upstream there.
    fn push(world: *World, a: Allocator, repo: *Repo, link: *Link, branch: []const u8, kind: t.PushKind) Error!void {
        const tip = refIn(repo.git.branches.items, branch) orelse
            return world.fail("error: src refspec {s} does not match any", .{branch});
        const remote = world.remoteAt(link.url) orelse
            return world.fail("fatal: '{s}' does not appear to be a git repository", .{link.url});
        if (refIn(remote.branches.items, branch)) |theirs| switch (kind) {
            .plain, .publish => if (!try world.isAncestor(a, theirs, tip)) return error.Rejected,
            .force => if (refIn(link.tracking.items, branch)) |seen| {
                if (!eql(seen, theirs)) return error.Rejected;
            } else return error.Rejected,
        };
        const kept = refName(repo.git.branches.items, branch).?;
        try setRef(world.w(), &remote.branches, kept, tip);
        try setRef(world.w(), &link.tracking, kept, tip);
        if (kind == .publish) try world.setUpstream(repo, kept, link.name, kept);
        if (try world.sendTags(a, repo, remote, tip)) return error.Rejected;
    }

    /// The world's time, in seconds since 1970-01-01 00:00 UTC, as git keeps a time.
    fn seconds(world: *const World) i64 {
        return @divFloor(world.now, std.time.ms_per_s);
    }

    /// The index of `repo` is set back to a commit, as `git reset` does: no file is conflicted,
    /// and a merge, a cherry-pick or a revert that waited is given up. A rebase waits as it did,
    /// and so does a cherry-pick or a revert with commits left, whose sequencer git keeps; the
    /// commit that stopped is left out.
    fn resetIndex(repo: *Repo) void {
        repo.conflicts.clearRetainingCapacity();
        repo.resolved.clearRetainingCapacity();
        repo.applied.clearRetainingCapacity();
        repo.staged.clearRetainingCapacity();
        repo.partly.clearRetainingCapacity();
        const keeps = if (repo.operation) |operation| switch (operation) {
            .rebase => true,
            .cherryPick, .revert => repo.pending != 0,
            .merge, .conflictsLeft => false,
        } else false;
        if (keeps) return;
        repo.operation = null;
        repo.pending = 0;
        repo.pulling = false;
        repo.squashing = false;
        repo.merge_head = null;
    }

    /// The merge, rebase, cherry-pick or revert of `repo` is over.
    /// It is given up as git's `--abort` does: the files it changed, conflicted or resolved, are as
    /// the last commit has them, and so are those the index held whole; the changes that were never
    /// added stay.
    fn over(repo: *Repo) void {
        repo.operation = null;
        repo.pending = 0;
        repo.pulling = false;
        repo.squashing = false;
        repo.merge_head = null;
        for ([_][]const []const u8{ repo.conflicts.items, repo.resolved.items, repo.applied.items }) |paths| {
            for (paths) |path| unchange(repo, path);
        }
        while (repo.staged.items.len != 0) unchange(repo, repo.staged.items[0]);
        repo.resolved.clearRetainingCapacity();
        repo.conflicts.clearRetainingCapacity();
        repo.applied.clearRetainingCapacity();
        repo.partly.clearRetainingCapacity();
    }

    /// The changes of `repo` go to the stash, and the index and the working tree are those of the
    /// last commit again, as after a hard reset, which ends what waits as `resetIndex` does.
    fn stashChanges(world: *World, repo: *Repo) !void {
        // Without a change there is nothing to put away, no stash is made and nothing is reset.
        if (repo.changes.items.len == 0) return;
        if (tipOf(repo) == null) return world.fail("You do not have the initial commit yet", .{});
        try world.putAway(repo, repo.changes.items);
        repo.changes.clearRetainingCapacity();
        resetIndex(repo);
    }

    /// The conflicts a command left that is over are given up, as `git reset --merge` does: the
    /// index is that of the last commit, the files the command changed are set back, and the
    /// changes that were never added stay.
    fn giveUp(repo: *Repo) void {
        for (repo.applied.items) |path| unchange(repo, path);
        repo.conflicts.clearRetainingCapacity();
        repo.resolved.clearRetainingCapacity();
        repo.applied.clearRetainingCapacity();
        repo.staged.clearRetainingCapacity();
        repo.partly.clearRetainingCapacity();
    }

    /// The files the commits `shas`, newest first, change, as git lists them: from before the
    /// oldest to the newest, by path, so a file added and deleted between them is absent. Commits
    /// of different lines of history list the files of each.
    fn filesBetween(world: *World, a: Allocator, shas: []const []const u8) ![]const t.Change {
        if (shas.len == 0) return world.fail("no commit is named", .{});
        for (shas) |named| if (world.commitOf(named) == null) return world.fail("fatal: bad revision '{s}'", .{named});
        const history = try world.firstParents(a, shas[0]);
        const oldest = shas[shas.len - 1];
        const span: []const *const Commit = for (history, 0..) |c, i| {
            if (eql(c.sha, oldest)) break history[0 .. i + 1];
        } else &.{};
        var commits: std.ArrayList(*const Commit) = .empty;
        if (span.len != 0) try commits.appendSlice(a, span) else for (shas) |named| {
            try commits.append(a, world.commitOf(named).?);
        }
        // Whether each path was there before the oldest, and is after the newest.
        var listed: std.ArrayList(t.Change) = .empty;
        var before: std.ArrayList(bool) = .empty;
        var i = commits.items.len;
        while (i > 0) {
            i -= 1;
            for (commits.items[i].files) |file| {
                const at_ = for (listed.items, 0..) |known, n| {
                    if (eql(known.path, file.path)) break n;
                } else at_: {
                    try listed.append(a, file);
                    try before.append(a, file.kind != .new);
                    break :at_ listed.items.len - 1;
                };
                listed.items[at_].kind = file.kind;
            }
        }
        var changes: std.ArrayList(t.Change) = .empty;
        for (listed.items, before.items) |file, was| {
            const is = file.kind != .deleted;
            if (!was and !is) continue;
            try changes.append(a, .{ .path = file.path, .kind = if (!was) .new else if (!is) .deleted else .modified });
        }
        std.mem.sort(t.Change, changes.items, {}, byPath);
        return changes.items;
    }

    fn changed(repo: *const Repo, path: []const u8) bool {
        return changeOf(repo, path) != null;
    }

    /// Whether the last commit of `repo` has the file at `path`.
    fn inHead(world: *const World, repo: *const Repo, path: []const u8) bool {
        return blobIn(world.headTree(repo), path) != null;
    }

    /// What the `.gitignore` of the last commit of `repo` holds.
    fn headIgnored(world: *const World, repo: *const Repo) []const u8 {
        const kept = blobIn(world.headTree(repo), ".gitignore") orelse return "";
        return world.texts.get(kept) orelse "";
    }

    /// The change a write of the file at `path` makes, where it was none: of a file the last
    /// commit has, or a new one.
    fn written(world: *const World, repo: *const Repo, path: []const u8) t.ChangeKind {
        return if (world.inHead(repo, path)) .modified else .new;
    }

    /// The file at `path` of the working tree of `repo` is written: a change, or a file `.gitignore`
    /// leaves out that git doesn't track.
    fn writeFile(world: *World, repo: *Repo, path: []const u8) !void {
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
        const change: t.Change = .{ .path = try world.keep(path), .kind = world.written(repo, path) };
        try (if (change.kind == .new and ignoredBy(repo.ignored, path)) &repo.hidden else &repo.changes)
            .append(world.w(), change);
    }

    /// A `.gitignore` written with what the last commit holds, while the index holds nothing of it,
    /// is no change: the fake knows the text of that file alone.
    fn sameAsHead(world: *World, repo: *Repo, path: []const u8) void {
        if (!eql(path, ".gitignore") or !world.inHead(repo, path)) return;
        if (has(repo.staged.items, path) or linesIn(repo.partly.items, path) != null) return;
        if (eql(repo.ignored, world.headIgnored(repo))) unchange(repo, path);
    }

    /// `.gitignore` of the working tree of `repo` holds `text`: the files git doesn't track that it
    /// leaves out are no changes, and those it no longer leaves out are.
    fn ignore(world: *World, repo: *Repo, ignored: []const u8) !void {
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
    fn settle(world: *World, repo: *Repo) !void {
        if (changed(repo, ".gitignore")) return;
        const committed = world.headIgnored(repo);
        if (!eql(committed, repo.ignored)) try world.ignore(repo, committed);
    }

    /// Whether the index of `repo` holds the file at `path`: the last commit has it, or it was added,
    /// whole or some of its lines.
    fn inIndex(world: *const World, repo: *const Repo, path: []const u8) bool {
        return world.inHead(repo, path) or has(repo.staged.items, path) or linesIn(repo.partly.items, path) != null;
    }

    fn changeOf(repo: *const Repo, path: []const u8) ?t.Change {
        for (repo.changes.items) |change| if (eql(change.path, path)) return change;
        return null;
    }

    /// How many changed lines the change of the file at `path` has.
    fn linesOf(repo: *const Repo, path: []const u8) []const u32 {
        return linesIn(repo.edited.items, path) orelse ownLines(path);
    }

    /// Which changed lines of the file at `path` the index of `repo` holds: all of them where the
    /// file was added whole.
    fn stagedLines(repo: *const Repo, path: []const u8) []const u32 {
        if (has(repo.staged.items, path)) return linesOf(repo, path);
        return linesIn(repo.partly.items, path) orelse &.{};
    }

    /// The hunk of a change of `kind` with the changed lines `numbers`, as git reads it: the lines
    /// of a new file, or of a deleted one, or removed and added lines, an odd number removed and an
    /// even one added, between a first and a last line of context. A changed line says its number,
    /// which a patch of it names (`numbersOf`).
    fn hunksOf(a: Allocator, kind: t.ChangeKind, numbers: []const u32) ![]const t.DiffHunk {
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

    fn unchange(repo: *Repo, path: []const u8) void {
        remove(&repo.staged, path);
        forget(&repo.partly, path);
        forget(&repo.edited, path);
        for (repo.changes.items, 0..) |change, i| if (eql(change.path, path)) {
            _ = repo.changes.orderedRemove(i);
            return;
        };
    }

    // ---- what a test that holds the fake to real git asks ----

    /// A repository at `path` with a first commit and no remote.
    pub fn addRepository(world: *World, path: []const u8) !*Repo {
        return world.add(path, &.{});
    }

    /// The commit `back` commits before HEAD of `repo`, along the first parents.
    pub fn back(world: *World, repo: *Repo, steps: usize) []const u8 {
        var c = world.headCommit(repo).?;
        for (0..steps) |_| c = world.commitOf(c.parents[0]).?;
        return c.sha;
    }

    /// `repo` has the remote `name` at `url`, where the world holds an empty repository, and
    /// publishes `branch` there, as `git remote add` and `git push --set-upstream` do.
    pub fn publishTo(world: *World, repo: *Repo, name: []const u8, url: []const u8, branch: []const u8) !void {
        try world.published(repo, name, url, branch);
        // A push keeps no HEAD of the remote.
        linkNamed(repo.git, name).?.head = null;
    }

    /// A branch `name` of `repo` at HEAD.
    pub fn makeBranch(world: *World, repo: *Repo, name: []const u8) !void {
        try setRef(world.w(), &repo.git.branches, try world.keep(name), tipOf(repo).?);
    }

    /// Runs `effect` with `request` in the repository at `path`, the way its executor does.
    pub fn perform(
        world: *World,
        a: Allocator,
        comptime effect: M.Effect,
        path: []const u8,
        request: M.RequestOf(effect),
    ) Error!M.ResultOf(effect) {
        if (try world.lasting(a, effect, request, .{ .repository = path }, null)) |cause| {
            world.cause = cause;
            return error.Failed;
        }
        const ran = world.run(a, effect, request, .{ .repository = path });
        try world.settleSubject(.{ .repository = path });
        return ran;
    }

    // ---- what the simulator asks ----

    /// The values a user could pick for the field `field` at `place`.
    pub fn candidates(world: *World, a: Allocator, place: S.Place, field: []const u8) !?uim.sim.Candidates {
        // The `path` of a form is a folder, where a repository is made or found; that of a
        // payload is a file of the repository.
        if (place == .form and eql(field, "path")) return .{ .bytes = &folders };
        // Who the user is, in the forms that ask.
        if (place == .form and eql(field, "name")) switch (place.form) {
            .WelcomeConfigureGit, .AppSettingsDialog => return .{ .bytes = &.{ "Ada Lovelace", "" } },
            else => {},
        };
        const repo = world.shownRepo() orelse {
            // Without a repository there is nothing of one to pick.
            for ([_][]const u8{ "from", "to" }) |n| if (eql(n, field)) return .{ .int = &.{} };
            for ([_][]const u8{ "path", "sha", "shas", "onto", "branch", "worktree", "repository", "tag" }) |n| {
                if (eql(n, field)) return .{ .bytes = &.{} };
            }
            return null;
        };
        if (eql(field, "path")) {
            var paths: std.ArrayList([]const u8) = .empty;
            for (repo.changes.items) |change| try paths.append(a, change.path);
            for (repo.conflicts.items) |path| {
                if (!has(paths.items, path)) try paths.append(a, path);
            }
            return .{ .bytes = paths.items };
        }
        const tips: []const []const u8 = if (tipOf(repo)) |tip| try a.dupe([]const u8, &.{tip}) else &.{};
        if (eql(field, "sha") or eql(field, "shas") or eql(field, "onto")) {
            const newest = try world.walk(a, tips, 0, 8);
            const shas = try a.alloc([]const u8, newest.len);
            for (shas, newest) |*s, c| s.* = c.sha;
            return .{ .bytes = shas };
        }
        if (eql(field, "branch")) return .{ .bytes = try refNames(a, repo.git.branches.items) };
        if (eql(field, "repository")) return .{ .bytes = try a.dupe([]const u8, world.known.items) };
        // The worktrees of the repository, the main one first, the one that is open among them.
        if (eql(field, "worktree")) {
            const main = mainOf(repo);
            const all = try a.alloc([]const u8, main.worktrees.items.len + 1);
            all[0] = main.path;
            @memcpy(all[1..], main.worktrees.items);
            return .{ .bytes = all };
        }
        if (eql(field, "from")) return .{ .int = &.{ 1, 2 } };
        if (eql(field, "to")) return .{ .int = &.{ 3, 4 } };
        if (eql(field, "remoteUrl")) return .{ .bytes = &.{ demo_url, "" } };
        if (eql(field, "ignored")) return .{ .bytes = &.{ "*.txt\n", "" } };
        if (eql(field, "year")) return .{ .bytes = &.{ "2026", "", "soon" } };
        // The tags of the newest commits, and one no commit has.
        if (eql(field, "tag")) {
            var tags: std.ArrayList([]const u8) = .empty;
            for (try world.walk(a, tips, 0, 8)) |c| {
                for (repo.git.tags.items) |tag| if (eql(tag.sha, c.sha)) try tags.append(a, tag.name);
            }
            try tags.append(a, "v0.0");
            return .{ .bytes = tags.items };
        }
        if (eql(field, "email")) return .{ .bytes = &.{ "ada@example.com", "not an email", "" } };
        return null;
    }

    /// Changes the world the way a terminal `git` or the settings of another
    /// window would, and returns what the file watcher reports.
    pub fn disturb(world: *World, a: Allocator, random: std.Random) !?M.Notification {
        const repo = world.shownRepo() orelse return null;
        try world.changeOutside(a, repo, random);
        repo.changed_outside = true;
        try world.settle(repo);
        world.sharersChanged(repo, true);
        return .{ .status = try world.status(a, repo) };
    }

    /// While an effect that changes things is in flight, between its stages, something outside
    /// changes the repository now and then, as `disturb` does: one time in sixteen, by the seed,
    /// the stage `stage` and how far the session went. The file watcher reports it.
    fn midway(world: *World, a: Allocator, repo: *Repo, effect: M.Effect, stage: u8) !void {
        if (!world.in_flight) return;
        var hasher: std.hash.Wyhash = .init(world.seed);
        hasher.update(@tagName(effect));
        hasher.update(&.{stage});
        hasher.update(std.mem.asBytes(&world.version));
        hasher.update(std.mem.asBytes(&world.next_sha));
        const drawn = hasher.final();
        if (drawn % 16 != 0) return;
        var prng: std.Random.DefaultPrng = .init(drawn);
        try world.changeOutside(a, repo, prng.random());
        repo.changed_outside = true;
        world.sharersChanged(repo, true);
    }

    /// A change of `repo` from outside the app, drawn from `random`.
    fn changeOutside(world: *World, a: Allocator, repo: *Repo, random: std.Random) !void {
        const w_ = world.w();
        const resting = repo.operation == null and repo.conflicts.items.len == 0;
        // The last draw stands for the rarer changes, each as often as the others share.
        const drawn = random.uintLessThan(u8, 18);
        switch (if (drawn == 17) 17 + random.uintLessThan(u8, 7) else drawn) {
            // A file is edited, or an edit taken back.
            0, 1 => if (resting) {
                const path = if (random.uintLessThan(u8, 16) == 0)
                    odd_files[random.uintLessThan(usize, odd_files.len)]
                else
                    files[random.uintLessThan(usize, files.len)];
                if (!changed(repo, path)) forget(&repo.edited, path);
                try world.writeFile(repo, path);
            },
            2 => if (resting and repo.changes.items.len != 0) {
                const taken_back = repo.changes.items[random.uintLessThan(usize, repo.changes.items.len)];
                unchange(repo, taken_back.path);
            },
            // Someone pushes to the remote's branch of the current one, and a fetch in a terminal
            // sees it.
            3 => if (world.remoteOf(repo.git, repo.branch)) |link| {
                if (world.upstreamRemote(repo)) |remote|
                    try world.pushedElsewhere(remote, "Commit from elsewhere", random);
                if (random.boolean()) try world.fetchNow(repo, link);
            },
            // The last commit is written again, though the remote has it.
            4 => if (resting) if (world.headCommit(repo)) |head| {
                const pushed = try world.reach(a, try world.trackingTips(a, repo.git));
                if (pushed.has(head)) {
                    const made = try world.makeCommit(.{
                        .parents = head.parents,
                        .tree = head.tree,
                        .summary = head.summary,
                        .description = head.description,
                        .author = head.author,
                    });
                    try world.setTip(repo, made.sha);
                }
            },
            // A branch is made, and checked out or left.
            5 => if (tipOf(repo)) |tip| if (refIn(repo.git.branches.items, outside_branch) == null) {
                try setRef(w_, &repo.git.branches, outside_branch, tip);
            },
            6 => if (resting and repo.git.branches.items.len != 0) {
                const branches = repo.git.branches.items;
                const branch = branches[random.uintLessThan(usize, branches.len)].name;
                world.switchTo(a, repo, branch) catch |e| switch (e) {
                    error.Failed, error.Rejected => {},
                    else => |other| return other,
                };
            },
            // The changes are stashed, or the newest stash is dropped.
            7 => if (repo.git.stashes.items.len != 0 and random.boolean()) {
                world.dropStash(repo) catch unreachable;
            } else if (repo.conflicts.items.len == 0 and tipOf(repo) != null) {
                try world.stashChanges(repo);
            },
            // A commit is made, or the newest ones get the tags of a release.
            8 => if (resting) {
                if (changed(repo, "notes.txt")) unchange(repo, "notes.txt");
                _ = try world.commitOn(repo, "Commit from a terminal", &.{"notes.txt"}, world.at(other_author));
            },
            9 => for (try world.walk(a, if (tipOf(repo)) |tip| &.{tip} else &.{}, 0, 8)) |c| {
                if (tagOf(repo.git, c.sha) != null or random.boolean()) continue;
                world.made_outside += 1;
                try setRef(w_, &repo.git.tags, try w_.print("v2.{d}", .{world.made_outside}), c.sha);
            },
            // A merge, rebase, cherry-pick or revert stops at a conflict, or a stash pop leaves
            // one; or what waits is given up.
            10 => if (repo.operation != null) {
                over(repo);
            } else if (repo.conflicts.items.len != 0) {
                giveUp(repo);
            } else try world.stopSomewhere(repo, random),
            // A worktree is added, or the newest removed, unless it is the one the app has open.
            11 => {
                const main = mainOf(repo);
                const linked = main.worktrees.items;
                if (linked.len < 2) {
                    world.made_outside += 1;
                    _ = try world.addWorktree(main, try w_.print("/r/wt-{d}", .{world.made_outside + 2}), detached);
                } else if (!eql(linked[linked.len - 1], repo.path)) {
                    world.dropWorktree(main, linked[linked.len - 1]);
                }
            },
            // The remote is set, or the branch published.
            12 => if (repo.git.remotes.items.len == 0) {
                _ = try world.remoteOrNew(demo_url);
                _ = try world.linkFor(repo, "origin", demo_url);
            } else if (tipOf(repo) != null and !eql(repo.branch, detached) and
                trackingOf(repo.git, repo.branch) == null)
            {
                const link = world.remoteOf(repo.git, repo.branch).?;
                world.push(a, repo, link, repo.branch, .publish) catch |e| switch (e) {
                    error.Failed, error.Rejected => {},
                    else => |other| return other,
                };
            },
            // The remote of the branch changes by itself, which a fetch sees.
            13 => if (world.remoteOf(repo.git, repo.branch)) |link| if (world.remoteAt(link.url)) |remote| {
                try world.remoteChanges(remote, random);
            },
            // A branch of its own, which the remote doesn't have yet.
            14 => if (repo.conflicts.items.len == 0) if (tipOf(repo)) |tip| {
                world.made_outside += 1;
                const name = try w_.print("topic-{d}", .{world.made_outside});
                try setRef(w_, &repo.git.branches, name, tip);
                repo.branch = name;
            },
            // A branch is deleted, the one checked out too, which leaves HEAD on a branch without
            // a commit.
            17 => if (repo.git.branches.items.len != 0) {
                const branches = repo.git.branches.items;
                const branch = branches[random.uintLessThan(usize, branches.len)].name;
                dropRef(&repo.git.branches, branch);
                dropUpstream(repo.git, branch);
            },
            // A branch is renamed, the one checked out too, which HEAD follows; its upstream stays.
            18 => if (repo.git.branches.items.len != 0) {
                const branches = repo.git.branches.items;
                const ref = &branches[random.uintLessThan(usize, branches.len)];
                world.made_outside += 1;
                const was = ref.name;
                const name = try w_.print("renamed-{d}", .{world.made_outside});
                ref.name = name;
                for (repo.git.upstreams.items) |*up| if (eql(up.branch, was)) {
                    up.branch = name;
                };
                const main = mainOf(repo);
                if (eql(main.branch, was)) main.branch = name;
                for (main.worktrees.items) |path| if (world.find(path)) |linked| {
                    if (eql(linked.branch, was)) linked.branch = name;
                };
            },
            // HEAD is set to no branch, at the commit it names.
            19 => if (tipOf(repo)) |tip| {
                repo.detached_at = tip;
                repo.branch = detached;
            },
            // The remote is removed, renamed or set to another URL.
            20 => if (repo.git.remotes.items.len != 0) {
                const at_ = random.uintLessThan(usize, repo.git.remotes.items.len);
                const link = &repo.git.remotes.items[at_];
                switch (random.uintLessThan(u8, 3)) {
                    0 => {
                        const name = link.name;
                        var i: usize = 0;
                        while (i < repo.git.upstreams.items.len) {
                            if (eql(repo.git.upstreams.items[i].remote, name))
                                _ = repo.git.upstreams.orderedRemove(i)
                            else
                                i += 1;
                        }
                        _ = repo.git.remotes.orderedRemove(at_);
                    },
                    1 => {
                        world.made_outside += 1;
                        const was = link.name;
                        link.name = try w_.print("remote-{d}", .{world.made_outside});
                        for (repo.git.upstreams.items) |*up| if (eql(up.remote, was)) {
                            up.remote = link.name;
                        };
                    },
                    else => {
                        const url = if (eql(link.url, demo_url)) "https://example.com/ada/moved.git" else demo_url;
                        _ = try world.remoteOrNew(url);
                        link.url = url;
                    },
                }
            },
            // `.gitignore` is edited, or git's identity or the repository's set or taken away.
            21 => switch (random.uintLessThan(u8, 3)) {
                0 => if (resting) {
                    try world.writeFile(repo, ".gitignore");
                    const text_ = if (eql(repo.ignored, "*.log\n")) "*.log\n*.txt\n" else "*.log\n";
                    try world.ignore(repo, text_);
                    world.sameAsHead(repo, ".gitignore");
                },
                1 => world.identity = if (world.identity == null)
                    .{ .name = author.name, .email = author.email }
                else
                    null,
                else => mainOf(repo).local_identity = if (mainOf(repo).local_identity == null)
                    .{ .name = other_author.name, .email = other_author.email }
                else
                    null,
            },
            // A tag is deleted.
            22 => if (repo.git.tags.items.len != 0) {
                _ = repo.git.tags.orderedRemove(random.uintLessThan(usize, repo.git.tags.items.len));
            },
            // A stash below the newest is dropped.
            23 => if (repo.git.stashes.items.len > 1) {
                _ = repo.git.stashes.orderedRemove(random.uintLessThan(usize, repo.git.stashes.items.len - 1));
            },
            // A cause that lasts begins, or the one there is ends.
            else => world.toggleCause(repo, random.uintLessThan(u8, causes)),
        }
    }

    /// What a run of a source the world runs posts: `Folder.Watch` starts `ReadChanges` once
    /// `disturb` changed its working tree since a run on it last started it, as a watcher that saw
    /// the change does (docs/adr/0157-the-watcher-and-the-tick-are-sources.md). `Clock.Minute`
    /// posts the world's time, which moves first by a drawn amount, mostly forward and now and
    /// then back, as a wall clock that is set jumps
    /// (docs/adr/0158-a-source-posts-the-time-and-a-message-carries-none.md). `Fetch.Due` posts
    /// by itself.
    pub fn post(
        world: *World,
        _: Allocator,
        comptime source: M.Source,
        request: M.SourceRequestOf(source),
        random: std.Random,
    ) !?S.Posted {
        switch (source) {
            .@"Folder.Watch" => {
                const repo = world.find(request.path) orelse return null;
                if (!repo.changed_outside) return null;
                repo.changed_outside = false;
                return .{ .task = .ReadChanges };
            },
            .@"Clock.Minute" => {
                world.tick(random);
                return .{ .notification = .{ .minute = .{ .milliseconds = world.now } } };
            },
            .@"Fetch.Due" => return error.AskedForAnInterval,
        }
    }

    /// Between two times the world gives, its time moves by up to one of these, in milliseconds:
    /// a second, a minute, an hour, a day, 30 days or 365 days…
    const time_steps = [_]i64{ 1_000, 60_000, 3_600_000, 86_400_000, 2_592_000_000, 31_536_000_000 };
    /// … each chosen as often as these say.
    const time_step_weights = [_]u8{ 8, 8, 6, 4, 2, 1 };
    /// One move in this many goes back.
    const time_back = 12;

    /// The world's time moves on, by a drawn amount of up to one of `time_steps`, and back in
    /// one move of `time_back`.
    fn tick(world: *World, random: std.Random) void {
        world.told = true;
        const by = random.intRangeAtMost(i64, 0, time_steps[random.weightedIndex(u8, &time_step_weights)]);
        world.now = if (random.uintLessThan(u8, time_back) == 0) world.now - by else world.now + by;
    }

    /// GitDesk's invariants: those about the live state, and those that need the world.
    /// The saved state names the working tree the core shows, with nothing in flight: the current
    /// repository and the worktree open in it. While the core shows none, it names none, or one
    /// whose folder is gone, which the next start tries again
    /// (docs/adr/0138-the-saved-state-names-the-working-tree-the-core-shows.md).
    fn checkSaved(world: *World, problems: *uim.sim.Problems) !void {
        const app = world.app;
        const current = app.current.get() orelse {
            const named = world.current orelse return;
            if (world.find(named) != null and !has(world.unreadable.items, named))
                try problems.add("the saved state names {s} as current, and the core shows none", .{named});
            return;
        };
        if (!gitdesk_app.optionalEql(world.current, current))
            return problems.add("the saved state names {?s} as current, and the core shows {s}", .{
                world.current, current,
            });
        const saved_worktree = for (world.open_worktrees.items) |open| {
            if (eql(open.repository, current)) break open.worktree;
        } else null;
        if (!gitdesk_app.optionalEql(saved_worktree, app.worktree.get()))
            try problems.add("the saved state names {?s} open in {s}, and the core shows {?s}", .{
                saved_worktree, current, app.worktree.get(),
            });
    }

    pub fn check(world: *World, quiet: bool, shown: *const Rt.Shown, problems: *uim.sim.Problems) !void {
        const app = world.app;
        try invariants.check(app.state(problems.arena, shown.calls(problems.arena)), shown.view, problems);

        const shown_status = app.status.get();
        if (shown_status) |s| {
            const of = s.repository orelse "";
            const current = app.workTree() orelse "no repository";
            if (!eql(of, current)) try problems.add("the status of {s} is shown for {s}", .{ of, current });
        }

        if (app.notice.get()) |failure| {
            if (failure.err.name == .Internal or failure.err.name == .@"Result.Invalid")
                try problems.add("a notice reports {t} of {t}: {s}", .{
                    failure.err.name, failure.op, failure.err.cause,
                });
        }
        if (shown.@"error") |err| if (err.name == .Internal or err.name == .@"Result.Invalid")
            try problems.add("{t} is shown: {s}", .{ err.name, err.cause });
        // A file the next commit includes in part is a change whose lines can be picked, is not left
        // out, and has some lines picked and some not.
        for (app.partialFiles()) |file| {
            if (!app.linesOfFileCanBePicked(file.path) or app.isExcluded(file.path))
                try problems.add("{s} is included in part, and its lines can't be picked", .{file.path});
            const all = gitdesk_app.lines.inclusionOfAll(problems.arena, file.hunks, file.picks);
            if (all != .some)
                try problems.add("{s} is included in part, and {t} of its lines are", .{ file.path, all });
        }
        // A shell's busy overlay says what the event says a call is doing.
        for (shown.running) |call| if (call.doing.len == 0)
            try problems.add("{t} is in flight, and the app core has no words for what it is doing", .{call.op});
        // The model's time is the one the world gave last, set by `minute` and by nothing else.
        const given: ?i64 = if (world.told) world.now else null;
        if (!uim.typed.eql(app.now, given))
            try problems.add("the model's time is {?d} ms, and the world gave {?d} ms last", .{ app.now, given });
        try checkTimes(shown, app.st(), app.now, problems);

        // Until the app's state has loaded, the core knows no repository.
        if (!quiet or shown.stack[0] == .StartErrorView) return;
        try world.checkSaved(problems);
        const mine_path = app.workTree() orelse return;
        // The repository the core shows is one on disk, and its status is that of the repository.
        const theirs = world.find(mine_path) orelse
            return problems.add("nothing is in flight, but {s} is current and not a repository", .{mine_path});
        const mine = shown_status orelse return;
        // The core holds a status from before the repository last changed only where the status
        // after a command couldn't be read, which it says
        // (docs/adr/0137-a-status-read-that-fails-after-a-command-is-read-again-and-then-said.md).
        if (mine.version < theirs.read_at orelse return) {
            if (!app.status_unread) try problems.add(
                "the status of {s} is from before it changed, and the core doesn't say so",
                .{mine_path},
            );
            return;
        }
        const fresh = try world.status(problems.arena, theirs);
        const converged = .{
            "branch",    "branches", "changes", "stash",       "stashFiles", "operation",
            "conflicts", "ahead",    "behind",  "lastFetched",
        };
        inline for (converged) |field| {
            if (!uim.typed.eql(@field(mine, field), @field(fresh, field))) try problems.add(
                "nothing is in flight, but the core's status differs from the repository in " ++ field,
                .{},
            );
        }
    }
};

/// A time is worded by how long before the model's time it was
/// (docs/adr/0152-a-time-is-worded-by-how-long-ago-it-was.md,
/// docs/adr/0158-a-source-posts-the-time-and-a-message-carries-none.md): each row of the history
/// shown says how long ago its commit was written, and the remote's button when `status` was last
/// fetched, as of `now`, in milliseconds, and by a date while the model has no time.
fn checkTimes(shown: *const Rt.Shown, status: t.Status, now: ?i64, problems: *uim.sim.Problems) !void {
    switch (shown.view_model) {
        inline else => |model| {
            const Model = @TypeOf(model);
            if (comptime @typeInfo(Model) != .@"struct") return;
            if (comptime @hasField(Model, "remote") and @FieldType(Model, "remote") == t.RemoteButton) {
                const said = model.remote.fetched;
                if (said == null and status.remote)
                    try problems.add("the remote's button doesn't say when the repository was fetched", .{});
                if (said != null and !status.remote)
                    try problems.add("the remote's button says {s}, without a remote", .{said.?});
                if (said) |words| if (!fetchedAgrees(words, status.lastFetched, now))
                    try problems.add("the remote's button says {s}, fetched at {?d} s, at {?d} ms", .{
                        words, status.lastFetched, now,
                    });
            }
            if (comptime Model == t.HistoryModel) {
                const list = model.commits orelse return;
                for (list.items) |commit| {
                    const who = commit.author orelse continue;
                    const byline = commit.byline orelse
                        return problems.add("{s} has an author and no byline", .{commit.sha});
                    const prefix = try problems.arena.print("{s} \u{00b7} ", .{who.name});
                    if (!std.mem.startsWith(u8, byline, prefix) or !agesAgree(byline[prefix.len..], who.time, now))
                        try problems.add("{s} says {s}, written at {d} s, at {?d} ms", .{
                            commit.sha, byline, who.time, now,
                        });
                }
            }
        },
    }
}

/// Whether the words of the remote's button say what `fetched` is as of `now`.
fn fetchedAgrees(words: []const u8, fetched: ?i64, now: ?i64) bool {
    const at = fetched orelse return eql(words, "Never fetched");
    const lead = "Last fetched ";
    if (!std.mem.startsWith(u8, words, lead)) return false;
    const rest = words[lead.len..];
    // From seven days on, the date in UTC.
    if (std.mem.endsWith(u8, rest, " UTC")) {
        const date = rest[0 .. rest.len - " UTC".len];
        return isDate(date) and agesAgree(date, at, now);
    }
    return !isDate(rest) and agesAgree(rest, at, now);
}

/// Whether `words` say how long before `now` (milliseconds) the time `at` (seconds) was: "just now"
/// under a minute and for a time after `now`, whole minutes, hours or days counted down below
/// seven days, and a date from then on, or for `now` null.
fn agesAgree(words: []const u8, at: i64, now_or_none: ?i64) bool {
    const now = now_or_none orelse return isDate(words);
    const past = now -| at *| std.time.ms_per_s;
    if (eql(words, "just now")) return past < std.time.ms_per_min;
    if (isDate(words)) return past >= std.time.ms_per_week;
    var parts = std.mem.splitScalar(u8, words, ' ');
    const count = std.fmt.parseInt(u32, parts.next() orelse return false, 10) catch return false;
    const unit = parts.next() orelse return false;
    if (!eql(parts.next() orelse return false, "ago") or parts.next() != null) return false;
    const units = [_]struct { []const u8, []const u8, i64, u32 }{
        .{ "minute", "minutes", std.time.ms_per_min, 59 },
        .{ "hour", "hours", std.time.ms_per_hour, 23 },
        .{ "day", "days", std.time.ms_per_day, 6 },
    };
    for (units) |u| {
        const one, const more, const length, const most = u;
        if (!eql(unit, if (count == 1) one else more)) continue;
        const n: i64 = count;
        return count >= 1 and count <= most and past >= n * length and past < (n + 1) * length;
    }
    return false;
}

/// Whether `words` are a date as a row says it: "2026-11-17 14:03".
fn isDate(words: []const u8) bool {
    if (words.len < 16) return false;
    const shape = words[words.len - 16 ..];
    return shape[4] == '-' and shape[7] == '-' and shape[10] == ' ' and shape[13] == ':';
}

/// Does a `.gitignore` that holds `text` leave out `path`?
fn ignoredBy(text: []const u8, path: []const u8) bool {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| if (ignores(line, path)) return true;
    return false;
}

/// Does the line `pattern` of a `.gitignore` leave out `path`? It is a path, or `*.ext`.
fn ignores(pattern: []const u8, path: []const u8) bool {
    if (std.mem.startsWith(u8, pattern, "*")) return std.mem.endsWith(u8, path, pattern[1..]);
    return eql(pattern, path);
}

// ---- refs, trees and the config of a repository ----

/// The commit HEAD of `repo` names: that of its branch, or the one it names without a branch. A
/// branch without a commit names none.
fn tipOf(repo: *const Repo) ?[]const u8 {
    if (eql(repo.branch, detached)) return if (repo.detached_at.len != 0) repo.detached_at else null;
    return refIn(repo.git.branches.items, repo.branch);
}

/// The commit `list` names `name`, if it names one.
fn refIn(list: []const Ref, name: []const u8) ?[]const u8 {
    for (list) |ref| if (eql(ref.name, name)) return ref.sha;
    return null;
}

/// `name` as `list` keeps it, if it has it.
fn refName(list: []const Ref, name: []const u8) ?[]const u8 {
    for (list) |ref| if (eql(ref.name, name)) return ref.name;
    return null;
}

/// The names of `list`.
fn refNames(a: Allocator, list: []const Ref) ![]const []const u8 {
    const names = try a.alloc([]const u8, list.len);
    for (names, list) |*name, ref| name.* = ref.name;
    return names;
}

/// The commits of `list`.
fn refShas(a: Allocator, list: []const Ref) ![]const []const u8 {
    const shas = try a.alloc([]const u8, list.len);
    for (shas, list) |*s, ref| s.* = ref.sha;
    return shas;
}

/// `list` names `sha` `name`, which lives as long as the list.
fn setRef(a: Allocator, list: *std.ArrayList(Ref), name: []const u8, sha: []const u8) !void {
    for (list.items) |*ref| if (eql(ref.name, name)) {
        ref.sha = sha;
        return;
    };
    try list.append(a, .{ .name = name, .sha = sha });
}

fn dropRef(list: *std.ArrayList(Ref), name: []const u8) void {
    for (list.items, 0..) |ref, i| if (eql(ref.name, name)) {
        _ = list.orderedRemove(i);
        return;
    };
}

/// A tag of `git` on the commit `sha`, if it has one.
fn tagOf(git: *const GitDir, sha: []const u8) ?[]const u8 {
    for (git.tags.items) |tag| if (eql(tag.sha, sha)) return tag.name;
    return null;
}

fn linkNamed(git: *GitDir, name: []const u8) ?*Link {
    for (git.remotes.items) |*link| if (eql(link.name, name)) return link;
    return null;
}

fn upstreamIn(git: *const GitDir, branch: []const u8) ?Upstream {
    for (git.upstreams.items) |up| if (eql(up.branch, branch)) return up;
    return null;
}

fn dropUpstream(git: *GitDir, branch: []const u8) void {
    for (git.upstreams.items, 0..) |up, i| if (eql(up.branch, branch)) {
        _ = git.upstreams.orderedRemove(i);
        return;
    };
}

/// The commit the upstream of `branch` names as the last fetch saw it: null without an upstream,
/// and where the remote no longer had it.
fn trackingOf(git: *const GitDir, branch: []const u8) ?[]const u8 {
    const up = upstreamIn(git, branch) orelse return null;
    for (git.remotes.items) |link| if (eql(link.name, up.remote)) return refIn(link.tracking.items, up.merge);
    return null;
}

/// Where the commit `wanted` is in `chain`.
fn placeIn(chain: []const *const Commit, wanted: []const u8) ?usize {
    for (chain, 0..) |c, i| if (eql(c.sha, wanted)) return i;
    return null;
}

fn blobIn(tree: []const Entry, path: []const u8) ?Blob {
    for (tree) |entry| if (eql(entry.path, path)) return entry.blob;
    return null;
}

fn entryByPath(_: void, x: Entry, y: Entry) bool {
    return std.mem.lessThan(u8, x.path, y.path);
}

/// `tree` with `edits` made, by path.
fn edited(a: Allocator, tree: []const Entry, edits: []const Edit) ![]const Entry {
    var out: std.ArrayList(Entry) = .empty;
    try out.appendSlice(a, tree);
    for (edits) |e| {
        const at = for (out.items, 0..) |entry, i| {
            if (eql(entry.path, e.path)) break i;
        } else null;
        if (e.blob) |b| {
            if (at) |i| out.items[i].blob = b else try out.append(a, .{ .path = e.path, .blob = b });
        } else if (at) |i| _ = out.orderedRemove(i);
    }
    std.mem.sort(Entry, out.items, {}, entryByPath);
    return out.items;
}

/// `base` with the changes of `commits`, oldest first, each file as the commit has it.
fn replayed(a: Allocator, base: []const Entry, commits: []const *const Commit) ![]const Entry {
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
fn mergedTree(a: Allocator, base: []const Entry, ours: []const Entry, theirs: []const Entry) ![]const Entry {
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

fn sameTree(x: []const Entry, y: []const Entry) bool {
    if (x.len != y.len) return false;
    for (x, y) |p, q| if (!eql(p.path, q.path) or p.blob != q.blob) return false;
    return true;
}

/// The files that differ from `from` in `to`, as changes, by path.
fn diffTrees(a: Allocator, from: []const Entry, to: []const Entry) ![]const t.Change {
    var out: std.ArrayList(t.Change) = .empty;
    for (from) |entry| if (blobIn(to, entry.path)) |b| {
        if (b != entry.blob) try out.append(a, .{ .path = entry.path, .kind = .modified });
    } else try out.append(a, .{ .path = entry.path, .kind = .deleted });
    for (to) |entry| if (blobIn(from, entry.path) == null) try out.append(a, .{ .path = entry.path, .kind = .new });
    std.mem.sort(t.Change, out.items, {}, byPath);
    return out.items;
}

fn indexOf(list: []const []const u8, item: []const u8) ?usize {
    for (list, 0..) |x, i| if (eql(x, item)) return i;
    return null;
}

fn has(list: []const []const u8, item: []const u8) bool {
    return indexOf(list, item) != null;
}

fn lessThan(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.lessThan(u8, x, y);
}

fn byPath(_: void, x: t.Change, y: t.Change) bool {
    return std.mem.lessThan(u8, x.path, y.path);
}

fn pathsOf(a: Allocator, changes: []const t.Change) ![]const []const u8 {
    const paths = try a.alloc([]const u8, changes.len);
    for (paths, changes) |*path, change| path.* = change.path;
    return paths;
}

fn hasChange(list: []const t.Change, path: []const u8) bool {
    for (list) |c| if (eql(c.path, path)) return true;
    return false;
}

fn remove(list: *std.ArrayList([]const u8), item: []const u8) void {
    if (indexOf(list.items, item)) |i| _ = list.orderedRemove(i);
}

/// Which lines of a file a change has when nothing left others: the first two to four, by its path;
/// none of a binary, an empty file or one whose mode changed, the one of a link, and two of a
/// submodule.
fn ownLines(path: []const u8) []const u32 {
    const first = [_]u32{ 1, 2, 3, 4 };
    if (specialOf(path)) |special| return switch (special) {
        .binary, .empty, .mode => &.{},
        .link => first[0..1],
        .submodule => first[0..2],
    };
    return first[0 .. 2 + @as(usize, @intCast(std.hash.Wyhash.hash(0, path) % 3))];
}

/// The numbers of the changed lines `hunks` hold, as the fake's diff names them ("new 2", "old
/// 3"), in ascending order; null where a changed line is not one of the fake's.
fn numbersOf(a: Allocator, hunks: []const t.DiffHunk) !?[]const u32 {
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

fn hasNumber(numbers: []const u32, n: u32) bool {
    return std.mem.findScalar(u32, numbers, n) != null;
}

/// The numbers of `x` and of `y`, in ascending order.
fn joined(a: Allocator, x: []const u32, y: []const u32) ![]const u32 {
    var all: std.ArrayList(u32) = .empty;
    try all.appendSlice(a, x);
    for (y) |n| if (!hasNumber(x, n)) try all.append(a, n);
    std.mem.sort(u32, all.items, {}, std.sort.asc(u32));
    return all.items;
}

/// The numbers of `x` that `y` doesn't hold.
fn without(a: Allocator, x: []const u32, y: []const u32) ![]const u32 {
    var left: std.ArrayList(u32) = .empty;
    for (x) |n| if (!hasNumber(y, n)) try left.append(a, n);
    return left.items;
}

/// The lines `list` holds of the file at `path`, if it holds any.
fn linesIn(list: []const Lines, path: []const u8) ?[]const u32 {
    for (list) |lines| if (eql(lines.path, path)) return lines.numbers;
    return null;
}

/// `list` holds `numbers` of the file at `path`; both live as long as the list, in `a`.
fn setLines(a: Allocator, list: *std.ArrayList(Lines), path: []const u8, numbers: []const u32) !void {
    const kept = try a.dupe(u32, numbers);
    for (list.items) |*lines| if (eql(lines.path, path)) {
        lines.numbers = kept;
        return;
    };
    try list.append(a, .{ .path = path, .numbers = kept });
}

/// `list` holds nothing of the file at `path`.
fn forget(list: *std.ArrayList(Lines), path: []const u8) void {
    for (list.items, 0..) |lines, i| if (eql(lines.path, path)) {
        _ = list.orderedRemove(i);
        return;
    };
}

/// A fresh GitDesk for the simulator: the app core, its runtime and the world.
pub const Core = struct {
    gpa: Allocator,
    app: *App,
    git: World,
    runtime: *Rt,
    world: S.World,

    pub fn create(gpa: Allocator) !*Core {
        const core = try gpa.create(Core);
        errdefer gpa.destroy(core);
        const app = App.create(gpa);
        errdefer app.destroy();
        core.* = .{ .gpa = gpa, .app = app, .git = try .init(gpa, app), .runtime = undefined, .world = .of(core) };
        core.runtime = Rt.create(gpa, .of(app));
        return core;
    }

    pub fn destroy(core: *Core) void {
        core.runtime.destroy();
        core.git.deinit();
        core.app.destroy();
        core.gpa.destroy(core);
    }

    pub fn execute(core: *Core, a: Allocator, comptime effect: M.Effect, job: *S.Job) !M.ResultOf(effect) {
        return core.git.execute(a, effect, job);
    }

    pub fn begin(core: *Core, seed: u64) !void {
        return core.git.begin(seed);
    }

    pub fn left(
        core: *Core,
        a: Allocator,
        comptime effect: M.Effect,
        job: *S.Job,
        failure: S.Rt.OpError,
        random: std.Random,
    ) !void {
        return core.git.leaveWork(a, effect, job, failure, random);
    }

    pub fn candidates(
        core: *Core,
        a: Allocator,
        place: S.Place,
        field: []const u8,
        _: *const Rt.Shown,
    ) !?uim.sim.Candidates {
        return core.git.candidates(a, place, field);
    }

    pub fn disturb(core: *Core, a: Allocator, random: std.Random) !?M.Notification {
        return core.git.disturb(a, random);
    }

    pub fn post(
        core: *Core,
        a: Allocator,
        comptime source: M.Source,
        request: M.SourceRequestOf(source),
        random: std.Random,
    ) !?S.Posted {
        return core.git.post(a, source, request, random);
    }

    pub fn check(core: *Core, sim: *const S.Simulator, shown: *const Rt.Shown, problems: *uim.sim.Problems) !void {
        return core.git.check(sim.quiet(), shown, problems);
    }
};

/// Makes the cores of a simulation.
pub const Maker = struct {
    gpa: Allocator,

    pub fn make(maker: *const Maker) !*Core {
        return Core.create(maker.gpa);
    }
};
