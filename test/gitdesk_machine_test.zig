//! The machine generated from docs/ux/gitdesk-ui.ziggy compiles, its tables
//! line up with its enums, docs/ux/gitdesk-ui.json is a copy of it, and the C
//! header of its ABI compiles and agrees with the Zig side. Its Zig types
//! compile.

const std = @import("std");
const uim = @import("uim");
const m = uim.machine;
const g = @import("gitdesk_machine");
/// gitdesk.h, as a C compiler reads it.
const h = @import("gitdesk_h");

test "enums and tables have the same order" {
    const mach = g.machine;
    inline for (.{
        .{ g.View, mach.views },
        .{ g.Route, mach.routes },
        .{ g.Operation, mach.operations },
        .{ g.Task, mach.tasks },
        .{ g.Invariant, mach.invariants },
    }) |pair| {
        const names = @typeInfo(pair[0]).@"enum".field_names;
        try std.testing.expectEqual(names.len, pair[1].len);
        inline for (names, 0..) |name, i| try std.testing.expectEqualStrings(name, pair[1][i].name);
    }
    inline for (@typeInfo(g.Action).@"enum".field_names, 0..) |name, i|
        try std.testing.expectEqualStrings(name, mach.action_names[i]);
}

test "the checked-in JSON is what the machine file generates" {
    if (std.mem.eql(u8, @embedFile("generated_json"), @embedFile("checked_in_json"))) return;
    std.debug.print(
        "docs/ux/gitdesk-ui.json differs from docs/ux/gitdesk-ui.ziggy. " ++
            "Edit the .ziggy file, then run `zig build json`.\n",
        .{},
    );
    return error.MachineJsonOutOfDate;
}

test "start is the app-state load" {
    const start = g.machine.start;
    try std.testing.expect(start == .operation);
    try std.testing.expectEqual(g.Operation.@"Op.LoadAppState", @as(g.Operation, @fromBackingInt(start.operation)));
}

test "every target index is in range" {
    const mach = g.machine;
    for (mach.views) |v| for (v.actions) |a| try checkTarget(a.do);
    for (mach.routes) |r| {
        for (r.cases) |c| try checkTarget(c.do);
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
        .back, .home, .stay, .quit => {},
    }
}

test "the machine starts by loading the app state" {
    // An app core without hooks: every operation becomes an empty request.
    var app: struct {} = .{};
    const rt = try uim.Runtime.create(std.testing.allocator, &g.machine, uim.App.of(&app), .{ .check_app = false });
    defer rt.destroy();
    const ev = try rt.start();
    try std.testing.expect(ev == .requested);
    try std.testing.expectEqualStrings("Op.LoadAppState", ev.requested.call.op_name);
}

test "the header declares every struct as Zig lays it out" {
    @setEvalBranchQuota(100_000);
    var structs: usize = 0;
    inline for (comptime std.meta.declarations(g.c)) |name| {
        const declared = @field(g.c, name);
        if (@typeInfo(declared) != .@"struct") continue;
        const in_c = @field(h, "gd_" ++ name);
        try std.testing.expectEqual(@sizeOf(declared), @sizeOf(in_c));
        inline for (@typeInfo(declared).@"struct".field_names) |field|
            try std.testing.expectEqual(@offsetOf(declared, field), @offsetOf(in_c, field));
        structs += 1;
    }
    try std.testing.expect(structs > 0);
    inline for (uim.abi.function_names) |name| try std.testing.expect(@hasDecl(h, "gd_" ++ name));
}

test "the header numbers views and operations as the machine does" {
    try std.testing.expectEqual(@backingInt(g.View.ChangesView), h.GD_VIEW_ChangesView);
    try std.testing.expectEqual(@backingInt(g.Operation.@"Op.Commit"), h.GD_OP_Op_Commit);
}

test "every operation has the Zig types of its executor, and every type compiles" {
    const ops = @typeInfo(g.Op).@"struct".decl_names;
    const names = @typeInfo(g.Operation).@"enum".field_names;
    try std.testing.expectEqual(names.len, ops.len);
    inline for (names) |name| {
        const op = @field(g.Op, name);
        try std.testing.expectEqualStrings(name, op.name);
        _ = @sizeOf(op.Request);
        _ = @sizeOf(op.Result);
    }
    try std.testing.expectEqual(g.machine.error_data.len, @typeInfo(g.Failure).@"union".field_names.len);
    inline for (@typeInfo(g.types).@"struct".decl_names) |name| _ = @sizeOf(@field(g.types, name));
    inline for (.{
        g.Context, g.Payload, g.ViewParams, g.ViewModel,    g.OpParams, g.Request,
        g.Result,  g.Subject, g.Fields,     g.Notification, g.Item,
    }) |T| _ = @sizeOf(T);
    _ = g.actionConstants(null, 0);
}

test "every value the machine describes crosses the C ABI as a struct" {
    const mach = g.machine;
    for (mach.views) |v| {
        try std.testing.expect(v.view_model.?.layout != null);
        if (v.params) |s| try std.testing.expect(s.layout != null);
        for (v.lists) |l| try std.testing.expect(l.item.layout != null);
        for (v.actions) |a| if (a.payload) |s| try std.testing.expect(s.layout != null);
    }
    for (mach.global) |a| if (a.payload) |s| try std.testing.expect(s.layout != null);
    for (mach.operations) |op| inline for (.{ "request", "result", "subject" }) |key| {
        if (@field(op, key)) |s| try std.testing.expect(s.layout != null);
    };
    for (mach.error_data) |d| try std.testing.expect(d.schema.layout != null);
    for (mach.notifications) |n| try std.testing.expect(n.schema.layout != null);
    for (mach.form_fields) |f| try std.testing.expect(f.?.layout != null);
}

test "every condition compiles on the machine's types and runs on an empty state" {
    const state = std.mem.zeroes(g.types.State);
    const c = g.conditions;
    const mach = g.machine;
    const view: ?g.View = .ChangesView;
    const err: ?uim.runtime.ErrorInfo = .{ .name = "Git.Failed", .cause = "" };
    // Each view with its own params, all zero.
    var held: usize = 0;
    inline for (@typeInfo(g.View).@"enum".field_names, 0..) |name, i| {
        const at: g.View = @field(g.View, name);
        const params = @unionInit(g.ViewParams, name, std.mem.zeroes(@FieldType(g.ViewParams, name)));
        const cx = .{ .state = state, .view = view, .params = params };
        for (0..mach.views[i].actions.len) |a| held += @intFromBool(c.when(at, a, cx));
        for (0..mach.global.len) |a| held += @intFromBool(c.when(null, a, cx));
        held += @intFromBool(c.requires(at, cx));
    }
    for (mach.routes, 0..) |r, i| for (0..r.cases.len) |k| {
        const cx = .{ .state = state, .view = view, .params = g.Context{}, .payload = g.Payload{}, .@"error" = err };
        held += @intFromBool(c.routeCase(@fromBackingInt(@intCast(i)), k, cx));
    };
    for (0..mach.tasks.len) |i| {
        held += @intFromBool(c.taskWhen(@fromBackingInt(@intCast(i)), .{ .state = state, .view = view }));
    }
    // With no view open; an empty state shown in ChangesView breaks RepositoryViewsNeedRepository.
    const no_view: ?g.View = null;
    for (0..mach.invariants.len) |i|
        try std.testing.expect(c.invariantHolds(@fromBackingInt(@intCast(i)), .{ .state = state, .view = no_view }));
    try std.testing.expect(!c.invariantHolds(.RepositoryViewsNeedRepository, .{ .state = state, .view = view }));
    try std.testing.expect(held != 0);
}
