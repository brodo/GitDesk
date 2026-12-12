//! What a dialog that asks before it acts says, and the boxes and choices
//! beside its words.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const t = core.t;
const must = uim.must;
const words = @import("words.zig");
const plural = words.plural;
const listed = words.listed;
const operationWords = words.operationWords;
const expectTitleCase = words.expectTitleCase;

/// What a dialog asks before it acts, with the values its words name.
pub const Asked = union(enum) {
    /// The changes of a file; null for a file not named.
    discardFile: ?[]const u8,
    /// Changed lines of a file: how many.
    discardLines: struct { path: []const u8, lines: usize },
    /// A hunk of a file, by the line of the new file it starts at.
    discardHunk: struct { path: []const u8, line: u32 },
    /// Every change of the repository `name`, of `files` changed files.
    discardAll: struct { name: []const u8, files: usize },
    /// The stash of a branch.
    discardStash: []const u8,
    /// The branch whose stash a new one overwrites.
    overwriteStash: []const u8,
    /// A commit, by its name (`commitName`).
    checkoutCommit: []const u8,
    /// The branch that is force pushed.
    forcePush: []const u8,
    /// The summary of the last commit, if it is known.
    undoCommit: ?[]const u8,
    /// The worktree, by its path.
    removeWorktree: []const u8,
    /// The submodule, by its path in the working tree.
    removeSubmodule: []const u8,
    /// The remote, by its name, and the local branches that track it.
    removeRemote: struct { remote: []const u8, trackedBy: []const []const u8 },
    /// A commit of `files` included files to `branch`, some of which the filter hides.
    commitHidden: struct { files: usize, branch: []const u8 },
    /// The branch that is reset, and the commit it is reset to, by its name.
    resetToCommit: struct { branch: []const u8, commit: []const u8 },
    /// The branch that is reset to the commit of an entry of the reflog, null for a detached HEAD,
    /// and that commit, by its name.
    resetToEntry: struct { branch: ?[]const u8, commit: []const u8 },
    /// The tags of a commit that are deleted.
    deleteTag: []const []const u8,
    /// The published branch that is rewritten, and what rewrites it: a rebase, onto the base if
    /// one is picked, a reorder or a squash.
    rebaseForcePush: struct { branch: []const u8, base: ?[]const u8, rewrite: t.StashFor },
    /// The branch whose pushed last commit is amended.
    amendForcePush: []const u8,
    /// The branch whose push or publish the remote rejected, and whether it has an upstream: one
    /// without was being published.
    pushRejected: struct { branch: []const u8, published: bool },
    /// The operation that is aborted; null if none waits.
    abort: ?t.Operation,
    /// The repository GitDesk forgets, by its name and its path.
    removeRepository: struct { name: []const u8, path: []const u8 },
    /// The repository that couldn't be opened, as its folder is gone or holds no repository, by its
    /// name and its path (docs/adr/index.md#0223).
    removeMissingRepository: struct { name: []const u8, path: []const u8 },
    /// The branch that is deleted.
    deleteBranch: []const u8,
    /// The branch with changes that is switched from.
    switchBranch: []const u8,
    /// The branch whose changes are stashed before it is rewritten or pulled, what does it, and the
    /// changes in the way of a pull's merge.
    stashBeforeRebase: struct {
        branch: []const u8,
        stashFor: t.StashFor,
        inTheWay: []const []const u8 = &.{},
    },
    /// The SSH host seen for the first time, with its key's type and fingerprint.
    trustHost: t.HostPrompt,
};

/// What the dialog that switches branches says under the choice that leaves the changes where the
/// branch has a stash: GitHub Desktop's words, in `stash-and-switch-branch-dialog.tsx` (ADR 0247).
pub const stash_overwritten = "Your current stash will be overwritten by creating a new stash";

/// The box of the dialog that deletes a branch, which deletes it on the remote too.
pub const delete_remote_branch = "Yes, delete this branch on the remote";

