//! Markdown read into a document of blocks and styled runs
//! (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md). It is pure: a text in, a
//! document out, with no executor. It reads what the editor of an issue's text knows as
//! CommonMark 0.31.2 and GitHub's extensions for tasks and for text struck through define it;
//! the rest is an opaque block, which holds its source.
//!
//! The tree of `blocks.zig` is flattened into a list of blocks, each deep in lists and in quotes.
//! A table, as GitHub's extension defines it, is its cells
//! (docs/adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md, `tables.zig`): a
//! paragraph whose second line is a delimiter row of as many cells as its first.
//!
//! What is opaque is a unit: a block of the text's top level, or an item of a list there, whole.
//! A unit is opaque where anything in it is: an HTML block, a paragraph whose inlines are not
//! known (`inlines.zig`), a definition of a link, a list's item whose first block is no
//! paragraph, an ordered task, an empty quote, and a quote within a list. Of a table, what the
//! reading is not sure of is opaque: a delimiter row under a line other than a paragraph's
//! first, or not of hyphens and colons alone, a line of it taken in lazily, and a row that would
//! start a block after a table where it doesn't after a paragraph.

const std = @import("std");
const Allocator = std.mem.Allocator;
const types = @import("gitdesk_machine").types;
const Document = types.Document;
const Block = types.Block;
const Run = types.Run;
const blocks = @import("blocks.zig");
const inlines = @import("inlines.zig");
const tables = @import("tables.zig");
const writing = @import("write.zig");

pub const Source = blocks.Source;

/// A document as read, with the source of each block, by the place of the block.
pub const Read = struct { document: Document, sources: []const Source };

/// `text` as a document, allocated in `gpa`, which `free` frees. Each block's `readFrom` is its
/// place.
pub fn read(gpa: Allocator, text: []const u8) Allocator.Error!Document {
    const with = try readWithSources(gpa, text);
    gpa.free(with.sources);
    return with.document;
}

/// `read`, with the source of each block, which the caller frees with `gpa` too.
pub fn readWithSources(gpa: Allocator, text: []const u8) Allocator.Error!Read {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const tree = try blocks.parse(arena, text);
    var flat: Flat = .{ .arena = arena, .tree = tree, .text = text, .definitions = definesLinks(tree) };
    for (tree.node(0).children.items) |child| {
        if (tree.node(child).kind == .list) {
            for (tree.node(child).children.items, 0..) |item, at| {
                try flat.unit(item, .{ .list = child, .at = at });
            }
        } else try flat.unit(child, null);
    }
    const document = try copy(gpa, flat.blocks.items);
    errdefer free(gpa, document);
    return .{ .document = document, .sources = try gpa.dupe(Source, flat.sources.items) };
}

/// `document` as Markdown, allocated in `gpa`: `as_read`, the text it was read from, is read again
/// and compared, and a block whose content is as the block it names was read is written as that
/// block's source, the others anew (`write.zig`). Blocks are joined as they were where both are
/// where they were, and the text before the first and after the last stays with them; so a
/// document as read comes out as `as_read`, byte for byte. A paragraph with no text is written
/// as nothing.
///
/// What is written is read again: where a block doesn't read back as it is, the blocks beside
/// it that were written as read are written anew and their joins with them, until it does. A
/// document within what the editor knows reads back as it is but for spaces at the edges of
/// bold, italic and strike-through, which are written outside them, as `write.zig` says.
pub fn write(gpa: Allocator, document: Document, as_read: []const u8) Allocator.Error![]u8 {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const old = try readWithSources(arena, as_read);
    const was: writing.AsRead = .{ .text = as_read, .blocks = old.document.blocks, .sources = old.sources };
    var written: std.ArrayList(Block) = .empty;
    var states: std.ArrayList(writing.State) = .empty;
    var unchanged = document.blocks.len == old.document.blocks.len;
    for (document.blocks) |block| {
        if (writing.isEmpty(block)) {
            unchanged = false;
            continue;
        }
        try written.append(arena, block);
    }
    // A unit's state is its first block's, which each of its blocks has.
    var i: usize = 0;
    while (i < written.items.len) {
        const end = writing.unitEnd(written.items, i);
        const state = try writing.stateOf(arena, written.items[i..end], old.document.blocks);
        unchanged = unchanged and state == .source and written.items[i].readFrom.? == i;
        try states.appendNTimes(arena, state, end - i);
        i = end;
    }
    if (unchanged) return gpa.dupe(u8, as_read);
    while (true) {
        const out = switch (try writing.attempt(arena, was, written.items, states.items)) {
            .demote => |at| {
                setUnit(written.items, states.items, at, .edited);
                continue;
            },
            .written => |out| out,
        };
        const again = try readWithSources(arena, out.text);
        const failed = (try firstFailure(arena, out, again)) orelse return gpa.dupe(u8, out.text);
        // The units beside it, one step each: from their source to anew, then to joined anew.
        const unit = writing.unitOf(written.items, failed);
        var at = if (unit.start > 0) writing.unitOf(written.items, unit.start - 1).start else unit.start;
        const last = if (unit.end < written.items.len) writing.unitEnd(written.items, unit.end) else unit.end;
        var demoted = false;
        while (at < last) : (at = writing.unitEnd(written.items, at)) {
            setUnit(written.items, states.items, at, switch (states.items[at]) {
                .source => .edited,
                .edited => .anew,
                .anew => continue,
            });
            demoted = true;
        }
        if (!demoted) return gpa.dupe(u8, out.text);
    }
}

