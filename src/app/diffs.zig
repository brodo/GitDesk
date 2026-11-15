//! The diff that is shown: its rows, as a view lists them, and the lines
//! an expanded diff shows. A diff is hunks of lines in the model
//! (types.zig, `DiffHunk`); a view gets them as one flat list of rows, the
//! header of each hunk followed by its lines, of which the view model
//! carries the first and `slice` any window.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const t = core.t;
const must = uim.must;
const expect = std.testing.expect;

/// How many rows of a diff a view model carries.
pub const window = 200;

/// How many lines an expansion adds to a hunk in one direction.
pub const expand_step = 20;

/// What the diff area shows: the rows of `diff`, a diff of `content`, or
/// why there are none. Without a diff, whether the working tree
/// `has_changes` says which.
pub fn area(diff: ?t.DiffView, content: t.DiffContent, has_changes: bool) t.DiffArea {
    const shown = diff orelse return if (has_changes) .nothingSelected else .noChanges;
    if (shown.lines.total != 0) return .{ .lines = shown };
    return switch (content) {
        .text => .noLinesChanged,
        .binary => .binary,
        .tooLong => .tooLong,
    };
}

/// How many rows `hunks` are: a header and the lines of each.
pub fn rowCount(hunks: []const t.DiffHunk) u32 {
    var n: usize = 0;
    for (hunks) |hunk| n += 1 + hunk.lines.len;
    return @intCast(n);
}

/// The rows `offset` to `offset + limit` of `hunks`, or those there are.
/// They point into the hunks.
pub fn rows(a: Allocator, hunks: []const t.DiffHunk, offset: usize, limit: usize) []const t.DiffRow {
    var out: std.ArrayList(t.DiffRow) = .empty;
    var at: usize = 0;
    for (hunks, 0..) |hunk, index| {
        if (out.items.len == limit) break;
        const end = at + 1 + hunk.lines.len;
        defer at = end;
        if (end <= offset) continue;
        if (at >= offset) must(out.append(a, .{ .kind = .hunk, .hunk = @intCast(index), .text = hunk.header }));
        const first = if (offset > at) offset - at - 1 else 0;
        for (hunk.lines[first..]) |line| {
            if (out.items.len == limit) break;
            must(out.append(a, .{
                .kind = switch (line.kind) {
                    .context => .context,
                    .added => .added,
                    .removed => .removed,
                },
                .hunk = @intCast(index),
                .oldLine = line.oldLine,
                .newLine = line.newLine,
                .text = line.text,
                .noNewline = line.noNewline,
            }));
        }
    }
    return out.items;
}

/// The lines of the new file that `hunks` show, one span per hunk that
/// holds any, with the hunk `expanded` grown by `expand_step` lines in
/// `direction`, or both ways without one. Null if there is no such hunk.
pub fn spans(
    a: Allocator,
    hunks: []const t.DiffHunk,
    expanded: ?u32,
    direction: ?t.Direction,
) ?[]const t.LineSpan {
    if (expanded) |index| if (index >= hunks.len) return null;
    var out: std.ArrayList(t.LineSpan) = .empty;
    for (hunks, 0..) |hunk, index| {
        // A hunk without a line of the new file starts after the line `newStart`.
        var from: u32 = if (hunk.newLines == 0) hunk.newStart + 1 else hunk.newStart;
        var to: u32 = hunk.newStart + hunk.newLines; // the line after the last
        if (hunk.newLines == 0) to = from;
        if (expanded != null and expanded.? == index) {
            if (direction != .down) from = @max(1, from -| expand_step);
            if (direction != .up) to +|= expand_step;
        }
        if (to > from) must(out.append(a, .{ .from = @max(1, from), .to = to - 1 }));
    }
    return out.items;
}

test "the rows of a diff are the header of each hunk and its lines, in any window" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualStrings = std.testing.expectEqualStrings;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const hunks: []const t.DiffHunk = &.{
        .{ .header = "@@ -1,2 +1,2 @@", .oldStart = 1, .oldLines = 2, .newStart = 1, .newLines = 2, .lines = &.{
            .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "one" },
            .{ .kind = .removed, .oldLine = 2, .text = "two" },
            .{ .kind = .added, .newLine = 2, .text = "2", .noNewline = true },
        } },
        .{ .header = "@@ -9 +9 @@", .oldStart = 9, .oldLines = 1, .newStart = 9, .newLines = 1, .lines = &.{
            .{ .kind = .context, .oldLine = 9, .newLine = 9, .text = "nine" },
        } },
    };
    try expectEqual(6, rowCount(hunks));
    const all = rows(a, hunks, 0, 100);
    try expectEqual(6, all.len);
    try expectEqual(.hunk, all[0].kind);
    try expectEqualStrings("@@ -1,2 +1,2 @@", all[0].text);
    try expectEqual(.removed, all[2].kind);
    try expectEqual(2, all[2].oldLine.?);
    try expectEqual(null, all[2].newLine);
    try expect(all[3].noNewline);
    try expectEqual(.hunk, all[4].kind);
    try expectEqual(1, all[5].hunk);

    // A window that starts inside a hunk and ends inside the next.
    const middle = rows(a, hunks, 2, 3);
    try expectEqual(3, middle.len);
    try expectEqualStrings("two", middle[0].text);
    try expectEqualStrings("@@ -9 +9 @@", middle[2].text);
    try expectEqual(1, rows(a, hunks, 5, 10).len);
    try expectEqual(0, rows(a, hunks, 6, 10).len);
    try expectEqual(0, rows(a, hunks, 0, 0).len);
}

test "an expanded hunk shows more lines in the direction asked for" {
    const expectEqual = std.testing.expectEqual;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const hunks: []const t.DiffHunk = &.{
        .{ .header = "", .oldStart = 7, .oldLines = 7, .newStart = 7, .newLines = 7, .lines = &.{} },
        .{ .header = "", .oldStart = 50, .oldLines = 7, .newStart = 50, .newLines = 8, .lines = &.{} },
        // Lines were removed after line 90 of the new file, with no context.
        .{ .header = "", .oldStart = 91, .oldLines = 2, .newStart = 90, .newLines = 0, .lines = &.{} },
    };
    try std.testing.expectEqualSlices(
        t.LineSpan,
        &.{ .{ .from = 7, .to = 13 }, .{ .from = 50, .to = 57 } },
        spans(a, hunks, null, null).?,
    );
    const up = spans(a, hunks, 0, .up).?;
    try expectEqual(.{ 1, 13 }, .{ up[0].from, up[0].to }); // not before the first line
    const down = spans(a, hunks, 1, .down).?;
    try expectEqual(.{ 50, 77 }, .{ down[1].from, down[1].to });
    const both = spans(a, hunks, 1, null).?;
    try expectEqual(.{ 30, 77 }, .{ both[1].from, both[1].to });
    const around = spans(a, hunks, 2, null).?;
    try expectEqual(.{ 71, 110 }, .{ around[2].from, around[2].to });
    try expectEqual(null, spans(a, hunks, 3, .up)); // no such hunk
}
