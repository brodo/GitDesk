//! The status snapshot of a repository: what `Git.Status` reads after the
//! commands of an operation (docs/architecture-message-cycle.md). It is read
//! with a handful of git commands whose output is made for programs, and
//! numbered by the executors. The commands that don't need each other's
//! output run at the same time: six, then the count and the first page of
//! the history, the stashes and the files of the current branch's if git has
//! any, the files resolved
//! while an operation waits or conflicts are left, and while a `git am` or a
//! rebase that applies patches waits with no file conflicted whether its patch
//! is applied, then the one that says
//! which commits of the page are pushed.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const gitdesk = @import("gitdesk_machine");
const git = @import("git.zig");
const stash_entries = @import("stash_entries.zig");
const t = gitdesk.types;
const Run = git.Run;

/// What a detached HEAD is called as a branch: a name git reads as the commit.
pub const detached = t.detached_head;

// A status takes no lock of the index from a command beside it: git runs with
// `GIT_OPTIONAL_LOCKS=0` (git.zig), so it refreshes the index without writing it.
const status_args = [_][]const u8{
    "status",       "--porcelain=v2", "-z",                    "--branch",
    "--show-stash", "--no-renames",   "--untracked-files=all",
};
const refs_args = [_][]const u8{
    "for-each-ref",
    "--format=%(refname)%00%(symref)%00%(upstream)%00%(upstream:track)%00%(objectname)",
    "refs/heads",
    "refs/remotes",
};
const remote_args = [_][]const u8{"remote"};
/// The remote each branch names in git's config, with a branch to merge or without one, and how a
/// pull of each brings the commits it fetched, with the keys a pull falls back on: a key and its
/// value after a line end, which NUL ends; a key set without a value has no line end. git matches
/// keys whose section and name it writes in lower case, and says that none is set with exit code 1.
pub const branch_remotes_args = [_][]const u8{
    "config",
    "--null",
    "--get-regexp",
    "^(branch\\..*\\.(remote|rebase)|pull\\.rebase|rebase\\.autostash)$",
};
/// The files of a stash, before its commit and theirs, a commit a record each, which starts with
/// `P` and its parents: the stash, whose changes are against its first parent, the commit it was
/// made on; and its third parent if it has one, a commit without a parent of the untracked files
/// it took.
const stash_files_args = [_][]const u8{
    "log",           "-z",     "--no-color",                 "--no-show-signature", "--no-renames",
    "--name-status", "--root", "--diff-merges=first-parent", "--format=P%P",        "--end-of-options",
};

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

/// `branchStashFiles` on a copy of `r`, beside the other commands.
fn stashFilesBeside(r: Run, branch: []const u8) git.Beside(?[]const u8) {
    var own = r.beside();
    return .of(branchStashFiles(&own, branch), &own);
}

/// A folder git names `git`, which the status names `named`: null where git's name of it isn't
/// known.
pub const Named = struct {
    git: ?[]const u8,
    named: []const u8,
};

/// The arguments of the command that lists the refs: the branches, those of the remotes, and the
/// tags `tags` where the repository has them, each by its full ref.
fn refsArgs(a: Allocator, tags: []const []const u8) Allocator.Error![]const []const u8 {
    if (tags.len == 0) return &refs_args;
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &refs_args);
    for (tags) |tag| try args.append(a, try std.mem.concat(a, u8, &.{ "refs/tags/", tag }));
    return args.items;
}

/// Of `tags`, those `refs` lacks.
fn goneOf(a: Allocator, refs: Refs, tags: []const []const u8) Allocator.Error![]const []const u8 {
    var gone: std.ArrayList([]const u8) = .empty;
    for (tags) |tag| if (!contains(refs.tags, tag)) try gone.append(a, tag);
    return gone.items;
}

