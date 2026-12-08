//! Git LFS in the app core: the pattern of `.gitattributes` a file is tracked by, as Git LFS
//! writes it, which tells Track with Git LFS from Untrack.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const must = uim.must;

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
