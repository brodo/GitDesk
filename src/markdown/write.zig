//! A document written as Markdown (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md),
//! one attempt of it: each block as its source, or anew in the editor's one spelling, as
//! `markdown.write` says, which reads what an attempt wrote and makes another where it doesn't
//! read back.
//!
//! The spelling: `#` headings, `-` bullets and `1.` numbers, `- [ ]` and `- [x]` tasks, `>`
//! quotes, code fenced with backticks and its language, `---`, `**a**`, `*a*`, `~~a~~`, code
//! spans, `[a](url)` and `<url>`, and a hard break as a backslash at a line's end. An item
//! written anew continues its list as the list is written: the bullet of the item before it, or
//! the delimiter of its number, which it changes to start a list of its own where its number
//! doesn't follow. What would read as markup is escaped: a backslash before a character that
//! would start a construct, and a reference to a character (`&#32;`) for a space a line would
//! lose at its start or its end. Bold, italic and strike-through hold no space at their edges: a
//! space there is written outside them, as editors of rich text do. Where a delimiter beside a
//! character would neither open nor close, that character is written as a reference, which reads
//! as punctuation.
//!
//! A table is its cells, written as one: as its source where every cell is as it was read and
//! the rows and columns are as many, else anew whole, one row a line, a cell padded with one
//! space, the delimiter row as `---`, `:---`, `:---:` or `---:`, a pipe in a cell as `\|` and a
//! line break as `<br>`. Cells written anew are placed by their row and their column: a row or a
//! column no cell names is left out, but for the header's, which is empty where no cell is in
//! it; a place no cell names is an empty cell, and a cell at a place another took joins its text
//! after a line break.
//!
//! Blocks are joined as they were read where both are where they were, else by one blank line,
//! the quote's marks on it, and two items of a list by a line break, as a tight list is.

const std = @import("std");
const Allocator = std.mem.Allocator;
const types = @import("gitdesk_machine").types;
const Block = types.Block;
const Run = types.Run;
const blocks = @import("blocks.zig");
const Source = blocks.Source;
const chars = @import("chars.zig");
const inlines = @import("inlines.zig");
const tables = @import("tables.zig");
const ColumnAlign = types.ColumnAlign;

fn hasText(runs: []const Run) bool {
    for (runs) |run| if (run.text.len > 0) return true;
    return false;
}

/// How a block is written: as its source; anew, joined to the blocks beside it as read; or anew
/// and joined anew.
pub const State = enum { source, edited, anew };

/// The text as read, with its blocks and their sources.
pub const AsRead = struct { text: []const u8, blocks: []const Block, sources: []const Source };

pub const Written = struct {
    text: []const u8,
    /// Each block written, or table, in order.
    units: []const Written.Unit,

    pub const Unit = struct {
        /// The place of its first block.
        at: usize,
        /// The bytes it was written to.
        range: Source,
        /// What it reads as where it is alone, or null where that is not known: an opaque block
        /// written anew, which is written as its text, and a task with no text.
        expected: ?[]const Block,
    };
};

pub const Attempt = union(enum) {
    written: Written,
    /// The place of a block written as its source, a list's item whose column can't be told,
    /// which a block written anew within it needs: it is to be written anew.
    demote: usize,
};

/// A block, or the cells of a table, by their places.
pub const Unit = struct { start: usize, end: usize };

fn startsTable(block: Block) bool {
    return block.row == 0 and block.column == 0;
}

/// The end of the unit that starts at `i`: after the cells that follow a table's first, none of
/// which starts another; after the block else.
pub fn unitEnd(list: []const Block, i: usize) usize {
    if (list[i].kind != .tableCell) return i + 1;
    var end = i + 1;
    while (end < list.len and list[end].kind == .tableCell and !startsTable(list[end])) end += 1;
    return end;
}

/// The unit the block at `at` is in.
pub fn unitOf(list: []const Block, at: usize) Unit {
    var start = at;
    while (start > 0 and list[start].kind == .tableCell and !startsTable(list[start]) and
        list[start - 1].kind == .tableCell) start -= 1;
    return .{ .start = start, .end = unitEnd(list, start) };
}

/// How a unit is written: as its source where it is as the unit it names was read, joined as
/// read where only its content differs. A table is as read where its cells all name its first
/// as read, and are as many and each as the cell at its place was read.
pub fn stateOf(arena: Allocator, unit: []const Block, as_read: []const Block) Allocator.Error!State {
    const block = unit[0];
    const from = block.readFrom orelse return .anew;
    if (from >= as_read.len) return .anew;
    const was = as_read[from];
    if (block.kind == .tableCell) {
        if (was.kind != .tableCell or was.readFrom != from) return .anew;
        const cells = as_read[from..unitEnd(as_read, from)];
        var as_was = cells.len == unit.len;
        if (as_was) for (unit, cells) |cell, old| {
            as_was = as_was and cell.readFrom == from and try same(arena, cell, old);
        };
        if (as_was) return .source;
    } else if (try same(arena, block, was)) return .source;
    if (block.kind == was.kind and block.listDepth == was.listDepth and block.quoteDepth == was.quoteDepth) {
        return .edited;
    }
    return .anew;
}

/// Whether a block is written as nothing: a paragraph or an opaque block with no text.
pub fn isEmpty(block: Block) bool {
    if (block.kind != .paragraph and block.kind != .@"opaque") return false;
    for (block.runs) |run| if (run.text.len > 0) return false;
    return true;
}

