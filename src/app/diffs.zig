//! The diff that is shown: its rows, as a view lists them, and the lines
//! an expanded diff shows. A diff is hunks of lines in the model
//! (types.zig, `DiffHunk`); a view gets them as one flat list of rows, the
//! header of each hunk followed by its lines, of which the view model
//! carries the first and `slice` any range.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const lines = @import("lines.zig");
const t = core.t;
const must = uim.must;
const Always = uim.Always;
const expect = std.testing.expect;

/// How many rows of a diff a view model carries.
pub const range = 200;

/// How many lines an expansion adds to a hunk in one direction.
pub const expand_step = 20;

/// What the diff area shows of the diff `shown`, as `loaded` has it: its rows, or why there are
/// none.
pub fn area(shown: t.DiffView, loaded: t.LoadedDiff) t.DiffArea {
    if (shown.lines.total != 0) return .{ .lines = shown };
    return switch (loaded.content) {
        // As GitHub Desktop says it (docs/decisions.md, "Hide Whitespace").
        .text => if (loaded.onlyWhitespace) .onlyWhitespace else .noLinesChanged,
        .binary => .binary,
        .tooLong => .tooLong,
    };
}

/// How many rows `hunks` are: a header and the lines of each.
pub fn rowCount(hunks: []const t.DiffHunk) u32 {
    var n: usize = 0;
    for (hunks) |hunk| n += 1 + hunk.lines.len;
    return @intCast(n);
}

/// What the rows of a diff say of the next commit (docs/adr/index.md#0112), and of growing.
pub const Marks = struct {
    /// Whether the next commit includes each line of the hunks, in their order; null for a diff
    /// that is not of a change, whose rows say nothing of it.
    picks: ?[]const bool = null,
    /// A click in the gutter toggles a changed line or a hunk.
    toggles: bool = false,
    /// The view offers `diff.expand`: the header of a hunk has the controls of the lines hidden
    /// above it, and an `endRow` follows the rows where lines are hidden below the last hunk.
    grows: bool = false,
    /// The text selected, which each row it reaches says the part of.
    selection: ?t.DiffTextSelection = null,
};

/// What the rows of a diff are made of, as a number (`t.DiffView.rowsKey`): the hunks, by how
/// many times `held`, the diff of the window, changed (`Held.changes`), the kind of file it is of,
/// and all of `marks`, which `rows` and `pairs` make the rows of them with. Rows made of the same
/// have the same number; another number may still mean the same rows, where the same diff was
/// read again. Different rows have the same number only by a collision of a 64-bit hash.
pub fn rowsKey(held: u64, of: core.FileOf, marks: Marks) u64 {
    var h: std.hash.Wyhash = .init(0);
    h.update(std.mem.asBytes(&held));
    const flags = [_]u8{ @backingInt(of), @intFromBool(marks.toggles), @intFromBool(marks.grows) };
    h.update(&flags);
    if (marks.picks) |picks| {
        h.update(&.{1});
        h.update(std.mem.asBytes(&picks.len));
        h.update(std.mem.sliceAsBytes(picks));
    } else h.update(&.{0});
    if (marks.selection) |s| {
        const side: u8 = if (s.side) |side| @as(u8, @backingInt(side)) + 1 else 0;
        const places = [_]u32{ s.start.row, s.start.offset, s.end.row, s.end.offset };
        h.update(&[_]u8{ 1, side });
        h.update(std.mem.asBytes(&places));
    } else h.update(&.{0});
    return h.final();
}

/// The rows `offset` to `offset + limit` of `hunks`, or those there are, with what `marks` says
/// of them. They point into the hunks.
pub fn rows(a: Allocator, hunks: []const t.DiffHunk, offset: usize, limit: usize, marks: Marks) []const t.DiffRow {
    var out: std.ArrayList(t.DiffRow) = .empty;
    var at: usize = 0;
    // The index of the first line of the hunk, among the lines of all hunks.
    var first_line: usize = 0;
    for (hunks, 0..) |hunk, index| {
        if (out.items.len == limit) break;
        const end = at + 1 + hunk.lines.len;
        defer at = end;
        defer first_line += hunk.lines.len;
        if (end <= offset) continue;
        const of: HunkRows = .of(hunks, index, at, first_line, marks);
        if (at >= offset) must(out.append(a, of.header()));
        const first = if (offset > at) offset - at - 1 else 0;
        // The run of changed lines the line is in, read once for its lines.
        var run: ?Run = null;
        for (hunk.lines[first..], first..) |line, i| {
            if (out.items.len == limit) break;
            if (!lines.isChange(line)) {
                must(out.append(a, of.line(i, null)));
                continue;
            }
            if (run == null or i >= run.?.end) run = Run.at(a, hunk.lines, i);
            must(out.append(a, of.line(i, run.?.changedOf(hunk.lines, i))));
        }
    }
    return out.items;
}

/// How many rows of the split layout `hunks` are: a header, a line of context and a pair of a
/// run of changed lines each one.
pub fn pairCount(hunks: []const t.DiffHunk) u32 {
    var n: usize = 0;
    for (hunks) |hunk| n += hunkPairCount(hunk.lines);
    return @intCast(n);
}

/// How many rows of the split layout a hunk of `hunk_lines` is, its header counted.
fn hunkPairCount(hunk_lines: []const t.DiffLine) usize {
    var n: usize = 1;
    var removed: usize = 0;
    var added: usize = 0;
    for (hunk_lines) |line| switch (line.kind) {
        .removed => removed += 1,
        .added => added += 1,
        .context => {
            n += 1 + @max(removed, added);
            removed = 0;
            added = 0;
        },
    };
    return n + @max(removed, added);
}

