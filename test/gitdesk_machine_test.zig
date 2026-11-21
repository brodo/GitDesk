//! GitDesk's machine (src/machine.zig) compiles, its tables line up with its
//! enums, and the C header of its ABI compiles and agrees with the Zig side.

const std = @import("std");
const uim = @import("uim");
const m = uim.machine;
const gitdesk = @import("gitdesk_machine");
const g = gitdesk.M;
const types = gitdesk.types;
const invariants = @import("gitdesk_invariants.zig");
/// gitdesk.h, as a C compiler reads it.
const h = @import("gitdesk_h");

test "enums and tables have the same order" {
    const mach = g.machine;
    inline for (.{
        .{ g.View, mach.views },
        .{ g.Route, mach.routes },
        .{ g.Operation, mach.operations },
        .{ g.Task, mach.tasks },
    }) |pair| {
        const names = @typeInfo(pair[0]).@"enum".field_names;
        try std.testing.expectEqual(names.len, pair[1].len);
        inline for (names, 0..) |name, i| try std.testing.expectEqualStrings(name, pair[1][i].name);
    }
    // What a view accepts is its own actions, the global ones and the app's it doesn't replace:
    // every view takes the one that closes its window, and the app's that quits.
    for (mach.views) |v| {
        var own: usize = 0;
        var closes = false;
        var quits = false;
        for (v.accepts) |a| {
            closes = closes or a.def.do == .close;
            quits = quits or a.def.action == @backingInt(g.Action.@"app.quit");
            if (a.source != null) own += 1;
        }
        try std.testing.expect(closes and quits);
        try std.testing.expectEqual(v.actions.len, own);
    }
}

test "start is the app-state load, in no window, and a window of a repository opens its repository" {
    const start = g.machine.start;
    try std.testing.expect(start == .operation);
    try std.testing.expectEqual(g.Operation.@"Op.LoadAppState", @as(g.Operation, @fromBackingInt(start.operation)));
    const repository = g.machine.windows[@backingInt(g.WindowKind.Repository)].start;
    try std.testing.expectEqual(g.Operation.@"Op.OpenWindow", @as(g.Operation, @fromBackingInt(repository.operation)));
    try std.testing.expectEqual(3, @typeInfo(g.WindowKind).@"enum".field_names.len);
}

test "every target index is in range" {
    const mach = g.machine;
    for (mach.views) |v| for (v.actions) |a| try checkTarget(a.do);
    for (mach.routes) |r| {
        for (r.cases) |do| try checkTarget(do);
        try checkTarget(r.otherwise);
    }
    for (mach.operations) |op| {
        try checkTarget(op.then);
        for (op.errors) |e| try checkTarget(e.target);
    }
}

fn checkTarget(t: m.Target) !void {
    const mach = g.machine;
    switch (t) {
        .view => |i| try std.testing.expect(i < mach.views.len),
        .route => |i| try std.testing.expect(i < mach.routes.len),
        .operation => |i| try std.testing.expect(i < mach.operations.len),
        .replace => |inner| try checkTarget(inner.*),
        .open, .open_each, .reopen, .reopen_with => |k| try std.testing.expect(k < mach.windows.len),
        .open_at => |o| {
            try std.testing.expect(o.kind < mach.windows.len);
            try checkTarget(o.target.*);
        },
        .back, .home, .stay, .quit, .close => {},
    }
}

