//! `Held(T)`: a value of a type of the machine that the model owns. The
//! model keeps what a hook is passed only by copying it, since a hook's
//! values are valid only during the hook.

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const uim = @import("uim");
const Always = uim.Always;

/// A deep copy of a `T` in an arena of its own, or nothing.
pub fn Held(comptime T: type) type {
    return struct {
        const Self = @This();
        pub const Value = T;

        arena: ?ArenaAllocator = null,
        value: ?T = null,
        /// How many times it held another value or none: what is held is the same while this is,
        /// whatever its value is. Only `set` and `clear` change what is held, and each counts.
        changes: u64 = 0,

        pub fn get(h: *const Self) ?T {
            return h.value;
        }

        /// Holds a copy of `value`, which may point into what was held before.
        pub fn set(h: *Self, gpa: Allocator, value: T) void {
            Always.at(.value_held_in_an_arena_of_its_own, h.paired());
            var arena: ArenaAllocator = .init(gpa);
            const copy = uim.typed.clone(arena.allocator(), value);
            const changes = h.changes;
            h.clear();
            h.arena = arena;
            h.value = copy;
            h.changes = changes + 1;
            Always.at(.value_held_in_an_arena_of_its_own, h.value != null and h.paired());
        }

        /// A value is held in an arena of its own, and no arena is kept without one.
        fn paired(h: *const Self) bool {
            return (h.arena == null) == (h.value == null);
        }

        /// Holds the list held, empty where none is, without the items `key` names, and then
        /// `added` where it is not null: a list of one item for each key, whose item changes or
        /// goes. An item of a list of texts is named by being `key`, any other by one of its
        /// fields `named_by` being it.
        pub fn setAllBut(
            h: *Self,
            gpa: Allocator,
            comptime named_by: []const []const u8,
            key: []const u8,
            added: ?Item,
        ) void {
            var rest: std.ArrayList(Item) = .empty;
            defer rest.deinit(gpa);
            for (h.get() orelse &.{}) |item| if (!names(named_by, item, key)) uim.must(rest.append(gpa, item));
            if (added) |item| uim.must(rest.append(gpa, item));
            h.set(gpa, rest.items);
        }

        /// The type of the items of a list held.
        const Item = @typeInfo(T).pointer.child;

        fn names(comptime named_by: []const []const u8, item: Item, key: []const u8) bool {
            if (comptime Item == []const u8) return std.mem.eql(u8, item, key);
            inline for (named_by) |field| if (std.mem.eql(u8, @field(item, field), key)) return true;
            return false;
        }

        pub fn setMaybe(h: *Self, gpa: Allocator, value: ?T) void {
            if (value) |v| h.set(gpa, v) else h.clear();
        }

        pub fn clear(h: *Self) void {
            Always.at(.value_held_in_an_arena_of_its_own, h.paired());
            if (h.arena) |arena| arena.deinit();
            h.arena = null;
            h.value = null;
            h.changes += 1;
        }
    };
}

test "a held value is a copy, and may be set from itself" {
    const gpa = std.testing.allocator;
    var held: Held([]const []const u8) = .{};
    defer held.clear();
    var text = "abc".*;
    held.set(gpa, &.{&text});
    text[0] = 'x';
    try std.testing.expectEqualStrings("abc", held.get().?[0]);
    held.set(gpa, held.get().?);
    try std.testing.expectEqualStrings("abc", held.get().?[0]);
    held.setMaybe(gpa, null);
    try std.testing.expectEqual(null, held.get());
    // Each change counts once, a value set again as it was too.
    try std.testing.expectEqual(3, held.changes);
}

test "a list held keeps one item of each key, which changes or goes" {
    const gpa = std.testing.allocator;
    const Pair = struct { key: []const u8, other: []const u8, value: u32 };
    var pairs: Held([]const Pair) = .{};
    defer pairs.clear();
    pairs.setAllBut(gpa, &.{"key"}, "a", .{ .key = "a", .other = "x", .value = 1 });
    pairs.setAllBut(gpa, &.{"key"}, "b", .{ .key = "b", .other = "a", .value = 2 });
    pairs.setAllBut(gpa, &.{"key"}, "a", .{ .key = "a", .other = "y", .value = 3 });
    try std.testing.expectEqual(2, pairs.get().?.len);
    try std.testing.expectEqual(.{ 2, 3 }, .{ pairs.get().?[0].value, pairs.get().?[1].value });
    // Named by either of two fields: both go.
    pairs.setAllBut(gpa, &.{ "key", "other" }, "a", null);
    try std.testing.expectEqual(0, pairs.get().?.len);
    // A list of texts names an item by the text itself.
    var texts: Held([]const []const u8) = .{};
    defer texts.clear();
    texts.set(gpa, &.{ "a", "b" });
    texts.setAllBut(gpa, &.{}, "a", null);
    try std.testing.expectEqualStrings("b", texts.get().?[0]);
}
