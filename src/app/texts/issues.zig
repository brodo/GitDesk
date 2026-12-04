//! The words of the area Issues: how many issues the list shows, what it says while it shows
//! none, and how many of a milestone's issues or of an issue's sub-issues are done
//! (docs/adr/0286-issues-are-an-area-of-the-window.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const t = core.t;
const must = uim.must;
const plural = @import("words.zig").plural;

/// How many issues the list shows, by what it shows: "1 open issue", "3 closed issues".
pub fn issueCount(a: Allocator, state: t.IssueState, count: usize) []const u8 {
    const which = switch (state) {
        .open => "open",
        .closed => "closed",
    };
    return must(a.print("{d} {s} {s}", .{ count, which, plural(count, "issue", "issues") }));
}

/// What the list says while it shows none of the repository's issues: that the search or the
/// label hides them, else that none is open, or closed, in the milestone shown or at all.
pub fn noneShown(state: t.IssueState, filtered: bool) []const u8 {
    if (filtered) return "No issue matches the filter";
    return switch (state) {
        .open => "No open issues",
        .closed => "No closed issues",
    };
}

/// How many of some issues are done, of how many: "3/9".
pub fn progress(a: Allocator, done: u32, total: u32) []const u8 {
    return must(a.print("{d}/{d}", .{ done, total }));
}

test "the list counts its issues by what it shows" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("1 open issue", issueCount(a, .open, 1));
    try std.testing.expectEqualStrings("3 closed issues", issueCount(a, .closed, 3));
    try std.testing.expectEqualStrings("0 open issues", issueCount(a, .open, 0));
    try std.testing.expectEqualStrings("1/3", progress(a, 1, 3));
}