/// The rows `offset` to `offset + limit` of the split layout of `hunks`, or those there are, each
/// side with what `marks` says of it (`t.DiffPair`). They point into the hunks.
pub fn pairs(a: Allocator, hunks: []const t.DiffHunk, offset: usize, limit: usize, marks: Marks) []const t.DiffPair {
    var out: std.ArrayList(t.DiffPair) = .empty;
    // The pair the hunk starts with, its header's row and its first line among those of all hunks.
    var at: usize = 0;
    var row: usize = 0;
    var first_line: usize = 0;
    for (hunks, 0..) |hunk, index| {
        if (out.items.len == limit) break;
        const count = hunkPairCount(hunk.lines);
        defer at += count;
        defer row += 1 + hunk.lines.len;
        defer first_line += hunk.lines.len;
        if (at + count <= offset) continue;
        const of: HunkRows = .of(hunks, index, row, first_line, marks);
        var kept: Kept = .{ .list = &out, .next = at, .from = offset };
        kept.add(a, .{ .header = of.header() });
        var i: usize = 0;
        while (i < hunk.lines.len and out.items.len < limit) {
            if (!lines.isChange(hunk.lines[i])) {
                const context = of.line(i, null);
                // The selection of one side shows on that side alone.
                kept.add(a, .{
                    .left = shownOn(context, .old, marks.selection),
                    .right = shownOn(context, .new, marks.selection),
                });
                i += 1;
                continue;
            }
            const run: RunCount = .at(hunk.lines, i);
            i = run.end;
            // The pairs of a run before `offset` are counted, and none is made.
            const skip = @min(offset -| kept.next, run.pairs());
            kept.next += skip;
            const take = @min(run.pairs() - skip, limit - out.items.len);
            const sides = run.sides(a, hunk.lines, skip, skip + take);
            for (0..take) |n| {
                const old = if (n < sides.removed.len) sides.removed[n] else null;
                const new = if (n < sides.added.len) sides.added[n] else null;
                // A run that removes as many lines as it adds marks what changed in each pair.
                const changed: [2]?t.TextSpan = if (old != null and new != null and run.even())
                    changedPair(hunk.lines[old.?].text, hunk.lines[new.?].text)
                else
                    .{ null, null };
                kept.add(a, .{
                    .left = if (old) |line| of.line(line, changed[0]) else null,
                    .right = if (new) |line| of.line(line, changed[1]) else null,
                });
            }
        }
    }
    return out.items;
}

/// `row`, a line of context, as `side` of a pair shows it: selected only where the selection is
/// of that side, or of both.
fn shownOn(row: t.DiffRow, side: t.DiffSide, selection: ?t.DiffTextSelection) t.DiffRow {
    var shown = row;
    if (selection) |s| if (s.side) |selected| if (selected != side) {
        shown.selected = null;
    };
    return shown;
}

/// The pairs `pairs` keeps: those from the index `from` on.
const Kept = struct {
    list: *std.ArrayList(t.DiffPair),
    /// The index of the next pair among the pairs of all hunks.
    next: usize,
    from: usize,

    fn add(kept: *Kept, a: Allocator, pair: t.DiffPair) void {
        defer kept.next += 1;
        if (kept.next >= kept.from) must(kept.list.append(a, pair));
    }
};

/// The row after the last of `hunks`, where the view grows them and lines of the file below the
/// last one are hidden: its control grows that hunk down (`t.DiffView.end`). It comes after the
/// rows of the unified layout, and names the place after them.
pub fn endRow(hunks: []const t.DiffHunk, marks: Marks) ?t.DiffRow {
    if (!marks.grows or hunks.len == 0 or !hunks[hunks.len - 1].growsDown) return null;
    const last: u32 = @intCast(hunks.len - 1);
    return .{
        .kind = .hunk,
        .hunk = last,
        .expansion = .down,
        .above = last,
        .row = rowCount(hunks) + 1,
        .text = "",
        .syntax = &.{},
    };
}

/// The controls of the header of the hunk `index` of `hunks`, as GitHub Desktop's
/// `getHunkHeaderExpansionType` gives them: the first hunk grows up where lines are hidden above
/// it; another, where lines are hidden between it and the hunk above, has one control that shows
/// them all if one expansion shows as many, else one that grows the hunk above down and one that
/// grows it up.
fn expansionOf(hunks: []const t.DiffHunk, index: usize) t.HunkExpansion {
    const hunk = hunks[index];
    if (!hunk.growsUp) return .none;
    if (index == 0) return .up;
    const hidden = firstLine(hunk) -| (firstLine(hunks[index - 1]) + hunks[index - 1].newLines);
    return if (hidden <= expand_step) .short else .both;
}

/// The first line of the new file a hunk shows, or the line after the one it starts after where
/// it shows none, as `spans` counts them.
fn firstLine(hunk: t.DiffHunk) u32 {
    return if (hunk.newLines == 0) hunk.newStart + 1 else hunk.newStart;
}

/// The rows of one hunk, as `rows` and `pairs` make them.
const HunkRows = struct {
    hunk: t.DiffHunk,
    index: u32,
    /// The index of the hunk's header among the rows, the first being 0.
    at: usize,
    /// Whether the next commit includes each line of the hunk; null where the rows say nothing of it.
    picks: ?[]const bool,
    toggles: bool,
    /// The controls of the header: none where the view expands nothing.
    expansion: t.HunkExpansion,
    selection: ?t.DiffTextSelection,

    fn of(hunks: []const t.DiffHunk, index: usize, at: usize, first_line: usize, marks: Marks) HunkRows {
        const hunk = hunks[index];
        return .{
            .hunk = hunk,
            .index = @intCast(index),
            .at = at,
            .picks = if (marks.picks) |all| all[first_line..][0..hunk.lines.len] else null,
            .toggles = marks.toggles,
            .expansion = if (marks.grows) expansionOf(hunks, index) else .none,
            .selection = marks.selection,
        };
    }

    fn header(h: HunkRows) t.DiffRow {
        const has_change = for (h.hunk.lines) |each| {
            if (lines.isChange(each)) break true;
        } else false;
        return .{
            .kind = .hunk,
            .hunk = h.index,
            .expansion = h.expansion,
            .above = if (h.expansion == .both) h.index - 1 else h.index,
            .row = @intCast(h.at + 1),
            .text = h.hunk.header,
            .inclusion = if (h.picks) |p| (if (has_change) lines.inclusionOf(h.hunk.lines, p) else null) else null,
            .toggles = h.toggles and has_change,
            .selected = selectedOf(h.selection, @intCast(h.at + 1), .hunk, h.hunk.header),
            .syntax = &.{},
        };
    }

    /// The row of the line `i` of the hunk, whose part `changed` differs from its pair's.
    fn line(h: HunkRows, i: usize, changed: ?t.TextSpan) t.DiffRow {
        const source = h.hunk.lines[i];
        const change = lines.isChange(source);
        return .{
            .kind = rowKind(source.kind),
            .hunk = h.index,
            .row = @intCast(h.at + 2 + i),
            .oldLine = source.oldLine,
            .newLine = source.newLine,
            .text = source.text,
            .noNewline = source.noNewline,
            .inclusion = if (h.picks) |p| (if (!change) null else if (p[i]) .all else .none) else null,
            .toggles = h.toggles and change,
            .changed = changed,
            .selected = selectedOf(h.selection, @intCast(h.at + 2 + i), rowKind(source.kind), source.text),
            .syntax = source.syntax,
        };
    }
};

