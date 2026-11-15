//! GitDesk's app core: the pure, project-specific part of the core
//! (docs/architecture.md, section 1). It owns the model of repositories and
//! implements the hooks the runtime of the UI machine library calls
//! (`uim.Runtime(M).App.of(&app)`):
//!
//! - `state` projects the model to the live state the machine's conditions read
//! - `prepare` turns an operation into one effect request, or into none
//! - `subject` names the repository a request acts on
//! - `apply`, `applyError` and `onExternal` fold results, errors and changes
//!   from outside into the model
//! - `viewModel` and `slice` say what each view renders
//! - `edit`, `onOpen` and `onClose` keep the forms
//!
//! Each hook is called for one operation, view, form or list, known at
//! compile time, with the types of that one. The requests in flight are the
//! runtime's: `state` and `viewModel` are handed them.
//!
//! No IO happens here. Git facts arrive as data: a `Status` snapshot with
//! every result of a git executor (types.zig). A repository is identified by
//! the path of its working tree.
//!
//! The model owns its values: a hook copies what it keeps (`Held`), and a
//! view model points into the model, which stays as it is until the next
//! message.

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
pub const check = @import("app/check.zig");
pub const forms = @import("app/forms.zig");
pub const diffs = @import("app/diffs.zig");
pub const Held = @import("app/held.zig").Held;
const requests = @import("app/requests.zig");
const reducers = @import("app/reducers.zig");
const view_models = @import("app/view_models.zig");
const must = uim.must;

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Rt = uim.Runtime(M);
pub const OpError = Rt.OpError;
/// A request in flight, as the runtime hands it to `state` and `viewModel`.
pub const Running = Rt.Running;

/// Commits per page of the history.
pub const page_size = 50;

/// What the model holds of a repository before its first status arrives.
pub const empty_status: t.Status = .{
    .version = 0,
    .branch = "main",
    .defaultBranch = "main",
    .branches = &.{"main"},
    .published = &.{},
    .remote = false,
    .ahead = 0,
    .behind = 0,
    .unpushedTags = 0,
    .changes = &.{},
    .stash = false,
    .conflicts = &.{},
    .commits = &.{},
    .totalCommits = 0,
};

/// What the selected file is a file of.
pub const FileOf = enum { working, commit, stash };

pub const Selection = struct {
    file: Held([]const u8) = .{},
    file_of: FileOf = .working,
    diff_shown: bool = false,
    diff_can_expand: bool = false,
    /// The diff that is shown, with its hunks.
    diff: Held(t.LoadedDiff) = .{},
    /// The diff that is shown was expanded: hunk by hunk, or to the whole file.
    expanded: bool = false,
    whole_file: bool = false,
    /// The sha of the commit the open CommitContextMenu is for.
    commit: Held([]const u8) = .{},
    /// The commits selected in the history: the diff of a file of theirs is asked for with them.
    commits: Held([]const []const u8) = .{},
};

pub const HistoryModel = struct {
    /// The commits loaded so far, newest first.
    commits: Held([]const t.CommitInfo) = .{},
    total: u32 = 0,
    /// The page that is loading continues a history that is gone. Only the
    /// latest request of a concurrent operation is in flight, so one flag
    /// says it of the one there is; the next request clears it.
    page_abandoned: bool = false,
    comparing: bool = false,
    /// The comparison that is loading was cleared since.
    compare_abandoned: bool = false,
    compare_branch: Held([]const u8) = .{},
    tab: t.CompareTab = .behind,
    ahead: Held([]const []const u8) = .{},
    behind: Held([]const []const u8) = .{},
};

