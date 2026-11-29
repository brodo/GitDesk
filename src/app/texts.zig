//! The app's words with values in them, which the app core formats and a view
//! model carries: a shell shows them as they are and substitutes nothing.
//! The words that never change are the machine's `texts` (src/texts.zig).

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const M = core.M;
const t = core.t;
const must = uim.must;

/// The title of the commit button: amending the last commit, or committing
/// the `included` files to `branch`.
pub fn commitButton(a: Allocator, amending: bool, included: usize, branch: []const u8) []const u8 {
    if (amending) return "Amend last commit";
    if (included == 0) return must(a.print("Commit to {s}", .{branch}));
    return must(a.print("Commit {d} {s} to {s}", .{ included, if (included == 1) "file" else "files", branch }));
}

/// Which branch the changes are on.
pub fn branchLabel(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("Branch: {s}", .{branch}));
}

/// The commit just made, by its summary.
pub fn lastCommit(a: Allocator, summary: []const u8) []const u8 {
    return must(a.print("Committed: {s}", .{summary}));
}

/// What amend mode amends: the last commit, by its summary while the status lists it.
pub fn amendingCommit(a: Allocator, summary: ?[]const u8) []const u8 {
    return must(a.print("Amending: {s}", .{summary orelse return "Amending the last commit"}));
}

/// The item of a changed file's menu that ignores every file of its
/// `extension`, which holds its dot.
pub fn ignoreExtension(a: Allocator, extension: []const u8) []const u8 {
    return must(a.print("Ignore All *{s} Files (Add to .gitignore)", .{extension}));
}

/// What the banner of `operation` says: what is left to do, with the
/// number of `conflicts`, and what waits for it. A rebase stopped at an
/// `edit` step, `editing`, waits for the commit to be changed.
pub fn banner(a: Allocator, operation: t.Operation, conflicts: u32, editing: bool) []const u8 {
    const files = if (conflicts == 1) "file" else "files";
    if (editing and conflicts == 0) return edit_stop;
    const waits = switch (operation) {
        .merge => "the merge",
        .rebase => "the rebase",
        .cherryPick => "the cherry-pick",
        .revert => "the revert",
        .am => "applying patches",
        .conflictsLeft => {
            if (conflicts == 0) return "No conflicted files are left";
            return must(a.print("{d} conflicted {s} left", .{ conflicts, files }));
        },
    };
    if (conflicts == 0) return must(a.print("All conflicts are resolved: continue {s}", .{waits}));
    return must(a.print("Resolve {d} conflicted {s} to continue {s}", .{ conflicts, files, waits }));
}

/// The banner of a rebase stopped at an `edit` step
/// (docs/adr/index.md#0168,
/// docs/adr/index.md#0185).
pub const edit_stop = "The rebase stopped so that you can change a commit. " ++
    "Commit or discard your changes to tracked files, then continue.";

/// The banner of a `git am` or a rebase that applies patches, `operation`, stopped at a patch that
/// is not applied, named by its `subject` where it is known: for a rebase, the commit picked
/// (docs/adr/index.md#0177,
/// docs/adr/index.md#0181).
pub fn patchNotApplied(a: Allocator, operation: ?t.Operation, subject: ?[]const u8) []const u8 {
    const rebase = operation == .rebase;
    const what = if (rebase) "commit" else "patch";
    const or_abort = if (rebase) "abort the rebase" else "abort applying patches";
    const said = subject orelse return must(a.print("The current {s} is not applied: skip it, or {s}", .{
        what, or_abort,
    }));
    return must(a.print("The {s} \u{201c}{s}\u{201d} is not applied: skip it, or {s}", .{ what, said, or_abort }));
}

/// Why continuing is not offered, for `reason`, with the number of files still `conflicted`; at a
/// patch not applied, a rebase's is a commit, as `operation` says
/// (docs/adr/index.md#0178).
pub fn continueWithheld(
    a: Allocator,
    reason: t.ContinueWithheld,
    operation: ?t.Operation,
    conflicted: u32,
) []const u8 {
    return switch (reason) {
        .nothingWaits => "Nothing waits to be continued",
        .conflictsLeft => "Nothing waits to be continued: resolving the last conflicted file ends this",
        .conflicted => resolveFirst(a, conflicted),
        .changesAtEditStop => "Commit or discard your changes to tracked files to continue the rebase",
        .patchNotApplied => if (operation == .rebase)
            "None of the commit's changes are applied: skip it instead"
        else
            "None of the patch's changes are applied: skip it instead",
    };
}

// Why an action of a control is not offered, the control's help while it is dimmed: a sentence of
// at most 75 characters, with no period, that says what to do where something can be done
// (docs/adr/0230-the-ui-machine-and-its-format.md).

/// Shown only in the list of repositories over the blank slate, which offers the actions of a
/// repository with none open.
const no_repository = "No repository is open";

/// Why Fetch is not offered.
pub fn fetchWithheld(reason: t.FetchWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .noRemote => "The repository has no remote to fetch from",
    };
}

/// Why Pull is not offered.
pub fn pullWithheld(reason: t.PullWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .noRemote => "The repository has no remote to pull from",
        .unpublished => "The branch is not published: publish it first",
        .upToDate => "The branch is up to date: there is nothing to pull",
        .ahead => "The remote has no commits to pull: push yours instead",
    };
}

/// Why Push is not offered.
pub fn pushWithheld(reason: t.PushWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .upToDate => "The branch is up to date: there is nothing to push",
        .behind => "The remote has commits the branch doesn't: pull them first",
        .diverged => "The branch and its remote have diverged: pull first",
    };
}

/// Why Stash All Changes is not offered.
pub fn stashWithheld(reason: t.StashWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .noChanges => "There are no changes to stash",
        .notOnBranch => "Changes are stashed on a branch with a commit: check one out first",
    };
}

/// Why Delete… of the current branch is not offered.
pub fn deleteBranchWithheld(reason: t.DeleteBranchWithheld) []const u8 {
    return switch (reason) {
        .noRepository => no_repository,
        .defaultBranch => "The default branch can't be deleted",
    };
}

/// Why the commit is not offered, with the number of files still `conflicted`.
pub fn commitWithheld(a: Allocator, reason: t.CommitWithheld, conflicted: u32) []const u8 {
    return switch (reason) {
        .nothingIncluded => "Include one or more changed files to commit",
        .conflicted => resolveFirst(a, conflicted),
    };
}

/// That the `conflicted` files are to be resolved first.
fn resolveFirst(a: Allocator, conflicted: u32) []const u8 {
    return must(a.print("Resolve {d} conflicted {s} first", .{ conflicted, plural(conflicted, "file", "files") }));
}

/// Why merging the branch compared is not offered.
pub fn mergeComparedWithheld(reason: t.MergeComparedWithheld) []const u8 {
    return switch (reason) {
        .notComparing => "Choose a branch to compare first",
        .nothingBehind => "The current branch has every commit of the branch compared",
    };
}

/// Why `action`, which acts on the history of the current branch, is not offered while the history
/// shows another branch.
pub fn otherBranchWithheld(action: M.Action) []const u8 {
    return switch (action) {
        .@"compare.branch.select" => "Check out the branch shown to compare it with another",
        else => "Check out the branch shown to change its commits",
    };
}

/// Why an item of the menu Commit is not offered, for a reason of any of the conditions of the
/// commits selected, whose cases share their names (`t.ReorderWithheld` and the others).
pub fn selectedCommitsWithheld(comptime Reason: type, reason: Reason) []const u8 {
    return switch (reason) {
        inline else => |r| comptime selectedCommitsWords(@tagName(r)),
    };
}

fn selectedCommitsWords(comptime name: []const u8) []const u8 {
    const words = .{
        .{ "moving", "Finish moving the commits first" },
        .{ "otherBranch", "Check out the branch shown to change its commits" },
        .{ "comparing", "Clear the comparison to reorder the history's commits" },
        .{ "notOne", "Select one commit" },
        .{ "noneSelected", "Select the commits to reorder" },
        .{ "notHead", "Only the latest commit of the branch can be amended" },
        .{ "head", "The latest commit of the branch is checked out already" },
        .{ "pushed", "The remote has this commit: reset to one that is not pushed" },
        .{ "notRewritable", "A merge commit is in the way: reorder commits after the last merge" },
        .{ "untagged", "The commit has no tag" },
    };
    for (words) |w| if (std.mem.eql(u8, w[0], name)) return w[1];
    @compileError("no words for the reason " ++ name);
}

/// A commit as a dialog names it: the first characters of its sha, and its
/// summary where it is known.
pub fn commitName(a: Allocator, sha: []const u8, summary: ?[]const u8) []const u8 {
    const short = sha[0..@min(sha.len, 7)];
    const said = summary orelse return short;
    return must(a.print("{s} \u{201c}{s}\u{201d}", .{ short, said }));
}

/// Several names in a sentence: "v1", "v1 and v2", "v1, v2 and v3".
pub fn listed(a: Allocator, names: []const []const u8) []const u8 {
    if (names.len == 0) return "";
    if (names.len == 1) return names[0];
    const head = must(std.mem.join(a, ", ", names[0 .. names.len - 1]));
    return must(a.print("{s} and {s}", .{ head, names[names.len - 1] }));
}

