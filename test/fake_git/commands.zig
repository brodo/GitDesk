//! The commands of the fake git: each effect the app core's steps ask for, run the way its
//! executor runs it, the refusals git makes, the conflicts a command stops at, and what an effect
//! the simulator fails or cancels left
//! (docs/adr/index.md#0159).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const M = gitdesk_app.M;
const t = gitdesk_app.t;
const eql = gitdesk_app.eql;
const world_file = @import("world.zig");
const World = world_file.World;
const S = world_file.S;
const Failed = World.Failed;
const Error = World.Error;
const repo_file = @import("repository.zig");
const Repo = repo_file.Repo;
const Commit = repo_file.Commit;
const Entry = repo_file.Entry;
const Edit = repo_file.Edit;
const Link = repo_file.Link;
const Remote = repo_file.Remote;
const Rewrite = repo_file.Rewrite;
const Leftover = repo_file.Leftover;
const conflictAt = repo_file.conflictAt;
const conflicted = repo_file.conflicted;
const detached = repo_file.detached;
const mainOf = repo_file.mainOf;
const changed = repo_file.changed;
const changeOf = repo_file.changeOf;
const unchange = repo_file.unchange;
const Committed = repo_file.Committed;
const textIn = repo_file.textIn;
const setText = repo_file.setText;
const text_file = @import("text.zig");
const branchStash = repo_file.branchStash;
const stashOfBranch = repo_file.stashOfBranch;
const foundBranchStash = repo_file.foundBranchStash;
const infoOf = repo_file.infoOf;
const into = repo_file.into;
const specialOf = repo_file.specialOf;
const tipOf = repo_file.tipOf;
const refIn = repo_file.refIn;
const refName = repo_file.refName;
const setRef = repo_file.setRef;
const dropRef = repo_file.dropRef;
const linkNamed = repo_file.linkNamed;
const upstreamIn = repo_file.upstreamIn;
const dropUpstream = repo_file.dropUpstream;
const placeIn = repo_file.placeIn;
const blobIn = repo_file.blobIn;
const edited = repo_file.edited;
const replayed = repo_file.replayed;
const sameTree = repo_file.sameTree;
const diffTrees = repo_file.diffTrees;
const has = repo_file.has;
const byPath = repo_file.byPath;
const pathsOf = repo_file.pathsOf;
const hasChange = repo_file.hasChange;
const remove = repo_file.remove;
const Patch = repo_file.Patch;
const mailbox_patch = repo_file.mailbox_patch;
const rebased_commit = repo_file.rebased_commit;
const indexIsHead = repo_file.indexIsHead;
const patchesWait = repo_file.patchesWait;
const patchNotApplied = repo_file.patchNotApplied;
const forget = repo_file.forget;

/// A number for the command `effect` that names `named` in `repo`, by the
/// session's seed and the commit HEAD names: what such a command does at random it does again
/// until the history changes, in whatever order the effects of a session end.
pub fn chance(world: *const World, repo: *const Repo, effect: M.Effect, named: []const u8) u64 {
    var hasher: std.hash.Wyhash = .init(world.seed);
    hasher.update(@tagName(effect));
    hasher.update(named);
    hasher.update(tipOf(repo) orelse "");
    return hasher.final();
}

/// Does the command stop at a conflict? One in three does.
pub fn conflicts(world: *const World, repo: *const Repo, effect: M.Effect, named: []const u8) bool {
    return world.chance(repo, effect, named) % 3 == 0;
}

/// A command stopped at a conflict: `repo` is in the middle of
/// `operation`, which has `pending` more commits to apply. For
/// `conflictsLeft` the command is over, and git keeps nothing of it. A rebase that applies patches
/// and waits stops as one still.
pub fn stopAt(world: *World, repo: *Repo, operation: t.Operation, pending: u32) !void {
    const a = world.w();
    repo.applies_patches = repo.applies_patches and operation == .rebase and repo.operation == .rebase;
    repo.operation = if (operation == .conflictsLeft) null else operation;
    repo.pending = pending;
    repo.editing = false;
    repo.squashing = false;
    repo.merge_head = null;
    repo.conflicts.clearRetainingCapacity();
    repo.resolved.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    // Each kind of conflict git names, by the seed: modified by both, added by both, deleted by
    // one side, or by both, as after a rename on each.
    const kind = world.chance(repo, .@"Git.Status", @tagName(operation)) / 7 % 6;
    const head: t.SideChange, const incoming: t.SideChange = switch (kind) {
        0 => .{ .deleted, .modified },
        1 => .{ .modified, .deleted },
        2 => .{ .added, .added },
        3 => .{ .deleted, .deleted },
        else => .{ .modified, .modified },
    };
    // A file both sides have holds git's markers: one to three conflicts, by the seed.
    const conflicts_in_file: u32 = @intCast(1 + world.chance(repo, .@"Git.Status", conflicted) % 3);
    const marked: ?u32 = if (head != .deleted and incoming != .deleted) conflicts_in_file else null;
    try repo.conflicts.append(a, .{ .path = conflicted, .head = head, .incoming = incoming, .marked = marked });
    // The status names a conflicted file as modified, whichever side deleted it.
    if (!changed(repo, conflicted)) {
        try repo.changes.append(a, .{ .path = conflicted, .kind = .modified });
        try repo.applied.append(a, conflicted);
    }
}

/// A rebase of `repo` stopped at an `edit` step, with `pending` more commits to apply: it waits
/// with no conflicted file for the commit to be changed. The changes of the working tree stay.
pub fn stopToEdit(repo: *Repo, pending: u32) void {
    repo.operation = .rebase;
    repo.applies_patches = false;
    repo.pending = pending;
    repo.editing = true;
    repo.squashing = false;
    repo.merge_head = null;
    repo.conflicts.clearRetainingCapacity();
    repo.resolved.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
}

/// A `git am` of `repo` run in a terminal, or a rebase that applies patches, `operation`, stops at
/// the patch of `subject`, which doesn't apply: it changes nothing, and waits with no file
/// conflicted and the index as HEAD has it. `left` are the patches of the mailbox after it, or the
/// commits the rebase has left to pick
/// (docs/adr/index.md#0177,
/// docs/adr/index.md#0181).
pub fn stopNotApplied(
    world: *World,
    repo: *Repo,
    operation: t.Operation,
    subject: []const u8,
    left: []const Patch,
) !void {
    std.debug.assert(operation == .am or operation == .rebase);
    repo.operation = operation;
    repo.applies_patches = operation == .rebase;
    repo.pending = @intCast(left.len);
    repo.editing = false;
    repo.squashing = false;
    repo.merge_head = null;
    repo.conflicts.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    repo.patch = try world.keep(subject);
    repo.patches.clearRetainingCapacity();
    for (left) |patch| try repo.patches.append(world.w(), .{
        .subject = try world.keep(patch.subject),
        .does = patch.does,
        .path = try world.keep(patch.path),
    });
}

/// The `git am` or the rebase that applies patches of `repo` goes on past the patch it stopped at,
/// committed or skipped: each patch left comes in turn and is applied, until one stops, or none is
/// left and the operation is over. git stops at a patch that conflicts or is not applied, and the
/// command that went on to it has done what it was asked
/// (docs/adr/index.md#0187). A patch that
/// adds a file HEAD or the working tree has doesn't apply. The files resolved at the patch before
/// are kept where the next stops not applied, as git keeps them, and forgotten where it stops at a
/// conflict or none is left, where the status names none
/// (`test/fake_git_test.zig`, "a series continued past a conflict resolved").
fn nextPatches(world: *World, repo: *Repo) Error!void {
    const operation = repo.operation.?;
    while (repo.pending != 0) {
        const next: Patch = if (repo.patches.items.len != 0)
            repo.patches.orderedRemove(0)
        else
            .{ .subject = if (operation == .rebase) rebased_commit else mailbox_patch, .does = .conflicts };
        repo.pending -= 1;
        repo.patch = next.subject;
        const applies = switch (next.does) {
            .conflicts => return world.stopAt(repo, operation, repo.pending),
            .notApplied => false,
            .adds => !changed(repo, next.path) and !world.inHead(repo, next.path),
        };
        if (!applies) {
            repo.applied.clearRetainingCapacity();
            return;
        }
        const adds: Edit = .{ .path = next.path, .blob = try world.text(repo_file.patched) };
        _ = try world.commitEdits(repo, next.subject, &.{adds}, world.madeBy(repo));
    }
    repo.operation = null;
    repo.applies_patches = false;
    repo.resolved.clearRetainingCapacity();
}

/// Does a pop of `stash` stop at a conflict in `file` of it? One time in three where the
/// index or the commits since the stash, which changed `since`, changed the file too, if git
/// tracks it.
pub fn popConflicts(world: *const World, repo: *const Repo, since: []const t.ChangedFile, file: t.ChangedFile) bool {
    if (file.kind == .new) return false;
    if (!has(repo.staged.items, file.path) and !hasChange(since, file.path)) return false;
    return world.conflicts(repo, .@"Git.StashPop", file.path);
}

/// The conflict a pop of the stash leaves in its `file`, which the index of `repo` or the
/// commits since the stash, which changed `since`, changed too: the head side is what they did,
/// the incoming side what the stash did, each a deletion or a change. Where both changed it, git's
/// markers mark one conflict.
fn popConflict(repo: *const Repo, since: []const t.ChangedFile, file: t.ChangedFile) t.Conflict {
    const index_change = if (has(repo.staged.items, file.path)) changeOf(repo, file.path) else null;
    const head = index_change orelse for (since) |c| {
        if (eql(c.path, file.path)) break c;
    } else t.ChangedFile{ .path = file.path, .kind = .modified };
    const both = head.kind != .deleted and file.kind != .deleted;
    return .{
        .path = file.path,
        .head = if (head.kind == .deleted) .deleted else .modified,
        .incoming = if (file.kind == .deleted) .deleted else .modified,
        .marked = if (both) 1 else null,
    };
}

/// The stash at `place` of `repo` is popped, as git pops it. As in git, the stash's changes of
/// tracked files are merged, and its untracked files restored, each on its own. The merge is
/// refused where the working tree changed a file the stash holds beyond the index, and stops at a
/// conflict, now and then, where the stash and the index or the commits since both changed one. A
/// pop that conflicts brings the rest of the stash back and leaves the conflicted files with no
/// operation. Untracked files are restored only if none is in the way. A pop that fails in any of
/// these keeps the stash, but for one that conflicts with no untracked file in the way, which git
/// says on stdout alone: the executor drops it then, as GitHub Desktop's `popStashEntry` does.
pub fn popStash(world: *World, a: Allocator, repo: *Repo, place: usize) Error!void {
    const stash = &repo.git.stashes.items[place];
    const base: []const Entry = if (world.commitOf(stash.base)) |c| c.tree else &.{};
    const since = try diffTrees(a, base, world.headTree(repo));
    const in_way = for (stash.files.items) |file| {
        if (file.kind == .new and (changed(repo, file.path) or hasChange(repo.hidden.items, file.path)))
            break file.path;
    } else null;
    const overwritten = for (stash.files.items) |file| {
        if (file.kind != .new and changed(repo, file.path) and !has(repo.staged.items, file.path))
            break file.path;
    } else null;
    const stops = overwritten == null and for (stash.files.items) |file| {
        if (world.popConflicts(repo, since, file)) break true;
    } else false;
    if (stops) {
        repo.resolved.clearRetainingCapacity();
        repo.applied.clearRetainingCapacity();
    }
    for (stash.files.items) |file| {
        // A file git doesn't track comes back where nothing is in its way, though another is in
        // the way of one; the others where no change of the working tree would be overwritten.
        if (file.kind == .new) {
            if (changed(repo, file.path) or hasChange(repo.hidden.items, file.path)) continue;
        } else if (overwritten != null) continue;
        const conflicting = world.popConflicts(repo, since, file);
        if (conflicting and conflictAt(repo.conflicts.items, file.path) == null)
            try repo.conflicts.append(world.w(), popConflict(repo, since, file));
        // Giving the conflicts up sets back what the merge changed, a change in the index before
        // it among them, and keeps the untracked files.
        if (stops and file.kind != .new and (!changed(repo, file.path) or conflicting) and
            !has(repo.applied.items, file.path)) try repo.applied.append(world.w(), file.path);
        if (!changed(repo, file.path)) try bringBack(world, repo, stash, file);
        if (has(stash.added.items, file.path) and !has(repo.staged.items, file.path))
            try repo.staged.append(world.w(), file.path);
        if (eql(file.path, ".gitignore")) try world.ignore(repo, stash.ignored);
    }
    if (overwritten == null and in_way == null) {
        _ = repo.git.stashes.orderedRemove(place);
        if (stops) return world.fail("The stash was restored with conflicts, and dropped.", .{});
        return;
    }
    return world.fail("{s}{s}The stash entry is kept in case you need it again.", .{
        if (overwritten) |path| try world.w().print(
            "error: Your local changes to the following files would be overwritten by merge:\n\t{s}\n" ++
                "Please commit your changes or stash them before you merge.\nAborting\n",
            .{path},
        ) else "",
        if (in_way) |path| try world.w().print(
            "{s} already exists, no checkout\nerror: could not restore untracked files from stash\n",
            .{path},
        ) else "",
    });
}

/// The change `file` of `stash` is one of the working tree of `repo` again, holding what the stash
/// holds of it.
fn bringBack(world: *World, repo: *Repo, stash: *const repo_file.Stash, file: t.ChangedFile) !void {
    try repo.changes.append(world.w(), file);
    if (textIn(stash.texts.items, file.path)) |text| try world.setWorking(repo, file.path, text);
}

/// The command that runs stops at a conflict, as `stopAt` leaves it, and fails.
pub fn stop(world: *World, repo: *Repo, operation: t.Operation, pending: u32) Error {
    world.stopAt(repo, operation, pending) catch |e| return e;
    return world.fail("CONFLICT (content): Merge conflict in {s}", .{conflicted});
}

/// The current branch of `repo` is rebased onto `branch`, which may stop at a conflict, and
/// once more at its next commit. Changes git tracks make it refuse, untracked files don't. The
/// commits the branch has that `branch` lacks are written again on top of it, oldest first,
/// but those whose changes it has; a branch that has none is set to `branch`.
pub fn rebaseOnto(world: *World, a: Allocator, repo: *Repo, effect: M.Effect, branch: []const u8) Error!void {
    try world.noRebase(repo);
    try world.noTrackedChanges(repo, "rebase");
    const onto = refIn(repo.git.branches.items, branch) orelse
        return world.fail("there is no branch named {s}", .{branch});
    return world.rebaseOntoCommit(a, repo, effect, onto, branch);
}

