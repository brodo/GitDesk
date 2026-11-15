//! GitDesk's app core: the pure, project-specific part of the core
//! (docs/architecture.md, section 1). It owns the model of repositories and
//! implements the hooks the runtime of the UI machine library calls
//! (`uim.Runtime(M).App.of(&app)`):
//!
//! - `state` projects the model to the live state the machine's conditions read
//! - `prepare` makes the request of a call from the model, once
//! - `subject` names what a call acts on: a repository, or git's global config
//! - `step` orders the steps of a call and folds what each brought into the
//!   model (app/steps.zig); it refuses a result that breaks a rule of
//!   `app/check.zig`. `applyError` and `onExternal` fold the errors no step
//!   saw and the changes from outside
//! - `viewModel` and `slice` say what each view renders, and `doing` what a
//!   call is doing
//! - `edit`, `onOpen` and `onClose` keep the values of the forms in a
//!   `uim.FormStore`, and `validate` checks them
//!
//! Each hook is called for one operation, view, form or list, known at
//! compile time, with the types of that one. The calls in flight are the
//! runtime's: `state` and `viewModel` are handed them. The hooks that only
//! read (`state`, `subject`, `viewModel`, `slice`, `doing`, `validate`) take
//! `*const App`, and so do the functions they call.
//!
//! No IO happens here. Git facts arrive as data: a `Status` snapshot from the
//! `Git.Status` that ends most operations (types.zig). A repository is
//! identified by the path of its working tree.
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
const steps = @import("app/steps.zig");
const view_models = @import("app/view_models.zig");
const texts = @import("app/texts.zig");
const must = uim.must;

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Rt = uim.Runtime(M);
pub const OpError = Rt.OpError;
/// A request in flight, as the runtime hands it to `state` and `viewModel`.
pub const Running = Rt.Running;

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
    /// The id of the request that read the diff that is shown: a refresh
    /// made before it is older than what is shown.
    diff_id: u64 = 0,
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
    /// The values of each open form. The commit message is always open: it outlives its view.
    forms: uim.FormStore(M),
    /// What each call that has taken a step keeps until it ends, by its id.
    calls: std.AutoHashMapUnmanaged(u64, *steps.Kept) = .empty,

    pub fn create(gpa: Allocator) *App {
        const app = must(gpa.create(App));
        app.* = .{ .gpa = gpa, .forms = .init(gpa) };
        app.forms.open(.CommitMessageForm);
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
        var calls = app.calls.valueIterator();
        while (calls.next()) |of_call| app.freeKept(of_call.*);
        app.calls.deinit(app.gpa);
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

    pub fn state(app: *const App, _: Allocator, running: []const Running) t.State {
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
        };
    }

    // ---- hooks: forms ----

    /// Field edits from the shell. The steps of a call edit the forms too.
    pub fn edit(app: *App, comptime form: M.Form, fields: M.FieldsOf(form)) void {
        app.forms.edit(form, fields);
    }

    /// The values of `form` as the model holds them, checked against the
    /// model as it is now. The runtime asks for the form of the top view,
    /// which is open.
    pub fn validate(app: *const App, a: Allocator, comptime form: M.Form) Rt.Checked(form) {
        const values = app.forms.get(form) orelse uim.FormStore(M).initial(form);
        return forms.validate(a, form, app.facts(), values);
    }

    /// Checks the form the call of `op` submits again, as the request is
    /// built (ADR 0005). The error to fail with, if it is not valid.
    fn recheck(app: *const App, a: Allocator, comptime op: M.Operation, submitted: ?M.Form) ?OpError {
        const form = submitted orelse switch (op) {
            // A commit confirmed in a dialog is still made from the commit message.
            .@"Op.Commit", .@"Op.AmendCommit" => .CommitMessageForm,
            else => return null,
        };
        switch (form) {
            inline else => |f| {
                const values = app.forms.get(f) orelse return null;
                const checked = forms.validate(a, f, app.facts(), values);
                if (checked.valid()) return null;
                return .{ .name = .@"Form.Invalid", .cause = forms.errorText(a, checked.errors) };
            },
        }
    }

    pub fn onOpen(app: *App, comptime view: M.View, params: M.ViewParamsOf(view)) void {
        if (comptime M.formOf(view)) |form| if (form != .CommitMessageForm) {
            app.forms.open(form);
            // What the model knows: the identity from git's config, loaded at start.
            switch (form) {
                .WelcomeConfigureGit, .AppSettingsDialog => if (app.identity.get()) |identity| {
                    app.forms.edit(form, .{ .name = identity.name, .email = identity.email });
                },
                else => {},
            }
            // What the view was opened with fills the fields of the same name.
            const Fields = M.FieldsOf(form);
            var opened_with: Fields = .{};
            if (@TypeOf(params) != void) inline for (@typeInfo(Fields).@"struct".field_names) |field| {
                if (comptime @hasField(@TypeOf(params), field) and
                    @FieldType(@TypeOf(params), field) == @FieldType(Fields, field))
                {
                    @field(opened_with, field) = @field(params, field);
                }
            };
            app.forms.edit(form, opened_with);
        };
        switch (view) {
            .CommitContextMenu => app.selection.commit.set(app.gpa, params.sha),
            .BranchContextMenu => app.menu_branch.set(app.gpa, params.branch),
            .MergeDialog => if (params.strategy) |strategy| switch (strategy) {
                .merge => app.forms.edit(.MergeDialog, .{ .strategy = .merge }),
                .squash => app.forms.edit(.MergeDialog, .{ .strategy = .squash }),
                .rebase => {},
            },
            else => {},
        }
    }

    pub fn onClose(app: *App, comptime view: M.View, _: M.ViewParamsOf(view)) void {
        if (comptime M.formOf(view)) |form| {
            if (form != .CommitMessageForm) app.forms.close(form);
        }
        switch (view) {
            .BranchContextMenu => app.menu_branch.clear(),
            // The checkout it asked about is over, or was cancelled.
            .SwitchBranchDialog => app.created_branch.clear(),
            else => {},
        }
    }

    // ---- hooks: a call's request, and what it acts on ----

    pub fn prepare(app: *App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) Rt.Prepared(op) {
        if (check.problem(call.action) orelse check.problem(call.params)) |why|
            return .{ .fail = .{ .name = .@"Input.Invalid", .cause = why } };
        if (app.recheck(a, op, call.form)) |invalid| return .{ .fail = invalid };
        const prepared = requests.build(a, op, app, call);
        // What is loading from now on was asked for as the model is now.
        if (prepared == .request) switch (op) {
            .@"Op.LoadHistory" => app.history.page_abandoned = false,
            .@"Op.LoadCompare" => app.history.compare_abandoned = false,
            else => {},
        };
        return prepared;
    }

    /// A call acts on the repository that was current when it was made, if
    /// any. One that opens, makes or forgets a repository acts on that one,
    /// and one that reads or writes git's global config on that config.
    pub fn subject(app: *const App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) t.Subject {
        const named: ?[]const u8 = switch (op) {
            .@"Op.LoadAppState", .@"Op.CompleteWelcome", .@"Op.SaveAppSettings" => return .{ .globalConfig = true },
            .@"Op.SwitchRepository", .@"Op.RemoveRepository" => call.request.?.repository,
            .@"Op.AddLocalRepository", .@"Op.CreateRepository", .@"Op.CloneRepository" => call.request.?.path,
            else => app.current.get(),
        };
        return .{ .repository = if (named) |path| must(a.dupe(u8, path)) else null };
    }

    // ---- hooks: the steps of a call ----

    /// What the call `id` keeps between its steps, made at its first.
    pub fn kept(app: *App, id: u64) *steps.Kept {
        const entry = must(app.calls.getOrPut(app.gpa, id));
        if (!entry.found_existing) {
            const made = must(app.gpa.create(steps.Kept));
            made.* = .{ .arena = .init(app.gpa) };
            entry.value_ptr.* = made;
        }
        return entry.value_ptr.*;
    }

    fn freeKept(app: *App, of: *steps.Kept) void {
        of.arena.deinit();
        app.gpa.destroy(of);
    }

    /// The call `id` ended: what it kept goes.
    fn forget(app: *App, id: u64) void {
        if (app.calls.fetchRemove(id)) |entry| app.freeKept(entry.value);
    }

    /// True if the outcome of a step of `op` says nothing about what is shown
    /// now: the call was made for a repository that is no longer the current
    /// one, or what it was for has since been given up. The operations that
    /// change the current repository, and those of git's global config, are
    /// exempt from the first. `made_for` is the subject of the call.
    pub fn dropped(app: *App, comptime op: M.Operation, made_for: ?t.Subject) bool {
        const about = made_for orelse return false;
        switch (op) {
            .@"Op.LoadHistory" => if (app.history.page_abandoned) return true,
            .@"Op.LoadCompare" => if (app.history.compare_abandoned) return true,
            else => {},
        }
        if (comptime isRepositoryOp(op)) return false;
        if (about.globalConfig) return false;
        const current = app.current.get();
        const same = if (current) |c| (if (about.repository) |f| eql(c, f) else false) else about.repository == null;
        return !same;
    }

    /// Orders the steps of a call, and folds what each brought into the
    /// model (app/steps.zig). A result that holds what its type can't rule
    /// out is refused with `Result.Invalid` (ADR 0038).
    pub fn step(app: *App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op), last: ?M.Last(op)) M.Next(op) {
        var asked = steps.next(app, op, call, last);
        if (asked == .done) {
            if (!app.dropped(op, call.subject)) {
                // It worked this time.
                if (app.notice.get()) |notice| if (eql(notice.op, @tagName(op))) app.notice.clear();
                steps.finished(app, op, call);
            }
            app.forget(call.id);
        } else if (asked == .fail) {
            // What the call kept goes; the cause lives as long as the answer.
            asked.fail.cause = must(a.dupe(u8, asked.fail.cause));
            app.failed(op, call, asked.fail);
            app.forget(call.id);
        }
        return asked;
    }

    /// An error no step saw: the slot was taken (`Busy`), or a newer call replaced this one.
    pub fn applyError(app: *App, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
        app.forget(call.id);
        app.failed(op, call, err);
    }

    /// The call of `op` failed with `err`.
    fn failed(app: *App, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
        if (app.dropped(op, call.subject)) return;
        const from_dialog = std.mem.findScalar(M.View, call.stack, .SwitchBranchDialog) != null;
        if (comptime isCheckout(op)) if (!from_dialog) app.created_branch.clear();
        // No dialog shows the failure of a concurrent call.
        if (call.mode == .concurrent and err.name != .Cancelled and err.name != .Superseded)
            app.setNotice(op, call.task, @tagName(err.name), err.cause);
    }

    fn setNotice(app: *App, op: M.Operation, task: ?M.Task, name: []const u8, cause: []const u8) void {
        const text = texts.notice(app.gpa, op, cause);
        defer app.gpa.free(text);
        app.notice.set(app.gpa, .{
            .op = @tagName(op),
            .task = if (task) |of| @tagName(of) else null,
            .@"error" = name,
            .cause = cause,
            .text = text,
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
    }

    pub fn clearFileSelection(app: *App) void {
        app.selection.file.clear();
        app.selection.file_of = .working;
        app.selection.diff_shown = false;
        app.selection.diff_can_expand = false;
        app.selection.diff.clear();
        app.selection.diff_id = 0;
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
    }

    // ---- hooks: view models ----

    /// What a call in flight is doing, in the app's words: the `doing` of
    /// its entry in the event's `running`. `call.step` is the effect it waits for.
    pub fn doing(_: *const App, _: Allocator, comptime op: M.Operation, call: Rt.Call(op)) []const u8 {
        const effect: ?M.Effect = if (call.step) |s| switch (s) {
            inline else => |_, tag| @field(M.Effect, @tagName(tag)),
        } else null;
        return texts.doing(op, effect);
    }

    pub fn viewModel(
        app: *const App,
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
        app: *const App,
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

/// Operations that change which repository is current. They make it current
/// before its status is taken, and their outcome is never dropped for the
/// repository it was made for.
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

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

test {
    _ = check;
    _ = forms;
    _ = diffs;
    _ = @import("app/held.zig");
    _ = steps;
    _ = @import("app/texts.zig");
}
