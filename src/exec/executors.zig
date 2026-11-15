//! GitDesk's executors: the operations of the machine that the core runs
//! itself, with git and the file system (docs/architecture.md, section 3).
//! Each is written on the request and the result type of its operation, and
//! gets the request and its subject, the repository, and nothing else.
//!
//! An executor that acts on a repository takes the turn of that repository
//! (queue.zig), runs its git commands and ends with a fresh status snapshot,
//! all within the turn.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
pub const git = @import("git.zig");
pub const queue = @import("queue.zig");
pub const status = @import("status.zig");
pub const store = @import("store.zig");
pub const repositories = @import("repositories.zig");
pub const changes = @import("changes.zig");
pub const patch = @import("patch.zig");
pub const remote = @import("remote.zig");

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Host = uim.Host(M);
pub const Job = Host.Job;

/// The operations that have an executor. Every other one that makes a
/// request is a shell effect.
pub const routed = [_]M.Operation{
    // The app's state and its repositories.
    .@"Op.LoadAppState",
    .@"Op.CompleteWelcome",
    .@"Op.SaveAppSettings",
    .@"Op.CreateRepository",
    .@"Op.AddLocalRepository",
    .@"Op.SwitchRepository",
    .@"Op.RemoveRepository",
    .@"Op.SetRepositoryAlias",
    .@"Op.SaveDiffSettings",
    // The working tree and commits.
    .@"Op.LoadDiff",
    .@"Op.RefreshStatus",
    .@"Op.Commit",
    .@"Op.AmendCommit",
    .@"Op.DiscardChanges",
    .@"Op.IgnorePath",
    .@"Op.UndoCommit",
    .@"Op.LoadHistory",
    // The remote.
    .@"Op.Fetch",
    .@"Op.Pull",
    .@"Op.Push",
    .@"Op.ForcePush",
    .@"Op.PublishBranch",
};

pub const Options = struct {
    /// The git program, absolute; it is copied.
    git: []const u8,
    /// What git runs with; it is copied.
    git_environment: t.GitEnvironment,
    /// The folder of the app's state, absolute.
    state_dir: []const u8,
};

/// What the executors share: git and what it runs with, the queues of the
/// repositories with the environment of git in each, and the app's state. It
/// is the implementation of every operation of `routed`.
pub const Executors = struct {
    gpa: Allocator,
    git: git.Git,
    queues: queue.Queues,
    store: store.Store,
    routes: [routed.len]Host.Route,

    pub fn create(gpa: Allocator, options: Options) Allocator.Error!*Executors {
        const x = try gpa.create(Executors);
        errdefer gpa.destroy(x);
        var inherited = try git.Git.init(gpa, options.git, options.git_environment);
        errdefer inherited.deinit();
        x.* = .{
            .gpa = gpa,
            .git = inherited,
            .queues = .init(gpa, &x.git),
            .store = try .init(gpa, options.state_dir),
            .routes = Host.routesOf(&routed, x),
        };
        return x;
    }

    pub fn destroy(x: *Executors) void {
        x.store.deinit();
        x.queues.deinit();
        x.git.deinit();
        x.gpa.destroy(x);
    }

    /// The executor of `op`.
    pub fn run(x: *Executors, comptime op: M.Operation, job: *Job, request: M.RequestOf(op)) !M.ResultOf(op) {
        var work: Work = .{
            .x = x,
            .job = job,
            .io = job.io,
            .arena = job.arena,
            .run = .{ .git = &x.git, .io = job.io, .arena = job.arena, .cwd = x.store.dir },
        };
        defer work.leave();
        return perform(op, &work, request) catch |e| switch (e) {
            error.GitFailed, error.GitNotFound => job.fail(.@"Git.Failed", work.run.cause),
            error.StateUnreadable => job.fail(.@"Git.Failed", "the file of GitDesk's state can't be read"),
            error.Conflict => job.fail(
                @as(M.Failure, .{ .@"Git.MergeConflict" = .{ .status = work.failure_status.? } }),
                work.run.cause,
            ),
            error.Rejected => job.fail(
                @as(M.Failure, .{ .@"Git.PushRejected" = .{ .status = work.failure_status.? } }),
                work.run.cause,
            ),
            else => |other| other,
        };
    }
};

