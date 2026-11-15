//! The reducers: what the result of an operation changes in the model,
//! beside the status snapshot it carries, which `App.apply` takes. A call
//! that made no request has no result. What the request said is read from
//! `call.request`, not worked out again from the model, which may have
//! changed while it was in flight.

const std = @import("std");
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const App = core.App;
const M = core.M;
const t = core.t;
const Rt = core.Rt;
const must = uim.must;
const eql = core.eql;

/// Folds the outcome of a call of `op` into the model.
pub fn reduce(comptime op: M.Operation, app: *App, call: Rt.Call(op), result: ?M.ResultOf(op)) void {
    switch (op) {
        .@"Op.LoadHistory" => if (result) |page| historyLoaded(app, page),
        .@"Op.LoadCompare" => compare(app, call, result),
        .@"Op.SetRepositoryAlias" => if (call.request) |set| setAlias(app, set.repository, set.alias),
        .@"Op.SaveDiffSettings" => if (call.request) |saved| {
            app.layout = saved.layout;
            app.hide_whitespace = saved.hideWhitespace;
        },
        .@"Op.LoadDiff" => if (result) |loaded| diffLoaded(app, call.id, call.request.?, loaded.diff),
        .@"Op.RefreshStatus" => if (result) |fresh| if (fresh.diff) |diff| {
            if (call.request.?.diff) |asked| diffRefreshed(app, call.id, asked, diff);
        },
        .@"Op.UpdatePartialSelection" => partialSelection(app, call),
        .@"Op.SetCommitOption" => switch (call.params.option) {
            .allowEmpty => app.allow_empty_commit = !app.allow_empty_commit,
            .bypassHooks => app.bypass_hooks = !app.bypass_hooks,
            .signedOffBy => app.signed_off_by = !app.signed_off_by,
        },
        // Amend mode starts with the message of the commit it amends.
        .@"Op.BeginAmend" => {
            app.amending = true;
            const commits = app.st().commits;
            app.editForm(.CommitMessageForm, .{ .summary = if (commits.len != 0) commits[0].summary else "" });
        },
        .@"Op.StopAmend" => {
            app.amending = false;
            app.setForm(.CommitMessageForm, forms.initial(.CommitMessageForm));
        },
        .@"Op.Commit", .@"Op.AmendCommit" => {
            app.can_undo_commit = op == .@"Op.Commit";
            app.amending = false;
            app.excluded.clear();
            app.clearFileSelection();
            app.setForm(.CommitMessageForm, forms.initial(.CommitMessageForm));
        },
        // The checkout that follows reads the branch that was created.
        .@"Op.CreateBranch" => if (call.request) |created| app.created_branch.set(app.gpa, created.name),
        .@"Op.CheckoutBranch", .@"Op.StashAndCheckout" => app.created_branch.clear(),
        .@"Op.SetMergeStrategy" => app.merge_strategy = call.params.strategy,
        // A pushed commit can't be undone.
        .@"Op.Push", .@"Op.ForcePush" => app.can_undo_commit = false,
        // The message of the commit that was undone goes back into the form.
        .@"Op.UndoCommit" => {
            app.can_undo_commit = false;
            if (result) |undone| app.editForm(.CommitMessageForm, .{ .summary = undone.message });
        },
        .@"Op.LoadAppState" => if (result) |loaded| loadAppState(app, loaded),
        .@"Op.CompleteWelcome" => {
            app.welcome_completed = true;
            if (call.request) |identity| app.identity.set(app.gpa, identity);
        },
        .@"Op.SaveAppSettings" => if (call.request) |identity| app.identity.set(app.gpa, identity),
        .@"Op.CreateRepository",
        .@"Op.AddLocalRepository",
        .@"Op.CloneRepository",
        .@"Op.SwitchRepository",
        => if (result) |added| repositoryAdded(app, added.repository),
        .@"Op.RemoveRepository" => if (call.request) |removed| repositoryRemoved(app, removed),
        else => {},
    }
}

/// Adds a page to the commits loaded so far.
fn historyLoaded(app: *App, page: t.HistoryResult) void {
    // The status that came with the page says the history changed: the page continues one that is gone.
    if (app.history.page_abandoned) return;
    const loaded = app.loadedCommits();
    var more: std.ArrayList(t.CommitInfo) = .empty;
    defer more.deinit(app.gpa);
    must(more.appendSlice(app.gpa, loaded));
    for (page.commits) |commit| {
        const known = for (loaded) |old| {
            if (eql(old.sha, commit.sha)) break true;
        } else false;
        if (!known) must(more.append(app.gpa, commit));
    }
    app.history.commits.set(app.gpa, more.items);
    app.history.total = page.total;
}

