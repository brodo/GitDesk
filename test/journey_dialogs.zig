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
    const saved = (try j.request(.@"Op.SaveAppSettings")).payload.@"Op.SaveAppSettings";
    try expectEqualStrings("Ada Lovelace", saved.name);
    try expectEqualStrings("ada@example.com", saved.email);
    try j.finishEmpty(.@"Op.SaveAppSettings");
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("Ada Lovelace", j.app.identity.get().?.name);

    j.send(.@"app.settings.open", .none);
    try expectEqualStrings("Ada Lovelace", (try j.shown()).view_model.AppSettingsDialog.form.?.values.name.?);
}

test "the diff settings change how the diff is shown" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(!try j.can(.@"diffSettings.open")); // no diff is shown
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = .{ .path = "app.js", .canExpand = true } } });
    j.send(.@"diffSettings.open", .none);
    j.send(.@"diffSettings.layout.set", .{ .DiffLayout = .{ .layout = .split } });
    var settings = (try j.request(.@"Op.SaveDiffSettings")).payload.@"Op.SaveDiffSettings";
    try expectEqual(.split, settings.layout); // the request holds the settings as they will be
    try expect(!settings.hideWhitespace);
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .DiffSettingsPopover });
    j.send(.@"diffSettings.hideWhitespace.toggle", .none);
    settings = (try j.request(.@"Op.SaveDiffSettings")).payload.@"Op.SaveDiffSettings";
    try expectEqual(.split, settings.layout);
    try expect(settings.hideWhitespace);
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
    try expectEqual(.file, request.payload.@"Op.DiscardChanges".scope);
    try expectEqualStrings("notes.txt", request.payload.@"Op.DiscardChanges".path.?);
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
    const request = (try j.request(.@"Op.AddWorktree")).payload.@"Op.AddWorktree";
    try expectEqualStrings("~/Documents/GitDesk/review", request.path); // the folder and the name in it
    try expectEqualStrings("feature-x", request.branch);
}

test "help opens what the payload names" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"help.open", .{ .HelpOpen = .{ .topic = .keyboardShortcuts } });
    const request = try j.request(.@"Op.OpenExternal");
    try expectEqual(.keyboardShortcuts, request.call.params.@"Op.OpenExternal".topic.?);
    try expectEqual(.@"help.open", request.call.action.?);
    try expectEqual(.help, request.payload.@"Op.OpenExternal".target);
    try expectEqual(.keyboardShortcuts, request.payload.@"Op.OpenExternal".topic.?);
    try expectEqual(null, request.payload.@"Op.OpenExternal".path);
    try j.finishEmpty(.@"Op.OpenExternal");
    try j.expectStack(&.{.ChangesView});
}

test "every view has a view model, and a view with a form shows it while it is open" {
    const j = try Journey.start(.{});
    defer j.destroy();
    inline for (@typeInfo(M.View).@"enum".field_names) |name| {
        const view = @field(M.View, name);
        const params = uim.typed.blank(M.ViewParamsOf(view));
        _ = j.app.viewModel(j.arena.allocator(), view, params, &.{});
        j.app.onOpen(view, params);
        const open = j.app.viewModel(j.arena.allocator(), view, params, &.{});
        if (comptime @hasField(@TypeOf(open), "form")) try expect(open.form != null);
        j.app.onClose(view, params);
    }
}

/// The request of the last action, which opens something outside GitDesk.
fn opened(j: *Journey) !t.OpenRequest {
    const request = (try j.request(.@"Op.OpenExternal")).payload.@"Op.OpenExternal";
    const kept = uim.typed.clone(j.arena.allocator(), request);
    try j.finishEmpty(.@"Op.OpenExternal");
    return kept;
}

test "what is opened outside is named, with the path it is at" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.openInEditor", .none);
    var request = try opened(j);
    try expectEqual(.editor, request.target);
    try expectEqualStrings(journey.demo, request.path.?);
    j.send(.@"repository.openInTerminal", .none);
    try expectEqual(.terminal, (try opened(j)).target);
    j.send(.@"repository.openWith", .none);
    try expectEqual(.chooser, (try opened(j)).target);

    // A file is named by where it is, not by its place in the repository.
    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "notes.txt" } });
    j.send(.@"file.reveal", .none);
    request = try opened(j);
    try expectEqual(.fileManager, request.target);
    try expectEqualStrings("/r/demo/notes.txt", request.path.?);
    try j.expectStack(&.{.ChangesView});
    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "notes.txt" } });
    j.send(.@"file.openDefault", .none);
    request = try opened(j);
    try expectEqual(.defaultProgram, request.target);
    try expectEqualStrings("/r/demo/notes.txt", request.path.?);
    // The menu of a file opens the repository with a repository's action.
    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "notes.txt" } });
    j.send(.@"repository.showInFinder", .none);
    request = try opened(j);
    try expectEqual(.fileManager, request.target);
    try expectEqualStrings(journey.demo, request.path.?);

    // The repository of a menu, not the current one.
    j.send(.@"repositoryList.toggle", .none);
    j.send(.@"repository.contextMenu", .{ .Repository = .{ .repository = "/r/other" } });
    j.send(.@"repository.openInEditor", .none);
    try expectEqualStrings("/r/other", (try opened(j)).path.?);
    j.send(.dismiss, .none);

    j.send(.@"app.settings.open", .none);
    j.send(.@"git.config.edit", .none);
    request = try opened(j);
    try expectEqual(.gitConfig, request.target);
    try expectEqual(null, request.path); // the executor knows where git keeps it
    try j.expectStack(&.{ .ChangesView, .AppSettingsDialog });
}

test "the repository settings leave the remote alone unless a URL is entered" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.settings.open", .none);
    j.send(.@"dialog.submit", .none);
    const unchanged = (try j.request(.@"Op.SaveRepositorySettings")).payload.@"Op.SaveRepositorySettings";
    try expectEqual(null, unchanged.remoteUrl);
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{}));
    j.send(.@"repository.settings.open", .none);
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = " https://example.com/ada/demo.git " } });
    j.send(.@"dialog.submit", .none);
    const saved = (try j.request(.@"Op.SaveRepositorySettings")).payload.@"Op.SaveRepositorySettings";
    try expectEqualStrings("https://example.com/ada/demo.git", saved.remoteUrl.?);
}

test "a worktree is switched to and removed by what the list names it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"worktreeList.toggle", .none);
    j.send(.@"worktree.select", .{ .Worktree = .{ .worktree = "/r/demo-review" } });
    const to = (try j.request(.@"Op.SwitchWorktree")).payload.@"Op.SwitchWorktree";
    try expectEqualStrings("/r/demo-review", to.worktree);
    try j.finishWith(.@"Op.SwitchWorktree", j.status(.{}));

    j.send(.@"worktreeList.toggle", .none);
    j.send(.@"worktree.contextMenu", .{ .Worktree = .{ .worktree = "/r/demo-review" } });
    j.send(.@"worktree.remove", .none);
    try j.expectStack(&.{ .ChangesView, .ConfirmRemoveWorktreeDialog }); // Settings › Prompts asks first
    j.send(.@"dialog.submit", .none);
    const removed = (try j.request(.@"Op.RemoveWorktree")).payload.@"Op.RemoveWorktree";
    try expectEqualStrings("/r/demo-review", removed.worktree);
}
