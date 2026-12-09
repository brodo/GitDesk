//! Runs the `git` command line as a child process
//! (docs/adr/index.md#0042). A command runs in
//! a directory, with an environment that keeps git from asking anything, from
//! translating what it prints and from a config of the person's changing what
//! is read of it, and its output is read whole.
//!
//! Only output git makes for programs is parsed: porcelain formats, `-z`,
//! formats the caller spells out, and the numbers of `git --version`. What
//! git prints for people is passed on as the cause of a failure and never read.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Environ = std.process.Environ;
const disk = @import("disk.zig");
pub const GitEnvironment = @import("gitdesk_machine").types.GitEnvironment;
const Version = @import("gitdesk_machine").types.Version;

/// The git program and what its commands get. git is started by the path
/// the shell named, and no path is searched for it.
pub const Git = struct {
    gpa: Allocator,
    /// The git program, absolute.
    program: []const u8,
    /// The environment of every command outside a repository: the variables
    /// of the settings and `fixed`, and nothing else.
    env: Environ.Map,

    /// What GitDesk sets on purpose: the variables of `fixed_variables`, and those that hand git
    /// the config of `fixed_config`.
    const fixed = fixed_variables ++ configVariables(&fixed_config);

    const fixed_variables = [_][2][]const u8{
        // Never ask for a password or a passphrase on a terminal nobody sees.
        .{ "GIT_TERMINAL_PROMPT", "0" },
        // Messages and dates as git writes them without a locale.
        .{ "LC_ALL", "C" },
        .{ "LANGUAGE", "C" },
        // No pager and no editor: a command that wants one fails instead of waiting.
        .{ "GIT_PAGER", "cat" },
        .{ "GIT_EDITOR", "true" },
        // An interactive rebase, as a pull under `pull.rebase=interactive` runs, takes its steps
        // as git wrote them: `sequence.editor` of the person's config is read before
        // `GIT_EDITOR`. A reorder and a squash set their own (`rewrite.zig`).
        .{ "GIT_SEQUENCE_EDITOR", "true" },
        .{ "GIT_MERGE_AUTOEDIT", "no" },
        // No lock a command can do without: a read runs beside a command that changes the
        // repository (ADR 0081), and must not take the lock of the index from it.
        .{ "GIT_OPTIONAL_LOCKS", "0" },
    };

    /// git's config that every command runs with, over the person's, as a `-c` of its command line
    /// would set it: the keys that change what a command the executors read prints, where its
    /// arguments can't say it (docs/architecture-executors.md, "git's config"). A `-c` of the
    /// command itself still sets a key over it.
    const fixed_config = [_][2][]const u8{
        // A blank line of context is a space, as every line of context is.
        .{ "diff.suppressBlankEmpty", "false" },
        // The first commit of a repository is shown against nothing: `git show` prints its patch.
        .{ "log.showRoot", "true" },
        // No line of a signature's check before a commit.
        .{ "log.showSignature", "false" },
        // Messages as UTF-8, the encoding git stores them in by default.
        .{ "i18n.logOutputEncoding", "UTF-8" },
    };

    /// The variables that hand git `config` from its environment: `GIT_CONFIG_COUNT`, and
    /// `GIT_CONFIG_KEY_<n>` and `GIT_CONFIG_VALUE_<n>` of each pair.
    fn configVariables(comptime config: []const [2][]const u8) [1 + 2 * config.len][2][]const u8 {
        var set: [1 + 2 * config.len][2][]const u8 = undefined;
        set[0] = .{ "GIT_CONFIG_COUNT", std.fmt.comptimePrint("{d}", .{config.len}) };
        for (config, 0..) |pair, n| {
            set[1 + 2 * n] = .{ std.fmt.comptimePrint("GIT_CONFIG_KEY_{d}", .{n}), pair[0] };
            set[2 + 2 * n] = .{ std.fmt.comptimePrint("GIT_CONFIG_VALUE_{d}", .{n}), pair[1] };
        }
        return set;
    }

    /// The variables of each field of `GitEnvironment` on the platform the
    /// core runs on. A field without one is ignored there.
    pub const variables: VariablesOf = if (builtin.os.tag == .windows) .{
        .searchPath = &.{"PATH"},
        .home = &.{"HOME"},
        .user = &.{"USERNAME"},
        .tempDir = &.{ "TEMP", "TMP" },
        .sshAgentSocket = &.{"SSH_AUTH_SOCK"},
        .xdgConfigHome = &.{"XDG_CONFIG_HOME"},
        .noSystemConfig = &.{"GIT_CONFIG_NOSYSTEM"},
        .userProfile = &.{"USERPROFILE"},
        .appData = &.{"APPDATA"},
        .localAppData = &.{"LOCALAPPDATA"},
        .systemRoot = &.{"SYSTEMROOT"},
        .programData = &.{"PROGRAMDATA"},
    } else .{
        .searchPath = &.{"PATH"},
        .home = &.{"HOME"},
        .user = &.{"USER"},
        .tempDir = &.{"TMPDIR"},
        .sshAgentSocket = &.{"SSH_AUTH_SOCK"},
        .xdgConfigHome = &.{"XDG_CONFIG_HOME"},
        .noSystemConfig = &.{"GIT_CONFIG_NOSYSTEM"},
    };

    /// A list of variable names for each field of `GitEnvironment`, none by default.
    const VariablesOf = blk: {
        const names = @typeInfo(GitEnvironment).@"struct".field_names;
        const T = []const []const u8;
        const none: T = &.{};
        const Attributes = std.lang.Type.Struct.FieldAttributes;
        const attrs: [names.len]Attributes = @splat(.{ .default_value_ptr = @ptrCast(&none) });
        const types: [names.len]type = @splat(T);
        break :blk @Struct(.auto, null, names, &types, &attrs);
    };

    /// `program` is the absolute path of git, and `given` what its commands
    /// run with; both are copied.
    pub fn init(gpa: Allocator, program: []const u8, given: GitEnvironment) Allocator.Error!Git {
        var map: Environ.Map = .init(gpa);
        errdefer map.deinit();
        inline for (@typeInfo(GitEnvironment).@"struct".field_names) |field| {
            if (@field(given, field)) |value| for (@field(variables, field)) |name| try map.put(name, value);
        }
        for (fixed) |pair| try map.put(pair[0], pair[1]);
        return .{ .gpa = gpa, .program = try gpa.dupe(u8, program), .env = map };
    }

    /// Whether the program is there, and is a file that runs, by what the file system says of it.
    pub fn startable(git: *const Git, io: Io) bool {
        return runs(io, git.program);
    }

    /// The absolute path of the program `name` in the first absolute folder of the search path the
    /// commands run with, where it is a file that runs, as git finds a program it starts by its
    /// name, `git-lfs` among them; null where no folder holds one.
    pub fn searched(git: *const Git, io: Io, a: Allocator, name: []const u8) Allocator.Error!?[]const u8 {
        const search = git.env.get("PATH") orelse return null;
        var folders = std.mem.splitScalar(u8, search, std.fs.path.delimiter);
        while (folders.next()) |folder| {
            if (!std.fs.path.isAbsolute(folder)) continue;
            const path = try std.fs.path.join(a, &.{ folder, name });
            if (runs(io, path)) return path;
            a.free(path);
        }
        return null;
    }

    /// The filters of Git LFS, as `git lfs install` writes them into git's config: handed to git
    /// as `fixed_config` is, where `git-lfs` is on the search path and git's config, read in no
    /// repository, sets no `filter.lfs.process`; so a repository that stores files with Git LFS
    /// works with no `git lfs install`, and nothing is written into the person's config
    /// (docs/adr/0301-git-lfs-is-shipped-with-the-app.md).
    const lfs_filters = [_][2][]const u8{
        .{ "filter.lfs.clean", "git-lfs clean -- %f" },
        .{ "filter.lfs.smudge", "git-lfs smudge -- %f" },
        .{ "filter.lfs.process", "git-lfs filter-process" },
        .{ "filter.lfs.required", "true" },
    };

    /// Hands git the filters of Git LFS (`lfs_filters`) where git-lfs is there and git's config
    /// sets none; nothing where git can't be run to read its config.
    pub fn handLfsFilters(git: *Git, io: Io) Allocator.Error!void {
        var arena: std.heap.ArenaAllocator = .init(git.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        if (try git.searched(io, a, "git-lfs") == null) return;
        // In the root folder, where no repository is, git reads the system's and the person's config.
        const ran = std.process.run(a, io, .{
            // `argv[0]` is the file to start, and no path is searched.
            .exe = .{ .path = Io.Dir.cwd() },
            .argv = &.{ git.program, "config", "--get", "filter.lfs.process" },
            .cwd = .{ .path = std.fs.path.sep_str },
            .environ_map = &git.env,
            .stdout_limit = .limited(64 * 1024),
            .stderr_limit = .limited(64 * 1024),
        }) catch |e| switch (e) {
            error.OutOfMemory => |other| return other,
            else => return,
        };
        // git config exits with 1 where the key is not set.
        if (ran.term != .exited or ran.term.exited != 1) return;
        const count = fixed_config.len;
        try git.env.put("GIT_CONFIG_COUNT", std.fmt.comptimePrint("{d}", .{count + lfs_filters.len}));
        inline for (lfs_filters, count..) |pair, n| {
            try git.env.put(std.fmt.comptimePrint("GIT_CONFIG_KEY_{d}", .{n}), pair[0]);
            try git.env.put(std.fmt.comptimePrint("GIT_CONFIG_VALUE_{d}", .{n}), pair[1]);
        }
    }

    pub fn deinit(git: *Git) void {
        git.gpa.free(git.program);
        git.env.deinit();
        git.* = undefined;
    }

    /// The environment of the commands in the repository whose working tree
    /// is `cwd`, and in no other: git doesn't look for a repository above
    /// that folder, so a working tree that is gone is an error and not the
    /// repository that happens to be around it. Where the folder around it
    /// can't be named so (`ceilingHolds`), git looks no further up than the
    /// nearest folder above that can. The caller owns it.
    pub fn confinedTo(git: *const Git, gpa: Allocator, cwd: []const u8) Allocator.Error!Environ.Map {
        var map = try git.env.clone(gpa);
        errdefer map.deinit();
        try map.put("GIT_CEILING_DIRECTORIES", ceilingOf(cwd));
        return map;
    }
};

/// Whether `path` is a file that runs.
pub fn runs(io: Io, path: []const u8) bool {
    const cwd = Io.Dir.cwd();
    const stat = cwd.statFile(io, path, .{}) catch return false;
    if (stat.kind != .file) return false;
    cwd.access(io, path, .{ .execute = builtin.os.tag != .windows }) catch return false;
    return true;
}

/// The folder `GIT_CEILING_DIRECTORIES` names for the working tree `cwd`: the one around it, or,
/// where its path holds the list's separator, which the list splits it at, the nearest folder above
/// whose path holds none.
fn ceilingOf(cwd: []const u8) []const u8 {
    var folder = std.fs.path.dirname(cwd) orelse return cwd;
    while (std.mem.findScalar(u8, folder, std.fs.path.delimiter) != null)
        folder = std.fs.path.dirname(folder) orelse break;
    return folder;
}

/// Whether `GIT_CEILING_DIRECTORIES` alone keeps git from looking above the working tree `cwd`:
/// it names the folder around it. Where it doesn't, the commands ask git where the top is
/// (`Run.atTop`).
pub fn ceilingHolds(cwd: []const u8) bool {
    return std.mem.eql(u8, ceilingOf(cwd), std.fs.path.dirname(cwd) orelse cwd);
}

test "the ceiling of a working tree is the folder around it, or the nearest above that the list can name" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    try std.testing.expectEqualStrings("/r", ceilingOf("/r/one"));
    try std.testing.expect(ceilingHolds("/r/one"));
    try std.testing.expect(ceilingHolds("/r/a:b"));
    try std.testing.expectEqualStrings("/r", ceilingOf("/r/a:b/c:d/one"));
    try std.testing.expect(!ceilingHolds("/r/a:b/one"));
    try std.testing.expectEqualStrings("/", ceilingOf("/a:b/one"));
}

