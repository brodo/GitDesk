//! Journeys: the split layout of a diff. Its rows are pairs: a removed line on the left beside
//! the added line that replaces it on the right, a line of context on both sides, and the header
//! of a hunk across them, as GitHub Desktop pairs them (docs/decisions.md). Each side names its
//! own row of the unified rows, which the actions on lines take.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const linesOf = journey.linesOf;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The newest Op.LoadDiff reads `diff`, then the status of `demo`, unchanged.
fn showDiff(j: *Journey, diff: t.LoadedDiff) !void {
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Status" = j.status(.{}) });
}

/// The diff settings show diffs side by side.
fn split(j: *Journey) !void {
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.layout.set", .{ .layout = .split });
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    j.send(.@"diffSettings.close", {});
}

/// The diff the changes view shows.
fn shown(j: *Journey) !t.DiffView {
    return linesOf((try j.shown()).top().view_model.ChangesView);
}

/// A hunk of `app.js` whose lines are `lines`, as many of the old file and the new as they hold.
fn hunkOf(lines: []const t.DiffLine) t.DiffHunk {
    var old: u32 = 0;
    var new: u32 = 0;
    for (lines) |line| {
        if (line.kind != .added) old += 1;
        if (line.kind != .removed) new += 1;
    }
    return .{ .header = "@@ -1 +1 @@", .oldStart = 1, .oldLines = old, .newStart = 1, .newLines = new, .lines = lines };
}

/// The diff of `app.js` of one hunk of `lines`, which grows down: the file has lines below it.
fn diffOf(j: *Journey, lines: []const t.DiffLine) t.LoadedDiff {
    const hunks = j.arena.allocator().alloc(t.DiffHunk, 1) catch @panic("out of memory");
    hunks[0] = hunkOf(lines);
    hunks[0].growsDown = true;
    return .{ .path = "app.js", .hunks = hunks };
}

/// The changes view shows the diff of `app.js` of one hunk of `lines`, side by side.
fn showSplit(j: *Journey, lines: []const t.DiffLine) ![]const t.DiffPair {
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try showDiff(j, diffOf(j, lines));
    try split(j);
    const diff = try shown(j);
    try expectEqual(.split, diff.layout);
    try expectEqual(diff.pairs.total, diff.pairs.items.len);
    return diff.pairs.items;
}

/// The text of the line on `side` of `pair`, or null where the side is empty.
fn textOf(pair: t.DiffPair, comptime side: enum { left, right }) ?[]const u8 {
    const row = @field(pair, @tagName(side)) orelse return null;
    return row.text;
}

test "the unified layout has no pairs, the split one pairs a removed line with the added one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const lines: []const t.DiffLine = &.{
        .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "a" },
        .{ .kind = .removed, .oldLine = 2, .text = "let b = 1;" },
        .{ .kind = .removed, .oldLine = 3, .text = "let c = 2;" },
        .{ .kind = .added, .newLine = 2, .text = "let b = 3;" },
        .{ .kind = .added, .newLine = 3, .text = "let c = 4;" },
        .{ .kind = .context, .oldLine = 4, .newLine = 4, .text = "d" },
    };
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try showDiff(j, diffOf(j, lines));
    try expectEqual(0, (try shown(j)).pairs.total);
    try split(j);
    const diff = try shown(j);
    // The unified rows stay as they are: the actions on lines name them.
    try expectEqual(7, diff.lines.total);
    try expectEqual(5, diff.pairs.total);
    const pairs = diff.pairs.items;
    try expectEqualStrings("@@ -1 +1 @@", pairs[0].header.?.text);
    try expectEqualStrings("a", textOf(pairs[1], .left).?);
    try expectEqualStrings("a", textOf(pairs[1], .right).?);
    try expectEqualStrings("let b = 1;", textOf(pairs[2], .left).?);
    try expectEqualStrings("let b = 3;", textOf(pairs[2], .right).?);
    try expectEqualStrings("let c = 2;", textOf(pairs[3], .left).?);
    try expectEqualStrings("let c = 4;", textOf(pairs[3], .right).?);
    // Each side has its own line number and its own row.
    try expectEqual(.{ 2, 2 }, .{ pairs[2].left.?.oldLine.?, pairs[2].right.?.newLine.? });
    try expectEqual(.{ 3, 5 }, .{ pairs[2].left.?.row, pairs[2].right.?.row });
    // As many removed lines as added: the part that changed is marked, "1" in "let b = 1;" and
    // "3" in "let b = 3;", in the unified rows too.
    try expectEqual(t.TextSpan{ .start = 8, .end = 9 }, pairs[2].left.?.changed.?);
    try expectEqual(t.TextSpan{ .start = 8, .end = 9 }, pairs[2].right.?.changed.?);
    try expectEqual(t.TextSpan{ .start = 8, .end = 9 }, diff.lines.items[4].changed.?);

    // Back to the unified layout: no pairs.
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.layout.set", .{ .layout = .unified });
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    j.send(.@"diffSettings.close", {});
    try expectEqual(0, (try shown(j)).pairs.total);
}

