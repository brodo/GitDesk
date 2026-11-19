//! GitDesk's executors: the effects of the machine that the core runs
//! itself, with git, the file system and the app's saved state
//! (docs/architecture.md, section 3). Each is written on the types of one
//! effect, gets its request and the call's subject, and runs one git
//! command, one read of several such as the status, or one change of the
//! saved state. It decides nothing: which step follows which is the app
//! core's (src/app/steps.zig), and the runtime runs the calls that change one
//! repository one at a time, and those that only read it beside them
//! (docs/adr/0081-a-call-that-only-reads-its-subject-takes-no-turn.md). git
//! runs with `GIT_OPTIONAL_LOCKS=0`, and a read takes no lock of the repository. Told to stop, by
//! a cancel or a quit, an executor kills a read and a command that talks to a remote, and runs a
//! command that writes to its end (`stoppingOf`).
//!
//! An effect that acts on a repository runs in the working tree of the
//! call's subject; `Git.Status`, `Git.TopLevel`, `Git.Init` and `Git.Clone`
//! name the folder they read or make.
//!
//! A failure becomes an error here, once, by what is there after it and not
//! by what git said (docs/adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md):
//! `Git.Missing` where git can't be started, `Repository.Missing`,
//! `Remote.Failed`, `Repository.Locked` (`Work.failureOf`), and `Git.Failed`
//! with git's words for whatever else failed.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
pub const git = @import("git.zig");
pub const status = @import("status.zig");
pub const store = @import("store.zig");
pub const repositories = @import("repositories.zig");
pub const changes = @import("changes.zig");
pub const patch = @import("patch.zig");
pub const remote = @import("remote.zig");
pub const conflicts = @import("conflicts.zig");
pub const integrate = @import("integrate.zig");
pub const branches = @import("branches.zig");
pub const stash = @import("stash.zig");
pub const tags = @import("tags.zig");
pub const worktrees = @import("worktrees.zig");
pub const rewrite = @import("rewrite.zig");
pub const watcher = @import("watcher.zig");

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Host = uim.Host(M);
pub const Job = Host.Job;

/// The effects that have an executor. Every other one is the shell's.
pub const routed = [_]M.Effect{
    // The app's saved state.
    .@"State.Read",
    .@"State.Welcomed",
    .@"State.Open",
    .@"State.Forget",
    .@"State.Rename",
    .@"State.ShowDiffs",
    .@"State.Settings",
    .@"State.PromptOff",
    // git itself, and its global config.
    .@"Git.Version",
    .@"Git.Identity",
    .@"Git.SetGlobalConfig",
    // Reads.
    .@"Git.Status",
    .@"Git.TopLevel",
    .@"Git.Diff",
    .@"Git.Log",
    .@"Git.Compare",
    // Changes of a working tree, and making one.
    .@"Git.Init",
    .@"Git.Clone",
    .@"File.Write",
    .@"File.AppendLine",
    .@"Git.ResetIndex",
    .@"Git.Add",
    .@"Git.Apply",
    .@"Git.Commit",
    .@"Git.ResetHard",
    .@"Git.Clean",
    .@"Git.RestoreFile",
    .@"Git.ResetSoft",
    // Commands that can stop at a conflict, and what follows one.
    .@"Git.Revert",
    .@"Git.StashPop",
    .@"Git.ResolveFile",
    .@"Git.Continue",
    .@"Git.Skip",
    .@"Git.Abort",
    // Bringing commits from one place to another, and setting a branch back.
    .@"Git.Merge",
    .@"Git.Rebase",
    .@"Git.CherryPick",
    .@"Git.ResetMixed",
    // Commits of the current branch written again.
    .@"Git.Reorder",
    .@"Git.Squash",
    // Branches, and a commit checked out without one.
    .@"Git.Branch",
    .@"Git.Switch",
    .@"Git.BranchRename",
    .@"Git.BranchDelete",
    .@"Git.CheckoutDetached",
    // The stash, and tags.
    .@"Git.StashPush",
    .@"Git.StashDrop",
    .@"Git.Tag",
    .@"Git.TagDelete",
    // Worktrees.
    .@"Git.WorktreeAdd",
    .@"Git.WorktreeRemove",
    // The remote, its URL, and the rest of the repository settings.
    .@"Git.SetRemote",
    .@"Git.RemoveRemote",
    .@"Git.RepositorySettings",
    .@"Git.SetLocalConfig",
    .@"Git.Fetch",
    .@"Git.Pull",
    .@"Git.Push",
};

