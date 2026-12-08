//! The causes that make the fake git's effects fail each time they touch them, until a change
//! from outside ends them (docs/adr/index.md#0159):
//! a remote that can't be reached or refuses, another git's lock of the index, a folder that is
//! gone or no repository, a full disk, and a git that is not there or too old. Each fails with the
//! error an executor finds by what is there: `Remote.Failed`, `Repository.Locked`,
//! `Repository.Missing` and `Git.Missing`; a full disk and a git too old fail as `Git.Failed`
//! (docs/adr/index.md#0165). A git too old says
//! its version, which ends the start
//! (docs/adr/index.md#0162).

const std = @import("std");
const Allocator = std.mem.Allocator;
const gitdesk_app = @import("gitdesk_app");
const M = gitdesk_app.M;
const t = gitdesk_app.t;
const world_file = @import("world.zig");
const World = world_file.World;
const S = world_file.S;
const repo_file = @import("repository.zig");
const Repo = repo_file.Repo;

/// Why the remote fails each command that reaches it, while it does.
pub const RemoteTrouble = enum {
    /// Its host is not found.
    unreachable_host,
    /// It refuses who asks.
    refuses,
};

/// What is wrong with git, while it is.
pub const GitTrouble = enum {
    /// There is no git where the app runs it: every git command fails.
    missing,
    /// The git there is older than the oldest GitDesk runs with: it says so of its version, and
    /// every other git command fails.
    too_old,
};

/// The git the fake is: where it is, and its version, new enough or too old.
pub const git_program = "/usr/bin/git";
pub const git_version: t.Version = .{ .major = 2, .minor = 54, .patch = 0 };
pub const old_git_version: t.Version = .{ .major = 2, .minor = 34, .patch = 1 };

/// What `Git.Version` answers while git is there.
pub fn version(world: *const World) t.GitVersion {
    const old = world.git_trouble == .too_old;
    return .{ .program = git_program, .version = if (old) old_git_version else git_version };
}

/// How many causes that last there are, which `toggleCause` numbers.
pub const causes = 8;

