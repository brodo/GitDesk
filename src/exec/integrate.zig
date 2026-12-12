//! The executors that bring commits from one place to another: a merge, a
//! squash merge or a rebase of the current branch with another, picking
//! commits onto a branch, and setting the current branch back to a commit.
//! Each runs in the working tree of the call's subject. A merge, a rebase or
//! a cherry-pick that stops at a conflict fails with what git said and leaves
//! the operation waiting, for `Git.Continue` or `Git.Abort`; what the status
//! says after it is the app core's to read
//! (docs/adr/index.md#0071). A name is
//! given to git after `--end-of-options`, so none is read as an option.

const std = @import("std");
const shared = @import("shared.zig");
const branches = @import("branches.zig");
const conflicts = @import("conflicts.zig");
const stash = @import("stash.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// Brings the branch `request.branch` into the current one, by
/// `request.strategy`:
/// - `merge`: a fast-forward where the current branch has no commit of its
///   own, else a merge commit with git's message;
/// - `squash`: one new commit with the changes of the branch's commits, and
///   git's message that lists them; nothing is committed when it brings no
///   change, and git's message is removed. A branch the current one has leaves
///   the index as it is. A squash that conflicts waits for
///   its commit as a merge, with git's message kept for it
///   (docs/adr/index.md#0100);
/// - `rebase`: the commits of the current branch are written again on top
///   of the branch, as `rebase` does.
pub fn merge(work: *Work, request: t.MergeRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const branch = try branches.refOf(work, request.branch);
    switch (request.strategy) {
        .merge => _ = try r.out(&.{ "merge", "--no-edit", "--end-of-options", branch }),
        .squash => {
            _ = try r.out(&.{ "merge", "--squash", "--end-of-options", branch });
            // A branch the current one has brings nothing, and git writes no message for it: what
            // the index holds then is the user's, and stays.
            if (try r.succeeds(&.{ "merge-base", "--is-ancestor", branch, "HEAD" })) return;
            // The index holds the squashed changes, and `SQUASH_MSG` the message git wrote for them.
            try conflicts.commitSquash(r);
        },
        .rebase => try rebase(work, request.branch),
    }
}

/// Writes the commits of the current branch that `branch` lacks again on top
/// of it. Changes of the working tree make git refuse, and nothing changes.
pub fn rebase(work: *Work, branch: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "rebase", "--end-of-options", try branches.refOf(work, branch) });
}

/// Checks out the branch `request.branch` if it is not the current one, and
/// picks the commits `request.shas` onto it, oldest first in the order of
/// the history, whatever order the request names them in, each as a new
/// commit with the message of the commit picked
/// (docs/adr/index.md#0091). Where git refuses the picks over changes in their way, and nothing
/// was picked, it ends with them (`picked`).
pub fn cherryPick(work: *Work, request: t.CherryPickRequest) !t.PickEnd {
    try work.inSubject();
    const r = &work.run;
    if (request.shas.len == 0) return r.fail("no commit to pick is named", .{});
    const picks = try oldestFirst(work, request.shas);
    const current = try stash.currentBranch(r);
    if (current == null or !std.mem.eql(u8, current.?, request.branch)) {
        _ = try r.out(&.{ "switch", "--quiet", "--end-of-options", request.branch });
    }
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ "cherry-pick", "--end-of-options" });
    try args.appendSlice(work.arena, picks);
    return picked(work, args.items, picks);
}

/// Makes a commit that undoes the commit `sha`, with git's message for it. Where git refuses it
/// over changes in its way, it ends with them (`picked`).
pub fn revert(work: *Work, sha: []const u8) !t.PickEnd {
    try work.inSubject();
    return picked(work, &.{ "revert", "--no-edit", "--end-of-options", sha }, &.{sha});
}

/// Runs `args`, `git revert` or `git cherry-pick` of the commits `shas`. One git refused, where HEAD
/// did not move and changes of the working tree are in the way of the commits
/// (`branches.inTheWayOfPicks`), ends with them, and the list of the commits left that git keeps
/// for picks of several is forgotten, as nothing was picked; any other failure is git's, with its
/// words, and so is one where the index is locked, which git refuses for before it looks at the
/// changes (`test/exec_test.zig`, "a revert git refuses over changes in its way ends with them").
fn picked(work: *Work, args: []const []const u8, shas: []const []const u8) !t.PickEnd {
    const r = &work.run;
    const before = try r.exec(&.{ "rev-parse", "--verify", "--quiet", "HEAD" });
    const ran = try r.exec(args);
    if (ran.code == 0) return .{};
    const after = try r.exec(&.{ "rev-parse", "--verify", "--quiet", "HEAD" });
    if (!std.mem.eql(u8, before.stdout, after.stdout) or work.indexLocked()) return r.failed(args, ran);
    const in_the_way = try branches.inTheWayOfPicks(work, shas);
    if (in_the_way.len == 0) return r.failed(args, ran);
    _ = try r.out(&.{ args[0], "--quit" });
    return .{ .inTheWay = in_the_way };
}

/// The commits `shas`, by their full shas, each once, in the order of the
/// history: a commit after those it descends from. It fails for a name that
/// is no commit.
fn oldestFirst(work: *Work, shas: []const []const u8) ![]const []const u8 {
    const r = &work.run;
    const a = work.arena;
    const named_args: []const []const u8 = &.{ "rev-list", "--no-walk=unsorted", "--end-of-options" };
    const full = try lines(a, try r.out(try std.mem.concat(a, []const u8, &.{ named_args, shas })));
    if (full.len < 2) return full;

    // The walk goes back to the newest commit they all descend from, and no further; commits
    // with none in common are walked to their first commits.
    const common_args: []const []const u8 = &.{ "merge-base", "--octopus", "--end-of-options" };
    const base_args = try std.mem.concat(a, []const u8, &.{ common_args, full });
    const base = try r.exec(base_args);
    if (base.code > 1) return r.failed(base_args, base);
    const common = std.mem.trim(u8, base.stdout, " \r\n");
    const bound: []const []const u8 = if (common.len != 0) &.{try a.print("^{s}^@", .{common})} else &.{};
    const walk_args: []const []const u8 = &.{ "rev-list", "--topo-order", "--reverse", "--end-of-options" };
    const history = try lines(a, try r.out(try std.mem.concat(a, []const u8, &.{ walk_args, full, bound })));

    var wanted: std.StringHashMapUnmanaged(void) = .empty;
    for (full) |sha| try wanted.put(a, sha, {});
    var ordered: std.ArrayList([]const u8) = .empty;
    for (history) |sha| if (wanted.remove(sha)) try ordered.append(a, sha);
    return ordered.items;
}

/// The lines of `text` that are not empty, without their ends.
fn lines(a: std.mem.Allocator, text: []const u8) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var it = std.mem.tokenizeAny(u8, text, "\r\n");
    while (it.next()) |line| try list.append(a, line);
    return list.items;
}

/// Sets the current branch and the index back to the commit `sha`: what the
/// commits after it changed is in the working tree, as changes not added.
pub fn resetMixed(work: *Work, sha: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "reset", "--quiet", "--mixed", "--end-of-options", sha, "--" });
}

/// Sets HEAD, and the branch it is on, back or forth to the commit `sha`, an entry of the reflog:
/// the files the two commits differ in take `sha`'s content, and the changes of the working tree
/// stay. Where a changed file differs between them, git refuses, and nothing moves.
pub fn resetKeep(work: *Work, sha: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "reset", "--quiet", "--keep", "--end-of-options", sha, "--" });
}
