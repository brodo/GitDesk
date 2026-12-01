//! The filter of the changed files of the working tree a window has open: a text and the
//! options that are on, which files show, and what the filter hides
//! (docs/adr/index.md#0153). The functions are the window's (`core.Window`), which names each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const t = core.t;
const must = uim.must;
const eql = core.eql;
const Held = @import("held.zig").Held;
/// The model of the window the filter is of.
const Window = core.Window;

/// The filter of the changed files of the working tree open: a text and the options that are on.
/// It is not saved, and is empty again when another working tree opens.
pub const Filter = struct {
    text: Held([]const u8) = .{},
    options: std.EnumSet(t.FilterOption) = .empty,
};

/// The text of the filter, empty for none.
pub fn filterText(app: *const Window) []const u8 {
    return app.filter.text.get() orelse "";
}

/// Whether `option` holds for the changed file `change`, whatever the filter. The options of
/// a kind read the kind a person sees: a file conflicted or resolved is none of new, modified
/// and deleted, as GitHub Desktop's `applyFilterOptions` takes it (docs/decisions.md).
pub fn optionHolds(app: *const Window, option: t.FilterOption, change: t.Change) bool {
    return switch (option) {
        .included => app.inclusionOf(change.path) != .none,
        .excluded => app.inclusionOf(change.path) == .none,
        .new => app.kindSeen(change) == .new,
        .modified => app.kindSeen(change) == .modified,
        .deleted => app.kindSeen(change) == .deleted,
    };
}

/// Whether the changed file `change` shows. A file conflicted or resolved always does. Else it
/// passes each kind of options, `included` and `excluded` one and `new`, `modified` and
/// `deleted` the other, when none of the kind's options is on or one that is holds for it, and
/// holds the text anywhere in its path, whatever the case of its letters.
pub fn shows(app: *const Window, change: t.Change) bool {
    switch (app.kindSeen(change)) {
        .conflicted, .resolved => return true,
        .new, .modified, .deleted => {},
    }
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