fn rowKind(kind: t.DiffLineKind) t.DiffRowKind {
    return switch (kind) {
        .context => .context,
        .added => .added,
        .removed => .removed,
    };
}

// ---- the text of a diff, and what of it is selected ----

/// Whether a row of `kind` is of `side`, or of every side for null: the header of a hunk and a
/// line of context are of both.
fn ofSide(kind: t.DiffRowKind, side: ?t.DiffSide) bool {
    const of = side orelse return true;
    return switch (kind) {
        .hunk, .context => true,
        .removed => of == .old,
        .added => of == .new,
    };
}

/// The part of the text `text` of the row `row`, of `kind`, that `selection` holds: from the
/// selection's start on its first row, to its end on its last, all of it between. Null where it
/// doesn't reach the row, or the row is of the other side.
fn selectedOf(selection: ?t.DiffTextSelection, row: u32, kind: t.DiffRowKind, text: []const u8) ?t.TextSpan {
    const s = selection orelse return null;
    if (row < s.start.row or row > s.end.row or !ofSide(kind, s.side)) return null;
    const len: u32 = @intCast(text.len);
    const start = if (row == s.start.row) @min(s.start.offset, len) else 0;
    const end = if (row == s.end.row) @min(s.end.offset, len) else len;
    return .{ .start = start, .end = @max(start, end) };
}

/// The row `row` of `hunks` as `rows` counts them, the first being 1: its kind and its text, the
/// header of its hunk or a line without its sign. Null past the last.
pub fn rowAt(hunks: []const t.DiffHunk, row: u32) ?struct { kind: t.DiffRowKind, text: []const u8 } {
    const place = lines.rowPlace(hunks, row) orelse return null;
    const hunk = hunks[place.hunk];
    const line = hunk.lines[place.line orelse return .{ .kind = .hunk, .text = hunk.header }];
    return .{ .kind = rowKind(line.kind), .text = line.text };
}

/// What is wrong with `selection` of the text of `hunks`; null if nothing is: each place is at
/// the start of a character of a row there is, or right after its text, and the start is not
/// after the end.
pub fn selectionProblem(hunks: []const t.DiffHunk, selection: t.DiffTextSelection) ?[]const u8 {
    const places = [_]t.TextPlace{ selection.start, selection.end };
    for (places) |place| {
        const row = rowAt(hunks, place.row) orelse return "the diff has no such row";
        if (place.offset > row.text.len) return "the row's text is not as long";
        if (place.offset < row.text.len and row.text[place.offset] & 0xC0 == 0x80)
            return "the place is inside a character";
    }
    const s = selection.start;
    const e = selection.end;
    if (s.row > e.row or (s.row == e.row and s.offset > e.offset)) return "the start is after the end";
    return null;
}

/// Whether `selection` holds no text: it starts where it ends, a place between two characters.
pub fn isEmpty(selection: t.DiffTextSelection) bool {
    return selection.start.row == selection.end.row and selection.start.offset == selection.end.offset;
}

/// Every row of `hunks` selected, the lines of `side` or all of them: from the start of the first
/// row to the end of the last.
pub fn selectAll(hunks: []const t.DiffHunk, side: ?t.DiffSide) t.DiffTextSelection {
    const last = rowCount(hunks);
    Always.at(.diff_selected_whole_has_rows, last != 0);
    return .{
        .side = side,
        .start = .{ .row = 1, .offset = 0 },
        .end = .{ .row = last, .offset = @intCast(rowAt(hunks, last).?.text.len) },
    };
}

/// The text `selection` holds of `hunks`: the part of each row it reaches, of its side, a line
/// break between two, without the signs and the line numbers, as GitHub Desktop copies it
/// (docs/decisions.md).
pub fn selectedText(a: Allocator, hunks: []const t.DiffHunk, selection: t.DiffTextSelection) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    var first = true;
    var row = selection.start.row;
    while (row <= selection.end.row) : (row += 1) {
        const at = rowAt(hunks, row) orelse break;
        const part = selectedOf(selection, row, at.kind, at.text) orelse continue;
        if (!first) must(out.append(a, '\n'));
        first = false;
        must(out.appendSlice(a, at.text[part.start..part.end]));
    }
    return out.items;
}

/// Whether `a` and `b` have the same rows: the same hunks, each with the same header and lines of
/// the same kind and text, so a place in the text of one is the same in the other.
pub fn sameText(a: []const t.DiffHunk, b: []const t.DiffHunk) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (!std.mem.eql(u8, x.header, y.header) or x.lines.len != y.lines.len) return false;
        for (x.lines, y.lines) |l, m| {
            if (l.kind != m.kind or !std.mem.eql(u8, l.text, m.text)) return false;
        }
    }
    return true;
}

/// A run of changed lines of a hunk, `start` to before `end`, with a line of context or the
/// hunk's bounds around it: its removed lines and its added ones, as indexes of the hunk's lines.
/// The first removed line is paired with the first added one, and so on. Each line of the run
/// knows its place among the lines of its kind, so that a line finds the one it is paired with at
/// once, and reading the rows of a run is linear in its length.
const Run = struct {
    start: usize,
    end: usize,
    removed: []const usize,
    added: []const usize,
    /// For each line of the run, from `start`, its index in `removed` or in `added`.
    place: []const usize,

    /// The run the changed line `i` of `hunk_lines` is in.
    fn at(a: Allocator, hunk_lines: []const t.DiffLine, i: usize) Run {
        var start = i;
        while (start > 0 and lines.isChange(hunk_lines[start - 1])) start -= 1;
        var removed: std.ArrayList(usize) = .empty;
        var added: std.ArrayList(usize) = .empty;
        var place: std.ArrayList(usize) = .empty;
        var end = start;
        while (end < hunk_lines.len and lines.isChange(hunk_lines[end])) : (end += 1) {
            const own = if (hunk_lines[end].kind == .removed) &removed else &added;
            must(place.append(a, own.items.len));
            must(own.append(a, end));
        }
        return .{ .start = start, .end = end, .removed = removed.items, .added = added.items, .place = place.items };
    }

    /// The part of the line `i` of the run that differs from the line it is paired with, where
    /// the run removes as many lines as it adds and both are shorter than `intraline_limit`.
    fn changedOf(run: Run, hunk_lines: []const t.DiffLine, i: usize) ?t.TextSpan {
        if (run.removed.len != run.added.len) return null;
        const removed = hunk_lines[i].kind == .removed;
        const k = run.place[i - run.start];
        const parts = changedPair(hunk_lines[run.removed[k]].text, hunk_lines[run.added[k]].text);
        return if (removed) parts[0] else parts[1];
    }
};

