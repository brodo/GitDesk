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

/// How often the current repository is fetched in the background.
pub const auto_fetch_every: Io.Duration = .fromSeconds(5 * 60);
/// How often the task that waits for changes from outside is started. A call of it waits until
/// the watcher moves to another working tree, so this is how late it waits on the next one
/// (docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md).
pub const watch_every: Io.Duration = .fromSeconds(5);

/// What `uim.abi` builds a core from.
pub const Project = struct {
    pub const machine = M;

    gpa: Allocator,
    app_core: *gitdesk_app.App,
    executors: *exec.Executors,

    const tasks = [_]Host.Timer{
        .{ .task = .AutoFetch, .every = auto_fetch_every },
        .{ .task = .WatchChanges, .every = watch_every },
    };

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
        return &tasks;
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
