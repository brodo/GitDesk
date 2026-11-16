//! The status snapshot of a repository: what `Git.Status` reads after the
//! commands of an operation (docs/architecture.md, section 2). It is read
//! with a handful of git commands whose output is made for programs, and
//! numbered by the executors. The commands that don't need each other's
//! output run at the same time: four, then the count and the first page of
//! the history, then the one that says which commits of the page are pushed.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const gitdesk = @import("gitdesk_machine");
const git = @import("git.zig");
const t = gitdesk.types;
const Run = git.Run;

/// What a detached HEAD is called as a branch: a name git reads as the commit.
pub const detached = "HEAD";

// A status takes no lock of the index from a command beside it: git runs with
// `GIT_OPTIONAL_LOCKS=0` (git.zig), so it refreshes the index without writing it.
const status_args = [_][]const u8{
    "status",       "--porcelain=v2", "-z",                    "--branch",
    "--show-stash", "--no-renames",   "--untracked-files=all",
};
const refs_args = [_][]const u8{
    "for-each-ref",
    "--format=%(refname)%00%(symref)%00%(upstream:short)%00%(upstream:track)",
    "refs/heads",
    "refs/remotes",
};
const remote_args = [_][]const u8{"remote"};

/// A fresh snapshot of the repository `r` runs in, numbered `version`, with
/// the first `first_page` commits. `repository` is the path that identifies it.
pub fn snapshot(r: *Run, version: u64, repository: []const u8, first_page: u32) git.Error!t.Status {
    const a = r.arena;
    const io = r.io;
    // Every command is awaited before a failure returns: each uses the arena of the work.
    var tree_read = io.async(Run.outAlone, .{ r.*, &status_args });
    var refs_read = io.async(Run.outAlone, .{ r.*, &refs_args });
    var remotes_read = io.async(Run.outAlone, .{ r.*, &remote_args });
    var paths_read = io.async(Run.outAlone, .{ r.*, &operation_args });
    const tree_out = tree_read.await(io);
    const refs_out = refs_read.await(io);
    const remotes_out = remotes_read.await(io);
    const paths_out = paths_read.await(io);

    const tree = try parseStatus(a, try tree_out.take(r));
    const refs = try parseRefs(a, try refs_out.take(r));
    const remotes = try remotes_out.take(r);
    const kept = try waitingAt(r, try paths_out.take(r));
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
    const history = try History.read(r, if (tree.unborn) null else "HEAD", refs.has_remote_refs, 0, first_page);
    return .{
        .version = version,
        .repository = repository,
        .branch = branch,
        .defaultBranch = refs.default orelse localDefault(branches, if (is_detached) null else branch),
        .branches = branches,
        .published = refs.published,
        .remote = std.mem.trim(u8, remotes, " \r\n").len != 0,
        .ahead = tree.ahead,
        .behind = tree.behind,
        // Which tags the remote lacks is known only by asking it.
        .unpushedTags = 0,
        .changes = tree.changes,
        .stash = tree.stashes != 0,
        .operation = in_progress,
        .conflicts = tree.conflicts,
        .commits = history.commits,
        .totalCommits = history.total,
    };
}

/// The default branch of the repository `r` runs in, as a snapshot names it.
/// `current` is the current branch, null when HEAD is detached.
pub fn defaultBranch(r: *Run, current: ?[]const u8) git.Error![]const u8 {
    const refs = try parseRefs(r.arena, try r.out(&refs_args));
    return refs.default orelse localDefault(refs.branches, current);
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
    /// The branch has no commit yet.
    unborn: bool = false,
    ahead: u32 = 0,
    behind: u32 = 0,
    stashes: u32 = 0,
    changes: []const t.Change = &.{},
    conflicts: []const []const u8 = &.{},
};