/// The environment of git in each repository (`Git.confinedTo`), built once
/// when a command first runs there and kept as long as the executors.
pub const Environments = struct {
    gpa: Allocator,
    git: *const Git,
    /// Guards `maps`.
    mutex: Io.Mutex = .init,
    /// By the path of the working tree. A map never changes once it is here.
    maps: std.StringArrayHashMapUnmanaged(*Environ.Map) = .empty,

    /// `git` must outlive them.
    pub fn init(gpa: Allocator, git: *const Git) Environments {
        return .{ .gpa = gpa, .git = git };
    }

    pub fn deinit(e: *Environments) void {
        for (e.maps.keys(), e.maps.values()) |path, map| {
            e.gpa.free(path);
            map.deinit();
            e.gpa.destroy(map);
        }
        e.maps.deinit(e.gpa);
        e.* = undefined;
    }

    /// The environment of git in the repository whose working tree is `path`.
    pub fn of(e: *Environments, io: Io, path: []const u8) (Allocator.Error || Io.Cancelable)!*const Environ.Map {
        try e.mutex.lock(io);
        defer e.mutex.unlock(io);
        if (e.maps.get(path)) |known| return known;
        const key = try e.gpa.dupe(u8, path);
        errdefer e.gpa.free(key);
        const map = try e.gpa.create(Environ.Map);
        errdefer e.gpa.destroy(map);
        map.* = try e.git.confinedTo(e.gpa, path);
        errdefer map.deinit();
        try e.maps.put(e.gpa, key, map);
        return map;
    }
};

