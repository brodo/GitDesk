//! Journeys: the remaining dialogs and menus. Repositories and their
//! aliases, what the copy actions copy, the settings, and the prompts that
//! can be turned off.

const std = @import("std");
const builtin = @import("builtin");
const uim = @import("uim");
const app_texts = @import("gitdesk_app").texts;
const journey = @import("journey.zig");
const Journey = journey.Journey;
const App = journey.App;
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
    // The toolbar names the repository open as the list does
    // (docs/adr/index.md#0164).
    try expectEqualStrings("demo", (try j.shown()).top().view_model.ChangesView.chrome.repository.?);
    j.send(.@"repositoryList.toggle", {});
    var list = (try j.shown()).top().view_model.RepositoryListFoldout;
    try expectEqualStrings("demo", list.sections[0].repositories[0].name); // the last part of its path
    try expectEqualStrings(journey.demo, list.current.?);

    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.alias.edit", {});
    try j.expectStack(&.{ .ChangesView, .CreateAliasDialog });
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .CreateAliasDialog = .{ .alias = " Demo app " } });
    j.send(.@"dialog.submit", {});
    const request = (try j.request(.@"Op.SetRepositoryAlias")).request.@"Op.SetRepositoryAlias";
    try expectEqualStrings(journey.demo, request.repository);
    try expectEqualStrings("Demo app", request.alias);
    try j.finishWith(.@"Op.SetRepositoryAlias", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("Demo app", (try j.shown()).top().view_model.ChangesView.chrome.repository.?);
    j.send(.@"area.select", .{ .area = .history });
    try expectEqualStrings("Demo app", (try j.shown()).top().view_model.HistoryView.chrome.repository.?);
    j.send(.@"area.select", .{ .area = .changes });

    j.send(.@"repositoryList.toggle", {});
    list = (try j.shown()).top().view_model.RepositoryListFoldout;
    const row = list.sections[0].repositories[0];
    try expectEqualStrings("Demo app", row.name);
    try expectEqualStrings(journey.demo, row.path);
    // Its alternate, with Option held, names it as the row does.
    try expectEqualStrings("Demo app in New Window", row.inNewWindow);
    try expectEqual(2, j.app.shared.aliases.get().?.len); // the alias loaded at start is kept
    j.send(.@"repository.copyName", {});
    try expectEqualStrings("Demo app", try copied(j));

    // Renamed, the repository has the new name in the toolbar too.
    j.send(.@"repository.alias.edit", {});
    // The field starts with the alias the repository has (ADR 0172).
    try expectEqualStrings("Demo app", (try j.form(.CreateAliasDialog)).fields.alias.?);
    try expect(try j.can(.@"dialog.submit"));
    j.edit(.{ .CreateAliasDialog = .{ .alias = "Renamed" } });
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.SetRepositoryAlias", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("Renamed", (try j.shown()).top().view_model.ChangesView.chrome.repository.?);
    j.send(.@"repositoryList.toggle", {});
    try expectEqualStrings("Renamed", (try j.modelOf(.RepositoryListFoldout)).sections[0].repositories[0].name);
}

/// The name the toolbar gives the repository open.
fn toolbarName(j: *Journey) ![]const u8 {
    return (try j.modelOf(.ChangesView)).chrome.repository.?;
}

/// The alias dialog shown has the title `title` and the primary button `primary`: "Create Alias"
/// for a repository without an alias, "Edit Alias" and "Save" for one that has one (ADR 0172).
fn expectAliasWords(j: *Journey, title: []const u8, primary: []const u8) !void {
    const model = try j.modelOf(.CreateAliasDialog);
    try expectEqualStrings(title, model.title);
    try expectEqualStrings(primary, model.primary);
}

test "the Repository menu gives the repository open an alias, and removes it" {
    // docs/adr/index.md#0172
    const j = try Journey.start(.{});
    defer j.destroy();
    // Without an alias, the menu bar edits one and removes none.
    try expect(try j.can(.@"repository.alias.edit"));
    try expect(!try j.can(.@"repository.alias.remove"));
    j.send(.@"repository.alias.edit", {});
    try j.expectStack(&.{ .ChangesView, .CreateAliasDialog });
    try expectEqualStrings("", (try j.form(.CreateAliasDialog)).fields.alias.?);
    try expectAliasWords(j, "Create Alias", "Create Alias");
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .CreateAliasDialog = .{ .alias = "Demo app" } });
    j.send(.@"dialog.submit", {});
    const set = (try j.request(.@"Op.SetRepositoryAlias")).request.@"Op.SetRepositoryAlias";
    try expectEqualStrings(journey.demo, set.repository);
    const saved = try j.step(.@"Op.SetRepositoryAlias", .@"State.Rename");
    try expectEqualStrings(journey.demo, saved.repository);
    try expectEqualStrings("Demo app", saved.alias.?);
    // Its report of the saved alias comes again once the call went on, and is refused as stale.
    try j.answerTwice(.@"Op.SetRepositoryAlias", .{ .@"State.Rename" = {} });
    try j.finishWith(.@"Op.SetRepositoryAlias", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    // The toolbar names it by its alias (ADR 0164).
    try expectEqualStrings("Demo app", try toolbarName(j));

    // Opened again, the dialog starts with the alias; cancelled, nothing changes.
    try expect(try j.can(.@"repository.alias.remove"));
    j.send(.@"repository.alias.edit", {});
    try expectEqualStrings("Demo app", (try j.form(.CreateAliasDialog)).fields.alias.?);
    try expectAliasWords(j, "Edit Alias", "Save");
    j.send(.@"dialog.cancel", {});
    try expectEqualStrings("Demo app", try toolbarName(j));

    // Removed, the repository is named by the last part of its path, and the saved state holds no
    // alias of it.
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"repository.alias.remove", {});
    try expectEqualStrings(journey.demo, (try j.request(.@"Op.RemoveAlias")).request.@"Op.RemoveAlias".repository);
    const removed = try j.step(.@"Op.RemoveAlias", .@"State.Rename");
    try expectEqualStrings(journey.demo, removed.repository);
    try expectEqual(null, removed.alias);
    try j.finishWith(.@"Op.RemoveAlias", j.status(.{}));
    try j.expectStack(&.{.HistoryView});
    try expectEqualStrings("demo", (try j.modelOf(.HistoryView)).chrome.repository.?);
    try expectEqual(0, j.app.shared.aliases.get().?.len);
    try expect(!try j.can(.@"repository.alias.remove"));
    j.send(.@"repositoryList.toggle", {});
    try expectEqualStrings("demo", (try j.modelOf(.RepositoryListFoldout)).sections[0].repositories[0].name);
    // The dialog starts empty again.
    j.send(.@"repository.alias.edit", {});
    try j.expectStack(&.{ .HistoryView, .CreateAliasDialog });
    try expectEqualStrings("", (try j.form(.CreateAliasDialog)).fields.alias.?);
    try expectAliasWords(j, "Create Alias", "Create Alias");
}

test "a row of the list of repositories has no menu, and what acts on a repository acts on the one open" {
    // docs/adr/index.md#0223
    const j = try Journey.start(.{ .aliases = &.{.{ .repository = "/r/other", .alias = "Other app" }} });
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    try j.expectStack(&.{ .ChangesView, .RepositoryListFoldout });
    // The list switches and adds; its rows open no menu.
    try expect(try j.can(.@"repository.select") and try j.can(.@"repository.clone.open"));
    // The menu bar's actions over it act on the repository open, which has no alias, whatever
    // alias another repository of the list has.
    try expect(try j.can(.@"repository.alias.edit") and !try j.can(.@"repository.alias.remove"));
    j.send(.@"repository.alias.edit", {});
    try expectAliasWords(j, "Create Alias", "Create Alias");
    try expectEqualStrings("", (try j.form(.CreateAliasDialog)).fields.alias.?);
    j.send(.@"dialog.cancel", {});
    j.send(.@"repository.copyPath", {});
    try expectEqualStrings(journey.demo, try copied(j));
    try expectEqualStrings("Other app", j.app.repositoryName("/r/other"));
}

test "the toolbar names the repository open, after a switch by its alias" {
    const j = try Journey.start(.{ .aliases = &.{.{ .repository = "/r/other", .alias = "Other app" }} });
    defer j.destroy();
    try expectEqualStrings("demo", (try j.shown()).top().view_model.ChangesView.chrome.repository.?);
    // The toolbar's button and the View menu's item open the list.
    try expect(try j.can(.@"repositoryList.toggle") and try j.can(.@"repositoryList.open"));
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other", .stash = true }));
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("Other app", (try j.shown()).top().view_model.ChangesView.chrome.repository.?);
    j.send(.@"area.select", .{ .area = .history });
    try expectEqualStrings("Other app", (try j.shown()).top().view_model.HistoryView.chrome.repository.?);
    j.send(.@"area.select", .{ .area = .stash });
    try expectEqualStrings("Other app", (try j.shown()).top().view_model.StashView.chrome.repository.?);
    j.send(.@"repositoryList.open", {});
    const list = (try j.shown()).top().view_model.RepositoryListFoldout;
    try expectEqualStrings("/r/other", list.current.?);
    for (list.sections[0].repositories) |item| if (std.mem.eql(u8, item.path, "/r/other"))
        try expectEqualStrings("Other app", item.name);
    // While the list is open, the toolbar's button closes it.
    j.send(.@"repositoryList.toggle", {});
    try j.expectStack(&.{.StashView});
    try j.switchTo(journey.demo, j.status(.{}));
    try expectEqualStrings("demo", (try j.shown()).top().view_model.ChangesView.chrome.repository.?);
}

test "without a repository, the list of repositories is not offered" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    try j.expectStack(&.{.NoRepositoriesView});
    try expect(!try j.can(.@"repositoryList.open") and !try j.can(.@"repositoryList.toggle"));
}

test "the copy actions copy what they name" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.copyName", {});
    try expectEqualStrings("feature-x", try copied(j));
    try j.expectStack(&.{.ChangesView}); // the menu closes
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

test "the items of the menu bar act on the file selected" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // Nothing is selected: the items of the menu bar that act on a file are not offered.
    const file_items = [_]M.Action{
        .@"file.copyPath",       .@"file.copyRelativePath",        .@"file.reveal",
        .@"file.openInEditor",   .@"file.openDefault",             .@"changes.file.discard",
        .@"changes.file.ignore", .@"changes.file.ignoreExtension",
    };
    for (file_items) |action| try expect(!try j.can(action));

    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "notes.txt" } }, j.status(.{}));
    try expectEqualStrings(
        "Ignore All *.txt Files (Add to .gitignore)",
        (try j.shown()).top().view_model.ChangesView.ignoreExtension.?,
    );
    j.send(.@"file.copyPath", {});
    try expectEqualStrings("/r/demo/notes.txt", try copied(j));
    j.send(.@"file.copyRelativePath", {});
    try expectEqualStrings("notes.txt", try copied(j));
    j.send(.@"file.reveal", {});
    try expectOpens(.fileManager, "/r/demo/notes.txt", try opened(j));
    j.send(.@"file.openInEditor", {});
    try expectOpens(.editor, "/r/demo/notes.txt", try opened(j));
    j.send(.@"file.openDefault", {});
    try expectOpens(.defaultProgram, "/r/demo/notes.txt", try opened(j));
    j.send(.@"changes.file.ignore", {});
    try expectEqualStrings("notes.txt", (try j.request(.@"Op.IgnorePath")).request.@"Op.IgnorePath".pattern);
    try j.answer(.@"Op.IgnorePath", .{ .@"File.AppendLine" = {} });
    try j.answer(.@"Op.IgnorePath", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.IgnorePath", .{ .@"Git.Diff" = .{ .path = "notes.txt" } });
    // The menu of another file acts on its own.
    j.send(.@"changes.file.contextMenu", .{ .path = "app.js" });
    j.send(.@"file.copyRelativePath", {});
    try expectEqualStrings("app.js", try copied(j));
    j.send(.@"changes.file.ignoreExtension", {});
    try expectEqualStrings("*.txt", (try j.request(.@"Op.IgnorePath")).request.@"Op.IgnorePath".pattern);
    // The diff of the file selected is read again after the status.
    try j.answer(.@"Op.IgnorePath", .{ .@"File.AppendLine" = {} });
    try j.answer(.@"Op.IgnorePath", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.IgnorePath", .{ .@"Git.Diff" = .{ .path = "notes.txt" } });

    // Branch › Discard Changes… names the file selected, and discards it alone.
    j.send(.@"changes.file.discard", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardChangesDialog });
    const asked = (try j.shown()).top().view_model.ConfirmDiscardChangesDialog.confirmation;
    try expect(std.mem.indexOf(u8, asked.message, "notes.txt") != null);
    j.send(.@"dialog.submit", {});
    const discard = (try j.request(.@"Op.DiscardChanges")).request.@"Op.DiscardChanges";
    try expectEqualStrings("notes.txt", discard.file.path);
    // The file is no change any more: nothing is selected, and the items are not offered.
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{ .changes = &.{} }));
    for (file_items) |action| try expect(!try j.can(action));

    // In the history, the file of a commit selected; no changed file is.
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, j.status(.{}));
    try expect(!try j.can(.@"file.copyPath"));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js" } }, j.status(.{}));
    try expect(!try j.can(.@"changes.file.discard") and !try j.can(.@"changes.file.ignore"));
    j.send(.@"file.copyRelativePath", {});
    try expectEqualStrings("app.js", try copied(j));
    j.send(.@"file.openInEditor", {});
    try expectOpens(.editor, "/r/demo/app.js", try opened(j));
    j.send(.@"file.reveal", {});
    try expectOpens(.fileManager, "/r/demo/app.js", try opened(j));
    j.send(.@"file.openDefault", {});
    try expectOpens(.defaultProgram, "/r/demo/app.js", try opened(j));
    j.send(.@"file.copyPath", {});
    try expectEqualStrings("/r/demo/app.js", try copied(j));
}

