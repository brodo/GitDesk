//! The diff that is shown: its rows, as a view lists them, and the lines
//! an expanded diff shows. A diff is hunks of lines in the model
//! (types.zig, `DiffHunk`); a view gets them as one flat list of rows, the
//! header of each hunk followed by its lines, of which the view model
//! carries the first and `slice` any range.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const lines = @import("lines.zig");
const t = core.t;
const must = uim.must;
const expect = std.testing.expect;

/// How many rows of a diff a view model carries.
pub const range = 200;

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

/// What the rows of a diff say of the next commit (docs/adr/index.md#0112), and of growing.
pub const Marks = struct {
    /// Whether the next commit includes each line of the hunks, in their order; null for a diff
    /// that is not of a change, whose rows say nothing of it.
    picks: ?[]const bool = null,
    /// A click in the gutter toggles a changed line or a hunk.
    toggles: bool = false,
    /// The view offers `diff.expand`: the header of a hunk says which ways it grows.
    grows: bool = false,
};

/// The rows `offset` to `offset + limit` of `hunks`, or those there are, with what `marks` says
/// of them. They point into the hunks.
pub fn rows(a: Allocator, hunks: []const t.DiffHunk, offset: usize, limit: usize, marks: Marks) []const t.DiffRow {
    var out: std.ArrayList(t.DiffRow) = .empty;
    var at: usize = 0;
    // The index of the first line of the hunk, among the lines of all hunks.
    var first_line: usize = 0;
    for (hunks, 0..) |hunk, index| {
        if (out.items.len == limit) break;
        const end = at + 1 + hunk.lines.len;
        defer at = end;
        defer first_line += hunk.lines.len;
        if (end <= offset) continue;
        const picks: ?[]const bool = if (marks.picks) |all| all[first_line..][0..hunk.lines.len] else null;
        const has_change = for (hunk.lines) |line| {
            if (lines.isChange(line)) break true;
        } else false;
        if (at >= offset) must(out.append(a, .{
            .kind = .hunk,
            .hunk = @intCast(index),
            .growsUp = marks.grows and hunk.growsUp,
            .growsDown = marks.grows and hunk.growsDown,
            .text = hunk.header,
            .inclusion = if (picks) |p| (if (has_change) lines.inclusionOf(hunk.lines, p) else null) else null,
            .toggles = marks.toggles and has_change,
        }));
        const first = if (offset > at) offset - at - 1 else 0;
        for (hunk.lines[first..], first..) |line, i| {
            if (out.items.len == limit) break;
            const change = lines.isChange(line);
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
                .inclusion = if (picks) |p| (if (!change) null else if (p[i]) .all else .none) else null,
                .toggles = marks.toggles and change,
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

test "the rows of a diff are the header of each hunk and its lines, in any range" {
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
        .{
            .header = "@@ -9 +9 @@",
            .oldStart = 9,
            .oldLines = 1,
            .newStart = 9,
            .newLines = 1,
            .growsUp = true,
            .lines = &.{.{ .kind = .context, .oldLine = 9, .newLine = 9, .text = "nine" }},
        },
    };
    try expectEqual(6, rowCount(hunks));
    const all = rows(a, hunks, 0, 100, .{});
    try expectEqual(6, all.len);
    try expectEqual(.hunk, all[0].kind);
    try expectEqualStrings("@@ -1,2 +1,2 @@", all[0].text);
    // A view that expands nothing says no hunk grows; one that does says which ways each does.
    try expect(!all[4].growsUp);
    const growing = rows(a, hunks, 0, 100, .{ .grows = true });
    try expectEqual(.{ false, false }, .{ growing[0].growsUp, growing[0].growsDown });
    try expectEqual(.{ true, false }, .{ growing[4].growsUp, growing[4].growsDown });
    try expect(!growing[5].growsUp); // a line, no header
    try expectEqual(.removed, all[2].kind);
    try expectEqual(2, all[2].oldLine.?);
    try expectEqual(null, all[2].newLine);
    try expect(all[3].noNewline);
    try expectEqual(.hunk, all[4].kind);
    try expectEqual(1, all[5].hunk);
    // A diff that is not of a change says nothing of the next commit.
    try expectEqual(null, all[2].inclusion);
    try expect(!all[2].toggles);

    // A range that starts inside a hunk and ends inside the next.
    const middle = rows(a, hunks, 2, 3, .{});
    try expectEqual(3, middle.len);
    try expectEqualStrings("two", middle[0].text);
    try expectEqualStrings("@@ -9 +9 @@", middle[2].text);
    try expectEqual(1, rows(a, hunks, 5, 10, .{}).len);
    try expectEqual(0, rows(a, hunks, 6, 10, .{}).len);
    try expectEqual(0, rows(a, hunks, 0, 0, .{}).len);

    // A change: each changed line says whether it is included, a hunk how many of its lines are.
    const picks: []const bool = &.{ true, false, true, true };
    const marked = rows(a, hunks, 0, 100, .{ .picks = picks, .toggles = true });
    try expectEqual(.{ .some, true }, .{ marked[0].inclusion.?, marked[0].toggles });
    try expectEqual(.{ null, false }, .{ marked[1].inclusion, marked[1].toggles }); // context
    try expectEqual(.{ .none, true }, .{ marked[2].inclusion.?, marked[2].toggles });
    try expectEqual(.all, marked[3].inclusion.?);
    try expectEqual(.{ null, false }, .{ marked[4].inclusion, marked[4].toggles }); // no changed line
    // The range of the second hunk reads its own picks.
    const later = rows(a, hunks, 3, 2, .{ .picks = picks, .toggles = true });
    try expectEqual(.all, later[0].inclusion.?);
    try expectEqual(null, later[1].inclusion);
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
        // One line of the new file, which replaced one of the old.
        .{ .header = "", .oldStart = 120, .oldLines = 1, .newStart = 120, .newLines = 1, .lines = &.{} },
    };
    try std.testing.expectEqualSlices(
        t.LineSpan,
        &.{ .{ .from = 7, .to = 13 }, .{ .from = 50, .to = 57 }, .{ .from = 120, .to = 120 } },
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
    try expectEqual(null, spans(a, hunks, 4, .up)); // no such hunk
}
