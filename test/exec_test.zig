//! The executors against real git: each test makes repositories in a
//! temporary folder (sandbox.zig) and runs executors on them the way a host
//! does.

const std = @import("std");
const builtin = @import("builtin");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const t = sandbox.t;
const expectChanges = sandbox.expectChanges;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// Twenty lines, so that a change of one of them leaves lines no diff shows.
const ten_lines = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n14\n15\n16\n17\n18\n19\n20\n";

test "a repository without a commit has a branch, its changes and no history" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("fresh");
    try s.write("fresh/notes.txt", "hello\n");
    try s.write("fresh/src/main.zig", "pub fn main() void {}\n");

    // A folder inside the working tree names the repository around it.
    const added = try s.call(.@"Op.AddLocalRepository", null, .{ .path = try s.path("fresh/src") });
    try expectEqualStrings(repo, added.repository);
    const status = added.status;
    try expectEqualStrings(repo, status.repository.?);
    try expectEqual(1, status.version);
    try expectEqualStrings("main", status.branch);
    try expectEqualStrings("main", status.defaultBranch);
    try expectEqual(1, status.branches.len);
    try expectEqualStrings("main", status.branches[0]);
    try expect(!status.remote and !status.stash);
    try expectEqual(.{ 0, 0, 0, 0 }, .{ status.ahead, status.behind, status.commits.len, status.totalCommits });
    try expectEqual(null, status.operation);
    try expectChanges(&.{
        .{ .path = "notes.txt", .kind = .new },
        .{ .path = "src/main.zig", .kind = .new },
    }, status.changes);

    // The first commit of a repository.
    const committed = try s.call(.@"Op.Commit", repo, .{
        .summary = "Add notes",
        .description = "",
        .paths = &.{"notes.txt"},
        .allowEmpty = false,
        .options = &.{},
    });
    try expectEqual(2, committed.status.version);
    try expectChanges(&.{.{ .path = "src/main.zig", .kind = .new }}, committed.status.changes);
    try expectEqual(1, committed.status.totalCommits);
    try expectEqualStrings("Add notes", committed.status.commits[0].summary);
    try expect(!committed.status.commits[0].pushed);
}

test "a folder that is no repository can't be added" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.write("plain/file.txt", "x\n");
    const cause = try s.expectFailure(.@"Op.AddLocalRepository", null, .{ .path = try s.path("plain") });
    try expect(std.mem.find(u8, cause, "not a git repository") != null);
    const gone = try s.expectFailure(.@"Op.AddLocalRepository", null, .{ .path = try s.path("nowhere") });
    try expect(gone.len != 0);
    const state = try s.call(.@"Op.LoadAppState", null, {});
    try expectEqual(0, state.repositories.len);
}

test "a commit holds the files it names, and only those" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", ten_lines, "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "old name.txt", "old\n", "Add a file to delete");

    try s.write("work/a.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9\nten\n11\n12\n13\n14\n15\n16\n17\n18\n19\n20\n");
    try s.write("work/b.txt", "b, changed\n");
    try s.write("work/new file.txt", "new\n");
    try s.remove("work/old name.txt");
    // What a user staged in a terminal is not committed unless it is named.
    _ = try s.git("work", &.{ "add", "--", "b.txt" });

    const before = try s.call(.@"Op.LoadHistory", repo, .{ .offset = 0, .limit = 50 });
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "b.txt", .kind = .modified },
        .{ .path = "old name.txt", .kind = .deleted },
        .{ .path = "new file.txt", .kind = .new },
    }, before.status.?.changes);

    const committed = try s.call(.@"Op.Commit", repo, .{
        .summary = "Change a, add and delete a file",
        .description = "The body\nof the message.",
        .paths = &.{ "a.txt", "new file.txt", "old name.txt" },
        .allowEmpty = false,
        .options = &.{.signedOffBy},
    });
    try expectChanges(&.{.{ .path = "b.txt", .kind = .modified }}, committed.status.changes);
    try expectEqual(4, committed.status.totalCommits);
    try expect(committed.status.version > before.status.?.version);
    try expectEqualStrings("Change a, add and delete a file", committed.status.commits[0].summary);
    const message = try s.git("work", &.{ "log", "-1", "--format=%B" });
    try expect(std.mem.find(u8, message, "\n\nThe body\nof the message.\n") != null);
    try expect(std.mem.find(u8, message, "Signed-off-by: Ada Lovelace <ada@example.com>") != null);
    const files = try s.git("work", &.{ "show", "--format=", "--name-status", "HEAD" });
    try expectEqualStrings("M\ta.txt\nA\tnew file.txt\nD\told name.txt\n", files);

    // A commit of nothing fails with what git says, unless it may be empty.
    const cause = try s.expectFailure(.@"Op.Commit", repo, .{
        .summary = "Nothing",
        .description = "",
        .paths = &.{},
        .allowEmpty = false,
        .options = &.{},
    });
    try expect(cause.len != 0);
    const empty = try s.call(.@"Op.Commit", repo, .{
        .summary = "Nothing",
        .description = "",
        .paths = &.{},
        .allowEmpty = true,
        .options = &.{},
    });
    try expectEqual(5, empty.status.totalCommits);
    try expectChanges(&.{.{ .path = "b.txt", .kind = .modified }}, empty.status.changes);
}