fn plural(count: usize, one: []const u8, more: []const u8) []const u8 {
    return if (count == 1) one else more;
}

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
    /// A commit of `files` included files to `branch`, some of which the filter hides.
    commitHidden: struct { files: usize, branch: []const u8 },
    /// The branch that is reset, and the commit it is reset to, by its name.
    resetToCommit: struct { branch: []const u8, commit: []const u8 },
    /// The tags of a commit that are deleted.
    deleteTag: []const []const u8,
    /// The published branch that is rebased, and the base it is rebased onto if one is picked.
    rebaseForcePush: struct { branch: []const u8, base: ?[]const u8 },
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
            .title = "Checkout Commit",
            .message = must(a.print(
                "Checking out {s} leaves you on no branch. Commits you make there belong to no branch " ++
                    "until you create one.",
                .{commit},
            )),
            .primary = "Checkout commit",
            .destructive = false,
        },
        .forcePush => |branch| .{
            .title = "Are you sure you want to force push?",
            .message = must(a.print(
                "A force push rewrites the history of {s} on the remote. Anyone who has its commits will " ++
                    "need to reset their branch to match it.",
                .{branch},
            )),
            .primary = "I'm sure",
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
        .rebaseForcePush => |rebase| .{
            .title = "Rebase will require force push",
            .message = if (rebase.base) |base| must(a.print(
                "{s} is on the remote. Rebasing it onto {s} rewrites its commits, so you will need to force " ++
                    "push it afterwards.",
                .{ rebase.branch, base },
            )) else must(a.print(
                "{s} is on the remote. Rebasing it rewrites its commits, so you will need to force push it " ++
                    "afterwards.",
                .{rebase.branch},
            )),
            .primary = "Begin rebase",
            .destructive = false,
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

// ---- git's questions (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md) ----

/// The title of the dialog that signs in to `host` for git.
pub fn signIn(a: Allocator, host: []const u8) []const u8 {
    return must(a.print("Sign in to {s}", .{host}));
}

/// The button that signs in.
pub const sign_in = "Sign In";

/// What the dialog that signs in says over its fields: GitHub Desktop's words of it
/// (`generic-git-auth.tsx`).
pub const sign_in_token = "Depending on your repository's hosting service, you might need to use a " ++
    "Personal Access Token (PAT) as your password.";

/// The title of the dialog that asks for the passphrase of a key: GitHub Desktop's
/// (`ssh-key-passphrase.tsx`).
pub const passphrase_title = "SSH Key Passphrase";

/// How many bytes of a key's path ssh names in its question at most: `'%.100s'` of
/// `load_identity_file` in OpenSSH's `sshconnect2.c`. A path of that length was cut, or is exactly
/// that long, which ssh's words can't tell apart: it is shown as cut.
pub const ssh_key_path_max = 100;

/// What the dialog that asks for the passphrase of the key at `key`, as ssh names it, says over its
/// field: the key as `keyPath` shows it, and a full stop after a path that is whole.
pub fn passphraseMessage(a: Allocator, key: []const u8, home: ?[]const u8) []const u8 {
    const end = if (keyCut(key)) "" else ".";
    return must(a.print("Enter the passphrase for the key {s}{s}", .{ keyPath(a, key, home), end }));
}

/// The path of the key `key`, as ssh names it, as GitDesk's words show it: from `~` where it is in
/// the person's folder `home`, ended by an ellipsis where ssh cut it, without the bytes of a
/// character it cut in two.
pub fn keyPath(a: Allocator, key: []const u8, home: ?[]const u8) []const u8 {
    if (!keyCut(key)) return homePath(a, key, home);
    return must(a.print("{s}\u{2026}", .{homePath(a, wholeCharacters(key), home)}));
}

/// Whether ssh may have cut the path `key` it names.
fn keyCut(key: []const u8) bool {
    return key.len == ssh_key_path_max;
}

/// `text` without the bytes of a UTF-8 character it ends in before the character is whole.
fn wholeCharacters(text: []const u8) []const u8 {
    // The last character starts at the last byte that continues none, at most four from the end.
    var start = text.len;
    while (start > 0 and text.len - start < 4) {
        start -= 1;
        if (text[start] & 0xC0 != 0x80) break;
    }
    if (start == text.len) return text;
    const length = std.unicode.utf8ByteSequenceLength(text[start]) catch return text;
    return if (start + length > text.len) text[0..start] else text;
}

test "the passphrase's dialog names the key from ~, and ends a path ssh cut with an ellipsis" {
    const a = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const arena_ = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings(
        "Enter the passphrase for the key ~/.ssh/id_ed25519.",
        passphraseMessage(arena_, "/Users/ada/.ssh/id_ed25519", "/Users/ada"),
    );
    try expectEqualStrings(
        "Enter the passphrase for the key /opt/keys/id_rsa.",
        passphraseMessage(arena_, "/opt/keys/id_rsa", "/Users/ada"),
    );
    // 99 bytes are all of the path; 100 are as many as ssh names, so the path may go on.
    const folder = "/Users/ada/keys/";
    const name: []const u8 = &@as([ssh_key_path_max - folder.len]u8, @splat('k'));
    try expectEqualStrings(
        "Enter the passphrase for the key ~/keys/" ++ name[1..] ++ ".",
        passphraseMessage(arena_, folder ++ name[1..], "/Users/ada"),
    );
    try expectEqualStrings(
        "Enter the passphrase for the key ~/keys/" ++ name ++ "\u{2026}",
        passphraseMessage(arena_, folder ++ name, "/Users/ada"),
    );
    // ssh names no more than 100: a longer path is no cut of ssh's, and whole.
    try expectEqualStrings(
        "Enter the passphrase for the key ~/keys/" ++ name ++ "k.",
        passphraseMessage(arena_, folder ++ name ++ "k", "/Users/ada"),
    );
    // ssh counts bytes, and may cut a character in two: the half of it goes.
    try expectEqualStrings(
        "Enter the passphrase for the key ~/keys/" ++ name[1..] ++ "\u{2026}",
        passphraseMessage(arena_, folder ++ name[1..] ++ "\xc3", "/Users/ada"),
    );
    try expectEqualStrings(
        "Enter the passphrase for the key ~/keys/" ++ name[2..] ++ "\u{e9}\u{2026}",
        passphraseMessage(arena_, folder ++ name[2..] ++ "\u{e9}", "/Users/ada"),
    );
}

/// The button that hands a passphrase on.
pub const unlock = "Unlock";

/// The title and the button of the dialog that shows any other question of git or ssh.
pub const git_asks = "Git Asks";
pub const answer_ok = "OK";

/// The question `text` of git or ssh, as the dialog shows it: without the white space around it,
/// each line ended by a newline alone, as ssh ends its lines with a carriage return too.
pub fn gitQuestion(a: Allocator, text: []const u8) []const u8 {
    const trimmed = std.mem.trim(u8, text, " \t\r\n");
    return must(std.mem.replaceOwned(u8, a, trimmed, "\r\n", "\n"));
}

/// The path `path` as a dialog shows it: one in the person's folder `home` begins with `~`.
pub fn homePath(a: Allocator, path: []const u8, home: ?[]const u8) []const u8 {
    const folder = std.mem.trimEnd(u8, home orelse return path, "/");
    if (folder.len == 0) return path;
    const rest = std.mem.cutPrefix(u8, path, folder) orelse return path;
    if (rest.len != 0 and rest[0] != '/') return path;
    return must(a.print("~{s}", .{rest}));
}

/// What a call is doing while it asks the person: waiting for the answer.
pub const waiting_for_answer = "Waiting for your answer\u{2026}";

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
        .pull, .pullMerge => .{ "Stash Changes and Pull", "pull" },
        // The dialog asks before a rewrite or a pull alone; a stash of its own or before a switch asks nothing
        // there (ADR 0247).
        .stash, .checkout => unreachable,
    };
    // A pull that fetched says why it merged nothing, as GitHub Desktop names the files that would
    // be overwritten (`local-changes-overwritten-dialog.tsx`).
    const why = if (stash_for == .pullMerge and in_the_way.len != 0)
        must(a.print("The pull would overwrite your changes to {s}. ", .{filesNamed(a, in_the_way)}))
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

/// Why a pull merged nothing, as the cause of its failure: the changes in the way of its merge,
/// `paths`.
pub fn inTheWay(a: Allocator, paths: []const []const u8) []const u8 {
    return must(a.print("the merge would overwrite your changes to {s}: stash or commit them first", .{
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
        .merge => .{
            .title = "Abort merge",
            .message = "Aborting the merge puts the branch and its files back as they were before it. " ++
                "What you resolved is lost.",
            .primary = "Abort merge",
            .destructive = true,
        },
        .rebase => .{
            .title = "Abort rebase",
            .message = "Aborting the rebase puts the branch and its files back as they were before it. " ++
                "What you resolved is lost.",
            .primary = "Abort rebase",
            .destructive = true,
        },
        .cherryPick => .{
            .title = "Abort cherry-pick",
            .message = "Aborting the cherry-pick puts the branch and its files back as they were before it. " ++
                "What you resolved is lost.",
            .primary = "Abort cherry-pick",
            .destructive = true,
        },
        .revert => .{
            .title = "Abort revert",
            .message = "Aborting the revert puts the branch and its files back as they were before it. " ++
                "What you resolved is lost.",
            .primary = "Abort revert",
            .destructive = true,
        },
        .am => .{
            .title = "Abort applying patches",
            .message = "Aborting puts the branch and its files back as they were before the patches were " ++
                "applied. What you resolved is lost.",
            .primary = "Abort applying patches",
            .destructive = true,
        },
        .conflictsLeft => nothing,
    };
}

/// The title and the primary button of a dialog with a form, where they
/// have no values in them.
pub fn formDialog(comptime view: M.View) struct { []const u8, []const u8 } {
    return switch (view) {
        .CreateRepositoryDialog => .{ "Create a New Repository", "Create Repository" },
        .AddLocalRepositoryDialog => .{ "Add Local Repository", "Add Repository" },
        .CloneRepositoryDialog => .{ "Clone a Repository", "Clone" },
        .RepositorySettingsDialog => .{ "Repository Settings", "Save" },
        .CreateAliasDialog => .{ "Create Alias", "Create Alias" },
        .AddWorktreeDialog => .{ "Add Worktree", "Create Worktree" },
        .CreateBranchDialog => .{ "Create a Branch", "Create Branch" },
        .RenameBranchDialog => .{ "Rename Branch", "Rename" },
        .CreateTagDialog => .{ "Create a Tag", "Create Tag" },
        .SquashDialog => .{ "Squash Commits", "Squash Commits" },
        else => @compileError(@tagName(view) ++ " is no dialog with a form"),
    };
}

/// The title and the primary button of the dialog that squashes `count` commits, the one they are
/// squashed into among them, as GitHub Desktop words its: "Squash 3 Commits".
pub fn squashCommits(a: Allocator, count: usize) []const u8 {
    return must(a.print("Squash {d} Commits", .{count}));
}

/// The primary button of the dialog that renames `branch`.
pub fn renameBranch(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("Rename {s}", .{branch}));
}

/// Where a new branch starts: at `commit`, by its name, or at the current branch.
pub fn newBranchBase(a: Allocator, branch: []const u8, commit: ?[]const u8) []const u8 {
    if (commit) |name| return must(a.print("Your new branch will be based on the commit {s}.", .{name}));
    return must(a.print("Your new branch will be based on your currently checked out branch ({s}).", .{branch}));
}

/// That renaming the published `branch` leaves the branch of the remote as it is.
pub fn renameKeepsRemote(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("{s} is on the remote. Renaming it here doesn't rename the branch on the remote.", .{branch}));
}

/// Which commit a new tag is added to, by its name.
pub fn tagAt(a: Allocator, commit: []const u8) []const u8 {
    return must(a.print("The tag will be added to {s}.", .{commit}));
}

/// Why the repository settings matter while the repository has no remote.
pub const no_remote = "This repository has no remote. Enter the URL of one to push and pull.";

/// Why the repository settings opened from the remote's button or Push, where the repository has
/// no remote: `branch` is published once its URL is saved.
pub fn noRemoteToPublish(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print(
        "This repository has no remote. Enter the URL of one, and {s} is published to it once you save.",
        .{branch},
    ));
}