/// A choice of the dialog that switches from the branch `current` to
/// `target` with changes.
pub fn leaveOrBring(a: Allocator, choice: t.LeaveOrBring, current: []const u8, target: []const u8) []const u8 {
    return switch (choice) {
        .leave => must(a.print("Leave my changes on {s}", .{current})),
        .bring => must(a.print("Bring my changes to {s}", .{target})),
    };
}

/// The box of a confirmation that a setting can turn off.
pub const dont_show_again = "Do not show this message again";

/// The box of the dialog that removes a repository, which also moves its folder to the trash of
/// the platform the core is built for, as GitHub Desktop words it in
/// `confirm-remove-repository.tsx` (ADR 0256).
pub const move_to_trash = "Also move this repository to the " ++ trashName(builtin.target.os.tag);

/// The name of the trash on the operating system `os`: "Recycle Bin" on Windows, "Trash" on any
/// other, as GitHub Desktop's `TrashNameLabel` (ADR 0256).
pub fn trashName(os: std.Target.Os.Tag) []const u8 {
    return if (os == .windows) "Recycle Bin" else "Trash";
}

/// What a dialog that asks before it acts says, and how its primary button looks.
pub fn confirmation(a: Allocator, asked: Asked) t.Confirmation {
    return switch (asked) {
        .discardFile => |path| .{
            .title = "Discard Changes",
            .message = if (path) |file|
                must(a.print("Are you sure you want to discard all changes to {s}?", .{file}))
            else
                "Are you sure you want to discard these changes?",
            .primary = "Discard Changes",
            .destructive = true,
        },
        .discardLines => |lines| .{
            .title = "Discard Changes",
            .message = must(a.print("Are you sure you want to discard {d} changed {s} of {s}?", .{
                lines.lines, plural(lines.lines, "line", "lines"), lines.path,
            })),
            .primary = "Discard Changes",
            .destructive = true,
        },
        .discardHunk => |lines| .{
            .title = "Discard Changes",
            .message = must(a.print("Are you sure you want to discard the changes of the hunk at line {d} of {s}?", .{
                lines.line, lines.path,
            })),
            .primary = "Discard Changes",
            .destructive = true,
        },
        .discardAll => |all| .{
            .title = "Discard All Changes",
            .message = must(a.print("Are you sure you want to discard all changes to {d} {s} in {s}?", .{
                all.files, plural(all.files, "file", "files"), all.name,
            })),
            .primary = "Discard All Changes",
            .destructive = true,
        },
        .discardStash => |branch| .{
            .title = "Discard Stash",
            .message = must(a.print("Are you sure you want to discard the stash of {s}? Its changes are lost.", .{
                branch,
            })),
            .primary = "Discard",
            .destructive = true,
        },
        // As GitHub Desktop's `overwrite-stashed-changes-dialog.tsx`, with the branch named (ADR 0247).
        .overwriteStash => |branch| .{
            .title = "Overwrite Stash?",
            .message = must(a.print(
                "Are you sure you want to proceed? This will overwrite the stash of {s} with your current changes.",
                .{branch},
            )),
            .primary = "Overwrite",
            .destructive = true,
        },
        .checkoutCommit => |commit| .{
            .title = "Check Out Commit",
            .message = must(a.print(
                "Checking out {s} leaves you on no branch. Commits you make there belong to no branch " ++
                    "until you create one.",
                .{commit},
            )),
            .primary = "Check Out Commit",
            .destructive = false,
        },
        // GitHub Desktop's title, a whole question (`confirm-force-push.tsx`); the button says what
        // it does.
        .forcePush => |branch| .{
            .title = "Are you sure you want to force push?",
            .message = must(a.print(
                "A force push rewrites the history of {s} on the remote. Anyone who has its commits will " ++
                    "need to reset their branch to match it.",
                .{branch},
            )),
            .primary = "Force Push",
            .destructive = true,
        },
        .undoCommit => |summary| .{
            .title = "Undo Commit",
            .message = if (summary) |said| must(a.print(
                "Undo the commit \u{201c}{s}\u{201d}? Its changes stay in your files, and its summary goes back " ++
                    "into the commit message.",
                .{said},
            )) else "Undo the last commit? Its changes stay in your files.",
            .primary = "Undo",
            .destructive = false,
        },
        .removeWorktree => |path| .{
            .title = "Remove Worktree",
            .message = must(a.print(
                "Are you sure you want to remove the worktree at {s}? Its folder is deleted, with any changes in it.",
                .{path},
            )),
            .primary = "Remove",
            .destructive = true,
        },
        // git takes it out of the working tree, the index and .gitmodules; its repository stays in
        // .git/modules.
        .removeSubmodule => |path| .{
            .title = "Remove Submodule",
            .message = must(a.print(
                "Are you sure you want to remove the submodule {s}? Its folder is deleted, with any changes in it, " ++
                    "and the removal is left to commit.",
                .{path},
            )),
            .primary = "Remove",
            .destructive = true,
        },
        // git deletes what it knows of the remote's branches, and the upstreams on it.
        .removeRemote => |remote| .{
            .title = "Remove Remote",
            .message = if (remote.trackedBy.len == 0) must(a.print(
                "Are you sure you want to remove the remote {s}? Its branches are removed from this repository, " ++
                    "and nothing on the remote is deleted.",
                .{remote.remote},
            )) else must(a.print(
                "Are you sure you want to remove the remote {s}? Its branches are removed from this repository, " ++
                    "and nothing on the remote is deleted. The {s} {s}, which {s} it, {s} left with no upstream.",
                .{
                    remote.remote,
                    plural(remote.trackedBy.len, "branch", "branches"),
                    listed(a, remote.trackedBy),
                    plural(remote.trackedBy.len, "tracks", "track"),
                    plural(remote.trackedBy.len, "is", "are"),
                },
            )),
            .primary = "Remove",
            .destructive = true,
        },
        .commitHidden => |commit| .{
            .title = "Commit Hidden Changes",
            .message = must(a.print(
                "Some of the {d} {s} this commit includes are hidden by the filter. Commit them all to {s}?",
                .{ commit.files, plural(commit.files, "file", "files"), commit.branch },
            )),
            .primary = "Commit",
            .destructive = false,
        },
        .resetToCommit => |reset| .{
            .title = "Reset to Commit",
            .message = must(a.print(
                "Reset {s} to {s}? The commits after it are undone, and their changes stay in your files.",
                .{ reset.branch, reset.commit },
            )),
            .primary = "Reset",
            .destructive = true,
        },
        // Tower's Reset of an entry keeps the changes of the working tree; the commits the branch
        // leaves stay in the reflog (docs/decisions.md).
        .resetToEntry => |reset| .{
            .title = "Reset to Entry",
            .message = must(a.print(
                "Reset {s} to {s}? Your changes stay in your files, and the commits it leaves stay in the " ++
                    "reflog. Where a change is in the way, nothing is reset.",
                .{ reset.branch orelse "HEAD", reset.commit },
            )),
            .primary = "Reset",
            .destructive = true,
        },
        .deleteTag => |tags| .{
            .title = if (tags.len > 1) "Delete Tags" else "Delete Tag",
            .message = if (tags.len == 0)
                "Are you sure you want to delete the tags of this commit?"
            else
                must(a.print("Are you sure you want to delete the {s} {s}?", .{
                    plural(tags.len, "tag", "tags"), listed(a, tags),
                })),
            .primary = "Delete",
            .destructive = true,
        },
        // GitHub Desktop's title and button on macOS, by the operation (`warn-force-push-dialog.tsx`).
        .rebaseForcePush => |rebase| switch (rebase.rewrite) {
            .rebase, .rebaseOntoCompared => .{
                .title = "Rebase Will Require Force Push",
                .message = if (rebase.base) |base| must(a.print(
                    "{s} is on the remote. Rebasing it onto {s} rewrites its commits, so you will need to " ++
                        "force push it afterwards.",
                    .{ rebase.branch, base },
                )) else must(a.print(
                    "{s} is on the remote. Rebasing it rewrites its commits, so you will need to force push " ++
                        "it afterwards.",
                    .{rebase.branch},
                )),
                .primary = "Begin Rebase",
                .destructive = false,
            },
            .reorder => .{
                .title = "Reorder Will Require Force Push",
                .message = must(a.print(
                    "{s} is on the remote. Reordering its commits rewrites them, so you will need to force " ++
                        "push it afterwards.",
                    .{rebase.branch},
                )),
                .primary = "Begin Reorder",
                .destructive = false,
            },
            .squash => .{
                .title = "Squash Will Require Force Push",
                .message = must(a.print(
                    "{s} is on the remote. Squashing its commits rewrites them, so you will need to force " ++
                        "push it afterwards.",
                    .{rebase.branch},
                )),
                .primary = "Begin Squash",
                .destructive = false,
            },
            .editMessage => .{
                .title = "Edit Will Require Force Push",
                .message = must(a.print(
                    "{s} is on the remote. Editing the message of one of its commits rewrites it, so you will " ++
                        "need to force push it afterwards.",
                    .{rebase.branch},
                )),
                .primary = "Begin Edit",
                .destructive = false,
            },
            .autosquash => .{
                .title = "Autosquash Will Require Force Push",
                .message = must(a.print(
                    "{s} is on the remote. Folding its fixup and squash commits in rewrites its commits, so " ++
                        "you will need to force push it afterwards.",
                    .{rebase.branch},
                )),
                .primary = "Begin Autosquash",
                .destructive = false,
            },
            // As a rebase's, of the line of branches it rewrites (ADR 0299).
            .restack => .{
                .title = "Restack Will Require Force Push",
                .message = must(a.print(
                    "{s} or a branch under it is on the remote. Restacking rewrites their commits, so you will " ++
                        "need to force push them afterwards.",
                    .{rebase.branch},
                )),
                .primary = "Begin Restack",
                .destructive = false,
            },
            // The warning is of a rewrite of the branch alone.
            .pull, .pullMerge, .revert, .stash, .checkout => unreachable,
        },
        .amendForcePush => |branch| .{
            .title = "Amend Will Require Force Push",
            .message = must(a.print(
                "The last commit of {s} is on the remote already. If you amend it, you will need to force push " ++
                    "the branch, which rewrites its history there.",
                .{branch},
            )),
            .primary = "Begin Amend",
            .destructive = false,
        },
        // A rejected publish: the remote kept a branch of the name, which a fetch brings as the
        // remote's branch, not as the upstream of this one
        // (docs/adr/index.md#0109).
        .pushRejected => |rejected| .{
            .title = "Newer Commits on Remote",
            .message = if (rejected.published) must(a.print(
                "The remote has commits that {s} doesn't have. Fetch them, then push again.",
                .{rejected.branch},
            )) else must(a.print(
                "The remote already has a branch {s}, with commits this one doesn't have. Fetch them, or " ++
                    "rename this branch and publish it under another name.",
                .{rejected.branch},
            )),
            .primary = "Fetch",
            .destructive = false,
        },
        .abort => |operation| abort(operation),
        .removeRepository => |repository| .{
            .title = "Remove Repository",
            .message = must(a.print("Are you sure you want to remove {s} ({s}) from GitDesk?", .{
                repository.name, repository.path,
            })),
            .primary = "Remove",
            .destructive = true,
        },
        // Nothing on the disk goes: the folder is not there, or holds no repository.
        .removeMissingRepository => |repository| .{
            .title = "Repository Not Found",
            .message = must(a.print(
                "{s} can't be opened: its folder {s} is not there any more, or holds no repository. " ++
                    "Do you want to remove it from GitDesk?",
                .{ repository.name, repository.path },
            )),
            .primary = "Remove",
            .destructive = false,
        },
        .deleteBranch => |branch| .{
            .title = "Delete Branch",
            .message = must(a.print("Delete the branch {s}? This action cannot be undone.", .{branch})),
            .primary = "Delete",
            .destructive = true,
        },
        .switchBranch => |branch| .{
            .title = "Switch Branch",
            .message = must(a.print("You have changes on {s}. What would you like to do with them?", .{branch})),
            .primary = "Switch Branch",
            .destructive = false,
        },
        // Worded by what was asked (docs/adr/index.md#0210).
        .stashBeforeRebase => |rewrite| stashBeforeRebase(a, rewrite.branch, rewrite.stashFor, rewrite.inTheWay),
        // ssh's question, in GitHub Desktop's words of it (`add-ssh-host.tsx`), with the key's type
        // and fingerprint as ssh prints them (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
        .trustHost => |host| .{
            .title = must(a.print("Trust {s}?", .{host.host})),
            .message = must(a.print(
                "The authenticity of host '{s}' can't be established. {s} key fingerprint is {s}. " ++
                    "Are you sure you want to continue connecting?",
                .{ host.host, host.keyType, host.fingerprint },
            )),
            .primary = "Trust",
            .destructive = false,
        },
    };
}

