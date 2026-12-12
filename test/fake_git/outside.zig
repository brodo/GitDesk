//! What changes the fake git's repositories from outside the app: a terminal `git`, the settings
//! of another window, someone who pushes to a remote, and the time
//! (docs/adr/index.md#0159). A change comes
//! between two steps, and now and then while an effect is in flight.

const std = @import("std");
const Allocator = std.mem.Allocator;
const gitdesk_app = @import("gitdesk_app");
const M = gitdesk_app.M;
const t = gitdesk_app.t;
const eql = gitdesk_app.eql;
const world_file = @import("world.zig");
const World = world_file.World;
const S = world_file.S;
const repo_file = @import("repository.zig");
const Repo = repo_file.Repo;
const Remote = repo_file.Remote;
const author = repo_file.author;
const other_author = repo_file.other_author;
const files = repo_file.files;
const odd_files = repo_file.odd_files;
const outside_branch = repo_file.outside_branch;
const detached = repo_file.detached;
const demo_url = repo_file.demo_url;
const conflicted = repo_file.conflicted;
const mainOf = repo_file.mainOf;
const changed = repo_file.changed;
const unchange = repo_file.unchange;
const tipOf = repo_file.tipOf;
const refIn = repo_file.refIn;
const refName = repo_file.refName;
const setRef = repo_file.setRef;
const dropRef = repo_file.dropRef;
const tagOf = repo_file.tagOf;
const linkNamed = repo_file.linkNamed;
const upstreamIn = repo_file.upstreamIn;
const dropUpstream = repo_file.dropUpstream;
const trackingOf = repo_file.trackingOf;
const edited = repo_file.edited;
const commands_file = @import("commands.zig");
const giveUp = commands_file.giveUp;
const stopToEdit = commands_file.stopToEdit;
const resolveAsIs = commands_file.resolveAsIs;
const Patch = repo_file.Patch;
const mailbox_patch = repo_file.mailbox_patch;
const causes_file = @import("causes.zig");
const causes = causes_file.causes;

/// Someone pushed a commit to the branch of `remote` that the upstream names: by Grace, of a
/// file drawn from `r`.
pub fn pushedElsewhere(world: *World, remote: UpstreamRemote, summary: []const u8, r: std.Random) !void {
    const tip = refIn(remote.remote.branches.items, remote.branch) orelse return;
    const path = files[r.uintLessThan(usize, files.len)];
    const base = world.commitOf(tip).?;
    const tree = try edited(world.w(), base.tree, &.{.{ .path = path, .blob = world.blob() }});
    const made = try world.makeCommit(.{
        .parents = &.{base.sha},
        .tree = tree,
        .summary = summary,
        .author = world.at(other_author),
    });
    try setRef(world.w(), &remote.remote.branches, remote.branch, made.sha);
}

/// Someone pushed a commit by force to the branch `branch` of `remote`, in place of its newest:
/// on that one's parents, by Grace.
pub fn forcedElsewhere(world: *World, remote: *Remote, branch: []const u8) !void {
    const tip = world.commitOf(refIn(remote.branches.items, branch) orelse return).?;
    const tree = try edited(world.w(), tip.tree, &.{.{ .path = "README.md", .blob = world.blob() }});
    const made = try world.makeCommit(.{
        .parents = tip.parents,
        .tree = tree,
        .summary = "Rewritten elsewhere",
        .author = world.at(other_author),
    });
    try setRef(world.w(), &remote.branches, refName(remote.branches.items, branch).?, made.sha);
}

/// The remote changes by itself: a branch of it is pushed by force, deleted, or made, by the
/// generator `r`. Its HEAD stays.
pub fn remoteChanges(world: *World, remote: *Remote, r: std.Random) !void {
    const branches = remote.branches.items;
    switch (r.uintLessThan(u8, 3)) {
        0 => if (branches.len != 0) {
            try world.forcedElsewhere(remote, branches[r.uintLessThan(usize, branches.len)].name);
        },
        1 => if (branches.len != 0) {
            const gone_branch = branches[r.uintLessThan(usize, branches.len)].name;
            if (!eql(gone_branch, remote.head)) dropRef(&remote.branches, gone_branch);
        },
        else => if (refIn(branches, remote.head)) |tip| {
            world.made_outside += 1;
            const name = try world.w().print("elsewhere-{d}", .{world.made_outside});
            try setRef(world.w(), &remote.branches, name, tip);
        },
    }
}

