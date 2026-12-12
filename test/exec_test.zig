//! The executors against real git: each test makes repositories in a
//! temporary folder (sandbox.zig) and runs the executor of each effect on
//! them the way a host does, one effect after the other as the app core asks
//! for them.

const std = @import("std");
const builtin = @import("builtin");
const sandbox = @import("sandbox.zig");
const app_lines = @import("gitdesk_app").lines;
const app_texts = @import("gitdesk_app").texts;
const Sandbox = sandbox.Sandbox;
const t = sandbox.t;
const expectChanges = sandbox.expectChanges;
const expectFiles = sandbox.expectFiles;
const expectSays = sandbox.expectSays;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualDeep = std.testing.expectEqualDeep;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectEqualSlices = std.testing.expectEqualSlices;

/// Twenty lines, so that a change of one of them leaves lines no diff shows.
const ten_lines = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n14\n15\n16\n17\n18\n19\n20\n";

/// A commit with `summary` and nothing else to it.
/// The read of the diff of `of`: its changes and the context around them, white space shown.
fn plainDiff(of: t.DiffOf) t.DiffRequest {
    return .{ .extent = .{ .plain = of } };
}

/// The read of the diff of `of` with the whole file, white space shown.
fn wholeDiff(of: t.DiffOf) t.DiffRequest {
    return .{ .extent = .{ .wholeFile = of } };
}

/// The read of the diff of `of` with the lines `shown` beside its changes, white space shown.
fn expandedDiff(of: t.DiffOf, shown: []const t.LineSpan) t.DiffRequest {
    return .{ .extent = .{ .expanded = .{ .of = of, .shown = shown } } };
}

const message = sandbox.message;

test "a repository without a commit has a branch, its changes and no history" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("fresh");
    try s.write("fresh/notes.txt", "hello\n");
    try s.write("fresh/src/main.zig", "pub fn main() void {}\n");

    // A folder inside the working tree names the repository around it.
    const top = try s.call(.@"Git.TopLevel", null, .{ .path = try s.path("fresh/src") });
    try expectEqualStrings(repo, top.path);
    const status = try s.status(repo);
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
        .{ .path = "notes.txt", .kind = .untracked },
        .{ .path = "src/main.zig", .kind = .untracked },
    }, status.changes);

    // The first commit of a repository: the index is emptied, the file added and committed.
    const committed = try s.commit(repo, message("Add notes"), &.{"notes.txt"});
    try expectEqual(2, committed.version);
    try expectChanges(&.{.{ .path = "src/main.zig", .kind = .untracked }}, committed.changes);
    try expectEqual(1, committed.totalCommits);
    try expectEqualStrings("Add notes", committed.commits[0].summary);
    try expect(!committed.commits[0].pushed);
}

test "a folder that is no repository has no top and no status" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.write("plain/file.txt", "x\n");
    const cause = try s.expectFailure(.@"Git.TopLevel", null, .{ .path = try s.path("plain") });
    try expect(std.mem.find(u8, cause, "not a git repository") != null);
    const gone = try s.expectFailure(.@"Git.TopLevel", null, .{ .path = try s.path("nowhere") });
    try expectSays(gone, "nowhere: it doesn't exist");
    // A status is of a repository GitDesk knows: one whose folder holds none is missing (ADR 0165).
    const plain = try s.path("plain");
    _ = try s.expectError(.@"Git.Status", .@"Repository.Missing", null, .{ .worktree = plain, .repository = plain });
    const state = try s.call(.@"State.Read", null, {});
    try expectEqual(0, state.repositories.len);
}

test "Git.Locate finds the working tree of a folder or a file, a branch and a commit there" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    const head = try s.git("work", &.{ "rev-parse", "HEAD" });
    _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    const on_topic = std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.write("work/src/x.txt", "x\n");

    // A file names the repository around its folder; a folder in none, or none at all, is in none.
    const found = try s.call(.@"Git.Locate", null, .{ .path = try s.path("work/src/x.txt") });
    try expectEqualStrings(repo, found.top.?);
    try expectEqual(null, found.main);
    // A file looked for is named from the top; a folder is no file.
    const file = try s.call(.@"Git.Locate", null, .{ .path = try s.path("work/src/x.txt"), .look = .file });
    try expectEqualStrings("src/x.txt", file.file.?);
    const top_file = try s.call(.@"Git.Locate", null, .{ .path = try s.path("work/a.txt"), .look = .file });
    try expectEqualStrings("a.txt", top_file.file.?);
    try expectEqual(null, (try s.call(.@"Git.Locate", null, .{ .path = try s.path("work/src"), .look = .file })).file);
    try s.write("plain/file.txt", "x\n");
    try expectEqual(null, (try s.call(.@"Git.Locate", null, .{ .path = try s.path("plain") })).top);
    try expectEqual(null, (try s.call(.@"Git.Locate", null, .{ .path = try s.path("nowhere") })).top);

    // A branch is there or not.
    try expect((try s.call(.@"Git.Locate", null, .{ .path = repo, .look = .branch, .ref = "topic" })).branch);
    try expect(!(try s.call(.@"Git.Locate", null, .{ .path = repo, .look = .branch, .ref = "nope" })).branch);

    // A revision of HEAD's history; one of another branch, with the branches that hold it; none.
    const back = try s.call(.@"Git.Locate", null, .{ .path = repo, .look = .commit, .ref = "HEAD~1" });
    try expect(back.inHead);
    try expect(!std.mem.eql(u8, std.mem.trimEnd(u8, head, "\n"), back.sha.?));
    const elsewhere = try s.call(.@"Git.Locate", null, .{ .path = repo, .look = .commit, .ref = on_topic[0..7] });
    try expectEqualStrings(on_topic, elsewhere.sha.?);
    try expect(!elsewhere.inHead);
    try expectEqual(1, elsewhere.holders.len);
    try expectEqualStrings("topic", elsewhere.holders[0]);
    const none = try s.call(.@"Git.Locate", null, .{ .path = repo, .look = .commit, .ref = "no-such-thing" });
    try expectEqual(null, none.sha);
    // A revision that reads as an option is a revision, and names none.
    const option = try s.call(.@"Git.Locate", null, .{ .path = repo, .look = .commit, .ref = "--all" });
    try expectEqual(null, option.sha);

    // A linked worktree names its main one.
    const tree = try s.path("trees/topic");
    _ = try s.git("work", &.{ "worktree", "add", "--quiet", tree, "topic" });
    const linked = try s.call(.@"Git.Locate", null, .{ .path = tree });
    try expectEqualStrings(repo, linked.main.?);
}

test "the command line tool is linked, a link of GitDesk's made again, and another's file left" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.write("app/GitDesk.app/Contents/Helpers/gitdesk", "tool\n");
    const tool = try s.path("app/GitDesk.app/Contents/Helpers/gitdesk");
    // The folder of the link is made.
    const link = try s.path("bin/gitdesk");
    const made = try s.call(.@"CommandLineTool.Install", null, .{ .tool = tool, .link = link });
    try expect(made.installed);
    try expectEqualStrings("tool\n", try s.read("bin/gitdesk"));
    // A link into a GitDesk.app elsewhere is made again, to this one.
    try s.remove("bin/gitdesk");
    try std.Io.Dir.cwd().symLink(s.io, "/Applications/GitDesk.app/Contents/Helpers/gitdesk", link, .{});
    try expect((try s.call(.@"CommandLineTool.Install", null, .{ .tool = tool, .link = link })).installed);
    try expectEqualStrings("tool\n", try s.read("bin/gitdesk"));
    // A link of another's stays, and says where it points; so does a file.
    try s.remove("bin/gitdesk");
    try std.Io.Dir.cwd().symLink(s.io, "/opt/other/gitdesk", link, .{});
    const other = try s.call(.@"CommandLineTool.Install", null, .{ .tool = tool, .link = link });
    try expect(!other.installed);
    try expectEqualStrings("/opt/other/gitdesk", other.linksTo.?);
    try s.remove("bin/gitdesk");
    try s.write("bin/gitdesk", "mine\n");
    const file = try s.call(.@"CommandLineTool.Install", null, .{ .tool = tool, .link = link });
    try expect(!file.installed);
    try expectEqual(null, file.linksTo);
    try expectEqualStrings("mine\n", try s.read("bin/gitdesk"));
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

    const before = try s.status(repo);
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "b.txt", .kind = .modified },
        .{ .path = "old name.txt", .kind = .deleted },
        .{ .path = "new file.txt", .kind = .untracked },
    }, before.changes);

    var request = message("Change a, add and delete a file");
    request.description = "The body\nof the message.";
    request.options = &.{.signedOffBy};
    const committed = try s.commit(repo, request, &.{ "a.txt", "new file.txt", "old name.txt" });
    try expectChanges(&.{.{ .path = "b.txt", .kind = .modified }}, committed.changes);
    try expectEqual(4, committed.totalCommits);
    try expect(committed.version > before.version);
    try expectEqualStrings("Change a, add and delete a file", committed.commits[0].summary);
    const log = try s.git("work", &.{ "log", "-1", "--format=%B" });
    try expect(std.mem.find(u8, log, "\n\nThe body\nof the message.\n") != null);
    try expect(std.mem.find(u8, log, "Signed-off-by: Ada Lovelace <ada@example.com>") != null);
    const files = try s.git("work", &.{ "show", "--format=", "--name-status", "HEAD" });
    try expectEqualStrings("M\ta.txt\nA\tnew file.txt\nD\told name.txt\n", files);

    // A commit of nothing fails with what git says, unless it may be empty.
    try s.call(.@"Git.ResetIndex", repo, .{});
    const cause = try s.expectFailure(.@"Git.Commit", repo, message("Nothing"));
    try expectSays(cause, "no changes added to commit");
    var empty = message("Nothing");
    empty.allowEmpty = true;
    const after = try s.commit(repo, empty, &.{});
    try expectEqual(5, after.totalCommits);
    try expectChanges(&.{.{ .path = "b.txt", .kind = .modified }}, after.changes);
}

test "the index of one file is set back, on a branch with a commit and on one without" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/a.txt", "a\n");
    _ = try s.git("work", &.{ "add", "--", "a.txt" });
    try s.call(.@"Git.ResetIndex", repo, .{ .path = "a.txt" });
    try expectEqualStrings("?? a.txt\n", try s.git("work", &.{ "status", "--porcelain" }));
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.write("work/b.txt", "changed\n");
    _ = try s.git("work", &.{ "add", "--", "a.txt", "b.txt" });
    try s.call(.@"Git.ResetIndex", repo, .{ .path = "b.txt" });
    try expectEqualStrings("A  a.txt\n M b.txt\n", try s.git("work", &.{ "status", "--porcelain" }));
}

test "amending replaces the last commit, and undoing a commit brings its changes back" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/b.txt", "b\n");
    const committed = try s.commit(repo, message("Add b"), &.{"b.txt"});
    try expectEqual(2, committed.totalCommits);

    try s.write("work/c.txt", "c\n");
    var amend = message("Add b and c");
    amend.amend = true;
    const amended = try s.commit(repo, amend, &.{"c.txt"});
    try expectEqual(2, amended.totalCommits);
    try expectEqualStrings("Add b and c", amended.commits[0].summary);
    try expect(!std.mem.eql(u8, amended.commits[0].sha, committed.commits[0].sha));
    try expectEqual(0, amended.changes.len);

    try s.call(.@"Git.ResetSoft", repo, {});
    const undone = try s.status(repo);
    try expectEqual(1, undone.totalCommits);
    try expectEqualStrings("Add a", undone.commits[0].summary);
    try expectChanges(&.{
        .{ .path = "b.txt", .kind = .added },
        .{ .path = "c.txt", .kind = .added },
    }, undone.changes);

    // The first commit has nothing before it to go back to.
    const cause = try s.expectFailure(.@"Git.ResetSoft", repo, {});
    try expectSays(cause, "ambiguous argument 'HEAD~1': unknown revision");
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
    const modified = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "a.txt" } }));
    try expectEqualStrings("a.txt", modified.path.?);
    try expect(modified.canExpand());
    try expectEqual(.text, modified.content);
    // One hunk: the changed line with three lines of context on each side.
    try expectEqual(1, modified.hunks.len);
    const hunk = modified.hunks[0];
    try expectEqualStrings("@@ -7,7 +7,7 @@", hunk.header);
    try expectEqual(.{ 7, 7, 7, 7 }, .{ hunk.oldStart, hunk.oldLines, hunk.newStart, hunk.newLines });
    try expectEqual(.{ true, true }, .{ hunk.growsUp, hunk.growsDown });
    try expectEqual(8, hunk.lines.len);
    try expectEqual(.{ .context, 7, 7 }, .{ hunk.lines[0].kind, hunk.lines[0].oldLine, hunk.lines[0].newLine });
    try expectEqualStrings("7", hunk.lines[0].text);
    try expectEqual(.{ .removed, 10, null }, .{ hunk.lines[3].kind, hunk.lines[3].oldLine, hunk.lines[3].newLine });
    try expectEqualStrings("10", hunk.lines[3].text);
    try expectEqual(.{ .added, null, 10 }, .{ hunk.lines[4].kind, hunk.lines[4].oldLine, hunk.lines[4].newLine });
    try expectEqualStrings("ten", hunk.lines[4].text);
    try expectEqual(13, hunk.lines[7].newLine.?);

    // Expanded upwards by some lines: the hunk begins earlier, and lines are still left.
    const up = try s.call(.@"Git.Diff", repo, expandedDiff(.{ .working = .{ .path = "a.txt" } }, &.{
        .{ .from = 4, .to = 13 },
    }));
    try expectEqual(.{ true, true }, .{ up.hunks[0].growsUp, up.hunks[0].growsDown });
    try expectEqual(1, up.hunks.len);
    try expectEqualStrings("@@ -4,10 +4,10 @@", up.hunks[0].header);
    try expectEqualStrings("4", up.hunks[0].lines[0].text);
    try expectEqual(11, up.hunks[0].lines.len);
    // Up to the first line there is nothing left to show.
    const top = try s.call(.@"Git.Diff", repo, expandedDiff(.{ .working = .{ .path = "a.txt" } }, &.{
        .{ .from = 1, .to = 40 },
    }));
    try expect(!top.canExpand());
    try expectEqualStrings("@@ -1,20 +1,20 @@", top.hunks[0].header);

    // Expanded to the whole file, it shows them all.
    const whole = try s.call(.@"Git.Diff", repo, wholeDiff(.{ .working = .{ .path = "a.txt" } }));
    try expect(!whole.canExpand());
    try expectEqual(21, whole.hunks[0].lines.len);

    // A file that is new is shown whole, and a binary file has no lines.
    const new = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "new.txt" } }));
    try expectEqualStrings("new.txt", new.path.?);
    try expect(!new.canExpand());
    try expectEqual(2, new.hunks[0].lines.len);
    try expectEqual(.{ .added, 2, true }, .{
        new.hunks[0].lines[1].kind, new.hunks[0].lines[1].newLine.?, new.hunks[0].lines[1].noNewline,
    });
    const binary = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "image.bin" } }));
    try expect(!binary.canExpand());
    try expectEqual(.binary, binary.content);
    try expectEqual(0, binary.hunks.len);

    // The diff of a commit is of all its files and has no lines; that of a file of it has.
    const head = std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    const commit = try s.call(.@"Git.Diff", repo, plainDiff(.{ .commits = .{ .shas = &.{head} } }));
    try expectEqual(null, commit.path);
    try expectEqual(0, commit.hunks.len);
    const file = try s.call(.@"Git.Diff", repo, plainDiff(.{ .commit = .{ .shas = &.{head}, .path = "a.txt" } }));
    try expectEqualStrings("a.txt", file.path.?);
    try expectEqual(20, file.hunks[0].lines.len);

    const cause = try s.expectFailure(.@"Git.Diff", repo, plainDiff(.{ .commits = .{ .shas = &.{"0000000"} } }));
    try expectSays(cause, "bad revision '0000000'");
    const nowhere: t.DiffRequest = plainDiff(.{ .working = .{ .path = "a.txt" } });
    try expectEqualStrings("no repository is open", try s.expectFailure(.@"Git.Diff", null, nowhere));
}

/// The lines 1 to `count`, each its number, with those of `changed` as words, and a line break
/// after the last where `ends_line`.
fn numbered(s: *Sandbox, count: u32, changed: []const u32, ends_line: bool) ![]const u8 {
    var text: std.ArrayList(u8) = .empty;
    const a = s.arena();
    for (1..count + 1) |n| {
        const word = for (changed) |c| {
            if (c == n) break true;
        } else false;
        try text.appendSlice(a, try a.print("{s}{d}", .{ if (word) "line " else "", n }));
        if (n != count or ends_line) try text.append(a, '\n');
    }
    return text.items;
}

/// The hunks of the plain diff of the file `path` of the working tree, each with whether it
/// grows up and down.
fn growthOf(s: *Sandbox, repo: []const u8, path: []const u8) ![]const [2]bool {
    const read = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = path } }));
    const out = try s.arena().alloc([2]bool, read.hunks.len);
    for (out, read.hunks) |*grows, hunk| grows.* = .{ hunk.growsUp, hunk.growsDown };
    return out;
}

test "a hunk says whether it grows up and down: to the first line, the last, and the hunk beside it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    for ([_][]const u8{ "top.txt", "bottom.txt", "end.txt", "gap.txt" }) |file| {
        try s.commitFile("work", file, try numbered(s, 40, &.{}, true), file);
    }
    try s.commitFile("work", "open.txt", try numbered(s, 20, &.{}, false), "Without a line break at its end");

    // A change at the first line grows down alone; one at the last, up alone.
    try s.write("work/top.txt", try numbered(s, 40, &.{1}, true));
    try expectEqualSlices([2]bool, &.{.{ false, true }}, try growthOf(s, repo, "top.txt"));
    try s.write("work/bottom.txt", try numbered(s, 40, &.{40}, true));
    try expectEqualSlices([2]bool, &.{.{ true, false }}, try growthOf(s, repo, "bottom.txt"));
    // Three lines of context after the change, the last of the file: git reads it with four to
    // tell. So does a commit of it.
    try s.write("work/end.txt", try numbered(s, 40, &.{37}, true));
    try expectEqualSlices([2]bool, &.{.{ true, false }}, try growthOf(s, repo, "end.txt"));
    _ = try s.git("work", &.{ "commit", "-qam", "Change the end" });
    const head = std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    const of_commit: t.DiffOf = .{ .commit = .{ .shas = &.{head}, .path = "end.txt" } };
    const commit = try s.call(.@"Git.Diff", repo, plainDiff(of_commit));
    try expectEqual(.{ true, false }, .{ commit.hunks[0].growsUp, commit.hunks[0].growsDown });
    // A last line without a line break ends the file, three lines of context after the change.
    try s.write("work/open.txt", try numbered(s, 20, &.{17}, false));
    try expectEqualSlices([2]bool, &.{.{ true, false }}, try growthOf(s, repo, "open.txt"));

    // Two hunks with eight lines between them: each grows both ways. The first grown down meets
    // the second, and they are one, which grows both ways still.
    try s.write("work/gap.txt", try numbered(s, 40, &.{ 5, 20 }, true));
    try expectEqualSlices([2]bool, &.{ .{ true, true }, .{ true, true } }, try growthOf(s, repo, "gap.txt"));
    const gap: t.DiffOf = .{ .working = .{ .path = "gap.txt" } };
    const met = try s.call(.@"Git.Diff", repo, expandedDiff(gap, &.{
        .{ .from = 2, .to = 28 },
        .{ .from = 17, .to = 23 },
    }));
    try expectEqual(1, met.hunks.len);
    try expectEqualStrings("@@ -2,27 +2,27 @@", met.hunks[0].header);
    try expectEqual(.{ true, true }, .{ met.hunks[0].growsUp, met.hunks[0].growsDown });
    // Grown to the first line and the last, it grows no way.
    const every: []const t.LineSpan = &.{.{ .from = 1, .to = 40 }};
    const all = try s.call(.@"Git.Diff", repo, expandedDiff(gap, every));
    try expectEqual(.{ false, false }, .{ all.hunks[0].growsUp, all.hunks[0].growsDown });
}

test "a diff of the working tree reads the index and leaves it as it is" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", ten_lines, "Add a");
    // The file is as committed, with another time than the index holds for it: a command that
    // refreshes the index writes it, and takes its lock from a command that changes it.
    const long_ago: std.Io.Timestamp = .fromNanoseconds(978_307_200 * 1_000_000_000);
    try std.Io.Dir.cwd().setTimestamps(s.io, try s.path("work/a.txt"), .{ .modify_timestamp = .{ .new = long_ago } });
    const before = try s.read("work/.git/index");
    const same = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "a.txt" } }));
    try expectEqual(0, same.hunks.len);
    const whole = try s.call(.@"Git.Diff", repo, wholeDiff(.{ .working = .{ .path = "a.txt" } }));
    try expectEqual(0, whole.hunks.len);
    try expectEqualStrings(before, try s.read("work/.git/index"));
}

test "on a branch without a commit, a file's diff is the working tree's against nothing, whatever the index has" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("fresh");
    try s.write("fresh/a.txt", "1\n");
    try s.write("fresh/gone.txt", "gone\n");
    _ = try s.git("fresh", &.{ "add", "--", "a.txt", "gone.txt" });
    // Changed since it was staged: the diff shows what the working tree has, and so does a commit.
    try s.write("fresh/a.txt", ten_lines);
    try s.remove("fresh/gone.txt");
    const index = try s.read("fresh/.git/index");

    const working: t.DiffOf = .{ .working = .{ .path = "a.txt" } };
    const plain = try s.call(.@"Git.Diff", repo, plainDiff(working));
    try expect(!plain.canExpand());
    try expectEqual(1, plain.hunks.len);
    try expectEqualStrings("@@ -0,0 +1,20 @@", plain.hunks[0].header);
    try expectEqual(20, plain.hunks[0].lines.len);
    for (plain.hunks[0].lines) |line| try expectEqual(.added, line.kind);
    try expectEqualStrings("1", plain.hunks[0].lines[0].text);
    try expectEqualStrings("20", plain.hunks[0].lines[19].text);
    const whole = try s.call(.@"Git.Diff", repo, wholeDiff(working));
    try expect(!whole.canExpand());
    try expectEqual(20, whole.hunks[0].lines.len);
    const shown = [_]t.LineSpan{.{ .from = 1, .to = 20 }};
    const expanded = try s.call(.@"Git.Diff", repo, expandedDiff(working, &shown));
    try expect(!expanded.canExpand());
    try expectEqual(20, expanded.hunks[0].lines.len);

    // A staged file deleted from the working tree is nothing against nothing.
    const gone = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "gone.txt" } }));
    try expectEqual(.text, gone.content);
    try expectEqual(0, gone.hunks.len);
    try expectEqualSlices(u8, index, try s.read("fresh/.git/index"));

    // A commit holds the files it names as the working tree has them.
    _ = try s.commit(repo, message("Add a"), &.{"a.txt"});
    try expectEqualStrings(ten_lines, try s.git("fresh", &.{ "show", "HEAD:a.txt" }));
}

/// Expects `diff` to be of a file deleted whole, whose one line was `line`.
fn expectDeleted(diff: t.LoadedDiff, line: []const u8) !void {
    try expectEqual(.text, diff.content);
    try expectEqual(1, diff.hunks.len);
    try expectEqualStrings("@@ -1 +0,0 @@", diff.hunks[0].header);
    try expectEqual(1, diff.hunks[0].lines.len);
    try expectEqual(.removed, diff.hunks[0].lines[0].kind);
    try expectEqualStrings(line, diff.hunks[0].lines[0].text);
}

test "a file the last commit has and the index doesn't is diffed against the last commit" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/removed.txt", "removed\n");
    try s.write("work/moved.txt", "moved\n");
    try s.write("work/kept.txt", "kept\n");
    _ = try s.git("work", &.{ "add", "--", "." });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "First" });
    _ = try s.git("work", &.{ "rm", "--quiet", "--", "removed.txt" });
    _ = try s.git("work", &.{ "mv", "--", "moved.txt", "there.txt" });
    _ = try s.git("work", &.{ "rm", "--quiet", "--cached", "--", "kept.txt" });
    const index = try s.read("work/.git/index");
    // Each is a deletion the status names, and the old half of the move too.
    try expectDeleted(try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "removed.txt" } })), "removed");
    try expectDeleted(try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "moved.txt" } })), "moved");
    try expectDeleted(try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "kept.txt" } })), "kept");
    try expectDeleted(try s.call(.@"Git.Diff", repo, wholeDiff(.{ .working = .{ .path = "moved.txt" } })), "moved");
    const there = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "there.txt" } }));
    try expectEqual(.added, there.hunks[0].lines[0].kind);
    try expectEqualSlices(u8, index, try s.read("work/.git/index"));
}

test "an untracked link shows its target as git does, a folder's too, and a repository in a folder fails" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    try s.write("work/folder/inside.txt", "inside\n");
    const cwd = std.Io.Dir.cwd();
    try cwd.symLink(s.io, "a.txt", try s.path("work/to-file"), .{});
    try cwd.symLink(s.io, "folder", try s.path("work/to-folder"), .{ .is_directory = true });
    for ([_][2][]const u8{ .{ "to-file", "a.txt" }, .{ "to-folder", "folder" } }) |link| {
        const linked = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = link[0] } }));
        try expectEqual(.text, linked.content);
        try expectEqual(1, linked.hunks.len);
        try expectEqual(1, linked.hunks[0].lines.len);
        try expectEqual(.added, linked.hunks[0].lines[0].kind);
        try expectEqualStrings(link[1], linked.hunks[0].lines[0].text);
        try expect(linked.hunks[0].lines[0].noNewline);
    }
    // A repository of its own, which the status names as a folder.
    _ = try s.init("work/nested");
    try s.commitFile("work/nested", "n.txt", "n\n", "Nested");
    const status = try s.status(repo);
    var named = false;
    for (status.changes) |change| named = named or std.mem.eql(u8, change.path, "nested/");
    try expect(named);
    const nested = try s.expectFailure(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "nested/" } }));
    try expectSays(nested, "nested/");
}

test "a file whose type changed is one diff, in the working tree and in a commit" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.remove("work/a.txt");
    try std.Io.Dir.cwd().symLink(s.io, "b.txt", try s.path("work/a.txt"), .{});
    for ([_]t.DiffRequest{
        plainDiff(.{ .working = .{ .path = "a.txt" } }),
        wholeDiff(.{ .working = .{ .path = "a.txt" } }),
    }) |request| {
        const changed = try s.call(.@"Git.Diff", repo, request);
        try expectTypeChanged(changed);
    }
    _ = try s.git("work", &.{ "add", "--", "a.txt" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Link a" });
    const sha = try s.revParse("work", "HEAD");
    const of_commit = plainDiff(.{ .commit = .{ .shas = &.{sha}, .path = "a.txt" } });
    try expectTypeChanged(try s.call(.@"Git.Diff", repo, of_commit));
    try expectFiles(&.{.{ .path = "a.txt", .kind = .modified }}, (try s.call(
        .@"Git.Diff",
        repo,
        plainDiff(.{ .commits = .{ .shas = &.{sha} } }),
    )).files);
}

/// Expects `diff` to be of `a.txt`, a file of the line `a` that became a link to `b.txt`.
fn expectTypeChanged(diff: t.LoadedDiff) !void {
    try expectEqual(.text, diff.content);
    try expectEqual(2, diff.hunks.len);
    try expectEqual(.removed, diff.hunks[0].lines[0].kind);
    try expectEqualStrings("a", diff.hunks[0].lines[0].text);
    try expectEqual(.added, diff.hunks[1].lines[0].kind);
    try expectEqualStrings("b.txt", diff.hunks[1].lines[0].text);
    try expect(!diff.canExpand());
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
    const capped = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "big.txt" } }));
    try expect(!capped.canExpand());
    try expectEqual(.tooLong, capped.content);
    try expectEqual(0, capped.hunks.len);
}

/// The read `of` asks for, hiding white space.
fn hidingWhitespace(of: t.DiffRequest) t.DiffRequest {
    var hiding = of;
    hiding.hideWhitespace = true;
    return hiding;
}

test "hidden white space: a line whose indentation alone changed is context, and a file of such lines says so" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", ten_lines, "Add a");
    try s.commitFile("work", "b.txt", "one\n  two\nthree\n", "Add b");
    // The line 10 changed, the line 12 indented and the line 20 with a space at its end.
    try s.write("work/a.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9\nten\n11\n    12\n13\n14\n15\n16\n17\n18\n19\n20 \n");
    try s.write("work/b.txt", "one\n\ttwo\nthree  \n");
    const a: t.DiffOf = .{ .working = .{ .path = "a.txt" } };

    // Shown, white space makes a hunk of the line 12 with the line 10, and one of the last line,
    // which ends the file.
    const shown = try s.call(.@"Git.Diff", repo, plainDiff(a));
    try expectEqual(2, shown.hunks.len);
    try expectEqual(.{ true, false }, .{ shown.hunks[1].growsUp, shown.hunks[1].growsDown });
    try expect(!shown.onlyWhitespace);
    // Hidden, the line 12 is context, as the new file has it, and the hunk of the line 10 ends
    // three lines after it, with lines still after it to grow down to.
    const hidden = try s.call(.@"Git.Diff", repo, hidingWhitespace(plainDiff(a)));
    try expectEqual(1, hidden.hunks.len);
    const hunk = hidden.hunks[0];
    try expectEqualStrings("@@ -7,7 +7,7 @@", hunk.header);
    try expectEqual(.{ true, true }, .{ hunk.growsUp, hunk.growsDown });
    try expectEqual(.{ .context, 12, 12 }, .{ hunk.lines[6].kind, hunk.lines[6].oldLine, hunk.lines[6].newLine });
    try expectEqualStrings("    12", hunk.lines[6].text);
    var changed: u32 = 0;
    for (hunk.lines) |line| changed += @intFromBool(line.kind != .context);
    try expectEqual(2, changed);
    try expect(!hidden.onlyWhitespace);
    // The whole file and the file expanded show the lines whose white space changed as context.
    const whole = try s.call(.@"Git.Diff", repo, hidingWhitespace(wholeDiff(a)));
    try expectEqual(21, whole.hunks[0].lines.len);
    try expectEqual(.context, whole.hunks[0].lines[20].kind);
    try expectEqualStrings("20 ", whole.hunks[0].lines[20].text);
    const grown = try s.call(.@"Git.Diff", repo, hidingWhitespace(expandedDiff(a, &.{.{ .from = 7, .to = 20 }})));
    try expectEqual(1, grown.hunks.len);
    try expectEqual(.{ true, false }, .{ grown.hunks[0].growsUp, grown.hunks[0].growsDown });
    try expectEqual(.context, grown.hunks[0].lines[grown.hunks[0].lines.len - 1].kind);

    // The last hunk with three lines of context, the last of the file once white space is hidden:
    // the read with a line more of context hides it too, and tells the file ends there.
    try s.commitFile("work", "end.txt", try numbered(s, 40, &.{}, true), "Add end");
    try s.write("work/end.txt", try indentedEnd(s));
    const of_end = plainDiff(.{ .working = .{ .path = "end.txt" } });
    const end = try s.call(.@"Git.Diff", repo, hidingWhitespace(of_end));
    try expectEqual(1, end.hunks.len);
    try expectEqual(.{ true, false }, .{ end.hunks[0].growsUp, end.hunks[0].growsDown });

    // A file whose white space alone changed has no lines, and says so; shown, it has them.
    const b: t.DiffOf = .{ .working = .{ .path = "b.txt" } };
    const only = try s.call(.@"Git.Diff", repo, hidingWhitespace(plainDiff(b)));
    try expectEqual(.{ .text, 0, true }, .{ only.content, only.hunks.len, only.onlyWhitespace });
    try expect(!only.canExpand());
    try expect(!(try s.call(.@"Git.Diff", repo, plainDiff(b))).onlyWhitespace);
    // A file that is no change is none of white space either.
    _ = try s.git("work", &.{ "checkout", "--", "end.txt" });
    const same = try s.call(.@"Git.Diff", repo, hidingWhitespace(of_end));
    try expectEqual(.{ 0, false }, .{ same.hunks.len, same.onlyWhitespace });
    // An empty new file is named in the patch, and is no change of white space.
    try s.write("work/empty.txt", "");
    const of_empty = plainDiff(.{ .working = .{ .path = "empty.txt" } });
    const empty = try s.call(.@"Git.Diff", repo, hidingWhitespace(of_empty));
    try expectEqual(.{ 0, false }, .{ empty.hunks.len, empty.onlyWhitespace });
}

/// `end.txt` of 40 lines with the line 37 changed and the last three indented: hidden, the last
/// three are the context after the change.
fn indentedEnd(s: *Sandbox) ![]const u8 {
    const lines = try numbered(s, 36, &.{}, true);
    return s.arena().print("{s}line 37\n 38\n 39\n 40\n", .{lines});
}

test "hidden white space: the diff of a commit, of commits and of the stash" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "one\ntwo\nthree\n", "Add a");
    try s.commitFile("work", "a.txt", "one\n  two\nthree\n", "Indent a");
    const indent = std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    try s.commitFile("work", "a.txt", "one\n  two\nthree\nfour\n", "Add four");
    const four = std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");

    // A commit that changed white space alone: its file has no lines, and says so. The commit still
    // lists it among its files.
    const of_indent: t.DiffOf = .{ .commit = .{ .shas = &.{indent}, .path = "a.txt" } };
    const indented = try s.call(.@"Git.Diff", repo, hidingWhitespace(plainDiff(of_indent)));
    try expectEqual(.{ 0, true }, .{ indented.hunks.len, indented.onlyWhitespace });
    try expectEqual(1, (try s.call(.@"Git.Diff", repo, plainDiff(of_indent))).hunks.len);
    const of_commit = plainDiff(.{ .commits = .{ .shas = &.{indent} } });
    const files = try s.call(.@"Git.Diff", repo, hidingWhitespace(of_commit));
    try expectEqual(1, files.files.len);
    try expect(!files.onlyWhitespace);
    // Both commits, newest first: the line added alone.
    const both: t.DiffOf = .{ .commit = .{ .shas = &.{ four, indent }, .path = "a.txt" } };
    const range = try s.call(.@"Git.Diff", repo, hidingWhitespace(plainDiff(both)));
    try expectEqual(1, range.hunks.len);
    var changed: u32 = 0;
    for (range.hunks[0].lines) |line| changed += @intFromBool(line.kind != .context);
    try expectEqual(1, changed);
    try expectEqual(5, (try s.call(.@"Git.Diff", repo, plainDiff(both))).hunks[0].lines.len);

    // A stash of white space alone.
    try s.write("work/a.txt", "one\n\ttwo\nthree\nfour\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    const of_stash = plainDiff(.{ .stash = .{ .path = "a.txt" } });
    const stashed = try s.call(.@"Git.Diff", repo, hidingWhitespace(of_stash));
    try expectEqual(.{ 0, true }, .{ stashed.hunks.len, stashed.onlyWhitespace });
    try expectEqual(1, (try s.call(.@"Git.Diff", repo, of_stash)).hunks.len);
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

    // A file the last commit has comes back from it.
    try s.call(.@"Git.ResetIndex", repo, .{ .path = "a.txt" });
    try s.call(.@"Git.RestoreFile", repo, .{ .path = "a.txt" });
    try expectEqualStrings("a\n", try s.read("work/a.txt"));
    try expectEqual(3, (try s.status(repo)).changes.len);
    try s.call(.@"Git.ResetIndex", repo, .{ .path = "b.txt" });
    try s.call(.@"Git.RestoreFile", repo, .{ .path = "b.txt" });
    try expectEqualStrings("b\n", try s.read("work/b.txt"));
    try expectEqual(2, (try s.status(repo)).changes.len);
    // A new file leaves the index, and is deleted.
    try s.call(.@"Git.ResetIndex", repo, .{ .path = "new.txt" });
    try s.call(.@"Git.Clean", repo, .{ .path = "new.txt" });
    try expect(!try s.exists("work/new.txt"));
    try expectChanges(&.{.{ .path = "staged.txt", .kind = .added }}, (try s.status(repo)).changes);
    try s.call(.@"Git.ResetIndex", repo, .{ .path = "staged.txt" });
    try s.call(.@"Git.Clean", repo, .{ .path = "staged.txt" });
    try expect(!try s.exists("work/staged.txt"));
    try expectEqual(0, (try s.status(repo)).changes.len);

    // All of them: the tracked files, then those git doesn't track, folders too.
    try s.write("work/a.txt", "changed again\n");
    try s.write("work/folder/deep.txt", "deep\n");
    try s.call(.@"Git.ResetHard", repo, {});
    try s.call(.@"Git.Clean", repo, .{});
    try expectEqual(0, (try s.status(repo)).changes.len);
    try expectEqualStrings("a\n", try s.read("work/a.txt"));
    try expect(!try s.exists("work/folder"));
}

test "discarding all changes of a branch without a commit empties the index" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("fresh");
    try s.write("fresh/a.txt", "a\n");
    _ = try s.git("fresh", &.{ "add", "--", "a.txt" });
    try s.call(.@"Git.ResetHard", repo, {});
    try s.call(.@"Git.Clean", repo, .{});
    try expect(!try s.exists("fresh/a.txt"));
    try expectEqual(0, (try s.status(repo)).changes.len);
}

test "a line is added to a file of the working tree, and a file is written" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/build/out.o", "o\n");
    try s.write("work/debug.log", "log\n");
    try s.write("work/trace.log", "log\n");

    try s.call(.@"File.AppendLine", repo, .{ .path = ".gitignore", .line = "build/out.o" });
    try expectEqualStrings("build/out.o\n", try s.read("work/.gitignore"));
    try expectEqual(3, (try s.status(repo)).changes.len);
    // A file that doesn't end with a line end gets one before the next line.
    try s.write("work/.gitignore", "build/out.o");
    try s.call(.@"File.AppendLine", repo, .{ .path = ".gitignore", .line = "*.log" });
    try expectEqualStrings("build/out.o\n*.log\n", try s.read("work/.gitignore"));
    try expectChanges(&.{.{ .path = ".gitignore", .kind = .untracked }}, (try s.status(repo)).changes);

    try s.call(.@"File.Write", repo, .{ .path = "NOTES.md", .text = "# Notes\n" });
    try expectEqualStrings("# Notes\n", try s.read("work/NOTES.md"));
}

test "the history comes in pages, with the tags of its commits" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    // A branch without a commit has no history, and git knows no commit that isn't there.
    try expectEqual(0, (try s.status(repo)).totalCommits);
    const unknown = "0123456789012345678901234567890123456789";
    _ = try s.expectFailure(.@"Git.Log", repo, .{ .from = unknown, .offset = 0, .limit = 50 });
    try s.commitFile("work", "a.txt", "1\n", "First");
    _ = try s.git("work", &.{ "tag", "v1" });
    _ = try s.git("work", &.{ "tag", "first" });
    try s.commitFile("work", "a.txt", "2\n", "Second, with: punctuation");
    try s.commitFile("work", "a.txt", "3\n", "Third");
    const head = try revParse(s, "work", "HEAD");

    const page = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 1, .limit = 1 });
    try expectEqual(3, page.total);
    try expectEqual(1, page.commits.len);
    try expectEqualStrings("Second, with: punctuation", page.commits[0].summary);
    try expectEqual(40, page.commits[0].sha.len);
    try expectEqual(0, page.commits[0].tags.len);
    // The status holds the first page.
    const status = try s.status(repo);
    try expectEqual(3, status.commits.len);
    try expectEqualStrings("Third", status.commits[0].summary);
    try expectEqualStrings(page.commits[0].sha, status.commits[1].sha);

    const rest = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 2, .limit = 50 });
    try expectEqual(1, rest.commits.len);
    try expectEqualStrings("First", rest.commits[0].summary);
    try expectEqual(2, rest.commits[0].tags.len);
    try expectEqualStrings("first", rest.commits[0].tags[0]);
    try expectEqualStrings("v1", rest.commits[0].tags[1]);
    const beyond = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 3, .limit = 50 });
    try expectEqual(0, beyond.commits.len);
}

test "a status reads as many commits as it is asked, each with its tags and whether a remote has it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const many = t.page_size + 2;
    for (0..many) |_| _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "A commit" });
    // The oldest commit is tagged, and a branch of a remote has it.
    _ = try s.git("work", &.{ "tag", "v1", "HEAD~51" });
    _ = try s.git("work", &.{ "update-ref", "refs/remotes/origin/main", "HEAD~51" });
    try expectEqual(t.page_size, (try s.status(repo)).commits.len);
    var read = sandbox.readIn(repo);
    read.commits = many;
    const status = try s.call(.@"Git.Status", null, read);
    try expectEqual(many, status.commits.len);
    try expectEqual(many, status.totalCommits);
    const oldest = status.commits[many - 1];
    try expectEqualStrings(try revParse(s, "work", "HEAD~51"), oldest.sha);
    try expectEqual(1, oldest.tags.len);
    try expectEqualStrings("v1", oldest.tags[0]);
    try expect(oldest.pushed and !status.commits[many - 2].pushed);
}

test "a page of the history named by a sha is the same whatever HEAD is" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    try s.commitFile("work", "a.txt", "2\n", "Second");
    try s.commitFile("work", "a.txt", "3\n", "Third");
    const head = try revParse(s, "work", "HEAD");
    const before = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 1, .limit = 50 });
    try expectEqual(3, before.total);
    try expectEqual(2, before.commits.len);

    // HEAD moves: back by a commit, to another branch with a commit of its own, detached; and
    // the commit the page is named by leaves every branch.
    const moves = [_][]const []const u8{
        &.{ "reset", "--quiet", "--hard", "HEAD~1" },
        &.{ "switch", "--quiet", "-c", "other" },
        &.{ "commit", "--quiet", "--allow-empty", "-m", "Other" },
        &.{ "checkout", "--quiet", "--detach", "HEAD~2" },
    };
    for (moves) |move| {
        _ = try s.git("work", move);
        const page = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 1, .limit = 50 });
        try expectEqual(before.total, page.total);
        try expectEqual(before.commits.len, page.commits.len);
        for (before.commits, page.commits) |was, is| try expectEqualStrings(was.sha, is.sha);
        try expectEqualStrings("Second", page.commits[0].summary);
    }
}

test "a search of the history finds the commit a sha starts with, then those whose message holds the text" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "Add a readme");
    const readme = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "other" });
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Fix elsewhere" });
    const elsewhere = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{ "switch", "--quiet", "-" });
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Fix the login" });
    const login = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{
        "commit", "--quiet", "--allow-empty", "-m", "Change the docs", "-m", "This FIXES a typo",
    });
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Last: axb" });
    const head = try revParse(s, "work", "HEAD");

    // The summary or the description holds the text, whatever the case of its letters; newest
    // first, of the history asked for alone, in pages.
    const fixes = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50, .search = "fix" });
    try expectEqual(2, fixes.total);
    try expectEqual(2, fixes.commits.len);
    try expectEqualStrings("Change the docs", fixes.commits[0].summary);
    try expectEqualStrings("Fix the login", fixes.commits[1].summary);
    const second = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 1, .limit = 1, .search = "fix" });
    try expectEqual(2, second.total);
    try expectEqual(1, second.commits.len);
    try expectEqualStrings(login, second.commits[0].sha);
    // The text is no pattern.
    const pattern = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50, .search = "a.b" });
    try expectEqual(0, pattern.total);

    // A prefix of a sha, in either case, finds its commit of the history, first; not one of
    // another branch's history.
    const upper = try std.ascii.allocUpperString(s.arena(), readme[0..8]);
    const by_sha = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50, .search = upper });
    try expectEqual(1, by_sha.total);
    try expectEqualStrings(readme, by_sha.commits[0].sha);
    const other = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50, .search = elsewhere[0..8] });
    try expectEqual(0, other.total);

    // A commit a remote's branch holds is pushed.
    _ = try s.git("work", &.{ "update-ref", "refs/remotes/origin/main", login });
    const marked = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50, .search = "fix" });
    try expect(!marked.commits[0].pushed and marked.commits[1].pushed);
}

test "a file's history lists the commits that changed it, its renames followed, with its path in each" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "one\ntwo\nthree\nfour\nfive\n", "Add a");
    const added = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "other.txt", "x\n", "Fix other");
    try s.commitFile("work", "a.txt", "one\ntwo\nthree\nfour\nfive\nsix\n", "Fix a");
    _ = try s.git("work", &.{ "mv", "a.txt", "b c.txt" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Rename a" });
    try s.commitFile("work", "b c.txt", "one\ntwo\nthree\nfour\nfive\nsix\nseven\n", "Change b");
    const head = try revParse(s, "work", "HEAD");

    // Newest first, under the name the file has in each commit, the commit that changed another
    // file left out; in pages.
    const file = "b c.txt";
    const all = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50, .file = file });
    try expectEqual(4, all.total);
    try expectEqual(4, all.commits.len);
    try expectEqual(4, all.paths.len);
    const changed = [_][]const u8{ "Change b", "Rename a", "Fix a", "Add a" };
    for (changed, all.commits) |summary, commit| try expectEqualStrings(summary, commit.summary);
    const paths = [_][]const u8{ "b c.txt", "b c.txt", "a.txt", "a.txt" };
    for (paths, all.paths) |path, got| try expectEqualStrings(path, got);
    const last = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 3, .limit = 1, .file = file });
    try expectEqual(4, last.total);
    try expectEqualStrings(added, last.commits[0].sha);
    try expectEqualStrings("a.txt", last.paths[0]);

    // A text searches the file's commits alone, the one its sha names first.
    const fixes = try s.call(.@"Git.Log", repo, .{
        .from = head,
        .offset = 0,
        .limit = 50,
        .file = file,
        .search = "fix",
    });
    try expectEqual(1, fixes.total);
    try expectEqualStrings("Fix a", fixes.commits[0].summary);
    try expectEqualStrings("a.txt", fixes.paths[0]);
    const by_sha = try s.call(.@"Git.Log", repo, .{
        .from = head,
        .offset = 0,
        .limit = 50,
        .file = file,
        .search = added[0..8],
    });
    try expectEqual(1, by_sha.total);
    try expectEqualStrings(added, by_sha.commits[0].sha);

    // A file no commit changed has no history.
    const none = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50, .file = "new.txt" });
    try expectEqual(0, none.total);
}

test "an author's commits are those whose author has the address whole, with a text and of a file" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const grace = "--author=Grace Hopper <grace@example.com>";
    try s.commitFile("work", "a.txt", "1\n", "Add a");
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Fix the login", grace });
    const login = try revParse(s, "work", "HEAD");
    // An address that holds hers, and a name that does, are another person's.
    _ = try s.git("work", &.{
        "commit", "--quiet", "--allow-empty", "-m", "Fix elsewhere", "--author=Bob <xgrace@example.com>",
    });
    _ = try s.git("work", &.{
        "commit", "--quiet", "--allow-empty", "-m", "Fix it", "--author=grace@example.com <bob@example.com>",
    });
    // She committed this one, and Ada wrote it.
    _ = try s.git("work", &.{
        "-c",           "user.name=Grace Hopper",         "-c",            "user.email=grace@example.com",
        "commit",       "--quiet",                        "--allow-empty", "-m",
        "Fix the docs", "--author=Ada <ada@example.com>",
    });
    try s.commitFile("work", "a.txt", "2\n", "Change a");
    _ = try s.git("work", &.{ "commit", "--quiet", "--amend", "--no-edit", "--author=Grace <GRACE@Example.com>" });
    const changed = try revParse(s, "work", "HEAD");
    const head = changed;

    // Hers, whatever the case of its letters, newest first, in pages.
    const page: t.HistoryPage = .{ .from = head, .offset = 0, .limit = 50, .author = "grace@example.com" };
    const hers = try s.call(.@"Git.Log", repo, page);
    try expectEqual(2, hers.total);
    try expectEqualStrings(changed, hers.commits[0].sha);
    try expectEqualStrings(login, hers.commits[1].sha);
    try expectEqualStrings("Grace Hopper", hers.commits[1].author.?.name);
    const second = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 1, .limit = 1, .author = page.author });
    try expectEqual(2, second.total);
    try expectEqualStrings(login, second.commits[0].sha);

    // With a text, hers it finds; of a file, hers that changed it, with its path.
    const fixes = try s.call(.@"Git.Log", repo, .{
        .from = head,
        .offset = 0,
        .limit = 50,
        .search = "fix",
        .author = page.author,
    });
    try expectEqual(1, fixes.total);
    try expectEqualStrings(login, fixes.commits[0].sha);
    const of_file = try s.call(.@"Git.Log", repo, .{
        .from = head,
        .offset = 0,
        .limit = 50,
        .file = "a.txt",
        .author = page.author,
    });
    try expectEqual(1, of_file.total);
    try expectEqualStrings(changed, of_file.commits[0].sha);
    try expectEqualStrings("a.txt", of_file.paths[0]);

    // Nobody's commits are none.
    const none = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50, .author = "x@y.z" });
    try expectEqual(0, none.total);
}

test "the commits related to an issue: its Fixed-By first, then those whose message may name it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "Start on A0C1E2F");
    const by_id = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "other" });
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Elsewhere a0c1e2f" });
    _ = try s.git("work", &.{ "switch", "--quiet", "-" });
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Fix the list", "-m", "Closes #040" });
    const by_number = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Not #400, not #41", "-m", "#4" });
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "gh#40: the list draws" });
    const forge = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Draw it", "-m", "a.c1e2f" });
    const fix = try revParse(s, "work", "HEAD");
    const head = fix;

    // The prefix of the id, whatever the case of its letters and matched as it is, and a number
    // after `#` and zeros, at the end of a line too; newest first, of HEAD's history alone, the
    // commit the Fixed-By names first.
    const found = try s.call(.@"Git.IssueCommits", repo, .{
        .issue = "a0c1e2f0-0000-4000-8000-000000000001",
        .from = head,
        .fixedBy = fix[0..7],
        .prefix = "a0c1e2f",
        .numbers = &.{40},
    });
    try expectEqualStrings(fix, found.fixedBy.?);
    try expectEqual(4, found.commits.len);
    try expectEqualStrings(fix, found.commits[0].sha);
    try expectEqualStrings("Draw it", found.commits[0].summary);
    try expectEqualStrings(forge, found.commits[1].sha);
    try expectEqualStrings(by_number, found.commits[2].sha);
    try expectEqualStrings("Closes #040", found.commits[2].description.?);
    try expectEqualStrings(by_id, found.commits[3].sha);

    // A Fixed-By of no commit of HEAD's history, and nothing that names it, list none.
    const none = try s.call(.@"Git.IssueCommits", repo, .{
        .issue = "b0000000-0000-4000-8000-000000000002",
        .from = head,
        .fixedBy = "0123456789",
        .prefix = "b000000",
        .numbers = &.{7},
    });
    try expectEqual(null, none.fixedBy);
    try expectEqual(0, none.commits.len);
}

test "a commit of the history has its author, with the time zone, and its description" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    // A body of several paragraphs, kept as written with its trailing blank lines, and bytes a
    // separator of fields could be.
    try s.write("work/a.txt", "2\n");
    _ = try s.git("work", &.{
        "commit",             "--quiet",                                                              "--all",
        "--cleanup=verbatim", "--date=1700000000 -0330",
        "--author=Zoë Ångström <zoe@example.com>",
        "-m",                 "Second, with: punctuation\n\nOne\nparagraph\x1f\x1e\n\nAnother\n\n\n",
    });
    const head = try revParse(s, "work", "HEAD");

    const status = try s.status(repo);
    try expectEqual(2, status.commits.len);
    const page = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50 });
    try expectEqual(2, page.commits.len);
    for ([_][]const t.CommitInfo{ status.commits, page.commits }) |commits| {
        const second = commits[0];
        try expectEqualStrings("Second, with: punctuation", second.summary);
        try expectEqualStrings("One\nparagraph\x1f\x1e\n\nAnother", second.description.?);
        const author = second.author.?;
        try expectEqualStrings("Zoë Ångström", author.name);
        try expectEqualStrings("zoe@example.com", author.email);
        try expectEqual(.{ 1700000000, -210 }, .{ author.time, author.offset });
        try expect(!second.selected);
        try expectEqual(null, second.byline);

        const first = commits[1];
        try expectEqualStrings("First", first.summary);
        try expectEqual(null, first.description);
        try expectEqualStrings("Ada Lovelace", first.author.?.name);
        try expectEqualStrings("ada@example.com", first.author.?.email);
    }

    // A time zone east of UTC with minutes.
    try s.write("work/a.txt", "3\n");
    _ = try s.git("work", &.{ "commit", "--quiet", "--all", "--date=1700000000 +0545", "-m", "Third" });
    const third = (try s.status(repo)).commits[0];
    try expectEqual(345, third.author.?.offset);
    try expectEqual(null, third.description);
}

test "the status says when FETCH_HEAD was last written: by a fetch, in each working tree its own" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "Add a" }});
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    // A clone writes no FETCH_HEAD, and a push none.
    try expectEqual(null, (try s.status(repo)).lastFetched);
    _ = try s.git("work", &.{ "push", "--quiet", "origin", "main" });
    try expectEqual(null, (try s.status(repo)).lastFetched);

    // A fetch in a terminal writes it, and the status reads the time it was written, in seconds.
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    try expect((try s.status(repo)).lastFetched != null);
    const fetched: std.Io.Timestamp = .fromNanoseconds(1_794_920_580 * std.time.ns_per_s + 700_000_000);
    const fetch_head = try s.path("work/.git/FETCH_HEAD");
    try std.Io.Dir.cwd().setTimestamps(s.io, fetch_head, .{ .modify_timestamp = .{ .new = fetched } });
    try expectEqual(1_794_920_580, (try s.status(repo)).lastFetched.?);

    // A linked worktree has a FETCH_HEAD of its own, as git keeps it.
    _ = try s.git("work", &.{ "worktree", "add", "--quiet", "-b", "side", try s.path("side") });
    const side = try s.path("side");
    try expectEqual(null, (try s.status(side)).lastFetched);
    _ = try s.git("side", &.{ "fetch", "--quiet", "origin" });
    try expect((try s.status(side)).lastFetched != null);
    try expectEqual(1_794_920_580, (try s.status(repo)).lastFetched.?);
}

test "the status reads the commit template git's config names: from the home, from the working tree, or none" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try expectEqual(null, (try s.status(repo)).commitTemplate);
    // A path from the home, as git expands it, in the global config.
    try s.write("home/.gitmessage", "feat: \n# Why\n");
    _ = try s.git("", &.{ "config", "--global", "commit.template", "~/.gitmessage" });
    try expectEqualStrings("feat: \n# Why\n", (try s.status(repo)).commitTemplate.?);
    // A path relative to the top of the working tree, as `git commit` reads it there, in the
    // repository's config, which wins.
    try s.write("work/.github/message.txt", "fix: \n");
    _ = try s.git("work", &.{ "config", "commit.template", ".github/message.txt" });
    try expectEqualStrings("fix: \n", (try s.status(repo)).commitTemplate.?);
    // A file that is missing is no template, and fails no status.
    _ = try s.git("work", &.{ "config", "commit.template", "gone.txt" });
    try expectEqual(null, (try s.status(repo)).commitTemplate);
}

test "the status says which of the branches pinned the repository lacks: deleted or renamed outside" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    // The branch HEAD is on without a commit, which `git for-each-ref` doesn't list, is no branch
    // gone.
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try expectEqual(0, (try s.call(.@"Git.Status", null, .{
        .worktree = repo,
        .repository = repo,
        .pinned = &.{"main"},
    })).gonePinned.len);
    const pinned: []const []const u8 = &.{ "main", "release/2026-12", "team/review" };
    try s.commitFile("work", "a.txt", "a\n", "First");
    _ = try s.git("work", &.{ "branch", "release/2026-12" });
    _ = try s.git("work", &.{ "branch", "team/review" });
    const read: t.StatusRead = .{ .worktree = repo, .repository = repo, .pinned = pinned };
    try expectEqual(0, (try s.call(.@"Git.Status", null, read)).gonePinned.len);
    _ = try s.git("work", &.{ "branch", "--quiet", "-D", "release/2026-12" });
    _ = try s.git("work", &.{ "branch", "--quiet", "-m", "team/review", "team/reviews" });
    const after = try s.call(.@"Git.Status", null, read);
    try expectEqual(2, after.gonePinned.len);
    try expectEqualStrings("release/2026-12", after.gonePinned[0]);
    try expectEqualStrings("team/review", after.gonePinned[1]);
    // A read that names none says none is gone.
    try expectEqual(0, (try s.status(repo)).gonePinned.len);
}

test "the status names the remote the branch's config names, else origin, else the first there is" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    const without = try s.status(repo);
    try expect(!without.remote);
    try expectEqual(null, without.remoteName);

    _ = try s.git("work", &.{ "remote", "add", "fork", try s.path("fork.git") });
    try expectEqualStrings("fork", (try s.status(repo)).remoteName.?);
    _ = try s.git("work", &.{ "remote", "add", "origin", try s.path("origin.git") });
    const both = try s.status(repo);
    try expect(both.remote);
    try expectEqualStrings("origin", both.remoteName.?);

    // A remote without a branch to merge is the one fetch, pull and push use: fork.
    _ = try s.git("work", &.{ "config", "branch.main.remote", "fork" });
    try expectEqualStrings("fork", (try s.status(repo)).remoteName.?);
    const fetched = try s.expectError(.@"Git.Fetch", .@"Remote.Failed", repo, .{ .branch = "main" });
    try expect(std.mem.find(u8, fetched, "fork.git") != null);
    // The upstream is on fork, whether or not a fetch has seen its branch.
    _ = try s.git("work", &.{ "config", "branch.main.merge", "refs/heads/main" });
    try expectEqualStrings("fork", (try s.status(repo)).remoteName.?);
    // An upstream that is a branch of the repository itself is on no remote.
    _ = try s.git("work", &.{ "config", "branch.main.remote", "." });
    try expectEqualStrings("origin", (try s.status(repo)).remoteName.?);
    // A detached HEAD has no upstream.
    _ = try s.git("work", &.{ "config", "branch.main.remote", "fork" });
    _ = try s.git("work", &.{ "checkout", "--quiet", "--detach" });
    try expectEqualStrings("origin", (try s.status(repo)).remoteName.?);
}

test "the status lists the files of the newest stash, its untracked ones as new" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "gone.txt", "gone\n", "Add gone");
    try expectEqual(0, (try s.status(repo)).stashFiles.len);

    try s.write("work/a.txt", "a, changed\n");
    _ = try s.git("work", &.{ "mv", "b.txt", "renamed.txt" });
    try s.remove("work/gone.txt");
    try s.write("work/staged.txt", "staged\n");
    _ = try s.git("work", &.{ "add", "staged.txt" });
    try s.write("work/notes/new file.txt", "new\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    const stashed = try s.status(repo);
    try expect(stashed.stash);
    try expectFiles(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "b.txt", .kind = .deleted },
        .{ .path = "gone.txt", .kind = .deleted },
        .{ .path = "renamed.txt", .kind = .new },
        .{ .path = "staged.txt", .kind = .new },
        .{ .path = "notes/new file.txt", .kind = .new },
    }, stashed.stashFiles);

    // A stash of untracked files alone, in place of the branch's one (ADR 0247); then one without
    // untracked files, as GitHub Desktop makes it.
    try s.write("work/only.txt", "only\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try expectFiles(&.{.{ .path = "only.txt", .kind = .new }}, (try s.status(repo)).stashFiles);
    try expectEqual(1, try stashCount(s, "work"));
    try s.call(.@"Git.StashDrop", repo, {});
    try s.write("work/a.txt", "a, again\n");
    _ = try s.git("work", &marked_stash_push);
    try expectFiles(&.{.{ .path = "a.txt", .kind = .modified }}, (try s.status(repo)).stashFiles);
    try s.call(.@"Git.StashDrop", repo, {});
    const none = try s.status(repo);
    try expect(!none.stash);
    try expectEqual(0, none.stashFiles.len);

    // A stash made without GitHub Desktop's marker is no branch's: the status leaves it out.
    try s.write("work/a.txt", "a, mine\n");
    _ = try s.git("work", &.{ "stash", "--quiet" });
    const mine = try s.status(repo);
    try expect(!mine.stash);
    try expectEqual(0, mine.stashFiles.len);
    try s.call(.@"Git.StashDrop", repo, {});
    try expectEqual(1, try stashCount(s, "work"));
}

/// A stash of the changes git tracks on `main`, as GitHub Desktop makes it, without untracked files.
const marked_stash_push = [_][]const u8{ "stash", "push", "--quiet", "-m", "!!GitHub_Desktop<main>" };

test "files are added by paths git reads from a file, however many and whatever their names" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "gone.txt", "gone\n", "Add gone");
    try s.remove("work/gone.txt");
    const a = s.arena();
    var paths: std.ArrayList([]const u8) = .empty;
    for (0..300) |i| {
        const path = try std.fmt.allocPrint(a, "a file *{d}.txt", .{i});
        try paths.append(a, path);
        try s.write(try std.fmt.allocPrint(a, "work/{s}", .{path}), "x\n");
    }
    try paths.append(a, "gone.txt");
    try s.write("work/left.txt", "left\n");
    try s.call(.@"Git.Add", repo, .{ .paths = paths.items });
    const staged = try s.git("work", &.{ "diff", "--cached", "--name-only", "-z" });
    try expectEqual(301, std.mem.count(u8, staged, "\x00"));
    try expect(std.mem.find(u8, staged, "left.txt") == null);
    try expect(!try s.exists("work/.git/GITDESK_PATHS"));
}

test "the diff of commits without a file lists the files they change, the first commit's too" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/a.txt", "a\n");
    try s.write("work/b c.txt", "b\n");
    _ = try s.git("work", &.{ "add", "--all" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "First" });
    _ = try s.git("work", &.{ "mv", "b c.txt", "d.txt" });
    try s.write("work/a.txt", "a, changed\n");
    _ = try s.git("work", &.{ "commit", "--quiet", "--all", "-m", "Rename and change" });
    try s.commitFile("work", "e.txt", "e\n", "Add e");
    const shas = [_][]const u8{
        try revParse(s, "work", "HEAD"), try revParse(s, "work", "HEAD~1"), try revParse(s, "work", "HEAD~2"),
    };

    const Case = struct { shas: []const []const u8, files: []const t.ChangedFile };
    const cases = [_]Case{
        .{ .shas = shas[2..], .files = &.{
            .{ .path = "a.txt", .kind = .new },
            .{ .path = "b c.txt", .kind = .new },
        } },
        .{ .shas = shas[1..2], .files = &.{
            .{ .path = "a.txt", .kind = .modified },
            .{ .path = "b c.txt", .kind = .deleted },
            .{ .path = "d.txt", .kind = .new },
        } },
        .{ .shas = shas[0..2], .files = &.{
            .{ .path = "a.txt", .kind = .modified },
            .{ .path = "b c.txt", .kind = .deleted },
            .{ .path = "d.txt", .kind = .new },
            .{ .path = "e.txt", .kind = .new },
        } },
        // From the first commit on: against nothing.
        .{ .shas = &shas, .files = &.{
            .{ .path = "a.txt", .kind = .new },
            .{ .path = "d.txt", .kind = .new },
            .{ .path = "e.txt", .kind = .new },
        } },
    };
    for (cases) |case| {
        const diff = try s.call(.@"Git.Diff", repo, plainDiff(.{ .commits = .{ .shas = case.shas } }));
        try expectEqual(null, diff.path);
        try expectEqual(0, diff.hunks.len);
        try expectFiles(case.files, diff.files);
    }
    // A file of the commits from the first on is new, against nothing.
    const from_first = try s.call(.@"Git.Diff", repo, plainDiff(.{ .commit = .{ .shas = &shas, .path = "e.txt" } }));
    try expectEqualStrings("e.txt", from_first.path.?);
    try expect(from_first.hunks.len != 0);

    // A merge commit changes what it brought to its first parent.
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "side", "HEAD~1" });
    try s.commitFile("work", "side.txt", "side\n", "Add side");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    _ = try s.git("work", &.{ "merge", "--quiet", "--no-ff", "-m", "Merge side", "side" });
    const merge = try revParse(s, "work", "HEAD");
    const merged = try s.call(.@"Git.Diff", repo, plainDiff(.{ .commits = .{ .shas = &.{merge} } }));
    try expectFiles(&.{.{ .path = "side.txt", .kind = .new }}, merged.files);
    // The diff of a file it brought is against its first parent too.
    const of_merge: t.DiffRequest = plainDiff(.{ .commit = .{ .shas = &.{merge}, .path = "side.txt" } });
    const brought = try s.call(.@"Git.Diff", repo, of_merge);
    try expectEqual(.text, brought.content);
    try expectEqual(1, brought.hunks.len);
    try expectEqual(1, brought.hunks[0].lines.len);
    try expectEqual(.added, brought.hunks[0].lines[0].kind);
    try expectEqualStrings("side", brought.hunks[0].lines[0].text);

    // A file of a commit has no list of files.
    const one = try s.call(.@"Git.Diff", repo, plainDiff(.{ .commit = .{ .shas = shas[1..2], .path = "a.txt" } }));
    try expectEqual(0, one.files.len);
    try expectEqual(1, one.hunks.len);
}

test "a file git names twice in the status, deleted in the index and untracked, is one change" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    // Its delete is staged, and the file is still there: git names it twice.
    _ = try s.git("work", &.{ "rm", "--cached", "--quiet", "--", "a.txt" });
    // A file renamed with `git mv`, and its old path made again.
    _ = try s.git("work", &.{ "mv", "--", "b.txt", "c.txt" });
    try s.write("work/b.txt", "b again\n");
    try expectEqualStrings("D  a.txt\nR  b.txt -> c.txt\n?? a.txt\n?? b.txt\n", try s.git("work", &.{
        "status", "--porcelain",
    }));
    try expectChanges(&.{
        .{ .path = "c.txt", .kind = .added },
        .{ .path = "a.txt", .kind = .untracked },
        .{ .path = "b.txt", .kind = .untracked },
    }, (try s.status(repo)).changes);
}

test "a log names each commit once, across merges and pages" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    // Two branches that each merge the other: every commit is reached on two ways.
    _ = try s.git("work", &.{ "branch", "side" });
    for (0..30) |i| {
        try s.commitFile("work", "m.txt", try s.arena().print("{d}\n", .{i}), "On main");
        try commitOn(s, "work", "side", "s.txt", try s.arena().print("{d}\n", .{i}), "On side");
        _ = try s.git("work", &.{ "merge", "--quiet", "--no-edit", "side" });
        _ = try s.git("work", &.{ "switch", "--quiet", "side" });
        _ = try s.git("work", &.{ "merge", "--quiet", "--no-edit", "main" });
        _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    }
    const status = try s.status(repo);
    const head = status.commits[0].sha;
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    var offset: u32 = 0;
    while (offset < status.totalCommits) : (offset += t.page_size) {
        const page = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = offset, .limit = t.page_size });
        for (page.commits) |commit| try expect(!(try seen.getOrPut(s.arena(), commit.sha)).found_existing);
    }
    try expectEqual(status.totalCommits, seen.count());
}

test "the status says of a new file whether git tracks it: untracked, added, or added with intent only" {
    // git writes `?` of a file it doesn't track, `A.` of one added, and `.A` of one added with
    // intent only (`git add -N`), as a patch of picked lines that failed leaves it: the index has
    // it, with no lines, and the last commit has not
    // (docs/adr/index.md#0186).
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/untracked.txt", "u\n");
    try s.write("work/added.txt", "a\n");
    _ = try s.git("work", &.{ "add", "--", "added.txt" });
    try s.write("work/intent.txt", "i\n");
    _ = try s.git("work", &.{ "add", "--intent-to-add", "--", "intent.txt" });
    try expectEqualStrings("A  added.txt\n A intent.txt\n?? untracked.txt\n", try s.git("work", &.{
        "status", "--porcelain",
    }));
    try expectChanges(&.{
        .{ .path = "added.txt", .kind = .added },
        .{ .path = "intent.txt", .kind = .added },
        .{ .path = "untracked.txt", .kind = .untracked },
    }, (try s.status(repo)).changes);

    // A file added, then changed again, is added.
    try s.write("work/intent.txt", "i\nj\n");
    _ = try s.git("work", &.{ "add", "--", "intent.txt" });
    try s.write("work/intent.txt", "i\nj\nk\n");
    try expectEqual(.added, (try s.status(repo)).changes[1].kind);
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
    _ = try s.git("work", &marked_stash_push);
    const stashed = try s.status(repo);
    try expect(stashed.stash);
    try expectEqual(0, stashed.changes.len);
    try expectEqual(2, stashed.branches.len);
    try expectEqualStrings("feature/x", stashed.branches[0]);
    try expectEqualStrings("main", stashed.defaultBranch);
    try expectEqual(0, stashed.published.len);
    // The stash is main's: another branch has none (ADR 0247).
    _ = try s.git("work", &.{ "switch", "--quiet", "feature/x" });
    try expect(!(try s.status(repo)).stash);
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });

    try s.gitFails("work", &.{ "merge", "--quiet", "feature/x" });
    const merging = try s.status(repo);
    try expectEqual(.merge, merging.operation.?);
    try expectEqual(1, merging.conflicts.len);
    try expectEqualStrings("a.txt", merging.conflicts[0].path);
    try expectSides(.modified, .modified, merging.conflicts[0]);
    try expectChanges(&.{.{ .path = "a.txt", .kind = .modified }}, merging.changes);

    // The merge is committed with the index as it is resolved: the app core keeps the index.
    try s.write("work/a.txt", "both\n");
    try s.call(.@"Git.Add", repo, .{ .paths = &.{"a.txt"} });
    try s.call(.@"Git.Commit", repo, message("Merge feature/x"));
    const merged = try s.status(repo);
    try expectEqual(null, merged.operation);
    try expectEqual(0, merged.conflicts.len);
    try expectEqual(4, merged.totalCommits);
    try expectEqualStrings("1\n", try s.git("work", &.{ "rev-list", "--count", "--merges", "HEAD" }));

    _ = try s.git("work", &.{ "checkout", "--quiet", "--detach", "HEAD~1" });
    const detached = try s.status(repo);
    try expectEqual(.detached, detached.tip);
    try expectEqualStrings("", detached.branch);
    try expectEqual(2, detached.branches.len);
    try expectEqual(2, detached.totalCommits);
    // A detached HEAD has no stash, and makes none (ADR 0247).
    try expect(!detached.stash);
    try s.write("work/a.txt", "detached\n");
    const refused = try s.expectFailure(.@"Git.StashPush", repo, {});
    try expectEqualStrings("HEAD is detached: only a branch has a stash", refused);
    try expectEqual(1, try stashCount(s, "work"));
}

test "the status tip is a branch, unborn, or detached at a commit, at a tag and in a rebase" {
    // docs/adr/0277-the-status-says-what-head-is-on.md
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const named = std.mem.trimEnd(u8, try s.git("work", &.{ "symbolic-ref", "--short", "HEAD" }), "\n");
    const unborn = try s.status(repo);
    try expectEqual(.unborn, unborn.tip);
    try expectEqualStrings(named, unborn.branch);
    try s.commitFile("work", "f.txt", "1\n", "First");
    const first = try revParse(s, "work", "HEAD");
    const on_branch = try s.status(repo);
    try expectEqual(.branch, on_branch.tip);
    try expectEqualStrings(named, on_branch.branch);

    // At a commit: no branch, and the history is of that commit.
    _ = try s.git("work", &.{ "switch", "--quiet", "--detach", first });
    const at_commit = try s.status(repo);
    try expectEqual(.detached, at_commit.tip);
    try expectEqualStrings("", at_commit.branch);
    try expectEqualStrings(first, at_commit.commits[0].sha);

    // At a tag, as git checks a tag out.
    _ = try s.git("work", &.{ "switch", "--quiet", named });
    _ = try s.git("work", &.{ "tag", "v1", first });
    try s.commitFile("work", "f.txt", "2\n", "Second");
    _ = try s.git("work", &.{ "checkout", "--quiet", "v1" });
    const at_tag = try s.status(repo);
    try expectEqual(.detached, at_tag.tip);
    try expectEqualStrings("", at_tag.branch);
    try expectEqualStrings(first, at_tag.commits[0].sha);

    // In a rebase that stopped at a conflict.
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic", first });
    try s.commitFile("work", "f.txt", "topic\n", "On topic");
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = named });
    const rebasing = try s.status(repo);
    try expectEqual(.rebase, rebasing.operation.?);
    try expectEqual(.detached, rebasing.tip);
    try expectEqualStrings("", rebasing.branch);
    try s.call(.@"Git.Abort", repo, {});
    const back = try s.status(repo);
    try expectEqual(.branch, back.tip);
    try expectEqualStrings("topic", back.branch);
}

test "the status counts each other branch against HEAD, but those the read says are counted" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    // Names that sort around a folder, `-` and `0` on either side of `/`; `at-head` is where HEAD is.
    for ([_][]const u8{ "a-b", "a/c", "a0", "at-head" }) |branch| _ = try s.git("work", &.{ "branch", branch });
    _ = try s.git("work", &.{ "switch", "--quiet", "a/c" });
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    try s.commitFile("work", "c.txt", "cc\n", "Change c");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "main\n", "Change a");
    _ = try s.git("work", &.{ "branch", "--force", "at-head", "main" });

    const read = try s.status(repo);
    const Want = struct { []const u8, u32, u32 };
    const wanted = [_]Want{ .{ "a-b", 1, 0 }, .{ "a/c", 1, 2 }, .{ "a0", 1, 0 }, .{ "at-head", 0, 0 } };
    try expectEqual(wanted.len, read.branchCounts.len);
    for (wanted, read.branchCounts) |want, got| {
        try expectEqualStrings(want[0], got.branch);
        try expectEqual(t.AheadBehind{ .ahead = want[1], .behind = want[2] }, got.counts.?);
        const tip = try s.git("work", &.{ "rev-parse", "--verify", want[0] });
        try expectEqualStrings(std.mem.trimEnd(u8, tip, "\n"), got.tip);
    }

    // The tips the read names with HEAD are not counted again: they have the counts it names, here
    // made up to tell them apart. One at HEAD is none to count.
    const head = read.commits[0].sha;
    const made_up: t.AheadBehind = .{ .ahead = 9, .behind = 9 };
    const tips: []const t.TipCount = &.{
        .{ .tip = read.branchCounts[1].tip, .counts = made_up },
        .{ .tip = read.branchCounts[3].tip, .counts = made_up },
    };
    var named = sandbox.readIn(repo);
    named.counted = .{ .head = head, .tips = tips };
    const again = try s.call(.@"Git.Status", null, named);
    try expectEqual(t.AheadBehind{ .ahead = 1, .behind = 0 }, again.branchCounts[0].counts.?);
    try expectEqual(made_up, again.branchCounts[1].counts.?);
    try expectEqual(t.AheadBehind{ .ahead = 0, .behind = 0 }, again.branchCounts[3].counts.?);
    // Once HEAD is another commit, every branch is counted again.
    try s.commitFile("work", "a.txt", "later\n", "Change a again");
    const moved = try s.call(.@"Git.Status", null, named);
    try expectEqual(t.AheadBehind{ .ahead = 2, .behind = 2 }, moved.branchCounts[1].counts.?);
    try expectEqual(t.AheadBehind{ .ahead = 1, .behind = 0 }, moved.branchCounts[3].counts.?);
    // A branch without a commit counts nothing.
    _ = try s.git("work", &.{ "switch", "--quiet", "--orphan", "empty" });
    try expectEqual(0, (try s.status(repo)).branchCounts.len);
}

test "the status marks a branch fully merged into the default one at another tip, with when its tip was committed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    // `done` is merged into main, `fresh` is at main's tip, `wip` has a commit main hasn't.
    for ([_][]const u8{ "done", "wip" }) |branch| _ = try s.git("work", &.{ "branch", branch });
    _ = try s.git("work", &.{ "switch", "--quiet", "wip" });
    try s.commitFile("work", "w.txt", "w\n", "Add w");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "main\n", "Change a");
    _ = try s.git("work", &.{ "branch", "fresh" });
    // Checked out on `wip`, the marks are against main all the same.
    _ = try s.git("work", &.{ "switch", "--quiet", "wip" });

    const read = try s.status(repo);
    try expectEqualStrings("main", read.defaultBranch);
    const Want = struct { []const u8, bool };
    const wanted = [_]Want{ .{ "done", true }, .{ "fresh", false }, .{ "main", false }, .{ "wip", false } };
    try expectEqual(wanted.len, read.branchTips.len);
    for (wanted, read.branchTips) |want, got| {
        try expectEqualStrings(want[0], got.branch);
        try expectEqual(want[1], got.merged);
        const committed = try s.git("work", &.{ "log", "-1", "--format=%ct", want[0] });
        try expectEqual(try std.fmt.parseInt(i64, std.mem.trimEnd(u8, committed, "\n"), 10), got.committed);
    }
    // A repository of one branch has none merged.
    const one = try s.init("one");
    try s.commitFile("one", "a.txt", "a\n", "Add a");
    const alone = try s.status(one);
    try expectEqual(1, alone.branchTips.len);
    try expect(!alone.branchTips[0].merged);
}

/// Makes the git of `s` a script that writes each command's arguments to a file a line, then runs
/// git with them: the path of that file.
fn countingGit(s: *Sandbox) ![]const u8 {
    const log = try s.path("commands.log");
    const body = try s.arena().print("printf '%s\\n' \"$*\" >> '{s}'\nexec '{s}' \"$@\"", .{ log, s.git_program });
    try s.writeScript("bin/git", body);
    s.git_program = try s.path("bin/git");
    try s.restart();
    return log;
}

/// The commits of a status, and how many of the commands of its read counted them.
const Counting = struct { u32, usize };

/// The status of `repository` as `Git.Status` reads it: its commits, and how many of the commands
/// it ran count them, as the git of `countingGit` writes them to `log`.
fn countedRead(s: *Sandbox, repository: []const u8, log: []const u8) !Counting {
    const cwd = std.Io.Dir.cwd();
    try cwd.writeFile(s.io, .{ .sub_path = log, .data = "" });
    const status = try s.status(repository);
    var counts: usize = 0;
    var lines = std.mem.tokenizeScalar(u8, try cwd.readFileAlloc(s.io, log, s.arena(), .limited(1 << 20)), '\n');
    while (lines.next()) |line| counts += @intFromBool(std.mem.startsWith(u8, line, "rev-list --count"));
    return .{ status.totalCommits, counts };
}

test "a status read counts the history only once HEAD moved, or a shallow clone deepened" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const log = try countingGit(s);
    const repo = try s.init("work");

    // A branch without a commit has no history to count.
    try expectEqual(Counting{ 0, 0 }, try countedRead(s, repo, log));
    // A commit moves HEAD: the history is counted once, and not again while HEAD stays.
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try expectEqual(Counting{ 1, 1 }, try countedRead(s, repo, log));
    try expectEqual(Counting{ 1, 0 }, try countedRead(s, repo, log));
    try s.commitFile("work", "a.txt", "b\n", "Change a");
    try expectEqual(Counting{ 2, 1 }, try countedRead(s, repo, log));
    try expectEqual(Counting{ 2, 0 }, try countedRead(s, repo, log));
    // A checkout and a reset move it too.
    _ = try s.git("work", &.{ "switch", "--quiet", "--detach", "HEAD~1" });
    try expectEqual(Counting{ 1, 1 }, try countedRead(s, repo, log));
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try expectEqual(Counting{ 2, 1 }, try countedRead(s, repo, log));
    _ = try s.git("work", &.{ "reset", "--quiet", "--hard", "HEAD~1" });
    try expectEqual(Counting{ 1, 1 }, try countedRead(s, repo, log));
    // A fetch that moves nothing leaves the count as it is.
    _ = try s.git("", &.{ "clone", "--quiet", "--bare", repo, "origin.git" });
    _ = try s.git("work", &.{ "remote", "add", "origin", try s.path("origin.git") });
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    try expectEqual(Counting{ 1, 0 }, try countedRead(s, repo, log));
    // Back on a branch without a commit, nothing is counted.
    _ = try s.git("work", &.{ "switch", "--quiet", "--orphan", "empty" });
    try expectEqual(Counting{ 0, 0 }, try countedRead(s, repo, log));

    // A shallow clone that deepens has more history at the same HEAD.
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "c\n", "Change a again");
    const url = try std.mem.concat(s.arena(), u8, &.{ "file://", repo });
    _ = try s.git("", &.{ "clone", "--quiet", "--depth=1", url, "shallow" });
    const shallow = try s.path("shallow");
    try expectEqual(Counting{ 1, 1 }, try countedRead(s, shallow, log));
    try expectEqual(Counting{ 1, 0 }, try countedRead(s, shallow, log));
    _ = try s.git("shallow", &.{ "fetch", "--quiet", "--deepen=1" });
    try expectEqual(Counting{ 2, 1 }, try countedRead(s, shallow, log));
    try expectEqual(Counting{ 2, 0 }, try countedRead(s, shallow, log));
}

test "an executor acts on the repository of its subject, and on no repository around it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const outer = try s.init("outer");
    try s.commitFile("outer", "a.txt", "a\n", "Add a");
    // A folder inside a working tree that is no repository of its own, as one that was deleted and made again.
    try s.write("outer/inner/file.txt", "x\n");
    const inner = try s.path("outer/inner");
    // Its folder holds no repository: each fails as `Repository.Missing` (ADR 0165).
    const missing: sandbox.M.Error = .@"Repository.Missing";
    const cause = try s.expectError(.@"Git.ResetHard", missing, inner, {});
    try expect(std.mem.find(u8, cause, "not a git repository") != null);
    _ = try s.expectError(.@"Git.Clean", missing, inner, .{});
    try expect(try s.exists("outer/inner/file.txt"));
    _ = try s.expectError(.@"Git.Status", missing, null, .{ .worktree = inner, .repository = inner });
    var empty = message("x");
    empty.allowEmpty = true;
    _ = try s.expectError(.@"Git.Commit", missing, try s.path("nowhere"), empty);
    try expectEqualStrings("no repository is open", try s.expectFailure(.@"Git.ResetSoft", null, {}));
    const head = try revParse(s, "outer", "HEAD");
    try expectEqual(1, (try s.call(.@"Git.Log", outer, .{ .from = head, .offset = 0, .limit = 1 })).total);
}

// ---- branches ----

const revParse = Sandbox.revParse;

/// Whether the branch `branch` of the repository `name` exists.
fn hasBranch(s: *Sandbox, name: []const u8, branch: []const u8) !bool {
    const full = try s.arena().print("refs/heads/{s}", .{branch});
    return (try s.git(name, &.{ "for-each-ref", "--format=%(refname)", full })).len != 0;
}

test "a branch is made at the current commit or at another, and is not checked out" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    const first = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "a.txt", "2\n", "Second");

    try s.call(.@"Git.Branch", repo, .{ .name = "topic" });
    try s.call(.@"Git.Branch", repo, .{ .name = "feature/old", .from = first });
    const made = try s.status(repo);
    try expectEqualStrings("main", made.branch);
    try expectEqual(3, made.branches.len);
    try expectEqualStrings(try revParse(s, "work", "main"), try revParse(s, "work", "topic"));
    try expectEqualStrings(first, try revParse(s, "work", "feature/old"));

    // A name that is taken, one git doesn't allow, one that looks like an option and a start that isn't there.
    const taken = try s.expectFailure(.@"Git.Branch", repo, .{ .name = "topic" });
    try expect(std.mem.find(u8, taken, "already exists") != null);
    _ = try s.expectFailure(.@"Git.Branch", repo, .{ .name = "two..dots" });
    _ = try s.expectFailure(.@"Git.Branch", repo, .{ .name = "--all" });
    _ = try s.expectFailure(.@"Git.Branch", repo, .{ .name = "nowhere", .from = "0000000" });
    try expectEqual(3, (try s.status(repo)).branches.len);
}

test "a switch brings the changes along, and one to a branch that is not there is refused" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "a on topic\n", "Change a on topic");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });

    // A change of a file both branches have alike comes along.
    try s.write("work/b.txt", "b, changed\n");
    try s.call(.@"Git.Switch", repo, .{ .branch = "topic" });
    const on_topic = try s.status(repo);
    try expectEqualStrings("topic", on_topic.branch);
    try expectChanges(&.{.{ .path = "b.txt", .kind = .modified }}, on_topic.changes);
    try expectEqualStrings("a on topic\n", try s.read("work/a.txt"));
    try s.call(.@"Git.Switch", repo, .{ .branch = "main" });
    try expectEqualStrings("main", (try s.status(repo)).branch);

    // A change of a file the branches have differently, which git refuses to carry, is stashed
    // and restored ("a switch git refuses over changes stashes them, …"); a branch that is not
    // there is refused with the changes as they were, and no stash.
    try s.write("work/a.txt", "a, changed\n");
    _ = try s.expectFailure(.@"Git.Switch", repo, .{ .branch = "nowhere" });
    _ = try s.expectFailure(.@"Git.Switch", repo, .{ .branch = "--detach" });
    const stayed = try s.status(repo);
    try expectEqualStrings("main", stayed.branch);
    try expectEqualStrings("a, changed\n", try s.read("work/a.txt"));
    try expectEqualStrings("", try s.git("work", &.{ "stash", "list" }));
}

test "a switch git refuses over changes stashes them, switches and restores them over the branch switched to" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n4\n5\n6\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "1 on topic\n2\n3\n4\n5\n6\n", "Change a on topic");
    try s.commitFile("work", "t.txt", "t\n", "Add t");
    // Each branch has a stash of its own, which a switch that brings the changes leaves as it is.
    try s.write("work/topic-stash.txt", "on topic\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.write("work/main-stash.txt", "on main\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);

    // git refuses to carry a change of a file the branches have differently: it comes along,
    // merged with what topic has, and so does an untracked file.
    try s.write("work/a.txt", "1\n2\n3\n4\n5\n6 changed\n");
    try s.write("work/n.txt", "new\n");
    const refused = try s.gitOutput("work", &.{ "switch", "--quiet", "topic" });
    try expect(refused.code != 0 and std.mem.find(u8, refused.stderr, "would be overwritten") != null);
    try s.call(.@"Git.Switch", repo, .{ .branch = "topic" });
    const on_topic = try s.status(repo);
    try expectEqualStrings("topic", on_topic.branch);
    try expectEqualStrings("1 on topic\n2\n3\n4\n5\n6 changed\n", try s.read("work/a.txt"));
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "n.txt", .kind = .untracked },
    }, on_topic.changes);
    try expectEqual(0, on_topic.conflicts.len);
    // The stash made for the switch is gone; each branch keeps its own.
    try expectEqual(2, std.mem.count(u8, try s.git("work", &.{ "stash", "list" }), "\n"));
    try expect(on_topic.stash);
    try expectEqualStrings("topic-stash.txt", on_topic.stashFiles[0].path);

    // A restore that conflicts leaves the conflicts on the branch switched to, drops the stash
    // made for the switch, and fails.
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "." });
    _ = try s.git("work", &.{ "clean", "--quiet", "--force" });
    try s.write("work/a.txt", "1 here\n2\n3\n4\n5\n6\n");
    const conflicted = try s.expectFailure(.@"Git.Switch", repo, .{ .branch = "main" });
    try expect(std.mem.find(u8, conflicted, "restored with conflicts") != null);
    const on_main = try s.status(repo);
    try expectEqualStrings("main", on_main.branch);
    try expectEqual(1, on_main.conflicts.len);
    try expectEqualStrings("a.txt", on_main.conflicts[0].path);
    try expectEqual(2, std.mem.count(u8, try s.git("work", &.{ "stash", "list" }), "\n"));
    try expect(on_main.stash);
    try expectEqualStrings("main-stash.txt", on_main.stashFiles[0].path);
}

test "a commit is checked out without a branch, with the changes along" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    const first = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "a.txt", "2\n", "Second");
    try s.write("work/new.txt", "new\n");

    try s.call(.@"Git.CheckoutDetached", repo, .{ .sha = first });
    const detached = try s.status(repo);
    try expectEqual(.detached, detached.tip);
    try expectEqualStrings("", detached.branch);
    try expectEqual(1, detached.totalCommits);
    try expectEqualStrings(first, try revParse(s, "work", "HEAD"));
    try expectChanges(&.{.{ .path = "new.txt", .kind = .untracked }}, detached.changes);
    try expectEqual(1, detached.branches.len);

    _ = try s.expectFailure(.@"Git.CheckoutDetached", repo, .{ .sha = "0000000000000000000000000000000000000000" });
    try expectEqualStrings(first, try revParse(s, "work", "HEAD"));
    // Back on the branch from there.
    try s.call(.@"Git.Switch", repo, .{ .branch = "main" });
    try expectEqual(2, (try s.status(repo)).totalCommits);
}

test "a branch is renamed, the current one too, but not to a name that is taken" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });

    try s.call(.@"Git.BranchRename", repo, .{ .branch = "topic", .name = "feature/topic" });
    try expect(!try hasBranch(s, "work", "topic"));
    try expect(try hasBranch(s, "work", "feature/topic"));
    try s.call(.@"Git.BranchRename", repo, .{ .branch = "main", .name = "trunk" });
    const renamed = try s.status(repo);
    try expectEqualStrings("trunk", renamed.branch);
    try expectEqual(2, renamed.branches.len);

    const taken = try s.expectFailure(.@"Git.BranchRename", repo, .{ .branch = "trunk", .name = "feature/topic" });
    try expect(std.mem.find(u8, taken, "already exists") != null);
    _ = try s.expectFailure(.@"Git.BranchRename", repo, .{ .branch = "nowhere", .name = "somewhere" });
    _ = try s.expectFailure(.@"Git.BranchRename", repo, .{ .branch = "trunk", .name = "two..dots" });
    try expectEqualStrings("trunk", (try s.status(repo)).branch);
}

test "a branch is deleted merged or not, the current one after a switch to the default, never the default" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "unmerged" });
    try s.commitFile("work", "b.txt", "b\n", "A commit only this branch has");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    _ = try s.git("work", &.{ "branch", "merged" });

    // A branch with commits no other has is deleted all the same: the dialog says it can't be undone.
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "unmerged", .deleteRemote = false });
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "merged", .deleteRemote = true });
    try expectEqual(1, (try s.status(repo)).branches.len);

    // The current branch: the default branch is checked out first, with the changes along.
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "current" });
    try s.write("work/new.txt", "new\n");
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "current", .deleteRemote = false });
    const left = try s.status(repo);
    try expectEqualStrings("main", left.branch);
    try expectEqual(1, left.branches.len);
    try expectChanges(&.{.{ .path = "new.txt", .kind = .untracked }}, left.changes);

    // A current branch whose changes the switch would overwrite stays, and so does the change.
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "busy" });
    try s.commitFile("work", "a.txt", "a on busy\n", "Change a on busy");
    try s.write("work/a.txt", "a, changed\n");
    const blocked = try s.expectFailure(.@"Git.BranchDelete", repo, .{ .branch = "busy", .deleteRemote = false });
    try expect(std.mem.find(u8, blocked, "would be overwritten") != null);
    try expectEqualStrings("busy", (try s.status(repo)).branch);
    try expect(try hasBranch(s, "work", "busy"));
    try s.call(.@"Git.ResetHard", repo, {});
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });

    const default = try s.expectFailure(.@"Git.BranchDelete", repo, .{ .branch = "main", .deleteRemote = false });
    try expect(std.mem.find(u8, default, "default branch") != null);
    _ = try s.expectFailure(.@"Git.BranchDelete", repo, .{ .branch = "nowhere", .deleteRemote = false });
    try expect(try hasBranch(s, "work", "main"));
}

test "a published branch is deleted on the remote too when asked, and renaming one unpublishes it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "Add a" }});
    for ([_][]const u8{ "gone-too", "kept-there", "renamed" }) |branch| {
        _ = try s.git("work", &.{ "branch", branch });
        _ = try s.git("work", &.{ "push", "--quiet", "--set-upstream", "origin", branch });
    }
    _ = try s.git("work", &.{ "branch", "local-only" });
    try expectEqual(4, (try s.status(repo)).published.len);

    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "gone-too", .deleteRemote = true });
    try expect(!try hasBranch(s, "work", "gone-too"));
    try expect(!try hasBranch(s, "origin.git", "gone-too"));
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "kept-there", .deleteRemote = false });
    try expect(!try hasBranch(s, "work", "kept-there"));
    try expect(try hasBranch(s, "origin.git", "kept-there"));
    // A branch the remote doesn't have: there is nothing to delete there.
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "local-only", .deleteRemote = true });
    try expect(!try hasBranch(s, "work", "local-only"));
    // A branch the remote lost since the last fetch: the local one goes, and what the last fetch
    // saw of the remote's.
    _ = try s.git("work", &.{ "branch", "lost-there" });
    _ = try s.git("work", &.{ "push", "--quiet", "--set-upstream", "origin", "lost-there" });
    _ = try s.git("origin.git", &.{ "branch", "--delete", "--force", "lost-there" });
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "lost-there", .deleteRemote = true });
    try expect(!try hasBranch(s, "work", "lost-there"));
    try s.gitFails("work", &.{ "rev-parse", "--verify", "--quiet", "refs/remotes/origin/lost-there" });

    // The new name is unpublished, and the remote keeps the old one.
    try s.call(.@"Git.BranchRename", repo, .{ .branch = "renamed", .name = "new-name" });
    const after = try s.status(repo);
    try expectEqual(1, after.published.len);
    try expectEqualStrings("main", after.published[0]);
    try expect(try hasBranch(s, "origin.git", "renamed"));
    try expect(!try hasBranch(s, "origin.git", "new-name"));
    try s.gitFails("work", &.{ "rev-parse", "--verify", "--quiet", "new-name@{upstream}" });

    // A remote that refuses: the local branch stays, with its upstream, to be tried again. The
    // deletion on the remote failed (ADR 0165), the remote reached, and git's words say why.
    _ = try s.git("work", &.{ "branch", "refused" });
    _ = try s.git("work", &.{ "push", "--quiet", "--set-upstream", "origin", "refused" });
    _ = try s.git("origin.git", &.{ "config", "receive.denyDeletes", "true" });
    const deletion: t.DeleteBranchRequest = .{ .branch = "refused", .deleteRemote = true };
    const declined = try s.expectError(.@"Git.BranchDelete", .@"Remote.Failed", repo, deletion);
    try expect(std.mem.find(u8, declined, "deletion prohibited") != null);
    try expect(try hasBranch(s, "work", "refused"));
    try expect(try hasBranch(s, "origin.git", "refused"));
    try expectEqual(2, (try s.status(repo)).published.len);
}

test "the current branch is deleted where a tag has its name: it is left first, and the tag stays" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    _ = try s.git("work", &.{ "switch", "--quiet", "--create", "foo" });
    try s.commitFile("work", "b.txt", "b\n", "Second");
    // git's short name of the branch is then `heads/foo`.
    _ = try s.git("work", &.{ "tag", "foo" });
    try expectEqualStrings("heads/foo\n", try s.git("work", &.{ "symbolic-ref", "--short", "HEAD" }));

    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "foo", .deleteRemote = false });
    try expectEqualStrings("main", (try s.status(repo)).branch);
    try expect(!try hasBranch(s, "work", "foo"));
    try expectEqualStrings("foo\n", try s.git("work", &.{ "tag", "--list", "foo" }));
}

// ---- the branches of the sidebar and of the remotes (ADR 0215) ----

/// The value of `key` in the config of the repository `name`, which must be set.
fn configOf(s: *Sandbox, name: []const u8, key: []const u8) ![]const u8 {
    return std.mem.trimEnd(u8, try s.git(name, &.{ "config", "--get", key }), "\n");
}

/// The remote and the branch to merge that the config of the repository `name` gives `branch`.
fn expectUpstream(s: *Sandbox, name: []const u8, branch: []const u8, remote: []const u8, merge: []const u8) !void {
    try expectEqualStrings(remote, try configOf(s, name, try s.arena().print("branch.{s}.remote", .{branch})));
    try expectEqualStrings(merge, try configOf(s, name, try s.arena().print("branch.{s}.merge", .{branch})));
}

/// The branch `branch` of the repository `name` has no upstream in its config.
fn expectNoUpstream(s: *Sandbox, name: []const u8, branch: []const u8) !void {
    try s.gitFails(name, &.{ "config", "--get", try s.arena().print("branch.{s}.remote", .{branch}) });
    try s.gitFails(name, &.{ "config", "--get", try s.arena().print("branch.{s}.merge", .{branch}) });
}

/// A repository `seed` with a commit on `main` and on each of `branches` a commit of its own, a
/// bare repository `origin.git` they are pushed to, and its clone `work`: the path of `work`.
fn cloneOfOrigin(s: *Sandbox, branches: []const []const u8) ![]const u8 {
    _ = try s.init("seed");
    try s.commitFile("seed", "a.txt", "a\n", "Add a");
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    const origin = try s.path("origin.git");
    _ = try s.git("seed", &.{ "push", "--quiet", origin, "main" });
    for (branches) |branch| {
        _ = try s.git("seed", &.{ "switch", "--quiet", "--create", branch, "main" });
        try s.commitFile("seed", "b.txt", try s.arena().print("{s}\n", .{branch}), branch);
        _ = try s.git("seed", &.{ "push", "--quiet", origin, branch });
    }
    _ = try s.git("seed", &.{ "switch", "--quiet", "main" });
    _ = try s.git("", &.{ "clone", "--quiet", origin, "work" });
    try s.identify("work");
    return s.path("work");
}

test "a branch `a` and a branch `a/b` can't both be made, either way" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("files");
    // The reftable store, where the git of the test has it.
    const reftable = if (s.git("", &.{ "init", "--quiet", "--ref-format=reftable", "reftable" })) |_|
        true
    else |e| switch (e) {
        error.GitFailed => false,
        else => return e,
    };
    if (reftable) {
        try s.identify("reftable");
        try expectEqualStrings("reftable\n", try s.git("reftable", &.{ "rev-parse", "--show-ref-format" }));
    }
    const stores = [_][]const u8{ "files", "reftable" };
    for (stores[0 .. @as(usize, 1) + @intFromBool(reftable)]) |name| {
        const repo = try s.path(name);
        try s.commitFile(name, "a.txt", "a\n", "Add a");
        // `a`, then `a/b`.
        try s.call(.@"Git.Branch", repo, .{ .name = "a" });
        _ = try s.expectFailure(.@"Git.Branch", repo, .{ .name = "a/b" });
        try s.gitFails(name, &.{ "switch", "--quiet", "--create", "a/b" });
        try s.gitFails(name, &.{ "rev-parse", "--verify", "--quiet", "refs/heads/a/b" });
        // `c/d`, then `c`.
        try s.call(.@"Git.Branch", repo, .{ .name = "c/d" });
        _ = try s.expectFailure(.@"Git.Branch", repo, .{ .name = "c" });
        try s.gitFails(name, &.{ "switch", "--quiet", "--create", "c" });
        try s.gitFails(name, &.{ "rev-parse", "--verify", "--quiet", "refs/heads/c" });
        // A rename into either is refused too.
        _ = try s.expectFailure(.@"Git.BranchRename", repo, .{ .branch = "a", .name = "c" });
        _ = try s.expectFailure(.@"Git.BranchRename", repo, .{ .branch = "c/d", .name = "a/e" });
        const status = try s.status(repo);
        try expectEqual(3, status.branches.len);
        try expectEqualStrings("main", status.branch);
    }
}

test "no branch name git takes has an empty part between slashes" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    for ([_][]const u8{ "x//y", "x/", "/x", "x/y/", "//" }) |name| {
        _ = try s.expectFailure(.@"Git.Branch", repo, .{ .name = name });
        try s.gitFails("work", &.{ "switch", "--quiet", "--create", name });
        try s.gitFails("work", &.{ "check-ref-format", "--branch", name });
    }
    try expectEqual(1, (try s.status(repo)).branches.len);
}

test "a page named by a branch's full ref reads the branch, not a tag of its name, and the next page continues it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    try s.commitFile("work", "a.txt", "2\n", "Second");
    _ = try s.git("work", &.{ "switch", "--quiet", "--create", "topic" });
    try s.commitFile("work", "a.txt", "3\n", "Third");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    _ = try s.git("work", &.{ "tag", "topic", "HEAD~1" });

    // The short name is the tag's: git takes a tag before a branch.
    const short = try s.call(.@"Git.Log", repo, .{ .from = "topic", .offset = 0, .limit = 50 });
    try expectEqual(1, short.total);
    try expectEqualStrings("First", short.commits[0].summary);
    // The full ref is the branch's.
    const page = try s.call(.@"Git.Log", repo, .{ .from = "refs/heads/topic", .offset = 0, .limit = 2 });
    try expectEqual(3, page.total);
    try expectEqual(2, page.commits.len);
    try expectEqualStrings("Third", page.commits[0].summary);
    try expectEqualStrings("Second", page.commits[1].summary);
    const newest = page.commits[0].sha;

    // The branch moves on, and then away; the next page from its newest sha loaded continues
    // what was loaded.
    const moves = [_][]const []const u8{
        &.{ "commit", "--quiet", "--allow-empty", "-m", "Fourth" },
        &.{ "reset", "--quiet", "--hard", "main~1" },
    };
    _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
    for (moves) |move| {
        _ = try s.git("work", move);
        const next = try s.call(.@"Git.Log", repo, .{ .from = newest, .offset = 2, .limit = 50 });
        try expectEqual(3, next.total);
        try expectEqual(1, next.commits.len);
        try expectEqualStrings("First", next.commits[0].summary);
    }
    const moved = try s.call(.@"Git.Log", repo, .{ .from = "refs/heads/topic", .offset = 0, .limit = 50 });
    try expectEqual(1, moved.total);
}

test "a page named by refs/remotes/<remote>/<name> reads the remote's branch, and the next page continues it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try cloneOfOrigin(s, &.{"topic"});
    try s.commitFile("seed", "a.txt", "main 2\n", "Main 2");
    _ = try s.git("seed", &.{ "switch", "--quiet", "topic" });
    try s.commitFile("seed", "b.txt", "topic 2\n", "Topic 2");
    _ = try s.git("seed", &.{ "push", "--quiet", try s.path("origin.git"), "main", "topic" });
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    // A local branch named as the remote's, at another commit.
    _ = try s.git("work", &.{ "branch", "origin/topic", "main" });

    // The short name is the local branch's: git takes a local branch before a remote's.
    const short = try s.call(.@"Git.Log", repo, .{ .from = "origin/topic", .offset = 0, .limit = 50 });
    try expectEqual(1, short.total);
    try expectEqualStrings("Add a", short.commits[0].summary);
    // The full ref is the remote's.
    const page = try s.call(.@"Git.Log", repo, .{ .from = "refs/remotes/origin/topic", .offset = 0, .limit = 1 });
    try expectEqual(3, page.total);
    try expectEqualStrings("Topic 2", page.commits[0].summary);
    const newest = page.commits[0].sha;

    // The remote's branch moves on, and is fetched.
    try s.commitFile("seed", "b.txt", "topic 3\n", "Topic 3");
    _ = try s.git("seed", &.{ "push", "--quiet", try s.path("origin.git"), "topic" });
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    const moved = try s.call(.@"Git.Log", repo, .{ .from = "refs/remotes/origin/topic", .offset = 0, .limit = 1 });
    try expectEqual(4, moved.total);
    try expectEqualStrings("Topic 3", moved.commits[0].summary);
    const next = try s.call(.@"Git.Log", repo, .{ .from = newest, .offset = 1, .limit = 50 });
    try expectEqual(3, next.total);
    try expectEqual(2, next.commits.len);
    try expectEqualStrings("topic", next.commits[0].summary);
    try expectEqualStrings("Add a", next.commits[1].summary);
}

test "a switch to a branch another worktree has checked out is refused, and changes nothing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "worktree", "add", "--quiet", "-b", "side", try s.path("wt-1") });
    try s.write("work/a.txt", "a, changed\n");

    const refused = try s.expectFailure(.@"Git.Switch", repo, .{ .branch = "side" });
    // git's words name the worktree.
    try expect(std.mem.find(u8, refused, try s.path("wt-1")) != null);
    const stayed = try s.status(repo);
    try expectEqualStrings("main", stayed.branch);
    try expectChanges(&.{.{ .path = "a.txt", .kind = .modified }}, stayed.changes);
    try expectEqualStrings("side", (try s.status(try s.path("wt-1"))).branch);
}

test "for-each-ref lists a remote's branches, its HEAD as a symref, and a local branch's upstream as a full ref" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try cloneOfOrigin(s, &.{"feature/x"});
    _ = try s.git("work", &.{ "branch", "--quiet", "--track", "mine", "origin/feature/x" });
    // Names that sort around a folder: `-` and `0` are on either side of `/`.
    for ([_][]const u8{ "loose", "a-b", "a/c", "a0" }) |branch| _ = try s.git("work", &.{ "branch", branch });

    const refs = try s.git("work", &.{
        "for-each-ref", "--format=%(refname)%00%(symref)%00%(upstream)", "refs/heads", "refs/remotes",
    });
    try expectEqualStrings(
        "refs/heads/a-b\x00\x00\n" ++
            "refs/heads/a/c\x00\x00\n" ++
            "refs/heads/a0\x00\x00\n" ++
            "refs/heads/loose\x00\x00\n" ++
            "refs/heads/main\x00\x00refs/remotes/origin/main\n" ++
            "refs/heads/mine\x00\x00refs/remotes/origin/feature/x\n" ++
            "refs/remotes/origin/HEAD\x00refs/remotes/origin/main\x00\n" ++
            "refs/remotes/origin/feature/x\x00\x00\n" ++
            "refs/remotes/origin/main\x00\x00\n",
        refs,
    );
}

test "the status lists the remotes' branches, by their remotes, with the one HEAD names and who tracks each" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try cloneOfOrigin(s, &.{ "feature/x", "topic" });
    _ = try s.git("work", &.{ "branch", "--quiet", "--track", "zed", "origin/feature/x" });
    _ = try s.git("work", &.{ "branch", "--quiet", "--track", "mine", "origin/feature/x" });
    // A local branch of a remote's name that tracks nothing, and one named as a remote's ref.
    _ = try s.git("work", &.{ "branch", "--no-track", "topic", "main" });
    _ = try s.git("work", &.{ "branch", "--no-track", "origin/topic", "main" });
    // `team/one`, a remote whose name has a slash, with a branch of its own.
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "one.git" });
    _ = try s.git("seed", &.{ "push", "--quiet", try s.path("one.git"), "main:side" });
    _ = try s.git("work", &.{ "remote", "add", "team/one", try s.path("one.git") });
    _ = try s.git("work", &.{ "fetch", "--quiet", "team/one" });

    const Want = struct { []const u8, []const u8, bool, ?[]const u8 };
    const wanted = [_]Want{
        .{ "origin", "feature/x", false, "mine" },
        .{ "origin", "main", true, "main" },
        .{ "origin", "topic", false, null },
        .{ "team/one", "side", false, null },
    };
    const status = try s.status(repo);
    try expectEqual(wanted.len, status.remoteBranches.len);
    for (wanted, status.remoteBranches) |want, got| {
        try expectEqualStrings(want[0], got.remote);
        try expectEqualStrings(want[1], got.branch);
        if (!std.mem.eql(u8, want[0], "team/one")) try expectEqual(want[2], got.head);
        if (want[3]) |by| try expectEqualStrings(by, got.trackedBy.?) else try expectEqual(null, got.trackedBy);
    }
    // The current branch tracks it before the first by name.
    _ = try s.git("work", &.{ "switch", "--quiet", "zed" });
    try expectEqualStrings("zed", (try s.status(repo)).remoteBranches[0].trackedBy.?);
    // Pruned, a remote's branch is gone from the status.
    _ = try s.git("origin.git", &.{ "branch", "--delete", "--force", "topic" });
    try s.call(.@"Git.Fetch", repo, .{ .branch = "zed" });
    for ((try s.status(repo)).remoteBranches) |left| try expect(!std.mem.eql(u8, left.branch, "topic"));
    // On no branch, a fetch names none, and fetches `origin` (ADR 0277).
    _ = try s.git("work", &.{ "switch", "--quiet", "--detach" });
    _ = try s.git("origin.git", &.{ "branch", "late", "main" });
    try s.call(.@"Git.Fetch", repo, .{ .branch = null });
    const late = for ((try s.status(repo)).remoteBranches) |got| {
        if (std.mem.eql(u8, got.branch, "late")) break got;
    } else return error.TestUnexpectedResult;
    try expectEqualStrings("origin", late.remote);
}

test "a remote's name may hold a slash, and its branches' refs are cut by the remotes `git remote` lists" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try cloneOfOrigin(s, &.{});
    // A second bare repository with a branch `side`.
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "one.git" });
    _ = try s.git("seed", &.{ "switch", "--quiet", "--create", "side" });
    try s.commitFile("seed", "b.txt", "side\n", "Side");
    _ = try s.git("seed", &.{ "push", "--quiet", try s.path("one.git"), "main", "side" });

    // `team/one`: its branches are under refs/remotes/team/one/, and a branch made to track one
    // has it as its remote.
    _ = try s.git("work", &.{ "remote", "add", "team/one", try s.path("one.git") });
    try expectEqualStrings("origin\nteam/one\n", try s.git("work", &.{"remote"}));
    _ = try s.git("work", &.{ "fetch", "--quiet", "team/one" });
    try expectEqualStrings(try revParse(s, "seed", "main"), try revParse(s, "work", "refs/remotes/team/one/main"));
    try expectEqualStrings(try revParse(s, "seed", "side"), try revParse(s, "work", "refs/remotes/team/one/side"));
    try switchTrack(s, "side", "team/one", "side");
    try expectUpstream(s, "work", "side", "team/one", "refs/heads/side");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });

    // `git remote add` refuses a remote whose refs would share a folder with another's, but the
    // config can name one: `team`, whose refs start with refs/remotes/team/ as team/one's do.
    try s.gitFails("work", &.{ "remote", "add", "team", try s.path("origin.git") });
    _ = try s.git("work", &.{ "config", "remote.team.url", try s.path("origin.git") });
    _ = try s.git("work", &.{ "config", "remote.team.fetch", "+refs/heads/*:refs/remotes/team/*" });
    try expectEqualStrings("origin\nteam\nteam/one\n", try s.git("work", &.{"remote"}));
    _ = try s.git("work", &.{ "fetch", "--quiet", "team" });
    // team's branches and team/one's: each is cut right by the longest remote that starts it.
    try expectEqualStrings(
        "refs/remotes/team/HEAD\nrefs/remotes/team/main\n" ++
            "refs/remotes/team/one/HEAD\nrefs/remotes/team/one/main\nrefs/remotes/team/one/side\n",
        try s.git("work", &.{ "for-each-ref", "--format=%(refname)", "refs/remotes/team" }),
    );
    try expectEqualStrings(try revParse(s, "seed", "main"), try revParse(s, "work", "refs/remotes/team/main"));
    // Both remotes' refspecs map team/one's branches: git makes the branch, sets no upstream,
    // refuses the rest as ambiguous and leaves the branch behind, unswitched.
    const ambiguous = try switchTrackFails(s, "both", "team/one", "main");
    try expect(std.mem.find(u8, ambiguous, "ambiguous information for ref") != null);
    try expect(try hasBranch(s, "work", "both"));
    try expectNoUpstream(s, "work", "both");
    try expectEqualStrings("main", (try s.status(try s.path("work"))).branch);
}

test "a fetch with `--prune` drops the remote's branch the remote no longer has" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try cloneOfOrigin(s, &.{ "feature/x", "kept" });
    try expectEqual(1, (try s.status(repo)).published.len);
    try expect((try s.git("work", &.{ "rev-parse", "--verify", "--quiet", "refs/remotes/origin/feature/x" })).len != 0);
    _ = try s.git("origin.git", &.{ "branch", "--delete", "--force", "feature/x" });

    try s.call(.@"Git.Fetch", repo, .{ .branch = "main" });
    try s.gitFails("work", &.{ "rev-parse", "--verify", "--quiet", "refs/remotes/origin/feature/x" });
    try expect((try s.git("work", &.{ "rev-parse", "--verify", "--quiet", "refs/remotes/origin/kept" })).len != 0);
    try expectEqualStrings(
        "refs/remotes/origin/main\n",
        try s.git("work", &.{ "symbolic-ref", "refs/remotes/origin/HEAD" }),
    );
}

test "a fetch of a remote by its name fetches a remote added, which the branch doesn't track" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try cloneOfOrigin(s, &.{});
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "fork.git" });
    _ = try s.git("seed", &.{ "push", "--quiet", try s.path("fork.git"), "main:side" });
    _ = try s.git("work", &.{ "remote", "add", "fork", try s.path("fork.git") });
    // fork is listed, with no branch yet.
    try expectEqualStrings("fork", (try s.status(repo)).remotes[0].name);
    for ((try s.status(repo)).remoteBranches) |got| try expect(!std.mem.eql(u8, got.remote, "fork"));

    try s.call(.@"Git.Fetch", repo, .{ .branch = "main", .remotes = .{ .named = "fork" } });
    try expectEqualStrings(try revParse(s, "seed", "main"), try revParse(s, "work", "refs/remotes/fork/side"));
    const fetched = for ((try s.status(repo)).remoteBranches) |got| {
        if (std.mem.eql(u8, got.remote, "fork")) break got;
    } else return error.TestUnexpectedResult;
    try expectEqualStrings("side", fetched.branch);
    // A name the repository has no remote of fails as git says.
    const unknown = try s.expectError(.@"Git.Fetch", .@"Remote.Failed", repo, .{
        .branch = "main",
        .remotes = .{ .named = "nope" },
    });
    try expect(std.mem.find(u8, unknown, "'nope' does not appear to be a git repository") != null);
}

test "a fetch of all remotes fetches each, and prunes each" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try cloneOfOrigin(s, &.{"feature/x"});
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "fork.git" });
    _ = try s.git("seed", &.{ "push", "--quiet", try s.path("fork.git"), "main:side" });
    _ = try s.git("work", &.{ "remote", "add", "fork", try s.path("fork.git") });
    // origin gets a branch and loses one, which the fetch of every remote sees too.
    _ = try s.git("origin.git", &.{ "branch", "late", "main" });
    _ = try s.git("origin.git", &.{ "branch", "--delete", "--force", "feature/x" });

    try s.call(.@"Git.Fetch", repo, .{ .branch = null, .remotes = .all });
    try expectEqualStrings(try revParse(s, "seed", "main"), try revParse(s, "work", "refs/remotes/fork/side"));
    try expectEqualStrings(try revParse(s, "seed", "main"), try revParse(s, "work", "refs/remotes/origin/late"));
    try s.gitFails("work", &.{ "rev-parse", "--verify", "--quiet", "refs/remotes/origin/feature/x" });
    // A remote that can't be reached fails the fetch, as git says.
    _ = try s.git("work", &.{ "remote", "add", "gone", try s.path("gone.git") });
    const said = try s.expectError(.@"Git.Fetch", .@"Remote.Failed", repo, .{ .branch = null, .remotes = .all });
    try expect(std.mem.find(u8, said, "gone.git") != null);
}

/// The switch of `work` to a branch `branch` made from the branch `name` of `remote`, tracking it,
/// by the executor of `Git.Switch`: `git switch --quiet --create <branch> --track
/// refs/remotes/<remote>/<name>`.
fn switchTrack(s: *Sandbox, branch: []const u8, remote: []const u8, name: []const u8) !void {
    const request: t.SwitchRequest = .{ .branch = branch, .track = .{ .remote = remote, .branch = name } };
    try s.call(.@"Git.Switch", try s.path("work"), request);
}

/// The same, which git refuses: what it said.
fn switchTrackFails(s: *Sandbox, branch: []const u8, remote: []const u8, name: []const u8) ![]const u8 {
    const request: t.SwitchRequest = .{ .branch = branch, .track = .{ .remote = remote, .branch = name } };
    return s.expectFailure(.@"Git.Switch", try s.path("work"), request);
}

test "a switch --create --track makes the branch with that upstream, checks it out and brings the changes along" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try cloneOfOrigin(s, &.{"topic/x"});
    try s.write("work/a.txt", "a, changed\n");
    try s.write("work/new.txt", "new\n");

    try switchTrack(s, "topic/x", "origin", "topic/x");
    const status = try s.status(repo);
    try expectEqualStrings("topic/x", status.branch);
    try expectEqualStrings(try revParse(s, "work", "refs/remotes/origin/topic/x"), try revParse(s, "work", "HEAD"));
    try expectUpstream(s, "work", "topic/x", "origin", "refs/heads/topic/x");
    try expectEqualStrings(
        "refs/remotes/origin/topic/x\n",
        try s.git("work", &.{ "for-each-ref", "--format=%(upstream)", "refs/heads/topic/x" }),
    );
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "new.txt", .kind = .untracked },
    }, status.changes);
    try expectEqualStrings("a, changed\n", try s.read("work/a.txt"));
    try expectEqualStrings("topic/x\n", try s.read("work/b.txt"));
}

test "a switch --create --track is refused where the name is taken or the remote's branch is not, and changes nothing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try cloneOfOrigin(s, &.{ "loose", "elsewhere", "busy" });
    const main = try revParse(s, "work", "main");
    // A local branch of the remote's name that tracks nothing, and one that tracks another.
    _ = try s.git("work", &.{ "branch", "--no-track", "loose", "main" });
    _ = try s.git("work", &.{ "branch", "--track", "elsewhere", "origin/main" });
    try s.write("work/new.txt", "new\n");

    // git's words name the branch that is there.
    const taken = try switchTrackFails(s, "loose", "origin", "loose");
    try expect(std.mem.find(u8, taken, "'loose' already exists") != null);
    try expectEqualStrings(main, try revParse(s, "work", "loose"));
    try expectNoUpstream(s, "work", "loose");
    _ = try switchTrackFails(s, "elsewhere", "origin", "elsewhere");
    try expectEqualStrings(main, try revParse(s, "work", "elsewhere"));
    try expectUpstream(s, "work", "elsewhere", "origin", "refs/heads/main");
    // A remote's branch that is not there.
    _ = try switchTrackFails(s, "gone", "origin", "gone");
    try expect(!try hasBranch(s, "work", "gone"));

    const stayed = try s.status(repo);
    try expectEqualStrings("main", stayed.branch);
    try expectEqualStrings(main, try revParse(s, "work", "HEAD"));
    try expectChanges(&.{.{ .path = "new.txt", .kind = .untracked }}, stayed.changes);

    // A change the switch would overwrite, which git refuses to carry, is stashed and restored
    // over the branch made, with its upstream: here a file added that the remote's branch has
    // too, whose restore conflicts.
    try s.write("work/b.txt", "b, here\n");
    _ = try s.git("work", &.{ "add", "--", "b.txt" });
    const conflicted = try switchTrackFails(s, "busy", "origin", "busy");
    try expect(std.mem.find(u8, conflicted, "restored with conflicts") != null);
    const busy = try s.status(repo);
    try expectEqualStrings("busy", busy.branch);
    try expectUpstream(s, "work", "busy", "origin", "refs/heads/busy");
    try expectEqual(1, busy.conflicts.len);
    try expectEqualStrings("b.txt", busy.conflicts[0].path);
    try expectEqualStrings("", try s.git("work", &.{ "stash", "list" }));
}

test "a switch --create --track makes that upstream whatever branch.autoSetupMerge and checkout.defaultRemote say" {
    const s = try Sandbox.create();
    defer s.destroy();
    const settings = [_][]const u8{ "false", "true", "always", "inherit", "simple" };
    _ = try cloneOfOrigin(s, &settings);
    // A second remote with the same branches, which `checkout.defaultRemote` names.
    _ = try s.git("work", &.{ "remote", "add", "upstream", try s.path("origin.git") });
    _ = try s.git("work", &.{ "fetch", "--quiet", "upstream" });
    _ = try s.git("work", &.{ "config", "checkout.defaultRemote", "upstream" });

    for (settings) |setting| {
        _ = try s.git("work", &.{ "config", "branch.autoSetupMerge", setting });
        try switchTrack(s, setting, "origin", setting);
        try expectUpstream(s, "work", setting, "origin", try s.arena().print("refs/heads/{s}", .{setting}));
        _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    }
}

// ---- merging, rebasing, cherry-picking and resetting ----

/// How many parents the commit `rev` of the repository `name` has.
fn parentsOf(s: *Sandbox, name: []const u8, rev: []const u8) !usize {
    const line = try s.git(name, &.{ "show", "--no-patch", "--format=%P", rev });
    var parents = std.mem.tokenizeAny(u8, line, " \n");
    var n: usize = 0;
    while (parents.next()) |_| n += 1;
    return n;
}

/// Makes the commit of `file` with `data` on the branch `branch` of the repository `name`, and
/// goes back to the branch that was current.
fn commitOn(
    s: *Sandbox,
    name: []const u8,
    branch: []const u8,
    file: []const u8,
    data: []const u8,
    summary: []const u8,
) !void {
    const current = std.mem.trimEnd(u8, try s.git(name, &.{ "branch", "--show-current" }), "\n");
    _ = try s.git(name, &.{ "switch", "--quiet", branch });
    try s.commitFile(name, file, data, summary);
    _ = try s.git(name, &.{ "switch", "--quiet", current });
}

test "a merge fast-forwards or makes a merge commit, and one that stops at a conflict is continued or aborted" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    try commitOn(s, "work", "topic", "b.txt", "b\n", "Add b on topic");

    // The current branch has no commit of its own: it moves to the other, and then is up to date.
    try s.call(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    try expectEqualStrings(try revParse(s, "work", "topic"), try revParse(s, "work", "main"));
    try s.call(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    try expectEqual(2, (try s.status(repo)).totalCommits);

    // Both have commits of their own: a merge commit with git's message, and a new file comes along.
    try s.commitFile("work", "c.txt", "c\n", "Add c on main");
    try commitOn(s, "work", "topic", "d.txt", "d\n", "Add d on topic");
    try s.write("work/notes.txt", "notes\n");
    try s.call(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    const merged = try s.status(repo);
    try expectEqual(null, merged.operation);
    try expectEqual(5, merged.totalCommits);
    try expectEqualStrings("Merge branch 'topic'", merged.commits[0].summary);
    try expectEqual(2, try parentsOf(s, "work", "HEAD"));
    // The history says which commit is a merge: the one of two parents, not those of one, nor the first.
    try expect(merged.commits[0].merge);
    for (merged.commits[1..]) |commit| try expect(!commit.merge);
    const page = try s.call(.@"Git.Log", repo, .{ .from = merged.commits[0].sha, .offset = 0, .limit = 2 });
    try expect(page.commits[0].merge and !page.commits[1].merge);
    // Each commit names its parents, the merge both, the first commit none; the graph lays them out.
    try expectEqual(2, merged.commits[0].parents.len);
    const second = std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "HEAD^2" }), "\n");
    try expectEqualStrings(second, merged.commits[0].parents[1]);
    try expectEqual(0, merged.commits[merged.commits.len - 1].parents.len);
    try expectChanges(&.{.{ .path = "notes.txt", .kind = .untracked }}, merged.changes);
    try expectEqualStrings("d\n", try s.read("work/d.txt"));
    try s.remove("work/notes.txt");

    // Both changed the same line: the merge stops and waits as a merge, and is given up.
    try commitOn(s, "work", "topic", "a.txt", "theirs\n", "Change a on topic");
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    const before = try revParse(s, "work", "HEAD");
    const cause = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    try expect(std.mem.find(u8, cause, "CONFLICT") != null);
    const stopped = try s.status(repo);
    try expectEqual(.merge, stopped.operation.?);
    try expectEqual(1, stopped.conflicts.len);
    try expectEqualStrings("a.txt", stopped.conflicts[0].path);
    // Another merge doesn't start while one waits.
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    try s.call(.@"Git.Abort", repo, {});
    const aborted = try s.status(repo);
    try expectEqual(null, aborted.operation);
    try expectEqual(0, aborted.changes.len);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("ours\n", try s.read("work/a.txt"));

    // Again, resolved and continued: a merge commit with the side taken.
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    const resolved = try s.status(repo);
    try expectEqual(.merge, resolved.operation.?);
    try expectEqual(0, resolved.conflicts.len);
    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expectEqual(0, continued.changes.len);
    try expectEqualStrings("Merge branch 'topic'", continued.commits[0].summary);
    try expectEqual(2, try parentsOf(s, "work", "HEAD"));
    try expectEqualStrings("theirs\n", try s.read("work/a.txt"));

    // A branch that is not there, a name that looks like an option, and a change the merge would overwrite.
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "nowhere", .strategy = .merge });
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "--abort", .strategy = .merge });
    try commitOn(s, "work", "topic", "a.txt", "theirs again\n", "Change a on topic again");
    try s.write("work/a.txt", "a, changed\n");
    const blocked = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    try expect(std.mem.find(u8, blocked, "would be overwritten") != null);
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings("a, changed\n", try s.read("work/a.txt"));
}

test "a squash merge makes one commit of the changes of a branch, none when they are in, and may leave conflicts" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    try commitOn(s, "work", "topic", "b.txt", "b\n", "Add b on topic");
    try commitOn(s, "work", "topic", "c.txt", "c\n", "Add c on topic");
    try s.commitFile("work", "d.txt", "d\n", "Add d on main");

    try s.call(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .squash });
    const squashed = try s.status(repo);
    try expectEqual(null, squashed.operation);
    try expectEqual(0, squashed.changes.len);
    try expectEqual(3, squashed.totalCommits);
    try expect(std.mem.startsWith(u8, squashed.commits[0].summary, "Squashed commit"));
    try expectEqual(1, try parentsOf(s, "work", "HEAD"));
    try expectEqualStrings("b\n", try s.read("work/b.txt"));
    try expectEqualStrings("c\n", try s.read("work/c.txt"));
    try expect(!try s.exists("work/.git/SQUASH_MSG"));

    // The changes are in already: nothing is committed, and git's message of the squash is gone.
    try s.call(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .squash });
    const unchanged = try s.status(repo);
    try expectEqual(3, unchanged.totalCommits);
    try expectEqual(null, unchanged.operation);
    try expect(!try s.exists("work/.git/SQUASH_MSG"));

    // A branch the current one has, with a change in the index: nothing is committed, and the
    // change stays in the index.
    _ = try s.git("work", &.{ "branch", "behind", "HEAD~1" });
    try s.write("work/f.txt", "f\n");
    _ = try s.git("work", &.{ "add", "f.txt" });
    try s.call(.@"Git.Merge", repo, .{ .branch = "behind", .strategy = .squash });
    const staged = try s.status(repo);
    try expectEqual(3, staged.totalCommits);
    try expectEqual(1, staged.changes.len);
    try expectEqualStrings("f.txt", staged.changes[0].path);
    _ = try s.git("work", &.{ "rm", "--quiet", "--cached", "f.txt" });
    try s.remove("work/f.txt");

    // A squash that conflicts waits for its commit as a merge, and is given up.
    try commitOn(s, "work", "topic", "a.txt", "theirs\n", "Change a on topic");
    try commitOn(s, "work", "topic", "e.txt", "e\n", "Add e on topic");
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    const before = try revParse(s, "work", "HEAD");
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .squash });
    const stopped = try s.status(repo);
    try expectEqual(.merge, stopped.operation.?);
    try expectEqualStrings("a.txt", stopped.conflicts[0].path);
    try expect(try s.exists("work/.git/SQUASH_MSG"));
    _ = try s.expectFailure(.@"Git.Continue", repo, {});
    try expectEqual(.merge, (try s.status(repo)).operation.?);
    try s.call(.@"Git.Abort", repo, {});
    const given_up = try s.status(repo);
    try expectEqual(null, given_up.operation);
    try expectEqual(0, given_up.changes.len);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("ours\n", try s.read("work/a.txt"));
    try expect(!try s.exists("work/.git/SQUASH_MSG"));

    // Again, resolved: it still waits, and continued, it is one commit with git's message.
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .squash });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    const resolved = try s.status(repo);
    try expectEqual(.merge, resolved.operation.?);
    try expectEqual(0, resolved.conflicts.len);
    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expectEqual(0, continued.changes.len);
    try expect(std.mem.startsWith(u8, continued.commits[0].summary, "Squashed commit"));
    try expectEqual(1, try parentsOf(s, "work", "HEAD"));
    try expectEqualStrings("theirs\n", try s.read("work/a.txt"));
    try expectEqualStrings("e\n", try s.read("work/e.txt"));
    try expect(!try s.exists("work/.git/SQUASH_MSG"));

    // Resolved to what the branch has, it brings nothing: continuing commits nothing and ends it.
    try commitOn(s, "work", "topic", "a.txt", "theirs again\n", "Change a on topic again");
    try s.commitFile("work", "a.txt", "ours again\n", "Change a on main again");
    const kept = try revParse(s, "work", "HEAD");
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .squash });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .head });
    try s.call(.@"Git.Continue", repo, {});
    const nothing = try s.status(repo);
    try expectEqual(null, nothing.operation);
    try expectEqual(0, nothing.changes.len);
    try expectEqualStrings(kept, try revParse(s, "work", "HEAD"));
    try expect(!try s.exists("work/.git/SQUASH_MSG"));

    // A commit of the user's while it waits ends it too.
    try commitOn(s, "work", "topic", "a.txt", "theirs, third\n", "Change a on topic a third time");
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .squash });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    try s.call(.@"Git.Commit", repo, message("Take the topic"));
    const committed = try s.status(repo);
    try expectEqual(null, committed.operation);
    try expectEqualStrings("Take the topic", committed.commits[0].summary);
    try expect(!try s.exists("work/.git/SQUASH_MSG"));

    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "nowhere", .strategy = .squash });
}

test "a rebase writes the commits of the branch again on top of another, and one that stops is continued or aborted" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "b.txt", "b\n", "Add b on topic");
    try commitOn(s, "work", "main", "c.txt", "c\n", "Add c on main");

    try s.call(.@"Git.Rebase", repo, .{ .branch = "main" });
    const rebased = try s.status(repo);
    try expectEqual(null, rebased.operation);
    try expectEqualStrings("topic", rebased.branch);
    try expectEqual(3, rebased.totalCommits);
    try expectEqualStrings("Add b on topic", rebased.commits[0].summary);
    try expectEqualStrings(try revParse(s, "work", "main"), try revParse(s, "work", "topic~1"));

    // The merge strategy `rebase` does the same.
    try commitOn(s, "work", "main", "d.txt", "d\n", "Add d on main");
    try s.call(.@"Git.Merge", repo, .{ .branch = "main", .strategy = .rebase });
    try expectEqual(4, (try s.status(repo)).totalCommits);
    try expectEqualStrings(try revParse(s, "work", "main"), try revParse(s, "work", "topic~1"));

    // A change of the working tree: git refuses, and nothing changes.
    try commitOn(s, "work", "main", "e.txt", "e\n", "Add e on main");
    try s.write("work/b.txt", "b, changed\n");
    const refused = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
    try expect(std.mem.find(u8, refused, "unstaged changes") != null);
    try expectEqual(4, (try s.status(repo)).totalCommits);
    try expectEqualStrings("b, changed\n", try s.read("work/b.txt"));
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "b.txt" });

    // Two commits that conflict: the rebase stops at the first and waits as a rebase; continued, it
    // stops at the second, which is done as asked (ADR 0187), and continued once more, it is done.
    try commitOn(s, "work", "main", "a.txt", "main 1\n", "Change a on main");
    try s.commitFile("work", "a.txt", "topic 1\n", "First change of a on topic");
    try s.commitFile("work", "a.txt", "topic 2\n", "Second change of a on topic");
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
    const first = try s.status(repo);
    try expectEqual(.rebase, first.operation.?);
    try expectEqualStrings("a.txt", first.conflicts[0].path);
    try s.write("work/a.txt", "main 1, topic 1\n");
    _ = try s.git("work", &.{ "add", "a.txt" });
    try s.call(.@"Git.Continue", repo, {});
    const second = try s.status(repo);
    try expectEqual(.rebase, second.operation.?);
    try expectEqualStrings("a.txt", second.conflicts[0].path);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expectEqual(0, continued.changes.len);
    try expectEqualStrings("topic", continued.branch);
    try expectEqualStrings("topic 2\n", try s.read("work/a.txt"));
    try expectEqualStrings(try revParse(s, "work", "main"), try revParse(s, "work", "topic~3"));

    // Stopped again, and given up: the branch is as it was.
    try commitOn(s, "work", "main", "a.txt", "main 2\n", "Change a on main again");
    const before = try revParse(s, "work", "HEAD");
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "main", .strategy = .rebase });
    try expectEqual(.rebase, (try s.status(repo)).operation.?);
    try s.call(.@"Git.Abort", repo, {});
    const aborted = try s.status(repo);
    try expectEqual(null, aborted.operation);
    try expectEqual(0, aborted.changes.len);
    try expectEqualStrings("topic", aborted.branch);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("topic 2\n", try s.read("work/a.txt"));

    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "nowhere" });
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "--abort" });
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
}

// ADR 0210: a rebase over changes offers to stash them first.
test "a rebase is refused over a change, added or not, and goes on over an untracked file alone" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "b.txt", "b\n", "Add b on topic");
    try commitOn(s, "work", "main", "c.txt", "c\n", "Add c on main");
    const before = try revParse(s, "work", "HEAD");

    // A change not added.
    try s.write("work/b.txt", "b, changed\n");
    const unstaged = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
    try expect(std.mem.find(u8, unstaged, "unstaged changes") != null);
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("b, changed\n", try s.read("work/b.txt"));

    // The same change added.
    _ = try s.git("work", &.{ "add", "b.txt" });
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
    const staged = try s.status(repo);
    try expectEqual(null, staged.operation);
    try expectChanges(&.{.{ .path = "b.txt", .kind = .modified }}, staged.changes);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    _ = try s.git("work", &.{ "reset", "--quiet", "--hard" });

    // An untracked file alone: the rebase goes on, and the file stays.
    try s.write("work/notes.txt", "notes\n");
    try s.call(.@"Git.Rebase", repo, .{ .branch = "main" });
    const rebased = try s.status(repo);
    try expectEqual(null, rebased.operation);
    try expectEqualStrings(try revParse(s, "work", "main"), try revParse(s, "work", "topic~1"));
    try expectChanges(&.{.{ .path = "notes.txt", .kind = .untracked }}, rebased.changes);

    // An untracked file in the way of one the base adds: git refuses, and the file stays.
    try s.remove("work/notes.txt");
    try commitOn(s, "work", "main", "notes.txt", "committed\n", "Add notes on main");
    try s.write("work/notes.txt", "notes\n");
    const in_the_way = try revParse(s, "work", "HEAD");
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings(in_the_way, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("notes\n", try s.read("work/notes.txt"));
}

/// The changes `stashedChanges` makes: `b.txt` changed and `new.txt` untracked.
const stashed_changes = [_]t.Change{
    .{ .path = "b.txt", .kind = .modified },
    .{ .path = "new.txt", .kind = .untracked },
};

/// Changes `b.txt` and writes `new.txt`, which is untracked, in the repository `work`.
fn stashedChanges(s: *Sandbox) !void {
    try s.write("work/b.txt", "b, changed\n");
    try s.write("work/new.txt", "new\n");
}

test "a stash made before a rebase stays while it stops, and pops after an abort or a continue" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "topic\n", "Change a on topic");
    try commitOn(s, "work", "main", "a.txt", "main\n", "Change a on main");
    const before = try revParse(s, "work", "HEAD");

    // Stashed as a switch stashes, the rebase stops at the conflict, and the stash is on the stack.
    // While it waits HEAD is detached, which has no stash: topic's shows once it is over (ADR 0247).
    try stashedChanges(s);
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
    const stopped = try s.status(repo);
    try expectEqual(.rebase, stopped.operation.?);
    try expectEqualStrings("a.txt", stopped.conflicts[0].path);
    try expect(!stopped.stash);
    try expectEqual(1, try stashCount(s, "work"));

    // Given up: the branch is as it was, the stash still there, and the pop brings the changes back.
    try s.call(.@"Git.Abort", repo, {});
    const aborted = try s.status(repo);
    try expectEqual(null, aborted.operation);
    try expectEqualStrings("topic", aborted.branch);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    try expect(aborted.stash);
    try s.call(.@"Git.StashPop", repo, {});
    const restored = try s.status(repo);
    try expect(!restored.stash);
    try expectChanges(&stashed_changes, restored.changes);
    try expectEqualStrings("b, changed\n", try s.read("work/b.txt"));
    try expectEqualStrings("new\n", try s.read("work/new.txt"));

    // Again, resolved and continued: the branch is rebased, and the pop brings the changes back on it.
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
    try expect(!(try s.status(repo)).stash);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expectEqualStrings("topic", continued.branch);
    try expectEqualStrings(try revParse(s, "work", "main"), try revParse(s, "work", "topic~1"));
    try expect(continued.stash);
    try expectEqual(1, try stashCount(s, "work"));
    try s.call(.@"Git.StashPop", repo, {});
    const popped = try s.status(repo);
    try expect(!popped.stash);
    try expectChanges(&stashed_changes, popped.changes);
    try expectEqualStrings("b, changed\n", try s.read("work/b.txt"));
    try expectEqualStrings("new\n", try s.read("work/new.txt"));
    try expectEqualStrings("topic\n", try s.read("work/a.txt"));
}

// ADR 0218: a stash push says whether it stashed, and a stash is restored where nothing was rewritten.

/// `refs/stash` of the repository `work`, which must be there.
fn stashRef(s: *Sandbox) ![]const u8 {
    return std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "--verify", "--quiet", "refs/stash" }), "\n");
}

/// `refs/stash` of the repository `work` is not there: `rev-parse --verify --quiet` fails.
fn noStashRef(s: *Sandbox) !void {
    try s.gitFails("work", &.{ "rev-parse", "--verify", "--quiet", "refs/stash" });
}

const stash_push = [_][]const u8{ "stash", "push", "--quiet", "--include-untracked" };

test "a stash push with nothing to put away leaves refs/stash as it was, and one that stashes moves it" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("work");
    try s.commitFile("work", ".gitignore", "*.log\n", "Ignore logs");
    try s.commitFile("work", "a.txt", "a\n", "Add a");

    // Nothing at all, and no stash yet: git ends well, and makes no ref.
    try noStashRef(s);
    _ = try s.git("work", &stash_push);
    try noStashRef(s);

    // A change of a file git tracks: the ref is made.
    try s.write("work/a.txt", "a, changed\n");
    _ = try s.git("work", &stash_push);
    const first = try stashRef(s);
    try expectEqual(1, try stashCount(s, "work"));

    // Nothing again, with a stash there: the ref names the same commit.
    _ = try s.git("work", &stash_push);
    try expectEqualStrings(first, try stashRef(s));
    _ = try s.git("work", &.{ "stash", "push", "--quiet" });
    try expectEqualStrings(first, try stashRef(s));

    // An ignored file alone is nothing to put away, with untracked files or without.
    try s.write("work/build.log", "log\n");
    _ = try s.git("work", &stash_push);
    try expectEqualStrings(first, try stashRef(s));
    try expectEqualStrings("log\n", try s.read("work/build.log"));

    // An untracked file: without untracked files nothing is put away; with them, the ref moves.
    try s.write("work/new.txt", "new\n");
    _ = try s.git("work", &.{ "stash", "push", "--quiet" });
    try expectEqualStrings(first, try stashRef(s));
    _ = try s.git("work", &stash_push);
    const second = try stashRef(s);
    try expect(!std.mem.eql(u8, first, second));
    try expectEqual(2, try stashCount(s, "work"));
    try expect(!try s.exists("work/new.txt"));
}

test "a rebase and a reorder git refuses before they begin leave nothing waiting, and the stash pops after them" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try fourCommits(s);
    const b = try revParse(s, "work", "HEAD~2");
    const d = try revParse(s, "work", "HEAD");

    // A rebase onto a base that is gone: nothing waits, HEAD is where it was, and the pop restores.
    try s.write("work/a.txt", "a, changed\n");
    try s.write("work/new.txt", "new\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "gone" });
    const refused = try s.status(repo);
    try expectEqual(null, refused.operation);
    try expect(refused.stash);
    try expectEqualStrings(d, try revParse(s, "work", "HEAD"));
    try s.call(.@"Git.StashPop", repo, {});
    const popped = try s.status(repo);
    try expect(!popped.stash);
    try expectEqualStrings("a, changed\n", try s.read("work/a.txt"));
    try expectEqualStrings("new\n", try s.read("work/new.txt"));

    // A reorder over an index another git locked: the same.
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try s.write("work/.git/index.lock", "");
    _ = try s.expectError(.@"Git.Reorder", .@"Repository.Locked", repo, .{ .shas = &.{d}, .before = b });
    try s.remove("work/.git/index.lock");
    const locked = try s.status(repo);
    try expectEqual(null, locked.operation);
    try expect(locked.stash);
    try expectEqualStrings(d, try revParse(s, "work", "HEAD"));
    try expect(!try s.exists("work/.git/rebase-merge"));
    try s.call(.@"Git.StashPop", repo, {});
    try expect(!(try s.status(repo)).stash);
    try expectEqualStrings("a, changed\n", try s.read("work/a.txt"));
    try expectEqualStrings("new\n", try s.read("work/new.txt"));
}

test "commits are picked onto the current branch or another, and a pick that stops waits" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "branch", "release" });
    _ = try s.git("work", &.{ "branch", "topic" });
    try commitOn(s, "work", "topic", "b.txt", "b\n", "Add b");
    try commitOn(s, "work", "topic", "c.txt", "c\n", "Add c");
    const b = try revParse(s, "work", "topic~1");
    const c = try revParse(s, "work", "topic");

    // Onto the current branch.
    try s.call(.@"Git.CherryPick", repo, .{ .shas = &.{ b, c }, .branch = "main" });
    const picked = try s.status(repo);
    try expectEqual(null, picked.operation);
    try expectEqualStrings("main", picked.branch);
    try expectEqual(3, picked.totalCommits);
    try expectEqualStrings("Add c", picked.commits[0].summary);
    try expectEqualStrings("Add b", picked.commits[1].summary);

    // Onto another branch, which is checked out first.
    try s.call(.@"Git.CherryPick", repo, .{ .shas = &.{c}, .branch = "release" });
    const onto = try s.status(repo);
    try expectEqualStrings("release", onto.branch);
    try expectEqual(2, onto.totalCommits);
    try expectEqualStrings("Add c", onto.commits[0].summary);
    try expect(try s.exists("work/c.txt"));
    try expect(!try s.exists("work/b.txt"));

    // Two commits, the first of which conflicts: it waits as a cherry-pick, and continued, the
    // second is picked too.
    try commitOn(s, "work", "topic", "a.txt", "theirs\n", "Change a on topic");
    try commitOn(s, "work", "topic", "e.txt", "e\n", "Add e on topic");
    const x = try revParse(s, "work", "topic~1");
    const e = try revParse(s, "work", "topic");
    try s.commitFile("work", "a.txt", "ours\n", "Change a on release");
    const cause = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = &.{ x, e }, .branch = "release" });
    try expect(std.mem.find(u8, cause, "could not apply") != null);
    const stopped = try s.status(repo);
    try expectEqual(.cherryPick, stopped.operation.?);
    try expectEqualStrings("a.txt", stopped.conflicts[0].path);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expectEqual(0, continued.changes.len);
    try expectEqualStrings("Add e on topic", continued.commits[0].summary);
    try expectEqualStrings("Change a on topic", continued.commits[1].summary);
    try expectEqualStrings("theirs\n", try s.read("work/a.txt"));
    try expectEqualStrings("e\n", try s.read("work/e.txt"));

    // Stopped again, and given up: the branch is as it was.
    try s.commitFile("work", "a.txt", "ours again\n", "Change a on release again");
    const before = try revParse(s, "work", "HEAD");
    _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = &.{x}, .branch = "release" });
    try expectEqual(.cherryPick, (try s.status(repo)).operation.?);
    try s.call(.@"Git.Abort", repo, {});
    const aborted = try s.status(repo);
    try expectEqual(null, aborted.operation);
    try expectEqual(0, aborted.changes.len);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("ours again\n", try s.read("work/a.txt"));

    // A commit whose changes the branch has: nothing to commit, and the pick waits with no
    // conflict; continued, it is skipped, or given up.
    _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = &.{e}, .branch = "release" });
    const empty = try s.status(repo);
    try expectEqual(.cherryPick, empty.operation.?);
    try expectEqual(0, empty.conflicts.len);
    try s.call(.@"Git.Continue", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = &.{e}, .branch = "release" });
    try s.call(.@"Git.Abort", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);

    // A commit that is not there, one that looks like an option, and a branch that is not there.
    _ = try s.expectFailure(.@"Git.CherryPick", repo, .{
        .shas = &.{"0000000000000000000000000000000000000000"},
        .branch = "release",
    });
    _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = &.{"--abort"}, .branch = "release" });
    _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = &.{c}, .branch = "nowhere" });
    try expectEqualStrings("release", (try s.status(repo)).branch);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
}

test "commits are picked oldest first, whatever order they are named in" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    for ([_][]const u8{ "release", "other", "mixed", "side" }) |branch| _ = try s.git("work", &.{ "branch", branch });
    _ = try s.git("work", &.{ "branch", "topic" });
    // The second changes what the first adds: picked the other way round, it would fail.
    try commitOn(s, "work", "topic", "x.txt", "1\n", "Add x");
    try commitOn(s, "work", "topic", "x.txt", "2\n", "Change x");
    try commitOn(s, "work", "side", "y.txt", "y\n", "Add y on side");
    const b = try revParse(s, "work", "topic~1");
    const c = try revParse(s, "work", "topic");
    const y = try revParse(s, "work", "side");

    // Named newest first, as the history lists them, and oldest first.
    try s.call(.@"Git.CherryPick", repo, .{ .shas = &.{ c, b }, .branch = "main" });
    try s.call(.@"Git.CherryPick", repo, .{ .shas = &.{ b, c }, .branch = "release" });
    for ([_][]const u8{ "main", "release" }) |branch| {
        _ = try s.git("work", &.{ "switch", "--quiet", branch });
        const picked = try s.status(repo);
        try expectEqual(null, picked.operation);
        try expectEqual(3, picked.totalCommits);
        try expectEqualStrings("Change x", picked.commits[0].summary);
        try expectEqualStrings("Add x", picked.commits[1].summary);
        try expectEqualStrings("2\n", try s.read("work/x.txt"));
    }

    // A commit named twice, once by the start of its sha, is picked once.
    try s.call(.@"Git.CherryPick", repo, .{ .shas = &.{ c[0..10], b, c }, .branch = "other" });
    try expectEqual(3, (try s.status(repo)).totalCommits);

    // Commits of two lines of the history: each line keeps its order.
    try s.call(.@"Git.CherryPick", repo, .{ .shas = &.{ c, y, b }, .branch = "mixed" });
    const mixed = try s.status(repo);
    try expectEqual(4, mixed.totalCommits);
    var x_at: [2]usize = undefined;
    for (mixed.commits, 0..) |commit, i| {
        if (std.mem.eql(u8, commit.summary, "Change x")) x_at[0] = i;
        if (std.mem.eql(u8, commit.summary, "Add x")) x_at[1] = i;
    }
    try expect(x_at[0] < x_at[1]);
    try expect(try s.exists("work/y.txt"));
}

test "a pick of several commits waits while commits are left, also after the one that stopped is committed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    try commitOn(s, "work", "topic", "b.txt", "b\n", "Add b");
    try commitOn(s, "work", "topic", "a.txt", "theirs\n", "Change a on topic");
    try commitOn(s, "work", "topic", "c.txt", "c\n", "Add c");
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    const start = try revParse(s, "work", "HEAD");
    const picks: []const []const u8 = &.{
        try revParse(s, "work", "topic~2"), try revParse(s, "work", "topic~1"), try revParse(s, "work", "topic"),
    };

    // The second conflicts: the pick waits with it, and once it is committed, with the third left.
    _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = picks, .branch = "main" });
    const stopped = try s.status(repo);
    try expectEqual(.cherryPick, stopped.operation.?);
    try expectEqualStrings("a.txt", stopped.conflicts[0].path);
    try expectEqualStrings("Add b", stopped.commits[0].summary);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    try s.call(.@"Git.Commit", repo, message("Take a from the topic"));
    const committed = try s.status(repo);
    try expectEqual(.cherryPick, committed.operation.?);
    try expectEqual(0, committed.conflicts.len);
    try expectEqual(0, committed.changes.len);
    try expect(!try s.exists("work/c.txt"));
    // Continued, the commit left is picked.
    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expectEqualStrings("Add c", continued.commits[0].summary);
    try expectEqualStrings("Take a from the topic", continued.commits[1].summary);
    try expectEqualStrings("Add b", continued.commits[2].summary);
    try expect(try s.exists("work/c.txt"));
    try expect(!try s.exists("work/.git/sequencer"));

    // Given up after the commit: git ends the pick and keeps the commits made, the one by hand too.
    _ = try s.git("work", &.{ "reset", "--quiet", "--hard", start });
    _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = picks, .branch = "main" });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    try s.call(.@"Git.Commit", repo, message("Take a from the topic"));
    const by_hand = try revParse(s, "work", "HEAD");
    try s.call(.@"Git.Abort", repo, {});
    const aborted = try s.status(repo);
    try expectEqual(null, aborted.operation);
    try expectEqual(0, aborted.changes.len);
    try expectEqualStrings(by_hand, try revParse(s, "work", "HEAD"));
    try expect(!try s.exists("work/c.txt"));
    try expect(!try s.exists("work/.git/sequencer"));

    // Given up while the commit that stopped waits: the branch is as it was.
    _ = try s.git("work", &.{ "reset", "--quiet", "--hard", start });
    _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = picks, .branch = "main" });
    try s.call(.@"Git.Abort", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings(start, try revParse(s, "work", "HEAD"));
    try expect(!try s.exists("work/b.txt"));

    // A revert of several commits, run in a terminal, waits the same way.
    try s.commitFile("work", "g.txt", "g\n", "Add g");
    try s.commitFile("work", "r.txt", "0\n", "R0");
    try s.commitFile("work", "r.txt", "1\n", "R1");
    try s.commitFile("work", "r.txt", "2\n", "R2");
    try s.commitFile("work", "f.txt", "f\n", "Add f");
    try s.gitFails("work", &.{ "revert", "--no-edit", "HEAD", "HEAD~2", "HEAD~4" });
    try expectEqual(.revert, (try s.status(repo)).operation.?);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "r.txt", .choice = .incoming });
    try s.call(.@"Git.Commit", repo, message("Undo R1"));
    const reverting = try s.status(repo);
    try expectEqual(.revert, reverting.operation.?);
    try expectEqual(0, reverting.conflicts.len);
    try s.call(.@"Git.Continue", repo, {});
    const reverted = try s.status(repo);
    try expectEqual(null, reverted.operation);
    try expectEqualStrings("Revert \"Add g\"", reverted.commits[0].summary);
    try expectEqualStrings("Undo R1", reverted.commits[1].summary);
    try expect(!try s.exists("work/g.txt"));
    try expect(!try s.exists("work/f.txt"));
}

test "a rebase whose commit was resolved to nothing drops it on continue, or on skip where it applies patches" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "topic\n", "Change a on topic");
    try s.commitFile("work", "b.txt", "b\n", "Add b on topic");
    try commitOn(s, "work", "main", "a.txt", "main\n", "Change a on main");
    const before = try revParse(s, "work", "topic");

    for ([_][]const u8{ "merge", "apply" }) |backend| {
        _ = try s.git("work", &.{ "reset", "--quiet", "--hard", before });
        _ = try s.git("work", &.{ "config", "rebase.backend", backend });
        _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
        try expectEqual(.rebase, (try s.status(repo)).operation.?);
        const folder = try s.arena().print("work/.git/rebase-{s}", .{backend});
        try expect(try s.exists(folder));
        // In a rebase, the head side is the branch rebased onto: its line is kept, and the commit
        // brings nothing.
        try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .head });
        // A rebase by the sequencer drops the commit on continue. One that applies patches says
        // the commit is not applied, is not continued, and skips it by its own action
        // (docs/adr/index.md#0181).
        const applies = std.mem.eql(u8, backend, "apply");
        const resolved = try s.status(repo);
        try expectEqual(applies, resolved.patchNotApplied);
        try expectEqualStrings(if (applies) "Change a on topic" else "-", resolved.patch orelse "-");
        if (applies) {
            _ = try s.expectFailure(.@"Git.Continue", repo, {});
            try expectEqual(.rebase, (try s.status(repo)).operation.?);
            try s.call(.@"Git.Skip", repo, {});
        } else {
            _ = try s.expectFailure(.@"Git.Skip", repo, {});
            try s.call(.@"Git.Continue", repo, {});
        }
        const rebased = try s.status(repo);
        try expectEqual(null, rebased.operation);
        try expectEqual(0, rebased.changes.len);
        try expectEqual(3, rebased.totalCommits);
        try expectEqualStrings("Add b on topic", rebased.commits[0].summary);
        try expectEqualStrings("Change a on main", rebased.commits[1].summary);
        try expectEqualStrings("main\n", try s.read("work/a.txt"));
    }
}

/// Deletes `file` in a commit on `branch` of the repository `name`, and goes back to the branch that was current.
fn deleteOn(s: *Sandbox, name: []const u8, branch: []const u8, file: []const u8, summary: []const u8) !void {
    const current = std.mem.trimEnd(u8, try s.git(name, &.{ "branch", "--show-current" }), "\n");
    _ = try s.git(name, &.{ "switch", "--quiet", branch });
    _ = try s.git(name, &.{ "rm", "--quiet", "--", file });
    _ = try s.git(name, &.{ "commit", "--quiet", "-m", summary });
    _ = try s.git(name, &.{ "switch", "--quiet", current });
}

/// Takes `choice` of the conflicted `a.txt` of `repo`, which then has no conflict, and continues
/// what waits, which then is over; `a.txt` then holds `kept`, or is gone for null.
fn resolveAndContinue(s: *Sandbox, repo: []const u8, choice: t.ConflictChoice, kept: ?[]const u8) !void {
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = choice });
    const resolved = try s.status(repo);
    try expect(resolved.operation != null);
    try expectEqual(0, resolved.conflicts.len);
    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expectEqual(0, continued.changes.len);
    if (kept) |data| {
        try expectEqualStrings(data, try s.read("work/a.txt"));
        _ = try s.git("work", &.{ "cat-file", "-e", "HEAD:a.txt" });
    } else {
        try expect(!try s.exists("work/a.txt"));
        try s.gitFails("work", &.{ "cat-file", "-e", "HEAD:a.txt" });
    }
}

test "taking the side that deleted a conflicted file removes it, and the other side keeps it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "branch", "gone" });
    _ = try s.git("work", &.{ "branch", "changed" });
    try deleteOn(s, "work", "gone", "a.txt", "Delete a");
    try commitOn(s, "work", "changed", "a.txt", "changed\n", "Change a");
    const deleting = try revParse(s, "work", "gone");

    // A merge: modified by us and deleted by them, then deleted by us and modified by them.
    const cases = [_]struct { head: []const u8, incoming: []const u8, kept: []const u8 }{
        .{ .head = "changed", .incoming = "gone", .kept = "changed\n" },
        .{ .head = "gone", .incoming = "changed", .kept = "changed\n" },
    };
    for (cases) |case| {
        const head_deletes = std.mem.eql(u8, case.head, "gone");
        for ([_]t.ConflictChoice{ .head, .incoming }) |choice| {
            _ = try s.git("work", &.{ "switch", "--quiet", "--force-create", "work", case.head });
            _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = case.incoming, .strategy = .merge });
            const stopped = try s.status(repo);
            try expectEqual(.merge, stopped.operation.?);
            try expectEqualStrings("a.txt", stopped.conflicts[0].path);
            const head: t.SideChange, const incoming: t.SideChange =
                if (head_deletes) .{ .deleted, .modified } else .{ .modified, .deleted };
            try expectSides(head, incoming, stopped.conflicts[0]);
            const removes = (choice == .head) == head_deletes;
            try resolveAndContinue(s, repo, choice, if (removes) null else case.kept);
        }
    }

    // A cherry-pick of the deletion onto the change: deleted by them.
    for ([_]t.ConflictChoice{ .incoming, .head }) |choice| {
        _ = try s.git("work", &.{ "switch", "--quiet", "--force-create", "work", "changed" });
        _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = &.{deleting}, .branch = "work" });
        const picked = try s.status(repo);
        try expectEqual(.cherryPick, picked.operation.?);
        try expectSides(.modified, .deleted, picked.conflicts[0]);
        try resolveAndContinue(s, repo, choice, if (choice == .incoming) null else "changed\n");
    }

    // A rebase of the deletion onto the change: the head side is the branch rebased onto, which
    // changed the file, and the incoming side the commit that deletes it.
    for ([_]t.ConflictChoice{ .incoming, .head }) |choice| {
        _ = try s.git("work", &.{ "switch", "--quiet", "--force-create", "work", "gone" });
        _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "changed" });
        const rebasing = try s.status(repo);
        try expectEqual(.rebase, rebasing.operation.?);
        try expectSides(.modified, .deleted, rebasing.conflicts[0]);
        try resolveAndContinue(s, repo, choice, if (choice == .incoming) null else "changed\n");
    }

    // A file added by both: either side is its version.
    _ = try s.git("work", &.{ "switch", "--quiet", "--force-create", "work", "main" });
    _ = try s.git("work", &.{ "branch", "--force", "added" });
    try commitOn(s, "work", "added", "b.txt", "theirs\n", "Add b there");
    try commitOn(s, "work", "work", "b.txt", "ours\n", "Add b here");
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "added", .strategy = .merge });
    try expectEqualStrings("b.txt", (try s.status(repo)).conflicts[0].path);
    try expectSides(.added, .added, (try s.status(repo)).conflicts[0]);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "b.txt", .choice = .incoming });
    try expectEqual(0, (try s.status(repo)).conflicts.len);
    try s.call(.@"Git.Continue", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings("theirs\n", try s.read("work/b.txt"));
}

/// That the conflict `c` is what `head` and `incoming` did to its file
/// (docs/adr/index.md#0167).
fn expectSides(head: t.SideChange, incoming: t.SideChange, c: t.Conflict) !void {
    try expectEqual(.{ head, incoming }, .{ c.head, c.incoming });
}

/// The conflict of the file at `path` in `status`.
fn conflictOf(status: t.Status, path: []const u8) !t.Conflict {
    for (status.conflicts) |c| if (std.mem.eql(u8, c.path, path)) return c;
    return error.TestNotConflicted;
}

test "the status counts the conflicts git's markers mark in each file both sides have, as text" {
    // docs/decisions.md: GitHub Desktop's count of a file's conflicts
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const lines = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n";
    try s.write("work/one.txt", lines);
    try s.write("work/several words.txt", lines);
    try s.write("work/gone.txt", lines);
    try s.write("work/picture.bin", "\x00\x01base");
    _ = try s.git("work", &.{ "add", "--all" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Base" });
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.write("work/one.txt", "one\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n");
    try s.write("work/several words.txt", "one\n2\n3\n4\n5\nsix\n7\n8\n9\n10\n11\ntwelve\n");
    try s.write("work/gone.txt", "1\n2\nthree\n4\n5\n6\n7\n8\n9\n10\n11\n12\n");
    try s.write("work/picture.bin", "\x00\x02topic");
    try s.write("work/added.txt", "topic\n");
    _ = try s.git("work", &.{ "add", "--all" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Topic" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.write("work/one.txt", "uno\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n");
    try s.write("work/several words.txt", "uno\n2\n3\n4\n5\nseis\n7\n8\n9\n10\n11\ndoce\n");
    _ = try s.git("work", &.{ "rm", "--quiet", "gone.txt" });
    try s.write("work/picture.bin", "\x00\x03main");
    try s.write("work/added.txt", "main\n");
    _ = try s.git("work", &.{ "add", "--all" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Main" });
    // A style of markers with the base between the sides, and a config of `git grep` that would
    // change what it prints: neither changes the count.
    _ = try s.git("work", &.{ "config", "merge.conflictStyle", "diff3" });
    _ = try s.git("work", &.{ "config", "grep.patternType", "fixed" });
    _ = try s.git("work", &.{ "config", "grep.lineNumber", "true" });
    _ = try s.git("work", &.{ "config", "grep.column", "true" });
    _ = try s.git("work", &.{ "config", "color.grep", "always" });

    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    const stopped = try s.status(repo);
    try expectEqual(5, stopped.conflicts.len);
    // A file with one conflict, one with several, and one both added.
    try expectEqual(1, (try conflictOf(stopped, "one.txt")).marked.?);
    try expectEqual(3, (try conflictOf(stopped, "several words.txt")).marked.?);
    try expectEqual(1, (try conflictOf(stopped, "added.txt")).marked.?);
    // A file a side deleted, and a binary one, have no markers to count.
    const gone = try conflictOf(stopped, "gone.txt");
    try expectSides(.deleted, .modified, gone);
    try expectEqual(null, gone.marked);
    try expectEqual(null, (try conflictOf(stopped, "picture.bin")).marked);

    // Markers edited out of a file, all of one conflict and then all: the count goes down to 0,
    // and the file is conflicted still.
    const several = try s.read("work/several words.txt");
    const first_end = std.mem.find(u8, several, ">>>>>>> topic\n").? + ">>>>>>> topic\n".len;
    try s.write("work/several words.txt", try std.mem.concat(s.arena(), u8, &.{ "uno\n", several[first_end..] }));
    try expectEqual(2, (try conflictOf(try s.status(repo), "several words.txt")).marked.?);
    try s.write("work/several words.txt", lines);
    try expectEqual(0, (try conflictOf(try s.status(repo), "several words.txt")).marked.?);

    // A side taken and undone: git writes the markers again.
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "one.txt", .choice = .head });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "one.txt", .choice = .undo });
    try expectEqual(1, (try conflictOf(try s.status(repo), "one.txt")).marked.?);
    try s.call(.@"Git.Abort", repo, {});
}

test "a continue adds a file with no marker left, of a merge, a rebase and a cherry-pick" {
    // docs/decisions.md: GitHub Desktop's continue stages a file whose markers are gone
    const Stop = enum { merge, rebase_merge, rebase_apply, cherry_pick };
    for (std.enums.values(Stop)) |stop| {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try s.init("work");
        try s.write("work/f.txt", "1\n2\n3\n");
        try s.write("work/g.txt", "1\n2\n3\n");
        try s.write("work/picture.bin", "\x00\x01base");
        _ = try s.git("work", &.{ "add", "--all" });
        _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Base" });
        _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
        try s.write("work/f.txt", "topic\n2\n3\n");
        try s.write("work/g.txt", "topic\n2\n3\n");
        try s.write("work/picture.bin", "\x00\x02topic");
        _ = try s.git("work", &.{ "commit", "--quiet", "-am", "Topic" });
        const picked = try revParse(s, "work", "topic");
        _ = try s.git("work", &.{ "switch", "--quiet", "main" });
        try s.write("work/f.txt", "main\n2\n3\n");
        try s.write("work/g.txt", "main\n2\n3\n");
        try s.write("work/picture.bin", "\x00\x03main");
        _ = try s.git("work", &.{ "commit", "--quiet", "-am", "Main" });
        switch (stop) {
            .merge => _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge }),
            .rebase_merge, .rebase_apply => {
                const backend = if (stop == .rebase_merge) "merge" else "apply";
                _ = try s.git("work", &.{ "config", "rebase.backend", backend });
                _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
                _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
            },
            .cherry_pick => _ = try s.expectFailure(.@"Git.CherryPick", repo, .{
                .shas = &.{picked},
                .branch = "main",
            }),
        }
        try expectEqual(3, (try s.status(repo)).conflicts.len);

        // The markers of f.txt edited out: it is resolved, and the others are not. A continue
        // adds f.txt, and git refuses to go on over the others.
        try s.write("work/f.txt", "both\n2\n3\n");
        const stopped = try s.status(repo);
        try expect((try conflictOf(stopped, "f.txt")).resolvedByHand());
        try expectEqual(2, stopped.unresolved());
        _ = try s.expectFailure(.@"Git.Continue", repo, {});
        const refused = try s.status(repo);
        try expectEqual(2, refused.conflicts.len);
        try expect(!refused.conflicted("f.txt"));
        try expect(refused.conflicted("g.txt") and refused.conflicted("picture.bin"));

        // The markers of g.txt edited out and written back: it is conflicted again, and stays so.
        try s.write("work/g.txt", "both\n2\n3\n");
        try expect((try conflictOf(try s.status(repo), "g.txt")).resolvedByHand());
        _ = try s.git("work", &.{ "checkout", "--quiet", "-m", "--", "g.txt" });
        try expectEqual(1, (try conflictOf(try s.status(repo), "g.txt")).marked.?);

        // A binary file has no markers to count: a side is taken. g.txt edited out again, the
        // continue adds it, and the operation ends with each file as it was written.
        try s.call(.@"Git.ResolveFile", repo, .{ .path = "picture.bin", .choice = .head });
        try s.write("work/g.txt", "both\n2\n3\n");
        try s.call(.@"Git.Continue", repo, {});
        const done = try s.status(repo);
        try expectEqual(null, done.operation);
        try expectEqual(0, done.conflicts.len);
        try expectEqualStrings("both\n2\n3\n", try s.git("work", &.{ "show", "HEAD:f.txt" }));
        try expectEqualStrings("both\n2\n3\n", try s.git("work", &.{ "show", "HEAD:g.txt" }));
    }
}

test "the sides of a conflict are named by the branches git keeps" {
    // docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "f.txt", "base\n", "Add f");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "f.txt", "topic\n", "Change f on topic");
    try commitOn(s, "work", "main", "f.txt", "main\n", "Change f on main");
    const topic = try revParse(s, "work", "topic");

    // A merge names the one local branch at the commit it brings, and none where two are there.
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    const merging = try s.status(repo);
    try expectEqual(.merge, merging.operation.?);
    try expectEqualStrings("topic", merging.mergedBranch.?);
    try expectEqual(null, merging.rebasedBranch);
    try expectSides(.modified, .modified, merging.conflicts[0]);
    _ = try s.git("work", &.{ "branch", "other", "topic" });
    try expectEqual(null, (try s.status(repo)).mergedBranch);
    try s.call(.@"Git.Abort", repo, {});
    _ = try s.git("work", &.{ "branch", "--quiet", "-D", "other" });
    // A squash merge keeps no MERGE_HEAD, and names none.
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .squash });
    const squashing = try s.status(repo);
    try expectEqual(.merge, squashing.operation.?);
    try expectEqual(null, squashing.mergedBranch);
    try s.call(.@"Git.Abort", repo, {});

    // A rebase names the branch it rebases, by the sequencer or applying patches; the head side
    // is the base, whose file taking it leaves.
    for ([_][]const u8{ "merge", "apply" }) |backend| {
        _ = try s.git("work", &.{ "config", "rebase.backend", backend });
        _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
        _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
        const rebasing = try s.status(repo);
        try expectEqual(.rebase, rebasing.operation.?);
        try expectEqual(.detached, rebasing.tip);
        try expectEqualStrings("", rebasing.branch);
        try expectEqualStrings("topic", rebasing.rebasedBranch.?);
        try expectEqual(null, rebasing.mergedBranch);
        try s.call(.@"Git.ResolveFile", repo, .{ .path = "f.txt", .choice = .head });
        try expectEqualStrings("main\n", try s.read("work/f.txt"));
        try s.call(.@"Git.Abort", repo, {});
    }
    // One started on a detached HEAD rebases no branch.
    _ = try s.git("work", &.{ "switch", "--quiet", "--detach", topic });
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
    const detached = try s.status(repo);
    try expectEqual(.rebase, detached.operation.?);
    try expectEqual(null, detached.rebasedBranch);
    try s.call(.@"Git.Abort", repo, {});
}

test "renames of one file on both sides conflict: it is deleted by both, each name added by one side" {
    // docs/adr/index.md#0167
    for ([_]t.ConflictChoice{ .head, .incoming }) |choice| {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try s.init("work");
        try s.commitFile("work", "f.txt", ten_lines, "Add f");
        _ = try s.git("work", &.{ "switch", "--quiet", "-c", "there" });
        _ = try s.git("work", &.{ "mv", "f.txt", "h.txt" });
        _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Rename f to h" });
        _ = try s.git("work", &.{ "switch", "--quiet", "main" });
        _ = try s.git("work", &.{ "mv", "f.txt", "g.txt" });
        _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Rename f to g" });
        _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "there", .strategy = .merge });
        const stopped = try s.status(repo);
        try expectEqual(.merge, stopped.operation.?);
        const expected = [_]t.Conflict{
            .{ .path = "f.txt", .head = .deleted, .incoming = .deleted },
            .{ .path = "g.txt", .head = .added, .incoming = .deleted },
            .{ .path = "h.txt", .head = .deleted, .incoming = .added },
        };
        try expectEqual(expected.len, stopped.conflicts.len);
        for (expected) |want| {
            const got = for (stopped.conflicts) |c| {
                if (std.mem.eql(u8, c.path, want.path)) break c;
            } else return error.TestExpectedConflict;
            try expectSides(want.head, want.incoming, got);
        }
        // Either side of the file both deleted removes it; a name one side added is kept by that
        // side and removed by the other, which has no version of it.
        for ([_][]const u8{ "f.txt", "g.txt", "h.txt" }) |path| {
            try s.call(.@"Git.ResolveFile", repo, .{ .path = path, .choice = choice });
        }
        const resolved = try s.status(repo);
        try expectEqual(0, resolved.conflicts.len);
        try expect(!try s.exists("work/f.txt"));
        try expectEqual(choice == .head, try s.exists("work/g.txt"));
        try expectEqual(choice == .incoming, try s.exists("work/h.txt"));
        try s.call(.@"Git.Continue", repo, {});
        try expectEqual(null, (try s.status(repo)).operation);
    }
}

/// Runs an interactive rebase in the repository `name` over the commits after `upstream`, whose
/// steps are `steps`, as a user's sequence editor would write them.
fn rebaseWith(s: *Sandbox, name: []const u8, upstream: []const u8, steps: []const u8) !void {
    const editor = try s.arena().print("sequence.editor=f() {{ printf '{s}' > \"$1\"; }}; f", .{steps});
    _ = try s.git(name, &.{ "-c", editor, "rebase", "--quiet", "-i", upstream });
}

test "an edit stop of a rebase waits as a rebase that is editing, and is continued, after a commit too, or given up" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    const before = try revParse(s, "work", "HEAD");
    const steps = try s.arena().print("edit {s}\\npick {s}\\n", .{ try revParse(s, "work", "HEAD~1"), before });

    // Stopped at `Add b` with nothing changed: it waits as a rebase, and continued, it is done.
    try rebaseWith(s, "work", "HEAD~2", steps);
    const stopped = try s.status(repo);
    try expectEqual(.rebase, stopped.operation.?);
    try expect(stopped.editing);
    try expectEqual(0, stopped.conflicts.len);
    try expectEqual(0, stopped.changes.len);
    try expectEqualStrings("Add b", stopped.commits[0].summary);
    try s.call(.@"Git.Continue", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));

    // A change of the working tree at the stop: git refuses to go on, in words of a conflict
    // though none is there, and the rebase still waits.
    try rebaseWith(s, "work", "HEAD~2", steps);
    try s.write("work/b.txt", "b, changed\n");
    const refused = try s.expectFailure(.@"Git.Continue", repo, {});
    try expect(std.mem.find(u8, refused, "edit all merge conflicts") != null);
    try expectEqual(.rebase, (try s.status(repo)).operation.?);
    try expect((try s.status(repo)).editing);
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "b.txt" });

    // A commit made at the stop, as `Git.Commit` makes one: continued, it stays after `Add b`.
    try s.write("work/d.txt", "d\n");
    const at_stop = try s.commit(repo, message("Add d at the stop"), &.{"d.txt"});
    try expectEqual(.rebase, at_stop.operation.?);
    try expect(at_stop.editing);
    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expect(!continued.editing);
    try expectEqualStrings("Add c\nAdd d at the stop\nAdd b\nAdd a\n", try summaries(s, "work"));

    // Given up after a commit at the stop: the branch is as it was before the rebase.
    const again = try revParse(s, "work", "HEAD");
    const steps_again = try s.arena().print("edit {s}\\npick {s}\\n", .{ try revParse(s, "work", "HEAD~1"), again });
    try rebaseWith(s, "work", "HEAD~2", steps_again);
    try s.write("work/e.txt", "e\n");
    _ = try s.commit(repo, message("Add e at the stop"), &.{"e.txt"});
    try s.call(.@"Git.Abort", repo, {});
    const aborted = try s.status(repo);
    try expectEqual(null, aborted.operation);
    try expectEqual(0, aborted.changes.len);
    try expectEqualStrings(again, try revParse(s, "work", "HEAD"));
    try expect(!try s.exists("work/e.txt"));
}

/// A change made at an `edit` stop of a rebase.
const EditStopChange = enum {
    /// A new file, not added.
    untracked,
    /// `b.txt`, of the commit stopped at, edited and not added.
    modified,
    /// `b.txt` edited and added.
    staged,
    /// A new file, added.
    staged_new,
};

test "continuing at an edit stop goes on over an untracked file, and refuses a change of a tracked file" {
    // `<ok|fails> <waits|over> <the summaries of the branch> <the change: untracked, modified or
    // committed>`. Surprising: git goes on over an untracked file and keeps it untracked, and
    // amends the commit stopped at with a change added, a new file's too; only a change of a
    // tracked file not added is refused
    // (docs/adr/index.md#0185).
    const expected = [_]struct { EditStopChange, []const u8 }{
        .{ .untracked, "ok over Add c,Add b,Add a untracked" },
        .{ .modified, "fails waits Add b,Add a modified" },
        .{ .staged, "ok over Add c,Add b,Add a committed" },
        .{ .staged_new, "ok over Add c,Add b,Add a committed" },
    };
    var mismatches: usize = 0;
    for (expected) |case| {
        const change, const want = case;
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try s.init("work");
        try s.commitFile("work", "a.txt", "a\n", "Add a");
        try s.commitFile("work", "b.txt", "b\n", "Add b");
        try s.commitFile("work", "c.txt", "c\n", "Add c");
        const steps = try s.arena().print("edit {s}\\npick {s}\\n", .{
            try revParse(s, "work", "HEAD~1"),
            try revParse(s, "work", "HEAD"),
        });
        try rebaseWith(s, "work", "HEAD~2", steps);
        const file = switch (change) {
            .untracked, .staged_new => "d.txt",
            .modified, .staged => "b.txt",
        };
        const path = try s.arena().print("work/{s}", .{file});
        try s.write(path, "the user's\n");
        if (change == .staged or change == .staged_new) _ = try s.git("work", &.{ "add", "--", file });
        try expect((try s.status(repo)).editing);

        const ok = if (s.call(.@"Git.Continue", repo, {})) |_| true else |e| switch (e) {
            error.OpFailed => false,
            else => return e,
        };
        const st = try s.status(repo);
        const log = std.mem.trimEnd(u8, try summaries(s, "work"), "\n");
        const in_head = (try s.git("work", &.{ "ls-tree", "--name-only", "HEAD", "--", file })).len != 0 and
            std.mem.eql(u8, "the user's\n", try s.git("work", &.{ "show", try s.arena().print("HEAD:{s}", .{file}) }));
        const porcelain = try s.git("work", &.{ "status", "--porcelain", "--", file });
        const left: []const u8 = if (in_head and porcelain.len == 0)
            "committed"
        else if (std.mem.startsWith(u8, porcelain, "??"))
            "untracked"
        else if (std.mem.startsWith(u8, porcelain, " M"))
            "modified"
        else
            porcelain;
        const got = try s.arena().print("{s} {s} {s} {s}", .{
            if (ok) "ok" else "fails",
            if (st.operation != null) "waits" else "over",
            try std.mem.replaceOwned(u8, s.arena(), log, "\n", ","),
            left,
        });
        if (!std.mem.eql(u8, want, got)) {
            mismatches += 1;
            std.debug.print("{t}: expected \"{s}\", got \"{s}\"\n", .{ change, want, got });
        }
    }
    try expectEqual(0, mismatches);
}

test "a rebase that stops at an edit step whose commit conflicts, or at a break, is not editing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    const topic = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    _ = try s.git("work", &.{ "switch", "--quiet", "topic" });

    // The pick of the `edit` step conflicts: git writes no `amend`, and once resolved and
    // continued, it goes on without stopping again.
    const editor = try s.arena().print("sequence.editor=f() {{ printf 'edit {s}\\n' > \"$1\"; }}; f", .{topic});
    try s.gitFails("work", &.{ "-c", editor, "rebase", "--quiet", "-i", "main" });
    const conflicted = try s.status(repo);
    try expectEqual(.rebase, conflicted.operation.?);
    try expect(!conflicted.editing);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    try expect(!(try s.status(repo)).editing);
    try s.call(.@"Git.Continue", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);

    // A `break` waits with no conflicted file, and is no `edit`.
    try rebaseWith(s, "work", "HEAD~1", try s.arena().print("pick {s}\\nbreak\\n", .{try revParse(s, "work", "HEAD")}));
    const broken = try s.status(repo);
    try expectEqual(.rebase, broken.operation.?);
    try expect(!broken.editing);
    try s.call(.@"Git.Abort", repo, {});
}

test "a git am that stops is named as such, and git am continues it, or gives up" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    try s.commitFile("work", "e.txt", "e\n", "Add e on topic");
    _ = try s.git("work", &.{ "format-patch", "--quiet", "-o", "../patches", "HEAD~2" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    const start = try revParse(s, "work", "HEAD");
    const patches = [_][]const u8{ "../patches/0001-Change-a-on-topic.patch", "../patches/0002-Add-e-on-topic.patch" };

    // With three-way merges, the first patch conflicts: git keeps `rebase-apply` with its mark of
    // an am, and the status names it. Resolved and continued, both patches are applied.
    try s.gitFails("work", &.{ "am", "--quiet", "--3way", patches[0], patches[1] });
    try expect(try s.exists("work/.git/rebase-apply/applying"));
    const stopped = try s.status(repo);
    try expectEqual(.am, stopped.operation.?);
    try expect(!stopped.editing);
    try expectEqualStrings("a.txt", stopped.conflicts[0].path);
    // A file is conflicted: the patch is not one that is not applied, and the status names it.
    try expect(!stopped.patchNotApplied);
    try expectEqualStrings("Change a on topic", stopped.patch.?);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    try expect(!(try s.status(repo)).patchNotApplied);
    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expectEqual(0, continued.changes.len);
    try expect(!continued.patchNotApplied);
    try expectEqual(null, continued.patch);
    try expectEqualStrings("Add e on topic\nChange a on topic\nChange a on main\nAdd a\n", try summaries(s, "work"));
    try expect(!try s.exists("work/.git/rebase-apply"));

    // Given up, the branch is as it was, the conflict too.
    _ = try s.git("work", &.{ "reset", "--quiet", "--hard", start });
    try s.gitFails("work", &.{ "am", "--quiet", "--3way", patches[0], patches[1] });
    try s.call(.@"Git.Abort", repo, {});
    const aborted = try s.status(repo);
    try expectEqual(null, aborted.operation);
    try expectEqual(0, aborted.changes.len);
    try expectEqualStrings(start, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("ours\n", try s.read("work/a.txt"));
    try expect(!try s.exists("work/.git/rebase-apply"));
}

/// The repository `work`, whose main conflicts with the first of the patches of its topic branch
/// in `../patches`, `0001-Change-a-on-topic.patch`, and to which the second,
/// `0002-Add-e-on-topic.patch`, applies. Returns its path.
fn patchesOfTopic(s: *Sandbox) ![]const u8 {
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    try s.commitFile("work", "o.txt", "o\n", "Add o");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    try s.commitFile("work", "e.txt", "e\n", "Add e on topic");
    _ = try s.git("work", &.{ "format-patch", "--quiet", "-o", "../patches", "HEAD~2" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    return repo;
}

const topic_patches = [_][]const u8{
    "../patches/0001-Change-a-on-topic.patch",
    "../patches/0002-Add-e-on-topic.patch",
};

/// Everything of `work` a command could change: HEAD, the index, the working tree, and the place
/// of a `git am` in its series.
fn amSnapshot(s: *Sandbox) ![]const u8 {
    const waits = try s.exists("work/.git/rebase-apply");
    const next: []const u8 = if (waits) try s.read("work/.git/rebase-apply/next") else "-";
    return s.arena().print("{s}|{s}|{s}|{s}", .{
        try s.git("work", &.{ "rev-parse", "HEAD" }),
        try s.git("work", &.{ "ls-files", "--stage" }),
        try s.git("work", &.{ "status", "--porcelain=v2", "--untracked-files=all" }),
        next,
    });
}

test "a git am that stops at a patch that is not applied is not continued, and its patch is skipped" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try patchesOfTopic(s);

    // Without three-way merges, the first patch doesn't apply: nothing is conflicted, the index
    // holds what HEAD has, and the status says the patch is not applied, by the subject git
    // would commit it with.
    try s.gitFails("work", &.{ "am", "--quiet", topic_patches[0], topic_patches[1] });
    const unapplied = try s.status(repo);
    try expectEqual(.am, unapplied.operation.?);
    try expectEqual(0, unapplied.conflicts.len);
    try expectEqual(0, unapplied.changes.len);
    try expect(unapplied.patchNotApplied);
    try expectEqualStrings("Change a on topic", unapplied.patch.?);

    // Continuing fails, and changes nothing: the patch is not skipped by it.
    const before = try amSnapshot(s);
    const refused = try s.expectFailure(.@"Git.Continue", repo, {});
    try expect(std.mem.find(u8, refused, "not applied") != null);
    try expectEqualStrings(before, try amSnapshot(s));

    // Skipped, the patch is left out, and the next one is applied: the `git am` is over.
    try s.call(.@"Git.Skip", repo, {});
    const skipped = try s.status(repo);
    try expectEqual(null, skipped.operation);
    try expect(!skipped.patchNotApplied);
    try expectEqual(null, skipped.patch);
    try expectEqualStrings("Add e on topic\nChange a on main\nAdd o\nAdd a\n", try summaries(s, "work"));
    try expectEqualStrings("ours\n", try s.read("work/a.txt"));

    // Nothing waits: there is no patch to skip.
    _ = try s.expectFailure(.@"Git.Skip", repo, {});
}

test "a git am resolved to the branch's side is not applied either, and a skip fails once a change was added" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try patchesOfTopic(s);

    // With three-way merges the first patch conflicts; taken as main has it, none of its changes
    // are in the index, which reads as a patch that didn't apply.
    try s.gitFails("work", &.{ "am", "--quiet", "--3way", topic_patches[0], topic_patches[1] });
    try expect(!(try s.status(repo)).patchNotApplied);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .head });
    const resolved = try s.status(repo);
    try expectEqual(.am, resolved.operation.?);
    try expect(resolved.patchNotApplied);
    try expectEqualStrings("Change a on topic", resolved.patch.?);
    _ = try s.expectFailure(.@"Git.Continue", repo, {});

    // A change added to the index makes it differ from HEAD: a skip would drop it, so it fails
    // and runs nothing, and the change is still added.
    try s.write("work/o.txt", "the user's\n");
    _ = try s.git("work", &.{ "add", "--", "o.txt" });
    try expect(!(try s.status(repo)).patchNotApplied);
    const before = try amSnapshot(s);
    const refused = try s.expectFailure(.@"Git.Skip", repo, {});
    try expect(std.mem.find(u8, refused, "would drop it") != null);
    try expectEqualStrings(before, try amSnapshot(s));
    try expectEqualStrings("M  o.txt\n", try s.git("work", &.{ "status", "--porcelain", "--untracked-files=no" }));

    // Taken out of the index, and kept in the working tree, the patch is skipped, and the next is
    // applied; the edit stays.
    _ = try s.git("work", &.{ "restore", "--staged", "--", "o.txt" });
    try s.call(.@"Git.Skip", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings("Add e on topic\nChange a on main\nAdd o\nAdd a\n", try summaries(s, "work"));
    try expectEqualStrings("the user's\n", try s.read("work/o.txt"));
}

test "a patch skipped whose next one doesn't apply either stops there, done, and the status names it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try patchesOfTopic(s);
    // The first patch twice: the second time it doesn't apply either. git exits non-zero, and the
    // skip, which left out its patch, is done (ADR 0187).
    try s.gitFails("work", &.{ "am", "--quiet", topic_patches[0], topic_patches[0] });
    try expectEqualStrings("1", std.mem.trimEnd(u8, try s.read("work/.git/rebase-apply/next"), "\n"));
    try s.call(.@"Git.Skip", repo, {});
    const next = try s.status(repo);
    try expectEqual(.am, next.operation.?);
    try expect(next.patchNotApplied);
    try expectEqualStrings("Change a on topic", next.patch.?);
    try expectEqualStrings("2", std.mem.trimEnd(u8, try s.read("work/.git/rebase-apply/next"), "\n"));
    try s.call(.@"Git.Skip", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
}

/// A series that stops at a conflict of each of its two steps: the first changes `a.txt`, the
/// second `b.txt`, each a line the branch it is applied to changed too.
const Series = enum {
    /// `git rebase main` of topic, by git's sequencer.
    rebase_merge,
    /// `git rebase --apply main` of topic.
    rebase_apply,
    /// `git am --3way` of topic's two patches, on main.
    am,
    /// `git cherry-pick` of topic's two commits, on main.
    cherry_pick,
    /// `git revert` of two commits of main, whose lines main changed again since.
    revert,

    fn command(series: Series) []const u8 {
        return switch (series) {
            .rebase_merge, .rebase_apply => "rebase",
            .am => "am",
            .cherry_pick => "cherry-pick",
            .revert => "revert",
        };
    }

    /// The file of the git folder that says which step waits.
    fn placeFile(series: Series) []const u8 {
        return switch (series) {
            .rebase_merge => "work/.git/rebase-merge/msgnum",
            .rebase_apply, .am => "work/.git/rebase-apply/next",
            .cherry_pick => "work/.git/CHERRY_PICK_HEAD",
            .revert => "work/.git/REVERT_HEAD",
        };
    }
};

/// The repository `work` whose `series` stopped at the conflict of its first step, in `a.txt`;
/// its path.
fn stopInSeries(s: *Sandbox, series: Series) ![]const u8 {
    const repo = try s.init("work");
    try s.write("work/a.txt", "base\n");
    try s.write("work/b.txt", "base\n");
    _ = try s.git("work", &.{ "add", "." });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Add a and b" });
    if (series == .revert) {
        try s.commitFile("work", "a.txt", "reverted\n", "Change a");
        try s.commitFile("work", "b.txt", "reverted\n", "Change b");
        try s.write("work/a.txt", "ours\n");
        try s.write("work/b.txt", "ours\n");
        _ = try s.git("work", &.{ "commit", "--quiet", "-a", "-m", "Change a and b again" });
        try s.gitFails("work", &.{ "revert", "--no-edit", "HEAD~2", "HEAD~1" });
        return repo;
    }
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    try s.commitFile("work", "b.txt", "theirs\n", "Change b on topic");
    _ = try s.git("work", &.{ "format-patch", "--quiet", "-o", "../patches", "HEAD~2" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.write("work/a.txt", "ours\n");
    try s.write("work/b.txt", "ours\n");
    _ = try s.git("work", &.{ "commit", "--quiet", "-a", "-m", "Change a and b on main" });
    switch (series) {
        .rebase_merge, .rebase_apply => {
            _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
            const backend = if (series == .rebase_merge) "--merge" else "--apply";
            try s.gitFails("work", &.{ "rebase", "--quiet", backend, "main" });
        },
        .am => try s.gitFails("work", &.{
            "am",
            "--quiet",
            "--3way",
            "../patches/0001-Change-a-on-topic.patch",
            "../patches/0002-Change-b-on-topic.patch",
        }),
        .cherry_pick => try s.gitFails("work", &.{ "cherry-pick", "topic~1", "topic" }),
        .revert => unreachable,
    }
    return repo;
}

/// Where `series` waits: the number of its step, or the subject of the commit it picks or
/// reverts; `-` where nothing waits there.
fn placeIn(s: *Sandbox, series: Series) ![]const u8 {
    if (!try s.exists(series.placeFile())) return "-";
    const place = std.mem.trimEnd(u8, try s.read(series.placeFile()), "\n");
    return switch (series) {
        .cherry_pick, .revert => std.mem.trimEnd(u8, try s.git("work", &.{ "log", "-1", "--format=%s", place }), "\n"),
        else => place,
    };
}

/// The paths `git diff --name-only --diff-filter=U` lists, joined by commas; `-` for none.
fn unmergedPaths(s: *Sandbox) ![]const u8 {
    const out = std.mem.trimEnd(u8, try s.git("work", &.{ "diff", "--name-only", "--diff-filter=U" }), "\n");
    if (out.len == 0) return "-";
    return std.mem.replaceOwned(u8, s.arena(), out, "\n", ",");
}

/// What `git <series' command> <option>` did, with the place before it: `<place> -> exit:<code>
/// <place> unmerged:<paths> head:<subject>`.
fn goOnInSeries(s: *Sandbox, series: Series, option: []const u8) ![]const u8 {
    const before = try placeIn(s, series);
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = try s.path("work"),
        .env = &s.harness_env,
    };
    const output = try run.exec(&.{ series.command(), option });
    return s.arena().print("{s} -> exit:{d} {s} unmerged:{s} head:{s}", .{
        before,
        output.code,
        try placeIn(s, series),
        try unmergedPaths(s),
        std.mem.trimEnd(u8, try s.git("work", &.{ "log", "-1", "--format=%s" }), "\n"),
    });
}

/// What may stop a continue at the step it waits at, each in a sandbox of its own: a hook that
/// refuses, git's hook of every commit, of its message, or of a patch `git am` applies; or
/// another git that holds the lock of the index.
const Hindrance = enum { none, @"pre-commit", @"commit-msg", @"pre-applypatch", index_lock };

/// The repository `work` whose `series` stopped at the conflict of its first step, resolved to
/// `resolution` and added, and hindered by `hindrance`; its path.
fn resolvedInSeries(s: *Sandbox, series: Series, resolution: []const u8, hindrance: Hindrance) ![]const u8 {
    const repo = try stopInSeries(s, series);
    try s.write("work/a.txt", resolution);
    _ = try s.git("work", &.{ "add", "--", "a.txt" });
    switch (hindrance) {
        .none => {},
        .index_lock => try s.write("work/.git/index.lock", ""),
        else => try writeHook(s, @tagName(hindrance), "echo 'the hook says no' >&2\nexit 1\n"),
    }
    return repo;
}

/// The hook `name` of `work`, a shell script that runs `body`.
fn writeHook(s: *Sandbox, name: []const u8, body: []const u8) !void {
    const file = try s.arena().print("work/.git/hooks/{s}", .{name});
    try s.writeScript(file, body);
}

test "a continue that commits its step and stops at the next one's conflict exits non-zero, at the next place" {
    // Each first step resolved to a side of its own and continued. git commits it, goes on to the
    // second step, stops at its conflict, and exits non-zero: `git am` with 128, the others with 1.
    // The place of the series names the second step. Where the continue fails at the first step,
    // the place is the same: a rebase by the sequencer runs no hook of a commit, a `git am` and a
    // rebase that applies patches run `pre-applypatch`, a cherry-pick and a revert run
    // `pre-commit` and `commit-msg`; each fails where another git holds the lock of the index, a
    // rebase with 1, the others with 128. An exit code doesn't tell the two apart.
    const at_next = "unmerged:b.txt head:";
    const refused = "unmerged:- head:";
    const cases = [_]struct { Series, Hindrance, []const u8 }{
        .{ .rebase_merge, .none, "1 -> exit:1 2 " ++ at_next ++ "Change a on topic" },
        .{ .rebase_merge, .@"pre-commit", "1 -> exit:1 2 " ++ at_next ++ "Change a on topic" },
        .{ .rebase_merge, .@"commit-msg", "1 -> exit:1 2 " ++ at_next ++ "Change a on topic" },
        .{ .rebase_merge, .index_lock, "1 -> exit:1 1 " ++ refused ++ "Change a and b on main" },
        .{ .rebase_apply, .none, "1 -> exit:1 2 " ++ at_next ++ "Change a on topic" },
        .{ .rebase_apply, .@"pre-commit", "1 -> exit:1 2 " ++ at_next ++ "Change a on topic" },
        .{ .rebase_apply, .@"pre-applypatch", "1 -> exit:1 1 " ++ refused ++ "Change a and b on main" },
        .{ .rebase_apply, .index_lock, "1 -> exit:1 1 " ++ refused ++ "Change a and b on main" },
        .{ .am, .none, "1 -> exit:128 2 " ++ at_next ++ "Change a on topic" },
        .{ .am, .@"pre-commit", "1 -> exit:128 2 " ++ at_next ++ "Change a on topic" },
        .{ .am, .@"pre-applypatch", "1 -> exit:1 1 " ++ refused ++ "Change a and b on main" },
        .{ .am, .index_lock, "1 -> exit:128 1 " ++ refused ++ "Change a and b on main" },
        .{ .cherry_pick, .none, "Change a on topic -> exit:1 Change b on topic " ++ at_next ++ "Change a on topic" },
        .{ .cherry_pick, .@"pre-commit", "Change a on topic -> exit:1 Change a on topic " ++ refused ++
            "Change a and b on main" },
        .{ .cherry_pick, .@"commit-msg", "Change a on topic -> exit:1 Change a on topic " ++ refused ++
            "Change a and b on main" },
        .{ .cherry_pick, .index_lock, "Change a on topic -> exit:128 Change a on topic " ++ refused ++
            "Change a and b on main" },
        .{ .revert, .none, "Change a -> exit:1 Change b " ++ at_next ++ "Revert \"Change a\"" },
        .{ .revert, .@"pre-commit", "Change a -> exit:1 Change a " ++ refused ++ "Change a and b again" },
        .{ .revert, .@"commit-msg", "Change a -> exit:1 Change a " ++ refused ++ "Change a and b again" },
        .{ .revert, .index_lock, "Change a -> exit:128 Change a " ++ refused ++ "Change a and b again" },
    };
    var mismatches: usize = 0;
    for (cases) |case| {
        const series, const hindrance, const expected = case;
        const s = try Sandbox.create();
        defer s.destroy();
        _ = try resolvedInSeries(s, series, "resolved\n", hindrance);
        const got = try goOnInSeries(s, series, "--continue");
        if (!std.mem.eql(u8, expected, got)) {
            mismatches += 1;
            std.debug.print("{t} {t}:\nexpected \"{s}\"\n     got \"{s}\"\n", .{ series, hindrance, expected, got });
        }
    }
    try expectEqual(0, mismatches);
}

test "a cherry-pick or a revert whose step brings nothing, skipped, stops at the next one's conflict" {
    // The first step resolved to the branch's side brings nothing; `--skip` leaves it out
    // (ADR 0092), goes on to the second, and stops at its conflict as a continue does.
    const cases = [_]struct { Series, []const u8 }{
        .{ .cherry_pick, "Change a on topic -> exit:1 Change b on topic unmerged:b.txt head:Change a and b on main" },
        .{ .revert, "Change a -> exit:1 Change b unmerged:b.txt head:Change a and b again" },
    };
    for (cases) |case| {
        const series, const expected = case;
        const s = try Sandbox.create();
        defer s.destroy();
        _ = try resolvedInSeries(s, series, "ours\n", .none);
        try expectEqualStrings(expected, try goOnInSeries(s, series, "--skip"));
    }
}

test "a pick or a revert of several with commits left and none picked, continued, stops at the next one's conflict" {
    // A hard reset at the first step's conflict throws it away with `CHERRY_PICK_HEAD` or
    // `REVERT_HEAD`: nothing is picked, and git's sequencer keeps the commits left. Continued, it
    // stops at the second step's conflict, which the file names then.
    const cases = [_]struct { Series, []const u8 }{
        .{ .cherry_pick, "- -> exit:1 Change b on topic unmerged:b.txt head:Change a and b on main" },
        .{ .revert, "- -> exit:1 Change b unmerged:b.txt head:Change a and b again" },
    };
    for (cases) |case| {
        const series, const expected = case;
        const s = try Sandbox.create();
        defer s.destroy();
        _ = try stopInSeries(s, series);
        _ = try s.git("work", &.{ "reset", "--quiet", "--hard" });
        try expect(try s.exists("work/.git/sequencer"));
        try expectEqualStrings(expected, try goOnInSeries(s, series, "--continue"));
    }
}

/// What waits in `work` while GitDesk starts another command there (the test below).
const Waiting = enum { merge, rebase, am, cherry_pick, revert, conflicts_left };

/// What GitDesk starts while something waits (the test below).
const Started = enum { reorder, squash, rebase, merge, cherry_pick, revert };

/// The repository `work` where `waiting` stopped at a conflict, each file of it given HEAD's side
/// and added: nothing is conflicted and nothing is to commit. The conflict a stash pop left stays.
/// A branch `side` holds a commit of its own on the first commit. Its path.
fn waitsResolved(s: *Sandbox, waiting: Waiting) ![]const u8 {
    const repo = switch (waiting) {
        .conflicts_left => left: {
            const repo = try s.init("work");
            try s.commitFile("work", "a.txt", "base\n", "Add a");
            try s.write("work/a.txt", "stashed\n");
            _ = try s.git("work", &.{ "stash", "--quiet" });
            try s.commitFile("work", "a.txt", "ours\n", "Change a");
            try s.gitFails("work", &.{ "stash", "pop", "--quiet" });
            break :left repo;
        },
        inline else => |w| try stopInSeries(s, switch (w) {
            .merge, .cherry_pick => .cherry_pick,
            .rebase => .rebase_merge,
            .am => .am,
            .revert => .revert,
            .conflicts_left => unreachable,
        }),
    };
    if (waiting == .merge) {
        _ = try s.git("work", &.{ "cherry-pick", "--abort" });
        try s.gitFails("work", &.{ "merge", "--no-edit", "topic" });
    }
    if (waiting != .conflicts_left) _ = try s.git("work", &.{ "checkout", "HEAD", "--", "a.txt", "b.txt" });
    const root = std.mem.trimEnd(u8, try s.git("work", &.{ "rev-list", "--max-parents=0", "HEAD" }), "\n");
    const tree = try s.arena().print("{s}^{{tree}}", .{root});
    const side = std.mem.trimEnd(u8, try s.git("work", &.{ "commit-tree", tree, "-p", root, "-m", "Side" }), "\n");
    _ = try s.git("work", &.{ "branch", "side", side });
    return repo;
}

/// What `started` did in a repository where `waiting` waits, as GitDesk's executor runs it: `done`
/// or `failed`, then what waits after it: git's files of each operation, and the files unmerged.
fn startedWhileWaiting(s: *Sandbox, waiting: Waiting, started: Started) ![]const u8 {
    const repo = try waitsResolved(s, waiting);
    const head = try s.revParse("work", "HEAD");
    const parent = try s.revParse("work", "HEAD~1");
    const branch = if (waiting == .rebase) "topic" else "main";
    const result = switch (started) {
        .reorder => s.call(.@"Git.Reorder", repo, .{ .shas = &.{head}, .before = parent }),
        .squash => s.call(.@"Git.Squash", repo, squashRequest(&.{head}, parent, "Squashed")),
        .rebase => s.call(.@"Git.Rebase", repo, .{ .branch = "side" }),
        .merge => s.call(.@"Git.Merge", repo, .{ .branch = "side", .strategy = .merge }),
        .cherry_pick => s.call(.@"Git.CherryPick", repo, .{
            .shas = &.{try s.revParse("work", "side")},
            .branch = branch,
        }),
        .revert => s.call(.@"Git.Revert", repo, .{ .sha = head }),
    };
    var out: std.Io.Writer.Allocating = .init(s.arena());
    const w = &out.writer;
    if (result) |_| try w.writeAll("done") else |e| switch (e) {
        error.OpFailed => try w.writeAll("failed"),
        else => return e,
    }
    try w.writeAll(";");
    const heads = [_][]const u8{ "MERGE_HEAD", "rebase-merge", "rebase-apply", "CHERRY_PICK_HEAD", "REVERT_HEAD" };
    for (heads) |name| if (try s.exists(try s.arena().print("work/.git/{s}", .{name}))) try w.print(" {s}", .{name});
    const unmerged = try unmergedPaths(s);
    if (!std.mem.eql(u8, unmerged, "-")) try w.print(" unmerged:{s}", .{unmerged});
    return out.written();
}

// What GitDesk withholds while an operation waits rests on this (docs/decisions.md). With nothing
// conflicted and nothing to commit, git refuses a rebase, a reorder and a squash while a rebase or a
// `git am` waits, and a merge while a merge or a cherry-pick waits. Where it doesn't refuse, a
// rebase, a reorder, a squash and a cherry-pick run beside what waits: a merge and a cherry-pick
// that wait are dropped, or both wait, as a squash beside a cherry-pick that stops with "cannot
// amend"; a cherry-pick beside anything fails with git's sequencer's "is now empty". A merge runs
// beside a revert and a `git am`, and a revert beside anything, which drops a cherry-pick that
// waits. Every one of them is refused while conflicted files are left, as after a stash pop.
test "what git does with a reorder, a squash, a rebase, a merge, a pick and a revert while another waits" {
    const refused_rebase = .{ "failed; rebase-merge", "failed; rebase-apply" };
    const cases = [_]struct { Waiting, Started, []const u8 }{
        .{ .merge, .reorder, "failed; rebase-merge unmerged:a.txt,b.txt" },
        .{ .merge, .squash, "done;" },
        .{ .merge, .rebase, "done;" },
        .{ .merge, .merge, "failed; MERGE_HEAD" },
        .{ .merge, .cherry_pick, "done;" },
        .{ .merge, .revert, "done; MERGE_HEAD" },
        .{ .rebase, .reorder, refused_rebase[0] },
        .{ .rebase, .squash, refused_rebase[0] },
        .{ .rebase, .rebase, refused_rebase[0] },
        .{ .rebase, .merge, "done; rebase-merge" },
        .{ .rebase, .cherry_pick, "failed; rebase-merge" },
        .{ .rebase, .revert, "done; rebase-merge" },
        .{ .am, .reorder, refused_rebase[1] },
        .{ .am, .squash, refused_rebase[1] },
        .{ .am, .rebase, refused_rebase[1] },
        .{ .am, .merge, "done; rebase-apply" },
        .{ .am, .cherry_pick, "failed; rebase-apply CHERRY_PICK_HEAD" },
        .{ .am, .revert, "done; rebase-apply" },
        .{ .cherry_pick, .reorder, "failed; rebase-merge unmerged:a.txt,b.txt" },
        .{ .cherry_pick, .squash, "failed; rebase-merge CHERRY_PICK_HEAD" },
        .{ .cherry_pick, .rebase, "done;" },
        .{ .cherry_pick, .merge, "failed; CHERRY_PICK_HEAD" },
        .{ .cherry_pick, .cherry_pick, "failed; CHERRY_PICK_HEAD" },
        .{ .cherry_pick, .revert, "done;" },
        .{ .revert, .reorder, "failed; rebase-merge REVERT_HEAD unmerged:b.txt" },
        .{ .revert, .squash, "done;" },
        .{ .revert, .rebase, "done; REVERT_HEAD" },
        .{ .revert, .merge, "done; REVERT_HEAD" },
        .{ .revert, .cherry_pick, "failed; CHERRY_PICK_HEAD REVERT_HEAD" },
        .{ .revert, .revert, "done; REVERT_HEAD" },
        .{ .conflicts_left, .reorder, "failed; unmerged:a.txt" },
        .{ .conflicts_left, .squash, "failed; unmerged:a.txt" },
        .{ .conflicts_left, .rebase, "failed; unmerged:a.txt" },
        .{ .conflicts_left, .merge, "failed; unmerged:a.txt" },
        .{ .conflicts_left, .cherry_pick, "failed; unmerged:a.txt" },
        .{ .conflicts_left, .revert, "failed; unmerged:a.txt" },
    };
    var mismatches: usize = 0;
    for (cases) |case| {
        const waiting, const started, const expected = case;
        const s = try Sandbox.create();
        defer s.destroy();
        const got = try startedWhileWaiting(s, waiting, started);
        if (!std.mem.eql(u8, expected, got)) {
            mismatches += 1;
            const args = .{ waiting, started, expected, got };
            std.debug.print("{t} waits, {t}:\nexpected \"{s}\"\n     got \"{s}\"\n", args);
        }
    }
    try expectEqual(0, mismatches);
}

test "a continue is done where it goes past its step, and fails with git's words where it stops at it" {
    // As git does it in the tests above: past the first step to the second's conflict, the
    // continue did what it was asked; refused at the first step, by a hook or a lock, it fails
    // (docs/adr/index.md#0187).
    const cases = [_]struct { Series, Hindrance, bool }{
        .{ .rebase_merge, .none, true },
        .{ .rebase_merge, .index_lock, false },
        .{ .rebase_apply, .none, true },
        .{ .rebase_apply, .@"pre-applypatch", false },
        .{ .am, .none, true },
        .{ .am, .@"pre-applypatch", false },
        .{ .am, .index_lock, false },
        .{ .cherry_pick, .none, true },
        .{ .cherry_pick, .@"pre-commit", false },
        .{ .revert, .none, true },
        .{ .revert, .@"commit-msg", false },
    };
    for (cases) |case| {
        const series, const hindrance, const done = case;
        errdefer std.debug.print("{t} {t}\n", .{ series, hindrance });
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try resolvedInSeries(s, series, "resolved\n", hindrance);
        const before = try placeIn(s, series);
        if (done) {
            try s.call(.@"Git.Continue", repo, {});
            const next = try s.status(repo);
            try expectEqualStrings("b.txt", next.conflicts[0].path);
            try expect(!std.mem.eql(u8, before, try placeIn(s, series)));
        } else {
            const name: sandbox.M.Error = if (hindrance == .index_lock) .@"Repository.Locked" else .@"Git.Failed";
            _ = try s.expectError(.@"Git.Continue", name, repo, {});
            try expectEqualStrings(before, try placeIn(s, series));
        }
    }
    // A step that brings nothing, skipped (ADR 0092), and commits left with none picked, go on as
    // a continue does.
    for ([_]Series{ .cherry_pick, .revert }) |series| {
        const s = try Sandbox.create();
        defer s.destroy();
        const skipped = try resolvedInSeries(s, series, "ours\n", .none);
        try s.call(.@"Git.Continue", skipped, {});
        try expectEqualStrings("b.txt", (try s.status(skipped)).conflicts[0].path);
    }
    for ([_]Series{ .cherry_pick, .revert }) |series| {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try stopInSeries(s, series);
        _ = try s.git("work", &.{ "reset", "--quiet", "--hard" });
        try s.call(.@"Git.Continue", repo, {});
        try expectEqualStrings("b.txt", (try s.status(repo)).conflicts[0].path);
    }
}

/// The repository `work` whose cherry-pick or revert, `series`, of two commits stopped at the
/// conflict of the first, in `a.txt`, with the second, of `b.txt`, to apply cleanly after it;
/// its path. The stop is resolved and added where `resolved`, and thrown away by a hard reset,
/// which leaves none picked, where not.
fn stopBeforeCleanStep(s: *Sandbox, series: Series, resolved: bool) ![]const u8 {
    const repo = try s.init("work");
    try s.write("work/a.txt", "base\n");
    try s.write("work/b.txt", "base\n");
    _ = try s.git("work", &.{ "add", "." });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Add a and b" });
    switch (series) {
        .cherry_pick => {
            _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
            try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
            try s.commitFile("work", "b.txt", "theirs\n", "Change b on topic");
            _ = try s.git("work", &.{ "switch", "--quiet", "main" });
            try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
            try s.gitFails("work", &.{ "cherry-pick", "topic~1", "topic" });
        },
        .revert => {
            try s.commitFile("work", "a.txt", "reverted\n", "Change a");
            try s.commitFile("work", "b.txt", "reverted\n", "Change b");
            try s.commitFile("work", "a.txt", "ours\n", "Change a again");
            try s.gitFails("work", &.{ "revert", "--no-edit", "HEAD~2", "HEAD~1" });
        },
        else => unreachable,
    }
    if (resolved) {
        try s.write("work/a.txt", "resolved\n");
        _ = try s.git("work", &.{ "add", "--", "a.txt" });
    } else {
        _ = try s.git("work", &.{ "reset", "--quiet", "--hard" });
        try expect(try s.exists("work/.git/sequencer"));
    }
    return repo;
}

/// A hook that refuses the message of a commit that changes b, and lets the others through.
const refuses_change_b = "grep -q 'Change b' \"$1\" && { echo 'the hook says no' >&2; exit 1; }\nexit 0\n";

test "a next commit a hook refuses: git marks the stop of a cherry-pick, and not of a revert" {
    // git's sequencer commits a commit that applies cleanly without `pre-commit` and
    // `commit-msg`; it runs `prepare-commit-msg`, which may refuse it. git then fails with the
    // commit's changes added and nothing conflicted: before 2.56 with 128, and from 2.56 with 1
    // (git's commit 18f5750beb, "sequencer: never reschedule on failed commit"). A cherry-pick
    // names that commit by `CHERRY_PICK_HEAD`: the place moved on from the commit that stopped
    // first, or from none picked after a hard reset. A revert writes no `REVERT_HEAD`: the place
    // reads as none, which is past neither.
    const cases = [_]struct { Series, bool, []const u8 }{
        .{ .cherry_pick, true, "Change a on topic -> exit:failed Change b on topic unmerged:- head:Change a on topic" },
        .{ .cherry_pick, false, "- -> exit:failed Change b on topic unmerged:- head:Change a on main" },
        .{ .revert, true, "Change a -> exit:failed - unmerged:- head:Revert \"Change a\"" },
        .{ .revert, false, "- -> exit:failed - unmerged:- head:Change a again" },
    };
    for (cases) |case| {
        const series, const resolved, const expected = case;
        errdefer std.debug.print("{t} resolved:{}\n", .{ series, resolved });
        const s = try Sandbox.create();
        defer s.destroy();
        _ = try stopBeforeCleanStep(s, series, resolved);
        try writeHook(s, "pre-commit", refuses_change_b);
        try writeHook(s, "commit-msg", refuses_change_b);
        try writeHook(s, "prepare-commit-msg", refuses_change_b);
        var failed = try goOnInSeries(s, series, "--continue");
        for ([_][]const u8{ " -> exit:1 ", " -> exit:128 " }) |code| {
            failed = try std.mem.replaceOwned(u8, s.arena(), failed, code, " -> exit:failed ");
        }
        try expectEqualStrings(expected, failed);
        try expect(try s.exists("work/.git/sequencer"));
    }
    // Each waits with nothing conflicted and the refused commit's change added, and the banner
    // says to continue it.
    for (cases) |case| {
        const series, const resolved, _ = case;
        errdefer std.debug.print("{t} resolved:{}\n", .{ series, resolved });
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try stopBeforeCleanStep(s, series, resolved);
        try writeHook(s, "prepare-commit-msg", refuses_change_b);
        switch (series) {
            // Past its step, the continue is done (ADR 0187). Continued again, git commits the
            // commit by `git commit`, whose hook refuses it at that place: the continue fails
            // with git's words.
            .cherry_pick => try s.call(.@"Git.Continue", repo, {}),
            // git's state says nothing of the stop: the continue fails with git's words.
            .revert => {
                const refused = try s.expectFailure(.@"Git.Continue", repo, {});
                try expect(std.mem.find(u8, refused, "the hook says no") != null);
            },
            else => unreachable,
        }
        const stopped = try s.status(repo);
        const operation: t.Operation = if (series == .cherry_pick) .cherryPick else .revert;
        try expectEqual(operation, stopped.operation.?);
        try expectEqual(0, stopped.conflicts.len);
        try expectChanges(&.{.{ .path = "b.txt", .kind = .modified }}, stopped.changes);
        const banner = app_texts.banner(s.arena(), operation, 0, stopped.editing);
        const waits = if (series == .cherry_pick) "the cherry-pick" else "the revert";
        try expectEqualStrings(try s.arena().print("All conflicts are resolved: continue {s}", .{waits}), banner);
        const place = try placeIn(s, series);
        const refused = try s.expectFailure(.@"Git.Continue", repo, {});
        // A revert with commits left and none picked refuses the change added
        // (issue 7232313).
        const words = if (series == .cherry_pick) "the hook says no" else "would be overwritten";
        try expect(std.mem.find(u8, refused, words) != null);
        try expectEqualStrings(place, try placeIn(s, series));
        // Given up, the branch is where the operation started.
        try s.call(.@"Git.Abort", repo, {});
        const over = try s.status(repo);
        try expectEqual(null, over.operation);
        try expectEqual(0, over.changes.len);
        const start = if (series == .cherry_pick) "Change a on main" else "Change a again";
        try expectEqualStrings(start, std.mem.trimEnd(u8, try s.git("work", &.{ "log", "-1", "--format=%s" }), "\n"));
    }
}

test "a rebase that applies patches skips a commit that brings nothing by its own action, not by continuing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try patchesOfTopic(s);
    // A rebase by the apply backend of topic onto main: the change of `a.txt` conflicts.
    _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
    try s.gitFails("work", &.{ "-c", "rebase.backend=apply", "rebase", "--quiet", "main" });
    try expect(try s.exists("work/.git/rebase-apply"));
    try expect(!try s.exists("work/.git/rebase-apply/applying"));
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .head });
    const stopped = try s.status(repo);
    try expectEqual(.rebase, stopped.operation.?);
    try expect(stopped.patchNotApplied);
    _ = try s.expectFailure(.@"Git.Continue", repo, {});
    try expectEqual(.rebase, (try s.status(repo)).operation.?);
    try s.call(.@"Git.Skip", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings("Add e on topic\nChange a on main\nAdd o\nAdd a\n", try summaries(s, "work"));
}

test "a squash merge's message left from outside with nothing to commit waits as a merge until continued or given up" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "side" });
    try commitOn(s, "work", "side", "s.txt", "s\n", "Add s on side");
    const before = try revParse(s, "work", "HEAD");

    for ([_]sandbox.M.Effect{ .@"Git.Continue", .@"Git.Abort" }) |effect| {
        // A squash merge in a terminal, whose changes are thrown away: git keeps its message.
        _ = try s.git("work", &.{ "merge", "--quiet", "--squash", "side" });
        _ = try s.git("work", &.{ "rm", "--quiet", "--cached", "s.txt" });
        try s.remove("work/s.txt");
        try expect(try s.exists("work/.git/SQUASH_MSG"));
        const left = try s.status(repo);
        try expectEqual(.merge, left.operation.?);
        try expectEqual(0, left.conflicts.len);
        try expectEqual(0, left.changes.len);
        // Continuing commits nothing, and giving up sets back nothing: either ends it.
        switch (effect) {
            inline .@"Git.Continue", .@"Git.Abort" => |e| try s.call(e, repo, {}),
            else => unreachable,
        }
        const ended = try s.status(repo);
        try expectEqual(null, ended.operation);
        try expectEqual(0, ended.changes.len);
        try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
        try expect(!try s.exists("work/.git/SQUASH_MSG"));
    }
}

test "a squash merge stopped at a conflict from outside keeps SQUASH_MSG and no MERGE_HEAD, and waits as a merge" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    try commitOn(s, "work", "topic", "a.txt", "theirs\n", "Change a on topic");
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    const before = try revParse(s, "work", "HEAD");

    // Each way a terminal ends it: a commit, the resets, and a stash once the file is added.
    const Ending = enum { commit, reset_merge, reset, reset_hard, stash };
    for (std.enums.values(Ending)) |ending| {
        try s.gitFails("work", &.{ "merge", "--quiet", "--squash", "topic" });
        try expect(try s.exists("work/.git/SQUASH_MSG"));
        try expect(try s.exists("work/.git/MERGE_MSG"));
        try expect(try s.exists("work/.git/AUTO_MERGE"));
        try expect(!try s.exists("work/.git/MERGE_HEAD"));
        const stopped = try s.status(repo);
        try expectEqual(.merge, stopped.operation.?);
        try expectEqual(1, stopped.conflicts.len);
        try expectEqualStrings("a.txt", stopped.conflicts[0].path);
        switch (ending) {
            .commit => {
                _ = try s.git("work", &.{ "add", "a.txt" });
                try expectEqual(.merge, (try s.status(repo)).operation.?);
                _ = try s.git("work", &.{ "commit", "--quiet", "--no-edit" });
            },
            .reset_merge => _ = try s.git("work", &.{ "reset", "--quiet", "--merge" }),
            .reset => _ = try s.git("work", &.{ "reset", "--quiet" }),
            .reset_hard => _ = try s.git("work", &.{ "reset", "--quiet", "--hard" }),
            .stash => {
                // A stash of a conflicted file fails, and the squash merge still waits.
                try s.gitFails("work", &.{ "stash", "push", "--quiet" });
                try expect(try s.exists("work/.git/SQUASH_MSG"));
                try expectEqual(.merge, (try s.status(repo)).operation.?);
                _ = try s.git("work", &.{ "add", "a.txt" });
                _ = try s.git("work", &.{ "stash", "push", "--quiet" });
            },
        }
        try expect(!try s.exists("work/.git/SQUASH_MSG"));
        try expectEqual(null, (try s.status(repo)).operation);
        // Back to where it started, for the next.
        _ = try s.git("work", &.{ "reset", "--quiet", "--hard", before });
        if (ending == .stash) _ = try s.git("work", &.{ "stash", "drop", "--quiet" });
    }
}

test "after a hard reset in a pick of several commits, git's sequencer waits: continued, it picks the commits left" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    try commitOn(s, "work", "topic", "a.txt", "theirs\n", "Change a on topic");
    try commitOn(s, "work", "topic", "e.txt", "e\n", "Add e on topic");
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    const start = try revParse(s, "work", "HEAD");
    const picks: []const []const u8 = &.{ try revParse(s, "work", "topic~1"), try revParse(s, "work", "topic") };

    for ([_]sandbox.M.Effect{ .@"Git.Continue", .@"Git.Abort" }) |effect| {
        _ = try s.git("work", &.{ "reset", "--quiet", "--hard", start });
        // The first conflicts; a hard reset throws its conflict away, with `CHERRY_PICK_HEAD`.
        _ = try s.expectFailure(.@"Git.CherryPick", repo, .{ .shas = picks, .branch = "main" });
        _ = try s.git("work", &.{ "reset", "--quiet", "--hard" });
        try expect(!try s.exists("work/.git/CHERRY_PICK_HEAD"));
        try expect(try s.exists("work/.git/sequencer"));
        const reset = try s.status(repo);
        try expectEqual(.cherryPick, reset.operation.?);
        try expectEqual(0, reset.conflicts.len);
        try expectEqual(0, reset.changes.len);
        switch (effect) {
            inline .@"Git.Continue", .@"Git.Abort" => |e| try s.call(e, repo, {}),
            else => unreachable,
        }
        const ended = try s.status(repo);
        try expectEqual(null, ended.operation);
        try expectEqual(0, ended.changes.len);
        try expect(!try s.exists("work/.git/sequencer"));
        try expectEqualStrings("ours\n", try s.read("work/a.txt"));
        if (effect == .@"Git.Continue") {
            // The commit that stopped is left out, and the one after it is picked.
            try expectEqualStrings("Add e on topic\nChange a on main\nAdd a\n", try summaries(s, "work"));
        } else {
            // Given up, the branch is where the pick started.
            try expectEqualStrings(start, try revParse(s, "work", "HEAD"));
            try expect(!try s.exists("work/e.txt"));
        }
    }
}

test "a reset sets the branch back to a commit, and what the commits after it changed is a change again" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    const first = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "a.txt", "2\n", "Second");
    try s.commitFile("work", "b.txt", "b\n", "Add b");

    try s.call(.@"Git.ResetMixed", repo, .{ .sha = first });
    const reset = try s.status(repo);
    try expectEqual(1, reset.totalCommits);
    try expectEqualStrings(first, try revParse(s, "work", "HEAD"));
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "b.txt", .kind = .untracked },
    }, reset.changes);
    try expectEqualStrings("2\n", try s.read("work/a.txt"));
    // Nothing is in the index.
    _ = try s.git("work", &.{ "diff", "--cached", "--quiet" });

    _ = try s.expectFailure(.@"Git.ResetMixed", repo, .{ .sha = "0000000000000000000000000000000000000000" });
    _ = try s.expectFailure(.@"Git.ResetMixed", repo, .{ .sha = "--hard" });
    try expectEqualStrings(first, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("2\n", try s.read("work/a.txt"));
}

test "the reflog lists where HEAD was, newest first, a commit no branch holds among them" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    // A repository with no commit has no reflog yet.
    try expectEqual(0, (try s.call(.@"Git.Reflog", repo, {})).entries.len);
    try s.commitFile("work", "a.txt", "1\n", "First");
    const first = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "a.txt", "2\n", "Fix the parser");
    const lost = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{ "reset", "--hard", "--quiet", first });

    const read = try s.call(.@"Git.Reflog", repo, {});
    try expectEqual(3, read.entries.len);
    const newest = read.entries[0];
    try expectEqualStrings(first, newest.commit.sha);
    try expect(std.mem.startsWith(u8, newest.subject, "reset: moving to "));
    try expect(newest.time > 0);
    try expectEqualStrings(lost, read.entries[1].commit.sha);
    try expectEqualStrings("Fix the parser", read.entries[1].commit.summary);
    try expectEqualStrings("commit: Fix the parser", read.entries[1].subject);
    try expectEqualStrings("commit (initial): First", read.entries[2].subject);
}

test "a reset to an entry keeps the changes, and nothing is reset where one is in the way" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    const first = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "a.txt", "2\n", "Second");
    const second = try revParse(s, "work", "HEAD");
    try s.write("work/b.txt", "b\n");
    _ = try s.git("work", &.{ "add", "b.txt" });

    try s.call(.@"Git.ResetKeep", repo, .{ .sha = first });
    try expectEqualStrings(first, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("1\n", try s.read("work/a.txt"));
    try expectEqualStrings("b\n", try s.read("work/b.txt"));

    // A change of a file that differs between the two commits is in the way.
    try s.write("work/a.txt", "mine\n");
    _ = try s.expectFailure(.@"Git.ResetKeep", repo, .{ .sha = second });
    try expectEqualStrings(first, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("mine\n", try s.read("work/a.txt"));
    _ = try s.expectFailure(.@"Git.ResetKeep", repo, .{ .sha = "--hard" });
}

// ---- git's version, the app's state and git's global config ----

test "git's version is the program the settings name and its three numbers; a git that is not there fails" {
    const s = try Sandbox.create();
    defer s.destroy();
    const found = try s.call(.@"Git.Version", null, {});
    try expectEqualStrings(s.git_program, found.program);
    // The sandbox needs 2.28, for `init.defaultBranch`.
    try expect(found.version.order(.{ .major = 2, .minor = 28, .patch = 0 }) != .lt);

    s.git_program = try s.path("nowhere/git");
    try s.restart();
    const cause = try s.expectError(.@"Git.Version", .@"Git.Missing", null, {});
    try expectEqualStrings(try s.arena().print("git was not found at {s}", .{s.git_program}), cause);
}

test "the first start has no state; the identity is written to git's global config" {
    const s = try Sandbox.create();
    defer s.destroy();
    const fresh = try s.call(.@"State.Read", null, {});
    try expect(!fresh.welcomeCompleted);
    try expectEqual(.{ 0, 0 }, .{ fresh.repositories.len, fresh.aliases.len });
    try expectEqual(0, fresh.windows.len);
    try expectEqual(.unified, fresh.diff.layout);
    try expectEqual(null, (try s.call(.@"Git.Identity", null, {})).identity);
    try expect(!try s.exists("state/state.json")); // reading writes nothing

    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .userName, .value = "Grace Hopper" });
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .userEmail, .value = "grace@example.com" });
    try s.call(.@"State.Welcomed", null, {});
    try expect(std.mem.find(u8, try s.read(sandbox.global_config), "name = Grace Hopper") != null);
    try s.restart();
    try expect((try s.call(.@"State.Read", null, {})).welcomeCompleted);
    const identity = (try s.call(.@"Git.Identity", null, {})).identity.?;
    try expectEqualStrings("Grace Hopper", identity.name);
    try expectEqualStrings("grace@example.com", identity.email);
}

test "the repositories, the windows a quit saved, aliases, diff settings, tags to push and pins survive a restart" {
    const s = try Sandbox.create();
    defer s.destroy();
    const one = try s.init("one");
    const two = try s.init("two");
    try s.call(.@"State.Open", null, .{ .repository = one });
    try s.call(.@"State.Open", null, .{ .repository = two });
    try s.call(.@"State.Open", null, .{ .repository = two }); // twice is once
    try s.call(.@"State.Rename", null, .{ .repository = one, .alias = "first" });
    try s.call(.@"State.ShowDiffs", null, .{ .layout = .split, .hideWhitespace = true, .imageCompare = .difference });
    try expect((try s.call(.@"State.Read", null, {})).history.graph); // the graph is drawn at first
    try s.call(.@"State.HistoryOptions", null, .{ .graph = false, .order = .topology });
    try s.call(.@"State.TagsToPush", null, .{ .repository = one, .tags = &.{ "v1", "v2" } });
    try s.call(.@"State.PinnedBranches", null, .{ .repository = one, .branches = &.{"release/2026-12"} });
    try s.call(.@"State.RepositoryGroups", null, .{ .groups = &.{
        .{ .name = "Work", .repositories = &.{one} },
        .{ .name = "Empty" },
    } });
    // Opening names no window: a quit saves them.
    try expectEqual(0, (try s.call(.@"State.Read", null, {})).windows.len);
    try s.call(.@"State.Windows", null, .{ .windows = &.{ two, one } });

    try s.restart();
    const loaded = try s.call(.@"State.Read", null, {});
    try expectEqual(2, loaded.repositories.len);
    try expectEqualStrings(one, loaded.repositories[0]);
    try expectEqual(2, loaded.windows.len);
    try expectEqualStrings(two, loaded.windows[0]);
    try expect(std.mem.find(u8, try s.read("state/state.json"), "current") == null);
    try expectEqual(1, loaded.aliases.len);
    try expectEqualStrings("first", loaded.aliases[0].alias);
    try expectEqual(.split, loaded.diff.layout);
    try expect(loaded.diff.hideWhitespace);
    // How images are compared, beside them (ADR 0302).
    try expectEqual(.difference, loaded.diff.imageCompare);
    // The history's options, under a key of their own.
    try expect(!loaded.history.graph and loaded.history.order == .topology);
    try expect(std.mem.find(u8, try s.read("state/state.json"), "\"history\"") != null);
    // The tags that wait for a push (ADR 0253).
    try expectEqual(1, loaded.tagsToPush.len);
    try expectEqualStrings("v2", loaded.tagsToPush[0].tags[1]);
    // The branches pinned, under a key of their own (ADR 0293).
    try expectEqual(1, loaded.pinnedBranches.len);
    try expectEqualStrings("release/2026-12", loaded.pinnedBranches[0].branches[0]);
    try expect(std.mem.find(u8, try s.read("state/state.json"), "\"pinnedBranches\"") != null);
    // The groups of the repositories, an empty one too (ADR 0296).
    try expectEqual(2, loaded.repositoryGroups.len);
    try expectEqualStrings("Work", loaded.repositoryGroups[0].name);
    try expectEqualStrings(one, loaded.repositoryGroups[0].repositories[0]);
    try expectEqualStrings("Empty", loaded.repositoryGroups[1].name);
    try expectEqual(0, loaded.repositoryGroups[1].repositories.len);

    // The layout Words is written as the unified layout with a field of its own, and read back
    // (docs/adr/0289-the-diff-compares-by-words.md).
    try s.call(.@"State.ShowDiffs", null, .{ .layout = .words, .hideWhitespace = false });
    try s.restart();
    try expectEqual(.words, (try s.call(.@"State.Read", null, {})).diff.layout);
    const file = try s.read("state/state.json");
    try expect(std.mem.find(u8, file, "\"layout\": \"unified\"") != null);
    try expect(std.mem.find(u8, file, "\"words\": true") != null);

    // Forgetting a repository forgets its alias, its tags and its pins, and takes it out of its
    // group, which stays.
    try s.call(.@"State.Forget", null, .{ .repository = one });
    try s.restart();
    const left = try s.call(.@"State.Read", null, {});
    try expectEqual(1, left.repositories.len);
    try expectEqual(0, left.aliases.len);
    try expectEqual(0, left.tagsToPush.len);
    try expectEqual(0, left.pinnedBranches.len);
    try expectEqual(2, left.repositoryGroups.len);
    try expectEqual(0, left.repositoryGroups[0].repositories.len);
    try expect(try s.exists("one/.git")); // forgotten, not deleted
    try s.call(.@"State.Forget", null, .{ .repository = two });
    const none = try s.call(.@"State.Read", null, {});
    try expectEqual(0, none.repositories.len);
}

test "a state file that is not GitDesk's can't be read, and one of another version reads" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.write("state/state.json", "not json");
    const cause = try s.expectFailure(.@"State.Read", null, {});
    try expect(std.mem.find(u8, cause, "state") != null);
    // The file is read again on the next try.
    try s.write("state/state.json", "{\"welcomeCompleted\": true, \"somethingNew\": [1, 2]}");
    const loaded = try s.call(.@"State.Read", null, {});
    try expect(loaded.welcomeCompleted);
    try expectEqual(0, loaded.repositories.len);
    // A file written before the settings were kept has the defaults.
    try expectEqualDeep(t.StateSettings{}, loaded.settings);
    // A file edited by hand that names a repository twice names it once, where it named it first.
    try s.restart();
    try s.write("state/state.json", "{\"repositories\": [\"/r/one\", \"/r/two\", \"/r/one\"]}");
    const twice = try s.call(.@"State.Read", null, {});
    try expectEqual(2, twice.repositories.len);
    try expectEqualStrings("/r/one", twice.repositories[0]);
    try expectEqualStrings("/r/two", twice.repositories[1]);
    // A file without groups has none; one whose groups name a repository it doesn't keep, or one
    // twice, keeps it out, or in its first group (ADR 0296).
    try expectEqual(0, twice.repositoryGroups.len);
    try s.restart();
    try s.write("state/state.json",
        \\{"repositories": ["/r/one", "/r/two"], "repositoryGroups": [
        \\  {"name": "A", "repositories": ["/r/one", "/r/gone"]},
        \\  {"name": "B", "repositories": ["/r/one", "/r/two"]}]}
    );
    const groups = (try s.call(.@"State.Read", null, {})).repositoryGroups;
    try expectEqual(2, groups.len);
    try expectEqual(1, groups[0].repositories.len);
    try expectEqualStrings("/r/one", groups[0].repositories[0]);
    try expectEqual(1, groups[1].repositories.len);
    try expectEqualStrings("/r/two", groups[1].repositories[0]);
}

test "the settings are saved with the state, and a prompt turned off stays off after a restart" {
    const s = try Sandbox.create();
    defer s.destroy();
    try expectEqualDeep(t.StateSettings{}, (try s.call(.@"State.Read", null, {})).settings);
    try s.call(.@"State.Settings", null, .{ .prompts = .{ .forcePushing = false }, .branchSwitchBehavior = .stash });
    try s.call(.@"State.PromptOff", null, .{ .prompt = .undoCommit });
    try s.restart();
    const settings = (try s.call(.@"State.Read", null, {})).settings;
    try expect(!settings.prompts.forcePushing and !settings.prompts.undoCommit);
    try expect(settings.prompts.removingRepositories);
    try expectEqual(.stash, settings.branchSwitchBehavior);
    try expect(std.mem.find(u8, try s.read("state/state.json"), "\"branchSwitchBehavior\": \"stash\"") != null);
}

test "a write of the saved state the disk refuses says which file and why, in words" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.call(.@"State.Settings", null, .{ .branchSwitchBehavior = .stash });
    const cwd = std.Io.Dir.cwd();
    try cwd.setFilePermissions(s.io, s.state_dir, @fromBackingInt(@intCast(0o500)), .{});
    defer cwd.setFilePermissions(s.io, s.state_dir, .default_dir, .{}) catch {};
    const cause = try s.expectError(.@"State.Settings", .Internal, null, .{ .branchSwitchBehavior = .bring });
    const said = try s.arena().print("{s}/state.json can't be written, as GitDesk may not write in its folder", .{
        s.state_dir,
    });
    try std.testing.expectEqualStrings(said, cause);
    // What was saved stays.
    try cwd.setFilePermissions(s.io, s.state_dir, .default_dir, .{});
    try expectEqual(.stash, (try s.call(.@"State.Read", null, {})).settings.branchSwitchBehavior);
}

/// Sets the mode of the file or folder `name` of the sandbox to `mode`.
fn setMode(s: *Sandbox, name: []const u8, mode: u32) !void {
    try std.Io.Dir.cwd().setFilePermissions(s.io, try s.path(name), @fromBackingInt(@intCast(mode)), .{});
}

test "a file of the working tree the disk refuses to write says which and why, in words" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/locked/kept.txt", "kept\n");
    try setMode(s, "work/locked", 0o500);
    defer setMode(s, "work/locked", 0o755) catch {};
    try expectEqualStrings(
        "locked/notes.md can't be written, as GitDesk may not write there",
        try s.expectFailure(.@"File.Write", repo, .{ .path = "locked/notes.md", .text = "# Notes\n" }),
    );
    try expectEqualStrings(
        "locked/.gitignore can't be written, as GitDesk may not write there",
        try s.expectFailure(.@"File.AppendLine", repo, .{ .path = "locked/.gitignore", .line = "*.log" }),
    );
}

test "an executor that runs out of memory fails as Internal and says so in words" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const job = s.job(.@"File.Write", repo, .{ .path = "notes.md", .text = "# Notes\n" });
    var failing: std.testing.FailingAllocator = .init(s.arena(), .{ .fail_index = 0 });
    job.job.arena = failing.allocator();
    try std.testing.expectError(error.OpFailed, s.runJob(.@"File.Write", job));
    try expectEqual(.Internal, s.failure.?.name);
    try expectEqualStrings("GitDesk ran out of memory", s.failure.?.cause);
}

test "a file of the working tree the disk refuses to read says which and why, in words" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/.gitignore", "*.log\n");
    try setMode(s, "work/.gitignore", 0o000);
    defer setMode(s, "work/.gitignore", 0o644) catch {};
    try expectEqualStrings(
        ".gitignore can't be read, as GitDesk may not read it",
        try s.expectFailure(.@"File.AppendLine", repo, .{ .path = ".gitignore", .line = "build/" }),
    );
    try expectEqualStrings(
        ".gitignore can't be read, as GitDesk may not read it",
        try s.expectFailure(.@"Git.RepositorySettings", repo, {}),
    );
}

test "the paths and the patch for git the disk refuses to write in the git folder say why, in words" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", ten_lines, "Add a");
    try s.write("work/a.txt", edited_lines);
    const patch = try toStage(s, repo, "a.txt", &.{"2b"});
    try setMode(s, "work/.git", 0o500);
    defer setMode(s, "work/.git", 0o755) catch {};
    const refused = "can't be written to {s}/.git/{s}, as GitDesk may not write there";
    try expectEqualStrings(
        try s.arena().print("the paths " ++ refused, .{ repo, "GITDESK_PATHS" }),
        try s.expectFailure(.@"Git.Add", repo, .{ .paths = &.{"a.txt"} }),
    );
    try expectEqualStrings(
        try s.arena().print("the patch " ++ refused, .{ repo, "GITDESK_PATCH" }),
        try s.expectFailure(.@"Git.Apply", repo, .{ .files = &.{patch}, .action = .stage }),
    );
}

test "a folder the disk refuses to make for a repository or a clone says which and why, in words" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.write("locked/kept.txt", "kept\n");
    try setMode(s, "locked", 0o500);
    defer setMode(s, "locked", 0o755) catch {};
    const refused = "the folder {s} can't be created, as GitDesk may not make a folder there";
    const folder = try s.path("locked/projects/engine");
    try expectEqualStrings(
        try s.arena().print(refused, .{folder}),
        try s.expectFailure(.@"Git.Init", null, .{ .path = folder }),
    );
    const around = try s.path("locked/projects");
    try expectEqualStrings(try s.arena().print(refused, .{around}), try s.expectFailure(.@"Git.Clone", null, .{
        .source = "https://example.com/ada/engine.git",
        .path = folder,
    }));
}

test "a new repository is made in its folder, where there is none yet" {
    const s = try Sandbox.create();
    defer s.destroy();
    const folder = try s.path("projects/engine");
    const top = try s.call(.@"Git.Init", null, .{ .path = folder });
    try expectEqualStrings(folder, top.path);
    try expect(try s.exists("projects/engine/.git"));
    const status = try s.status(top.path);
    try expectEqual(0, status.totalCommits);
    try expectEqualStrings("main", status.branch);

    const cause = try s.expectFailure(.@"Git.Init", null, .{ .path = folder });
    try expect(std.mem.find(u8, cause, "already holds a repository") != null);
}

test "a new repository starts on the default branch the global config names, else on main" {
    const s = try Sandbox.create();
    defer s.destroy();
    try s.write(sandbox.global_config, "[init]\n\tdefaultBranch = trunk\n");
    const named = try s.call(.@"Git.Init", null, .{ .path = try s.path("named") });
    try expectEqualStrings("trunk", (try s.status(named.path)).branch);

    // git without a setting starts on its own default; GitDesk's is main.
    try s.write(sandbox.global_config, "");
    const unnamed = try s.call(.@"Git.Init", null, .{ .path = try s.path("unnamed") });
    try expectEqualStrings("main", (try s.status(unnamed.path)).branch);
}

test "the settings write the branch a new repository starts on to the global config, which reads it back" {
    const s = try Sandbox.create();
    defer s.destroy();
    // The sandbox's global config names main.
    try expectEqualStrings("main", (try s.call(.@"Git.Identity", null, {})).defaultBranch.?);
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .initDefaultBranch, .value = "trunk" });
    try expect(std.mem.find(u8, try s.read(sandbox.global_config), "defaultBranch = trunk") != null);
    const read = try s.call(.@"Git.Identity", null, {});
    try expectEqualStrings("trunk", read.defaultBranch.?);
    try expectEqual(null, read.identity); // the identity is apart from it
    const made = try s.call(.@"Git.Init", null, .{ .path = try s.path("made") });
    try expectEqualStrings("trunk", (try s.status(made.path)).branch);

    try s.write(sandbox.global_config, "");
    try expectEqual(null, (try s.call(.@"Git.Identity", null, {})).defaultBranch);
}

/// Expects `job` to have reported progress, the last report at 100% of a phase git names.
fn expectProgress(comptime effect: sandbox.M.Effect, job: *const sandbox.Host.TestJob(effect)) !void {
    const reported = job.reported.items;
    errdefer for (reported) |p| std.debug.print("  {?s} {?d}\n", .{ p.phase, p.percent });
    try expect(reported.len != 0);
    for (reported) |p| try expect(p.phase.?.len != 0 and p.percent.? >= 0 and p.percent.? <= 100);
    try expectEqual(100, reported[reported.len - 1].percent.?);
}

test "fetch, pull and push report the progress git prints" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "Add a" }});
    const main: t.FetchRequest = .{ .branch = "main" };

    // Push: git writes the objects of the commit to the remote.
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    const push = s.job(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain });
    try s.runJob(.@"Git.Push", push);
    const pushed = try s.status(repo);
    try expectEqual(.{ 0, 0 }, .{ pushed.ahead, pushed.behind });
    try expectProgress(.@"Git.Push", push);
    try expectEqualStrings("Add b\n", try s.git("origin.git", &.{ "log", "-1", "--format=%s", "main" }));

    // Someone else pushes: a fetch receives the commit, a pull merges it.
    _ = try s.git("other", &.{ "pull", "--quiet", "--no-rebase", "origin", "main" });
    try s.commitFile("other", "c.txt", "c\n", "Add c");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    const fetch = s.job(.@"Git.Fetch", repo, main);
    try s.runJob(.@"Git.Fetch", fetch);
    const fetched = try s.status(repo);
    try expectEqual(.{ 0, 1 }, .{ fetched.ahead, fetched.behind });
    try expectProgress(.@"Git.Fetch", fetch);

    // A push of a branch behind its remote is refused as such.
    try s.commitFile("work", "e.txt", "e\n", "Add e");
    try std.testing.expectError(error.OpFailed, s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain }));
    try expectEqual(.@"Git.PushRejected", s.failure.?.name);
    _ = try s.git("work", &.{ "reset", "--quiet", "--hard", "HEAD~1" });

    try s.commitFile("other", "d.txt", "d\n", "Add d");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    const pull = s.job(.@"Git.Pull", repo, main);
    try s.runJob(.@"Git.Pull", pull);
    const pulled = try s.status(repo);
    try expectEqual(.{ 0, 0 }, .{ pulled.ahead, pulled.behind });
    try expect(try s.exists("work/d.txt"));
    try expectProgress(.@"Git.Pull", pull);

    // A fetch whose call was cancelled runs no git command, and fails as `Cancelled`.
    const cancelled = s.job(.@"Git.Fetch", repo, main);
    cancelled.cancel(try s.executor(.@"Git.Fetch"));
    try std.testing.expectError(error.OpFailed, s.runJob(.@"Git.Fetch", cancelled));
    try expectEqual(.Cancelled, s.failure.?.name);
    try expectEqual(0, cancelled.reported.items.len);
}

test "a pull that stops at a conflict fails, and the status it left has the conflict" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "Add a" }});
    try s.commitFile("other", "a.txt", "theirs\n", "Theirs");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Ours");

    const cause = try s.expectFailure(.@"Git.Pull", repo, .{ .branch = "main" });
    try expectSays(cause, "Automatic merge failed; fix conflicts");
    const left = try s.status(repo);
    try expectEqual(.merge, left.operation.?);
    try expectEqualStrings("a.txt", left.conflicts[0].path);
}

test "a revert that stops at a conflict waits as a revert, and is continued once resolved, or aborted" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "one\n", "One");
    try s.commitFile("work", "a.txt", "two\n", "Two");
    try s.commitFile("work", "a.txt", "three\n", "Three");
    const two = std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "HEAD~1" }), "\n");

    // Undoing "Two" conflicts with "Three", which changed the same line after it.
    const cause = try s.expectFailure(.@"Git.Revert", repo, .{ .sha = two });
    try expectSays(cause, "could not revert");
    try expect(try s.exists("work/.git/REVERT_HEAD"));
    const stopped = try s.status(repo);
    try expectEqual(.revert, stopped.operation.?);
    try expectEqual(1, stopped.conflicts.len);
    try expectEqualStrings("a.txt", stopped.conflicts[0].path);

    // A side is taken and added; undoing that makes the conflict again.
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .head });
    try expectEqualStrings("three\n", try s.read("work/a.txt"));
    const resolved = try s.status(repo);
    try expectEqual(.revert, resolved.operation.?);
    try expectEqual(0, resolved.conflicts.len);
    try expectEqual(1, resolved.resolved.len);
    try expectEqualStrings("a.txt", resolved.resolved[0]);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .undo });
    const again = try s.status(repo);
    try expectEqual(1, again.conflicts.len);
    try expectEqual(0, again.resolved.len);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .head });
    // Keeping what the branch has leaves nothing to commit: continuing skips the revert, and it is over.
    try s.call(.@"Git.Continue", repo, {});
    const skipped = try s.status(repo);
    try expectEqual(null, skipped.operation);
    // git still holds the conflict of a.txt, and nothing waits: the status names no file resolved.
    try expectEqual(0, skipped.resolved.len);
    try expectEqual(0, skipped.changes.len);
    try expectEqual(3, skipped.totalCommits);
    try expect(!try s.exists("work/.git/REVERT_HEAD"));

    // Again, with the other side taken.
    _ = try s.expectFailure(.@"Git.Revert", repo, .{ .sha = two });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    try expectEqualStrings("one\n", try s.read("work/a.txt"));

    try s.call(.@"Git.Continue", repo, {});
    const continued = try s.status(repo);
    try expectEqual(null, continued.operation);
    try expectEqual(4, continued.totalCommits);
    try expectEqualStrings("Revert \"Two\"", continued.commits[0].summary);
    try expect(!try s.exists("work/.git/REVERT_HEAD"));

    // Undoing "Three" now conflicts with that revert, and is given up: nothing of it is left.
    const three = std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "HEAD~1" }), "\n");
    _ = try s.expectFailure(.@"Git.Revert", repo, .{ .sha = three });
    try expectEqual(.revert, (try s.status(repo)).operation.?);
    try s.call(.@"Git.Abort", repo, {});
    const aborted = try s.status(repo);
    try expectEqual(null, aborted.operation);
    try expectEqual(0, aborted.conflicts.len);
    try expectEqual(0, aborted.changes.len);
    try expectEqual(4, aborted.totalCommits);
    try expectEqualStrings("one\n", try s.read("work/a.txt"));
    try expect(!try s.exists("work/.git/REVERT_HEAD"));

    // Nothing waits now: there is nothing to continue or to give up.
    _ = try s.expectFailure(.@"Git.Continue", repo, {});
    _ = try s.expectFailure(.@"Git.Abort", repo, {});
}

/// Runs `effect` with `request` in `repo`, which the sandbox `s` holds, and returns the changes in
/// its way that git refused it over.
fn pickInTheWay(
    s: *Sandbox,
    comptime effect: sandbox.M.Effect,
    repo: []const u8,
    request: sandbox.M.RequestOf(effect),
) ![]const []const u8 {
    return (try s.runAsked(effect, s.job(effect, repo, request))).inTheWay;
}

test "a revert git refuses over changes in its way ends with them" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "a.txt", "one\n", "One");
    try s.commitFile("work", "a.txt", "two\n", "Two");
    const head = try s.revParse("work", "HEAD");

    // A change of the file the revert writes: git refuses, and nothing changes.
    try s.write("work/a.txt", "mine\n");
    const written = try pickInTheWay(s, .@"Git.Revert", repo, .{ .sha = head });
    try expectEqual(1, written.len);
    try expectEqualStrings("a.txt", written[0]);
    try expectEqualStrings(head, try s.revParse("work", "HEAD"));
    try expectEqualStrings("mine\n", try s.read("work/a.txt"));
    try expectEqual(null, (try s.status(repo)).operation);

    // A change in the index of a file it doesn't write is in its way too, as a revert writes a commit.
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "a.txt" });
    try s.write("work/b.txt", "staged\n");
    _ = try s.git("work", &.{ "add", "b.txt" });
    const staged = try pickInTheWay(s, .@"Git.Revert", repo, .{ .sha = head });
    try expectEqual(1, staged.len);
    try expectEqualStrings("b.txt", staged[0]);
    try expectEqualStrings(head, try s.revParse("work", "HEAD"));

    // A cherry-pick of several is refused the same way, and leaves nothing waiting.
    _ = try s.git("work", &.{ "branch", "topic", "HEAD~2" });
    const one = try s.revParse("work", "HEAD~1");
    const picked = try pickInTheWay(s, .@"Git.CherryPick", repo, .{ .shas = &.{ one, head }, .branch = "topic" });
    try expectEqual(1, picked.len);
    try expectEqualStrings("b.txt", picked[0]);
    const refused = try s.status(repo);
    try expectEqual(null, refused.operation);
    try expectEqualStrings("topic", refused.branch);
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });

    // The same change, not added, is in nobody's way: the revert goes through.
    _ = try s.git("work", &.{ "reset", "--quiet" });
    try s.call(.@"Git.Revert", repo, .{ .sha = head });
    const reverted = try s.status(repo);
    try expectEqualStrings("Revert \"Two\"", reverted.commits[0].summary);
    try expectEqualStrings("one\n", try s.read("work/a.txt"));
    try expectEqualStrings("staged\n", try s.read("work/b.txt"));
}

test "a revert beside a git am that waits ends with the changes in its way, and fails where the index is locked" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try patchesOfTopic(s);
    try s.gitFails("work", &.{ "am", "--quiet", topic_patches[0] });
    const head = try s.revParse("work", "HEAD");
    try s.write("work/a.txt", "mine\n");

    // git refuses over the change, and the am still waits.
    const written = try pickInTheWay(s, .@"Git.Revert", repo, .{ .sha = head });
    try expectEqual(1, written.len);
    try expectEqualStrings("a.txt", written[0]);
    try expectEqual(.am, (try s.status(repo)).operation.?);

    // git refuses for the lock before it looks at the change: the failure is the lock's.
    try s.write("work/.git/index.lock", "");
    _ = try s.expectError(.@"Git.Revert", .@"Repository.Locked", repo, .{ .sha = head });
    try s.remove("work/.git/index.lock");
    try expectEqualStrings(head, try s.revParse("work", "HEAD"));
    try expectEqualStrings("mine\n", try s.read("work/a.txt"));
    try expectEqual(.am, (try s.status(repo)).operation.?);
}

test "the status names the files resolved while a merge waits, and undoing makes each kind of conflict again" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    for ([_][]const u8{ "both.txt", "theirs gone.txt", "ours gone.txt", "terminal.txt" }) |file| {
        try s.commitFile("work", file, "base\n", "Base");
    }
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "other" });
    try s.commitFile("work", "both.txt", "theirs\n", "Theirs");
    try s.commitFile("work", "added.txt", "theirs\n", "Theirs");
    try s.commitFile("work", "ours gone.txt", "theirs\n", "Theirs");
    try s.commitFile("work", "terminal.txt", "theirs\n", "Theirs");
    _ = try s.git("work", &.{ "rm", "--quiet", "--", "theirs gone.txt" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Delete" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "both.txt", "ours\n", "Ours");
    try s.commitFile("work", "added.txt", "ours\n", "Ours");
    try s.commitFile("work", "theirs gone.txt", "ours\n", "Ours");
    try s.commitFile("work", "terminal.txt", "ours\n", "Ours");
    _ = try s.git("work", &.{ "rm", "--quiet", "--", "ours gone.txt" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Delete" });

    // Nothing waits: no file is named resolved.
    try expectEqual(0, (try s.status(repo)).resolved.len);
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "other", .strategy = .merge });
    const kinds = [_]t.Conflict{
        .{ .path = "added.txt", .head = .added, .incoming = .added },
        .{ .path = "both.txt", .head = .modified, .incoming = .modified },
        .{ .path = "ours gone.txt", .head = .deleted, .incoming = .modified },
        .{ .path = "theirs gone.txt", .head = .modified, .incoming = .deleted },
    };
    const stopped = try s.status(repo);
    try expectEqual(5, stopped.conflicts.len);
    try expectEqual(0, stopped.resolved.len);

    // Each kind resolved by GitDesk, a side that deleted the file taken where there is one, and
    // one file edited and added in a terminal.
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "added.txt", .choice = .incoming });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "both.txt", .choice = .head });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "ours gone.txt", .choice = .head });
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "theirs gone.txt", .choice = .incoming });
    try s.write("work/terminal.txt", "edited\n");
    _ = try s.git("work", &.{ "add", "--", "terminal.txt" });
    const resolved = try s.status(repo);
    try expectEqual(.merge, resolved.operation.?);
    try expectEqual(0, resolved.conflicts.len);
    const all = [_][]const u8{ "added.txt", "both.txt", "ours gone.txt", "terminal.txt", "theirs gone.txt" };
    try expectEqual(all.len, resolved.resolved.len);
    for (all, resolved.resolved) |want, got| try expectEqualStrings(want, got);

    // Undone, each is conflicted again with what each side did, and no longer resolved. Where
    // both sides have the file it is written with its markers; where a side deleted it, it stays
    // as the resolution left it.
    for (kinds) |kind| try s.call(.@"Git.ResolveFile", repo, .{ .path = kind.path, .choice = .undo });
    const again = try s.status(repo);
    try expectEqual(1, again.resolved.len);
    try expectEqualStrings("terminal.txt", again.resolved[0]);
    try expectEqual(kinds.len, again.conflicts.len);
    for (kinds) |kind| {
        const c = for (again.conflicts) |c| {
            if (std.mem.eql(u8, c.path, kind.path)) break c;
        } else return error.TestNotConflicted;
        try expectEqual(.{ kind.head, kind.incoming }, .{ c.head, c.incoming });
    }
    try expect(std.mem.find(u8, try s.read("work/added.txt"), "<<<<<<<") != null);
    try expect(std.mem.find(u8, try s.read("work/both.txt"), "<<<<<<<") != null);
    try expect(!try s.exists("work/ours gone.txt"));
    try expect(!try s.exists("work/theirs gone.txt"));
    // The file resolved in the terminal too.
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "terminal.txt", .choice = .undo });
    const all_again = try s.status(repo);
    try expectEqual(5, all_again.conflicts.len);
    try expectEqual(0, all_again.resolved.len);
    // A file git holds no conflict of has none to make again.
    _ = try s.expectFailure(.@"Git.ResolveFile", repo, .{ .path = "missing.txt", .choice = .undo });

    // Given up, nothing waits, and no file is named resolved.
    try s.call(.@"Git.Abort", repo, {});
    const aborted = try s.status(repo);
    try expectEqual(null, aborted.operation);
    try expectEqual(0, aborted.resolved.len);
}

test "a stash pop that conflicts leaves conflicts and drops the stash; they are resolved, not aborted" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    try s.write("work/a.txt", "stashed\n");
    try s.write("work/b.txt", "b, stashed\n");
    _ = try s.git("work", &marked_stash_push);
    const stashed = try revParse(s, "work", "refs/stash");
    try s.commitFile("work", "a.txt", "committed\n", "Change a");
    // A change of a file the stash doesn't touch, which was never added.
    try s.write("work/c.txt", "c, edited\n");

    // git keeps nothing of the pop: the conflicts are left, and the stash is dropped, as GitHub
    // Desktop drops it.
    _ = try s.expectFailure(.@"Git.StashPop", repo, {});
    const popped = try s.status(repo);
    try expectEqual(.conflictsLeft, popped.operation.?);
    try expectEqual(1, popped.conflicts.len);
    try expectEqualStrings("a.txt", popped.conflicts[0].path);
    try expect(!popped.stash);
    try expectEqual(0, try stashCount(s, "work"));
    try expectChanges(&.{
        .{ .path = "b.txt", .kind = .modified },
        .{ .path = "c.txt", .kind = .modified },
        .{ .path = "a.txt", .kind = .modified },
    }, popped.changes);
    // There is nothing to continue, and nothing to abort (ADR 0248): the conflicts stay.
    _ = try s.expectFailure(.@"Git.Continue", repo, {});
    _ = try s.expectFailure(.@"Git.Abort", repo, {});
    try expectEqual(.conflictsLeft, (try s.status(repo)).operation.?);
    try expectEqualStrings("b, stashed\n", try s.read("work/b.txt"));

    // Given up in a terminal, the files of the pop are those of the last commit again.
    _ = try s.git("work", &.{ "reset", "--quiet", "--merge" });
    const given_up = try s.status(repo);
    try expectEqual(null, given_up.operation);
    try expectChanges(&.{.{ .path = "c.txt", .kind = .modified }}, given_up.changes);

    // The stash's commit stored again, popped again, and resolved: once no file is conflicted,
    // nothing is left to do.
    _ = try s.git("work", &.{ "stash", "store", "-m", "!!GitHub_Desktop<main>", stashed });
    _ = try s.expectFailure(.@"Git.StashPop", repo, {});
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
    const resolved = try s.status(repo);
    try expectEqual(null, resolved.operation);
    try expectEqual(0, resolved.conflicts.len);
    // The last file of the pop resolved: nothing waits, and no file is named resolved.
    try expectEqual(0, resolved.resolved.len);
    try expect(!resolved.stash);
    try expectEqualStrings("stashed\n", try s.read("work/a.txt"));
    // Undoing the choice makes the conflict again, from what git keeps of it.
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .undo });
    try expectEqual(.conflictsLeft, (try s.status(repo)).operation.?);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .head });
    try expectEqualStrings("committed\n", try s.read("work/a.txt"));
    try expectEqual(null, (try s.status(repo)).operation);
    _ = try s.expectFailure(.@"Git.Abort", repo, {});
}

// ---- reads beside a write ----

/// Makes the index's record of the file `file` of the repository `name` stale: the file is made
/// again with what it held, so git would refresh the index, and write it, on its next read.
fn makeStale(s: *Sandbox, name: []const u8, file: []const u8) !void {
    const sub = try std.fs.path.join(s.arena(), &.{ name, file });
    const data = try s.read(sub);
    try s.remove(sub);
    try s.write(sub, data);
}

test "a read writes no index, though git would refresh it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    try makeStale(s, "work", "a.txt");
    const index = try s.read("work/.git/index");
    try expectEqual(0, (try s.status(repo)).changes.len);
    _ = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "a.txt" } }));
    try expectEqualSlices(u8, index, try s.read("work/.git/index"));
    // The index was stale: refreshing it writes it.
    _ = try s.git("work", &.{ "update-index", "--refresh" });
    try expect(!std.mem.eql(u8, index, try s.read("work/.git/index")));
}

test "the reads succeed while a command holds the lock of the index, and leave the index and the lock alone" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n", "First");
    try s.commitFile("work", "b.txt", "b\n", "Second");
    try s.write("work/a.txt", "1\ntwo\n3\n");
    try s.write("work/new.txt", "new\n");
    try makeStale(s, "work", "b.txt");
    // A branch without a commit, with a file in its index changed since: its diff is the working
    // tree's against nothing.
    const fresh = try s.init("fresh");
    try s.write("fresh/c.txt", "c\n");
    _ = try s.git("fresh", &.{ "add", "--", "c.txt" });
    try s.write("fresh/c.txt", "c\nd\n");

    // A command that changes the index holds its lock while it runs, as a commit beside the reads.
    const locked = "held by a command\n";
    for ([_][]const u8{ "work", "fresh" }) |name| {
        try s.write(try std.fs.path.join(s.arena(), &.{ name, ".git/index.lock" }), locked);
    }
    const index = try s.read("work/.git/index");
    const fresh_index = try s.read("fresh/.git/index");

    const status = try s.status(repo);
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "new.txt", .kind = .untracked },
    }, status.changes);
    const working: t.DiffOf = .{ .working = .{ .path = "a.txt" } };
    const plain = try s.call(.@"Git.Diff", repo, plainDiff(working));
    try expectEqual(1, plain.hunks.len);
    const whole = try s.call(.@"Git.Diff", repo, wholeDiff(working));
    try expectEqual(1, whole.hunks.len);
    const shown = [_]t.LineSpan{.{ .from = 1, .to = 3 }};
    _ = try s.call(.@"Git.Diff", repo, expandedDiff(working, &shown));
    const untracked = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "new.txt" } }));
    try expectEqual(1, untracked.hunks.len);
    const head = try revParse(s, "work", "HEAD");
    const page = try s.call(.@"Git.Log", repo, .{ .from = head, .offset = 0, .limit = 50 });
    try expectEqual(2, page.commits.len);

    const fresh_status = try s.status(fresh);
    try expectChanges(&.{.{ .path = "c.txt", .kind = .added }}, fresh_status.changes);
    const staged = try s.call(.@"Git.Diff", fresh, plainDiff(.{ .working = .{ .path = "c.txt" } }));
    try expectEqual(1, staged.hunks.len);
    try expectEqual(2, staged.hunks[0].lines.len);

    try expectEqualSlices(u8, index, try s.read("work/.git/index"));
    try expectEqualSlices(u8, fresh_index, try s.read("fresh/.git/index"));
    try expectEqualStrings(locked, try s.read("work/.git/index.lock"));
    try expectEqualStrings(locked, try s.read("fresh/.git/index.lock"));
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
        .{ "GIT_SEQUENCE_EDITOR", "true" },
        .{ "GIT_MERGE_AUTOEDIT", "no" },
        .{ "GIT_OPTIONAL_LOCKS", "0" },
        // The config every command runs with, over the person's.
        .{ "GIT_CONFIG_COUNT", "4" },
        .{ "GIT_CONFIG_KEY_0", "diff.suppressBlankEmpty" },
        .{ "GIT_CONFIG_VALUE_0", "false" },
        .{ "GIT_CONFIG_KEY_1", "log.showRoot" },
        .{ "GIT_CONFIG_VALUE_1", "true" },
        .{ "GIT_CONFIG_KEY_2", "log.showSignature" },
        .{ "GIT_CONFIG_VALUE_2", "false" },
        .{ "GIT_CONFIG_KEY_3", "i18n.logOutputEncoding" },
        .{ "GIT_CONFIG_VALUE_3", "UTF-8" },
        // What the settings of the sandbox name.
        .{ "PATH", s.git_environment.searchPath.? },
        .{ "HOME", try s.path("home") },
        .{ "XDG_CONFIG_HOME", try s.path("home/.config") },
        .{ "GIT_CONFIG_NOSYSTEM", "1" },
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

test "git reads no system config with the settings of the sandbox, only the config in its folder" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    try s.write("system.gitconfig", "[credential]\n\thelper = from-the-system\n");

    // A system config git is pointed at is read when the variable of `noSystemConfig` is not set…
    var with_system = try s.harness_env.clone(s.gpa);
    defer with_system.deinit();
    _ = with_system.swapRemove("GIT_CONFIG_NOSYSTEM");
    try with_system.put("GIT_CONFIG_SYSTEM", try s.path("system.gitconfig"));
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = s.root,
        .env = &with_system,
    };
    const read = try run.out(&.{ "config", "--list" });
    try expect(std.mem.find(u8, read, "credential.helper=from-the-system") != null);

    // …and not when it is, as the sandbox sets it.
    try with_system.put("GIT_CONFIG_NOSYSTEM", s.git_environment.noSystemConfig.?);
    const skipped = try run.out(&.{ "config", "--list" });
    try expectEqual(null, std.mem.find(u8, skipped, "credential.helper"));

    // Whatever git the machine has, such as Apple's with `credential.helper=osxkeychain` in a
    // config beside it, the executors' git reads only the global config of the sandbox, and the
    // config GitDesk hands every command.
    const origins = try s.git(".", &.{ "config", "--list", "--show-origin" });
    var lines = std.mem.tokenizeScalar(u8, origins, '\n');
    const global = try std.mem.concat(s.arena(), u8, &.{ "file:", try s.path(sandbox.global_config), "\t" });
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, global) and !std.mem.startsWith(u8, line, "command line:\t")) {
            std.debug.print("git read a config from outside the sandbox: {s}\n", .{line});
            return error.ConfigOutsideTheSandbox;
        }
    }
    try expectEqual(null, std.mem.find(u8, origins, "credential.helper"));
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
    // Git is looked for first: in a folder that is missing too, it is git that is.
    var elsewhere = run.in(try s.path("gone"));
    try std.testing.expectError(error.GitNotFound, elsewhere.out(&.{"--version"}));
    // A folder that is missing, where git is there, is not git that is.
    var present: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = s.root,
    };
    var gone = present.in(try s.path("gone"));
    try std.testing.expectError(error.GitFailed, gone.out(&.{"--version"}));
    try expect(std.mem.find(u8, gone.cause, "doesn't exist") != null);

    // An executor fails as `Git.Missing`, with the same cause (ADR 0165).
    const repo = try s.init("work");
    s.executors.destroy();
    var options = s.options();
    options.git = try s.path("nowhere/git");
    s.executors = try sandbox.exec.Executors.create(s.gpa, s.io, options);
    const cause = try s.expectError(.@"Git.Status", .@"Git.Missing", null, .{ .worktree = repo, .repository = repo });
    try expect(std.mem.find(u8, cause, "nowhere") != null);
}

// ---- the stash and tags ----

/// How many stashes the repository `name` has.
fn stashCount(s: *Sandbox, name: []const u8) !usize {
    return std.mem.count(u8, try s.git(name, &.{ "stash", "list" }), "\n");
}

/// The tags of the repository `name`, one a line, sorted by name.
fn tagList(s: *Sandbox, name: []const u8) ![]const u8 {
    return s.git(name, &.{ "tag", "--list" });
}

test "stashing puts every change away, untracked files too, and restoring or dropping it ends it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", ".gitignore", "*.log\n", "Ignore logs");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.write("work/a.txt", "a, changed\n");
    try s.write("work/b.txt", "b, added\n");
    _ = try s.git("work", &.{ "add", "b.txt" });
    try s.write("work/new.txt", "new\n");
    try s.write("work/build.log", "ignored\n");

    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    const stashed = try s.status(repo);
    try expect(stashed.stash);
    try expectEqual(0, stashed.changes.len);
    try expectEqualStrings("a\n", try s.read("work/a.txt"));
    try expect(!try s.exists("work/new.txt"));
    // An ignored file is no change, and stays.
    try expect(try s.exists("work/build.log"));

    // Restored, the untracked file comes back with the rest.
    try s.call(.@"Git.StashPop", repo, {});
    const restored = try s.status(repo);
    try expect(!restored.stash);
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "b.txt", .kind = .modified },
        .{ .path = "new.txt", .kind = .untracked },
    }, restored.changes);

    // Without a change, stashing makes no stash, and says so (ADR 0218).
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try expect(!(try s.call(.@"Git.StashPush", repo, {})).stashed);
    try expectEqual(1, try stashCount(s, "work"));

    // Dropped, the changes are gone; once there is no stash, a drop drops nothing, as GitHub
    // Desktop's does where no stash matches the one shown.
    try s.call(.@"Git.StashDrop", repo, {});
    const dropped = try s.status(repo);
    try expect(!dropped.stash);
    try expectEqual(0, dropped.changes.len);
    try expectEqualStrings("b\n", try s.read("work/b.txt"));
    try s.call(.@"Git.StashDrop", repo, {});
    try expectEqual(0, try stashCount(s, "work"));
    // Nor does one on a detached HEAD, which has no stash, whatever stash a branch has.
    try s.write("work/a.txt", "a, kept\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    _ = try s.git("work", &.{ "switch", "--quiet", "--detach" });
    try s.call(.@"Git.StashDrop", repo, {});
    try expectEqual(1, try stashCount(s, "work"));
}

test "a stash of one file leaves the others, and one file of a stash is brought back with the stash kept" {
    // docs/decisions.md: Tower's "Stash <file>" and a change of a stash applied alone.
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.write("work/a.txt", "a, changed\n");
    try s.write("work/b.txt", "b, added\n");
    _ = try s.git("work", &.{ "add", "b.txt" });
    try s.write("work/new [1].txt", "new\n");
    try s.write("work/other.txt", "other\n");

    // One tracked file, then one git doesn't track, named as it is: the others stay, b.txt in the
    // index too, and the second stash takes the place of the first, as the branch has one.
    try expect((try s.call(.@"Git.StashFiles", repo, .{ .paths = &.{"a.txt"} })).stashed);
    try expectEqualStrings("a\n", try s.read("work/a.txt"));
    try expect((try s.call(.@"Git.StashFiles", repo, .{ .paths = &.{"new [1].txt"} })).stashed);
    try expectEqual(1, try stashCount(s, "work"));
    const stashed = try s.status(repo);
    try expect(stashed.stash);
    try expect(!try s.exists("work/new [1].txt"));
    try expectFiles(&.{.{ .path = "new [1].txt", .kind = .new }}, stashed.stashFiles);
    try expectChanges(&.{
        .{ .path = "b.txt", .kind = .modified },
        .{ .path = "other.txt", .kind = .untracked },
    }, stashed.changes);
    try expectEqualStrings("b.txt\n", try s.git("work", &.{ "diff", "--cached", "--name-only" }));

    // The file git didn't track comes back, and the stash stays; again, the file is in the way.
    try s.call(.@"Git.StashRestoreFile", repo, .{ .path = "new [1].txt" });
    try expectEqualStrings("new\n", try s.read("work/new [1].txt"));
    try expectEqual(1, try stashCount(s, "work"));
    const twice = try s.expectFailure(.@"Git.StashRestoreFile", repo, .{ .path = "new [1].txt" });
    try expect(std.mem.indexOf(u8, twice, "already exists in working directory") != null);
    try expectEqualStrings("new\n", try s.read("work/new [1].txt"));

    // A tracked file of the stash comes back over the file as the commit has it, and is refused
    // where the working tree changed the line the stash changes, which stays as it was.
    _ = try s.git("work", &.{ "clean", "--quiet", "--force", "--", "new [1].txt" });
    try s.write("work/a.txt", "a, changed\n");
    try expect((try s.call(.@"Git.StashFiles", repo, .{ .paths = &.{"a.txt"} })).stashed);
    try s.write("work/a.txt", "a, mine\n");
    const changed = try s.expectFailure(.@"Git.StashRestoreFile", repo, .{ .path = "a.txt" });
    try expect(std.mem.indexOf(u8, changed, "patch does not apply") != null);
    try expectEqualStrings("a, mine\n", try s.read("work/a.txt"));
    _ = try s.git("work", &.{ "checkout", "--", "a.txt" });
    try s.call(.@"Git.StashRestoreFile", repo, .{ .path = "a.txt" });
    try expectEqualStrings("a, changed\n", try s.read("work/a.txt"));
    try expectEqual(1, try stashCount(s, "work"));
    // A file the stash doesn't hold is refused.
    _ = try s.expectFailure(.@"Git.StashRestoreFile", repo, .{ .path = "b.txt" });

    // A file git knows with no change makes no stash.
    _ = try s.git("work", &.{ "checkout", "--", "a.txt" });
    try expect(!(try s.call(.@"Git.StashFiles", repo, .{ .paths = &.{"a.txt"} })).stashed);
    try expectEqual(1, try stashCount(s, "work"));
}

test "a stash of some files leaves the others" {
    // docs/decisions.md: Stash Checked Files, as Tower stashes the files selected.
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "c*.txt", "c\n", "Add c");
    try s.commitFile("work", "gone.txt", "gone\n", "Add gone");
    // A file changed, one changed and added, one whose name is a pattern, one deleted, and two git
    // doesn't track, one of them in a folder; and two left, one added, one git doesn't track.
    try s.write("work/a.txt", "a, changed\n");
    try s.write("work/b.txt", "b, added\n");
    _ = try s.git("work", &.{ "add", "b.txt" });
    try s.write("work/c*.txt", "c, changed\n");
    try s.write("work/ca.txt", "ca\n");
    _ = try s.git("work", &.{ "rm", "--quiet", "gone.txt" });
    try s.write("work/new [1].txt", "new\n");
    try s.write("work/dir/deep.txt", "deep\n");
    try s.write("work/left.txt", "left\n");
    _ = try s.git("work", &.{ "add", "left.txt" });
    try s.write("work/other.txt", "other\n");

    const some: []const []const u8 = &.{ "a.txt", "b.txt", "c*.txt", "gone.txt", "new [1].txt", "dir/deep.txt" };
    try expect((try s.call(.@"Git.StashFiles", repo, .{ .paths = some })).stashed);
    try expectEqual(1, try stashCount(s, "work"));
    try expectEqualStrings("a\n", try s.read("work/a.txt"));
    try expectEqualStrings("b\n", try s.read("work/b.txt"));
    try expectEqualStrings("c\n", try s.read("work/c*.txt"));
    try expectEqualStrings("gone\n", try s.read("work/gone.txt"));
    try expect(!try s.exists("work/new [1].txt"));
    try expect(!try s.exists("work/dir/deep.txt"));
    // The pattern's name took no other file along.
    try expectEqualStrings("ca\n", try s.read("work/ca.txt"));
    const stashed = try s.status(repo);
    try expect(stashed.stash);
    try expectChanges(&.{
        .{ .path = "left.txt", .kind = .added },
        .{ .path = "ca.txt", .kind = .untracked },
        .{ .path = "other.txt", .kind = .untracked },
    }, stashed.changes);
    // The index holds what it held of the files left, and nothing of those stashed.
    try expectEqualStrings("left.txt\n", try s.git("work", &.{ "diff", "--cached", "--name-only" }));

    // The stash's index holds b.txt as the index did; gone.txt, which the index had deleted, is
    // deleted in the working tree alone. Popped, every file stashed comes back.
    try expectEqualStrings("b.txt\n", try s.git("work", &.{ "diff", "--name-only", "stash@{0}^1", "stash@{0}^2" }));
    _ = try s.git("work", &.{ "stash", "pop", "--quiet" });
    try expectEqualStrings("a, changed\n", try s.read("work/a.txt"));
    try expectEqualStrings("c, changed\n", try s.read("work/c*.txt"));
    try expect(!try s.exists("work/gone.txt"));
    try expectEqualStrings("new\n", try s.read("work/new [1].txt"));
    try expectEqualStrings("deep\n", try s.read("work/dir/deep.txt"));
    try expectEqualStrings("b, added\n", try s.read("work/b.txt"));
}

/// Waits, some ten seconds at most, until the tool of the test noted `line`: a diff tool starts
/// beside the call, which ends first.
fn toolNoted(s: *Sandbox, line: []const u8) !void {
    for (0..1000) |_| {
        const noted = s.read("code.log") catch "";
        if (std.mem.find(u8, noted, line) != null) return;
        try s.io.sleep(.fromMilliseconds(10), .awake);
    }
    std.debug.print("the tool noted: {s}\n", .{s.read("code.log") catch ""});
    return error.TestToolNotedNothing;
}

test "a diff tool is handed the change and a merge tool the conflict" {
    // docs/decisions.md: Tower's diff and merge tools, which git starts.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    // A Visual Studio Code of the test's own, first on the search path: it notes the files it
    // compares, and as a merge tool saves the file merged, unless the file `keep` is there. It
    // saves a second after it starts: git's `test "$MERGED" -nt "$BACKUP"` compares whole seconds
    // in macOS's sh, and takes a file saved in the second of its backup for one left unsaved.
    const log = try s.path("code.log");
    const keep = try s.path("keep");
    try s.writeScript("bin/code", try s.arena().print(
        \\if [ "$2" = --diff ]; then echo "diff [$(cat "$3")] [$(cat "$4")]" >> '{s}'; fi
        \\if [ "$2" = --merge ]; then
        \\    echo "merge $6" >> '{s}'
        \\    [ -f '{s}' ] || {{ sleep 1; echo merged > "$6"; }}
        \\fi
    , .{ log, log, keep }));
    const search = s.git_environment.searchPath.?;
    s.git_environment.searchPath = try s.arena().print("{s}:{s}", .{ try s.path("bin"), search });
    try s.restart();
    const tools = try s.call(.@"Git.CompareTools", null, {});
    const vscode = for (tools.diffTools) |tool| {
        if (std.mem.eql(u8, tool.id, "vscode")) break tool;
    } else return error.TestVscodeNotListed;
    try expectEqualStrings("Visual Studio Code", vscode.name);
    try expectEqual(tools.diffTools.len, tools.mergeTools.len);

    const code: t.CompareTool = .{ .known = "vscode" };
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "one\n", "Add a");
    try s.commitFile("work", "same.txt", "same\n", "Add same");
    try s.write("work/a.txt", "two\n");
    try s.write("work/new file.txt", "new\n");
    // A change against the last commit, and a file git doesn't track against nothing.
    try s.call(.@"Git.DiffTool", repo, .{ .tool = code, .of = .{ .working = .{ .path = "a.txt" } } });
    try toolNoted(s, "diff [one] [two]");
    try s.call(.@"Git.DiffTool", repo, .{ .tool = code, .of = .{ .working = .{ .path = "new file.txt" } } });
    try toolNoted(s, "diff [] [new]");
    // A file of no change opens nothing.
    const same = try s.expectFailure(.@"Git.DiffTool", repo, .{
        .tool = code,
        .of = .{ .working = .{ .path = "same.txt" } },
    });
    try expectEqualStrings("same.txt has no change to compare", same);
    // The file of the commits selected, from before the oldest to the newest.
    try s.commitFile("work", "a.txt", "two\n", "Change a");
    const older = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "a.txt", "three\n", "Change a again");
    const newer = try revParse(s, "work", "HEAD");
    try s.call(.@"Git.DiffTool", repo, .{
        .tool = code,
        .of = .{ .commit = .{ .shas = &.{ newer, older }, .path = "a.txt" } },
    });
    try toolNoted(s, "diff [one] [three]");
    // A tool GitDesk doesn't know is refused.
    const unknown = try s.expectFailure(.@"Git.DiffTool", repo, .{
        .tool = .{ .known = "ghost" },
        .of = .{ .working = .{ .path = "new file.txt" } },
    });
    try expectEqualStrings("GitDesk knows no tool ghost", unknown);

    // A conflict merged in the tool: git adds the file it saved, and leaves nothing beside it.
    _ = try s.git("work", &.{ "branch", "topic" });
    try commitOn(s, "work", "topic", "m.txt", "theirs\n", "Add m on topic");
    try s.commitFile("work", "m.txt", "ours\n", "Add m on main");
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    try s.call(.@"Git.MergeTool", repo, .{ .tool = code, .path = "m.txt" });
    try toolNoted(s, "merge m.txt");
    try expectEqualStrings("merged\n", try s.read("work/m.txt"));
    const merged = try s.status(repo);
    try expectEqual(0, merged.conflicts.len);
    try expectChanges(&.{
        .{ .path = "m.txt", .kind = .modified },
        .{ .path = "new file.txt", .kind = .untracked },
    }, merged.changes);
    // Closed with the file unsaved: git leaves it conflicted, as it was, and the call succeeds.
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "m.txt", .choice = .undo });
    const marked = try s.read("work/m.txt");
    try s.write("keep", "");
    try s.call(.@"Git.MergeTool", repo, .{ .tool = code, .path = "m.txt" });
    try expectEqual(1, (try s.status(repo)).conflicts.len);
    try expectEqualStrings(marked, try s.read("work/m.txt"));
    try s.call(.@"Git.Abort", repo, {});
    try expect(!try s.exists("work/m.txt.orig"));

    // A file a side deleted: git would ask on a terminal, and no tool opens.
    _ = try s.git("work", &.{ "switch", "--quiet", "--force-create", "topic" });
    _ = try s.git("work", &.{ "rm", "--quiet", "same.txt" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Delete same" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "same.txt", "changed\n", "Change same");
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    const deleted = try s.expectFailure(.@"Git.MergeTool", repo, .{ .tool = code, .path = "same.txt" });
    try expectEqualStrings("same.txt was deleted on one side, and has nothing to merge", deleted);
}

test "a diff tool and a merge tool the person added run their command as written, read by git alone" {
    // docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    // A program of the person's in a folder whose name has a space and a quote, which notes what it
    // is handed: the title it is given, then the files, or merges by writing the file to save.
    const log = try s.path("code.log");
    try s.writeScript("my 'tools/compare", try s.arena().print(
        \\if [ "$1" = merge ]; then echo "merge [$2] [$(cat "$3")]" >> '{s}'; echo merged > "$4"; exit 0; fi
        \\echo "diff [$2] [$(cat "$3")] [$(cat "$4")]" >> '{s}'
    , .{ log, log }));
    const program = try s.path("my 'tools/compare");
    // A word of sh for the program, its own quote written as '\''.
    var word: std.ArrayList(u8) = .empty;
    try word.append(s.arena(), '\'');
    for (program) |c| if (c == '\'') try word.appendSlice(s.arena(), "'\\''") else try word.append(s.arena(), c);
    try word.append(s.arena(), '\'');
    const diff_cmd = try s.arena().print("{s} --title \"it's \\\"theirs\\\" & mine\" \"$LOCAL\" \"$REMOTE\"", .{
        word.items,
    });
    const tool: t.CompareTool = .{ .custom = .{ .name = "My \"Compare\"; rm -rf ~", .cmd = diff_cmd } };

    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "one\n", "Add a");
    try s.write("work/a.txt", "two\n");
    // The command as written, its quotes and `$LOCAL` read by the shell git starts it in.
    try s.call(.@"Git.DiffTool", repo, .{ .tool = tool, .of = .{ .working = .{ .path = "a.txt" } } });
    try toolNoted(s, "diff [it's \"theirs\" & mine] [one] [two]");

    // A conflict merged by the person's command, whose exit code says it succeeded.
    _ = try s.git("work", &.{ "commit", "--quiet", "--all", "-m", "Change a" });
    _ = try s.git("work", &.{ "branch", "topic" });
    try commitOn(s, "work", "topic", "m.txt", "theirs\n", "Add m on topic");
    try s.commitFile("work", "m.txt", "ours\n", "Add m on main");
    _ = try s.expectFailure(.@"Git.Merge", repo, .{ .branch = "topic", .strategy = .merge });
    const merge_cmd = try s.arena().print("{s} merge \"$BASE\" \"$LOCAL\" \"$MERGED\"", .{word.items});
    try s.call(.@"Git.MergeTool", repo, .{
        .tool = .{ .custom = .{ .name = "Mine", .cmd = merge_cmd, .trustsExitCode = true } },
        .path = "m.txt",
    });
    try toolNoted(s, "merge [");
    try expectEqualStrings("merged\n", try s.read("work/m.txt"));
    try expectEqual(0, (try s.status(repo)).conflicts.len);

    // A command the shell can't run says so, whether its exit code counts or not, and leaves the
    // file conflicted.
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "m.txt", .choice = .undo });
    for ([_]bool{ false, true }) |trusts| {
        const missing = try s.expectFailure(.@"Git.MergeTool", repo, .{
            .tool = .{ .custom = .{ .name = "Gone", .cmd = "no-such-tool \"$MERGED\"", .trustsExitCode = trusts } },
            .path = "m.txt",
        });
        if (std.mem.find(u8, missing, "no-such-tool") == null) {
            std.debug.print("the failure said: {s}\n", .{missing});
            return error.TestShellNotQuoted;
        }
        try expectEqual(1, (try s.status(repo)).conflicts.len);
    }
    // One that runs and leaves the file as it was, its exit code not counted, says nothing.
    try s.call(.@"Git.MergeTool", repo, .{
        .tool = .{ .custom = .{ .name = "Quiet", .cmd = "true" } },
        .path = "m.txt",
    });
    try expectEqual(1, (try s.status(repo)).conflicts.len);
}

test "the diff of an image holds its versions, in the changes, a commit and the stash" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    // The header of a PNG of 2 by 1 pixels, and of one of 3 by 4, which git takes as binary.
    const before = "\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x02\x00\x00\x00\x01\x08\x06\x00\x00\x00";
    const after = "\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x03\x00\x00\x00\x04\x08\x06\x00\x00\x00\x00";
    try s.commitFile("work", "art/logo.PNG", before, "Add the logo");
    try s.write("work/art/logo.PNG", after);
    try s.write("work/new.gif", "GIF89a\x05\x00\x06\x00\x00");
    try s.write("work/data.bin", "\x00\x01\x02\x00binary");

    // A change of the working tree: the last commit's blob, and the working tree's file.
    const changed = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "art/logo.PNG" } }));
    try expectEqual(.image, changed.content);
    try expectEqual(0, changed.hunks.len);
    const old = changed.oldImage.?;
    try expectEqual(.{ t.ImageFormat.png, before.len, t.Pixels{ .width = 2, .height = 1 } }, .{
        old.format, old.bytes, old.pixels.?,
    });
    var decoded: [64]u8 = undefined;
    const decoder = std.base64.standard.Decoder;
    const length = try decoder.calcSizeForSlice(old.base64);
    try decoder.decode(decoded[0..length], old.base64);
    try expectEqualStrings(before, decoded[0..length]);
    try expectEqual(t.Pixels{ .width = 3, .height = 4 }, changed.newImage.?.pixels.?);
    try expectEqual(after.len, changed.newImage.?.bytes);

    // A new image has no old version; a binary of no image's extension is a binary.
    const added = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "new.gif" } }));
    try expectEqual(.{ .image, null }, .{ added.content, added.oldImage });
    try expectEqual(t.Pixels{ .width = 5, .height = 6 }, added.newImage.?.pixels.?);
    const binary = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "data.bin" } }));
    try expectEqual(.{ .binary, null, null }, .{ binary.content, binary.oldImage, binary.newImage });

    // A deleted image has no new version.
    try s.remove("work/new.gif");
    try s.remove("work/data.bin");
    try s.remove("work/art/logo.PNG");
    const deleted = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "art/logo.PNG" } }));
    try expectEqual(.{ .image, null }, .{ deleted.content, deleted.newImage });
    try expectEqual(old.key, deleted.oldImage.?.key);

    // A commit: the blobs before and after it.
    try s.write("work/art/logo.PNG", after);
    _ = try s.git("work", &.{ "commit", "--quiet", "-am", "Change the logo" });
    const head = std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    const of_commit: t.DiffOf = .{ .commit = .{ .shas = &.{head}, .path = "art/logo.PNG" } };
    const committed = try s.call(.@"Git.Diff", repo, plainDiff(of_commit));
    try expectEqual(.image, committed.content);
    try expectEqual(old.key, committed.oldImage.?.key);
    try expectEqual(changed.newImage.?.key, committed.newImage.?.key);

    // The stash: the commit's blob, and the stashed one.
    try s.write("work/art/logo.PNG", before);
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    const stashed = try s.call(.@"Git.Diff", repo, plainDiff(.{ .stash = .{ .path = "art/logo.PNG" } }));
    try expectEqual(.image, stashed.content);
    try expectEqual(changed.newImage.?.key, stashed.oldImage.?.key);
    try expectEqual(old.key, stashed.newImage.?.key);
}

test "the diff of a file of the stash shows it changed, added to the index, or untracked" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/a.txt", "a, changed\n");
    try s.write("work/staged.txt", "staged\n");
    _ = try s.git("work", &.{ "add", "staged.txt" });
    try s.write("work/notes/new file.txt", "one\ntwo\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);

    const Expected = struct { path: []const u8, lines: []const t.DiffLineKind };
    const files = [_]Expected{
        .{ .path = "a.txt", .lines = &.{ .removed, .added } },
        .{ .path = "staged.txt", .lines = &.{.added} },
        .{ .path = "notes/new file.txt", .lines = &.{ .added, .added } },
    };
    for (files) |file| {
        const of: t.DiffOf = .{ .stash = .{ .path = file.path } };
        const diff = try s.call(.@"Git.Diff", repo, plainDiff(of));
        try expectEqual(.text, diff.content);
        try expectEqual(1, diff.hunks.len);
        try expectEqual(file.lines.len, diff.hunks[0].lines.len);
        for (file.lines, diff.hunks[0].lines) |kind, line| try expectEqual(kind, line.kind);
        const whole = try s.call(.@"Git.Diff", repo, wholeDiff(of));
        try expectEqual(1, whole.hunks.len);
    }
    const untracked = try s.call(.@"Git.Diff", repo, plainDiff(.{ .stash = .{ .path = "notes/new file.txt" } }));
    try expectEqualStrings("two", untracked.hunks[0].lines[1].text);

    // A stash without untracked files has no commit of them. The diff is of the branch's stash,
    // though one of the user's own lies above it (ADR 0247).
    try s.call(.@"Git.StashPop", repo, {});
    _ = try s.git("work", &marked_stash_push);
    try s.write("work/a.txt", "a, mine\n");
    _ = try s.git("work", &.{ "stash", "--quiet" });
    const modified = try s.call(.@"Git.Diff", repo, plainDiff(.{ .stash = .{ .path = "a.txt" } }));
    try expectEqual(1, modified.hunks.len);
    try expectEqualStrings("a, changed", modified.hunks[0].lines[1].text);
    const missing = try s.call(.@"Git.Diff", repo, plainDiff(.{ .stash = .{ .path = "notes/new file.txt" } }));
    try expectEqual(0, missing.hunks.len);
    // Without a stash of the branch, there is no diff of a file of it.
    try s.call(.@"Git.StashDrop", repo, {});
    const none = try s.expectFailure(.@"Git.Diff", repo, plainDiff(.{ .stash = .{ .path = "a.txt" } }));
    try expectEqualStrings("main has no stash", none);
}

/// The entries of git's stack of stashes in the repository `work`, newest first: each place, commit
/// and reflog message, a line each.
fn stashLines(s: *Sandbox) ![]const u8 {
    return s.git("work", &.{ "log", "-g", "--format=%gD%x09%H%x09%gs", "refs/stash", "--" });
}

test "git keeps the branch a stash names in its message, by place, and a commit stored again" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");

    // GitHub Desktop's marker: git puts `On <branch>: ` before the message it is given, and lists
    // two stashes of one branch one above the other.
    try s.write("work/a.txt", "first\n");
    _ = try s.git("work", &.{ "stash", "push", "--quiet", "--include-untracked", "-m", "!!GitHub_Desktop<main>" });
    try s.write("work/a.txt", "second\n");
    _ = try s.git("work", &.{ "stash", "push", "--quiet", "--include-untracked", "-m", "!!GitHub_Desktop<main>" });
    // Without a message, git names the commit it was made on; on a detached HEAD, no branch.
    try s.write("work/a.txt", "plain\n");
    _ = try s.git("work", &.{ "stash", "push", "--quiet" });
    _ = try s.git("work", &.{ "switch", "--quiet", "--detach" });
    try s.write("work/a.txt", "detached\n");
    _ = try s.git("work", &.{ "stash", "push", "--quiet", "-m", "x" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    var lines = std.mem.splitScalar(u8, try stashLines(s), '\n');
    const Entry = struct { place: []const u8, sha: []const u8, message: []const u8 };
    var entries: [4]Entry = undefined;
    for (&entries) |*entry| {
        var fields = std.mem.splitScalar(u8, lines.next().?, '\t');
        entry.* = .{ .place = fields.next().?, .sha = fields.next().?, .message = fields.next().? };
    }
    try expectEqualStrings("", lines.next().?);
    try expectEqualStrings("refs/stash@{0}", entries[0].place);
    try expectEqualStrings("On (no branch): x", entries[0].message);
    try expect(std.mem.startsWith(u8, entries[1].message, "WIP on main: "));
    try expectEqualStrings("refs/stash@{2}", entries[2].place);
    try expectEqualStrings("On main: !!GitHub_Desktop<main>", entries[2].message);
    try expectEqualStrings("On main: !!GitHub_Desktop<main>", entries[3].message);

    // A stash below the newest is popped and dropped by its place; by its commit, git refuses.
    try s.gitFails("work", &.{ "stash", "drop", "--quiet", entries[3].sha });
    try s.gitFails("work", &.{ "stash", "pop", "--quiet", entries[2].sha });
    _ = try s.git("work", &.{ "stash", "pop", "--quiet", "refs/stash@{2}" });
    try expectEqualStrings("second\n", try s.read("work/a.txt"));
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "a.txt" });
    _ = try s.git("work", &.{ "stash", "drop", "--quiet", "refs/stash@{2}" });
    try expectEqual(2, try stashCount(s, "work"));

    // A rename leaves the message as it was. The stash's commit made again with the tree and the
    // parents it has and a message of the new name, then stored, is the newest with that message.
    try s.write("work/a.txt", "renamed\n");
    _ = try s.git("work", &.{ "stash", "push", "--quiet", "--include-untracked", "-m", "!!GitHub_Desktop<main>" });
    _ = try s.git("work", &.{ "branch", "-m", "main", "trunk" });
    const top_args = [_][]const u8{ "log", "-g", "-1", "--format=%gs%x09%T%x09%P", "refs/stash" };
    const top = std.mem.trim(u8, try s.git("work", &top_args), "\n");
    var parts = std.mem.splitScalar(u8, top, '\t');
    try expectEqualStrings("On main: !!GitHub_Desktop<main>", parts.next().?);
    const tree = parts.next().?;
    // Its parents: the commit it was made on, the index, and the untracked files where it took some.
    var parents = std.mem.splitScalar(u8, parts.next().?, ' ');
    const moved = "On trunk: !!GitHub_Desktop<trunk>";
    var args: std.ArrayList([]const u8) = .empty;
    try args.append(s.arena(), "commit-tree");
    while (parents.next()) |parent| try args.appendSlice(s.arena(), &.{ "-p", parent });
    try args.appendSlice(s.arena(), &.{ "-m", moved, "--no-gpg-sign", tree });
    const made = std.mem.trim(u8, try s.git("work", args.items), "\n");
    _ = try s.git("work", &.{ "stash", "store", "-m", moved, made });
    _ = try s.git("work", &.{ "stash", "drop", "--quiet", "refs/stash@{1}" });
    const after = try stashLines(s);
    try expect(std.mem.startsWith(u8, after, "refs/stash@{0}\t"));
    try expect(std.mem.find(u8, after, "\t" ++ moved ++ "\n") != null);
    try expect(std.mem.find(u8, after, "<main>") == null);
    try expectEqual(3, try stashCount(s, "work"));
    // The stash made again pops as the one it was made from.
    _ = try s.git("work", &.{ "stash", "pop", "--quiet", "refs/stash@{0}" });
    try expectEqualStrings("renamed\n", try s.read("work/a.txt"));
}

test "git keeps a stash whose pop stops at a conflict, says so on stdout alone, and drops it by place" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    const pop = [_][]const u8{ "stash", "pop", "--quiet", "refs/stash@{0}" };
    const kept = "The stash entry is kept in case you need it again.\n";

    // Refused, as it would overwrite a change: the working tree is untouched, and git says why on
    // stderr. git before 2.56 exits with 1 here as at a conflict, and 2.56 with 128, keeping 1 for
    // a conflict (git's commit 786fc39046, "stash: reserve exit status 1 for conflicts"): what
    // tells the two apart in both is what git says on stderr.
    try s.write("work/a.txt", "stashed\n");
    _ = try s.git("work", &marked_stash_push);
    try s.write("work/a.txt", "edited\n");
    const refused = try s.gitOutput("work", &pop);
    try expect(refused.code != 0);
    try expect(std.mem.find(u8, refused.stderr, "would be overwritten by merge") != null);
    try expectEqualStrings(kept, refused.stdout);
    try expectEqualStrings("edited\n", try s.read("work/a.txt"));
    try expectEqual(1, try stashCount(s, "work"));
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "a.txt" });

    // An untracked file in the way: the tracked changes are applied, the untracked file is not, and
    // git says so on stderr.
    _ = try s.git("work", &.{ "stash", "drop", "--quiet", "refs/stash@{0}" });
    try s.write("work/b.txt", "b, stashed\n");
    try s.write("work/new.txt", "new\n");
    _ = try s.git("work", &(marked_stash_push ++ .{"--include-untracked"}));
    try s.write("work/new.txt", "in the way\n");
    const in_way = try s.gitOutput("work", &pop);
    try expect(in_way.code != 0);
    try expect(std.mem.find(u8, in_way.stderr, "could not restore untracked files from stash") != null);
    try expectEqualStrings("b, stashed\n", try s.read("work/b.txt"));
    try expectEqualStrings("in the way\n", try s.read("work/new.txt"));
    try expectEqual(1, try stashCount(s, "work"));
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "b.txt" });
    try s.remove("work/new.txt");
    _ = try s.git("work", &.{ "stash", "drop", "--quiet", "refs/stash@{0}" });

    // Applied with a conflict: git exits with 1, says nothing on stderr, leaves the conflict and
    // keeps the entry, which a drop by its place then takes off the stack, the conflict staying.
    try s.write("work/a.txt", "stashed\n");
    _ = try s.git("work", &marked_stash_push);
    try s.commitFile("work", "a.txt", "committed\n", "Change a");
    const conflicted = try s.gitOutput("work", &pop);
    try expectEqual(1, conflicted.code);
    try expectEqualStrings("", conflicted.stderr);
    try expectEqualStrings(kept, conflicted.stdout);
    try expectEqual(1, try stashCount(s, "work"));
    try expectEqualStrings("UU a.txt\n", try s.git("work", &.{ "status", "--porcelain" }));
    _ = try s.git("work", &.{ "stash", "drop", "--quiet", "refs/stash@{0}" });
    try expectEqual(0, try stashCount(s, "work"));
    try expectEqualStrings("UU a.txt\n", try s.git("work", &.{ "status", "--porcelain" }));
}

test "a branch has one stash, which a new one overwrites, and others' lie apart from it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });

    // A stash of main, made with GitHub Desktop's marker; a second one takes its place (ADR 0247).
    try s.write("work/a.txt", "first\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try expect(std.mem.find(u8, try stashLines(s), "\tOn main: !!GitHub_Desktop<main>\n") != null);
    try s.write("work/a.txt", "second\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try expectEqual(1, try stashCount(s, "work"));
    // Nothing to put away: no stash is made, and the branch's stays.
    try expect(!(try s.call(.@"Git.StashPush", repo, {})).stashed);
    try expectEqual(1, try stashCount(s, "work"));

    // topic has none; its own lies above main's, with one of the user's own above both.
    _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
    try expect(!(try s.status(repo)).stash);
    _ = try s.expectFailure(.@"Git.StashPop", repo, {});
    try s.write("work/a.txt", "topic\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try s.write("work/a.txt", "mine\n");
    _ = try s.git("work", &.{ "stash", "--quiet" });
    try expectEqual(3, try stashCount(s, "work"));
    try expectFiles(&.{.{ .path = "a.txt", .kind = .modified }}, (try s.status(repo)).stashFiles);

    // Back on main, its stash below the others is popped by its place; the others stay.
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try expect((try s.status(repo)).stash);
    try s.call(.@"Git.StashPop", repo, {});
    try expectEqualStrings("second\n", try s.read("work/a.txt"));
    try expect(!(try s.status(repo)).stash);
    try expectEqual(2, try stashCount(s, "work"));
    try s.call(.@"Git.StashDrop", repo, {});
    try expectEqual(2, try stashCount(s, "work"));

    // topic's is dropped by its place below the user's own, which stays.
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "a.txt" });
    _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
    try s.call(.@"Git.StashDrop", repo, {});
    try expect(!(try s.status(repo)).stash);
    try expectEqual(1, try stashCount(s, "work"));
    try expect(std.mem.find(u8, try stashLines(s), "WIP on topic") != null);
}

test "a renamed branch takes its stash along, and a deleted one leaves it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.write("work/a.txt", "on topic\n");
    try s.write("work/new.txt", "new\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try s.write("work/a.txt", "mine\n");
    _ = try s.git("work", &.{ "stash", "--quiet" });

    // Renamed, its stash names the new name, on top of the stack; the user's own is as it was.
    try s.call(.@"Git.BranchRename", repo, .{ .branch = "topic", .name = "feature" });
    const lines = try stashLines(s);
    try expect(std.mem.startsWith(u8, lines, "refs/stash@{0}\t"));
    var first = std.mem.splitScalar(u8, lines, '\n');
    try expect(std.mem.endsWith(u8, first.next().?, "\tOn feature: !!GitHub_Desktop<feature>"));
    try expect(std.mem.find(u8, lines, "<topic>") == null);
    try expectEqual(2, try stashCount(s, "work"));
    const renamed = try s.status(repo);
    try expect(renamed.stash);
    try expectFiles(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "new.txt", .kind = .new },
    }, renamed.stashFiles);
    try s.call(.@"Git.StashPop", repo, {});
    try expectEqualStrings("on topic\n", try s.read("work/a.txt"));
    try expectEqualStrings("new\n", try s.read("work/new.txt"));

    // A branch without a stash is renamed with none; one deleted leaves its stash on git's stack,
    // which a branch made later with its name has.
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.call(.@"Git.BranchRename", repo, .{ .branch = "main", .name = "trunk" });
    try expectEqual(2, try stashCount(s, "work"));
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "feature", .deleteRemote = false });
    try expectEqual(2, try stashCount(s, "work"));
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "feature" });
    try expect((try s.status(repo)).stash);
}

test "conflicted files can't be stashed, and the conflicts stay" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    try s.gitFails("work", &.{ "merge", "--quiet", "topic" });

    _ = try s.expectFailure(.@"Git.StashPush", repo, {});
    const after = try s.status(repo);
    try expect(!after.stash);
    try expectEqual(.merge, after.operation.?);
    try expectEqual(1, after.conflicts.len);
}

test "a commit is tagged with an annotated tag, and tags are deleted here only" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    const first = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "a.txt", "2\n", "Second");
    const second = try revParse(s, "work", "HEAD");

    try s.call(.@"Git.Tag", repo, .{ .name = "v1.0", .sha = first });
    try s.call(.@"Git.Tag", repo, .{ .name = "release/v2", .sha = second });
    const tagged = try s.status(repo);
    try expectEqual(1, tagged.commits[0].tags.len);
    try expectEqualStrings("release/v2", tagged.commits[0].tags[0]);
    try expectEqualStrings("v1.0", tagged.commits[1].tags[0]);
    try expectEqualStrings("tag\n", try s.git("work", &.{ "cat-file", "-t", "v1.0" }));
    try expectEqualStrings(first, try revParse(s, "work", "v1.0^{commit}"));

    // A name that is taken, one git doesn't allow, one that looks like an option and a commit that isn't there.
    const taken = try s.expectFailure(.@"Git.Tag", repo, .{ .name = "v1.0", .sha = second });
    try expect(std.mem.find(u8, taken, "already exists") != null);
    _ = try s.expectFailure(.@"Git.Tag", repo, .{ .name = "two..dots", .sha = second });
    _ = try s.expectFailure(.@"Git.Tag", repo, .{ .name = "--list", .sha = second });
    _ = try s.expectFailure(.@"Git.Tag", repo, .{ .name = "v3", .sha = "0000000000000000000000000000000000000000" });
    try expectEqualStrings("release/v2\nv1.0\n", try tagList(s, "work"));
    try expectEqualStrings(first, try revParse(s, "work", "v1.0^{commit}"));

    // Both tags of a commit go at once.
    _ = try s.git("work", &.{ "tag", "v2.0", second });
    try s.call(.@"Git.TagDelete", repo, .{ .tags = &.{ "release/v2", "v2.0" } });
    try expectEqualStrings("v1.0\n", try tagList(s, "work"));
    try expectEqual(0, (try s.status(repo)).commits[0].tags.len);

    // A tag that is not there fails, once the others are deleted; a name that looks like an option is a name.
    const missing = try s.expectFailure(.@"Git.TagDelete", repo, .{ .tags = &.{ "v1.0", "nowhere" } });
    try expect(std.mem.find(u8, missing, "not found") != null);
    try expectEqualStrings("", try tagList(s, "work"));
    _ = try s.expectFailure(.@"Git.TagDelete", repo, .{ .tags = &.{"--list"} });
}

test "export: a commit, a branch and a tag are written as git archive writes a ZIP of them" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    const first = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{ "tag", "v1.0" });
    _ = try s.git("work", &.{ "branch", "feature/x" });
    try s.commitFile("work", "b.txt", "2\n", "Second");
    const second = try revParse(s, "work", "HEAD");

    const cases = [_]struct { rev: []const u8, as: []const u8 }{
        .{ .rev = second, .as = second },
        .{ .rev = "refs/tags/v1.0", .as = first },
        .{ .rev = "refs/heads/feature/x", .as = first },
    };
    for (cases, 0..) |case, i| {
        const file = try s.path(try std.fmt.allocPrint(s.arena(), "export-{d}.zip", .{i}));
        try s.call(.@"Git.Archive", repo, .{ .rev = case.rev, .path = file });
        const zip = try s.git("work", &.{ "archive", "--format=zip", case.as });
        try expectEqualStrings(zip, try s.read(try std.fmt.allocPrint(s.arena(), "export-{d}.zip", .{i})));
    }

    // A ref that is not there, one that looks like an option, and a folder that is not there.
    const nowhere = try s.path("nowhere.zip");
    _ = try s.expectFailure(.@"Git.Archive", repo, .{ .rev = "refs/heads/gone", .path = nowhere });
    _ = try s.expectFailure(.@"Git.Archive", repo, .{ .rev = "--list", .path = nowhere });
    try expect(!try s.exists("nowhere.zip"));
    _ = try s.expectFailure(.@"Git.Archive", repo, .{ .rev = second, .path = try s.path("no/folder/a.zip") });
}

test "export: commits are saved as one patch, the oldest first, which git am applies, the first commit too" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    const first = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "a.txt", "2\n", "Second");
    const second = try revParse(s, "work", "HEAD");

    const file = try s.path("two.patch");
    try s.call(.@"Git.FormatPatch", repo, .{ .shas = &.{ first, second }, .path = file });
    const patch = try s.read("two.patch");
    const one = try s.git("work", &.{ "format-patch", "--stdout", "-1", first });
    const two = try s.git("work", &.{ "format-patch", "--stdout", "-1", second });
    try expectEqualStrings(try std.mem.concat(s.arena(), u8, &.{ one, two }), patch);

    _ = try s.init("other");
    _ = try s.git("other", &.{ "am", "--quiet", file });
    try expectEqualStrings("Second\nFirst\n", try s.git("other", &.{ "log", "--format=%s" }));
    try expectEqualStrings("2\n", try s.read("other/a.txt"));

    // A commit that is not there, and a folder that is not there.
    const gone = "0000000000000000000000000000000000000000";
    _ = try s.expectFailure(.@"Git.FormatPatch", repo, .{ .shas = &.{gone}, .path = try s.path("gone.patch") });
    const unwritten = try s.expectFailure(.@"Git.FormatPatch", repo, .{
        .shas = &.{second},
        .path = try s.path("no/folder/a.patch"),
    });
    try expect(std.mem.find(u8, unwritten, "can't be written") != null);
}

test "patch: the changes included are written as a patch, untracked files and lines too, the index left" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n", "First");
    try s.commitFile("work", "b.txt", "b\n", "Second");
    try s.commitFile("work", "e.txt", "e\n", "Third");
    _ = try s.git("", &.{ "clone", "--quiet", repo, "other" });
    // a.txt changed twice, of which the patch takes the first line alone; b.txt staged; c [1].txt
    // new, which git doesn't track.
    try s.write("work/a.txt", "one\n2\nthree\n");
    try s.write("work/b.txt", "B\n");
    _ = try s.git("work", &.{ "add", "b.txt" });
    try s.write("work/c [1].txt", "new\n");
    const status_before = try s.git("work", &.{ "status", "--porcelain" });
    const first_line: t.FilePatch = .{
        .path = "a.txt",
        .hunks = &.{.{
            .header = "",
            .oldStart = 1,
            .oldLines = 3,
            .newStart = 1,
            .newLines = 3,
            // The line of "three" is left out: it stays a line of context, as the last commit has it.
            .lines = &.{
                .{ .kind = .removed, .oldLine = 1, .text = "1" },
                .{ .kind = .added, .newLine = 1, .text = "one" },
                .{ .kind = .context, .oldLine = 2, .newLine = 2, .text = "2" },
                .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "3" },
            },
        }},
    };
    const file = try s.path("changes.patch");
    try s.call(.@"Git.ChangesPatch", repo, .{
        .paths = &.{ "b.txt", "c [1].txt" },
        .lines = &.{first_line},
        .path = file,
    });
    // The index and the working tree are as they were, and no file of the patch is left in the
    // git folder.
    try expectEqualStrings(status_before, try s.git("work", &.{ "status", "--porcelain" }));
    try expectEqualStrings("b.txt\n", try s.git("work", &.{ "diff", "--cached", "--name-only" }));
    try expect(!try s.exists("work/.git/GITDESK_PATCH_INDEX"));
    // The patch applies to the last commit, with what it took.
    _ = try s.git("other", &.{ "apply", file });
    try expectEqualStrings("one\n2\n3\n", try s.read("other/a.txt"));
    try expectEqualStrings("B\n", try s.read("other/b.txt"));
    try expectEqualStrings("new\n", try s.read("other/c [1].txt"));

    // A branch without a commit: the patch adds the file.
    const fresh = try s.init("fresh");
    try s.write("fresh/x.txt", "x\n");
    try s.call(.@"Git.ChangesPatch", fresh, .{ .paths = &.{"x.txt"}, .path = try s.path("fresh.patch") });
    try expect(std.mem.find(u8, try s.read("fresh.patch"), "new file mode") != null);

    // A file the last commit has as it is makes no patch, and a folder that is not there takes none.
    const none = try s.expectFailure(.@"Git.ChangesPatch", repo, .{
        .paths = &.{"e.txt"},
        .path = try s.path("e.patch"),
    });
    try expect(std.mem.find(u8, none, "no change") != null);
    try expect(!try s.exists("e.patch"));
    const unwritten = try s.expectFailure(.@"Git.ChangesPatch", repo, .{
        .paths = &.{"b.txt"},
        .path = try s.path("no/folder/b.patch"),
    });
    try expect(std.mem.find(u8, unwritten, "can't be written") != null);
}

test "patch: a patch is applied to the working tree, and commits as commits, whole or not at all" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n", "First");
    try s.commitFile("work", "b.txt", "b\n", "Second");
    _ = try s.git("", &.{ "clone", "--quiet", repo, "other" });
    try s.identify("other");
    const other = try s.path("other");

    // A patch of the working tree's changes, as git diff writes it, applies to the working tree
    // alone: no commit is made, and nothing is added to the index.
    try s.write("work/a.txt", "2\n");
    try s.write("diff.patch", try s.git("work", &.{"diff"}));
    try s.call(.@"Git.ApplyPatch", other, .{ .path = try s.path("diff.patch") });
    try expectEqualStrings("2\n", try s.read("other/a.txt"));
    try expectEqualStrings(" M a.txt\n", try s.git("other", &.{ "status", "--porcelain" }));
    // Again, it doesn't apply, in git's words; a patch of two files one of which doesn't apply
    // changes neither.
    const twice = try s.expectFailure(.@"Git.ApplyPatch", other, .{ .path = try s.path("diff.patch") });
    try expect(std.mem.find(u8, twice, "patch does not apply") != null);
    _ = try s.git("other", &.{ "checkout", "--", "a.txt" });
    try s.write("work/b.txt", "B\n");
    try s.write("both.patch", try s.git("work", &.{"diff"}));
    try s.write("other/b.txt", "changed here\n");
    _ = try s.expectFailure(.@"Git.ApplyPatch", other, .{ .path = try s.path("both.patch") });
    try expectEqualStrings("1\n", try s.read("other/a.txt"));
    _ = try s.git("other", &.{ "checkout", "--", "b.txt" });
    _ = try s.git("work", &.{ "checkout", "--", "." });

    // Commits as git format-patch writes them are applied as those commits.
    try s.commitFile("work", "a.txt", "2\n", "Third");
    try s.commitFile("work", "b.txt", "B\n", "Fourth");
    try s.write("two.patch", try s.git("work", &.{ "format-patch", "--stdout", "HEAD~2..HEAD" }));
    try s.call(.@"Git.ApplyPatch", other, .{ .path = try s.path("two.patch") });
    try expectEqualStrings("Fourth\nThird\nSecond\nFirst\n", try s.git("other", &.{ "log", "--format=%s" }));
    try expectEqualStrings("", try s.git("other", &.{ "status", "--porcelain" }));

    // One that stops at its second commit is given up: HEAD, the index and the working tree are as
    // they were, and no `git am` waits.
    _ = try s.git("other", &.{ "reset", "--quiet", "--hard", "HEAD~2" });
    try s.commitFile("other", "b.txt", "not B\n", "Other");
    const head = try s.revParse("other", "HEAD");
    const stopped = try s.expectFailure(.@"Git.ApplyPatch", other, .{ .path = try s.path("two.patch") });
    try expect(std.mem.find(u8, stopped, "b.txt") != null);
    try expectEqualStrings(head, try s.revParse("other", "HEAD"));
    try expectEqualStrings("1\n", try s.read("other/a.txt"));
    try expectEqualStrings("", try s.git("other", &.{ "status", "--porcelain" }));
    try expect(!try s.exists("other/.git/rebase-apply"));

    // A `git am` that waits is the person's: it is left as it is.
    _ = try s.gitOutput("other", &.{ "am", "--quiet", try s.path("two.patch") });
    try expect(try s.exists("other/.git/rebase-apply"));
    const waits = try s.expectFailure(.@"Git.ApplyPatch", other, .{ .path = try s.path("two.patch") });
    try expect(std.mem.find(u8, waits, "waits") != null);
    try expect(try s.exists("other/.git/rebase-apply"));
    _ = try s.git("other", &.{ "am", "--abort" });

    // A file that is not there.
    const missing = try s.expectFailure(.@"Git.ApplyPatch", other, .{ .path = try s.path("gone.patch") });
    try expect(std.mem.find(u8, missing, "can't be read") != null);
}

test "a branch whose upstream has another name pushes to it, by force too, as GitHub Desktop pushes" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    _ = try s.git("work", &.{ "switch", "--quiet", "--create", "feature", "--track", "origin/main" });
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.call(.@"Git.Push", repo, .{ .branch = "feature", .kind = .plain });
    try expectEqualStrings(try s.revParse("work", "feature"), try s.revParse("origin.git", "main"));
    try expect((try s.gitOutput("origin.git", &.{ "rev-parse", "--verify", "--quiet", "feature" })).code != 0);
    const merge = try s.git("work", &.{ "config", "branch.feature.merge" });
    try expectEqualStrings("refs/heads/main\n", merge);

    // Written again, it goes by force to the same branch.
    _ = try s.git("work", &.{ "commit", "--quiet", "--amend", "-m", "Add b again" });
    _ = try s.expectError(.@"Git.Push", .@"Git.PushRejected", repo, .{ .branch = "feature", .kind = .plain });
    try s.call(.@"Git.Push", repo, .{ .branch = "feature", .kind = .force });
    try expectEqualStrings(try s.revParse("work", "feature"), try s.revParse("origin.git", "main"));
}

test "a push a hook or a tag of the remote refuses fails as one of the remote, with git's words" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    try s.writeScript("origin.git/hooks/pre-receive", "echo 'no pushes here' >&2; exit 1");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    const declined = try s.expectError(.@"Git.Push", .@"Remote.Failed", repo, .{ .branch = "main", .kind = .plain });
    try expectSays(declined, "no pushes here");
    try expectSays(declined, "! [remote rejected] refs/heads/main -> refs/heads/main (pre-receive hook declined)");
    try s.remove("origin.git/hooks/pre-receive");

    // A tag the remote has on another commit: the branch goes, the tag doesn't.
    _ = try s.git("other", &.{ "tag", "v1" });
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "v1" });
    _ = try s.git("work", &.{ "tag", "--annotate", "--message=", "v1" });
    const exists = try s.expectError(.@"Git.Push", .@"Remote.Failed", repo, .{
        .branch = "main",
        .kind = .plain,
        .tags = &.{"v1"},
    });
    try expectSays(exists, "! [rejected] refs/tags/v1 -> refs/tags/v1 (already exists)");
    try expectEqualStrings(try s.revParse("work", "main"), try s.revParse("origin.git", "main"));
}

test "a branch named like a refspec that forces is pushed as itself, and publishes on any push" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    _ = try s.git("work", &.{ "switch", "--quiet", "--create", "+x" });
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.call(.@"Git.Push", repo, .{ .branch = "+x", .kind = .plain });
    try expectEqualStrings(try s.revParse("work", "+x"), try s.revParse("origin.git", "refs/heads/+x"));
    try expectEqualStrings("origin\n", try s.git("work", &.{ "config", "branch.+x.remote" }));
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    try s.call(.@"Git.Push", repo, .{ .branch = "+x", .kind = .plain });
    try expectEqualStrings(try s.revParse("work", "+x"), try s.revParse("origin.git", "refs/heads/+x"));
    // A branch without an upstream is published by a plain push too, as GitHub Desktop does.
    _ = try s.git("work", &.{ "switch", "--quiet", "--create", "plain" });
    try s.call(.@"Git.Push", repo, .{ .branch = "plain", .kind = .plain });
    try expectEqualStrings("refs/heads/plain\n", try s.git("work", &.{ "config", "branch.plain.merge" }));
}

test "a push takes a new tag along, and deleting it leaves the remote's" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "Add a" }});

    try s.call(.@"Git.Tag", repo, .{ .name = "v1.0", .sha = try revParse(s, "work", "HEAD") });
    try s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain });
    try expectEqualStrings("v1.0\n", try tagList(s, "origin.git"));

    try s.call(.@"Git.TagDelete", repo, .{ .tags = &.{"v1.0"} });
    try expectEqualStrings("", try tagList(s, "work"));
    try expectEqualStrings("v1.0\n", try tagList(s, "origin.git"));
}

test "a push names the tags that wait for it, whatever their kind and commit, and the status says which are gone" {
    // docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md, "Tried".
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "Add a" }});
    const origin = try s.path("origin.git");
    // An annotated and a lightweight tag of the tip, which the remote has, and a lightweight one
    // of a commit no branch that is pushed holds.
    _ = try s.git("work", &.{ "tag", "--annotate", "--message=", "annotated" });
    _ = try s.git("work", &.{ "tag", "light" });
    _ = try s.git("work", &.{ "switch", "--quiet", "--create", "aside" });
    try s.commitFile("work", "b.txt", "b\n", "Aside");
    _ = try s.git("work", &.{ "tag", "elsewhere" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });

    // `--follow-tags` takes the annotated tag of the branch, and not the lightweight ones.
    try s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain });
    try expectEqualStrings("annotated\n", try tagList(s, "origin.git"));
    // Named, a tag goes whatever its kind and its commit; one the remote has already is no change.
    const named: []const []const u8 = &.{ "annotated", "light", "elsewhere" };
    try s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain, .tags = named });
    try expectEqualStrings("annotated\nelsewhere\nlight\n", try tagList(s, "origin.git"));

    // The status says which of the tags asked about the repository lacks, and asks no remote: one
    // that is gone fails nothing.
    _ = try s.git("work", &.{ "tag", "--delete", "light" });
    _ = try s.git("work", &.{ "tag", "light/sub" });
    _ = try s.git("work", &.{ "remote", "set-url", "origin", try s.path("nowhere.git") });
    const read: t.StatusRead = .{ .worktree = repo, .repository = repo, .tags = &.{ "annotated", "light" } };
    const after = try s.call(.@"Git.Status", null, read);
    try expectEqual(1, after.goneTags.len);
    try expectEqualStrings("light", after.goneTags[0]);
    try expectEqual(0, after.unpushedTags);
    try expectEqual(0, (try s.status(repo)).goneTags.len);
    // A tag named that the repository lacks fails the push as one of the remote.
    _ = try s.git("work", &.{ "remote", "set-url", "origin", origin });
    const missing = try s.expectError(.@"Git.Push", .@"Remote.Failed", repo, .{
        .branch = "main",
        .kind = .plain,
        .tags = &.{"light"},
    });
    try expect(std.mem.find(u8, missing, "light") != null);
}

// ---- cloning, the remote's URL and worktrees ----

/// Clones with the job `job`, on the thread of a host.
fn cloneWith(s: *Sandbox, job: *sandbox.Host.TestJob(.@"Git.Clone")) !void {
    try s.runJob(.@"Git.Clone", job);
}

/// Whether the folder `sub` of the sandbox is there and empty.
fn isEmptyFolder(s: *Sandbox, sub: []const u8) !bool {
    var dir = try std.Io.Dir.cwd().openDir(s.io, try s.path(sub), .{ .iterate = true });
    defer dir.close(s.io);
    var entries = dir.iterate();
    return try entries.next(s.io) == null;
}

test "a clone makes its folder and the folders on the way, reports progress, and leaves nothing when it fails" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("origin");
    try s.commitFile("origin", "a.txt", "a\n", "Add a");
    try s.commitFile("origin", "b.txt", "b\n", "Add b");
    // A URL, so git talks to the other side as to a remote and reports its progress.
    const source = try s.arena().print("file://{s}", .{try s.path("origin")});

    const repo = try s.path("clones/deep/work");
    const clone = s.job(.@"Git.Clone", repo, .{ .source = source, .path = repo });
    try s.runJob(.@"Git.Clone", clone);
    try expectProgress(.@"Git.Clone", clone);
    const cloned = try s.status(repo);
    try expectEqualStrings("main", cloned.branch);
    try expect(cloned.remote);
    try expectEqual(.{ 0, 0, 2 }, .{ cloned.ahead, cloned.behind, cloned.totalCommits });
    try expectEqualStrings("b\n", try s.read("clones/deep/work/b.txt"));

    // A folder that holds something is not cloned into, and keeps what it holds.
    try s.write("full/keep.txt", "keep\n");
    const full = try s.path("full");
    const refused = try s.expectFailure(.@"Git.Clone", full, .{ .source = source, .path = full });
    try expect(std.mem.find(u8, refused, "already exists") != null);
    try expectEqualStrings("keep\n", try s.read("full/keep.txt"));
    // A source that isn't there leaves no folder, and fails as a remote that does (ADR 0165).
    const nowhere = try s.path("clones/nowhere");
    const missing: t.CloneRequest = .{ .source = try s.path("missing"), .path = nowhere };
    _ = try s.expectError(.@"Git.Clone", .@"Remote.Failed", nowhere, missing);
    try expect(!try s.exists("clones/nowhere"));
    // So does a folder that holds no repository, and git's words say so.
    try s.write("nota/keep.txt", "keep\n");
    const not_a_repository: t.CloneRequest = .{ .source = try s.path("nota"), .path = nowhere };
    const said = try s.expectError(.@"Git.Clone", .@"Remote.Failed", nowhere, not_a_repository);
    try expect(std.mem.find(u8, said, "does not exist") != null);
    try expect(!try s.exists("clones/nowhere"));
    _ = try s.expectFailure(.@"Git.Clone", null, .{ .source = source, .path = "relative/work" });

    // Cancelled before it starts, it runs no git command, and an empty folder stays empty.
    try std.Io.Dir.cwd().createDirPath(s.io, try s.path("empty"));
    const empty = try s.path("empty");
    const cancelled = s.job(.@"Git.Clone", empty, .{ .source = source, .path = empty });
    cancelled.cancel(try s.executor(.@"Git.Clone"));
    try std.testing.expectError(error.OpFailed, s.runJob(.@"Git.Clone", cancelled));
    try expectEqual(.Cancelled, s.failure.?.name);
    try expect(try isEmptyFolder(s, "empty"));
}

test "a clone that is cancelled while git runs is killed, and its folder deleted" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    // A remote that never answers: a command git talks to, which it is allowed to run here.
    try s.write(sandbox.global_config, "[init]\n\tdefaultBranch = main\n[protocol \"ext\"]\n\tallow = always\n");
    const repo = try s.path("work");
    // The remote's command says which process it is, and waits twenty seconds; `% ` is a space
    // of the command.
    const remote_pid = "remote-pid";
    const remote = try std.mem.replaceOwned(u8, s.arena(), try s.pidLine(remote_pid), " ", "% ");
    const source = try s.arena().print("ext::sh -c {s};% sleep% 20", .{remote});
    const job = s.job(.@"Git.Clone", repo, .{ .source = source, .path = repo });
    // The paths are made before the clone runs, which takes from the sandbox's arena on its own
    // thread.
    const said = try s.path(remote_pid);
    const made = try s.path("work/.git");
    var running = try s.io.concurrent(cloneWith, .{ s, job });
    // git talks to the remote once it made the folder.
    var waited: usize = 0;
    while (true) : (waited += 1) {
        if (std.Io.Dir.cwd().access(s.io, said, .{})) |_| break else |_| {}
        if (waited == 500) return error.CloneNeverStarted;
        try s.io.sleep(.fromMilliseconds(10), .awake);
    }
    try std.Io.Dir.cwd().access(s.io, made, .{});
    job.cancel(try s.executor(.@"Git.Clone"));
    try std.testing.expectError(error.OpFailed, running.await(s.io));
    try expectEqual(.Cancelled, s.failure.?.name);
    try expect(!try s.exists("work"));
    // The remote's command went with git.
    try s.expectGone(remote_pid);
}

test "the URL of origin is set, origin added where there is none, and nothing changes without a URL" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "remote", "add", "upstream", "https://example.com/upstream.git" });
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = "https://example.com/one.git" });
    try expectEqualStrings("https://example.com/one.git\n", try s.git("work", &.{ "remote", "get-url", "origin" }));
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = "https://example.com/two.git" });
    try expectEqualStrings("https://example.com/two.git\n", try s.git("work", &.{ "remote", "get-url", "origin" }));
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin" });
    try expectEqualStrings("https://example.com/two.git\n", try s.git("work", &.{ "remote", "get-url", "origin" }));
    try expectEqualStrings("origin\nupstream\n", try s.git("work", &.{"remote"}));
    // A URL that looks like an option is a URL.
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = "-x" });
    try expectEqualStrings("-x\n", try s.git("work", &.{ "remote", "get-url", "origin" }));
    try expect((try s.status(repo)).remote);
}

test "the repository settings read the URL of origin, .gitignore and the repository's own identity" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    var read = try s.call(.@"Git.RepositorySettings", repo, {});
    try expectEqual(null, read.remoteUrl);
    try expectEqualStrings("", read.ignored);
    try expectEqualStrings("Ada Lovelace", read.identity.?.name); // the sandbox sets the repository's own
    _ = try s.git("work", &.{ "remote", "add", "upstream", "https://example.com/upstream.git" });
    try expectEqual(null, (try s.call(.@"Git.RepositorySettings", repo, {})).remoteUrl); // no origin

    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = "https://example.com/one.git" });
    try s.call(.@"File.Write", repo, .{ .path = ".gitignore", .text = "*.log\n" });
    try s.call(.@"Git.SetLocalConfig", repo, .{ .identity = .{ .name = "Ada at work", .email = "ada@work.example" } });
    read = try s.call(.@"Git.RepositorySettings", repo, {});
    try expectEqualStrings("https://example.com/one.git", read.remoteUrl.?);
    try expectEqualStrings("*.log\n", read.ignored);
    try expectEqualStrings("Ada at work", read.identity.?.name);
    try expectEqualStrings("ada@work.example", read.identity.?.email);
    try s.write("work/build.log", "x\n");
    try expectChanges(&.{.{ .path = ".gitignore", .kind = .untracked }}, (try s.status(repo)).changes);

    // Unset, git's global config names the author again; unsetting twice is once.
    try s.call(.@"Git.SetLocalConfig", repo, .{});
    try s.call(.@"Git.SetLocalConfig", repo, .{});
    try expectEqual(null, (try s.call(.@"Git.RepositorySettings", repo, {})).identity);
    // origin is removed, and the other remote stays; removing it again fails.
    try s.call(.@"Git.RemoveRemote", repo, .{ .remote = "origin" });
    try expectEqualStrings("upstream\n", try s.git("work", &.{"remote"}));
    _ = try s.expectFailure(.@"Git.RemoveRemote", repo, .{ .remote = "origin" });
}

test "signing lists the keys of ~/.ssh, signs with the one the config names, and checks the signature" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    // A key of SSH, made in the sandbox's home, with no passphrase: no gpg is needed.
    try s.write("home/.ssh/config", "");
    const key_file = try s.path("home/.ssh/id_ed25519");
    const made = try std.process.run(s.arena(), s.io, .{
        .argv = &.{ "ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "ada@example.com", "-f", key_file },
    });
    if (!made.term.success()) return error.SkipZigTest;
    const public = try std.mem.concat(s.arena(), u8, &.{ key_file, ".pub" });
    const keys = (try s.call(.@"Git.SigningKeys", null, {})).keys;
    var listed: ?t.SigningKey = null;
    for (keys) |key| if (key.key.format == .ssh) {
        listed = key;
    };
    try expectEqualStrings(public, listed.?.key.id);
    try expectEqualStrings("ada@example.com", listed.?.name);
    try expectEqualStrings("~/.ssh/id_ed25519.pub", listed.?.detail);

    // Nothing signs, until git's global config says so.
    try expectEqual(t.Signing{}, (try s.call(.@"Git.Identity", null, {})).signing);
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .commitGpgSign, .value = "true" });
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .tagGpgSign, .value = "true" });
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .userSigningKey, .value = public });
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .gpgFormat, .value = "ssh" });
    const signing = (try s.call(.@"Git.Identity", null, {})).signing;
    try expect(signing.commits and signing.tags);
    try expectEqual(.ssh, signing.key.?.format);
    try expectEqualStrings(public, signing.key.?.id);

    // A commit is signed; git checks no SSH signature without a file of the allowed signers.
    try s.write("work/a.txt", "a\n");
    _ = try s.commit(repo, commitOf("Signed"), &.{"a.txt"});
    const head = std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    var signature = (try signatureIn(s, repo, head)).?;
    try expectEqual(.ssh, signature.format);
    try expectEqual(.unchecked, signature.check);
    // With one set that names the key, written from the home as the settings may have it, it
    // holds, by its principal and the key's fingerprint.
    const data = std.mem.trim(u8, try s.read("home/.ssh/id_ed25519.pub"), "\n");
    try s.write("home/.ssh/allowed_signers", try std.mem.concat(s.arena(), u8, &.{ "ada@example.com ", data, "\n" }));
    const allowed = "~/.ssh/allowed_signers";
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .gpgSshAllowedSignersFile, .value = allowed });
    try expectEqualStrings(allowed, (try s.call(.@"Git.Identity", null, {})).signing.allowedSigners.?);
    signature = (try signatureIn(s, repo, head)).?;
    try expectEqual(.good, signature.check);
    try expectEqualStrings("ada@example.com", signature.signer.?);
    try expect(std.mem.startsWith(u8, signature.key.?, "SHA256:"));
    // So is a tag.
    try s.call(.@"Git.Tag", repo, .{ .name = "v1", .sha = head });
    try expect(std.mem.find(u8, try s.git("work", &.{ "cat-file", "tag", "v1" }), "BEGIN SSH SIGNATURE") != null);

    // The repository's own config signs nothing: its commits are not signed.
    try expectEqual(null, (try s.call(.@"Git.RepositorySettings", repo, {})).signing);
    try s.call(.@"Git.SetLocalSigning", repo, .{ .signing = .{} });
    try expectEqual(t.Signing{}, (try s.call(.@"Git.RepositorySettings", repo, {})).signing.?);
    try s.write("work/b.txt", "b\n");
    _ = try s.commit(repo, commitOf("Not signed"), &.{"b.txt"});
    const unsigned = std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    try expectEqual(null, try signatureIn(s, repo, unsigned));
    // Its own file of the allowed signers is read back as it was written.
    try s.call(.@"Git.SetLocalSigning", repo, .{ .signing = .{ .allowedSigners = allowed } });
    try expectEqualStrings(allowed, (try s.call(.@"Git.RepositorySettings", repo, {})).signing.?.allowedSigners.?);
    try expectEqual(.good, (try signatureIn(s, repo, head)).?.check);
    // Unset, twice as once, git's global config signs again.
    try s.call(.@"Git.SetLocalSigning", repo, .{});
    try s.call(.@"Git.SetLocalSigning", repo, .{});
    try expectEqual(null, (try s.call(.@"Git.RepositorySettings", repo, {})).signing);

    // No key: git's global config names none, unset twice as once.
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .userSigningKey, .value = "" });
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .gpgFormat, .value = "" });
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .userSigningKey, .value = "" });
    try expectEqual(null, (try s.call(.@"Git.Identity", null, {})).signing.key);
    // No file of the allowed signers, unset twice as once: git checks no SSH signature.
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .gpgSshAllowedSignersFile, .value = "" });
    try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .gpgSshAllowedSignersFile, .value = "" });
    try expectEqual(null, (try s.call(.@"Git.Identity", null, {})).signing.allowedSigners);
    try expectEqual(.unchecked, (try signatureIn(s, repo, head)).?.check);
}

/// The message of a plain commit whose summary is `summary`.
fn commitOf(summary: []const u8) t.CommitMessage {
    return .{ .summary = summary, .description = "", .amend = false, .allowEmpty = false, .options = &.{} };
}

/// The signature of the commit `sha` of `repo`, as the diff of it reads it.
fn signatureIn(s: *Sandbox, repo: []const u8, sha: []const u8) !?t.Signature {
    return (try s.call(.@"Git.Diff", repo, plainDiff(.{ .commits = .{ .shas = &.{sha} } }))).signature;
}

test "a remote is added by name, its URL edited, renamed with its trackers and removed, as the status lists" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "fork.git" });
    const fork = try s.path("fork.git");
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "fork", .remoteUrl = "https://example.com/fork.git" });
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "fork", .remoteUrl = fork });
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = "https://example.com/origin.git" });
    _ = try s.git("work", &.{ "push", "--quiet", "--set-upstream", "fork", "main" });
    var remotes = (try s.status(repo)).remotes;
    try expectEqual(2, remotes.len);
    try expectEqualStrings("fork", remotes[0].name);
    try expectEqualStrings(fork, remotes[0].url.?);
    try expectEqual(1, remotes[0].trackedBy.len);
    try expectEqualStrings("main", remotes[0].trackedBy[0]);
    try expectEqualStrings("origin", remotes[1].name);
    try expectEqual(0, remotes[1].trackedBy.len);

    // Renamed, its branches and the local branch that tracks it follow; a name taken is refused.
    _ = try s.expectFailure(.@"Git.RenameRemote", repo, .{ .remote = "fork", .name = "origin" });
    try s.call(.@"Git.RenameRemote", repo, .{ .remote = "fork", .name = "mine" });
    const renamed = try s.status(repo);
    try expectEqualStrings("mine", renamed.remotes[0].name);
    try expectEqualStrings("main", renamed.remotes[0].trackedBy[0]);
    try expectEqualStrings("mine", renamed.remoteName.?);

    // Removed, the local branch that tracked it tracks nothing, and uses origin.
    try s.call(.@"Git.RemoveRemote", repo, .{ .remote = "mine" });
    const removed = try s.status(repo);
    remotes = removed.remotes;
    try expectEqual(1, remotes.len);
    try expectEqualStrings("origin", remotes[0].name);
    try expectEqual(0, remotes[0].trackedBy.len);
    try expectEqualStrings("origin", removed.remoteName.?);
    _ = try s.expectFailure(.@"Git.RemoveRemote", repo, .{ .remote = "mine" });
}

test "the issues a repository keeps are read with their labels, milestones, parents, blockers and comments" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");

    // None yet: the workflow states are git-native-issuez's.
    const none = try s.call(.@"Git.Issues", repo, {});
    try expectEqual(0, none.issues.len);
    try expectEqual(0, none.milestones.len);
    try expectEqual(0, none.labels.len);
    try expectStrings(&.{ "backlog", "ready", "in-progress", "review" }, none.workflowStates);
    try expectEqual(4, none.configuredStates);

    try s.writeIssues(repo);
    const read = try s.call(.@"Git.Issues", repo, {});
    const ids = @import("fake_git/issues.zig").example_ids;
    // As `git issue ls` lists them: the newest first, Ada's, then Grace's, and by id where two
    // were made in the same second; each with the short id the library gives it.
    const order = [_][]const u8{ ids[0], ids[2], ids[4], ids[1], ids[3] };
    try expectEqual(order.len, read.issues.len);
    for (order, read.issues) |id, issue| {
        try expectEqualStrings(id, issue.id);
        try expectEqualStrings(id[0..7], issue.shortId);
    }
    try expectStrings(&.{ "bug", "ui" }, read.labels);
    // The states git's config names, then the one only an issue is in.
    try expectStrings(&.{ "backlog", "ready", "in-progress", "review" }, read.workflowStates);
    try expectEqual(3, read.configuredStates);
    // By their names, each with how many of its issues are done.
    try expectEqual(2, read.milestones.len);
    const done = read.milestones[0];
    const next = read.milestones[1];
    try expectEqualStrings("0.9", done.name);
    try expectEqual(.completed, done.status);
    try expectEqual(.{ 0, 0 }, .{ done.done, done.total });
    try expectEqualStrings("1.0", next.name);
    try expectEqual(.open, next.status);
    // Of the list's issue, its sub-issue counts, which is in its milestone too; and the progress'.
    try expectEqual(.{ 0, 2 }, .{ next.done, next.total });

    const list = read.issues[0];
    try expectEqualStrings("The list shows every issue", list.title);
    try expectEqual(.open, list.state);
    try expectEqualSlices(u32, &.{ 0, 1 }, list.labels);
    try expectEqualStrings(next.id, list.milestone.?);
    try expectEqual(null, list.parent);
    try expectEqualStrings("in-progress", read.workflowStates[list.workflow.?]);
    try expectEqualStrings("Ada Lovelace", list.author.name);
    try expectEqual(1794920580, list.author.time);
    try expectEqual(60, list.author.offset);
    try expectEqualStrings("Each row is an issue.\n\nA sub-issue is a row under its parent.", list.description);
    try expectEqual(1, list.comments.len);
    try expectEqualStrings("Grace Hopper", list.comments[0].author.name);
    try expectEqualStrings("Seen in the second window too.\n\nAnd in the first.", list.comments[0].text);

    const rows = read.issues[3];
    try expectEqualStrings(ids[0], rows.parent.?);
    try expectStrings(&.{ids[2]}, rows.blockedBy);
    try expectEqualSlices(u32, &.{1}, rows.labels);
    // No milestone of its own: it is in its parent's.
    try expectEqualStrings(next.id, rows.milestone.?);
    try expectEqualStrings("backlog", read.workflowStates[rows.workflow.?]);
    try expectEqual(0, rows.comments.len);
    // A change of the state alone is no comment.
    const library = read.issues[1];
    try expectEqual(.closed, library.state);
    try expectEqual(null, library.workflow);
    try expectEqual(0, library.comments.len);
    try expectEqualStrings("review", read.workflowStates[read.issues[4].workflow.?]);
    // Done in a state of its own, which git's config counts as done.
    try expectEqual(.closed, read.issues[2].state);
    // Without a remote none is counted as not pushed; with one never pushed to, each of them is.
    try expectEqual(0, read.notPushed);
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    _ = try s.git("work", &.{ "remote", "add", "origin", try s.path("origin.git") });
    try expectEqual(ids.len, (try s.call(.@"Git.Issues", repo, {})).notPushed);

    // A linked worktree reads the issues of its repository.
    _ = try s.git("work", &.{ "worktree", "add", "--quiet", "--detach", try s.path("linked") });
    try expectEqual(ids.len, (try s.call(.@"Git.Issues", try s.path("linked"), {})).issues.len);
    // A read whose call was cancelled fails as `Cancelled`.
    const cancelled = s.job(.@"Git.Issues", repo, {});
    cancelled.cancel(try s.executor(.@"Git.Issues"));
    try std.testing.expectError(error.OpFailed, s.runJob(.@"Git.Issues", cancelled));
    try expectEqual(.Cancelled, s.failure.?.name);
    // A folder that holds no repository has no issues to read.
    try s.write("plain/a.txt", "a\n");
    _ = try s.expectError(.@"Git.Issues", .@"Repository.Missing", try s.path("plain"), {});
}

test "the issues are read with their forge ids, by the mirrors of the work tree's .gitissuez" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    const forged = try s.call(.@"Git.CreateIssue", repo, .{ .title = "On two forges" });
    const here = try s.call(.@"Git.CreateIssue", repo, .{ .title = "Here alone" });
    // As a mirror records an issue it exported: an update of its `Provider-ID` alone.
    const ref = try s.arena().print("refs/issues/{s}", .{forged.id});
    for ([_][]const u8{ "github:ada/engine#40", "forgejo:ada/engine#7", "github:grace/other#3" }) |id| {
        const tree = try s.revParse("work", try s.arena().print("{s}^{{tree}}", .{ref}));
        const record = try s.arena().print("Record export\n\nProvider-ID: {s}\n", .{id});
        const tip = try s.revParse("work", ref);
        const made = std.mem.trimEnd(u8, try s.git("work", &.{ "commit-tree", tree, "-p", tip, "-m", record }), "\n");
        _ = try s.git("work", &.{ "update-ref", ref, made });
    }

    // Without `.gitissuez` an issue has its Provider-IDs, and no forge id.
    var read = try s.call(.@"Git.Issues", repo, {});
    var issue = for (read.issues) |each| {
        if (std.mem.eql(u8, each.id, forged.id)) break each;
    } else return error.TestExpectedIssue;
    try expectStrings(&.{ "github:ada/engine#40", "forgejo:ada/engine#7", "github:grace/other#3" }, issue.providerIds);
    try expectEqual(0, issue.forgeIds.len);
    try expectEqual(null, issue.number);

    // The work tree's, not committed: in the order of its mirrors, by the alias, else the name; the
    // number `#40` names is the default mirror's.
    try s.write("work/.gitissuez",
        \\[mirrors]
        \\    default = github
        \\[mirror "codeberg"]
        \\    url = forgejo:ada/engine
        \\[mirror "github"]
        \\    url = github:Ada/Engine
        \\    alias = gh
        \\
    );
    read = try s.call(.@"Git.Issues", repo, {});
    for (read.issues) |each| if (std.mem.eql(u8, each.id, forged.id)) {
        issue = each;
    } else {
        try expectEqualStrings(here.id, each.id);
        try expectEqual(0, each.forgeIds.len);
        try expectEqual(null, each.number);
    };
    try expectEqual(2, issue.forgeIds.len);
    try expectEqualStrings("codeberg", issue.forgeIds[0].mirror);
    try expectEqualStrings("codeberg", issue.forgeIds[0].label);
    try expectEqual(7, issue.forgeIds[0].number);
    try expectEqualStrings("github", issue.forgeIds[1].mirror);
    try expectEqualStrings("gh", issue.forgeIds[1].label);
    try expectEqual(40, issue.forgeIds[1].number);
    try expectEqual(40, issue.number.?);
}

test "the issues are read with their assignees, and the logins of their people on the default mirror" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    const made = try s.call(.@"Git.CreateIssue", repo, .{ .title = "Assigned to two" });
    // As git-native-issuez writes an assignment: the first assignee, and every one of them.
    const ref = try s.arena().print("refs/issues/{s}", .{made.id});
    const tree = try s.revParse("work", try s.arena().print("{s}^{{tree}}", .{ref}));
    const tip = try s.revParse("work", ref);
    const assign = "Assign\n\nAssignee: ada@example.com\n" ++
        "X-Assignees: ada@example.com, grace@users.noreply.github.com, bob@example.com\n";
    const assigned = std.mem.trimEnd(u8, try s.git("work", &.{ "commit-tree", tree, "-p", tip, "-m", assign }), "\n");
    _ = try s.git("work", &.{ "update-ref", ref, assigned });

    // Without `.gitissuez` no one has a login.
    var read = try s.call(.@"Git.Issues", repo, {});
    const assignees = [_][]const u8{ "ada@example.com", "grace@users.noreply.github.com", "bob@example.com" };
    try expectStrings(&assignees, read.issues[0].assignees);
    try expectEqual(0, read.logins.len);

    // Ada, the author and an assignee, by her `[person]`'s login on the default mirror, once; Grace
    // by GitHub's noreply address; Bob by none.
    try s.write("work/.gitissuez",
        \\[mirror "github"]
        \\    url = github:ada/engine
        \\[person "ada"]
        \\    name = Ada Lovelace
        \\    email = ada@example.com
        \\    github = ada-l
        \\
    );
    read = try s.call(.@"Git.Issues", repo, {});
    try expectEqual(2, read.logins.len);
    try expectEqualStrings("ada@example.com", read.logins[0].email);
    try expectEqualStrings("ada-l", read.logins[0].login);
    try expectEqualStrings("grace@users.noreply.github.com", read.logins[1].email);
    try expectEqualStrings("grace", read.logins[1].login);
}

test "a sync of the issues pushes them to the remote, and merges what another clone changed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const work = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "Add a" }});
    const other = try s.path("other");
    try s.writeIssues(work);
    const ids = @import("fake_git/issues.zig").example_ids;
    try expectEqual(ids.len, (try s.call(.@"Git.Issues", work, {})).notPushed);

    // Pushed to origin, the remote a fetch of main uses: none is left to push.
    _ = try s.call(.@"Git.SyncIssues", work, .{ .branch = "main" });
    const pushed = try s.call(.@"Git.Issues", work, {});
    try expectEqual(0, pushed.notPushed);
    try expectEqual(0, pushed.unmerged);
    const listed = try s.git("", &.{ "ls-remote", try s.path("origin.git"), "refs/issues/*" });
    try expectEqual(ids.len, std.mem.count(u8, listed, "refs/issues/"));

    // The other clone merges them, and each changes the same issue another way: both are kept.
    _ = try s.call(.@"Git.SyncIssues", other, .{ .branch = "main" });
    try expectEqual(ids.len, (try s.call(.@"Git.Issues", other, {})).issues.len);
    try s.call(.@"Git.EditIssue", work, .{ .issue = ids[0], .change = .{ .title = "Every issue is listed" } });
    try s.call(.@"Git.EditIssue", other, .{ .issue = ids[0], .change = .{ .comment = "Agreed." } });
    _ = try s.call(.@"Git.SyncIssues", other, .{ .branch = "main" });
    _ = try s.call(.@"Git.SyncIssues", work, .{ .branch = "main" });
    const merged = try s.call(.@"Git.Issues", work, {});
    const list = for (merged.issues) |issue| {
        if (std.mem.eql(u8, issue.id, ids[0])) break issue;
    } else return error.TestIssueMissing;
    try expectEqualStrings("Every issue is listed", list.title);
    try expectEqualStrings("Agreed.", list.comments[list.comments.len - 1].text);
    try expectEqual(0, merged.notPushed);
    try expectEqual(0, merged.unmerged);

    // Both change its title: the library keeps the later, and the issue is one it couldn't merge
    // by itself.
    _ = try s.call(.@"Git.SyncIssues", other, .{ .branch = "main" });
    try s.call(.@"Git.EditIssue", work, .{ .issue = ids[0], .change = .{ .title = "Rows list the issues" } });
    try s.call(.@"Git.EditIssue", other, .{ .issue = ids[0], .change = .{ .title = "The list lists issues" } });
    _ = try s.call(.@"Git.SyncIssues", other, .{ .branch = "main" });
    _ = try s.call(.@"Git.SyncIssues", work, .{ .branch = "main" });
    try expectEqual(1, (try s.call(.@"Git.Issues", work, {})).unmerged);

    // A sync whose call was cancelled fails as `Cancelled`.
    const cancelled = s.job(.@"Git.SyncIssues", work, .{ .branch = "main" });
    cancelled.cancel(try s.executor(.@"Git.SyncIssues"));
    try std.testing.expectError(error.OpFailed, s.runJob(.@"Git.SyncIssues", cancelled));
    try expectEqual(.Cancelled, s.failure.?.name);

    // A remote that is not there fails as a fetch from it does, with git's words.
    _ = try s.git("work", &.{ "remote", "set-url", "origin", try s.path("gone.git") });
    const gone = try s.expectError(.@"Git.SyncIssues", .@"Remote.Failed", work, .{ .branch = "main" });
    try expect(std.mem.find(u8, gone, "does not appear to be a git repository") != null);
    // Without a remote, there is nothing to sync with.
    _ = try s.git("work", &.{ "remote", "remove", "origin" });
    try expectEqualStrings(
        "the repository has no remote",
        try s.expectFailure(.@"Git.SyncIssues", work, .{ .branch = "main" }),
    );
}

test "a new issue is written by git's identity, with its labels, milestone, parent and blockers" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.writeIssues(repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    const before = try s.call(.@"Git.Issues", repo, {});
    const next = before.milestones[1];
    const made = try s.call(.@"Git.CreateIssue", repo, .{
        .title = "Rows show their labels",
        .description = "As tokens.",
        .labels = &.{ "design", "ui" },
        .milestone = next.id,
        .parent = ids[0],
        .blockedBy = &.{ids[3]},
    });
    const read = try s.call(.@"Git.Issues", repo, {});
    try expectEqual(before.issues.len + 1, read.issues.len);
    // The newest, first: the example's were written in 2026, and this now.
    const issue = read.issues[0];
    try expectEqualStrings(made.id, issue.id);
    try expectEqualStrings(made.id[0..7], issue.shortId);
    try expectEqualStrings("Rows show their labels", issue.title);
    try expectEqualStrings("As tokens.", issue.description);
    try expectStrings(&.{ "bug", "design", "ui" }, read.labels);
    try expectEqualSlices(u32, &.{ 1, 2 }, issue.labels);
    try expectEqualStrings(next.id, issue.milestone.?);
    try expectEqualStrings(ids[0], issue.parent.?);
    try expectStrings(&.{ids[3]}, issue.blockedBy);
    try expectEqualStrings("Ada Lovelace", issue.author.name);
    try expectEqual(.{ 0, 3 }, .{ read.milestones[1].done, read.milestones[1].total });

    // With no more than a title, in no milestone but its parent's.
    const plain = try s.call(.@"Git.CreateIssue", repo, .{ .title = "Plain" });
    const again = try s.call(.@"Git.Issues", repo, {});
    const plain_read = for (again.issues) |each| {
        if (std.mem.eql(u8, each.id, plain.id)) break each;
    } else return error.TestExpectedIssue;
    try expectEqual(null, plain_read.milestone);
    try expectEqual(0, plain_read.labels.len);

    // What the library refuses it words: a milestone that is done takes no issue.
    const done = before.milestones[0].id;
    const refused = try s.expectFailure(.@"Git.CreateIssue", repo, .{ .title = "Late", .milestone = done });
    try expectEqualStrings("the milestone is completed; reopen it first", refused);
    // Where git names no one, it says so, as for a commit, and nothing is written.
    _ = try s.git("work", &.{ "config", "--unset", "user.name" });
    _ = try s.git("work", &.{ "config", "--unset", "user.email" });
    const unknown = try s.expectFailure(.@"Git.CreateIssue", repo, .{ .title = "By no one" });
    try expect(std.mem.startsWith(u8, unknown, "Author identity unknown"));
    try expectEqual(again.issues.len, (try s.call(.@"Git.Issues", repo, {})).issues.len);
}

test "a change of an issue gives and takes labels and blockers, and sets its title, description, milestone and parent" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.writeIssues(repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    const rows = ids[1];
    const edits = [_]t.IssueChange{
        .{ .title = "Every issue is a row" },
        .{ .description = .{ .text = "Rows.\n\nNested.", .edits = 0 } },
        .{ .labels = .{ .add = &.{"design"} } },
        .{ .milestone = .{} },
        .{ .parent = .{} },
        .{ .blockedBy = .{ .add = &.{ids[4]}, .remove = &.{ids[2]} } },
    };
    for (edits) |each| try s.call(.@"Git.EditIssue", repo, .{ .issue = rows, .change = each });
    const read = try s.call(.@"Git.Issues", repo, {});
    const issue = for (read.issues) |each| {
        if (std.mem.eql(u8, each.id, rows)) break each;
    } else return error.TestExpectedIssue;
    try expectEqualStrings("Every issue is a row", issue.title);
    try expectEqualStrings("Rows.\n\nNested.", issue.description);
    // `ui` it had stays beside `design`.
    try expectStrings(&.{ "bug", "design", "ui" }, read.labels);
    try expectEqualSlices(u32, &.{ 1, 2 }, issue.labels);
    // No milestone, not even its parent's, which it is no sub-issue of any more.
    try expectEqual(null, issue.milestone);
    try expectEqual(null, issue.parent);
    try expectStrings(&.{ids[4]}, issue.blockedBy);
    // A change is no comment.
    try expectEqual(0, issue.comments.len);
    // An edit of the description counts; one that expects another count fails as
    // `Issue.Changed`, and writes nothing.
    try expectEqual(1, issue.descriptionEdits);
    const stale: t.IssueEdit = .{ .issue = rows, .change = .{ .description = .{ .text = "Mine.", .edits = 0 } } };
    const changed = try s.expectError(.@"Git.EditIssue", .@"Issue.Changed", repo, stale);
    try expectEqualStrings("the issue changed since it was read", changed);
    const fresh: t.IssueEdit = .{ .issue = rows, .change = .{ .description = .{ .text = "Mine.", .edits = 1 } } };
    try s.call(.@"Git.EditIssue", repo, fresh);
    const after = try s.call(.@"Git.Issues", repo, {});
    for (after.issues) |each| if (std.mem.eql(u8, each.id, rows)) {
        try expectEqualStrings("Mine.", each.description);
        try expectEqual(2, each.descriptionEdits);
    };
    // The library refuses an issue under one of its own sub-issues, in its words.
    const itself: t.IssueEdit = .{ .issue = ids[0], .change = .{ .parent = .{ .id = ids[0] } } };
    const cycle = try s.expectFailure(.@"Git.EditIssue", repo, itself);
    try expectEqualStrings("an issue can't be its own parent", cycle);
}

test "a comment on an issue is written as it was typed, and an issue is closed and opened again" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.writeIssues(repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    const milestone = ids[3];
    try s.call(.@"Git.EditIssue", repo, .{ .issue = milestone, .change = .{ .comment = "Seen.\n\nTwice." } });
    try s.call(.@"Git.EditIssue", repo, .{ .issue = milestone, .change = .{ .state = .closed } });
    var read = try s.call(.@"Git.Issues", repo, {});
    var issue = for (read.issues) |each| {
        if (std.mem.eql(u8, each.id, milestone)) break each;
    } else return error.TestExpectedIssue;
    try expectEqual(.closed, issue.state);
    try expectEqual(1, issue.comments.len);
    try expectEqualStrings("Seen.\n\nTwice.", issue.comments[0].text);
    try expectEqualStrings("Ada Lovelace", issue.comments[0].author.name);
    try s.call(.@"Git.EditIssue", repo, .{ .issue = milestone, .change = .{ .state = .open } });
    read = try s.call(.@"Git.Issues", repo, {});
    issue = for (read.issues) |each| {
        if (std.mem.eql(u8, each.id, milestone)) break each;
    } else return error.TestExpectedIssue;
    try expectEqual(.open, issue.state);
    // The sub-issue of a closed issue is not opened again.
    const rows = ids[1];
    try s.call(.@"Git.EditIssue", repo, .{ .issue = rows, .change = .{ .state = .closed } });
    try s.call(.@"Git.EditIssue", repo, .{ .issue = ids[0], .change = .{ .state = .closed } });
    const refused = try s.expectFailure(.@"Git.EditIssue", repo, .{ .issue = rows, .change = .{ .state = .open } });
    try expectEqualStrings("a parent (or one above it) is closed; reopen it first", refused);
}

test "an issue closed by HEAD is closed with the sha of HEAD's commit as its Fixed-By, and with none before one" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.writeIssues(repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    const issueOf = struct {
        fn of(read: t.Issues, id: []const u8) !t.Issue {
            for (read.issues) |each| if (std.mem.eql(u8, each.id, id)) return each;
            return error.TestExpectedIssue;
        }
    }.of;
    // A branch without a commit: closed, with no Fixed-By.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = ids[3], .change = .closedByHead });
    const before = try issueOf(try s.call(.@"Git.Issues", repo, {}), ids[3]);
    try expectEqual(.closed, before.state);
    try expectEqual(null, before.fixedBy);
    try s.commitFile("work", "a.txt", "a\n", "Closes the issue");
    const head = std.mem.trim(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), " \r\n");
    try s.call(.@"Git.EditIssue", repo, .{ .issue = ids[1], .change = .closedByHead });
    const after = try issueOf(try s.call(.@"Git.Issues", repo, {}), ids[1]);
    try expectEqual(.closed, after.state);
    try expectEqualStrings(head, after.fixedBy.?);
}

/// The issue of `id` of `read`.
fn issueIn(read: t.Issues, id: []const u8) !t.Issue {
    for (read.issues) |each| if (std.mem.eql(u8, each.id, id)) return each;
    return error.TestExpectedIssue;
}

/// The message of the newest commit of the issue of `id`, as `git issue show` reads its fields.
fn issueTip(s: *Sandbox, id: []const u8) ![]const u8 {
    return s.git("work", &.{ "log", "-1", "--format=%B", try s.arena().print("refs/issues/{s}", .{id}) });
}

test "an issue's rank is read as git-native-issuez writes it, and none where it is not valid" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.writeIssues(repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    for ((try s.call(.@"Git.Issues", repo, {})).issues) |issue| try expectEqual(null, issue.rank);
    // A commit of the issue's history whose trailer gives it a key, as `git issue edit --rank` writes.
    for ([_][2][]const u8{ .{ ids[0], "i" }, .{ ids[1], "i0" } }) |each| {
        const ref = try s.arena().print("refs/issues/{s}", .{each[0]});
        const tree = try s.revParse("work", try s.arena().print("{s}^{{tree}}", .{ref}));
        const trailer = try s.arena().print("X-Rank: {s}", .{each[1]});
        const commit = std.mem.trim(u8, try s.git("work", &.{
            "commit-tree", tree, "-p", ref, "-m", "Rank", "-m", trailer,
        }), " \r\n");
        _ = try s.git("work", &.{ "update-ref", ref, commit });
    }
    const read = try s.call(.@"Git.Issues", repo, {});
    try expectEqualStrings("i", (try issueIn(read, ids[0])).rank.?);
    // A key may not end in `0`.
    try expectEqual(null, (try issueIn(read, ids[1])).rank);
}

test "an issue moved in its column is placed before or after another, or last, with keys where it needs them" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.writeIssues(repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    // Of the backlog, the first state of git's config: the sub-issue, then two new ones.
    const rows = ids[1];
    const first = (try s.call(.@"Git.CreateIssue", repo, .{ .title = "First" })).id;
    const second = (try s.call(.@"Git.CreateIssue", repo, .{ .title = "Second" })).id;
    const backlog: t.IssueColumn = .{ .workflow = "backlog" };

    // Before the oldest, which has no key: the moved one alone gets one.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = second, .change = .{ .move = .{
        .to = backlog,
        .place = .{ .before = rows },
    } } });
    var read = try s.call(.@"Git.Issues", repo, {});
    const key = (try issueIn(read, second)).rank.?;
    try expectEqual(null, (try issueIn(read, rows)).rank);
    try expectEqual(null, (try issueIn(read, first)).rank);
    // Its state stays as it was: none, which is the first.
    try expect(std.mem.indexOf(u8, try issueTip(s, second), "X-Workflow-State") == null);
    try expect(std.mem.indexOf(u8, try issueTip(s, second), try s.arena().print("X-Rank: {s}", .{key})) != null);

    // After it: right below it, above those without a key.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = first, .change = .{ .move = .{
        .to = backlog,
        .place = .{ .after = second },
    } } });
    read = try s.call(.@"Git.Issues", repo, {});
    const after = (try issueIn(read, first)).rank.?;
    try expect(std.mem.order(u8, key, after) == .lt);
    try expectEqual(null, (try issueIn(read, rows)).rank);

    // Before it again: above it.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = first, .change = .{ .move = .{
        .to = backlog,
        .place = .{ .before = second },
    } } });
    read = try s.call(.@"Git.Issues", repo, {});
    const before = (try issueIn(read, first)).rank.?;
    try expect(std.mem.order(u8, before, key) == .lt);
    try expectEqualStrings(key, (try issueIn(read, second)).rank.?);

    // Last: after every key of the column.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = rows, .change = .{ .move = .{ .to = backlog, .place = .last } } });
    read = try s.call(.@"Git.Issues", repo, {});
    try expect(std.mem.order(u8, key, (try issueIn(read, rows)).rank.?) == .lt);
    try expectEqualStrings("backlog", read.workflowStates[(try issueIn(read, rows)).workflow.?]);
}

test "an issue moved to another state takes its state and its place there, and one moved to done work is closed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.writeIssues(repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    const rows = ids[1];
    const list = ids[0];
    const milestone = ids[3];

    // To an empty column, last: its state, and a key.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = rows, .change = .{ .move = .{
        .to = .{ .workflow = "ready" },
        .place = .last,
    } } });
    // Before it, from another state.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = list, .change = .{ .move = .{
        .to = .{ .workflow = "ready" },
        .place = .{ .before = rows },
    } } });
    var read = try s.call(.@"Git.Issues", repo, {});
    for ([_][]const u8{ rows, list }) |id| {
        const issue = try issueIn(read, id);
        try expectEqualStrings("ready", read.workflowStates[issue.workflow.?]);
        try expect(std.mem.indexOf(u8, try issueTip(s, id), "X-Workflow-State: ready") != null);
    }
    try expect(std.mem.order(u8, (try issueIn(read, list)).rank.?, (try issueIn(read, rows)).rank.?) == .lt);

    // To done work, after the oldest done one: closed, and that one, above it, gets a key too, in
    // the same write; the other done one, below, none.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = milestone, .change = .{ .move = .{
        .to = .done,
        .place = .{ .after = ids[2] },
    } } });
    read = try s.call(.@"Git.Issues", repo, {});
    const closed = try issueIn(read, milestone);
    try expectEqual(.closed, closed.state);
    try expectEqual(null, closed.workflow);
    const above = (try issueIn(read, ids[2])).rank.?;
    try expect(std.mem.order(u8, above, closed.rank.?) == .lt);
    try expectEqual(null, (try issueIn(read, ids[4])).rank);

    // Out of done work: open again, in the state it goes to.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = milestone, .change = .{ .move = .{
        .to = .{ .workflow = "in-progress" },
        .place = .last,
    } } });
    read = try s.call(.@"Git.Issues", repo, {});
    const open = try issueIn(read, milestone);
    try expectEqual(.open, open.state);
    try expectEqualStrings("in-progress", read.workflowStates[open.workflow.?]);
    const tip = try issueTip(s, milestone);
    try expect(std.mem.indexOf(u8, tip, "X-Workflow-State: in-progress") != null);
    try expect(std.mem.indexOf(u8, tip, try s.arena().print("X-Rank: {s}", .{open.rank.?})) != null);

    // A state git's config doesn't name the library refuses, in its words, and nothing is written.
    const refused = try s.expectFailure(.@"Git.EditIssue", repo, .{ .issue = rows, .change = .{ .move = .{
        .to = .{ .workflow = "shipped" },
        .place = .last,
    } } });
    try expect(std.mem.startsWith(u8, refused, "not one of the workflow states"));
    read = try s.call(.@"Git.Issues", repo, {});
    try expectEqualStrings("ready", read.workflowStates[(try issueIn(read, rows)).workflow.?]);
}

test "workflow states are written to .gitissuez, its comments kept, read back with their source, the default unset" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const defaults = [_][]const u8{ "backlog", "ready", "in-progress", "review" };

    var read = try s.call(.@"Git.Issues", repo, {});
    try expectEqual(.defaults, read.workflowSource);
    try expectEqual(4, read.configuredStates);
    try expectStrings(&defaults, read.workflowStates);

    // A list of its own is set in the file, whose comments and other keys stay.
    const file = "# Shared by everyone.\n[issue]\n\t# What counts as done.\n\tdoneStates = wontfix\n";
    try s.write("work/.gitissuez", file);
    const own = [_][]const u8{ "todo", "doing", "in-review" };
    try s.call(.@"Git.EditWorkflowStates", repo, .{ .states = &own });
    read = try s.call(.@"Git.Issues", repo, {});
    try expectEqual(.file, read.workflowSource);
    try expectEqual(3, read.configuredStates);
    try expectStrings(&own, read.workflowStates);
    var written = try s.read("work/.gitissuez");
    for ([_][]const u8{ "# Shared by everyone.", "# What counts as done.", "doneStates = wontfix" }) |kept| {
        try expect(std.mem.indexOf(u8, written, kept) != null);
    }
    try expect(std.mem.indexOf(u8, written, "workflowStates = todo,doing,in-review") != null);

    // The defaults unset the key, and nothing else.
    try s.call(.@"Git.EditWorkflowStates", repo, .{ .states = &defaults });
    written = try s.read("work/.gitissuez");
    try expect(std.mem.indexOf(u8, written, "workflowStates") == null);
    try expect(std.mem.indexOf(u8, written, "doneStates = wontfix") != null);
    read = try s.call(.@"Git.Issues", repo, {});
    try expectEqual(.defaults, read.workflowSource);
    try expectStrings(&defaults, read.workflowStates);

    // git's config overrides the file.
    try s.call(.@"Git.EditWorkflowStates", repo, .{ .states = &own });
    _ = try s.git("work", &.{ "config", "issue.workflowStates", "next,now" });
    read = try s.call(.@"Git.Issues", repo, {});
    try expectEqual(.gitConfig, read.workflowSource);
    try expectEqual(2, read.configuredStates);
    try expectStrings(&.{ "next", "now" }, read.workflowStates);
}

test "a workflow state renamed moves its issues, those that name none in the first state among them" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.writeIssues(repo);
    // The example's git config names the states, which the file can't override.
    _ = try s.git("work", &.{ "config", "--unset", "issue.workflowStates" });
    const ids = @import("fake_git/issues.zig").example_ids;
    const list = ids[0]; // in-progress
    const rows = ids[1]; // none: the first, backlog
    const milestone = ids[3]; // review
    const review_tip = try issueTip(s, milestone);

    try s.call(.@"Git.EditWorkflowStates", repo, .{
        .states = &.{ "todo", "ready", "doing", "review" },
        .renames = &.{ .{ .from = "in-progress", .to = "doing" }, .{ .from = "backlog", .to = "todo" } },
    });
    const read = try s.call(.@"Git.Issues", repo, {});
    try expectEqual(.file, read.workflowSource);
    try expectEqual(4, read.configuredStates);
    try expectStrings(&.{ "todo", "ready", "doing", "review" }, read.workflowStates);
    try expectEqualStrings("doing", read.workflowStates[(try issueIn(read, list)).workflow.?]);
    try expect(std.mem.indexOf(u8, try issueTip(s, list), "X-Workflow-State: doing") != null);
    try expectEqualStrings("todo", read.workflowStates[(try issueIn(read, rows)).workflow.?]);
    try expect(std.mem.indexOf(u8, try issueTip(s, rows), "X-Workflow-State: todo") != null);
    // An issue in a state not renamed is not written.
    try expectEqualStrings(review_tip, try issueTip(s, milestone));
}

test "an edit of the workflow states is refused, and writes nothing, for each reason of its own" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const Case = struct { name: sandbox.M.Error, edit: t.WorkflowStatesEdit, says: []const u8 };
    const cases = [_]Case{
        .{ .name = .@"Issue.WorkflowStateInvalid", .edit = .{ .states = &.{} }, .says = "names no workflow state" },
        .{
            .name = .@"Issue.WorkflowStateInvalid",
            .edit = .{ .states = &.{ "todo", "In Progress" } },
            .says = "In Progress is not a workflow state",
        },
        .{
            .name = .@"Issue.WorkflowStateInvalid",
            .edit = .{ .states = &.{"todo"}, .renames = &.{.{ .from = "backlog", .to = "doing" }} },
            .says = "renamed to doing, which the list doesn't hold",
        },
        .{
            .name = .@"Issue.WorkflowStateRepeated",
            .edit = .{ .states = &.{ "todo", "doing", "todo" } },
            .says = "todo is named twice",
        },
        .{
            .name = .@"Issue.WorkflowStateRepeated",
            .edit = .{ .states = &.{ "todo", "doing" }, .renames = &.{
                .{ .from = "backlog", .to = "todo" },
                .{ .from = "backlog", .to = "doing" },
            } },
            .says = "backlog is named twice",
        },
    };
    for (cases) |case| {
        const said = try s.expectError(.@"Git.EditWorkflowStates", case.name, repo, case.edit);
        try expect(std.mem.indexOf(u8, said, case.says) != null);
    }
    try expect(!try s.exists("work/.gitissuez"));

    // git's config sets them.
    _ = try s.git("work", &.{ "config", "issue.workflowStates", "next,now" });
    _ = try s.expectError(.@"Git.EditWorkflowStates", .@"Issue.WorkflowStatesOverridden", repo, .{
        .states = &.{"todo"},
    });
    try expect(!try s.exists("work/.gitissuez"));

    // A bare repository has no working tree to hold the file.
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "bare.git" });
    const said = try s.expectError(.@"Git.EditWorkflowStates", .@"Issue.NoWorkTree", try s.path("bare.git"), .{
        .states = &.{"todo"},
    });
    try expect(std.mem.indexOf(u8, said, "no working tree") != null);
}

fn expectStrings(expected: []const []const u8, actual: []const []const u8) !void {
    try expectEqual(expected.len, actual.len);
    for (expected, actual) |e, a| try expectEqualStrings(e, a);
}

test "a worktree is added with a branch checked out, and removed with its changes" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    _ = try s.git("work", &.{ "branch", "other" });

    const tree = try s.path("trees/topic");
    try s.call(.@"Git.WorktreeAdd", repo, .{ .path = tree, .branch = "topic" });
    const added = try s.status(tree);
    try expectEqualStrings("topic", added.branch);
    try expectEqual(0, added.changes.len);
    try expectEqualStrings("a\n", try s.read("trees/topic/a.txt"));
    // The status lists the worktrees, the main one first; the one it is read in by the path it names.
    try expectEqual(2, added.worktrees.len);
    try expect(added.worktrees[0].main and !added.worktrees[1].main);
    try expect(std.mem.endsWith(u8, added.worktrees[0].path, "/work"));
    try expectEqualStrings("main", added.worktrees[0].branch.?);
    try expectEqualStrings(tree, added.worktrees[1].path);
    try expectEqualStrings("topic", added.worktrees[1].branch.?);
    try expectEqualStrings(added.commits[0].sha, added.worktrees[1].head.?);
    const from_main = try s.status(repo);
    try expectEqualStrings(repo, from_main.worktrees[0].path);
    try expect(std.mem.endsWith(u8, from_main.worktrees[1].path, "/trees/topic"));

    // A branch that is not there, or checked out in another worktree, and a folder that holds something.
    _ = try s.expectFailure(.@"Git.WorktreeAdd", repo, .{ .path = try s.path("trees/x"), .branch = "nowhere" });
    _ = try s.expectFailure(.@"Git.WorktreeAdd", repo, .{ .path = try s.path("trees/y"), .branch = "main" });
    try s.write("trees/full/keep.txt", "keep\n");
    _ = try s.expectFailure(.@"Git.WorktreeAdd", repo, .{ .path = try s.path("trees/full"), .branch = "other" });
    try expectEqualStrings("keep\n", try s.read("trees/full/keep.txt"));

    // Removed from a linked worktree too, with changes in it; the main one and the open one stay.
    const other = try s.path("trees/other");
    try s.call(.@"Git.WorktreeAdd", repo, .{ .path = other, .branch = "other" });
    try s.write("trees/topic/a.txt", "changed\n");
    try s.write("trees/topic/new.txt", "new\n");
    try s.call(.@"Git.WorktreeRemove", other, .{ .worktree = tree });
    try expect(!try s.exists("trees/topic"));
    try expect(std.mem.find(u8, try s.git("work", &.{ "worktree", "list" }), "trees/topic") == null);
    const open = try s.expectFailure(.@"Git.WorktreeRemove", other, .{ .worktree = other });
    try expect(std.mem.find(u8, open, "is open") != null);
    const main = try s.expectFailure(.@"Git.WorktreeRemove", other, .{ .worktree = repo });
    try expect(std.mem.find(u8, main, "main working tree") != null);
    _ = try s.expectFailure(.@"Git.WorktreeRemove", repo, .{ .worktree = try s.path("trees/full") });
    try expect(try s.exists("trees/full/keep.txt"));
    try s.call(.@"Git.WorktreeRemove", repo, .{ .worktree = other });
    try expect(!try s.exists("trees/other"));
    // The branch of a removed worktree can be checked out again.
    try s.call(.@"Git.WorktreeAdd", repo, .{ .path = tree, .branch = "topic" });
}

test "a repository listed through a link names its main worktree as the list does, read in a linked one" {
    // A link to a folder needs rights of its own on Windows.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("real/work");
    try s.commitFile("real/work", "a.txt", "a\n", "Add a");
    _ = try s.git("real/work", &.{ "branch", "topic" });
    try std.Io.Dir.symLinkAbsolute(s.io, try s.path("real"), try s.path("link"), .{ .is_directory = true });
    // The list names the repository through the link, and the worktree is added there.
    const listed = try s.path("link/work");
    const tree = try s.path("link/topic");
    try s.call(.@"Git.WorktreeAdd", listed, .{ .path = tree, .branch = "topic" });

    // git names both by their real paths; the status names the one read in as it was asked, and
    // the main one as the list names the repository (ADR 0244).
    const read = try s.call(.@"Git.Status", tree, .{ .worktree = tree, .repository = listed });
    try expectEqualStrings(tree, read.repository.?);
    try expectEqual(2, read.worktrees.len);
    try expect(read.worktrees[0].main);
    try expectEqualStrings(listed, read.worktrees[0].path);
    try expectEqualStrings(tree, read.worktrees[1].path);
    // Read in the repository itself, the linked one is named as git names it.
    const own = try s.status(listed);
    try expectEqualStrings(listed, own.worktrees[0].path);
    try expectEqualStrings(try s.path("real/topic"), own.worktrees[1].path);
}

// ---- comparing, and writing commits again ----

test "a comparison lists the commits each branch has that the other hasn't, newest first" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    // On a branch without a commit, every commit of the other is one it lacks.
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "--orphan", "empty" });
    const fresh = try s.call(.@"Git.Compare", repo, .{ .branch = "main" });
    try expectEqual(0, fresh.ahead.len);
    try expectEqual(1, fresh.behind.len);
    try expectEqualStrings(try revParse(s, "work", "main"), fresh.behind[0].sha);
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });

    _ = try s.git("work", &.{ "branch", "topic" });
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    try commitOn(s, "work", "topic", "d.txt", "d\n", "Add d on topic");
    const compared = try s.call(.@"Git.Compare", repo, .{ .branch = "topic" });
    try expectEqual(2, compared.ahead.len);
    try expectEqualStrings(try revParse(s, "work", "HEAD"), compared.ahead[0].sha);
    try expectEqualStrings(try revParse(s, "work", "HEAD~1"), compared.ahead[1].sha);
    try expectEqual(1, compared.behind.len);
    try expectEqualStrings(try revParse(s, "work", "topic"), compared.behind[0].sha);
    // Each commit is read as the history reads it: its summary, its author, whether it is pushed.
    try expectEqualStrings("Add c", compared.ahead[0].summary);
    try expectEqualStrings("Add d on topic", compared.behind[0].summary);
    try expect(compared.behind[0].author != null);
    try expect(!compared.behind[0].pushed and !compared.behind[0].merge);

    const same = try s.call(.@"Git.Compare", repo, .{ .branch = "main" });
    try expectEqual(.{ 0, 0 }, .{ same.ahead.len, same.behind.len });
    _ = try s.expectFailure(.@"Git.Compare", repo, .{ .branch = "nowhere" });
    _ = try s.expectFailure(.@"Git.Compare", repo, .{ .branch = "--all" });
}

test "a comparison says which commits a branch of a remote holds, as the history does" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    _ = try s.git("work", &.{ "branch", "topic" });
    try s.commitFile("work", "b.txt", "b\n", "Pushed on main");
    _ = try s.git("work", &.{ "push", "--quiet", "origin", "main" });
    try s.commitFile("work", "c.txt", "c\n", "Not pushed on main");
    try commitOn(s, "work", "topic", "d.txt", "d\n", "Pushed on topic");
    _ = try s.git("work", &.{ "push", "--quiet", "origin", "topic" });
    try commitOn(s, "work", "topic", "e.txt", "e\n", "Not pushed on topic");

    const compared = try s.call(.@"Git.Compare", repo, .{ .branch = "topic" });
    try expectEqual(.{ 2, 2 }, .{ compared.ahead.len, compared.behind.len });
    try expectEqualStrings("Not pushed on main", compared.ahead[0].summary);
    try expectEqual(.{ false, true }, .{ compared.ahead[0].pushed, compared.ahead[1].pushed });
    try expectEqualStrings("Not pushed on topic", compared.behind[0].summary);
    try expectEqual(.{ false, true }, .{ compared.behind[0].pushed, compared.behind[1].pushed });
    // The history says the same of the commits of the current branch.
    const history = try s.call(.@"Git.Log", repo, .{ .from = "HEAD", .offset = 0, .limit = 2 });
    for (history.commits, compared.ahead) |logged, commit| {
        try expectEqualStrings(logged.sha, commit.sha);
        try expectEqual(logged.pushed, commit.pushed);
    }
}

test "a comparison with a branch more commits away than a command takes as arguments reads them all" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    // More commits than the arguments of a program hold as shas, on macOS and on Linux, made by
    // one `git fast-import`.
    const far = 50_000;
    var stream: std.Io.Writer.Allocating = .init(s.arena());
    const from = try s.revParse("work", "HEAD");
    for (0..far) |n| {
        try stream.writer.print("commit refs/heads/far\ncommitter Ada Lovelace <ada@example.com> {d} +0000\n" ++
            "data 4\nfar\n", .{1_700_000_000 + n});
        if (n == 0) try stream.writer.print("from {s}\n", .{from});
        try stream.writer.writeByte('\n');
    }
    try s.write("far.stream", stream.written());
    const load = try s.arena().print("alias.load=!git fast-import --quiet < '{s}'", .{try s.path("far.stream")});
    _ = try s.git("work", &.{ "-c", load, "load" });

    const compared = try s.call(.@"Git.Compare", repo, .{ .branch = "far" });
    try expectEqual(.{ 0, far }, .{ compared.ahead.len, compared.behind.len });
    for (compared.behind) |commit| try expect(!commit.pushed);
}

test "merge-tree foresees a clean merge, the files that conflict and unrelated histories, and writes nothing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "f.txt", "a\nb\nc\n", "Base");
    try s.commitFile("work", "g.txt", "x\n", "Add g");
    _ = try s.git("work", &.{ "branch", "topic" });
    _ = try s.git("work", &.{ "branch", "clean" });
    try commitOn(s, "work", "clean", "n.txt", "n\n", "Add n on clean");
    try commitOn(s, "work", "topic", "f.txt", "a\nB\nc\n", "Change b on topic");
    try commitOn(s, "work", "topic", "g.txt", "y\n", "Change g on topic");
    try s.commitFile("work", "f.txt", "a\nb2\nc\n", "Change b on main");
    try s.commitFile("work", "g.txt", "z\n", "Change g on main");
    _ = try s.git("work", &.{ "branch", "behind", "HEAD~1" });
    _ = try s.git("work", &.{ "switch", "--quiet", "--orphan", "other" });
    try s.commitFile("work", "o.txt", "o\n", "Other");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    // A change of the working tree, which a merge-tree leaves alone, as it leaves HEAD and the index.
    try s.write("work/f.txt", "a\nb2\nc\nmine\n");
    const head = try revParse(s, "work", "HEAD");
    const before = try s.git("work", &.{ "status", "--porcelain=v2" });

    try expectEqual(t.Mergeability{ .conflicts = 2 }, try s.call(.@"Git.MergeTree", repo, .{ .branch = "topic" }));
    try expectEqual(t.Mergeability.clean, try s.call(.@"Git.MergeTree", repo, .{ .branch = "clean" }));
    // A branch HEAD has every commit of merges as one, and so does one a tag shares its name with.
    try expectEqual(t.Mergeability.clean, try s.call(.@"Git.MergeTree", repo, .{ .branch = "behind" }));
    _ = try s.git("work", &.{ "tag", "topic", "clean" });
    try expectEqual(t.Mergeability{ .conflicts = 2 }, try s.call(.@"Git.MergeTree", repo, .{ .branch = "topic" }));
    // A branch with no commit in common is refused; a name that is no branch foresees nothing, nor
    // one read as an option.
    try expectEqual(t.Mergeability.unrelated, try s.call(.@"Git.MergeTree", repo, .{ .branch = "other" }));
    try expectEqual(t.Mergeability.unknown, try s.call(.@"Git.MergeTree", repo, .{ .branch = "nowhere" }));
    try expectEqual(t.Mergeability.unknown, try s.call(.@"Git.MergeTree", repo, .{ .branch = "--all" }));
    try expectEqualStrings(head, try revParse(s, "work", "HEAD"));
    try expectEqualStrings(before, try s.git("work", &.{ "status", "--porcelain=v2" }));

    // The comparison says the same of the commits it brings, and nothing of none.
    const compared = try s.call(.@"Git.Compare", repo, .{ .branch = "topic" });
    try expectEqual(t.Mergeability{ .conflicts = 2 }, compared.merge);
    const nothing = try s.call(.@"Git.Compare", repo, .{ .branch = "behind" });
    try expectEqual(t.Mergeability.unknown, nothing.merge);
    // On a branch without a commit, there is nothing to merge into.
    _ = try s.git("work", &.{ "restore", "f.txt" });
    _ = try s.git("work", &.{ "switch", "--quiet", "--orphan", "empty" });
    try expectEqual(t.Mergeability.unknown, try s.call(.@"Git.MergeTree", repo, .{ .branch = "main" }));
    try expectEqual(t.Mergeability.unknown, (try s.call(.@"Git.Compare", repo, .{ .branch = "main" })).merge);
}

/// The summaries of the history of the repository `name`, newest first, one per line.
fn summaries(s: *Sandbox, name: []const u8) ![]const u8 {
    return s.git(name, &.{ "log", "--format=%s" });
}

/// A repository `work` with four commits, each adding its own file: `Add a` to `Add d`.
fn fourCommits(s: *Sandbox) ![]const u8 {
    const repo = try s.init("work");
    for ([_][]const u8{ "a", "b", "c", "d" }) |name| {
        const file = try s.arena().print("{s}.txt", .{name});
        try s.commitFile("work", file, try s.arena().print("{s}\n", .{name}), try s.arena().print("Add {s}", .{name}));
    }
    return repo;
}

test "commits move to right before another, under the first commit too, or to the newest end" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try fourCommits(s);
    const a = try revParse(s, "work", "HEAD~3");
    const b = try revParse(s, "work", "HEAD~2");
    const d = try revParse(s, "work", "HEAD");

    // The newest commit goes right before `b`, under its row: the rebase starts at the parent of
    // `b`, so the commits it passes are written again and `a` stays. Under the last row loaded,
    // which has a parent, only the commits loaded are written again so.
    try s.call(.@"Git.Reorder", repo, .{ .shas = &.{d}, .before = b });
    try expectEqualStrings("Add c\nAdd b\nAdd d\nAdd a\n", try summaries(s, "work"));
    try expectEqualStrings(a, try revParse(s, "work", "HEAD~3"));
    const moved = try s.status(repo);
    try expectEqual(null, moved.operation);
    try expectEqual(0, moved.changes.len);

    // Two commits keep the order they have in the history, whatever order they are named in.
    const d2 = try revParse(s, "work", "HEAD~2");
    const c2 = try revParse(s, "work", "HEAD");
    try s.call(.@"Git.Reorder", repo, .{ .shas = &.{ d2, c2 }, .before = null });
    try expectEqualStrings("Add c\nAdd d\nAdd b\nAdd a\n", try summaries(s, "work"));
    // What comes before the oldest commit that moves keeps its sha.
    try expectEqualStrings(a, try revParse(s, "work", "HEAD~3"));

    // The first commit of the repository moves to the newest end, and back right before another.
    try s.call(.@"Git.Reorder", repo, .{ .shas = &.{a}, .before = null });
    try expectEqualStrings("Add a\nAdd c\nAdd d\nAdd b\n", try summaries(s, "work"));
    const root = try revParse(s, "work", "HEAD");
    try s.call(.@"Git.Reorder", repo, .{ .shas = &.{root}, .before = try revParse(s, "work", "HEAD~2") });
    try expectEqualStrings("Add c\nAdd d\nAdd a\nAdd b\n", try summaries(s, "work"));
    try expectEqualStrings("a.txt\nb.txt\nc.txt\nd.txt\n", try s.git("work", &.{ "ls-tree", "--name-only", "HEAD" }));

    // Under the first commit: the rebase starts at the root, and the commit moved is the first one.
    const first = try revParse(s, "work", "HEAD~3");
    try s.call(.@"Git.Reorder", repo, .{ .shas = &.{try revParse(s, "work", "HEAD")}, .before = first });
    try expectEqualStrings("Add d\nAdd a\nAdd b\nAdd c\n", try summaries(s, "work"));
    try expectEqualStrings("Add c\n", try s.git("work", &.{ "log", "--format=%s", "--max-parents=0", "HEAD" }));
    try expectEqualStrings("c.txt\n", try s.git("work", &.{ "show", "--format=", "--name-only", "HEAD~3" }));
    try expectEqualStrings("a.txt\nb.txt\nc.txt\nd.txt\n", try s.git("work", &.{ "ls-tree", "--name-only", "HEAD" }));
    try expectEqual(null, (try s.status(repo)).operation);

    // What can't be moved: nothing, a commit next to itself, one of no history of the branch.
    const head = try revParse(s, "work", "HEAD");
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{}, .before = null });
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{head}, .before = head });
    _ = try s.git("work", &.{ "switch", "--quiet", "--orphan", "elsewhere" });
    try s.commitFile("work", "x.txt", "x\n", "Add x elsewhere");
    const elsewhere = try revParse(s, "work", "HEAD");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{elsewhere}, .before = null });
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{"0000000000"}, .before = null });
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{"--root"}, .before = null });
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{head}, .before = elsewhere });
    try expectEqualStrings(head, try revParse(s, "work", "HEAD"));
    try expectEqual(null, (try s.status(repo)).operation);
}

test "a reorder is refused over changes and across a merge, and one that conflicts waits as a rebase" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "f.txt", "0\n", "Base");
    try s.commitFile("work", "f.txt", "1\n", "One");
    try s.commitFile("work", "f.txt", "2\n", "Two");
    const before = try revParse(s, "work", "HEAD");
    const one = try revParse(s, "work", "HEAD~1");

    // Changes of the working tree: git refuses, and nothing changes.
    try s.write("work/f.txt", "changed\n");
    const refused = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{before}, .before = one });
    try expect(std.mem.find(u8, refused, "unstaged changes") != null);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("changed\n", try s.read("work/f.txt"));
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "f.txt" });

    // `Two` changes what `One` wrote: moved before it, it conflicts, and the rebase waits.
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{before}, .before = one });
    const stopped = try s.status(repo);
    try expectEqual(.rebase, stopped.operation.?);
    try expectEqualStrings("f.txt", stopped.conflicts[0].path);
    try s.call(.@"Git.Abort", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("Two\nOne\nBase\n", try summaries(s, "work"));

    // A merge among the commits to write again.
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "side", "HEAD~1" });
    try s.commitFile("work", "g.txt", "g\n", "Side");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    _ = try s.git("work", &.{ "merge", "--quiet", "--no-edit", "--no-ff", "side" });
    const merged = try revParse(s, "work", "HEAD");
    const merge = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{before}, .before = one });
    try expect(std.mem.find(u8, merge, "is a merge") != null);
    try expectEqualStrings(merged, try revParse(s, "work", "HEAD"));

    // A commit after the merge moved right before the next one, under the row of the merge's
    // child: the rebase starts at the merge, which stays, and with it the commits before it.
    try s.commitFile("work", "h.txt", "h\n", "After");
    try s.commitFile("work", "i.txt", "i\n", "Last");
    try s.call(.@"Git.Reorder", repo, .{
        .shas = &.{try revParse(s, "work", "HEAD")},
        .before = try revParse(s, "work", "HEAD~1"),
    });
    try expectEqualStrings("After\nLast\n", try s.git("work", &.{ "log", "--format=%s", "-2" }));
    try expectEqualStrings(merged, try revParse(s, "work", "HEAD~2"));
}

/// A squash of `shas` into `onto` with the message `summary`, and no description.
fn squashRequest(shas: []const []const u8, onto: []const u8, summary: []const u8) t.SquashRequest {
    return .{ .shas = shas, .onto = onto, .summary = summary, .description = "" };
}

test "commits are squashed into another, which keeps its place and takes the message given" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try fourCommits(s);
    const a = try revParse(s, "work", "HEAD~3");
    const b = try revParse(s, "work", "HEAD~2");
    const c = try revParse(s, "work", "HEAD~1");
    const d = try revParse(s, "work", "HEAD");

    // Newer commits into an older one, with a message of a summary and a description, kept as it is
    // written, a line that starts with `#` too, but for the white space around it.
    try s.call(.@"Git.Squash", repo, .{
        .shas = &.{ d, c },
        .onto = b,
        .summary = "  Add b, c and d ",
        .description = "\n#12 asked for them\n\n\nAll three  \n",
    });
    try expectEqualStrings("Add b, c and d\nAdd a\n", try summaries(s, "work"));
    const body = try s.git("work", &.{ "log", "-1", "--format=%B" });
    try expectEqualStrings("Add b, c and d\n\n#12 asked for them\n\nAll three", std.mem.trimEnd(u8, body, "\n"));
    const files = try s.git("work", &.{ "show", "--format=", "--name-only", "HEAD" });
    try expectEqualStrings("b.txt\nc.txt\nd.txt\n", files);
    try expectEqualStrings(a, try revParse(s, "work", "HEAD~1"));
    const squashed = try s.status(repo);
    try expectEqual(null, squashed.operation);
    try expectEqual(0, squashed.changes.len);

    // Into the first commit of the repository, with a summary alone.
    try s.call(.@"Git.Squash", repo, squashRequest(&.{try revParse(s, "work", "HEAD")}, a, "Add a to d"));
    try expectEqualStrings("Add a to d\n", try summaries(s, "work"));
    const alone = try s.git("work", &.{ "log", "-1", "--format=%B" });
    try expectEqualStrings("Add a to d", std.mem.trimEnd(u8, alone, "\n"));
    try expectEqualStrings("a.txt\nb.txt\nc.txt\nd.txt\n", try s.git("work", &.{ "ls-tree", "--name-only", "HEAD" }));

    // An older commit into a newer one: it moves to it.
    try s.commitFile("work", "e.txt", "e\n", "Add e");
    try s.commitFile("work", "f.txt", "f\n", "Add f");
    try s.commitFile("work", "g.txt", "g\n", "Add g");
    try s.call(.@"Git.Squash", repo, squashRequest(
        &.{try revParse(s, "work", "HEAD~2")},
        try revParse(s, "work", "HEAD"),
        "Add e and g",
    ));
    try expectEqualStrings("Add e and g\nAdd f\nAdd a to d\n", try summaries(s, "work"));
    try expectEqualStrings("e.txt\ng.txt\n", try s.git("work", &.{ "show", "--format=", "--name-only", "HEAD" }));

    // Nothing to squash: the commit itself, or none; and no summary.
    const head = try revParse(s, "work", "HEAD");
    _ = try s.expectFailure(.@"Git.Squash", repo, squashRequest(&.{head}, head, "Same"));
    _ = try s.expectFailure(.@"Git.Squash", repo, squashRequest(&.{}, head, "None"));
    _ = try s.expectFailure(.@"Git.Squash", repo, squashRequest(&.{head}, "0000000000", "Nowhere"));
    const unnamed = try s.expectFailure(.@"Git.Squash", repo, squashRequest(&.{head}, a, " \n"));
    try expect(std.mem.find(u8, unnamed, "no summary") != null);
    try expectEqualStrings(head, try revParse(s, "work", "HEAD"));
}

/// The whole message of the commit `rev` of `work`, without the line breaks after it.
fn bodyOf(s: *Sandbox, rev: []const u8) ![]const u8 {
    return std.mem.trimEnd(u8, try s.git("work", &.{ "log", "-1", "--format=%B", rev }), "\n");
}

/// A commit of the index as the `how` of `sha`, with the message `summary` of its own.
fn fixupMessage(how: t.FixupKind, sha: []const u8, summary: []const u8) t.CommitMessage {
    var made = message(summary);
    made.fixup = .{ .how = how, .sha = sha };
    return made;
}

test "a fixup commit and a squash commit name an older commit, and an autosquash folds them into it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try fourCommits(s);
    const b = try revParse(s, "work", "HEAD~2");
    const c = try revParse(s, "work", "HEAD~1");

    // A fixup takes git's message of the commit it names, and no message of its own.
    try s.write("work/b.txt", "b fixed\n");
    _ = try s.git("work", &.{ "add", "--", "b.txt" });
    try s.call(.@"Git.Commit", repo, fixupMessage(.fixup, b, ""));
    try expectEqualStrings("fixup! Add b", try bodyOf(s, "HEAD"));
    // A squash without a message takes git's alone; with one, its message follows git's.
    try s.write("work/c.txt", "c squashed\n");
    _ = try s.git("work", &.{ "add", "--", "c.txt" });
    try s.call(.@"Git.Commit", repo, fixupMessage(.squash, c, ""));
    try expectEqualStrings("squash! Add c", try bodyOf(s, "HEAD"));
    const plain_squash = try revParse(s, "work", "HEAD");
    try s.write("work/c.txt", "c squashed again\n");
    _ = try s.git("work", &.{ "add", "--", "c.txt" });
    var said = fixupMessage(.squash, c, "Say more");
    said.description = "Why";
    try s.call(.@"Git.Commit", repo, said);
    try expectEqualStrings("squash! Add c\n\nSay more\n\nWhy", try bodyOf(s, "HEAD"));
    const said_squash = try revParse(s, "work", "HEAD");
    const fixup = try revParse(s, "work", "HEAD~2");
    _ = try s.expectFailure(.@"Git.Commit", repo, fixupMessage(.fixup, "0000000000", ""));

    // Folded in: each commit after the one it names, the fixup's message dropped, the squashes'
    // own words added, and `Add d` where it was.
    try s.call(.@"Git.Autosquash", repo, .{ .folds = &.{
        .{ .onto = b, .commits = &.{.{ .sha = fixup, .how = .fixup }} },
        .{ .onto = c, .commits = &.{
            .{ .sha = plain_squash, .how = .squash },
            .{ .sha = said_squash, .how = .squash },
        } },
    } });
    try expectEqualStrings("Add d\nAdd c\nAdd b\nAdd a\n", try summaries(s, "work"));
    try expectEqualStrings("Add b", try bodyOf(s, "HEAD~2"));
    try expectEqualStrings("b fixed\n", try s.git("work", &.{ "show", "HEAD~2:b.txt" }));
    try expectEqualStrings("Add c\n\nSay more\n\nWhy", try bodyOf(s, "HEAD~1"));
    try expectEqualStrings("c squashed again\n", try s.git("work", &.{ "show", "HEAD~1:c.txt" }));
    const done = try s.status(repo);
    try expectEqual(null, done.operation);
    try expectEqual(0, done.changes.len);

    // Nothing to fold, or a commit folded into itself.
    const head = try revParse(s, "work", "HEAD");
    _ = try s.expectFailure(.@"Git.Autosquash", repo, .{ .folds = &.{.{ .onto = b, .commits = &.{} }} });
    _ = try s.expectFailure(.@"Git.Autosquash", repo, .{ .folds = &.{
        .{ .onto = head, .commits = &.{.{ .sha = head, .how = .fixup }} },
    } });
    try expectEqualStrings(head, try revParse(s, "work", "HEAD"));
}

test "a squash is refused over changes, and one that conflicts waits as a rebase" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "f.txt", "0\n", "Base");
    try s.commitFile("work", "f.txt", "1\n", "One");
    try s.commitFile("work", "f.txt", "2\n", "Two");
    const before = try revParse(s, "work", "HEAD");
    const base = try revParse(s, "work", "HEAD~2");

    _ = try s.git("work", &.{ "rm", "--quiet", "--cached", "--", "f.txt" });
    const refused = try s.expectFailure(.@"Git.Squash", repo, squashRequest(&.{before}, base, "Base and two"));
    try expectSays(refused, "cannot rebase: Your index contains uncommitted changes");
    try expectEqualStrings(before, try revParse(s, "work", "HEAD"));
    _ = try s.git("work", &.{ "reset", "--quiet" });

    // `Two` changes what `One` wrote: squashed into `Base`, before `One`, it conflicts.
    _ = try s.expectFailure(.@"Git.Squash", repo, squashRequest(&.{before}, base, "Base and two"));
    const stopped = try s.status(repo);
    try expectEqual(.rebase, stopped.operation.?);
    try expectEqualStrings("f.txt", stopped.conflicts[0].path);
    // Resolved and continued, the rebase stops at the next commit's conflict, and the continue is
    // done (ADR 0187); resolved and continued once more, the squash and the rest of the rebase are.
    try s.write("work/f.txt", "2\n");
    _ = try s.git("work", &.{ "add", "--", "f.txt" });
    try s.call(.@"Git.Continue", repo, {});
    const again = try s.status(repo);
    try expectEqual(.rebase, again.operation.?);
    try s.call(.@"Git.ResolveFile", repo, .{ .path = "f.txt", .choice = .incoming });
    try s.call(.@"Git.Continue", repo, {});
    const done = try s.status(repo);
    try expectEqual(null, done.operation);
    try expectEqualStrings("One\nBase\n", try summaries(s, "work"));
    try expectEqualStrings("1\n", try s.read("work/f.txt"));
}

// ADR 0210: a reorder and a squash over changes offer to stash them first, as a rebase does.
test "a reorder and a squash are refused over a change, added or not, and go on over an untracked file alone" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try fourCommits(s);
    const b = try revParse(s, "work", "HEAD~2");
    const c = try revParse(s, "work", "HEAD~1");
    const d = try revParse(s, "work", "HEAD");

    // A change not added.
    try s.write("work/a.txt", "a, changed\n");
    const reorder = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{d}, .before = b });
    try expect(std.mem.find(u8, reorder, "unstaged changes") != null);
    const squash = try s.expectFailure(.@"Git.Squash", repo, squashRequest(&.{d}, c, "Add c and d"));
    try expect(std.mem.find(u8, squash, "unstaged changes") != null);
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings(d, try revParse(s, "work", "HEAD"));

    // The same change added.
    _ = try s.git("work", &.{ "add", "a.txt" });
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = &.{d}, .before = b });
    _ = try s.expectFailure(.@"Git.Squash", repo, squashRequest(&.{d}, c, "Add c and d"));
    const staged = try s.status(repo);
    try expectEqual(null, staged.operation);
    try expectChanges(&.{.{ .path = "a.txt", .kind = .modified }}, staged.changes);
    try expectEqualStrings(d, try revParse(s, "work", "HEAD"));
    _ = try s.git("work", &.{ "reset", "--quiet", "--hard" });

    // An untracked file alone: each goes on, and the file stays.
    try s.write("work/notes.txt", "notes\n");
    try s.call(.@"Git.Reorder", repo, .{ .shas = &.{d}, .before = b });
    try expectEqualStrings("Add c\nAdd b\nAdd d\nAdd a\n", try summaries(s, "work"));
    const moved = try s.status(repo);
    try expectEqual(null, moved.operation);
    try expectChanges(&.{.{ .path = "notes.txt", .kind = .untracked }}, moved.changes);
    try s.call(.@"Git.Squash", repo, squashRequest(
        &.{try revParse(s, "work", "HEAD")},
        try revParse(s, "work", "HEAD~1"),
        "Add b",
    ));
    try expectEqualStrings("Add b\nAdd d\nAdd a\n", try summaries(s, "work"));
    const squashed = try s.status(repo);
    try expectEqual(null, squashed.operation);
    try expectChanges(&.{.{ .path = "notes.txt", .kind = .untracked }}, squashed.changes);
    try expectEqualStrings("notes\n", try s.read("work/notes.txt"));
}

/// An edit of the message of `sha` to `summary` and `description`.
fn reword(sha: []const u8, summary: []const u8, description: []const u8) t.MessageEdit {
    return .{ .sha = sha, .summary = summary, .description = description };
}

test "a reword of an older commit writes it and those after it again, and HEAD's amends it alone" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try fourCommits(s);
    const a = try revParse(s, "work", "HEAD~3");
    const b = try revParse(s, "work", "HEAD~2");

    // An older commit takes the message, kept as a commit's, a line that starts with `#` too; the
    // commits after it keep theirs and their changes, and those before it their shas.
    try s.call(.@"Git.Reword", repo, reword(b, "  Add b, the second ", "\n#7 asked for it\n\n"));
    try expectEqualStrings("Add d\nAdd c\nAdd b, the second\nAdd a\n", try summaries(s, "work"));
    const body = try s.git("work", &.{ "log", "-1", "--format=%B", "HEAD~2" });
    try expectEqualStrings("Add b, the second\n\n#7 asked for it", std.mem.trimEnd(u8, body, "\n"));
    try expectEqualStrings("b.txt\n", try s.git("work", &.{ "show", "--format=", "--name-only", "HEAD~2" }));
    try expectEqualStrings(a, try revParse(s, "work", "HEAD~3"));
    try expectEqual(null, (try s.status(repo)).operation);

    // The first commit of the repository, from the root.
    try s.call(.@"Git.Reword", repo, reword(a, "Add a first", ""));
    try expectEqualStrings("Add a first\n", try s.git("work", &.{ "log", "--format=%s", "--max-parents=0", "HEAD" }));
    try expectEqualStrings("a.txt\nb.txt\nc.txt\nd.txt\n", try s.git("work", &.{ "ls-tree", "--name-only", "HEAD" }));

    // HEAD's message is amended over changes, added and not, which stay as they are.
    try s.write("work/a.txt", "a, changed\n");
    try s.write("work/e.txt", "e\n");
    _ = try s.git("work", &.{ "add", "e.txt" });
    const parent = try revParse(s, "work", "HEAD~1");
    try s.call(.@"Git.Reword", repo, reword(try revParse(s, "work", "HEAD"), "Add d last", "Why"));
    const amended = try s.git("work", &.{ "log", "-1", "--format=%B" });
    try expectEqualStrings("Add d last\n\nWhy", std.mem.trimEnd(u8, amended, "\n"));
    try expectEqualStrings(parent, try revParse(s, "work", "HEAD~1"));
    try expectEqualStrings("d.txt\n", try s.git("work", &.{ "show", "--format=", "--name-only", "HEAD" }));
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "e.txt", .kind = .added },
    }, (try s.status(repo)).changes);
    try expectEqualStrings(" M a.txt\nA  e.txt\n", try s.git("work", &.{ "status", "--short" }));

    // An older commit over those changes: git refuses, and nothing changes.
    const head = try revParse(s, "work", "HEAD");
    const refused = try s.expectFailure(.@"Git.Reword", repo, reword(parent, "Add c again", ""));
    try expectSays(refused, "cannot rebase");
    try expectEqualStrings(head, try revParse(s, "work", "HEAD"));
    _ = try s.git("work", &.{ "reset", "--quiet", "--hard" });

    // What is not reworded: a blank summary, a commit of no history of the branch.
    const unnamed = try s.expectFailure(.@"Git.Reword", repo, reword(b, " \n", "Why"));
    try expect(std.mem.find(u8, unnamed, "no summary") != null);
    _ = try s.expectFailure(.@"Git.Reword", repo, reword("0000000000", "Nowhere", ""));
    _ = try s.expectFailure(.@"Git.Reword", repo, reword("--root", "Nowhere", ""));
    try expectEqualStrings(head, try revParse(s, "work", "HEAD"));
}

test "a reword a hook refuses waits as a rebase at its commit, and HEAD's changes nothing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try fourCommits(s);
    const head = try revParse(s, "work", "HEAD");
    try writeHook(s, "commit-msg", "echo 'the hook says no' >&2\nexit 1\n");

    // HEAD's amend is refused, and its message stays.
    const amend = try s.expectFailure(.@"Git.Reword", repo, reword(head, "Add d again", ""));
    try expectSays(amend, "the hook says no");
    try expectEqualStrings(head, try revParse(s, "work", "HEAD"));
    try expectEqual(null, (try s.status(repo)).operation);

    // An older commit's: the rebase took the commit as it is and waits there, as a squash's whose
    // message a hook refuses; given up, the branch is as it was.
    const older = try s.expectFailure(.@"Git.Reword", repo, reword(try revParse(s, "work", "HEAD~2"), "B", ""));
    try expectSays(older, "the hook says no");
    const stopped = try s.status(repo);
    try expectEqual(.rebase, stopped.operation.?);
    try expectEqual(0, stopped.conflicts.len);
    try s.call(.@"Git.Abort", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
    try expectEqualStrings(head, try revParse(s, "work", "HEAD"));
    try expectEqualStrings("Add d\nAdd c\nAdd b\nAdd a\n", try summaries(s, "work"));
}

// ---- picked lines ----

/// The diff of `path` in the working tree of `repo`, with the changed lines whose text is one of
/// `texts` picked, as a gutter picks them.
fn picking(s: *Sandbox, repo: []const u8, path: []const u8, texts: []const []const u8) !struct {
    hunks: []const t.DiffHunk,
    picks: []const bool,
} {
    const diff = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = path } }));
    const all = app_lines.flat(s.arena(), diff.hunks);
    const picks = try s.arena().alloc(bool, all.len);
    for (all, picks) |line, *pick| {
        pick.* = false;
        if (line.kind == .context) continue;
        for (texts) |text| if (std.mem.eql(u8, text, line.text)) {
            pick.* = true;
        };
    }
    return .{ .hunks = diff.hunks, .picks = picks };
}

/// The patch that adds the lines `texts` of `path` to the index.
fn toStage(s: *Sandbox, repo: []const u8, path: []const u8, texts: []const []const u8) !t.FilePatch {
    const read = try picking(s, repo, path, texts);
    return .{ .path = path, .hunks = app_lines.stagePatch(s.arena(), read.hunks, read.picks) };
}

/// The patch that takes the lines `texts` of `path` back out of the working tree.
fn toDiscard(s: *Sandbox, repo: []const u8, path: []const u8, texts: []const []const u8) !t.FilePatch {
    const read = try picking(s, repo, path, texts);
    return .{ .path = path, .hunks = app_lines.discardPatch(s.arena(), read.hunks, read.picks) };
}

/// Takes the lines `texts` of `path` back out of the working tree of `repo`.
fn discardLines(s: *Sandbox, repo: []const u8, path: []const u8, texts: []const []const u8) !void {
    try s.call(.@"Git.Apply", repo, .{ .files = &.{try toDiscard(s, repo, path, texts)}, .action = .discard });
}

/// The lines of `ten_lines` with a line changed, one added and one removed near the start, and one
/// changed near the end: two hunks.
const edited_lines = "1\ntwo\n3\n2b\n4\n6\n7\n8\n9\n10\n11\n12\n13\n14\n15\n16\n17\neighteen\n19\n20\n";

test "a commit takes the picked lines of a file, in a hunk and across hunks, and the others stay changes" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", ten_lines, "Add a");
    try s.write("work/a.txt", edited_lines);
    const diff = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "a.txt" } }));
    try expectEqual(2, diff.hunks.len);

    // In the first hunk an added line in the middle of it and a removed one, not the changed
    // line before them; in the second hunk the changed line, both its sides.
    const patch = try toStage(s, repo, "a.txt", &.{ "2b", "5", "18", "eighteen" });
    try s.call(.@"Git.ResetIndex", repo, .{});
    try s.call(.@"Git.Apply", repo, .{ .files = &.{patch}, .action = .stage });
    try s.call(.@"Git.Commit", repo, message("Part of a"));
    try expectEqualStrings(
        "1\n2\n3\n2b\n4\n6\n7\n8\n9\n10\n11\n12\n13\n14\n15\n16\n17\neighteen\n19\n20\n",
        try s.git("work", &.{ "show", "HEAD:a.txt" }),
    );
    // The working tree is as it was, and the line left out is its only change; the index holds
    // the commit.
    try expectEqualStrings(edited_lines, try s.read("work/a.txt"));
    const after = try s.status(repo);
    try expectChanges(&.{.{ .path = "a.txt", .kind = .modified }}, after.changes);
    try expectEqualStrings("", try s.git("work", &.{ "diff", "--cached" }));
    const left = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "a.txt" } }));
    try expectEqual(1, left.hunks.len);
    try expectEqualStrings("@@ -1,5 +1,5 @@", left.hunks[0].header);
}

test "a commit takes picked lines of a new file, of one without its last line break and of CRLF lines" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "end.txt", "a\nb", "Add end");
    try s.commitFile("work", "crlf.txt", "one\r\ntwo\r\nthree\r\n", "Add crlf");
    try s.write("work/end.txt", "a\nB\nc");
    try s.write("work/crlf.txt", "one\r\nTWO\r\nthree\r\nfour\r\n");
    try s.write("work/new \"file\".txt", "x\ny\nz\n");

    const patches = [_]t.FilePatch{
        try toStage(s, repo, "end.txt", &.{"c"}),
        try toStage(s, repo, "crlf.txt", &.{"four\r"}),
        try toStage(s, repo, "new \"file\".txt", &.{ "x", "z" }),
    };
    try s.call(.@"Git.ResetIndex", repo, .{});
    try s.call(.@"Git.Apply", repo, .{ .files = &patches, .action = .stage });
    try s.call(.@"Git.Commit", repo, message("Some lines"));
    // "b" is kept, and needs a break once "c" follows it.
    try expectEqualStrings("a\nb\nc", try s.git("work", &.{ "show", "HEAD:end.txt" }));
    try expectEqualStrings("one\r\ntwo\r\nthree\r\nfour\r\n", try s.git("work", &.{ "show", "HEAD:crlf.txt" }));
    try expectEqualStrings("x\nz\n", try s.git("work", &.{ "show", "HEAD:new \"file\".txt" }));
    try expectEqualStrings("", try s.git("work", &.{ "diff", "--cached" }));
    try expectChanges(&.{
        .{ .path = "crlf.txt", .kind = .modified },
        .{ .path = "end.txt", .kind = .modified },
        .{ .path = "new \"file\".txt", .kind = .modified },
    }, (try s.status(repo)).changes);
    try expectEqualStrings("a\nB\nc", try s.read("work/end.txt"));

    // An amend takes picked lines the same way.
    var amend = message("More lines");
    amend.amend = true;
    const more = try toStage(s, repo, "new \"file\".txt", &.{"y"});
    try s.call(.@"Git.ResetIndex", repo, .{});
    try s.call(.@"Git.Apply", repo, .{ .files = &.{more}, .action = .stage });
    try s.call(.@"Git.Commit", repo, amend);
    try expectEqualStrings("x\ny\nz\n", try s.git("work", &.{ "show", "HEAD:new \"file\".txt" }));
    const amended = try s.status(repo);
    try expectEqual(3, amended.totalCommits);
    try expectEqualStrings("More lines", amended.commits[0].summary);
}

test "a discard takes picked lines back out of the working tree, and leaves the others and the index" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", ten_lines, "Add a");
    try s.write("work/a.txt", edited_lines);
    try s.write("work/new.txt", "x\ny\nz\n");

    // The added line in the middle of the first hunk, and the removed line after it, which comes back.
    try discardLines(s, repo, "a.txt", &.{ "2b", "5" });
    try expectEqualStrings(
        "1\ntwo\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n14\n15\n16\n17\neighteen\n19\n20\n",
        try s.read("work/a.txt"),
    );
    // A line of a file git doesn't track.
    try discardLines(s, repo, "new.txt", &.{"y"});
    try expectEqualStrings("x\nz\n", try s.read("work/new.txt"));
    try expectEqualStrings("", try s.git("work", &.{ "diff", "--cached" }));
    try expectChanges(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "new.txt", .kind = .untracked },
    }, (try s.status(repo)).changes);

    // A file without its last line break: the added last line goes, and the line before it keeps
    // the break it got.
    try s.commitFile("work", "end.txt", "a\nb", "Add end");
    try s.write("work/end.txt", "a\nB\nc");
    try discardLines(s, repo, "end.txt", &.{"c"});
    try expectEqualStrings("a\nB\n", try s.read("work/end.txt"));
}

test "a patch whose lines a file no longer has is refused, and leaves the index and the working tree" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", ten_lines, "Add a");
    try s.write("work/a.txt", edited_lines);
    const patch = try toStage(s, repo, "a.txt", &.{"2b"});
    const back = try toDiscard(s, repo, "a.txt", &.{"2b"});
    // The last commit and the working tree change behind the diff's back.
    try s.commitFile("work", "a.txt", "other\n", "Replace a");
    try s.call(.@"Git.ResetIndex", repo, .{});
    const cause = try s.expectFailure(.@"Git.Apply", repo, .{ .files = &.{patch}, .action = .stage });
    try expect(std.mem.find(u8, cause, "patch does not apply") != null);
    _ = try s.expectFailure(.@"Git.Apply", repo, .{ .files = &.{back}, .action = .discard });
    try expectEqualStrings("other\n", try s.read("work/a.txt"));
    try expectEqualStrings("", try s.git("work", &.{ "diff", "--cached" }));
    // Nothing of the patch is left in the git folder.
    try expect(!try s.exists("work/.git/GITDESK_PATCH"));
}

test "a diff with a line that is not UTF-8 says so, and the patch of its replaced text doesn't apply" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "one\ncaf\xe9\n", "Add a");
    try s.write("work/a.txt", "one\ncaf\xe9\nmore\n");
    const working: t.DiffRequest = plainDiff(.{ .working = .{ .path = "a.txt" } });
    const diff = try s.call(.@"Git.Diff", repo, working);
    try expect(diff.notUtf8);
    try expectEqualStrings("caf\u{FFFD}", diff.hunks[0].lines[1].text);
    // Why no line of it is picked (docs/adr/index.md#0150).
    const patch: t.FilePatch = .{ .path = "a.txt", .hunks = diff.hunks };
    _ = try s.expectFailure(.@"Git.Apply", repo, .{ .files = &.{patch}, .action = .stage });
    // A file of UTF-8 lines says nothing.
    try s.write("work/a.txt", "one\ncaf\xe9\n");
    try s.commitFile("work", "b.txt", "caf\u{e9}\n", "Add b");
    try s.write("work/b.txt", "caf\u{e9}\nmore\n");
    try expect(!(try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "b.txt" } }))).notUtf8);
}

// ---- the colours of a diff (docs/adr/0288-the-diff-is-coloured-by-its-language.md) ----

/// Whether a span of `line` is of `scope` and holds `text` exactly.
fn coloured(line: t.DiffLine, scope: t.SyntaxScope, text: []const u8) bool {
    for (line.syntax) |s| {
        if (s.scope == scope and std.mem.eql(u8, line.text[s.span.start..s.span.end], text)) return true;
    }
    return false;
}

const typescript = "// a comment\nconst a = \"one\";\nfunction f() {\n  return 1;\n}\n";

/// Expects the lines of the diff of `typescript` changed on its second line: a comment of
/// context, the line removed and the line added, each with its colours.
fn expectColouredChange(diff: t.LoadedDiff) !void {
    try expectEqual(1, diff.hunks.len);
    const lines = diff.hunks[0].lines;
    try expectEqual(.{ .context, .removed, .added }, .{ lines[0].kind, lines[1].kind, lines[2].kind });
    try expect(coloured(lines[0], .comment, "// a comment"));
    try expect(coloured(lines[1], .keyword, "const") and coloured(lines[1], .string, "\"one\""));
    try expect(coloured(lines[2], .keyword, "let") and coloured(lines[2], .string, "\"two\""));
    try expect(coloured(lines[3], .keyword, "function") and coloured(lines[3], .function, "f"));
}

test "syntax: a diff's lines carry their language's colours, in the working tree, a commit and the stash" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.ts", typescript, "Add a");
    const changed = "// a comment\nlet a = \"two\";\nfunction f() {\n  return 1;\n}\n";
    try s.write("work/a.ts", changed);
    try expectColouredChange(try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "a.ts" } })));
    // The whole file, as the diff grown to it shows it.
    try expectColouredChange(try s.call(.@"Git.Diff", repo, wholeDiff(.{ .working = .{ .path = "a.ts" } })));

    // A file new in the index is added whole, with the new file's colours.
    try s.write("work/b.zig", "const x = 1;\n");
    _ = try s.git("work", &.{ "add", "--", "b.zig" });
    const staged = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "b.zig" } }));
    try expect(coloured(staged.hunks[0].lines[0], .keyword, "const"));
    try expect(coloured(staged.hunks[0].lines[0], .constant, "1"));

    // A commit's file: the old side and the new are its blobs.
    _ = try s.git("work", &.{ "commit", "--quiet", "-am", "Change a" });
    const sha = std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    const of_commit: t.DiffOf = .{ .commit = .{ .shas = &.{sha}, .path = "a.ts" } };
    try expectColouredChange(try s.call(.@"Git.Diff", repo, plainDiff(of_commit)));

    // The stash's file.
    _ = try s.git("work", &.{ "reset", "--quiet", "--hard", "HEAD~1" });
    try s.write("work/a.ts", changed);
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try expectColouredChange(try s.call(.@"Git.Diff", repo, plainDiff(.{ .stash = .{ .path = "a.ts" } })));

    // A diff that only adds colours its lines of context by the new file.
    try s.write("work/a.ts", typescript ++ "// more\n");
    const added = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "a.ts" } }));
    const last = added.hunks[0].lines;
    try expect(coloured(last[last.len - 1], .comment, "// more"));
    try expect(coloured(last[0], .keyword, "function"));
}

test "syntax: a file of no language known, not UTF-8 or binary has no colours" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "notes.unknown", "// one\n", "Add notes");
    try s.write("work/notes.unknown", "// two\n");
    const unknown = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "notes.unknown" } }));
    for (unknown.hunks[0].lines) |line| try expectEqual(0, line.syntax.len);
    try s.commitFile("work", "latin.ts", "// caf\xe9\nconst a = 1;\n", "Add latin");
    try s.write("work/latin.ts", "// caf\xe9\nconst a = 2;\n");
    const latin = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "latin.ts" } }));
    try expect(latin.notUtf8);
    for (latin.hunks[0].lines) |line| try expectEqual(0, line.syntax.len);
    try s.write("work/image.ts", "\x00\x01const\x00");
    const binary = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "image.ts" } }));
    try expectEqual(.binary, binary.content);
    try expectEqual(0, binary.hunks.len);
}

test "syntax: a line far past a file's first MiB has colours, one past the time to colour it none" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    // A hundred thousand lines, some 3 MB, the last changed: each side is tokenised anew near it.
    const a = std.testing.allocator;
    var long: std.ArrayList(u8) = .empty;
    defer long.deinit(a);
    for (0..100_000) |i| try long.print(a, "const a{d} = \"filler\";\n", .{i});
    try s.commitFile("work", "long.ts", long.items, "Add long");
    const end = std.mem.findScalarLast(u8, long.items[0 .. long.items.len - 1], '\n').? + 1;
    try s.write("work/long.ts", try std.mem.concat(s.arena(), u8, &.{ long.items[0..end], "let last = 1;\n" }));
    // The time is not what this part tries.
    s.executors.shared.syntax_budget = .fromSeconds(60);
    const past = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "long.ts" } }));
    const changed = past.hunks[0].lines;
    const removed = changed[changed.len - 2];
    const added = changed[changed.len - 1];
    try expectEqual(.{ .removed, .added }, .{ removed.kind, added.kind });
    try expect(coloured(removed, .keyword, "const") and coloured(removed, .string, "\"filler\""));
    try expect(coloured(added, .keyword, "let"));
    try expect(coloured(changed[0], .keyword, "const"));

    // Two hundred lines, the last one changed: no time leaves it without colours, the first one
    // still has them where it was reached.
    var many: std.ArrayList(u8) = .empty;
    defer many.deinit(a);
    for (0..200) |i| try many.print(a, "const a{d} = \"{d}\";\n", .{ i, i });
    try s.commitFile("work", "many.ts", many.items, "Add many");
    try many.appendSlice(a, "const last = 1;\n");
    try s.write("work/many.ts", many.items);
    s.executors.shared.syntax_budget = .zero;
    const cut = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "many.ts" } }));
    for (cut.hunks[0].lines) |line| try expectEqual(0, line.syntax.len);
    s.executors.shared.syntax_budget = .fromSeconds(60);
    const whole = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "many.ts" } }));
    const lines = whole.hunks[0].lines;
    try expect(coloured(lines[lines.len - 1], .keyword, "const"));
}

// ---- repositories of sha256 ----

test "in a repository of sha256, a file of a branch without a commit is diffed against the empty tree" {
    const s = try Sandbox.create();
    defer s.destroy();
    try std.Io.Dir.cwd().createDirPath(s.io, try s.path("wide"));
    var init: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = try s.path("wide"),
        .env = &s.harness_env,
    };
    // A git that can't make one is skipped.
    if (!try init.succeeds(&.{ "init", "--quiet", "--object-format=sha256" })) return error.SkipZigTest;
    const repo = try s.path("wide");
    try expectEqualStrings("sha256\n", try s.git("wide", &.{ "rev-parse", "--show-object-format" }));
    try s.write("wide/a.txt", "1\n2\n");
    const diff = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = "a.txt" } }));
    try expectEqual(1, diff.hunks.len);
    try expectEqualStrings("@@ -0,0 +1,2 @@", diff.hunks[0].header);
    try expectEqual(.added, diff.hunks[0].lines[1].kind);
    const whole = try s.call(.@"Git.Diff", repo, wholeDiff(.{ .working = .{ .path = "a.txt" } }));
    try expectEqual(2, whole.hunks[0].lines.len);
}

// ---- failures whose cause lasts (docs/adr/index.md#0165) ----

test "a git that can't be started is Git.Missing: a file that doesn't run, or a folder, in a repository too" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("plain/git", "not a program\n");
    s.git_program = try s.path("plain/git");
    try s.restart();
    _ = try s.expectError(.@"Git.Version", .@"Git.Missing", null, {});
    _ = try s.expectError(.@"Git.Status", .@"Git.Missing", null, .{ .worktree = repo, .repository = repo });
    try std.Io.Dir.cwd().createDirPath(s.io, try s.path("folder/git"));
    s.git_program = try s.path("folder/git");
    try s.restart();
    _ = try s.expectError(.@"Git.Identity", .@"Git.Missing", null, {});
    _ = try s.expectError(.@"Git.Commit", .@"Git.Missing", repo, message("First"));
}

test "a command that writes the index fails as Repository.Locked while another git holds its lock" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    try s.write("work/a.txt", "changed\n");
    try s.write("work/.git/index.lock", "");
    const said = try s.expectError(.@"Git.Add", .@"Repository.Locked", repo, .{ .paths = &.{"a.txt"} });
    try expect(std.mem.find(u8, said, "index.lock") != null);
    var allowed = message("Empty");
    allowed.allowEmpty = true;
    _ = try s.expectError(.@"Git.Commit", .@"Repository.Locked", repo, allowed);
    _ = try s.expectError(.@"Git.Switch", .@"Repository.Locked", repo, .{ .branch = "main" });
    // What takes no lock of the index works on, and a command that fails for another reason while
    // the lock is held, in GitDesk's own words, is what it is: a push without a remote.
    try s.call(.@"Git.Branch", repo, .{ .name = "topic", .from = null });
    _ = try s.status(repo);
    _ = try s.expectFailure(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain });
    // Once the lock is gone, the command works.
    try s.remove("work/.git/index.lock");
    try s.call(.@"Git.Add", repo, .{ .paths = &.{"a.txt"} });
}

test "a linked worktree's lock is in its own git folder, and locks that worktree alone" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    _ = try s.git("work", &.{ "branch", "topic" });
    const tree = try s.path("trees/topic");
    try s.call(.@"Git.WorktreeAdd", repo, .{ .path = tree, .branch = "topic" });
    try s.write("work/.git/worktrees/topic/index.lock", "");
    var allowed = message("Empty");
    allowed.allowEmpty = true;
    _ = try s.expectError(.@"Git.Commit", .@"Repository.Locked", tree, allowed);
    try s.call(.@"Git.Commit", repo, allowed);
}

test "a repository whose folder is gone, or holds no repository, is Repository.Missing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    try s.remove("work/.git");
    _ = try s.expectError(.@"Git.Status", .@"Repository.Missing", null, .{ .worktree = repo, .repository = repo });
    _ = try s.expectError(.@"Git.Add", .@"Repository.Missing", repo, .{ .paths = &.{"a.txt"} });
    try s.remove("work");
    _ = try s.expectError(.@"Git.Status", .@"Repository.Missing", null, .{ .worktree = repo, .repository = repo });
    _ = try s.expectError(.@"Git.Commit", .@"Repository.Missing", repo, message("Second"));
    _ = try s.expectError(.@"File.Write", .@"Repository.Missing", repo, .{ .path = "b.txt", .text = "b\n" });
    // A linked worktree whose repository is gone holds none either.
    const main = try s.init("main");
    try s.commitFile("main", "a.txt", "a\n", "First");
    _ = try s.git("main", &.{ "branch", "topic" });
    const tree = try s.path("trees/topic");
    try s.call(.@"Git.WorktreeAdd", main, .{ .path = tree, .branch = "topic" });
    try s.remove("main");
    _ = try s.expectError(.@"Git.Status", .@"Repository.Missing", null, .{ .worktree = tree, .repository = tree });
}

test "a repository in a folder whose name holds a colon, once gone, is missing and not the one around it" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("outer");
    try s.commitFile("outer", "a.txt", "a\n", "Outer");
    // `GIT_CEILING_DIRECTORIES` is a list split at a colon: it can't name the folder around this
    // repository.
    const repo = try s.init("outer/a:b/work");
    try s.commitFile("outer/a:b/work", "w.txt", "w\n", "Work");
    try expectEqualStrings("Work", (try s.status(repo)).commits[0].summary);

    try s.remove("outer/a:b/work/.git");
    _ = try s.expectError(.@"Git.Status", .@"Repository.Missing", null, sandbox.readIn(repo));
    _ = try s.expectError(.@"Git.Add", .@"Repository.Missing", repo, .{ .paths = &.{"w.txt"} });
    const page: t.HistoryPage = .{ .from = "HEAD", .offset = 0, .limit = 10 };
    _ = try s.expectError(.@"Git.Log", .@"Repository.Missing", repo, page);
    // Nothing was added to the repository around it.
    try expectEqualStrings("", try s.git("outer", &.{ "diff", "--cached", "--name-only" }));
    // A new repository there is made all the same.
    const made = try s.call(.@"Git.Init", null, .{ .path = try s.path("outer/c:d/new") });
    try expectEqualStrings(try s.path("outer/c:d/new"), made.path);
}

test "a command that talks to a remote whose folder is gone is Remote.Failed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    const origin = try s.path("origin.git");
    _ = try s.git("work", &.{ "push", "--quiet", "origin", "main:topic" });
    _ = try s.git("work", &.{ "branch", "--quiet", "--track", "topic", "origin/topic" });
    const main: t.FetchRequest = .{ .branch = "main" };
    const deletion: t.DeleteBranchRequest = .{ .branch = "topic", .deleteRemote = true };

    // The remote's folder is gone: each command that talks to it fails.
    try s.remove("origin.git");
    const said = try s.expectError(.@"Git.Fetch", .@"Remote.Failed", repo, main);
    try expectSays(said, "origin.git' does not appear to be a git repository");
    _ = try s.expectError(.@"Git.Pull", .@"Remote.Failed", repo, main);
    _ = try s.expectError(.@"Git.Push", .@"Remote.Failed", repo, .{ .branch = "main", .kind = .plain });
    _ = try s.expectError(.@"Git.BranchDelete", .@"Remote.Failed", repo, deletion);
    const copy = try s.path("copy");
    _ = try s.expectError(.@"Git.Clone", .@"Remote.Failed", copy, .{ .source = origin, .path = copy });
    try expect(!try s.exists("copy"));
    // What fails before git talks to it is no failure of the remote: a branch without a commit to
    // push, and a folder to clone into that holds something.
    _ = try s.git("work", &.{ "switch", "--quiet", "--orphan", "empty" });
    _ = try s.expectFailure(.@"Git.Push", repo, .{ .branch = "empty", .kind = .plain });
    _ = try s.expectFailure(.@"Git.Clone", repo, .{ .source = origin, .path = repo });
}

test "a pull is a fetch, then a merge: the merge another git's lock fails comes after the fetch" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    try s.commitFile("other", "b.txt", "b\n", "Second");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    try s.commitFile("work", "c.txt", "c\n", "Third");

    try s.write("work/.git/index.lock", "");
    _ = try s.expectError(.@"Git.Pull", .@"Repository.Locked", repo, .{ .branch = "main" });
    // The fetch happened: the remote's commit is known, and not merged.
    const fetched = try s.status(repo);
    try expectEqual(.{ 1, 1 }, .{ fetched.ahead, fetched.behind });
    try s.remove("work/.git/index.lock");

    // The merge is that of `git pull`, with its message.
    try s.call(.@"Git.Pull", repo, .{ .branch = "main" });
    const merged = try s.status(repo);
    try expectEqual(.{ 2, 0 }, .{ merged.ahead, merged.behind });
    try expect(std.mem.startsWith(u8, merged.commits[0].summary, "Merge branch 'main' of "));

    // A branch without an upstream, and HEAD on no branch, have nothing to pull, once fetched.
    _ = try s.git("work", &.{ "switch", "--quiet", "--create", "alone" });
    const alone = try s.expectFailure(.@"Git.Pull", repo, .{ .branch = "alone" });
    try expectEqualStrings("alone has no upstream on origin to pull from", alone);
    _ = try s.git("work", &.{ "switch", "--quiet", "--detach" });
    const detached = try s.expectFailure(.@"Git.Pull", repo, .{ .branch = "HEAD" });
    try expectEqualStrings("HEAD is on no branch: there is no branch to pull into", detached);
}

test "a pull rebases where git's config asks for it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    try s.commitFile("other", "b.txt", "b\n", "Second");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    try s.commitFile("work", "c.txt", "c\n", "Third");
    _ = try s.git("work", &.{ "config", "pull.rebase", "true" });
    try s.call(.@"Git.Pull", repo, .{ .branch = "main" });
    const rebased = try s.status(repo);
    try expectEqual(.{ 1, 0 }, .{ rebased.ahead, rebased.behind });
    try expectEqualStrings("Third", rebased.commits[0].summary);
    try expectEqualStrings("Second", rebased.commits[1].summary);
}

test "a pull rebases as the current branch's config says where a tag has the branch's name" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main:foo" });
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    _ = try s.git("work", &.{ "switch", "--quiet", "foo" });
    // git's short name of the branch is then `heads/foo`.
    _ = try s.git("work", &.{ "tag", "foo" });
    _ = try s.git("work", &.{ "config", "branch.foo.rebase", "true" });
    try s.commitFile("other", "b.txt", "b\n", "Second");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main:foo" });
    try s.commitFile("work", "c.txt", "c\n", "Third");

    try s.call(.@"Git.Pull", repo, .{ .branch = "foo" });
    const rebased = try s.status(repo);
    try expectEqualStrings("foo", rebased.branch);
    try expectEqual(.{ 1, 0 }, .{ rebased.ahead, rebased.behind });
    try expectEqualStrings("Third", rebased.commits[0].summary);
    try expect(!rebased.commits[0].merge);
    try expectEqualStrings("Second", rebased.commits[1].summary);
}

/// Pulls `repo`, which the sandbox `s` holds, and returns the changes in the way of its merge.
fn pullInTheWay(s: *Sandbox, repo: []const u8) ![]const []const u8 {
    const ended = try s.runAsked(.@"Git.Pull", s.job(.@"Git.Pull", repo, .{ .branch = "main" }));
    try expectEqual(null, ended.prompt);
    return ended.inTheWay;
}

test "a pull that merges tells the changes in the way of its merge, and merges nothing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{
        .{ .file = "a.txt", .data = "a\n", .summary = "First" },
        .{ .file = "u.txt", .data = "u\n", .summary = "Untouched" },
    });
    // A fast-forward: theirs changes a.txt and adds dir/b.txt.
    try s.commitFile("other", "a.txt", "theirs\n", "Theirs");
    try s.commitFile("other", "dir/b.txt", "b\n", "Add b");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });

    // A change of a file the merge writes, an untracked file where it writes a folder, and a change in
    // the index of a file it doesn't write, which a fast-forward carries.
    try s.write("work/a.txt", "mine\n");
    try s.write("work/dir", "a file where theirs has a folder\n");
    try s.write("work/u.txt", "staged\n");
    _ = try s.git("work", &.{ "add", "u.txt" });
    const in_the_way = try pullInTheWay(s, repo);
    try expectEqual(2, in_the_way.len);
    try expectEqualStrings("a.txt", in_the_way[0]);
    try expectEqualStrings("dir", in_the_way[1]);
    // It fetched, and merged nothing.
    const fetched = try s.status(repo);
    try expectEqual(.{ 0, 2 }, .{ fetched.ahead, fetched.behind });
    try expectEqualStrings("mine\n", try s.read("work/a.txt"));

    // Nothing in the way: it fast-forwards over the change in the index.
    try s.remove("work/dir");
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "a.txt" });
    try s.call(.@"Git.Pull", repo, .{ .branch = "main" });
    try expectEqual(.{ 0, 0 }, .{ (try s.status(repo)).ahead, (try s.status(repo)).behind });

    // A merge that writes a commit is refused over any change in the index, and a change of a file
    // it doesn't write is not in its way.
    try s.commitFile("other", "a.txt", "again\n", "Again");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    _ = try s.git("work", &.{ "commit", "--quiet", "--message", "Ours" });
    try s.write("work/u.txt", "staged again\n");
    _ = try s.git("work", &.{ "add", "u.txt" });
    const staged = try pullInTheWay(s, repo);
    try expectEqual(1, staged.len);
    try expectEqualStrings("u.txt", staged[0]);
    _ = try s.git("work", &.{ "reset", "--quiet" });
    try s.call(.@"Git.Pull", repo, .{ .branch = "main" });
    const merged = try s.status(repo);
    try expectEqual(.{ 2, 0 }, .{ merged.ahead, merged.behind });
    try expectEqualStrings("staged again\n", try s.read("work/u.txt"));

    // Stashed first, as GitDesk's pull over changes in the way does, it merges; the change comes
    // back over what the merge wrote at its path, as a conflict.
    try s.commitFile("other", "a.txt", "last\n", "Last");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    try s.write("work/a.txt", "mine again\n");
    const again = try pullInTheWay(s, repo);
    try expectEqual(1, again.len);
    try expectEqualStrings("a.txt", again[0]);
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try s.call(.@"Git.Pull", repo, .{ .branch = "main" });
    try expectEqual(0, (try s.status(repo)).behind);
    _ = try s.expectFailure(.@"Git.StashPop", repo, {});
    try expectEqualStrings("a.txt", (try s.status(repo)).conflicts[0].path);
}

test "the status says a pull rebases as the branch's config, else pull.rebase, says, and git refuses it over changes" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    try s.commitFile("other", "b.txt", "b\n", "Second");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    try s.commitFile("work", "c.txt", "c\n", "Third");
    try expect(!(try s.status(repo)).pullRebases); // git's config says nothing: a merge

    // The branch's own key wins over pull.rebase, either way, as git reads them.
    _ = try s.git("work", &.{ "config", "pull.rebase", "false" });
    _ = try s.git("work", &.{ "config", "branch.main.rebase", "true" });
    try expect((try s.status(repo)).pullRebases);
    _ = try s.git("work", &.{ "config", "pull.rebase", "merges" });
    _ = try s.git("work", &.{ "config", "branch.main.rebase", "false" });
    try expect(!(try s.status(repo)).pullRebases);
    _ = try s.git("work", &.{ "config", "--unset", "branch.main.rebase" });
    try expect((try s.status(repo)).pullRebases);
    // git's rebase stashes the changes itself where rebase.autoStash says so.
    _ = try s.git("work", &.{ "config", "rebase.autoStash", "true" });
    try expect(!(try s.status(repo)).pullRebases);
    _ = try s.git("work", &.{ "config", "--unset", "rebase.autoStash" });
    _ = try s.git("work", &.{ "config", "--unset", "pull.rebase" });
    // A key set without a value is true; git can't write one, so it is written in the file.
    try s.write("work/.git/config", try std.mem.concat(s.arena(), u8, &.{
        try s.read("work/.git/config"),
        "[pull]\n\trebase\n",
    }));
    try expect((try s.status(repo)).pullRebases);

    // Over a change of a file git tracks, the rebase of the pull is refused once fetched.
    try s.write("work/a.txt", "changed\n");
    _ = try s.expectFailure(.@"Git.Pull", repo, .{ .branch = "main" });
    try expectEqual(.{ 1, 1 }, .{ (try s.status(repo)).ahead, (try s.status(repo)).behind });
    // Stashed first and restored after, as GitDesk's pull over changes does, it rebases.
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try s.call(.@"Git.Pull", repo, .{ .branch = "main" });
    try s.call(.@"Git.StashPop", repo, {});
    const pulled = try s.status(repo);
    try expectEqual(.{ 1, 0 }, .{ pulled.ahead, pulled.behind });
    try expectEqualStrings("Third", pulled.commits[0].summary);
    try expectEqualStrings("changed\n", try s.read("work/a.txt"));
    try expect(!pulled.stash);

    // On a detached HEAD, a pull rebases nothing.
    _ = try s.git("work", &.{ "stash", "--quiet" });
    _ = try s.git("work", &.{ "switch", "--quiet", "--detach" });
    try expect(!(try s.status(repo)).pullRebases);
}

// ---- the area Files ----

test "files: the tree of HEAD lists every file of every folder, by kind, and none before a commit" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const empty = try s.call(.@"Git.Files", repo, .{ .rev = "HEAD" });
    try expectEqual(null, empty.commit);
    try expectEqual(0, empty.entries.len);
    try s.commitFile("work", "a b.txt", "a\n", "First");
    try s.write("work/src/lib/util.ts", "export const one = 1;\n");
    try s.write("work/run.sh", "#!/bin/sh\n");
    _ = try s.git("work", &.{ "update-index", "--add", "--chmod=+x", "--", "run.sh" });
    _ = try s.git("work", &.{ "add", "--", "src" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Second" });
    // A file of the working tree that is not committed is none of HEAD's.
    try s.write("work/new.txt", "new\n");

    const read = try s.call(.@"Git.Files", repo, .{ .rev = "HEAD" });
    try expectEqualStrings(try revParse(s, "work", "HEAD"), read.commit.?);
    try expectEqual(3, read.entries.len);
    try expectEqualStrings("a b.txt", read.entries[0].path);
    try expectEqualStrings("run.sh", read.entries[1].path);
    try expectEqual(.executable, read.entries[1].kind);
    try expectEqualStrings("src/lib/util.ts", read.entries[2].path);
    try expectEqual(.file, read.entries[2].kind);
    // An older commit, by its sha.
    const first = try revParse(s, "work", "HEAD~1");
    try expectEqual(1, (try s.call(.@"Git.Files", repo, .{ .rev = first })).entries.len);
    _ = try s.expectFailure(.@"Git.Files", repo, .{ .rev = "0000000000000000000000000000000000000000" });
}

test "files: a file's content is read of the commit, coloured, and a binary, a large and a missing one say so" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.ts", typescript, "Add a");
    const head = try revParse(s, "work", "HEAD");
    // What the working tree has since is none of the commit's.
    try s.write("work/a.ts", "changed\n");

    const read = try s.call(.@"Git.FileContent", repo, .{ .rev = head, .path = "a.ts" });
    try expectEqual(.text, read.content);
    try expectEqual(5, read.lines.len);
    try expectEqualStrings("const a = \"one\";", read.lines[1].text);
    const second: t.DiffLine = .{ .kind = .context, .text = read.lines[1].text, .syntax = read.lines[1].syntax };
    try expect(coloured(second, .keyword, "const") and coloured(second, .string, "\"one\""));

    try s.write("work/b.bin", "a\x00b\n");
    const large = try s.arena().alloc(u8, t.file_limit + 1);
    @memset(large, 'x');
    try s.write("work/c.txt", large);
    try s.write("work/d.txt", "");
    _ = try s.git("work", &.{ "add", "--", "b.bin", "c.txt", "d.txt" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "More" });
    try expectEqual(.binary, (try s.call(.@"Git.FileContent", repo, .{ .rev = "HEAD", .path = "b.bin" })).content);
    try expectEqual(.tooLarge, (try s.call(.@"Git.FileContent", repo, .{ .rev = "HEAD", .path = "c.txt" })).content);
    const empty = try s.call(.@"Git.FileContent", repo, .{ .rev = "HEAD", .path = "d.txt" });
    try expectEqual(.text, empty.content);
    try expectEqual(0, empty.lines.len);
    const gone = try s.call(.@"Git.FileContent", repo, .{ .rev = head, .path = "b.bin" });
    try expectEqual(.missing, gone.content);
}

test "files: the blame names the commit that last changed each line, with its author and summary" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "one\ntwo\nthree\n", "Start");
    const start = try revParse(s, "work", "HEAD");
    try s.commitFile("work", "a.txt", "one\n2\nthree\n", "Change two");
    const change = try revParse(s, "work", "HEAD");

    const read = try s.call(.@"Git.Blame", repo, .{ .rev = change, .path = "a.txt" });
    try expectEqual(3, read.lines.len);
    try expectEqual(2, read.commits.len);
    const first = read.commits[read.lines[0]];
    try expectEqualStrings(start, first.sha);
    try expectEqualStrings("Start", first.summary);
    try expectEqualStrings("Ada Lovelace", first.author.?.name);
    try expect(first.author.?.time > 0);
    try expectEqualStrings(change, read.commits[read.lines[1]].sha);
    try expectEqualStrings("Change two", read.commits[read.lines[1]].summary);
    try expectEqual(read.lines[0], read.lines[2]);
    // Of the older commit, every line is its own.
    const older = try s.call(.@"Git.Blame", repo, .{ .rev = start, .path = "a.txt" });
    try expectEqual(1, older.commits.len);
    try expectEqual(3, older.lines.len);
    // A file the commit doesn't have has no lines.
    try expectEqual(0, (try s.call(.@"Git.Blame", repo, .{ .rev = start, .path = "b.txt" })).lines.len);
}

// ---- submodules ----

/// The global config of the sandbox, with git's `file` protocol allowed for submodules, which
/// git refuses by default since 2.38.1: the submodules of the tests are folders of the sandbox.
fn allowLocalSubmodules(s: *Sandbox) !void {
    const before = s.read(sandbox.global_config) catch "";
    const allowed = try std.mem.concat(s.arena(), u8, &.{ before, "\n[protocol \"file\"]\n\tallow = always\n" });
    try s.write(sandbox.global_config, allowed);
}

/// The sha of HEAD in the folder `name` of the sandbox.
fn headOf(s: *Sandbox, name: []const u8) ![]const u8 {
    return std.mem.trimEnd(u8, try s.git(name, &.{ "rev-parse", "HEAD" }), "\n");
}

test "the status lists the submodules with their state, and a clone, a switch and a pull bring them along" {
    const s = try Sandbox.create();
    defer s.destroy();
    try allowLocalSubmodules(s);
    _ = try s.init("core");
    try s.commitFile("core", "core.txt", "one\n", "Core one");
    const first = try headOf(s, "core");
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    // Without a `.gitmodules` the status lists none.
    try expectEqual(0, (try s.status(repo)).submodules.len);
    _ = try s.git("other", &.{ "submodule", "add", "--quiet", "--", try s.path("core"), "libs/core" });
    _ = try s.git("other", &.{ "commit", "--quiet", "-m", "Add core" });
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });

    // A clone brings the submodule along, at the commit recorded.
    const source = try s.arena().print("file://{s}", .{try s.path("origin.git")});
    const cloned = try s.path("cloned");
    try s.call(.@"Git.Clone", cloned, .{ .source = source, .path = cloned });
    try expectEqualStrings("one\n", try s.read("cloned/libs/core/core.txt"));
    const in_clone = (try s.status(cloned)).submodules;
    try expectEqual(1, in_clone.len);
    try expectEqualStrings("libs/core", in_clone[0].path);
    try expectEqualStrings(first, in_clone[0].sha);
    try expectEqual(.current, in_clone[0].state);

    // A pull that merges brings only those initialized along: a new one is listed, not
    // initialized, with the commit recorded.
    try s.call(.@"Git.Pull", repo, .{ .branch = "main" });
    const pulled = (try s.status(repo)).submodules;
    try expectEqual(1, pulled.len);
    try expectEqual(.notInitialized, pulled[0].state);
    try expectEqualStrings(first, pulled[0].sha);
    // A switch initializes it, as GitHub Desktop's checkout does.
    _ = try s.git("work", &.{ "branch", "topic" });
    try s.call(.@"Git.Switch", repo, .{ .branch = "topic" });
    try expectEqual(.current, (try s.status(repo)).submodules[0].state);
    try expectEqualStrings("one\n", try s.read("work/libs/core/core.txt"));
    try s.call(.@"Git.Switch", repo, .{ .branch = "main" });

    // The submodule moved on in another clone: a pull checks out the commit it records now.
    try s.commitFile("core", "core.txt", "two\n", "Core two");
    const second = try headOf(s, "core");
    _ = try s.git("other/libs/core", &.{ "pull", "--quiet", "origin", "main" });
    _ = try s.git("other", &.{ "commit", "--quiet", "-am", "Core two" });
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    try s.call(.@"Git.Pull", repo, .{ .branch = "main" });
    const moved = (try s.status(repo)).submodules;
    try expectEqual(.current, moved[0].state);
    try expectEqualStrings(second, moved[0].sha);
    try expectEqualStrings("two\n", try s.read("work/libs/core/core.txt"));

    // Another commit checked out in it than the one recorded is told.
    _ = try s.git("work/libs/core", &.{ "switch", "--quiet", "--detach", first });
    const other_commit = (try s.status(repo)).submodules;
    try expectEqual(.newCommits, other_commit[0].state);
    try expectEqualStrings(first, other_commit[0].sha);
}

test "a submodule update clones one not initialized, and a submodule is removed and added again" {
    const s = try Sandbox.create();
    defer s.destroy();
    try allowLocalSubmodules(s);
    _ = try s.init("core");
    try s.commitFile("core", "core.txt", "one\n", "Core one");
    const first = try headOf(s, "core");
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    _ = try s.git("work", &.{ "submodule", "add", "--quiet", "--", try s.path("core"), "libs/core" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Add core" });
    _ = try s.git("work", &.{ "submodule", "deinit", "--quiet", "--", "libs/core" });
    try expectEqual(.notInitialized, (try s.status(repo)).submodules[0].state);

    try s.call(.@"Git.SubmoduleUpdate", repo, .{ .path = "libs/core" });
    try expectEqual(.current, (try s.status(repo)).submodules[0].state);
    try expectEqualStrings("one\n", try s.read("work/libs/core/core.txt"));

    // Another commit checked out in it goes back to the one recorded. The clone of the submodule
    // has no identity of its own.
    try s.identify("work/libs/core");
    try s.commitFile("work/libs/core", "core.txt", "two\n", "Core two");
    try expectEqual(.newCommits, (try s.status(repo)).submodules[0].state);
    try s.call(.@"Git.SubmoduleUpdate", repo, .{ .path = "libs/core" });
    try expectEqual(.current, (try s.status(repo)).submodules[0].state);
    try expectEqualStrings(first, try headOf(s, "work/libs/core"));

    // Added at another path, git clones it there, staged with .gitmodules.
    try s.call(.@"Git.SubmoduleAdd", repo, .{ .url = try s.path("core"), .path = "vendor/core" });
    try expectEqual(2, (try s.status(repo)).submodules.len);
    try expectEqualStrings("one\n", try s.read("work/vendor/core/core.txt"));
    // Removed, it is gone from the folder, the index and .gitmodules, staged.
    try s.call(.@"Git.SubmoduleRemove", repo, .{ .path = "vendor/core" });
    try expectEqual(1, (try s.status(repo)).submodules.len);
    try std.testing.expectError(error.FileNotFound, s.read("work/vendor/core/core.txt"));
    try expectEqual(null, std.mem.indexOf(u8, try s.read("work/.gitmodules"), "vendor/core"));
    // Its repository stays in .git/modules, and git refuses to add one at its path again, with its
    // words, where it would take that repository whatever URL is given.
    const kept_file = try s.git("work", &.{ "--git-dir=.git/modules/vendor/core", "show", "HEAD:core.txt" });
    try expectEqualStrings("one\n", kept_file);
    _ = try s.expectError(.@"Git.SubmoduleAdd", .@"Remote.Failed", repo, .{
        .url = try s.path("core"),
        .path = "vendor/core",
    });

    // A path that is no submodule, as one removed meanwhile, updates nothing, and git says nothing.
    try s.call(.@"Git.SubmoduleUpdate", repo, .{ .path = "a.txt" });
    try expectEqual(.current, (try s.status(repo)).submodules[0].state);
}

test "discarding a submodule's change checks out the commit recorded in it" {
    const s = try Sandbox.create();
    defer s.destroy();
    try allowLocalSubmodules(s);
    _ = try s.init("core");
    try s.commitFile("core", "core.txt", "one\n", "Core one");
    const first = try headOf(s, "core");
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "First");
    _ = try s.git("work", &.{ "submodule", "add", "--quiet", "--", try s.path("core"), "libs/core" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Add core" });

    // Another commit in it, the change of the file it is: the discard of the file goes back. The
    // clone of the submodule has no identity of its own.
    try s.identify("work/libs/core");
    try s.commitFile("work/libs/core", "core.txt", "two\n", "Core two");
    try expectEqual(.newCommits, (try s.status(repo)).submodules[0].state);
    try s.call(.@"Git.ResetIndex", repo, .{ .path = "libs/core" });
    try s.call(.@"Git.RestoreFile", repo, .{ .path = "libs/core" });
    try expectEqualStrings(first, try headOf(s, "work/libs/core"));
    try expectEqualStrings("one\n", try s.read("work/libs/core/core.txt"));
    try expectEqual(0, (try s.status(repo)).changes.len);

    // Staged, the same.
    _ = try s.git("work/libs/core", &.{ "switch", "--quiet", "--detach", "HEAD@{1}" });
    _ = try s.git("work", &.{ "add", "--", "libs/core" });
    try s.call(.@"Git.ResetIndex", repo, .{ .path = "libs/core" });
    try s.call(.@"Git.RestoreFile", repo, .{ .path = "libs/core" });
    try expectEqualStrings(first, try headOf(s, "work/libs/core"));
    try expectEqual(0, (try s.status(repo)).changes.len);

    // All changes discarded: the submodule's commit and the changes of its working tree.
    _ = try s.git("work/libs/core", &.{ "switch", "--quiet", "--detach", "HEAD@{1}" });
    try s.write("work/libs/core/core.txt", "changed\n");
    try s.write("work/a.txt", "changed\n");
    try s.call(.@"Git.ResetHard", repo, {});
    try s.call(.@"Git.Clean", repo, .{});
    try expectEqualStrings(first, try headOf(s, "work/libs/core"));
    try expectEqualStrings("one\n", try s.read("work/libs/core/core.txt"));
    try expectEqual(0, (try s.status(repo)).changes.len);
}

// ---- Git LFS ----

/// The repository `name`, whose files `*.bin` are stored with Git LFS, set up by the harness with
/// its git-lfs, with one of them committed; null, after a line that says so, where the search path
/// the tests run with holds no git-lfs.
fn lfsRepository(s: *Sandbox, name: []const u8) !?[]const u8 {
    if (try s.executors.shared.git.searched(s.io, s.arena(), "git-lfs") == null) {
        std.debug.print("git-lfs is not on the search path: the test of Git LFS is skipped\n", .{});
        return null;
    }
    const repo = try s.init(name);
    // Its filters in the global config, as a person sets Git LFS up, and its hooks in the repository.
    _ = try s.git(name, &.{ "lfs", "install" });
    const attributes = try std.fs.path.join(s.arena(), &.{ name, ".gitattributes" });
    try s.write(attributes, "*.bin filter=lfs diff=lfs merge=lfs -text\n");
    try s.write(try std.fs.path.join(s.arena(), &.{ name, "big.bin" }), "one\x00two\n");
    _ = try s.git(name, &.{ "add", "--", ".gitattributes", "big.bin" });
    _ = try s.git(name, &.{ "commit", "--quiet", "-m", "Add big.bin" });
    return repo;
}

/// The executors run with a search path that holds no git-lfs: the folders of the system alone,
/// as an app opened from the Finder has them. False, after a line that says so, where git-lfs is
/// there too.
fn withoutLfs(s: *Sandbox) !bool {
    for ([_][]const u8{ "/usr/bin/git-lfs", "/bin/git-lfs" }) |path| if (sandbox.exec.git.runs(s.io, path)) {
        std.debug.print("{s} is there: the test of a missing Git LFS is skipped\n", .{path});
        return false;
    };
    s.git_environment.searchPath = "/usr/bin:/bin:/usr/sbin:/sbin";
    try s.restart();
    return true;
}

test "a repository that stores files with Git LFS says Git LFS is missing where the search path has none" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try lfsRepository(s, "work") orelse return error.SkipZigTest;
    try s.write("work/big.bin", "three\x00four\n");
    if (!try withoutLfs(s)) return error.SkipZigTest;
    // Its filter can't clean the file: the diff, which git ends with 0 and no patch, and the add.
    const changed: t.DiffOf = .{ .working = .{ .path = "big.bin" } };
    _ = try s.expectError(.@"Git.Diff", .@"Lfs.Missing", repo, plainDiff(changed));
    _ = try s.expectError(.@"Git.Add", .@"Lfs.Missing", repo, .{ .paths = &.{"big.bin"} });
    // A command that needs no Git LFS reads as it does elsewhere.
    _ = try s.status(repo);
    // A clone of it stops at the checkout of its files.
    const source = try s.path("work");
    const copy = try s.path("copy");
    _ = try s.expectError(.@"Git.Clone", .@"Lfs.Missing", null, .{ .source = source, .path = copy });
    // Tracking a pattern needs git-lfs; untracking one doesn't.
    const psd: t.LfsTrackRequest = .{ .pattern = "*.psd" };
    _ = try s.expectError(.@"Git.LfsTrack", .@"Lfs.Missing", repo, psd);
    try s.call(.@"Git.LfsTrack", repo, .{ .pattern = "*.bin", .untrack = true });
    try expectEqual(0, (try s.status(repo)).lfsPatterns.len);
}

test "a file and an extension are tracked with Git LFS, and untracked" {
    const s = try Sandbox.create();
    defer s.destroy();
    if (try s.executors.shared.git.searched(s.io, s.arena(), "git-lfs") == null) {
        std.debug.print("git-lfs is not on the search path: the test of Git LFS is skipped\n", .{});
        return error.SkipZigTest;
    }
    // A repository Git LFS was never set up in, nor git's global config.
    const repo = try s.init("work");
    try s.commitFile("work", ".gitattributes", "*.txt text\n", "Add .gitattributes");
    const name = "art/big cover[1] #2.psd";
    try s.write("work/art/big cover[1] #2.psd", "one\x00two\n");
    // The file by its name: Git LFS escapes it as the app core does (`src/app/lfs.zig`).
    const escaped = "art/big[[:space:]]cover\\[1\\][[:space:]]\\#2.psd";
    try s.call(.@"Git.LfsTrack", repo, .{ .pattern = escaped, .file = name });
    const one = (try s.status(repo)).lfsPatterns;
    try expectEqual(1, one.len);
    try expectEqualStrings(escaped, one[0]);
    try s.call(.@"Git.LfsTrack", repo, .{ .pattern = "*.psd" });
    const both = (try s.status(repo)).lfsPatterns;
    try expectEqual(2, both.len);
    try expectEqualStrings("*.psd", both[1]);
    // The repository got Git LFS's hooks, and git is handed its filters, which no config holds: the
    // file is committed as a pointer.
    try expect(try s.exists("work/.git/hooks/pre-push"));
    try expectEqual(1, (try s.gitOutput("work", &.{ "config", "--file", ".git/config", "filter.lfs.process" })).code);
    _ = try s.commit(repo, message("Add the cover"), &.{ ".gitattributes", name });
    const stored = try s.git("work", &.{ "cat-file", "-p", "HEAD:art/big cover[1] #2.psd" });
    try expect(std.mem.startsWith(u8, stored, "version https://git-lfs.github.com/spec/v1\n"));
    // Changed, its diff is of the pointers, which give the old size and the new one.
    try s.write("work/art/big cover[1] #2.psd", "one\x00two\x00three\n");
    const changed = try s.call(.@"Git.Diff", repo, plainDiff(.{ .working = .{ .path = name } }));
    try expectEqual(.lfs, changed.content);
    try expectEqual(t.LfsSizes{ .before = 8, .after = 14 }, changed.lfsSizes);
    try expectEqual(0, changed.hunks.len);
    try s.write("work/art/big cover[1] #2.psd", "one\x00two\n");
    // Untracked, each pattern's line goes, and the others stay.
    try s.call(.@"Git.LfsTrack", repo, .{ .pattern = escaped, .file = name, .untrack = true });
    try s.call(.@"Git.LfsTrack", repo, .{ .pattern = "*.psd", .untrack = true });
    try expectEqual(0, (try s.status(repo)).lfsPatterns.len);
    try expectEqualStrings("*.txt text\n", try s.read("work/.gitattributes"));
    // A pattern not tracked is said so.
    const cause = try s.expectFailure(.@"Git.LfsTrack", repo, .{ .pattern = "*.psd", .untrack = true });
    try expectEqualStrings("*.psd is not tracked with Git LFS", cause);
}

test "a clone that stores files with Git LFS gets its hooks, and its files where git's config has no filter of it" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try lfsRepository(s, "work") orelse return error.SkipZigTest;
    const source = try s.path("work");
    // Where git's config sets none of its filters, git is handed them: git checks out the file.
    const handed = try s.path("handed");
    try s.call(.@"Git.Clone", null, .{ .source = source, .path = handed });
    try expect(try s.exists("handed/.git/hooks/pre-push"));
    try expectEqualStrings("one\x00two\n", try s.read("handed/big.bin"));
    // Git LFS set up as a person does, in the global config the executors start with: git checked
    // out the file, and the clone gets the hooks.
    try s.restart();
    const set_up = try s.path("set-up");
    try s.call(.@"Git.Clone", null, .{ .source = source, .path = set_up });
    try expect(try s.exists("set-up/.git/hooks/pre-push"));
    try expectEqualStrings("one\x00two\n", try s.read("set-up/big.bin"));
    // With that filter gone from the global config since, git checks out the pointer: Git LFS
    // fetches the file.
    _ = try s.git("", &.{ "config", "--global", "--remove-section", "filter.lfs" });
    const pulled = try s.path("pulled");
    try s.call(.@"Git.Clone", null, .{ .source = source, .path = pulled });
    try expect(try s.exists("pulled/.git/hooks/pre-push"));
    const filter = try s.git("pulled", &.{ "config", "--local", "filter.lfs.process" });
    try expectEqualStrings("git-lfs filter-process", std.mem.trimEnd(u8, filter, "\n"));
    try expectEqualStrings("one\x00two\n", try s.read("pulled/big.bin"));
}

// What git does that stacked branches rely on
// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).

/// The value of `key` in the config of the repository in the folder `sub`; null where it is not set,
/// which `git config --get` says with exit code 1.
fn configValue(s: *Sandbox, sub: []const u8, key: []const u8) !?[]const u8 {
    const out = try s.gitOutput(sub, &.{ "config", "--get", key });
    if (out.code == 1) return null;
    try expectEqual(0, out.code);
    return std.mem.trimEnd(u8, out.stdout, "\n");
}

/// Whether `ancestor` is an ancestor of `of`, or the same commit, in the repository in `sub`.
fn isAncestor(s: *Sandbox, sub: []const u8, ancestor: []const u8, of: []const u8) !bool {
    const out = try s.gitOutput(sub, &.{ "merge-base", "--is-ancestor", ancestor, of });
    return out.code == 0;
}

/// The branch tip the status names of `branch`.
fn tipIn(status: t.Status, branch: []const u8) !t.BranchTip {
    for (status.branchTips) |tip| if (std.mem.eql(u8, tip.branch, branch)) return tip;
    return error.TestExpectedBranch;
}

test "stacked branches: a branch made on another is stacked on it, and the status counts what it lacks of it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "a.txt", "a\n", "First");
    try s.call(.@"Git.Branch", repo, .{ .name = "feature/api", .parent = "main" });
    try expectEqualStrings("main", (try configValue(s, "work", "branch.feature/api.gitdeskParent")).?);
    const first = try s.revParse("work", "main");
    try expectEqualStrings(first, (try configValue(s, "work", "branch.feature/api.gitdeskBase")).?);
    _ = try s.git("work", &.{ "switch", "--quiet", "feature/api" });
    try s.commitFile("work", "b.txt", "b\n", "Api");
    try s.call(.@"Git.Branch", repo, .{ .name = "feature/ui", .parent = "feature/api" });
    // One made from a commit is stacked on none.
    try s.call(.@"Git.Branch", repo, .{ .name = "loose", .from = try s.revParse("work", "main") });
    try expectEqual(null, try configValue(s, "work", "branch.loose.gitdeskParent"));
    try s.commitFile("work", "c.txt", "c\n", "Api again");
    try s.commitFile("work", "d.txt", "d\n", "Api once more");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "m.txt", "m\n", "Main");

    const status = try s.status(repo);
    // The parent names the branch; what it lacks is counted of a parent not the default branch.
    const api = try tipIn(status, "feature/api");
    try expectEqualStrings("main", api.parent.?);
    try expectEqual(0, api.behindParent);
    const ui = try tipIn(status, "feature/ui");
    try expectEqualStrings("feature/api", ui.parent.?);
    try expectEqual(2, ui.behindParent);
    try expectEqual(null, (try tipIn(status, "loose")).parent);

    // A rename keeps the stack: the branch's own parent moves with it, those stacked on it follow.
    try s.call(.@"Git.BranchRename", repo, .{ .branch = "feature/api", .name = "feature/server" });
    try expectEqualStrings("feature/server", (try configValue(s, "work", "branch.feature/ui.gitdeskParent")).?);
    try expectEqualStrings("main", (try configValue(s, "work", "branch.feature/server.gitdeskParent")).?);
    // A deletion stacks those on it on its parent, based where they last shared a commit with it.
    const shared = try s.revParse("work", "feature/ui");
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "feature/server", .deleteRemote = false });
    try expectEqualStrings("main", (try configValue(s, "work", "branch.feature/ui.gitdeskParent")).?);
    try expectEqualStrings(shared, (try configValue(s, "work", "branch.feature/ui.gitdeskBase")).?);
    // A branch whose parent has no parent is stacked on none once its parent goes.
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "feature/ui", .deleteRemote = false });
    try s.call(.@"Git.Branch", repo, .{ .name = "child", .parent = "loose", .from = try s.revParse("work", "loose") });
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "loose", .deleteRemote = false });
    try expectEqual(null, try configValue(s, "work", "branch.child.gitdeskParent"));
    try expectEqual(null, try configValue(s, "work", "branch.child.gitdeskBase"));
    // A parent deleted outside GitDesk leaves the branch with none in the status.
    try s.call(.@"Git.Branch", repo, .{ .name = "outside", .parent = "child" });
    _ = try s.git("work", &.{ "branch", "--quiet", "-D", "child" });
    try expectEqual(null, (try tipIn(try s.status(repo), "outside")).parent);
}

test "stacked branches: Parent Branch keeps the base where it is in the branch's history, else where the two met" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "a.txt", "a\n", "First");
    try s.call(.@"Git.Branch", repo, .{ .name = "feature/api", .parent = "main" });
    _ = try s.git("work", &.{ "switch", "--quiet", "feature/api" });
    try s.commitFile("work", "b.txt", "b\n", "Api");
    const api = try s.revParse("work", "feature/api");
    try s.call(.@"Git.Branch", repo, .{ .name = "feature/ui", .parent = "feature/api" });
    try s.call(.@"Git.Branch", repo, .{ .name = "other", .from = try s.revParse("work", "main") });
    _ = try s.git("work", &.{ "switch", "--quiet", "other" });
    try s.commitFile("work", "o.txt", "o\n", "Other");

    // Stacked on another, the base kept is in the branch's history and stays.
    try s.call(.@"Git.SetParent", repo, .{ .branch = "feature/ui", .parent = "other" });
    try expectEqualStrings("other", (try configValue(s, "work", "branch.feature/ui.gitdeskParent")).?);
    try expectEqualStrings(api, (try configValue(s, "work", "branch.feature/ui.gitdeskBase")).?);
    // None unsets both keys.
    try s.call(.@"Git.SetParent", repo, .{ .branch = "feature/ui" });
    try expectEqual(null, try configValue(s, "work", "branch.feature/ui.gitdeskParent"));
    try expectEqual(null, try configValue(s, "work", "branch.feature/ui.gitdeskBase"));
    // Without a base, the commit the branch and its parent last shared is.
    try s.call(.@"Git.SetParent", repo, .{ .branch = "feature/ui", .parent = "other" });
    const first = try s.revParse("work", "main");
    try expectEqualStrings(first, (try configValue(s, "work", "branch.feature/ui.gitdeskBase")).?);
    const status = try s.status(repo);
    try expectEqualStrings("other", (try tipIn(status, "feature/ui")).parent.?);
    try expectEqual(1, (try tipIn(status, "feature/ui")).behindParent);
    // A branch the repository lacks fails, and writes nothing.
    _ = try s.expectFailure(.@"Git.SetParent", repo, .{ .branch = "feature/ui", .parent = "nowhere" });
    try expectEqualStrings("other", (try configValue(s, "work", "branch.feature/ui.gitdeskParent")).?);
}

test "stacked branches: a key of a branch's own in git's config goes with it as git renames, copies and deletes it" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "a.txt", "a\n", "First");
    _ = try s.git("work", &.{ "branch", "feature" });
    _ = try s.git("work", &.{ "branch", "child", "feature" });
    _ = try s.git("work", &.{ "config", "branch.feature.gitdeskParent", "main" });
    _ = try s.git("work", &.{ "config", "branch.child.gitdeskParent", "feature" });
    _ = try s.git("work", &.{ "config", "gitflow.branch.feature.base", "main" });

    // `git branch -m` renames the section `branch.<name>`, every key in it, a key git doesn't know
    // too; a key of another section that names the branch stays under the old name, and so does
    // the value of another branch's key that names it.
    _ = try s.git("work", &.{ "branch", "-m", "feature", "topic" });
    try expectEqualStrings("main", (try configValue(s, "work", "branch.topic.gitdeskParent")).?);
    try expectEqual(null, try configValue(s, "work", "branch.feature.gitdeskParent"));
    try expectEqualStrings("main", (try configValue(s, "work", "gitflow.branch.feature.base")).?);
    try expectEqual(null, try configValue(s, "work", "gitflow.branch.topic.base"));
    try expectEqualStrings("feature", (try configValue(s, "work", "branch.child.gitdeskParent")).?);

    // `git branch -c` copies the section; `git branch -D` removes it.
    _ = try s.git("work", &.{ "branch", "-c", "topic", "copy" });
    try expectEqualStrings("main", (try configValue(s, "work", "branch.copy.gitdeskParent")).?);
    _ = try s.git("work", &.{ "branch", "--quiet", "-D", "copy" });
    try expectEqual(null, try configValue(s, "work", "branch.copy.gitdeskParent"));
    try expectEqualStrings("main", (try configValue(s, "work", "branch.topic.gitdeskParent")).?);

    // git reads a key whatever the case of its name, and lists it in lower case.
    const listed = try s.git("work", &.{ "config", "--get-regexp", "^branch\\..*\\.gitdeskparent$" });
    try expectSays(listed, "branch.topic.gitdeskparent main");
}

test "stacked branches: rebase --update-refs moves the branches of a line onto the trunk, not one beside it" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "base.txt", "base\n", "Base");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "a" });
    try s.commitFile("work", "a.txt", "a\n", "A");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "b" });
    try s.commitFile("work", "b.txt", "b\n", "B");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "c" });
    try s.commitFile("work", "c.txt", "c\n", "C");
    // A second child of `a`, beside `b`.
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "side", "a" });
    try s.commitFile("work", "side.txt", "side\n", "Side");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "main.txt", "main\n", "Main");

    // One rebase of the last branch of the line moves the branches under it with it.
    _ = try s.git("work", &.{ "rebase", "--quiet", "--update-refs", "main", "c" });
    try expect(try isAncestor(s, "work", "main", "a"));
    try expect(try isAncestor(s, "work", "a", "b"));
    try expect(try isAncestor(s, "work", "b", "c"));
    try expectEqualStrings("3\n", try s.git("work", &.{ "rev-list", "--count", "main..c" }));
    // The branch beside it stays on `a` as it was: a tree of branches is one rebase per leaf.
    try expect(!try isAncestor(s, "work", "a", "side"));
    // The mark "Behind parent": the commits of the parent the branch lacks, `main`'s and the copy
    // of `a`'s, beside its own and the old `a`'s.
    try expectEqualStrings("2\n", try s.git("work", &.{ "rev-list", "--count", "side..a" }));
    try expectEqualStrings("2\t2\n", try s.git("work", &.{ "rev-list", "--left-right", "--count", "a...side" }));
}

test "stacked branches: after its parent is squashed into the trunk, a stack restacks by the commits it was on" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "x.txt", "0\n", "Base");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "a" });
    try s.commitFile("work", "x.txt", "1\n", "A1");
    try s.commitFile("work", "x.txt", "2\n", "A2");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "b" });
    try s.commitFile("work", "y.txt", "y\n", "B");
    const b_commit = try s.revParse("work", "b");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "c" });
    try s.commitFile("work", "z.txt", "z\n", "C");
    const c_commit = try s.revParse("work", "c");
    // `a` is squashed into `main`, as a pull request is merged by a squash, and deleted.
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    _ = try s.git("work", &.{ "merge", "--quiet", "--squash", "a" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "A (#1)" });
    _ = try s.git("work", &.{ "branch", "--quiet", "-D", "a" });

    // A rebase of the stack onto `main` alone takes `a`'s commits along, which conflict with the
    // squash.
    try expect(try s.tryGit("work", &.{ "rebase", "--quiet", "--update-refs", "main", "c" }) != null);
    _ = try s.git("work", &.{ "rebase", "--abort" });

    // One interactive rebase whose steps are each branch's own commits, from the commit it was
    // based on, with `update-ref` after each but the last: `b` and `c` land on `main` together.
    try s.write("todo", try std.fmt.allocPrint(
        s.arena(),
        "pick {s} B\nupdate-ref refs/heads/b\npick {s} C\n",
        .{ b_commit, c_commit },
    ));
    const editor = try std.fmt.allocPrint(s.arena(), "sequence.editor=cp '{s}'", .{try s.path("todo")});
    _ = try s.git("work", &.{ "-c", editor, "rebase", "--quiet", "-i", "--onto", "main", "c", "c" });
    try expectEqualStrings("1\n", try s.git("work", &.{ "rev-list", "--count", "main..b" }));
    try expectEqualStrings("1\n", try s.git("work", &.{ "rev-list", "--count", "b..c" }));
    try expect(try isAncestor(s, "work", "b", "c"));
    try expectEqualStrings("2\n", try s.read("work/x.txt"));
    try expectEqualStrings("c\n", try s.git("work", &.{ "branch", "--show-current" }));
}

test "stacked branches: a restack aborted on a conflict leaves every branch of it where it was" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "x.txt", "0\n", "Base");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "b" });
    try s.commitFile("work", "y.txt", "y\n", "B");
    const b_commit = try s.revParse("work", "b");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "c" });
    try s.commitFile("work", "x.txt", "c\n", "C");
    const c_commit = try s.revParse("work", "c");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "x.txt", "main\n", "Main");

    try s.write("todo", try std.fmt.allocPrint(
        s.arena(),
        "pick {s} B\nupdate-ref refs/heads/b\npick {s} C\n",
        .{ b_commit, c_commit },
    ));
    const editor = try std.fmt.allocPrint(s.arena(), "sequence.editor=cp '{s}'", .{try s.path("todo")});
    // `C` conflicts with `main`'s change of x.txt, after `B` was picked.
    try expect(try s.tryGit("work", &.{ "-c", editor, "rebase", "--quiet", "-i", "--onto", "main", "c", "c" }) != null);
    try expectEqualStrings(b_commit, try s.revParse("work", "b"));
    _ = try s.git("work", &.{ "rebase", "--abort" });
    try expectEqualStrings(b_commit, try s.revParse("work", "b"));
    try expectEqualStrings(c_commit, try s.revParse("work", "c"));
}

/// The restack of `branch`, as the app core asks for it of the status: the branches of its line,
/// the lowest first, and `back` to check out again.
fn restackOf(s: *Sandbox, repo: []const u8, branch: []const u8, back: ?[]const u8) !t.RestackRequest {
    const status = try s.status(repo);
    var steps: std.ArrayList(t.RestackStep) = .empty;
    var at = branch;
    while (true) {
        const tip = try tipIn(status, at);
        const parent = tip.parent orelse break;
        try steps.insert(s.arena(), 0, .{ .branch = at, .parent = parent, .base = tip.base });
        if ((try tipIn(status, parent)).parent == null) break;
        at = parent;
    }
    return .{ .steps = steps.items, .back = back };
}

test "stacked branches: Restack brings a line onto its parents, keeps where each went, and checks out again" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "x.txt", "0\n", "Base");
    try s.call(.@"Git.Branch", repo, .{ .name = "a", .parent = "main" });
    _ = try s.git("work", &.{ "switch", "--quiet", "a" });
    try s.commitFile("work", "x.txt", "1\n", "A1");
    try s.commitFile("work", "x.txt", "2\n", "A2");
    try s.call(.@"Git.Branch", repo, .{ .name = "b", .parent = "a" });
    _ = try s.git("work", &.{ "switch", "--quiet", "b" });
    try s.commitFile("work", "y.txt", "y\n", "B");
    try s.call(.@"Git.Branch", repo, .{ .name = "c", .parent = "b" });
    _ = try s.git("work", &.{ "switch", "--quiet", "c" });
    try s.commitFile("work", "z.txt", "z\n", "C");
    // `a` is squashed into `main` and deleted in GitDesk, which stacks `b` on `main`.
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    _ = try s.git("work", &.{ "merge", "--quiet", "--squash", "a" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "A (#1)" });
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "a", .deleteRemote = false });

    try s.call(.@"Git.Restack", repo, try restackOf(s, repo, "c", "main"));
    // Each brings its own commit alone, `b` onto `main` and `c` onto `b`.
    try expectEqualStrings("1\n", try s.git("work", &.{ "rev-list", "--count", "main..b" }));
    try expectEqualStrings("1\n", try s.git("work", &.{ "rev-list", "--count", "b..c" }));
    try expect(try isAncestor(s, "work", "main", "b"));
    try expect(try isAncestor(s, "work", "b", "c"));
    try expectEqualStrings("main\n", try s.git("work", &.{ "branch", "--show-current" }));
    // Each keeps the tip of its parent as its base, and is up to date with it.
    try expectEqualStrings(try s.revParse("work", "main"), (try configValue(s, "work", "branch.b.gitdeskBase")).?);
    try expectEqualStrings(try s.revParse("work", "b"), (try configValue(s, "work", "branch.c.gitdeskBase")).?);
    const status = try s.status(repo);
    try expectEqual(0, (try tipIn(status, "c")).behindParent);
    try expectEqualStrings(try s.revParse("work", "b"), (try tipIn(status, "c")).base.?);
}

test "stacked branches: a restack stopped at a conflict and aborted leaves every branch and base where it was" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "x.txt", "0\n", "Base");
    try s.call(.@"Git.Branch", repo, .{ .name = "b", .parent = "main" });
    _ = try s.git("work", &.{ "switch", "--quiet", "b" });
    try s.commitFile("work", "y.txt", "y\n", "B");
    try s.call(.@"Git.Branch", repo, .{ .name = "c", .parent = "b" });
    _ = try s.git("work", &.{ "switch", "--quiet", "c" });
    try s.commitFile("work", "x.txt", "c\n", "C");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "x.txt", "main\n", "Main");
    const b_commit = try s.revParse("work", "b");
    const c_commit = try s.revParse("work", "c");
    const b_base = (try configValue(s, "work", "branch.b.gitdeskBase")).?;
    const c_base = (try configValue(s, "work", "branch.c.gitdeskBase")).?;

    // `C` conflicts with `main`'s change of x.txt, after `B` was picked: the rebase waits.
    _ = try s.expectFailure(.@"Git.Restack", repo, try restackOf(s, repo, "c", "main"));
    try expectEqual(.rebase, (try s.status(repo)).operation.?);
    try s.call(.@"Git.Abort", repo, {});
    try expectEqualStrings(b_commit, try s.revParse("work", "b"));
    try expectEqualStrings(c_commit, try s.revParse("work", "c"));
    try expectEqualStrings(b_base, (try configValue(s, "work", "branch.b.gitdeskBase")).?);
    try expectEqualStrings(c_base, (try configValue(s, "work", "branch.c.gitdeskBase")).?);
}

// ---- git-flow (docs/adr/0300-branches-follow-a-workflow.md) ----

test "git-flow: Set Up writes git-flow's keys and makes develop, the status reads them, Start keeps a base" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "a.txt", "a\n", "First");
    try expectEqual(null, (try s.status(repo)).gitFlow);

    const flow: t.GitFlow = .{ .production = "main", .development = "develop", .prefixes = .{ .versionTag = "v" } };
    try s.call(.@"Git.SetUpGitFlow", repo, flow);
    // develop is made from main, and the keys are git-flow AVH's.
    try expectEqualStrings(try s.revParse("work", "main"), try s.revParse("work", "develop"));
    try expectEqualStrings("main", (try configValue(s, "work", "gitflow.branch.master")).?);
    try expectEqualStrings("develop", (try configValue(s, "work", "gitflow.branch.develop")).?);
    try expectEqualStrings("feature/", (try configValue(s, "work", "gitflow.prefix.feature")).?);
    try expectEqualStrings("support/", (try configValue(s, "work", "gitflow.prefix.support")).?);
    try expectEqualStrings("v", (try configValue(s, "work", "gitflow.prefix.versiontag")).?);
    const read = (try s.status(repo)).gitFlow.?;
    try expectEqualStrings("main", read.production);
    try expectEqualStrings("develop", read.development);
    try expectEqualStrings("hotfix/", read.prefixes.hotfix);
    try expectEqualStrings("v", read.prefixes.versionTag);

    // An empty prefix of the tags, as `git flow init -d` writes it, is read as empty; a branch of
    // the setup the repository lacks is no setup, as git-flow AVH says.
    _ = try s.git("work", &.{ "config", "gitflow.prefix.versiontag", "" });
    try expectEqualStrings("", (try s.status(repo)).gitFlow.?.prefixes.versionTag);
    _ = try s.git("work", &.{ "config", "gitflow.branch.develop", "gone" });
    try expectEqual(null, (try s.status(repo)).gitFlow);
    _ = try s.git("work", &.{ "config", "gitflow.branch.develop", "develop" });

    // Start: the branch from its base, stacked on it, the base kept in git-flow's key.
    try s.call(.@"Git.Branch", repo, .{
        .name = "feature/login",
        .from = "develop",
        .parent = "develop",
        .gitFlow = true,
    });
    try expectEqualStrings("develop", (try configValue(s, "work", "gitflow.branch.feature/login.base")).?);
    try expectEqualStrings("develop", (try configValue(s, "work", "branch.feature/login.gitdeskParent")).?);
    // A production branch the repository lacks fails.
    const missing: t.GitFlow = .{ .production = "nowhere", .development = "dev", .prefixes = .{} };
    _ = try s.expectFailure(.@"Git.SetUpGitFlow", repo, missing);
}

test "git-flow: Finish fast-forwards a feature of one commit, merges another, deletes it; Rename keeps a base" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "a.txt", "a\n", "First");
    try s.call(.@"Git.SetUpGitFlow", repo, .{ .production = "main", .development = "develop", .prefixes = .{} });
    try s.call(.@"Git.Branch", repo, .{ .name = "feature/one", .from = "develop", .gitFlow = true });
    try s.call(.@"Git.Branch", repo, .{
        .name = "feature/two",
        .from = "develop",
        .parent = "develop",
        .gitFlow = true,
    });
    // The status reads the bases of the branches.
    try expectEqual(2, (try s.status(repo)).gitFlow.?.bases.len);

    // Renamed, a branch keeps its base under its new name.
    try s.call(.@"Git.BranchRename", repo, .{ .branch = "feature/one", .name = "feature/uno" });
    try expectEqual(null, try configValue(s, "work", "gitflow.branch.feature/one.base"));
    try expectEqualStrings("develop", (try configValue(s, "work", "gitflow.branch.feature/uno.base")).?);

    // One commit: develop is fast-forwarded to it, and the branch is kept where the sheet says so.
    _ = try s.git("work", &.{ "switch", "--quiet", "feature/uno" });
    try s.commitFile("work", "b.txt", "b\n", "One");
    const kept: t.GitFlowFinish = .{ .branch = "feature/uno", .base = "develop", .deleteBranch = false };
    try s.call(.@"Git.FinishGitFlowBranch", repo, kept);
    try expectEqualStrings(try s.revParse("work", "feature/uno"), try s.revParse("work", "develop"));
    try expectEqualStrings("develop", (try s.status(repo)).branch);
    // Finished again, merged already, it is deleted with its base.
    try s.call(.@"Git.FinishGitFlowBranch", repo, .{ .branch = "feature/uno", .base = "develop" });
    try expectEqual(null, try configValue(s, "work", "gitflow.branch.feature/uno.base"));
    try expect(!try hasBranch(s, "work", "feature/uno"));

    // Two commits: a merge commit, though a fast-forward would do; the branch and its keys go.
    _ = try s.git("work", &.{ "switch", "--quiet", "feature/two" });
    try s.commitFile("work", "c.txt", "c\n", "Two");
    try s.commitFile("work", "d.txt", "d\n", "Three");
    const two = try s.revParse("work", "feature/two");
    try s.call(.@"Git.FinishGitFlowBranch", repo, .{ .branch = "feature/two", .base = "develop" });
    try expectEqualStrings(two, try s.revParse("work", "develop^2"));
    const subject = try s.git("work", &.{ "log", "-1", "--format=%s" });
    try expectEqualStrings("Merge branch 'feature/two' into develop\n", subject);
    try expectEqual(null, try configValue(s, "work", "gitflow.branch.feature/two.base"));
    try expectEqual(null, try configValue(s, "work", "branch.feature/two.gitdeskParent"));
    // A branch gone has nothing left to finish.
    try s.call(.@"Git.FinishGitFlowBranch", repo, .{ .branch = "feature/two", .base = "develop" });
}

test "git-flow: a Finish stopped by a conflict waits as a merge, the next deletes the branch; Delete forgets" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "a.txt", "a\n", "First");
    try s.call(.@"Git.SetUpGitFlow", repo, .{ .production = "main", .development = "develop", .prefixes = .{} });
    try s.call(.@"Git.Branch", repo, .{ .name = "bugfix/crash", .from = "develop", .gitFlow = true });
    try s.call(.@"Git.Branch", repo, .{ .name = "feature/gone", .from = "develop", .gitFlow = true });
    _ = try s.git("work", &.{ "switch", "--quiet", "bugfix/crash" });
    try s.commitFile("work", "a.txt", "ours\n", "Fix");
    _ = try s.git("work", &.{ "switch", "--quiet", "develop" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change");

    const crash: t.GitFlowFinish = .{ .branch = "bugfix/crash", .base = "develop" };
    _ = try s.expectFailure(.@"Git.FinishGitFlowBranch", repo, crash);
    const stopped = try s.status(repo);
    try expectEqual(.merge, stopped.operation.?);
    try expectEqual(1, stopped.conflicts.len);
    // The branch stays, until the merge is committed and the Finish goes on.
    try expectEqualStrings("develop", (try configValue(s, "work", "gitflow.branch.bugfix/crash.base")).?);
    try s.write("work/a.txt", "both\n");
    _ = try s.git("work", &.{ "add", "a.txt" });
    _ = try s.git("work", &.{ "commit", "--quiet", "--no-edit" });
    try s.call(.@"Git.FinishGitFlowBranch", repo, .{ .branch = "bugfix/crash", .base = "develop" });
    try expect(!try hasBranch(s, "work", "bugfix/crash"));
    try expectEqual(null, try configValue(s, "work", "gitflow.branch.bugfix/crash.base"));

    // Delete forgets the base git-flow kept.
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "feature/gone", .deleteRemote = false });
    try expectEqual(null, try configValue(s, "work", "gitflow.branch.feature/gone.base"));
}

test "git-flow: a release's Finish merges into main with a merge commit, tags it, and merges the tag into develop" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "a.txt", "a\n", "First");
    const prefixes: t.GitFlowPrefixes = .{ .versionTag = "v" };
    try s.call(.@"Git.SetUpGitFlow", repo, .{ .production = "main", .development = "develop", .prefixes = prefixes });
    try s.call(.@"Git.Branch", repo, .{ .name = "release/1.4", .from = "develop", .gitFlow = true });
    _ = try s.git("work", &.{ "switch", "--quiet", "release/1.4" });
    try s.commitFile("work", "b.txt", "b\n", "Bump");
    const release = try s.revParse("work", "release/1.4");
    const finish: t.GitFlowFinish = .{
        .branch = "release/1.4",
        .base = "main",
        .tag = .{ .name = "v1.4", .message = "The fourth", .into = "develop" },
    };
    try s.call(.@"Git.FinishGitFlowBranch", repo, finish);
    // One commit, merged with a merge commit all the same, and tagged with an annotated tag.
    try expectEqualStrings(release, try s.revParse("work", "main^2"));
    try expectEqualStrings("tag\n", try s.git("work", &.{ "cat-file", "-t", "v1.4" }));
    try expectEqualStrings(try s.revParse("work", "main"), try s.revParse("work", "v1.4^{commit}"));
    // The tag merged into develop, whose message has the tag's as its body.
    try expectEqualStrings("develop", (try s.status(repo)).branch);
    try expectEqualStrings(try s.revParse("work", "main"), try s.revParse("work", "develop^2"));
    const body = try s.git("work", &.{ "log", "-1", "--format=%B", "develop" });
    try expectEqualStrings("Merge tag 'v1.4' into develop\n\nThe fourth\n\n", body);
    try expect(!try hasBranch(s, "work", "release/1.4"));
    try expectEqual(null, try configValue(s, "work", "gitflow.branch.release/1.4.base"));
}

test "git-flow: a hotfix's Finish stopped merging its tag into develop goes on past the tag once committed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "symbolic-ref", "HEAD", "refs/heads/main" });
    try s.commitFile("work", "a.txt", "a\n", "First");
    try s.call(.@"Git.SetUpGitFlow", repo, .{ .production = "main", .development = "develop", .prefixes = .{} });
    try s.call(.@"Git.Branch", repo, .{ .name = "hotfix/1.4.1", .from = "main", .gitFlow = true });
    _ = try s.git("work", &.{ "switch", "--quiet", "hotfix/1.4.1" });
    try s.commitFile("work", "a.txt", "hot\n", "Fix");
    _ = try s.git("work", &.{ "switch", "--quiet", "develop" });
    try s.commitFile("work", "a.txt", "dev\n", "Change");
    const finish: t.GitFlowFinish = .{
        .branch = "hotfix/1.4.1",
        .base = "main",
        .tag = .{ .name = "1.4.1", .message = "", .into = "develop" },
    };
    _ = try s.expectFailure(.@"Git.FinishGitFlowBranch", repo, finish);
    // Merged into main and tagged; the merge of the tag into develop waits.
    const stopped = try s.status(repo);
    try expectEqualStrings("develop", stopped.branch);
    try expectEqual(.merge, stopped.operation.?);
    const main = try s.revParse("work", "main");
    const tag = try s.revParse("work", "1.4.1");
    try expect(try hasBranch(s, "work", "hotfix/1.4.1"));
    try s.write("work/a.txt", "both\n");
    _ = try s.git("work", &.{ "add", "a.txt" });
    _ = try s.git("work", &.{ "commit", "--quiet", "--no-edit" });
    // Finished again: main is merged and the tag there, each kept; the branch goes.
    try s.call(.@"Git.FinishGitFlowBranch", repo, finish);
    try expectEqualStrings(main, try s.revParse("work", "main"));
    try expectEqualStrings(tag, try s.revParse("work", "1.4.1"));
    try expectEqualStrings("Merge tag '1.4.1' into develop\n", try s.git("work", &.{ "log", "-1", "--format=%s" }));
    try expect(!try hasBranch(s, "work", "hotfix/1.4.1"));
}
