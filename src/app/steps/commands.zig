//! The command table: what each operation asks for, in its order, beside the
//! status that ends it. Which of them comes next, and what follows a step that
//! ended or failed, is the order's (steps.zig); each command is made from
//! `call.request`, which `prepare` made once (requests.zig), and from what the
//! call kept on the way (`Kept`).

const std = @import("std");
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const core = @import("../../app.zig");
const outside = @import("../outside.zig");
const M = core.M;
const t = core.t;
const Rt = core.Rt;
const must = uim.must;
const Always = uim.Always;

/// What a call of an operation with effects keeps between its steps.
const Kept = gitdesk.Kept;

/// Whether a call of `op` can ask the person now (ADR 0251): one of an operation that asks, made
/// by the person in a window that showed a view, that doesn't stop. A task's call, a concurrent
/// one and one of no window ask nothing, and git gets no helper for them (`FetchRequest.mayAsk`).
pub fn canAsk(comptime op: M.Operation, call: Rt.StepCall(op)) bool {
    if (comptime !M.asks(op)) return false;
    return call.task == null and call.mode != .concurrent and call.window != null and !call.stopping and
        call.stack.len != 0;
}

/// The `i`-th command of a call of `op`, beside the status that ends it;
/// null once there are no more.
pub fn command(comptime op: M.Operation, call: Rt.StepCall(op), i: u32) ?M.Next(op) {
    const N = M.Next(op);
    const r = call.request;
    const kept = call.kept;
    // git may ask the person only where the call can (ADR 0252).
    const may_ask = canAsk(op, call);
    // The prompt the call turns off first, if its confirmation said so (ADR 0119).
    const off: ?N = if (comptime @hasField(N, "State.PromptOff"))
        (if (kept.prompt_off) |prompt| .{ .@"State.PromptOff" = .{ .prompt = prompt } } else null)
    else
        null;
    // What `prepare` hands (requests.zig): a commit that keeps the index of an operation that waits
    // picks no lines, and a discard of lines has lines to take back.
    if (comptime op == .@"Op.Commit" or op == .@"Op.AmendCommit" or op == .@"Op.CommitFixup") {
        Always.at(.no_lines_picked_while_an_operation_waits, !r.keepIndex or r.lines.len == 0);
    }
    if (comptime op == .@"Op.DiscardChanges") switch (r) {
        .lines => |file| Always.at(.discard_of_some_lines_takes_lines_back, file.hunks.len != 0),
        .all, .file => {},
    };
    const steps: []const ?N = switch (op) {
        // git's version first: an older git than GitDesk runs with ends the start (ADR 0162).
        .@"Op.LoadAppState" => &.{ .@"Git.Version", .@"State.Read", .@"Git.Identity" },
        // The status of what the window opens is read first (`status`), and saved once it was.
        .@"Op.OpenWindow" => &.{},
        .@"Op.SaveWindows" => &.{.{ .@"State.Windows" = r }},
        .@"Op.CompleteWelcome" => &.{
            if (r.name.len != 0) .{ .@"Git.SetGlobalConfig" = .{ .key = .userName, .value = r.name } } else null,
            if (r.email.len != 0) .{ .@"Git.SetGlobalConfig" = .{ .key = .userEmail, .value = r.email } } else null,
            .@"State.Welcomed",
        },
        // What waits of git's global config, then the settings, where any waits (ADR 0260).
        .@"Op.SaveSettings" => &.{
            if (r.name) |name| .{ .@"Git.SetGlobalConfig" = .{ .key = .userName, .value = name } } else null,
            if (r.email) |email| .{ .@"Git.SetGlobalConfig" = .{ .key = .userEmail, .value = email } } else null,
            if (r.defaultBranch) |branch|
                .{ .@"Git.SetGlobalConfig" = .{ .key = .initDefaultBranch, .value = branch } }
            else
                null,
            if (r.signCommits) |on| global(.commitGpgSign, if (on) "true" else "false") else null,
            if (r.signTags) |on| global(.tagGpgSign, if (on) "true" else "false") else null,
            // The key, then its kind, each unset for none.
            if (r.signingKey) |pick| global(.userSigningKey, if (pick.key) |key| key.id else "") else null,
            if (r.signingKey) |pick| global(.gpgFormat, if (pick.key) |key| @tagName(key.format) else "") else null,
            // The file of the allowed signers, unset where it is emptied.
            if (r.allowedSigners) |path| global(.gpgSshAllowedSignersFile, path) else null,
            if (r.repositoryGroups) |groups| .{ .@"State.RepositoryGroups" = groups } else null,
            if (r.settings) |settings| .{ .@"State.Settings" = settings } else null,
        },
        // The tools first: the shell's read of the programs ends the call.
        .@"Op.ListPrograms" => &.{ .@"Git.SigningKeys", .@"Git.CompareTools", .@"External.Programs" },
        .@"Op.OpenInDiffTool" => &.{.{ .@"Git.DiffTool" = r }},
        .@"Op.OpenExternal", .@"Op.OpenConflictExternally", .@"Op.OpenHelp", .@"Op.OpenLink" => &.{.{
            .@"External.Open" = r,
        }},
        .@"Op.CopyToClipboard" => &.{.{ .@"Clipboard.Copy" = r }},
        // What the folder of a request from outside GitDesk holds; a clone looks for nothing
        // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        .@"Op.OpenFromOutside" => &.{if (outside.locateOf(r)) |look| .{ .@"Git.Locate" = look } else null},
        .@"Op.InstallCommandLineTool" => &.{.{ .@"CommandLineTool.Install" = r }},
        // Its steps are its own (app/arrival.zig).
        .@"Op.Arrive" => &.{},

        // ---- repositories ----
        // git init, then a README, a .gitignore and a license if the form asks for them, and a first
        // commit of those (docs/adr/index.md#0120).
        .@"Op.CreateRepository" => &.{
            .{ .@"Git.Init" = .{ .path = r.path } },
            // Its text is made once it is the command asked (`made`).
            if (r.readme) .{ .@"File.Write" = .{ .path = readme_path, .text = "" } } else null,
            if (r.gitIgnore) |ignored| .{ .@"File.Write" = .{ .path = ".gitignore", .text = ignored } } else null,
            if (r.license) |license| .{ .@"File.Write" = .{ .path = "LICENSE", .text = license } } else null,
            if (firstFiles(r)) |paths| .{ .@"Git.Add" = .{ .paths = paths } } else null,
            if (firstFiles(r) != null) .{ .@"Git.Commit" = .{
                .summary = "Initial commit",
                .description = "",
                .amend = false,
                .allowEmpty = false,
                .options = &.{},
            } } else null,
        },
        // The folder may be inside the working tree: git says where its top is.
        .@"Op.AddLocalRepository" => &.{.{ .@"Git.TopLevel" = .{ .path = r.path } }},
        .@"Op.CloneRepository" => &.{.{ .@"Git.Clone" = .{ .source = r.source, .path = r.path, .mayAsk = may_ask } }},
        // The status of what opens is read first, and the saved state names it once it was (ADR 0138).
        .@"Op.SwitchRepository", .@"Op.SwitchWorktree", .@"Op.ArriveInWorktree" => &.{},
        // The folder goes to the trash first: one that stays keeps the repository in the list
        // (docs/adr/index.md#0122).
        .@"Op.RemoveRepository" => &.{
            off,
            if (r.moveToTrash) .{ .@"Folder.Trash" = .{ .path = r.repository } } else null,
            // Another than the window's is forgotten at once, and the window's status read after;
            // the window's own once its folder is in the trash, and the window shows none.
            if (kept.saved != null) .{ .@"State.Forget" = .{ .repository = r.repository } } else null,
        },
        .@"Op.SetRepositoryAlias" => &.{.{ .@"State.Rename" = .{ .repository = r.repository, .alias = r.alias } }},
        // Saved with no alias, the repository is named by the last part of its path (ADR 0172).
        .@"Op.RemoveAlias" => &.{.{ .@"State.Rename" = .{ .repository = r.repository } }},
        .@"Op.SaveDiffSettings", .@"Op.CompareImages" => &.{.{ .@"State.ShowDiffs" = r }},
        .@"Op.SaveHistoryOptions" => &.{.{ .@"State.HistoryOptions" = r }},
        .@"Op.LoadRepositorySettings" => &.{ .@"Git.SigningKeys", .@"Git.RepositorySettings" },
        .@"Op.ReadIssues", .@"Op.ReadArrivedIssues", .@"Op.ShowIssues" => &.{.@"Git.Issues"},
        .@"Op.ShowReflog" => &.{.@"Git.Reflog"},
        // The commits related to the issue selected; one of them, the page of the search that
        // lists it where the history loaded doesn't, then its diff.
        .@"Op.ReadIssueCommits" => &.{.{ .@"Git.IssueCommits" = r }},
        // The tree of the area Files, and the file selected with it; a file of it.
        .@"Op.ShowFiles" => &.{
            .{ .@"Git.Files" = .{ .rev = r.rev } },
            if (r.path) |path| .{ .@"Git.FileContent" = .{ .rev = r.rev, .path = path } } else null,
            if (r.path) |path| .{ .@"Git.Blame" = .{ .rev = r.rev, .path = path } } else null,
        },
        .@"Op.ShowFile" => &.{ .{ .@"Git.FileContent" = r }, .{ .@"Git.Blame" = r } },
        // HEAD's files, which an issue's text completes and refers to.
        .@"Op.ReadHeadFiles" => &.{.{ .@"Git.Files" = .{ .rev = "HEAD" } }},
        .@"Op.ShowCommit" => &.{
            if (r.page) |page| .{ .@"Git.Log" = page } else null,
            .{ .@"Git.Diff" = r.diff },
        },
        // The write, then the issues read again (docs/adr/0286-issues-are-an-area-of-the-window.md).
        .@"Op.CreateIssue" => &.{ .{ .@"Git.CreateIssue" = r }, .@"Git.Issues" },
        .@"Op.EditIssue",
        .@"Op.CommentOnIssue",
        .@"Op.CloseIssue",
        .@"Op.ReopenIssue",
        => &.{ .{ .@"Git.EditIssue" = r }, .@"Git.Issues" },
        // The write of `.gitissuez`, a file of the working tree: its status follows, and the issues
        // are read after it (`issuesAgain` of steps.zig).
        .@"Op.EditWorkflowStates" => &.{.{ .@"Git.EditWorkflowStates" = r }},
        // The sync, asking where the call can, then the issues read again.
        .@"Op.SyncIssues" => &.{ .{ .@"Git.SyncIssues" = .{ .branch = r.branch, .mayAsk = may_ask } }, .@"Git.Issues" },
        // What changed, then the branch published to the remote just set
        // (docs/adr/index.md#0121).
        .@"Op.SaveRepositorySettings" => &.{
            if (r.removeRemote) .{ .@"Git.RemoveRemote" = .{ .remote = "origin" } } else null,
            if (r.remoteUrl) |url| .{ .@"Git.SetRemote" = .{ .remote = "origin", .remoteUrl = url } } else null,
            if (r.ignored) |ignored| .{ .@"File.Write" = .{ .path = ".gitignore", .text = ignored } } else null,
            if (r.localConfig) |config| .{ .@"Git.SetLocalConfig" = config } else null,
            if (r.localSigning) |config| .{ .@"Git.SetLocalSigning" = config } else null,
            if (r.publish) |branch| .{ .@"Git.Push" = .{
                .branch = branch,
                .kind = .plain,
                .tags = kept.tags_waiting,
                .mayAsk = may_ask,
            } } else null,
            tagsSaved(op, kept),
        },
        .@"Op.AddWorktree" => &.{.{ .@"Git.WorktreeAdd" = r }},
        .@"Op.RemoveWorktree" => &.{ off, .{ .@"Git.WorktreeRemove" = r } },
        .@"Op.UpdateSubmodule" => &.{.{ .@"Git.SubmoduleUpdate" = .{ .path = r.path, .mayAsk = may_ask } }},
        .@"Op.AddSubmodule" => &.{.{ .@"Git.SubmoduleAdd" = .{ .url = r.url, .path = r.path, .mayAsk = may_ask } }},
        .@"Op.RemoveSubmodule" => &.{.{ .@"Git.SubmoduleRemove" = r }},

        // ---- the remote ----
        // A fetch that went through syncs the issues with its remote too.
        .@"Op.Fetch" => &.{
            .{ .@"Git.Fetch" = .{ .branch = r.branch, .mayAsk = may_ask } },
            issuesSynced(op, call, may_ask),
        },
        // A fetch of one remote, and of every one, which sync no issues.
        .@"Op.FetchRemote" => &.{
            .{ .@"Git.Fetch" = .{ .branch = null, .remotes = .{ .named = r.remote }, .mayAsk = may_ask } },
        },
        .@"Op.FetchAllRemotes" => &.{.{ .@"Git.Fetch" = .{ .branch = null, .remotes = .all, .mayAsk = may_ask } }},
        // A pull fetches: one that went through syncs the issues too.
        .@"Op.Pull" => &.{
            .{ .@"Git.Pull" = .{ .branch = r.branch, .mayAsk = may_ask } },
            issuesSynced(op, call, may_ask),
        },
        // The changes are stashed, the branch pulled, and the changes restored, as before a rewrite:
        // a pull that fails, or stops at a conflict, ends the commands, and the stash stays
        // (docs/adr/index.md#0210); restored only where `Git.StashPush` made a stash (ADR 0218).
        // Once the changes are back, the issues are synced, as after a pull of its own.
        .@"Op.StashAndPull" => &.{
            .@"Git.StashPush",
            .{ .@"Git.Pull" = .{ .branch = r.branch, .mayAsk = may_ask } },
            popped(op, kept),
            issuesSynced(op, call, may_ask),
        },
        // A push names the tags that wait for it, and the saved state forgets them once it is done
        // (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
        // A push that went through syncs the issues with its remote too.
        .@"Op.Push" => &.{ pushOf(op, call, .plain, may_ask), tagsSaved(op, kept), issuesSynced(op, call, may_ask) },
        .@"Op.ForcePush" => &.{
            off,
            pushOf(op, call, .force, may_ask),
            tagsSaved(op, kept),
            issuesSynced(op, call, may_ask),
        },
        .@"Op.PublishBranch" => &.{
            pushOf(op, call, .plain, may_ask),
            tagsSaved(op, kept),
            issuesSynced(op, call, may_ask),
        },
        .@"Op.AddRemote", .@"Op.EditRemoteUrl" => &.{.{ .@"Git.SetRemote" = r }},
        .@"Op.RenameRemote" => &.{.{ .@"Git.RenameRemote" = r }},
        .@"Op.RemoveRemote" => &.{.{ .@"Git.RemoveRemote" = r }},

        // ---- branches and conflicts ----
        .@"Op.CreateBranch" => &.{.{ .@"Git.Branch" = r }},
        .@"Op.CheckoutBranch" => &.{.{ .@"Git.Switch" = r }},
        .@"Op.StashAndCheckout" => &.{ .@"Git.StashPush", .{ .@"Git.Switch" = r } },
        // A branch pinned keeps its pin on its new name, and a branch deleted loses it, once git's
        // command is done (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
        .@"Op.RenameBranch" => &.{ .{ .@"Git.BranchRename" = r }, pinsSaved(op, kept) },
        .@"Op.DeleteBranch" => &.{
            .{ .@"Git.BranchDelete" = .{
                .branch = r.branch,
                .deleteRemote = r.deleteRemote,
                .mayAsk = may_ask and r.deleteRemote,
            } },
            pinsSaved(op, kept),
        },
        .@"Op.PinBranch", .@"Op.UnpinBranch" => &.{pinsSaved(op, kept)},
        .@"Op.SetParentBranch" => &.{.{ .@"Git.SetParent" = r }},
        .@"Op.SetUpGitFlow" => &.{.{ .@"Git.SetUpGitFlow" = r }},
        .@"Op.StartGitFlowBranch" => &.{.{ .@"Git.Branch" = r }},
        .@"Op.FinishGitFlowBranch" => &.{.{ .@"Git.FinishGitFlowBranch" = r }},
        // A deletion of each branch the review picked, then the pins (docs/decisions.md).
        .@"Op.DeleteBranches" => {
            if (i < r.branches.len) {
                return .{ .@"Git.BranchDelete" = .{ .branch = r.branches[i], .deleteRemote = false } };
            }
            if (i == r.branches.len) if (pinsSaved(op, kept)) |saved| return saved;
            return null;
        },
        .@"Op.Merge" => &.{.{ .@"Git.Merge" = r }},
        .@"Op.PreviewMerge" => &.{.{ .@"Git.MergeTree" = r }},
        .@"Op.Rebase" => &.{.{ .@"Git.Rebase" = r }},
        .@"Op.CherryPick" => &.{.{ .@"Git.CherryPick" = r }},
        .@"Op.CreateBranchAndCherryPick" => &.{ .{ .@"Git.Branch" = r.create }, .{ .@"Git.CherryPick" = r.pick } },
        .@"Op.ResolveConflictedFile" => &.{.{ .@"Git.ResolveFile" = r }},
        .@"Op.OpenInMergeTool" => &.{.{ .@"Git.MergeTool" = r }},
        .@"Op.ContinueOperation" => &.{.@"Git.Continue"},
        .@"Op.SkipPatch" => &.{.@"Git.Skip"},
        .@"Op.AbortOperation" => &.{.@"Git.Abort"},

        // ---- the working tree and commits ----
        .@"Op.LoadDiff" => &.{.{ .@"Git.Diff" = r }},
        .@"Op.RefreshStatus" => &.{},
        .@"Op.LoadCompare" => &.{.{ .@"Git.Compare" = .{ .branch = r.branch.? } }},
        .@"Op.LoadHistory",
        .@"Op.ShowBranch",
        .@"Op.SearchHistory",
        .@"Op.ShowFileHistory",
        .@"Op.ShowAuthorHistory",
        => &.{.{ .@"Git.Log" = r }},
        // The index is set back to the last commit, the files are added to it, and the lines of
        // those included in part; while the status names an operation, the index holds its result
        // and is kept. A `fixup!` or a `squash!` is committed so too.
        .@"Op.Commit", .@"Op.AmendCommit", .@"Op.CommitFixup" => &.{
            off,
            if (!r.keepIndex) .{ .@"Git.ResetIndex" = .{} } else null,
            if (r.paths.len != 0) .{ .@"Git.Add" = .{ .paths = r.paths } } else null,
            if (r.lines.len != 0) .{ .@"Git.Apply" = .{ .files = r.lines, .action = .stage } } else null,
            .{ .@"Git.Commit" = .{
                .summary = r.summary,
                .description = r.description,
                .amend = op == .@"Op.AmendCommit",
                .allowEmpty = r.allowEmpty,
                .options = r.options,
                .fixup = r.fixup,
            } },
        },
        // All changes, or those of one file: it leaves the index as the last commit has it, and
        // the working tree follows, from the last commit or by deleting a file it doesn't have.
        // Lines of a file are taken back out of the working tree, and the index stays.
        .@"Op.DiscardChanges" => switch (r) {
            .all => &.{ off, .@"Git.ResetHard", .{ .@"Git.Clean" = .{} } },
            .file => |file| &.{
                off,
                .{ .@"Git.ResetIndex" = .{ .path = file.path } },
                if (file.committed)
                    .{ .@"Git.RestoreFile" = .{ .path = file.path } }
                else
                    .{ .@"Git.Clean" = .{ .path = file.path } },
            },
            // The list of the one file is made once it is the command asked (`made`).
            .lines => &.{ off, .{ .@"Git.Apply" = .{ .files = &.{}, .action = .discard } } },
        },
        .@"Op.IgnorePath" => &.{.{ .@"File.AppendLine" = .{ .path = ".gitignore", .line = r.pattern } }},
        .@"Op.TrackWithLfs" => &.{.{ .@"Git.LfsTrack" = r }},
        // Back to HEAD's parent, or, for the first commit, which has none, the branch without a
        // commit (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md).
        .@"Op.UndoCommit" => &.{
            off,
            if (r.first) |sha| .{ .@"Git.UndoFirstCommit" = .{ .sha = sha } } else .@"Git.ResetSoft",
        },
        // Every change, or the one file of a changed file's menu, or the files checked
        // (docs/decisions.md).
        .@"Op.StashAll" => &.{
            if (r.paths) |paths| .{ .@"Git.StashFiles" = .{ .paths = paths } } else .@"Git.StashPush",
        },
        .@"Op.RestoreStash" => &.{.@"Git.StashPop"},
        .@"Op.RestoreStashFile" => &.{.{ .@"Git.StashRestoreFile" = r }},
        .@"Op.DiscardStash" => &.{ off, .@"Git.StashDrop" },
        // The box of the warning of a force push, and nothing else (ADR 0119).
        .@"Op.BeginRewrite", .@"Op.ConfirmAmend" => &.{off},
        .@"Op.ResetToCommit" => &.{.{ .@"Git.ResetMixed" = r }},
        .@"Op.ResetToEntry" => &.{.{ .@"Git.ResetKeep" = r }},
        .@"Op.CheckoutCommit" => &.{ off, .{ .@"Git.CheckoutDetached" = r } },
        .@"Op.RevertCommit" => &.{.{ .@"Git.Revert" = r }},
        .@"Op.ReorderCommits" => &.{.{ .@"Git.Reorder" = r }},
        .@"Op.SquashCommits" => &.{.{ .@"Git.Squash" = r }},
        .@"Op.EditCommitMessage" => &.{.{ .@"Git.Reword" = r }},
        .@"Op.Autosquash" => &.{.{ .@"Git.Autosquash" = r }},
        .@"Op.Restack" => &.{.{ .@"Git.Restack" = r }},
        // The changes are stashed, the branch written again, and the changes restored: a rewrite
        // that fails, or stops at a conflict, ends the commands, and the stash stays
        // (docs/adr/index.md#0210); restored only where `Git.StashPush` made a stash (ADR 0218).
        .@"Op.StashAndRebase" => &.{ .@"Git.StashPush", .{ .@"Git.Rebase" = r }, popped(op, kept) },
        .@"Op.StashAndReorder" => &.{ .@"Git.StashPush", .{ .@"Git.Reorder" = r }, popped(op, kept) },
        .@"Op.StashAndSquash" => &.{ .@"Git.StashPush", .{ .@"Git.Squash" = r }, popped(op, kept) },
        .@"Op.StashAndEditMessage" => &.{ .@"Git.StashPush", .{ .@"Git.Reword" = r }, popped(op, kept) },
        .@"Op.StashAndAutosquash" => &.{ .@"Git.StashPush", .{ .@"Git.Autosquash" = r }, popped(op, kept) },
        .@"Op.StashAndRestack" => &.{ .@"Git.StashPush", .{ .@"Git.Restack" = r }, popped(op, kept) },
        .@"Op.StashAndRevert" => &.{ .@"Git.StashPush", .{ .@"Git.Revert" = r }, popped(op, kept) },
        // The place the person picks first, then the file written there.
        .@"Op.ExportArchive" => &.{
            .{ .@"External.SaveAs" = r.save },
            if (kept.saved_to) |path| .{ .@"Git.Archive" = .{ .rev = r.rev, .path = path } } else null,
        },
        .@"Op.SavePatch" => &.{
            .{ .@"External.SaveAs" = r.save },
            if (kept.saved_to) |path| .{ .@"Git.FormatPatch" = .{ .shas = r.shas, .path = path } } else null,
        },
        .@"Op.CreatePatch" => &.{
            .{ .@"External.SaveAs" = r.save },
            if (kept.saved_to) |path| .{ .@"Git.ChangesPatch" = .{
                .paths = r.paths,
                .lines = r.lines,
                .path = path,
            } } else null,
        },
        // The file the person picks first, then the patch it holds applied.
        .@"Op.ApplyPatch" => &.{
            .{ .@"External.PickFile" = r },
            if (kept.picked) |path| .{ .@"Git.ApplyPatch" = .{ .path = path } } else null,
        },
        .@"Op.CreateTag" => &.{ .{ .@"Git.Tag" = r }, tagsSaved(op, kept) },
        .@"Op.DeleteTag" => &.{ .{ .@"Git.TagDelete" = r }, tagsSaved(op, kept) },
        // The app core does these itself.
        .@"Op.SelectDiffText",
        .@"Op.UpdatePartialSelection",
        .@"Op.FilterChanges",
        .@"Op.FilterRepositories",
        .@"Op.FilterCompareBranches",
        .@"Op.Complete",
        .@"Op.SetCommitOption",
        .@"Op.SetMergeStrategy",
        .@"Op.ShowCompareTab",
        .@"Op.ShowDescription",
        .@"Op.BeginAmend",
        .@"Op.StopAmend",
        .@"Op.BeginReorder",
        .@"Op.MoveReorderPlace",
        .@"Op.StopReorder",
        .@"Op.ShowHistory",
        .@"Op.CompareToBranch",
        .@"Op.SelectIssue",
        .@"Op.FilterIssues",
        .@"Op.EditColumns",
        .@"Op.EditIssueText",
        .@"Op.ToggleDontShowAgain",
        .@"Op.ToggleReviewPick",
        .@"Op.ApplySetting",
        .@"Op.ShowSettingsPane",
        .@"Op.ToggleSidebarSection",
        .@"Op.SelectTemplate",
        .@"Op.SelectCustomTool",
        .@"Op.EditTemplates",
        .@"Op.SelectGroup",
        .@"Op.EditGroups",
        .@"Op.PickCommitTemplate",
        => &.{},
    };
    var at: u32 = 0;
    for (steps) |maybe| if (maybe) |s| {
        if (at == i) return made(op, call, s);
        at += 1;
    };
    // A commit made closes the open issues its message closes, one after another, each with the
    // commit HEAD names as its `Fixed-By` (docs/decisions.md).
    if (comptime op == .@"Op.Commit") {
        if (i - at < r.closes.len) return .{ .@"Git.EditIssue" = .{
            .issue = r.closes[i - at],
            .change = .closedByHead,
        } };
        at += @intCast(r.closes.len);
    }
    // A call asks for its commands in their order, each once: it is past the last, and no further.
    Always.at(.commands_asked_in_order_once_each, i == at);
    return null;
}

