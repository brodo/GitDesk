//! GitDesk's `World` for the simulator (uim/docs/architecture.md, section
//! 5.1): a fake git that answers the effects the app core's steps ask for
//! from repositories in memory, the values a user could pick right now,
//! changes from outside the app, and the invariants that need the world.
//!
//! The fake git stands in for the executors. It answers each effect, each
//! about one git command, one read or one change of the saved state, and
//! acts on the repository of the call's subject or the one the effect
//! names, never on the current one. Like an executor, it reads what to do
//! from the effect's request alone, never from the call's request, params or
//! payload, and decides nothing that follows: which step comes next is the
//! app core's. It reads neither the runtime nor the app core as it executes,
//! which in a session through a host it does on an executor's thread: what a
//! switch opens, which a change from outside spares, it reads from the calls
//! the simulator hands it (`calls`). `candidates`, `disturb` and `check` read
//! the app core, on the core thread.
//!
//! It keeps git's graph (docs/adr/index.md#0159):
//! a commit names its parents and holds a tree of files, each with a number for its content, whose
//! text it holds or makes up of the number; a branch, a tag and a branch of a remote as the last
//! fetch saw it name a commit; a remote is a repository elsewhere with branches of its own. What
//! git shows of a history, how far a branch is ahead of its upstream and which commits a remote
//! has are read from the graph, and a diff from the text of its files.
//!
//! What the fake does at random comes from the seed the simulator starts the
//! session with (`begin`): the state it starts in, and whether a command
//! stops at a conflict, which it works out from the seed and what the command
//! names. So the steps of a session replay to the same course, in whatever
//! order its effects end. `disturb` draws from the generator of its step.
//!
//! The fake is the folder `fake_git/`: its repositories (`repository.zig`), the text of their
//! files (`text.zig`), its commands (`commands.zig`), what changes outside (`outside.zig`), the
//! causes that last (`causes.zig`) and the world that holds them (`world.zig`). This file is what
//! the simulation is given.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const App = gitdesk_app.App;
const M = gitdesk_app.M;
const Rt = gitdesk_app.Rt;
const world_file = @import("fake_git/world.zig");
const repo_file = @import("fake_git/repository.zig");
const commands_file = @import("fake_git/commands.zig");
const outside_file = @import("fake_git/outside.zig");
pub const S = world_file.S;
pub const World = world_file.World;
pub const started = world_file.started;
pub const Histories = world_file.Histories;
pub const Repo = repo_file.Repo;
pub const Patch = repo_file.Patch;

/// The kinds of point, in their order.
pub const kinds = std.enums.values(std.meta.Tag(S.Point));

/// Every point of the machine.
pub const all_points: S.PointSet = all: {
    @setEvalBranchQuota(S.points.len * 100);
    var set: S.PointSet = .{};
    for (S.points) |p| set.put(p);
    break :all set;
};

/// How many points of each kind `reached` holds.
pub fn countKinds(reached: *const S.PointSet) [kinds.len]usize {
    var out: [kinds.len]usize = @splat(0);
    for (S.points, reached.at) |p, yes| out[@backingInt(std.meta.activeTag(p))] += @intFromBool(yes);
    return out;
}

