//! Journeys: the area Files, the tree of the files of HEAD or of a commit a commit's menu named, a
//! file of it selected with its lines, and the commit that last changed each line, which a click
//! shows in the history.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const head_sha = "b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1";
const old_sha = "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0";

/// The files of HEAD: two at the top, two in a folder and one in a folder of it.
const tree: t.FileTree = .{ .rev = "HEAD", .commit = head_sha, .entries = &.{
    .{ .path = "README.md" },
    .{ .path = "src/app.js" },
    .{ .path = "src/lib/util.js" },
    .{ .path = "src/Main.js" },
    .{ .path = "build.sh", .kind = .executable },
} };

const lines: t.FileContent = .{ .rev = head_sha, .path = "src/app.js", .lines = &.{
    .{ .text = "const a = 1;" },
    .{ .text = "const b = 2;" },
    .{ .text = "const c = 3;" },
} };

const author: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794839300 };

/// The first two lines of an older commit, the last of HEAD's.
const blame: t.Blame = .{
    .rev = head_sha,
    .path = "src/app.js",
    .commits = &.{
        .{ .sha = old_sha, .summary = "Start the app", .author = author },
        .{ .sha = head_sha, .summary = "Add c", .author = author },
    },
    .lines = &.{ 0, 0, 1 },
};

test "the area Files lists the tree of HEAD, folders first, and reads it once it is shown" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .files });
    try j.expectStack(&.{.FilesView});
    try expectEqualStrings("Loading\u{2026}", (try j.modelOf(.FilesView)).count);
    try expectEqual(null, (try j.modelOf(.FilesView)).rows);
    const asked = (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles";
    try expectEqualStrings("HEAD", asked.rev);
    try expectEqual(null, asked.path);
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = tree });
    try expectEqual(0, j.unresolved());

    const model = try j.modelOf(.FilesView);
    try expectEqualStrings("5 files", model.count);
    // src, src/lib, its util.js, src's app.js and Main.js, build.sh, README.md.
    try expectEqual(7, model.rows.?);
    try expectEqual(.nothingSelected, std.meta.activeTag(model.file));
    const a = j.arena.allocator();
    const rows = j.slice(a, .fileTree, 0, 10, null).?;
    try expectEqual(7, rows.len);
    const paths = [_][]const u8{
        "src", "src/lib", "src/lib/util.js", "src/app.js", "src/Main.js", "build.sh", "README.md",
    };
    for (rows, paths) |row, path| try expectEqualStrings(path, row.fileTree.path);
    try expect(rows[0].fileTree.folder and rows[1].fileTree.folder);
    try expectEqual(0, rows[1].fileTree.parent.?);
    try expectEqual(1, rows[2].fileTree.parent.?);
    try expectEqual(2, rows[2].fileTree.depth);
    try expectEqual(.executable, rows[5].fileTree.kind);
    try expectEqual(null, rows[5].fileTree.parent);
}

test "a file selected shows its lines, then the commit that last changed each, which a click shows" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .files });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = tree });

    j.send(.@"files.file.select", .{ .path = "src/app.js" });
    try expectEqual(.loading, std.meta.activeTag((try j.modelOf(.FilesView)).file));
    // The file of the commit the tree was read of, not of HEAD as it may have moved since.
    const asked = try j.step(.@"Op.ShowFile", .@"Git.FileContent");
    try expectEqualStrings(head_sha, asked.rev);
    try expectEqualStrings("src/app.js", asked.path);
    try j.answer(.@"Op.ShowFile", .{ .@"Git.FileContent" = lines });
    var model = try j.modelOf(.FilesView);
    try expectEqual(3, model.selectedRow.?);
    const view = model.file.lines;
    try expectEqualStrings("src", view.folder.?);
    try expectEqualStrings("app.js", view.name);
    try expectEqual(3, view.lines);
    try expectEqualStrings("Loading the blame\u{2026}", view.blameNote.?);
    const a = j.arena.allocator();
    var rows = j.slice(a, .fileLines, 0, 10, null).?;
    try expectEqual(3, rows.len);
    try expectEqualStrings("const b = 2;", rows[1].fileLines.text);
    try expectEqual(2, rows[1].fileLines.line);
    try expectEqual(null, rows[1].fileLines.blame);

    const before = view.rowsKey;
    try j.answer(.@"Op.ShowFile", .{ .@"Git.Blame" = blame });
    try expectEqual(0, j.unresolved());
    model = try j.modelOf(.FilesView);
    try expectEqual(null, model.file.lines.blameNote);
    try expect(model.file.lines.rowsKey != before);
    rows = j.slice(a, .fileLines, 0, 10, null).?;
    // A run of one commit says who and when on its first line, what on its second.
    const first = rows[0].fileLines.blame.?;
    try expectEqualStrings(old_sha, first.sha);
    try expect(first.starts);
    try expect(std.mem.startsWith(u8, first.text.?, "Ada Lovelace"));
    try expectEqualStrings("a1b2c3d Start the app", rows[1].fileLines.blame.?.text.?);
    try expect(!rows[1].fileLines.blame.?.starts);
    try expect(rows[2].fileLines.blame.?.starts);
    try expect(std.mem.startsWith(u8, rows[2].fileLines.blame.?.help, "b2c3d4e Add c\nAda Lovelace"));

    // A click in the gutter shows that commit in the history.
    j.send(.@"files.blame.select", .{ .sha = old_sha });
    try j.expectStack(&.{.HistoryView});
    try expectEqualStrings(old_sha, (try j.step(.@"Op.ShowCommit", .@"Git.Log")).search.?);

    // The area shown again reads the tree again, and the file selected with it.
    j.send(.@"area.select", .{ .area = .files });
    const again = (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles";
    try expectEqualStrings("src/app.js", again.path.?);
}

