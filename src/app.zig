//! GitDesk's app core: the pure, project-specific part of the core
//! (docs/architecture.md, section 1). It owns the model of repositories and
//! implements the hooks the runtime of the UI machine library calls
//! (`uim.Runtime(M).App.of(&app)`):
//!
//! - `state` projects the model to the live state the machine's conditions read
//! - `prepare` turns an operation into one effect request, or into none
//! - `subject` names the repository a request acts on
//! - `apply`, `applyError`, `onProgress` and `onExternal` fold results,
//!   errors, progress and changes from outside into the model
//! - `viewModel` and `slice` say what each view renders
//! - `edit`, `onOpen` and `onClose` keep the forms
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
pub const Held = @import("app/held.zig").Held;
const requests = @import("app/requests.zig");
const reducers = @import("app/reducers.zig");
const view_models = @import("app/view_models.zig");
const must = uim.must;

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Rt = uim.Runtime(M);
pub const OpCall = Rt.OpCall;
pub const OpError = Rt.OpError;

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

/// What the app core knows about a request in flight, kept under its id.
pub const Made = struct {
    op: M.Operation,
    task: ?M.Task,
    /// The repository that was current when the request was made.
    repository: Held([]const u8) = .{},
    progress: Held(t.Progress) = .{},
    /// The user has since given up what the request was for.
    abandoned: bool = false,
    /// For a page of the history: how many commits were loaded when it was asked for.
    offset: u32 = 0,

    fn deinit(made: *Made) void {
        made.repository.clear();
        made.progress.clear();
        made.* = undefined;
    }
};

/// What the selected file is a file of.
pub const FileOf = enum { working, commit, stash };

pub const Selection = struct {
    file: Held([]const u8) = .{},
    file_of: FileOf = .working,
    diff_shown: bool = false,
    diff_can_expand: bool = false,
    /// The sha of the commit the open CommitContextMenu is for.
    commit: Held([]const u8) = .{},
};

