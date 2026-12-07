//! A grammar's scope names: the `Case` each maps to, and the names a match's captures fill in.
//! The converter maps each name that has no capture in it once, so a block holds the case; a
//! name with captures is filled in and mapped as a line is tokenised. A token's case gives its
//! span's `SyntaxScope` by its text (docs/adr/0288-the-diff-is-coloured-by-its-language.md,
//! decision 6).

const std = @import("std");
const Allocator = std.mem.Allocator;
pub const SyntaxScope = @import("gitdesk_machine").types.SyntaxScope;

/// The case of a scope as a block and the tokeniser keep it: a `SyntaxScope`, or an operator,
/// which is a keyword where its text is a word, `new` and `typeof`, `and` and `not`, and makes no
/// span where it is a symbol, `+` and `=>`. Its text alone tells them apart: grammars name a
/// word's scope in too many ways, `keyword.operator.new`, `keyword.operator.expression.typeof`,
/// `keyword.operator.logical.python`, `keyword.operator.wordlike`.
pub const Case = enum {
    keyword,
    string,
    comment,
    type,
    function,
    constant,
    property,
    attribute,
    tag,
    link,
    heading,
    quote,
    operator,

    comptime {
        const names = @typeInfo(SyntaxScope).@"enum".field_names;
        for (names, @typeInfo(Case).@"enum".field_names[0..names.len]) |a, b| {
            if (!std.mem.eql(u8, a, b)) @compileError("Case lists SyntaxScope's cases in its order");
        }
    }

    /// The case of a span of `text`, the bytes of one token, or null where it makes none.
    pub fn spanOf(case: Case, text: []const u8) ?SyntaxScope {
        if (case == .operator) {
            return if (text.len > 0 and std.ascii.isAlphabetic(text[0])) .keyword else null;
        }
        return @fromBackingInt(@backingInt(case));
    }
};

/// The names GitHub's themes colour by, and the case of each. A scope begins with a name where
/// its parts, split at the dots, begin with the name's: `constant.numeric` with `constant`, and
/// `constants` not. The first name a scope begins with gives its case.
pub const table = [_]struct { []const u8, Case }{
    .{ "comment", .comment },
    .{ "keyword.operator", .operator },
    .{ "keyword", .keyword },
    // JavaScript's and TypeScript's `=>`.
    .{ "storage.type.function.arrow", .operator },
    .{ "storage.type", .keyword },
    .{ "storage.modifier", .keyword },
    .{ "string", .string },
    .{ "entity.name.function", .function },
    .{ "support.function", .function },
    .{ "entity.name.type", .type },
    .{ "entity.name.class", .type },
    .{ "support.type", .type },
    .{ "support.class", .type },
    .{ "constant", .constant },
    .{ "variable.language", .constant },
    .{ "variable.other.constant", .constant },
    .{ "variable.other.property", .property },
    .{ "meta.object-literal.key", .property },
    .{ "entity.other.attribute-name", .attribute },
    .{ "entity.name.tag", .tag },
    .{ "markup.underline.link", .link },
    .{ "markup.heading", .heading },
    .{ "markup.quote", .quote },
};

/// The case of one scope, or null where it begins with no name of the table.
pub fn of(scope: []const u8) ?Case {
    for (table) |entry| {
        const name = entry[0];
        if (!std.mem.startsWith(u8, scope, name)) continue;
        if (scope.len == name.len or scope[name.len] == '.') return entry[1];
    }
    return null;
}

/// The case of a rule's name, which may name several scopes apart by spaces, the innermost last:
/// that of the innermost that has one.
pub fn ofNames(names: []const u8) ?Case {
    var found: ?Case = null;
    var it = std.mem.tokenizeScalar(u8, names, ' ');
    while (it.next()) |scope| {
        if (of(scope)) |case| found = case;
    }
    return found;
}

/// Where a group of a match begins and ends in its line, -1 for a group that took part in none.
pub const Capture = struct { start: i32, end: i32 };

/// The text of a group of a match.
pub fn captureText(line: []const u8, capture: Capture) []const u8 {
    if (capture.start < 0 or capture.end <= capture.start) return "";
    return line[@intCast(capture.start)..@intCast(capture.end)];
}

/// Whether a name holds a capture, `$1` or `${1:/downcase}` and `${1:/upcase}`, which a match
/// fills in.
pub fn hasCaptures(name: []const u8) bool {
    var i: usize = 0;
    while (i + 1 < name.len) : (i += 1) {
        if (name[i] != '$') continue;
        if (std.ascii.isDigit(name[i + 1])) return true;
        if (command(name[i..]) != null) return true;
    }
    return false;
}

const Command = struct { index: usize, len: usize, case: enum { down, up } };

