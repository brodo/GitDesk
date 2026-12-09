//! Journeys: a branch pinned to the top of the sidebar, by Pin and Unpin of its row's menu; its pin
//! through a rename and a delete in GitDesk, one deleted outside, and a removal of the repository
//! (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The local branches of the journeys: one deep in a folder, beside another of that folder.
const branches: []const []const u8 = &.{ "main", "feature-x", "release/2026-12", "release/2027-01" };

/// The sidebar of the changes in the event.
fn sidebar(j: *Journey) !t.Sidebar {
    return (try j.modelOf(.ChangesView)).chrome.sidebar;
}

/// Whether `rows` has the row of the id `id`.
fn hasRow(rows: []const t.BranchRow, id: []const u8) bool {
    for (rows) |row| if (std.mem.eql(u8, row.id, id)) return true;
    return false;
}

test "a branch pinned from its row's menu leaves the tree for the group over it, and Unpin puts it back" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = branches }) });
    try expectEqual(0, (try sidebar(j)).pinnedBranches.len);
    const key = (try sidebar(j)).rowsKey;
    // The menu offers Pin, not Unpin.
    j.send(.@"branch.contextMenu", .{ .branch = "release/2026-12" });
    try expect(try j.can(.@"branch.pin"));
    try expect(!try j.can(.@"branch.unpin"));
    j.send(.@"branch.pin", {});
    const saved = try j.step(.@"Op.PinBranch", .@"State.PinnedBranches");
    try expectEqualStrings(journey.demo, saved.repository);
    try expectEqual(1, saved.branches.len);
    try expectEqualStrings("release/2026-12", saved.branches[0]);
    try j.finishEmpty(.@"Op.PinBranch");
    try j.expectStack(&.{.ChangesView});

    // The group lists it flat, by its whole name, with the marks of its row.
    const pinned = (try sidebar(j)).pinnedBranches;
    try expectEqual(1, pinned.len);
    try expectEqual(.branch, pinned[0].kind);
    try expectEqualStrings("refs/heads/release/2026-12", pinned[0].id);
    try expectEqualStrings("release/2026-12", pinned[0].name);
    try expectEqualStrings("release/2026-12", pinned[0].branch.?);
    try expectEqual(null, pinned[0].parent);
    try expect(!pinned[0].published);
    // Branches has it no more; its folder stays, for the other branch it holds.
    const tree = (try sidebar(j)).branches;
    try expect(!hasRow(tree, "refs/heads/release/2026-12"));
    try expect(hasRow(tree, "refs/heads/release/"));
    try expect(hasRow(tree, "refs/heads/release/2027-01"));
    try expect((try sidebar(j)).rowsKey != key);

    // Its row shows its history, and is the one row selected.
    j.send(.@"branch.show", .{ .branch = "release/2026-12" });
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = &.{}, .total = 0 } });
    const history = (try j.modelOf(.HistoryView)).chrome.sidebar;
    try expect(history.pinnedBranches[0].selected);
    for (history.branches) |row| try expect(!row.selected);

    // Its menu offers Unpin, which puts it back in its folder.
    j.send(.@"branch.contextMenu", .{ .branch = "release/2026-12" });
    try expect(!try j.can(.@"branch.pin"));
    try expect(try j.can(.@"branch.unpin"));
    j.send(.@"branch.unpin", {});
    try expectEqual(0, (try j.step(.@"Op.UnpinBranch", .@"State.PinnedBranches")).branches.len);
    try j.finishEmpty(.@"Op.UnpinBranch");
    const back = (try j.modelOf(.HistoryView)).chrome.sidebar;
    try expectEqual(0, back.pinnedBranches.len);
    try expect(hasRow(back.branches, "refs/heads/release/2026-12"));
}

test "a folder that holds only branches pinned is not shown" {
    const j = try Journey.start(.{ .pinned_branches = &.{.{
        .repository = journey.demo,
        .branches = &.{ "release/2027-01", "release/2026-12", "main" },
    }} });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = branches }) });
    const rows = try sidebar(j);
    // In the order of their names, the branch checked out marked as in Branches.
    try expectEqual(3, rows.pinnedBranches.len);
    try expectEqualStrings("main", rows.pinnedBranches[0].name);
    try expect(rows.pinnedBranches[0].current and rows.pinnedBranches[0].isDefault);
    try expectEqualStrings("release/2026-12", rows.pinnedBranches[1].name);
    try expectEqualStrings("release/2027-01", rows.pinnedBranches[2].name);
    try expectEqual(1, rows.branches.len);
    try expectEqualStrings("feature-x", rows.branches[0].name);
}

