//! The reading of Markdown, on the examples of CommonMark 0.31.2's specification for what the
//! editor knows (https://spec.commonmark.org/0.31.2/), those of GitHub's for tasks, text struck
//! through and bare addresses (https://github.github.com/gfm/), and texts that are opaque.
//!
//! A document is compared as a line a block: how deep it is in quotes (`q1 `) and in lists
//! (`l1 `), its kind (`p`, `h1`…`h6`, `li-`, `li3.`, `li[ ]`, `li[x]`, `code`, `code(lang)`,
//! `hr`, `opaque`, and `td1,0` for a table's cell in row 1 and column 0, with `<`, `=` or `>`
//! after it for its column aligned left, centre or right), and its runs, each in tags for its
//! styles: `<a url>`, `<b>`, `<i>`, `<s>`, `<c>`.

const std = @import("std");
const markdown = @import("markdown.zig");
const write_test = @import("write_test.zig");
const Document = @import("gitdesk_machine").types.Document;

const gpa = std.testing.allocator;

fn render(document: Document) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    for (document.blocks) |block| {
        if (block.quoteDepth > 0) try out.print(gpa, "q{d} ", .{block.quoteDepth});
        if (block.listDepth > 0) try out.print(gpa, "l{d} ", .{block.listDepth});
        switch (block.kind) {
            .paragraph => try out.appendSlice(gpa, "p"),
            .heading => try out.print(gpa, "h{d}", .{block.level}),
            .listItem => switch (block.marker) {
                .bullet => try out.appendSlice(gpa, "li-"),
                .number => try out.print(gpa, "li{d}.", .{block.number}),
                .task => try out.appendSlice(gpa, "li[ ]"),
                .taskDone => try out.appendSlice(gpa, "li[x]"),
            },
            .codeBlock => if (block.language.len > 0) {
                try out.print(gpa, "code({s})", .{block.language});
            } else try out.appendSlice(gpa, "code"),
            .rule => try out.appendSlice(gpa, "hr"),
            .@"opaque" => try out.appendSlice(gpa, "opaque"),
            .tableCell => try out.print(gpa, "td{d},{d}{s}", .{ block.row, block.column, switch (block.columnAlign) {
                .none => "",
                .left => "<",
                .center => "=",
                .right => ">",
            } }),
        }
        if (block.runs.len > 0) try out.appendSlice(gpa, ": ");
        for (block.runs) |run| {
            if (run.link.len > 0) try out.print(gpa, "<a {s}>", .{run.link});
            if (run.bold) try out.appendSlice(gpa, "<b>");
            if (run.italic) try out.appendSlice(gpa, "<i>");
            if (run.strike) try out.appendSlice(gpa, "<s>");
            if (run.code) try out.appendSlice(gpa, "<c>");
            try out.appendSlice(gpa, run.text);
            if (run.code) try out.appendSlice(gpa, "</c>");
            if (run.strike) try out.appendSlice(gpa, "</s>");
            if (run.italic) try out.appendSlice(gpa, "</i>");
            if (run.bold) try out.appendSlice(gpa, "</b>");
            if (run.link.len > 0) try out.appendSlice(gpa, "</a>");
        }
        try out.append(gpa, '\n');
    }
    return out.toOwnedSlice(gpa);
}

const Case = struct { []const u8, []const u8 };

/// Reads each case's text and compares it with its blocks, a line each, after the text read, so
/// that a difference names the case; and checks that each block is read from its own place, and
/// that the sources of the blocks follow each other.
fn expectCases(cases: []const Case) !void {
    for (cases) |case| {
        const text, const expected = case;
        const read = try markdown.readWithSources(gpa, text);
        defer gpa.free(read.sources);
        defer markdown.free(gpa, read.document);
        const got = try render(read.document);
        defer gpa.free(got);
        const want_named = try std.mem.concat(gpa, u8, &.{ "read: ", text, "\n", expected });
        defer gpa.free(want_named);
        const got_named = try std.mem.concat(gpa, u8, &.{ "read: ", text, "\n", got });
        defer gpa.free(got_named);
        try std.testing.expectEqualStrings(want_named, got_named);
        try expectPlaces(read, text.len);
        try write_test.expectRoundTrip(text);
    }
}

/// Checks that each block is read from its own place, a table's cells from its first's, and that
/// the sources of the blocks follow each other, a table's cells sharing the table's.
fn expectPlaces(read: markdown.Read, len: usize) !void {
    var end: usize = 0;
    var table: u32 = 0;
    for (read.document.blocks, read.sources, 0..) |block, source, i| {
        const continues = block.kind == .tableCell and (block.row > 0 or block.column > 0);
        if (!continues) table = @intCast(i);
        try std.testing.expectEqual(@as(?u32, table), block.readFrom);
        if (continues) {
            try std.testing.expectEqual(read.sources[i - 1], source);
            continue;
        }
        try std.testing.expect(source.start >= end and source.end >= source.start and source.end <= len);
        end = source.end;
    }
}

fn expectSources(text: []const u8, expected: []const []const u8) !void {
    const read = try markdown.readWithSources(gpa, text);
    defer gpa.free(read.sources);
    defer markdown.free(gpa, read.document);
    try std.testing.expectEqual(expected.len, read.sources.len);
    for (expected, read.sources) |want, source| {
        try std.testing.expectEqualStrings(want, text[source.start..source.end]);
    }
}

test "tabs (2.2)" {
    try expectCases(&.{
        .{ "\tfoo\tbaz\t\tbim", "code: foo\tbaz\t\tbim\n" },
        .{ "  \tfoo\tbaz\t\tbim", "code: foo\tbaz\t\tbim\n" },
        .{ "    a\ta\n    ὐ\ta", "code: a\ta\nὐ\ta\n" },
        .{ "  - foo\n\n\tbar", "l1 li-: foo\nl1 p: bar\n" },
        .{ "- foo\n\n\t\tbar", "l1 li-: foo\nl1 code:   bar\n" },
        .{ ">\t\tfoo", "q1 code:   foo\n" },
        .{ "    foo\n\tbar", "code: foo\nbar\n" },
        .{ " - foo\n   - bar\n\t - baz", "l1 li-: foo\nl2 li-: bar\nl3 li-: baz\n" },
        .{ "#\tFoo", "h1: Foo\n" },
        .{ "*\t*\t*\t", "hr\n" },
    });
}

test "backslash escapes (2.4)" {
    try expectCases(&.{
        .{
            "\\!\\\"\\#\\$\\%\\&\\'\\(\\)\\*\\+\\,\\-\\.\\/\\:\\;\\<\\=\\>\\?\\@\\[\\\\\\]\\^\\_\\`\\{\\|\\}\\~",
            "p: !\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~\n",
        },
        .{ "\\\t\\A\\a\\ \\3\\φ\\«", "p: \\\t\\A\\a\\ \\3\\φ\\«\n" },
        .{
            "\\*not emphasized*\n\\<br/> not a tag\n\\[not a link](/foo)\n\\`not code`\n1\\. not a list\n" ++
                "\\* not a list\n\\# not a heading\n\\[foo]: /url \"not a reference\"\n\\&ouml; not a character entity",
            "p: *not emphasized* <br/> not a tag [not a link](/foo) `not code` 1. not a list * not a list " ++
                "# not a heading [foo]: /url \"not a reference\" &ouml; not a character entity\n",
        },
        .{ "\\\\*emphasis*", "p: \\<i>emphasis</i>\n" },
        .{ "foo\\\nbar", "p: foo\nbar\n" },
        .{ "`` \\[\\` ``", "p: <c>\\[\\`</c>\n" },
        .{ "    \\[\\]", "code: \\[\\]\n" },
        .{ "~~~\n\\[\\]\n~~~", "code: \\[\\]\n" },
        .{ "<https://example.com?find=\\*>", "p: <a https://example.com?find=\\*>https://example.com?find=\\*</a>\n" },
        .{ "[foo](/bar\\* \"ti\\*tle\")", "opaque: [foo](/bar\\* \"ti\\*tle\")\n" },
        .{ "``` foo\\+bar\nfoo\n```", "code(foo+bar): foo\n" },
    });
}

