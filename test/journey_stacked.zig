//! Journeys: a branch stacked on the branch it is made from, and the mark of a row whose parent has
//! commits it lacks (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// A stack of two on `main`.
const branches: []const []const u8 = &.{ "main", "feature/api", "feature/ui" };

/// The row of the local branch `name` in the sidebar of the changes.
fn rowOf(j: *Journey, name: []const u8) !t.BranchRow {
    const rows = (try j.modelOf(.ChangesView)).chrome.sidebar.branches;
    for (rows) |row| if (row.branch) |branch| if (std.mem.eql(u8, branch, name)) return row;
    return error.TestExpectedRow;
}

test "a branch based on the one checked out is stacked on it, one made from a commit on none" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = branches, .branch = "feature/api" }) });
    j.send(.@"branch.new.open", {});
    const explained = (try j.shown()).top().view_model.CreateBranchDialog.explanation.?;
    const said = "Your new branch will be based on your currently checked out branch (feature/api), and stacked on it.";
    try expectEqualStrings(said, explained);
    j.edit(.{ .CreateBranchDialog = .{ .name = "feature/ui-2" } });
    j.send(.@"dialog.submit", {});
    const create = (try j.request(.@"Op.CreateBranch")).request.@"Op.CreateBranch";
    try expectEqual(null, create.from);
    try expectEqualStrings("feature/api", create.parent.?);
    try expectEqualStrings("feature/api", (try j.step(.@"Op.CreateBranch", .@"Git.Branch")).parent.?);
}

test "a branch made from a commit or a detached HEAD is stacked on none" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = branches, .branch = "feature/api" }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.createBranch", {});
    j.edit(.{ .CreateBranchDialog = .{ .name = "topic" } });
    j.send(.@"dialog.submit", {});
    try expectEqual(null, (try j.request(.@"Op.CreateBranch")).request.@"Op.CreateBranch".parent);

    const d = try Journey.start(.{});
    defer d.destroy();
    d.notify(.{ .status = d.status(.{ .tip = .detached, .branch = "" }) });
    d.send(.@"branch.new.open", {});
    d.edit(.{ .CreateBranchDialog = .{ .name = "topic" } });
    d.send(.@"dialog.submit", {});
    try expectEqual(null, (try d.request(.@"Op.CreateBranch")).request.@"Op.CreateBranch".parent);
}

/// The tips of the stack: `feature/api` on `main`, `feature/ui` on `feature/api`.
const stacked_tips: []const t.BranchTip = &.{
    .{ .branch = "main", .committed = 0 },
    .{ .branch = "feature/api", .committed = 0, .parent = "main" },
    .{ .branch = "feature/ui", .committed = 0, .parent = "feature/api" },
};

/// The titles of `items` and which is checked: "None, *main, feature/ui".
fn itemsSaid(j: *Journey, items: []const t.BranchParentItem) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(j.arena.allocator());
    for (items, 0..) |item, i| {
        try out.writer.print("{s}{s}{s}", .{ if (i == 0) "" else ", ", if (item.checked) "*" else "", item.title });
    }
    return out.written();
}

test "Parent Branch offers None and the branches that make no loop, the parent checked, and keeps a choice" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const on_api = j.status(.{ .branches = branches, .branch = "feature/api", .branchTips = stacked_tips });
    j.notify(.{ .status = on_api });
    // feature/ui is stacked on feature/api, which is not offered the branch stacked on it.
    j.send(.@"branch.contextMenu", .{ .branch = "feature/api" });
    const menu = (try j.shown()).top().view_model.BranchContextMenu;
    try expectEqualStrings("None, *main", try itemsSaid(j, menu.parents));
    j.send(.@"branch.contextMenu", .{ .branch = "feature/ui" });
    const ui = (try j.shown()).top().view_model.BranchContextMenu;
    try expectEqualStrings("None, main, *feature/api", try itemsSaid(j, ui.parents));
    try expectEqualStrings("feature/api", ui.parents[2].parent.?);
    // The Branch menu has the items of the branch checked out.
    const chrome = (try j.modelOf(.ChangesView)).chrome;
    try expectEqualStrings("None, *main", try itemsSaid(j, chrome.parentBranches));
    try expectEqualStrings("feature/api", chrome.parentBranches[1].branch);

    // A choice is kept at once, by git's config, and the status read again.
    j.send(.@"branch.parent.set", .{ .branch = "feature/ui", .parent = "main" });
    const set = try j.step(.@"Op.SetParentBranch", .@"Git.SetParent");
    try expectEqualStrings("feature/ui", set.branch);
    try expectEqualStrings("main", set.parent.?);
    try j.finishWith(.@"Op.SetParentBranch", on_api);
    try j.expectStack(&.{.ChangesView});
    // None, from the Branch menu, for the branch checked out.
    j.send(.@"branch.parent.set", .{ .branch = "feature/api" });
    try expectEqual(null, (try j.step(.@"Op.SetParentBranch", .@"Git.SetParent")).parent);
}

test "Parent Branch refuses a loop, and a branch the repository lacks, asking git nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = branches, .branchTips = stacked_tips }) });
    for ([_]t.BranchParentPick{
        .{ .branch = "feature/api", .parent = "feature/ui" },
        .{ .branch = "main", .parent = "feature/ui" },
        .{ .branch = "feature/ui", .parent = "feature/ui" },
        .{ .branch = "feature/ui", .parent = "gone" },
        .{ .branch = "gone", .parent = "main" },
    }) |pick| {
        j.send(.@"branch.parent.set", pick);
        try expectEqual(0, j.unresolved());
        try expectEqual(.@"Input.Invalid", (try j.shown()).@"error".?.name);
        j.send(.@"dialog.submit", {});
    }
}

