//! Drives GitDesk's app core through `uim.Runtime(M)` with no host: a test
//! sends an action, checks the request it makes, resolves it with a prepared
//! result, and checks the view, the view model and the state. The test is
//! the shell and the executor.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
pub const App = gitdesk_app.App;
pub const M = gitdesk_app.M;
pub const t = gitdesk_app.t;
pub const Rt = gitdesk_app.Rt;
const must = uim.must;

/// The repository the journeys start in.
pub const demo = "/r/demo";

pub const Options = struct {
    welcome_completed: bool = true,
    /// Start without a repository.
    blank: bool = false,
    /// The status of `demo`; `Journey.status(.{})` if null.
    status: ?t.Status = null,
    settings: ?t.Settings = null,
    aliases: []const t.RepositoryAlias = &.{},
};

/// A status snapshot without its version: `demo` with two changed files and two pushed commits.
pub const Over = struct {
    repository: ?[]const u8 = demo,
    branch: []const u8 = "main",
    defaultBranch: []const u8 = "main",
    branches: []const []const u8 = &.{ "main", "feature-x" },
    published: []const []const u8 = &.{ "main", "feature-x" },
    remote: bool = true,
    ahead: u32 = 0,
    behind: u32 = 0,
    unpushedTags: u32 = 0,
    changes: []const t.Change = &.{ .{ .path = "app.js", .kind = .modified }, .{ .path = "notes.txt", .kind = .new } },
    stash: bool = false,
    operation: ?t.Operation = null,
    conflicts: []const []const u8 = &.{},
    commits: []const t.CommitInfo = &.{
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{} },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    },
    totalCommits: u32 = 2,
};

/// A request the runtime started and the journey has not resolved.
const Started = struct {
    id: u64,
    op: M.Operation,
};

