//! The tokeniser on small grammars written for it: each kind of rule, the anchors, the
//! back-references, the includes of the repository, of `$self`, of `$base` and of another
//! grammar, and the spans a line gets, an operator's by its text.

const std = @import("std");
const Allocator = std.mem.Allocator;
const convert = @import("convert.zig");
const grammar = @import("grammar.zig");
const tokenizer = @import("tokenizer.zig");

/// A language of code: comments, strings, numbers, a heredoc whose end is its begin's word,
/// braces that hold the language that includes it, names its matches fill in, and operators, of
/// symbols and of words, in its code and in its strings.
const code_json =
    \\{ "scopeName": "source.t",
    \\  "patterns": [
    \\    { "include": "#comment" }, { "include": "#string" }, { "include": "#heredoc" },
    \\    { "match": "\\b(fn)\\s+(\\w+)",
    \\      "captures": { "1": { "name": "keyword.other.fn" }, "2": { "name": "entity.name.function" } } },
    \\    { "match": "\\b\\d+\\b", "name": "constant.numeric" },
    \\    { "begin": "\\{", "end": "\\}", "patterns": [ { "include": "$base" } ] },
    \\    { "begin": "\\[", "end": "\\]", "applyEndPatternLast": 1,
    \\      "patterns": [ { "match": "\\]\\]", "name": "constant.character.escape" } ] },
    \\    { "begin": "\\bdo\\b", "end": "(?!\\G)", "beginCaptures": { "0": { "name": "keyword.control" } },
    \\      "patterns": [ { "match": "\\G\\s*(\\w+)", "captures": { "1": { "name": "entity.name.type" } } } ] },
    \\    { "match": "^let (.*)$",
    \\      "captures": { "1": { "name": "meta.let",
    \\        "patterns": [ { "match": "\\d+", "name": "constant.numeric" } ] } } },
    \\    { "match": "@(\\w+)", "name": "$1.t" },
    \\    { "include": "#operator" }
    \\  ],
    \\  "repository": {
    \\    "comment": { "begin": "/\\*", "end": "\\*/", "name": "comment.block" },
    \\    "string": { "begin": "\"", "end": "\"", "name": "string.quoted.double",
    \\      "patterns": [ { "match": "\\\\.", "name": "constant.character.escape" },
    \\        { "match": "%", "name": "keyword.operator.format" },
    \\        { "begin": "#\\{", "end": "\\}", "name": "meta.interpolation",
    \\          "patterns": [ { "include": "$self" } ] } ] },
    \\    "heredoc": { "begin": "<<(\\w+)", "end": "^\\1$", "contentName": "string.unquoted.heredoc",
    \\      "beginCaptures": { "0": { "name": "keyword.other.heredoc" } } },
    \\    "operator": { "patterns": [ { "match": "=>|\\+|=", "name": "keyword.operator.t" },
    \\      { "match": "\\b(new|not)\\b", "name": "keyword.operator.$1.t" } ] }
    \\  } }
;

/// A language of text: quotes while a line begins with `>`, headings, and fenced blocks of code
/// in the language above, of one the tokeniser has not, and of any other.
const text_json =
    \\{ "scopeName": "text.q",
    \\  "patterns": [
    \\    { "begin": "(?:^|\\G)>\\s?", "while": "(?:^|\\G)>\\s?", "name": "markup.quote",
    \\      "patterns": [ { "include": "$self" } ] },
    \\    { "match": "(?:^|\\G)#+ .*$", "name": "markup.heading" },
    \\    { "begin": "^```t$", "end": "^```$", "patterns": [ { "include": "source.t" } ] },
    \\    { "begin": "^```z$", "end": "^```$", "name": "keyword.fence", "patterns": [ { "include": "source.z" } ] },
    \\    { "begin": "^```", "end": "^```$", "name": "comment.fence" },
    \\    { "begin": "^s: ", "end": "$", "patterns": [ { "include": "source.t#string" } ] }
    \\  ] }
;