pub const Options = struct {
    /// The git program, absolute; it is copied.
    git: []const u8,
    /// What git runs with; it is copied.
    git_environment: t.GitEnvironment,
    /// The folder of the app's state, absolute.
    state_dir: []const u8,
};

/// What the executors share: git and what it runs with, the environment of
/// git in each repository, the app's saved state, the number of the last
/// status snapshot and the runs of `Folder.Watch` that are on. It is the
/// implementation of every effect of `routed`, and the runner of
/// `Folder.Watch`.
pub const Executors = struct {
    gpa: Allocator,
    git: git.Git,
    environments: git.Environments,
    store: store.Store,
    watcher: watcher.Watcher,
    /// The number of the last status snapshot. A snapshot is numbered when
    /// its read begins: one read beside a call that changes the repository
    /// may see it half done, and that call's own snapshot, read after its
    /// commands, has a higher number.
    version: std.atomic.Value(u64) = .init(0),
    routes: [routed.len]Host.Route,

    pub fn create(gpa: Allocator, options: Options) Allocator.Error!*Executors {
        const x = try gpa.create(Executors);
        errdefer gpa.destroy(x);
        var inherited = try git.Git.init(gpa, options.git, options.git_environment);
        errdefer inherited.deinit();
        x.* = .{
            .gpa = gpa,
            .git = inherited,
            .environments = .init(gpa, &x.git),
            .store = try .init(gpa, options.state_dir),
            .watcher = .init(gpa),
            .routes = Host.routesOf(&routed, x),
        };
        return x;
    }

    pub fn destroy(x: *Executors) void {
        x.watcher.deinit();
        x.store.deinit();
        x.environments.deinit();
        x.git.deinit();
        x.gpa.destroy(x);
    }

    /// The number of the next status snapshot.
    pub fn nextVersion(x: *Executors) u64 {
        return x.version.fetchAdd(1, .monotonic) + 1;
    }

    /// The executor of `effect`. Told to stop, by a cancel or a quit, it kills the git of an
    /// effect that only reads or talks to a remote, and runs one that writes to its end, shielded
    /// from the cancel of its task (`stoppingOf`).
    pub fn run(x: *Executors, comptime effect: M.Effect, job: *Job, request: M.RequestOf(effect)) !M.ResultOf(effect) {
        var work: Work = .{
            .x = x,
            .job = job,
            .io = job.io,
            .arena = job.arena,
            .run = .{ .git = &x.git, .io = job.io, .arena = job.arena, .cwd = x.store.dir },
        };
        const stopping = comptime stoppingOf(effect);
        if (stopping == .killed) work.run.stop = .{ .ctx = job, .ask = Work.isCancelled };
        const was: Io.CancelProtection =
            if (stopping == .shielded) job.io.swapCancelProtection(.blocked) else .unblocked;
        defer if (stopping == .shielded) {
            _ = job.io.swapCancelProtection(was);
        };
        return perform(effect, &work, request) catch |e| switch (e) {
            error.GitNotFound => job.fail(.@"Git.Missing", work.run.cause),
            error.GitFailed => job.fail(work.failureOf(effect, false), work.run.cause),
            error.RemoteFailed => job.fail(work.failureOf(effect, true), work.run.cause),
            error.StateUnreadable => job.fail(.@"Git.Failed", "the file of GitDesk's state can't be read"),
            error.Rejected => job.fail(.@"Git.PushRejected", work.run.cause),
            else => |other| other,
        };
    }
};

/// What becomes of the work of an effect whose job is told to stop, by a cancel or a quit
/// (docs/adr/0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md).
pub const Stopping = enum {
    /// Its git is killed: a read, which leaves nothing half done, and a command that talks to a
    /// remote, which may wait for it for long. A pull kills its fetch only, and shields its merge
    /// or rebase (`remote.pull`).
    killed,
    /// It runs to its end, shielded from the cancel of its task: a command that writes the
    /// repository, the saved state or a file, killed halfway, would leave it between two states.
    shielded,
};

