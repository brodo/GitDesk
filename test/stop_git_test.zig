//! A quit while git runs, and git told to stop, against real git
//! (docs/adr/index.md#0200):
//!
//! - A quit waits for the calls that run. A commit, a rebase and the merge of a pull, each held in
//!   a hook, run to their end: the core says it is quitting and what it waits for, the session
//!   finishes once git ended, the repository is whole, and the log of the session says how each
//!   ended. A fetch is killed, and fetched nothing; a push held in its `pre-push` hook is killed
//!   with the hook, and pushed nothing; a clone held in its `post-checkout` hook is killed with the
//!   hook, and git removes the folder it made.
//! - A command that writes runs to its end through `Host.destroy` too: its executor runs it
//!   shielded from the cancel of its task, and `destroy` waits for it.
//! - A read of the status takes no lock of the index (`GIT_OPTIONAL_LOCKS=0`), so a read killed
//!   in its middle, in its fsmonitor hook, leaves the index as it was and no lock; and git killed as
//!   the executors kill it, with `SIGTERM`, removes a lock it holds. Git runs in a process group of
//!   its own, which the kill ends whole: a clone killed in its `post-checkout` hook ends the hook
//!   too.
//! - A pull told to stop is killed in its fetch, stops between its fetch and its merge, and runs its
//!   merge or its rebase to the end.
//! - A deletion of the current branch and of its branch on the remote, told to stop, runs to its
//!   end: its switch, the deletion on the remote and the local one. One that may ask runs its
//!   command on a task of its own, which is shielded as the effect is: told to stop, the effect
//!   waits for it; its task cancelled, the effect ends, the command goes on, and the executors,
//!   destroyed, wait for it.
//! - A search of the history that a newer search replaces, as the person types, is told to stop,
//!   and its git is killed.
//!
//! A command is held where the test stops it by a hook, by the program that serves the fetch or
//! receives the push, or by a git that waits before one command: each says it began in the file
//! `began` of the sandbox, and waits until the test writes the file `go`.

const std = @import("std");
const Io = std.Io;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const readIn = sandbox.readIn;
const recorder = @import("recorder.zig");
const App = gitdesk_app.App;
const M = gitdesk_app.M;
const t = gitdesk_app.t;
const Rt = gitdesk_app.Rt;
const Host = sandbox.Host;
/// The first window, which the start opens with no repository.
const main = uim.runtime.main_window;
/// The window of the repository added in it, the first, which takes it for its own: what every
/// message to the repository names
/// (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
const added = main;

const Log = uim.MessageLog(M);
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The file a held command writes when it begins to wait.
const began = "began";
/// The file the test writes to let a held command go on.
const go = "go";
/// The file a held command writes when it goes on.
const ended = "ended";

/// A shell command, on one line, that writes `began`, waits for `go`, at most some twenty seconds
/// so that a test that fails leaves nothing waiting, and writes `ended`.
fn holdLine(s: *Sandbox) ![]const u8 {
    return s.arena().print(
        "touch '{s}'; i=0; while [ ! -e '{s}' ] && [ $i -lt 2000 ]; do sleep 0.01; i=$((i+1)); done; touch '{s}'",
        .{ try s.path(began), try s.path(go), try s.path(ended) },
    );
}

const writeScript = Sandbox.writeScript;

/// Installs the hook `name` in the repository `repo`, which holds git where it runs.
fn holdingHook(s: *Sandbox, repo: []const u8, name: []const u8) !void {
    const sub = try std.fs.path.join(s.arena(), &.{ repo, ".git", "hooks", name });
    try writeScript(s, sub, try holdLine(s));
}

