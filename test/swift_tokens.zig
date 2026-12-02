//! A tokenizer of Swift, as much of it as the check of the macOS shell's layer reads
//! (test/swift_layer_test.zig): identifiers, numbers, operators, punctuation, attributes
//! (`@objc`), directives (`#selector`, `#if`) and string literals, the single-line, the
//! multi-line and the raw ones with their interpolations. Comments and white space are no tokens.
//! A string literal is one token; `segments` splits it into the text it says, as written, and
//! the source of each interpolation, which is tokenized again where it is checked.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Kind = enum { identifier, number, string, regex, operator, punctuation, attribute, directive };

pub const Token = struct {
    kind: Kind,
    /// The bytes of the token in the source: of a string, from its first `#` or quote to its last.
    text: []const u8,
    /// The line it starts on, from 1.
    line: u32,

    pub fn is(token: Token, kind: Kind, text: []const u8) bool {
        return token.kind == kind and std.mem.eql(u8, token.text, text);
    }
};

pub const Error = error{ UnterminatedString, UnterminatedComment, UnterminatedInterpolation } || Allocator.Error;

/// The tokens of `source`, whose first line is `first_line`.
pub fn tokenize(a: Allocator, source: []const u8, first_line: u32) Error![]const Token {
    var out: std.ArrayList(Token) = .empty;
    var line = first_line;
    var i: usize = 0;
    while (i < source.len) {
        const c = source[i];
        const start = i;
        const at = line;
        if (c == '\n') {
            line += 1;
            i += 1;
            continue;
        }
        if (c == ' ' or c == '\t' or c == '\r') {
            i += 1;
            continue;
        }
        if (std.mem.startsWith(u8, source[i..], "//")) {
            while (i < source.len and source[i] != '\n') i += 1;
            continue;
        }
        if (std.mem.startsWith(u8, source[i..], "/*")) {
            i = try skipComment(source, i, &line);
            continue;
        }
        const kind: Kind = kind: {
            if (c == '"' or (c == '#' and opensString(source, i))) {
                i = try skipString(source, i, &line);
                break :kind .string;
            }
            if (regexEnd(out.items, source, i)) |end| {
                line += @intCast(std.mem.count(u8, source[i..end], "\n"));
                i = end;
                break :kind .regex;
            }
            if (c == '#' or c == '@') {
                i += 1;
                while (i < source.len and isIdentifier(source[i])) i += 1;
                break :kind if (c == '#') .directive else .attribute;
            }
            if (c == '`') {
                i += 1;
                while (i < source.len and source[i] != '`' and source[i] != '\n') i += 1;
                if (i < source.len and source[i] == '`') i += 1;
                break :kind .identifier;
            }
            if (isIdentifierStart(c)) {
                while (i < source.len and isIdentifier(source[i])) i += 1;
                break :kind .identifier;
            }
            if (std.ascii.isDigit(c)) {
                while (i < source.len and (isIdentifier(source[i]) or
                    (source[i] == '.' and i + 1 < source.len and std.ascii.isDigit(source[i + 1])))) i += 1;
                break :kind .number;
            }
            if (std.mem.startsWith(u8, source[i..], "...") or std.mem.startsWith(u8, source[i..], "..<")) {
                i += 3;
                break :kind .operator;
            }
            if (isOperator(c)) {
                while (i < source.len and isOperator(source[i]) and
                    !std.mem.startsWith(u8, source[i..], "//") and !std.mem.startsWith(u8, source[i..], "/*")) i += 1;
                break :kind .operator;
            }
            i += 1;
            break :kind .punctuation;
        };
        try out.append(a, .{ .kind = kind, .text = source[start..i], .line = at });
    }
    return out.items;
}

/// A part of a string literal: the text it says, as written, escapes and all, or the source of
/// an interpolation, without its `\(` and `)`.
pub const Segment = struct {
    kind: enum { text, interpolation },
    text: []const u8,
    line: u32,
};

