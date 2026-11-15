//! The executors that talk to a remote: fetch, pull and push. They report
//! the progress git prints and stop when their call is cancelled. A push
//! the remote refuses fails as `Git.PushRejected`; what the status says
//! after a failure is the app core's to read.

const std = @import("std");
const executors = @import("executors.zig");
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
    try args.appendSlice(work.arena, &.{ remote, request.branch });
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
