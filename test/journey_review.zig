//! Journeys: a local branch marked "Fully merged" or "Stale" against the default branch, in
//! Branches and in Pinned, and the review of the branches, which lists them and deletes those
//! picked, as Tower's Branches Review (docs/decisions.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The journeys' time, in seconds since 1970-01-01 00:00 UTC.
const now = @divFloor(journey.started, std.time.ms_per_s);
const day = std.time.s_per_day;

/// The local branches: `done` fully merged into main, `old` without a commit for 200 days, `wip`
/// neither, `fresh` at main's tip, `elsewhere` fully merged and checked out in another worktree.
const branches: []const []const u8 = &.{ "main", "done", "elsewhere", "fresh", "old", "wip" };
const tips: []const t.BranchTip = &.{
    .{ .branch = "done", .committed = now - 3 * day, .merged = true },
    .{ .branch = "elsewhere", .committed = now - day, .merged = true },
    .{ .branch = "fresh", .committed = now - day },
    .{ .branch = "main", .committed = now - day },
    .{ .branch = "old", .committed = now - 200 * day },
    .{ .branch = "wip", .committed = now - 2 * day },
};
const worktrees: []const t.WorktreeInfo = &.{
    .{ .path = journey.demo, .branch = "main", .main = true },
    .{ .path = "/tmp/wt-1", .branch = "elsewhere" },
};

fn marked(j: *Journey) t.Status {
    return j.status(.{ .branches = branches, .branchTips = tips, .worktrees = worktrees });
}

/// The row of `branch` among `rows`.
fn rowOf(rows: []const t.BranchRow, branch: []const u8) !t.BranchRow {
    for (rows) |row| if (row.branch) |name| if (std.mem.eql(u8, name, branch)) return row;
    return error.TestExpectedRow;
}

test "a branch fully merged into the default one, and one without a commit for six months, are marked" {
    const j = try Journey.start(.{ .pinned_branches = &.{.{ .repository = journey.demo, .branches = &.{"old"} }} });
    defer j.destroy();
    j.notify(.{ .status = marked(j) });
    const sidebar = (try j.modelOf(.ChangesView)).chrome.sidebar;
    const done = try rowOf(sidebar.branches, "done");
    try expect(done.merged and !done.stale);
    // At main's tip, as a branch just made: not merged.
    const fresh = try rowOf(sidebar.branches, "fresh");
    try expect(!fresh.merged and !fresh.stale);
    const main = try rowOf(sidebar.branches, "main");
    try expect(!main.merged and !main.stale and main.isDefault);
    // In Pinned, with its marks.
    const old = try rowOf(sidebar.pinnedBranches, "old");
    try expect(old.stale and !old.merged);
    try expect((try rowOf(sidebar.branches, "elsewhere")).merged);
}

test "the review lists the branches fully merged and stale, those merged picked, and deletes those picked" {
    const j = try Journey.start(.{ .pinned_branches = &.{.{ .repository = journey.demo, .branches = &.{"old"} }} });
    defer j.destroy();
    j.notify(.{ .status = marked(j) });
    try expect(try j.can(.@"branch.review.open"));
    j.send(.@"branch.review.open", {});
    try j.expectStack(&.{ .ChangesView, .BranchesReviewDialog });
    const opened = try j.modelOf(.BranchesReviewDialog);
    // Neither the default branch, nor one a worktree has checked out, nor one neither merged nor stale.
    try expectEqual(2, opened.rows.len);
    try expectEqualStrings("done", opened.rows[0].branch);
    try expect(opened.rows[0].merged and opened.rows[0].picked);
    try expectEqualStrings("Last commit 3 days ago", opened.rows[0].lastCommit);
    try expectEqualStrings("old", opened.rows[1].branch);
    try expect(opened.rows[1].stale and !opened.rows[1].picked);
    try expectEqualStrings("Delete 1 Branch", opened.primary);
    try expect(!opened.destructive);
    try expectEqual(null, opened.warning);
    try expectEqual(null, opened.empty);

    // A branch not fully merged picked warns, and leaves no button the default.
    j.send(.@"branchesReview.toggle", .{ .branch = "old" });
    const both = try j.modelOf(.BranchesReviewDialog);
    try expect(both.rows[1].picked);
    try expectEqualStrings("Delete 2 Branches", both.primary);
    try expect(both.destructive);
    try expectEqualStrings(
        "old is not fully merged into main: deleting it loses the commits main doesn't have. " ++
            "This action cannot be undone.",
        both.warning.?,
    );
    // A branch the review doesn't list is not picked.
    j.send(.@"branchesReview.toggle", .{ .branch = "wip" });
    try expectEqualStrings("Delete 2 Branches", (try j.modelOf(.BranchesReviewDialog)).primary);

    j.send(.@"branchesReview.delete", {});
    const first = try j.step(.@"Op.DeleteBranches", .@"Git.BranchDelete");
    try expectEqualStrings("done", first.branch);
    try expect(!first.deleteRemote and !first.mayAsk);
    try j.answer(.@"Op.DeleteBranches", .{ .@"Git.BranchDelete" = .{} });
    try expectEqualStrings("old", (try j.step(.@"Op.DeleteBranches", .@"Git.BranchDelete")).branch);
    try j.answer(.@"Op.DeleteBranches", .{ .@"Git.BranchDelete" = .{} });
    // The pin of the branch deleted goes.
    try expectEqual(0, (try j.step(.@"Op.DeleteBranches", .@"State.PinnedBranches")).branches.len);
    const left: []const []const u8 = &.{ "main", "elsewhere", "fresh", "wip" };
    try j.finishWith(.@"Op.DeleteBranches", j.status(.{ .branches = left, .worktrees = worktrees }));
    try j.expectStack(&.{.ChangesView});
}

test "a review with nothing picked deletes nothing, and one that lists no branch says so" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = marked(j) });
    j.send(.@"branch.review.open", {});
    j.send(.@"branchesReview.toggle", .{ .branch = "done" });
    try expect(!try j.can(.@"branchesReview.delete"));
    try expectEqualStrings("Delete Branches", (try j.modelOf(.BranchesReviewDialog)).primary);
    j.send(.@"dialog.cancel", {});

    j.notify(.{ .status = j.status(.{}) });
    j.send(.@"branch.review.open", {});
    const none = try j.modelOf(.BranchesReviewDialog);
    try expectEqual(0, none.rows.len);
    try expectEqualStrings("No branch is fully merged into main, and none is stale.", none.empty.?);
    try expect(!try j.can(.@"branchesReview.delete"));
}
