//! `CommitList`: a list of commits the model holds, and the place of each in it by its sha, for
//! lookups in constant time. The list is set and cleared only with its places, so they never
//! differ; `agrees` says that they don't.

const std = @import("std");
const Allocator = std.mem.Allocator;
const must = @import("uim").must;
const t = @import("gitdesk_machine").types;
const Held = @import("held.zig").Held;

pub const CommitList = struct {
    commits: Held([]const t.CommitInfo) = .{},
    /// The place in `commits` of each sha it holds: the first, for a sha it holds twice. The keys
    /// point into `commits`.
    places: std.StringHashMapUnmanaged(u32) = .empty,

    pub fn deinit(list: *CommitList, gpa: Allocator) void {
        list.commits.clear();
        list.places.deinit(gpa);
        list.* = undefined;
    }

    /// The commits, or null where none are held.
    pub fn get(list: *const CommitList) ?[]const t.CommitInfo {
        return list.commits.get();
    }

    /// Holds a copy of `commits`, which may point into what was held before.
    pub fn set(list: *CommitList, gpa: Allocator, commits: []const t.CommitInfo) void {
        list.places.clearRetainingCapacity();
        list.commits.set(gpa, commits);
        const held = list.commits.get().?;
        must(list.places.ensureTotalCapacity(gpa, @intCast(held.len)));
        for (held, 0..) |commit, i| {
            const place = list.places.getOrPutAssumeCapacity(commit.sha);
            if (!place.found_existing) place.value_ptr.* = @intCast(i);
        }
    }

    /// Holds no commits, and keeps the memory of the places for the next ones.
    pub fn clear(list: *CommitList) void {
        list.places.clearRetainingCapacity();
        list.commits.clear();
    }

    /// The place of the commit `sha` in the list, the first being 0; null if the list doesn't hold it.
    pub fn placeOf(list: *const CommitList, sha: []const u8) ?usize {
        return list.places.get(sha) orelse return null;
    }

    /// The commit `sha`, the first the list holds with it; null if it holds none.
    pub fn of(list: *const CommitList, sha: []const u8) ?t.CommitInfo {
        const place = list.placeOf(sha) orelse return null;
        return list.get().?[place];
    }

    /// Whether the places are those of the commits: each sha the list holds, at the first place it
    /// holds it, and no other.
    pub fn agrees(list: *const CommitList) bool {
        const commits = list.get() orelse &.{};
        var firsts: usize = 0;
        for (commits, 0..) |commit, i| {
            const place = list.placeOf(commit.sha) orelse return false;
            if (place > i or !std.mem.eql(u8, commits[place].sha, commit.sha)) return false;
            firsts += @intFromBool(place == i);
        }
        return list.places.count() == firsts;
    }
};

fn named(sha: []const u8) t.CommitInfo {
    return .{ .sha = sha, .summary = sha, .pushed = false, .tags = &.{} };
}

test "a list finds each commit by its sha, at the first place it holds it" {
    const gpa = std.testing.allocator;
    var list: CommitList = .{};
    defer list.deinit(gpa);
    try std.testing.expect(list.agrees());
    try std.testing.expectEqual(null, list.placeOf("a"));
    list.set(gpa, &.{ named("a"), named("b"), named("a") });
    try std.testing.expect(list.agrees());
    try std.testing.expectEqual(0, list.placeOf("a"));
    try std.testing.expectEqual(1, list.placeOf("b"));
    try std.testing.expectEqualStrings("b", list.of("b").?.summary);
    // Set from what it holds: the places are those of the copy.
    list.set(gpa, list.get().?[1..]);
    try std.testing.expect(list.agrees());
    try std.testing.expectEqual(0, list.placeOf("b"));
    try std.testing.expectEqual(1, list.placeOf("a"));
    list.clear();
    try std.testing.expect(list.agrees());
    try std.testing.expectEqual(null, list.get());
    try std.testing.expectEqual(null, list.of("b"));
}

test "places that differ from the commits don't agree" {
    const gpa = std.testing.allocator;
    var list: CommitList = .{};
    defer list.deinit(gpa);
    list.set(gpa, &.{ named("a"), named("b") });
    list.places.putAssumeCapacity("b", 0);
    try std.testing.expect(!list.agrees());
    list.set(gpa, &.{named("a")});
    must(list.places.put(gpa, "c", 0));
    try std.testing.expect(!list.agrees());
}
