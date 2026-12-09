//! The status snapshot of a repository: what `Git.Status` reads after the
//! commands of an operation (docs/architecture-message-cycle.md). It is read
//! with a handful of git commands whose output is made for programs, and
//! numbered by the executors. The commands that don't need each other's
//! output run at the same time: eight, the commit template's and the submodules' among them, then
//! the count and the
//! newest commits
//! of the history the read asks for with those of it no branch of a remote has, the stashes and
//! the files of the current branch's if git has any, the files resolved
//! while an operation waits or conflicts are left, the conflicts the markers of
//! each conflicted file mark, and while a `git am` or a
//! rebase that applies patches waits with no file conflicted whether its patch
//! is applied. The working tree, its worktrees and the stash are read
//! here; the refs (`refs.zig`), what git's config says of the branches (`branch_config.zig`), what
//! waits (`waiting.zig`) and the history (`history.zig`) are read by the files of their own.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const gitdesk = @import("gitdesk_machine");
const git = @import("git.zig");
const stash_entries = @import("stash_entries.zig");
const refs_of = @import("refs.zig");
const branch_config = @import("branch_config.zig");
const what_waits = @import("waiting.zig");
const history_of = @import("history.zig");
const submodules_of = @import("submodules.zig");
const lfs_patterns = @import("lfs_patterns.zig");
const t = gitdesk.types;
const Run = git.Run;
const cut = refs_of.cut;
const contains = refs_of.contains;
const pathOf = what_waits.pathOf;
/// `Run.out` beside the other commands of the read.
const out_beside = git.besideOf(Run.out);

// A status takes no lock of the index from a command beside it: git runs with
// `GIT_OPTIONAL_LOCKS=0` (git.zig), so it refreshes the index without writing it.
pub const status_args = [_][]const u8{
    "status",       "--porcelain=v2", "-z",                    "--branch",
    "--show-stash", "--no-renames",   "--untracked-files=all",
};
pub const remote_args = [_][]const u8{"remote"};
/// The files of a stash, before its commit and theirs, a commit a record each, which starts with
/// `P` and its parents: the stash, whose changes are against its first parent, the commit it was
/// made on; and its third parent if it has one, a commit without a parent of the untracked files
/// it took.
const stash_files_args = [_][]const u8{
    "log",           "-z",     "--no-color",                 "--no-show-signature", "--no-renames",
    "--name-status", "--root", "--diff-merges=first-parent", "--format=P%P",        "--end-of-options",
};
/// The worktrees of the repository, a record of NUL-ended lines each, which an empty line ends.
pub const worktree_args = [_][]const u8{ "worktree", "list", "--porcelain", "-z" };
/// The submodules of the working tree, a line each, those within them left out.
pub const submodule_args = [_][]const u8{ "submodule", "status", "--" };
/// The file of the commit template, as git expands its path: `~/` from the home.
const commit_template_args = [_][]const u8{ "config", "--path", "--get", "commit.template" };

/// What the file git's `commit.template` names holds, a path relative to the top of the working
/// tree as `git commit` reads it there. Null where none is named, and where the value or the file
/// can't be read: a template that is missing keeps no status from being read.
fn commitTemplate(r: *Run) git.Error!?[]const u8 {
    const output = try r.exec(&commit_template_args);
    if (output.code != 0) return null;
    const path = std.mem.trimEnd(u8, output.stdout, "\r\n");
    if (path.len == 0) return null;
    const limit: Io.Limit = .limited(1024 * 1024);
    return Io.Dir.cwd().readFileAlloc(r.io, try r.absolute(path), r.arena, limit) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        error.Canceled => error.Canceled,
        else => null,
    };
}

/// The submodules of the working tree, as `git submodule status` lists them: none where it has no
/// `.gitmodules`, which spares the command, and none where git can't read them, as GitHub
/// Desktop's `listSubmodules` answers.
fn submodules(r: *Run) git.Error![]const t.SubmoduleInfo {
    if (!try submodules_of.hasSubmodules(r)) return &.{};
    const output = try r.exec(&submodule_args);
    if (output.code != 0) return &.{};
    return parseSubmodules(r.arena, output.stdout);
}

/// Reads the output of `git submodule status`: a line per submodule, the character of its state,
/// the sha of its commit, a space and its path, and where git can describe the commit a space and
/// the description in parentheses, which is left out.
pub fn parseSubmodules(a: Allocator, text: []const u8) Allocator.Error![]const t.SubmoduleInfo {
    var out: std.ArrayList(t.SubmoduleInfo) = .empty;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        if (line.len < 2) continue;
        const state: t.SubmoduleState = switch (line[0]) {
            ' ' => .current,
            '-' => .notInitialized,
            '+' => .newCommits,
            'U' => .conflicted,
            else => continue,
        };
        const rest = line[1..];
        const space = std.mem.findScalar(u8, rest, ' ') orelse continue;
        var path = rest[space + 1 ..];
        // One not initialized has no description.
        if (state != .notInitialized and std.mem.endsWith(u8, path, ")")) {
            if (std.mem.findLast(u8, path, " (")) |open| path = path[0..open];
        }
        if (path.len == 0) continue;
        try out.append(a, .{ .path = path, .sha = rest[0..space], .state = state });
    }
    return out.items;
}