/// The current branch of `repo` is rebased onto the commit `onto`, which `named` names, as
/// `rebaseOnto` does once git found it.
pub fn rebaseOntoCommit(
    world: *World,
    a: Allocator,
    repo: *Repo,
    effect: M.Effect,
    onto: []const u8,
    named: []const u8,
) Error!void {
    const branch = named;
    const ours = tipOf(repo) orelse return world.fail("fatal: invalid upstream '{s}'", .{branch});
    // Up to date, though another git holds the lock of the index.
    if (try world.isAncestor(a, onto, ours)) return;
    try world.indexFree(a, repo);
    if (try world.isAncestor(a, ours, onto)) return world.moveTo(a, repo, onto, "rebase");
    try world.identified(repo);
    const drawn = world.chance(repo, effect, branch);
    if (drawn % 3 == 0) return world.stop(repo, .rebase, @intCast(drawn / 3 % 2));
    const theirs = try world.reach(a, &.{onto});
    const mine = try world.walk(a, &.{ours}, 0, std.math.maxInt(usize));
    var parent = onto;
    var i = mine.len;
    while (i > 0) {
        i -= 1;
        const c = mine[i];
        if (theirs.has(c) or c.merge()) continue;
        const base = world.commitOf(parent).?;
        const tree = try replayed(a, base.tree, &.{c});
        if (sameTree(tree, base.tree)) continue;
        parent = (try world.makeCommit(.{
            .parents = &.{base.sha},
            .tree = tree,
            .summary = c.summary,
            .description = c.description,
            .author = c.author,
        })).sha;
    }
    try world.moveTo(a, repo, parent, "rebase");
}

/// Fails while `repo` has changes of files git tracks, in the index or beyond it, as a rebase
/// does.
pub fn noTrackedChanges(world: *World, repo: *const Repo, command: []const u8) Failed!void {
    for (repo.changes.items) |change| if (change.kind != .new or has(repo.staged.items, change.path)) {
        return world.fail("error: cannot {s}: You have unstaged changes.\nerror: Please commit or stash them.", .{
            command,
        });
    };
}

/// Fails while a rebase of `repo` waits or a file is conflicted: git starts no other rebase
/// then. A cherry-pick or a revert that waits with nothing conflicted is no hindrance.
pub fn noRebase(world: *World, repo: *const Repo) Failed!void {
    if (repo.operation == .rebase) return world.fail("fatal: It seems that there is already a {s} directory", .{
        if (repo.applies_patches) "rebase-apply" else "rebase-merge",
    });
    if (repo.operation == .am)
        return world.fail("fatal: It looks like 'git am' is in progress. Cannot rebase.", .{});
    try world.merged(repo);
}

/// Fails unless `repo` is at rest: git starts no merge, cherry-pick or revert while one of
/// them, or a rebase, waits or a file is conflicted.
pub fn atRest(world: *World, repo: *const Repo) Failed!void {
    if (repo.operation) |operation| return world.fail("a {t} is in progress", .{operation});
    try world.merged(repo);
}

/// Fails where git knows no one to write a commit of `repo` as: neither the repository's own
/// config nor git's global one names someone.
pub fn identified(world: *World, repo: *Repo) Failed!void {
    const who = mainOf(repo).local_identity orelse world.identity;
    if (who == null or who.?.name.len == 0)
        return world.fail("Author identity unknown\n\n*** Please tell me who you are.", .{});
}

/// Fails where a `git am` waits in `repo` and git knows no one to write a commit as: each run of
/// `git am`, a continue, a skip or an abort too, asks for a committer first (`cmd_am` of git's
/// builtin/am.c).
fn amIdentified(world: *World, repo: *Repo) Failed!void {
    if (repo.operation == .am) try world.identified(repo);
}

/// Fails where a command that changes the files `paths` of `repo` would overwrite a change of
/// one: git refuses, and changes nothing. `command` is the word git says it with.
pub fn untouched(world: *World, repo: *const Repo, paths: []const []const u8, command: []const u8) Failed!void {
    for (paths) |path| if (changeOf(repo, path)) |change| {
        const untracked = change.kind == .new and !world.inIndex(repo, path);
        const which = if (untracked)
            "The following untracked working tree files"
        else
            "Your local changes to the following files";
        return world.fail("error: {s} would be overwritten by {s}:\n\t{s}\nAborting", .{ which, command, path });
    };
}

/// Fails while `repo` has conflicted files: git leaves no index that holds them.
pub fn merged(world: *World, repo: *const Repo) Failed!void {
    if (repo.conflicts.items.len != 0) return world.fail("{s} needs merge", .{repo.conflicts.items[0].path});
}

/// The place in `chain`, the commits HEAD continues newest first, of the oldest of the commits
/// `named`, which a reorder or a squash writes again from: each must be a commit of it, and no
/// commit from it on a merge.
pub fn rewritable(world: *World, chain: []const *const Commit, named: []const []const u8) Failed!usize {
    var oldest: usize = 0;
    // git says a commit that is not there is none; the executor refuses one off the branch.
    for (named) |one_named| oldest = @max(oldest, placeIn(chain, one_named) orelse {
        if (world.commitOf(one_named) == null) return world.fail("fatal: Not a valid commit name {s}", .{one_named});
        return world.refuse("{s} is not a commit of the current branch that can be written again", .{one_named});
    });
    for (chain[0 .. oldest + 1]) |c| if (c.merge())
        return world.refuse("the commit {s} is a merge, and is not written again", .{c.sha});
    return oldest;
}

/// The history of `repo` that was `before`, newest first down to its first commit, is
/// written again as `after`, which ends at the same first commit. Counted from the oldest,
/// the commits that keep their place and their parent and take in nothing keep their sha, as
/// git's rebase leaves them; the rest are written again, each with its own changes, and the
/// branch names the newest.
pub fn rewriteHistory(
    world: *World,
    a: Allocator,
    repo: *Repo,
    before: []const *const Commit,
    after: []const Rewrite,
) !void {
    var kept: usize = 0;
    while (kept < @min(before.len, after.len) and after[after.len - 1 - kept].also.len == 0 and
        before[before.len - 1 - kept] == after[after.len - 1 - kept].commit) kept += 1;
    var parent: ?[]const u8 = if (kept != 0) before[before.len - kept].sha else null;
    var i = after.len - kept;
    while (i > 0) {
        i -= 1;
        const step = after[i];
        const base: []const Entry = if (parent) |p| world.commitOf(p).?.tree else &.{};
        const taken = try a.alloc(*const Commit, step.also.len + 1);
        taken[0] = step.commit;
        @memcpy(taken[1..], step.also);
        const parents: []const []const u8 = if (parent) |p| try a.dupe([]const u8, &.{p}) else &.{};
        parent = (try world.makeCommit(.{
            .parents = parents,
            .tree = try replayed(a, base, taken),
            .summary = if (step.message) |message| message.summary else step.commit.summary,
            .description = if (step.message) |message| message.description else step.commit.description,
            .author = step.commit.author,
        })).sha;
    }
    if (parent) |tip| try world.setTip(repo, tip);
}

// ---- the executor ----

/// Runs the effect `job` waits for, the way its executor does.
/// Whether `effect` reads the repository, or changes nothing a status holds: the saved state,
/// git's config and the platform.
pub fn keepsStatus(effect: M.Effect) bool {
    return switch (effect) {
        .@"Git.Status", .@"Git.Diff", .@"Git.Log", .@"Git.Compare", .@"Git.TopLevel" => true,
        .@"Git.Version", .@"Git.RepositorySettings", .@"Git.Identity", .@"Git.SetGlobalConfig" => true,
        .@"State.Read", .@"State.Welcomed", .@"State.Open", .@"State.Forget", .@"State.Rename" => true,
        .@"State.ShowDiffs", .@"State.Settings", .@"State.PromptOff", .@"State.Windows" => true,
        .@"State.TagsToPush" => true,
        .@"Clipboard.Copy", .@"External.Open", .@"Folder.Trash", .@"External.Programs" => true,
        else => false,
    };
}

/// An effect that changes what a status holds is about to change the repository of the
/// call's subject: the status read since is no longer its.
pub fn changing(world: *World, effect: M.Effect, call: u64, subject: ?M.Subject) void {
    if (keepsStatus(effect)) return;
    // A clone and a new repository make one where none is: in a folder that holds one, git refuses
    // them, and the repository stays as it was, its status read since with it. So does the answer
    // to a clone's question, which the clone goes on with.
    if (effect == .@"Git.Clone" or effect == .@"Git.Init") return;
    if (effect == .@"Git.Answer") if (world.waitingOf(call)) |waiting| if (waiting.request == .@"Git.Clone") return;
    const path = (subject orelse return).repository orelse return;
    if (world.find(path)) |repo| world.sharersChanged(repo, false);
}

/// What the worktrees of the repository of `repo` share may have changed: the status read
/// of each since is no longer its. Where `outside` says a change from outside made it, `repo`
/// reports its status, and the others are told by their file watchers, which watch the git
/// folders they share.
pub fn sharersChanged(world: *World, repo: *Repo, outside: bool) void {
    for (world.repos.items) |other| if (other.git == repo.git) {
        if (outside and other == repo) continue;
        other.read_at = null;
        // A command's own call reads the status of its working tree after it (ADR 0137).
        other.after_command = if (!outside and other == repo) .changed else .read;
        if (outside) other.changed_outside = true;
    };
}

pub fn execute(world: *World, a: Allocator, comptime effect: M.Effect, job: *S.Job) !M.ResultOf(effect) {
    const request = @field(job.request.effect.?, @tagName(effect));
    world.changes += 1;
    // Told to stop, a read or a command that talks to a remote is killed, as the executors kill it;
    // a command that writes runs to its end
    // (docs/adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md). A transfer may
    // be killed halfway, and leaves what one the simulator cancels leaves (`leaveWork`).
    const call = job.request.call.id;
    if (job.told_to_stop and killedWhenStopped(effect)) {
        const cause = @tagName(effect) ++ " was told to stop";
        if (comptime transfers(effect)) try leaveKilled(world, a, effect, job, cause);
        // The answer's git is killed with the command that waited for it.
        if (effect == .@"Git.Answer") world.dropWaiting(call);
        return job.fail(.Cancelled, cause);
    }
    // Giving up refuses the question and waits for git's end: it runs no git of its own.
    if (comptime effect == .@"Git.GiveUp") return world.dropWaiting(call);
    world.changing(effect, call, job.request.subject);
    if (try world.lasting(a, effect, request, job.request.subject, job)) |lasted| {
        if (effect == .@"Git.Status") world.unread(request.worktree);
        if (effect == .@"Git.Answer") world.dropWaiting(call);
        return job.fail(lasted.name, lasted.cause);
    }
    // git asks, and waits for the answer (ADR 0252).
    if (comptime M.ResultOf(effect) == t.RemoteEnd) {
        const asked = world.question(effect, request, call, job.aimedAt(Aim)) catch |e| return switch (e) {
            error.Failed => job.fail(world.failed_with, world.cause),
            error.Rejected => unreachable,
            else => |other| other,
        };
        if (asked) |prompt| {
            job.endAs(aimOf(prompt));
            return .{ .prompt = prompt };
        }
    }
    world.in_flight = true;
    defer world.in_flight = false;
    // Something outside may change the repository once the command started. A clone and a new
    // repository run in no repository: one their folder holds stays as it was (`changing`), and so
    // does the answer a clone goes on with.
    const makes = effect == .@"Git.Clone" or effect == .@"Git.Init";
    const answers_clone = if (world.waitingOf(call)) |w| w.request == .@"Git.Clone" else false;
    const in_repository = !(effect == .@"Git.Answer" and answers_clone);
    const of_subject = if (job.request.subject) |s| s.repository else null;
    if (comptime !keepsStatus(effect) and !makes) if (in_repository) if (of_subject) |path| {
        if (world.find(path)) |repo| try world.midway(a, repo, effect, 0);
    };
    const ran = if (comptime effect == .@"Git.Answer")
        world.answered(a, request, call, job.request.subject)
    else
        world.run(a, effect, request, job.request.subject);
    world.in_flight = false;
    try world.settleSubject(job.request.subject);
    return ran catch |e| return switch (e) {
        error.Failed => job.fail(
            world.lockedAfter(if (job.request.subject) |s| s.repository else null),
            world.cause,
        ),
        error.Rejected => job.fail(.@"Git.PushRejected", "the remote has newer commits"),
        else => |other| other,
    };
}

/// Whether the executor of `effect` kills its git when it is told to stop, by a cancel, a close or
/// a quit: a read, and a command that talks to a remote. The others run to their end. The
/// executors say the same (`stoppingOf` of src/exec/executors.zig), which fake_git_test.zig holds.
pub fn killedWhenStopped(effect: M.Effect) bool {
    return switch (effect) {
        .@"State.Read",
        .@"Git.Version",
        .@"Git.Identity",
        .@"Git.Status",
        .@"Git.TopLevel",
        .@"Git.Diff",
        .@"Git.Log",
        .@"Git.Compare",
        .@"Git.RepositorySettings",
        .@"Git.Clone",
        .@"Git.Fetch",
        .@"Git.Push",
        .@"Git.Pull",
        .@"Git.Answer",
        => true,
        else => false,
    };
}

/// The folder at `path` went to the trash: it is gone from the disk, as a repository's folder moved
/// away is (`Away.gone`), and what reads it finds no folder; what a command left there goes with
/// it. The linked worktrees of a repository in it keep their folders, which hold no repository any
/// more, as their git folders were in it; a linked worktree in the trash is one the main one still
/// lists, as git does until it is pruned (`test/fake_git_test.zig`, "a repository's folder in the
/// trash is gone, and its linked worktrees hold no repository" and "a linked worktree's folder in
/// the trash is gone, and the main one lists it still").
fn trash(world: *World, path: []const u8) void {
    world.forgetLeftover(path);
    const repo = world.find(path) orelse return;
    repo.away = .gone;
    if (repo.main == null) for (repo.worktrees.items) |linked| {
        if (world.find(linked)) |tree| tree.away = .not_repository;
    };
}

// ---- git's questions (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md) ----

/// A command that asked, and waits for the answer: what the executors keep by the id of its call.
pub const Waiting = struct {
    call: u64,
    /// The command, which runs once its question is answered.
    request: M.Request,
    /// What it asks now.
    prompt: t.GitPrompt,
    /// How many answers it was handed.
    answers: u8 = 0,
};

/// The key ssh asks the passphrase of, and the host it asks whether to trust, in the world's
/// questions.
const asked_key = "/Users/ada/.ssh/id_ed25519";
const asked_host = "example.com";

/// The ends of a command that talks to a remote that a round of an exploration may aim it at:
/// git's question of each kind (`S.World.of`). A command aimed at one asks it where its request
/// says its call can, in a session that asks or not.
pub const Aim = enum { credentials, passphrase, host, other };

/// The ends `effect` may be aimed at: a question of each kind for a command that talks to a
/// remote, none for the others and for the answer, which asks again as ssh does.
pub fn aims(comptime effect: M.Effect) []const Aim {
    if (comptime M.ResultOf(effect) != t.RemoteEnd or effect == .@"Git.Answer") return &.{};
    return comptime std.enums.values(Aim);
}

/// The end of a question `prompt` is.
pub fn aimOf(prompt: t.GitPrompt) Aim {
    return switch (prompt) {
        .credentials => .credentials,
        .passphrase => .passphrase,
        .host => .host,
        .other => .other,
    };
}