/// The control of the field `field` of the settings changes to what `fields` holds, and applies it:
/// a checkbox, a pop-up button or a radio button as it changes, a text field as it is left
/// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
fn applySetting(j: *Journey, fields: t.AppSettingsFields, field: t.SettingsField) void {
    j.edit(.{ .AppSettingsDialog = fields });
    j.send(.@"settings.apply", .{ .field = field });
}

test "the app settings start with git's identity, and a name is written once its field is left" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.openSettings(.{});
    try expectEqualStrings("Ada", (try j.form(.AppSettingsDialog)).fields.name.?);
    // Typed, nothing is written, nor is anything saved or cancelled: the window has no such button.
    j.edit(.{ .AppSettingsDialog = .{ .name = "Ada Lovelace" } });
    try expect(!j.holds(.@"Op.SaveSettings"));
    try expect(!try j.can(.@"dialog.submit") and !try j.can(.@"dialog.cancel"));
    j.send(.@"settings.apply", .{ .field = .name });
    const saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expectEqualStrings("Ada Lovelace", saved.name.?);
    try expectEqual(null, saved.email);
    try expectEqual(null, saved.settings);
    const written = try j.step(.@"Op.SaveSettings", .@"Git.SetGlobalConfig");
    try expectEqual(.userName, written.key);
    try j.finishEmpty(.@"Op.SaveSettings");
    try j.expectStack(&.{.AppSettingsDialog}); // the window stays
    try expectEqualStrings("Ada Lovelace", j.app.shared.identity.get().?.name);
    try expectEqual(null, j.app.shared.pending.get());

    // An email that is not one shows its error once left, and writes nothing.
    applySetting(j, .{ .email = "ada" }, .email);
    try expectEqualStrings("Not an email address", (try j.form(.AppSettingsDialog)).errors.email.?);
    try expect(!j.holds(.@"Op.SaveSettings"));
    try expectEqualStrings("ada@example.com", j.app.shared.identity.get().?.email);
    // Left as it was, a field writes nothing either.
    applySetting(j, .{ .email = "ada@example.com" }, .email);
    try expect(!j.holds(.@"Op.SaveSettings"));

    j.send(.@"window.close", {});
    try j.expectStack(&.{.ChangesView});
    try j.openSettings(.{});
    try expectEqualStrings("Ada Lovelace", (try j.form(.AppSettingsDialog)).fields.name.?);
}

test "the app settings set the branch a new repository starts on, writing it only where it changed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // git's global config names none: the settings show main, and leaving it so writes none.
    try j.openSettings(.{});
    var form = try j.form(.AppSettingsDialog);
    try expectEqualStrings("main", form.fields.defaultBranch.?);
    try expectEqualStrings("Default branch name for new repositories", M.labelOf(.AppSettingsDialog, .defaultBranch).?);
    j.send(.@"settings.apply", .{ .field = .defaultBranch });
    try expect(!j.holds(.@"Op.SaveSettings"));

    // A name git doesn't take is saved as one it does, as GitHub Desktop's preferences say; none
    // is not saved.
    applySetting(j, .{ .defaultBranch = "" }, .defaultBranch);
    try expectEqualStrings("Required", (try j.form(.AppSettingsDialog)).errors.defaultBranch.?);
    try expect(!j.holds(.@"Op.SaveSettings"));
    j.edit(.{ .AppSettingsDialog = .{ .defaultBranch = "my trunk" } });
    form = try j.form(.AppSettingsDialog);
    try expectEqual(null, form.errors.defaultBranch);
    try expectEqualStrings("Will be saved as my-trunk", form.hints.defaultBranch.?);
    j.send(.@"settings.apply", .{ .field = .defaultBranch });
    // Left, the field shows the name as it is saved.
    try expectEqualStrings("my-trunk", (try j.form(.AppSettingsDialog)).fields.defaultBranch.?);
    const written = try j.step(.@"Op.SaveSettings", .@"Git.SetGlobalConfig");
    try expectEqual(.initDefaultBranch, written.key);
    try expectEqualStrings("my-trunk", written.value);
    try j.finishEmpty(.@"Op.SaveSettings");
    try j.expectSteps(&.{ .@"Git.SigningKeys", .@"Git.CompareTools", .@"External.Programs", .@"Git.SetGlobalConfig" });

    // The settings open with what was written.
    j.send(.@"window.close", {});
    try j.openSettings(.{});
    try expectEqualStrings("my-trunk", (try j.form(.AppSettingsDialog)).fields.defaultBranch.?);
}

test "the app settings show the branch git's global config names for new repositories" {
    const j = try Journey.start(.{ .new_repository_branch = "trunk" });
    defer j.destroy();
    try j.openSettings(.{});
    try expectEqualStrings("trunk", (try j.form(.AppSettingsDialog)).fields.defaultBranch.?);
    // Left unchanged, it isn't written again.
    j.send(.@"settings.apply", .{ .field = .defaultBranch });
    try expect(!j.holds(.@"Op.SaveSettings"));
}

test "the settings have a pane each for Integrations, Git, Prompts, Templates and Repositories" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.openSettings(.{});
    var model = (try j.shown()).top().view_model.AppSettingsDialog;
    const all: []const t.SettingsPane = &.{ .integrations, .git, .prompts, .templates, .repositories };
    try std.testing.expectEqualSlices(t.SettingsPane, all, model.panes.?);
    // A first start shows Integrations.
    try expectEqual(.integrations, model.pane.?);
    try expectEqualStrings("Integrations", model.title);
    var first: ?u64 = null;
    const titles = [_][]const u8{ "Git", "Prompts", "Integrations" };
    for ([_]t.SettingsPane{ .git, .prompts, .integrations }, titles) |
        pane,
        title,
    | {
        j.send(.@"settings.pane.select", .{ .pane = pane });
        if (first == null) first = try j.idOf(.@"Op.SaveSettings");
        model = (try j.shown()).top().view_model.AppSettingsDialog;
        // Shown at once, before it is saved.
        try expectEqual(pane, model.pane.?);
        try expectEqualStrings(title, model.title);
        try j.expectStack(&.{.AppSettingsDialog});
    }
    // Back at the pane saved, the last call saves it once the first is written.
    j.resolve(first.?, .{ .result = .{ .@"State.Settings" = {} } });
    try expectEqual(.integrations, (try j.step(.@"Op.SaveSettings", .@"State.Settings")).pane);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(.integrations, j.state().settings.pane);
    try expect(!j.app.shared.pane_waits);
    j.send(.@"settings.pane.select", .{ .pane = .prompts });
    const written = try j.step(.@"Op.SaveSettings", .@"State.Settings");
    try expectEqual(.prompts, written.pane);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(.prompts, j.state().settings.pane);
    // Closed and opened again, the window shows the pane shown last.
    j.send(.@"window.close", {});
    try j.openSettings(.{});
    try expectEqual(.prompts, (try j.shown()).top().view_model.AppSettingsDialog.pane.?);
}

test "a change of the settings that fails to save says so in the pane, and the field shows what was saved" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.openSettings(.{});
    applySetting(j, .{ .forcePushing = false }, .forcePushing);
    try expect(!(try j.form(.AppSettingsDialog)).fields.forcePushing.?);
    try j.fail(.@"Op.SaveSettings", .{ .name = .@"Git.Failed", .cause = "The disk is full." });
    try j.expectStack(&.{.AppSettingsDialog});
    const model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings("Couldn't save the settings: The disk is full.", model.notice.?.text);
    try expectEqual(null, (try j.shown()).@"error");
    try expect((try j.form(.AppSettingsDialog)).fields.forcePushing.?);
    try expect(j.state().settings.prompts.forcePushing);
    try expectEqual(null, j.app.shared.pending.get());
    // A name that git refuses goes back to the one it has.
    applySetting(j, .{ .name = "Ada Lovelace" }, .name);
    try j.fail(.@"Op.SaveSettings", .{ .name = .@"Git.Failed", .cause = "could not lock config file" });
    try expectEqualStrings("Ada", (try j.form(.AppSettingsDialog)).fields.name.?);
    // The next change that saves says nothing more.
    applySetting(j, .{ .undoCommit = false }, .undoCommit);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(null, (try j.shown()).top().view_model.AppSettingsDialog.notice);
    try expect(!j.state().settings.prompts.undoCommit and j.state().settings.prompts.forcePushing);
}

test "a change of the settings while another is written is written with it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.openSettings(.{});
    // The first writes git's config; the second replaces it and waits for its turn.
    applySetting(j, .{ .name = "Ada Lovelace" }, .name);
    const first = try j.idOf(.@"Op.SaveSettings");
    _ = try j.step(.@"Op.SaveSettings", .@"Git.SetGlobalConfig");
    applySetting(j, .{ .forcePushing = false }, .forcePushing);
    // A third replaces the second before it began: what each applied is written by the last.
    applySetting(j, .{ .branchSwitchBehavior = .stash }, .branchSwitchBehavior);
    const last = try j.idOf(.@"Op.SaveSettings");
    try expect(last != first);
    try expect(!j.rt.awaits(last));
    j.resolve(first, .{ .result = .{ .@"Git.SetGlobalConfig" = {} } });
    const saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expectEqualStrings("Ada Lovelace", saved.name.?);
    try expect(!saved.settings.?.prompts.forcePushing);
    try expectEqual(.stash, saved.settings.?.branchSwitchBehavior);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(0, j.unresolved());
    try expectEqual(null, j.app.shared.pending.get());
    try expectEqualStrings("Ada Lovelace", j.app.shared.identity.get().?.name);
    try expect(!j.state().settings.prompts.forcePushing);
    try expectEqual(.stash, j.state().settings.branchSwitchBehavior);
}

