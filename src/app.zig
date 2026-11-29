//! GitDesk's app core: the pure, project-specific part of the core
//! (docs/architecture.md, section 1). It owns the model of repositories and
//! implements the hooks the runtime of the UI machine library calls
//! (`uim.Runtime(M).App.of(&app)`):
//!
//! - `state` projects the model to the live state the machine's conditions read
//! - `prepare` makes the request of a call from the model, once
//! - `subject` names what a call acts on: a repository, or git's global config
//! - `step` orders the steps of a call (app/steps.zig), from the command table
//!   (app/steps/commands.zig), and folds what each brought into the model
//!   (app/steps/folds.zig); it refuses a result that breaks a rule of
//!   `app/check.zig`. `applyError` and `onExternal` fold the errors no step
//!   saw and the changes from outside
//! - `viewModel` and `slice` say what each view renders, and `doing` what a
//!   call is doing
//! - `edit`, `onOpen` and `onClose` keep the values of the forms in a
//!   `uim.FormStore`, and `validate` checks them; `onRefused` and `applyError`
//!   hear of a submit a form refused, after which every error of it shows
//!
//! Each hook is called for one operation, view, form or list, known at
//! compile time, with the types of that one. The calls in flight are the
//! runtime's: `state` and `viewModel` are handed them. The hooks that only
//! read (`state`, `prepare`, `subject`, `viewModel`, `slice`, `doing`,
//! `whyNot`, `validate`) take `*const App`, and hand the model of the window
//! they are about to the functions they call as `*const Window`.
//!
//! No IO happens here. Git facts arrive as data: a `Status` snapshot from the
//! `Git.Status` that ends most operations (types.zig). A repository is
//! identified by the path of its working tree.
//!
//! The model owns its values: a hook copies what it keeps (`Held`), and a
//! view model points into the model, which stays as it is until the next
//! message.

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
pub const check = @import("app/check.zig");
pub const forms = @import("app/forms.zig");
pub const diffs = @import("app/diffs.zig");
pub const lines = @import("app/lines.zig");
pub const Held = @import("app/held.zig").Held;
const PathIndex = @import("app/path_index.zig").PathIndex;
pub const CommitList = @import("app/commit_list.zig").CommitList;
const requests = @import("app/requests.zig");
const steps = @import("app/steps.zig");
const folds = @import("app/steps/folds.zig");
const view_models = @import("app/view_models.zig");
pub const texts = @import("app/texts.zig");
const must = uim.must;

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Rt = uim.Runtime(M);
pub const OpError = Rt.OpError;
/// A request in flight, as the runtime hands it to `state` and `viewModel`.
pub const Running = Rt.Running;

/// How often the current repository is fetched in the background: the interval of `Fetch.Due`.
pub const auto_fetch_every: uim.Every = .minutes(5);
/// How often `Clock.Minute` posts `minute` with the time, for the times worded by how long ago,
/// and at once as a working tree opens, so the first rows are worded by it
/// (docs/adr/index.md#0157,
/// docs/adr/index.md#0158).
pub const minute: uim.Every = uim.Every.minutes(1).atOnce();

/// The oldest git GitDesk runs with: the status lists the worktrees with
/// `git worktree list --porcelain -z`. The start ends with `Git.TooOld` on an older one
/// (docs/adr/index.md#0162).
pub const oldest_git: t.Version = .{ .major = 2, .minor = 36, .patch = 0 };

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
pub const FileOf = t.FileOf;

/// The fields of a form the user edited, by their index in the form's fields type.
pub const Touched = std.bit_set.Integer(max_fields);
const max_fields = 16;

comptime {
    for (@typeInfo(M.Form).@"enum".field_names) |name| {
        if (@typeInfo(M.FieldsOf(@field(M.Form, name))).@"struct".field_names.len > max_fields)
            @compileError("the form " ++ name ++ " has more fields than `Touched` holds");
    }
}

pub const Selection = struct {
    file: Held([]const u8) = .{},
    file_of: FileOf = .working,
    diff_shown: bool = false,
    diff_can_expand: bool = false,
    /// The diff that is shown, with its hunks.
    diff: Held(t.LoadedDiff) = .{},
    /// The diff that is shown was read hiding white space: its lines are no patch of the file.
    diff_hid_whitespace: bool = false,
    /// The number of the read of the diff that is shown (`App.diff_reads`): a
    /// diff asked for before it is older than what is shown.
    diff_read: u64 = 0,
    /// The diff of the selection as it was asked for last: the file, and how
    /// far it is expanded, hunk by hunk or to the whole file. A call that reads
    /// the diff that is shown again asks for this, so a diff that was expanded
    /// stays so until another is selected.
    asked: Held(t.DiffRequest) = .{},
    /// The text of the diff shown that is selected, which `diff.copy` copies.
    diff_text: ?t.DiffTextSelection = null,
    /// The commits selected in the history: the diff of a file of theirs is asked for with them.
    commits: Held([]const []const u8) = .{},
    /// The files the selected commits change, once their diff without a file arrived.
    commit_files: Held([]const t.ChangedFile) = .{},

    /// What holds of a selection between two messages: a diff is shown with its hunks and the
    /// number of its read, one that is not shown can't be expanded and is not read, and a file is
    /// selected, or a diff shown, by the request the selection keeps as asked for last. No file
    /// selected is of the working tree: the kind of a file selected before says nothing of the
    /// commits selected after it, whose diff a stash that goes would clear. The files of commits
    /// are those of the commits selected. Text selected is of the diff shown.
    pub fn consistent(selection: *const Selection) void {
        const diff = selection.diff.get();
        assert(selection.diff_shown == (diff != null));
        if (diff) |shown| {
            assert(selection.diff_read != 0);
            assert(selection.diff_can_expand == shown.canExpand());
            if (selection.diff_text) |text| assert(diffs.selectionProblem(shown.hunks, text) == null);
        } else {
            assert(selection.diff_read == 0);
            assert(!selection.diff_can_expand);
            assert(!selection.diff_hid_whitespace);
            assert(selection.diff_text == null);
        }
        if (selection.asked.get() == null) assert(selection.file.get() == null and diff == null);
        if (selection.file.get() == null) assert(selection.file_of == .working);
        if (selection.commit_files.get() != null) assert(selection.commits.get() != null);
        // A file selected has a path, and commits selected are some: an empty one is refused
        // where it comes in (check.zig).
        if (selection.file.get()) |path| assert(path.len != 0);
        if (selection.commits.get()) |shas| assert(shas.len != 0);
    }
};

/// The filter of the changed files of the working tree open: a text and the options that are on.
/// It is not saved, and is empty again when another working tree opens
/// (docs/adr/index.md#0153).
pub const Filter = struct {
    text: Held([]const u8) = .{},
    options: std.EnumSet(t.FilterOption) = .empty,
};

pub const HistoryModel = struct {
    /// The commits loaded so far, newest first. They, and those of each side of the comparison,
    /// are found by their sha in constant time.
    commits: CommitList = .{},
    total: u32 = 0,
    comparing: bool = false,
    /// The branch the comparison shown is of.
    compare_branch: Held([]const u8) = .{},
    /// The branch the comparison was asked for last, none once it is cleared or another
    /// repository is current: a comparison that arrives is shown if it is of this branch.
    compare_asked: Held([]const u8) = .{},
    tab: t.CompareTab = .behind,
    ahead: CommitList = .{},
    behind: CommitList = .{},
    /// The commits moved by the keyboard, newest first, while a move goes on
    /// (docs/adr/index.md#0184).
    moving: Held([]const []const u8) = .{},
    /// Where they would go: the row of the loaded commits the place is just over, or the count of
    /// them for the place under the last. Over the first row it is the newest end, else right
    /// before the commit of the row above, which a drop into the list names. It stays under rows
    /// of the commits that can be written again; the move ends once the loaded commits are not
    /// those it started with, or more after them.
    place: usize = 0,
    /// The branch the sidebar selected, whose history is shown: the one asked for last, none for
    /// History; a local one, or by the name its remote gives it a remote's. Checked out, a local
    /// one's history is HEAD's, the commits above
    /// (docs/adr/index.md#0215).
    branch: Held([]const u8) = .{},
    /// The remote of `branch` where it is a remote's; null for a local one.
    remote: Held([]const u8) = .{},
    /// The commits of `branch` loaded so far, newest first, while it is not checked out; none
    /// while its first page loads.
    branch_commits: CommitList = .{},
    branch_total: u32 = 0,

    /// What holds of the history between two messages: a comparison shown is of a branch and has
    /// both its sides, and none shown has neither; a remote is that of a branch shown, and no
    /// branch shown has no commits of its own; the commits moved are some, their place under none
    /// of the commits loaded or one that can be written again, and no move has no place.
    pub fn consistent(h: *const HistoryModel) void {
        assert(h.comparing == (h.compare_branch.get() != null));
        assert(h.comparing == (h.ahead.get() != null));
        assert(h.comparing == (h.behind.get() != null));
        if (h.branch.get() == null) {
            assert(h.remote.get() == null);
            assert(h.branch_commits.get() == null and h.branch_total == 0);
        }
        if (h.moving.get()) |moved| {
            assert(moved.len != 0);
            assert(h.place <= h.commits.before_merge);
        } else assert(h.place == 0);
    }
};

/// A branch the sidebar names: a local one, or with `remote` one of that remote, by the name the
/// remote gives it
/// (docs/adr/index.md#0215).
pub const BranchOf = struct {
    branch: []const u8,
    remote: ?[]const u8 = null,

    /// The branch an action of `Op.ShowBranch` names: a local one, or a remote's.
    pub fn shownBy(action: M.CallAction(.@"Op.ShowBranch")) BranchOf {
        return switch (action) {
            .@"branch.show" => |shown| .{ .branch = shown.branch },
            .@"remoteBranch.show" => |shown| .{ .branch = shown.branch, .remote = shown.remote },
        };
    }

    /// Its full ref: `refs/heads/<branch>`, or `refs/remotes/<remote>/<branch>`.
    pub fn ref(b: BranchOf, a: Allocator) []const u8 {
        if (b.remote) |remote| return must(a.print("refs/remotes/{s}/{s}", .{ remote, b.branch }));
        return must(a.print("refs/heads/{s}", .{b.branch}));
    }

    /// Its name as a person reads it: `feature/login`, or of a remote's `origin/feature/login`.
    pub fn name(b: BranchOf, a: Allocator) []const u8 {
        const remote = b.remote orelse return b.branch;
        return must(a.print("{s}/{s}", .{ remote, b.branch }));
    }
};

/// A call that failed with no dialog to say so: what a notice shows.
pub const Failure = struct {
    op: M.Operation,
    /// The task that made the call, if one did.
    task: ?M.Task = null,
    err: OpError,
    /// What failed and why, in the app's words: the `text` of the notice.
    text: []const u8,
    /// It says that the status after a command couldn't be read (`statusNotRead`), which holds
    /// until a status is taken.
    unread: bool = false,
    /// The cause the call that set it failed with, where it failed with no failure of its own but
    /// that the status couldn't be read and a dialog says why: an error dialog that holds an error
    /// of this cause says what this says.
    said: ?[]const u8 = null,
};

/// The remote a fetch reached for: the working tree it was made for, and the remote of its branch,
/// as the status names it.
pub const FetchedRemote = struct {
    work_tree: []const u8,
    remote: ?[]const u8,

    fn eql(x: FetchedRemote, y: FetchedRemote) bool {
        return std.mem.eql(u8, x.work_tree, y.work_tree) and optionalEql(x.remote, y.remote);
    }
};

/// The commit form of a working tree: its message, the options of its next commit, and amend mode.
/// Each working tree has its own while the app runs, which a window that shows it shows, and none is
/// saved (docs/adr/index.md#0235).
pub const Draft = struct {
    summary: []const u8 = "",
    description: []const u8 = "",
    /// The fields of the message the user edited since the core last set them, so a field's error
    /// shows as it did.
    touched: Touched = .empty,
    options: std.EnumSet(t.CommitOption) = .empty,
    /// Amend mode: the sha of the commit it amends; null while it is off.
    amends: ?[]const u8 = null,

    /// It holds nothing a person would miss: no message, no option on, and no amend mode.
    pub fn isEmpty(d: Draft) bool {
        return d.summary.len == 0 and d.description.len == 0 and d.options.count() == 0 and d.amends == null;
    }

    /// The two show the same form. Two empty ones do, whatever is touched of them.
    pub fn same(x: Draft, y: Draft) bool {
        if (x.isEmpty() and y.isEmpty()) return true;
        return eql(x.summary, y.summary) and eql(x.description, y.description) and
            x.touched.eql(y.touched) and x.options.eql(y.options) and optionalEql(x.amends, y.amends);
    }
};

/// The draft of the working tree `work_tree`, of the repository `repository` of the list.
pub const KeptDraft = struct {
    work_tree: []const u8,
    repository: []const u8,
    draft: Draft,
};

