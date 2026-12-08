//! The graph of a history: for each commit of a list, newest first, the lane of its dot and the
//! lines of its row, as `GraphRow` says them. A lane holds the line down to the commit it waits
//! for: a commit takes the leftmost lane that waits for it, the others that do join its dot, and
//! its first parent goes on in its lane, in its colour, whether another lane waits for it or not;
//! another parent takes the first lane free, or is joined in the lane that waits for it. A
//! commit no lane waits for, the tip of a branch, starts a line in the first lane free, in the
//! next colour (docs/decisions.md, "The graph of the history").

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const must = uim.must;
const t = @import("gitdesk_machine").types;

/// The rows of the graph of `commits`, one for each, in `a`, and the most lanes a row reaches.
/// `places` gives the place of each sha in the list: a parent listed above its commit, which no
/// order of git's lists there, has no line, as one the list doesn't hold has a line to the
/// bottom of the last row.
pub fn draw(
    a: Allocator,
    commits: []const t.CommitInfo,
    places: *const std.StringHashMapUnmanaged(u32),
) struct { []const t.GraphRow, u32 } {
    const rows = must(a.alloc(t.GraphRow, commits.len));
    var lanes: std.ArrayList(?Lane) = .empty;
    var colors: Colors = .{};
    var width: u32 = 0;
    for (commits, rows, 0..) |commit, *row, i| {
        var above: std.ArrayList(t.GraphLine) = .empty;
        var below: std.ArrayList(t.GraphLine) = .empty;
        const waited = laneOf(lanes.items, commit.sha);
        const dot = waited orelse free(a, &lanes);
        const color = if (waited) |l| lanes.items[l].?.color else colors.next();
        // Each line that comes down joins the dot or passes by.
        for (lanes.items, 0..) |held, l| if (held) |lane| {
            const at: u32 = @intCast(l);
            if (std.mem.eql(u8, lane.sha, commit.sha)) {
                must(above.append(a, .{ .from = at, .to = dot, .color = lane.color }));
                lanes.items[l] = null;
            } else {
                must(above.append(a, .{ .from = at, .to = at, .color = lane.color }));
                must(below.append(a, .{ .from = at, .to = at, .color = lane.color }));
            }
        };
        var went_on = false;
        for (commit.parents, 0..) |parent, k| {
            if (places.get(parent)) |place| if (place <= i) continue;
            if (holds(commit.parents[0..k], parent)) continue;
            // The first parent with a line goes on in the dot's lane, even where another lane waits
            // for it too: the line a commit was made on keeps its lane, and the lanes meet at the
            // parent, in the leftmost.
            const goes_on = !went_on and lanes.items[dot] == null;
            if (!goes_on) if (laneOf(lanes.items, parent)) |l| {
                must(below.append(a, .{ .from = dot, .to = l, .color = lanes.items[l].?.color }));
                continue;
            };
            went_on = went_on or goes_on;
            const to = if (goes_on) dot else free(a, &lanes);
            const line_color = if (goes_on) color else colors.next();
            lanes.items[to] = .{ .sha = parent, .color = line_color };
            must(below.append(a, .{ .from = dot, .to = to, .color = line_color }));
        }
        width = @max(width, @as(u32, @intCast(lanes.items.len)));
        while (lanes.items.len != 0 and lanes.items[lanes.items.len - 1] == null) _ = lanes.pop();
        row.* = .{ .lane = dot, .color = color, .above = above.items, .below = below.items };
    }
    return .{ rows, width };
}

/// A line between two rows: the commit it goes down to, and its colour.
const Lane = struct { sha: []const u8, color: u32 };

/// The colours lines take as they start, one after the other.
const Colors = struct {
    count: u32 = 0,

    fn next(c: *Colors) u32 {
        defer c.count += 1;
        return c.count % t.graph_colors;
    }
};

/// The leftmost lane that waits for the commit `sha`; null where none does.
fn laneOf(lanes: []const ?Lane, sha: []const u8) ?u32 {
    for (lanes, 0..) |held, l| if (held) |lane| if (std.mem.eql(u8, lane.sha, sha)) return @intCast(l);
    return null;
}

/// The leftmost lane free, a new one at the right where none is.
fn free(a: Allocator, lanes: *std.ArrayList(?Lane)) u32 {
    for (lanes.items, 0..) |held, l| if (held == null) return @intCast(l);
    must(lanes.append(a, null));
    return @intCast(lanes.items.len - 1);
}

fn holds(shas: []const []const u8, sha: []const u8) bool {
    for (shas) |one| if (std.mem.eql(u8, one, sha)) return true;
    return false;
}

// ---- tests ----

const expectEqual = std.testing.expectEqual;
const expectEqualSlices = std.testing.expectEqualSlices;