/// A fresh snapshot of the repository `r` runs in, numbered `version`, with
/// the first `first_page` commits. `repository` is the path that identifies the working tree read
/// in, and the worktree `listed.git`, the repository's own folder, is named `listed.named`
/// (docs/adr/0244-the-main-worktree-is-named-as-the-list-names-it.md). Of `tags`, those the
/// repository lacks are gone (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
/// The branches whose tips `counted` names with HEAD have its counts, and are not counted again
/// (`countBranches`). The commits of the history are counted only where `totals` holds none of
/// this working tree at its HEAD.
pub fn snapshot(
    r: *Run,
    version: u64,
    repository: []const u8,
    listed: Named,
    first_page: u32,
    tags: []const []const u8,
    counted: t.Counted,
    totals: *Totals,
) git.Error!t.Status {
    const a = r.arena;
    const io = r.io;
    const listing_refs = try refsArgs(a, tags);
    // Every command is awaited before a failure returns: each uses the arena of the work.
    var tree_read = io.async(Run.outBeside, .{ r.*, &status_args });
    var refs_read = io.async(Run.outBeside, .{ r.*, listing_refs });
    var remotes_read = io.async(Run.outBeside, .{ r.*, &remote_args });
    var paths_read = io.async(Run.outBeside, .{ r.*, &operation_args });
    var worktrees_read = io.async(Run.outBeside, .{ r.*, &worktree_args });
    var branch_remotes_read = io.async(configBeside, .{ r.*, &branch_remotes_args });
    const tree_out = tree_read.await(io);
    const refs_out = refs_read.await(io);
    const remotes_out = remotes_read.await(io);
    const paths_out = paths_read.await(io);
    const worktrees_out = worktrees_read.await(io);
    const branch_remotes_out = branch_remotes_read.await(io);

    const tree = try parseStatus(a, try tree_out.take(r));
    const refs = try parseRefs(a, try refs_out.take(r));
    const remotes = try remotes_out.take(r);
    const branch_remotes = try branch_remotes_out.take(r);
    const paths = try paths_out.take(r);
    const kept = try waitingAt(r, paths);
    // The worktree the status is read in is named as the status names it, which may differ from
    // git's name of it by a link on the way.
    const fetched = try lastFetched(r, pathOf(paths, .fetch_head));
    const cut_at = try cutAt(r, pathOf(paths, .shallow));
    const names = [_]Named{ .{ .git = pathOf(paths, .top), .named = repository }, listed };
    const worktrees = try parseWorktrees(a, try worktrees_out.take(r), &names);
    const in_progress: ?t.Operation = if (kept) |w|
        w.operation()
    else if (tree.conflicts.len != 0) .conflictsLeft else null;

    const is_detached = std.mem.eql(u8, tree.head, "(detached)");
    const branch = if (is_detached) detached else tree.head;
    var branches = refs.branches;
    // A branch without a commit is no ref yet.
    if (!is_detached and !contains(branches, branch)) {
        branches = try std.mem.concat(a, []const u8, &.{ &.{branch}, branches });
    }
    // The files of the current branch's stash, and while something waits the conflicts git holds
    // of the files resolved, are read beside the history, and awaited before a failure of it
    // returns. git keeps what it holds past the end of the operation, so it is read only while one
    // waits. Only a branch with a commit has a stash, where git has any (ADR 0247).
    const lists_stashes = tree.stashes != 0 and !is_detached and !tree.unborn;
    var stash_read = if (lists_stashes) io.async(stashFilesBeside, .{ r.*, branch }) else null;
    var resolved_read = if (in_progress != null) io.async(Run.outBeside, .{ r.*, &resolve_undo_args }) else null;
    // While a `git am` or a rebase that applies patches waits with no file conflicted, whether the
    // index holds what HEAD has: if it does, the patch it stopped at is not applied
    // (docs/adr/index.md#0177,
    // docs/adr/index.md#0181).
    const patches_wait = kept == .am or kept == .rebase_apply;
    const asks_index = patches_wait and tree.conflicts.len == 0;
    var index_read = if (asks_index) io.async(succeedsBeside, .{ r.*, &index_is_head_args }) else null;
    // While a merge waits, the local branches at the commit it brings, which name its side
    // (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
    var merged_read = if (kept == .merge) io.async(Run.outBeside, .{ r.*, &merged_branches_args }) else null;
    // The counts of the other branches against HEAD, of those the app core doesn't hold.
    const current: ?[]const u8 = if (is_detached) null else branch;
    const counts_args = .{ r.*, refs, tree.oid, current, counted };
    var counts_read = if (!tree.unborn) io.async(countsBeside, counts_args) else null;
    // The history of the commit the status names, so that its count is of that commit whatever
    // HEAD is by the time git counts it.
    const head: ?[]const u8 = if (tree.unborn) null else tree.oid;
    const known = if (head) |sha| totals.get(io, repository, sha, cut_at) else null;
    const history_read = History.read(r, head, refs.has_remote_refs, 0, first_page, known);
    const stash_out: ?git.Beside(?[]const u8) = if (stash_read) |*f| f.await(io) else null;
    const resolved_out: ?git.Beside([]const u8) = if (resolved_read) |*f| f.await(io) else null;
    const index_out: ?git.Beside(bool) = if (index_read) |*f| f.await(io) else null;
    const merged_out: ?git.Beside([]const u8) = if (merged_read) |*f| f.await(io) else null;
    const counts_out: ?git.Beside([]const t.BranchCount) = if (counts_read) |*f| f.await(io) else null;
    const history = try history_read;
    if (head) |sha| if (known == null) try totals.put(io, repository, sha, cut_at, history.total);
    const branch_counts = if (counts_out) |out| try out.take(r) else &.{};
    const not_applied = if (index_out) |answer| try answer.take(r) else false;
    const patch = if (patches_wait) try patchSubject(r, paths) else null;
    const merged = if (merged_out) |out| onlyBranch(try out.take(r)) else null;
    const rebased = if (kept) |w| try rebasedBranch(r, paths, w) else null;
    const stash_text = if (stash_out) |out| try out.take(r) else null;
    const stash_files = if (stash_text) |text| try parseStashFiles(a, text) else &.{};
    const resolved = if (resolved_out) |out| try parseResolved(a, try out.take(r), tree.conflicts) else &.{};
    const remote_name = remoteNameOf(branch_remotes, if (is_detached) null else branch, remotes);
    return .{
        .version = version,
        .repository = repository,
        .branch = branch,
        .defaultBranch = refs.default orelse localDefault(branches, if (is_detached) null else branch),
        .branches = branches,
        .published = refs.published,
        .remote = remote_name != null,
        .remoteName = remote_name,
        .ahead = tree.ahead,
        .behind = tree.behind,
        // The app core counts the tags that wait for a push (ADR 0253).
        .unpushedTags = 0,
        .goneTags = try goneOf(a, refs, tags),
        .lastFetched = fetched,
        .pullRebases = !is_detached and pullConfigOf(branch_remotes, branch).refusesChanges(),
        .changes = tree.changes,
        .stash = stash_text != null,
        .stashFiles = stash_files,
        .operation = in_progress,
        .editing = kept == .rebase_edit,
        .patchNotApplied = not_applied,
        .patch = patch,
        .rebasedBranch = rebased,
        .mergedBranch = merged,
        .conflicts = tree.conflicts,
        .resolved = resolved,
        .commits = history.commits,
        .totalCommits = history.total,
        .worktrees = worktrees,
        .remoteBranches = try remoteBranchesOf(a, refs, remotes, current),
        .branchCounts = branch_counts,
    };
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

/// The default branch of the repository `r` runs in, as a snapshot names it.
/// `current` is the current branch, null when HEAD is detached.
pub fn defaultBranch(r: *Run, current: ?[]const u8) git.Error![]const u8 {
    const refs = try parseRefs(r.arena, try r.out(&refs_args));
    return refs.default orelse localDefault(refs.branches, current);
}

/// The remote that fetch, pull and push of `branch` use: the one `branch.<name>.remote` names,
/// with a branch to merge or without one, else `origin`, else the first there is
/// (docs/adr/index.md#0148).
/// `configured` is what `branch_remotes_args` printed, `remotes` what `git remote` printed, and
/// `branch` is null when HEAD is detached. Null without a remote.
pub fn remoteNameOf(configured: []const u8, branch: ?[]const u8, remotes: []const u8) ?[]const u8 {
    var names = std.mem.tokenizeAny(u8, remotes, " \r\n");
    const first = names.peek() orelse return null;
    // git takes the last value of a key that is set more than once.
    var named: ?[]const u8 = null;
    var entries = std.mem.splitScalar(u8, configured, 0);
    if (branch) |current| while (entries.next()) |entry| {
        const end = std.mem.findScalar(u8, entry, '\n') orelse continue;
        const subsection = std.mem.cutPrefix(u8, entry[0..end], "branch.") orelse continue;
        const of = std.mem.cutSuffix(u8, subsection, ".remote") orelse continue;
        if (std.mem.eql(u8, of, current)) named = entry[end + 1 ..];
    };
    // A remote `.` is the repository itself, which is none.
    if (named) |remote| if (remote.len != 0 and !std.mem.eql(u8, remote, ".")) return remote;
    while (names.next()) |name| if (std.mem.eql(u8, name, "origin")) return name;
    return first;
}

/// How a pull brings the commits it fetched: a merge, or a rebase of one of git's kinds.
pub const PullBy = enum { merge, rebase, rebase_merges, interactive };

/// How a pull brings the commits it fetched, as `value`, the value of `branch.<name>.rebase` or of
/// `pull.rebase`, says: a merge where it is not set. A key set without a value is true.
pub fn pullByOf(value: ?[]const u8) PullBy {
    const set = value orelse return .merge;
    const is = std.ascii.eqlIgnoreCase;
    if (is(set, "merges") or is(set, "m")) return .rebase_merges;
    if (is(set, "interactive") or is(set, "i")) return .interactive;
    return if (isFalse(set)) .merge else .rebase;
}

/// Whether a value of git's config is false, as git reads a boolean.
pub fn isFalse(value: []const u8) bool {
    const is = std.ascii.eqlIgnoreCase;
    if (is(value, "false") or is(value, "no") or is(value, "off")) return true;
    return if (std.fmt.parseInt(i64, value, 10)) |number| number == 0 else |_| false;
}

/// How a pull of a branch goes, as git's config says.
pub const PullConfig = struct {
    by: PullBy,
    /// git's rebase stashes the changes of the working tree itself (`rebase.autoStash`).
    autostash: bool,

    /// A pull that rebases, which git refuses over a change of a file it tracks.
    pub fn refusesChanges(config: PullConfig) bool {
        return config.by != .merge and !config.autostash;
    }
};

/// How a pull of `branch` goes, as `configured`, what `branch_remotes_args` printed, says:
/// `branch.<name>.rebase`, else `pull.rebase`, and `rebase.autoStash`. git takes the last value of
/// a key that is set more than once.
pub fn pullConfigOf(configured: []const u8, branch: []const u8) PullConfig {
    var of_branch: ?[]const u8 = null;
    var of_pull: ?[]const u8 = null;
    var autostash: ?[]const u8 = null;
    var entries = std.mem.splitScalar(u8, configured, 0);
    while (entries.next()) |entry| {
        const end = std.mem.findScalar(u8, entry, '\n');
        const key = entry[0 .. end orelse entry.len];
        // A key set without a value is true, as git reads a boolean.
        const value = if (end) |at| entry[at + 1 ..] else "true";
        if (std.mem.eql(u8, key, "pull.rebase")) {
            of_pull = value;
        } else if (std.mem.eql(u8, key, "rebase.autostash")) {
            autostash = value;
        } else if (std.mem.cutPrefix(u8, key, "branch.")) |subsection| {
            const of = std.mem.cutSuffix(u8, subsection, ".rebase") orelse continue;
            if (std.mem.eql(u8, of, branch)) of_branch = value;
        }
    }
    return .{
        .by = pullByOf(of_branch orelse of_pull),
        .autostash = if (autostash) |stashes| !isFalse(stashes) else false,
    };
}

/// `Run.config` on a copy of `r`, beside the other commands: nothing where no key matches.
fn configBeside(r: Run, args: []const []const u8) git.Beside([]const u8) {
    var own = r.beside();
    const result: git.Error![]const u8 = if (own.config(args)) |matched| matched orelse "" else |e| e;
    return .of(result, &own);
}

// ---- a patch a `git am` or a rebase that applies patches stopped at ----

/// Whether the index holds what HEAD has: no file conflicted, and nothing added to commit. git
/// answers with its exit code.
pub const index_is_head_args = [_][]const u8{ "diff-index", "--cached", "--quiet", "HEAD", "--" };

/// `succeeds` on a copy of `r`, for a command that runs beside other commands of the same work.
fn succeedsBeside(r: Run, args: []const []const u8) git.Beside(bool) {
    var own = r.beside();
    return .of(own.succeeds(args), &own);
}

/// The subject of the patch a `git am` or a rebase that applies patches stopped at, the one git
/// would commit it with, which for a rebase is the subject of the commit picked: the first line
/// of `final-commit` in `rebase-apply`, whose path `paths` names, what `operation_args` printed.
/// Null where it can't be read, or is empty.
fn patchSubject(r: *Run, paths: []const u8) Allocator.Error!?[]const u8 {
    const folder = try r.absolute(pathOf(paths, .rebase_apply) orelse return null);
    const file = try std.fs.path.join(r.arena, &.{ folder, "final-commit" });
    const message = Io.Dir.cwd().readFileAlloc(r.io, file, r.arena, .limited(16 * 1024 * 1024)) catch return null;
    const first = std.mem.trimEnd(u8, message[0 .. std.mem.findScalar(u8, message, '\n') orelse message.len], "\r");
    return if (first.len == 0) null else first;
}

// ---- the branches the sides of a conflict are named by ----

/// The local branches whose tip is the commit a merge that waits brings, a full ref a line.
const merged_branches_args = [_][]const u8{
    "for-each-ref", "--format=%(refname)", "--points-at", "MERGE_HEAD", "refs/heads/",
};

/// The branch of the one ref `refs` lists, a full ref a line, as `merged_branches_args` prints
/// them; null where it lists none or several.
pub fn onlyBranch(refs: []const u8) ?[]const u8 {
    var lines = std.mem.tokenizeAny(u8, refs, "\r\n");
    const first = lines.next() orelse return null;
    if (lines.next() != null) return null;
    return cut(first, "refs/heads/");
}

/// The branch a rebase that waits, `w`, rebases: `head-name` in its folder, whose path `paths`,
/// what `operation_args` printed, names. git writes the branch's full ref there, and
/// `detached HEAD` for a rebase started on a detached HEAD, which names no branch. Null for that,
/// for what is no rebase, and where it can't be read.
fn rebasedBranch(r: *Run, paths: []const u8, w: Waiting) Allocator.Error!?[]const u8 {
    const line: PathLine = switch (w) {
        .rebase_merge, .rebase_edit => .rebase_merge,
        .rebase_apply => .rebase_apply,
        else => return null,
    };
    const folder = try r.absolute(pathOf(paths, line) orelse return null);
    const file = try std.fs.path.join(r.arena, &.{ folder, "head-name" });
    const text = Io.Dir.cwd().readFileAlloc(r.io, file, r.arena, .limited(4096)) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
    return cut(std.mem.trim(u8, text, " \t\r\n"), "refs/heads/");
}

test "the one branch at the commit a merge brings names its side, and none where several are" {
    try std.testing.expectEqualStrings("topic", onlyBranch("refs/heads/topic\n").?);
    try std.testing.expectEqualStrings("a/b", onlyBranch("refs/heads/a/b\n").?);
    try std.testing.expectEqual(null, onlyBranch(""));
    try std.testing.expectEqual(null, onlyBranch("refs/heads/other\nrefs/heads/topic\n"));
}

// ---- the files resolved: git ls-files --resolve-undo -z ----

/// The conflicts git holds of the files resolved, which `git update-index --unresolve` makes again
/// (docs/adr/index.md#0173).
const resolve_undo_args = [_][]const u8{ "ls-files", "--resolve-undo", "-z" };

/// Reads the output of `git ls-files --resolve-undo -z`: an entry for each stage git holds of a
/// file, `<mode> <object> <stage>\t<path>`, each ended by a NUL, sorted by path. The paths, once
/// each, but those `conflicted` again.
pub fn parseResolved(
    a: Allocator,
    text: []const u8,
    conflicted: []const t.Conflict,
) Allocator.Error![]const []const u8 {
    var paths: std.ArrayList([]const u8) = .empty;
    var entries = std.mem.splitScalar(u8, text, 0);
    next: while (entries.next()) |entry| {
        const tab = std.mem.findScalar(u8, entry, '\t') orelse continue;
        const path = entry[tab + 1 ..];
        if (path.len == 0) continue;
        if (paths.items.len != 0 and std.mem.eql(u8, paths.items[paths.items.len - 1], path)) continue;
        for (conflicted) |c| if (std.mem.eql(u8, c.path, path)) continue :next;
        try paths.append(a, path);
    }
    return paths.items;
}

/// The default branch of a repository whose remote names none: `main` or
/// `master` if there is one, else the current branch, else the first there is.
fn localDefault(branches: []const []const u8, current: ?[]const u8) []const u8 {
    for ([_][]const u8{ "main", "master" }) |usual| if (contains(branches, usual)) return usual;
    return current orelse if (branches.len != 0) branches[0] else "main";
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
};

/// Reads the output of `git status --porcelain=v2 -z --branch --show-stash`.
/// A line it doesn't know is skipped, as the format asks of its readers.
pub fn parseStatus(a: Allocator, text: []const u8) Allocator.Error!Tree {
    var tree: Tree = .{};
    var changes: std.ArrayList(t.Change) = .empty;
    var conflicts: std.ArrayList(t.Conflict) = .empty;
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
    tree.changes = changes.items;
    tree.conflicts = conflicts.items;
    return tree;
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

// ---- branches: git for-each-ref ----

pub const Refs = struct {
    branches: []const []const u8 = &.{},
    /// The sha of the tip of each of `branches`, in its order: empty where git printed none.
    tips: []const []const u8 = &.{},
    /// The branches whose upstream exists.
    published: []const []const u8 = &.{},
    /// The branch the HEAD of a remote names, of `origin` if it has one.
    default: ?[]const u8 = null,
    /// Whether any branch of a remote is known.
    has_remote_refs: bool = false,
    /// The refs of the remotes' branches, their HEADs among them, in git's order: each without
    /// `refs/remotes/`, with the full ref a symref names.
    remote_refs: []const RemoteRef = &.{},
    /// The local branches that have an upstream, in git's order, each with it as a full ref.
    upstreams: []const Tracking = &.{},
    /// The tags listed, by their names: only those asked for are.
    tags: []const []const u8 = &.{},
};

// ---- the counts of the branches against HEAD ----

/// The local branches of `refs` but `current`, each with its tip and the commits it and `head`, the
/// commit HEAD is at, each have that the other hasn't: those `counted` names with `head` have the
/// counts it names, and a branch at `head` has none. git counts the others with one `git for-each-ref` and its
/// `%(ahead-behind:)`, as GitHub Desktop's `getAheadBehind` counts one with `git rev-list
/// --left-right --count`, which a git older than 2.41, which has no such field, runs for each. A
/// branch git can't count has no counts, and the status reads on.
pub fn countBranches(
    r: *Run,
    refs: Refs,
    head: []const u8,
    current: ?[]const u8,
    counted: t.Counted,
) git.Error![]const t.BranchCount {
    const a = r.arena;
    var known: std.StringHashMapUnmanaged(t.AheadBehind) = .empty;
    if (counted.head) |of| if (std.mem.eql(u8, of, head)) {
        for (counted.tips) |tip| try known.put(a, tip.tip, tip.counts);
    };
    var out: std.ArrayList(t.BranchCount) = .empty;
    var asked: std.ArrayList(usize) = .empty;
    for (refs.branches, 0..) |branch, i| {
        const tip = if (i < refs.tips.len) refs.tips[i] else "";
        if (tip.len == 0) continue;
        if (current) |name| if (std.mem.eql(u8, name, branch)) continue;
        const none: t.AheadBehind = .{ .ahead = 0, .behind = 0 };
        const counts = if (std.mem.eql(u8, tip, head)) none else known.get(tip);
        if (counts == null) try asked.append(a, out.items.len);
        try out.append(a, .{ .branch = branch, .tip = tip, .counts = counts });
    }
    if (asked.items.len == 0) return out.items;

    var args: std.ArrayList([]const u8) = .empty;
    const format = try a.print("--format=%(refname)%00%(objectname)%00%(ahead-behind:{s})", .{head});
    try args.appendSlice(a, &.{ "for-each-ref", format });
    for (asked.items) |i| try args.append(a, try std.mem.concat(a, u8, &.{ "refs/heads/", out.items[i].branch }));
    if (r.out(args.items)) |text| {
        readAheadBehind(text, out.items, asked.items);
        return out.items;
    } else |e| if (e != error.GitFailed) return e;
    // A git older than 2.41 counts a branch at a time.
    for (asked.items) |i| {
        const branch = &out.items[i];
        const range = try a.print("{s}...{s}", .{ head, branch.tip });
        const text = r.out(&.{ "rev-list", "--left-right", "--count", "--end-of-options", range, "--" }) catch |e| {
            if (e != error.GitFailed) return e;
            continue;
        };
        var words = std.mem.tokenizeAny(u8, text, " \t\r\n");
        const ahead = std.fmt.parseInt(u32, words.next() orelse continue, 10) catch continue;
        const behind = std.fmt.parseInt(u32, words.next() orelse continue, 10) catch continue;
        branch.counts = .{ .ahead = ahead, .behind = behind };
    }
    return out.items;
}

/// Sets the counts of the branches of `counts` at `asked` from `text`, a line per ref of
/// `%(refname)%00%(objectname)%00%(ahead-behind:<head>)`: the commits the ref has that HEAD hasn't,
/// a space, and those HEAD has that it hasn't. A ref that moved since its tip was read takes the
/// tip counted. git lists the refs in the order of `asked`, its own, and may list more: a ref asked
/// for is a prefix of those under it.
pub fn readAheadBehind(text: []const u8, counts: []t.BranchCount, asked: []const usize) void {
    var next: usize = 0;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, 0);
        const branch = cut(fields.next() orelse continue, "refs/heads/") orelse continue;
        const tip = fields.next() orelse continue;
        var words = std.mem.tokenizeScalar(u8, fields.next() orelse continue, ' ');
        const theirs = std.fmt.parseInt(u32, words.next() orelse continue, 10) catch continue;
        const ours = std.fmt.parseInt(u32, words.next() orelse continue, 10) catch continue;
        for (asked[next..], next..) |i, at| if (std.mem.eql(u8, counts[i].branch, branch)) {
            counts[i].tip = tip;
            counts[i].counts = .{ .ahead = ours, .behind = theirs };
            next = at + 1;
            break;
        };
    }
}