/// What the app core holds that is no window's: what every window reads of the app, and what the
/// saved state keeps of it. One for the app core, which each window's model points to.
pub const Shared = struct {
    gpa: Allocator,
    /// What the shell can do, as the settings the app core was created with say. It doesn't change
    /// while the app core lives
    /// (docs/adr/index.md#0175).
    can: std.EnumSet(t.ShellCan),

    welcome_completed: bool = false,
    /// The app's saved state couldn't be loaded at start: the window of no repository says why.
    start_failed: bool = false,
    /// The start has read the saved state: before, a quit saves no windows over those saved.
    loaded: bool = false,
    /// The paths of the repositories GitDesk knows.
    repositories: Held([]const []const u8) = .{},
    aliases: Held([]const t.RepositoryAlias) = .{},
    /// The repositories of the list that have another of their worktrees open, as the saved state
    /// keeps them: a switch to one opens it there.
    open_worktrees: Held([]const t.RepositoryWorktree) = .{},
    identity: Held(t.Identity) = .{},
    /// The branch a new repository starts on, as git's global config names it; null where it names
    /// none, when it is `t.new_repository_branch`.
    default_branch: Held([]const u8) = .{},
    /// The app's settings, as the saved state holds them: the defaults until it is read
    /// (docs/adr/index.md#0119).
    settings: t.StateSettings = .{},
    /// What the texts of `settings` point into: the settings as `keepSettings` was last handed them.
    settings_held: Held(t.StateSettings) = .{},
    /// The fields of the settings applied and not saved yet, each null that doesn't wait: what the
    /// next call of `Op.SaveSettings` writes. Null while nothing waits
    /// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
    pending: Held(t.AppSettingsFields) = .{},
    /// The pane of the settings shown, which the window opens at: the saved state's at the start.
    pane: t.SettingsPane = .integrations,
    /// The pane shown waits to be saved.
    pane_waits: bool = false,
    /// The editors and the terminals the shell found, as `Op.ListPrograms` read them before the
    /// settings opened
    /// (docs/adr/index.md#0207).
    programs: Held(t.Programs) = .{},
    /// How diffs are shown, as the saved state keeps it.
    layout: t.Layout = .unified,
    hide_whitespace: bool = false,
    /// The time, in milliseconds since 1970-01-01 00:00 UTC, as `minute` last carried it, which
    /// the times of the view models are worded against; null before the first, when a time is
    /// worded by its date (docs/adr/index.md#0158).
    now: ?i64 = null,
    /// The repositories the start's `.openEach` opens windows of: those a quit saved.
    opens: Held([]const []const u8) = .{},
    /// The working tree a call read for a window to open, with its status, which the next window
    /// that opens takes: a switch, a clone, a create and an add reopen their window with it.
    handoff: Held(Handoff) = .{},
    /// The person's folder, as the settings name it for git (`GitEnvironment.home`): a path in it is
    /// shown from `~`. Null where they name none.
    home: Held([]const u8) = .{},
    /// The other place of git's global config, as the settings name it for git
    /// (`GitEnvironment.xdgConfigHome`). Null where they name none, or an empty one.
    config_home: Held([]const u8) = .{},
    /// The tags made in GitDesk that wait for the next push, of each repository of the list that
    /// has any, as the saved state keeps them; a tag the status of its repository says is gone
    /// leaves them, and the file with the next change of them
    /// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    tags_to_push: Held([]const t.RepositoryTags) = .{},
    /// The commit form of each working tree that has one that is not empty, by its path: what a
    /// window that shows the working tree shows of it. Not saved
    /// (docs/adr/index.md#0235).
    drafts: Held([]const KeptDraft) = .{},

    /// The draft of the working tree `work_tree`; null where it has none, an empty form.
    pub fn draftOf(shared: *const Shared, work_tree: []const u8) ?Draft {
        return (shared.keptOf(work_tree) orelse return null).draft;
    }

    /// The draft of the working tree `work_tree`, with the repository it is of; null where it has
    /// none.
    pub fn keptOf(shared: *const Shared, work_tree: []const u8) ?KeptDraft {
        for (shared.drafts.get() orelse &.{}) |kept| if (eql(kept.work_tree, work_tree)) return kept;
        return null;
    }

    /// The draft of `work_tree`, of the repository `repository`, is `draft` from now on, a copy of
    /// it; an empty one is no draft.
    pub fn setDraft(shared: *Shared, work_tree: []const u8, repository: []const u8, draft: Draft) void {
        var rest: std.ArrayList(KeptDraft) = .empty;
        defer rest.deinit(shared.gpa);
        for (shared.drafts.get() orelse &.{}) |kept| {
            if (!eql(kept.work_tree, work_tree)) must(rest.append(shared.gpa, kept));
        }
        if (!draft.isEmpty()) {
            must(rest.append(shared.gpa, .{ .work_tree = work_tree, .repository = repository, .draft = draft }));
        }
        shared.drafts.set(shared.gpa, rest.items);
        assert(Draft.same(shared.draftOf(work_tree) orelse .{}, draft));
    }

    /// The working tree `work_tree` has no draft from now on: it is gone.
    pub fn dropDraft(shared: *Shared, work_tree: []const u8) void {
        shared.setDraft(work_tree, work_tree, .{});
    }

    /// The working trees of `repository`, its own folder among them, have no draft from now on:
    /// it left the list.
    pub fn dropDraftsOf(shared: *Shared, repository: []const u8) void {
        var rest: std.ArrayList(KeptDraft) = .empty;
        defer rest.deinit(shared.gpa);
        for (shared.drafts.get() orelse &.{}) |kept| {
            if (!eql(kept.repository, repository) and !eql(kept.work_tree, repository)) {
                must(rest.append(shared.gpa, kept));
            }
        }
        shared.drafts.set(shared.gpa, rest.items);
        assert(shared.draftOf(repository) == null);
    }

    /// The tags of the repository `repository` of the list that wait for its next push.
    pub fn tagsWaiting(shared: *const Shared, repository: []const u8) []const []const u8 {
        for (shared.tags_to_push.get() orelse &.{}) |held| if (eql(held.repository, repository)) return held.tags;
        return &.{};
    }

    /// The tags of `repository` that wait for its next push are `tags` from now on, a copy of them.
    pub fn setTagsWaiting(shared: *Shared, repository: []const u8, tags: []const []const u8) void {
        var rest: std.ArrayList(t.RepositoryTags) = .empty;
        defer rest.deinit(shared.gpa);
        for (shared.tags_to_push.get() orelse &.{}) |held| {
            if (!eql(held.repository, repository)) must(rest.append(shared.gpa, held));
        }
        if (tags.len != 0) must(rest.append(shared.gpa, .{ .repository = repository, .tags = tags }));
        shared.tags_to_push.set(shared.gpa, rest.items);
        assert(shared.tagsWaiting(repository).len == tags.len);
    }

    /// The branch a new repository starts on: the one git's global config names, else
    /// `t.new_repository_branch`, as GitHub Desktop's `getDefaultBranch`.
    pub fn defaultBranch(shared: *const Shared) []const u8 {
        return shared.default_branch.get() orelse t.new_repository_branch;
    }

    /// The app's settings are `settings` from now on, a copy of them.
    pub fn keepSettings(shared: *Shared, settings: t.StateSettings) void {
        shared.settings_held.set(shared.gpa, settings);
        shared.settings = shared.settings_held.get().?;
    }

    /// The confirmation of `prompt` is shown, or not, from now on.
    pub fn setPrompt(shared: *Shared, prompt: t.Prompt, on: bool) void {
        switch (prompt) {
            inline else => |p| @field(shared.settings.prompts, @tagName(p)) = on,
        }
    }

    /// The fields of the settings as they were saved: the settings the core keeps, the identity of
    /// git's global config, and the branch a new repository starts on (ADR 0119).
    pub fn savedFields(shared: *const Shared) t.AppSettingsFields {
        const identity: t.Identity = shared.identity.get() orelse .{ .name = "", .email = "" };
        var fields: t.AppSettingsFields = .{
            .editor = forms.choiceOf(shared.settings.editor),
            .terminal = forms.choiceOf(shared.settings.terminal),
            .name = identity.name,
            .email = identity.email,
            .defaultBranch = shared.defaultBranch(),
            .branchSwitchBehavior = shared.settings.branchSwitchBehavior,
        };
        inline for (@typeInfo(t.StatePrompts).@"struct".field_names) |name| {
            @field(fields, name) = @field(shared.settings.prompts, name);
        }
        return fields;
    }

    /// What the settings show: the fields as they were saved, with what waits to be saved over them.
    pub fn appliedFields(shared: *const Shared) t.AppSettingsFields {
        var fields = shared.savedFields();
        const waiting = shared.pending.get() orelse return fields;
        inline for (@typeInfo(t.AppSettingsFields).@"struct".field_names) |name| {
            if (@field(waiting, name)) |value| @field(fields, name) = value;
        }
        return fields;
    }

    /// `value`, of the field `field` of the settings, waits to be saved, unless it is what was saved
    /// and nothing else of it waits: a field left as it was writes nothing.
    pub fn apply(shared: *Shared, comptime field: t.SettingsField, value: anytype) void {
        const name = @tagName(field);
        var waiting = shared.pending.get() orelse t.AppSettingsFields{};
        const saved = @field(shared.savedFields(), name).?;
        if (@field(waiting, name) == null and sameSetting(value, saved)) return;
        @field(waiting, name) = value;
        shared.pending.set(shared.gpa, waiting);
    }

    /// The pane of the settings shown is `pane` from now on, and waits to be saved where it is not
    /// the one saved, or where another waits.
    pub fn showPane(shared: *Shared, pane: t.SettingsPane) void {
        shared.pane = pane;
        if (pane != shared.settings.pane) shared.pane_waits = true;
    }

    /// git's global config holds what `written` set, as a call of the settings wrote it.
    pub fn configWritten(shared: *Shared, written: t.ConfigValue) void {
        const was: t.Identity = shared.identity.get() orelse .{ .name = "", .email = "" };
        switch (written.key) {
            .userName => shared.identity.set(shared.gpa, .{ .name = written.value, .email = was.email }),
            .userEmail => shared.identity.set(shared.gpa, .{ .name = was.name, .email = written.value }),
            .initDefaultBranch => shared.default_branch.set(shared.gpa, written.value),
        }
    }

    /// A call of the settings that wrote `request` is done: what waits and is now saved waits no
    /// more. What was applied since, and differs, waits for the call that follows it.
    pub fn settingsSaved(shared: *Shared, request: t.AppSettingsRequest) void {
        if (request.settings) |written| if (written.pane == shared.pane) {
            shared.pane_waits = false;
        };
        var waiting = shared.pending.get() orelse return;
        const saved = shared.savedFields();
        var left = false;
        inline for (@typeInfo(t.AppSettingsFields).@"struct".field_names) |name| {
            if (@field(waiting, name)) |value| {
                if (sameSetting(value, @field(saved, name).?)) @field(waiting, name) = null else left = true;
            }
        }
        if (left) shared.pending.set(shared.gpa, waiting) else shared.pending.clear();
    }

    /// A change of the settings failed to save: nothing waits any more, and the settings show what
    /// was saved.
    pub fn settingsNotSaved(shared: *Shared) void {
        shared.pending.clear();
        shared.pane_waits = false;
    }

    fn deinit(shared: *Shared) void {
        shared.repositories.clear();
        shared.aliases.clear();
        shared.open_worktrees.clear();
        shared.identity.clear();
        shared.default_branch.clear();
        shared.programs.clear();
        shared.settings_held.clear();
        shared.pending.clear();
        shared.opens.clear();
        shared.handoff.clear();
        shared.home.clear();
        shared.config_home.clear();
        shared.tags_to_push.clear();
        shared.drafts.clear();
    }
};

/// A working tree a call read for a window that opens, and its status.
pub const Handoff = struct {
    open: t.OpenRepository,
    status: t.Status,
};

