//! The words of a call: what it is doing, and why it failed, from a notice
//! and the title of the error dialog to a failure of the platform and one
//! whose cause lasts.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const M = core.M;
const t = core.t;
const must = uim.must;
const questions = @import("questions.zig");
const operationWords = @import("words.zig").operationWords;

/// Why a call fails that acts on the repository open, or names none, while none is.
pub const no_repository = "no repository is open";

/// Why a commit or an amend is refused while a file is conflicted (docs/adr/index.md#0107).
pub const commit_conflicted = "a file is conflicted: resolve it before committing";

/// Why a reorder or a squash is refused that would write a merge again (docs/adr/index.md#0108).
pub const rewrites_merge = "a merge is among the commits this would write again, and a rebase leaves merges out";

/// Why a call fails whose commands happened, but whose status couldn't be read after them, twice
/// (docs/adr/index.md#0137).
pub fn statusUnread(a: Allocator, cause: []const u8) []const u8 {
    return must(a.print("It was done, but the changes couldn't be read after it: {s}", .{cause}));
}

/// Why the start ended with `Git.TooOld`: which git was found, where, and which version GitDesk
/// needs (docs/adr/index.md#0162). The
/// text is allocated in `a`.
pub fn gitTooOld(a: Allocator, found: t.GitVersion, needed: t.Version) []const u8 {
    return must(a.print(
        "The git at {s} is version {f}, and GitDesk needs git {f} or newer. Update git, then try again.",
        .{ found.program, found.version, needed },
    ));
}

/// What a notice says: that a request of `op` failed, and why if `cause`
/// says it. The text is allocated in `a`.
pub fn notice(a: Allocator, op: M.Operation, cause: []const u8) []const u8 {
    const what = switch (op) {
        .@"Op.LoadDiff" => "Couldn't load the diff",
        .@"Op.RefreshStatus" => "Couldn't read the changes",
        .@"Op.LoadHistory" => "Couldn't load the history",
        .@"Op.ShowBranch" => "Couldn't show the branch",
        .@"Op.SearchHistory" => "Couldn't search the history",
        .@"Op.ShowFileHistory" => "Couldn't show the file's history",
        .@"Op.ShowAuthorHistory" => "Couldn't show the person's commits",
        .@"Op.LoadCompare" => "Couldn't compare the branches",
        .@"Op.ShowIssues" => "Couldn't read the issues",
        .@"Op.ShowReflog" => "Couldn't read the reflog",
        .@"Op.ReadIssueCommits" => "Couldn't read the commits of the issue",
        .@"Op.ShowCommit" => "Couldn't show the commit",
        .@"Op.ShowFiles" => "Couldn't read the files",
        .@"Op.ShowFile" => "Couldn't read the file",
        .@"Op.Fetch", .@"Op.FetchRemote", .@"Op.FetchAllRemotes" => "Couldn't fetch",
        // A change of the settings, which applies at once (ADR 0260).
        .@"Op.SaveSettings" => "Couldn't save the settings",
        // A command that failed, whose restore of the stash left conflicts (ADR 0248).
        .@"Op.StashAndCheckout" => "Couldn't switch branch",
        .@"Op.StashAndRebase" => "Couldn't rebase",
        .@"Op.StashAndReorder" => "Couldn't reorder the commits",
        .@"Op.StashAndSquash" => "Couldn't squash the commits",
        .@"Op.StashAndEditMessage" => "Couldn't edit the commit message",
        .@"Op.StashAndAutosquash" => "Couldn't autosquash",
        .@"Op.StashAndRestack" => "Couldn't restack",
        .@"Op.StashAndPull" => "Couldn't pull",
        .@"Op.StashAndRevert" => "Couldn't revert the commit",
        else => "Something went wrong",
    };
    if (cause.len == 0) return must(a.dupe(u8, what));
    return must(a.print("{s}: {s}", .{ what, cause }));
}

/// What the notice says where a fetch or a push went through and the sync of the issues after it
/// failed for `cause`. The text is allocated in `a`.
pub fn issuesNotSynced(a: Allocator, cause: []const u8) []const u8 {
    if (cause.len == 0) return must(a.dupe(u8, "The issues were not synced"));
    return must(a.print("The issues were not synced: {s}", .{cause}));
}

/// What the notice says where a commit went through and the close of the issue `short_id` its
/// message closes failed for `cause`. The text is allocated in `a`.
pub fn issueNotClosed(a: Allocator, short_id: []const u8, cause: []const u8) []const u8 {
    if (cause.len == 0) return must(a.print("Couldn't close the issue #{s}", .{short_id}));
    return must(a.print("Couldn't close the issue #{s}: {s}", .{ short_id, cause }));
}

/// The title of the alert of the app's error, which no window shows: what failed, the call of
/// `op`, one of the operations whose error can stay the app's, as `errorTitle` titles the error
/// dialog.
pub fn appErrorTitle(op: M.FailedInTheApp) []const u8 {
    return switch (op) {
        .@"Op.OpenHelp" => "Couldn't Open the Page",
        .@"Op.OpenFromOutside" => "Couldn't Open in GitDesk",
    };
}