/// The files of the stash of `branch`, the newest entry that names it
/// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md), as
/// `stash_files_args` lists them; null where the branch has none.
fn branchStashFiles(r: *Run, branch: []const u8) git.Error!?[]const u8 {
    const a = r.arena;
    const listed = try stash_entries.parseEntries(a, try r.out(&stash_entries.list_args));
    const entry = stash_entries.ofBranch(listed, branch) orelse return null;
    const sha = entry.sha;
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &stash_files_args);
    try args.appendSlice(a, &.{ sha, try a.print("^{s}^1", .{sha}), try a.print("^{s}^2", .{sha}), "--" });
    return try r.out(args.items);
}

/// A folder git names `git`, which the status names `named`: null where git's name of it isn't
/// known.
pub const Named = struct {
    git: ?[]const u8,
    named: []const u8,
};

/// A fresh snapshot of the repository `r` runs in, numbered `version`, with
/// the newest `first_page.limit` commits of HEAD's history, the first page or more
/// (`StatusRead.commits`), in its order. `repository` is the path that identifies the working tree read
/// in, and the worktree `listed.git`, the repository's own folder, is named `listed.named`
/// (docs/adr/0244-the-main-worktree-is-named-as-the-list-names-it.md). Of `tags`, those the
/// repository lacks are gone (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
/// The branches whose tips `counted` names with HEAD have its counts, and are not counted again
/// (`refs.countBranches`). The commits of the history are counted only where `totals` holds none
/// of this working tree at its HEAD.
pub fn snapshot(
    r: *Run,
    version: u64,
    repository: []const u8,
    listed: Named,
    first_page: history_of.Span,
    tags: []const []const u8,
    counted: t.Counted,
    totals: *history_of.Totals,
) git.Error!t.Status {
    const a = r.arena;
    const io = r.io;
    const listing_refs = try refs_of.refsArgs(a, tags);
    // Every command is awaited before a failure returns: each uses the arena of the work.
    var tree_read = io.async(out_beside, .{ r.*, .{&status_args} });
    var refs_read = io.async(out_beside, .{ r.*, .{listing_refs} });
    var remotes_read = io.async(out_beside, .{ r.*, .{&remote_args} });
    var paths_read = io.async(out_beside, .{ r.*, .{&what_waits.operation_args} });
    var worktrees_read = io.async(out_beside, .{ r.*, .{&worktree_args} });
    var branch_remotes_read = io.async(git.besideOf(Run.config), .{ r.*, .{&branch_config.branch_remotes_args} });
    var template_read = io.async(git.besideOf(commitTemplate), .{ r.*, .{} });
    var submodules_read = io.async(git.besideOf(submodules), .{ r.*, .{} });
    const tree_out = tree_read.await(io);
    const refs_out = refs_read.await(io);
    const remotes_out = remotes_read.await(io);
    const paths_out = paths_read.await(io);
    const worktrees_out = worktrees_read.await(io);
    const branch_remotes_out = branch_remotes_read.await(io);
    const template_out = template_read.await(io);
    const submodules_out = submodules_read.await(io);

    const tree = try parseStatus(a, try tree_out.take(r));
    const refs = try refs_of.parseRefs(a, try refs_out.take(r));
    const remotes = try remotes_out.take(r);
    // Nothing where no key matches.
    const branch_remotes = try branch_remotes_out.take(r) orelse "";
    const commit_template = try template_out.take(r);
    const submodules_listed = try submodules_out.take(r);
    const paths = try paths_out.take(r);
    const kept = try what_waits.waitingAt(r, paths);
    // The worktree the status is read in is named as the status names it, which may differ from
    // git's name of it by a link on the way.
    const fetched = try lastFetched(r, pathOf(paths, .fetch_head));
    const cut_at = try history_of.cutAt(r, pathOf(paths, .shallow));
    const names = [_]Named{ .{ .git = pathOf(paths, .top), .named = repository }, listed };
    const worktrees = try parseWorktrees(a, try worktrees_out.take(r), &names);
    const in_progress: ?t.Operation = if (kept) |w|
        w.operation()
    else if (tree.conflicts.len != 0) .conflictsLeft else null;

    const tip = tree.tip();
    const is_detached = tip == .detached;
    const branch = if (is_detached) "" else tree.head;
    var branches = refs.branches;
    // A branch without a commit is no ref yet.
    if (!is_detached and !contains(branches, branch)) {
        branches = try std.mem.concat(a, []const u8, &.{ &.{branch}, branches });
    }
    // The files of the current branch's stash, and while something waits the conflicts git holds
    // of the files resolved, are read beside the history, and awaited before a failure of it
    // returns. git keeps what it holds past the end of the operation, so it is read only while one
    // waits. Only a branch with a commit has a stash, where git has any (ADR 0247).
    const lists_stashes = tree.stashes != 0 and tip == .branch;
    var stash_read = if (lists_stashes) io.async(git.besideOf(branchStashFiles), .{ r.*, .{branch} }) else null;
    const resolve_undo = .{ r.*, .{&what_waits.resolve_undo_args} };
    var resolved_read = if (in_progress != null) io.async(out_beside, resolve_undo) else null;
    // While a `git am` or a rebase that applies patches waits with no file conflicted, whether the
    // index holds what HEAD has: if it does, the patch it stopped at is not applied
    // (docs/adr/index.md#0177,
    // docs/adr/index.md#0181).
    const patches_wait = kept == .am or kept == .rebase_apply;
    const asks_index = patches_wait and tree.conflicts.len == 0;
    const index_is_head = .{ r.*, .{&what_waits.index_is_head_args} };
    var index_read = if (asks_index) io.async(git.besideOf(Run.succeeds), index_is_head) else null;
    // While a merge waits, the local branches at the commit it brings, which name its side
    // (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
    const merged_branches = .{ r.*, .{&what_waits.merged_branches_args} };
    var merged_read = if (kept == .merge) io.async(out_beside, merged_branches) else null;
    // How many conflicts the markers of each file both sides have mark, as the conflicts dialog
    // counts them for each row.
    const marks = for (tree.conflicts) |c| {
        if (what_waits.hasMarkers(c)) break true;
    } else false;
    const marked_in = .{ r.*, .{tree.conflicts} };
    var marked_read = if (marks) io.async(git.besideOf(what_waits.markedIn), marked_in) else null;
    // The counts of the other branches against HEAD, of those the app core doesn't hold.
    const current: ?[]const u8 = if (is_detached) null else branch;
    const counts_args = .{ r.*, .{ refs, tree.oid, current, counted } };
    var counts_read = if (!tree.unborn) io.async(git.besideOf(refs_of.countBranches), counts_args) else null;
    // The branches the default one has every commit of, which a row marks "Fully Merged": asked
    // only of a default branch the repository has, beside another branch.
    const default = refs.default orelse refs_of.localDefault(branches, current);
    const merges = refs.branches.len > 1 and contains(refs.branches, default);
    var merged_into_read = if (merges) io.async(git.besideOf(refs_of.mergedInto), .{ r.*, .{default} }) else null;
    // The commits of its parent each stacked branch lacks, which mark its row "Behind parent"
    // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    const stacked = try branch_config.presentOf(a, try branch_config.stackedOf(a, branch_remotes), refs.branches);
    const behind_args = .{ r.*, .{ stacked, default } };
    var behind_read = if (stacked.len != 0) io.async(git.besideOf(branch_config.countBehind), behind_args) else null;
    // The history of the commit the status names, so that its count is of that commit whatever
    // HEAD is by the time git counts it.
    const head: ?[]const u8 = if (tree.unborn) null else tree.oid;
    const known = if (head) |sha| totals.get(io, repository, sha, cut_at) else null;
    const history_read = history_of.History.read(r, head, refs.has_remote_refs, first_page, known);
    const stash_out: ?git.Beside(?[]const u8) = if (stash_read) |*f| f.await(io) else null;
    const resolved_out: ?git.Beside([]const u8) = if (resolved_read) |*f| f.await(io) else null;
    const index_out: ?git.Beside(bool) = if (index_read) |*f| f.await(io) else null;
    const merged_out: ?git.Beside([]const u8) = if (merged_read) |*f| f.await(io) else null;
    const marked_out: ?git.Beside([]const t.Conflict) = if (marked_read) |*f| f.await(io) else null;
    const counts_out: ?git.Beside([]const t.BranchCount) = if (counts_read) |*f| f.await(io) else null;
    const merged_into_out: ?git.Beside([]const u8) = if (merged_into_read) |*f| f.await(io) else null;
    const behind_out: ?git.Beside([]const u32) = if (behind_read) |*f| f.await(io) else null;
    const history = try history_read;
    if (head) |sha| if (known == null) try totals.put(io, repository, sha, cut_at, history.total);
    const branch_counts = if (counts_out) |out| try out.take(r) else &.{};
    const merged_into = if (merged_into_out) |out| try out.take(r) else "";
    const behind = if (behind_out) |out| try out.take(r) else &.{};
    const not_applied = if (index_out) |answer| try answer.take(r) else false;
    const patch = if (patches_wait) try what_waits.patchSubject(r, paths) else null;
    const merged = if (merged_out) |out| what_waits.onlyBranch(try out.take(r)) else null;
    const conflicts = if (marked_out) |out| try out.take(r) else tree.conflicts;
    const rebased = if (kept) |w| try what_waits.rebasedBranch(r, paths, w) else null;
    const stash_text = if (stash_out) |out| try out.take(r) else null;
    const stash_files = if (stash_text) |text| try parseStashFiles(a, text) else &.{};
    const resolved = if (resolved_out) |out|
        try what_waits.parseResolved(a, try out.take(r), tree.conflicts)
    else
        &.{};
    const remote_name = branch_config.remoteNameOf(branch_remotes, current, remotes);
    return .{
        .version = version,
        .repository = repository,
        .tip = tip,
        .branch = branch,
        .defaultBranch = default,
        .branches = branches,
        .published = refs.published,
        .remote = remote_name != null,
        .remoteName = remote_name,
        .ahead = tree.ahead,
        .behind = tree.behind,
        // The app core counts the tags that wait for a push (ADR 0253).
        .unpushedTags = 0,
        .goneTags = try refs_of.goneOf(a, refs, tags),
        .lastFetched = fetched,
        .pullRebases = !is_detached and branch_config.pullConfigOf(branch_remotes, branch).refusesChanges(),
        .changes = tree.changes,
        .stash = stash_text != null,
        .stashFiles = stash_files,
        .operation = in_progress,
        .editing = kept == .rebase_edit,
        .patchNotApplied = not_applied,
        .patch = patch,
        .rebasedBranch = rebased,
        .mergedBranch = merged,
        .conflicts = conflicts,
        .resolved = resolved,
        .commits = history.commits,
        .order = first_page.order,
        .totalCommits = history.total,
        .worktrees = worktrees,
        .submodules = submodules_listed,
        .remoteBranches = try refs_of.remoteBranchesOf(a, refs, remotes, current),
        .remotes = try branch_config.remotesOf(a, branch_remotes, remotes),
        .branchCounts = branch_counts,
        .branchTips = try branch_config.markTips(
            a,
            try refs_of.branchTipsOf(a, refs, default, merged_into),
            stacked,
            behind,
        ),
        .commitTemplate = commit_template,
        .lfsPatterns = try lfs_patterns.read(io, a, r.cwd),
        .gitFlow = try branch_config.gitFlowOf(a, branch_remotes, refs.branches),
    };
}

