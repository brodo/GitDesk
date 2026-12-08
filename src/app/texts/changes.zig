//! The words of the changes view and of the commit: the commit button, the
//! labels over the files, the counts and the filter, the options of the next
//! commit, and the gutter's menu.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const t = core.t;
const must = uim.must;
const plural = @import("words.zig").plural;
const shortSha = @import("words.zig").shortSha;

/// The title of the commit button: amending the last commit, or committing
/// the `included` files to `branch`; on no branch, null, "Commit" alone, as GitHub Desktop's says.
pub fn commitButton(a: Allocator, amending: bool, included: usize, branch: ?[]const u8) []const u8 {
    if (amending) return "Amend last commit";
    const to = branch orelse return "Commit";
    if (included == 0) return must(a.print("Commit to {s}", .{to}));
    return must(a.print("Commit {d} {s} to {s}", .{ included, if (included == 1) "file" else "files", to }));
}

/// Which branch the changes are on: "Branch: main". While a rebase waits, the branch it rebases,
/// `rebased`, as GitHub Desktop's toolbar names it there: "Rebasing topic". On no branch, null, the
/// commit `head` HEAD is at, by the first characters of its sha, as GitHub Desktop's toolbar names
/// it: "On 4e99f16".
pub fn branchLabel(a: Allocator, branch: ?[]const u8, rebased: ?[]const u8, head: ?[]const u8) []const u8 {
    if (rebased) |name| return must(a.print("Rebasing {s}", .{name}));
    if (branch) |name| return must(a.print("Branch: {s}", .{name}));
    return must(a.print("On {s}", .{shortSha(head orelse return "Detached HEAD")}));
}

/// The commit just made, by its summary.
pub fn lastCommit(a: Allocator, summary: []const u8) []const u8 {
    return must(a.print("Committed: {s}", .{summary}));
}

/// What amend mode amends: the last commit, by its summary while the status lists it.
pub fn amendingCommit(a: Allocator, summary: ?[]const u8) []const u8 {
    return must(a.print("Amending: {s}", .{summary orelse return "Amending the last commit"}));
}

/// The item of a changed file's menu that ignores every file of its
/// `extension`, which holds its dot.
pub fn ignoreExtension(a: Allocator, extension: []const u8) []const u8 {
    return must(a.print("Ignore All *{s} Files (Add to .gitignore)", .{extension}));
}

/// The item of a changed file's menu that tracks the file with Git LFS, or untracks it where
/// `.gitattributes` tracks it by its name.
pub fn lfsFile(untrack: bool) []const u8 {
    return if (untrack) "Untrack from Git LFS" else "Track with Git LFS";
}

/// The item of a changed file's menu that tracks every file of its `extension`, which holds its
/// dot, with Git LFS, or untracks them where `.gitattributes` tracks them.
pub fn lfsExtension(a: Allocator, extension: []const u8, untrack: bool) []const u8 {
    if (untrack) return must(a.print("Untrack All *{s} Files from Git LFS", .{extension}));
    return must(a.print("Track All *{s} Files with Git LFS", .{extension}));
}

/// The item of the gutter's menu that discards `count` changed lines; null for none.
pub fn discardLines(a: Allocator, count: usize) ?[]const u8 {
    if (count == 0) return null;
    if (count == 1) return "Discard Line\u{2026}";
    return must(a.print("Discard {d} Lines\u{2026}", .{count}));
}

/// How many files changed, in the working tree or in selected commits: "1 changed file",
/// "3 changed files".
pub fn changedFiles(a: Allocator, count: usize) []const u8 {
    return must(a.print("{d} changed {s}", .{ count, plural(count, "file", "files") }));
}

/// How many changed files the changes view lists, `shown` of `total`, as its header says it: all of
/// them alone while the filter hides none, "12 changed files", else "3 of 12 changed files"
/// (docs/adr/index.md#0153).
pub fn shownFiles(a: Allocator, shown: usize, total: usize) []const u8 {
    if (shown == total) return changedFiles(a, total);
    return must(a.print("{d} of {d} changed {s}", .{ shown, total, plural(total, "file", "files") }));
}

