//! The commits a window moves by the keyboard, and the place they would go
//! (docs/adr/index.md#0184). The functions are the window's (`core.Window`), which names each;
//! the history holds what moves (`HistoryModel.moving` and `place`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const must = uim.must;
const Always = uim.Always;
/// The model of the window whose history moves commits.
const Window = core.Window;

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
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const shas = app.reorderedWith(arena.allocator(), sha);
    // The commits moved are some, the newest of them first, each one a reorder can write again.
    Always.at(.commits_moved_can_be_written_again, shas.len != 0 and app.rewritable(shas[0]));
    app.history.moving.set(app.gpa, shas);
    app.history.place = app.commitIndex(shas[0]).?;
    Always.at(.move_placed_among_what_can_be_written_again, app.history.place < app.rewritableCount());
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
    Always.at(
        .place_moves_one_row_the_way_asked,
        if (up) now <= was and was - now <= 1 else now >= was and now - was <= 1,
    );
    app.history.consistent();
}

/// The commit the place is right before, the one of the row above it, as a drop into the list
/// names it: null at the newest end, and while no move goes on.
pub fn placeBefore(app: *const Window) ?[]const u8 {
    if (app.moved() == null or app.history.place == 0) return null;
    const loaded = app.loadedCommits();
    // The place is under a row of the commits loaded (`HistoryModel.consistent`).
    Always.at(.place_under_a_row_loaded, app.history.place <= loaded.len);
    return loaded[app.history.place - 1].sha;
}

/// The place is next to one of the commits moved, just over or just under its row: a drop
/// there moves nothing, as a drag's drop next to itself.
pub fn placeByMoved(app: *const Window) bool {
    const shas = app.moved() orelse return false;
    const loaded = app.loadedCommits();
    const place = app.history.place;
    // The place is under a row of the commits loaded (`HistoryModel.consistent`).
    Always.at(.place_under_a_row_loaded, place <= loaded.len);
    if (place < loaded.len and forms.contains(shas, loaded[place].sha)) return true;
    return place > 0 and forms.contains(shas, loaded[place - 1].sha);
}
