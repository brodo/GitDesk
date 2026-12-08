//! A patch as `git diff` writes it, read into the hunks and lines of the
//! machine's types, and the hunks of an expanded diff, cut out of a patch
//! that holds the whole file. Nothing here runs git.

const std = @import("std");
const Allocator = std.mem.Allocator;
const t = @import("gitdesk_machine").types;

/// The lines of context git shows around a change.
pub const context = 3;

/// What a patch holds.
pub const Patch = struct {
    /// The hunks of its files, one file after the other.
    hunks: []t.DiffHunk = &.{},
    /// How many files it is of.
    files: u32 = 0,
    /// A file git shows no lines of.
    binary: bool = false,
    /// A file was added or deleted: the patch holds all of it.
    whole: bool = false,
    /// A line had bytes that are not UTF-8, which its text has replaced.
    not_utf8: bool = false,
    /// The blobs of the old and the new file its `index` lines name, as long as git wrote them;
    /// null for a side that is no file. Of a file whose type changed, the deleted one's old blob
    /// and the added one's new blob.
    old_blob: ?[]const u8 = null,
    new_blob: ?[]const u8 = null,
};

/// Reads a patch `git diff` wrote. A hunk holds the lines its header counts: an empty line among
/// them is a blank line of context, as git writes one under `diff.suppressBlankEmpty`. The text of
/// a line is copied, and what is not UTF-8 in it is replaced.
pub fn parse(a: Allocator, text: []const u8) Allocator.Error!Patch {
    var read: Patch = .{};
    var hunks: std.ArrayList(t.DiffHunk) = .empty;
    var lines: std.ArrayList(t.DiffLine) = .empty;
    var open: ?t.DiffHunk = null;
    var old: u32 = 0;
    var new: u32 = 0;
    // The lines of each side the open hunk's header counts that are still to come.
    var old_left: u32 = 0;
    var new_left: u32 = 0;
    // The header of the last file: git writes a file whose type changed, one that became a link,
    // as two of the same header, a deletion and an addition, which are one file.
    var last_file: []const u8 = "";
    var rest = std.mem.splitScalar(u8, text, '\n');
    while (rest.next()) |line| {
        // The text ends with a line end, after which nothing is a line.
        if (line.len == 0 and rest.peek() == null) break;
        if (open != null) {
            const sign: u8 = if (line.len == 0) ' ' else line[0];
            const counted = switch (sign) {
                ' ' => old_left != 0 and new_left != 0,
                '-' => old_left != 0,
                '+' => new_left != 0,
                else => false,
            };
            if (counted) {
                const said = if (line.len == 0) line else line[1..];
                var entry: t.DiffLine = .{ .kind = .context, .text = try utf8(a, said, &read.not_utf8) };
                if (sign != '+') {
                    entry.oldLine = old;
                    old += 1;
                    old_left -= 1;
                }
                if (sign != '-') {
                    entry.newLine = new;
                    new += 1;
                    new_left -= 1;
                }
                if (sign != ' ') entry.kind = if (sign == '+') .added else .removed;
                try lines.append(a, entry);
                continue;
            }
            // "\ No newline at end of file" is said of the line before it.
            if (sign == '\\') {
                if (lines.items.len != 0) lines.items[lines.items.len - 1].noNewline = true;
                continue;
            }
        }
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
                old_left = numbers.oldLines;
                new_left = numbers.newLines;
            }
        } else if (starts(line, "diff --git ")) {
            if (!std.mem.eql(u8, line, last_file)) read.files += 1;
            last_file = line;
        } else if (starts(line, "Binary files ") or starts(line, "GIT binary patch")) {
            read.binary = true;
        } else if (starts(line, "new file mode ") or starts(line, "deleted file mode ")) {
            read.whole = true;
        } else if (starts(line, "index ")) {
            // `index <old>..<new>`, and the mode where it didn't change.
            var words = std.mem.tokenizeScalar(u8, line["index ".len..], ' ');
            const ids = words.next() orelse continue;
            const dots = std.mem.find(u8, ids, "..") orelse continue;
            if (blob(ids[0..dots])) |id| read.old_blob = id;
            if (blob(ids[dots + 2 ..])) |id| read.new_blob = id;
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

/// The id of a blob an `index` line names, or null for one of zeros, which names no file.
fn blob(id: []const u8) ?[]const u8 {
    if (id.len == 0 or std.mem.trimStart(u8, id, "0").len == 0) return null;
    return id;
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

/// The number of the first line of the new file after `hunk`. A hunk without a line of the new
/// file is named by the line before it, as git does.
fn lineAfter(hunk: t.DiffHunk) u32 {
    return if (hunk.newLines == 0) hunk.newStart + 1 else hunk.newStart + hunk.newLines;
}

/// The number of the first line of the new file `hunk` holds, or would hold.
fn firstLine(hunk: t.DiffHunk) u32 {
    return if (hunk.newLines == 0) hunk.newStart + 1 else hunk.newStart;
}

/// Whether the last of the `hunks` of a patch with `context` lines of context ends where the file
/// does: it has fewer lines of context after its last change, or its last line says the file ends
/// there. Null where its lines can't tell, as they end with `context` lines of context.
pub fn lastEndsFile(hunks: []const t.DiffHunk) ?bool {
    const last = if (hunks.len != 0) hunks[hunks.len - 1] else return true;
    const lines = last.lines;
    if (lines.len != 0 and lines[lines.len - 1].noNewline) return true;
    var trailing: usize = 0;
    while (trailing < lines.len and lines[lines.len - 1 - trailing].kind == .context) trailing += 1;
    return if (trailing < context) true else null;
}

/// Whether the file has a line after the last of `hunks`, as the last of `more`, the hunks of the
/// same patch with more context, reaches further.
pub fn linesAfter(hunks: []const t.DiffHunk, more: []const t.DiffHunk) bool {
    if (hunks.len == 0 or more.len == 0) return false;
    return lineAfter(more[more.len - 1]) > lineAfter(hunks[hunks.len - 1]);
}

/// Says of each of the `hunks` of a patch whether it grows up and down: whether a line of the
/// file is between it and the hunk before it, or the first line, and between it and the hunk
/// after it, or the end of the file, which the last one reaches where `last_ends_file`.
pub fn grow(hunks: []t.DiffHunk, last_ends_file: bool) void {
    for (hunks, 0..) |*hunk, i| {
        hunk.growsUp = firstLine(hunk.*) > if (i == 0) 1 else lineAfter(hunks[i - 1]);
        hunk.growsDown = if (i + 1 < hunks.len) lineAfter(hunk.*) < firstLine(hunks[i + 1]) else !last_ends_file;
    }
}

/// The hunks that show, of the `lines` of a whole file: every changed
/// line, the `context` lines around it, and the lines of the new file in
/// `shown`. Each says whether a line it doesn't show is right above it and right below it.
pub fn expanded(a: Allocator, lines: []const t.DiffLine, shown: []const t.LineSpan) Allocator.Error![]const t.DiffHunk {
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
    while (i < lines.len) {
        if (!visible[i]) {
            if (lines[i].oldLine) |n| old = n;
            if (lines[i].newLine) |n| new = n;
            i += 1;
            continue;
        }
        const start = i;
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
            .lines = lines[start..i],
            // A line that is not shown is one of context, of both files.
            .growsUp = start != 0,
            .growsDown = i != lines.len,
        });
    }
    return hunks.items;
}