test "a pane picked and picked back while it is saved is saved as it was picked last" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.openSettings(.{});
    j.send(.@"settings.pane.select", .{ .pane = .git });
    const first = try j.idOf(.@"Op.SaveSettings");
    try expectEqual(.git, (try j.step(.@"Op.SaveSettings", .@"State.Settings")).pane);
    j.send(.@"settings.pane.select", .{ .pane = .integrations });
    j.resolve(first, .{ .result = .{ .@"State.Settings" = {} } });
    try expectEqual(.integrations, (try j.step(.@"Op.SaveSettings", .@"State.Settings")).pane);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(.integrations, j.state().settings.pane);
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
    const loaded: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{hunk} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = loaded }, j.status(.{}));
    j.send(.@"diffSettings.open", {});
    var model = (try j.shown()).top().view_model.DiffSettingsPopover;
    try expectEqual(3, model.layouts.len); // every layout, the one shown selected
    try expectEqual(t.LayoutChoice{ .layout = .unified, .selected = true }, model.layouts[0]);
    try expectEqual(t.LayoutChoice{ .layout = .split, .selected = false }, model.layouts[1]);
    try expectEqual(t.LayoutChoice{ .layout = .words, .selected = false }, model.layouts[2]);
    try expectEqualStrings("Split", t.Layout.text(model.layouts[1].layout));
    try expectEqualStrings("Words", t.Layout.text(model.layouts[2].layout));
    try expect(!model.hideWhitespace);
    j.send(.@"diffSettings.layout.set", .{ .layout = .split });
    var settings = (try j.request(.@"Op.SaveDiffSettings")).request.@"Op.SaveDiffSettings";
    try expectEqual(.split, settings.layout); // the request holds the settings as they will be
    try expect(!settings.hideWhitespace);
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .DiffSettingsPopover });
    model = (try j.shown()).top().view_model.DiffSettingsPopover;
    try expect(!model.layouts[0].selected and model.layouts[1].selected);
    j.send(.@"diffSettings.hideWhitespace.toggle", {});
    settings = (try j.request(.@"Op.SaveDiffSettings")).request.@"Op.SaveDiffSettings";
    try expectEqual(.split, settings.layout);
    try expect(settings.hideWhitespace);
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"State.ShowDiffs" = {} });
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Status" = j.status(.{}) });
    // The diff shown is read again hiding white space.
    try expect((try j.step(.@"Op.SaveDiffSettings", .@"Git.Diff")).hideWhitespace);
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Diff" = loaded });
    try expect((try j.shown()).top().view_model.DiffSettingsPopover.hideWhitespace);
    j.send(.dismiss, {});
    const diff = try journey.linesOf((try j.shown()).top().view_model.ChangesView);
    try expectEqual(.split, diff.layout);
    try expect(j.app.shared.hide_whitespace);

    // A file that changes nothing but white space says so, as GitHub Desktop says it.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try expect((try j.step(.@"Op.RefreshStatus", .@"Git.Diff")).hideWhitespace);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Diff" = .{ .path = "app.js", .onlyWhitespace = true } });
    const area = (try j.shown()).top().view_model.ChangesView.diff;
    try expectEqual(.onlyWhitespace, area);
    try expectEqualStrings("Only whitespace changes found", t.DiffArea.text(area));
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
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.checkoutInWorktree", {});
    const form = try j.form(.AddWorktreeDialog);
    try expectEqualStrings("feature-x", form.fields.branch.?);
    // The name is empty and untouched: it is quiet, and the form is not valid
    // (docs/adr/index.md#0101).
    try expectEqual(.quiet, form.state(.name));
    try expectEqual(null, form.errors.name);
    try expect(!form.valid());
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .AddWorktreeDialog = .{ .name = "re" } });
    j.edit(.{ .AddWorktreeDialog = .{ .name = "" } });
    try expectEqualStrings("Required", (try j.form(.AddWorktreeDialog)).errors.name.?);
    j.edit(.{ .AddWorktreeDialog = .{ .name = "review", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    const request = (try j.request(.@"Op.AddWorktree")).request.@"Op.AddWorktree";
    try expectEqualStrings("/r/review", request.path); // the folder and the name in it
    try expectEqualStrings("feature-x", request.branch);
}

/// A journey whose shell names the person's home as `/Users/ada`.
fn atHome() !*Journey {
    return Journey.start(.{ .given = .{ .can = .full, .home = "/Users/ada", .started = journey.started } });
}

test "a clone, a new repository and a new worktree go in the default folder of the person's home" {
    // Each field starts with the folder as a whole path, as GitHub Desktop's `getDefaultDir` starts
    // its own, and the request names it so: git is handed no `~`.
    const default = "/Users/ada/Documents/GitDesk";
    {
        const j = try atHome();
        defer j.destroy();
        j.send(.@"repository.clone.open", {});
        try expectEqualStrings(default, (try j.form(.CloneRepositoryDialog)).fields.path.?);
        j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git" } });
        j.send(.@"dialog.submit", {});
        const clone = (try j.request(.@"Op.CloneRepository")).request.@"Op.CloneRepository";
        try expectEqualStrings(default ++ "/engine", clone.path);
    }
    {
        const j = try atHome();
        defer j.destroy();
        j.send(.@"repository.create.open", {});
        try expectEqualStrings(default, (try j.form(.CreateRepositoryDialog)).fields.path.?);
        j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes" } });
        j.send(.@"dialog.submit", {});
        const create = (try j.request(.@"Op.CreateRepository")).request.@"Op.CreateRepository";
        try expectEqualStrings(default ++ "/notes", create.path);
    }
    {
        const j = try atHome();
        defer j.destroy();
        j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
        j.send(.@"branch.checkoutInWorktree", {});
        try expectEqualStrings(default, (try j.form(.AddWorktreeDialog)).fields.path.?);
        j.edit(.{ .AddWorktreeDialog = .{ .name = "review" } });
        j.send(.@"dialog.submit", {});
        const worktree = (try j.request(.@"Op.AddWorktree")).request.@"Op.AddWorktree";
        try expectEqualStrings(default ++ "/review", worktree.path);
    }
}

/// The year the dialog that creates a repository opens with, in `j`.
fn yearOpened(j: *Journey) ![]const u8 {
    j.send(.@"repository.create.open", {});
    const form = try j.form(.CreateRepositoryDialog);
    try expectEqual(null, form.errors.year);
    try expectEqual(null, form.errors.license);
    return form.fields.year.?;
}

/// A journey with no repository open, whose shell started the core at `started` in a time zone
/// `utc_offset` seconds ahead of UTC.
fn startedAt(started: i64, utc_offset: i32) !*Journey {
    var given: App.Given = .every(started);
    given.utc_offset = utc_offset;
    return Journey.start(.{ .blank = true, .given = given });
}

test "a new repository's license names this year, as the shell's clock and time zone have it" {
    // GitHub Desktop's license names `new Date().getFullYear()`, the year of the person's zone
    // (docs/adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md).
    // 2026-12-31 23:30 UTC, and an hour later 2027-01-01 00:30 UTC.
    const new_year_eve: i64 = 1798759800 * std.time.ms_per_s;
    const new_year = new_year_eve + std.time.ms_per_hour;
    {
        // Before a repository is open, the year of the time the shell started the core at.
        const j = try Journey.start(.{ .blank = true });
        defer j.destroy();
        try expectEqualStrings("2026", try yearOpened(j));
    }
    {
        // A minute that passes into another year moves it on.
        const j = try Journey.start(.{});
        defer j.destroy();
        try expectEqualStrings("2026", try yearOpened(j));
        j.send(.@"dialog.cancel", {});
        try j.post(.{ .minute = .{ .milliseconds = new_year } });
        try expectEqualStrings("2027", try yearOpened(j));
    }
    // The shell's time zone moves it across New Year, ahead of UTC and behind it.
    const zones = [_]struct { i64, i32, []const u8 }{
        .{ new_year_eve, 0, "2026" },
        .{ new_year_eve, 3600, "2027" },
        .{ new_year, 0, "2027" },
        .{ new_year, -3600, "2026" },
    };
    for (zones) |zone| {
        const started, const utc_offset, const year = zone;
        const j = try startedAt(started, utc_offset);
        defer j.destroy();
        try expectEqualStrings(year, try yearOpened(j));
    }
}

test "the year a new repository's license names can be typed over" {
    const j = try atHome();
    defer j.destroy();
    try expectEqualStrings("2026", try yearOpened(j));
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .license = .mit, .year = "2019" } });
    try expect(try j.can(.@"dialog.submit"));
    j.send(.@"dialog.submit", {});
    const create = (try j.request(.@"Op.CreateRepository")).request.@"Op.CreateRepository";
    try expect(std.mem.find(u8, create.license.?, "Copyright (c) 2019 ") != null);
}

test "a folder typed from ~ is read from the person's home, and git is handed the whole path" {
    // git expands no `~` and would make a folder of that name: the core reads `~` and `~/…` from
    // the home the shell names, in each dialog that takes a path.
    {
        const j = try atHome();
        defer j.destroy();
        j.send(.@"repository.clone.open", {});
        j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "~/code" } });
        try expectEqual(null, (try j.form(.CloneRepositoryDialog)).errors.path);
        j.send(.@"dialog.submit", {});
        const clone = (try j.request(.@"Op.CloneRepository")).request.@"Op.CloneRepository";
        try expectEqualStrings("/Users/ada/code/engine", clone.path);
    }
    {
        const j = try atHome();
        defer j.destroy();
        j.send(.@"repository.create.open", {});
        j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "~" } });
        const form = try j.form(.CreateRepositoryDialog);
        try expectEqualStrings("The repository will be created at /Users/ada/notes", form.hints.path.?);
        j.send(.@"dialog.submit", {});
        const create = (try j.request(.@"Op.CreateRepository")).request.@"Op.CreateRepository";
        try expectEqualStrings("/Users/ada/notes", create.path);
    }
    {
        const j = try atHome();
        defer j.destroy();
        j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
        j.send(.@"branch.checkoutInWorktree", {});
        j.edit(.{ .AddWorktreeDialog = .{ .name = "review", .path = " ~/Documents/ " } });
        j.send(.@"dialog.submit", {});
        const worktree = (try j.request(.@"Op.AddWorktree")).request.@"Op.AddWorktree";
        try expectEqualStrings("/Users/ada/Documents/review", worktree.path);
    }
    {
        const j = try atHome();
        defer j.destroy();
        j.send(.@"repository.addLocal.open", {});
        j.edit(.{ .AddLocalRepositoryDialog = .{ .path = "~/code/engine" } });
        j.send(.@"dialog.submit", {});
        const add = (try j.request(.@"Op.AddLocalRepository")).request.@"Op.AddLocalRepository";
        try expectEqualStrings("/Users/ada/code/engine", add.path);
    }
}

test "another person's ~ and a ~ with no home known are refused, saying why" {
    const j = try atHome();
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "~bob/code" } });
    const other = "Enter the whole path: GitDesk reads ~ as your home folder alone";
    try expectEqualStrings(other, (try j.form(.CloneRepositoryDialog)).errors.path.?);
    try expect(!try j.can(.@"dialog.submit"));

    // A shell that names no home: the field starts empty and quiet, and the person types the folder.
    const none = try Journey.start(.{});
    defer none.destroy();
    none.send(.@"repository.clone.open", {});
    const empty = try none.form(.CloneRepositoryDialog);
    try expectEqualStrings("", empty.fields.path.?);
    try expectEqual(.quiet, empty.state(.path));
    none.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "~/code" } });
    const unknown = "Enter the whole path: GitDesk doesn't know your home folder";
    try expectEqualStrings(unknown, (try none.form(.CloneRepositoryDialog)).errors.path.?);
    try expect(!try none.can(.@"dialog.submit"));
}

test "a submit the form refuses shows every error, until the dialog opens again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.checkoutInWorktree", {});
    try expectEqual(.quiet, (try j.form(.AddWorktreeDialog)).state(.name));
    // The submit is not offered; one sent all the same is refused, and the name says it is required
    // (docs/adr/index.md#0126).
    j.send(.@"dialog.submit", {});
    try j.expectView(.AddWorktreeDialog);
    try expectEqual(0, j.unresolved());
    const refused = try j.form(.AddWorktreeDialog);
    try expectEqualStrings("Required", refused.errors.name.?);
    try expect(!refused.valid());
    // Opened again, the form starts over: its empty name is quiet.
    j.send(.@"dialog.cancel", {});
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.checkoutInWorktree", {});
    try expectEqual(.quiet, (try j.form(.AddWorktreeDialog)).state(.name));
}

test "Help › GitDesk Help and Report Issue open the repository and its issues on the web" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"help.open", .{ .topic = .userGuides });
    const request = try j.request(.@"Op.OpenHelp");
    try expectEqual(.userGuides, request.call.params.@"Op.OpenHelp".topic);
    // The help is the app's: its call is made in no window.
    try expectEqual(null, request.call.window);
    // The request carries the address: the shell holds no table of topics.
    try expectEqualStrings("https://github.com/brodo/GitDesk", request.request.@"Op.OpenHelp".web);
    try j.finishEmpty(.@"Op.OpenHelp");
    try j.expectStack(&.{.ChangesView});

    j.send(.@"help.open", .{ .topic = .reportIssue });
    try expectEqualStrings("https://github.com/brodo/GitDesk/issues", try helpOpened(j));
    try j.expectStack(&.{.ChangesView});

    // Under a dialog, in the settings and with no window open too.
    j.send(.@"branch.new.open", {});
    try j.expectStack(&.{ .ChangesView, .CreateBranchDialog });
    j.send(.@"help.open", .{ .topic = .userGuides });
    try expectEqualStrings("https://github.com/brodo/GitDesk", try helpOpened(j));
    try j.expectStack(&.{ .ChangesView, .CreateBranchDialog });
    j.send(.@"dialog.cancel", {});
    try j.openSettings(.{});
    j.send(.@"help.open", .{ .topic = .reportIssue });
    try expectEqualStrings("https://github.com/brodo/GitDesk/issues", try helpOpened(j));
    try j.expectStack(&.{.AppSettingsDialog});
    j.send(.@"window.close", {});
    j.send(.@"window.close", {});
    try expectEqual(0, j.windows().len);
    j.send(.@"help.open", .{ .topic = .userGuides });
    try expectEqualStrings("https://github.com/brodo/GitDesk", try helpOpened(j));
}

/// The address the last call of `help.open` asked to open, which it opens.
fn helpOpened(j: *Journey) ![]const u8 {
    const address = (try j.request(.@"Op.OpenHelp")).request.@"Op.OpenHelp".web;
    const kept = try j.arena.allocator().dupe(u8, address);
    try j.finishEmpty(.@"Op.OpenHelp");
    return kept;
}

test "a page of the help that doesn't open is the app's error, worded by the core, until its OK" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"help.open", .{ .topic = .reportIssue });
    try j.fail(.@"Op.OpenHelp", .{ .name = .@"Shell.Refused", .cause = "No browser is set." });
    // No window shows it: the window shows what it showed, with no error.
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).@"error");
    const failed = j.last.?.@"error".?;
    try expectEqual(.@"Shell.Refused", failed.name);
    try expectEqualStrings(
        "Couldn't open https://github.com/brodo/GitDesk/issues: the system didn't do it. No browser is set.",
        failed.cause,
    );
    // The alert is titled by what failed, the cause its informative text.
    const model = j.last.?.app_error_model.?;
    try expectEqualStrings("Couldn't Open the Page", model.title);
    try expectEqualStrings(failed.cause, model.text);
    j.send(.@"app.error.dismiss", {});
    try expectEqual(null, j.last.?.@"error");
    try expectEqual(null, j.last.?.app_error_model);
    // Help runs in no window: its error opens no window's dialog, which has no words for it. It is
    // one of the two operations whose error stays the app's, with a request from outside GitDesk
    // that finds no window; the save a quit runs first takes no route.
    try expectEqual(null, M.failedInto(.ErrorDialog, .@"Op.OpenHelp"));
    try expectEqual(2, @typeInfo(M.FailedInTheApp).@"enum".field_names.len);
    try expectEqual(.@"Op.OpenFromOutside", M.failedInTheApp(.@"Op.OpenFromOutside").?);
    try expectEqual(.@"Op.OpenHelp", M.failedInTheApp(.@"Op.OpenHelp").?);
}

