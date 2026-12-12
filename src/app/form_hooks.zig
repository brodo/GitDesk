//! The forms of a window as the hooks see them: the edits a shell sends and the fields they touch,
//! the checks of a form's values against the model, what a view's form opens with and what
//! closing the view ends, and a field of the app's settings applied as it changes
//! (docs/adr/index.md#0101). The functions are the window's (`core.Window`), which names each;
//! the values are checked by `app/forms.zig`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const texts = @import("texts.zig");
const M = core.M;
const t = core.t;
const Rt = core.Rt;
const OpError = core.OpError;
const must = uim.must;
const Always = uim.Always;
const eql = core.eql;
/// The model of the window whose forms they are.
const Window = core.Window;

fn facts(app: *const Window) forms.Facts {
    const s = app.st();
    return .{
        .branch = s.branch,
        .branches = s.branches,
        .shown = if (app.showsOther()) app.shownLocal() else null,
        .showsRemote = if (app.shownBranch()) |shown| shown.remote != null else false,
        .repositories = app.repositoryList(),
        .home = app.shared.home.get(),
        .commits = app.loadedCommits(),
        .worktrees = s.worktrees,
        .remoteUrl = if (app.repository_settings.get()) |read| read.remoteUrl else null,
        .remotes = s.remotes,
        .submodules = s.submodules,
        .editedRemote = app.edited_remote.get(),
        .startPrefix = if (app.git_flow_start) |kind|
            (if (s.gitFlow) |flow| flow.prefixes.of(kind) else null)
        else
            null,
        .finishTags = if (app.git_flow_finish) |kind| kind.released() else false,
        .found = app.shared.found(),
        .settings = app.shared.settings,
        .groups = app.shared.repositoryGroups(),
        .group = app.shared.group,
        .counts = s.branchCounts,
        .issues = app.issues.get() orelse .{},
        .unrelated = if (app.merge_preview.get()) |preview|
            (if (preview.merge) |merge| (if (merge == .unrelated) preview.branch else null) else null)
        else
            null,
    };
}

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
    touchAll(app, form);
}

/// Every field of `form` counts as touched.
pub fn touchAll(app: *Window, form: M.Form) void {
    app.touched.set(form, .full);
}

/// The values of `form` as the model holds them, checked against the
/// model as it is now. The runtime asks for the form of the top view,
/// which is open. A field that is empty and untouched is quiet: it says
/// nothing yet, and the form is still not valid; so is the branch of a
/// merge or a rebase that brings nothing, which the status line words.
pub fn validate(app: *const Window, a: Allocator, comptime form: M.Form, _: M.WindowRef) Rt.Checked(form) {
    const values = app.forms.get(form) orelse uim.FormStore(M).initial(form);
    const known = facts(app);
    var checked = forms.validate(a, form, known, values);
    forms.quietUntouched(form, &checked, app.touched.get(form));
    forms.quietBringsNothing(form, known, &checked);
    // A list of the workflow states as it opened saves nothing: Save is not offered, and nothing
    // shows.
    if (comptime form == .EditColumnsDialog) if (app.columnsUnchanged()) {
        checked.errors.columns = null;
        checked.quiet.columns = true;
    };
    return checked;
}

/// The form a call of `op` submits: the one its action submitted, `submitted`, or the one a
/// confirmation in between leaves under it. Null for a call that submits none.
pub fn submits(comptime op: M.Operation, submitted: ?M.Form) ?M.Form {
    return submitted orelse switch (op) {
        // A commit confirmed in a dialog is still made from the commit message,
        // and a rebase confirmed in one onto the base its dialog holds.
        .@"Op.Commit", .@"Op.AmendCommit" => .CommitMessageForm,
        .@"Op.Rebase", .@"Op.StashAndRebase" => .RebaseDialog,
        // A squash confirmed in a dialog, with the message its dialog holds.
        .@"Op.StashAndSquash" => .SquashDialog,
        // An edit of a message confirmed in a dialog, with the message its dialog holds.
        .@"Op.EditCommitMessage", .@"Op.StashAndEditMessage" => .EditCommitMessageDialog,
        else => null,
    };
}

