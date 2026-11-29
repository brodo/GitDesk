//! The words of the repositories, their worktrees and their branches as the
//! lists, the sidebar and the Branch menu name them, and of a repository that
//! can't be found.

const std = @import("std");
const Allocator = std.mem.Allocator;
const must = @import("uim").must;
const shortSha = @import("words.zig").shortSha;

/// The title of the view of a window whose repository, `name`, can't be found, as GitHub Desktop
/// words it.
pub fn missingTitle(a: Allocator, name: []const u8) []const u8 {
    return must(a.print("Can't find \u{201c}{s}\u{201d}", .{name}));
}

/// Where the repository that can't be found was, `path`.
pub fn lastSeenAt(a: Allocator, path: []const u8) []const u8 {
    return must(a.print("It was last seen at {s}.", .{path}));
}

/// The item of the Branch menu that merges the default branch `branch` into the current one.
pub fn updateFrom(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("Update from {s}", .{branch}));
}

/// Branch › Check Out, which names the branch the history shows: "Check Out feature/login", or
/// "Check Out Branch" for none
/// (docs/adr/index.md#0215).
pub fn checkOut(a: Allocator, branch: ?[]const u8) []const u8 {
    return must(a.print("Check Out {s}", .{branch orelse "Branch"}));
}

/// The alternate of a repository's row of the list, which opens it in a window of its own, by the
/// repository's name.
pub fn inNewWindow(a: Allocator, repository: []const u8) []const u8 {
    return must(a.print("{s} in New Window", .{repository}));
}

/// The mark of a row of a branch another worktree has checked out, by the worktree's name.
pub fn inWorktree(a: Allocator, worktree: []const u8) []const u8 {
    return must(a.print("In {s}", .{worktree}));
}

/// The mark of a row of a remote's branch that a local branch tracks, by the local branch's name.
pub fn trackedBy(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("Tracked by {s}", .{branch}));
}

/// What a worktree has checked out: its branch, or the commit `head` without one, by the first
/// characters of its sha: "Detached at 4e99f16".
pub fn checkedOut(a: Allocator, branch: ?[]const u8, head: ?[]const u8) []const u8 {
    if (branch) |name| return name;
    const sha = head orelse return "Detached";
    return must(a.print("Detached at {s}", .{shortSha(sha)}));
}

/// The count beside the title of a row of the sidebar: "12"; null for 0.
pub fn areaBadge(a: Allocator, count: usize) ?[]const u8 {
    if (count == 0) return null;
    return must(a.print("{d}", .{count}));
}
