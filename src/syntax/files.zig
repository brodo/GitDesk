//! A file's language, as the scope name of its grammar: by the file's whole name, else by the end
//! of its name from a dot, else by its first line, a `#!` that names an interpreter or `<?xml`,
//! as GitHub Desktop knows a file's language by its name and extension and then by its first line
//! (`app/src/highlighter/index.ts` in `desktop/desktop`). The build writes the table from
//! linguist's `languages.yml` (`tools/grammars.zig`;
//! docs/adr/0288-the-diff-is-coloured-by-its-language.md, decision 4).

const std = @import("std");

/// The names a language is known by, each with the scope name of its grammar.
pub const Table = struct {
    /// Whole file names, `makefile`.
    names: []const Pair = &.{},
    /// The ends of file names from a dot, `.ts` and `.blade.php`.
    extensions: []const Pair = &.{},
    /// The programs a `#!` line names, `python3`.
    interpreters: []const Pair = &.{},
    /// The grammar of a file whose first line begins with `<?xml`.
    xml: ?[]const u8 = null,

    /// A name in lower case, and a grammar's scope name. Each list is sorted by name.
    pub const Pair = struct { []const u8, []const u8 };

    /// The scope name of the grammar of the file at `path`, whose first line, without its line
    /// break, is `first_line`; null where the table names none. Case doesn't matter.
    pub fn scopeOf(t: *const Table, path: []const u8, first_line: []const u8) ?[]const u8 {
        const base = if (std.mem.findScalarLast(u8, path, '/')) |slash| path[slash + 1 ..] else path;
        if (find(t.names, base)) |scope| return scope;
        // The longest end of the name first: `.blade.php` before `.php`. A name that begins with
        // a dot is no extension.
        var i: usize = 1;
        while (i < base.len) : (i += 1) {
            if (base[i] != '.') continue;
            if (find(t.extensions, base[i..])) |scope| return scope;
        }
        if (std.mem.startsWith(u8, first_line, "<?xml")) return t.xml;
        const program = interpreter(first_line) orelse return null;
        if (find(t.interpreters, program)) |scope| return scope;
        // `perl5.36` and `python3.12` as `perl` and `python3` would be.
        const unversioned = std.mem.trimEnd(u8, program, "0123456789.");
        if (unversioned.len > 0 and unversioned.len < program.len) {
            if (find(t.interpreters, unversioned)) |scope| return scope;
        }
        return null;
    }

    fn find(pairs: []const Pair, name: []const u8) ?[]const u8 {
        const i = std.sort.binarySearch(Pair, pairs, name, orderOf) orelse return null;
        return pairs[i][1];
    }

    fn orderOf(name: []const u8, pair: Pair) std.math.Order {
        return std.ascii.orderIgnoreCase(name, pair[0]);
    }
};

/// The program a `#!` line names, as linguist reads it (`lib/linguist/shebang.rb`): the last part
/// of its path, or what `env` runs after its options and its variables, without a version
/// `.N` at its end.
pub fn interpreter(first_line: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, first_line, "#!")) return null;
    var words = std.mem.tokenizeAny(u8, first_line[2..], " \t");
    const path = words.next() orelse return null;
    var program = if (std.mem.findScalarLast(u8, path, '/')) |slash| path[slash + 1 ..] else path;
    if (std.mem.eql(u8, program, "env")) {
        program = while (words.next()) |word| {
            if (word[0] == '-' or std.mem.findScalar(u8, word, '=') != null) continue;
            break word;
        } else return null;
    }
    // `python2.7` as `python2`.
    if (std.mem.findScalarLast(u8, program, '.')) |dot| {
        const version = program[dot + 1 ..];
        if (version.len > 0 and for (version) |c| {
            if (!std.ascii.isDigit(c)) break false;
        } else true) program = program[0..dot];
    }
    return if (program.len == 0) null else program;
}

const test_table: Table = .{
    .names = &.{ .{ "cmakelists.txt", "source.cmake" }, .{ "makefile", "source.makefile" } },
    .extensions = &.{
        .{ ".blade.php", "text.html.php.blade" },
        .{ ".h", "source.c" },
        .{ ".php", "source.php" },
        .{ ".ts", "source.ts" },
    },
    .interpreters = &.{ .{ "node", "source.js" }, .{ "perl", "source.perl" }, .{ "python3", "source.python" } },
    .xml = "text.xml",
};

test "a file's language is known by its name, then its extension, then its first line" {
    const t = &test_table;
    try std.testing.expectEqualStrings("source.ts", t.scopeOf("src/a.ts", "#!/usr/bin/env perl").?);
    try std.testing.expectEqualStrings("source.ts", t.scopeOf("A.TS", "").?);
    try std.testing.expectEqualStrings("source.cmake", t.scopeOf("lib/CMakeLists.txt", "").?);
    try std.testing.expectEqualStrings("source.makefile", t.scopeOf("Makefile", "").?);
    try std.testing.expectEqualStrings("text.html.php.blade", t.scopeOf("v/x.blade.php", "").?);
    try std.testing.expectEqualStrings("source.php", t.scopeOf("x.php", "").?);
    try std.testing.expectEqualStrings("source.c", t.scopeOf("x.y.h", "").?);
    try std.testing.expectEqualStrings("text.xml", t.scopeOf("data", "<?xml version=\"1.0\"?>").?);
    try std.testing.expectEqualStrings("source.js", t.scopeOf("bin/run", "#!/usr/bin/env -S node --flag").?);
    try std.testing.expectEqualStrings("source.python", t.scopeOf("run", "#! /usr/bin/python3.12").?);
    try std.testing.expectEqualStrings("source.perl", t.scopeOf("run", "#!/usr/local/bin/perl5.36 -w").?);
    try std.testing.expectEqualStrings("source.python", t.scopeOf("run", "#!/usr/bin/env LANG=C python3").?);
    // A dot at the start makes no extension, and a name the table lacks has no language.
    try std.testing.expectEqual(@as(?[]const u8, null), t.scopeOf(".ts", ""));
    try std.testing.expectEqual(@as(?[]const u8, null), t.scopeOf("notes.txt", "plain"));
    try std.testing.expectEqual(@as(?[]const u8, null), t.scopeOf("run", "#!/bin/zsh"));
    try std.testing.expectEqual(@as(?[]const u8, null), t.scopeOf("run", "#!"));
}
