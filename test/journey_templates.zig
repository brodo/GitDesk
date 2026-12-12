//! Journeys of GitDesk's commit templates (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md):
//! the settings' pane Templates adds, names, writes and removes them, each change saved at once with
//! the settings; the button Templates under the commit's description lists git's template and
//! GitDesk's, and a pick fills the form in place of what it held; Edit Templates… opens the settings
//! at the pane Templates.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The control of the field `field` of the settings changes to what `fields` holds, and applies it.
fn applySetting(j: *Journey, fields: t.AppSettingsFields, field: t.SettingsField) void {
    j.edit(.{ .AppSettingsDialog = fields });
    j.send(.@"settings.apply", .{ .field = field });
}

/// The templates the settings' window shows, by name, and the place of the one selected.
fn listed(j: *Journey) !struct { names: []const []const u8, selected: ?u32 } {
    const model = (try j.shown()).top().view_model.AppSettingsDialog;
    return .{ .names = model.templates.?, .selected = model.selectedTemplate };
}

/// The templates the newest call of `Op.SaveSettings` writes.
fn written(j: *Journey) ![]const t.CommitTemplate {
    return (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings".settings.?.commitTemplates;
}

test "a new installation has the starter template, and settings saved with none keep none" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    try j.openSettings(.{});
    j.send(.@"settings.pane.select", .{ .pane = .templates });
    try j.finishEmpty(.@"Op.SaveSettings");
    const names = (try listed(j)).names;
    try expectEqual(1, names.len);
    try expectEqualStrings("Conventional Commits", names[0]);
    try expectEqual(0, (try listed(j)).selected.?);
    try expectEqualStrings(t.CommitTemplate.starter.text, (try j.form(.AppSettingsDialog)).fields.templateText.?);
    // The Message says how a template is read, in the core's words.
    try expectEqualStrings(
        "The first line is the summary. Lines that start with # are left out. " ++
            "Type <#name#> for what is yours to replace.",
        (try j.form(.AppSettingsDialog)).hints.templateText.?,
    );
    // Removed, it is gone, and the settings write an empty list, which a start keeps.
    j.send(.@"settings.template.remove", {});
    try expectEqual(0, (try written(j)).len);

    const emptied = try Journey.start(.{ .settings = .{ .commitTemplates = &.{} } });
    defer emptied.destroy();
    try expectEqual(0, emptied.state().settings.commitTemplates.len);
}

test "the starter template, picked, fills the form with its placeholders and no comments" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"commitTemplates.open", {});
    const items = (try j.shown()).top().view_model.CommitTemplatesMenu.items;
    try expectEqual(1, items.len);
    try expectEqualStrings("Conventional Commits", items[0].name);
    j.send(.@"commitTemplate.pick", items[0].pick);
    const form = try j.form(.CommitMessageForm);
    try expectEqualStrings("<#type#>(<#optional scope#>): <#description#>", form.fields.summary.?);
    try expectEqualStrings("<#optional body#>\n\n<#optional footers#>", form.fields.description.?);
    // The model names each placeholder of both fields, and the first to select.
    const model = (try j.shown()).top().view_model.ChangesView;
    try expectEqual(3, model.summaryPlaceholders.len);
    try expectEqualStrings("optional scope", model.summaryPlaceholders[1].name);
    try expectEqual(2, model.descriptionPlaceholders.len);
    try expectEqual(t.TextSpan{ .start = 19, .end = 39 }, model.descriptionPlaceholders[1].span);
    try expectEqual(.summary, model.selectPlaceholder.?.field);
    try expectEqual(0, model.selectPlaceholder.?.place);
    // Commit is withheld while one is left, and the summary says which.
    try expect(!try j.can(.@"commit.submit"));
    try expectEqualStrings("Fill in or remove type", form.errors.summary.?);
}