/// The confirmation that stashes the changes of `branch` before what `stash_for` names rewrites it.
fn stashBeforeRebase(
    a: Allocator,
    branch: []const u8,
    stash_for: t.StashFor,
    in_the_way: []const []const u8,
) t.Confirmation {
    const title, const what = switch (stash_for) {
        .rebase, .rebaseOntoCompared => .{ "Stash Changes and Rebase", "rebase" },
        .reorder => .{ "Stash Changes and Reorder", "reorder" },
        .squash => .{ "Stash Changes and Squash", "squash" },
        .editMessage => .{ "Stash Changes and Edit Message", "edit" },
        .autosquash => .{ "Stash Changes and Autosquash", "autosquash" },
        .restack => .{ "Stash Changes and Restack", "restack" },
        .pull, .pullMerge => .{ "Stash Changes and Pull", "pull" },
        .revert => .{ "Stash Changes and Revert", "revert" },
        // The dialog asks before a rewrite, a pull or a revert alone; a stash of its own or before a switch asks
        // nothing there (ADR 0247).
        .stash, .checkout => unreachable,
    };
    // A pull that fetched says why it merged nothing, and a revert git refused why it reverted nothing, as
    // GitHub Desktop names the files that would be overwritten (`local-changes-overwritten-dialog.tsx`).
    const why = if ((stash_for == .pullMerge or stash_for == .revert) and in_the_way.len != 0)
        must(a.print("The {s} would overwrite your changes to {s}. ", .{ what, filesNamed(a, in_the_way) }))
    else
        "";
    return .{
        .title = title,
        .message = must(a.print(
            "{s}Your changes are stashed on {s} before the {s}, and restored after it. If the {s} stops at a " ++
                "conflict, they stay stashed: restore them from the stashed changes once it is done.",
            .{ why, branch, what, what },
        )),
        .primary = title,
        .destructive = false,
    };
}

