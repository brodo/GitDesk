//! A grammar's JSON, a `.tmLanguage.json`, made a block (`block.zig`), as vscode-textmate's
//! `RuleFactory` of `src/rule.ts` compiles its rules: each rule once, where it is first reached
//! from the grammar's patterns, with the repository it is reached in, and an include within the
//! grammar resolved to the rule it names. An include of `$base` and one of another grammar stay
//! includes, which the tokeniser resolves with the grammars it has
//! (docs/adr/0288-the-diff-is-coloured-by-its-language.md, decisions 2 and 4).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Value = std.json.Value;
const ObjectMap = std.json.ObjectMap;
const block = @import("block.zig");
const scopes = @import("scopes.zig");

/// The block of a grammar's JSON, allocated by `gpa`. Fails as `BadGrammar` where the JSON is no
/// object with a scope name.
pub fn blockOf(gpa: Allocator, json: []const u8) ![]u8 {
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    return block.write(gpa, try grammarOf(arena_state.allocator(), json));
}

/// A grammar's JSON as the rules of a block, allocated by `arena`.
pub fn grammarOf(arena: Allocator, json: []const u8) !block.Grammar {
    // A key given twice is its last, as JavaScript reads it: the grammar of YAML has comments so.
    const raw = std.json.parseFromSliceLeaky(Value, arena, json, .{ .duplicate_field_behavior = .use_last }) catch
        return error.BadGrammar;
    if (raw != .object) return error.BadGrammar;
    const top = &raw.object;
    const scope = string(top, "scopeName") orelse return error.BadGrammar;

    var self_map: ObjectMap = .empty;
    if (top.get("patterns")) |p| try self_map.put(arena, "patterns", p);
    try self_map.put(arena, "name", .{ .string = scope });
    var c: Converting = .{
        .arena = arena,
        .scope = scope,
        .self = .{ .object = self_map },
        .root_repository = .{ .map = null, .parent = null },
    };
    if (top.getPtr("repository")) |r| if (r.* == .object) {
        c.root_repository.map = &r.object;
    };
    const root = try c.ruleOf(c.self, &c.root_repository);

    // Each entry of the top-level repository, which another grammar may include by its name,
    // after the rules the grammar's own patterns reach.
    var entries: std.ArrayList(block.Entry) = .empty;
    if (c.root_repository.map) |map| {
        var it = map.iterator();
        while (it.next()) |e| {
            if (e.value_ptr.* != .object) continue;
            const rule = try c.ruleOf(e.value_ptr.*, &c.root_repository);
            try entries.append(arena, .{ .name = e.key_ptr.*, .rule = rule });
        }
    }
    return .{ .scope = scope, .root = root, .rules = c.rules.items, .repository = entries.items };
}

/// A repository in reach: the rules by name, the innermost first.
const Repository = struct {
    map: ?*const ObjectMap,
    parent: ?*const Repository,

    /// The rule of `name`, where `self` is the grammar itself as a rule.
    fn lookup(r: *const Repository, self: Value, name: []const u8) ?Value {
        if (std.mem.eql(u8, name, "$self") or std.mem.eql(u8, name, "$base")) return self;
        var it: ?*const Repository = r;
        while (it) |repository| : (it = repository.parent) {
            // An entry that is no rule is none: a grammar has a string there.
            if (repository.map) |m| if (m.get(name)) |v| return if (v == .object) v else null;
        }
        return null;
    }
};

