//! GitDesk's core as a library: the machine, the app core, the executors
//! and the C ABI the shells call, exported under the prefix `gd`
//! (docs/architecture.md, section 6). `zig build` writes it as
//! `zig-out/lib/libgitdesk.a`, with its header `zig-out/include/gitdesk.h`.
//!
//! A shell creates it with `gd_Settings`: the folder of the app's state, or
//! none for GitDesk's folder in the place the platform keeps the data of an
//! app.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Environ = std.process.Environ;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const gitdesk_app = @import("gitdesk_app");
pub const exec = @import("exec/executors.zig");

pub const M = gitdesk.M;
const Host = uim.Host(M);

/// How often the current repository is fetched in the background.
pub const auto_fetch_every: Io.Duration = .fromSeconds(5 * 60);

/// What `uim.abi` builds a core from.
pub const Project = struct {
    pub const machine = M;

    gpa: Allocator,
    app_core: *gitdesk_app.App,
    executors: *exec.Executors,

    const auto_fetch = [_]Host.Timer{.{ .task = .AutoFetch, .every = auto_fetch_every }};

    /// `env` is the environment of the process, which git runs in.
    pub fn create(gpa: Allocator, _: Io, env: *const Environ.Map, settings: M.Settings) !*Project {
        const state_dir = try stateDir(gpa, env, settings.stateDir);
        defer gpa.free(state_dir);

        const project = try gpa.create(Project);
        errdefer gpa.destroy(project);
        const executors = try exec.Executors.create(gpa, .{ .env = env, .state_dir = state_dir });
        project.* = .{ .gpa = gpa, .app_core = gitdesk_app.App.create(gpa), .executors = executors };
        return project;
    }

    pub fn destroy(project: *Project) void {
        project.executors.destroy();
        project.app_core.destroy();
        project.gpa.destroy(project);
    }

    pub fn app(project: *Project) uim.Runtime(M).App {
        return .of(project.app_core);
    }

    pub fn routes(project: *Project) []const Host.Route {
        return &project.executors.routes;
    }

    pub fn timers(_: *Project) []const Host.Timer {
        return &auto_fetch;
    }
};

pub const StateDirError = error{
    /// The folder the settings name is not an absolute path.
    StateDirNotAbsolute,
    /// The environment names no folder a state could live in.
    NoStateDir,
} || Allocator.Error;

/// The folder of the app's state: `chosen`, which must be absolute, else
/// GitDesk's folder where the platform keeps the data of an app.
pub fn stateDir(gpa: Allocator, env: *const Environ.Map, chosen: ?[]const u8) StateDirError![]const u8 {
    if (chosen) |dir| {
        if (!std.fs.path.isAbsolute(dir)) return error.StateDirNotAbsolute;
        return gpa.dupe(u8, dir);
    }
    const join = std.fs.path.join;
    switch (builtin.os.tag) {
        .macos => if (absolute(env, "HOME")) |home|
            return join(gpa, &.{ home, "Library", "Application Support", "GitDesk" }),
        .windows => if (absolute(env, "APPDATA")) |roaming| return join(gpa, &.{ roaming, "GitDesk" }),
        else => {
            if (absolute(env, "XDG_STATE_HOME")) |state| return join(gpa, &.{ state, "gitdesk" });
            if (absolute(env, "HOME")) |home| return join(gpa, &.{ home, ".local", "state", "gitdesk" });
        },
    }
    return error.NoStateDir;
}

/// The value of `name` if it is an absolute path.
fn absolute(env: *const Environ.Map, name: []const u8) ?[]const u8 {
    const value = env.get(name) orelse return null;
    return if (std.fs.path.isAbsolute(value)) value else null;
}

comptime {
    uim.abi.exportAll(Project, "gd");
}

test {
    _ = exec;
}

test "the state lives where the settings say, else where the platform keeps an app's data" {
    const gpa = std.testing.allocator;
    var env: Environ.Map = .init(gpa);
    defer env.deinit();
    try std.testing.expectError(error.NoStateDir, stateDir(gpa, &env, null));

    const home = if (builtin.os.tag == .windows) "C:\\Users\\ada" else "/home/ada";
    try env.put("HOME", home);
    try env.put("APPDATA", home);
    const default = try stateDir(gpa, &env, null);
    defer gpa.free(default);
    try std.testing.expect(std.mem.startsWith(u8, default, home));
    try std.testing.expect(std.ascii.endsWithIgnoreCase(default, "gitdesk"));

    const chosen = if (builtin.os.tag == .windows) "D:\\state" else "/tmp/state";
    const named = try stateDir(gpa, &env, chosen);
    defer gpa.free(named);
    try std.testing.expectEqualStrings(chosen, named);

    // A relative path is not a place to keep a state in.
    try std.testing.expectError(error.StateDirNotAbsolute, stateDir(gpa, &env, "state"));
}