/// Of the branches `pinned`, those `branches`, the local branches of a status, lacks: deleted or
/// renamed outside GitDesk, they are pinned no more
/// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
pub fn gonePinned(
    a: Allocator,
    branches: []const []const u8,
    pinned: []const []const u8,
) Allocator.Error![]const []const u8 {
    var gone: std.ArrayList([]const u8) = .empty;
    for (pinned) |branch| if (!refs_of.contains(branches, branch)) try gone.append(a, branch);
    return gone.items;
}

/// When git last wrote `FETCH_HEAD`, whose path is `path`, in seconds since 1970-01-01 00:00 UTC:
/// the time of the last fetch, by GitDesk or outside it. Null where there is no such file, or it
/// can't be read.
fn lastFetched(r: *Run, path: ?[]const u8) Allocator.Error!?i64 {
    const stat = Io.Dir.cwd().statFile(r.io, try r.absolute(path orelse return null), .{}) catch return null;
    return stat.mtime.toSeconds();
}

// ---- the worktrees: git worktree list --porcelain -z ----

/// Reads the output of `git worktree list --porcelain -z`: a record per worktree of NUL-ended
/// lines, `worktree <path>`, `HEAD <sha>`, `branch refs/heads/<name>` or `detached`, and `locked`
/// and `prunable` with a reason or without, which an empty line ends. The main worktree is the
/// first; a bare repository is no worktree. A worktree of `names` is named as the first that names
/// it does, any other by git's path. A HEAD of zeros is a branch without a commit.
pub fn parseWorktrees(a: Allocator, text: []const u8, names: []const Named) Allocator.Error![]const t.WorktreeInfo {
    var out: std.ArrayList(t.WorktreeInfo) = .empty;
    var record: ?t.WorktreeInfo = null;
    var bare = false;
    var records: usize = 0;
    var fields = std.mem.splitScalar(u8, text, 0);
    while (fields.next()) |field| {
        if (field.len == 0) {
            if (record) |done| if (!bare) try out.append(a, done);
            record = null;
            bare = false;
            continue;
        }
        if (cut(field, "worktree ")) |path| {
            if (record) |done| if (!bare) try out.append(a, done);
            bare = false;
            records += 1;
            record = .{ .path = nameOf(names, path), .main = records == 1 };
            continue;
        }
        const w = if (record) |*held| held else continue;
        if (cut(field, "HEAD ")) |sha| {
            w.head = if (std.mem.trimStart(u8, sha, "0").len == 0) null else sha;
        } else if (cut(field, "branch ")) |ref| {
            w.branch = cut(ref, "refs/heads/") orelse ref;
        } else if (std.mem.eql(u8, field, "bare")) {
            bare = true;
        } else if (std.mem.eql(u8, field, "locked") or cut(field, "locked ") != null) {
            w.locked = true;
        } else if (std.mem.eql(u8, field, "prunable") or cut(field, "prunable ") != null) {
            w.prunable = true;
        }
    }
    if (record) |done| if (!bare) try out.append(a, done);
    return out.items;
}

