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

const Commit = struct {
    sha: []const u8,
    summary: []const u8,
    pushed: bool,
    tags: std.ArrayList([]const u8) = .empty,
    /// The changes it committed, which undoing it brings back.
    files: []const t.Change = &.{},
    /// The message after the summary.
    description: []const u8 = "",
    /// It has two parents: a rebase that writes it again would leave it out.
    merge: bool = false,
    author: t.Author = author,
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
    /// The files in which the last commit differs from the one the stash was made on: those the
    /// commits made since changed, and those of the commits dropped since. A pop merges the
    /// stash's changes of them with these.
    since: std.ArrayList([]const u8) = .empty,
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
    remote: bool,
    branch: []const u8 = "main",
    default: []const u8 = "main",
    branches: std.ArrayList([]const u8) = .empty,
    /// The branches with an upstream on the remote, which the remote has.
    published: std.ArrayList([]const u8) = .empty,
    /// The branches the remote has: those published, and those it keeps of a branch deleted or
    /// renamed here.
    remote_branches: std.ArrayList([]const u8) = .empty,
    ahead: u32 = 0,
    behind: u32 = 0,
    /// Commits on the remote that a fetch has not seen yet.
    remote_ahead: u32 = 0,
    unpushed_tags: u32 = 0,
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
    /// The stashes, the newest last: git keeps them one above the other, and a pop or a drop
    /// takes the newest.
    stashes: std.ArrayList(Stash) = .empty,
    /// The merge, rebase, cherry-pick or revert that waits, as git keeps it. Conflicted files
    /// without one are those a command left that is over, which the status names.
    operation: ?t.Operation = null,
    conflicts: std.ArrayList([]const u8) = .empty,
    /// The conflicted files that were resolved, which undoing brings back: git keeps what it needs
    /// for that until the index is set back.
    resolved: std.ArrayList([]const u8) = .empty,
    /// The files that a command which stopped at a conflict changed, and were unchanged before it:
    /// giving it up sets them back.
    applied: std.ArrayList([]const u8) = .empty,
    /// How many commits the rebase or cherry-pick in progress still has to apply: continuing it
    /// stops at each.
    pending: u32 = 0,
    /// The merge in progress is that of a pull: once it is over, nothing of the remote is missing.
    pulling: bool = false,
    /// The merge in progress is a squash merge, which makes a commit of one parent.
    squashing: bool = false,
    /// The name of the remote, while it has one.
    remote_name: []const u8 = "origin",
    /// The URL of the remote, while it has one.
    url: []const u8 = "https://example.com/ada/demo.git",
    /// What `.gitignore` at the top of its working tree holds, and what that of the last commit
    /// holds where it has one.
    ignored: []const u8 = "",
    head_ignored: []const u8 = "",
    /// The files git doesn't track that `.gitignore` leaves out: no changes while it does.
    hidden: std.ArrayList(t.Change) = .empty,
    /// The name and email of its own git config, which its commits have; null for git's global one.
    local_identity: ?t.Identity = null,
    /// Newest first.
    commits: std.ArrayList(Commit) = .empty,
    /// The commits as they were before a command dropped or wrote again some of them, the latest
    /// last: git keeps a commit that left the branch, and reads its history by its sha.
    former: std.ArrayList([]const Commit) = .empty,
    /// The linked worktrees, by their paths: of a main worktree, each a repository of the world
    /// whose `main` is this one; empty for a linked one.
    worktrees: std.ArrayList([]const u8) = .empty,
    /// The main worktree a linked one belongs to; null for a main one. A linked worktree has a
    /// working tree, an index, a HEAD and what waits of its own, and starts with copies of the
    /// main one's branches and commits, which it keeps apart from then on
    /// (docs/adr/0118-the-fake-gits-linked-worktree-is-a-repository-its-main-one-lists.md).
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

/// The files the first commit of the ordinary state's repositories adds: all of `files` but
/// `notes.txt`, which is new.
const committed_at_start = [_]t.Change{
    .{ .path = "app.js", .kind = .new },
    .{ .path = "README.md", .kind = .new },
    .{ .path = "src/main.zig", .kind = .new },
};
/// Those of a repository that starts with a `.gitignore`.
const committed_ignoring = committed_at_start ++ [_]t.Change{.{ .path = ".gitignore", .kind = .new }};

/// Where a user could make or find a repository: one the world holds, a new one, and none.
const folders = [_][]const u8{ "/r/gitdesk-ux-test", "/work/new", "" };

/// A branch someone makes outside the app.
const outside_branch = "side";

/// What a detached HEAD is called as a branch, as the status of the executors calls it.
const detached = "HEAD";

/// A repository GitDesk knows whose folder is gone.
const gone = "/r/gone";

/// The file a command that stops at a conflict leaves conflicted, but for a stash pop, which
/// leaves those of the stash conflicted that it merges with other changes.
const conflicted = "app.js";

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

/// The fake git, with the app core it is checked against.
pub const World = struct {
    /// Holds the repositories; freed with the world.
    arena: std.heap.ArenaAllocator,
    app: *App,
    /// The session's seed: what the fake does at random, it works out from it.
    seed: u64 = 0,
    /// The repositories on disk.
    repos: std.ArrayList(*Repo) = .empty,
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

    const Failed = error{ Failed, Rejected };
    const Error = Failed || Allocator.Error;

    /// The ordinary state: two repositories, both known, the first with a
    /// history long enough to page. `begin` replaces it with the state of a seed.
    pub fn init(gpa: Allocator, app: *App) !World {
        var world: World = .{ .arena = .init(gpa), .app = app, .now = author.time * std.time.ms_per_s };
        errdefer world.arena.deinit();
        _ = try world.ordinary();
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
        const first = try world.ordinary();
        // One session in three starts in the ordinary state.
        var prng: std.Random.DefaultPrng = .init(seed);
        if (prng.random().uintLessThan(u8, 3) != 0) try world.vary(first, prng.random());
    }

    /// Builds the ordinary state, and returns its first repository.
    fn ordinary(world: *World) !*Repo {
        const first = try world.add("/r/gitdesk-ux-test", true);
        first.commits.items[0].files = &committed_at_start;
        try first.branches.append(world.w(), "feature-x");
        try first.published.append(world.w(), "feature-x");
        try first.remote_branches.append(world.w(), "feature-x");
        try first.changes.append(world.w(), .{ .path = "app.js", .kind = .modified });
        try first.changes.append(world.w(), .{ .path = "notes.txt", .kind = .new });
        for (0..70) |n| {
            const summary = try world.w().print("Commit {d}", .{n + 1});
            // Each changed one of the files the first commit added.
            try first.commits.insert(world.w(), 0, .{
                .sha = try world.sha(),
                .summary = summary,
                .pushed = true,
                .files = try world.w().dupe(t.Change, &.{.{
                    .path = committed_at_start[n % committed_at_start.len].path,
                    .kind = .modified,
                }}),
                .author = if (n % 3 == 1) other_author else author,
            });
        }
        // It was last fetched when Grace wrote her commits.
        first.fetched = other_author.time;
        const other = try world.add("/work/other", true);
        other.commits.items[0].files = &committed_at_start;
        try world.known.appendSlice(world.w(), &.{ first.path, other.path });
        world.current = first.path;
        // Two linked worktrees, each at the newest commit without a branch.
        for ([_][]const u8{ "/r/wt-1", "/r/wt-2" }) |path| _ = try world.addWorktree(first, path, detached);
        return first;
    }

    /// A linked worktree of `main` at `path`, with `branch` checked out, or the newest commit of
    /// `main` without one for `detached`.
    fn addWorktree(world: *World, main: *Repo, path: []const u8, branch: []const u8) !*Repo {
        const a = world.w();
        const linked = try a.create(Repo);
        linked.* = .{
            .path = try world.keep(path),
            .remote = main.remote,
            .branch = try world.keep(branch),
            .default = main.default,
            .remote_name = main.remote_name,
            .main = main,
        };
        try linked.branches.appendSlice(a, main.branches.items);
        try linked.published.appendSlice(a, main.published.items);
        try linked.remote_branches.appendSlice(a, main.remote_branches.items);
        for (main.commits.items) |c| {
            var copy = c;
            copy.tags = .empty;
            try copy.tags.appendSlice(a, c.tags.items);
            try linked.commits.append(a, copy);
        }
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
            repo.remote = false;
            repo.published.clearRetainingCapacity();
            repo.remote_branches.clearRetainingCapacity();
            for (repo.commits.items) |*c| c.pushed = false;
        }
        switch (r.uintLessThan(u8, 6)) {
            0, 1 => repo.branch = "feature-x",
            2 => {
                try repo.branches.append(a, "topic");
                repo.branch = "topic";
            },
            3 => repo.branch = detached,
            else => {},
        }
        if (one(r, 2)) try repo.branches.append(a, outside_branch);
        for (0..r.uintLessThan(u8, 4)) |n| {
            const summary = try a.print("Local commit {d}", .{n + 1});
            try world.record(repo, summary, &.{.{ .path = "src/main.zig", .kind = .modified }});
        }
        if (repo.remote) switch (r.uintLessThan(u8, 4)) {
            0, 1 => repo.behind = 2,
            2 => repo.remote_ahead = 1,
            else => {},
        };
        // Releases: tags on some of the newest commits.
        if (!one(r, 3)) {
            for (repo.commits.items[0..8], 0..) |*c, n| {
                if (one(r, 2)) try c.tags.append(a, try a.print("v1.{d}", .{8 - n}));
            }
            if (repo.remote and one(r, 2)) repo.unpushed_tags = 1;
        }
        if (one(r, 2)) {
            // Now and then an older stash lies below it.
            if (one(r, 3)) try putAway(a, repo, &.{.{ .path = "notes.txt", .kind = .modified }});
            try putAway(a, repo, &.{.{ .path = "README.md", .kind = .modified }});
            // A commit since the stash changed the file the stash holds.
            if (one(r, 2)) try world.record(repo, "Edit the README", &.{.{ .path = "README.md", .kind = .modified }});
        }
        if (one(r, 3)) while (repo.worktrees.items.len != 0) world.dropWorktree(repo, repo.worktrees.items[0]);
        switch (r.uintLessThan(u8, 6)) {
            0 => repo.changes.clearRetainingCapacity(),
            1 => try stopSomewhere(a, repo, r),
            else => {},
        }
        // A remote that is not called `origin`.
        if (repo.remote and one(r, 4)) repo.remote_name = "upstream";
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
        // The repository's own name and email, and what it ignores.
        if (one(r, 4)) repo.local_identity = .{ .name = "Ada at work", .email = "ada@work.example.com" };
        // Now and then a cause that lasts is on from the start.
        if (one(r, 8)) world.toggleCause(repo, r.uintLessThan(u8, causes));
        if (one(r, 3)) {
            repo.ignored = "*.log\n";
            repo.head_ignored = repo.ignored;
            repo.commits.items[repo.commits.items.len - 1].files = &committed_ignoring;
        }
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
    fn stopSomewhere(a: Allocator, repo: *Repo, r: std.Random) !void {
        const operations = [_]t.Operation{ .merge, .rebase, .cherryPick, .revert, .conflictsLeft };
        const operation = operations[r.uintLessThan(usize, operations.len)];
        const pending: u32 = switch (operation) {
            .rebase, .cherryPick => r.uintLessThan(u32, 2),
            else => 0,
        };
        try stopAt(a, repo, operation, pending);
        if (operation == .conflictsLeft and repo.stashes.items.len == 0)
            try putAway(a, repo, &.{.{ .path = conflicted, .kind = .modified }});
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

    fn sha(world: *World) ![]const u8 {
        defer world.next_sha += 1;
        return world.w().print("{x:0>7}", .{world.next_sha});
    }

    /// `text`, for as long as the world lives.
    fn keep(world: *World, text: []const u8) ![]const u8 {
        return world.w().dupe(u8, text);
    }

    fn add(world: *World, path: []const u8, remote: bool) !*Repo {
        const repo = try world.w().create(Repo);
        repo.* = .{ .path = try world.keep(path), .remote = remote };
        try repo.branches.append(world.w(), "main");
        if (remote) {
            try repo.published.append(world.w(), "main");
            try repo.remote_branches.append(world.w(), "main");
        }
        try repo.commits.append(world.w(), .{ .sha = try world.sha(), .summary = "Initial commit", .pushed = remote });
        try world.repos.append(world.w(), repo);
        return repo;
    }

    fn find(world: *World, path: []const u8) ?*Repo {
        for (world.repos.items) |repo| if (eql(repo.path, path)) return repo;
        return null;
    }

    /// A new repository at `path`, where there must be none yet.
    fn addNew(world: *World, path: []const u8, remote: bool) !*Repo {
        if (path.len == 0) return world.fail("no folder is named", .{});
        if (world.find(path) != null) return world.fail("{s} already holds a repository", .{path});
        // A linked worktree's folder holds its files, and a `.git` file that names the repository.
        for (world.repos.items) |repo| if (has(repo.worktrees.items, path))
            return world.fail("fatal: destination path '{s}' already exists and is not an empty directory.", .{path});
        // A clone refuses a folder a command left files in; `git init` makes a repository of any.
        if (remote and world.leftAt(path) == .half)
            return world.fail("fatal: destination path '{s}' already exists and is not an empty directory.", .{path});
        world.forgetLeftover(path);
        return world.add(path, remote);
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
    /// session's seed and how many commits the repository has: what such a
    /// command does at random it does again until the history changes, in
    /// whatever order the effects of a session end.
    fn chance(world: *const World, repo: *const Repo, effect: M.Effect, named: []const u8) u64 {
        var hasher: std.hash.Wyhash = .init(world.seed);
        hasher.update(@tagName(effect));
        hasher.update(named);
        hasher.update(std.mem.asBytes(&@as(u64, repo.commits.items.len)));
        return hasher.final();
    }

    /// Does the command stop at a conflict? One in three does.
    fn conflicts(world: *const World, repo: *const Repo, effect: M.Effect, named: []const u8) bool {
        return world.chance(repo, effect, named) % 3 == 0;
    }

    /// A command stopped at a conflict: `repo` is in the middle of
    /// `operation`, which has `pending` more commits to apply. For
    /// `conflictsLeft` the command is over, and git keeps nothing of it.
    fn stopAt(a: Allocator, repo: *Repo, operation: t.Operation, pending: u32) !void {
        repo.operation = if (operation == .conflictsLeft) null else operation;
        repo.pending = pending;
        repo.squashing = false;
        repo.conflicts.clearRetainingCapacity();
        repo.resolved.clearRetainingCapacity();
        repo.applied.clearRetainingCapacity();
        try repo.conflicts.append(a, conflicted);
        if (!changed(repo, conflicted)) {
            try repo.changes.append(a, .{ .path = conflicted, .kind = written(repo, conflicted) });
            try repo.applied.append(a, conflicted);
        }
    }

    /// Does a pop of `stash` stop at a conflict in `file` of it? One time in three where the
    /// index or the commits since the stash changed the file too, if git tracks it.
    fn popConflicts(world: *const World, repo: *const Repo, stash: *const Stash, file: t.Change) bool {
        if (file.kind == .new) return false;
        if (!has(repo.staged.items, file.path) and !has(stash.since.items, file.path)) return false;
        return world.conflicts(repo, .@"Git.StashPop", file.path);
    }

    /// The command that runs stops at a conflict, as `stopAt` leaves it, and fails.
    fn stop(world: *World, repo: *Repo, operation: t.Operation, pending: u32) Error {
        stopAt(world.w(), repo, operation, pending) catch |e| return e;
        return world.fail("CONFLICT (content): Merge conflict in {s}", .{conflicted});
    }

    /// The current branch of `repo` is rebased onto `branch`, which may stop at a conflict, and
    /// once more at its next commit. Changes git tracks make it refuse, untracked files don't.
    fn rebaseOnto(world: *World, repo: *Repo, effect: M.Effect, branch: []const u8) Error!void {
        try world.noRebase(repo);
        try world.noTrackedChanges(repo, "rebase");
        if (eql(branch, repo.branch)) return;
        try world.identified(repo);
        const drawn = world.chance(repo, effect, branch);
        if (drawn % 3 == 0) return world.stop(repo, .rebase, @intCast(drawn / 3 % 2));
        repo.ahead += 1;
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

    /// The change that a merge of `named` brings, by the seed: what the commits of the branch
    /// changed.
    fn brought(world: *const World, repo: *const Repo, effect: M.Effect, named: []const u8) t.Change {
        const path = files[world.chance(repo, effect, named) / 3 % files.len];
        return .{ .path = path, .kind = if (inHead(repo, path)) .modified else .new };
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
    /// one: git refuses, and changes nothing.
    fn untouched(world: *World, repo: *const Repo, paths: []const []const u8) Failed!void {
        for (paths) |path| if (changeOf(repo, path)) |change| {
            const untracked = change.kind == .new and !inIndex(repo, path);
            const which = if (untracked)
                "The following untracked working tree files"
            else
                "Your local changes to the following files";
            return world.fail("error: {s} would be overwritten by merge:\n\t{s}\nAborting", .{ which, path });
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

    /// The commits of `repo` from the newest down to the one at `last` were written again:
    /// each is a new commit that is not pushed, and the remote keeps the old ones.
    fn rewritten(world: *World, repo: *Repo, last: usize) !void {
        for (repo.commits.items[0 .. last + 1]) |*c| {
            if (c.pushed) {
                repo.behind += 1;
                repo.ahead += 1;
            }
            c.pushed = false;
            c.sha = try world.sha();
        }
    }

    /// The place of the oldest of the commits `named`, which a reorder or a squash writes again
    /// from: each must be a commit of the current branch, and no commit from it on a merge. When
    /// the oldest is `kept`, the commit a reorder moves commits just after, it keeps its sha, and
    /// only those after it are written again.
    fn rewritable(world: *World, repo: *const Repo, named: []const []const u8, kept: ?[]const u8) Failed!usize {
        var oldest: usize = 0;
        for (named) |one_named| oldest = @max(oldest, indexOfCommit(repo, one_named) orelse return world.fail(
            "{s} is not a commit of the current branch that can be written again",
            .{one_named},
        ));
        const keeps = if (kept) |onto| eql(repo.commits.items[oldest].sha, onto) else false;
        for (repo.commits.items[0 .. oldest + @intFromBool(!keeps)]) |c| if (c.merge)
            return world.fail("the commit {s} is a merge, and is not written again", .{c.sha});
        return oldest;
    }

    /// The commits of `repo` were reordered or squashed from `before`, the history as it was,
    /// which is kept. Counted from the oldest, those that keep their place and their parent keep
    /// their sha, as git's rebase leaves them; the rest are written again.
    fn writtenAgain(world: *World, repo: *Repo, before: []const Commit) !void {
        try repo.former.append(world.w(), try world.w().dupe(Commit, before));
        const now = repo.commits.items;
        var kept: usize = 0;
        while (kept < @min(now.len, before.len) and
            eql(now[now.len - 1 - kept].sha, before[before.len - 1 - kept].sha)) kept += 1;
        if (kept < now.len) try world.rewritten(repo, now.len - 1 - kept);
    }

    /// The `count` commits of its own of `branch`, newest first, which left the history of the
    /// current branch of `repo` at its `fork`-th commit. git keeps them, so their history is read
    /// as that of any commit.
    fn branchCommits(world: *World, repo: *Repo, branch: []const u8, fork: usize, count: usize) ![]const Commit {
        var hasher: std.hash.Wyhash = .init(world.seed);
        hasher.update(branch);
        hasher.update(repo.commits.items[fork].sha);
        const base: u32 = 0xc000000 | @as(u32, @truncate(hasher.final() & 0xfffff0));
        if (count == 0) return &.{};
        const newest = try world.w().print("{x:0>7}", .{base + count - 1});
        if (historyOf(repo, newest)) |known| return known[0..count];
        const history = try world.w().alloc(Commit, count + repo.commits.items.len - fork);
        for (history[0..count], 0..) |*c, i| c.* = .{
            .sha = try world.w().print("{x:0>7}", .{base + count - 1 - i}),
            .summary = try world.w().print("Commit {d} of {s}", .{ count - i, branch }),
            .pushed = false,
            .files = try world.w().dupe(t.Change, &.{world.brought(repo, .@"Git.Compare", branch)}),
            .author = other_author,
        };
        @memcpy(history[count..], repo.commits.items[fork..]);
        try repo.former.append(world.w(), history);
        return history[0..count];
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
        const first_page = repo.commits.items[0..@min(repo.commits.items.len, t.page_size)];
        const commits = try a.alloc(t.CommitInfo, first_page.len);
        for (commits, first_page) |*info, commit| info.* = try infoOf(a, commit);
        const upstream = repo.remote and has(repo.published.items, repo.branch);
        return .{
            .version = world.version,
            .repository = repo.path,
            .branch = repo.branch,
            .defaultBranch = repo.default,
            .branches = try a.dupe([]const u8, repo.branches.items),
            .published = try a.dupe([]const u8, repo.published.items),
            .remote = repo.remote,
            .remoteName = if (repo.remote) repo.remote_name else null,
            // Counted against the upstream of the branch: without one, there is none to count.
            .ahead = if (upstream) repo.ahead else 0,
            .behind = if (upstream) repo.behind else 0,
            .unpushedTags = repo.unpushed_tags,
            .lastFetched = repo.fetched,
            .changes = try a.dupe(t.Change, repo.changes.items),
            .stash = repo.stashes.items.len != 0,
            .stashFiles = if (newestStash(repo)) |s| try a.dupe(t.Change, s.files.items) else &.{},
            .operation = operationOf(repo),
            .conflicts = try a.dupe([]const u8, repo.conflicts.items),
            .commits = commits,
            .totalCommits = @intCast(repo.commits.items.len),
            .worktrees = try world.worktreesOf(a, repo),
        };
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
            .head = if (repo.commits.items.len != 0) repo.commits.items[0].sha else null,
            .main = repo.main == null,
        };
    }

    fn infoOf(a: Allocator, commit: Commit) !t.CommitInfo {
        return .{
            .sha = commit.sha,
            .summary = commit.summary,
            .pushed = commit.pushed,
            .tags = try a.dupe([]const u8, commit.tags.items),
            .author = commit.author,
            .description = if (commit.description.len != 0) commit.description else null,
            .merge = commit.merge,
        };
    }

    fn record(world: *World, repo: *Repo, summary: []const u8, committed: []const t.Change) !void {
        const who = mainOf(repo).local_identity orelse world.identity;
        const made: Commit = .{
            .sha = try world.sha(),
            .summary = try world.w().dupe(u8, summary),
            .pushed = false,
            .files = try world.w().dupe(t.Change, committed),
            .author = .{
                .name = if (who) |identity| identity.name else author.name,
                .email = if (who) |identity| identity.email else author.email,
                .time = world.seconds(),
                .offset = author.offset,
            },
        };
        try repo.commits.insert(world.w(), 0, made);
        repo.ahead += 1;
        try sinceStash(world.w(), repo, committed);
        if (hasChange(committed, ".gitignore")) repo.head_ignored = repo.ignored;
    }

    /// A commit that changed `moved` was made or dropped: the last commit differs in them from the
    /// one each stash was made on.
    fn sinceStash(a: Allocator, repo: *Repo, moved: []const t.Change) !void {
        for (repo.stashes.items) |*stash| for (moved) |file| {
            if (!has(stash.since.items, file.path)) try stash.since.append(a, file.path);
        };
    }

    /// The newest stash of `repo`, which a pop or a drop takes.
    fn newestStash(repo: *Repo) ?*Stash {
        if (repo.stashes.items.len == 0) return null;
        return &repo.stashes.items[repo.stashes.items.len - 1];
    }

    /// The newest stash of `repo` is popped or dropped; the one below it, if any, is the newest.
    fn dropStash(world: *World, repo: *Repo) Failed!void {
        if (repo.stashes.pop() == null) return world.fail("No stash entries found.", .{});
    }

    /// `changes` are put away on a new stash of `repo`, as git lists them: those git tracks by
    /// path, then the untracked ones by path.
    fn putAway(a: Allocator, repo: *Repo, changes: []const t.Change) !void {
        var stash: Stash = .{ .ignored = repo.ignored };
        for ([_]bool{ false, true }) |untracked_part| for (changes) |file| {
            const untracked = file.kind == .new and !inIndex(repo, file.path);
            if (untracked == untracked_part) try stash.files.append(a, file);
        };
        const tracked = for (stash.files.items, 0..) |file, i| {
            if (file.kind == .new and !inIndex(repo, file.path)) break i;
        } else stash.files.items.len;
        for (stash.files.items[0..tracked]) |file| if (file.kind == .new) try stash.added.append(a, file.path);
        std.mem.sort(t.Change, stash.files.items[0..tracked], {}, byPath);
        std.mem.sort(t.Change, stash.files.items[tracked..], {}, byPath);
        try repo.stashes.append(a, stash);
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
        if (world.find(path)) |repo| repo.read_at = null;
    }

    pub fn execute(world: *World, a: Allocator, comptime effect: M.Effect, job: *S.Job) !M.ResultOf(effect) {
        const request = @field(job.request.effect.?, @tagName(effect));
        world.changing(effect, job.request.subject);
        if (try world.lasting(a, effect, request, job.request.subject, job)) |cause| {
            if (effect == .@"Git.Status") try world.unread(request.repository);
            return job.fail(.@"Git.Failed", cause);
        }
        const ran = world.run(a, effect, request, job.request.subject);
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
                has(repo.?.published.items, request.branch),
            else => false,
        };
        if (reaches_remote) if (world.remote_trouble) |trouble| {
            const url = if (effect == .@"Git.Clone") request.source else if (repo) |r| r.url else "";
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
            .@"Git.Fetch", .@"Git.Pull" => if (repo) |r| if (r.remote and random.boolean()) world.fetchNow(r),
            // A push that sent the tags and not the branch.
            .@"Git.Push" => if (repo) |r| if (random.boolean()) {
                r.unpushed_tags = 0;
            },
            // A discard that reached some of its files: the index is that of the last commit.
            .@"Git.ResetHard", .@"Git.Clean" => if (repo) |r| {
                var i: usize = 0;
                while (i < r.changes.items.len) {
                    const change = r.changes.items[i];
                    const untracked = change.kind == .new and !inIndex(r, change.path);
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
            .@"Git.StashPush" => if (repo) |r| if (random.boolean() and r.changes.items.len != 0) {
                try putAway(world.w(), r, r.changes.items);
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
                1 => if (request.deleteRemote and has(r.published.items, request.branch))
                    remove(&r.remote_branches, request.branch),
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
                const repo = world.find(request.path) orelse try world.add(request.path, false);
                return .{ .path = repo.path };
            },
            .@"Git.Diff" => {
                const repo = try world.subjectRepo(subject);
                // The diff of commits without a file names the files they changed, by path.
                const touched: []const t.Change = switch (request.of()) {
                    .commits => |picked| try world.filesBetween(a, repo, picked.shas),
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
                return .{
                    .path = request.of().path(),
                    .canExpand = request != .wholeFile,
                    .files = touched,
                    .hunks = hunks,
                };
            },
            .@"Git.Log" => {
                const all = historyOf(try world.subjectRepo(subject), request.from) orelse
                    return world.fail("fatal: bad revision '{s}'", .{request.from});
                const from = @min(request.offset, all.len);
                const to = @min(all.len, from + request.limit);
                const commits = try a.alloc(t.CommitInfo, to - from);
                for (commits, all[from..to]) |*info, c| info.* = try infoOf(a, c);
                return .{ .commits = commits, .total = @intCast(all.len) };
            },
            // The commits each branch has that the other hasn't, newest first. The fake keeps one
            // history: another branch left it, by the seed, a few commits back, and has a few of
            // its own, which git keeps as any commit.
            .@"Git.Compare" => {
                const repo = try world.subjectRepo(subject);
                if (!has(repo.branches.items, request.branch))
                    return world.fail("fatal: bad revision 'HEAD...{s}'", .{request.branch});
                if (eql(request.branch, repo.branch)) return .{ .ahead = &.{}, .behind = &.{} };
                const drawn = world.chance(repo, effect, request.branch);
                const fork = @min(drawn % 4, repo.commits.items.len - 1);
                const ahead = try a.alloc(t.CommitInfo, fork);
                for (ahead, repo.commits.items[0..fork]) |*info, c| info.* = try infoOf(a, c);
                const own = try world.branchCommits(repo, request.branch, fork, @intCast(drawn / 4 % 3));
                const behind = try a.alloc(t.CommitInfo, own.len);
                for (behind, own) |*info, c| info.* = try infoOf(a, c);
                return .{ .ahead = ahead, .behind = behind };
            },

            // ---- repositories ----
            .@"Git.Init" => return .{ .path = (try world.addNew(request.path, false)).path },
            .@"Git.Clone" => _ = try world.addNew(request.path, true),
            // A URL gives the repository its remote, `origin` if it had none; no branch is published
            // to it yet.
            .@"Git.SetRemote" => if (request.remoteUrl) |url| {
                const repo = try world.subjectRepo(subject);
                if (!repo.remote) repo.remote_name = "origin";
                repo.remote = true;
                if (eql(repo.remote_name, "origin")) repo.url = try world.keep(url);
            },
            // origin goes, with what git knew of its branches: nothing is pushed or published.
            .@"Git.RemoveRemote" => {
                const repo = try world.subjectRepo(subject);
                if (!repo.remote or !eql(repo.remote_name, "origin"))
                    return world.fail("error: No such remote: 'origin'", .{});
                repo.remote = false;
                repo.published.clearRetainingCapacity();
                repo.remote_branches.clearRetainingCapacity();
                repo.ahead = 0;
                repo.behind = 0;
                repo.remote_ahead = 0;
                repo.unpushed_tags = 0;
                for (repo.commits.items) |*c| c.pushed = false;
            },
            .@"Git.RepositorySettings" => {
                const repo = try world.subjectRepo(subject);
                const origin = repo.remote and eql(repo.remote_name, "origin");
                return .{
                    .remoteUrl = if (origin) repo.url else null,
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
                if (!has(main.branches.items, request.branch))
                    return world.fail("fatal: invalid reference: {s}", .{request.branch});
                if (world.checkedOutAt(main, request.branch)) |at|
                    return world.fail("fatal: '{s}' is already used by worktree at '{s}'", .{ request.branch, at });
                _ = try world.addWorktree(main, request.path, request.branch);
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
            },
            .@"File.AppendLine" => {
                const repo = try world.subjectRepo(subject);
                try world.writeFile(repo, request.path);
                if (eql(request.path, ".gitignore"))
                    try world.ignore(repo, try world.w().print("{s}{s}\n", .{ repo.ignored, request.line }));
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
                for (request.paths) |path| if (!changed(repo, path) and !inHead(repo, path))
                    return world.fail("fatal: pathspec '{s}' did not match any files", .{path});
                for (request.paths) |path| {
                    if (changed(repo, path) and !has(repo.staged.items, path))
                        try repo.staged.append(world.w(), try world.keep(path));
                }
            },
            .@"Git.Commit" => {
                const repo = try world.subjectRepo(subject);
                if (request.amend and repo.commits.items.len == 0)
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
                if (!staged_any and request.amend and !request.allowEmpty and repo.commits.items[0].files.len == 0)
                    return world.fail("You asked to amend the most recent commit, but it would be empty.", .{});
                // The commit ends a merge, and a cherry-pick or a revert with no commit left; git's
                // sequencer keeps one with commits left waiting, and a rebase waits as it did.
                repo.resolved.clearRetainingCapacity();
                repo.applied.clearRetainingCapacity();
                const merging = repo.operation == .merge and !repo.squashing;
                if (repo.operation) |operation| switch (operation) {
                    .merge => {
                        if (repo.pulling) repo.behind = 0;
                        repo.operation = null;
                        repo.pulling = false;
                        repo.squashing = false;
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
                    // A new commit replaces the last one, which keeps its tags and its sha.
                    try world.retire(repo);
                    const old = repo.commits.items[0];
                    var all: std.ArrayList(t.Change) = .empty;
                    try all.appendSlice(world.w(), old.files);
                    for (committed.items) |file| if (!hasChange(all.items, file.path))
                        try all.append(world.w(), file);
                    repo.commits.items[0] = .{
                        .sha = try world.sha(),
                        .summary = try world.keep(request.summary),
                        .pushed = false,
                        .files = all.items,
                        .description = try world.keep(request.description),
                        .merge = old.merge or merging,
                        .author = old.author,
                    };
                    if (old.pushed) {
                        repo.ahead = 1;
                        repo.behind = 1;
                    }
                    try sinceStash(world.w(), repo, committed.items);
                    if (hasChange(committed.items, ".gitignore")) repo.head_ignored = repo.ignored;
                } else {
                    try world.record(repo, request.summary, committed.items);
                    repo.commits.items[0].description = try world.keep(request.description);
                    repo.commits.items[0].merge = merging;
                }
            },
            // Every file the index or the last commit has is as the last commit has it: a new file
            // the index held is gone. The files git doesn't track stay.
            .@"Git.ResetHard" => {
                const repo = try world.subjectRepo(subject);
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    const change = repo.changes.items[i];
                    if (change.kind != .new or inIndex(repo, change.path)) unchange(repo, change.path) else i += 1;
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
                    if (named and change.kind == .new and !inIndex(repo, change.path)) {
                        unchange(repo, change.path);
                    } else i += 1;
                }
            },
            // The file as the last commit has it: one it doesn't have is refused.
            .@"Git.RestoreFile" => {
                const repo = try world.subjectRepo(subject);
                if (!inHead(repo, request.path))
                    return world.fail("error: pathspec '{s}' did not match any file(s) known to git", .{request.path});
                unchange(repo, request.path);
            },
            .@"Git.ResetSoft" => {
                const repo = try world.subjectRepo(subject);
                if (repo.commits.items.len < 2) return world.fail("there is no commit before HEAD", .{});
                try world.retire(repo);
                // Its changes are those of the index again.
                const head = repo.commits.orderedRemove(0);
                for (head.files) |file| {
                    if (!changed(repo, file.path)) try repo.changes.append(world.w(), file);
                    if (!has(repo.staged.items, file.path)) try repo.staged.append(world.w(), file.path);
                }
                try sinceStash(world.w(), repo, head.files);
                repo.ahead -|= 1;
            },

            // ---- the remote ----
            .@"Git.Fetch" => {
                const repo = try world.subjectRepo(subject);
                if (!repo.remote) return world.fail("the repository has no remote", .{});
                world.fetchNow(repo);
            },
            // git pulls the upstream of the current branch, and refuses without one, once it
            // fetched.
            .@"Git.Pull" => {
                const repo = try world.subjectRepo(subject);
                if (!repo.remote) return world.fail("the repository has no remote", .{});
                if (!has(repo.published.items, repo.branch)) world.fetchNow(repo);
                if (!has(repo.published.items, repo.branch)) return world.fail(
                    "You asked to pull from the remote '{s}', but did not specify\na branch.",
                    .{repo.remote_name},
                );
                try world.atRest(repo);
                world.fetchNow(repo);
                if (repo.behind == 0) return;
                // What the remote has is merged, and the merge may stop at a conflict. Neither
                // overwrites a change of the working tree: git refuses first.
                const theirs = world.brought(repo, effect, request.branch);
                if (world.conflicts(repo, effect, request.branch)) {
                    try world.untouched(repo, &.{conflicted});
                    repo.pulling = true;
                    return world.stop(repo, .merge, 0);
                }
                try world.untouched(repo, &.{theirs.path});
                // The commits of the remote change files since the stashes.
                try sinceStash(world.w(), repo, &.{theirs});
                repo.behind = 0;
            },
            .@"Git.Push" => {
                const repo = try world.subjectRepo(subject);
                if (!repo.remote) return world.fail("{s} has no remote", .{repo.path});
                switch (request.kind) {
                    .plain => {
                        fetch(repo);
                        if (repo.behind != 0) return error.Rejected;
                    },
                    .force => {
                        repo.remote_ahead = 0;
                        repo.behind = 0;
                    },
                    .publish => {
                        if (!repo.remote) return world.fail("{s} has no remote", .{repo.path});
                        if (!has(repo.branches.items, request.branch))
                            return world.fail("no branch {s}", .{request.branch});
                        // The remote kept its branch of the name when it was deleted here: one time
                        // in two it has commits the branch lacks, and refuses.
                        const kept = has(repo.remote_branches.items, request.branch) and
                            !has(repo.published.items, request.branch);
                        if (kept and world.chance(repo, effect, request.branch) % 2 == 0) return error.Rejected;
                        try publish(world.w(), repo, held(repo.branches.items, request.branch).?);
                        return;
                    },
                }
                pushed(repo);
            },

            // ---- branches ----
            .@"Git.Branch" => {
                const repo = try world.subjectRepo(subject);
                if (has(repo.branches.items, request.name))
                    return world.fail("a branch named {s} already exists", .{request.name});
                if (request.from) |from| if (historyOf(repo, from) == null)
                    return world.fail("fatal: not a valid object name: '{s}'", .{from});
                try repo.branches.append(world.w(), try world.keep(request.name));
            },
            // `git switch` refuses while a file is conflicted or an operation waits.
            .@"Git.Switch" => {
                const repo = try world.subjectRepo(subject);
                try world.atRest(repo);
                const branch = held(repo.branches.items, request.branch) orelse
                    return world.fail("there is no branch named {s}", .{request.branch});
                if (world.checkedOutAt(mainOf(repo), branch)) |at| if (!eql(at, repo.path))
                    return world.fail("fatal: '{s}' is already used by worktree at '{s}'", .{ branch, at });
                repo.branch = branch;
            },
            .@"Git.BranchRename" => {
                const repo = try world.subjectRepo(subject);
                const from = request.branch;
                const index = indexOf(repo.branches.items, from) orelse
                    return world.fail("there is no branch named {s}", .{from});
                // A branch renamed to its own name keeps it, and leaves its upstream as any does.
                if (eql(from, request.name)) return remove(&repo.published, from);
                if (has(repo.branches.items, request.name))
                    return world.fail("a branch named {s} already exists", .{request.name});
                const to = try world.keep(request.name);
                if (eql(repo.branch, from)) repo.branch = to;
                if (eql(repo.default, from)) repo.default = to;
                repo.branches.items[index] = to;
                remove(&repo.published, from);
            },
            // As the executor does: the current branch is left for the default branch first. With
            // `deleteRemote` the remote's branch goes next, if the branch has one, and a remote
            // that refuses, one time in three, keeps it and the local branch. Without it the
            // remote keeps its branch.
            .@"Git.BranchDelete" => {
                const repo = try world.subjectRepo(subject);
                const branch = request.branch;
                if (eql(branch, repo.default))
                    return world.fail("{s} is the default branch, and is not deleted", .{branch});
                if (!has(repo.branches.items, branch)) return world.fail("error: branch '{s}' not found", .{branch});
                if (eql(repo.branch, branch)) {
                    try world.atRest(repo);
                    repo.branch = repo.default;
                }
                if (request.deleteRemote and has(repo.published.items, branch)) {
                    if (world.chance(repo, effect, branch) % 3 == 0) return world.fail(
                        " ! [remote rejected] {s} (pre-receive hook declined)\n" ++
                            "error: failed to push some refs to 'origin'",
                        .{branch},
                    );
                    remove(&repo.remote_branches, branch);
                }
                remove(&repo.branches, branch);
                remove(&repo.published, branch);
            },
            // Each of these stops at a conflict now and then, and leaves the repository in the
            // middle of its merge, rebase or cherry-pick.
            .@"Git.Merge" => {
                const repo = try world.subjectRepo(subject);
                if (request.strategy == .rebase) {
                    if (!has(repo.branches.items, request.branch))
                        return world.fail("there is no branch named {s}", .{request.branch});
                    return world.rebaseOnto(repo, effect, request.branch);
                }
                try world.atRest(repo);
                if (!has(repo.branches.items, request.branch))
                    return world.fail("there is no branch named {s}", .{request.branch});
                // Already up to date. A squash merge then commits what the index holds, as the
                // executor does, with no message git wrote, which git refuses.
                if (eql(request.branch, repo.branch)) {
                    if (request.strategy == .squash and (repo.staged.items.len != 0 or repo.partly.items.len != 0))
                        return world.fail("Aborting commit due to empty commit message.", .{});
                    return;
                }
                // A squash that conflicts waits as a merge, for a commit of one parent. Neither
                // overwrites a change of the working tree: git refuses first.
                if (world.conflicts(repo, effect, request.branch)) {
                    try world.untouched(repo, &.{conflicted});
                    const stopped = world.stop(repo, .merge, 0);
                    repo.squashing = request.strategy == .squash;
                    return stopped;
                }
                const theirs: []const t.Change = &.{world.brought(repo, effect, request.branch)};
                try world.untouched(repo, &.{theirs[0].path});
                try world.identified(repo);
                switch (request.strategy) {
                    .merge => {
                        const summary = try a.print("Merge branch '{s}' into {s}", .{ request.branch, repo.branch });
                        try world.record(repo, summary, theirs);
                        repo.commits.items[0].merge = true;
                    },
                    .squash => try world.record(repo, "Squashed commit of the following:", theirs),
                    .rebase => unreachable,
                }
            },
            .@"Git.Rebase" => {
                const repo = try world.subjectRepo(subject);
                if (!has(repo.branches.items, request.branch))
                    return world.fail("there is no branch named {s}", .{request.branch});
                try world.rebaseOnto(repo, effect, request.branch);
            },
            // As the executor does: the commits are picked oldest first, each once, onto the branch
            // the request names, which is checked out first.
            .@"Git.CherryPick" => {
                const repo = try world.subjectRepo(subject);
                if (request.shas.len == 0) return world.fail("no commit to pick is named", .{});
                var picks: std.ArrayList([]const u8) = .empty;
                for (request.shas) |named| {
                    if (historyOf(repo, named) == null) return world.fail("fatal: bad revision '{s}'", .{named});
                    if (!has(picks.items, named)) try picks.append(a, named);
                }
                std.mem.sort([]const u8, picks.items, @as(*const Repo, repo), olderFirst);
                // The fake keeps one history for every branch: a commit of it is on the current
                // branch, and not on another.
                const onto_current = eql(request.branch, repo.branch);
                try world.atRest(repo);
                if (!onto_current) {
                    const branch = held(repo.branches.items, request.branch) orelse
                        return world.fail("fatal: invalid reference: {s}", .{request.branch});
                    if (world.checkedOutAt(mainOf(repo), branch)) |at|
                        return world.fail("fatal: '{s}' is already used by worktree at '{s}'", .{ branch, at });
                    repo.branch = branch;
                }
                for (picks.items, 0..) |picked, i| {
                    const left: u32 = @intCast(picks.items.len - i - 1);
                    // A commit the branch has brings nothing: git stops at it, with nothing to commit.
                    if (onto_current and indexOfCommit(repo, picked) != null) {
                        repo.operation = .cherryPick;
                        repo.pending = @min(left, 1);
                        return world.fail(
                            "The previous cherry-pick is now empty, possibly due to conflict resolution.",
                            .{},
                        );
                    }
                    const commit = historyOf(repo, picked).?[0];
                    if (world.conflicts(repo, effect, picked)) {
                        try world.untouched(repo, &.{conflicted});
                        return world.stop(repo, .cherryPick, @min(left, 1));
                    }
                    try world.untouched(repo, try pathsOf(a, commit.files));
                    try world.identified(repo);
                    try world.record(repo, commit.summary, commit.files);
                }
            },
            .@"Git.Revert" => {
                const repo = try world.subjectRepo(subject);
                try world.atRest(repo);
                const reverted = (historyOf(repo, request.sha) orelse
                    return world.fail("fatal: bad revision '{s}'", .{request.sha}))[0];
                // Undoing a commit that changed nothing leaves nothing to commit, which git refuses.
                if (reverted.files.len == 0) return world.fail("nothing to commit, working tree clean", .{});
                if (world.conflicts(repo, effect, request.sha)) {
                    try world.untouched(repo, &.{conflicted});
                    return world.stop(repo, .revert, 0);
                }
                try world.untouched(repo, try pathsOf(a, reverted.files));
                try world.identified(repo);
                const undone = try a.alloc(t.Change, reverted.files.len);
                for (undone, reverted.files) |*back, file| back.* = .{ .path = file.path, .kind = switch (file.kind) {
                    .new => .deleted,
                    .deleted => .new,
                    .modified => .modified,
                } };
                try world.record(repo, try a.print("Revert \"{s}\"", .{reverted.summary}), undone);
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
                    try world.record(repo, try a.print("Continued {t}", .{operation}), committed.items);
                    repo.commits.items[0].merge = merging;
                }
                // The next commit of a rebase or a cherry-pick stops at a conflict of its own.
                if (repo.pending != 0) return world.stop(repo, operation, repo.pending - 1);
                if (repo.pulling) repo.behind = 0;
                repo.operation = null;
                repo.pulling = false;
                repo.squashing = false;
            },
            // Without an operation that waits, the conflicts a command left are given up.
            .@"Git.Abort" => {
                const repo = try world.subjectRepo(subject);
                if (repo.operation != null) return over(repo);
                if (repo.conflicts.items.len == 0) return world.fail("nothing is in progress", .{});
                giveUp(repo);
            },
            // The branch goes back to the commit, and what the commits after it changed is in the
            // working tree again. The index is reset, so what waits ends as on any reset.
            .@"Git.ResetMixed" => {
                const repo = try world.subjectRepo(subject);
                const target = indexOfCommit(repo, request.sha) orelse
                    return world.fail("there is no commit {s}", .{request.sha});
                if (target != 0) try world.retire(repo);
                for (0..target) |_| {
                    const dropped = repo.commits.orderedRemove(0);
                    if (dropped.pushed) repo.behind += 1 else repo.ahead -|= 1;
                    for (dropped.files) |file| {
                        if (!changed(repo, file.path)) try repo.changes.append(world.w(), file);
                    }
                    try sinceStash(world.w(), repo, dropped.files);
                }
                resetIndex(repo);
            },
            // `git switch` refuses while an operation waits, as for a branch.
            .@"Git.CheckoutDetached" => {
                const repo = try world.subjectRepo(subject);
                try world.atRest(repo);
                if (commitOf(repo, request.sha) == null) return world.fail("there is no commit {s}", .{request.sha});
                repo.branch = detached;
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
                _ = try world.rewritable(repo, named, request.onto);
                try world.noTrackedChanges(repo, "rebase");
                var at_moved: std.ArrayList(usize) = .empty;
                for (request.shas) |wanted| {
                    const i = indexOfCommit(repo, wanted).?;
                    if (std.mem.findScalar(usize, at_moved.items, i) == null) try at_moved.append(a, i);
                }
                std.mem.sort(usize, at_moved.items, {}, std.sort.asc(usize));
                const before = try a.dupe(Commit, repo.commits.items);
                var after: std.ArrayList(Commit) = .empty;
                try after.appendSlice(a, before);
                var moved: std.ArrayList(Commit) = .empty;
                for (at_moved.items) |i| try moved.append(a, before[i]);
                var n = at_moved.items.len;
                while (n > 0) {
                    n -= 1;
                    _ = after.orderedRemove(at_moved.items[n]);
                }
                const at = if (request.onto) |onto| for (after.items, 0..) |c, i| {
                    if (eql(c.sha, onto)) break i;
                } else unreachable else 0;
                try after.insertSlice(a, at, moved.items);
                // Commits that keep their order are not written again: git has nothing to do.
                const same = for (before, after.items) |x, y| {
                    if (!eql(x.sha, y.sha)) break false;
                } else true;
                if (same) return;
                try world.noRebase(repo);
                try world.identified(repo);
                repo.commits.clearRetainingCapacity();
                try repo.commits.appendSlice(world.w(), after.items);
                try world.writtenAgain(repo, before);
                if (world.conflicts(repo, effect, request.shas[0])) return world.stop(repo, .rebase, 0);
            },
            // As the executor does: the commits become part of `onto`, which keeps its place and
            // takes their changes; it and the commits after it are written again.
            .@"Git.Squash" => {
                const repo = try world.subjectRepo(subject);
                const named = try a.alloc([]const u8, request.shas.len + 1);
                @memcpy(named[0..request.shas.len], request.shas);
                named[named.len - 1] = request.onto;
                _ = try world.rewritable(repo, named, null);
                const others = for (request.shas) |wanted| {
                    if (!eql(wanted, request.onto)) break true;
                } else false;
                if (!others) return world.fail("no commit to squash into {s} is named", .{request.onto});
                try world.noRebase(repo);
                try world.noTrackedChanges(repo, "rebase");
                try world.identified(repo);
                const before = try a.dupe(Commit, repo.commits.items);
                var taken: std.ArrayList(t.Change) = .empty;
                try taken.appendSlice(world.w(), commitOf(repo, request.onto).?.files);
                for (request.shas) |wanted| {
                    if (eql(wanted, request.onto)) continue;
                    const i = indexOfCommit(repo, wanted) orelse continue;
                    const squashed = repo.commits.orderedRemove(i);
                    for (squashed.files) |file| {
                        if (!hasChange(taken.items, file.path)) try taken.append(world.w(), file);
                    }
                    if (squashed.pushed) repo.behind += 1 else repo.ahead -|= 1;
                }
                const into = commitOf(repo, request.onto).?;
                into.files = taken.items;
                // Its content is new, though its place and its parent are the same.
                into.sha = "";
                try world.writtenAgain(repo, before);
                if (world.conflicts(repo, effect, request.onto)) return world.stop(repo, .rebase, 0);
            },

            // ---- the stash and tags ----
            .@"Git.StashPush" => {
                const repo = try world.subjectRepo(subject);
                try world.merged(repo);
                try stashChanges(world.w(), repo);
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
                const in_way = for (stash.files.items) |file| {
                    if (file.kind == .new and (changed(repo, file.path) or hasChange(repo.hidden.items, file.path)))
                        break file.path;
                } else null;
                const overwritten = for (stash.files.items) |file| {
                    if (file.kind != .new and changed(repo, file.path) and !has(repo.staged.items, file.path))
                        break file.path;
                } else null;
                const stops = overwritten == null and for (stash.files.items) |file| {
                    if (world.popConflicts(repo, stash, file)) break true;
                } else false;
                if (stops) {
                    repo.resolved.clearRetainingCapacity();
                    repo.applied.clearRetainingCapacity();
                }
                for (stash.files.items) |file| {
                    if (if (file.kind == .new) in_way != null else overwritten != null) continue;
                    const conflicting = world.popConflicts(repo, stash, file);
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
                const target = commitOf(repo, request.sha) orelse
                    return world.fail("there is no commit {s}", .{request.sha});
                for (repo.commits.items) |c| if (has(c.tags.items, request.name))
                    return world.fail("a tag named {s} already exists", .{request.name});
                // A tag with a message, which names who made it.
                try world.identified(repo);
                try target.tags.append(world.w(), try world.keep(request.name));
                repo.unpushed_tags += 1;
            },
            .@"Git.TagDelete" => {
                const repo = try world.subjectRepo(subject);
                // A tag that is not there makes it fail, once the others are deleted.
                var missing: ?[]const u8 = null;
                for (request.tags) |tag| {
                    for (repo.commits.items) |*c| {
                        if (!has(c.tags.items, tag)) continue;
                        remove(&c.tags, tag);
                        repo.unpushed_tags -|= 1;
                        break;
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

    fn fetch(repo: *Repo) void {
        repo.behind += repo.remote_ahead;
        repo.remote_ahead = 0;
    }

    /// `repo` fetches from its remote now, which writes its `FETCH_HEAD`.
    fn fetchNow(world: *const World, repo: *Repo) void {
        fetch(repo);
        if (repo.remote) repo.fetched = world.seconds();
    }

    /// The world's time, in seconds since 1970-01-01 00:00 UTC, as git keeps a time.
    fn seconds(world: *const World) i64 {
        return @divFloor(world.now, std.time.ms_per_s);
    }

    /// The branch `branch` of `repo`, which lives as long as the world, is pushed to the remote
    /// and has its upstream there.
    fn publish(a: Allocator, repo: *Repo, branch: []const u8) !void {
        if (!has(repo.published.items, branch)) try repo.published.append(a, branch);
        if (!has(repo.remote_branches.items, branch)) try repo.remote_branches.append(a, branch);
    }

    fn pushed(repo: *Repo) void {
        repo.ahead = 0;
        repo.unpushed_tags = 0;
        for (repo.commits.items) |*c| c.pushed = true;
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
    fn stashChanges(a: Allocator, repo: *Repo) !void {
        // Without a change there is nothing to put away, no stash is made and nothing is reset.
        if (repo.changes.items.len == 0) return;
        try putAway(a, repo, repo.changes.items);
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
    fn filesBetween(world: *World, a: Allocator, repo: *const Repo, shas: []const []const u8) ![]const t.Change {
        if (shas.len == 0) return world.fail("no commit is named", .{});
        for (shas) |named| if (historyOf(repo, named) == null) return world.fail("fatal: bad revision '{s}'", .{named});
        const history = historyOf(repo, shas[0]).?;
        const oldest = shas[shas.len - 1];
        const span: []const Commit = for (history, 0..) |c, i| {
            if (eql(c.sha, oldest)) break history[0 .. i + 1];
        } else &.{};
        var commits: std.ArrayList(Commit) = .empty;
        if (span.len != 0) try commits.appendSlice(a, span) else for (shas) |named| {
            try commits.append(a, historyOf(repo, named).?[0]);
        }
        // Whether each path was there before the oldest, and is after the newest.
        var listed: std.ArrayList(t.Change) = .empty;
        var before: std.ArrayList(bool) = .empty;
        var i = commits.items.len;
        while (i > 0) {
            i -= 1;
            for (commits.items[i].files) |file| {
                const at = for (listed.items, 0..) |known, n| {
                    if (eql(known.path, file.path)) break n;
                } else at: {
                    try listed.append(a, file);
                    try before.append(a, file.kind != .new);
                    break :at listed.items.len - 1;
                };
                listed.items[at].kind = file.kind;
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

    fn commitOf(repo: *Repo, wanted: []const u8) ?*Commit {
        return &repo.commits.items[indexOfCommit(repo, wanted) orelse return null];
    }

    /// The history of the commit `tip`, newest first: of the branch, or of the branch as it was
    /// before the commit left it.
    fn historyOf(repo: *const Repo, tip: []const u8) ?[]const Commit {
        if (indexOfCommit(repo, tip)) |i| return repo.commits.items[i..];
        var i = repo.former.items.len;
        while (i > 0) {
            i -= 1;
            const was = repo.former.items[i];
            for (was, 0..) |c, at| if (eql(c.sha, tip)) return was[at..];
        }
        return null;
    }

    /// Some commits of `repo` are about to leave its branch: their history is kept as it is.
    fn retire(world: *World, repo: *Repo) !void {
        try repo.former.append(world.w(), try world.w().dupe(Commit, repo.commits.items));
    }

    /// The place of the commit among those of `repo`, the newest first.
    fn indexOfCommit(repo: *const Repo, wanted: []const u8) ?usize {
        for (repo.commits.items, 0..) |c, i| if (eql(c.sha, wanted)) return i;
        return null;
    }

    fn changed(repo: *const Repo, path: []const u8) bool {
        return changeOf(repo, path) != null;
    }

    /// Whether the last commit of `repo` has the file at `path`: the newest commit that changed it
    /// added or modified it.
    fn inHead(repo: *const Repo, path: []const u8) bool {
        for (repo.commits.items) |c| for (c.files) |file| {
            if (eql(file.path, path)) return file.kind != .deleted;
        };
        return false;
    }

    /// The change a write of the file at `path` makes, where it was none: of a file the last
    /// commit has, or a new one.
    fn written(repo: *const Repo, path: []const u8) t.ChangeKind {
        return if (inHead(repo, path)) .modified else .new;
    }

    /// The file at `path` of the working tree of `repo` is written: a change, or a file `.gitignore`
    /// leaves out that git doesn't track.
    fn writeFile(world: *World, repo: *Repo, path: []const u8) !void {
        if (changeOf(repo, path)) |change| {
            // A file the index holds as it is differs from it again: by a line more, which the
            // index doesn't hold.
            const all = linesOf(repo, path);
            if (all.len == 0) return setLines(world.w(), &repo.edited, change.path, &.{1});
            if (stagedLines(repo, path).len != all.len) return;
            const more = all[all.len - 1] + 1;
            try setLines(world.w(), &repo.partly, change.path, all);
            remove(&repo.staged, path);
            try setLines(world.w(), &repo.edited, change.path, try joined(world.w(), all, &.{more}));
            return;
        }
        if (hasChange(repo.hidden.items, path)) return;
        const change: t.Change = .{ .path = try world.keep(path), .kind = written(repo, path) };
        try (if (change.kind == .new and ignoredBy(repo.ignored, path)) &repo.hidden else &repo.changes)
            .append(world.w(), change);
    }

    /// `.gitignore` of the working tree of `repo` holds `text`: the files git doesn't track that it
    /// leaves out are no changes, and those it no longer leaves out are.
    fn ignore(world: *World, repo: *Repo, text: []const u8) !void {
        repo.ignored = text;
        var i: usize = 0;
        while (i < repo.changes.items.len) {
            const change = repo.changes.items[i];
            const untracked = change.kind == .new and !inIndex(repo, change.path);
            if (untracked and !eql(change.path, ".gitignore") and ignoredBy(text, change.path)) {
                try repo.hidden.append(world.w(), repo.changes.orderedRemove(i));
            } else i += 1;
        }
        i = 0;
        while (i < repo.hidden.items.len) {
            if (ignoredBy(text, repo.hidden.items[i].path)) {
                i += 1;
            } else try repo.changes.append(world.w(), repo.hidden.orderedRemove(i));
        }
    }

    /// What `.gitignore` of `repo` holds follows the file: without a change of it, it is as the last
    /// commit has it, or gone. A command that set it back runs this after it.
    fn settle(world: *World, repo: *Repo) !void {
        if (changed(repo, ".gitignore")) return;
        const committed = if (inHead(repo, ".gitignore")) repo.head_ignored else "";
        if (!eql(committed, repo.ignored)) try world.ignore(repo, committed);
    }

    /// Whether the index of `repo` holds the file at `path`: the last commit has it, or it was added,
    /// whole or some of its lines.
    fn inIndex(repo: *const Repo, path: []const u8) bool {
        return inHead(repo, path) or has(repo.staged.items, path) or linesIn(repo.partly.items, path) != null;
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
        return world.addNew(path, false);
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
        if (eql(field, "sha") or eql(field, "shas") or eql(field, "onto")) {
            const newest = repo.commits.items[0..@min(8, repo.commits.items.len)];
            const shas = try a.alloc([]const u8, newest.len);
            for (shas, newest) |*s, c| s.* = c.sha;
            return .{ .bytes = shas };
        }
        if (eql(field, "branch")) return .{ .bytes = try a.dupe([]const u8, repo.branches.items) };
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
        if (eql(field, "remoteUrl")) return .{ .bytes = &.{ "https://example.com/ada/demo.git", "" } };
        if (eql(field, "ignored")) return .{ .bytes = &.{ "*.txt\n", "" } };
        if (eql(field, "year")) return .{ .bytes = &.{ "2026", "", "soon" } };
        // The tags of the newest commits, and one no commit has.
        if (eql(field, "tag")) {
            var tags: std.ArrayList([]const u8) = .empty;
            for (repo.commits.items[0..@min(8, repo.commits.items.len)]) |c| try tags.appendSlice(a, c.tags.items);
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
        const w_ = world.w();
        const resting = repo.operation == null and repo.conflicts.items.len == 0;
        switch (random.uintLessThan(u8, 16)) {
            // A file is edited, or an edit taken back.
            0, 1 => if (resting) {
                const path = files[random.uintLessThan(usize, files.len)];
                if (!changed(repo, path)) forget(&repo.edited, path);
                try world.writeFile(repo, path);
            },
            2 => if (resting and repo.changes.items.len != 0) {
                const taken_back = repo.changes.items[random.uintLessThan(usize, repo.changes.items.len)];
                unchange(repo, taken_back.path);
            },
            // Someone pushes to the remote, and a fetch in a terminal sees it.
            3 => if (repo.remote) {
                repo.remote_ahead += 1;
                if (random.boolean()) world.fetchNow(repo);
            },
            // The last commit is written again, though the remote has it.
            4 => if (resting and repo.remote and repo.commits.items[0].pushed) {
                try world.retire(repo);
                try world.rewritten(repo, 0);
            },
            // A branch is made, and checked out or left.
            5 => if (!has(repo.branches.items, outside_branch)) try repo.branches.append(w_, outside_branch),
            6 => if (repo.conflicts.items.len == 0) {
                repo.branch = repo.branches.items[random.uintLessThan(usize, repo.branches.items.len)];
            },
            // The changes are stashed, or the newest stash is dropped.
            7 => if (repo.stashes.items.len != 0 and random.boolean()) {
                world.dropStash(repo) catch unreachable;
            } else if (repo.conflicts.items.len == 0) {
                try stashChanges(w_, repo);
            },
            // A commit is made, or the newest ones get the tags of a release.
            8 => if (resting) {
                const kind: t.ChangeKind = if (inHead(repo, "notes.txt")) .modified else .new;
                try world.record(repo, "Commit from a terminal", &.{.{ .path = "notes.txt", .kind = kind }});
                repo.commits.items[0].author.name = other_author.name;
                repo.commits.items[0].author.email = other_author.email;
                repo.commits.items[0].author.offset = other_author.offset;
            },
            9 => for (repo.commits.items[0..@min(8, repo.commits.items.len)]) |*c| {
                if (c.tags.items.len != 0 or random.boolean()) continue;
                world.made_outside += 1;
                try c.tags.append(w_, try w_.print("v2.{d}", .{world.made_outside}));
                if (repo.remote) repo.unpushed_tags += 1;
            },
            // A merge, rebase, cherry-pick or revert stops at a conflict, or a stash pop leaves
            // one; or what waits is given up.
            10 => if (repo.operation != null) {
                over(repo);
            } else if (repo.conflicts.items.len != 0) {
                giveUp(repo);
            } else try stopSomewhere(w_, repo, random),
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
            12 => if (!repo.remote) {
                repo.remote = true;
            } else if (has(repo.branches.items, repo.branch) and !has(repo.published.items, repo.branch)) {
                try publish(w_, repo, repo.branch);
            },
            // A branch of its own, which the remote doesn't have yet.
            14 => if (repo.conflicts.items.len == 0) {
                world.made_outside += 1;
                const name = try w_.print("topic-{d}", .{world.made_outside});
                try repo.branches.append(w_, name);
                repo.branch = name;
            },
            // A cause that lasts begins, or the one there is ends.
            else => world.toggleCause(repo, random.uintLessThan(u8, causes)),
        }
        repo.changed_outside = true;
        try world.settle(repo);
        return .{ .status = try world.status(a, repo) };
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

fn indexOf(list: []const []const u8, item: []const u8) ?usize {
    for (list, 0..) |x, i| if (eql(x, item)) return i;
    return null;
}

fn has(list: []const []const u8, item: []const u8) bool {
    return indexOf(list, item) != null;
}

/// Whether the commit `x` comes before `y` in the history: fewer commits lead to it.
fn olderFirst(repo: *const Repo, x: []const u8, y: []const u8) bool {
    return World.historyOf(repo, x).?.len < World.historyOf(repo, y).?.len;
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

/// `item` as the list holds it, which lives as long as the world.
fn held(list: []const []const u8, item: []const u8) ?[]const u8 {
    return list[indexOf(list, item) orelse return null];
}

fn remove(list: *std.ArrayList([]const u8), item: []const u8) void {
    if (indexOf(list.items, item)) |i| _ = list.orderedRemove(i);
}

/// Which lines of a file a change has when nothing left others: the first two to four, by its path.
fn ownLines(path: []const u8) []const u32 {
    const first = [_]u32{ 1, 2, 3, 4 };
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