/// Someone pushed the branch `branch` of the remote at `url` by force, as `forcedElsewhere`.
pub fn forcePushedElsewhere(world: *World, url: []const u8, branch: []const u8) !void {
    try world.forcedElsewhere(world.remoteAt(url).?, branch);
}

/// A remote and one of its branches.
pub const UpstreamRemote = struct { remote: *Remote, branch: []const u8 };

/// The remote of the upstream of the current branch of `repo`, and its branch there.
pub fn upstreamRemote(world: *World, repo: *Repo) ?UpstreamRemote {
    const up = upstreamIn(repo.git, repo.branch) orelse return null;
    const link = linkNamed(repo.git, up.remote) orelse return null;
    return .{ .remote = world.remoteAt(link.url) orelse return null, .branch = up.merge };
}

/// `repo` stops at a conflict of a merge, rebase, cherry-pick, revert or `git am`, or one a
/// stash pop left, which keeps the stash; a rebase stops at an `edit` step, with no conflict; or
/// a `git am` or a rebase that applies patches stops at a patch that doesn't apply, with nothing
/// changed
/// (docs/adr/index.md#0177,
/// docs/adr/index.md#0181).
pub fn stopSomewhere(world: *World, repo: *Repo, r: std.Random) !void {
    const operations = [_]t.Operation{ .merge, .rebase, .cherryPick, .revert, .am, .conflictsLeft };
    // The first draw past the operations stops a rebase to edit, the second a `git am` at a patch
    // that doesn't apply, and the third a rebase that applies patches at a commit it didn't apply,
    // each before one that is applied, one that doesn't apply either, or none.
    const drawn = r.uintLessThan(usize, operations.len + 3);
    if (drawn == operations.len) return stopToEdit(world, repo, r.uintLessThan(u32, 2));
    if (drawn == operations.len + 1) {
        // git applies no patch to an index that holds a change.
        if (!repo_file.indexIsHead(repo)) return;
        const left: []const Patch = switch (r.uintLessThan(u8, 3)) {
            0 => &.{.{ .subject = "Add the patched file", .does = .adds, .path = "patched.txt" }},
            1 => &.{.{ .subject = "Change the README by mail", .does = .notApplied, .path = "README.md" }},
            else => &.{},
        };
        return world.stopNotApplied(repo, .am, "Change app.js by mail", left);
    }
    if (drawn == operations.len + 2) {
        // A rebase starts with no change added, and applies no patch to an index that holds one.
        if (!repo_file.indexIsHead(repo)) return;
        const left: []const Patch = switch (r.uintLessThan(u8, 3)) {
            0 => &.{.{ .subject = "Add the rebased file", .does = .adds, .path = "rebased.txt" }},
            1 => &.{.{ .subject = "Change the README with a space", .does = .notApplied, .path = "README.md" }},
            else => &.{},
        };
        return world.stopNotApplied(repo, .rebase, "Make app.js executable", left);
    }
    const operation = operations[drawn];
    const pending: u32 = switch (operation) {
        .rebase, .cherryPick, .am => r.uintLessThan(u32, 2),
        else => 0,
    };
    stopIn(world, world.w(), repo, operation, pending) catch |e| switch (e) {
        // git refused, as over a change in its way, or stopped at the conflict.
        error.Failed, error.Rejected => {},
        else => |other| return other,
    };
}

/// `text` with each conflict between git's markers edited out, its own side kept, as someone does
/// in an editor.
fn oursOf(a: Allocator, text: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var in: enum { outside, ours, theirs } = .outside;
    var lines = std.mem.splitScalar(u8, text, '\n');
    var first = true;
    while (lines.next()) |line| {
        const begins = std.mem.startsWith(u8, line, "<<<<<<<");
        const between = std.mem.eql(u8, line, "=======");
        const ends = std.mem.startsWith(u8, line, ">>>>>>>");
        switch (in) {
            .outside => if (begins) {
                in = .ours;
                continue;
            },
            .ours => if (between) {
                in = .theirs;
                continue;
            },
            .theirs => {
                if (ends) in = .outside;
                continue;
            },
        }
        if (!first) try out.append(a, '\n');
        first = false;
        try out.appendSlice(a, line);
    }
    return out.items;
}

/// An edit of `conflicted` to `base` with its lines changed as `tag` says (`conflictingText`).
fn editOf(world: *World, base: []const u8, tag: []const u8) !repo_file.Edit {
    return .{ .path = conflicted, .blob = try world.text(try world.conflictingText(base, tag)) };
}