/// A run of changed lines as the split layout pairs them, counted without a list of its lines:
/// where it starts and ends in its hunk, and how many lines it removes and adds. The `k`th line it
/// removes is paired with the `k`th it adds.
const RunCount = struct {
    start: usize,
    end: usize,
    removed: usize = 0,
    added: usize = 0,

    /// The run the changed line `i` of `hunk_lines` is in.
    fn at(hunk_lines: []const t.DiffLine, i: usize) RunCount {
        var start = i;
        while (start > 0 and lines.isChange(hunk_lines[start - 1])) start -= 1;
        var run: RunCount = .{ .start = start, .end = start };
        while (run.end < hunk_lines.len and lines.isChange(hunk_lines[run.end])) : (run.end += 1) {
            if (hunk_lines[run.end].kind == .removed) run.removed += 1 else run.added += 1;
        }
        return run;
    }

    /// How many rows of the split layout the run is.
    fn pairs(run: RunCount) usize {
        return @max(run.removed, run.added);
    }

    /// Whether the run removes as many lines as it adds: then each of its pairs marks what changed.
    fn even(run: RunCount) bool {
        return run.removed == run.added;
    }

    /// The lines of the pairs `from` to `to` of the run, as indexes into `hunk_lines`: those it
    /// removes and those it adds, each from the pair `from` on, while it has them.
    fn sides(run: RunCount, a: Allocator, hunk_lines: []const t.DiffLine, from: usize, to: usize) struct {
        removed: []const usize,
        added: []const usize,
    } {
        var removed: std.ArrayList(usize) = .empty;
        var added: std.ArrayList(usize) = .empty;
        var removed_seen: usize = 0;
        var added_seen: usize = 0;
        for (run.start..run.end) |i| {
            const list, const seen = if (hunk_lines[i].kind == .removed)
                .{ &removed, &removed_seen }
            else
                .{ &added, &added_seen };
            if (seen.* >= from and seen.* < to) must(list.append(a, i));
            seen.* += 1;
        }
        return .{ .removed = removed.items, .added = added.items };
    }
};

/// The parts of `old` and `new`, a line removed and the line added that it is paired with, that
/// differ; none where either is as long as `intraline_limit`.
fn changedPair(old: []const u8, new: []const u8) [2]?t.TextSpan {
    if (old.len >= intraline_limit or new.len >= intraline_limit) return .{ null, null };
    return changedParts(old, new);
}

/// The longest line whose changed part is marked, in bytes, as GitHub Desktop's
/// `MaxIntraLineDiffStringLength` is in characters.
pub const intraline_limit = 1024;

/// The parts of `old` and of `new` that differ: what is left of each between the start they have
/// in common and the end they have in common, the end not reaching into the start, at the starts
/// of characters. Null for a part that is empty.
pub fn changedParts(old: []const u8, new: []const u8) [2]?t.TextSpan {
    const continues = struct {
        fn at(text: []const u8, i: usize) bool {
            return i < text.len and text[i] & 0xC0 == 0x80;
        }
    }.at;
    var prefix: usize = 0;
    while (prefix < @min(old.len, new.len) and old[prefix] == new[prefix]) prefix += 1;
    while (prefix > 0 and (continues(old, prefix) or continues(new, prefix))) prefix -= 1;
    var suffix: usize = 0;
    const room = @min(old.len, new.len) - prefix;
    while (suffix < room and old[old.len - 1 - suffix] == new[new.len - 1 - suffix]) suffix += 1;
    // The bytes of the common end are the same in both texts.
    while (suffix > 0 and continues(old, old.len - suffix)) suffix -= 1;
    const span = struct {
        fn of(start: usize, end: usize) ?t.TextSpan {
            return if (end > start) .{ .start = @intCast(start), .end = @intCast(end) } else null;
        }
    }.of;
    return .{ span(prefix, old.len - suffix), span(prefix, new.len - suffix) };
}

/// The lines of the new file that `hunks` show, one span per hunk that
/// holds any, with the hunk `grown` names grown by `expand_step` lines in its direction, up to
/// the hunk beside it at most. Null if there is no such hunk.
pub fn spans(a: Allocator, hunks: []const t.DiffHunk, grown: ?t.ExpandDiff) ?[]const t.LineSpan {
    if (grown) |g| if (g.hunk >= hunks.len) return null;
    var out: std.ArrayList(t.LineSpan) = .empty;
    for (hunks, 0..) |hunk, index| {
        // A hunk without a line of the new file starts, and ends, after the line `newStart`.
        var from = firstLine(hunk);
        var to = from + hunk.newLines; // the line after the last
        // It grows to the hunk beside it at most, and joins it there, as in GitHub Desktop.
        if (grown) |g| if (g.hunk == index) switch (g.direction) {
            .up => {
                from = @max(1, from -| expand_step);
                if (index > 0) from = @max(from, firstLine(hunks[index - 1]) + hunks[index - 1].newLines);
            },
            .down => {
                to +|= expand_step;
                if (index + 1 < hunks.len) to = @min(to, firstLine(hunks[index + 1]));
            },
        };
        if (to > from) must(out.append(a, .{ .from = @max(1, from), .to = to - 1 }));
    }
    return out.items;
}