test "a repository keeps the environment of git in it, built once" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var git: Git = try .init(gpa, "/usr/bin/git", .{ .searchPath = "/bin" });
    defer git.deinit();
    var environments: Environments = .init(gpa, &git);
    defer environments.deinit();
    const own = try environments.of(io, "/r/one");
    try std.testing.expectEqualStrings("/r", own.get("GIT_CEILING_DIRECTORIES").?);
    try std.testing.expectEqualStrings("/bin", own.get("PATH").?);
    try std.testing.expectEqualStrings("0", own.get("GIT_TERMINAL_PROMPT").?);
    try std.testing.expectEqual(own, try environments.of(io, "/r/one"));
    try std.testing.expectEqualStrings("/s", (try environments.of(io, "/s/two")).get("GIT_CEILING_DIRECTORIES").?);
}

pub const Output = struct {
    stdout: []const u8,
    stderr: []const u8,
    /// The exit code; 255 for a command that a signal ended.
    code: u8,
};

pub const Error = error{
    /// git ended with an exit code that says it failed; `Run.cause` says why.
    GitFailed,
    /// The git the shell named can't be started: it is not there, or is no program that runs.
    GitNotFound,
    /// A command that talks to a remote failed; `Run.cause` says why
    /// (docs/adr/index.md#0165).
    RemoteFailed,
    /// A command of Git LFS can't run: the search path the commands run with holds no `git-lfs`
    /// (`Git.searched`); `Run.cause` says what needed it.
    LfsNotFound,
    /// The command was told to stop.
    Canceled,
    /// It printed more than the limit allows.
    OutputTooLong,
} || Allocator.Error || std.process.RunError;