test "entity and numeric character references (2.5)" {
    try expectCases(&.{
        .{ "&nbsp; &amp; &copy;", "p: \u{A0} & ©\n" },
        .{ "&#35; &#1234; &#992; &#0;", "p: # Ӓ Ϡ \u{FFFD}\n" },
        .{ "&#X22; &#XD06; &#xcab;", "p: \" ആ ಫ\n" },
        .{ "&nbsp &x; &#; &#x;", "p: &nbsp &x; &#; &#x;\n" },
        .{ "&copy", "p: &copy\n" },
        .{ "`f&ouml;&ouml;`", "p: <c>f&ouml;&ouml;</c>\n" },
        .{ "    f&ouml;f&ouml;", "code: f&ouml;f&ouml;\n" },
        .{ "&#42;foo&#42;\n*foo*", "p: *foo* <i>foo</i>\n" },
        .{ "&#42; foo\n\n* foo", "p: * foo\nl1 li-: foo\n" },
        .{ "foo&#10;&#10;bar", "p: foo\n\nbar\n" },
        .{ "&#9;foo", "p: \tfoo\n" },
        .{ "[a](url &quot;tit&quot;)", "p: [a](url \"tit\")\n" },
        .{ "[link](/f&amp;g)", "p: <a /f&g>link</a>\n" },
    });
}

test "a reference to a character not known is opaque" {
    try expectCases(&.{
        .{ "&AElig; &Dcaron;", "opaque: &AElig; &Dcaron;\n" },
        .{ "&MadeUpEntity;", "opaque: &MadeUpEntity;\n" },
        .{ "[foo](/f&ouml;&ouml;)", "opaque: [foo](/f&ouml;&ouml;)\n" },
    });
}

test "thematic breaks (4.1)" {
    try expectCases(&.{
        .{ "***\n---\n___", "hr\nhr\nhr\n" },
        .{ "+++", "p: +++\n" },
        .{ "===", "p: ===\n" },
        .{ "--\n**\n__", "p: -- ** __\n" },
        .{ " ***\n  ***\n   ***", "hr\nhr\nhr\n" },
        .{ "    ***", "code: ***\n" },
        .{ "Foo\n    ***", "p: Foo ***\n" },
        .{ "_____________________________________", "hr\n" },
        .{ " - - -", "hr\n" },
        .{ " **  * ** * ** * **", "hr\n" },
        .{ "-     -      -      -", "hr\n" },
        .{ "- - - -    ", "hr\n" },
        .{ "_ _ _ _ a\n\na------\n\n---a---", "p: _ _ _ _ a\np: a------\np: ---a---\n" },
        .{ " *-*", "p: <i>-</i>\n" },
        .{ "- foo\n***\n- bar", "l1 li-: foo\nhr\nl1 li-: bar\n" },
        .{ "Foo\n***\nbar", "p: Foo\nhr\np: bar\n" },
        .{ "Foo\n---\nbar", "h2: Foo\np: bar\n" },
        .{ "* Foo\n* * *\n* Bar", "l1 li-: Foo\nhr\nl1 li-: Bar\n" },
    });
}

test "ATX headings (4.2)" {
    try expectCases(&.{
        .{
            "# foo\n## foo\n### foo\n#### foo\n##### foo\n###### foo",
            "h1: foo\nh2: foo\nh3: foo\nh4: foo\nh5: foo\nh6: foo\n",
        },
        .{ "####### foo", "p: ####### foo\n" },
        .{ "#5 bolt\n\n#hashtag", "p: #5 bolt\np: #hashtag\n" },
        .{ "\\## foo", "p: ## foo\n" },
        .{ "# foo *bar* \\*baz\\*", "h1: foo <i>bar</i> *baz*\n" },
        .{ "#                  foo                     ", "h1: foo\n" },
        .{ " ### foo\n  ## foo\n   # foo", "h3: foo\nh2: foo\nh1: foo\n" },
        .{ "    # foo", "code: # foo\n" },
        .{ "foo\n    # bar", "p: foo # bar\n" },
        .{ "## foo ##\n  ###   bar    ###", "h2: foo\nh3: bar\n" },
        .{ "# foo ##################################\n##### foo ##", "h1: foo\nh5: foo\n" },
        .{ "### foo ###     ", "h3: foo\n" },
        .{ "### foo ### b", "h3: foo ### b\n" },
        .{ "# foo#", "h1: foo#\n" },
        .{ "### foo \\###\n## foo #\\##\n# foo \\#", "h3: foo ###\nh2: foo ###\nh1: foo #\n" },
        .{ "****\n## foo\n****", "hr\nh2: foo\nhr\n" },
        .{ "Foo bar\n# baz\nBar foo", "p: Foo bar\nh1: baz\np: Bar foo\n" },
        .{ "## \n#\n### ###", "h2\nh1\nh3\n" },
    });
}

test "setext headings (4.3)" {
    try expectCases(&.{
        .{ "Foo *bar*\n=========\n\nFoo *bar*\n---------", "h1: Foo <i>bar</i>\nh2: Foo <i>bar</i>\n" },
        .{ "Foo *bar\nbaz*\n====", "h1: Foo <i>bar baz</i>\n" },
        .{ "  Foo *bar\nbaz*\t\n====", "h1: Foo <i>bar baz</i>\n" },
        .{ "Foo\n-------------------------\n\nFoo\n=", "h2: Foo\nh1: Foo\n" },
        .{ "   Foo\n---\n\n  Foo\n-----\n\n  Foo\n  ===", "h2: Foo\nh2: Foo\nh1: Foo\n" },
        .{ "    Foo\n    ---\n\n    Foo\n---", "code: Foo\n---\n\nFoo\nhr\n" },
        .{ "Foo\n   ----      ", "h2: Foo\n" },
        .{ "Foo\n    ---", "p: Foo ---\n" },
        .{ "Foo\n= =\n\nFoo\n--- -", "p: Foo = =\np: Foo\nhr\n" },
        .{ "Foo  \n-----", "h2: Foo\n" },
        .{ "Foo\\\n----", "h2: Foo\\\n" },
        .{ "> Foo\n---", "q1 p: Foo\nhr\n" },
        .{ "> foo\nbar\n===", "q1 p: foo bar ===\n" },
        .{ "- Foo\n---", "l1 li-: Foo\nhr\n" },
        .{ "Foo\nBar\n---", "h2: Foo Bar\n" },
        .{ "---\nFoo\n---\nBar\n---\nBaz", "hr\nh2: Foo\nh2: Bar\np: Baz\n" },
        .{ "\n====", "p: ====\n" },
        .{ "---\n---", "hr\nhr\n" },
        .{ "- foo\n-----", "l1 li-: foo\nhr\n" },
        .{ "    foo\n---", "code: foo\nhr\n" },
        .{ "> foo\n-----", "q1 p: foo\nhr\n" },
        .{ "\\> foo\n------", "h2: > foo\n" },
        .{ "Foo\n\nbar\n---\nbaz", "p: Foo\nh2: bar\np: baz\n" },
        .{ "Foo\nbar\n\n---\n\nbaz", "p: Foo bar\nhr\np: baz\n" },
        .{ "Foo\nbar\n* * *\nbaz", "p: Foo bar\nhr\np: baz\n" },
        .{ "Foo\nbar\n\\---\nbaz", "p: Foo bar --- baz\n" },
    });
}