/// The model of a window: its repository, what it shows of it, and its forms
/// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
/// The app core keeps one per open window, by its id, and one for what runs in
/// no window, the start and the quit.
pub const Window = struct {
    gpa: Allocator,
    /// What every window shares.
    shared: *Shared,
    /// The id of the window; 0 for no window.
    id: u64 = 0,
    /// The repository the window was opened for, its params; null for the window of none.
    opened_for: Held([]const u8) = .{},
    /// The window's start, `Op.OpenWindow`, still opens the repository it was opened for: a quit
    /// saves the window by it, which the start records once it opens.
    opening: bool = false,
    /// The working tree a call read for this window as it opened, which `Op.OpenWindow` takes.
    handed: Held(Handoff) = .{},
    /// A clone, a create or an add made in the window made what another window has open, which
    /// came to the front: its dialog closes. Where the window opens what it made, its views close.
    made: bool = false,
    /// The repository the window was opened for couldn't be opened: `MissingRepositoryView` says
    /// so, until it is opened or removed.
    missing: bool = false,
    /// When the user last acted in the window, as the app core counts what it hears: the one acted
    /// in last is the one a quit saves last, the one in front.
    acted: u64 = 0,

    /// The path of the current repository, as the list holds it.
    current: Held([]const u8) = .{},
    /// The working tree open in the current repository, where it is another of its worktrees than
    /// its own folder: what the calls act on (`workTree`)
    /// (docs/adr/index.md#0115).
    worktree: Held([]const u8) = .{},
    /// The box "Do not show this message again" of the confirmation shown is ticked. A
    /// confirmation opens with it clear.
    dont_show_again: bool = false,
    /// What the repository settings started with, as `Op.LoadRepositorySettings` read it
    /// (docs/adr/index.md#0121).
    repository_settings: Held(t.RepositorySettings) = .{},

    /// The newest status snapshot of the current repository.
    status: Held(t.Status) = .{},
    /// The status after a command couldn't be read: `status` is from before it, until one is
    /// taken (docs/adr/index.md#0137).
    status_unread: bool = false,
    /// The changed paths left out of the next commit. Set with `setExcluded`.
    excluded: Held([]const []const u8) = .{},
    /// The changed files the next commit includes some lines of and not others, none of them in
    /// `excluded` (docs/adr/index.md#0112).
    partial: Held([]const lines.PartialFile) = .{},
    /// The paths of `excluded`, and of the changes of `status`, for lookups.
    excluded_index: PathIndex = .{},
    changed_index: PathIndex = .{},
    /// Amend mode: the sha of the commit it amends, HEAD as the status said when it began; null
    /// while it is off. It ends where a status names another HEAD or a conflict waits
    /// (`endAmendOffHead`).
    amends: Held([]const u8) = .{},
    /// The options of the next commit that are on, which `commitOptions.toggle` turns on or off
    /// (docs/adr/index.md#0171).
    commit_options: std.EnumSet(t.CommitOption) = .empty,
    merge_strategy: t.MergeStrategy = .merge,
    selection: Selection = .{},
    filter: Filter = .{},
    /// The number of the last diff a call asked for. A diff is numbered when
    /// its step asks for it, so one asked for later has a higher number: its
    /// read began later, and what it read is newer.
    diff_reads: u64 = 0,
    history: HistoryModel = .{},
    /// Set by Op.CreateBranch for the checkout that follows it.
    created_branch: Held([]const u8) = .{},
    /// SwitchBranchDialog is open: the question to overwrite the branch's stash over it goes back
    /// to it, and the branch created stays held (ADR 0247).
    switch_asked: bool = false,
    /// The changes of the working tree in the way of the merge of the last pull, which fetched and
    /// merged nothing (`t.RemoteEnd.inTheWay`): the question to stash them names them, until it
    /// closes.
    pull_in_the_way: Held([]const []const u8) = .{},
    /// The branch of the open BranchContextMenu: branch actions act on it.
    menu_branch: Held([]const u8) = .{},
    /// The branch of the open RemoteBranchContextMenu, which its checkout and the copy of its name
    /// act on (ADR 0215).
    menu_remote_branch: Held(t.RemoteBranch) = .{},

    /// The last failure of a task or a concurrent operation, which no dialog says: the notice.
    notice: Held(Failure) = .{},
    /// The remote whose last fetch ended with `Remote.Failed`: a fetch GitDesk starts by itself
    /// that fails the same way says nothing new
    /// (docs/adr/index.md#0165).
    fetch_failed: Held(FetchedRemote) = .{},
    /// The values of each open form. The commit message is always open: it outlives its view.
    forms: uim.FormStore(M),
    /// The fields of each form the user edited since the form opened or the core last set it,
    /// and every field of one whose submit was refused since. A field that is empty is quiet
    /// until it is touched
    /// (docs/adr/index.md#0101).
    touched: std.EnumArray(M.Form, Touched) = .initFill(.empty),
    /// The model was made alone, for a test, with a `Shared` of its own it frees.
    owns_shared: bool = false,

    /// The model of the window `id`, 0 for no window, which reads `shared`.
    pub fn create(gpa: Allocator, shared: *Shared, id: u64) *Window {
        const app = must(gpa.create(Window));
        app.* = .{ .gpa = gpa, .shared = shared, .id = id, .forms = .init(gpa) };
        app.forms.open(.CommitMessageForm);
        app.consistent();
        return app;
    }

    /// What holds of the model between two messages, whatever git, the saved state and the shell
    /// said (docs/adr/0242-the-core-asserts-what-must-hold-where-it-holds.md): the selection and
    /// the history are consistent; a worktree is open in a repository; the status held is of the
    /// working tree open, with the commits loaded starting with its first page, and without one
    /// the model holds no commit and no changed path; a branch shown that is not checked out
    /// shows no comparison, and no other has commits of its own; no working tree has a status
    /// that is unread; no diff shown was read after the last one asked for; the index of the
    /// paths left out holds no other; a filter's text is held only where it has one; and the
    /// commit message is open.
    fn consistent(app: *const Window) void {
        app.selection.consistent();
        app.history.consistent();
        assert(app.selection.diff_read <= app.diff_reads);
        if (app.current.get() == null) assert(app.worktree.get() == null);
        // A window opens the repository it was opened for, and one it can't find opens no more.
        if (app.opening) assert(app.opened_for.get() != null and !app.missing);
        const loaded = app.history.commits.get();
        if (app.status.get()) |status| {
            assert(eql(status.repository.?, app.workTree().?));
            assert(app.changed_index.count() <= status.changes.len);
            assert(loaded.?.len >= status.commits.len);
            if (status.commits.len != 0) assert(eql(loaded.?[0].sha, status.commits[0].sha));
        } else {
            assert(loaded == null and app.history.total == 0);
            assert(app.changed_index.count() == 0);
        }
        // A comparison is of HEAD's history: a branch shown that is not checked out has none, and
        // only such a branch has commits of its own (ADR 0215).
        if (app.showsOther()) {
            assert(!app.history.comparing);
        } else assert(app.history.branch_commits.get() == null and app.history.branch_total == 0);
        if (app.workTree() == null) assert(!app.status_unread);
        // A notice that the status after a command couldn't be read goes once a status is taken.
        if (app.notice.get()) |failure| if (failure.unread) assert(app.status_unread);
        // Every notice is of a working tree open, but a change of the settings that failed to
        // save, which their window says: a window of none, as the blank slate, the welcome, the
        // start that failed, the repository missing and About, holds none other (ADR 0260).
        if (app.workTree() == null) if (app.notice.get()) |failure| assert(failure.op == .@"Op.SaveSettings");
        assert(app.excluded_index.count() <= if (app.excluded.get()) |paths| paths.len else 0);
        if (app.filter.text.get()) |text| assert(text.len != 0);
        assert(app.forms.get(.CommitMessageForm) != null);
    }

    /// A model of a window alone, with what every window shares of its own: for a test.
    pub fn alone(gpa: Allocator) *Window {
        const shared = must(gpa.create(Shared));
        shared.* = .{ .gpa = gpa, .can = .full };
        const app = create(gpa, shared, 1);
        app.owns_shared = true;
        return app;
    }

    pub fn destroy(app: *Window) void {
        app.opened_for.clear();
        // What a call read for the window, which its start takes at its first step: a window that
        // closes while its start waits for a call of its repository to end, such as a clone into
        // the same folder whose git asks the person, lets it go untaken.
        app.handed.clear();
        app.current.clear();
        app.worktree.clear();
        app.repository_settings.clear();
        app.status.clear();
        app.excluded.clear();
        app.partial.clear();
        app.amends.clear();
        app.excluded_index.deinit(app.gpa);
        app.changed_index.deinit(app.gpa);
        app.selection.file.clear();
        app.selection.diff.clear();
        app.selection.asked.clear();
        app.selection.commits.clear();
        app.selection.commit_files.clear();
        app.filter.text.clear();
        app.history.commits.deinit(app.gpa);
        app.history.compare_branch.clear();
        app.history.compare_asked.clear();
        app.history.ahead.deinit(app.gpa);
        app.history.behind.deinit(app.gpa);
        app.history.moving.clear();
        app.history.branch.clear();
        app.history.remote.clear();
        app.history.branch_commits.deinit(app.gpa);
        app.created_branch.clear();
        app.pull_in_the_way.clear();
        app.menu_branch.clear();
        app.menu_remote_branch.clear();
        app.notice.clear();
        app.fetch_failed.clear();
        app.forms.deinit();
        const gpa = app.gpa;
        if (app.owns_shared) {
            app.shared.deinit();
            gpa.destroy(app.shared);
        }
        gpa.destroy(app);
    }

    // ---- reading the model ----

    /// The status of the current repository, or an empty one.
    pub fn st(app: *const Window) t.Status {
        return app.status.get() orelse empty_status;
    }

    pub fn repositoryList(app: *const Window) []const []const u8 {
        return app.shared.repositories.get() orelse &.{};
    }

    pub fn loadedCommits(app: *const Window) []const t.CommitInfo {
        return app.history.commits.get() orelse &.{};
    }

    /// The commits the history lists: those of the tab shown while a comparison is, else those
    /// loaded (docs/adr/index.md#0116).
    pub fn listedCommits(app: *const Window) []const t.CommitInfo {
        return app.listedList().get() orelse &.{};
    }

    /// The list of `listedCommits`, which finds them by their sha.
    pub fn listedList(app: *const Window) *const CommitList {
        const h = &app.history;
        if (app.showsOther()) return &h.branch_commits;
        if (!h.comparing) return &h.commits;
        return switch (h.tab) {
            .ahead => &h.ahead,
            .behind => &h.behind,
        };
    }

    /// The history lists the commits loaded of HEAD, or of a branch not checked out: the list the
    /// next page continues; while a comparison is shown, no page is to load.
    pub fn pagedList(app: *const Window) *const CommitList {
        return if (app.showsOther()) &app.history.branch_commits else &app.history.commits;
    }

    /// How many commits the history of `pagedList` has.
    pub fn pagedTotal(app: *const Window) u32 {
        return if (app.showsOther()) app.history.branch_total else app.history.total;
    }

    /// The commit `sha`, of the history loaded, of the branch shown or of the comparison shown;
    /// null if none has it: the history's first, then the branch's, then each side's. A view names
    /// a commit by its sha
    /// (docs/adr/index.md#0166).
    pub fn commitOf(app: *const Window, sha: []const u8) ?t.CommitInfo {
        const h = &app.history;
        return h.commits.of(sha) orelse h.branch_commits.of(sha) orelse h.ahead.of(sha) orelse h.behind.of(sha);
    }

    // ---- the branch the sidebar selected ----
    // docs/adr/index.md#0215

    /// The branch whose history is shown, local or a remote's; null for History.
    pub fn shownBranch(app: *const Window) ?BranchOf {
        return .{ .branch = app.history.branch.get() orelse return null, .remote = app.history.remote.get() };
    }

    /// The local branch whose history is shown; null for History and for a remote's branch.
    pub fn shownLocal(app: *const Window) ?[]const u8 {
        const shown = app.shownBranch() orelse return null;
        return if (shown.remote == null) shown.branch else null;
    }

    /// The history shows a branch that is not checked out, which a remote's branch never is.
    pub fn showsOther(app: *const Window) bool {
        const shown = app.shownBranch() orelse return false;
        return shown.remote != null or !eql(shown.branch, app.st().branch);
    }

    /// The local branch the history is of: the branch shown, else the current one, in a
    /// comparison too; null for a remote's branch. Commits dropped on its row stay where they are,
    /// those of the compared branch among them, as GitHub Desktop's drop on the current branch.
    pub fn listedBranch(app: *const Window) ?[]const u8 {
        const shown = app.shownBranch() orelse return app.st().branch;
        return if (shown.remote == null) shown.branch else null;
    }

    /// The branch the history shows is `shown`, whose history is asked for: none of its commits
    /// is loaded yet. A comparison shown ends, and so does a move of commits by the keyboard.
    pub fn showBranch(app: *Window, shown: BranchOf) void {
        app.history.branch.set(app.gpa, shown.branch);
        app.history.remote.setMaybe(app.gpa, shown.remote);
        app.history.branch_commits.clear();
        app.history.branch_total = 0;
        app.clearComparison();
        app.endMove();
        app.history.consistent();
    }

    /// The history shows no branch the sidebar selected: History is selected.
    pub fn showHistory(app: *Window) void {
        app.history.branch.clear();
        app.history.remote.clear();
        app.history.branch_commits.clear();
        app.history.branch_total = 0;
    }

    /// The branch selected: the one of the open BranchContextMenu or RemoteBranchContextMenu, else
    /// the one the history shows.
    pub fn selectedBranch(app: *const Window) ?BranchOf {
        if (app.menu_branch.get()) |branch| return .{ .branch = branch };
        if (app.menu_remote_branch.get()) |of| return .{ .branch = of.branch, .remote = of.remote };
        return app.shownBranch();
    }

    /// What a checkout goes to: the branch `picked` in the UI, local or a remote's, the one
    /// Op.CreateBranch just created, which continues with the checkout, or the one the history
    /// shows, which Branch › Check Out names; else the current one. It points into the model.
    pub fn checkoutOf(app: *const Window, picked: t.CheckoutParams) t.SwitchRequest {
        if (picked.branch) |branch| return app.switchTo(.{ .branch = branch, .remote = picked.remote });
        if (app.created_branch.get()) |created| return .{ .branch = created };
        if (app.shownBranch()) |shown| return app.switchTo(shown);
        return .{ .branch = app.st().branch };
    }

    /// The switch that checks out `target`: a local branch itself; of a remote's, the local branch
    /// the status says tracks it, or one of its name made from it and tracking it (ADR 0215).
    fn switchTo(app: *const Window, target: BranchOf) t.SwitchRequest {
        const remote = target.remote orelse return .{ .branch = target.branch };
        if (app.remoteBranchOf(remote, target.branch)) |known| if (known.trackedBy) |local| return .{ .branch = local };
        return .{ .branch = target.branch, .track = .{ .remote = remote, .branch = target.branch } };
    }

    /// The branch `branch` of the remote `remote`, as the status lists it; null where it doesn't.
    pub fn remoteBranchOf(app: *const Window, remote: []const u8, branch: []const u8) ?t.RemoteBranchInfo {
        for (app.st().remoteBranches) |known| {
            if (eql(known.remote, remote) and eql(known.branch, branch)) return known;
        }
        return null;
    }

    /// The full ref of the branch the history shows, which its pages are read by.
    pub fn shownRef(app: *const Window, a: Allocator) ?[]const u8 {
        return (app.shownBranch() orelse return null).ref(a);
    }

    /// Whether the commit `sha` is loaded or of the comparison shown, and is HEAD.
    pub fn commitIsHead(app: *const Window, sha: []const u8) bool {
        const commits = app.st().commits;
        if (commits.len == 0 or !eql(commits[0].sha, sha)) return false;
        return app.commitOf(sha) != null;
    }

    /// The working tree the calls act on: the worktree open in the current repository, or its own
    /// folder (docs/adr/index.md#0115).
    pub fn workTree(app: *const Window) ?[]const u8 {
        return app.worktree.get() orelse app.current.get();
    }

    /// The worktree the repository `repository` has open in place of its own folder, if any.
    pub fn openWorktreeOf(app: *const Window, repository: []const u8) ?[]const u8 {
        for (app.shared.open_worktrees.get() orelse &.{}) |open| {
            if (eql(open.repository, repository)) return open.worktree;
        }
        return null;
    }

    /// Whether the worktree at `path` can be removed: one the status lists, linked, and not the
    /// one that is open. git removes neither the main worktree nor the one it runs in.
    pub fn worktreeRemovable(app: *const Window, path: []const u8) bool {
        if (app.workTree()) |open| if (eql(open, path)) return false;
        for (app.st().worktrees) |listed| if (eql(listed.path, path)) return !listed.main;
        return false;
    }

    /// Whether the commits loaded and those of each side of the comparison are found where they are,
    /// and each list counts its commits before the first merge as they are.
    pub fn commitListsAgree(app: *const Window) bool {
        const h = &app.history;
        return h.commits.agrees() and h.branch_commits.agrees() and h.ahead.agrees() and h.behind.agrees();
    }

    /// The place of the commit `sha` among the loaded commits, HEAD's being 0; null if it is not
    /// loaded.
    pub fn commitIndex(app: *const Window, sha: []const u8) ?usize {
        return app.history.commits.placeOf(sha);
    }

    /// How many of the loaded commits, from HEAD, a reorder or a squash can write again: those
    /// newer than the newest merge
    /// (docs/adr/index.md#0108).
    pub fn rewritableCount(app: *const Window) usize {
        return app.history.commits.before_merge;
    }

    /// Whether a reorder or a squash can write the commit `sha` again: it is loaded, among the
    /// first `rewritableCount`.
    pub fn rewritable(app: *const Window, sha: []const u8) bool {
        return (app.commitIndex(sha) orelse return false) < app.rewritableCount();
    }

    // ---- commits moved by the keyboard ----
    // docs/adr/index.md#0184

    /// The commits moved by the keyboard, newest first; null while no move goes on.
    pub fn moved(app: *const Window) ?[]const []const u8 {
        return app.history.moving.get();
    }

    /// The commits `commit.reorder` moves from the menu of the commit `sha`, newest first: the
    /// commits selected, where it is one of them and each can be written again, as a drag takes
    /// them; else that commit.
    pub fn reorderedWith(app: *const Window, a: Allocator, sha: []const u8) []const []const u8 {
        const picked = app.selection.commits.get() orelse &.{};
        const all_rewritable = for (picked) |one| {
            if (!app.rewritable(one)) break false;
        } else true;
        if (!forms.contains(picked, sha) or !all_rewritable) return must(a.dupe([]const u8, &.{sha}));
        var out: std.ArrayList([]const u8) = .empty;
        for (app.loadedCommits()[0..app.rewritableCount()]) |commit| {
            if (forms.contains(picked, commit.sha)) must(out.append(a, commit.sha));
        }
        return out.items;
    }

    /// Starts moving the commits `commit.reorder` moves from the menu of the commit `sha`: the
    /// place is where they are, just over the newest of them.
    pub fn beginMove(app: *Window, sha: []const u8) void {
        if (!app.rewritable(sha)) return;
        var arena: ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const shas = app.reorderedWith(arena.allocator(), sha);
        // The commits moved are some, the newest of them first, each one a reorder can write again.
        assert(shas.len != 0 and app.rewritable(shas[0]));
        app.history.moving.set(app.gpa, shas);
        app.history.place = app.commitIndex(shas[0]).?;
        assert(app.history.place < app.rewritableCount());
        app.history.consistent();
    }

    /// No commits are moved by the keyboard.
    pub fn endMove(app: *Window) void {
        app.history.moving.clear();
        app.history.place = 0;
    }

    /// The place can go one row towards the newest commit.
    pub fn placeUp(app: *const Window) bool {
        return app.moved() != null and app.history.place > 0;
    }

    /// The place can go one row towards the oldest commit: it stays under rows of the commits that
    /// can be written again, and reaches the place under the oldest of them, the last loaded one
    /// where none is a merge.
    pub fn placeDown(app: *const Window) bool {
        return app.moved() != null and app.history.place < app.rewritableCount();
    }

    /// The place goes one row towards the newest commit (`up`) or the oldest, as far as it can.
    pub fn movePlace(app: *Window, up: bool) void {
        const was = app.history.place;
        if (up and app.placeUp()) app.history.place -= 1;
        if (!up and app.placeDown()) app.history.place += 1;
        // One row at most, the way asked for, and none while no move goes on.
        const now = app.history.place;
        assert(if (up) now <= was and was - now <= 1 else now >= was and now - was <= 1);
        app.history.consistent();
    }

    /// The commit the place is right before, the one of the row above it, as a drop into the list
    /// names it: null at the newest end, and while no move goes on.
    pub fn placeBefore(app: *const Window) ?[]const u8 {
        if (app.moved() == null or app.history.place == 0) return null;
        const loaded = app.loadedCommits();
        // The place is under a row of the commits loaded (`HistoryModel.consistent`).
        assert(app.history.place <= loaded.len);
        return loaded[app.history.place - 1].sha;
    }

    /// The place is next to one of the commits moved, just over or just under its row: a drop
    /// there moves nothing, as a drag's drop next to itself.
    pub fn placeByMoved(app: *const Window) bool {
        const shas = app.moved() orelse return false;
        const loaded = app.loadedCommits();
        const place = app.history.place;
        // The place is under a row of the commits loaded (`HistoryModel.consistent`).
        assert(place <= loaded.len);
        if (place < loaded.len and forms.contains(shas, loaded[place].sha)) return true;
        return place > 0 and forms.contains(shas, loaded[place - 1].sha);
    }

    /// The read of the diff `extent` names, hiding white space as the diff settings say now.
    pub fn diffRequest(app: *const Window, extent: t.DiffExtent) t.DiffRequest {
        return .{ .extent = extent, .hideWhitespace = app.shared.hide_whitespace };
    }

    /// The hunks of the diff that is shown.
    pub fn shownHunks(app: *const Window) []const t.DiffHunk {
        return if (app.selection.diff.get()) |diff| diff.hunks else &.{};
    }

    pub fn isExcluded(app: *const Window, path: []const u8) bool {
        return app.excluded_index.contains(path);
    }

    /// Whether the working tree has a change of the file at `path`.
    pub fn isChanged(app: *const Window, path: []const u8) bool {
        return app.changed_index.contains(path);
    }

    /// Leaves the files of `paths` out of the next commit, and no others.
    pub fn setExcluded(app: *Window, paths: []const []const u8) void {
        app.excluded.set(app.gpa, paths);
        app.excluded_index.reset(app.gpa, app.excluded.get().?);
    }

    /// The next commit includes every changed file, whole.
    pub fn clearExcluded(app: *Window) void {
        app.excluded.clear();
        app.excluded_index.clear();
        app.partial.clear();
    }

    /// The next commit leaves out every file it includes some lines of, and the others as it did.
    pub fn leavePartialOut(app: *Window) void {
        const partly = app.partialFiles();
        if (partly.len == 0) return;
        var out: std.ArrayList([]const u8) = .empty;
        defer out.deinit(app.gpa);
        must(out.appendSlice(app.gpa, app.excluded.get() orelse &.{}));
        for (partly) |file| must(out.append(app.gpa, file.path));
        // `setExcluded` copies the paths before the partial files that hold some of them go.
        app.setExcluded(out.items);
        app.partial.clear();
    }

    /// The files the next commit includes some lines of and not others.
    pub fn partialFiles(app: *const Window) []const lines.PartialFile {
        return app.partial.get() orelse &.{};
    }

    /// The lines the next commit includes of the file at `path`, if it includes some and not others.
    pub fn partialOf(app: *const Window, path: []const u8) ?lines.PartialFile {
        for (app.partialFiles()) |file| if (eql(file.path, path)) return file;
        return null;
    }

    /// The files of `partial` but the one at `path`, which is `file` if it is not null.
    pub fn setPartial(app: *Window, path: []const u8, file: ?lines.PartialFile) void {
        var rest: std.ArrayList(lines.PartialFile) = .empty;
        defer rest.deinit(app.gpa);
        for (app.partial.get() orelse &.{}) |held| if (!eql(held.path, path)) must(rest.append(app.gpa, held));
        if (file) |f| {
            // The file is the one at `path`, with a pick for each line of its hunks, and the next
            // commit doesn't leave it out.
            assert(eql(f.path, path));
            assert(f.picks.len == lines.lineCount(f.hunks));
            assert(!app.isExcluded(path));
            must(rest.append(app.gpa, f));
        }
        app.partial.set(app.gpa, rest.items);
    }

    /// How much of the changes of the file at `path` the next commit includes.
    pub fn inclusionOf(app: *const Window, path: []const u8) t.Inclusion {
        if (app.isExcluded(path)) return .none;
        return if (app.partialOf(path) != null) .some else .all;
    }

    /// Whether lines of the changed file at `path` can be picked one by one: one that is new or
    /// modified and not conflicted, while no operation waits, whose index holds its result
    /// (docs/adr/index.md#0112).
    pub fn linesOfFileCanBePicked(app: *const Window, path: []const u8) bool {
        const s = app.st();
        if (s.operation != null or s.conflicted(path)) return false;
        for (s.changes) |change| if (eql(change.path, path)) return change.kind != .deleted;
        return false;
    }

    /// The diff of a change shown in the changes view, if its lines can be picked: it has
    /// changed lines, its file can have lines picked, white space is shown and the diff was read
    /// so, and its lines are UTF-8: a patch of a line whose bytes were replaced doesn't apply
    /// (ADR 0150).
    pub fn selectableDiff(app: *const Window) ?t.LoadedDiff {
        const diff = app.shownDiffOf(.working) orelse return null;
        if (app.shared.hide_whitespace or app.selection.diff_hid_whitespace) return null;
        if (diff.content != .text or diff.notUtf8) return null;
        const path = app.selection.file.get() orelse return null;
        if (!app.linesOfFileCanBePicked(path)) return null;
        for (diff.hunks) |hunk| for (hunk.lines) |line| if (lines.isChange(line)) return diff;
        return null;
    }

    /// Whether the next commit includes each line of the diff of a change that is shown, in the
    /// order of its lines; null while none is shown.
    pub fn shownPicks(app: *const Window, a: Allocator) ?[]const bool {
        const diff = app.shownDiffOf(.working) orelse return null;
        const path = app.selection.file.get() orelse return null;
        return app.picksOf(a, path, diff.hunks);
    }

    /// Whether the next commit includes each line of `hunks`, the diff of the file at `path`.
    pub fn picksOf(app: *const Window, a: Allocator, path: []const u8, hunks: []const t.DiffHunk) []bool {
        const picks = picks: {
            if (app.partialOf(path)) |file| {
                if (lines.lineCount(file.hunks) == lines.lineCount(hunks)) break :picks must(a.dupe(bool, file.picks));
                break :picks lines.rekeyed(a, file, hunks);
            }
            break :picks lines.filled(a, hunks, !app.isExcluded(path));
        };
        // A pick for each line of the hunks, whichever way it was made.
        assert(picks.len == lines.lineCount(hunks));
        return picks;
    }

    /// The next commit includes the lines `picks` picks of `hunks`, the diff of the file at `path`
    /// as it was read last: all of them, none, or some, with `default` for a changed line a diff
    /// read again brings.
    pub fn pickLines(
        app: *Window,
        path: []const u8,
        hunks: []const t.DiffHunk,
        picks: []const bool,
        default: bool,
    ) void {
        assert(picks.len == lines.lineCount(hunks));
        var arena: ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const all = lines.inclusionOfAll(arena.allocator(), hunks, picks);
        // The file is included as its picks say, once they are kept.
        defer assert(app.inclusionOf(path) == all);
        var others: std.ArrayList([]const u8) = .empty;
        defer others.deinit(app.gpa);
        for (app.excluded.get() orelse &.{}) |other| if (!eql(other, path)) must(others.append(app.gpa, other));
        if (all == .none) must(others.append(app.gpa, path));
        app.setExcluded(others.items);
        app.setPartial(path, if (all == .some) .{
            .path = path,
            .hunks = hunks,
            .picks = picks,
            .default = default,
        } else null);
    }

    /// How many changed files the next commit includes.
    pub fn includedCount(app: *const Window) usize {
        var n: usize = 0;
        for (app.st().changes) |change| n += @intFromBool(!app.isExcluded(change.path));
        return n;
    }

    // ---- the filter of the changed files (docs/adr/index.md#0153) ----

    /// The text of the filter, empty for none.
    pub fn filterText(app: *const Window) []const u8 {
        return app.filter.text.get() orelse "";
    }

    /// Whether `option` holds for the changed file `change`, whatever the filter. The options of
    /// a kind read the kind a person sees.
    pub fn optionHolds(app: *const Window, option: t.FilterOption, change: t.Change) bool {
        return switch (option) {
            .included => app.inclusionOf(change.path) != .none,
            .excluded => app.inclusionOf(change.path) == .none,
            .new => change.kind.seen() == .new,
            .modified => change.kind.seen() == .modified,
            .deleted => change.kind.seen() == .deleted,
        };
    }

    /// Whether the changed file `change` shows. A conflicted file always does. Else it passes each
    /// kind of options, `included` and `excluded` one and `new`, `modified` and `deleted` the
    /// other, when none of the kind's options is on or one that is holds for it, and holds the
    /// text anywhere in its path, whatever the case of its letters.
    pub fn shows(app: *const Window, change: t.Change) bool {
        if (app.st().conflicted(change.path)) return true;
        const kinds = [_][]const t.FilterOption{ &.{ .included, .excluded }, &.{ .new, .modified, .deleted } };
        for (kinds) |kind| {
            var on = false;
            var holds = false;
            for (kind) |option| if (app.filter.options.contains(option)) {
                on = true;
                holds = holds or app.optionHolds(option, change);
            };
            if (on and !holds) return false;
        }
        const text = app.filterText();
        return text.len == 0 or std.ascii.findIgnoreCase(change.path, text) != null;
    }

    /// Whether the changed file at `path` is one the filter hides.
    pub fn hides(app: *const Window, path: []const u8) bool {
        for (app.st().changes) |change| if (eql(change.path, path)) return !app.shows(change);
        return false;
    }

    /// The changed files that show, in the order of the status.
    pub fn shownChanges(app: *const Window, a: Allocator) []const t.Change {
        var out: std.ArrayList(t.Change) = .empty;
        for (app.st().changes) |change| if (app.shows(change)) must(out.append(a, change));
        return out.items;
    }

    /// What the filter hides, as the conditions read it.
    pub fn filterState(app: *const Window) t.Filter {
        var shown: usize = 0;
        var hides_included = false;
        for (app.st().changes) |change| {
            if (app.shows(change)) {
                shown += 1;
            } else if (app.inclusionOf(change.path) != .none) hides_included = true;
        }
        return .{
            .optionOn = app.filter.options.count() != 0,
            .hidesEveryFile = app.st().changes.len != 0 and shown == 0,
            .hidesIncluded = hides_included,
        };
    }

    /// A file of the working tree selected that the filter hides is selected no more, and the diff
    /// shows none.
    pub fn dropHiddenSelection(app: *Window) void {
        if (app.selection.file_of != .working) return;
        const path = app.selection.file.get() orelse return;
        if (app.hides(path)) app.clearFileSelection();
    }

    /// What a repository is called in the UI: its alias, or the last part of its path.
    pub fn repositoryName(app: *const Window, path: []const u8) []const u8 {
        return app.aliasOf(path) orelse forms.lastPart(path);
    }

    /// The alias of the repository at `path`; null where it has none.
    pub fn aliasOf(app: *const Window, path: []const u8) ?[]const u8 {
        for (app.shared.aliases.get() orelse &.{}) |alias| if (eql(alias.repository, path)) return alias.alias;
        return null;
    }

    pub fn remoteStatus(app: *const Window, running: []const Running) t.RemoteStatus {
        if (app.remoteCall(running) != null) return .busy;
        const s = app.st();
        if (!s.remote) return .noRemote;
        if (!forms.contains(s.published, s.branch)) return .unpublishedBranch;
        const ahead = s.ahead > 0 or s.unpushedTags > 0;
        if (ahead and s.behind > 0) return .diverged;
        return if (ahead) .ahead else if (s.behind > 0) .behind else .upToDate;
    }

    /// What the remote's button does once no call of the remote runs: the way
    /// `RemoteAction.Route` takes by the status of the remote then.
    pub fn remoteAction(app: *const Window) t.RemoteAction {
        return switch (app.remoteStatus(&.{})) {
            .noRemote => .addRemote,
            .unpublishedBranch => .publish,
            .ahead => .push,
            .behind, .diverged => .pull,
            .upToDate, .busy => .fetch,
        };
    }

    /// The call of the remote that runs, if one does: `remoteStatus` is `busy` while it runs.
    pub fn remoteCall(_: *const Window, running: []const Running) ?M.Operation {
        for (running) |*request| if (isRemoteCall(request)) return request.op;
        return null;
    }

    fn facts(app: *const Window) forms.Facts {
        const s = app.st();
        return .{
            .branch = s.branch,
            .branches = s.branches,
            .shown = if (app.showsOther()) app.shownLocal() else null,
            .showsRemote = if (app.shownBranch()) |shown| shown.remote != null else false,
            .repositories = app.repositoryList(),
            .commits = app.loadedCommits(),
            .worktrees = s.worktrees,
            .remoteUrl = if (app.repository_settings.get()) |read| read.remoteUrl else null,
            .programs = app.shared.programs.get() orelse t.Programs{},
            .settings = app.shared.settings,
            .counts = s.branchCounts,
        };
    }

    // ---- hooks: the sources ----

    /// The request of each source of the window, while its condition holds there, each a source
    /// of one run: the interval of the fetch, and the folder of the working tree open, which
    /// `Folder.Watch` watches, none while none is open; another working tree opened is another
    /// run (docs/adr/index.md#0157,
    /// docs/adr/index.md#0204).
    pub fn sourceOf(app: *const Window, comptime source: M.Source) M.SourceRequestsOf(source) {
        return switch (source) {
            .@"Fetch.Due" => auto_fetch_every,
            .@"Clock.Minute" => minute,
            .@"Folder.Watch" => .{ .path = app.workTree() orelse return null },
        };
    }

    // ---- the live state of the window ----

    /// The live state of the window, as the conditions read it with `.window(…)`. `running` are
    /// the calls of the window.
    pub fn windowState(app: *const Window, running: []const Running) t.WindowState {
        const s = app.st();
        const acts_on = app.menu_branch.get() orelse s.branch;
        return .{
            .repositoryOpen = app.workTree() != null,
            .aliases = .{ .open = app.current.get(), .held = app.shared.aliases.get() orelse &.{} },
            .made = app.made,
            .createsKnown = if (app.forms.get(.CreateRepositoryDialog)) |values|
                forms.createsKnown(app.repositoryList(), values)
            else
                false,
            .missing = app.missing,
            .repo = .{
                .remoteStatus = app.remoteStatus(running),
                .hasChanges = s.changes.len != 0,
                .hasTrackedChanges = for (s.changes) |change| {
                    if (change.kind != .untracked) break true;
                } else false,
                .hasIncludedChanges = app.includedCount() != 0,
                .allowEmptyCommit = app.commit_options.contains(.allowEmpty),
                .amending = app.amending(),
                .canUndoCommit = app.canUndoCommit(),
                .hasStash = s.stash,
                .onBranch = !eql(s.branch, t.detached_head) and s.commits.len != 0,
                .pullRebases = s.pullRebases,
                .branchIsDefault = eql(s.branch, s.defaultBranch),
                .actsOnDefaultBranch = eql(acts_on, s.defaultBranch),
                .selectedIsCurrent = if (app.selectedBranch()) |selected|
                    selected.remote == null and eql(selected.branch, s.branch)
                else
                    null,
                .branchPublished = forms.contains(s.published, s.branch),
                .hasRemote = s.remote,
                .operation = s.operation,
                .editing = s.editing,
                .patchNotApplied = s.patchNotApplied,
                .conflictedFiles = @intCast(s.conflicts.len),
                .statusUnread = app.status_unread,
            },
            .selection = .{
                .file = app.selection.file.get(),
                .commits = app.selectedCount(),
                .commitsRewritable = app.selectedRewritable(),
                .diffOf = app.diffShownOf(),
                .diffCanExpand = app.diffShownOf() != null and app.selection.diff_can_expand,
                .diffExpandedWhole = app.diffShownOf() != null and if (app.selection.asked.get()) |asked|
                    asked.extent == .wholeFile
                else
                    false,
                .diffTextSelected = app.diffShownOf() != null and if (app.selection.diff_text) |text|
                    !diffs.isEmpty(text)
                else
                    false,
                .diffSelectable = app.selectableDiff() != null,
                .diffOfOneCommit = app.diffShownOf() == .commit and
                    if (app.selection.commits.get()) |shas| shas.len == 1 else false,
            },
            .filter = app.filterState(),
            .history = .{
                .comparing = app.history.comparing,
                // While a comparison is shown, the list holds its commits: there is no page to load;
                // while the first page of a branch loads, its history is not known yet.
                .hasMore = !app.history.comparing and app.pagedList().get() != null and
                    app.pagedList().get().?.len < app.pagedTotal(),
                .showsOther = app.showsOther(),
                .showsBranch = app.shownBranch() != null,
                .branch = app.listedBranch(),
                .compareBehind = app.history.comparing and app.history.behind.get() != null and
                    app.history.behind.get().?.len != 0,
                .mergeStrategy = app.merge_strategy,
                .moving = app.moved() != null,
                .placeUp = app.placeUp(),
                .placeDown = app.placeDown(),
                .placeByMoved = app.placeByMoved(),
            },
        };
    }

    /// What the model says of the commit or the worktree the top view names, or a route's context
    /// names, as the conditions
    /// read it (docs/adr/index.md#0196).
    /// A commit is found by its sha in the index of each list, as `commitOf` finds it.
    pub fn project(
        app: *const Window,
        comptime projection: M.Projection,
        argument: M.ArgumentOf(projection),
    ) M.AnswerOf(projection) {
        return switch (projection) {
            .commitPushed => if (app.commitOf(argument)) |commit| commit.pushed else false,
            .commitTagged => if (app.commitOf(argument)) |commit| commit.tags.len != 0 else false,
            .commitIsHead => app.commitIsHead(argument),
            .commitRewritable => app.rewritable(argument),
            .worktreeRemovable => app.worktreeRemovable(argument),
            .worktreeIsOpen => if (app.workTree()) |open| eql(open, argument) else false,
            // The app core answers it of every window (`App.project`).
            .repositoryElsewhere => comptime unreachable,
        };
    }

    /// What an action is given where `view` takes it, with the view's params: the menu bar's
    /// items, the file or the one commit selected, which their menus hold as their params; Create
    /// Branch from Commit… of a commit's menu, its commit as the start; and the dialog that creates
    /// a repository, opened from the one that adds one, where that one's path says to start
    /// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
    pub fn given(
        app: *const Window,
        comptime view: ?M.View,
        comptime action: M.Action,
        params: M.GivenParamsOf(view),
    ) M.GivenOf(view, action) {
        // No action of the app is given anything.
        return switch (view.?) {
            .ChangesView => .{ .path = app.selectedChangedFile() },
            .HistoryView => switch (action) {
                .@"file.reveal",
                .@"file.openInEditor",
                .@"file.openDefault",
                .@"file.copyPath",
                .@"file.copyRelativePath",
                => .{ .path = app.selectedCommitFile() },
                .@"commit.createBranch" => .{ .sha = app.selectedCommit(), .startPoint = app.selectedCommit() },
                else => .{ .sha = app.selectedCommit() },
            },
            .CommitContextMenu => .{ .startPoint = params.sha },
            // The path typed so far: its last part is the name, the folder around it the path.
            .AddLocalRepositoryDialog => at: {
                const values = app.forms.get(.AddLocalRepositoryDialog) orelse break :at .{};
                const path = forms.trimmed(values.path);
                if (path.len == 0) break :at .{};
                break :at .{ .name = forms.lastPart(path), .path = forms.folderOf(path) };
            },
            else => comptime unreachable,
        };
    }

    // ---- hooks: forms ----

    /// Field edits from the shell: each field an edit sends is touched. The steps of a call edit
    /// the forms too, through the store, which touches nothing.
    pub fn edit(app: *Window, comptime form: M.Form, _: M.WindowRef, fields: M.FieldsOf(form)) void {
        app.forms.edit(form, fields);
        const touched = app.touched.getPtr(form);
        inline for (@typeInfo(M.FieldsOf(form)).@"struct".field_names, 0..) |name, i| {
            if (@field(fields, name) != null) touched.set(i);
        }
    }

    /// The fields of `form` are as the core set them: none is touched.
    pub fn untouch(app: *Window, comptime form: M.Form) void {
        app.touched.set(form, .empty);
    }

    /// A submit of `form` was refused because it is not valid: every field counts as touched, so
    /// every error shows, until the form closes or the core sets it
    /// (docs/adr/index.md#0126).
    pub fn onRefused(app: *Window, comptime form: M.Form, _: M.WindowRef) void {
        app.touchAll(form);
    }

    /// Every field of `form` counts as touched.
    fn touchAll(app: *Window, form: M.Form) void {
        app.touched.set(form, .full);
    }

    /// The values of `form` as the model holds them, checked against the
    /// model as it is now. The runtime asks for the form of the top view,
    /// which is open. A field that is empty and untouched is quiet: it says
    /// nothing yet, and the form is still not valid; so is the branch of a
    /// merge or a rebase that brings nothing, which the status line words.
    pub fn validate(app: *const Window, a: Allocator, comptime form: M.Form, _: M.WindowRef) Rt.Checked(form) {
        const values = app.forms.get(form) orelse uim.FormStore(M).initial(form);
        const known = app.facts();
        var checked = forms.validate(a, form, known, values);
        forms.quietUntouched(form, &checked, app.touched.get(form));
        forms.quietBringsNothing(form, known, &checked);
        return checked;
    }

    /// The form a call of `op` submits: the one its action submitted, `submitted`, or the one a
    /// confirmation in between leaves under it. Null for a call that submits none.
    fn submits(comptime op: M.Operation, submitted: ?M.Form) ?M.Form {
        return submitted orelse switch (op) {
            // A commit confirmed in a dialog is still made from the commit message,
            // and a rebase confirmed in one onto the base its dialog holds.
            .@"Op.Commit", .@"Op.AmendCommit" => .CommitMessageForm,
            .@"Op.Rebase", .@"Op.StashAndRebase" => .RebaseDialog,
            // A squash confirmed in a dialog, with the message its dialog holds.
            .@"Op.StashAndSquash" => .SquashDialog,
            else => null,
        };
    }

    /// Checks the form the call of `op` submits again, as the request is
    /// built (ADR 0005). The error to fail with, if it is not valid.
    fn recheck(app: *const Window, a: Allocator, comptime op: M.Operation, submitted: ?M.Form) ?OpError {
        const form = submits(op, submitted) orelse return null;
        switch (form) {
            inline else => |f| {
                const values = app.forms.get(f) orelse return null;
                const checked = forms.validate(a, f, app.facts(), values);
                if (checked.valid()) return null;
                return .{ .name = .@"Form.Invalid", .cause = forms.errorText(a, checked.errors) };
            },
        }
    }

    pub fn onOpen(app: *Window, comptime view: M.View, _: M.WindowRef, params: M.ViewParamsOf(view)) void {
        // The commit message outlives its view: it opens with the app core.
        if (comptime M.formOf(view)) |form| if (form != .CommitMessageForm) {
            app.forms.openFor(view, params);
            app.untouch(form);
        };
        // A confirmation opens with its box "Do not show this message again" clear.
        if (comptime M.ViewModelOf(view) == t.ConfirmModel) app.dont_show_again = false;
        const shared = app.shared;
        switch (view) {
            // What the model knows: the identity from git's config, loaded at start.
            .WelcomeConfigureGit => if (shared.identity.get()) |identity| {
                app.forms.edit(.WelcomeConfigureGit, .{ .name = identity.name, .email = identity.email });
            },
            // The settings the core keeps, the identity (ADR 0119), and the branch a new repository
            // starts on, with what waits to be saved over them (ADR 0260).
            .AppSettingsDialog => app.forms.edit(.AppSettingsDialog, shared.appliedFields()),
            // What the repository has, as it was read just before (ADR 0121).
            .RepositorySettingsDialog => if (app.repository_settings.get()) |read| {
                const local = read.identity;
                app.forms.edit(.RepositorySettingsDialog, .{
                    .remoteUrl = read.remoteUrl orelse "",
                    .ignored = read.ignored,
                    .gitConfig = if (local != null) .local else .global,
                    .name = if (local) |who| who.name else if (shared.identity.get()) |who| who.name else "",
                    .email = if (local) |who| who.email else if (shared.identity.get()) |who| who.email else "",
                });
            },
            // What a dialog that makes or adds a repository made is not made yet. The dialog that
            // creates one, opened by the one that adds one, starts where its params say, which
            // fill its fields of their names (`given`).
            .CreateRepositoryDialog, .AddLocalRepositoryDialog, .CloneRepositoryDialog => app.made = false,
            // The alias the repository open has; else the field stays empty
            // (docs/adr/index.md#0172).
            .CreateAliasDialog => if (app.current.get()) |repository| {
                app.forms.edit(.CreateAliasDialog, .{ .alias = app.aliasOf(repository) });
            },
            // GitHub Desktop's message, from the commits squashed: the one dropped on and the others
            // loaded, newest first, as the history lists them.
            .SquashDialog => if (params.dropTarget) |target| if (target == .commit) {
                const onto = target.commit.sha;
                if (app.commitOf(onto)) |into| {
                    var arena: std.heap.ArenaAllocator = .init(app.gpa);
                    defer arena.deinit();
                    const a = arena.allocator();
                    var others: std.ArrayList(t.CommitInfo) = .empty;
                    const shas = params.shas orelse &.{};
                    for (app.loadedCommits()) |commit| {
                        if (!forms.contains(shas, commit.sha) or eql(commit.sha, onto)) continue;
                        must(others.append(a, commit));
                    }
                    app.forms.edit(.SquashDialog, forms.squashMessage(a, into, others.items));
                }
            },
            .BranchContextMenu => app.menu_branch.set(app.gpa, params.branch),
            .RemoteBranchContextMenu => app.menu_remote_branch.set(app.gpa, params),
            .SwitchBranchDialog => app.switch_asked = true,
            else => {},
        }
        // A view with a form opens with its form open, none of its fields touched.
        if (comptime M.formOf(view)) |form| if (form != .CommitMessageForm) {
            assert(app.forms.get(form) != null and app.touched.get(form).count() == 0);
        };
        app.consistent();
    }

    pub fn onClose(app: *Window, comptime view: M.View, _: M.WindowRef, params: M.ViewParamsOf(view)) void {
        if (comptime M.formOf(view)) |form| {
            if (form != .CommitMessageForm) {
                app.forms.close(form);
                app.untouch(form);
            }
        }
        switch (view) {
            .BranchContextMenu => app.menu_branch.clear(),
            .RemoteBranchContextMenu => app.menu_remote_branch.clear(),
            // The checkout it asked about is over, or was cancelled.
            .SwitchBranchDialog => {
                app.created_branch.clear();
                app.switch_asked = false;
            },
            // The checkout it asked about, alone, is over or was cancelled; over the switch's
            // question, that one asks again (ADR 0247).
            .ConfirmOverwriteStashDialog => if (params.stashFor == .checkout and !app.switch_asked) {
                app.created_branch.clear();
            },
            // A reorder by the keyboard it asked about runs, or was cancelled: the move ends
            // (docs/adr/index.md#0210).
            .StashBeforeRebaseDialog => switch (params.stashFor) {
                .reorder => if (params.dropTarget == null) app.endMove(),
                // The pull it asked about runs, or was cancelled.
                .pullMerge => app.pull_in_the_way.clear(),
                else => {},
            },
            else => {},
        }
        // A view with a form closes with its form, but for the commit message, which stays open.
        if (comptime M.formOf(view)) |form| if (form != .CommitMessageForm) {
            assert(app.forms.get(form) == null);
        };
        app.consistent();
    }

    // ---- hooks: a call's request, and what it acts on ----

    /// The request of a call, made from the model, which stays as it is: what a
    /// call changes when it starts, its first step changes (ADR 0079).
    pub fn prepare(app: *const Window, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) Rt.Prepared(op) {
        if (check.problem(call.action) orelse check.problem(call.params)) |why|
            return .{ .fail = .{ .name = .@"Input.Invalid", .cause = why } };
        if (app.recheck(a, op, call.form)) |invalid| return .{ .fail = invalid };
        return requests.build(a, op, app, call);
    }

    /// A call acts on the working tree that was open when it was made, if
    /// any: the current repository's, or the worktree open in it. One that
    /// opens, makes or forgets a repository acts on that one, one that opens a
    /// worktree on that worktree, and one that reads or writes git's global
    /// config on that config.
    pub fn subject(app: *const Window, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) t.Subject {
        const named: ?[]const u8 = switch (op) {
            .@"Op.LoadAppState", .@"Op.CompleteWelcome", .@"Op.SaveSettings" => return .{ .globalConfig = true },
            .@"Op.SwitchRepository", .@"Op.RemoveRepository" => call.request.?.repository,
            .@"Op.OpenWindow" => call.params.repository,
            .@"Op.SwitchWorktree" => call.request.?.worktree orelse call.request.?.repository,
            .@"Op.AddLocalRepository", .@"Op.CreateRepository", .@"Op.CloneRepository" => call.request.?.path,
            else => app.workTree(),
        };
        return .{ .repository = if (named) |path| must(a.dupe(u8, path)) else null };
    }

    // ---- hooks: the steps of a call ----

    /// True if the outcome of a step of `op` says nothing about what is shown
    /// now: the call was made for a working tree that is no longer the one
    /// open. The operations that change the current repository or its open
    /// worktree, and those of git's global config, are exempt. `made_for` is
    /// the subject of the call.
    pub fn dropped(app: *const Window, comptime op: M.Operation, made_for: ?t.Subject) bool {
        const about = made_for orelse return false;
        if (comptime isRepositoryOp(op)) return false;
        if (about.globalConfig) return false;
        const current = app.workTree();
        const same = if (current) |c| (if (about.repository) |f| eql(c, f) else false) else about.repository == null;
        return !same;
    }

    /// Orders the steps of a call (app/steps.zig), and folds what each brought
    /// into the model (app/steps/folds.zig). A result that holds what its type can't rule
    /// out is refused with `Result.Invalid` (ADR 0038). What a call finds on
    /// the way it keeps in `call.kept`, which the runtime frees when the call ends.
    pub fn step(
        app: *Window,
        _: Allocator,
        comptime op: M.Operation,
        call: Rt.StepCall(op),
        last: ?M.Last(op),
    ) M.Next(op) {
        // What a call read for the window is its status until another call takes a step in it: a
        // command of one that ran since may have changed the repository, so the window reads it.
        if (comptime op != .@"Op.OpenWindow") if (last != null) app.handed.clear();
        const asked = steps.next(app, op, call, last);
        // A start that failed is said in the window it opens; one that loaded clears it.
        // The repository a window was opened for that opened none can't be found.
        if (comptime op == .@"Op.OpenWindow") switch (asked) {
            .done => {
                app.missing = call.params.repository != null and app.current.get() == null;
                app.opening = false;
            },
            .fail => app.opening = false,
            else => {},
        };
        if (op == .@"Op.LoadAppState") switch (asked) {
            .done => app.shared.start_failed = false,
            .fail => app.shared.start_failed = true,
            else => {},
        };
        if (asked == .done) {
            if (!app.dropped(op, call.subject)) {
                // It worked this time.
                if (app.notice.get()) |failure| if (failure.op == op) app.notice.clear();
                if (op == .@"Op.Fetch") app.fetch_failed.clear();
                folds.finished(app, op, call);
            }
        } else if (asked == .fail) {
            app.failed(op, call.read(), asked.fail);
            if (op == .@"Op.SaveSettings") app.settingsNotSaved();
        }
        // What the step changed may have hidden the file selected: a status, an inclusion, the
        // filter, or a file selected that it hides (ADR 0153).
        app.dropHiddenSelection();
        // What a call read for the window is let go of by the window's start, and by any call
        // that took a step after its first.
        if (op == .@"Op.OpenWindow" or last != null) assert(app.handed.get() == null);
        app.consistent();
        return asked;
    }

    /// An error no step saw: the slot was taken (`Busy`), a newer call replaced this one, or
    /// `prepare` failed it. A form `prepare` found not valid shows every error, as one the runtime
    /// refused does; another error of `prepare` leaves the model as it is.
    pub fn applyError(app: *Window, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
        switch (err.name) {
            .Busy, .Superseded => app.failed(op, call, err),
            .@"Form.Invalid" => if (submits(op, call.form)) |form| app.touchAll(form),
            else => {},
        }
        // A save of the settings that waited for its turn and ends with its window: what waited
        // is not saved. One a newer call replaced is saved by that one.
        if (op == .@"Op.SaveSettings" and err.name != .Superseded) app.settingsNotSaved();
        if (op == .@"Op.OpenWindow") app.opening = false;
    }

    /// A field of the settings applied, by `settings.apply`: its value waits to be saved where it
    /// is valid; one that is not shows its error and waits for nothing
    /// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
    pub fn applySetting(app: *Window, field: t.SettingsField) void {
        const values = app.forms.get(.AppSettingsDialog) orelse return;
        var arena: ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const checked = forms.validate(a, .AppSettingsDialog, app.facts(), values);
        // Left or changed, its error shows.
        app.touched.getPtr(.AppSettingsDialog).set(@backingInt(field));
        switch (field) {
            inline else => |f| {
                const name = @tagName(f);
                if (@field(checked.errors, name) != null) return;
                const value = @field(values, name) orelse return;
                // What git takes: the name and the email without the white space around them, the
                // branch as it will be saved.
                const normal = switch (f) {
                    .name, .email => forms.trimmed(value),
                    .defaultBranch => forms.sanitizeRef(a, value),
                    else => value,
                };
                app.shared.apply(f, normal);
                // A text field left shows what is saved of it: "my trunk" as my-trunk.
                if (comptime @TypeOf(value) == []const u8) if (!eql(normal, value)) {
                    var shown: t.AppSettingsFields = .{};
                    @field(shown, name) = normal;
                    app.forms.edit(.AppSettingsDialog, shown);
                };
            },
        }
    }

    /// A change of the settings failed to save, or ended unsaved: nothing waits, and the form, if
    /// this window has it, shows what was saved.
    fn settingsNotSaved(app: *Window) void {
        app.shared.settingsNotSaved();
        if (app.forms.get(.AppSettingsDialog) == null) return;
        app.forms.edit(.AppSettingsDialog, app.shared.savedFields());
        app.untouch(.AppSettingsDialog);
    }

    /// The notice a view of the window shows. The error dialog, which holds the error of
    /// `shown`, the cause it shows, shows none where its error says what the notice does: the
    /// cause the notice said its call would fail with, or the notice's own.
    pub fn noticeOf(app: *const Window, shown: ?[]const u8) ?t.Notice {
        const failure = app.notice.get() orelse return null;
        if (shown) |cause| {
            if (failure.said) |said| if (eql(said, cause)) return null;
            if (cause.len != 0 and eql(failure.err.cause, cause)) return null;
        }
        return .{ .text = failure.text };
    }

    /// The call of `op` failed with `err`: its subject, stack, mode and task
    /// are read. `step` hands it `call.read()`.
    fn failed(app: *Window, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
        // The save a quit runs first, whose call runs beside the others as a concurrent one: the
        // app quits once it failed, or the quit is withdrawn where it ended `Cancelled`, and no
        // window says it failed.
        if (comptime op == M.at_quit) return;
        if (app.dropped(op, call.subject)) return;
        // A read whose result would be dropped ends quietly: what it was for is not wanted (ADR 0094).
        if (call.request) |request| if (!folds.wanted(app, op, request)) return;
        // A dialog that asked for the checkout stays, and may try it again (ADR 0247).
        const from_dialog = std.mem.findScalar(M.View, call.stack, .SwitchBranchDialog) != null or
            std.mem.findScalar(M.View, call.stack, .ConfirmOverwriteStashDialog) != null;
        if (comptime isCheckout(op)) if (!from_dialog) app.created_branch.clear();
        if (op == .@"Op.Fetch" and app.fetchFailedAgain(call.task, err)) return;
        // The restore after a command that failed left conflicts: the changes show them with no
        // dialog, and a notice says why the command failed
        // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
        if (comptime steps.restoresStash(op)) if (call.kept) |kept| {
            if (kept.restoring and err.name == .@"Git.MergeConflict") app.setNotice(op, call.task, err);
        };
        // No dialog shows the failure of a concurrent call.
        if (call.mode == .concurrent and err.name != .Cancelled and err.name != .Superseded)
            app.setNotice(op, call.task, err);
    }

    /// A fetch of the working tree shown failed with `err`: whether it is one GitDesk started by
    /// itself, `task`, that fails as the last fetch of its remote did, with `Remote.Failed`, and so
    /// says nothing new. A fetch that failed otherwise ends that; one that didn't run leaves it
    /// (docs/adr/index.md#0165).
    fn fetchFailedAgain(app: *Window, task: ?M.Task, err: OpError) bool {
        switch (err.name) {
            .@"Remote.Failed" => {},
            .Cancelled, .Busy, .Superseded => return false,
            else => {
                app.fetch_failed.clear();
                return false;
            },
        }
        const now: FetchedRemote = .{ .work_tree = app.workTree() orelse "", .remote = app.st().remoteName };
        const again = if (app.fetch_failed.get()) |last| last.eql(now) else false;
        app.fetch_failed.set(app.gpa, now);
        return again and task == .AutoFetch;
    }

    fn setNotice(app: *Window, op: M.Operation, task: ?M.Task, err: OpError) void {
        const text = texts.notice(app.gpa, op, err.cause);
        defer app.gpa.free(text);
        app.notice.set(app.gpa, .{ .op = op, .task = task, .err = err, .text = text });
    }

    /// The status after a command couldn't be read, as `cause` says: the status shown is from
    /// before it, which a notice says until a status is taken
    /// (docs/adr/index.md#0137). Where `said`, the cause of the call's error, the call fails with
    /// that as its only failure and an error dialog says it next, which then shows no notice that
    /// repeats it.
    pub fn statusNotRead(app: *Window, cause: []const u8, said: ?[]const u8) void {
        // The status that is not read is of the working tree open.
        assert(app.workTree() != null);
        app.status_unread = true;
        const err: OpError = .{ .name = .@"Git.Failed", .cause = cause };
        const text = texts.notice(app.gpa, .@"Op.RefreshStatus", cause);
        defer app.gpa.free(text);
        // A copy of `said`, which points into the call.
        app.notice.set(app.gpa, .{
            .op = .@"Op.RefreshStatus",
            .err = err,
            .text = text,
            .unread = true,
            .said = said,
        });
    }

    /// A status from outside: the window takes it if it is of its working tree.
    pub fn statusFromOutside(app: *Window, data: t.Status) void {
        if (check.problem(data) != null) return;
        app.takeStatus(data);
        app.dropHiddenSelection();
        app.consistent();
    }

    /// `status` with the count of the tags of the repository open that wait for its next push, once
    /// those it says are gone left them, as GitHub Desktop's `refreshTags` drops a tag deleted
    /// outside it (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    fn withTagsWaiting(app: *Window, status: t.Status) t.Status {
        var counted = status;
        const repository = app.current.get() orelse return counted;
        const waiting = app.shared.tagsWaiting(repository);
        var kept: std.ArrayList([]const u8) = .empty;
        defer kept.deinit(app.gpa);
        for (waiting) |tag| if (!forms.contains(status.goneTags, tag)) must(kept.append(app.gpa, tag));
        if (kept.items.len != waiting.len) app.shared.setTagsWaiting(repository, kept.items);
        counted.unpushedTags = @intCast(kept.items.len);
        return counted;
    }

    /// The counts against its HEAD of the status held, by the tips of its branches, for a read of
    /// the working tree `worktree`, in `a`, which answers them as they are, as GitHub Desktop's
    /// `AheadBehindStore` keeps a count by the shas of both ends: none where the status held is of
    /// another working tree, or has none. The read carries them, so its status is whole whichever
    /// window takes it, and whatever that window holds by then.
    pub fn countedBranches(app: *const Window, a: Allocator, worktree: []const u8) t.Counted {
        const held = app.status.get() orelse return .{};
        if (!eql(held.repository orelse return .{}, worktree) or held.commits.len == 0) return .{};
        var tips: std.ArrayList(t.TipCount) = .empty;
        for (held.branchCounts) |branch| if (branch.counts) |counts| {
            must(tips.append(a, .{ .tip = branch.tip, .counts = counts }));
        };
        return .{ .head = held.commits[0].sha, .tips = tips.items };
    }

    /// The tags of `repository` that wait for its next push changed: the status held counts them
    /// anew where it is that repository's, whether or not a read of the status follows.
    pub fn recountTagsWaiting(app: *Window, repository: []const u8) void {
        const current = app.current.get() orelse return;
        if (!eql(current, repository)) return;
        var held = app.status.get() orelse return;
        held.unpushedTags = @intCast(app.shared.tagsWaiting(repository).len);
        app.status.set(app.gpa, held);
    }

    /// The tags of the repository open that wait for its next push.
    pub fn tagsWaiting(app: *const Window) []const []const u8 {
        return app.shared.tagsWaiting(app.current.get() orelse return &.{});
    }

    /// Folds a status snapshot into the model. A snapshot of a repository
    /// that is not the current one is ignored (a file watcher that reports
    /// late), and so is one older than the snapshot held (a slow request
    /// that finished after a newer one).
    pub fn takeStatus(app: *Window, status: t.Status) void {
        defer app.consistent();
        // The status held is never older after it than before.
        const held_version = if (app.status.get()) |held| held.version else 0;
        defer assert(if (app.status.get()) |held| held.version >= held_version else held_version == 0);
        const current = app.workTree() orelse return;
        if (!eql(status.repository orelse return, current)) return;
        if (app.status.get()) |held| {
            if (status.version < held.version) return;
            // A comparison is of the branch that was current: another one has nothing of it, nor
            // has a move of its commits (ADR 0184).
            if (!eql(held.branch, status.branch)) {
                app.clearComparison();
                app.endMove();
            }
        }
        app.status.set(app.gpa, app.withTagsWaiting(status));
        // A commit, a checkout or a reset made outside GitDesk ends amend mode, one made while the
        // working tree's draft waited too, once it is open again.
        app.endAmendOffHead();
        if (app.status_unread) {
            app.status_unread = false;
            if (app.notice.get()) |failure| if (failure.op == .@"Op.RefreshStatus") app.notice.clear();
        }
        const s = app.status.get().?;
        app.changed_index.clear();
        for (s.changes) |change| app.changed_index.add(app.gpa, change.path);

        // The pages loaded so far are kept while the first page is unchanged. A page still
        // loading continues a history that is gone once it starts over (`historyLoaded`).
        const loaded = app.loadedCommits();
        const same_history = startsWith(loaded, s.commits);
        // A move of commits by the keyboard ends once the commits listed change: those loaded are
        // kept, or more come after them (ADR 0184).
        if (!same_history and !startsWith(s.commits, loaded)) app.endMove();
        if (same_history) {
            const merged = must(std.mem.concat(app.gpa, t.CommitInfo, &.{ s.commits, loaded[s.commits.len..] }));
            defer app.gpa.free(merged);
            app.history.commits.set(app.gpa, merged);
        } else app.history.commits.set(app.gpa, s.commits);
        app.history.total = s.totalCommits;

        // The branch the history shows: deleted, pruned or gone otherwise, History is selected;
        // checked out, a local one's history is HEAD's (ADR 0215).
        if (app.shownBranch()) |shown| {
            const gone = if (shown.remote) |remote|
                app.remoteBranchOf(remote, shown.branch) == null
            else
                !forms.contains(s.branches, shown.branch);
            if (gone) {
                app.showHistory();
            } else if (shown.remote == null and eql(shown.branch, s.branch)) {
                app.history.branch_commits.clear();
                app.history.branch_total = 0;
            }
        }

        // A file that is no longer changed is neither excluded nor selected.
        var still: std.ArrayList([]const u8) = .empty;
        defer still.deinit(app.gpa);
        for (app.excluded.get() orelse &.{}) |path| {
            if (app.isChanged(path)) must(still.append(app.gpa, path));
        }
        app.setExcluded(still.items);
        // Nor does it include some lines of it: a file no longer changed, or whose lines can't be
        // picked now, such as one that is conflicted, is included whole.
        var partly: std.ArrayList(lines.PartialFile) = .empty;
        defer partly.deinit(app.gpa);
        for (app.partial.get() orelse &.{}) |file| {
            if (app.linesOfFileCanBePicked(file.path)) must(partly.append(app.gpa, file));
        }
        app.partial.set(app.gpa, partly.items);
        if (app.selection.file_of == .working) if (app.selection.file.get()) |path| {
            if (!app.isChanged(path)) app.clearFileSelection();
        };
        // Nor is a file of a stash that is gone.
        if (app.selection.file_of == .stash and !s.stash) app.clearFileSelection();
    }

    pub fn clearFileSelection(app: *Window) void {
        app.selection.file.clear();
        app.selection.file_of = .working;
        app.selection.diff_shown = false;
        app.selection.diff_can_expand = false;
        app.selection.diff_text = null;
        app.selection.diff.clear();
        app.selection.diff_hid_whitespace = false;
        app.selection.diff_read = 0;
        app.selection.asked.clear();
        app.selection.consistent();
    }

    /// No comparison is shown, and none is asked for: one that arrives is dropped.
    pub fn clearComparison(app: *Window) void {
        const history = &app.history;
        history.comparing = false;
        history.compare_branch.clear();
        history.compare_asked.clear();
        history.ahead.clear();
        history.behind.clear();
    }

    /// Makes `path` the current repository, with the worktree `worktree` open in it, or its own
    /// folder for null. What the model holds of the working tree open before is forgotten.
    pub fn setCurrent(app: *Window, path: ?[]const u8, worktree: ?[]const u8) void {
        // A worktree is open in a repository.
        assert(path != null or worktree == null);
        defer app.consistent();
        const same_repository = optionalEql(app.current.get(), path);
        if (same_repository and optionalEql(app.worktree.get(), worktree)) return;
        app.current.setMaybe(app.gpa, path);
        app.worktree.setMaybe(app.gpa, worktree);
        app.status.clear();
        app.status_unread = false;
        // A notice is of the working tree open before: its diff, its status, its history, the
        // fetch of its branch.
        app.notice.clear();
        app.changed_index.clear();
        app.clearExcluded();
        app.clearFileSelection();
        app.selection.commits.clear();
        app.selection.commit_files.clear();
        app.repository_settings.clear();
        app.history.commits.clear();
        app.history.total = 0;
        app.clearComparison();
        app.endMove();
        app.showHistory();
        app.filter.text.clear();
        app.filter.options = .empty;
        app.created_branch.clear();
        // The commit form is that of the working tree opened: its draft, or an empty one.
        app.showDraft(if (app.draftTree()) |tree| app.shared.draftOf(tree) orelse .{} else .{});
    }

    // ---- the commit form of the working tree open ----

    /// What the commit form holds: the draft of the working tree open.
    pub fn draft(app: *const Window) Draft {
        const message = app.forms.get(.CommitMessageForm).?;
        return .{
            .summary = message.summary orelse "",
            .description = message.description orelse "",
            .touched = app.touched.get(.CommitMessageForm),
            .options = app.commit_options,
            .amends = app.amends.get(),
        };
    }

    /// The commit form shows `d`, as the core sets it: a shell takes its fields once it has sent
    /// no edit the core has not had (docs/adr/0238-an-edit-the-core-cant-read-counts-in-its-own-window.md).
    pub fn showDraft(app: *Window, d: Draft) void {
        app.forms.set(.CommitMessageForm, .{ .summary = d.summary, .description = d.description });
        app.touched.set(.CommitMessageForm, d.touched);
        app.commit_options = d.options;
        app.amends.setMaybe(app.gpa, d.amends);
        assert(Draft.same(app.draft(), d));
    }

    /// HEAD can be undone: it is the most recent local commit, however it was made, as GitHub
    /// Desktop offers Undo (docs/decisions.md). HEAD is on a branch, the branch's upstream lacks
    /// it (no remote's branch holds it where the branch has no upstream), it has no tag, which
    /// would keep it, and neither an amend nor a rebase waits. The first commit of a branch is
    /// undone with nothing waiting at all, as its branch goes
    /// (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md).
    pub fn canUndoCommit(app: *const Window) bool {
        const s = app.st();
        if (s.commits.len == 0 or eql(s.branch, t.detached_head)) return false;
        if (app.amending() or s.operation == .rebase) return false;
        if (s.totalCommits == 1 and s.operation != null) return false;
        const head = s.commits[0];
        if (head.tags.len != 0) return false;
        return if (forms.contains(s.published, s.branch)) s.ahead != 0 else !head.pushed;
    }

    /// Amend mode is on.
    pub fn amending(app: *const Window) bool {
        return app.amends.get() != null;
    }

    /// Amend mode ends where the status held names another HEAD than the commit it amends, or a
    /// conflict waits, and the message stays as it is, as GitHub Desktop drops `commitToAmend`
    /// alone (docs/decisions.md). A window that holds no status yet keeps it.
    pub fn endAmendOffHead(app: *Window) void {
        const sha = app.amends.get() orelse return;
        const s = app.status.get() orelse return;
        const head_is_it = s.commits.len != 0 and eql(s.commits[0].sha, sha);
        if (head_is_it and s.operation == null and s.conflicts.len == 0) return;
        app.amends.clear();
    }

    /// The working tree whose draft the commit form is: the one open, of a repository the list
    /// holds. A window whose repository left the list, as a removal that stopped with its window
    /// closing leaves it, keeps none.
    fn draftTree(app: *const Window) ?[]const u8 {
        const tree = app.workTree() orelse return null;
        return if (forms.contains(app.repositoryList(), app.current.get().?)) tree else null;
    }

    /// The draft of the working tree open is what the commit form holds.
    pub fn keepDraft(app: *const Window) void {
        const tree = app.draftTree() orelse return;
        const d = app.draft();
        if (Draft.same(app.shared.draftOf(tree) orelse .{}, d)) return;
        app.shared.setDraft(tree, app.current.get().?, d);
    }

    /// The commit form shows the draft of the working tree open, where it shows another.
    pub fn takeDraft(app: *Window) void {
        const tree = app.draftTree() orelse return;
        const kept = app.shared.draftOf(tree) orelse Draft{};
        if (!Draft.same(app.draft(), kept)) app.showDraft(kept);
    }

    /// The commit form shows the draft of the working tree open, where it keeps one.
    pub fn showsItsDraft(app: *const Window) bool {
        const tree = app.draftTree() orelse return true;
        return Draft.same(app.draft(), app.shared.draftOf(tree) orelse .{});
    }

    // ---- hooks: view models ----

    /// What a call in flight is doing, in the app's words: the `doing` of
    /// its entry in the event's `running`. `call.effect` is the effect it waits for.
    pub fn doing(app: *const Window, _: Allocator, comptime op: M.Operation, call: Rt.Call(op)) []const u8 {
        // A call that asks the person waits for no effect (ADR 0252).
        if (call.asking != null) return texts.waiting_for_answer;
        return texts.doing(op, call.effect, app.st().operation);
    }

    /// Why `action` is withheld for `reason` of `condition`, in the app's words: the `why` of its
    /// entry in the event's `withheld`, the help of its disabled control
    /// (docs/adr/index.md#0178).
    pub fn whyNot(
        app: *const Window,
        a: Allocator,
        comptime condition: M.Condition,
        _: M.WindowRef,
        reason: M.ReasonOf(condition),
        action: M.Action,
    ) []const u8 {
        const conflicted: u32 = @intCast(app.st().conflicts.len);
        return switch (condition) {
            .canContinue => texts.continueWithheld(a, reason, app.st().operation, conflicted),
            .canFetch => texts.fetchWithheld(reason),
            .canPull => texts.pullWithheld(reason),
            .canPush => texts.pushWithheld(reason),
            .changesOnBranch => texts.stashWithheld(reason),
            .actsOnNonDefaultBranch => texts.deleteBranchWithheld(reason),
            .canCommit => texts.commitWithheld(a, reason, conflicted),
            .canMergeCompared => texts.mergeComparedWithheld(reason),
            .notShowingOther => texts.otherBranchWithheld(action),
            .oneCommitSelected,
            .oneCommitOfCurrentSelected,
            .commitIsHead,
            .commitIsNotHead,
            .commitNotPushed,
            .commitHasTag,
            .selectedCommitsReorderable,
            => texts.selectedCommitsWithheld(M.ReasonOf(condition), reason),
            // Asked only for a condition that names its reasons.
            else => comptime unreachable,
        };
    }

    /// The view model of `view`, with the error it holds, which words its times as of `now`, the
    /// time the model has.
    pub fn viewModel(
        app: *const Window,
        a: Allocator,
        comptime view: M.View,
        _: M.WindowRef,
        params: M.ViewParamsOf(view),
        held: M.ErrorHeld(view),
        running: []const Running,
    ) M.ViewModelOf(view) {
        return view_models.of(a, view, params, held, app, running);
    }

    /// What the rows of the diff of a file of `of` say of the next commit: whether it includes
    /// each line, and whether a click in the gutter toggles it. Only a change has them.
    pub fn marks(app: *const Window, a: Allocator, of: FileOf) diffs.Marks {
        // The stash view expands nothing (docs/adr/index.md#0102).
        const selection = app.selection.diff_text;
        if (of != .working) return .{ .grows = of != .stash, .selection = selection };
        return .{
            .picks = app.shownPicks(a),
            .toggles = app.selectableDiff() != null,
            .grows = true,
            .selection = selection,
        };
    }

    /// The diff that is shown, if it is of a file of `of`: the view of that
    /// kind shows it with its rows. The diff of commits without a file shows
    /// their files, and no rows.
    pub fn shownDiffOf(app: *const Window, of: FileOf) ?t.LoadedDiff {
        if (app.diffShownOf() != of) return null;
        return app.selection.diff.get();
    }

    /// The changed file selected, which the menu bar's items of a file are given in the changes;
    /// null while none is (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
    pub fn selectedChangedFile(app: *const Window) ?[]const u8 {
        if (app.selection.file_of != .working) return null;
        return app.selection.file.get();
    }

    /// The one commit the history has selected, which the menu bar's items of a commit are given;
    /// null while none or several are selected, or one the history doesn't list any more, as
    /// after a reorder that wrote it again.
    pub fn selectedCommit(app: *const Window) ?[]const u8 {
        const shas = app.selection.commits.get() orelse return null;
        if (shas.len != 1 or app.commitOf(shas[0]) == null) return null;
        return shas[0];
    }

    /// How many of the commits selected the history lists.
    fn selectedCount(app: *const Window) u32 {
        var count: u32 = 0;
        for (app.selection.commits.get() orelse &.{}) |sha| count += @intFromBool(app.commitOf(sha) != null);
        return count;
    }

    /// Every commit the history has selected can be written again by a reorder, and some are.
    fn selectedRewritable(app: *const Window) bool {
        const shas = app.selection.commits.get() orelse return false;
        for (shas) |sha| if (!app.rewritable(sha)) return false;
        return shas.len != 0;
    }

    /// The file of a commit the history has selected, which the menu bar's items of a file are
    /// given there; null while none is
    /// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
    pub fn selectedCommitFile(app: *const Window) ?[]const u8 {
        if (app.selection.file_of != .commit) return null;
        return app.selection.file.get();
    }

    /// The kind of the file whose diff is shown, which says the view that shows it; null while
    /// the diff of no file is: the diff of commits without a file shows their files.
    pub fn diffShownOf(app: *const Window) ?FileOf {
        const selection = &app.selection;
        if (!selection.diff_shown or selection.file.get() == null) return null;
        return selection.file_of;
    }

    /// A range of a long list: the commits the history lists, those loaded
    /// so far or those of the comparison's tab, or the rows of the diff that
    /// is shown, in the view of its kind. The view model says how many there
    /// are. A commit's byline says how long before the model's time, `now`, it was written.
    pub fn slice(
        app: *const Window,
        a: Allocator,
        comptime view: M.View,
        comptime list: M.List,
        _: M.WindowRef,
        _: M.ViewParamsOf(view),
        offset: usize,
        limit: usize,
    ) ?[]const M.ItemOf(list) {
        switch (list) {
            .commits => {
                if (view != .HistoryView) return null;
                return view_models.listed(a, app, offset, offset +| limit);
            },
            .diffLines, .diffPairs => {
                const of: FileOf = switch (view) {
                    .ChangesView => .working,
                    .HistoryView => .commit,
                    .StashView => .stash,
                    else => return null,
                };
                if (app.shownDiffOf(of) == null) return null;
                const shown = app.marks(a, of);
                return switch (list) {
                    .diffLines => diffs.rows(a, app.shownHunks(), offset, limit, shown),
                    .diffPairs => diffs.pairs(a, app.shownHunks(), offset, limit, shown),
                    else => comptime unreachable,
                };
            },
        }
    }
};

