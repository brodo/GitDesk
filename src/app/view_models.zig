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
const dialogs = @import("dialogs.zig");
const App = core.App;
const M = core.M;
const t = core.t;
const must = uim.must;

/// The view model of `view`: its own content and the notice. The form of a
/// view comes with the event, and the calls in flight, with their progress
/// and what each is doing, with its `running`.
pub fn of(a: Allocator, comptime view: M.View, params: M.ViewParamsOf(view), app: *const App) M.ViewModelOf(view) {
    const Model = M.ViewModelOf(view);
    var model: Model = switch (view) {
        .ChangedFileContextMenu => .{
            .ignoreExtension = if (params.extension()) |extension| texts.ignoreExtension(a, extension) else null,
        },
        else => switch (Model) {
            t.ConfirmModel => .{ .confirmation = dialogs.confirmation(a, view, params, app) },
            t.DeleteBranchModel => dialogs.deleteBranch(a, params, app),
            t.SwitchBranchModel => dialogs.switchBranch(a, params, app),
            t.FormDialogModel => dialogs.formDialog(a, view, params, app),
            t.BranchPickModel => dialogs.branchPick(a, view, params, app),
            else => content(Model, a, app),
        },
    };
    model.notice = if (app.notice.get()) |failure| .{ .text = failure.text } else null;
    return model;
}

/// What a view model of the type `Model` shows of the model.
fn content(comptime Model: type, a: Allocator, app: *const App) Model {
    return switch (Model) {
        t.ChangesModel => changes(a, app),
        t.HistoryModel => history(app),
        t.RepositoryListModel => .{ .repositories = repositories(a, app), .current = app.current.get() },
        t.BranchListModel => .{ .branches = branches(a, app) },
        t.ConflictsModel => texts.conflictsDialog(a, app.st().operation, app.st().branch, app.st().conflicts),
        t.StashModel => .{ .branch = app.st().branch, .hasStash = app.st().stash },
        t.DiffSettingsModel => diffSettings(a, app),
        else => .{},
    };
}

fn diffSettings(a: Allocator, app: *const App) t.DiffSettingsModel {
    const layouts = std.enums.values(t.Layout);
    const choices = must(a.alloc(t.LayoutChoice, layouts.len));
    for (choices, layouts) |*choice, layout| choice.* = .{ .layout = layout, .selected = layout == app.layout };
    return .{ .layouts = choices, .hideWhitespace = app.hide_whitespace };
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
        .includeAll = if (included == 0) .off else if (included == s.changes.len) .on else .mixed,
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
            .text = texts.banner(a, operation, @intCast(s.conflicts.len)),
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