test "Help › Show Keyboard Shortcuts opens a window of its own, whatever window is in front" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expectEqualStrings("Show Keyboard Shortcuts", M.texts.show_keyboard_shortcuts);
    j.send(.@"app.keyboardShortcuts.open", {});
    try expectEqual(2, j.windows().len);
    try j.expectStack(&.{.KeyboardShortcutsDialog});
    // Its model words the title; the keys are the shell's, and the core holds none.
    const model = (try j.shown()).top().view_model.KeyboardShortcutsDialog;
    try expectEqualStrings("Keyboard Shortcuts", model.title);
    // It offers only its close, and the app's actions, the help among them.
    try expect(try j.can(.@"dialog.cancel"));
    try expect(try j.can(.@"help.open"));
    // Opened again, it comes to the front: no second window.
    j.send(.@"app.keyboardShortcuts.open", {});
    try expectEqual(2, j.windows().len);
    j.send(.@"dialog.cancel", {});
    try expectEqual(1, j.windows().len);
    try j.expectStack(&.{.ChangesView});

    // Under a dialog, and with no window open.
    j.send(.@"branch.new.open", {});
    j.send(.@"app.keyboardShortcuts.open", {});
    try j.expectStack(&.{.KeyboardShortcutsDialog});
    j.send(.@"window.close", {});
    try j.expectStack(&.{ .ChangesView, .CreateBranchDialog });
    j.send(.@"dialog.cancel", {});
    j.send(.@"window.close", {});
    try expectEqual(0, j.windows().len);
    j.send(.@"app.keyboardShortcuts.open", {});
    try expectEqual(1, j.windows().len);
    try j.expectStack(&.{.KeyboardShortcutsDialog});
}

test "every view has a view model, and a view with a form holds its values while it is open" {
    const j = try Journey.start(.{});
    defer j.destroy();
    inline for (@typeInfo(M.View).@"enum".field_names) |name| {
        const view = @field(M.View, name);
        const params = uim.typed.blank(M.ViewParamsOf(view));
        const held = uim.typed.blank(M.ErrorHeld(view));
        _ = j.app.viewModel(j.arena.allocator(), view, journey.window_ref, params, held, &.{});
        j.app.onOpen(view, journey.window_ref, params);
        if (comptime M.formOf(view)) |form| {
            try expect(j.app.forms.get(form) != null);
            _ = j.app.validate(j.arena.allocator(), form, journey.window_ref);
        }
        j.app.onClose(view, journey.window_ref, params);
    }
}

/// A confirmation, the params it opens with, and what it says.
fn Asks(comptime view: M.View) type {
    return struct {
        params: M.ViewParamsOf(view),
        title: []const u8,
        message: []const u8,
        primary: []const u8,
        destructive: bool,
    };
}

fn asks(comptime view: M.View, params: M.ViewParamsOf(view), words: [3][]const u8, destructive: bool) Asks(view) {
    return .{
        .params = params,
        .title = words[0],
        .message = words[1],
        .primary = words[2],
        .destructive = destructive,
    };
}

test "every confirmation says what it asks, names what it acts on and whether it destroys it" {
    const tagged: []const t.CommitInfo = &.{
        .{ .sha = "b2c3d4e5f6", .summary = "Add app.js", .pushed = true, .tags = &.{ "v1.0", "v1.1" } },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    const j = try Journey.start(.{});
    defer j.destroy();
    // The diff of app.js, whose rows the gutter names: a header, then a line of context and
    // three changed lines.
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js", .hunks = &.{.{
        .header = "@@ -4,3 +4,4 @@",
        .oldStart = 4,
        .oldLines = 3,
        .newStart = 4,
        .newLines = 4,
        .lines = &.{
            .{ .kind = .context, .oldLine = 4, .newLine = 4, .text = "a" },
            .{ .kind = .removed, .oldLine = 5, .text = "b" },
            .{ .kind = .added, .newLine = 5, .text = "B" },
            .{ .kind = .added, .newLine = 6, .text = "C" },
            .{ .kind = .context, .oldLine = 6, .newLine = 7, .text = "d" },
        },
    }} } });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Status" = j.status(.{ .commits = tagged }) });
    j.notify(.{ .status = j.status(.{ .commits = tagged, .operation = .merge }) });
    const discard = "Are you sure you want to discard ";
    const lines: t.DiscardParams = .{ .path = "app.js", .from = 2, .to = 5 };
    const table = .{
        .{ .ConfirmDiscardChangesDialog, asks(.ConfirmDiscardChangesDialog, .{ .path = "app.js" }, .{
            "Discard Changes", discard ++ "all changes to app.js?", "Discard Changes",
        }, true) },
        .{ .ConfirmDiscardChangesDialog, asks(.ConfirmDiscardChangesDialog, lines, .{
            "Discard Changes",
            discard ++ "3 changed lines of app.js?",
            "Discard Changes",
        }, true) },
        .{ .ConfirmDiscardChangesDialog, asks(.ConfirmDiscardChangesDialog, .{
            .path = "app.js",
            .from = 4,
            .to = 4,
            .wholeHunk = true,
        }, .{
            "Discard Changes", discard ++ "the changes of the hunk at line 4 of app.js?", "Discard Changes",
        }, true) },
        .{ .ConfirmDiscardAllChangesDialog, asks(.ConfirmDiscardAllChangesDialog, {}, .{
            "Discard All Changes", discard ++ "all changes to 2 files in demo?", "Discard All Changes",
        }, true) },
        .{ .ConfirmDiscardStashDialog, asks(.ConfirmDiscardStashDialog, {}, .{
            "Discard Stash", discard ++ "the stash of main? Its changes are lost.", "Discard",
        }, true) },
        .{ .ConfirmOverwriteStashDialog, asks(.ConfirmOverwriteStashDialog, .{ .stashFor = .stash }, .{
            "Overwrite Stash?",
            "Are you sure you want to proceed? This will overwrite the stash of main with your current changes.",
            "Overwrite",
        }, true) },
        .{ .ConfirmCheckoutCommitDialog, asks(.ConfirmCheckoutCommitDialog, .{ .sha = "a1" }, .{
            "Check Out Commit",
            "Checking out a1 \u{201c}Initial commit\u{201d} leaves you on no branch. Commits you make there " ++
                "belong to no branch until you create one.",
            "Check Out Commit",
        }, false) },
        .{ .ConfirmForcePushDialog, asks(.ConfirmForcePushDialog, {}, .{
            "Are you sure you want to force push?",
            "A force push rewrites the history of main on the remote. Anyone who has its commits will need to " ++
                "reset their branch to match it.",
            "Force Push",
        }, true) },
        .{ .ConfirmUndoCommitDialog, asks(.ConfirmUndoCommitDialog, {}, .{
            "Undo Commit",
            "Undo the commit \u{201c}Add app.js\u{201d}? Its changes stay in your files, and its summary goes back " ++
                "into the commit message.",
            "Undo",
        }, false) },
        .{ .ConfirmRemoveWorktreeDialog, asks(.ConfirmRemoveWorktreeDialog, .{ .worktree = "/r/demo-review" }, .{
            "Remove Worktree",
            "Are you sure you want to remove the worktree at /r/demo-review? Its folder is deleted, with any " ++
                "changes in it.",
            "Remove",
        }, true) },
        .{ .ConfirmRemoveSubmoduleDialog, asks(.ConfirmRemoveSubmoduleDialog, .{
            .submodule = "libs/core",
            .repository = journey.demo ++ "/libs/core",
        }, .{
            "Remove Submodule",
            "Are you sure you want to remove the submodule libs/core? Its folder is deleted, with any changes " ++
                "in it, and the removal is left to commit.",
            "Remove",
        }, true) },
        .{ .ConfirmRemoveRemoteDialog, asks(.ConfirmRemoveRemoteDialog, .{ .remote = "origin" }, .{
            "Remove Remote",
            "Are you sure you want to remove the remote origin? Its branches are removed from this repository, " ++
                "and nothing on the remote is deleted. The branches feature-x and main, which track it, are " ++
                "left with no upstream.",
            "Remove",
        }, true) },
        // A remote no local branch tracks.
        .{ .ConfirmRemoveRemoteDialog, asks(.ConfirmRemoveRemoteDialog, .{ .remote = "fork" }, .{
            "Remove Remote",
            "Are you sure you want to remove the remote fork? Its branches are removed from this repository, " ++
                "and nothing on the remote is deleted.",
            "Remove",
        }, true) },
        .{ .ConfirmCommitFilteredChangesDialog, asks(.ConfirmCommitFilteredChangesDialog, {}, .{
            "Commit Hidden Changes",
            "Some of the 2 files this commit includes are hidden by the filter. Commit them all to main?",
            "Commit",
        }, false) },
        .{ .ConfirmResetToCommitDialog, asks(.ConfirmResetToCommitDialog, .{ .sha = "a1" }, .{
            "Reset to Commit",
            "Reset main to a1 \u{201c}Initial commit\u{201d}? The commits after it are undone, and their changes " ++
                "stay in your files.",
            "Reset",
        }, true) },
        // The reflog read names the commit; none is read here.
        .{ .ConfirmResetToEntryDialog, asks(.ConfirmResetToEntryDialog, .{ .sha = "a1" }, .{
            "Reset to Entry",
            "Reset main to a1? Your changes stay in your files, and the commits it leaves stay in the reflog. " ++
                "Where a change is in the way, nothing is reset.",
            "Reset",
        }, true) },
        .{ .ConfirmDeleteTagDialog, asks(.ConfirmDeleteTagDialog, .{ .sha = "b2c3d4e5f6" }, .{
            "Delete Tags", "Are you sure you want to delete the tags v1.0 and v1.1?", "Delete",
        }, true) },
        .{ .ConfirmRebaseForcePushDialog, asks(.ConfirmRebaseForcePushDialog, .{ .stashFor = .rebase }, .{
            "Rebase Will Require Force Push",
            "main is on the remote. Rebasing it rewrites its commits, so you will need to force push it afterwards.",
            "Begin Rebase",
        }, false) },
        .{ .ConfirmRebaseForcePushDialog, asks(.ConfirmRebaseForcePushDialog, .{ .stashFor = .reorder }, .{
            "Reorder Will Require Force Push",
            "main is on the remote. Reordering its commits rewrites them, so you will need to force push it " ++
                "afterwards.",
            "Begin Reorder",
        }, false) },
        .{ .ConfirmRebaseForcePushDialog, asks(.ConfirmRebaseForcePushDialog, .{ .stashFor = .squash }, .{
            "Squash Will Require Force Push",
            "main is on the remote. Squashing its commits rewrites them, so you will need to force push it " ++
                "afterwards.",
            "Begin Squash",
        }, false) },
        .{ .StashBeforeRebaseDialog, asks(.StashBeforeRebaseDialog, .{ .stashFor = .rebase }, .{
            "Stash Changes and Rebase",
            "Your changes are stashed on main before the rebase, and restored after it. If the rebase stops at a " ++
                "conflict, they stay stashed: restore them from the stashed changes once it is done.",
            "Stash Changes and Rebase",
        }, false) },
        .{ .StashBeforeRebaseDialog, asks(.StashBeforeRebaseDialog, .{ .stashFor = .squash }, .{
            "Stash Changes and Squash",
            "Your changes are stashed on main before the squash, and restored after it. If the squash stops at a " ++
                "conflict, they stay stashed: restore them from the stashed changes once it is done.",
            "Stash Changes and Squash",
        }, false) },
        .{ .StashBeforeRebaseDialog, asks(.StashBeforeRebaseDialog, .{ .stashFor = .pull }, .{
            "Stash Changes and Pull",
            "Your changes are stashed on main before the pull, and restored after it. If the pull stops at a " ++
                "conflict, they stay stashed: restore them from the stashed changes once it is done.",
            "Stash Changes and Pull",
        }, false) },
        .{ .AmendRequiresForcePushDialog, asks(.AmendRequiresForcePushDialog, {}, .{
            "Amend Will Require Force Push",
            "The last commit of main is on the remote already. If you amend it, you will need to force push the " ++
                "branch, which rewrites its history there.",
            "Begin Amend",
        }, false) },
        .{ .PushRejectedDialog, asks(.PushRejectedDialog, {}, .{
            "Newer Commits on Remote",
            "The remote has commits that main doesn't have. Fetch them, then push again.",
            "Fetch",
        }, false) },
        .{ .RemoveRepositoryDialog, asks(.RemoveRepositoryDialog, {}, .{
            "Remove Repository", "Are you sure you want to remove demo (/r/demo) from GitDesk?", "Remove",
        }, true) },
        .{ .RemoveMissingRepositoryDialog, asks(.RemoveMissingRepositoryDialog, .{ .repository = "/r/gone" }, .{
            "Repository Not Found",
            "gone can't be opened: its folder /r/gone is not there any more, or holds no repository. Do you want " ++
                "to remove it from GitDesk?",
            "Remove",
        }, false) },
        .{ .ConfirmAbortOperationDialog, asks(.ConfirmAbortOperationDialog, {}, .{
            "Abort Merge",
            "Aborting the merge puts the branch and its files back as they were before it. What you resolved is lost.",
            "Abort Merge",
        }, true) },
        // ssh's question of a host seen for the first time (ADR 0252).
        .{ .TrustHostDialog, asks(.TrustHostDialog, .{
            .host = "example.com",
            .keyType = "ED25519",
            .fingerprint = "SHA256:abcDEF+12/x",
        }, .{
            "Trust example.com?",
            "The authenticity of host 'example.com' can't be established. ED25519 key fingerprint is " ++
                "SHA256:abcDEF+12/x. Are you sure you want to continue connecting?",
            "Trust",
        }, false) },
    };
    inline for (table) |row| {
        const view: M.View = row[0];
        const expected = row[1];
        const held = uim.typed.blank(M.ErrorHeld(view));
        const model = j.app.viewModel(j.arena.allocator(), view, journey.window_ref, expected.params, held, &.{});
        const said = model.confirmation;
        expectEqualStrings(expected.title, said.title) catch |e| return report(view, e);
        expectEqualStrings(expected.message, said.message) catch |e| return report(view, e);
        expectEqualStrings(expected.primary, said.primary) catch |e| return report(view, e);
        expectEqual(expected.destructive, said.destructive) catch |e| return report(view, e);
    }
    // Every view whose model is a confirmation is in the table.
    inline for (@typeInfo(M.View).@"enum".field_names) |name| {
        const view = @field(M.View, name);
        if (M.ViewModelOf(view) != t.ConfirmModel) continue;
        const listed = inline for (table) |row| {
            if (row[0] == view) break true;
        } else false;
        if (!listed) std.debug.print("{t} is not in the table\n", .{view});
        try expect(listed);
    }
}

