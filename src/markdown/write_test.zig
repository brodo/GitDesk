//! The writing of a document as Markdown: a text read and written unchanged is the same bytes,
//! a block edited changes its own bytes alone, a block written anew reads back as it is, and so
//! do documents made at random within what the editor knows. `read_test.zig` runs
//! `expectRoundTrip` on each text it reads.

const std = @import("std");
const Allocator = std.mem.Allocator;
const markdown = @import("markdown.zig");
const writing = @import("write.zig");
const types = @import("gitdesk_machine").types;
const Block = types.Block;
const Run = types.Run;

const gpa = std.testing.allocator;

/// Checks that `text` read and written unchanged is `text`, each block written as its source and
/// joined as read; that each block written anew where it stands reads back as it is written, the
/// others as they were read; and that a block edited changes the text within its source alone.
pub fn expectRoundTrip(text: []const u8) !void {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const read = try markdown.readWithSources(arena, text);
    const blocks = read.document.blocks;
    const as_read: writing.AsRead = .{ .text = text, .blocks = blocks, .sources = read.sources };
    const states = try arena.alloc(writing.State, blocks.len);
    @memset(states, .source);
    const unchanged = try writing.attempt(arena, as_read, blocks, states);
    try expectNamed(text, text, unchanged.written.text);
    try expectNamed(text, text, try markdown.write(arena, read.document, text));

    for (blocks, 0..) |block, i| {
        if (block.kind == .@"opaque") continue;
        // Written anew where it stands, as a block the person made.
        const anew = try arena.dupe(Block, blocks);
        anew[i].readFrom = null;
        _ = try expectReadsBack(arena, text, anew, i);
        // Edited: a word added at its end.
        if (block.kind == .rule) continue;
        const edited = try arena.dupe(Block, blocks);
        edited[i].runs = try std.mem.concat(arena, Run, &.{ block.runs, &.{.{ .text = "x" }} });
        const out = try expectReadsBack(arena, text, edited, i);
        // An empty item given text holds what is indented after it, which is written anew.
        if (block.kind == .listItem and block.runs.len == 0) continue;
        const source = read.sources[i];
        const named = try std.fmt.allocPrint(arena, "edit of block {d} of: {s}\nwritten: {s}", .{ i, text, out });
        try expectNamed(named, text[0..source.start], out[0..@min(source.start, out.len)]);
        try expectNamed(named, text[source.end..], out[out.len - @min(text.len - source.end, out.len) ..]);
    }
}

/// Writes `blocks` over `text` and checks that they read back, block `changed` as the writer
/// writes it; gives what it wrote.
fn expectReadsBack(arena: Allocator, text: []const u8, blocks: []const Block, changed: usize) ![]const u8 {
    const out = try markdown.write(arena, .{ .blocks = blocks }, text);
    const back = try markdown.read(arena, out);
    const named = try std.fmt.allocPrint(arena, "written: {s}\nfrom: {s}", .{ out, text });
    var expected = try arena.dupe(Block, blocks);
    // A table's cells are written anew with the one changed.
    const unit = writing.unitOf(blocks, changed);
    for (unit.start..unit.end) |at| expected[at] = try intended(arena, blocks[at]);
    try expectBlocks(arena, named, expected, back.blocks);
    return out;
}

/// A block as the writer writes it anew: spaces at the edges of emphasis outside it.
fn intended(arena: Allocator, block: Block) !Block {
    var out = block;
    switch (block.kind) {
        .paragraph, .listItem => out.runs = (try writing.writeInline(arena, block.runs, .text)).runs,
        .heading => out.runs = (try writing.writeInline(arena, block.runs, .heading)).runs,
        .tableCell => out.runs = (try writing.writeInline(arena, block.runs, .cell)).runs,
        else => {},
    }
    return out;
}

fn expectBlocks(arena: Allocator, named: []const u8, expected: []const Block, got: []const Block) !void {
    var want: std.ArrayList(Block) = .empty;
    for (expected) |block| if (!writing.isEmpty(block)) try want.append(arena, block);
    var ok = want.items.len == got.len;
    if (ok) for (want.items, got) |a, b| {
        ok = ok and try writing.same(arena, a, b);
    };
    if (!ok) try expectNamed(named, try render(arena, want.items), try render(arena, got));
}

