//! Changes from outside the app: a file watcher on the working tree whose
//! status was read last, and on its git folders, and the executor of
//! `Folder.Watch`, which waits until the watcher saw a change
//! (docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md).
//!
//! The watcher moves to a working tree when a read of its status begins, so a
//! change made while no call waits is not lost: the call that waits next
//! reports it. A change is reported once it settled: no event came for a
//! moment, or a while passed since its first. A change that a status read began
//! after is in that status and is not reported, and so are the commands of
//! GitDesk's own calls, which read the status after them. In a git folder, what
//! git writes beside a change that matters is no change: its objects, its logs,
//! its lock files and `FETCH_HEAD`. A folder that can't be watched is not, and a
//! call waits on it all the same.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const nightwatch = @import("nightwatch");
const uim = @import("uim");
const executors = @import("executors.zig");
const Work = executors.Work;
const t = executors.t;
const must = uim.must;

/// How often a call that waits looks at what the watcher saw.
const poll: Io.Duration = .fromMilliseconds(50);
/// A change is reported once no event came for this many looks,
const settled_after = 3;
/// or once this many looks passed since its first event.
const reported_after = 20;

const Backend = nightwatch.Default;
const sep = std.fs.path.sep;

pub const Watcher = struct {
    gpa: Allocator,
    /// Held while the watcher moves, and while a call looks at where it is.
    mutex: Io.Mutex = .init,
    /// The working tree watched, as the status named it; null until a status is read.
    tree: ?[]const u8 = null,
    /// What watches it; null where it can't be watched.
    backend: ?Backend = null,
    /// What the backends tell of an event. Each is kept until the watcher goes: a backend that
    /// stopped may be in its callback still.
    contexts: std.ArrayList(*Context) = .empty,
    /// Counted up each time the watcher moves to another working tree.
    generation: std.atomic.Value(u64) = .init(0),
    /// The status reads of the working tree watched that began.
    reads: std.atomic.Value(u64) = .init(0),
    /// The events of changes seen.
    events: std.atomic.Value(u64) = .init(0),
    /// `reads` when the last event was seen: a read that began after it has the change.
    reads_at_event: std.atomic.Value(u64) = .init(0),
    /// `events` when they were last reported, or found to be in a status read after them.
    told: std.atomic.Value(u64) = .init(0),

    pub fn init(gpa: Allocator) Watcher {
        return .{ .gpa = gpa };
    }

    pub fn deinit(w: *Watcher) void {
        if (w.backend) |*backend| backend.deinit();
        for (w.contexts.items) |context| context.destroy(w.gpa);
        w.contexts.deinit(w.gpa);
        if (w.tree) |tree| w.gpa.free(tree);
        w.* = undefined;
    }

    /// A read of the status of the working tree `tree` begins: the watcher watches it from now
    /// on, and what it saw before is in this read. `work` runs its commands in `tree`.
    pub fn reading(w: *Watcher, work: *Work, tree: []const u8) void {
        w.mutex.lockUncancelable(work.io);
        defer w.mutex.unlock(work.io);
        if (!w.watches(tree)) w.move(work, tree);
        _ = w.reads.fetchAdd(1, .seq_cst);
    }

    /// The executor of `Folder.Watch`: waits until the working tree of the call's subject, or
    /// its git folders, changed from outside, or the watcher moved to another working tree.
    pub fn wait(w: *Watcher, work: *Work) !t.Watched {
        try work.inSubject();
        const tree = work.repository.?;
        const io = work.io;
        w.mutex.lockUncancelable(io);
        if (!w.watches(tree)) w.move(work, tree);
        const generation = w.generation.load(.seq_cst);
        w.mutex.unlock(io);

        var last = w.events.load(.seq_cst);
        // The looks since the first event not told, and since the last.
        var since_first: u32 = 0;
        var since_last: u32 = 0;
        while (true) {
            if (work.job.isCancelled()) return error.Canceled;
            if (w.generation.load(.seq_cst) != generation) return .{ .seen = .moved };
            const seen = w.events.load(.seq_cst);
            if (seen == w.told.load(.seq_cst)) {
                since_first = 0;
                since_last = 0;
            } else {
                since_first += 1;
                since_last = if (seen == last) since_last + 1 else 0;
                last = seen;
                if (since_last >= settled_after or since_first >= reported_after) {
                    w.told.store(seen, .seq_cst);
                    since_first = 0;
                    since_last = 0;
                    const read_since = w.reads.load(.seq_cst) > w.reads_at_event.load(.seq_cst);
                    if (!read_since) return .{ .seen = .changed };
                }
            }
            try io.sleep(poll, .awake);
        }
    }

    /// The caller holds the mutex.
    fn watches(w: *const Watcher, tree: []const u8) bool {
        return if (w.tree) |watched| std.mem.eql(u8, watched, tree) else false;
    }

    /// Watches `tree` in place of the working tree watched before. The caller holds the mutex.
    fn move(w: *Watcher, work: *Work, tree: []const u8) void {
        if (w.backend) |*backend| backend.deinit();
        w.backend = null;
        if (w.tree) |old| w.gpa.free(old);
        w.tree = must(w.gpa.dupe(u8, tree));
        w.told.store(w.events.load(.seq_cst), .seq_cst);
        _ = w.generation.fetchAdd(1, .seq_cst);
        w.backend = w.arm(work, tree) catch null;
    }

    /// A backend on `tree` and on its git folders where they are outside it. The git commands
    /// of `work` run in `tree`.
    fn arm(w: *Watcher, work: *Work, tree: []const u8) !Backend {
        const io = work.io;
        var run = work.run;
        const named = try run.out(&.{ "rev-parse", "--path-format=absolute", "--git-dir", "--git-common-dir" });
        var lines = std.mem.tokenizeAny(u8, named, "\r\n");
        const git_dir = lines.next() orelse return error.NoGitDir;
        const common_dir = lines.next() orelse git_dir;

        const context = must(w.gpa.create(Context));
        context.* = .{ .handler = .{ .vtable = &Context.vtable }, .watcher = w };
        must(w.contexts.append(w.gpa, context));
        context.tree = try real(w.gpa, io, tree);
        context.git_dirs[0] = try real(w.gpa, io, git_dir);
        context.git_dirs[1] = try real(w.gpa, io, common_dir);

        var backend = try Backend.init(io, w.gpa, &context.handler);
        errdefer backend.deinit();
        try backend.watch(context.tree);
        for (context.git_dirs, 0..) |dir, i| {
            if (under(dir, context.tree) != null) continue;
            if (i == 1 and std.mem.eql(u8, dir, context.git_dirs[0])) continue;
            try backend.watch(dir);
        }
        return backend;
    }
};

