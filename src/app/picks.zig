//! What the next commit includes of the changes of the working tree a window has open: the files
//! it leaves out, and the lines it picks of a file it includes in part (app/lines.zig)
//! (docs/adr/index.md#0112). The functions are the window's (`core.Window`), which names each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const uim = @import("uim");
const core = @import("../app.zig");
const diffs = @import("diffs.zig");
const lines = @import("lines.zig");
const t = core.t;
const must = uim.must;
const Always = uim.Always;
const eql = core.eql;
const FileOf = core.FileOf;
/// The model of the window whose next commit it is.
const Window = core.Window;

pub fn isExcluded(app: *const Window, path: []const u8) bool {
    return app.excluded_index.contains(path);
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
    if (file) |f| {
        // The file is the one at `path`, with a pick for each line of its hunks, and the next
        // commit doesn't leave it out.
        Always.at(.partial_file_at_its_path, eql(f.path, path));
        Always.at(.a_pick_for_each_line, f.picks.len == lines.lineCount(f.hunks));
        Always.at(.partial_file_not_left_out, !app.isExcluded(path));
    }
    app.partial.setAllBut(app.gpa, &.{"path"}, path, file);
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
    if (s.operation != null or app.isConflicted(path)) return false;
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
    Always.at(.a_pick_for_each_line, picks.len == lines.lineCount(hunks));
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
    Always.at(.a_pick_for_each_line, picks.len == lines.lineCount(hunks));
    var arena: ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const all = lines.inclusionOfAll(arena.allocator(), hunks, picks);
    // The file is included as its picks say, once they are kept.
    defer Always.at(.file_included_as_its_picks_say, app.inclusionOf(path) == all);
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

/// What the rows of the diff of a file of `of` say of the next commit: whether it includes
/// each line, and whether a click in the gutter toggles it. Only a change has them.
pub fn marks(app: *const Window, a: Allocator, of: FileOf) diffs.Marks {
    // The stash view expands nothing (docs/adr/index.md#0102).
    const selection = app.diffText();
    const words = app.shared.layout == .words;
    if (of != .working) return .{ .grows = of != .stash, .selection = selection, .words = words };
    return .{
        .picks = app.shownPicks(a),
        .toggles = app.selectableDiff() != null,
        .grows = true,
        .selection = selection,
        .words = words,
    };
}

test "lines picked of one file keep those picked of another" {
    const app = core.testApp(&.{}, 0);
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
