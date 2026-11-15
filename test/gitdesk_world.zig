//! GitDesk's `World` for the simulator (uim/docs/architecture.md, section
//! 5.1): a fake git that answers the app core's requests from repositories
//! in memory, the values a user could pick right now, changes from outside
//! the app, and the invariants that need the world.
//!
//! The fake git stands in for the executors. It answers each request with a
//! fresh status snapshot, numbered per repository, and acts on the
//! repository the request names, not on the current one. Like an executor,
//! it reads what to do from the request alone, never from the params or the
//! payload of the call.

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
    stash: std.ArrayList(t.Change) = .empty,
    operation: ?t.Operation = null,
    conflicts: std.ArrayList([]const u8) = .empty,
    /// Newest first.
    commits: std.ArrayList(Commit) = .empty,
    /// Counts the status snapshots.
    version: u64 = 0,
};

const files = [_][]const u8{ "app.js", "notes.txt", "README.md", "src/main.zig" };

/// The fake git, with the app core it is checked against.
pub const World = struct {
    /// Holds the repositories; freed with the world.
    arena: std.heap.ArenaAllocator,
    app: *App,
    repos: std.ArrayList(*Repo) = .empty,
    current: ?*Repo = null,
    welcome_completed: bool = true,
    identity: t.Identity = .{ .name = "Ada Lovelace", .email = "ada@example.com" },
    next_sha: u32 = 0x4e99f16,
    /// Why the request that runs failed.
    cause: []const u8 = "",
    // What a handler found for the result of its operation.
    diff: t.LoadedDiff = .{ .canExpand = false },
    message: []const u8 = "",
    page: t.HistoryResult = .{ .commits = &.{}, .total = 0 },

    const Failed = error{ Failed, Rejected };

    /// Two repositories, the first with a history long enough to page.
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
        _ = try world.add("/work/other", true);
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
        if (world.find(path) != null) return world.fail("{s} already holds a repository", .{path});
        return world.add(path, remote);
    }

    fn fail(world: *World, comptime fmt: []const u8, args: anytype) Failed {
        world.cause = world.w().print(fmt, args) catch "out of memory";
        return error.Failed;
    }

    fn open(world: *World) Failed!*Repo {
        return world.current orelse world.fail("no repository is open", .{});
    }

    /// A fresh status snapshot of `repo`, in `a`.
    pub fn status(a: Allocator, repo: *Repo) !t.Status {
        repo.version += 1;
        const first_page = repo.commits.items[0..@min(repo.commits.items.len, gitdesk_app.page_size)];
        const commits = try a.alloc(t.CommitInfo, first_page.len);
        for (commits, first_page) |*info, commit| info.* = try infoOf(a, commit);
        return .{
            .version = repo.version,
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

    /// Runs `request` the way the executors do: on the repository it names.
    pub fn execute(world: *World, a: Allocator, request: *const Rt.Request) !Rt.Outcome {
        const op = request.call.op;
        const before = world.current;
        const moves = gitdesk_app.isRepositoryOp(op);
        if (!moves) world.current = if (subjectOf(request.subject)) |path| world.find(path) else null;
        defer if (!moves) {
            world.current = before;
        };
        if (!moves and world.current == null) if (subjectOf(request.subject)) |path| return .{ .failure = .{
            .name = .@"Git.Failed",
            .cause = try a.print("{s} is no longer open", .{path}),
        } };
        const result = world.run(a, request) catch |e| switch (e) {
            error.Failed => return .{ .failure = .{ .name = .@"Git.Failed", .cause = world.cause } },
            error.Rejected => return .{ .failure = .{
                .name = .@"Git.PushRejected",
                .cause = "the remote has newer commits",
                .data = .{ .@"Git.PushRejected" = .{ .status = try status(a, world.current.?) } },
            } },
            else => |other| return other,
        };
        return .{ .result = result };
    }

    fn subjectOf(subject: ?M.Subject) ?[]const u8 {
        return if (subject) |s| s.repository else null;
    }

    fn run(world: *World, a: Allocator, request: *const Rt.Request) !M.Result {
        try world.handle(a, request);
        switch (request.call.op) {
            inline else => |op| {
                const Case = @FieldType(M.Result, @tagName(op));
                const result: Case = switch (Case) {
                    void => {},
                    t.AppState => try world.appState(a),
                    t.MaybeStatus => .{ .status = if (world.current) |repo| try status(a, repo) else null },
                    t.StatusResult => .{ .status = try status(a, try world.open()) },
                    t.RepositoryResult => .{
                        .status = try status(a, try world.open()),
                        .repository = (try world.open()).path,
                    },
                    t.DiffResult => .{ .diff = world.diff, .status = try status(a, try world.open()) },
                    t.RefreshResult => .{ .status = try status(a, try world.open()) },
                    t.CompareResult => try world.compare(a),
                    t.UndoCommitResult => .{ .status = try status(a, try world.open()), .message = world.message },
                    t.HistoryResult => world.page,
                    else => @compileError("the fake git has no result of the type " ++ @typeName(Case)),
                };
                return @unionInit(M.Result, @tagName(op), result);
            },
        }
    }

    fn appState(world: *World, a: Allocator) !t.AppState {
        const paths = try a.alloc([]const u8, world.repos.items.len);
        for (paths, world.repos.items) |*path, repo| path.* = repo.path;
        return .{
            .welcomeCompleted = world.welcome_completed,
            .repositories = paths,
            .current = if (world.current) |repo| repo.path else null,
            .status = if (world.current) |repo| try status(a, repo) else null,
            .identity = world.identity,
        };
    }

    fn compare(world: *World, a: Allocator) !t.CompareResult {
        const repo = try world.open();
        var ahead: std.ArrayList([]const u8) = .empty;
        for (repo.commits.items) |c| {
            if (!c.pushed) try ahead.append(a, c.sha);
        }
        return .{ .status = try status(a, repo), .ahead = ahead.items, .behind = &.{} };
    }

    /// What the operation of `request` does to the world. It reads the
    /// request, as an executor does.
    fn handle(world: *World, a: Allocator, request: *const Rt.Request) !void {
        switch (request.payload) {
            .@"Op.LoadAppState" => {},
            .@"Op.CompleteWelcome", .@"Op.SaveAppSettings" => |payload| {
                world.identity = .{ .name = try world.keep(payload.name), .email = try world.keep(payload.email) };
                if (request.payload == .@"Op.CompleteWelcome") world.welcome_completed = true;
            },

            // ---- repositories ----
            .@"Op.CreateRepository" => |payload| world.current = try world.addNew(payload.path, false),
            .@"Op.AddLocalRepository" => |payload| {
                world.current = world.find(payload.path) orelse try world.add(payload.path, false);
            },
            .@"Op.CloneRepository" => |payload| world.current = try world.addNew(payload.path, true),
            .@"Op.SwitchRepository" => |payload| {
                const path = payload.repository;
                world.current = world.find(path) orelse return world.fail("{s} is not a repository", .{path});
            },
            .@"Op.RemoveRepository" => |payload| {
                const repo = world.find(payload.repository) orelse
                    return world.fail("{s} is not a repository", .{payload.repository});
                const index = std.mem.findScalar(*Repo, world.repos.items, repo).?;
                _ = world.repos.orderedRemove(index);
                world.current = if (payload.current) |next|
                    world.find(next) orelse return world.fail("{s} is not a repository", .{next})
                else
                    null;
            },
            // A URL gives the repository its remote; no branch is published to it yet.
            .@"Op.SaveRepositorySettings" => |payload| if (payload.remoteUrl != null) {
                (try world.open()).remote = true;
            },

            // ---- the remote ----
            .@"Op.Fetch" => fetch(try world.open()),
            .@"Op.Pull" => {
                const repo = try world.open();
                fetch(repo);
                repo.behind = 0;
            },
            .@"Op.Push" => {
                const repo = try world.open();
                fetch(repo);
                if (repo.behind != 0) return error.Rejected;
                pushed(repo);
            },
            .@"Op.ForcePush" => {
                const repo = try world.open();
                repo.remote_ahead = 0;
                repo.behind = 0;
                pushed(repo);
            },
            .@"Op.PublishBranch" => |payload| {
                const repo = try world.open();
                if (!repo.remote) return world.fail("{s} has no remote", .{repo.path});
                if (!has(repo.branches.items, payload.branch)) return world.fail("no branch {s}", .{payload.branch});
                if (!has(repo.published.items, payload.branch))
                    try repo.published.append(world.w(), try world.w().dupe(u8, payload.branch));
            },

            // ---- branches ----
            .@"Op.CreateBranch" => |payload| {
                const repo = try world.open();
                if (has(repo.branches.items, payload.name))
                    return world.fail("a branch named {s} already exists", .{payload.name});
                try repo.branches.append(world.w(), try world.w().dupe(u8, payload.name));
            },
            .@"Op.CheckoutBranch", .@"Op.StashAndCheckout" => |payload| {
                const repo = try world.open();
                const branch = held(repo.branches.items, payload.branch) orelse
                    return world.fail("there is no branch named {s}", .{payload.branch});
                if (payload.stash) {
                    try repo.stash.appendSlice(world.w(), repo.changes.items);
                    repo.changes.clearRetainingCapacity();
                }
                repo.branch = branch;
            },
            .@"Op.RenameBranch" => |payload| {
                const repo = try world.open();
                const from = payload.branch;
                const index = indexOf(repo.branches.items, from) orelse
                    return world.fail("there is no branch named {s}", .{from});
                if (has(repo.branches.items, payload.name))
                    return world.fail("a branch named {s} already exists", .{payload.name});
                const to = try world.keep(payload.name);
                if (eql(repo.branch, from)) repo.branch = to;
                if (eql(repo.default, from)) repo.default = to;
                repo.branches.items[index] = to;
                remove(&repo.published, from);
            },
            .@"Op.DeleteBranch" => |payload| {
                const repo = try world.open();
                const branch = payload.branch;
                if (eql(branch, repo.default)) return world.fail("{s} is the default branch", .{branch});
                if (!has(repo.branches.items, branch)) return world.fail("there is no branch named {s}", .{branch});
                // GitHub Desktop switches to the default branch first.
                if (eql(repo.branch, branch)) repo.branch = repo.default;
                remove(&repo.branches, branch);
                remove(&repo.published, branch);
            },
            .@"Op.Merge" => |payload| {
                const repo = try world.open();
                const into = repo.branch;
                try world.record(repo, try a.print("Merge branch '{s}' into {s}", .{ payload.branch, into }), &.{});
            },
            .@"Op.Rebase" => |payload| {
                const repo = try world.open();
                if (!has(repo.branches.items, payload.branch))
                    return world.fail("there is no branch named {s}", .{payload.branch});
                repo.ahead += 1;
            },
            .@"Op.CherryPick" => |payload| {
                const repo = try world.open();
                for (payload.shas) |picked| {
                    const summary = if (commitOf(repo, picked)) |c| c.summary else "Cherry-picked commit";
                    try world.record(repo, summary, &.{});
                }
            },
            .@"Op.RevertCommit" => |payload| {
                const repo = try world.open();
                const reverted = commitOf(repo, payload.sha) orelse
                    return world.fail("there is no commit {s}", .{payload.sha});
                try world.record(repo, try a.print("Revert \"{s}\"", .{reverted.summary}), &.{});
            },
            .@"Op.ResolveConflictedFile" => |payload| {
                const repo = try world.open();
                if (repo.operation == null) return;
                remove(&repo.conflicts, payload.path);
                if (payload.choice == .undo) try repo.conflicts.append(world.w(), try world.w().dupe(u8, payload.path));
            },
            .@"Op.ContinueOperation" => {
                const repo = try world.open();
                if (repo.operation == null) return;
                over(repo);
                try world.record(repo, "Merge", &.{});
            },
            .@"Op.AbortOperation" => over(try world.open()),

            // ---- the working tree and commits ----
            .@"Op.LoadDiff" => |payload| {
                _ = try world.open();
                world.diff = .{ .path = payload.path, .canExpand = !(payload.wholeFile orelse false) };
            },
            .@"Op.LoadHistory" => |payload| {
                const all = (try world.open()).commits.items;
                const from = @min(payload.offset, all.len);
                const to = @min(all.len, from + payload.limit);
                const commits = try a.alloc(t.CommitInfo, to - from);
                for (commits, all[from..to]) |*info, c| info.* = try infoOf(a, c);
                world.page = .{ .commits = commits, .total = @intCast(all.len) };
            },
            .@"Op.Commit" => |payload| {
                const repo = try world.open();
                var committed: std.ArrayList(t.Change) = .empty;
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    if (!has(payload.paths, repo.changes.items[i].path)) {
                        i += 1;
                        continue;
                    }
                    try committed.append(a, repo.changes.orderedRemove(i));
                }
                try world.record(repo, payload.summary, committed.items);
            },
            .@"Op.AmendCommit" => |payload| {
                const repo = try world.open();
                const head = &repo.commits.items[0];
                if (head.pushed) {
                    head.pushed = false;
                    repo.ahead = 1;
                    repo.behind = 1;
                }
                head.summary = try world.keep(payload.summary);
                for (payload.paths) |path| unchange(repo, path);
            },
            .@"Op.UndoCommit" => {
                const repo = try world.open();
                if (repo.commits.items.len < 2) return world.fail("there is no commit to undo", .{});
                const head = repo.commits.orderedRemove(0);
                for (head.files) |file| {
                    if (!changed(repo, file.path)) try repo.changes.append(world.w(), file);
                }
                repo.ahead -|= 1;
                world.message = head.summary;
            },
            .@"Op.StashAll" => {
                const repo = try world.open();
                try repo.stash.appendSlice(world.w(), repo.changes.items);
                repo.changes.clearRetainingCapacity();
            },
            .@"Op.RestoreStash" => {
                const repo = try world.open();
                for (repo.stash.items) |file| {
                    if (!changed(repo, file.path)) try repo.changes.append(world.w(), file);
                }
                repo.stash.clearRetainingCapacity();
            },
            .@"Op.DiscardStash" => (try world.open()).stash.clearRetainingCapacity(),
            .@"Op.DiscardChanges" => |payload| {
                const repo = try world.open();
                switch (payload.scope) {
                    .all => repo.changes.clearRetainingCapacity(),
                    .file => unchange(repo, payload.path orelse return world.fail("no file is named", .{})),
                    .lines, .hunk => {}, // lines are not modelled
                }
            },
            .@"Op.IgnorePath" => |payload| {
                const repo = try world.open();
                var i: usize = 0;
                while (i < repo.changes.items.len) {
                    if (ignores(payload.pattern, repo.changes.items[i].path)) {
                        _ = repo.changes.orderedRemove(i);
                    } else i += 1;
                }
                if (changed(repo, ".gitignore")) return;
                try repo.changes.append(world.w(), .{ .path = ".gitignore", .kind = .modified });
            },
            .@"Op.CreateTag" => |payload| {
                const repo = try world.open();
                const target = commitOf(repo, payload.sha) orelse
                    return world.fail("there is no commit {s}", .{payload.sha});
                for (repo.commits.items) |c| if (has(c.tags.items, payload.name))
                    return world.fail("a tag named {s} already exists", .{payload.name});
                try target.tags.append(world.w(), try world.keep(payload.name));
                repo.unpushed_tags += 1;
            },
            .@"Op.DeleteTag" => |payload| {
                const repo = try world.open();
                for (repo.commits.items) |*c| for (payload.tags) |tag| remove(&c.tags, tag);
            },
            // Nothing the model holds changes.
            else => {},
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
        for (repo.changes.items, 0..) |change, i| if (eql(change.path, path)) {
            _ = repo.changes.orderedRemove(i);
            return;
        };
    }

    // ---- what the simulator asks ----

    /// The values a user could pick for the payload or form field `name`.
    pub fn candidates(world: *World, a: Allocator, field: []const u8) !?uim.sim.Candidates {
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
        if (eql(field, "repository")) {
            const paths = try a.alloc([]const u8, world.repos.items.len);
            for (paths, world.repos.items) |*path, r| path.* = r.path;
            return .{ .bytes = paths };
        }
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
                _ = repo.changes.orderedRemove(random.uintLessThan(usize, repo.changes.items.len));
            },
            2 => if (repo.remote) {
                repo.remote_ahead += 1;
            },
            3 => if (!has(repo.branches.items, "side")) try repo.branches.append(world.w(), "side"),
            else => repo.stash.clearRetainingCapacity(),
        }
        return .{ .status = try status(a, repo) };
    }

    /// The error an executor reports for `request`, with the status it left behind.
    pub fn failure(world: *World, a: Allocator, request: *const Rt.Request, error_name: M.Error) !Rt.OpError {
        const repo = if (subjectOf(request.subject)) |path| world.find(path) else world.current;
        const plain: Rt.OpError = .{ .name = .@"Git.Failed", .cause = "simulated" };
        switch (error_name) {
            // Only the app core refuses a result.
            .@"Result.Invalid" => return plain,
            // It leaves the repository in the middle of the operation.
            .@"Git.MergeConflict" => {
                const in = repo orelse return plain;
                in.operation = .merge;
                in.conflicts.clearRetainingCapacity();
                try in.conflicts.append(world.w(), "app.js");
                in.changes.clearRetainingCapacity();
                try in.changes.append(world.w(), .{ .path = "app.js", .kind = .modified });
                const data: M.Failure = .{ .@"Git.MergeConflict" = .{ .status = try status(a, in) } };
                return .{ .name = error_name, .cause = "simulated", .data = data };
            },
            .@"Git.PushRejected" => {
                const in = repo orelse return plain;
                const data: M.Failure = .{ .@"Git.PushRejected" = .{ .status = try status(a, in) } };
                return .{ .name = error_name, .cause = "simulated", .data = data };
            },
            else => return .{ .name = error_name, .cause = "simulated" },
        }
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

        // Until the app's state has loaded, the core knows no repository.
        if (!quiet or shown.stack[0] == .StartErrorView) return;
        const theirs_path = if (world.current) |repo| repo.path else "no repository";
        const mine_path = app.current.get() orelse "no repository";
        if (!eql(mine_path, theirs_path)) return problems.add(
            "nothing is in flight, but {s} is current in the core and {s} in the world",
            .{ mine_path, theirs_path },
        );
        const mine = shown_status orelse return;
        const theirs = try status(problems.arena, world.current orelse return);
        const converged = .{ "branch", "branches", "changes", "stash", "operation", "conflicts", "ahead", "behind" };
        inline for (converged) |field| {
            if (!uim.typed.eql(@field(mine, field), @field(theirs, field))) try problems.add(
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

    pub fn execute(core: *Core, a: Allocator, request: *const Rt.Request) !Rt.Outcome {
        return core.git.execute(a, request);
    }

    pub fn candidates(core: *Core, a: Allocator, name: []const u8, _: *const Rt.Shown) !?uim.sim.Candidates {
        return core.git.candidates(a, name);
    }

    pub fn disturb(core: *Core, a: Allocator, random: std.Random) !?M.Notification {
        return core.git.disturb(a, random);
    }

    pub fn fail(core: *Core, a: Allocator, request: *const Rt.Request, error_name: M.Error) !Rt.OpError {
        return core.git.failure(a, request, error_name);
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
