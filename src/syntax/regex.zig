//! A rule's regular expressions and the scanner that searches a list of them as one set, on
//! Oniguruma, as vscode-textmate's `RegExpSource`, `RegExpSourceList` and `CompiledRule` of
//! `src/rule.ts` do: `\z` rewritten, `\A` and `\G` made unmatchable where a search may not take
//! them, and the back-references of an end filled in by what its begin matched.

const std = @import("std");
const Allocator = std.mem.Allocator;
const onig = @import("onig.zig");
const Capture = @import("scopes.zig").Capture;

/// A rule of a grammar or of a grammar it includes: the part of the tokeniser's grammar it is of
/// (`grammar.zig`), and its index in that part's block. What a scanner finds is one, or the end
/// or the while of the rule on top of the stack.
pub const Ref = packed struct(u32) {
    rule: u24,
    part: u8,

    pub const end: Ref = .{ .rule = 0, .part = 0xff };
    pub const @"while": Ref = .{ .rule = 1, .part = 0xff };

    pub fn eql(a: Ref, b: Ref) bool {
        return @as(u32, @bitCast(a)) == @as(u32, @bitCast(b));
    }
};

/// A regex of a rule, and what it stands for.
pub const Source = struct {
    /// As the grammar wrote it, with `\z` rewritten.
    source: []const u8,
    target: Ref,
    has_anchor: bool,
    has_back_references: bool,
    /// By `\A` allowed and `\G` allowed: 00, 01, 10, 11.
    anchors: [4][]const u8 = @splat(""),

    pub fn init(arena: Allocator, raw: []const u8, target: Ref) !Source {
        var out: std.ArrayList(u8) = .empty;
        var has_anchor = false;
        var last: usize = 0;
        var pos: usize = 0;
        while (pos < raw.len) : (pos += 1) {
            if (raw[pos] != '\\' or pos + 1 >= raw.len) continue;
            const next = raw[pos + 1];
            if (next == 'z') {
                try out.appendSlice(arena, raw[last..pos]);
                try out.appendSlice(arena, "$(?!\\n)(?<!\\n)");
                last = pos + 2;
            } else if (next == 'A' or next == 'G') {
                has_anchor = true;
            }
            pos += 1;
        }
        const source = if (last == 0) raw else source: {
            try out.appendSlice(arena, raw[last..]);
            break :source out.items;
        };
        var s: Source = .{
            .source = source,
            .target = target,
            .has_anchor = has_anchor,
            .has_back_references = hasBackReferences(source),
        };
        if (has_anchor) try s.buildAnchors(arena);
        return s;
    }

    fn buildAnchors(s: *Source, arena: Allocator) !void {
        // A character no line holds, after the backslash, in place of an anchor not allowed.
        const unmatchable = "\u{FFFF}";
        for (0..4) |v| {
            const allow_a = v >= 2;
            const allow_g = v % 2 == 1;
            var out: std.ArrayList(u8) = .empty;
            var pos: usize = 0;
            while (pos < s.source.len) : (pos += 1) {
                const c = s.source[pos];
                try out.append(arena, c);
                if (c != '\\' or pos + 1 >= s.source.len) continue;
                const next = s.source[pos + 1];
                if ((next == 'A' and !allow_a) or (next == 'G' and !allow_g)) {
                    try out.appendSlice(arena, unmatchable);
                } else {
                    try out.append(arena, next);
                }
                pos += 1;
            }
            s.anchors[v] = out.items;
        }
    }

    /// The same regex with another source: an end with its back-references filled in.
    pub fn withSource(s: Source, arena: Allocator, source: []const u8) !Source {
        var r = s;
        r.source = source;
        if (r.has_anchor) try r.buildAnchors(arena);
        return r;
    }

    fn resolveAnchors(s: *const Source, allow_a: bool, allow_g: bool) []const u8 {
        if (!s.has_anchor) return s.source;
        return s.anchors[@as(usize, @intFromBool(allow_a)) * 2 + @intFromBool(allow_g)];
    }

    /// The source with each `\N` the text of group N of what the begin matched, escaped.
    pub fn resolveBackReferences(
        s: *const Source,
        arena: Allocator,
        line: []const u8,
        captures: []const Capture,
    ) ![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (i < s.source.len) {
            if (s.source[i] == '\\' and i + 1 < s.source.len and std.ascii.isDigit(s.source[i + 1])) {
                var j = i + 1;
                while (j < s.source.len and std.ascii.isDigit(s.source[j])) j += 1;
                const n = std.fmt.parseInt(usize, s.source[i + 1 .. j], 10) catch std.math.maxInt(usize);
                if (n < captures.len) try escape(arena, &out, captureText(line, captures[n]));
                i = j;
            } else {
                try out.append(arena, s.source[i]);
                i += 1;
            }
        }
        return out.items;
    }
};