/// `countBranches` on a copy of `r`, beside the other commands.
fn countsBeside(
    r: Run,
    refs: Refs,
    head: []const u8,
    current: ?[]const u8,
    counted: t.Counted,
) git.Beside([]const t.BranchCount) {
    var own = r.beside();
    return .of(countBranches(&own, refs, head, current, counted), &own);
}

/// A ref under `refs/remotes/`, without that, and the full ref it names where it is a symref.
pub const RemoteRef = struct { ref: []const u8, symref: []const u8 = "" };

/// A local branch, and its upstream as a full ref: `refs/remotes/origin/main`.
pub const Tracking = struct { branch: []const u8, upstream: []const u8 };

/// Reads the output of `git for-each-ref` with the format
/// `%(refname)%00%(symref)%00%(upstream)%00%(upstream:track)%00%(objectname)`.
pub fn parseRefs(a: Allocator, text: []const u8) Allocator.Error!Refs {
    var refs: Refs = .{};
    var branches: std.ArrayList([]const u8) = .empty;
    var tips: std.ArrayList([]const u8) = .empty;
    var published: std.ArrayList([]const u8) = .empty;
    var remote_refs: std.ArrayList(RemoteRef) = .empty;
    var upstreams: std.ArrayList(Tracking) = .empty;
    var tags: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, 0);
        const name = fields.next() orelse continue;
        const symref = fields.next() orelse "";
        const upstream = fields.next() orelse "";
        const track = fields.next() orelse "";
        const tip = fields.next() orelse "";
        if (cut(name, "refs/heads/")) |branch| {
            try branches.append(a, branch);
            try tips.append(a, tip);
            if (upstream.len != 0) try upstreams.append(a, .{ .branch = branch, .upstream = upstream });
            if (upstream.len != 0 and !std.mem.eql(u8, track, "[gone]")) try published.append(a, branch);
        } else if (cut(name, "refs/remotes/")) |remote_ref| {
            refs.has_remote_refs = true;
            try remote_refs.append(a, .{ .ref = remote_ref, .symref = symref });
            // `origin/HEAD` points to `refs/remotes/origin/main`.
            const slash = std.mem.findScalar(u8, remote_ref, '/') orelse continue;
            if (!std.mem.eql(u8, remote_ref[slash + 1 ..], "HEAD")) continue;
            const remote = remote_ref[0..slash];
            const target = cut(symref, "refs/remotes/") orelse continue;
            if (target.len <= remote.len + 1 or !std.mem.startsWith(u8, target, remote)) continue;
            if (refs.default == null or std.mem.eql(u8, remote, "origin")) refs.default = target[remote.len + 1 ..];
        } else if (cut(name, "refs/tags/")) |tag| try tags.append(a, tag);
    }
    refs.tags = tags.items;
    refs.branches = branches.items;
    refs.tips = tips.items;
    refs.published = published.items;
    refs.remote_refs = remote_refs.items;
    refs.upstreams = upstreams.items;
    return refs;
}

