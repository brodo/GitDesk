//! The grammars the tokeniser has, and a language's grammar as a file's lines are tokenised by
//! it: its block, the blocks of the grammars it includes, each read as a line first reaches it,
//! and the scanners of its rules, compiled as a line first needs them and kept, as
//! vscode-textmate's `Grammar` of `src/grammar/grammar.ts` keeps them
//! (docs/adr/0288-the-diff-is-coloured-by-its-language.md, decision 2).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const onig = @import("onig.zig");
const block = @import("block.zig");
const regex = @import("regex.zig");
const scopes = @import("scopes.zig");
const Block = block.Block;
const Ref = regex.Ref;
const SyntaxScope = scopes.SyntaxScope;
const Table = @import("files.zig").Table;

/// A grammar the tokeniser has: its scope name and its block, as it is or packed.
pub const Entry = struct {
    scope: []const u8,
    /// The block, or where `unpacked_len` is given its raw flate stream, which unpacks to that
    /// many bytes: the build packs the grammars it embeds (`tools/grammars.zig`).
    block: []const u8,
    unpacked_len: ?u32 = null,
};

/// The grammars the tokeniser has, by their scope names, each block read, and unpacked, where it
/// is first needed. The threads that tokenise share it.
pub const Blocks = struct {
    gpa: Allocator,
    io: Io,
    entries: []const Entry,
    /// Holds `read` and `unpacked`.
    mutex: Io.Mutex = .init,
    /// The blocks read, by scope name.
    read: std.StringHashMapUnmanaged(Block) = .empty,
    /// The blocks unpacked, which `read` points into.
    unpacked: std.ArrayList([]u8) = .empty,

    /// Whether the tokeniser has a grammar of `scope`.
    pub fn knows(bs: *const Blocks, scope: []const u8) bool {
        return bs.entryOf(scope) != null;
    }

    fn entryOf(bs: *const Blocks, scope: []const u8) ?Entry {
        for (bs.entries) |e| if (std.mem.eql(u8, e.scope, scope)) return e;
        return null;
    }

    /// The block of the grammar of `scope`, or null where the tokeniser has none.
    fn get(bs: *Blocks, scope: []const u8) !?Block {
        bs.mutex.lockUncancelable(bs.io);
        defer bs.mutex.unlock(bs.io);
        if (bs.read.get(scope)) |b| return b;
        const entry = bs.entryOf(scope) orelse return null;
        try bs.read.ensureUnusedCapacity(bs.gpa, 1);
        const bytes = if (entry.unpacked_len) |len| bytes: {
            try bs.unpacked.ensureUnusedCapacity(bs.gpa, 1);
            const bytes = try unpack(bs.gpa, entry.block, len);
            bs.unpacked.appendAssumeCapacity(bytes);
            break :bytes bytes;
        } else entry.block;
        const b = try Block.init(bytes);
        bs.read.putAssumeCapacity(entry.scope, b);
        return b;
    }

    fn deinit(bs: *Blocks) void {
        for (bs.unpacked.items) |bytes| bs.gpa.free(bytes);
        bs.unpacked.deinit(bs.gpa);
        bs.read.deinit(bs.gpa);
    }
};

/// The first regex of a grammar's block that Oniguruma doesn't compile, or null: what the build
/// checks of each grammar it ships. An end or a while with back-references is not tried, as the
/// groups of its begin fill them in.
pub fn badRegex(arena: Allocator, b: Block) !?[]const u8 {
    var i: u32 = 0;
    while (i < b.rules) : (i += 1) {
        const view: block.View = .of(b, i);
        switch (view.kind) {
            .match, .begin_end, .begin_while => {},
            else => continue,
        }
        if (!try regex.compiles(arena, view.begin())) return view.begin();
        if (view.kind == .match) continue;
        const end: regex.Source = try .init(arena, view.end(), .end);
        if (!end.has_back_references and !try regex.compiles(arena, view.end())) return view.end();
    }
    return null;
}

