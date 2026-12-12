//! The executors of branches: making one, switching to one, renaming and
//! deleting one, comparing the current one with another, foreseeing whether a
//! merge of one conflicts, and checking out a commit without one. Each runs in the working tree of the call's subject
//! and fails with what git said: a name that is taken, a branch that is not
//! there. A switch carries the changes, stashing them where git refuses to.
//! A name is given to git after `--end-of-options`, so none is read as an
//! option.

const std = @import("std");
const shared = @import("shared.zig");
const git = @import("git.zig");
const refs_of = @import("refs.zig");
const history_of = @import("history.zig");
const changes = @import("changes.zig");
const stash = @import("stash.zig");
const stash_entries = @import("stash_entries.zig");
const stack = @import("stack.zig");
const git_flow = @import("git_flow.zig");
const conflicts = @import("conflicts.zig");
const submodules = @import("submodules.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// The name git reads as the branch `branch`: its own, or its full name where a tag has the same
/// name, which git would take first.
pub fn refOf(work: *Work, branch: []const u8) ![]const u8 {
    const tag = try work.arena.print("refs/tags/{s}", .{branch});
    if (!try work.run.succeeds(&.{ "show-ref", "--verify", "--quiet", tag })) return branch;
    return work.arena.print("refs/heads/{s}", .{branch});
}

/// Makes the branch `request.name` at `request.from`, or at the current commit.
/// It is not checked out.
pub fn create(work: *Work, request: t.CreateBranchRequest) !void {
    try work.inSubject();
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ "branch", "--end-of-options", request.name });
    if (request.from) |from| try args.append(work.arena, from);
    _ = try work.run.out(args.items);
    // Stacked on the branch it is based on, at the commit it starts at
    // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    if (request.parent) |parent| {
        const ref = try work.arena.print("refs/heads/{s}", .{request.name});
        const tip = std.mem.trimEnd(u8, try work.run.out(&.{ "rev-parse", "--verify", ref }), "\r\n");
        try stack.keep(work, request.name, parent, tip);
    }
    // A branch git-flow starts keeps its base in git-flow's key
    // (docs/adr/0300-branches-follow-a-workflow.md).
    if (request.gitFlow) if (request.from) |base| try git_flow.keepBase(work, request.name, base);
}

/// Checks out the branch `request.branch`; with `request.track`, makes it first from that branch of
/// a remote, by its full ref, with it as its upstream, whatever the config says of upstreams, in
/// one command, which git refuses where the name is taken or the remote's branch is not there.
/// Changes of the working tree come along
/// (docs/adr/index.md#0215). Once switched, the submodules are brought to the commits the branch
/// records, those not initialized cloned, as GitHub Desktop's checkout does (`submodules.zig`).
///
/// Where git refuses to carry a change, which the switch would overwrite, the changes are stashed,
/// the switch runs again, and the stash is restored over the branch switched to, as GitHub
/// Desktop's `checkoutAndBringChanges` does: the stash is marked for that branch and taken by its
/// commit, so neither the stash of the branch left nor the one of the branch switched to is
/// touched. A restore that conflicts leaves the conflicts and drops the stash, and fails as
/// `stashPop` does, on the branch switched to. A switch that fails again restores the stash on the
/// branch left and fails with git's words for it; one git refused for another reason, or where
/// nothing was put away, fails with git's words for the first
/// (`test/exec_test.zig`, "a switch git refuses over changes stashes them, switches and restores
/// them over the branch switched to").
pub fn switchTo(work: *Work, request: t.SwitchRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const a = work.arena;
    const target = if (request.track) |track|
        try a.print("refs/remotes/{s}/{s}", .{ track.remote, track.branch })
    else
        try a.print("refs/heads/{s}", .{request.branch});
    // `--create` takes the name as its value, and the start point is a full ref: neither is read as
    // an option.
    const args: []const []const u8 = if (request.track != null)
        try a.dupe([]const u8, &.{ "switch", "--quiet", "--create", request.branch, "--track", target })
    else
        try a.dupe([]const u8, &.{ "switch", "--quiet", "--end-of-options", request.branch });
    const refused = try r.exec(args);
    if (refused.code == 0) return submodules.bringAlong(r, .init);
    if (!try overwritesChanges(work, target)) return r.failed(args, refused);
    const made = try stash.pushMarked(r, request.branch) orelse return r.failed(args, refused);
    const again = try r.exec(args);
    const switched = again.code == 0;
    const entry = stash_entries.bySha(try stash.entries(r), made) orelse
        return r.fail("the stash {s} made before the switch is gone", .{made});
    if (switched) {
        try conflicts.popEntry(r, entry);
        return submodules.bringAlong(r, .init);
    }
    const failure = r.failed(args, again);
    const cause = r.cause;
    try conflicts.popEntry(r, entry);
    r.cause = cause;
    r.git_failed = true;
    return failure;
}