pub fn stoppingOf(comptime effect: M.Effect) Stopping {
    return switch (effect) {
        .@"State.Read",
        .@"Git.Version",
        .@"Git.Identity",
        .@"Git.Status",
        .@"Git.TopLevel",
        .@"Git.Diff",
        .@"Git.Log",
        .@"Git.Compare",
        .@"Git.RepositorySettings",
        .@"Git.Clone",
        .@"Git.Fetch",
        .@"Git.Push",
        .@"Git.Pull",
        => .killed,
        else => .shielded,
    };
}

/// The git folder of the working tree at `tree`, as its `.git` says: that folder, or the one a
/// `.git` file names, as a linked worktree's does (`gitdir: <path>`). Null where there is none.
pub fn gitFolder(io: Io, arena: Allocator, tree: []const u8) ?[]const u8 {
    const cwd = Io.Dir.cwd();
    const dot_git = std.fs.path.join(arena, &.{ tree, ".git" }) catch return null;
    const stat = cwd.statFile(io, dot_git, .{}) catch return null;
    if (stat.kind == .directory) return dot_git;
    const text = cwd.readFileAlloc(io, dot_git, arena, .limited(64 * 1024)) catch return null;
    const prefix = "gitdir: ";
    const line = std.mem.trimEnd(u8, text, "\r\n");
    if (!std.mem.startsWith(u8, line, prefix)) return null;
    const named = line[prefix.len..];
    const folder = if (std.fs.path.isAbsolute(named)) named else std.fs.path.join(arena, &.{ tree, named }) catch
        return null;
    cwd.access(io, folder, .{}) catch return null;
    return folder;
}

fn perform(comptime effect: M.Effect, work: *Work, request: M.RequestOf(effect)) anyerror!M.ResultOf(effect) {
    const s = &work.x.store;
    const io = work.io;
    return switch (effect) {
        .@"State.Read" => repositories.readState(work),
        .@"State.Welcomed" => s.update(io, store.welcomed, .{}),
        .@"State.Open" => s.update(io, store.open, .{request}),
        .@"State.Forget" => s.update(io, store.forget, .{request}),
        .@"State.Rename" => s.update(io, store.rename, .{request}),
        .@"State.ShowDiffs" => s.update(io, store.showDiffs, .{request}),
        .@"State.Settings" => s.update(io, store.saveSettings, .{request}),
        .@"State.PromptOff" => s.update(io, store.promptOff, .{request}),
        .@"Git.Version" => repositories.readVersion(work),
        .@"Git.Identity" => repositories.readIdentity(work),
        .@"Git.SetGlobalConfig" => repositories.setGlobalConfig(work, request),
        .@"Git.Status" => repositories.readStatus(work, request.repository),
        .@"Git.TopLevel" => repositories.topLevel(work, request.path),
        .@"Git.Init" => repositories.initialize(work, request.path),
        .@"Git.Clone" => remote.clone(work, request),
        .@"Git.Diff" => changes.diff(work, request),
        .@"Git.Log" => changes.log(work, request),
        .@"Git.Compare" => branches.compare(work, request.branch),
        .@"File.Write" => changes.writeFile(work, request),
        .@"File.AppendLine" => changes.appendLine(work, request),
        .@"Git.ResetIndex" => changes.resetIndex(work, request.path),
        .@"Git.Add" => changes.add(work, request.paths),
        .@"Git.Apply" => changes.apply(work, request),
        .@"Git.Commit" => changes.commit(work, request),
        .@"Git.ResetHard" => changes.resetHard(work),
        .@"Git.Clean" => changes.clean(work, request.path),
        .@"Git.RestoreFile" => changes.restoreFile(work, request.path),
        .@"Git.ResetSoft" => changes.resetSoft(work),
        .@"Git.Revert" => conflicts.revert(work, request.sha),
        .@"Git.StashPop" => conflicts.stashPop(work),
        .@"Git.ResolveFile" => conflicts.resolveFile(work, request),
        .@"Git.Continue" => conflicts.continueWaiting(work),
        .@"Git.Skip" => conflicts.skipPatch(work),
        .@"Git.Abort" => conflicts.abortWaiting(work),
        .@"Git.Merge" => integrate.merge(work, request),
        .@"Git.Rebase" => integrate.rebase(work, request.branch),
        .@"Git.CherryPick" => integrate.cherryPick(work, request),
        .@"Git.ResetMixed" => integrate.resetMixed(work, request.sha),
        .@"Git.Reorder" => rewrite.reorder(work, request),
        .@"Git.Squash" => rewrite.squash(work, request),
        .@"Git.Branch" => branches.create(work, request),
        .@"Git.Switch" => branches.switchTo(work, request.branch),
        .@"Git.BranchRename" => branches.rename(work, request),
        .@"Git.BranchDelete" => branches.delete(work, request),
        .@"Git.CheckoutDetached" => branches.checkoutDetached(work, request.sha),
        .@"Git.StashPush" => stash.push(work),
        .@"Git.StashDrop" => stash.drop(work),
        .@"Git.Tag" => tags.create(work, request),
        .@"Git.TagDelete" => tags.delete(work, request),
        .@"Git.WorktreeAdd" => worktrees.add(work, request),
        .@"Git.WorktreeRemove" => worktrees.remove(work, request),
        .@"Git.SetRemote" => remote.setRemote(work, request),
        .@"Git.RemoveRemote" => remote.removeRemote(work),
        .@"Git.RepositorySettings" => remote.readSettings(work),
        .@"Git.SetLocalConfig" => remote.setLocalConfig(work, request),
        .@"Git.Fetch" => remote.fetch(work, request),
        .@"Git.Pull" => remote.pull(work, request),
        .@"Git.Push" => remote.push(work, request),
        else => @compileError("no executor is written for " ++ @tagName(effect) ++ "; it is not in `routed`"),
    };
}