/// The primary button of the repository settings that publish the branch once they are saved.
pub const save_and_publish = "Save and Publish Branch";

/// The title and the primary button of the alias dialog, for a repository that has an alias
/// (docs/adr/index.md#0172).
pub const edit_alias = "Edit Alias";
pub const save_alias = "Save";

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

/// The title of the view of a window whose repository, `name`, can't be found, as GitHub Desktop
/// words it.
pub fn missingTitle(a: Allocator, name: []const u8) []const u8 {
    return must(a.print("Can't find \u{201c}{s}\u{201d}", .{name}));
}

/// Where the repository that can't be found was, `path`.
pub fn lastSeenAt(a: Allocator, path: []const u8) []const u8 {
    return must(a.print("It was last seen at {s}.", .{path}));
}

/// The item of the Branch menu that merges the default branch `branch` into the current one.
pub fn updateFrom(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("Update from {s}", .{branch}));
}

/// Branch › Check Out, which names the branch the history shows: "Check Out feature/login", or
/// "Check Out Branch" for none
/// (docs/adr/index.md#0215).
pub fn checkOut(a: Allocator, branch: ?[]const u8) []const u8 {
    return must(a.print("Check Out {s}", .{branch orelse "Branch"}));
}

/// The alternate of a repository's row of the list, which opens it in a window of its own, by the
/// repository's name.
pub fn inNewWindow(a: Allocator, repository: []const u8) []const u8 {
    return must(a.print("{s} in New Window", .{repository}));
}

/// The mark of a row of a branch another worktree has checked out, by the worktree's name.
pub fn inWorktree(a: Allocator, worktree: []const u8) []const u8 {
    return must(a.print("In {s}", .{worktree}));
}

/// The mark of a row of a remote's branch that a local branch tracks, by the local branch's name.
pub fn trackedBy(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("Tracked by {s}", .{branch}));
}

/// What the history's header counts while the first page of a branch loads.
pub const loading = "Loading\u{2026}";

/// The item of the gutter's menu that discards `count` changed lines; null for none.
pub fn discardLines(a: Allocator, count: usize) ?[]const u8 {
    if (count == 0) return null;
    if (count == 1) return "Discard Line\u{2026}";
    return must(a.print("Discard {d} Lines\u{2026}", .{count}));
}

/// The title of a dialog that picks a branch for `current`.
pub fn mergeInto(a: Allocator, current: []const u8) []const u8 {
    return must(a.print("Merge into {s}", .{current}));
}

pub fn rebaseTitle(a: Allocator, current: []const u8) []const u8 {
    return must(a.print("Rebase {s}", .{current}));
}

pub const start_rebase = "Start rebase";

/// The title of the dialog that picks `count` commits onto a branch.
pub fn cherryPickTitle(a: Allocator, count: usize) []const u8 {
    return must(a.print("Cherry-pick {d} {s} to a branch", .{ count, plural(count, "commit", "commits") }));
}

pub fn cherryPickButton(a: Allocator, count: usize) []const u8 {
    return must(a.print("Cherry-pick {d} {s}", .{ count, plural(count, "commit", "commits") }));
}

/// What a merge of `picked` into `current` does, as `how` says, with the commits `counts` says
/// `picked` brings, as GitHub Desktop's `MergeChooseBranchDialog` counts them; without counts, what
/// it does alone.
pub fn mergeStatus(
    a: Allocator,
    how: t.MergeOrSquash,
    picked: []const u8,
    current: []const u8,
    counts: ?t.AheadBehind,
) []const u8 {
    const counted = counts orelse return switch (how) {
        .merge => must(a.print("This will merge {s} into {s}", .{ picked, current })),
        .squash => must(a.print("This will squash the commits of {s} into one commit on {s}", .{ picked, current })),
    };
    if (counted.behind == 0) return upToDate(a, current, picked);
    return compareMerge(a, switch (how) {
        .merge => .merge,
        .squash => .squash,
    }, counted.behind, counted.ahead, picked, current);
}

/// What a rebase of `current` onto `base` does, with the commits `counts` says each has, as GitHub
/// Desktop's `RebaseChooseBranchDialog` words it; without counts, what it does alone.
pub fn rebaseStatus(a: Allocator, current: []const u8, base: []const u8, counts: ?t.AheadBehind) []const u8 {
    const counted = counts orelse
        return must(a.print("This will update {s} by applying its commits on top of {s}", .{ current, base }));
    if (counted.behind == 0) return upToDate(a, current, base);
    if (counted.ahead == 0) return must(a.print("This will fast-forward {s} by {d} {s} to match {s}", .{
        current, counted.behind, plural(counted.behind, "commit", "commits"), base,
    }));
    return must(a.print("This will update {s} by applying its {d} {s} on top of {s}", .{
        current, counted.ahead, plural(counted.ahead, "commit", "commits"), base,
    }));
}

/// `current` has every commit of `other`: "main is already up to date with feature".
pub fn upToDate(a: Allocator, current: []const u8, other: []const u8) []const u8 {
    return must(a.print("{s} is already up to date with {s}", .{ current, other }));
}

/// What picking `commit`, by its name, onto `branch` does.
pub fn cherryPickStatus(a: Allocator, commit: []const u8, branch: []const u8) []const u8 {
    return must(a.print("This will apply {s} to {s}", .{ commit, branch }));
}

/// What the conflicts dialog says under its rows while a file is conflicted.
pub const resolve_elsewhere = "Resolve the files with your tool of choice, or close this dialog to resolve them later.";

/// How the conflicts dialog names a side of an operation: by `name` in the choices of a row,
/// "Use the modified file from main", and with `where` before the name in what the conflict is,
/// "deleted on main".
const SideName = struct { where: []const u8, name: []const u8 };