/// The command `s` of the table, the one asked, with what the table names it by and doesn't
/// make, since it is asked for once and the table is made for each command asked: the text of the
/// README of a new repository, and the list of the one file whose lines a discard takes back.
fn made(comptime op: M.Operation, call: Rt.StepCall(op), s: M.Next(op)) M.Next(op) {
    var command_asked = s;
    switch (op) {
        .@"Op.CreateRepository" => if (command_asked == .@"File.Write") {
            const write = &command_asked.@"File.Write";
            if (std.mem.eql(u8, write.path, readme_path)) write.text = readme(op, call, call.request);
        },
        .@"Op.DiscardChanges" => if (command_asked == .@"Git.Apply") {
            command_asked.@"Git.Apply".files = must(call.keep.dupe(t.FilePatch, &.{call.request.lines}));
        },
        else => {},
    }
    return command_asked;
}

/// The path of the README of a new repository, by which `made` knows the command that writes it.
const readme_path = "README.md";

/// The step of a save of the settings that writes `value` to `key` of git's global config.
fn global(key: t.ConfigKey, value: []const u8) M.Next(.@"Op.SaveSettings") {
    return .{ .@"Git.SetGlobalConfig" = .{ .key = key, .value = value } };
}

/// The push of the branch of a call of `op`, with the tags that wait for it.
fn pushOf(comptime op: M.Operation, call: Rt.StepCall(op), kind: t.PushKind, may_ask: bool) M.Next(op) {
    return .{ .@"Git.Push" = .{
        .branch = call.request.branch,
        .kind = kind,
        .tags = call.kept.tags_waiting,
        .mayAsk = may_ask,
    } };
}

