//! The executors of commands that can stop at a conflict and of what
//! follows one: a revert, restoring the stash, resolving a conflicted file,
//! continuing or giving up what waits, and skipping a patch that is not applied
//! (docs/adr/index.md#0071). Each runs
//! in the working tree of the call's subject. A command that stops at a
//! conflict fails with what git said; what the status says after it is the
//! app core's to read. A continue or a skip that goes past its step and stops at
//! the next one has not failed
//! (docs/adr/index.md#0187).

const std = @import("std");
const shared = @import("shared.zig");
const what_waits = @import("waiting.zig");
const stash = @import("stash.zig");
const stash_entries = @import("stash_entries.zig");
const git = @import("git.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

const literal = git.literal;

/// Makes a commit that undoes the commit `sha`, with git's message for it.
pub fn revert(work: *Work, sha: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "revert", "--no-edit", "--end-of-options", sha });
}

/// Brings the stash of the current branch back into the working tree and drops it, by its place
/// on git's stack; without one it fails and runs nothing
/// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
/// A pop that fails leaves the stash on git's stack. One that exits with 1 and says nothing on
/// stderr applied the stash with conflicts, and the stash is then dropped by its place, as GitHub
/// Desktop's `popStashEntry` drops it; the pop fails still, and the conflicts are left. One git
/// refused, or whose untracked files were in the way, says why on stderr, and the stash stays
/// (`test/exec_test.zig`, "git keeps a stash whose pop stops at a conflict, says so on stdout
/// alone, and drops it by place").
pub fn stashPop(work: *Work) !void {
    try work.inSubject();
    try popEntry(&work.run, try stash.ofCurrentBranch(&work.run));
}

/// Brings the stash `entry` back into the working tree and drops it, as `stashPop` does.
pub fn popEntry(r: *git.Run, entry: stash_entries.Entry) !void {
    const args: []const []const u8 = &.{ "stash", "pop", "--quiet", entry.place };
    const popped = try r.exec(args);
    if (popped.code == 0) return;
    if (popped.code != 1 or popped.stderr.len != 0) return r.failed(args, popped);
    _ = try r.out(&.{ "stash", "drop", "--quiet", entry.place });
    const failure = r.failed(args, popped);
    r.cause = popped_with_conflicts;
    return failure;
}

/// Why a pop that applied the stash with conflicts failed, once the stash is dropped.
const popped_with_conflicts = "The stash was restored with conflicts, and dropped.";

/// Takes one side of the conflicted file `request.path` and adds it, or
/// makes its conflict again. A side that deleted the file has no version of
/// it: taking that side removes the file, as git's resolution of a file
/// deleted by us or by them does.
pub fn resolveFile(work: *Work, request: t.ResolveConflictRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const path = request.path;
    switch (request.choice) {
        // The head side is git's ours, stage 2, and the incoming side git's theirs, stage 3
        // (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
        .head, .incoming => {
            const head = request.choice == .head;
            const stages = try stagesOf(r, path);
            if (stages.conflicted() and !stages.has(if (head) 2 else 3)) {
                _ = try r.out(&.{ literal, "rm", "--quiet", "--", path });
            } else {
                _ = try r.out(&.{ literal, "checkout", "--quiet", if (head) "--ours" else "--theirs", "--", path });
                _ = try r.out(&.{ literal, "add", "--", path });
            }
        },
        // The stages git holds of the resolved file are put back, whatever the kind of conflict;
        // where both sides have the file, it is written again with its markers. Where a side
        // deleted it, the file stays as the resolution left it
        // (docs/adr/index.md#0173).
        // Of a file git holds no conflict of, `--unresolve` succeeds, says nothing and changes
        // nothing; the stages read after it say so, and the undo fails with these words, as git
        // has none (`test/resolve_undo_test.zig`).
        .undo => {
            _ = try r.out(&.{ literal, "update-index", "--unresolve", "--", path });
            const stages = try stagesOf(r, path);
            if (!stages.conflicted()) return r.fail("git holds no conflict of {s} to make again", .{path});
            if (stages.has(2) and stages.has(3)) _ = try r.out(&.{ literal, "checkout", "--quiet", "-m", "--", path });
        },
    }
}

/// The stages of a file the index holds while it is conflicted: of 1 the base, 2 the head side
/// (git's ours), 3 the incoming side (git's theirs).
pub const Stages = struct {
    held: [4]bool = @splat(false),

    pub fn has(s: Stages, stage: u2) bool {
        return s.held[stage];
    }

    pub fn conflicted(s: Stages) bool {
        return s.held[1] or s.held[2] or s.held[3];
    }
};

/// The stages the index holds of the file `path` while it is conflicted; none of a file that is not.
pub fn stagesOf(r: *git.Run, path: []const u8) !Stages {
    // `<mode> <object> <stage>\t<path>`, each ended by a NUL.
    const unmerged = try r.out(&.{ literal, "ls-files", "--unmerged", "-z", "--", path });
    var stages: Stages = .{};
    var entries = std.mem.splitScalar(u8, unmerged, 0);
    while (entries.next()) |entry| {
        const tab = std.mem.findScalar(u8, entry, '\t') orelse continue;
        if (tab == 0 or !std.mem.eql(u8, entry[tab + 1 ..], path)) continue;
        switch (entry[tab - 1]) {
            '1' => stages.held[1] = true,
            '2' => stages.held[2] = true,
            '3' => stages.held[3] = true,
            else => {},
        }
    }
    return stages;
}

/// The command of git that continues or gives up what waits; a squash merge has none.
fn command(waiting: what_waits.Waiting) ?[]const u8 {
    return switch (waiting) {
        .merge => "merge",
        .rebase_merge, .rebase_edit, .rebase_apply => "rebase",
        .am => "am",
        .cherry_pick, .picks_left => "cherry-pick",
        .revert, .reverts_left => "revert",
        .squash_merge => null,
    };
}

