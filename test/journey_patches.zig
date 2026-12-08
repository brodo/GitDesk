//! Journeys: Branch › Create Patch… writes the changes included to a file the person picks in the
//! save panel, and Branch › Apply Patch… applies the patch of a file the person picks in the open
//! panel, as Tower saves and applies a patch (docs/decisions.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectEqualDeep = std.testing.expectEqualDeep;

/// The diff of `app.js`: one hunk, with the rows 1 header, 2 context, 3 removed, 4 added and
/// 5 context.
const app_js_diff: t.LoadedDiff = .{
    .path = "app.js",
    .hunks = &.{
        .{ .header = "@@ -1,3 +1,3 @@", .oldStart = 1, .oldLines = 3, .newStart = 1, .newLines = 3, .lines = &.{
            .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "one" },
            .{ .kind = .removed, .oldLine = 2, .text = "two" },
            .{ .kind = .added, .newLine = 2, .text = "2" },
            .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "three" },
        } },
    },
};

test "the changes included are saved as a patch to the file the save panel picked, named by the repository" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // notes.txt, which git doesn't track, is left out: app.js alone is in the patch.
    j.send(.@"changes.file.toggleInclude", .{ .path = "notes.txt" });
    j.send(.@"changes.createPatch", {});
    const save = try j.step(.@"Op.CreatePatch", .@"External.SaveAs");
    try expectEqualDeep(t.SaveAs{
        .name = "demo-changes.patch",
        .kind = .patch,
        .title = "Create Patch",
        .prompt = "Save",
    }, save);
    try j.answer(.@"Op.CreatePatch", .{ .@"External.SaveAs" = .{ .path = "/Users/ada/fix.patch" } });
    const patch = try j.step(.@"Op.CreatePatch", .@"Git.ChangesPatch");
    try expectEqualDeep(@as([]const []const u8, &.{"app.js"}), patch.paths);
    try expectEqual(0, patch.lines.len);
    try expectEqualStrings("/Users/ada/fix.patch", patch.path);
    try j.finishEmpty(.@"Op.CreatePatch");
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, try j.busy());
}

test "the lines of a file included in part are those of the patch, and with nothing included there is none" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Diff" = app_js_diff });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Status" = j.status(.{}) });
    j.send(.@"diff.line.toggleInclude", .{ .path = "app.js", .from = 4, .to = 4 }); // "+2"
    j.send(.@"changes.createPatch", {});
    try j.answer(.@"Op.CreatePatch", .{ .@"External.SaveAs" = .{ .path = "/tmp/some.patch" } });
    const patch = try j.step(.@"Op.CreatePatch", .@"Git.ChangesPatch");
    try expectEqualDeep(@as([]const []const u8, &.{"notes.txt"}), patch.paths);
    try expectEqual(1, patch.lines.len);
    try expectEqualStrings("app.js", patch.lines[0].path);
    try j.finishEmpty(.@"Op.CreatePatch");

    // Some lines are left out: the first click includes all, the second leaves all out.
    j.send(.@"changes.includeAll.toggle", {});
    j.send(.@"changes.includeAll.toggle", {});
    try expect(!try j.can(.@"changes.createPatch"));
    try expect(try j.can(.@"changes.applyPatch"));
}

test "a patch picked in the open panel is applied, and the changes read again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.applyPatch", {});
    const pick = try j.step(.@"Op.ApplyPatch", .@"External.PickFile");
    try expectEqualDeep(t.PickFile{ .kind = .patch, .title = "Apply Patch", .prompt = "Apply" }, pick);
    try j.answer(.@"Op.ApplyPatch", .{ .@"External.PickFile" = .{ .path = "/Users/ada/fix.patch" } });
    try expectEqualStrings("/Users/ada/fix.patch", (try j.step(.@"Op.ApplyPatch", .@"Git.ApplyPatch")).path);
    try j.finishWith(.@"Op.ApplyPatch", j.status(.{ .changes = &.{
        .{ .path = "app.js", .kind = .modified },
        .{ .path = "fix.txt", .kind = .untracked },
        .{ .path = "notes.txt", .kind = .untracked },
    } }));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(3, (try j.shown()).top().view_model.ChangesView.files.?.len);
}

test "a panel cancelled does nothing and shows no error, and a patch git refuses shows git's words" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.applyPatch", {});
    _ = try j.step(.@"Op.ApplyPatch", .@"External.PickFile");
    // The changes are read again, as after any end of the call.
    try j.failWith(.@"Op.ApplyPatch", .{ .name = .Cancelled, .cause = "" }, j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, try j.busy());

    j.send(.@"changes.createPatch", {});
    _ = try j.step(.@"Op.CreatePatch", .@"External.SaveAs");
    try j.fail(.@"Op.CreatePatch", .{ .name = .Cancelled, .cause = "" });
    try j.expectStack(&.{.ChangesView});

    j.send(.@"changes.applyPatch", {});
    try j.answer(.@"Op.ApplyPatch", .{ .@"External.PickFile" = .{ .path = "/tmp/old.patch" } });
    _ = try j.step(.@"Op.ApplyPatch", .@"Git.ApplyPatch");
    const cause = "error: patch failed: app.js:1\nerror: app.js: patch does not apply";
    try j.failWith(.@"Op.ApplyPatch", .{ .name = .@"Git.Failed", .cause = cause }, j.status(.{}));
    try j.expectView(.ErrorDialog);
    const dialog = try j.modelOf(.ErrorDialog);
    try expectEqualStrings("Couldn't Apply the Patch", dialog.title);
}

test "neither is offered while a merge waits on a conflict" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .operation = .merge, .conflicts = journey.app_js_conflicted }) });
    try expect(!try j.can(.@"changes.createPatch"));
    try expect(!try j.can(.@"changes.applyPatch"));
}
