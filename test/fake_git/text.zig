//! The text of the files of the fake git, and what git makes of it (docs/adr/index.md#0159): the
//! lines of a text, the diff of two texts as `git diff` writes it and the executors read it
//! (src/exec/patch.zig), and a patch applied to a text as `git apply` applies it. Nothing here
//! knows a repository.

const std = @import("std");
const Allocator = std.mem.Allocator;
const gitdesk_app = @import("gitdesk_app");
const t = gitdesk_app.t;

/// The lines of context git shows around a change.
pub const context = 3;

/// A line of a text: its bytes, without the line end, and whether a line end ends it, which the
/// last line of a text may lack.
pub const Line = struct {
    text: []const u8,
    end: bool = true,

    fn eql(x: Line, y: Line) bool {
        return x.end == y.end and std.mem.eql(u8, x.text, y.text);
    }

    /// The same where white space is no part of a line, as `git diff -w` compares them: a line end
    /// is white space too.
    fn eqlIgnoringSpace(x: Line, y: Line) bool {
        var i: usize = 0;
        var j: usize = 0;
        while (true) {
            while (i < x.text.len and std.ascii.isWhitespace(x.text[i])) i += 1;
            while (j < y.text.len and std.ascii.isWhitespace(y.text[j])) j += 1;
            if (i == x.text.len or j == y.text.len) return i == x.text.len and j == y.text.len;
            if (x.text[i] != y.text[j]) return false;
            i += 1;
            j += 1;
        }
    }
};

/// The lines of `text`.
pub fn split(a: Allocator, text: []const u8) Allocator.Error![]const Line {
    var out: std.ArrayList(Line) = .empty;
    var rest = text;
    while (rest.len != 0) {
        const at = std.mem.findScalar(u8, rest, '\n') orelse {
            try out.append(a, .{ .text = rest, .end = false });
            break;
        };
        try out.append(a, .{ .text = rest[0..at] });
        rest = rest[at + 1 ..];
    }
    return out.items;
}

/// The text of `lines`.
pub fn join(a: Allocator, lines: []const Line) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (lines) |line| {
        try out.appendSlice(a, line.text);
        if (line.end) try out.append(a, '\n');
    }
    return out.items;
}

/// How a diff is read: the lines of context around a change, and whether white space is a change.
pub const Options = struct {
    context: u32 = context,
    ignore_whitespace: bool = false,
};

/// The diff of one text to another, as the executors read git's patch of it.
pub const Diff = struct {
    hunks: []t.DiffHunk,
    /// A line of it is not UTF-8, and its text has U+FFFD in place of what is not.
    not_utf8: bool = false,
};

/// What a line of the old text became in the new one.
const Op = enum { same, removed, added };

