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
    const text = (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text;
    const kept = try j.arena.allocator().dupe(u8, text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    return kept;
}

test "a repository is shown under its alias" {
    const j = try Journey.start(.{ .aliases = &.{.{ .repository = "/r/gone", .alias = "Old" }} });
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    var list = (try j.shown()).view_model.RepositoryListFoldout;
    try expectEqualStrings("demo", list.repositories.?[0].name); // the last part of its path
    try expectEqualStrings(journey.demo, list.current.?);

    j.send(.@"repository.contextMenu", .{ .repository = journey.demo });
    j.send(.@"repository.alias.create", {});
    try j.expectStack(&.{ .ChangesView, .CreateAliasDialog });
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .CreateAliasDialog = .{ .alias = " Demo app " } });
    j.send(.@"dialog.submit", {});
    const request = (try j.request(.@"Op.SetRepositoryAlias")).request.@"Op.SetRepositoryAlias";
    try expectEqualStrings(journey.demo, request.repository);
    try expectEqualStrings("Demo app", request.alias);
    try j.finishWith(.@"Op.SetRepositoryAlias", j.status(.{}));
    try j.expectStack(&.{.ChangesView});

    j.send(.@"repositoryList.toggle", {});
    list = (try j.shown()).view_model.RepositoryListFoldout;
    try expectEqualStrings("Demo app", list.repositories.?[0].name);
    try expectEqualStrings(journey.demo, list.repositories.?[0].path);
    try expectEqual(2, j.app.aliases.get().?.len); // the alias loaded at start is kept
    j.send(.@"repository.copyName", {});
    try expectEqualStrings("Demo app", try copied(j));
}

test "the copy actions copy what they name" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branchList.toggle", {});
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.copyName", {});
    try expectEqualStrings("feature-x", try copied(j));
    try j.expectStack(&.{ .ChangesView, .BranchListFoldout }); // the menu closes, the list stays
    j.send(.dismiss, {});
    j.send(.@"branch.copyName", {});
    try expectEqualStrings("main", try copied(j)); // without a menu: the current branch

    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.copyPath", {});
    try expectEqualStrings("/r/demo/notes.txt", try copied(j));
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.copyRelativePath", {});
    try expectEqualStrings("notes.txt", try copied(j));
    try expect(!try j.can(.@"file.copyPath")); // no menu, no path

    j.send(.@"repository.copyPath", {});
    try expectEqualStrings(journey.demo, try copied(j));
}

test "the app settings start with git's identity and keep what is saved" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"app.settings.open", {});
    try expectEqualStrings("Ada", (try j.form(.AppSettingsDialog)).fields.name.?);
    j.edit(.{ .AppSettingsDialog = .{ .name = "Ada Lovelace" } });
    j.send(.@"dialog.submit", {});
    const saved = (try j.request(.@"Op.SaveAppSettings")).request.@"Op.SaveAppSettings";
    try expectEqualStrings("Ada Lovelace", saved.name);
    try expectEqualStrings("ada@example.com", saved.email);
    try j.finishEmpty(.@"Op.SaveAppSettings");
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("Ada Lovelace", j.app.identity.get().?.name);

    j.send(.@"app.settings.open", {});
    try expectEqualStrings("Ada Lovelace", (try j.form(.AppSettingsDialog)).fields.name.?);
}

test "the diff settings change how the diff is shown" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(!try j.can(.@"diffSettings.open")); // no diff is shown
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    const hunk: t.DiffHunk = .{
        .header = "@@ -1 +1 @@",
        .oldStart = 1,
        .oldLines = 1,
        .newStart = 1,
        .newLines = 1,
        .lines = &.{.{ .kind = .added, .newLine = 1, .text = "x" }},
    };
    const loaded: t.LoadedDiff = .{ .path = "app.js", .canExpand = true, .hunks = &.{hunk} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = loaded }, j.status(.{}));
    j.send(.@"diffSettings.open", {});
    var model = (try j.shown()).view_model.DiffSettingsPopover;
    try expectEqual(2, model.layouts.len); // every layout, the one shown selected
    try expectEqual(t.LayoutChoice{ .layout = .unified, .selected = true }, model.layouts[0]);
    try expectEqual(t.LayoutChoice{ .layout = .split, .selected = false }, model.layouts[1]);
    try expectEqualStrings("Split", t.Layout.text(model.layouts[1].layout));
    try expect(!model.hideWhitespace);
    j.send(.@"diffSettings.layout.set", .{ .layout = .split });
    var settings = (try j.request(.@"Op.SaveDiffSettings")).request.@"Op.SaveDiffSettings";
    try expectEqual(.split, settings.layout); // the request holds the settings as they will be
    try expect(!settings.hideWhitespace);
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .DiffSettingsPopover });
    model = (try j.shown()).view_model.DiffSettingsPopover;
    try expect(!model.layouts[0].selected and model.layouts[1].selected);
    j.send(.@"diffSettings.hideWhitespace.toggle", {});
    settings = (try j.request(.@"Op.SaveDiffSettings")).request.@"Op.SaveDiffSettings";
    try expectEqual(.split, settings.layout);
    try expect(settings.hideWhitespace);
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    try expect((try j.shown()).view_model.DiffSettingsPopover.hideWhitespace);
    j.send(.@"diffSettings.close", {});
    const diff = try journey.linesOf((try j.shown()).view_model.ChangesView);
    try expectEqual(.split, diff.layout);
    try expect(diff.hideWhitespace);
}

