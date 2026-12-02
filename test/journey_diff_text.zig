//! Journeys: the text of a diff, selected and copied, and the menu over it. A selection is of the
//! rows of the unified layout, from a place in the text of one to a place in another, of every
//! line or of one side's in the split layout, as GitHub Desktop selects within the column a
//! selection starts in; a copy is the text selected without the signs and the line numbers
//! (docs/decisions.md). The fake git holds no text of a file, so these hold the text copied.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const linesOf = journey.linesOf;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The lines of `app.js`'s hunk: a, then "let b = 1;" replaced by "let b = 3;", then d. Its rows,
/// from 1: the header, a, -let b = 1;, +let b = 3;, d.
const lines: []const t.DiffLine = &.{
    .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "a" },
    .{ .kind = .removed, .oldLine = 2, .text = "let b = 1;" },
    .{ .kind = .added, .newLine = 2, .text = "let b = 3;" },
    .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "d" },
};

/// The diff of `app.js` of one hunk of `of`, which grows down where `grows`.
fn diffOf(j: *Journey, of: []const t.DiffLine, grows: bool) t.LoadedDiff {
    const hunks = j.arena.allocator().alloc(t.DiffHunk, 1) catch @panic("out of memory");
    hunks[0] = .{
        .header = "@@ -1,3 +1,3 @@",
        .oldStart = 1,
        .oldLines = 3,
        .newStart = 1,
        .newLines = 3,
        .lines = of,
        .growsDown = grows,
    };
    return .{ .path = "app.js", .hunks = hunks };
}

/// The newest Op.LoadDiff reads `diff`, then the status of `demo`, unchanged.
fn showDiff(j: *Journey, diff: t.LoadedDiff) !void {
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Status" = j.status(.{}) });
}

/// The diff the changes view shows.
fn shown(j: *Journey) !t.DiffView {
    return linesOf((try j.shown()).top().view_model.ChangesView);
}