test "amending replaces the last commit, and undoing a commit brings its changes back" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/b.txt", "b\n");
    const request: t.CommitRequest = .{
        .summary = "Add b",
        .description = "",
        .paths = &.{"b.txt"},
        .allowEmpty = false,
        .options = &.{},
    };
    const committed = try s.call(.@"Op.Commit", repo, request);
    try expectEqual(2, committed.status.totalCommits);

    try s.write("work/c.txt", "c\n");
    var amended_request = request;
    amended_request.summary = "Add b and c";
    amended_request.paths = &.{"c.txt"};
    const amended = try s.call(.@"Op.AmendCommit", repo, amended_request);
    try expectEqual(2, amended.status.totalCommits);
    try expectEqualStrings("Add b and c", amended.status.commits[0].summary);
    try expect(!std.mem.eql(u8, amended.status.commits[0].sha, committed.status.commits[0].sha));
    try expectEqual(0, amended.status.changes.len);

    const undone = try s.call(.@"Op.UndoCommit", repo, {});
    try expectEqualStrings("Add b and c", undone.message);
    try expectEqual(1, undone.status.totalCommits);
    try expectEqualStrings("Add a", undone.status.commits[0].summary);
    try expectChanges(&.{
        .{ .path = "b.txt", .kind = .new },
        .{ .path = "c.txt", .kind = .new },
    }, undone.status.changes);

    // The first commit has nothing before it to go back to.
    const cause = try s.expectFailure(.@"Op.UndoCommit", repo, {});
    try expectEqualStrings("there is no commit to undo", cause);
}

