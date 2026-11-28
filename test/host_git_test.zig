//! GitDesk end to end without a shell: the machine, the app core and the
//! real executors on the threads of a `uim.Host`, against real git in
//! temporary repositories. The test is the shell: it sends actions and
//! edits, and reads the view models it is shown.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const App = gitdesk_app.App;
const M = gitdesk_app.M;
const t = gitdesk_app.t;
const Rt = gitdesk_app.Rt;
const Host = uim.Host(M);
/// The first window, which the start opens, of the repository a quit saved: what every message to
/// a window names.
const main = uim.runtime.main_window;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// What the core showed, copied for the test's thread.
const Seen = struct {
    view: M.View,
    /// The name and the cause of the error that led to the view.
    failed: ?[]const u8 = null,
    cause: []const u8 = "",
    view_model: M.ViewModel,
    form: ?Rt.Form,
    actions: []const M.Action,
    /// The actions withheld for a reason of their condition, with their words.
    withheld: []const Rt.Withheld,
    /// The status the app core holds, and the repository it is of.
    status: t.Status,
    current: ?[]const u8,
    /// The failure the notice of the view shows.
    failure: ?gitdesk_app.Failure,
    revision: u64,
    /// The window in front, which shows it: what the test sends to next.
    window: u64,
    /// Nothing is in flight: what is shown is the outcome of what the test sent.
    settled: bool,
    /// A request in flight has reported progress.
    progress: bool,

    fn can(seen: *const Seen, action: M.Action) bool {
        return std.mem.findScalar(M.Action, seen.actions, action) != null;
    }

    /// The entry of `action` among those withheld, null while it is not withheld.
    fn withheldOf(seen: *const Seen, action: M.Action) ?Rt.Withheld {
        for (seen.withheld) |entry| if (entry.action == action) return entry;
        return null;
    }
};

/// The events of a host, for the test's thread.
const Recorder = struct {
    gpa: Allocator,
    io: Io,
    app: *App,
    arena: std.heap.ArenaAllocator,
    mutex: Io.Mutex = .init,
    changed: Io.Condition = .init,
    seen: std.ArrayList(Seen) = .empty,
    cursor: usize = 0,
    rejected: ?[]const u8 = null,
    /// Any request so far has reported progress.
    progress: bool = false,

    const timeout: Io.Timeout = .{ .duration = .{ .raw = .fromSeconds(60), .clock = .awake } };

    /// On the core thread, which may read the app core.
    fn onEvent(ctx: ?*anyopaque, event: Host.Event, _: Host.Answers) void {
        const r: *Recorder = @ptrCast(@alignCast(ctx.?));
        r.mutex.lockUncancelable(r.io);
        defer {
            r.mutex.unlock(r.io);
            r.changed.broadcast(r.io);
        }
        const a = r.arena.allocator();
        switch (event) {
            .shown => |shown| {
                for (shown.running) |running| {
                    if (running.progress != null) r.progress = true;
                }
                // The window in front, as a person sees it: what the start opens first, which takes
                // a repository added in it for its own. While the start
                // runs, there is none, and while its repository is read, it shows no view yet.
                var front: ?*const Rt.OpenWindow = null;
                for (shown.windows) |*w| if (front == null or w.front > front.?.front) {
                    front = w;
                };
                const window = front orelse return;
                const top = window.top() orelse return;
                const model = r.app.ofId(window.id);
                r.seen.append(a, .{
                    .view = top.view,
                    .failed = if (window.@"error") |e| @tagName(e.name) else null,
                    .cause = if (window.@"error") |e| a.dupe(u8, e.cause) catch @panic("out of memory") else "",
                    .view_model = uim.typed.clone(a, top.view_model),
                    .form = uim.typed.clone(a, window.form),
                    .actions = a.dupe(M.Action, window.actions) catch @panic("out of memory"),
                    .withheld = uim.typed.clone(a, window.withheld),
                    .status = uim.typed.clone(a, model.st()),
                    .current = uim.typed.clone(a, model.current.get()),
                    .failure = uim.typed.clone(a, model.notice.get()),
                    .revision = window.revision,
                    .window = window.id,
                    .settled = shown.running.len == 0,
                    .progress = r.progress,
                }) catch @panic("out of memory");
            },
            .rejected => |rejected| r.rejected = a.print("{t}: {t} ({s})", .{
                std.meta.activeTag(rejected.message), rejected.reason, rejected.detail,
            }) catch @panic("out of memory"),
            else => {},
        }
    }

    /// The next view shown with nothing in flight. It is a copy: the list moves as the core
    /// thread adds to it, while what a `Seen` points to stays in the arena.
    fn settle(r: *Recorder) !Seen {
        return r.until(null);
    }

    /// The next view `view` shown, whatever is in flight; with null, the next view shown with
    /// nothing in flight.
    fn until(r: *Recorder, view: ?M.View) !Seen {
        r.mutex.lockUncancelable(r.io);
        defer r.mutex.unlock(r.io);
        while (true) {
            if (r.rejected) |why| {
                std.debug.print("rejected {s}\n", .{why});
                return error.Rejected;
            }
            while (r.cursor < r.seen.items.len) {
                r.cursor += 1;
                const seen = r.seen.items[r.cursor - 1];
                if (view) |awaited| {
                    if (seen.view == awaited) return seen;
                } else if (seen.settled) return seen;
            }
            try r.changed.waitTimeout(r.io, &r.mutex, timeout);
        }
    }
};

