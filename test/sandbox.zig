//! A place for tests with real git: a temporary folder outside every
//! repository, with settings in which git's home and config home are in the
//! folder, so git reads and writes no global config of the user, and reads
//! no system config of the machine. It holds
//! the executors as a core has them, and runs one on a test job of the
//! library, without a host. The harness finds git on the `PATH` of the test
//! process, as a shell would; a test that needs git is skipped if there is
//! none.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Environ = std.process.Environ;
const core = @import("gitdesk_core");
pub const exec = core.exec;
pub const M = exec.M;
pub const t = exec.t;
pub const Host = exec.Host;

/// Where git keeps the global config in the sandbox: in its home.
pub const global_config = "home/.gitconfig";

/// When a shell started the core of a sandbox, in milliseconds since 1970-01-01 00:00 UTC, as it
/// passes it in its settings: when the shell of a journey started it.
pub const started = @import("journey.zig").started;

/// The first file named `git` (`git.exe` on Windows) in a folder of
/// `search_path` that can be run, the way a shell looks for it.
pub fn findGit(arena: Allocator, io: Io, search_path: []const u8) !?[]const u8 {
    return findProgram(arena, io, search_path, if (builtin.os.tag == .windows) "git.exe" else "git");
}

/// The first file named `name` in a folder of `search_path` that can be run.
pub fn findProgram(arena: Allocator, io: Io, search_path: []const u8, name: []const u8) !?[]const u8 {
    const windows = builtin.os.tag == .windows;
    var folders = std.mem.tokenizeScalar(u8, search_path, if (windows) ';' else ':');
    while (folders.next()) |folder| {
        if (!std.fs.path.isAbsolute(folder)) continue;
        const file = try std.fs.path.join(arena, &.{ folder, name });
        Io.Dir.cwd().access(io, file, .{ .execute = !windows }) catch continue;
        return file;
    }
    return null;
}

/// The log a shell that records keeps, as `gd_record` hands it the lines: each one and a
/// newline, as a shell appends them to its file. The core thread appends, and a test reads,
/// under `mutex`.
pub const Recording = struct {
    gpa: Allocator,
    io: Io,
    mutex: Io.Mutex = .init,
    text: std.ArrayList(u8) = .empty,

    pub fn deinit(r: *Recording) void {
        r.text.deinit(r.gpa);
        r.* = undefined;
    }

    /// The `gd_line_fn` of the shell.
    pub fn onLine(ctx: ?*anyopaque, line: [*c]const u8, len: usize) callconv(.c) void {
        const r: *Recording = @ptrCast(@alignCast(ctx.?));
        r.mutex.lockUncancelable(r.io);
        defer r.mutex.unlock(r.io);
        r.text.appendSlice(r.gpa, line[0..len]) catch @panic("out of memory");
        r.text.append(r.gpa, '\n') catch @panic("out of memory");
    }

    /// The log so far, in `gpa`.
    pub fn copy(r: *Recording) ![]u8 {
        r.mutex.lockUncancelable(r.io);
        defer r.mutex.unlock(r.io);
        return r.gpa.dupe(u8, r.text.items);
    }

    /// Does the log so far hold `part`?
    pub fn holds(r: *Recording, part: []const u8) bool {
        r.mutex.lockUncancelable(r.io);
        defer r.mutex.unlock(r.io);
        return std.mem.find(u8, r.text.items, part) != null;
    }
};