fn report(view: M.View, e: anyerror) anyerror {
    std.debug.print("  the confirmation of {t}\n", .{view});
    return e;
}

test "a confirmation reached from a menu names the file it discards, and its submit discards it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"changes.file.discard", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardChangesDialog });
    const asked = (try j.shown()).top().view_model.ConfirmDiscardChangesDialog.confirmation;
    try expectEqualStrings("Are you sure you want to discard all changes to notes.txt?", asked.message);
    try expectEqualStrings("Discard Changes", asked.primary);
    try expect(asked.destructive); // Cancel is the default
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("notes.txt", (try j.request(.@"Op.DiscardChanges")).request.@"Op.DiscardChanges".file.path);
}

test "every dialog with a form has a title and a primary button, and a label per field" {
    // The person's folder, from which a dialog names a path in it.
    const j = try Journey.start(.{ .given = .{ .can = .full, .home = "/Users/ada", .started = journey.started } });
    defer j.destroy();
    // git's questions, worded with what git asked (ADR 0252).
    const questions = .{
        .{ .SignInDialog, t.CredentialsPrompt{ .host = "example.com" }, "Sign in to example.com", "Sign In" },
        .{
            .PassphraseDialog,
            t.PassphrasePrompt{ .key = "/Users/ada/.ssh/id_ed25519" },
            "SSH Key Passphrase",
            "Unlock",
            "Enter the passphrase for the key ~/.ssh/id_ed25519.",
        },
        .{
            .GitQuestionDialog,
            t.OtherPrompt{ .text = "Verification code: \r\n" },
            "Git Asks",
            "OK",
            "Verification code:",
        },
    };
    inline for (questions) |row| {
        const view: M.View = row[0];
        const held = uim.typed.blank(M.ErrorHeld(view));
        const model = j.app.viewModel(j.arena.allocator(), view, journey.window_ref, row[1], held, &.{});
        expectEqualStrings(row[2], model.title) catch |e| return report(view, e);
        expectEqualStrings(row[3], model.primary) catch |e| return report(view, e);
        // What each asks is over its fields; nothing is under them (docs/ux/macos-conventions.md).
        if (row.len > 4) expectEqualStrings(row[4], model.message.?) catch |e| return report(view, e);
        expectEqual(null, model.explanation) catch |e| return report(view, e);
    }
    const table = .{
        .{ .CreateRepositoryDialog, "Create a New Repository", "Create Repository" },
        .{ .AddLocalRepositoryDialog, "Add Local Repository", "Add Repository" },
        .{ .CloneRepositoryDialog, "Clone a Repository", "Clone" },
        .{ .RepositorySettingsDialog, "Repository Settings", "Save" },
        .{ .CreateAliasDialog, "Create Alias", "Create Alias" },
        .{ .AddWorktreeDialog, "Add Worktree", "Create Worktree" },
        .{ .CreateBranchDialog, "Create a Branch", "Create Branch" },
        .{ .RenameBranchDialog, "Rename Branch", "Rename main" },
        .{ .CreateTagDialog, "Create a Tag", "Create Tag" },
        .{ .AddRemoteDialog, "Add Remote", "Add Remote" },
        .{ .AddSubmoduleDialog, "Add Submodule", "Add Submodule" },
        .{ .RenameRemoteDialog, "Rename Remote", "Rename" },
        .{ .EditRemoteUrlDialog, "Edit Remote URL", "Save" },
        // A Start is titled by the kind it starts, the first with blank params
        // (docs/adr/0300-branches-follow-a-workflow.md).
        .{ .GitFlowSetupDialog, "Set Up Git-Flow", "Set Up" },
        .{ .GitFlowStartDialog, "Start Feature", "Start Feature" },
        // A Finish of a branch of no kind, which no item opens.
        .{ .GitFlowFinishDialog, "Finish", "Finish" },
        // Titled by the pane shown, with no button that saves (ADR 0260).
        .{ .AppSettingsDialog, "Integrations", "" },
        // A sheet of the settings, whose changes apply at once too, closed by Done (ADR 0297).
        .{ .CustomToolsDialog, "Custom Tools", "" },
        .{ .SquashDialog, "Squash Commits", "Squash Commits" },
        .{ .EditCommitMessageDialog, "Edit Commit Message", "Save Message" },
    };
    inline for (table) |row| {
        const view: M.View = row[0];
        const blank = uim.typed.blank(M.ViewParamsOf(view));
        const held = uim.typed.blank(M.ErrorHeld(view));
        const model = j.app.viewModel(j.arena.allocator(), view, journey.window_ref, blank, held, &.{});
        expectEqualStrings(row[1], model.title) catch |e| return report(view, e);
        expectEqualStrings(row[2], model.primary) catch |e| return report(view, e);
    }
    inline for (@typeInfo(M.View).@"enum".field_names) |name| {
        const view = @field(M.View, name);
        if (M.ViewModelOf(view) != t.FormDialogModel) continue;
        const listed = inline for (table ++ questions) |row| {
            if (row[0] == view) break true;
        } else false;
        if (!listed) std.debug.print("{t} is not in the table\n", .{view});
        try expect(listed);
    }
    // The form of every dialog labels each of its fields, and forms of one fields type alike.
    inline for (M.definition.views) |v| if (v.kind == .dialog) if (v.form) |name| {
        const form = @field(M.Form, @tagName(name));
        inline for (@typeInfo(M.FieldOf(form)).@"enum".field_names) |field| {
            if (M.labelOf(form, @field(M.FieldOf(form), field)) == null)
                std.debug.print("{t}.{s} has no label\n", .{ form, field });
            try expect(M.labelOf(form, @field(M.FieldOf(form), field)) != null);
        }
    };
    try expectEqualStrings("Initialize this repository with a README", M.labelOf(.CreateRepositoryDialog, .readme).?);
    try expectEqualStrings("Branch Name", M.labelOf(.AddWorktreeDialog, .branch).?);
    try expectEqualStrings("Base branch", M.labelOf(.RebaseDialog, .branch).?);
    try expectEqualStrings("Target branch", M.labelOf(.CherryPickDialog, .branch).?);
    try expectEqualStrings("Name", M.labelOf(.RenameBranchDialog, .name).?);
}

test "a dialog with a form says what its fields can't: where a branch starts, what a rename leaves" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.new.open", {});
    var model = (try j.shown()).top().view_model.CreateBranchDialog;
    const based = "Your new branch will be based on your currently checked out branch (main), and stacked on it.";
    try expectEqualStrings(based, model.explanation.?);
    j.send(.@"dialog.cancel", {});

    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.createBranch", {});
    model = (try j.shown()).top().view_model.CreateBranchDialog;
    const from_commit = "Your new branch will be based on the commit a1 \u{201c}Initial commit\u{201d}.";
    try expectEqualStrings(from_commit, model.explanation.?);
    j.send(.@"dialog.cancel", {});

    j.notify(.{ .status = j.status(.{ .branch = "feature-x" }) });
    j.send(.@"branch.rename.open", {});
    model = (try j.shown()).top().view_model.RenameBranchDialog;
    try expectEqualStrings("Rename feature-x", model.primary);
    const kept = "feature-x is on the remote. Renaming it here doesn't rename the branch on the remote.";
    try expectEqualStrings(kept, model.explanation.?);
    j.send(.@"dialog.cancel", {});

    j.send(.@"repository.settings.open", {});
    try j.loadRepositorySettings(.{});
    try expectEqual(null, (try j.shown()).top().view_model.RepositorySettingsDialog.explanation); // it has a remote
}

test "About shows the release notes and the third-party notices the app ships, each over it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"app.about.open", {});
    j.send(.@"about.releaseNotes.open", {});
    try j.expectStack(&.{ .AboutDialog, .ReleaseNotesDialog });
    const notes = (try j.shown()).top().view_model.ReleaseNotesDialog;
    try expectEqualStrings("Release Notes", notes.title);
    // The entry of the version build.zig.zon states, which every version of the app has.
    try expect(std.mem.indexOf(u8, notes.text, "\n## " ++ app_texts.about_version["Version ".len..] ++ "\n") != null);
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.AboutDialog});

    j.send(.@"about.notices.open", {});
    try j.expectStack(&.{ .AboutDialog, .ThirdPartyNoticesDialog });
    const notices = (try j.shown()).top().view_model.ThirdPartyNoticesDialog;
    try expectEqualStrings("Third-Party Notices", notices.title);
    // The file at the repository's root, which names the file watcher the core links.
    try expect(std.mem.startsWith(u8, notices.text, "# Third-party notices\n"));
    try expect(std.mem.indexOf(u8, notices.text, "nightwatch") != null);
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.AboutDialog});
}

test "the about dialog says the core's version, and the controls that open dialogs have words" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"app.about.open", {});
    try j.expectStack(&.{.AboutDialog});
    // It closes, and checks for no updates (docs/adr/0254-gitdesk-checks-for-no-updates.md).
    try expect(try j.can(.@"dialog.cancel"));
    try expectEqualStrings("About GitDesk", M.texts.about_title);
    // The package's, as build.zig.zon states it: the core reads nothing of its process.
    try expectEqualStrings("Version 0.1.0", app_texts.about_version);
    const about = (try j.shown()).top().view_model.AboutDialog;
    try expectEqualStrings("GitDesk", about.name);
    try expectEqualStrings("Version 0.1.0", about.version);
    try expect(try j.can(.@"about.releaseNotes.open"));
    try expect(try j.can(.@"about.notices.open"));
    j.send(.@"dialog.cancel", {});
    // The tabs, and the controls of the changes view and the menus that open a dialog.
    try expectEqualStrings("Changes", M.texts.changes);
    try expectEqualStrings("History", M.texts.history);
    try expectEqualStrings("Undo", M.texts.undo);
    try expectEqualStrings("New Branch\u{2026}", M.texts.new_branch_ellipsis);
    try expectEqualStrings("Discard All Changes\u{2026}", M.texts.discard_all_changes_ellipsis);
    try expectEqualStrings("Open in Terminal", M.texts.open_in_terminal);
    try expectEqualStrings("Edit Your Global Git Config File\u{2026}", M.texts.edit_git_config);
    j.send(.@"changes.discardAll", {});
    const asked = (try j.shown()).top().view_model.ConfirmDiscardAllChangesDialog.confirmation;
    try expectEqualStrings("Discard All Changes", asked.title);
}

/// A session whose shell can do `can` and nothing else of what a shell may lack.
fn startCan(can: []const t.ShellCan) !*Journey {
    return Journey.start(.{ .given = .{ .can = .initMany(can), .started = journey.started } });
}

test "the settings have the same panes whatever the shell can do, and none asks to notify" {
    // GitDesk shows no notification, so it asks for no permission to (ADR 0257).
    const every = comptime std.enums.values(t.ShellCan);
    for ([_][]const t.ShellCan{ &.{}, every }) |can| {
        const j = try startCan(can);
        defer j.destroy();
        try j.openSettings(.{});
        try j.expectStack(&.{.AppSettingsDialog});
        const panes = (try j.shown()).top().view_model.AppSettingsDialog.panes.?;
        const all: []const t.SettingsPane = &.{ .integrations, .git, .prompts, .templates, .repositories };
        try std.testing.expectEqualSlices(t.SettingsPane, all, panes);
    }
}