fn expectNamed(named: []const u8, expected: []const u8, got: []const u8) !void {
    if (std.mem.eql(u8, expected, got)) return;
    // The name before each, so that a difference names its case.
    const want = try std.mem.concat(gpa, u8, &.{ named, "\n", expected });
    defer gpa.free(want);
    const have = try std.mem.concat(gpa, u8, &.{ named, "\n", got });
    defer gpa.free(have);
    try std.testing.expectEqualStrings(want, have);
}

/// A document as a line a block.
fn render(arena: Allocator, blocks: []const Block) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (blocks) |block| {
        try out.print(arena, "q{d} l{d} {t}", .{ block.quoteDepth, block.listDepth, block.kind });
        if (block.kind == .heading) try out.print(arena, "{d}", .{block.level});
        if (block.kind == .listItem) try out.print(arena, " {t}{d}", .{ block.marker, block.number });
        if (block.kind == .codeBlock) try out.print(arena, "({s})", .{block.language});
        if (block.kind == .tableCell) {
            try out.print(arena, "{d},{d} {t}", .{ block.row, block.column, block.columnAlign });
        }
        try out.appendSlice(arena, ":");
        for (block.runs) |run| {
            try out.print(arena, " [{s}{s}{s}{s}{s}]{s}", .{
                if (run.bold) "b" else "",
                if (run.italic) "i" else "",
                if (run.strike) "s" else "",
                if (run.code) "c" else "",
                run.link,
                run.text,
            });
        }
        try out.append(arena, '\n');
    }
    return out.items;
}

/// An arena for a test's blocks, and what it reads and writes in it.
const Fixture = struct {
    arena_state: std.heap.ArenaAllocator,

    fn init() Fixture {
        return .{ .arena_state = .init(gpa) };
    }

    fn deinit(f: *Fixture) void {
        f.arena_state.deinit();
    }

    fn arena(f: *Fixture) Allocator {
        return f.arena_state.allocator();
    }

    /// The blocks of `text`, to change.
    fn read(f: *Fixture, text: []const u8) ![]Block {
        return f.arena().dupe(Block, (try markdown.read(f.arena(), text)).blocks);
    }

    fn runs(f: *Fixture, list: []const Run) ![]const Run {
        return f.arena().dupe(Run, list);
    }

    fn plain(f: *Fixture, words: []const u8) ![]const Run {
        return f.runs(&.{.{ .text = words }});
    }

    /// Writes `blocks` over `as_read`, checks the text, and that it reads back as `blocks`.
    fn expect(f: *Fixture, blocks: []const Block, as_read: []const u8, expected: []const u8) !void {
        const out = try markdown.write(f.arena(), .{ .blocks = blocks }, as_read);
        try std.testing.expectEqualStrings(expected, out);
        try expectBlocks(f.arena(), out, blocks, (try markdown.read(f.arena(), out)).blocks);
    }
};

test "a text read and written unchanged is its bytes" {
    for ([_][]const u8{
        "",
        "\n\n  \n",
        "a",
        "a\n",
        "  \n\nSome _a_ text  \nand __more__\n\n\n\n* one\n+ two\n\n\n- three\n\n",
        "Title\n=====\n\nSub\n---\n\n#  spaced  #\n",
        "a\r\nb\r\n\r\n- c\r\n- d\r\n\r\n> e\r\n>\r\n> f\r\n",
        "1) a\n2) b\n\n   c\n\n10. d\n",
        "> - a\n>   - b\n>\n>     c\n> 1. d\n",
        "~~~ zig\ncode\n~~~\n\n    indented\n\n***\n___\n",
        "| a | b |\n|---|---|\n\n<div>\nhtml\n</div>\n\n[r]: /u\n\ntext [r]\n",
        "a\\\nb  \nc\n",
        "- [ ] task\n- [X] done\n",
        "-\ta\n-\t\tb\n\n  >\tc\n",
    }) |text| try expectRoundTrip(text);
}