/// What git asks of the command `effect` with `request`, of the call `call`, and then waits: null
/// where it asks nothing. It asks only where the request says its call can (`mayAsk`), as the
/// executors give a command the helper, and there the question `aim` names, or, in a session that
/// asks (`World.asks`), one drawn by the seed and the call: none, or one of each kind. Handed an
/// answer (`Git.Answer`), the command asks again where ssh does: a passphrase that is wrong, three
/// times in all, and the passphrase of the key after a host trusted; a refused password and a
/// third wrong passphrase fail it as `Remote.Failed`, with git's words.
pub fn question(
    world: *World,
    comptime effect: M.Effect,
    request: M.RequestOf(effect),
    call: u64,
    aim: ?Aim,
) Error!?t.GitPrompt {
    if (comptime effect == .@"Git.Answer") {
        const waiting = world.waitingOf(call) orelse return null;
        waiting.answers += 1;
        const drawn = drawFor(world, call, waiting.answers);
        switch (waiting.prompt) {
            .credentials => if (drawn % 4 == 0) {
                world.dropWaiting(call);
                const refused = "fatal: Authentication failed for 'https://{s}/'";
                return world.failAs(.@"Remote.Failed", refused, .{asked_host});
            },
            .passphrase => if (drawn % 3 == 0) {
                if (waiting.answers >= 3) {
                    world.dropWaiting(call);
                    return world.failAs(.@"Remote.Failed", "git@{s}: Permission denied (publickey).", .{asked_host});
                }
                return waiting.prompt;
            },
            // ssh asks for the passphrase of the key once the host is trusted, now and then.
            .host => if (drawn % 2 == 0) {
                waiting.prompt = .{ .passphrase = .{ .key = asked_key } };
                waiting.answers = 0;
                return waiting.prompt;
            },
            .other => {},
        }
        return null;
    }
    const may_ask = switch (effect) {
        .@"Git.BranchDelete" => request.deleteRemote and request.mayAsk,
        else => request.mayAsk,
    };
    if (!may_ask) return null;
    const drawn = drawFor(world, call, 0) ^ std.hash.Wyhash.hash(world.seed, @tagName(effect));
    const kind: Aim = aim orelse if (!world.asks) return null else switch (drawn % 5) {
        0 => return null,
        1 => .credentials,
        2 => .passphrase,
        3 => .host,
        else => .other,
    };
    const prompt: t.GitPrompt = switch (kind) {
        .credentials => .{ .credentials = .{
            .host = asked_host,
            .username = if (drawn / 5 % 2 == 0) "ada" else null,
        } },
        .passphrase => .{ .passphrase = .{ .key = asked_key } },
        .host => .{ .host = .{ .host = asked_host, .keyType = "ED25519", .fingerprint = "SHA256:abcDEF+12/x" } },
        .other => .{ .other = .{ .text = "Verification code: " } },
    };
    // A command of the call that still waited was given up as this one began.
    world.dropWaiting(call);
    const w = world.w();
    try world.waiting.append(w, .{
        .call = call,
        .request = uim.typed.clone(w, @unionInit(M.Request, @tagName(effect), request)),
        .prompt = prompt,
    });
    return prompt;
}

/// The command of the call `call` that waited for `request`, an answer, runs: it ends as it does
/// where nothing asks. With none waiting, the answer fails as the executors fail it.
pub fn answered(world: *World, a: Allocator, request: t.Answer, call: u64, subject: ?M.Subject) Error!t.RemoteEnd {
    const waiting = world.waitingOf(call) orelse return world.run(a, .@"Git.Answer", request, subject);
    const command = waiting.request;
    world.dropWaiting(call);
    switch (command) {
        inline else => |asked, effect| {
            if (comptime M.ResultOf(effect) != t.RemoteEnd or effect == .@"Git.Answer") unreachable;
            return world.run(a, effect, asked, subject);
        },
    }
}

/// The command the call `call` keeps waiting, if one does.
pub fn waitingOf(world: *World, call: u64) ?*Waiting {
    for (world.waiting.items) |*waiting| if (waiting.call == call) return waiting;
    return null;
}

/// The command the call `call` keeps waiting ends, if one does.
pub fn dropWaiting(world: *World, call: u64) void {
    for (world.waiting.items, 0..) |waiting, i| if (waiting.call == call) {
        _ = world.waiting.swapRemove(i);
        return;
    };
}

/// A number for the question of the call `call` after `answers` answers, by the session's seed.
fn drawFor(world: *const World, call: u64, answers: u8) u64 {
    var hasher: std.hash.Wyhash = .init(world.seed);
    hasher.update(std.mem.asBytes(&call));
    hasher.update(std.mem.asBytes(&answers));
    return hasher.final();
}

/// A command that talks to a remote: a clone, a fetch, a pull or a push.
fn transfers(effect: M.Effect) bool {
    return switch (effect) {
        .@"Git.Clone", .@"Git.Fetch", .@"Git.Pull", .@"Git.Push" => true,
        else => false,
    };
}

/// A transfer of `job` told to stop was killed at a stage drawn by the seed, the effect and how far
/// the session went: it leaves what one the simulator cancels leaves (`leaveWork`), nothing, all
/// of it or what it did halfway. Where a cause that lasts fails it before it reaches the remote,
/// as a git that is not there, a folder that is gone, a remote that can't be reached or a full
/// disk, it leaves nothing.
fn leaveKilled(world: *World, a: Allocator, comptime effect: M.Effect, job: *S.Job, cause: []const u8) !void {
    if (world.git_trouble != null or world.remote_trouble != null or world.disk_full) return;
    if (job.request.subject) |s| if (s.repository) |path| if (world.find(path)) |repo| {
        if (repo.away != null) return;
    };
    var hasher: std.hash.Wyhash = .init(world.seed);
    hasher.update(@tagName(effect));
    hasher.update(std.mem.asBytes(&world.version));
    hasher.update(std.mem.asBytes(&world.next_sha));
    var prng: std.Random.DefaultPrng = .init(hasher.final());
    try world.leaveWork(a, effect, job, .of(.Cancelled, cause), prng.random());
}

/// What the effect `job` waits for left, which the simulator fails with `failure` or whose call
/// it cancels (docs/adr/index.md#0159). An
/// effect that changes things has stages, and what it left is drawn among them: nothing, all
/// of it, or what a command that stops halfway leaves. One that only reads leaves nothing.
pub fn leaveWork(
    world: *World,
    a: Allocator,
    comptime effect: M.Effect,
    job: *S.Job,
    failure: S.Rt.OpError,
    random: std.Random,
) !void {
    const request = @field(job.request.effect.?, @tagName(effect));
    const subject = job.request.subject;
    world.changes += 1;
    world.changing(effect, job.request.call.id, subject);
    const repo: ?*Repo = if (subject) |s| if (s.repository) |path| world.find(path) else null else null;
    switch (effect) {
        // A read cancelled is one the user stopped, not one that failed.
        .@"Git.Status" => if (failure.name != .Cancelled) world.unread(request.worktree),
        .@"Git.Diff", .@"Git.Log", .@"Git.Compare", .@"Git.TopLevel" => {},
        .@"Git.Version", .@"Git.RepositorySettings", .@"Git.Identity", .@"State.Read" => {},
        .@"Clipboard.Copy", .@"External.Open", .@"Folder.Trash", .@"External.Programs" => {},
        // The saved state takes the place of the old one only once it is written whole, as
        // the store renames it into place: a write that failed leaves the old one.
        .@"State.Welcomed", .@"State.Open", .@"State.Forget", .@"State.Rename" => {},
        .@"State.ShowDiffs", .@"State.Settings", .@"State.PromptOff", .@"State.Windows" => {},
        .@"State.TagsToPush" => {},
        // The repository's own name set, and not its email: git sets one at a time.
        .@"Git.SetLocalConfig" => if (repo) |r| if (request.identity) |who| if (random.boolean()) {
            const main = mainOf(r);
            main.local_identity = .{
                .name = try world.keep(who.name),
                .email = if (main.local_identity) |was| was.email else "",
            };
        },
        // A commit a hook refused: the index stays as it was. git applies a patch whole or not
        // at all, and a file restored is one file.
        .@"Git.Commit", .@"Git.Apply", .@"Git.RestoreFile", .@"Git.ResolveFile" => {},
        // A clone or a new repository whose folder is there, empty or half filled. A cancelled
        // clone's folder goes, as the executor deletes it.
        .@"Git.Clone", .@"Git.Init" => if (failure.name != .Cancelled) switch (random.uintLessThan(u8, 3)) {
            0 => {},
            1 => try world.leave(request.path, .empty),
            else => if (effect == .@"Git.Clone") try world.leave(request.path, .half),
        },
        // A worktree whose folder is there, which git doesn't list.
        .@"Git.WorktreeAdd" => if (random.boolean()) try world.leave(request.path, .half),
        // A fetch that got the remote's commits, and a pull that fetched and merged nothing.
        .@"Git.Fetch", .@"Git.Pull" => if (repo) |r| if (world.remoteOf(r.git, request.branch)) |link| {
            if (random.boolean()) try world.fetchNow(r, link);
        },
        // A push that sent the tags and not the branch.
        .@"Git.Push" => if (repo) |r| if (world.remoteOf(r.git, request.branch)) |link| if (random.boolean()) {
            if (world.remoteAt(link.url)) |remote| if (refIn(r.git.branches.items, request.branch)) |tip| {
                _ = try world.sendTags(a, r, remote, tip);
            };
        },
        // A discard that reached some of its files: the index is that of the last commit.
        .@"Git.ResetHard", .@"Git.Clean" => if (repo) |r| {
            var i: usize = 0;
            while (i < r.changes.items.len) {
                const change = r.changes.items[i];
                const untracked = change.kind == .new and !world.inIndex(r, change.path);
                const named = if (effect == .@"Git.Clean")
                    untracked and (request.path == null or eql(request.path.?, change.path))
                else
                    !untracked;
                if (named and random.boolean()) unchange(r, change.path) else i += 1;
            }
            if (effect == .@"Git.ResetHard") resetIndex(r);
        },
        // A stash pop that brought back some of its files and kept the stash.
        .@"Git.StashPop" => if (repo) |r| if (branchStash(r)) |stash| {
            const brought_back = random.uintLessThan(usize, stash.files.items.len + 1);
            for (stash.files.items[0..brought_back]) |file| {
                if (!changed(r, file.path)) try bringBack(world, r, stash, file);
            }
        },
        // A stash made, with the changes still in the working tree, and the branch's older one
        // not dropped yet.
        .@"Git.StashPush" => if (repo) |r| {
            const made = random.boolean() and r.changes.items.len != 0 and tipOf(r) != null;
            if (made and !eql(r.branch, repo_file.detached)) try world.putAway(r, r.changes.items, r.branch);
        },
        // A cherry-pick that picked the first commit and waits with the rest.
        .@"Git.CherryPick" => if (repo) |r| if (random.boolean() and request.shas.len > 1) {
            const first: M.RequestOf(effect) = .{ .shas = request.shas[0..1], .branch = request.branch };
            world.run(a, effect, first, subject) catch |e| switch (e) {
                error.Failed, error.Rejected => return world.settleSubject(subject),
                else => |other| return other,
            };
            if (r.operation == null) {
                r.operation = .cherryPick;
                r.pending = 0;
            }
        },
        // A rebase that applied its commits and waits, for a continue to end it.
        .@"Git.Rebase", .@"Git.Reorder", .@"Git.Squash", .@"Git.Merge" => if (repo) |r| if (random.boolean()) {
            const rebases = switch (effect) {
                .@"Git.Merge" => request.strategy == .rebase,
                else => true,
            };
            world.run(a, effect, request, subject) catch |e| switch (e) {
                error.Failed, error.Rejected => return world.settleSubject(subject),
                else => |other| return other,
            };
            if (rebases and r.operation == null and r.conflicts.items.len == 0) {
                r.operation = .rebase;
                r.applies_patches = false;
                r.pending = 0;
            }
        },
        // The remote's branch deleted, and the local one kept.
        .@"Git.BranchDelete" => if (repo) |r| switch (random.uintLessThan(u8, 3)) {
            0 => {},
            1 => if (request.deleteRemote) if (upstreamIn(r.git, request.branch)) |up| {
                if (linkNamed(r.git, up.remote)) |link| if (world.remoteAt(link.url)) |remote| {
                    dropRef(&remote.branches, up.merge);
                    dropRef(&link.tracking, up.merge);
                };
            },
            else => try world.allOf(a, effect, request, subject),
        },
        // The command that waited for the answer ends with it, having changed nothing: git asks
        // before it fetches or sends anything (ADR 0252).
        .@"Git.Answer", .@"Git.GiveUp" => world.dropWaiting(job.request.call.id),
        // Done whole, or not at all: the saved state is written whole or not at all.
        else => if (random.boolean()) try world.allOf(a, effect, request, subject),
    }
    try world.settleSubject(subject);
}

/// `effect` did all it does, though it is reported as failed.
pub fn allOf(
    world: *World,
    a: Allocator,
    comptime effect: M.Effect,
    request: M.RequestOf(effect),
    subject: ?M.Subject,
) !void {
    _ = world.run(a, effect, request, subject) catch |e| switch (e) {
        error.Failed, error.Rejected => {},
        else => |other| return other,
    };
}

/// A status read of the working tree at `path` failed: after a command that changed it, its
/// status is unread (`AfterCommand`).
pub fn unread(world: *World, path: []const u8) void {
    const repo = world.find(path) orelse return;
    if (repo.after_command == .changed) repo.after_command = .failed;
}

/// A folder at `path` holds no repository, but what a command left there.
pub fn leave(world: *World, path: []const u8, what: Leftover) !void {
    if (path.len == 0 or world.find(path) != null) return;
    for (world.leftovers.items) |*known| if (eql(known.path, path)) {
        known.what = what;
        return;
    };
    try world.leftovers.append(world.w(), .{ .path = try world.keep(path), .what = what });
}

/// What a command left in the folder at `path`, if it left one.
pub fn leftAt(world: *const World, path: []const u8) ?Leftover {
    for (world.leftovers.items) |known| if (eql(known.path, path)) return known.what;
    return null;
}

pub fn forgetLeftover(world: *World, path: []const u8) void {
    for (world.leftovers.items, 0..) |known, i| if (eql(known.path, path)) {
        _ = world.leftovers.orderedRemove(i);
        return;
    };
}

/// What `.gitignore` of the repository of the call's subject holds follows the file (`settle`).
pub fn settleSubject(world: *World, subject: ?M.Subject) !void {
    const path = (subject orelse return).repository orelse return;
    try world.settle(world.find(path) orelse return);
}

/// The saved state names no worktree open in `repository`.
pub fn forgetOpenWorktree(world: *World, repository: []const u8) void {
    for (world.open_worktrees.items, 0..) |open, i| if (eql(open.repository, repository)) {
        _ = world.open_worktrees.orderedRemove(i);
        return;
    };
}

/// Whether the saved state keeps `tag` of `repository` as one that waits for a push.
pub fn waitsToPush(world: *const World, repository: []const u8, tag: []const u8) bool {
    for (world.tags_to_push.items) |held| if (eql(held.repository, repository)) return has(held.tags, tag);
    return false;
}

/// The repository of the call's subject, which must be on disk.
pub fn subjectRepo(world: *World, subject: ?M.Subject) Failed!*Repo {
    const path = (subject orelse return world.refuse("no repository is open", .{})).repository orelse
        return world.refuse("no repository is open", .{});
    return world.find(path) orelse world.fail("{s} is no longer there", .{path});
}