/// The files `paths` in a sentence: each, up to three, else the first two and how many more.
fn filesNamed(a: Allocator, paths: []const []const u8) []const u8 {
    if (paths.len <= 3) return listed(a, paths);
    const others = paths.len - 2;
    return must(a.print("{s}, {s} and {d} other files", .{ paths[0], paths[1], others }));
}

/// What git refused over changes of the working tree in its way: the merge of a pull, a revert or
/// a cherry-pick.
pub const Refused = enum { merge, revert, @"cherry-pick" };

/// Why a pull merged nothing, or a revert or a cherry-pick did nothing, as the cause of its failure:
/// the changes in the way of what git refused, `paths`, in a sentence the error dialog shows as its
/// message.
pub fn inTheWay(a: Allocator, refused: Refused, paths: []const []const u8) []const u8 {
    return must(a.print("The {s} would overwrite your changes to {s}. Commit or stash them first.", .{
        @tagName(refused),
        filesNamed(a, paths),
    }));
}

/// The dialog that confirms aborting `operation`. The conflicts a command left that is over have
/// nothing to abort, as where nothing waits: the dialog says so where an outside change left them
/// while it is open
/// (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
fn abort(operation: ?t.Operation) t.Confirmation {
    const nothing: t.Confirmation = .{
        .title = "Abort",
        .message = "Nothing waits to be aborted.",
        .primary = "Abort",
        .destructive = true,
    };
    return switch (operation orelse return nothing) {
        inline else => |op| if (comptime operationWords(op)) |named| .{
            .title = "Abort " ++ named.title,
            // Patches are applied one by one: the sentence names when.
            .message = if (op == .am)
                "Aborting puts the branch and its files back as they were before the patches were applied. " ++
                    "What you resolved is lost."
            else
                "Aborting " ++ named.object ++ " puts the branch and its files back as they were before it. " ++
                    "What you resolved is lost.",
            .primary = "Abort " ++ named.title,
            .destructive = true,
        } else nothing,
    };
}

