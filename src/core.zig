//! GitDesk's core as a library: the machine, the app core, the executors
//! and the C ABI the shells call, exported under the prefix `gd`
//! (docs/architecture.md, section 6). `zig build` writes it as
//! `zig-out/lib/libgitdesk.a`, with its header `zig-out/include/gitdesk.h`.
//!
//! A shell creates it with `gd_settings`: the folder of the app's state,
//! the git program and what git runs with. The core reads nothing of the
//! process it runs in.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const gitdesk_app = @import("gitdesk_app");
pub const exec = @import("exec/executors.zig");

pub const M = gitdesk.M;
const Host = uim.Host(M);

/// What `uim.abi` builds a core from.
pub const Project = struct {
    pub const machine = M;

    gpa: Allocator,
    app_core: *gitdesk_app.App,
    executors: *exec.Executors,
    /// The runner of each source of the machine: the intervals, whose length the app core
    /// gives, and the executors' watcher of a working tree
    /// (docs/adr/0156-the-machine-names-its-sources-and-the-host-runs-them.md,
    /// docs/adr/0157-the-watcher-and-the-tick-are-sources.md).
    source_routes: [3]Host.SourceRoute,

    /// Fails as `SettingsError` if the folder or git is not an absolute path.
    pub fn create(gpa: Allocator, _: Io, settings: M.Settings) !*Project {
        try check(settings);
        const project = try gpa.create(Project);
        errdefer gpa.destroy(project);
        const executors = try exec.Executors.create(gpa, .{
            .git = settings.git,
            .git_environment = settings.gitEnvironment,
            .state_dir = settings.stateDir,
        });
        project.* = .{
            .gpa = gpa,
            .app_core = gitdesk_app.App.create(gpa),
            .executors = executors,
            .source_routes = .{
                Host.sourceRoute(.@"Fetch.Due", uim.host.every),
                Host.sourceRoute(.@"Folder.Watch", &executors.watcher),
                Host.sourceRoute(.@"Clock.Minute", uim.host.every),
            },
        };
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

    pub fn sourceRoutes(project: *Project) []const Host.SourceRoute {
        return &project.source_routes;
    }

    /// The system's clock, which the host reads before each message: the time the app core
    /// words its times against (docs/adr/0152-a-time-is-worded-by-how-long-ago-it-was.md).
    pub fn clock(_: *Project, io: Io) i64 {
        return uim.host.wallClock(null, io);
    }
};

pub const SettingsError = error{
    /// The folder of the app's state is not an absolute path.
    StateDirNotAbsolute,
    /// The git program is not named by an absolute path.
    GitNotAbsolute,
};

/// What the settings must hold for a core to be created from them.
pub fn check(settings: M.Settings) SettingsError!void {
    if (!std.fs.path.isAbsolute(settings.stateDir)) return error.StateDirNotAbsolute;
    if (!std.fs.path.isAbsolute(settings.git)) return error.GitNotAbsolute;
}

comptime {
    uim.abi.exportAll(Project, "gd");
}

test {
    _ = exec;
}

test "the project gives the host the system's clock, in milliseconds since 1970" {
    // The host reads it before each message; the project's state plays no part in it.
    const now = Project.clock(undefined, std.testing.io);
    // After 2026-01-01 00:00 UTC, and before 2100.
    try std.testing.expect(now > 1_767_225_600_000 and now < 4_102_444_800_000);
}

test "the state and git are named by absolute paths" {
    const windows = builtin.os.tag == .windows;
    const state = if (windows) "D:\\state" else "/tmp/state";
    const git = if (windows) "C:\\Git\\cmd\\git.exe" else "/usr/bin/git";
    try check(.{ .stateDir = state, .git = git, .gitEnvironment = .{} });
    // A relative path is not a place to keep a state in, nor a program to start.
    const relative_state: M.Settings = .{ .stateDir = "state", .git = git, .gitEnvironment = .{} };
    try std.testing.expectError(error.StateDirNotAbsolute, check(relative_state));
    const git_by_name: M.Settings = .{ .stateDir = state, .git = "git", .gitEnvironment = .{} };
    try std.testing.expectError(error.GitNotAbsolute, check(git_by_name));
}