/// Reads the output of `git status --porcelain=v2 -z --branch --show-stash`.
/// A line it doesn't know is skipped, as the format asks of its readers.
pub fn parseStatus(a: Allocator, text: []const u8) Allocator.Error!Tree {
    var tree: Tree = .{};
    var changes: std.ArrayList(t.Change) = .empty;
    var conflicts: std.ArrayList([]const u8) = .empty;
    var entries = std.mem.splitScalar(u8, text, 0);
    while (entries.next()) |entry| {
        if (entry.len < 2) continue;
        switch (entry[0]) {
            '#' => {
                var words = std.mem.tokenizeScalar(u8, entry[2..], ' ');
                const name = words.next() orelse continue;
                if (std.mem.eql(u8, name, "branch.oid")) {
                    tree.unborn = std.mem.eql(u8, words.rest(), "(initial)");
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
            '2' => {
                const was = entries.next();
                const path = after(entry, 9) orelse continue;
                if (entry[2] == 'R' or entry[3] == 'R') if (was) |old| if (old.len != 0) {
                    try changes.append(a, .{ .path = old, .kind = .deleted });
                };
                try changes.append(a, .{ .path = path, .kind = .new });
            },
            // A file with a conflict: `u XY sub m1 m2 m3 mW h1 h2 h3 path`.
            'u' => {
                const path = after(entry, 10) orelse continue;
                try conflicts.append(a, path);
                try changes.append(a, .{ .path = path, .kind = .modified });
            },
            '?' => try changes.append(a, .{ .path = entry[2..], .kind = .new }),
            else => {},
        }
    }
    tree.changes = changes.items;
    tree.conflicts = conflicts.items;
    return tree;
}

/// What is left of `entry` after `fields` fields: its path, which may hold spaces.
fn after(entry: []const u8, fields: usize) ?[]const u8 {
    var at: usize = 0;
    for (0..fields) |_| at = (std.mem.findScalarPos(u8, entry, at, ' ') orelse return null) + 1;
    return if (at < entry.len) entry[at..] else null;
}

/// The kind of a change from its state in the index, `x`, and in the working tree, `y`.
fn kindOf(x: u8, y: u8) t.ChangeKind {
    if (y == 'D' or (x == 'D' and y == '.')) return .deleted;
    if (x == 'A') return .new;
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
    /// The branches whose upstream exists.
    published: []const []const u8 = &.{},
    /// The branch the HEAD of a remote names, of `origin` if it has one.
    default: ?[]const u8 = null,
    /// Whether any branch of a remote is known.
    has_remote_refs: bool = false,
};

/// Reads the output of `git for-each-ref` with the format
/// `%(refname)%00%(symref)%00%(upstream:short)%00%(upstream:track)`.
pub fn parseRefs(a: Allocator, text: []const u8) Allocator.Error!Refs {
    var refs: Refs = .{};
    var branches: std.ArrayList([]const u8) = .empty;
    var published: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, 0);
        const name = fields.next() orelse continue;
        const symref = fields.next() orelse "";
        const upstream = fields.next() orelse "";
        const track = fields.next() orelse "";
        if (cut(name, "refs/heads/")) |branch| {
            try branches.append(a, branch);
            if (upstream.len != 0 and !std.mem.eql(u8, track, "[gone]")) try published.append(a, branch);
        } else if (cut(name, "refs/remotes/")) |remote_ref| {
            refs.has_remote_refs = true;
            // `origin/HEAD` points to `refs/remotes/origin/main`.
            const slash = std.mem.findScalar(u8, remote_ref, '/') orelse continue;
            if (!std.mem.eql(u8, remote_ref[slash + 1 ..], "HEAD")) continue;
            const remote = remote_ref[0..slash];
            const target = cut(symref, "refs/remotes/") orelse continue;
            if (target.len <= remote.len + 1 or !std.mem.startsWith(u8, target, remote)) continue;
            if (refs.default == null or std.mem.eql(u8, remote, "origin")) refs.default = target[remote.len + 1 ..];
        }
    }
    refs.branches = branches.items;
    refs.published = published.items;
    return refs;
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
    /// `rebase-apply`: a rebase that applies patches, which stops at one that
    /// brings nothing.
    rebase_apply,
    /// `CHERRY_PICK_HEAD`: a commit is being picked.
    cherry_pick,
    /// `MERGE_HEAD`: a merge waits for its commit.
    merge,
    /// `REVERT_HEAD`: a commit is being reverted.
    revert,
    /// `SQUASH_MSG` and no `MERGE_HEAD`: a squash merge waits for its commit
    /// (docs/adr/0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md).
    squash_merge,
    /// `sequencer/todo` that picks: commits are left to pick after one that
    /// was committed by hand
    /// (docs/adr/0091-commits-are-picked-in-the-order-of-the-history-and-wait-while-some-are-left.md).
    picks_left,
    /// `sequencer/todo` that reverts: commits are left to revert.
    reverts_left,

    /// The operation a status names for it.
    pub fn operation(w: Waiting) t.Operation {
        return switch (w) {
            .rebase_merge, .rebase_apply => .rebase,
            .cherry_pick, .picks_left => .cherryPick,
            .merge, .squash_merge => .merge,
            .revert, .reverts_left => .revert,
        };
    }
};