/// The branch `name` of `repo`, as the world keeps its name; one only a remote has is made
/// here, with its upstream there, as git's switch does for one remote that has it.
pub fn branchFor(world: *World, repo: *Repo, name: []const u8) !?[]const u8 {
    if (refName(repo.git.branches.items, name)) |kept| return kept;
    var found: ?struct { *Link, []const u8 } = null;
    for (repo.git.remotes.items) |*link| if (refIn(link.tracking.items, name)) |tip| {
        if (found != null) return null;
        found = .{ link, tip };
    };
    const link, const tip = found orelse return null;
    const kept = try world.keep(name);
    try setRef(world.w(), &repo.git.branches, kept, tip);
    try world.setUpstream(repo, kept, link.name, kept);
    return kept;
}

pub fn run(
    world: *World,
    a: Allocator,
    comptime effect: M.Effect,
    request: M.RequestOf(effect),
    subject: ?M.Subject,
) Error!M.ResultOf(effect) {
    switch (effect) {
        // ---- the saved state and git's global config ----
        .@"State.Read" => return .{
            .welcomeCompleted = world.welcome_completed,
            .repositories = try a.dupe([]const u8, world.known.items),
            .windows = try a.dupe([]const u8, world.windows.items),
            .aliases = try a.dupe(t.RepositoryAlias, world.aliases.items),
            .diff = world.diff,
            .worktrees = try a.dupe(t.RepositoryWorktree, world.open_worktrees.items),
            .settings = world.settings,
            .tagsToPush = try a.dupe(t.RepositoryTags, world.tags_to_push.items),
        },
        .@"State.Welcomed" => world.welcome_completed = true,
        .@"Git.Version" => return world.gitVersion(),
        .@"State.Open" => {
            const repo = world.find(request.repository) orelse
                return world.fail("{s} is not a repository", .{request.repository});
            if (!has(world.known.items, repo.path)) try world.known.append(world.w(), repo.path);
            world.forgetOpenWorktree(repo.path);
            if (request.worktree) |worktree| try world.open_worktrees.append(world.w(), .{
                .repository = repo.path,
                .worktree = try world.keep(worktree),
            });
        },
        .@"State.Forget" => {
            remove(&world.known, request.repository);
            world.forgetOpenWorktree(request.repository);
            try saveTagsToPush(world, .{ .repository = request.repository });
        },
        // The tags of a repository that wait for its next push: none of it is kept without one.
        .@"State.TagsToPush" => try saveTagsToPush(world, request),
        // What a quit saves: the repositories open in windows (ADR 0235).
        .@"State.Windows" => {
            world.windows.clearRetainingCapacity();
            for (request.windows) |path| try world.windows.append(world.w(), try world.keep(path));
        },
        // Without an alias, the state holds none of the repository.
        .@"State.Rename" => {
            for (world.aliases.items, 0..) |known, i| if (eql(known.repository, request.repository)) {
                _ = world.aliases.orderedRemove(i);
                break;
            };
            const alias = request.alias orelse return;
            try world.aliases.append(world.w(), .{
                .repository = try world.keep(request.repository),
                .alias = try world.keep(alias),
            });
        },
        .@"State.ShowDiffs" => world.diff = request,
        .@"State.Settings" => world.settings = uim.typed.clone(world.w(), request),
        .@"State.PromptOff" => switch (request.prompt) {
            inline else => |prompt| @field(world.settings.prompts, @tagName(prompt)) = false,
        },
        .@"Git.Identity" => return .{ .identity = world.identity, .defaultBranch = world.default_branch },
        .@"Git.SetGlobalConfig" => {
            var identity: t.Identity = world.identity orelse .{ .name = "", .email = "" };
            switch (request.key) {
                .userName => identity.name = try world.keep(request.value),
                .userEmail => identity.email = try world.keep(request.value),
                .initDefaultBranch => {
                    world.default_branch = try world.keep(request.value);
                    return;
                },
            }
            world.identity = identity;
        },

        // ---- reads ----
        .@"Git.Status" => {
            // A folder the world has no repository at is gone: git can't be started in it, which the
            // executor finds as `Repository.Missing` (test/exec_test.zig, "a repository whose folder
            // is gone, or holds no repository, is Repository.Missing").
            // Its folders have no links on the way to them, so git's names of the worktrees are the
            // list's, and `request.repository` names none otherwise.
            const repo = world.find(request.worktree) orelse return world.failAs(
                .@"Repository.Missing",
                "git could not be started in {s}: it doesn't exist",
                .{request.worktree},
            );
            var read = try world.status(a, repo);
            // Of the tags asked about, those the repository lacks are gone (ADR 0253).
            var gone: std.ArrayList([]const u8) = .empty;
            for (request.tags) |tag| if (refIn(repo.git.tags.items, tag) == null) try gone.append(a, tag);
            read.goneTags = gone.items;
            // The branches whose tips the read names with HEAD are not counted again: they have the
            // counts it names, as the executor answers them.
            if (request.counted.head) |head| if (read.commits.len != 0 and eql(read.commits[0].sha, head)) {
                const counts = try a.dupe(t.BranchCount, read.branchCounts);
                for (counts) |*branch| for (request.counted.tips) |known| {
                    if (eql(known.tip, branch.tip) and !eql(branch.tip, head)) branch.counts = known.counts;
                };
                read.branchCounts = counts;
            };
            return read;
        },
        .@"Git.TopLevel" => {
            if (request.path.len == 0) return world.fail("no folder is named", .{});
            // A folder the world holds no repository at is none git finds: one that is not there,
            // or one a clone, a new repository or a worktree left, empty or half filled.
            const not_repository = "fatal: not a git repository (or any of the parent directories): .git";
            const repo = world.find(request.path) orelse return world.fail(not_repository, .{});
            if (repo.away) |away| return switch (away) {
                .gone => world.fail("git could not be started in {s}: it doesn't exist", .{request.path}),
                .not_repository => world.fail(not_repository, .{}),
            };
            return .{ .path = repo.path };
        },
        .@"Git.Diff" => {
            const read = try world.diffOf(a, try world.subjectRepo(subject), request);
            try world.diffs_given.put(world.w(), diffKey(read), {});
            return read;
        },
        // The history of a commit by its sha, or of a branch by its full ref, a remote's too.
        .@"Git.Log" => {
            const git = (try world.subjectRepo(subject)).git;
            const from = world.commitOf(fullRefIn(git, request.from) orelse request.from) orelse
                return world.fail("fatal: bad revision '{s}'", .{request.from});
            const page = try world.walk(a, &.{from.sha}, request.offset, request.limit);
            const commits = try a.alloc(t.CommitInfo, page.len);
            const pushed = try world.reach(a, try world.trackingTips(a, git));
            for (commits, page) |*info, c| info.* = try infoOf(a, git, c, pushed.has(c));
            return .{ .commits = commits, .total = (try world.reach(a, &.{from.sha})).count() };
        },
        // The commits each branch has that the other hasn't, each newest first, as one log of
        // both shows them.
        .@"Git.Compare" => {
            const repo = try world.subjectRepo(subject);
            const theirs = refIn(repo.git.branches.items, request.branch) orelse
                return world.fail("fatal: bad revision 'HEAD...{s}'", .{request.branch});
            const ours = tipOf(repo);
            const of_ours = try world.reach(a, if (ours) |s| try a.dupe([]const u8, &.{s}) else &.{});
            const of_theirs = try world.reach(a, &.{theirs});
            const tips: []const []const u8 = if (ours) |s| try a.dupe([]const u8, &.{ s, theirs }) else &.{theirs};
            const pushed = try world.reach(a, try world.trackingTips(a, repo.git));
            var ahead: std.ArrayList(t.CommitInfo) = .empty;
            var behind: std.ArrayList(t.CommitInfo) = .empty;
            for (try world.walk(a, tips, 0, std.math.maxInt(usize))) |c| {
                const mine = of_ours.has(c);
                if (mine == of_theirs.has(c)) continue;
                try (if (mine) &ahead else &behind).append(a, try infoOf(a, repo.git, c, pushed.has(c)));
            }
            return .{ .ahead = ahead.items, .behind = behind.items };
        },

        // ---- repositories ----
        .@"Git.Init" => return .{ .path = (try world.addNew(request.path, null)).path },
        .@"Git.Clone" => _ = try world.addNew(request.path, request.source),
        // A URL gives the repository the remote `origin` there, or sets the URL of the one it
        // has; no branch is published to it yet.
        .@"Git.SetRemote" => if (request.remoteUrl) |url| {
            const repo = try world.subjectRepo(subject);
            _ = try world.remoteOrNew(url);
            if (linkNamed(repo.git, "origin")) |link| {
                link.url = try world.keep(url);
            } else _ = try world.linkFor(repo, "origin", url);
        },
        // origin goes, with what git knew of its branches and the upstreams on it.
        .@"Git.RemoveRemote" => {
            const repo = try world.subjectRepo(subject);
            for (repo.git.remotes.items, 0..) |link, i| if (eql(link.name, "origin")) {
                _ = repo.git.remotes.orderedRemove(i);
                var j: usize = 0;
                while (j < repo.git.upstreams.items.len) {
                    if (eql(repo.git.upstreams.items[j].remote, "origin"))
                        _ = repo.git.upstreams.orderedRemove(j)
                    else
                        j += 1;
                }
                return;
            };
            return world.fail("error: No such remote: 'origin'", .{});
        },
        .@"Git.RepositorySettings" => {
            const repo = try world.subjectRepo(subject);
            return .{
                .remoteUrl = if (linkNamed(repo.git, "origin")) |link| link.url else null,
                .ignored = repo.ignored,
                // The worktrees of a repository share its config.
                .identity = mainOf(repo).local_identity,
            };
        },
        .@"Git.SetLocalConfig" => {
            const repo = mainOf(try world.subjectRepo(subject));
            repo.local_identity = if (request.identity) |who| .{
                .name = try world.keep(who.name),
                .email = try world.keep(who.email),
            } else null;
        },
        // A worktree is added from any worktree of the repository, with a branch no worktree has
        // checked out.
        .@"Git.WorktreeAdd" => {
            const main = mainOf(try world.subjectRepo(subject));
            if (has(main.worktrees.items, request.path) or world.find(request.path) != null or
                world.leftAt(request.path) == .half)
                return world.fail("fatal: '{s}' already exists", .{request.path});
            world.forgetLeftover(request.path);
            const branch = try world.branchFor(main, request.branch) orelse
                return world.fail("fatal: invalid reference: {s}", .{request.branch});
            if (world.checkedOutAt(main, branch)) |at_|
                return world.fail("fatal: '{s}' is already used by worktree at '{s}'", .{ branch, at_ });
            _ = try world.addWorktree(main, request.path, branch);
        },
        // Neither the worktree the call is in nor the main one is removed.
        .@"Git.WorktreeRemove" => {
            const repo = try world.subjectRepo(subject);
            const main = mainOf(repo);
            if (eql(request.worktree, repo.path))
                return world.refuse("{s} is the worktree that is open, and is not removed", .{request.worktree});
            if (eql(request.worktree, main.path))
                return world.fail("fatal: '{s}' is a main working tree", .{request.worktree});
            if (!has(main.worktrees.items, request.worktree))
                return world.fail("fatal: '{s}' is not a working tree", .{request.worktree});
            world.dropWorktree(main, request.worktree);
        },

        // ---- the working tree and commits ----
        .@"File.Write" => try world.writeText(try world.subjectRepo(subject), request.path, request.text),
        // The line goes after what the file holds, or makes it.
        .@"File.AppendLine" => {
            const repo = try world.subjectRepo(subject);
            const now = try world.workingText(a, repo, request.path) orelse "";
            const ends = now.len == 0 or now[now.len - 1] == '\n';
            const text = try a.print("{s}{s}{s}\n", .{ now, if (ends) "" else "\n", request.line });
            try world.writeText(repo, request.path, text);
        },
        // A conflicted file is resolved as the working tree has it, its entry the last commit's.
        .@"Git.ResetIndex" => {
            const repo = try world.subjectRepo(subject);
            if (request.path) |path| {
                if (conflictAt(repo.conflicts.items, path)) |i| {
                    try resolveAsIs(world, repo, i, false);
                } else {
                    remove(&repo.staged, path);
                    forget(&repo.partly, path);
                }
            } else {
                while (repo.conflicts.items.len != 0) try resolveAsIs(world, repo, 0, false);
                repo.staged.clearRetainingCapacity();
                repo.partly.clearRetainingCapacity();
            }
        },
        // A patch of lines: added to what the index holds of a file, or taken back out of what the
        // working tree holds, as `git apply --cached` and `git apply --reverse` apply it. git
        // applies all of it or nothing, and refuses a patch whose lines are not where it looks for
        // them, as lines the index already holds are not.
        .@"Git.Apply" => {
            const repo = try world.subjectRepo(subject);
            if (request.files.len == 0) return world.refuse("the patch names no file", .{});
            const results = try a.alloc([]const u8, request.files.len);
            for (request.files, results) |file, *result| {
                const refused = world.fail("error: patch failed: {s}\nerror: {s}: patch does not apply", .{
                    file.path, file.path,
                });
                const change = changeOf(repo, file.path) orelse
                    return world.fail("error: {s}: does not match index", .{file.path});
                if (change.kind == .deleted or conflictAt(repo.conflicts.items, file.path) != null) return refused;
                // A file git doesn't track is added to the index first, with nothing in it.
                const before = switch (request.action) {
                    .stage => try world.indexText(a, repo, file.path),
                    .discard => try world.workingText(a, repo, file.path),
                } orelse "";
                result.* = try text_file.apply(a, before, file.hunks, request.action == .discard) orelse return refused;
            }
            for (request.files, results) |file, result| {
                // As the world holds it, which outlives the request.
                const path = changeOf(repo, file.path).?.path;
                switch (request.action) {
                    .stage => {
                        remove(&repo.staged, path);
                        try setText(world.w(), &repo.partly, path, try world.keep(result));
                    },
                    .discard => try world.writeText(repo, path, result),
                }
            }
        },
        // A path git neither tracks nor finds in the working tree is refused, and nothing is added.
        // A conflicted file is resolved as the working tree has it. No path is every change, as
        // `git add --all` adds them.
        .@"Git.Add" => {
            const repo = try world.subjectRepo(subject);
            if (request.paths.len == 0) {
                while (repo.conflicts.items.len != 0) try resolveAsIs(world, repo, 0, true);
                for (repo.changes.items) |change| if (!has(repo.staged.items, change.path))
                    try repo.staged.append(world.w(), change.path);
                return;
            }
            for (request.paths) |path| if (!changed(repo, path) and !world.inHead(repo, path))
                return world.fail("fatal: pathspec '{s}' did not match any files", .{path});
            for (request.paths) |path| {
                if (conflictAt(repo.conflicts.items, path)) |i| {
                    try resolveAsIs(world, repo, i, true);
                } else if (changed(repo, path) and !has(repo.staged.items, path))
                    try repo.staged.append(world.w(), try world.keep(path));
            }
        },
        .@"Git.Commit" => {
            const repo = try world.subjectRepo(subject);
            const head = world.headCommit(repo);
            if (request.amend and head == null)
                return world.fail("there is no commit to amend", .{});
            if (repo.conflicts.items.len != 0)
                return world.fail("error: Committing is not possible because you have unmerged files.", .{});
            try world.identified(repo);
            // git commits the index: with nothing added it makes no commit, but where it is
            // allowed to be empty, amends one, or ends a merge.
            const staged_any = repo.staged.items.len != 0 or repo.partly.items.len != 0;
            const merge_waits = repo.operation == .merge and !repo.squashing;
            if (!staged_any and !request.amend and !request.allowEmpty and !merge_waits)
                return world.fail("no changes added to commit", .{});
            // An amend that would leave the last commit empty is refused just the same.
            if (!staged_any and request.amend and !request.allowEmpty and head.?.files.len == 0)
                return world.fail("You asked to amend the most recent commit, but it would be empty.", .{});
            // The commit ends a merge, and a cherry-pick or a revert with no commit left; git's
            // sequencer keeps one with commits left waiting, and a rebase waits as it did. git
            // keeps the conflicts of the files resolved past the commit.
            repo.applied.clearRetainingCapacity();
            const merging_from = if (merge_waits) repo.merge_head else null;
            if (repo.operation) |operation| switch (operation) {
                .merge => {
                    repo.operation = null;
                    repo.squashing = false;
                    repo.merge_head = null;
                },
                // Continuing goes on with the commits left.
                .cherryPick, .revert => if (repo.pending == 0) {
                    repo.operation = null;
                },
                // A rebase and a `git am` wait as they did; at an `edit` step, the commit is made
                // after the one that stopped.
                .rebase, .am, .conflictsLeft => {},
            };
            var committed: std.ArrayList(Committed) = .empty;
            var i: usize = 0;
            while (i < repo.changes.items.len) {
                const change = repo.changes.items[i];
                if (has(repo.staged.items, change.path)) {
                    try committed.append(a, try world.committedOf(a, repo, change.path));
                    _ = repo.changes.orderedRemove(i);
                    forget(&repo.worktree, change.path);
                    continue;
                }
                i += 1;
                // Some of its lines: the rest is a change of the file the commit has.
                const taken = textIn(repo.partly.items, change.path) orelse continue;
                try committed.append(a, .{ .path = change.path, .text = taken });
                const working = (try world.workingText(world.w(), repo, change.path)).?;
                if (eql(working, taken)) {
                    i -= 1;
                    _ = repo.changes.orderedRemove(i);
                    forget(&repo.worktree, change.path);
                } else {
                    repo.changes.items[i - 1].kind = .modified;
                    try setText(world.w(), &repo.worktree, change.path, working);
                }
            }
            repo.staged.clearRetainingCapacity();
            repo.partly.clearRetainingCapacity();
            if (request.amend) {
                // A new commit takes the place of the last one, on its parents, by its author.
                const old = head.?;
                const made = try world.makeCommit(.{
                    .parents = old.parents,
                    .tree = try world.committedTree(a, repo, committed.items),
                    .summary = request.summary,
                    .description = request.description,
                    .author = old.author,
                });
                try world.setTip(repo, made.sha);
            } else {
                _ = try world.record(a, repo, request.summary, request.description, committed.items, merging_from);
            }
        },
        // Every file the index or the last commit has is as the last commit has it: a new file
        // the index held is gone. The files git doesn't track stay.
        .@"Git.ResetHard" => {
            const repo = try world.subjectRepo(subject);
            var i: usize = 0;
            while (i < repo.changes.items.len) {
                const change = repo.changes.items[i];
                if (change.kind != .new or world.inIndex(repo, change.path)) {
                    unchange(repo, change.path);
                } else i += 1;
            }
            resetIndex(repo);
        },
        // The files git doesn't track go, but those the index holds, of a patch among them.
        .@"Git.Clean" => {
            const repo = try world.subjectRepo(subject);
            var i: usize = 0;
            while (i < repo.changes.items.len) {
                const change = repo.changes.items[i];
                const named = if (request.path) |path| eql(path, change.path) else true;
                if (named and change.kind == .new and !world.inIndex(repo, change.path)) {
                    unchange(repo, change.path);
                } else i += 1;
            }
        },
        // The file as the last commit has it: one it doesn't have is refused.
        .@"Git.RestoreFile" => {
            const repo = try world.subjectRepo(subject);
            if (!world.inHead(repo, request.path))
                return world.fail("error: pathspec '{s}' did not match any file(s) known to git", .{request.path});
            unchange(repo, request.path);
        },
        // HEAD goes back to the first parent, and the changes of the commit are those of the
        // index again.
        .@"Git.ResetSoft" => {
            const repo = try world.subjectRepo(subject);
            const head = world.headCommit(repo) orelse return world.fail("there is no commit before HEAD", .{});
            if (head.parents.len == 0) return world.fail("there is no commit before HEAD", .{});
            const parent = world.commitOf(head.parents[0]).?;
            try world.keepWorkingTree(repo, head.tree, parent.tree);
            for (head.files) |file| if (changed(repo, file.path) and !has(repo.staged.items, file.path))
                try repo.staged.append(world.w(), changeOf(repo, file.path).?.path);
            try world.setTip(repo, parent.sha);
        },
        // The branch of the first commit goes, with HEAD on it: the files the working tree lacks
        // come back from the commit, and every file is one git doesn't track, as the executor
        // leaves them. Another git's lock fails the restore and the emptied index, the deleted ref
        // then left (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md).
        .@"Git.UndoFirstCommit" => {
            const repo = try world.subjectRepo(subject);
            if (repo.operation) |operation| return world.refuse("a {t} is in progress", .{operation});
            if (repo.conflicts.items.len != 0) return world.refuse("a file is conflicted", .{});
            if (eql(repo.branch, detached)) return world.refuse("HEAD is on no branch", .{});
            const head = world.headCommit(repo) orelse return world.refuse("the branch has no commit", .{});
            if (!eql(head.sha, request.sha)) return world.refuse("HEAD is not the commit {s}", .{request.sha});
            if (head.parents.len != 0) return world.refuse("the commit {s} has a parent", .{request.sha});
            var restored = false;
            var i: usize = 0;
            while (i < repo.changes.items.len) {
                const change = repo.changes.items[i];
                if (change.kind != .deleted) {
                    i += 1;
                    continue;
                }
                if (!restored) try world.indexFree(a, repo);
                restored = true;
                unchange(repo, change.path);
            }
            try world.keepWorkingTree(repo, head.tree, &.{});
            // The index holds the files of the commit until it is emptied.
            for (head.tree) |entry| if (changed(repo, entry.path) and !has(repo.staged.items, entry.path))
                try repo.staged.append(world.w(), changeOf(repo, entry.path).?.path);
            dropRef(&repo.git.branches, repo.branch);
            try world.indexFree(a, repo);
            // Every change is a new file now, which holds what the working tree held.
            repo.staged.clearRetainingCapacity();
            repo.partly.clearRetainingCapacity();
            // A file `.gitignore` leaves out, which the commit had, is one git ignores now.
            i = 0;
            while (i < repo.changes.items.len) {
                if (repo_file.ignoredBy(repo.ignored, repo.changes.items[i].path)) {
                    try repo.hidden.append(world.w(), repo.changes.orderedRemove(i));
                } else i += 1;
            }
            std.mem.sort(t.ChangedFile, repo.changes.items, {}, byPath);
        },

        // ---- the remote ----
        .@"Git.Fetch" => {
            const repo = try world.subjectRepo(subject);
            const link = world.remoteOf(repo.git, request.branch) orelse
                return world.refuse("the repository has no remote", .{});
            try world.reachFetching(repo, link);
            try world.fetchNow(repo, link);
        },
        // As the executor pulls, in two commands: the fetch, and then the merge of the upstream of
        // the current branch, which refuses without one, and may stop at a conflict.
        .@"Git.Pull" => {
            const repo = try world.subjectRepo(subject);
            const link = world.remoteOf(repo.git, request.branch) orelse
                return world.refuse("the repository has no remote", .{});
            const upstream = if (eql(repo.branch, detached)) null else upstreamIn(repo.git, repo.branch);
            const on_link = if (upstream) |up| eql(up.remote, link.name) else false;
            try world.reachFetching(repo, link);
            try world.fetchNow(repo, link);
            if (!on_link) {
                if (eql(repo.branch, detached)) return world.refuse("HEAD is on no branch", .{});
                return world.refuse("{s} has no upstream on {s} to pull from", .{ repo.branch, link.name });
            }
            // What the fetch brought, which the merge takes as FETCH_HEAD: a change from outside
            // between the two, which may remove the remote, leaves it.
            const fetched = refIn(link.tracking.items, upstream.?.merge);
            const url = link.url;
            // Between the fetch and the merge, which another git's lock fails where it brings
            // something (`mergeIn`).
            try world.midway(a, repo, effect, 1);
            try world.atRest(repo);
            const theirs = fetched orelse return world.fail(
                "Your configuration specifies to merge with the ref 'refs/heads/{s}'\n" ++
                    "from the remote, but no such ref was fetched.",
                .{upstream.?.merge},
            );
            // Where the repository's config asks for a rebase, onto what was fetched, which git
            // refuses over a change of a file it tracks.
            if (mainOf(repo).pull_rebases) {
                try world.noTrackedChanges(repo, "rebase");
                try world.rebaseOntoCommit(a, repo, effect, theirs, upstream.?.merge);
            } else {
                // A merge git would refuse over changes is not run: the pull ends with them, as
                // the executor's does.
                const in_the_way = try inTheWayOfMerge(world, a, repo, effect, theirs, upstream.?.merge);
                if (in_the_way.len != 0) return .{ .inTheWay = in_the_way };
                const summary = try a.print("Merge branch '{s}' of {s}{s}", .{
                    upstream.?.merge, url, try into(a, repo),
                });
                try world.mergeIn(a, repo, effect, theirs, upstream.?.merge, false, summary);
            }
        },
        .@"Git.Push" => {
            const repo = try world.subjectRepo(subject);
            const link = world.remoteOf(repo.git, request.branch) orelse
                return world.refuse("{s} has no remote", .{repo.path});
            try world.push(a, repo, link, request.branch, request.kind, request.tags);
        },

        // ---- branches ----
        .@"Git.Branch" => {
            const repo = try world.subjectRepo(subject);
            if (refIn(repo.git.branches.items, request.name) != null)
                return world.fail("a branch named {s} already exists", .{request.name});
            const named = request.from orelse repo.branch;
            const at_ = if (request.from) |from| if (world.commitOf(from)) |c| c.sha else null else tipOf(repo);
            if (at_ == null) return world.fail("fatal: not a valid object name: '{s}'", .{named});
            try setRef(world.w(), &repo.git.branches, try world.keep(request.name), at_.?);
        },
        // `git switch` refuses while a file is conflicted or an operation waits. Where git refuses
        // to carry a change, the executor stashes, switches and restores (`switchBringing`).
        .@"Git.Switch" => {
            const repo = try world.subjectRepo(subject);
            try world.atRest(repo);
            return switchBringing(world, a, repo, request);
        },
        .@"Git.BranchRename" => {
            const repo = try world.subjectRepo(subject);
            const from = request.branch;
            const tip = refIn(repo.git.branches.items, from) orelse
                return world.fail("there is no branch named {s}", .{from});
            // A branch renamed to its own name keeps it, and leaves its upstream as any does.
            if (eql(from, request.name)) return dropUpstream(repo.git, from);
            if (refIn(repo.git.branches.items, request.name) != null)
                return world.fail("a branch named {s} already exists", .{request.name});
            const to = try world.keep(request.name);
            for (repo.git.branches.items) |*ref| if (eql(ref.name, from)) {
                ref.* = .{ .name = to, .sha = tip };
            };
            // The worktree that has it checked out, this one or another, has it under its new name.
            const main = mainOf(repo);
            if (eql(main.branch, from)) main.branch = to;
            for (main.worktrees.items) |path| if (world.find(path)) |linked| {
                if (eql(linked.branch, from)) linked.branch = to;
            };
            dropUpstream(repo.git, from);
            // Its stash, the newest of its name, is stored again with the new name, on top of the
            // stack (ADR 0247).
            if (stashOfBranch(repo, from)) |i| {
                var moved = repo.git.stashes.orderedRemove(i);
                moved.branch = to;
                try repo.git.stashes.append(world.w(), moved);
            }
        },
        // As the executor does: the current branch is left for the default branch first. With
        // `deleteRemote` the remote's branch goes next, if the branch has one, and a remote
        // whose hook declines, one time in three, keeps it and the local branch. Without it the
        // remote keeps its branch.
        .@"Git.BranchDelete" => {
            const repo = try world.subjectRepo(subject);
            const branch = request.branch;
            const default = try world.defaultOf(a, repo);
            if (eql(branch, default))
                return world.refuse("{s} is the default branch, and is not deleted", .{branch});
            if (refIn(repo.git.branches.items, branch) == null)
                return world.fail("error: branch '{s}' not found", .{branch});
            if (world.checkedOutAt(mainOf(repo), branch)) |at_| if (!eql(at_, repo.path))
                return world.fail("error: cannot delete branch '{s}' used by worktree at '{s}'", .{ branch, at_ });
            if (eql(repo.branch, branch)) {
                try world.atRest(repo);
                try world.switchTo(a, repo, default);
            }
            if (request.deleteRemote) if (upstreamIn(repo.git, branch)) |up| {
                if (linkNamed(repo.git, up.remote)) |link| if (refIn(link.tracking.items, up.merge) != null) {
                    try world.reachRemote(link.url);
                    const remote = world.remoteAt(link.url);
                    if (remote != null and remote.?.declines and world.chance(repo, effect, branch) % 3 == 0)
                        return world.failAs(
                            .@"Remote.Failed",
                            " ! [remote rejected] {s} (pre-receive hook declined)\n" ++
                                "error: failed to push some refs to '{s}'",
                            .{ branch, link.name },
                        );
                    if (remote) |r| dropRef(&r.branches, up.merge);
                    dropRef(&link.tracking, up.merge);
                };
            };
            dropRef(&repo.git.branches, branch);
            dropUpstream(repo.git, branch);
        },
        // Each of these stops at a conflict now and then, and leaves the repository in the
        // middle of its merge, rebase or cherry-pick.
        .@"Git.Merge" => {
            const repo = try world.subjectRepo(subject);
            if (request.strategy == .rebase) return world.rebaseOnto(a, repo, effect, request.branch);
            try world.atRest(repo);
            const theirs = refIn(repo.git.branches.items, request.branch) orelse
                return world.fail("there is no branch named {s}", .{request.branch});
            const summary = try a.print("Merge branch '{s}'{s}", .{ request.branch, try into(a, repo) });
            try world.mergeIn(a, repo, effect, theirs, request.branch, request.strategy == .squash, summary);
        },
        .@"Git.Rebase" => {
            const repo = try world.subjectRepo(subject);
            try world.rebaseOnto(a, repo, effect, request.branch);
        },
        // As the executor does: the commits are picked oldest first, each once, onto the branch
        // the request names, which is checked out first.
        .@"Git.CherryPick" => {
            const repo = try world.subjectRepo(subject);
            if (request.shas.len == 0) return world.refuse("no commit to pick is named", .{});
            var picks: std.ArrayList(*const Commit) = .empty;
            for (request.shas) |named| {
                const c = world.commitOf(named) orelse return world.fail("fatal: bad revision '{s}'", .{named});
                for (picks.items) |p| {
                    if (p == c) break;
                } else try picks.append(a, c);
            }
            const depths = try a.alloc(usize, picks.items.len);
            for (depths, picks.items) |*d, c| d.* = (try world.reach(a, &.{c.sha})).count();
            std.mem.sort(*const Commit, picks.items, Depths{ .picks = picks.items, .depths = depths }, Depths.less);
            try world.atRest(repo);
            try world.indexFree(a, repo);
            if (!eql(request.branch, repo.branch)) try world.switchTo(a, repo, request.branch);
            for (picks.items, 0..) |picked, i| {
                const left: u32 = @intCast(picks.items.len - i - 1);
                // Between one pick and the next.
                if (i != 0) try world.midway(a, repo, effect, @intCast(i));
                if (picked.merge()) return world.fail(
                    "error: commit {s} is a merge but no -m option was given.\nfatal: cherry-pick failed",
                    .{picked.sha},
                );
                const head = world.headCommit(repo);
                const head_tree: []const Entry = if (head) |h| h.tree else &.{};
                const tree = try replayed(a, head_tree, &.{picked});
                // A commit whose changes the branch has brings nothing: git stops at it, with
                // nothing to commit.
                const has_it = if (head) |h| try world.isAncestor(a, picked.sha, h.sha) else false;
                if (has_it or sameTree(tree, head_tree)) {
                    repo.operation = .cherryPick;
                    repo.pending = @min(left, 1);
                    return world.fail(
                        "The previous cherry-pick is now empty, possibly due to conflict resolution.",
                        .{},
                    );
                }
                if (world.conflicts(repo, effect, picked.sha)) {
                    try world.untouched(repo, &.{conflicted}, "merge");
                    return world.stop(repo, .cherryPick, @min(left, 1));
                }
                try world.untouched(repo, try pathsOf(a, try diffTrees(a, head_tree, tree)), "merge");
                try world.identified(repo);
                const parents: []const []const u8 = if (head) |h| try a.dupe([]const u8, &.{h.sha}) else &.{};
                const made = try world.makeCommit(.{
                    .parents = parents,
                    .tree = tree,
                    .summary = picked.summary,
                    .description = picked.description,
                    .author = picked.author,
                });
                world.dropHidden(repo, tree);
                try world.setTip(repo, made.sha);
            }
        },
        .@"Git.Revert" => {
            const repo = try world.subjectRepo(subject);
            try world.atRest(repo);
            const reverted = world.commitOf(request.sha) orelse
                return world.fail("fatal: bad revision '{s}'", .{request.sha});
            if (reverted.merge()) return world.fail(
                "error: commit {s} is a merge but no -m option was given.\nfatal: revert failed",
                .{reverted.sha},
            );
            try world.indexFree(a, repo);
            const before: []const Entry = if (reverted.parents.len != 0)
                world.commitOf(reverted.parents[0]).?.tree
            else
                &.{};
            const edits = try a.alloc(Edit, reverted.files.len);
            for (edits, reverted.files) |*e, file| e.* = .{ .path = file.path, .blob = blobIn(before, file.path) };
            const head_tree = world.headTree(repo);
            const tree = try edited(a, head_tree, edits);
            // Undoing a commit whose changes the branch no longer has leaves nothing to commit,
            // which git refuses.
            if (sameTree(tree, head_tree)) return world.fail("nothing to commit, working tree clean", .{});
            if (world.conflicts(repo, effect, request.sha)) {
                try world.untouched(repo, &.{conflicted}, "merge");
                return world.stop(repo, .revert, 0);
            }
            try world.untouched(repo, try pathsOf(a, try diffTrees(a, head_tree, tree)), "merge");
            try world.identified(repo);
            const parents: []const []const u8 = if (tipOf(repo)) |tip| try a.dupe([]const u8, &.{tip}) else &.{};
            const made = try world.makeCommit(.{
                .parents = parents,
                .tree = tree,
                .summary = try a.print("Revert \"{s}\"", .{reverted.summary}),
                .author = world.madeBy(repo),
            });
            world.dropHidden(repo, tree);
            try world.setTip(repo, made.sha);
        },
        // A side is taken and added, or the conflict made again from what git keeps of it, with
        // or without an operation that waits. The side of the last commit leaves the file as it
        // has it; a side that deleted the file removes it, as `git rm` does. Made again, the file
        // is conflicted, whatever the kind of conflict
        // (docs/adr/index.md#0173).
        .@"Git.ResolveFile" => {
            const repo = try world.subjectRepo(subject);
            // git takes a side only of a file that is conflicted, and makes the conflict again
            // only of one it keeps what it needs for; undoing one that is conflicted changes
            // nothing git tracks. A file that is neither conflicted nor resolved is not one the
            // app core names. Its undo changes nothing, and git says nothing; the executor fails
            // with its own words (`test/resolve_undo_test.zig`).
            const held = conflictAt(repo.conflicts.items, request.path);
            const kept = if (request.choice == .undo) conflictAt(repo.resolved.items, request.path) else null;
            const sides = if (held) |i|
                repo.conflicts.items[i]
            else if (kept) |i|
                repo.resolved.items[i]
            else if (request.choice == .undo)
                return world.refuse("git holds no conflict of {s} to make again", .{request.path})
            else
                return world.fail("error: pathspec '{s}' did not match any file(s) known to git", .{request.path});
            // An undo writes the index only where there is a conflict to make again: the lock of
            // another git fails it there (`lasting` checks it first for a side taken).
            if (request.choice == .undo) try world.indexFree(a, repo);
            const removes = switch (request.choice) {
                .head => sides.head == .deleted,
                .incoming => sides.incoming == .deleted,
                .undo => false,
            };
            switch (request.choice) {
                .head, .incoming => if (conflictAt(repo.conflicts.items, request.path)) |i| {
                    const taken = repo.conflicts.orderedRemove(i);
                    const path = taken.path;
                    try repo.resolved.append(world.w(), taken);
                    if (removes) {
                        // The file goes: a deletion of the last commit's file, or nothing.
                        unchange(repo, path);
                        if (world.inHead(repo, path)) {
                            try repo.changes.append(world.w(), .{ .path = path, .kind = .deleted });
                            try repo.staged.append(world.w(), path);
                        }
                    } else if (request.choice == .head) {
                        unchange(repo, path);
                    } else if (!has(repo.staged.items, path)) try repo.staged.append(world.w(), path);
                },
                // The status names a conflicted file as modified, whichever side deleted it, also
                // one the resolution removed.
                // Where both sides have the file, git writes it again with its markers, also over a
                // file whose markers were edited out and is conflicted still.
                .undo => if (conflictAt(repo.resolved.items, request.path)) |i| {
                    var again = repo.resolved.orderedRemove(i);
                    if (again.resolvedByHand()) again.marked = 1;
                    const path = again.path;
                    try repo.conflicts.append(world.w(), again);
                    unchange(repo, path);
                    try repo.changes.append(world.w(), .{ .path = path, .kind = .modified });
                } else if (held) |i| {
                    const c = &repo.conflicts.items[i];
                    if (c.resolvedByHand()) c.marked = 1;
                },
            }
        },
        // The index is committed. A merge makes its commit whatever it brings; a cherry-pick,
        // a revert or a rebase by the sequencer skips a commit that brings nothing, a squash merge
        // that brings nothing ends without one, and a `git am` or a rebase that applies patches
        // whose patch is not applied is refused.
        .@"Git.Continue" => {
            const repo = try world.subjectRepo(subject);
            const operation = repo.operation orelse return world.refuse("nothing waits to be continued", .{});
            const patches = patchesWait(repo);
            // A `git am` and a rebase that applies patches are not skipped by continuing: the
            // executor asks first, and runs nothing
            // (docs/adr/index.md#0177,
            // docs/adr/index.md#0181).
            if (patchNotApplied(repo)) return world.refuse(
                "the patch {s} stopped at is not applied: there is nothing to continue with",
                .{if (operation == .am) "git am" else "the rebase"},
            );
            try amIdentified(world, repo);
            try world.indexFree(a, repo);
            // The executor adds each file whose markers were all edited out, as it is, as GitHub
            // Desktop's continue stages it.
            var i_conflict: usize = 0;
            while (i_conflict < repo.conflicts.items.len) {
                if (repo.conflicts.items[i_conflict].resolvedByHand())
                    try resolveAsIs(world, repo, i_conflict, true)
                else
                    i_conflict += 1;
            }
            try world.merged(repo);
            // At an `edit` step, git refuses a change it tracks that is not added, in words of a
            // conflict though none is there.
            if (repo.editing) for (repo.changes.items) |change| {
                if (has(repo.staged.items, change.path)) continue;
                if (change.kind != .new or world.inIndex(repo, change.path)) return world.fail(
                    "You must edit all merge conflicts and then\nmark them as resolved using git add",
                    .{},
                );
            };
            repo.editing = false;
            const merging = operation == .merge and !repo.squashing;
            const staged_any = repo.staged.items.len != 0 or repo.partly.items.len != 0;
            if (merging or staged_any) try world.identified(repo);
            var committed: std.ArrayList(Committed) = .empty;
            var i: usize = 0;
            while (i < repo.changes.items.len) {
                const path = repo.changes.items[i].path;
                if (has(repo.staged.items, path)) {
                    try committed.append(a, try world.committedOf(a, repo, path));
                    _ = repo.changes.orderedRemove(i);
                } else i += 1;
            }
            repo.staged.clearRetainingCapacity();
            repo.partly.clearRetainingCapacity();
            // git keeps the conflicts of the files resolved past a continue, and forgets them at
            // the next stop at a conflict: continued, the operation stops again at one or nothing
            // waits, and the status names none. A series of patches can stop next at a patch it
            // doesn't apply, which writes no index: git keeps them there, and the status names
            // them (`nextPatches`).
            if (!patches) repo.resolved.clearRetainingCapacity();
            repo.applied.clearRetainingCapacity();
            if (merging or committed.items.len != 0) {
                // A patch is committed with its own message.
                const summary = if (patches) repo.patch else try a.print("Continued {t}", .{operation});
                _ = try world.record(a, repo, summary, "", committed.items, if (merging) repo.merge_head else null);
            }
            // The next patches of a `git am` or a rebase that applies patches are applied until one
            // stops; the next commit of a rebase or a cherry-pick stops at a conflict of its own.
            // Either way the continue went past its step, and has done what it was asked (ADR 0187).
            if (patches) return nextPatches(world, repo);
            if (repo.pending != 0) return world.stopAt(repo, operation, repo.pending - 1);
            repo.operation = null;
            repo.squashing = false;
            repo.merge_head = null;
        },
        // The patch a `git am` or a rebase that applies patches stopped at is left out, as
        // `git am --skip` and `git rebase --skip` do, once the executor asked whether the index
        // holds what HEAD has: the index and the files it holds are set back to HEAD, which leaves
        // the working tree as it is, and git forgets the files resolved. The next patches come as
        // after a continue, and one that stops ends the skip as done
        // (docs/adr/index.md#0177,
        // docs/adr/index.md#0181,
        // docs/adr/index.md#0187).
        .@"Git.Skip" => {
            const repo = try world.subjectRepo(subject);
            if (!patchesWait(repo))
                return world.refuse("no git am or rebase that applies patches waits at a patch to skip", .{});
            if (repo.conflicts.items.len != 0 or !indexIsHead(repo)) return world.refuse(
                "the patch {s} stopped at is applied, or a change was added: a skip would drop it",
                .{if (repo.operation == .am) "git am" else "the rebase"},
            );
            try amIdentified(world, repo);
            try world.indexFree(a, repo);
            repo.resolved.clearRetainingCapacity();
            repo.applied.clearRetainingCapacity();
            try nextPatches(world, repo);
        },
        // As the executor does: without an operation that waits, the conflicts a command left
        // have nothing to abort (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
        .@"Git.Abort" => {
            const repo = try world.subjectRepo(subject);
            if (repo.operation == null) return world.refuse("nothing is in progress", .{});
            try amIdentified(world, repo);
            try world.indexFree(a, repo);
            return over(repo);
        },
        // The branch goes to the commit, and what differs between it and the last commit is in
        // the working tree, as changes not added. The index is reset, so what waits ends as on
        // any reset.
        .@"Git.ResetMixed" => {
            const repo = try world.subjectRepo(subject);
            const target = world.commitOf(request.sha) orelse
                return world.fail("there is no commit {s}", .{request.sha});
            try world.indexFree(a, repo);
            try world.keepWorkingTree(repo, world.headTree(repo), target.tree);
            try world.setTip(repo, target.sha);
            resetIndex(repo);
        },
        // `git switch` refuses while an operation waits, as for a branch.
        .@"Git.CheckoutDetached" => {
            const repo = try world.subjectRepo(subject);
            try world.atRest(repo);
            const target = world.commitOf(request.sha) orelse
                return world.fail("there is no commit {s}", .{request.sha});
            try world.indexFree(a, repo);
            try world.checkout(a, repo, target.sha, null);
        },
        // As the executor does: the commits move, in the order they have in the history, to right
        // before `before`, or to the newest end without one. The commits from the oldest named on
        // are written again, but for those that keep their place and their parent.
        .@"Git.Reorder" => {
            const repo = try world.subjectRepo(subject);
            if (request.shas.len == 0) return world.refuse("no commit to move is named", .{});
            if (request.before) |before| if (has(request.shas, before))
                return world.refuse("{s} is not moved next to itself", .{before});
            const named = try a.alloc([]const u8, request.shas.len + @intFromBool(request.before != null));
            @memcpy(named[0..request.shas.len], request.shas);
            if (request.before) |before| named[named.len - 1] = before;
            const chain = try world.firstParents(a, tipOf(repo));
            _ = try world.rewritable(chain, named);
            try world.indexFree(a, repo);
            // The executor runs a rebase whatever moves, which refuses while another waits.
            try world.noRebase(repo);
            try world.noTrackedChanges(repo, "rebase");
            var at_moved: std.ArrayList(usize) = .empty;
            for (request.shas) |wanted| {
                const i = placeIn(chain, wanted).?;
                if (std.mem.findScalar(usize, at_moved.items, i) == null) try at_moved.append(a, i);
            }
            std.mem.sort(usize, at_moved.items, {}, std.sort.asc(usize));
            var after: std.ArrayList(*const Commit) = .empty;
            try after.appendSlice(a, chain);
            var moved: std.ArrayList(*const Commit) = .empty;
            for (at_moved.items) |i| try moved.append(a, chain[i]);
            var n = at_moved.items.len;
            while (n > 0) {
                n -= 1;
                _ = after.orderedRemove(at_moved.items[n]);
            }
            // Newest first, the place right before `before` is just after it.
            const at_ = if (request.before) |before| for (after.items, 0..) |c, i| {
                if (eql(c.sha, before)) break i + 1;
            } else unreachable else 0;
            try after.insertSlice(a, at_, moved.items);
            // Commits that keep their order are not written again: git has nothing to do.
            const same = for (chain, after.items) |x, y| {
                if (x != y) break false;
            } else true;
            if (same) return;
            try world.identified(repo);
            const steps = try a.alloc(Rewrite, after.items.len);
            for (steps, after.items) |*step, c| step.* = .{ .commit = c };
            try world.rewriteHistory(a, repo, chain, steps);
            if (world.conflicts(repo, effect, request.shas[0])) return world.stop(repo, .rebase, 0);
        },
        // As the executor does: the commits become part of `onto`, which keeps its place and
        // takes their changes; it and the commits after it are written again.
        .@"Git.Squash" => {
            const repo = try world.subjectRepo(subject);
            // As the executor does before it runs git.
            const summary = std.mem.trim(u8, request.summary, " \t\r\n");
            if (summary.len == 0) return world.refuse("the squash has no summary", .{});
            const named = try a.alloc([]const u8, request.shas.len + 1);
            @memcpy(named[0..request.shas.len], request.shas);
            named[named.len - 1] = request.onto;
            const chain = try world.firstParents(a, tipOf(repo));
            _ = try world.rewritable(chain, named);
            const others = for (request.shas) |wanted| {
                if (!eql(wanted, request.onto)) break true;
            } else false;
            if (!others) return world.refuse("no commit to squash into {s} is named", .{request.onto});
            const message: Rewrite.Message = .{
                .summary = summary,
                .description = std.mem.trim(u8, request.description, " \t\r\n"),
            };
            try world.indexFree(a, repo);
            try world.noRebase(repo);
            try world.noTrackedChanges(repo, "rebase");
            try world.identified(repo);
            var squashed: std.ArrayList(*const Commit) = .empty;
            var steps: std.ArrayList(Rewrite) = .empty;
            var i = chain.len;
            // From the oldest: the squashed commits are taken into `onto` in their order.
            while (i > 0) {
                i -= 1;
                if (has(request.shas, chain[i].sha) and !eql(chain[i].sha, request.onto))
                    try squashed.append(a, chain[i]);
            }
            for (chain) |c| {
                if (has(request.shas, c.sha) and !eql(c.sha, request.onto)) continue;
                const is_onto = eql(c.sha, request.onto);
                try steps.append(a, .{
                    .commit = c,
                    .also = if (is_onto) squashed.items else &.{},
                    .message = if (is_onto) message else null,
                });
            }
            try world.rewriteHistory(a, repo, chain, steps.items);
            if (world.conflicts(repo, effect, request.onto)) return world.stop(repo, .rebase, 0);
        },

        // ---- the stash and tags ----
        // As the executor finds it from `refs/stash`: a stash is made where there is a change (ADR 0218).
        // It is the current branch's, and a stash the branch had is dropped once it is made; a
        // detached HEAD has none (ADR 0247).
        .@"Git.StashPush" => {
            const repo = try world.subjectRepo(subject);
            if (eql(repo.branch, repo_file.detached))
                return world.refuse("HEAD is detached: only a branch has a stash", .{});
            try world.merged(repo);
            const made = repo.changes.items.len != 0;
            const older = stashOfBranch(repo, repo.branch);
            try world.stashChanges(repo, repo.branch);
            if (made) if (older) |i| {
                _ = repo.git.stashes.orderedRemove(i);
            };
            return .{ .stashed = made };
        },
        // As git pops it (`popStash`), the current branch's, by its place on git's stack (ADR 0247).
        .@"Git.StashPop" => {
            const repo = try world.subjectRepo(subject);
            try world.merged(repo);
            return popStash(world, a, repo, try foundBranchStash(world, repo));
        },
        // The current branch's stash, by its place on git's stack (ADR 0247); none where the
        // branch has none, or HEAD is detached.
        .@"Git.StashDrop" => {
            const repo = try world.subjectRepo(subject);
            if (eql(repo.branch, detached)) return;
            _ = repo.git.stashes.orderedRemove(stashOfBranch(repo, repo.branch) orelse return);
        },
        .@"Git.Tag" => {
            const repo = try world.subjectRepo(subject);
            const target = world.commitOf(request.sha) orelse
                return world.fail("there is no commit {s}", .{request.sha});
            if (refIn(repo.git.tags.items, request.name) != null)
                return world.fail("fatal: tag '{s}' already exists", .{request.name});
            // A tag with a message, which names who made it.
            try world.identified(repo);
            try setRef(world.w(), &repo.git.tags, try world.keep(request.name), target.sha);
        },
        .@"Git.TagDelete" => {
            const repo = try world.subjectRepo(subject);
            // A tag that is not there makes it fail, once the others are deleted.
            var missing: ?[]const u8 = null;
            for (request.tags) |tag| {
                if (refIn(repo.git.tags.items, tag) != null) {
                    dropRef(&repo.git.tags, tag);
                } else missing = missing orelse tag;
            }
            if (missing) |tag| return world.fail("error: tag '{s}' not found.", .{tag});
        },

        // ---- the platform ----
        .@"Folder.Trash" => trash(world, request.path),
        // Nothing the world holds changes.
        .@"Clipboard.Copy" => {},
        // The editors and the terminals installed; an editor or a terminal that is not opens
        // nothing (docs/adr/index.md#0207).
        .@"External.Programs" => return world.programs,
        .@"External.Open" => {
            const installed: []const t.Program, const id = switch (request) {
                .editor => |in| .{ world.programs.editors, in.program orelse return },
                .terminal => |in| .{ world.programs.terminals, in.program orelse return },
                .gitConfig => |in| .{ world.programs.editors, in.program orelse return },
                else => return,
            };
            for (installed) |program| if (eql(program.id, id)) return;
            return world.failAs(.@"Program.Missing", "", .{});
        },
        // The world's git asks nothing: no command waits for an answer, and none is given up.
        .@"Git.Answer" => return world.fail("no command of git waits for an answer", .{}),
        .@"Git.GiveUp" => {},
    }
    // A command that talks to a remote ended, and asked nothing.
    if (comptime M.ResultOf(effect) == t.RemoteEnd) return .{};
}

