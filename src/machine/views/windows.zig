//! The views of the windows of the settings, About and the keyboard shortcuts, and the dialogs
//! over About.

const uim = @import("uim");
const t = @import("../../types.zig");

pub const views: []const uim.def.View = &.{
    // The view of the window of the settings: a pane each for Integrations, Git and Prompts, the
    // one shown picked by the window's toolbar. A change applies at once, and nothing saves or
    // cancels: the window's close closes it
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
            .{ .name = .@"git.config.edit", .do = .to(.@"Op.OpenExternal"), .then = .stay },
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