test "the rows of a diff are the header of each hunk and its lines, in any range" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualStrings = std.testing.expectEqualStrings;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const hunks: []const t.DiffHunk = &.{
        .{ .header = "@@ -1,2 +1,2 @@", .oldStart = 1, .oldLines = 2, .newStart = 1, .newLines = 2, .lines = &.{
            .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "one" },
            .{ .kind = .removed, .oldLine = 2, .text = "two" },
            .{ .kind = .added, .newLine = 2, .text = "2", .noNewline = true },
        } },
        .{
            .header = "@@ -9 +9 @@",
            .oldStart = 9,
            .oldLines = 1,
            .newStart = 9,
            .newLines = 1,
            .growsUp = true,
            .lines = &.{.{ .kind = .context, .oldLine = 9, .newLine = 9, .text = "nine" }},
        },
    };
    try expectEqual(6, rowCount(hunks));
    const all = rows(a, hunks, 0, 100, .{});
    try expectEqual(6, all.len);
    try expectEqual(.hunk, all[0].kind);
    try expectEqualStrings("@@ -1,2 +1,2 @@", all[0].text);
    // A view that expands nothing has no controls; one that does has those of the lines hidden
    // above each header: six lines between the hunks, which one control shows.
    try expectEqual(.none, all[4].expansion);
    const growing = rows(a, hunks, 0, 100, .{ .grows = true });
    try expectEqual(.none, growing[0].expansion);
    try expectEqual(.{ .short, 1 }, .{ growing[4].expansion, growing[4].above });
    try expectEqual(.none, growing[5].expansion); // a line, no header
    try expectEqual(null, endRow(hunks, .{ .grows = true })); // the last hunk doesn't grow down
    try expectEqual(.removed, all[2].kind);
    try expectEqual(2, all[2].oldLine.?);
    try expectEqual(null, all[2].newLine);
    try expect(all[3].noNewline);
    try expectEqual(.hunk, all[4].kind);
    try expectEqual(1, all[5].hunk);
    // A diff that is not of a change says nothing of the next commit.
    try expectEqual(null, all[2].inclusion);
    try expect(!all[2].toggles);

    // A range that starts inside a hunk and ends inside the next.
    const middle = rows(a, hunks, 2, 3, .{});
    try expectEqual(3, middle.len);
    try expectEqualStrings("two", middle[0].text);
    try expectEqualStrings("@@ -9 +9 @@", middle[2].text);
    try expectEqual(1, rows(a, hunks, 5, 10, .{}).len);
    try expectEqual(0, rows(a, hunks, 6, 10, .{}).len);
    try expectEqual(0, rows(a, hunks, 0, 0, .{}).len);

    // A change: each changed line says whether it is included, a hunk how many of its lines are.
    const picks: []const bool = &.{ true, false, true, true };
    const marked = rows(a, hunks, 0, 100, .{ .picks = picks, .toggles = true });
    try expectEqual(.{ .some, true }, .{ marked[0].inclusion.?, marked[0].toggles });
    try expectEqual(.{ null, false }, .{ marked[1].inclusion, marked[1].toggles }); // context
    try expectEqual(.{ .none, true }, .{ marked[2].inclusion.?, marked[2].toggles });
    try expectEqual(.all, marked[3].inclusion.?);
    try expectEqual(.{ null, false }, .{ marked[4].inclusion, marked[4].toggles }); // no changed line
    // The range of the second hunk reads its own picks.
    const later = rows(a, hunks, 3, 2, .{ .picks = picks, .toggles = true });
    try expectEqual(.all, later[0].inclusion.?);
    try expectEqual(null, later[1].inclusion);
}

test "a hunk's header has the controls of the lines hidden above it, and a row after the last one" {
    const expectEqual = std.testing.expectEqual;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const one = struct {
        /// A hunk of one line of context, the line `at`, which grows `up` and `down`.
        fn at(line: u32, up: bool, down: bool) t.DiffHunk {
            const context: []const t.DiffLine = &.{.{ .kind = .context, .text = "" }};
            return .{
                .header = "",
                .oldStart = line,
                .oldLines = 1,
                .newStart = line,
                .newLines = 1,
                .lines = context,
                .growsUp = up,
                .growsDown = down,
            };
        }
    }.at;
    const hunks: []const t.DiffHunk = &.{
        one(5, true, true), // lines 1 to 4 are hidden above the first hunk
        one(26, true, true), // twenty lines between: one expansion shows them all
        one(48, true, false), // twenty-one: the hunk above grows down, this one up
        one(49, false, true), // right under the hunk above: nothing is hidden
    };
    const marks: Marks = .{ .grows = true };
    const all = rows(a, hunks, 0, 100, marks);
    try expectEqual(.{ .up, 0 }, .{ all[0].expansion, all[0].above });
    try expectEqual(.{ .short, 1 }, .{ all[2].expansion, all[2].above });
    try expectEqual(.{ .both, 2, 1 }, .{ all[4].expansion, all[4].hunk, all[4].above });
    try expectEqual(.none, all[6].expansion);
    // The split layout's headers have the same controls.
    const split = pairs(a, hunks, 0, 100, marks);
    try expectEqual(.{ .both, 1 }, .{ split[4].header.?.expansion, split[4].header.?.above });
    // Lines are hidden below the last hunk: the row after it grows it down, and is in no list.
    const after = endRow(hunks, marks).?;
    try expectEqual(.{ .hunk, .down, 3, 3, 9 }, .{ after.kind, after.expansion, after.hunk, after.above, after.row });
    try expectEqual(8, rowCount(hunks));
    // A view that expands nothing has none of them.
    try expectEqual(null, endRow(hunks, .{}));
    try expectEqual(.none, rows(a, hunks, 0, 1, .{})[0].expansion);
}

