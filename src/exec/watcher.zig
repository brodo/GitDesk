//! Changes from outside the app: the runner of the source `Folder.Watch`
//! (docs/adr/index.md#0157). A run watches the
//! working tree of its request and its git folders, from on to off
//! (docs/adr/index.md#0136),
//! and starts the task `ReadChanges` once a change settled.
//!
//! A change is an event that no status read covers: a read that began after
//! it has it. The backend tells of an event up to a tenth of a second after
//! it (FSEvents' latency), so a command of GitDesk's own calls, which read the
//! status after them, starts nothing where its event came before that read
//! began, and a second read of the status where the read began sooner, as it
//! does after most commands that write. A change settled once no event came for a
//! moment, or a while passed since its first, and the run starts the task once
//! for it: not again until an event comes after that start. A start while a
//! read runs, which may have begun before the change, makes the task run once
//! more after it
//! (docs/adr/index.md#0198).
//! In a git folder, what git
//! writes beside a change that matters is no change: its objects, its logs,
//! its lock files and another working tree's own files, its index and its
//! `FETCH_HEAD` among them, but its `HEAD` and its lock; the `FETCH_HEAD` of the
//! working tree watched is the time of its last fetch, and a change
//! (docs/adr/index.md#0182).
//! A run whose folder can't be watched ends with the error, and is on again
//! once its folder is opened again.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const nightwatch = @import("nightwatch");
const uim = @import("uim");
const shared = @import("shared.zig");
const disk = @import("disk.zig");
const git_file = @import("git.zig");
const Run = shared.Host.Run;
const t = shared.t;
const must = uim.must;

/// How often a run looks at what it saw.
const poll: Io.Duration = .fromMilliseconds(50);
/// A change settled once no event came for this many looks,
const settled_after = 3;
/// or once this many looks passed since its first event.
const reported_after = 20;

const Backend = nightwatch.Default;
const sep = std.fs.path.sep;

/// The runs of `Folder.Watch` that are on, which the status reads are counted for.
pub const Watcher = struct {
    gpa: Allocator,
    /// What the executors share: the git a run asks for the git folders of its working tree.
    x: *shared.Shared,
    /// Held while a run is added or removed, and while a read is counted.
    mutex: Io.Mutex = .init,
    /// What each run that is on watches.
    watches: std.ArrayList(*Watch) = .empty,

    pub fn init(gpa: Allocator, x: *shared.Shared) Watcher {
        return .{ .gpa = gpa, .x = x };
    }

    /// The host turned every run off and waited for it before.
    pub fn deinit(w: *Watcher) void {
        uim.Always.at(.watches_ended_before_the_watcher, w.watches.items.len == 0);
        w.watches.deinit(w.gpa);
        w.* = undefined;
    }

    /// A read of the status of the working tree `tree` begins: what the runs watching it saw
    /// so far is in this read.
    pub fn reading(w: *Watcher, io: Io, tree: []const u8) void {
        w.mutex.lockUncancelable(io);
        defer w.mutex.unlock(io);
        for (w.watches.items) |watch| if (std.mem.eql(u8, watch.tree, tree)) {
            _ = watch.reads.fetchAdd(1, .seq_cst);
        };
    }

    /// Runs `run` of `Folder.Watch` on the working tree `folder`, until it is off.
    pub fn run(w: *Watcher, r: *Run, folder: t.Folder) !void {
        const io = r.io;
        const watch = must(w.gpa.create(Watch));
        defer w.gpa.destroy(watch);
        watch.* = .{ .handler = .{ .vtable = &Watch.vtable }, .tree = folder.path };
        // The reads are counted from before the backend is on: none that began before is missed.
        {
            w.mutex.lockUncancelable(io);
            defer w.mutex.unlock(io);
            must(w.watches.append(w.gpa, watch));
        }
        defer {
            w.mutex.lockUncancelable(io);
            defer w.mutex.unlock(io);
            for (w.watches.items, 0..) |on, i| if (on == watch) {
                _ = w.watches.swapRemove(i);
                break;
            };
        }
        var backend = w.arm(r, watch) catch |e| {
            const cause = switch (e) {
                error.GitFailed, error.GitNotFound => watch.cause,
                error.NoGitDir => must(r.arena.print("git named no git folder of {s}", .{folder.path})),
                else => if (disk.why(e, .watch)) |why|
                    must(r.arena.print("{s} can't be watched, as {s}", .{ folder.path, why }))
                else
                    // An error of memory says so in words, as an executor's does; a cancel is returned.
                    return r.fail(.Internal, disk.unexpected(e) orelse return e),
            };
            return r.fail(.@"Git.Failed", cause);
        };
        // The backend ends once its callbacks returned, so `watch` is freed after them
        // (docs/adr/index.md#0155).
        defer backend.deinit();
        watch.follow(r);
    }

    /// A backend on the working tree of `watch` and on its git folders where they are outside
    /// it, which tells `watch` of its events. Its paths live in the run's arena.
    fn arm(w: *Watcher, r: *Run, watch: *Watch) !Backend {
        const x = w.x;
        const io = r.io;
        const tree = watch.tree;
        const at_home: git_file.Run = .{ .git = &x.git, .io = io, .arena = r.arena, .cwd = x.store.dir };
        var git = at_home.confined(tree, try x.environments.of(io, tree));
        if (!git_file.ceilingHolds(tree)) git.atTop() catch |e| {
            watch.cause = git.cause;
            return e;
        };
        const named = git.out(&.{ "rev-parse", "--path-format=absolute", "--git-dir", "--git-common-dir" }) catch |e| {
            watch.cause = git.cause;
            return e;
        };
        var lines = std.mem.tokenizeAny(u8, named, "\r\n");
        const git_dir = lines.next() orelse return error.NoGitDir;
        const common_dir = lines.next() orelse git_dir;
        watch.real_tree = try real(r.arena, io, tree);
        watch.git_dirs = .{ try real(r.arena, io, git_dir), try real(r.arena, io, common_dir) };

        var backend = try Backend.init(io, w.gpa, &watch.handler);
        errdefer backend.deinit();
        try backend.watch(watch.real_tree);
        for (folders(watch.real_tree, watch.git_dirs)) |dir| if (dir) |watched| try backend.watch(watched);
        return backend;
    }
};