test "indented code blocks (4.4)" {
    try expectCases(&.{
        .{ "    a simple\n      indented code block", "code: a simple\n  indented code block\n" },
        .{ "  - foo\n\n    bar", "l1 li-: foo\nl1 p: bar\n" },
        .{ "1.  foo\n\n    - bar", "l1 li1.: foo\nl2 li-: bar\n" },
        .{ "    <a/>\n    *hi*\n\n    - one", "code: <a/>\n*hi*\n\n- one\n" },
        .{ "    chunk1\n\n    chunk2\n  \n \n \n    chunk3", "code: chunk1\n\nchunk2\n\n\n\nchunk3\n" },
        .{ "    chunk1\n      \n      chunk2", "code: chunk1\n  \n  chunk2\n" },
        .{ "Foo\n    bar", "p: Foo bar\n" },
        .{ "    foo\nbar", "code: foo\np: bar\n" },
        .{
            "# Heading\n    foo\nHeading\n------\n    foo\n----",
            "h1: Heading\ncode: foo\nh2: Heading\ncode: foo\nhr\n",
        },
        .{ "        foo\n    bar", "code:     foo\nbar\n" },
        .{ "\n    \n    foo\n    ", "code: foo\n" },
        .{ "    foo  ", "code: foo  \n" },
    });
}

test "fenced code blocks (4.5)" {
    try expectCases(&.{
        .{ "```\n<\n >\n```", "code: <\n >\n" },
        .{ "~~~\n<\n >\n~~~", "code: <\n >\n" },
        .{ "``\nfoo\n``", "p: <c>foo</c>\n" },
        .{ "```\naaa\n~~~\n```", "code: aaa\n~~~\n" },
        .{ "~~~\naaa\n```\n~~~", "code: aaa\n```\n" },
        .{ "````\naaa\n```\n``````", "code: aaa\n```\n" },
        .{ "~~~~\naaa\n~~~\n~~~~", "code: aaa\n~~~\n" },
        .{ "```", "code\n" },
        .{ "`````\n\n```\naaa", "code: \n```\naaa\n" },
        .{ "> ```\n> aaa\n\nbbb", "q1 code: aaa\np: bbb\n" },
        .{ "```\n\n  \n```", "code: \n  \n" },
        .{ "```\n```", "code\n" },
        .{ " ```\n aaa\naaa\n```", "code: aaa\naaa\n" },
        .{ "  ```\naaa\n  aaa\naaa\n  ```", "code: aaa\naaa\naaa\n" },
        .{ "   ```\n   aaa\n    aaa\n  aaa\n   ```", "code: aaa\n aaa\naaa\n" },
        .{ "    ```\n    aaa\n    ```", "code: ```\naaa\n```\n" },
        .{ "```\naaa\n  ```", "code: aaa\n" },
        .{ "   ```\naaa\n  ```", "code: aaa\n" },
        .{ "```\naaa\n    ```", "code: aaa\n    ```\n" },
        .{ "``` ```\naaa", "p: <c> </c> aaa\n" },
        .{ "~~~~~~\naaa\n~~~ ~~", "code: aaa\n~~~ ~~\n" },
        .{ "foo\n```\nbar\n```\nbaz", "p: foo\ncode: bar\np: baz\n" },
        .{ "foo\n---\n~~~\nbar\n~~~\n# baz", "h2: foo\ncode: bar\nh1: baz\n" },
        .{ "```ruby\ndef foo(x)\n  return 3\nend\n```", "code(ruby): def foo(x)\n  return 3\nend\n" },
        .{
            "~~~~    ruby startline=3 $%@#$\ndef foo(x)\n  return 3\nend\n~~~~~~~",
            "code(ruby): def foo(x)\n  return 3\nend\n",
        },
        .{ "````;\n````", "code(;)\n" },
        .{ "``` aa ```\nfoo", "p: <c>aa</c> foo\n" },
        .{ "~~~ aa ``` ~~~\nfoo\n~~~", "code(aa): foo\n" },
        .{ "```\n``` aaa\n```", "code: ``` aaa\n" },
    });
}

test "HTML blocks (4.6) are opaque" {
    try expectCases(&.{
        .{
            "<table><tr><td>\n<pre>\n**Hello**,\n\n_world_.\n</pre>\n</td></tr></table>",
            "opaque: <table><tr><td>\n<pre>\n**Hello**,\nopaque: _world_.\n</pre>\nopaque: </td></tr></table>\n",
        },
        .{ "<div>\n*hello*\n         <foo><a>", "opaque: <div>\n*hello*\n         <foo><a>\n" },
        .{ "</div>\n*foo*", "opaque: </div>\n*foo*\n" },
        .{
            "<DIV CLASS=\"foo\">\n\n*Markdown*\n\n</DIV>",
            "opaque: <DIV CLASS=\"foo\">\np: <i>Markdown</i>\nopaque: </DIV>\n",
        },
        .{ "<a href=\"foo\">\n*bar*\n</a>", "opaque: <a href=\"foo\">\n*bar*\n</a>\n" },
        .{ "<del>*foo*</del>", "opaque: <del>*foo*</del>\n" },
        .{ "<!-- foo -->*bar*\n*baz*", "opaque: <!-- foo -->*bar*\np: <i>baz</i>\n" },
        .{ "Foo\n<div>\nbar\n</div>", "p: Foo\nopaque: <div>\nbar\n</div>\n" },
        .{ "<div>\nbar\n</div>\n*foo*", "opaque: <div>\nbar\n</div>\n*foo*\n" },
        .{ "Foo\n<a href=\"bar\">\nbaz", "opaque: Foo\n<a href=\"bar\">\nbaz\n" },
        .{ "<style\n  type=\"text/css\">\n\nfoo", "opaque: <style\n  type=\"text/css\">\n\nfoo\n" },
        .{ "<pre>\nfoo\n</pre>\n*bar*", "opaque: <pre>\nfoo\n</pre>\np: <i>bar</i>\n" },
        .{ "  <!-- foo -->\n\n    <!-- foo -->", "opaque:   <!-- foo -->\ncode: <!-- foo -->\n" },
    });
}

test "link reference definitions (4.7) and links by reference are opaque" {
    try expectCases(&.{
        .{ "[foo]: /url \"title\"\n\n[foo]", "opaque: [foo]: /url \"title\"\nopaque: [foo]\n" },
        .{ "[foo]\n\n[foo]: /url", "opaque: [foo]\nopaque: [foo]: /url\n" },
        .{ "[Foo bar]:\n<my url>\n'title'\n\n[Foo bar]", "opaque: [Foo bar]:\n<my url>\n'title'\nopaque: [Foo bar]\n" },
        .{ "[foo]: /url\n\nA [link](/u) and *text*.", "opaque: [foo]: /url\np: A <a /u>link</a> and <i>text</i>.\n" },
        .{ "Text[^1]\n\n[^1]: A note.", "opaque: Text[^1]\nopaque: [^1]: A note.\n" },
    });
}