test "the split layout pairs the removed lines of a run with its added ones, the rest beside nothing" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualStrings = std.testing.expectEqualStrings;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const hunks: []const t.DiffHunk = &.{
        .{
            .header = "@@ -1,6 +1,5 @@",
            .oldStart = 1,
            .oldLines = 6,
            .newStart = 1,
            .newLines = 5,
            .lines = &.{
                .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "one" },
                // Three removed lines and two added, interleaved: paired by their order.
                .{ .kind = .removed, .oldLine = 2, .text = "two" },
                .{ .kind = .added, .newLine = 2, .text = "2" },
                .{ .kind = .removed, .oldLine = 3, .text = "three" },
                .{ .kind = .removed, .oldLine = 4, .text = "four" },
                .{ .kind = .added, .newLine = 3, .text = "3" },
                .{ .kind = .context, .oldLine = 5, .newLine = 4, .text = "five" },
                // One added line alone at the end.
                .{ .kind = .added, .newLine = 5, .text = "six" },
            },
        },
    };
    // The header, two lines of context, three pairs of the first run and one of the last.
    try expectEqual(7, pairCount(hunks));
    const all = pairs(a, hunks, 0, 100, .{});
    try expectEqual(7, all.len);
    try expectEqualStrings("@@ -1,6 +1,5 @@", all[0].header.?.text);
    try expectEqual(.{ null, null, 1 }, .{ all[0].left, all[0].right, all[0].header.?.row });
    // A line of context stands on both sides, as the one row it is.
    try expectEqual(.{ 2, 2 }, .{ all[1].left.?.row, all[1].right.?.row });
    try expectEqual(null, all[1].header);
    // "-two" beside "+2", "-three" beside "+3", "-four" beside nothing: each side names its own row.
    try expectEqualStrings("two", all[2].left.?.text);
    try expectEqualStrings("2", all[2].right.?.text);
    try expectEqual(.{ 3, 4 }, .{ all[2].left.?.row, all[2].right.?.row });
    try expectEqualStrings("three", all[3].left.?.text);
    try expectEqualStrings("3", all[3].right.?.text);
    try expectEqual(.{ 5, 7 }, .{ all[3].left.?.row, all[3].right.?.row });
    try expectEqualStrings("four", all[4].left.?.text);
    try expectEqual(null, all[4].right);
    try expectEqual(.{ 5, 4 }, .{ all[5].left.?.oldLine.?, all[5].right.?.newLine.? });
    try expectEqual(null, all[6].left);
    try expectEqual(.{ .added, 9 }, .{ all[6].right.?.kind, all[6].right.?.row });
    // The run is uneven: no part of a line is marked.
    try expectEqual(null, all[2].left.?.changed);

    // Any range of them, starting inside a run.
    const middle = pairs(a, hunks, 3, 3, .{});
    try expectEqual(3, middle.len);
    try expectEqualStrings("three", middle[0].left.?.text);
    try expectEqualStrings("five", middle[2].right.?.text);
    try expectEqual(1, pairs(a, hunks, 6, 10, .{}).len);
    try expectEqual(0, pairs(a, hunks, 7, 10, .{}).len);
    try expectEqual(2, pairs(a, hunks, 0, 2, .{}).len);

    // The marks of each side are its line's, as in the unified rows.
    const picks: []const bool = &.{ false, true, true, false, true, true, false, false };
    const marked = pairs(a, hunks, 0, 100, .{ .picks = picks, .toggles = true });
    try expectEqual(.{ .all, true }, .{ marked[2].left.?.inclusion.?, marked[2].left.?.toggles });
    try expectEqual(.all, marked[2].right.?.inclusion.?);
    try expectEqual(.{ .none, true }, .{ marked[3].left.?.inclusion.?, marked[3].left.?.toggles });
    try expectEqual(.{ null, false }, .{ marked[1].left.?.inclusion, marked[1].left.?.toggles });
    try expectEqual(.none, marked[6].right.?.inclusion.?);
    try expectEqual(.some, marked[0].header.?.inclusion.?);
}

test "a page of the split layout deep in one large hunk makes only its own pairs" {
    const expectEqual = std.testing.expectEqual;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // A rewritten file: a thousand runs of a line removed and one added, each after a line of
    // context, then one run that removes three thousand lines and adds as many.
    var hunk_lines: std.ArrayList(t.DiffLine) = .empty;
    for (0..1000) |_| try hunk_lines.appendSlice(a, &.{
        .{ .kind = .context, .text = "same" },
        .{ .kind = .removed, .text = "old" },
        .{ .kind = .added, .text = "new" },
    });
    for (0..3000) |_| try hunk_lines.append(a, .{ .kind = .removed, .text = "gone" });
    for (0..3000) |_| try hunk_lines.append(a, .{ .kind = .added, .text = "come" });
    const hunks: []const t.DiffHunk = &.{.{
        .header = "",
        .oldStart = 1,
        .oldLines = 5000,
        .newStart = 1,
        .newLines = 5000,
        .lines = hunk_lines.items,
    }};
    try expectEqual(1 + 2000 + 3000, pairCount(hunks));
    const all = pairs(a, hunks, 0, std.math.maxInt(usize), .{});
    for ([_]usize{ 1990, 2500, 4995 }) |offset| {
        var counting: std.testing.FailingAllocator = .init(a, .{});
        const page = pairs(counting.allocator(), hunks, offset, 10, .{});
        // The page is the rows of the whole layout from `offset`, each side its own line's.
        try expectEqual(@min(10, all.len - offset), page.len);
        for (page, all[offset..][0..page.len]) |made, whole| {
            try expectEqual(if (whole.left) |left| left.row else null, if (made.left) |left| left.row else null);
            try expectEqual(if (whole.right) |right| right.row else null, if (made.right) |right| right.row else null);
        }
        // What it allocated is for its pairs: none of the runs before it is made.
        try std.testing.expect(counting.allocations < 20);
    }
}

test "a line paired in a run as long on both sides marks the part that changed, in both layouts" {
    const expectEqual = std.testing.expectEqual;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const hunks: []const t.DiffHunk = &.{
        .{ .header = "@@ -1,2 +1,2 @@", .oldStart = 1, .oldLines = 2, .newStart = 1, .newLines = 2, .lines = &.{
            .{ .kind = .removed, .oldLine = 1, .text = "return a;" },
            .{ .kind = .removed, .oldLine = 2, .text = "same" },
            .{ .kind = .added, .newLine = 1, .text = "return a + b;" },
            .{ .kind = .added, .newLine = 2, .text = "same" },
        } },
    };
    const all = pairs(a, hunks, 0, 100, .{});
    try expectEqual(3, all.len);
    // "return a;" and "return a + b;" share "return a" and ";".
    try expectEqual(null, all[1].left.?.changed);
    try expectEqual(t.TextSpan{ .start = 8, .end = 12 }, all[1].right.?.changed.?);
    try expectEqual(null, all[2].left.?.changed); // the same text: nothing differs
    // The unified rows mark the same parts.
    const unified = rows(a, hunks, 0, 100, .{});
    try expectEqual(t.TextSpan{ .start = 8, .end = 12 }, unified[3].changed.?);
    try expectEqual(null, unified[1].changed);

    // A changed character is marked whole, never part of its bytes.
    const accents = changedParts("caf\u{e9}s", "caf\u{e8}s");
    try expectEqual(t.TextSpan{ .start = 3, .end = 5 }, accents[0].?);
    try expectEqual(t.TextSpan{ .start = 3, .end = 5 }, accents[1].?);
    // The common end does not reach into the common start.
    const grown = changedParts("abc", "abXbc");
    try expectEqual(null, grown[0]);
    try expectEqual(t.TextSpan{ .start = 2, .end = 4 }, grown[1].?);
    // A line as long as the limit is not compared.
    const long: [intraline_limit]u8 = @splat('x');
    const lines_long: []const t.DiffHunk = &.{
        .{ .header = "", .oldStart = 1, .oldLines = 1, .newStart = 1, .newLines = 1, .lines = &.{
            .{ .kind = .removed, .oldLine = 1, .text = &long },
            .{ .kind = .added, .newLine = 1, .text = "y" },
        } },
    };
    try expectEqual(null, pairs(a, lines_long, 1, 1, .{})[0].right.?.changed);
}