const LfsSizes = t.LfsSizes;

/// The sizes of the files `hunks` change where they are of a pointer of Git LFS, which git holds
/// in place of a file Git LFS stores: one hunk, whose old and new lines, those of each side that
/// has any, are a whole pointer, its version, its other keys and its `size` (the specification
/// of Git LFS, `docs/spec.md`). Null for any other diff.
pub fn lfsSizes(hunks: []const t.DiffHunk) ?LfsSizes {
    if (hunks.len != 1) return null;
    var old: Pointer = .{};
    var new: Pointer = .{};
    for (hunks[0].lines) |line| {
        if (line.kind != .added and !old.add(line.text)) return null;
        if (line.kind != .removed and !new.add(line.text)) return null;
    }
    const sizes: LfsSizes = .{ .before = old.size() orelse return null, .after = new.size() orelse return null };
    return if (sizes.before == null and sizes.after == null) null else sizes;
}

/// The lines of a side of a diff, read as a pointer of Git LFS.
const Pointer = struct {
    lines: u32 = 0,
    bytes: ?u64 = null,

    const version = "version https://git-lfs.github.com/spec/v1";

    /// Reads `text`, the next line; false where it is none of a pointer's.
    fn add(pointer: *Pointer, text: []const u8) bool {
        defer pointer.lines += 1;
        if (pointer.lines == 0) return std.mem.eql(u8, text, version);
        const space = std.mem.findScalar(u8, text, ' ') orelse return false;
        const key = text[0..space];
        if (key.len == 0) return false;
        for (key) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '.' and c != '-') return false;
        if (std.mem.eql(u8, key, "size"))
            pointer.bytes = std.fmt.parseInt(u64, text[space + 1 ..], 10) catch return false;
        return true;
    }

    /// The size the pointer names: null for a side with no lines; none where it is no whole pointer.
    fn size(pointer: Pointer) ??u64 {
        if (pointer.lines == 0) return @as(?u64, null);
        return if (pointer.bytes) |bytes| @as(?u64, bytes) else null;
    }
};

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