/// Waits until the file at the absolute path `path` is there. It reads nothing of the sandbox's
/// arena, which is the test thread's.
fn awaitFile(io: Io, path: []const u8) !void {
    var tries: usize = 0;
    while (true) : (tries += 1) {
        if (Io.Dir.cwd().access(io, path, .{})) |_| return else |_| {}
        if (tries == 4000) return error.TestFileNeverWritten;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
}

/// Lets the held command go on.
fn letGo(io: Io, go_path: []const u8) void {
    Io.Dir.cwd().writeFile(io, .{ .sub_path = go_path, .data = "" }) catch {};
}

/// Lets the held command go on `ms` milliseconds from now, on a thread of its own.
fn letGoAfter(io: Io, go_path: []const u8, ms: i64) void {
    io.sleep(.fromMilliseconds(ms), .awake) catch {};
    letGo(io, go_path);
}

// ---- 1. a quit while git runs ----

/// The events of a host, as far as the test waits for them.
const Events = struct {
    /// The views shown with nothing in flight, in order.
    settled: recorder.Records(M.View) = .{},
    /// What the first event shown while quitting says the core waits for: the words of each call,
    /// one a line.
    waits_for: [256]u8 = undefined,
    waits_len: ?usize = null,
    /// The actions the first event shown while quitting offers.
    offered: usize = 0,
    finished: bool = false,

    fn onEvent(ctx: ?*anyopaque, event: Host.Event, _: Host.Answers) void {
        const r: *Recorder = @ptrCast(@alignCast(ctx.?));
        const e = r.lock();
        defer r.unlock();
        // The first window, which the start opens.
        switch (event) {
            .shown => |shown| if (shown.quit == .waiting) {
                if (e.waits_len != null) return;
                var w: Io.Writer = .fixed(&e.waits_for);
                for (shown.running) |running| w.print("{s}\n", .{running.doing}) catch {};
                e.waits_len = w.end;
                const front = recorder.frontOf(shown.windows);
                e.offered = (if (front) |window| window.actions.len else 0) + shown.app_actions.len;
            } else if (shown.running.len == 0) {
                const top = (recorder.frontOf(shown.windows) orelse return).top() orelse return;
                e.settled.add(std.testing.allocator, top.view);
            },
            .finished => e.finished = true,
            else => {},
        }
    }

    /// `view` shown with nothing in flight, after what was waited for before.
    fn settledAt(e: *Events, view: M.View) !?M.View {
        return e.settled.next(view, same);
    }

    fn same(view: M.View, shown: M.View) bool {
        return shown == view;
    }

    /// What the core says it waits for, once it says it is quitting.
    fn quitting(e: *Events, _: void) !?[]const u8 {
        const len = e.waits_len orelse return null;
        try expectEqual(0, e.offered);
        return e.waits_for[0..len];
    }

    fn finishedYet(e: *Events, _: void) ?void {
        return if (e.finished) {} else null;
    }
};
const Recorder = recorder.Recorder(Events);

/// A core without a shell, with the executors of the sandbox, whose session is recorded.
const Core = struct {
    app: *App,
    rt: *Rt,
    host: ?*Host,
    events: Recorder,
    out: std.Io.Writer.Allocating,
    log: Log,

    fn create(s: *Sandbox) !*Core {
        const gpa = std.testing.allocator;
        const c = try gpa.create(Core);
        errdefer gpa.destroy(c);
        c.* = .{
            .app = App.create(gpa, .every(sandbox.started)),
            .rt = undefined,
            .host = null,
            .events = .{ .io = s.io, .seen = .{} },
            .out = .init(gpa),
            .log = undefined,
        };
        errdefer c.app.destroy();
        errdefer c.out.deinit();
        c.log = .init(&c.out.writer, .{
            .stateDir = s.state_dir,
            .git = s.git_program,
            .gitEnvironment = s.git_environment,
            .started = sandbox.started,
            .utcOffset = 0,
        }, null);
        c.rt = Rt.create(gpa, .of(c.app));
        errdefer c.rt.destroy();
        c.rt.recorder = c.log.recorder();
        c.host = try Host.create(gpa, s.io, c.rt, .{
            .routes = &s.executors.routes,
            .ctx = &c.events,
            .onEvent = Events.onEvent,
        });
        return c;
    }

    /// Destroys the host, if the test has not.
    fn destroy(c: *Core) void {
        if (c.host) |host| host.destroy();
        c.rt.destroy();
        c.app.destroy();
        c.out.deinit();
        c.events.seen.settled.deinit(std.testing.allocator);
        std.testing.allocator.destroy(c);
    }

    /// Waits until `view` is shown with nothing in flight, after what was waited for before.
    fn awaitView(c: *Core, view: M.View) !void {
        _ = try c.events.wait(view, Events.settledAt);
    }

    /// Waits until the core says it is quitting, and returns what it says it waits for.
    fn awaitQuitting(c: *Core) ![]const u8 {
        return c.events.wait({}, Events.quitting);
    }

    fn awaitFinished(c: *Core) !void {
        try c.events.wait({}, Events.finishedYet);
    }

    fn isFinished(c: *Core) bool {
        defer c.events.unlock();
        return c.events.lock().finished;
    }

    /// Opens the repository at `path` through its dialog, in the window it is added in: `added`.
    fn open(c: *Core, path: []const u8) !void {
        const host = c.host.?;
        _ = host.start();
        try c.awaitView(.NoRepositoriesView);
        _ = host.send(main, .@"repository.addLocal.open", {}, null);
        try c.awaitView(.AddLocalRepositoryDialog);
        _ = host.edit(main, .{ .AddLocalRepositoryDialog = .{ .path = path } }, null);
        _ = host.send(main, .@"dialog.submit", {}, null);
        try c.awaitView(.ChangesView);
    }

    /// Quits while the held command waits: the core says it waits for `words`, and doesn't
    /// finish until the command is let go; then the session finishes.
    fn quitWhileHeld(c: *Core, s: *Sandbox, words: []const u8) !void {
        _ = c.host.?.send(main, .@"app.quit", {}, null);
        try expectEqualStrings(words, try c.awaitQuitting());
        try s.io.sleep(.fromMilliseconds(100), .awake);
        try expect(!c.isFinished());
        letGo(s.io, try s.path(go));
        try c.awaitFinished();
    }

    /// The log of the session holds a line that reports how the effect `effect` ended, with a
    /// result: the last message of the call it ended.
    fn expectReported(c: *Core, effect: M.Effect) !void {
        // The core thread writes no line once the host is gone.
        if (c.host) |host| host.destroy();
        c.host = null;
        const written = c.out.written();
        const result = try std.fmt.allocPrint(std.testing.allocator, "{{\"result\":{{\"{t}\"", .{effect});
        defer std.testing.allocator.free(result);
        var lines = std.mem.tokenizeScalar(u8, written, '\n');
        while (lines.next()) |line| {
            if (std.mem.indexOf(u8, line, "\"resolve\"") != null and std.mem.indexOf(u8, line, result) != null) return;
        }
        std.debug.print("no result of {t} in the log:\n{s}\n", .{ effect, written });
        return error.TestExpectedReport;
    }
};

test "a quit during a commit held in its hook waits for git, and the commit is made" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/b.txt", "b\n");
    try holdingHook(s, "work", "pre-commit");
    try s.welcome("Ada Lovelace", "ada@example.com");

    const c = try Core.create(s);
    defer c.destroy();
    errdefer letGo(s.io, s.path(go) catch "");
    try c.open(repo);
    _ = c.host.?.edit(added, .{ .CommitMessageForm = .{ .summary = "Add b" } }, null);
    _ = c.host.?.send(added, .@"commit.submit", {}, null);
    try awaitFile(s.io, try s.path(began));
    try c.quitWhileHeld(s, "Committing\u{2026}\n");
    try expectEqualStrings("Add b\nAdd a\n", try s.git("work", &.{ "log", "--format=%s" }));
    try expect(!try s.exists("work/.git/index.lock"));
    try expectEqual(0, (try s.status(try s.path("work"))).changes.len);
    try c.expectReported(.@"Git.Commit");
}