test "a row carries its line's colours, in both layouts, and a hunk's header none" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualSlices = std.testing.expectEqualSlices;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const keyword: []const t.SyntaxSpan = &.{.{ .span = .{ .start = 0, .end = 6 }, .scope = .keyword }};
    const comment: []const t.SyntaxSpan = &.{.{ .span = .{ .start = 0, .end = 4 }, .scope = .comment }};
    const string: []const t.SyntaxSpan = &.{.{ .span = .{ .start = 4, .end = 7 }, .scope = .string }};
    const hunks: []const t.DiffHunk = &.{
        .{ .header = "@@ -1,2 +1,2 @@", .oldStart = 1, .oldLines = 2, .newStart = 1, .newLines = 2, .lines = &.{
            .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "// a", .syntax = comment },
            .{ .kind = .removed, .oldLine = 2, .text = "return a;", .syntax = keyword },
            .{ .kind = .added, .newLine = 2, .text = "x = \"b\";", .syntax = string },
        } },
    };
    const unified = rows(a, hunks, 0, 100, .{});
    try expectEqual(0, unified[0].syntax.len);
    try expectEqualSlices(t.SyntaxSpan, comment, unified[1].syntax);
    try expectEqualSlices(t.SyntaxSpan, keyword, unified[2].syntax);
    try expectEqualSlices(t.SyntaxSpan, string, unified[3].syntax);
    // The split layout: a line of context has its colours on both sides, a pair each its own.
    const split = pairs(a, hunks, 0, 100, .{});
    try expectEqual(0, split[0].header.?.syntax.len);
    try expectEqualSlices(t.SyntaxSpan, comment, split[1].left.?.syntax);
    try expectEqualSlices(t.SyntaxSpan, comment, split[1].right.?.syntax);
    try expectEqualSlices(t.SyntaxSpan, keyword, split[2].left.?.syntax);
    try expectEqualSlices(t.SyntaxSpan, string, split[2].right.?.syntax);
    // A diff held is a copy of its colours too.
    var held: @import("held.zig").Held(t.LoadedDiff) = .{};
    held.set(std.testing.allocator, .{ .path = "a.ts", .hunks = hunks });
    defer held.clear();
    const copy = held.get().?.hunks[0].lines[2].syntax;
    try expectEqualSlices(t.SyntaxSpan, string, copy);
    try std.testing.expect(copy.ptr != string.ptr);
}

test "an expanded hunk shows more lines in the direction asked for" {
    const expectEqual = std.testing.expectEqual;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const hunks: []const t.DiffHunk = &.{
        .{ .header = "", .oldStart = 7, .oldLines = 7, .newStart = 7, .newLines = 7, .lines = &.{} },
        .{ .header = "", .oldStart = 50, .oldLines = 7, .newStart = 50, .newLines = 8, .lines = &.{} },
        // Lines were removed after line 90 of the new file, with no context.
        .{ .header = "", .oldStart = 91, .oldLines = 2, .newStart = 90, .newLines = 0, .lines = &.{} },
        // One line of the new file, which replaced one of the old.
        .{ .header = "", .oldStart = 120, .oldLines = 1, .newStart = 120, .newLines = 1, .lines = &.{} },
    };
    try std.testing.expectEqualSlices(
        t.LineSpan,
        &.{ .{ .from = 7, .to = 13 }, .{ .from = 50, .to = 57 }, .{ .from = 120, .to = 120 } },
        spans(a, hunks, null).?,
    );
    const up = spans(a, hunks, .{ .hunk = 0, .direction = .up }).?;
    try expectEqual(.{ 1, 13 }, .{ up[0].from, up[0].to }); // not before the first line
    const down = spans(a, hunks, .{ .hunk = 1, .direction = .down }).?;
    try expectEqual(.{ 50, 77 }, .{ down[1].from, down[1].to });
    const above = spans(a, hunks, .{ .hunk = 1, .direction = .up }).?;
    try expectEqual(.{ 30, 57 }, .{ above[1].from, above[1].to });
    const around = spans(a, hunks, .{ .hunk = 2, .direction = .up }).?;
    try expectEqual(.{ 71, 90 }, .{ around[2].from, around[2].to });
    try expectEqual(null, spans(a, hunks, .{ .hunk = 4, .direction = .up })); // no such hunk
    // A hunk grows to the hunk beside it at most: the third, ten lines under the second, grows up
    // to the line after the second's last, and the second down to the line before the third's first.
    const near: []const t.DiffHunk = &.{
        .{ .header = "", .oldStart = 7, .oldLines = 7, .newStart = 7, .newLines = 7, .lines = &.{} },
        .{ .header = "", .oldStart = 24, .oldLines = 7, .newStart = 24, .newLines = 7, .lines = &.{} },
    };
    const second = spans(a, near, .{ .hunk = 1, .direction = .up }).?[1];
    try expectEqual(.{ 14, 30 }, .{ second.from, second.to });
    const first = spans(a, near, .{ .hunk = 0, .direction = .down }).?[0];
    try expectEqual(.{ 7, 23 }, .{ first.from, first.to });
}