/// Where no cause that lasts is on, the one numbered `which` begins, the repository's of
/// `repo`; where one is, it ends, and the folder that was gone comes back.
pub fn toggleCause(world: *World, repo: *Repo, which: u8) void {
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

/// How `effect` with `request` fails where a cause that lasts touches it: the error an executor
/// finds by what is there, and git's words; null where none does
/// (docs/adr/index.md#0165). A write the full disk
/// fails leaves what it did, as one the simulator fails does (`leaveWork`), by the seed, where it
/// is the effect of the simulator's `job`.
pub fn lasting(
    world: *World,
    a: Allocator,
    comptime effect: M.Effect,
    request: M.RequestOf(effect),
    subject: ?M.Subject,
    job: ?*S.Job,
) !?S.Rt.OpError {
    const repo: ?*Repo = if (subject) |s| if (s.repository) |path| world.find(path) else null else null;
    const name = @tagName(effect);
    const of_git = comptime std.mem.startsWith(u8, name, "Git.");
    if (of_git) if (world.git_trouble) |trouble| switch (trouble) {
        .missing => return .{ .name = .@"Git.Missing", .cause = "git was not found at " ++ git_program },
        // An old git tells its version, and knows no option of a newer one.
        .too_old => if (effect != .@"Git.Version")
            return .{ .name = .@"Git.Failed", .cause = "error: unknown option `end-of-options'" },
    };
    // The repository the effect runs in: the subject's, or the one a status reads. A clone, a new
    // repository and the top of a working tree are about a folder, which need hold none: what is
    // there decides how they go (`run`), as the executors find no working tree of theirs.
    const in: ?*Repo = switch (effect) {
        .@"Git.Status" => world.find(request.worktree),
        .@"Git.Init", .@"Git.Clone", .@"Git.TopLevel", .@"Git.Locate" => null,
        else => repo,
    };
    const in_folder = of_git or comptime std.mem.startsWith(u8, name, "File.");
    if (in_folder) if (in) |r| if (r.away) |away| {
        if (away == .gone) return .{
            .name = .@"Repository.Missing",
            .cause = try a.print("git could not be started in {s}: it doesn't exist", .{r.path}),
        };
        if (of_git) return .{
            .name = .@"Repository.Missing",
            .cause = "fatal: not a git repository (or any of the parent directories): .git",
        };
    };
    // These take the lock of the index first. The others that write it find it at the stage
    // they write it, once what they refuse before is refused and where they have something to
    // do: a switch, a checkout, a reset, a merge and a pull's merge, a rebase, a pick, a revert,
    // a reorder, a squash, a continue, giving up and a branch deletion's switch (`indexFree`).
    // Any command of git that fails while the lock is held is `Repository.Locked`, as the
    // executor finds it (`World.lockedAfter`), and the commands that
    // talk to a remote find one that fails (`reachRemote`).
    const writes_index = switch (effect) {
        .@"Git.Add", .@"Git.ResetIndex", .@"Git.Commit", .@"Git.ResetHard" => true,
        // Lines staged are applied to the index; lines discarded to the working tree alone.
        .@"Git.Apply" => request.action == .stage,
        .@"Git.RestoreFile" => true,
        // Only on a branch, and a pop only of the branch's stash: the executor refuses the others
        // before git is asked (ADR 0247).
        .@"Git.StashPush", .@"Git.StashFiles" => if (repo) |r|
            !std.mem.eql(u8, r.branch, repo_file.detached)
        else
            true,
        .@"Git.StashPop" => if (repo) |r|
            !std.mem.eql(u8, r.branch, repo_file.detached) and repo_file.stashOfBranch(r, r.branch) != null
        else
            true,
        // An undo of a file git holds no conflict of changes nothing, and takes no lock.
        .@"Git.ResolveFile" => request.choice != .undo,
        // git adds the file the tool saved.
        .@"Git.MergeTool" => true,
        else => false,
    };
    if (writes_index) if (repo) |r| if (r.locked) return try locked(a, r);
    const writes = switch (effect) {
        .@"State.Read", .@"Git.Version", .@"Git.Identity", .@"Git.RepositorySettings" => false,
        .@"Git.Issues", .@"Git.IssueCommits" => false,
        .@"Clipboard.Copy", .@"External.Open", .@"Folder.Trash", .@"External.Programs" => false,
        .@"External.SaveAs", .@"External.PickFile" => false,
        .@"Git.CompareTools", .@"Git.DiffTool" => false,
        .@"Git.Status", .@"Git.Diff", .@"Git.Log", .@"Git.Compare", .@"Git.TopLevel" => false,
        .@"Git.Locate" => false,
        // It writes the objects of its merge, and a disk that is full makes it foresee nothing, as
        // any failure of its git does (`fake_git/commands.zig`).
        .@"Git.MergeTree" => false,
        .@"Git.Reflog", .@"Git.Files", .@"Git.FileContent", .@"Git.Blame" => false,
        else => true,
    };
    // A full disk is told from another failure by git's words alone: it stays `Git.Failed`.
    if (writes and world.disk_full) {
        var hasher: std.hash.Wyhash = .init(world.seed);
        hasher.update(name);
        hasher.update(std.mem.asBytes(&world.version));
        var prng: std.Random.DefaultPrng = .init(hasher.final());
        const failure: S.Rt.OpError = .{ .name = .@"Git.Failed", .cause = "No space left on device" };
        if (job) |j| try world.leaveWork(a, effect, j, failure, prng.random());
        return failure;
    }
    return null;
}

/// How a command that writes the index of `repo` fails while another git holds its lock.
fn locked(a: Allocator, repo: *const Repo) !S.Rt.OpError {
    return .{
        .name = .@"Repository.Locked",
        .cause = try a.print("fatal: Unable to create '{s}/.git/index.lock': File exists.", .{repo.path}),
    };
}

/// A command of an effect that writes the index of `repo` at one of its stages fails there while
/// another git holds its lock: the merge of a pull, after its fetch, and the switch before a branch
/// is deleted.
pub fn indexFree(world: *World, a: Allocator, repo: *const Repo) !void {
    if (!repo.locked) return;
    const failure = try locked(a, repo);
    return world.failAs(failure.name, "{s}", .{failure.cause});
}

/// The command that talks to the remote at `url` fails while the remote can't be reached or
/// refuses who asks: a fetch, a pull's fetch, a push, a clone and a deletion on the remote.
pub fn reachRemote(world: *World, url: []const u8) !void {
    const trouble = world.remote_trouble orelse return;
    return switch (trouble) {
        .unreachable_host => world.failAs(
            .@"Remote.Failed",
            "fatal: unable to access '{s}/': Could not resolve host",
            .{url},
        ),
        .refuses => world.failAs(
            .@"Remote.Failed",
            "remote: Permission denied.\nfatal: unable to access '{s}/': The requested URL returned error: 403",
            .{url},
        ),
    };
}