/// The model of the conflicts dialog of the status `s`: the operation that waits on its branch,
/// the files still conflicted and those resolved, and its words. At a patch a `git am` or a
/// rebase that applies patches stopped at that is not applied, it says so, has no rows, and skips
/// in place of continuing; a rebase's patch is a commit, applied to the base
/// (docs/adr/index.md#0177,
/// docs/adr/index.md#0181).
pub fn conflictsDialog(a: Allocator, s: t.Status) t.ConflictsModel {
    if (s.patchNotApplied) return if (s.operation == .rebase) .{
        .operation = s.operation,
        .conflicts = &.{},
        .title = "Commit not applied",
        .summary = notAppliedSummary(a, s.patch, "commit", "the base"),
        .abortButton = "Abort Rebase",
        .skipButton = "Skip Commit",
    } else .{
        .operation = s.operation,
        .conflicts = &.{},
        .title = "Patch not applied",
        .summary = notAppliedSummary(a, s.patch, "patch", s.branch),
        .abortButton = "Abort Applying Patches",
        .skipButton = "Skip Patch",
    };
    const operation = s.operation;
    const branch = s.branch;
    const conflicted = s.conflicts;
    const resolved = s.resolved;
    const left = conflicted.len;
    const current: SideName = .{ .where = "on", .name = branch };
    // A side is named by a branch where GitHub Desktop names one, and by GitDesk's words where
    // git keeps none
    // (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
    const merged: SideName = if (s.mergedBranch) |name|
        .{ .where = "on", .name = name }
    else
        .{ .where = "on", .name = "the merged branch" };
    const rebased: SideName = if (s.rebasedBranch) |name|
        .{ .where = "on", .name = name }
    else
        .{ .where = "in", .name = "the commit applied" };
    // Nothing is said of resolving where no file was conflicted: at an `edit` step, and at a pick
    // that brings nothing
    // (docs/adr/index.md#0188).
    const summary: ?[]const u8 = if (left > 0)
        must(a.print("{d} conflicted {s}", .{ left, plural(left, "file", "files") }))
    else if (resolved.len > 0)
        "All conflicted files have been resolved"
    else
        null;
    const words: struct { []const u8, SideName, SideName, ?[]const u8, ?[]const u8 } =
        switch (operation orelse .conflictsLeft) {
            .merge => .{
                "Resolve conflicts before Merge",
                current,
                merged,
                "Abort Merge",
                "Continue Merge",
            },
            // A rebase replays the commits of the branch on the base: HEAD is the base, and the
            // commit applied is of the branch rebased.
            .rebase => .{
                "Resolve conflicts before Rebase",
                .{ .where = "on", .name = "the base" },
                rebased,
                "Abort Rebase",
                "Continue Rebase",
            },
            .cherryPick => .{
                "Resolve conflicts before Cherry-pick",
                current,
                .{ .where = "in", .name = "the picked commit" },
                "Abort Cherry-pick",
                "Continue Cherry-pick",
            },
            .revert => .{
                "Resolve conflicts before Revert",
                current,
                .{ .where = "by", .name = "the revert" },
                "Abort Revert",
                "Continue Revert",
            },
            // A patch is applied to the current branch, as a picked commit is.
            .am => .{
                "Resolve conflicts before Applying Patches",
                current,
                .{ .where = "in", .name = "the patch" },
                "Abort Applying Patches",
                "Continue Applying Patches",
            },
            // Nothing waits to be continued or aborted: the conflicts are resolved, or left as
            // they are
            // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
            .conflictsLeft => .{
                "Resolve conflicts",
                current,
                .{ .where = "in", .name = "the incoming changes" },
                null,
                null,
            },
        };
    const head, const incoming = .{ words[1], words[2] };
    const rows = must(a.alloc(t.ConflictedFile, conflicted.len));
    for (rows, conflicted) |*row, c| {
        const file: t.Path = .{ .path = c.path };
        const both_deleted = c.head == .deleted and c.incoming == .deleted;
        row.* = .{
            .path = c.path,
            .folder = file.folder(),
            .name = file.name(),
            .conflict = conflictOf(a, c, head, incoming),
            .useHead = if (both_deleted) "Delete the file" else useSide(a, c.head, head),
            .useIncoming = if (both_deleted) null else useSide(a, c.incoming, incoming),
        };
    }
    // The files resolved, under the conflicted ones
    // (docs/adr/index.md#0173).
    const done = must(a.alloc(t.ResolvedFile, resolved.len));
    for (done, resolved) |*row, path| {
        const file: t.Path = .{ .path = path };
        row.* = .{ .path = path, .folder = file.folder(), .name = file.name(), .resolution = "Resolved" };
    }
    return .{
        .operation = operation,
        .conflicts = rows,
        .resolved = done,
        .title = words[0],
        .summary = summary,
        .elsewhere = if (left > 0) resolve_elsewhere else null,
        .abortButton = words[3],
        .continueButton = words[4],
    };
}

/// What the conflicts dialog says of a patch that is not applied, `what` it is, named by its
/// `subject` where it is known, on `branch`.
fn notAppliedSummary(a: Allocator, subject: ?[]const u8, what: []const u8, branch: []const u8) []const u8 {
    const patch = if (subject) |said|
        must(a.print("\u{201c}{s}\u{201d}", .{said}))
    else
        must(a.print("the current {s}", .{what}));
    return must(a.print(
        "None of the changes of {s} are in {s}: they don't apply to its files, " ++
            "or each conflict was resolved to {s}'s side.",
        .{ patch, branch, branch },
    ));
}

/// What each side did to the conflicted file `c`, the sides named `head` and `incoming`:
/// "Modified on main, deleted on the merged branch", "Added on main and on the merged branch".
fn conflictOf(a: Allocator, c: t.Conflict, head: SideName, incoming: SideName) []const u8 {
    const did: []const u8 = switch (c.head) {
        .modified => "Modified",
        .added => "Added",
        .deleted => "Deleted",
    };
    if (c.head == c.incoming) return must(a.print("{s} {s} {s} and {s} {s}", .{
        did, head.where, head.name, incoming.where, incoming.name,
    }));
    const it_did: []const u8 = switch (c.incoming) {
        .modified => "modified",
        .added => "added",
        .deleted => "deleted",
    };
    return must(a.print("{s} {s} {s}, {s} {s} {s}", .{
        did, head.where, head.name, it_did, incoming.where, incoming.name,
    }));
}

/// The choice that takes the side named `side`, which did `change` to the file.
fn useSide(a: Allocator, change: t.SideChange, side: SideName) []const u8 {
    return switch (change) {
        .modified => must(a.print("Use the modified file from {s}", .{side.name})),
        .added => must(a.print("Use the added file from {s}", .{side.name})),
        .deleted => must(a.print("Delete the file, as {s} did", .{side.name})),
    };
}

/// The title of the remote's button: what a click does with the remote `remote`, named where it
/// is known, or what the call of `busy` that runs does.
pub fn remoteButton(a: Allocator, action: t.RemoteAction, busy: ?M.Operation, remote: ?[]const u8) []const u8 {
    if (busy) |op| return switch (op) {
        .@"Op.Fetch" => named(a, "Fetching", remote),
        .@"Op.Pull", .@"Op.StashAndPull" => named(a, "Pulling", remote),
        .@"Op.Push", .@"Op.ForcePush" => named(a, "Pushing to", remote),
        .@"Op.PublishBranch", .@"Op.SaveRepositorySettings" => "Publishing branch",
        .@"Op.CloneRepository" => "Cloning a repository",
        else => "Working",
    };
    return switch (action) {
        .addRemote => "Add remote",
        .publish => "Publish branch",
        .push => named(a, "Push", remote),
        .pull => named(a, "Pull", remote),
        .fetch => named(a, "Fetch", remote),
    };
}

/// What a push takes to the remote: the commits ahead of it, and the tags made in GitDesk that
/// wait for it (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
pub const Ahead = struct {
    commits: u32,
    tags: u32 = 0,
};

/// What a click on the remote's button does, as its help, with the commits and the tags it moves
/// and the remote `remote`, named where it is known: "Push 2 commits and 1 tag to origin", "Push 1
/// tag to origin", "Fetch the latest changes from origin"; "Hang on…" while a call of the remote
/// runs, whose title says which, as GitHub Desktop's button says then.
pub fn remoteHelp(
    a: Allocator,
    action: t.RemoteAction,
    busy: bool,
    ahead: Ahead,
    behind: u32,
    remote: ?[]const u8,
) []const u8 {
    if (busy) return "Hang on\u{2026}";
    const name = remote orelse "the remote";
    return switch (action) {
        .addRemote => "Add the URL of a remote, to publish this repository",
        .publish => must(a.print("Publish this branch to {s}", .{name})),
        .push => {
            const commits = must(a.print("{d} {s}", .{ ahead.commits, plural(ahead.commits, "commit", "commits") }));
            const tags = must(a.print("{d} {s}", .{ ahead.tags, plural(ahead.tags, "tag", "tags") }));
            if (ahead.tags == 0) return must(a.print("Push {s} to {s}", .{ commits, name }));
            if (ahead.commits == 0) return must(a.print("Push {s} to {s}", .{ tags, name }));
            return must(a.print("Push {s} and {s} to {s}", .{ commits, tags, name }));
        },
        .pull => must(a.print("Pull {d} {s} from {s}", .{ behind, plural(behind, "commit", "commits"), name })),
        .fetch => must(a.print("Fetch the latest changes from {s}", .{name})),
    };
}

/// `verb` and the remote it acts on, if it is known: "Fetch origin", "Fetch".
fn named(a: Allocator, verb: []const u8, remote: ?[]const u8) []const u8 {
    const name = remote orelse return verb;
    return must(a.print("{s} {s}", .{ verb, name }));
}

/// The counts of the remote's button: "2↑", "1↓", "2↑ 1↓"; null while both are 0. What is ahead
/// counts the commits and the tags that wait for the push, as GitHub Desktop counts them (ADR 0253).
pub fn remoteBadge(a: Allocator, ahead: u32, behind: u32) ?[]const u8 {
    if (ahead == 0 and behind == 0) return null;
    if (behind == 0) return must(a.print("{d}\u{2191}", .{ahead}));
    if (ahead == 0) return must(a.print("{d}\u{2193}", .{behind}));
    return must(a.print("{d}\u{2191} {d}\u{2193}", .{ ahead, behind }));
}

/// The count beside the title of a row of the sidebar: "12"; null for 0.
pub fn areaBadge(a: Allocator, count: usize) ?[]const u8 {
    if (count == 0) return null;
    return must(a.print("{d}", .{count}));
}

/// The items of the menu under the remote's button, which name `remote` where it is known.
pub fn remoteMenu(a: Allocator, remote: ?[]const u8) struct { t.MenuItem, t.MenuItem } {
    const name = remote orelse "the remote";
    return .{
        .{
            .title = named(a, "Fetch", remote),
            .description = must(a.print("Fetch the latest changes from {s}", .{name})),
        },
        .{
            .title = named(a, "Force push", remote),
            .description = must(a.print("Overwrite any changes on {s} with your local changes", .{name})),
        },
    };
}

