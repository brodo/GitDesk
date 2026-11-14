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
    return switch (call.op) {
        // A remote operation acts on the branch that is current when it is made.
        inline .@"Op.Fetch", .@"Op.Pull", .@"Op.Push", .@"Op.ForcePush", .@"Op.PublishBranch" => |op| .{
            .request = @unionInit(M.Request, @tagName(op), .{ .branch = dupe(a, app.st().branch) }),
        },
        .@"Op.LoadDiff" => .{ .request = .{ .@"Op.LoadDiff" = loadDiff(a, app, call) } },
        .@"Op.Commit" => .{ .request = .{ .@"Op.Commit" = commit(a, app) } },
        else => empty(call.op),
    };
}

fn is(call: *const OpCall, action: M.Action) bool {
    return call.action == action;
}

fn dupe(a: Allocator, text: []const u8) []const u8 {
    return must(a.dupe(u8, text));
}

/// The diff to load. A file the user selects is selected at once, before
/// its diff arrives, so its row is highlighted without waiting.
fn loadDiff(a: Allocator, app: *App, call: *const OpCall) t.DiffRequest {
    const p = call.params.@"Op.LoadDiff";
    const selection = &app.selection;
    if (is(call, .@"commit.select")) {
        app.clearFileSelection();
        return .{ .kind = .commits, .shas = must(uim.typed.clone(a, p.shas)) };
    }
    if (is(call, .@"diff.expand") or is(call, .@"diff.expandWholeFile")) return .{
        .kind = .expand,
        .path = if (selection.file.get()) |path| dupe(a, path) else null,
        .hunk = p.hunk,
        .direction = p.direction,
        .wholeFile = is(call, .@"diff.expandWholeFile"),
    };
    const of: core.FileOf =
        if (is(call, .@"commitFile.select")) .commit else if (is(call, .@"stashFile.select")) .stash else .working;
    app.clearFileSelection();
    selection.file.setMaybe(app.gpa, p.path);
    selection.file_of = of;
    return .{
        .kind = switch (of) {
            .working => .working,
            .commit => .commit,
            .stash => .stash,
        },
        .path = if (p.path) |path| dupe(a, path) else null,
    };
}

fn commit(a: Allocator, app: *App) t.CommitRequest {
    const message = app.forms.CommitMessageForm.get().?.values;
    var paths: std.ArrayList([]const u8) = .empty;
    for (app.st().changes) |change| {
        if (!app.isExcluded(change.path)) must(paths.append(a, dupe(a, change.path)));
    }
    var options: std.ArrayList(t.CommitFlag) = .empty;
    if (app.bypass_hooks) must(options.append(a, .bypassHooks));
    if (app.signed_off_by) must(options.append(a, .signedOffBy));
    return .{
        .summary = dupe(a, message.summary orelse ""),
        .description = dupe(a, message.description orelse ""),
        .paths = paths.items,
        .allowEmpty = app.allow_empty_commit,
        .options = options.items,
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
