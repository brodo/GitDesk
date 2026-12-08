//! Git LFS in the app core: the pattern of `.gitattributes` a file is tracked by, as Git LFS
//! writes it, which tells Track with Git LFS from Untrack, and the sizes a diff of a file it
//! stores shows.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const t = @import("../app.zig").t;
const image_diffs = @import("image_diffs.zig");
const must = uim.must;

/// What the diff of a file stored with Git LFS says: that it is, over "Size: 4.2 MiB", the size of
/// the file a diff of a pointer adds or deletes, or "Size: 1.5 MiB → 4.2 MiB", the old size and
/// the new one of the file it changes, as an image's diff words sizes.
pub fn diffText(a: Allocator, of: t.LfsSizes) []const u8 {
    var old: [32]u8 = undefined;
    var new: [32]u8 = undefined;
    const before = if (of.before) |bytes| image_diffs.formatBytes(&old, @intCast(bytes)) else null;
    const after = if (of.after) |bytes| image_diffs.formatBytes(&new, @intCast(bytes)) else null;
    const words = t.DiffArea.text(.lfs);
    if (before != null and after != null)
        return must(a.print("{s}\nSize: {s} \u{2192} {s}", .{ words, before.?, after.? }));
    return must(a.print("{s}\nSize: {s}", .{ words, (before orelse after).? }));
}

/// The pattern of the file at `path` alone, as `git lfs track --filename` writes it into
/// `.gitattributes`: a space as `[[:space:]]`, and `#`, `*`, `?`, `[` and `]` after a backslash,
/// so that none is read as a glob (`test/exec_test.zig`, "a file and an extension are tracked
/// with Git LFS, and untracked").
pub fn pattern(a: Allocator, path: []const u8) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (path) |c| switch (c) {
        ' ' => must(out.appendSlice(a, "[[:space:]]")),
        '#', '*', '?', '[', ']' => must(out.appendSlice(a, &.{ '\\', c })),
        else => must(out.append(a, c)),
    };
    return must(out.toOwnedSlice(a));
}

/// The pattern of every file of the extension `extension`, with its dot: `*.psd`.
pub fn extensionPattern(a: Allocator, extension: []const u8) []const u8 {
    return must(a.print("*{s}", .{extension}));
}

/// Whether `patterns`, those `.gitattributes` stores with Git LFS (`Status.lfsPatterns`), holds
/// `wanted` as it is written.
pub fn tracked(patterns: []const []const u8, wanted: []const u8) bool {
    for (patterns) |p| if (std.mem.eql(u8, p, wanted)) return true;
    return false;
}

test "a file's pattern is its path with what Git LFS escapes escaped" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("art/cover.psd", pattern(a, "art/cover.psd"));
    try std.testing.expectEqualStrings("we[[:space:]]ird\\[1\\].bin", pattern(a, "we ird[1].bin"));
    try std.testing.expectEqualStrings("st\\*r\\?.bin", pattern(a, "st*r?.bin"));
    try std.testing.expectEqualStrings("*.psd", extensionPattern(a, ".psd"));
    try std.testing.expect(tracked(&.{ "*.psd", "art/cover.psd" }, "art/cover.psd"));
    try std.testing.expect(!tracked(&.{"*.psd"}, "art/cover.psd"));
}

test "a diff of a file stored with Git LFS gives its size, or its old size and its new one" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const stored = "This file is stored with Git LFS\n";
    try std.testing.expectEqualStrings(stored ++ "Size: 1.5 KiB", diffText(a, .{ .after = 1536 }));
    try std.testing.expectEqualStrings(stored ++ "Size: 512 B", diffText(a, .{ .before = 512 }));
    const changed = diffText(a, .{ .before = 1024, .after = 4404019 });
    try std.testing.expectEqualStrings(stored ++ "Size: 1 KiB \u{2192} 4.2 MiB", changed);
}