/// The sync of the issues with the remote a fetch, a pull or a push of the call's branch used, once
/// that went through (decided by the person, issues cd5e39f and 5686c7e): the background's fetch
/// syncs too, asking nothing as its fetch asks nothing. A call whose window closes or app quits
/// syncs nothing, which its steps decide (`steps.stopped`): the table stays the same as a call
/// stops.
fn issuesSynced(comptime op: M.Operation, call: Rt.StepCall(op), may_ask: bool) M.Next(op) {
    return .{ .@"Git.SyncIssues" = .{ .branch = call.request.branch, .mayAsk = may_ask } };
}

/// The pop that restores what the call's own push stashed: null where it stashed nothing.
fn popped(comptime op: M.Operation, kept: *const Kept) ?M.Next(op) {
    return if (kept.stashed) .@"Git.StashPop" else null;
}

/// The step that saves the tags that wait once the call's command is done: null where it changes
/// none of them.
fn tagsSaved(comptime op: M.Operation, kept: *const Kept) ?M.Next(op) {
    const after = kept.tags_after orelse return null;
    return .{ .@"State.TagsToPush" = .{ .repository = kept.tags_of.?, .tags = after } };
}

/// The step that saves the branches pinned once the call's command is done: null where it changes
/// none of them.
fn pinsSaved(comptime op: M.Operation, kept: *const Kept) ?M.Next(op) {
    const after = kept.pins_after orelse return null;
    return .{ .@"State.PinnedBranches" = .{ .repository = kept.pins_of.?, .branches = after } };
}