/// What the field that picks a branch to compare with says while none is picked.
pub const select_branch_to_compare = "Select Branch to Compare\u{2026}";
/// What it says where there is no branch but the current one.
pub const no_branches_to_compare = "No Branches to Compare";

/// A tab of a comparison with the number of its commits: "Ahead (1)", "Behind (2)".
pub fn compareTab(a: Allocator, tab: t.CompareTab, count: usize) []const u8 {
    return must(a.print("{s} ({d})", .{ if (tab == .ahead) "Ahead" else "Behind", count }));
}

/// The counts of a branch to compare with, behind first, as GitHub Desktop's
/// `CompareBranchListItem` shows them: "0↓ 3↑".
pub fn compareBadge(a: Allocator, counts: t.AheadBehind) []const u8 {
    return must(a.print("{d}↓ {d}↑", .{ counts.behind, counts.ahead }));
}

/// What the tab `tab` of the comparison with `branch` says while it lists no commit.
pub fn compareEmpty(a: Allocator, tab: t.CompareTab, branch: []const u8) []const u8 {
    return switch (tab) {
        .behind => must(a.print("Your branch is up to date with the compared branch ({s})", .{branch})),
        .ahead => must(a.print("The compared branch ({s}) is up to date with your branch", .{branch})),
    };
}

/// What the comparison's button does by `strategy`: bring the `behind` commits of `branch` into
/// `current`, which has `ahead` commits `branch` hasn't.
pub fn compareMerge(
    a: Allocator,
    strategy: t.MergeStrategy,
    behind: usize,
    ahead: usize,
    branch: []const u8,
    current: []const u8,
) []const u8 {
    const commits = plural(behind, "commit", "commits");
    return switch (strategy) {
        .merge => must(a.print("This will merge {d} {s} from {s} into {s}", .{ behind, commits, branch, current })),
        .squash => must(a.print("This will squash {d} {s} from {s} into one commit on {s}", .{
            behind, commits, branch, current,
        })),
        .rebase => if (ahead == 0)
            must(a.print("This will move {s} up to {s}", .{ current, branch }))
        else
            must(a.print("This will update {s} by applying its {d} {s} on top of {s}", .{
                current, ahead, plural(ahead, "commit", "commits"), branch,
            })),
    };
}

/// The compared branch where no comparison names one.
pub const the_compared_branch = "the compared branch";

/// What `strategy` does with the compared `branch` and the current branch `current`, as the menu
/// of the strategies describes it, whatever the commits are.
pub fn strategyDescription(
    a: Allocator,
    strategy: t.MergeStrategy,
    branch: []const u8,
    current: []const u8,
) []const u8 {
    return switch (strategy) {
        .merge => must(a.print("The commits of {s} are added to {s} with a merge commit", .{ branch, current })),
        .squash => must(a.print("The commits of {s} are combined into one commit on {s}", .{ branch, current })),
        .rebase => must(a.print("The commits of {s} are applied again on top of {s}", .{ current, branch })),
    };
}

/// What a worktree has checked out: its branch, or the commit `head` without one, by the first
/// characters of its sha: "Detached at 4e99f16".
pub fn checkedOut(a: Allocator, branch: ?[]const u8, head: ?[]const u8) []const u8 {
    if (branch) |name| return name;
    const sha = head orelse return "Detached";
    return must(a.print("Detached at {s}", .{sha[0..@min(sha.len, 7)]}));
}

/// How many commits a history has: "1 commit", "70 commits".
pub fn commitCount(a: Allocator, count: usize) []const u8 {
    return must(a.print("{d} {s}", .{ count, plural(count, "commit", "commits") }));
}

/// How many files changed, in the working tree or in selected commits: "1 changed file",
/// "3 changed files".
pub fn changedFiles(a: Allocator, count: usize) []const u8 {
    return must(a.print("{d} changed {s}", .{ count, plural(count, "file", "files") }));
}

/// How many changed files the changes view lists, `shown` of `total`, as its header says it: all of
/// them alone while the filter hides none, "12 changed files", else "3 of 12 changed files"
/// (docs/adr/index.md#0153).
pub fn shownFiles(a: Allocator, shown: usize, total: usize) []const u8 {
    if (shown == total) return changedFiles(a, total);
    return must(a.print("{d} of {d} changed {s}", .{ shown, total, plural(total, "file", "files") }));
}

/// Why the changes view lists no file while the working tree has `total` changed files: the filter
/// hides them all.
pub fn filterHidesAll(a: Allocator, total: usize) []const u8 {
    if (total == 1) return "The changed file doesn't match the filter";
    return must(a.print("None of the {d} changed files matches the filter", .{total}));
}

/// An option of the filter with how many changed files it holds for: "New files (3)".
pub fn filterOption(a: Allocator, option: t.FilterOption, count: u32) []const u8 {
    return must(a.print("{s} ({d})", .{ option.text(), count }));
}

/// An option of the next commit as its menu offers it.
pub fn commitOption(option: t.CommitOption) []const u8 {
    return switch (option) {
        .bypassHooks => "Bypass Commit Hooks",
        .signedOffBy => "Add Signed-off-by",
        .allowEmpty => "Allow Empty Commit",
    };
}

/// How many options of the next commit are on, as the button of their menu shows it: "1 option",
/// "2 options".
pub fn commitOptionsOn(a: Allocator, count: usize) []const u8 {
    return must(a.print("{d} {s}", .{ count, plural(count, "option", "options") }));
}

/// The item of a commit's menu that deletes its `tags`: "Delete Tag v1", "Delete Tags v1 and v2".
pub fn deleteTags(a: Allocator, tags: []const []const u8) ?[]const u8 {
    if (tags.len == 0) return null;
    return must(a.print("Delete {s} {s}", .{ plural(tags.len, "Tag", "Tags"), listed(a, tags) }));
}

/// The item of a commit's menu that moves `count` commits by the keyboard: "Reorder Commit",
/// "Reorder 3 Commits…"
/// (docs/adr/index.md#0184).
pub fn reorderCommits(a: Allocator, count: usize) []const u8 {
    if (count == 1) return M.texts.reorder_commit;
    return must(a.print("Reorder {d} Commits\u{2026}", .{count}));
}

/// What a move by the keyboard moves, as its hint says it: "Moving: Fix it" of one commit by its
/// `summary`, "Moving 3 commits". It names no key.
pub fn moving(a: Allocator, count: usize, summary: ?[]const u8) []const u8 {
    if (count == 1) if (summary) |one| return must(a.print("Moving: {s}", .{one}));
    return must(a.print("Moving {d} {s}", .{ count, plural(count, "commit", "commits") }));
}

/// When `author` wrote a commit, in their time zone: "2026-11-17 14:03", with the zone after it
/// if `zone`: "2026-11-17 14:03 +0100".
pub fn date(a: Allocator, author: t.Author, zone: bool) []const u8 {
    const day_seconds = std.time.s_per_day;
    const there = author.time +| @as(i64, author.offset) * std.time.s_per_min;
    const seconds: u32 = @intCast(@mod(there, day_seconds));
    const year, const month, const day = civil(@divFloor(there, day_seconds));
    const shown = must(a.print("{d}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}", .{
        year, @as(u32, @intCast(month)), @as(u32, @intCast(day)), seconds / 3600, seconds % 3600 / 60,
    }));
    if (!zone) return shown;
    const east = author.offset >= 0;
    const minutes: u16 = @abs(author.offset);
    return must(a.print("{s} {s}{d:0>2}{d:0>2}", .{ shown, if (east) "+" else "-", minutes / 60, minutes % 60 }));
}

/// The year, month and day of the day `days` after 1970-01-01, in the proleptic Gregorian
/// calendar (Howard Hinnant's `civil_from_days`). `std.time.epoch` counts unsigned seconds from
/// 1970 in a year of 16 bits, and a date in the author's zone can fall before 1970.
fn civil(days: i64) struct { i64, i64, i64 } {
    const z = days + 719468;
    const era = @divFloor(z, 146097);
    const of_era = z - era * 146097;
    const year_of_era = @divFloor(of_era - @divFloor(of_era, 1460) + @divFloor(of_era, 36524) -
        @divFloor(of_era, 146096), 365);
    const of_year = of_era - (365 * year_of_era + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100));
    const shifted = @divFloor(5 * of_year + 2, 153); // March is 0
    const day = of_year - @divFloor(153 * shifted + 2, 5) + 1;
    const month = if (shifted < 10) shifted + 3 else shifted - 9;
    const year = year_of_era + era * 400;
    return .{ if (month <= 2) year + 1 else year, month, day };
}

/// How long before a time `now` something was, as a time is worded by it
/// (docs/adr/index.md#0152): the whole minutes, hours or
/// days counted down, under a minute or after `now` none, and from seven days on no count.
pub const Age = union(enum) {
    justNow,
    minutes: u32,
    hours: u32,
    days: u32,
    /// Seven days or more: the date says it.
    dated,

    /// The age of the time `at`, in seconds since 1970-01-01 00:00 UTC as git keeps it, at the
    /// time `now` the model has, in milliseconds since then: a time after it is the present.
    pub fn of(at: i64, now: i64) Age {
        const ms_per_min = std.time.ms_per_min;
        const past = now -| (at *| std.time.ms_per_s);
        if (past < ms_per_min) return .justNow;
        if (past < std.time.ms_per_hour) return .{ .minutes = @intCast(@divFloor(past, ms_per_min)) };
        if (past < std.time.ms_per_day) return .{ .hours = @intCast(@divFloor(past, std.time.ms_per_hour)) };
        if (past < std.time.ms_per_week) return .{ .days = @intCast(@divFloor(past, std.time.ms_per_day)) };
        return .dated;
    }
};

