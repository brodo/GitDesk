//! The tokeniser on the grammars the app ships, compared with vscode-textmate
//! (docs/adr/0288-the-diff-is-coloured-by-its-language.md): each file of `test/syntax/` is
//! tokenised by the grammar of its language, which its name gives, and each line's spans are
//! those the tokens vscode-textmate gave it make, kept beside the file as `<file>.tokens`, which
//! `zig build syntax-reference -Dvscode-textmate` writes with node. A token's case is that of the
//! innermost of its scopes that has one, as a span's is, and an operator's by its text; the
//! scopes that map to none are not compared, since a block drops them.

const std = @import("std");
const Allocator = std.mem.Allocator;
const syntax = @import("gitdesk_syntax");
const grammars = @import("gitdesk_grammars");
const samples = @import("syntax_samples").samples;

const Span = syntax.Span;

test "the tokeniser colours each file of test/syntax/ as vscode-textmate does" {
    const gpa = std.testing.allocator;
    var languages: syntax.Languages = .init(gpa, std.testing.io, &grammars.entries, grammars.table);
    defer languages.deinit();
    inline for (samples) |name| {
        const text = @embedFile("syntax/" ++ name);
        try expectSameSpans(gpa, &languages, name, text, @embedFile("syntax/" ++ name ++ ".tokens"));
    }
}

fn expectSameSpans(
    gpa: Allocator,
    languages: *syntax.Languages,
    name: []const u8,
    text: []const u8,
    tokens: []const u8,
) !void {
    var reference = std.mem.splitScalar(u8, tokens, '\n');
    const header = reference.next().?;
    const scope = header["scope ".len..];
    const first_line = text[0 .. std.mem.findScalar(u8, text, '\n') orelse text.len];
    const grammar = (try languages.acquireFile(name, first_line)) orelse {
        std.debug.print("{s}: no grammar\n", .{name});
        return error.TestUnexpectedResult;
    };
    defer languages.release(grammar);
    try std.testing.expectEqualStrings(scope, grammar.scope);

    var lines: syntax.Lines = .init(gpa, grammar, null);
    defer lines.deinit();
    var got: std.ArrayList(Span) = .empty;
    defer got.deinit(gpa);
    var expected: std.ArrayList(Span) = .empty;
    defer expected.deinit(gpa);
    var it = std.mem.splitScalar(u8, std.mem.trimEnd(u8, text, "\n"), '\n');
    var number: usize = 1;
    var differing: usize = 0;
    while (it.next()) |line| : (number += 1) {
        got.clearRetainingCapacity();
        expected.clearRetainingCapacity();
        try lines.next(line, &got);
        try spansOf(gpa, line, reference.next() orelse "", &expected);
        if (sameSpans(got.items, expected.items)) continue;
        differing += 1;
        if (differing <= 5) {
            std.debug.print("{s}:{d}: {s}\n  vscode-textmate: ", .{ name, number, line });
            printSpans(expected.items);
            std.debug.print("\n  tokeniser:       ", .{});
            printSpans(got.items);
            std.debug.print("\n", .{});
        }
    }
    if (differing > 0) {
        std.debug.print("{s}: {d} lines differ\n", .{ name, differing });
        return error.TestUnexpectedResult;
    }
}

/// The spans of vscode-textmate's tokens of a line: `start-end:scope scope ...`, apart by tabs.
fn spansOf(gpa: Allocator, line: []const u8, tokens: []const u8, spans: *std.ArrayList(Span)) !void {
    var it = std.mem.tokenizeScalar(u8, tokens, '\t');
    while (it.next()) |token| {
        const colon = std.mem.findScalar(u8, token, ':').?;
        const dash = std.mem.findScalar(u8, token[0..colon], '-').?;
        const start = try std.fmt.parseInt(u32, token[0..dash], 10);
        const end = @min(try std.fmt.parseInt(u32, token[dash + 1 .. colon], 10), @as(u32, @intCast(line.len)));
        if (end <= start) continue;
        const case = syntax.scopes.ofNames(token[colon + 1 ..]) orelse continue;
        const scope = case.spanOf(line[start..end]) orelse continue;
        if (spans.items.len > 0) {
            const last = &spans.items[spans.items.len - 1];
            if (last.end == start and last.scope == scope) {
                last.end = end;
                continue;
            }
        }
        try spans.append(gpa, .{ .start = start, .end = end, .scope = scope });
    }
}