/// Whether two blocks read the same, whatever they were read from: their runs compared as text
/// in styles, however they are cut.
pub fn same(arena: Allocator, a: Block, b: Block) Allocator.Error!bool {
    if (a.kind != b.kind or a.listDepth != b.listDepth or a.quoteDepth != b.quoteDepth) return false;
    switch (a.kind) {
        .heading => if (a.level != b.level) return false,
        .listItem => if (a.marker != b.marker or (a.marker == .number and a.number != b.number)) return false,
        .codeBlock => if (!std.mem.eql(u8, a.language, b.language)) return false,
        .tableCell => if (a.row != b.row or a.column != b.column or a.columnAlign != b.columnAlign) return false,
        else => {},
    }
    if (a.kind == .codeBlock or a.kind == .@"opaque") {
        return std.mem.eql(u8, try joined(arena, a.runs), try joined(arena, b.runs));
    }
    const x = try merged(arena, a.runs);
    const y = try merged(arena, b.runs);
    if (x.len != y.len) return false;
    for (x, y) |p, q| if (!sameStyle(p, q) or !std.mem.eql(u8, p.text, q.text)) return false;
    return true;
}

fn joined(arena: Allocator, runs: []const Run) Allocator.Error![]const u8 {
    if (runs.len == 1) return runs[0].text;
    var out: std.ArrayList(u8) = .empty;
    for (runs) |run| try out.appendSlice(arena, run.text);
    return out.items;
}

/// Runs without the empty ones, each two beside each other in one style made one.
fn merged(arena: Allocator, runs: []const Run) Allocator.Error![]const Run {
    var out: std.ArrayList(Run) = .empty;
    for (runs) |run| try appendRun(arena, &out, run);
    return out.items;
}

fn appendRun(arena: Allocator, out: *std.ArrayList(Run), run: Run) Allocator.Error!void {
    if (run.text.len == 0) return;
    if (out.items.len > 0 and sameStyle(out.items[out.items.len - 1], run)) {
        const last = &out.items[out.items.len - 1];
        last.text = try std.mem.concat(arena, u8, &.{ last.text, run.text });
        return;
    }
    try out.append(arena, run);
}

fn sameStyle(a: Run, b: Run) bool {
    return a.bold == b.bold and a.italic == b.italic and a.strike == b.strike and a.code == b.code and
        std.mem.eql(u8, a.link, b.link);
}

/// Writes `written` once, each block as its state says, in `arena`.
pub fn attempt(
    arena: Allocator,
    as_read: AsRead,
    written: []const Block,
    states: []const State,
) Allocator.Error!Attempt {
    var w: Writer = .{
        .arena = arena,
        .as_read = as_read,
        .blocks = written,
        .states = states,
        .eol = lineEnding(as_read.text),
    };
    var units: std.ArrayList(Written.Unit) = .empty;
    var i: usize = 0;
    while (i < written.len) {
        const block = written[i];
        const end = unitEnd(written, i);
        try w.join(i);
        const start = w.out.items.len;
        var expected: ?[]const Block = null;
        if (states[i] == .source) {
            const source = as_read.sources[block.readFrom.?];
            try w.out.appendSlice(arena, as_read.text[source.start..source.end]);
            try w.enterSource(i, block, as_read.text[source.start..source.end]);
            expected = written[i..end];
        } else {
            expected = if (block.kind == .tableCell)
                try w.table(written[i..end])
            else if (try w.anew(i, block)) |one_block|
                try one(Block, arena, one_block)
            else
                null;
            if (w.demote) |at| return .{ .demote = at };
        }
        const range: Source = .{ .start = start, .end = w.out.items.len };
        try units.append(arena, .{ .at = i, .range = range, .expected = expected });
        i = end;
    }
    try w.trail();
    return .{ .written = .{ .text = w.out.items, .units = units.items } };
}
/// The line ending of the text as read, its first; a line feed where it has none.
fn lineEnding(text: []const u8) []const u8 {
    const at = std.mem.findScalar(u8, text, '\n') orelse return "\n";
    return if (at > 0 and text[at - 1] == '\r') "\r\n" else "\n";
}

/// An item of a list open where the writing is: the column its content starts at, null where
/// that can't be told, the character of its marker, and its number.
const Level = struct { col: ?usize, at: usize, char: u8, numbered: bool, number: u32 };