/// Checks the form the call of `op` submits again, as the request is
/// built (ADR 0005). The error to fail with, if it is not valid.
pub fn recheck(app: *const Window, a: Allocator, comptime op: M.Operation, submitted: ?M.Form) ?OpError {
    const form = submits(op, submitted) orelse return null;
    switch (form) {
        inline else => |f| {
            const values = app.forms.get(f) orelse return null;
            const checked = forms.validate(a, f, facts(app), values);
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
    // The review of the branches opens with those fully merged picked.
    if (comptime view == .BranchesReviewDialog) app.pickMergedForReview();
    const shared = app.shared;
    switch (view) {
        // What the model knows: the identity from git's config, loaded at start.
        .WelcomeConfigureGit => if (shared.identity.get()) |identity| {
            app.forms.edit(.WelcomeConfigureGit, .{ .name = identity.name, .email = identity.email });
        },
        // The settings the core keeps, the identity (ADR 0119), and the branch a new repository
        // starts on, with what waits to be saved over them (ADR 0260).
        .AppSettingsDialog => app.forms.edit(.AppSettingsDialog, shared.appliedFields()),
        // The tool selected, as it is applied (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
        .CustomToolsDialog => app.forms.edit(.CustomToolsDialog, shared.customToolFields()),
        // What the repository has, as it was read just before (ADR 0121): a local config where it
        // has a name and email or a signing of its own, whose fields show the global config's
        // where it has none of them.
        .RepositorySettingsDialog => if (app.repository_settings.get()) |read| {
            const local = read.identity;
            const signing = read.signing orelse shared.globalSigning();
            app.forms.edit(.RepositorySettingsDialog, .{
                .remoteUrl = read.remoteUrl orelse "",
                .ignored = read.ignored,
                .gitConfig = if (local != null or read.signing != null) .local else .global,
                .name = if (local) |who| who.name else if (shared.identity.get()) |who| who.name else "",
                .email = if (local) |who| who.email else if (shared.identity.get()) |who| who.email else "",
                .signCommits = signing.commits,
                .signTags = signing.tags,
                .signingKey = forms.keyChoiceOf(signing.key),
                .allowedSigners = signing.allowedSigners orelse "",
            });
        },
        // What a dialog that makes or adds a repository made is not made yet. The dialog that
        // creates one, opened by the one that adds one, starts where its params say, which
        // fill its fields of their names (`given`).
        .AddLocalRepositoryDialog, .CloneRepositoryDialog => {
            app.made = false;
            // A request from outside GitDesk that opened it fills it: the folder to add, the URL
            // to clone (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
            const asked: t.Arrival = if (view == .AddLocalRepositoryDialog) .addLocal else .clone;
            if (shared.arrival.get()) |found| if (found.repository == null and found.shows == asked) {
                const value = found.value orelse "";
                if (view == .AddLocalRepositoryDialog) {
                    app.forms.edit(.AddLocalRepositoryDialog, .{ .path = value });
                } else app.forms.edit(.CloneRepositoryDialog, .{ .source = value });
                shared.arrival.clear();
            };
        },
        // The license names this year, of the shell's time zone, as GitHub Desktop's names the
        // current year; the person may type another (ADR 0272).
        .CreateRepositoryDialog => {
            app.made = false;
            var buffer: [24]u8 = undefined; // the digits of any i64, with its sign
            const year = texts.yearOf(shared.now, shared.utc_offset);
            const digits = std.fmt.bufPrint(&buffer, "{d}", .{year}) catch unreachable;
            app.forms.edit(.CreateRepositoryDialog, .{ .year = digits });
        },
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
        // The message the commit has, its summary and its description, as an amend opens with it.
        .EditCommitMessageDialog => if (app.commitOf(params.sha)) |commit| {
            app.forms.edit(.EditCommitMessageDialog, .{
                .summary = commit.summary,
                .description = commit.description orelse "",
            });
        },
        // The workflow states the settings name, each as it is.
        .EditColumnsDialog => app.presetColumns(),
        // The detail's form opens with no text edited (docs/adr/0286-issues-are-an-area-of-the-window.md).
        .IssuesView => app.issues_area.editing = .empty,
        .ReflogView => app.reflog_open = true,
        .BranchContextMenu => app.menu_branch.set(app.gpa, params.branch),
        .RemoteBranchContextMenu => app.menu_remote_branch.set(app.gpa, params),
        .SwitchBranchDialog => app.switch_asked = true,
        // A repository without a remote is proposed origin, as `git clone` names the one it adds.
        .AddRemoteDialog => if (app.st().remotes.len == 0) app.forms.edit(.AddRemoteDialog, .{ .name = "origin" }),
        // git-flow's setup as the repository keeps it; else git-flow's defaults, with the default
        // branch as the production branch, as `git flow init -d` takes main or master
        // (docs/adr/0300-branches-follow-a-workflow.md).
        .GitFlowSetupDialog => {
            const s = app.st();
            const prefixes = if (s.gitFlow) |flow| flow.prefixes else t.GitFlowPrefixes{};
            app.forms.edit(.GitFlowSetupDialog, .{
                .production = if (s.gitFlow) |flow| flow.production else s.defaultBranch,
                .development = if (s.gitFlow) |flow| flow.development else "develop",
                .feature = prefixes.feature,
                .bugfix = prefixes.bugfix,
                .release = prefixes.release,
                .hotfix = prefixes.hotfix,
                .versionTag = prefixes.versionTag,
            });
        },
        .GitFlowStartDialog => app.git_flow_start = params.kind,
        // A release and a hotfix are tagged by the version tag's prefix and their version, the
        // name after their prefix, as `git flow release finish` names the tag.
        .GitFlowFinishDialog => finish: {
            const s = app.st();
            const flow = s.gitFlow orelse break :finish;
            const branch = params.branch orelse s.branch;
            const kind = flow.kindOf(branch) orelse break :finish;
            app.git_flow_finish = kind;
            if (!kind.released()) break :finish;
            var arena: std.heap.ArenaAllocator = .init(app.gpa);
            defer arena.deinit();
            const version = branch[flow.prefixes.of(kind).len..];
            const name = must(std.mem.concat(arena.allocator(), u8, &.{ flow.prefixes.versionTag, version }));
            app.forms.edit(.GitFlowFinishDialog, .{ .tagName = name });
        },
        // The name and the URL the remote has.
        .RenameRemoteDialog => {
            app.edited_remote.set(app.gpa, params.remote);
            app.forms.edit(.RenameRemoteDialog, .{ .name = params.remote });
        },
        .EditRemoteUrlDialog => {
            app.edited_remote.set(app.gpa, params.remote);
            const remote = forms.remoteOf(app.st().remotes, params.remote);
            app.forms.edit(.EditRemoteUrlDialog, .{ .url = if (remote) |known| known.url orelse "" else "" });
        },
        else => {},
    }
    switch (view) {
        .CloneRepositoryDialog, .CreateRepositoryDialog, .AddWorktreeDialog => proposeFolder(app, M.formOf(view).?),
        else => {},
    }
    // A view with a form opens with its form open, none of its fields touched.
    if (comptime M.formOf(view)) |form| if (form != .CommitMessageForm) {
        Always.at(
            .form_opens_untouched_with_its_view,
            app.forms.get(form) != null and app.touched.get(form).count() == 0,
        );
    };
    app.consistent();
}

/// The folder of `form`, which makes a repository or a worktree, is the default folder of the
/// person's home where its params named none, as GitHub Desktop's dialogs start from
/// `getDefaultDir`; it stays empty where the shell names no home.
fn proposeFolder(app: *Window, comptime form: M.Form) void {
    const values = app.forms.get(form).?;
    if (forms.trimmed(values.path).len != 0) return;
    const home = app.shared.home.get() orelse return;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    var fields: M.FieldsOf(form) = .{};
    fields.path = forms.inFolder(arena.allocator(), null, home, t.default_folder);
    app.forms.edit(form, fields);
}

pub fn onClose(app: *Window, comptime view: M.View, _: M.WindowRef, params: M.ViewParamsOf(view)) void {
    if (comptime M.formOf(view)) |form| {
        if (form != .CommitMessageForm) {
            app.forms.close(form);
            app.untouch(form);
        }
    }
    switch (view) {
        .ReflogView => app.reflog_open = false,
        .BranchContextMenu => app.menu_branch.clear(),
        .RemoteBranchContextMenu => app.menu_remote_branch.clear(),
        .RenameRemoteDialog, .EditRemoteUrlDialog => app.edited_remote.clear(),
        .GitFlowStartDialog => app.git_flow_start = null,
        .GitFlowFinishDialog => app.git_flow_finish = null,
        // What it foresaw of the branch picked; one it reads still is dropped as it arrives.
        .MergeDialog, .RebaseDialog => app.merge_preview.clear(),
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
            // The pull or the revert it asked about runs, or was cancelled.
            .pullMerge, .revert => app.in_the_way.clear(),
            else => {},
        },
        else => {},
    }
    // A view with a form closes with its form, but for the commit message, which stays open.
    if (comptime M.formOf(view)) |form| if (form != .CommitMessageForm) {
        Always.at(.form_closes_with_its_view, app.forms.get(form) == null);
    };
    app.consistent();
}

/// A field of the settings applied, by `settings.apply`: its value waits to be saved where it
/// is valid; one that is not shows its error and waits for nothing
/// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
pub fn applySetting(app: *Window, field: t.SettingsField) void {
    const values = app.forms.get(.AppSettingsDialog) orelse return;
    var arena: ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const checked = forms.validate(a, .AppSettingsDialog, facts(app), values);
    // Left or changed, its error shows.
    app.touched.getPtr(.AppSettingsDialog).set(@backingInt(field));
    switch (field) {
        inline else => |f| {
            const name = @tagName(f);
            if (@field(checked.errors, name) != null) return;
            const value = @field(values, name) orelse return;
            // What git takes: the name, the email and the path of the allowed signers without the
            // white space around them, the branch as it will be saved.
            const normal = switch (f) {
                .name, .email, .allowedSigners, .templateName, .groupName => forms.trimmed(value),
                .defaultBranch => forms.sanitizeRef(a, value),
                else => value,
            };
            // The name and the text are of the commit template selected, which the list of them
            // takes (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
            switch (f) {
                .templateName, .templateText => app.shared.applyTemplate(f, normal),
                // And the name of the group selected (ADR 0296).
                .groupName => app.shared.renameGroup(normal),
                else => app.shared.apply(f, normal),
            }
            // A text field left shows what is saved of it: "my trunk" as my-trunk.
            if (comptime @TypeOf(value) == []const u8) if (!eql(normal, value)) {
                var shown: t.AppSettingsFields = .{};
                @field(shown, name) = normal;
                app.forms.edit(.AppSettingsDialog, shown);
            };
        },
    }
}

/// What the pane Templates does to GitDesk's commit templates: adds one, removes the one selected,
/// or selects the one at a place.
pub const TemplateChange = union(enum) { add, remove, select: u32 };

/// The pane Templates changed the templates or the one selected: the form of this window shows the
/// name and the message of the one selected then, untouched, whatever was typed and not applied
/// (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
pub fn showTemplate(app: *Window, change: TemplateChange) void {
    const shared = app.shared;
    switch (change) {
        .add => shared.addTemplate(),
        .remove => shared.removeTemplate(),
        .select => |place| shared.selectTemplate(place),
    }
    if (app.forms.get(.AppSettingsDialog) == null) return;
    const applied = shared.appliedFields();
    app.forms.edit(.AppSettingsDialog, .{ .templateName = applied.templateName, .templateText = applied.templateText });
    const touched = app.touched.getPtr(.AppSettingsDialog);
    touched.unset(@backingInt(t.SettingsField.templateName));
    touched.unset(@backingInt(t.SettingsField.templateText));
}

/// What the pane Repositories does to the groups: adds one, removes the one selected, or selects
/// the one at a place.
pub const GroupChange = union(enum) { add, remove, select: u32 };

/// The pane Repositories changed the groups or the one selected: the form of this window shows the
/// name of the one selected then, untouched, whatever was typed and not applied
/// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
pub fn showGroup(app: *Window, change: GroupChange) void {
    const shared = app.shared;
    switch (change) {
        .add => shared.addGroup(),
        .remove => shared.removeGroup(),
        .select => |place| shared.selectGroup(place),
    }
    if (app.forms.get(.AppSettingsDialog) == null) return;
    app.forms.edit(.AppSettingsDialog, .{ .groupName = shared.appliedFields().groupName });
    app.touched.getPtr(.AppSettingsDialog).unset(@backingInt(t.SettingsField.groupName));
}

/// A field of the sheet Custom Tools applied, by `customTool.apply`: the tool selected takes it
/// where it is valid, and it waits to be saved; one that is not shows its error and waits for
/// nothing. A name is taken without the white space around it, a command as it is typed, and an
/// empty one is none (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
pub fn applyCustomTool(app: *Window, field: t.CustomToolField) void {
    const values = app.forms.get(.CustomToolsDialog) orelse return;
    var arena: ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const checked = forms.validate(arena.allocator(), .CustomToolsDialog, facts(app), values);
    app.touched.getPtr(.CustomToolsDialog).set(@backingInt(field));
    switch (field) {
        inline else => |f| {
            const name = @tagName(f);
            if (@field(checked.errors, name) != null) return;
            const value = @field(values, name) orelse return;
            var applied: t.CustomToolFields = .{};
            @field(applied, name) = if (comptime f == .name) forms.trimmed(value) else value;
            app.shared.applyCustomTool(applied);
            // A name left shows what is saved of it.
            if (comptime f == .name) if (!eql(applied.name.?, value)) {
                app.forms.edit(.CustomToolsDialog, .{ .name = applied.name });
            };
        },
    }
}

/// What the sheet Custom Tools does to the tools the person added: adds one, removes the one
/// selected, or selects the one at a place.
pub const CustomToolChange = union(enum) { add, remove, select: u32 };

/// The sheet Custom Tools changed the tools or the one selected: its form, where this window has
/// it, shows the fields of the one selected then, untouched, whatever was typed and not applied
/// (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
pub fn showCustomTool(app: *Window, change: CustomToolChange) void {
    const shared = app.shared;
    switch (change) {
        .add => shared.addCustomTool(),
        .remove => shared.removeCustomTool(),
        .select => |place| shared.selectCustomTool(place),
    }
    if (app.forms.get(.CustomToolsDialog) == null) return;
    app.forms.edit(.CustomToolsDialog, shared.customToolFields());
    app.untouch(.CustomToolsDialog);
}

/// A change of the settings failed to save, or ended unsaved: nothing waits, and the forms, where
/// this window has them, show what was saved.
pub fn settingsNotSaved(app: *Window) void {
    app.shared.settingsNotSaved();
    if (app.forms.get(.CustomToolsDialog) != null) {
        app.forms.edit(.CustomToolsDialog, app.shared.customToolFields());
        app.untouch(.CustomToolsDialog);
    }
    if (app.forms.get(.AppSettingsDialog) == null) return;
    app.forms.edit(.AppSettingsDialog, app.shared.savedFields());
    app.untouch(.AppSettingsDialog);
}
