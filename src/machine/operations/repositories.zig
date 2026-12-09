//! The operations on the list of repositories and on the worktrees: create, add, clone, set up,
//! remove, give an alias and switch a repository; switch to, add and remove a worktree.

const uim = @import("uim");
const t = @import("../../types.zig");
const asked_by_git = @import("../views/questions.zig").asked_by_git;
const kept = @import("../kept.zig");

/// The operations of the area, those with effects keeping what `kept.Of` gives between their
/// steps.
pub const operations: []const uim.def.Operation = &.{
    // git init + optional README/.gitignore/LICENSE + initial commit (ADR 0120). What it makes,
    // the one that adds and the one that clones open in the window they were made in, with the
    // status they read, as one picked from the list does; one open in another window brings
    // that window forward (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
    .{
        .name = .@"Op.CreateRepository",
        .effects = &.{ .@"Git.Init", .@"File.Write", .@"Git.Add", .@"Git.Commit", .@"State.Open", .@"Git.Status" },
        .then = .reopenWith(.Repository),
        .request = t.CreateRepositoryRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Register an existing working tree: the path of the dialog that adds one, or the folder the
    // dialog that creates one names, where GitDesk knows it already and only opens it.
    .{
        .name = .@"Op.AddLocalRepository",
        .effects = &.{ .@"Git.TopLevel", .@"State.Open", .@"Git.Status" },
        .then = .reopenWith(.Repository),
        .request = t.Path,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git clone with progress.
    .{
        .name = .@"Op.CloneRepository",
        .effects = &.{ .@"Git.Clone", .@"Git.Answer", .@"Git.GiveUp", .@"State.Open", .@"Git.Status" },
        .asks = asked_by_git,
        .then = .reopenWith(.Repository),
        .cancellable = true,
        .request = t.CloneRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Read the keys that can sign, then what the repository settings start with: the URL of
    // origin, .gitignore, and the repository's own identity and signing (docs/adr/index.md#0121).
    .{
        .name = .@"Op.LoadRepositorySettings",
        .effects = &.{ .@"Git.SigningKeys", .@"Git.RepositorySettings" },
        .then = .to(.RepositorySettingsDialog),
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    // Write what changed of the remote URL, .gitignore and the local git config, its identity and
    // its signing; publish the
    // branch once a remote is set, where the dialog was opened to give it one.
    .{
        .name = .@"Op.SaveRepositorySettings",
        .effects = &.{
            .@"Git.SetRemote",
            .@"Git.RemoveRemote",
            .@"File.Write",
            .@"Git.SetLocalConfig",
            .@"Git.SetLocalSigning",
            .@"Git.Push",
            .@"Git.Answer",
            .@"Git.GiveUp",
            .@"State.TagsToPush",
            .@"Git.Status",
        },
        .asks = asked_by_git,
        .then = .back,
        .errors = &.{
            .{ .name = .@"Git.PushRejected", .do = .replace(.PushRejectedDialog) },
        },
        .cancellable = true,
        .params = t.RepositorySettingsParams,
        .request = t.RepositorySettingsRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Forget the repository the params name, else the one open, and move its folder to the trash
    // if the box says so: the shell's effect
    // (docs/adr/index.md#0122). The window of the one open shows none afterwards.
    .{
        .name = .@"Op.RemoveRepository",
        .then = .to(.@"App.Route"),
        .params = t.MaybeRepository,
        .request = t.RemoveRepositoryRequest,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"State.PromptOff", .@"Folder.Trash", .@"State.Forget", .@"Git.Status" },
    },
    // Store a display alias of the repository open. An alias changes no repository: it writes the
    // app's saved state, in that turn, and waits for no writer of the repository; so does its
    // removal.
    .{
        .name = .@"Op.SetRepositoryAlias",
        .effects = &.{ .@"State.Rename", .@"Git.Status" },
        .then = .back,
        .request = t.RepositoryAlias,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    // Forget the display alias of the repository open: it is named by the last part of its path
    // (ADR 0172).
    .{
        .name = .@"Op.RemoveAlias",
        .effects = &.{ .@"State.Rename", .@"Git.Status" },
        .then = .back,
        .request = t.Repository,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    // Select another repository, with the worktree it had open. One whose folder is gone, or
    // holds no repository, asks whether to remove it; the error is not shown, as the dialog says
    // it (docs/adr/index.md#0223). The window then takes the repository for its own, and opens
    // it with the status read
    // (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
    .{
        .name = .@"Op.SwitchRepository",
        .effects = &.{ .@"State.Open", .@"Git.Status" },
        .then = .reopen(.Repository),
        .errors = &.{.{ .name = .@"Repository.Missing", .do = .to(.RemoveMissingRepositoryDialog), .quiet = true }},
        .params = t.Repository,
        .request = t.OpenRepository,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Open another worktree of the current repository in its place, and read its issues after it
    // (docs/adr/index.md#0115, docs/adr/0286-issues-are-an-area-of-the-window.md).
    .{
        .name = .@"Op.SwitchWorktree",
        .effects = &.{ .@"State.Open", .@"Git.Status" },
        .then = .to(.@"Op.ReadIssues"),
        .params = t.Worktree,
        .request = t.OpenRepository,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Open the working tree a request from outside GitDesk came from, a worktree of the window's
    // repository or its own folder, as `Op.SwitchWorktree` opens one; then read its issues, and
    // show what the request asks for
    // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    .{
        .name = .@"Op.ArriveInWorktree",
        .effects = &.{ .@"State.Open", .@"Git.Status" },
        .then = .to(.@"Op.ReadArrivedIssues"),
        .request = t.OpenRepository,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git worktree add.
    .{
        .name = .@"Op.AddWorktree",
        .effects = &.{ .@"Git.WorktreeAdd", .@"Git.Status" },
        .then = .back,
        .request = t.AddWorktreeRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git submodule update --init --recursive of one submodule, which may clone it and ask as a
    // fetch does (docs/decisions.md).
    .{
        .name = .@"Op.UpdateSubmodule",
        .effects = &.{ .@"Git.SubmoduleUpdate", .@"Git.Answer", .@"Git.GiveUp", .@"Git.Status" },
        .asks = asked_by_git,
        .then = .back,
        .cancellable = true,
        .params = t.Submodule,
        .request = t.SubmoduleUpdateRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git submodule add, which clones the submodule and asks as a fetch does (docs/decisions.md).
    .{
        .name = .@"Op.AddSubmodule",
        .effects = &.{ .@"Git.SubmoduleAdd", .@"Git.Answer", .@"Git.GiveUp", .@"Git.Status" },
        .asks = asked_by_git,
        .then = .back,
        .cancellable = true,
        .request = t.SubmoduleAddRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git submodule deinit and git rm of one submodule; its repository stays in .git/modules.
    .{
        .name = .@"Op.RemoveSubmodule",
        .effects = &.{ .@"Git.SubmoduleRemove", .@"Git.Status" },
        .then = .back,
        .params = t.Submodule,
        .request = t.SubmoduleRemoveRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git worktree remove.
    .{
        .name = .@"Op.RemoveWorktree",
        .effects = &.{ .@"State.PromptOff", .@"Git.WorktreeRemove", .@"Git.Status" },
        .then = .back,
        .params = t.Worktree,
        .request = t.Worktree,
        .keeps_of = kept.Of,
        .subject = true,
    },
};
