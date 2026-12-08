//! The views of the windows of the settings, About and the keyboard shortcuts, and the dialogs
//! over About.

const uim = @import("uim");
const t = @import("../../types.zig");

pub const views: []const uim.def.View = &.{
    // The view of the window of the settings: a pane each for Integrations, Git, Appearance, Prompts,
    // Templates and Repositories, the one shown picked by the window's toolbar. A change applies at
    // once, and nothing saves or cancels: the window's close closes it
    // (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md). It asks for no
    // permission to notify, as GitDesk shows no notification (ADR 0257).
    .{
        .name = .AppSettingsDialog,
        .kind = .main,
        .form = .AppSettingsDialog,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{
                .name = .@"settings.pane.select",
                .do = .to(.@"Op.ShowSettingsPane"),
                .payload = t.SettingsPanePick,
            },
            .{ .name = .@"settings.apply", .do = .to(.@"Op.ApplySetting"), .payload = t.SettingsApply },
            // The pane Templates: + adds a template, − removes the one selected, after no question,
            // and a row selects its template, whose name and message the pane shows
            // (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
            .{ .name = .@"settings.template.add", .do = .to(.@"Op.ApplySetting") },
            .{ .name = .@"settings.template.remove", .do = .to(.@"Op.ApplySetting"), .when = .templateSelected },
            .{
                .name = .@"settings.template.select",
                .do = .to(.@"Op.SelectTemplate"),
                .payload = t.TemplateChoice,
            },
            // The pane Repositories: + adds a group, − removes the one selected, after no question,
            // a row selects its group, whose name the pane shows, and a repository's pop-up button
            // moves it to a group or to none
            // (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
            .{ .name = .@"settings.group.add", .do = .to(.@"Op.ApplySetting") },
            .{ .name = .@"settings.group.remove", .do = .to(.@"Op.ApplySetting"), .when = .groupSelected },
            .{ .name = .@"settings.group.select", .do = .to(.@"Op.SelectGroup"), .payload = t.GroupChoice },
            .{ .name = .@"settings.repository.group", .do = .to(.@"Op.ApplySetting"), .payload = t.GroupMove },
            .{ .name = .@"git.config.edit", .do = .to(.@"Op.OpenExternal"), .then = .stay },
            // Custom Tools… under the pop-ups of the diff and the merge tool
            // (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
            .{ .name = .@"customTools.open", .do = .to(.CustomToolsDialog) },
        },
    },
    // The sheet Custom Tools over the settings: the tools the person added, with + and − under the
    // list as the pane Templates has, and the name and the commands of the one selected, each
    // applied and saved as it is left; Done closes it
    // (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
    .{
        .name = .CustomToolsDialog,
        .kind = .dialog,
        .form = .CustomToolsDialog,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"customTool.apply", .do = .to(.@"Op.ApplySetting"), .payload = t.CustomToolApply },
            .{ .name = .@"customTool.add", .do = .to(.@"Op.ApplySetting") },
            .{ .name = .@"customTool.remove", .do = .to(.@"Op.ApplySetting"), .when = .customToolSelected },
            .{ .name = .@"customTool.select", .do = .to(.@"Op.SelectCustomTool"), .payload = t.CustomToolChoice },
            .{ .name = .@"dialog.cancel", .do = .back },
        },
    },
    // † The view of the window About: the app's name and version, and the release notes and
    // the third-party notices the app ships, each read in a dialog over it. It checks for no
    // updates (ADR 0254).
    .{
        .name = .AboutDialog,
        .kind = .main,
        .view_model = t.AboutModel,
        .actions = &.{
            .{ .name = .@"dialog.cancel", .do = .close },
            .{ .name = .@"about.releaseNotes.open", .do = .to(.ReleaseNotesDialog) },
            .{ .name = .@"about.notices.open", .do = .to(.ThirdPartyNoticesDialog) },
        },
    },
    // † The view of the window Keyboard Shortcuts: its title, under which the shell lists the
    // items of its menus with their keys; the keys are the shell's. It offers only its close.
    .{
        .name = .KeyboardShortcutsDialog,
        .kind = .main,
        .view_model = t.KeyboardShortcutsModel,
        .actions = &.{
            .{ .name = .@"dialog.cancel", .do = .close },
        },
    },
    .{
        .name = .ReleaseNotesDialog,
        .kind = .dialog,
        .view_model = t.ShippedTextModel,
        .actions = &.{
            .{ .name = .@"dialog.cancel", .do = .back },
        },
    },
    .{
        .name = .ThirdPartyNoticesDialog,
        .kind = .dialog,
        .view_model = t.ShippedTextModel,
        .actions = &.{
            .{ .name = .@"dialog.cancel", .do = .back },
        },
    },
};
