//! The reducers: what the result of an operation changes in the model,
//! beside the status snapshot it carries, which `App.apply` takes. A call
//! that made no request has no result.

const std = @import("std");
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const App = core.App;
const M = core.M;
const t = core.t;
const OpCall = core.OpCall;
const must = uim.must;
const eql = core.eql;

/// Folds the outcome of `call` into the model. `offset` is how many commits
/// were loaded when its request was made.
pub fn reduce(app: *App, call: *const OpCall, result: ?M.Result, offset: u32) void {
    _ = offset;
    switch (call.op) {
        .@"Op.LoadAppState" => if (result) |r| loadAppState(app, r.@"Op.LoadAppState"),
        .@"Op.CompleteWelcome" => {
            app.welcome_completed = true;
            identityFrom(app, app.forms.WelcomeConfigureGit.get());
        },
        .@"Op.SaveAppSettings" => identityFrom(app, app.forms.AppSettingsDialog.get()),
        .@"Op.SignOut" => app.account.clear(),
        .@"Op.CreateRepository" => if (result) |r| repositoryAdded(app, r.@"Op.CreateRepository".repository),
        .@"Op.AddLocalRepository" => if (result) |r| repositoryAdded(app, r.@"Op.AddLocalRepository".repository),
        .@"Op.CloneRepository" => if (result) |r| repositoryAdded(app, r.@"Op.CloneRepository".repository),
        .@"Op.SwitchRepository" => if (result) |r| repositoryAdded(app, r.@"Op.SwitchRepository".repository),
        .@"Op.RemoveRepository" => repositoryRemoved(app, call.params.@"Op.RemoveRepository".repository),
        else => {},
    }
}

fn loadAppState(app: *App, loaded: t.AppState) void {
    app.welcome_completed = loaded.welcomeCompleted;
    app.repositories.set(app.gpa, loaded.repositories);
    app.aliases.set(app.gpa, loaded.aliases);
    app.account.setMaybe(app.gpa, loaded.account);
    app.identity.setMaybe(app.gpa, loaded.identity);
    if (loaded.settings) |settings| app.takeSettings(settings);
    app.setCurrent(loaded.current);
}

fn identityFrom(app: *App, form: ?t.IdentityForm) void {
    const values = (form orelse return).values;
    app.identity.set(app.gpa, .{ .name = values.name orelse "", .email = values.email orelse "" });
}

/// `path` is the current repository now, and one GitDesk knows.
fn repositoryAdded(app: *App, path: []const u8) void {
    const known = app.repositoryList();
    if (!forms.contains(known, path)) {
        const more = must(std.mem.concat(app.gpa, []const u8, &.{ known, &.{path} }));
        defer app.gpa.free(more);
        app.repositories.set(app.gpa, more);
    }
    app.setCurrent(path);
}

/// GitDesk forgot the repository `removed`, or the current one. If it was
/// the current one, the first of the others is.
fn repositoryRemoved(app: *App, removed: ?[]const u8) void {
    const path = removed orelse app.current.get() orelse return;
    var rest: std.ArrayList([]const u8) = .empty;
    defer rest.deinit(app.gpa);
    for (app.repositoryList()) |known| {
        if (!eql(known, path)) must(rest.append(app.gpa, known));
    }
    const was_current = if (app.current.get()) |current| eql(current, path) else false;
    // `path` may point into what is replaced next.
    if (was_current) app.setCurrent(if (rest.items.len != 0) rest.items[0] else null);
    app.repositories.set(app.gpa, rest.items);
}