/// The name of the worktree git names `path`: the first of `names` that is of it, else `path`.
fn nameOf(names: []const Named, path: []const u8) []const u8 {
    for (names) |name| if (name.git) |of| if (std.mem.eql(u8, of, path)) return name.named;
    return path;
}

// ---- the working tree: git status --porcelain=v2 -z ----

pub const Tree = struct {
    /// The name of the branch, or `(detached)`.
    head: []const u8 = "",
    /// The sha of the commit HEAD is at; empty while it has none.
    oid: []const u8 = "",
    /// The branch has no commit yet.
    unborn: bool = false,
    ahead: u32 = 0,
    behind: u32 = 0,
    stashes: u32 = 0,
    changes: []const t.Change = &.{},
    conflicts: []const t.Conflict = &.{},

    /// What HEAD is on: no branch where git names it `(detached)`, else a branch, without a commit
    /// where git names the commit `(initial)`.
    pub fn tip(tree: Tree) t.Tip {
        if (std.mem.eql(u8, tree.head, "(detached)")) return .detached;
        return if (tree.unborn) .unborn else .branch;
    }
};

/// Reads the output of `git status --porcelain=v2 -z --branch --show-stash`.
/// A line it doesn't know is skipped, as the format asks of its readers.
/// A path git names twice is one change, as the later entry says: a file whose delete is
/// staged and that is in the working tree again, which git names deleted and then untracked, is
/// untracked, as GitHub Desktop's `buildStatusMap` keeps one entry of a path. An unmerged path
/// git names twice is one conflict, as the later entry says.
pub fn parseStatus(a: Allocator, text: []const u8) Allocator.Error!Tree {
    var tree: Tree = .{};
    var changes: OnePerPath(t.Change) = .{};
    var conflicts: OnePerPath(t.Conflict) = .{};
    var entries = std.mem.splitScalar(u8, text, 0);
    while (entries.next()) |entry| {
        if (entry.len < 2) continue;
        switch (entry[0]) {
            '#' => {
                var words = std.mem.tokenizeScalar(u8, entry[2..], ' ');
                const name = words.next() orelse continue;
                if (std.mem.eql(u8, name, "branch.oid")) {
                    tree.unborn = std.mem.eql(u8, words.rest(), "(initial)");
                    if (!tree.unborn) tree.oid = words.rest();
                } else if (std.mem.eql(u8, name, "branch.head")) {
                    tree.head = words.rest();
                } else if (std.mem.eql(u8, name, "branch.ab")) {
                    tree.ahead = count(words.next());
                    tree.behind = count(words.next());
                } else if (std.mem.eql(u8, name, "stash")) {
                    tree.stashes = count(words.next());
                }
            },
            // An entry of a changed file: `1 XY sub mH mI mW hH hI path`.
            '1' => {
                const path = after(entry, 8) orelse continue;
                try changes.append(a, .{ .path = path, .kind = kindOf(entry[2], entry[3]) });
            },
            // A renamed or copied file: `2 XY sub mH mI mW hH hI Xscore path`, then the path it had.
            // The index has the path it has now, whole or added with intent only.
            '2' => {
                const was = entries.next();
                const path = after(entry, 9) orelse continue;
                if (entry[2] == 'R' or entry[3] == 'R') if (was) |old| if (old.len != 0) {
                    try changes.append(a, .{ .path = old, .kind = .deleted });
                };
                try changes.append(a, .{ .path = path, .kind = .added });
            },
            // A file with a conflict: `u XY sub m1 m2 m3 mW h1 h2 h3 path`.
            'u' => {
                const path = after(entry, 10) orelse continue;
                const head, const incoming = sidesOf(entry[2..4]) orelse continue;
                try conflicts.append(a, .{ .path = path, .head = head, .incoming = incoming });
                try changes.append(a, .{ .path = path, .kind = .modified });
            },
            '?' => try changes.append(a, .{ .path = entry[2..], .kind = .untracked }),
            else => {},
        }
    }
    tree.changes = changes.list.items;
    tree.conflicts = conflicts.list.items;
    return tree;
}