/// The title of the error dialog: what failed, the call of `op`, one of the operations whose
/// errors open it, as GitHub Desktop titles its errors by what failed ("Failed to push") and
/// Apple's guidelines ask, never "Error".
pub fn errorTitle(op: M.FailedInto(.ErrorDialog)) []const u8 {
    return switch (op) {
        .@"Op.AbortOperation" => "Couldn't Abort",
        .@"Op.AddLocalRepository" => "Couldn't Add the Repository",
        .@"Op.AddWorktree" => "Couldn't Add the Worktree",
        .@"Op.Arrive" => "Couldn't Show the History",
        .@"Op.InstallCommandLineTool" => "Couldn't Install the Command Line Tool",
        .@"Op.AmendCommit" => "Couldn't Amend the Commit",
        .@"Op.BeginAmend" => "Couldn't Begin the Amend",
        .@"Op.BeginReorder",
        .@"Op.MoveReorderPlace",
        .@"Op.ReorderCommits",
        .@"Op.StopReorder",
        .@"Op.StashAndReorder",
        => "Couldn't Reorder the Commits",
        .@"Op.CheckoutBranch", .@"Op.StashAndCheckout" => "Couldn't Switch Branch",
        .@"Op.CheckoutCommit" => "Couldn't Check Out the Commit",
        .@"Op.CherryPick", .@"Op.CreateBranchAndCherryPick" => "Couldn't Cherry-Pick",
        .@"Op.CloneRepository" => "Couldn't Clone the Repository",
        .@"Op.Commit" => "Couldn't Commit",
        .@"Op.CompleteWelcome" => "Couldn't Save Your Name and Email",
        .@"Op.ContinueOperation" => "Couldn't Continue",
        .@"Op.CopyToClipboard" => "Couldn't Copy",
        .@"Op.ExportArchive" => "Couldn't Export the Files",
        .@"Op.SavePatch" => "Couldn't Save the Patch",
        .@"Op.CreatePatch" => "Couldn't Create the Patch",
        .@"Op.ApplyPatch" => "Couldn't Apply the Patch",
        .@"Op.CreateBranch" => "Couldn't Create the Branch",
        .@"Op.CreateIssue" => "Couldn't Create the Issue",
        .@"Op.EditIssue", .@"Op.EditIssueText" => "Couldn't Change the Issue",
        .@"Op.EditColumns", .@"Op.EditWorkflowStates" => "Couldn't Save the Columns",
        .@"Op.CommentOnIssue" => "Couldn't Comment",
        .@"Op.CloseIssue" => "Couldn't Close the Issue",
        .@"Op.ReopenIssue" => "Couldn't Reopen the Issue",
        .@"Op.SyncIssues" => "Couldn't Sync the Issues",
        .@"Op.CreateRepository" => "Couldn't Create the Repository",
        .@"Op.CreateTag" => "Couldn't Create the Tag",
        .@"Op.DeleteBranch" => "Couldn't Delete the Branch",
        .@"Op.DeleteBranches" => "Couldn't Delete the Branches",
        .@"Op.ToggleReviewPick" => "Couldn't Pick the Branch",
        .@"Op.DeleteTag" => "Couldn't Delete the Tag",
        .@"Op.DiscardChanges" => "Couldn't Discard the Changes",
        .@"Op.DiscardStash" => "Couldn't Discard the Stash",
        .@"Op.Fetch", .@"Op.FetchRemote", .@"Op.FetchAllRemotes" => "Couldn't Fetch",
        .@"Op.FilterChanges", .@"Op.RefreshStatus" => "Couldn't Read the Changes",
        .@"Op.FilterRepositories" => "Couldn't Filter the Repositories",
        .@"Op.FilterCompareBranches" => "Couldn't Filter the Branches",
        .@"Op.Complete" => "Couldn't Complete the Word",
        .@"Op.ForcePush" => "Couldn't Force Push",
        .@"Op.IgnorePath" => "Couldn't Ignore the File",
        .@"Op.TrackWithLfs" => "Couldn't Change What Git LFS Tracks",
        .@"Op.ListPrograms" => "Couldn't List the Editors and Terminals",
        .@"Op.OpenInDiffTool" => "Couldn't Open the Diff Tool",
        .@"Op.OpenInMergeTool" => "Couldn't Open the Merge Tool",
        .@"Op.LoadCompare", .@"Op.ShowCompareTab" => "Couldn't Compare the Branches",
        .@"Op.ShowDescription" => "Couldn't Show the Description",
        .@"Op.LoadDiff" => "Couldn't Load the Diff",
        .@"Op.LoadHistory", .@"Op.ShowHistory", .@"Op.CompareToBranch" => "Couldn't Load the History",
        .@"Op.LoadRepositorySettings" => "Couldn't Load the Repository Settings",
        .@"Op.ReadIssues",
        .@"Op.ReadArrivedIssues",
        .@"Op.ShowIssues",
        .@"Op.SelectIssue",
        .@"Op.FilterIssues",
        => "Couldn't Read the Issues",
        .@"Op.ReadIssueCommits" => "Couldn't Read the Commits of the Issue",
        .@"Op.ShowCommit" => "Couldn't Show the Commit",
        .@"Op.ShowFiles" => "Couldn't Read the Files",
        .@"Op.ShowFile" => "Couldn't Read the File",
        .@"Op.Merge" => "Couldn't Merge",
        .@"Op.OpenConflictExternally", .@"Op.OpenExternal" => "Couldn't Open It",
        .@"Op.OpenLink" => "Couldn't Open the Link",
        .@"Op.SwitchRepository" => "Couldn't Open the Repository",
        .@"Op.PublishBranch" => "Couldn't Publish the Branch",
        .@"Op.Pull", .@"Op.StashAndPull" => "Couldn't Pull",
        .@"Op.Push" => "Couldn't Push",
        .@"Op.Rebase", .@"Op.StashAndRebase" => "Couldn't Rebase",
        .@"Op.RemoveAlias", .@"Op.SetRepositoryAlias" => "Couldn't Change the Alias",
        .@"Op.RemoveRepository" => "Couldn't Remove the Repository",
        .@"Op.RemoveWorktree" => "Couldn't Remove the Worktree",
        .@"Op.UpdateSubmodule" => "Couldn't Update the Submodule",
        .@"Op.AddSubmodule" => "Couldn't Add the Submodule",
        .@"Op.RemoveSubmodule" => "Couldn't Remove the Submodule",
        .@"Op.RenameBranch" => "Couldn't Rename the Branch",
        .@"Op.PinBranch" => "Couldn't Pin the Branch",
        .@"Op.UnpinBranch" => "Couldn't Unpin the Branch",
        .@"Op.SetParentBranch" => "Couldn't Change the Parent Branch",
        .@"Op.SetUpGitFlow" => "Couldn't Set Up Git-Flow",
        .@"Op.StartGitFlowBranch" => "Couldn't Start the Branch",
        .@"Op.FinishGitFlowBranch" => "Couldn't Finish the Branch",
        .@"Op.AddRemote" => "Couldn't Add the Remote",
        .@"Op.RenameRemote" => "Couldn't Rename the Remote",
        .@"Op.EditRemoteUrl" => "Couldn't Save the URL",
        .@"Op.RemoveRemote" => "Couldn't Remove the Remote",
        .@"Op.ResetToCommit" => "Couldn't Reset to the Commit",
        .@"Op.ResetToEntry" => "Couldn't Reset to the Entry",
        .@"Op.ShowReflog" => "Couldn't Read the Reflog",
        .@"Op.ResolveConflictedFile" => "Couldn't Resolve the File",
        .@"Op.RestoreStash" => "Couldn't Restore the Stash",
        .@"Op.RestoreStashFile" => "Couldn't Restore the File",
        .@"Op.RevertCommit", .@"Op.StashAndRevert" => "Couldn't Revert the Commit",
        .@"Op.ApplySetting",
        .@"Op.ShowSettingsPane",
        .@"Op.ToggleSidebarSection",
        .@"Op.SelectTemplate",
        .@"Op.SelectCustomTool",
        .@"Op.EditTemplates",
        .@"Op.SelectGroup",
        .@"Op.EditGroups",
        .@"Op.PickCommitTemplate",
        .@"Op.SaveSettings",
        .@"Op.SaveDiffSettings",
        .@"Op.CompareImages",
        .@"Op.SaveHistoryOptions",
        .@"Op.SetCommitOption",
        .@"Op.SetMergeStrategy",
        .@"Op.ToggleDontShowAgain",
        .@"Op.BeginRewrite",
        .@"Op.ConfirmAmend",
        => "Couldn't Save the Settings",
        .@"Op.SaveRepositorySettings" => "Couldn't Save the Repository Settings",
        .@"Op.ShowBranch" => "Couldn't Show the Branch",
        .@"Op.SearchHistory" => "Couldn't Search the History",
        .@"Op.ShowFileHistory" => "Couldn't Show the File's History",
        .@"Op.ShowAuthorHistory" => "Couldn't Show the Person's Commits",
        .@"Op.SkipPatch" => "Couldn't Skip the Patch",
        .@"Op.SquashCommits", .@"Op.StashAndSquash" => "Couldn't Squash the Commits",
        .@"Op.EditCommitMessage", .@"Op.StashAndEditMessage" => "Couldn't Edit the Commit Message",
        .@"Op.CommitFixup" => "Couldn't Commit",
        .@"Op.Autosquash", .@"Op.StashAndAutosquash" => "Couldn't Autosquash",
        .@"Op.Restack", .@"Op.StashAndRestack" => "Couldn't Restack",
        .@"Op.StashAll" => "Couldn't Stash the Changes",
        .@"Op.StopAmend" => "Couldn't Stop the Amend",
        .@"Op.SwitchWorktree", .@"Op.ArriveInWorktree" => "Couldn't Switch Worktree",
        .@"Op.UndoCommit" => "Couldn't Undo the Commit",
        .@"Op.UpdatePartialSelection" => "Couldn't Select the Lines",
        .@"Op.SelectDiffText" => "Couldn't Select the Text",
    };
}

