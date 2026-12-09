//! The area Reflog of a window: the newest entries of HEAD's reflog read of the working tree open
//! (`Window.reflog`), and the entry selected (docs/decisions.md). The functions are the window's
//! (`core.Window`), which names each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const must = uim.must;
const t = core.t;
const Rt = core.Rt;
const eql = core.eql;
/// The model of the window whose reflog it is.
const Window = core.Window;

/// The reflog read of the working tree open takes the place of the one read before. The entry
/// selected stays selected where the read holds it still, at its place or, as a move of HEAD adds
/// an entry over it, further down; else none is.
pub fn takeReflog(app: *Window, read: t.Reflog) void {
    // The entry selected is of the read held before, which `set` frees: it is found in `read` first.
    const kept: ?u32 = if (selectedEntry(app)) |was| for (read.entries, 0..) |entry, place| {
        if (sameEntry(entry, was.entry) and place >= was.place) break @intCast(place);
    } else null else null;
    app.reflog.set(app.gpa, read);
    app.reflog_selected = kept;
}

/// The entry at `place` of the reflog read is selected; `prepare` refused one it doesn't hold.
pub fn selectReflogEntry(app: *Window, place: u32) void {
    app.reflog_selected = place;
}

/// The place of the entry selected, where the reflog read holds it.
pub fn selectedReflogEntry(app: *const Window) ?usize {
    const place = app.reflog_selected orelse return null;
    const read = app.reflog.get() orelse return null;
    return if (place < read.entries.len) place else null;
}

/// The commit of the entry selected, which the menu bar's items of an entry are given; null where
/// none is (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub fn selectedEntryCommit(app: *const Window) ?[]const u8 {
    const entry = selectedEntry(app) orelse return null;
    return entry.entry.commit.sha;
}

/// Whether the reflog read holds an entry of the commit `sha`.
pub fn reflogHolds(app: *const Window, sha: []const u8) bool {
    const read = app.reflog.get() orelse return false;
    for (read.entries) |entry| if (eql(entry.commit.sha, sha)) return true;
    return false;
}

/// The reflog and its entry selected are of the working tree open: another one has none read.
pub fn clearReflog(app: *Window) void {
    app.reflog.clear();
    app.reflog_selected = null;
}

/// The entry at `place` of the reflog read; null where it holds none.
pub fn reflogEntry(app: *const Window, place: u32) ?t.ReflogEntry {
    const read = app.reflog.get() orelse return null;
    return if (place < read.entries.len) read.entries[place] else null;
}

/// Whether the commit selected is the one of the entry selected, whose files and diff the Reflog
/// shows: an entry selected selects its commit, and a commit selected in the history the entry
/// no more (steps.zig).
pub fn entryShowsSelectedCommit(app: *const Window) bool {
    const entry = selectedEntry(app) orelse return false;
    const shas = app.selection.commits.get() orelse return false;
    return shas.len == 1 and eql(shas[0], entry.entry.commit.sha);
}

/// `prepare` of `Op.ResetToEntry`: HEAD goes to a commit of an entry the reflog read holds.
pub fn resetRequest(a: Allocator, app: *const Window, call: Rt.Call(reset_op)) Rt.Prepared(reset_op) {
    const sha = call.params.sha;
    if (!reflogHolds(app, sha)) return invalid(reset_op, "the reflog has no entry of the commit");
    return .{ .request = .{ .sha = must(a.dupe(u8, sha)) } };
}

const reset_op: core.M.Operation = .@"Op.ResetToEntry";

/// The entry selected and its place, where the reflog read holds it.
fn selectedEntry(app: *const Window) ?struct { entry: t.ReflogEntry, place: usize } {
    const place = selectedReflogEntry(app) orelse return null;
    return .{ .entry = app.reflog.get().?.entries[place], .place = place };
}

/// Whether `x` and `y` are one entry: HEAD moved to the same commit by the same words at the same
/// time.
fn sameEntry(x: t.ReflogEntry, y: t.ReflogEntry) bool {
    return eql(x.commit.sha, y.commit.sha) and eql(x.subject, y.subject) and x.time == y.time;
}

fn invalid(comptime op: core.M.Operation, cause: []const u8) Rt.Prepared(op) {
    return .{ .fail = .{ .name = .@"Input.Invalid", .cause = cause } };
}
