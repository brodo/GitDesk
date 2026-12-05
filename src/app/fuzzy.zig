//! The fuzzy match of what a person typed against a text: its characters stand in the text in their
//! order, though not side by side, its letters compared whatever their case. A match ranks closer
//! as the text starts with what was typed, then as it holds it whole at the start of a word, then
//! whole elsewhere, then as its characters stand nearer to each other, and in each of those the
//! earlier it starts. It is how a field finds an issue by some characters of its title
//! (`issues.zig`).

const std = @import("std");

/// How close a text is to what was typed: the less, the closer, compared as `closer` does.
pub const Score = struct {
    tier: Tier,
    /// How many characters of the text stand between those matched, of a match `apart`; 0 else.
    gaps: u32 = 0,
    /// Where the match starts in the text.
    start: u32 = 0,

    pub const Tier = enum(u2) {
        /// The text starts with what was typed.
        prefix,
        /// The text holds it whole, where a word starts.
        word,
        /// The text holds it whole, within a word.
        within,
        /// Its characters stand in the text in their order, apart.
        apart,
    };

    /// Whether `x` is closer than `y`.
    pub fn closer(x: Score, y: Score) bool {
        if (x.tier != y.tier) return @backingInt(x.tier) < @backingInt(y.tier);
        if (x.gaps != y.gaps) return x.gaps < y.gaps;
        return x.start < y.start;
    }
};

/// How close `text` is to `typed`; null where the characters of `typed` don't stand in `text` in
/// their order. Nothing typed is a prefix of every text.
pub fn score(text: []const u8, typed: []const u8) ?Score {
    if (typed.len == 0) return .{ .tier = .prefix };
    if (typed.len > text.len) return null;
    // Whole: the first place where a word starts, else the first place.
    var first: ?usize = null;
    var at: usize = 0;
    while (at + typed.len <= text.len) {
        const found = at + (std.ascii.findIgnoreCase(text[at..], typed) orelse break);
        if (found == 0) return .{ .tier = .prefix };
        if (wordStarts(text, found)) return .{ .tier = .word, .start = @intCast(found) };
        if (first == null) first = found;
        at = found + 1;
    }
    if (first) |found| return .{ .tier = .within, .start = @intCast(found) };
    // Apart: from each place its first character stands, the rest each as soon as it stands; the
    // match with the fewest characters between.
    var best: ?Score = null;
    for (text, 0..) |c, start| {
        if (!same(c, typed[0])) continue;
        var next: usize = 1;
        var end = start;
        for (text[start + 1 ..], start + 1..) |d, i| {
            if (next == typed.len) break;
            if (same(d, typed[next])) {
                next += 1;
                end = i;
            }
        }
        // From a later start the rest stands in no more of the text.
        if (next < typed.len) break;
        const gaps = end + 1 - start - typed.len;
        const found: Score = .{ .tier = .apart, .gaps = @intCast(gaps), .start = @intCast(start) };
        if (best == null or found.closer(best.?)) best = found;
    }
    return best;
}

fn same(x: u8, y: u8) bool {
    return std.ascii.toLower(x) == std.ascii.toLower(y);
}

/// Whether a word starts at `at` of `text`: at its start, or after a character that is no letter
/// or digit.
fn wordStarts(text: []const u8, at: usize) bool {
    return at == 0 or !std.ascii.isAlphanumeric(text[at - 1]);
}

test "a match is closer as the text starts with it, holds it at a word, holds it, or holds it apart" {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(Score{ .tier = .prefix }, score("Rows nest", "").?);
    try expectEqual(Score{ .tier = .prefix }, score("Rows nest", "rOW").?);
    try expectEqual(Score{ .tier = .word, .start = 5 }, score("Rows nest", "nest").?);
    try expectEqual(Score{ .tier = .word, .start = 8 }, score("The sub-issue", "issue").?);
    try expectEqual(Score{ .tier = .within, .start = 2 }, score("Rows nest", "ws").?);
    // A word start later is closer than a place within a word earlier.
    try expectEqual(Score{ .tier = .word, .start = 9 }, score("Sparse a parse", "parse").?);
    // Apart: the fewest characters between, then the earliest.
    try expectEqual(Score{ .tier = .apart, .gaps = 4, .start = 0 }, score("Rows nest", "rn").?);
    try expectEqual(Score{ .tier = .apart, .gaps = 1, .start = 4 }, score("lib list", "ls").?);
    try expectEqual(null, score("Rows nest", "nr"));
    try expectEqual(null, score("Rows", "rowss"));
    const order = [_]Score{
        score("Rows", "ro").?,
        score("The rows", "ro").?,
        score("Arrows", "ro").?,
        score("Recover", "ro").?,
        score("Readme, old", "ro").?,
    };
    for (order[0 .. order.len - 1], order[1..]) |x, y| try std.testing.expect(x.closer(y));
}