test "the diff of a file has its hunks and lines, and says whether it can be expanded" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", ten_lines, "Add a");
    try s.write("work/a.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9\nten\n11\n12\n13\n14\n15\n16\n17\n18\n19\n20\n");
    try s.write("work/new.txt", "new\nfile");
    try s.write("work/image.bin", "\x00\x01\x02\x00binary");

    // A change in the middle of a file leaves lines the diff doesn't show.
    const modified = try s.call(.@"Op.LoadDiff", repo, .{ .kind = .working, .path = "a.txt" });
    try expectEqualStrings("a.txt", modified.diff.path.?);
    try expect(modified.diff.canExpand);
    try expectEqual(.text, modified.diff.content);
    try expectEqual(3, modified.status.?.changes.len);
    // One hunk: the changed line with three lines of context on each side.
    try expectEqual(1, modified.diff.hunks.len);
    const hunk = modified.diff.hunks[0];
    try expectEqualStrings("@@ -7,7 +7,7 @@", hunk.header);
    try expectEqual(.{ 7, 7, 7, 7 }, .{ hunk.oldStart, hunk.oldLines, hunk.newStart, hunk.newLines });
    try expectEqual(8, hunk.lines.len);
    try expectEqual(.{ .context, 7, 7 }, .{ hunk.lines[0].kind, hunk.lines[0].oldLine, hunk.lines[0].newLine });
    try expectEqualStrings("7", hunk.lines[0].text);
    try expectEqual(.{ .removed, 10, null }, .{ hunk.lines[3].kind, hunk.lines[3].oldLine, hunk.lines[3].newLine });
    try expectEqualStrings("10", hunk.lines[3].text);
    try expectEqual(.{ .added, null, 10 }, .{ hunk.lines[4].kind, hunk.lines[4].oldLine, hunk.lines[4].newLine });
    try expectEqualStrings("ten", hunk.lines[4].text);
    try expectEqual(13, hunk.lines[7].newLine.?);

    // Expanded upwards by some lines: the hunk begins earlier, and lines are still left.
    const up = try s.call(.@"Op.LoadDiff", repo, .{
        .kind = .expand,
        .of = .working,
        .path = "a.txt",
        .shown = &.{.{ .from = 4, .to = 13 }},
        .wholeFile = false,
    });
    try expect(up.diff.canExpand);
    try expectEqual(1, up.diff.hunks.len);
    try expectEqualStrings("@@ -4,10 +4,10 @@", up.diff.hunks[0].header);
    try expectEqualStrings("4", up.diff.hunks[0].lines[0].text);
    try expectEqual(11, up.diff.hunks[0].lines.len);
    // Up to the first line there is nothing left to show.
    const top = try s.call(.@"Op.LoadDiff", repo, .{
        .kind = .expand,
        .of = .working,
        .path = "a.txt",
        .shown = &.{.{ .from = 1, .to = 40 }},
    });
    try expect(!top.diff.canExpand);
    try expectEqualStrings("@@ -1,20 +1,20 @@", top.diff.hunks[0].header);

    // Expanded to the whole file, it shows them all.
    const whole = try s.call(.@"Op.LoadDiff", repo, .{
        .kind = .expand,
        .of = .working,
        .path = "a.txt",
        .wholeFile = true,
    });
    try expect(!whole.diff.canExpand);
    try expectEqual(21, whole.diff.hunks[0].lines.len);
    try expect(whole.status.?.version > modified.status.?.version);

    // A file that is new is shown whole, and a binary file has no lines.
    const new = try s.call(.@"Op.LoadDiff", repo, .{ .kind = .working, .path = "new.txt" });
    try expectEqualStrings("new.txt", new.diff.path.?);
    try expect(!new.diff.canExpand);
    try expectEqual(2, new.diff.hunks[0].lines.len);
    try expectEqual(.{ .added, 2, true }, .{
        new.diff.hunks[0].lines[1].kind, new.diff.hunks[0].lines[1].newLine.?, new.diff.hunks[0].lines[1].noNewline,
    });
    const binary = try s.call(.@"Op.LoadDiff", repo, .{ .kind = .working, .path = "image.bin" });
    try expect(!binary.diff.canExpand);
    try expectEqual(.binary, binary.diff.content);
    try expectEqual(0, binary.diff.hunks.len);

    // The diff of a commit is of all its files and has no lines; that of a file of it has.
    const head = std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    const commit = try s.call(.@"Op.LoadDiff", repo, .{ .kind = .commits, .shas = &.{head} });
    try expectEqual(null, commit.diff.path);
    try expectEqual(0, commit.diff.hunks.len);
    const file = try s.call(.@"Op.LoadDiff", repo, .{ .kind = .commit, .shas = &.{head}, .path = "a.txt" });
    try expectEqualStrings("a.txt", file.diff.path.?);
    try expectEqual(20, file.diff.hunks[0].lines.len);

    const cause = try s.expectFailure(.@"Op.LoadDiff", repo, .{ .kind = .commits, .shas = &.{"0000000"} });
    try expect(cause.len != 0);
}

test "a refresh reads the status again, and the diff that is shown" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", ten_lines, "Add a");
    const clean = try s.call(.@"Op.RefreshStatus", repo, .{});
    try expectEqual(0, clean.status.changes.len);
    try expectEqual(null, clean.diff);

    // The working tree changes behind the app's back.
    try s.write("work/a.txt", "1\n2\n3\n4\nfive\n6\n7\n8\n9\n10\n");
    try s.write("work/b.txt", "b\n");
    const changed = try s.call(.@"Op.RefreshStatus", repo, .{ .diff = .{ .kind = .working, .path = "a.txt" } });
    try sandbox.expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "b.txt", .kind = .new },
    }, changed.status.changes);
    try expect(changed.status.version > clean.status.version);
    try expectEqualStrings("a.txt", changed.diff.?.path.?);
    try expectEqualStrings("five", changed.diff.?.hunks[0].lines[4].text);

    // The file of the diff is no change any more: the status comes without a diff.
    try s.write("work/a.txt", ten_lines);
    const reverted = try s.call(.@"Op.RefreshStatus", repo, .{ .diff = .{ .kind = .working, .path = "a.txt" } });
    try expectEqual(1, reverted.status.changes.len);
    try expectEqual(null, reverted.diff);

    const cause = try s.expectFailure(.@"Op.RefreshStatus", null, .{});
    try expectEqualStrings("no repository is open", cause);
}