test "a quit during a rebase held in a hook, taken on its dialog, waits, and every pick is applied" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "feature" });
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    _ = try s.git("work", &.{ "switch", "--quiet", "feature" });
    try s.commitFile("work", "f.txt", "f\n", "Add f");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try holdingHook(s, "work", "post-checkout");
    try s.welcome("Ada Lovelace", "ada@example.com");

    const c = try Core.create(s);
    defer c.destroy();
    errdefer letGo(s.io, s.path(go) catch "");
    try c.open(repo);
    _ = c.host.?.send(added, .@"branch.rebase.open", {}, null);
    try c.awaitView(.RebaseDialog);
    _ = c.host.?.edit(added, .{ .RebaseDialog = .{ .branch = "feature" } }, null);
    // The check for conflicts the branch starts is over before the rebase: the quit waits for
    // the rebase alone.
    try c.awaitView(.RebaseDialog);
    _ = c.host.?.send(added, .@"dialog.submit", {}, null);
    try awaitFile(s.io, try s.path(began));
    try expect(try s.exists("work/.git/rebase-merge"));
    try c.quitWhileHeld(s, "Rebasing\u{2026}\n");
    try expect(!try s.exists("work/.git/rebase-merge"));
    try expectEqualStrings("Add c\nAdd b\nAdd f\nAdd a\n", try s.git("work", &.{ "log", "--format=%s" }));
    try expectEqualStrings("refs/heads/main\n", try s.git("work", &.{ "symbolic-ref", "HEAD" }));
    const status = try s.status(try s.path("work"));
    try expectEqual(null, status.operation);
    try expectEqual(0, status.changes.len);
    try c.expectReported(.@"Git.Rebase");
}

/// `origin.git`, and its clone `work`, which has a commit `Add b` the remote lacks, while the
/// remote has a commit `Add c` the clone has not fetched. The path of `work`.
fn diverged(s: *Sandbox) ![]const u8 {
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "Add a" }});
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("other", "c.txt", "c\n", "Add c");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    return repo;
}