/// A fresh GitDesk for the simulator: the app core, its runtime and the world.
pub const Core = struct {
    gpa: Allocator,
    app: *App,
    git: World,
    runtime: *Rt,
    world: S.World,

    pub fn create(gpa: Allocator) !*Core {
        return createSharing(gpa, null);
    }

    /// A core whose world takes the ordinary history from `histories`, and keeps it there.
    pub fn createSharing(gpa: Allocator, histories: ?*world_file.Histories) !*Core {
        const core = try gpa.create(Core);
        errdefer gpa.destroy(core);
        // A shell that can do every case, so every action is explored (ADR 0175).
        const app = App.create(gpa, .every(world_file.started));
        errdefer app.destroy();
        const git: World = try .init(gpa, app, histories);
        core.* = .{ .gpa = gpa, .app = app, .git = git, .runtime = undefined, .world = .of(core) };
        core.runtime = Rt.create(gpa, .of(app));
        return core;
    }

    pub fn destroy(core: *Core) void {
        core.runtime.destroy();
        core.git.deinit();
        core.app.destroy();
        core.gpa.destroy(core);
    }

    /// The fake runs the effect, and hears how it ended (`World.heard`).
    pub fn execute(core: *Core, a: Allocator, comptime effect: M.Effect, job: *S.Job) !M.ResultOf(effect) {
        const request = @field(job.request.effect.?, @tagName(effect));
        const result = core.git.execute(a, effect, job) catch |e| {
            if (e == error.OpFailed) try core.git.heard(effect, job.request.subject, request, null);
            return e;
        };
        try core.git.heard(effect, job.request.subject, request, result);
        return result;
    }

    /// The question of each kind, which a round of an exploration may aim a command that talks
    /// to a remote at (`commands.Aim`).
    pub const Aim = commands_file.Aim;
    pub const aims = commands_file.aims;

    pub fn calls(core: *Core, held: []const Rt.InTurn) !void {
        return core.git.handCalls(held);
    }

    pub fn begin(core: *Core, seed: u64) !void {
        return core.git.begin(seed);
    }

    pub fn left(
        core: *Core,
        a: Allocator,
        comptime effect: M.Effect,
        job: *S.Job,
        failure: S.Rt.OpError,
        random: std.Random,
    ) !void {
        try core.git.heard(effect, job.request.subject, @field(job.request.effect.?, @tagName(effect)), null);
        return core.git.leaveWork(a, effect, job, failure, random);
    }

    pub fn candidates(
        core: *Core,
        a: Allocator,
        place: S.Place,
        field: []const u8,
        window: ?*const Rt.OpenWindow,
    ) !?uim.sim.Candidates {
        return core.git.candidates(a, place, field, if (window) |w| w.id else null);
    }

    pub fn disturb(core: *Core, a: Allocator, random: std.Random) !S.Disturbed {
        return core.git.disturb(a, random);
    }

    /// The changes from outside a script names (`outside.Change`).
    pub const Change = outside_file.Change;

    pub fn disturbAs(core: *Core, a: Allocator, change: Change) !S.Disturbed {
        return outside_file.disturbAs(&core.git, a, change);
    }

    pub fn post(
        core: *Core,
        a: Allocator,
        comptime source: M.Source,
        request: M.SourceRequestOf(source),
        random: std.Random,
    ) !?S.Posted {
        return core.git.post(a, source, request, core.onlyRun(a, source), random);
    }

    /// The id of the run of `source` that is on, where it is the only one: the run the simulator
    /// posts for, as it posts only for a run that is on, on the core thread. Null where none is on,
    /// or more than one, of a source of a window open in several.
    fn onlyRun(core: *Core, a: Allocator, source: M.Source) ?u64 {
        var only: ?u64 = null;
        for (core.runtime.runsOn(a)) |run| if (run.source == source) {
            if (only != null) return null;
            only = run.id;
        };
        return only;
    }

    /// Each window that shows a view is held to the world, with the model of its own.
    pub fn check(core: *Core, sim: *const S.Simulator, shown: *const Rt.Shown, problems: *uim.sim.Problems) !void {
        // Once every message was handled, the newest time the world gave reached the core where
        // the run it was posted for is on still: the runtime refuses a post only for a run that is
        // off, and turns no run on again under its id.
        const delivered: World.Delivered = if (!sim.settled())
            .waiting
        else if (core.git.minute_run) |run|
            if (core.runtime.runOf(run) != null) .newest else .handled
        else
            .handled;
        for (shown.windows) |*window| {
            if (window.top() == null) continue;
            const state = switch (core.runtime.stateOfWindow(window.id).*) {
                inline else => |of_kind| of_kind,
            };
            try core.git.check(
                sim.quiet(),
                delivered,
                // GitDesk's quit asks nothing, so one the app decides is never withdrawn: a call
                // that ends meanwhile follows no target, as one the quit stops follows none.
                window.closing or shown.quit != .none,
                window,
                shown.running,
                state,
                core.runtime.calls(problems.arena),
                core.runtime,
                problems,
            );
        }
        // A window that shows a repository shows the one its params name: what a clone, a create or
        // an add made, its window takes for its own (ADR 0239).
        for (shown.windows) |*window| if (window.kind == .Repository) {
            const model = core.app.windows.get(window.id) orelse continue;
            const shows = model.current.get() orelse continue;
            const named = window.params.Repository.repository orelse "none";
            if (!std.mem.eql(u8, shows, named)) try problems.add("a window of {s} shows {s}", .{ named, shows });
        };
        // A tag that waits for a push in the model waits in the saved state too, which keeps one
        // deleted outside until its next write, while no effect is in flight (ADR 0253).
        if (sim.quiet()) for (core.app.shared.tags_to_push.get() orelse &.{}) |held| for (held.tags) |tag| {
            if (!core.git.waitsToPush(held.repository, tag)) try problems.add(
                "the tag {s} of {s} waits for a push, which the saved state lacks",
                .{ tag, held.repository },
            );
        };
        // Two windows never show one repository (ADR 0236).
        const open = core.app.windows.values();
        for (open, 0..) |w, i| for (open[i + 1 ..]) |other| {
            const mine = w.current.get() orelse continue;
            const theirs = other.current.get() orelse continue;
            if (std.mem.eql(u8, mine, theirs)) try problems.add("two windows show {s}", .{mine});
        };
    }
};