const Converting = struct {
    arena: Allocator,
    scope: []const u8,
    /// The grammar itself as a rule: its patterns, named by its scope.
    self: Value,
    root_repository: Repository,
    rules: std.ArrayList(block.Rule) = .empty,
    /// A rule's index by the object it is compiled from, so that one reached twice is one rule.
    ids: std.AutoHashMapUnmanaged(usize, u32) = .empty,
    /// Whether a rule is still being compiled: an include that reaches it keeps it.
    pending: std.DynamicBitSetUnmanaged = .{},
    /// The includes of other grammars and of `$base`, each one rule.
    references: std.StringHashMapUnmanaged(u32) = .empty,

    fn register(c: *Converting) !u32 {
        const id: u32 = @intCast(c.rules.items.len);
        try c.rules.append(c.arena, .{ .kind = .base });
        try c.pending.resize(c.arena, c.rules.items.len, true);
        return id;
    }

    /// `RuleFactory.getCompiledRuleId`.
    fn ruleOf(c: *Converting, desc: Value, repository_in: *const Repository) anyerror!u32 {
        if (desc != .object) return error.BadGrammar;
        const obj = &desc.object;
        const key: usize = if (obj.count() > 0) @intFromPtr(obj.keys().ptr) else 0;
        if (key != 0) if (c.ids.get(key)) |id| return id;
        const id = try c.register();
        if (key != 0) try c.ids.put(c.arena, key, id);

        var rule: block.Rule = .{ .kind = .base };
        rule.name = nameOf(truthy(obj, "name"));
        const content_name = nameOf(truthy(obj, "contentName"));
        if (truthy(obj, "match")) |match| {
            rule.kind = .{ .match = .{
                .match = match,
                .captures = try c.captures(obj.get("captures"), repository_in),
            } };
        } else if (obj.get("begin") == null) {
            var repository = repository_in;
            if (obj.getPtr("repository")) |own| if (own.* == .object) {
                const merged = try c.arena.create(Repository);
                merged.* = .{ .map = &own.object, .parent = repository_in };
                repository = merged;
            };
            rule.content_name = content_name;
            const found = if (obj.get("patterns")) |p|
                try c.patternsOf(p, repository)
            else if (string(obj, "include")) |include|
                try c.includes(&.{include}, repository)
            else
                Patterns{};
            rule.kind = .{ .include_only = .{ .patterns = found.patterns, .has_missing = found.has_missing } };
        } else {
            rule.content_name = content_name;
            const begin = string(obj, "begin") orelse "";
            const both = obj.get("captures");
            const begin_captures = try c.captures(obj.get("beginCaptures") orelse both, repository_in);
            if (truthy(obj, "while")) |w| {
                const while_captures = try c.captures(obj.get("whileCaptures") orelse both, repository_in);
                const found = if (obj.get("patterns")) |p| try c.patternsOf(p, repository_in) else Patterns{};
                rule.kind = .{ .begin_while = .{
                    .begin = begin,
                    .begin_captures = begin_captures,
                    .@"while" = w,
                    .while_captures = while_captures,
                    .patterns = found.patterns,
                    .has_missing = found.has_missing,
                } };
            } else {
                const end_captures = try c.captures(obj.get("endCaptures") orelse both, repository_in);
                const found = if (obj.get("patterns")) |p| try c.patternsOf(p, repository_in) else Patterns{};
                rule.kind = .{ .begin_end = .{
                    .begin = begin,
                    .begin_captures = begin_captures,
                    .end = truthy(obj, "end") orelse "",
                    .end_captures = end_captures,
                    .apply_end_last = applyEndLast(obj.get("applyEndPatternLast")),
                    .patterns = found.patterns,
                    .has_missing = found.has_missing,
                } };
            }
        }
        c.rules.items[id] = rule;
        c.pending.unset(id);
        return id;
    }

    /// `RuleFactory._compileCaptures`: by the number of the group, a capture rule or none.
    fn captures(c: *Converting, value: ?Value, repository: *const Repository) ![]const ?u32 {
        const v = value orelse return &.{};
        if (v != .object) return &.{};
        var max: ?usize = null;
        var it = v.object.iterator();
        while (it.next()) |e| {
            const n = leadingNumber(e.key_ptr.*) orelse continue;
            max = @max(max orelse 0, n);
        }
        const out = try c.arena.alloc(?u32, (max orelse return &.{}) + 1);
        @memset(out, null);
        it = v.object.iterator();
        while (it.next()) |e| {
            const n = leadingNumber(e.key_ptr.*) orelse continue;
            const desc = e.value_ptr.*;
            if (desc != .object) continue;
            const retokenize: ?u32 = if (desc.object.get("patterns") != null) try c.ruleOf(desc, repository) else null;
            const id = try c.register();
            c.rules.items[id] = .{
                .name = nameOf(truthy(&desc.object, "name")),
                .content_name = nameOf(truthy(&desc.object, "contentName")),
                .kind = .{ .capture = .{ .retokenize = retokenize } },
            };
            c.pending.unset(id);
            out[n] = id;
        }
        return out;
    }

    const Patterns = struct { patterns: []const u32 = &.{}, has_missing: bool = false };

    /// `RuleFactory._compilePatterns`: the rules of the patterns, without those an include finds
    /// nothing for and those whose own patterns all are such.
    fn patternsOf(c: *Converting, value: Value, repository: *const Repository) !Patterns {
        if (value != .array) return .{};
        var out: std.ArrayList(u32) = .empty;
        for (value.array.items) |p| {
            if (p != .object) continue;
            const id: ?u32 = if (string(&p.object, "include")) |include|
                try c.resolveInclude(include, repository)
            else
                try c.ruleOf(p, repository);
            if (id) |i| if (!c.skippable(i)) try out.append(c.arena, i);
        }
        return .{ .patterns = out.items, .has_missing = value.array.items.len != out.items.len };
    }

    fn includes(c: *Converting, names: []const []const u8, repository: *const Repository) !Patterns {
        var out: std.ArrayList(u32) = .empty;
        for (names) |name| {
            if (try c.resolveInclude(name, repository)) |i| if (!c.skippable(i)) try out.append(c.arena, i);
        }
        return .{ .patterns = out.items, .has_missing = names.len != out.items.len };
    }

    fn skippable(c: *const Converting, id: u32) bool {
        if (c.pending.isSet(id)) return false;
        return switch (c.rules.items[id].kind) {
            inline .include_only, .begin_end, .begin_while => |k| k.has_missing and k.patterns.len == 0,
            else => false,
        };
    }

    /// The rule an include names: `$self`, `#name` of the repositories in reach, or this grammar
    /// by its scope name and an entry of its own repository. `$base` and another grammar are a
    /// rule of their own, resolved as a line is tokenised. Null where it names nothing.
    fn resolveInclude(c: *Converting, name: []const u8, repository: *const Repository) !?u32 {
        if (std.mem.eql(u8, name, "$self")) return try c.ruleOf(c.self, repository);
        if (std.mem.eql(u8, name, "$base")) return try c.reference(name, .base);
        const sharp = std.mem.findScalar(u8, name, '#');
        if (sharp == 0) {
            const desc = repository.lookup(c.self, name[1..]) orelse return null;
            return try c.ruleOf(desc, repository);
        }
        const scope = if (sharp) |s| name[0..s] else name;
        const entry = if (sharp) |s| name[s + 1 ..] else null;
        if (!std.mem.eql(u8, scope, c.scope)) {
            return try c.reference(name, .{ .external = .{ .scope = scope, .entry = entry } });
        }
        if (entry) |e| {
            const desc = c.root_repository.lookup(c.self, e) orelse return null;
            return try c.ruleOf(desc, &c.root_repository);
        }
        return try c.ruleOf(c.self, &c.root_repository);
    }

    /// The one rule of an include the tokeniser resolves.
    fn reference(c: *Converting, name: []const u8, kind: @FieldType(block.Rule, "kind")) !u32 {
        const r = try c.references.getOrPut(c.arena, name);
        if (r.found_existing) return r.value_ptr.*;
        const id = try c.register();
        c.rules.items[id] = .{ .kind = kind };
        c.pending.unset(id);
        r.value_ptr.* = id;
        return id;
    }
};