/// The graph of commits `"sha:parent parent"`, newest first, in `arena`.
fn drawn(arena: Allocator, specs: []const []const u8) struct { []const t.GraphRow, u32 } {
    const commits = must(arena.alloc(t.CommitInfo, specs.len));
    var places: std.StringHashMapUnmanaged(u32) = .empty;
    for (specs, commits, 0..) |spec, *commit, i| {
        const colon = std.mem.findScalar(u8, spec, ':').?;
        var parents: std.ArrayList([]const u8) = .empty;
        var names = std.mem.tokenizeScalar(u8, spec[colon + 1 ..], ' ');
        while (names.next()) |name| must(parents.append(arena, name));
        commit.* = .{ .sha = spec[0..colon], .summary = "", .pushed = false, .tags = &.{}, .parents = parents.items };
        must(places.put(arena, commit.sha, @intCast(i)));
    }
    return draw(arena, commits, &places);
}

fn line(from: u32, to: u32, color: u32) t.GraphLine {
    return .{ .from = from, .to = to, .color = color };
}

test "a history of one branch is one lane, a line from each commit down to its parent" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const rows, const width = drawn(arena.allocator(), &.{ "c:b", "b:a", "a:" });
    try expectEqual(1, width);
    for (rows) |row| try expectEqual(.{ 0, 0 }, .{ row.lane, row.color });
    try expectEqualSlices(t.GraphLine, &.{}, rows[0].above);
    try expectEqualSlices(t.GraphLine, &.{line(0, 0, 0)}, rows[0].below);
    try expectEqualSlices(t.GraphLine, &.{line(0, 0, 0)}, rows[1].above);
    try expectEqualSlices(t.GraphLine, &.{line(0, 0, 0)}, rows[2].above);
    // The first commit ends the line.
    try expectEqualSlices(t.GraphLine, &.{}, rows[2].below);
}

test "a merge opens a lane for the branch it brought, which joins the first parent's where they meet" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // m merges f into b; f and b were made on a.
    const rows, const width = drawn(arena.allocator(), &.{ "m:b f", "f:a", "b:a", "a:" });
    try expectEqual(2, width);
    // The merge goes on in its lane to b, and a new lane, in the next colour, goes to f.
    try expectEqual(.{ 0, 0 }, .{ rows[0].lane, rows[0].color });
    try expectEqualSlices(t.GraphLine, &.{ line(0, 0, 0), line(0, 1, 1) }, rows[0].below);
    // f has its dot in that lane, b's line passes by it, and f goes on to a.
    try expectEqual(.{ 1, 1 }, .{ rows[1].lane, rows[1].color });
    try expectEqualSlices(t.GraphLine, &.{ line(0, 0, 0), line(1, 1, 1) }, rows[1].above);
    try expectEqualSlices(t.GraphLine, &.{ line(0, 0, 0), line(1, 1, 1) }, rows[1].below);
    // b's first parent, a, has a lane already, and b's line goes on in its own all the same.
    try expectEqual(.{ 0, 0 }, .{ rows[2].lane, rows[2].color });
    try expectEqualSlices(t.GraphLine, &.{ line(1, 1, 1), line(0, 0, 0) }, rows[2].below);
    // a is in the leftmost lane that waits for it, the first parent's, and f's lane joins it.
    try expectEqual(.{ 0, 0 }, .{ rows[3].lane, rows[3].color });
    try expectEqualSlices(t.GraphLine, &.{ line(0, 0, 0), line(1, 0, 1) }, rows[3].above);
}

test "two lanes that wait for one commit both join its dot, in the leftmost of them" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // Two branch tips, x and y, made on a: neither knows the other.
    const rows, const width = drawn(arena.allocator(), &.{ "x:a", "y:a", "a:" });
    try expectEqual(2, width);
    try expectEqual(.{ 0, 0 }, .{ rows[0].lane, rows[0].color });
    // y starts a lane of its own, which goes on to a though a lane waits for a already.
    try expectEqual(.{ 1, 1 }, .{ rows[1].lane, rows[1].color });
    try expectEqualSlices(t.GraphLine, &.{ line(0, 0, 0), line(1, 1, 1) }, rows[1].below);
    try expectEqual(.{ 0, 0 }, .{ rows[2].lane, rows[2].color });
    try expectEqualSlices(t.GraphLine, &.{ line(0, 0, 0), line(1, 0, 1) }, rows[2].above);
}

test "a lane freed is taken again, and a parent the list doesn't hold has its line to the bottom" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // m merges f, which ends at the root r of its own; b goes on below the list.
    const rows, const width = drawn(arena.allocator(), &.{ "m:b f", "f:r", "r:", "n:b g", "b:z" });
    try expectEqual(3, width);
    // r ends f's lane, which n, a tip no lane waits for, takes again; its second parent opens one.
    try expectEqualSlices(t.GraphLine, &.{line(0, 0, 0)}, rows[2].below);
    try expectEqual(.{ 1, 2 }, .{ rows[3].lane, rows[3].color });
    try expectEqualSlices(t.GraphLine, &.{ line(0, 0, 0), line(1, 1, 2), line(1, 2, 3) }, rows[3].below);
    // b's parent z is not listed: its line goes down out of the last row.
    try expectEqualSlices(t.GraphLine, &.{ line(2, 2, 3), line(0, 0, 0) }, rows[4].below);
}

test "a parent listed above its commit has no line" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const rows, _ = drawn(arena.allocator(), &.{ "a:", "b:a" });
    try expectEqualSlices(t.GraphLine, &.{}, rows[1].below);
    try expectEqual(0, rows[1].lane);
}