/// The changes or the conflicts a status lists, `T`, one of each path: a path named again
/// replaces the one before.
fn OnePerPath(comptime T: type) type {
    return struct {
        const Self = @This();

        list: std.ArrayList(T) = .empty,
        /// The place in `list` of each path.
        places: std.StringHashMapUnmanaged(usize) = .empty,

        fn append(of: *Self, a: Allocator, item: T) Allocator.Error!void {
            const place = try of.places.getOrPut(a, item.path);
            if (place.found_existing) {
                // Rare: the earlier one goes, and the places after it move up.
                _ = of.list.orderedRemove(place.value_ptr.*);
                for (of.list.items[place.value_ptr.*..]) |moved| of.places.getPtr(moved.path).?.* -= 1;
            }
            place.value_ptr.* = of.list.items.len;
            try of.list.append(a, item);
        }
    };
}

/// What the head side (git's ours, the first letter) and the incoming side (git's theirs, the
/// second) did to a conflicted file, by the two letters `xy` of its unmerged entry
/// (docs/adr/index.md#0167); null for letters
/// git doesn't write. Where one side added the file (`AU`, `UA`), the other has no version of it,
/// as after a rename on one side: taking that side removes the file, so it deleted it.
fn sidesOf(xy: []const u8) ?struct { t.SideChange, t.SideChange } {
    const codes = [_]struct { []const u8, t.SideChange, t.SideChange }{
        .{ "UU", .modified, .modified },
        .{ "AA", .added, .added },
        .{ "DU", .deleted, .modified },
        .{ "UD", .modified, .deleted },
        .{ "DD", .deleted, .deleted },
        .{ "AU", .added, .deleted },
        .{ "UA", .deleted, .added },
    };
    for (codes) |code| if (std.mem.eql(u8, code[0], xy)) return .{ code[1], code[2] };
    return null;
}