test "an edit of one block changes its bytes alone, in the editor's spelling" {
    var f: Fixture = .init();
    defer f.deinit();
    const text = "Some _a_ text\n\n* one\n* __two__\n*   three\n\n\nend\n";
    var blocks = try f.read(text);
    blocks[2].runs = try f.runs(&.{ .{ .text = "two", .italic = true }, .{ .text = " more" } });
    try f.expect(blocks, text, "Some _a_ text\n\n* one\n* *two* more\n*   three\n\n\nend\n");

    const crlf = "a\r\n\r\n> b\r\n> c\r\n";
    blocks = try f.read(crlf);
    blocks[1].runs = try f.runs(&.{.{ .text = "b\nc!" }});
    try f.expect(blocks, crlf, "a\r\n\r\n> b\\\r\n> c!\r\n");
}

test "a block deleted, inserted or moved leaves the others as they were" {
    var f: Fixture = .init();
    defer f.deinit();
    var blocks = try f.read("a\n\n_b_\n\n\nc\n");
    try f.expect(&.{ blocks[0], blocks[2] }, "a\n\n_b_\n\n\nc\n", "a\n\nc\n");
    try f.expect(&.{ blocks[2], blocks[0], blocks[1] }, "a\n\n_b_\n\n\nc\n", "c\n\na\n\n_b_\n");
    const new: Block = .{ .kind = .paragraph, .runs = try f.plain("new") };
    try f.expect(&.{ blocks[0], new, blocks[1], blocks[2] }, "a\n\n_b_\n\n\nc\n", "a\n\nnew\n\n_b_\n\n\nc\n");

    blocks = try f.read("* a\n* b\n* c");
    try f.expect(&.{ blocks[0], blocks[2] }, "* a\n* b\n* c", "* a\n* c");
    const item: Block = .{ .kind = .listItem, .listDepth = 1, .runs = try f.plain("new") };
    try f.expect(&.{ blocks[0], item, blocks[1], blocks[2] }, "* a\n* b\n* c", "* a\n* new\n* b\n* c");

    // The items after one inserted are numbered on, and written anew.
    blocks = try f.read("1) a\n2) b\n");
    blocks[1].number = 3;
    var second = item;
    second.marker = .number;
    second.number = 2;
    try f.expect(&.{ blocks[0], second, blocks[1] }, "1) a\n2) b\n", "1) a\n2) new\n3) b\n");

    blocks = try f.read("> a\n>\n> b\n");
    const quoted: Block = .{ .kind = .paragraph, .quoteDepth = 1, .runs = try f.plain("new") };
    try f.expect(&.{ blocks[0], quoted, blocks[1] }, "> a\n>\n> b\n", "> a\n>\n> new\n>\n> b\n");
}

test "a block as read in a list whose column moves is written anew" {
    var f: Fixture = .init();
    defer f.deinit();
    const text = "9. a\n   - b\n";
    const blocks = try f.read(text);
    var a = blocks[0];
    a.number = 10;
    const first: Block = .{
        .kind = .listItem,
        .listDepth = 1,
        .marker = .number,
        .number = 9,
        .runs = try f.plain("x"),
    };
    try f.expect(&.{ first, a, blocks[1] }, text, "9. x\n10. a\n    - b\n");
}

test "a block as read that would take in the block after it is written anew" {
    var f: Fixture = .init();
    defer f.deinit();
    const new: Block = .{ .kind = .paragraph, .runs = try f.plain("new") };
    var blocks = try f.read("```\ncode");
    try f.expect(&.{ blocks[0], new }, "```\ncode", "```\ncode\n```\n\nnew");
    // A paragraph indented as read would be within a list put before it.
    blocks = try f.read("  text\n");
    const item: Block = .{ .kind = .listItem, .listDepth = 1, .runs = try f.plain("item") };
    try f.expect(&.{ item, blocks[0] }, "  text\n", "- item\n\ntext\n");
}