/// A raw flate stream unpacked to the `len` bytes it holds. Fails as `BadGrammar` where it holds
/// other than `len` bytes.
pub fn unpack(gpa: Allocator, packed_bytes: []const u8, len: u32) ![]u8 {
    const out = try gpa.alloc(u8, len);
    errdefer gpa.free(out);
    var in: Io.Reader = .fixed(packed_bytes);
    var decompress: std.compress.flate.Decompress = .init(&in, .raw, &.{});
    var w: Io.Writer = .fixed(out);
    _ = decompress.reader.streamRemaining(&w) catch |err| switch (err) {
        // More than `len` bytes.
        error.WriteFailed => return error.BadGrammar,
        error.ReadFailed => return decompress.err orelse error.BadGrammar,
    };
    if (w.end != len) return error.BadGrammar;
    return out;
}

test "a packed block is unpacked to the length it names" {
    const gpa = std.testing.allocator;
    const text = "GDTM" ++ "a block, a block, a block, a block";
    var packed_buf: [256]u8 = undefined;
    var out: Io.Writer = .fixed(&packed_buf);
    var window: [std.compress.flate.max_window_len]u8 = undefined;
    var compress: std.compress.flate.Compress = try .init(&out, &window, .raw, .best);
    try compress.writer.writeAll(text);
    try compress.finish();
    const unpacked = try unpack(gpa, out.buffered(), text.len);
    defer gpa.free(unpacked);
    try std.testing.expectEqualStrings(text, unpacked);
    try std.testing.expectError(error.BadGrammar, unpack(gpa, out.buffered(), text.len - 1));
    try std.testing.expectError(error.BadGrammar, unpack(gpa, out.buffered(), text.len + 1));
}

/// The grammars the tokeniser has, and the grammars of each language made to tokenise its
/// files, kept while the app runs. A grammar is used by one thread at a time: two files of one
/// language tokenised at once take two. Its grammars point into it, so it stays where it is.
pub const Languages = struct {
    blocks: Blocks,
    /// A file's language by its name and first line.
    table: Table,
    /// Holds what follows, which the threads that tokenise share.
    mutex: Io.Mutex = .init,
    /// The grammars no file is tokenised by, by the scope name of their language.
    idle: std.StringHashMapUnmanaged(std.ArrayList(*Grammar)) = .empty,
    grammars: std.ArrayList(*Grammar) = .empty,

    /// The grammars of `entries`, and the languages of files by `table`, which outlive it.
    /// Readies Oniguruma.
    pub fn init(gpa: Allocator, io: Io, entries: []const Entry, table: Table) Languages {
        onig.initialize();
        return .{ .blocks = .{ .gpa = gpa, .io = io, .entries = entries }, .table = table };
    }

    pub fn deinit(l: *Languages) void {
        const gpa = l.blocks.gpa;
        for (l.grammars.items) |g| g.destroy();
        l.grammars.deinit(gpa);
        var it = l.idle.valueIterator();
        while (it.next()) |list| list.deinit(gpa);
        l.idle.deinit(gpa);
        l.blocks.deinit();
    }

    /// A grammar of the language of the file at `path`, whose first line, without its line
    /// break, is `first_line`, for that file's lines; null where the tokeniser knows no language
    /// of it or has no grammar of the language. It is the caller's until `release`.
    pub fn acquireFile(l: *Languages, path: []const u8, first_line: []const u8) !?*Grammar {
        return l.acquire(l.table.scopeOf(path, first_line) orelse return null);
    }

    /// A grammar of the language of `scope` for one file's lines, or null where the tokeniser
    /// has none. It is the caller's until `release`.
    pub fn acquire(l: *Languages, scope: []const u8) !?*Grammar {
        const gpa = l.blocks.gpa;
        l.mutex.lockUncancelable(l.blocks.io);
        defer l.mutex.unlock(l.blocks.io);
        if (l.idle.getPtr(scope)) |list| if (list.pop()) |g| return g;
        const top = try l.blocks.get(scope) orelse return null;
        try l.grammars.ensureUnusedCapacity(gpa, 1);
        const g = try Grammar.create(&l.blocks, top);
        l.grammars.appendAssumeCapacity(g);
        return g;
    }

    /// Gives a grammar back, for the next file of its language.
    pub fn release(l: *Languages, g: *Grammar) void {
        const gpa = l.blocks.gpa;
        l.mutex.lockUncancelable(l.blocks.io);
        defer l.mutex.unlock(l.blocks.io);
        const r = l.idle.getOrPut(gpa, g.scope) catch return;
        if (!r.found_existing) r.value_ptr.* = .empty;
        // Without the room to keep it idle, it stays unused: `deinit` frees it.
        r.value_ptr.append(gpa, g) catch {};
    }
};