/// A file of `patched` at `path`.
fn addOf(world: *World, path: []const u8) !repo_file.Edit {
    return .{ .path = path, .blob = try world.text(repo_file.patched) };
}

/// `repo` stops at a conflict of `operation` run in a terminal, with `pending` more commits or
/// patches to apply after it: the terminal makes commits whose texts conflict in `conflicted`,
/// which the last commit has, and runs the command, which stops as git does. Its change is given
/// up first, as a command in its way would refuse. A merge merges a branch made for it, a rebase
/// rebases onto one, a cherry-pick picks a commit and a revert takes back one the branch changed
/// since; a `git am` applies a patch with `--3way`; a stash pop, which keeps the stash, pops a
/// stash over a change of the index.
fn stopIn(world: *World, a: Allocator, repo: *Repo, operation: t.Operation, pending: u32) !void {
    const tip = tipOf(repo) orelse return;
    const was = try world.headText(a, repo, conflicted) orelse return;
    if (repo.operation != null or repo.conflicts.items.len != 0) return;
    try world.materialize(repo);
    unchange(repo, conflicted);
    const who = world.at(other_author);
    const in: M.Subject = .{ .repository = repo.path };
    world.made_outside += 1;
    const name = try world.w().print("elsewhere-{d}", .{world.made_outside});
    const added = try world.w().print("elsewhere-{d}.txt", .{world.made_outside});
    switch (operation) {
        .merge, .rebase, .cherryPick => {
            const theirs = try diverge(world, repo, tip, was, if (operation != .cherryPick) name else null);
            switch (operation) {
                .merge => try world.run(a, .@"Git.Merge", .{ .branch = name, .strategy = .merge }, in),
                .rebase => {
                    if (pending != 0)
                        _ = try world.commitEdits(repo, "Add a file here", &.{try addOf(world, added)}, who);
                    try world.rebaseOntoCommit(a, repo, .@"Git.Rebase", theirs.sha, name);
                },
                else => {
                    var shas: std.ArrayList([]const u8) = .empty;
                    try shas.append(a, theirs.sha);
                    if (pending != 0) try shas.append(a, (try world.makeCommit(.{
                        .parents = &.{theirs.sha},
                        .tree = try edited(a, theirs.tree, &.{try addOf(world, added)}),
                        .summary = "Add a file elsewhere",
                        .author = who,
                    })).sha);
                    if (eql(repo.branch, detached)) return;
                    _ = try world.run(a, .@"Git.CherryPick", .{ .shas = shas.items, .branch = repo.branch }, in);
                },
            }
        },
        .revert => {
            const first = try world.commitEdits(repo, "Change app.js", &.{try editOf(world, was, "first")}, who);
            const first_text = (try world.headText(a, repo, conflicted)).?;
            _ = try world.commitEdits(repo, "Change app.js again", &.{try editOf(world, first_text, "again")}, who);
            _ = try world.run(a, .@"Git.Revert", .{ .sha = first.sha }, in);
        },
        .am => {
            _ = try world.commitEdits(repo, "Change app.js here", &.{try editOf(world, was, "ours")}, who);
            // The patch it stops at changes the lines the commit changed, and one more after it
            // the same lines again, as the commit has them.
            const next: []const Patch = &.{.{ .subject = mailbox_patch, .does = .conflicts }};
            const left: []const Patch = if (pending != 0) next else &.{};
            try world.stopNotApplied(repo, .am, "Change absent.txt by mail", left);
            repo.pending += 1;
            try repo.patches.insert(world.w(), 0, .{
                .subject = "Change app.js by mail",
                .does = .conflicts,
                .path = conflicted,
                .before = was,
                .after = try world.conflictingText(was, "mail"),
            });
            try world.run(a, .@"Git.Skip", {}, in);
        },
        .conflictsLeft => {
            // A stash of a change of the file, and the index holding another one.
            const branch: ?[]const u8 = if (eql(repo.branch, detached)) null else repo.branch;
            try world.writeText(repo, conflicted, try world.conflictingText(was, "stashed"));
            try world.putAway(repo, &.{.{ .path = conflicted, .kind = .modified }}, branch);
            unchange(repo, conflicted);
            try world.writeText(repo, conflicted, try world.conflictingText(was, "staged"));
            try repo.staged.append(world.w(), conflicted);
            try commands_file.popStash(world, a, repo, repo.git.stashes.items.len - 1, false);
        },
    }
}