/// GitDesk's app core, as the runtime calls it (`Rt.App.of(&app)`): one for every window of the
/// app. It keeps what is no window's (`Shared`) and the model of each open window by its id, and
/// hands each hook to the model of the window it is about, or of no window
/// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
pub const App = struct {
    gpa: Allocator,
    shared: *Shared,
    /// The model of each open window, by its id, in the order they opened.
    windows: std.AutoArrayHashMapUnmanaged(u64, *Window) = .empty,
    /// The model of what runs in no window: the start and the quit.
    none: *Window,
    /// How many times the user acted in a window, as the app core hears of it: a view opened or
    /// closed, a form edited, a window opened.
    acts: u64 = 0,

    /// What the app core is created with: what it uses of the settings a shell creates the core
    /// with. The core's project hands it to `create`, made from those settings by `of`, and so does
    /// a replay from the settings of a log's first line
    /// (docs/adr/index.md#0160).
    pub const Given = struct {
        /// What the shell can do (ADR 0175).
        can: std.EnumSet(t.ShellCan),
        /// The person's folder, which a dialog names a path in from `~`; null for none. The app core
        /// copies it.
        home: ?[]const u8 = null,
        /// The other place of git's global config, `XDG_CONFIG_HOME`; null for none. The app core
        /// copies it.
        config_home: ?[]const u8 = null,

        /// What the app core uses of `settings`. It keeps nothing of them that it doesn't copy.
        pub fn of(settings: t.CoreSettings) Given {
            const git = settings.gitEnvironment;
            return .{ .can = .initMany(settings.can), .home = git.home, .config_home = git.xdgConfigHome };
        }

        /// A shell that can do every case: the one the simulation explores, so it reaches every
        /// action, and the one of the tests that don't look at what a shell can do.
        pub const every: Given = .{ .can = .full };
    };

    pub fn create(gpa: Allocator, settings: Given) *App {
        const app = must(gpa.create(App));
        const shared = must(gpa.create(Shared));
        shared.* = .{ .gpa = gpa, .can = settings.can };
        if (settings.home) |home| if (home.len != 0) shared.home.set(gpa, home);
        if (settings.config_home) |home| if (home.len != 0) shared.config_home.set(gpa, home);
        app.* = .{ .gpa = gpa, .shared = shared, .none = Window.create(gpa, shared, 0) };
        return app;
    }

    pub fn destroy(app: *App) void {
        for (app.windows.values()) |w| w.destroy();
        app.windows.deinit(app.gpa);
        app.none.destroy();
        app.shared.deinit();
        const gpa = app.gpa;
        gpa.destroy(app.shared);
        gpa.destroy(app);
    }

    /// The model of `window`, or of no window for null.
    pub fn of(app: *const App, window: ?M.WindowRef) *Window {
        return app.ofId(if (window) |w| w.id else null);
    }

    /// The model of the window `id`, or of no window for null. The runtime hands a hook only a
    /// window it told the app core of.
    pub fn ofId(app: *const App, id: ?u64) *Window {
        const w = app.windows.get(id orelse return app.none).?;
        // A window's model is kept by the window's id, and shares what every window does.
        assert(w.id == id.? and w.shared == app.shared);
        return w;
    }

    /// The calls of `running` made in the window `id`, in `a`.
    fn callsOf(a: Allocator, running: []const Running, id: u64) []const Running {
        var out: std.ArrayList(Running) = .empty;
        for (running) |r| if (r.window == id) must(out.append(a, r));
        return out.items;
    }

    /// The window of the repository `repository` among the windows, other than `but`: its params
    /// name it.
    fn windowOf(app: *const App, repository: []const u8, but: ?u64) ?*Window {
        for (app.windows.values()) |w| {
            if (but == w.id) continue;
            if (w.opened_for.get()) |of_window| if (eql(of_window, repository)) return w;
        }
        return null;
    }

    /// The repositories open in windows, the window acted in last last: what a quit saves. A
    /// window that shows none names the one it opens, which its start records once it opens, and
    /// the one it can't find while GitDesk knows it.
    pub fn openWindows(app: *const App, a: Allocator) []const []const u8 {
        const open = must(a.dupe(*Window, app.windows.values()));
        std.mem.sort(*Window, open, {}, struct {
            fn before(_: void, x: *Window, y: *Window) bool {
                return x.acted < y.acted;
            }
        }.before);
        var out: std.ArrayList([]const u8) = .empty;
        for (open) |w| {
            const repository = w.current.get() orelse opening: {
                const of_window = w.opened_for.get() orelse continue;
                if (!w.opening and !forms.contains(app.none.repositoryList(), of_window)) continue;
                break :opening of_window;
            };
            must(out.append(a, must(a.dupe(u8, repository))));
        }
        return out.items;
    }

    /// What `w` did to its commit form is the draft of its working tree, which every other window
    /// that shows that working tree shows too: a working tree has one form, whichever window shows
    /// it. Each window shows the draft of its working tree after it.
    fn shareDraft(app: *App, w: *const Window) void {
        w.keepDraft();
        for (app.windows.values()) |other| if (other != w) other.takeDraft();
        if (app.none != w) app.none.takeDraft();
        for (app.windows.values()) |each| assert(each.showsItsDraft());
        // A draft is of a repository the list holds: one removed took its drafts.
        const known = app.none.repositoryList();
        for (app.shared.drafts.get() orelse &.{}) |kept| assert(forms.contains(known, kept.repository));
    }

    fn acted(app: *App, w: *Window) void {
        // No window was acted in after the last act the app core counted.
        assert(w.acted <= app.acts);
        app.acts += 1;
        w.acted = app.acts;
    }

    // ---- hooks: the live state ----

    pub fn state(app: *const App, _: Allocator, _: []const Running) t.State {
        const shared = app.shared;
        const any_open = for (app.windows.values()) |w| {
            if (w.workTree() != null) break true;
        } else false;
        return .{
            .app = .{
                .welcomeCompleted = shared.welcome_completed,
                .hasRepositories = app.none.repositoryList().len != 0,
                .repositoryOpen = any_open,
                .startFailed = shared.start_failed,
                .can = shellCans(shared.can),
            },
            .settings = shared.settings,
        };
    }

    pub fn windowState(
        app: *const App,
        a: Allocator,
        comptime _: M.WindowKind,
        window: M.WindowRef,
        running: []const Running,
    ) t.WindowState {
        return app.of(window).windowState(callsOf(a, running, window.id));
    }

    /// The windows `.openEach` opens: the repositories a quit saved, at the start; with none, the
    /// window of no repository.
    pub fn opens(app: *const App, a: Allocator, comptime kind: M.WindowKind) []const M.WindowParamsOf(kind) {
        if (comptime kind != .Repository) return &.{};
        const repositories = app.shared.opens.get() orelse &.{};
        if (repositories.len == 0) return must(a.dupe(t.RepositoryWindow, &.{.{}}));
        const out = must(a.alloc(t.RepositoryWindow, repositories.len));
        for (out, repositories) |*o, repository| o.* = .{ .repository = must(a.dupe(u8, repository)) };
        return out;
    }

    /// The repository the window of a clone, a create or an add takes once the call is done: what
    /// it made or added, which a window elsewhere may have open; else the one the window has
    /// (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
    pub fn reopens(_: *const App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) M.ReopensOf(op) {
        if (call.kept.?.opens) |repository| return .{ .repository = must(a.dupe(u8, repository)) };
        return uim.typed.clone(a, call.window.?.window.Repository);
    }

    /// What the model says of the commit, the worktree or the repository a view or a route names,
    /// in its window (docs/adr/index.md#0196).
    pub fn project(
        app: *const App,
        _: Allocator,
        comptime projection: M.Projection,
        window: ?M.WindowRef,
        argument: M.ArgumentOf(projection),
        _: []const Running,
    ) M.AnswerOf(projection) {
        if (comptime projection == .repositoryElsewhere) {
            return app.windowOf(argument, if (window) |w| w.id else null) != null;
        }
        return app.of(window).project(projection, argument);
    }

    /// What an action is given, of the model of its window (`Window.given`).
    pub fn given(
        app: *const App,
        _: Allocator,
        comptime view: ?M.View,
        comptime action: M.Action,
        window: ?M.WindowRef,
        params: M.GivenParamsOf(view),
        _: []const Running,
    ) M.GivenOf(view, action) {
        return app.of(window).given(view, action, params);
    }

    pub fn sources(
        app: *const App,
        _: Allocator,
        comptime source: M.Source,
        window: ?M.WindowRef,
    ) M.SourceRequestsOf(source) {
        return app.of(window).sourceOf(source);
    }

    // ---- hooks: the windows ----

    /// A window opens: its model, which takes what a call read for it.
    pub fn onOpenWindow(app: *App, window: M.WindowRef) void {
        // The window is one the app core holds no model of yet, and not the model of no window.
        assert(window.id != app.none.id and !app.windows.contains(window.id));
        const w = Window.create(app.gpa, app.shared, window.id);
        switch (window.window) {
            .Repository => |params| if (params.repository) |repository| {
                w.opened_for.set(app.gpa, repository);
                w.opening = true;
                if (app.shared.handoff.get()) |handed| if (eql(handed.open.repository, repository)) {
                    w.handed.set(app.gpa, handed);
                };
            },
            else => {},
        }
        app.shared.handoff.clear();
        must(app.windows.put(app.gpa, window.id, w));
        app.acted(w);
        // What was read for a window is the window's, of the repository it was opened for.
        if (w.handed.get()) |handed| assert(eql(handed.open.repository, w.opened_for.get().?));
    }

    /// A window closed: its model goes.
    pub fn onCloseWindow(app: *App, window: M.WindowRef) void {
        const w = (app.windows.fetchOrderedRemove(window.id) orelse return).value;
        w.destroy();
    }

    // ---- hooks: forms and views ----

    pub fn edit(app: *App, comptime form: M.Form, window: M.WindowRef, fields: M.FieldsOf(form)) void {
        const w = app.of(window);
        app.acted(w);
        w.edit(form, window, fields);
        if (comptime form == .CommitMessageForm) app.shareDraft(w);
    }

    pub fn onRefused(app: *App, comptime form: M.Form, window: M.WindowRef) void {
        const w = app.of(window);
        w.onRefused(form, window);
        if (comptime form == .CommitMessageForm) app.shareDraft(w);
    }

    pub fn validate(app: *const App, a: Allocator, comptime form: M.Form, window: M.WindowRef) Rt.Checked(form) {
        return app.of(window).validate(a, form, window);
    }

    pub fn onOpen(
        app: *App,
        comptime view: M.View,
        window: M.WindowRef,
        params: M.ViewParamsOf(view),
        _: M.ErrorHeld(view),
    ) void {
        const w = app.of(window);
        app.acted(w);
        w.onOpen(view, window, params);
    }

    pub fn onClose(app: *App, comptime view: M.View, window: M.WindowRef, params: M.ViewParamsOf(view)) void {
        const w = app.of(window);
        app.acted(w);
        w.onClose(view, window, params);
    }

    pub fn viewModel(
        app: *const App,
        a: Allocator,
        comptime view: M.View,
        window: M.WindowRef,
        params: M.ViewParamsOf(view),
        held: M.ErrorHeld(view),
        running: []const Running,
    ) M.ViewModelOf(view) {
        return app.of(window).viewModel(a, view, window, params, held, callsOf(a, running, window.id));
    }

    /// The alert of the app's error, which no window shows: titled by what failed, the cause its
    /// informative text.
    pub fn appErrorModel(_: *const App, _: Allocator, err: M.AppError) t.AppErrorModel {
        return .{ .title = texts.appErrorTitle(err.op), .text = err.cause };
    }

    pub fn slice(
        app: *const App,
        a: Allocator,
        comptime view: M.View,
        comptime list: M.List,
        window: M.WindowRef,
        params: M.ViewParamsOf(view),
        _: M.ErrorHeld(view),
        offset: usize,
        limit: usize,
    ) ?[]const M.ItemOf(list) {
        return app.of(window).slice(a, view, list, window, params, offset, limit);
    }

    pub fn whyNot(
        app: *const App,
        a: Allocator,
        comptime condition: M.Condition,
        window: M.WindowRef,
        reason: M.ReasonOf(condition),
        action: M.Action,
    ) []const u8 {
        return app.of(window).whyNot(a, condition, window, reason, action);
    }

    // ---- hooks: calls ----

    /// The request of a call; that of the quit is the windows open, of every window's model.
    pub fn prepare(app: *const App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) Rt.Prepared(op) {
        if (comptime op == .@"Op.SaveWindows") return .{ .request = .{ .windows = app.openWindows(a) } };
        return app.of(call.window).prepare(a, op, call);
    }

    pub fn subject(app: *const App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) t.Subject {
        return app.of(call.window).subject(a, op, call);
    }

    pub fn step(
        app: *App,
        a: Allocator,
        comptime op: M.Operation,
        call: Rt.StepCall(op),
        last: ?M.Last(op),
    ) M.Next(op) {
        const w = app.of(call.window);
        const asked = w.step(a, op, call, last);
        // A commit made in a working tree its window shows no more, as the window closed while it
        // ran, empties the form of that working tree as it would have emptied the window's.
        if (asked == .done) switch (op) {
            .@"Op.Commit", .@"Op.AmendCommit" => if (w.dropped(op, call.subject)) {
                if (call.subject.?.repository) |tree| if (app.shared.keptOf(tree)) |kept| {
                    app.shared.setDraft(tree, kept.repository, .{ .options = kept.draft.options });
                };
            },
            // A worktree removed has no form left, whether its window stayed or closed.
            .@"Op.RemoveWorktree" => app.shared.dropDraft(call.request.worktree),
            else => {},
        };
        app.shareDraft(w);
        return asked;
    }

    pub fn applyError(app: *App, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
        const w = app.of(call.window);
        w.applyError(op, call, err);
        app.shareDraft(w);
    }

    pub fn doing(app: *const App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) []const u8 {
        return app.of(call.window).doing(a, op, call);
    }

    /// A change from outside: a status, which the window of its working tree takes, or the time.
    pub fn onExternal(
        app: *App,
        comptime kind: M.NotificationKind,
        _: ?M.WindowRef,
        data: M.NotificationOf(kind),
    ) void {
        switch (kind) {
            // A status that ends amend mode changes the draft of its working tree.
            .status => for (app.windows.values()) |w| {
                w.statusFromOutside(data);
                app.shareDraft(w);
            },
            // A minute passed: the model keeps the time it carries, and the views shown again
            // after it word their times by it
            // (docs/adr/index.md#0152).
            .minute => app.shared.now = data.milliseconds,
        }
    }
};

