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
/// and what each is doing, with its `running`, which words the remote's button.
pub fn of(
    a: Allocator,
    comptime view: M.View,
    params: M.ViewParamsOf(view),
    app: *const App,
    running: []const core.Running,
) M.ViewModelOf(view) {
    const Model = M.ViewModelOf(view);
    var model: Model = switch (view) {
        .ChangedFileContextMenu => .{
            .ignoreExtension = if (params.extension()) |extension| texts.ignoreExtension(a, extension) else null,
        },
        .CommitContextMenu => .{ .deleteTag = texts.deleteTags(a, tagsOf(app, params.sha)) },
        else => switch (Model) {
            t.ConfirmModel => .{ .confirmation = dialogs.confirmation(a, view, params, app) },
            t.DeleteBranchModel => dialogs.deleteBranch(a, params, app),
            t.SwitchBranchModel => dialogs.switchBranch(a, params, app),
            t.FormDialogModel => dialogs.formDialog(a, view, params, app),
            t.BranchPickModel => dialogs.branchPick(a, view, params, app),
            else => content(Model, a, app, running),
        },
    };
    model.notice = if (app.notice.get()) |failure| .{ .text = failure.text } else null;
    return model;
}

/// What a view model of the type `Model` shows of the model.
fn content(comptime Model: type, a: Allocator, app: *const App, running: []const core.Running) Model {
    return switch (Model) {
        t.ChangesModel => changes(a, app, running),
        t.HistoryModel => history(a, app, running),
        t.RepositoryListModel => .{ .repositories = repositories(a, app), .current = app.current.get() },
        t.BranchListModel => .{ .branches = branches(a, app) },
        t.ConflictsModel => texts.conflictsDialog(a, app.st().operation, app.st().branch, app.st().conflicts),
        t.StashModel => stash(a, app, running),
        t.DiffSettingsModel => diffSettings(a, app),
        t.RemoteMenuModel => menu: {
            const fetch, const force_push = texts.remoteMenu(a, remoteName(app));
            break :menu .{ .fetch = fetch, .forcePush = force_push };
        },
        else => .{},
    };
}

/// The remote's button of the toolbar, which a main view's model carries
/// (docs/adr/0096-the-toolbar-is-worded-by-the-model-of-each-main-view.md).
fn remoteButton(a: Allocator, app: *const App, running: []const core.Running) t.RemoteButton {
    const s = app.st();
    const action = app.remoteAction();
    const busy = app.remoteCall(running);
    const title, const subtitle = texts.remoteButton(a, action, busy, remoteName(app));
    return .{
        .action = action,
        .busy = busy != null,
        .title = title,
        .subtitle = subtitle,
        .ahead = s.ahead,
        .behind = s.behind,
        .badge = texts.remoteBadge(a, s.ahead, s.behind),
        .help = texts.remoteHelp(a, action, s.ahead, s.behind, remoteName(app)),
        .hasMenu = s.remote,
    };
}

/// The remote the branch's fetch, pull and push use, by its name, if the status names it.
fn remoteName(app: *const App) ?[]const u8 {
    const s = app.st();
    return if (s.remote) s.remoteName else null;
}

/// The loaded commits from the `from`-th up to `to` as the history lists them: each says whether
/// it is selected, whether a reorder or a squash can write it again, and who wrote it when.
pub fn listed(a: Allocator, app: *const App, from: usize, to: usize) []const t.CommitInfo {
    const loaded = app.loadedCommits();
    const start = @min(from, loaded.len);
    const picked = app.selection.commits.get() orelse &.{};
    const rewritable = app.rewritableCount();
    const out = must(a.dupe(t.CommitInfo, loaded[start..@max(start, @min(to, loaded.len))]));
    for (out, start..) |*commit, i| {
        commit.selected = forms.contains(picked, commit.sha);
        commit.rewritable = i < rewritable;
        commit.byline = if (commit.author) |author| texts.byline(a, author) else null;
        commit.initials = if (commit.author) |author| texts.initials(a, author.name) else null;
    }
    return out;
}

/// The diff of a file of `kind` as the view of that kind shows it, or why there is none: `none`
/// while no such diff is shown. It can be expanded where its view offers `diff.expand`.
fn diffArea(a: Allocator, app: *const App, kind: core.FileOf, none: t.DiffArea) t.DiffArea {
    const loaded = app.shownDiffOf(kind) orelse return none;
    const hunks = loaded.hunks;
    const file: t.Path = .{ .path = app.selection.file.get().? };
    const shown: t.DiffView = .{
        .path = file.path,
        .folder = file.folder(),
        .name = file.name(),
        .canExpand = app.selection.diff_can_expand and kind != .stash,
        .layout = app.layout,
        .hideWhitespace = app.hide_whitespace,
        .lines = .{
            .total = diffs.rowCount(hunks),
            .items = diffs.rows(a, hunks, 0, diffs.window, app.marks(a, kind)),
        },
        .selectable = kind == .working and app.selectableDiff() != null,
    };
    return diffs.area(shown, loaded.content, true);
}