/// Makes the cores of a simulation, each with the allocator the simulator hands it.
pub const Maker = struct {
    /// The points no round can reach, by what the app core does: an exploration takes them as
    /// settled, and a round that reaches one is a violation
    /// (docs/adr/index.md#0205).
    /// A merge and a cherry-pick check their form again as their request is built, but each is
    /// made from its dialog only by a submit that needs the form valid, in the same message and on
    /// the same model, or by an action that submits no form: no confirmation comes between.
    /// The identity is the last step of the start, which reads no status: its call ends with it, so
    /// no report of it comes once the call went on
    /// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
    /// The windows About and Keyboard Shortcuts start with their view and offer only to close it,
    /// and an app action acts in no window: no call of them runs, so no close of them waits for one.
    /// A commit's menu shares its conditions with the menu bar
    /// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md): it opens on one commit and
    /// only while no commit is being moved, and no move starts under it, so the reasons the menu
    /// bar gives for no commit selected and for a move are never the menu's.
    pub const never = [_]S.Point{
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .oneCommitSelected = .moving } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .oneCommitSelected = .notOne } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .oneCommitOfCurrentSelected = .moving } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .oneCommitOfCurrentSelected = .notOne } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .commitHasTag = .moving } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .commitHasTag = .notOne } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .commitIsHead = .moving } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .commitNotPushed = .moving } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .commitNotPushed = .notOne } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .commitIsNotHead = .moving } } },
        .{ .reason = .{ .view = .CommitContextMenu, .reason = .{ .commitIsNotHead = .notOne } } },
        .{ .op_error = .{ .op = .@"Op.Merge", .@"error" = .@"Form.Invalid" } },
        .{ .op_error = .{ .op = .@"Op.CherryPick", .@"error" = .@"Form.Invalid" } },
        .{ .stale = .@"Git.Identity" },
        .{ .closing = .About },
        .{ .closing = .KeyboardShortcuts },
    };

    /// The places the exploration goes on from beside those its rounds find (test/scripts.zig).
    pub const scripts = @import("scripts.zig").all;

    /// The histories of the ordinary state its cores share, if they share them: each core then
    /// makes a history no core of the maker made before.
    histories: ?*world_file.Histories = null,

    pub fn make(maker: *const Maker, gpa: Allocator) !*Core {
        return Core.createSharing(gpa, maker.histories);
    }
};