test "the header declares every struct as Zig lays it out" {
    @setEvalBranchQuota(1_000_000);
    var structs: usize = 0;
    inline for (comptime std.meta.declarations(types)) |name| {
        // types.zig also holds constants of the data, such as `page_size`.
        if (@TypeOf(@field(types, name)) != type) continue;
        const T = @field(types, name);
        if (@typeInfo(T) != .@"struct") continue;
        // The header leaves out what no value of the ABI uses, such as the state.
        if (!@hasDecl(h, "gd_" ++ name)) continue;
        const declared = uim.cabi.Held(T);
        const in_c = @field(h, "gd_" ++ name);
        try std.testing.expectEqual(@sizeOf(declared), @sizeOf(in_c));
        inline for (@typeInfo(declared).@"struct".field_names) |field|
            try std.testing.expectEqual(@offsetOf(declared, field), @offsetOf(in_c, field));
        structs += 1;
    }
    try std.testing.expect(structs > 90);
    inline for (uim.abi.function_names) |name| try std.testing.expect(@hasDecl(h, "gd_" ++ name));
    // An int keeps its width, and the names of the ids are there for logging.
    try std.testing.expectEqual(u32, @FieldType(h.gd_LineRange, "from"));
    try std.testing.expectEqualStrings("ChangesView", std.mem.span(h.gd_view_name(h.GD_VIEW_ChangesView)));
    try std.testing.expectEqualStrings("AutoFetch", std.mem.span(h.gd_task_name(h.GD_TASK_AutoFetch)));
    // A typed function per action, field of a form, and value of an event or an effect.
    inline for (.{
        "gd_send_dialog_submit",             "gd_send_changes_file_select",      "gd_send_diff_expand",
        "gd_edit_CommitMessageForm_summary", "gd_form_CommitMessageForm",        "gd_shown_ChangesView",
        "gd_effect_Clipboard_Copy",          "gd_effect_subject",                "gd_items_diffLines",
        "gd_resolve_Clipboard_Copy",         "gd_resolve_Git_Compare",           "gd_effect_name",
        "gd_notify_status",                  "gd_send_repository_remove_submit", "gd_send_reorder_drop",
        "gd_settings",
    }) |name| try std.testing.expect(@hasDecl(h, name));
    // One send per action, and the settings named by the ABI, not by their Zig type.
    inline for (.{
        "gd_send_dialog_submit_RemoveRepositoryChoice", "gd_send_commit_drag_CommitDrag", "gd_CoreSettings",
    }) |name| try std.testing.expect(!@hasDecl(h, name));
}

test "the header numbers views, operations, actions, forms, notification kinds, lists and sources as the machine does" {
    try std.testing.expectEqual(@backingInt(g.View.ChangesView), h.GD_VIEW_ChangesView);
    try std.testing.expectEqual(@backingInt(g.Operation.@"Op.Commit"), h.GD_OP_Op_Commit);
    // An action's constant is its name with `_` for each `.`.
    @setEvalBranchQuota(100_000);
    inline for (@typeInfo(g.Action).@"enum".field_names) |name| {
        comptime var c_name: [name.len]u8 = name[0..name.len].*;
        comptime std.mem.replaceScalar(u8, &c_name, '.', '_');
        try std.testing.expectEqual(@backingInt(@field(g.Action, name)), @field(h, "GD_ACTION_" ++ c_name));
    }
    inline for (@typeInfo(g.Form).@"enum".field_names) |name|
        try std.testing.expectEqual(@backingInt(@field(g.Form, name)), @field(h, "GD_FORM_" ++ name));
    inline for (@typeInfo(g.NotificationKind).@"enum".field_names) |name| try std.testing.expectEqual(
        @backingInt(@field(g.NotificationKind, name)),
        @field(h, "GD_NOTIFICATION_" ++ name),
    );
    inline for (@typeInfo(g.List).@"enum".field_names) |name|
        try std.testing.expectEqual(@backingInt(@field(g.List, name)), @field(h, "GD_LIST_" ++ name));
    // A source's constant is its name with `_` for each `.`, and a kind it posts carries nothing.
    inline for (@typeInfo(g.Source).@"enum".field_names) |name| {
        comptime var c_name: [name.len]u8 = name[0..name.len].*;
        comptime std.mem.replaceScalar(u8, &c_name, '.', '_');
        try std.testing.expectEqual(@backingInt(@field(g.Source, name)), @field(h, "GD_SOURCE_" ++ c_name));
    }
    try std.testing.expect(@hasDecl(h, "gd_post_minute") and @hasDecl(h, "gd_post_task_ReadChanges"));
}

