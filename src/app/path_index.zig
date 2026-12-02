//! `PathIndex`: a set of paths for lookups in constant time, over paths
//! that another value of the model owns. The model rebuilds it whenever
//! that value changes, so its keys never outlive what they point into.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const must = uim.must;
const Always = uim.Always;

pub const PathIndex = struct {
    map: std.StringHashMapUnmanaged(void) = .empty,

    pub fn deinit(index: *PathIndex, gpa: Allocator) void {
        index.map.deinit(gpa);
        index.* = undefined;
    }

    /// Forgets every path, and keeps the memory for the next ones.
    pub fn clear(index: *PathIndex) void {
        index.map.clearRetainingCapacity();
    }

    /// Adds `path`, which must outlive the index or its next `clear`.
    pub fn add(index: *PathIndex, gpa: Allocator, path: []const u8) void {
        must(index.map.put(gpa, path, {}));
    }

    /// Holds the paths of `paths` and no others. They must outlive the index or its next `clear`.
    pub fn reset(index: *PathIndex, gpa: Allocator, paths: []const []const u8) void {
        index.clear();
        must(index.map.ensureTotalCapacity(gpa, @intCast(paths.len)));
        for (paths) |path| index.map.putAssumeCapacity(path, {});
        // A path twice among them is held once.
        Always.at(.path_indexed_once, index.map.count() <= paths.len);
        Always.at(.index_empty_only_without_paths, (index.map.count() == 0) == (paths.len == 0));
    }

    /// How many paths the index holds.
    pub fn count(index: *const PathIndex) usize {
        return index.map.count();
    }

    pub fn contains(index: *const PathIndex, path: []const u8) bool {
        return index.map.contains(path);
    }
};

test "an index holds the paths it was last given" {
    const gpa = std.testing.allocator;
    var index: PathIndex = .{};
    defer index.deinit(gpa);
    index.reset(gpa, &.{ "a", "b/c" });
    try std.testing.expect(index.contains("b/c"));
    try std.testing.expect(!index.contains("b"));
    index.reset(gpa, &.{"d"});
    try std.testing.expect(!index.contains("a"));
    index.add(gpa, "e");
    try std.testing.expect(index.contains("d") and index.contains("e"));
    index.clear();
    try std.testing.expect(!index.contains("d"));
}
