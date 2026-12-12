//! The commit form of the working tree a window has open: it shows the draft of that working tree,
//! which the app core keeps in what every window shares (`Shared.drafts`, app/shared.zig), and none
//! of which is saved (docs/adr/0235-what-gitdesk-saves-on-disk.md). The functions are the
//! window's, which names each.

const std = @import("std");
const Always = @import("uim").Always;
const core = @import("../app.zig");
const forms = @import("forms.zig");
const Draft = @import("shared.zig").Draft;
const t = core.t;
/// The model of a window, whose commit form shows a draft.
const Window = core.Window;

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
    Always.at(.commit_form_shows_the_draft, Draft.same(app.draft(), d));
}

/// An empty commit form, which no edit touched, starts from the commit template of the working
/// tree open, as `git commit` fills its editor with it: not in amend mode, which starts from the
/// commit it amends, nor while an operation waits, whose message git takes in its place. The
/// core sets it, and nothing of it is touched.
pub fn startFromTemplate(app: *Window) void {
    const s = app.status.get() orelse return;
    const template = s.commitTemplate orelse return;
    if (s.operation != null or app.amending()) return;
    const d = app.draft();
    if (d.summary.len != 0 or d.description.len != 0 or d.touched.count() != 0) return;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const message = forms.templateMessage(arena.allocator(), template);
    if (message.summary.?.len == 0 and message.description.?.len == 0) return;
    app.forms.edit(.CommitMessageForm, message);
}

/// The commit form takes the commit template `pick` names, as an empty one starts from git's, in
/// place of what it held: git's while the status read one, GitDesk's where the settings have one
/// at its place. The core sets it, and nothing of it is touched
/// (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
pub fn pickTemplate(app: *Window, pick: t.CommitTemplatePick) void {
    const text = switch (pick.source) {
        .git => (app.status.get() orelse return).commitTemplate orelse return,
        .gitdesk => gitdesk: {
            const list = app.shared.templates();
            if (pick.place >= list.len) return;
            break :gitdesk list[pick.place].text;
        },
    };
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    app.forms.edit(.CommitMessageForm, forms.templateMessage(arena.allocator(), text));
    app.untouch(.CommitMessageForm);
    app.template_pick.set(app.gpa, app.forms.get(.CommitMessageForm).?);
}

/// The placeholder a shell selects after the last pick of a template, of `summary` and
/// `description`, those of what the form holds: the first, while the form holds what the pick set
/// (docs/adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md).
pub fn placeholderToSelect(
    app: *const Window,
    summary: []const t.Placeholder,
    description: []const t.Placeholder,
) ?t.PlaceholderSelection {
    const picked = app.template_pick.get() orelse return null;
    const message = app.forms.get(.CommitMessageForm).?;
    const same = std.mem.eql(u8, picked.summary.?, message.summary orelse "") and
        std.mem.eql(u8, picked.description.?, message.description orelse "");
    if (!same) return null;
    const field: t.CommitMessageField = if (summary.len != 0)
        .summary
    else if (description.len != 0)
        .description
    else
        return null;
    return .{ .field = field, .place = 0, .pick = app.template_pick.changes };
}

/// The working tree whose draft the commit form is: the one open, of a repository the list
/// holds. A window whose repository left the list, as a removal that stopped with its window
/// closing leaves it, keeps none.
pub fn draftTree(app: *const Window) ?[]const u8 {
    const tree = app.workTree() orelse return null;
    return if (forms.contains(app.repositoryList(), app.current.get().?)) tree else null;
}

/// The draft of the working tree open is what the commit form holds.
pub fn keepDraft(app: *const Window) void {
    const tree = draftTree(app) orelse return;
    const d = app.draft();
    if (Draft.same(app.shared.draftOf(tree) orelse .{}, d)) return;
    app.shared.setDraft(tree, app.current.get().?, d);
}

/// The commit form shows the draft of the working tree open, where it shows another.
pub fn takeDraft(app: *Window) void {
    const tree = draftTree(app) orelse return;
    const kept = app.shared.draftOf(tree) orelse Draft{};
    if (!Draft.same(app.draft(), kept)) app.showDraft(kept);
}

/// The commit form shows the draft of the working tree open, where it keeps one.
pub fn showsItsDraft(app: *const Window) bool {
    const tree = draftTree(app) orelse return true;
    return Draft.same(app.draft(), app.shared.draftOf(tree) orelse .{});
}
