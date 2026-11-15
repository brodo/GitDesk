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
const Rt = core.Rt;
const must = uim.must;
const eql = core.eql;

/// Folds the outcome of a call of `op` into the model.
pub fn reduce(comptime op: M.Operation, app: *App, call: Rt.Call(op), result: ?M.ResultOf(op)) void {
    switch (op) {
        .@"Op.LoadHistory" => if (result) |page| historyLoaded(app, page),
        .@"Op.LoadCompare" => compare(app, call, result),
        .@"Op.SetRepositoryAlias" => if (app.forms.CreateAliasDialog.get()) |form| {
            const alias = std.mem.trim(u8, form.values.alias orelse "", " ");
            setAlias(app, call.params.repository, alias);
        },
        .@"Op.SaveDiffSettings" => {
            const saved = app.diffSettingsAfter(call.params);
            app.layout = saved.layout;
            app.hide_whitespace = saved.hideWhitespace;
        },
        .@"Op.LoadDiff" => if (result) |loaded| diffLoaded(app, call.action, loaded.diff),
        .@"Op.RefreshStatus" => if (result) |fresh| if (fresh.diff) |diff| diffRefreshed(app, diff),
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
        .@"Op.CreateBranch" => if (app.forms.CreateBranchDialog.get()) |form| {
            var scratch: std.heap.ArenaAllocator = .init(app.gpa);
            defer scratch.deinit();
            app.created_branch.set(app.gpa, forms.sanitizeRef(scratch.allocator(), form.values.name orelse ""));
        },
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
            identityFrom(app, app.forms.WelcomeConfigureGit.get());
        },
        .@"Op.SaveAppSettings" => identityFrom(app, app.forms.AppSettingsDialog.get()),
        .@"Op.CreateRepository",
        .@"Op.AddLocalRepository",
        .@"Op.CloneRepository",
        .@"Op.SwitchRepository",
        => if (result) |added| repositoryAdded(app, added.repository),
        .@"Op.RemoveRepository" => repositoryRemoved(app, call.params.repository),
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
    if (call.action == .@"compare.branch.select") {
        const compared = result orelse return;
        history.comparing = true;
        history.compare_branch.setMaybe(app.gpa, call.params.branch);
        history.ahead.set(app.gpa, compared.ahead);
        history.behind.set(app.gpa, compared.behind);
    } else if (call.action == .@"compare.clear") {
        history.comparing = false;
        history.compare_branch.clear();
        history.ahead.clear();
        history.behind.clear();
        // A comparison that is still loading must not open it again.
        history.compare_abandoned = true;
    } else if (call.action == .@"compare.tab.ahead") {
        history.tab = .ahead;
    } else if (call.action == .@"compare.tab.behind") {
        history.tab = .behind;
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

fn diffLoaded(app: *App, action: ?M.Action, diff: t.LoadedDiff) void {
    const selection = &app.selection;
    if (action == .@"commit.select") {
        selection.file.clear();
    } else if (diff.path) |path| {
        // The status that came with the diff says the file is no change any more.
        if (selection.file_of == .working and !app.isChanged(path)) return app.clearFileSelection();
        selection.file.set(app.gpa, path);
    }
    selection.diff_shown = true;
    selection.diff_can_expand = diff.canExpand;
    selection.diff.set(app.gpa, diff);
    // A diff that was expanded stays so until another is selected.
    if (action == .@"diff.expand") selection.expanded = true;
    if (action == .@"diff.expandWholeFile") selection.whole_file = true;
}

/// The diff that is shown was read again. It is dropped if another file
/// was selected since it was asked for.
fn diffRefreshed(app: *App, diff: t.LoadedDiff) void {
    const selection = &app.selection;
    if (!selection.diff_shown or selection.file_of != .working) return;
    const shown = selection.file.get() orelse return;
    if (!eql(shown, diff.path orelse return)) return;
    selection.diff_can_expand = diff.canExpand;
    selection.diff.set(app.gpa, diff);
}

/// Which files the next commit includes. Lines and hunks are not modelled.
fn partialSelection(app: *App, call: Rt.Call(.@"Op.UpdatePartialSelection")) void {
    const gpa = app.gpa;
    const excluded = app.excluded.get() orelse &.{};
    var next: std.ArrayList([]const u8) = .empty;
    defer next.deinit(gpa);
    if (call.action == .@"changes.includeAll.toggle") {
        if (excluded.len == 0) for (app.st().changes) |change| must(next.append(gpa, change.path));
    } else if (call.action == .@"changes.file.toggleInclude") {
        const path = call.params.path orelse return;
        for (excluded) |other| {
            if (!eql(other, path)) must(next.append(gpa, other));
        }
        if (next.items.len == excluded.len) must(next.append(gpa, path));
    } else return;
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
/// the current one, the first of the others is; its status comes with the
/// result.
fn repositoryRemoved(app: *App, removed: ?[]const u8) void {
    const path = removed orelse app.current.get() orelse return;
    var rest: std.ArrayList([]const u8) = .empty;
    defer rest.deinit(app.gpa);
    for (app.repositoryList()) |known| {
        if (!eql(known, path)) must(rest.append(app.gpa, known));
    }
    // What it returns, and `path`, may point into what is replaced next.
    app.setCurrent(app.currentWithout(path));
    app.repositories.set(app.gpa, rest.items);
}
