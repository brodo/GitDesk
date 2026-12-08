//! Journeys: submodules. The sidebar lists the submodules of the working tree open, each with its
//! commit and where it stands against the commit recorded (docs/decisions.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The submodules of `demo`: one at the commit recorded, one never cloned, one at another commit.
const submodules = [_]t.SubmoduleInfo{
    .{ .path = "libs/core", .sha = "1eaabe34fc6f486367a176207420378f587d3b48", .state = .current },
    .{ .path = "vendor/ui", .sha = "c7d07562eb0000000000000000000000000000aa", .state = .notInitialized },
    .{ .path = "docs", .sha = "4e99f16a00000000000000000000000000000000", .state = .newCommits },
};

/// A session in `demo`, whose status lists its submodules.
fn withSubmodules() !*Journey {
    const j = try Journey.start(.{});
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{ .submodules = &submodules }) });
    return j;
}

test "the sidebar lists each submodule with its commit and whether it is at the one recorded" {
    const j = try withSubmodules();
    defer j.destroy();
    const items = (try j.modelOf(.ChangesView)).chrome.sidebar.submodules;
    try expectEqual(3, items.len);
    try expectEqualStrings("libs/core", items[0].path);
    try expectEqualStrings(journey.demo ++ "/libs/core", items[0].folder);
    try expectEqualStrings("1eaabe3", items[0].commit);
    try expectEqual(.current, items[0].state);
    try expectEqual(.notInitialized, items[1].state);
    try expectEqualStrings("c7d0756", items[1].commit);
    try expectEqual(.newCommits, items[2].state);

    // A status without them lists none, and the rows are told apart from those before.
    const key = (try j.modelOf(.ChangesView)).chrome.sidebar.rowsKey;
    j.notify(.{ .status = j.status(.{}) });
    const sidebar = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expectEqual(0, sidebar.submodules.len);
    try expect(sidebar.rowsKey != key);
}

/// The params of the row of the submodule at `path` of `demo`.
fn rowOf(comptime path: []const u8) t.Submodule {
    return .{ .submodule = path, .repository = journey.demo ++ "/" ++ path };
}

test "a submodule's menu updates it, and opens one initialized in a window of its own" {
    const j = try withSubmodules();
    defer j.destroy();
    const first = j.window.?;

    // One never cloned is updated, which clones it, and git may ask as a fetch does; it opens in
    // no window, as its folder holds no repository yet.
    j.send(.@"submodule.contextMenu", rowOf("vendor/ui"));
    try j.expectStack(&.{ .ChangesView, .SubmoduleContextMenu });
    try expect(try j.can(.@"submodule.update"));
    try expect(!try j.can(.@"submodule.open"));
    j.send(.@"submodule.update", {});
    const update = try j.step(.@"Op.UpdateSubmodule", .@"Git.SubmoduleUpdate");
    try expectEqualStrings("vendor/ui", update.path);
    try expect(update.mayAsk);
    try expectEqualStrings(journey.demo, (try j.request(.@"Op.UpdateSubmodule")).subject.?.repository.?);
    var cloned = submodules;
    cloned[1].state = .current;
    try j.finishWith(.@"Op.UpdateSubmodule", j.status(.{ .submodules = &cloned }));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(.current, (try j.modelOf(.ChangesView)).chrome.sidebar.submodules[1].state);
    try expectEqual(0, j.unresolved());

    // A double click on one not initialized does nothing.
    j.notify(.{ .status = j.status(.{ .submodules = &submodules }) });
    j.send(.@"submodule.select", rowOf("vendor/ui"));
    try expectEqual(1, j.windows().len);
    try expectEqual(0, j.unresolved());

    // One initialized opens in a window of its own from its menu, which closes.
    j.send(.@"submodule.contextMenu", rowOf("libs/core"));
    try expect(try j.can(.@"submodule.open"));
    j.send(.@"submodule.open", {});
    try expectEqual(2, j.windows().len);
    const second = j.window.?;
    try expect(second != first);
    try expectEqualStrings(journey.demo ++ "/libs/core", (try j.step(.@"Op.OpenWindow", .@"Git.Status")).worktree);
    for (j.windows()) |w| if (w.id == first) try expectEqual(1, w.stack.len);

    // A double click on it in the first window brings that window forward, and opens no other.
    j.sendIn(first, .@"submodule.select", rowOf("libs/core"));
    try expectEqual(2, j.windows().len);
    try expectEqual(second, j.window.?);
}
