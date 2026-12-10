//! The words of a field that completes a word as it is typed: what it says of the prefixes it
//! takes, by the fields (docs/ux/macos-conventions.md, "A word completed as it is typed"), and what
//! a closing word's row says.

const std = @import("std");
const core = @import("../../app.zig");
const t = core.t;

/// What the row of a closing word says after it, "Closes #".
pub const closing_detail = "closes the issue once committed";

/// Which files a field completes after `\`: the changed files of the working tree, or any file of
/// the repository, HEAD's and the changed ones.
pub const Files = enum { changed, any };

/// What a field says of the prefixes it takes, `prefixes`, each completing the kind of `kinds` at
/// its place, in their order: each prefix with its word, `#` "issue", and the sentence "Type # to
/// complete an issue, c: a commit or \ a changed file", "\ a file" where `files` says it completes
/// any file of the repository. Where `closes`, the field completes the closing words after `#`
/// too, which the sentence says and the legend, short of room, does not.
pub fn completionHelp(
    comptime prefixes: []const []const u8,
    comptime kinds: []const t.CompletionKind,
    comptime closes: bool,
    comptime files: Files,
) t.CompletionHelp {
    return comptime said: {
        var legend: [prefixes.len]t.CompletionPrefix = undefined;
        var sentence: []const u8 = "Type";
        for (prefixes, kinds, &legend, 0..) |prefix, kind, *entry, i| {
            const short, const long = switch (kind) {
                .issue => .{ "issue", if (closes) "an issue, #cl, #fi or #re a closing word" else "an issue" },
                .commit => .{ "commit", "a commit" },
                .file => .{ "file", switch (files) {
                    .changed => "a changed file",
                    .any => "a file",
                } },
                .person => .{ "person", "a person" },
                .keyword => unreachable,
            };
            entry.* = .{ .prefix = prefix, .word = short };
            sentence = sentence ++ (if (i == 0) " " else if (i + 1 == prefixes.len) " or " else ", ") ++
                prefix ++ (if (i == 0) " to complete " else " ") ++ long;
        }
        const legend_out = legend;
        const sentence_out = sentence[0..sentence.len].*;
        break :said .{ .legend = &legend_out, .sentence = &sentence_out };
    };
}

test "the help names each prefix of a field, in its order" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    const all = comptime completionHelp(&.{ "#", "c:", "\\" }, &.{ .issue, .commit, .file }, false, .changed);
    try std.testing.expectEqual(3, all.legend.len);
    for (all.legend, [_][]const u8{ "#", "c:", "\\" }, [_][]const u8{ "issue", "commit", "file" }) |entry, p, w| {
        try expectEqualStrings(p, entry.prefix);
        try expectEqualStrings(w, entry.word);
    }
    try expectEqualStrings("Type # to complete an issue, c: a commit or \\ a changed file", all.sentence);
    const closing = comptime completionHelp(&.{ "#", "c:", "\\" }, &.{ .issue, .commit, .file }, true, .changed);
    try std.testing.expectEqual(3, closing.legend.len);
    try expectEqualStrings(
        "Type # to complete an issue, #cl, #fi or #re a closing word, c: a commit or \\ a changed file",
        closing.sentence,
    );
    const any = comptime completionHelp(&.{ "\\", "@" }, &.{ .file, .person }, false, .any);
    try expectEqualStrings("file", any.legend[0].word);
    try expectEqualStrings("Type \\ to complete a file or @ a person", any.sentence);
    const people = comptime completionHelp(&.{ "#", "c:", "@" }, &.{ .issue, .commit, .person }, false, .any);
    try expectEqualStrings("person", people.legend[2].word);
    try expectEqualStrings("Type # to complete an issue, c: a commit or @ a person", people.sentence);
    const two = comptime completionHelp(&.{ "#", "c:" }, &.{ .issue, .commit }, false, .any);
    try std.testing.expectEqual(2, two.legend.len);
    try expectEqualStrings("Type # to complete an issue or c: a commit", two.sentence);
}