/// Whether a shell fails an effect with `err` because of the platform, which
/// `shellFailure` words.
pub fn byPlatform(err: M.Error) bool {
    return switch (err) {
        .@"Shell.Unsupported", .@"Path.Missing", .@"Shell.Refused", .@"Program.Missing" => true,
        else => false,
    };
}

/// Why the effect `request` asked for failed with `err`, one that
/// `byPlatform` names: what couldn't be done and why, then what the
/// platform said, if `said` is not empty. `program` is the name of the editor or the terminal the
/// request names, where the model knows it. The text is allocated in `a`.
pub fn shellFailure(a: Allocator, err: M.Error, request: M.Request, program: ?[]const u8, said: []const u8) []const u8 {
    const why = switch (err) {
        // The shell named the case and fails it, or the effect needs no case and this shell
        // doesn't run it yet (docs/adr/index.md#0175).
        .@"Shell.Unsupported" => "this version of GitDesk can't do it.",
        .@"Path.Missing" => "it is not there any more.",
        .@"Shell.Refused" => "the system didn't do it.",
        // The program the settings name is gone, and nothing opens in its place
        // (docs/adr/index.md#0207).
        .@"Program.Missing" => programMissing(a, request, program),
        else => unreachable,
    };
    const what = switch (request) {
        .@"External.Open" => |open| switch (open) {
            .editor => |in| if (program) |name|
                must(a.print("open {s} in {s}", .{ in.path, name }))
            else
                must(a.print("open {s} in an editor", .{in.path})),
            .terminal => |in| if (program) |name|
                must(a.print("open {s} in {s}", .{ in.path, name }))
            else
                must(a.print("open {s} in a terminal", .{in.path})),
            .fileManager => |path| must(a.print("show {s}", .{path})),
            .defaultProgram => |path| must(a.print("open {s}", .{path})),
            .chooser => |path| must(a.print("open {s} with another program", .{path})),
            .web => |address| must(a.print("open {s}", .{address})),
            .gitConfig => if (program) |name|
                must(a.print("open git's config file in {s}", .{name}))
            else
                "open git's config file",
        },
        .@"Clipboard.Copy" => "copy to the clipboard",
        // The trash is the platform's word (docs/adr/index.md#0122).
        .@"Folder.Trash" => |folder| must(a.print("remove the folder {s}", .{folder.path})),
        .@"External.SaveAs" => |save| must(a.print("ask where to save {s}", .{save.name})),
        .@"External.PickFile" => "ask which file to open",
        else => "do this",
    };
    if (said.len == 0) return must(a.print("Couldn't {s}: {s}", .{ what, why }));
    return must(a.print("Couldn't {s}: {s} {s}", .{ what, why, said }));
}