/// Whether git refused the switch to `target`, a full ref, over a change of the working tree: a
/// file changed, or one git doesn't track, that differs between HEAD and `target`, or that lies
/// where `target` has a folder, or in a folder where it has a file. It is read from what git prints
/// for programs, not from its words; false where HEAD or `target` names no commit.
fn overwritesChanges(work: *Work, target: []const u8) !bool {
    const between = try work.run.exec(&.{ "diff", "--name-only", "-z", "--no-renames", "HEAD", target, "--" });
    if (between.code != 0) return false;
    return (try changesInTheWay(work, between.stdout, .written)).len != 0;
}

/// How a merge goes, as `inTheWayOfMerge` reads it: whether git refuses it over a change in the
/// index of a file it doesn't write.
const Merging = enum {
    /// A fast-forward, which checks the commit merged out over the index and the working tree:
    /// only a change of a file it writes is in its way.
    written,
    /// A merge that writes a commit, which git refuses over any change in the index too.
    index_too,
};

/// The changes of the working tree that are in the way of `git merge <theirs>` into HEAD, which git
/// refuses it over and changes nothing: a changed or untracked file at a path that differs between
/// the commit the two have in common and `theirs`, which the merge writes, or that lies where
/// `theirs` has a folder, or in a folder where it has a file; for a merge that is no fast-forward,
/// or one `--no-ff` makes write a commit, also a change in the index. On a branch with no commit
/// yet, the merge checks `theirs` out, and writes each of its files. None where HEAD has `theirs`,
/// where `theirs` names no commit, and with `ff_only` where git can't fast-forward, which it
/// refuses for that, whatever is changed
/// (`test/exec_test.zig`, "a pull that merges tells the changes in the way of its merge, and merges
/// nothing").
pub fn inTheWayOfMerge(work: *Work, theirs: []const u8, ff_only: bool, no_ff: bool) ![]const []const u8 {
    const r = &work.run;
    const a = work.arena;
    if (!try changes.hasHead(r)) {
        const files = try r.exec(&.{ "ls-tree", "-r", "-z", "--name-only", "--end-of-options", theirs });
        if (files.code != 0) return &.{};
        return changesInTheWay(work, files.stdout, .written);
    }
    // git says yes with exit code 0, no with 1, and that a commit is not there with another.
    const up_to_date = try r.exec(&.{ "merge-base", "--is-ancestor", theirs, "HEAD" });
    if (up_to_date.code != 1) return &.{};
    const ahead = try r.exec(&.{ "merge-base", "--is-ancestor", "HEAD", theirs });
    if (ahead.code > 1) return &.{};
    const fast_forward = ahead.code == 0;
    if (ff_only and !fast_forward) return &.{};
    // What the merge writes: the files `theirs` changed since the commit the two have in common.
    const range = try a.print("HEAD...{s}", .{theirs});
    const written = try r.exec(&.{ "diff", "--name-only", "-z", "--no-renames", range, "--" });
    if (written.code != 0) return &.{};
    return changesInTheWay(work, written.stdout, if (fast_forward and !no_ff) .written else .index_too);
}

/// The changes of the working tree in the way of a revert or a cherry-pick of the commits `shas`,
/// which git refuses over them: a changed or untracked file at a path one of the commits changed,
/// or where it has a folder, or in a folder where it has a file; and any change in the index, as
/// each writes a commit. None where a commit named is not there.
pub fn inTheWayOfPicks(work: *Work, shas: []const []const u8) ![]const []const u8 {
    const r = &work.run;
    var written: std.ArrayList(u8) = .empty;
    for (shas) |sha| {
        const args = [_][]const u8{
            "diff-tree", "-r", "-z", "--name-only", "--no-commit-id", "--no-renames", "--root", "--end-of-options", sha,
        };
        const files = try r.exec(&args);
        if (files.code != 0) return &.{};
        try written.appendSlice(work.arena, files.stdout);
    }
    return changesInTheWay(work, written.items, .index_too);
}