/// Someone elsewhere commits a change of the lines of `conflicted` on `tip`, the last commit of
/// `repo`, whose text there is `was`, and a branch `name` names it where there is a name; a
/// terminal here commits another change of them on the branch checked out. The two commits
/// conflict, and the one made elsewhere is returned. The working tree holds no change of the file.
fn diverge(world: *World, repo: *Repo, tip: []const u8, was: []const u8, name: ?[]const u8) !*repo_file.Commit {
    const who = world.at(other_author);
    const theirs = try world.makeCommit(.{
        .parents = &.{tip},
        .tree = try edited(world.w(), world.headTree(repo), &.{try editOf(world, was, "theirs")}),
        .summary = "Change app.js elsewhere",
        .author = who,
    });
    if (name) |branch| try setRef(world.w(), &repo.git.branches, branch, theirs.sha);
    _ = try world.commitEdits(repo, "Change app.js here", &.{try editOf(world, was, "ours")}, who);
    return theirs;
}

/// Changes the world the way a terminal `git` or the settings of another
/// window would, and returns what the file watcher reports.
pub fn disturb(world: *World, a: Allocator, random: std.Random) !S.Disturbed {
    world.changes += 1;
    const repo = world.shownRepo() orelse return world.gitUpdated();
    try world.changeOutside(a, repo, random);
    return watched(world, a, repo);
}

/// The changes from outside a script names by what they are (`S.Step.change`), each made from
/// the state and nothing at random (`disturbAs`).
pub const Change = enum {
    /// The folder of the first repository GitDesk knows that no window shows or opens is gone,
    /// as one deleted in the Finder: every command in it fails as `Repository.Missing`.
    repository_gone,
    /// Every folder that was gone, or held no repository, is there again with its repository.
    folders_back,
    /// Someone pushes a commit to the upstream of the branch checked out in the working tree
    /// shown, and a fetch in a terminal sees it: the branch is behind its upstream.
    upstream_moved,
    /// The first branch of the working tree shown that is not checked out, in the order the
    /// repository holds them, is deleted with its upstream, as `git branch -D` in a terminal does.
    other_branch_deleted,
    /// HEAD of the working tree shown moves to `orphan`, a branch without a commit, as
    /// `git checkout --orphan orphan` in a terminal leaves it: the index and the working tree stay
    /// as they were.
    orphan_branch,
    /// The branch checked out in the working tree shown and a new branch `diverged`, both from its
    /// last commit, each get a commit that changes the lines of `app.js` its own way, as two people
    /// did: a merge, a rebase or a pick of one onto the other stops at their conflict. A change of
    /// `app.js` in the working tree is given up first, while nothing waits.
    diverged,
};

/// The branch `Change.diverged` makes.
pub const diverged_branch = "diverged";

/// The branch without a commit `Change.orphan_branch` checks out.
const orphan = "orphan";

/// Makes the change `change`, and returns what the file watcher reports: nothing where it can't
/// be made now.
pub fn disturbAs(world: *World, a: Allocator, change: Change) !S.Disturbed {
    const shown = world.shownRepo();
    switch (change) {
        .repository_gone => {
            const gone_repo = for (world.known.items) |path| {
                if (world.opening(path) or shownInWindow(world, path)) continue;
                const repo = world.find(path) orelse continue;
                if (repo.away == null) break repo;
            } else return .unchanged;
            gone_repo.away = .gone;
            world.changes += 1;
            return .changed;
        },
        .folders_back => {
            var back = false;
            for (world.repos.items) |repo| if (repo.away != null) {
                repo.away = null;
                back = true;
            };
            if (!back) return .unchanged;
            world.changes += 1;
            return if (shown) |repo| watched(world, a, repo) else .changed;
        },
        .upstream_moved => {
            const repo = shown orelse return .unchanged;
            const link = world.remoteOf(repo.git, repo.branch) orelse return .unchanged;
            const remote = world.upstreamRemote(repo) orelse return .unchanged;
            // The file the commit changes is the one a generator of seed 0 draws, each time.
            var prng: std.Random.DefaultPrng = .init(0);
            try world.pushedElsewhere(remote, "Commit from elsewhere", prng.random());
            try world.fetchNow(repo, link);
            world.changes += 1;
            return watched(world, a, repo);
        },
        .other_branch_deleted => {
            const repo = shown orelse return .unchanged;
            const branch = for (repo.git.branches.items) |ref| {
                if (!eql(ref.name, repo.branch)) break ref.name;
            } else return .unchanged;
            dropRef(&repo.git.branches, branch);
            dropUpstream(repo.git, branch);
            // git drops its section, its parent with it; those stacked on it keep its name.
            try repo_file.keepParent(world, repo.git, branch, null, "");
            world.changes += 1;
            return watched(world, a, repo);
        },
        .orphan_branch => {
            const repo = shown orelse return .unchanged;
            if (eql(repo.branch, orphan) or refIn(repo.git.branches.items, orphan) != null) return .unchanged;
            // Whatever moves HEAD, the working tree keeps what it holds.
            try world.materialize(repo);
            repo.branch = orphan;
            repo.detached_at = "";
            world.changes += 1;
            return watched(world, a, repo);
        },
        .diverged => {
            const repo = shown orelse return .unchanged;
            if (repo.operation != null or repo.conflicts.items.len != 0) return .unchanged;
            if (eql(repo.branch, detached) or refIn(repo.git.branches.items, diverged_branch) != null)
                return .unchanged;
            const tip = tipOf(repo) orelse return .unchanged;
            const was = try world.headText(a, repo, conflicted) orelse return .unchanged;
            try world.materialize(repo);
            unchange(repo, conflicted);
            _ = try diverge(world, repo, tip, was, diverged_branch);
            world.changes += 1;
            return watched(world, a, repo);
        },
    }
}