/// A core without a shell: the app core, the runtime and a host with the
/// executors of a sandbox.
const Core = struct {
    s: *Sandbox,
    app: *App,
    rt: *Rt,
    host: *Host,
    recorder: Recorder,
    /// The window in front as the last view settled shows it: what the test sends to.
    window: u64 = main,

    fn create(s: *Sandbox) !*Core {
        const gpa = std.testing.allocator;
        const c = try gpa.create(Core);
        errdefer gpa.destroy(c);
        const app = App.create(gpa, .every);
        errdefer app.destroy();
        c.* = .{
            .s = s,
            .app = app,
            .rt = undefined,
            .host = undefined,
            .recorder = .{ .gpa = gpa, .io = s.io, .app = app, .arena = .init(gpa) },
        };
        errdefer c.recorder.arena.deinit();
        c.rt = Rt.create(gpa, .of(app));
        errdefer c.rt.destroy();
        c.host = try Host.create(gpa, s.io, c.rt, .{
            .routes = &s.executors.routes,
            .ctx = &c.recorder,
            .onEvent = Recorder.onEvent,
        });
        return c;
    }

    fn destroy(c: *Core) void {
        c.host.destroy();
        c.rt.destroy();
        c.app.destroy();
        c.recorder.arena.deinit();
        std.testing.allocator.destroy(c);
    }

    fn start(c: *Core) !Seen {
        _ = c.host.start();
        return c.settle();
    }

    /// What is shown once nothing is in flight, in the window in front, which the test follows.
    fn settle(c: *Core) !Seen {
        const seen = try c.recorder.settle();
        c.window = seen.window;
        return seen;
    }

    /// Sends `action` and returns what is shown once nothing is in flight.
    fn send(c: *Core, comptime action: M.Action, payload: M.PayloadOf(action)) !Seen {
        _ = c.host.send(c.window, action, payload, null);
        return c.settle();
    }

    fn edit(c: *Core, fields: M.Fields) !Seen {
        _ = c.host.edit(c.window, fields, null);
        return c.settle();
    }

    /// Reports the status of `repository` as it is now, as a file watcher does.
    fn refresh(c: *Core, repository: []const u8) !Seen {
        _ = c.host.notify(.{ .status = try c.s.status(repository) });
        return c.settle();
    }

    /// Opens the repository at `path` through its dialog.
    fn addRepository(c: *Core, path: []const u8) !Seen {
        const dialog = try c.send(.@"repository.addLocal.open", {});
        try expectEqual(.AddLocalRepositoryDialog, dialog.view);
        _ = try c.edit(.{ .AddLocalRepositoryDialog = .{ .path = path } });
        return c.send(.@"dialog.submit", {});
    }

    /// Commits the included files with `summary`.
    fn commit(c: *Core, summary: []const u8) !Seen {
        _ = try c.edit(.{ .CommitMessageForm = .{ .summary = summary } });
        return c.send(.@"commit.submit", {});
    }
};

fn fileNamed(files: []const t.FileChange, path: []const u8) ?t.FileChange {
    for (files) |file| if (std.mem.eql(u8, file.path, path)) return file;
    return null;
}

test "from the first start to a commit: the onboarding, a repository, its changes, a diff, the history" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n", "Add a");
    try s.write("work/a.txt", "1\n2\n3\n4\n5\nsix\n7\n8\n9\n10\n11\n12\n");
    try s.write("work/b.txt", "b\n");

    {
        const c = try Core.create(s);
        defer c.destroy();

        // The first start: the onboarding, then the blank slate.
        const welcome = try c.start();
        try expectEqual(.WelcomeConfigureGit, welcome.view);
        try expect(!welcome.can(.@"dialog.submit")); // git's config holds no identity yet
        _ = try c.edit(.{ .WelcomeConfigureGit = .{ .name = "Ada Lovelace", .email = "ada@example.com" } });
        const blank = try c.send(.@"dialog.submit", {});
        try expectEqual(.NoRepositoriesView, blank.view);
        try expect(std.mem.find(u8, try s.read(sandbox.global_config), "ada@example.com") != null);

        // Adding the repository shows its changes.
        const added = try c.addRepository(repo);
        try expectEqual(.ChangesView, added.view);
        try expectEqual(null, added.failed);
        try expectEqualStrings(repo, added.current.?);
        const changes = added.view_model.ChangesView;
        try expectEqualStrings("main", changes.branch.?);
        try expectEqual(2, changes.files.?.len);
        try expectEqual(.modified, fileNamed(changes.files.?, "a.txt").?.kind);
        try expectEqual(.new, fileNamed(changes.files.?, "b.txt").?.kind);
        try expectEqual(.all, fileNamed(changes.files.?, "a.txt").?.inclusion);
        try expectEqual(.nothingSelected, changes.diff);

        // Selecting a file loads its diff.
        const selected = try c.send(.@"changes.file.select", .{ .path = "a.txt" });
        const diff = switch (selected.view_model.ChangesView.diff) {
            .lines => |lines| lines,
            else => return error.TestExpectedLines,
        };
        try expectEqualStrings("a.txt", diff.path);
        try expectEqual(.{ .up, .down }, .{ diff.lines.items[0].expansion, diff.end.?.expansion });
        try expect(fileNamed(selected.view_model.ChangesView.files.?, "a.txt").?.selected);
        try expectEqual(null, selected.view_model.ChangesView.notice);

        // A commit of one of the two files: the other stays a change.
        const excluded = try c.send(.@"changes.file.toggleInclude", .{ .path = "b.txt" });
        try expectEqual(.none, fileNamed(excluded.view_model.ChangesView.files.?, "b.txt").?.inclusion);
        const committed = try c.commit("Change line six");
        try expectEqual(.ChangesView, committed.view);
        try expectEqual(null, committed.failed);
        const left = committed.view_model.ChangesView.files.?;
        try expectEqual(1, left.len);
        try expectEqualStrings("b.txt", left[0].path);
        try expectEqual(.all, left[0].inclusion);
        try expectEqual(.nothingSelected, committed.view_model.ChangesView.diff);
        try expectEqualStrings("", committed.form.?.checked.CommitMessageForm.fields.summary.?);
        try expect(committed.can(.@"commit.undo"));

        // The commit is in the history.
        const history = try c.send(.@"area.select", .{ .area = .history });
        try expectEqual(.HistoryView, history.view);
        const commits = history.view_model.HistoryView.commits.?;
        try expectEqual(.{ 2, 2 }, .{ commits.total, commits.loaded });
        try expectEqualStrings("Change line six", commits.items[0].summary);
        try expectEqualStrings("Add a", commits.items[1].summary);
        try expect(!commits.items[0].pushed);
        try expect(std.mem.startsWith(u8, commits.items[0].byline.?, "Ada Lovelace · "));
        // Selected, it shows its author and the files it changes.
        const picked = try c.send(.@"commit.select", .{ .shas = &.{commits.items[0].sha} });
        try expectEqual(null, picked.failed);
        const details = picked.view_model.HistoryView;
        try expectEqualStrings("Ada Lovelace <ada@example.com>", details.commit.?.author.?);
        try expectEqual(1, details.files.?.len);
        try expectEqualStrings("a.txt", details.files.?[0].path);
        try expectEqual(.modified, details.files.?[0].kind);
        try expectEqualStrings("Change line six\n", try s.git("work", &.{ "log", "-1", "--format=%s" }));
        try expectEqualStrings("M\ta.txt\n", try s.git("work", &.{ "show", "--format=", "--name-status", "HEAD" }));

        // Undoing it brings the change and the message back.
        _ = try c.send(.@"area.select", .{ .area = .changes });
        const asked = try c.send(.@"commit.undo", {});
        const undone = if (asked.view == .ChangesView) asked else try c.send(.@"dialog.submit", {});
        try expectEqual(.ChangesView, undone.view);
        try expectEqual(2, undone.view_model.ChangesView.files.?.len);
        try expectEqualStrings("Change line six", undone.form.?.checked.CommitMessageForm.fields.summary.?);
        try expectEqual(1, undone.status.totalCommits);
    }

    // The next start, after no quit saved a window, opens the window of none, whose list opens
    // the repository.
    try s.restart();
    const c = try Core.create(s);
    defer c.destroy();
    try expectEqual(.NoRepositoriesView, (try c.start()).view);
    _ = try c.send(.@"repositoryList.open", {});
    const again = try c.send(.@"repository.select", .{ .repository = repo });
    try expectEqual(.ChangesView, again.view);
    try expectEqualStrings(repo, again.current.?);
    try expectEqual(2, again.view_model.ChangesView.files.?.len);
    try expectEqual(1, again.status.version); // numbered anew by the executors of this start
}

