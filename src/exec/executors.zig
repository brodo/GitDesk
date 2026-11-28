//! GitDesk's executors: the effects of the machine that the core runs
//! itself, with git, the file system and the app's saved state
//! (docs/architecture-executors.md). Each is written on the types of one
//! effect, gets its request and the call's subject, and runs one git
//! command, one read of several such as the status, or one change of the
//! saved state. It decides nothing: which step follows which is the app
//! core's (src/app/steps.zig), and the runtime runs the calls that change one
//! repository one at a time, and those that only read it beside them
//! (docs/adr/index.md#0081). git
//! runs with `GIT_OPTIONAL_LOCKS=0`, and a read takes no lock of the repository. Told to stop, by
//! a cancel, the close of its call's window or a quit, an executor kills a read and a command that
//! talks to a remote, and runs a command that writes to its end (`stoppingOf`).
//!
//! An effect that acts on a repository runs in the working tree of the
//! call's subject; `Git.Status`, `Git.TopLevel`, `Git.Init` and `Git.Clone`
//! name the folder they read or make.
//!
//! A failure becomes an error here, once, by what is there after it and not
//! by what git said (docs/adr/index.md#0165):
//! `Git.Missing` where git can't be started, `Repository.Missing`,
//! `Remote.Failed`, `Repository.Locked` (`Work.failureOf`), and `Git.Failed`
//! with git's words for whatever else failed.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
pub const git = @import("git.zig");
pub const disk = @import("disk.zig");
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
pub const askpass = @import("askpass.zig");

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
    .@"State.Windows",
    .@"State.TagsToPush",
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
    // A command that asked: the answer handed on, or the command given up (ADR 0252).
    .@"Git.Answer",
    .@"Git.GiveUp",
};

