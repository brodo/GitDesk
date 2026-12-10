//! Markdown read into a document of blocks and styled runs
//! (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md). It is pure: a text in, a
//! document out, with no executor. It reads what the editor of an issue's text knows as
//! CommonMark 0.31.2 and GitHub's extensions for tasks and for text struck through define it;
//! the rest is an opaque block, which holds its source.
//!
//! The tree of `blocks.zig` is flattened into a list of blocks, each deep in lists and in quotes.
//! What is opaque is a unit: a block of the text's top level, or an item of a list there, whole.
//! A unit is opaque where anything in it is: an HTML block, a paragraph whose inlines are not
//! known (`inlines.zig`), a table, a definition of a link, a list's item whose first block is
//! no paragraph, an ordered task, an empty quote, and a quote within a list.

const std = @import("std");
const Allocator = std.mem.Allocator;
const types = @import("gitdesk_machine").types;
const Document = types.Document;
const Block = types.Block;
const Run = types.Run;
const blocks = @import("blocks.zig");
const inlines = @import("inlines.zig");

/// The bytes of the text a block was read from: its lines whole, from the start of the first to
/// the end of the last, without its line ending. A list item's are from its marker's line.
pub const Source = struct { start: usize, end: usize };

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
                var with = at;
                with.runs = try f.runs(try f.paragraph(node));
                try f.add(with, node.firstLine, node.lastLine);
            },
            .heading => {
                var with = at;
                with.kind = .heading;
                with.level = node.level;
                const text = if (node.setext) try f.paragraph(node) else atxText(node.lines.items[0].text);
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
        var text = try f.paragraph(first);
        if (try task(text)) |done| {
            if (list.ordered) return error.Opaque;
            at.marker = if (done) .taskDone else .task;
            text = std.mem.trimStart(u8, text[3..], " \t");
        }
        at.runs = try f.runs(text);
        try f.add(at, node.firstLine, first.lastLine);
        for (children[1..]) |child| try f.block(child, list_depth, quote_depth);
    }

    /// A paragraph's text: its lines without the spaces that start them, joined by line feeds,
    /// and without the spaces that end the last. A table or a definition of a link is opaque.
    fn paragraph(f: *Flat, node: *const blocks.Node) inlines.Error![]const u8 {
        if (mayDefine(node.lines.items)) return error.Opaque;
        var text: std.ArrayList(u8) = .empty;
        for (node.lines.items, 0..) |line, i| {
            if (i > 0) {
                if (isTableDelimiter(line.text)) return error.Opaque;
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

/// Whether a line of a paragraph is the row under a table's head: pipes, colons, hyphens and
/// spaces, with a hyphen and a pipe or a colon.
fn isTableDelimiter(line: []const u8) bool {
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

test {
    _ = @import("read_test.zig");
}