// ---- what the operations are ----

/// Whether the call `call` is one of the remote's: while one runs, `remoteStatus` is `busy`. A save
/// of the repository settings is one where it publishes the branch, as GitHub Desktop's publish of
/// a repository pushes with its button busy; a deletion of a branch that deletes it on the remote
/// too is none, as GitHub Desktop deletes it with its button idle.
pub fn isRemoteCall(call: *const Running) bool {
    if (call.call(.@"Op.SaveRepositorySettings")) |save| return (save.request orelse return false).publish != null;
    return switch (call.op) {
        .@"Op.Fetch",
        .@"Op.Pull",
        .@"Op.StashAndPull",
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
        .@"Op.OpenWindow",
        .@"Op.CreateRepository",
        .@"Op.AddLocalRepository",
        .@"Op.CloneRepository",
        .@"Op.SwitchRepository",
        .@"Op.SwitchWorktree",
        .@"Op.RemoveRepository",
        => true,
        else => false,
    };
}

/// Whether the commits `list` start with those of `start`, by their shas.
pub fn startsWith(list: []const t.CommitInfo, start: []const t.CommitInfo) bool {
    if (list.len < start.len) return false;
    for (start, list[0..start.len]) |first, other| if (!eql(first.sha, other.sha)) return false;
    return true;
}