/// Whether a window of the app shows the repository at `path`.
fn shownInWindow(world: *World, path: []const u8) bool {
    for (world.core.windows.values()) |open| if (open.current.get()) |current| {
        if (eql(current, path)) return true;
    };
    return false;
}

/// `repo` changed from outside: the world settles it, and the file watcher reports its status.
fn watched(world: *World, a: Allocator, repo: *Repo) !S.Disturbed {
    repo.changed_outside = true;
    try world.settle(repo);
    world.sharersChanged(repo, true);
    // The status names the tags that wait for a push which the repository lacks, as a read asked of
    // them does (ADR 0253).
    var read = try world.status(a, repo);
    // It reads as many commits as the window holds loaded, as a read the core asks for does.
    const commits = world.app.commitsToRead(repo.path);
    const order = world.app.shared.history_options.order;
    if (commits > t.page_size or order != .date) read.commits = try world.headCommits(a, repo, commits, order);
    read.order = order;
    var gone: std.ArrayList([]const u8) = .empty;
    const waiting = world.app.shared.tagsWaiting(repo_file.mainOf(repo).path);
    for (waiting) |tag| if (refIn(repo.git.tags.items, tag) == null) try gone.append(a, tag);
    read.goneTags = gone.items;
    // And of the branches pinned, those it lacks (ADR 0293).
    const pinned = world.app.shared.pinnedOf(repo_file.mainOf(repo).path);
    read.gonePinned = try commands_file.gonePinned(a, read.branches, pinned);
    return .{ .notified = .{ .status = read } };
}

/// With no working tree shown, as after a start that failed, a git that is not there or too old is
/// installed or updated, and a start tried again finds it
/// (docs/adr/index.md#0162). No watcher
/// runs, so the core is told nothing. Nothing changes while git is fine.
pub fn gitUpdated(world: *World) S.Disturbed {
    if (world.git_trouble == null) return .unchanged;
    world.git_trouble = null;
    return .changed;
}

/// While an effect that changes things is in flight, between its stages, something outside
/// changes the repository now and then, as `disturb` does: one time in sixteen, by the seed,
/// the stage `stage` and how far the session went. The file watcher reports it.
pub fn midway(world: *World, a: Allocator, repo: *Repo, effect: M.Effect, stage: u8) !void {
    if (!world.in_flight) return;
    var hasher: std.hash.Wyhash = .init(world.seed);
    hasher.update(@tagName(effect));
    hasher.update(&.{stage});
    hasher.update(std.mem.asBytes(&world.version));
    hasher.update(std.mem.asBytes(&world.next_sha));
    const drawn = hasher.final();
    if (drawn % 16 != 0) return;
    var prng: std.Random.DefaultPrng = .init(drawn);
    try world.changeOutside(a, repo, prng.random());
    repo.changed_outside = true;
    world.sharersChanged(repo, true);
}