test "a commit's menu shows the files as they were at it, with their blame, until Show Current Files" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const history: []const t.CommitInfo = &.{
        .{ .sha = head_sha, .summary = "Add c", .pushed = true, .tags = &.{} },
        .{ .sha = old_sha, .summary = "Start the app", .pushed = true, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .commits = history }) });
    j.send(.@"area.select", .{ .area = .files });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = tree });
    j.send(.@"files.file.select", .{ .path = "src/app.js" });
    try j.answer(.@"Op.ShowFile", .{ .@"Git.FileContent" = lines });
    try j.answer(.@"Op.ShowFile", .{ .@"Git.Blame" = blame });
    try expect(!try j.can(.@"files.end"));

    // From the history, the menu of the older commit: its tree, and the file selected of it.
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = old_sha });
    try expect(try j.can(.@"commit.viewFiles"));
    j.send(.@"commit.viewFiles", {});
    try j.expectStack(&.{.FilesView});
    const asked = (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles";
    try expectEqualStrings(old_sha, asked.rev);
    try expectEqualStrings("src/app.js", asked.path.?);
    // Nothing of HEAD's tree shows meanwhile.
    var model = try j.modelOf(.FilesView);
    try expectEqualStrings("Files of a1b2c3d Start the app", model.atCommit.?);
    try expectEqual(null, model.rows);
    try expect(try j.can(.@"files.end"));

    const old_tree: t.FileTree = .{ .rev = old_sha, .commit = old_sha, .entries = &.{.{ .path = "src/app.js" }} };
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = old_tree });
    const old_lines: t.FileContent = .{ .rev = old_sha, .path = "src/app.js", .lines = &.{
        .{ .text = "const a = 1;" },
    } };
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.FileContent" = old_lines });
    const old_blame: t.Blame = .{
        .rev = old_sha,
        .path = "src/app.js",
        .commits = &.{.{ .sha = old_sha, .summary = "Start the app", .author = author }},
        .lines = &.{0},
    };
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Blame" = old_blame });
    model = try j.modelOf(.FilesView);
    try expectEqualStrings("1 file", model.count);
    try expectEqual(1, model.file.lines.lines);
    try expectEqual(null, model.file.lines.blameNote);
    try expectEqual(1, model.selectedRow.?);

    // The area shown again stays at the commit.
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"area.select", .{ .area = .files });
    try expectEqualStrings(old_sha, (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles".rev);
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = old_tree });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.FileContent" = old_lines });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Blame" = old_blame });

    // Show Current Files reads HEAD's again, and the bar is gone.
    j.send(.@"files.end", {});
    try expectEqualStrings("HEAD", (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles".rev);
    model = try j.modelOf(.FilesView);
    try expectEqual(null, model.atCommit);
    try expect(!try j.can(.@"files.end"));
}

test "a pull that moves HEAD while the area shows reads the tree and the file shown again; one that doesn't, nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const at_head: []const t.CommitInfo = &.{.{ .sha = head_sha, .summary = "Add c", .pushed = true, .tags = &.{} }};
    j.notify(.{ .status = j.status(.{ .commits = at_head, .behind = 1 }) });
    j.send(.@"area.select", .{ .area = .files });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = tree });
    j.send(.@"files.file.select", .{ .path = "src/app.js" });
    try j.answer(.@"Op.ShowFile", .{ .@"Git.FileContent" = lines });
    try j.answer(.@"Op.ShowFile", .{ .@"Git.Blame" = blame });

    // A pull that brings a commit: the tree of HEAD is read again, then the file selected of it.
    const new_sha = "c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2";
    const pulled: []const t.CommitInfo = &.{
        .{ .sha = new_sha, .summary = "Add d", .pushed = true, .tags = &.{} },
        at_head[0],
    };
    j.send(.@"remote.pull", {});
    try j.answer(.@"Op.Pull", .{ .@"Git.Pull" = .{} });
    try j.answer(.@"Op.Pull", .{ .@"Git.SyncIssues" = .{} });
    try j.answer(.@"Op.Pull", .{ .@"Git.Status" = j.status(.{ .commits = pulled }) });
    try expectEqualStrings("HEAD", (try j.step(.@"Op.Pull", .@"Git.Files")).rev);
    // What was read shows until the new reads arrive.
    try expectEqual(3, (try j.modelOf(.FilesView)).file.lines.lines);
    const moved: t.FileTree = .{ .rev = "HEAD", .commit = new_sha, .entries = tree.entries };
    try j.answer(.@"Op.Pull", .{ .@"Git.Files" = moved });
    const asked = try j.step(.@"Op.Pull", .@"Git.FileContent");
    try expectEqualStrings(new_sha, asked.rev);
    try expectEqualStrings("src/app.js", asked.path);
    const four: t.FileContent = .{ .rev = new_sha, .path = "src/app.js", .lines = &.{
        .{ .text = "const a = 1;" },
        .{ .text = "const b = 2;" },
        .{ .text = "const c = 3;" },
        .{ .text = "const d = 4;" },
    } };
    // A second report of the lines comes late, and changes nothing.
    try j.answerTwice(.@"Op.Pull", .{ .@"Git.FileContent" = four });
    try expectEqualStrings(new_sha, (try j.step(.@"Op.Pull", .@"Git.Blame")).rev);
    const new_blame: t.Blame = .{
        .rev = new_sha,
        .path = "src/app.js",
        .commits = &.{
            .{ .sha = old_sha, .summary = "Start the app", .author = author },
            .{ .sha = head_sha, .summary = "Add c", .author = author },
            .{ .sha = new_sha, .summary = "Add d", .author = author },
        },
        .lines = &.{ 0, 0, 1, 2 },
    };
    try j.answer(.@"Op.Pull", .{ .@"Git.Blame" = new_blame });
    try j.finishWith(.@"Op.Pull", j.status(.{ .commits = pulled }));
    try expectEqual(0, j.unresolved());
    const model = try j.modelOf(.FilesView);
    try expectEqual(4, model.file.lines.lines);
    try expectEqual(null, model.file.lines.blameNote);
    try expectEqual(3, model.selectedRow.?);

    // A refresh that finds HEAD where it was reads no tree.
    j.asked.clearRetainingCapacity();
    j.send(.@"app.activated", {});
    try j.finishWith(.@"Op.RefreshStatus", j.status(.{ .commits = pulled }));
    for (j.asked.items) |step| try expect(step.effect != .@"Git.Files");
}