/// Whether Oniguruma compiles a rule's regex as a scanner does, `\A` and `\G` allowed. Readies
/// Oniguruma.
pub fn compiles(arena: Allocator, raw: []const u8) !bool {
    onig.initialize();
    const s: Source = try .init(arena, raw, .end);
    var einfo: onig.ErrorInfo = .{};
    var regex: ?*onig.Regex = null;
    const p: [*]const u8 = if (s.source.len == 0) "" else s.source.ptr;
    const options = onig.option_capture_group;
    if (onig.onig_new(&regex, p, p + s.source.len, options, onig.utf8(), onig.defaultSyntax(), &einfo) != onig.normal) {
        return false;
    }
    onig.onig_free(regex.?);
    return true;
}

fn captureText(line: []const u8, capture: Capture) []const u8 {
    if (capture.start < 0 or capture.end <= capture.start) return "";
    return line[@intCast(capture.start)..@intCast(capture.end)];
}

fn hasBackReferences(s: []const u8) bool {
    var i: usize = 0;
    while (i + 1 < s.len) : (i += 1) {
        if (s[i] == '\\' and std.ascii.isDigit(s[i + 1])) return true;
    }
    return false;
}

/// vscode-textmate's `escapeRegExpCharacters`.
fn escape(arena: Allocator, out: *std.ArrayList(u8), text: []const u8) !void {
    for (text) |c| {
        switch (c) {
            '-', '\\', '{', '}', '*', '+', '?', '|', '^', '$', '.', ',', '[', ']', '(', ')', '#' => {
                try out.append(arena, '\\');
            },
            else => if (std.ascii.isWhitespace(c)) try out.append(arena, '\\'),
        }
        try out.append(arena, c);
    }
}

/// The regexes a rule searches for at once, and their scanner for each way of allowing `\A`
/// and `\G`, compiled when a line first needs it.
pub const SourceList = struct {
    items: std.ArrayList(Source) = .empty,
    has_anchors: bool = false,
    /// The scanner where no regex has an anchor.
    plain: ?*Scanner = null,
    by_anchors: [4]?*Scanner = @splat(null),

    pub fn push(l: *SourceList, arena: Allocator, item: Source) !void {
        try l.items.append(arena, item);
        l.has_anchors = l.has_anchors or item.has_anchor;
    }

    pub fn unshift(l: *SourceList, arena: Allocator, item: Source) !void {
        try l.items.insert(arena, 0, item);
        l.has_anchors = l.has_anchors or item.has_anchor;
    }

    /// Puts another source at `index`, and drops the scanners where it differs.
    pub fn setSource(l: *SourceList, arena: Allocator, index: usize, source: []const u8) !void {
        const item = &l.items.items[index];
        if (std.mem.eql(u8, item.source, source)) return;
        l.deinitScanners();
        item.* = try item.withSource(arena, source);
    }

    pub fn deinitScanners(l: *SourceList) void {
        if (l.plain) |s| s.deinit();
        l.plain = null;
        for (&l.by_anchors) |*c| {
            if (c.*) |s| s.deinit();
            c.* = null;
        }
    }

    /// The scanner for a search where `\A` and `\G` may match or not, where it is compiled.
    pub fn compiled(l: *const SourceList, allow_a: bool, allow_g: bool) ?*Scanner {
        if (!l.has_anchors) return l.plain;
        return l.by_anchors[@as(usize, @intFromBool(allow_a)) * 2 + @intFromBool(allow_g)];
    }

    /// The scanner for a search where `\A` and `\G` may match or not, compiled once.
    pub fn compile(l: *SourceList, gpa: Allocator, allow_a: bool, allow_g: bool) !*Scanner {
        if (!l.has_anchors) {
            if (l.plain == null) l.plain = try Scanner.init(gpa, l.items.items, null);
            return l.plain.?;
        }
        const v = @as(usize, @intFromBool(allow_a)) * 2 + @intFromBool(allow_g);
        if (l.by_anchors[v] == null) l.by_anchors[v] = try Scanner.init(gpa, l.items.items, .{ allow_a, allow_g });
        return l.by_anchors[v].?;
    }
};

