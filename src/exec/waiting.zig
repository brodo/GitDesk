//! What waits in a repository, as git keeps it: the operation that waits to be continued and
//! where it stands, read from the files and folders of the git folder that one
//! `git rev-parse --git-path` names; the patch a `git am` or a rebase that applies patches stopped
//! at, the branch a rebase rebases and the one a merge brings; the files resolved while
//! something waits; and the conflicts the markers of each conflicted file mark
//! (docs/architecture-executors.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const gitdesk = @import("gitdesk_machine");
const git = @import("git.zig");
const refs_of = @import("refs.zig");
const t = gitdesk.types;
const Run = git.Run;
const cut = refs_of.cut;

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
pub const operation_args = args: {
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
pub fn waitingAt(r: *Run, text: []const u8) git.Error!?Waiting {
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

// ---- a patch a `git am` or a rebase that applies patches stopped at ----

/// Whether the index holds what HEAD has: no file conflicted, and nothing added to commit. git
/// answers with its exit code.
pub const index_is_head_args = [_][]const u8{ "diff-index", "--cached", "--quiet", "HEAD", "--" };

/// The subject of the patch a `git am` or a rebase that applies patches stopped at, the one git
/// would commit it with, which for a rebase is the subject of the commit picked: the first line
/// of `final-commit` in `rebase-apply`, whose path `paths` names, what `operation_args` printed.
/// Null where it can't be read, or is empty.
pub fn patchSubject(r: *Run, paths: []const u8) Allocator.Error!?[]const u8 {
    const folder = try r.absolute(pathOf(paths, .rebase_apply) orelse return null);
    const file = try std.fs.path.join(r.arena, &.{ folder, "final-commit" });
    const message = Io.Dir.cwd().readFileAlloc(r.io, file, r.arena, .limited(16 * 1024 * 1024)) catch return null;
    const first = std.mem.trimEnd(u8, message[0 .. std.mem.findScalar(u8, message, '\n') orelse message.len], "\r");
    return if (first.len == 0) null else first;
}

// ---- the branches the sides of a conflict are named by ----

/// The local branches whose tip is the commit a merge that waits brings, a full ref a line.
pub const merged_branches_args = [_][]const u8{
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
pub fn rebasedBranch(r: *Run, paths: []const u8, w: Waiting) Allocator.Error!?[]const u8 {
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

// ---- the files resolved: git ls-files --resolve-undo -z ----

/// The conflicts git holds of the files resolved, which `git update-index --unresolve` makes again
/// (docs/adr/index.md#0173).
pub const resolve_undo_args = [_][]const u8{ "ls-files", "--resolve-undo", "-z" };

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

// ---- the conflicts git's markers mark: git grep ----

/// The line that begins a conflict, as git writes it: seven `<`, then a space and the name of the
/// head side. The lines `|||||||` and `=======` within it and `>>>>>>>` after it are not counted,
/// so a conflict is one whatever `merge.conflictStyle` writes.
const begins_conflict = "^<{7}( |$)";

/// The text files of the paths after it, the binary ones left out as git tells them, and the
/// lines that begin a conflict, as extended regular expressions whatever `grep.patternType` says.
const grep_args = [_][]const u8{ git.literal, "grep", "--no-color", "-I", "-z", "-E", "-e", begins_conflict };

/// Whether git writes markers into the conflicted file `c`: both sides have a version of it.
pub fn hasMarkers(c: t.Conflict) bool {
    return c.head != .deleted and c.incoming != .deleted;
}

/// The conflicted files and their stages, `<mode> <object> <stage>\t<path>` each ended by a NUL,
/// sorted by path.
pub const unmerged_args = [_][]const u8{ git.literal, "ls-files", "--unmerged", "-z" };

/// Reads the output of `git ls-files --unmerged -z`: the conflicted files both sides have, stage 2
/// and stage 3, once each, as conflicts both sides modified, which is all `markedIn` asks of them.
pub fn parseBothSides(a: Allocator, text: []const u8) Allocator.Error![]const t.Conflict {
    var both: std.ArrayList(t.Conflict) = .empty;
    // The path whose stages were read last, and whether it has stage 2 and stage 3: each path's
    // stages are listed together.
    var path: []const u8 = "";
    var head = false;
    var incoming = false;
    var entries = std.mem.splitScalar(u8, text, 0);
    while (entries.next()) |entry| {
        const tab = std.mem.findScalar(u8, entry, '\t') orelse continue;
        if (tab == 0 or tab + 1 == entry.len) continue;
        const of = entry[tab + 1 ..];
        if (!std.mem.eql(u8, of, path)) {
            path = of;
            head = false;
            incoming = false;
        }
        const was = head and incoming;
        switch (entry[tab - 1]) {
            '2' => head = true,
            '3' => incoming = true,
            else => {},
        }
        if (!was and head and incoming) try both.append(a, .{ .path = path, .head = .modified, .incoming = .modified });
    }
    return both.items;
}

/// The conflicted files whose markers were all edited out (`Conflict.resolvedByHand`), by their
/// paths: those both sides have, of which `git grep` lists no line that begins a conflict and
/// takes as text.
pub fn resolvedByHand(r: *Run) git.Error![]const []const u8 {
    const both = try parseBothSides(r.arena, try r.out(&unmerged_args));
    if (both.len == 0) return &.{};
    var paths: std.ArrayList([]const u8) = .empty;
    for (try markedIn(r, both)) |c| if (c.resolvedByHand()) try paths.append(r.arena, c.path);
    return paths.items;
}

/// `conflicts`, each that both sides have with how many conflicts git's markers mark in the file
/// of the working tree, as `git grep` counts the lines that begin one in each text file: 0 for one
/// git lists without such a line, none for one it takes as binary or that is not there. A second
/// `git grep` asks only of the files with no line counted which are text. Each reads the
/// conflicted files alone, whose paths are its arguments.
pub fn markedIn(r: *Run, conflicts: []const t.Conflict) git.Error![]const t.Conflict {
    const a = r.arena;
    const marked = try a.dupe(t.Conflict, conflicts);
    var by_path: ByPath = .empty;
    var paths: std.ArrayList([]const u8) = .empty;
    for (marked) |*c| if (hasMarkers(c.*)) {
        try by_path.put(a, c.path, c);
        try paths.append(a, c.path);
    };
    if (paths.items.len == 0) return marked;
    readCounts(by_path, try grep(r, &.{"-c"}, paths.items));
    paths.clearRetainingCapacity();
    for (marked) |c| if (hasMarkers(c) and c.marked == null) try paths.append(a, c.path);
    if (paths.items.len == 0) return marked;
    readUnmarked(by_path, try grep(r, &.{"-L"}, paths.items));
    return marked;
}

/// The conflicted files a count is set on, by their paths.
const ByPath = std.StringHashMapUnmanaged(*t.Conflict);

/// Reads the output of `git grep -c -z`: for each file with a line that matches, its path, a NUL,
/// the count and a line end, where the path may hold a line end itself. Sets the count of each
/// file of `by_path` it names.
fn readCounts(by_path: ByPath, text: []const u8) void {
    var start: usize = 0;
    while (std.mem.findScalarPos(u8, text, start, 0)) |nul| {
        const end = std.mem.findScalarPos(u8, text, nul, '\n') orelse text.len;
        defer start = end + 1;
        const c = by_path.get(text[start..nul]) orelse continue;
        c.marked = std.fmt.parseInt(u32, text[nul + 1 .. end], 10) catch continue;
    }
}

/// Reads the output of `git grep -L -z`: the path of each file with no line that matches, ended
/// by a NUL. Each of `by_path` it names has a count of 0.
fn readUnmarked(by_path: ByPath, text: []const u8) void {
    var paths = std.mem.splitScalar(u8, text, 0);
    while (paths.next()) |path| if (by_path.get(path)) |c| {
        c.marked = 0;
    };
}

/// What `git grep` with `how` prints of the files at `paths`: it exits with 1 where it lists none.
fn grep(r: *Run, how: []const []const u8, paths: []const []const u8) git.Error![]const u8 {
    const args = try std.mem.concat(r.arena, []const u8, &.{ &grep_args, how, &.{"--"}, paths });
    const output = try r.exec(args);
    if (output.code > 1) return r.failed(args, output);
    return output.stdout;
}

// ---- tests ----

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "each line of the paths is the one its name asks for" {
    try expectEqualStrings("rev-parse", operation_args[0]);
    try expectEqualStrings("rebase-merge", operation_args[2]);
    try expectEqualStrings("FETCH_HEAD", operation_args[2 * @as(usize, @backingInt(PathLine.fetch_head)) + 2]);
    try expectEqualStrings("--show-toplevel", operation_args[operation_args.len - 1]);
    const paths = ".git/rebase-merge\r\n.git/rebase-apply\n" ++ "x\nx\nx\nx\nx\nx\n" ++ ".git/FETCH_HEAD\n/r/w\n";
    try expectEqualStrings(".git/rebase-merge", pathOf(paths, .rebase_merge).?);
    try expectEqualStrings(".git/rebase-apply", pathOf(paths, .rebase_apply).?);
    try expectEqualStrings(".git/FETCH_HEAD", pathOf(paths, .fetch_head).?);
    try expectEqualStrings("/r/w", pathOf(paths, .top).?);
    try expectEqual(null, pathOf("", .top));
}

test "the one branch at the commit a merge brings names its side, and none where several are" {
    try expectEqualStrings("topic", onlyBranch("refs/heads/topic\n").?);
    try expectEqualStrings("a/b", onlyBranch("refs/heads/a/b\n").?);
    try expectEqual(null, onlyBranch(""));
    try expectEqual(null, onlyBranch("refs/heads/other\nrefs/heads/topic\n"));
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

test "the conflicts of a file are its lines that begin one; a text file without any has none" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var conflicts = [_]t.Conflict{
        .{ .path = "one.txt", .head = .modified, .incoming = .modified },
        .{ .path = "two\nlines.txt", .head = .added, .incoming = .added },
        .{ .path = "clean.txt", .head = .modified, .incoming = .modified },
        .{ .path = "picture.png", .head = .modified, .incoming = .modified },
    };
    var by_path: ByPath = .empty;
    for (&conflicts) |*c| try by_path.put(a, c.path, c);
    readCounts(by_path, "one.txt\x001\ntwo\nlines.txt\x0012\nelse.txt\x003\n");
    readUnmarked(by_path, "clean.txt\x00else.txt\x00");
    try expectEqual(1, conflicts[0].marked.?);
    try expectEqual(12, conflicts[1].marked.?);
    try expectEqual(0, conflicts[2].marked.?);
    try expectEqual(null, conflicts[3].marked);
    try expect(!hasMarkers(.{ .path = "gone.txt", .head = .deleted, .incoming = .modified }));
    try expect(!hasMarkers(.{ .path = "added.txt", .head = .added, .incoming = .deleted }));
}

test "the conflicted files both sides have are listed once each, and those a side deleted not" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const object = "0123456789012345678901234567890123456789";
    const text = "100644 " ++ object ++ " 1\ta b.txt\x00100644 " ++ object ++ " 2\ta b.txt\x00" ++
        "100644 " ++ object ++ " 3\ta b.txt\x00100644 " ++ object ++ " 2\tadded.txt\x00" ++
        "100644 " ++ object ++ " 3\tadded.txt\x00100644 " ++ object ++ " 1\tgone.txt\x00" ++
        "100644 " ++ object ++ " 2\tgone.txt\x00";
    const both = try parseBothSides(arena.allocator(), text);
    try expectEqual(2, both.len);
    try expectEqualStrings("a b.txt", both[0].path);
    try expectEqualStrings("added.txt", both[1].path);
    try expect(hasMarkers(both[0]));
    try expectEqual(0, (try parseBothSides(arena.allocator(), "")).len);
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
