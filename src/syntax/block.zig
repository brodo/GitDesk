//! A grammar as one block of bytes without pointers, which the converter writes from the
//! grammar's JSON and the tokeniser reads where it lies
//! (docs/adr/0288-the-diff-is-coloured-by-its-language.md, decision 4).
//!
//! The block, its numbers little-endian:
//!
//!   "GDTM", u8 version, u8 width W of an index (1, 2 or 4), u16 0,
//!   u32 scope (a string), root (a rule), rules, strings, blob, words, repository (a list),
//!   u32 offsets[strings + 1] into the blob, the blob: the strings, each once, in one run,
//!   a rule a record of u8 kind, u8 flags and 7 indices of W bytes:
//!     name, content name, f2, f3, f4, f5, f6,
//!   the words, each W bytes: the lists, each its length and then its items.
//!
//! A name is 0 for none, 1 + a `Case` of `scopes.zig`, or `text_names` + a string: a name with captures,
//! which a match fills in. A list is 0 when empty, else 1 + where it starts among the words. A
//! list of patterns holds rules; one of captures, by the number of the group, 0 for none or 1 + a
//! rule. The repository's list holds pairs of a string and a rule: the entries of the grammar's
//! top-level repository, which another grammar's include names.
//!
//! The fields of each kind of rule:
//!   include_only: f4 patterns;
//!   match: f2 the regex, f4 captures;
//!   begin_end: f2 begin, f3 end, f4 begin's captures, f5 end's captures, f6 patterns;
//!   begin_while: f2 begin, f3 while, f4 begin's captures, f5 while's captures, f6 patterns;
//!   capture: f2 1 + the rule whose patterns tokenise the group's text again, or 0;
//!   base: none, an include of `$base`, the grammar the line belongs to;
//!   external: f2 a grammar's scope name, f3 1 + the name of an entry of its repository, or 0
//!     for the grammar itself.
//! Flags: bit 0 has_missing, a pattern its include found nothing for; bit 1 apply_end_last.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Case = @import("scopes.zig").Case;

const magic = "GDTM";
const version = 2;
const header_len = 8 + 7 * 4;
const fields = 7;
/// The first name that is a string: those below are none and the cases of `Case`.
const text_names: u32 = 1 + @typeInfo(Case).@"enum".field_names.len;

pub const Kind = enum(u8) { include_only, match, begin_end, begin_while, capture, base, external };

pub const Flags = packed struct(u8) {
    has_missing: bool = false,
    apply_end_last: bool = false,
    _: u6 = 0,
};

/// A scope name as a block holds it: none, the case it maps to, or one with captures.
pub const Name = union(enum) {
    none,
    scope: Case,
    captures: []const u8,
};

/// A grammar as the converter makes it, to write as a block. A rule names rules by their index.
pub const Grammar = struct {
    scope: []const u8,
    root: u32,
    rules: []const Rule,
    /// The entries of the top-level repository, by name.
    repository: []const Entry,
};

pub const Entry = struct { name: []const u8, rule: u32 };

pub const Rule = struct {
    name: Name = .none,
    content_name: Name = .none,
    kind: union(Kind) {
        include_only: struct { patterns: []const u32, has_missing: bool = false },
        match: struct { match: []const u8, captures: []const ?u32 = &.{} },
        begin_end: struct {
            begin: []const u8,
            begin_captures: []const ?u32 = &.{},
            end: []const u8,
            end_captures: []const ?u32 = &.{},
            apply_end_last: bool = false,
            patterns: []const u32 = &.{},
            has_missing: bool = false,
        },
        begin_while: struct {
            begin: []const u8,
            begin_captures: []const ?u32 = &.{},
            @"while": []const u8,
            while_captures: []const ?u32 = &.{},
            patterns: []const u32 = &.{},
            has_missing: bool = false,
        },
        capture: struct { retokenize: ?u32 = null },
        base,
        external: struct { scope: []const u8, entry: ?[]const u8 = null },
    },
};

