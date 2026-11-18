//! The causes that make the fake git's effects fail each time they touch them, until a change
//! from outside ends them (docs/adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md):
//! a remote that can't be reached or refuses, another git's lock of the index, a folder that is
//! gone or no repository, a full disk, and a git that is not there or too old. A git too old says
//! its version, which ends the start
//! (docs/adr/0162-gitdesk-names-the-oldest-git-it-runs-with-and-checks-it-at-start.md).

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
const trackingOf = repo_file.trackingOf;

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

/// Why every command in a repository's folder fails, while it does.
pub const Away = enum {
    /// The folder is gone.
    gone,
    /// The folder is there, and is no repository.
    not_repository,
};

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

/// Why `effect` with `request` fails, as git words it, where a cause that lasts touches it: null
/// where none does. A write the full disk fails leaves what it did, as one the simulator fails
/// does (`leaveWork`), by the seed, where it is the effect of the simulator's `job`.
pub fn lasting(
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
    if (of_git) if (world.git_trouble) |trouble| switch (trouble) {
        .missing => return "git was not found at " ++ git_program,
        // An old git tells its version, and knows no option of a newer one.
        .too_old => if (effect != .@"Git.Version") return "error: unknown option `end-of-options'",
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
        .@"State.Read", .@"Git.Version", .@"Git.Identity", .@"Git.RepositorySettings" => false,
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
