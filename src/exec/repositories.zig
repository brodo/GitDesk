//! The executors of the app's state and its repositories: the saved state
//! (store.zig), git's version, the identity in git's global config, the
//! status of a repository, where the top of a working tree is, and a new
//! repository.

const std = @import("std");
const Io = std.Io;
const shared = @import("shared.zig");
const disk = @import("disk.zig");
const status_of = @import("status.zig");
const git = @import("git.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// The state of the last session.
pub fn readState(work: *Work) !t.SavedState {
    const saved = try work.x.store.read(work.arena, work.io);
    return .{
        .welcomeCompleted = saved.welcomeCompleted,
        .repositories = saved.repositories,
        .windows = saved.windowsToOpen(),
        .aliases = saved.aliases,
        .diff = saved.diff,
        .worktrees = saved.worktrees,
        .settings = saved.settings,
        .tagsToPush = saved.tagsToPush,
    };
}

/// The git the settings name, and its version as `git --version` prints it. It decides nothing
/// of it: whether it is new enough is the app core's
/// (docs/adr/index.md#0162).
pub fn readVersion(work: *Work) !t.GitVersion {
    try work.inGlobalConfig();
    const said = try work.run.line(&.{"--version"});
    const program = work.x.git.program;
    const version = git.parseVersion(said) orelse
        return work.run.fail("the version of the git at {s} can't be read: it says \"{s}\"", .{ program, said });
    return .{ .program = try work.arena.dupe(u8, program), .version = version };
}

/// The name and the email of git's global config, none if it has neither, and the branch a new
/// repository starts on, if it names one.
pub fn readIdentity(work: *Work) !t.MaybeIdentity {
    try work.inGlobalConfig();
    const name = try configValue(work, "user.name");
    const email = try configValue(work, "user.email");
    const branch = try configValue(work, "init.defaultBranch");
    return .{
        .identity = if (name.len == 0 and email.len == 0) null else .{ .name = name, .email = email },
        .defaultBranch = if (branch.len == 0) null else branch,
    };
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
        .initDefaultBranch => "init.defaultBranch",
    };
    _ = try work.run.out(&.{ "config", "--global", key, value.value });
}

/// A fresh status of the working tree `read.worktree`. A folder that is not the top of a working
/// tree has none. The folder of `read.repository`, as git names it, is named as the list names it
/// (docs/adr/0244-the-main-worktree-is-named-as-the-list-names-it.md).
pub fn readStatus(work: *Work, read: t.StatusRead) !t.Status {
    const path = read.worktree;
    try work.in(path);
    // What a run watching this working tree saw so far is in this read.
    work.watcher.reading(work.io, path);
    const listed: status_of.Named = .{ .git = try realPath(work, read.repository), .named = read.repository };
    return status_of.snapshot(&work.run, work.x.nextVersion(), path, listed, t.page_size, read.tags, read.counted);
}

/// `path` without the links on the way to it, as git names a folder; null where it can't be
/// resolved, as where it is gone.
fn realPath(work: *Work, path: []const u8) std.mem.Allocator.Error!?[]const u8 {
    if (!std.fs.path.isAbsolute(path)) return null;
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const len = Io.Dir.realPathFileAbsolute(work.io, path, &buffer) catch return null;
    return try work.arena.dupe(u8, buffer[0..len]);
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

/// Makes the folder `path` a repository, on the branch `init.defaultBranch` of the global config
/// names, else on `t.new_repository_branch`; the top of its working tree as git names it.
pub fn initialize(work: *Work, path: []const u8) !t.Path {
    const cwd = Io.Dir.cwd();
    const dot_git = try std.fs.path.join(work.arena, &.{ path, ".git" });
    if (cwd.access(work.io, dot_git, .{})) |_| {
        return work.run.fail("{s} already holds a repository", .{path});
    } else |_| {}
    try work.inGlobalConfig();
    const configured = try configValue(work, "init.defaultBranch");
    const branch = if (configured.len == 0) t.new_repository_branch else configured;
    cwd.createDirPath(work.io, path) catch |e| {
        const why = disk.why(e, .make) orelse return e;
        return work.run.fail("the folder {s} can't be created, as {s}", .{ path, why });
    };
    try work.in(path);
    const setting = try std.mem.concat(work.arena, u8, &.{ "init.defaultBranch=", branch });
    _ = try work.run.out(&.{ "-c", setting, "init", "--quiet" });
    return .{ .path = try work.run.line(&.{ "rev-parse", "--show-toplevel" }) };
}
