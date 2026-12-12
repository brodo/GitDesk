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
const issues_file = @import("issues.zig");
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
const Pick = repo_file.Pick;
const TreeMerge = repo_file.TreeMerge;
const stagesOf = repo_file.stagesOf;
const hookRefuses = repo_file.hookRefuses;
const hook_refused = repo_file.hook_refused;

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

/// A command stopped at the conflicts of `merged`, a merge onto HEAD, whose files are `head`:
/// `repo` is in the middle of `operation`, or, for `conflictsLeft`, the command is over and git
/// keeps nothing of it but the conflicts. Each file the merge changed is in the working tree and
/// the index as it merged it; each conflicted file holds what the merge wrote, git's markers or
/// the side that kept the file, and git keeps its stages. The status names a conflicted file as
/// modified, whichever side deleted it. A rebase that applies patches and waits stops as one still.
pub fn stopWith(world: *World, repo: *Repo, operation: t.Operation, head: []const Entry, merged: TreeMerge) !void {
    const a = world.w();
    try world.materialize(repo);
    // A merge, a pick or a revert that stops while a rebase or a `git am` waits leaves it waiting,
    // as the status names it first.
    const waits = repo.operation != null and repo.operation != operation and
        (repo.operation == .rebase or repo.operation == .am);
    if (!waits) {
        repo.applies_patches = repo.applies_patches and operation == .rebase and repo.operation == .rebase;
        repo.operation = if (operation == .conflictsLeft) null else operation;
    }
    repo.editing = false;
    repo.conflicts.clearRetainingCapacity();
    repo.resolved.clearRetainingCapacity();
    repo.stages.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    for (try diffTrees(a, head, merged.tree)) |file| {
        if (conflictIn(merged.conflicts, file.path)) continue;
        const text = if (blobIn(merged.tree, file.path)) |blob| try world.blobText(a, file.path, blob) else null;
        try takeFile(world, repo, file.path, text, true);
        try repo.applied.append(a, try world.keep(file.path));
    }
    for (merged.conflicts) |stages| {
        const path = try world.keep(stages.path);
        try repo.conflicts.append(a, stages.conflict());
        repo.conflicts.items[repo.conflicts.items.len - 1].path = path;
        try world.keepStages(repo, stages);
        unchange(repo, path);
        try repo.changes.append(a, .{ .path = path, .kind = .modified });
        try world.setWorking(repo, path, stages.merged);
        try repo.applied.append(a, path);
    }
}

fn conflictIn(list: []const repo_file.Stages, path: []const u8) bool {
    for (list) |s| if (eql(s.path, path)) return true;
    return false;
}

/// The working tree and the index of `repo` hold `text` of the file at `path`, or no such file
/// for null, as a change where the last commit holds otherwise; the index the last commit's,
/// where `staged` says not.
pub fn takeFile(world: *World, repo: *Repo, path: []const u8, text: ?[]const u8, staged: bool) !void {
    const a = world.w();
    const kept = try world.keep(path);
    const head = try world.headText(a, repo, path);
    unchange(repo, kept);
    // Without `.gitignore`, nothing is left out.
    if (text == null and eql(path, ".gitignore")) try world.ignore(repo, "");
    const kind: t.ChangeKind = if (text == null)
        .deleted
    else if (head == null)
        .new
    else if (!eql(head.?, text.?))
        .modified
    else
        return;
    if (kind == .deleted and head == null) return;
    try repo.changes.append(a, .{ .path = kept, .kind = kind });
    if (text) |held| try world.setWorking(repo, kept, held);
    if (staged) try repo.staged.append(a, kept);
}

/// The command that runs stopped at the conflicts of `merged`, as `stopWith` leaves them, and
/// fails with git's words.
pub fn stop(world: *World, repo: *Repo, operation: t.Operation, head: []const Entry, merged: TreeMerge) Error {
    world.stopWith(repo, operation, head, merged) catch |e| return e;
    return world.fail("CONFLICT (content): Merge conflict in {s}", .{merged.conflicts[0].path});
}

/// What git's markers call a commit picked: its sha, abbreviated, and its summary.
fn pickLabel(a: Allocator, c: *const Commit) ![]const u8 {
    return a.print("{s} ({s})", .{ c.sha[0..@min(7, c.sha.len)], c.summary });
}

/// The operation that waits in `repo` is over: git keeps nothing of it. A merge, a cherry-pick or
/// a revert that stopped beside a `git am` that is over waits then.
pub fn endOperation(repo: *Repo) void {
    const after = if (repo.operation == .am) repo.after_am else null;
    repo.after_am = null;
    defer if (after) |waits| {
        repo.operation = waits.operation;
        repo.stopped_at = waits.pick;
        repo.merge_head = waits.merge_head;
        repo.merge_msg = waits.merge_msg;
        repo.merge_log = waits.merge_log;
        repo.squashing = waits.squashing;
    };
    repo.operation = null;
    repo.applies_patches = false;
    repo.pending = 0;
    repo.patches.clearRetainingCapacity();
    repo.editing = false;
    repo.squashing = false;
    repo.merge_head = null;
    repo.todo.clearRetainingCapacity();
    repo.stopped_at = null;
    repo.restack = null;
    repo.orig_head = null;
    repo.head_name = null;
    repo.abort_safety = null;
    repo.merge_msg = "";
    repo.merge_log = "";
    repo.squash_onto = null;
    repo.patch_author = null;
}

/// The commit a pick of `repo` goes onto: HEAD, or none where HEAD is the empty commit a rebase
/// from the root started at, which the pick takes the place of.
fn pickedOnto(world: *const World, repo: *Repo) ?*const Commit {
    const head = world.headCommit(repo) orelse return null;
    if (repo.squash_onto) |empty| if (eql(empty, head.sha)) return null;
    return head;
}

/// `pick` is applied onto HEAD of `repo`, as a step of git's sequencer in `operation`: picked, or
/// its changes taken back, by a merge of three trees, and committed, with the commit's message
/// and author, git's message of a revert, or into the last commit for a squash. A pick of a
/// rebase whose parent HEAD names is taken as it is. It stops at a conflict, refuses to overwrite
/// a change, and a cherry-pick stops at one that brings nothing, which a rebase leaves out.
fn applyPick(world: *World, a: Allocator, repo: *Repo, operation: t.Operation, pick: Pick) Error!void {
    const c = pick.commit;
    // A pick or a revert starts from an index that holds what HEAD has (`do_pick_commit` of git's
    // sequencer.c).
    const command = if (operation == .revert) "revert" else "cherry-pick";
    if (operation != .rebase and !repo_file.indexIsHead(repo)) return world.fail(
        "error: your local changes would be overwritten by {s}.\nhint: commit your changes or stash them " ++
            "to proceed.\nfatal: {s} failed",
        .{ command, command },
    );
    if (c.merge()) return world.fail(
        "error: commit {s} is a merge but no -m option was given.\nfatal: {s} failed",
        .{ c.sha, if (operation == .revert) "revert" else "cherry-pick" },
    );
    const head = pickedOnto(world, repo);
    const head_tree: []const Entry = if (head) |h| h.tree else &.{};
    const parent_tree: []const Entry = if (c.parents.len != 0) world.commitOf(c.parents[0]).?.tree else &.{};
    // A rebase by the apply backend applies the commit as a patch, as `git am --rebasing` does,
    // which falls back to a three-way merge whose markers name the patch by its subject.
    const as_patch = operation == .rebase and repo.applies_patches;
    if (operation == .rebase and pick.how == .pick) {
        const on_head = if (head) |h| c.parents.len != 0 and eql(c.parents[0], h.sha) else c.parents.len == 0;
        if (on_head) {
            world.untouched(repo, try pathsOf(a, c.files), "merge") catch |e| {
                if (as_patch) return notApplied(world, repo, pick);
                return e;
            };
            world.dropHidden(repo, c.tree);
            const reworded = pick.message orelse return world.setTip(repo, c.sha);
            // A reword takes the commit as it is, then amends its message, which a hook may
            // refuse: the rebase waits at it, the commit with its own message, and goes on with
            // it once continued.
            if (hookRefuses(repo, reworded.summary, reworded.description)) {
                try world.setTip(repo, c.sha);
                return world.fail(hook_refused, .{});
            }
            return commitPick(world, a, repo, pick, c.tree);
        }
    }
    const label = if (as_patch) c.summary else try pickLabel(a, c);
    const merged = switch (pick.how) {
        .pick, .squash => try world.mergeTrees(a, parent_tree, head_tree, c.tree, .{ .ours = "HEAD", .theirs = label }),
        .revert => try world.mergeTrees(a, c.tree, head_tree, parent_tree, .{
            .ours = "HEAD",
            .theirs = try a.print("parent of {s}", .{label}),
        }),
    };
    var touched: std.ArrayList([]const u8) = .empty;
    try touched.appendSlice(a, try pathsOf(a, try diffTrees(a, head_tree, merged.tree)));
    for (merged.conflicts) |s| try touched.append(a, s.path);
    world.untouched(repo, touched.items, "merge") catch |e| {
        if (as_patch) return notApplied(world, repo, pick);
        return e;
    };
    // What a rebase or a `git am` that waits beside it stopped at stays.
    const beside = repo.operation != null and repo.operation != operation;
    if (merged.conflicts.len != 0) {
        if (!beside) repo.stopped_at = pick;
        // One that stops beside a `git am` waits once that is over.
        if (beside and repo.operation == .am) repo.after_am = .{ .operation = operation, .pick = pick };
        if (as_patch) repo.patch = try world.keep(c.summary);
        return world.stop(repo, operation, head_tree, merged);
    }
    if (sameTree(merged.tree, head_tree) and pick.how != .squash) switch (operation) {
        // A commit whose changes the branch has brings nothing: git stops at it, with nothing to
        // commit, and the index the merge wrote holds no conflict resolved before it.
        // The status names a rebase or a `git am` that waits beside it.
        .cherryPick, .revert => {
            repo.resolved.clearRetainingCapacity();
            repo.stages.clearRetainingCapacity();
            // Undoing a commit whose changes the branch no longer has leaves nothing to commit,
            // which git refuses.
            if (operation == .revert) return world.fail("nothing to commit, working tree clean", .{});
            const empty = "The previous cherry-pick is now empty, possibly due to conflict resolution.";
            // Beside a `git am`, git keeps its `CHERRY_PICK_HEAD` all the same.
            if (beside) {
                if (repo.operation == .am) repo.after_am = .{ .operation = operation, .pick = pick };
                return world.fail(empty, .{});
            }
            repo.operation = .cherryPick;
            repo.stopped_at = pick;
            return world.fail(empty, .{});
        },
        else => return,
    };
    try world.identified(repo);
    // git's sequencer commits a pick with `prepare-commit-msg` alone, which may refuse it: the
    // pick waits with its changes added and nothing conflicted. A cherry-pick names it by
    // `CHERRY_PICK_HEAD`, and goes on with it once continued; a rebase refuses to go on until the
    // changes are committed, as git before 2.56 does, which puts the pick back on its list (from
    // 2.56 git keeps it, and the continue commits it, as a cherry-pick's does: git's commit
    // 18f5750beb); a revert writes no `REVERT_HEAD`, and waits only where it picked one
    // before, as a sequencer of several does: continued, it takes the commit as made
    // (`test/exec_test.zig`, "a next commit a hook refuses").
    const message = try messageOf(a, pick);
    if (!as_patch and hookRefuses(repo, message.summary, message.description)) {
        try world.stopWith(repo, operation, head_tree, merged);
        if (!beside) switch (operation) {
            .revert => repo.operation = null,
            .rebase => {},
            else => repo.stopped_at = pick,
        } else if (operation == .cherryPick and repo.operation == .am) {
            repo.after_am = .{ .operation = operation, .pick = pick };
        }
        return world.fail(hook_refused, .{});
    }
    try commitPick(world, a, repo, pick, merged.tree);
}

/// A rebase by the apply backend of `repo` stops at the patch of `pick`, which it doesn't apply
/// as it would overwrite a change or an untracked file: it changes nothing, and waits with no file
/// conflicted and the index as HEAD has it (`test/rebase_apply_stop_test.zig`).
fn notApplied(world: *World, repo: *Repo, pick: Pick) Error!void {
    repo.stopped_at = pick;
    repo.patch = try world.keep(pick.commit.summary);
    repo.abort_safety = tipOf(repo);
    repo.applied.clearRetainingCapacity();
    return world.fail("error: patch failed: the merge would overwrite a file\nPatch failed at {s}", .{
        pick.commit.summary,
    });
}

/// Whether a fold of `folds` is onto the commit `sha`.
fn isOnto(folds: []const t.Fold, sha: []const u8) bool {
    for (folds) |fold| if (eql(fold.onto, sha)) return true;
    return false;
}

/// `message` with the message of the squash `added` after it, as git writes it with no editor: its
/// summary left out where it is a `squash!`'s or a `fixup!`'s, which git comments out, and blank
/// lines between. Kept past the call, as the steps left wait past it.
fn withSquash(world: *World, a: Allocator, message: Rewrite.Message, added: *const Commit) !Rewrite.Message {
    const fixupish = std.mem.startsWith(u8, added.summary, "squash! ") or
        std.mem.startsWith(u8, added.summary, "fixup! ");
    var parts: std.ArrayList([]const u8) = .empty;
    for ([_][]const u8{ message.description, if (fixupish) "" else added.summary, added.description }) |part| {
        const trimmed = std.mem.trim(u8, part, " \t\r\n");
        if (trimmed.len != 0) try parts.append(a, trimmed);
    }
    return .{ .summary = message.summary, .description = try world.keep(try std.mem.join(a, "\n\n", parts.items)) };
}

/// The message git commits `pick` with: the commit's own, git's of a revert, or the one a squash
/// or a reword was given.
fn messageOf(a: Allocator, pick: Pick) !Rewrite.Message {
    const c = pick.commit;
    return switch (pick.how) {
        .pick => pick.message orelse .{ .summary = c.summary, .description = c.description },
        // A revert of a revert reapplies the commit, but of one reverted twice already (git's
        // sequencer.c, `do_pick_commit`).
        .revert => .{
            .summary = if (std.mem.cutPrefix(u8, c.summary, "Revert \"")) |reverted|
                if (std.mem.startsWith(u8, reverted, "Revert \""))
                    try a.print("Revert \"{s}\"", .{c.summary})
                else
                    try a.print("Reapply \"{s}", .{reverted})
            else
                try a.print("Revert \"{s}\"", .{c.summary}),
            .description = try a.print("This reverts commit {s}.", .{c.sha}),
        },
        .squash => pick.message orelse .{ .summary = c.summary, .description = c.description },
    };
}

/// The commit of `pick` with the files `tree` is made on HEAD of `repo`, which names it.
fn commitPick(world: *World, a: Allocator, repo: *Repo, pick: Pick, tree: []const Entry) !void {
    const c = pick.commit;
    const head = pickedOnto(world, repo);
    const message = try messageOf(a, pick);
    const made: repo_file.Made = switch (pick.how) {
        .pick => .{
            .parents = if (head) |h| try a.dupe([]const u8, &.{h.sha}) else &.{},
            .tree = tree,
            .summary = message.summary,
            .description = message.description,
            .author = c.author,
        },
        .revert => .{
            .parents = if (head) |h| try a.dupe([]const u8, &.{h.sha}) else &.{},
            .tree = tree,
            .summary = message.summary,
            .description = message.description,
            .author = world.madeBy(repo),
        },
        .squash => .{
            .parents = if (head) |h| h.parents else &.{},
            .tree = tree,
            .summary = message.summary,
            .description = message.description,
            .author = if (head) |h| h.author else c.author,
        },
    };
    const commit = try world.makeCommit(made);
    world.dropHidden(repo, tree);
    try world.setTip(repo, commit.sha);
    // The index the merge wrote holds no conflict resolved before it; a patch applied writes none
    // that forgets them (`nextPatches`).
    if (repo.operation == .rebase and repo.applies_patches) return;
    repo.resolved.clearRetainingCapacity();
    repo.stages.clearRetainingCapacity();
}

/// The steps `repo` has left of `operation` are applied, oldest first, until one stops, and the
/// operation is over once none is left: a rebase sets the branch it rebases to the last commit,
/// and checks it out. Between two picks of a cherry-pick something outside may change the
/// repository (`midway`). Where a step fails, the operation waits, but where none was applied of
/// a cherry-pick or a revert, which git gives up; `went_on` says one was, by a continue.
fn runTodo(
    world: *World,
    a: Allocator,
    repo: *Repo,
    operation: t.Operation,
    effect: M.Effect,
    went_on: bool,
) Error!void {
    var done: u8 = 0;
    while (repo.todo.items.len != 0) : (done += 1) {
        if (done != 0 and operation == .cherryPick) try world.midway(a, repo, effect, done);
        const pick = repo.todo.orderedRemove(0);
        applyPick(world, a, repo, operation, pick) catch |e| {
            if (repo.operation == null and repo.conflicts.items.len == 0) {
                if (operation == .rebase or done != 0 or went_on) {
                    repo.operation = operation;
                } else endOperation(repo);
            }
            return e;
        };
        try marked(world, repo, pick.marks);
    }
    finish(world, repo, operation) catch |e| return e;
}

