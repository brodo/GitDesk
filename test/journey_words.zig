//! Journeys: the layout Words of a diff. A changed line is drawn once, as the new file has it,
//! with the words removed and added marked in it; a row of a run stands for the run in its
//! gutter, by the unified rows the actions on lines take
//! (docs/adr/0289-the-diff-compares-by-words.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const linesOf = journey.linesOf;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The diff settings show diffs in `layout`.
fn showIn(j: *Journey, layout: t.Layout) !void {
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.layout.set", .{ .layout = layout });
    const settings = (try j.request(.@"Op.SaveDiffSettings")).request.@"Op.SaveDiffSettings";
    try expectEqual(layout, settings.layout);
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    j.send(.dismiss, {});
}

/// The diff the changes view shows.
fn shown(j: *Journey) !t.DiffView {
    return linesOf((try j.shown()).top().view_model.ChangesView);
}

/// Whether the next commit includes each changed line of the unified rows shown, in their order.
fn picked(j: *Journey) ![]const ?t.Inclusion {
    const diff = try shown(j);
    const out = try j.arena.allocator().alloc(?t.Inclusion, diff.lines.items.len);
    for (out, diff.lines.items) |*inclusion, row| inclusion.* = row.inclusion;
    return out;
}

const lines: []const t.DiffLine = &.{
    .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "let total = 0;" },
    .{ .kind = .removed, .oldLine = 2, .text = "total += count;" },
    .{ .kind = .added, .newLine = 2, .text = "total += amount;" },
    .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "return total;" },
    .{ .kind = .removed, .oldLine = 4, .text = "one" },
    .{ .kind = .removed, .oldLine = 5, .text = "two" },
    .{ .kind = .added, .newLine = 4, .text = "one two" },
};

test "Words draws a changed line once, picks by the run, and switching back changes no pick" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    const hunk: t.DiffHunk = .{
        .header = "@@ -1,5 +1,4 @@",
        .oldStart = 1,
        .oldLines = 5,
        .newStart = 1,
        .newLines = 4,
        .lines = lines,
    };
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js", .hunks = &.{hunk} } });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Status" = j.status(.{}) });
    // A line of the second run left out in the unified layout.
    j.send(.@"diff.line.toggleInclude", .{ .path = "app.js", .from = 6, .to = 6 });
    const before = try picked(j);
    try expectEqual(.none, before[5].?);

    try showIn(j, .words);
    var diff = try shown(j);
    try expectEqual(.words, diff.layout);
    // The unified rows stay as they are, and the split layout has none.
    try expectEqual(8, diff.lines.total);
    try expectEqual(0, diff.pairs.total);
    // The header, two lines of context and a row of each run.
    try expectEqual(5, diff.words.total);
    var rows = diff.words.items;
    try expectEqual(diff.words.total, rows.len);
    try expectEqual(.changed, rows[2].kind);
    try expectEqualStrings("total += countamount;", rows[2].text);
    try expectEqualStrings("one\u{23CE} two", rows[4].text);
    // The second run's row stands for both its removed lines and its added one, partly included.
    try expectEqual(t.RowSpan{ .from = 6, .to = 8 }, rows[4].lines.?);
    try expectEqual(.{ .some, true }, .{ rows[4].inclusion.?, rows[4].toggles });
    try expectEqual(.all, rows[2].inclusion.?);
    // Its range, as a shell reads it, is the same.
    const range = j.slice(j.arena.allocator(), .diffWords, 4, 10, null).?;
    try expectEqual(1, range.len);
    try expectEqualStrings("one\u{23CE} two", range[0].diffWords.text);

    // Text selected and copied as drawn, the removed words too.
    j.send(.@"diff.text.selectAll", .{});
    rows = (try shown(j)).words.items;
    try expectEqual(t.TextSpan{ .start = 0, .end = @intCast(rows[4].text.len) }, rows[4].selected.?);
    j.send(.@"diff.copy", {});
    const text = (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text;
    try expectEqualStrings(
        "@@ -1,5 +1,4 @@\nlet total = 0;\ntotal += countamount;\nreturn total;\none\u{23CE} two",
        text,
    );
    try j.finishEmpty(.@"Op.CopyToClipboard");
    // Words selected name rows of Words: the unified rows show none of them.
    try expectEqual(null, (try shown(j)).lines.items[2].selected);

    // Back to the unified layout: the picks are those made before, and no text of Words is selected.
    try showIn(j, .unified);
    diff = try shown(j);
    try expectEqual(0, diff.words.total);
    try std.testing.expectEqualSlices(?t.Inclusion, before, try picked(j));
    try expect(!try j.can(.@"diff.copy"));

    // A click in the gutter of the run's row in Words includes all of it: its first line decides.
    try showIn(j, .words);
    try expect(try j.can(.@"diff.copy"));
    const run = (try shown(j)).words.items[4].lines.?;
    j.send(.@"diff.line.toggleInclude", .{ .path = "app.js", .from = run.from, .to = run.to });
    rows = (try shown(j)).words.items;
    try expectEqual(.all, rows[4].inclusion.?);
    try showIn(j, .unified);
    for ((try picked(j))[5..8]) |inclusion| try expectEqual(.all, inclusion.?);
}