test "a prompt that is turned off runs the operation straight away" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .discardingChanges = false } } });
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"changes.file.discard", {});
    const request = try j.request(.@"Op.DiscardChanges");
    try expectEqualStrings("notes.txt", request.call.params.@"Op.DiscardChanges".path.?);
    try expectEqualStrings("notes.txt", request.request.@"Op.DiscardChanges".file.path);
    try j.expectStack(&.{ .ChangesView, .ChangedFileContextMenu }); // no dialog asked
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
}

test "a worktree for the branch of a menu starts with that branch" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branchList.toggle", {});
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.checkoutInWorktree", {});
    const form = try j.form(.AddWorktreeDialog);
    try expectEqualStrings("feature-x", form.fields.branch.?);
    try expectEqualStrings("Required", form.errors.name.?);
    j.edit(.{ .AddWorktreeDialog = .{ .name = "review" } });
    j.send(.@"dialog.submit", {});
    const request = (try j.request(.@"Op.AddWorktree")).request.@"Op.AddWorktree";
    try expectEqualStrings("~/Documents/GitDesk/review", request.path); // the folder and the name in it
    try expectEqualStrings("feature-x", request.branch);
}

test "help opens what the payload names" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"help.open", .{ .topic = .keyboardShortcuts });
    const request = try j.request(.@"Op.OpenExternal");
    try expectEqual(.keyboardShortcuts, request.call.params.@"Op.OpenExternal".topic.?);
    try expectEqual(.@"help.open", request.call.action.?);
    // The case of the help holds its topic, and no path.
    try expectEqual(t.OpenRequest{ .help = .keyboardShortcuts }, request.request.@"Op.OpenExternal");
    try j.finishEmpty(.@"Op.OpenExternal");
    try j.expectStack(&.{.ChangesView});
}

test "every view has a view model, and a view with a form holds its values while it is open" {
    const j = try Journey.start(.{});
    defer j.destroy();
    inline for (@typeInfo(M.View).@"enum".field_names) |name| {
        const view = @field(M.View, name);
        const params = uim.typed.blank(M.ViewParamsOf(view));
        _ = j.app.viewModel(j.arena.allocator(), view, params, &.{});
        j.app.onOpen(view, params);
        if (comptime M.formOf(view)) |form| {
            try expect(j.app.forms.get(form) != null);
            _ = j.app.validate(j.arena.allocator(), form);
        }
        j.app.onClose(view, params);
    }
}

/// The request of the last action, which opens something outside GitDesk.
fn opened(j: *Journey) !t.OpenRequest {
    const request = (try j.request(.@"Op.OpenExternal")).request.@"Op.OpenExternal";
    const kept = uim.typed.clone(j.arena.allocator(), request);
    try j.finishEmpty(.@"Op.OpenExternal");
    return kept;
}

/// Expects `request` to open `path` with `target`.
fn expectOpens(target: t.ExternalTarget, path: []const u8, request: t.OpenRequest) !void {
    try expectEqual(target, std.meta.activeTag(request));
    const opens = switch (request) {
        .help, .gitConfig => return error.TestExpectedPath,
        inline else => |at| at,
    };
    try expectEqualStrings(path, opens);
}

test "what is opened outside is named, with the path it is at" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.openInEditor", {});
    try expectOpens(.editor, journey.demo, try opened(j));
    j.send(.@"repository.openInTerminal", {});
    try expectOpens(.terminal, journey.demo, try opened(j));
    j.send(.@"repository.openWith", {});
    try expectOpens(.chooser, journey.demo, try opened(j));

    // A file is named by where it is, not by its place in the repository.
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.reveal", {});
    try expectOpens(.fileManager, "/r/demo/notes.txt", try opened(j));
    try j.expectStack(&.{.ChangesView});
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.openDefault", {});
    try expectOpens(.defaultProgram, "/r/demo/notes.txt", try opened(j));
    // The menu of a file opens the repository with a repository's action.
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"repository.showInFinder", {});
    try expectOpens(.fileManager, journey.demo, try opened(j));

    // The repository of a menu, not the current one.
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.contextMenu", .{ .repository = "/r/other" });
    j.send(.@"repository.openInEditor", {});
    try expectOpens(.editor, "/r/other", try opened(j));
    j.send(.dismiss, {});

    j.send(.@"app.settings.open", {});
    j.send(.@"git.config.edit", {});
    // The case holds no path: the executor knows where git keeps it.
    try expectEqual(@as(t.OpenRequest, .gitConfig), try opened(j));
    try j.expectStack(&.{ .ChangesView, .AppSettingsDialog });
}