/// The branches of the remotes that `refs` holds, in git's order, of the remotes `remotes` lists,
/// as `git remote` printed them: a ref's remote is the longest of them that starts it, followed by
/// a slash, so a remote whose name has one is cut right; a ref no remote starts is left out, and so
/// is the HEAD of each, a symref, which marks the branch it names. Each says which local branch tracks it:
/// `current` if it does, else the first in git's order
/// (docs/adr/index.md#0215).
pub fn remoteBranchesOf(
    a: Allocator,
    refs: Refs,
    remotes: []const u8,
    current: ?[]const u8,
) Allocator.Error![]const t.RemoteBranchInfo {
    var out: std.ArrayList(t.RemoteBranchInfo) = .empty;
    for (refs.remote_refs) |remote_ref| {
        const remote = remoteOf(remote_ref.ref, remotes) orelse continue;
        const branch = remote_ref.ref[remote.len + 1 ..];
        // A HEAD names a branch, which has its own row.
        if (std.mem.eql(u8, branch, "HEAD") or remote_ref.symref.len != 0) continue;
        const full = try std.mem.concat(a, u8, &.{ "refs/remotes/", remote_ref.ref });
        try out.append(a, .{
            .remote = remote,
            .branch = branch,
            .head = namedByHead(refs.remote_refs, remote, full),
            .trackedBy = trackerOf(refs.upstreams, full, current),
        });
    }
    return out.items;
}

/// The remote of `ref`, a ref without `refs/remotes/`: the longest of `remotes` that starts it,
/// followed by a slash and a name; null where none does.
fn remoteOf(ref: []const u8, remotes: []const u8) ?[]const u8 {
    var longest: ?[]const u8 = null;
    var names = std.mem.tokenizeAny(u8, remotes, " \r\n");
    while (names.next()) |name| {
        const rest = std.mem.cutPrefix(u8, ref, name) orelse continue;
        if (rest.len < 2 or rest[0] != '/') continue;
        if (longest == null or name.len > longest.?.len) longest = name;
    }
    return longest;
}

/// Whether the HEAD of `remote` among `remote_refs` names the full ref `full`.
fn namedByHead(remote_refs: []const RemoteRef, remote: []const u8, full: []const u8) bool {
    for (remote_refs) |remote_ref| {
        const rest = std.mem.cutPrefix(u8, remote_ref.ref, remote) orelse continue;
        if (std.mem.eql(u8, rest, "/HEAD")) return std.mem.eql(u8, remote_ref.symref, full);
    }
    return false;
}