/// Why a request failed with `Program.Missing`: the program is not there, by its name where the
/// model knows it, and another of its kind is chosen in the settings.
fn programMissing(a: Allocator, request: M.Request, program: ?[]const u8) []const u8 {
    const kind = switch (request) {
        .@"External.Open" => |open| switch (open) {
            .editor, .gitConfig => "editor",
            .terminal => "terminal",
            else => "program",
        },
        else => "program",
    };
    const name = program orelse "the program it opens with";
    return must(a.print("{s} is not there any more. Choose another {s} in the settings.", .{ name, kind }));
}

/// Whether `err` is a failure whose cause lasts, which `lastingFailure` words
/// (docs/adr/index.md#0165).
pub fn lasts(err: M.Error) bool {
    return switch (err) {
        .@"Git.Missing", .@"Repository.Locked", .@"Repository.Missing", .@"Remote.Failed", .@"Lfs.Missing" => true,
        else => false,
    };
}

/// What a failure whose cause lasts is about, as far as the call knows it.
pub const Lasting = struct {
    /// The working tree the command ran in.
    repository: ?[]const u8 = null,
    /// The remote it talked to: its name, or the URL a clone names.
    remote: ?Remote = null,
    /// The command that talked to the remote, where it is one.
    command: ?RemoteCommand = null,
    /// The branch a push or a deletion on the remote is of.
    branch: ?[]const u8 = null,

    pub const Remote = union(enum) { name: []const u8, url: []const u8 };

    /// A command that talks to a remote, which `Remote.Failed` is known by.
    pub const RemoteCommand = enum { fetch, push, clone, deletion, syncIssues };
};

/// Why an effect failed with `err`, one that `lasts` names: what is wrong, what ends it, and that
/// the same happens until then; then what git said, if `said` is not empty. `Remote.Failed` says
/// which command failed, with the remote and the branch it was of, and git's words as its cause:
/// why it failed is git's to say. The text is allocated in `a`.
pub fn lastingFailure(a: Allocator, err: M.Error, about: Lasting, said: []const u8) []const u8 {
    if (err == .@"Remote.Failed") return remoteFailure(a, about, said);
    const at = if (about.repository) |path| must(a.print(" at {s}", .{path})) else "";
    const why = switch (err) {
        .@"Git.Missing" => "Git can't be started: GitDesk finds no git it can run. Install git, then try " ++
            "again. Until git is there, everything that needs it fails this way.",
        .@"Repository.Locked" => must(a.print(
            "Another git program is changing the repository{s}: its git folder holds the file " ++
                "index.lock. Wait until it is done, then try again; if no git is running, delete " ++
                "index.lock. Until then, this fails each time.",
            .{at},
        )),
        // A Git LFS installed with Homebrew is on no search path an app opened from the Finder
        // has: the words name where GitDesk looks.
        .@"Lfs.Missing" => must(a.print(
            "Git LFS can't be started: the repository{s} needs it for the files it stores with " ++
                "Git LFS, and GitDesk finds no git-lfs on the search path it runs git with (PATH). " ++
                "Install Git LFS from git-lfs.com, or open GitDesk from a terminal whose PATH holds " ++
                "it, then try again. " ++
                "Until Git LFS is there, everything that needs it fails this way.",
            .{at},
        )),
        .@"Repository.Missing" => must(a.print(
            "The repository{s} is not there any more, or its folder holds no repository. Bring it " ++
                "back, or remove it from GitDesk. Until then, everything in it fails this way.",
            .{at},
        )),
        else => unreachable,
    };
    if (said.len == 0) return must(a.dupe(u8, why));
    return must(a.print("{s} {s}", .{ why, said }));
}

/// What git asked of a command that waited for an answer and was given up, as the cause of its
/// `Remote.Failed` says it after "Git said:" (ADR 0252), with the key and the question as their
/// dialogs show them, a key from `~` where it is in the person's folder `home`. The text is
/// allocated in `a`.
pub fn askedOf(a: Allocator, prompt: t.GitPrompt, home: ?[]const u8) []const u8 {
    return switch (prompt) {
        .credentials => |asked| if (asked.username) |name|
            must(a.print("it asked for the password of {s} on {s}, and nothing answered.", .{ name, asked.host }))
        else
            must(a.print("it asked for a username and a password for {s}, and nothing answered.", .{asked.host})),
        .passphrase => |asked| must(a.print(
            "it asked for the passphrase of the key {s}, and nothing answered.",
            .{questions.keyPath(a, asked.key, home)},
        )),
        .host => |asked| must(a.print(
            "it asked whether to trust the host {s}, whose {s} key has the fingerprint {s}, and nothing answered.",
            .{ asked.host, asked.keyType, asked.fingerprint },
        )),
        .other => |asked| must(a.print(
            "it asked \"{s}\", and nothing answered.",
            .{questions.gitQuestion(a, asked.text)},
        )),
    };
}

test "what nothing answered names the key and the question as their dialogs do" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings(
        "it asked for the passphrase of the key ~/.ssh/id_ed25519, and nothing answered.",
        askedOf(a, .{ .passphrase = .{ .key = "/Users/ada/.ssh/id_ed25519" } }, "/Users/ada"),
    );
    try expectEqualStrings(
        "it asked for the passphrase of the key /opt/keys/id_rsa, and nothing answered.",
        askedOf(a, .{ .passphrase = .{ .key = "/opt/keys/id_rsa" } }, "/Users/ada"),
    );
    const folder = "/Users/ada/keys/";
    const name: []const u8 = &@as([questions.ssh_key_path_max - folder.len]u8, @splat('k'));
    try expectEqualStrings(
        "it asked for the passphrase of the key ~/keys/" ++ name ++ "\u{2026}, and nothing answered.",
        askedOf(a, .{ .passphrase = .{ .key = folder ++ name } }, "/Users/ada"),
    );
    try expectEqualStrings(
        "it asked \"Verification code\nfor ada:\", and nothing answered.",
        askedOf(a, .{ .other = .{ .text = " Verification code\r\nfor ada: \r\n" } }, null),
    );
}