test "an opaque block is written as its text" {
    var f: Fixture = .init();
    defer f.deinit();
    const text = "a\n\n<p>\nx\n</p>\n";
    var blocks = try f.read(text);
    blocks[1].runs = try f.plain("<p>\nz\n</p>");
    try f.expect(blocks, text, "a\n\n<p>\nz\n</p>\n");
    const html: Block = .{ .kind = .@"opaque", .runs = try f.plain("<div>\nhi\n</div>") };
    try f.expect(&.{ blocks[0], html }, text, "a\n\n<div>\nhi\n</div>\n");
}

test "a table nobody changed is written as read, one with a cell changed anew whole" {
    var f: Fixture = .init();
    defer f.deinit();
    const text = "a\n\n|  Name | Count  |\n|:------|------:|\n| x\\|y |   **2** |\n| z<br>w |\n\nb\n";
    var blocks = try f.read(text);
    try std.testing.expectEqual(8, blocks.len);
    try f.expect(blocks, text, text);
    blocks[3].runs = try f.plain("x|y!");
    try f.expect(blocks, text, "a\n\n| Name | Count |\n| :--- | ---: |\n| x\\|y! | **2** |\n| z<br>w |  |\n\nb\n");
    blocks = try f.read(text);
    for (blocks[1..7]) |*cell| cell.columnAlign = .center;
    try f.expect(blocks, text, "a\n\n| Name | Count |\n| :---: | :---: |\n| x\\|y | **2** |\n| z<br>w |  |\n\nb\n");

    // In a quote and in a list, as a paragraph is.
    const nested = "> | a |\n> | - |\n\n- b\n\n  | c |\n  | - |\n";
    blocks = try f.read(nested);
    try f.expect(blocks, nested, nested);
    blocks[0].runs = try f.plain("A");
    blocks[2].runs = try f.plain("C");
    try f.expect(blocks, nested, "> | A |\n> | --- |\n\n- b\n\n  | C |\n  | --- |\n");
}

test "cells that make no rectangle are placed by their rows and columns" {
    var f: Fixture = .init();
    defer f.deinit();
    const cell = struct {
        fn of(row: u32, column: u32, runs: []const Run) Block {
            return .{ .kind = .tableCell, .row = row, .column = column, .runs = runs };
        }
    }.of;
    const a = try f.plain("a");
    const b = try f.plain("b");
    // A row and a column no cell names are left out, a place no cell names is an empty cell, and
    // the header's row is there where no cell is in it.
    const out = try markdown.write(f.arena(), .{ .blocks = &.{ cell(0, 0, a), cell(3, 5, b) } }, "");
    try std.testing.expectEqualStrings("| a |  |\n| --- | --- |\n|  | b |", out);
    const headless = try markdown.write(f.arena(), .{ .blocks = &.{ cell(2, 0, a), cell(2, 1, b) } }, "");
    try std.testing.expectEqualStrings("|  |  |\n| --- | --- |\n| a | b |", headless);
    // A cell at a place another took joins its text after a line break; one in the header's first
    // place starts another table.
    const same_place = [_]Block{ cell(0, 0, a), cell(1, 0, a), cell(1, 0, &.{}), cell(1, 0, b), cell(0, 0, b) };
    const twice = try markdown.write(f.arena(), .{ .blocks = &same_place }, "");
    try std.testing.expectEqualStrings("| a |\n| --- |\n| a<br>b |\n\n| b |\n| --- |", twice);
    // A table with no cells left is written as nothing.
    const blocks = try f.read("x\n\n| a |\n| - |\n\ny\n");
    try f.expect(&.{ blocks[0], blocks[2] }, "x\n\n| a |\n| - |\n\ny\n", "x\n\ny\n");
}