/// The local branch of `upstreams` whose upstream is the full ref `full`: `current` if it is one,
/// else the first.
fn trackerOf(upstreams: []const Tracking, full: []const u8, current: ?[]const u8) ?[]const u8 {
    var first: ?[]const u8 = null;
    for (upstreams) |tracking| if (std.mem.eql(u8, tracking.upstream, full)) {
        if (current) |on| if (std.mem.eql(u8, tracking.branch, on)) return tracking.branch;
        if (first == null) first = tracking.branch;
    };
    return first;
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

/// The name of the worktree git names `path`: the first of `names` that is of it, else `path`.
fn nameOf(names: []const Named, path: []const u8) []const u8 {
    for (names) |name| if (name.git) |of| if (std.mem.eql(u8, of, path)) return name.named;
    return path;
}

fn cut(text: []const u8, prefix: []const u8) ?[]const u8 {
    return if (std.mem.startsWith(u8, text, prefix) and text.len > prefix.len) text[prefix.len..] else null;
}

fn contains(list: []const []const u8, item: []const u8) bool {
    for (list) |other| if (std.mem.eql(u8, other, item)) return true;
    return false;
}

// ---- the operation in progress ----

/// What waits to be continued, as git keeps it: each is a file or folder of
/// the repository, looked for in this order.
pub const Waiting = enum {
    /// `rebase-merge`: a rebase by git's sequencer, which drops a commit that
    /// a resolution left empty.
    rebase_merge,
    /// `rebase-merge` stopped at an `edit` step: the last step of its `done` is an `edit`, and
    /// git wrote `amend`, which it writes where the step's commit was picked and it waits for
    /// it to be changed. An `edit` whose pick stopped at a conflict has no `amend`; a reword or
    /// a squash whose message failed has one at a step that is no `edit`.
    rebase_edit,
    /// `rebase-apply`: a rebase that applies patches, which stops at one it
    /// didn't apply as a `git am` does.
    rebase_apply,
    /// `rebase-apply` that holds `applying`: a `git am` that applies patches
    /// of a mailbox, which only `git am` continues or gives up.
    am,
    /// `CHERRY_PICK_HEAD`: a commit is being picked.
    cherry_pick,
    /// `MERGE_HEAD`: a merge waits for its commit.
    merge,
    /// `REVERT_HEAD`: a commit is being reverted.
    revert,
    /// `SQUASH_MSG` and no `MERGE_HEAD`: a squash merge waits for its commit
    /// (docs/adr/index.md#0100).
    squash_merge,
    /// `sequencer/todo` that picks: commits are left to pick after one that
    /// was committed by hand
    /// (docs/adr/index.md#0091).
    picks_left,
    /// `sequencer/todo` that reverts: commits are left to revert.
    reverts_left,

    /// The operation a status names for it.
    pub fn operation(w: Waiting) t.Operation {
        return switch (w) {
            .rebase_merge, .rebase_edit, .rebase_apply => .rebase,
            .am => .am,
            .cherry_pick, .picks_left => .cherryPick,
            .merge, .squash_merge => .merge,
            .revert, .reverts_left => .revert,
        };
    }
};

/// A line of what `operation_args` prints, in its order: the path of a file or folder of the git
/// folder, which `git rev-parse --git-path` names, and last the top of the working tree.
pub const PathLine = enum {
    /// What a rebase by git's sequencer keeps, `rebase_edit` found inside it.
    rebase_merge,
    /// What a rebase that applies patches keeps, `am` found inside it.
    rebase_apply,
    cherry_pick_head,
    merge_head,
    revert_head,
    squash_msg,
    /// The list of the commits git's sequencer has left.
    sequencer_todo,
    /// Where a shallow clone cuts its history.
    shallow,
    /// What a fetch writes.
    fetch_head,
    /// The top of the working tree, as `git worktree list` names it.
    top,

    /// The name of the git folder's file or folder, null for the top.
    fn gitName(line: PathLine) ?[]const u8 {
        return switch (line) {
            .rebase_merge => "rebase-merge",
            .rebase_apply => "rebase-apply",
            .cherry_pick_head => "CHERRY_PICK_HEAD",
            .merge_head => "MERGE_HEAD",
            .revert_head => "REVERT_HEAD",
            .squash_msg => "SQUASH_MSG",
            .sequencer_todo => "sequencer/todo",
            .shallow => "shallow",
            .fetch_head => "FETCH_HEAD",
            .top => null,
        };
    }
};

/// The paths of the files and folders git keeps for what waits and of the others `PathLine`
/// names, a line each, in its order.
const operation_args = args: {
    const lines = std.enums.values(PathLine);
    // `rev-parse`, two words for each path, and one for the top.
    var args: [2 * lines.len][]const u8 = undefined;
    args[0] = "rev-parse";
    var at: usize = 1;
    for (lines) |line| if (line.gitName()) |name| {
        args[at..][0..2].* = .{ "--git-path", name };
        at += 2;
    } else {
        args[at] = "--show-toplevel";
        at += 1;
    };
    break :args args;
};

/// The path on `line` of `paths`, what `operation_args` printed; null where git printed none.
pub fn pathOf(paths: []const u8, line: PathLine) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, paths, '\n');
    for (0..@backingInt(line)) |_| _ = lines.next() orelse return null;
    const path = std.mem.trimEnd(u8, lines.next() orelse return null, "\r");
    return if (path.len == 0) null else path;
}

test "each line of the paths is the one its name asks for" {
    try expectEqualStrings("rev-parse", operation_args[0]);
    try expectEqualStrings("rebase-merge", operation_args[2]);
    try expectEqualStrings("FETCH_HEAD", operation_args[2 * @backingInt(PathLine.fetch_head) + 2]);
    try expectEqualStrings("--show-toplevel", operation_args[operation_args.len - 1]);
    const paths = ".git/rebase-merge\r\n.git/rebase-apply\n" ++ "x\nx\nx\nx\nx\nx\n" ++ ".git/FETCH_HEAD\n/r/w\n";
    try expectEqualStrings(".git/rebase-merge", pathOf(paths, .rebase_merge).?);
    try expectEqualStrings(".git/rebase-apply", pathOf(paths, .rebase_apply).?);
    try expectEqualStrings(".git/FETCH_HEAD", pathOf(paths, .fetch_head).?);
    try expectEqualStrings("/r/w", pathOf(paths, .top).?);
    try expectEqual(null, pathOf("", .top));
}

/// The worktrees of the repository, a record of NUL-ended lines each, which an empty line ends.
const worktree_args = [_][]const u8{ "worktree", "list", "--porcelain", "-z" };

/// What waits to be continued in the repository `r` runs in, if git keeps
/// anything.
pub fn waiting(r: *Run) git.Error!?Waiting {
    return waitingAt(r, try r.out(&operation_args));
}

/// What waits to be continued in the repository `r` runs in, with the paths of what git keeps for
/// it; null if git keeps nothing.
pub fn found(r: *Run) git.Error!?Found {
    const paths = try r.out(&operation_args);
    return .{ .waiting = try waitingAt(r, paths) orelse return null, .paths = paths };
}

/// What waits, and the paths `operation_args` printed, which name the file of its place.
pub const Found = struct {
    waiting: Waiting,
    paths: []const u8,

    /// Where what waits stands in its series, read from the file git keeps of it: one read of a
    /// file. Null for a merge and a squash merge, which have no next step, and where the file
    /// can't be read or doesn't say a step
    /// (docs/adr/index.md#0187).
    pub fn place(f: Found, r: *Run) Allocator.Error!?Place {
        // The place of each, by its line in `paths`, and the file inside a folder.
        const line: PathLine, const inside: ?[]const u8 = switch (f.waiting) {
            .rebase_merge, .rebase_edit => .{ .rebase_merge, "msgnum" },
            .rebase_apply, .am => .{ .rebase_apply, "next" },
            .cherry_pick, .picks_left => .{ .cherry_pick_head, null },
            .revert, .reverts_left => .{ .revert_head, null },
            .merge, .squash_merge => return null,
        };
        const path = try r.absolute(pathOf(f.paths, line) orelse return null);
        const file = if (inside) |name| try std.fs.path.join(r.arena, &.{ path, name }) else path;
        const text = Io.Dir.cwd().readFileAlloc(r.io, file, r.arena, .limited(4096)) catch |e| switch (e) {
            // No commit is picked while commits are left after one committed by hand.
            error.FileNotFound => return if (inside == null) .none else null,
            error.OutOfMemory => return error.OutOfMemory,
            else => return null,
        };
        const said = std.mem.trim(u8, text, " \t\r\n");
        if (inside == null) return if (said.len == 0) null else .{ .commit = said };
        return .{ .step = std.fmt.parseInt(u32, said, 10) catch return null };
    }
};

/// Where what waits stands in its series
/// (docs/adr/index.md#0187).
pub const Place = union(enum) {
    /// The number of the step it waits at: of the patch of a `git am` or a rebase that applies
    /// patches, `rebase-apply/next`, or of the step of a rebase by git's sequencer,
    /// `rebase-merge/msgnum`.
    step: u32,
    /// The commit a cherry-pick or a revert picks, as `CHERRY_PICK_HEAD` or `REVERT_HEAD` names it.
    commit: []const u8,
    /// A cherry-pick or a revert with commits left after one committed by hand, or after a hard
    /// reset, picks none: the place is before any commit picked.
    none,

    /// Whether `now`, read once a command failed, is past `then`, read before it: a greater step,
    /// or a commit picked other than the one before, or than none.
    pub fn past(now: Place, then: Place) bool {
        return switch (now) {
            .step => |n| switch (then) {
                .step => |was| n > was,
                else => false,
            },
            .commit => |sha| switch (then) {
                .commit => |was| !std.mem.eql(u8, sha, was),
                .none => true,
                .step => false,
            },
            .none => false,
        };
    }
};

/// What waits to be continued; `text` is what `operation_args` printed, the
/// paths of what git keeps for it.
fn waitingAt(r: *Run, text: []const u8) git.Error!?Waiting {
    const kept = [_]struct { Waiting, PathLine }{
        .{ .rebase_merge, .rebase_merge },
        .{ .rebase_apply, .rebase_apply },
        .{ .cherry_pick, .cherry_pick_head },
        .{ .merge, .merge_head },
        .{ .revert, .revert_head },
        .{ .squash_merge, .squash_msg },
    };
    for (kept) |of| {
        const kind, const line = of;
        const absolute = try r.absolute(pathOf(text, line) orelse return null);
        Io.Dir.accessAbsolute(r.io, absolute, .{}) catch continue;
        // git marks the folder of a `git am` as its own with the file `applying`.
        if (kind == .rebase_apply) {
            const applying = try std.fs.path.join(r.arena, &.{ absolute, "applying" });
            if (Io.Dir.accessAbsolute(r.io, applying, .{})) |_| return .am else |_| {}
        }
        if (kind == .rebase_merge and try stoppedToEdit(r, absolute)) return .rebase_edit;
        return kind;
    }
    // The list of the commits a cherry-pick or a revert of several has left, the one that
    // stopped first. git removes it once none is left.
    const todo_file = try r.absolute(pathOf(text, .sequencer_todo) orelse return null);
    const todo = Io.Dir.cwd().readFileAlloc(r.io, todo_file, r.arena, .limited(16 * 1024 * 1024)) catch return null;
    return sequencerKind(todo);
}

