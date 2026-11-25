//! What a type can't say about a value: a path, a branch or a sha that must
//! not be empty, a line number or a page size that must be at least 1, a
//! list of shas that must not be empty. The app core checks a value where it
//! comes in: a payload, the params of a call, a result, a notification
//! (docs/adr/index.md#0038).
//!
//! The rules go by the name of a field or of a union's case, which means the
//! same wherever the machine's types use it.

const std = @import("std");

/// Text fields that must not be empty where they are present.
const texts = [_][]const u8{
    "path", "sha", "branch", "defaultBranch", "repository", "worktree", "onto", "program", "id",
};
/// Lists of text whose items must not be empty.
const text_lists = [_][]const u8{
    "shas", "branches", "published", "conflicts", "repositories", "tags", "ahead", "behind",
};
/// Lists that must hold at least one item.
const filled_lists = [_][]const u8{"shas"};
/// Numbers that count from 1.
const from_one = [_][]const u8{ "from", "to", "limit" };

/// What is wrong with `value`, a value of the types of the machine; null if nothing is.
pub fn problem(value: anytype) ?[]const u8 {
    return walk("", value);
}

fn walk(comptime name: []const u8, value: anytype) ?[]const u8 {
    const T = @TypeOf(value);
    if (T == void) return null;
    if (T == []const u8) {
        if (comptime !has(&texts, name)) return null;
        return if (value.len == 0) name ++ " must not be empty" else null;
    }
    switch (@typeInfo(T)) {
        .optional => return if (value) |v| walk(name, v) else null,
        .int => {
            if (comptime !has(&from_one, name)) return null;
            return if (value < 1) name ++ " must be at least 1" else null;
        },
        .pointer => |p| {
            if (comptime has(&filled_lists, name)) {
                if (value.len == 0) return name ++ " must not be empty";
            }
            if (p.child == []const u8) {
                if (comptime !has(&text_lists, name)) return null;
                for (value) |item| if (item.len == 0) return "an item of " ++ name ++ " must not be empty";
                return null;
            }
            for (value) |item| if (walk(name, item)) |why| return why;
            return null;
        },
        .@"struct" => |s| {
            inline for (s.field_names) |field| {
                if (walk(field, @field(value, field))) |why| return why;
            }
            if (comptime @hasField(T, "from") and @hasField(T, "to")) {
                if (present(value.from)) |from| if (present(value.to)) |to| {
                    if (from > to) return "from must not be greater than to";
                };
            }
            return null;
        },
        .@"union" => switch (value) {
            inline else => |case, tag| return walk(@tagName(tag), case),
        },
        else => return null,
    }
}

fn has(comptime names: []const []const u8, comptime name: []const u8) bool {
    for (names) |n| if (std.mem.eql(u8, n, name)) return true;
    return false;
}

/// `x`, or null if it is a `?T` that is null.
fn present(x: anytype) ?(if (@typeInfo(@TypeOf(x)) == .optional) @typeInfo(@TypeOf(x)).optional.child else @TypeOf(x)) {
    return x;
}

test "a value is checked by the names of its fields" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualStrings = std.testing.expectEqualStrings;
    const Range = struct { path: []const u8, from: u32, to: ?u32 = null };
    const Picked = struct { shas: []const []const u8, note: []const u8 = "", ranges: []const Range = &.{} };
    const Either = union(enum) { none, range: Range, picked: Picked };

    const fine: Range = .{ .path = "a", .from = 1, .to = 2 };
    const nameless: Range = .{ .path = "", .from = 1 };
    const from_zero: Range = .{ .path = "a", .from = 0 };
    const backwards: Range = .{ .path = "a", .from = 3, .to = 2 };
    try expectEqual(null, problem(fine));
    try expectEqualStrings("path must not be empty", problem(nameless).?);
    try expectEqualStrings("from must be at least 1", problem(from_zero).?);
    try expectEqualStrings("from must not be greater than to", problem(backwards).?);
    const one: Picked = .{ .shas = &.{"a1"} };
    const none: Picked = .{ .shas = &.{} };
    const gap: Picked = .{ .shas = &.{ "a1", "" } };
    try expectEqual(null, problem(one));
    // An item of one character is not empty: a branch may be called `x`.
    try expectEqual(null, problem(@as(Picked, .{ .shas = &.{ "a", "b1" } })));
    try expectEqualStrings("shas must not be empty", problem(none).?);
    try expectEqualStrings("an item of shas must not be empty", problem(gap).?);
    const nested: Either = .{ .picked = .{ .shas = &.{"a1"}, .ranges = &.{.{ .path = "", .from = 1 }} } };
    try expectEqualStrings("path must not be empty", problem(nested).?);
    try expectEqual(null, problem(@as(Either, .none)));
    // A case of a union is held to the rule of its own name, whatever the field that holds it is called.
    const Target = union(enum) { path: []const u8, note: []const u8 };
    const Holder = struct { note: Target };
    try expectEqualStrings("path must not be empty", problem(@as(Holder, .{ .note = .{ .path = "" } })).?);
    try expectEqual(null, problem(@as(Holder, .{ .note = .{ .note = "" } })));
    try expectEqual(null, problem(@as(Holder, .{ .note = .{ .path = "a" } })));
}
