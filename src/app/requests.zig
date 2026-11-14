//! The request builders: what `prepare` makes of an operation that needs
//! IO. A request is the case of its operation in `M.Request`, allocated in
//! the arena of the request, since the model may change while it is in
//! flight.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const App = core.App;
const M = core.M;
const t = core.t;
const OpCall = core.OpCall;
const must = uim.must;

pub const Built = union(enum) {
    request: M.Request,
    fail: core.OpError,
};

/// The request of `call`, which is not one the app core does itself.
pub fn build(a: Allocator, app: *App, call: *const OpCall) Built {
    _ = app;
    _ = a;
    return switch (call.op) {
        else => empty(call.op),
    };
}

/// The request of an operation whose request has no type.
fn empty(op: M.Operation) Built {
    switch (op) {
        inline else => |o| {
            if (@FieldType(M.Request, @tagName(o)) != void)
                return .{ .fail = .{ .name = .Internal, .cause = "no builder for the request of " ++ @tagName(o) } };
            return .{ .request = @unionInit(M.Request, @tagName(o), {}) };
        },
    }
}