test "a folder, a file the tree lacks and a commit the blame doesn't name are refused, quiet" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .files });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = tree });
    const calls = j.unresolved();
    j.send(.@"files.file.select", .{ .path = "src" });
    j.send(.@"files.file.select", .{ .path = "gone.txt" });
    try expectEqual(calls, j.unresolved());
    try expectEqual(.nothingSelected, std.meta.activeTag((try j.modelOf(.FilesView)).file));
    j.send(.@"files.blame.select", .{ .sha = old_sha });
    try j.expectStack(&.{.FilesView});

    // A binary file says so in place of its lines.
    j.send(.@"files.file.select", .{ .path = "build.sh" });
    const binary: t.FileContent = .{ .rev = head_sha, .path = "build.sh", .content = .binary };
    try j.answer(.@"Op.ShowFile", .{ .@"Git.FileContent" = binary });
    try j.answer(.@"Op.ShowFile", .{ .@"Git.Blame" = .{ .rev = head_sha, .path = "build.sh" } });
    const model = try j.modelOf(.FilesView);
    try expectEqual(.binary, std.meta.activeTag(model.file));
    try expectEqualStrings("This is a binary file", t.FileArea.text(.binary));

    // The menu of a file the tree lists has the file's items; Show File History among them.
    j.send(.@"files.file.contextMenu", .{ .path = "src/app.js" });
    try j.expectStack(&.{ .FilesView, .TreeFileContextMenu });
    try expect(try j.can(.@"file.history"));
    try expect(try j.can(.@"file.copyPath"));
}