/// Whether the rebase whose folder `rebase-merge` is at `folder` stopped at an `edit` step to
/// wait for its commit to be changed: git wrote `amend`, and the last step of `done` is an `edit`.
fn stoppedToEdit(r: *Run, folder: []const u8) Allocator.Error!bool {
    const amend = try std.fs.path.join(r.arena, &.{ folder, "amend" });
    Io.Dir.accessAbsolute(r.io, amend, .{}) catch return false;
    const done_file = try std.fs.path.join(r.arena, &.{ folder, "done" });
    const done = Io.Dir.cwd().readFileAlloc(r.io, done_file, r.arena, .limited(16 * 1024 * 1024)) catch return false;
    return lastStepEdits(done);
}

/// Whether the last step of `done`, the steps a rebase by git's sequencer has done, is an
/// `edit`. git writes each step there with its command in full.
pub fn lastStepEdits(done: []const u8) bool {
    var lines = std.mem.splitBackwardsAny(u8, done, "\r\n");
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len == 0 or line[0] == '#') continue;
        const end = std.mem.findAny(u8, line, " \t") orelse line.len;
        return std.mem.eql(u8, line[0..end], "edit");
    }
    return false;
}

/// When git last wrote `FETCH_HEAD`, whose path is `path`, in seconds since 1970-01-01 00:00 UTC:
/// the time of the last fetch, by GitDesk or outside it. Null where there is no such file, or it
/// can't be read.
fn lastFetched(r: *Run, path: ?[]const u8) Allocator.Error!?i64 {
    const stat = Io.Dir.cwd().statFile(r.io, try r.absolute(path orelse return null), .{}) catch return null;
    return stat.mtime.toSeconds();
}

/// What the list of git's sequencer, `todo`, does: its first step picks or
/// reverts. An empty list has nothing left.
pub fn sequencerKind(todo: []const u8) ?Waiting {
    var lines = std.mem.tokenizeAny(u8, todo, "\r\n");
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len == 0 or line[0] == '#') continue;
        const end = std.mem.findAny(u8, line, " \t") orelse line.len;
        const word = line[0..end];
        if (std.mem.eql(u8, word, "pick") or std.mem.eql(u8, word, "p")) return .picks_left;
        if (std.mem.eql(u8, word, "revert")) return .reverts_left;
        return null;
    }
    return null;
}

// ---- commits: git log ----

/// How many commits the history of HEAD had at the last read of each working tree, which the next
/// read answers without counting them again while HEAD is the same commit and the repository's
/// history is cut where it was: a shallow clone that fetched more of it has more at the same HEAD.
/// The executors share it (`Shared`), and it holds one count for each working tree read.
pub const Totals = struct {
    gpa: Allocator,
    /// Guards `counts`.
    mutex: Io.Mutex = .init,
    /// By the path of the working tree, which the map owns, as `head` of each.
    counts: std.StringHashMapUnmanaged(Total) = .empty,

    /// The commits of the history of `head`, a sha, while git cuts it at `cut`.
    pub const Total = struct { head: []const u8, cut: ?Cut, total: u32 };

    /// Where a shallow clone cuts its history, as its file `shallow` stands: null without one.
    pub const Cut = struct { mtime: i96, size: u64 };

    pub fn init(gpa: Allocator) Totals {
        return .{ .gpa = gpa };
    }

    pub fn deinit(totals: *Totals) void {
        var entries = totals.counts.iterator();
        while (entries.next()) |entry| {
            totals.gpa.free(entry.key_ptr.*);
            totals.gpa.free(entry.value_ptr.head);
        }
        totals.counts.deinit(totals.gpa);
        totals.* = undefined;
    }

    /// The count of the working tree `worktree` where it was last read at `head`, cut at `cut_at`.
    pub fn get(totals: *Totals, io: Io, worktree: []const u8, head: []const u8, cut_at: ?Cut) ?u32 {
        totals.mutex.lockUncancelable(io);
        defer totals.mutex.unlock(io);
        const held = totals.counts.get(worktree) orelse return null;
        if (!std.mem.eql(u8, held.head, head) or !std.meta.eql(held.cut, cut_at)) return null;
        return held.total;
    }

    /// The working tree `worktree` was read at `head`, cut at `cut_at`, with `total` commits.
    pub fn put(
        totals: *Totals,
        io: Io,
        worktree: []const u8,
        head: []const u8,
        cut_at: ?Cut,
        total: u32,
    ) Allocator.Error!void {
        totals.mutex.lockUncancelable(io);
        defer totals.mutex.unlock(io);
        const own_head = try totals.gpa.dupe(u8, head);
        errdefer totals.gpa.free(own_head);
        const entry = try totals.counts.getOrPut(totals.gpa, worktree);
        if (entry.found_existing) {
            totals.gpa.free(entry.value_ptr.head);
        } else {
            entry.key_ptr.* = totals.gpa.dupe(u8, worktree) catch |e| {
                totals.counts.removeByPtr(entry.key_ptr);
                return e;
            };
        }
        entry.value_ptr.* = .{ .head = own_head, .cut = cut_at, .total = total };
    }
};

/// Where the history of the repository is cut, as its file `shallow` at `path` stands: null for a
/// repository with all of it, or where the file can't be read.
fn cutAt(r: *Run, path: ?[]const u8) Allocator.Error!?Totals.Cut {
    const stat = Io.Dir.cwd().statFile(r.io, try r.absolute(path orelse return null), .{}) catch return null;
    return .{ .mtime = stat.mtime.nanoseconds, .size = stat.size };
}

/// A page of the history of a commit, newest first, and how many commits it has.
pub const History = struct {
    total: u32,
    commits: []const t.CommitInfo,

    /// A record of `fields` fields for each commit, each ended by NUL with `-z`: no message can
    /// hold one. The parents are their shas with a space between them. The date is raw, the
    /// seconds and the time zone.
    pub const format = "--format=" ++ fields_format;
    /// The fields of `format` without the option: a command may put a field of its own in front.
    pub const fields_format = "%H%x00%P%x00%an%x00%ae%x00%ad%x00%s%x00%D%x00%b";
    const fields = 8;
    /// The refs `%D` names, by their full names: the tags, which are all it is read for. Named,
    /// they are shown whatever `log.excludeDecoration` of git's config leaves out.
    pub const decorations = [_][]const u8{ "--decorate=full", "--decorate-refs=refs/tags/" };

    /// `limit` commits of the history of `tip` after its first `offset`:
    /// `HEAD`, or the sha of a commit, which git reads as itself whatever HEAD
    /// is. Null for a branch without a commit, which has none. Without a
    /// branch of a remote, every commit is unpushed. The count and the page are
    /// read at the same time; then which commits of the page a remote holds.
    /// `known` is the count where it is known, and then not counted again.
    pub fn read(
        r: *Run,
        tip: ?[]const u8,
        has_remote_refs: bool,
        offset: u32,
        limit: u32,
        known: ?u32,
    ) git.Error!History {
        const from = tip orelse return .{ .total = 0, .commits = &.{} };
        const a = r.arena;
        const io = r.io;
        const log_args = [_][]const u8{ "log", "-z", format, "--date=raw" } ++ decorations ++ [_][]const u8{
            "--no-color",                         "--no-show-signature",
            try a.print("--skip={d}", .{offset}), try a.print("--max-count={d}", .{limit}),
            "--end-of-options",                   from,
            "--",
        };
        const count_args = [_][]const u8{ "rev-list", "--count", "--end-of-options", from, "--" };
        // Every command is awaited before a failure returns: each uses the arena of the work.
        var count_read = if (known == null) io.async(Run.outBeside, .{ r.*, &count_args }) else null;
        var log_read = if (limit != 0) io.async(Run.outBeside, .{ r.*, &log_args }) else null;
        const count_out: ?git.Beside([]const u8) = if (count_read) |*f| f.await(io) else null;
        const log_out: ?git.Beside([]const u8) = if (log_read) |*f| f.await(io) else null;

        const total = if (count_out) |out| counted: {
            const counted = std.mem.trimEnd(u8, try out.take(r), "\r\n");
            break :counted std.fmt.parseInt(u32, counted, 10) catch 0;
        } else known.?;
        const out = log_out orelse return .{ .total = total, .commits = &.{} };
        const page = try parseLog(a, try out.take(r));
        if (has_remote_refs and page.len != 0) try markPushed(r, page);
        return .{ .total = total, .commits = page };
    }

    /// Marks the commits of `commits` that a branch of a remote holds as
    /// pushed. `git name-rev` names a commit after a branch of a remote it is
    /// reachable from, and walks only the commits newer than the oldest one
    /// it is asked about, so the cost grows with the page and not with the
    /// commits that are unpushed.
    fn markPushed(r: *Run, commits: []t.CommitInfo) git.Error!void {
        const a = r.arena;
        const args = try a.alloc([]const u8, commits.len + 2);
        args[0] = "name-rev";
        args[1] = "--refs=refs/remotes/*";
        for (commits, args[2..]) |commit, *arg| arg.* = commit.sha;
        var named: std.StringHashMapUnmanaged(void) = .empty;
        var lines = std.mem.tokenizeAny(u8, try r.out(args), "\r\n");
        while (lines.next()) |line| {
            const sha, const name = parseNamed(line) orelse continue;
            if (!std.mem.eql(u8, name, "undefined")) try named.put(a, sha, {});
        }
        for (commits) |*commit| commit.pushed = named.contains(commit.sha);
    }
};