/// How long before `now` the time `at` was, in words: "just now", "1 minute ago", "3 hours ago",
/// "6 days ago"; null from seven days on, where a date says it, and before the model has a time
/// (`now` null), where a date says it too
/// (docs/adr/index.md#0158).
pub fn ago(a: Allocator, at: i64, now: ?i64) ?[]const u8 {
    return switch (Age.of(at, now orelse return null)) {
        .justNow => "just now",
        .minutes => |n| must(a.print("{d} {s} ago", .{ n, plural(n, "minute", "minutes") })),
        .hours => |n| must(a.print("{d} {s} ago", .{ n, plural(n, "hour", "hours") })),
        .days => |n| must(a.print("{d} {s} ago", .{ n, plural(n, "day", "days") })),
        .dated => null,
    };
}

/// When `author` wrote a commit, as of `now`: how long ago, and from seven days on, or without a
/// time, the date in their time zone: "3 hours ago", "2026-11-17 14:03".
pub fn when(a: Allocator, author: t.Author, now: ?i64) []const u8 {
    return ago(a, author.time, now) orelse date(a, author, false);
}

/// Who wrote a commit and when, as a row of the history says it as of `now`:
/// "Ada Lovelace · 3 hours ago", "Ada Lovelace · 2026-11-17 14:03".
pub fn byline(a: Allocator, author: t.Author, now: ?i64) []const u8 {
    return must(a.print("{s} \u{00b7} {s}", .{ author.name, when(a, author, now) }));
}

/// When the repository was last fetched, as the remote's button says it as of `now`: "Last
/// fetched 5 minutes ago", from seven days on, or without a time, the date in UTC, which is the
/// zone a fetch has: "Last fetched 2026-11-10 14:03 UTC"; "Never fetched" for `fetched` null.
/// `fetched` is in seconds since 1970-01-01 00:00 UTC.
pub fn lastFetched(a: Allocator, fetched: ?i64, now: ?i64) []const u8 {
    const at = fetched orelse return "Never fetched";
    if (ago(a, at, now)) |words| return must(a.print("Last fetched {s}", .{words}));
    return must(a.print("Last fetched {s} UTC", .{date(a, .{ .name = "", .email = "", .time = at }, false)}));
}

/// The author of a commit, as its details name them: "Ada Lovelace <ada@example.com>".
pub fn authorName(a: Allocator, author: t.Author) []const u8 {
    return must(a.print("{s} <{s}>", .{ author.name, author.email }));
}

/// The initials of a name, for an avatar: the first letter of its first word and of its last,
/// in capitals: "AL" of "Ada Lovelace", "G" of "grace". A letter outside ASCII is kept as it is.
/// Null for a name without a word.
pub fn initials(a: Allocator, name: []const u8) ?[]const u8 {
    var words = std.mem.tokenizeAny(u8, name, &std.ascii.whitespace);
    const first = words.next() orelse return null;
    var last = first;
    while (words.next()) |word| last = word;
    var out: std.ArrayList(u8) = .empty;
    must(out.appendSlice(a, initial(first)));
    if (last.ptr != first.ptr) must(out.appendSlice(a, initial(last)));
    for (out.items) |*c| c.* = std.ascii.toUpper(c.*);
    return out.items;
}

/// The first character of `word`, whole: the bytes of its first code point.
fn initial(word: []const u8) []const u8 {
    const len = std.unicode.utf8ByteSequenceLength(word[0]) catch 1;
    return word[0..@min(len, word.len)];
}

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
        .@"Op.LoadCompare" => "Couldn't compare the branches",
        .@"Op.Fetch" => "Couldn't fetch",
        // A change of the settings, which applies at once (ADR 0260).
        .@"Op.SaveSettings" => "Couldn't save the settings",
        // A command that failed, whose restore of the stash left conflicts (ADR 0248).
        .@"Op.StashAndCheckout" => "Couldn't switch branch",
        .@"Op.StashAndRebase" => "Couldn't rebase",
        .@"Op.StashAndReorder" => "Couldn't reorder the commits",
        .@"Op.StashAndSquash" => "Couldn't squash the commits",
        .@"Op.StashAndPull" => "Couldn't pull",
        else => "Something went wrong",
    };
    if (cause.len == 0) return must(a.dupe(u8, what));
    return must(a.print("{s}: {s}", .{ what, cause }));
}

/// The title of the alert of the app's error, which no window shows: what failed, the call of
/// `op`, one of the operations whose error can stay the app's, as `errorTitle` titles the error
/// dialog.
pub fn appErrorTitle(op: M.FailedInTheApp) []const u8 {
    return switch (op) {
        .@"Op.OpenHelp" => "Couldn't Open the Page",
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
        .@"Op.CherryPick" => "Couldn't Cherry-Pick",
        .@"Op.CloneRepository" => "Couldn't Clone the Repository",
        .@"Op.Commit" => "Couldn't Commit",
        .@"Op.CompleteWelcome" => "Couldn't Save Your Name and Email",
        .@"Op.ContinueOperation" => "Couldn't Continue",
        .@"Op.CopyToClipboard" => "Couldn't Copy",
        .@"Op.CreateBranch" => "Couldn't Create the Branch",
        .@"Op.CreateRepository" => "Couldn't Create the Repository",
        .@"Op.CreateTag" => "Couldn't Create the Tag",
        .@"Op.DeleteBranch" => "Couldn't Delete the Branch",
        .@"Op.DeleteTag" => "Couldn't Delete the Tag",
        .@"Op.DiscardChanges" => "Couldn't Discard the Changes",
        .@"Op.DiscardStash" => "Couldn't Discard the Stash",
        .@"Op.Fetch" => "Couldn't Fetch",
        .@"Op.FilterChanges", .@"Op.RefreshStatus" => "Couldn't Read the Changes",
        .@"Op.ForcePush" => "Couldn't Force Push",
        .@"Op.IgnorePath" => "Couldn't Ignore the File",
        .@"Op.ListPrograms" => "Couldn't List the Editors and Terminals",
        .@"Op.LoadCompare", .@"Op.ShowCompareTab" => "Couldn't Compare the Branches",
        .@"Op.LoadDiff" => "Couldn't Load the Diff",
        .@"Op.LoadHistory", .@"Op.ShowHistory" => "Couldn't Load the History",
        .@"Op.LoadRepositorySettings" => "Couldn't Load the Repository Settings",
        .@"Op.Merge" => "Couldn't Merge",
        .@"Op.OpenConflictExternally", .@"Op.OpenExternal" => "Couldn't Open It",
        .@"Op.SwitchRepository" => "Couldn't Open the Repository",
        .@"Op.PublishBranch" => "Couldn't Publish the Branch",
        .@"Op.Pull", .@"Op.StashAndPull" => "Couldn't Pull",
        .@"Op.Push" => "Couldn't Push",
        .@"Op.Rebase", .@"Op.StashAndRebase" => "Couldn't Rebase",
        .@"Op.RemoveAlias", .@"Op.SetRepositoryAlias" => "Couldn't Change the Alias",
        .@"Op.RemoveRepository" => "Couldn't Remove the Repository",
        .@"Op.RemoveWorktree" => "Couldn't Remove the Worktree",
        .@"Op.RenameBranch" => "Couldn't Rename the Branch",
        .@"Op.ResetToCommit" => "Couldn't Reset to the Commit",
        .@"Op.ResolveConflictedFile" => "Couldn't Resolve the File",
        .@"Op.RestoreStash" => "Couldn't Restore the Stash",
        .@"Op.RevertCommit" => "Couldn't Revert the Commit",
        .@"Op.ApplySetting",
        .@"Op.ShowSettingsPane",
        .@"Op.SaveSettings",
        .@"Op.SaveDiffSettings",
        .@"Op.SetCommitOption",
        .@"Op.SetMergeStrategy",
        .@"Op.ToggleDontShowAgain",
        => "Couldn't Save the Settings",
        .@"Op.SaveRepositorySettings" => "Couldn't Save the Repository Settings",
        .@"Op.ShowBranch" => "Couldn't Show the Branch",
        .@"Op.SkipPatch" => "Couldn't Skip the Patch",
        .@"Op.SquashCommits", .@"Op.StashAndSquash" => "Couldn't Squash the Commits",
        .@"Op.StashAll" => "Couldn't Stash the Changes",
        .@"Op.StopAmend" => "Couldn't Stop the Amend",
        .@"Op.SwitchWorktree" => "Couldn't Switch Worktree",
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
        .@"Git.Missing", .@"Repository.Locked", .@"Repository.Missing", .@"Remote.Failed" => true,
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
    pub const RemoteCommand = enum { fetch, push, clone, deletion };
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
            .{keyPath(a, asked.key, home)},
        )),
        .host => |asked| must(a.print(
            "it asked whether to trust the host {s}, whose {s} key has the fingerprint {s}, and nothing answered.",
            .{ asked.host, asked.keyType, asked.fingerprint },
        )),
        .other => |asked| must(a.print("it asked \"{s}\", and nothing answered.", .{gitQuestion(a, asked.text)})),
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
    const name: []const u8 = &@as([ssh_key_path_max - folder.len]u8, @splat('k'));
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
        .@"Op.LoadDiff",
        .@"Op.LoadHistory",
        .@"Op.LoadCompare",
        => {},
        else => return "Reading the changes\u{2026}",
    };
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
        .@"Op.SwitchWorktree" => "Opening the worktree\u{2026}",
        .@"Op.AddWorktree" => "Adding the worktree\u{2026}",
        .@"Op.RemoveWorktree" => "Removing the worktree\u{2026}",
        .@"Op.RefreshStatus" => "Reading the changes\u{2026}",
        .@"Op.LoadDiff" => "Loading the diff\u{2026}",
        .@"Op.ShowBranch" => "Loading the history\u{2026}",
        .@"Op.Fetch" => "Fetching\u{2026}",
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
        .@"Op.StashAndRebase", .@"Op.StashAndReorder", .@"Op.StashAndSquash" => switch (waits_for) {
            .@"Git.StashPush" => "Stashing the changes\u{2026}",
            .@"Git.StashPop" => "Restoring the stashed changes\u{2026}",
            else => "Rebasing\u{2026}",
        },
        .@"Op.StashAndPull" => switch (waits_for) {
            .@"Git.StashPush" => "Stashing the changes\u{2026}",
            .@"Git.StashPop" => "Restoring the stashed changes\u{2026}",
            else => "Pulling\u{2026}",
        },
        .@"Op.CherryPick" => "Cherry-picking\u{2026}",
        .@"Op.SkipPatch" => if (waiting == .rebase) "Skipping the commit\u{2026}" else "Skipping the patch\u{2026}",
        .@"Op.StashAll" => "Stashing the changes\u{2026}",
        .@"Op.DiscardChanges" => "Discarding the changes\u{2026}",
        .@"Op.RemoveRepository" => "Removing the repository\u{2026}",
        .@"Op.LoadRepositorySettings" => "Reading the repository settings\u{2026}",
        .@"Op.SaveRepositorySettings" => if (waits_for == .@"Git.Push")
            "Publishing the branch\u{2026}"
        else
            "Saving the repository settings\u{2026}",
        .@"Op.SaveSettings" => "Saving the settings\u{2026}",
        .@"Op.ListPrograms" => "Opening the settings\u{2026}",
        else => "Working\u{2026}",
    };
}

