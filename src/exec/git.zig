//! Runs the `git` command line as a child process
//! (docs/adr/0042-executors-run-the-git-command-line.md). A command runs in
//! a directory, with an environment that keeps git from asking anything and
//! from translating what it prints, and its output is read whole.
//!
//! Only output git makes for programs is parsed: porcelain formats, `-z`,
//! and formats the caller spells out. What git prints for people is passed
//! on as the cause of a failure and never read.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Environ = std.process.Environ;

/// What the commands of git inherit. git is started by its name, and the
/// `Io` finds it on the `PATH` of its environment.
pub const Git = struct {
    /// The environment of every command outside a repository.
    env: Environ.Map,

    /// What is set on top of the environment git is given.
    const fixed = [_][2][]const u8{
        // Never ask for a password or a passphrase on a terminal nobody sees.
        .{ "GIT_TERMINAL_PROMPT", "0" },
        // Messages and dates as git writes them without a locale.
        .{ "LC_ALL", "C" },
        .{ "LANGUAGE", "C" },
        // No pager and no editor: a command that wants one fails instead of waiting.
        .{ "GIT_PAGER", "cat" },
        .{ "GIT_EDITOR", "true" },
        .{ "GIT_MERGE_AUTOEDIT", "no" },
    };

    /// `env` is the environment the shell gave the core, or what a test puts
    /// in its place; it is copied.
    pub fn init(gpa: Allocator, env: *const Environ.Map) Allocator.Error!Git {
        var map = try env.clone(gpa);
        errdefer map.deinit();
        for (fixed) |pair| try map.put(pair[0], pair[1]);
        return .{ .env = map };
    }

    pub fn deinit(git: *Git) void {
        git.env.deinit();
        git.* = undefined;
    }

    /// The environment of the commands in the repository whose working tree
    /// is `cwd`, and in no other: git doesn't look for a repository above
    /// that folder, so a working tree that is gone is an error and not the
    /// repository that happens to be around it. The caller owns it.
    pub fn confinedTo(git: *const Git, gpa: Allocator, cwd: []const u8) Allocator.Error!Environ.Map {
        var map = try git.env.clone(gpa);
        errdefer map.deinit();
        try map.put("GIT_CEILING_DIRECTORIES", std.fs.path.dirname(cwd) orelse cwd);
        return map;
    }
};

pub const Output = struct {
    stdout: []const u8,
    stderr: []const u8,
    /// The exit code; 255 for a command that a signal ended.
    code: u8,
};

pub const Error = error{
    /// git ended with an exit code that says it failed; `Run.cause` says why.
    GitFailed,
    /// There is no git on the `PATH`.
    GitNotFound,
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
        const argv = try r.arena.alloc([]const u8, args.len + 1);
        argv[0] = "git";
        @memcpy(argv[1..], args);

        var child = std.process.spawn(r.io, .{
            .argv = argv,
            .cwd = .{ .path = r.cwd },
            .environ_map = r.env orelse &r.git.env,
            .stdin = .ignore,
            .stdout = .pipe,
            .stderr = .pipe,
            .create_no_window = true,
        }) catch |e| switch (e) {
            error.Canceled => return error.Canceled,
            // Either git or the folder is missing.
            error.FileNotFound => if (Io.Dir.cwd().access(r.io, r.cwd, .{})) |_| {
                r.cause = "git was not found on the PATH";
                return error.GitNotFound;
            } else |_| return r.fail("git could not be started in {s}: it doesn't exist", .{r.cwd}),
            else => return r.fail("git could not be started in {s}: {t}", .{ r.cwd, e }),
        };
        defer child.kill(r.io);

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
            if (stdout.buffered().len > limit) return error.OutputTooLong;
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
        return error.GitFailed;
    }

    /// Fails as `GitFailed` with a cause of GitDesk's own.
    pub fn fail(r: *Run, comptime fmt: []const u8, args: anytype) Error {
        r.cause = r.arena.print(fmt, args) catch return error.OutOfMemory;
        return error.GitFailed;
    }
};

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