test "every kind of block written anew reads back as it is" {
    var f: Fixture = .init();
    defer f.deinit();
    const blocks = [_]Block{
        .{ .kind = .heading, .level = 2, .runs = try f.runs(&.{
            .{ .text = "Title " },
            .{ .text = "it", .italic = true },
        }) },
        .{ .kind = .paragraph, .runs = try f.runs(&.{
            .{ .text = "Some " },
            .{ .text = "bold", .bold = true },
            .{ .text = " and " },
            .{ .text = "both", .bold = true, .italic = true },
            .{ .text = ", " },
            .{ .text = "gone", .strike = true },
            .{ .text = ", " },
            .{ .text = "a`b", .code = true },
            .{ .text = ", " },
            .{ .text = "a link", .link = "https://x.example/a b" },
            .{ .text = " and " },
            .{ .text = "https://y.example", .link = "https://y.example" },
            .{ .text = "\nnext line" },
        }) },
        .{ .kind = .listItem, .listDepth = 1, .runs = try f.plain("one") },
        .{ .kind = .listItem, .listDepth = 2, .marker = .task, .runs = try f.plain("task") },
        .{ .kind = .listItem, .listDepth = 2, .marker = .taskDone, .runs = try f.plain("done") },
        .{ .kind = .paragraph, .listDepth = 1, .runs = try f.plain("more of one") },
        .{ .kind = .listItem, .listDepth = 1, .runs = try f.plain("two") },
        .{ .kind = .listItem, .listDepth = 1, .marker = .number, .number = 1, .runs = try f.plain("first") },
        .{ .kind = .listItem, .listDepth = 1, .marker = .number, .number = 2, .runs = try f.plain("second") },
        .{ .kind = .codeBlock, .listDepth = 1, .language = "zig", .runs = try f.plain("const a = 1;\n\n```") },
        .{ .kind = .listItem, .listDepth = 1 },
        .{ .kind = .paragraph, .quoteDepth = 1, .runs = try f.plain("quoted") },
        .{ .kind = .listItem, .quoteDepth = 1, .listDepth = 1, .runs = try f.plain("in a quote") },
        .{ .kind = .paragraph, .quoteDepth = 2, .runs = try f.plain("deeper") },
        .{ .kind = .rule },
        .{ .kind = .codeBlock },
        .{ .kind = .heading, .level = 6 },
    };
    try f.expect(&blocks, "",
        \\## Title *it*
        \\
        \\Some **bold** and ***both***, ~~gone~~, ``a`b``, [a link](<https://x.example/a b>) and <https://y.example>\
        \\next line
        \\
        \\- one
        \\  - [ ] task
        \\  - [x] done
        \\
        \\  more of one
        \\- two
        \\1. first
        \\2. second
        \\
        \\   ````zig
        \\   const a = 1;
        \\
        \\   ```
        \\   ````
        \\-
        \\
        \\> quoted
        \\>
        \\> - in a quote
        \\>
        \\> > deeper
        \\
        \\---
        \\
        \\```
        \\```
        \\
        \\######
    );
}

test "what would read as markup is escaped" {
    var f: Fixture = .init();
    defer f.deinit();
    const cases = [_]struct { []const u8, []const u8 }{
        .{ "*a* _b_ ~~c~~ `d`", "\\*a\\* \\_b\\_ \\~\\~c\\~\\~ \\`d\\`" },
        .{ "snake_case and _x", "snake_case and \\_x" },
        .{ "# not a heading", "\\# not a heading" },
        .{ "1. not a list", "1\\. not a list" },
        .{ "2024) a year", "2024\\) a year" },
        .{ "- not an item", "\\- not an item" },
        .{ "+ nor this", "\\+ nor this" },
        .{ "> not a quote", "\\> not a quote" },
        .{ "a\n> b\n# c\n- d\n===\n---", "a\\\n\\> b\\\n\\# c\\\n\\- d\\\n\\===\\\n\\---" },
        .{ "[not a link](/u) ![nor](/i)", "\\[not a link\\](/u) !\\[nor\\](/i)" },
        .{ "<div> a < b", "\\<div> a \\< b" },
        .{ "back\\slash", "back\\\\slash" },
        .{ "a | b\n--|--", "a | b\\\n\\--|--" },
        .{ "&amp; &#42; & a", "\\&amp; \\&#42; & a" },
        .{ "https://a.example www.b.example", "https\\://a.example www\\.b.example" },
        .{ "me@host.example", "me\\@host.example" },
        .{ "  lead and trail  ", "&#32; lead and trail &#32;" },
        .{ "\ta\n  b", "&#9;a\\\n&#32; b" },
        .{ "\nx\n", "&#10;x&#10;" },
        .{ "#5 :a", "\\#5 :a" },
    };
    for (cases) |case| {
        const text, const written = case;
        const blocks = [_]Block{.{ .kind = .paragraph, .runs = try f.plain(text) }};
        try f.expect(&blocks, "", written);
    }
    const heading = [_]Block{.{ .kind = .heading, .level = 1, .runs = try f.plain("C# a\nb ##") }};
    try f.expect(&heading, "", "# C# a&#10;b \\#\\#");
    const task = [_]Block{.{ .kind = .listItem, .listDepth = 1, .runs = try f.plain("[ ] not a task") }};
    try f.expect(&task, "", "- \\[ \\] not a task");
    const code = [_]Block{.{ .kind = .paragraph, .runs = try f.runs(&.{
        .{ .text = "`a`", .code = true },
        .{ .text = " " },
        .{ .text = " b ", .code = true },
        .{ .text = " " },
        .{ .text = "   ", .code = true },
    }) }};
    try f.expect(&code, "", "`` `a` `` `  b  ` `   `");
}

