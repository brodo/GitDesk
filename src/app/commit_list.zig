//! `CommitList`: a list of commits the model holds, the place of each in it by its sha, for
//! lookups in constant time, how many come before the first merge, and what it holds as a number.
//! The list is set and cleared only with what it keeps of it, so they never differ; `agrees` says
//! that they don't.

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const must = uim.must;
const t = @import("gitdesk_machine").types;
const Held = @import("held.zig").Held;

pub const CommitList = struct {
    commits: Held([]const t.CommitInfo) = .{},
    /// The place in `commits` of each sha it holds: the first, for a sha it holds twice. The keys
    /// point into `commits`.
    places: std.StringHashMapUnmanaged(u32) = .empty,
    /// How many of `commits`, from the first, come before the first merge: all of them where none
    /// is a merge, and none where the list holds none.
    before_merge: u32 = 0,
    /// What `commits` holds, every field of each commit, or that it holds none, as a number
    /// (`keyOf`): the same for lists that hold the same, and for lists that differ only by a
    /// collision of a 64-bit hash.
    key: u64 = keyOf(null),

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
        list.before_merge = @intCast(held.len);
        for (held, 0..) |commit, i| {
            const place = list.places.getOrPutAssumeCapacity(commit.sha);
            if (!place.found_existing) place.value_ptr.* = @intCast(i);
            if (commit.merge and i < list.before_merge) list.before_merge = @intCast(i);
            // The place of a sha is the first the list holds it at, and a merge is not counted
            // among the commits before the first one.
            const first = place.value_ptr.*;
            assert(first <= i and std.mem.eql(u8, held[first].sha, commit.sha));
            assert(!commit.merge or list.before_merge <= i);
        }
        list.key = keyOf(held);
        assert(list.places.count() <= held.len);
        assert((list.places.count() == 0) == (held.len == 0));
        assert(list.before_merge <= held.len);
    }

    /// Holds no commits, and keeps the memory of the places for the next ones.
    pub fn clear(list: *CommitList) void {
        list.places.clearRetainingCapacity();
        list.before_merge = 0;
        list.commits.clear();
        list.key = keyOf(null);
        assert(list.get() == null and list.places.count() == 0);
    }

    /// `commits`, every field of each one, or none, as a number.
    fn keyOf(commits: ?[]const t.CommitInfo) u64 {
        var h: std.hash.Wyhash = .init(0);
        uim.typed.hash(&h, commits);
        return h.final();
    }

    /// The place of the commit `sha` in the list, the first being 0; null if the list doesn't hold it.
    pub fn placeOf(list: *const CommitList, sha: []const u8) ?usize {
        return list.places.get(sha) orelse return null;
    }

    /// The commit `sha`, the first the list holds with it; null if it holds none.
    pub fn of(list: *const CommitList, sha: []const u8) ?t.CommitInfo {
        const place = list.placeOf(sha) orelse return null;
        const commit = list.get().?[place];
        assert(std.mem.eql(u8, commit.sha, sha));
        return commit;
    }

    /// Whether what the list keeps is of its commits: the place of each sha it holds, the first it
    /// holds it at, and no other; how many come before the first merge; and its key.
    pub fn agrees(list: *const CommitList) bool {
        const commits = list.get() orelse &.{};
        var before_merge = commits.len;
        for (commits, 0..) |commit, i| if (commit.merge) {
            before_merge = i;
            break;
        };
        if (list.before_merge != before_merge) return false;
        var firsts: usize = 0;
        for (commits, 0..) |commit, i| {
            const place = list.placeOf(commit.sha) orelse return false;
            if (place > i or !std.mem.eql(u8, commits[place].sha, commit.sha)) return false;
            firsts += @intFromBool(place == i);
        }
        return list.places.count() == firsts and list.key == keyOf(list.get());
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

fn merge(sha: []const u8) t.CommitInfo {
    var commit = named(sha);
    commit.merge = true;
    return commit;
}

test "a list counts its commits before the first merge" {
    const gpa = std.testing.allocator;
    var list: CommitList = .{};
    defer list.deinit(gpa);
    try std.testing.expectEqual(0, list.before_merge);
    list.set(gpa, &.{ named("a"), named("b"), named("c") });
    try std.testing.expectEqual(3, list.before_merge);
    try std.testing.expect(list.agrees());
    list.set(gpa, &.{ named("a"), merge("m"), named("b"), merge("n") });
    try std.testing.expectEqual(1, list.before_merge);
    try std.testing.expect(list.agrees());
    list.set(gpa, &.{ merge("m"), named("a") });
    try std.testing.expectEqual(0, list.before_merge);
    // Set from what it holds: the count is that of the copy.
    list.set(gpa, list.get().?[1..]);
    try std.testing.expectEqual(1, list.before_merge);
    try std.testing.expect(list.agrees());
    list.set(gpa, &.{});
    try std.testing.expectEqual(0, list.before_merge);
    list.set(gpa, &.{named("a")});
    list.clear();
    try std.testing.expectEqual(0, list.before_merge);
    try std.testing.expect(list.agrees());
}

test "a count before the first merge that differs from the commits doesn't agree" {
    const gpa = std.testing.allocator;
    var list: CommitList = .{};
    defer list.deinit(gpa);
    list.set(gpa, &.{ named("a"), merge("m") });
    list.before_merge = 2;
    try std.testing.expect(!list.agrees());
    list.clear();
    list.before_merge = 1;
    try std.testing.expect(!list.agrees());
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

test "a list's key is that of what it holds: the same commits again keep it, any field changed changes it" {
    const gpa = std.testing.allocator;
    var list: CommitList = .{};
    defer list.deinit(gpa);
    const none = list.key;
    list.set(gpa, &.{ named("a"), named("b") });
    const two = list.key;
    try std.testing.expect(two != none);
    list.set(gpa, &.{ named("a"), named("b") });
    try std.testing.expectEqual(two, list.key);
    var tagged = named("b");
    tagged.tags = &.{"v1"};
    list.set(gpa, &.{ named("a"), tagged });
    try std.testing.expect(list.key != two);
    list.set(gpa, &.{});
    try std.testing.expect(list.key != none);
    list.clear();
    try std.testing.expectEqual(none, list.key);
    try std.testing.expect(list.agrees());
}