/// What `diff.copy` puts on the clipboard.
fn copied(j: *Journey) ![]const u8 {
    j.send(.@"diff.copy", {});
    const text = (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text;
    const kept = try j.arena.allocator().dupe(u8, text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    return kept;
}

fn place(row: u32, offset: u32) t.TextPlace {
    return .{ .row = row, .offset = offset };
}

test "lines of a diff selected are copied without their signs, and the selection shows on its rows" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try showDiff(j, diffOf(j, lines, true));
    // Nothing is selected: nothing is copied, and every row says so.
    try expect(try j.can(.@"diff.text.select") and try j.can(.@"diff.text.selectAll"));
    try expect(!try j.can(.@"diff.copy"));
    for ((try shown(j)).lines.items) |row| try expectEqual(null, row.selected);

    // From the middle of a to the end of the removed line: every line between, whole.
    j.send(.@"diff.text.select", .{ .start = place(2, 0), .end = place(3, 10) });
    try j.expectStack(&.{.ChangesView});
    const rows = (try shown(j)).lines.items;
    try expectEqual(null, rows[0].selected);
    try expectEqual(t.TextSpan{ .start = 0, .end = 1 }, rows[1].selected.?);
    try expectEqual(t.TextSpan{ .start = 0, .end = 10 }, rows[2].selected.?);
    try expectEqual(null, rows[3].selected);
    try expect(try j.can(.@"diff.copy"));
    try expectEqualStrings("a\nlet b = 1;", try copied(j));
    // The selection stays after the copy.
    try expect(try j.can(.@"diff.copy"));

    // Part of a line: "b = 3".
    j.send(.@"diff.text.select", .{ .start = place(4, 4), .end = place(4, 9) });
    try expectEqualStrings("b = 3", try copied(j));

    // A selection the diff can't hold changes nothing, and says nothing.
    j.send(.@"diff.text.select", .{ .start = place(4, 0), .end = place(9, 0) });
    j.send(.@"diff.text.select", .{ .start = place(4, 4), .end = place(4, 11) });
    j.send(.@"diff.text.select", .{ .start = place(4, 4), .end = place(3, 0) });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("b = 3", try copied(j));

    // A click in a text view puts the insertion point between two characters: nothing to copy,
    // and the row it is on says where it is.
    j.send(.@"diff.text.select", .{ .start = place(4, 4), .end = place(4, 4) });
    try expect(!try j.can(.@"diff.copy"));
    try expectEqual(t.TextSpan{ .start = 4, .end = 4 }, (try shown(j)).lines.items[3].selected.?);

    // Another file selected has none of it selected.
    j.send(.@"changes.file.select", .{ .path = "README.md" });
    try expect(!try j.can(.@"diff.copy"));
}

test "the menu of a diff's text copies, selects all and shows the whole file, then hides it again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try showDiff(j, diffOf(j, lines, true));
    j.send(.@"diff.text.contextMenu", .{});
    try j.expectStack(&.{ .ChangesView, .DiffTextContextMenu });
    // Nothing is selected: Copy is not offered; Select All is, and the file has more lines.
    try expect(!try j.can(.@"diff.copy"));
    try expect(try j.can(.@"diff.text.selectAll") and try j.can(.@"diff.expandWholeFile"));
    try expect(!try j.can(.@"diff.collapseExpanded"));
    j.send(.@"diff.text.selectAll", .{});
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("@@ -1,3 +1,3 @@\na\nlet b = 1;\nlet b = 3;\nd", try copied(j));

    // Expand Whole File asks for the file whole; its rows are others, and nothing is selected.
    j.send(.@"diff.text.contextMenu", .{});
    try expect(try j.can(.@"diff.copy"));
    j.send(.@"diff.expandWholeFile", {});
    try j.expectStack(&.{.ChangesView});
    const whole = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    try expectEqualStrings("app.js", whole.extent.wholeFile.working.path);
    const more: []const t.DiffLine = &.{
        .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "a" },
        .{ .kind = .removed, .oldLine = 2, .text = "let b = 1;" },
        .{ .kind = .added, .newLine = 2, .text = "let b = 3;" },
        .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "d" },
        .{ .kind = .context, .oldLine = 4, .newLine = 4, .text = "e" },
    };
    try showDiff(j, diffOf(j, more, false));
    try expect(!try j.can(.@"diff.copy"));
    // The file shows whole: it grows no more, and what it showed can be hidden again, from the menu
    // and from View.
    try expect(!try j.can(.@"diff.expandWholeFile") and try j.can(.@"diff.collapseExpanded"));
    j.send(.@"diff.text.contextMenu", .{});
    try expect(!try j.can(.@"diff.expandWholeFile") and try j.can(.@"diff.collapseExpanded"));
    j.send(.@"diff.collapseExpanded", {});
    try j.expectStack(&.{.ChangesView});
    const plain = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    try expectEqualStrings("app.js", plain.extent.plain.working.path);
    try showDiff(j, diffOf(j, lines, true));
    try expect(try j.can(.@"diff.expandWholeFile") and !try j.can(.@"diff.collapseExpanded"));
}

test "the whole file, and the diff as it was, are asked for hiding white space while it is hidden" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try showDiff(j, diffOf(j, lines, true));
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.hideWhitespace.toggle", {});
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"State.ShowDiffs" = {} });
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Status" = j.status(.{}) });
    try expect((try j.step(.@"Op.SaveDiffSettings", .@"Git.Diff")).hideWhitespace);
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Diff" = diffOf(j, lines, true) });
    j.send(.dismiss, {});
    j.send(.@"diff.text.contextMenu", .{});
    j.send(.@"diff.expandWholeFile", {});
    try expect((try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff".hideWhitespace);
    try showDiff(j, diffOf(j, lines, false));
    j.send(.@"diff.collapseExpanded", {});
    const plain = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    try expect(plain.hideWhitespace and plain.extent == .plain);
}

test "a diff read again with the same text keeps what is selected of it, one with other text not" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try showDiff(j, diffOf(j, lines, true));
    j.send(.@"diff.text.select", .{ .start = place(2, 0), .end = place(2, 1) });
    // A hunk grown by the button reads other rows.
    j.send(.@"diff.expand", .{ .hunk = 0, .direction = .down });
    try showDiff(j, diffOf(j, lines, true));
    try expectEqualStrings("a", try copied(j));
    j.send(.@"diff.expand", .{ .hunk = 0, .direction = .down });
    const more: []const t.DiffLine = &.{
        .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "a" },
        .{ .kind = .context, .oldLine = 2, .newLine = 2, .text = "z" },
    };
    try showDiff(j, diffOf(j, more, false));
    try expect(!try j.can(.@"diff.copy"));
}