test "the commit button says what a click commits" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Amend last commit", commitButton(a, true, 2, "main"));
    try std.testing.expectEqualStrings("Commit to main", commitButton(a, false, 0, "main"));
    try std.testing.expectEqualStrings("Commit 1 file to main", commitButton(a, false, 1, "main"));
    try std.testing.expectEqualStrings("Commit 3 files to main", commitButton(a, false, 3, "main"));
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
        "The git at /usr/bin/git is version 2.34.1, and GitDesk needs git 2.36.0 or newer. " ++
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

test "the labels of the changes view" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Branch: main", branchLabel(a, "main"));
    try std.testing.expectEqualStrings("Committed: Fix it", lastCommit(a, "Fix it"));
    try std.testing.expectEqualStrings("Amending: Fix it", amendingCommit(a, "Fix it"));
    try std.testing.expectEqualStrings("Amending the last commit", amendingCommit(a, null));
    try std.testing.expectEqualStrings("Ignore All *.txt Files (Add to .gitignore)", ignoreExtension(a, ".txt"));
    try std.testing.expectEqualStrings("Add Signed-off-by", commitOption(.signedOffBy));
    try std.testing.expectEqualStrings("1 option", commitOptionsOn(a, 1));
    try std.testing.expectEqualStrings("3 options", commitOptionsOn(a, 3));
}

test "the gutter's menu counts the lines it discards" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqual(null, discardLines(a, 0));
    try std.testing.expectEqualStrings("Discard Line\u{2026}", discardLines(a, 1).?);
    try std.testing.expectEqualStrings("Discard 3 Lines\u{2026}", discardLines(a, 3).?);
    // A mark of the gutter says what a click on it does, as `diff.hunk.toggleInclude` toggles.
    try std.testing.expectEqualStrings(
        "Partly included in the next commit: click to include all of it",
        t.Inclusion.text(.some),
    );
}

test "a date is the author's, in their time zone" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    // 2026-11-17 13:03 UTC, written at +0100.
    const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794920580, .offset = 60 };
    try expectEqualStrings("2026-11-17 14:03", date(a, ada, false));
    try expectEqualStrings("2026-11-17 14:03 +0100", date(a, ada, true));
    // A row says the date from seven days on.
    const week_later = (ada.time + std.time.s_per_week) * std.time.ms_per_s;
    try expectEqualStrings("Ada Lovelace \u{00b7} 2026-11-17 14:03", byline(a, ada, week_later));
    const hours_later = (ada.time + 3 * std.time.s_per_hour) * std.time.ms_per_s;
    try expectEqualStrings("Ada Lovelace \u{00b7} 3 hours ago", byline(a, ada, hours_later));
    try expectEqualStrings("Ada Lovelace <ada@example.com>", authorName(a, ada));
    const west: t.Author = .{ .name = "B", .email = "b@x", .time = 1794920580, .offset = -330 };
    try expectEqualStrings("2026-11-17 07:33 -0530", date(a, west, true));
    try expectEqualStrings("1969-12-31 23:59", date(a, .{ .name = "", .email = "", .time = -5 }, false));
    try expectEqualStrings("2000-02-29 00:00", date(a, .{ .name = "", .email = "", .time = 951782400 }, false));
}

test "a time is worded by how long ago it was, counted down, and from seven days on by its date" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    // 2026-11-17 13:03 UTC, written at +0100; `now` is in milliseconds.
    const at: i64 = 1794920580;
    const now = struct {
        fn after(seconds: i64) i64 {
            return (at + seconds) * std.time.ms_per_s;
        }
    }.after;
    const ada: t.Author = .{ .name = "Ada", .email = "ada@example.com", .time = at, .offset = 60 };
    const cases = [_]struct { i64, []const u8 }{
        .{ 0, "just now" },
        .{ 59, "just now" },
        .{ 60, "1 minute ago" },
        .{ 119, "1 minute ago" },
        .{ 59 * 60, "59 minutes ago" },
        .{ 59 * 60 + 59, "59 minutes ago" },
        .{ 3600, "1 hour ago" },
        .{ 2 * 3600, "2 hours ago" },
        .{ 23 * 3600, "23 hours ago" },
        .{ 24 * 3600 - 1, "23 hours ago" },
        .{ 24 * 3600, "1 day ago" },
        .{ 2 * 24 * 3600, "2 days ago" },
        .{ 6 * 24 * 3600, "6 days ago" },
        .{ 7 * 24 * 3600 - 1, "6 days ago" },
        .{ 7 * 24 * 3600, "2026-11-17 14:03" },
        .{ 400 * 24 * 3600, "2026-11-17 14:03" },
        // A time after now, as a clock set wrong has it.
        .{ -1, "just now" },
        .{ -3 * 24 * 3600, "just now" },
    };
    for (cases) |case| try expectEqualStrings(case[1], when(a, ada, now(case[0])));
    // A millisecond under the minute is not yet one.
    try expectEqualStrings("just now", when(a, ada, now(60) - 1));
    try std.testing.expectEqual(Age{ .minutes = 1 }, Age.of(at, now(60)));
    // Times far apart don't overflow.
    try std.testing.expectEqual(Age.dated, Age.of(std.math.minInt(i64), std.math.maxInt(i64)));
    try std.testing.expectEqual(Age.justNow, Age.of(std.math.maxInt(i64), std.math.minInt(i64)));

    try expectEqualStrings("Never fetched", lastFetched(a, null, now(0)));
    try expectEqualStrings("Last fetched just now", lastFetched(a, at, now(30)));
    try expectEqualStrings("Last fetched 1 hour ago", lastFetched(a, at, now(3600)));
    try expectEqualStrings("Last fetched 2026-11-17 13:03 UTC", lastFetched(a, at, now(7 * 24 * 3600)));

    // Before the model has a time, a date says when.
    try expectEqualStrings("2026-11-17 14:03", when(a, ada, null));
    try expectEqualStrings("Last fetched 2026-11-17 13:03 UTC", lastFetched(a, at, null));
}

test "the changes view counts the files that show against all, and the options of the filter count theirs" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("12 changed files", shownFiles(a, 12, 12));
    try expectEqualStrings("3 of 12 changed files", shownFiles(a, 3, 12));
    try expectEqualStrings("0 of 1 changed file", shownFiles(a, 0, 1));
    try expectEqualStrings("The changed file doesn't match the filter", filterHidesAll(a, 1));
    try expectEqualStrings("None of the 12 changed files matches the filter", filterHidesAll(a, 12));
    try expectEqualStrings("Included in commit (3)", filterOption(a, .included, 3));
    try expectEqualStrings("Deleted files (0)", filterOption(a, .deleted, 0));
}

test "the initials of an author are those of the first and the last word of the name" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("AL", initials(a, "Ada Lovelace").?);
    try expectEqualStrings("AL", initials(a, " ada  augusta lovelace ").?);
    try expectEqualStrings("G", initials(a, "grace").?);
    try expectEqualStrings("\u{00e9}B", initials(a, "\u{00e9}mile Borel").?);
    try std.testing.expectEqual(null, initials(a, "  "));
}

test "a move by the keyboard words its item by the commits it moves, and its hint names no key" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Reorder Commit", reorderCommits(a, 1));
    try std.testing.expectEqualStrings("Reorder 3 Commits\u{2026}", reorderCommits(a, 3));
    try std.testing.expectEqualStrings("Moving: Fix it", moving(a, 1, "Fix it"));
    try std.testing.expectEqualStrings("Moving 1 commit", moving(a, 1, null));
    try std.testing.expectEqualStrings("Moving 2 commits", moving(a, 2, null));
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

