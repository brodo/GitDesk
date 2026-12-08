//! `CommitList`: a list of commits the model holds, the place of each in it by its sha, for
//! lookups in constant time, how many come before the first merge, and what it holds as a number.
//! The list is set and cleared only with what it keeps of it, so they never differ; `agrees` says
//! that they don't.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const must = uim.must;
const Always = uim.Always;
const t = @import("gitdesk_machine").types;
const Held = @import("held.zig").Held;
const graph = @import("graph.zig");

pub const CommitList = struct {
    commits: Held([]const t.CommitInfo) = .{},
    /// The place in `commits` of each sha it holds. The keys point into `commits`.
    places: std.StringHashMapUnmanaged(u32) = .empty,
    /// How many of `commits`, from the first, come before the first merge: all of them where none
    /// is a merge, and none where the list holds none.
    before_merge: u32 = 0,
    /// What `commits` holds, every field of each commit, or that it holds none, as a number
    /// (`keyOf`): the same for lists that hold the same, and for lists that differ only by a
    /// collision of a 64-bit hash.
    key: u64 = keyOf(null),
    /// The row of the graph of each of `commits`, in their order (`graph.draw`), and the most lanes
    /// a row reaches; none and 0 where no commits are held.
    graph: Held([]const t.GraphRow) = .{},
    lanes: u32 = 0,

    pub fn deinit(list: *CommitList, gpa: Allocator) void {
        list.commits.clear();
        list.graph.clear();
        list.places.deinit(gpa);
        list.* = undefined;
    }

    /// The commits, or null where none are held.
    pub fn get(list: *const CommitList) ?[]const t.CommitInfo {
        return list.commits.get();
    }

    /// Holds a copy of `commits`, which may point into what was held before, and holds no sha
    /// twice: the executor reads a sha once in a log (`parseLog`), and the pages and the reads
    /// again that are joined to what is loaded leave out what it holds (`joined`).
    pub fn set(list: *CommitList, gpa: Allocator, commits: []const t.CommitInfo) void {
        list.places.clearRetainingCapacity();
        list.commits.set(gpa, commits);
        const held = list.commits.get().?;
        must(list.places.ensureTotalCapacity(gpa, @intCast(held.len)));
        list.before_merge = @intCast(held.len);
        for (held, 0..) |commit, i| {
            const place = list.places.getOrPutAssumeCapacity(commit.sha);
            Always.at(.commit_listed_once, !place.found_existing);
            place.value_ptr.* = @intCast(i);
            if (commit.merge and i < list.before_merge) list.before_merge = @intCast(i);
        }
        list.key = keyOf(held);
        var scratch: std.heap.ArenaAllocator = .init(gpa);
        defer scratch.deinit();
        const rows, list.lanes = graph.draw(scratch.allocator(), held, &list.places);
        list.graph.set(gpa, rows);
    }

    /// Holds no commits, and keeps the memory of the places for the next ones.
    pub fn clear(list: *CommitList) void {
        list.places.clearRetainingCapacity();
        list.before_merge = 0;
        list.commits.clear();
        list.graph.clear();
        list.lanes = 0;
        list.key = keyOf(null);
    }

    /// The row of the graph of the commit at `place`.
    pub fn rowAt(list: *const CommitList, place: usize) t.GraphRow {
        return list.graph.get().?[place];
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
        Always.at(.place_of_a_sha_holds_it, std.mem.eql(u8, commit.sha, sha));
        return commit;
    }

    /// Whether what the list keeps is of its commits: the place of each sha it holds, and no
    /// other; how many come before the first merge; and its key.
    pub fn agrees(list: *const CommitList) bool {
        const commits = list.get() orelse &.{};
        var before_merge = commits.len;
        for (commits, 0..) |commit, i| if (commit.merge) {
            before_merge = i;
            break;
        };
        if (list.before_merge != before_merge) return false;
        const rows = list.graph.get() orelse &.{};
        if (rows.len != commits.len or (list.lanes == 0) != (commits.len == 0)) return false;
        for (commits, 0..) |commit, i| if (list.placeOf(commit.sha) != i) return false;
        return list.places.count() == commits.len and list.key == keyOf(list.get());
    }
};

/// `first`, then the commits of `rest` it doesn't hold, in `gpa`: the commits read again of a
/// history followed by those loaded after them, which hold none of them while the history is
/// the same, and may where git reads it otherwise, as a shallow clone that fetched more of it.
/// Neither names a sha twice: each is a page the executor read (`parseLog`) or a list the model
/// holds (`CommitList`).
pub fn joined(gpa: Allocator, first: []const t.CommitInfo, rest: []const t.CommitInfo) []t.CommitInfo {
    var shas: std.StringHashMapUnmanaged(void) = .empty;
    defer shas.deinit(gpa);
    must(shas.ensureTotalCapacity(gpa, @intCast(first.len)));
    for (first) |commit| shas.putAssumeCapacity(commit.sha, {});
    Always.at(.commit_listed_once, shas.count() == first.len);
    var out: std.ArrayList(t.CommitInfo) = .empty;
    must(out.ensureTotalCapacity(gpa, first.len + rest.len));
    out.appendSliceAssumeCapacity(first);
    for (rest) |commit| if (!shas.contains(commit.sha)) out.appendAssumeCapacity(commit);
    return must(out.toOwnedSlice(gpa));
}

test "the commits loaded after those read again are joined to them, but those they hold" {
    const gpa = std.testing.allocator;
    const out = joined(gpa, &.{ named("a"), named("b") }, &.{ named("b"), named("c") });
    defer gpa.free(out);
    try std.testing.expectEqual(3, out.len);
    for ([_][]const u8{ "a", "b", "c" }, out) |sha, commit| try std.testing.expectEqualStrings(sha, commit.sha);
}

fn named(sha: []const u8) t.CommitInfo {
    return .{ .sha = sha, .summary = sha, .pushed = false, .tags = &.{} };
}

test "a list finds each commit by its sha, at the place it holds it" {
    const gpa = std.testing.allocator;
    var list: CommitList = .{};
    defer list.deinit(gpa);
    try std.testing.expect(list.agrees());
    try std.testing.expectEqual(null, list.placeOf("a"));
    list.set(gpa, &.{ named("c"), named("b"), named("a") });
    try std.testing.expect(list.agrees());
    try std.testing.expectEqual(2, list.placeOf("a"));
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