/// The block of a grammar, allocated by `gpa`.
pub fn write(gpa: Allocator, grammar: Grammar) ![]u8 {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w: Writing = .{ .arena = arena };

    const Record = struct { kind: Kind, flags: Flags, f: [fields]u32 };
    const records = try arena.alloc(Record, grammar.rules.len);
    for (grammar.rules, records) |rule, *rec| {
        rec.* = .{ .kind = rule.kind, .flags = .{}, .f = @splat(0) };
        rec.f[0] = try w.name(rule.name);
        rec.f[1] = try w.name(rule.content_name);
        switch (rule.kind) {
            .include_only => |k| {
                rec.flags.has_missing = k.has_missing;
                rec.f[4] = try w.list(k.patterns);
            },
            .match => |k| {
                rec.f[2] = try w.string(k.match);
                rec.f[4] = try w.captures(k.captures);
            },
            .begin_end => |k| {
                rec.flags = .{ .has_missing = k.has_missing, .apply_end_last = k.apply_end_last };
                rec.f[2] = try w.string(k.begin);
                rec.f[3] = try w.string(k.end);
                rec.f[4] = try w.captures(k.begin_captures);
                rec.f[5] = try w.captures(k.end_captures);
                rec.f[6] = try w.list(k.patterns);
            },
            .begin_while => |k| {
                rec.flags.has_missing = k.has_missing;
                rec.f[2] = try w.string(k.begin);
                rec.f[3] = try w.string(k.@"while");
                rec.f[4] = try w.captures(k.begin_captures);
                rec.f[5] = try w.captures(k.while_captures);
                rec.f[6] = try w.list(k.patterns);
            },
            .capture => |k| rec.f[2] = if (k.retokenize) |r| r + 1 else 0,
            .base => {},
            .external => |k| {
                rec.f[2] = try w.string(k.scope);
                rec.f[3] = if (k.entry) |e| 1 + try w.string(e) else 0;
            },
        }
    }
    const scope = try w.string(grammar.scope);
    const pairs = try arena.alloc(u32, 2 * grammar.repository.len);
    for (grammar.repository, 0..) |entry, i| {
        pairs[2 * i] = try w.string(entry.name);
        pairs[2 * i + 1] = entry.rule;
    }
    const repository = try w.list(pairs);

    const strings: u32 = @intCast(w.strings.count());
    var max: u32 = @max(@as(u32, @intCast(grammar.rules.len)) + 1, text_names + strings);
    max = @max(max, @as(u32, @intCast(w.words.items.len)) + 1);
    for (w.words.items) |word| max = @max(max, word);
    const width: u8 = if (max <= 0xff) 1 else if (max <= 0xffff) 2 else 4;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, magic);
    try out.appendSlice(gpa, &.{ version, width, 0, 0 });
    var blob_len: u32 = 0;
    for (w.strings.keys()) |s| blob_len += @intCast(s.len);
    const header = [_]u32{
        scope,
        grammar.root,
        @intCast(records.len),
        strings,
        blob_len,
        @intCast(w.words.items.len),
        repository,
    };
    for (header) |v| try put(gpa, &out, 4, v);
    var offset: u32 = 0;
    for (w.strings.keys()) |s| {
        try put(gpa, &out, 4, offset);
        offset += @intCast(s.len);
    }
    try put(gpa, &out, 4, offset);
    for (w.strings.keys()) |s| try out.appendSlice(gpa, s);
    for (records) |rec| {
        try out.appendSlice(gpa, &.{ @backingInt(rec.kind), @bitCast(rec.flags) });
        for (rec.f) |v| try put(gpa, &out, width, v);
    }
    for (w.words.items) |word| try put(gpa, &out, width, word);
    return out.toOwnedSlice(gpa);
}

/// The strings and the words of a block as it is written.
const Writing = struct {
    arena: Allocator,
    strings: std.array_hash_map.String(void) = .empty,
    words: std.ArrayList(u32) = .empty,

    fn string(w: *Writing, s: []const u8) !u32 {
        const r = try w.strings.getOrPut(w.arena, s);
        return @intCast(r.index);
    }

    fn name(w: *Writing, n: Name) !u32 {
        return switch (n) {
            .none => 0,
            .scope => |case| 1 + @as(u32, @backingInt(case)),
            .captures => |s| text_names + try w.string(s),
        };
    }

    fn list(w: *Writing, items: []const u32) !u32 {
        if (items.len == 0) return 0;
        const at: u32 = @intCast(w.words.items.len);
        try w.words.append(w.arena, @intCast(items.len));
        try w.words.appendSlice(w.arena, items);
        return at + 1;
    }

    fn captures(w: *Writing, items: []const ?u32) !u32 {
        if (items.len == 0) return 0;
        const at: u32 = @intCast(w.words.items.len);
        try w.words.append(w.arena, @intCast(items.len));
        for (items) |c| try w.words.append(w.arena, if (c) |rule| rule + 1 else 0);
        return at + 1;
    }
};

fn put(gpa: Allocator, out: *std.ArrayList(u8), width: u8, v: u32) !void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, v, .little);
    try out.appendSlice(gpa, b[0..width]);
}

fn read(bytes: []const u8, at: usize, width: usize) u32 {
    var b: [4]u8 = @splat(0);
    @memcpy(b[0..width], bytes[at..][0..width]);
    return std.mem.readInt(u32, &b, .little);
}

