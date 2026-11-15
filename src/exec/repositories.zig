//! The executors of the app's state and its repositories: what is loaded
//! at the start, the identity in git's config, and the repositories GitDesk
//! knows (store.zig).

const std = @import("std");
const Io = std.Io;
const executors = @import("executors.zig");
const store = @import("store.zig");
const Work = executors.Work;
const t = executors.t;

/// The state of the last session, the identity of git's config and the
/// status of the repository that was current. A repository that is gone
/// stays in the list; the first one that still opens is the current one.
pub fn loadAppState(work: *Work) !t.AppState {
    const saved = try work.x.store.read(work.arena, work.io);
    const identity = try readIdentity(work);

    var current: ?[]const u8 = null;
    var status: ?t.Status = null;
    const candidates = try std.mem.concat(work.arena, []const u8, &.{
        if (saved.current) |last| &.{last} else &.{},
        saved.repositories,
    });
    for (candidates) |path| {
        defer work.leave();
        status = work.open(path) catch |e| switch (e) {
            error.GitFailed => continue,
            else => |other| return other,
        };
        current = path;
        break;
    }
    return .{
        .welcomeCompleted = saved.welcomeCompleted,
        .repositories = saved.repositories,
        .current = current,
        .status = status,
        .identity = identity,
        .aliases = saved.aliases,
    };
}

/// The name and the email of git's global config; null if it has neither.
fn readIdentity(work: *Work) !?t.Identity {
    try work.enterGlobalConfig();
    defer work.leave();
    const name = try configValue(work, "user.name");
    const email = try configValue(work, "user.email");
    if (name.len == 0 and email.len == 0) return null;
    return .{ .name = name, .email = email };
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

/// Writes the name and the email to git's global config.
pub fn saveIdentity(work: *Work, identity: t.Identity) !void {
    try work.enterGlobalConfig();
    defer work.leave();
    if (identity.name.len != 0) _ = try work.run.out(&.{ "config", "--global", "user.name", identity.name });
    if (identity.email.len != 0) _ = try work.run.out(&.{ "config", "--global", "user.email", identity.email });
}

pub fn completeWelcome(work: *Work, identity: t.Identity) !void {
    try saveIdentity(work, identity);
    try work.x.store.update(work.io, store.welcomed, .{});
}

/// Registers the working tree that holds the folder `request.path`.
pub fn addLocal(work: *Work, request: t.Path) !t.RepositoryResult {
    // The folder may be inside the working tree: git says where its top is.
    var look = work.run.in(request.path);
    const top = look.line(&.{ "rev-parse", "--show-toplevel" }) catch |e| {
        work.run.cause = look.cause;
        return e;
    };
    return opened(work, top);
}

/// Makes the folder `request.path` a repository, with a first commit if it gets a README.
pub fn create(work: *Work, request: t.CreateRepositoryRequest) !t.RepositoryResult {
    const cwd = Io.Dir.cwd();
    const dot_git = try std.fs.path.join(work.arena, &.{ request.path, ".git" });
    if (cwd.access(work.io, dot_git, .{})) |_| {
        return work.run.fail("{s} already holds a repository", .{request.path});
    } else |_| {}
    cwd.createDirPath(work.io, request.path) catch |e|
        return work.run.fail("the folder {s} can't be created: {t}", .{ request.path, e });

    // Nothing else knows the repository before it exists, so this needs no turn.
    var first = work.run.confined(request.path, (try work.x.queues.environ(work.io, request.path)).?);
    const top = initialize(&first) catch |e| {
        work.run.cause = first.cause;
        return e;
    };

    try work.enter(top);
    if (request.readme) {
        const name = std.fs.path.basename(top);
        const text = if (request.description.len != 0)
            try work.arena.print("# {s}\n\n{s}\n", .{ name, request.description })
        else
            try work.arena.print("# {s}\n", .{name});
        const readme = try std.fs.path.join(work.arena, &.{ top, "README.md" });
        cwd.writeFile(work.io, .{ .sub_path = readme, .data = text }) catch |e|
            return work.run.fail("README.md can't be written: {t}", .{e});
        _ = try work.run.out(&.{ "add", "--", "README.md" });
        _ = try work.run.out(&.{ "commit", "--quiet", "-m", "Initial commit" });
    }
    const status = try work.freshStatus();
    try work.x.store.update(work.io, store.open, .{top});
    return .{ .status = status, .repository = top };
}

/// `git init` in the folder of `r`; the top of the working tree as git names it.
fn initialize(r: *executors.git.Run) ![]const u8 {
    _ = try r.out(&.{ "init", "--quiet" });
    return r.line(&.{ "rev-parse", "--show-toplevel" });
}

pub fn switchTo(work: *Work, request: t.Repository) !t.RepositoryResult {
    return opened(work, request.repository);
}

/// The repository at `path` is one GitDesk knows, and the current one.
fn opened(work: *Work, path: []const u8) !t.RepositoryResult {
    const status = try work.open(path);
    try work.x.store.update(work.io, store.open, .{path});
    return .{ .status = status, .repository = path };
}

/// Forgets a repository. The status is the one of the repository that is current afterwards.
pub fn remove(work: *Work, request: t.RemoveRepositoryRequest) !t.MaybeStatus {
    if (request.moveToTrash) return work.run.fail("moving a repository to the trash is not implemented", .{});
    const status = if (request.current) |next| try work.open(next) else null;
    try work.x.store.update(work.io, store.forget, .{ request.repository, request.current });
    return .{ .status = status };
}

pub fn setAlias(work: *Work, alias: t.RepositoryAlias) !t.StatusResult {
    try work.enterSubject();
    try work.x.store.update(work.io, store.rename, .{alias});
    return .{ .status = try work.freshStatus() };
}

pub fn saveDiffSettings(work: *Work, settings: t.DiffSettings) !t.StatusResult {
    try work.enterSubject();
    try work.x.store.update(work.io, store.showDiffs, .{settings});
    return .{ .status = try work.freshStatus() };
}