test "a folder is opened with a program the user chooses while the shell has a chooser" {
    for ([_]bool{ false, true }) |can| {
        const j = try startCan(if (can) &.{.chooseProgram} else &.{});
        defer j.destroy();
        try expectEqual(can, try j.can(.@"repository.openWith"));
        try expectEqual(null, try j.withheld(.@"repository.openWith"));
    }
}

test "a chooser of a program the person cancels opens nothing, and the view stays with no error" {
    const j = try startCan(&.{.chooseProgram});
    defer j.destroy();
    j.send(.@"repository.openWith", {});
    try expectOpens(.chooser, journey.demo, (try j.request(.@"Op.OpenExternal")).request.@"Op.OpenExternal");
    // The shell resolves the effect with nothing chosen, as with a program chosen: no status is read.
    try j.finishEmpty(.@"Op.OpenExternal");
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
    try j.expectStack(&.{.ChangesView});
    try expectEqual(true, try j.can(.@"repository.openWith"));
}

test "git's global config is opened from the files git keeps it in, in git's order" {
    const homes = [_]?[]const u8{ null, "/Users/ada/cfg" };
    const xdg = [_][]const u8{ "/Users/ada/.config/git/config", "/Users/ada/cfg/git/config" };
    for (homes, xdg) |config_home, second| {
        var given: App.Given = .every(journey.started);
        given.home = "/Users/ada";
        given.config_home = config_home;
        const j = try Journey.start(.{ .given = given });
        defer j.destroy();
        try j.openSettings(.{});
        j.send(.@"git.config.edit", {});
        const paths = (try opened(j)).gitConfig.paths;
        try expectEqual(2, paths.len);
        try expectEqualStrings("/Users/ada/.gitconfig", paths[0]);
        try expectEqualStrings(second, paths[1]);
        try j.expectStack(&.{.AppSettingsDialog});
    }
}

/// The request of the last action, which opens something outside GitDesk.
fn opened(j: *Journey) !t.OpenRequest {
    const request = (try j.request(.@"Op.OpenExternal")).request.@"Op.OpenExternal";
    const kept = uim.typed.clone(j.arena.allocator(), request);
    try j.finishEmpty(.@"Op.OpenExternal");
    return kept;
}

/// Expects `request` to open `path` with `target`, and an editor or a terminal with the default.
fn expectOpens(target: t.ExternalTarget, path: []const u8, request: t.OpenRequest) !void {
    try expectEqual(target, std.meta.activeTag(request));
    const opens = switch (request) {
        .web, .gitConfig => return error.TestExpectedPath,
        .editor, .terminal => |in| in: {
            try expectEqual(null, in.program);
            break :in in.path;
        },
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

    try j.openSettings(.{});
    j.send(.@"git.config.edit", {});
    // With no home for git, the case names no file of its config.
    const config = (try opened(j)).gitConfig;
    try expectEqual(0, config.paths.len);
    try expectEqual(null, config.program);
    try j.expectStack(&.{.AppSettingsDialog});
}

/// The title of the error dialog after a program, a file or a folder couldn't be opened or shown.
const open_failed = "Couldn't Open It";

/// Expects the error dialog titled `title` to show `name`, with `cause` the app core worded, and
/// closes it.
fn expectFailure(j: *Journey, title: []const u8, name: M.Error, cause: []const u8) !void {
    const shown = (try j.shown()).@"error".?;
    try expectEqual(name, shown.name);
    try expectEqualStrings(cause, shown.cause);
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    try expectEqualStrings(title, (try j.modelOf(.ErrorDialog)).title);
    try expectEqualStrings(cause, (try j.modelOf(.ErrorDialog)).message);
    try expectEqual(0, j.unresolved()); // the platform's effects are the whole call: no status is read
    // No command of git failed: a terminal helps nothing.
    try expect(!try j.can(.@"error.openInTerminal"));
    j.send(.@"dialog.submit", {});
}

test "the error dialog offers a terminal for a failure of git in the working tree, and for no other" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.merge.open", {});
    j.edit(.{ .MergeDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    try j.failWith(.@"Op.Merge", .{ .name = .@"Git.Failed", .cause = "fatal: refusing to merge" }, j.status(.{}));
    try j.expectView(.ErrorDialog);
    try expect(try j.can(.@"error.openInTerminal"));
    j.send(.@"error.openInTerminal", {});
    // While the terminal opens, the dialog says what failed and why from the error it holds,
    // which the action cleared from the window.
    try j.expectStack(&.{ .ChangesView, .MergeDialog, .ErrorDialog });
    try expectEqual(null, (try j.shown()).@"error");
    const dialog = try j.modelOf(.ErrorDialog);
    try expectEqualStrings("Couldn't Merge", dialog.title);
    try expectEqualStrings("fatal: refusing to merge", dialog.message);
    try expectOpens(.terminal, journey.demo, try opened(j));
    try j.expectStack(&.{ .ChangesView, .MergeDialog });
    j.send(.@"dialog.cancel", {});

    // A file the platform couldn't show: no command of git failed.
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.reveal", {});
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Path.Missing" });
    try j.expectView(.ErrorDialog);
    try expect(!try j.can(.@"error.openInTerminal"));
}

test "a shell fails an effect of the platform with an error, and the core words it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.reveal", {});
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Path.Missing" });
    // The dialog's title says what failed.
    const not_there = "Couldn't show /r/demo/notes.txt: it is not there any more.";
    try expectFailure(j, open_failed, .@"Path.Missing", not_there);

    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.openDefault", {});
    // What the platform said follows, as the platform words it.
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Shell.Refused", .cause = "The application can't be opened." });
    try expectFailure(
        j,
        open_failed,
        .@"Shell.Refused",
        "Couldn't open /r/demo/notes.txt: the system didn't do it. The application can't be opened.",
    );

    // A shell that named the chooser and fails it.
    j.send(.@"repository.openWith", {});
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Shell.Unsupported" });
    const unsupported = "Couldn't open /r/demo with another program: this version of GitDesk can't do it.";
    try expectFailure(j, open_failed, .@"Shell.Unsupported", unsupported);

    j.send(.@"repository.copyPath", {});
    try j.fail(.@"Op.CopyToClipboard", .{ .name = .@"Shell.Refused" });
    const refused = "Couldn't copy to the clipboard: the system didn't do it.";
    try expectFailure(j, "Couldn't Copy", .@"Shell.Refused", refused);

    j.send(.@"repository.copyName", {});
    try j.fail(.@"Op.CopyToClipboard", .{ .name = .@"Shell.Unsupported", .cause = "No pasteboard." });
    const no_pasteboard = "Couldn't copy to the clipboard: this version of GitDesk can't do it. No pasteboard.";
    try expectFailure(j, "Couldn't Copy", .@"Shell.Unsupported", no_pasteboard);

    j.send(.@"repository.openInEditor", {});
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Path.Missing", .cause = "The folder doesn't exist." });
    try expectFailure(
        j,
        open_failed,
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
        j.status(.{ .operation = .merge, .conflicts = journey.app_js_conflicted }),
    );
    const shown = (try j.shown()).@"error".?;
    try expectEqual(.@"Shell.Unsupported", shown.name);
    try expectEqualStrings("Couldn't do this: this version of GitDesk can't do it.", shown.cause);
    try j.expectStack(&.{ .ChangesView, .MergeDialog, .ErrorDialog });
    // A failed step titles the dialog by its operation.
    try expectEqualStrings("Couldn't Merge", (try j.modelOf(.ErrorDialog)).title);
}

/// What the repository settings of `demo` start with in the journeys below.
const read: t.RepositorySettings = .{
    .remoteUrl = "https://example.com/ada/demo.git",
    .ignored = "*.log\n",
    .identity = .{ .name = "Ada at work", .email = "ada@work.example.com" },
};

test "the repository settings start with what the repository has, and save what changed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.settings.open", {});
    try expectEqual(.@"Op.LoadRepositorySettings", (try j.shown()).blocking().?.op);
    try expectEqualStrings("Reading the repository settings\u{2026}", (try j.busy()).?);
    try j.loadRepositorySettings(read);
    var form = try j.form(.RepositorySettingsDialog);
    try expectEqualStrings(read.remoteUrl.?, form.fields.remoteUrl.?);
    try expectEqualStrings("*.log\n", form.fields.ignored.?);
    try expectEqual(.local, form.fields.gitConfig.?);
    try expectEqualStrings("Ada at work", form.fields.name.?);
    try expectEqualStrings("Use a local Git config", t.GitConfigScope.text(.local));
    // The name and the email are the repository's own, and can be edited, while a local config is
    // picked (docs/adr/index.md#0143).
    try expectEqual(true, (try j.shown()).top().view_model.RepositorySettingsDialog.identityEditable);
    j.edit(.{ .RepositorySettingsDialog = .{ .gitConfig = .global } });
    try expectEqual(false, (try j.shown()).top().view_model.RepositorySettingsDialog.identityEditable);
    j.edit(.{ .RepositorySettingsDialog = .{ .gitConfig = .local } });
    // Nothing changed: no command, and the status.
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.SigningKeys", .@"Git.RepositorySettings", .@"Git.Status" });

    // The URL, the ignored files and the identity of git's global config.
    j.send(.@"repository.settings.open", {});
    try j.loadRepositorySettings(read);
    j.edit(.{ .RepositorySettingsDialog = .{
        .remoteUrl = " https://example.com/ada/other.git ",
        .ignored = "*.log\nbuild/\n",
        .gitConfig = .global,
    } });
    j.send(.@"dialog.submit", {});
    const saved = (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings";
    try expectEqualStrings("https://example.com/ada/other.git", saved.remoteUrl.?);
    try expect(!saved.removeRemote);
    try expectEqual(null, saved.publish);
    const url = (try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetRemote")).remoteUrl.?;
    try expectEqualStrings("https://example.com/ada/other.git", url);
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.SetRemote" = {} });
    const ignore = try j.step(.@"Op.SaveRepositorySettings", .@"File.Write");
    try expectEqualStrings(".gitignore", ignore.path);
    try expectEqualStrings("*.log\nbuild/\n", ignore.text);
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"File.Write" = {} });
    try expectEqual(null, (try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetLocalConfig")).identity); // unset
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{}));
    try j.expectStack(&.{.ChangesView});

    // A URL that is emptied removes the remote, and the dialog says so; a local identity is checked.
    j.send(.@"repository.settings.open", {});
    try j.loadRepositorySettings(.{ .remoteUrl = read.remoteUrl });
    form = try j.form(.RepositorySettingsDialog);
    try expectEqual(.global, form.fields.gitConfig.?);
    try expectEqualStrings("Ada", form.fields.name.?); // git's global identity, for a start
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "", .gitConfig = .local, .email = "ada" } });
    form = try j.form(.RepositorySettingsDialog);
    try expectEqualStrings("Saving removes the remote origin", form.hints.remoteUrl.?);
    try expectEqualStrings("Not an email address", form.errors.email.?);
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .RepositorySettingsDialog = .{ .email = "ada@work.example.com" } });
    j.send(.@"dialog.submit", {});
    const removed = (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings";
    try expect(removed.removeRemote and removed.remoteUrl == null and removed.ignored == null);
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.RemoveRemote" = {} });
    const local = (try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetLocalConfig")).identity.?;
    try expectEqualStrings("Ada", local.name);
    try expectEqualStrings("ada@work.example.com", local.email);
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{ .remote = false, .published = &.{} }));
    try expectEqual(.noRemote, j.state().repo.remoteStatus);
}

test "a report of the save of the diff settings that comes once the call went on is refused as stale" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    const loaded: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = loaded }, j.status(.{}));
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.hideWhitespace.toggle", {});
    const id = try j.idOf(.@"Op.SaveDiffSettings");
    _ = try j.step(.@"Op.SaveDiffSettings", .@"State.ShowDiffs");
    const saving = j.stepOf(id);
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"State.ShowDiffs" = {} });
    // The save reads the status after it, white space hidden; a second report of the save comes
    // late, as an executor's may, and changes nothing.
    _ = try j.step(.@"Op.SaveDiffSettings", .@"Git.Status");
    j.resolveAt(id, saving, .{ .result = .{ .@"State.ShowDiffs" = {} } });
    try j.expectRejected(.stale);
    j.resolveAt(id, saving, .{ .failure = .{ .name = .@"Git.Failed", .cause = "late" } });
    try j.expectRejected(.stale);
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Diff" = loaded });
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(0, j.unresolved());
    try expect(j.app.shared.hide_whitespace);
}