test "the header has the app's texts and the text of each diff area" {
    @setEvalBranchQuota(100_000);
    inline for (@typeInfo(gitdesk.texts).@"struct".decl_names) |name|
        try std.testing.expectEqualStrings(@field(g.texts, name), @field(h, "GD_TEXT_" ++ name));
    try std.testing.expectEqualStrings("Add Local Repository\u{2026}", h.GD_TEXT_add_local_repository_ellipsis);
    // The diff area is a union, whose text takes its tag.
    const Area = std.meta.Tag(types.DiffArea);
    inline for (@typeInfo(Area).@"enum".field_names) |case| {
        const area = @field(Area, case);
        const tag = @field(h, "GD_DiffArea_" ++ case);
        try std.testing.expectEqualStrings(types.DiffArea.text(area), std.mem.span(h.gd_DiffArea_text(tag)));
    }
    try std.testing.expectEqualStrings("", std.mem.span(h.gd_DiffArea_text(h.GD_DiffArea_lines)));
    try std.testing.expectEqual(null, h.gd_DiffArea_text(99));
}

test "every effect has the types of its executor, every operation lists effects, and every type compiles" {
    const effects = @typeInfo(g.Effect).@"enum".field_names;
    inline for (.{ g.Request, g.Result, g.Progress }) |U|
        try std.testing.expectEqual(effects.len, @typeInfo(U).@"union".field_names.len);
    const ops = @typeInfo(g.Operation).@"enum".field_names;
    try std.testing.expectEqual(ops.len, @typeInfo(g.OpRequest).@"union".field_names.len);
    // A commit turns its prompt off if its confirmation says so, and asks for the effects of its
    // git commands, the status after them and the comparison shown.
    try std.testing.expectEqualSlices(
        []const u8,
        &.{ "State.PromptOff", "Git.ResetIndex", "Git.Add", "Git.Apply", "Git.Commit", "Git.Status", "Git.Compare" },
        comptime uim.compile.tagNames(g.EffectOf(.@"Op.Commit")),
    );
    try std.testing.expectEqual(types.CommitMessage, @FieldType(g.Next(.@"Op.Commit"), "Git.Commit"));
    try std.testing.expectEqual(types.Status, @FieldType(@FieldType(g.Last(.@"Op.Commit"), "Git.Status"), "result"));
    // One error carries data, the git too old the start found (ADR 0162); of a failed step, the app
    // core reads the status it left.
    try std.testing.expectEqual(1, @typeInfo(g.DataError).@"enum".field_names.len);
    try std.testing.expectEqual(types.GitVersion, g.DataOf(.@"Git.TooOld"));
    inline for (@typeInfo(types).@"struct".decl_names) |name| {
        if (@TypeOf(@field(types, name)) == type) _ = @sizeOf(@field(types, name));
    }
    inline for (.{
        g.Context, g.Payload, g.ViewParams, g.ViewModel,    g.OpParams, g.Request,
        g.Result,  g.Subject, g.Fields,     g.Notification, g.Item,
    }) |T| _ = @sizeOf(T);
    // Every request names the repository it acts on, except the calls the app core does itself.
    try std.testing.expectEqual(types.Subject, g.Subject);
    var with_subject: usize = 0;
    for (g.machine.operations) |op| with_subject += @intFromBool(op.subject);
    try std.testing.expectEqual(63, with_subject);
    _ = g.actionConstants(.global, 0);
}

test "every value the machine describes has a C type, and the header declares it" {
    @setEvalBranchQuota(100_000);
    inline for (.{
        g.ViewParams, g.ViewModel, g.Request, g.Result, g.Progress, g.Fields, g.Notification, g.Item,
    }) |U| inline for (@typeInfo(U).@"union".field_types) |Case| try expectCType(Case);
    try expectCType(g.Subject);
}

/// `Case`, the type of a value that crosses the C ABI, has a C type, and the header declares it.
fn expectCType(comptime Case: type) !void {
    if (Case == void) return;
    _ = @sizeOf(uim.cabi.Held(Case));
    if (@typeInfo(Case) == .@"struct" and @typeInfo(Case).@"struct".field_names.len != 0) {
        const short = comptime blk: {
            const name = @typeName(Case);
            break :blk name[std.mem.lastIndexOfScalar(u8, name, '.').? + 1 ..];
        };
        try std.testing.expect(@hasDecl(h, "gd_" ++ short));
    }
}