/// The paths of the files and folders git keeps for what waits, in the order of `Waiting`'s
/// cases up to the sequencer's list, which is last.
const operation_args = [_][]const u8{
    "rev-parse",
    "--git-path",
    "rebase-merge",
    "--git-path",
    "rebase-apply",
    "--git-path",
    "CHERRY_PICK_HEAD",
    "--git-path",
    "MERGE_HEAD",
    "--git-path",
    "REVERT_HEAD",
    "--git-path",
    "SQUASH_MSG",
    "--git-path",
    "sequencer/todo",
};

/// What waits to be continued in the repository `r` runs in, if git keeps
/// anything.
pub fn waiting(r: *Run) git.Error!?Waiting {
    return waitingAt(r, try r.out(&operation_args));
}

/// What waits to be continued; `text` is what `operation_args` printed, the
/// paths of what git keeps for it.
fn waitingAt(r: *Run, text: []const u8) git.Error!?Waiting {
    const kinds = [_]Waiting{ .rebase_merge, .rebase_apply, .cherry_pick, .merge, .revert, .squash_merge };
    var paths = std.mem.tokenizeAny(u8, text, "\r\n");
    for (kinds) |kind| {
        const path = paths.next() orelse return null;
        if (Io.Dir.accessAbsolute(r.io, try absoluteIn(r, path), .{})) |_| return kind else |_| {}
    }
    const todo_path = paths.next() orelse return null;
    // The list of the commits a cherry-pick or a revert of several has left, the one that
    // stopped first. git removes it once none is left.
    const todo_file = try absoluteIn(r, todo_path);
    const todo = Io.Dir.cwd().readFileAlloc(r.io, todo_file, r.arena, .limited(16 * 1024 * 1024)) catch return null;
    return sequencerKind(todo);
}