test "a quit during the merge of a pull held in its hook waits, and the pull merges" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try diverged(s);
    // Fetched once by hand, the branch has diverged, and the pull is offered.
    _ = try s.git("work", &.{ "fetch", "--quiet", "origin" });
    try holdingHook(s, "work", "pre-merge-commit");
    try s.welcome("Ada Lovelace", "ada@example.com");

    const c = try Core.create(s);
    defer c.destroy();
    errdefer letGo(s.io, s.path(go) catch "");
    try c.open(repo);
    _ = c.host.?.send(added, .@"remote.pull", {}, null);
    try awaitFile(s.io, try s.path(began));
    try c.quitWhileHeld(s, "Pulling\u{2026}\n");
    try expect(!try s.exists("work/.git/MERGE_HEAD"));
    try expect(!try s.exists("work/.git/index.lock"));
    try expectEqualStrings(
        try s.git("origin.git", &.{ "rev-parse", "main" }),
        try s.git("work", &.{ "rev-parse", "HEAD^2" }),
    );
    const status = try s.status(repo);
    try expectEqual(.{ 2, 0 }, .{ status.ahead, status.behind });
    try expectEqual(null, status.operation);
    try expectEqual(0, status.changes.len);
    try c.expectReported(.@"Git.Pull");
}

test "a quit during a fetch kills it, and nothing is fetched" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try diverged(s);
    const remote = try s.git("work", &.{ "rev-parse", "origin/main" });
    _ = try s.git("work", &.{
        "config", "remote.origin.uploadpack", try s.arena().print("{s}; git-upload-pack", .{try holdLine(s)}),
    });
    try s.welcome("Ada Lovelace", "ada@example.com");

    const c = try Core.create(s);
    defer c.destroy();
    defer letGo(s.io, s.path(go) catch "");
    try c.open(repo);
    _ = c.host.?.send(added, .@"remote.fetch", {}, null);
    try awaitFile(s.io, try s.path(began));
    _ = c.host.?.send(main, .@"app.quit", {}, null);
    try expectEqualStrings("Fetching\u{2026}\n", try c.awaitQuitting());
    // The fetch is killed though the remote never answers.
    try c.awaitFinished();
    try expectEqualStrings(remote, try s.git("work", &.{ "rev-parse", "origin/main" }));
    try expect(!try s.exists("work/.git/index.lock"));
}

/// A hook that says which process it is, and then holds git.
fn heldHookScript(s: *Sandbox, pid_file: []const u8) ![]const u8 {
    return s.arena().print("{s}; {s}", .{ try s.pidLine(pid_file), try holdLine(s) });
}

test "a quit during a push held in its pre-push hook kills it with the hook, and nothing is pushed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "Add a" }});
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    const remote = try s.git("origin.git", &.{ "rev-parse", "main" });
    const hook_pid = "hook-pid";
    try writeScript(s, "work/.git/hooks/pre-push", try heldHookScript(s, hook_pid));
    try s.welcome("Ada Lovelace", "ada@example.com");

    const c = try Core.create(s);
    defer c.destroy();
    defer letGo(s.io, s.path(go) catch "");
    try c.open(repo);
    _ = c.host.?.send(added, .@"remote.push", {}, null);
    try awaitFile(s.io, try s.path(began));
    _ = c.host.?.send(main, .@"app.quit", {}, null);
    try expectEqualStrings("Pushing\u{2026}\n", try c.awaitQuitting());
    // The push is killed though its hook never ends, and the hook with it.
    try c.awaitFinished();
    try s.expectGone(hook_pid);
    try expect(!try s.exists(ended));
    try expectEqualStrings(remote, try s.git("origin.git", &.{ "rev-parse", "main" }));
    try expectEqualStrings(remote, try s.git("work", &.{ "rev-parse", "origin/main" }));
    try expect(!try s.exists("work/.git/index.lock"));
}

test "a quit during a clone held in its post-checkout hook kills it with the hook, and leaves no clone" {
    const s = try Sandbox.create();
    defer s.destroy();
    const origin = try s.init("origin");
    try s.commitFile("origin", "a.txt", "a\n", "Add a");
    // The hooks of every repository git makes come from the template of the global config.
    const hook_pid = "hook-pid";
    try writeScript(s, "template/hooks/post-checkout", try heldHookScript(s, hook_pid));
    _ = try s.git("", &.{ "config", "--global", "init.templateDir", try s.path("template") });
    try Io.Dir.cwd().createDirPath(s.io, try s.path("clones"));
    try s.welcome("Ada Lovelace", "ada@example.com");

    const c = try Core.create(s);
    defer c.destroy();
    defer letGo(s.io, s.path(go) catch "");
    const host = c.host.?;
    _ = host.start();
    try c.awaitView(.NoRepositoriesView);
    _ = host.send(main, .@"repository.clone.open", {}, null);
    try c.awaitView(.CloneRepositoryDialog);
    _ = host.edit(main, .{ .CloneRepositoryDialog = .{ .source = origin, .path = try s.path("clones") } }, null);
    _ = host.send(main, .@"dialog.submit", {}, null);
    try awaitFile(s.io, try s.path(began));
    try expect(try s.exists("clones/origin/.git"));
    _ = host.send(main, .@"app.quit", {}, null);
    try expectEqualStrings("Cloning\u{2026}\n", try c.awaitQuitting());
    try c.awaitFinished();
    try s.expectGone(hook_pid);
    try expect(!try s.exists(ended));
    // git removes the folder it made of a clone that is killed.
    try expect(!try s.exists("clones/origin"));
}