const Writer = struct {
    arena: Allocator,
    as_read: AsRead,
    blocks: []const Block,
    states: []const State,
    eol: []const u8,
    out: std.ArrayList(u8) = .empty,
    /// The items open, by their depth less one, in the quote `quote` deep.
    levels: std.ArrayList(Level) = .empty,
    quote: u32 = 0,
    demote: ?usize = null,

    fn put(w: *Writer, bytes: []const u8) Allocator.Error!void {
        try w.out.appendSlice(w.arena, bytes);
    }

    fn keepsJoin(w: *Writer, i: usize) bool {
        return w.states[i] != .anew;
    }

    /// The block read that the unit of the block at `i` names: its first block's, which a unit
    /// whose join is kept has.
    fn readOf(w: *Writer, i: usize) u32 {
        return w.blocks[unitOf(w.blocks, i).start].readFrom.?;
    }

    fn join(w: *Writer, i: usize) Allocator.Error!void {
        const sources = w.as_read.sources;
        if (i == 0) {
            if (w.keepsJoin(0) and w.blocks[0].readFrom.? == 0) {
                try w.put(w.as_read.text[0..sources[0].start]);
            }
            return;
        }
        const a = w.blocks[i - 1];
        const b = w.blocks[i];
        // The block read after `a`, or after its table.
        if (w.keepsJoin(i - 1) and w.keepsJoin(i) and unitEnd(w.as_read.blocks, w.readOf(i - 1)) == b.readFrom.?) {
            return w.put(w.as_read.text[sources[w.readOf(i - 1)].end..sources[b.readFrom.?].start]);
        }
        try w.put(w.eol);
        if (tight(a, b)) return;
        try w.marks(@min(a.quoteDepth, b.quoteDepth));
        try w.put(w.eol);
    }

    fn trail(w: *Writer) Allocator.Error!void {
        const text = w.as_read.text;
        // A text of no block stays what it was.
        if (w.blocks.len == 0) {
            if (w.as_read.blocks.len == 0) try w.put(text);
            return;
        }
        const last = w.blocks.len - 1;
        if (w.keepsJoin(last) and unitEnd(w.as_read.blocks, w.readOf(last)) == w.as_read.blocks.len) {
            return w.put(text[w.as_read.sources[w.readOf(last)].end..]);
        }
        if (text.len > 0 and (text[text.len - 1] == '\n' or text[text.len - 1] == '\r')) try w.put(w.eol);
    }

    /// The marks of a blank line within quotes, `>` each, a space between them.
    fn marks(w: *Writer, depth: u32) Allocator.Error!void {
        for (0..depth) |i| {
            try w.put(">");
            if (i + 1 < depth) try w.put(" ");
        }
    }

    fn enterQuote(w: *Writer, depth: u32) void {
        if (depth == w.quote) return;
        w.quote = depth;
        w.levels.clearRetainingCapacity();
    }

    fn closeBelow(w: *Writer, depth: usize) void {
        if (w.levels.items.len > depth) w.levels.shrinkRetainingCapacity(depth);
    }

    fn enterSource(w: *Writer, i: usize, block: Block, source: []const u8) Allocator.Error!void {
        w.enterQuote(block.quoteDepth);
        switch (block.kind) {
            .listItem => {
                const first = source[0 .. std.mem.findAny(u8, source, "\r\n") orelse source.len];
                const marker = markerOf(first, block.quoteDepth);
                w.closeBelow(block.listDepth -| 1);
                try w.levels.append(w.arena, .{
                    .col = if (marker) |m| m.col else null,
                    .at = i,
                    .char = if (marker) |m| m.char else '-',
                    .numbered = block.marker == .number,
                    .number = block.number,
                });
            },
            .@"opaque" => w.closeBelow(0),
            else => w.closeBelow(block.listDepth),
        }
    }

    /// The first line of an item edited, and its marks, where it is a list's item of the kind it
    /// was read as and has the number it had.
    fn marksAsRead(w: *Writer, i: usize, block: Block) ?struct { line: []const u8, marker: Marker } {
        if (w.states[i] != .edited) return null;
        const was = w.as_read.blocks[block.readFrom.?];
        if ((was.marker == .number) != (block.marker == .number) or was.number != block.number) return null;
        const source = w.as_read.sources[block.readFrom.?];
        const text = w.as_read.text[source.start..source.end];
        const line = text[0 .. std.mem.findAny(u8, text, "\r\n") orelse text.len];
        return .{ .line = line, .marker = markerOf(line, block.quoteDepth) orelse return null };
    }

    /// The column the content of the item `depth` deep starts at; null where it can't be told,
    /// with the item to write anew for it.
    fn column(w: *Writer, depth: usize) ?usize {
        if (depth == 0) return 0;
        const levels = w.levels.items;
        const level = if (levels.len >= depth) levels[depth - 1] else if (levels.len > 0) levels[levels.len - 1] else {
            return 0;
        };
        if (level.col == null) w.demote = level.at;
        return level.col;
    }

    /// Writes a block anew, and gives what it reads as.
    fn anew(w: *Writer, i: usize, block: Block) Allocator.Error!?Block {
        const a = w.arena;
        w.enterQuote(block.quoteDepth);
        var expected = block;
        expected.readFrom = null;
        switch (block.kind) {
            .@"opaque" => {
                w.closeBelow(0);
                for (block.runs) |run| try w.put(run.text);
                return null;
            },
            .listItem => {
                const depth = @max(block.listDepth, 1);
                var first: std.ArrayList(u8) = .empty;
                var col: usize = 0;
                var char: u8 = '-';
                if (w.marksAsRead(i, block)) |marks_| {
                    // An item edited keeps its marks, and its content's column with them.
                    try first.appendSlice(a, marks_.line[0..marks_.marker.end]);
                    if (marks_.marker.end == 0 or marks_.line[marks_.marker.end - 1] != ' ') try first.append(a, ' ');
                    col = marks_.marker.col;
                    char = marks_.marker.char;
                } else {
                    const indent = w.column(depth - 1) orelse return null;
                    const sibling: ?Level = if (w.levels.items.len >= depth) w.levels.items[depth - 1] else null;
                    var marker: std.ArrayList(u8) = .empty;
                    if (block.marker == .number) {
                        expected.number = @min(block.number, 999_999_999);
                        char = '.';
                        // A number that doesn't follow the item's before it starts a list.
                        if (sibling) |s| if (s.numbered) {
                            char = if (expected.number == s.number +% 1) s.char else if (s.char == '.') ')' else '.';
                        };
                        try marker.print(a, "{d}{c}", .{ expected.number, char });
                    } else {
                        if (sibling) |s| if (!s.numbered) {
                            char = s.char;
                        };
                        try marker.append(a, char);
                    }
                    col = indent + marker.items.len + 1;
                    try first.appendSlice(a, try w.prefix(block.quoteDepth, indent));
                    try first.appendSlice(a, marker.items);
                    try first.append(a, ' ');
                }
                w.closeBelow(depth - 1);
                try w.levels.append(a, .{
                    .col = col,
                    .at = i,
                    .char = char,
                    .numbered = block.marker == .number,
                    .number = expected.number,
                });
                const text = try w.spell(block.runs, .text);
                expected.runs = text.runs;
                switch (block.marker) {
                    .task => try first.appendSlice(a, "[ ] "),
                    .taskDone => try first.appendSlice(a, "[x] "),
                    else => {},
                }
                try w.lines(text.text, first.items, try w.prefix(block.quoteDepth, col));
                if ((block.marker == .task or block.marker == .taskDone) and text.runs.len == 0) return null;
                return expected;
            },
            else => {},
        }
        w.closeBelow(block.listDepth);
        const indent = w.column(block.listDepth) orelse return null;
        const lead = try w.prefix(block.quoteDepth, indent);
        switch (block.kind) {
            .paragraph => {
                const text = try w.spell(block.runs, .text);
                expected.runs = text.runs;
                try w.lines(text.text, lead, lead);
            },
            .heading => {
                expected.level = std.math.clamp(block.level, 1, 6);
                const text = try w.spell(block.runs, .heading);
                expected.runs = text.runs;
                const first = try std.mem.concat(a, u8, &.{ lead, "######"[0..expected.level], " " });
                try w.lines(text.text, first, lead);
            },
            .rule => {
                try w.put(lead);
                try w.put("---");
            },
            .codeBlock => {
                const code = try codeText(a, block.runs);
                const language = block.language[0 .. std.mem.findAny(u8, block.language, " \t\r\n") orelse
                    block.language.len];
                expected.language = language;
                expected.runs = if (code.len == 0) &.{} else try one(Run, a, .{ .text = code });
                const fence_char: u8 = if (std.mem.findScalar(u8, language, '`') != null) '~' else '`';
                const fence = try a.alloc(u8, @max(3, longestRun(code, fence_char) + 1));
                @memset(fence, fence_char);
                var info: std.ArrayList(u8) = .empty;
                for (language, 0..) |c, at| {
                    if (c == '\\' or (c == '&' and isReference(language[at..]))) {
                        try info.append(a, '\\');
                    }
                    try info.append(a, c);
                }
                try w.put(lead);
                try w.put(fence);
                try w.put(info.items);
                if (code.len > 0) {
                    var rows = std.mem.splitScalar(u8, code, '\n');
                    while (rows.next()) |row| {
                        try w.put(w.eol);
                        try w.put(if (row.len == 0) std.mem.trimEnd(u8, lead, " ") else lead);
                        try w.put(row);
                    }
                }
                try w.put(w.eol);
                try w.put(lead);
                try w.put(fence);
            },
            .listItem, .@"opaque", .tableCell => unreachable,
        }
        return expected;
    }

    /// A line's marks: the quotes', and the spaces of the lists it is in.
    fn prefix(w: *Writer, quote: u32, indent: usize) Allocator.Error![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        for (0..quote) |_| try out.appendSlice(w.arena, "> ");
        @memset(try out.addManyAsSlice(w.arena, indent), ' ');
        return out.items;
    }

    /// Writes `text`'s lines, the first after `first` and the others after `rest`; a line with no
    /// text without the spaces its marks end with.
    fn lines(w: *Writer, text: []const u8, first: []const u8, rest: []const u8) Allocator.Error!void {
        var rows = std.mem.splitScalar(u8, text, '\n');
        var at_first = true;
        while (rows.next()) |row| {
            if (!at_first) try w.put(w.eol);
            const marks_ = if (at_first) first else rest;
            try w.put(if (row.len == 0) std.mem.trimEnd(u8, marks_, " ") else marks_);
            try w.put(row);
            at_first = false;
        }
    }

    fn spell(w: *Writer, runs: []const Run, spelling: Spelling) Allocator.Error!Inline {
        return writeInline(w.arena, runs, spelling);
    }

    /// Writes a table's cells anew, and gives what it reads as; null where the column of the list
    /// it is in can't be told. It is as deep as its first cell.
    fn table(w: *Writer, cells: []const Block) Allocator.Error!?[]const Block {
        const a = w.arena;
        const first = cells[0];
        w.enterQuote(first.quoteDepth);
        w.closeBelow(first.listDepth);
        const indent = w.column(first.listDepth) orelse return null;
        const lead = try w.prefix(first.quoteDepth, indent);
        const grid: Grid = try .of(a, cells);
        const width = grid.columns.len;
        const runs = try a.alloc(std.ArrayList(Run), grid.rows.len * width);
        @memset(runs, .empty);
        const aligns = try a.alloc(?ColumnAlign, width);
        @memset(aligns, null);
        for (cells) |cell| {
            const at = grid.place(cell);
            if (hasText(runs[at].items) and hasText(cell.runs)) try runs[at].append(a, .{ .text = "\n" });
            try runs[at].appendSlice(a, cell.runs);
            if (aligns[at % width] == null) aligns[at % width] = cell.columnAlign;
        }
        const expected = try a.alloc(Block, runs.len);
        for (0..grid.rows.len) |row| {
            if (row > 0) try w.put(w.eol);
            try w.put(lead);
            try w.put("|");
            for (0..width) |col| {
                const at = row * width + col;
                const text = try w.spell(runs[at].items, .cell);
                try w.put(" ");
                try w.put(text.text);
                try w.put(" |");
                expected[at] = .{
                    .kind = .tableCell,
                    .listDepth = first.listDepth,
                    .quoteDepth = first.quoteDepth,
                    .row = @intCast(row),
                    .column = @intCast(col),
                    .columnAlign = aligns[col] orelse .none,
                    .runs = text.runs,
                };
            }
            if (row > 0) continue;
            try w.put(w.eol);
            try w.put(lead);
            try w.put("|");
            for (aligns) |alignment| {
                try w.put(switch (alignment orelse .none) {
                    .none => " --- |",
                    .left => " :--- |",
                    .center => " :---: |",
                    .right => " ---: |",
                });
            }
        }
        return expected;
    }
};