fn sameSpans(a: []const Span, b: []const Span) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (x.start != y.start or x.end != y.end or x.scope != y.scope) return false;
    return true;
}

fn printSpans(spans: []const Span) void {
    for (spans) |s| std.debug.print("{t} {d}-{d} ", .{ s.scope, s.start, s.end });
}

test "an operator that is a word is a keyword, and one that is a symbol makes no span" {
    const gpa = std.testing.allocator;
    var languages: syntax.Languages = .init(gpa, std.testing.io, &grammars.entries, grammars.table);
    defer languages.deinit();
    const cases = [_]struct { []const u8, []const u8, []const []const u8, []const []const u8 }{
        .{
            "source.ts",
            "let f = (a) => typeof a + new Date(a);",
            &.{ "typeof", "new" },
            &.{ "=", "=>", "+" },
        },
        .{ "source.python", "x = a + 1 and not b", &.{ "and", "not" }, &.{ "=", "+" } },
    };
    for (cases) |c| {
        const g = (try languages.acquire(c[0])).?;
        defer languages.release(g);
        var lines: syntax.Lines = .init(gpa, g, null);
        defer lines.deinit();
        var spans: std.ArrayList(Span) = .empty;
        defer spans.deinit(gpa);
        const line = c[1];
        try lines.next(line, &spans);
        for (c[2]) |word| {
            const at: u32 = @intCast(std.mem.find(u8, line, word).?);
            const span = for (spans.items) |s| {
                if (s.start <= at and at < s.end) break s;
            } else return error.TestUnexpectedResult;
            try std.testing.expectEqual(syntax.SyntaxScope.keyword, span.scope);
        }
        for (c[3]) |symbol| {
            var from: usize = 0;
            while (std.mem.findPos(u8, line, from, symbol)) |at| : (from = at + symbol.len) {
                for (spans.items) |s| if (s.start < at + symbol.len and at < s.end) {
                    std.debug.print("{s}: {s} at {d} in a {t} span\n", .{ c[0], symbol, at, s.scope });
                    return error.TestUnexpectedResult;
                };
            }
        }
    }
}

test "each grammar shipped unpacks to a block the tokeniser reads" {
    const gpa = std.testing.allocator;
    var languages: syntax.Languages = .init(gpa, std.testing.io, &grammars.entries, grammars.table);
    defer languages.deinit();
    for (grammars.entries) |entry| {
        const g = (try languages.acquire(entry.scope)).?;
        languages.release(g);
    }
}

test "a file's language is known by its name and extension, else by its first line" {
    const t = &grammars.table;
    const cases = [_]struct { []const u8, []const u8, ?[]const u8 }{
        .{ "src/app.ts", "", "source.ts" },
        .{ "lib/a.cc", "", "source.cpp" },
        .{ "include/a.h", "", "source.c" },
        .{ "README.md", "", "text.html.markdown" },
        .{ "index.html", "", "text.html.basic" },
        .{ ".github/workflows/ci.yml", "", "source.yaml" },
        .{ "Cargo.toml", "", "source.toml" },
        .{ "Makefile", "", "source.makefile" },
        .{ "Dockerfile", "", "source.dockerfile" },
        .{ "build.zig", "", "source.zig" },
        .{ "a.swift", "", "source.swift" },
        .{ "bin/tool", "#!/usr/bin/env python3", "source.python" },
        .{ "bin/tool", "#!/bin/bash", "source.shell" },
        .{ "bin/tool", "#!/usr/bin/env node", "source.js" },
        .{ "data", "<?xml version=\"1.0\"?>", "text.xml" },
        .{ "notes.txt", "plain", null },
    };
    for (cases) |c| {
        const got = t.scopeOf(c[0], c[1]);
        if (c[2]) |want| {
            std.testing.expectEqualStrings(want, got orelse "(none)") catch |err| {
                std.debug.print("{s}\n", .{c[0]});
                return err;
            };
        } else try std.testing.expectEqual(@as(?[]const u8, null), got);
    }
}