pub const HistoryModel = struct {
    /// The commits loaded so far, newest first.
    commits: Held([]const t.CommitInfo) = .{},
    total: u32 = 0,
    comparing: bool = false,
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
    account: Held(t.Account) = .{},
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
            .overridingCommitMessage = true,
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

    /// The requests in flight, by id.
    inflight: std.array_hash_map.Auto(u64, Made) = .empty,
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
        app.account.clear();
        app.identity.clear();
        app.status.clear();
        app.excluded.clear();
        app.selection.file.clear();
        app.selection.commit.clear();
        app.history.commits.clear();
        app.history.compare_branch.clear();
        app.history.ahead.clear();
        app.history.behind.clear();
        app.created_branch.clear();
        app.menu_branch.clear();
        for (app.inflight.values()) |*made| made.deinit();
        app.inflight.deinit(app.gpa);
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

    pub fn isExcluded(app: *const App, path: []const u8) bool {
        return forms.contains(app.excluded.get() orelse &.{}, path);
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

    pub fn remoteStatus(app: *const App) t.RemoteStatus {
        for (app.inflight.values()) |made| if (isRemoteOp(made.op)) return .busy;
        const s = app.st();
        if (!s.remote) return .unpublishedRepository;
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

    pub fn state(app: *App, a: Allocator) t.State {
        const s = app.st();
        const commit = app.selectedCommit();
        const acts_on = app.menu_branch.get() orelse s.branch;
        return .{
            .app = .{
                .welcomeCompleted = app.welcome_completed,
                .hasRepositories = app.repositoryList().len != 0,
            },
            .repo = .{
                .remoteStatus = app.remoteStatus(),
                .hasChanges = s.changes.len != 0,
                .hasIncludedChanges = app.includedCount() != 0,
                .allowEmptyCommit = app.allow_empty_commit,
                .amending = app.amending,
                .canUndoCommit = app.can_undo_commit,
                .hasStash = s.stash,
                .branchIsDefault = eql(s.branch, s.defaultBranch),
                .actsOnDefaultBranch = eql(acts_on, s.defaultBranch),
                .branchPublished = forms.contains(s.published, s.branch),
                .hasGitHubRemote = s.remote,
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
    pub fn edit(app: *App, fields: M.Fields) void {
        switch (fields) {
            inline else => |changed, form| app.editForm(form, changed),
        }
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

    /// Checks the form an operation submits again, because the model may have
    /// changed since the last edit. The error to fail with, if it is not valid.
    fn recheck(app: *App, a: Allocator, call: *const OpCall) ?OpError {
        const action = call.action orelse return null;
        if (action != .@"dialog.submit" and action != .@"commit.submit") return null;
        const form = submittedForm(call.op) orelse return null;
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

    pub fn onOpen(app: *App, frame: Rt.Frame) void {
        switch (frame.params) {
            inline else => |params, view| {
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
            },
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
            .PublishRepositoryDialog => if (app.current.get()) |path| {
                values.name = forms.lastPart(path);
            },
            else => {},
        }
    }

    pub fn onClose(app: *App, frame: Rt.Frame) void {
        switch (frame.view) {
            inline else => |view| if (comptime formOf(view)) |form| {
                if (form != .CommitMessageForm) @field(app.forms, @tagName(form)).clear();
            },
        }
        switch (frame.view) {
            .BranchContextMenu => app.menu_branch.clear(),
            // The checkout it asked about is over, or was cancelled.
            .SwitchBranchDialog => app.created_branch.clear(),
            else => {},
        }
    }

    // ---- hooks: operations become requests ----

    pub fn prepare(app: *App, a: Allocator, call: *const OpCall) Rt.Prepared {
        if (check.problem(call.payload) orelse check.problem(call.params)) |why|
            return .{ .fail = .{ .name = .@"Input.Invalid", .cause = why } };
        if (app.recheck(a, call)) |invalid| return .{ .fail = invalid };
        if (isLocal(call)) return .none;
        const request = switch (requests.build(a, app, call)) {
            .request => |request| request,
            .fail => |err| return .{ .fail = err },
        };
        var made: Made = .{ .op = call.op, .task = call.task };
        made.repository.setMaybe(app.gpa, app.current.get());
        made.offset = @intCast(app.loadedCommits().len);
        must(app.inflight.put(app.gpa, call.id, made));
        return .{ .request = request };
    }

    /// Every request names the repository that was current when it was made, if any.
    pub fn subject(app: *App, a: Allocator, call: *const OpCall) M.Subject {
        switch (call.op) {
            inline else => |op| {
                const Case = @FieldType(M.Subject, @tagName(op));
                if (Case == void) return @unionInit(M.Subject, @tagName(op), {});
                const repository: ?[]const u8 = if (app.current.get()) |path| must(a.dupe(u8, path)) else null;
                return @unionInit(M.Subject, @tagName(op), .{ .repository = repository });
            },
        }
    }

    // ---- hooks: reducers ----

    /// What became of the request of a call that ended.
    const Ended = struct {
        /// Its outcome says nothing about what is shown now.
        dropped: bool = false,
        offset: u32 = 0,
    };

    /// Takes the request of `call` off the requests in flight. Its outcome is
    /// dropped if it was made for a repository that is no longer the current
    /// one, or if the user has since given up what it was for. The operations
    /// that change the current repository are exempt.
    fn ended(app: *App, call: *const OpCall) Ended {
        // No request was made; one of the same operation may still be in flight.
        if (isLocal(call)) return .{};
        var entry = app.inflight.fetchOrderedRemove(call.id) orelse return .{};
        defer entry.value.deinit();
        const made = &entry.value;
        if (made.abandoned) return .{ .dropped = true };
        if (isRepositoryOp(call.op)) return .{};
        const current = app.current.get();
        const made_for = made.repository.get();
        const same = if (current) |c| (if (made_for) |f| eql(c, f) else false) else made_for == null;
        return .{ .dropped = !same, .offset = made.offset };
    }

    pub fn apply(app: *App, call: *const OpCall, result: ?M.Result) void {
        const end = app.ended(call);
        if (end.dropped) return;
        // It worked this time.
        if (app.notice.get()) |notice| if (eql(notice.op, @tagName(call.op))) app.notice.clear();
        if (result) |r| if (check.problem(r)) |why| return app.setNotice(call, "Result.Invalid", why);
        // The status of such a result belongs to the repository it makes current.
        if (isRepositoryOp(call.op)) reducers.reduce(app, call, result, end.offset);
        if (result) |r| if (statusOf(r)) |status| app.takeStatus(status);
        if (!isRepositoryOp(call.op)) reducers.reduce(app, call, result, end.offset);
    }

    pub fn applyError(app: *App, call: *const OpCall, err: OpError) void {
        if (app.ended(call).dropped) return;
        const from_dialog = std.mem.findScalar(M.View, call.stack, .SwitchBranchDialog) != null;
        if (isCheckout(call.op) and !from_dialog) app.created_branch.clear();
        // No dialog shows the failure of a concurrent request.
        if (call.mode == .concurrent and err.name != .Cancelled and err.name != .Superseded)
            app.setNotice(call, @tagName(err.name), err.cause);
        if (err.data) |data| switch (data) {
            inline else => |d| if (check.problem(d) == null) app.takeStatus(d.status),
        };
    }

    fn setNotice(app: *App, call: *const OpCall, name: []const u8, cause: []const u8) void {
        app.notice.set(app.gpa, .{
            .op = @tagName(call.op),
            .task = if (call.task) |task| @tagName(task) else null,
            .@"error" = name,
            .cause = cause,
        });
    }

    pub fn onProgress(app: *App, call: *const OpCall, data: M.Progress) void {
        const made = app.inflight.getPtr(call.id) orelse return;
        switch (data) {
            inline else => |progress| if (@TypeOf(progress) != void) made.progress.set(app.gpa, progress),
        }
    }

    pub fn onExternal(app: *App, notification: M.Notification) void {
        switch (notification) {
            .status => |status| if (check.problem(status) == null) app.takeStatus(status),
            .settings => |settings| app.takeSettings(settings),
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
        } else app.history.commits.set(app.gpa, s.commits);
        app.history.total = s.totalCommits;

        // A file that is no longer changed is neither excluded nor selected.
        var still: std.ArrayList([]const u8) = .empty;
        defer still.deinit(app.gpa);
        for (app.excluded.get() orelse &.{}) |path| {
            if (isChanged(s, path)) must(still.append(app.gpa, path));
        }
        app.excluded.set(app.gpa, still.items);
        if (app.selection.file_of == .working) if (app.selection.file.get()) |path| {
            if (!isChanged(s, path)) app.clearFileSelection();
        };
        app.revalidateForms();
    }

    pub fn clearFileSelection(app: *App) void {
        app.selection.file.clear();
        app.selection.file_of = .working;
        app.selection.diff_shown = false;
        app.selection.diff_can_expand = false;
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

    pub fn viewModel(app: *App, a: Allocator, frame: Rt.Frame) M.ViewModel {
        return view_models.of(a, app, frame);
    }

    /// The commits loaded so far; the view model says how many there are and are loaded.
    pub fn slice(app: *App, a: Allocator, frame: Rt.Frame, list: M.List, offset: usize, limit: usize) ?[]const M.Item {
        if (frame.view != .HistoryView or list != .commits) return null;
        const loaded = app.loadedCommits();
        const from = @min(offset, loaded.len);
        const window = loaded[from..@min(loaded.len, from +| limit)];
        const items = must(a.alloc(M.Item, window.len));
        for (items, window) |*item, commit| item.* = .{ .commits = commit };
        return items;
    }
};

// ---- what the operations are ----

/// The app core does this call itself: no request leaves the core.
pub fn isLocal(call: *const OpCall) bool {
    return switch (call.op) {
        .@"Op.UpdatePartialSelection",
        .@"Op.SetCommitOption",
        .@"Op.SetMergeStrategy",
        .@"Op.BeginAmend",
        .@"Op.StopAmend",
        => true,
        .@"Op.LoadCompare" => call.action != .@"compare.branch.select",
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
        .@"Op.PublishRepository",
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

/// The form an operation checks again when it is submitted.
fn submittedForm(op: M.Operation) ?M.Form {
    return switch (op) {
        .@"Op.CompleteWelcome" => .WelcomeConfigureGit,
        .@"Op.SaveAppSettings" => .AppSettingsDialog,
        .@"Op.CreateRepository" => .CreateRepositoryDialog,
        .@"Op.AddLocalRepository" => .AddLocalRepositoryDialog,
        .@"Op.CloneRepository" => .CloneRepositoryDialog,
        .@"Op.PublishRepository" => .PublishRepositoryDialog,
        .@"Op.SaveRepositorySettings" => .RepositorySettingsDialog,
        .@"Op.SetRepositoryAlias" => .CreateAliasDialog,
        .@"Op.AddWorktree" => .AddWorktreeDialog,
        .@"Op.CreateBranch" => .CreateBranchDialog,
        .@"Op.RenameBranch" => .RenameBranchDialog,
        .@"Op.CreateTag" => .CreateTagDialog,
        .@"Op.Merge" => .MergeDialog,
        .@"Op.Rebase" => .RebaseDialog,
        .@"Op.CherryPick" => .CherryPickDialog,
        .@"Op.SignIn" => .SignInDialog,
        .@"Op.Commit", .@"Op.AmendCommit" => .CommitMessageForm,
        else => null,
    };
}

/// The form of a view, if it has one.
pub fn formOf(comptime view: M.View) ?M.Form {
    const index = M.machine.views[@backingInt(view)].form orelse return null;
    return @fromBackingInt(index);
}

/// The status snapshot a result carries, if it has one.
fn statusOf(result: M.Result) ?t.Status {
    switch (result) {
        inline else => |r| {
            if (@TypeOf(r) == void or !@hasField(@TypeOf(r), "status")) return null;
            return r.status;
        },
    }
}

fn isChanged(status: t.Status, path: []const u8) bool {
    for (status.changes) |change| if (eql(change.path, path)) return true;
    return false;
}

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

test {
    _ = check;
    _ = forms;
    _ = @import("app/held.zig");
}