fn one(comptime T: type, arena: Allocator, item: T) Allocator.Error![]const T {
    const out = try arena.alloc(T, 1);
    out[0] = item;
    return out;
}

/// The places a table's cells name, each row's and each column's in order, without those no
/// cell names, but for the header's row.
const Grid = struct {
    rows: []const u32,
    columns: []const u32,

    fn of(arena: Allocator, cells: []const Block) Allocator.Error!Grid {
        var rows: std.ArrayList(u32) = .empty;
        var columns: std.ArrayList(u32) = .empty;
        try rows.append(arena, 0);
        for (cells) |cell| {
            if (std.mem.findScalar(u32, rows.items, cell.row) == null) try rows.append(arena, cell.row);
            if (std.mem.findScalar(u32, columns.items, cell.column) == null) try columns.append(arena, cell.column);
        }
        std.mem.sort(u32, rows.items, {}, std.sort.asc(u32));
        std.mem.sort(u32, columns.items, {}, std.sort.asc(u32));
        return .{ .rows = rows.items, .columns = columns.items };
    }

    fn place(grid: Grid, cell: Block) usize {
        const row = std.mem.findScalar(u32, grid.rows, cell.row).?;
        return row * grid.columns.len + std.mem.findScalar(u32, grid.columns, cell.column).?;
    }
};

