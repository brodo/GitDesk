//! The executors that talk to a remote: fetch, pull and push. They report
//! the progress git prints and stop when their request is cancelled. A pull
//! that ends in conflicts and a push the remote refuses fail with the
//! status they leave behind.

const std = @import("std");
const executors = @import("executors.zig");
const Work = executors.Work;
const t = executors.t;

pub const Error = error{
    /// The pull stopped at conflicts; the work's `failure_status` holds the status.
    Conflict,
    /// The remote refused the push; the work's `failure_status` holds the status.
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

pub fn fetch(work: *Work, request: t.Branch) !t.StatusResult {
    try work.enterSubject();
    work.watch();
    const remote = try remoteOf(work, request.branch);
    _ = try work.run.out(&.{ "fetch", "--progress", "--prune", remote });
    return .{ .status = try work.freshStatus() };
}

/// Pulls the upstream of the current branch: a rebase if git's config asks for one, else a merge.
pub fn pull(work: *Work, request: t.Branch) !t.StatusResult {
    try work.enterSubject();
    work.watch();
    const r = &work.run;
    const remote = try remoteOf(work, request.branch);
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ "pull", "--progress", "--no-edit" });
    // Without a setting, git refuses to pull branches that have diverged.
    if (!try r.succeeds(&.{ "config", "--get", "pull.rebase" })) try args.append(work.arena, "--no-rebase");
    try args.append(work.arena, remote);
    const output = try r.exec(args.items);
    if (output.code != 0) {
        const failure = r.failed(args.items, output);
        if (failure != error.GitFailed) return failure;
        const cause = r.cause;
        const status = try work.freshStatus();
        r.cause = cause;
        if (status.conflicts.len == 0) return failure;
        work.failure_status = status;
        return error.Conflict;
    }
    return .{ .status = try work.freshStatus() };
}

pub const PushKind = enum { plain, force, publish };

/// Pushes `request.branch` and the tags of its commits to its remote.
pub fn push(work: *Work, request: t.Branch, kind: PushKind) !t.StatusResult {
    try work.enterSubject();
    work.watch();
    const r = &work.run;
    const remote = try remoteOf(work, request.branch);
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ "push", "--porcelain", "--progress", "--follow-tags" });
    switch (kind) {
        .plain => {},
        .force => try args.append(work.arena, "--force-with-lease"),
        .publish => try args.append(work.arena, "--set-upstream"),
    }
    try args.appendSlice(work.arena, &.{ remote, request.branch });
    const output = try r.exec(args.items);
    if (output.code != 0) {
        const failure = r.failed(args.items, output);
        if (failure != error.GitFailed or !rejected(output.stdout)) return failure;
        const cause = r.cause;
        const status = try work.freshStatus();
        r.cause = cause;
        work.failure_status = status;
        return error.Rejected;
    }
    return .{ .status = try work.freshStatus() };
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