test "the diff settings and an alias are saved beside a fetch in the background, and a layout reads nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    const loaded: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = loaded }, j.status(.{}));
    // A fetch writes the repository's refs; the save writes the app's saved state alone.
    try j.startTask(.AutoFetch);
    _ = try j.step(.@"Op.Fetch", .@"Git.Fetch");
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.layout.set", .{ .layout = .split });
    _ = try j.step(.@"Op.SaveDiffSettings", .@"State.ShowDiffs");
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"State.ShowDiffs" = {} });
    try expectEqual(.split, j.app.shared.layout);
    try j.expectRunning(&.{.@"Op.Fetch"});
    try j.expectStack(&.{ .ChangesView, .DiffSettingsPopover });
    j.send(.dismiss, {});

    // So is an alias.
    j.send(.@"repository.alias.edit", {});
    j.edit(.{ .CreateAliasDialog = .{ .alias = "Demo app" } });
    j.send(.@"dialog.submit", {});
    _ = try j.step(.@"Op.SetRepositoryAlias", .@"State.Rename");
    try j.answer(.@"Op.SetRepositoryAlias", .{ .@"State.Rename" = {} });
    try j.answer(.@"Op.SetRepositoryAlias", .{ .@"Git.Status" = j.status(.{}) });
    try j.expectStack(&.{.ChangesView});
    try j.expectRunning(&.{.@"Op.Fetch"});
}

test "a report of the removal of the remote that comes once the save went on is refused as stale" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.settings.open", {});
    try j.loadRepositorySettings(read);
    // The URL emptied removes the remote, and a name of its own writes the local identity after.
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "", .name = "Ada" } });
    j.send(.@"dialog.submit", {});
    const id = try j.idOf(.@"Op.SaveRepositorySettings");
    _ = try j.step(.@"Op.SaveRepositorySettings", .@"Git.RemoveRemote");
    const removing = j.stepOf(id);
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.RemoveRemote" = {} });
    // The save writes the local identity after it; a second report of the removal comes late, as
    // a shell's may, and changes nothing.
    _ = try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetLocalConfig");
    j.resolveAt(id, removing, .{ .result = .{ .@"Git.RemoveRemote" = {} } });
    try j.expectRejected(.stale);
    j.resolveAt(id, removing, .{ .failure = .{ .name = .@"Git.Failed", .cause = "late" } });
    try j.expectRejected(.stale);
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{ .remote = false, .published = &.{} }));
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(0, j.unresolved());
    try expectEqual(.noRemote, j.state().repo.remoteStatus);
}

test "a report of the remote's URL set that comes once the save went on is refused as stale" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.settings.open", {});
    try j.loadRepositorySettings(read);
    // Another URL sets the remote, and a name of its own writes the local identity after.
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "https://example.com/ada/other.git", .name = "Ada" } });
    j.send(.@"dialog.submit", {});
    const id = try j.idOf(.@"Op.SaveRepositorySettings");
    _ = try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetRemote");
    const setting = j.stepOf(id);
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.SetRemote" = {} });
    // A second report of the URL set comes late, as a shell's may, and changes nothing.
    _ = try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetLocalConfig");
    j.resolveAt(id, setting, .{ .result = .{ .@"Git.SetRemote" = {} } });
    try j.expectRejected(.stale);
    j.resolveAt(id, setting, .{ .failure = .{ .name = .@"Git.Failed", .cause = "late" } });
    try j.expectRejected(.stale);
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{}));
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(0, j.unresolved());
}

test "the app settings hold the prompts and the branch switch, each saved with the core's state as it changes" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .undoCommit = false } } });
    defer j.destroy();
    try j.openSettings(.{});
    var form = try j.form(.AppSettingsDialog);
    try expect(!form.fields.undoCommit.? and form.fields.forcePushing.?);
    try expectEqual(.ask, form.fields.branchSwitchBehavior.?);
    try expectEqualStrings("Force pushing", M.labelOf(.AppSettingsDialog, .forcePushing).?);
    try expectEqualStrings("Always bring my changes to my new branch", t.BranchSwitchBehavior.text(.bring));
    // A checkbox writes the settings, and nothing of git's config.
    applySetting(j, .{ .undoCommit = true }, .undoCommit);
    const saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expect(saved.settings.?.prompts.undoCommit and saved.settings.?.prompts.forcePushing);
    try expectEqual(null, saved.name);
    try j.answer(.@"Op.SaveSettings", .{ .@"State.Settings" = {} });
    try j.expectSteps(&.{ .@"Git.SigningKeys", .@"Git.CompareTools", .@"External.Programs", .@"State.Settings" });
    try expect(j.state().settings.prompts.undoCommit);
    // So does a radio button.
    applySetting(j, .{ .branchSwitchBehavior = .bring }, .branchSwitchBehavior);
    const written = try j.step(.@"Op.SaveSettings", .@"State.Settings");
    try expectEqual(.bring, written.branchSwitchBehavior);
    try j.answer(.@"Op.SaveSettings", .{ .@"State.Settings" = {} });
    applySetting(j, .{ .forcePushing = false }, .forcePushing);
    try j.finishEmpty(.@"Op.SaveSettings");
    try j.expectStack(&.{.AppSettingsDialog});
    try expectEqual(.bring, j.state().settings.branchSwitchBehavior);
    try expect(!j.state().settings.prompts.forcePushing and j.state().settings.prompts.undoCommit);
    j.send(.@"window.close", {});
    try j.openSettings(.{});
    form = try j.form(.AppSettingsDialog);
    try expect(!form.fields.forcePushing.?);
}

const write: t.Program = .{ .id = "org.example.Write", .name = "Write" };
const code: t.Program = .{ .id = "org.example.Code", .name = "Code" };
const shell: t.Program = .{ .id = "org.example.Shell", .name = "Shell" };
const installed: t.Programs = .{ .editors = &.{ write, code }, .terminals = &.{shell} };

/// The names of `items`, with the mark of each that has one after a slash, and a star on the one
/// chosen.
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

test "the settings list the editors and the terminals the shell finds, and open with the ones chosen" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // The programs are read before the dialog opens
    // (docs/adr/index.md#0207).
    j.send(.@"app.settings.open", {});
    // They open in a window of their own, which shows no view while they are read
    // (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
    try expect(j.ev == .waiting);
    try expectEqual(2, j.windows().len);
    const reading = j.last.?.blocking(j.window.?).?;
    try expectEqual(.@"Op.ListPrograms", reading.op);
    try expectEqualStrings("Opening the settings\u{2026}", reading.doing);
    try j.listPrograms(.{}, .{}, installed);
    try j.expectStack(&.{.AppSettingsDialog});
    var model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings("Default*, Write, Code", try itemNames(j, model.editors.?));
    try expectEqualStrings("Default*, Shell", try itemNames(j, model.terminals.?));
    try expectEqual(.default, (try j.form(.AppSettingsDialog)).fields.editor.?);
    try expectEqualStrings("External editor", M.labelOf(.AppSettingsDialog, .editor).?);
    try expectEqualStrings("Terminal", M.labelOf(.AppSettingsDialog, .terminal).?);
    try expectEqualStrings("Integrations", t.SettingsPane.integrations.text());
    // A pop-up button applies its choice at once.
    applySetting(j, .{ .editor = .{ .program = code.id } }, .editor);
    model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings("Default, Write, Code*", try itemNames(j, model.editors.?));
    var saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expectEqualStrings("Code", saved.settings.?.editor.?.name);
    try j.finishEmpty(.@"Op.SaveSettings");
    applySetting(j, .{ .terminal = .{ .program = shell.id } }, .terminal);
    saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expectEqualStrings(shell.id, saved.settings.?.terminal.?.id);
    try expectEqualStrings(code.id, saved.settings.?.editor.?.id);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings(code.id, j.state().settings.editor.?.id);
    j.send(.@"window.close", {});

    // An open request carries the program the settings name.
    j.send(.@"repository.openInEditor", {});
    var request = (try j.request(.@"Op.OpenExternal")).request.@"Op.OpenExternal";
    try expectEqualStrings(journey.demo, request.editor.path);
    try expectEqualStrings(code.id, request.editor.program.?);
    try j.finishEmpty(.@"Op.OpenExternal");
    j.send(.@"repository.openInTerminal", {});
    request = (try j.request(.@"Op.OpenExternal")).request.@"Op.OpenExternal";
    try expectEqualStrings(shell.id, request.terminal.program.?);
    try j.finishEmpty(.@"Op.OpenExternal");

    // A program that is gone fails the request, worded with its name and what to do.
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"file.openInEditor", {});
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Program.Missing" });
    try expectFailure(
        j,
        open_failed,
        .@"Program.Missing",
        "Couldn't open /r/demo/notes.txt in Code: Code is not there any more. " ++
            "Choose another editor in the settings.",
    );

    // Opened again without it, the settings list it by its name, marked, and keep it chosen.
    try j.openSettings(.{ .editors = &.{write}, .terminals = &.{shell} });
    model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings("Default, Write, Code/Not found*", try itemNames(j, model.editors.?));
    j.send(.@"git.config.edit", {});
    const config = (try j.request(.@"Op.OpenExternal")).request.@"Op.OpenExternal".gitConfig;
    try expectEqualStrings(code.id, config.program.?);
    try j.fail(.@"Op.OpenExternal", .{ .name = .@"Program.Missing" });
    const shown = (try j.shown()).@"error".?;
    try expectEqualStrings(
        "Couldn't open git's config file in Code: Code is not there any more. Choose another editor in the settings.",
        shown.cause,
    );
    try j.expectStack(&.{ .AppSettingsDialog, .ErrorDialog });
    j.send(.@"dialog.submit", {});
    // A program neither found nor named is no choice, and writes nothing.
    applySetting(j, .{ .terminal = .{ .program = "org.example.Other" } }, .terminal);
    try expectEqualStrings("GitDesk didn't find this program", (try j.form(.AppSettingsDialog)).errors.terminal.?);
    try expect(!j.holds(.@"Op.SaveSettings"));
    j.edit(.{ .AppSettingsDialog = .{ .terminal = .{ .program = shell.id } } });
    applySetting(j, .{ .editor = .default }, .editor);
    const back = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expectEqual(null, back.settings.?.editor);
    try j.finishEmpty(.@"Op.SaveSettings");
    j.send(.@"window.close", {});
    j.send(.@"repository.openInEditor", {});
    try expectOpens(.editor, journey.demo, try opened(j));
}

test "a read of the programs that fails opens the settings all the same, with none found" {
    const j = try Journey.start(.{ .settings = .{ .editor = code } });
    defer j.destroy();
    // A list read before is not taken for this one.
    try j.openSettings(installed);
    j.send(.@"window.close", {});
    j.send(.@"app.settings.open", {});
    // The keys and the tools that fail are left out, and the programs are read all the same.
    try j.fail(.@"Op.ListPrograms", .{ .name = .@"Git.Failed", .cause = "No keys." });
    try j.fail(.@"Op.ListPrograms", .{ .name = .@"Git.Failed", .cause = "No tools." });
    try j.fail(.@"Op.ListPrograms", .{ .name = .@"Shell.Refused", .cause = "No list." });
    try j.expectStack(&.{.AppSettingsDialog});
    try expectEqual(null, (try j.shown()).@"error");
    const model = (try j.shown()).top().view_model.AppSettingsDialog;
    // Nothing says the editor the settings name is gone: it is listed with no mark, and chosen.
    try expectEqualStrings("Default, Code*", try itemNames(j, model.editors.?));
    try expectEqualStrings("Default*", try itemNames(j, model.terminals.?));
    // Another setting saved keeps it.
    applySetting(j, .{ .undoCommit = false }, .undoCommit);
    const saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expectEqualStrings(code.id, saved.settings.?.editor.?.id);
    try expectEqualStrings("Code", saved.settings.?.editor.?.name);
    try j.finishEmpty(.@"Op.SaveSettings");
}

test "a shell that lists no program offers the default, and the program the settings name" {
    const j = try Journey.start(.{ .settings = .{ .terminal = shell } });
    defer j.destroy();
    try j.openSettings(.{});
    const model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings("Default*", try itemNames(j, model.editors.?));
    try expectEqualStrings("Default, Shell/Not found*", try itemNames(j, model.terminals.?));
    // Picked again unchanged, it writes nothing; another setting saved keeps it.
    applySetting(j, .{ .terminal = .{ .program = shell.id } }, .terminal);
    try expect(!j.holds(.@"Op.SaveSettings"));
    applySetting(j, .{ .undoCommit = false }, .undoCommit);
    const saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expectEqualStrings("Shell", saved.settings.?.terminal.?.name);
    try expectEqual(null, saved.settings.?.editor);
    try j.finishEmpty(.@"Op.SaveSettings");
}

const filemerge: t.Program = .{ .id = "filemerge", .name = "FileMerge" };
const vscode: t.Program = .{ .id = "vscode", .name = "Visual Studio Code" };
const tools: t.CompareTools = .{ .diffTools = &.{ filemerge, vscode }, .mergeTools = &.{ filemerge, vscode } };

