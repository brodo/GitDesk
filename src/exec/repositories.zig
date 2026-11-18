//! The executors of the app's state and its repositories: the saved state
//! (store.zig), git's version, the identity in git's global config, the
//! status of a repository, where the top of a working tree is, and a new
//! repository.

const std = @import("std");
const Io = std.Io;
const executors = @import("executors.zig");
const status_of = @import("status.zig");
const git = @import("git.zig");
const Work = executors.Work;
const t = executors.t;

/// The state of the last session.
pub fn readState(work: *Work) !t.SavedState {
    const saved = try work.x.store.read(work.arena, work.io);
    return .{
        .welcomeCompleted = saved.welcomeCompleted,
        .repositories = saved.repositories,
        .current = saved.current,
        .aliases = saved.aliases,
        .diff = saved.diff,
        .worktrees = saved.worktrees,
        .settings = saved.settings,
    };
}

/// The git the settings name, and its version as `git --version` prints it. It decides nothing
/// of it: whether it is new enough is the app core's
/// (docs/adr/0162-gitdesk-names-the-oldest-git-it-runs-with-and-checks-it-at-start.md).
pub fn readVersion(work: *Work) !t.GitVersion {
    try work.inGlobalConfig();
    const said = try work.run.line(&.{"--version"});
    const program = work.x.git.program;
    const version = git.parseVersion(said) orelse
        return work.run.fail("the version of the git at {s} can't be read: it says \"{s}\"", .{ program, said });
    return .{ .program = try work.arena.dupe(u8, program), .version = version };
}

/// The name and the email of git's global config; none if it has neither.
pub fn readIdentity(work: *Work) !t.MaybeIdentity {
    try work.inGlobalConfig();
    const name = try configValue(work, "user.name");
    const email = try configValue(work, "user.email");
    if (name.len == 0 and email.len == 0) return .{};
    return .{ .identity = .{ .name = name, .email = email } };
}

/// A value of git's global config, empty if it is not set: `git config --get` says so with exit code 1.
fn configValue(work: *Work, key: []const u8) ![]const u8 {
    const args = [_][]const u8{ "config", "--global", "--get", key };
    const output = try work.run.exec(&args);
    return switch (output.code) {
        0 => std.mem.trimEnd(u8, output.stdout, "\r\n"),
        1 => "",
        else => work.run.failed(&args, output),
    };
}

/// Writes a value of git's global config.
pub fn setGlobalConfig(work: *Work, value: t.ConfigValue) !void {
    try work.inGlobalConfig();
    const key = switch (value.key) {
        .userName => "user.name",
        .userEmail => "user.email",
    };
    _ = try work.run.out(&.{ "config", "--global", key, value.value });
}

/// A fresh status of the repository whose working tree is `path`. A folder
/// that is not the top of a working tree has none.
pub fn readStatus(work: *Work, path: []const u8) !t.Status {
    try work.in(path);
    // What a run watching this working tree saw so far is in this read.
    work.x.watcher.reading(work.io, path);
    return status_of.snapshot(&work.run, work.x.nextVersion(), path, t.page_size);
}

/// The top of the working tree that holds the folder `path`.
pub fn topLevel(work: *Work, path: []const u8) !t.Path {
    // The folder may be inside the working tree: git looks above it.
    var look = work.run.in(path);
    const top = look.line(&.{ "rev-parse", "--show-toplevel" }) catch |e| {
        work.run.cause = look.cause;
        return e;
    };
    return .{ .path = top };
}

/// Makes the folder `path` a repository; the top of its working tree as git names it.
pub fn initialize(work: *Work, path: []const u8) !t.Path {
    const cwd = Io.Dir.cwd();
    const dot_git = try std.fs.path.join(work.arena, &.{ path, ".git" });
    if (cwd.access(work.io, dot_git, .{})) |_| {
        return work.run.fail("{s} already holds a repository", .{path});
    } else |_| {}
    cwd.createDirPath(work.io, path) catch |e|
        return work.run.fail("the folder {s} can't be created: {t}", .{ path, e });
    try work.in(path);
    _ = try work.run.out(&.{ "init", "--quiet" });
    return .{ .path = try work.run.line(&.{ "rev-parse", "--show-toplevel" }) };
}