/// A block as the tokeniser reads it, where it lies: nothing is copied out of it.
pub const Block = struct {
    bytes: []const u8,
    width: u8,
    scope: []const u8,
    root: u32,
    rules: u32,
    /// The list of the repository's pairs.
    repository: u32,
    offsets_at: usize,
    blob_at: usize,
    records_at: usize,
    words_at: usize,

    /// Fails as `BadBlock` where the bytes are no block of this version, or their parts don't
    /// add up to their length.
    pub fn init(bytes: []const u8) !Block {
        if (bytes.len < header_len or !std.mem.eql(u8, bytes[0..4], magic) or bytes[4] != version) {
            return error.BadBlock;
        }
        const width = bytes[5];
        if (width != 1 and width != 2 and width != 4) return error.BadBlock;
        var header: [7]u32 = undefined;
        for (&header, 0..) |*v, i| v.* = read(bytes, 8 + 4 * i, 4);
        const strings: usize = header[3];
        const offsets_at: usize = header_len;
        const blob_at = offsets_at + (strings + 1) * 4;
        const records_at = blob_at + header[4];
        const words_at = records_at + @as(usize, header[2]) * (2 + fields * @as(usize, width));
        if (words_at + @as(usize, header[5]) * width != bytes.len) return error.BadBlock;
        var b: Block = .{
            .bytes = bytes,
            .width = width,
            .scope = "",
            .root = header[1],
            .rules = header[2],
            .repository = header[6],
            .offsets_at = offsets_at,
            .blob_at = blob_at,
            .records_at = records_at,
            .words_at = words_at,
        };
        if (b.root >= b.rules or header[0] >= strings) return error.BadBlock;
        b.scope = b.string(header[0]);
        return b;
    }

    pub fn string(b: Block, id: u32) []const u8 {
        const at = b.offsets_at + @as(usize, id) * 4;
        return b.bytes[b.blob_at + read(b.bytes, at, 4) .. b.blob_at + read(b.bytes, at + 4, 4)];
    }

    fn list(b: Block, ref: u32) List {
        const at = b.words_at + @as(usize, ref) * b.width;
        if (ref == 0) return .{ .bytes = b.bytes, .width = b.width, .at = at, .len = 0 };
        return .{ .bytes = b.bytes, .width = b.width, .at = at, .len = read(b.bytes, at - b.width, b.width) };
    }

    fn name(b: Block, v: u32) Name {
        if (v == 0) return .none;
        if (v < text_names) return .{ .scope = @fromBackingInt(@intCast(v - 1)) };
        return .{ .captures = b.string(v - text_names) };
    }

    /// The rule of the entry `name` of the top-level repository, or null where it has none.
    pub fn entry(b: Block, name_of: []const u8) ?u32 {
        const pairs = b.list(b.repository);
        var i: u32 = 0;
        while (i < pairs.len) : (i += 2) {
            if (std.mem.eql(u8, b.string(pairs.get(i)), name_of)) return pairs.get(i + 1);
        }
        return null;
    }
};

/// A list of a block: of rules, of captures or of the repository's pairs.
pub const List = struct {
    bytes: []const u8,
    width: u8,
    /// Where its first item is.
    at: usize,
    len: u32,

    pub fn get(l: List, i: u32) u32 {
        std.debug.assert(i < l.len);
        return read(l.bytes, l.at + @as(usize, i) * l.width, l.width);
    }
};

