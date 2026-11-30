//! The dialogs that make, add, clone, set up and remove a repository, and the one that asks to
//! remove one that can't be opened.

const uim = @import("uim");
const t = @import("../../types.zig");
const activated = @import("dialogs.zig").activated;

pub const views: []const uim.def.View = &.{
    // File › New Repository…: name, path, description, README, .gitignore, license.
    // It, the dialog that adds a repository and the one that clones one close where what they
    // made is open in another window, which comes to the front; else their window opens it.
    .{
        .name = .CreateRepositoryDialog,
        .kind = .dialog,
        .form = .CreateRepositoryDialog,
        // Where it starts, which fills its fields of those names.
        .params = t.NewRepositoryAt,
        .view_model = t.FormDialogModel,
        .requires = .{ .holds = .notMade, .otherwise = .back },
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.CreateRepository"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            // Where the folder holds a repository GitDesk knows, Open Repository opens it as Add
            // opens a repository GitDesk knows: its window comes to the front, else this window
            // opens it (docs/decisions.md).
            .{ .name = .@"repository.openKnown", .do = .to(.@"Op.AddLocalRepository"), .when = .createsKnown },
        },
    },
    // File › Add Local Repository…: path picker.
    .{
        .name = .AddLocalRepositoryDialog,
        .kind = .dialog,
        .form = .AddLocalRepositoryDialog,
        .view_model = t.FormDialogModel,
        .requires = .{ .holds = .notMade, .otherwise = .back },
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.AddLocalRepository"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            // The dialog that creates one takes this one's place, given the path typed so far:
            // its last part is the name, the folder around it the path (docs/decisions.md,
            // docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
            .{
                .name = .@"repository.create.open",
                .do = .replace(.CreateRepositoryDialog),
                .given = t.NewRepositoryAt,
            },
        },
    },
    // File › Clone Repository…: URL and local path.
    .{
        .name = .CloneRepositoryDialog,
        .kind = .dialog,
        .form = .CloneRepositoryDialog,
        .view_model = t.FormDialogModel,
        .requires = .{ .holds = .notMade, .otherwise = .back },
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.CloneRepository"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
        },
    },
    // Remote URL, .gitignore editor, local/global git config; opened to give the repository a
    // remote, it publishes the branch once the URL is saved (params: publishBranch).
    .{
        .name = .RepositorySettingsDialog,
        .kind = .dialog,
        .form = .RepositorySettingsDialog,
        .params = t.RepositorySettingsParams,
        .view_model = t.FormDialogModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.SaveRepositorySettings"), .valid_form = true },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // Remove the repository open from GitDesk, optionally move the folder to Trash.
    .{
        .name = .RemoveRepositoryDialog,
        .kind = .dialog,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{
                .name = .@"repository.remove.submit",
                .do = .to(.@"Op.RemoveRepository"),
                .payload = t.RemoveRepositoryChoice,
            },
            .{ .name = .@"prompt.dontShowAgain.toggle", .do = .to(.@"Op.ToggleDontShowAgain") },
            .{ .name = .@"dialog.cancel", .do = .back },
            activated,
        },
    },
    // A repository picked from the list that can't be opened, as its folder is gone or holds no
    // repository, asks whether to remove it from GitDesk (params: repository). Remove forgets
    // it, Cancel keeps it (docs/adr/index.md#0223). One that another window opened since is
    // not forgotten: Remove brings its window forward (`RemoveMissing.Route`).
    .{
        .name = .RemoveMissingRepositoryDialog,
        .kind = .dialog,
        .params = t.Repository,
        .view_model = t.ConfirmModel,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"RemoveMissing.Route") },
            .{ .name = .@"dialog.cancel", .do = .back },
        },
    },
};