/// Whether `a` and `b` are both null, or the same text.
pub fn optionalEql(a: ?[]const u8, b: ?[]const u8) bool {
    const x = a orelse return b == null;
    return eql(x, b orelse return false);
}

fn isCheckout(op: M.Operation) bool {
    return op == .@"Op.CheckoutBranch" or op == .@"Op.StashAndCheckout";
}

/// Two values of one field of the settings say the same.
fn sameSetting(x: anytype, y: @TypeOf(x)) bool {
    const T = @TypeOf(x);
    if (T == []const u8) return eql(x, y);
    if (T == t.ProgramChoice) return switch (x) {
        .default => y == .default,
        .program => |id| switch (y) {
            .default => false,
            .program => |other| eql(id, other),
        },
    };
    return x == y;
}

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// Whether the shell can, case by case, as the live state says it.
fn shellCans(can: std.EnumSet(t.ShellCan)) t.ShellCans {
    var cans: t.ShellCans = .{};
    inline for (comptime std.enums.values(t.ShellCan)) |case| @field(cans, @tagName(case)) = can.contains(case);
    return cans;
}

test "a shell that names a case can, and one that names none can't" {
    const twice: []const t.ShellCan = &.{ .chooseProgram, .chooseProgram };
    const named = App.Given.of(.{ .stateDir = "/s", .git = "/g", .gitEnvironment = .{}, .can = twice });
    try std.testing.expect(shellCans(named.can).chooseProgram);
    try std.testing.expectEqual(1, named.can.count());
    const none = App.Given.of(.{ .stateDir = "/s", .git = "/g", .gitEnvironment = .{} });
    try std.testing.expectEqual(0, none.can.count());
    try std.testing.expect(!shellCans(none.can).chooseProgram);
}

