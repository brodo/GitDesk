//! The command table: what each operation asks for, in its order, beside the
//! status that ends it. Which of them comes next, and what follows a step that
//! ended or failed, is the order's (steps.zig); each command is made from
//! `call.request`, which `prepare` made once (requests.zig), and from what the
//! call kept on the way (`Kept`).

const std = @import("std");
const assert = std.debug.assert;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const core = @import("../../app.zig");
const M = core.M;
const t = core.t;
const Rt = core.Rt;
const must = uim.must;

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
    if (comptime op == .@"Op.Commit" or op == .@"Op.AmendCommit") assert(!r.keepIndex or r.lines.len == 0);
    if (comptime op == .@"Op.DiscardChanges") switch (r) {
        .lines => |file| assert(file.hunks.len != 0),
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
            if (r.settings) |settings| .{ .@"State.Settings" = settings } else null,
        },
        .@"Op.ListPrograms" => &.{.@"External.Programs"},
        .@"Op.OpenExternal", .@"Op.OpenConflictExternally", .@"Op.OpenHelp" => &.{.{ .@"External.Open" = r }},
        .@"Op.CopyToClipboard" => &.{.{ .@"Clipboard.Copy" = r }},

        // ---- repositories ----
        // git init, then a README, a .gitignore and a license if the form asks for them, and a first
        // commit of those (docs/adr/index.md#0120).
        .@"Op.CreateRepository" => &.{
            .{ .@"Git.Init" = .{ .path = r.path } },
            if (r.readme) .{ .@"File.Write" = .{ .path = "README.md", .text = readme(op, call, r) } } else null,
            if (r.gitIgnore) |ignored| .{ .@"File.Write" = .{ .path = ".gitignore", .text = ignored } } else null,
            if (r.license) |license| .{ .@"File.Write" = .{ .path = "LICENSE", .text = license } } else null,
            if (firstFiles(op, call, r)) |paths| .{ .@"Git.Add" = .{ .paths = paths } } else null,
            if (firstFiles(op, call, r) != null) .{ .@"Git.Commit" = .{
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
        .@"Op.SwitchRepository", .@"Op.SwitchWorktree" => &.{},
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
        .@"Op.SaveDiffSettings" => &.{.{ .@"State.ShowDiffs" = r }},
        .@"Op.LoadRepositorySettings" => &.{.@"Git.RepositorySettings"},
        // What changed, then the branch published to the remote just set
        // (docs/adr/index.md#0121).
        .@"Op.SaveRepositorySettings" => &.{
            if (r.removeRemote) .@"Git.RemoveRemote" else null,
            if (r.remoteUrl) |url| .{ .@"Git.SetRemote" = .{ .remoteUrl = url } } else null,
            if (r.ignored) |ignored| .{ .@"File.Write" = .{ .path = ".gitignore", .text = ignored } } else null,
            if (r.localConfig) |config| .{ .@"Git.SetLocalConfig" = config } else null,
            if (r.publish) |branch| .{ .@"Git.Push" = .{
                .branch = branch,
                .kind = .publish,
                .tags = kept.tags_waiting,
                .mayAsk = may_ask,
            } } else null,
            tagsSaved(op, kept),
        },
        .@"Op.AddWorktree" => &.{.{ .@"Git.WorktreeAdd" = r }},
        .@"Op.RemoveWorktree" => &.{ off, .{ .@"Git.WorktreeRemove" = r } },

        // ---- the remote ----
        .@"Op.Fetch" => &.{.{ .@"Git.Fetch" = .{ .branch = r.branch, .mayAsk = may_ask } }},
        .@"Op.Pull" => &.{.{ .@"Git.Pull" = .{ .branch = r.branch, .mayAsk = may_ask } }},
        // The changes are stashed, the branch pulled, and the changes restored, as before a rewrite:
        // a pull that fails, or stops at a conflict, ends the commands, and the stash stays
        // (docs/adr/index.md#0210); restored only where `Git.StashPush` made a stash (ADR 0218).
        .@"Op.StashAndPull" => &.{
            .@"Git.StashPush",
            .{ .@"Git.Pull" = .{ .branch = r.branch, .mayAsk = may_ask } },
            popped(op, kept),
        },
        // A push names the tags that wait for it, and the saved state forgets them once it is done
        // (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
        .@"Op.Push" => &.{ pushOf(op, call, .plain, may_ask), tagsSaved(op, kept) },
        .@"Op.ForcePush" => &.{ off, pushOf(op, call, .force, may_ask), tagsSaved(op, kept) },
        .@"Op.PublishBranch" => &.{ pushOf(op, call, .publish, may_ask), tagsSaved(op, kept) },

        // ---- branches and conflicts ----
        .@"Op.CreateBranch" => &.{.{ .@"Git.Branch" = r }},
        .@"Op.CheckoutBranch" => &.{.{ .@"Git.Switch" = r }},
        .@"Op.StashAndCheckout" => &.{ .@"Git.StashPush", .{ .@"Git.Switch" = r } },
        .@"Op.RenameBranch" => &.{.{ .@"Git.BranchRename" = r }},
        .@"Op.DeleteBranch" => &.{.{ .@"Git.BranchDelete" = .{
            .branch = r.branch,
            .deleteRemote = r.deleteRemote,
            .mayAsk = may_ask and r.deleteRemote,
        } }},
        .@"Op.Merge" => &.{.{ .@"Git.Merge" = r }},
        .@"Op.Rebase" => &.{.{ .@"Git.Rebase" = r }},
        .@"Op.CherryPick" => &.{.{ .@"Git.CherryPick" = r }},
        .@"Op.ResolveConflictedFile" => &.{.{ .@"Git.ResolveFile" = r }},
        .@"Op.ContinueOperation" => &.{.@"Git.Continue"},
        .@"Op.SkipPatch" => &.{.@"Git.Skip"},
        .@"Op.AbortOperation" => &.{.@"Git.Abort"},

        // ---- the working tree and commits ----
        .@"Op.LoadDiff" => &.{.{ .@"Git.Diff" = r }},
        .@"Op.RefreshStatus" => &.{},
        .@"Op.LoadCompare" => &.{.{ .@"Git.Compare" = .{ .branch = r.branch.? } }},
        .@"Op.LoadHistory", .@"Op.ShowBranch" => &.{.{ .@"Git.Log" = r }},
        // The index is set back to the last commit, the files are added to it, and the lines of
        // those included in part; while the status names an operation, the index holds its result
        // and is kept.
        .@"Op.Commit", .@"Op.AmendCommit" => &.{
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
            .lines => |file| &.{ off, .{ .@"Git.Apply" = .{
                .files = must(call.keep.dupe(t.FilePatch, &.{file})),
                .action = .discard,
            } } },
        },
        .@"Op.IgnorePath" => &.{.{ .@"File.AppendLine" = .{ .path = ".gitignore", .line = r.pattern } }},
        // Back to HEAD's parent, or, for the first commit, which has none, the branch without a
        // commit (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md).
        .@"Op.UndoCommit" => &.{
            off,
            if (r.first) |sha| .{ .@"Git.UndoFirstCommit" = .{ .sha = sha } } else .@"Git.ResetSoft",
        },
        .@"Op.StashAll" => &.{.@"Git.StashPush"},
        .@"Op.RestoreStash" => &.{.@"Git.StashPop"},
        .@"Op.DiscardStash" => &.{ off, .@"Git.StashDrop" },
        .@"Op.ResetToCommit" => &.{.{ .@"Git.ResetMixed" = r }},
        .@"Op.CheckoutCommit" => &.{ off, .{ .@"Git.CheckoutDetached" = r } },
        .@"Op.RevertCommit" => &.{.{ .@"Git.Revert" = r }},
        .@"Op.ReorderCommits" => &.{.{ .@"Git.Reorder" = r }},
        .@"Op.SquashCommits" => &.{.{ .@"Git.Squash" = r }},
        // The changes are stashed, the branch written again, and the changes restored: a rewrite
        // that fails, or stops at a conflict, ends the commands, and the stash stays
        // (docs/adr/index.md#0210); restored only where `Git.StashPush` made a stash (ADR 0218).
        .@"Op.StashAndRebase" => &.{ .@"Git.StashPush", .{ .@"Git.Rebase" = r }, popped(op, kept) },
        .@"Op.StashAndReorder" => &.{ .@"Git.StashPush", .{ .@"Git.Reorder" = r }, popped(op, kept) },
        .@"Op.StashAndSquash" => &.{ .@"Git.StashPush", .{ .@"Git.Squash" = r }, popped(op, kept) },
        .@"Op.CreateTag" => &.{ .{ .@"Git.Tag" = r }, tagsSaved(op, kept) },
        .@"Op.DeleteTag" => &.{ .{ .@"Git.TagDelete" = r }, tagsSaved(op, kept) },
        // The app core does these itself.
        .@"Op.SelectDiffText",
        .@"Op.UpdatePartialSelection",
        .@"Op.FilterChanges",
        .@"Op.SetCommitOption",
        .@"Op.SetMergeStrategy",
        .@"Op.ShowCompareTab",
        .@"Op.BeginAmend",
        .@"Op.StopAmend",
        .@"Op.BeginReorder",
        .@"Op.MoveReorderPlace",
        .@"Op.StopReorder",
        .@"Op.ShowHistory",
        .@"Op.ToggleDontShowAgain",
        .@"Op.ApplySetting",
        .@"Op.ShowSettingsPane",
        => &.{},
    };
    var at: u32 = 0;
    for (steps) |maybe| if (maybe) |s| {
        if (at == i) return s;
        at += 1;
    };
    // A call asks for its commands in their order, each once: it is past the last, and no further.
    assert(i == at);
    return null;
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

/// The files the first commit of a new repository takes, in the order they are written; null for
/// none, and then there is no first commit.
fn firstFiles(comptime op: M.Operation, call: Rt.StepCall(op), r: t.CreateRepositoryRequest) ?[]const []const u8 {
    var paths: std.ArrayList([]const u8) = .empty;
    if (r.readme) must(paths.append(call.keep, "README.md"));
    if (r.gitIgnore != null) must(paths.append(call.keep, ".gitignore"));
    if (r.license != null) must(paths.append(call.keep, "LICENSE"));
    return if (paths.items.len != 0) paths.items else null;
}

/// The README of a new repository: its name, and the description of the form.
fn readme(comptime op: M.Operation, call: Rt.StepCall(op), r: t.CreateRepositoryRequest) []const u8 {
    const a = call.keep;
    const name = std.fs.path.basename(call.kept.top orelse r.path);
    if (r.description.len != 0) return must(a.print("# {s}\n\n{s}\n", .{ name, r.description }));
    return must(a.print("# {s}\n", .{name}));
}