/// The changes of the working tree in the way of what writes the files `written`, as git prints
/// paths for programs, each ended by NUL: a changed or untracked file at such a path, where it is a
/// folder, or in a folder where it is a file; and with `.index_too` any change in the index. Read
/// from `git status --porcelain`, not from git's words. None where a file is conflicted, which git
/// refuses for, whatever is changed.
fn changesInTheWay(work: *Work, written: []const u8, merging: Merging) ![]const []const u8 {
    const r = &work.run;
    const a = work.arena;
    var files: std.StringHashMapUnmanaged(void) = .empty;
    var folders: std.StringHashMapUnmanaged(void) = .empty;
    var differing = std.mem.splitScalar(u8, written, 0);
    while (differing.next()) |path| {
        if (path.len == 0) continue;
        try files.put(a, path, {});
        var end = path.len;
        while (std.mem.findScalarLast(u8, path[0..end], '/')) |slash| : (end = slash) {
            try folders.put(a, path[0..slash], {});
        }
    }
    const changed = try r.out(&.{ "status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames" });
    var in_the_way: std.ArrayList([]const u8) = .empty;
    var entries = std.mem.splitScalar(u8, changed, 0);
    while (entries.next()) |entry| {
        // `XY <path>`: X is the index's side, `?` for a file git doesn't track.
        if (entry.len < 4) continue;
        // A conflicted file: git refuses for it, whatever is changed.
        if (unmerged(entry[0..2])) return &.{};
        const path = entry[3..];
        if (inTheWayAt(&files, &folders, path) or
            (merging == .index_too and entry[0] != ' ' and entry[0] != '?')) try in_the_way.append(a, path);
    }
    return in_the_way.items;
}

/// Whether `xy`, the two letters of an entry of `git status --porcelain`, say the file is
/// conflicted: `DD`, `AU`, `UD`, `UA`, `DU`, `AA` or `UU`.
fn unmerged(xy: []const u8) bool {
    return xy[0] == 'U' or xy[1] == 'U' or std.mem.eql(u8, xy, "DD") or std.mem.eql(u8, xy, "AA");
}

/// Whether a change at `path` is in the way of what writes `files`, which lie in `folders`.
fn inTheWayAt(
    files: *const std.StringHashMapUnmanaged(void),
    folders: *const std.StringHashMapUnmanaged(void),
    path: []const u8,
) bool {
    if (files.contains(path) or folders.contains(path)) return true;
    var end = path.len;
    while (std.mem.findScalarLast(u8, path[0..end], '/')) |slash| : (end = slash) {
        if (files.contains(path[0..slash])) return true;
    }
    return false;
}

/// Checks out the commit `sha` without a branch. Changes of the working tree
/// come along, and the submodules are brought to the commits it records, as they are to a
/// branch's.
pub fn checkoutDetached(work: *Work, sha: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "switch", "--quiet", "--detach", "--end-of-options", sha });
    try submodules.bringAlong(&work.run, .init);
}

/// Renames the branch `request.branch` to `request.name`, which must not be
/// taken. The branch keeps its commits and its stash, and leaves its upstream: under the new
/// name it is unpublished, and the branch of the remote stays as it is
/// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
pub fn rename(work: *Work, request: t.RenameBranchRequest) !void {
    try work.inSubject();
    const r = &work.run;
    _ = try r.out(&.{ "branch", "--move", "--end-of-options", request.branch, request.name });
    if ((try upstreamOf(work, request.name)).ref.len != 0) {
        _ = try r.out(&.{ "branch", "--unset-upstream", "--end-of-options", request.name });
    }
    if (!std.mem.eql(u8, request.branch, request.name)) try stash.move(work, request.branch, request.name);
    try stack.followRename(work, request.branch, request.name);
    try git_flow.followRename(work, request.branch, request.name);
}