/// A code block's text as it reads: its runs' text, each line ending a line feed, and no NUL.
fn codeText(arena: Allocator, runs: []const Run) Allocator.Error![]const u8 {
    const text = try joined(arena, runs);
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        switch (text[i]) {
            '\r' => {
                try out.append(arena, '\n');
                if (i + 1 < text.len and text[i + 1] == '\n') i += 1;
            },
            0 => try out.appendSlice(arena, "\u{FFFD}"),
            else => |c| try out.append(arena, c),
        }
    }
    return out.items;
}

fn longestRun(text: []const u8, c: u8) usize {
    var longest: usize = 0;
    var current: usize = 0;
    for (text) |x| {
        current = if (x == c) current + 1 else 0;
        longest = @max(longest, current);
    }
    return longest;
}

/// Whether two blocks are joined by a line break alone: an item after another block of a list,
/// where it starts a line no paragraph before it takes in.
fn tight(a: Block, b: Block) bool {
    // A table's rows go on to a line that starts no block after a paragraph.
    if (a.kind == .tableCell) return false;
    if (b.kind != .listItem or a.listDepth == 0 or a.quoteDepth != b.quoteDepth) return false;
    if (b.listDepth <= a.listDepth) return true;
    if (a.kind != .listItem or b.listDepth != a.listDepth + 1) return false;
    // An item within the item before it interrupts its paragraph: one with text, numbered from 1.
    var text = false;
    for (b.runs) |run| text = text or run.text.len > 0;
    return text and (b.marker != .number or b.number == 1);
}

/// An item's marks as its first line has them: the column its content starts at, after its
/// quotes' marks, its marker's character, and the byte its content starts at.
const Marker = struct { col: usize, char: u8, end: usize };

/// An item's marks, read from its first line; null where a tab is among them.
fn markerOf(line: []const u8, quote: u32) ?Marker {
    var i: usize = 0;
    for (0..quote) |_| {
        var spaces: usize = 0;
        while (i < line.len and line[i] == ' ' and spaces < 3) : (spaces += 1) i += 1;
        if (i >= line.len or line[i] != '>') return null;
        i += 1;
        if (i < line.len and line[i] == ' ') i += 1;
    }
    const start = i;
    while (i < line.len and line[i] == ' ') i += 1;
    const indent = i - start;
    if (i >= line.len) return null;
    var width: usize = 1;
    var char = line[i];
    if (std.ascii.isDigit(char)) {
        var end = i;
        while (end < line.len and std.ascii.isDigit(line[end])) end += 1;
        if (end >= line.len) return null;
        char = line[end];
        width = end - i + 1;
    }
    if (std.mem.findScalar(u8, "-+*.)", char) == null) return null;
    i += width;
    const marker_end = i;
    var spaces: usize = 0;
    while (i < line.len and line[i] == ' ') : (spaces += 1) i += 1;
    if (std.mem.findScalar(u8, line[start..i], '\t') != null or (i < line.len and line[i] == '\t')) return null;
    if (spaces == 0 or spaces >= 5 or i >= line.len) {
        return .{ .col = indent + width + 1, .char = char, .end = marker_end + @min(spaces, 1) };
    }
    return .{ .col = indent + width + spaces, .char = char, .end = i };
}

/// The text of a paragraph, a heading or an item written anew, its lines parted by line feeds,
/// and the runs it reads as.
pub const Inline = struct { text: []const u8, runs: []const Run };

const Mark = enum { link, bold, italic, strike };

/// A mark open, with the character of its delimiter: `*` or `_` for bold and italic, `~` for
/// strike-through, 0 for a link.
const Open = struct { mark: Mark, link: []const u8 = "", char: u8 = 0 };

const Piece = union(enum) {
    text: Text,
    open: Open,
    close: Open,
    code: []const u8,
    autolink: []const u8,

    const Text = struct { raw: []const u8, encodeFirst: bool = false, encodeLast: bool = false };

    /// The character of an emphasis' delimiter, 0 for any other piece.
    fn delimiter(piece: Piece) u8 {
        return switch (piece) {
            .open, .close => |o| o.char,
            else => 0,
        };
    }
};

/// The character bold or italic opened now is delimited by: `*`, or `_` where the delimiter
/// before it, or the emphasis it is within, has `*`. Two delimiters of one character beside each
/// other would read as one, and one within another of its character could close it.
fn delimiterFor(pieces: []const Piece, stack: []const Open) u8 {
    if (pieces.len > 0 and pieces[pieces.len - 1].delimiter() == '*') return '_';
    var at = stack.len;
    while (at > 0) {
        at -= 1;
        switch (stack[at].mark) {
            .bold, .italic => return if (stack[at].char == '*') '_' else '*',
            .link => break,
            .strike => {},
        }
    }
    return '*';
}

/// What a text written anew is of: a paragraph or an item, a heading, which is one line, or a
/// table's cell, one line within pipes.
pub const Spelling = enum { text, heading, cell };

/// Writes runs as the text of a block anew: with `*` for bold and italic where that reads back
/// as written, else with `_` for those beside or within a `*`.
pub fn writeInline(arena: Allocator, runs_in: []const Run, spelling: Spelling) Allocator.Error!Inline {
    const runs = try forWriting(arena, runs_in);
    const plain = try spellInline(arena, runs, spelling, false);
    const read_as = readInline(arena, plain.text, spelling) catch |err| switch (err) {
        error.Opaque => return spellInline(arena, runs, spelling, true),
        error.OutOfMemory => return error.OutOfMemory,
    };
    const got = try merged(arena, read_as);
    var same_runs = got.len == plain.runs.len;
    if (same_runs) for (got, plain.runs) |a, b| {
        same_runs = same_runs and sameStyle(a, b) and std.mem.eql(u8, a.text, b.text);
    };
    return if (same_runs) plain else spellInline(arena, runs, spelling, true);
}