test "a selection of a diff's text holds parts of its rows, of one side or of both, and copies them" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualStrings = std.testing.expectEqualStrings;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const hunks: []const t.DiffHunk = &.{
        .{ .header = "@@ -1,2 +1,2 @@", .oldStart = 1, .oldLines = 2, .newStart = 1, .newLines = 2, .lines = &.{
            .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "one" },
            .{ .kind = .removed, .oldLine = 2, .text = "two" },
            .{ .kind = .added, .newLine = 2, .text = "2" },
        } },
        .{ .header = "@@ -9 +9 @@", .oldStart = 9, .oldLines = 1, .newStart = 9, .newLines = 1, .lines = &.{
            .{ .kind = .context, .oldLine = 9, .newLine = 9, .text = "caf\u{e9}" },
        } },
    };
    try expectEqualStrings("two", rowAt(hunks, 3).?.text);
    try expectEqual(.hunk, rowAt(hunks, 5).?.kind);
    try expectEqual(null, rowAt(hunks, 7));
    try expectEqual(null, rowAt(hunks, 0));

    // From the middle of "one" to the middle of "café", every line: the rows between whole.
    const unified: t.DiffTextSelection = .{ .start = .{ .row = 2, .offset = 1 }, .end = .{ .row = 6, .offset = 3 } };
    try expectEqual(null, selectionProblem(hunks, unified));
    try expectEqualStrings("ne\ntwo\n2\n@@ -9 +9 @@\ncaf", selectedText(a, hunks, unified));
    const marked = rows(a, hunks, 0, 100, .{ .selection = unified });
    try expectEqual(null, marked[0].selected);
    try expectEqual(t.TextSpan{ .start = 1, .end = 3 }, marked[1].selected.?);
    try expectEqual(t.TextSpan{ .start = 0, .end = 3 }, marked[2].selected.?);
    try expectEqual(t.TextSpan{ .start = 0, .end = 3 }, marked[5].selected.?);

    // The old side alone: the added line is left out, and a line of context shows it on its side.
    var old = unified;
    old.side = .old;
    try expectEqualStrings("ne\ntwo\n@@ -9 +9 @@\ncaf", selectedText(a, hunks, old));
    try expectEqual(null, rows(a, hunks, 0, 100, .{ .selection = old })[3].selected);
    const paired = pairs(a, hunks, 0, 100, .{ .selection = old });
    try expectEqual(t.TextSpan{ .start = 1, .end = 3 }, paired[1].left.?.selected.?);
    try expectEqual(null, paired[1].right.?.selected);
    try expectEqual(null, paired[2].right.?.selected);
    try expectEqual(t.TextSpan{ .start = 0, .end = 3 }, paired[2].left.?.selected.?);
    var new = unified;
    new.side = .new;
    try expectEqualStrings("ne\n2\n@@ -9 +9 @@\ncaf", selectedText(a, hunks, new));

    // All of it, of one side.
    const all = selectAll(hunks, .new);
    try expectEqual(t.TextPlace{ .row = 6, .offset = 5 }, all.end);
    try expectEqualStrings("@@ -1,2 +1,2 @@\none\n2\n@@ -9 +9 @@\ncaf\u{e9}", selectedText(a, hunks, all));
    try std.testing.expect(!isEmpty(all));

    // The insertion point of a text view, between two characters: a selection of nothing.
    const caret: t.DiffTextSelection = .{ .start = .{ .row = 3, .offset = 1 }, .end = .{ .row = 3, .offset = 1 } };
    try expectEqual(null, selectionProblem(hunks, caret));
    try std.testing.expect(isEmpty(caret));
    try expectEqualStrings("", selectedText(a, hunks, caret));

    // A selection the diff can't hold.
    const past: t.DiffTextSelection = .{ .start = .{ .row = 1, .offset = 0 }, .end = .{ .row = 7, .offset = 0 } };
    try expectEqualStrings("the diff has no such row", selectionProblem(hunks, past).?);
    const long: t.DiffTextSelection = .{ .start = .{ .row = 2, .offset = 4 }, .end = .{ .row = 2, .offset = 4 } };
    try expectEqualStrings("the row's text is not as long", selectionProblem(hunks, long).?);
    const inside: t.DiffTextSelection = .{ .start = .{ .row = 6, .offset = 4 }, .end = .{ .row = 6, .offset = 5 } };
    try expectEqualStrings("the place is inside a character", selectionProblem(hunks, inside).?);
    const backwards: t.DiffTextSelection = .{ .start = .{ .row = 3, .offset = 0 }, .end = .{ .row = 2, .offset = 0 } };
    try expectEqualStrings("the start is after the end", selectionProblem(hunks, backwards).?);

    // The same rows read again, and others.
    try std.testing.expect(sameText(hunks, hunks));
    try std.testing.expect(!sameText(hunks, hunks[0..1]));
}

test "a run of a file rewritten in place pairs its lines in one pass" {
    const expectEqual = std.testing.expectEqual;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // 60,000 lines removed and 60,000 added, one run: each added line is paired with the removed
    // line of its place, in time linear in the run.
    const n = 60_000;
    const run_lines = try a.alloc(t.DiffLine, 2 * n);
    for (0..n) |i| {
        run_lines[i] = .{ .kind = .removed, .oldLine = @intCast(i + 1), .text = "old line" };
        run_lines[n + i] = .{ .kind = .added, .newLine = @intCast(i + 1), .text = "new line" };
    }
    const hunks: []const t.DiffHunk = &.{.{
        .header = "@@ -1,60000 +1,60000 @@",
        .oldStart = 1,
        .oldLines = n,
        .newStart = 1,
        .newLines = n,
        .lines = run_lines,
    }};
    const all = rows(a, hunks, 0, 2 * n + 1, .{});
    try expectEqual(2 * n + 1, all.len);
    for (all[1..]) |row| try expectEqual(t.TextSpan{ .start = 0, .end = 3 }, row.changed.?);
    const paired = pairs(a, hunks, 0, n + 1, .{});
    try expectEqual(n + 1, paired.len);
    for (paired[1..], 1..) |pair, k| {
        try expectEqual(@as(?u32, @intCast(k)), pair.left.?.oldLine);
        try expectEqual(@as(?u32, @intCast(k)), pair.right.?.newLine);
        try expectEqual(t.TextSpan{ .start = 0, .end = 3 }, pair.right.?.changed.?);
    }
    // Each line knows its place in its kind: the last added line is the last of the added.
    const run: Run = .at(a, run_lines, 2 * n - 1);
    try expectEqual(n - 1, run.place[2 * n - 1 - run.start]);
}
