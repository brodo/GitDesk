//! The words of the area Files: how many files its tree has, and what the gutter of a line says of
//! the commit that last changed it.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const M = core.M;
const t = core.t;
const must = uim.must;
const words = @import("words.zig");
const times = @import("times.zig");

/// How many files a tree has: "No files", "1 file", "128 files".
pub fn fileCount(a: Allocator, count: usize) []const u8 {
    if (count == 0) return M.texts.no_files;
    return must(a.print("{d} {s}", .{ count, words.plural(count, "file", "files") }));
}

/// What the second line of a run of one commit in the gutter says: its short sha and summary,
/// "4e99f16 Fix the tree".
pub fn blameCommit(a: Allocator, commit: t.BlameCommit) []const u8 {
    if (commit.summary.len == 0) return words.shortSha(commit.sha);
    return must(a.print("{s} {s}", .{ words.shortSha(commit.sha), commit.summary }));
}

/// The help of the gutter of a line: the commit's short sha and summary over who wrote it and
/// when, in full: "4e99f16 Fix the tree\nAda Lovelace · 2026-11-17 14:03 +0100".
pub fn blameHelp(a: Allocator, commit: t.BlameCommit) []const u8 {
    const author = commit.author orelse return blameCommit(a, commit);
    const when = times.date(a, author, true);
    return must(a.print("{s}\n{s} \u{00b7} {s}", .{ blameCommit(a, commit), author.name, when }));
}

test "a tree counts its files" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("No files", fileCount(a, 0));
    try std.testing.expectEqualStrings("1 file", fileCount(a, 1));
    try std.testing.expectEqualStrings("128 files", fileCount(a, 128));
}