/// The files the first commit of a new repository takes, in the order they are written; null for
/// none, and then there is no first commit. Each choice of them is a list of its own, made at
/// compile time.
fn firstFiles(r: t.CreateRepositoryRequest) ?[]const []const u8 {
    const files = [_][]const u8{ readme_path, ".gitignore", "LICENSE" };
    const lists = comptime lists: {
        var each: [1 << files.len][]const []const u8 = undefined;
        for (&each, 0..) |*list, chosen| {
            var paths: []const []const u8 = &.{};
            for (files, 0..) |file, k| if (chosen & (1 << k) != 0) {
                paths = paths ++ .{file};
            };
            list.* = paths;
        }
        break :lists each;
    };
    const chosen = @as(usize, @intFromBool(r.readme)) |
        @as(usize, @intFromBool(r.gitIgnore != null)) << 1 |
        @as(usize, @intFromBool(r.license != null)) << 2;
    return if (chosen != 0) lists[chosen] else null;
}

/// A call of `op` with `request`, which keeps what it makes with `keep`: what `command` reads.
fn testCall(
    comptime op: M.Operation,
    keep: std.mem.Allocator,
    request: M.OpRequestOf(op),
    kept: *Kept,
) Rt.StepCall(op) {
    return .{
        .action = undefined,
        .params = undefined,
        .form = null,
        .view = null,
        .stack = &.{},
        .task = null,
        .mode = .blocking,
        .id = 1,
        .window = null,
        .request = request,
        .subject = null,
        .step = null,
        .effect = null,
        .kept = kept,
        .keep = keep,
    };
}

