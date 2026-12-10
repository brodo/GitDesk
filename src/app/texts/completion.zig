//! The words of a field that completes a word as it is typed: what it says of the prefixes it
//! takes, by the fields (docs/ux/macos-conventions.md, "A word completed as it is typed").

const std = @import("std");
const core = @import("../../app.zig");
const t = core.t;

/// What a field says of the prefixes it takes, `prefixes`, each completing the kind of `kinds` at
/// its place, in their order: "# issue · c: commit · \ file", and "Type # to complete an issue,
/// c: a commit or \ a changed file".
pub fn completionHelp(
    comptime prefixes: []const []const u8,
    comptime kinds: []const t.CompletionKind,
) t.CompletionHelp {
    return comptime said: {
        var legend: []const u8 = "";
        var sentence: []const u8 = "Type";
        for (prefixes, kinds, 0..) |prefix, kind, i| {
            const short, const long = switch (kind) {
                .issue => .{ "issue", "an issue" },
                .commit => .{ "commit", "a commit" },
                .file => .{ "file", "a changed file" },
            };
            legend = legend ++ (if (i == 0) "" else " · ") ++ prefix ++ " " ++ short;
            sentence = sentence ++ (if (i == 0) " " else if (i + 1 == prefixes.len) " or " else ", ") ++
                prefix ++ (if (i == 0) " to complete " else " ") ++ long;
        }
        const legend_out = legend[0..legend.len].*;
        const sentence_out = sentence[0..sentence.len].*;
        break :said .{ .legend = &legend_out, .sentence = &sentence_out };
    };
}

test "the help names each prefix of a field, in its order" {
    const all = comptime completionHelp(&.{ "#", "c:", "\\" }, &.{ .issue, .commit, .file });
    try std.testing.expectEqualStrings("# issue · c: commit · \\ file", all.legend);
    try std.testing.expectEqualStrings("Type # to complete an issue, c: a commit or \\ a changed file", all.sentence);
    const two = comptime completionHelp(&.{ "#", "c:" }, &.{ .issue, .commit });
    try std.testing.expectEqualStrings("# issue · c: commit", two.legend);
    try std.testing.expectEqualStrings("Type # to complete an issue or c: a commit", two.sentence);
}