test "a commit runs to its end through destroy, which waits for it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/b.txt", "b\n");
    try holdingHook(s, "work", "pre-commit");
    try s.welcome("Ada Lovelace", "ada@example.com");

    const c = try Core.create(s);
    defer c.destroy();
    const go_path = try s.path(go);
    errdefer letGo(s.io, go_path);
    try c.open(repo);
    _ = c.host.?.edit(added, .{ .CommitMessageForm = .{ .summary = "Add b" } }, null);
    _ = c.host.?.send(added, .@"commit.submit", {}, null);
    try awaitFile(s.io, try s.path(began));
    // `destroy` tells every job to stop and cancels its task; the commit is let go a moment after.
    var letting = try s.io.concurrent(letGoAfter, .{ s.io, go_path, 200 });
    defer letting.await(s.io);
    const host = c.host.?;
    c.host = null;
    host.destroy();
    try expectEqualStrings("Add b\nAdd a\n", try s.git("work", &.{ "log", "--format=%s" }));
    try expect(!try s.exists("work/.git/index.lock"));
    try expectEqual(0, (try s.status(try s.path("work"))).changes.len);
}

// ---- 2. a read of the status takes no lock ----

test "a read of the status takes no lock of the index, and leaves a stale index as it is" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    // The same content in a new file: what the index holds of it is stale, and a refresh would write it.
    try s.remove("work/a.txt");
    try s.write("work/a.txt", "a\n");
    const index = try s.read("work/.git/index");

    try expectEqual(0, (try s.status(repo)).changes.len);
    try expectEqualStrings(index, try s.read("work/.git/index"));
    try expect(!try s.exists("work/.git/index.lock"));

    // Beside a command that holds the lock, the read neither waits nor fails, and leaves the lock.
    try s.write("work/.git/index.lock", "held");
    try expectEqual(0, (try s.status(repo)).changes.len);
    try expectEqualStrings("held", try s.read("work/.git/index.lock"));
    try s.remove("work/.git/index.lock");

    // `git status` allowed to take the lock refreshes the index and writes it.
    var env = try s.harness_env.clone(s.gpa);
    defer env.deinit();
    try env.put("GIT_OPTIONAL_LOCKS", "1");
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = repo,
        .env = &env,
    };
    _ = try run.out(&.{ "status", "--porcelain=v2" });
    try expect(!std.mem.eql(u8, index, try s.read("work/.git/index")));
}

/// Says to stop once the held command began.
fn heldBegan(ctx: *anyopaque) bool {
    const path: *const []const u8 = @ptrCast(@alignCast(ctx));
    Io.Dir.cwd().access(std.testing.io, path.*, .{}) catch return false;
    return true;
}

test "git killed as the executors kill a command removes the lock of the index it held" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/a.txt", "changed\n");
    // `git commit -a` holds the lock through its hooks, as GitDesk's commit doesn't.
    try writeScript(s, "work/.git/hooks/pre-commit", try s.arena().print(
        "if [ -e '{s}' ]; then touch '{s}'; fi\n{s}",
        .{ try s.path("work/.git/index.lock"), try s.path("lock-held"), try holdLine(s) },
    ));
    const go_path = try s.path(go);
    defer letGo(s.io, go_path);
    var began_path = try s.path(began);
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = repo,
        .env = &s.harness_env,
        .stop = .{ .ctx = @ptrCast(&began_path), .ask = heldBegan },
    };
    try std.testing.expectError(error.Canceled, run.out(&.{ "commit", "--quiet", "-a", "-m", "Change a" }));
    try expect(try s.exists("lock-held"));
    try expect(!try s.exists("work/.git/index.lock"));
    try expectEqualStrings("Add a\n", try s.git("work", &.{ "log", "--format=%s" }));
}