fn readInline(arena: Allocator, text: []const u8, spelling: Spelling) inlines.Error![]const Run {
    return inlines.runs(arena, if (spelling == .cell) try tables.cellInline(arena, text) else text, false);
}

fn spellInline(arena: Allocator, runs: []const Run, spelling: Spelling, alternate: bool) Allocator.Error!Inline {
    var pieces: std.ArrayList(Piece) = .empty;
    var expected: std.ArrayList(Run) = .empty;
    var stack: std.ArrayList(Open) = .empty;
    var trailing: []const u8 = "";
    for (runs, 0..) |run, k| {
        const auto = isAutolink(runs, k);
        // The marks open that this run has not, and those above them, close.
        const keep = kept(stack.items, run, auto);
        while (stack.items.len > keep) try pieces.append(arena, .{ .close = stack.pop().? });
        if (trailing.len > 0) {
            try pieces.append(arena, .{ .text = .{ .raw = trailing } });
            try appendRun(arena, &expected, styled(stack.items, trailing));
        }
        // The marks this run has and none open, those that last longer outside.
        var opens: std.ArrayList(Open) = .empty;
        for ([_]Mark{ .link, .bold, .italic, .strike }) |mark| {
            if (!has(run, mark, auto)) continue;
            const open: Open = .{ .mark = mark, .link = if (mark == .link) run.link else "" };
            if (onStack(stack.items, open)) continue;
            try opens.append(arena, open);
        }
        std.mem.sort(Open, opens.items, Lasting{ .runs = runs, .from = k }, Lasting.longer);
        var text = run.text;
        if (!run.code and !auto and emphasis(opens.items)) {
            const lead = leadingSpace(text);
            if (lead > 0) {
                try pieces.append(arena, .{ .text = .{ .raw = text[0..lead] } });
                try appendRun(arena, &expected, styled(stack.items, text[0..lead]));
                text = text[lead..];
            }
        }
        for (opens.items) |*open| {
            open.char = switch (open.mark) {
                .link => 0,
                .bold, .italic => if (alternate) delimiterFor(pieces.items, stack.items) else '*',
                .strike => '~',
            };
            try pieces.append(arena, .{ .open = open.* });
            try stack.append(arena, open.*);
        }
        // What closes after this run: a space it ends with is written after it.
        trailing = "";
        if (!run.code and !auto) {
            const next_keep = if (k + 1 < runs.len) kept(stack.items, runs[k + 1], isAutolink(runs, k + 1)) else 0;
            if (emphasis(stack.items[next_keep..])) {
                const end = text.len - trailingSpace(text);
                trailing = text[end..];
                text = text[0..end];
            }
        }
        var as_read = styled(stack.items, text);
        if (run.code) {
            as_read.code = true;
            try pieces.append(arena, .{ .code = text });
        } else if (auto) {
            as_read.link = run.link;
            try pieces.append(arena, .{ .autolink = text });
        } else try pieces.append(arena, .{ .text = .{ .raw = text } });
        try appendRun(arena, &expected, as_read);
    }
    while (stack.pop()) |open| try pieces.append(arena, .{ .close = open });
    if (trailing.len > 0) {
        try pieces.append(arena, .{ .text = .{ .raw = trailing } });
        try appendRun(arena, &expected, .{ .text = trailing });
    }
    const text = try render(arena, pieces.items, spelling);
    return .{ .text = if (spelling == .cell) try tables.escapePipes(arena, text) else text, .runs = expected.items };
}

/// Runs as they are written: no empty one, a NUL as U+FFFD, a line break in code as a space, no
/// emphasis on a run of spaces alone, and each two beside each other in one style made one.
fn forWriting(arena: Allocator, runs: []const Run) Allocator.Error![]const Run {
    var out: std.ArrayList(Run) = .empty;
    for (runs) |run| {
        if (run.text.len == 0) continue;
        var with = run;
        var text: std.ArrayList(u8) = .empty;
        for (run.text) |c| switch (c) {
            0 => try text.appendSlice(arena, "\u{FFFD}"),
            '\n', '\r' => try text.append(arena, if (run.code) ' ' else c),
            else => try text.append(arena, c),
        };
        with.text = text.items;
        if (!run.code and leadingSpace(with.text) == with.text.len) {
            with.bold = false;
            with.italic = false;
            with.strike = false;
        }
        try appendRun(arena, &out, with);
    }
    return out.items;
}

fn has(run: Run, mark: Mark, auto: bool) bool {
    return switch (mark) {
        .link => run.link.len > 0 and !auto,
        .bold => run.bold,
        .italic => run.italic,
        .strike => run.strike,
    };
}

fn onStack(stack: []const Open, open: Open) bool {
    for (stack) |o| if (o.mark == open.mark and std.mem.eql(u8, o.link, open.link)) return true;
    return false;
}

/// How many of the marks open, from the bottom, a run has.
fn kept(stack: []const Open, run: Run, auto: bool) usize {
    for (stack, 0..) |o, i| {
        if (!has(run, o.mark, auto) or (o.mark == .link and !std.mem.eql(u8, o.link, run.link))) return i;
    }
    return stack.len;
}

fn emphasis(opens: []const Open) bool {
    for (opens) |o| if (o.mark != .link) return true;
    return false;
}

const Lasting = struct {
    runs: []const Run,
    from: usize,

    fn length(l: Lasting, open: Open) usize {
        var k = l.from;
        while (k < l.runs.len and has(l.runs[k], open.mark, isAutolink(l.runs, k)) and
            (open.mark != .link or std.mem.eql(u8, l.runs[k].link, open.link))) k += 1;
        return k - l.from;
    }

    fn longer(l: Lasting, a: Open, b: Open) bool {
        const x = l.length(a);
        const y = l.length(b);
        return x > y or (x == y and @backingInt(a.mark) < @backingInt(b.mark));
    }
};