/// The diff `request` asks for of `repo`, as the executor reads git's patch of it
/// (src/exec/changes.zig), made from what the files hold (`text.diff`): of a file of the working
/// tree, as it is there against the last commit; of a file of the commits named, from before the
/// oldest to the newest; of a file of the current branch's stash, as the stash holds it against
/// the commit it was made on, one git didn't track against nothing. A file that is new or deleted
/// is shown whole, and no hunk of it grows; a diff of the whole file is one hunk, and an expanded
/// one is cut out of it. A conflicted file of the working tree has no lines. A binary says so, and
/// a file too long to read is none, where the two sides differ; a file not in UTF-8 says so where
/// its lines are; hiding white space, a file that changes nothing else says so. The diff of
/// commits without a file names the files they changed, by path.
pub fn diffOf(world: *World, a: Allocator, repo: *Repo, request: t.DiffRequest) Error!t.LoadedDiff {
    const of = request.of();
    const path = of.path() orelse switch (of) {
        .commits => |picked| return .{ .files = try world.filesBetween(a, picked.shas) },
        else => unreachable,
    };
    const old: ?[]const u8, const new: ?[]const u8 = switch (of) {
        .commits => unreachable,
        .working => sides: {
            // A file with no change that neither the last commit nor the index has is read from
            // the folder, where it is not.
            if (!changed(repo, path) and !world.inHead(repo, path) and !world.inIndex(repo, path))
                return world.fail("error: Could not access '{s}'", .{path});
            if (!changed(repo, path) or conflictAt(repo.conflicts.items, path) != null)
                return .{ .path = path };
            break :sides .{ try world.headText(a, repo, path), try world.workingText(a, repo, path) };
        },
        .commit => |file| sides: {
            if (file.shas.len == 0) return world.fail("no commit is named", .{});
            for (file.shas) |named| if (world.commitOf(named) == null)
                return world.fail("fatal: bad revision '{s}'", .{named});
            const oldest = world.commitOf(file.shas[file.shas.len - 1]).?;
            const before: []const Entry = if (oldest.parents.len != 0)
                world.commitOf(oldest.parents[0]).?.tree
            else
                &.{};
            const newest = world.commitOf(file.shas[0]).?;
            break :sides .{ try world.treeText(a, before, path), try world.treeText(a, newest.tree, path) };
        },
        // The current branch's stash, which the executor finds first, and fails without (ADR 0247).
        .stash => sides: {
            const stash = &repo.git.stashes.items[try foundBranchStash(world, repo)];
            const base: []const Entry = if (world.commitOf(stash.base)) |c| c.tree else &.{};
            const held = for (stash.files.items) |file| {
                if (eql(file.path, path)) break file;
            } else null;
            const added = has(stash.added.items, path);
            const untracked = if (held) |file| file.kind == .new and !added else false;
            const before = if (untracked) null else try world.treeText(a, base, path);
            const after = if (held) |file|
                if (file.kind == .deleted) null else textIn(stash.texts.items, path)
            else
                before;
            break :sides .{ before, after };
        },
    };
    const differs = if (old) |o| if (new) |n| !eql(o, n) else true else new != null;
    const special = specialOf(path);
    // The executor reads no more than `diff_cap`.
    if (special == .tooLong and differs) return .{ .path = path, .content = .tooLong };
    if (special == .binary and differs) return .{ .path = path, .content = .binary };
    const whole = old == null or new == null;
    const options: text_file.Options = .{
        .context = if (request.extent == .plain or whole) text_file.context else std.math.maxInt(u32),
        .ignore_whitespace = request.hideWhitespace,
    };
    const read = try text_file.diff(a, old orelse "", new orelse "", options);
    var loaded: t.LoadedDiff = .{ .path = path, .hunks = read.hunks, .notUtf8 = read.not_utf8 };
    // git names no file whose white space alone changed while it is hidden: the same diff showing
    // white space tells it from one that changed nothing.
    if (request.hideWhitespace and !whole and read.hunks.len == 0) {
        loaded.onlyWhitespace = (try text_file.diff(a, old.?, new.?, .{})).hunks.len != 0;
    }
    if (whole) return loaded;
    switch (request.extent) {
        .plain => text_file.grow(read.hunks, (try text_file.split(a, new.?)).len),
        .wholeFile => {},
        .expanded => |expanded| {
            var all: std.ArrayList(t.DiffLine) = .empty;
            for (read.hunks) |hunk| try all.appendSlice(a, hunk.lines);
            loaded.hunks = try text_file.expanded(a, all.items, expanded.shown);
        },
    }
    return loaded;
}