pub const Options = struct {
    /// The git program, absolute; it is copied.
    git: []const u8,
    /// What git runs with; it is copied.
    git_environment: t.GitEnvironment,
    /// The folder of the app's state, absolute.
    state_dir: []const u8,
    /// The askpass helper, absolute, or null for none: git then asks nothing (`askpass.zig`).
    askpass: ?[]const u8 = null,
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
    /// The socket the askpass helper asks through, and the commands that may ask; null where the
    /// options name no helper, or the socket can't be made (`askpass.zig`).
    asking: ?*askpass.Asking = null,
    /// The number of the last status snapshot. A snapshot is numbered when
    /// its read begins: one read beside a call that changes the repository
    /// may see it half done, and that call's own snapshot, read after its
    /// commands, has a higher number.
    version: std.atomic.Value(u64) = .init(0),
    routes: [routed.len]Host.Route,

    /// `io` is the core's, which the commands that may ask run on.
    pub fn create(gpa: Allocator, io: Io, options: Options) Allocator.Error!*Executors {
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
        errdefer x.store.deinit();
        // The socket is in the temporary folder git gets, else in the folder of the app's state.
        if (options.askpass) |helper| {
            const folder = options.git_environment.tempDir orelse options.state_dir;
            x.asking = try askpass.Asking.create(gpa, io, helper, folder);
        }
        return x;
    }

    /// Gives up every command that waits for an answer, and ends its git, first.
    pub fn destroy(x: *Executors) void {
        if (x.asking) |asking| asking.destroy();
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

    /// The executor of `effect`. Told to stop, by a cancel, a close or a quit, it kills the git of an
    /// effect that only reads or talks to a remote, and runs one that writes to its end, shielded
    /// from the cancel of its task (`stoppingOf`). An error that is none of the machine's and no
    /// cancel fails it as `Internal`, with words for its cause (`disk.unexpected`): no name of an
    /// error reaches the host.
    pub fn run(x: *Executors, comptime effect: M.Effect, job: *Job, request: M.RequestOf(effect)) !M.ResultOf(effect) {
        return x.runEffect(effect, job, request) catch |e| {
            const any: anyerror = e;
            if (any == error.OpFailed) return e;
            return job.fail(.Internal, disk.unexpected(e) orelse return e);
        };
    }

    fn runEffect(
        x: *Executors,
        comptime effect: M.Effect,
        job: *Job,
        request: M.RequestOf(effect),
    ) !M.ResultOf(effect) {
        switch (effect) {
            .@"Git.Answer" => {
                const asking = x.asking orelse return job.fail(.@"Git.Failed", "no command of git waits for an answer");
                return asking.answer(job, request);
            },
            // Nothing waits where git asks nothing.
            .@"Git.GiveUp" => if (x.asking) |asking| asking.giveUp(job.id),
            else => {
                if (comptime M.ResultOf(effect) == t.RemoteEnd) if (x.asking) |asking| if (mayAsk(effect, request))
                    return x.runAsking(effect, asking, job, request);
                return x.runHere(effect, job, request);
            },
        }
    }

    /// Runs the command of `effect` on a task of its own, which may ask, and waits for it as the
    /// effect of `job` (`askpass.zig`).
    fn runAsking(
        x: *Executors,
        comptime effect: M.Effect,
        asking: *askpass.Asking,
        job: *Job,
        request: M.RequestOf(effect),
    ) !t.RemoteEnd {
        const command = try asking.begin(job);
        const copy = uim.typed.clone(command.arena(), request);
        asking.run(Asked(effect).run, .{ x, command, copy }) catch |e| command.ended(.{ .err = e });
        return asking.wait(command, job);
    }

    /// The work of a command that may ask, on its task, on the command's job, which stands for the
    /// jobs of the effects that wait for it.
    fn Asked(comptime effect: M.Effect) type {
        return struct {
            fn run(x: *Executors, command: *askpass.Command, request: M.RequestOf(effect)) void {
                const proxy = &command.proxy;
                var work: Work = .{
                    .x = x,
                    .job = proxy,
                    .io = proxy.io,
                    .arena = proxy.arena,
                    .run = .{ .git = &x.git, .io = proxy.io, .arena = proxy.arena, .cwd = x.store.dir },
                    .command = command,
                };
                const stopping = comptime stoppingOf(effect);
                if (stopping == .killed) work.run.stop = .{ .ctx = proxy, .ask = Work.isCancelled };
                const was: Io.CancelProtection =
                    if (stopping == .shielded) proxy.io.swapCancelProtection(.blocked) else .unblocked;
                defer if (stopping == .shielded) {
                    _ = proxy.io.swapCancelProtection(was);
                };
                if (perform(effect, &work, request)) |end| {
                    command.ended(.{ .done = end });
                } else |e| if (work.failure(effect, e)) |f| {
                    command.ended(.{ .failed = .{ .name = f.name, .cause = f.cause } });
                } else command.ended(.{ .err = e });
            }
        };
    }

    /// Runs `effect` on the thread of `job`.
    fn runHere(x: *Executors, comptime effect: M.Effect, job: *Job, request: M.RequestOf(effect)) !M.ResultOf(effect) {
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
        return perform(effect, &work, request) catch |e|
            if (work.failure(effect, e)) |f| job.fail(f.name, f.cause) else e;
    }
};

/// Whether the command of `effect` with `request` may ask: one that talks to a remote, and a
/// deletion of a branch that deletes it on its remote, where the request says its call can ask
/// (`mayAsk`). Any other gets no helper, and git asks nothing.
fn mayAsk(comptime effect: M.Effect, request: M.RequestOf(effect)) bool {
    return switch (effect) {
        .@"Git.BranchDelete" => request.deleteRemote and request.mayAsk,
        else => request.mayAsk,
    };
}

/// What becomes of the work of an effect whose job is told to stop, by a cancel, a close or a quit
/// (docs/adr/index.md#0200).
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
        // The answer the command of a fetch, a pull, a push or a clone goes on with.
        .@"Git.Answer",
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
        .@"State.Windows" => s.update(io, store.saveWindows, .{request}),
        .@"State.TagsToPush" => s.update(io, store.saveTagsToPush, .{request}),
        .@"Git.Version" => repositories.readVersion(work),
        .@"Git.Identity" => repositories.readIdentity(work),
        .@"Git.SetGlobalConfig" => repositories.setGlobalConfig(work, request),
        .@"Git.Status" => repositories.readStatus(work, request),
        .@"Git.TopLevel" => repositories.topLevel(work, request.path),
        .@"Git.Init" => repositories.initialize(work, request.path),
        .@"Git.Clone" => ended(remote.clone(work, request)),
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
        .@"Git.Switch" => branches.switchTo(work, request),
        .@"Git.BranchRename" => branches.rename(work, request),
        .@"Git.BranchDelete" => ended(branches.delete(work, request)),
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
        .@"Git.Fetch" => ended(remote.fetch(work, request)),
        .@"Git.Pull" => remote.pull(work, request),
        .@"Git.Push" => ended(remote.push(work, request)),
        else => @compileError("no executor is written for " ++ @tagName(effect) ++ "; it is not in `routed`"),
    };
}