/// Answers every projection with zeroes, as an empty model would.
const Zeroes = struct {
    pub fn answer(_: Zeroes, comptime p: g.Projection, _: g.ArgumentOf(p)) g.AnswerOf(p) {
        return std.mem.zeroes(g.AnswerOf(p));
    }
};

/// A window whose live state is all zero.
const ZeroWindow = struct {
    of: *const g.WindowState,

    pub fn state(w: ZeroWindow) *const g.WindowState {
        return w.of;
    }
};

test "every condition compiles on the machine's types and runs on an empty state" {
    @setEvalBranchQuota(1_000_000);
    const state = std.mem.zeroes(types.State);
    const window_state: g.WindowState = .{ .Repository = std.mem.zeroes(types.WindowState) };
    const window: ?ZeroWindow = .{ .of = &window_state };
    const c = g.conditions;
    const mach = g.machine;
    const err: ?g.ErrorInfo = .{ .name = .@"Git.Failed", .cause = "" };
    // Each view on top, with its own params, all zero.
    var held: usize = 0;
    inline for (@typeInfo(g.View).@"enum".field_names, 0..) |name, i| {
        const at: g.View = @field(g.View, name);
        const params = @unionInit(g.ViewParams, name, std.mem.zeroes(@FieldType(g.ViewParams, name)));
        const cx = .{
            .state = &state,
            .view = @as(?g.View, at),
            .params = params,
            .answers = Zeroes{},
            .window = window,
        };
        for (0..mach.views[i].actions.len) |a| held += @intFromBool(c.when(.{ .view = at }, a, cx));
        for (0..mach.global.len) |a| held += @intFromBool(c.when(.global, a, cx));
        held += @intFromBool(c.requires(at, cx));
    }
    const view: ?g.View = .ChangesView;
    for (mach.routes, 0..) |r, i| for (0..r.cases.len) |k| {
        const cx = .{
            .state = &state,
            .view = view,
            .params = g.Context{},
            .context = g.Context{},
            .payload = @as(g.Payload, .none),
            .@"error" = err,
            .answers = Zeroes{},
            .window = window,
        };
        held += @intFromBool(c.routeCase(@fromBackingInt(@intCast(i)), k, cx));
    };
    for (0..mach.tasks.len) |i| {
        const cx = .{ .state = &state, .view = view, .window = window };
        held += @intFromBool(c.taskWhen(@fromBackingInt(@intCast(i)), cx));
    }
    try std.testing.expect(held != 0);
}

test "GitDesk's invariants hold on an empty state, except where a repository's view is shown" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var problems: uim.sim.Problems = .{ .arena = arena.allocator() };
    var state = std.mem.zeroes(types.WindowState);
    try invariants.check(state, .WelcomeConfigureGit, &problems);
    try std.testing.expectEqual(0, problems.list.items.len);
    try invariants.check(state, .ChangesView, &problems);
    try std.testing.expectEqual(1, problems.list.items.len);
    try std.testing.expect(std.mem.startsWith(u8, problems.list.items[0], "RepositoryViewsNeedRepository"));
    state.repositoryOpen = true;
    state.repo.conflictedFiles = 2;
    state.repo.branchPublished = true;
    try invariants.check(state, .ChangesView, &problems);
    try std.testing.expectEqual(3, problems.list.items.len);
}

/// What the simulator needs to know about GitDesk: its invariants.
const World = struct {
    app: *EmptyApp,

    /// A result with nothing in it.
    pub fn execute(_: *World, _: std.mem.Allocator, comptime effect: g.Effect, _: anytype) !g.ResultOf(effect) {
        return uim.typed.blank(g.ResultOf(effect));
    }

    pub fn check(
        _: *World,
        sim: *const uim.sim.Simulation(g).Simulator,
        shown: *const EmptyApp.R.Shown,
        problems: *uim.sim.Problems,
    ) !void {
        for (shown.windows) |w| {
            const top = w.top() orelse continue;
            const state = switch (sim.rt.stateOfWindow(w.id).*) {
                inline else => |of_kind| of_kind,
            };
            try invariants.check(state, top.view, problems);
        }
    }
};

