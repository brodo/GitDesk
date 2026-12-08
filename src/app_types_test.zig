//! The app core's check by type (ADR 0197): what the public declarations of
//! its root and of each file of `app/` hold, take and return, by the rules of
//! the layer `app` in `gitdesk_layers`. `app.zig` imports this file from its
//! `test` declaration, so the files it imports here are those the module
//! compiles, the ones its root imports privately among them.

const layers = @import("gitdesk_layers");

test "the types of the app core hold no IO" {
    try layers.check.expectTypesKnowing(layers.rules.app, &layers.library, &.{
        @import("app.zig"),
        @import("app/arrival.zig"),
        @import("app/check.zig"),
        @import("app/commit_list.zig"),
        @import("app/dialogs.zig"),
        @import("app/diffs.zig"),
        @import("app/drafts.zig"),
        @import("app/filter.zig"),
        @import("app/fixups.zig"),
        @import("app/form_hooks.zig"),
        @import("app/forms.zig"),
        @import("app/fuzzy.zig"),
        @import("app/held.zig"),
        @import("app/history.zig"),
        @import("app/image_diffs.zig"),
        @import("app/issues.zig"),
        @import("app/lines.zig"),
        @import("app/links.zig"),
        @import("app/move.zig"),
        @import("app/notices.zig"),
        @import("app/outside.zig"),
        @import("app/path_index.zig"),
        @import("app/picks.zig"),
        @import("app/reflog.zig"),
        @import("app/requests.zig"),
        @import("app/selection.zig"),
        @import("app/shared.zig"),
        @import("app/status.zig"),
        @import("app/status_index.zig"),
        @import("app/steps.zig"),
        @import("app/steps/commands.zig"),
        @import("app/steps/folds.zig"),
        @import("app/templates.zig"),
        @import("app/upstream.zig"),
        @import("app/texts.zig"),
        @import("app/texts/app_windows.zig"),
        @import("app/texts/calls.zig"),
        @import("app/texts/changes.zig"),
        @import("app/texts/confirmations.zig"),
        @import("app/texts/conflicts.zig"),
        @import("app/texts/form_dialogs.zig"),
        @import("app/texts/history.zig"),
        @import("app/texts/issues.zig"),
        @import("app/texts/outside.zig"),
        @import("app/texts/questions.zig"),
        @import("app/texts/remote.zig"),
        @import("app/texts/repositories.zig"),
        @import("app/texts/times.zig"),
        @import("app/texts/withheld.zig"),
        @import("app/texts/words.zig"),
        @import("app/view_models.zig"),
        @import("app/windows.zig"),
    });
}
