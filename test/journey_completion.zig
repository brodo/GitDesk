//! Journeys: the commit form completes a word as it is typed: an issue after `#`, a commit after
//! `c:`, a changed file after `\`. The shell reports the text before the caret, and the changes
//! view's model lists what completes the word, the closest first (docs/decisions.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794839400, .offset = 60 };

/// An issue on the default mirror's forge as 40, one on a mirror that is not the default as 7, and
/// one on no forge.
const issues: t.Issues = .{ .issues = &.{
    .{
        .id = "f0400000-0000-4000-8000-000000000040",
        .shortId = "f040000",
        .forgeIds = &.{.{ .mirror = "github", .label = "gh", .number = 40 }},
        .number = 40,
        .title = "The diff compares by words",
        .state = .open,
        .author = ada,
    },
    .{
        .id = "a7000000-0000-4000-8000-000000000007",
        .shortId = "a700000",
        .forgeIds = &.{.{ .mirror = "gitlab", .label = "gl", .number = 7 }},
        .title = "Words wrap in the diff",
        .state = .open,
        .author = ada,
    },
    .{
        .id = "c1000000-0000-4000-8000-000000000001",
        .shortId = "c100000",
        .title = "Completion in the commit form",
        .state = .closed,
        .author = ada,
    },
} };

/// What the list of the commit form holds, or null while none shows.
fn listed(j: *Journey) !?t.Completion {
    return (try j.modelOf(.ChangesView)).completion;
}

/// The summary typed up to its caret: the edit of the form, then what the shell reports.
fn typeSummary(j: *Journey, text: []const u8) void {
    j.edit(.{ .CommitMessageForm = .{ .summary = text } });
    j.send(.@"commit.complete", .{ .commitField = .summary, .beforeCaret = text });
}

/// The description edited to `text`, and the caret reported after `before`.
fn typeDescription(j: *Journey, text: []const u8, before: []const u8) void {
    j.edit(.{ .CommitMessageForm = .{ .description = text } });
    j.send(.@"commit.complete", .{ .commitField = .description, .beforeCaret = before });
}

test "a `#` where a word starts lists the issues, which what is typed after it narrows" {
    const j = try Journey.start(.{ .issues = issues });
    defer j.destroy();
    try expectEqual(null, try listed(j));
    // No list where the word has no trigger, or the `#` doesn't start it.
    typeSummary(j, "Fix");
    try expectEqual(null, try listed(j));
    typeSummary(j, "Fix#");
    try expectEqual(null, try listed(j));
    // Every issue, in the list's order, each with what it inserts and its title.
    typeSummary(j, "Fix #");
    const all = (try listed(j)).?;
    try expectEqual(t.CommitField.summary, all.commitField);
    try expectEqualStrings("#", all.word);
    try expectEqual(3, all.items.len);
    try expectEqual(t.CompletionKind.issue, all.items[0].kind);
    try expectEqualStrings("#40", all.items[0].insert);
    try expectEqualStrings("The diff compares by words", all.items[0].detail);
    try expectEqualStrings("gl#7", all.items[1].insert);
    try expectEqualStrings("#c100000", all.items[2].insert);
    // The title's words, the closest first: one that starts a word before one within it.
    typeSummary(j, "Fix #words");
    const words = (try listed(j)).?;
    try expectEqualStrings("#words", words.word);
    try expectEqual(2, words.items.len);
    try expectEqualStrings("gl#7", words.items[0].insert);
    // A number, and the start of an id.
    typeSummary(j, "Fix #4");
    try expectEqualStrings("#40", (try listed(j)).?.items[0].insert);
    typeSummary(j, "Fix #c10");
    try expectEqualStrings("#c100000", (try listed(j)).?.items[0].insert);
    // Nothing matches: no list.
    typeSummary(j, "Fix #zzz");
    try expectEqual(null, try listed(j));
    // Closed, it stays closed until the next report.
    typeSummary(j, "Fix #");
    j.send(.@"commit.completion.close", {});
    try expectEqual(null, try listed(j));
    try expectEqual(0, j.unresolved());
}

test "`c:` lists the commits of the branch, `\\` the changed files, in the description too" {
    const j = try Journey.start(.{});
    defer j.destroy();
    typeDescription(j, "Undoes c:ad", "Undoes c:ad");
    const commits = (try listed(j)).?;
    try expectEqual(t.CommitField.description, commits.commitField);
    try expectEqualStrings("c:ad", commits.word);
    try expectEqual(t.CompletionKind.commit, commits.items[0].kind);
    try expectEqualStrings("b2", commits.items[0].insert);
    try expectEqualStrings("Add app.js", commits.items[0].detail);
    // On a line of its own, by the start of a sha, the caret before the text after it.
    typeDescription(j, "Undoes\nc:a1 for now", "Undoes\nc:a1");
    try expectEqualStrings("a1", (try listed(j)).?.items[0].insert);
    // The form no longer holds what the shell reported: no list.
    j.edit(.{ .CommitMessageForm = .{ .description = "Undoes" } });
    try expectEqual(null, try listed(j));

    typeDescription(j, "See \\no", "See \\no");
    const files = (try listed(j)).?;
    try expectEqual(1, files.items.len);
    try expectEqual(t.CompletionKind.file, files.items[0].kind);
    try expectEqualStrings("notes.txt", files.items[0].insert);
    // A commit closes the list, and the form with it.
    j.edit(.{ .CommitMessageForm = .{ .summary = "Notes" } });
    j.send(.@"commit.submit", {});
    try j.finishWith(.@"Op.Commit", j.status(.{}));
    try expectEqual(null, try listed(j));
}
