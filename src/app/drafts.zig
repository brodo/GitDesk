//! The drafts: the commit form of each working tree, which every window that shows the working
//! tree shows, and none of which is saved (docs/adr/index.md#0235). The app core keeps them in
//! what every window shares (`core.Shared`), and a window's commit form shows the draft of its
//! working tree; the functions are theirs, which name each.

const std = @import("std");
const assert = std.debug.assert;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const t = core.t;
const must = uim.must;
const eql = core.eql;
const optionalEql = core.optionalEql;
const Shared = core.Shared;
/// The model of a window, whose commit form shows a draft.
const Window = core.Window;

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

// ---- the drafts every window shares ----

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

// ---- the commit form of the working tree a window has open ----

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