fn compare(app: *App, call: Rt.Call(.@"Op.LoadCompare"), result: ?t.CompareResult) void {
    const history = &app.history;
    switch (call.action) {
        .@"compare.branch.select" => {
            const compared = result orelse return;
            history.comparing = true;
            history.compare_branch.setMaybe(app.gpa, call.request.?.branch);
            history.ahead.set(app.gpa, compared.ahead);
            history.behind.set(app.gpa, compared.behind);
        },
        .@"compare.clear" => {
            history.comparing = false;
            history.compare_branch.clear();
            history.ahead.clear();
            history.behind.clear();
            // A comparison that is still loading must not open it again.
            history.compare_abandoned = true;
        },
        .@"compare.tab.ahead" => history.tab = .ahead,
        .@"compare.tab.behind" => history.tab = .behind,
    }
}

/// `repository` is shown as `alias` from now on.
fn setAlias(app: *App, repository: []const u8, alias: []const u8) void {
    var next: std.ArrayList(t.RepositoryAlias) = .empty;
    defer next.deinit(app.gpa);
    for (app.aliases.get() orelse &.{}) |held| {
        if (!eql(held.repository, repository)) must(next.append(app.gpa, held));
    }
    must(next.append(app.gpa, .{ .repository = repository, .alias = alias }));
    app.aliases.set(app.gpa, next.items);
}

/// The diff the request `id` asked for arrived. Only the latest request of
/// Op.LoadDiff is in flight, so it is the one to show.
fn diffLoaded(app: *App, id: u64, asked: t.DiffRequest, diff: t.LoadedDiff) void {
    const selection = &app.selection;
    if (asked.kind == .commits) {
        selection.file.clear();
    } else if (asked.path) |path| {
        // The status that came with the diff says the file is no change any more.
        if (selection.file_of == .working and !app.isChanged(path)) return app.clearFileSelection();
        selection.file.set(app.gpa, path);
    }
    selection.diff_shown = true;
    selection.diff_can_expand = diff.canExpand;
    selection.diff.set(app.gpa, diff);
    selection.diff_id = id;
    // A diff that was expanded stays so until another is selected.
    if (asked.kind == .expand) {
        if (asked.wholeFile orelse false) selection.whole_file = true else selection.expanded = true;
    }
}

/// The diff that is shown was read again by the request `id`. It replaces
/// the one shown only if it was asked for as that one is shown: of the same
/// file, expanded as far, and by a request newer than the one that read it.
fn diffRefreshed(app: *App, id: u64, asked: t.DiffRequest, diff: t.LoadedDiff) void {
    const selection = &app.selection;
    if (!selection.diff_shown or selection.file_of != .working) return;
    if (id < selection.diff_id) return;
    const shown = selection.file.get() orelse return;
    if (!eql(shown, asked.path orelse return)) return;
    const whole = asked.wholeFile orelse false;
    const expanded = asked.kind == .expand;
    if (expanded != (selection.expanded or selection.whole_file) or whole != selection.whole_file) return;
    selection.diff_can_expand = diff.canExpand;
    selection.diff.set(app.gpa, diff);
    selection.diff_id = id;
}

/// Which files the next commit includes. Lines and hunks are not modelled.
fn partialSelection(app: *App, call: Rt.Call(.@"Op.UpdatePartialSelection")) void {
    const gpa = app.gpa;
    const excluded = app.excluded.get() orelse &.{};
    var next: std.ArrayList([]const u8) = .empty;
    defer next.deinit(gpa);
    switch (call.action) {
        .@"changes.includeAll.toggle" => {
            if (excluded.len == 0) for (app.st().changes) |change| must(next.append(gpa, change.path));
        },
        .@"changes.file.toggleInclude" => {
            const path = call.params.path orelse return;
            for (excluded) |other| {
                if (!eql(other, path)) must(next.append(gpa, other));
            }
            if (next.items.len == excluded.len) must(next.append(gpa, path));
        },
        // Lines and hunks are not modelled.
        .@"diff.line.toggleInclude", .@"diff.hunk.toggleInclude" => return,
    }
    app.excluded.set(gpa, next.items);
}

fn loadAppState(app: *App, loaded: t.AppState) void {
    app.welcome_completed = loaded.welcomeCompleted;
    app.repositories.set(app.gpa, loaded.repositories);
    app.aliases.set(app.gpa, loaded.aliases);
    app.identity.setMaybe(app.gpa, loaded.identity);
    if (loaded.settings) |settings| app.takeSettings(settings);
    app.setCurrent(loaded.current);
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

/// GitDesk forgot a repository, and the one the request named is current;
/// its status comes with the result.
fn repositoryRemoved(app: *App, removed: t.RemoveRepositoryRequest) void {
    var rest: std.ArrayList([]const u8) = .empty;
    defer rest.deinit(app.gpa);
    for (app.repositoryList()) |known| {
        if (!eql(known, removed.repository)) must(rest.append(app.gpa, known));
    }
    app.setCurrent(removed.current);
    app.repositories.set(app.gpa, rest.items);
}