test "a clone killed in its post-checkout hook ends the hook with git" {
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try s.init("origin");
    try s.commitFile("origin", "a.txt", "a\n", "Add a");
    // The hook says which process it is before it says it began.
    const hook_pid = "hook-pid";
    try writeScript(s, "template/hooks/post-checkout", try heldHookScript(s, hook_pid));
    const go_path = try s.path(go);
    defer letGo(s.io, go_path);
    var began_path = try s.path(began);
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = try s.path(""),
        .env = &s.harness_env,
        .stop = .{ .ctx = @ptrCast(&began_path), .ask = heldBegan },
    };
    const template = try s.arena().print("--template={s}", .{try s.path("template")});
    try std.testing.expectError(error.Canceled, run.out(&.{ "clone", "--quiet", template, "origin", "work" }));
    // The hook is gone while it is still held: one that lived on waits for `go` some twenty
    // seconds.
    try s.expectGone(hook_pid);
    try expect(!try s.exists(ended));
}

test "a read of the status killed in its fsmonitor hook leaves the index as it was, and no lock" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    // What the index holds of `a.txt` is stale, and a refresh would write it.
    try s.remove("work/a.txt");
    try s.write("work/a.txt", "a\n");
    try s.write("work/b.txt", "b\n");
    // `git status` asks the fsmonitor hook what changed once it has read the index, before it looks
    // at the working tree: the hook holds the read in its middle.
    const hook_pid = "hook-pid";
    try writeScript(s, "fsmonitor", try heldHookScript(s, hook_pid));
    _ = try s.git("work", &.{ "config", "core.fsmonitor", try s.path("fsmonitor") });
    const index = try s.read("work/.git/index");

    try expectEqual(Told.killed, try toldToStop(.@"Git.Status", s, try s.executor(.@"Git.Status"), readIn(repo), repo));
    try s.expectGone(hook_pid);
    try expectEqualStrings(index, try s.read("work/.git/index"));
    try expect(!try s.exists("work/.git/index.lock"));
    // The next read reads the status whole.
    const status = try s.status(repo);
    try expectEqual(1, status.changes.len);
    try expectEqualStrings("b.txt", status.changes[0].path);
}

// ---- 3. a pull told to stop ----

/// How an effect told to stop ended: the error it ended with, or null for one that ended as it
/// does untold; and whether the held command had gone on to its end by then, as it does where the
/// effect runs to its end, and never where its git was killed.
const Told = struct {
    failure: ?M.Error,
    held_ended: bool,

    /// Its git was killed, and it ended as `Cancelled`.
    const killed: Told = .{ .failure = .Cancelled, .held_ended = false };
    /// It ran to its end.
    const ran: Told = .{ .failure = null, .held_ended = true };
};

/// Runs `effect` with `request` in `repo` with `executor` on a thread of its own, tells the job to
/// stop once the held command began, as a host does, and lets the command go a moment after.
fn toldToStop(
    comptime effect: M.Effect,
    s: *Sandbox,
    executor: Host.Executor,
    request: M.RequestOf(effect),
    repo: []const u8,
) !Told {
    const Running = struct {
        fn run(tj: *Host.TestJob(effect), e: Host.Executor) error{OpFailed}!void {
            _ = try tj.run(e);
        }
    };
    var arena: std.heap.ArenaAllocator = .init(s.gpa);
    defer arena.deinit();
    const go_path = try s.path(go);
    defer letGo(s.io, go_path);
    const tj = Host.TestJob(effect).create(arena.allocator(), s.io, request, .{ .repository = repo });
    var running = try s.io.concurrent(Running.run, .{ tj, executor });
    defer running.cancel(s.io) catch {};
    try awaitFile(s.io, try s.path(began));
    tj.cancel(executor);
    var letting = try s.io.concurrent(letGoAfter, .{ s.io, go_path, 200 });
    defer letting.await(s.io);
    const failure: ?M.Error = if (running.await(s.io)) |_| null else |_| tj.job.failure.?.name;
    return .{ .failure = failure, .held_ended = try s.exists(ended) };
}

/// Pulls `main` into `repo` with `executor`, told to stop once the held command began.
fn pullTold(s: *Sandbox, executor: Host.Executor, repo: []const u8) !Told {
    return toldToStop(.@"Git.Pull", s, executor, .{ .branch = "main" }, repo);
}

/// What a pull told to stop left: HEAD, `origin/main` as the remote's or as it was, and no lock.
fn expectLeft(s: *Sandbox, head: []const u8, remote: []const u8) !void {
    try expectEqualStrings(head, try s.git("work", &.{ "rev-parse", "HEAD" }));
    try expectEqualStrings(remote, try s.git("work", &.{ "rev-parse", "origin/main" }));
    try expect(!try s.exists("work/.git/index.lock"));
}