/// What a scanner found: what the regex stands for, and where each of its groups is.
pub const Match = struct { target: Ref, captures: []const Capture };

/// Each regex's last search of a text, kept for the next search of the same text.
const Last = struct {
    region: *onig.Region,
    /// A regex with `\G` matches by where the search starts, and is searched again each time.
    has_g: bool,
    text: u64 = 0,
    from: usize = 0,
    matched: bool = false,
};

/// A list of regexes compiled. A line under `regset_below` bytes is searched by Oniguruma's set
/// of them, a longer one by each regex alone with its last result kept for the line, as
/// vscode-oniguruma does.
pub const Scanner = struct {
    gpa: Allocator,
    set: ?*onig.RegSet,
    regexes: []*onig.Regex,
    last: []Last,
    targets: []Ref,

    const regset_below = 1000;

    /// Fails as `BadRegex` where a regex is not one Oniguruma compiles.
    fn init(gpa: Allocator, items: []const Source, anchors: ?[2]bool) !*Scanner {
        const s = try gpa.create(Scanner);
        errdefer gpa.destroy(s);
        const regexes = try gpa.alloc(*onig.Regex, items.len);
        errdefer gpa.free(regexes);
        const last = try gpa.alloc(Last, items.len);
        errdefer gpa.free(last);
        const targets = try gpa.alloc(Ref, items.len);
        errdefer gpa.free(targets);
        var compiled: usize = 0;
        errdefer for (regexes[0..compiled], last[0..compiled]) |r, l| {
            onig.onig_free(r);
            onig.onig_region_free(l.region, 1);
        };
        for (items, 0..) |item, i| {
            targets[i] = item.target;
            const source = if (anchors) |a| item.resolveAnchors(a[0], a[1]) else item.source;
            const region = onig.onig_region_new() orelse return error.OutOfMemory;
            var einfo: onig.ErrorInfo = .{};
            var regex: ?*onig.Regex = null;
            const p: [*]const u8 = if (source.len == 0) "" else source.ptr;
            const options = onig.option_capture_group;
            const r = onig.onig_new(&regex, p, p + source.len, options, onig.utf8(), onig.defaultSyntax(), &einfo);
            if (r != onig.normal) {
                onig.onig_region_free(region, 1);
                return error.BadRegex;
            }
            regexes[i] = regex.?;
            last[i] = .{ .region = region, .has_g = std.mem.find(u8, source, "\\G") != null };
            compiled += 1;
        }
        var set: ?*onig.RegSet = null;
        if (items.len > 0 and onig.onig_regset_new(&set, @intCast(items.len), regexes.ptr) != onig.normal) {
            return error.OutOfMemory;
        }
        s.* = .{ .gpa = gpa, .set = set, .regexes = regexes, .last = last, .targets = targets };
        return s;
    }

    fn deinit(s: *Scanner) void {
        // The set frees its regexes.
        if (s.set) |set| onig.onig_regset_free(set) else for (s.regexes) |r| onig.onig_free(r);
        for (s.last) |l| onig.onig_region_free(l.region, 1);
        s.gpa.free(s.targets);
        s.gpa.free(s.last);
        s.gpa.free(s.regexes);
        s.gpa.destroy(s);
    }

    /// The match that starts first from `from` on, of the regex listed first where two start
    /// there, or null. `text` names the text searched, for the last results kept; the groups
    /// are copied into `arena`, since a search of a capture's text may use this scanner again.
    /// A search that fails, at the limit of its retries, finds nothing.
    pub fn findNextMatch(s: *Scanner, arena: Allocator, line: []const u8, text: u64, from: usize) !?Match {
        const set = s.set orelse return null;
        const p = line.ptr;
        var index: c_int = -1;
        var region: *onig.Region = undefined;
        if (line.len < regset_below) {
            var at: c_int = 0;
            const lead = onig.regset_position_lead;
            index = onig.onig_regset_search(set, p, p + line.len, p + from, p + line.len, lead, onig.option_none, &at);
            if (index < 0) return null;
            region = onig.onig_regset_get_region(set, index);
        } else {
            var best: c_int = 0;
            for (s.regexes, s.last, 0..) |regex, *l, i| {
                const r = l.region;
                const kept = !l.has_g and l.text == text and l.from <= from and (!l.matched or r.beg[0] >= from);
                if (!kept) {
                    l.text = text;
                    l.from = from;
                    const found = onig.onig_search(regex, p, p + line.len, p + from, p + line.len, r, onig.option_none);
                    l.matched = found >= 0;
                }
                if (!l.matched) continue;
                const start = r.beg[0];
                if (index < 0 or start < best) {
                    best = start;
                    index = @intCast(i);
                    region = r;
                }
                if (start == from) break;
            }
            if (index < 0) return null;
        }
        const n: usize = @intCast(region.num_regs);
        const captures = try arena.alloc(Capture, n);
        for (captures, 0..) |*c, i| c.* = .{ .start = region.beg[i], .end = region.end[i] };
        return .{ .target = s.targets[@intCast(index)], .captures = captures };
    }
};

