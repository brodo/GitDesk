//! The words of the area Issues: how many issues the list shows, what it says while it shows
//! none, what a field that finds an issue says while it lists none, how many are not pushed or
//! could not be merged, and how many of a milestone's issues or of an issue's sub-issues are done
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

/// What the list of a field that finds an issue says while it lists none: that none matches what
/// is `typed`, else that the field can take none.
pub fn nonePickable(typed: bool) []const u8 {
    return if (typed) "No issue matches" else "No issue can be picked";
}

/// Why a write of the description failed, which another edited since the person began, and what
/// the detail says over it then.
pub const description_changed = "The description changed since you began editing it. " ++
    "It is shown as it is now, and your text stays in the field: save it to write it over that.";

/// How many issues are not pushed, as the line under the list says it: "1 issue not pushed",
/// "3 issues not pushed".
pub fn notPushed(a: Allocator, count: u32) []const u8 {
    return must(a.print("{d} {s} not pushed", .{ count, plural(count, "issue", "issues") }));
}

/// How many issues git-native-issuez could not merge by itself, and what resolves them, as the line
/// under the list says it: "2 issues could not be merged by themselves: resolve them with git
/// issue".
pub fn unmerged(a: Allocator, count: u32) []const u8 {
    if (count == 1) return "1 issue could not be merged by itself: resolve it with git issue";
    return must(a.print("{d} issues could not be merged by themselves: resolve them with git issue", .{count}));
}

/// Who an issue is assigned to, as a card of the board names them, by their `login`: "@ada".
pub fn assignee(a: Allocator, login: []const u8) []const u8 {
    return must(a.print("@{s}", .{login}));
}

/// How many of some issues are done, of how many: "3/9".
pub fn progress(a: Allocator, done: u32, total: u32) []const u8 {
    return must(a.print("{d}/{d}", .{ done, total }));
}

/// An issue's ids on the forges, as `git issue show` lists them: "gh#40, codeberg#7"; null for none.
pub fn forgeIds(a: Allocator, ids: []const t.ForgeId) ?[]const u8 {
    if (ids.len == 0) return null;
    const each = must(a.alloc([]const u8, ids.len));
    for (each, ids) |*text, id| text.* = must(a.print("{s}#{d}", .{ id.label, id.number }));
    return must(std.mem.join(a, ", ", each));
}

/// The name of a workflow state + adds to the dialog Edit Columns, which its row starts with: the
/// first of "new-state", "new-state-2", … that no row has.
pub fn newState(a: Allocator, count: usize) []const u8 {
    if (count < 2) return "new-state";
    return must(a.print("new-state-{d}", .{count}));
}

/// What the dialog Edit Columns says under its list where states it removes have open issues:
/// how many, in which, and where they show then. "2 issues are in ready, which Save removes: they
/// show in a column of their own then, which takes no card."
pub fn removedStates(a: Allocator, count: u32, states: []const []const u8) []const u8 {
    const names = switch (states.len) {
        0, 1 => if (states.len == 1) states[0] else "",
        else => must(std.mem.concat(a, u8, &.{
            must(std.mem.join(a, ", ", states[0 .. states.len - 1])),
            " and ",
            states[states.len - 1],
        })),
    };
    const one = count == 1;
    return must(a.print("{d} {s} {s} in {s}, which Save removes: {s} in a column of {s} own then, " ++
        "which takes no card.", .{
        count,
        plural(count, "issue", "issues"),
        if (one) "is" else "are",
        names,
        if (one) "it shows" else "they show",
        if (one) "its" else "their",
    }));
}

test "the dialog Edit Columns says how many issues are in the states it removes" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings(
        "1 issue is in ready, which Save removes: it shows in a column of its own then, which takes no card.",
        removedStates(a, 1, &.{"ready"}),
    );
    try std.testing.expectEqualStrings(
        "3 issues are in ready, review and qa, which Save removes: they show in a column of their own " ++
            "then, which takes no card.",
        removedStates(a, 3, &.{ "ready", "review", "qa" }),
    );
    try std.testing.expectEqualStrings("new-state", newState(a, 1));
    try std.testing.expectEqualStrings("new-state-3", newState(a, 3));
}

test "an issue's forge ids are listed by their labels" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqual(null, forgeIds(a, &.{}));
    try std.testing.expectEqualStrings("gh#40, codeberg#7", forgeIds(a, &.{
        .{ .mirror = "github", .label = "gh", .number = 40 },
        .{ .mirror = "codeberg", .label = "codeberg", .number = 7 },
    }).?);
}

test "the list counts its issues by what it shows" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("1 open issue", issueCount(a, .open, 1));
    try std.testing.expectEqualStrings("3 closed issues", issueCount(a, .closed, 3));
    try std.testing.expectEqualStrings("0 open issues", issueCount(a, .open, 0));
    try std.testing.expectEqualStrings("1/3", progress(a, 1, 3));
    try std.testing.expectEqualStrings("1 issue not pushed", notPushed(a, 1));
    try std.testing.expectEqualStrings("3 issues not pushed", notPushed(a, 3));
    try std.testing.expectEqualStrings(
        "2 issues could not be merged by themselves: resolve them with git issue",
        unmerged(a, 2),
    );
}