/// Why a command that talks to a remote failed: the command, and the remote it talked to as far as
/// `about` knows it, then "Git said:" and `said`, or that git said nothing of why.
fn remoteFailure(a: Allocator, about: Lasting, said: []const u8) []const u8 {
    const remote = remoteName(a, about.remote);
    const branch = about.branch orelse "the branch";
    const what = if (about.command) |command| switch (command) {
        .fetch => must(a.print("Fetching from {s}", .{remote})),
        .push => must(a.print("Pushing {s} to {s}", .{ branch, remote })),
        .clone => must(a.print("Cloning {s}", .{remote})),
        .deletion => must(a.print("Deleting {s} on its remote", .{branch})),
        .syncIssues => must(a.print("Syncing the issues with {s}", .{remote})),
    } else must(a.print("Talking to {s}", .{remote}));
    if (said.len == 0) return must(a.print("{s} failed, and git said nothing of why.", .{what}));
    return must(a.print("{s} failed. Git said: {s}", .{ what, said }));
}

/// The remote a failure names, within a sentence.
fn remoteName(a: Allocator, remote: ?Lasting.Remote) []const u8 {
    const known = remote orelse return "the remote";
    return switch (known) {
        .name => |name| must(a.print("the remote {s}", .{name})),
        .url => |url| must(a.print("the remote at {s}", .{url})),
    };
}

