//! Journeys: the remaining dialogs and menus. Repositories and their
//! aliases, what the copy actions copy, the settings, and the prompts that
//! can be turned off.

const std = @import("std");
const uim = @import("uim");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

fn copied(j: *Journey) ![]const u8 {
    const text = (try j.request(.@"Op.CopyToClipboard")).payload.@"Op.CopyToClipboard".text;
    const kept = try j.arena.allocator().dupe(u8, text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    return kept;
}

test "a repository is shown under its alias" {
    const j = try Journey.start(.{ .aliases = &.{.{ .repository = "/r/gone", .alias = "Old" }} });
    defer j.destroy();
    j.send(.@"repositoryList.toggle", .none);
    var list = (try j.shown()).view_model.RepositoryListFoldout;
    try expectEqualStrings("demo", list.repositories.?[0].name); // the last part of its path
    try expectEqualStrings(journey.demo, list.current.?);

    j.send(.@"repository.contextMenu", .{ .Repository = .{ .repository = journey.demo } });
    j.send(.@"repository.alias.create", .none);
    try j.expectStack(&.{ .ChangesView, .CreateAliasDialog });
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .CreateAliasDialog = .{ .alias = " Demo app " } });
    j.send(.@"dialog.submit", .none);
    const request = (try j.request(.@"Op.SetRepositoryAlias")).payload.@"Op.SetRepositoryAlias";
    try expectEqualStrings(journey.demo, request.repository);
    try expectEqualStrings("Demo app", request.alias);
    try j.finishWith(.@"Op.SetRepositoryAlias", j.status(.{}));
    try j.expectStack(&.{.ChangesView});

    j.send(.@"repositoryList.toggle", .none);
    list = (try j.shown()).view_model.RepositoryListFoldout;
    try expectEqualStrings("Demo app", list.repositories.?[0].name);
    try expectEqualStrings(journey.demo, list.repositories.?[0].path);
    try expectEqual(2, j.app.aliases.get().?.len); // the alias loaded at start is kept
    j.send(.@"repository.copyName", .none);
    try expectEqualStrings("Demo app", try copied(j));
}

test "the copy actions copy what they name" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branchList.toggle", .none);
    j.send(.@"branch.contextMenu", .{ .Branch = .{ .branch = "feature-x" } });
    j.send(.@"branch.copyName", .none);
    try expectEqualStrings("feature-x", try copied(j));
    try j.expectStack(&.{ .ChangesView, .BranchListFoldout }); // the menu closes, the list stays
    j.send(.dismiss, .none);
    j.send(.@"branch.copyName", .none);
    try expectEqualStrings("main", try copied(j)); // without a menu: the current branch

    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "notes.txt" } });
    j.send(.@"file.copyPath", .none);
    try expectEqualStrings("/r/demo/notes.txt", try copied(j));
    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "notes.txt" } });
    j.send(.@"file.copyRelativePath", .none);
    try expectEqualStrings("notes.txt", try copied(j));
    try expect(!try j.can(.@"file.copyPath")); // no menu, no path

    j.send(.@"repository.copyPath", .none);
    try expectEqualStrings(journey.demo, try copied(j));
}

test "the app settings start with git's identity and keep what is saved" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"app.settings.open", .none);
    try expectEqualStrings("Ada", (try j.shown()).view_model.AppSettingsDialog.form.?.values.name.?);
    j.edit(.{ .AppSettingsDialog = .{ .name = "Ada Lovelace" } });
    j.send(.@"dialog.submit", .none);
    try j.finishEmpty(.@"Op.SaveAppSettings");
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("Ada Lovelace", j.app.identity.get().?.name);

    j.send(.@"app.settings.open", .none);
    try expectEqualStrings("Ada Lovelace", (try j.shown()).view_model.AppSettingsDialog.form.?.values.name.?);
    j.send(.@"account.signOut", .none);
    try j.finishEmpty(.@"Op.SignOut");
    try j.expectStack(&.{ .ChangesView, .AppSettingsDialog });
    try expectEqual(null, j.app.account.get());
}

test "the diff settings change how the diff is shown" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(!try j.can(.@"diffSettings.open")); // no diff is shown
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = .{ .path = "app.js", .canExpand = true } } });
    j.send(.@"diffSettings.open", .none);
    j.send(.@"diffSettings.layout.set", .{ .DiffLayout = .{ .layout = .split } });
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .DiffSettingsPopover });
    j.send(.@"diffSettings.hideWhitespace.toggle", .none);
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    j.send(.@"diffSettings.close", .none);
    const diff = (try j.shown()).view_model.ChangesView.diff.?;
    try expectEqual(.split, diff.layout);
    try expect(diff.hideWhitespace);
}

test "a prompt that is turned off runs the operation straight away" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .discardingChanges = false } } });
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "notes.txt" } });
    j.send(.@"changes.file.discard", .none);
    const request = try j.request(.@"Op.DiscardChanges");
    try expectEqualStrings("notes.txt", request.call.params.@"Op.DiscardChanges".path.?);
    try j.expectStack(&.{ .ChangesView, .ChangedFileContextMenu }); // no dialog asked
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
}

test "a worktree for the branch of a menu starts with that branch" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branchList.toggle", .none);
    j.send(.@"branch.contextMenu", .{ .Branch = .{ .branch = "feature-x" } });
    j.send(.@"branch.checkoutInWorktree", .none);
    const form = (try j.shown()).view_model.AddWorktreeDialog.form.?;
    try expectEqualStrings("feature-x", form.values.branch.?);
    try expectEqualStrings("Required", form.errors.name.?);
    j.edit(.{ .AddWorktreeDialog = .{ .name = "review" } });
    j.send(.@"dialog.submit", .none);
    _ = try j.request(.@"Op.AddWorktree");
}

test "help opens what the payload names" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"help.open", .{ .HelpOpen = .{ .topic = .keyboardShortcuts } });
    const request = try j.request(.@"Op.OpenExternal");
    try expectEqual(.keyboardShortcuts, request.call.params.@"Op.OpenExternal".topic.?);
    try expectEqual(.@"help.open", request.call.action.?);
    try j.finishEmpty(.@"Op.OpenExternal");
    try j.expectStack(&.{.ChangesView});
}

test "every view has a view model of its own type" {
    const j = try Journey.start(.{});
    defer j.destroy();
    inline for (@typeInfo(M.View).@"enum".field_names) |name| {
        const view = @field(M.View, name);
        const params = uim.typed.blank(@FieldType(M.ViewParams, name));
        const frame: journey.Rt.Frame = .{ .view = view, .params = @unionInit(M.ViewParams, name, params) };
        const model = j.app.viewModel(j.arena.allocator(), frame);
        try expectEqual(view, std.meta.activeTag(model));
        // A view with a form shows it while it is open.
        j.app.onOpen(frame);
        const open = j.app.viewModel(j.arena.allocator(), frame);
        if (comptime @hasField(@TypeOf(@field(open, name)), "form")) try expect(@field(open, name).form != null);
        j.app.onClose(frame);
    }
}
