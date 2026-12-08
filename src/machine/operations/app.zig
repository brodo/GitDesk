//! The operations of the app and its windows: the start, the repository of a window as it opens,
//! the save a quit runs first, the onboarding, the settings, and what opens or copies outside
//! GitDesk.

const uim = @import("uim");
const t = @import("../../types.zig");
const kept = @import("../kept.zig");

/// The operations of the area, those with effects keeping what `kept.Of` gives between their
/// steps.
pub const operations: []const uim.def.Operation = &.{
    // Check git's version, then load the repositories, the settings and the identity, and open
    // the windows the last quit saved.
    .{
        .name = .@"Op.LoadAppState",
        .then = .openEach(.Repository),
        // Any failure, a git too old among them, ends on the view of a start that failed, in the
        // window of no repository.
        .errors = &.{.{ .name = .any, .do = .open(.Repository) }},
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        // git's version comes before any other effect of git
        // (docs/adr/index.md#0162).
        .effects = &.{ .@"Git.Version", .@"State.Read", .@"Git.Identity" },
    },
    // Open the repository of a window as it opens: the worktree it had open, else its own
    // folder; one whose folder is gone leaves the window with none, and opens once it is back.
    // A repository a call of another window read for it opens with what that call read
    // (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md). Its issues are
    // read after it, beside what the window does
    // (docs/adr/0286-issues-are-an-area-of-the-window.md).
    .{
        .name = .@"Op.OpenWindow",
        .then = .to(.@"Op.ReadIssues"),
        .errors = &.{.{ .name = .any, .do = .to(.@"App.Route") }},
        .params = t.RepositoryWindow,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"Git.Status", .@"State.Open" },
    },
    // Save the repositories open in windows, then quit: a quit runs it first, and nothing
    // else saves them; the quit goes on once it is done or failed, and is withdrawn where it
    // ends `Cancelled`
    // (docs/adr/0235-what-gitdesk-saves-on-disk.md,
    // docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md).
    .{
        .name = .@"Op.SaveWindows",
        .then = .quit,
        .request = t.OpenWindows,
        .keeps_of = kept.Of,
        .effects = &.{.@"State.Windows"},
    },
    // Write git user.name/user.email and mark onboarding complete.
    .{
        .name = .@"Op.CompleteWelcome",
        .effects = &.{ .@"Git.SetGlobalConfig", .@"State.Welcomed" },
        .then = .to(.@"App.Route"),
        .request = t.Identity,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Read the keys that can sign and the diff and merge tools installed, then the editors and the
    // terminals the shell finds installed, which the settings list (docs/adr/index.md#0207,
    // docs/decisions.md).
    .{
        .name = .@"Op.ListPrograms",
        .effects = &.{ .@"Git.SigningKeys", .@"Git.CompareTools", .@"External.Programs" },
        .then = .to(.AppSettingsDialog),
        .keeps_of = kept.Of,
    },
    // A field of the settings applied, or a pane shown: what waits to be saved takes it, and the
    // settings are saved with it
    // (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
    .{ .name = .@"Op.ApplySetting", .then = .to(.@"Op.SaveSettings"), .mode = .concurrent },
    .{ .name = .@"Op.ShowSettingsPane", .then = .to(.@"Op.SaveSettings"), .mode = .concurrent },
    // A part of the sidebar shown or hidden by View: every window shows it so at once, and the
    // settings are saved with it (docs/decisions.md).
    .{ .name = .@"Op.ToggleSidebarSection", .then = .to(.@"Op.SaveSettings"), .mode = .concurrent },
    // A commit template selected in the pane Templates, which is not saved
    // (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
    .{ .name = .@"Op.SelectTemplate", .then = .stay, .mode = .concurrent },
    // A tool selected in the sheet Custom Tools, which is not saved
    // (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
    .{ .name = .@"Op.SelectCustomTool", .then = .stay, .mode = .concurrent },
    // Edit Templates… of the commit form's menu: the settings show the pane Templates, in their
    // window, which comes forward where it is open.
    .{ .name = .@"Op.EditTemplates", .then = .open(.Settings), .mode = .concurrent },
    // A group of the repositories selected in the pane Repositories, which is not saved; Edit
    // Groups… of the list of repositories shows that pane, as Edit Templates… shows Templates
    // (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
    .{ .name = .@"Op.SelectGroup", .then = .stay, .mode = .concurrent },
    .{ .name = .@"Op.EditGroups", .then = .open(.Settings), .mode = .concurrent },
    // Write what waits of git's global identity, and of the groups of the repositories, then save
    // the app's settings with the core's state (ADR 0119, ADR 0296). A call that replaces one in
    // flight writes what that one would have.
    .{
        .name = .@"Op.SaveSettings",
        .effects = &.{ .@"Git.SetGlobalConfig", .@"State.RepositoryGroups", .@"State.Settings" },
        .then = .stay,
        .mode = .concurrent,
        .request = t.AppSettingsRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Tick or clear the box "Do not show this message again" of the confirmation shown.
    .{ .name = .@"Op.ToggleDontShowAgain", .then = .stay, .mode = .concurrent },
    // Open in editor/terminal/Finder/browser/default program (what, from the action and params).
    .{
        .name = .@"Op.OpenExternal",
        .effects = &.{.@"External.Open"},
        .then = .back,
        .params = t.OpenExternalParams,
        .request = t.OpenRequest,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    // Open a file in the diff tool the settings name: a change against the last commit, or a file of
    // the commits selected. git starts the tool beside GitDesk, and the call ends once it started,
    // as an open in the editor does (docs/decisions.md).
    .{
        .name = .@"Op.OpenInDiffTool",
        .effects = &.{.@"Git.DiffTool"},
        .then = .back,
        .params = t.MaybePath,
        .request = t.DiffToolRequest,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    // Open the page of the web of a topic of the help, in no window: a failure is the app's
    // error, which no window shows (the machine's `errors`).
    .{
        .name = .@"Op.OpenHelp",
        .effects = &.{.@"External.Open"},
        .then = .stay,
        .params = t.HelpOpen,
        .request = t.OpenRequest,
        .keeps_of = kept.Of,
    },
    // Open the address of a link of the commit the history shows in the default browser; a part
    // that is no such link opens nothing, and says nothing.
    .{
        .name = .@"Op.OpenLink",
        .effects = &.{.@"External.Open"},
        .then = .stay,
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .params = t.MessageLinkChoice,
        .request = t.OpenRequest,
        .keeps_of = kept.Of,
    },
    // A request from outside GitDesk, in no window: git says which working tree holds the folder,
    // and what the branch or the revision it names is there (`Git.Locate`); the window of that
    // repository of the list, else the window of none, comes to the front or opens, and shows what
    // the request asks for once it shows a view. A clone locates nothing. A URL the app core can't
    // read, and a failure of git, are the app's error
    // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    .{
        .name = .@"Op.OpenFromOutside",
        .then = .openWith(.Repository, .to(.@"Arrive.Route")),
        .request = t.Outside,
        .keeps_of = kept.Of,
        .effects = &.{.@"Git.Locate"},
    },
    // GitDesk › Install Command Line Tool…: the link to the tool the shell ships, made by the
    // administrator where macOS asks for one; the alert says what it made, or what was there and
    // stays.
    .{
        .name = .@"Op.InstallCommandLineTool",
        .then = .to(.CommandLineToolInstalledDialog),
        .request = t.CommandLineTool,
        .keeps_of = kept.Of,
        .effects = &.{.@"CommandLineTool.Install"},
    },
    // Copy a name, path, SHA, tag or diff text (what from params).
    .{
        .name = .@"Op.CopyToClipboard",
        .effects = &.{.@"Clipboard.Copy"},
        .then = .back,
        .params = t.CopyParams,
        .request = t.ClipboardText,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
};