const Fixture = struct {
    blocks: [2][]u8,
    entries: [2]grammar.Entry,
    languages: grammar.Languages,

    fn init(f: *Fixture, gpa: Allocator) !void {
        f.blocks = .{ try convert.blockOf(gpa, code_json), try convert.blockOf(gpa, text_json) };
        f.entries = .{
            .{ .scope = "source.t", .block = f.blocks[0] },
            .{ .scope = "text.q", .block = f.blocks[1] },
        };
        f.languages = .init(gpa, std.testing.io, &f.entries, .{
            .extensions = &.{ .{ ".q", "text.q" }, .{ ".t", "source.t" }, .{ ".z", "source.z" } },
        });
    }

    fn deinit(f: *Fixture, gpa: Allocator) void {
        f.languages.deinit();
        for (f.blocks) |b| gpa.free(b);
    }
};

/// The spans of each line of `text` by the grammar of `scope`, a line each: `case start-end`.
fn spansOf(gpa: Allocator, languages: *grammar.Languages, scope: []const u8, text: []const u8) ![]u8 {
    const g = (try languages.acquire(scope)).?;
    defer languages.release(g);
    var lines: tokenizer.Lines = .init(gpa, g, null);
    defer lines.deinit();
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var spans: std.ArrayList(tokenizer.Span) = .empty;
    defer spans.deinit(gpa);
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |line| {
        spans.clearRetainingCapacity();
        try lines.next(line, &spans);
        for (spans.items, 0..) |s, i| {
            if (i > 0) try out.writer.writeByte(' ');
            try out.writer.print("{t} {d}-{d}", .{ s.scope, s.start, s.end });
        }
        try out.writer.writeByte('\n');
    }
    return out.toOwnedSlice();
}

fn expectSpans(scope: []const u8, text: []const u8, expected: []const u8) !void {
    const gpa = std.testing.allocator;
    var f: Fixture = undefined;
    try f.init(gpa);
    defer f.deinit(gpa);
    const got = try spansOf(gpa, &f.languages, scope, text);
    defer gpa.free(got);
    try std.testing.expectEqualStrings(expected, got);
}

test "a line's matches, its captures and the rules left open on the line before give its spans" {
    try expectSpans("source.t",
        \\fn main /* a
        \\b */ 42 "x\"y"
        \\@string @foo
    ,
        \\keyword 0-2 function 3-7 comment 8-12
        \\comment 0-4 constant 5-7 string 8-10 constant 10-12 string 12-14
        \\string 0-7
        \\
    );
}

test "an end with a back-reference ends where its begin's word is" {
    try expectSpans("source.t",
        \\<<EOT
        \\fn x
        \\EOTX
        \\EOT
        \\fn y
    ,
        \\keyword 0-5
        \\string 0-4
        \\string 0-4
        \\
        \\keyword 0-2 function 3-4
        \\
    );
}

test "an operator that is a word is a keyword, and one that is a symbol makes no span, in a string too" {
    try expectSpans("source.t",
        \\new a => b + c = not d
        \\"a % b #{x + 1}"
    ,
        \\keyword 0-3 keyword 17-20
        \\string 0-3 string 4-11 string 12-13 constant 13-14 string 14-16
        \\
    );
}

test "\\G matches where the rule began, and an end tried last lets a pattern match first" {
    try expectSpans("source.t",
        \\do it now
        \\[a]]b] 1
        \\let a 1 b 22
    ,
        \\keyword 0-2 type 3-5
        \\constant 2-4 constant 7-8
        \\constant 6-7 constant 10-12
        \\
    );
}

test "a while holds as long as each line begins with it" {
    try expectSpans("text.q",
        \\> # quoted
        \\> plain
        \\after
        \\# heading
    ,
        \\quote 0-2 heading 2-10
        \\quote 0-7
        \\
        \\heading 0-9
        \\
    );
}

test "another grammar is included by its scope name, and its $base is the language's" {
    try expectSpans("text.q",
        \\```t
        \\fn f {
        \\# h
        \\}
        \\```
        \\s: "a"
    ,
        \\
        \\keyword 0-2 function 3-4
        \\heading 0-3
        \\
        \\
        \\string 3-6
        \\
    );
    // In its own files, the language's own root.
    try expectSpans("source.t",
        \\{
        \\# h 1
        \\}
    ,
        \\
        \\constant 4-5
        \\
        \\
    );
}

test "a rule whose patterns include only a grammar the tokeniser has not is left out" {
    try expectSpans("text.q",
        \\```z
        \\fn
        \\```
    ,
        \\comment 0-4
        \\comment 0-2
        \\comment 0-3
        \\
    );
}

