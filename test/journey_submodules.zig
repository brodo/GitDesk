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

test "Add Submodule asks for its URL and its path, and adds it, asking as a fetch does" {
    const j = try withSubmodules();
    defer j.destroy();
    j.send(.@"submodule.add.open", {});
    try j.expectStack(&.{ .ChangesView, .AddSubmoduleDialog });
    try expect(!try j.can(.@"dialog.submit"));
    // A path is within the working tree, and where no submodule is.
    j.edit(.{ .AddSubmoduleDialog = .{ .url = "https://example.com/ada/ui.git", .path = "/abs/ui" } });
    try expectEqualStrings("Must be a path within the repository", (try j.form(.AddSubmoduleDialog)).errors.path.?);
    j.edit(.{ .AddSubmoduleDialog = .{ .path = "vendor/ui" } });
    try expectEqualStrings("A submodule is there already", (try j.form(.AddSubmoduleDialog)).errors.path.?);
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .AddSubmoduleDialog = .{ .path = " vendor/widgets " } });
    try expect(try j.can(.@"dialog.submit"));
    j.send(.@"dialog.submit", {});
    const added = try j.step(.@"Op.AddSubmodule", .@"Git.SubmoduleAdd");
    try expectEqualStrings("https://example.com/ada/ui.git", added.url);
    try expectEqualStrings("vendor/widgets", added.path);
    try expect(added.mayAsk);
    try j.finishWith(.@"Op.AddSubmodule", j.status(.{ .submodules = &submodules }));
    try j.expectStack(&.{.ChangesView});
}

test "Remove of a submodule's menu asks first, then removes it" {
    const j = try withSubmodules();
    defer j.destroy();
    j.send(.@"submodule.contextMenu", rowOf("libs/core"));
    try expect(try j.can(.@"submodule.remove"));
    j.send(.@"submodule.remove", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmRemoveSubmoduleDialog });
    const asked = (try j.shown()).top().view_model.ConfirmRemoveSubmoduleDialog.confirmation;
    try expectEqualStrings("Remove Submodule", asked.title);
    try expect(std.mem.indexOf(u8, asked.message, "libs/core") != null);
    try expect(asked.destructive);
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("libs/core", (try j.step(.@"Op.RemoveSubmodule", .@"Git.SubmoduleRemove")).path);
    try j.finishWith(.@"Op.RemoveSubmodule", j.status(.{ .submodules = submodules[1..] }));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(2, (try j.modelOf(.ChangesView)).chrome.sidebar.submodules.len);
}

/// The params of the row of the submodule at `path` of `demo`.
fn rowOf(comptime path: []const u8) t.Submodule {
    return .{ .submodule = path, .repository = journey.demo ++ "/" ++ path };
}

test "an update of a submodule asks with the dialog of each of git's questions, answered or cancelled" {
    const host: t.GitPrompt = .{ .host = .{
        .host = "example.com",
        .keyType = "ED25519",
        .fingerprint = "SHA256:abc",
    } };
    const code: t.GitPrompt = .{ .other = .{ .text = "Verification code: " } };
    inline for (.{ host, code }) |prompt| {
        inline for (.{ true, false }) |answered| {
            const j = try withSubmodules();
            defer j.destroy();
            j.send(.@"submodule.contextMenu", rowOf("vendor/ui"));
            j.send(.@"submodule.update", {});
            try j.answer(.@"Op.UpdateSubmodule", .{ .@"Git.SubmoduleUpdate" = .{ .prompt = prompt } });
            const dialog: journey.M.View = if (prompt == .host) .TrustHostDialog else .GitQuestionDialog;
            try j.expectStack(&.{ .ChangesView, dialog });
            if (answered) {
                if (prompt == .other) j.edit(.{ .GitQuestionDialog = .{ .answer = .{ .text = "123456" } } });
                j.send(.@"dialog.submit", {});
                _ = try j.step(.@"Op.UpdateSubmodule", .@"Git.Answer");
                try j.answer(.@"Op.UpdateSubmodule", .{ .@"Git.Answer" = .{} });
            } else {
                j.send(.@"dialog.cancel", {});
                _ = try j.step(.@"Op.UpdateSubmodule", .@"Git.GiveUp");
            }
            try j.finishWith(.@"Op.UpdateSubmodule", j.status(.{ .submodules = &submodules }));
            try j.expectStack(&.{.ChangesView});
        }
    }
}

test "an update of a submodule that fails says so" {
    const j = try withSubmodules();
    defer j.destroy();
    j.send(.@"submodule.contextMenu", rowOf("vendor/ui"));
    j.send(.@"submodule.update", {});
    try j.failWith(
        .@"Op.UpdateSubmodule",
        .{ .name = .@"Git.Failed", .cause = "could not read from remote repository" },
        j.status(.{ .submodules = &submodules }),
    );
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    try expectEqualStrings("Couldn't Update the Submodule", (try j.shown()).top().view_model.ErrorDialog.title);
    try expectEqual(0, j.unresolved());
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
    // A second report of the update comes late, and changes nothing.
    try j.answerTwice(.@"Op.UpdateSubmodule", .{ .@"Git.SubmoduleUpdate" = .{} });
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

test "Remove Repository with a submodule's menu open removes the repository open, not the submodule" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .removingRepositories = false } } });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .submodules = &submodules }) });
    // The menu's row names the submodule's folder, which a window of its own would open.
    j.send(.@"submodule.contextMenu", rowOf("libs/core"));
    try j.expectStack(&.{ .ChangesView, .SubmoduleContextMenu });
    j.send(.@"repository.remove.open", {});
    try expectEqualStrings(journey.demo, (try j.step(.@"Op.RemoveRepository", .@"State.Forget")).repository);
}