/// `changed` as files of the commits or of the stash, as `kind` says, the selected one marked so.
fn committedFiles(
    a: Allocator,
    app: *const App,
    kind: core.FileOf,
    changed: []const t.Change,
) []const t.CommittedFile {
    const selection = &app.selection;
    const selected: ?[]const u8 = if (selection.file_of == kind) selection.file.get() else null;
    const out = must(a.alloc(t.CommittedFile, changed.len));
    for (out, changed) |*file, change| {
        const named: t.Path = .{ .path = change.path };
        file.* = .{
            .path = change.path,
            .folder = named.folder(),
            .name = named.name(),
            .kind = change.kind,
            .selected = if (selected) |path| core.eql(path, change.path) else false,
        };
    }
    return out;
}

fn diffSettings(a: Allocator, app: *const App) t.DiffSettingsModel {
    const layouts = std.enums.values(t.Layout);
    const choices = must(a.alloc(t.LayoutChoice, layouts.len));
    for (choices, layouts) |*choice, layout| choice.* = .{ .layout = layout, .selected = layout == app.layout };
    return .{ .layouts = choices, .hideWhitespace = app.hide_whitespace };
}

fn changes(a: Allocator, app: *const App, running: []const core.Running) t.ChangesModel {
    const s = app.st();
    const selection = &app.selection;
    const selected: ?[]const u8 = if (selection.file_of == .working) selection.file.get() else null;
    const files = must(a.alloc(t.FileChange, s.changes.len));
    for (files, s.changes) |*file, change| {
        const named: t.Path = .{ .path = change.path };
        file.* = .{
            .path = change.path,
            .folder = named.folder(),
            .name = named.name(),
            .kind = change.kind,
            .included = !app.isExcluded(change.path),
            .inclusion = app.inclusionOf(change.path),
            .selected = if (selected) |path| core.eql(path, change.path) else false,
        };
    }
    const included = app.includedCount();
    const whole = included == s.changes.len and app.partialFiles().len == 0;
    return .{
        .branch = s.branch,
        .remote = remoteButton(a, app, running),
        .branchLabel = texts.branchLabel(a, s.branch),
        .files = files,
        .filesLabel = texts.changedFiles(a, s.changes.len),
        .includeAll = if (included == 0) .off else if (whole) .on else .mixed,
        .diff = diffArea(a, app, .working, if (s.changes.len != 0) .nothingSelected else .noChanges),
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

fn history(a: Allocator, app: *const App, running: []const core.Running) t.HistoryModel {
    const h = &app.history;
    const loaded = app.loadedCommits();
    const picked = app.selection.commits.get() orelse &.{};
    const files = if (picked.len != 0) app.selection.commit_files.get() else null;
    return .{
        .branch = app.st().branch,
        .remote = remoteButton(a, app, running),
        .commits = .{
            .total = h.total,
            .loaded = @intCast(loaded.len),
            .items = listed(a, app, 0, t.page_size),
        },
        .commitsLabel = texts.commitCount(a, h.total),
        .compare = .{
            .comparing = h.comparing,
            .compareBranch = h.compare_branch.get(),
            .tab = h.tab,
            .ahead = h.ahead.get() orelse &.{},
            .behind = h.behind.get() orelse &.{},
        },
        .commit = if (picked.len == 1) details(a, app, picked[0]) else null,
        .files = if (files) |changed| committedFiles(a, app, .commit, changed) else null,
        .filesLabel = if (files) |changed| texts.changedFiles(a, changed.len) else null,
        .diff = diffArea(a, app, .commit, if (picked.len != 0) .nothingSelected else .noCommitSelected),
    };
}

/// The details of the commit `sha`, if the history has loaded it.
fn details(a: Allocator, app: *const App, sha: []const u8) ?t.CommitDetails {
    for (app.loadedCommits()) |commit| {
        if (!core.eql(commit.sha, sha)) continue;
        return .{
            .sha = commit.sha,
            .shortSha = commit.sha[0..@min(commit.sha.len, 7)],
            .summary = commit.summary,
            .description = commit.description,
            .author = if (commit.author) |author| texts.authorName(a, author) else null,
            .authorName = if (commit.author) |author| author.name else null,
            .authorEmail = if (commit.author) |author| author.email else null,
            .initials = if (commit.author) |author| texts.initials(a, author.name) else null,
            .date = if (commit.author) |author| texts.date(a, author, true) else null,
            .tags = commit.tags,
        };
    }
    return null;
}

fn stash(a: Allocator, app: *const App, running: []const core.Running) t.StashModel {
    const s = app.st();
    return .{
        .branch = s.branch,
        .remote = remoteButton(a, app, running),
        .hasStash = s.stash,
        .files = committedFiles(a, app, .stash, s.stashFiles),
        .diff = diffArea(a, app, .stash, .nothingSelected),
    };
}

/// The tags of the commit `sha`, if the history has loaded it.
fn tagsOf(app: *const App, sha: []const u8) []const []const u8 {
    for (app.loadedCommits()) |commit| if (core.eql(commit.sha, sha)) return commit.tags;
    return &.{};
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
