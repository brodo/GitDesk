//! `StatusIndex`: what the view models and the filter look up in the status a window holds, for
//! lookups in constant time: its changed paths, its conflicted and its resolved paths, its
//! published branches and the worktrees other than the one open by the branch each has checked
//! out. Its keys point into the status held, and the window makes it again whenever it holds
//! another (`holdStatus`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const must = uim.must;
const Always = uim.Always;
const t = @import("gitdesk_machine").types;
const PathIndex = @import("path_index.zig").PathIndex;

pub const StatusIndex = struct {
    changed: PathIndex = .{},
    conflicted: PathIndex = .{},
    /// The files whose conflict is resolved while an operation waits or conflicts are left: those
    /// git holds resolved (`Status.resolved`), and those it holds conflicted whose markers were
    /// all edited out (`Conflict.resolvedByHand`).
    resolved: PathIndex = .{},
    published: PathIndex = .{},
    /// The folder of the worktree other than the one open that has each branch checked out, the
    /// first the status lists.
    elsewhere: std.StringHashMapUnmanaged([]const u8) = .empty,

    pub fn deinit(index: *StatusIndex, gpa: Allocator) void {
        index.changed.deinit(gpa);
        index.conflicted.deinit(gpa);
        index.resolved.deinit(gpa);
        index.published.deinit(gpa);
        index.elsewhere.deinit(gpa);
        index.* = undefined;
    }

    /// Forgets the status, and keeps the memory for the next one.
    pub fn clear(index: *StatusIndex) void {
        index.changed.clear();
        index.conflicted.clear();
        index.resolved.clear();
        index.published.clear();
        index.elsewhere.clearRetainingCapacity();
    }

    /// Indexes `status`, read in the working tree `open`. It must outlive the index or its next
    /// `clear`.
    pub fn reset(index: *StatusIndex, gpa: Allocator, status: t.Status, open: []const u8) void {
        index.clear();
        for (status.changes) |change| index.changed.add(gpa, change.path);
        for (status.conflicts) |conflict| {
            index.conflicted.add(gpa, conflict.path);
            if (conflict.resolvedByHand()) index.resolved.add(gpa, conflict.path);
        }
        for (status.resolved) |path| index.resolved.add(gpa, path);
        index.published.reset(gpa, status.published);
        for (status.worktrees) |worktree| if (worktree.branch) |branch| {
            if (std.mem.eql(u8, worktree.path, open)) continue;
            const entry = must(index.elsewhere.getOrPut(gpa, branch));
            if (!entry.found_existing) entry.value_ptr.* = worktree.path;
        };
        index.consistent(status);
    }

    /// The index holds what `status` names and nothing else. A status names a changed and a
    /// conflicted path once: the executor reads one change and one conflict of a path git names
    /// twice (`parseStatus`).
    pub fn consistent(index: *const StatusIndex, status: t.Status) void {
        Always.at(.index_of_the_changed_paths, index.changed.count() == status.changes.len);
        for (status.changes) |change| Always.at(.index_of_the_changed_paths, index.changed.contains(change.path));
        Always.at(.index_of_the_conflicted_paths, index.conflicted.count() == status.conflicts.len);
        for (status.conflicts) |conflict| {
            Always.at(.index_of_the_conflicted_paths, index.conflicted.contains(conflict.path));
        }
        Always.at(.index_of_the_resolved_paths, index.resolved.count() <= status.conflicts.len + status.resolved.len);
        for (status.resolved) |path| Always.at(.index_of_the_resolved_paths, index.resolved.contains(path));
        Always.at(.index_of_the_published_branches, index.published.count() <= status.published.len);
        Always.at(.index_of_the_branches_elsewhere, index.elsewhere.count() <= status.worktrees.len);
    }

    /// Whether it holds nothing.
    pub fn empty(index: *const StatusIndex) bool {
        return index.changed.count() == 0 and index.conflicted.count() == 0 and index.resolved.count() == 0 and
            index.published.count() == 0 and index.elsewhere.count() == 0;
    }
};

test "an index of a status finds its paths, those resolved, its branches and the worktrees elsewhere" {
    const gpa = std.testing.allocator;
    var index: StatusIndex = .{};
    defer index.deinit(gpa);
    const status: t.Status = .{
        .version = 1,
        .branch = "main",
        .defaultBranch = "main",
        .branches = &.{ "main", "topic" },
        .published = &.{"main"},
        .remote = true,
        .ahead = 0,
        .behind = 0,
        .unpushedTags = 0,
        .changes = &.{.{ .path = "a.txt", .kind = .modified }},
        .stash = false,
        .conflicts = &.{
            .{ .path = "b.txt", .head = .modified, .incoming = .modified },
            .{ .path = "c.txt", .head = .modified, .incoming = .modified, .marked = 0 },
        },
        .resolved = &.{"d.txt"},
        .commits = &.{},
        .totalCommits = 0,
        .worktrees = &.{
            .{ .path = "/r", .branch = "main", .main = true },
            .{ .path = "/w1", .branch = "topic" },
            .{ .path = "/w2", .branch = "topic" },
        },
    };
    index.reset(gpa, status, "/r");
    try std.testing.expect(index.changed.contains("a.txt") and !index.changed.contains("b.txt"));
    try std.testing.expect(index.conflicted.contains("b.txt") and !index.conflicted.contains("a.txt"));
    // A file is resolved where git holds it so, or holds it conflicted with no marker left.
    try std.testing.expect(index.resolved.contains("c.txt") and index.resolved.contains("d.txt"));
    try std.testing.expect(!index.resolved.contains("b.txt") and !index.conflicted.contains("d.txt"));
    try std.testing.expect(index.published.contains("main") and !index.published.contains("topic"));
    try std.testing.expectEqualStrings("/w1", index.elsewhere.get("topic").?);
    try std.testing.expect(index.elsewhere.get("main") == null);
    index.clear();
    try std.testing.expect(index.empty());
}