test "a diff that is longer than the cap is cut off" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "big.txt", "start\n", "Add a file");
    const line = "a line of a file that grows far beyond what a diff view shows\n";
    const text = try s.arena().alloc(u8, sandbox.exec.changes.diff_cap + 64 * line.len);
    for (0..text.len / line.len) |i| @memcpy(text[i * line.len ..][0..line.len], line);
    @memset(text[text.len / line.len * line.len ..], '\n');
    try s.write("work/big.txt", text);
    const capped = try s.call(.@"Op.LoadDiff", repo, .{ .kind = .working, .path = "big.txt" });
    try expect(!capped.diff.canExpand);
    try expectEqual(.tooLong, capped.diff.content);
    try expectEqual(0, capped.diff.hunks.len);
    try expectEqual(1, capped.status.?.changes.len);
}

test "discarding throws the changes of a file away, or all of them" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.write("work/a.txt", "changed\n");
    try s.remove("work/b.txt");
    try s.write("work/new.txt", "new\n");
    try s.write("work/staged.txt", "staged\n");
    _ = try s.git("work", &.{ "add", "--", "staged.txt", "a.txt" });

    const modified = try s.call(.@"Op.DiscardChanges", repo, .{ .scope = .file, .path = "a.txt" });
    try expectEqualStrings("a\n", try s.read("work/a.txt"));
    try expectEqual(3, modified.status.changes.len);
    const deleted = try s.call(.@"Op.DiscardChanges", repo, .{ .scope = .file, .path = "b.txt" });
    try expectEqualStrings("b\n", try s.read("work/b.txt"));
    try expectEqual(2, deleted.status.changes.len);
    const untracked = try s.call(.@"Op.DiscardChanges", repo, .{ .scope = .file, .path = "new.txt" });
    try expect(!try s.exists("work/new.txt"));
    try expectChanges(&.{.{ .path = "staged.txt", .kind = .new }}, untracked.status.changes);
    const staged = try s.call(.@"Op.DiscardChanges", repo, .{ .scope = .file, .path = "staged.txt" });
    try expect(!try s.exists("work/staged.txt"));
    try expectEqual(0, staged.status.changes.len);

    try s.write("work/a.txt", "changed again\n");
    try s.write("work/folder/deep.txt", "deep\n");
    const all = try s.call(.@"Op.DiscardChanges", repo, .{ .scope = .all });
    try expectEqual(0, all.status.changes.len);
    try expectEqualStrings("a\n", try s.read("work/a.txt"));
    try expect(!try s.exists("work/folder"));

    // Single lines can't be discarded yet, and nothing is thrown away for trying.
    try s.write("work/a.txt", "kept\n");
    const lines: t.DiscardRequest = .{ .scope = .lines, .path = "a.txt", .from = 1, .to = 1 };
    const cause = try s.expectFailure(.@"Op.DiscardChanges", repo, lines);
    try expect(std.mem.find(u8, cause, "not implemented") != null);
    try expectEqualStrings("kept\n", try s.read("work/a.txt"));
}

test "ignoring a path adds a line to .gitignore" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/build/out.o", "o\n");
    try s.write("work/debug.log", "log\n");
    try s.write("work/trace.log", "log\n");

    const one = try s.call(.@"Op.IgnorePath", repo, .{ .pattern = "build/out.o" });
    try expectEqualStrings("build/out.o\n", try s.read("work/.gitignore"));
    try expectEqual(3, one.status.changes.len);
    // A file that doesn't end with a line end gets one before the next pattern.
    try s.write("work/.gitignore", "build/out.o");
    const logs = try s.call(.@"Op.IgnorePath", repo, .{ .pattern = "*.log" });
    try expectEqualStrings("build/out.o\n*.log\n", try s.read("work/.gitignore"));
    try expectChanges(&.{.{ .path = ".gitignore", .kind = .new }}, logs.status.changes);
}