/// The steps `marks` names were done, with the `update-ref` and the `label` after them: HEAD is
/// where those branches of the restack in progress go (`Restacking`).
fn marked(world: *World, repo: *Repo, marks: []const []const u8) !void {
    const restack = if (repo.restack) |*r| r else return;
    const head = tipOf(repo) orelse return;
    for (marks) |branch| try restack.at.append(world.w(), .{ .name = branch, .sha = head });
}

/// The cherry-pick or revert `operation` of `picks` onto HEAD of `repo`, by git's sequencer
/// (`runTodo`). While a rebase or a `git am` waits, which git keeps beside it, each is applied in
/// turn, and what waits stays.
fn pickAll(
    world: *World,
    a: Allocator,
    repo: *Repo,
    operation: t.Operation,
    picks: []const Pick,
    effect: M.Effect,
) Error!void {
    if (repo.operation != null) {
        for (picks) |pick| try applyPick(world, a, repo, operation, pick);
        return;
    }
    endOperation(repo);
    repo.orig_head = tipOf(repo);
    try repo.todo.appendSlice(world.w(), picks);
    try runTodo(world, a, repo, operation, effect, false);
}

/// The rebase, cherry-pick or revert of `repo` applied its last step: a rebase sets the branch it
/// rebases to HEAD, and checks it out.
fn finish(world: *World, repo: *Repo, operation: t.Operation) !void {
    if (operation == .rebase) if (repo.restack) |restack| {
        // The refs of `update-ref`, which git writes once the rebase ends, and the `exec` at its
        // end, which keeps where each branch went onto its parent as its base.
        for (restack.branches, 0..) |branch, i| {
            const parent = if (repo_file.stackedOf(repo.git, branch)) |s| s.parent else continue;
            const base = if (i == 0) restack.onto else refIn(restack.at.items, restack.branches[i - 1]) orelse continue;
            try repo_file.keepParent(world, repo.git, branch, parent, base);
            if (i + 1 == restack.branches.len) continue;
            const at = refIn(restack.at.items, branch) orelse continue;
            try setRef(world.w(), &repo.git.branches, branch, at);
        }
    };
    if (operation == .rebase) if (repo.head_name) |branch| {
        if (tipOf(repo)) |tip| try setRef(world.w(), &repo.git.branches, branch, tip);
        repo.branch = branch;
        repo.detached_at = "";
    };
    endOperation(repo);
}

/// HEAD of `repo` names no branch, at `commit`, or at none: the working tree follows it, as no
/// tracked file is changed. A rebase begins so, keeping the branch it rebases in `head_name`.
fn detachAt(world: *World, repo: *Repo, commit: ?[]const u8) !void {
    try world.materialize(repo);
    if (!eql(repo.branch, detached)) repo.head_name = repo.branch;
    repo.branch = detached;
    repo.detached_at = commit orelse "";
}

/// A rebase of `repo` stopped at an `edit` step: it waits with no conflicted file for the commit
/// to be changed, and the changes of the working tree stay. With `pending` 1, a commit is left to
/// pick that conflicts with the one stopped at: both change the lines of `conflicted`, which the
/// last commit has. HEAD names no branch meanwhile.
pub fn stopToEdit(world: *World, repo: *Repo, pending: u32) !void {
    const tip = tipOf(repo) orelse return;
    try world.materialize(repo);
    resetIndex(repo);
    endOperation(repo);
    try detachAt(world, repo, tip);
    repo.orig_head = tip;
    if (pending != 0) if (try world.headText(world.w(), repo, conflicted)) |was| {
        const theirs = try world.makeCommit(.{
            .parents = &.{tip},
            .tree = try edited(world.w(), world.headTree(repo), &.{.{
                .path = conflicted,
                .blob = try world.text(try conflictingText(world, was, "elsewhere")),
            }}),
            .summary = "Change app.js elsewhere",
            .author = world.at(repo_file.other_author),
        });
        unchange(repo, conflicted);
        const ours: Edit = .{ .path = conflicted, .blob = try world.text(try conflictingText(world, was, "here")) };
        _ = try world.commitEdits(repo, "Change app.js here", &.{ours}, world.at(repo_file.other_author));
        try repo.todo.append(world.w(), .{ .commit = theirs });
    };
    repo.operation = .rebase;
    repo.editing = true;
}

/// `text` with one to three of its lines changed, eight lines apart, each with `tag` after it, or
/// lines with it added where it is too short: two texts of other tags made of one text conflict in
/// each of those lines. How many, the session's seed says.
pub fn conflictingText(world: *World, text: []const u8, tag: []const u8) ![]const u8 {
    const a = world.w();
    var lines: std.ArrayList(text_file.Line) = .empty;
    try lines.appendSlice(a, try text_file.split(a, text));
    const count = 1 + world.seed % 3;
    for (0..count) |n| {
        const place = 1 + 8 * n;
        if (place < lines.items.len) {
            lines.items[place].text = try a.print("{s} // {s}", .{ lines.items[place].text, tag });
        } else {
            if (lines.items.len != 0) lines.items[lines.items.len - 1].end = true;
            try lines.append(a, .{ .text = try a.print("{s} {d}", .{ tag, n + 1 }) });
        }
    }
    return text_file.join(a, lines.items);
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
    if (repo.operation == null) {
        repo.orig_head = tipOf(repo);
        repo.todo.clearRetainingCapacity();
        repo.stopped_at = null;
        repo.head_name = null;
    }
    if (operation == .rebase and !eql(repo.branch, detached)) try detachAt(world, repo, tipOf(repo));
    repo.abort_safety = tipOf(repo);
    repo.operation = operation;
    repo.applies_patches = operation == .rebase;
    repo.pending = @intCast(left.len);
    repo.editing = false;
    repo.squashing = false;
    repo.merge_head = null;
    repo.conflicts.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    repo.patch = try world.keep(subject);
    repo.patch_author = null;
    repo.patches.clearRetainingCapacity();
    for (left) |patch| try repo.patches.append(world.w(), .{
        .subject = try world.keep(patch.subject),
        .does = patch.does,
        .path = try world.keep(patch.path),
        .before = if (patch.before) |text| try world.keep(text) else null,
        .after = if (patch.after) |text| try world.keep(text) else null,
        .author = patch.author,
    });
}

/// A `git am` of `patches` run in a terminal in `repo`, which is at rest with the index as HEAD
/// has it: each is applied in turn, until one stops, conflicted or not applied, and the am waits
/// there; it is over where each applied.
pub fn amIn(world: *World, repo: *Repo, patches: []const Patch) Error!void {
    std.debug.assert(repo.operation == null and patches.len != 0);
    endOperation(repo);
    repo.orig_head = tipOf(repo);
    repo.stopped_at = null;
    repo.operation = .am;
    repo.conflicts.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    for (patches) |patch| try repo.patches.append(world.w(), .{
        .subject = try world.keep(patch.subject),
        .does = patch.does,
        .path = try world.keep(patch.path),
        .before = if (patch.before) |text| try world.keep(text) else null,
        .after = if (patch.after) |text| try world.keep(text) else null,
        .author = patch.author,
    });
    repo.pending = @intCast(patches.len);
    try nextPatches(world, repo);
}

/// The patch `patch` of a `git am` or a rebase that applies patches, which changes a file's
/// lines, applied to `repo` with a merge of three texts, as `--3way` does: committed where its
/// lines merge, else stopped at with the conflict in the file. One without texts changes the lines
/// of `conflicted` as HEAD has them another way. Whether it stopped; null where HEAD has no file
/// for it, where it doesn't apply.
fn applyConflicting(world: *World, a: Allocator, repo: *Repo, operation: t.Operation, patch: Patch) !?bool {
    const path = if (patch.path.len != 0) patch.path else conflicted;
    const ours = try world.headText(a, repo, path) orelse return null;
    const before = patch.before orelse try conflictingText(world, ours, "as it was");
    const after = patch.after orelse try conflictingText(world, ours, "by mail");
    const merged = try text_file.merge(a, before, ours, after, .{ .ours = "HEAD", .theirs = patch.subject });
    if (merged.conflicts == 0) {
        const edit: Edit = .{ .path = path, .blob = try world.text(merged.text) };
        _ = try world.commitEdits(repo, patch.subject, &.{edit}, patch.author orelse world.madeBy(repo));
        return false;
    }
    const head = world.headTree(repo);
    const stages: repo_file.Stages = .{
        .path = path,
        .base = before,
        .ours = ours,
        .theirs = after,
        .merged = merged.text,
    };
    try world.stopWith(repo, operation, head, .{ .tree = head, .conflicts = &.{stages} });
    repo.abort_safety = tipOf(repo);
    return true;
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
        repo.patch_author = next.author;
        const applies = switch (next.does) {
            .conflicts => if (try applyConflicting(world, world.w(), repo, operation, next)) |stopped| {
                if (stopped) return;
                continue;
            } else false,
            .notApplied => false,
            .adds => !changed(repo, next.path) and !world.inHead(repo, next.path),
        };
        if (!applies) {
            repo.applied.clearRetainingCapacity();
            repo.abort_safety = tipOf(repo);
            return;
        }
        const adds: Edit = .{ .path = next.path, .blob = try world.text(repo_file.patched) };
        _ = try world.commitEdits(repo, next.subject, &.{adds}, next.author orelse world.madeBy(repo));
    }
    // git keeps the conflicts resolved, which the status names where a merge, a pick or a revert
    // waits after a `git am`.
    if (repo.after_am == null) {
        repo.resolved.clearRetainingCapacity();
        repo.stages.clearRetainingCapacity();
    }
    try finish(world, repo, operation);
}

/// What a pop of a stash makes of one of its tracked files: the text the file holds after it,
/// none for a deletion, or its conflict.
const Popped = union(enum) { text: ?[]const u8, conflict: repo_file.Stages };