/// An app core whose state, requests, subjects and view models are all zero.
const EmptyApp = struct {
    const R = uim.Runtime(g);

    pub fn state(_: *const EmptyApp, _: std.mem.Allocator, _: []const R.Running) R.State {
        return std.mem.zeroes(R.State);
    }

    pub fn windowState(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime kind: g.WindowKind,
        _: g.WindowRef,
        _: []const R.Running,
    ) g.WindowStateOf(kind) {
        return std.mem.zeroes(g.WindowStateOf(kind));
    }

    /// The window of no repository, at the start.
    pub fn opens(_: *const EmptyApp, _: std.mem.Allocator, comptime kind: g.WindowKind) []const g.WindowParamsOf(kind) {
        if (comptime kind != .Repository) return &.{};
        return &.{.{}};
    }

    /// The window of no repository, after a clone, a create or an add.
    pub fn reopens(_: *const EmptyApp, _: std.mem.Allocator, comptime op: g.Operation, _: R.Call(op)) g.ReopensOf(op) {
        return .{};
    }

    pub fn project(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime p: g.Projection,
        _: ?g.WindowRef,
        _: g.ArgumentOf(p),
        _: []const R.Running,
    ) g.AnswerOf(p) {
        return std.mem.zeroes(g.AnswerOf(p));
    }

    pub fn prepare(_: *const EmptyApp, _: std.mem.Allocator, comptime op: g.Operation, _: R.Call(op)) R.Prepared(op) {
        return .{ .request = uim.typed.blank(g.OpRequestOf(op)) };
    }

    /// The first effect the operation lists, with a blank request; then done.
    pub fn step(
        _: *EmptyApp,
        _: std.mem.Allocator,
        comptime op: g.Operation,
        _: R.StepCall(op),
        last: ?g.Last(op),
    ) g.Next(op) {
        const effects = comptime uim.compile.tagNames(g.EffectOf(op));
        if (last != null or effects.len == 0) return .done;
        const Request = g.RequestOf(@field(g.Effect, effects[0]));
        return @unionInit(g.Next(op), effects[0], uim.typed.blank(Request));
    }

    pub fn subject(_: *const EmptyApp, _: std.mem.Allocator, comptime op: g.Operation, _: R.Call(op)) g.Subject {
        return std.mem.zeroes(g.Subject);
    }

    /// No source is on.
    pub fn sources(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime source: g.Source,
        _: ?g.WindowRef,
    ) g.SourceRequestsOf(source) {
        return null;
    }

    /// Every reason is worded by its name.
    pub fn whyNot(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime condition: g.Condition,
        _: g.WindowRef,
        reason: g.ReasonOf(condition),
        _: g.Action,
    ) []const u8 {
        return @tagName(reason);
    }

    pub fn viewModel(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime view: g.View,
        _: g.WindowRef,
        _: g.ViewParamsOf(view),
        _: []const R.Running,
    ) g.ViewModelOf(view) {
        return uim.typed.blank(g.ViewModelOf(view));
    }

    pub fn validate(_: *const EmptyApp, _: std.mem.Allocator, comptime form: g.Form, _: g.WindowRef) R.Checked(form) {
        return .{ .fields = .{} };
    }

    fn zeroCase(comptime U: type, tag: std.meta.Tag(U)) U {
        switch (tag) {
            inline else => |t| return @unionInit(U, @tagName(t), std.mem.zeroes(@FieldType(U, @tagName(t)))),
        }
    }
};

