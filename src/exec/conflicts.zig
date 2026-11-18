//! The executors of commands that can stop at a conflict and of what
//! follows one: a revert, restoring the stash, resolving a conflicted file,
//! and continuing or giving up what waits
//! (docs/adr/0071-the-status-names-why-files-are-conflicted.md). Each runs
//! in the working tree of the call's subject. A command that stops at a
//! conflict fails with what git said; what the status says after it is the
//! app core's to read.

const std = @import("std");
const executors = @import("executors.zig");
const status = @import("status.zig");
const git = @import("git.zig");
const Work = executors.Work;
const t = executors.t;

/// Paths are taken as they are, not as patterns.
const literal = "--literal-pathspecs";

/// Makes a commit that undoes the commit `sha`, with git's message for it.
pub fn revert(work: *Work, sha: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "revert", "--no-edit", "--end-of-options", sha });
}

/// Brings the newest stash back into the working tree and drops it. If it
/// conflicts, git keeps it.
pub fn stashPop(work: *Work) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "stash", "pop", "--quiet" });
}

/// Takes one side of the conflicted file `request.path` and adds it, or
/// makes its conflict again.
pub fn resolveFile(work: *Work, request: t.ResolveConflictRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const path = request.path;
    switch (request.choice) {
        .ours, .theirs => {
            const side = if (request.choice == .ours) "--ours" else "--theirs";
            _ = try r.out(&.{ literal, "checkout", "--quiet", side, "--", path });
            _ = try r.out(&.{ literal, "add", "--", path });
        },
        .undo => _ = try r.out(&.{ literal, "checkout", "--quiet", "-m", "--", path }),
    }
}

/// The command of git that continues or gives up what waits; a squash merge has none.
fn command(waiting: status.Waiting) ?[]const u8 {
    return switch (waiting) {
        .merge => "merge",
        .rebase_merge, .rebase_apply => "rebase",
        .am => "am",
        .cherry_pick, .picks_left => "cherry-pick",
        .revert, .reverts_left => "revert",
        .squash_merge => null,
    };
}

/// Continues the merge, rebase, cherry-pick or revert that waits, or commits
/// the squash merge that waits with git's message for it. A commit whose
/// resolution leaves nothing to commit is skipped, and what is left of the
/// operation goes on (docs/adr/0092-continuing-with-nothing-to-commit-skips-the-commit.md).
pub fn continueWaiting(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    const waiting = try status.waiting(r) orelse return r.fail("nothing waits to be continued", .{});
    switch (waiting) {
        // A rebase by the sequencer drops a commit that a resolution left empty itself; a merge
        // commit may bring nothing; commits left after one committed by hand have none stopped.
        .merge, .rebase_merge, .picks_left, .reverts_left => {},
        .rebase_apply, .am, .cherry_pick, .revert => if (try nothingToCommit(r)) {
            _ = try r.out(&.{ command(waiting).?, "--skip" });
            return;
        },
        .squash_merge => {
            // Without a change, the squash brought nothing: a reset of the index, which equals
            // the last commit, ends it and removes git's message of it.
            if (try nothingToCommit(r)) {
                _ = try r.out(&.{ "reset", "--quiet" });
            } else {
                _ = try r.out(&.{ "commit", "--quiet", "--no-edit" });
            }
            return;
        },
    }
    _ = try r.out(&.{ command(waiting).?, "--continue" });
}

/// Whether the index holds what the last commit has: no conflicted file and no change to commit.
fn nothingToCommit(r: *git.Run) !bool {
    return r.succeeds(&.{ "diff-index", "--cached", "--quiet", "HEAD", "--" });
}

/// Gives up the merge, rebase, cherry-pick or revert that waits; without one,
/// a squash merge that waits, or the conflicts a command left, with the index
/// and the files it changed.
pub fn abortWaiting(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    const waiting = try status.waiting(r);
    if (waiting) |kind| if (command(kind)) |name| {
        _ = try r.out(&.{ name, "--abort" });
        return;
    };
    if (waiting == null) {
        const unmerged = try r.out(&.{ "ls-files", "--unmerged", "-z" });
        if (unmerged.len == 0) return r.fail("nothing is in progress", .{});
    }
    _ = try r.out(&.{ "reset", "--quiet", "--merge" });
}