/// How far a command that reports its progress has come.
pub const Progress = struct {
    /// What git is doing, such as `Receiving objects`.
    phase: []const u8,
    percent: f64,
};

/// The git commands of one piece of work: they run one after the other in
/// `cwd`, and what they print is allocated in `arena`.
pub const Run = struct {
    git: *const Git,
    io: Io,
    arena: Allocator,
    /// The folder the commands run in.
    cwd: []const u8,
    /// The environment of the commands, if it is not git's own: that of the
    /// repository they run in (`Git.confinedTo`), which outlives them.
    env: ?*const Environ.Map = null,
    /// Why the last command that failed did: what it printed for the user.
    cause: []const u8 = "",
    /// The last failure is of a command git ran and that exited as failed, not one of GitDesk's own.
    git_failed: bool = false,
    /// Asked between reads; a command stops when it says so.
    stop: ?Stop = null,
    /// Told of the progress git reports on stderr, for a command run with `--progress`.
    progress: ?Report = null,

    pub const Stop = struct {
        ctx: *anyopaque,
        ask: *const fn (ctx: *anyopaque) bool,
    };

    pub const Report = struct {
        ctx: *anyopaque,
        tell: *const fn (ctx: *anyopaque, progress: Progress) void,
    };

    /// How much a command may print before it fails as `OutputTooLong`.
    pub const default_limit = 256 * 1024 * 1024;

    /// The same commands in another folder, with git's own environment.
    pub fn in(r: *const Run, cwd: []const u8) Run {
        var other = r.*;
        other.cwd = cwd;
        other.cause = "";
        other.git_failed = false;
        other.env = null;
        return other;
    }

    /// The same commands in the repository whose working tree is `cwd`,
    /// with `env`, the environment of that repository (`Git.confinedTo`).
    pub fn confined(r: *const Run, cwd: []const u8, env: *const Environ.Map) Run {
        var other = r.in(cwd);
        other.env = env;
        return other;
    }

    /// Runs `git <args>` and returns what it printed, whatever its exit code.
    pub fn exec(r: *Run, args: []const []const u8) Error!Output {
        return r.execLimited(args, default_limit);
    }

    /// Like `exec`, and fails as `OutputTooLong` once stdout holds more than `limit` bytes.
    pub fn execLimited(r: *Run, args: []const []const u8, limit: usize) Error!Output {
        return r.execUpTo(args, limit, .fail);
    }

    /// The first `limit` bytes `git <args>` prints, or all it prints where that is less: git is
    /// ended once it printed them. Fails as `out` does where git ends with an exit code other
    /// than 0 before.
    pub fn head(r: *Run, args: []const []const u8, limit: usize) Error![]const u8 {
        const output = try r.execUpTo(args, limit, .cut);
        if (output.code != 0) return r.failed(args, output);
        return output.stdout;
    }

    /// What a command does that prints more than its limit.
    const Over = enum {
        /// It fails as `OutputTooLong`.
        fail,
        /// It is ended, and what it printed up to the limit is taken, as though it exited with 0.
        cut,
    };

    fn execUpTo(r: *Run, args: []const []const u8, limit: usize, over: Over) Error!Output {
        const argv = try r.arena.alloc([]const u8, args.len + 1);
        argv[0] = r.git.program;
        @memcpy(argv[1..], args);

        var child = std.process.spawn(r.io, .{
            // `argv[0]` is the file to start, and no path is searched.
            .exe = .{ .path = Io.Dir.cwd() },
            .argv = argv,
            .cwd = .{ .path = r.cwd },
            .environ_map = r.env orelse &r.git.env,
            .stdin = .ignore,
            .stdout = .pipe,
            .stderr = .pipe,
            .create_no_window = true,
            // A group of its own, which a kill ends whole: git and what it waits for, a hook or
            // the program that serves a fetch.
            .pgid = if (builtin.os.tag == .windows) null else 0,
        }) catch |e| switch (e) {
            error.Canceled => return error.Canceled,
            error.OutOfMemory => return error.OutOfMemory,
            // What is not there is looked for: git, then the folder it runs in.
            else => {
                if (!r.git.startable(r.io)) {
                    r.cause = try r.arena.print("git was not found at {s}", .{r.git.program});
                    r.git_failed = false;
                    return error.GitNotFound;
                }
                Io.Dir.cwd().access(r.io, r.cwd, .{}) catch
                    return r.fail("git could not be started in {s}: it doesn't exist", .{r.cwd});
                const why = disk.why(e, .start) orelse return e;
                return r.fail("git could not be started in {s}, as {s}", .{ r.cwd, why });
            },
        };
        defer killGroup(r.io, &child);

        var buffer: Io.File.MultiReader.Buffer(2) = undefined;
        var reader: Io.File.MultiReader = undefined;
        reader.init(r.arena, r.io, buffer.toStreams(), &.{ child.stdout.?, child.stderr.? });
        defer reader.deinit();
        const stdout = reader.reader(0);
        const stderr = reader.reader(1);

        // Short waits, so that a command that is told to stop does so soon.
        const poll: Io.Timeout = if (r.stop == null and r.progress == null)
            .none
        else
            .{ .duration = .{ .raw = .fromMilliseconds(50), .clock = .awake } };
        var reported: usize = 0;
        while (true) {
            if (r.stop) |stop| if (stop.ask(stop.ctx)) return error.Canceled;
            reader.fill(256, poll) catch |e| switch (e) {
                error.EndOfStream => break,
                error.Timeout => continue,
                else => |other| return other,
            };
            if (stdout.buffered().len > limit) switch (over) {
                .fail => return error.OutputTooLong,
                .cut => return .{ .stdout = (try reader.toOwnedSlice(0))[0..limit], .stderr = "", .code = 0 },
            };
            if (r.progress) |report| reported = tellProgress(report, stderr.buffered(), reported);
        }
        if (r.progress) |report| _ = tellProgress(report, stderr.buffered(), reported);
        try reader.checkAnyError();
        const term = try child.wait(r.io);
        return .{
            .stdout = try reader.toOwnedSlice(0),
            .stderr = try reader.toOwnedSlice(1),
            .code = switch (term) {
                .exited => |code| code,
                else => 255,
            },
        };
    }

    /// Ends `child` where it has not been waited for, and its group with it, with `SIGTERM`, as
    /// `Child.kill` ends the child alone: a hook git waits for ends with git. A child that was
    /// waited for leaves its group as it is, so that what git started to outlive it lives on.
    fn killGroup(io: Io, child: *std.process.Child) void {
        if (builtin.os.tag != .windows) if (child.id) |pid| {
            std.posix.kill(-pid, .TERM) catch {};
        };
        child.kill(io);
    }

    /// Runs `git <args>` and returns its stdout. An exit code other than 0
    /// fails as `GitFailed`, with what git said in `cause`.
    pub fn out(r: *Run, args: []const []const u8) Error![]const u8 {
        const output = try r.exec(args);
        if (output.code != 0) return r.failed(args, output);
        return output.stdout;
    }

    /// Like `out`, without the line end git adds.
    pub fn line(r: *Run, args: []const []const u8) Error![]const u8 {
        return std.mem.trimEnd(u8, try r.out(args), "\r\n");
    }

    /// Like `out`, for a command that talks to a remote: one that fails is `RemoteFailed`
    /// (docs/adr/index.md#0165).
    pub fn talk(r: *Run, args: []const []const u8) Error![]const u8 {
        return r.out(args) catch |e| return if (e == error.GitFailed) error.RemoteFailed else e;
    }

    /// Whether `git <args>` exits with 0. For commands that answer with their exit code.
    pub fn succeeds(r: *Run, args: []const []const u8) Error!bool {
        return (try r.exec(args)).code == 0;
    }

    /// Fails as `GitFailed` because of `output`.
    pub fn failed(r: *Run, args: []const []const u8, output: Output) Error {
        const said = std.mem.trim(u8, if (output.stderr.len != 0) output.stderr else output.stdout, " \t\r\n");
        r.cause = if (said.len != 0)
            said
        else
            r.arena.print("git {s} failed with exit code {d}", .{
                if (args.len != 0) args[0] else "", output.code,
            }) catch return error.OutOfMemory;
        r.git_failed = true;
        return error.GitFailed;
    }

    /// Fails as `RemoteFailed` because of `output` of a command that talks to a remote.
    pub fn failedTalking(r: *Run, args: []const []const u8, output: Output) Error {
        const failure = r.failed(args, output);
        return if (failure == error.GitFailed) error.RemoteFailed else failure;
    }

    /// A copy of `r` for commands that run beside other commands of the same work (`Io.async`).
    /// Only `arena`, which is thread-safe, is shared; progress is not reported.
    pub fn beside(r: Run) Run {
        var own = r;
        own.progress = null;
        return own;
    }

    /// Runs a command of git's config and returns its stdout; null where no key matches, which git
    /// says with exit code 1.
    pub fn config(r: *Run, args: []const []const u8) Error!?[]const u8 {
        const output = try r.exec(args);
        return switch (output.code) {
            0 => output.stdout,
            1 => null,
            else => r.failed(args, output),
        };
    }

    /// Like `config`, for a command that prints one value: the value without the line end git adds.
    pub fn configLine(r: *Run, args: []const []const u8) Error!?[]const u8 {
        return std.mem.trimEnd(u8, try r.config(args) orelse return null, "\r\n");
    }

    /// `path`, which git names from the folder the commands run in, as an absolute path.
    pub fn absolute(r: *const Run, path: []const u8) Allocator.Error![]const u8 {
        return if (std.fs.path.isAbsolute(path)) path else std.fs.path.join(r.arena, &.{ r.cwd, path });
    }

    /// Fails where the folder the commands run in is not the top of a working tree: where git
    /// finds no repository there, or one above it. For a working tree whose folder
    /// `GIT_CEILING_DIRECTORIES` can't confine git to (`ceilingHolds`).
    pub fn atTop(r: *Run) Error!void {
        const up = try r.line(&.{ "rev-parse", "--show-cdup" });
        if (up.len != 0) return r.fail("{s} holds no repository of its own", .{r.cwd});
    }

    /// The absolute path of the file `name` of the git folder, as `git rev-parse --git-path` names
    /// it: in the folder of a linked worktree, or of the repository.
    pub fn gitPath(r: *Run, name: []const u8) Error![]const u8 {
        return r.absolute(try r.line(&.{ "rev-parse", "--git-path", name }));
    }

    /// Fails as `GitFailed` with a cause of GitDesk's own.
    pub fn fail(r: *Run, comptime fmt: []const u8, args: anytype) Error {
        r.cause = r.arena.print(fmt, args) catch return error.OutOfMemory;
        r.git_failed = false;
        return error.GitFailed;
    }
};

