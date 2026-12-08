//! Journeys of the diff and merge tools a person adds
//! (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md): the sheet Custom Tools over
//! the settings adds, names, writes the commands of and removes them, each change saved at once with
//! the settings; the pop-ups of the diff and the merge tool list them after those found, and a file
//! opens in one with its command; one removed while chosen is not found.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const vscode: t.Program = .{ .id = "vscode", .name = "Visual Studio Code" };
const tools: t.CompareTools = .{ .diffTools = &.{vscode}, .mergeTools = &.{vscode} };

/// The field `field` of the sheet changes to what `fields` holds, and applies it.
fn applyTool(j: *Journey, fields: t.CustomToolFields, field: t.CustomToolField) void {
    j.edit(.{ .CustomToolsDialog = fields });
    j.send(.@"customTool.apply", .{ .toolField = field });
}

/// The tools the sheet shows, by name, and the place of the one selected.
fn listed(j: *Journey) !struct { names: []const []const u8, selected: ?u32 } {
    const model = (try j.shown()).top().view_model.CustomToolsDialog;
    return .{ .names = model.customTools.?, .selected = model.selectedCustomTool };
}

/// The tools the newest call of `Op.SaveSettings` writes.
fn written(j: *Journey) ![]const t.CustomTool {
    return (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings".settings.?.customTools;
}

/// The choices of a pop-up of the settings by name, the one chosen marked `*`, a mark after `/`.
fn itemNames(j: *Journey, items: []const t.ProgramItem) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    const a = j.arena.allocator();
    for (items, 0..) |item, i| {
        if (i != 0) try out.appendSlice(a, ", ");
        try out.appendSlice(a, item.name);
        if (item.mark) |mark| try out.print(a, "/{s}", .{mark});
        if (item.chosen) try out.append(a, '*');
    }
    return out.items;
}

const diff_cmd = "bcomp \"$LOCAL\" \"$REMOTE\" -title1=\"it's mine\"";
const merge_cmd = "bcomp \"$LOCAL\" \"$REMOTE\" \"$BASE\" \"$MERGED\"";

