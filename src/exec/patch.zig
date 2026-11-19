//! A patch as `git diff` writes it, read into the hunks and lines of the
//! machine's types, and the hunks of an expanded diff, cut out of a patch
//! that holds the whole file. Nothing here runs git.

const std = @import("std");
const Allocator = std.mem.Allocator;
const executors = @import("executors.zig");
const t = executors.t;

/// The lines of context git shows around a change.
pub const context = 3;

/// What a patch holds.
pub const Patch = struct {
    /// The hunks of its files, one file after the other.
    hunks: []const t.DiffHunk = &.{},
    /// How many files it is of.
    files: u32 = 0,
    /// A file git shows no lines of.
    binary: bool = false,
    /// A file was added or deleted: the patch holds all of it.
    whole: bool = false,
    /// A line had bytes that are not UTF-8, which its text has replaced.
    not_utf8: bool = false,
};

/// Reads a patch `git diff` wrote. The text of a line is copied, and what
/// is not UTF-8 in it is replaced.
pub fn parse(a: Allocator, text: []const u8) Allocator.Error!Patch {
    var read: Patch = .{};
    var hunks: std.ArrayList(t.DiffHunk) = .empty;
    var lines: std.ArrayList(t.DiffLine) = .empty;
    var open: ?t.DiffHunk = null;
    var old: u32 = 0;
    var new: u32 = 0;
    var rest = std.mem.splitScalar(u8, text, '\n');
    while (rest.next()) |line| {
        if (open != null and line.len != 0) switch (line[0]) {
            ' ', '+', '-' => |sign| {
                var entry: t.DiffLine = .{ .kind = .context, .text = try utf8(a, line[1..], &read.not_utf8) };
                if (sign != '+') {
                    entry.oldLine = old;
                    old += 1;
                }
                if (sign != '-') {
                    entry.newLine = new;
                    new += 1;
                }
                if (sign != ' ') entry.kind = if (sign == '+') .added else .removed;
                try lines.append(a, entry);
                continue;
            },
            // "\ No newline at end of file" is said of the line before it.
            '\\' => {
                if (lines.items.len != 0) lines.items[lines.items.len - 1].noNewline = true;
                continue;
            },
            else => {},
        };
        // Any other line ends the hunk.
        if (open) |*hunk| {
            hunk.lines = try lines.toOwnedSlice(a);
            try hunks.append(a, hunk.*);
            open = null;
        }
        if (starts(line, "@@ ")) {
            if (header(line)) |numbers| {
                open = numbers;
                // A header is no line of the file: what it replaces is not applied.
                var header_replaced = false;
                open.?.header = try utf8(a, line, &header_replaced);
                old = numbers.oldStart;
                new = numbers.newStart;
            }
        } else if (starts(line, "diff --git ")) {
            read.files += 1;
        } else if (starts(line, "Binary files ") or starts(line, "GIT binary patch")) {
            read.binary = true;
        } else if (starts(line, "new file mode ") or starts(line, "deleted file mode ")) {
            read.whole = true;
        }
    }
    if (open) |*hunk| {
        hunk.lines = try lines.toOwnedSlice(a);
        try hunks.append(a, hunk.*);
    }
    read.hunks = hunks.items;
    return read;
}

/// The numbers of `@@ -4,7 +4,8 @@`; a count that is left out is 1.
fn header(line: []const u8) ?t.DiffHunk {
    var parts = std.mem.tokenizeScalar(u8, line, ' ');
    _ = parts.next();
    const old = range(parts.next() orelse return null, '-') orelse return null;
    const new = range(parts.next() orelse return null, '+') orelse return null;
    return .{
        .header = "",
        .oldStart = old[0],
        .oldLines = old[1],
        .newStart = new[0],
        .newLines = new[1],
        .lines = &.{},
    };
}

fn range(text: []const u8, sign: u8) ?[2]u32 {
    if (text.len < 2 or text[0] != sign) return null;
    const comma = std.mem.findScalar(u8, text, ',');
    const start = std.fmt.parseInt(u32, text[1 .. comma orelse text.len], 10) catch return null;
    const count = if (comma) |at| std.fmt.parseInt(u32, text[at + 1 ..], 10) catch return null else 1;
    return .{ start, count };
}