pub const Journey = struct {
    gpa: Allocator,
    arena: std.heap.ArenaAllocator,
    app: *App,
    rt: *Rt,
    /// What the last message led to.
    ev: Rt.Event = .waiting,
    started: std.ArrayList(Started) = .empty,
    /// Counts the status snapshots, as an executor does.
    version: u64 = 0,

    /// A session that has loaded its state: in `ChangesView` of `demo`, unless `options` say otherwise.
    pub fn start(options: Options) !*Journey {
        const j = try begin();
        errdefer j.destroy();
        try j.finish(.@"Op.LoadAppState", .{ .@"Op.LoadAppState" = j.appState(options) });
        return j;
    }

    /// A session whose first request, for the app's state, is in flight.
    pub fn begin() !*Journey {
        const gpa = std.testing.allocator;
        const j = try gpa.create(Journey);
        j.* = .{ .gpa = gpa, .arena = .init(gpa), .app = App.create(gpa), .rt = undefined };
        j.rt = Rt.create(gpa, .of(j.app));
        j.ev = j.rt.start();
        j.collect();
        return j;
    }

    pub fn destroy(j: *Journey) void {
        j.rt.destroy();
        j.app.destroy();
        j.started.deinit(j.gpa);
        j.arena.deinit();
        j.gpa.destroy(j);
    }

    /// What an executor loads at start.
    pub fn appState(j: *Journey, options: Options) t.AppState {
        return .{
            .welcomeCompleted = options.welcome_completed,
            .repositories = if (options.blank) &.{} else &.{demo},
            .current = if (options.blank) null else demo,
            .status = if (options.blank) null else options.status orelse j.status(.{}),
            .identity = .{ .name = "Ada", .email = "ada@example.com" },
            .settings = options.settings,
            .aliases = options.aliases,
        };
    }

    /// A fresh status snapshot, newer than every one before it: that of
    /// `demo` as the journeys start in it, with the fields `over` names.
    pub fn status(j: *Journey, over: Over) t.Status {
        j.version += 1;
        var s: t.Status = undefined;
        s.version = j.version;
        inline for (@typeInfo(Over).@"struct".field_names) |name| @field(s, name) = @field(over, name);
        return s;
    }

    // ---- messages ----

    /// Sends `action` with the payload of its type, `{}` for none.
    pub fn send(j: *Journey, comptime action: M.Action, payload: M.PayloadOf(action)) void {
        j.ev = j.rt.send(action, payload, null);
        j.collect();
    }

    pub fn edit(j: *Journey, fields: M.Fields) void {
        j.ev = j.rt.edit(fields, null);
        j.collect();
    }

    pub fn notify(j: *Journey, notification: M.Notification) void {
        j.ev = j.rt.notify(notification);
        j.collect();
    }

    pub fn startTask(j: *Journey, task: M.Task) void {
        j.ev = j.rt.startTask(task);
        j.collect();
    }

    /// An executor reports progress for the request `id`.
    pub fn progress(j: *Journey, id: u64, data: M.Progress) void {
        j.ev = j.rt.progress(id, data);
    }

    /// The user asks to cancel the request `id`.
    pub fn cancel(j: *Journey, id: u64) void {
        j.ev = j.rt.cancel(id);
    }

    /// Shows the top view again.
    pub fn refresh(j: *Journey) void {
        j.ev = j.rt.refresh();
    }

    fn collect(j: *Journey) void {
        for (j.rt.takeStarted()) |r|
            must(j.started.append(j.gpa, .{ .id = r.call.id, .op = r.call.op }));
    }

    // ---- requests ----

    fn newest(j: *Journey, op: M.Operation) !usize {
        var i = j.started.items.len;
        while (i > 0) {
            i -= 1;
            if (j.started.items[i].op == op) return i;
        }
        std.debug.print("expected a request for {t}; the last event was {t}\n", .{ op, j.ev });
        if (j.ev == .rejected) std.debug.print("  {t}: {s}\n", .{ j.ev.rejected.reason, j.ev.rejected.detail });
        return error.TestExpectedRequest;
    }

    /// The newest request for `op` that the journey has not resolved. It must
    /// be in flight; it is valid until the next message.
    pub fn request(j: *Journey, op: M.Operation) !*const Rt.Request {
        const made = j.started.items[try j.newest(op)];
        return j.rt.request(made.id) orelse error.TestRequestNotInFlight;
    }

    /// The id of the newest unresolved request for `op`, in flight or replaced.
    pub fn idOf(j: *Journey, op: M.Operation) !u64 {
        return j.started.items[try j.newest(op)].id;
    }

    /// How many requests the journey has not resolved.
    pub fn unresolved(j: *const Journey) usize {
        return j.started.items.len;
    }

    /// Resolves the request `id` the way an executor reports its outcome.
    pub fn resolve(j: *Journey, id: u64, outcome: Rt.Outcome) void {
        for (j.started.items, 0..) |made, i| if (made.id == id) {
            _ = j.started.orderedRemove(i);
            break;
        };
        j.ev = j.rt.resolve(id, outcome);
        j.collect();
    }

    /// The newest request for `op` ends with `result`.
    pub fn finish(j: *Journey, op: M.Operation, result: M.Result) !void {
        j.resolve(try j.idOf(op), .{ .result = result });
    }

    /// The newest request for `op` ends with a result that holds nothing but `snapshot`.
    pub fn finishWith(j: *Journey, op: M.Operation, snapshot: t.Status) !void {
        switch (op) {
            inline else => |o| {
                if (@FieldType(M.Result, @tagName(o)) != t.StatusResult) return error.TestNotAStatusResult;
                try j.finish(op, @unionInit(M.Result, @tagName(o), .{ .status = snapshot }));
            },
        }
    }

    /// The newest request for `op`, whose result has no type, ends.
    pub fn finishEmpty(j: *Journey, op: M.Operation) !void {
        switch (op) {
            inline else => |o| {
                if (@FieldType(M.Result, @tagName(o)) != void) return error.TestResultHasAType;
                try j.finish(op, @unionInit(M.Result, @tagName(o), {}));
            },
        }
    }

    /// The newest request for `op` fails.
    pub fn fail(j: *Journey, op: M.Operation, err: Rt.OpError) !void {
        j.resolve(try j.idOf(op), .{ .failure = err });
    }

    // ---- what is shown ----

    pub fn shown(j: *const Journey) !*const Rt.Shown {
        switch (j.ev) {
            .shown => |s| return s,
            .rejected => |r| std.debug.print("expected shown, got rejected: {t} ({s})\n", .{ r.reason, r.detail }),
            .failed => |f| std.debug.print("expected shown, got failed: {t} ({s})\n", .{ f.reason, f.cause }),
            else => std.debug.print("expected shown, got {t}\n", .{j.ev}),
        }
        return error.TestExpectedShown;
    }

    pub fn expectView(j: *const Journey, view: M.View) !void {
        try std.testing.expectEqual(view, (try j.shown()).view);
    }

    pub fn expectStack(j: *const Journey, views: []const M.View) !void {
        try std.testing.expectEqualSlices(M.View, views, (try j.shown()).stack);
    }

    pub fn expectRejected(j: *const Journey, reason: uim.runtime.RejectedReason) !void {
        if (j.ev != .rejected) {
            std.debug.print("expected rejected, got {t}\n", .{j.ev});
            return error.TestExpectedRejected;
        }
        try std.testing.expectEqual(reason, j.ev.rejected.reason);
    }

    /// The form of the view shown, as the app core's `validate` said it
    /// last: its values, and an error and a hint per field.
    pub fn form(j: *const Journey, comptime f: M.Form) !Rt.Checked(f) {
        const shown_form = (try j.shown()).form orelse {
            std.debug.print("expected the form {t}, but the view shown has none\n", .{f});
            return error.TestExpectedForm;
        };
        if (shown_form.form() != f) {
            std.debug.print("expected the form {t}, got {t}\n", .{ f, shown_form.form() });
            return error.TestExpectedForm;
        }
        return @field(shown_form.checked, @tagName(f));
    }

    /// What a shell's busy overlay says while the machine waits for a
    /// blocking request: the `doing` of that request in the event's
    /// `running`. Null while nothing blocks.
    pub fn busy(j: *const Journey) !?[]const u8 {
        const blocking = (try j.shown()).blocking() orelse return null;
        return blocking.doing;
    }

    /// Is `action` available in the view shown?
    pub fn can(j: *const Journey, action: M.Action) !bool {
        return std.mem.findScalar(M.Action, (try j.shown()).actions, action) != null;
    }

    /// The live state, valid until the next message.
    pub fn state(j: *Journey) t.State {
        return j.rt.state().*;
    }

    /// The operations of the requests in flight, as the view shown lists them.
    pub fn expectRunning(j: *const Journey, ops: []const M.Operation) !void {
        const running = (try j.shown()).running;
        try std.testing.expectEqual(ops.len, running.len);
        for (ops, running) |op, r| try std.testing.expectEqual(op, r.op);
    }
};