test "paragraphs (4.8) and blank lines (4.9)" {
    try expectCases(&.{
        .{ "aaa\n\nbbb", "p: aaa\np: bbb\n" },
        .{ "aaa\nbbb\n\nccc\nddd", "p: aaa bbb\np: ccc ddd\n" },
        .{ "aaa\n\n\nbbb", "p: aaa\np: bbb\n" },
        .{ "  aaa\n bbb", "p: aaa bbb\n" },
        .{ "aaa\n             bbb\n                                       ccc", "p: aaa bbb ccc\n" },
        .{ "   aaa\nbbb", "p: aaa bbb\n" },
        .{ "    aaa\nbbb", "code: aaa\np: bbb\n" },
        .{ "aaa     \nbbb     ", "p: aaa\nbbb\n" },
        .{ "  \n\naaa\n  \n\n# aaa\n\n  ", "p: aaa\nh1: aaa\n" },
        .{ "a\r\nb\r\n\r\nc\rd", "p: a b\np: c d\n" },
    });
}

test "block quotes (5.1)" {
    try expectCases(&.{
        .{ "> # Foo\n> bar\n> baz", "q1 h1: Foo\nq1 p: bar baz\n" },
        .{ "># Foo\n>bar\n> baz", "q1 h1: Foo\nq1 p: bar baz\n" },
        .{ "   > # Foo\n   > bar\n > baz", "q1 h1: Foo\nq1 p: bar baz\n" },
        .{ "    > # Foo\n    > bar\n    > baz", "code: > # Foo\n> bar\n> baz\n" },
        .{ "> # Foo\n> bar\nbaz", "q1 h1: Foo\nq1 p: bar baz\n" },
        .{ "> bar\nbaz\n> foo", "q1 p: bar baz foo\n" },
        .{ "> foo\n---", "q1 p: foo\nhr\n" },
        .{ "> - foo\n- bar", "q1 l1 li-: foo\nl1 li-: bar\n" },
        .{ ">     foo\n    bar", "q1 code: foo\ncode: bar\n" },
        .{ "> ```\nfoo\n```", "q1 code\np: foo\ncode\n" },
        .{ "> foo\n    - bar", "q1 p: foo - bar\n" },
        .{ ">\n> foo\n>  ", "q1 p: foo\n" },
        .{ "> foo\n\n> bar", "q1 p: foo\nq1 p: bar\n" },
        .{ "> foo\n> bar", "q1 p: foo bar\n" },
        .{ "> foo\n>\n> bar", "q1 p: foo\nq1 p: bar\n" },
        .{ "foo\n> bar", "p: foo\nq1 p: bar\n" },
        .{ "> aaa\n***\n> bbb", "q1 p: aaa\nhr\nq1 p: bbb\n" },
        .{ "> bar\nbaz", "q1 p: bar baz\n" },
        .{ "> bar\n\nbaz", "q1 p: bar\np: baz\n" },
        .{ "> bar\n>\nbaz", "q1 p: bar\np: baz\n" },
        .{ "> > > foo\nbar", "q3 p: foo bar\n" },
        .{ ">>> foo\n> bar\n>>baz", "q3 p: foo bar baz\n" },
        .{ ">     code\n\n>    not code", "q1 code: code\nq1 p: not code\n" },
        .{ "> 1. a\n> 2. b", "q1 l1 li1.: a\nq1 l1 li2.: b\n" },
    });
}

test "an empty quote, and a quote in a list, are opaque" {
    try expectCases(&.{
        .{ ">", "opaque: >\n" },
        .{ ">\n>  \n> ", "opaque: >\n>  \n> \n" },
        .{ "* a\n  > b\n  >\n* c", "opaque: * a\n  > b\n  >\nl1 li-: c\n" },
        .{ "- a\n  > b\n  ```\n  c\n  ```\n- d", "opaque: - a\n  > b\n  ```\n  c\n  ```\nl1 li-: d\n" },
    });
}

test "list items (5.2)" {
    try expectCases(&.{
        .{
            "A paragraph\nwith two lines.\n\n    indented code\n\n> A block quote.",
            "p: A paragraph with two lines.\ncode: indented code\nq1 p: A block quote.\n",
        },
        .{ "- one\n\n two", "l1 li-: one\np: two\n" },
        .{ "- one\n\n  two", "l1 li-: one\nl1 p: two\n" },
        .{ " -    one\n\n     two", "l1 li-: one\ncode:  two\n" },
        .{ " -    one\n\n      two", "l1 li-: one\nl1 p: two\n" },
        .{ "   > > 1.  one\n>>\n>>     two", "q2 l1 li1.: one\nq2 l1 p: two\n" },
        .{ ">>- one\n>>\n  >  > two", "q2 l1 li-: one\nq2 p: two\n" },
        .{ "-one\n\n2.two", "p: -one\np: 2.two\n" },
        .{ "- foo\n\n\n  bar", "l1 li-: foo\nl1 p: bar\n" },
        .{ "- Foo\n\n      bar\n\n\n      baz", "l1 li-: Foo\nl1 code: bar\n\n\nbaz\n" },
        .{ "123456789. ok", "l1 li123456789.: ok\n" },
        .{ "1234567890. not ok", "p: 1234567890. not ok\n" },
        .{ "0. ok", "l1 li0.: ok\n" },
        .{ "003. ok", "l1 li3.: ok\n" },
        .{ "-1. not ok", "p: -1. not ok\n" },
        .{ "- foo\n\n      bar", "l1 li-: foo\nl1 code: bar\n" },
        .{ "  10.  foo\n\n           bar", "l1 li10.: foo\nl1 code: bar\n" },
        .{ "    indented code\n\nparagraph\n\n    more code", "code: indented code\np: paragraph\ncode: more code\n" },
        .{ "   foo\n\nbar", "p: foo\np: bar\n" },
        .{ "-    foo\n\n  bar", "l1 li-: foo\np: bar\n" },
        .{ "-  foo\n\n   bar", "l1 li-: foo\nl1 p: bar\n" },
        .{ "-   \n  foo", "l1 li-: foo\n" },
        .{ "-\n\n  foo", "l1 li-\np: foo\n" },
        .{ "- foo\n-\n- bar", "l1 li-: foo\nl1 li-\nl1 li-: bar\n" },
        .{ "- foo\n-   \n- bar", "l1 li-: foo\nl1 li-\nl1 li-: bar\n" },
        .{ "1. foo\n2.\n3. bar", "l1 li1.: foo\nl1 li2.\nl1 li3.: bar\n" },
        .{ "*", "l1 li-\n" },
        .{ "foo\n*\n\nfoo\n1.", "p: foo *\np: foo 1.\n" },
        .{ " 1.  A paragraph\n     with two lines.", "l1 li1.: A paragraph with two lines.\n" },
        .{ "- foo\n  - bar\n    - baz\n      - boo", "l1 li-: foo\nl2 li-: bar\nl3 li-: baz\nl4 li-: boo\n" },
        .{ "- foo\n - bar\n  - baz\n   - boo", "l1 li-: foo\nl1 li-: bar\nl1 li-: baz\nl1 li-: boo\n" },
        .{ "10) foo\n    - bar", "l1 li10.: foo\nl2 li-: bar\n" },
        .{ "10) foo\n   - bar", "l1 li10.: foo\nl1 li-: bar\n" },
    });
}

test "an item whose first block is no paragraph is opaque" {
    try expectCases(&.{
        .{
            "1.  A paragraph\n    with two lines.\n\n        indented code\n\n    > A block quote.",
            "opaque: 1.  A paragraph\n    with two lines.\n\n        indented code\n\n    > A block quote.\n",
        },
        .{
            "-\n  foo\n-\n  ```\n  bar\n  ```\n-\n      baz",
            "l1 li-: foo\nopaque: -\n  ```\n  bar\n  ```\nopaque: -\n      baz\n",
        },
        .{ "1.     indented code\n\n   paragraph", "opaque: 1.     indented code\n\n   paragraph\n" },
        .{ "- - foo", "opaque: - - foo\n" },
        .{ "1. - 2. foo", "opaque: 1. - 2. foo\n" },
        .{ "- # Foo\n- Bar\n  ---\n  baz", "opaque: - # Foo\nopaque: - Bar\n  ---\n  baz\n" },
        .{ "- Foo\n- * * *", "l1 li-: Foo\nopaque: - * * *\n" },
        .{ "-\t\tfoo", "opaque: -\t\tfoo\n" },
    });
}