test "the settings list the diff and merge tools installed, none chosen at first" {
    const j = try Journey.start(.{ .settings = .{ .mergeTool = .{ .id = "kaleidoscope", .name = "Kaleidoscope" } } });
    defer j.destroy();
    try j.openSettingsWith(tools, .{});
    const model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings("None*, FileMerge, Visual Studio Code", try itemNames(j, model.diffTools.?));
    // A tool the settings name that is gone is listed, marked, and chosen, as a program is.
    try expectEqualStrings(
        "None, FileMerge, Visual Studio Code, Kaleidoscope/Not found*",
        try itemNames(j, model.mergeTools.?),
    );
    try expectEqualStrings("Diff tool", M.labelOf(.AppSettingsDialog, .diffTool).?);
    try expectEqualStrings("Merge tool", M.labelOf(.AppSettingsDialog, .mergeTool).?);
    // Chosen, it is saved with its name; None saves none.
    applySetting(j, .{ .diffTool = .{ .program = vscode.id } }, .diffTool);
    var saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expectEqualStrings("Visual Studio Code", saved.settings.?.diffTool.?.name);
    try expectEqualStrings("Kaleidoscope", saved.settings.?.mergeTool.?.name);
    try j.finishEmpty(.@"Op.SaveSettings");
    applySetting(j, .{ .mergeTool = .default }, .mergeTool);
    saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings";
    try expectEqual(null, saved.settings.?.mergeTool);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("vscode", j.state().settings.diffTool.?.id);
    try expectEqual(null, j.state().settings.mergeTool);
    // A tool nobody found is refused.
    j.edit(.{ .AppSettingsDialog = .{ .diffTool = .{ .program = "ghost" } } });
    try expect((try j.form(.AppSettingsDialog)).errors.diffTool != null);
}

test "with no diff tool chosen, no file offers one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    try expect(!try j.can(.@"file.openInDiffTool"));
}

test "Open in Diff Tool compares a changed file, and a file of the commits selected, in the tool chosen" {
    const j = try Journey.start(.{ .settings = .{ .diffTool = vscode } });
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    try expect(try j.can(.@"file.openInDiffTool"));
    j.send(.@"file.openInDiffTool", {});
    var call = (try j.request(.@"Op.OpenInDiffTool")).request.@"Op.OpenInDiffTool";
    try expectEqualStrings("vscode", call.tool.known);
    try expectEqualStrings("notes.txt", call.of.working.path);
    try j.answer(.@"Op.OpenInDiffTool", .{ .@"Git.DiffTool" = {} });
    try j.expectStack(&.{.ChangesView});

    // File in the menu bar: the file selected.
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js" } }, j.status(.{}));
    j.send(.@"file.openInDiffTool", {});
    call = (try j.request(.@"Op.OpenInDiffTool")).request.@"Op.OpenInDiffTool";
    try expectEqualStrings("app.js", call.of.working.path);
    // The tool that can't start says why.
    try j.fail(.@"Op.OpenInDiffTool", .{ .name = .@"Git.Failed", .cause = "app.js has no change to compare" });
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    try expectEqualStrings("Couldn't Open the Diff Tool", (try j.shown()).top().view_model.ErrorDialog.title);
    j.send(.@"dialog.cancel", {});

    // In the history, the file of the commits selected, from before the oldest to the newest.
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, j.status(.{}));
    j.send(.@"commitFile.contextMenu", .{ .path = "app.js" });
    try j.expectStack(&.{ .HistoryView, .CommittedFileContextMenu });
    j.send(.@"file.openInDiffTool", {});
    call = (try j.request(.@"Op.OpenInDiffTool")).request.@"Op.OpenInDiffTool";
    try expectEqualStrings("app.js", call.of.commit.path);
    try expectEqualStrings("b2", call.of.commit.shas[0]);
    try j.answer(.@"Op.OpenInDiffTool", .{ .@"Git.DiffTool" = {} });
}

const two_conflicts: []const t.Conflict = &.{
    .{ .path = "app.js", .head = .modified, .incoming = .modified },
    .{ .path = "gone.js", .head = .deleted, .incoming = .modified },
};

test "with no merge tool chosen, no conflicted file offers one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .operation = .merge, .conflicts = two_conflicts }) });
    j.send(.@"conflicts.view", {});
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    const model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqual(null, model.conflicts[0].openInMergeTool);
    try expect(!try j.can(.@"conflict.openInMergeTool"));
}

test "a conflicted file opens in the merge tool chosen, and its conflict is read again as it closes" {
    const j = try Journey.start(.{ .settings = .{ .mergeTool = vscode } });
    defer j.destroy();
    const conflicts = two_conflicts;
    j.notify(.{ .status = j.status(.{ .operation = .merge, .conflicts = conflicts }) });
    j.send(.@"conflicts.view", {});
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    var model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqualStrings("Open in Merge Tool\u{2026}", model.conflicts[0].openInMergeTool.?);
    // A file a side deleted has nothing to merge.
    try expectEqual(null, model.conflicts[1].openInMergeTool);

    j.send(.@"conflict.openInMergeTool", .{ .path = "app.js" });
    const call = (try j.request(.@"Op.OpenInMergeTool")).request.@"Op.OpenInMergeTool";
    try expectEqualStrings("vscode", call.tool.known);
    try expectEqualStrings("app.js", call.path);
    // The window waits while the tool is open, and the wait can be cancelled.
    const waiting = j.last.?.blocking(j.window.?).?;
    try expectEqualStrings("Waiting for the merge tool to close\u{2026}", waiting.doing);
    try expect(waiting.cancellable);
    // A second report of the tool closed comes late, and changes nothing.
    try j.answerTwice(.@"Op.OpenInMergeTool", .{ .@"Git.MergeTool" = {} });
    try j.finishWith(.@"Op.OpenInMergeTool", j.status(.{
        .operation = .merge,
        .conflicts = conflicts[1..],
        .resolved = &.{"app.js"},
    }));
    try j.expectSteps(&.{ .@"Git.MergeTool", .@"Git.Status" });
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqual(1, model.conflicts.len);

    // One a side deleted is refused before git is asked.
    j.send(.@"conflict.openInMergeTool", .{ .path = "gone.js" });
    try expectEqual(0, j.unresolved());
    try expectEqualStrings("a side deleted the file", (try j.shown()).@"error".?.cause);
}

test "a confirmation ticked not to show again turns its prompt off once it is confirmed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"changes.file.discard", {});
    var box = (try j.shown()).top().view_model.ConfirmDiscardChangesDialog.dontShowAgain.?;
    try expectEqualStrings("Do not show this message again", box.text);
    try expect(!box.checked);
    j.send(.@"prompt.dontShowAgain.toggle", {});
    j.send(.@"prompt.dontShowAgain.toggle", {});
    try expect(!(try j.shown()).top().view_model.ConfirmDiscardChangesDialog.dontShowAgain.?.checked);
    // Cancelled, the prompt stays: a confirmation opens with the box clear.
    j.send(.@"prompt.dontShowAgain.toggle", {});
    j.send(.@"dialog.cancel", {});
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"changes.file.discard", {});
    box = (try j.shown()).top().view_model.ConfirmDiscardChangesDialog.dontShowAgain.?;
    try expect(!box.checked);
    j.send(.@"prompt.dontShowAgain.toggle", {});
    try expect((try j.shown()).top().view_model.ConfirmDiscardChangesDialog.dontShowAgain.?.checked);
    j.send(.@"dialog.submit", {});
    // The prompt is turned off first, and the discard goes on.
    try expectEqual(.discardingChanges, (try j.step(.@"Op.DiscardChanges", .@"State.PromptOff")).prompt);
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));
    try j.expectSteps(&.{ .@"State.PromptOff", .@"Git.ResetIndex", .@"Git.Clean", .@"Git.Status" });
    try expect(!j.state().settings.prompts.discardingChanges);
    try expect(j.state().settings.prompts.discardingStash);
    // The next discard asks nothing; the settings turn the prompt on again.
    j.send(.@"changes.file.contextMenu", .{ .path = "app.js" });
    j.send(.@"changes.file.discard", {});
    _ = try j.step(.@"Op.DiscardChanges", .@"Git.ResetIndex");
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));
    try j.openSettings(.{});
    try expect(!(try j.form(.AppSettingsDialog)).fields.discardingChanges.?);
    applySetting(j, .{ .discardingChanges = true }, .discardingChanges);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expect(j.state().settings.prompts.discardingChanges);
}

test "a confirmed call that waits for its subject turns its prompt off when its turn comes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // A fetch in the background holds the turn of the repository; the user goes on.
    try j.startTask(.AutoFetch);
    const fetch = try j.idOf(.@"Op.Fetch");
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"changes.file.discard", {});
    j.send(.@"prompt.dontShowAgain.toggle", {});
    try expect((try j.shown()).top().view_model.ConfirmDiscardChangesDialog.dontShowAgain.?.checked);
    j.send(.@"dialog.submit", {});
    // The discard waits for the fetch, and the user waits for it: the box can't change meanwhile.
    // Nothing is written yet, and the prompt is on.
    const discard = try j.idOf(.@"Op.DiscardChanges");
    try expectEqual(.waiting, j.rt.turnOf(discard).?);
    try expectEqualStrings("Waiting for another operation\u{2026}", (try j.busy()).?);
    try expect((try j.shown()).top().view_model.ConfirmDiscardChangesDialog.dontShowAgain.?.checked);
    try j.expectSteps(&.{.@"Git.Fetch"});
    try expect(j.state().settings.prompts.discardingChanges);
    // The fetch ends: the discard starts, with the box as it is then, and its first step turns
    // the prompt off.
    j.resolve(fetch, .{ .result = .{ .@"Git.Fetch" = .{} } });
    try expectEqual(.begun, j.rt.turnOf(fetch).?);
    try expectEqual(.waiting, j.rt.turnOf(discard).?);
    // The background's fetch syncs the issues, asking nothing, and still holds the turn.
    try expect(!(try j.step(.@"Op.Fetch", .@"Git.SyncIssues")).mayAsk);
    j.resolve(fetch, .{ .result = .{ .@"Git.SyncIssues" = .{} } });
    try expectEqual(.waiting, j.rt.turnOf(discard).?);
    j.resolve(fetch, .{ .result = .{ .@"Git.Status" = j.status(.{}) } });
    // It reads the issues it synced, last, as it reads its status: the turn is the discard's after.
    j.resolve(fetch, .{ .result = .{ .@"Git.Issues" = .{} } });
    try expectEqual(.begun, j.rt.turnOf(discard).?);
    try expectEqual(.discardingChanges, (try j.step(.@"Op.DiscardChanges", .@"State.PromptOff")).prompt);
    try expect(j.state().settings.prompts.discardingChanges);
    try j.answer(.@"Op.DiscardChanges", .{ .@"State.PromptOff" = {} });
    try expect(!j.state().settings.prompts.discardingChanges);
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));
    try j.expectSteps(&.{
        .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues", .@"State.PromptOff",
        .@"Git.ResetIndex", .@"Git.Clean",  .@"Git.Status",
    });
    try j.expectStack(&.{.ChangesView});
    // The next discard asks nothing.
    j.send(.@"changes.file.contextMenu", .{ .path = "app.js" });
    j.send(.@"changes.file.discard", {});
    _ = try j.step(.@"Op.DiscardChanges", .@"Git.ResetIndex");
}

test "the box of a confirmation is kept apart from the operation that is not made from it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.remove.open", {});
    j.send(.@"prompt.dontShowAgain.toggle", {});
    try expect((try j.shown()).top().view_model.RemoveRepositoryDialog.dontShowAgain.?.checked);
    j.send(.@"repository.remove.submit", .{ .moveToTrash = false });
    try expectEqual(.removingRepositories, (try j.step(.@"Op.RemoveRepository", .@"State.PromptOff")).prompt);
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.PromptOff" = {} });
    _ = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try expect(!j.state().settings.prompts.removingRepositories);
    // A confirmation without a setting has no box.
    const asked = j.app.viewModel(
        j.arena.allocator(),
        .ConfirmResetToCommitDialog,
        journey.window_ref,
        .{ .sha = "a1" },
        {},
        &.{},
    );
    try expectEqual(null, asked.dontShowAgain);
    try expectEqual(null, asked.moveToTrash);
}

test "the box that moves a removed repository to the trash names the trash of the core's platform" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.remove.open", {});
    const box = (try j.shown()).top().view_model.RemoveRepositoryDialog.moveToTrash.?;
    // The core of a test is built for the host, whose trash is the Trash where it isn't Windows.
    const trash = if (builtin.target.os.tag == .windows) "Recycle Bin" else "Trash";
    try expectEqualStrings("Also move this repository to the " ++ trash, box);
    // GitHub Desktop's `TrashNameLabel` (ADR 0256).
    try expectEqualStrings("Trash", app_texts.trashName(.macos));
    try expectEqualStrings("Trash", app_texts.trashName(.linux));
    try expectEqualStrings("Recycle Bin", app_texts.trashName(.windows));
}

test "returning to the app with the conflicts dialog on top reads the status, and the dialog shows it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .operation = .merge, .conflicts = journey.app_js_conflicted }) });
    j.send(.@"conflicts.view", {});
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    // The conflict was resolved in an editor, outside GitDesk.
    j.send(.@"app.activated", {});
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .operation = .merge }) });
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    try expect(try j.can(.@"operation.continue"));

    // A confirmation over the repository takes it too.
    j.send(.@"dialog.cancel", {});
    j.send(.@"changes.discardAll", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardAllChangesDialog });
    try expect(try j.can(.@"app.activated"));
}