/// A change of `repo` from outside the app, drawn from `random`.
pub fn changeOutside(world: *World, a: Allocator, repo: *Repo, random: std.Random) !void {
    const w_ = world.w();
    // Whatever moves HEAD, the working tree keeps what it holds.
    try world.materialize(repo);
    const resting = repo.operation == null and repo.conflicts.items.len == 0;
    // The last draw stands for the rarer changes, each as often as the others share.
    const drawn = random.uintLessThan(u8, 18);
    switch (if (drawn == 17) 17 + random.uintLessThan(u8, 7) else drawn) {
        // A file is edited, now and then in its white space alone, or an edit taken back.
        0, 1 => if (resting) {
            const path = if (random.uintLessThan(u8, 16) == 0)
                odd_files[random.uintLessThan(usize, odd_files.len)]
            else
                files[random.uintLessThan(usize, files.len)];
            if (drawn == 1 and random.uintLessThan(u8, 3) == 0) {
                try world.writeSpaces(repo, path);
            } else try world.writeFile(repo, path);
        },
        // While a file is conflicted, one is resolved as `git add` of it does, which takes the lock
        // of the index in a folder that is there; or the markers of one that has them are edited
        // out in an editor, or written back, as `git checkout -m` does.
        2 => if (resting and repo.changes.items.len != 0) {
            const taken_back = repo.changes.items[random.uintLessThan(usize, repo.changes.items.len)];
            unchange(repo, taken_back.path);
        } else if (repo.conflicts.items.len != 0) {
            const at_ = random.uintLessThan(usize, repo.conflicts.items.len);
            const c = repo.conflicts.items[at_];
            const marked = try world.markedOf(a, repo, c);
            if (marked != null and random.boolean()) {
                const now = (try world.workingText(a, repo, c.path)).?;
                const text = if (marked == 0)
                    try commands_file.remerged(world, a, repo, c.path) orelse now
                else
                    try oursOf(a, now);
                try world.setWorking(repo, c.path, text);
            } else if (!repo.locked and repo.away == null) {
                try resolveAsIs(world, repo, at_, true);
            }
        },
        // Someone pushes to the remote's branch of the current one, and a fetch in a terminal
        // sees it.
        3 => if (world.remoteOf(repo.git, repo.branch)) |link| {
            if (world.upstreamRemote(repo)) |remote|
                try world.pushedElsewhere(remote, "Commit from elsewhere", random);
            if (random.boolean()) try world.fetchNow(repo, link);
        },
        // The last commit is written again, though the remote has it.
        4 => if (resting) if (world.headCommit(repo)) |head| {
            const pushed = try world.reach(a, try world.trackingTips(a, repo.git));
            if (pushed.has(head)) {
                const made = try world.makeCommit(.{
                    .parents = head.parents,
                    .tree = head.tree,
                    .summary = head.summary,
                    .description = head.description,
                    .author = head.author,
                });
                try world.setTip(repo, made.sha);
            }
        },
        // A branch is made, and checked out or left.
        5 => if (tipOf(repo)) |tip| if (refIn(repo.git.branches.items, outside_branch) == null) {
            try setRef(w_, &repo.git.branches, outside_branch, tip);
        },
        6 => if (resting and repo.git.branches.items.len != 0) {
            const branches = repo.git.branches.items;
            const branch = branches[random.uintLessThan(usize, branches.len)].name;
            world.switchTo(a, repo, branch) catch |e| switch (e) {
                error.Failed, error.Rejected => {},
                else => |other| return other,
            };
        },
        // The changes are stashed, or the newest stash is dropped. A stash made in a terminal is now
        // and then the user's own, without GitHub Desktop's marker, which GitDesk leaves out; else
        // it names the branch, as GitHub Desktop makes it (ADR 0247).
        7 => if (repo.git.stashes.items.len != 0 and random.boolean()) {
            world.dropStash(repo) catch unreachable;
        } else if (repo.conflicts.items.len == 0 and tipOf(repo) != null) {
            const marked = !eql(repo.branch, detached) and random.boolean();
            try world.stashChanges(repo, if (marked) repo.branch else null);
        },
        // A commit is made, or the newest ones get the tags of a release.
        8 => if (resting) {
            if (changed(repo, "notes.txt")) unchange(repo, "notes.txt");
            _ = try world.commitOn(repo, "Commit from a terminal", &.{"notes.txt"}, world.at(other_author));
        },
        9 => for (try world.walk(a, if (tipOf(repo)) |tip| &.{tip} else &.{}, 0, 8)) |c| {
            if (tagOf(repo.git, c.sha) != null or random.boolean()) continue;
            world.made_outside += 1;
            try setRef(w_, &repo.git.tags, try w_.print("v2.{d}", .{world.made_outside}), c.sha);
        },
        // A merge, rebase, cherry-pick, revert or `git am` stops at a conflict, a stash pop
        // leaves one, or a rebase stops to edit; or what waits is given up.
        10 => if (repo.operation != null) {
            try world.abandon(repo);
        } else if (repo.conflicts.items.len != 0) {
            giveUp(repo);
        } else try world.stopSomewhere(repo, random),
        // A worktree is added, or the newest removed, unless it is the one the app has open or is
        // opening.
        11 => {
            const main = mainOf(repo);
            const linked = main.worktrees.items;
            if (linked.len < 2) {
                world.made_outside += 1;
                _ = try world.addWorktree(main, try w_.print("/r/wt-{d}", .{world.made_outside + 2}), detached);
            } else if (!eql(linked[linked.len - 1], repo.path) and !world.opening(linked[linked.len - 1])) {
                world.dropWorktree(main, linked[linked.len - 1]);
            }
        },
        // The remote is set, or the branch published.
        12 => if (repo.git.remotes.items.len == 0) {
            _ = try world.remoteOrNew(demo_url);
            _ = try world.linkFor(repo, "origin", demo_url);
        } else if (tipOf(repo) != null and !eql(repo.branch, detached) and
            trackingOf(repo.git, repo.branch) == null)
        {
            const link = world.remoteOf(repo.git, repo.branch).?;
            world.push(a, repo, link, repo.branch, .plain, &.{}) catch |e| switch (e) {
                error.Failed, error.Rejected => {},
                else => |other| return other,
            };
        },
        // The remote of the branch changes by itself, which a fetch sees.
        13 => if (world.remoteOf(repo.git, repo.branch)) |link| if (world.remoteAt(link.url)) |remote| {
            try world.remoteChanges(remote, random);
        },
        // A branch of its own, which the remote doesn't have yet.
        14 => if (repo.conflicts.items.len == 0) if (tipOf(repo)) |tip| {
            world.made_outside += 1;
            const name = try w_.print("topic-{d}", .{world.made_outside});
            try setRef(w_, &repo.git.branches, name, tip);
            repo.branch = name;
        },
        // A branch is deleted, the one checked out too, which leaves HEAD on a branch without
        // a commit.
        17 => if (repo.git.branches.items.len != 0) {
            const branches = repo.git.branches.items;
            const branch = branches[random.uintLessThan(usize, branches.len)].name;
            dropRef(&repo.git.branches, branch);
            dropUpstream(repo.git, branch);
            try repo_file.keepParent(world, repo.git, branch, null, "");
        },
        // A branch is renamed, the one checked out too, which HEAD follows; its upstream stays.
        18 => if (repo.git.branches.items.len != 0) {
            const branches = repo.git.branches.items;
            const ref = &branches[random.uintLessThan(usize, branches.len)];
            world.made_outside += 1;
            const was = ref.name;
            const name = try w_.print("renamed-{d}", .{world.made_outside});
            ref.name = name;
            for (repo.git.upstreams.items) |*up| if (eql(up.branch, was)) {
                up.branch = name;
            };
            // git moves its section, its parent with it; those stacked on it keep its old name.
            if (repo_file.stackedOf(repo.git, was)) |s| s.branch = name;
            const main = mainOf(repo);
            if (eql(main.branch, was)) main.branch = name;
            for (main.worktrees.items) |path| if (world.find(path)) |linked| {
                if (eql(linked.branch, was)) linked.branch = name;
            };
        },
        // HEAD is set to no branch, at the commit it names.
        19 => if (tipOf(repo)) |tip| {
            repo.detached_at = tip;
            repo.branch = detached;
        },
        // The remote is removed, renamed or set to another URL.
        20 => if (repo.git.remotes.items.len != 0) {
            const at_ = random.uintLessThan(usize, repo.git.remotes.items.len);
            const link = &repo.git.remotes.items[at_];
            switch (random.uintLessThan(u8, 3)) {
                0 => _ = repo_file.removeLink(repo.git, link.name),
                1 => {
                    world.made_outside += 1;
                    repo_file.renameLink(repo.git, link, try w_.print("remote-{d}", .{world.made_outside}));
                },
                else => {
                    const url = if (eql(link.url, demo_url)) "https://example.com/ada/moved.git" else demo_url;
                    _ = try world.remoteOrNew(url);
                    link.url = url;
                },
            }
        },
        // `.gitignore` is edited, or git's identity or the repository's set or taken away.
        21 => switch (random.uintLessThan(u8, 3)) {
            0 => if (resting) {
                const text = if (eql(repo.ignored, "*.log\n")) "*.log\n*.txt\n" else "*.log\n";
                try world.writeText(repo, ".gitignore", text);
            },
            1 => world.identity = if (world.identity == null)
                .{ .name = author.name, .email = author.email }
            else
                null,
            else => mainOf(repo).local_identity = if (mainOf(repo).local_identity == null)
                .{ .name = other_author.name, .email = other_author.email }
            else
                null,
        },
        // A tag is deleted.
        22 => if (repo.git.tags.items.len != 0) {
            _ = repo.git.tags.orderedRemove(random.uintLessThan(usize, repo.git.tags.items.len));
        },
        // A stash below the newest is dropped.
        23 => if (repo.git.stashes.items.len > 1) {
            _ = repo.git.stashes.orderedRemove(random.uintLessThan(usize, repo.git.stashes.items.len - 1));
        },
        // A cause that lasts begins, or the one there is ends.
        else => world.toggleCause(repo, random.uintLessThan(u8, causes)),
    }
}