/// The parts of the string literal `token`, in their order; a literal with no text has none.
pub fn segments(a: Allocator, token: Token) Error![]const Segment {
    std.debug.assert(token.kind == .string);
    const s = token.text;
    var line = token.line;
    var hashes: usize = 0;
    while (s[hashes] == '#') hashes += 1;
    const multi = std.mem.startsWith(u8, s[hashes..], "\"\"\"");
    const quotes: usize = if (multi) 3 else 1;
    var i = hashes + quotes;
    const end = s.len - quotes - hashes;
    // A multi-line literal starts on the line after its quotes.
    if (multi) {
        while (i < end and s[i] != '\n') i += 1;
        if (i < end) {
            i += 1;
            line += 1;
        }
    }
    var out: std.ArrayList(Segment) = .empty;
    var text_start = i;
    var text_line = line;
    while (i < end) {
        if (s[i] == '\\' and escapes(s, i, hashes)) {
            const after = i + 1 + hashes;
            if (after < end and s[after] == '(') {
                if (i > text_start) try out.append(a, .{ .kind = .text, .text = s[text_start..i], .line = text_line });
                const inner_line = line;
                const close = try skipInterpolation(s, after, &line);
                try out.append(a, .{ .kind = .interpolation, .text = s[after + 1 .. close - 1], .line = inner_line });
                i = close;
                text_start = i;
                text_line = line;
                continue;
            }
            i = after + 1;
            if (after < end and s[after] == '\n') line += 1;
            continue;
        }
        if (s[i] == '\n') line += 1;
        i += 1;
    }
    if (end > text_start) try out.append(a, .{ .kind = .text, .text = s[text_start..end], .line = text_line });
    return out.items;
}

fn isIdentifierStart(c: u8) bool {
    return std.ascii.isAlphabetic(c) or c == '_' or c == '$' or c >= 0x80;
}

fn isIdentifier(c: u8) bool {
    return isIdentifierStart(c) or std.ascii.isDigit(c);
}

fn isOperator(c: u8) bool {
    return std.mem.indexOfScalar(u8, "=-+!*%<>&|^~?/", c) != null;
}

/// The index after the regex literal that starts at `i`, if one does: `#/…/#`, which may run
/// over lines, with its hashes, or `/…/` where an expression begins, after `(`, `[`, `{`, `,`,
/// `:`, `=` or another operator, `return` or `case`, on one line and neither beginning nor
/// ending with a space, as Swift reads it. A `/` elsewhere divides.
fn regexEnd(before: []const Token, source: []const u8, i: usize) ?usize {
    var hashes: usize = 0;
    while (i + hashes < source.len and source[i + hashes] == '#') hashes += 1;
    if (i + hashes >= source.len or source[i + hashes] != '/') return null;
    var j = i + hashes + 1;
    if (hashes == 0) {
        if (j >= source.len or std.mem.indexOfScalar(u8, " /*=", source[j]) != null) return null;
        if (before.len != 0) {
            const last = before[before.len - 1];
            const starts = switch (last.kind) {
                .operator => true,
                .punctuation => std.mem.indexOfScalar(u8, "([{,:;", last.text[0]) != null,
                .identifier => std.mem.eql(u8, last.text, "return") or std.mem.eql(u8, last.text, "case"),
                else => false,
            };
            if (!starts) return null;
        }
    }
    while (j < source.len) : (j += 1) {
        const c = source[j];
        if (c == '\\') {
            j += 1;
            continue;
        }
        if (c == '\n' and hashes == 0) return null;
        if (c == '/' and closesWith(source, j + 1, hashes)) {
            if (hashes == 0 and source[j - 1] == ' ') return null;
            return j + 1 + hashes;
        }
    }
    return null;
}

/// Whether the `#` at `i` opens a raw string: `#"`, `##"` and so on.
fn opensString(source: []const u8, i: usize) bool {
    var j = i;
    while (j < source.len and source[j] == '#') j += 1;
    return j < source.len and source[j] == '"';
}

/// Whether the backslash at `i` escapes, in a literal of `hashes` hashes: it is followed by them.
fn escapes(s: []const u8, i: usize, hashes: usize) bool {
    if (i + 1 + hashes > s.len) return false;
    for (s[i + 1 .. i + 1 + hashes]) |c| if (c != '#') return false;
    return true;
}

/// The index after the block comment at `i`, which may hold others.
fn skipComment(source: []const u8, at: usize, line: *u32) Error!usize {
    var depth: usize = 0;
    var i = at;
    while (i < source.len) {
        if (std.mem.startsWith(u8, source[i..], "/*")) {
            depth += 1;
            i += 2;
        } else if (std.mem.startsWith(u8, source[i..], "*/")) {
            depth -= 1;
            i += 2;
            if (depth == 0) return i;
        } else {
            if (source[i] == '\n') line.* += 1;
            i += 1;
        }
    }
    return error.UnterminatedComment;
}