test "lists (5.3)" {
    try expectCases(&.{
        .{ "- foo\n- bar\n+ baz", "l1 li-: foo\nl1 li-: bar\nl1 li-: baz\n" },
        .{ "1. foo\n2. bar\n3) baz", "l1 li1.: foo\nl1 li2.: bar\nl1 li3.: baz\n" },
        .{ "Foo\n- bar\n- baz", "p: Foo\nl1 li-: bar\nl1 li-: baz\n" },
        .{
            "The number of windows in my house is\n14.  The number of doors is 6.",
            "p: The number of windows in my house is 14.  The number of doors is 6.\n",
        },
        .{
            "The number of windows in my house is\n1.  The number of doors is 6.",
            "p: The number of windows in my house is\nl1 li1.: The number of doors is 6.\n",
        },
        .{ "- foo\n\n- bar\n\n\n- baz", "l1 li-: foo\nl1 li-: bar\nl1 li-: baz\n" },
        .{ "- foo\n  - bar\n    - baz\n\n\n      bim", "l1 li-: foo\nl2 li-: bar\nl3 li-: baz\nl3 p: bim\n" },
        .{
            "- a\n - b\n  - c\n   - d\n  - e\n - f\n- g",
            "l1 li-: a\nl1 li-: b\nl1 li-: c\nl1 li-: d\nl1 li-: e\nl1 li-: f\nl1 li-: g\n",
        },
        .{ "1. a\n\n  2. b\n\n   3. c", "l1 li1.: a\nl1 li2.: b\nl1 li3.: c\n" },
        .{ "- a\n - b\n  - c\n   - d\n    - e", "l1 li-: a\nl1 li-: b\nl1 li-: c\nl1 li-: d - e\n" },
        .{ "1. a\n\n  2. b\n\n    3. c", "l1 li1.: a\nl1 li2.: b\ncode: 3. c\n" },
        .{ "- a\n- b\n\n- c", "l1 li-: a\nl1 li-: b\nl1 li-: c\n" },
        .{ "* a\n*\n\n* c", "l1 li-: a\nl1 li-\nl1 li-: c\n" },
        .{ "- a\n- b\n\n  c\n- d", "l1 li-: a\nl1 li-: b\nl1 p: c\nl1 li-: d\n" },
        .{ "- a\n- b\n\n  [ref]: /url\n- d", "l1 li-: a\nopaque: - b\n\n  [ref]: /url\nl1 li-: d\n" },
        .{ "- a\n- ```\n  b\n\n\n  ```\n- c", "l1 li-: a\nopaque: - ```\n  b\n\n\n  ```\nl1 li-: c\n" },
        .{ "- a\n  - b\n\n    c\n- d", "l1 li-: a\nl2 li-: b\nl2 p: c\nl1 li-: d\n" },
        .{ "- a", "l1 li-: a\n" },
        .{ "- a\n  - b", "l1 li-: a\nl2 li-: b\n" },
        .{ "* foo\n  * bar\n\n  baz", "l1 li-: foo\nl2 li-: bar\nl1 p: baz\n" },
        .{
            "- a\n  - b\n  - c\n\n- d\n  - e\n  - f",
            "l1 li-: a\nl2 li-: b\nl2 li-: c\nl1 li-: d\nl2 li-: e\nl2 li-: f\n",
        },
    });
}

test "task list items (GFM 5.3)" {
    try expectCases(&.{
        .{ "- [ ] foo\n- [x] bar", "l1 li[ ]: foo\nl1 li[x]: bar\n" },
        .{ "- [X] bar", "l1 li[x]: bar\n" },
        .{
            "- [x] foo\n  - [ ] bar\n  - [x] baz\n- [ ] bim",
            "l1 li[x]: foo\nl2 li[ ]: bar\nl2 li[x]: baz\nl1 li[ ]: bim\n",
        },
        .{ "- [ ]foo", "l1 li-: [ ]foo\n" },
        .{ "- [a] foo", "l1 li-: [a] foo\n" },
        .{ "> - [ ] a *b*", "q1 l1 li[ ]: a <i>b</i>\n" },
        .{ "1. [ ] a", "opaque: 1. [ ] a\n" },
        .{ "- [ ]", "opaque: - [ ]\n" },
        .{ "- [ ]\n  foo", "opaque: - [ ]\n  foo\n" },
    });
}

test "code spans (6.1)" {
    try expectCases(&.{
        .{ "`foo`", "p: <c>foo</c>\n" },
        .{ "`` foo ` bar ``", "p: <c>foo ` bar</c>\n" },
        .{ "` `` `", "p: <c>``</c>\n" },
        .{ "`  ``  `", "p: <c> `` </c>\n" },
        .{ "` a`", "p: <c> a</c>\n" },
        .{ "` `\n`  `", "p: <c> </c> <c>  </c>\n" },
        .{ "``\nfoo\nbar  \nbaz\n``", "p: <c>foo bar   baz</c>\n" },
        .{ "``\nfoo \n``", "p: <c>foo </c>\n" },
        .{ "`foo   bar \nbaz`", "p: <c>foo   bar  baz</c>\n" },
        .{ "`foo\\`bar`", "p: <c>foo\\</c>bar`\n" },
        .{ "``foo`bar``", "p: <c>foo`bar</c>\n" },
        .{ "` foo `` bar `", "p: <c>foo `` bar</c>\n" },
        .{ "*foo`*`", "p: *foo<c>*</c>\n" },
        .{ "[not a `link](/foo`)", "p: [not a <c>link](/foo</c>)\n" },
        .{ "`<a href=\"`\">`", "p: <c><a href=\"</c>\">`\n" },
        .{ "<https://foo.bar.`baz>`", "p: <a https://foo.bar.`baz>https://foo.bar.`baz</a>`\n" },
        .{ "```foo``", "p: ```foo``\n" },
        .{ "`foo", "p: `foo\n" },
        .{ "`foo``bar``", "p: `foo<c>bar</c>\n" },
    });
}

