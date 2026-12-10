//! What the app core holds that is no window's (`Shared`), with the drafts every window shares: the
//! commit form of each working tree (`Draft`), which a window's commit form shows (app/drafts.zig).

const std = @import("std");
const Always = @import("uim").Always;
const must = @import("uim").must;
const Allocator = std.mem.Allocator;
const core = @import("../app.zig");
const forms = @import("forms.zig");
const Held = @import("held.zig").Held;
const outside = @import("outside.zig");
const t = core.t;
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
    /// How git's global config signs, as it was read at start and the settings wrote it; null
    /// before it was read, when it signs nothing (docs/decisions.md).
    signing: Held(t.Signing) = .{},
    /// The keys that can sign, as the settings or the repository settings read them as they
    /// opened; null where the read failed or none ran.
    signing_keys: Held(t.SigningKeys) = .{},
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
    /// The parts of the sidebar View shows, which every window shows at once: the saved state's at
    /// the start, and those saved after a save that failed (docs/decisions.md).
    sections: std.EnumArray(t.SidebarSection, bool) = .initFill(true),
    /// What `sections` holds waits to be saved.
    sections_wait: bool = false,
    /// GitDesk's commit templates as the pane Templates changed them and they wait to be saved,
    /// the whole list; null while no change of them waits
    /// (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
    pending_templates: Held([]const t.CommitTemplate) = .{},
    /// The place of the commit template the pane Templates has selected; null while none is.
    template: ?u32 = null,
    /// The groups of the repositories, as the saved state holds them
    /// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
    groups: Held([]const t.RepositoryGroup) = .{},
    /// The groups as the pane Repositories changed them and they wait to be saved, all of them;
    /// null while no change of them waits.
    pending_groups: Held([]const t.RepositoryGroup) = .{},
    /// The place of the group the pane Repositories has selected; null while none is.
    group: ?u32 = null,
    /// The tools the person added as the sheet Custom Tools changed them and they wait to be saved,
    /// the whole list; null while no change of them waits
    /// (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
    pending_tools: Held([]const t.CustomTool) = .{},
    /// The place of the tool the sheet Custom Tools has selected; null while none is.
    custom_tool: ?u32 = null,
    /// The editors and the terminals the shell found, as `Op.ListPrograms` read them before the
    /// settings opened
    /// (docs/adr/index.md#0207).
    programs: Held(t.Programs) = .{},
    /// The diff and merge tools installed, as `Op.ListPrograms` read them before the settings
    /// opened (docs/decisions.md).
    compare_tools: Held(t.CompareTools) = .{},
    /// How diffs are shown, as the saved state keeps it.
    layout: t.Layout = .unified,
    hide_whitespace: bool = false,
    /// How the history lists its commits, as the saved state keeps it: the graph beside them on
    /// or off, and their order.
    history_options: t.HistoryOptions = .{},
    /// How the diff of an image that changed compares its two versions: side by side at the start,
    /// as GitHub Desktop's default (`imageDiffTypeDefault`), until the saved state says otherwise,
    /// which keeps it with how diffs are shown
    /// (docs/adr/0302-how-images-are-compared-is-kept-between-launches.md).
    image_compare: t.ImageCompare = .twoUp,
    /// The time, in milliseconds since 1970-01-01 00:00 UTC, the newest the core was told: when
    /// the shell started it, and from the first `minute` the time it carried. The times of the
    /// view models are worded against it (docs/adr/index.md#0158,
    /// docs/adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md).
    now: i64,
    /// How many seconds the shell's time zone was ahead of UTC when it started the core: the year
    /// a new repository's license names is that of `now` there, and the date of a fetch seven days
    /// old or more is worded there.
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
    /// The branches pinned to the top of the sidebar, of each repository of the list that has any,
    /// as the saved state keeps them; a branch the status of its repository says is gone leaves
    /// them, and the file with the next change of them
    /// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
    pinned_branches: Held([]const t.RepositoryBranches) = .{},
    /// The commit form of each working tree that has one that is not empty, by its path: what a
    /// window that shows the working tree shows of it. Not saved
    /// (docs/adr/0235-what-gitdesk-saves-on-disk.md).
    drafts: Held([]const KeptDraft) = .{},
    /// The command line tool the shell ships, and where its link goes, as the settings name them;
    /// null where it ships none
    /// (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    command_line_tool: Held(t.CommandLineTool) = .{},
    /// What the window a request from outside GitDesk found is to show, until it shows it or
    /// another request comes (app/outside.zig).
    arrival: Held(outside.Found) = .{},

    /// The tags of the repository `repository` of the list that wait for its next push.
    pub fn tagsWaiting(shared: *const Shared, repository: []const u8) []const []const u8 {
        for (shared.tags_to_push.get() orelse &.{}) |held| if (eql(held.repository, repository)) return held.tags;
        return &.{};
    }

    /// The tags of `repository` that wait for its next push are `tags` from now on, a copy of them.
    pub fn setTagsWaiting(shared: *Shared, repository: []const u8, tags: []const []const u8) void {
        const added: ?t.RepositoryTags = if (tags.len != 0) .{ .repository = repository, .tags = tags } else null;
        shared.tags_to_push.setAllBut(shared.gpa, &.{"repository"}, repository, added);
        Always.at(.repository_has_one_list_of_tags_waiting, shared.tagsWaiting(repository).len == tags.len);
    }

    /// The branches of the repository `repository` of the list pinned to the top of the sidebar.
    pub fn pinnedOf(shared: *const Shared, repository: []const u8) []const []const u8 {
        const all = shared.pinned_branches.get() orelse &.{};
        for (all) |held| if (eql(held.repository, repository)) return held.branches;
        return &.{};
    }

    /// The branches of `repository` pinned are `branches` from now on, a copy of them.
    pub fn setPinned(shared: *Shared, repository: []const u8, branches: []const []const u8) void {
        const added: ?t.RepositoryBranches = if (branches.len != 0)
            .{ .repository = repository, .branches = branches }
        else
            null;
        shared.pinned_branches.setAllBut(shared.gpa, &.{"repository"}, repository, added);
        Always.at(.repository_has_one_list_of_branches_pinned, shared.pinnedOf(repository).len == branches.len);
    }

    /// The branch a new repository starts on: the one git's global config names, else
    /// `t.new_repository_branch`, as GitHub Desktop's `getDefaultBranch`.
    pub fn defaultBranch(shared: *const Shared) []const u8 {
        return shared.default_branch.get() orelse t.new_repository_branch;
    }

    /// The app's settings are `settings` from now on, a copy of them. The pane Templates selects
    /// the first template where it selects none and there is one, as a list beside the details of
    /// its row does.
    pub fn keepSettings(shared: *Shared, settings: t.StateSettings) void {
        shared.settings_held.set(shared.gpa, settings);
        shared.settings = shared.settings_held.get().?;
        if (shared.template == null and shared.settings.commitTemplates.len > 0) shared.template = 0;
        if (shared.custom_tool == null and shared.settings.customTools.len > 0) shared.custom_tool = 0;
    }

    /// The confirmation of `prompt` is shown, or not, from now on.
    pub fn setPrompt(shared: *Shared, prompt: t.Prompt, on: bool) void {
        switch (prompt) {
            inline else => |p| @field(shared.settings.prompts, @tagName(p)) = on,
        }
    }

    /// What was found installed as the settings opened, none where a read failed or none ran, and
    /// the tools the person added.
    pub fn found(shared: *const Shared) forms.Found {
        return .{
            .programs = shared.programs.get() orelse .{},
            .tools = shared.compare_tools.get() orelse .{},
            .custom = shared.customTools(),
        };
    }

    /// The fields of the settings as they were saved: the settings the core keeps, the identity and
    /// the signing of git's global config, and the branch a new repository starts on (ADR 0119).
    pub fn savedFields(shared: *const Shared) t.AppSettingsFields {
        const identity: t.Identity = shared.identity.get() orelse .{ .name = "", .email = "" };
        const signing = shared.globalSigning();
        var fields: t.AppSettingsFields = .{
            .editor = forms.choiceOf(shared.settings.editor),
            .terminal = forms.choiceOf(shared.settings.terminal),
            .diffTool = forms.choiceOf(shared.settings.diffTool),
            .mergeTool = forms.choiceOf(shared.settings.mergeTool),
            .name = identity.name,
            .email = identity.email,
            .defaultBranch = shared.defaultBranch(),
            .signCommits = signing.commits,
            .signTags = signing.tags,
            .signingKey = forms.keyChoiceOf(signing.key),
            .allowedSigners = signing.allowedSigners orelse "",
            .branchSwitchBehavior = shared.settings.branchSwitchBehavior,
        };
        inline for (@typeInfo(t.StatePrompts).@"struct".field_names) |name| {
            @field(fields, name) = @field(shared.settings.prompts, name);
        }
        const selected = shared.templateIn(shared.settings.commitTemplates);
        fields.templateName = if (selected) |template| template.name else "";
        fields.templateText = if (selected) |template| template.text else "";
        const group = shared.groupIn(shared.groups.get() orelse &.{});
        fields.groupName = if (group) |g| g.name else "";
        return fields;
    }

    /// What the settings show: the fields as they were saved, with what waits to be saved over them.
    pub fn appliedFields(shared: *const Shared) t.AppSettingsFields {
        var fields = shared.savedFields();
        const selected = shared.templateIn(shared.templates());
        fields.templateName = if (selected) |template| template.name else "";
        fields.templateText = if (selected) |template| template.text else "";
        const group = shared.groupIn(shared.repositoryGroups());
        fields.groupName = if (group) |g| g.name else "";
        const waiting = shared.pending.get() orelse return fields;
        inline for (@typeInfo(t.AppSettingsFields).@"struct".field_names) |name| {
            if (@field(waiting, name)) |value| @field(fields, name) = value;
        }
        return fields;
    }

    // ---- the commit templates (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md) ----

    /// GitDesk's commit templates as they are applied: those saved, with a change that waits to be
    /// saved over them.
    pub fn templates(shared: *const Shared) []const t.CommitTemplate {
        return shared.pending_templates.get() orelse shared.settings.commitTemplates;
    }

    /// The template of `list` at the place the pane Templates has selected; null where none is,
    /// or `list` has no such place.
    fn templateIn(shared: *const Shared, list: []const t.CommitTemplate) ?t.CommitTemplate {
        const place = shared.template orelse return null;
        return if (place < list.len) list[place] else null;
    }

    /// The templates applied are `list` from now on: they wait to be saved, unless they are those
    /// saved and no call writes others.
    fn applyTemplates(shared: *Shared, list: []const t.CommitTemplate) void {
        if (shared.pending_templates.get() == null and sameTemplates(list, shared.settings.commitTemplates)) return;
        shared.pending_templates.set(shared.gpa, list);
    }

    /// The template selected takes `value` as its name or its text, `field`.
    pub fn applyTemplate(shared: *Shared, field: t.SettingsField, value: []const u8) void {
        const applied = shared.templates();
        const place = shared.template orelse return;
        if (place >= applied.len) return;
        var list = must(shared.gpa.dupe(t.CommitTemplate, applied));
        defer shared.gpa.free(list);
        switch (field) {
            .templateName => list[place].name = value,
            .templateText => list[place].text = value,
            else => unreachable,
        }
        shared.applyTemplates(list);
    }

    /// A new template ends the list, with a name no other has and no text, and is selected.
    pub fn addTemplate(shared: *Shared) void {
        const applied = shared.templates();
        var arena: std.heap.ArenaAllocator = .init(shared.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const name = forms.newName(a, "New Template", applied);
        const list = must(std.mem.concat(a, t.CommitTemplate, &.{ applied, &.{.{ .name = name, .text = "" }} }));
        shared.applyTemplates(list);
        shared.template = @intCast(list.len - 1);
    }

    /// The template selected leaves the list, and the one after it is selected, else the one
    /// before it, else none.
    pub fn removeTemplate(shared: *Shared) void {
        const applied = shared.templates();
        const place = shared.template orelse return;
        if (place >= applied.len) return;
        var arena: std.heap.ArenaAllocator = .init(shared.gpa);
        defer arena.deinit();
        const kept = [_][]const t.CommitTemplate{ applied[0..place], applied[place + 1 ..] };
        const list = must(std.mem.concat(arena.allocator(), t.CommitTemplate, &kept));
        shared.applyTemplates(list);
        shared.template = if (list.len == 0) null else @min(place, list.len - 1);
    }

    /// The pane Templates selects the template at `place`, where the list has one.
    pub fn selectTemplate(shared: *Shared, place: u32) void {
        if (place < shared.templates().len) shared.template = place;
    }

    // ---- the groups of the repositories ----
    // (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md)

    /// The groups of the repositories are `list` as saved from now on, a copy of it. The pane
    /// Repositories selects the first group where it selects none and there is one.
    pub fn keepGroups(shared: *Shared, list: []const t.RepositoryGroup) void {
        shared.groups.set(shared.gpa, list);
        if (shared.group == null and list.len > 0) shared.group = 0;
    }

    /// The groups of the repositories as they are applied: those saved, with a change that waits
    /// to be saved over them.
    pub fn repositoryGroups(shared: *const Shared) []const t.RepositoryGroup {
        return shared.pending_groups.get() orelse shared.groups.get() orelse &.{};
    }

    /// The group of `list` at the place the pane Repositories has selected; null where none is,
    /// or `list` has no such place.
    fn groupIn(shared: *const Shared, list: []const t.RepositoryGroup) ?t.RepositoryGroup {
        const place = shared.group orelse return null;
        return if (place < list.len) list[place] else null;
    }

    /// The groups applied are `list` from now on: they wait to be saved, unless they are those
    /// saved and no call writes others.
    fn applyGroups(shared: *Shared, list: []const t.RepositoryGroup) void {
        if (shared.pending_groups.get() == null and sameGroups(list, shared.groups.get() orelse &.{})) return;
        shared.pending_groups.set(shared.gpa, list);
    }

    /// The group selected is named `name` from now on.
    pub fn renameGroup(shared: *Shared, name: []const u8) void {
        const applied = shared.repositoryGroups();
        const place = shared.group orelse return;
        if (place >= applied.len) return;
        const list = must(shared.gpa.dupe(t.RepositoryGroup, applied));
        defer shared.gpa.free(list);
        list[place].name = name;
        shared.applyGroups(list);
    }

    /// A new group, empty, ends the list, with a name no other has, and is selected.
    pub fn addGroup(shared: *Shared) void {
        const applied = shared.repositoryGroups();
        var arena: std.heap.ArenaAllocator = .init(shared.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const name = forms.newName(a, "New Group", applied);
        const list = must(std.mem.concat(a, t.RepositoryGroup, &.{ applied, &.{.{ .name = name }} }));
        shared.applyGroups(list);
        shared.group = @intCast(list.len - 1);
    }

    /// The group selected leaves the list, its repositories in no group then, and the one after
    /// it is selected, else the one before it, else none.
    pub fn removeGroup(shared: *Shared) void {
        const applied = shared.repositoryGroups();
        const place = shared.group orelse return;
        if (place >= applied.len) return;
        var arena: std.heap.ArenaAllocator = .init(shared.gpa);
        defer arena.deinit();
        const kept = [_][]const t.RepositoryGroup{ applied[0..place], applied[place + 1 ..] };
        const list = must(std.mem.concat(arena.allocator(), t.RepositoryGroup, &kept));
        shared.applyGroups(list);
        shared.group = if (list.len == 0) null else @min(place, list.len - 1);
    }

    /// The pane Repositories selects the group at `place`, where the list has one.
    pub fn selectGroup(shared: *Shared, place: u32) void {
        if (place < shared.repositoryGroups().len) shared.group = place;
    }

    /// The repository `repository` is in the group at `place` from now on, at its end, or in none
    /// for null.
    pub fn moveToGroup(shared: *Shared, repository: []const u8, place: ?u32) void {
        const applied = shared.repositoryGroups();
        if (place) |p| if (p >= applied.len) return;
        var arena: std.heap.ArenaAllocator = .init(shared.gpa);
        defer arena.deinit();
        shared.applyGroups(regrouped(arena.allocator(), applied, repository, place));
    }

    /// The repository `repository`, which GitDesk forgot, is in no group, saved or applied: the
    /// saved state took it out of its group as it forgot it.
    pub fn ungroup(shared: *Shared, repository: []const u8) void {
        var arena: std.heap.ArenaAllocator = .init(shared.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        if (shared.groups.get()) |saved| shared.groups.set(shared.gpa, regrouped(a, saved, repository, null));
        if (shared.pending_groups.get()) |waiting| {
            shared.pending_groups.set(shared.gpa, regrouped(a, waiting, repository, null));
        }
    }

    /// The group the repository `repository` is in, by its place among the groups applied; null
    /// for none.
    pub fn groupOf(shared: *const Shared, repository: []const u8) ?u32 {
        for (shared.repositoryGroups(), 0..) |group, place| {
            for (group.repositories) |path| if (eql(path, repository)) return @intCast(place);
        }
        return null;
    }

    // ---- the tools the person added (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md) ----

    /// The tools the person added as they are applied: those saved, with a change that waits to be
    /// saved over them.
    pub fn customTools(shared: *const Shared) []const t.CustomTool {
        return shared.pending_tools.get() orelse shared.settings.customTools;
    }

    /// The place of the tool the sheet Custom Tools has selected, where the list applied has it.
    pub fn customToolSelected(shared: *const Shared) ?u32 {
        const place = shared.custom_tool orelse return null;
        return if (place < shared.customTools().len) place else null;
    }

    /// The fields of the sheet Custom Tools: those of the tool selected as it is applied, a command
    /// it has none of empty; all empty while none is selected.
    pub fn customToolFields(shared: *const Shared) t.CustomToolFields {
        const place = shared.customToolSelected() orelse return .initial;
        const tool = shared.customTools()[place];
        return .{
            .name = tool.name,
            .diff = tool.diff orelse "",
            .merge = tool.merge orelse "",
            .trustsExitCode = tool.trustsExitCode,
        };
    }

    /// The tools applied are `list` from now on: they wait to be saved, unless they are those
    /// saved and no call writes others.
    fn applyCustomTools(shared: *Shared, list: []const t.CustomTool) void {
        if (shared.pending_tools.get() == null and sameTools(list, shared.settings.customTools)) return;
        shared.pending_tools.set(shared.gpa, list);
    }

    /// The tool selected takes `fields`, those of the sheet that are not null: a command that is
    /// empty is none.
    pub fn applyCustomTool(shared: *Shared, fields: t.CustomToolFields) void {
        const place = shared.customToolSelected() orelse return;
        var list = must(shared.gpa.dupe(t.CustomTool, shared.customTools()));
        defer shared.gpa.free(list);
        const tool = &list[place];
        if (fields.name) |name| tool.name = name;
        if (fields.diff) |cmd| tool.diff = if (cmd.len == 0) null else cmd;
        if (fields.merge) |cmd| tool.merge = if (cmd.len == 0) null else cmd;
        if (fields.trustsExitCode) |trusts| tool.trustsExitCode = trusts;
        shared.applyCustomTools(list);
    }

    /// A new tool ends the list, with a name and an id no other has and no command, and is
    /// selected. Its id is none the settings name either, so that a diff or merge tool removed
    /// while chosen stays one that isn't found.
    pub fn addCustomTool(shared: *Shared) void {
        const applied = shared.customTools();
        var arena: std.heap.ArenaAllocator = .init(shared.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        // The ids the settings name, saved and applied.
        var named: std.ArrayList([]const u8) = .empty;
        const waiting = shared.pending.get() orelse t.AppSettingsFields{};
        inline for (.{ "diffTool", "mergeTool" }) |kind| {
            if (@field(shared.settings, kind)) |program| must(named.append(a, program.id));
            if (@field(waiting, kind)) |choice| switch (choice) {
                .default => {},
                .program => |id| must(named.append(a, id)),
            };
        }
        const tool: t.CustomTool = .{
            .id = forms.newToolId(a, applied, named.items),
            .name = forms.newName(a, "New Tool", applied),
        };
        const list = must(std.mem.concat(a, t.CustomTool, &.{ applied, &.{tool} }));
        shared.applyCustomTools(list);
        shared.custom_tool = @intCast(list.len - 1);
    }

    /// The tool selected leaves the list, and the one after it is selected, else the one before it,
    /// else none.
    pub fn removeCustomTool(shared: *Shared) void {
        const applied = shared.customTools();
        const place = shared.customToolSelected() orelse return;
        var arena: std.heap.ArenaAllocator = .init(shared.gpa);
        defer arena.deinit();
        const kept = [_][]const t.CustomTool{ applied[0..place], applied[place + 1 ..] };
        const list = must(std.mem.concat(arena.allocator(), t.CustomTool, &kept));
        shared.applyCustomTools(list);
        shared.custom_tool = if (list.len == 0) null else @min(place, list.len - 1);
    }

    /// The sheet Custom Tools selects the tool at `place`, where the list has one.
    pub fn selectCustomTool(shared: *Shared, place: u32) void {
        if (place < shared.customTools().len) shared.custom_tool = place;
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

    /// Whether the sidebar lists `section`, as View last showed or hid it.
    pub fn shows(shared: *const Shared, section: t.SidebarSection) bool {
        return shared.sections.get(section);
    }

    /// View shows `section` where it was hidden, and hides it where it was shown; it waits to be
    /// saved.
    pub fn toggleSection(shared: *Shared, section: t.SidebarSection) void {
        shared.sections.set(section, !shared.sections.get(section));
        shared.sections_wait = true;
    }

    /// The parts of the sidebar shown are those `settings` saved.
    pub fn showSections(shared: *Shared, settings: t.StateSettings) void {
        for (std.enums.values(t.SidebarSection)) |section| shared.sections.set(section, settings.shows(section));
    }

    /// The settings the conditions read: those saved, with the parts of the sidebar shown now.
    pub fn liveSettings(shared: *const Shared) t.StateSettings {
        var settings = shared.settings;
        for (std.enums.values(t.SidebarSection)) |section| settings.setShows(section, shared.shows(section));
        return settings;
    }

    /// git's global config holds what `written` set, as a call of the settings wrote it. The key to
    /// sign with is written as `user.signingKey` and then `gpg.format`: its kind is taken as the
    /// second is written.
    pub fn configWritten(shared: *Shared, written: t.ConfigValue) void {
        const was: t.Identity = shared.identity.get() orelse .{ .name = "", .email = "" };
        var signing: t.Signing = shared.globalSigning();
        switch (written.key) {
            .userName => return shared.identity.set(shared.gpa, .{ .name = written.value, .email = was.email }),
            .userEmail => return shared.identity.set(shared.gpa, .{ .name = was.name, .email = written.value }),
            .initDefaultBranch => return shared.default_branch.set(shared.gpa, written.value),
            .commitGpgSign => signing.commits = eql(written.value, "true"),
            .tagGpgSign => signing.tags = eql(written.value, "true"),
            // The kind is read before the key is set: a literal assigned to an optional marks it
            // set before its fields are made, so a key that was none, read within the literal,
            // would lend the undefined kind of no key.
            .userSigningKey => {
                const format: t.SigningFormat = if (signing.key) |key| key.format else .openpgp;
                signing.key = if (written.value.len == 0) null else .{ .format = format, .id = written.value };
            },
            .gpgFormat => if (signing.key) |*key| {
                key.format = std.meta.stringToEnum(t.SigningFormat, written.value) orelse .openpgp;
            },
            .gpgSshAllowedSignersFile => signing.allowedSigners = if (written.value.len == 0) null else written.value,
        }
        shared.signing.set(shared.gpa, signing);
    }

    /// How git's global config signs: nothing until it was read.
    pub fn globalSigning(shared: *const Shared) t.Signing {
        return shared.signing.get() orelse .{};
    }

    /// A call of the settings that wrote `request` is done: what waits and is now saved waits no
    /// more. What was applied since, and differs, waits for the call that follows it.
    pub fn settingsSaved(shared: *Shared, request: t.AppSettingsRequest) void {
        if (request.repositoryGroups) |written| if (shared.pending_groups.get()) |waiting| {
            if (sameGroups(written.groups, waiting)) shared.pending_groups.clear();
        };
        if (request.settings) |written| {
            if (written.pane == shared.pane) shared.pane_waits = false;
            const same = for (std.enums.values(t.SidebarSection)) |section| {
                if (written.shows(section) != shared.shows(section)) break false;
            } else true;
            if (same) shared.sections_wait = false;
            if (shared.pending_templates.get()) |waiting| {
                if (sameTemplates(written.commitTemplates, waiting)) shared.pending_templates.clear();
            }
            if (shared.pending_tools.get()) |waiting| {
                if (sameTools(written.customTools, waiting)) shared.pending_tools.clear();
            }
        }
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

    /// A change of the settings failed to save: nothing waits any more, and the settings and the
    /// sidebar show what was saved.
    pub fn settingsNotSaved(shared: *Shared) void {
        shared.pending.clear();
        shared.pane_waits = false;
        shared.sections_wait = false;
        shared.showSections(shared.settings);
        shared.pending_templates.clear();
        const saved = shared.settings.commitTemplates.len;
        if (shared.template) |place| if (place >= saved) {
            shared.template = if (saved == 0) null else @intCast(saved - 1);
        };
        shared.pending_groups.clear();
        const groups = shared.repositoryGroups().len;
        if (shared.group) |place| if (place >= groups) {
            shared.group = if (groups == 0) null else @intCast(groups - 1);
        };
        shared.pending_tools.clear();
        const tools = shared.settings.customTools.len;
        if (shared.custom_tool) |place| if (place >= tools) {
            shared.custom_tool = if (tools == 0) null else @intCast(tools - 1);
        };
    }

    // ---- the drafts ----

    /// The draft of the working tree `work_tree`; null where it has none, an empty form.
    pub fn draftOf(shared: *const Shared, work_tree: []const u8) ?Draft {
        for (shared.drafts.get() orelse &.{}) |kept| if (eql(kept.work_tree, work_tree)) return kept.draft;
        return null;
    }

    /// The draft of `work_tree`, of the repository `repository`, is `d` from now on, a copy of it; an
    /// empty one is no draft.
    pub fn setDraft(shared: *Shared, work_tree: []const u8, repository: []const u8, d: Draft) void {
        const kept: KeptDraft = .{ .work_tree = work_tree, .repository = repository, .draft = d };
        shared.drafts.setAllBut(shared.gpa, &.{"work_tree"}, work_tree, if (d.isEmpty()) null else kept);
        Always.at(.draft_kept_as_set, Draft.same(shared.draftOf(work_tree) orelse .{}, d));
    }

    /// The working tree `work_tree` has no draft from now on: it is gone.
    pub fn dropDraft(shared: *Shared, work_tree: []const u8) void {
        shared.setDraft(work_tree, work_tree, .{});
    }

    /// The working trees of `repository`, its own folder among them, have no draft from now on:
    /// it left the list.
    pub fn dropDraftsOf(shared: *Shared, repository: []const u8) void {
        shared.drafts.setAllBut(shared.gpa, &.{ "repository", "work_tree" }, repository, null);
        Always.at(.drafts_of_a_repository_gone_with_it, shared.draftOf(repository) == null);
    }

    pub fn deinit(shared: *Shared) void {
        shared.repositories.clear();
        shared.aliases.clear();
        shared.open_worktrees.clear();
        shared.identity.clear();
        shared.default_branch.clear();
        shared.signing.clear();
        shared.signing_keys.clear();
        shared.programs.clear();
        shared.compare_tools.clear();
        shared.settings_held.clear();
        shared.pending.clear();
        shared.pending_templates.clear();
        shared.groups.clear();
        shared.pending_groups.clear();
        shared.pending_tools.clear();
        shared.opens.clear();
        shared.handoff.clear();
        shared.home.clear();
        shared.config_home.clear();
        shared.tags_to_push.clear();
        shared.pinned_branches.clear();
        shared.drafts.clear();
        shared.command_line_tool.clear();
        shared.arrival.clear();
    }
};

/// The two lists hold the same templates, in the same order.
fn sameTemplates(x: []const t.CommitTemplate, y: []const t.CommitTemplate) bool {
    if (x.len != y.len) return false;
    for (x, y) |one, other| if (!eql(one.name, other.name) or !eql(one.text, other.text)) return false;
    return true;
}

/// The two lists hold the same groups, each with the same name and repositories, in the same order.
fn sameGroups(x: []const t.RepositoryGroup, y: []const t.RepositoryGroup) bool {
    if (x.len != y.len) return false;
    for (x, y) |one, other| {
        if (!eql(one.name, other.name) or one.repositories.len != other.repositories.len) return false;
        for (one.repositories, other.repositories) |a, b| if (!eql(a, b)) return false;
    }
    return true;
}

/// `groups` with `repository` at the end of the group at `place` and in no other, or in none for
/// null, allocated in `a`.
fn regrouped(
    a: Allocator,
    groups: []const t.RepositoryGroup,
    repository: []const u8,
    place: ?u32,
) []const t.RepositoryGroup {
    const list = must(a.dupe(t.RepositoryGroup, groups));
    for (list, 0..) |*group, i| {
        var kept: std.ArrayList([]const u8) = .empty;
        for (group.repositories) |path| if (!eql(path, repository)) must(kept.append(a, path));
        if (place) |p| if (p == i) must(kept.append(a, repository));
        group.repositories = kept.items;
    }
    return list;
}

/// The two lists hold the same tools, in the same order.
fn sameTools(x: []const t.CustomTool, y: []const t.CustomTool) bool {
    if (x.len != y.len) return false;
    for (x, y) |one, other| {
        if (!eql(one.id, other.id) or !eql(one.name, other.name)) return false;
        if (!optionalEql(one.diff, other.diff) or !optionalEql(one.merge, other.merge)) return false;
        if (one.trustsExitCode != other.trustsExitCode) return false;
    }
    return true;
}

/// A working tree a call read for a window that opens, and its status.
pub const Handoff = struct {
    open: t.OpenRepository,
    status: t.Status,
};

/// The commit form of a working tree: its message, the options of its next commit, and amend mode.
/// Each working tree has its own while the app runs, which a window that shows it shows, and none is
/// saved (docs/adr/0235-what-gitdesk-saves-on-disk.md).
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