/// A number for what `value`, a diff or a request of one, holds: two of one number hold the same,
/// but by a collision of a 64-bit hash.
pub fn diffKey(value: anytype) u64 {
    var h: std.hash.Wyhash = .init(0);
    uim.typed.hash(&h, value);
    return h.final();
}

/// Picks are ordered by how many commits lead to each: one a commit descends from first.
pub const Depths = struct {
    picks: []const *const Commit,
    depths: []const usize,

    fn of(d: Depths, c: *const Commit) usize {
        for (d.picks, d.depths) |p, depth| if (p == c) return depth;
        return 0;
    }

    fn less(d: Depths, x: *const Commit, y: *const Commit) bool {
        return d.of(x) < d.of(y);
    }
};

/// `git switch` to the branch `name` of `repo`, or to one only a remote has, which is made.
pub fn switchTo(world: *World, a: Allocator, repo: *Repo, name: []const u8) Error!void {
    const branch = try world.branchFor(repo, name) orelse
        return world.fail("fatal: invalid reference: {s}", .{name});
    if (world.checkedOutAt(mainOf(repo), branch)) |at_| if (!eql(at_, repo.path))
        return world.fail("fatal: '{s}' is already used by worktree at '{s}'", .{ branch, at_ });
    try world.indexFree(a, repo);
    try world.checkout(a, repo, refIn(repo.git.branches.items, branch).?, branch);
}