test "a pick of a template with two placeholders selects the first, until the message is edited" {
    const two: []const t.CommitTemplate = &.{.{ .name = "Fix", .text = "fix: <#what#>\n\n# Why\n<#why#>\n" }};
    const j = try Journey.start(.{ .settings = .{ .commitTemplates = two } });
    defer j.destroy();
    j.send(.@"commitTemplates.open", {});
    j.send(.@"commitTemplate.pick", .{ .source = .gitdesk, .place = 0 });
    var model = (try j.shown()).top().view_model.ChangesView;
    try expectEqual(1, model.summaryPlaceholders.len);
    try expectEqual(t.TextSpan{ .start = 5, .end = 13 }, model.summaryPlaceholders[0].span);
    try expectEqualStrings("what", model.summaryPlaceholders[0].name);
    try expectEqual(1, model.descriptionPlaceholders.len);
    try expectEqual(t.TextSpan{ .start = 0, .end = 7 }, model.descriptionPlaceholders[0].span);
    try expectEqualStrings("why", model.descriptionPlaceholders[0].name);
    const selection = model.selectPlaceholder.?;
    try expectEqual(t.PlaceholderSelection{ .field = .summary, .place = 0, .pick = selection.pick }, selection);
    try expect(!try j.can(.@"commit.submit"));
    try expectEqualStrings("Fill in or remove what", (try j.form(.CommitMessageForm)).errors.summary.?);

    // Another event leaves the request as it was: a shell follows it once, by its number.
    j.notify(.{ .status = j.status(.{}) });
    try expectEqual(selection, (try j.shown()).top().view_model.ChangesView.selectPlaceholder.?);

    // The first typed over, the request ends, and the description's is the one left.
    j.edit(.{ .CommitMessageForm = .{ .summary = "fix: the crash", .description = "<#why#>" } });
    model = (try j.shown()).top().view_model.ChangesView;
    try expectEqual(null, model.selectPlaceholder);
    try expectEqual(0, model.summaryPlaceholders.len);
    try expectEqual(1, model.descriptionPlaceholders.len);
    try expect(!try j.can(.@"commit.submit"));
    const form = try j.form(.CommitMessageForm);
    try expectEqual(null, form.errors.summary);
    try expectEqualStrings("Fill in or remove why", form.errors.description.?);

    // Filled in, the message commits.
    j.edit(.{ .CommitMessageForm = .{ .summary = "fix: the crash", .description = "It read past the end." } });
    try expectEqual(0, (try j.shown()).top().view_model.ChangesView.descriptionPlaceholders.len);
    try expect(try j.can(.@"commit.submit"));

    // The same template picked again asks for a selection anew, by a higher number.
    j.send(.@"commitTemplates.open", {});
    j.send(.@"commitTemplate.pick", .{ .source = .gitdesk, .place = 0 });
    const again = (try j.shown()).top().view_model.ChangesView.selectPlaceholder.?;
    try expect(again.pick > selection.pick);
}

test "git's template is read for placeholders as GitDesk's are, and the settings' Message has them" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commitTemplate = "# Say what\nFix: it\n\n<#body#>\n" }) });
    j.send(.@"commitTemplates.open", {});
    j.send(.@"commitTemplate.pick", .{ .source = .git });
    const model = (try j.shown()).top().view_model.ChangesView;
    // A template whose summary holds none selects the description's first.
    try expectEqual(0, model.summaryPlaceholders.len);
    try expectEqualStrings("body", model.descriptionPlaceholders[0].name);
    try expectEqual(.description, model.selectPlaceholder.?.field);

    // The settings' Message has the placeholders of what is typed in it, one as soon as it is closed.
    try j.openSettings(.{});
    j.send(.@"settings.pane.select", .{ .pane = .templates });
    try j.finishEmpty(.@"Op.SaveSettings");
    const starter = (try j.shown()).top().view_model.AppSettingsDialog.templatePlaceholders.?;
    try expectEqual(5, starter.len);
    try expectEqualStrings("optional footers", starter[4].name);
    j.edit(.{ .AppSettingsDialog = .{ .templateText = "fix: <#what" } });
    try expectEqual(0, (try j.shown()).top().view_model.AppSettingsDialog.templatePlaceholders.?.len);
    j.edit(.{ .AppSettingsDialog = .{ .templateText = "fix: <#what#>" } });
    const typed = (try j.shown()).top().view_model.AppSettingsDialog.templatePlaceholders.?;
    try expectEqual(1, typed.len);
    try expectEqual(t.TextSpan{ .start = 5, .end = 13 }, typed[0].span);
}