test "the typed runtime runs the machine: start, a result, an action, a task, a notification and a query" {
    const R = EmptyApp.R;
    var app: EmptyApp = .{};
    const rt = R.create(std.testing.allocator, R.App.of(&app));
    defer rt.destroy();
    // The machine starts with a blocking request in no window, then opens a window, which shows
    // no view while it reads its repository, and shows its first view when that ends.
    const started = rt.start().shown;
    try std.testing.expectEqual(0, started.windows.len);
    const first = (rt.takeStarted())[0];
    try std.testing.expectEqual(.@"Op.LoadAppState", first.call.op);
    try std.testing.expectEqual(.@"Git.Version", first.waitsFor().?);
    const loaded = EmptyApp.zeroCase(g.Result, first.waitsFor().?);
    const opened = (rt.resolve(first.call.id, first.step, .{ .result = loaded })).shown;
    const window = opened.windows[0].id;
    try std.testing.expectEqual(0, opened.windows[0].stack.len);
    try std.testing.expect(opened.blocking(window) != null);
    const reads = (rt.takeStarted())[0];
    try std.testing.expectEqual(.@"Op.OpenWindow", reads.call.op);
    const read = EmptyApp.zeroCase(g.Result, reads.waitsFor().?);
    const shown = (rt.resolve(reads.call.id, reads.step, .{ .result = read })).shown.window(window).?;
    try std.testing.expectEqual(shown.top().?.view, rt.top(window).?.view);
    try std.testing.expect(shown.actions.len != 0);
    for (rt.availableActions(window)) |action| try std.testing.expect(rt.isAvailable(window, action));
    _ = rt.sendAny(window, shown.actions[0], .none, shown.revision);
    _ = rt.takeStarted();
    _ = rt.refresh();
    inline for (@typeInfo(g.Task).@"enum".field_names) |name| _ = rt.startTask(window, @field(g.Task, name));
    inline for (@typeInfo(g.Notification).@"union".field_names) |name| {
        const data = std.mem.zeroes(@FieldType(g.Notification, name));
        _ = rt.notify(@unionInit(g.Notification, name, data));
    }
    inline for (@typeInfo(g.Fields).@"union".field_names) |name| {
        const fields = std.mem.zeroes(@FieldType(g.Fields, name));
        _ = rt.edit(window, @unionInit(g.Fields, name, fields), null);
    }
    var range: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer range.deinit();
    inline for (@typeInfo(g.List).@"enum".field_names) |name| {
        _ = rt.slice(range.allocator(), window, @field(g.List, name), 0, 1, null);
    }
}

/// A core of GitDesk's machine without an app behind it, for the C ABI.
const Project = struct {
    app_core: EmptyApp = .{},

    pub const machine = g;

    pub fn allocator() std.mem.Allocator {
        return std.testing.allocator;
    }

    pub fn create(gpa: std.mem.Allocator, _: std.Io, _: g.Settings) !*Project {
        const p = try gpa.create(Project);
        p.* = .{};
        return p;
    }

    pub fn destroy(p: *Project) void {
        std.testing.allocator.destroy(p);
    }

    pub fn app(p: *Project) EmptyApp.R.App {
        return .of(&p.app_core);
    }
};

/// The first effect the shell is asked to run.
const FirstEffect = struct {
    io: std.Io,
    effect_id: std.atomic.Value(u32) = .init(std.math.maxInt(u32)),
    seen: std.Io.Event = .unset,

    fn onEvent(_: ?*anyopaque, event: *const uim.abi.Event) callconv(.c) void {
        uim.abi.releaseEvent(event);
    }

    fn onEffect(ctx: ?*anyopaque, effect: *const uim.abi.Effect) callconv(.c) void {
        const first: *FirstEffect = @ptrCast(@alignCast(ctx.?));
        defer uim.abi.releaseEffect(effect);
        // Only the first is noted; the core is destroyed with the others unanswered.
        if (first.effect_id.load(.acquire) != std.math.maxInt(u32)) return;
        first.effect_id.store(effect.effect_id, .release);
        first.seen.set(first.io);
    }
};

test "the C ABI runs the machine: the shell is asked for git's version" {
    @setEvalBranchQuota(100_000);
    const C = uim.abi.Abi(Project);
    // Every function of the ABI compiles on the machine's types.
    inline for (uim.abi.function_names) |name| _ = &@field(C, name);
    var first: FirstEffect = .{ .io = std.testing.io };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const nowhere: g.Settings = .{ .stateDir = "/nowhere", .git = "/nowhere/git", .gitEnvironment = .{} };
    const settings = try uim.cabi.write(arena.allocator(), nowhere);
    const core = C.create(&settings).?;
    defer C.destroy(core);
    _ = C.start(core, FirstEffect.onEvent, FirstEffect.onEffect, null, null, &first);
    try first.seen.waitTimeout(first.io, .{ .duration = .{ .raw = .fromSeconds(20), .clock = .awake } });
    // Without routes, every effect is the shell's: the first is the first step of loading the app's state.
    try std.testing.expectEqual(@backingInt(g.Effect.@"Git.Version"), first.effect_id.load(.acquire));
}