test "a failed operation shows what git said, and a concurrent one leaves a notice" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/a.txt", "changed\n");
    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    try expectEqual(.NoRepositoriesView, (try c.start()).view);

    // A folder that is no repository: the dialog's error, from git.
    try s.write("plain/file.txt", "x\n");
    const refused = try c.addRepository(try s.path("plain"));
    try expectEqualStrings("Git.Failed", refused.failed.?);
    try expect(std.mem.find(u8, refused.cause, "not a git repository") != null);
    try expectEqual(null, refused.current);

    // Back in the blank slate, the real one opens.
    var seen = refused;
    while (seen.view != .NoRepositoriesView) seen = try c.send(.@"dialog.cancel", {});
    try expectEqual(.ChangesView, (try c.addRepository(repo)).view);

    // A commit a hook refuses fails with what the hook printed, and the change stays.
    try s.write("work/.git/hooks/pre-commit", "#!/bin/sh\necho 'the hook says no' >&2\nexit 1\n");
    try makeExecutable(s, "work/.git/hooks/pre-commit");
    const failed = try c.commit("Change a");
    try expectEqualStrings("Git.Failed", failed.failed.?);
    try expect(std.mem.find(u8, failed.cause, "the hook says no") != null);
    try expectEqual(1, failed.status.totalCommits);

    // The change is taken back behind the app's back: the status that comes with the diff says so.
    while (seen.view != .ChangesView) seen = try c.send(.@"dialog.cancel", {});
    try s.remove("work/.git/hooks/pre-commit");
    _ = try s.git("work", &.{ "checkout", "--quiet", "HEAD", "--", "a.txt" });
    const gone = try c.send(.@"changes.file.select", .{ .path = "a.txt" });
    try expectEqual(0, gone.status.changes.len);
    try expectEqual(.noChanges, gone.view_model.ChangesView.diff);
    try expectEqual(null, gone.view_model.ChangesView.notice);

    // No dialog shows the failure of a concurrent operation: it is a notice of the view.
    _ = try c.send(.@"area.select", .{ .area = .history });
    const no_commit: []const []const u8 = &.{"0000000000000000000000000000000000000000"};
    const unknown = try c.send(.@"commit.select", .{ .shas = no_commit });
    try expectEqual(.HistoryView, unknown.view);
    const failure = unknown.failure.?;
    try expectEqual(.@"Op.LoadDiff", failure.op);
    try expectEqual(.@"Git.Failed", failure.err.name);
    try expect(failure.err.cause.len != 0);
    try expectEqualStrings(failure.text, unknown.view_model.HistoryView.notice.?.text);
}

/// The rows of the diff shown, which must have lines.
fn diffRows(seen: *const Seen) ![]const t.DiffRow {
    return switch (seen.view_model.ChangesView.diff) {
        .lines => |lines| lines.lines.items,
        else => error.TestExpectedLines,
    };
}

fn hunkCount(rows: []const t.DiffRow) usize {
    var n: usize = 0;
    for (rows) |row| n += @intFromBool(row.kind == .hunk);
    return n;
}

test "a call that changes the repository shows the diff of the selected file as its commands left it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const twenty = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n14\n15\n16\n17\n18\n19\n20\n";
    try s.commitFile("work", "a.txt", twenty, "Add a");
    try s.write("work/a.txt", "1\ntwo\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n14\n15\n16\n17\n18\n19\n20\n");

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    try expectEqual(.ChangesView, (try c.addRepository(repo)).view);
    try expectEqual(null, (try c.commit("Change line two")).failed);

    // A change far from the one committed, selected: its diff has one hunk.
    try s.write("work/a.txt", "1\ntwo\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n14\n15\n16\n17\neighteen\n19\n20\n");
    try s.write("work/b.txt", "b\n");
    _ = try c.refresh(repo);
    const selected = try c.send(.@"changes.file.select", .{ .path = "a.txt" });
    try expectEqual(1, hunkCount(try diffRows(&selected)));

    // Undoing the commit makes the change of line two a change again: the diff shown has both,
    // with the file still selected and no new selection.
    const asked = try c.send(.@"commit.undo", {});
    const undone = if (asked.view == .ChangesView) asked else try c.send(.@"dialog.submit", {});
    try expectEqual(null, undone.failed);
    try expectEqual(.ChangesView, undone.view);
    try expectEqual(1, undone.status.totalCommits);
    try expect(fileNamed(undone.view_model.ChangesView.files.?, "a.txt").?.selected);
    const rows = try diffRows(&undone);
    try expectEqual(2, hunkCount(rows));
    for (rows) |row| {
        if (row.kind == .added and std.mem.eql(u8, row.text, "two")) break;
    } else return error.TestExpectedLineTwo;

    // Discarding the file: it is no change any more, and the selection clears.
    _ = try c.send(.@"changes.file.contextMenu", .{ .path = "a.txt" });
    const confirm = try c.send(.@"changes.file.discard", {});
    const discarded = if (confirm.view == .ChangesView) confirm else try c.send(.@"dialog.submit", {});
    try expectEqual(null, discarded.failed);
    try expectEqual(.ChangesView, discarded.view);
    try expectEqual(null, fileNamed(discarded.view_model.ChangesView.files.?, "a.txt"));
    try expectEqual(.nothingSelected, discarded.view_model.ChangesView.diff);
    try expectEqualStrings(twenty, try s.read("work/a.txt"));
}