test "emphasis and strong emphasis (6.2)" {
    try expectCases(&.{
        .{ "*foo bar*", "p: <i>foo bar</i>\n" },
        .{ "a * foo bar*", "p: a * foo bar*\n" },
        .{ "a*\"foo\"*", "p: a*\"foo\"*\n" },
        .{ "foo*bar*", "p: foo<i>bar</i>\n" },
        .{ "5*6*78", "p: 5<i>6</i>78\n" },
        .{ "_foo bar_", "p: <i>foo bar</i>\n" },
        .{ "_ foo bar_", "p: _ foo bar_\n" },
        .{ "a_\"foo\"_", "p: a_\"foo\"_\n" },
        .{ "foo_bar_", "p: foo_bar_\n" },
        .{ "5_6_78", "p: 5_6_78\n" },
        .{ "пристаням_стремятся_", "p: пристаням_стремятся_\n" },
        .{ "aa_\"bb\"_cc", "p: aa_\"bb\"_cc\n" },
        .{ "foo-_(bar)_", "p: foo-<i>(bar)</i>\n" },
        .{ "_foo*", "p: _foo*\n" },
        .{ "*foo bar *", "p: *foo bar *\n" },
        .{ "*foo bar\n*", "p: *foo bar *\n" },
        .{ "*(*foo)", "p: *(*foo)\n" },
        .{ "*(*foo*)*", "p: <i>(foo)</i>\n" },
        .{ "*foo*bar", "p: <i>foo</i>bar\n" },
        .{ "_foo bar _", "p: _foo bar _\n" },
        .{ "_(_foo)", "p: _(_foo)\n" },
        .{ "_(_foo_)_", "p: <i>(foo)</i>\n" },
        .{ "_foo_bar", "p: _foo_bar\n" },
        .{ "_пристаням_стремятся", "p: _пристаням_стремятся\n" },
        .{ "_foo_bar_baz_", "p: <i>foo_bar_baz</i>\n" },
        .{ "_(bar)_.", "p: <i>(bar)</i>.\n" },
        .{ "**foo bar**", "p: <b>foo bar</b>\n" },
        .{ "** foo bar**", "p: ** foo bar**\n" },
        .{ "a**\"foo\"**", "p: a**\"foo\"**\n" },
        .{ "foo**bar**", "p: foo<b>bar</b>\n" },
        .{ "__foo bar__", "p: <b>foo bar</b>\n" },
        .{ "__ foo bar__", "p: __ foo bar__\n" },
        .{ "__\nfoo bar__", "p: __ foo bar__\n" },
        .{ "a__\"foo\"__", "p: a__\"foo\"__\n" },
        .{ "foo__bar__", "p: foo__bar__\n" },
        .{ "5__6__78", "p: 5__6__78\n" },
        .{ "__foo, __bar__, baz__", "p: <b>foo, bar, baz</b>\n" },
        .{ "foo-__(bar)__", "p: foo-<b>(bar)</b>\n" },
        .{ "**foo bar **", "p: **foo bar **\n" },
        .{ "**(**foo)", "p: **(**foo)\n" },
        .{ "*(**foo**)*", "p: <i>(</i><b><i>foo</i></b><i>)</i>\n" },
        .{ "**foo \"*bar*\" foo**", "p: <b>foo \"</b><b><i>bar</i></b><b>\" foo</b>\n" },
        .{ "**foo**bar", "p: <b>foo</b>bar\n" },
        .{ "__foo bar __", "p: __foo bar __\n" },
        .{ "__(__foo)", "p: __(__foo)\n" },
        .{ "_(__foo__)_", "p: <i>(</i><b><i>foo</i></b><i>)</i>\n" },
        .{ "__foo__bar", "p: __foo__bar\n" },
        .{ "__foo__bar__baz__", "p: <b>foo__bar__baz</b>\n" },
        .{ "__(bar)__.", "p: <b>(bar)</b>.\n" },
        .{ "*foo [bar](/url)*", "p: <i>foo </i><a /url><i>bar</i></a>\n" },
        .{ "*foo\nbar*", "p: <i>foo bar</i>\n" },
        .{ "_foo __bar__ baz_", "p: <i>foo </i><b><i>bar</i></b><i> baz</i>\n" },
        .{ "*foo *bar**", "p: <i>foo bar</i>\n" },
        .{ "*foo**bar**baz*", "p: <i>foo</i><b><i>bar</i></b><i>baz</i>\n" },
        .{ "*foo**bar*", "p: <i>foo**bar</i>\n" },
        .{ "***foo** bar*", "p: <b><i>foo</i></b><i> bar</i>\n" },
        .{ "*foo **bar***", "p: <i>foo </i><b><i>bar</i></b>\n" },
        .{ "foo***bar***baz", "p: foo<b><i>bar</i></b>baz\n" },
        .{ "foo******bar*********baz", "p: foo<b>bar</b>***baz\n" },
        .{ "*foo **bar *baz* bim** bop*", "p: <i>foo </i><b><i>bar baz bim</i></b><i> bop</i>\n" },
        .{ "** is not an empty emphasis", "p: ** is not an empty emphasis\n" },
        .{ "**** is not an empty strong emphasis", "p: **** is not an empty strong emphasis\n" },
        .{ "__foo _bar_ baz__", "p: <b>foo </b><b><i>bar</i></b><b> baz</b>\n" },
        .{ "foo *\\**", "p: foo <i>*</i>\n" },
        .{ "foo **\\***", "p: foo <b>*</b>\n" },
        .{ "foo *_*", "p: foo <i>_</i>\n" },
        .{ "**foo*", "p: *<i>foo</i>\n" },
        .{ "*foo**", "p: <i>foo</i>*\n" },
        .{ "***foo**", "p: *<b>foo</b>\n" },
        .{ "****foo*", "p: ***<i>foo</i>\n" },
        .{ "**foo***", "p: <b>foo</b>*\n" },
        .{ "*foo****", "p: <i>foo</i>***\n" },
        .{ "*[bar*](/url)", "p: *<a /url>bar*</a>\n" },
        .{ "_foo [bar_](/url)", "p: _foo <a /url>bar_</a>\n" },
        .{ "*a `*`*", "p: <i>a </i><i><c>*</c></i>\n" },
        .{ "_a `_`_", "p: <i>a </i><i><c>_</c></i>\n" },
        .{ "**a<https://foo.bar/?q=**>", "p: **a<a https://foo.bar/?q=**>https://foo.bar/?q=**</a>\n" },
    });
}

test "inline HTML and images are opaque" {
    try expectCases(&.{
        .{ "*<img src=\"foo\" title=\"*\"/>", "opaque: *<img src=\"foo\" title=\"*\"/>\n" },
        .{ "**<a href=\"**\">", "opaque: **<a href=\"**\">\n" },
        .{ "a <b>bold</b> word", "opaque: a <b>bold</b> word\n" },
        .{ "![foo](/url)", "opaque: ![foo](/url)\n" },
        .{ "- a\n- b ![x](y)\n- c", "l1 li-: a\nopaque: - b ![x](y)\nl1 li-: c\n" },
        .{ "> a\n>\n> ![x](y)", "opaque: > a\n>\n> ![x](y)\n" },
    });
}

test "strikethrough (GFM 6.5)" {
    try expectCases(&.{
        .{ "~~Hi~~ Hello, world!", "p: <s>Hi</s> Hello, world!\n" },
        .{ "This ~~has a\n\nnew paragraph~~.", "p: This ~~has a\np: new paragraph~~.\n" },
        .{ "**~~both~~**", "p: <b><s>both</s></b>\n" },
        .{ "a ~ b", "p: a ~ b\n" },
        .{ "~Hi~", "opaque: ~Hi~\n" },
        .{ "a ~~~b~~~", "opaque: a ~~~b~~~\n" },
    });
}

