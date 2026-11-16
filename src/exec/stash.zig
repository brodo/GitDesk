//! The executors of the stash: putting the changes of the working tree away,
//! and dropping what was put away. Each runs in the working tree of the call's
//! subject and fails with what git said. Restoring the stash can stop at a
//! conflict, and is one of the executors of conflicts.zig.

const executors = @import("executors.zig");
const Work = executors.Work;

/// Puts every change of the working tree on the stash, the files git doesn't
/// track too, and leaves the index and the working tree as the last commit has
/// them. Ignored files stay. Without a change there is nothing to put away,
/// and no stash is made. Conflicted files make it fail.
pub fn push(work: *Work) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "stash", "push", "--quiet", "--include-untracked" });
}

/// Drops the newest stash; without one it fails.
pub fn drop(work: *Work) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "stash", "drop", "--quiet" });
}