test "a path as plain text is escaped, as a code span written byte for byte" {
    var f: Fixture = .init();
    defer f.deinit();
    const path = "docs/my notes/_draft_*v2*.md";
    const plain = [_]Block{.{ .kind = .paragraph, .runs = try f.plain(path) }};
    try f.expect(&plain, "", "docs/my notes/\\_draft\\_\\*v2\\*.md");
    const code = [_]Block{.{ .kind = .paragraph, .runs = try f.runs(&.{
        .{ .text = "See " },
        .{ .text = path, .code = true },
    }) }};
    try f.expect(&code, "", "See `docs/my notes/_draft_*v2*.md`");
}

test "a space at an edge of emphasis is written outside it" {
    var f: Fixture = .init();
    defer f.deinit();
    const blocks = [_]Block{.{ .kind = .paragraph, .runs = try f.runs(&.{
        .{ .text = "a" },
        .{ .text = " bold ", .bold = true },
        .{ .text = "b" },
        .{ .text = " ", .italic = true },
        .{ .text = "c" },
    }) }};
    const out = try markdown.write(f.arena(), .{ .blocks = &blocks }, "");
    try std.testing.expectEqualStrings("a **bold** b c", out);
    const back = try markdown.read(f.arena(), out);
    try expectBlocks(f.arena(), out, &.{.{ .kind = .paragraph, .runs = try f.runs(&.{
        .{ .text = "a " },
        .{ .text = "bold", .bold = true },
        .{ .text = " b c" },
    }) }}, back.blocks);
}

test "a delimiter that would neither open nor close has a reference beside it" {
    var f: Fixture = .init();
    defer f.deinit();
    const cases = [_]struct { []const Run, []const u8 }{
        .{ &.{ .{ .text = "a" }, .{ .text = "(b)", .bold = true }, .{ .text = "c" } }, "&#97;**(b)**&#99;" },
        .{ &.{ .{ .text = "x" }, .{ .text = "y", .italic = true }, .{ .text = "z" } }, "x*y*z" },
        .{ &.{.{ .text = "\u{0E01}", .italic = true }}, "*&#3585;*" },
        .{ &.{ .{ .text = "a", .italic = true }, .{ .text = "b", .bold = true } }, "*a***b**" },
        .{ &.{ .{ .text = "a", .bold = true, .italic = true }, .{ .text = "b", .bold = true } }, "***a*b**" },
    };
    for (cases) |case| {
        const runs, const written = case;
        const blocks = [_]Block{.{ .kind = .paragraph, .runs = try f.runs(runs) }};
        try f.expect(&blocks, "", written);
    }
}