/// What commands run beside others on a copy of a run (`Run.beside`) brought: `T`, or the error and
/// why.
pub fn Beside(comptime T: type) type {
    return struct {
        result: Error!T,
        cause: []const u8,
        git_failed: bool,

        /// What `own`, the copy of the run, brought with `result`.
        pub fn of(result: Error!T, own: *const Run) @This() {
            return .{ .result = result, .cause = own.cause, .git_failed = own.git_failed };
        }

        /// The result, or the error, whose cause is then the cause of `r`.
        pub fn take(brought: @This(), r: *Run) Error!T {
            return brought.result catch |e| {
                r.cause = brought.cause;
                r.git_failed = brought.git_failed;
                return e;
            };
        }
    };
}

/// `f`, a function of a run and more, as it runs beside other commands of the same work
/// (`Io.async`): on a copy of the run it is handed, with the rest of its arguments as a tuple, and
/// with what that copy brought. `f` returns an `Error` union.
pub fn besideOf(comptime f: anytype) fn (Run, RestOf(f)) Beside(PayloadOf(f)) {
    return struct {
        fn run(r: Run, rest: RestOf(f)) Beside(PayloadOf(f)) {
            var own = r.beside();
            return .of(@call(.auto, f, .{&own} ++ rest), &own);
        }
    }.run;
}