/// The git folders `git_dirs` of the working tree `tree`, the working tree's own and the shared
/// one, that a run watches beside it: those outside it, each once, and none inside another, as a
/// linked worktree's own is inside the shared one. A backend watches a folder with all it holds,
/// and each folder added arms it again.
fn folders(tree: []const u8, git_dirs: [2][]const u8) [2]?[]const u8 {
    var watched: [2]?[]const u8 = .{ null, null };
    for (git_dirs, 0..) |dir, i| {
        if (under(dir, tree) != null) continue;
        const other = git_dirs[1 - i];
        // The other holds it, or is it and comes first.
        if (under(dir, other) != null and under(other, tree) == null and
            (!std.mem.eql(u8, dir, other) or i == 1)) continue;
        watched[i] = dir;
    }
    return watched;
}

/// What a run watches, and what it saw: the events of its backend and the status reads of its
/// working tree, counted.
const Watch = struct {
    handler: Backend.Handler,
    /// The working tree, as the request names it and a status read names it.
    tree: []const u8,
    /// The working tree and its git folders as the system names them, which the paths of the
    /// events start with: the git folder of the working tree, and the one the worktrees share.
    real_tree: []const u8 = "",
    git_dirs: [2][]const u8 = .{ "", "" },
    /// Why the git command that names the git folders failed.
    cause: []const u8 = "",
    /// The status reads of the working tree that began.
    reads: std.atomic.Value(u64) = .init(0),
    /// The events of changes seen.
    events: std.atomic.Value(u64) = .init(0),
    /// `reads` when the last event was seen: a read that began after it covers every change.
    reads_at_event: std.atomic.Value(u64) = .init(0),

    const vtable: Backend.Handler.VTable = .{ .change = change, .rename = rename };

    /// Starts `ReadChanges` once for each change that settled, until the run is off.
    fn follow(watch: *Watch, r: *Run) void {
        // `events` when they were last found covered.
        var covered: u64 = 0;
        var last: u64 = 0;
        // The looks since the first event not covered, and since the last.
        var since_first: u32 = 0;
        var since_last: u32 = 0;
        // `events` when the task was last started for a change not covered.
        var started: ?u64 = null;
        while (true) {
            r.sleep(poll) catch return;
            const seen = watch.events.load(.seq_cst);
            if (seen != covered and watch.reads.load(.seq_cst) > watch.reads_at_event.load(.seq_cst))
                covered = seen;
            // Covered, or started for every event seen: the read that runs, or that runs once
            // more after it, reads it.
            if (seen == covered or seen == started) {
                if (seen == covered) started = null;
                since_first = 0;
                since_last = 0;
                last = seen;
                continue;
            }
            since_first += 1;
            since_last = if (seen == last) since_last + 1 else 0;
            last = seen;
            if (since_last < settled_after and since_first < reported_after) continue;
            _ = r.start(.ReadChanges);
            started = seen;
        }
    }

    fn change(
        handler: *Backend.Handler,
        path: []const u8,
        _: nightwatch.EventType,
        _: nightwatch.ObjectType,
    ) Failed!void {
        const watch: *Watch = @fieldParentPtr("handler", handler);
        if (watch.matters(path)) watch.saw();
    }

    fn rename(handler: *Backend.Handler, from: []const u8, to: []const u8, _: nightwatch.ObjectType) Failed!void {
        const watch: *Watch = @fieldParentPtr("handler", handler);
        if (watch.matters(from) or watch.matters(to)) watch.saw();
    }

    const Failed = error{HandlerFailed};

    fn saw(watch: *Watch) void {
        watch.reads_at_event.store(watch.reads.load(.seq_cst), .seq_cst);
        _ = watch.events.fetchAdd(1, .seq_cst);
    }

    /// Whether an event of `path` is a change: in a git folder, one that is not noise; else in
    /// the working tree. A linked worktree's own git folder is inside the shared one, and is
    /// looked at first.
    fn matters(watch: *const Watch, path: []const u8) bool {
        for (watch.git_dirs, [_]GitFolder{ .own, .shared }) |dir, folder| {
            if (under(path, dir)) |inside| return !noise(folder, inside);
        }
        return under(path, watch.real_tree) != null;
    }
};