fn starts(line: []const u8, prefix: []const u8) bool {
    return std.mem.startsWith(u8, line, prefix);
}

/// A copy of `text` as UTF-8: every byte that is not part of it becomes U+FFFD, and `replaced`
/// is set if one did.
fn utf8(a: Allocator, text: []const u8, replaced: *bool) Allocator.Error![]const u8 {
    if (std.unicode.utf8ValidateSlice(text)) return a.dupe(u8, text);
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

/// The hunks that show, of the `lines` of a whole file: every changed
/// line, the `context` lines around it, and the lines of the new file in
/// `shown`. `expandable` says whether a line is left that they don't show.
pub fn expanded(
    a: Allocator,
    lines: []const t.DiffLine,
    shown: []const t.LineSpan,
    expandable: *bool,
) Allocator.Error![]const t.DiffHunk {
    const visible = try a.alloc(bool, lines.len);
    @memset(visible, false);
    // Forwards for the context after a change, backwards for the one before it.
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
        for (shown) |span| {
            if (number >= span.from and number <= span.to) is.* = true;
        }
    }

    var hunks: std.ArrayList(t.DiffHunk) = .empty;
    // The numbers of the last line of the old and of the new file before `i`.
    var old: u32 = 0;
    var new: u32 = 0;
    var i: usize = 0;
    expandable.* = false;
    while (i < lines.len) {
        if (!visible[i]) {
            expandable.* = true;
            if (lines[i].oldLine) |n| old = n;
            if (lines[i].newLine) |n| new = n;
            i += 1;
            continue;
        }
        const first = i;
        var counts: [2]u32 = .{ 0, 0 };
        const before: [2]u32 = .{ old, new };
        while (i < lines.len and visible[i]) : (i += 1) {
            if (lines[i].oldLine) |n| {
                old = n;
                counts[0] += 1;
            }
            if (lines[i].newLine) |n| {
                new = n;
                counts[1] += 1;
            }
        }
        // A side without lines is named by the line before it, as git does.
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
            .lines = lines[first..i],
        });
    }
    return hunks.items;
}

// ---- tests ----

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "a patch is read into hunks of lines with their kind and their numbers" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const read = try parse(arena.allocator(),
        \\diff --git a/a.txt b/a.txt
        \\index 1..2 100644
        \\--- a/a.txt
        \\+++ b/a.txt
        \\@@ -1,3 +1,3 @@ fn main()
        \\ one
        \\-two
        \\+2
        \\ three
        \\@@ -10 +10,2 @@
        \\ ten
        \\+eleven
        \\\ No newline at end of file
        \\
    );
    try expectEqual(.{ 1, false, false }, .{ read.files, read.binary, read.whole });
    try expectEqual(2, read.hunks.len);
    const first = read.hunks[0];
    try expectEqualStrings("@@ -1,3 +1,3 @@ fn main()", first.header);
    try expectEqual(.{ 1, 3, 1, 3 }, .{ first.oldStart, first.oldLines, first.newStart, first.newLines });
    try expectEqual(4, first.lines.len);
    try expectEqual(.{ .context, 1, 1 }, .{ first.lines[0].kind, first.lines[0].oldLine, first.lines[0].newLine });
    try expectEqualStrings("one", first.lines[0].text);
    try expectEqual(.{ .removed, 2, null }, .{ first.lines[1].kind, first.lines[1].oldLine, first.lines[1].newLine });
    try expectEqual(.{ .added, null, 2 }, .{ first.lines[2].kind, first.lines[2].oldLine, first.lines[2].newLine });
    try expectEqual(.{ 3, 3 }, .{ first.lines[3].oldLine, first.lines[3].newLine });
    const second = read.hunks[1];
    try expectEqual(.{ 10, 1, 10, 2 }, .{ second.oldStart, second.oldLines, second.newStart, second.newLines });
    try expectEqual(11, second.lines[1].newLine);
    try expect(second.lines[1].noNewline and !second.lines[0].noNewline);
}

