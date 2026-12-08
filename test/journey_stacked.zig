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