/// Deletes the branch `request.branch`, merged or not, and with
/// `request.deleteRemote` the branch of the remote its upstream names, if
/// the remote has it. The current branch is left for the default branch
/// first; the default branch is not deleted.
///
/// The remote's branch goes before the local one, so a remote that refuses
/// leaves the local branch with its upstream, and the deletion can be tried
/// again; it fails as `Remote.Failed`. A branch without an upstream has nothing on the remote to delete,
/// and neither has one whose branch the remote lost since the last fetch.
///
/// Told to stop, it runs to its end, the deletion on the remote too: killed after its switch or
/// after the remote's branch went, it would leave a deletion half done (`executors.stoppingOf`).
pub fn delete(work: *Work, request: t.DeleteBranchRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const branch = request.branch;
    const current = try stash.currentBranch(r);
    const default = try refs_of.defaultBranch(r, current);
    if (std.mem.eql(u8, branch, default)) return r.fail("{s} is the default branch, and is not deleted", .{branch});
    if (current) |on| if (std.mem.eql(u8, on, branch)) {
        _ = try r.out(&.{ "switch", "--quiet", "--end-of-options", default });
    };
    if (request.deleteRemote) {
        const upstream = try upstreamOf(work, branch);
        if (upstream.remote.len != 0 and !upstream.gone and !std.mem.eql(u8, upstream.remote, ".")) {
            try work.talksTo(upstream.remote);
            const push = [_][]const u8{ "push", "--quiet", upstream.remote, "--delete", upstream.ref };
            const pushed = try r.exec(&push);
            if (pushed.code != 0) {
                // The remote may have lost the branch since the last fetch: `ls-remote` exits
                // with 2 where it has no such ref. What this repository still holds of it goes.
                // Else the deletion on the remote failed
                // (docs/adr/index.md#0165).
                const there = try r.exec(&.{ "ls-remote", "--exit-code", upstream.remote, upstream.ref });
                if (there.code != 2) return r.failedTalking(&push, pushed);
                const tracking = try r.exec(&.{
                    "rev-parse", "--symbolic-full-name", try work.arena.print("{s}@{{upstream}}", .{branch}),
                });
                const ref = std.mem.trim(u8, tracking.stdout, "\r\n");
                if (tracking.code == 0 and ref.len != 0) _ = try r.out(&.{ "update-ref", "-d", ref });
            }
        }
    }
    // The branches stacked on it are stacked on its parent
    // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    try stack.beforeDelete(work, branch);
    _ = try r.out(&.{ "branch", "--delete", "--force", "--end-of-options", branch });
    try git_flow.forgetBase(work, branch);
}

/// The commits the current branch has that `branch` hasn't, and those
/// `branch` has that the current one hasn't, each newest first, as the
/// history reads a commit: its full sha, author, summary, tags, description,
/// whether it is a merge and whether a branch of a remote has it, and what a merge of the commits
/// it brings would do (`mergeabilityOf`). A branch without a commit has none of its own. It reads
/// the commits and takes no lock.
pub fn compare(work: *Work, branch: []const u8) !t.Compared {
    try work.inSubject();
    const r = &work.run;
    const a = work.arena;
    // `%m` marks a commit of the left side only, HEAD, with `<`, and one of the right side only with
    // `>`; without `--left-right`, every commit with `>`.
    const unborn = !try changes.hasHead(r);
    const full = try refOf(work, branch);
    const range = if (unborn) full else try a.print("HEAD...{s}", .{full});
    const format = "--format=%m" ++ history_of.History.fields_format;
    const text = try r.out(&([_][]const u8{ "log", "-z", "--left-right", format, "--date=raw" } ++
        history_of.History.decorations ++
        [_][]const u8{ "--no-color", "--no-show-signature", "--end-of-options", range, "--" }));
    const commits = try history_of.parseLog(a, text);
    const left = try a.alloc(bool, commits.len);
    for (commits, left) |*commit, *of_head| {
        of_head.* = std.mem.startsWith(u8, commit.sha, "<");
        commit.sha = std.mem.trimStart(u8, commit.sha, "<>-");
    }
    // Every one is pushed but those no branch of a remote has, every one where the repository has
    // none. The command's arguments don't grow with the commits, however far the branches are apart.
    if (commits.len != 0) try history_of.markPushed(a, commits, try r.out(&history_of.unpushedArgs(range)));
    var ahead: std.ArrayList(t.CommitInfo) = .empty;
    var behind: std.ArrayList(t.CommitInfo) = .empty;
    for (commits, left) |commit, of_head| try (if (of_head) &ahead else &behind).append(a, commit);
    // What a merge of the commits it brings would do; nothing to merge where it brings none, nor
    // into a HEAD without a commit.
    const merge: t.Mergeability = if (behind.items.len == 0 or unborn) .unknown else try mergeabilityOf(work, full);
    return .{ .ahead = ahead.items, .behind = behind.items, .merge = merge };
}

/// What a merge of the branch `branch` into HEAD would do (`mergeabilityOf`).
pub fn mergeTree(work: *Work, branch: []const u8) !t.Mergeability {
    try work.inSubject();
    if (!try changes.hasHead(&work.run)) return .unknown;
    return mergeabilityOf(work, try refOf(work, branch));
}

/// What a merge of `theirs`, a name git reads as a commit, into HEAD would do, as
/// `git merge-tree --write-tree` works it out: it writes the objects of the merge and touches
/// neither the working tree, the index nor a ref, as GitHub Desktop's `determineMergeability`
/// runs it. It ends with 0 for a clean merge, and with 1 for one that conflicts, after the tree
/// and each file that conflicts, once, each ended by a NUL; it refuses histories with no commit
/// in common. A git older than 2.38 has no `--write-tree`, and any other failure, as a branch
/// that is gone, foresees nothing: the preview is not the operation, which says what fails
/// (`test/exec_test.zig`, "merge-tree").
fn mergeabilityOf(work: *Work, theirs: []const u8) !t.Mergeability {
    const output = try work.run.exec(&.{
        "merge-tree", "--write-tree", "--name-only", "--no-messages", "-z", "--end-of-options", "HEAD", theirs,
    });
    return parseMergeTree(output);
}