test "a hunk holds the lines its header counts, a blank line of context written as an empty line among them" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // As git 2.54 writes a patch under `diff.suppressBlankEmpty=true`.
    const read = try parse(arena.allocator(), "diff --git a/f b/f\n--- a/f\n+++ b/f\n" ++
        "@@ -1,6 +1,6 @@\n a\n\n-b\n+B\n c\n d\n E\n" ++
        "@@ -20,2 +20,2 @@\n\n-x\n+y\n" ++
        "diff --git a/g b/g\n--- a/g\n+++ b/g\n@@ -1 +1 @@\n-1\n+2\n");
    try expectEqual(.{ 2, 3 }, .{ read.files, read.hunks.len });
    const first = read.hunks[0].lines;
    try expectEqual(7, first.len);
    try expectEqual(.{ .context, 2, 2 }, .{ first[1].kind, first[1].oldLine, first[1].newLine });
    try expectEqualStrings("", first[1].text);
    try expectEqual(.{ .removed, 3 }, .{ first[2].kind, first[2].oldLine });
    try expectEqual(.{ .context, 6, 6 }, .{ first[6].kind, first[6].oldLine, first[6].newLine });
    const second = read.hunks[1].lines;
    try expectEqual(3, second.len);
    try expectEqual(.{ .context, 20, 20 }, .{ second[0].kind, second[0].oldLine, second[0].newLine });
    try expectEqual(.{ .added, 21 }, .{ second[2].kind, second[2].newLine });
    try expectEqual(2, read.hunks[2].lines.len);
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
    // A file that became a link is one file, deleted and added.
    const retyped = try parse(a, "diff --git a/f b/f\ndeleted file mode 100644\n--- a/f\n+++ /dev/null\n" ++
        "@@ -1 +0,0 @@\n-a\ndiff --git a/f b/f\nnew file mode 120000\n--- /dev/null\n+++ b/f\n" ++
        "@@ -0,0 +1 @@\n+g\n\\ No newline at end of file\n");
    try expectEqual(.{ 1, 2, true }, .{ retyped.files, retyped.hunks.len, retyped.whole });
    // A line that is not UTF-8 is still text a view can show.
    const latin = try parse(a, "@@ -1 +1 @@\n-caf\xe9\n+ok\n");
    try expectEqualStrings("caf\u{FFFD}", latin.hunks[0].lines[0].text);
    try expect(latin.not_utf8 and !two.not_utf8);
    // A header names no line of the file.
    try expect(!(try parse(a, "@@ -1 +1 @@ caf\xe9\n-a\n+b\n")).not_utf8);
}

