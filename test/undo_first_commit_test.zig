//! A trial against real git for
//! docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md: what GitHub
//! Desktop's undo of a first commit does in git (`undoFirstCommit` of
//! `app/src/lib/stores/git-store.ts` in `desktop/desktop`), run as a user would in a terminal,
//! and what GitDesk's read of the status says after it. The commands are Desktop's: the files the
//! working tree lacks put back from the commit, `git update-ref -d` of the branch's ref, here by
//! its name and with the commit it must name, and `git rm --cached -r -f .`.

const std = @import("std");
const Io = std.Io;
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const t = sandbox.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectChanges = sandbox.expectChanges;

/// The ref of the branch HEAD of the repository `name` is on.
fn branchRef(s: *Sandbox, name: []const u8) ![]const u8 {
    return std.mem.trimEnd(u8, try s.git(name, &.{ "symbolic-ref", "--quiet", "HEAD" }), "\n");
}

/// Deletes the ref of the branch HEAD of `name` is on, which must name the commit HEAD names.
fn deleteBranchRef(s: *Sandbox, name: []const u8) !void {
    const ref = try branchRef(s, name);
    const sha = try s.revParse(name, "HEAD");
    _ = try s.git(name, &.{ "update-ref", "-m", "Reverting first commit", "-d", ref, sha });
}

test "deleting the ref of a branch of one commit leaves HEAD unborn on it, the index as it was" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/a.txt", "a\n");
    try s.write("work/b.txt", "b\n");
    try s.write("work/d/c.txt", "c\n");
    _ = try s.git("work", &.{ "add", "." });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "First" });
    const before = try s.status(repo);
    try expectEqual(1, before.totalCommits);

    // Changes beside the commit: one edited, one deleted, one new and added.
    try s.write("work/a.txt", "a\nmore\n");
    try s.remove("work/b.txt");
    try s.write("work/new.txt", "n\n");
    _ = try s.git("work", &.{ "add", "new.txt" });

    // Desktop puts back what the working tree lacks first: the deleted file, from the commit.
    const deleted = try s.git("work", &.{ "diff", "--name-only", "--diff-filter=D", "HEAD" });
    try expectEqualStrings("b.txt\n", deleted);
    _ = try s.git("work", &.{ "checkout", "HEAD", "--", "b.txt" });

    try deleteBranchRef(s, "work");
    const unborn = try s.status(repo);
    try expectEqualStrings(before.branch, unborn.branch);
    try expectEqual(0, unborn.totalCommits);
    try expectEqual(0, unborn.commits.len);
    // The index keeps each file of the commit and the one added, and the edit beyond it.
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .added },
        .{ .path = "b.txt", .kind = .added },
        .{ .path = "d/c.txt", .kind = .added },
        .{ .path = "new.txt", .kind = .added },
    }, unborn.changes);
    try expectEqualStrings("a\nmore\n", try s.read("work/a.txt"));

    // Desktop then empties the index: every file is one git doesn't track, as it is on disk.
    _ = try s.git("work", &.{ "rm", "--cached", "-r", "-f", "-q", "--ignore-unmatch", "." });
    const emptied = try s.status(repo);
    try expectEqualStrings(before.branch, emptied.branch);
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .untracked },
        .{ .path = "b.txt", .kind = .untracked },
        .{ .path = "d/c.txt", .kind = .untracked },
        .{ .path = "new.txt", .kind = .untracked },
    }, emptied.changes);
    try expectEqualStrings("a\nmore\n", try s.read("work/a.txt"));
    try expectEqualStrings("b\n", try s.read("work/b.txt"));

    // The commit is made again from there, on the same branch, with no parent.
    _ = try s.git("work", &.{ "add", "." });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "First again" });
    const again = try s.status(repo);
    try expectEqual(1, again.totalCommits);
    try expectEqualStrings(before.branch, again.branch);
}

test "a file .gitignore leaves out that the first commit had is ignored once the index is empty" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/.gitignore", "x.log\n");
    try s.write("work/x.log", "l\n");
    _ = try s.git("work", &.{ "add", ".gitignore" });
    _ = try s.git("work", &.{ "add", "--force", "x.log" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "First" });
    try deleteBranchRef(s, "work");
    _ = try s.git("work", &.{ "rm", "--cached", "-r", "-f", "-q", "--ignore-unmatch", "." });
    try expectChanges(&.{.{ .path = ".gitignore", .kind = .untracked }}, (try s.status(repo)).changes);
    try expectEqualStrings("l\n", try s.read("work/x.log"));
}