/// A line of `git name-rev <sha>…`: the sha, and the name of the commit, `undefined` if it has none.
fn parseNamed(line: []const u8) ?struct { []const u8, []const u8 } {
    const space = std.mem.findScalar(u8, line, ' ') orelse return null;
    return .{ line[0..space], std.mem.trim(u8, line[space + 1 ..], " ") };
}

/// Reads the output of `git log -z --date=raw --decorate=full` with
/// `History.format`: a record per commit of its sha, its parents, its author's
/// name, email and date, its summary, the refs that point to it and its
/// description. A commit of more than one parent is a merge. The tags are
/// sorted by name; `pushed` is left false.
pub fn parseLog(a: Allocator, text: []const u8) Allocator.Error![]t.CommitInfo {
    var commits: std.ArrayList(t.CommitInfo) = .empty;
    var fields = std.mem.splitScalar(u8, text, 0);
    while (true) {
        var record: [History.fields][]const u8 = undefined;
        for (&record) |*field| field.* = fields.next() orelse return commits.items;
        const sha, const parents, const name, const email, const date, const summary, const refs, const body = record;
        if (sha.len == 0) continue;
        var tags: std.ArrayList([]const u8) = .empty;
        var names = std.mem.tokenizeSequence(u8, refs, ", ");
        while (names.next()) |ref| if (cut(ref, "tag: refs/tags/")) |tag| try tags.append(a, tag);
        std.mem.sort([]const u8, tags.items, {}, before);
        const description = std.mem.trimEnd(u8, body, "\r\n");
        try commits.append(a, .{
            .sha = sha,
            .summary = summary,
            .pushed = false,
            .tags = tags.items,
            .author = authorOf(name, email, date),
            .description = if (description.len != 0) description else null,
            .merge = std.mem.findScalar(u8, std.mem.trim(u8, parents, " "), ' ') != null,
        });
    }
}

/// The author of a commit from its name, email and raw date, `1700000000 -0330`; null for a date
/// that is not one.
fn authorOf(name: []const u8, email: []const u8, date: []const u8) ?t.Author {
    const space = std.mem.findScalar(u8, date, ' ') orelse return null;
    const time = std.fmt.parseInt(i64, date[0..space], 10) catch return null;
    const zone = date[space + 1 ..];
    if (zone.len != 5) return null;
    for (zone[1..]) |c| if (!std.ascii.isDigit(c)) return null;
    const sign: i16 = switch (zone[0]) {
        '+' => 1,
        '-' => -1,
        else => return null,
    };
    const hours: i16 = (zone[1] - '0') * 10 + (zone[2] - '0');
    const minutes: i16 = (zone[3] - '0') * 10 + (zone[4] - '0');
    return .{ .name = name, .email = email, .time = time, .offset = sign * (hours * 60 + minutes) };
}

fn before(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

// ---- tests ----

const expect = std.testing.expect;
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
    try expect(!tree.unborn);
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

test "the files resolved are listed once each, but those conflicted again" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const object = "0123456789012345678901234567890123456789";
    const text = "100644 " ++ object ++ " 1\ta b.txt\x00100644 " ++ object ++ " 2\ta b.txt\x00" ++
        "100644 " ++ object ++ " 3\ta b.txt\x00100644 " ++ object ++ " 1\tagain.txt\x00" ++
        "100644 " ++ object ++ " 2\tagain.txt\x00100644 " ++ object ++ " 1\tsrc/gone.txt\x00" ++
        "100644 " ++ object ++ " 3\tsrc/gone.txt\x00";
    const conflicted: []const t.Conflict = &.{.{ .path = "again.txt", .head = .modified, .incoming = .deleted }};
    const paths = try parseResolved(arena.allocator(), text, conflicted);
    try expectEqual(2, paths.len);
    try expectEqualStrings("a b.txt", paths[0]);
    try expectEqualStrings("src/gone.txt", paths[1]);
    try expectEqual(0, (try parseResolved(arena.allocator(), "", &.{})).len);
}

test "a branch without a commit is unborn, and a clean tree has no changes" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const tree = try parseStatus(arena.allocator(), "# branch.oid (initial)\x00# branch.head main\x00");
    try expect(tree.unborn);
    try expectEqualStrings("main", tree.head);
    try expectEqual(.{ 0, 0, 0, 0 }, .{ tree.ahead, tree.stashes, tree.changes.len, tree.conflicts.len });
}

test "the refs say which branches there are, which are published and which is the default" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "refs/heads/feature/x\x00\x00\x00\n" ++
        "refs/heads/local\x00\x00refs/heads/main\x00\n" ++
        "refs/heads/main\x00\x00refs/remotes/origin/main\x00[ahead 1]\n" ++
        "refs/heads/old\x00\x00refs/remotes/fork/old\x00[gone]\n" ++
        "refs/remotes/fork/HEAD\x00refs/remotes/fork/dev\x00\x00\n" ++
        "refs/remotes/origin/HEAD\x00refs/remotes/origin/trunk\x00\x00\n" ++
        "refs/remotes/origin/main\x00\x00\x00\n";
    const refs = try parseRefs(arena.allocator(), text);
    try expectEqual(4, refs.branches.len);
    try expectEqualStrings("feature/x", refs.branches[0]);
    try expectEqual(2, refs.published.len);
    try expectEqualStrings("main", refs.published[1]);
    try expectEqualStrings("trunk", refs.default.?);
    try expect(refs.has_remote_refs);

    // The remote of a branch is the one its config names, the last if it names several, else
    // origin, else the first there is.
    const configured = "branch.old.remote\nup\x00branch.old.remote\nfork\x00branch.local.remote\n.\x00" ++
        "branch.a.b.remote\nup\x00branch.Main.remote\nup\x00";
    try expectEqualStrings("fork", remoteNameOf(configured, "old", "fork\norigin\nup\n").?);
    try expectEqualStrings("up", remoteNameOf(configured, "a.b", "fork\norigin\nup\n").?);
    try expectEqualStrings("origin", remoteNameOf(configured, "local", "fork\norigin\n").?);
    try expectEqualStrings("origin", remoteNameOf(configured, "main", "fork\norigin\n").?);
    try expectEqualStrings("origin", remoteNameOf(configured, null, "fork\norigin\n").?);
    try expectEqualStrings("fork", remoteNameOf("", "feature/x", "fork\n").?);
    try expectEqual(null, remoteNameOf(configured, "old", ""));

    const local = try parseRefs(arena.allocator(), "refs/heads/main\x00\x00\x00\n");
    try expectEqual(null, local.default);
    try expect(!local.has_remote_refs);
}