test "the history comes in pages, with the tags of its commits" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    _ = try s.git("work", &.{ "tag", "v1" });
    _ = try s.git("work", &.{ "tag", "first" });
    try s.commitFile("work", "a.txt", "2\n", "Second, with: punctuation");
    try s.commitFile("work", "a.txt", "3\n", "Third");

    const page = try s.call(.@"Op.LoadHistory", repo, .{ .offset = 1, .limit = 1 });
    try expectEqual(3, page.total);
    try expectEqual(1, page.commits.len);
    try expectEqualStrings("Second, with: punctuation", page.commits[0].summary);
    try expectEqual(40, page.commits[0].sha.len);
    try expectEqual(0, page.commits[0].tags.len);
    // The status that comes with a page holds the first page.
    try expectEqual(3, page.status.?.commits.len);
    try expectEqualStrings("Third", page.status.?.commits[0].summary);
    try expectEqualStrings(page.commits[0].sha, page.status.?.commits[1].sha);

    const rest = try s.call(.@"Op.LoadHistory", repo, .{ .offset = 2, .limit = 50 });
    try expectEqual(1, rest.commits.len);
    try expectEqualStrings("First", rest.commits[0].summary);
    try expectEqual(2, rest.commits[0].tags.len);
    try expectEqualStrings("first", rest.commits[0].tags[0]);
    try expectEqualStrings("v1", rest.commits[0].tags[1]);
    const beyond = try s.call(.@"Op.LoadHistory", repo, .{ .offset = 3, .limit = 50 });
    try expectEqual(0, beyond.commits.len);
    try expect(beyond.status.?.version > rest.status.?.version);
}

test "the status knows a stash, a detached HEAD, a merge that waits and its conflicts" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "feature/x" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on the branch");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");

    try s.write("work/a.txt", "stashed\n");
    _ = try s.git("work", &.{ "stash", "--quiet" });
    const stashed = (try s.call(.@"Op.LoadHistory", repo, .{ .offset = 0, .limit = 1 })).status.?;
    try expect(stashed.stash);
    try expectEqual(0, stashed.changes.len);
    try expectEqual(2, stashed.branches.len);
    try expectEqualStrings("feature/x", stashed.branches[0]);
    try expectEqualStrings("main", stashed.defaultBranch);
    try expectEqual(0, stashed.published.len);

    try s.gitFails("work", &.{ "merge", "--quiet", "feature/x" });
    const merging = (try s.call(.@"Op.LoadHistory", repo, .{ .offset = 0, .limit = 1 })).status.?;
    try expectEqual(.merge, merging.operation.?);
    try expectEqual(1, merging.conflicts.len);
    try expectEqualStrings("a.txt", merging.conflicts[0]);
    try expectChanges(&.{.{ .path = "a.txt", .kind = .modified }}, merging.changes);

    // The merge is committed with the index as it is resolved.
    try s.write("work/a.txt", "both\n");
    const merged = try s.call(.@"Op.Commit", repo, .{
        .summary = "Merge feature/x",
        .description = "",
        .paths = &.{"a.txt"},
        .allowEmpty = false,
        .options = &.{},
    });
    try expectEqual(null, merged.status.operation);
    try expectEqual(0, merged.status.conflicts.len);
    try expectEqual(4, merged.status.totalCommits);
    try expectEqualStrings("1\n", try s.git("work", &.{ "rev-list", "--count", "--merges", "HEAD" }));

    _ = try s.git("work", &.{ "checkout", "--quiet", "--detach", "HEAD~1" });
    const detached = (try s.call(.@"Op.LoadHistory", repo, .{ .offset = 0, .limit = 1 })).status.?;
    try expectEqualStrings("HEAD", detached.branch);
    try expectEqual(2, detached.branches.len);
    try expectEqual(2, detached.totalCommits);
}

test "an executor acts on the repository of its subject, and on no repository around it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const outer = try s.init("outer");
    try s.commitFile("outer", "a.txt", "a\n", "Add a");
    // A folder inside a working tree that is no repository of its own, as one that was deleted and made again.
    try s.write("outer/inner/file.txt", "x\n");
    const inner = try s.path("outer/inner");
    const cause = try s.expectFailure(.@"Op.DiscardChanges", inner, .{ .scope = .all });
    try expect(std.mem.find(u8, cause, "not a git repository") != null);
    try expect(try s.exists("outer/inner/file.txt"));
    _ = try s.expectFailure(.@"Op.SwitchRepository", null, .{ .repository = inner });
    _ = try s.expectFailure(.@"Op.Commit", try s.path("nowhere"), .{
        .summary = "x",
        .description = "",
        .paths = &.{},
        .allowEmpty = true,
        .options = &.{},
    });
    try expectEqualStrings("no repository is open", try s.expectFailure(.@"Op.UndoCommit", null, {}));
    try expectEqual(1, (try s.call(.@"Op.LoadHistory", outer, .{ .offset = 0, .limit = 1 })).total);
}

// ---- the app's state ----

