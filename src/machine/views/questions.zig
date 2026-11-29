//! The dialogs that ask git's questions.

const uim = @import("uim");
const t = @import("../../types.zig");

/// The dialogs a call that talks to a remote asks git's questions with: the operations that list
/// `Git.Answer` name them in `asks` (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
pub const asked_by_git: []const uim.def.Name = &.{
    .SignInDialog,
    .PassphraseDialog,
    .TrustHostDialog,
    .GitQuestionDialog,
};

pub const views: []const uim.def.View = &.{
    // git's questions, which a call that talks to a remote asks while git waits for the answer,
    // over whatever its window shows: only such a call opens them (`asked_by_git`). Sign In,
    // Unlock, Trust and OK hand the answer on, Cancel gives git up and ends the call as its own
    // Cancel does (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    // The username and the password of a remote over HTTPS (params: the host, and the username
    // git named, which fills its field).
    .{
        .name = .SignInDialog,
        .kind = .dialog,
        .form = .SignInDialog,
        .params = t.CredentialsPrompt,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .answer, .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .cancel },
        },
    },
    // The passphrase of an SSH key (params: the key's path, as ssh names it).
    .{
        .name = .PassphraseDialog,
        .kind = .dialog,
        .form = .PassphraseDialog,
        .params = t.PassphrasePrompt,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .answer, .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .cancel },
        },
    },
    // An SSH host seen for the first time (params: the host, its key's type and fingerprint).
    .{
        .name = .TrustHostDialog,
        .kind = .dialog,
        .params = t.HostPrompt,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .answer },
            .{ .name = .@"dialog.cancel", .do = .cancel },
        },
    },
    // Any other question of git or ssh, with its text and one field, secret since it may ask
    // for one (params: the text).
    .{
        .name = .GitQuestionDialog,
        .kind = .dialog,
        .form = .GitQuestionDialog,
        .params = t.OtherPrompt,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .answer, .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .cancel },
        },
    },
};
