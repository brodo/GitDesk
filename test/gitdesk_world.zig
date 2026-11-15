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
};

const Repo = struct {
    /// Where it is on disk: this identifies it.
    path: []const u8,
    remote: bool,
    branch: []const u8 = "main",
    default: []const u8 = "main",
    branches: std.ArrayList([]const u8) = .empty,
    published: std.ArrayList([]const u8) = .empty,
    ahead: u32 = 0,
    behind: u32 = 0,
    /// Commits on the remote that a fetch has not seen yet.
    remote_ahead: u32 = 0,
    unpushed_tags: u32 = 0,
    changes: std.ArrayList(t.Change) = .empty,
    /// The changed paths in the index.
    staged: std.ArrayList([]const u8) = .empty,
    stash: std.ArrayList(t.Change) = .empty,
    operation: ?t.Operation = null,
    conflicts: std.ArrayList([]const u8) = .empty,
    /// Newest first.
    commits: std.ArrayList(Commit) = .empty,
    /// An effect changed it since the last status of it was read: a call whose status read failed
    /// leaves the core with an older one, until the next.
    unread: bool = false,
};

const files = [_][]const u8{ "app.js", "notes.txt", "README.md", "src/main.zig" };

/// Where a user could make or find a repository: one the world holds, a new one, and none.
const folders = [_][]const u8{ "/r/gitdesk-ux-test", "/work/new", "" };

/// The branch whose merge stops at a conflict.
const conflicting = "side";