fn styled(stack: []const Open, text: []const u8) Run {
    var run: Run = .{ .text = text };
    for (stack) |o| switch (o.mark) {
        .link => run.link = o.link,
        .bold => run.bold = true,
        .italic => run.italic = true,
        .strike => run.strike = true,
    };
    return run;
}

/// Whether a run is written as `<address>`: a link of its own whose text is its address, or an
/// email address its address mails.
fn isAutolink(runs: []const Run, k: usize) bool {
    const run = runs[k];
    if (run.link.len == 0 or run.code) return false;
    if (k > 0 and std.mem.eql(u8, runs[k - 1].link, run.link)) return false;
    if (k + 1 < runs.len and std.mem.eql(u8, runs[k + 1].link, run.link)) return false;
    const email = std.mem.startsWith(u8, run.link, "mailto:") and std.mem.eql(u8, run.link[7..], run.text);
    if (!email and !std.mem.eql(u8, run.link, run.text)) return false;
    var buf: [512]u8 = undefined;
    if (run.text.len + 2 > buf.len) return false;
    buf[0] = '<';
    @memcpy(buf[1 .. run.text.len + 1], run.text);
    buf[run.text.len + 1] = '>';
    const auto = inlines.autolinkEnd(buf[0 .. run.text.len + 2], 0) orelse return false;
    return auto.end == run.text.len + 2 and auto.email == email;
}

fn leadingSpace(text: []const u8) usize {
    var i: usize = 0;
    while (i < text.len and chars.after(text, i) == .whitespace) i += charLength(text, i);
    return i;
}

fn trailingSpace(text: []const u8) usize {
    var end = text.len;
    while (end > 0 and chars.before(text, end) == .whitespace) {
        end -= 1;
        while (end > 0 and text[end] & 0xC0 == 0x80) end -= 1;
    }
    return text.len - end;
}

fn charLength(text: []const u8, at: usize) usize {
    const len = std.unicode.utf8ByteSequenceLength(text[at]) catch return 1;
    return @min(len, text.len - at);
}

/// The pieces as text, with the references a delimiter needs beside it to open or close.
fn render(arena: Allocator, pieces: []Piece, spelling: Spelling) Allocator.Error![]const u8 {
    const written = try arena.alloc([]const u8, pieces.len);
    while (true) {
        var line_start = true;
        for (pieces, written, 0..) |piece, *out, i| {
            out.* = try renderPiece(arena, piece, .{
                .lineStart = line_start,
                .blockStart = i == 0,
                .blockEnd = i + 1 == pieces.len,
                .beforeLink = i + 1 < pieces.len and pieces[i + 1] == .open and pieces[i + 1].open.mark == .link,
                .afterLink = i > 0 and pieces[i - 1] == .open and pieces[i - 1].open.mark == .link,
                .heading = spelling == .heading,
                .cell = spelling == .cell,
            });
            if (out.len > 0) line_start = out.*[out.len - 1] == '\n';
        }
        if (!try encodeAroundDelimiters(pieces, written)) break;
    }
    return std.mem.concat(arena, u8, written);
}

/// Marks the characters to write as references where a delimiter beside them would neither open
/// nor close as it is to; whether it marked any.
fn encodeAroundDelimiters(pieces: []Piece, written: []const []const u8) Allocator.Error!bool {
    var changed = false;
    var i: usize = 0;
    while (i < pieces.len) {
        const c = pieces[i].delimiter();
        if (c == 0) {
            i += 1;
            continue;
        }
        var end = i;
        var opens = false;
        var closes = false;
        while (end < pieces.len and pieces[end].delimiter() == c) : (end += 1) {
            if (pieces[end] == .open) opens = true else closes = true;
        }
        const before = if (i > 0) lastClass(written[i - 1]) else .whitespace;
        const after = if (end < pieces.len) firstClass(written[end]) else .whitespace;
        const spaced_before = before == .whitespace or before == .punctuation;
        const spaced_after = after == .whitespace or after == .punctuation;
        const left = after != .whitespace and (after != .punctuation or spaced_before);
        const right = before != .whitespace and (before != .punctuation or spaced_after);
        // Within a word, `_` neither opens nor closes.
        const can_open = left and (c != '_' or !right or before == .punctuation);
        const can_close = right and (c != '_' or !left or after == .punctuation);
        const fails = before == .unknown or after == .unknown or (opens and !can_open) or (closes and !can_close);
        if (fails) {
            // A character not known first; then one that is no punctuation.
            const unknown = before == .unknown or after == .unknown;
            if (i > 0 and pieces[i - 1] == .text and (before == .unknown or (!unknown and before == .other))) {
                if (!pieces[i - 1].text.encodeLast) changed = true;
                pieces[i - 1].text.encodeLast = true;
            }
            if (end < pieces.len and pieces[end] == .text and (after == .unknown or (!unknown and after == .other))) {
                if (!pieces[end].text.encodeFirst) changed = true;
                pieces[end].text.encodeFirst = true;
            }
        }
        i = end;
    }
    return changed;
}

fn lastClass(written: []const u8) chars.Class {
    if (written.len == 0) return .whitespace;
    return chars.before(written, written.len);
}

fn firstClass(written: []const u8) chars.Class {
    if (written.len == 0) return .whitespace;
    return chars.after(written, 0);
}

const Context = struct {
    lineStart: bool,
    blockStart: bool,
    blockEnd: bool,
    beforeLink: bool,
    /// The text starts a link's: an item's `[\t]` would be a task's marker GitHub may not take.
    afterLink: bool,
    heading: bool,
    /// The text is a table's cell's, where a line break is `<br>`.
    cell: bool,
};