test "the remote's button and menu name the remote where it is known" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Fetch origin", remoteButton(a, .fetch, null, "origin"));
    try expectEqualStrings("Pull", remoteButton(a, .pull, null, null));
    try expectEqualStrings("Publish branch", remoteButton(a, .publish, null, "origin"));
    try expectEqualStrings("Pushing to upstream", remoteButton(a, .push, .@"Op.ForcePush", "upstream"));
    try expectEqualStrings("2\u{2191} 1\u{2193}", remoteBadge(a, 2, 1).?);
    try std.testing.expectEqual(null, remoteBadge(a, 0, 0));
    try expectEqualStrings("Force push origin", remoteMenu(a, "origin")[1].title);
    try expectEqualStrings("Delete Tags v1 and v2", deleteTags(a, &.{ "v1", "v2" }).?);
    try expectEqualStrings("1 commit", commitCount(a, 1));
    try expectEqualStrings("3 changed files", changedFiles(a, 3));
    try expectEqualStrings("Push 1 commit to origin", remoteHelp(a, .push, false, .{ .commits = 1 }, 0, "origin"));
    // The tags that wait for the push are counted with the commits (ADR 0253).
    const both = remoteHelp(a, .push, false, .{ .commits = 2, .tags = 1 }, 0, "origin");
    try expectEqualStrings("Push 2 commits and 1 tag to origin", both);
    const tags = remoteHelp(a, .push, false, .{ .commits = 0, .tags = 2 }, 0, "origin");
    try expectEqualStrings("Push 2 tags to origin", tags);
    try expectEqualStrings("Pull 2 commits from the remote", remoteHelp(a, .pull, false, .{ .commits = 0 }, 2, null));
    const fetch = remoteHelp(a, .fetch, false, .{ .commits = 0 }, 0, "origin");
    try expectEqualStrings("Fetch the latest changes from origin", fetch);
    const publish = remoteHelp(a, .publish, false, .{ .commits = 0 }, 0, "origin");
    try expectEqualStrings("Publish this branch to origin", publish);
    try expectEqualStrings("Hang on\u{2026}", remoteHelp(a, .push, true, .{ .commits = 1 }, 0, "origin"));
}

test "a banner names what waits and counts the conflicted files" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Resolve 2 conflicted files to continue the merge", banner(a, .merge, 2, false));
    try expectEqualStrings("Resolve 1 conflicted file to continue the cherry-pick", banner(a, .cherryPick, 1, false));
    try expectEqualStrings("All conflicts are resolved: continue the rebase", banner(a, .rebase, 0, false));
    try expectEqualStrings("1 conflicted file left", banner(a, .conflictsLeft, 1, false));
    try expectEqualStrings("Resolve 1 conflicted file to continue applying patches", banner(a, .am, 1, false));
    try expectEqualStrings("All conflicts are resolved: continue applying patches", banner(a, .am, 0, false));
    try expectEqualStrings(
        "The rebase stopped so that you can change a commit. " ++
            "Commit or discard your changes to tracked files, then continue.",
        banner(a, .rebase, 0, true),
    );
    try expectEqualStrings(
        "The patch \u{201c}Change a on topic\u{201d} is not applied: skip it, or abort applying patches",
        patchNotApplied(a, .am, "Change a on topic"),
    );
    try expectEqualStrings(
        "The current patch is not applied: skip it, or abort applying patches",
        patchNotApplied(a, .am, null),
    );
    try expectEqualStrings(
        "The commit \u{201c}Make a executable\u{201d} is not applied: skip it, or abort the rebase",
        patchNotApplied(a, .rebase, "Make a executable"),
    );
    try expectEqualStrings(
        "The current commit is not applied: skip it, or abort the rebase",
        patchNotApplied(a, .rebase, null),
    );
}

test "the conflicts dialog of a patch that is not applied says so, has no rows, and skips in place of continuing" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    var s: t.Status = .{
        .version = 1,
        .branch = "main",
        .defaultBranch = "main",
        .branches = &.{"main"},
        .published = &.{},
        .remote = false,
        .ahead = 0,
        .behind = 0,
        .unpushedTags = 0,
        .changes = &.{},
        .stash = false,
        .operation = .am,
        .patchNotApplied = true,
        .patch = "Change a on topic",
        .conflicts = &.{},
        .resolved = &.{"a.txt"},
        .commits = &.{},
        .totalCommits = 0,
    };
    const model = conflictsDialog(a, s);
    try expectEqualStrings("Patch not applied", model.title);
    try expectEqualStrings(
        "None of the changes of \u{201c}Change a on topic\u{201d} are in main: they don't apply to its files, " ++
            "or each conflict was resolved to main's side.",
        model.summary.?,
    );
    try std.testing.expectEqual(0, model.conflicts.?.len);
    try std.testing.expectEqual(0, model.resolved.len);
    try expectEqualStrings("Skip Patch", model.skipButton.?);
    try expectEqualStrings("Abort Applying Patches", model.abortButton.?);
    try std.testing.expectEqual(null, model.continueButton);
    s.patch = null;
    try expectEqualStrings(
        "None of the changes of the current patch are in main: they don't apply to its files, " ++
            "or each conflict was resolved to main's side.",
        conflictsDialog(a, s).summary.?,
    );
    // A `git am` with a conflict continues, and skips nothing.
    s.patchNotApplied = false;
    s.conflicts = &.{.{ .path = "a.txt", .head = .modified, .incoming = .modified }};
    const conflicted = conflictsDialog(a, s);
    try expectEqualStrings("Continue Applying Patches", conflicted.continueButton.?);
    try std.testing.expectEqual(null, conflicted.skipButton);
}

test "the conflicts dialog speaks of resolving only where a file was conflicted" {
    // docs/adr/index.md#0188
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    const expectEqual = std.testing.expectEqual;
    var s: t.Status = .{
        .version = 1,
        .branch = "main",
        .defaultBranch = "main",
        .branches = &.{"main"},
        .published = &.{},
        .remote = false,
        .ahead = 0,
        .behind = 0,
        .unpushedTags = 0,
        .changes = &.{},
        .stash = false,
        .operation = .cherryPick,
        .conflicts = &.{.{ .path = "a.txt", .head = .modified, .incoming = .modified }},
        .resolved = &.{"b.txt"},
        .commits = &.{},
        .totalCommits = 0,
    };
    // A file conflicted: the count, and the line on resolving elsewhere.
    var model = conflictsDialog(a, s);
    try expectEqualStrings("1 conflicted file", model.summary.?);
    try expectEqualStrings(resolve_elsewhere, model.elsewhere.?);
    // Every file resolved: the summary says so, and the line goes.
    s.conflicts = &.{};
    model = conflictsDialog(a, s);
    try expectEqualStrings("All conflicted files have been resolved", model.summary.?);
    try expectEqual(null, model.elsewhere);
    // A pick that brings nothing, where no file was conflicted: neither, and the title stays.
    s.resolved = &.{};
    model = conflictsDialog(a, s);
    try expectEqual(null, model.summary);
    try expectEqual(null, model.elsewhere);
    try expectEqualStrings("Resolve conflicts before Cherry-pick", model.title);
    // An `edit` step of a rebase: the same.
    s.operation = .rebase;
    s.editing = true;
    model = conflictsDialog(a, s);
    try expectEqual(null, model.summary);
    try expectEqual(null, model.elsewhere);
    try expectEqualStrings("Resolve conflicts before Rebase", model.title);
}

test "the conflicts dialog of a rebase stopped at a commit not applied names the commit and the base" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    var s: t.Status = .{
        .version = 1,
        .branch = "HEAD",
        .defaultBranch = "main",
        .branches = &.{ "main", "topic" },
        .published = &.{},
        .remote = false,
        .ahead = 0,
        .behind = 0,
        .unpushedTags = 0,
        .changes = &.{},
        .stash = false,
        .operation = .rebase,
        .patchNotApplied = true,
        .patch = "Make a executable",
        .conflicts = &.{},
        .commits = &.{},
        .totalCommits = 0,
    };
    const model = conflictsDialog(a, s);
    try expectEqualStrings("Commit not applied", model.title);
    try expectEqualStrings(
        "None of the changes of \u{201c}Make a executable\u{201d} are in the base: they don't apply to its " ++
            "files, or each conflict was resolved to the base's side.",
        model.summary.?,
    );
    try std.testing.expectEqual(0, model.conflicts.?.len);
    try expectEqualStrings("Skip Commit", model.skipButton.?);
    try expectEqualStrings("Abort Rebase", model.abortButton.?);
    try std.testing.expectEqual(null, model.continueButton);
    s.patch = null;
    try expectEqualStrings(
        "None of the changes of the current commit are in the base: they don't apply to its files, " ++
            "or each conflict was resolved to the base's side.",
        conflictsDialog(a, s).summary.?,
    );
}

test "why continuing is not offered is worded for each reason, with the files still conflicted" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Nothing waits to be continued", continueWithheld(a, .nothingWaits, null, 0));
    try expectEqualStrings(
        "Nothing waits to be continued: resolving the last conflicted file ends this",
        continueWithheld(a, .conflictsLeft, .conflictsLeft, 1),
    );
    try expectEqualStrings("Resolve 1 conflicted file first", continueWithheld(a, .conflicted, .merge, 1));
    try expectEqualStrings("Resolve 3 conflicted files first", continueWithheld(a, .conflicted, .merge, 3));
    try expectEqualStrings(
        "Commit or discard your changes to tracked files to continue the rebase",
        continueWithheld(a, .changesAtEditStop, .rebase, 0),
    );
    try expectEqualStrings(
        "None of the patch's changes are applied: skip it instead",
        continueWithheld(a, .patchNotApplied, .am, 0),
    );
    try expectEqualStrings(
        "None of the commit's changes are applied: skip it instead",
        continueWithheld(a, .patchNotApplied, .rebase, 0),
    );
}
