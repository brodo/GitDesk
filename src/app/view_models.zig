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
    return switch (Model) {
        t.ChangesModel => changes(a, app),
        t.HistoryModel => history(app),
        t.RepositoryListModel => .{ .repositories = repositories(a, app), .current = app.current.get() },
        t.BranchListModel => .{ .branches = branches(a, app) },
        t.ConflictsModel => .{ .operation = app.st().operation, .conflicts = app.st().conflicts },
        t.StashModel => .{ .branch = app.st().branch, .hasStash = app.st().stash },
        else => .{},
    };
}

fn changes(a: Allocator, app: *App) t.ChangesModel {
    const s = app.st();
    const selection = &app.selection;
    const selected: ?[]const u8 = if (selection.file_of == .working) selection.file.get() else null;
    const files = must(a.alloc(t.FileChange, s.changes.len));
    for (files, s.changes) |*file, change| file.* = .{
        .path = change.path,
        .kind = change.kind,
        .included = !app.isExcluded(change.path),
        .selected = if (selected) |path| core.eql(path, change.path) else false,
    };
    const included = app.includedCount();
    return .{
        .branch = s.branch,
        .files = files,
        .diff = if (selection.diff_shown) .{
            .path = selection.file.get(),
            .canExpand = selection.diff_can_expand,
            .layout = app.layout,
            .hideWhitespace = app.hide_whitespace,
        } else null,
        .commitButton = if (app.amending)
            "Amend last commit"
        else if (included == 0)
            must(a.print("Commit to {s}", .{s.branch}))
        else
            must(a.print("Commit {d} {s} to {s}", .{ included, if (included == 1) "file" else "files", s.branch })),
        .lastCommit = if (app.can_undo_commit and s.commits.len != 0) s.commits[0].summary else null,
        .banner = if (s.operation) |operation| .{
            .operation = operation,
            .conflicts = @intCast(s.conflicts.len),
        } else null,
    };
}

fn history(app: *App) t.HistoryModel {
    const h = &app.history;
    const loaded = app.loadedCommits();
    return .{
        .commits = .{
            .total = h.total,
            .loaded = @intCast(loaded.len),
            .items = loaded[0..@min(loaded.len, core.page_size)],
        },
        .compare = .{
            .comparing = h.comparing,
            .compareBranch = h.compare_branch.get(),
            .tab = h.tab,
            .ahead = h.ahead.get() orelse &.{},
            .behind = h.behind.get() orelse &.{},
        },
    };
}

fn repositories(a: Allocator, app: *App) []const t.RepositoryItem {
    const paths = app.repositoryList();
    const out = must(a.alloc(t.RepositoryItem, paths.len));
    for (out, paths) |*item, path| item.* = .{ .path = path, .name = app.repositoryName(path) };
    return out;
}

fn branches(a: Allocator, app: *App) []const t.BranchItem {
    const s = app.st();
    const out = must(a.alloc(t.BranchItem, s.branches.len));
    for (out, s.branches) |*item, name| item.* = .{
        .name = name,
        .current = core.eql(name, s.branch),
        .isDefault = core.eql(name, s.defaultBranch),
        .published = forms.contains(s.published, name),
    };
    return out;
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