/// One effect on its way through its executor.
pub const Work = struct {
    x: *Executors,
    job: *Job,
    io: Io,
    /// Lives as long as the job; the result is allocated here.
    arena: Allocator,
    /// The git commands of the work. Once the work is in a repository, they run there.
    run: git.Run,
    /// The working tree the work is in.
    repository: ?[]const u8 = null,

    /// The git commands of the work run in the working tree at `path`, and
    /// nowhere else: git looks for no repository above it.
    pub fn in(work: *Work, path: []const u8) !void {
        work.run = work.run.confined(path, try work.x.environments.of(work.io, path));
        work.repository = path;
    }

    /// The error a failure of the work of `effect` ends with, as what is there after it says
    /// (docs/adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md): `Repository.Missing`
    /// where the working tree it runs in is not there or holds no repository; `Remote.Failed` where
    /// it failed in a command that talks to a remote (`talked`); `Repository.Locked` where a
    /// command git ran failed and the git folder holds `index.lock`; else `Git.Failed`. `Git.Init`
    /// makes the repository it runs in.
    fn failureOf(work: *Work, comptime effect: M.Effect, talked: bool) M.Error {
        const tree = if (effect == .@"Git.Init") null else work.repository;
        const folder = if (tree) |path| gitFolder(work.io, work.arena, path) else null;
        if (tree != null and folder == null) return .@"Repository.Missing";
        if (talked) return .@"Remote.Failed";
        if (folder) |git_folder| if (work.run.git_failed) {
            const lock = std.fs.path.join(work.arena, &.{ git_folder, "index.lock" }) catch return .@"Git.Failed";
            if (Io.Dir.cwd().access(work.io, lock, .{})) |_| return .@"Repository.Locked" else |_| {}
        };
        return .@"Git.Failed";
    }

    /// The git commands of the work run in the working tree of the call's subject.
    pub fn inSubject(work: *Work) !void {
        const subject = work.job.subject orelse return work.run.fail("no repository is open", .{});
        try work.in(subject.repository orelse return work.run.fail("no repository is open", .{}));
    }

    /// The git commands of the work read and write git's global config: they
    /// run in the folder of the app's state, in no repository.
    pub fn inGlobalConfig(work: *Work) !void {
        try Io.Dir.cwd().createDirPath(work.io, work.x.store.dir);
        work.run = work.run.in(work.x.store.dir);
    }

    /// Stops the commands of the work when its call is cancelled, and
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
        switch (job.effect) {
            inline else => |effect| {
                if (M.ProgressOf(effect) != t.Progress) return;
                job.progress(@unionInit(M.Progress, @tagName(effect), .{
                    .phase = progress.phase,
                    .percent = progress.percent,
                }));
            },
        }
    }
};

test {
    _ = git;
    _ = status;
    _ = store;
    _ = repositories;
    _ = changes;
    _ = patch;
    _ = remote;
    _ = conflicts;
    _ = integrate;
    _ = branches;
    _ = stash;
    _ = tags;
    _ = worktrees;
    _ = rewrite;
    _ = watcher;
}