/// What a call of `op` is doing while it waits for `effect`, null while it
/// waits for a call of its subject: the `doing` of its entry in the event's
/// `running`, which a shell shows while the machine waits for it. `waiting` is the operation that
/// waits, whose patch a skip leaves out: a rebase's is a commit
/// (docs/adr/index.md#0181).
pub fn doing(op: M.Operation, effect: ?M.Effect, waiting: ?t.Operation) []const u8 {
    const waits_for = effect orelse return "Waiting for another operation\u{2026}";
    // The status read after the commands of an operation that changes the repository.
    if (waits_for == .@"Git.Status") switch (op) {
        .@"Op.LoadAppState",
        .@"Op.OpenWindow",
        .@"Op.AddLocalRepository",
        .@"Op.CreateRepository",
        .@"Op.CloneRepository",
        .@"Op.SwitchRepository",
        .@"Op.SwitchWorktree",
        .@"Op.ArriveInWorktree",
        .@"Op.LoadDiff",
        .@"Op.LoadHistory",
        .@"Op.LoadCompare",
        => {},
        else => return "Reading the changes\u{2026}",
    };
    // A fetch and a push sync the issues after them, and read them again last.
    switch (op) {
        .@"Op.Fetch", .@"Op.Push", .@"Op.ForcePush", .@"Op.PublishBranch" => switch (waits_for) {
            .@"Git.SyncIssues" => return "Syncing the issues\u{2026}",
            .@"Git.Issues" => return "Reading the issues\u{2026}",
            else => {},
        },
        else => {},
    }
    return switch (op) {
        .@"Op.Commit" => "Committing\u{2026}",
        .@"Op.AmendCommit" => "Amending the last commit\u{2026}",
        .@"Op.UndoCommit" => "Undoing the last commit\u{2026}",
        .@"Op.CompleteWelcome" => "Saving your name and email\u{2026}",
        .@"Op.LoadAppState" => "Starting\u{2026}",
        .@"Op.AddLocalRepository" => "Adding the repository\u{2026}",
        .@"Op.CreateRepository" => "Creating the repository\u{2026}",
        .@"Op.CloneRepository" => "Cloning\u{2026}",
        .@"Op.SwitchRepository", .@"Op.OpenWindow" => "Opening the repository\u{2026}",
        .@"Op.SaveWindows" => "Quitting\u{2026}",
        .@"Op.SwitchWorktree", .@"Op.ArriveInWorktree" => "Opening the worktree\u{2026}",
        .@"Op.AddWorktree" => "Adding the worktree\u{2026}",
        .@"Op.RemoveWorktree" => "Removing the worktree\u{2026}",
        .@"Op.UpdateSubmodule" => "Updating the submodule\u{2026}",
        .@"Op.AddSubmodule" => "Adding the submodule\u{2026}",
        .@"Op.RemoveSubmodule" => "Removing the submodule\u{2026}",
        .@"Op.RefreshStatus" => switch (waits_for) {
            .@"Git.Issues" => "Reading the issues\u{2026}",
            .@"Git.Reflog" => "Reading the reflog\u{2026}",
            else => "Reading the changes\u{2026}",
        },
        .@"Op.ShowReflog" => "Reading the reflog\u{2026}",
        .@"Op.ResetToEntry" => if (waits_for == .@"Git.Reflog")
            "Reading the reflog\u{2026}"
        else
            "Resetting to the entry\u{2026}",
        .@"Op.LoadDiff" => "Loading the diff\u{2026}",
        .@"Op.ShowBranch" => "Loading the history\u{2026}",
        .@"Op.SearchHistory" => "Searching the history\u{2026}",
        .@"Op.ShowFileHistory" => "Loading the file's history\u{2026}",
        .@"Op.ShowAuthorHistory" => "Loading the person's commits\u{2026}",
        .@"Op.Fetch", .@"Op.FetchRemote", .@"Op.FetchAllRemotes" => "Fetching\u{2026}",
        .@"Op.Pull" => "Pulling\u{2026}",
        .@"Op.Push", .@"Op.ForcePush" => "Pushing\u{2026}",
        .@"Op.PublishBranch" => "Publishing the branch\u{2026}",
        .@"Op.CheckoutBranch" => "Switching branches\u{2026}",
        // A switch that failed restores the changes it stashed (ADR 0218).
        .@"Op.StashAndCheckout" => if (waits_for == .@"Git.StashPop")
            "Restoring the stashed changes\u{2026}"
        else
            "Switching branches\u{2026}",
        .@"Op.Merge" => "Merging\u{2026}",
        .@"Op.Rebase" => "Rebasing\u{2026}",
        // docs/adr/index.md#0210
        .@"Op.StashAndRebase",
        .@"Op.StashAndReorder",
        .@"Op.StashAndSquash",
        .@"Op.StashAndEditMessage",
        .@"Op.StashAndAutosquash",
        .@"Op.StashAndRestack",
        => switch (waits_for) {
            .@"Git.StashPush" => "Stashing the changes\u{2026}",
            .@"Git.StashPop" => "Restoring the stashed changes\u{2026}",
            else => switch (op) {
                .@"Op.StashAndReorder" => "Reordering the commits\u{2026}",
                .@"Op.StashAndSquash" => "Squashing the commits\u{2026}",
                .@"Op.StashAndEditMessage" => "Editing the commit message\u{2026}",
                .@"Op.StashAndAutosquash" => "Folding in the fixup commits\u{2026}",
                .@"Op.StashAndRestack" => "Restacking\u{2026}",
                else => "Rebasing\u{2026}",
            },
        },
        .@"Op.StashAndPull" => switch (waits_for) {
            .@"Git.StashPush" => "Stashing the changes\u{2026}",
            .@"Git.StashPop" => "Restoring the stashed changes\u{2026}",
            else => "Pulling\u{2026}",
        },
        .@"Op.StashAndRevert" => switch (waits_for) {
            .@"Git.StashPush" => "Stashing the changes\u{2026}",
            .@"Git.StashPop" => "Restoring the stashed changes\u{2026}",
            else => "Reverting the commit\u{2026}",
        },
        .@"Op.CherryPick" => "Cherry-picking\u{2026}",
        .@"Op.CreateBranchAndCherryPick" => if (waits_for == .@"Git.Branch")
            "Creating the branch\u{2026}"
        else
            "Cherry-picking\u{2026}",
        .@"Op.SkipPatch" => if (waiting == .rebase) "Skipping the commit\u{2026}" else "Skipping the patch\u{2026}",
        .@"Op.StashAll" => "Stashing the changes\u{2026}",
        .@"Op.DiscardChanges" => "Discarding the changes\u{2026}",
        .@"Op.RemoveRepository" => "Removing the repository\u{2026}",
        .@"Op.LoadRepositorySettings" => "Reading the repository settings\u{2026}",
        .@"Op.ReadIssues", .@"Op.ReadArrivedIssues", .@"Op.ShowIssues" => "Reading the issues\u{2026}",
        .@"Op.ReadIssueCommits" => "Reading the commits of the issue\u{2026}",
        .@"Op.ReadHeadFiles" => "Reading the files\u{2026}",
        .@"Op.ShowFiles" => switch (waits_for) {
            .@"Git.FileContent" => "Reading the file\u{2026}",
            .@"Git.Blame" => "Reading the blame\u{2026}",
            else => "Reading the files\u{2026}",
        },
        .@"Op.ShowFile" => if (waits_for == .@"Git.Blame") "Reading the blame\u{2026}" else "Reading the file\u{2026}",
        .@"Op.ShowCommit" => if (waits_for == .@"Git.Log")
            "Searching the history\u{2026}"
        else
            "Loading the diff\u{2026}",
        // Each write reads the issues again after it.
        .@"Op.CreateIssue" => if (waits_for == .@"Git.Issues")
            "Reading the issues\u{2026}"
        else
            "Creating the issue\u{2026}",
        .@"Op.EditIssue" => if (waits_for == .@"Git.Issues")
            "Reading the issues\u{2026}"
        else
            "Changing the issue\u{2026}",
        .@"Op.EditWorkflowStates" => if (waits_for == .@"Git.Issues")
            "Reading the issues\u{2026}"
        else
            "Saving the columns\u{2026}",
        .@"Op.CommentOnIssue" => if (waits_for == .@"Git.Issues")
            "Reading the issues\u{2026}"
        else
            "Commenting\u{2026}",
        .@"Op.CloseIssue" => if (waits_for == .@"Git.Issues")
            "Reading the issues\u{2026}"
        else
            "Closing the issue\u{2026}",
        .@"Op.ReopenIssue" => if (waits_for == .@"Git.Issues")
            "Reading the issues\u{2026}"
        else
            "Reopening the issue\u{2026}",
        .@"Op.SyncIssues" => if (waits_for == .@"Git.Issues")
            "Reading the issues\u{2026}"
        else
            "Syncing the issues\u{2026}",
        .@"Op.SaveRepositorySettings" => if (waits_for == .@"Git.Push")
            "Publishing the branch\u{2026}"
        else
            "Saving the repository settings\u{2026}",
        .@"Op.SaveSettings", .@"Op.BeginRewrite", .@"Op.ConfirmAmend" => "Saving the settings\u{2026}",
        .@"Op.ListPrograms" => "Opening the settings\u{2026}",
        .@"Op.OpenExternal", .@"Op.OpenConflictExternally" => "Opening\u{2026}",
        .@"Op.OpenInDiffTool" => "Opening the diff tool\u{2026}",
        // The window waits while the tool is open, until it closes or the wait is cancelled.
        .@"Op.OpenInMergeTool" => if (waits_for == .@"Git.MergeTool")
            "Waiting for the merge tool to close\u{2026}"
        else
            "Reading the changes\u{2026}",
        .@"Op.OpenHelp" => "Opening the help\u{2026}",
        .@"Op.OpenLink" => "Opening the link\u{2026}",
        .@"Op.CopyToClipboard" => "Copying\u{2026}",
        .@"Op.CreateBranch" => "Creating the branch\u{2026}",
        .@"Op.RenameBranch" => "Renaming the branch\u{2026}",
        .@"Op.DeleteBranch" => "Deleting the branch\u{2026}",
        .@"Op.DeleteBranches" => "Deleting the branches\u{2026}",
        .@"Op.PinBranch" => "Pinning the branch\u{2026}",
        .@"Op.UnpinBranch" => "Unpinning the branch\u{2026}",
        .@"Op.SetParentBranch" => "Changing the parent branch\u{2026}",
        .@"Op.SetUpGitFlow" => "Setting up git-flow\u{2026}",
        .@"Op.StartGitFlowBranch" => "Starting the branch\u{2026}",
        .@"Op.FinishGitFlowBranch" => "Finishing the branch\u{2026}",
        .@"Op.AddRemote" => "Adding the remote\u{2026}",
        .@"Op.RenameRemote" => "Renaming the remote\u{2026}",
        .@"Op.EditRemoteUrl" => "Saving the URL\u{2026}",
        .@"Op.RemoveRemote" => "Removing the remote\u{2026}",
        .@"Op.IgnorePath" => "Adding to .gitignore\u{2026}",
        .@"Op.TrackWithLfs" => "Changing .gitattributes\u{2026}",
        .@"Op.RestoreStash" => "Restoring the stashed changes\u{2026}",
        .@"Op.RestoreStashFile" => "Restoring the file\u{2026}",
        .@"Op.DiscardStash" => "Discarding the stashed changes\u{2026}",
        .@"Op.ResolveConflictedFile" => "Resolving the file\u{2026}",
        .@"Op.ContinueOperation" => continuing(waiting),
        .@"Op.AbortOperation" => aborting(waiting),
        .@"Op.LoadCompare" => "Loading the comparison\u{2026}",
        .@"Op.PreviewMerge" => "Checking for conflicts\u{2026}",
        .@"Op.SaveDiffSettings", .@"Op.CompareImages" => "Saving the diff settings\u{2026}",
        .@"Op.SaveHistoryOptions" => "Saving the history's options\u{2026}",
        .@"Op.ResetToCommit" => "Resetting to the commit\u{2026}",
        .@"Op.CheckoutCommit" => "Checking out the commit\u{2026}",
        .@"Op.RevertCommit" => "Reverting the commit\u{2026}",
        .@"Op.ReorderCommits" => "Reordering the commits\u{2026}",
        .@"Op.SquashCommits" => "Squashing the commits\u{2026}",
        .@"Op.EditCommitMessage" => "Editing the commit message\u{2026}",
        .@"Op.CommitFixup" => "Committing\u{2026}",
        .@"Op.Autosquash" => "Folding in the fixup commits\u{2026}",
        .@"Op.Restack" => "Restacking\u{2026}",
        .@"Op.CreateTag" => "Creating the tag\u{2026}",
        .@"Op.DeleteTag" => "Deleting the tag\u{2026}",
        .@"Op.ExportArchive" => "Exporting the files\u{2026}",
        .@"Op.SavePatch" => "Saving the patch\u{2026}",
        .@"Op.CreatePatch" => "Creating the patch\u{2026}",
        .@"Op.ApplyPatch" => "Applying the patch\u{2026}",
        .@"Op.LoadHistory" => "Loading the history\u{2026}",
        .@"Op.OpenFromOutside" => "Opening\u{2026}",
        .@"Op.Arrive" => "Loading the history\u{2026}",
        .@"Op.InstallCommandLineTool" => "Installing the command line tool\u{2026}",
        .@"Op.SetRepositoryAlias" => "Saving the alias\u{2026}",
        .@"Op.RemoveAlias" => "Removing the alias\u{2026}",
        // An operation without effects ends in the message that starts it: it never waits for one.
        .@"Op.ApplySetting",
        .@"Op.ShowSettingsPane",
        .@"Op.ToggleSidebarSection",
        .@"Op.SelectTemplate",
        .@"Op.SelectCustomTool",
        .@"Op.EditTemplates",
        .@"Op.SelectGroup",
        .@"Op.EditGroups",
        .@"Op.PickCommitTemplate",
        .@"Op.ToggleDontShowAgain",
        .@"Op.ToggleReviewPick",
        .@"Op.BeginAmend",
        .@"Op.StopAmend",
        .@"Op.ShowCompareTab",
        .@"Op.ShowDescription",
        .@"Op.SelectDiffText",
        .@"Op.UpdatePartialSelection",
        .@"Op.FilterChanges",
        .@"Op.FilterRepositories",
        .@"Op.FilterCompareBranches",
        .@"Op.Complete",
        .@"Op.SetCommitOption",
        .@"Op.SetMergeStrategy",
        .@"Op.BeginReorder",
        .@"Op.MoveReorderPlace",
        .@"Op.StopReorder",
        .@"Op.ShowHistory",
        .@"Op.CompareToBranch",
        .@"Op.SelectIssue",
        .@"Op.FilterIssues",
        .@"Op.EditColumns",
        .@"Op.EditIssueText",
        => unreachable,
    };
}