/// The index after the string literal that starts at `at`, with its `#`s.
fn skipString(source: []const u8, at: usize, line: *u32) Error!usize {
    var hashes: usize = 0;
    while (source[at + hashes] == '#') hashes += 1;
    const multi = std.mem.startsWith(u8, source[at + hashes ..], "\"\"\"");
    const quotes: usize = if (multi) 3 else 1;
    var i = at + hashes + quotes;
    while (i < source.len) {
        const c = source[i];
        if (c == '\\' and escapes(source, i, hashes)) {
            const after = i + 1 + hashes;
            if (after < source.len and source[after] == '(') {
                i = try skipInterpolation(source, after, line);
                continue;
            }
            if (after < source.len and source[after] == '\n') line.* += 1;
            i = after + 1;
            continue;
        }
        if (c == '\n') {
            if (!multi) return error.UnterminatedString;
            line.* += 1;
        }
        if (c == '"' and std.mem.startsWith(u8, source[i..], if (multi) "\"\"\"" else "\"") and
            closesWith(source, i + quotes, hashes)) return i + quotes + hashes;
        i += 1;
    }
    return error.UnterminatedString;
}

fn closesWith(source: []const u8, i: usize, hashes: usize) bool {
    if (i + hashes > source.len) return false;
    for (source[i .. i + hashes]) |c| if (c != '#') return false;
    return true;
}

/// The index after the `)` that closes the interpolation whose `(` is at `at`; its source may
/// hold parentheses, strings and comments.
fn skipInterpolation(source: []const u8, at: usize, line: *u32) Error!usize {
    var depth: usize = 0;
    var i = at;
    while (i < source.len) {
        const c = source[i];
        if (c == '"' or (c == '#' and opensString(source, i))) {
            i = try skipString(source, i, line);
            continue;
        }
        if (std.mem.startsWith(u8, source[i..], "/*")) {
            i = try skipComment(source, i, line);
            continue;
        }
        if (c == '\n') line.* += 1;
        if (c == '(') depth += 1;
        if (c == ')') {
            depth -= 1;
            if (depth == 0) return i + 1;
        }
        i += 1;
    }
    return error.UnterminatedInterpolation;
}

// ---- tests ----

const testing = std.testing;

fn expectTokens(source: []const u8, expected: []const struct { Kind, []const u8, u32 }) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const tokens = try tokenize(arena.allocator(), source, 1);
    try testing.expectEqual(expected.len, tokens.len);
    for (expected, tokens) |e, token| {
        try testing.expectEqual(e[0], token.kind);
        try testing.expectEqualStrings(e[1], token.text);
        try testing.expectEqual(e[2], token.line);
    }
}

fn expectSegments(source: []const u8, expected: []const struct { []const u8, []const u8, u32 }) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const tokens = try tokenize(arena.allocator(), source, 1);
    try testing.expectEqual(1, tokens.len);
    const parts = try segments(arena.allocator(), tokens[0]);
    try testing.expectEqual(expected.len, parts.len);
    for (expected, parts) |e, part| {
        try testing.expectEqualStrings(e[0], @tagName(part.kind));
        try testing.expectEqualStrings(e[1], part.text);
        try testing.expectEqual(e[2], part.line);
    }
}

test "identifiers, operators, punctuation, attributes and directives" {
    try expectTokens("@objc func go(_ x: Int?) -> Bool { x == 1 ... 2 }\n#selector(go)", &.{
        .{ .attribute, "@objc", 1 }, .{ .identifier, "func", 1 },     .{ .identifier, "go", 1 },
        .{ .punctuation, "(", 1 },   .{ .identifier, "_", 1 },        .{ .identifier, "x", 1 },
        .{ .punctuation, ":", 1 },   .{ .identifier, "Int", 1 },      .{ .operator, "?", 1 },
        .{ .punctuation, ")", 1 },   .{ .operator, "->", 1 },         .{ .identifier, "Bool", 1 },
        .{ .punctuation, "{", 1 },   .{ .identifier, "x", 1 },        .{ .operator, "==", 1 },
        .{ .number, "1", 1 },        .{ .operator, "...", 1 },        .{ .number, "2", 1 },
        .{ .punctuation, "}", 1 },   .{ .directive, "#selector", 2 }, .{ .punctuation, "(", 2 },
        .{ .identifier, "go", 2 },   .{ .punctuation, ")", 2 },
    });
}

test "comments are no tokens, and a block comment holds others" {
    try expectTokens("a // \"not a string\"\n/* one /* two */ \"still\" */ b /**/ c", &.{
        .{ .identifier, "a", 1 },
        .{ .identifier, "b", 2 },
        .{ .identifier, "c", 2 },
    });
    try expectTokens("x = y/z // over", &.{
        .{ .identifier, "x", 1 }, .{ .operator, "=", 1 },   .{ .identifier, "y", 1 },
        .{ .operator, "/", 1 },   .{ .identifier, "z", 1 },
    });
}