/// A rule's name as a block holds it: the case it maps to, or the text where a match fills it.
fn nameOf(name: ?[]const u8) block.Name {
    const n = name orelse return .none;
    if (scopes.hasCaptures(n)) return .{ .captures = n };
    return if (scopes.ofNames(n)) |case| .{ .scope = case } else .none;
}

fn string(obj: *const ObjectMap, key: []const u8) ?[]const u8 {
    const v = obj.get(key) orelse return null;
    return switch (v) {
        .string => |s| s,
        else => null,
    };
}

/// A string that is not empty, as JavaScript tests one.
fn truthy(obj: *const ObjectMap, key: []const u8) ?[]const u8 {
    const s = string(obj, key) orelse return null;
    return if (s.len == 0) null else s;
}

fn applyEndLast(value: ?Value) bool {
    const v = value orelse return false;
    return switch (v) {
        .bool => |b| b,
        .integer => |n| n != 0,
        else => false,
    };
}

/// The number a capture's key begins with, as JavaScript's `parseInt` reads it.
fn leadingNumber(s: []const u8) ?usize {
    var j: usize = 0;
    while (j < s.len and std.ascii.isDigit(s[j])) j += 1;
    if (j == 0) return null;
    return std.fmt.parseInt(usize, s[0..j], 10) catch null;
}

test "a grammar's includes are resolved within it, and those of others kept" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const g = try grammarOf(arena.allocator(),
        \\{ "scopeName": "source.a", "patterns": [
        \\    { "include": "#word" }, { "include": "#none" }, { "include": "source.b#x" },
        \\    { "include": "source.a#word" }, { "include": "$base" }, { "include": "source.b" } ],
        \\  "repository": {
        \\    "word": { "match": "\\w+", "name": "keyword.$0" },
        \\    "unused": { "match": "x", "name": "meta.x" } } }
    );
    const root = g.rules[g.root].kind.include_only;
    try std.testing.expect(root.has_missing);
    try std.testing.expectEqual(@as(usize, 5), root.patterns.len);
    try std.testing.expectEqual(root.patterns[0], root.patterns[2]);
    const word = g.rules[root.patterns[0]];
    try std.testing.expectEqualStrings("keyword.$0", word.name.captures);
    const external = g.rules[root.patterns[1]].kind.external;
    try std.testing.expectEqualStrings("source.b", external.scope);
    try std.testing.expectEqualStrings("x", external.entry.?);
    try std.testing.expectEqual(block.Kind.base, @as(block.Kind, g.rules[root.patterns[3]].kind));
    try std.testing.expectEqual(@as(?[]const u8, null), g.rules[root.patterns[4]].kind.external.entry);
    // The entries of the repository, the one no pattern reaches too, with a static name mapped
    // to none.
    try std.testing.expectEqual(@as(usize, 2), g.repository.len);
    try std.testing.expectEqualStrings("unused", g.repository[1].name);
    try std.testing.expectEqual(block.Name.none, g.rules[g.repository[1].rule].name);
}
