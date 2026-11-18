//! The executors that talk to a remote: clone, fetch, pull and push, and the
//! ones of the repository settings: the URL of `origin`, set or removed, what the settings start
//! with, and the repository's own name and email. Those that talk to it report the
//! progress git prints and stop when their call is cancelled. A push the
//! remote refuses fails as `Git.PushRejected`; what the status says after a
//! failure is the app core's to read.

const std = @import("std");
const Io = std.Io;
const executors = @import("executors.zig");
const branches = @import("branches.zig");
const Work = executors.Work;
const t = executors.t;

pub const Error = error{
    /// The remote refused the push.
    Rejected,
};

/// The remote of `branch`: the one its upstream is on, else `origin`, else the first there is.
fn remoteOf(work: *Work, branch: []const u8) ![]const u8 {
    const r = &work.run;
    const configured = try r.exec(&.{
        "config", "--get", try work.arena.print("branch.{s}.remote", .{branch}),
    });
    const of_branch = std.mem.trim(u8, configured.stdout, " \r\n");
    if (configured.code == 0 and of_branch.len != 0 and !std.mem.eql(u8, of_branch, ".")) return of_branch;
    var first: ?[]const u8 = null;
    var names = std.mem.tokenizeAny(u8, try r.out(&.{"remote"}), "\r\n");
    while (names.next()) |name| {
        if (std.mem.eql(u8, name, "origin")) return name;
        if (first == null) first = name;
    }
    return first orelse r.fail("the repository has no remote", .{});
}

/// Clones `request.source` into the folder `request.path`, absolute, which
/// must be missing or empty; git makes it, and the folders on the way to it
/// are made first. A clone that fails leaves the folder as it was: git deletes
/// what it made, and a clone that is cancelled is killed, so the folder is
/// deleted here, or emptied if it was there before.
pub fn clone(work: *Work, request: t.CloneRequest) !void {
    const path = request.path;
    if (!std.fs.path.isAbsolute(path)) return work.run.fail("{s} is not an absolute path", .{path});
    const parent = std.fs.path.dirname(path) orelse return work.run.fail("{s} has no folder around it", .{path});
    const cwd = Io.Dir.cwd();
    cwd.createDirPath(work.io, parent) catch |e|
        return work.run.fail("the folder {s} can't be created: {t}", .{ parent, e });
    const before = try folderOf(work.io, path);
    // The folder around the clone, with the environment of the repository it becomes.
    work.run = work.run.confined(parent, try work.x.environments.of(work.io, path));
    work.watch();
    _ = work.run.out(&.{ "clone", "--progress", "--", request.source, path }) catch |e| {
        if (e == error.Canceled and before != .full) {
            cwd.deleteTree(work.io, path) catch {};
            if (before == .empty) cwd.createDirPath(work.io, path) catch {};
        }
        return e;
    };
}

/// What a folder holds.
const Folder = enum { missing, empty, full };

fn folderOf(io: Io, path: []const u8) !Folder {
    var dir = Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch |e| return switch (e) {
        error.FileNotFound => .missing,
        // A file, or a folder that can't be read: nothing of it is touched.
        else => .full,
    };
    defer dir.close(io);
    var entries = dir.iterate();
    return if (try entries.next(io) == null) .empty else .full;
}

/// Sets the URL of `origin` to `request.remoteUrl`, and adds `origin` if the
/// repository has no remote of that name. Without a URL nothing changes.
pub fn setRemote(work: *Work, request: t.RemoteSettings) !void {
    try work.inSubject();
    const url = request.remoteUrl orelse return;
    const r = &work.run;
    var names = std.mem.tokenizeAny(u8, try r.out(&.{"remote"}), "\r\n");
    const known = while (names.next()) |name| {
        if (std.mem.eql(u8, name, "origin")) break true;
    } else false;
    _ = try r.out(&.{ "remote", if (known) "set-url" else "add", "--", "origin", url });
}

/// Removes the remote `origin`, with the branches git keeps of it; a repository without one fails.
pub fn removeRemote(work: *Work) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "remote", "remove", "origin" });
}

