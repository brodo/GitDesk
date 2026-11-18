//! What a git command that is told to stop leaves, against real git: the three facts the proposal
//! of a quit that waits relies on
//! (docs/adr/proposed/a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md).
//!
//! - An executor that runs its git under `Io.swapCancelProtection(.blocked)` and doesn't watch its
//!   job runs git to its end through `app.quit` and `Host.destroy`, which returns only once git
//!   ended. The executor of a test wraps the app's own executor of the effect so; the app's
//!   executors don't shield anything. Unshielded, `destroy` cancels the read of git's output and
//!   kills git with `SIGTERM`; a hook git runs outlives it.
//! - A read of the status takes no lock of the index (`GIT_OPTIONAL_LOCKS=0`), so a read killed
//!   halfway leaves none; and git killed as the executors kill it, with `SIGTERM`, removes a lock it
//!   holds.
//! - A pull told to stop is killed where it is: in its fetch, between its fetch and its merge, in
//!   its merge, and in its rebase.
//!
//! A command is held where the test stops it by a hook, by the program that serves the fetch, or by
//! a git that waits before one command: each says it began in the file `began` of the sandbox, and
//! waits until the test writes the file `go`.

const std = @import("std");
const Io = std.Io;
const gitdesk_app = @import("gitdesk_app");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const App = gitdesk_app.App;
const M = gitdesk_app.M;
const Rt = gitdesk_app.Rt;
const Host = sandbox.Host;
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

/// Writes the executable file `sub` of the sandbox: a shell script of `body`.
fn writeScript(s: *Sandbox, sub: []const u8, body: []const u8) !void {
    try s.write(sub, try s.arena().print("#!/bin/sh\n{s}\n", .{body}));
    var file = try Io.Dir.cwd().openFile(s.io, try s.path(sub), .{ .mode = .read_write });
    defer file.close(s.io);
    try file.setPermissions(s.io, .executable_file);
}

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

// ---- 1. a quit while git runs: shielded from the cancel, or not ----

/// The app's executor of one effect, run shielded from the cancel of its task or not. It records
/// whether the job had been told to stop when git ended, and whether the task had been cancelled
/// by then, which a shielded run sees once it ends.
const Wrapped = struct {
    inner: Host.Executor,
    shielded: bool,
    told: std.atomic.Value(bool) = .init(false),
    cancelled: std.atomic.Value(bool) = .init(false),

    const vtable: Host.Executor.VTable = .{ .run = run, .cancel = cancel };

    fn executor(w: *Wrapped) Host.Executor {
        return .{ .ptr = w, .vtable = &vtable };
    }

    fn run(ptr: *anyopaque, job: *Host.Job) Host.Outcome {
        const w: *Wrapped = @ptrCast(@alignCast(ptr));
        if (!w.shielded) {
            const outcome = w.inner.run(job);
            w.told.store(job.isCancelled(), .release);
            return outcome;
        }
        const was = job.io.swapCancelProtection(.blocked);
        const outcome = w.inner.run(job);
        w.told.store(job.isCancelled(), .release);
        _ = job.io.swapCancelProtection(was);
        // A cancel that came while the protection held is seen at the first point after it.
        if (job.io.checkCancel()) |_| {} else |_| {
            w.cancelled.store(true, .release);
            job.io.recancel();
        }
        return outcome;
    }

    fn cancel(ptr: *anyopaque, job: *Host.Job) void {
        const w: *Wrapped = @ptrCast(@alignCast(ptr));
        w.inner.vtable.cancel(w.inner.ptr, job);
    }
};