/// The path of `path` inside the folder `dir`, empty for the folder itself; null for a path
/// outside it.
fn under(path: []const u8, dir: []const u8) ?[]const u8 {
    if (dir.len == 0 or !std.mem.startsWith(u8, path, dir)) return null;
    if (path.len == dir.len) return "";
    return if (path[dir.len] == sep) path[dir.len + 1 ..] else null;
}

/// Which git folder of the working tree watched a path is in.
pub const GitFolder = enum {
    /// The working tree's own: a linked worktree's, or the one the worktrees share for the main
    /// working tree.
    own,
    /// The one the worktrees share, where it is not the working tree's own.
    shared,
};

/// Whether what git writes at `inside`, a path in the git folder `folder`, is noise: the objects
/// and the logs it writes beside a change of a reference, a lock file it writes beside the file
/// it changes, what git keeps of another working tree in its own git folder but its `HEAD`, which
/// says its branch, and `locked`, which the status reads of it: its index, its `FETCH_HEAD` and
/// what waits in it, a linked worktree's in `worktrees/<name>` and the main working tree's at the
/// top of the shared folder; and the files of GitDesk's own, a patch for `Git.Apply` and the
/// paths for `Git.Add` (`git.patch_file`, `git.paths_file`). The log of the stash is the stash's
/// list, and the `FETCH_HEAD` of the working tree watched the time of its last fetch: no noise.
pub fn noise(folder: GitFolder, inside: []const u8) bool {
    if (inside.len == 0 or std.mem.endsWith(u8, inside, ".lock")) return true;
    if (std.mem.eql(u8, inside, git_file.patch_file) or std.mem.eql(u8, inside, git_file.paths_file)) return true;
    if (folder == .shared and ofMainWorktree(inside)) return true;
    if (ofAnotherWorktree(inside) or within(inside, "objects")) return true;
    return within(inside, "logs") and !within(inside, "logs" ++ [_]u8{sep} ++ "refs" ++ [_]u8{sep} ++ "stash");
}

/// What git keeps of a working tree in its own git folder, beside `HEAD`: the files, and the
/// folders with all they hold.
const own_files = [_][]const u8{
    "index",      "FETCH_HEAD", "ORIG_HEAD",  "MERGE_HEAD",     "MERGE_MSG",        "MERGE_MODE",  "MERGE_RR",
    "SQUASH_MSG", "AUTO_MERGE", "BISECT_LOG", "COMMIT_EDITMSG", "CHERRY_PICK_HEAD", "REVERT_HEAD",
};
const own_folders = [_][]const u8{ "rebase-merge", "rebase-apply", "sequencer" };

/// Whether `inside`, a path at the top of the shared git folder, is what git keeps there of the
/// main working tree alone.
fn ofMainWorktree(inside: []const u8) bool {
    for (own_files) |file| if (std.mem.eql(u8, inside, file)) return true;
    for (own_folders) |folder| if (within(inside, folder)) return true;
    return false;
}

/// Whether `inside` is `worktrees/<name>/<file>`, a file of a linked worktree's own git folder in
/// the one the worktrees share, other than its `HEAD` and `locked`. The folder of a worktree itself
/// is no file of it: it comes and goes with the worktree.
fn ofAnotherWorktree(inside: []const u8) bool {
    const top = "worktrees" ++ [_]u8{sep};
    if (!std.mem.startsWith(u8, inside, top)) return false;
    const rest = inside[top.len..];
    const end = std.mem.findScalar(u8, rest, sep) orelse return false;
    const file = rest[end + 1 ..];
    if (end == 0 or file.len == 0) return false;
    return !std.mem.eql(u8, file, "HEAD") and !std.mem.eql(u8, file, "locked");
}

/// Whether `inside` is the path `top` or one in it.
fn within(inside: []const u8, top: []const u8) bool {
    return std.mem.startsWith(u8, inside, top) and (inside.len == top.len or inside[top.len] == sep);
}