/// The arguments of `f` after its run, as a tuple.
fn RestOf(comptime f: anytype) type {
    const params = @typeInfo(@TypeOf(f)).@"fn".param_types;
    var rest: [params.len - 1]type = undefined;
    for (params[1..], &rest) |param, *of| of.* = param.?;
    return @Tuple(&rest);
}

/// What `f` returns where it succeeds.
fn PayloadOf(comptime f: anytype) type {
    return @typeInfo(@typeInfo(@TypeOf(f)).@"fn".return_type.?).error_union.payload;
}

/// Paths are taken as they are, not as patterns.
pub const literal = "--literal-pathspecs";

/// The files of the git folder GitDesk writes a patch to for `git apply`, and the paths for
/// `git add` (`changes.zig`). The calls of a repository that change it run one at a time, so one
/// name serves them all; the watcher takes neither for a change (`watcher.noise`).
pub const patch_file = "GITDESK_PATCH";
pub const paths_file = "GITDESK_PATHS";

/// Reports the last progress line that is complete in `text` after
/// `from`, and returns where the next one starts. git ends a progress line
/// with a carriage return while it counts and with a line end when done.
fn tellProgress(report: Run.Report, text: []const u8, from: usize) usize {
    var start = @min(from, text.len);
    var last: ?Progress = null;
    while (std.mem.findAnyPos(u8, text, start, "\r\n")) |end| {
        if (parseProgress(text[start..end])) |progress| last = progress;
        start = end + 1;
    }
    if (last) |progress| report.tell(report.ctx, progress);
    return start;
}