test "links (6.3)" {
    try expectCases(&.{
        .{ "[link](/uri)", "p: <a /uri>link</a>\n" },
        .{ "[link](/my uri)", "p: [link](/my uri)\n" },
        .{ "[link](</my uri>)", "p: <a /my uri>link</a>\n" },
        .{ "[link](foo\nbar)", "p: [link](foo bar)\n" },
        .{ "[a](<b)c>)", "p: <a b)c>a</a>\n" },
        .{ "[link](\\(foo\\))", "p: <a (foo)>link</a>\n" },
        .{ "[link](foo(and(bar)))", "p: <a foo(and(bar))>link</a>\n" },
        .{ "[link](foo(and(bar))", "p: [link](foo(and(bar))\n" },
        .{ "[link](foo\\(and\\(bar\\))", "p: <a foo(and(bar)>link</a>\n" },
        .{ "[link](<foo(and(bar)>)", "p: <a foo(and(bar)>link</a>\n" },
        .{ "[link](foo\\)\\:)", "p: <a foo):>link</a>\n" },
        .{
            "[link](#fragment)\n\n[link](https://example.com#fragment)",
            "p: <a #fragment>link</a>\np: <a https://example.com#fragment>link</a>\n",
        },
        .{ "[link](foo\\bar)", "p: <a foo\\bar>link</a>\n" },
        .{ "[link](\"title\")", "p: <a \"title\">link</a>\n" },
        .{ "[link](   /uri\n  )", "p: <a /uri>link</a>\n" },
        .{ "[link [foo [bar]]](/uri)", "p: <a /uri>link [foo [bar]]</a>\n" },
        .{ "[link] bar](/uri)", "p: [link] bar](/uri)\n" },
        .{ "[link [bar](/uri)", "p: [link <a /uri>bar</a>\n" },
        .{ "[link \\[bar](/uri)", "p: <a /uri>link [bar</a>\n" },
        .{
            "[link *foo **bar** `#`*](/uri)",
            "p: <a /uri>link </a><a /uri><i>foo </i></a><a /uri><b><i>bar</i></b></a><a /uri><i> </i></a>" ++
                "<a /uri><i><c>#</c></i></a>\n",
        },
        .{ "[foo [bar](/uri)](/uri)", "p: [foo <a /uri>bar</a>](/uri)\n" },
        .{
            "[foo *[bar [baz](/uri)](/uri)*](/uri)",
            "p: [foo <i>[bar </i><a /uri><i>baz</i></a><i>](/uri)</i>](/uri)\n",
        },
        .{ "*[foo*](/uri)", "p: *<a /uri>foo*</a>\n" },
        .{ "[foo *bar](baz*)", "p: <a baz*>foo *bar</a>\n" },
        .{ "*foo [bar* baz]", "p: <i>foo [bar</i> baz]\n" },
        .{ "[foo`](/uri)`", "p: [foo<c>](/uri)</c>\n" },
    });
}

test "a link with a title, without text or to no address is opaque" {
    try expectCases(&.{
        .{ "[link](/uri \"title\")", "opaque: [link](/uri \"title\")\n" },
        .{ "[link](/url 'title')", "opaque: [link](/url 'title')\n" },
        .{ "[](./target.md)", "opaque: [](./target.md)\n" },
        .{ "[link]()", "opaque: [link]()\n" },
        .{ "[link](<>)", "opaque: [link](<>)\n" },
        .{ "[![moon](moon.jpg)](/uri)", "opaque: [![moon](moon.jpg)](/uri)\n" },
        .{ "[foo <bar attr=\"](baz)\">", "opaque: [foo <bar attr=\"](baz)\">\n" },
        .{ "[foo<https://example.com/?search=](uri)>", "opaque: [foo<https://example.com/?search=](uri)>\n" },
    });
}

test "autolinks (6.5)" {
    try expectCases(&.{
        .{ "<http://foo.bar.baz>", "p: <a http://foo.bar.baz>http://foo.bar.baz</a>\n" },
        .{
            "<https://foo.bar.baz/test?q=hello&id=22&boolean>",
            "p: <a https://foo.bar.baz/test?q=hello&id=22&boolean>https://foo.bar.baz/test?q=hello&id=22&boolean</a>\n",
        },
        .{ "<irc://foo.bar:2233/baz>", "p: <a irc://foo.bar:2233/baz>irc://foo.bar:2233/baz</a>\n" },
        .{ "<MAILTO:FOO@BAR.BAZ>", "p: <a MAILTO:FOO@BAR.BAZ>MAILTO:FOO@BAR.BAZ</a>\n" },
        .{ "<a+b+c:d>", "p: <a a+b+c:d>a+b+c:d</a>\n" },
        .{ "<made-up-scheme://foo,bar>", "p: <a made-up-scheme://foo,bar>made-up-scheme://foo,bar</a>\n" },
        .{ "<localhost:5001/foo>", "p: <a localhost:5001/foo>localhost:5001/foo</a>\n" },
        .{ "<https://example.com/\\[\\>", "p: <a https://example.com/\\[\\>https://example.com/\\[\\</a>\n" },
        .{ "<foo@bar.example.com>", "p: <a mailto:foo@bar.example.com>foo@bar.example.com</a>\n" },
        .{
            "<foo+special@Bar.baz-bar0.com>",
            "p: <a mailto:foo+special@Bar.baz-bar0.com>foo+special@Bar.baz-bar0.com</a>\n",
        },
        .{ "<>", "p: <>\n" },
        .{ "< https://foo.bar >", "p: < <a https://foo.bar>https://foo.bar</a> >\n" },
        .{ "a < b", "p: a < b\n" },
    });
}

test "what may be HTML within angle brackets is opaque" {
    try expectCases(&.{
        .{ "<https://foo.bar/baz bim>", "opaque: <https://foo.bar/baz bim>\n" },
        .{ "<foo\\+@bar.example.com>", "opaque: <foo\\+@bar.example.com>\n" },
        .{ "<m:abc>", "opaque: <m:abc>\n" },
        .{ "<foo.bar.baz>", "opaque: <foo.bar.baz>\n" },
    });
}

test "bare addresses (GFM 6.9)" {
    try expectCases(&.{
        .{ "www.commonmark.org", "p: <a http://www.commonmark.org>www.commonmark.org</a>\n" },
        .{
            "Visit www.commonmark.org/help for more information.",
            "p: Visit <a http://www.commonmark.org/help>www.commonmark.org/help</a> for more information.\n",
        },
        .{
            "Visit www.commonmark.org.\n\nVisit www.commonmark.org/a.b.",
            "p: Visit <a http://www.commonmark.org>www.commonmark.org</a>.\n" ++
                "p: Visit <a http://www.commonmark.org/a.b>www.commonmark.org/a.b</a>.\n",
        },
        .{
            "www.google.com/search?q=Markup+(business)",
            "p: <a http://www.google.com/search?q=Markup+(business)>www.google.com/search?q=Markup+(business)</a>\n",
        },
        .{
            "www.google.com/search?q=Markup+(business)))",
            "p: <a http://www.google.com/search?q=Markup+(business)>www.google.com/search?q=Markup+(business)</a>))\n",
        },
        .{
            "(www.google.com/search?q=Markup+(business))",
            "p: (<a http://www.google.com/search?q=Markup+(business)>www.google.com/search?q=Markup+(business)</a>)\n",
        },
        .{
            "(www.google.com/search?q=Markup+(business)",
            "p: (<a http://www.google.com/search?q=Markup+(business)>www.google.com/search?q=Markup+(business)</a>\n",
        },
        .{
            "www.google.com/search?q=(business))+ok",
            "p: <a http://www.google.com/search?q=(business))+ok>www.google.com/search?q=(business))+ok</a>\n",
        },
        .{
            "www.google.com/search?q=commonmark&hl=en",
            "p: <a http://www.google.com/search?q=commonmark&hl=en>www.google.com/search?q=commonmark&hl=en</a>\n",
        },
        .{ "http://commonmark.org", "p: <a http://commonmark.org>http://commonmark.org</a>\n" },
        .{
            "(Visit https://encrypted.google.com/search?q=Markup+(business))",
            "p: (Visit <a https://encrypted.google.com/search?q=Markup+(business)>" ++
                "https://encrypted.google.com/search?q=Markup+(business)</a>)\n",
        },
        .{ "*https://a.example/x*", "p: <a https://a.example/x><i>https://a.example/x</i></a>\n" },
        .{ "See https://a.example/x_y_z.", "p: See <a https://a.example/x_y_z>https://a.example/x_y_z</a>.\n" },
        .{ "xhttps://a.example", "p: xhttps://a.example\n" },
        .{ "`https://a.example`", "p: <c>https://a.example</c>\n" },
    });
}