test "a string with escapes ends at its unescaped quote" {
    try expectTokens(
        \\f("say \"hi\" \\", "\u{2026}") "a"
    , &.{
        .{ .identifier, "f", 1 },
        .{ .punctuation, "(", 1 },
        .{ .string, "\"say \\\"hi\\\" \\\\\"", 1 },
        .{ .punctuation, ",", 1 },
        .{ .string, "\"\\u{2026}\"", 1 },
        .{ .punctuation, ")", 1 },
        .{ .string, "\"a\"", 1 },
    });
    try expectSegments("\"say \\\"hi\\\"\"", &.{.{ "text", "say \\\"hi\\\"", 1 }});
    try expectSegments("\"\"", &.{});
}

test "a multi-line string runs over its lines, and the tokens after it count them" {
    const source =
        \\let s = """
        \\    One "quoted" line
        \\    and \(two)
        \\    """
        \\next
    ;
    try expectTokens(source, &.{
        .{ .identifier, "let", 1 },
        .{ .identifier, "s", 1 },
        .{ .operator, "=", 1 },
        .{ .string, source[8 .. source.len - 5], 1 },
        .{ .identifier, "next", 5 },
    });
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const tokens = try tokenize(arena.allocator(), source, 1);
    const parts = try segments(arena.allocator(), tokens[3]);
    try testing.expectEqual(3, parts.len);
    try testing.expectEqualStrings("    One \"quoted\" line\n    and ", parts[0].text);
    try testing.expectEqual(2, parts[0].line);
    try testing.expectEqualStrings("two", parts[1].text);
    try testing.expectEqual(3, parts[1].line);
}

test "a raw string ends at its quote with its hashes, and interpolates with them" {
    try expectTokens(
        \\#"a "b" \(c) \#(d)"# ##"x"#y"## z
    , &.{
        .{ .string, "#\"a \"b\" \\(c) \\#(d)\"#", 1 },
        .{ .string, "##\"x\"#y\"##", 1 },
        .{ .identifier, "z", 1 },
    });
    try expectSegments(
        \\#"a \(c) \#(d)!"#
    , &.{
        .{ "text", "a \\(c) ", 1 },
        .{ "interpolation", "d", 1 },
        .{ "text", "!", 1 },
    });
}

test "an interpolation may hold parentheses, strings with their own, and comments" {
    const source =
        \\"n: \(count(of: ")", "\(x ? "a)" : f(y))") /* ) */) files"
    ;
    try expectTokens(source, &.{.{ .string, source, 1 }});
    try expectSegments(source, &.{
        .{ "text", "n: ", 1 },
        .{ "interpolation", "count(of: \")\", \"\\(x ? \"a)\" : f(y))\") /* ) */", 1 },
        .{ "text", " files", 1 },
    });
}

test "a regex literal is one token where an expression begins, and a slash elsewhere divides" {
    try expectTokens(
        \\let r = /"(a|b)" \/ c/, n = x/y
        \\let e = #/
        \\  "x" / y
        \\/#
    , &.{
        .{ .identifier, "let", 1 },          .{ .identifier, "r", 1 },              .{ .operator, "=", 1 },
        .{ .regex, "/\"(a|b)\" \\/ c/", 1 }, .{ .punctuation, ",", 1 },             .{ .identifier, "n", 1 },
        .{ .operator, "=", 1 },              .{ .identifier, "x", 1 },              .{ .operator, "/", 1 },
        .{ .identifier, "y", 1 },            .{ .identifier, "let", 2 },            .{ .identifier, "e", 2 },
        .{ .operator, "=", 2 },              .{ .regex, "#/\n  \"x\" / y\n/#", 2 },
    });
    try expectTokens("a = b / c / d", &.{
        .{ .identifier, "a", 1 }, .{ .operator, "=", 1 }, .{ .identifier, "b", 1 }, .{ .operator, "/", 1 },
        .{ .identifier, "c", 1 }, .{ .operator, "/", 1 }, .{ .identifier, "d", 1 },
    });
}

test "a string or a comment left open is an error" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expectError(error.UnterminatedString, tokenize(arena.allocator(), "\"open\nx", 1));
    try testing.expectError(error.UnterminatedComment, tokenize(arena.allocator(), "/* /* */", 1));
    try testing.expectError(error.UnterminatedInterpolation, tokenize(arena.allocator(), "\"\\(a", 1));
}
