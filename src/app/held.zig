//! `Held(T)`: a value of a type of the machine that the model owns. The
//! model keeps what a hook is passed only by copying it, since a hook's
//! values are valid only during the hook.

const std = @import("std");
const assert = std.debug.assert;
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
        /// How many times it held another value or none: what is held is the same while this is,
        /// whatever its value is. Only `set` and `clear` change what is held, and each counts.
        changes: u64 = 0,

        pub fn get(h: *const Self) ?T {
            return h.value;
        }

        /// Holds a copy of `value`, which may point into what was held before.
        pub fn set(h: *Self, gpa: Allocator, value: T) void {
            assert(h.paired());
            var arena: ArenaAllocator = .init(gpa);
            const copy = uim.typed.clone(arena.allocator(), value);
            const changes = h.changes;
            h.clear();
            h.arena = arena;
            h.value = copy;
            h.changes = changes + 1;
            assert(h.value != null and h.paired());
        }

        /// A value is held in an arena of its own, and no arena is kept without one.
        fn paired(h: *const Self) bool {
            return (h.arena == null) == (h.value == null);
        }

        pub fn setMaybe(h: *Self, gpa: Allocator, value: ?T) void {
            if (value) |v| h.set(gpa, v) else h.clear();
        }

        pub fn clear(h: *Self) void {
            assert(h.paired());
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