/// The stash at `place` of `repo` is popped, as git pops it. As in git, the stash's changes of
/// tracked files are merged with the index, from the commit the stash was made on, each file as
/// `mergeTrees` merges it, and its untracked files restored, each on its own. The merge is refused
/// where the working tree changed a file the stash holds beyond the index. A pop that merges
/// cleanly leaves the index as it was, with the stash's new files added; one that conflicts leaves
/// what it merged in the index, and the conflicted files with no operation, their markers naming
/// the index "Updated upstream" and the stash "Stashed changes". Untracked files are restored only
/// if none is in the way. A pop that fails in any of these keeps the stash, but for one that
/// conflicts with no untracked file in the way, which git says on stdout alone: the executor drops
/// it then, as GitHub Desktop's `popStashEntry` does, where `drops` says so, as a terminal's
/// doesn't.
pub fn popStash(world: *World, a: Allocator, repo: *Repo, place: usize, drops: bool) Error!void {
    const stash = &repo.git.stashes.items[place];
    const base: []const Entry = if (world.commitOf(stash.base)) |c| c.tree else &.{};
    const in_way = for (stash.files.items) |file| {
        if (file.kind == .new and (changed(repo, file.path) or hasChange(repo.hidden.items, file.path)))
            break file.path;
    } else null;
    const overwritten = for (stash.files.items) |file| {
        if (file.kind != .new and changed(repo, file.path) and !has(repo.staged.items, file.path))
            break file.path;
    } else null;
    // What each tracked file of the stash becomes, merged with what the index holds.
    const popped = try a.alloc(?Popped, stash.files.items.len);
    var stops = false;
    for (stash.files.items, popped) |file, *out| {
        out.* = null;
        if (overwritten != null) continue;
        if (file.kind == .new and !has(stash.added.items, file.path)) continue;
        const theirs: ?[]const u8 = if (file.kind == .deleted) null else textIn(stash.texts.items, file.path);
        const ours = try world.indexText(a, repo, file.path);
        const was = try world.treeText(a, base, file.path);
        if (sameText(ours, theirs) or sameText(was, theirs)) continue;
        if (sameText(ours, was)) {
            out.* = .{ .text = theirs };
            continue;
        }
        var stages: repo_file.Stages = .{
            .path = file.path,
            .base = was,
            .ours = ours,
            .theirs = theirs,
            .merged = "",
        };
        if (ours != null and theirs != null) {
            const merged = try text_file.merge(a, was orelse "", ours.?, theirs.?, .{
                .ours = "Updated upstream",
                .theirs = "Stashed changes",
            });
            if (merged.conflicts == 0) {
                out.* = .{ .text = merged.text };
                continue;
            }
            stages.merged = merged.text;
        } else stages.merged = (ours orelse theirs).?;
        out.* = .{ .conflict = stages };
        stops = true;
    }
    if (stops) {
        repo.conflicts.clearRetainingCapacity();
        repo.resolved.clearRetainingCapacity();
        repo.stages.clearRetainingCapacity();
        repo.applied.clearRetainingCapacity();
    }
    for (stash.files.items, popped) |file, out| {
        // A file git doesn't track comes back where nothing is in its way, though another is in
        // the way of one; the others where no change of the working tree would be overwritten.
        if (file.kind == .new and !has(stash.added.items, file.path)) {
            if (changed(repo, file.path) or hasChange(repo.hidden.items, file.path)) continue;
            try bringBack(world, repo, stash, file);
            continue;
        }
        const result = out orelse continue;
        const path = try world.keep(file.path);
        // Giving the conflicts up sets back what the merge changed, a change in the index before
        // it among them, and keeps the untracked files.
        if (stops) try repo.applied.append(world.w(), path);
        switch (result) {
            .conflict => |stages| {
                try repo.conflicts.append(world.w(), stages.conflict());
                repo.conflicts.items[repo.conflicts.items.len - 1].path = path;
                try world.keepStages(repo, stages);
                unchange(repo, path);
                try repo.changes.append(world.w(), .{ .path = path, .kind = .modified });
                try world.setWorking(repo, path, stages.merged);
            },
            .text => |text| {
                const index = try world.indexText(a, repo, path);
                try takeFile(world, repo, path, text, stops or has(stash.added.items, path));
                // A clean pop sets the index back to what it held.
                const now = try world.headText(a, repo, path);
                if (!stops and !has(stash.added.items, path) and !sameText(index, now) and changed(repo, path)) {
                    if (index) |held| try setText(world.w(), &repo.partly, path, try world.keep(held));
                }
            },
        }
        if (eql(file.path, ".gitignore")) try world.ignore(repo, stash.ignored);
    }
    if (overwritten == null and in_way == null) {
        if (stops and !drops) return world.fail("CONFLICT (content): Merge conflict", .{});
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

fn sameText(x: ?[]const u8, y: ?[]const u8) bool {
    if (x == null or y == null) return x == null and y == null;
    return eql(x.?, y.?);
}

/// The current branch of `repo` is rebased onto `branch`, as `rebaseOntoCommit` does. Changes git
/// tracks make it refuse, untracked files don't.
pub fn rebaseOnto(world: *World, a: Allocator, repo: *Repo, effect: M.Effect, branch: []const u8) Error!void {
    try world.noRebase(repo);
    try world.noTrackedChanges(repo, "rebase");
    const onto = refIn(repo.git.branches.items, branch) orelse
        return world.fail("there is no branch named {s}", .{branch});
    return world.rebaseOntoCommit(a, repo, effect, onto, branch);
}

/// The current branch of `repo` is rebased onto the commit `onto`, which `named` names, as git's
/// rebase does: HEAD goes to `onto`, naming no branch, and the commits the branch has that `onto`
/// lacks are picked onto it, oldest first, but merges and those whose changes it has; one may stop
/// at a conflict, and the rebase waits with the rest. Once each is picked, the branch names the
/// last, and is checked out. A branch that has no commit of its own is set to `onto`.
pub fn rebaseOntoCommit(
    world: *World,
    a: Allocator,
    repo: *Repo,
    effect: M.Effect,
    onto: []const u8,
    named: []const u8,
) Error!void {
    const ours = tipOf(repo) orelse return world.fail("fatal: invalid upstream '{s}'", .{named});
    // Up to date, though another git holds the lock of the index.
    if (try world.isAncestor(a, onto, ours)) return;
    try world.indexFree(a, repo);
    if (try world.isAncestor(a, ours, onto)) return world.moveTo(a, repo, onto, "rebase");
    try world.identified(repo);
    const theirs = try world.reach(a, &.{onto});
    const mine = try world.walk(a, &.{ours}, 0, std.math.maxInt(usize));
    var picks: std.ArrayList(Pick) = .empty;
    var i = mine.len;
    while (i > 0) {
        i -= 1;
        const c = mine[i];
        if (theirs.has(c) or c.merge()) continue;
        try picks.append(a, .{ .commit = c });
    }
    const branch = repo.branch;
    try world.checkout(a, repo, onto, null);
    endOperation(repo);
    repo.head_name = if (eql(branch, detached)) null else branch;
    repo.orig_head = ours;
    // With `rebase.backend = apply`, each commit is applied as a patch (`applyPick`).
    if (mainOf(repo).rebase_applies) {
        repo.operation = .rebase;
        repo.applies_patches = true;
    }
    try repo.todo.appendSlice(world.w(), picks.items);
    return runTodo(world, a, repo, .rebase, effect, false);
}

/// Fails while `repo` has changes of files git tracks, in the index or beyond it, as a rebase
/// does.
pub fn noTrackedChanges(world: *World, repo: *const Repo, command: []const u8) Failed!void {
    for (repo.changes.items) |change| if (change.kind != .new or world.inIndex(repo, change.path)) {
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
    try world.noneConflicted(repo);
}

/// Fails unless `repo` is at rest: git starts no merge, cherry-pick or revert while one of
/// them, or a rebase, waits or a file is conflicted.
pub fn atRest(world: *World, repo: *const Repo) Failed!void {
    if (repo.operation) |operation| return world.fail("a {t} is in progress", .{operation});
    try world.noneConflicted(repo);
}

/// Fails unless `repo` is at rest for a merge, a cherry-pick or a revert, which git starts while a
/// rebase or a `git am` waits, as it keeps no `MERGE_HEAD`, `CHERRY_PICK_HEAD` or `REVERT_HEAD`
/// then, but no file may be conflicted (`test/fake_git_test.zig`, "a merge, a pick and a revert
/// run while a rebase or a `git am` waits").
pub fn atRestFor(world: *World, repo: *const Repo) Failed!void {
    if (repo.operation) |operation| switch (operation) {
        .rebase, .am => {},
        else => return world.fail("a {t} is in progress", .{operation}),
    };
    try world.noneConflicted(repo);
}

/// Fails where git knows no one to write a commit of `repo` as: neither the repository's own
/// config nor git's global one names someone, by a name and an email, as git asks with
/// `user.useConfigOnly`.
pub fn identified(world: *World, repo: *Repo) Failed!void {
    const who = mainOf(repo).local_identity orelse world.identity;
    if (who == null or who.?.name.len == 0 or who.?.email.len == 0)
        return world.fail("Author identity unknown\n\n*** Please tell me who you are.", .{});
}

/// Who writes an issue of `repo`, now: whom git's identity names, or no one, with no name and no
/// email, which the library finds when it asks for an identity, as it asks git.
fn issueWriter(world: *World, repo: *Repo) t.Author {
    var who = world.madeBy(repo);
    const named = mainOf(repo).local_identity orelse world.identity;
    if (named == null or named.?.name.len == 0 or named.?.email.len == 0) {
        who.name = "";
        who.email = "";
    }
    return who;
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
pub fn noneConflicted(world: *World, repo: *const Repo) Failed!void {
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

/// The commits of `chain`, the history HEAD of `repo` continues newest first, from the one at
/// `oldest` on are written again as `steps`, oldest first, as git's interactive rebase does: HEAD
/// goes to the parent of the oldest, naming no branch, and the steps are picked onto it, those
/// that keep their parent taken as they are, so that they keep their sha. One may stop at a
/// conflict, and the rebase waits with the rest; once each is picked, the branch names the last.
fn rebaseSteps(
    world: *World,
    a: Allocator,
    repo: *Repo,
    effect: M.Effect,
    chain: []const *const Commit,
    oldest: usize,
    steps: []const Pick,
) Error!void {
    // From the root, git starts at an empty commit with no parent (`squash-onto`), which the first
    // commit picked takes the place of.
    const base: []const u8 = if (oldest + 1 < chain.len) chain[oldest + 1].sha else (try world.makeCommit(.{
        .tree = &.{},
        .summary = "",
        .author = world.madeBy(repo),
    })).sha;
    const ours = tipOf(repo);
    endOperation(repo);
    try detachAt(world, repo, base);
    if (oldest + 1 == chain.len) repo.squash_onto = base;
    repo.orig_head = ours;
    try repo.todo.appendSlice(world.w(), steps);
    return runTodo(world, a, repo, .rebase, effect, false);
}

/// What a merge of the commit `theirs` into HEAD of `repo` would do, as `git merge-tree
/// --write-tree` works it out: clean where either has the other, refused where they have no
/// commit in common, else the files the merge of their trees conflicts in. A HEAD without a commit
/// foresees nothing, nor does a git that can't write the objects of the merge on a disk that is
/// full, as the executor's git fails then.
fn mergeability(world: *World, a: Allocator, repo: *const Repo, theirs: []const u8) !t.Mergeability {
    const ours = tipOf(repo) orelse return .unknown;
    if (world.disk_full) return .unknown;
    if (try world.isAncestor(a, theirs, ours) or try world.isAncestor(a, ours, theirs)) return .clean;
    const base = try world.mergeBase(a, ours, theirs) orelse return .unrelated;
    const head = world.commitOf(ours).?;
    const merged = try world.mergeTrees(a, base.tree, head.tree, world.commitOf(theirs).?.tree, .{
        .ours = "HEAD",
        .theirs = theirs,
    });
    const files: u32 = @intCast(merged.conflicts.len);
    return if (files == 0) .clean else .{ .conflicts = files };
}

// ---- the executor ----

/// Runs the effect `job` waits for, the way its executor does.
/// Whether `effect` reads the repository, or changes nothing a status holds: the saved state,
/// git's config and the platform.
pub fn keepsStatus(effect: M.Effect) bool {
    return switch (effect) {
        .@"Git.Status", .@"Git.Diff", .@"Git.Log", .@"Git.Compare", .@"Git.TopLevel", .@"Git.Locate" => true,
        // The link to the command line tool is outside every repository.
        .@"CommandLineTool.Install" => true,
        // It writes the objects of the merge it works out, which no status reads.
        .@"Git.MergeTree" => true,
        .@"Git.Reflog" => true,
        // The objects of a commit, which no status reads.
        .@"Git.Files", .@"Git.FileContent", .@"Git.Blame" => true,
        .@"Git.Version", .@"Git.RepositorySettings", .@"Git.Identity", .@"Git.SetGlobalConfig" => true,
        // The keys are outside every repository.
        .@"Git.SigningKeys" => true,
        // The issues are kept apart from the working tree, the index and the refs a status reads. A
        // sync fetches their refs alone, with `--no-tags --no-write-fetch-head`, as git-native-issuez
        // does: no tag, no branch of a remote and no time of a fetch changes.
        .@"Git.Issues", .@"Git.CreateIssue", .@"Git.EditIssue", .@"Git.SyncIssues" => true,
        .@"Git.IssueCommits" => true,
        .@"State.Read", .@"State.Welcomed", .@"State.Open", .@"State.Forget", .@"State.Rename" => true,
        .@"State.ShowDiffs", .@"State.Settings", .@"State.PromptOff", .@"State.Windows" => true,
        .@"State.HistoryOptions" => true,
        .@"State.TagsToPush", .@"State.PinnedBranches", .@"State.RepositoryGroups" => true,
        .@"Clipboard.Copy", .@"External.Open", .@"Folder.Trash", .@"External.Programs" => true,
        // A diff tool reads the versions it compares.
        .@"Git.CompareTools", .@"Git.DiffTool" => true,
        // The file a commit is written to is one the save panel picked outside the world's
        // repositories.
        .@"External.SaveAs", .@"Git.Archive", .@"Git.FormatPatch" => true,
        // So are the changes, which a temporary index of its own takes; the file a patch is read
        // from is one the open panel picked there, which the world doesn't hold.
        .@"External.PickFile", .@"Git.ChangesPatch" => true,
        else => false,
    };
}

/// An effect that changes what a status holds is about to change the repository of the
/// call's subject: the status read since is no longer its.
pub fn changing(world: *World, effect: M.Effect, call: u64, subject: ?M.Subject) void {
    if (keepsStatus(effect)) return;
    // A clone and a new repository make one where none is: in a folder that holds one, git refuses
    // them, and the repository stays as it was, its status read since with it. So does the answer
    // to a clone's question, which the clone goes on with, and to a question of a command that
    // changes nothing a status holds, a sync of the issues.
    if (effect == .@"Git.Clone" or effect == .@"Git.Init") return;
    if (effect == .@"Git.Answer") if (world.commandAnswered(call)) |command| {
        if (command == .@"Git.Clone" or keepsStatus(command)) return;
    };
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
    // does the answer a clone goes on with. Nor does an effect that keeps the status, the answer
    // that goes on with one among them, which reads no status after it to see such a change.
    const makes = effect == .@"Git.Clone" or effect == .@"Git.Init";
    const goes_on: ?M.Effect = if (effect == .@"Git.Answer") world.commandAnswered(call) else null;
    const in_repository = goes_on != .@"Git.Clone";
    const keeps = keepsStatus(effect) or if (goes_on) |command| keepsStatus(command) else false;
    const of_subject = if (job.request.subject) |s| s.repository else null;
    if (!keeps and !makes) if (in_repository) if (of_subject) |path| {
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
        .@"Git.Locate",
        .@"Git.Diff",
        .@"Git.Log",
        .@"Git.Compare",
        .@"Git.MergeTree",
        .@"Git.Reflog",
        .@"Git.Files",
        .@"Git.FileContent",
        .@"Git.Blame",
        .@"Git.RepositorySettings",
        .@"Git.SigningKeys",
        .@"Git.Issues",
        .@"Git.IssueCommits",
        .@"Git.Clone",
        .@"Git.Fetch",
        .@"Git.Push",
        .@"Git.Pull",
        .@"Git.SubmoduleUpdate",
        .@"Git.SubmoduleAdd",
        .@"Git.SyncIssues",
        .@"Git.Answer",
        .@"Git.CompareTools",
        .@"Git.DiffTool",
        .@"Git.MergeTool",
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

/// The command an answer of the call `call` goes on with: the one it keeps waiting, if one does.
pub fn commandAnswered(world: *World, call: u64) ?M.Effect {
    return std.meta.activeTag((world.waitingOf(call) orelse return null).request);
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

/// A command that talks to a remote: a clone, a fetch, a pull, a push or a sync of the issues.
fn transfers(effect: M.Effect) bool {
    return switch (effect) {
        .@"Git.Clone", .@"Git.Fetch", .@"Git.Pull", .@"Git.Push", .@"Git.SyncIssues" => true,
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
        .@"Git.Diff", .@"Git.Log", .@"Git.Compare", .@"Git.MergeTree", .@"Git.TopLevel", .@"Git.Locate" => {},
        .@"Git.Reflog", .@"Git.Files", .@"Git.FileContent", .@"Git.Blame" => {},
        // The link is made, or not at all.
        .@"CommandLineTool.Install" => {},
        .@"Git.Version", .@"Git.RepositorySettings", .@"Git.Identity", .@"State.Read" => {},
        .@"Git.SigningKeys" => {},
        .@"Git.Issues", .@"Git.IssueCommits" => {},
        // The library writes an issue in one transaction of its refs: none, or all of it.
        .@"Git.CreateIssue", .@"Git.EditIssue" => if (random.boolean()) {
            _ = world.run(a, effect, request, subject) catch |e| switch (e) {
                error.Failed, error.Rejected => {},
                else => |other| return other,
            };
        },
        // The file is written, then the issues of a state renamed in one transaction of their refs:
        // nothing, the file alone, or all of it.
        .@"Git.EditWorkflowStates" => if (random.uintLessThan(u8, 3) != 0) {
            const left: t.WorkflowStatesEdit = if (random.boolean()) .{ .states = request.states } else request;
            _ = world.run(a, effect, left, subject) catch |e| switch (e) {
                error.Failed, error.Rejected => {},
                else => |other| return other,
            };
        },
        // A sync that did nothing, merged the remote's issues and pushed none, or did all of it.
        .@"Git.SyncIssues" => if (repo) |r| switch (random.uintLessThan(u8, 3)) {
            0 => {},
            1 => if (world.remoteOf(r.git, request.branch)) |link| if (world.remoteAt(link.url)) |remote| {
                if (remote.issues) |theirs| {
                    issues_file.merge(world.w(), try world.issuesOf(r), theirs, link.name) catch |e| switch (e) {
                        error.OutOfMemory => return error.OutOfMemory,
                        else => {},
                    };
                }
            },
            else => try world.allOf(a, effect, request, subject),
        },
        .@"Clipboard.Copy", .@"External.Open", .@"Folder.Trash", .@"External.Programs" => {},
        // git, ended while the merge tool is open, puts the file back as the conflict left it, and
        // adds nothing.
        .@"Git.CompareTools", .@"Git.DiffTool", .@"Git.MergeTool" => {},
        // A file written halfway is outside the world.
        .@"External.SaveAs", .@"Git.Archive", .@"Git.FormatPatch" => {},
        .@"External.PickFile", .@"Git.ChangesPatch" => {},
        // git applies a patch to the working tree whole or not at all, and `git am` that stops is
        // given up.
        .@"Git.ApplyPatch" => {},
        // The saved state takes the place of the old one only once it is written whole, as
        // the store renames it into place: a write that failed leaves the old one.
        .@"State.Welcomed", .@"State.Open", .@"State.Forget", .@"State.Rename" => {},
        .@"State.ShowDiffs", .@"State.Settings", .@"State.PromptOff", .@"State.Windows" => {},
        .@"State.HistoryOptions" => {},
        .@"State.TagsToPush", .@"State.PinnedBranches", .@"State.RepositoryGroups" => {},
        // The repository's own name set, and not its email: git sets one at a time.
        .@"Git.SetLocalConfig" => if (repo) |r| if (request.identity) |who| if (random.boolean()) {
            const main = mainOf(r);
            // The email is read before the identity is set, which a literal assigned to it sets first.
            const email = if (main.local_identity) |was| was.email else "";
            main.local_identity = .{ .name = try world.keep(who.name), .email = email };
        },
        // Whether commits are signed set, and not the rest: git sets one key at a time.
        .@"Git.SetLocalSigning" => if (repo) |r| if (request.signing) |signing| if (random.boolean()) {
            const main = mainOf(r);
            var was = main.local_signing orelse t.Signing{};
            was.commits = signing.commits;
            main.local_signing = was;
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
        // A fetch that got the commits of the remotes before the one it stopped at, and of that one
        // or not, and a pull that fetched and merged nothing.
        .@"Git.Fetch" => if (repo) |r| switch (request.remotes) {
            .ofBranch => if (world.remoteOf(r.git, request.branch)) |link| {
                if (random.boolean()) try world.fetchNow(r, link);
            },
            .named => |name| if (repo_file.linkNamed(r.git, name)) |link| {
                if (random.boolean()) try world.fetchNow(r, link);
            },
            .all => {
                const links = try linksByName(a, r.git);
                const reached = random.uintAtMost(usize, links.len);
                for (links[0..reached]) |link| try world.fetchNow(r, link);
            },
        },
        .@"Git.Pull" => if (repo) |r| if (world.remoteOf(r.git, request.branch)) |link| {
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
        // The same, of the files named.
        .@"Git.StashFiles" => if (repo) |r| {
            const some = try changesOf(world, r, request.paths);
            const made = random.boolean() and some.len != 0 and tipOf(r) != null;
            if (made and !eql(r.branch, repo_file.detached)) try world.putAway(r, some, r.branch);
        },
        // git applies a patch whole or not at all.
        .@"Git.StashRestoreFile" => {},
        // A cherry-pick that picked the first commit and waits with the rest.
        .@"Git.CherryPick" => if (repo) |r| if (random.boolean() and request.shas.len > 1) {
            const first: M.RequestOf(effect) = .{ .shas = request.shas[0..1], .branch = request.branch };
            const ended = world.run(a, effect, first, subject) catch |e| switch (e) {
                error.Failed, error.Rejected => return world.settleSubject(subject),
                else => |other| return other,
            };
            if (ended.inTheWay.len != 0) return world.settleSubject(subject);
            if (r.operation == null) r.operation = .cherryPick;
        },
        // A rebase that applied its commits and waits, for a continue to end it.
        .@"Git.Rebase", .@"Git.Reorder", .@"Git.Squash", .@"Git.Merge" => if (repo) |r| if (random.boolean()) {
            const rebases = switch (effect) {
                .@"Git.Merge" => request.strategy == .rebase,
                else => true,
            };
            const was = tipOf(r);
            const branch = r.branch;
            world.run(a, effect, request, subject) catch |e| switch (e) {
                error.Failed, error.Rejected => return world.settleSubject(subject),
                else => |other| return other,
            };
            // The branch names the commit it named until the rebase is done, and HEAD the last
            // commit picked.
            const now = tipOf(r);
            if (rebases and r.operation == null and r.conflicts.items.len == 0 and !sameText(was, now)) {
                if (!eql(branch, detached)) if (was) |sha| try setRef(world.w(), &r.git.branches, branch, sha);
                try detachAt(world, r, now);
                r.orig_head = was;
                r.operation = .rebase;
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

/// What `repo` keeps of its issues, which its worktrees share: an empty store where it keeps none
/// yet, which a write fills.
pub fn issuesOf(world: *World, repo: *Repo) !*issues_file.Store {
    if (repo.git.issues) |store| return store;
    const store = try issues_file.empty(world.w(), world.seed);
    repo.git.issues = store;
    return store;
}

/// What `repo` keeps of its issues, as `issuesOf` gives it, holding the `.gitissuez` of its working
/// tree, which the library reads there as it reads a real one's.
pub fn issuesAt(world: *World, a: Allocator, repo: *Repo) !*issues_file.Store {
    const store = try world.issuesOf(repo);
    try issues_file.holdConfig(world.w(), store, try world.workingText(a, repo, issues_file.config_file));
    return store;
}

/// The remote a fetch of the current branch of `repo` uses, by its name, which a read of its issues
/// counts what is not pushed to; null where it has none.
pub fn issuesRemote(world: *const World, repo: *const Repo) ?[]const u8 {
    const branch: ?[]const u8 = if (eql(repo.branch, repo_file.detached)) null else repo.branch;
    return (world.remoteOf(repo.git, branch) orelse return null).name;
}

/// Whether HEAD of `repo` has files in the folder `path`.
fn holdsFolder(world: *World, repo: *const Repo, path: []const u8) bool {
    const head = world.commitOf(tipOf(repo) orelse return false) orelse return false;
    for (head.tree) |entry| {
        if (entry.path.len > path.len and std.mem.startsWith(u8, entry.path, path) and entry.path[path.len] == '/')
            return true;
    }
    return false;
}

/// Whether commit `c` changed the file at `path` against its first parent.
fn touches(c: *const Commit, path: []const u8) bool {
    for (c.files) |file| if (eql(file.path, path)) return true;
    return false;
}

/// The commit `rev` names in `repo`, as `git cat-file` reads `<rev>:<path>`.
fn commitNamed(world: *World, repo: *const Repo, rev: []const u8) Failed!*Commit {
    const sha = world.revisionIn(repo, rev) orelse return world.fail("fatal: Not a valid object name {s}", .{rev});
    return world.commitOf(sha).?;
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
    const path = if (subject) |s| s.repository else null;
    const before = if (path) |p| if (world.find(p)) |r| headOf(r) else null else null;
    const ran = perform(world, a, effect, request, subject);
    if (path) |p| if (world.find(p)) |r| try headMoved(world, r, before, @tagName(effect));
    return ran;
}

/// Where HEAD names, and how many entries its reflog had then.
const Head = struct { branch: []const u8, tip: ?[]const u8, entries: usize };

fn headOf(repo: *const Repo) Head {
    return .{ .branch = repo.branch, .tip = tipOf(repo), .entries = repo.reflog.items.len };
}

/// HEAD of `repo` was at `before`: where the command `by` moved it, the reflog gains an entry, as
/// git's does. A command that ran another, which wrote the entry, adds none of its own.
fn headMoved(world: *World, repo: *Repo, before: ?Head, by: []const u8) !void {
    const now = tipOf(repo) orelse return;
    if (before) |was| {
        if (eql(was.branch, repo.branch) and sameText(was.tip, now)) return;
        if (repo.reflog.items.len > was.entries) return;
    }
    const name = by[(std.mem.indexOfScalar(u8, by, '.') orelse 0) + 1 ..];
    try repo.reflog.append(world.w(), .{ .sha = now, .subject = name });
}

fn perform(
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
            .history = world.history_options,
            .worktrees = try a.dupe(t.RepositoryWorktree, world.open_worktrees.items),
            .settings = world.settings,
            .tagsToPush = try a.dupe(t.RepositoryTags, world.tags_to_push.items),
            .pinnedBranches = try a.dupe(t.RepositoryBranches, world.pinned_branches.items),
            .repositoryGroups = world.repository_groups,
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
            try savePinnedBranches(world, .{ .repository = request.repository });
            // It leaves its group, which stays (ADR 0296).
            const groups = try world.w().dupe(t.RepositoryGroup, world.repository_groups);
            for (groups) |*group| {
                var kept: std.ArrayList([]const u8) = .empty;
                for (group.repositories) |path| if (!eql(path, request.repository)) try kept.append(world.w(), path);
                group.repositories = kept.items;
            }
            world.repository_groups = groups;
        },
        // Every group of the repositories (ADR 0296).
        .@"State.RepositoryGroups" => world.repository_groups = uim.typed.clone(world.w(), request.groups),
        // The tags of a repository that wait for its next push: none of it is kept without one.
        .@"State.TagsToPush" => try saveTagsToPush(world, request),
        // The branches of a repository pinned: none of it is kept without one.
        .@"State.PinnedBranches" => try savePinnedBranches(world, request),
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
        .@"State.HistoryOptions" => world.history_options = request,
        .@"State.Settings" => world.settings = uim.typed.clone(world.w(), request),
        .@"State.PromptOff" => switch (request.prompt) {
            inline else => |prompt| @field(world.settings.prompts, @tagName(prompt)) = false,
        },
        .@"Git.Identity" => return .{
            .identity = world.identity,
            .defaultBranch = world.default_branch,
            .signing = world.signing,
        },
        .@"Git.SetGlobalConfig" => {
            var identity: t.Identity = world.identity orelse .{ .name = "", .email = "" };
            const signing = &world.signing;
            switch (request.key) {
                .userName => identity.name = try world.keep(request.value),
                .userEmail => identity.email = try world.keep(request.value),
                .initDefaultBranch => world.default_branch = try world.keep(request.value),
                .commitGpgSign => signing.commits = eql(request.value, "true"),
                .tagGpgSign => signing.tags = eql(request.value, "true"),
                // An id without a kind is GPG's, as git takes it without `gpg.format`.
                .userSigningKey => signing.key = if (request.value.len == 0) null else .{
                    .id = try world.keep(request.value),
                },
                .gpgFormat => if (signing.key) |*key| {
                    key.format = std.meta.stringToEnum(t.SigningFormat, request.value) orelse .openpgp;
                },
                .gpgSshAllowedSignersFile => signing.allowedSigners =
                    if (request.value.len == 0) null else try world.keep(request.value),
            }
            if (request.key == .userName or request.key == .userEmail) world.identity = identity;
        },
        .@"Git.SigningKeys" => return world.signing_keys,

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
            // As many commits of HEAD's history as the read asks for, the first page at least, in
            // the order it asks for.
            if (request.commits > t.page_size or request.order != .date)
                read.commits = try world.headCommits(a, repo, @max(t.page_size, request.commits), request.order);
            read.order = request.order;
            // Of the tags asked about, those the repository lacks are gone (ADR 0253).
            var gone: std.ArrayList([]const u8) = .empty;
            for (request.tags) |tag| if (refIn(repo.git.tags.items, tag) == null) try gone.append(a, tag);
            read.goneTags = gone.items;
            // And of the branches pinned, those it lacks (ADR 0293).
            read.gonePinned = try gonePinned(a, read.branches, request.pinned);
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
        // A folder in no repository of the world, or in one that is away, is found in none, as
        // the executor finds it (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        .@"Git.Locate" => {
            const repo = world.holding(request.path) orelse return .{};
            if (repo.away != null) return .{};
            var found: t.Located = .{ .top = repo.path, .main = if (repo.main) |main| main.path else null };
            // The world's paths are as git names them: a file's is the rest of its path, where it
            // is no folder of HEAD's files.
            if (request.look == .file and request.path.len > repo.path.len) {
                const rest = request.path[repo.path.len + 1 ..];
                if (!holdsFolder(world, repo, rest)) found.file = rest;
            }
            const ref = request.ref orelse return found;
            switch (request.look) {
                .folder, .file => {},
                .branch => found.branch = refIn(repo.git.branches.items, ref) != null,
                .commit => {
                    const sha = world.revisionIn(repo, ref) orelse return found;
                    found.sha = sha;
                    found.inHead = if (tipOf(repo)) |head| try world.isAncestor(a, sha, head) else false;
                    if (!found.inHead) {
                        var holders: std.ArrayList([]const u8) = .empty;
                        for (repo.git.branches.items) |branch| {
                            if (try world.isAncestor(a, sha, branch.sha)) try holders.append(a, branch.name);
                        }
                        found.holders = holders.items;
                    }
                },
            }
            return found;
        },
        // The world holds no file where the link goes: the link is made. A file of another's there
        // is the executor's, which test/exec_test.zig tries.
        .@"CommandLineTool.Install" => return .{ .installed = true },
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
            const pushed = try world.reach(a, try world.trackingTips(a, git));
            if (request.searches()) {
                const found = try world.searched(a, from, request.search, request.file, request.author);
                const start = @min(request.offset, found.len);
                const page = found[start..@min(found.len, start +| request.limit)];
                const commits = try a.alloc(t.CommitInfo, page.len);
                for (commits, page) |*info, c| info.* = try infoOf(a, git, c, pushed.has(c));
                // The fake renames no file: it has its one path in each commit.
                const paths = try a.alloc([]const u8, if (request.file != null) page.len else 0);
                for (paths) |*path| path.* = request.file.?;
                return .{ .commits = commits, .total = @intCast(found.len), .paths = paths };
            }
            const page = try world.walkIn(a, &.{from.sha}, request.offset, request.limit, request.order);
            const commits = try a.alloc(t.CommitInfo, page.len);
            for (commits, page) |*info, c| info.* = try infoOf(a, git, c, pushed.has(c));
            return .{ .commits = commits, .total = (try world.reach(a, &.{from.sha})).count() };
        },
        // Where HEAD was, newest first, each entry with the time of its commit.
        .@"Git.Reflog" => {
            const repo = try world.subjectRepo(subject);
            const pushed = try world.reach(a, try world.trackingTips(a, repo.git));
            const held = repo.reflog.items;
            const oldest = held.len - @min(held.len, t.reflog_limit);
            var entries: std.ArrayList(t.ReflogEntry) = .empty;
            var i = held.len;
            while (i > oldest) {
                i -= 1;
                const c = world.commitOf(held[i].sha) orelse continue;
                try entries.append(a, .{
                    .commit = try infoOf(a, repo.git, c, pushed.has(c)),
                    .subject = held[i].subject,
                    .time = c.author.time,
                    .offset = c.author.offset,
                });
            }
            return .{ .entries = entries.items };
        },
        // The files of a commit's tree, by path; none where HEAD has no commit.
        .@"Git.Files" => {
            const repo = try world.subjectRepo(subject);
            const sha = world.revisionIn(repo, request.rev) orelse {
                if (eql(request.rev, "HEAD")) return .{ .rev = request.rev };
                return world.fail("fatal: Not a valid object name {s}", .{request.rev});
            };
            const c = world.commitOf(sha).?;
            const entries = try a.alloc(t.TreeEntry, c.tree.len);
            for (entries, c.tree) |*entry, held| entry.* = .{ .path = held.path };
            return .{ .rev = request.rev, .commit = sha, .entries = entries };
        },
        // A file of a commit's tree, its lines without colours: the fake knows no language.
        .@"Git.FileContent" => {
            const repo = try world.subjectRepo(subject);
            const c = try commitNamed(world, repo, request.rev);
            const read = try world.treeText(a, c.tree, request.path) orelse
                return .{ .rev = request.rev, .path = request.path, .content = .missing };
            var lines: std.ArrayList(t.TextLine) = .empty;
            for (try text_file.split(a, read)) |line| try lines.append(a, .{ .text = line.text });
            return .{ .rev = request.rev, .path = request.path, .lines = lines.items };
        },
        // Every line of a file of a commit is the last commit's that changed the file, of the
        // history of that commit: the fake keeps no line's own.
        .@"Git.Blame" => {
            const repo = try world.subjectRepo(subject);
            const c = try commitNamed(world, repo, request.rev);
            const read = try world.treeText(a, c.tree, request.path) orelse
                return .{ .rev = request.rev, .path = request.path };
            const last = for (try world.walk(a, &.{c.sha}, 0, std.math.maxInt(usize))) |older| {
                if (touches(older, request.path)) break older;
            } else c;
            const lines = try a.alloc(u32, (try text_file.split(a, read)).len);
            @memset(lines, 0);
            const commits = try a.dupe(t.BlameCommit, &.{.{
                .sha = last.sha,
                .summary = last.summary,
                .author = last.author,
            }});
            return .{ .rev = request.rev, .path = request.path, .commits = commits, .lines = lines };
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
            const merge: t.Mergeability = if (behind.items.len == 0)
                .unknown
            else
                try mergeability(world, a, repo, theirs);
            return .{ .ahead = ahead.items, .behind = behind.items, .merge = merge };
        },
        .@"Git.MergeTree" => {
            const repo = try world.subjectRepo(subject);
            // A name that is no branch foresees nothing, as the executor's git says nothing of it.
            const theirs = refIn(repo.git.branches.items, request.branch) orelse return .unknown;
            return mergeability(world, a, repo, theirs);
        },

        // ---- repositories ----
        .@"Git.Init" => return .{ .path = (try world.addNew(request.path, null)).path },
        .@"Git.Clone" => _ = try world.addNew(request.path, request.source),
        // A URL gives the repository the remote of the request's name there, or sets the URL of
        // the one it has; no branch is published to it yet.
        .@"Git.SetRemote" => if (request.remoteUrl) |url| {
            const repo = try world.subjectRepo(subject);
            _ = try world.remoteOrNew(url);
            if (linkNamed(repo.git, request.remote)) |link| {
                link.url = try world.keep(url);
            } else _ = try world.linkFor(repo, request.remote, url);
        },
        // The remote takes its new name, with what git knew of its branches and the upstreams on
        // it; git refuses a name another remote has.
        .@"Git.RenameRemote" => {
            const repo = try world.subjectRepo(subject);
            const link = linkNamed(repo.git, request.remote) orelse
                return world.fail("error: No such remote: '{s}'", .{request.remote});
            if (linkNamed(repo.git, request.name) != null)
                return world.fail("error: remote {s} already exists.", .{request.name});
            repo_file.renameLink(repo.git, link, try world.keep(request.name));
        },
        // The remote goes, with what git knew of its branches and the upstreams on it.
        .@"Git.RemoveRemote" => {
            const repo = try world.subjectRepo(subject);
            if (!repo_file.removeLink(repo.git, request.remote))
                return world.fail("error: No such remote: '{s}'", .{request.remote});
        },
        .@"Git.RepositorySettings" => {
            const repo = try world.subjectRepo(subject);
            return .{
                .remoteUrl = if (linkNamed(repo.git, "origin")) |link| link.url else null,
                .ignored = repo.ignored,
                // The worktrees of a repository share its config.
                .identity = mainOf(repo).local_identity,
                .signing = mainOf(repo).local_signing,
            };
        },
        // The issues the worktrees of the repository share, which the library reads.
        .@"Git.Issues" => {
            const repo = try world.subjectRepo(subject);
            const store = repo.git.issues orelse try issues_file.empty(a, world.seed);
            try issues_file.holdConfig(world.w(), store, try world.workingText(a, repo, issues_file.config_file));
            const read = issues_file.read(a, store, world.issuesRemote(repo)) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return world.fail("the issues of {s} can't be read: {s}", .{
                    repo.path,
                    @import("issuez").errors.describe(e) orelse @errorName(e),
                }),
            };
            const before = &repo.git.issues_answered;
            const known = for (before.items) |was| {
                if (uim.typed.eql(was, read)) break true;
            } else false;
            if (!known) try before.append(world.w(), uim.typed.clone(world.w(), read));
            return read;
        },
        // The commits of the history of a commit by its sha that may be related to an issue.
        .@"Git.IssueCommits" => {
            const git = (try world.subjectRepo(subject)).git;
            const from = world.commitOf(request.from) orelse
                return world.fail("fatal: bad revision '{s}'", .{request.from});
            const found = try world.related(a, from, request);
            const commits = try a.alloc(t.CommitInfo, found.commits.len);
            for (commits, found.commits) |*info, c| info.* = try infoOf(a, git, c, false);
            if (commits.len == 0) return .{};
            return .{ .fixedBy = if (found.fixed) |c| c.sha else null, .commits = commits };
        },
        // A new issue of the repository, by whom git's identity names: where it names no one, git
        // says so, as for a commit, once the library asks for it, after what it checks first.
        .@"Git.CreateIssue" => {
            const repo = try world.subjectRepo(subject);
            const store = try world.issuesAt(a, repo);
            // What the library refuses is said in its words, which the executor fails with as its
            // own, so that another git's lock of the index doesn't make it `Repository.Locked`.
            const made = issues_file.create(world.w(), store, request, issueWriter(world, repo)) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.IdentityUnknown => {
                    try world.identified(repo);
                    unreachable;
                },
                else => return world.refuse("{s}", .{@import("issuez").errors.describe(e) orelse @errorName(e)}),
            };
            return .{ .id = try a.dupe(u8, made.id) };
        },
        .@"Git.EditIssue" => {
            const repo = try world.subjectRepo(subject);
            const store = try world.issuesAt(a, repo);
            const head = if (request.change == .closedByHead) tipOf(repo) else null;
            issues_file.edit(world.w(), store, request, issueWriter(world, repo), head) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.IdentityUnknown => {
                    try world.identified(repo);
                    unreachable;
                },
                error.VersionMismatch => return world.failAs(.@"Issue.Changed", "{s}", .{
                    @import("issuez").errors.describe(e).?,
                }),
                else => return world.refuse("{s}", .{@import("issuez").errors.describe(e) orelse @errorName(e)}),
            };
        },
        // The workflow states written to the working tree's `.gitissuez`, a change of it git lists,
        // and the issues of a state renamed moved; or refused, with nothing written.
        .@"Git.EditWorkflowStates" => {
            const repo = try world.subjectRepo(subject);
            const store = try world.issuesAt(a, repo);
            const was = issues_file.configOf(store);
            const wrote = issues_file.editWorkflowStates(world.w(), store, request, issueWriter(world, repo));
            // The file is written first, and stays where the issues' write fails after it.
            if (issues_file.configOf(store)) |now| {
                if (was == null or !eql(was.?, now)) try world.writeText(repo, issues_file.config_file, now);
            }
            const refused = wrote catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.IdentityUnknown => {
                    try world.identified(repo);
                    unreachable;
                },
                else => return world.refuse("{s}", .{@import("issuez").errors.describe(e) orelse @errorName(e)}),
            };
            if (refused) |refusal| return world.failAs(switch (refusal.reason) {
                .none, .unnamed, .invalid, .unlisted => .@"Issue.WorkflowStateInvalid",
                .repeated => .@"Issue.WorkflowStateRepeated",
                .noWorkTree => .@"Issue.NoWorkTree",
                .overridden => .@"Issue.WorkflowStatesOverridden",
            }, "{s}", .{try refusal.text(a)});
        },
        // The issues synced with the remote a fetch of the request's branch uses, as the library
        // syncs them: the remote's merged, and the repository's pushed there.
        .@"Git.SyncIssues" => {
            const repo = try world.subjectRepo(subject);
            const link = world.remoteOf(repo.git, request.branch) orelse
                return world.refuse("the repository has no remote", .{});
            try world.reachRemote(link.url);
            const remote = world.remoteAt(link.url) orelse return world.failAs(
                .@"Remote.Failed",
                "fatal: '{s}' does not appear to be a git repository",
                .{link.url},
            );
            const local = try world.issuesOf(repo);
            const theirs = remote.issues orelse try issues_file.empty(world.w(), world.seed);
            remote.issues = theirs;
            issues_file.sync(world.w(), local, theirs, link.name) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                else => return world.refuse("{s}", .{@import("issuez").errors.describe(e) orelse @errorName(e)}),
            };
            return .{};
        },
        .@"Git.SetLocalConfig" => {
            const repo = mainOf(try world.subjectRepo(subject));
            repo.local_identity = if (request.identity) |who| .{
                .name = try world.keep(who.name),
                .email = try world.keep(who.email),
            } else null;
        },
        .@"Git.SetLocalSigning" => {
            const repo = mainOf(try world.subjectRepo(subject));
            repo.local_signing = if (request.signing) |signing| .{
                .commits = signing.commits,
                .tags = signing.tags,
                .key = if (signing.key) |key| .{ .format = key.format, .id = try world.keep(key.id) } else null,
                .allowedSigners = if (signing.allowedSigners) |path| try world.keep(path) else null,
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
        // A submodule the working tree records is cloned where it is not, and checks out the
        // commit recorded; a path that is none updates nothing, as git does.
        .@"Git.SubmoduleUpdate" => {
            const repo = try world.subjectRepo(subject);
            for (repo.submodules.items) |*submodule| if (eql(submodule.path, request.path)) {
                submodule.state = .current;
            };
            return .{};
        },
        // The submodule is cloned at its path, at a commit of its own; a path taken is refused. A
        // remove takes it out, and refuses a path that is none.
        .@"Git.SubmoduleAdd" => {
            const repo = try world.subjectRepo(subject);
            for (repo.submodules.items) |listed| if (eql(listed.path, request.path))
                return world.refuse("'{s}' already exists in the index", .{request.path});
            try repo.submodules.append(world.w(), .{
                .path = try world.keep(request.path),
                .sha = try world.newSha(),
                .state = .current,
            });
            return .{};
        },
        .@"Git.SubmoduleRemove" => {
            const repo = try world.subjectRepo(subject);
            for (repo.submodules.items, 0..) |listed, i| if (eql(listed.path, request.path)) {
                _ = repo.submodules.orderedRemove(i);
                return;
            };
            return world.refuse("error: pathspec '{s}' did not match any file(s) known to git", .{request.path});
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
        // Git LFS's line of the pattern goes after what `.gitattributes` holds, where it holds none
        // yet; or its lines are taken out, which fails where there are none. The fake's git has
        // git-lfs, and keeps no filter or hook of it.
        .@"Git.LfsTrack" => {
            const repo = try world.subjectRepo(subject);
            const now = try world.workingText(a, repo, ".gitattributes") orelse "";
            const there = for (try repo_file.lfsPatternsOf(a, now)) |p| {
                if (eql(p, request.pattern)) break true;
            } else false;
            if (request.untrack) {
                if (!there) return world.refuse("{s} is not tracked with Git LFS", .{request.pattern});
                var kept: std.ArrayList(u8) = .empty;
                var lines = std.mem.splitScalar(u8, now, '\n');
                var first = true;
                while (lines.next()) |line| {
                    if (eql(repo_file.lfsPatternOf(line) orelse "", request.pattern)) continue;
                    if (!first) try kept.append(a, '\n');
                    first = false;
                    try kept.appendSlice(a, line);
                }
                try world.writeText(repo, ".gitattributes", kept.items);
            } else if (!there) {
                const ends = now.len == 0 or now[now.len - 1] == '\n';
                const text = try a.print("{s}{s}{s} filter=lfs diff=lfs merge=lfs -text\n", .{
                    now, if (ends) "" else "\n", request.pattern,
                });
                try world.writeText(repo, ".gitattributes", text);
            }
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
            // A file added that the index no longer holds is untracked: `.gitignore` may leave it out.
            try world.ignore(repo, repo.ignored);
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
                repo.partly.clearRetainingCapacity();
                return;
            }
            // A file neither the index nor the working tree has, a deletion added among them, git
            // finds nothing of.
            for (request.paths) |path| {
                const added_deletion = if (changeOf(repo, path)) |change|
                    change.kind == .deleted and has(repo.staged.items, path) and !has(repo.back.items, path)
                else
                    false;
                if ((!changed(repo, path) and !world.inHead(repo, path)) or added_deletion)
                    return world.fail("fatal: pathspec '{s}' did not match any files", .{path});
            }
            for (request.paths) |path| {
                if (has(repo.back.items, path)) {
                    // The file back beside its deletion is added in its place.
                    const text = if (eql(path, ".gitignore")) repo.ignored else textIn(repo.worktree.items, path).?;
                    unchange(repo, path);
                    try takeFile(world, repo, path, text, true);
                } else if (conflictAt(repo.conflicts.items, path)) |i| {
                    try resolveAsIs(world, repo, i, true);
                } else if (changed(repo, path) and !has(repo.staged.items, path)) {
                    // The index holds the file whole: what it held of it before goes.
                    forget(&repo.partly, path);
                    try repo.staged.append(world.w(), try world.keep(path));
                }
            }
        },
        .@"Git.Commit" => {
            const repo = try world.subjectRepo(subject);
            const head = world.headCommit(repo);
            if (request.amend and head == null)
                return world.fail("there is no commit to amend", .{});
            if (repo.conflicts.items.len != 0)
                return world.fail("error: Committing is not possible because you have unmerged files.", .{});
            // A `fixup!` or a `squash!` has git's summary, of the commit it names, and a squash's
            // message of its own after it, as the executor asks git.
            var summary = request.summary;
            var description = request.description;
            if (request.fixup) |of| {
                const named = world.commitOf(of.sha) orelse
                    return world.fail("fatal: could not lookup commit '{s}'", .{of.sha});
                summary = try world.keep(try std.fmt.allocPrint(a, "{t}! {s}", .{ of.how, named.summary }));
                description = if (request.summary.len == 0)
                    ""
                else if (request.description.len == 0)
                    request.summary
                else
                    try std.fmt.allocPrint(a, "{s}\n\n{s}", .{ request.summary, request.description });
                description = try world.keep(description);
            }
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
            // `prepare-commit-msg` runs with `--no-verify` too, and its refusal changes nothing.
            if (hookRefuses(repo, summary, description)) return world.fail(hook_refused, .{});
            try signable(world, world.signsCommits(repo));
            // The commit ends a merge, and a cherry-pick or a revert with no commit left; git's
            // sequencer keeps one with commits left waiting, and a rebase waits as it did. git
            // keeps the conflicts of the files resolved past the commit.
            repo.applied.clearRetainingCapacity();
            // What git keeps of a merge, a pick or a revert beside a `git am` goes with the
            // commit, which merges the one, and is the pick's, as below.
            const beside_am = repo.after_am;
            repo.after_am = null;
            const merging_from = if (merge_waits)
                repo.merge_head
            else if (beside_am) |b| (if (b.operation == .merge) b.merge_head else null) else null;
            // A commit while a cherry-pick waits at a commit, by `CHERRY_PICK_HEAD`, is by the author
            // of that commit, but an amend's (`determine_author_info` of git's builtin/commit.c).
            const picked: ?*const Commit = if (beside_am) |b|
                (if (b.operation == .cherryPick) if (b.pick) |p| p.commit else null else null)
            else if (repo.operation == .cherryPick) if (repo.stopped_at) |p| p.commit else null else null;
            if (repo.operation) |operation| switch (operation) {
                .merge => endOperation(repo),
                // Continuing goes on with the commits left.
                .cherryPick, .revert => if (repo.todo.items.len == 0) endOperation(repo) else {
                    repo.stopped_at = null;
                },
                // A rebase and a `git am` wait as they did; at an `edit` step, the commit is made
                // after the one that stopped.
                .rebase, .am, .conflictsLeft => repo.stopped_at = null,
            };
            var committed: std.ArrayList(Committed) = .empty;
            var i: usize = 0;
            while (i < repo.changes.items.len) {
                const change = repo.changes.items[i];
                if (has(repo.staged.items, change.path)) {
                    try committed.append(a, try world.committedOf(a, repo, change.path));
                    // A file back beside its deletion is one git doesn't track once that is
                    // committed.
                    if (change.kind == .deleted and repo_file.deletedAndBack(repo, change.path)) {
                        repo.changes.items[i].kind = .new;
                        repo_file.remove(&repo.back, change.path);
                        i += 1;
                        continue;
                    }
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
                made.signed = world.signsCommits(repo);
                try world.setTip(repo, made.sha);
            } else if (picked) |c| {
                const made = try world.makeCommit(.{
                    .parents = if (tipOf(repo)) |tip| try a.dupe([]const u8, &.{tip}) else &.{},
                    .tree = try world.committedTree(a, repo, committed.items),
                    .summary = summary,
                    .description = description,
                    .author = c.author,
                });
                made.signed = world.signsCommits(repo);
                try world.setTip(repo, made.sha);
            } else {
                const made = try world.record(a, repo, summary, description, committed.items, merging_from);
                made.signed = world.signsCommits(repo);
            }
        },
        // Every file the index or the last commit has is as the last commit has it: a new file
        // the index held is gone. The files git doesn't track stay.
        .@"Git.ResetHard" => {
            const repo = try world.subjectRepo(subject);
            // On a branch without a commit, as the executor does: the index is emptied, and the
            // files it held stay, untracked.
            var i: usize = 0;
            while (tipOf(repo) != null and i < repo.changes.items.len) {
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
        // The file as the last commit has it: one it doesn't have is refused. A conflicted one is
        // resolved so, and git keeps its conflict to make again, as for a side taken.
        .@"Git.RestoreFile" => {
            const repo = try world.subjectRepo(subject);
            if (!world.inHead(repo, request.path))
                return world.fail("error: pathspec '{s}' did not match any file(s) known to git", .{request.path});
            if (conflictAt(repo.conflicts.items, request.path)) |i|
                try repo.resolved.append(world.w(), repo.conflicts.orderedRemove(i));
            unchange(repo, request.path);
        },
        // HEAD goes back to the first parent, and the changes of the commit are those of the
        // index again.
        .@"Git.ResetSoft" => {
            const repo = try world.subjectRepo(subject);
            const head = world.headCommit(repo) orelse return world.fail("there is no commit before HEAD", .{});
            if (head.parents.len == 0) return world.fail("there is no commit before HEAD", .{});
            // `git reset --soft` refuses while a file is conflicted or a merge waits (`cmd_reset`).
            if (repo.conflicts.items.len != 0 or repo.merge_head != null)
                return world.fail("fatal: Cannot do a soft reset in the middle of a merge.", .{});
            const parent = world.commitOf(head.parents[0]).?;
            try world.keepWorkingTree(repo, head.tree, parent.tree);
            for (head.files) |file| if (changed(repo, file.path) and !has(repo.staged.items, file.path))
                try repo.staged.append(world.w(), changeOf(repo, file.path).?.path);
            try world.setTip(repo, parent.sha);
            // As every reset of no path, it removes `CHERRY_PICK_HEAD` and `REVERT_HEAD`, those
            // kept beside a `git am` too, and the sequencer's state where no pick is left
            // (`remove_branch_state` of git's branch.c): the pick or revert is over, and the status
            // names no file resolved.
            repo.after_am = null;
            if (repo.operation == .cherryPick or repo.operation == .revert) {
                repo.stopped_at = null;
                if (repo.todo.items.len == 0) {
                    endOperation(repo);
                    repo.resolved.clearRetainingCapacity();
                    repo.stages.clearRetainingCapacity();
                }
            }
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
        // The remote of the branch, one by its name, which git doesn't find where the repository
        // has none of the name, or every one in the order of their names, as `git remote` lists
        // them, until one fails.
        .@"Git.Fetch" => {
            const repo = try world.subjectRepo(subject);
            switch (request.remotes) {
                .ofBranch => {
                    const link = world.remoteOf(repo.git, request.branch) orelse
                        return world.refuse("the repository has no remote", .{});
                    try world.reachFetching(repo, link);
                    try world.fetchNow(repo, link);
                },
                // git takes a name it doesn't know for the path of a repository, which it empties
                // `FETCH_HEAD` before it looks for, as `reachFetching` says.
                .named => |name| {
                    const link = repo_file.linkNamed(repo.git, name) orelse {
                        repo.fetched = world.seconds();
                        return world.failAs(
                            .@"Remote.Failed",
                            "fatal: '{s}' does not appear to be a git repository",
                            .{name},
                        );
                    };
                    try world.reachFetching(repo, link);
                    try world.fetchNow(repo, link);
                },
                .all => for (try linksByName(a, repo.git)) |link| {
                    try world.reachFetching(repo, link);
                    try world.fetchNow(repo, link);
                },
            }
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
            if (mainOf(repo).pull_rebases) try world.atRest(repo) else try world.atRestFor(repo);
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
                const in_the_way = try inTheWayOfMerge(world, a, repo, theirs);
                if (in_the_way.len != 0) return .{ .inTheWay = in_the_way };
                const summary = try a.print("Merge branch '{s}' of {s}{s}", .{
                    upstream.?.merge, url, try into(a, repo),
                });
                try world.mergeIn(a, repo, theirs, theirs, false, false, summary, "");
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
            // Stacked on the branch it is based on, at its first commit (ADR 0299).
            if (request.parent) |parent| try repo_file.keepParent(world, repo.git, request.name, parent, at_.?);
            // A branch git-flow starts keeps its base (ADR 0300).
            if (request.gitFlow) if (request.from) |base| try repo.git.flow_bases.append(world.w(), .{
                .branch = try world.keep(request.name),
                .base = try world.keep(base),
            });
        },
        // `git switch` refuses while a file is conflicted or an operation waits. Where git refuses
        // to carry a change, the executor stashes, switches and restores (`switchBringing`).
        .@"Git.Switch" => {
            const repo = try world.subjectRepo(subject);
            return switchBringing(world, a, repo, request);
        },
        .@"Git.BranchRename" => {
            const repo = try world.subjectRepo(subject);
            const from = request.branch;
            // The branch HEAD names before its first commit has no ref, and is renamed too, as
            // git's `copy_or_rename_branch` does.
            const tip = refIn(repo.git.branches.items, from);
            if (tip == null and !eql(repo.branch, from))
                return world.fail("there is no branch named {s}", .{from});
            if (world.rebasedAt(mainOf(repo), from)) |at_|
                return world.fail("fatal: branch refs/heads/{s} is being rebased at {s}", .{ from, at_ });
            // A branch renamed to its own name keeps it, and leaves its upstream as any does.
            if (eql(from, request.name)) return dropUpstream(repo.git, from);
            if (refIn(repo.git.branches.items, request.name) != null)
                return world.fail("a branch named {s} already exists", .{request.name});
            const to = try world.keep(request.name);
            if (tip) |sha| for (repo.git.branches.items) |*ref| if (eql(ref.name, from)) {
                ref.* = .{ .name = to, .sha = sha };
            };
            // The worktree that has it checked out, this one or another, has it under its new name.
            const main = mainOf(repo);
            if (eql(main.branch, from)) main.branch = to;
            for (main.worktrees.items) |path| if (world.find(path)) |linked| {
                if (eql(linked.branch, from)) linked.branch = to;
            };
            dropUpstream(repo.git, from);
            // Its parent goes with it, as git moves its section, and the branches stacked on it
            // are stacked on its new name (ADR 0299).
            for (repo.git.parents.items) |*s| {
                if (eql(s.branch, from)) s.branch = to;
                if (eql(s.parent, from)) s.parent = to;
            }
            // The base git-flow kept of it is kept of its new name, as the executor moves it
            // (ADR 0300).
            for (repo.git.flow_bases.items) |*b| if (eql(b.branch, from)) {
                b.branch = to;
            };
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
            if (world.checkedOutAt(mainOf(repo), branch)) |at_| {
                const rebased = world.rebasedAt(mainOf(repo), branch) != null;
                if (rebased or !eql(at_, repo.path))
                    return world.fail("error: cannot delete branch '{s}' used by worktree at '{s}'", .{ branch, at_ });
            }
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
            try deleteBranch(world, a, repo, branch);
        },
        // As the executor does: the base checked out, the branch merged into it where it is not
        // yet, fast-forwarded where it brings one commit, then deleted (ADR 0300).
        .@"Git.FinishGitFlowBranch" => {
            const repo = try world.subjectRepo(subject);
            const tip = refIn(repo.git.branches.items, request.branch) orelse return;
            if (!eql(repo.branch, request.base)) {
                try world.atRest(repo);
                try world.switchTo(a, repo, request.base);
            }
            const merged = if (tipOf(repo)) |ours| try world.isAncestor(a, tip, ours) else false;
            if (!merged) {
                // `git merge` refuses beside what waits, as of `Git.Merge`.
                if (repo.operation == .revert) try world.noneConflicted(repo) else try world.atRestFor(repo);
                // The commits the base lacks: those of both tips but those of the base.
                const lacked = if (tipOf(repo)) |ours|
                    (try world.reach(a, &.{ tip, ours })).count() - (try world.reach(a, &.{ours})).count()
                else
                    1;
                const summary = try a.print("Merge branch '{s}'{s}", .{ request.branch, try into(a, repo) });
                // The executor names the branch by its full ref where a tag has its name.
                const label = if (refIn(repo.git.tags.items, request.branch) != null)
                    try a.print("refs/heads/{s}", .{request.branch})
                else
                    request.branch;
                // A release and a hotfix are merged with a merge commit always.
                const no_ff = request.tag != null or lacked != 1;
                try world.mergeIn(a, repo, tip, label, false, no_ff, summary, "");
            }
            if (request.tag) |tag| {
                // The production branch is tagged where the tag is not there, as of `Git.Tag`, with
                // the message the merge of the tag takes as its body.
                if (refIn(repo.git.tags.items, tag.name) == null) {
                    const head = tipOf(repo) orelse return world.fail("fatal: Failed to resolve 'HEAD'", .{});
                    try world.identified(repo);
                    try signable(world, world.signsTags(repo));
                    try setRef(world.w(), &repo.git.tags, try world.keep(tag.name), head);
                }
                const tagged = refIn(repo.git.tags.items, tag.name).?;
                if (!eql(repo.branch, tag.into)) {
                    try world.atRest(repo);
                    try world.switchTo(a, repo, tag.into);
                }
                const done = if (tipOf(repo)) |ours| try world.isAncestor(a, tagged, ours) else false;
                if (!done) {
                    if (repo.operation == .revert) try world.noneConflicted(repo) else try world.atRestFor(repo);
                    const summary = try a.print("Merge tag '{s}'{s}", .{ tag.name, try into(a, repo) });
                    // The executor names the tag by its full ref where a branch has its name.
                    const label = if (refIn(repo.git.branches.items, tag.name) != null)
                        try a.print("refs/tags/{s}", .{tag.name})
                    else
                        tag.name;
                    const body = std.mem.trim(u8, tag.message, "\n");
                    try world.mergeIn(a, repo, tagged, label, false, true, summary, body);
                }
            }
            if (!request.deleteBranch) return;
            // git deletes no branch a worktree has checked out.
            if (world.checkedOutAt(mainOf(repo), request.branch)) |at_| return world.fail(
                "error: cannot delete branch '{s}' used by worktree at '{s}'",
                .{ request.branch, at_ },
            );
            try deleteBranch(world, a, repo, request.branch);
        },
        // Each of these stops at a conflict now and then, and leaves the repository in the
        // middle of its merge, rebase or cherry-pick.
        .@"Git.Merge" => {
            const repo = try world.subjectRepo(subject);
            if (request.strategy == .rebase) return world.rebaseOnto(a, repo, effect, request.branch);
            // `git merge` refuses beside `MERGE_HEAD` and `CHERRY_PICK_HEAD` alone: it runs while a
            // revert waits too (`cmd_merge` of git's builtin/merge.c).
            if (repo.operation == .revert) try world.noneConflicted(repo) else try world.atRestFor(repo);
            // Nor beside the `MERGE_HEAD` or `CHERRY_PICK_HEAD` git keeps beside a `git am`.
            if (repo.after_am) |kept| switch (kept.operation) {
                .merge => return world.fail("fatal: You have not concluded your merge (MERGE_HEAD exists).", .{}),
                .cherryPick => return world.fail(
                    "fatal: You have not concluded your cherry-pick (CHERRY_PICK_HEAD exists).",
                    .{},
                ),
                else => {},
            };
            const theirs = refIn(repo.git.branches.items, request.branch) orelse
                return world.fail("there is no branch named {s}", .{request.branch});
            const summary = try a.print("Merge branch '{s}'{s}", .{ request.branch, try into(a, repo) });
            // The executor names the branch by its full ref where a tag has its name.
            const label = if (refIn(repo.git.tags.items, request.branch) != null)
                try a.print("refs/heads/{s}", .{request.branch})
            else
                request.branch;
            try world.mergeIn(a, repo, theirs, label, request.strategy == .squash, false, summary, "");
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
            try world.atRestFor(repo);
            try world.indexFree(a, repo);
            // `git switch` refuses while anything waits.
            if (!eql(request.branch, repo.branch)) {
                try world.atRest(repo);
                try world.switchTo(a, repo, request.branch);
            }
            const each = try a.alloc(Pick, picks.items.len);
            for (each, picks.items) |*pick, picked| pick.* = .{ .commit = picked };
            const before = tipOf(repo);
            pickAll(world, a, repo, .cherryPick, each, effect) catch |e|
                return refusedPicks(world, a, repo, before, picks.items, e);
        },
        .@"Git.Revert" => {
            const repo = try world.subjectRepo(subject);
            try world.atRestFor(repo);
            const reverted = world.commitOf(request.sha) orelse
                return world.fail("fatal: bad revision '{s}'", .{request.sha});
            if (reverted.merge()) return world.fail(
                "error: commit {s} is a merge but no -m option was given.\nfatal: revert failed",
                .{reverted.sha},
            );
            try world.indexFree(a, repo);
            const before = tipOf(repo);
            pickAll(world, a, repo, .revert, &.{.{ .commit = reverted, .how = .revert }}, effect) catch |e|
                return refusedPicks(world, a, repo, before, &.{reverted}, e);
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
                    } else {
                        // The side's text, as git keeps it; the last commit's for the head side of
                        // a conflict it keeps none of.
                        const stages = stagesOf(repo, path);
                        const side = if (stages) |s| (if (request.choice == .head) s.ours else s.theirs) else null;
                        const text = side orelse if (request.choice == .head)
                            try world.headText(a, repo, path)
                        else
                            try world.workingText(a, repo, path);
                        try takeFile(world, repo, path, text, true);
                    }
                },
                // The status names a conflicted file as modified, whichever side deleted it, also
                // one the resolution removed.
                // Where both sides have the file, git writes it again with its markers, as
                // `git checkout -m` merges the stages, also over a file whose markers were edited
                // out and is conflicted still.
                .undo => if (conflictAt(repo.resolved.items, request.path)) |i| {
                    const again = repo.resolved.orderedRemove(i);
                    const path = again.path;
                    try repo.conflicts.append(world.w(), again);
                    const now = try world.workingText(a, repo, path);
                    unchange(repo, path);
                    try repo.changes.append(world.w(), .{ .path = path, .kind = .modified });
                    if (try remerged(world, a, repo, path)) |text| {
                        try world.setWorking(repo, path, text);
                    } else if (now) |text| try world.setWorking(repo, path, text);
                } else if (held) |i| {
                    const path = repo.conflicts.items[i].path;
                    if (try remerged(world, a, repo, path)) |text| try world.setWorking(repo, path, text);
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
                if (try world.markedOf(a, repo, repo.conflicts.items[i_conflict]) == 0)
                    try resolveAsIs(world, repo, i_conflict, true)
                else
                    i_conflict += 1;
            }
            try world.noneConflicted(repo);
            // A rebase refuses a change git tracks that is not added, at an `edit` step too, in
            // words of a conflict though none is there (`cmd_rebase` of git's builtin/rebase.c).
            if (operation == .rebase) for (repo.changes.items) |change| {
                if (has(repo.staged.items, change.path)) continue;
                if (change.kind != .new or world.inIndex(repo, change.path)) return world.fail(
                    "You must edit all merge conflicts and then\nmark them as resolved using git add",
                    .{},
                );
            };
            const merging = operation == .merge and !repo.squashing;
            const staged_any = repo.staged.items.len != 0 or repo.partly.items.len != 0;
            if (merging or staged_any) try world.identified(repo);
            // A rebase by the sequencer whose pick a hook refused keeps no commit to make of the
            // changes added: git before 2.56 refuses to go on until they are committed (above).
            const rebase_merge = operation == .rebase and !patches and !repo.editing;
            if (rebase_merge and repo.stopped_at == null and staged_any) return world.fail(
                "error: you have staged changes in your working tree\nIf these changes are meant to be " ++
                    "squashed into the previous commit, run:\n\n  git commit --amend",
                .{},
            );
            // A cherry-pick or a revert of several that names no commit it stopped at, as one a hook
            // refused or a hard reset leaves it, takes the commit as made and picks the next, onto
            // an index that holds what HEAD has (`sequencer_continue` of git's sequencer.c).
            const picks_left = operation == .cherryPick or operation == .revert;
            if (picks_left and repo.stopped_at == null and staged_any) {
                const command = if (operation == .revert) "revert" else "cherry-pick";
                return world.fail(
                    "error: your local changes would be overwritten by {s}.\nhint: commit your changes or " ++
                        "stash them to proceed.\nfatal: {s} failed",
                    .{ command, command },
                );
            }
            // The commit a continue makes runs `prepare-commit-msg`, but of a patch, and nothing
            // changes where it refuses.
            if (!patches and (merging or staged_any)) {
                const message: Rewrite.Message = if (operation == .merge)
                    .{ .summary = repo.merge_msg, .description = repo.merge_log }
                else if (repo.stopped_at) |pick|
                    try messageOf(a, pick)
                else
                    .{ .summary = try a.print("Continued {t}", .{operation}), .description = "" };
                if (hookRefuses(repo, message.summary, message.description)) return world.fail(hook_refused, .{});
            }
            repo.editing = false;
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
            if (!patches) {
                repo.resolved.clearRetainingCapacity();
                repo.stages.clearRetainingCapacity();
            }
            repo.applied.clearRetainingCapacity();
            const stopped_at = repo.stopped_at;
            repo.stopped_at = null;
            if (operation == .merge) {
                // A merge commits with git's message of it, and a squash merge with nothing added
                // ends without a commit.
                if (merging or committed.items.len != 0) {
                    const message = if (repo.merge_msg.len != 0) repo.merge_msg else "Merge";
                    // The body of a merge's message, the message of a tag it merges.
                    const body = if (merging) repo.merge_log else "";
                    const head = if (merging) repo.merge_head else null;
                    _ = try world.record(a, repo, message, body, committed.items, head);
                }
                endOperation(repo);
                return;
            }
            if (committed.items.len != 0) {
                if (stopped_at) |pick| {
                    // The commit stopped at, with its message, or its changes squashed in; a
                    // rebase by the apply backend's patch with its commit's message.
                    try commitPick(world, a, repo, pick, try world.committedTree(a, repo, committed.items));
                } else if (patches) {
                    // A patch is committed with its own message, by whom its mail names.
                    const made = try world.makeCommit(.{
                        .parents = if (tipOf(repo)) |tip| try a.dupe([]const u8, &.{tip}) else &.{},
                        .tree = try world.committedTree(a, repo, committed.items),
                        .summary = repo.patch,
                        .author = repo.patch_author orelse world.madeBy(repo),
                    });
                    try world.setTip(repo, made.sha);
                } else {
                    const summary = try a.print("Continued {t}", .{operation});
                    _ = try world.record(a, repo, summary, "", committed.items, null);
                }
            }
            // The next patches of a `git am` or a rebase that applies patches are applied until one
            // stops; the next commits of a rebase, a cherry-pick or a revert likewise, those of a
            // rebase by the apply backend too. Either way the continue went past its step, and has
            // done what it was asked (ADR 0187).
            if (patches and stopped_at == null) return nextPatches(world, repo);
            if (stopped_at) |pick| try marked(world, repo, pick.marks);
            // A revert a hook refused names no commit it stopped at: the continue is not past it.
            runTodo(world, a, repo, operation, effect, true) catch |e| switch (e) {
                error.Failed => if (repo.operation == null or (operation == .revert and repo.stopped_at == null))
                    return e,
                else => |other| return other,
            };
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
            // The reset of the index removes what git keeps of a merge, a pick or a revert beside
            // the `git am` (`clean_index` of git's builtin/am.c).
            repo.after_am = null;
            // A rebase by the apply backend leaves out the commit it stopped at, and goes on with
            // those left.
            const skipped = repo.stopped_at orelse return nextPatches(world, repo);
            repo.stopped_at = null;
            try marked(world, repo, skipped.marks);
            runTodo(world, a, repo, .rebase, effect, true) catch |e| switch (e) {
                error.Failed => if (repo.operation == null) return e,
                else => |other| return other,
            };
        },
        // As the executor does: without an operation that waits, the conflicts a command left
        // have nothing to abort (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
        .@"Git.Abort" => {
            const repo = try world.subjectRepo(subject);
            if (repo.operation == null) return world.refuse("nothing is in progress", .{});
            try amIdentified(world, repo);
            // Where HEAD moved since the `git am` last stopped, git forgets the am and leaves the
            // index and HEAD as they are (`safe_to_abort` of git's builtin/am.c), and what it keeps
            // of a merge, a pick or a revert beside it, which waits then.
            if (repo.operation == .am) if (repo.abort_safety) |safe| if (!eql(safe, tipOf(repo) orelse "")) {
                return endOperation(repo);
            };
            try world.indexFree(a, repo);
            // Else the reset of the index removes that too (`clean_index` of git's builtin/am.c).
            if (repo.operation == .am) repo.after_am = null;
            return world.abandon(repo);
        },
        // The branch goes to the commit, and what differs between it and the last commit is in
        // the working tree, as changes not added. The index is reset, so what waits ends as on
        // any reset.
        .@"Git.ResetMixed" => {
            const repo = try world.subjectRepo(subject);
            const target = world.commitOf(request.sha) orelse
                return world.fail("there is no commit {s}", .{request.sha});
            try world.indexFree(a, repo);
            // A conflicted file is a change of the kind its text makes it once the index is reset.
            var was_conflicted: std.ArrayList(Committed) = .empty;
            for (repo.conflicts.items) |c| try was_conflicted.append(a, .{
                .path = c.path,
                .text = try world.workingText(a, repo, c.path),
            });
            // A mixed reset keeps the conflicts git holds, those of the files conflicted among them
            // (`test/resolve_undo_test.zig`).
            var kept: std.ArrayList(t.Conflict) = .empty;
            try kept.appendSlice(a, repo.resolved.items);
            try kept.appendSlice(a, repo.conflicts.items);
            const stages = try a.dupe(repo_file.Stages, repo.stages.items);
            try world.keepWorkingTree(repo, world.headTree(repo), target.tree);
            try world.setTip(repo, target.sha);
            resetIndex(repo);
            for (was_conflicted.items) |file| try takeFile(world, repo, file.path, file.text, false);
            try repo.resolved.appendSlice(world.w(), kept.items);
            try repo.stages.appendSlice(world.w(), stages);
            // A file added that the index no longer holds is untracked: `.gitignore` may leave it out.
            try world.ignore(repo, repo.ignored);
        },
        // HEAD, and its branch, go to the commit, and the working tree with it where a file
        // differs between the two: git refuses where such a file has a change, and in a merge.
        // The other changes stay, none of them added.
        .@"Git.ResetKeep" => {
            const repo = try world.subjectRepo(subject);
            const target = world.commitOf(request.sha) orelse
                return world.fail("fatal: Could not parse object '{s}'.", .{request.sha});
            if (repo.operation == .merge)
                return world.fail("fatal: Cannot do a keep reset in the middle of a merge.", .{});
            try world.noneConflicted(repo);
            try world.indexFree(a, repo);
            try world.moveTo(a, repo, target.sha, "reset");
            resetIndex(repo);
            try world.ignore(repo, repo.ignored);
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
            const oldest = try world.rewritable(chain, named);
            var steps: std.ArrayList(Pick) = .empty;
            var k = oldest + 1;
            while (k > 0) {
                k -= 1;
                try steps.append(a, .{ .commit = after.items[k] });
            }
            try rebaseSteps(world, a, repo, effect, chain, oldest, steps.items);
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
            const oldest = try world.rewritable(chain, named);
            const others = for (request.shas) |wanted| {
                if (!eql(wanted, request.onto)) break true;
            } else false;
            if (!others) return world.refuse("no commit to squash into {s} is named", .{request.onto});
            // The steps left wait past the call, which keeps its request no longer.
            const message: Rewrite.Message = .{
                .summary = try world.keep(summary),
                .description = try world.keep(std.mem.trim(u8, request.description, " \t\r\n")),
            };
            try world.indexFree(a, repo);
            try world.noRebase(repo);
            try world.noTrackedChanges(repo, "rebase");
            try world.identified(repo);
            var squashed: std.ArrayList(Pick) = .empty;
            var i = oldest + 1;
            // From the oldest: the squashed commits are taken into `onto` in their order.
            while (i > 0) {
                i -= 1;
                if (has(request.shas, chain[i].sha) and !eql(chain[i].sha, request.onto))
                    try squashed.append(a, .{ .commit = chain[i], .how = .squash, .message = message });
            }
            var steps: std.ArrayList(Pick) = .empty;
            i = oldest + 1;
            while (i > 0) {
                i -= 1;
                const c = chain[i];
                if (has(request.shas, c.sha) and !eql(c.sha, request.onto)) continue;
                try steps.append(a, .{ .commit = c });
                if (eql(c.sha, request.onto)) try steps.appendSlice(a, squashed.items);
            }
            try rebaseSteps(world, a, repo, effect, chain, oldest, steps.items);
        },
        // As the executor does: the commits of each fold follow the commit it is onto, oldest
        // first, each squashed into it; a fixup keeps its message, a squash adds its own, without
        // its summary that names the commit, as git writes it with no editor. Every other commit
        // keeps its place.
        .@"Git.Autosquash" => {
            const repo = try world.subjectRepo(subject);
            var named: std.ArrayList([]const u8) = .empty;
            for (request.folds) |fold| {
                try named.append(a, fold.onto);
                for (fold.commits) |folded| {
                    if (eql(folded.sha, fold.onto)) return world.refuse("{s} is not folded into itself", .{fold.onto});
                    try named.append(a, folded.sha);
                }
            }
            if (named.items.len == request.folds.len) return world.refuse("no commit to fold in is named", .{});
            const chain = try world.firstParents(a, tipOf(repo));
            const oldest = try world.rewritable(chain, named.items);
            for (request.folds) |fold| for (fold.commits) |folded| {
                if (placeIn(chain, folded.sha).? > placeIn(chain, fold.onto).?)
                    return world.refuse("{s} is older than {s}, which it is folded into", .{ folded.sha, fold.onto });
            };
            try world.indexFree(a, repo);
            try world.noRebase(repo);
            try world.noTrackedChanges(repo, "rebase");
            try world.identified(repo);
            var steps: std.ArrayList(Pick) = .empty;
            var i = oldest + 1;
            while (i > 0) {
                i -= 1;
                const c = chain[i];
                if (has(named.items, c.sha) and !isOnto(request.folds, c.sha)) continue;
                try steps.append(a, .{ .commit = c });
                for (request.folds) |fold| if (eql(fold.onto, c.sha)) {
                    // The steps left wait past the call, which keeps its request no longer.
                    var message: Rewrite.Message = .{ .summary = c.summary, .description = c.description };
                    for (fold.commits) |folded| {
                        const added = chain[placeIn(chain, folded.sha).?];
                        if (folded.how == .squash) message = try withSquash(world, a, message, added);
                        try steps.append(a, .{ .commit = added, .how = .squash, .message = message });
                    }
                };
            }
            try rebaseSteps(world, a, repo, effect, chain, oldest, steps.items);
        },
        // As the executor does: HEAD's message is amended alone, and the index and the working
        // tree stay; an older commit is reworded by a rebase from its parent, which writes the
        // commits after it again.
        .@"Git.Reword" => {
            const repo = try world.subjectRepo(subject);
            // As the executor does before it runs git.
            const summary = std.mem.trim(u8, request.summary, " \t\r\n");
            if (summary.len == 0) return world.refuse("the message has no summary", .{});
            const message: Rewrite.Message = .{
                .summary = try world.keep(summary),
                .description = try world.keep(std.mem.trim(u8, request.description, " \t\r\n")),
            };
            const head = world.headCommit(repo) orelse return world.refuse("the branch has no commit", .{});
            if (request.sha.len >= 4 and std.mem.startsWith(u8, head.sha, request.sha)) {
                if (repo.operation) |operation| if (operation != .conflictsLeft)
                    return world.refuse("{t} waits: the last commit is not amended beside it", .{operation});
                try world.indexFree(a, repo);
                try world.identified(repo);
                if (hookRefuses(repo, message.summary, message.description)) return world.fail(hook_refused, .{});
                const made = try world.makeCommit(.{
                    .parents = head.parents,
                    .tree = head.tree,
                    .summary = message.summary,
                    .description = message.description,
                    .author = head.author,
                });
                return world.setTip(repo, made.sha);
            }
            const chain = try world.firstParents(a, tipOf(repo));
            const oldest = try world.rewritable(chain, &.{request.sha});
            try world.indexFree(a, repo);
            try world.noRebase(repo);
            try world.noTrackedChanges(repo, "rebase");
            try world.identified(repo);
            var steps: std.ArrayList(Pick) = .empty;
            var i = oldest + 1;
            while (i > 0) {
                i -= 1;
                try steps.append(a, .{ .commit = chain[i], .message = if (i == oldest) message else null });
            }
            try rebaseSteps(world, a, repo, effect, chain, oldest, steps.items);
        },

        // ---- the stash and tags ----
        // As the executor finds it from `refs/stash`: a stash is made where there is a change (ADR 0218).
        // It is the current branch's, and a stash the branch had is dropped once it is made; a
        // detached HEAD has none (ADR 0247).
        .@"Git.StashPush" => {
            const repo = try world.subjectRepo(subject);
            if (eql(repo.branch, repo_file.detached))
                return world.refuse("HEAD is detached: only a branch has a stash", .{});
            try world.noneConflicted(repo);
            // git stashes nothing on a branch without a commit, whatever changed.
            if (tipOf(repo) == null) return world.fail("You do not have the initial commit yet", .{});
            const made = repo.changes.items.len != 0;
            const older = stashOfBranch(repo, repo.branch);
            try world.stashChanges(repo, repo.branch);
            if (made) if (older) |i| {
                _ = repo.git.stashes.orderedRemove(i);
            };
            return .{ .stashed = made };
        },
        // As `Git.StashPush` does, of the files named: the others stay as they are, in the index
        // and the working tree. Files of no change make no stash, files git doesn't know neither.
        .@"Git.StashFiles" => {
            const repo = try world.subjectRepo(subject);
            if (eql(repo.branch, repo_file.detached))
                return world.refuse("HEAD is detached: only a branch has a stash", .{});
            try world.noneConflicted(repo);
            const some = try changesOf(world, repo, request.paths);
            if (some.len == 0) return .{ .stashed = false };
            if (tipOf(repo) == null) return world.fail("You do not have the initial commit yet", .{});
            const older = stashOfBranch(repo, repo.branch);
            try world.putAway(repo, some, repo.branch);
            for (some) |change| unchange(repo, change.path);
            if (older) |i| _ = repo.git.stashes.orderedRemove(i);
            return .{ .stashed = true };
        },
        // The stash's change of one file applied to the working tree, as `git apply` applies the
        // patch, whole or not at all, and the stash kept: the fake refuses it where the working
        // tree changed the file, or the last commit holds another version of it than the one the
        // stash was made on.
        .@"Git.StashRestoreFile" => {
            const repo = try world.subjectRepo(subject);
            const stash = &repo.git.stashes.items[try foundBranchStash(world, repo)];
            const file = for (stash.files.items) |file| {
                if (eql(file.path, request.path)) break file;
            } else return world.fail("the stash holds no change of {s}", .{request.path});
            const base: []const Entry = if (world.commitOf(stash.base)) |c| c.tree else &.{};
            const moved = !std.meta.eql(blobIn(base, file.path), blobIn(world.headTree(repo), file.path));
            if (changed(repo, file.path) or moved) {
                return world.fail("error: patch failed: {s}:1\nerror: {s}: patch does not apply", .{
                    file.path, file.path,
                });
            }
            try bringBack(world, repo, stash, file);
        },
        // As git pops it (`popStash`), the current branch's, by its place on git's stack (ADR 0247).
        .@"Git.StashPop" => {
            const repo = try world.subjectRepo(subject);
            // The executor finds the stash before git is asked.
            const place = try foundBranchStash(world, repo);
            try world.noneConflicted(repo);
            return popStash(world, a, repo, place, true);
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
            try signable(world, world.signsTags(repo));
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
        // The parent a branch is stacked on, as `stack.setParent` writes it: the base kept where it
        // is in the branch's history, else the commit the two last shared (ADR 0299).
        .@"Git.SetParent" => {
            const repo = try world.subjectRepo(subject);
            const tip = refIn(repo.git.branches.items, request.branch) orelse
                return world.fail("fatal: Needed a single revision", .{});
            const parent = request.parent orelse
                return repo_file.keepParent(world, repo.git, request.branch, null, "");
            const parent_tip = refIn(repo.git.branches.items, parent) orelse
                return world.fail("fatal: Needed a single revision", .{});
            if (repo_file.stackedOf(repo.git, request.branch)) |s| {
                if (s.base.len != 0 and try world.isAncestor(a, s.base, tip)) {
                    return repo_file.keepParent(world, repo.git, request.branch, parent, s.base);
                }
            }
            const shared = try world.mergeBase(a, parent_tip, tip);
            try repo_file.keepParent(world, repo.git, request.branch, parent, if (shared) |c| c.sha else "");
        },
        // git-flow's keys, and its development branch made from its production branch where the
        // repository lacks it, as `git_flow.setUp` does (ADR 0300).
        .@"Git.SetUpGitFlow" => {
            const repo = try world.subjectRepo(subject);
            const production = refIn(repo.git.branches.items, request.production) orelse
                return world.fail("fatal: Needed a single revision", .{});
            if (refIn(repo.git.branches.items, request.development) == null) {
                try setRef(world.w(), &repo.git.branches, try world.keep(request.development), production);
            }
            const p = request.prefixes;
            repo.git.git_flow = .{
                .production = try world.keep(request.production),
                .development = try world.keep(request.development),
                .prefixes = .{
                    .feature = try world.keep(p.feature),
                    .bugfix = try world.keep(p.bugfix),
                    .release = try world.keep(p.release),
                    .hotfix = try world.keep(p.hotfix),
                    .support = try world.keep(p.support),
                    .versionTag = try world.keep(p.versionTag),
                },
            };
        },
        // A restack, as `stack.restack` writes its rebase: each branch's own commits picked onto
        // the lowest one's parent, with where each goes marked after them; the branch checked out
        // before is checked out again where it doesn't stop (ADR 0299).
        .@"Git.Restack" => {
            const repo = try world.subjectRepo(subject);
            if (request.steps.len == 0) return world.refuse("no branch to restack is named", .{});
            const branches = repo.git.branches.items;
            const onto = refIn(branches, request.steps[0].parent) orelse
                return world.fail("fatal: Needed a single revision", .{});
            const last = request.steps[request.steps.len - 1].branch;
            const last_tip = refIn(branches, last) orelse
                return world.fail("fatal: invalid upstream 'refs/heads/{s}'", .{last});
            try world.noRebase(repo);
            try world.noTrackedChanges(repo, "rebase");
            try world.identified(repo);
            var picks: std.ArrayList(Pick) = .empty;
            var leading: std.ArrayList([]const u8) = .empty;
            const names = try world.w().alloc([]const u8, request.steps.len);
            for (request.steps, names) |step, *name| {
                name.* = try world.keep(step.branch);
                const tip = refIn(branches, step.branch) orelse
                    return world.fail("fatal: bad revision 'refs/heads/{s}'", .{step.branch});
                const parent_tip = refIn(branches, step.parent) orelse
                    return world.fail("fatal: bad revision '^refs/heads/{s}'", .{step.parent});
                if (step.base) |base| if (world.commitOf(base) == null)
                    return world.fail("fatal: bad revision '^{s}'", .{base});
                const theirs = try world.reach(a, if (step.base) |base| &.{ parent_tip, base } else &.{parent_tip});
                const mine = try world.walk(a, &.{tip}, 0, std.math.maxInt(usize));
                var i = mine.len;
                while (i > 0) {
                    i -= 1;
                    if (theirs.has(mine[i]) or mine[i].merge()) continue;
                    try picks.append(a, .{ .commit = mine[i] });
                }
                if (picks.items.len == 0) {
                    try leading.append(a, name.*);
                } else {
                    const after = &picks.items[picks.items.len - 1];
                    after.marks = try std.mem.concat(world.w(), []const u8, &.{ after.marks, &.{name.*} });
                }
            }
            // git's rebase checks out the last branch, and goes to `onto` naming none.
            try world.indexFree(a, repo);
            try world.checkout(a, repo, onto, null);
            endOperation(repo);
            repo.head_name = names[names.len - 1];
            repo.orig_head = last_tip;
            repo.restack = .{ .onto = onto, .branches = names };
            try marked(world, repo, leading.items);
            try repo.todo.appendSlice(world.w(), picks.items);
            try runTodo(world, a, repo, .rebase, effect, false);
            if (request.back) |back| {
                const at = refIn(repo.git.branches.items, back) orelse back;
                try world.checkout(a, repo, at, if (refIn(repo.git.branches.items, back) != null) back else null);
            }
        },

        // ---- commits written to a file the save panel picked, which the world doesn't hold ----
        .@"Git.Archive" => {
            const repo = try world.subjectRepo(subject);
            const rev = request.rev;
            const found = if (std.mem.startsWith(u8, rev, "refs/tags/"))
                refIn(repo.git.tags.items, rev["refs/tags/".len..]) != null
            else if (std.mem.startsWith(u8, rev, "refs/heads/"))
                refIn(repo.git.branches.items, rev["refs/heads/".len..]) != null
            else
                world.commitOf(rev) != null;
            if (!found) return world.fail("fatal: not a valid object name: {s}", .{rev});
        },
        .@"Git.FormatPatch" => {
            _ = try world.subjectRepo(subject);
            for (request.shas) |sha| if (world.commitOf(sha) == null)
                return world.fail("fatal: bad revision '{s}'", .{sha});
        },

        // ---- a patch of the changes written to a file, and one read from a file applied ----
        // The changes it names that the working tree still has; none makes no patch.
        .@"Git.ChangesPatch" => {
            const repo = try world.subjectRepo(subject);
            const some = for (request.paths) |path| {
                if (changed(repo, path)) break true;
            } else for (request.lines) |file| {
                if (changed(repo, file.path)) break true;
            } else false;
            if (!some) return world.fail("the changes included are no change of the last commit", .{});
        },
        // The file the open panel picked is outside the world, which holds no file there: git reads
        // none, and applies nothing.
        .@"Git.ApplyPatch" => {
            _ = try world.subjectRepo(subject);
            return world.fail("error: can't open patch '{s}': No such file or directory", .{request.path});
        },

        // ---- the platform ----
        .@"Folder.Trash" => trash(world, request.path),
        // The person picks a file of the name proposed, in a folder of no repository.
        .@"External.SaveAs" => return .{ .path = try std.fmt.allocPrint(a, "/saved/{s}", .{request.name}) },
        // The person picks a file in a folder of no repository.
        .@"External.PickFile" => return .{ .path = "/picked/changes.patch" },
        // Nothing the world holds changes.
        .@"Clipboard.Copy" => {},
        // The editors and the terminals installed; an editor or a terminal that is not opens
        // nothing (docs/adr/index.md#0207).
        .@"External.Programs" => return world.programs,
        // The diff and merge tools installed; one that is not opens nothing (docs/decisions.md).
        .@"Git.CompareTools" => return world.compare_tools,
        // The tool opens beside the app on a file that changed, and git ends with it.
        .@"Git.DiffTool" => {
            const repo = try world.subjectRepo(subject);
            try toolInstalled(world, world.compare_tools.diffTools, request.tool);
            const path = request.of.path();
            switch (request.of) {
                .working => if (!changed(repo, path)) return world.fail("{s} has no change to compare", .{path}),
                .commit => |commits| if (commits.shas.len == 0) return world.fail("no commit is named", .{}),
            }
        },
        // The person merges the file in the tool and saves it with the head side's text, and git
        // adds it, as Use the head side does; of a file a side deleted, no tool opens.
        .@"Git.MergeTool" => {
            const repo = try world.subjectRepo(subject);
            try toolInstalled(world, world.compare_tools.mergeTools, request.tool);
            const i = conflictAt(repo.conflicts.items, request.path) orelse
                return world.fail("{s} is not conflicted", .{request.path});
            const sides = repo.conflicts.items[i];
            if (sides.head == .deleted or sides.incoming == .deleted)
                return world.fail("{s} was deleted on one side, and has nothing to merge", .{request.path});
            return perform(world, a, .@"Git.ResolveFile", .{ .path = request.path, .choice = .head }, subject);
        },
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
    // A command that talks to a remote ended, and asked nothing; a revert or a cherry-pick went
    // through.
    if (comptime M.ResultOf(effect) == t.RemoteEnd or M.ResultOf(effect) == t.PickEnd) return .{};
}

/// Fails as the executor of the tools does where `id` is no tool of `installed`.
/// A tool the person added runs its command, which the world's git runs as it is
/// (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
fn toolInstalled(world: *World, installed: []const t.Program, tool: t.CompareTool) Error!void {
    const id = switch (tool) {
        .custom => return,
        .known => |id| id,
    };
    for (installed) |program| if (eql(program.id, id)) return;
    return world.fail("{s} was not found: its program is not installed", .{id});
}

/// The signature of the commit `sha`, as git checks it (src/exec/signing.zig): good of a GPG key
/// gpg has, which names its owner and its long id; of one it lacks, the key is missing; of an SSH
/// key, unchecked, as git has no allowed signers file.
fn signatureOf(world: *World, sha: []const u8) ?t.Signature {
    const key = (world.commitOf(sha) orelse return null).signed orelse return null;
    if (key.format == .ssh) return .{ .sha = sha, .format = .ssh, .check = .unchecked };
    for (world_file.installed_keys) |found| if (eql(found.key.id, key.id)) return .{
        .sha = sha,
        .format = .openpgp,
        .check = .good,
        .signer = found.name,
        .key = found.detail,
    };
    return .{ .sha = sha, .format = .openpgp, .check = .missingKey, .key = key.id };
}

/// Fails where a commit or a tag is to be signed with `key`, which is not there, as gpg and
/// ssh-keygen refuse to sign with it.
fn signable(world: *World, signed: ?t.SigningKeyId) Failed!void {
    const key = signed orelse return;
    for (world_file.installed_keys) |found| if (eql(found.key.id, key.id)) return;
    return world.fail("error: gpg failed to sign the data", .{});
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
/// commits without a file names the files they changed, by path, and the signature of one commit.
pub fn diffOf(world: *World, a: Allocator, repo: *Repo, request: t.DiffRequest) Error!t.LoadedDiff {
    const of = request.of();
    const path = of.path() orelse switch (of) {
        .commits => |picked| return .{
            .files = try world.filesBetween(a, picked.shas),
            .signature = if (picked.shas.len == 1) signatureOf(world, picked.shas[0]) else null,
        },
        else => unreachable,
    };
    const old: ?[]const u8, const new: ?[]const u8 = switch (of) {
        .commits => unreachable,
        .working => sides: {
            // A file with no change that neither the last commit nor the index has is read from
            // the folder, where it is not.
            if (!changed(repo, path) and !world.inHead(repo, path) and !world.inIndex(repo, path))
                return world.fail("error: Could not access '{s}'", .{path});
            if (!changed(repo, path)) return .{ .path = path };
            const head = try world.headText(a, repo, path);
            const working = try world.workingText(a, repo, path);
            // A conflicted file is diffed as the working tree has it where the last commit has it
            // too, its markers among its lines, and as a new file where HEAD deleted it; else git
            // names it unmerged, with no lines.
            if (conflictAt(repo.conflicts.items, path)) |i| {
                const c = repo.conflicts.items[i];
                if (working == null or c.incoming == .deleted or (head == null and c.head != .deleted))
                    return .{ .path = path };
            }
            break :sides .{ head, working };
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

/// Deletes the branch `branch`, which is not checked out, as the executors do: the branches stacked
/// on it are stacked on its parent, or on none, each with the commit it and the branch deleted last
/// shared as its base; its own entry goes (ADR 0299), and so does its section of git's config and
/// the base git-flow kept of it (ADR 0300).
fn deleteBranch(world: *World, a: Allocator, repo: *Repo, branch: []const u8) Error!void {
    const deleted_tip = refIn(repo.git.branches.items, branch).?;
    const grandparent: ?[]const u8 = if (repo_file.stackedOf(repo.git, branch)) |s| s.parent else null;
    var children: std.ArrayList([]const u8) = .empty;
    for (repo.git.parents.items) |s| if (eql(s.parent, branch)) try children.append(a, s.branch);
    for (children.items) |child| {
        const stacked = repo_file.stackedOf(repo.git, child).?;
        const child_tip = refIn(repo.git.branches.items, child) orelse stacked.base;
        const shared = try world.mergeBase(a, deleted_tip, child_tip);
        const base = if (shared) |c| c.sha else stacked.base;
        try repo_file.keepParent(world, repo.git, child, grandparent, base);
    }
    try repo_file.keepParent(world, repo.git, branch, null, "");
    dropRef(&repo.git.branches, branch);
    dropUpstream(repo.git, branch);
    var i: usize = 0;
    while (i < repo.git.flow_bases.items.len) {
        if (eql(repo.git.flow_bases.items[i].branch, branch)) _ = repo.git.flow_bases.orderedRemove(i) else i += 1;
    }
}

/// The switch of `request`, as the executor runs it: where git refuses to carry a change of the
/// working tree, which the switch would overwrite, the changes are stashed for the branch switched
/// to, the switch runs again, and the stash is restored there, as GitHub Desktop's
/// `checkoutAndBringChanges` does; a switch that fails again restores it on the branch left, and
/// fails as it did. One refused for another reason, or without a commit to stash on, fails as git
/// does. git refuses a switch while anything waits, and the executor stashes then too.
fn switchBringing(world: *World, a: Allocator, repo: *Repo, request: t.SwitchRequest) Error!void {
    // Named before the switch, which makes a branch only a remote has, where git makes none that
    // fails.
    const named = switchTarget(repo, request);
    switchOnce(world, a, repo, request) catch |refused| {
        if (refused != error.Failed) return refused;
        const target = named orelse return refused;
        if (tipOf(repo) == null or !try overwritesChange(world, a, repo, target)) return refused;
        // git stashes no conflicted file; the stash ends a merge, a cherry-pick or a revert that
        // waits, as a hard reset does, and a rebase or a `git am` waits on and refuses the switch
        // again.
        if (repo.conflicts.items.len != 0) return refused;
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
            try popStash(world, a, repo, place, true);
            world.cause = cause;
            world.failed_with = failed_with;
            world.refused = refused_before;
            return again;
        };
        return popStash(world, a, repo, place, true);
    };
}

/// `git switch` to the branch of `request`, made from a remote's where it names one.
fn switchOnce(world: *World, a: Allocator, repo: *Repo, request: t.SwitchRequest) Error!void {
    try world.atRest(repo);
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

/// How a revert or a cherry-pick of `picks` in `repo` that failed with `err` ends, as the executor
/// tells it (`picked` of src/exec/integrate.zig): where git refused it, HEAD is still `before`, and
/// changes are in the way of the commits, it ends with them, and nothing waits of it; else it
/// fails with `err`. A change is in their way where a commit changed its file, or where it is
/// added, as each writes a commit.
fn refusedPicks(
    world: *World,
    a: Allocator,
    repo: *Repo,
    before: ?[]const u8,
    picks: []const *const Commit,
    err: Error,
) Error!t.PickEnd {
    if (err != error.Failed or world.failed_with != .@"Git.Failed") return err;
    const after = tipOf(repo);
    const moved = if (before) |b| after == null or !eql(b, after.?) else after != null;
    if (moved or repo.conflicts.items.len != 0) return err;
    var written: std.ArrayList([]const u8) = .empty;
    for (picks) |c| try written.appendSlice(a, try pathsOf(a, c.files));
    var in_the_way: std.ArrayList([]const u8) = .empty;
    for (repo.changes.items) |change| {
        const path = change.path;
        if (has(written.items, path) or has(repo.staged.items, path)) try in_the_way.append(a, path);
    }
    if (in_the_way.items.len == 0) return err;
    if (repo.operation == .cherryPick or repo.operation == .revert) endOperation(repo);
    return .{ .inTheWay = in_the_way.items };
}

/// The changes of `repo` in the way of the merge of the commit `theirs`, as the executor tells
/// them (`inTheWayOfMerge` of src/exec/branches.zig): a change of a file that differs between the
/// commit the two have in common and `theirs`, and, for a merge that is no fast-forward, a change
/// in the index. On a branch with no commit, every file of `theirs` is written. None where HEAD
/// has `theirs`. Each file `mergeIn` would refuse to overwrite is among them, so a merge that runs
/// refuses none.
fn inTheWayOfMerge(world: *World, a: Allocator, repo: *Repo, theirs: []const u8) ![]const []const u8 {
    const to = world.commitOf(theirs) orelse return &.{};
    const ours = tipOf(repo);
    if (ours) |tip| if (try world.isAncestor(a, theirs, tip)) return &.{};
    const fast_forward = if (ours) |tip| try world.isAncestor(a, tip, theirs) else true;
    const from: []const Entry = if (ours) |tip|
        if (fast_forward) world.commitOf(tip).?.tree else if (try world.mergeBase(a, tip, theirs)) |b| b.tree else &.{}
    else
        world.headTree(repo);
    const written = try pathsOf(a, try diffTrees(a, from, to.tree));
    var in_the_way: std.ArrayList([]const u8) = .empty;
    for (repo.changes.items) |change| {
        const path = change.path;
        if (has(written, path) or (!fast_forward and has(repo.staged.items, path))) try in_the_way.append(a, path);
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

/// The remotes of `git`, in the order of their names, as `git remote` lists them.
fn linksByName(a: Allocator, git: *repo_file.GitDir) ![]*Link {
    const links = try a.alloc(*Link, git.remotes.items.len);
    for (links, git.remotes.items) |*place, *link| place.* = link;
    std.mem.sort(*Link, links, {}, struct {
        fn before(_: void, l: *Link, r: *Link) bool {
            return std.mem.lessThan(u8, l.name, r.name);
        }
    }.before);
    return links;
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

/// The branches of `pinned.repository` pinned are `pinned.branches`, as the store saves them.
fn savePinnedBranches(world: *World, pinned: t.RepositoryBranches) !void {
    for (world.pinned_branches.items, 0..) |held, i| if (eql(held.repository, pinned.repository)) {
        _ = world.pinned_branches.orderedRemove(i);
        break;
    };
    if (pinned.branches.len == 0) return;
    const branches = try world.w().alloc([]const u8, pinned.branches.len);
    for (branches, pinned.branches) |*kept, branch| kept.* = try world.keep(branch);
    const repository = try world.keep(pinned.repository);
    try world.pinned_branches.append(world.w(), .{ .repository = repository, .branches = branches });
}

/// Whether the saved state keeps `branch` of `repository` pinned.
pub fn isPinned(world: *const World, repository: []const u8, branch: []const u8) bool {
    for (world.pinned_branches.items) |held| if (eql(held.repository, repository)) return has(held.branches, branch);
    return false;
}

/// Of the branches `pinned`, those `branches`, the local branches of a status, lacks, as the
/// executor names them.
pub fn gonePinned(a: Allocator, branches: []const []const u8, pinned: []const []const u8) ![]const []const u8 {
    var gone: std.ArrayList([]const u8) = .empty;
    for (pinned) |branch| if (!has(branches, branch)) try gone.append(a, branch);
    return gone.items;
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
    repo.stages.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    repo.staged.clearRetainingCapacity();
    repo.back.clearRetainingCapacity();
    repo.partly.clearRetainingCapacity();
    repo.stopped_at = null;
    // git's reset removes the `MERGE_HEAD`, `CHERRY_PICK_HEAD` and `REVERT_HEAD` it keeps beside a
    // `git am`.
    repo.after_am = null;
    const keeps = if (repo.operation) |operation| switch (operation) {
        .rebase, .am => true,
        .cherryPick, .revert => repo.todo.items.len != 0,
        .merge, .conflictsLeft => false,
    } else false;
    if (!keeps) endOperation(repo);
}

/// The conflicted file `conflicts[i]` of `repo` leaves the conflict as the working tree has it,
/// added to the index (`git add`) or with its entry set to the last commit's (`git reset --`):
/// either way it is no longer conflicted, and git keeps its conflict as resolved. The working
/// tree holds what the conflict left there: the head side where the incoming side deleted the
/// file, which is the last commit's; no file where both deleted it; else the markers, or the
/// incoming side where the head side deleted it, which the last commit has not
/// (docs/adr/index.md#0173,
/// `test/resolve_undo_test.zig`).
/// The file at `path` of `repo` merged again from the stages git keeps of it, as
/// `git checkout -m` writes it, its markers naming the sides "ours" and "theirs"; null where git
/// keeps no stages of it, or a side has no file.
pub fn remerged(world: *World, a: Allocator, repo: *const Repo, path: []const u8) !?[]const u8 {
    const stages = stagesOf(repo, path) orelse return null;
    const ours = stages.ours orelse return null;
    const theirs = stages.theirs orelse return null;
    if (specialOf(path) == .binary) return ours;
    _ = world;
    return (try text_file.merge(a, stages.base orelse "", ours, theirs, .{ .ours = "ours", .theirs = "theirs" })).text;
}

pub fn resolveAsIs(world: *World, repo: *Repo, i: usize, added: bool) !void {
    const taken = repo.conflicts.orderedRemove(i);
    const path = taken.path;
    try repo.resolved.append(world.w(), taken);
    // The status names a conflicted file as modified; resolved, it is a change of the kind the
    // working tree and the last commit make of it, or none.
    const both_deleted = taken.head == .deleted and taken.incoming == .deleted;
    const now = if (both_deleted) null else try world.workingText(world.w(), repo, path);
    try takeFile(world, repo, path, now, added);
}

/// The merge, rebase, cherry-pick, revert or `git am` of `repo` is over.
/// It is given up as git's `--abort` does: the files it changed, conflicted or resolved, are as
/// the last commit has them, and so are those the index held whole; the changes that were never
/// added stay.
pub fn over(repo: *Repo) void {
    endOperation(repo);
    for ([_][]const t.Conflict{ repo.conflicts.items, repo.resolved.items }) |files| {
        for (files) |c| unchange(repo, c.path);
    }
    for (repo.applied.items) |path| unchange(repo, path);
    while (repo.staged.items.len != 0) unchange(repo, repo.staged.items[0]);
    repo.resolved.clearRetainingCapacity();
    repo.conflicts.clearRetainingCapacity();
    repo.stages.clearRetainingCapacity();
    repo.applied.clearRetainingCapacity();
    repo.partly.clearRetainingCapacity();
}

/// What waits in `repo` is given up, as its `--abort` does: `over` it, and HEAD goes back to the
/// commit it named as the operation began, the branch a rebase rebases checked out again, and
/// the files git tracks as that commit has them after a rebase, whose abort resets them hard.
pub fn abandon(world: *World, repo: *Repo) !void {
    const operation = repo.operation;
    const orig = repo.orig_head;
    const branch = repo.head_name;
    try world.materialize(repo);
    over(repo);
    if (operation == .rebase) {
        var i: usize = 0;
        while (i < repo.changes.items.len) {
            const change = repo.changes.items[i];
            if (change.kind != .new or world.inIndex(repo, change.path)) unchange(repo, change.path) else i += 1;
        }
        if (branch) |name| {
            repo.branch = name;
            repo.detached_at = "";
            return;
        }
    }
    if (operation == .merge) return;
    if (orig) |commit| if (!eql(commit, tipOf(repo) orelse "")) try world.setTip(repo, commit);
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
    repo.stages.clearRetainingCapacity();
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

/// The changes of `repo` of the files at `paths`, in their order; a path of no change is none.
fn changesOf(world: *World, repo: *const Repo, paths: []const []const u8) ![]const t.ChangedFile {
    var some: std.ArrayList(t.ChangedFile) = .empty;
    for (paths) |path| if (changeOf(repo, path)) |change| try some.append(world.w(), change);
    return some.items;
}
