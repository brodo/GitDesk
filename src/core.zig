//! GitDesk's core as a library: the machine, the app core, the executors
//! and the C ABI the shells call, exported under the prefix `gd`
//! (docs/architecture-core-abi.md). `zig build` writes it as
//! `zig-out/lib/libgitdesk.a`, with its header `zig-out/include/gitdesk.h`.
//!
//! A shell creates it with `gd_settings`: the folder of the app's state,
//! the git program and what git runs with, which the executors are created
//! with, and what the shell can do, which the app core is created with. The
//! core reads nothing of the process it runs in.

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
    /// The build the core is made from, the commit with `+changes` where git listed a change, as
    /// the build asked git (`tools/build_name.zig`): the first line of a log names it
    /// (docs/adr/0281-a-log-names-the-build-it-was-recorded-on.md).
    pub const build = @import("gitdesk_build").build;

    gpa: Allocator,
    app_core: *gitdesk_app.App,
    executors: *exec.Executors,
    /// The runner of each source of the machine: the intervals, whose length the app core
    /// gives, the minute's among them with the time it reads from the host's clock, and the
    /// executors' watcher of a working tree
    /// (docs/adr/index.md#0156,
    /// docs/adr/index.md#0157,
    /// docs/adr/index.md#0158).
    source_routes: [3]Host.SourceRoute,

    /// Fails as `SettingsError` if the folder, git or the askpass helper is not an absolute path.
    pub fn create(gpa: Allocator, io: Io, settings: M.Settings) !*Project {
        try check(settings);
        const project = try gpa.create(Project);
        errdefer gpa.destroy(project);
        const executors = try exec.Executors.create(gpa, io, .{
            .git = settings.git,
            .git_environment = settings.gitEnvironment,
            .state_dir = settings.stateDir,
            .askpass = settings.askpass,
        });
        errdefer executors.destroy();
        project.* = .{
            .gpa = gpa,
            .app_core = gitdesk_app.App.create(gpa, .of(settings)),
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
};

pub const SettingsError = error{
    /// The folder of the app's state is not an absolute path.
    StateDirNotAbsolute,
    /// The git program is not named by an absolute path.
    GitNotAbsolute,
    /// The askpass helper is not named by an absolute path.
    AskpassNotAbsolute,
};

/// What the settings must hold for a core to be created from them.
pub fn check(settings: M.Settings) SettingsError!void {
    if (!std.fs.path.isAbsolute(settings.stateDir)) return error.StateDirNotAbsolute;
    if (!std.fs.path.isAbsolute(settings.git)) return error.GitNotAbsolute;
    if (settings.askpass) |helper| if (!std.fs.path.isAbsolute(helper)) return error.AskpassNotAbsolute;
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
    const complete: M.Settings = .{
        .stateDir = state,
        .git = git,
        .gitEnvironment = .{},
        .started = 0,
        .utcOffset = 0,
    };
    try check(complete);
    // A relative path is not a place to keep a state in, nor a program to start.
    var relative_state = complete;
    relative_state.stateDir = "state";
    try std.testing.expectError(error.StateDirNotAbsolute, check(relative_state));
    var git_by_name = complete;
    git_by_name.git = "git";
    try std.testing.expectError(error.GitNotAbsolute, check(git_by_name));
    // The askpass helper is a program to start too, or none.
    var with_helper = complete;
    with_helper.askpass = if (windows) "C:\\GitDesk\\gitdesk-askpass.exe" else "/Applications/GitDesk.app/askpass";
    try check(with_helper);
    var helper_by_name = complete;
    helper_by_name.askpass = "askpass";
    try std.testing.expectError(error.AskpassNotAbsolute, check(helper_by_name));
}