test "the pane Templates adds, names, writes and removes commit templates, each change saved at once" {
    const j = try Journey.start(.{ .settings = .{ .pane = .templates, .commitTemplates = &.{} } });
    defer j.destroy();
    try j.openSettings(.{});
    const model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqual(.templates, model.pane.?);
    try expectEqualStrings("Templates", model.title);
    try expectEqual(0, (try listed(j)).names.len);
    try expectEqual(null, (try listed(j)).selected);
    // With none selected, − is not offered, and the name and the message are empty.
    try expect(try j.can(.@"settings.template.add"));
    try expect(!try j.can(.@"settings.template.remove"));
    try expectEqualStrings("", (try j.form(.AppSettingsDialog)).fields.templateName.?);

    // + adds one, selected, which is saved at once.
    j.send(.@"settings.template.add", {});
    try expectEqualStrings("New Template", (try listed(j)).names[0]);
    try expectEqual(0, (try listed(j)).selected.?);
    try expect(try j.can(.@"settings.template.remove"));
    var form = try j.form(.AppSettingsDialog);
    try expectEqualStrings("New Template", form.fields.templateName.?);
    try expectEqualStrings("", form.fields.templateText.?);
    try expectEqualStrings("New Template", (try written(j))[0].name);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(1, j.state().settings.commitTemplates.len);
    try expectEqual(null, j.app.shared.pending_templates.get());

    // Its name, left, is saved without the white space around it; its message as it is typed.
    applySetting(j, .{ .templateName = " Fix " }, .templateName);
    try expectEqualStrings("Fix", (try written(j))[0].name);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("Fix", (try j.form(.AppSettingsDialog)).fields.templateName.?);
    applySetting(j, .{ .templateText = "fix: \n\n# What broke\n" }, .templateText);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("fix: \n\n# What broke\n", j.state().settings.commitTemplates[0].text);
    try expectEqualStrings("Fix", (try listed(j)).names[0]);

    // A name is required: none shows its error and saves nothing.
    applySetting(j, .{ .templateName = "  " }, .templateName);
    try expectEqualStrings("Required", (try j.form(.AppSettingsDialog)).errors.templateName.?);
    try expectEqualStrings("Fix", j.state().settings.commitTemplates[0].name);

    // A second one is named apart from the first; a row selects its template, whose name and
    // message the fields show, whatever was typed in them.
    j.send(.@"settings.template.add", {});
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("New Template", (try listed(j)).names[1]);
    j.send(.@"settings.template.select", .{ .place = 0 });
    form = try j.form(.AppSettingsDialog);
    try expectEqualStrings("Fix", form.fields.templateName.?);
    try expectEqualStrings("fix: \n\n# What broke\n", form.fields.templateText.?);
    try expectEqual(null, form.errors.templateName);
    try expectEqual(0, (try listed(j)).selected.?);

    // − removes the one selected, after no question, and the one after it is selected.
    j.send(.@"settings.template.remove", {});
    try j.expectStack(&.{.AppSettingsDialog});
    try expectEqual(1, (try written(j)).len);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("New Template", j.state().settings.commitTemplates[0].name);
    try expectEqualStrings("New Template", (try j.form(.AppSettingsDialog)).fields.templateName.?);
    j.send(.@"settings.template.remove", {});
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(0, j.state().settings.commitTemplates.len);
    try expectEqual(null, (try listed(j)).selected);
    try expect(!try j.can(.@"settings.template.remove"));
}

test "a change of the templates that fails to save leaves those saved, the one selected among them" {
    const saved: []const t.CommitTemplate = &.{.{ .name = "Fix", .text = "fix: " }};
    const j = try Journey.start(.{ .settings = .{ .pane = .templates, .commitTemplates = saved } });
    defer j.destroy();
    try j.openSettings(.{});
    j.send(.@"settings.template.add", {});
    try expectEqual(1, (try listed(j)).selected.?);
    try j.fail(.@"Op.SaveSettings", .{ .name = .@"Git.Failed", .cause = "The disk is full." });
    try expectEqual(1, (try listed(j)).names.len);
    try expectEqual(0, (try listed(j)).selected.?);
    try expectEqualStrings("Fix", (try j.form(.AppSettingsDialog)).fields.templateName.?);
    try expectEqual(null, j.app.shared.pending_templates.get());
}

const gits = "# The summary\nfeat: \n\n# Why it changed\nWhy:\n";
const mine: []const t.CommitTemplate = &.{
    .{ .name = "Fix", .text = "fix: \n\n# What broke\nBroke:\n" },
    .{ .name = "Docs", .text = "docs: " },
};