test "a confirmation's title and button are in title case, but a title that is a whole question" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var asked: std.ArrayList(Asked) = .empty;
    const each = [_]Asked{
        .{ .discardFile = "a.txt" },
        .{ .discardLines = .{ .path = "a.txt", .lines = 2 } },
        .{ .discardHunk = .{ .path = "a.txt", .line = 3 } },
        .{ .discardAll = .{ .name = "demo", .files = 2 } },
        .{ .discardStash = "main" },
        .{ .overwriteStash = "main" },
        .{ .checkoutCommit = "a1" },
        .{ .forcePush = "main" },
        .{ .undoCommit = "Fix it" },
        .{ .removeWorktree = "/r/review" },
        .{ .removeSubmodule = "libs/core" },
        .{ .removeRemote = .{ .remote = "fork", .trackedBy = &.{} } },
        .{ .removeRemote = .{ .remote = "fork", .trackedBy = &.{ "main", "topic" } } },
        .{ .commitHidden = .{ .files = 2, .branch = "main" } },
        .{ .resetToCommit = .{ .branch = "main", .commit = "a1" } },
        .{ .resetToEntry = .{ .branch = "main", .commit = "a1" } },
        .{ .resetToEntry = .{ .branch = null, .commit = "a1" } },
        .{ .deleteTag = &.{"v1"} },
        .{ .deleteTag = &.{ "v1", "v2" } },
        .{ .rebaseForcePush = .{ .branch = "main", .base = null, .rewrite = .rebase } },
        .{ .rebaseForcePush = .{ .branch = "main", .base = null, .rewrite = .reorder } },
        .{ .rebaseForcePush = .{ .branch = "main", .base = null, .rewrite = .squash } },
        .{ .amendForcePush = "main" },
        .{ .pushRejected = .{ .branch = "main", .published = true } },
        .{ .abort = null },
        .{ .removeRepository = .{ .name = "demo", .path = "/r/demo" } },
        .{ .removeMissingRepository = .{ .name = "demo", .path = "/r/demo" } },
        .{ .deleteBranch = "main" },
        .{ .switchBranch = "main" },
        .{ .trustHost = .{ .host = "example.com", .keyType = "ED25519", .fingerprint = "SHA256:x" } },
    };
    try asked.appendSlice(a, &each);
    for (std.enums.values(t.Operation)) |operation| try asked.append(a, .{ .abort = operation });
    for (std.enums.values(t.StashFor)) |stash_for| switch (stash_for) {
        .stash, .checkout => {},
        else => try asked.append(a, .{ .stashBeforeRebase = .{ .branch = "main", .stashFor = stash_for } }),
    };
    for (asked.items) |one| {
        const said = confirmation(a, one);
        if (!std.mem.endsWith(u8, said.title, "?")) try expectTitleCase(said.title);
        try expectTitleCase(said.primary);
    }
}