fn perform(comptime op: M.Operation, work: *Work, request: M.RequestOf(op)) anyerror!M.ResultOf(op) {
    return switch (op) {
        .@"Op.LoadAppState" => repositories.loadAppState(work),
        .@"Op.CompleteWelcome" => repositories.completeWelcome(work, request),
        .@"Op.SaveAppSettings" => repositories.saveIdentity(work, request),
        .@"Op.CreateRepository" => repositories.create(work, request),
        .@"Op.AddLocalRepository" => repositories.addLocal(work, request),
        .@"Op.SwitchRepository" => repositories.switchTo(work, request),
        .@"Op.RemoveRepository" => repositories.remove(work, request),
        .@"Op.SetRepositoryAlias" => repositories.setAlias(work, request),
        .@"Op.SaveDiffSettings" => repositories.saveDiffSettings(work, request),
        .@"Op.LoadDiff" => changes.loadDiff(work, request),
        .@"Op.RefreshStatus" => changes.refresh(work, request),
        .@"Op.Commit" => changes.commit(work, request, false),
        .@"Op.AmendCommit" => changes.commit(work, request, true),
        .@"Op.DiscardChanges" => changes.discard(work, request),
        .@"Op.IgnorePath" => changes.ignore(work, request),
        .@"Op.UndoCommit" => changes.undoCommit(work),
        .@"Op.LoadHistory" => changes.loadHistory(work, request),
        .@"Op.Fetch" => remote.fetch(work, request),
        .@"Op.Pull" => remote.pull(work, request),
        .@"Op.Push" => remote.push(work, request, .plain),
        .@"Op.ForcePush" => remote.push(work, request, .force),
        .@"Op.PublishBranch" => remote.push(work, request, .publish),
        else => @compileError("no executor is written for " ++ @tagName(op) ++ "; it is not in `routed`"),
    };
}

/// One request on its way through its executor.
pub const Work = struct {
    x: *Executors,
    job: *Job,
    io: Io,
    /// Lives as long as the job; the result is allocated here.
    arena: Allocator,
    /// The git commands of the work. Once the work is in a repository, they run there.
    run: git.Run,
    /// The repository the work is in, and its turn.
    repository: ?[]const u8 = null,
    turn: ?queue.Queues.Turn = null,
    /// The status that goes with the error `Conflict` or `Rejected`.
    failure_status: ?t.Status = null,

    /// The key of the queue for commands that change git's global config.
    const global_config = "";

    /// Takes the turn of the repository whose working tree is `path`. The
    /// git commands of the work run there from now on, and nowhere else.
    pub fn enter(work: *Work, path: []const u8) !void {
        std.debug.assert(work.turn == null);
        const turn = try work.x.queues.acquire(work.io, path);
        work.turn = turn;
        work.repository = path;
        work.run = work.run.confined(path, turn.environ().?);
    }

    /// Takes the turn of the repository of the request's subject.
    pub fn enterSubject(work: *Work) !void {
        const subject = work.job.subject orelse return work.run.fail("no repository is open", .{});
        try work.enter(subject.repository orelse return work.run.fail("no repository is open", .{}));
    }

    /// Takes the turn of git's global config: the commands run in the folder of the app's state.
    pub fn enterGlobalConfig(work: *Work) !void {
        std.debug.assert(work.turn == null);
        try Io.Dir.cwd().createDirPath(work.io, work.x.store.dir);
        work.turn = try work.x.queues.acquire(work.io, global_config);
    }

    /// Gives the turn back.
    pub fn leave(work: *Work) void {
        if (work.turn) |turn| turn.release(work.io);
        work.turn = null;
        work.repository = null;
        work.run = work.run.in(work.x.store.dir);
    }

    /// A fresh status snapshot of the repository the work is in.
    pub fn freshStatus(work: *Work) !t.Status {
        return (try work.snapshot()).status;
    }

    pub fn snapshot(work: *Work) !status.Snapshot {
        return status.read(&work.run, work.turn.?, work.repository.?, t.page_size);
    }

    /// Takes the turn of the repository at `path`, which must be the top of
    /// a working tree, and returns its status.
    pub fn open(work: *Work, path: []const u8) !t.Status {
        try work.enter(path);
        const top = try work.run.line(&.{ "rev-parse", "--show-toplevel" });
        if (!std.mem.eql(u8, top, path)) return work.run.fail("{s} is not the folder of a repository", .{path});
        return work.freshStatus();
    }

    /// Stops the commands of the work when its request is cancelled, and
    /// reports the progress git prints.
    pub fn watch(work: *Work) void {
        work.run.stop = .{ .ctx = work.job, .ask = isCancelled };
        work.run.progress = .{ .ctx = work.job, .tell = tellProgress };
    }

    fn isCancelled(ctx: *anyopaque) bool {
        const job: *Job = @ptrCast(@alignCast(ctx));
        return job.isCancelled();
    }

    fn tellProgress(ctx: *anyopaque, progress: git.Progress) void {
        const job: *Job = @ptrCast(@alignCast(ctx));
        switch (job.op) {
            inline else => |op| {
                if (@FieldType(M.Progress, @tagName(op)) != t.Progress) return;
                job.progress(@unionInit(M.Progress, @tagName(op), .{
                    .phase = progress.phase,
                    .percent = progress.percent,
                }));
            },
        }
    }
};

test {
    _ = git;
    _ = queue;
    _ = status;
    _ = store;
    _ = repositories;
    _ = changes;
    _ = patch;
    _ = remote;
}