pub const App = struct {
    gpa: Allocator,

    welcome_completed: bool = false,
    /// The paths of the repositories GitDesk knows.
    repositories: Held([]const []const u8) = .{},
    aliases: Held([]const t.RepositoryAlias) = .{},
    /// The path of the current repository.
    current: Held([]const u8) = .{},
    identity: Held(t.Identity) = .{},
    settings: t.StateSettings = .{
        .prompts = .{
            .removingRepositories = true,
            .discardingChanges = true,
            .discardingChangesPermanently = true,
            .discardingStash = true,
            .checkingOutCommit = true,
            .forcePushing = true,
            .undoCommit = true,
            .removingWorktrees = true,
            .committingHiddenChanges = true,
        },
        .branchSwitchBehavior = .ask,
    },

    /// The newest status snapshot of the current repository.
    status: Held(t.Status) = .{},
    /// The changed paths left out of the next commit.
    excluded: Held([]const []const u8) = .{},
    amending: bool = false,
    allow_empty_commit: bool = false,
    bypass_hooks: bool = false,
    signed_off_by: bool = false,
    can_undo_commit: bool = false,
    merge_strategy: t.MergeStrategy = .merge,
    selection: Selection = .{},
    history: HistoryModel = .{},
    /// Set by Op.CreateBranch for the checkout that follows it.
    created_branch: Held([]const u8) = .{},
    /// The branch of the open BranchContextMenu: branch actions act on it.
    menu_branch: Held([]const u8) = .{},
    layout: t.Layout = .unified,
    hide_whitespace: bool = false,

    /// The last failure of a task or a concurrent operation, shown as a banner.
    notice: Held(t.Notice) = .{},
    forms: forms.Forms = .{},

    pub fn create(gpa: Allocator) *App {
        const app = must(gpa.create(App));
        app.* = .{ .gpa = gpa };
        app.setForm(.CommitMessageForm, forms.initial(.CommitMessageForm));
        return app;
    }

    pub fn destroy(app: *App) void {
        app.repositories.clear();
        app.aliases.clear();
        app.current.clear();
        app.identity.clear();
        app.status.clear();
        app.excluded.clear();
        app.selection.file.clear();
        app.selection.diff.clear();
        app.selection.commit.clear();
        app.selection.commits.clear();
        app.history.commits.clear();
        app.history.compare_branch.clear();
        app.history.ahead.clear();
        app.history.behind.clear();
        app.created_branch.clear();
        app.menu_branch.clear();
        app.notice.clear();
        app.forms.deinit();
        const gpa = app.gpa;
        gpa.destroy(app);
    }

    // ---- reading the model ----

    /// The status of the current repository, or an empty one.
    pub fn st(app: *const App) t.Status {
        return app.status.get() orelse empty_status;
    }

    pub fn repositoryList(app: *const App) []const []const u8 {
        return app.repositories.get() orelse &.{};
    }

    pub fn loadedCommits(app: *const App) []const t.CommitInfo {
        return app.history.commits.get() orelse &.{};
    }

    /// The hunks of the diff that is shown.
    pub fn shownHunks(app: *const App) []const t.DiffHunk {
        return if (app.selection.diff.get()) |diff| diff.hunks else &.{};
    }

    pub fn isExcluded(app: *const App, path: []const u8) bool {
        return forms.contains(app.excluded.get() orelse &.{}, path);
    }

    /// Whether the working tree has a change of the file at `path`.
    pub fn isChanged(app: *const App, path: []const u8) bool {
        for (app.st().changes) |change| if (eql(change.path, path)) return true;
        return false;
    }

    /// How many changed files the next commit includes.
    pub fn includedCount(app: *const App) usize {
        var n: usize = 0;
        for (app.st().changes) |change| n += @intFromBool(!app.isExcluded(change.path));
        return n;
    }

    /// The commit the open CommitContextMenu is for, if it is loaded.
    pub fn selectedCommit(app: *const App) ?t.CommitInfo {
        const sha = app.selection.commit.get() orelse return null;
        for (app.loadedCommits()) |commit| if (eql(commit.sha, sha)) return commit;
        return null;
    }

    /// The repository that is current once `removed` is forgotten: the current
    /// one, or the first of the others if that is the one removed.
    pub fn currentWithout(app: *const App, removed: []const u8) ?[]const u8 {
        if (app.current.get()) |current| if (!eql(current, removed)) return current;
        for (app.repositoryList()) |known| if (!eql(known, removed)) return known;
        return null;
    }

    /// How a diff is shown once the call of Op.SaveDiffSettings with `params`
    /// is done: the layout it names, or hidden white space the other way round.
    pub fn diffSettingsAfter(app: *const App, params: t.SaveDiffSettingsParams) t.DiffSettings {
        return .{
            .layout = params.layout orelse app.layout,
            .hideWhitespace = if (params.layout == null) !app.hide_whitespace else app.hide_whitespace,
        };
    }

    /// What a repository is called in the UI: its alias, or the last part of its path.
    pub fn repositoryName(app: *const App, path: []const u8) []const u8 {
        for (app.aliases.get() orelse &.{}) |alias| if (eql(alias.repository, path)) return alias.alias;
        return forms.lastPart(path);
    }

    pub fn remoteStatus(app: *const App, running: []const Running) t.RemoteStatus {
        for (running) |request| if (isRemoteOp(request.op)) return .busy;
        const s = app.st();
        if (!s.remote) return .noRemote;
        if (!forms.contains(s.published, s.branch)) return .unpublishedBranch;
        const ahead = s.ahead > 0 or s.unpushedTags > 0;
        if (ahead and s.behind > 0) return .diverged;
        return if (ahead) .ahead else if (s.behind > 0) .behind else .upToDate;
    }

    fn facts(app: *const App) forms.Facts {
        const s = app.st();
        return .{
            .branch = s.branch,
            .branches = s.branches,
            .repositories = app.repositoryList(),
            .commits = app.loadedCommits(),
        };
    }

    // ---- hooks: the live state ----

    pub fn state(app: *App, a: Allocator, running: []const Running) t.State {
        const s = app.st();
        const commit = app.selectedCommit();
        const acts_on = app.menu_branch.get() orelse s.branch;
        return .{
            .app = .{
                .welcomeCompleted = app.welcome_completed,
                .hasRepositories = app.repositoryList().len != 0,
            },
            .repo = .{
                .remoteStatus = app.remoteStatus(running),
                .hasChanges = s.changes.len != 0,
                .hasIncludedChanges = app.includedCount() != 0,
                .allowEmptyCommit = app.allow_empty_commit,
                .amending = app.amending,
                .canUndoCommit = app.can_undo_commit,
                .hasStash = s.stash,
                .branchIsDefault = eql(s.branch, s.defaultBranch),
                .actsOnDefaultBranch = eql(acts_on, s.defaultBranch),
                .branchPublished = forms.contains(s.published, s.branch),
                .hasRemote = s.remote,
                .operation = s.operation,
                .conflictedFiles = @intCast(s.conflicts.len),
            },
            .selection = .{
                .file = app.selection.file.get(),
                .diffShown = app.selection.diff_shown,
                .diffCanExpand = app.selection.diff_can_expand,
                .commitIsHead = if (commit) |c| s.commits.len != 0 and eql(c.sha, s.commits[0].sha) else false,
                .commitPushed = if (commit) |c| c.pushed else false,
                .commitHasTag = if (commit) |c| c.tags.len != 0 else false,
            },
            .history = .{
                .comparing = app.history.comparing,
                .hasMore = app.loadedCommits().len < app.history.total,
            },
            .settings = app.settings,
            .forms = forms.published(a, &app.forms),
        };
    }

    // ---- hooks: forms ----

    /// Field edits from the shell. Reducers use `editForm` too.
    pub fn edit(app: *App, comptime form: M.Form, fields: M.FieldsOf(form)) void {
        app.editForm(form, fields);
    }

    /// Changes the fields of `form` that `changed` holds and checks the form again.
    pub fn editForm(app: *App, comptime form: M.Form, changed: forms.Values(form)) void {
        const open = @field(app.forms, @tagName(form)).get() orelse return;
        var values = open.values;
        uim.typed.merge(&values, changed);
        app.setForm(form, values);
    }

    /// Holds `form` with `values`, checked against the model as it is now.
    pub fn setForm(app: *App, comptime form: M.Form, values: forms.Values(form)) void {
        var scratch: ArenaAllocator = .init(app.gpa);
        defer scratch.deinit();
        const checked = forms.validate(scratch.allocator(), form, app.facts(), values);
        @field(app.forms, @tagName(form)).set(app.gpa, checked);
    }

    /// Checks every open form again: the facts its rules read have changed.
    fn revalidateForms(app: *App) void {
        inline for (@typeInfo(forms.Forms).@"struct".field_names) |name| {
            if (@field(app.forms, name).get()) |open| app.setForm(@field(M.Form, name), open.values);
        }
    }

    /// Checks the form the call of `op` submits again, because the model may
    /// have changed since the last edit. The error to fail with, if it is not
    /// valid.
    fn recheck(app: *App, a: Allocator, comptime op: M.Operation, submitted: ?M.Form) ?OpError {
        const form = submitted orelse switch (op) {
            // A commit confirmed in a dialog is still made from the commit message.
            .@"Op.Commit", .@"Op.AmendCommit" => .CommitMessageForm,
            else => return null,
        };
        switch (form) {
            inline else => |f| {
                const held = &@field(app.forms, @tagName(f));
                const open = held.get() orelse return null;
                app.setForm(f, open.values);
                const checked = held.get().?;
                if (checked.valid) return null;
                return .{ .name = .@"Form.Invalid", .cause = forms.errorText(a, checked.errors) };
            },
        }
    }

    pub fn onOpen(app: *App, comptime view: M.View, params: M.ViewParamsOf(view)) void {
        if (comptime formOf(view)) |form| if (form != .CommitMessageForm) {
            var values = forms.initial(form);
            app.prefill(view, &values);
            // What the view was opened with fills the fields of the same name.
            if (@TypeOf(params) != void) inline for (@typeInfo(@TypeOf(values)).@"struct".field_names) |field| {
                if (comptime @hasField(@TypeOf(params), field) and
                    @FieldType(@TypeOf(params), field) == @FieldType(@TypeOf(values), field))
                {
                    if (@field(params, field)) |value| @field(values, field) = value;
                }
            };
            app.setForm(form, values);
        };
        switch (view) {
            .CommitContextMenu => app.selection.commit.set(app.gpa, params.sha),
            .BranchContextMenu => app.menu_branch.set(app.gpa, params.branch),
            .MergeDialog => if (params.strategy) |strategy| switch (strategy) {
                .merge => app.editForm(.MergeDialog, .{ .strategy = .merge }),
                .squash => app.editForm(.MergeDialog, .{ .strategy = .squash }),
                .rebase => {},
            },
            else => {},
        }
    }

    /// What the model knows that a form starts with.
    fn prefill(app: *App, comptime view: M.View, values: anytype) void {
        switch (view) {
            // From git's config, loaded at start.
            .WelcomeConfigureGit, .AppSettingsDialog => if (app.identity.get()) |identity| {
                values.name = identity.name;
                values.email = identity.email;
            },
            else => {},
        }
    }

    pub fn onClose(app: *App, comptime view: M.View, _: M.ViewParamsOf(view)) void {
        if (comptime formOf(view)) |form| {
            if (form != .CommitMessageForm) @field(app.forms, @tagName(form)).clear();
        }
        switch (view) {
            .BranchContextMenu => app.menu_branch.clear(),
            // The checkout it asked about is over, or was cancelled.
            .SwitchBranchDialog => app.created_branch.clear(),
            else => {},
        }
    }

    // ---- hooks: operations become requests ----

    pub fn prepare(app: *App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) Rt.Prepared(op) {
        if (check.problem(call.payload) orelse check.problem(call.params)) |why|
            return .{ .fail = .{ .name = .@"Input.Invalid", .cause = why } };
        if (app.recheck(a, op, call.form)) |invalid| return .{ .fail = invalid };
        if (isLocal(op, call.action)) return .none;
        const prepared = requests.build(a, op, app, call);
        // What is loading from now on was asked for as the model is now.
        if (prepared == .request) switch (op) {
            .@"Op.LoadHistory" => app.history.page_abandoned = false,
            .@"Op.LoadCompare" => app.history.compare_abandoned = false,
            else => {},
        };
        return prepared;
    }

    /// Every request names the repository that was current when it was made, if any.
    pub fn subject(app: *App, a: Allocator, comptime op: M.Operation, _: Rt.Call(op)) t.Subject {
        return .{ .repository = if (app.current.get()) |path| must(a.dupe(u8, path)) else null };
    }

    // ---- hooks: reducers ----

    /// True if the outcome of a request of `op` says nothing about what is
    /// shown now: it was made for a repository that is no longer the current
    /// one, or what it was for has since been given up. The operations that
    /// change the current repository are exempt from the first. `made_for`
    /// is the subject of the request, null for a call that made none.
    fn dropped(app: *App, comptime op: M.Operation, made_for: ?t.Subject) bool {
        const about = made_for orelse return false;
        switch (op) {
            .@"Op.LoadHistory" => if (app.history.page_abandoned) return true,
            .@"Op.LoadCompare" => if (app.history.compare_abandoned) return true,
            else => {},
        }
        if (comptime isRepositoryOp(op)) return false;
        const current = app.current.get();
        const same = if (current) |c| (if (about.repository) |f| eql(c, f) else false) else about.repository == null;
        return !same;
    }

    pub fn apply(app: *App, comptime op: M.Operation, call: Rt.Call(op), result: ?M.ResultOf(op)) void {
        if (app.dropped(op, call.subject)) return;
        // It worked this time.
        if (app.notice.get()) |notice| if (eql(notice.op, @tagName(op))) app.notice.clear();
        if (result) |r| if (check.problem(r)) |why| return app.setNotice(op, call.task, "Result.Invalid", why);
        // The status of such a result belongs to the repository it makes current.
        if (comptime isRepositoryOp(op)) reducers.reduce(op, app, call, result);
        if (result) |r| if (statusOf(r)) |status| app.takeStatus(status);
        if (comptime !isRepositoryOp(op)) reducers.reduce(op, app, call, result);
    }

    pub fn applyError(app: *App, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
        if (app.dropped(op, call.subject)) return;
        const from_dialog = std.mem.findScalar(M.View, call.stack, .SwitchBranchDialog) != null;
        if (comptime isCheckout(op)) if (!from_dialog) app.created_branch.clear();
        // No dialog shows the failure of a concurrent request.
        if (call.mode == .concurrent and err.name != .Cancelled and err.name != .Superseded)
            app.setNotice(op, call.task, @tagName(err.name), err.cause);
        if (err.data) |data| switch (data) {
            inline else => |d| if (check.problem(d) == null) app.takeStatus(d.status),
        };
    }

    fn setNotice(app: *App, op: M.Operation, task: ?M.Task, name: []const u8, cause: []const u8) void {
        app.notice.set(app.gpa, .{
            .op = @tagName(op),
            .task = if (task) |of| @tagName(of) else null,
            .@"error" = name,
            .cause = cause,
        });
    }

    pub fn onExternal(app: *App, comptime kind: M.NotificationKind, data: M.NotificationOf(kind)) void {
        switch (kind) {
            .status => if (check.problem(data) == null) app.takeStatus(data),
            .settings => app.takeSettings(data),
        }
    }

    /// What `settings` holds replaces the setting; what it leaves out stays.
    pub fn takeSettings(app: *App, settings: t.Settings) void {
        if (settings.branchSwitchBehavior) |behavior| app.settings.branchSwitchBehavior = behavior;
        const prompts = settings.prompts orelse return;
        inline for (@typeInfo(t.Prompts).@"struct".field_names) |name| {
            if (@field(prompts, name)) |on| @field(app.settings.prompts, name) = on;
        }
    }

    /// Folds a status snapshot into the model. A snapshot of a repository
    /// that is not the current one is ignored (a file watcher that reports
    /// late), and so is one older than the snapshot held (a slow request
    /// that finished after a newer one).
    pub fn takeStatus(app: *App, status: t.Status) void {
        const current = app.current.get() orelse return;
        if (!eql(status.repository orelse return, current)) return;
        if (app.status.get()) |held| if (status.version < held.version) return;
        app.status.set(app.gpa, status);
        const s = app.status.get().?;

        // The pages loaded so far are kept while the first page is unchanged.
        const loaded = app.loadedCommits();
        const same_history = loaded.len >= s.commits.len and for (s.commits, loaded[0..s.commits.len]) |new, old| {
            if (!eql(new.sha, old.sha)) break false;
        } else true;
        if (same_history) {
            const merged = must(std.mem.concat(app.gpa, t.CommitInfo, &.{ s.commits, loaded[s.commits.len..] }));
            defer app.gpa.free(merged);
            app.history.commits.set(app.gpa, merged);
        } else {
            app.history.commits.set(app.gpa, s.commits);
            // A page that is still loading continues a history that is gone.
            app.history.page_abandoned = true;
        }
        app.history.total = s.totalCommits;

        // A file that is no longer changed is neither excluded nor selected.
        var still: std.ArrayList([]const u8) = .empty;
        defer still.deinit(app.gpa);
        for (app.excluded.get() orelse &.{}) |path| {
            if (app.isChanged(path)) must(still.append(app.gpa, path));
        }
        app.excluded.set(app.gpa, still.items);
        if (app.selection.file_of == .working) if (app.selection.file.get()) |path| {
            if (!app.isChanged(path)) app.clearFileSelection();
        };
        app.revalidateForms();
    }

    pub fn clearFileSelection(app: *App) void {
        app.selection.file.clear();
        app.selection.file_of = .working;
        app.selection.diff_shown = false;
        app.selection.diff_can_expand = false;
        app.selection.diff.clear();
        app.selection.expanded = false;
        app.selection.whole_file = false;
    }

    /// Makes `path` the current repository. What the model holds of the one
    /// before it is forgotten.
    pub fn setCurrent(app: *App, path: ?[]const u8) void {
        const unchanged = if (app.current.get()) |old| (if (path) |new| eql(old, new) else false) else path == null;
        if (unchanged) return;
        app.current.setMaybe(app.gpa, path);
        app.status.clear();
        app.excluded.clear();
        app.clearFileSelection();
        app.selection.commit.clear();
        app.selection.commits.clear();
        app.history.commits.clear();
        app.history.total = 0;
        app.history.comparing = false;
        app.history.compare_branch.clear();
        app.history.ahead.clear();
        app.history.behind.clear();
        app.amending = false;
        app.can_undo_commit = false;
        app.created_branch.clear();
        app.revalidateForms();
    }

    // ---- hooks: view models ----

    pub fn viewModel(
        app: *App,
        a: Allocator,
        comptime view: M.View,
        _: M.ViewParamsOf(view),
        running: []const Running,
    ) M.ViewModelOf(view) {
        return view_models.of(a, view, app, running);
    }

    /// A window of a long list: the commits loaded so far, or the rows of
    /// the diff that is shown. The view model says how many there are.
    pub fn slice(
        app: *App,
        a: Allocator,
        comptime view: M.View,
        comptime list: M.List,
        _: M.ViewParamsOf(view),
        offset: usize,
        limit: usize,
    ) ?[]const M.ItemOf(list) {
        switch (list) {
            .commits => {
                if (view != .HistoryView) return null;
                const loaded = app.loadedCommits();
                const from = @min(offset, loaded.len);
                return loaded[from..@min(loaded.len, from +| limit)];
            },
            .diffLines => {
                if (view != .ChangesView or !app.selection.diff_shown) return null;
                return diffs.rows(a, app.shownHunks(), offset, limit);
            },
        }
    }
};