test "the counts of ahead-behind are of the branches asked, theirs second, with the tip git counted" {
    var counts = [_]t.BranchCount{
        .{ .branch = "a", .tip = "a1" },
        .{ .branch = "b", .tip = "b1", .counts = .{ .ahead = 0, .behind = 0 } },
        .{ .branch = "c", .tip = "c1" },
        .{ .branch = "d", .tip = "d1" },
    };
    // `b` is not asked about, `d` git can't count, and `c` moved since its tip was read.
    const text = "refs/heads/a\x00a1\x003 1\n" ++ "refs/heads/c\x00c2\x000 2\n" ++ "refs/heads/d\x00d1\x00\n";
    readAheadBehind(text, &counts, &.{ 0, 2, 3 });
    try expectEqual(t.AheadBehind{ .ahead = 1, .behind = 3 }, counts[0].counts.?);
    try expectEqual(t.AheadBehind{ .ahead = 0, .behind = 0 }, counts[1].counts.?);
    try expectEqual(t.AheadBehind{ .ahead = 2, .behind = 0 }, counts[2].counts.?);
    try expectEqualStrings("c2", counts[2].tip);
    try expectEqual(null, counts[3].counts);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const refs = try parseRefs(arena.allocator(), "refs/heads/main\x00\x00\x00\x00f00d\n");
    try expectEqualStrings("f00d", refs.tips[0]);
}

test "a pull rebases as the branch's key, else pull.rebase, says, the last value of each, unless git stashes" {
    // The keys of the remotes are no rebase's; the branch's own key wins.
    const configured = "branch.main.remote\norigin\x00pull.rebase\ntrue\x00branch.main.rebase\nfalse\x00" ++
        "branch.topic.rebase\nmerges\x00branch.topic.rebase\ni\x00";
    try expectEqual(.merge, pullConfigOf(configured, "main").by);
    try expectEqual(.interactive, pullConfigOf(configured, "topic").by);
    try expectEqual(.rebase, pullConfigOf(configured, "other").by);
    try expect(pullConfigOf(configured, "other").refusesChanges());
    try expect(!pullConfigOf(configured, "main").refusesChanges());
    // A key set without a value is true; a branch named as a key's part is not that key's.
    try expectEqual(.rebase, pullConfigOf("pull.rebase\x00", "main").by);
    try expectEqual(.merge, pullConfigOf("branch.main.rebase.x.rebase\nfalse\x00", "main").by);
    try expectEqual(.merge, pullConfigOf("", "main").by);
    // git's rebase stashes the changes itself where rebase.autoStash is true.
    try expect(!pullConfigOf("pull.rebase\n1\x00rebase.autostash\x00", "main").refusesChanges());
    try expect(pullConfigOf("pull.rebase\n1\x00rebase.autostash\noff\x00", "main").refusesChanges());
}

test "the remotes' branches are cut by the longest remote, marked by its HEAD, and say who tracks them" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = "refs/heads/a\x00\x00refs/remotes/team/one/main\x00\n" ++
        "refs/heads/b\x00\x00refs/remotes/team/one/main\x00\n" ++
        "refs/heads/main\x00\x00refs/remotes/origin/main\x00\n" ++
        "refs/remotes/gone/x\x00\x00\x00\n" ++
        "refs/remotes/origin/HEAD\x00refs/remotes/origin/main\x00\x00\n" ++
        "refs/remotes/origin/feature/x\x00\x00\x00\n" ++
        "refs/remotes/origin/main\x00\x00\x00\n" ++
        "refs/remotes/team/main\x00\x00\x00\n" ++
        "refs/remotes/team/one/HEAD\x00refs/remotes/team/one/side\x00\x00\n" ++
        "refs/remotes/team/one/main\x00\x00\x00\n" ++
        "refs/remotes/team/one/side\x00\x00\x00\n";
    const refs = try parseRefs(a, text);
    const Want = struct { []const u8, []const u8, bool, ?[]const u8 };
    const wanted = [_]Want{
        .{ "origin", "feature/x", false, null },
        .{ "origin", "main", true, "main" },
        .{ "team", "main", false, null },
        .{ "team/one", "main", false, "a" },
        .{ "team/one", "side", true, null },
    };
    // `gone` is no remote `git remote` lists: its ref is left out.
    const listed = try remoteBranchesOf(a, refs, "origin\nteam\nteam/one\n", "main");
    try expectEqual(wanted.len, listed.len);
    for (wanted, listed) |want, got| {
        try expectEqualStrings(want[0], got.remote);
        try expectEqualStrings(want[1], got.branch);
        try expectEqual(want[2], got.head);
        if (want[3]) |by| try expectEqualStrings(by, got.trackedBy.?) else try expectEqual(null, got.trackedBy);
    }
    // The current branch tracks it before the first by name.
    const on_b = try remoteBranchesOf(a, refs, "origin\nteam\nteam/one\n", "b");
    try expectEqualStrings("b", on_b[3].trackedBy.?);
    // Without `team/one`, its refs are `team`'s.
    const one_less = try remoteBranchesOf(a, refs, "origin\nteam\n", null);
    try expectEqualStrings("one/main", one_less[3].branch);
    try expectEqual(0, (try remoteBranchesOf(a, refs, "", null)).len);
}

test "the list of git's sequencer picks or reverts, and an empty one has nothing left" {
    try expectEqual(.picks_left, sequencerKind("pick 97d3840 t2\npick 9419577 t3\n").?);
    try expectEqual(.reverts_left, sequencerKind("# left\n\nrevert 393e68d c2\r\n").?);
    try expectEqual(t.Operation.cherryPick, sequencerKind("p 97d3840 t2\n").?.operation());
    try expectEqual(null, sequencerKind(""));
    try expectEqual(null, sequencerKind("exec make\n"));
}

test "a place is past another by a greater step, or by another commit picked" {
    const one: Place = .{ .step = 1 };
    const two: Place = .{ .step = 2 };
    try expect(two.past(one));
    try expect(!one.past(one) and !one.past(two));
    const first: Place = .{ .commit = "97d3840" };
    const second: Place = .{ .commit = "9419577" };
    try expect(second.past(first) and second.past(.none));
    try expect(!first.past(first));
    const none: Place = .none;
    try expect(!none.past(first) and !none.past(.none));
    try expect(!first.past(one) and !two.past(first));
}

test "a rebase stopped to edit where the last step it did is an edit" {
    try expect(lastStepEdits("pick 97d3840 # t2\nedit 9419577 # t3\n"));
    try expect(lastStepEdits("edit 9419577 # t3\n\n"));
    try expect(!lastStepEdits("edit 97d3840 # t2\npick 9419577 # t3\n"));
    try expect(!lastStepEdits("pick 97d3840 # t2\nbreak\n"));
    try expect(!lastStepEdits(""));
    try expectEqual(t.Operation.rebase, Waiting.rebase_edit.operation());
    try expectEqual(t.Operation.am, Waiting.am.operation());
}

test "name-rev names a commit after a branch of a remote, or calls it undefined" {
    const sha, const name = parseNamed("abc remotes/origin/main~2").?;
    try expectEqualStrings("abc", sha);
    try expectEqualStrings("remotes/origin/main~2", name);
    try expectEqualStrings("undefined", parseNamed("def undefined").?[1]);
    try expectEqual(null, parseNamed("ghi"));
}

test "a log record has a sha, an author, a summary, the tags and the description of the commit" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "abc\x00def 012\x00Zoë\x00z@example.com\x001700000000 -0330\x00Fix, the: thing\x00" ++
        "HEAD -> refs/heads/main, tag: refs/tags/v1.0, tag: refs/tags/v1, refs/remotes/origin/main\x00" ++
        "One\x1f\x1e\n\nTwo\n\n\x00" ++
        "def\x00\x00Ada\x00ada@example.com\x001700000000 +0100\x00\x00\x00\x00";
    const commits = try parseLog(arena.allocator(), text);
    try expectEqual(2, commits.len);
    try expectEqualStrings("abc", commits[0].sha);
    try expect(commits[0].merge); // two parents
    try expect(!commits[1].merge); // a first commit has none
    try expectEqualStrings("Fix, the: thing", commits[0].summary);
    try expectEqual(2, commits[0].tags.len);
    try expectEqualStrings("v1.0", commits[0].tags[1]);
    const author = commits[0].author.?;
    try expectEqualStrings("Zoë", author.name);
    try expectEqualStrings("z@example.com", author.email);
    try expectEqual(.{ 1700000000, -210 }, .{ author.time, author.offset });
    try expectEqualStrings("One\x1f\x1e\n\nTwo", commits[0].description.?);
    try expectEqualStrings("", commits[1].summary);
    try expectEqual(0, commits[1].tags.len);
    try expectEqual(60, commits[1].author.?.offset);
    try expectEqual(null, commits[1].description);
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

test "a date that is not raw has no author" {
    try expectEqual(null, authorOf("a", "e", "yesterday"));
    try expectEqual(null, authorOf("a", "e", "1700000000 +01:00"));
    try expectEqual(0, authorOf("a", "e", "0 +0000").?.offset);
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