test "more removed lines than added: the rest of the removed ones stand beside nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const pairs = try showSplit(j, &.{
        .{ .kind = .removed, .oldLine = 1, .text = "one" },
        .{ .kind = .removed, .oldLine = 2, .text = "two" },
        .{ .kind = .removed, .oldLine = 3, .text = "three" },
        .{ .kind = .added, .newLine = 1, .text = "1" },
    });
    try expectEqual(4, pairs.len);
    try expectEqualStrings("1", textOf(pairs[1], .right).?);
    try expectEqualStrings("two", textOf(pairs[2], .left).?);
    try expectEqual(null, pairs[2].right);
    try expectEqual(null, pairs[3].right);
    // An uneven run marks no part of a line.
    try expectEqual(null, pairs[1].left.?.changed);
    try expectEqual(null, pairs[1].right.?.changed);
}

test "more added lines than removed: the rest of the added ones stand beside nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const pairs = try showSplit(j, &.{
        .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "zero" },
        .{ .kind = .removed, .oldLine = 2, .text = "one" },
        .{ .kind = .added, .newLine = 2, .text = "1" },
        .{ .kind = .added, .newLine = 3, .text = "2" },
        .{ .kind = .added, .newLine = 4, .text = "3" },
    });
    try expectEqual(5, pairs.len);
    try expectEqualStrings("one", textOf(pairs[2], .left).?);
    try expectEqualStrings("1", textOf(pairs[2], .right).?);
    try expectEqual(null, pairs[3].left);
    try expectEqualStrings("2", textOf(pairs[3], .right).?);
    try expectEqual(null, pairs[4].left);
    try expectEqual(4, pairs[4].right.?.newLine.?);
}

test "removed lines alone stand on the left, added lines alone on the right" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const removed = try showSplit(j, &.{
        .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "keep" },
        .{ .kind = .removed, .oldLine = 2, .text = "gone" },
        .{ .kind = .removed, .oldLine = 3, .text = "gone too" },
    });
    try expectEqual(4, removed.len);
    for (removed[2..]) |pair| {
        try expectEqual(.removed, pair.left.?.kind);
        try expectEqual(null, pair.right);
    }

    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
    try showDiff(j, .{ .path = "notes.txt", .hunks = &.{.{
        .header = "@@ -0,0 +1,2 @@",
        .oldStart = 0,
        .oldLines = 0,
        .newStart = 1,
        .newLines = 2,
        .lines = &.{
            .{ .kind = .added, .newLine = 1, .text = "new" },
            .{ .kind = .added, .newLine = 2, .text = "file" },
        },
    }} });
    const added = (try shown(j)).pairs.items;
    try expectEqual(3, added.len);
    for (added[1..]) |pair| {
        try expectEqual(null, pair.left);
        try expectEqual(.added, pair.right.?.kind);
    }
}

test "two runs of a hunk are paired each on its own, and a long diff has the rest in its list" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const pairs = try showSplit(j, &.{
        .{ .kind = .removed, .oldLine = 1, .text = "a" },
        .{ .kind = .added, .newLine = 1, .text = "A" },
        .{ .kind = .added, .newLine = 2, .text = "A2" },
        .{ .kind = .context, .oldLine = 2, .newLine = 3, .text = "between" },
        .{ .kind = .removed, .oldLine = 3, .text = "b" },
        .{ .kind = .removed, .oldLine = 4, .text = "b2" },
        .{ .kind = .added, .newLine = 4, .text = "B" },
    });
    // The header, two pairs of the first run, the line between, two of the second.
    try expectEqual(6, pairs.len);
    try expectEqual(null, pairs[2].left); // "A2" is not paired with "b" across the context
    try expectEqualStrings("between", textOf(pairs[3], .left).?);
    try expectEqualStrings("b", textOf(pairs[4], .left).?);
    try expectEqualStrings("B", textOf(pairs[4], .right).?);
    try expectEqual(null, pairs[5].right);

    // `slice` reads any range of them, as the view model has them.
    const a = j.arena.allocator();
    const range = j.slice(a, .diffPairs, 3, 3, null).?;
    try expectEqual(3, range.len);
    try expectEqualStrings("between", range[0].diffPairs.left.?.text);
    try expectEqualStrings("b2", range[2].diffPairs.left.?.text);
    try expectEqual(0, j.slice(a, .diffPairs, 6, 5, null).?.len);

    const many = try a.alloc(t.DiffLine, 600);
    for (many[0..300], 1..) |*line, n| line.* = .{ .kind = .removed, .oldLine = @intCast(n), .text = "old" };
    for (many[300..], 1..) |*line, n| line.* = .{ .kind = .added, .newLine = @intCast(n), .text = "new" };
    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
    try showDiff(j, .{ .path = "notes.txt", .hunks = &.{hunkOf(many)} });
    const diff = try shown(j);
    try expectEqual(301, diff.pairs.total);
    try expectEqual(200, diff.pairs.items.len);
    const rest = j.slice(a, .diffPairs, 200, 1000, null).?;
    try expectEqual(101, rest.len);
    try expectEqual(.{ 300, 300 }, .{ rest[100].diffPairs.left.?.oldLine.?, rest[100].diffPairs.right.?.newLine.? });
    try expectEqual(.{ 301, 601 }, .{ rest[100].diffPairs.left.?.row, rest[100].diffPairs.right.?.row });
}