test "the sheet Custom Tools adds, names and removes tools, and the pop-ups list them, each change saved" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const repository = j.window.?;
    try j.openSettingsWith(tools, .{});
    try expect(try j.can(.@"customTools.open"));
    j.send(.@"customTools.open", {});
    try j.expectStack(&.{ .AppSettingsDialog, .CustomToolsDialog });
    const model = (try j.shown()).top().view_model.CustomToolsDialog;
    try expectEqualStrings("Custom Tools", model.title);
    try expectEqualStrings("", model.primary);
    try expectEqual(0, (try listed(j)).names.len);
    try expectEqual(null, (try listed(j)).selected);
    try expect(!try j.can(.@"customTool.remove"));
    try expectEqualStrings("", (try j.form(.CustomToolsDialog)).fields.name.?);
    try expectEqualStrings("Diff command", journey.M.labelOf(.CustomToolsDialog, .diff).?);
    try expectEqualStrings(
        "The exit code says whether the merge succeeded",
        journey.M.labelOf(.CustomToolsDialog, .trustsExitCode).?,
    );

    // + adds one, selected, with an id of the core's and no command, which is saved at once.
    j.send(.@"customTool.add", {});
    try expectEqualStrings("New Tool", (try listed(j)).names[0]);
    try expectEqual(0, (try listed(j)).selected.?);
    try expect(try j.can(.@"customTool.remove"));
    const added = (try written(j))[0];
    try expectEqualStrings("custom-1", added.id);
    try expectEqualStrings("New Tool", added.name);
    try expectEqual(null, added.diff);
    try expectEqual(null, added.merge);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(1, j.state().settings.customTools.len);

    // Its name, left, is saved without the white space around it; its commands as typed.
    applyTool(j, .{ .name = " Beyond Compare " }, .name);
    try expectEqualStrings("Beyond Compare", (try written(j))[0].name);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("Beyond Compare", (try j.form(.CustomToolsDialog)).fields.name.?);
    applyTool(j, .{ .diff = diff_cmd }, .diff);
    try j.finishEmpty(.@"Op.SaveSettings");
    applyTool(j, .{ .merge = merge_cmd }, .merge);
    try j.finishEmpty(.@"Op.SaveSettings");
    applyTool(j, .{ .trustsExitCode = true }, .trustsExitCode);
    try j.finishEmpty(.@"Op.SaveSettings");
    const saved = j.state().settings.customTools[0];
    try expectEqualStrings(diff_cmd, saved.diff.?);
    try expectEqualStrings(merge_cmd, saved.merge.?);
    try expect(saved.trustsExitCode);
    const form = try j.form(.CustomToolsDialog);
    try expect(form.hints.diff != null and form.hints.merge != null);

    // A name is required: none shows its error and saves nothing.
    applyTool(j, .{ .name = "  " }, .name);
    try expectEqualStrings("Required", (try j.form(.CustomToolsDialog)).errors.name.?);
    try expectEqualStrings("Beyond Compare", j.state().settings.customTools[0].name);

    // A second one, a merge tool alone; a row selects its tool, whose fields the sheet shows.
    j.send(.@"customTool.add", {});
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("custom-2", j.state().settings.customTools[1].id);
    applyTool(j, .{ .name = "Merger" }, .name);
    try j.finishEmpty(.@"Op.SaveSettings");
    applyTool(j, .{ .merge = "merger \"$MERGED\"" }, .merge);
    try j.finishEmpty(.@"Op.SaveSettings");
    j.send(.@"customTool.select", .{ .place = 0 });
    try expectEqualStrings("Beyond Compare", (try j.form(.CustomToolsDialog)).fields.name.?);
    try expectEqual(null, (try j.form(.CustomToolsDialog)).errors.name);

    // Done closes the sheet; the pop-ups list a tool by its name after those found, the diff tool's
    // those with a diff command, the merge tool's those with a merge command.
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.AppSettingsDialog});
    var settings = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings("None*, Visual Studio Code, Beyond Compare", try itemNames(j, settings.diffTools.?));
    try expectEqualStrings(
        "None*, Visual Studio Code, Beyond Compare, Merger",
        try itemNames(j, settings.mergeTools.?),
    );
    j.edit(.{ .AppSettingsDialog = .{ .diffTool = .{ .program = "custom-1" } } });
    j.send(.@"settings.apply", .{ .field = .diffTool });
    try expectEqualStrings("Beyond Compare", (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings"
        .settings.?.diffTool.?.name);
    try j.finishEmpty(.@"Op.SaveSettings");
    j.edit(.{ .AppSettingsDialog = .{ .mergeTool = .{ .program = "custom-2" } } });
    j.send(.@"settings.apply", .{ .field = .mergeTool });
    try j.finishEmpty(.@"Op.SaveSettings");

    // A file opens in the diff tool with its command, which the request carries in place of an id.
    j.sendIn(repository, .@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.sendIn(repository, .@"file.openInDiffTool", {});
    const call = (try j.request(.@"Op.OpenInDiffTool")).request.@"Op.OpenInDiffTool";
    try expectEqualStrings(diff_cmd, call.tool.custom.cmd);
    try expectEqualStrings("Beyond Compare", call.tool.custom.name);
    try j.answer(.@"Op.OpenInDiffTool", .{ .@"Git.DiffTool" = {} });

    // Removed while chosen, it is not found, as a tool gone is; a new tool takes no id the
    // settings name.
    const settings_window = for (j.windows()) |w| {
        if (w.id != repository) break w.id;
    } else return error.TestNoSettingsWindow;
    j.sendIn(settings_window, .@"customTools.open", {});
    j.send(.@"customTool.select", .{ .place = 0 });
    j.send(.@"customTool.remove", {});
    try expectEqual(1, (try written(j)).len);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("Merger", (try j.form(.CustomToolsDialog)).fields.name.?);
    try expectEqual(0, (try listed(j)).selected.?);
    j.send(.@"customTool.add", {});
    try expectEqualStrings("custom-3", (try written(j))[1].id);
    try j.finishEmpty(.@"Op.SaveSettings");
    j.send(.@"dialog.cancel", {});
    settings = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings(
        "None, Visual Studio Code, Beyond Compare/Not found*",
        try itemNames(j, settings.diffTools.?),
    );
    j.sendIn(repository, .@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.sendIn(repository, .@"file.openInDiffTool", {});
    try expectEqual(0, j.unresolved());
    // The settings' window is in front; the error is the repository's.
    const top = for (j.windows()) |w| {
        if (w.id == repository) break w.stack[w.stack.len - 1];
    } else return error.TestNoRepositoryWindow;
    try expectEqualStrings(
        "Beyond Compare was not found: it is not among the custom tools",
        top.view_model.ErrorDialog.message,
    );
}

test "a conflicted file opens in the merge tool the person added, with its command" {
    const own: t.CustomTool = .{ .id = "custom-1", .name = "Mine", .merge = merge_cmd, .trustsExitCode = true };
    const j = try Journey.start(.{ .settings = .{
        .customTools = &.{own},
        .mergeTool = .{ .id = own.id, .name = own.name },
    } });
    defer j.destroy();
    const conflicts: []const t.Conflict = &.{.{ .path = "app.js", .head = .modified, .incoming = .modified }};
    j.notify(.{ .status = j.status(.{ .operation = .merge, .conflicts = conflicts }) });
    j.send(.@"conflicts.view", {});
    j.send(.@"conflict.openInMergeTool", .{ .path = "app.js" });
    const call = (try j.request(.@"Op.OpenInMergeTool")).request.@"Op.OpenInMergeTool";
    try expectEqualStrings(merge_cmd, call.tool.custom.cmd);
    try expect(call.tool.custom.trustsExitCode);
    try expectEqualStrings("app.js", call.path);
}

test "a change of the tools that fails to save leaves those saved, the one selected among them" {
    const saved: []const t.CustomTool = &.{.{ .id = "custom-1", .name = "Mine", .diff = "mine" }};
    const j = try Journey.start(.{ .settings = .{ .customTools = saved } });
    defer j.destroy();
    try j.openSettingsWith(tools, .{});
    j.send(.@"customTools.open", {});
    // The first is selected as the sheet opens.
    try expectEqual(0, (try listed(j)).selected.?);
    try expectEqualStrings("mine", (try j.form(.CustomToolsDialog)).fields.diff.?);
    j.send(.@"customTool.add", {});
    try expectEqual(1, (try listed(j)).selected.?);
    try j.fail(.@"Op.SaveSettings", .{ .name = .@"Git.Failed", .cause = "The disk is full." });
    try expectEqual(1, (try listed(j)).names.len);
    try expectEqual(0, (try listed(j)).selected.?);
    try expectEqualStrings("Mine", (try j.form(.CustomToolsDialog)).fields.name.?);
    try expectEqual(null, j.app.shared.pending_tools.get());
}