test "an address GitHub may link otherwise is opaque" {
    try expectCases(&.{
        .{ "foo@bar.baz", "opaque: foo@bar.baz\n" },
        .{ "https://localhost:3000", "opaque: https://localhost:3000\n" },
        .{ "HTTPS://a.example", "opaque: HTTPS://a.example\n" },
        .{ "ftp://a.example", "opaque: ftp://a.example\n" },
        .{ "[https://a.example](https://b.example)", "p: <a https://b.example>https://a.example</a>\n" },
        .{ "[see https://a.example](https://b.example)", "opaque: [see https://a.example](https://b.example)\n" },
        .{ "Thanks @octocat", "p: Thanks @octocat\n" },
    });
}

test "hard line breaks (6.7) and soft line breaks (6.8)" {
    try expectCases(&.{
        .{ "foo  \nbaz", "p: foo\nbaz\n" },
        .{ "foo\\\nbaz", "p: foo\nbaz\n" },
        .{ "foo       \nbaz", "p: foo\nbaz\n" },
        .{ "foo  \n     bar", "p: foo\nbar\n" },
        .{ "foo\\\n     bar", "p: foo\nbar\n" },
        .{ "*foo  \nbar*", "p: <i>foo\nbar</i>\n" },
        .{ "*foo\\\nbar*", "p: <i>foo\nbar</i>\n" },
        .{ "`code  \nspan`", "p: <c>code   span</c>\n" },
        .{ "`code\\\nspan`", "p: <c>code\\ span</c>\n" },
        .{ "foo\\", "p: foo\\\n" },
        .{ "foo  ", "p: foo\n" },
        .{ "### foo\\", "h3: foo\\\n" },
        .{ "### foo  ", "h3: foo\n" },
        .{ "foo\nbaz", "p: foo baz\n" },
        .{ "foo \n baz", "p: foo baz\n" },
    });
}

test "textual content (6.9)" {
    try expectCases(&.{
        .{ "hello $.;'there", "p: hello $.;'there\n" },
        .{ "Foo χρῆν", "p: Foo χρῆν\n" },
        .{ "Multiple     spaces", "p: Multiple     spaces\n" },
    });
}

test "tables (4.10)" {
    try expectCases(&.{
        .{ "| foo | bar |\n| --- | --- |\n| baz | bim |", "td0,0: foo\ntd0,1: bar\ntd1,0: baz\ntd1,1: bim\n" },
        .{
            "| abc | defghi |\n:-: | -----------:\nbar | baz",
            "td0,0=: abc\ntd0,1>: defghi\ntd1,0=: bar\ntd1,1>: baz\n",
        },
        .{
            "| f\\|oo  |\n| ------ |\n| b `\\|` az |\n| b **\\|** im |",
            "td0,0: f|oo\ntd1,0: b <c>|</c> az\ntd2,0: b <b>|</b> im\n",
        },
        .{
            "| abc | def |\n| --- | --- |\n| bar | baz |\n> bar",
            "td0,0: abc\ntd0,1: def\ntd1,0: bar\ntd1,1: baz\nq1 p: bar\n",
        },
        .{
            "| abc | def |\n| --- | --- |\n| bar | baz |\nbar\n\nbar",
            "td0,0: abc\ntd0,1: def\ntd1,0: bar\ntd1,1: baz\ntd2,0: bar\ntd2,1\np: bar\n",
        },
        .{ "| abc | def |\n| --- |\n| bar |", "p: | abc | def | | --- | | bar |\n" },
        .{
            "| abc | def |\n| --- | --- |\n| bar |\n| bar | baz | boo |",
            "td0,0: abc\ntd0,1: def\ntd1,0: bar\ntd1,1\ntd2,0: bar\ntd2,1: baz\n",
        },
        .{ "| abc | def |\n| --- | --- |", "td0,0: abc\ntd0,1: def\n" },
    });
}

test "a table in a list and in a quote, with line breaks, and what it is not sure of" {
    try expectCases(&.{
        .{ "- a\n\n  | x |\n  |:--|\n  | y |", "l1 li-: a\nl1 td0,0<: x\nl1 td1,0<: y\n" },
        .{ "> | x |\n> | - |\n> | y |\n\nz", "q1 td0,0: x\nq1 td1,0: y\np: z\n" },
        .{ "| a<br>b | `c<BR/>` |\n|---|---|", "td0,0: a\nb\ntd0,1: <c>c<BR/></c>\n" },
        .{ "| a |\n| - |\n- b", "td0,0: a\nl1 li-: b\n" },
        .{ "> | x |\n> | - |\n| y |", "opaque: > | x |\n> | - |\n| y |\n" },
        .{ "| a |\n| - |\n2. b", "opaque: | a |\n| - |\n2. b\n" },
        .{ "| a |\n| - |\n    b", "opaque: | a |\n| - |\n    b\n" },
        .{ "a\n| x |\n| - |", "opaque: a\n| x |\n| - |\n" },
        .{ "a\n:--", "opaque: a\n:--\n" },
        .{ "| a |\n| -:- |", "opaque: | a |\n| -:- |\n" },
        .{ "- a | b\n  :-- | --", "opaque: - a | b\n  :-- | --\n" },
        .{ "| [a](<br>) |\n| - |", "opaque: | [a](<br>) |\n| - |\n" },
    });
}

test "a character whose class emphasis can't tell makes its paragraph opaque" {
    try expectCases(&.{
        .{ "*a*\u{0E01}", "opaque: *a*\u{0E01}\n" },
        .{ "*a*😀 and **b**!", "p: <i>a</i>😀 and <b>b</b>!\n" },
        .{ "*é*", "p: <i>é</i>\n" },
        .{ "a\x00b", "opaque: a\x00b\n" },
    });
}

test "a block's source is its lines whole, a list item's from its marker" {
    try expectSources("# a\n\nb\nc\n\n- d\n  - e\n\n```\nx\n```\n", &.{ "# a", "b\nc", "- d", "  - e", "```\nx\n```" });
    try expectSources("> a\n>\n> b\n\n-\n  c", &.{ "> a", "> b", "-\n  c" });
    try expectSources("a\r\nb\r\n\r\n- <x>\r\n- d", &.{ "a\r\nb", "- <x>", "- d" });
    try expectSources("    code\n\n\n\nnext", &.{ "    code", "next" });
}

test "every start of a text that holds each construct reads, its blocks in order" {
    const text =
        "# Title *it* ~~gone~~\n\nSome **bold** `code` [a link](https://x.example \"t\") <https://y.example>\n" ++
        "www.z.example and &amp; &#x41;\\\nnext\n\n> - [ ] task é\n>   1. one\n>\n>      ```zig\n>      code\n" ++
        ">      ```\n\n---\n\n| a | b |\n|---|---|\n\n<div>\nhtml\n</div>\n\n[r]: /u\n\n- a\n\n      code\n" ++
        "- ![i](j)\n\tx\r\ny\rz\n";
    for (0..text.len + 1) |len| {
        const read = try markdown.readWithSources(gpa, text[0..len]);
        defer gpa.free(read.sources);
        defer markdown.free(gpa, read.document);
        try expectPlaces(read, len);
    }
}

fn readAndFree(allocator: std.mem.Allocator, text: []const u8) !void {
    const read = try markdown.readWithSources(allocator, text);
    allocator.free(read.sources);
    markdown.free(allocator, read.document);
}

test "a reading that runs out of memory leaves nothing allocated" {
    try std.testing.checkAllAllocationFailures(gpa, readAndFree, .{
        "# a *b*\n\n```zig\nc\n```\n\n- [x] d [e](f)\n  - g\n\n<div>\n",
    });
}

test "an empty text is a document of no block" {
    try expectCases(&.{
        .{ "", "" },
        .{ "\n\n  \n", "" },
    });
}