pub const Sandbox = struct {
    gpa: Allocator,
    io: Io,
    /// Holds the paths and the results a test reads; freed with the sandbox.
    arena_state: std.heap.ArenaAllocator,
    /// The temporary folder, as git names it.
    root: []const u8,
    /// Where the app's state lives.
    state_dir: []const u8,
    /// The git program the harness found.
    git_program: []const u8,
    /// What git runs with: the `PATH` of the test process, and a home, a
    /// config home and a folder for temporary files in the sandbox.
    git_environment: t.GitEnvironment,
    /// What the commands of the harness run with: git's, without a
    /// repository above the sandbox.
    harness_env: Environ.Map,
    executors: *exec.Executors,
    /// The askpass helper the executors name, none by default (`askThroughHelper`).
    askpass: ?[]const u8 = null,
    /// Why the last call of an executor failed.
    failure: ?Host.OpError = null,

    /// A sandbox with an empty global git config but `init.defaultBranch = main`.
    pub fn create() !*Sandbox {
        const gpa = std.testing.allocator;
        const io = std.testing.io;
        const s = try gpa.create(Sandbox);
        errdefer gpa.destroy(s);
        s.* = .{
            .gpa = gpa,
            .io = io,
            .arena_state = .init(gpa),
            .root = undefined,
            .state_dir = undefined,
            .git_program = undefined,
            .git_environment = .{},
            .harness_env = undefined,
            .executors = undefined,
        };
        errdefer s.arena_state.deinit();
        const a = s.arena();

        var process_env = try std.testing.environ.createMap(gpa);
        defer process_env.deinit();
        const tmp = process_env.get("TMPDIR") orelse "/tmp";
        var random: [8]u8 = undefined;
        io.random(&random);
        const made = try std.fs.path.join(a, &.{ tmp, try a.print("gitdesk-test-{x}", .{random}) });
        const cwd = Io.Dir.cwd();
        try cwd.createDirPath(io, made);
        errdefer s.clean(made);
        // git names a folder by its real path, without the links on the way to it.
        var dir = try cwd.openDir(io, made, .{});
        defer dir.close(io);
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        s.root = try a.dupe(u8, buffer[0..try dir.realPath(io, &buffer)]);
        s.state_dir = try s.path("state");

        // Nothing of the user's environment but the PATH git and its helpers are found on.
        const search_path = try a.dupe(u8, process_env.get("PATH") orelse "/usr/local/bin:/usr/bin:/bin");
        s.git_program = try findGit(a, io, search_path) orelse return error.SkipZigTest;
        s.git_environment = .{
            .searchPath = search_path,
            .home = try s.path("home"),
            .xdgConfigHome = try s.path("home/.config"),
            // git reads no system config, such as the credential helper beside Apple's git
            // (ADR 0250); the commands the harness runs itself have it too.
            .noSystemConfig = "1",
            .tempDir = s.root,
        };
        try s.write(global_config, "[init]\n\tdefaultBranch = main\n");

        s.executors = try exec.Executors.create(gpa, io, s.options());
        errdefer s.executors.destroy();
        s.harness_env = try s.executors.shared.git.env.clone(gpa);
        errdefer s.harness_env.deinit();
        try s.harness_env.put("GIT_CEILING_DIRECTORIES", s.root);
        // The harness is a person at a terminal, whose rebase reads `sequence.editor`.
        _ = s.harness_env.swapRemove("GIT_SEQUENCE_EDITOR");
        var version: exec.git.Run = .{ .git = &s.executors.shared.git, .io = io, .arena = a, .cwd = s.root };
        _ = try version.out(&.{"--version"});
        return s;
    }

    pub fn destroy(s: *Sandbox) void {
        s.executors.destroy();
        s.clean(s.root);
        s.harness_env.deinit();
        s.arena_state.deinit();
        s.gpa.destroy(s);
    }

    /// Deletes the temporary folder `folder`. One that can't be deleted is left behind and named.
    fn clean(s: *Sandbox, folder: []const u8) void {
        Io.Dir.cwd().deleteTree(s.io, folder) catch |e|
            std.debug.print("the temporary folder {s} could not be deleted: {t}\n", .{ folder, e });
    }

    pub fn arena(s: *Sandbox) Allocator {
        return s.arena_state.allocator();
    }

    /// The executors again, as after a restart of the app: with the state the file holds.
    pub fn restart(s: *Sandbox) !void {
        s.executors.destroy();
        s.executors = try exec.Executors.create(s.gpa, s.io, s.options());
    }

    /// What the executors are created with, as a core creates them from its settings.
    pub fn options(s: *Sandbox) exec.Options {
        return .{
            .git = s.git_program,
            .git_environment = s.git_environment,
            .state_dir = s.state_dir,
            .askpass = s.askpass,
        };
    }

    /// The executors again, with the askpass helper the build made: git and ssh ask through it
    /// (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    pub fn askThroughHelper(s: *Sandbox) !void {
        // The build names it relative to the folder the test runs in.
        const built = @import("askpass_paths").askpass;
        s.askpass = try Io.Dir.cwd().realPathFileAlloc(s.io, built, s.arena());
        try s.restart();
    }

    /// The absolute path of `sub` in the sandbox.
    pub fn path(s: *Sandbox, sub: []const u8) ![]const u8 {
        return std.fs.path.join(s.arena(), &.{ s.root, sub });
    }

    /// Writes the file `sub` of the sandbox, and the folders on the way to it.
    pub fn write(s: *Sandbox, sub: []const u8, data: []const u8) !void {
        const file = try s.path(sub);
        const cwd = Io.Dir.cwd();
        if (std.fs.path.dirname(file)) |folder| try cwd.createDirPath(s.io, folder);
        try cwd.writeFile(s.io, .{ .sub_path = file, .data = data });
    }

    /// Writes the shell script `sub` of the sandbox with `body`, as a program that runs.
    pub fn writeScript(s: *Sandbox, sub: []const u8, body: []const u8) !void {
        try s.write(sub, try s.arena().print("#!/bin/sh\n{s}\n", .{body}));
        try s.makeExecutable(sub);
    }

    /// Makes the file `sub` of the sandbox a program that runs.
    pub fn makeExecutable(s: *Sandbox, sub: []const u8) !void {
        var file = try Io.Dir.cwd().openFile(s.io, try s.path(sub), .{ .mode = .read_write });
        defer file.close(s.io);
        try file.setPermissions(s.io, .executable_file);
    }

    pub fn read(s: *Sandbox, sub: []const u8) ![]const u8 {
        return Io.Dir.cwd().readFileAlloc(s.io, try s.path(sub), s.arena(), .limited(1 << 20));
    }

    /// A shell command, on one line, that writes the id of the shell that runs it to the file
    /// `sub` of the sandbox, whole once the file is there: for `expectGone`.
    pub fn pidLine(s: *Sandbox, sub: []const u8) ![]const u8 {
        const file = try s.path(sub);
        return s.arena().print("echo $$ > '{s}.tmp'; mv '{s}.tmp' '{s}'", .{ file, file, file });
    }

    /// Waits, some three seconds at most, until the process whose id the file `sub` holds is
    /// gone, and fails if it lives on: a process the test holds lives on longer. A process ended
    /// is gone once it was reaped: one whose parent ended with it is reaped by the system.
    pub fn expectGone(s: *Sandbox, sub: []const u8) !void {
        if (builtin.os.tag == .windows) return error.SkipZigTest;
        const text = std.mem.trim(u8, try s.read(sub), " \n");
        const pid = try std.fmt.parseInt(std.posix.pid_t, text, 10);
        for (0..600) |_| {
            std.posix.kill(pid, @fromBackingInt(@intCast(0))) catch |e| switch (e) {
                error.ProcessNotFound => return,
                else => |other| return other,
            };
            try s.io.sleep(.fromMilliseconds(5), .awake);
        }
        return error.TestProcessLivedOn;
    }

    pub fn exists(s: *Sandbox, sub: []const u8) !bool {
        Io.Dir.cwd().access(s.io, try s.path(sub), .{}) catch return false;
        return true;
    }

    pub fn remove(s: *Sandbox, sub: []const u8) !void {
        try Io.Dir.cwd().deleteTree(s.io, try s.path(sub));
    }

    /// Runs `git <args>` in the folder `sub` of the sandbox, as a user would in a terminal.
    pub fn git(s: *Sandbox, sub: []const u8, args: []const []const u8) ![]const u8 {
        var run: exec.git.Run = .{
            .git = &s.executors.shared.git,
            .io = s.io,
            .arena = s.arena(),
            .cwd = try s.path(sub),
            .env = &s.harness_env,
        };
        return run.out(args) catch |e| {
            std.debug.print("git {s} in {s} failed: {s}\n", .{ args[0], sub, run.cause });
            return e;
        };
    }

    /// Runs `git <args>` in the folder `sub` and returns what it printed and its exit code, whatever
    /// that is.
    pub fn gitOutput(s: *Sandbox, sub: []const u8, args: []const []const u8) !exec.git.Output {
        var run: exec.git.Run = .{
            .git = &s.executors.shared.git,
            .io = s.io,
            .arena = s.arena(),
            .cwd = try s.path(sub),
            .env = &s.harness_env,
        };
        return run.exec(args);
    }

    /// Runs `git <args>` in the folder `sub` with `env` in place of the harness's, and returns what
    /// it printed and its exit code, whatever that is. A command that runs longer than some thirty
    /// seconds is stopped, and fails as `error.Canceled`.
    pub fn gitOutputWith(
        s: *Sandbox,
        sub: []const u8,
        env: *const Environ.Map,
        args: []const []const u8,
    ) !exec.git.Output {
        var polls: usize = 0;
        var run: exec.git.Run = .{
            .git = &s.executors.shared.git,
            .io = s.io,
            .arena = s.arena(),
            .cwd = try s.path(sub),
            .env = env,
            .stop = .{ .ctx = &polls, .ask = Deadline.passed },
        };
        return run.exec(args);
    }

    /// A deadline counted in the polls of a command that can be told to stop, each 50 ms apart.
    const Deadline = struct {
        fn passed(ctx: *anyopaque) bool {
            const polls: *usize = @ptrCast(@alignCast(ctx));
            polls.* += 1;
            return polls.* > 600;
        }
    };

    /// Runs `git <args>` in the folder `sub`: null if it succeeded, or what git said if it failed.
    pub fn tryGit(s: *Sandbox, sub: []const u8, args: []const []const u8) !?[]const u8 {
        var run: exec.git.Run = .{
            .git = &s.executors.shared.git,
            .io = s.io,
            .arena = s.arena(),
            .cwd = try s.path(sub),
            .env = &s.harness_env,
        };
        _ = run.out(args) catch |e| switch (e) {
            error.GitFailed => return run.cause,
            else => return e,
        };
        return null;
    }

    /// The commit `rev` of the repository in the folder `sub` names.
    pub fn revParse(s: *Sandbox, sub: []const u8, rev: []const u8) ![]const u8 {
        return std.mem.trimEnd(u8, try s.git(sub, &.{ "rev-parse", "--verify", rev }), "\n");
    }

    /// Runs `git <args>` in the folder `sub`, where it is expected to fail.
    pub fn gitFails(s: *Sandbox, sub: []const u8, args: []const []const u8) !void {
        var run: exec.git.Run = .{
            .git = &s.executors.shared.git,
            .io = s.io,
            .arena = s.arena(),
            .cwd = try s.path(sub),
            .env = &s.harness_env,
        };
        try std.testing.expectError(error.GitFailed, run.out(args));
    }

    /// A new repository in the folder `name` with an identity of its own
    /// and no commit. Its path, which identifies it.
    pub fn init(s: *Sandbox, name: []const u8) ![]const u8 {
        try Io.Dir.cwd().createDirPath(s.io, try s.path(name));
        _ = try s.git(name, &.{ "init", "--quiet" });
        try s.identify(name);
        return s.path(name);
    }

    pub fn identify(s: *Sandbox, name: []const u8) !void {
        _ = try s.git(name, &.{ "config", "user.name", "Ada Lovelace" });
        _ = try s.git(name, &.{ "config", "user.email", "ada@example.com" });
    }

    /// Writes the file `file` of the repository `name` and commits it.
    pub fn commitFile(s: *Sandbox, name: []const u8, file: []const u8, data: []const u8, summary: []const u8) !void {
        try s.write(try std.fs.path.join(s.arena(), &.{ name, file }), data);
        _ = try s.git(name, &.{ "add", "--", file });
        _ = try s.git(name, &.{ "commit", "--quiet", "-m", summary });
    }

    /// Writes the issues and milestones of the fake's example (`fake_git/issues.zig`) into the
    /// repository at `repository`, through git-native-issuez over git, as `git issue` writes them.
    pub fn writeIssues(s: *Sandbox, repository: []const u8) !void {
        const GitProcess = @import("issuez").GitProcess;
        var backend = try GitProcess.open(s.io, s.gpa, .{
            .path = repository,
            .environ_map = &s.harness_env,
            .git = s.git_program,
        });
        defer backend.close();
        try @import("fake_git/issues.zig").writeExample(GitProcess, s.arena(), &backend);
    }

    /// A commit `commitFile` makes: the file, what it holds, and the summary.
    pub const Commit = struct { file: []const u8, data: []const u8, summary: []const u8 };

    /// A remote and two clones of it: the bare repository `origin.git`; its clone `other`, which
    /// makes `commits` and pushes `main`; and its clone `work` after that push, to work in. Each
    /// clone has an identity. The path of `work`.
    pub fn originAndClones(s: *Sandbox, commits: []const Commit) ![]const u8 {
        _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
        const origin = try s.path("origin.git");
        _ = try s.git("", &.{ "clone", "--quiet", origin, "other" });
        try s.identify("other");
        for (commits) |made| try s.commitFile("other", made.file, made.data, made.summary);
        _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
        _ = try s.git("", &.{ "clone", "--quiet", origin, "work" });
        try s.identify("work");
        return s.path("work");
    }

    /// A job of the effect `effect` with `request`, in a call whose subject
    /// is the repository `repository`, as a host makes one. It records the
    /// progress its executor reports.
    pub fn job(
        s: *Sandbox,
        comptime effect: M.Effect,
        repository: ?[]const u8,
        request: M.RequestOf(effect),
    ) *Host.TestJob(effect) {
        return Host.TestJob(effect).create(s.arena(), s.io, request, .{ .repository = repository });
    }

    /// The executor of `effect`.
    pub fn executor(s: *Sandbox, effect: M.Effect) !Host.Executor {
        for (s.executors.routes) |route| if (route.effect == effect) return route.executor;
        return error.NotRouted;
    }

    /// Runs the executor of `effect` on `test_job`. `error.OpFailed` if the
    /// effect failed; `failure` then says why. A command that talks to a remote ends with no
    /// question of git's, or fails as `error.TestGitAsked`.
    pub fn runJob(s: *Sandbox, comptime effect: M.Effect, test_job: *Host.TestJob(effect)) !Plain(effect) {
        const result = try s.runAsked(effect, test_job);
        if (comptime M.ResultOf(effect) == t.RemoteEnd) {
            if (result.prompt) |prompt| {
                std.debug.print("{t} ended with git's question: {any}\n", .{ effect, prompt });
                return error.TestGitAsked;
            }
            // A pull whose merge changes are in the way of merged nothing: `runAsked` tells it.
            if (result.inTheWay.len != 0) {
                std.debug.print("{t} merged nothing, as changes are in the way: {any}\n", .{ effect, result.inTheWay });
                return error.TestInTheWay;
            }
            return;
        }
        // A revert or a cherry-pick git refused over changes in its way: `runAsked` tells it.
        if (comptime M.ResultOf(effect) == t.PickEnd) {
            if (result.inTheWay.len != 0) {
                std.debug.print("{t} did nothing, as changes are in the way: {any}\n", .{ effect, result.inTheWay });
                return error.TestInTheWay;
            }
            return;
        }
        return result;
    }

    /// Runs the executor of `effect` on `test_job`, and returns its result, a question of git's
    /// among them.
    pub fn runAsked(s: *Sandbox, comptime effect: M.Effect, test_job: *Host.TestJob(effect)) !M.ResultOf(effect) {
        s.failure = null;
        return test_job.run(try s.executor(effect)) catch |e| {
            s.failure = test_job.job.failure;
            return e;
        };
    }

    /// Runs the executor of `effect` with `request`, for the repository `repository`.
    pub fn call(
        s: *Sandbox,
        comptime effect: M.Effect,
        repository: ?[]const u8,
        request: M.RequestOf(effect),
    ) !Plain(effect) {
        return s.runJob(effect, s.job(effect, repository, request));
    }

    /// Expects `effect` to fail as `Git.Failed`, and returns why it did.
    pub fn expectFailure(
        s: *Sandbox,
        comptime effect: M.Effect,
        repository: ?[]const u8,
        request: M.RequestOf(effect),
    ) ![]const u8 {
        return s.expectError(effect, .@"Git.Failed", repository, request);
    }

    /// Expects `effect` to fail as `name`, and returns why it did.
    pub fn expectError(
        s: *Sandbox,
        comptime effect: M.Effect,
        name: M.Error,
        repository: ?[]const u8,
        request: M.RequestOf(effect),
    ) ![]const u8 {
        try std.testing.expectError(error.OpFailed, s.call(effect, repository, request));
        std.testing.expectEqual(name, s.failure.?.name) catch |e| {
            std.debug.print("{t} failed with {t}: {s}\n", .{ effect, s.failure.?.name, s.failure.?.cause });
            return e;
        };
        return s.failure.?.cause;
    }

    /// The steps of the onboarding, as the app core asks for them: the identity, and that it is done.
    pub fn welcome(s: *Sandbox, name: []const u8, email: []const u8) !void {
        try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .userName, .value = name });
        try s.call(.@"Git.SetGlobalConfig", null, .{ .key = .userEmail, .value = email });
        try s.call(.@"State.Welcomed", null, {});
    }

    /// The status of the repository `repository`, as `Git.Status` reads it.
    pub fn status(s: *Sandbox, repository: []const u8) !t.Status {
        return s.call(.@"Git.Status", null, readIn(repository));
    }

    /// The steps of a commit of `paths` with `summary`, as the app core asks for them, and the status after.
    pub fn commit(s: *Sandbox, repository: []const u8, request: t.CommitMessage, paths: []const []const u8) !t.Status {
        try s.call(.@"Git.ResetIndex", repository, .{});
        if (paths.len != 0) try s.call(.@"Git.Add", repository, .{ .paths = paths });
        try s.call(.@"Git.Commit", repository, request);
        return s.status(repository);
    }
};