test "a pull told to stop in its fetch is killed, and fetched nothing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try diverged(s);
    const head = try s.git("work", &.{ "rev-parse", "HEAD" });
    const remote = try s.git("work", &.{ "rev-parse", "origin/main" });
    _ = try s.git("work", &.{
        "config", "remote.origin.uploadpack", try s.arena().print("{s}; git-upload-pack", .{try holdLine(s)}),
    });
    try expectEqual(Told.killed, try pullTold(s, try s.executor(.@"Git.Pull"), repo));
    try expectLeft(s, head, remote);
    try expect(!try s.exists("work/.git/MERGE_HEAD"));
    const status = try s.status(repo);
    try expectEqual(.{ 1, 0 }, .{ status.ahead, status.behind });
    try expectEqual(null, status.operation);
    try expectEqual(0, status.changes.len);
}

test "a pull told to stop between its fetch and its merge has fetched, and merged nothing" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try diverged(s);
    const head = try s.git("work", &.{ "rev-parse", "HEAD" });
    // A git that holds the command the pull runs between the two: where the fetch wrote FETCH_HEAD.
    try writeScript(s, "held-git", try s.arena().print(
        "if [ \"$1 $2 $3\" = 'rev-parse --git-path FETCH_HEAD' ]; then {s}; fi\nexec '{s}' \"$@\"",
        .{ try holdLine(s), s.git_program },
    ));
    var options = s.options();
    options.git = try s.path("held-git");
    const held = try sandbox.exec.Executors.create(s.gpa, s.io, options);
    defer held.destroy();
    var executor: ?Host.Executor = null;
    for (held.routes) |route| if (route.effect == .@"Git.Pull") {
        executor = route.executor;
    };
    try expectEqual(Told.killed, try pullTold(s, executor.?, repo));
    try expectLeft(s, head, try s.git("origin.git", &.{ "rev-parse", "main" }));
    try expect(!try s.exists("work/.git/MERGE_HEAD"));
    const status = try s.status(repo);
    try expectEqual(.{ 1, 1 }, .{ status.ahead, status.behind });
    try expectEqual(null, status.operation);
    try expectEqual(0, status.changes.len);
}

test "a pull told to stop in its merge runs the merge to its end" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try diverged(s);
    try holdingHook(s, "work", "pre-merge-commit");
    try expectEqual(Told.ran, try pullTold(s, try s.executor(.@"Git.Pull"), repo));
    try expect(!try s.exists("work/.git/MERGE_HEAD"));
    try expect(!try s.exists("work/.git/index.lock"));
    try expectEqualStrings(
        try s.git("origin.git", &.{ "rev-parse", "main" }),
        try s.git("work", &.{ "rev-parse", "HEAD^2" }),
    );
    const status = try s.status(repo);
    try expectEqual(.{ 2, 0 }, .{ status.ahead, status.behind });
    try expectEqual(null, status.operation);
    try expectEqual(0, status.changes.len);
}

test "a pull told to stop in its rebase runs the rebase to its end" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try diverged(s);
    _ = try s.git("work", &.{ "config", "pull.rebase", "true" });
    try holdingHook(s, "work", "post-checkout");
    try expectEqual(Told.ran, try pullTold(s, try s.executor(.@"Git.Pull"), repo));
    try expect(!try s.exists("work/.git/rebase-merge"));
    try expectEqualStrings("Add b\nAdd c\nAdd a\n", try s.git("work", &.{ "log", "--format=%s" }));
    try expectEqualStrings("refs/heads/main\n", try s.git("work", &.{ "symbolic-ref", "HEAD" }));
    const status = try s.status(repo);
    try expectEqual(.{ 1, 0 }, .{ status.ahead, status.behind });
    try expectEqual(null, status.operation);
    try expectEqual(0, status.changes.len);
}

// ---- 4. a deletion of a branch told to stop ----

fn runDelete(tj: *Host.TestJob(.@"Git.BranchDelete"), executor: Host.Executor) error{OpFailed}!void {
    _ = try tj.run(executor);
}

test "a deletion of the current branch and its remote branch told to stop in its switch runs to its end" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try diverged(s);
    _ = try s.git("work", &.{ "switch", "--quiet", "--create", "topic" });
    _ = try s.git("work", &.{ "push", "--quiet", "--set-upstream", "origin", "topic" });
    // The switch to the default branch, which goes first, is held in its hook.
    try holdingHook(s, "work", "post-checkout");
    const request: t.DeleteBranchRequest = .{ .branch = "topic", .deleteRemote = true };
    const executor = try s.executor(.@"Git.BranchDelete");
    try expectEqual(Told.ran, try toldToStop(.@"Git.BranchDelete", s, executor, request, repo));
    try expectTopicDeleted(s);
}

