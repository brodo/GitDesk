//! What the app core holds that is no window's (`Shared`), with the drafts every window shares: the
//! commit form of each working tree (`Draft`), which a window's commit form shows (app/drafts.zig).

const std = @import("std");
const assert = std.debug.assert;
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const Held = @import("held.zig").Held;
const t = core.t;
const must = uim.must;
const eql = core.eql;
const optionalEql = core.optionalEql;
const sameSetting = core.sameSetting;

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
    /// The time, in milliseconds since 1970-01-01 00:00 UTC, the newest the core was told: when
    /// the shell started it, and from the first `minute` the time it carried. The times of the
    /// view models are worded against it (docs/adr/index.md#0158,
    /// docs/adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md).
    now: i64,
    /// How many seconds the shell's time zone was ahead of UTC when it started the core: the year
    /// a new repository's license names is that of `now` there.
    utc_offset: i32 = 0,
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

    // ---- the drafts ----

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

    /// The draft of `work_tree`, of the repository `repository`, is `d` from now on, a copy of it; an
    /// empty one is no draft.
    pub fn setDraft(shared: *Shared, work_tree: []const u8, repository: []const u8, d: Draft) void {
        var rest: std.ArrayList(KeptDraft) = .empty;
        defer rest.deinit(shared.gpa);
        for (shared.drafts.get() orelse &.{}) |kept| {
            if (!eql(kept.work_tree, work_tree)) must(rest.append(shared.gpa, kept));
        }
        if (!d.isEmpty()) {
            must(rest.append(shared.gpa, .{ .work_tree = work_tree, .repository = repository, .draft = d }));
        }
        shared.drafts.set(shared.gpa, rest.items);
        assert(Draft.same(shared.draftOf(work_tree) orelse .{}, d));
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

    pub fn deinit(shared: *Shared) void {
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

/// The commit form of a working tree: its message, the options of its next commit, and amend mode.
/// Each working tree has its own while the app runs, which a window that shows it shows, and none is
/// saved (docs/adr/index.md#0235).
pub const Draft = struct {
    summary: []const u8 = "",
    description: []const u8 = "",
    /// The fields of the message the user edited since the core last set them, so a field's error
    /// shows as it did.
    touched: core.Touched = .empty,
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