test "a click on one side of a pair names that side's line, and a drag the rows between" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const pairs = try showSplit(j, &.{
        .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "one" },
        .{ .kind = .removed, .oldLine = 2, .text = "two" },
        .{ .kind = .added, .newLine = 2, .text = "2" },
        .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "three" },
    });
    try expect((try shown(j)).selectable);
    try expectEqual(.{ .all, true }, .{ pairs[2].left.?.inclusion.?, pairs[2].left.?.toggles });
    try expectEqual(.{ .all, true }, .{ pairs[2].right.?.inclusion.?, pairs[2].right.?.toggles });
    try expectEqual(.{ null, false }, .{ pairs[1].left.?.inclusion, pairs[1].right.?.toggles });

    // A click in the gutter of the right side leaves "+2" out, and "-two" stays included.
    const right = pairs[2].right.?.row;
    j.send(.@"diff.line.toggleInclude", .{ .path = "app.js", .from = right, .to = right });
    var now = (try shown(j)).pairs.items;
    try expectEqual(.none, now[2].right.?.inclusion.?);
    try expectEqual(.all, now[2].left.?.inclusion.?);
    try expectEqual(.some, now[0].header.?.inclusion.?);

    // The menu of the gutter of the left side counts its line alone.
    const left = now[2].left.?.row;
    j.send(.@"diff.gutter.contextMenu", .{ .path = "app.js", .from = left, .to = left });
    try j.expectStack(&.{ .ChangesView, .DiffGutterContextMenu });
    const menu = (try j.shown()).top().view_model.DiffGutterContextMenu;
    try expectEqualStrings("Discard Line\u{2026}", menu.discardLines.?);
    j.send(.dismiss, {});

    // A drag from the left side of the pair to its right names the rows from one to the other:
    // it starts at "-two", included, and leaves out both.
    j.send(.@"diff.line.toggleInclude", .{ .path = "app.js", .from = left, .to = right });
    now = (try shown(j)).pairs.items;
    try expectEqual(.{ .none, .none }, .{ now[2].left.?.inclusion.?, now[2].right.?.inclusion.? });
    // The header of the hunk toggles it whole.
    j.send(.@"diff.hunk.toggleInclude", .{ .path = "app.js", .hunk = now[0].header.?.hunk });
    now = (try shown(j)).pairs.items;
    try expectEqual(.{ .all, .all }, .{ now[2].left.?.inclusion.?, now[2].right.?.inclusion.? });
}