/// Why the changes view lists no file while the working tree has `total` changed files: the filter
/// hides them all.
pub fn filterHidesAll(a: Allocator, total: usize) []const u8 {
    if (total == 1) return "The changed file doesn't match the filter";
    return must(a.print("None of the {d} changed files matches the filter", .{total}));
}

/// An option of the filter with how many changed files it holds for: "New files (3)".
pub fn filterOption(a: Allocator, option: t.FilterOption, count: u32) []const u8 {
    return must(a.print("{s} ({d})", .{ option.text(), count }));
}

/// An option of the next commit as its menu offers it.
pub fn commitOption(option: t.CommitOption) []const u8 {
    return switch (option) {
        .bypassHooks => "Bypass Commit Hooks",
        .signedOffBy => "Add Signed-off-by",
        .allowEmpty => "Allow Empty Commit",
    };
}

/// How many options of the next commit are on, as the button of their menu shows it: "1 option",
/// "2 options".
pub fn commitOptionsOn(a: Allocator, count: usize) []const u8 {
    return must(a.print("{d} {s}", .{ count, plural(count, "option", "options") }));
}

test "the commit button says what a click commits" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Amend last commit", commitButton(a, true, 2, "main"));
    try std.testing.expectEqualStrings("Commit to main", commitButton(a, false, 0, "main"));
    try std.testing.expectEqualStrings("Commit 1 file to main", commitButton(a, false, 1, "main"));
    try std.testing.expectEqualStrings("Commit 3 files to main", commitButton(a, false, 3, "main"));
    try std.testing.expectEqualStrings("Commit", commitButton(a, false, 3, null));
}

test "the labels of the changes view" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Branch: main", branchLabel(a, "main", null, null));
    try std.testing.expectEqualStrings("On 4e99f16", branchLabel(a, null, null, "4e99f16c0a1b"));
    try std.testing.expectEqualStrings("Rebasing topic", branchLabel(a, null, "topic", "4e99f16c0a1b"));
    try std.testing.expectEqualStrings("Committed: Fix it", lastCommit(a, "Fix it"));
    try std.testing.expectEqualStrings("Amending: Fix it", amendingCommit(a, "Fix it"));
    try std.testing.expectEqualStrings("Amending the last commit", amendingCommit(a, null));
    try std.testing.expectEqualStrings("Ignore All *.txt Files (Add to .gitignore)", ignoreExtension(a, ".txt"));
    try std.testing.expectEqualStrings("Add Signed-off-by", commitOption(.signedOffBy));
    try std.testing.expectEqualStrings("1 option", commitOptionsOn(a, 1));
    try std.testing.expectEqualStrings("3 options", commitOptionsOn(a, 3));
}

test "the gutter's menu counts the lines it discards" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqual(null, discardLines(a, 0));
    try std.testing.expectEqualStrings("Discard Line\u{2026}", discardLines(a, 1).?);
    try std.testing.expectEqualStrings("Discard 3 Lines\u{2026}", discardLines(a, 3).?);
    // A mark of the gutter says what a click on it does, as `diff.hunk.toggleInclude` toggles.
    try std.testing.expectEqualStrings(
        "Partly included in the next commit: click to include all of it",
        t.Inclusion.text(.some),
    );
}

test "the changes view counts the files that show against all, and the options of the filter count theirs" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("3 changed files", changedFiles(a, 3));
    try expectEqualStrings("12 changed files", shownFiles(a, 12, 12));
    try expectEqualStrings("3 of 12 changed files", shownFiles(a, 3, 12));
    try expectEqualStrings("0 of 1 changed file", shownFiles(a, 0, 1));
    try expectEqualStrings("The changed file doesn't match the filter", filterHidesAll(a, 1));
    try expectEqualStrings("None of the 12 changed files matches the filter", filterHidesAll(a, 12));
    try expectEqualStrings("Included in commit (3)", filterOption(a, .included, 3));
    try expectEqualStrings("Deleted files (0)", filterOption(a, .deleted, 0));
}