/// The diff of `old` to `new` as `git diff` writes it, with `options.context` lines of context
/// around each change: a hunk holds the changes no more than twice the context apart, a change's
/// removed lines before its added ones, and its header says where it starts, a count of one left
/// out, and the last line before it that starts with a letter, `_` or `$` (git's default
/// `funcname`). A line of context is the new text's. No hunk says whether it grows.
pub fn diff(a: Allocator, old: []const u8, new: []const u8, options: Options) Allocator.Error!Diff {
    const old_lines = try split(a, old);
    const new_lines = try split(a, new);
    const ops = try script(a, old_lines, new_lines, options.ignore_whitespace);
    var hunks: std.ArrayList(t.DiffHunk) = .empty;
    var not_utf8 = false;
    // Where each op is in the old and the new text.
    const at_old = try a.alloc(usize, ops.len + 1);
    const at_new = try a.alloc(usize, ops.len + 1);
    var i: usize = 0;
    var j: usize = 0;
    for (ops, 0..) |op, k| {
        at_old[k] = i;
        at_new[k] = j;
        if (op != .added) i += 1;
        if (op != .removed) j += 1;
    }
    at_old[ops.len] = i;
    at_new[ops.len] = j;
    const ctx: usize = options.context;
    var k: usize = 0;
    while (k < ops.len) {
        if (ops[k] == .same) {
            k += 1;
            continue;
        }
        const first = k;
        var last = k;
        // The changes after it no more than twice the context away join it.
        var next = k + 1;
        while (next < ops.len) : (next += 1) {
            if (ops[next] == .same) continue;
            if (next - last - 1 > 2 * ctx) break;
            last = next;
        }
        const start = first -| ctx;
        const end = @min(ops.len, last + 1 + ctx);
        const lines = try a.alloc(t.DiffLine, end - start);
        var c1: u32 = 0;
        var c2: u32 = 0;
        for (ops[start..end], lines, start..) |op, *line, n| {
            const o = at_old[n];
            const w = at_new[n];
            line.* = switch (op) {
                .same => .{
                    .kind = .context,
                    .oldLine = @intCast(o + 1),
                    .newLine = @intCast(w + 1),
                    .text = try utf8(a, new_lines[w].text, &not_utf8),
                    .noNewline = !new_lines[w].end,
                },
                .removed => .{
                    .kind = .removed,
                    .oldLine = @intCast(o + 1),
                    .text = try utf8(a, old_lines[o].text, &not_utf8),
                    .noNewline = !old_lines[o].end,
                },
                .added => .{
                    .kind = .added,
                    .newLine = @intCast(w + 1),
                    .text = try utf8(a, new_lines[w].text, &not_utf8),
                    .noNewline = !new_lines[w].end,
                },
            };
            if (op != .added) c1 += 1;
            if (op != .removed) c2 += 1;
        }
        const before_old: u32 = @intCast(at_old[start]);
        const before_new: u32 = @intCast(at_new[start]);
        // A side without lines is named by the line before it.
        const old_start = if (c1 == 0) before_old else before_old + 1;
        const new_start = if (c2 == 0) before_new else before_new + 1;
        var header: std.Io.Writer.Allocating = .init(a);
        const h = &header.writer;
        h.print("@@ -{d}", .{old_start}) catch return error.OutOfMemory;
        if (c1 != 1) h.print(",{d}", .{c1}) catch return error.OutOfMemory;
        h.print(" +{d}", .{new_start}) catch return error.OutOfMemory;
        if (c2 != 1) h.print(",{d}", .{c2}) catch return error.OutOfMemory;
        h.writeAll(" @@") catch return error.OutOfMemory;
        if (funcname(old_lines, before_old)) |func| h.print(" {s}", .{func}) catch return error.OutOfMemory;
        // A header is no line of the file: what it replaces says nothing of its lines.
        var header_replaced = false;
        try hunks.append(a, .{
            .header = try utf8(a, header.written(), &header_replaced),
            .oldStart = old_start,
            .oldLines = c1,
            .newStart = new_start,
            .newLines = c2,
            .lines = lines,
        });
        k = end;
    }
    return .{ .hunks = hunks.items, .not_utf8 = not_utf8 };
}

/// The line git names a hunk by that starts after the first `before` lines of `old`: the last of
/// them that starts with a letter, `_` or `$`, at most 80 bytes of it, without the white space it
/// ends with (`def_ff` of git's xdiff/xemit.c).
fn funcname(old: []const Line, before: usize) ?[]const u8 {
    var l = before;
    while (l > 0) {
        l -= 1;
        const text = old[l].text;
        if (text.len == 0) continue;
        const c = text[0];
        if (!std.ascii.isAlphabetic(c) and c != '_' and c != '$') continue;
        const capped = text[0..@min(text.len, 80)];
        return std.mem.trimEnd(u8, capped, " \t\n\r\x0b\x0c");
    }
    return null;
}