test "the first start has no state; the onboarding writes git's config and is remembered" {
    const s = try Sandbox.create();
    defer s.destroy();
    const fresh = try s.call(.@"Op.LoadAppState", null, {});
    try expect(!fresh.welcomeCompleted);
    try expectEqual(.{ 0, 0 }, .{ fresh.repositories.len, fresh.aliases.len });
    try expectEqual(null, fresh.current);
    try expectEqual(null, fresh.status);
    try expectEqual(null, fresh.identity);
    try expect(!try s.exists("state/state.json")); // reading writes nothing

    try s.call(.@"Op.CompleteWelcome", null, .{ .name = "Grace Hopper", .email = "grace@example.com" });
    try expect(std.mem.find(u8, try s.read(sandbox.global_config), "name = Grace Hopper") != null);
    try s.restart();
    const welcomed = try s.call(.@"Op.LoadAppState", null, {});
    try expect(welcomed.welcomeCompleted);
    try expectEqualStrings("Grace Hopper", welcomed.identity.?.name);
    try expectEqualStrings("grace@example.com", welcomed.identity.?.email);

    try s.call(.@"Op.SaveAppSettings", null, .{ .name = "Grace B. Hopper", .email = "grace@example.com" });
    try expectEqualStrings("Grace B. Hopper", (try s.call(.@"Op.LoadAppState", null, {})).identity.?.name);
}

test "the repositories, the current one and the aliases survive a restart" {
    const s = try Sandbox.create();
    defer s.destroy();
    const one = try s.init("one");
    const two = try s.init("two");
    try s.commitFile("two", "a.txt", "a\n", "Add a");
    _ = try s.call(.@"Op.AddLocalRepository", null, .{ .path = one });
    _ = try s.call(.@"Op.AddLocalRepository", one, .{ .path = two });
    _ = try s.call(.@"Op.AddLocalRepository", two, .{ .path = two }); // twice is once
    _ = try s.call(.@"Op.SetRepositoryAlias", two, .{ .repository = one, .alias = "first" });
    _ = try s.call(.@"Op.SaveDiffSettings", two, .{ .layout = .split, .hideWhitespace = true });

    try s.restart();
    const loaded = try s.call(.@"Op.LoadAppState", null, {});
    try expectEqual(2, loaded.repositories.len);
    try expectEqualStrings(one, loaded.repositories[0]);
    try expectEqualStrings(two, loaded.current.?);
    try expectEqualStrings(two, loaded.status.?.repository.?);
    try expectEqual(1, loaded.status.?.totalCommits);
    try expectEqual(1, loaded.aliases.len);
    try expectEqualStrings("first", loaded.aliases[0].alias);
    try expect(std.mem.find(u8, try s.read("state/state.json"), "\"split\"") != null);

    const switched = try s.call(.@"Op.SwitchRepository", two, .{ .repository = one });
    try expectEqualStrings(one, switched.repository);
    try expectEqual(0, switched.status.totalCommits);
    try s.restart();
    try expectEqualStrings(one, (try s.call(.@"Op.LoadAppState", null, {})).current.?);

    // Forgetting the current repository makes the other one current, with its status.
    const forget: t.RemoveRepositoryRequest = .{ .repository = one, .moveToTrash = false, .current = two };
    const removed = try s.call(.@"Op.RemoveRepository", one, forget);
    try expectEqualStrings(two, removed.status.?.repository.?);
    try s.restart();
    const left = try s.call(.@"Op.LoadAppState", null, {});
    try expectEqual(1, left.repositories.len);
    try expectEqual(0, left.aliases.len);
    try expectEqualStrings(two, left.current.?);
    try expect(try s.exists("one/.git")); // forgotten, not deleted

    const none = try s.call(.@"Op.RemoveRepository", two, .{ .repository = two, .moveToTrash = false });
    try expectEqual(null, none.status);
    try expectEqual(0, (try s.call(.@"Op.LoadAppState", null, {})).repositories.len);
    _ = try s.expectFailure(.@"Op.RemoveRepository", null, .{ .repository = one, .moveToTrash = true });
}

test "a repository that is gone stays in the list, and another one opens" {
    const s = try Sandbox.create();
    defer s.destroy();
    const one = try s.init("one");
    const two = try s.init("two");
    _ = try s.call(.@"Op.AddLocalRepository", null, .{ .path = one });
    _ = try s.call(.@"Op.AddLocalRepository", one, .{ .path = two });
    try s.remove("two");
    try s.restart();
    const loaded = try s.call(.@"Op.LoadAppState", null, {});
    try expectEqual(2, loaded.repositories.len);
    try expectEqualStrings(one, loaded.current.?);
    try expectEqualStrings(one, loaded.status.?.repository.?);

    try s.remove("one");
    const nothing = try s.call(.@"Op.LoadAppState", null, {});
    try expectEqual(2, nothing.repositories.len);
    try expectEqual(null, nothing.current);
    try expectEqual(null, nothing.status);
}