/// What the repository settings start with: the URL of `origin`, what `.gitignore` at the top of
/// the working tree holds, and the name and email of the repository's own config
/// (docs/adr/0121-the-repository-settings-start-with-what-the-repository-has.md).
pub fn readSettings(work: *Work) !t.RepositorySettings {
    try work.inSubject();
    const url = try configValue(work, &.{ "config", "--get", "remote.origin.url" });
    const name = try configValue(work, &.{ "config", "--local", "--get", "user.name" });
    const email = try configValue(work, &.{ "config", "--local", "--get", "user.email" });
    const path = try std.fs.path.join(work.arena, &.{ work.repository.?, ".gitignore" });
    const limit: Io.Limit = .limited(16 * 1024 * 1024);
    const ignored = Io.Dir.cwd().readFileAlloc(work.io, path, work.arena, limit) catch |e| switch (e) {
        error.FileNotFound => "",
        else => return work.run.fail(".gitignore can't be read: {t}", .{e}),
    };
    return .{
        .remoteUrl = url,
        .ignored = ignored,
        .identity = if (name == null and email == null) null else .{ .name = name orelse "", .email = email orelse "" },
    };
}

/// A value git's config holds, read with `args`; null where it is not set, which git says with
/// exit code 1.
fn configValue(work: *Work, args: []const []const u8) !?[]const u8 {
    const output = try work.run.exec(args);
    return switch (output.code) {
        0 => std.mem.trimEnd(u8, output.stdout, "\r\n"),
        1 => null,
        else => work.run.failed(args, output),
    };
}

/// Sets the name and email of the repository's own config, or unsets both for none, so that git's
/// global config names the author.
pub fn setLocalConfig(work: *Work, request: t.LocalConfig) !void {
    try work.inSubject();
    const r = &work.run;
    if (request.identity) |who| {
        _ = try r.out(&.{ "config", "--local", "user.name", who.name });
        _ = try r.out(&.{ "config", "--local", "user.email", who.email });
        return;
    }
    // git says a key that is not set with exit code 5.
    for ([_][]const u8{ "user.name", "user.email" }) |key| {
        const args = [_][]const u8{ "config", "--local", "--unset-all", key };
        const output = try r.exec(&args);
        if (output.code != 0 and output.code != 5) return r.failed(&args, output);
    }
}

/// Fetches the remote of `request.branch`.
pub fn fetch(work: *Work, request: t.Branch) !void {
    try work.inSubject();
    work.watch();
    const remote = try remoteOf(work, request.branch);
    _ = try work.run.out(&.{ "fetch", "--progress", "--prune", remote });
}

/// Pulls the upstream of the current branch: a rebase if git's config asks for one, else a merge.
pub fn pull(work: *Work, request: t.Branch) !void {
    try work.inSubject();
    work.watch();
    const r = &work.run;
    const remote = try remoteOf(work, request.branch);
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ "pull", "--progress", "--no-edit" });
    // Without a setting, git refuses to pull branches that have diverged.
    if (!try r.succeeds(&.{ "config", "--get", "pull.rebase" })) try args.append(work.arena, "--no-rebase");
    try args.append(work.arena, remote);
    _ = try r.out(args.items);
}

/// Pushes `request.branch` and the tags of its commits to its remote.
pub fn push(work: *Work, request: t.PushRequest) !void {
    try work.inSubject();
    work.watch();
    const r = &work.run;
    const remote = try remoteOf(work, request.branch);
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ "push", "--porcelain", "--progress", "--follow-tags" });
    switch (request.kind) {
        .plain => {},
        .force => try args.append(work.arena, "--force-with-lease"),
        .publish => try args.append(work.arena, "--set-upstream"),
    }
    try args.appendSlice(work.arena, &.{ remote, try branches.refOf(work, request.branch) });
    const output = try r.exec(args.items);
    if (output.code == 0) return;
    const failure = r.failed(args.items, output);
    if (failure == error.GitFailed and rejected(output.stdout)) return error.Rejected;
    return failure;
}

/// Whether the output of `git push --porcelain` holds a ref the remote
/// refused: a line that starts with `!` and a tab.
pub fn rejected(porcelain: []const u8) bool {
    var lines = std.mem.tokenizeAny(u8, porcelain, "\r\n");
    while (lines.next()) |line| if (std.mem.startsWith(u8, line, "!\t")) return true;
    return false;
}

test "a push the remote refused has a line that says so" {
    const expect = std.testing.expect;
    try expect(rejected("To /tmp/origin\n!\trefs/heads/main:refs/heads/main\t[rejected] (fetch first)\nDone\n"));
    try expect(!rejected("To /tmp/origin\n*\trefs/heads/main:refs/heads/main\t[new branch]\nDone\n"));
    try expect(!rejected(""));
}