test "a file added with intent only is new, and discarding it deletes it and its entry of the index" {
    // As a patch of picked lines that failed leaves it
    // (docs/adr/index.md#0186).
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/n.txt", "n\n");
    _ = try s.git("work", &.{ "add", "--intent-to-add", "--", "n.txt" });

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    const added = try c.addRepository(repo);
    try expectEqual(.added, added.status.changes[0].kind);
    try expectEqual(.new, fileNamed(added.view_model.ChangesView.files.?, "n.txt").?.kind);

    _ = try c.send(.@"changes.file.contextMenu", .{ .path = "n.txt" });
    const confirm = try c.send(.@"changes.file.discard", {});
    const discarded = if (confirm.view == .ChangesView) confirm else try c.send(.@"dialog.submit", {});
    try expectEqual(null, discarded.failed);
    try expectEqual(0, discarded.status.changes.len);
    try expect(!try s.exists("work/n.txt"));
    try expectEqualStrings("", try s.git("work", &.{ "ls-files", "--", "n.txt" }));
}

fn makeExecutable(s: *Sandbox, sub: []const u8) !void {
    var file = try Io.Dir.cwd().openFile(s.io, try s.path(sub), .{ .mode = .read_write });
    defer file.close(s.io);
    try file.setPermissions(s.io, .executable_file);
}

test "fetch, pull and push against a remote, with a push the remote refuses" {
    const s = try Sandbox.create();
    defer s.destroy();
    // A bare repository as the remote, and two clones of it.
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    const origin = try s.path("origin.git");
    _ = try s.git("", &.{ "clone", "--quiet", origin, "other" });
    try s.identify("other");
    try s.commitFile("other", "a.txt", "a\n", "Add a");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    _ = try s.git("", &.{ "clone", "--quiet", origin, "work" });
    try s.identify("work");
    const repo = try s.path("work");
    try s.commitFile("work", "b.txt", "b\n", "Add b");

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    const added = try c.addRepository(repo);
    try expectEqual(.ChangesView, added.view);
    try expect(added.status.remote);
    try expectEqualStrings("main", added.status.defaultBranch);
    try expectEqual(1, added.status.published.len);
    try expectEqual(.{ 1, 0 }, .{ added.status.ahead, added.status.behind });
    try expect(!added.status.commits[0].pushed and added.status.commits[1].pushed);

    // Push: the commit is on the remote, and git's progress was shown on the way.
    const pushed = try c.send(.@"remote.push", {});
    try expectEqual(null, pushed.failed);
    try expectEqual(.{ 0, 0 }, .{ pushed.status.ahead, pushed.status.behind });
    try expect(pushed.status.commits[0].pushed);
    try expect(pushed.progress);
    try expectEqualStrings("Add b\n", try s.git("origin.git", &.{ "log", "-1", "--format=%s", "main" }));

    // Someone else pushes: a fetch sees it, a pull brings it.
    _ = try s.git("other", &.{ "pull", "--quiet", "--no-rebase", "origin", "main" });
    try s.commitFile("other", "c.txt", "c\n", "Add c");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    const fetched = try c.send(.@"remote.fetch", {});
    try expectEqual(.{ 0, 1 }, .{ fetched.status.ahead, fetched.status.behind });
    try expect(!try s.exists("work/c.txt"));
    const pulled = try c.send(.@"remote.pull", {});
    try expectEqual(null, pulled.failed);
    try expectEqual(.{ 0, 0 }, .{ pulled.status.ahead, pulled.status.behind });
    try expectEqual(3, pulled.status.totalCommits);
    try expect(try s.exists("work/c.txt"));

    // Both sides commit: the remote refuses the push, and the dialog says so.
    try s.commitFile("other", "d.txt", "d\n", "Add d");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    try s.write("work/e.txt", "e\n");
    try expectEqual(1, (try c.refresh(repo)).status.changes.len);
    const committed = try c.commit("Add e");
    try expectEqual(1, committed.status.ahead);
    const rejected = try c.send(.@"remote.push", {});
    try expectEqual(.PushRejectedDialog, rejected.view);
    try expectEqualStrings("Git.PushRejected", rejected.failed.?);
    try expectEqual(1, rejected.status.ahead);
    try expect(rejected.status.version > committed.status.version);

    // A new branch is published with its upstream.
    var seen = rejected;
    while (seen.view != .ChangesView) seen = try c.send(.@"dialog.cancel", {});
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    const on_topic = try c.refresh(repo);
    try expectEqualStrings("topic", on_topic.status.branch);
    try expect(on_topic.can(.@"remote.push"));
    const published = try c.send(.@"remote.push", {});
    try expectEqual(null, published.failed);
    try expectEqual(2, published.status.published.len);
    try expectEqualStrings("origin/topic\n", try s.git("work", &.{ "rev-parse", "--abbrev-ref", "topic@{upstream}" }));
}

test "a fetch from a remote over HTTP that wants a password asks in its dialog, and fetches with the answer" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const remotes = @import("remotes_that_ask.zig");
    const s = try Sandbox.create();
    defer s.destroy();
    try s.askThroughHelper();
    var remote = try remotes.HttpRemote.listen(s);
    defer remote.deinit(s.io);
    const sha = try remotes.HttpRemote.makeRepository(s);
    var serving = try s.io.concurrent(remotes.HttpRemote.serve, .{ &remote, s.io });
    defer serving.cancel(s.io) catch {};
    // A clone of the repository the remote serves, which fetches from it.
    _ = try s.git("", &.{ "clone", "--quiet", "source", "work" });
    _ = try s.git("work", &.{ "remote", "set-url", "origin", try remote.url(s) });
    try s.identify("work");
    const repo = try s.path("work");

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    try expectEqual(.ChangesView, (try c.addRepository(repo)).view);
    _ = c.host.send(c.window, .@"remote.fetch", {}, null);
    const asked = try c.recorder.until(.SignInDialog);
    const host = try s.arena().print("127.0.0.1:{d}", .{remote.port()});
    try expectEqualStrings(try s.arena().print("Sign in to {s}", .{host}), asked.view_model.SignInDialog.title);
    try expect(!asked.can(.@"dialog.submit"));
    _ = c.host.edit(c.window, .{ .SignInDialog = .{ .username = "ada", .password = .{ .text = "secret" } } }, null);
    const fetched = try c.send(.@"dialog.submit", {});
    try expectEqual(.ChangesView, fetched.view);
    try expectEqual(null, fetched.failed);
    try expectEqual(null, fetched.failure);
    try expectEqualStrings(sha, std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "origin/main" }), "\n"));
    try expectEqual(0, s.executors.asking.?.commands.items.len);
}