test "the commands of a call that are made, not named, are made once, as each is asked" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var counting: std.testing.FailingAllocator = .init(arena.allocator(), .{});
    var kept: Kept = .{};
    const create = testCall(.@"Op.CreateRepository", counting.allocator(), .{
        .path = "/r/demo",
        .description = "A demo",
        .readme = true,
        .gitIgnore = "zig-out/\n",
        .license = "MIT",
    }, &kept);
    var i: u32 = 0;
    while (command(.@"Op.CreateRepository", create, i)) |asked| : (i += 1) switch (asked) {
        .@"File.Write" => |write| if (std.mem.eql(u8, write.path, readme_path)) {
            try std.testing.expectEqualStrings("# demo\n\nA demo\n", write.text);
        },
        .@"Git.Add" => |add| try std.testing.expectEqual(3, add.paths.len),
        else => {},
    };
    // git init, three files written, added and committed: the README's text alone is made, once.
    try std.testing.expectEqual(6, i);
    const asked = counting.allocations;
    _ = readme(.@"Op.CreateRepository", create, create.request);
    try std.testing.expectEqual(counting.allocations - asked, asked);

    const file: t.FilePatch = .{ .path = "a", .hunks = &.{.{
        .header = "",
        .oldStart = 1,
        .oldLines = 0,
        .newStart = 1,
        .newLines = 0,
        .lines = &.{},
    }} };
    const discard = testCall(.@"Op.DiscardChanges", counting.allocator(), .{ .lines = file }, &kept);
    const before = counting.allocations;
    try std.testing.expectEqual(1, command(.@"Op.DiscardChanges", discard, 0).?.@"Git.Apply".files.len);
    try std.testing.expectEqual(null, command(.@"Op.DiscardChanges", discard, 1));
    try std.testing.expectEqual(1, counting.allocations - before);
}

/// The README of a new repository: its name, and the description of the form.
fn readme(comptime op: M.Operation, call: Rt.StepCall(op), r: t.CreateRepositoryRequest) []const u8 {
    const a = call.keep;
    const name = std.fs.path.basename(call.kept.top orelse r.path);
    if (r.description.len != 0) return must(a.print("# {s}\n\n{s}\n", .{ name, r.description }));
    return must(a.print("# {s}\n", .{name}));
}
