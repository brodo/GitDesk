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
//! call's subject; `Git.Status`, `Git.TopLevel`, `Git.Locate`, `Git.Init` and `Git.Clone`
//! name the folder they read or make, and `CommandLineTool.Install` the link it makes.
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
const shared = @import("shared.zig");
const work_file = @import("work.zig");
pub const git = @import("git.zig");
pub const changes = @import("changes.zig");
const disk = @import("disk.zig");
// The reads of the status, whose commands `bench/status_bench.zig` times one by one.
pub const status = @import("status.zig");
pub const refs = @import("refs.zig");
pub const branch_config = @import("branch_config.zig");
pub const waiting = @import("waiting.zig");
pub const history = @import("history.zig");
const store = @import("store.zig");
const repositories = @import("repositories.zig");
const command_line_tool = @import("command_line_tool.zig");
const patch = @import("patch.zig");
const images = @import("images.zig");
const remote = @import("remote.zig");
const conflicts = @import("conflicts.zig");
const integrate = @import("integrate.zig");
const branches = @import("branches.zig");
const stack = @import("stack.zig");
const git_flow = @import("git_flow.zig");
const stash = @import("stash.zig");
const stash_entries = @import("stash_entries.zig");
const tags = @import("tags.zig");
const exports = @import("exports.zig");
const patch_files = @import("patch_files.zig");
const worktrees = @import("worktrees.zig");
const submodules = @import("submodules.zig");
const rewrite = @import("rewrite.zig");
const watcher = @import("watcher.zig");
const askpass = @import("askpass.zig");
const issues = @import("issues.zig");
const tools = @import("tools.zig");
const files = @import("files.zig");
const signing = @import("signing.zig");
const lfs = @import("lfs.zig");

pub const M = shared.M;
pub const t = shared.t;
pub const Host = shared.Host;
pub const Job = shared.Job;
const Work = work_file.Work;