/// What is left of `entry` after `fields` fields: its path, which may hold spaces.
fn after(entry: []const u8, fields: usize) ?[]const u8 {
    var at: usize = 0;
    for (0..fields) |_| at = (std.mem.findScalarPos(u8, entry, at, ' ') orelse return null) + 1;
    return if (at < entry.len) entry[at..] else null;
}

/// The kind of a change from its state in the index, `x`, and in the working tree, `y`
/// (docs/adr/index.md#0186). A file added with
/// intent only (`git add -N`) is `.A`: the index has it, with no lines, and the last commit has not.
fn kindOf(x: u8, y: u8) t.StatusKind {
    if (y == 'D' or (x == 'D' and y == '.')) return .deleted;
    if (x == 'A' or y == 'A') return .added;
    return .modified;
}

/// The number of `+3` or `-2`, or of `3`.
fn count(word: ?[]const u8) u32 {
    const text = std.mem.trimStart(u8, word orelse return 0, "+-");
    return std.fmt.parseInt(u32, text, 10) catch 0;
}

// ---- the stash: git log of its commits ----

/// Reads the output of `stash_files_args`: the changes of the stash, and the untracked files it
/// took, which are new. A record of a commit is `P` and its parents, then a status and a path for
/// each file; the commit of the untracked files has no parent.
pub fn parseStashFiles(a: Allocator, text: []const u8) Allocator.Error![]const t.ChangedFile {
    var changes: std.ArrayList(t.ChangedFile) = .empty;
    var untracked = false;
    var fields = std.mem.splitScalar(u8, text, 0);
    while (fields.next()) |raw| {
        // git puts a line end between a record's parents and its files.
        const field = std.mem.trimStart(u8, raw, "\r\n");
        if (field.len == 0) continue;
        if (field[0] == 'P') {
            untracked = field.len == 1;
            continue;
        }
        const path = fields.next() orelse break;
        try changes.append(a, .{ .path = path, .kind = if (untracked) .new else kindOfStatus(field[0]) });
    }
    return changes.items;
}

/// The kind of a change from its letter in `git diff --name-status --no-renames`.
pub fn kindOfStatus(letter: u8) t.ChangeKind {
    return switch (letter) {
        'A' => .new,
        'D' => .deleted,
        else => .modified,
    };
}

// ---- tests ----

const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "a porcelain status has a branch, its distance to the upstream, the stash and the changes" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "# branch.oid 1234\x00# branch.head feature x\x00# branch.upstream origin/feature\x00" ++
        "# branch.ab +3 -2\x00# stash 1\x00" ++
        "1 .M N... 100644 100644 100644 aaa bbb src/main.zig\x00" ++
        "1 A. N... 000000 100644 100644 000 bbb new file.txt\x00" ++
        "1 .A N... 000000 000000 100644 000 000 intent.txt\x00" ++
        "1 .D N... 100644 100644 000000 aaa aaa gone.txt\x00" ++
        "1 D. N... 100644 000000 000000 aaa 000 staged gone.txt\x00" ++
        "2 R. N... 100644 100644 100644 aaa aaa R100 after.txt\x00before.txt\x00" ++
        "u UU N... 100644 100644 100644 100644 aaa bbb ccc both.txt\x00" ++
        "? notes/to do.txt\x00! ignored.o\x00";
    const tree = try parseStatus(arena.allocator(), text);
    try expectEqualStrings("feature x", tree.head);
    try expectEqual(.branch, tree.tip());
    try expectEqual(.{ 3, 2, 1 }, .{ tree.ahead, tree.behind, tree.stashes });
    const expected = [_]t.Change{
        .{ .path = "src/main.zig", .kind = .modified },
        .{ .path = "new file.txt", .kind = .added },
        .{ .path = "intent.txt", .kind = .added },
        .{ .path = "gone.txt", .kind = .deleted },
        .{ .path = "staged gone.txt", .kind = .deleted },
        .{ .path = "before.txt", .kind = .deleted },
        .{ .path = "after.txt", .kind = .added },
        .{ .path = "both.txt", .kind = .modified },
        .{ .path = "notes/to do.txt", .kind = .untracked },
    };
    try expectEqual(expected.len, tree.changes.len);
    for (expected, tree.changes) |want, got| {
        try expectEqualStrings(want.path, got.path);
        try expectEqual(want.kind, got.kind);
    }
    try expectEqual(1, tree.conflicts.len);
    try expectEqualStrings("both.txt", tree.conflicts[0].path);
    try expectEqual(.{ .modified, .modified }, .{ tree.conflicts[0].head, tree.conflicts[0].incoming });
}