test "a regex's anchors are made unmatchable where a search may not take them" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try Source.init(a, "\\G(a)\\z|\\Ab", .{ .rule = 3, .part = 0 });
    try std.testing.expect(s.has_anchor);
    try std.testing.expectEqualStrings("\\G(a)$(?!\\n)(?<!\\n)|\\Ab", s.source);
    try std.testing.expectEqualStrings("\\\u{FFFF}(a)$(?!\\n)(?<!\\n)|\\\u{FFFF}b", s.resolveAnchors(false, false));
    try std.testing.expectEqualStrings("\\G(a)$(?!\\n)(?<!\\n)|\\\u{FFFF}b", s.resolveAnchors(false, true));
    const end = try Source.init(a, "\\1\\)", Ref.end);
    try std.testing.expect(end.has_back_references);
    const line = "<<a.b c>";
    const groups = [_]Capture{ .{ .start = 0, .end = 8 }, .{ .start = 2, .end = 7 } };
    try std.testing.expectEqualStrings("a\\.b\\ c\\)", try end.resolveBackReferences(a, line, &groups));
}

test "a scanner finds the match that starts first, the regex listed first at a tie" {
    onig.initialize();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var list: SourceList = .{};
    defer list.deinitScanners();
    try list.push(a, try Source.init(a, "b+", .{ .rule = 1, .part = 0 }));
    try list.push(a, try Source.init(a, "(a)(x)?", .{ .rule = 2, .part = 0 }));
    try list.push(a, try Source.init(a, "ab", .{ .rule = 3, .part = 0 }));
    const scanner = try list.compile(std.testing.allocator, false, false);
    const m = (try scanner.findNextMatch(a, "zzab\n", 1, 0)).?;
    try std.testing.expect(m.target.eql(.{ .rule = 2, .part = 0 }));
    try std.testing.expectEqual(@as(i32, 2), m.captures[0].start);
    try std.testing.expectEqual(@as(i32, -1), m.captures[2].start);
    try std.testing.expectEqual(@as(?Match, null), try scanner.findNextMatch(a, "zzz\n", 2, 0));

    // A line of a thousand bytes or more is searched by each regex alone, with the same result.
    const long = try a.alloc(u8, 1200);
    @memset(long, 'z');
    @memcpy(long[1100..1102], "ab");
    const n = (try scanner.findNextMatch(a, long, 3, 0)).?;
    try std.testing.expect(n.target.eql(.{ .rule = 2, .part = 0 }));
    try std.testing.expectEqual(@as(i32, 1100), n.captures[0].start);
    const o = (try scanner.findNextMatch(a, long, 3, 1101)).?;
    try std.testing.expect(o.target.eql(.{ .rule = 1, .part = 0 }));

    var bad: SourceList = .{};
    try bad.push(a, try Source.init(a, "(", .{ .rule = 1, .part = 0 }));
    try std.testing.expectError(error.BadRegex, bad.compile(std.testing.allocator, false, false));
    try std.testing.expect(!try compiles(a, "("));
    try std.testing.expect(try compiles(a, "\\G(a)\\z"));
}