/// A commit of the tests, named `sha`.
pub fn testCommit(sha: []const u8) t.CommitInfo {
    return .{ .sha = sha, .summary = sha, .pushed = false, .tags = &.{} };
}

/// An app core of the tests with the repository `/r` open, and a status listing `commits` of
/// `total`.
pub fn testApp(commits: []const t.CommitInfo, total: u32) *Window {
    const app = Window.alone(std.testing.allocator);
    app.setCurrent("/r", null);
    app.takeStatus(testStatus(1, commits, total));
    return app;
}

/// The status of `/r`, numbered `version`, with `commits` as its first page of `total`.
pub fn testStatus(version: u64, commits: []const t.CommitInfo, total: u32) t.Status {
    var status = empty_status;
    status.version = version;
    status.repository = "/r";
    status.commits = commits;
    status.totalCommits = total;
    return status;
}

test "a status sets the commits loaded and their places, and keeps the pages after an unchanged first one" {
    const app = testApp(&.{ testCommit("c2"), testCommit("c1") }, 4);
    defer app.destroy();
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(1, app.commitIndex("c1"));
    app.history.commits.set(app.gpa, &.{ testCommit("c2"), testCommit("c1"), testCommit("c0") });
    // The same first page: the commit loaded after it stays, at its place.
    app.takeStatus(testStatus(2, &.{ testCommit("c2"), testCommit("c1") }, 4));
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(2, app.commitIndex("c0"));
    // Another first page: the history starts over.
    app.takeStatus(testStatus(3, &.{ testCommit("d3"), testCommit("c2") }, 5));
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(0, app.commitIndex("d3"));
    try std.testing.expectEqual(1, app.commitIndex("c2"));
    try std.testing.expectEqual(null, app.commitIndex("c0"));
}