/// `path` as the system names it, without the links on the way to it, in `arena`.
fn real(arena: Allocator, io: Io, path: []const u8) ![]const u8 {
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const len = try Io.Dir.realPathFileAbsolute(io, path, &buffer);
    return arena.dupe(u8, buffer[0..len]);
}

test "what git writes beside a change is noise, and the change is not" {
    if (sep != '/') return error.SkipZigTest;
    const noisy = [_][]const u8{
        "",              "objects/ab/cdef", "objects",   "index.lock",           "refs/heads/main.lock",
        "GITDESK_PATCH", "GITDESK_PATHS",   "logs/HEAD", "logs/refs/heads/main",
    };
    const changes = [_][]const u8{
        "HEAD",                  "refs/heads/main", "packed-refs", "logs/refs/stash", "config",
        "worktrees/review/HEAD", "objectsfile",     "logsbook",    "info/exclude",    "indexes",
    };
    for ([_]GitFolder{ .own, .shared }) |folder| {
        for (noisy) |inside| try std.testing.expect(noise(folder, inside));
        for (changes) |inside| try std.testing.expect(!noise(folder, inside));
    }
}

test "what the working tree watched keeps in its own git folder is a change, and the main one's noise" {
    if (sep != '/') return error.SkipZigTest;
    const own = [_][]const u8{
        "index",       "ORIG_HEAD",      "MERGE_HEAD",       "MERGE_MSG",         "SQUASH_MSG",
        "REVERT_HEAD", "AUTO_MERGE",     "CHERRY_PICK_HEAD", "rebase-merge/done", "rebase-apply/next",
        "sequencer",   "sequencer/todo",
    };
    for (own) |inside| {
        try std.testing.expect(!noise(.own, inside));
        try std.testing.expect(noise(.shared, inside));
    }
}

test "the FETCH_HEAD of the working tree watched is a change, and another's noise" {
    if (sep != '/') return error.SkipZigTest;
    try std.testing.expect(!noise(.own, "FETCH_HEAD"));
    try std.testing.expect(noise(.shared, "FETCH_HEAD"));
    for ([_]GitFolder{ .own, .shared }) |folder| {
        try std.testing.expect(noise(folder, "worktrees/review/FETCH_HEAD"));
        try std.testing.expect(!noise(folder, "worktrees/FETCH_HEAD"));
        try std.testing.expect(!noise(folder, "worktrees//FETCH_HEAD"));
    }
}

test "another worktree's own git folder is noise but for its HEAD and its lock, and the folder itself" {
    if (sep != '/') return error.SkipZigTest;
    const noisy = [_][]const u8{
        "worktrees/review/index",        "worktrees/review/ORIG_HEAD",
        "worktrees/review/MERGE_HEAD",   "worktrees/review/rebase-merge/done",
        "worktrees/review/logs/HEAD",    "worktrees/review/gitdir",
        "worktrees/review/FETCH_HEAD/x", "worktrees/review/AUTO_MERGE",
    };
    const changes = [_][]const u8{
        "worktrees/review/HEAD", "worktrees/review/locked", "worktrees/review", "worktrees/review/",
        "worktrees",
    };
    for ([_]GitFolder{ .own, .shared }) |folder| {
        for (noisy) |inside| try std.testing.expect(noise(folder, inside));
        for (changes) |inside| try std.testing.expect(!noise(folder, inside));
    }
}

test "a git folder inside the working tree or inside the other is not watched again" {
    if (sep != '/') return error.SkipZigTest;
    const none: [2]?[]const u8 = .{ null, null };
    // The main working tree, its git folder inside it.
    try std.testing.expectEqualDeep(none, folders("/r/demo", .{ "/r/demo/.git", "/r/demo/.git" }));
    // A linked worktree: its own git folder is inside the shared one, watched with it.
    const linked = folders("/r/review", .{ "/r/demo/.git/worktrees/review", "/r/demo/.git" });
    try std.testing.expectEqualDeep([2]?[]const u8{ null, "/r/demo/.git" }, linked);
    // A git folder of its own outside the working tree, once.
    const apart = folders("/r/demo", .{ "/r/demo.git", "/r/demo.git" });
    try std.testing.expectEqualDeep([2]?[]const u8{ "/r/demo.git", null }, apart);
}

test "a path is inside a folder only below a separator" {
    if (sep != '/') return error.SkipZigTest;
    const dir = "/r/demo";
    try std.testing.expectEqualStrings("", under("/r/demo", dir).?);
    try std.testing.expectEqualStrings("a.txt", under("/r/demo/a.txt", dir).?);
    try std.testing.expectEqual(null, under("/r/demo2/a.txt", dir));
    try std.testing.expectEqual(null, under("/r/other", dir));
}