/// A rule of a block. Its fields, by its kind, are read by the functions below.
pub const View = struct {
    kind: Kind,
    flags: Flags,
    name: Name,
    content_name: Name,
    f: [fields]u32,
    block: Block,

    /// The rule at `index` of a block, decoded.
    pub fn of(b: Block, index: u32) View {
        std.debug.assert(index < b.rules);
        const at = b.records_at + @as(usize, index) * (2 + fields * @as(usize, b.width));
        var f: [fields]u32 = undefined;
        for (&f, 0..) |*v, i| v.* = read(b.bytes, at + 2 + i * b.width, b.width);
        return .{
            .kind = @fromBackingInt(b.bytes[at]),
            .flags = @bitCast(b.bytes[at + 1]),
            .name = b.name(f[0]),
            .content_name = b.name(f[1]),
            .f = f,
            .block = b,
        };
    }

    /// The regex of a match, or the begin of a begin_end or a begin_while.
    pub fn begin(v: View) []const u8 {
        std.debug.assert(v.kind == .match or v.kind == .begin_end or v.kind == .begin_while);
        return v.block.string(v.f[2]);
    }

    /// The end of a begin_end, or the while of a begin_while.
    pub fn end(v: View) []const u8 {
        std.debug.assert(v.kind == .begin_end or v.kind == .begin_while);
        return v.block.string(v.f[3]);
    }

    /// The captures of a match, or those of a begin.
    pub fn beginCaptures(v: View) List {
        std.debug.assert(v.kind == .match or v.kind == .begin_end or v.kind == .begin_while);
        return v.block.list(v.f[4]);
    }

    /// The captures of an end or of a while.
    pub fn endCaptures(v: View) List {
        std.debug.assert(v.kind == .begin_end or v.kind == .begin_while);
        return v.block.list(v.f[5]);
    }

    pub fn patterns(v: View) List {
        return switch (v.kind) {
            .include_only => v.block.list(v.f[4]),
            .begin_end, .begin_while => v.block.list(v.f[6]),
            else => unreachable,
        };
    }

    /// The rule whose patterns tokenise a capture's text again.
    pub fn retokenize(v: View) ?u32 {
        std.debug.assert(v.kind == .capture);
        return if (v.f[2] == 0) null else v.f[2] - 1;
    }

    /// The scope name of the grammar an external include names.
    pub fn externalScope(v: View) []const u8 {
        std.debug.assert(v.kind == .external);
        return v.block.string(v.f[2]);
    }

    /// The entry of its repository an external include names, or null for the grammar itself.
    pub fn externalEntry(v: View) ?[]const u8 {
        std.debug.assert(v.kind == .external);
        return if (v.f[3] == 0) null else v.block.string(v.f[3] - 1);
    }
};

test "a block reads back what was written" {
    const gpa = std.testing.allocator;
    const rules = [_]Rule{
        .{ .name = .{ .captures = "source.$1" }, .kind = .{ .include_only = .{ .patterns = &.{ 1, 2, 4, 5 } } } },
        .{ .name = .{ .scope = .comment }, .kind = .{ .match = .{ .match = "//.*", .captures = &.{ null, 3 } } } },
        .{
            .name = .{ .scope = .string },
            .content_name = .{ .scope = .quote },
            .kind = .{ .begin_end = .{
                .begin = "\"",
                .end = "\"",
                .apply_end_last = true,
                .patterns = &.{1},
                .has_missing = true,
            } },
        },
        .{ .name = .{ .scope = .operator }, .kind = .{ .capture = .{ .retokenize = 0 } } },
        .{ .kind = .base },
        .{ .kind = .{ .external = .{ .scope = "source.js", .entry = "expression" } } },
    };
    const bytes = try write(gpa, .{
        .scope = "source.test",
        .root = 0,
        .rules = &rules,
        .repository = &.{.{ .name = "strings", .rule = 2 }},
    });
    defer gpa.free(bytes);
    const b = try Block.init(bytes);
    try std.testing.expectEqualStrings("source.test", b.scope);
    try std.testing.expectEqual(@as(u32, 6), b.rules);
    try std.testing.expectEqual(@as(?u32, 2), b.entry("strings"));
    try std.testing.expectEqual(@as(?u32, null), b.entry("numbers"));

    const root = View.of(b, 0);
    try std.testing.expectEqual(Kind.include_only, root.kind);
    try std.testing.expectEqualStrings("source.$1", root.name.captures);
    try std.testing.expectEqual(@as(u32, 4), root.patterns().len);
    try std.testing.expectEqual(@as(u32, 5), root.patterns().get(3));

    const comment = View.of(b, 1);
    try std.testing.expectEqualStrings("//.*", comment.begin());
    try std.testing.expectEqual(Case.comment, comment.name.scope);
    try std.testing.expectEqual(@as(u32, 0), comment.beginCaptures().get(0));
    try std.testing.expectEqual(@as(u32, 4), comment.beginCaptures().get(1));

    const string = View.of(b, 2);
    try std.testing.expect(string.flags.apply_end_last and string.flags.has_missing);
    try std.testing.expectEqual(Case.quote, string.content_name.scope);
    try std.testing.expectEqual(@as(u32, 0), string.endCaptures().len);

    try std.testing.expectEqual(@as(?u32, 0), View.of(b, 3).retokenize());
    try std.testing.expectEqual(Case.operator, View.of(b, 3).name.scope);
    try std.testing.expectEqual(Kind.base, View.of(b, 4).kind);
    try std.testing.expectEqualStrings("source.js", View.of(b, 5).externalScope());
    try std.testing.expectEqualStrings("expression", View.of(b, 5).externalEntry().?);

    try std.testing.expectError(error.BadBlock, Block.init(bytes[0 .. bytes.len - 1]));
}