test "a path git names twice is one change, as the later entry says" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "1 D. N... 100644 000000 000000 aaa 000 a.txt\x00" ++
        "1 .M N... 100644 100644 100644 aaa aaa b.txt\x00" ++
        "? a.txt\x00? c.txt\x00";
    const tree = try parseStatus(arena.allocator(), text);
    const expected = [_]t.Change{
        .{ .path = "b.txt", .kind = .modified },
        .{ .path = "a.txt", .kind = .untracked },
        .{ .path = "c.txt", .kind = .untracked },
    };
    try expectEqual(expected.len, tree.changes.len);
    for (expected, tree.changes) |want, got| {
        try expectEqualStrings(want.path, got.path);
        try expectEqual(want.kind, got.kind);
    }
}

test "an unmerged path git names twice is one conflict, as the later entry says" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "u UU N... 100644 100644 100644 100644 aaa bbb ccc a.txt\x00" ++
        "u AA N... 000000 100644 100644 100644 000 bbb ccc b.txt\x00" ++
        "u DU N... 100644 000000 100644 100644 aaa 000 ccc a.txt\x00";
    const tree = try parseStatus(arena.allocator(), text);
    const expected = [_]t.Conflict{
        .{ .path = "b.txt", .head = .added, .incoming = .added },
        .{ .path = "a.txt", .head = .deleted, .incoming = .modified },
    };
    try expectEqual(expected.len, tree.conflicts.len);
    for (expected, tree.conflicts) |want, got| {
        try expectEqualStrings(want.path, got.path);
        try expectEqual(.{ want.head, want.incoming }, .{ got.head, got.incoming });
    }
    try expectEqual(2, tree.changes.len);
}

test "a conflicted file has what each side did to it, by the two letters of its entry" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "u AA N... 000000 100644 100644 100644 000 bbb ccc added.txt\x00" ++
        "u DU N... 100644 000000 100644 100644 aaa 000 ccc ours gone.txt\x00" ++
        "u UD N... 100644 100644 000000 100644 aaa bbb 000 theirs gone.txt\x00" ++
        "u DD N... 100644 000000 000000 000000 aaa 000 000 both gone.txt\x00" ++
        "u AU N... 000000 100644 000000 100644 000 bbb 000 ours renamed.txt\x00" ++
        "u UA N... 000000 000000 100644 100644 000 000 ccc theirs renamed.txt\x00";
    const tree = try parseStatus(arena.allocator(), text);
    const expected = [_]t.Conflict{
        .{ .path = "added.txt", .head = .added, .incoming = .added },
        .{ .path = "ours gone.txt", .head = .deleted, .incoming = .modified },
        .{ .path = "theirs gone.txt", .head = .modified, .incoming = .deleted },
        .{ .path = "both gone.txt", .head = .deleted, .incoming = .deleted },
        .{ .path = "ours renamed.txt", .head = .added, .incoming = .deleted },
        .{ .path = "theirs renamed.txt", .head = .deleted, .incoming = .added },
    };
    try expectEqual(expected.len, tree.conflicts.len);
    for (expected, tree.conflicts) |want, got| {
        try expectEqualStrings(want.path, got.path);
        try expectEqual(.{ want.head, want.incoming }, .{ got.head, got.incoming });
    }
}

test "a branch without a commit is unborn, and a clean tree has no changes" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const tree = try parseStatus(arena.allocator(), "# branch.oid (initial)\x00# branch.head main\x00");
    try expectEqual(.unborn, tree.tip());
    try expectEqualStrings("main", tree.head);
    try expectEqual(.{ 0, 0, 0, 0 }, .{ tree.ahead, tree.stashes, tree.changes.len, tree.conflicts.len });
}

test "a HEAD git names detached is on no branch, at the commit git names" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const tree = try parseStatus(arena.allocator(), "# branch.oid 1234\x00# branch.head (detached)\x00");
    try expectEqual(.detached, tree.tip());
    try expectEqualStrings("1234", tree.oid);
}

test "the submodules are read with their state, their commit and their path, without a description" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = " 1eaabe34 libs/core (v2.16.0-rc0)\n" ++
        "-c7d07562 vendor/not yet (cloned)\n" ++
        "+4e99f16a with space (heads/main)\n" ++
        "U00000000 torn\n" ++
        " 5f5f5f5f plain\n";
    const listed = try parseSubmodules(a, text);
    try std.testing.expectEqual(5, listed.len);
    try std.testing.expectEqualStrings("libs/core", listed[0].path);
    try std.testing.expectEqualStrings("1eaabe34", listed[0].sha);
    try std.testing.expectEqual(.current, listed[0].state);
    // One not initialized has no description: its path is whole.
    try std.testing.expectEqualStrings("vendor/not yet (cloned)", listed[1].path);
    try std.testing.expectEqual(.notInitialized, listed[1].state);
    try std.testing.expectEqualStrings("with space", listed[2].path);
    try std.testing.expectEqual(.newCommits, listed[2].state);
    try std.testing.expectEqual(.conflicted, listed[3].state);
    try std.testing.expectEqualStrings("torn", listed[3].path);
    // A commit git can't describe has no parentheses.
    try std.testing.expectEqualStrings("plain", listed[4].path);
}