/// Sets the state of the unit the block at `at` is in.
fn setUnit(written: []const Block, states: []writing.State, at: usize, state: writing.State) void {
    const unit = writing.unitOf(written, at);
    @memset(states[unit.start..unit.end], state);
}

/// The place of the first unit written that doesn't read back as it is: as no unit, as more
/// than one, or as another.
fn firstFailure(arena: Allocator, written: writing.Written, again: Read) Allocator.Error!?usize {
    const units = written.units;
    if (units.len == 0) return null;
    const count = try arena.alloc(usize, units.len);
    @memset(count, 0);
    var at: usize = 0;
    var i: usize = 0;
    const blocks_again = again.document.blocks;
    while (i < blocks_again.len) {
        const end = writing.unitEnd(blocks_again, i);
        defer i = end;
        while (at + 1 < units.len and units[at + 1].range.start <= again.sources[i].start) at += 1;
        count[at] += 1;
        const expected = units[at].expected orelse continue;
        if (count[at] > 1 or expected.len != end - i) return units[at].at;
        for (expected, blocks_again[i..end]) |want, got| {
            if (!try writing.same(arena, got, want)) return units[at].at;
        }
    }
    for (count, units) |n, unit| {
        if (unit.expected != null and n != 1) return unit.at;
    }
    return null;
}

/// Frees a document `read` allocated.
pub fn free(gpa: Allocator, document: Document) void {
    for (document.blocks) |block| freeBlock(gpa, block);
    gpa.free(document.blocks);
}

fn freeBlock(gpa: Allocator, block: Block) void {
    for (block.runs) |run| {
        gpa.free(run.text);
        gpa.free(run.link);
    }
    gpa.free(block.runs);
    gpa.free(block.language);
}

fn copy(gpa: Allocator, from: []const Block) Allocator.Error!Document {
    const out = try gpa.alloc(Block, from.len);
    var done: usize = 0;
    errdefer {
        for (out[0..done]) |block| freeBlock(gpa, block);
        gpa.free(out);
    }
    for (from, out) |block, *to| {
        to.* = try copyBlock(gpa, block);
        done += 1;
    }
    return .{ .blocks = out };
}

fn copyBlock(gpa: Allocator, block: Block) Allocator.Error!Block {
    const language = try gpa.dupe(u8, block.language);
    errdefer gpa.free(language);
    const runs = try gpa.alloc(Run, block.runs.len);
    var done: usize = 0;
    errdefer {
        for (runs[0..done]) |run| {
            gpa.free(run.text);
            gpa.free(run.link);
        }
        gpa.free(runs);
    }
    for (block.runs, runs) |run, *to| {
        const text = try gpa.dupe(u8, run.text);
        errdefer gpa.free(text);
        to.* = run;
        to.text = text;
        to.link = try gpa.dupe(u8, run.link);
        done += 1;
    }
    var out = block;
    out.language = language;
    out.runs = runs;
    return out;
}

/// Whether a paragraph of the text may define a link by reference, or a footnote: one that
/// starts with `[`, whose first `]` not escaped is followed by `:`. A pair of brackets anywhere
/// may then use it.
fn definesLinks(tree: blocks.Tree) bool {
    for (tree.nodes) |node| {
        if (node.kind == .paragraph or (node.kind == .heading and node.setext)) {
            if (mayDefine(node.lines.items)) return true;
        }
    }
    return false;
}

fn mayDefine(lines: []const blocks.Line) bool {
    if (lines.len == 0) return false;
    if (!std.mem.startsWith(u8, std.mem.trimStart(u8, lines[0].text, " \t"), "[")) return false;
    // A definition's label may end on a later line than it starts.
    for (lines) |line| {
        var i: usize = 0;
        while (i < line.text.len) : (i += 1) {
            if (line.text[i] == '\\') {
                i += 1;
            } else if (line.text[i] == ']') return i + 1 < line.text.len and line.text[i + 1] == ':';
        }
    }
    return false;
}

