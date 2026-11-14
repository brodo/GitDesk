//! `Held(T)`: a value of a type of the machine that the model owns. The
//! model keeps what a hook is passed only by copying it, since a hook's
//! values are valid only during the hook.

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const uim = @import("uim");

/// A deep copy of a `T` in an arena of its own, or nothing.
pub fn Held(comptime T: type) type {
    return struct {
        const Self = @This();
        pub const Value = T;

        arena: ?ArenaAllocator = null,
        value: ?T = null,

        pub fn get(h: *const Self) ?T {
            return h.value;
        }

        /// Holds a copy of `value`, which may point into what was held before.
        pub fn set(h: *Self, gpa: Allocator, value: T) void {
            var arena: ArenaAllocator = .init(gpa);
            const copy = uim.must(uim.typed.clone(arena.allocator(), value));
            h.clear();
            h.arena = arena;
            h.value = copy;
        }

        pub fn setMaybe(h: *Self, gpa: Allocator, value: ?T) void {
            if (value) |v| h.set(gpa, v) else h.clear();
        }

        pub fn clear(h: *Self) void {
            if (h.arena) |arena| arena.deinit();
            h.arena = null;
            h.value = null;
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
}
