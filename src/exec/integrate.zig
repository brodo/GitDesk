//! The executors that bring commits from one place to another: a merge, a
//! squash merge or a rebase of the current branch with another, picking
//! commits onto a branch, and setting the current branch back to a commit.
//! Each runs in the working tree of the call's subject. A merge, a rebase or
//! a cherry-pick that stops at a conflict fails with what git said and leaves
//! the operation waiting, for `Git.Continue` or `Git.Abort`; what the status
//! says after it is the app core's to read
//! (docs/adr/0071-the-status-names-why-files-are-conflicted.md). A name is
//! given to git after `--end-of-options`, so none is read as an option.

const std = @import("std");
const executors = @import("executors.zig");
const branches = @import("branches.zig");
const Work = executors.Work;
const t = executors.t;

/// Brings the branch `request.branch` into the current one, by
/// `request.strategy`:
/// - `merge`: a fast-forward where the current branch has no commit of its
///   own, else a merge commit with git's message;
/// - `squash`: one new commit with the changes of the branch's commits, and
///   git's message that lists them; nothing is committed when it brings no
///   change. A squash that conflicts leaves conflicted files and no operation
///   git continues;
/// - `rebase`: the commits of the current branch are written again on top
///   of the branch, as `rebase` does.
pub fn merge(work: *Work, request: t.MergeRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const branch = request.branch;
    switch (request.strategy) {
        .merge => _ = try r.out(&.{ "merge", "--no-edit", "--end-of-options", branch }),
        .squash => {
            _ = try r.out(&.{ "merge", "--squash", "--end-of-options", branch });
            // The index holds the squashed changes, and the message git wrote for them.
            if (try r.succeeds(&.{ "diff", "--cached", "--quiet" })) return;
            _ = try r.out(&.{ "commit", "--quiet", "--no-edit" });
        },
        .rebase => try rebase(work, branch),
    }
}

/// Writes the commits of the current branch that `branch` lacks again on top
/// of it. Changes of the working tree make git refuse, and nothing changes.
pub fn rebase(work: *Work, branch: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "rebase", "--end-of-options", branch });
}

/// Checks out the branch `request.branch` if it is not the current one, and
/// picks the commits `request.shas` onto it, in the order given, each as a
/// new commit with the message of the commit picked.
pub fn cherryPick(work: *Work, request: t.CherryPickRequest) !void {
    try work.inSubject();
    const r = &work.run;
    if (request.shas.len == 0) return r.fail("no commit to pick is named", .{});
    const current = try branches.currentBranch(work);
    if (current == null or !std.mem.eql(u8, current.?, request.branch)) {
        _ = try r.out(&.{ "switch", "--quiet", "--end-of-options", request.branch });
    }
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ "cherry-pick", "--end-of-options" });
    try args.appendSlice(work.arena, request.shas);
    _ = try r.out(args.items);
}

/// Sets the current branch and the index back to the commit `sha`: what the
/// commits after it changed is in the working tree, as changes not added.
pub fn resetMixed(work: *Work, sha: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "reset", "--quiet", "--mixed", "--end-of-options", sha, "--" });
}
