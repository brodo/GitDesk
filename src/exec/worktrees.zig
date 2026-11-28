//! The executors of worktrees: adding one that checks out a branch, and
//! removing one. Each runs in the working tree of the call's subject, which
//! may be the main one or a linked one, and fails with what git said: a
//! folder that isn't empty, a branch that is checked out elsewhere or not
//! there, a folder that is no worktree of the repository. A path and a name
//! are given to git after `--`, so none is read as an option.

const std = @import("std");
const shared = @import("shared.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// Makes a worktree in the folder `request.path`, which git makes, with the
/// branch `request.branch` checked out. A branch only a remote has is made
/// here, tracking it, as git does.
pub fn add(work: *Work, request: t.AddWorktreeRequest) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "worktree", "add", "--quiet", "--", request.path, request.branch });
}

/// Removes the worktree whose folder is `request.worktree`, with any changes
/// in it, and the folder. The main worktree and the one the call is in are
/// not removed.
pub fn remove(work: *Work, request: t.Worktree) !void {
    try work.inSubject();
    const r = &work.run;
    const trim = std.mem.trimEnd;
    if (std.mem.eql(u8, trim(u8, request.worktree, "/"), trim(u8, work.repository.?, "/"))) {
        return r.fail("{s} is the worktree that is open, and is not removed", .{request.worktree});
    }
    _ = try r.out(&.{ "worktree", "remove", "--force", "--", request.worktree });
}