test "a branch renamed keeps its pin, and one deleted loses it" {
    const j = try Journey.start(.{ .pinned_branches = &.{.{
        .repository = journey.demo,
        .branches = &.{ "feature-x", "release/2026-12" },
    }} });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = branches }) });
    j.send(.@"branch.contextMenu", .{ .branch = "release/2026-12" });
    j.send(.@"branch.rename.open", {});
    j.edit(.{ .RenameBranchDialog = .{ .name = "release/2026-12-1" } });
    j.send(.@"dialog.submit", {});
    // Each step's report that comes a second time, late, is refused.
    try j.answerTwice(.@"Op.RenameBranch", .{ .@"Git.BranchRename" = {} });
    const renamed = try j.step(.@"Op.RenameBranch", .@"State.PinnedBranches");
    try expectEqual(2, renamed.branches.len);
    try expectEqualStrings("feature-x", renamed.branches[0]);
    try expectEqualStrings("release/2026-12-1", renamed.branches[1]);
    try j.answerTwice(.@"Op.RenameBranch", .{ .@"State.PinnedBranches" = {} });
    const after: []const []const u8 = &.{ "main", "feature-x", "release/2026-12-1", "release/2027-01" };
    try j.finishWith(.@"Op.RenameBranch", j.status(.{ .branches = after }));
    try expectEqualStrings("release/2026-12-1", (try sidebar(j)).pinnedBranches[1].name);

    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.delete.open", {});
    j.send(.@"branch.delete.submit", .{ .deleteRemote = false });
    try j.answer(.@"Op.DeleteBranch", .{ .@"Git.BranchDelete" = .{} });
    const deleted = try j.step(.@"Op.DeleteBranch", .@"State.PinnedBranches");
    try expectEqual(1, deleted.branches.len);
    try expectEqualStrings("release/2026-12-1", deleted.branches[0]);
    const left: []const []const u8 = &.{ "main", "release/2026-12-1", "release/2027-01" };
    try j.finishWith(.@"Op.DeleteBranch", j.status(.{ .branches = left }));
    j.asked.clearRetainingCapacity();

    // A branch not pinned renamed or deleted saves no pins.
    j.send(.@"branch.contextMenu", .{ .branch = "release/2027-01" });
    j.send(.@"branch.rename.open", {});
    j.edit(.{ .RenameBranchDialog = .{ .name = "release/next" } });
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.RenameBranch", j.status(.{ .branches = &.{ "main", "release/2026-12-1", "release/next" } }));
    try j.expectSteps(&.{ .@"Git.BranchRename", .@"Git.Status" });
}

test "a branch pinned and deleted outside GitDesk leaves the pins at the next status, and the file at their next save" {
    const j = try Journey.start(.{ .pinned_branches = &.{.{
        .repository = journey.demo,
        .branches = &.{ "gone", "feature-x" },
    }} });
    defer j.destroy();
    // Not shown, though the status doesn't name it gone yet.
    j.notify(.{ .status = j.status(.{ .branches = branches }) });
    try expectEqual(1, (try sidebar(j)).pinnedBranches.len);
    j.send(.@"app.activated", {});
    const read = try j.step(.@"Op.RefreshStatus", .@"Git.Status");
    try expectEqual(2, read.pinned.len);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{
        .branches = branches,
        .gonePinned = &.{"gone"},
    }) });
    // The next pin writes the one left with it.
    j.send(.@"branch.contextMenu", .{ .branch = "main" });
    j.send(.@"branch.pin", {});
    const saved = try j.step(.@"Op.PinBranch", .@"State.PinnedBranches");
    try expectEqual(2, saved.branches.len);
    try expectEqualStrings("feature-x", saved.branches[0]);
    try expectEqualStrings("main", saved.branches[1]);
}
