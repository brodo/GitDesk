//! The views a window starts at: the onboarding of the first run, the start that failed, the
//! blank slate, and a repository that can't be found as its window opens.

const uim = @import("uim");
const t = @import("../../types.zig");

pub const views: []const uim.def.View = &.{
    // † Onboarding on the first run: Git author name and email.
    .{
        .name = .WelcomeConfigureGit,
        .kind = .main,
        .form = .WelcomeConfigureGit,
        .actions = &.{
            .{ .name = .@"dialog.submit", .do = .to(.@"Op.CompleteWelcome"), .valid_form = true },
        },
    },
    // GitDesk's own: the app's state could not be loaded at start. Shows the error; the user
    // can try again, or quit with its button, which sends `app.quit`: a start that failed
    // loaded no windows to save.
    .{
        .name = .StartErrorView,
        .kind = .main,
        // Loaded once more, the app opens the windows a quit saved, and this one shows what a
        // window of no repository shows.
        .requires = .{ .holds = .startFailed, .otherwise = .to(.NoRepositoriesView) },
        .actions = &.{
            .{ .name = .@"start.retry", .do = .to(.@"Op.LoadAppState") },
        },
    },
    // † Blank slate, while no repository is open: create, clone or add a repository, or open
    // the list of the repositories kept, where one whose folder is gone is removed
    // (docs/adr/index.md#0191).
    .{
        .name = .NoRepositoriesView,
        .kind = .main,
        .requires = .{ .holds = .welcomeDone, .otherwise = .to(.WelcomeConfigureGit) },
        .actions = &.{
            .{ .name = .@"repository.create.open", .do = .to(.CreateRepositoryDialog) },
            .{ .name = .@"repository.clone.open", .do = .to(.CloneRepositoryDialog) },
            .{ .name = .@"repository.addLocal.open", .do = .to(.AddLocalRepositoryDialog) },
            .{ .name = .@"repositoryList.open", .do = .to(.RepositoryListFoldout), .when = .hasRepositories },
        },
    },
    // The window's repository can't be found as it opens, its folder gone or holding no
    // repository: Check Again opens the window anew, Remove forgets the repository, and the
    // window shows none, as GitHub Desktop's view of a missing repository does
    // (docs/decisions.md).
    .{
        .name = .MissingRepositoryView,
        .kind = .main,
        .view_model = t.MissingRepositoryModel,
        .actions = &.{
            .{ .name = .@"missing.checkAgain", .do = .reopen(.Repository) },
            .{ .name = .@"missing.remove", .do = .to(.@"Op.RemoveRepository") },
            .{ .name = .@"repositoryList.open", .do = .to(.RepositoryListFoldout), .when = .hasRepositories },
        },
    },
};