test "an empty first commit leaves an empty index, which the removal ignores" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Nothing" });
    try deleteBranchRef(s, "work");
    try s.gitFails("work", &.{ "rm", "--cached", "-r", "-f", "-q", "." });
    _ = try s.git("work", &.{ "rm", "--cached", "-r", "-f", "-q", "--ignore-unmatch", "." });
    const status = try s.status(repo);
    try expectEqual(0, status.totalCommits);
    try expectEqual(0, status.changes.len);
}

test "a tag or another branch at the first commit keeps it; the branch is unborn all the same" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    const sha = try s.revParse("work", "HEAD");
    _ = try s.git("work", &.{ "tag", "v1" });
    _ = try s.git("work", &.{ "branch", "other" });
    try deleteBranchRef(s, "work");
    try expectEqualStrings(sha, try s.revParse("work", "v1^{commit}"));
    try expectEqualStrings(sha, try s.revParse("work", "other"));
    const status = try s.status(repo);
    try expectEqual(0, status.totalCommits);
    // The branches name the one HEAD is on, without a commit, beside the other.
    try expect(!std.mem.eql(u8, status.branch, "other"));
    try expectEqual(2, status.branches.len);
    for (status.branches) |branch| {
        if (!std.mem.eql(u8, branch, "other")) try expectEqualStrings(status.branch, branch);
    }
}

test "a branch the remote holds is unborn, its upstream kept, and the remote's branch stays" {
    const s = try Sandbox.create();
    defer s.destroy();
    try Io.Dir.cwd().createDirPath(s.io, try s.path("remote.git"));
    _ = try s.git("remote.git", &.{ "init", "--quiet", "--bare" });
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    const branch = (try s.status(repo)).branch;
    _ = try s.git("work", &.{ "remote", "add", "origin", try s.path("remote.git") });
    _ = try s.git("work", &.{ "push", "--quiet", "-u", "origin", branch });
    try deleteBranchRef(s, "work");
    const status = try s.status(repo);
    try expectEqual(0, status.totalCommits);
    try expectEqual(1, status.remoteBranches.len);
    try expectEqualStrings(branch, status.remoteBranches[0].branch);
    const upstream = try s.git("work", &.{ "config", "--get", try s.arena().print("branch.{s}.merge", .{branch}) });
    try expect(upstream.len != 0);
}

test "in a linked worktree the ref of its own branch goes, and the main worktree's stays" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Main's first");
    const main_branch = (try s.status(repo)).branch;
    const tree = try s.path("tree");
    _ = try s.git("work", &.{ "worktree", "add", "--quiet", "--detach", tree });
    _ = try s.git("tree", &.{ "switch", "--quiet", "--orphan", "solo" });
    try s.commitFile("tree", "s.txt", "s\n", "Solo's first");
    try expectEqualStrings("refs/heads/solo", try branchRef(s, "tree"));
    try deleteBranchRef(s, "tree");

    const linked = try s.call(.@"Git.Status", null, .{ .worktree = tree, .repository = repo });
    try expectEqualStrings("solo", linked.branch);
    try expectEqual(0, linked.totalCommits);
    try expectChanges(&.{.{ .path = "s.txt", .kind = .added }}, linked.changes);
    const main = try s.status(repo);
    try expectEqualStrings(main_branch, main.branch);
    try expectEqual(1, main.totalCommits);
}

test "update-ref of HEAD on a detached HEAD deletes HEAD itself, so the branch's ref is named" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    _ = try s.git("work", &.{ "checkout", "--quiet", "--detach" });
    // There is no branch to name: symbolic-ref says so.
    try s.gitFails("work", &.{ "symbolic-ref", "--quiet", "HEAD" });
    // Desktop's `update-ref -d HEAD` removes the file HEAD, and git no longer sees a repository.
    _ = try s.git("work", &.{ "update-ref", "-d", "HEAD" });
    try expect(!try s.exists("work/.git/HEAD"));
    try s.gitFails("work", &.{"status"});
}

test "update-ref with the commit the ref must name refuses once the branch moved on" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    const first = try s.revParse("work", "HEAD");
    try s.commitFile("work", "b.txt", "b\n", "Second");
    const ref = try branchRef(s, "work");
    try s.gitFails("work", &.{ "update-ref", "-d", ref, first });
    try expectEqual(2, (try s.status(repo)).totalCommits);
    // A commit with a parent has one: what tells a first commit from another.
    try s.gitFails("work", &.{ "rev-parse", "--verify", "--quiet", try s.arena().print("{s}^", .{first}) });
    _ = try s.git("work", &.{ "rev-parse", "--verify", "--quiet", "HEAD^" });
}
