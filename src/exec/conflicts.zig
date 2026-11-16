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

/// The command of git that continues or gives up `operation`.
fn command(operation: t.Operation) ?[]const u8 {
    return switch (operation) {
        .merge => "merge",
        .rebase => "rebase",
        .cherryPick => "cherry-pick",
        .revert => "revert",
        .conflictsLeft => null,
    };
}

/// Continues the merge, rebase, cherry-pick or revert that waits.
pub fn continueWaiting(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    const operation = try status.waiting(r) orelse return r.fail("nothing waits to be continued", .{});
    _ = try r.out(&.{ command(operation).?, "--continue" });
}

/// Gives up the merge, rebase, cherry-pick or revert that waits; without one,
/// the conflicts a command left, with the index and the files it changed.
pub fn abortWaiting(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    if (try status.waiting(r)) |operation| {
        _ = try r.out(&.{ command(operation).?, "--abort" });
        return;
    }
    const unmerged = try r.out(&.{ "ls-files", "--unmerged", "-z" });
    if (unmerged.len == 0) return r.fail("nothing is in progress", .{});
    _ = try r.out(&.{ "reset", "--quiet", "--merge" });
}
