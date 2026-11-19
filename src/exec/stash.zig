//! The executors of the stash: putting the changes of the working tree away,
//! and dropping what was put away. Each runs in the working tree of the call's
//! subject and fails with what git said. Restoring the stash can stop at a
//! conflict, and is one of the executors of conflicts.zig.

const std = @import("std");
const executors = @import("executors.zig");
const git = @import("git.zig");
const Work = executors.Work;
const t = executors.t;

/// Puts every change of the working tree on the stash, the files git doesn't
/// track too, and leaves the index and the working tree as the last commit has
/// them. Ignored files stay. Without a change there is nothing to put away,
/// and no stash is made. Conflicted files make it fail. It says whether it made
/// a stash: `refs/stash` names another commit after it than before, or is there
/// after and not before. A stash another git pushes between the two reads is not
/// told apart from its own
/// (docs/adr/0218-a-stash-push-says-whether-it-stashed-and-a-stash-is-restored-where-nothing-was-rewritten.md,
/// `test/exec_test.zig`, "a stash push with nothing to put away leaves refs/stash as it was, and one
/// that stashes moves it").
pub fn push(work: *Work) !t.Stashed {
    try work.inSubject();
    const before = try newest(&work.run);
    _ = try work.run.out(&.{ "stash", "push", "--quiet", "--include-untracked" });
    const after = try newest(&work.run) orelse return .{ .stashed = false };
    const was = before orelse return .{ .stashed = true };
    return .{ .stashed = !std.mem.eql(u8, was, after) };
}

/// The commit `refs/stash` names, without the end of its line; null where there is none.
fn newest(r: *git.Run) !?[]const u8 {
    const args: []const []const u8 = &.{ "rev-parse", "--verify", "--quiet", "refs/stash" };
    const read = try r.exec(args);
    if (read.code == 1) return null;
    if (read.code != 0) return r.failed(args, read);
    return std.mem.trim(u8, read.stdout, " \r\n");
}

/// Drops the newest stash; without one it fails.
pub fn drop(work: *Work) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "stash", "drop", "--quiet" });
}