/// The switch of `request`, as the executor runs it: where git refuses to carry a change of the
/// working tree, which the switch would overwrite, the changes are stashed for the branch switched
/// to, the switch runs again, and the stash is restored there, as GitHub Desktop's
/// `checkoutAndBringChanges` does; a switch that fails again restores it on the branch left, and
/// fails as it did. One refused for another reason, or without a commit to stash on, fails as git
/// does.
fn switchBringing(world: *World, a: Allocator, repo: *Repo, request: t.SwitchRequest) Error!void {
    // Named before the switch, which makes a branch only a remote has, where git makes none that
    // fails.
    const named = switchTarget(repo, request);
    switchOnce(world, a, repo, request) catch |refused| {
        if (refused != error.Failed) return refused;
        const target = named orelse return refused;
        if (tipOf(repo) == null or !try overwritesChange(world, a, repo, target)) return refused;
        // The stash is refused where another git holds the lock of the index.
        try world.indexFree(a, repo);
        try world.stashChanges(repo, request.branch);
        // The newest of git's stack, which nothing moves until it is popped.
        const place = repo.git.stashes.items.len - 1;
        switchOnce(world, a, repo, request) catch |again| {
            if (again != error.Failed) return again;
            const cause = world.cause;
            const failed_with = world.failed_with;
            const refused_before = world.refused;
            try popStash(world, a, repo, place);
            world.cause = cause;
            world.failed_with = failed_with;
            world.refused = refused_before;
            return again;
        };
        return popStash(world, a, repo, place);
    };
}

/// `git switch` to the branch of `request`, made from a remote's where it names one.
fn switchOnce(world: *World, a: Allocator, repo: *Repo, request: t.SwitchRequest) Error!void {
    if (request.track) |track| return switchTrack(world, a, repo, request.branch, track);
    try world.switchTo(a, repo, request.branch);
}

/// The commit the switch of `request` checks out, as the executor names it by its full ref: the
/// remote's branch it is made from, or the local branch; null where there is none.
fn switchTarget(repo: *Repo, request: t.SwitchRequest) ?[]const u8 {
    if (request.track) |track| {
        const link = linkNamed(repo.git, track.remote) orelse return null;
        return refIn(link.tracking.items, track.branch);
    }
    return refIn(repo.git.branches.items, request.branch);
}

/// Whether a checkout of the commit `target` in `repo` would overwrite a change: a file that
/// differs between HEAD and it has one, as `checkout` refuses.
fn overwritesChange(world: *World, a: Allocator, repo: *Repo, target: []const u8) !bool {
    const to = world.commitOf(target) orelse return false;
    const differing = try diffTrees(a, world.headTree(repo), to.tree);
    for (differing) |file| if (changeOf(repo, file.path) != null) return true;
    return false;
}

/// The changes of `repo` in the way of the merge of the commit `theirs`, which `named` names, as
/// the executor tells them (`inTheWayOfMerge` of src/exec/branches.zig): a change of a file that
/// differs between the commit the two have in common and `theirs`, and, for a merge that is no
/// fast-forward, of the file its conflict is drawn at (`mergeIn`) and a change in the index. On a
/// branch with no commit, every file of `theirs` is written. None where HEAD has `theirs`. Each
/// file `mergeIn` would refuse to overwrite is among them, so a merge that runs refuses none.
fn inTheWayOfMerge(
    world: *World,
    a: Allocator,
    repo: *Repo,
    effect: M.Effect,
    theirs: []const u8,
    named: []const u8,
) ![]const []const u8 {
    const to = world.commitOf(theirs) orelse return &.{};
    const ours = tipOf(repo);
    if (ours) |tip| if (try world.isAncestor(a, theirs, tip)) return &.{};
    const fast_forward = if (ours) |tip| try world.isAncestor(a, tip, theirs) else true;
    const from: []const Entry = if (ours) |tip|
        if (fast_forward) world.commitOf(tip).?.tree else if (try world.mergeBase(a, tip, theirs)) |b| b.tree else &.{}
    else
        world.headTree(repo);
    const written = try pathsOf(a, try diffTrees(a, from, to.tree));
    const conflicting = !fast_forward and world.conflicts(repo, effect, named);
    var in_the_way: std.ArrayList([]const u8) = .empty;
    for (repo.changes.items) |change| {
        const path = change.path;
        const writes = has(written, path) or (conflicting and eql(path, conflicted));
        if (writes or (!fast_forward and has(repo.staged.items, path))) try in_the_way.append(a, path);
    }
    return in_the_way.items;
}