/// A document at random within what the editor knows: blocks in lists and quotes as a text
/// nests them, with runs of text that holds what would read as markup, and no space at an edge
/// of emphasis.
fn randomDocument(arena: Allocator, random: std.Random) ![]Block {
    var out: std.ArrayList(Block) = .empty;
    var quote: u32 = 0;
    var depth: u32 = 0;
    // The marker and number of the item last at each depth.
    var numbers: [8]?u32 = @splat(null);
    const count = random.intRangeAtMost(usize, 1, 7);
    for (0..count) |_| {
        if (random.uintLessThan(u8, 4) == 0) {
            const next = random.uintLessThan(u32, 3);
            if (next != quote) depth = 0;
            quote = next;
        }
        var block: Block = .{ .kind = .paragraph, .quoteDepth = quote };
        switch (random.uintLessThan(u8, 7)) {
            0, 1 => {
                block.kind = .listItem;
                block.listDepth = random.intRangeAtMost(u32, 1, @min(depth + 1, 4));
                switch (random.uintLessThan(u8, 4)) {
                    0 => block.marker = .bullet,
                    1 => block.marker = .task,
                    2 => block.marker = .taskDone,
                    else => {
                        block.marker = .number;
                        const sibling = if (block.listDepth <= depth) numbers[block.listDepth] else null;
                        const follows = sibling != null and random.boolean();
                        block.number = if (follows) sibling.? + 1 else random.uintLessThan(u32, 12);
                    },
                }
                numbers[block.listDepth] = if (block.marker == .number) block.number else null;
                for (numbers[block.listDepth + 1 ..]) |*n| n.* = null;
                depth = block.listDepth;
                // An empty item holds no block after it.
                block.runs = try randomRuns(arena, random, true);
                if (block.runs.len == 0) block.runs = try arena.dupe(Run, &.{.{ .text = "a" }});
            },
            2 => {
                block.kind = .heading;
                block.level = random.intRangeAtMost(u32, 1, 6);
                block.listDepth = random.uintAtMost(u32, depth);
                block.runs = try randomRuns(arena, random, false);
            },
            3 => {
                block.kind = .codeBlock;
                block.listDepth = random.uintAtMost(u32, depth);
                const languages = [_][]const u8{ "", "zig", "a`b", "c++", "&amp;" };
                block.language = languages[random.uintLessThan(usize, languages.len)];
                const lines = [_][]const u8{ "x", "", "```", "~~~~", "  y", "\tz", "> q" };
                var code: std.ArrayList(u8) = .empty;
                for (0..random.uintLessThan(usize, 4)) |i| {
                    if (i > 0) try code.append(arena, '\n');
                    try code.appendSlice(arena, lines[random.uintLessThan(usize, lines.len)]);
                }
                if (code.items.len > 0) block.runs = try arena.dupe(Run, &.{.{ .text = code.items }});
            },
            4 => {
                block.kind = .rule;
                block.listDepth = random.uintAtMost(u32, depth);
            },
            5 => {
                // A table, as deep as a paragraph: its cells but the last, which is `block`.
                block.kind = .tableCell;
                block.listDepth = random.uintAtMost(u32, depth);
                const rows = random.intRangeAtMost(u32, 1, 3);
                const columns = random.intRangeAtMost(u32, 1, 3);
                var aligns: [3]types.ColumnAlign = undefined;
                for (&aligns) |*alignment| alignment.* = random.enumValue(types.ColumnAlign);
                for (0..rows) |row| for (0..columns) |column| {
                    block.row = @intCast(row);
                    block.column = @intCast(column);
                    block.columnAlign = aligns[column];
                    block.runs = try randomRuns(arena, random, true);
                    if (row + 1 < rows or column + 1 < columns) try out.append(arena, block);
                };
            },
            else => {
                block.listDepth = random.uintAtMost(u32, depth);
                block.runs = try randomRuns(arena, random, true);
            },
        }
        if (block.kind != .listItem) {
            depth = block.listDepth;
            for (numbers[depth + 1 ..]) |*n| n.* = null;
        }
        try out.append(arena, block);
    }
    return out.items;
}

