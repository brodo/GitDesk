//! The view models: what each view renders, built from the model. They
//! point into the model, which stays as it is until the next message; what
//! is computed is allocated in the arena of the event.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const App = core.App;
const M = core.M;
const t = core.t;
const must = uim.must;

/// The view model of the view of `frame`: its own content, the requests in
/// flight as `activity`, the notice, and the form of a view that has one.
pub fn of(a: Allocator, app: *App, frame: core.Rt.Frame) M.ViewModel {
    switch (frame.view) {
        inline else => |view| {
            const Model = @FieldType(M.ViewModel, @tagName(view));
            var model: Model = content(Model, a, app);
            if (app.inflight.count() != 0) model.activity = activity(a, app);
            model.notice = app.notice.get();
            if (comptime core.formOf(view)) |form| model.form = @field(app.forms, @tagName(form)).get();
            return @unionInit(M.ViewModel, @tagName(view), model);
        },
    }
}

/// What a view model of the type `Model` shows of the model.
fn content(comptime Model: type, a: Allocator, app: *App) Model {
    _ = app;
    _ = a;
    return switch (Model) {
        else => .{},
    };
}

fn activity(a: Allocator, app: *App) []const t.InFlight {
    const out = must(a.alloc(t.InFlight, app.inflight.count()));
    for (out, app.inflight.keys(), app.inflight.values()) |*item, id, made| item.* = .{
        .id = id,
        .op = @tagName(made.op),
        .task = if (made.task) |task| @tagName(task) else null,
        .progress = made.progress.get(),
    };
    return out;
}