/// A command that talks to a remote ended, with no question left: the end the effect has, where git
/// asked nothing or asks through no helper.
fn ended(command: anyerror!void) anyerror!t.RemoteEnd {
    try command;
    return .{};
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
    /// The command the work is, where it may ask: its git asks the person through the helper.
    command: ?*askpass.Command = null,

    /// The git commands of the work run in the working tree at `path`, and
    /// nowhere else: git looks for no repository above it.
    pub fn in(work: *Work, path: []const u8) !void {
        work.run = work.run.confined(path, try work.environmentOf(path));
        work.repository = path;
    }

    /// The environment of git in the repository whose working tree is `path`: with the askpass
    /// helper, where the work may ask.
    pub fn environmentOf(work: *Work, path: []const u8) !*const std.process.Environ.Map {
        const base = try work.x.environments.of(work.io, path);
        const command = work.command orelse return base;
        return command.environment(base);
    }

    /// The work talks to the remote `name` of the repository it is in: a question of ssh of a host
    /// names the host of its URL.
    pub fn talksTo(work: *Work, name: []const u8) !void {
        const command = work.command orelse return;
        const output = try work.run.exec(&.{ "remote", "get-url", name });
        if (output.code == 0) command.talksTo(std.mem.trimEnd(u8, output.stdout, "\r\n"));
    }

    /// The error of the machine an error of the work of `effect` is, and why; null for an error
    /// that is none of them, which `Executors.run` words as `Internal`, or a cancel.
    fn failure(work: *Work, comptime effect: M.Effect, e: anyerror) ?struct { name: M.Error, cause: []const u8 } {
        return switch (e) {
            error.GitNotFound => .{ .name = .@"Git.Missing", .cause = work.run.cause },
            error.GitFailed => .{ .name = work.failureOf(effect, false), .cause = work.run.cause },
            error.RemoteFailed => .{ .name = work.failureOf(effect, true), .cause = work.run.cause },
            error.StateUnreadable => .{ .name = .@"Git.Failed", .cause = "the file of GitDesk's state can't be read" },
            error.Rejected => .{ .name = .@"Git.PushRejected", .cause = work.run.cause },
            // A write of the saved state the disk refused fails as `run` fails any other error, with
            // `Internal`, and says which file and why in words (`store.whyNotWritten`).
            else => if (comptime writesState(effect)) written: {
                const why = store.whyNotWritten(e) orelse break :written null;
                const path = std.fs.path.join(work.arena, &.{ work.x.store.dir, store.file_name }) catch
                    break :written null;
                const cause = work.arena.print("{s} can't be written, as {s}", .{ path, why }) catch
                    break :written null;
                break :written .{ .name = .Internal, .cause = cause };
            } else null,
        };
    }

    /// Whether `effect` writes the saved state.
    fn writesState(comptime effect: M.Effect) bool {
        const name = @tagName(effect);
        return std.mem.startsWith(u8, name, "State.") and effect != .@"State.Read";
    }

    /// The error a failure of the work of `effect` ends with, as what is there after it says
    /// (docs/adr/index.md#0165): `Repository.Missing`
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
    _ = disk;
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
    _ = askpass;
}