test "a language is had once for each file tokenised at once, and kept" {
    const gpa = std.testing.allocator;
    var f: Fixture = undefined;
    try f.init(gpa);
    defer f.deinit(gpa);
    try std.testing.expectEqual(@as(?*grammar.Grammar, null), try f.languages.acquire("source.none"));
    const a = (try f.languages.acquire("source.t")).?;
    const b = (try f.languages.acquire("source.t")).?;
    try std.testing.expect(a != b);
    f.languages.release(a);
    try std.testing.expectEqual(a, (try f.languages.acquire("source.t")).?);
    f.languages.release(a);
    f.languages.release(b);
}

test "a file's grammar is its language's, by its name, or none" {
    const gpa = std.testing.allocator;
    var f: Fixture = undefined;
    try f.init(gpa);
    defer f.deinit(gpa);
    const g = (try f.languages.acquireFile("a/b.t", "")).?;
    defer f.languages.release(g);
    try std.testing.expectEqualStrings("source.t", g.scope);
    // A language the table names whose grammar the tokeniser has not, and a file of none.
    try std.testing.expectEqual(@as(?*grammar.Grammar, null), try f.languages.acquireFile("a.z", ""));
    try std.testing.expectEqual(@as(?*grammar.Grammar, null), try f.languages.acquireFile("a.txt", ""));
}

test "a regex Oniguruma doesn't compile is found, and an end with back-references is not tried" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const good = try convert.blockOf(arena, code_json);
    try std.testing.expectEqual(@as(?[]const u8, null), try grammar.badRegex(arena, try .init(good)));
    const bad = try convert.blockOf(arena,
        \\{ "scopeName": "source.bad", "patterns": [
        \\    { "begin": "<<(\\w+)", "end": "^\\1$" }, { "match": "a(b" } ] }
    );
    try std.testing.expectEqualStrings("a(b", (try grammar.badRegex(arena, try .init(bad))).?);
}

test "a long line is searched by each regex alone, and what one file found is not another's" {
    const gpa = std.testing.allocator;
    var f: Fixture = undefined;
    try f.init(gpa);
    defer f.deinit(gpa);
    const pad: [1100]u8 = @splat('x');
    const first = try spansOf(gpa, &f.languages, "source.t", pad ++ " fn a");
    defer gpa.free(first);
    try std.testing.expectEqualStrings("keyword 1101-1103 function 1104-1105\n", first);
    const second = try spansOf(gpa, &f.languages, "source.t", "fn b " ++ pad);
    defer gpa.free(second);
    try std.testing.expectEqualStrings("keyword 0-2 function 3-4\n", second);
}

test "a restart forgets the rules left open, as a file's first line" {
    const gpa = std.testing.allocator;
    var f: Fixture = undefined;
    try f.init(gpa);
    defer f.deinit(gpa);
    const g = (try f.languages.acquire("source.t")).?;
    defer f.languages.release(g);
    var lines: tokenizer.Lines = .init(gpa, g, null);
    defer lines.deinit();
    var spans: std.ArrayList(tokenizer.Span) = .empty;
    defer spans.deinit(gpa);
    try lines.next("/* open", &spans);
    spans.clearRetainingCapacity();
    try lines.next("fn a", &spans);
    try std.testing.expectEqual(1, spans.items.len);
    try std.testing.expectEqual(.comment, spans.items[0].scope);
    lines.restart();
    spans.clearRetainingCapacity();
    try lines.next("fn a", &spans);
    try std.testing.expectEqual(.keyword, spans.items[0].scope);
}

test "a file stops being tokenised at its deadline" {
    const gpa = std.testing.allocator;
    var f: Fixture = undefined;
    try f.init(gpa);
    defer f.deinit(gpa);
    const g = (try f.languages.acquire("source.t")).?;
    defer f.languages.release(g);
    const io = std.testing.io;
    const past = std.Io.Clock.Timestamp.now(io, .awake);
    var lines: tokenizer.Lines = .init(gpa, g, .{ .io = io, .at = past });
    defer lines.deinit();
    var spans: std.ArrayList(tokenizer.Span) = .empty;
    defer spans.deinit(gpa);
    const line = "1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20";
    try std.testing.expectError(error.OutOfTime, lines.next(line, &spans));
}