/// The events of a host, as far as the test waits for them.
const Events = struct {
    io: Io,
    mutex: Io.Mutex = .init,
    changed: Io.Condition = .init,
    /// The views shown with nothing in flight, in order, up to 64.
    settled: [64]M.View = undefined,
    count: usize = 0,
    cursor: usize = 0,
    finished: bool = false,

    const timeout: Io.Timeout = .{ .duration = .{ .raw = .fromSeconds(20), .clock = .awake } };

    fn onEvent(ctx: ?*anyopaque, event: Rt.Event) void {
        const e: *Events = @ptrCast(@alignCast(ctx.?));
        e.mutex.lockUncancelable(e.io);
        defer {
            e.mutex.unlock(e.io);
            e.changed.broadcast(e.io);
        }
        switch (event) {
            .shown => |shown| if (shown.running.len == 0 and e.count < e.settled.len) {
                e.settled[e.count] = shown.top().view;
                e.count += 1;
            },
            .finished => e.finished = true,
            else => {},
        }
    }

    /// Waits until `view` is shown with nothing in flight, after what was waited for before.
    fn awaitView(e: *Events, view: M.View) !void {
        e.mutex.lockUncancelable(e.io);
        defer e.mutex.unlock(e.io);
        while (true) {
            while (e.cursor < e.count) {
                e.cursor += 1;
                if (e.settled[e.cursor - 1] == view) return;
            }
            try e.changed.waitTimeout(e.io, &e.mutex, timeout);
        }
    }

    fn awaitFinished(e: *Events) !void {
        e.mutex.lockUncancelable(e.io);
        defer e.mutex.unlock(e.io);
        while (!e.finished) try e.changed.waitTimeout(e.io, &e.mutex, timeout);
    }
};

