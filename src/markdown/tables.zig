//! A table's lines as GitHub's extension reads them (https://github.github.com/gfm/#tables-extension-)
//! and a cell's text as it is written in one
//! (docs/adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md): a row's cells are parted
//! by pipes, the first and the last optional; a pipe within a cell is `\|`, in a code span too,
//! and a line break `<br>`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const ColumnAlign = @import("gitdesk_machine").types.ColumnAlign;

pub const Error = Allocator.Error || error{Opaque};

/// Whether a line of a paragraph looks like the row under a table's head: pipes, colons, hyphens
/// and spaces, with a hyphen and a pipe or a colon.
pub fn looksLikeDelimiter(line: []const u8) bool {
    var hyphen = false;
    var marks = false;
    for (line) |c| switch (c) {
        '-' => hyphen = true,
        '|', ':' => marks = true,
        ' ', '\t' => {},
        else => return false,
    };
    return hyphen and marks;
}

/// The cells of a row, each without the spaces around it, its pipes still escaped; null for a
/// row of none, a pipe alone.
pub fn cells(arena: Allocator, line: []const u8) Allocator.Error!?[]const []const u8 {
    var s = std.mem.trim(u8, line, " \t");
    if (std.mem.eql(u8, s, "|")) return null;
    if (s.len > 0 and s[0] == '|') s = s[1..];
    if (s.len > 0 and s[s.len - 1] == '|' and !(s.len >= 2 and s[s.len - 2] == '\\')) s = s[0 .. s.len - 1];
    var out: std.ArrayList([]const u8) = .empty;
    var start: usize = 0;
    for (s, 0..) |c, i| {
        if (c != '|' or (i > 0 and s[i - 1] == '\\')) continue;
        try out.append(arena, std.mem.trim(u8, s[start..i], " \t"));
        start = i + 1;
    }
    try out.append(arena, std.mem.trim(u8, s[start..], " \t"));
    return out.items;
}

/// The alignments of the columns a delimiter row names, null where the line is none: each cell
/// hyphens, with a colon before them, after them or both, and a pipe among them.
pub fn delimiter(arena: Allocator, line: []const u8) Allocator.Error!?[]const ColumnAlign {
    if (std.mem.findScalar(u8, line, '|') == null or indented(line)) return null;
    const row = try cells(arena, line) orelse return null;
    const aligns = try arena.alloc(ColumnAlign, row.len);
    for (row, aligns) |cell, *alignment| {
        const left = cell.len > 0 and cell[0] == ':';
        const right = cell.len > 1 and cell[cell.len - 1] == ':';
        const hyphens = cell[@intFromBool(left) .. cell.len - @intFromBool(right)];
        if (hyphens.len == 0 or std.mem.findNone(u8, hyphens, "-") != null) return null;
        alignment.* = if (left and right) .center else if (left) .left else if (right) .right else .none;
    }
    return aligns;
}

/// Whether a line under a table's delimiter row is one the reading is not sure is a row: one
/// that would start a block after a table where it doesn't after a paragraph, an item of a list
/// and HTML, or is indented as code.
pub fn unsureRow(line: []const u8) bool {
    if (indented(line)) return true;
    const s = std.mem.trimStart(u8, line, " ");
    if (s.len == 0) return false;
    return switch (s[0]) {
        '<' => true,
        '-', '+', '*' => s.len == 1 or s[1] == ' ' or s[1] == '\t',
        '0'...'9' => {
            const digits = std.mem.findNone(u8, s, "0123456789") orelse return false;
            if (digits > 9 or (s[digits] != '.' and s[digits] != ')')) return false;
            return digits + 1 == s.len or s[digits + 1] == ' ' or s[digits + 1] == '\t';
        },
        else => false,
    };
}

/// Whether a line starts with four spaces or more, or with a tab among its spaces.
fn indented(line: []const u8) bool {
    const lead = std.mem.findNone(u8, line, " \t") orelse line.len;
    return lead >= 4 or std.mem.findScalar(u8, line[0..lead], '\t') != null;
}