test "the simulator makes values of every type of the machine" {
    @setEvalBranchQuota(1_000_000);
    const S = uim.sim.Simulation(g);
    var app: EmptyApp = .{};
    var world: World = .{ .app = &app };
    for (0..3) |seed| {
        const rt = EmptyApp.R.create(std.testing.allocator, .of(&app));
        defer rt.destroy();
        var simulator: S.Simulator = .init(std.testing.allocator, rt, .of(&world), seed, .{});
        defer simulator.deinit();
        // An app core that does nothing may break an invariant; the run must only get that far.
        if (try simulator.run(80)) |violation| violation.deinit();
    }
}

/// The stacks of views a window of one kind can hold, with every condition taken either way
/// and the slot of the window followed: the spike of the bound on a window's stack. It
/// allocates nothing, so it runs when the test runs and when it is compiled.
const Stacks = struct {
    t: *const m.Tables,
    kind: usize,
    /// Each state is the slot, then the stack: `free`, or the detached operation in flight.
    states: [max_states][cap + 1]u16 = undefined,
    lens: [max_states]u8 = undefined,
    count: usize = 0,
    index: [max_states * 2]u32 = @splat(0),
    memo: [1 << 17]u64 = @splat(0),
    followed_count: usize = 0,
    deepest: usize = 0,
    deepest_at: usize = 0,
    /// An `.openAt` of the kind, which the spike does not follow, or a table that is full.
    gave_up: bool = false,

    const cap = 8;
    const max_states = 4096;
    const free: u16 = 0xffff;

    fn hash(slot: u16, stack: []const u16, extra: u32) u64 {
        var sum: u64 = 0xcbf29ce484222325;
        for ([_]u32{ slot, extra }) |x| sum = (sum ^ x) *% 0x100000001b3;
        for (stack) |x| sum = (sum ^ x) *% 0x100000001b3;
        return sum | 1;
    }

    fn add(e: *Stacks, slot: u16, stack: []const u16) void {
        if (stack.len == 0) return;
        var at: usize = @intCast(hash(slot, stack, 0) % e.index.len);
        while (e.index[at] != 0) : (at = (at + 1) % e.index.len) {
            const i = e.index[at] - 1;
            if (e.states[i][0] == slot and std.mem.eql(u16, e.states[i][1..e.lens[i]], stack)) return;
        }
        if (e.count == max_states) {
            e.gave_up = true;
            return;
        }
        e.states[e.count][0] = slot;
        @memcpy(e.states[e.count][1 .. stack.len + 1], stack);
        e.lens[e.count] = @intCast(stack.len + 1);
        e.index[at] = @intCast(e.count + 1);
        if (stack.len > e.deepest) {
            e.deepest = stack.len;
            e.deepest_at = e.count;
        }
        e.count += 1;
    }

    fn rank(e: *Stacks, view: u16) u2 {
        return e.t.views[view].kind.rank();
    }

    fn show(e: *Stacks, slot: u16, stack: []const u16, view: u16) void {
        var buf: [cap + 2]u16 = undefined;
        var n = stack.len;
        @memcpy(buf[0..n], stack);
        const kind = e.t.views[view].kind;
        switch (kind) {
            .main => n = 0,
            .dialog => while (n > 0 and e.rank(buf[n - 1]) > 0) : (n -= 1) {},
            else => while (n > 0 and e.rank(buf[n - 1]) > 0 and e.rank(buf[n - 1]) >= kind.rank()) : (n -= 1) {},
        }
        if (kind == .dialog and n > 0 and buf[n - 1] == view) return e.add(slot, buf[0..n]);
        buf[n] = view;
        e.add(slot, buf[0 .. n + 1]);
    }

    /// Was the route or the operation `node` followed from the state before?
    fn followed(e: *Stacks, slot: u16, stack: []const u16, node: u32) bool {
        const key = hash(slot, stack, node + 1);
        var at: usize = @intCast(key % e.memo.len);
        while (e.memo[at] != 0) : (at = (at + 1) % e.memo.len) if (e.memo[at] == key) return true;
        e.followed_count += 1;
        if (e.followed_count * 2 > e.memo.len) e.gave_up = true else e.memo[at] = key;
        return false;
    }

    fn failed(e: *Stacks, slot: u16, stack: []const u16, op: u16) void {
        for (e.t.operations[op].errors) |r| e.go(slot, stack, r.target, null);
        for (e.t.errors) |r| e.go(slot, stack, r.target, null);
    }

    /// `then` is the action's, in place of the operation's.
    fn go(e: *Stacks, slot: u16, stack: []const u16, target: m.Target, then: ?m.Target) void {
        const t = e.t;
        if (stack.len >= cap or e.gave_up) return;
        switch (target) {
            .view => |v| e.show(slot, stack, v),
            .route => |r| {
                if (e.followed(slot, stack, r)) return;
                for (t.routes[r].cases) |to| e.go(slot, stack, to, null);
                e.go(slot, stack, t.routes[r].otherwise, null);
            },
            .operation => |o| {
                if (then == null and e.followed(slot, stack, @as(u32, 1 << 16) + o)) return;
                const op = t.operations[o];
                e.failed(slot, stack, o);
                // One reached while the slot is taken fails with `Busy`.
                if (op.mode != .concurrent and slot != free) return;
                e.go(if (op.mode == .detached) o else slot, stack, then orelse op.then, null);
            },
            .back => e.add(slot, if (stack.len > 1) stack[0 .. stack.len - 1] else stack),
            .home => e.add(slot, stack[0..@min(stack.len, 1)]),
            .stay => e.add(slot, stack),
            .replace => |inner| {
                const closes = stack.len > 0 and t.views[stack[stack.len - 1]].kind != .main;
                e.go(slot, if (closes) stack[0 .. stack.len - 1] else stack, inner.*, then);
            },
            .reopen, .reopen_with => |k| if (k == e.kind) e.go(slot, &.{}, t.windows[k].start, null),
            .open_at => |o| if (o.kind == e.kind) {
                e.gave_up = true;
            },
            .quit, .open, .open_each, .close => {},
        }
    }

    fn run(e: *Stacks) void {
        e.go(free, &.{}, e.t.windows[e.kind].start, null);
        var next: usize = 0;
        while (next < e.count) : (next += 1) {
            const slot = e.states[next][0];
            var stack: [cap]u16 = undefined;
            const n = e.lens[next] - 1;
            @memcpy(stack[0..n], e.states[next][1 .. n + 1]);
            if (n >= cap) continue;
            const view = e.t.views[stack[n - 1]];
            for (view.accepts) |a| if (!a.app and !(a.exclusive and slot != free)) {
                e.go(slot, stack[0..n], a.def.do, a.def.then);
            };
            if (view.requires) |otherwise| e.go(slot, stack[0..n], otherwise, null);
            // The detached call ends: the view is shown again, or its error route is followed.
            if (slot != free) {
                e.add(free, stack[0..n]);
                e.failed(free, stack[0..n], slot);
            }
        }
    }
};

/// Explore when the test is compiled too, to see what the check costs there.
const stacks_at_comptime = false;

test "spike: the stacks a window of GitDesk can hold are bounded" {
    const t = &g.machine;
    for (0..t.windows.len) |k| {
        const e = try std.testing.allocator.create(Stacks);
        defer std.testing.allocator.destroy(e);
        e.* = .{ .t = t, .kind = k };
        e.run();
        // No stack reaches the depth the exploration stops at, so the states are all there are.
        try std.testing.expect(!e.gave_up);
        try std.testing.expect(e.deepest < Stacks.cap);
    }
    if (stacks_at_comptime) {
        const deepest = comptime found: {
            @setEvalBranchQuota(4_000_000_000);
            var e: Stacks = .{ .t = &g.machine, .kind = 0 };
            e.run();
            break :found e.deepest;
        };
        try std.testing.expect(deepest < Stacks.cap);
    }
}
