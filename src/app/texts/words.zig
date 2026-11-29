//! The words the areas of the texts share: a count's noun, names in a
//! sentence, an operation that waits, and a commit as a dialog names it.

const std = @import("std");
const Allocator = std.mem.Allocator;
const must = @import("uim").must;
const t = @import("../../app.zig").t;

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

/// How the texts name an operation that waits to be continued or aborted.
pub const OperationWords = struct {
    /// In a sentence, after "continue", "abort" or "aborting": "the merge", "applying patches".
    object: []const u8,
    /// In a title or a button, after "Abort" or "Continue": "Merge", "Applying Patches".
    title: []const u8,
};

/// The words of `operation`, the one table the banner, the conflicts dialog, the confirmation of
/// an abort and what a call does read; null for conflicted files a command left that is over,
/// which nothing continues or aborts.
pub fn operationWords(operation: t.Operation) ?OperationWords {
    return switch (operation) {
        .merge => .{ .object = "the merge", .title = "Merge" },
        .rebase => .{ .object = "the rebase", .title = "Rebase" },
        // GitHub Desktop's macOS menus write it "Cherry-pick" in title case.
        .cherryPick => .{ .object = "the cherry-pick", .title = "Cherry-pick" },
        .revert => .{ .object = "the revert", .title = "Revert" },
        .am => .{ .object = "applying patches", .title = "Applying Patches" },
        .conflictsLeft => null,
    };
}

/// `text` is in title case, as the title of an alert and a button are in macOS
/// (docs/ux/macos-conventions.md): every word starts with a capital, but the articles, the
/// conjunctions and the prepositions of up to four letters inside it, and a word that starts with
/// none, such as a number or a path. A title that is a whole question, "Trust example.com?", is a
/// sentence, and is not asked of.
pub fn titleCased(text: []const u8) bool {
    const small = [_][]const u8{
        "a",  "an", "the", "and", "but",  "or",   "nor",  "for",  "to", "in",
        "on", "at", "by",  "of",  "from", "with", "into", "onto", "as",
    };
    var parts = std.mem.splitScalar(u8, text, ' ');
    var first = true;
    while (parts.next()) |part| : (first = false) {
        if (part.len == 0 or !std.ascii.isLower(part[0])) continue;
        const is_small = for (small) |word| {
            if (std.mem.eql(u8, word, part)) break true;
        } else false;
        if (first or !is_small or parts.peek() == null) return false;
    }
    return true;
}

/// A test fails with `text` where it is not in title case.
pub fn expectTitleCase(text: []const u8) !void {
    if (!titleCased(text)) try std.testing.expectEqualStrings("a text in title case", text);
}

test "a title in title case has a capital on each word but the small ones inside it" {
    try std.testing.expect(titleCased("Cherry-pick 1 Commit to a Branch"));
    try std.testing.expect(titleCased("Rebase Will Require Force Push"));
    try std.testing.expect(!titleCased("Abort applying patches"));
    try std.testing.expect(!titleCased("to Begin"));
    try std.testing.expect(!titleCased("Begin to"));
}

/// A commit by the first characters of its sha, as the texts and the history's details name it:
/// "4e99f16".
pub fn shortSha(sha: []const u8) []const u8 {
    return sha[0..@min(sha.len, 7)];
}

/// A commit as a dialog names it: the first characters of its sha, and its
/// summary where it is known.
pub fn commitName(a: Allocator, sha: []const u8, summary: ?[]const u8) []const u8 {
    const short = shortSha(sha);
    const said = summary orelse return short;
    return must(a.print("{s} \u{201c}{s}\u{201d}", .{ short, said }));
}