test "a pull that ends in conflicts opens the conflicts, with the status git left" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    const origin = try s.path("origin.git");
    _ = try s.git("", &.{ "clone", "--quiet", origin, "other" });
    try s.identify("other");
    try s.commitFile("other", "a.txt", "base\n", "Add a");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    _ = try s.git("", &.{ "clone", "--quiet", origin, "work" });
    try s.identify("work");
    try s.commitFile("other", "a.txt", "theirs\n", "Change a there");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a here");
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    const added = try c.addRepository(try s.path("work"));
    try expectEqual(.{ 1, 1 }, .{ added.status.ahead, added.status.behind });
    const pulled = try c.send(.@"remote.pull", {});
    try expectEqual(.ConflictsDialog, pulled.view);
    try expectEqualStrings("Git.MergeConflict", pulled.failed.?);
    try expectEqual(.merge, pulled.status.operation.?);
    try expectEqual(1, pulled.status.conflicts.len);
    try expectEqualStrings("a.txt", pulled.view_model.ConflictsDialog.conflicts.?[0].path);
}

test "a restored stash that conflicts shows the changes and their banner, has no abort, and is dropped" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    try s.write("work/a.txt", "stashed\n");
    // A stash of main, as GitHub Desktop makes it (ADR 0247).
    _ = try s.git("work", &.{ "stash", "push", "--quiet", "-m", "!!GitHub_Desktop<main>" });
    try s.commitFile("work", "a.txt", "committed\n", "Change a");

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    const added = try c.addRepository(repo);
    try expect(added.status.stash);
    _ = try c.send(.@"area.select", .{ .area = .stash });
    const restored = try c.send(.@"stash.restore", {});
    // The changes, with their banner, as GitHub Desktop shows them (ADR 0248).
    try expectEqual(.ChangesView, restored.view);
    try expectEqualStrings("Git.MergeConflict", restored.failed.?);
    try expectEqual(.conflictsLeft, restored.status.operation.?);
    // Dropped, as GitHub Desktop drops a stash restored with conflicts.
    try expect(!restored.status.stash);
    try expectEqual(.conflictsLeft, restored.view_model.ChangesView.banner.?.operation);
    const opened = try c.send(.@"conflicts.view", {});
    try expectEqualStrings("a.txt", opened.view_model.ConflictsDialog.conflicts.?[0].path);
    try expect(!opened.can(.@"operation.continue"));
    // Nothing to abort (ADR 0248): the dialog has no such button.
    try expect(!opened.can(.@"operation.abort"));
    try expectEqual(null, opened.view_model.ConflictsDialog.abortButton);

    const resolved = try c.send(.@"conflict.useHead", .{ .path = "a.txt" });
    try expectEqual(null, resolved.failed);
    try expectEqual(null, resolved.status.operation);
    try expectEqual(0, resolved.status.conflicts.len);
    try expect(!resolved.status.stash);
    try expectEqualStrings("committed\n", try s.read("work/a.txt"));
}

test "a rebase over changes whose restore conflicts shows the changes and their banner, and no dialog" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    try s.commitFile("work", "a.txt", "committed\n", "Change a");
    _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
    try s.write("work/a.txt", "mine\n");

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    _ = try c.addRepository(repo);
    _ = try c.send(.@"branch.rebase.open", {});
    _ = try c.edit(.{ .RebaseDialog = .{ .branch = "main" } });
    const asked = try c.send(.@"dialog.submit", {});
    try expectEqual(.StashBeforeRebaseDialog, asked.view);
    // Rebased onto main, which changed the file the stash holds: the restore conflicts, the
    // dialogs close, and the changes show the conflicts with their banner (ADR 0248).
    const rebased = try c.send(.@"dialog.submit", {});
    try expectEqual(.ChangesView, rebased.view);
    try expectEqualStrings("Git.MergeConflict", rebased.failed.?);
    try expectEqual(.conflictsLeft, rebased.status.operation.?);
    try expect(!rebased.status.stash);
    try expectEqual(.conflictsLeft, rebased.view_model.ChangesView.banner.?.operation);
    // The rebase is done: no notice.
    try expectEqual(null, rebased.view_model.ChangesView.notice);
    try expectEqualStrings("Change a\n", try s.git("work", &.{ "log", "-1", "--format=%s" }));
}

test "a branch is created and checked out, renamed, switched to over changes, and deleted while current" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "other" });
    try s.commitFile("work", "a.txt", "a on other\n", "Change a on other");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    try expectEqual(.ChangesView, (try c.addRepository(repo)).view);

    // Created from the dialog, then checked out: there is nothing to carry along.
    _ = try c.send(.@"branch.new.open", {});
    _ = try c.edit(.{ .CreateBranchDialog = .{ .name = "hot fix" } });
    const created = try c.send(.@"dialog.submit", {});
    try expectEqual(null, created.failed);
    try expectEqual(.ChangesView, created.view);
    try expectEqualStrings("hot-fix", created.status.branch);
    try expectEqual(3, created.status.branches.len);
    try expectEqualStrings("hot-fix\n", try s.git("work", &.{ "branch", "--show-current" }));

    // Renamed, as the current branch.
    _ = try c.send(.@"branch.rename.open", {});
    _ = try c.edit(.{ .RenameBranchDialog = .{ .name = "hotfix" } });
    const renamed = try c.send(.@"dialog.submit", {});
    try expectEqual(null, renamed.failed);
    try expectEqualStrings("hotfix", renamed.status.branch);

    // A change the switch would overwrite, which git refuses to carry: it is stashed, the branch
    // switched, and the change restored there, where it conflicts. The dialog closes, and the
    // changes show the conflict with its banner (ADR 0248).
    try s.write("work/a.txt", "a, changed\n");
    _ = try c.refresh(repo);
    const asked = try c.send(.@"branch.checkout", .{ .branch = "other" });
    const brought = if (asked.view == .SwitchBranchDialog)
        try c.send(.@"branch.switch.submit", .{ .changes = .bring })
    else
        asked;
    try expectEqualStrings("Git.MergeConflict", brought.failed.?);
    try expectEqual(.ChangesView, brought.view);
    try expectEqualStrings("other", brought.status.branch);
    try expectEqual(.conflictsLeft, brought.view_model.ChangesView.banner.?.operation);
    try expectEqualStrings("", try s.git("work", &.{ "stash", "list" }));

    // Deleted while current, once the conflict is resolved as other has it: the default branch is
    // checked out first, with the change along.
    _ = try s.git("work", &.{ "checkout", "--quiet", "HEAD", "--", "a.txt" });
    try s.write("work/b.txt", "b\n");
    _ = try c.refresh(repo);
    const dialog = try c.send(.@"branch.delete.open", {});
    try expectEqual(.DeleteBranchDialog, dialog.view);
    const deleted = try c.send(.@"branch.delete.submit", .{ .deleteRemote = false });
    try expectEqual(null, deleted.failed);
    try expectEqual(.ChangesView, deleted.view);
    try expectEqualStrings("main", deleted.status.branch);
    try expectEqual(2, deleted.status.branches.len);
    try expectEqual(1, deleted.status.changes.len);
}