/// What a run of a source the world runs posts: `Folder.Watch` starts `ReadChanges` once
/// `disturb` changed its working tree since a run on it last started it, as a watcher that saw
/// the change does (docs/adr/index.md#0157). `Clock.Minute`
/// posts the world's time, which moves first by a drawn amount, mostly forward and now and
/// then back, as a wall clock that is set jumps
/// (docs/adr/index.md#0158); `run` is the id of the run it posts for, which the check reads to
/// know whether the time reached the core (`Delivered`). `Fetch.Due` posts by itself.
pub fn post(
    world: *World,
    _: Allocator,
    comptime source: M.Source,
    request: M.SourceRequestOf(source),
    run: u64,
    random: std.Random,
) !?S.Posted {
    switch (source) {
        .@"Folder.Watch" => {
            const repo = world.find(request.path) orelse return null;
            if (!repo.changed_outside) return null;
            repo.changed_outside = false;
            return .{ .task = .ReadChanges };
        },
        .@"Clock.Minute" => {
            try world.tick(random);
            world.minute_run = run;
            return .{ .notification = .{ .minute = .{ .milliseconds = world.now } } };
        },
        .@"Fetch.Due" => return error.AskedForAnInterval,
    }
}

/// Between two times the world gives, its time moves by up to one of these, in milliseconds:
/// a second, a minute, an hour, a day, 30 days or 365 days…
const time_steps = [_]i64{ 1_000, 60_000, 3_600_000, 86_400_000, 2_592_000_000, 31_536_000_000 };
/// … each chosen as often as these say.
const time_step_weights = [_]u8{ 8, 8, 6, 4, 2, 1 };
/// One move in this many goes back.
const time_back = 12;