test "a commit's diff in the history is copied, shown whole and hidden again; the stash's is copied" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, j.status(.{}));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diffOf(j, lines, true) }, j.status(.{}));
    try j.expectStack(&.{.HistoryView});
    j.send(.@"diff.text.select", .{ .start = place(4, 0), .end = place(4, 10) });
    try expectEqualStrings("let b = 3;", try copied(j));
    // From the view, as View › Expand Whole File and Collapse Expanded Lines send them.
    j.send(.@"diff.expandWholeFile", {});
    const whole = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    try expectEqualStrings("app.js", whole.extent.wholeFile.commit.path);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diffOf(j, lines, false) }, j.status(.{}));
    // The same text read whole: the selection stays.
    try expectEqualStrings("let b = 3;", try copied(j));
    j.send(.@"diff.collapseExpanded", {});
    const plain = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    try expectEqualStrings("app.js", plain.extent.plain.commit.path);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diffOf(j, lines, true) }, j.status(.{}));
    try expect(try j.can(.@"diff.expandWholeFile"));

    // The stash's diff grows by nothing, and its text is copied as the others'.
    const stashed = journey.app_js_modified;
    j.notify(.{ .status = j.status(.{ .stash = true, .stashFiles = stashed }) });
    j.send(.@"area.select", .{ .area = .stash });
    j.send(.@"stashFile.select", .{ .path = "app.js" });
    const status = j.status(.{ .stash = true, .stashFiles = stashed });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diffOf(j, lines, false) }, status);
    try j.expectStack(&.{.StashView});
    j.send(.@"diff.text.contextMenu", .{});
    try expect(!try j.can(.@"diff.expandWholeFile") and !try j.can(.@"diff.collapseExpanded"));
    j.send(.@"diff.text.selectAll", .{});
    try expectEqualStrings("@@ -1,3 +1,3 @@\na\nlet b = 1;\nlet b = 3;\nd", try copied(j));
}

test "in the split layout the lines of one side are selected and copied, and show on that side" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try showDiff(j, diffOf(j, lines, true));
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.layout.set", .{ .layout = .split });
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    j.send(.dismiss, {});

    // The new side, from a to d: the removed line is left out.
    j.send(.@"diff.text.select", .{ .side = .new, .start = place(2, 0), .end = place(5, 1) });
    const pairs = (try shown(j)).pairs.items;
    try expectEqual(null, pairs[1].left.?.selected);
    try expect(pairs[1].right.?.selected != null);
    try expectEqual(null, pairs[2].left.?.selected);
    try expect(pairs[2].right.?.selected != null);
    try expectEqualStrings("a\nlet b = 3;\nd", try copied(j));

    // Select All of the old side, from the menu opened on it.
    j.send(.@"diff.text.contextMenu", .{ .side = .old });
    try expectEqual(t.DiffSide.old, (try j.top()).params.DiffTextContextMenu.side.?);
    j.send(.@"diff.text.selectAll", .{ .side = .old });
    try expectEqualStrings("@@ -1,3 +1,3 @@\na\nlet b = 1;\nd", try copied(j));
}

test "the diff's rowsKey changes with what its rows say, and not with what else changes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try showDiff(j, diffOf(j, lines, true));
    const first = (try shown(j)).rowsKey;
    // A summary typed beside it changes no row.
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update" } });
    try expectEqual(first, (try shown(j)).rowsKey);
    // A selection of its text, and a line left out of the next commit, change rows.
    j.send(.@"diff.text.select", .{ .start = place(2, 0), .end = place(3, 4) });
    const selected = (try shown(j)).rowsKey;
    try expect(selected != first);
    j.send(.@"diff.line.toggleInclude", .{ .path = "app.js", .from = 4, .to = 4 });
    try expect((try shown(j)).rowsKey != selected);
}