/// `${N:/downcase}` or `${N:/upcase}` at the start of `s`.
fn command(s: []const u8) ?Command {
    if (s.len < 4 or s[0] != '$' or s[1] != '{') return null;
    var j: usize = 2;
    while (j < s.len and std.ascii.isDigit(s[j])) j += 1;
    if (j == 2) return null;
    const index = std.fmt.parseInt(usize, s[2..j], 10) catch return null;
    const rest = s[j..];
    if (std.mem.startsWith(u8, rest, ":/downcase}")) return .{ .index = index, .len = j + 11, .case = .down };
    if (std.mem.startsWith(u8, rest, ":/upcase}")) return .{ .index = index, .len = j + 9, .case = .up };
    return null;
}

/// A name with each capture filled in by the text of its group, without the dots it begins with;
/// a capture of a group the match has none of stays as it is.
pub fn fillCaptures(arena: Allocator, name: []const u8, line: []const u8, captures: []const Capture) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < name.len) {
        if (name[i] == '$' and i + 1 < name.len and std.ascii.isDigit(name[i + 1])) {
            var j = i + 1;
            while (j < name.len and std.ascii.isDigit(name[j])) j += 1;
            const n = std.fmt.parseInt(usize, name[i + 1 .. j], 10) catch std.math.maxInt(usize);
            if (n < captures.len) {
                try out.appendSlice(arena, trimDots(captureText(line, captures[n])));
            } else {
                try out.appendSlice(arena, name[i..j]);
            }
            i = j;
        } else if (command(name[i..])) |cmd| {
            if (cmd.index < captures.len) {
                for (trimDots(captureText(line, captures[cmd.index]))) |c| {
                    try out.append(arena, if (cmd.case == .down) std.ascii.toLower(c) else std.ascii.toUpper(c));
                }
            } else {
                try out.appendSlice(arena, name[i .. i + cmd.len]);
            }
            i += cmd.len;
        } else {
            try out.append(arena, name[i]);
            i += 1;
        }
    }
    return out.items;
}

fn trimDots(s: []const u8) []const u8 {
    var r = s;
    while (r.len > 0 and r[0] == '.') r = r[1..];
    return r;
}

test "a scope maps by the parts its name begins with" {
    try std.testing.expectEqual(Case.constant, of("constant.numeric.decimal.ts").?);
    try std.testing.expectEqual(Case.keyword, of("storage.type.function.ts").?);
    try std.testing.expectEqual(Case.type, of("support.type.primitive").?);
    try std.testing.expectEqual(Case.property, of("meta.object-literal.key").?);
    try std.testing.expectEqual(Case.keyword, of("keyword.control.flow.ts").?);
    try std.testing.expectEqual(Case.operator, of("keyword.operator.arithmetic.python").?);
    try std.testing.expectEqual(Case.keyword, of("keyword.operators").?);
    try std.testing.expectEqual(Case.operator, of("storage.type.function.arrow.ts").?);
    try std.testing.expectEqual(@as(?Case, null), of("constants"));
    try std.testing.expectEqual(@as(?Case, null), of("storage.typed"));
    try std.testing.expectEqual(@as(?Case, null), of("variable.other.readwrite"));
    try std.testing.expectEqual(@as(?Case, null), of("punctuation.definition.string.begin"));
}

test "of names apart by spaces, the innermost that maps gives the case" {
    try std.testing.expectEqual(Case.string, ofNames("comment.block string.quoted meta.embedded").?);
    try std.testing.expectEqual(Case.operator, ofNames("string.quoted keyword.operator.quantifier").?);
    try std.testing.expectEqual(@as(?Case, null), ofNames("meta.block source.js"));
}

test "an operator is a keyword where it is a word, and no span where it is a symbol" {
    try std.testing.expectEqual(SyntaxScope.keyword, Case.operator.spanOf("typeof").?);
    try std.testing.expectEqual(SyntaxScope.keyword, Case.operator.spanOf("not").?);
    try std.testing.expectEqual(@as(?SyntaxScope, null), Case.operator.spanOf("+"));
    try std.testing.expectEqual(@as(?SyntaxScope, null), Case.operator.spanOf("=>"));
    try std.testing.expectEqual(SyntaxScope.string, Case.string.spanOf("+").?);
}

test "a name's captures are filled in by its groups' text" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const line = "fn .Main";
    const groups = [_]Capture{ .{ .start = 0, .end = 8 }, .{ .start = 3, .end = 8 } };
    try std.testing.expect(hasCaptures("entity.name.$1"));
    try std.testing.expect(hasCaptures("x.${1:/downcase}"));
    try std.testing.expect(!hasCaptures("string.$x"));
    const a = arena.allocator();
    try std.testing.expectEqualStrings("entity.name.Main", try fillCaptures(a, "entity.name.$1", line, &groups));
    try std.testing.expectEqualStrings("x.main.y", try fillCaptures(a, "x.${1:/downcase}.y", line, &groups));
    try std.testing.expectEqualStrings("x.MAIN", try fillCaptures(a, "x.${1:/upcase}", line, &groups));
    try std.testing.expectEqualStrings("x.$5", try fillCaptures(a, "x.$5", line, &groups));
}