test "the index lines of a patch name the blobs of the old and the new file" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const changed = try parse(a, "diff --git a/f b/f\nindex 1a2b..3c4d 100644\n--- a/f\n+++ b/f\n" ++
        "@@ -1 +1 @@\n-a\n+b\n");
    try expectEqualStrings("1a2b", changed.old_blob.?);
    try expectEqualStrings("3c4d", changed.new_blob.?);
    // A side of zeros is no file.
    const added = try parse(a, "diff --git a/n b/n\nnew file mode 100644\nindex 0000000..3c4d\n--- /dev/null\n");
    try expectEqual(null, added.old_blob);
    try expectEqualStrings("3c4d", added.new_blob.?);
    // A file that became a link: the file deleted is the old one, the link added the new one.
    const retyped = try parse(a, "diff --git a/f b/f\ndeleted file mode 100644\nindex 1a2b..0000\n" ++
        "diff --git a/f b/f\nnew file mode 120000\nindex 0000..9e8f\n");
    try expectEqualStrings("1a2b", retyped.old_blob.?);
    try expectEqualStrings("9e8f", retyped.new_blob.?);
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
    // With no line asked for, it is what git shows with three lines of context, and each hunk
    // grows both ways.
    const plain = try expanded(a, lines.items, &.{});
    try expectEqual(2, plain.len);
    try expectEqualStrings("@@ -7,7 +7,7 @@", plain[0].header);
    try expectEqualStrings("@@ -23,6 +23,7 @@", plain[1].header);
    try expectEqual(8, plain[0].lines.len);
    for (plain) |hunk| try expect(hunk.growsUp and hunk.growsDown);

    // The first hunk grown up to the first line, the second down to the last: the lines 14 to 22
    // are still hidden, between them.
    const grown = try expanded(a, lines.items, &.{ .{ .from = 1, .to = 13 }, .{ .from = 23, .to = 99 } });
    try expectEqualStrings("@@ -1,13 +1,13 @@", grown[0].header);
    try expectEqualStrings("@@ -23,8 +23,9 @@", grown[1].header);
    try expectEqual(.{ false, true }, .{ grown[0].growsUp, grown[0].growsDown });
    try expectEqual(.{ true, false }, .{ grown[1].growsUp, grown[1].growsDown });

    // Hunks that meet are one, and one that shows every line grows no way.
    const whole = try expanded(a, lines.items, &.{.{ .from = 1, .to = 31 }});
    try expectEqual(1, whole.len);
    try expectEqualStrings("@@ -1,30 +1,31 @@", whole[0].header);
    try expectEqual(.{ false, false }, .{ whole[0].growsUp, whole[0].growsDown });

    // Lines that were removed with nothing left around them.
    const gone: []const t.DiffLine = &.{
        .{ .kind = .removed, .oldLine = 1, .text = "a" },
        .{ .kind = .removed, .oldLine = 2, .text = "b" },
    };
    const emptied = try expanded(a, gone, &.{});
    try expectEqualStrings("@@ -1,2 +0,0 @@", emptied[0].header);
    try expectEqual(.{ false, false }, .{ emptied[0].growsUp, emptied[0].growsDown });
}