/// What a test reads of the result of `effect`: none of a command that talks to a remote, which
/// asks nothing where nothing answers.
pub fn Plain(comptime effect: M.Effect) type {
    const Result = M.ResultOf(effect);
    return if (Result == t.RemoteEnd or Result == t.PickEnd) void else Result;
}

/// The message of a commit with `summary` and nothing else to it.
pub fn message(summary: []const u8) t.CommitMessage {
    return .{ .summary = summary, .description = "", .amend = false, .allowEmpty = false, .options = &.{} };
}

/// The read of the status of the working tree `path`, which the list names as its repository.
pub fn readIn(path: []const u8) t.StatusRead {
    return .{ .worktree = path, .repository = path };
}

/// What git or an executor said, `said`, holds `words`: the words of the case a test is about,
/// and not of any failure.
pub fn expectSays(said: []const u8, words: []const u8) !void {
    if (std.mem.find(u8, said, words) != null) return;
    std.debug.print("expected the words \"{s}\" in: {s}\n", .{ words, said });
    return error.TestExpectedWords;
}

/// The changes of a status are `expected`.
pub fn expectChanges(expected: []const t.Change, changes: []const t.Change) !void {
    return expectPaths(t.Change, expected, changes);
}

/// The files of commits or of the stash are `expected`.
pub fn expectFiles(expected: []const t.ChangedFile, files: []const t.ChangedFile) !void {
    return expectPaths(t.ChangedFile, expected, files);
}

fn expectPaths(comptime T: type, expected: []const T, changes: []const T) !void {
    errdefer for (changes) |change| std.debug.print("  {t} {s}\n", .{ change.kind, change.path });
    try std.testing.expectEqual(expected.len, changes.len);
    for (expected, changes) |want, got| {
        try std.testing.expectEqualStrings(want.path, got.path);
        try std.testing.expectEqual(want.kind, got.kind);
    }
}