test "a merge that stops at a conflict opens the conflicts, and is continued once a side is taken" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    _ = try c.addRepository(repo);
    const dialog = try c.send(.@"branch.merge.open", {});
    try expectEqual(.MergeDialog, dialog.view);
    _ = try c.edit(.{ .MergeDialog = .{ .branch = "topic", .mergeOrSquash = .merge } });
    const stopped = try c.send(.@"dialog.submit", {});
    try expectEqual(.ConflictsDialog, stopped.view);
    try expectEqualStrings("Git.MergeConflict", stopped.failed.?);
    try expectEqual(.merge, stopped.status.operation.?);
    try expectEqualStrings("a.txt", stopped.view_model.ConflictsDialog.conflicts.?[0].path);
    try expect(!stopped.can(.@"operation.continue"));

    var resolved = try c.send(.@"conflict.useIncoming", .{ .path = "a.txt" });
    try expectEqual(0, resolved.status.conflicts.len);
    try expect(resolved.can(.@"operation.continue"));
    // The file resolved is a row under the conflicted ones, whose undo makes it conflicted again
    // (docs/adr/index.md#0173).
    const row = resolved.view_model.ConflictsDialog.resolved[0];
    try expectEqualStrings("a.txt", row.path);
    try expectEqualStrings("Resolved", row.resolution);
    const undone = try c.send(.@"conflict.undo", .{ .path = "a.txt" });
    try expectEqual(null, undone.failed);
    try expectEqual(0, undone.view_model.ConflictsDialog.resolved.len);
    const again = undone.view_model.ConflictsDialog.conflicts.?[0];
    // The one local branch at MERGE_HEAD names the merged side (ADR 0246).
    try expectEqualStrings("Modified on main and on topic", again.conflict);
    try expect(std.mem.find(u8, try s.read("work/a.txt"), "<<<<<<<") != null);
    resolved = try c.send(.@"conflict.useIncoming", .{ .path = "a.txt" });
    try expectEqual(1, resolved.view_model.ConflictsDialog.resolved.len);
    const continued = try c.send(.@"operation.continue", {});
    try expectEqual(null, continued.failed);
    try expectEqual(null, continued.status.operation);
    try expectEqualStrings("Merge branch 'topic'", continued.status.commits[0].summary);
    try expectEqualStrings("theirs\n", try s.read("work/a.txt"));
}

test "a merge whose side taken was undone is given up" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    _ = try c.addRepository(repo);
    _ = try c.send(.@"branch.merge.open", {});
    _ = try c.edit(.{ .MergeDialog = .{ .branch = "topic", .mergeOrSquash = .merge } });
    _ = try c.send(.@"dialog.submit", {});
    _ = try c.send(.@"conflict.useHead", .{ .path = "a.txt" });
    const undone = try c.send(.@"conflict.undo", .{ .path = "a.txt" });
    try expectEqual(null, undone.failed);
    _ = try c.send(.@"dialog.cancel", {});
    _ = try c.send(.@"conflicts.view", {});
    const asked = try c.send(.@"operation.abort", {});
    try expectEqual(.ConfirmAbortOperationDialog, asked.view);
    const aborted = try c.send(.@"dialog.submit", {});
    try expectEqual(null, aborted.failed);
    try expectEqual(null, aborted.status.operation);
    try expectEqual(.ChangesView, aborted.view);
}