/// What each line of `old` and `new` became, as Myers' diff finds the fewest lines to remove and
/// add, a removal before an addition where either would do.
fn script(a: Allocator, old: []const Line, new: []const Line, ignore_whitespace: bool) Allocator.Error![]const Op {
    const n = old.len;
    const m = new.len;
    const max = n + m;
    if (max == 0) return &.{};
    const offset: isize = @intCast(max + 1);
    var v = try a.alloc(usize, 2 * max + 3);
    @memset(v, 0);
    var trace: std.ArrayList([]const usize) = .empty;
    var d: usize = 0;
    found: while (d <= max) : (d += 1) {
        try trace.append(a, try a.dupe(usize, v));
        const dd: isize = @intCast(d);
        var k: isize = -dd;
        while (k <= dd) : (k += 2) {
            const at: usize = @intCast(k + offset);
            var x: usize = if (k == -dd or (k != dd and v[at - 1] < v[at + 1])) v[at + 1] else v[at - 1] + 1;
            var y: usize = @intCast(@as(isize, @intCast(x)) - k);
            while (x < n and y < m and same(old[x], new[y], ignore_whitespace)) {
                x += 1;
                y += 1;
            }
            v[at] = x;
            if (x >= n and y >= m) break :found;
        }
    }
    // Back from the end, along the moves that reached it.
    var reversed: std.ArrayList(Op) = .empty;
    var x: usize = n;
    var y: usize = m;
    while (d > 0) : (d -= 1) {
        const before = trace.items[d];
        const dd: isize = @intCast(d);
        const k: isize = @as(isize, @intCast(x)) - @as(isize, @intCast(y));
        const at: usize = @intCast(k + offset);
        const down = k == -dd or (k != dd and before[at - 1] < before[at + 1]);
        const prev_x = before[if (down) at + 1 else at - 1];
        const prev_k = if (down) k + 1 else k - 1;
        const prev_y: usize = @intCast(@as(isize, @intCast(prev_x)) - prev_k);
        const mid_x = if (down) prev_x else prev_x + 1;
        while (x > mid_x) {
            x -= 1;
            y -= 1;
            try reversed.append(a, .same);
        }
        try reversed.append(a, if (down) .added else .removed);
        x = prev_x;
        y = prev_y;
    }
    while (x > 0) : (x -= 1) try reversed.append(a, .same);
    std.mem.reverse(Op, reversed.items);
    return reversed.items;
}

fn same(x: Line, y: Line, ignore_whitespace: bool) bool {
    return if (ignore_whitespace) x.eqlIgnoringSpace(y) else x.eql(y);
}

/// Says of each of `hunks` whether it grows up and down: whether a line of the new text, of
/// `count` lines, is between it and the hunk before it, or the first line, and between it and the
/// hunk after it, or the end of the text, as the executor finds it (`grow` of src/exec/patch.zig).
pub fn grow(hunks: []t.DiffHunk, count: usize) void {
    for (hunks, 0..) |*hunk, i| {
        hunk.growsUp = firstLine(hunk.*) > if (i == 0) 1 else lineAfter(hunks[i - 1]);
        hunk.growsDown = if (i + 1 < hunks.len)
            lineAfter(hunk.*) < firstLine(hunks[i + 1])
        else
            lineAfter(hunk.*) <= count;
    }
}

fn lineAfter(hunk: t.DiffHunk) u32 {
    return if (hunk.newLines == 0) hunk.newStart + 1 else hunk.newStart + hunk.newLines;
}

fn firstLine(hunk: t.DiffHunk) u32 {
    return if (hunk.newLines == 0) hunk.newStart + 1 else hunk.newStart;
}