test "a state file that is not GitDesk's fails the start, and one of another version reads" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.write("state/state.json", "not json");
    const cause = try s.expectFailure(.@"Op.LoadAppState", null, {});
    try expect(std.mem.find(u8, cause, "state") != null);
    // The file is read again on the next try.
    try s.write("state/state.json", "{\"welcomeCompleted\": true, \"somethingNew\": [1, 2]}");
    const loaded = try s.call(.@"Op.LoadAppState", null, {});
    try expect(loaded.welcomeCompleted);
    try expectEqual(0, loaded.repositories.len);
}

test "a created repository has a README and a first commit, if it is asked for" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.call(.@"Op.CompleteWelcome", null, .{ .name = "Ada Lovelace", .email = "ada@example.com" });
    const with = try s.call(.@"Op.CreateRepository", null, .{
        .path = try s.path("projects/engine"),
        .description = "An analytical engine",
        .readme = true,
    });
    try expectEqualStrings(try s.path("projects/engine"), with.repository);
    try expectEqualStrings("# engine\n\nAn analytical engine\n", try s.read("projects/engine/README.md"));
    try expectEqual(1, with.status.totalCommits);
    try expectEqualStrings("Initial commit", with.status.commits[0].summary);
    try expectEqual(0, with.status.changes.len);
    try expectEqualStrings("main", with.status.branch);

    const without = try s.call(.@"Op.CreateRepository", with.repository, .{
        .path = try s.path("projects/empty"),
        .description = "",
        .readme = false,
    });
    try expectEqual(0, without.status.totalCommits);
    try expect(!try s.exists("projects/empty/README.md"));

    const cause = try s.expectFailure(.@"Op.CreateRepository", null, .{
        .path = try s.path("projects/engine"),
        .description = "",
        .readme = false,
    });
    try expect(std.mem.find(u8, cause, "already holds a repository") != null);
    const state = try s.call(.@"Op.LoadAppState", null, {});
    try expectEqual(2, state.repositories.len);
    try expectEqualStrings(without.repository, state.current.?);
}

/// Expects `job` to have reported progress, the last report at 100% of a phase git names.
fn expectProgress(comptime op: sandbox.M.Operation, job: *const sandbox.Host.TestJob(op)) !void {
    const reported = job.reported.items;
    errdefer for (reported) |p| std.debug.print("  {?s} {?d}\n", .{ p.phase, p.percent });
    try expect(reported.len != 0);
    for (reported) |p| try expect(p.phase.?.len != 0 and p.percent.? >= 0 and p.percent.? <= 100);
    try expectEqual(100, reported[reported.len - 1].percent.?);
}

test "fetch, pull and push report the progress git prints" {
    const s = try Sandbox.create();
    defer s.destroy();
    // A bare repository as the remote, and two clones of it.
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    const origin = try s.path("origin.git");
    _ = try s.git("", &.{ "clone", "--quiet", origin, "other" });
    try s.identify("other");
    try s.commitFile("other", "a.txt", "a\n", "Add a");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    _ = try s.git("", &.{ "clone", "--quiet", origin, "work" });
    try s.identify("work");
    const repo = try s.path("work");
    const main: t.Branch = .{ .branch = "main" };

    // Push: git writes the objects of the commit to the remote.
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    const push = s.job(.@"Op.Push", repo, main);
    const pushed = try s.runJob(.@"Op.Push", push);
    try expectEqual(.{ 0, 0 }, .{ pushed.status.ahead, pushed.status.behind });
    try expectProgress(.@"Op.Push", push);
    try expectEqualStrings("Add b\n", try s.git("origin.git", &.{ "log", "-1", "--format=%s", "main" }));

    // Someone else pushes: a fetch receives the commit, a pull merges it.
    _ = try s.git("other", &.{ "pull", "--quiet", "--no-rebase", "origin", "main" });
    try s.commitFile("other", "c.txt", "c\n", "Add c");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    const fetch = s.job(.@"Op.Fetch", repo, main);
    const fetched = try s.runJob(.@"Op.Fetch", fetch);
    try expectEqual(.{ 0, 1 }, .{ fetched.status.ahead, fetched.status.behind });
    try expectProgress(.@"Op.Fetch", fetch);

    try s.commitFile("other", "d.txt", "d\n", "Add d");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    const pull = s.job(.@"Op.Pull", repo, main);
    const pulled = try s.runJob(.@"Op.Pull", pull);
    try expectEqual(.{ 0, 0 }, .{ pulled.status.ahead, pulled.status.behind });
    try expect(try s.exists("work/d.txt"));
    try expectProgress(.@"Op.Pull", pull);

    // A fetch whose request was cancelled runs no git command, and fails as `Cancelled`.
    const cancelled = s.job(.@"Op.Fetch", repo, main);
    cancelled.cancel(try s.executor(.@"Op.Fetch"));
    try std.testing.expectError(error.OpFailed, s.runJob(.@"Op.Fetch", cancelled));
    try expectEqual(.Cancelled, s.failure.?.name);
    try expectEqual(0, cancelled.reported.items.len);
}

