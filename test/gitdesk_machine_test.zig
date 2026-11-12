//! The machine generated from docs/ux/gitdesk-ui.json compiles and its
//! tables line up with its enums.

const std = @import("std");
const uim = @import("uim");
const m = uim.machine;
const g = @import("gitdesk_machine");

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
    const rt = try uim.Runtime.create(std.testing.allocator, &g.machine, uim.App.of(&app), .{ .check_state = false });
    defer rt.destroy();
    const ev = try rt.start();
    try std.testing.expect(ev == .requested);
    try std.testing.expectEqualStrings("Op.LoadAppState", ev.requested.call.op_name);
}