test "the worktrees are the main one, then the linked ones, with what each has checked out" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = "worktree /private/r/m\x00HEAD c7d07562eb\x00branch refs/heads/main\x00\x00" ++
        "worktree /private/r/d\x00HEAD c7d07562eb\x00detached\x00locked x y\x00\x00" ++
        "worktree /private/r/w\x00HEAD 0000000000\x00branch refs/heads/new\x00prunable gone\x00\x00";
    const listed = try parseWorktrees(a, text, &.{ .{ .git = "/private/r/w", .named = "/r/w" }, .{
        .git = "/elsewhere/m",
        .named = "/m",
    } });
    try std.testing.expectEqual(3, listed.len);
    try std.testing.expect(listed[0].main and !listed[1].main and !listed[2].main);
    // A folder no name is of is named by git's path.
    try std.testing.expectEqualStrings("/private/r/m", listed[0].path);
    try std.testing.expectEqualStrings("/private/r/d", listed[1].path);
    try std.testing.expectEqualStrings("main", listed[0].branch.?);
    try std.testing.expectEqualStrings("c7d07562eb", listed[0].head.?);
    try std.testing.expectEqual(null, listed[1].branch);
    try std.testing.expect(listed[1].locked and !listed[1].prunable);
    // The one read is named as the status names it; a branch without a commit has no head.
    try std.testing.expectEqualStrings("/r/w", listed[2].path);
    try std.testing.expectEqual(null, listed[2].head);
    try std.testing.expect(listed[2].prunable);
    // A bare repository is no worktree, and the first one is still the main one.
    const bare = try parseWorktrees(a, "worktree /r/b.git\x00bare\x00\x00worktree /r/x\x00detached\x00\x00", &.{});
    try std.testing.expectEqual(1, bare.len);
    try std.testing.expect(!bare[0].main);
}

test "the main worktree reached through a link is named as the list names the repository" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // git names both by their real paths; the status is read in the linked one.
    const text = "worktree /private/tmp/repo\x00HEAD c7d07562eb\x00branch refs/heads/main\x00\x00" ++
        "worktree /private/tmp/wt\x00HEAD c7d07562eb\x00branch refs/heads/other\x00\x00";
    const listed = try parseWorktrees(a, text, &.{
        .{ .git = "/private/tmp/wt", .named = "/tmp/wt" },
        .{ .git = "/private/tmp/repo", .named = "/tmp/repo" },
    });
    try std.testing.expectEqual(2, listed.len);
    try std.testing.expect(listed[0].main);
    try std.testing.expectEqualStrings("/tmp/repo", listed[0].path);
    try std.testing.expectEqualStrings("/tmp/wt", listed[1].path);
    // Where the repository itself is read, its folder is the one read in, named as it was asked.
    const own = try parseWorktrees(a, text, &.{
        .{ .git = "/private/tmp/repo", .named = "/tmp/repo" },
        .{ .git = "/private/tmp/repo", .named = "/tmp/repo" },
    });
    try std.testing.expectEqualStrings("/tmp/repo", own[0].path);
    try std.testing.expectEqualStrings("/private/tmp/wt", own[1].path);
    // A repository whose folder can't be resolved is named by git's path.
    const gone = try parseWorktrees(a, text, &.{
        .{ .git = "/private/tmp/wt", .named = "/tmp/wt" },
        .{ .git = null, .named = "/tmp/repo" },
    });
    try std.testing.expectEqualStrings("/private/tmp/repo", gone[0].path);
}

test "the files of a stash are its changes and the untracked files it took" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "Pc309 1143 c5ce\x00\nM\x00a\x00D\x00c\x00A\x00d\x00\x00P\x00\nA\x00u/x y\x00";
    const files = try parseStashFiles(arena.allocator(), text);
    const expected = [_]t.ChangedFile{
        .{ .path = "a", .kind = .modified },
        .{ .path = "c", .kind = .deleted },
        .{ .path = "d", .kind = .new },
        .{ .path = "u/x y", .kind = .new },
    };
    try expectEqual(expected.len, files.len);
    for (expected, files) |want, got| {
        try expectEqualStrings(want.path, got.path);
        try expectEqual(want.kind, got.kind);
    }
    // A stash of untracked files alone has no changes of its own.
    const untracked = try parseStashFiles(arena.allocator(), "Pc309 1143 c5ce\x00P\x00\nD\x00Pfile\x00");
    try expectEqual(1, untracked.len);
    try expectEqualStrings("Pfile", untracked[0].path);
    try expectEqual(.new, untracked[0].kind);
}