/// What a progress line of git says: `Receiving objects:  45% (9/20)`, with
/// `remote: ` before it for what the other side counts.
pub fn parseProgress(text: []const u8) ?Progress {
    var rest = std.mem.trim(u8, text, " \t");
    if (std.mem.startsWith(u8, rest, "remote: ")) rest = rest["remote: ".len..];
    const colon = std.mem.findScalar(u8, rest, ':') orelse return null;
    const percent_sign = std.mem.findScalarPos(u8, rest, colon, '%') orelse return null;
    const number = std.mem.trim(u8, rest[colon + 1 .. percent_sign], " ");
    const percent = std.fmt.parseInt(u8, number, 10) catch return null;
    if (percent > 100 or colon == 0) return null;
    return .{ .phase = rest[0..colon], .percent = @floatFromInt(percent) };
}

/// The version `git --version` prints: `git version ` and its numbers, the first word after it.
/// The first three numbers are read, and what follows them is left out, as the build of Apple's
/// git in `2.54.0 (Apple Git-157)` and that of Git for Windows in `2.56.1.windows.1`. A version of
/// two numbers, `2.36`, has a patch of 0, and so has one whose third part is no number. Null for a
/// text that names no version of at least two numbers
/// (docs/adr/index.md#0162).
pub fn parseVersion(text: []const u8) ?Version {
    const prefix = "git version ";
    const said = std.mem.trim(u8, text, " \t\r\n");
    if (!std.mem.startsWith(u8, said, prefix)) return null;
    const rest = said[prefix.len..];
    const word = rest[0 .. std.mem.findAny(u8, rest, " \t") orelse rest.len];
    var parts = std.mem.splitScalar(u8, word, '.');
    const major = decimal(parts.next() orelse return null) orelse return null;
    const minor = decimal(parts.next() orelse return null) orelse return null;
    const patch = if (parts.next()) |part| decimal(part) orelse 0 else 0;
    return .{ .major = major, .minor = minor, .patch = patch };
}