/// The hunks that show of the `lines` of a whole text: every changed line, the context around it,
/// and the lines of the new text in `shown`, as the executor cuts an expanded diff out of the
/// patch of the whole file (`expanded` of src/exec/patch.zig).
pub fn expanded(a: Allocator, lines: []const t.DiffLine, shown: []const t.LineSpan) Allocator.Error![]t.DiffHunk {
    const visible = try a.alloc(bool, lines.len);
    @memset(visible, false);
    for ([_]bool{ true, false }) |forwards| {
        var since: usize = context + 1;
        for (0..lines.len) |step| {
            const i = if (forwards) step else lines.len - 1 - step;
            since = if (lines[i].kind != .context) 0 else since +| 1;
            if (since <= context) visible[i] = true;
        }
    }
    for (lines, visible) |line, *is| {
        const number = line.newLine orelse continue;
        for (shown) |span| if (number >= span.from and number <= span.to) {
            is.* = true;
        };
    }
    var hunks: std.ArrayList(t.DiffHunk) = .empty;
    var old: u32 = 0;
    var new: u32 = 0;
    var i: usize = 0;
    while (i < lines.len) {
        if (!visible[i]) {
            if (lines[i].oldLine) |l| old = l;
            if (lines[i].newLine) |l| new = l;
            i += 1;
            continue;
        }
        const start = i;
        var counts: [2]u32 = .{ 0, 0 };
        const before: [2]u32 = .{ old, new };
        while (i < lines.len and visible[i]) : (i += 1) {
            if (lines[i].oldLine) |l| {
                old = l;
                counts[0] += 1;
            }
            if (lines[i].newLine) |l| {
                new = l;
                counts[1] += 1;
            }
        }
        const old_start = if (counts[0] == 0) before[0] else before[0] + 1;
        const new_start = if (counts[1] == 0) before[1] else before[1] + 1;
        try hunks.append(a, .{
            .header = try std.fmt.allocPrint(a, "@@ -{d},{d} +{d},{d} @@", .{
                old_start, counts[0], new_start, counts[1],
            }),
            .oldStart = old_start,
            .oldLines = counts[0],
            .newStart = new_start,
            .newLines = counts[1],
            .lines = lines[start..i],
            .growsUp = start != 0,
            .growsDown = i != lines.len,
        });
    }
    return hunks.items;
}

/// A copy of `text` as UTF-8: every byte that is not part of it becomes U+FFFD, and `replaced` is
/// set if one did, as the executor reads a patch.
fn utf8(a: Allocator, text: []const u8, replaced: *bool) Allocator.Error![]const u8 {
    if (std.unicode.utf8ValidateSlice(text)) return text;
    replaced.* = true;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < text.len) {
        const len = std.unicode.utf8ByteSequenceLength(text[i]) catch 0;
        if (len != 0 and i + len <= text.len and std.unicode.utf8ValidateSlice(text[i..][0..len])) {
            try out.appendSlice(a, text[i..][0..len]);
            i += len;
        } else {
            try out.appendSlice(a, "\u{FFFD}");
            i += 1;
        }
    }
    return out.items;
}

/// `text` with the patch `hunks` applied, as `git apply` applies it, or taken back out of it for
/// `reverse`, as `git apply --reverse` does; null where a hunk doesn't apply. Each hunk applies
/// where the lines it keeps and removes are, exactly: from where its header says, then a line
/// further on and a line back by turns, at the first line for a hunk that starts at the first or
/// at none, and at the last for one without lines of context after its changes
/// (`apply_one_fragment` and `find_pos` of git's apply.c).
pub fn apply(a: Allocator, text: []const u8, hunks: []const t.DiffHunk, reverse: bool) Allocator.Error!?[]const u8 {
    var image: std.ArrayList(Line) = .empty;
    try image.appendSlice(a, try split(a, text));
    for (hunks) |hunk| {
        var before: std.ArrayList(Line) = .empty;
        var after: std.ArrayList(Line) = .empty;
        for (hunk.lines) |line| {
            const as: Line = .{ .text = line.text, .end = !line.noNewline };
            const removed: t.DiffLineKind = if (reverse) .added else .removed;
            const added: t.DiffLineKind = if (reverse) .removed else .added;
            const kept_before = line.kind == .context or line.kind == removed;
            const kept_after = line.kind == .context or line.kind == added;
            if (kept_before) try before.append(a, as);
            if (kept_after) try after.append(a, as);
        }
        var trailing: usize = 0;
        const lines = hunk.lines;
        while (trailing < lines.len and lines[lines.len - 1 - trailing].kind == .context) trailing += 1;
        const old_pos = if (reverse) hunk.newStart else hunk.oldStart;
        const new_pos = if (reverse) hunk.oldStart else hunk.newStart;
        const from = if (new_pos != 0) new_pos - 1 else 0;
        const at = findPos(image.items, before.items, from, old_pos <= 1, trailing == 0) orelse return null;
        try image.replaceRange(a, at, before.items.len, after.items);
    }
    return try join(a, image.items);
}