/// The world's time moves on, by a drawn amount of up to one of `time_steps`, and back in
/// one move of `time_back`, and is kept among the times given.
pub fn tick(world: *World, random: std.Random) Allocator.Error!void {
    const by = random.intRangeAtMost(i64, 0, time_steps[random.weightedIndex(u8, &time_step_weights)]);
    world.now = if (random.uintLessThan(u8, time_back) == 0) world.now - by else world.now + by;
    try world.given_times.append(world.w(), world.now);
}

/// What the check knows of the times the world gave, as it holds the model's time: a message
/// waits in the host's mailbox, a post among them maybe (`waiting`); every message was handled,
/// and the run the newest time was posted for is on still, so the runtime took the post and the
/// core got the time, as runs are never on again under an id (`newest`); or every message was
/// handled, and the newest time may have been refused, its run turned off before it came
/// (`handled`).
pub const Delivered = enum { waiting, newest, handled };

/// Is `now`, the model's time, one the core may hold? Where the newest time given reached the
/// core (`newest`), that one. Otherwise the time the model held when the check last saw it, or any
/// the world gave since: a time given may never reach the core, as the post waits in the host's
/// mailbox and a message queued before it may turn the run off. Then the model holds it, and the
/// times given before it are let go of: they can't reach the core after it.
pub fn holdTime(world: *World, now: i64, newest: bool) bool {
    if (newest) {
        if (now != (world.given_times.getLastOrNull() orelse world.held_time)) return false;
        world.held_time = now;
        world.given_times.clearRetainingCapacity();
        return true;
    }
    if (now == world.held_time) return true;
    const at = std.mem.findScalar(i64, world.given_times.items, now) orelse return false;
    world.held_time = now;
    world.given_times.replaceRangeAssumeCapacity(0, at + 1, &.{});
    return true;
}