/// A core without a shell whose executor of `effect` is `wrapped`.
const Core = struct {
    app: *App,
    rt: *Rt,
    host: ?*Host,
    routes: [sandbox.exec.routed.len]Host.Route,
    events: Events,

    fn create(s: *Sandbox, effect: M.Effect, wrapped: *Wrapped) !*Core {
        const gpa = std.testing.allocator;
        const c = try gpa.create(Core);
        errdefer gpa.destroy(c);
        c.* = .{
            .app = App.create(gpa, .every),
            .rt = undefined,
            .host = null,
            .routes = s.executors.routes,
            .events = .{ .io = s.io },
        };
        errdefer c.app.destroy();
        for (&c.routes) |*route| if (route.effect == effect) {
            wrapped.inner = route.executor;
            route.executor = wrapped.executor();
        };
        c.rt = Rt.create(gpa, .of(c.app));
        errdefer c.rt.destroy();
        c.host = try Host.create(gpa, s.io, c.rt, .{
            .routes = &c.routes,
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
        std.testing.allocator.destroy(c);
    }

    /// Opens the repository at `path` through its dialog.
    fn open(c: *Core, path: []const u8) !void {
        const host = c.host.?;
        host.start();
        try c.events.awaitView(.NoRepositoriesView);
        host.send(.@"repository.addLocal.open", {}, null);
        try c.events.awaitView(.AddLocalRepositoryDialog);
        host.edit(.{ .AddLocalRepositoryDialog = .{ .path = path } }, null);
        host.send(.@"dialog.submit", {}, null);
        try c.events.awaitView(.ChangesView);
    }

    /// Destroys the host while the held command waits. A shielded one is let go a moment after
    /// `destroy` is called, on another thread: `destroy` waits for it; that the task was cancelled
    /// while git ran, the executor saw. One not shielded is let go once `destroy` returned.
    fn destroyWhileHeld(c: *Core, s: *Sandbox, go_path: []const u8, shielded: bool) !void {
        const host = c.host.?;
        c.host = null;
        if (!shielded) {
            host.destroy();
            return letGo(s.io, go_path);
        }
        var letting = try s.io.concurrent(letGoAfter, .{ s.io, go_path, 200 });
        defer letting.await(s.io);
        host.destroy();
    }
};

/// A repository whose `b.txt` is new, committed through the commit form, in a pre-commit hook that
/// holds git.
fn commitInHook(s: *Sandbox, shielded: bool) !Wrapped {
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/b.txt", "b\n");
    try holdingHook(s, "work", "pre-commit");
    try s.welcome("Ada Lovelace", "ada@example.com");

    const go_path = try s.path(go);
    var wrapped: Wrapped = .{ .inner = undefined, .shielded = shielded };
    const c = try Core.create(s, .@"Git.Commit", &wrapped);
    defer c.destroy();
    errdefer letGo(s.io, go_path);
    try c.open(repo);
    c.host.?.edit(.{ .CommitMessageForm = .{ .summary = "Add b" } }, null);
    c.host.?.send(.@"commit.submit", {}, null);
    try awaitFile(s.io, try s.path(began));
    // The quit is taken while git runs: the session finishes, and git goes on.
    c.host.?.send(.@"app.quit", {}, null);
    try c.events.awaitFinished();
    try expectEqualStrings("Add a\n", try s.git("work", &.{ "log", "-1", "--format=%s" }));
    try c.destroyWhileHeld(s, go_path, shielded);
    return wrapped;
}

test "a commit shielded from the cancel runs to its end through the quit and destroy, which waits for it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const wrapped = try commitInHook(s, true);
    try expect(wrapped.told.load(.acquire));
    try expect(wrapped.cancelled.load(.acquire));
    // `destroy` returned once git had ended: the commit is there, and the index is free.
    try expectEqualStrings("Add b\nAdd a\n", try s.git("work", &.{ "log", "--format=%s" }));
    try expect(!try s.exists("work/.git/index.lock"));
    try expectEqual(0, (try s.status(try s.path("work"))).changes.len);
}

test "a commit not shielded is killed in its hook at destroy, and leaves no commit and no lock" {
    const s = try Sandbox.create();
    defer s.destroy();
    const wrapped = try commitInHook(s, false);
    try expect(wrapped.told.load(.acquire));
    // The hook outlives git, and goes on once it is let go.
    try awaitFile(s.io, try s.path(ended));
    try expectEqualStrings("Add a\n", try s.git("work", &.{ "log", "--format=%s" }));
    try expect(!try s.exists("work/.git/index.lock"));
    const status = try s.status(try s.path("work"));
    try expectEqual(1, status.changes.len);
    try expectEqualStrings("b.txt", status.changes[0].path);
}

/// A repository on `main`, which has two commits `feature` lacks, rebased onto `feature` from the
/// rebase dialog, in a post-checkout hook that holds git before the first pick.
fn rebaseInHook(s: *Sandbox, shielded: bool) !Wrapped {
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

    const go_path = try s.path(go);
    var wrapped: Wrapped = .{ .inner = undefined, .shielded = shielded };
    const c = try Core.create(s, .@"Git.Rebase", &wrapped);
    defer c.destroy();
    errdefer letGo(s.io, go_path);
    try c.open(repo);
    c.host.?.send(.@"branch.rebase.open", {}, null);
    try c.events.awaitView(.RebaseDialog);
    c.host.?.edit(.{ .RebaseDialog = .{ .branch = "feature" } }, null);
    c.host.?.send(.@"dialog.submit", {}, null);
    try awaitFile(s.io, try s.path(began));
    try expect(try s.exists("work/.git/rebase-merge"));
    // A dialog is on top, which takes no global action: the quit is refused, and `destroy` alone
    // stops the call.
    c.host.?.send(.@"app.quit", {}, null);
    try c.destroyWhileHeld(s, go_path, shielded);
    return wrapped;
}

test "a rebase shielded from the cancel applies every pick before destroy returns" {
    const s = try Sandbox.create();
    defer s.destroy();
    const wrapped = try rebaseInHook(s, true);
    try expect(wrapped.told.load(.acquire));
    try expect(wrapped.cancelled.load(.acquire));
    try expect(!try s.exists("work/.git/rebase-merge"));
    try expectEqualStrings("Add c\nAdd b\nAdd f\nAdd a\n", try s.git("work", &.{ "log", "--format=%s" }));
    try expectEqualStrings("refs/heads/main\n", try s.git("work", &.{ "symbolic-ref", "HEAD" }));
    const status = try s.status(try s.path("work"));
    try expectEqual(null, status.operation);
    try expectEqual(0, status.changes.len);
}

test "a rebase not shielded is killed in its hook at destroy, and stays in progress with its picks left" {
    const s = try Sandbox.create();
    defer s.destroy();
    const wrapped = try rebaseInHook(s, false);
    try expect(wrapped.told.load(.acquire));
    try awaitFile(s.io, try s.path(ended));
    try expect(try s.exists("work/.git/rebase-merge"));
    const todo = try s.read("work/.git/rebase-merge/git-rebase-todo");
    try expectEqual(2, std.mem.count(u8, todo, "pick "));
    try expectEqualStrings(
        try s.git("work", &.{ "rev-parse", "feature" }),
        try s.git("work", &.{ "rev-parse", "HEAD" }),
    );
    const status = try s.status(try s.path("work"));
    try expectEqual(.rebase, status.operation);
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
        .git = &s.executors.git,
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
        .git = &s.executors.git,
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

// ---- 3. a pull told to stop ----

/// `origin.git`, and its clone `work`, which has a commit `Add b` the remote lacks, while the
/// remote has a commit `Add c` the clone has not fetched. The path of `work`.
fn diverged(s: *Sandbox) ![]const u8 {
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    const origin = try s.path("origin.git");
    _ = try s.git("", &.{ "clone", "--quiet", origin, "other" });
    try s.identify("other");
    try s.commitFile("other", "a.txt", "a\n", "Add a");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    _ = try s.git("", &.{ "clone", "--quiet", origin, "work" });
    try s.identify("work");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("other", "c.txt", "c\n", "Add c");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    return s.path("work");
}

fn runPull(tj: *Host.TestJob(.@"Git.Pull"), executor: Host.Executor) error{OpFailed}!void {
    return tj.run(executor);
}

/// Pulls `main` into `repo` with `executor` on a thread of its own, cancels the job once the held
/// command began, as a host does, and lets the command go once the pull returned. The error the
/// pull ended with.
fn pullCancelled(s: *Sandbox, executor: Host.Executor, repo: []const u8) !M.Error {
    var arena: std.heap.ArenaAllocator = .init(s.gpa);
    defer arena.deinit();
    const go_path = try s.path(go);
    defer letGo(s.io, go_path);
    const tj = Host.TestJob(.@"Git.Pull").create(arena.allocator(), s.io, .{ .branch = "main" }, .{
        .repository = repo,
    });
    var pulling = try s.io.concurrent(runPull, .{ tj, executor });
    defer pulling.cancel(s.io) catch {};
    try awaitFile(s.io, try s.path(began));
    tj.cancel(executor);
    try std.testing.expectError(error.OpFailed, pulling.await(s.io));
    return tj.job.failure.?.name;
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
    try expectEqual(.Cancelled, try pullCancelled(s, try s.executor(.@"Git.Pull"), repo));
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
    const held = try sandbox.exec.Executors.create(s.gpa, options);
    defer held.destroy();
    var executor: ?Host.Executor = null;
    for (held.routes) |route| if (route.effect == .@"Git.Pull") {
        executor = route.executor;
    };
    try expectEqual(.Cancelled, try pullCancelled(s, executor.?, repo));
    try expectLeft(s, head, try s.git("origin.git", &.{ "rev-parse", "main" }));
    try expect(!try s.exists("work/.git/MERGE_HEAD"));
    const status = try s.status(repo);
    try expectEqual(.{ 1, 1 }, .{ status.ahead, status.behind });
    try expectEqual(null, status.operation);
    try expectEqual(0, status.changes.len);
}

test "a pull told to stop in its merge is killed in the hook, and leaves the remote's files staged with no merge" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try diverged(s);
    const head = try s.git("work", &.{ "rev-parse", "HEAD" });
    try holdingHook(s, "work", "pre-merge-commit");
    try expectEqual(.Cancelled, try pullCancelled(s, try s.executor(.@"Git.Pull"), repo));
    try expectLeft(s, head, try s.git("origin.git", &.{ "rev-parse", "main" }));
    try expect(!try s.exists("work/.git/MERGE_HEAD"));
    try expectEqualStrings("c.txt\n", try s.git("work", &.{ "diff", "--cached", "--name-only" }));
    const status = try s.status(repo);
    try expectEqual(.{ 1, 1 }, .{ status.ahead, status.behind });
    try expectEqual(null, status.operation);
    try expectEqual(1, status.changes.len);
    try expectEqualStrings("c.txt", status.changes[0].path);
}

test "a pull told to stop in its rebase is killed in the hook, and the rebase stays in progress" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try diverged(s);
    _ = try s.git("work", &.{ "config", "pull.rebase", "true" });
    const head = try s.git("origin.git", &.{ "rev-parse", "main" });
    try holdingHook(s, "work", "post-checkout");
    try expectEqual(.Cancelled, try pullCancelled(s, try s.executor(.@"Git.Pull"), repo));
    // HEAD is detached at the remote's commit, and the pick of `Add b` is left.
    try expectLeft(s, head, head);
    try expect(try s.exists("work/.git/rebase-merge"));
    try expectEqual(1, std.mem.count(u8, try s.read("work/.git/rebase-merge/git-rebase-todo"), "pick "));
    const status = try s.status(repo);
    try expectEqual(.rebase, status.operation);
    try expectEqual(0, status.changes.len);
}