/// `git switch --create <name> --track refs/remotes/<remote>/<branch>`: the branch `name` made of
/// the remote's branch as the last fetch saw it, checked out, with it as its upstream. git refuses
/// a name that is taken, a remote's branch that is not there, and a checkout that would overwrite a
/// change, and makes no branch then
/// (docs/adr/index.md#0215).
fn switchTrack(world: *World, a: Allocator, repo: *Repo, name: []const u8, track: t.RemoteBranch) Error!void {
    if (refIn(repo.git.branches.items, name) != null)
        return world.fail("fatal: a branch named '{s}' already exists", .{name});
    const link = linkNamed(repo.git, track.remote);
    const tip = (if (link) |l| refIn(l.tracking.items, track.branch) else null) orelse
        return world.fail("fatal: invalid reference: refs/remotes/{s}/{s}", .{ track.remote, track.branch });
    try world.indexFree(a, repo);
    const kept = try world.keep(name);
    try setRef(world.w(), &repo.git.branches, kept, tip);
    world.checkout(a, repo, tip, kept) catch |e| {
        dropRef(&repo.git.branches, kept);
        return e;
    };
    try world.setUpstream(repo, kept, link.?.name, track.branch);
}

/// `repo` fetches from the remote `link` now: what git knows of its branches is what it has,
/// its tags come along, and `FETCH_HEAD` is written.
/// A fetch of `repo` from the remote `link` reaches it, or fails as `reachRemote` says. git empties
/// `FETCH_HEAD` before it asks the remote (`cmd_fetch` of builtin/fetch.c), so the time of the last
/// fetch, which the status reads from the file, is now also where it fails.
pub fn reachFetching(world: *World, repo: *Repo, link: *const Link) Failed!void {
    world.reachRemote(link.url) catch |e| {
        repo.fetched = world.seconds();
        return e;
    };
}

pub fn fetchNow(world: *World, repo: *Repo, link: *Link) !void {
    try world.fetchFrom(repo, link);
    repo.fetched = world.seconds();
}

/// `repo` fetches from the remote `link`, as `git fetch --prune` does: what it knows of the
/// remote's branches is what the remote has, the tags it lacks come along, and the remote's
/// HEAD is kept where it kept none.
pub fn fetchFrom(world: *World, repo: *Repo, link: *Link) !void {
    const remote = world.remoteAt(link.url) orelse return;
    const a = world.w();
    link.tracking.clearRetainingCapacity();
    try link.tracking.appendSlice(a, remote.branches.items);
    for (remote.tags.items) |tag| {
        if (refIn(repo.git.tags.items, tag.name) == null) try repo.git.tags.append(a, tag);
    }
    if (link.head == null and refIn(remote.branches.items, remote.head) != null) link.head = remote.head;
}

/// The tags of `waiting.repository` that wait for its next push are `waiting.tags`, as the store
/// saves them.
fn saveTagsToPush(world: *World, waiting: t.RepositoryTags) !void {
    for (world.tags_to_push.items, 0..) |held, i| if (eql(held.repository, waiting.repository)) {
        _ = world.tags_to_push.orderedRemove(i);
        break;
    };
    if (waiting.tags.len == 0) return;
    const tags = try world.w().alloc([]const u8, waiting.tags.len);
    for (tags, waiting.tags) |*kept, tag| kept.* = try world.keep(tag);
    try world.tags_to_push.append(world.w(), .{ .repository = try world.keep(waiting.repository), .tags = tags });
}

/// The tags of `repo` on the commits of `tip` that `remote` lacks go there, as a push with
/// `--follow-tags` takes them. The first the remote has of a name on another commit, which it
/// refuses, if any.
pub fn sendTags(world: *World, a: Allocator, repo: *Repo, remote: *Remote, tip: []const u8) !?[]const u8 {
    const sent = try world.reach(a, &.{tip});
    var refused: ?[]const u8 = null;
    for (repo.git.tags.items) |tag| if (world.holds(sent, tag.sha)) {
        if (refIn(remote.tags.items, tag.name)) |theirs| {
            if (!eql(theirs, tag.sha) and refused == null) refused = tag.name;
        } else try remote.tags.append(world.w(), tag);
    };
    return refused;
}

/// `branch` of `repo` is pushed to the remote of `link`, with the tags of its commits and the tags
/// `tags`, as the executor pushes it, as GitHub Desktop does: a branch whose upstream is on that
/// remote to the upstream's branch, whatever its name, plainly, which the remote refuses where its
/// branch has commits this one lacks, or by force, which it refuses where its branch is not what
/// the last fetch saw; a branch without one, of any kind, plainly to its own name, which sets its
/// upstream there. A tag named that `repo` lacks fails it before anything goes, as git finds no
/// ref for it; one the remote has on another commit fails it once the branch went, as one of the
/// remote (`rejected` of src/exec/remote.zig).
pub fn push(
    world: *World,
    a: Allocator,
    repo: *Repo,
    link: *Link,
    branch: []const u8,
    kind: t.PushKind,
    tags: []const []const u8,
) Error!void {
    const tip = refIn(repo.git.branches.items, branch) orelse
        return world.refuse("{s} has no commit to push", .{branch});
    try world.reachRemote(link.url);
    for (tags) |tag| if (refIn(repo.git.tags.items, tag) == null)
        return world.failAs(.@"Remote.Failed", "error: src refspec refs/tags/{s} does not match any", .{tag});
    const remote = world.remoteAt(link.url) orelse
        return world.failAs(.@"Remote.Failed", "fatal: '{s}' does not appear to be a git repository", .{link.url});
    const kept = refName(repo.git.branches.items, branch).?;
    const upstream = if (upstreamIn(repo.git, branch)) |up| if (eql(up.remote, link.name)) up.merge else null else null;
    const to = upstream orelse kept;
    const forced = upstream != null and kind == .force;
    if (refIn(remote.branches.items, to)) |theirs| {
        if (!forced) {
            if (!try world.isAncestor(a, theirs, tip)) return error.Rejected;
        } else if (refIn(link.tracking.items, to)) |seen| {
            if (!eql(seen, theirs)) return error.Rejected;
        } else return error.Rejected;
    }
    try setRef(world.w(), &remote.branches, to, tip);
    try setRef(world.w(), &link.tracking, to, tip);
    if (upstream == null) try world.setUpstream(repo, kept, link.name, kept);
    const followed = try world.sendTags(a, repo, remote, tip);
    const named = try sendNamed(world, repo, remote, tags);
    // A tag the remote has on another commit is no commit the branch lacks: the push fails as one
    // of the remote, with git's words, and the branch has gone.
    if (followed orelse named) |tag| return world.failAs(
        .@"Remote.Failed",
        "error: failed to push some refs to '{s}'\n! [rejected] refs/tags/{s} -> refs/tags/{s} (already exists)",
        .{ link.url, tag, tag },
    );
}

/// The tags `names` of `repo` go to `remote`, whatever their commit, as a push that names them
/// takes them: the first the remote has of a name on another commit, which it refuses, if any
/// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
fn sendNamed(world: *World, repo: *Repo, remote: *Remote, names: []const []const u8) !?[]const u8 {
    var refused: ?[]const u8 = null;
    for (repo.git.tags.items) |tag| if (has(names, tag.name)) {
        if (refIn(remote.tags.items, tag.name)) |theirs| {
            if (!eql(theirs, tag.sha) and refused == null) refused = tag.name;
        } else try remote.tags.append(world.w(), tag);
    };
    return refused;
}

/// The world's time, in seconds since 1970-01-01 00:00 UTC, as git keeps a time.
pub fn seconds(world: *const World) i64 {
    return @divFloor(world.now, std.time.ms_per_s);
}

/// The index of `repo` is set back to a commit, as `git reset` does: no file is conflicted,
/// and a merge, a cherry-pick or a revert that waited is given up. A rebase or a `git am` waits
/// as it did, at an `edit` step too, and so does a cherry-pick or a revert with commits left,
/// whose sequencer git keeps; the commit that stopped is left out.
pub fn resetIndex(repo: *Repo) void {
    repo.conflicts.clearRetainingCapacity();
    repo.resolved.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    repo.staged.clearRetainingCapacity();
    repo.partly.clearRetainingCapacity();
    const keeps = if (repo.operation) |operation| switch (operation) {
        .rebase, .am => true,
        .cherryPick, .revert => repo.pending != 0,
        .merge, .conflictsLeft => false,
    } else false;
    if (keeps) return;
    repo.operation = null;
    repo.applies_patches = false;
    repo.pending = 0;
    repo.patches.clearRetainingCapacity();
    repo.editing = false;
    repo.squashing = false;
    repo.merge_head = null;
}

/// The conflicted file `conflicts[i]` of `repo` leaves the conflict as the working tree has it,
/// added to the index (`git add`) or with its entry set to the last commit's (`git reset --`):
/// either way it is no longer conflicted, and git keeps its conflict as resolved. The working
/// tree holds what the conflict left there: the head side where the incoming side deleted the
/// file, which is the last commit's; no file where both deleted it; else the markers, or the
/// incoming side where the head side deleted it, which the last commit has not
/// (docs/adr/index.md#0173,
/// `test/resolve_undo_test.zig`).
pub fn resolveAsIs(world: *World, repo: *Repo, i: usize, added: bool) !void {
    const taken = repo.conflicts.orderedRemove(i);
    const path = taken.path;
    try repo.resolved.append(world.w(), taken);
    if (taken.incoming == .deleted) {
        unchange(repo, path);
        if (taken.head == .deleted and world.inHead(repo, path)) {
            try repo.changes.append(world.w(), .{ .path = path, .kind = .deleted });
            if (added) try repo.staged.append(world.w(), path);
        }
        return;
    }
    remove(&repo.staged, path);
    forget(&repo.partly, path);
    // The status names a conflicted file as modified; the incoming side, where the head side
    // deleted the file, is a file of its own.
    if (taken.head == .deleted) for (repo.changes.items) |*change| {
        if (eql(change.path, path)) change.kind = world.written(repo, path);
    };
    if (added) try repo.staged.append(world.w(), path);
}

/// The merge, rebase, cherry-pick, revert or `git am` of `repo` is over.
/// It is given up as git's `--abort` does: the files it changed, conflicted or resolved, are as
/// the last commit has them, and so are those the index held whole; the changes that were never
/// added stay.
pub fn over(repo: *Repo) void {
    repo.operation = null;
    repo.applies_patches = false;
    repo.pending = 0;
    repo.patches.clearRetainingCapacity();
    repo.editing = false;
    repo.squashing = false;
    repo.merge_head = null;
    for ([_][]const t.Conflict{ repo.conflicts.items, repo.resolved.items }) |files| {
        for (files) |c| unchange(repo, c.path);
    }
    for (repo.applied.items) |path| unchange(repo, path);
    while (repo.staged.items.len != 0) unchange(repo, repo.staged.items[0]);
    repo.resolved.clearRetainingCapacity();
    repo.conflicts.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    repo.partly.clearRetainingCapacity();
}

/// The changes of `repo` go to the stash, named for `branch` with GitHub Desktop's marker or for
/// none, and the index and the working tree are those of the last commit again, as after a hard
/// reset, which ends what waits as `resetIndex` does.
pub fn stashChanges(world: *World, repo: *Repo, branch: ?[]const u8) !void {
    // Without a change there is nothing to put away, no stash is made and nothing is reset.
    if (repo.changes.items.len == 0) return;
    if (tipOf(repo) == null) return world.fail("You do not have the initial commit yet", .{});
    try world.putAway(repo, repo.changes.items, branch);
    repo.changes.clearRetainingCapacity();
    resetIndex(repo);
}

/// The conflicts a command left that is over are given up, as `git reset --merge` does: the
/// index is that of the last commit, the files the command changed are set back, and the
/// changes that were never added stay.
pub fn giveUp(repo: *Repo) void {
    for (repo.applied.items) |path| unchange(repo, path);
    repo.conflicts.clearRetainingCapacity();
    repo.resolved.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    repo.staged.clearRetainingCapacity();
    repo.partly.clearRetainingCapacity();
}

/// The files the commits `shas`, newest first, change, as git lists them: from before the
/// oldest to the newest, by path, so a file added and deleted between them is absent. Commits
/// of different lines of history list the files of each.
pub fn filesBetween(world: *World, a: Allocator, shas: []const []const u8) ![]const t.ChangedFile {
    if (shas.len == 0) return world.fail("no commit is named", .{});
    for (shas) |named| if (world.commitOf(named) == null) return world.fail("fatal: bad revision '{s}'", .{named});
    const history = try world.firstParents(a, shas[0]);
    const oldest = shas[shas.len - 1];
    const span: []const *const Commit = for (history, 0..) |c, i| {
        if (eql(c.sha, oldest)) break history[0 .. i + 1];
    } else &.{};
    var commits: std.ArrayList(*const Commit) = .empty;
    if (span.len != 0) try commits.appendSlice(a, span) else for (shas) |named| {
        try commits.append(a, world.commitOf(named).?);
    }
    // Whether each path was there before the oldest, and is after the newest.
    var listed: std.ArrayList(t.ChangedFile) = .empty;
    var before: std.ArrayList(bool) = .empty;
    var i = commits.items.len;
    while (i > 0) {
        i -= 1;
        for (commits.items[i].files) |file| {
            const at_ = for (listed.items, 0..) |known, n| {
                if (eql(known.path, file.path)) break n;
            } else at_: {
                try listed.append(a, file);
                try before.append(a, file.kind != .new);
                break :at_ listed.items.len - 1;
            };
            listed.items[at_].kind = file.kind;
        }
    }
    var changes: std.ArrayList(t.ChangedFile) = .empty;
    for (listed.items, before.items) |file, was| {
        const is = file.kind != .deleted;
        if (!was and !is) continue;
        try changes.append(a, .{ .path = file.path, .kind = if (!was) .new else if (!is) .deleted else .modified });
    }
    std.mem.sort(t.ChangedFile, changes.items, {}, byPath);
    return changes.items;
}

/// The commit the full ref `name` names in `git`: a branch's, `refs/heads/<name>`, or a remote's
/// as the last fetch saw it, `refs/remotes/<remote>/<name>`; null for a name that is no such ref,
/// such as a sha.
fn fullRefIn(git: *const repo_file.GitDir, name: []const u8) ?[]const u8 {
    const heads = "refs/heads/";
    if (std.mem.startsWith(u8, name, heads)) return refIn(git.branches.items, name[heads.len..]);
    const remotes = "refs/remotes/";
    if (!std.mem.startsWith(u8, name, remotes)) return null;
    const rest = name[remotes.len..];
    for (git.remotes.items) |link| {
        if (rest.len <= link.name.len or rest[link.name.len] != '/') continue;
        if (!std.mem.startsWith(u8, rest, link.name)) continue;
        if (refIn(link.tracking.items, rest[link.name.len + 1 ..])) |tip| return tip;
    }
    return null;
}