test "the headers of a patch say whether it holds a whole file, a binary one or several" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const added = try parse(a, "diff --git a/n b/n\nnew file mode 100644\n--- /dev/null\n+++ b/n\n@@ -0,0 +1 @@\n+x\n");
    try expectEqual(.{ 1, false, true }, .{ added.hunks.len, added.binary, added.whole });
    try expectEqual(.{ 0, 0, 1, 1 }, .{
        added.hunks[0].oldStart, added.hunks[0].oldLines, added.hunks[0].newStart, added.hunks[0].newLines,
    });
    const binary = try parse(a, "diff --git a/i.png b/i.png\nBinary files a/i.png and b/i.png differ\n");
    try expectEqual(.{ 0, true, false }, .{ binary.hunks.len, binary.binary, binary.whole });
    const two = try parse(a, "diff --git a/x b/x\n@@ -1 +1 @@\n-a\n+b\ndiff --git a/y b/y\n@@ -1 +1 @@\n-c\n+d\n");
    try expectEqual(.{ 2, 2 }, .{ two.files, two.hunks.len });
    try expectEqual(0, (try parse(a, "")).hunks.len);
    // A line that is not UTF-8 is still text a view can show.
    const latin = try parse(a, "@@ -1 +1 @@\n-caf\xe9\n+ok\n");
    try expectEqualStrings("caf\u{FFFD}", latin.hunks[0].lines[0].text);
    try expect(latin.not_utf8 and !two.not_utf8);
    // A header names no line of the file.
    try expect(!(try parse(a, "@@ -1 +1 @@ caf\xe9\n-a\n+b\n")).not_utf8);
}

test "an expanded diff shows the changes, their context and the lines asked for" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // A file of 30 lines: line 10 is changed, and a line is added after line 25.
    var lines: std.ArrayList(t.DiffLine) = .empty;
    var old: u32 = 1;
    var new: u32 = 1;
    while (old <= 30) : (old += 1) {
        if (old == 10) {
            try lines.append(a, .{ .kind = .removed, .oldLine = old, .text = "old" });
            try lines.append(a, .{ .kind = .added, .newLine = new, .text = "new" });
            new += 1;
            continue;
        }
        try lines.append(a, .{ .kind = .context, .oldLine = old, .newLine = new, .text = "same" });
        new += 1;
        if (old == 25) {
            try lines.append(a, .{ .kind = .added, .newLine = new, .text = "more" });
            new += 1;
        }
    }
    var expandable = false;
    // With no line asked for, it is what git shows with three lines of context.
    const plain = try expanded(a, lines.items, &.{}, &expandable);
    try expect(expandable);
    try expectEqual(2, plain.len);
    try expectEqualStrings("@@ -7,7 +7,7 @@", plain[0].header);
    try expectEqualStrings("@@ -23,6 +23,7 @@", plain[1].header);
    try expectEqual(8, plain[0].lines.len);

    // The first hunk grown up to the first line, the second down to the last.
    const grown = try expanded(a, lines.items, &.{ .{ .from = 1, .to = 13 }, .{ .from = 23, .to = 99 } }, &expandable);
    try expect(expandable); // the lines 14 to 22 are still hidden
    try expectEqualStrings("@@ -1,13 +1,13 @@", grown[0].header);
    try expectEqualStrings("@@ -23,8 +23,9 @@", grown[1].header);

    // Hunks that meet are one, and a diff that shows every line can't be expanded.
    const whole = try expanded(a, lines.items, &.{.{ .from = 1, .to = 31 }}, &expandable);
    try expect(!expandable);
    try expectEqual(1, whole.len);
    try expectEqualStrings("@@ -1,30 +1,31 @@", whole[0].header);

    // Lines that were removed with nothing left around them.
    const gone: []const t.DiffLine = &.{
        .{ .kind = .removed, .oldLine = 1, .text = "a" },
        .{ .kind = .removed, .oldLine = 2, .text = "b" },
    };
    const emptied = try expanded(a, gone, &.{}, &expandable);
    try expectEqualStrings("@@ -1,2 +0,0 @@", emptied[0].header);
}