/// `text` as a number of decimal digits alone; null for anything else.
fn decimal(text: []const u8) ?u32 {
    if (text.len == 0) return null;
    for (text) |c| if (!std.ascii.isDigit(c)) return null;
    return std.fmt.parseInt(u32, text, 10) catch null;
}

test "the version of git is its first three numbers, whatever follows them" {
    const expectEqual = std.testing.expectEqual;
    const v = struct {
        fn of(major: u32, minor: u32, patch: u32) ?Version {
            return .{ .major = major, .minor = minor, .patch = patch };
        }
    }.of;
    try expectEqual(v(2, 54, 0), parseVersion("git version 2.54.0\n"));
    try expectEqual(v(2, 54, 0), parseVersion("git version 2.54.0 (Apple Git-157)\n"));
    try expectEqual(v(2, 56, 1), parseVersion("git version 2.56.1.windows.1\r\n"));
    try expectEqual(v(2, 36, 0), parseVersion("git version 2.36"));
    try expectEqual(v(2, 45, 0), parseVersion("git version 2.45.rc1"));
    try expectEqual(null, parseVersion("git version 2"));
    try expectEqual(null, parseVersion("git version two.36.0"));
    try expectEqual(null, parseVersion("git version 2.+36.0"));
    try expectEqual(null, parseVersion("git version 99999999999.0.0"));
    try expectEqual(null, parseVersion("hub version 2.14.2"));
    try expectEqual(null, parseVersion(""));
}

test "a progress line of git has a phase and a percentage" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualStrings = std.testing.expectEqualStrings;
    const receiving = parseProgress("Receiving objects:  45% (9/20), 1.2 MiB | 3 MiB/s").?;
    try expectEqualStrings("Receiving objects", receiving.phase);
    try expectEqual(45, receiving.percent);
    const remote = parseProgress("remote: Compressing objects: 100% (3/3), done.").?;
    try expectEqualStrings("Compressing objects", remote.phase);
    try expectEqual(100, remote.percent);
    try expectEqual(null, parseProgress("From /tmp/origin"));
    try expectEqual(null, parseProgress("remote: Enumerating objects: 5, done."));
    try expectEqual(null, parseProgress(""));
}

test "git gets the variables the settings name, and those GitDesk sets, and nothing else" {
    const gpa = std.testing.allocator;
    const windows = builtin.os.tag == .windows;
    var git: Git = try .init(gpa, if (windows) "C:\\Git\\cmd\\git.exe" else "/usr/bin/git", .{
        .searchPath = "/bin",
        .home = "/home/ada",
        .tempDir = "/tmp",
        .noSystemConfig = "1",
        .appData = "C:\\Users\\ada\\AppData\\Roaming",
    });
    defer git.deinit();
    const expected: []const [2][]const u8 = if (windows) &.{
        .{ "PATH", "/bin" },             .{ "HOME", "/home/ada" },
        .{ "TEMP", "/tmp" },             .{ "TMP", "/tmp" },
        .{ "GIT_CONFIG_NOSYSTEM", "1" }, .{ "APPDATA", "C:\\Users\\ada\\AppData\\Roaming" },
    } else &.{
        // A field of Windows only is ignored here.
        .{ "PATH", "/bin" }, .{ "HOME", "/home/ada" }, .{ "TMPDIR", "/tmp" }, .{ "GIT_CONFIG_NOSYSTEM", "1" },
    };
    try std.testing.expectEqual(expected.len + Git.fixed.len, git.env.count());
    for (expected) |pair| try std.testing.expectEqualStrings(pair[1], git.env.get(pair[0]).?);
    for (Git.fixed) |pair| try std.testing.expectEqualStrings(pair[1], git.env.get(pair[0]).?);
    // A field that is null leaves its variable out.
    try std.testing.expectEqual(null, git.env.get("SSH_AUTH_SOCK"));
    try std.testing.expectEqual(null, git.env.get(if (windows) "USERNAME" else "USER"));

    var confined = try git.confinedTo(gpa, if (windows) "C:\\r\\one" else "/r/one");
    defer confined.deinit();
    try std.testing.expectEqual(git.env.count() + 1, confined.count());
    try std.testing.expectEqualStrings(if (windows) "C:\\r" else "/r", confined.get("GIT_CEILING_DIRECTORIES").?);
}
