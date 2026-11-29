//! The words the areas of the texts share: a count's noun, names in a
//! sentence, and a commit as a dialog names it.

const std = @import("std");
const Allocator = std.mem.Allocator;
const must = @import("uim").must;

/// `one` for a count of one, else `more`.
pub fn plural(count: usize, one: []const u8, more: []const u8) []const u8 {
    return if (count == 1) one else more;
}

/// Several names in a sentence: "v1", "v1 and v2", "v1, v2 and v3".
pub fn listed(a: Allocator, names: []const []const u8) []const u8 {
    if (names.len == 0) return "";
    if (names.len == 1) return names[0];
    const head = must(std.mem.join(a, ", ", names[0 .. names.len - 1]));
    return must(a.print("{s} and {s}", .{ head, names[names.len - 1] }));
}

/// A commit as a dialog names it: the first characters of its sha, and its
/// summary where it is known.
pub fn commitName(a: Allocator, sha: []const u8, summary: ?[]const u8) []const u8 {
    const short = sha[0..@min(sha.len, 7)];
    const said = summary orelse return short;
    return must(a.print("{s} \u{201c}{s}\u{201d}", .{ short, said }));
}