test "a git am that stops in a terminal is named applying patches, and is continued once resolved" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    _ = try s.git("work", &.{ "format-patch", "--quiet", "-o", "../patches", "HEAD~1" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    try s.gitFails("work", &.{ "am", "--quiet", "--3way", "../patches/0001-Change-a-on-topic.patch" });

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    const added = try c.addRepository(repo);
    try expectEqual(.am, added.status.operation.?);
    try expect(!added.status.editing);
    const banner = added.view_model.ChangesView.banner.?;
    try expectEqual(.am, banner.operation);
    try expectEqualStrings("Resolve 1 conflicted file to continue applying patches", banner.text);

    const dialog = try c.send(.@"conflicts.view", {});
    const model = dialog.view_model.ConflictsDialog;
    try expectEqualStrings("Resolve conflicts before Applying Patches", model.title);
    try expectEqualStrings("Modified on main and in the patch", model.conflicts.?[0].conflict);
    try expectEqualStrings("Use the modified file from main", model.conflicts.?[0].useHead);
    try expectEqualStrings("Use the modified file from the patch", model.conflicts.?[0].useIncoming.?);
    try expectEqualStrings("Abort Applying Patches", model.abortButton.?);
    try expectEqualStrings("Continue Applying Patches", model.continueButton.?);
    try expect(!dialog.can(.@"operation.continue"));
    try expectEqual(M.reasonOf(.canContinue, .conflicted), dialog.withheldOf(.@"operation.continue").?.reason);

    const asked = try c.send(.@"operation.abort", {});
    const confirmation = asked.view_model.ConfirmAbortOperationDialog.confirmation;
    try expectEqualStrings("Abort applying patches", confirmation.title);
    try expectEqualStrings("Abort applying patches", confirmation.primary);
    _ = try c.send(.@"dialog.cancel", {});

    const resolved = try c.send(.@"conflict.useIncoming", .{ .path = "a.txt" });
    try expect(resolved.can(.@"operation.continue"));
    const continued = try c.send(.@"operation.continue", {});
    try expectEqual(null, continued.failed);
    try expectEqual(null, continued.status.operation);
    try expectEqualStrings("Change a on topic", continued.status.commits[0].summary);
}

test "a git am stopped in a terminal at a patch that doesn't apply says so, withholds continuing, and skips the patch" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    try s.commitFile("work", "e.txt", "e\n", "Add e on topic");
    _ = try s.git("work", &.{ "format-patch", "--quiet", "-o", "../patches", "HEAD~2" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    try s.gitFails("work", &.{
        "am", "--quiet", "../patches/0001-Change-a-on-topic.patch", "../patches/0002-Add-e-on-topic.patch",
    });

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    const added = try c.addRepository(repo);
    try expect(added.status.patchNotApplied);
    try expectEqualStrings(
        "The patch \u{201c}Change a on topic\u{201d} is not applied: skip it, or abort applying patches",
        added.view_model.ChangesView.banner.?.text,
    );

    const dialog = try c.send(.@"conflicts.view", {});
    const model = dialog.view_model.ConflictsDialog;
    try expectEqualStrings("Patch not applied", model.title);
    try expectEqualStrings(
        "None of the changes of \u{201c}Change a on topic\u{201d} are in main: they don't apply to its files, " ++
            "or each conflict was resolved to main's side.",
        model.summary.?,
    );
    try expectEqual(0, model.conflicts.?.len);
    try expectEqual(null, model.elsewhere);
    try expectEqualStrings("Skip Patch", model.skipButton.?);
    try expectEqual(null, model.continueButton);
    try expectEqualStrings("Abort Applying Patches", model.abortButton.?);
    try expect(dialog.can(.@"operation.skip"));
    try expect(!dialog.can(.@"operation.continue"));
    const held = dialog.withheldOf(.@"operation.continue").?;
    try expectEqual(M.reasonOf(.canContinue, .patchNotApplied), held.reason);
    try expectEqualStrings("None of the patch's changes are applied: skip it instead", held.why);

    // Skipped, the next patch is applied, and nothing waits.
    const skipped = try c.send(.@"operation.skip", {});
    try expectEqual(null, skipped.failed);
    try expectEqual(.ChangesView, skipped.view);
    try expectEqual(null, skipped.status.operation);
    try expect(!skipped.status.patchNotApplied);
    try expectEqualStrings("Add e on topic", skipped.status.commits[0].summary);
    try expectEqualStrings("Change a on main", skipped.status.commits[1].summary);
}

test "a patch whose conflict is resolved to the branch's side in the dialog is not applied, and is skipped" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "base\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    _ = try s.git("work", &.{ "format-patch", "--quiet", "-o", "../patches", "HEAD~1" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "a.txt", "ours\n", "Change a on main");
    try s.gitFails("work", &.{ "am", "--quiet", "--3way", "../patches/0001-Change-a-on-topic.patch" });

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    _ = try c.addRepository(repo);
    _ = try c.send(.@"conflicts.view", {});
    const resolved = try c.send(.@"conflict.useHead", .{ .path = "a.txt" });
    try expect(resolved.status.patchNotApplied);
    const model = resolved.view_model.ConflictsDialog;
    try expectEqualStrings("Patch not applied", model.title);
    // The file resolved has no row: the dialog says what the patch is.
    try expectEqual(0, model.resolved.len);
    try expect(!resolved.can(.@"operation.continue"));
    const skipped = try c.send(.@"operation.skip", {});
    try expectEqual(null, skipped.failed);
    try expectEqual(null, skipped.status.operation);
    try expectEqualStrings("Change a on main", skipped.status.commits[0].summary);
}

test "a skip or a continue that stops at the next patch is done, and the dialog shows the next stop" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/a.txt", "base\n");
    try s.write("work/b.txt", "base\n");
    _ = try s.git("work", &.{ "add", "." });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Add a and b" });
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a on topic");
    try s.commitFile("work", "b.txt", "theirs\n", "Change b on topic");
    _ = try s.git("work", &.{ "format-patch", "--quiet", "-o", "../patches", "HEAD~2" });
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.write("work/a.txt", "ours\n");
    try s.write("work/b.txt", "ours\n");
    _ = try s.git("work", &.{ "commit", "--quiet", "-a", "-m", "Change a and b on main" });
    const first = "../patches/0001-Change-a-on-topic.patch";
    const second = "../patches/0002-Change-b-on-topic.patch";
    // Without three-way merges, neither patch applies: the first is skipped, and git stops at the
    // second. The skip is done, with no failure, and the dialog stays with the next stop
    // (docs/adr/index.md#0187).
    try s.gitFails("work", &.{ "am", "--quiet", first, second });

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    _ = try c.addRepository(repo);
    _ = try c.send(.@"conflicts.view", {});
    const skipped = try c.send(.@"operation.skip", {});
    try expectEqual(null, skipped.failed);
    try expectEqual(.ConflictsDialog, skipped.view);
    try expect(skipped.status.patchNotApplied);
    try expectEqualStrings("Change b on topic", skipped.status.patch.?);
    try expectEqualStrings("Skip Patch", skipped.view_model.ConflictsDialog.skipButton.?);
    const over = try c.send(.@"operation.skip", {});
    try expectEqual(null, over.failed);
    try expectEqual(.ChangesView, over.view);
    try expectEqual(null, over.status.operation);

    // With three-way merges, both conflict: the first resolved and continued, git commits it and
    // stops at the second's conflict, which the dialog shows.
    try s.gitFails("work", &.{ "am", "--quiet", "--3way", first, second });
    _ = try c.refresh(repo);
    _ = try c.send(.@"conflicts.view", {});
    _ = try c.send(.@"conflict.useIncoming", .{ .path = "a.txt" });
    const continued = try c.send(.@"operation.continue", {});
    try expectEqual(null, continued.failed);
    try expectEqual(.ConflictsDialog, continued.view);
    try expectEqual(.am, continued.status.operation.?);
    try expectEqualStrings("Change a on topic", continued.status.commits[0].summary);
    try expectEqualStrings("b.txt", continued.view_model.ConflictsDialog.conflicts.?[0].path);
    try expect(!continued.can(.@"operation.continue"));
    _ = try c.send(.@"conflict.useIncoming", .{ .path = "b.txt" });
    const done = try c.send(.@"operation.continue", {});
    try expectEqual(null, done.failed);
    try expectEqual(.ChangesView, done.view);
    try expectEqual(null, done.status.operation);
    try expectEqualStrings("Change b on topic", done.status.commits[0].summary);
}