/// Where in a list an item is.
const InList = struct { list: u32, at: usize };

const Flat = struct {
    arena: Allocator,
    tree: blocks.Tree,
    text: []const u8,
    definitions: bool,
    blocks: std.ArrayList(Block) = .empty,
    sources: std.ArrayList(Source) = .empty,

    /// A block of the top level, or an item of a list there, as blocks, or as one opaque block.
    fn unit(f: *Flat, id: u32, in_list: ?InList) Allocator.Error!void {
        const mark = f.blocks.items.len;
        const read_as = if (in_list) |at| f.item(id, at, 1, 0) else f.block(id, 0, 0);
        read_as catch |err| switch (err) {
            error.Opaque => {
                f.blocks.shrinkRetainingCapacity(mark);
                f.sources.shrinkRetainingCapacity(mark);
                const first = f.tree.node(id).firstLine;
                const last = f.tree.lastLine(id);
                const source = f.text[f.tree.lineStarts[first]..f.tree.lineEnds[last]];
                try f.add(.{ .kind = .@"opaque", .runs = try f.oneRun(source) }, first, last);
            },
            error.OutOfMemory => return error.OutOfMemory,
        };
    }

    fn add(f: *Flat, new: Block, first: u32, last: u32) Allocator.Error!void {
        var with = new;
        with.readFrom = @intCast(f.blocks.items.len);
        try f.blocks.append(f.arena, with);
        try f.sources.append(f.arena, .{ .start = f.tree.lineStarts[first], .end = f.tree.lineEnds[last] });
    }

    fn oneRun(f: *Flat, text: []const u8) Allocator.Error![]const Run {
        if (text.len == 0) return &.{};
        const one = try f.arena.alloc(Run, 1);
        one[0] = .{ .text = text };
        return one;
    }

    fn block(f: *Flat, id: u32, list_depth: u32, quote_depth: u32) inlines.Error!void {
        const node = f.tree.node(id);
        const at: Block = .{ .kind = .paragraph, .listDepth = list_depth, .quoteDepth = quote_depth };
        switch (node.kind) {
            .paragraph => {
                const lines = node.lines.items;
                const headed = lines.len >= 2 and tables.looksLikeDelimiter(lines[1].text);
                if (headed and try f.table(node, at)) return;
                var with = at;
                with.runs = try f.runs(try f.paragraph(node, headed));
                try f.add(with, node.firstLine, node.lastLine);
            },
            .heading => {
                var with = at;
                with.kind = .heading;
                with.level = node.level;
                const text = if (node.setext) try f.paragraph(node, false) else atxText(node.lines.items[0].text);
                with.runs = try f.runs(text);
                try f.add(with, node.firstLine, node.lastLine);
            },
            .rule => {
                var with = at;
                with.kind = .rule;
                try f.add(with, node.firstLine, node.lastLine);
            },
            .fencedCode, .indentedCode => {
                var with = at;
                with.kind = .codeBlock;
                if (node.kind == .fencedCode) {
                    const info = try inlines.unescape(f.arena, node.info);
                    with.language = info[0 .. std.mem.findAny(u8, info, " \t") orelse info.len];
                }
                var code: std.ArrayList(u8) = .empty;
                for (node.lines.items, 0..) |line, i| {
                    if (i > 0) try code.append(f.arena, '\n');
                    try code.appendSlice(f.arena, line.text);
                }
                if (std.mem.findScalar(u8, code.items, 0) != null) return error.Opaque;
                with.runs = try f.oneRun(code.items);
                try f.add(with, node.firstLine, node.lastLine);
            },
            .quote => {
                if (list_depth > 0 or node.children.items.len == 0) return error.Opaque;
                for (node.children.items) |child| try f.block(child, list_depth, quote_depth + 1);
            },
            .list => for (node.children.items, 0..) |child, i| {
                try f.item(child, .{ .list = id, .at = i }, list_depth + 1, quote_depth);
            },
            .html => return error.Opaque,
            .document, .item => unreachable,
        }
    }

    fn item(f: *Flat, id: u32, in_list: InList, list_depth: u32, quote_depth: u32) inlines.Error!void {
        const node = f.tree.node(id);
        const list = f.tree.node(in_list.list).list;
        var at: Block = .{
            .kind = .listItem,
            .listDepth = list_depth,
            .quoteDepth = quote_depth,
            .marker = if (list.ordered) .number else .bullet,
            .number = if (list.ordered) list.start +| @as(u32, @intCast(in_list.at)) else 0,
        };
        const children = node.children.items;
        if (children.len == 0) return f.add(at, node.firstLine, node.firstLine);
        const first = f.tree.node(children[0]);
        if (first.kind != .paragraph) return error.Opaque;
        var text = try f.paragraph(first, false);
        if (try task(text)) |done| {
            if (list.ordered) return error.Opaque;
            at.marker = if (done) .taskDone else .task;
            text = std.mem.trimStart(u8, text[3..], " \t");
        }
        at.runs = try f.runs(text);
        try f.add(at, node.firstLine, first.lastLine);
        for (children[1..]) |child| try f.block(child, list_depth, quote_depth);
    }

    /// The cells of the table a paragraph is, after `at`'s depths; false where its first line has
    /// not as many cells as the delimiter row under it, which makes it no table.
    fn table(f: *Flat, node: *const blocks.Node, at: Block) inlines.Error!bool {
        const lines = node.lines.items;
        for (lines) |line| if (line.lazy) return error.Opaque;
        const aligns = try tables.delimiter(f.arena, lines[1].text) orelse return error.Opaque;
        const head = try tables.cells(f.arena, lines[0].text) orelse return false;
        if (head.len != aligns.len) return false;
        for (lines[2..]) |line| if (tables.unsureRow(line.text)) return error.Opaque;
        const start: u32 = @intCast(f.blocks.items.len);
        const source: Source = .{ .start = f.tree.lineStarts[node.firstLine], .end = f.tree.lineEnds[node.lastLine] };
        for (lines, 0..) |line, place| {
            if (place == 1) continue;
            const row = if (place == 0) head else try tables.cells(f.arena, line.text) orelse return error.Opaque;
            for (aligns, 0..) |alignment, column| {
                // A row with fewer cells has empty ones; what it has more is left out.
                const cell = if (column < row.len) row[column] else "";
                var with = at;
                with.kind = .tableCell;
                with.row = @intCast(place -| 1);
                with.column = @intCast(column);
                with.columnAlign = alignment;
                with.readFrom = start;
                with.runs = try f.runs(try tables.cellInline(f.arena, cell));
                try f.blocks.append(f.arena, with);
                try f.sources.append(f.arena, source);
            }
        }
        return true;
    }

    /// A paragraph's text: its lines without the spaces that start them, joined by line feeds,
    /// and without the spaces that end the last. A definition of a link is opaque, and so is a
    /// line that looks like a table's delimiter row, unless `headed` says the second is one under
    /// a line of other cells.
    fn paragraph(f: *Flat, node: *const blocks.Node, headed: bool) inlines.Error![]const u8 {
        if (mayDefine(node.lines.items)) return error.Opaque;
        var text: std.ArrayList(u8) = .empty;
        for (node.lines.items, 0..) |line, i| {
            if (i > 0) {
                if (!(headed and i == 1) and tables.looksLikeDelimiter(line.text)) return error.Opaque;
                try text.append(f.arena, '\n');
            }
            try text.appendSlice(f.arena, std.mem.trimStart(u8, line.text, " \t"));
        }
        return std.mem.trimEnd(u8, text.items, " \t");
    }

    fn runs(f: *Flat, text: []const u8) inlines.Error![]const Run {
        return inlines.runs(f.arena, text, f.definitions);
    }
};

/// An ATX heading's text, without its closing `#`s.
fn atxText(line: []const u8) []const u8 {
    const text = std.mem.trim(u8, line, " \t");
    const closing = std.mem.trimEnd(u8, text, "#");
    if (closing.len == 0) return "";
    if (closing[closing.len - 1] == ' ' or closing[closing.len - 1] == '\t') return std.mem.trimEnd(u8, closing, " \t");
    return text;
}

/// Whether a paragraph's text starts with a task's marker, and whether it is done.
fn task(text: []const u8) error{Opaque}!?bool {
    if (text.len < 3 or text[0] != '[' or text[2] != ']') return null;
    const done = switch (text[1]) {
        ' ' => false,
        'x', 'X' => true,
        // Which spaces GitHub takes within the brackets is not sure.
        '\t' => return error.Opaque,
        else => return null,
    };
    // Nor is a marker with no text after it on its line.
    if (text.len == 3 or text[3] == '\n') return error.Opaque;
    if (text[3] != ' ' and text[3] != '\t') return null;
    return done;
}

test {
    _ = @import("read_test.zig");
    _ = @import("write_test.zig");
    _ = @import("tables.zig");
}