/// A cell as the text of a paragraph, which `inlines.runs` reads: each `\|` a pipe, and each
/// `<br>` outside a code span a line feed, as a reference to one. A `<br>` as a link's address is
/// opaque.
pub fn cellInline(arena: Allocator, cell: []const u8) Error![]const u8 {
    var unpiped: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < cell.len) : (i += 1) {
        if (cell[i] == '\\' and i + 1 < cell.len and cell[i + 1] == '|') i += 1;
        try unpiped.append(arena, cell[i]);
    }
    const s = unpiped.items;
    var out: std.ArrayList(u8) = .empty;
    i = 0;
    while (i < s.len) {
        switch (s[i]) {
            '\\' => {
                const end = @min(i + 2, s.len);
                try out.appendSlice(arena, s[i..end]);
                i = end;
            },
            '`' => {
                const end = codeSpanEnd(s, i);
                try out.appendSlice(arena, s[i..end]);
                i = end;
            },
            '<' => if (lineBreak(s[i..])) |len| {
                if (std.mem.endsWith(u8, out.items, "](")) return error.Opaque;
                try out.appendSlice(arena, "&#10;");
                i += len;
            } else {
                try out.append(arena, '<');
                i += 1;
            },
            else => |c| {
                try out.append(arena, c);
                i += 1;
            },
        }
    }
    return out.items;
}

/// Where the code span that starts at the backticks at `at` ends, after its closing backticks;
/// after the backticks alone where none close them.
fn codeSpanEnd(s: []const u8, at: usize) usize {
    const open = (std.mem.findNonePos(u8, s, at, "`") orelse s.len) - at;
    var i = at + open;
    while (std.mem.findScalarPos(u8, s, i, '`')) |start| {
        const end = std.mem.findNonePos(u8, s, start, "`") orelse s.len;
        if (end - start == open) return end;
        i = end;
    }
    return at + open;
}

/// The length of the `<br>` that starts `s`, in any case and with a slash or a space and one.
fn lineBreak(s: []const u8) ?usize {
    for ([_][]const u8{ "<br>", "<br/>", "<br />" }) |form| {
        if (std.ascii.startsWithIgnoreCase(s, form)) return form.len;
    }
    return null;
}

/// A cell's text as written in a row: each pipe escaped.
pub fn escapePipes(arena: Allocator, text: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (text) |c| {
        if (c == '|') try out.append(arena, '\\');
        try out.append(arena, c);
    }
    return out.items;
}

const expectEqualStrings = std.testing.expectEqualStrings;

test "a cell's pipes and line breaks" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try expectEqualStrings("a | b `|` &#10;c", try cellInline(arena, "a \\| b `\\|` <BR/>c"));
    try expectEqualStrings("\\<br> `<br>` \\\\&#10;", try cellInline(arena, "\\<br> `<br>` \\\\<br />"));
    try std.testing.expectError(error.Opaque, cellInline(arena, "[a](<br>)"));
    const row = (try cells(arena, " | a | b \\| c |  | ")).?;
    try std.testing.expectEqual(3, row.len);
    try expectEqualStrings("b \\| c", row[1]);
    try std.testing.expectEqual(null, try cells(arena, " | "));
    const aligns = (try delimiter(arena, "--- | :-- | :-: | -:")).?;
    try std.testing.expectEqualSlices(ColumnAlign, &.{ .none, .left, .center, .right }, aligns);
    try std.testing.expectEqual(null, try delimiter(arena, ":--"));
    try std.testing.expectEqual(null, try delimiter(arena, "| : |"));
    try std.testing.expect(unsureRow("- a") and unsureRow("2. b") and unsureRow("    c") and unsureRow("<d"));
    try std.testing.expect(!unsureRow("1 | 2") and !unsureRow("-a | b") and !unsureRow("bar"));
}