fn renderPiece(arena: Allocator, piece: Piece, context: Context) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    switch (piece) {
        .text => |text| try renderText(arena, &out, text, context),
        .open => |open| switch (open.mark) {
            .link => try out.append(arena, '['),
            .italic => try out.append(arena, open.char),
            .bold, .strike => try out.appendSlice(arena, &.{ open.char, open.char }),
        },
        .close => |open| switch (open.mark) {
            .link => {
                try out.appendSlice(arena, "](");
                try destination(arena, &out, open.link);
                try out.append(arena, ')');
            },
            .italic => try out.append(arena, open.char),
            .bold, .strike => try out.appendSlice(arena, &.{ open.char, open.char }),
        },
        .code => |code| {
            const fence = try arena.alloc(u8, longestRun(code, '`') + 1);
            @memset(fence, '`');
            // A space at each end is taken off as it is read: one more where the code has them,
            // or starts or ends with a backtick.
            const pad = code.len > 0 and (code[0] == '`' or code[code.len - 1] == '`' or
                (code[0] == ' ' and code[code.len - 1] == ' ' and std.mem.findNone(u8, code, " ") != null));
            try out.appendSlice(arena, fence);
            if (pad) try out.append(arena, ' ');
            try out.appendSlice(arena, code);
            if (pad) try out.append(arena, ' ');
            try out.appendSlice(arena, fence);
        },
        .autolink => |address| {
            try out.append(arena, '<');
            try out.appendSlice(arena, address);
            try out.append(arena, '>');
        },
    }
    return out.items;
}

/// A link's destination: in angle brackets where it holds a space or a control character.
fn destination(arena: Allocator, out: *std.ArrayList(u8), address: []const u8) Allocator.Error!void {
    var pointed = false;
    for (address) |c| pointed = pointed or c <= ' ' or c == 0x7F;
    if (pointed) try out.append(arena, '<');
    for (address, 0..) |c, i| {
        const escape = switch (c) {
            '\\', '<', '>' => true,
            '(', ')' => !pointed,
            '&' => isReference(address[i..]),
            else => false,
        };
        if (escape) try out.append(arena, '\\');
        try out.append(arena, if (c == '\n') ' ' else c);
    }
    if (pointed) try out.append(arena, '>');
}

/// Writes text, escaping what would read as markup.
fn renderText(arena: Allocator, out: *std.ArrayList(u8), text: Piece.Text, context: Context) Allocator.Error!void {
    const raw = text.raw;
    var line_start = context.lineStart;
    var i: usize = 0;
    while (i < raw.len) {
        const len = charLength(raw, i);
        const last = i + len == raw.len;
        const c = raw[i];
        const at = i;
        i += len;
        defer line_start = c == '\n' and !context.heading and !context.cell;
        if ((at == 0 and text.encodeFirst) or (last and text.encodeLast)) {
            try reference(arena, out, raw[at .. at + len]);
            continue;
        }
        switch (c) {
            '\n' => if (context.cell) {
                try out.appendSlice(arena, "<br>");
            } else if (context.heading or (at == 0 and context.blockStart) or (last and context.blockEnd)) {
                try out.appendSlice(arena, "&#10;");
            } else try out.appendSlice(arena, "\\\n"),
            '\r' => try out.appendSlice(arena, "&#13;"),
            ' ', '\t' => if (line_start or (last and context.blockEnd) or
                (at == 0 and c == '\t' and context.afterLink))
            {
                try reference(arena, out, raw[at .. at + 1]);
            } else try out.append(arena, c),
            // Within a word, `_` neither opens nor closes; a letter written as a reference is
            // punctuation.
            '_' => if (at > 0 and !last and std.ascii.isAlphanumeric(raw[at - 1]) and
                std.ascii.isAlphanumeric(raw[i]) and !(at == 1 and text.encodeFirst) and
                !(i + 1 == raw.len and text.encodeLast))
            {
                try out.append(arena, c);
            } else try escaped(arena, out, c),
            '0'...'9' => {
                // A number that starts a line, with `.` or `)` after it, would start a list.
                var end = at;
                while (end < raw.len and std.ascii.isDigit(raw[end])) end += 1;
                if (line_start and !context.heading and end < raw.len and (raw[end] == '.' or raw[end] == ')')) {
                    try out.appendSlice(arena, raw[at..end]);
                    try escaped(arena, out, raw[end]);
                    i = end + 1;
                } else try out.append(arena, c);
            },
            else => if (isMarkup(raw, at, line_start and !context.heading, context)) {
                try escaped(arena, out, c);
            } else try out.appendSlice(arena, raw[at .. at + len]),
        }
    }
}

/// Whether the character at `at` would read as markup, where `line_start` says that it starts a
/// line of a paragraph.
fn isMarkup(raw: []const u8, at: usize, line_start: bool, context: Context) bool {
    const last = at + 1 == raw.len;
    return switch (raw[at]) {
        '\\', '`', '*', '~', '[', ']', '<', '_' => true,
        '&' => isReference(raw[at..]),
        '@' => inlines.emailAround(raw, at),
        '!' => last and context.beforeLink,
        // What GitHub links as an address.
        ':' => line_start or (std.mem.startsWith(u8, raw[at + 1 ..], "//") and
            (std.ascii.endsWithIgnoreCase(raw[0..at], "http") or std.ascii.endsWithIgnoreCase(raw[0..at], "https") or
                std.ascii.endsWithIgnoreCase(raw[0..at], "ftp"))),
        '.' => std.ascii.endsWithIgnoreCase(raw[0..at], "www"),
        // A heading's closing `#`s, and a line's first in a paragraph.
        '#' => line_start or (context.heading and context.blockEnd and std.mem.findNone(u8, raw[at..], "#") == null),
        '>', '-', '+', '=', '|' => line_start,
        else => false,
    };
}

fn isReference(text: []const u8) bool {
    var buf: [4]u8 = undefined;
    return chars.reference(text, &buf) != null;
}

fn escaped(arena: Allocator, out: *std.ArrayList(u8), c: u8) Allocator.Error!void {
    try out.append(arena, '\\');
    try out.append(arena, c);
}

/// A character as a numeric reference.
fn reference(arena: Allocator, out: *std.ArrayList(u8), bytes: []const u8) Allocator.Error!void {
    const cp: u21 = if (bytes.len == 1) bytes[0] else chars.decode(bytes) orelse 0xFFFD;
    try out.print(arena, "&#{d};", .{cp});
}