test "the hunks of a patch say whether they grow up and down, to the first line, the next hunk and the end" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // A change at the first line, one at line 12 and one at line 30, the last of the file: lines
    // are hidden between each two.
    const read = try parse(a,
        \\@@ -1,4 +1,4 @@
        \\-1
        \\+one
        \\ 2
        \\ 3
        \\ 4
        \\@@ -9,7 +9,7 @@
        \\ 9
        \\ 10
        \\ 11
        \\-12
        \\+twelve
        \\ 13
        \\ 14
        \\ 15
        \\@@ -27,4 +27,4 @@
        \\ 27
        \\ 28
        \\ 29
        \\-30
        \\+thirty
        \\
    );
    // The last hunk has no context after its change: the file ends there.
    try expectEqual(true, lastEndsFile(read.hunks));
    grow(read.hunks, true);
    const hunks = read.hunks;
    try expectEqual(.{ false, true }, .{ hunks[0].growsUp, hunks[0].growsDown });
    try expectEqual(.{ true, true }, .{ hunks[1].growsUp, hunks[1].growsDown });
    try expectEqual(.{ true, false }, .{ hunks[2].growsUp, hunks[2].growsDown });

    // Three lines of context after the last change can be the end of the file or not; the last
    // line saying it has no line break can only be the end.
    const three = try parse(a, "@@ -4,4 +4,4 @@\n-4\n+four\n 5\n 6\n 7\n");
    try expectEqual(null, lastEndsFile(three.hunks));
    const ending = try parse(a, "@@ -4,4 +4,4 @@\n-4\n+four\n 5\n 6\n 7\n\\ No newline at end of file\n");
    try expectEqual(true, lastEndsFile(ending.hunks));
    // With a line more of context, a last hunk that reaches further says a line is after it.
    const more = try parse(a, "@@ -3,6 +3,6 @@\n 3\n-4\n+four\n 5\n 6\n 7\n 8\n");
    try expect(linesAfter(three.hunks, more.hunks));
    try expect(!linesAfter(three.hunks, three.hunks));
    grow(three.hunks, false);
    try expectEqual(.{ true, true }, .{ three.hunks[0].growsUp, three.hunks[0].growsDown });

    // The lines of an emptied file, removed with nothing around them, grow no way.
    const emptied = try parse(a, "@@ -1,2 +0,0 @@\n-a\n-b\n");
    try expectEqual(true, lastEndsFile(emptied.hunks));
    grow(emptied.hunks, true);
    try expectEqual(.{ false, false }, .{ emptied.hunks[0].growsUp, emptied.hunks[0].growsDown });
}

test "a diff of a pointer of Git LFS gives the sizes of the files it stands for" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const changed = try parse(a,
        \\@@ -1,3 +1,3 @@
        \\ version https://git-lfs.github.com/spec/v1
        \\-oid sha256:4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393
        \\-size 12345
        \\+oid sha256:6ae8a75555209fd6c44157c0aed8016e763ff435a19cf186f76863140143ff72
        \\+size 4404019
        \\
    );
    try expectEqual(LfsSizes{ .before = 12345, .after = 4404019 }, lfsSizes(changed.hunks).?);
    const added = try parse(a,
        \\@@ -0,0 +1,3 @@
        \\+version https://git-lfs.github.com/spec/v1
        \\+oid sha256:4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393
        \\+size 12345
        \\
    );
    try expectEqual(LfsSizes{ .after = 12345 }, lfsSizes(added.hunks).?);
    // A file whose lines look like a pointer's and are none, and one that holds more.
    const text = try parse(a, "@@ -1,2 +1,2 @@\n version 1\n-size 3\n+size 4\n");
    try expectEqual(null, lfsSizes(text.hunks));
    const more = try parse(a,
        \\@@ -0,0 +1,4 @@
        \\+version https://git-lfs.github.com/spec/v1
        \\+oid sha256:4d7a214614ab2935c943f9e0ff69d22eadbb8f32b1258daaa5e2ca24d17e2393
        \\+size 12345
        \\+And then, some prose.
        \\
    );
    try expectEqual(null, lfsSizes(more.hunks));
}
