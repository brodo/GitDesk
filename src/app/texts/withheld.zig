//! Why an action of a control is not offered, the control's help while it is dimmed: a sentence of
//! at most 75 characters, with no period, that says what to do where something can be done
//! (docs/adr/0230-the-ui-machine-and-its-format.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const M = core.M;
const t = core.t;
const must = uim.must;
const plural = @import("words.zig").plural;

/// Shown only in the list of repositories over the blank slate, which offers the actions of a
/// repository with none open.
const no_repository = "No repository is open";

/// Why Fetch is not offered.
pub fn fetchWithheld(reason: t.FetchWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .noRemote => "The repository has no remote to fetch from",
    };
}

/// Why Pull is not offered.
pub fn pullWithheld(reason: t.PullWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .noRemote => "The repository has no remote to pull from",
        .unpublished => "The branch is not published: publish it first",
        .upToDate => "The branch is up to date: there is nothing to pull",
        .ahead => "The remote has no commits to pull: push yours instead",
    };
}

/// Why Push is not offered.
pub fn pushWithheld(reason: t.PushWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .upToDate => "The branch is up to date: there is nothing to push",
        .behind => "The remote has commits the branch doesn't: pull them first",
        .diverged => "The branch and its remote have diverged: pull first",
    };
}

/// Why Stash All Changes is not offered.
pub fn stashWithheld(reason: t.StashWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .noChanges => "There are no changes to stash",
        .notOnBranch => "Changes are stashed on a branch with a commit: check one out first",
    };
}

/// Why Delete… of the current branch is not offered.
pub fn deleteBranchWithheld(reason: t.DeleteBranchWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .defaultBranch => "The default branch can't be deleted",
    };
}

/// Why the commit is not offered, with the number of files still `conflicted`.
pub fn commitWithheld(a: Allocator, reason: t.CommitWithheld, conflicted: u32) []const u8 {
    return switch (reason) {
        .nothingIncluded => "Include one or more changed files to commit",
        .conflicted => resolveFirst(a, conflicted),
    };
}

/// Why continuing is not offered, for `reason`, with the number of files still `conflicted`; at a
/// patch not applied, a rebase's is a commit, as `operation` says
/// (docs/adr/index.md#0178).
pub fn continueWithheld(
    a: Allocator,
    reason: t.ContinueWithheld,
    operation: ?t.Operation,
    conflicted: u32,
) []const u8 {
    return switch (reason) {
        .nothingWaits => "Nothing waits to be continued",
        .conflictsLeft => "Nothing waits to be continued: resolving the last conflicted file ends this",
        .conflicted => resolveFirst(a, conflicted),
        .changesAtEditStop => "Commit or discard your changes to tracked files to continue the rebase",
        .patchNotApplied => if (operation == .rebase)
            "None of the commit's changes are applied: skip it instead"
        else
            "None of the patch's changes are applied: skip it instead",
    };
}

/// That the `conflicted` files are to be resolved first.
fn resolveFirst(a: Allocator, conflicted: u32) []const u8 {
    return must(a.print("Resolve {d} conflicted {s} first", .{ conflicted, plural(conflicted, "file", "files") }));
}

/// Why merging the branch compared is not offered.
pub fn mergeComparedWithheld(reason: t.MergeComparedWithheld) []const u8 {
    return switch (reason) {
        .notComparing => "Choose a branch to compare first",
        .nothingBehind => "The current branch has every commit of the branch compared",
    };
}

/// Why `action`, which acts on the history of the current branch, is not offered while the history
/// shows another branch.
pub fn otherBranchWithheld(action: M.Action) []const u8 {
    return switch (action) {
        .@"compare.branch.select" => "Check out the branch shown to compare it with another",
        else => "Check out the branch shown to change its commits",
    };
}

/// Why an item of the menu Commit is not offered, for a reason of any of the conditions of the
/// commits selected, whose cases share their names (`t.ReorderWithheld` and the others).
pub fn selectedCommitsWithheld(comptime Reason: type, reason: Reason) []const u8 {
    return switch (reason) {
        inline else => |r| comptime selectedCommitsWords(@tagName(r)),
    };
}

fn selectedCommitsWords(comptime name: []const u8) []const u8 {
    const words = .{
        .{ "moving", "Finish moving the commits first" },
        .{ "otherBranch", "Check out the branch shown to change its commits" },
        .{ "comparing", "Clear the comparison to reorder the history's commits" },
        .{ "notOne", "Select one commit" },
        .{ "noneSelected", "Select the commits to reorder" },
        .{ "notHead", "Only the latest commit of the branch can be amended" },
        .{ "head", "The latest commit of the branch is checked out already" },
        .{ "pushed", "The remote has this commit: reset to one that is not pushed" },
        .{ "notRewritable", "A merge commit is in the way: reorder commits after the last merge" },
        .{ "untagged", "The commit has no tag" },
    };
    for (words) |w| if (std.mem.eql(u8, w[0], name)) return w[1];
    @compileError("no words for the reason " ++ name);
}

test "why continuing is not offered is worded for each reason, with the files still conflicted" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Nothing waits to be continued", continueWithheld(a, .nothingWaits, null, 0));
    try expectEqualStrings(
        "Nothing waits to be continued: resolving the last conflicted file ends this",
        continueWithheld(a, .conflictsLeft, .conflictsLeft, 1),
    );
    try expectEqualStrings("Resolve 1 conflicted file first", continueWithheld(a, .conflicted, .merge, 1));
    try expectEqualStrings("Resolve 3 conflicted files first", continueWithheld(a, .conflicted, .merge, 3));
    try expectEqualStrings(
        "Commit or discard your changes to tracked files to continue the rebase",
        continueWithheld(a, .changesAtEditStop, .rebase, 0),
    );
    try expectEqualStrings(
        "None of the patch's changes are applied: skip it instead",
        continueWithheld(a, .patchNotApplied, .am, 0),
    );
    try expectEqualStrings(
        "None of the commit's changes are applied: skip it instead",
        continueWithheld(a, .patchNotApplied, .rebase, 0),
    );
}