test "a child of the core gets the variables of the settings, those GitDesk sets, and nothing else" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    // `env` in the place of git prints what it was started with.
    const env_program = "/usr/bin/env";
    std.Io.Dir.cwd().access(s.io, env_program, .{ .execute = true }) catch return error.SkipZigTest;
    var printer: sandbox.exec.git.Git = try .init(s.gpa, env_program, s.git_environment);
    defer printer.deinit();
    var run: sandbox.exec.git.Run = .{ .git = &printer, .io = s.io, .arena = s.arena(), .cwd = s.root };

    const expected = [_][2][]const u8{
        // What GitDesk sets on purpose.
        .{ "GIT_TERMINAL_PROMPT", "0" },
        .{ "LC_ALL", "C" },
        .{ "LANGUAGE", "C" },
        .{ "GIT_PAGER", "cat" },
        .{ "GIT_EDITOR", "true" },
        .{ "GIT_MERGE_AUTOEDIT", "no" },
        // What the settings of the sandbox name.
        .{ "PATH", s.git_environment.searchPath.? },
        .{ "HOME", try s.path("home") },
        .{ "XDG_CONFIG_HOME", try s.path("home/.config") },
        .{ "TMPDIR", s.root },
    };
    try expectVariables(&expected, try run.out(&.{}));

    // In a repository, git looks for none above its working tree.
    var repository = try printer.confinedTo(s.gpa, try s.path("work"));
    defer repository.deinit();
    var confined = run.confined(s.root, &repository);
    const ceiling = expected ++ [_][2][]const u8{.{ "GIT_CEILING_DIRECTORIES", s.root }};
    try expectVariables(&ceiling, try confined.out(&.{}));
}

/// `printed`, as `env` prints it, holds `expected` and nothing else.
fn expectVariables(expected: []const [2][]const u8, printed: []const u8) !void {
    var count: usize = 0;
    var lines = std.mem.tokenizeScalar(u8, printed, '\n');
    while (lines.next()) |line| : (count += 1) {
        const eq = std.mem.findScalar(u8, line, '=').?;
        const known = for (expected) |pair| {
            if (std.mem.eql(u8, pair[0], line[0..eq])) break pair;
        } else {
            std.debug.print("a child got {s}\n", .{line});
            return error.UnexpectedVariable;
        };
        try expectEqualStrings(known[1], line[eq + 1 ..]);
    }
    try expectEqual(expected.len, count);
}

test "a git that is not at the path the settings name is not found" {
    const s = try Sandbox.create();
    defer s.destroy();
    var missing: sandbox.exec.git.Git = try .init(s.gpa, try s.path("nowhere/git"), s.git_environment);
    defer missing.deinit();
    var run: sandbox.exec.git.Run = .{ .git = &missing, .io = s.io, .arena = s.arena(), .cwd = s.root };
    try std.testing.expectError(error.GitNotFound, run.out(&.{"--version"}));
    try expect(std.mem.find(u8, run.cause, "nowhere") != null);
    // A folder that is missing is not git that is.
    var elsewhere = run.in(try s.path("gone"));
    try std.testing.expectError(error.GitFailed, elsewhere.out(&.{"--version"}));
    try expect(std.mem.find(u8, elsewhere.cause, "doesn't exist") != null);

    // An executor fails as `Git.Failed`, with the same cause.
    const repo = try s.init("work");
    s.executors.destroy();
    var options = s.options();
    options.git = try s.path("nowhere/git");
    s.executors = try sandbox.exec.Executors.create(s.gpa, options);
    const cause = try s.expectFailure(.@"Op.RefreshStatus", repo, .{});
    try expect(std.mem.find(u8, cause, "nowhere") != null);
}