fn absoluteIn(r: *Run, path: []const u8) Allocator.Error![]const u8 {
    return if (std.fs.path.isAbsolute(path)) path else std.fs.path.join(r.arena, &.{ r.cwd, path });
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

/// A page of the history of a commit, newest first, and how many commits it has.
pub const History = struct {
    total: u32,
    commits: []const t.CommitInfo,

    const format = "--format=%H%x1f%s%x1f%D%x1e";

    /// `limit` commits of the history of `tip` after its first `offset`:
    /// `HEAD`, or the sha of a commit, which git reads as itself whatever HEAD
    /// is. Null for a branch without a commit, which has none. Without a
    /// branch of a remote, every commit is unpushed. The count and the page are
    /// read at the same time; then which commits of the page a remote holds.
    pub fn read(r: *Run, tip: ?[]const u8, has_remote_refs: bool, offset: u32, limit: u32) git.Error!History {
        const from = tip orelse return .{ .total = 0, .commits = &.{} };
        const a = r.arena;
        const io = r.io;
        const log_args = [_][]const u8{
            "log",                                format,                                   "--decorate=full",
            try a.print("--skip={d}", .{offset}), try a.print("--max-count={d}", .{limit}), "--end-of-options",
            from,                                 "--",
        };
        const count_args = [_][]const u8{ "rev-list", "--count", "--end-of-options", from, "--" };
        // Every command is awaited before a failure returns: each uses the arena of the work.
        var count_read = io.async(Run.outAlone, .{ r.*, &count_args });
        var log_read = if (limit != 0) io.async(Run.outAlone, .{ r.*, &log_args }) else null;
        const count_out = count_read.await(io);
        const log_out: ?Run.Alone = if (log_read) |*f| f.await(io) else null;

        const counted = std.mem.trimEnd(u8, try count_out.take(r), "\r\n");
        const total = std.fmt.parseInt(u32, counted, 10) catch 0;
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

/// Reads the output of `git log` with `History.format` and
/// `--decorate=full`: a record per commit of its sha, its summary and the
/// refs that point to it. The tags are sorted by name; `pushed` is left false.
pub fn parseLog(a: Allocator, text: []const u8) Allocator.Error![]t.CommitInfo {
    var commits: std.ArrayList(t.CommitInfo) = .empty;
    var records = std.mem.splitScalar(u8, text, 0x1e);
    while (records.next()) |raw| {
        const record = std.mem.trimStart(u8, raw, "\r\n");
        if (record.len == 0) continue;
        var fields = std.mem.splitScalar(u8, record, 0x1f);
        const sha = fields.next() orelse continue;
        const summary = fields.next() orelse "";
        var tags: std.ArrayList([]const u8) = .empty;
        var names = std.mem.tokenizeSequence(u8, fields.next() orelse "", ", ");
        while (names.next()) |name| if (cut(name, "tag: refs/tags/")) |tag| try tags.append(a, tag);
        if (sha.len == 0) continue;
        std.mem.sort([]const u8, tags.items, {}, before);
        try commits.append(a, .{ .sha = sha, .summary = summary, .pushed = false, .tags = tags.items });
    }
    return commits.items;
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
        .{ .path = "new file.txt", .kind = .new },
        .{ .path = "gone.txt", .kind = .deleted },
        .{ .path = "staged gone.txt", .kind = .deleted },
        .{ .path = "before.txt", .kind = .deleted },
        .{ .path = "after.txt", .kind = .new },
        .{ .path = "both.txt", .kind = .modified },
        .{ .path = "notes/to do.txt", .kind = .new },
    };
    try expectEqual(expected.len, tree.changes.len);
    for (expected, tree.changes) |want, got| {
        try expectEqualStrings(want.path, got.path);
        try expectEqual(want.kind, got.kind);
    }
    try expectEqual(1, tree.conflicts.len);
    try expectEqualStrings("both.txt", tree.conflicts[0]);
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
        "refs/heads/main\x00\x00origin/main\x00[ahead 1]\n" ++
        "refs/heads/old\x00\x00origin/old\x00[gone]\n" ++
        "refs/remotes/fork/HEAD\x00refs/remotes/fork/dev\x00\x00\n" ++
        "refs/remotes/origin/HEAD\x00refs/remotes/origin/trunk\x00\x00\n" ++
        "refs/remotes/origin/main\x00\x00\x00\n";
    const refs = try parseRefs(arena.allocator(), text);
    try expectEqual(3, refs.branches.len);
    try expectEqualStrings("feature/x", refs.branches[0]);
    try expectEqual(1, refs.published.len);
    try expectEqualStrings("main", refs.published[0]);
    try expectEqualStrings("trunk", refs.default.?);
    try expect(refs.has_remote_refs);

    const local = try parseRefs(arena.allocator(), "refs/heads/main\x00\x00\x00\n");
    try expectEqual(null, local.default);
    try expect(!local.has_remote_refs);
}

test "the list of git's sequencer picks or reverts, and an empty one has nothing left" {
    try expectEqual(.picks_left, sequencerKind("pick 97d3840 t2\npick 9419577 t3\n").?);
    try expectEqual(.reverts_left, sequencerKind("# left\n\nrevert 393e68d c2\r\n").?);
    try expectEqual(t.Operation.cherryPick, sequencerKind("p 97d3840 t2\n").?.operation());
    try expectEqual(null, sequencerKind(""));
    try expectEqual(null, sequencerKind("exec make\n"));
}

test "name-rev names a commit after a branch of a remote, or calls it undefined" {
    const sha, const name = parseNamed("abc remotes/origin/main~2").?;
    try expectEqualStrings("abc", sha);
    try expectEqualStrings("remotes/origin/main~2", name);
    try expectEqualStrings("undefined", parseNamed("def undefined").?[1]);
    try expectEqual(null, parseNamed("ghi"));
}

test "a log record has a sha, a summary and the tags of the commit" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "abc\x1fFix, the: thing\x1f" ++
        "HEAD -> refs/heads/main, tag: refs/tags/v1.0, tag: refs/tags/v1, refs/remotes/origin/main\x1e\n" ++
        "def\x1f\x1f\x1e\n";
    const commits = try parseLog(arena.allocator(), text);
    try expectEqual(2, commits.len);
    try expectEqualStrings("abc", commits[0].sha);
    try expectEqualStrings("Fix, the: thing", commits[0].summary);
    try expectEqual(2, commits[0].tags.len);
    try expectEqualStrings("v1.0", commits[0].tags[1]);
    try expectEqualStrings("", commits[1].summary);
    try expectEqual(0, commits[1].tags.len);
}
