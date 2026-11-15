//! The view models: what each view renders, built from the model. They
//! point into the model, which stays as it is until the next message; what
//! is computed is allocated in the arena of the event.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const diffs = @import("diffs.zig");
const texts = @import("texts.zig");
const App = core.App;
const M = core.M;
const t = core.t;
const must = uim.must;

/// The view model of `view`: its own content, the requests in flight with
/// their progress as `activity`, and the notice. The form of a view comes
/// with the event, and what a request is doing with its `running`.
pub fn of(a: Allocator, comptime view: M.View, app: *const App, running: []const core.Running) M.ViewModelOf(view) {
    const Model = M.ViewModelOf(view);
    var model: Model = content(Model, a, app);
    if (running.len != 0) model.activity = activity(a, running);
    model.notice = app.notice.get();
    return model;
}

/// What a view model of the type `Model` shows of the model.
fn content(comptime Model: type, a: Allocator, app: *const App) Model {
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

fn changes(a: Allocator, app: *const App) t.ChangesModel {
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
    const diff: ?t.DiffView = if (selection.diff_shown) .{
        .path = selection.file.get(),
        .canExpand = selection.diff_can_expand,
        .layout = app.layout,
        .hideWhitespace = app.hide_whitespace,
        .lines = .{
            .total = diffs.rowCount(app.shownHunks()),
            .items = diffs.rows(a, app.shownHunks(), 0, diffs.window),
        },
    } else null;
    return .{
        .branch = s.branch,
        .branchLabel = texts.branchLabel(a, s.branch),
        .files = files,
        .diff = diffs.area(
            diff,
            if (selection.diff.get()) |loaded| loaded.content else .text,
            s.changes.len != 0,
        ),
        .commitButton = texts.commitButton(a, app.amending, included, s.branch),
        .lastCommit = if (app.can_undo_commit and s.commits.len != 0)
            texts.lastCommit(a, s.commits[0].summary)
        else
            null,
        .banner = if (s.operation) |operation| .{
            .operation = operation,
            .conflicts = @intCast(s.conflicts.len),
        } else null,
    };
}

fn history(app: *const App) t.HistoryModel {
    const h = &app.history;
    const loaded = app.loadedCommits();
    return .{
        .commits = .{
            .total = h.total,
            .loaded = @intCast(loaded.len),
            .items = loaded[0..@min(loaded.len, t.page_size)],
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

fn repositories(a: Allocator, app: *const App) []const t.RepositoryItem {
    const paths = app.repositoryList();
    const out = must(a.alloc(t.RepositoryItem, paths.len));
    for (out, paths) |*item, path| item.* = .{ .path = path, .name = app.repositoryName(path) };
    return out;
}

fn branches(a: Allocator, app: *const App) []const t.BranchItem {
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

/// The requests in flight, in the order they were made.
fn activity(a: Allocator, running: []const core.Running) []const t.InFlight {
    const out = must(a.alloc(t.InFlight, running.len));
    for (out, running) |*item, request| item.* = .{
        .id = request.id,
        .op = @tagName(request.op),
        .task = if (request.task) |task| @tagName(task) else null,
        .progress = if (request.progress) |data| switch (data) {
            inline else => |progress| if (@TypeOf(progress) == t.Progress) progress else null,
        } else null,
    };
    std.mem.sort(t.InFlight, out, {}, struct {
        fn earlier(_: void, x: t.InFlight, y: t.InFlight) bool {
            return x.id < y.id;
        }
    }.earlier);
    return out;
}