/// What `git merge-tree --write-tree --name-only --no-messages -z` said (`mergeabilityOf`).
fn parseMergeTree(output: git.Output) t.Mergeability {
    if (std.mem.indexOf(u8, output.stderr, "refusing to merge unrelated histories") != null) return .unrelated;
    if (output.code > 1) return .unknown;
    var fields = std.mem.splitScalar(u8, output.stdout, 0);
    // The tree of the merge comes first: a command that failed before it printed none.
    const tree = fields.first();
    if (tree.len == 0) return .unknown;
    if (output.code == 0) return .clean;
    var files: u32 = 0;
    while (fields.next()) |path| {
        if (path.len != 0) files += 1;
    }
    return if (files == 0) .unknown else .{ .conflicts = files };
}

test "git merge-tree says a merge is clean, conflicts in files, or can't be done" {
    const expectEqual = std.testing.expectEqual;
    const tree = "67e9254aca60717122698ed478b6d0d9f5f8c9a6";
    try expectEqual(t.Mergeability.clean, parseMergeTree(.{ .stdout = tree ++ "\x00", .stderr = "", .code = 0 }));
    const three = parseMergeTree(.{ .stdout = tree ++ "\x00f\x00g\x00k\x00", .stderr = "", .code = 1 });
    try expectEqual(t.Mergeability{ .conflicts = 3 }, three);
    const unrelated = "fatal: refusing to merge unrelated histories\n";
    try expectEqual(t.Mergeability.unrelated, parseMergeTree(.{ .stdout = "", .stderr = unrelated, .code = 128 }));
    // A name that is no commit ends with 1 too, and prints no tree.
    const gone = "merge-tree: nosuch - not something we can merge\n";
    try expectEqual(t.Mergeability.unknown, parseMergeTree(.{ .stdout = "", .stderr = gone, .code = 1 }));
    // An older git prints its usage, and ends with 129.
    const usage: git.Output = .{ .stdout = "", .stderr = "usage: git merge-tree", .code = 129 };
    try expectEqual(t.Mergeability.unknown, parseMergeTree(usage));
}

/// Where the upstream of a branch is.
pub const Upstream = struct {
    /// The remote, or `.` for a branch of the same repository; empty without an upstream.
    remote: []const u8 = "",
    /// The ref on the remote, such as `refs/heads/main`; empty without an upstream.
    ref: []const u8 = "",
    /// The remote no longer has it, as the last fetch saw.
    gone: bool = false,
};

/// The upstream of the branch `branch`, as git's config names it.
pub fn upstreamOf(work: *Work, branch: []const u8) !Upstream {
    const full = try work.arena.print("refs/heads/{s}", .{branch});
    const text = try work.run.out(&.{
        "for-each-ref",
        "--format=%(refname)%00%(upstream:remotename)%00%(upstream:remoteref)%00%(upstream:track)",
        full,
    });
    return parseUpstream(text, full);
}

/// The upstream of the ref `full` in the output of `git for-each-ref`, whose
/// pattern also matches the refs below it.
fn parseUpstream(text: []const u8, full: []const u8) Upstream {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, 0);
        if (!std.mem.eql(u8, fields.next() orelse continue, full)) continue;
        return .{
            .remote = fields.next() orelse "",
            .ref = fields.next() orelse "",
            .gone = std.mem.eql(u8, fields.next() orelse "", "[gone]"),
        };
    }
    return .{};
}

test "the upstream of a branch is on its own line, and may be gone" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualStrings = std.testing.expectEqualStrings;
    const text = "refs/heads/topic\x00origin\x00refs/heads/topic\x00[ahead 1]\n" ++
        "refs/heads/topic/x\x00\x00\x00\n";
    const topic = parseUpstream(text, "refs/heads/topic");
    try expectEqualStrings("origin", topic.remote);
    try expectEqualStrings("refs/heads/topic", topic.ref);
    try expectEqual(false, topic.gone);
    try expectEqualStrings("", parseUpstream(text, "refs/heads/topic/x").ref);
    try expectEqualStrings("", parseUpstream(text, "refs/heads/other").remote);
    const old = "refs/heads/old\x00origin\x00refs/heads/old\x00[gone]\n";
    try std.testing.expect(parseUpstream(old, "refs/heads/old").gone);
}