/// What continuing `waiting`, the operation that waits, is doing.
fn continuing(waiting: ?t.Operation) []const u8 {
    return switch (waiting orelse return "Continuing\u{2026}") {
        inline else => |op| if (comptime operationWords(op)) |words|
            "Continuing " ++ words.object ++ "\u{2026}"
        else
            "Continuing\u{2026}",
    };
}

/// What aborting `waiting`, the operation that waits, is doing.
fn aborting(waiting: ?t.Operation) []const u8 {
    return switch (waiting orelse return "Aborting\u{2026}") {
        inline else => |op| if (comptime operationWords(op)) |words|
            "Aborting " ++ words.object ++ "\u{2026}"
        else
            "Aborting\u{2026}",
    };
}

test "a notice says what failed in the app's words, and why if it is known" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Couldn't load the diff: unreadable", notice(a, .@"Op.LoadDiff", "unreadable"));
    try std.testing.expectEqualStrings("Couldn't fetch", notice(a, .@"Op.Fetch", ""));
    try std.testing.expectEqualStrings("Something went wrong: no", notice(a, .@"Op.SetCommitOption", "no"));
}

test "a failure of the platform says what couldn't be done, why, and what the platform said" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    const shown: M.Request = .{ .@"External.Open" = .{ .fileManager = "/r/demo/notes.txt" } };
    try expectEqualStrings(
        "Couldn't show /r/demo/notes.txt: it is not there any more.",
        shellFailure(a, .@"Path.Missing", shown, null, ""),
    );
    const copy: M.Request = .{ .@"Clipboard.Copy" = .{ .text = "main" } };
    try expectEqualStrings(
        "Couldn't copy to the clipboard: the system didn't do it. The pasteboard is locked.",
        shellFailure(a, .@"Shell.Refused", copy, null, "The pasteboard is locked."),
    );
    const help: M.Request = .{ .@"External.Open" = .{ .web = "https://github.com/brodo/GitDesk" } };
    try expectEqualStrings(
        "Couldn't open https://github.com/brodo/GitDesk: this version of GitDesk can't do it.",
        shellFailure(a, .@"Shell.Unsupported", help, null, ""),
    );
    // The editor or the terminal the settings name, by its name (ADR 0207).
    const zed: M.Request = .{ .@"External.Open" = .{ .editor = .{ .path = "/r/demo", .program = "dev.zed.Zed" } } };
    try expectEqualStrings(
        "Couldn't open /r/demo in Zed: Zed is not there any more. Choose another editor in the settings.",
        shellFailure(a, .@"Program.Missing", zed, "Zed", ""),
    );
    const config: M.Request = .{ .@"External.Open" = .{ .gitConfig = .{} } };
    try expectEqualStrings("Couldn't open git's config file: it is not there any more.", shellFailure(
        a,
        .@"Path.Missing",
        config,
        null,
        "",
    ));
}