/// Expects the error dialog to show `name`, with `cause` the app core worded, and closes it.
fn expectFailure(j: *Journey, name: M.Error, cause: []const u8) !void {
    const shown = (try j.shown()).@"error".?;
    try expectEqual(name, shown.name);
    try expectEqualStrings(cause, shown.cause);
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    try expectEqual(0, j.unresolved()); // the platform's effects are the whole call: no status is read
    j.send(.@"dialog.submit", {});
}

test "a shell fails an effect of the platform with an error, and the core words it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.reveal", {});
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Path.Missing" });
    try expectFailure(j, .@"Path.Missing", "Couldn't show /r/demo/notes.txt: it is not there any more.");

    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.openDefault", {});
    // What the platform said follows, as the platform words it.
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Shell.Refused", .cause = "The application can't be opened." });
    try expectFailure(
        j,
        .@"Shell.Refused",
        "Couldn't open /r/demo/notes.txt: the system didn't do it. The application can't be opened.",
    );

    j.send(.@"repository.openWith", {});
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Shell.Unsupported" });
    const unsupported = "Couldn't open /r/demo with another program: GitDesk can't do this here.";
    try expectFailure(j, .@"Shell.Unsupported", unsupported);

    j.send(.@"repository.copyPath", {});
    try j.fail(.@"Op.CopyToClipboard", .{ .name = .@"Shell.Refused" });
    try expectFailure(j, .@"Shell.Refused", "Couldn't copy to the clipboard: the system didn't do it.");

    j.send(.@"repository.copyName", {});
    try j.fail(.@"Op.CopyToClipboard", .{ .name = .@"Shell.Unsupported", .cause = "No pasteboard." });
    const no_pasteboard = "Couldn't copy to the clipboard: GitDesk can't do this here. No pasteboard.";
    try expectFailure(j, .@"Shell.Unsupported", no_pasteboard);

    j.send(.@"repository.openInEditor", {});
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Path.Missing", .cause = "The folder doesn't exist." });
    try expectFailure(
        j,
        .@"Path.Missing",
        "Couldn't open /r/demo in an editor: it is not there any more. The folder doesn't exist.",
    );
}

test "a command of git the shell doesn't run reads the status after it, and is no conflict" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.merge.open", {});
    j.edit(.{ .MergeDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    try j.failWith(
        .@"Op.Merge",
        .{ .name = .@"Shell.Unsupported" },
        j.status(.{ .operation = .merge, .conflicts = &.{"app.js"} }),
    );
    const shown = (try j.shown()).@"error".?;
    try expectEqual(.@"Shell.Unsupported", shown.name);
    try expectEqualStrings("Couldn't do this: GitDesk can't do this here.", shown.cause);
    try j.expectStack(&.{ .ChangesView, .MergeDialog, .ErrorDialog });
}

test "the repository settings leave the remote alone unless a URL is entered" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.settings.open", {});
    j.send(.@"dialog.submit", {});
    const unchanged = (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings";
    try expectEqual(null, unchanged.remoteUrl);
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{}));
    j.send(.@"repository.settings.open", {});
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = " https://example.com/ada/demo.git " } });
    j.send(.@"dialog.submit", {});
    const saved = (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings";
    try expectEqualStrings("https://example.com/ada/demo.git", saved.remoteUrl.?);
}

test "a worktree is switched to and removed by what the list names it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"worktreeList.toggle", {});
    j.send(.@"worktree.select", .{ .worktree = "/r/demo-review" });
    const to = (try j.request(.@"Op.SwitchWorktree")).request.@"Op.SwitchWorktree";
    try expectEqualStrings("/r/demo-review", to.worktree);
    try j.finishWith(.@"Op.SwitchWorktree", j.status(.{}));

    j.send(.@"worktreeList.toggle", {});
    j.send(.@"worktree.contextMenu", .{ .worktree = "/r/demo-review" });
    j.send(.@"worktree.remove", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmRemoveWorktreeDialog }); // Settings › Prompts asks first
    j.send(.@"dialog.submit", {});
    const removed = (try j.request(.@"Op.RemoveWorktree")).request.@"Op.RemoveWorktree";
    try expectEqualStrings("/r/demo-review", removed.worktree);
}