/// What a rule of a grammar holds besides its block, made as a line first needs it.
const RuleState = struct {
    /// Its patterns, without those an include finds nothing for and those whose own patterns all
    /// are such. An include of `$base` or of another grammar's root stays one: it is resolved
    /// where the patterns are collected for a scanner.
    patterns: ?[]const Ref = null,
    has_missing: bool = false,
    /// Its patterns are being found, or collected: an include that reaches it again keeps it, or
    /// collects nothing more.
    finding: bool = false,
    collecting: bool = false,
    /// The regex of a match or of a begin, and that of an end or of a while.
    begin: ?*regex.Source = null,
    end: ?*regex.Source = null,
    list: ?*regex.SourceList = null,
    while_list: ?*regex.SourceList = null,
};

/// A language's grammar, and those it includes, as its files are tokenised: one thread's at a
/// time (`Languages.acquire`).
pub const Grammar = struct {
    blocks: *Blocks,
    gpa: Allocator,
    arena_state: std.heap.ArenaAllocator,
    /// The scope name of its language.
    scope: []const u8,
    /// The language's block first, then those its includes reach, in the order they are reached.
    parts: std.ArrayList(Part) = .empty,
    /// The part of a grammar included, by scope name, or null where the tokeniser has none.
    part_of: std.StringHashMapUnmanaged(?u8) = .empty,
    /// The texts its scanners searched, each line of each file and each part of one a capture
    /// holds, which names the next: a scanner keeps its last results for the text it names.
    texts: u64 = 0,
    /// The time its scanners took to compile, by the clock `awake`, which a file's deadline
    /// leaves out (`Lines`).
    compiling: Io.Duration = .zero,

    const Part = struct { block: Block, rules: []RuleState };

    fn create(blocks: *Blocks, top: Block) !*Grammar {
        const gpa = blocks.gpa;
        const g = try gpa.create(Grammar);
        errdefer gpa.destroy(g);
        g.* = .{ .blocks = blocks, .gpa = gpa, .arena_state = .init(gpa), .scope = top.scope };
        errdefer g.arena_state.deinit();
        _ = try g.addPart(top);
        return g;
    }

    fn destroy(g: *Grammar) void {
        for (g.parts.items) |part| for (part.rules) |held| {
            if (held.list) |l| l.deinitScanners();
            if (held.while_list) |l| l.deinitScanners();
        };
        g.arena_state.deinit();
        g.gpa.destroy(g);
    }

    fn arena(g: *Grammar) Allocator {
        return g.arena_state.allocator();
    }

    fn addPart(g: *Grammar, b: Block) !u8 {
        if (g.parts.items.len >= 0xff) return error.TooManyGrammars;
        const rules = try g.arena().alloc(RuleState, b.rules);
        @memset(rules, .{});
        try g.parts.append(g.arena(), .{ .block = b, .rules = rules });
        const index: u8 = @intCast(g.parts.items.len - 1);
        try g.part_of.put(g.arena(), b.scope, index);
        return index;
    }

    /// The part of the grammar of `scope`, read where it is first needed, or null where the
    /// tokeniser has none.
    fn partOf(g: *Grammar, scope: []const u8) !?u8 {
        if (g.part_of.get(scope)) |p| return p;
        const b = try g.blocks.get(scope) orelse {
            try g.part_of.put(g.arena(), try g.arena().dupe(u8, scope), null);
            return null;
        };
        return try g.addPart(b);
    }

    pub fn root(g: *const Grammar) Ref {
        return .{ .part = 0, .rule = @intCast(g.parts.items[0].block.root) };
    }

    pub fn rule(g: *const Grammar, ref: Ref) block.View {
        return .of(g.parts.items[ref.part].block, ref.rule);
    }

    fn state(g: *const Grammar, ref: Ref) *RuleState {
        return &g.parts.items[ref.part].rules[ref.rule];
    }

    /// The rule an include of another grammar names, reading its block, or null where the
    /// tokeniser has no such grammar or its repository no such entry.
    fn external(g: *Grammar, view: block.View) !?Ref {
        const part = try g.partOf(view.externalScope()) orelse return null;
        const b = g.parts.items[part].block;
        const index = if (view.externalEntry()) |e| b.entry(e) orelse return null else b.root;
        return .{ .part = part, .rule = @intCast(index) };
    }

    /// The rule a pattern stands for in a scanner: an include of `$base` the root of the
    /// language's grammar, one of another grammar its rule.
    fn resolved(g: *Grammar, ref: Ref) !?Ref {
        const view = g.rule(ref);
        return switch (view.kind) {
            .base => g.root(),
            .external => try g.external(view),
            else => ref,
        };
    }

    /// `RuleFactory._compilePatterns` for the includes a block keeps: the patterns of a rule,
    /// without those an include finds nothing for, and without those whose own patterns all are
    /// such. The root of a grammar the tokeniser has is taken to be none of these, so that a
    /// grammar is read only when a line reaches it.
    fn patternsOf(g: *Grammar, ref: Ref) ![]const Ref {
        const st = g.state(ref);
        if (st.patterns) |p| return p;
        const view = g.rule(ref);
        const list = view.patterns();
        st.finding = true;
        defer g.state(ref).finding = false;
        var out: std.ArrayList(Ref) = .empty;
        var i: u32 = 0;
        while (i < list.len) : (i += 1) {
            const item: Ref = .{ .part = ref.part, .rule = @intCast(list.get(i)) };
            const item_view = g.rule(item);
            const kept: ?Ref = switch (item_view.kind) {
                .base => item,
                .external => if (item_view.externalEntry() == null)
                    if (g.blocks.knows(item_view.externalScope())) item else null
                else if (try g.external(item_view)) |target|
                    if (try g.skippable(target)) null else target
                else
                    null,
                else => if (try g.skippable(item)) null else item,
            };
            if (kept) |k| try out.append(g.arena(), k);
        }
        const done = g.state(ref);
        done.patterns = out.items;
        done.has_missing = view.flags.has_missing or out.items.len != list.len;
        return out.items;
    }

    /// Whether a rule is left out of the patterns that include it: all its own patterns are
    /// includes that find nothing.
    fn skippable(g: *Grammar, ref: Ref) anyerror!bool {
        switch (g.rule(ref).kind) {
            .include_only, .begin_end, .begin_while => {},
            else => return false,
        }
        if (g.state(ref).finding) return false;
        const patterns = try g.patternsOf(ref);
        return g.state(ref).has_missing and patterns.len == 0;
    }

    fn beginSource(g: *Grammar, ref: Ref) !regex.Source {
        const st = g.state(ref);
        if (st.begin) |s| return s.*;
        const s = try g.arena().create(regex.Source);
        s.* = try .init(g.arena(), g.rule(ref).begin(), ref);
        g.state(ref).begin = s;
        return s.*;
    }

    /// The regex of a begin_end's end or of a begin_while's while.
    pub fn endSource(g: *Grammar, ref: Ref) !*regex.Source {
        const st = g.state(ref);
        if (st.end) |s| return s;
        const view = g.rule(ref);
        const s = try g.arena().create(regex.Source);
        s.* = try .init(g.arena(), view.end(), if (view.kind == .begin_while) Ref.@"while" else Ref.end);
        g.state(ref).end = s;
        return s;
    }

    /// `Rule.collectPatterns`: the regexes of the rules a pattern stands for.
    fn collect(g: *Grammar, pattern: Ref, out: *regex.SourceList) anyerror!void {
        const ref = try g.resolved(pattern) orelse return;
        switch (g.rule(ref).kind) {
            .match, .begin_end, .begin_while => try out.push(g.arena(), try g.beginSource(ref)),
            .include_only => {
                // A rule whose patterns reach it again adds them once.
                if (g.state(ref).collecting) return;
                g.state(ref).collecting = true;
                defer g.state(ref).collecting = false;
                for (try g.patternsOf(ref)) |p| try g.collect(p, out);
            },
            .capture, .base, .external => {},
        }
    }

    /// `Rule.compileAG`: the scanner of what a line looks for under the rule on top of the
    /// stack, where `\A` and `\G` may match or not. `end_rule` is the end of a begin_end with its
    /// back-references filled in.
    pub fn scannerOf(g: *Grammar, ref: Ref, end_rule: ?[]const u8, allow_a: bool, allow_g: bool) !*regex.Scanner {
        const view = g.rule(ref);
        switch (view.kind) {
            .match, .include_only => {
                if (g.state(ref).list == null) {
                    const l = try g.arena().create(regex.SourceList);
                    l.* = .{};
                    try g.collect(ref, l);
                    g.state(ref).list = l;
                }
                return g.compiled(g.state(ref).list.?, allow_a, allow_g);
            },
            .begin_end => {
                const end = try g.endSource(ref);
                if (g.state(ref).list == null) {
                    const l = try g.arena().create(regex.SourceList);
                    l.* = .{};
                    for (try g.patternsOf(ref)) |p| try g.collect(p, l);
                    if (view.flags.apply_end_last) try l.push(g.arena(), end.*) else try l.unshift(g.arena(), end.*);
                    g.state(ref).list = l;
                }
                const l = g.state(ref).list.?;
                if (end.has_back_references) {
                    const index = if (view.flags.apply_end_last) l.items.items.len - 1 else 0;
                    try l.setSource(g.arena(), index, end_rule orelse "");
                }
                return g.compiled(l, allow_a, allow_g);
            },
            .begin_while => {
                if (g.state(ref).list == null) {
                    const l = try g.arena().create(regex.SourceList);
                    l.* = .{};
                    for (try g.patternsOf(ref)) |p| try g.collect(p, l);
                    g.state(ref).list = l;
                }
                return g.compiled(g.state(ref).list.?, allow_a, allow_g);
            },
            .capture, .base, .external => unreachable,
        }
    }

    /// `BeginWhileRule.compileWhileAG`: the scanner of a begin_while's while.
    pub fn whileScannerOf(g: *Grammar, ref: Ref, end_rule: ?[]const u8, allow_a: bool, allow_g: bool) !*regex.Scanner {
        const w = try g.endSource(ref);
        if (g.state(ref).while_list == null) {
            const l = try g.arena().create(regex.SourceList);
            l.* = .{};
            try l.push(g.arena(), w.*);
            g.state(ref).while_list = l;
        }
        const l = g.state(ref).while_list.?;
        if (w.has_back_references) try l.setSource(g.arena(), 0, end_rule orelse "");
        return g.compiled(l, allow_a, allow_g);
    }

    /// The scanner of `l` where `\A` and `\G` may match or not, compiled where it is not yet,
    /// the time that takes counted in `compiling`.
    fn compiled(g: *Grammar, l: *regex.SourceList, allow_a: bool, allow_g: bool) !*regex.Scanner {
        if (l.compiled(allow_a, allow_g)) |scanner| return scanner;
        const io = g.blocks.io;
        const start = Io.Clock.Timestamp.now(io, .awake);
        defer g.compiling.nanoseconds += start.untilNow(io).raw.nanoseconds;
        return l.compile(g.gpa, allow_a, allow_g);
    }
};