test "a git too old is named by its path and version, beside the version GitDesk needs" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found: t.GitVersion = .{ .program = "/usr/bin/git", .version = .{ .major = 2, .minor = 34, .patch = 1 } };
    try std.testing.expectEqualStrings(
        "The git at /usr/bin/git is version 2.34.1, and GitDesk needs git 2.38.0 or newer. " ++
            "Update git, then try again.",
        gitTooOld(arena.allocator(), found, core.oldest_git),
    );
}

test "what a call is doing is its operation's, its status read's, or the wait for its subject" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Committing\u{2026}", doing(.@"Op.Commit", .@"Git.Add", null));
    try expectEqualStrings("Reading the changes\u{2026}", doing(.@"Op.Commit", .@"Git.Status", null));
    try expectEqualStrings("Starting\u{2026}", doing(.@"Op.LoadAppState", .@"Git.Status", null));
    try expectEqualStrings("Waiting for another operation\u{2026}", doing(.@"Op.Fetch", null, null));
    try expectEqualStrings("Skipping the patch\u{2026}", doing(.@"Op.SkipPatch", .@"Git.Skip", .am));
    try expectEqualStrings("Skipping the commit\u{2026}", doing(.@"Op.SkipPatch", .@"Git.Skip", .rebase));
}

// `doing` switches over every operation, so each has words; this runs each one with effects at
// each of them, beside each operation that may wait, so none reaches the arm of the operations
// without effects, and each says it as something going on.
test "every operation with effects says what it does at each of them, as something going on" {
    @setEvalBranchQuota(100_000);
    const waiting = [_]?t.Operation{null} ++ comptime std.enums.values(t.Operation)[0..].*;
    inline for (comptime std.enums.values(M.Operation)) |op| {
        inline for (@typeInfo(M.EffectOf(op)).@"enum".field_names) |name| {
            for (waiting) |w| {
                const said = doing(op, @field(M.Effect, name), w);
                try std.testing.expect(std.mem.endsWith(u8, said, "\u{2026}"));
            }
        }
    }
}

test "a command that talks to a remote and fails says which, and gives git's words as its cause" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    const failed: M.Error = .@"Remote.Failed";
    const origin: Lasting.Remote = .{ .name = "origin" };
    try expectEqualStrings(
        "Fetching from the remote origin failed. Git said: fatal: Could not resolve host",
        lastingFailure(a, failed, .{ .remote = origin, .command = .fetch }, "fatal: Could not resolve host"),
    );
    try expectEqualStrings(
        "Pushing feature to the remote origin failed. Git said: denied",
        lastingFailure(a, failed, .{ .remote = origin, .command = .push, .branch = "feature" }, "denied"),
    );
    try expectEqualStrings(
        "Pushing feature to the remote failed. Git said: denied",
        lastingFailure(a, failed, .{ .command = .push, .branch = "feature" }, "denied"),
    );
    const url: Lasting.Remote = .{ .url = "https://example.com/ada/engine.git" };
    try expectEqualStrings(
        "Cloning the remote at https://example.com/ada/engine.git failed. Git said: fatal: repository " ++
            "'nota' does not exist",
        lastingFailure(a, failed, .{ .remote = url, .command = .clone }, "fatal: repository 'nota' does not exist"),
    );
    try expectEqualStrings(
        "Deleting feature on its remote failed. Git said: ! [remote rejected] feature (deletion prohibited)",
        lastingFailure(a, failed, .{ .command = .deletion, .branch = "feature" }, "! [remote rejected] feature " ++
            "(deletion prohibited)"),
    );
    try expectEqualStrings(
        "Fetching from the remote failed, and git said nothing of why.",
        lastingFailure(a, failed, .{ .command = .fetch }, ""),
    );
}