test "a rebase stopped to edit in a terminal says what it waits for, and is continued once nothing is changed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    const b = std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "HEAD~1" }), "\n");
    const c_sha = std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "HEAD" }), "\n");
    const editor = try s.arena().print("sequence.editor=f() {{ printf 'edit {s}\\npick {s}\\n' > \"$1\"; }}; f", .{
        b, c_sha,
    });
    _ = try s.git("work", &.{ "-c", editor, "rebase", "--quiet", "-i", "HEAD~2" });
    try s.write("work/b.txt", "b, changed\n");

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    const added = try c.addRepository(repo);
    try expectEqual(.rebase, added.status.operation.?);
    try expect(added.status.editing);
    try expectEqualStrings(
        "The rebase stopped so that you can change a commit. " ++
            "Commit or discard your changes to tracked files, then continue.",
        added.view_model.ChangesView.banner.?.text,
    );

    // With a change, continuing is withheld, and the event says why.
    const dialog = try c.send(.@"conflicts.view", {});
    try expect(!dialog.can(.@"operation.continue"));
    try expectEqualStrings("Continue Rebase", dialog.view_model.ConflictsDialog.continueButton.?);
    const held = dialog.withheldOf(.@"operation.continue").?;
    try expectEqual(M.reasonOf(.canContinue, .changesAtEditStop), held.reason);
    try expectEqualStrings("Commit or discard your changes to tracked files to continue the rebase", held.why);

    // Discarded, it is offered, and continued, the rebase is done.
    _ = try s.git("work", &.{ "checkout", "--quiet", "--", "b.txt" });
    const clean = try c.refresh(repo);
    try expect(clean.can(.@"operation.continue"));
    try expectEqual(null, clean.withheldOf(.@"operation.continue"));
    const continued = try c.send(.@"operation.continue", {});
    try expectEqual(null, continued.failed);
    try expectEqual(null, continued.status.operation);
    try expect(!continued.status.editing);
    try expectEqualStrings("Add c", continued.status.commits[0].summary);
}

test "a git command that is told to stop is killed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const Stopper = struct {
        const Self = @This();

        asked: std.atomic.Value(u32) = .init(0),
        fn ask(ctx: *anyopaque) bool {
            const stopper: *Self = @ptrCast(@alignCast(ctx));
            // The third time it is asked, a few waits into the command.
            return stopper.asked.fetchAdd(1, .acq_rel) >= 3;
        }
    };
    var stopper: Stopper = .{};
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = s.root,
        .stop = .{ .ctx = &stopper, .ask = Stopper.ask },
    };
    const began = Io.Clock.awake.now(s.io);
    // An alias that runs a shell command: git waits for it far longer than the test does.
    try std.testing.expectError(error.Canceled, run.out(&.{ "-c", "alias.wait=!sleep 30", "wait" }));
    const took = began.durationTo(Io.Clock.awake.now(s.io));
    try expect(took.toSeconds() < 20);
    try expect(stopper.asked.load(.acquire) >= 4);
}

test "the changes are stashed and the stash dropped; a commit is tagged and its tag deleted" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/a.txt", "a, changed\n");
    try s.write("work/new.txt", "new\n");

    try s.welcome("Ada Lovelace", "ada@example.com");
    const c = try Core.create(s);
    defer c.destroy();
    _ = try c.start();
    try expectEqual(2, (try c.addRepository(repo)).status.changes.len);

    // Stashed, the untracked file too.
    const stashed = try c.send(.@"changes.stashAll", {});
    try expectEqual(null, stashed.failed);
    try expectEqual(.ChangesView, stashed.view);
    try expect(stashed.status.stash);
    try expectEqual(0, stashed.status.changes.len);
    try expect(!try s.exists("work/new.txt"));

    // The stash view lists its files, the untracked one as new.
    const shown = try c.send(.@"area.select", .{ .area = .stash });
    try expectEqual(.StashView, shown.view);
    const files = shown.view_model.StashView.files.?;
    try expectEqual(2, files.len);
    try expectEqualStrings("a.txt", files[0].path);
    try expectEqual(.modified, files[0].kind);
    try expectEqualStrings("new.txt", files[1].path);
    try expectEqual(.new, files[1].kind);

    // Dropped from the stash view, after the prompt if it asks.
    const asked = try c.send(.@"stash.discard", {});
    const dropped = if (asked.view == .ConfirmDiscardStashDialog) try c.send(.@"dialog.submit", {}) else asked;
    try expectEqual(null, dropped.failed);
    try expectEqual(.ChangesView, dropped.view);
    try expect(!dropped.status.stash);
    try expectEqualStrings("", try s.git("work", &.{ "stash", "list" }));

    // Tagged from the commit's menu in the history, and the tag deleted there.
    const sha = (try c.send(.@"area.select", .{ .area = .history })).status.commits[0].sha;
    _ = try c.send(.@"commit.contextMenu", .{ .sha = sha });
    try expectEqual(.CreateTagDialog, (try c.send(.@"commit.createTag", {})).view);
    _ = try c.edit(.{ .CreateTagDialog = .{ .name = "v1.0" } });
    const tagged = try c.send(.@"dialog.submit", {});
    try expectEqual(null, tagged.failed);
    try expectEqualStrings("v1.0", tagged.status.commits[0].tags[0]);
    try expectEqualStrings("tag\n", try s.git("work", &.{ "cat-file", "-t", "v1.0" }));

    _ = try c.send(.@"commit.contextMenu", .{ .sha = sha });
    try expectEqual(.ConfirmDeleteTagDialog, (try c.send(.@"tag.delete", {})).view);
    const untagged = try c.send(.@"dialog.submit", {});
    try expectEqual(null, untagged.failed);
    try expectEqual(0, untagged.status.commits[0].tags.len);
    try expectEqualStrings("", try s.git("work", &.{ "tag", "--list" }));
}