test "a hunk after expansion pairs its lines of context, and white space hidden picks no side" {
    const j = try Journey.start(.{});
    defer j.destroy();
    _ = try showSplit(j, &.{
        .{ .kind = .removed, .oldLine = 1, .text = "a" },
        .{ .kind = .added, .newLine = 1, .text = "b" },
    });
    // Nothing is hidden above the hunk: the header of the pair has no control, as the unified row
    // has none; the row after the hunk grows it down, in either layout.
    var header = (try shown(j)).pairs.items[0].header.?;
    try expectEqual(.none, header.expansion);
    try expectEqual(.none, (try shown(j)).lines.items[0].expansion);
    const end = (try shown(j)).end.?;
    try expectEqual(.{ .down, 0 }, .{ end.expansion, end.above });
    j.send(.@"diff.expand", .{ .hunk = end.above, .direction = .down });
    _ = try j.request(.@"Op.LoadDiff");
    // It grew to the end of the file: it grows no more.
    var grown = hunkOf(&.{
        .{ .kind = .removed, .oldLine = 1, .text = "a" },
        .{ .kind = .added, .newLine = 1, .text = "b" },
        .{ .kind = .context, .oldLine = 2, .newLine = 2, .text = "more" },
        .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "and more" },
    });
    grown.growsDown = false;
    try showDiff(j, .{ .path = "app.js", .hunks = &.{grown} });
    var pairs = (try shown(j)).pairs.items;
    header = pairs[0].header.?;
    try expectEqual(.none, header.expansion);
    try expectEqual(null, (try shown(j)).end);
    try expectEqual(4, pairs.len);
    try expectEqualStrings("a", textOf(pairs[1], .left).?);
    try expectEqualStrings("b", textOf(pairs[1], .right).?);
    try expectEqual(.{ 3, 3 }, .{ pairs[3].left.?.oldLine.?, pairs[3].right.?.newLine.? });
    try expectEqual(5, pairs[3].left.?.row);

    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.hideWhitespace.toggle", {});
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"State.ShowDiffs" = {} });
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Status" = j.status(.{}) });
    // The diff is read again hiding white space, as far as it was expanded: the line whose
    // indentation alone changed is context, as the new file has it.
    const again = try j.step(.@"Op.SaveDiffSettings", .@"Git.Diff");
    try expect(again.hideWhitespace and again.extent == .expanded);
    var hidden = hunkOf(&.{
        .{ .kind = .removed, .oldLine = 1, .text = "a" },
        .{ .kind = .added, .newLine = 1, .text = "b" },
        .{ .kind = .context, .oldLine = 2, .newLine = 2, .text = "    more" },
        .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "and more" },
    });
    hidden.growsDown = false;
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Diff" = .{ .path = "app.js", .hunks = &.{hidden} } });
    j.send(.@"diffSettings.close", {});
    const diff = try shown(j);
    try expect(diff.hideWhitespace and !diff.selectable);
    pairs = diff.pairs.items;
    try expectEqual(4, pairs.len);
    try expectEqualStrings("    more", textOf(pairs[2], .left).?);
    try expectEqualStrings("    more", textOf(pairs[2], .right).?);
    try expectEqual(.{ 2, 2 }, .{ pairs[2].left.?.oldLine.?, pairs[2].right.?.newLine.? });
    for (pairs) |pair| {
        if (pair.left) |side| try expect(!side.toggles);
        if (pair.right) |side| try expect(!side.toggles);
    }

    // A file of white space alone says so in the split layout too, and has no pairs.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try expect((try j.step(.@"Op.RefreshStatus", .@"Git.Diff")).hideWhitespace);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Diff" = .{ .path = "app.js", .onlyWhitespace = true } });
    try expectEqual(.onlyWhitespace, (try j.shown()).top().view_model.ChangesView.diff);
    try expectEqual(0, j.slice(j.arena.allocator(), .diffPairs, 0, 5, null).?.len);
}

test "a binary file and a diff without lines have no pairs, and say why" {
    const j = try Journey.start(.{});
    defer j.destroy();
    _ = try showSplit(j, &.{.{ .kind = .added, .newLine = 1, .text = "x" }});
    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
    try showDiff(j, .{ .path = "notes.txt", .content = .binary });
    try expectEqual(.binary, (try j.shown()).top().view_model.ChangesView.diff);
    try expectEqual(0, j.slice(j.arena.allocator(), .diffPairs, 0, 5, null).?.len);
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    // While the diff is read, there is none to slice.
    try expectEqual(null, j.slice(j.arena.allocator(), .diffPairs, 0, 5, null));
    try showDiff(j, .{ .path = "app.js" });
    try expectEqual(.noLinesChanged, (try j.shown()).top().view_model.ChangesView.diff);
    try expectEqual(0, j.slice(j.arena.allocator(), .diffPairs, 0, 5, null).?.len);
}

test "the history pairs the lines of a commit's file" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    const commits: []const t.CommitInfo = &.{
        .{ .sha = "b2", .summary = "Change app.js", .pushed = true, .tags = &.{}, .selected = false },
    };
    j.notify(.{ .status = j.status(.{ .commits = commits }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    const files: []const t.ChangedFile = &.{.{ .path = "app.js", .kind = .modified }};
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, j.status(.{
        .commits = commits,
    }));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
        .path = "app.js",
        .hunks = &.{hunkOf(&.{
            .{ .kind = .removed, .oldLine = 1, .text = "let app;" },
            .{ .kind = .added, .newLine = 1, .text = "let app = 1;" },
        })},
    } }, j.status(.{ .commits = commits }));
    try split(j);
    const diff = switch ((try j.shown()).top().view_model.HistoryView.diff) {
        .lines => |lines| lines,
        else => return error.TestExpectedLines,
    };
    try expectEqual(2, diff.pairs.total);
    try expectEqualStrings("let app;", diff.pairs.items[1].left.?.text);
    try expectEqualStrings("let app = 1;", diff.pairs.items[1].right.?.text);
    // A commit's lines say nothing of the next commit.
    try expectEqual(.{ null, false }, .{ diff.pairs.items[1].right.?.inclusion, diff.pairs.items[1].right.?.toggles });
    const range = j.slice(j.arena.allocator(), .diffPairs, 1, 1, null).?;
    try expectEqualStrings("let app = 1;", range[0].diffPairs.right.?.text);
}