fn randomRuns(arena: Allocator, random: std.Random, breaks: bool) ![]const Run {
    const words = [_][]const u8{ "a", "word", " ", "*", "_", "a_b", "#", "1.", "-", "`", "``", "[", "]", "<" } ++
        [_][]const u8{ ">", "&amp;", "\\", "!", "~", "~~", "@", "é", ":", "|", "=", "(", ")", "x", "+", "  " } ++
        [_][]const u8{ "www.", "http", "://x.y", "\t", "&#1;", "\u{0E01}", "😀", "\n", "https://x.example" } ++
        [_][]const u8{ "<br>", "\\|", "&#10;" };
    const links = [_][]const u8{ "u", "https://x.example", "a b", "(p)", "\\q", "&amp;" };
    var runs: std.ArrayList(Run) = .empty;
    for (0..random.intRangeAtMost(usize, 1, 5)) |_| {
        var text: std.ArrayList(u8) = .empty;
        for (0..random.intRangeAtMost(usize, 1, 4)) |_| {
            const word = words[random.uintLessThan(usize, words.len)];
            if (!breaks and std.mem.eql(u8, word, "\n")) continue;
            try text.appendSlice(arena, word);
        }
        var run: Run = .{ .text = text.items };
        switch (random.uintLessThan(u8, 8)) {
            0 => run.bold = true,
            1 => run.italic = true,
            2 => run.strike = true,
            3 => {
                run.bold = true;
                run.italic = true;
            },
            4 => run.code = true,
            5 => run.link = links[random.uintLessThan(usize, links.len)],
            else => {},
        }
        if (run.code) {
            std.mem.replaceScalar(u8, @constCast(run.text), '\n', ' ');
        } else if (run.bold or run.italic or run.strike) {
            run.text = std.mem.trim(u8, run.text, " \t\n");
        }
        if (run.text.len > 0) try runs.append(arena, run);
    }
    return runs.items;
}

test "a document made at random reads back as it is written" {
    var prng: std.Random.DefaultPrng = .init(0x6d61726b646f776e);
    const random = prng.random();
    for (0..500) |_| {
        var arena_state: std.heap.ArenaAllocator = .init(gpa);
        defer arena_state.deinit();
        const arena = arena_state.allocator();
        const blocks = try randomDocument(arena, random);
        const out = try markdown.write(arena, .{ .blocks = blocks }, "");
        const back = try markdown.readWithSources(arena, out);
        try expectBlocks(arena, out, blocks, back.document.blocks);
        // And written over it, each block edited in turn, which changes its bytes alone.
        for (back.document.blocks, back.sources, 0..) |block, source, i| {
            if (block.kind == .rule or block.kind == .@"opaque") continue;
            const edited = try arena.dupe(Block, back.document.blocks);
            edited[i].runs = try std.mem.concat(arena, Run, &.{ block.runs, &.{.{ .text = "!" }} });
            const again = try expectReadsBack(arena, out, edited, i);
            const named = try std.fmt.allocPrint(arena, "edit of block {d} of: {s}\nwritten: {s}", .{ i, out, again });
            try expectNamed(named, out[0..source.start], again[0..@min(source.start, again.len)]);
            try expectNamed(named, out[source.end..], again[again.len - @min(out.len - source.end, again.len) ..]);
        }
    }
}

fn writeAndFree(allocator: Allocator, as_read: []const u8) !void {
    const read = try markdown.read(allocator, as_read);
    defer markdown.free(allocator, read);
    var blocks: [4]Block = undefined;
    @memcpy(blocks[0..3], read.blocks[0..3]);
    blocks[3] = .{ .kind = .listItem, .listDepth = 1, .runs = &.{.{ .text = "new *b*", .bold = true }} };
    std.mem.swap(Block, &blocks[0], &blocks[1]);
    const out = try markdown.write(allocator, .{ .blocks = &blocks }, as_read);
    allocator.free(out);
}

test "a writing that runs out of memory leaves nothing allocated" {
    try std.testing.checkAllAllocationFailures(gpa, writeAndFree, .{"# a *b*\n\n```zig\nc\n```\n\n- [x] d [e](f)\n"});
}