/// The effects that have an executor. Every other one is the shell's.
pub const routed = [_]M.Effect{
    // The app's saved state.
    .@"State.Read",
    .@"State.Welcomed",
    .@"State.Open",
    .@"State.Forget",
    .@"State.Rename",
    .@"State.ShowDiffs",
    .@"State.HistoryOptions",
    .@"State.Settings",
    .@"State.PromptOff",
    .@"State.Windows",
    .@"State.TagsToPush",
    .@"State.PinnedBranches",
    .@"State.RepositoryGroups",
    // git itself, and its global config.
    .@"Git.Version",
    .@"Git.Identity",
    .@"Git.SetGlobalConfig",
    // The keys that can sign.
    .@"Git.SigningKeys",
    // Reads.
    .@"Git.Status",
    .@"Git.TopLevel",
    .@"Git.Locate",
    .@"Git.Diff",
    .@"Git.Log",
    .@"Git.Compare",
    .@"Git.MergeTree",
    .@"Git.Reflog",
    .@"Git.Files",
    .@"Git.FileContent",
    .@"Git.Blame",
    // The link to the command line tool the shell ships.
    .@"CommandLineTool.Install",
    // Changes of a working tree, and making one.
    .@"Git.Init",
    .@"Git.Clone",
    .@"File.Write",
    .@"File.AppendLine",
    .@"Git.LfsTrack",
    .@"Git.ResetIndex",
    .@"Git.Add",
    .@"Git.Apply",
    .@"Git.Commit",
    .@"Git.ResetHard",
    .@"Git.Clean",
    .@"Git.RestoreFile",
    .@"Git.ResetSoft",
    .@"Git.UndoFirstCommit",
    // Commands that can stop at a conflict, and what follows one.
    .@"Git.Revert",
    .@"Git.StashPop",
    .@"Git.ResolveFile",
    .@"Git.Continue",
    .@"Git.Skip",
    .@"Git.Abort",
    // The diff and merge tools installed, and a file opened in one.
    .@"Git.CompareTools",
    .@"Git.DiffTool",
    .@"Git.MergeTool",
    // Bringing commits from one place to another, and setting a branch back.
    .@"Git.Merge",
    .@"Git.Rebase",
    .@"Git.CherryPick",
    .@"Git.ResetMixed",
    .@"Git.ResetKeep",
    // Commits of the current branch written again.
    .@"Git.Reorder",
    .@"Git.Squash",
    .@"Git.Reword",
    .@"Git.Autosquash",
    // Branches, and a commit checked out without one.
    .@"Git.Branch",
    .@"Git.Switch",
    .@"Git.BranchRename",
    .@"Git.BranchDelete",
    .@"Git.CheckoutDetached",
    // The stash, and tags.
    .@"Git.StashPush",
    .@"Git.StashFiles",
    .@"Git.StashRestoreFile",
    .@"Git.StashDrop",
    .@"Git.Tag",
    .@"Git.TagDelete",
    // The parent a branch is stacked on, and a restack onto the parents.
    .@"Git.SetParent",
    .@"Git.Restack",
    // git-flow's setup, and a branch of it finished.
    .@"Git.SetUpGitFlow",
    .@"Git.FinishGitFlowBranch",
    // Commits written to a file the person picked: their files as a ZIP, and their patches.
    .@"Git.Archive",
    .@"Git.FormatPatch",
    // The changes included written to a patch, and a patch applied.
    .@"Git.ChangesPatch",
    .@"Git.ApplyPatch",
    // Worktrees.
    .@"Git.WorktreeAdd",
    .@"Git.WorktreeRemove",
    // Submodules.
    .@"Git.SubmoduleUpdate",
    .@"Git.SubmoduleAdd",
    .@"Git.SubmoduleRemove",
    // The remotes, their URLs, and the rest of the repository settings.
    .@"Git.SetRemote",
    .@"Git.RenameRemote",
    .@"Git.RemoveRemote",
    .@"Git.RepositorySettings",
    .@"Git.SetLocalConfig",
    .@"Git.SetLocalSigning",
    // The issues the repository keeps (docs/adr/0286-issues-are-an-area-of-the-window.md).
    .@"Git.Issues",
    .@"Git.IssueCommits",
    .@"Git.CreateIssue",
    .@"Git.EditIssue",
    .@"Git.EditWorkflowStates",
    .@"Git.SyncIssues",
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

/// The implementation of every effect of `routed`, and the runner of `Folder.Watch`: what the
/// executors share (`shared.zig`), the runs of `Folder.Watch` that are on and the commands that
/// may ask.
pub const Executors = struct {
    gpa: Allocator,
    shared: shared.Shared,
    watcher: watcher.Watcher,
    /// The socket the askpass helper asks through, and the commands that may ask; null where the
    /// options name no helper, or the socket can't be made (`askpass.zig`).
    asking: ?*askpass.Asking = null,
    routes: [routed.len]Host.Route,

    /// `io` is the core's, which the commands that may ask run on.
    pub fn create(gpa: Allocator, io: Io, options: Options) Allocator.Error!*Executors {
        const x = try gpa.create(Executors);
        errdefer gpa.destroy(x);
        x.* = .{
            .gpa = gpa,
            .shared = undefined,
            .watcher = .init(gpa, &x.shared),
            .routes = Host.routesOf(&routed, x),
        };
        try x.shared.init(gpa, io, options.git, options.git_environment, options.state_dir);
        errdefer x.shared.deinit();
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
        x.shared.deinit();
        x.gpa.destroy(x);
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
        const command = try asking.begin(job, comptime carriesAnswers(effect));
        const copy = uim.typed.clone(command.arena(), request);
        asking.run(Asked(effect).run, .{ x, command, copy }) catch |e| command.ended(.{ .err = e });
        return asking.wait(command, job);
    }

    /// The work of a command that may ask, on its task, on the command's job, which stands for the
    /// jobs of the effects that wait for it.
    fn Asked(comptime effect: M.Effect) type {
        return struct {
            fn run(x: *Executors, command: *askpass.Command, request: M.RequestOf(effect)) void {
                var work = x.workOn(&command.proxy, command);
                if (performStopping(effect, &work, request)) |end| {
                    command.ended(.{ .done = end });
                } else |e| if (work.failure(effect, e)) |f| {
                    command.ended(.{ .failed = .{ .name = f.name, .cause = f.cause } });
                } else command.ended(.{ .err = e });
            }
        };
    }

    /// Runs `effect` on the thread of `job`.
    fn runHere(x: *Executors, comptime effect: M.Effect, job: *Job, request: M.RequestOf(effect)) !M.ResultOf(effect) {
        var work = x.workOn(job, null);
        return performStopping(effect, &work, request) catch |e|
            if (work.failure(effect, e)) |f| job.fail(f.name, f.cause) else e;
    }

    /// The work of an effect on `job`, which starts in the folder of the app's state; `command`
    /// where it may ask.
    fn workOn(x: *Executors, job: *Job, command: ?*askpass.Command) Work {
        const s = &x.shared;
        return .{
            .x = s,
            .watcher = &x.watcher,
            .job = job,
            .io = job.io,
            .arena = job.arena,
            .run = .{ .git = &s.git, .io = job.io, .arena = job.arena, .cwd = s.store.dir },
            .command = command,
        };
    }
};

/// Performs `effect` with `work`, as its job told to stop has it (`stoppingOf`): its git killed,
/// or shielded from the cancel of its task until it ends.
fn performStopping(comptime effect: M.Effect, work: *Work, request: M.RequestOf(effect)) anyerror!M.ResultOf(effect) {
    const stopping = comptime stoppingOf(effect);
    if (stopping == .killed) work.run.stop = .{ .ctx = work.job, .ask = Work.isCancelled };
    const was: Io.CancelProtection =
        if (stopping == .shielded) work.io.swapCancelProtection(.blocked) else .unblocked;
    defer if (stopping == .shielded) {
        _ = work.io.swapCancelProtection(was);
    };
    return perform(effect, work, request);
}

/// Whether the command of `effect` with `request` may ask: one that talks to a remote, and a
/// deletion of a branch that deletes it on its remote, where the request says its call can ask
/// (`mayAsk`). Any other gets no helper, and git asks nothing.
fn mayAsk(comptime effect: M.Effect, request: M.RequestOf(effect)) bool {
    return switch (effect) {
        .@"Git.BranchDelete" => request.deleteRemote and request.mayAsk,
        else => request.mayAsk,
    };
}

/// Whether the answers the command of `effect` goes through with serve the next command of its
/// call: a fetch, a pull and a push, which the sync of the issues follows with the same remote
/// (`askpass.zig`).
fn carriesAnswers(comptime effect: M.Effect) bool {
    return switch (effect) {
        .@"Git.Fetch", .@"Git.Pull", .@"Git.Push" => true,
        else => false,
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
        .@"Git.SigningKeys",
        .@"Git.Status",
        .@"Git.TopLevel",
        .@"Git.Locate",
        .@"Git.Diff",
        .@"Git.Log",
        .@"Git.Compare",
        // It writes the objects of its merge alone, each whole or not at all.
        .@"Git.MergeTree",
        .@"Git.Reflog",
        .@"Git.Files",
        .@"Git.FileContent",
        .@"Git.Blame",
        .@"Git.RepositorySettings",
        .@"Git.Issues",
        .@"Git.IssueCommits",
        .@"Git.Clone",
        .@"Git.Fetch",
        .@"Git.Push",
        .@"Git.Pull",
        // They clone and fetch as a fetch does, and git checks out a commit whole or not at all;
        // an add killed leaves no submodule staged, and a folder half cloned.
        .@"Git.SubmoduleUpdate",
        .@"Git.SubmoduleAdd",
        // The library writes each change of its refs in one transaction, which a kill leaves whole.
        .@"Git.SyncIssues",
        // The answer the command of a fetch, a pull, a push or a clone goes on with.
        .@"Git.Answer",
        // The tools are read; a diff tool is started beside GitDesk, after a read; a merge tool is
        // waited for, and git, ended, has the file as it was (`tools.zig`).
        .@"Git.CompareTools",
        .@"Git.DiffTool",
        .@"Git.MergeTool",
        => .killed,
        else => .shielded,
    };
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
        .@"State.HistoryOptions" => s.update(io, store.listHistory, .{request}),
        .@"State.Settings" => s.update(io, store.saveSettings, .{request}),
        .@"State.PromptOff" => s.update(io, store.promptOff, .{request}),
        .@"State.Windows" => s.update(io, store.saveWindows, .{request}),
        .@"State.TagsToPush" => s.update(io, store.saveTagsToPush, .{request}),
        .@"State.PinnedBranches" => s.update(io, store.savePinnedBranches, .{request}),
        .@"State.RepositoryGroups" => s.update(io, store.saveRepositoryGroups, .{request}),
        .@"Git.Version" => repositories.readVersion(work),
        .@"Git.Identity" => repositories.readIdentity(work),
        .@"Git.SetGlobalConfig" => repositories.setGlobalConfig(work, request),
        .@"Git.SigningKeys" => signing.keys(work),
        .@"Git.Status" => repositories.readStatus(work, request),
        .@"Git.TopLevel" => repositories.topLevel(work, request.path),
        .@"Git.Locate" => repositories.locate(work, request),
        .@"CommandLineTool.Install" => command_line_tool.install(work, request),
        .@"Git.Init" => repositories.initialize(work, request.path),
        .@"Git.Clone" => ended(remote.clone(work, request)),
        .@"Git.Diff" => changes.diff(work, request),
        .@"Git.Log" => changes.log(work, request),
        .@"Git.Compare" => branches.compare(work, request.branch),
        .@"Git.MergeTree" => branches.mergeTree(work, request.branch),
        .@"Git.Reflog" => changes.reflog(work),
        .@"Git.Files" => files.tree(work, request),
        .@"Git.FileContent" => files.content(work, request),
        .@"Git.Blame" => files.blame(work, request),
        .@"File.Write" => changes.writeFile(work, request),
        .@"File.AppendLine" => changes.appendLine(work, request),
        .@"Git.LfsTrack" => lfs.track(work, request),
        .@"Git.ResetIndex" => changes.resetIndex(work, request.path),
        .@"Git.Add" => changes.add(work, request.paths),
        .@"Git.Apply" => changes.apply(work, request),
        .@"Git.Commit" => changes.commit(work, request),
        .@"Git.ResetHard" => changes.resetHard(work),
        .@"Git.Clean" => changes.clean(work, request.path),
        .@"Git.RestoreFile" => changes.restoreFile(work, request.path),
        .@"Git.ResetSoft" => changes.resetSoft(work),
        .@"Git.UndoFirstCommit" => changes.undoFirstCommit(work, request.sha),
        .@"Git.Revert" => integrate.revert(work, request.sha),
        .@"Git.StashPop" => conflicts.stashPop(work),
        .@"Git.ResolveFile" => conflicts.resolveFile(work, request),
        .@"Git.Continue" => conflicts.continueWaiting(work),
        .@"Git.Skip" => conflicts.skipPatch(work),
        .@"Git.Abort" => conflicts.abortWaiting(work),
        .@"Git.CompareTools" => tools.list(work),
        .@"Git.DiffTool" => tools.diff(work, request),
        .@"Git.MergeTool" => tools.merge(work, request),
        .@"Git.Merge" => integrate.merge(work, request),
        .@"Git.Rebase" => integrate.rebase(work, request.branch),
        .@"Git.CherryPick" => integrate.cherryPick(work, request),
        .@"Git.ResetMixed" => integrate.resetMixed(work, request.sha),
        .@"Git.ResetKeep" => integrate.resetKeep(work, request.sha),
        .@"Git.Reorder" => rewrite.reorder(work, request),
        .@"Git.Squash" => rewrite.squash(work, request),
        .@"Git.Reword" => rewrite.reword(work, request),
        .@"Git.Autosquash" => rewrite.autosquash(work, request),
        .@"Git.Branch" => branches.create(work, request),
        .@"Git.Switch" => branches.switchTo(work, request),
        .@"Git.BranchRename" => branches.rename(work, request),
        .@"Git.BranchDelete" => ended(branches.delete(work, request)),
        .@"Git.CheckoutDetached" => branches.checkoutDetached(work, request.sha),
        .@"Git.StashPush" => stash.push(work),
        .@"Git.StashFiles" => stash.pushFiles(work, request.paths),
        .@"Git.StashRestoreFile" => stash.restoreFile(work, request.path),
        .@"Git.StashDrop" => stash.drop(work),
        .@"Git.Tag" => tags.create(work, request),
        .@"Git.TagDelete" => tags.delete(work, request),
        .@"Git.SetParent" => stack.setParent(work, request),
        .@"Git.Restack" => stack.restack(work, request),
        .@"Git.SetUpGitFlow" => git_flow.setUp(work, request),
        .@"Git.FinishGitFlowBranch" => git_flow.finish(work, request),
        .@"Git.Archive" => exports.archive(work, request),
        .@"Git.FormatPatch" => exports.formatPatch(work, request),
        .@"Git.ChangesPatch" => patch_files.create(work, request),
        .@"Git.ApplyPatch" => patch_files.apply(work, request.path),
        .@"Git.WorktreeAdd" => worktrees.add(work, request),
        .@"Git.WorktreeRemove" => worktrees.remove(work, request),
        .@"Git.SubmoduleUpdate" => ended(submodules.update(work, request)),
        .@"Git.SubmoduleAdd" => ended(submodules.add(work, request)),
        .@"Git.SubmoduleRemove" => submodules.remove(work, request),
        .@"Git.SetRemote" => remote.setRemote(work, request),
        .@"Git.RenameRemote" => remote.renameRemote(work, request),
        .@"Git.RemoveRemote" => remote.removeRemote(work, request),
        .@"Git.RepositorySettings" => remote.readSettings(work),
        .@"Git.Issues" => issues.read(work),
        .@"Git.IssueCommits" => changes.issueCommits(work, request),
        .@"Git.CreateIssue" => issues.create(work, request),
        .@"Git.EditIssue" => issues.edit(work, request),
        .@"Git.EditWorkflowStates" => issues.editWorkflowStates(work, request),
        .@"Git.SyncIssues" => ended(issues.sync(work, request)),
        .@"Git.SetLocalConfig" => remote.setLocalConfig(work, request),
        .@"Git.SetLocalSigning" => signing.setLocal(work, request),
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

test {
    _ = git;
    _ = disk;
    _ = status;
    _ = refs;
    _ = branch_config;
    _ = waiting;
    _ = history;
    _ = store;
    _ = repositories;
    _ = command_line_tool;
    _ = changes;
    _ = patch;
    _ = images;
    _ = remote;
    _ = conflicts;
    _ = integrate;
    _ = branches;
    _ = stack;
    _ = stash;
    _ = stash_entries;
    _ = tags;
    _ = patch_files;
    _ = worktrees;
    _ = rewrite;
    _ = watcher;
    _ = askpass;
    _ = issues;
    _ = tools;
    _ = files;
    _ = signing;
    _ = @import("lfs_patterns.zig");
    _ = lfs;
}