/// A stack whose middle moved on: `feature/api` on `main` at `m1`, its tip, and `feature/ui` on
/// `feature/api` at `a1`, which is at `a2` now.
const behind_tips: []const t.BranchTip = &.{
    .{ .branch = "main", .committed = 0 },
    .{ .branch = "feature/api", .committed = 0, .parent = "main", .base = "m1" },
    .{ .branch = "feature/ui", .committed = 0, .parent = "feature/api", .base = "a1", .behindParent = 1 },
};
const behind_counts: []const t.BranchCount = &.{
    .{ .branch = "main", .tip = "m1" },
    .{ .branch = "feature/api", .tip = "a2" },
    .{ .branch = "feature/ui", .tip = "u1" },
};

test "Restack brings a branch and those under it onto their parents, the lowest first, and checks out again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const on_main = j.status(.{
        .branches = branches,
        .branchTips = behind_tips,
        .branchCounts = behind_counts,
        .changes = &.{},
    });
    j.notify(.{ .status = on_main });
    j.send(.@"branch.contextMenu", .{ .branch = "feature/ui" });
    try expect(try j.can(.@"branch.restack"));
    j.send(.@"branch.restack", {});
    const restack = try j.step(.@"Op.Restack", .@"Git.Restack");
    try expectEqual(2, restack.steps.len);
    try expectEqualStrings("feature/api", restack.steps[0].branch);
    try expectEqualStrings("main", restack.steps[0].parent);
    try expectEqualStrings("m1", restack.steps[0].base.?);
    try expectEqualStrings("feature/ui", restack.steps[1].branch);
    try expectEqualStrings("feature/api", restack.steps[1].parent);
    try expectEqualStrings("a1", restack.steps[1].base.?);
    try expectEqualStrings("main", restack.back.?);
    try j.finishWith(.@"Op.Restack", on_main);
    try j.expectStack(&.{.ChangesView});

    // feature/api alone is on its parent's tip, and so up to date; main is stacked on none.
    j.send(.@"branch.contextMenu", .{ .branch = "feature/api" });
    try expectWithheld(j, .upToDate);
    j.send(.dismiss, {});
    try expectWithheld(j, .noParent);
}

test "Restack is withheld while a branch of the stack is checked out in another worktree" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{
        .branches = branches,
        .branchTips = behind_tips,
        .branchCounts = behind_counts,
        .worktrees = &.{
            .{ .path = "/repo", .branch = "main", .main = true },
            .{ .path = "/repo-api", .branch = "feature/api" },
        },
    }) });
    j.send(.@"branch.contextMenu", .{ .branch = "feature/ui" });
    try expectWithheld(j, .inWorktree);
}

/// Restack is withheld for `reason`.
fn expectWithheld(j: *Journey, reason: t.RestackWithheld) !void {
    const held = (try j.withheld(.@"branch.restack")) orelse return error.TestExpectedWithheld;
    try expectEqual(journey.M.reasonOf(.canRestack, reason), held.reason);
}

test "the history's bar restacks the current branch, warning of the force push and stashing the changes first" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const on_ui = j.status(.{
        .branches = branches,
        .branch = "feature/ui",
        .published = &.{ "main", "feature/api" },
        .branchTips = behind_tips,
        .branchCounts = behind_counts,
    });
    j.notify(.{ .status = on_ui });
    j.send(.@"area.select", .{ .area = .history });
    const bar = (try j.modelOf(.HistoryView)).behindParent.?;
    try expectEqualStrings("feature/ui is 1 commit behind its parent feature/api.", bar.text);
    // feature/api is on the remote: the warning first, then the question to stash the changes.
    j.send(.@"branch.restack", {});
    try j.expectStack(&.{ .HistoryView, .ConfirmRebaseForcePushDialog });
    const warned = (try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.confirmation;
    try expectEqualStrings("Restack Will Require Force Push", warned.title);
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    j.send(.@"dialog.submit", {});
    const restack = (try j.request(.@"Op.StashAndRestack")).request.@"Op.StashAndRestack";
    try expectEqual(2, restack.steps.len);
    // The rebase ends on feature/ui, which needs no checkout after it.
    try expectEqual(null, restack.back);
    try j.answer(.@"Op.StashAndRestack", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.finishWith(.@"Op.StashAndRestack", on_ui);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Restack", .@"Git.StashPop", .@"Git.Status" });
}

test "a row is marked behind its parent where the status counts commits of the parent it lacks" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const tips: []const t.BranchTip = &.{
        .{ .branch = "main", .committed = 0 },
        .{ .branch = "feature/api", .committed = 0, .parent = "main" },
        .{ .branch = "feature/ui", .committed = 0, .parent = "feature/api", .behindParent = 2 },
    };
    j.notify(.{ .status = j.status(.{ .branches = branches, .branchTips = tips }) });
    try expect((try rowOf(j, "feature/ui")).behindParent);
    // Stacked on the default branch, which the status counts nothing of.
    try expect(!(try rowOf(j, "feature/api")).behindParent);
    try expect(!(try rowOf(j, "main")).behindParent);

    // Restacked, it is marked no more.
    const restacked: []const t.BranchTip = &.{
        .{ .branch = "main", .committed = 0 },
        .{ .branch = "feature/api", .committed = 0, .parent = "main" },
        .{ .branch = "feature/ui", .committed = 0, .parent = "feature/api" },
    };
    j.notify(.{ .status = j.status(.{ .branches = branches, .branchTips = restacked }) });
    try expect(!(try rowOf(j, "feature/ui")).behindParent);
}