test "the menu Templates lists git's template first, then GitDesk's, and a pick replaces the message" {
    const j = try Journey.start(.{ .settings = .{ .commitTemplates = mine } });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commitTemplate = gits }) });
    // What the person typed stays until a template is picked.
    j.edit(.{ .CommitMessageForm = .{ .summary = "Mine", .description = "All mine" } });
    j.send(.@"commitTemplates.open", {});
    try j.expectStack(&.{ .ChangesView, .CommitTemplatesMenu });
    const items = (try j.shown()).top().view_model.CommitTemplatesMenu.items;
    try expectEqual(3, items.len);
    try expectEqualStrings("Git's Template", items[0].name);
    try expectEqual(.git, items[0].pick.source);
    try expectEqualStrings("Fix", items[1].name);
    try expectEqual(t.CommitTemplatePick{ .source = .gitdesk, .place = 0 }, items[1].pick);
    try expectEqualStrings("Docs", items[2].name);
    try expect(try j.can(.@"commitTemplates.edit"));

    // A pick of GitDesk's fills the summary and the description, comments taken out, and closes
    // the menu; nothing of it is touched.
    j.send(.@"commitTemplate.pick", items[1].pick);
    try j.expectStack(&.{.ChangesView});
    var form = try j.form(.CommitMessageForm);
    try expectEqualStrings("fix:", form.fields.summary.?);
    try expectEqualStrings("Broke:", form.fields.description.?);
    try expectEqual(0, j.app.touched.get(.CommitMessageForm).count());
    // It is the working tree's draft.
    try expectEqualStrings("fix:", j.core.shared.draftOf(journey.demo).?.summary);

    // git's, picked over it, replaces it.
    j.send(.@"commitTemplates.open", {});
    j.send(.@"commitTemplate.pick", .{ .source = .git });
    form = try j.form(.CommitMessageForm);
    try expectEqualStrings("feat:", form.fields.summary.?);
    try expectEqualStrings("Why:", form.fields.description.?);
    // A template of one line leaves the description empty.
    j.send(.@"commitTemplates.open", {});
    j.send(.@"commitTemplate.pick", .{ .source = .gitdesk, .place = 1 });
    form = try j.form(.CommitMessageForm);
    try expectEqualStrings("docs:", form.fields.summary.?);
    try expectEqualStrings("", form.fields.description.?);

    // Without git's template the menu lists GitDesk's alone, and a pick of git's or of a place the
    // list doesn't have changes nothing.
    j.notify(.{ .status = j.status(.{}) });
    j.send(.@"commitTemplates.open", {});
    const gitdesks = (try j.shown()).top().view_model.CommitTemplatesMenu.items;
    try expectEqual(2, gitdesks.len);
    try expectEqualStrings("Fix", gitdesks[0].name);
    j.send(.@"commitTemplate.pick", .{ .source = .git });
    try j.expectStack(&.{.ChangesView});
    j.send(.@"commitTemplates.open", {});
    j.send(.@"commitTemplate.pick", .{ .source = .gitdesk, .place = 2 });
    try expectEqualStrings("docs:", (try j.form(.CommitMessageForm)).fields.summary.?);
}

test "Edit Templates… opens the settings at the pane Templates, and brings forward those open" {
    const j = try Journey.start(.{ .settings = .{ .pane = .git, .commitTemplates = &.{} } });
    defer j.destroy();
    const repository = j.window.?;
    j.send(.@"commitTemplates.open", {});
    // With no template, the menu has only Edit Templates….
    try expectEqual(0, (try j.shown()).top().view_model.CommitTemplatesMenu.items.len);
    j.send(.@"commitTemplates.edit", {});
    try j.listPrograms(.{}, .{}, .{});
    const settings = j.window.?;
    try expect(settings != repository);
    try j.expectStack(&.{.AppSettingsDialog});
    try expectEqual(.templates, (try j.shown()).top().view_model.AppSettingsDialog.pane.?);
    // The menu closed in the repository's window.
    for (j.windows()) |w| if (w.id == repository) try expectEqual(1, w.stack.len);

    // Open at another pane, the settings come forward at Templates.
    j.send(.@"settings.pane.select", .{ .pane = .prompts });
    try j.finishEmpty(.@"Op.SaveSettings");
    j.sendIn(repository, .@"commitTemplates.open", {});
    j.sendIn(repository, .@"commitTemplates.edit", {});
    try expectEqual(settings, j.window.?);
    try expectEqual(.templates, (try j.shown()).top().view_model.AppSettingsDialog.pane.?);
    // The pane is saved with the next change of the settings.
    j.send(.@"settings.template.add", {});
    try expectEqual(.templates, (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings".settings.?.pane);
}