/// What a backend tells of an event: the paths it watches, as the system names them, which the
/// paths of its events start with.
const Context = struct {
    handler: Backend.Handler,
    watcher: *Watcher,
    tree: []const u8 = "",
    /// The git folder of the working tree, and the one it shares with the other worktrees.
    git_dirs: [2][]const u8 = .{ "", "" },

    const vtable: Backend.Handler.VTable = .{ .change = change, .rename = rename };

    fn destroy(context: *Context, gpa: Allocator) void {
        if (context.tree.len != 0) gpa.free(context.tree);
        for (context.git_dirs) |dir| if (dir.len != 0) gpa.free(dir);
        gpa.destroy(context);
    }

    const Failed = error{HandlerFailed};

    fn change(handler: *Backend.Handler, path: []const u8, _: nightwatch.EventType, _: nightwatch.ObjectType) Failed!void {
        const context: *Context = @fieldParentPtr("handler", handler);
        if (context.matters(path)) context.saw();
    }

    fn rename(handler: *Backend.Handler, from: []const u8, to: []const u8, _: nightwatch.ObjectType) Failed!void {
        const context: *Context = @fieldParentPtr("handler", handler);
        if (context.matters(from) or context.matters(to)) context.saw();
    }

    fn saw(context: *Context) void {
        const w = context.watcher;
        w.reads_at_event.store(w.reads.load(.seq_cst), .seq_cst);
        _ = w.events.fetchAdd(1, .seq_cst);
    }

    /// Whether an event of `path` is a change: in a git folder, one that is not noise; else in
    /// the working tree.
    fn matters(context: *const Context, path: []const u8) bool {
        for (context.git_dirs) |dir| if (under(path, dir)) |inside| return !noise(inside);
        return under(path, context.tree) != null;
    }
};

/// The path of `path` inside the folder `dir`, empty for the folder itself; null for a path
/// outside it.
fn under(path: []const u8, dir: []const u8) ?[]const u8 {
    if (dir.len == 0 or !std.mem.startsWith(u8, path, dir)) return null;
    if (path.len == dir.len) return "";
    return if (path[dir.len] == sep) path[dir.len + 1 ..] else null;
}

/// Whether what git writes at `inside`, a path in a git folder, is noise: the objects and the
/// logs it writes beside a change of a reference, a lock file it writes beside the file it
/// changes, the remote's branches a fetch noted and a patch of GitDesk's own (`Git.Apply`). The
/// log of the stash is the stash's list, and no noise.
pub fn noise(inside: []const u8) bool {
    if (inside.len == 0 or std.mem.endsWith(u8, inside, ".lock")) return true;
    if (std.mem.eql(u8, inside, "FETCH_HEAD") or std.mem.eql(u8, inside, "GITDESK_PATCH")) return true;
    if (within(inside, "objects")) return true;
    return within(inside, "logs") and !within(inside, "logs" ++ [_]u8{sep} ++ "refs" ++ [_]u8{sep} ++ "stash");
}

/// Whether `inside` is the path `top` or one in it.
fn within(inside: []const u8, top: []const u8) bool {
    return std.mem.startsWith(u8, inside, top) and (inside.len == top.len or inside[top.len] == sep);
}

/// `path` as the system names it, without the links on the way to it, in `gpa`.
fn real(gpa: Allocator, io: Io, path: []const u8) ![]const u8 {
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const len = try Io.Dir.realPathFileAbsolute(io, path, &buffer);
    return gpa.dupe(u8, buffer[0..len]);
}

test "what git writes beside a change is noise, and the change is not" {
    if (sep != '/') return error.SkipZigTest;
    const noisy = [_][]const u8{
        "",           "objects/ab/cdef", "objects",   "index.lock",           "refs/heads/main.lock",
        "FETCH_HEAD", "GITDESK_PATCH",   "logs/HEAD", "logs/refs/heads/main",
    };
    for (noisy) |inside| try std.testing.expect(noise(inside));
    const changes = [_][]const u8{
        "index",      "HEAD",              "refs/heads/main",       "packed-refs", "logs/refs/stash",
        "MERGE_HEAD", "rebase-merge/done", "worktrees/review/HEAD", "objectsfile", "logsbook",
    };
    for (changes) |inside| try std.testing.expect(!noise(inside));
}

test "a path is inside a folder only below a separator" {
    if (sep != '/') return error.SkipZigTest;
    const dir = "/r/demo";
    try std.testing.expectEqualStrings("", under("/r/demo", dir).?);
    try std.testing.expectEqualStrings("a.txt", under("/r/demo/a.txt", dir).?);
    try std.testing.expectEqual(null, under("/r/demo2/a.txt", dir));
    try std.testing.expectEqual(null, under("/r/other", dir));
}