/// `work` on the branch `topic`, which `origin.git` has too, the executors with the askpass helper,
/// and the remote holding a push to it in the program that receives it. The path of `work`.
fn topicHeldOnTheRemote(s: *Sandbox) ![]const u8 {
    const repo = try diverged(s);
    _ = try s.git("work", &.{ "switch", "--quiet", "--create", "topic" });
    _ = try s.git("work", &.{ "push", "--quiet", "--set-upstream", "origin", "topic" });
    _ = try s.git("work", &.{
        "config", "remote.origin.receivepack", try s.arena().print("{s}; git-receive-pack", .{try holdLine(s)}),
    });
    try s.askThroughHelper();
    return repo;
}

const may_ask_delete: t.DeleteBranchRequest = .{ .branch = "topic", .deleteRemote = true, .mayAsk = true };

/// The deletion of `topic` ran to its end: on the remote, and here, from `main`.
fn expectTopicDeleted(s: *Sandbox) !void {
    try expectEqualStrings("refs/heads/main\n", try s.git("work", &.{ "symbolic-ref", "HEAD" }));
    try expectEqualStrings("", try s.git("work", &.{ "branch", "--list", "topic" }));
    try expectEqualStrings("", try s.git("origin.git", &.{ "branch", "--list", "topic" }));
    try expect(!try s.exists("work/.git/index.lock"));
}

test "a deletion on the remote that may ask, told to stop there, runs to its end on the task of its command" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try topicHeldOnTheRemote(s);
    // The command that may ask runs on a task of its own, which the effect waits for; told to stop,
    // the effect waits for it still, and the command's work is shielded as the effect is.
    const executor = try s.executor(.@"Git.BranchDelete");
    try expectEqual(Told.ran, try toldToStop(.@"Git.BranchDelete", s, executor, may_ask_delete, repo));
    try expectTopicDeleted(s);
}

test "a deletion on the remote that may ask, its task cancelled, runs to its end, and the executors wait for it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try topicHeldOnTheRemote(s);
    var arena: std.heap.ArenaAllocator = .init(s.gpa);
    defer arena.deinit();
    const go_path = try s.path(go);
    defer letGo(s.io, go_path);
    const executor = try s.executor(.@"Git.BranchDelete");
    const tj = Host.TestJob(.@"Git.BranchDelete").create(arena.allocator(), s.io, may_ask_delete, .{
        .repository = repo,
    });
    var deleting = try s.io.concurrent(runDelete, .{ tj, executor });
    try awaitFile(s.io, try s.path(began));
    // As `Host.destroy` does: the job is told to stop and its task cancelled. The effect gives up
    // waiting for the command, whose task is not the effect's, and the command goes on.
    tj.cancel(executor);
    deleting.cancel(s.io) catch {};
    try expect(!try s.exists(ended));
    letGo(s.io, go_path);
    // The executors, destroyed, wait for the task of the command.
    try s.restart();
    try expect(try s.exists(ended));
    try expectTopicDeleted(s);
}

// ---- 5. a search of the history that a newer one replaces ----

test "a search of the history typed over kills the git of the one before, which lists nothing more" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Fix b");
    try s.welcome("Ada Lovelace", "ada@example.com");
    // A git that holds the walk of the history for the first text, "fi", and no other, and writes
    // the id of its process.
    try writeScript(s, "held-git", try s.arena().print(
        "case \" $* \" in *' --grep=fi '*) {s}; {s};; esac\nexec '{s}' \"$@\"",
        .{ try s.pidLine("held"), try holdLine(s), s.git_program },
    ));
    s.git_program = try s.path("held-git");
    try s.restart();

    const c = try Core.create(s);
    defer c.destroy();
    defer letGo(s.io, s.path(go) catch "");
    try c.open(repo);
    _ = c.host.?.send(added, .@"area.select", .{ .area = .history }, null);
    try c.awaitView(.HistoryView);
    _ = c.host.?.send(added, .@"history.search", .{ .search = "fi" }, null);
    try awaitFile(s.io, try s.path(began));
    // The next keystroke replaces the search: its git is killed, and the search of "fix" ends while
    // the walk of "fi" waits still.
    _ = c.host.?.send(added, .@"history.search", .{ .search = "fix" }, null);
    try c.awaitView(.HistoryView);
    // The search of "fix" may end before the poll of the one before sees it stopped: its git is
    // gone soon after, before it is let go.
    try s.expectGone("held");
    letGo(s.io, try s.path(go));
    try s.io.sleep(.fromMilliseconds(200), .awake);
    try expect(!try s.exists(ended));
}