/// Continues the merge, rebase, cherry-pick, revert or `git am` that waits, or commits
/// the squash merge that waits with git's message for it. A commit of a cherry-pick or a revert
/// whose resolution leaves nothing to commit is skipped, and what is left of the operation goes
/// on (docs/adr/index.md#0092). A `git am` and a
/// rebase that applies patches are not: where the patch they stopped at is not applied,
/// continuing fails and runs nothing, and the patch is skipped by its own action
/// (docs/adr/index.md#0177,
/// docs/adr/index.md#0181).
/// One that goes past the step it waited at and stops at the next one has done what it was asked
/// (`goOn`). First it adds each conflicted file whose markers were all edited out, as it is, as
/// GitHub Desktop's continue stages it; one with a marker left, or none to count, stays conflicted,
/// and git refuses to go on (`test/exec_test.zig`, "a continue adds a file with no marker left").
pub fn continueWaiting(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    const found = try what_waits.found(r) orelse return r.fail("nothing waits to be continued", .{});
    const by_hand = try what_waits.resolvedByHand(r);
    if (by_hand.len != 0) _ = try r.out(try std.mem.concat(work.arena, []const u8, &.{
        &.{ literal, "add", "--" }, by_hand,
    }));
    const waiting = found.waiting;
    switch (waiting) {
        // A rebase by the sequencer drops a commit that a resolution left empty itself; a merge
        // commit may bring nothing; commits left after one committed by hand have none stopped;
        // at an `edit` step, git goes on from the commit that is there.
        .merge, .rebase_merge, .rebase_edit, .picks_left, .reverts_left => {},
        .cherry_pick, .revert => if (try nothingToCommit(r)) {
            return goOn(r, found, &.{ command(waiting).?, "--skip" });
        },
        .am => if (try nothingToCommit(r)) return r.fail(not_applied, .{"git am"}),
        .rebase_apply => if (try nothingToCommit(r)) return r.fail(not_applied, .{"the rebase"}),
        .squash_merge => return commitSquash(r),
    }
    return goOn(r, found, &.{ command(waiting).?, "--continue" });
}

/// Commits the squash merge that waits, with git's message for it (docs/adr/index.md#0100).
/// Without a change, the squash brought nothing: a reset of the index, which equals the last
/// commit, ends it and removes git's message of it.
pub fn commitSquash(r: *git.Run) git.Error!void {
    if (try nothingToCommit(r)) {
        _ = try r.out(&.{ "reset", "--quiet" });
    } else {
        _ = try r.out(&.{ "commit", "--quiet", "--no-edit" });
    }
}

/// Runs `args`, which goes on past the step `found` waits at. Where git goes on and stops at the
/// next step, conflicted or not applied, it exits non-zero, and the place of what waits is past the
/// one read before the command: the command did what it was asked, and returns; the status read
/// after it says where the series stands. Where the place is the same, or either can't be read, it
/// fails with git's words: at the step itself, by a hook or a lock
/// (docs/adr/index.md#0187,
/// `test/exec_test.zig`, "a continue that commits its step and stops at the next one's conflict").
fn goOn(r: *git.Run, found: what_waits.Found, args: []const []const u8) git.Error!void {
    const before = try found.place(r);
    _ = r.out(args) catch |e| {
        if (e != error.GitFailed) return e;
        const was = before orelse return e;
        const now = try found.place(r) orelse return e;
        if (!now.past(was)) return e;
    };
}

/// Why continuing a `git am` or a rebase that applies patches, named by the argument, fails where
/// the patch it stopped at is not applied.
const not_applied = "the patch {s} stopped at is not applied: there is nothing to continue with";

/// Leaves out the patch a `git am` or a rebase that applies patches stopped at, which is not
/// applied: the next one is applied, or stops, or the operation is over. `git am --skip` and
/// `git rebase --skip` set the index and the files it holds back to the last commit, so the skip
/// runs only where the index holds what the last commit has, asked right before it: otherwise it
/// fails and runs nothing, as a skip would drop what was added
/// (docs/adr/index.md#0177,
/// docs/adr/index.md#0181).
/// A skip that leaves out its patch and stops at the next one has done what it was asked (`goOn`).
pub fn skipPatch(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    const found = try what_waits.found(r) orelse return r.fail(no_patch, .{});
    const what = switch (found.waiting) {
        .am => "git am",
        .rebase_apply => "the rebase",
        else => return r.fail(no_patch, .{}),
    };
    if (!try nothingToCommit(r))
        return r.fail("the patch {s} stopped at is applied, or a change was added: a skip would drop it", .{what});
    return goOn(r, found, &.{ command(found.waiting).?, "--skip" });
}

/// Why a skip fails where nothing waits at a patch.
const no_patch = "no git am or rebase that applies patches waits at a patch to skip";

/// Whether the index holds what the last commit has: no conflicted file and no change to commit.
fn nothingToCommit(r: *git.Run) !bool {
    return r.succeeds(&what_waits.index_is_head_args);
}

/// Gives up the merge, rebase, cherry-pick, revert or `git am` that waits, or a squash merge that
/// waits with the index and the files it changed. The conflicts a command left that is over have
/// nothing to abort, and it fails and runs nothing
/// (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
pub fn abortWaiting(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    const waiting = try what_waits.waiting(r) orelse return r.fail("nothing is in progress", .{});
    if (command(waiting)) |name| {
        _ = try r.out(&.{ name, "--abort" });
        return;
    }
    _ = try r.out(&.{ "reset", "--quiet", "--merge" });
}