/// The fake git, with the app core it is checked against.
pub const World = struct {
    /// Holds the repositories; freed with the world.
    arena: std.heap.ArenaAllocator,
    app: *App,
    /// The repositories on disk.
    repos: std.ArrayList(*Repo) = .empty,
    /// The saved state: the repositories GitDesk knows, and the current one.
    known: std.ArrayList([]const u8) = .empty,
    current: ?*Repo = null,
    welcome_completed: bool = true,
    identity: t.Identity = .{ .name = "Ada Lovelace", .email = "ada@example.com" },
    next_sha: u32 = 0x4e99f16,
    /// The number of the last status snapshot.
    version: u64 = 0,
    /// Why the effect that runs failed.
    cause: []const u8 = "",

    const Failed = error{ Failed, Rejected };

    /// Two repositories, both known, the first with a history long enough to page.
    pub fn init(gpa: Allocator, app: *App) !World {
        var world: World = .{ .arena = .init(gpa), .app = app };
        errdefer world.arena.deinit();
        const first = try world.add("/r/gitdesk-ux-test", true);
        try first.branches.append(world.w(), "feature-x");
        try first.published.append(world.w(), "feature-x");
        try first.changes.append(world.w(), .{ .path = "app.js", .kind = .modified });
        try first.changes.append(world.w(), .{ .path = "notes.txt", .kind = .new });
        for (0..70) |n| {
            const summary = try world.w().print("Commit {d}", .{n + 1});
            try first.commits.insert(world.w(), 0, .{ .sha = try world.sha(), .summary = summary, .pushed = true });
        }
        const other = try world.add("/work/other", true);
        try world.known.appendSlice(world.w(), &.{ first.path, other.path });
        world.current = first;
        return world;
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
        if (remote) try repo.published.append(world.w(), "main");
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
        return world.add(path, remote);
    }

    fn fail(world: *World, comptime fmt: []const u8, args: anytype) Failed {
        world.cause = world.w().print(fmt, args) catch "out of memory";
        return error.Failed;
    }

    /// A fresh status snapshot of `repo`, in `a`.
    pub fn status(world: *World, a: Allocator, repo: *Repo) !t.Status {
        world.version += 1;
        repo.unread = false;
        const first_page = repo.commits.items[0..@min(repo.commits.items.len, t.page_size)];
        const commits = try a.alloc(t.CommitInfo, first_page.len);
        for (commits, first_page) |*info, commit| info.* = try infoOf(a, commit);
        return .{
            .version = world.version,
            .repository = repo.path,
            .branch = repo.branch,
            .defaultBranch = repo.default,
            .branches = try a.dupe([]const u8, repo.branches.items),
            .published = try a.dupe([]const u8, repo.published.items),
            .remote = repo.remote,
            .ahead = repo.ahead,
            .behind = repo.behind,
            .unpushedTags = repo.unpushed_tags,
            .changes = try a.dupe(t.Change, repo.changes.items),
            .stash = repo.stash.items.len != 0,
            .operation = repo.operation,
            .conflicts = try a.dupe([]const u8, repo.conflicts.items),
            .commits = commits,
            .totalCommits = @intCast(repo.commits.items.len),
        };
    }

    fn infoOf(a: Allocator, commit: Commit) !t.CommitInfo {
        return .{
            .sha = commit.sha,
            .summary = commit.summary,
            .pushed = commit.pushed,
            .tags = try a.dupe([]const u8, commit.tags.items),
        };
    }

    fn record(world: *World, repo: *Repo, summary: []const u8, committed: []const t.Change) !void {
        const made: Commit = .{
            .sha = try world.sha(),
            .summary = try world.w().dupe(u8, summary),
            .pushed = false,
            .files = try world.w().dupe(t.Change, committed),
        };
        try repo.commits.insert(world.w(), 0, made);
        repo.ahead += 1;
    }

    // ---- the executor ----

    /// Runs the effect `job` waits for, the way its executor does.
    pub fn execute(world: *World, a: Allocator, comptime effect: M.Effect, job: *S.Job) !M.ResultOf(effect) {
        const request = @field(job.request.effect.?, @tagName(effect));
        const reads = switch (effect) {
            .@"Git.Status", .@"Git.Diff", .@"Git.Log", .@"Git.Compare", .@"Git.TopLevel" => true,
            else => false,
        };
        if (!reads) if (job.request.subject) |subject| if (subject.repository) |path| if (world.find(path)) |repo| {
            repo.unread = true;
        };
        return world.run(a, effect, request, job.request.subject) catch |e| return switch (e) {
            error.Failed => job.fail(.@"Git.Failed", world.cause),
            error.Rejected => job.fail(.@"Git.PushRejected", "the remote has newer commits"),
            else => |other| other,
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
    ) (Failed || Allocator.Error)!M.ResultOf(effect) {
        switch (effect) {
            // ---- the saved state and git's global config ----
            .@"State.Read" => return .{
                .welcomeCompleted = world.welcome_completed,
                .repositories = try a.dupe([]const u8, world.known.items),
                .current = if (world.current) |repo| repo.path else null,
                .diff = .{ .layout = .unified, .hideWhitespace = false },
            },
            .@"State.Welcomed" => world.welcome_completed = true,
            .@"State.Open" => {
                const repo = world.find(request.repository) orelse
                    return world.fail("{s} is not a repository", .{request.repository});
                if (!has(world.known.items, repo.path)) try world.known.append(world.w(), repo.path);
                world.current = repo;
            },
            .@"State.Forget" => {
                remove(&world.known, request.repository);
                world.current = if (request.current) |next| world.find(next) else null;
            },
            .@"State.Rename", .@"State.ShowDiffs" => {},
            .@"Git.Identity" => return .{ .identity = world.identity },
            .@"Git.SetGlobalConfig" => switch (request.key) {
                .userName => world.identity.name = try world.keep(request.value),
                .userEmail => world.identity.email = try world.keep(request.value),
            },

            // ---- reads ----
            .@"Git.Status" => {
                const repo = world.find(request.repository) orelse
                    return world.fail("{s} is not a repository", .{request.repository});
                return world.status(a, repo);
            },
            .@"Git.TopLevel" => {
                if (request.path.len == 0) return world.fail("no folder is named", .{});
                const repo = world.find(request.path) orelse try world.add(request.path, false);
                return .{ .path = repo.path };
            },
            .@"Git.Diff" => {
                _ = try world.subjectRepo(subject);
                return .{ .path = request.path, .canExpand = !(request.wholeFile orelse false) };
            },
            .@"Git.Log" => {
                const all = (try world.subjectRepo(subject)).commits.items;
                const from = @min(request.offset, all.len);
                const to = @min(all.len, from + request.limit);
                const commits = try a.alloc(t.CommitInfo, to - from);
                for (commits, all[from..to]) |*info, c| info.* = try infoOf(a, c);
                return .{ .commits = commits, .total = @intCast(all.len) };
            },
            .@"Git.Compare" => {
                const repo = try world.subjectRepo(subject);
                var ahead: std.ArrayList([]const u8) = .empty;
                for (repo.commits.items) |c| {
                    if (!c.pushed) try ahead.append(a, c.sha);
                }
                return .{ .ahead = ahead.items, .behind = &.{} };
            },

            // ---- repositories ----
            .@"Git.Init" => return .{ .path = (try world.addNew(request.path, false)).path },
            .@"Git.Clone" => _ = try world.addNew(request.path, true),
            // A URL gives the repository its remote; no branch is published to it yet.
            .@"Git.SetRemote" => if (request.remoteUrl != null) {
                (try world.subjectRepo(subject)).remote = true;
            },
            .@"Worktree.Open", .@"Git.WorktreeAdd", .@"Git.WorktreeRemove" => _ = try world.subjectRepo(subject),

            // ---- the working tree and commits ----
            .@"File.Write" => {
                const repo = try world.subjectRepo(subject);
                if (!changed(repo, request.path)) try repo.changes.append(world.w(), .{
                    .path = try world.keep(request.path),
                    .kind = .new,
                });
            },
            .@"File.AppendLine" => {
                const repo = try world.subjectRepo(subject);
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    if (ignores(request.line, repo.changes.items[i].path)) {
                        _ = repo.changes.orderedRemove(i);
                    } else i += 1;
                }
                if (!changed(repo, request.path))
                    try repo.changes.append(world.w(), .{ .path = try world.keep(request.path), .kind = .modified });
            },
            .@"Git.ResetIndex" => {
                const repo = try world.subjectRepo(subject);
                if (request.path) |path| remove(&repo.staged, path) else repo.staged.clearRetainingCapacity();
            },
            .@"Git.Add" => {
                const repo = try world.subjectRepo(subject);
                for (request.paths) |path| {
                    if (changed(repo, path) and !has(repo.staged.items, path))
                        try repo.staged.append(world.w(), try world.keep(path));
                }
            },
            .@"Git.Commit" => {
                const repo = try world.subjectRepo(subject);
                var committed: std.ArrayList(t.Change) = .empty;
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    if (!has(repo.staged.items, repo.changes.items[i].path)) {
                        i += 1;
                        continue;
                    }
                    try committed.append(a, repo.changes.orderedRemove(i));
                }
                repo.staged.clearRetainingCapacity();
                if (request.amend) {
                    const head = &repo.commits.items[0];
                    if (head.pushed) {
                        head.pushed = false;
                        repo.ahead = 1;
                        repo.behind = 1;
                    }
                    head.summary = try world.keep(request.summary);
                } else try world.record(repo, request.summary, committed.items);
            },
            .@"Git.ResetHard" => {
                const repo = try world.subjectRepo(subject);
                repo.staged.clearRetainingCapacity();
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    if (repo.changes.items[i].kind != .new) _ = repo.changes.orderedRemove(i) else i += 1;
                }
            },
            .@"Git.Clean" => {
                const repo = try world.subjectRepo(subject);
                if (request.path) |path| return unchange(repo, path);
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    if (repo.changes.items[i].kind == .new) _ = repo.changes.orderedRemove(i) else i += 1;
                }
            },
            .@"Git.RestoreFile" => unchange(try world.subjectRepo(subject), request.path),
            .@"Git.ResetSoft" => {
                const repo = try world.subjectRepo(subject);
                if (repo.commits.items.len < 2) return world.fail("there is no commit before HEAD", .{});
                const head = repo.commits.orderedRemove(0);
                for (head.files) |file| {
                    if (!changed(repo, file.path)) try repo.changes.append(world.w(), file);
                }
                repo.ahead -|= 1;
            },

            // ---- the remote ----
            .@"Git.Fetch" => fetch(try world.subjectRepo(subject)),
            .@"Git.Pull" => {
                const repo = try world.subjectRepo(subject);
                fetch(repo);
                repo.behind = 0;
            },
            .@"Git.Push" => {
                const repo = try world.subjectRepo(subject);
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
                        if (!has(repo.published.items, request.branch))
                            try repo.published.append(world.w(), try world.keep(request.branch));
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
                try repo.branches.append(world.w(), try world.keep(request.name));
            },
            .@"Git.Switch" => {
                const repo = try world.subjectRepo(subject);
                repo.branch = held(repo.branches.items, request.branch) orelse
                    return world.fail("there is no branch named {s}", .{request.branch});
            },
            .@"Git.BranchRename" => {
                const repo = try world.subjectRepo(subject);
                const from = request.branch;
                const index = indexOf(repo.branches.items, from) orelse
                    return world.fail("there is no branch named {s}", .{from});
                if (has(repo.branches.items, request.name))
                    return world.fail("a branch named {s} already exists", .{request.name});
                const to = try world.keep(request.name);
                if (eql(repo.branch, from)) repo.branch = to;
                if (eql(repo.default, from)) repo.default = to;
                repo.branches.items[index] = to;
                remove(&repo.published, from);
            },
            .@"Git.BranchDelete" => {
                const repo = try world.subjectRepo(subject);
                const branch = request.branch;
                if (eql(branch, repo.default)) return world.fail("{s} is the default branch", .{branch});
                if (!has(repo.branches.items, branch)) return world.fail("there is no branch named {s}", .{branch});
                // GitHub Desktop switches to the default branch first.
                if (eql(repo.branch, branch)) repo.branch = repo.default;
                remove(&repo.branches, branch);
                remove(&repo.published, branch);
            },
            .@"Git.Merge" => {
                const repo = try world.subjectRepo(subject);
                // The merge stops at a conflict, and leaves the repository in the middle of it.
                if (eql(request.branch, conflicting) and repo.operation == null) {
                    repo.operation = .merge;
                    repo.conflicts.clearRetainingCapacity();
                    try repo.conflicts.append(world.w(), "app.js");
                    if (!changed(repo, "app.js"))
                        try repo.changes.append(world.w(), .{ .path = "app.js", .kind = .modified });
                    return world.fail("CONFLICT (content): Merge conflict in app.js", .{});
                }
                const into = repo.branch;
                try world.record(repo, try a.print("Merge branch '{s}' into {s}", .{ request.branch, into }), &.{});
            },
            .@"Git.Rebase" => {
                const repo = try world.subjectRepo(subject);
                if (!has(repo.branches.items, request.branch))
                    return world.fail("there is no branch named {s}", .{request.branch});
                repo.ahead += 1;
            },
            .@"Git.CherryPick" => {
                const repo = try world.subjectRepo(subject);
                for (request.shas) |picked| {
                    const summary = if (commitOf(repo, picked)) |c| c.summary else "Cherry-picked commit";
                    try world.record(repo, summary, &.{});
                }
            },
            .@"Git.Revert" => {
                const repo = try world.subjectRepo(subject);
                const reverted = commitOf(repo, request.sha) orelse
                    return world.fail("there is no commit {s}", .{request.sha});
                try world.record(repo, try a.print("Revert \"{s}\"", .{reverted.summary}), &.{});
            },
            .@"Git.ResolveFile" => {
                const repo = try world.subjectRepo(subject);
                if (repo.operation == null) return;
                remove(&repo.conflicts, request.path);
                if (request.choice == .undo) try repo.conflicts.append(world.w(), try world.keep(request.path));
            },
            .@"Git.Continue" => {
                const repo = try world.subjectRepo(subject);
                if (repo.operation == null) return;
                if (repo.conflicts.items.len != 0) return world.fail("the conflicts are not resolved", .{});
                over(repo);
                try world.record(repo, "Merge", &.{});
            },
            .@"Git.Abort" => over(try world.subjectRepo(subject)),
            .@"Git.ResetMixed", .@"Git.CheckoutDetached", .@"Git.Reorder", .@"Git.Squash" => {
                _ = try world.subjectRepo(subject);
            },

            // ---- the stash and tags ----
            .@"Git.StashPush" => {
                const repo = try world.subjectRepo(subject);
                try repo.stash.appendSlice(world.w(), repo.changes.items);
                repo.changes.clearRetainingCapacity();
                repo.staged.clearRetainingCapacity();
            },
            .@"Git.StashPop" => {
                const repo = try world.subjectRepo(subject);
                for (repo.stash.items) |file| {
                    if (!changed(repo, file.path)) try repo.changes.append(world.w(), file);
                }
                repo.stash.clearRetainingCapacity();
            },
            .@"Git.StashDrop" => (try world.subjectRepo(subject)).stash.clearRetainingCapacity(),
            .@"Git.Tag" => {
                const repo = try world.subjectRepo(subject);
                const target = commitOf(repo, request.sha) orelse
                    return world.fail("there is no commit {s}", .{request.sha});
                for (repo.commits.items) |c| if (has(c.tags.items, request.name))
                    return world.fail("a tag named {s} already exists", .{request.name});
                try target.tags.append(world.w(), try world.keep(request.name));
                repo.unpushed_tags += 1;
            },
            .@"Git.TagDelete" => {
                const repo = try world.subjectRepo(subject);
                for (repo.commits.items) |*c| for (request.tags) |tag| remove(&c.tags, tag);
            },

            // ---- the platform: nothing the world holds changes ----
            .@"Notifications.RequestPermission",
            .@"Updates.Check",
            .@"CLI.Install",
            .@"External.Open",
            .@"Clipboard.Copy",
            => {},
        }
    }

    fn fetch(repo: *Repo) void {
        repo.behind += repo.remote_ahead;
        repo.remote_ahead = 0;
    }

    fn pushed(repo: *Repo) void {
        repo.ahead = 0;
        repo.unpushed_tags = 0;
        for (repo.commits.items) |*c| c.pushed = true;
    }

    /// The merge, rebase or cherry-pick of `repo` is over.
    fn over(repo: *Repo) void {
        repo.operation = null;
        repo.conflicts.clearRetainingCapacity();
        repo.changes.clearRetainingCapacity();
        repo.staged.clearRetainingCapacity();
    }

    fn commitOf(repo: *Repo, wanted: []const u8) ?*Commit {
        for (repo.commits.items) |*c| if (eql(c.sha, wanted)) return c;
        return null;
    }

    fn changed(repo: *const Repo, path: []const u8) bool {
        for (repo.changes.items) |change| if (eql(change.path, path)) return true;
        return false;
    }

    fn unchange(repo: *Repo, path: []const u8) void {
        remove(&repo.staged, path);
        for (repo.changes.items, 0..) |change, i| if (eql(change.path, path)) {
            _ = repo.changes.orderedRemove(i);
            return;
        };
    }

    // ---- what the simulator asks ----

    /// The values a user could pick for the field `field` at `place`.
    pub fn candidates(world: *World, a: Allocator, place: S.Place, field: []const u8) !?uim.sim.Candidates {
        // The `path` of a form is a folder, where a repository is made or found; that of a
        // payload is a file of the repository.
        if (place == .form and eql(field, "path")) return .{ .bytes = &folders };
        const repo = world.current orelse {
            // Without a repository there is nothing of one to pick.
            for ([_][]const u8{ "from", "to" }) |n| if (eql(n, field)) return .{ .int = &.{} };
            for ([_][]const u8{ "path", "sha", "shas", "onto", "branch", "worktree", "repository" }) |n| {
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
        if (eql(field, "worktree")) return .{ .bytes = &.{"wt-1"} };
        if (eql(field, "from")) return .{ .int = &.{ 1, 2 } };
        if (eql(field, "to")) return .{ .int = &.{ 3, 4 } };
        if (eql(field, "remoteUrl")) return .{ .bytes = &.{ "https://example.com/ada/demo.git", "" } };
        if (eql(field, "email")) return .{ .bytes = &.{ "ada@example.com", "not an email", "" } };
        return null;
    }

    /// Changes the world the way a terminal `git` or the settings of another
    /// window would, and returns what the file watcher reports.
    pub fn disturb(world: *World, a: Allocator, random: std.Random) !?M.Notification {
        if (random.uintLessThan(u8, 6) == 0) {
            var prompts: t.Prompts = .{};
            switch (random.uintLessThan(u8, 4)) {
                0 => prompts.discardingChanges = random.boolean(),
                1 => prompts.forcePushing = random.boolean(),
                2 => prompts.removingRepositories = random.boolean(),
                else => prompts.undoCommit = random.boolean(),
            }
            const behaviors = [_]t.BranchSwitchBehavior{ .ask, .bring, .stash };
            return .{ .settings = .{
                .prompts = prompts,
                .branchSwitchBehavior = behaviors[random.uintLessThan(usize, behaviors.len)],
            } };
        }
        const repo = world.current orelse return null;
        switch (random.uintLessThan(u8, 5)) {
            0 => if (repo.operation == null) {
                const path = files[random.uintLessThan(usize, files.len)];
                if (!changed(repo, path)) try repo.changes.append(world.w(), .{ .path = path, .kind = .modified });
            },
            1 => if (repo.operation == null and repo.changes.items.len != 0) {
                const gone = repo.changes.orderedRemove(random.uintLessThan(usize, repo.changes.items.len));
                remove(&repo.staged, gone.path);
            },
            2 => if (repo.remote) {
                repo.remote_ahead += 1;
            },
            3 => if (!has(repo.branches.items, conflicting)) try repo.branches.append(world.w(), conflicting),
            else => repo.stash.clearRetainingCapacity(),
        }
        return .{ .status = try world.status(a, repo) };
    }

    /// GitDesk's invariants: those about the live state, and those that need the world.
    pub fn check(world: *World, quiet: bool, shown: *const Rt.Shown, problems: *uim.sim.Problems) !void {
        const app = world.app;
        try invariants.check(app.state(problems.arena, shown.running), shown.view, problems);

        const shown_status = app.status.get();
        if (shown_status) |s| {
            const of = s.repository orelse "";
            const current = app.current.get() orelse "no repository";
            if (!eql(of, current)) try problems.add("the status of {s} is shown for {s}", .{ of, current });
        }

        if (app.notice.get()) |notice| {
            if (eql(notice.@"error", "Internal") or eql(notice.@"error", "Result.Invalid"))
                try problems.add("a notice reports {s} of {s}: {s}", .{ notice.@"error", notice.op, notice.cause });
        }
        if (shown.@"error") |err| if (err.name == .Internal or err.name == .@"Result.Invalid")
            try problems.add("{t} is shown: {s}", .{ err.name, err.cause });
        // A shell's busy overlay says what the event says a call is doing.
        for (shown.running) |call| if (call.doing.len == 0)
            try problems.add("{t} is in flight, and the app core has no words for what it is doing", .{call.op});

        // Until the app's state has loaded, the core knows no repository.
        if (!quiet or shown.stack[0] == .StartErrorView) return;
        if (app.calls.count() != 0)
            try problems.add("nothing is in flight, but the app core keeps what {d} calls found", .{app.calls.count()});
        const mine_path = app.current.get() orelse return;
        // A step that failed after the saved state changed may leave them apart; the repository the
        // core shows is one on disk, and its status is that of the repository.
        const theirs = world.find(mine_path) orelse
            return problems.add("nothing is in flight, but {s} is current and not a repository", .{mine_path});
        const mine = shown_status orelse return;
        if (theirs.unread) return;
        const fresh = try world.status(problems.arena, theirs);
        const converged = .{ "branch", "branches", "changes", "stash", "operation", "conflicts", "ahead", "behind" };
        inline for (converged) |field| {
            if (!uim.typed.eql(@field(mine, field), @field(fresh, field))) try problems.add(
                "nothing is in flight, but the core's status differs from the repository in " ++ field,
                .{},
            );
        }
    }
};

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

/// `item` as the list holds it, which lives as long as the world.
fn held(list: []const []const u8, item: []const u8) ?[]const u8 {
    return list[indexOf(list, item) orelse return null];
}

fn remove(list: *std.ArrayList([]const u8), item: []const u8) void {
    if (indexOf(list.items, item)) |i| _ = list.orderedRemove(i);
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