// ---- what the operations are ----

/// The app core does a call of `op` that `action` led to itself: no request
/// leaves the core.
pub fn isLocal(op: M.Operation, action: ?M.Action) bool {
    return switch (op) {
        .@"Op.UpdatePartialSelection",
        .@"Op.SetCommitOption",
        .@"Op.SetMergeStrategy",
        .@"Op.BeginAmend",
        .@"Op.StopAmend",
        => true,
        .@"Op.LoadCompare" => action != .@"compare.branch.select",
        else => false,
    };
}

/// Operations that talk to the remote: while one runs, `remoteStatus` is `busy`.
pub fn isRemoteOp(op: M.Operation) bool {
    return switch (op) {
        .@"Op.Fetch",
        .@"Op.Pull",
        .@"Op.Push",
        .@"Op.ForcePush",
        .@"Op.PublishBranch",
        .@"Op.CloneRepository",
        => true,
        else => false,
    };
}

/// Operations that change which repository is current. Their reducer runs
/// before the status of their result is taken, and their outcome is never
/// dropped for the repository it was made for.
pub fn isRepositoryOp(op: M.Operation) bool {
    return switch (op) {
        .@"Op.LoadAppState",
        .@"Op.CreateRepository",
        .@"Op.AddLocalRepository",
        .@"Op.CloneRepository",
        .@"Op.SwitchRepository",
        .@"Op.RemoveRepository",
        => true,
        else => false,
    };
}

fn isCheckout(op: M.Operation) bool {
    return op == .@"Op.CheckoutBranch" or op == .@"Op.StashAndCheckout";
}

/// The form of a view, if it has one.
pub fn formOf(comptime view: M.View) ?M.Form {
    const index = M.machine.views[@backingInt(view)].form orelse return null;
    return @fromBackingInt(index);
}

/// The status snapshot a result carries, if it has one.
fn statusOf(result: anytype) ?t.Status {
    if (@TypeOf(result) == void or !@hasField(@TypeOf(result), "status")) return null;
    return result.status;
}

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

test {
    _ = check;
    _ = forms;
    _ = diffs;
    _ = @import("app/held.zig");
}