/// Where `before` is found in `image`, from the line `line` on, as `find_pos` of git's apply.c
/// looks for it.
fn findPos(image: []const Line, before: []const Line, line: usize, at_beginning: bool, at_end: bool) ?usize {
    var from = line;
    if (at_beginning) {
        from = 0;
    } else if (at_end) {
        from = if (before.len <= image.len) image.len - before.len else image.len;
    }
    from = @min(from, image.len);
    var backwards = from;
    var forwards = from;
    var current = from;
    var i: usize = 0;
    while (true) : (i += 1) {
        if (matchesAt(image, before, current, at_beginning, at_end)) return current;
        while (true) {
            if (backwards == 0 and forwards == image.len) return null;
            if (i & 1 == 1) {
                if (backwards == 0) {
                    i += 1;
                    continue;
                }
                backwards -= 1;
                current = backwards;
            } else {
                if (forwards == image.len) {
                    i += 1;
                    continue;
                }
                forwards += 1;
                current = forwards;
            }
            break;
        }
    }
}

fn matchesAt(image: []const Line, before: []const Line, at: usize, at_beginning: bool, at_end: bool) bool {
    if (at + before.len > image.len) return false;
    if (at_end and at + before.len != image.len) return false;
    if (at_beginning and at != 0) return false;
    for (image[at..][0..before.len], before) |x, y| if (!x.eql(y)) return false;
    return true;
}

const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "a diff holds each change with three lines of context, those close together in one hunk" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const old = "fn one\n a\n b\n c\n d\n e\n f\n g\n h\n i\n j\n k\n l\n m\n n\n";
    const new = "fn one\n a\n B\n c\n d\n e\n f\n g\n h\n i\n j\n k\n l\n m\n n\nlast";
    const read = try diff(a, old, new, .{});
    try expectEqual(2, read.hunks.len);
    try expectEqualStrings("@@ -1,6 +1,6 @@", read.hunks[0].header);
    try expectEqual(.removed, read.hunks[0].lines[2].kind);
    try expectEqualStrings(" b", read.hunks[0].lines[2].text);
    try expectEqual(.added, read.hunks[0].lines[3].kind);
    // The second hunk is named by the last line before it that starts with a letter.
    try expectEqualStrings("@@ -13,3 +13,4 @@ fn one", read.hunks[1].header);
    try std.testing.expect(read.hunks[1].lines[3].noNewline);
    grow(read.hunks, 16);
    try expectEqual(.{ false, true }, .{ read.hunks[0].growsUp, read.hunks[0].growsDown });
    try expectEqual(.{ true, false }, .{ read.hunks[1].growsUp, read.hunks[1].growsDown });
    // Changes six lines apart share a hunk.
    const near = try diff(a, "1\n2\n3\n4\n5\n6\n7\n8\n9\n", "1\nX\n3\n4\n5\n6\n7\n8\nY\n", .{});
    try expectEqual(1, near.hunks.len);
    try expectEqualStrings("@@ -1,9 +1,9 @@", near.hunks[0].header);
    // A new text is one hunk of added lines, a count of one left out.
    const added = try diff(a, "", "x\n", .{});
    try expectEqualStrings("@@ -0,0 +1 @@", added.hunks[0].header);
    // White space hidden: a line whose white space alone changed is context, as the new text has it.
    const spaced = try diff(a, "a b\nc\n", "a  b\nc\n", .{ .ignore_whitespace = true });
    try expectEqual(0, spaced.hunks.len);
}

test "a patch applies where its lines are, and not where they are not" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const old = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n";
    const new = "1\n2\n3\n4\n5\nsix\n7\n8\n9\n10\n";
    const read = try diff(a, old, new, .{});
    try expectEqualStrings(new, (try apply(a, old, read.hunks, false)).?);
    try expectEqualStrings(old, (try apply(a, new, read.hunks, true)).?);
    // Lines moved down by two: the patch is found there.
    try expectEqualStrings("0\n0\n" ++ new, (try apply(a, "0\n0\n" ++ old, read.hunks, false)).?);
    // Applied once, it doesn't apply again.
    try expectEqual(null, try apply(a, new, read.hunks, false));
    // A hunk that starts at the first line applies only there.
    const first = try diff(a, old, "one\n" ++ old[2..], .{});
    try expectEqual(null, try apply(a, "0\n" ++ old, first.hunks, false));
}