test "a comparison cleared and another repository opened leave no commit to find" {
    const app = testApp(&.{testCommit("c1")}, 1);
    defer app.destroy();
    app.history.comparing = true;
    app.history.ahead.set(app.gpa, &.{testCommit("a1")});
    app.history.behind.set(app.gpa, &.{ testCommit("b2"), testCommit("b1") });
    try std.testing.expectEqualStrings("b1", app.commitOf("b1").?.sha);
    try std.testing.expect(app.commitListsAgree());
    app.clearComparison();
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(null, app.commitOf("a1"));
    try std.testing.expectEqual(null, app.commitOf("b1"));
    try std.testing.expectEqualStrings("c1", app.commitOf("c1").?.sha);
    app.setCurrent("/other", null);
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(null, app.commitOf("c1"));
    try std.testing.expectEqual(null, app.commitIndex("c1"));
}

/// The answer of the projection `p` for `argument` in the window of `app`.
fn projectIn(
    app: *const Window,
    _: Allocator,
    comptime p: M.Projection,
    argument: M.ArgumentOf(p),
    _: []const Running,
) M.AnswerOf(p) {
    return app.project(p, argument);
}

test "the commit lists agree only while each of them does" {
    const app = testApp(&.{testCommit("c1")}, 1);
    defer app.destroy();
    app.history.ahead.set(app.gpa, &.{testCommit("a1")});
    app.history.behind.set(app.gpa, &.{testCommit("b1")});
    app.history.branch_commits.set(app.gpa, &.{testCommit("o1")});
    try std.testing.expect(app.commitListsAgree());
    const h = &app.history;
    for ([_]*CommitList{ &h.commits, &h.branch_commits, &h.ahead, &h.behind }) |list| {
        // A count before the first merge that is not the list's.
        list.before_merge += 1;
        try std.testing.expect(!app.commitListsAgree());
        list.before_merge -= 1;
        try std.testing.expect(app.commitListsAgree());
    }
}

test "lines picked of one file keep those picked of another" {
    const app = testApp(&.{}, 0);
    defer app.destroy();
    const file: lines.PartialFile = .{ .path = "a", .hunks = &.{}, .picks = &.{}, .default = true };
    app.setPartial("a", file);
    var other = file;
    other.path = "b";
    app.setPartial("b", other);
    try std.testing.expect(app.partialOf("a") != null and app.partialOf("b") != null);
    app.setPartial("a", null);
    try std.testing.expect(app.partialOf("a") == null and app.partialOf("b") != null);
}

test "a commit is found among those loaded first, then those ahead, then those behind, as the hook answers" {
    var loaded = testCommit("x");
    loaded.summary = "loaded";
    var ahead = testCommit("x");
    ahead.summary = "ahead";
    ahead.pushed = true;
    ahead.tags = &.{"v1"};
    var behind = testCommit("y");
    behind.summary = "behind";
    behind.pushed = true;
    behind.tags = &.{"v2"};
    var pushed = testCommit("w");
    pushed.pushed = true;
    pushed.tags = &.{"v0"};
    const app = testApp(&.{ loaded, pushed }, 2);
    defer app.destroy();
    app.history.comparing = true;
    app.history.ahead.set(app.gpa, &.{ ahead, testCommit("y") });
    app.history.behind.set(app.gpa, &.{behind});
    try std.testing.expectEqualStrings("loaded", app.commitOf("x").?.summary);
    try std.testing.expectEqualStrings("y", app.commitOf("y").?.summary);
    try std.testing.expectEqual(null, app.commitOf("z"));
    // The answers are those of the commit found: of "x" the history's, of "y" the side ahead's.
    const a = std.testing.allocator;
    try std.testing.expect(!projectIn(app, a, .commitPushed, "x", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitTagged, "x", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitPushed, "y", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitTagged, "y", &.{}));
    try std.testing.expect(projectIn(app, a, .commitPushed, "w", &.{}) and projectIn(app, a, .commitTagged, "w", &.{}));
    // HEAD is the status's first commit; a reorder writes again the loaded ones before a merge.
    try std.testing.expect(projectIn(app, a, .commitIsHead, "x", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitIsHead, "w", &.{}));
    try std.testing.expect(projectIn(app, a, .commitRewritable, "w", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitRewritable, "y", &.{}));
    // A commit nothing has loaded is none of them.
    inline for (.{ .commitPushed, .commitTagged, .commitIsHead, .commitRewritable }) |p|
        try std.testing.expect(!projectIn(app, a, p, "z", &.{}));
}

test "a worktree can be removed where the status lists it, linked, and it is not the one open" {
    const app = testApp(&.{testCommit("c1")}, 1);
    defer app.destroy();
    var status = testStatus(2, &.{testCommit("c1")}, 1);
    status.worktrees = &.{ .{ .path = "/r", .main = true }, .{ .path = "/r-fix" }, .{ .path = "/r-open" } };
    app.takeStatus(status);
    const a = std.testing.allocator;
    try std.testing.expect(!projectIn(app, a, .worktreeRemovable, "/r", &.{}));
    try std.testing.expect(projectIn(app, a, .worktreeRemovable, "/r-fix", &.{}));
    try std.testing.expect(!projectIn(app, a, .worktreeRemovable, "/elsewhere", &.{}));
    // The worktree open is the working tree the status is of.
    app.setCurrent("/r", "/r-open");
    status.repository = "/r-open";
    app.takeStatus(status);
    try std.testing.expect(!projectIn(app, a, .worktreeRemovable, "/r-open", &.{}));
    try std.testing.expect(projectIn(app, a, .worktreeRemovable, "/r-fix", &.{}));
    // The repository keeps the worktree open, which every window shares.
    app.shared.open_worktrees.set(app.gpa, &.{.{ .repository = "/r", .worktree = "/r-open" }});
    try std.testing.expectEqualStrings("/r-open", app.openWorktreeOf("/r").?);
    try std.testing.expectEqual(null, app.openWorktreeOf("/r-fix"));
}

test {
    _ = check;
    _ = forms;
    _ = diffs;
    _ = @import("app/held.zig");
    _ = @import("app/path_index.zig");
    _ = @import("app/commit_list.zig");
    _ = steps;
    _ = folds;
    _ = @import("app/steps/commands.zig");
    _ = requests;
    _ = @import("app/templates.zig");
    _ = @import("app/texts.zig");
    _ = @import("app_types_test.zig");
}
