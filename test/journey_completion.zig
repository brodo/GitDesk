//! Journeys: the commit form completes a word as it is typed: an issue after `#`, a commit after
//! `c:`, a changed file after `\`; an issue's text these, a file as code, and, after `@`, a person.
//! The shell reports the text before the caret, and the view's model lists what completes the word,
//! the closest first (docs/decisions.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794839400, .offset = 60 };

const grace: t.Author = .{ .name = "Grace Hopper", .email = "grace@users.noreply.github.com", .time = 1794839500 };

/// An issue on the default mirror's forge as 40, one on a mirror that is not the default as 7, and
/// one on no forge. The first is Ada's, assigned to Bob, known by his e-mail alone, and to Ada by
/// hers in other letters; Grace commented on the second, and has a login on the default mirror.
const issues: t.Issues = .{
    .issues = &.{
        .{
            .id = "f0400000-0000-4000-8000-000000000040",
            .shortId = "f040000",
            .forgeIds = &.{.{ .mirror = "github", .label = "gh", .number = 40 }},
            .number = 40,
            .title = "The diff compares by words",
            .state = .open,
            .author = ada,
            .assignees = &.{ "bob@example.com", "ADA@example.com" },
        },
        .{
            .id = "a7000000-0000-4000-8000-000000000007",
            .shortId = "a700000",
            .forgeIds = &.{.{ .mirror = "gitlab", .label = "gl", .number = 7 }},
            .title = "Words wrap in the diff",
            .state = .open,
            .author = ada,
            .comments = &.{.{ .author = grace, .text = "Seen here too." }},
        },
        .{
            .id = "c1000000-0000-4000-8000-000000000001",
            .shortId = "c100000",
            .title = "Completion in the commit form",
            .state = .closed,
            .author = ada,
        },
    },
    .logins = &.{.{ .email = "grace@users.noreply.github.com", .login = "grace" }},
};

/// What the list of the commit form holds, or null while none shows.
fn listed(j: *Journey) !?t.Completion {
    return (try j.modelOf(.ChangesView)).completion;
}

/// The summary typed up to its caret: the edit of the form, then what the shell reports.
fn typeSummary(j: *Journey, text: []const u8) void {
    j.edit(.{ .CommitMessageForm = .{ .summary = text } });
    j.send(.@"commit.complete", .{ .completionField = .summary, .beforeCaret = text });
}

/// The description edited to `text`, and the caret reported after `before`.
fn typeDescription(j: *Journey, text: []const u8, before: []const u8) void {
    j.edit(.{ .CommitMessageForm = .{ .description = text } });
    j.send(.@"commit.complete", .{ .completionField = .description, .beforeCaret = before });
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
    try expectEqual(t.CompletionField.summary, all.completionField);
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

test "a `#` and two letters of a closing word list it first, which the issues follow once inserted" {
    const j = try Journey.start(.{ .issues = issues });
    defer j.destroy();
    // A summary that starts with a closing word, or with its first letters, lists nothing.
    for ([_][]const u8{ "Fi", "Fix", "Fix the build", "Clo", "Res", "Closes" }) |text| {
        typeSummary(j, text);
        try expectEqual(null, try listed(j));
    }
    // Two letters after `#`, whatever their case, list the closing word they start, then the issues.
    typeSummary(j, "Count #cl");
    const word = (try listed(j)).?;
    try expectEqualStrings("#cl", word.word);
    try expectEqual(t.CompletionKind.keyword, word.items[0].kind);
    try expectEqualStrings("Closes #", word.items[0].insert);
    try expectEqualStrings("closes the issue once committed", word.items[0].detail);
    try expect(!word.items[0].spaced);
    try expect(word.items[1..].len != 0);
    for (word.items[1..]) |item| try expectEqual(t.CompletionKind.issue, item.kind);
    typeSummary(j, "Count #FI");
    try expectEqualStrings("Fixes #", (try listed(j)).?.items[0].insert);
    typeSummary(j, "Count #res");
    try expectEqualStrings("Resolves #", (try listed(j)).?.items[0].insert);
    // One letter, a number and a word no closing word starts list the issues alone, spaced.
    for ([_][]const u8{ "Count #c", "Count #4", "Count #words" }) |text| {
        typeSummary(j, text);
        for ((try listed(j)).?.items) |item| {
            try expectEqual(t.CompletionKind.issue, item.kind);
            try expect(item.spaced);
        }
    }
    // The row inserted: the issues after its `#`, and no closing word again.
    typeSummary(j, "Count Closes #");
    try expectEqual(3, (try listed(j)).?.items.len);
    typeSummary(j, "Count fixes: #wo");
    for ((try listed(j)).?.items) |item| try expectEqual(t.CompletionKind.issue, item.kind);
    // In the description, on a line of its own, and then the issue.
    typeDescription(j, "Over b2\n#re", "Over b2\n#re");
    const described = (try listed(j)).?;
    try expectEqual(t.CompletionField.description, described.completionField);
    try expectEqualStrings("Resolves #", described.items[0].insert);
    typeDescription(j, "Over b2\nResolves #4", "Over b2\nResolves #4");
    try expectEqualStrings("#40", (try listed(j)).?.items[0].insert);
    try expectEqual(0, j.unresolved());
}

test "`c:` lists the commits of the branch, `\\` the changed files, in the description too" {
    const j = try Journey.start(.{});
    defer j.destroy();
    typeDescription(j, "Undoes c:ad", "Undoes c:ad");
    const commits = (try listed(j)).?;
    try expectEqual(t.CompletionField.description, commits.completionField);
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
    // A commit's message is no Markdown: the path is inserted as it is.
    try expect(!files.items[0].code);
    // A commit closes the list, and the form with it.
    j.edit(.{ .CommitMessageForm = .{ .summary = "Notes" } });
    j.send(.@"commit.submit", {});
    try j.finishWith(.@"Op.Commit", j.status(.{}));
    try expectEqual(null, try listed(j));
}

/// The files of HEAD's tree: `app.js`, which the status lists as modified, and two it doesn't.
const head_files: []const t.TreeEntry = &.{
    .{ .path = "app.js" },
    .{ .path = "src/lib/util.js" },
    .{ .path = "README.md" },
};

/// The area Issues shown, which reads HEAD's files beside the issues, `head_files`.
fn showIssues(j: *Journey) !void {
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ReadHeadFiles", .{ .@"Git.Files" = .{ .rev = "HEAD", .commit = "b2", .entries = head_files } });
}

test "the commit form completes the changed files alone, once the area Issues read HEAD's too" {
    const j = try Journey.start(.{ .issues = issues });
    defer j.destroy();
    try showIssues(j);
    j.send(.@"area.select", .{ .area = .changes });
    typeDescription(j, "See \\", "See \\");
    const changed = (try listed(j)).?.items;
    try expectEqual(2, changed.len);
    try expectEqualStrings("app.js", changed[0].insert);
    try expectEqualStrings("notes.txt", changed[1].insert);
    typeDescription(j, "See \\util", "See \\util");
    try expectEqual(null, try listed(j));
    try expectEqualStrings(
        "Type # to complete an issue, #cl, #fi or #re a closing word, c: a commit or \\ a changed file",
        (try j.modelOf(.ChangesView)).completionHelp.sentence,
    );
}

/// A session that shows the area Issues, with the issue 40 selected.
fn issueSelected() !*Journey {
    const j = try Journey.start(.{ .issues = issues });
    errdefer j.destroy();
    try showIssues(j);
    j.send(.@"issue.select", .{ .issue = issues.issues[0].id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    return j;
}

/// What the list of the detail of the issue selected holds, or null while none shows.
fn listedInDetail(j: *Journey) !?t.Completion {
    return (try j.modelOf(.IssuesView)).completion;
}

/// A field of the detail edited to `text`, and the caret reported after `before`.
fn typeInDetail(j: *Journey, field: t.CompletionField, text: []const u8, before: []const u8) void {
    switch (field) {
        .comment => j.edit(.{ .IssueForm = .{ .comment = j.plain(text) } }),
        .description => j.edit(.{ .IssueForm = .{ .description = j.plain(text) } }),
        .summary => unreachable,
    }
    j.send(.@"issue.complete", .{ .completionField = field, .beforeCaret = before });
}

/// Checks that `completion` lists the one changed file `notes.txt` names, as code.
fn expectNotesAsCode(completion: ?t.Completion) !void {
    const files = completion.?;
    try expectEqualStrings("\\no", files.word);
    try expectEqual(1, files.items.len);
    try expectEqual(t.CompletionKind.file, files.items[0].kind);
    try expectEqualStrings("notes.txt", files.items[0].insert);
    try expect(files.items[0].code);
    try expect(files.items[0].spaced);
}

/// Checks that `completion` lists `src/lib/util.js`, a file of HEAD the status doesn't list, as code.
fn expectUtilAsCode(completion: ?t.Completion) !void {
    const files = completion.?;
    try expectEqualStrings("\\util", files.word);
    try expectEqual(1, files.items.len);
    try expectEqual(t.CompletionKind.file, files.items[0].kind);
    try expectEqualStrings("src/lib/util.js", files.items[0].insert);
    try expect(files.items[0].code);
}

test "an issue's comment completes an issue after `#`, a commit after `c:` and a file after `\\`" {
    const j = try issueSelected();
    defer j.destroy();
    try expectEqual(null, try listedInDetail(j));
    // The issues whose titles hold what is typed, as the commit form lists them.
    typeInDetail(j, .comment, "See #words", "See #words");
    const linked = (try listedInDetail(j)).?;
    try expectEqual(t.CompletionField.comment, linked.completionField);
    try expectEqualStrings("#words", linked.word);
    try expectEqual(2, linked.items.len);
    try expectEqual(t.CompletionKind.issue, linked.items[0].kind);
    try expectEqualStrings("gl#7", linked.items[0].insert);
    try expectEqualStrings("Words wrap in the diff", linked.items[0].detail);
    // A commit of the branch, by the start of its sha.
    typeInDetail(j, .comment, "Undone by c:ad", "Undone by c:ad");
    const commits = (try listedInDetail(j)).?;
    try expectEqualStrings("c:ad", commits.word);
    try expectEqual(t.CompletionKind.commit, commits.items[0].kind);
    try expectEqualStrings("b2", commits.items[0].insert);
    try expectEqualStrings("Add app.js", commits.items[0].detail);
    // No closing word: only a commit closes an issue.
    typeInDetail(j, .comment, "See #res", "See #res");
    for ((try listedInDetail(j)).?.items) |item| try expectEqual(t.CompletionKind.issue, item.kind);
    // A changed file, inserted as code; every file after the `\` alone, the changed ones first,
    // and those of HEAD's tree the status doesn't list.
    typeInDetail(j, .comment, "See \\no", "See \\no");
    try expectNotesAsCode(try listedInDetail(j));
    typeInDetail(j, .comment, "See \\", "See \\");
    const every = (try listedInDetail(j)).?.items;
    try expectEqual(4, every.len);
    for (every, [_][]const u8{ "app.js", "notes.txt", "src/lib/util.js", "README.md" }) |item, path| {
        try expectEqualStrings(path, item.insert);
        try expect(item.code);
    }
    // A file the status doesn't list.
    typeInDetail(j, .comment, "See \\util", "See \\util");
    try expectUtilAsCode(try listedInDetail(j));
    // A field the detail has not completes nothing.
    j.edit(.{ .IssueForm = .{ .comment = j.plain("See #") } });
    j.send(.@"issue.complete", .{ .completionField = .summary, .beforeCaret = "See #" });
    try expectEqual(null, try listedInDetail(j));
    // Closed, it stays closed until the next report.
    typeInDetail(j, .comment, "See #", "See #");
    try expectEqual(3, (try listedInDetail(j)).?.items.len);
    j.send(.@"issue.completion.close", {});
    try expectEqual(null, try listedInDetail(j));
    try expectEqual(0, j.unresolved());
}

test "the description edited in an issue's detail completes an issue, a commit and a file" {
    const j = try issueSelected();
    defer j.destroy();
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    // A number, on the first line.
    typeInDetail(j, .description, "Fixes #4\nAfter c:a1", "Fixes #4");
    const linked = (try listedInDetail(j)).?;
    try expectEqual(t.CompletionField.description, linked.completionField);
    try expectEqualStrings("#4", linked.word);
    try expectEqualStrings("#40", linked.items[0].insert);
    // A commit on a line of its own.
    typeInDetail(j, .description, "Fixes #4\nAfter c:a1", "Fixes #4\nAfter c:a1");
    try expectEqualStrings("a1", (try listedInDetail(j)).?.items[0].insert);
    // A file, inserted as code, changed or not.
    typeInDetail(j, .description, "See \\no", "See \\no");
    try expectNotesAsCode(try listedInDetail(j));
    typeInDetail(j, .description, "See \\util", "See \\util");
    try expectUtilAsCode(try listedInDetail(j));
    // Of a document, the text before the caret within its block: an item of a list, in runs.
    j.edit(.{ .IssueForm = .{ .description = .{ .blocks = &.{
        .{ .kind = .paragraph, .runs = &.{.{ .text = "Why" }} },
        .{ .kind = .listItem, .listDepth = 1, .runs = &.{ .{ .text = "Fixes", .bold = true }, .{ .text = " #4" } } },
    } } } });
    j.send(.@"issue.complete", .{ .completionField = .description, .beforeCaret = "Fixes #4" });
    try expectEqualStrings("#40", (try listedInDetail(j)).?.items[0].insert);
    j.send(.@"issue.complete", .{ .completionField = .description, .beforeCaret = "Why\nFixes #4" });
    try expectEqual(null, try listedInDetail(j));
    // The edit ended, the field holds nothing: no list.
    typeInDetail(j, .description, "Fixes #", "Fixes #");
    try expectEqual(3, (try listedInDetail(j)).?.items.len);
    j.send(.@"issue.text.cancel", .{ .issueText = .description });
    try expectEqual(null, try listedInDetail(j));
    try expectEqual(0, j.unresolved());
}

test "a path completed in a description is saved as a code span, byte for byte" {
    const j = try issueSelected();
    defer j.destroy();
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    j.edit(.{ .IssueForm = .{ .description = .{ .blocks = &.{
        .{ .kind = .paragraph, .runs = &.{.{ .text = "See \\no" }} },
    } } } });
    j.send(.@"issue.complete", .{ .completionField = .description, .beforeCaret = "See \\no" });
    try expectNotesAsCode(try listedInDetail(j));
    // What the editor makes of the row: the word replaced by the path as code, and a space, after
    // which the text goes on.
    const runs: []const t.Run = &.{ .{ .text = "See " }, .{ .text = "notes.txt", .code = true }, .{ .text = " too" } };
    j.edit(.{ .IssueForm = .{ .description = .{ .blocks = &.{.{ .kind = .paragraph, .runs = runs }} } } });
    j.send(.@"issue.text.save", .{ .issueText = .description });
    const r = (try j.request(.@"Op.EditIssue")).request;
    try expectEqualStrings("See `notes.txt` too", r.@"Op.EditIssue".change.description.text);
}

/// What the list of the sheet New Issue holds, or null while none shows.
fn listedInSheet(j: *Journey) !?t.Completion {
    return (try j.modelOf(.NewIssueDialog)).completion;
}

/// The description of New Issue typed up to its caret.
fn typeInSheet(j: *Journey, text: []const u8) void {
    j.edit(.{ .NewIssueDialog = .{ .description = j.plain(text) } });
    j.send(.@"issue.new.complete", .{ .completionField = .description, .beforeCaret = text });
}

test "the description of New Issue completes an issue, a commit and a file" {
    const j = try Journey.start(.{ .issues = issues });
    defer j.destroy();
    try showIssues(j);
    j.send(.@"issue.new.open", {});
    try j.expectStack(&.{ .IssuesView, .NewIssueDialog });
    try expectEqual(null, try listedInSheet(j));
    typeInSheet(j, "Blocks #");
    const all = (try listedInSheet(j)).?;
    try expectEqual(t.CompletionField.description, all.completionField);
    try expectEqual(3, all.items.len);
    try expectEqualStrings("#40", all.items[0].insert);
    try expectEqualStrings("gl#7", all.items[1].insert);
    try expectEqualStrings("#c100000", all.items[2].insert);
    typeInSheet(j, "Reverts c:b");
    const commits = (try listedInSheet(j)).?;
    try expectEqual(t.CompletionKind.commit, commits.items[0].kind);
    try expectEqualStrings("b2", commits.items[0].insert);
    // No closing word; a file, inserted as code.
    typeInSheet(j, "See #res");
    for ((try listedInSheet(j)).?.items) |item| try expectEqual(t.CompletionKind.issue, item.kind);
    typeInSheet(j, "See \\no");
    try expectNotesAsCode(try listedInSheet(j));
    typeInSheet(j, "See \\util");
    try expectUtilAsCode(try listedInSheet(j));
    // Closed, it stays closed until the next report.
    typeInSheet(j, "Blocks #");
    j.send(.@"issue.new.completion.close", {});
    try expectEqual(null, try listedInSheet(j));
    // The list is the sheet's: the detail under it shows none, then or once the sheet is gone.
    typeInSheet(j, "Blocks #");
    try expectEqual(null, (try j.modelOf(.IssuesView)).completion);
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.IssuesView});
    try expectEqual(null, (try j.modelOf(.IssuesView)).completion);
    try expectEqual(0, j.unresolved());
}

/// The commits of the branch, by Linus, and by Ada as her issues name her.
const authored: []const t.CommitInfo = &.{
    .{
        .sha = "b2",
        .summary = "Add app.js",
        .pushed = true,
        .tags = &.{},
        .author = .{ .name = "Linus Torvalds", .email = "linus@example.com", .time = 1794839600 },
    },
    .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{}, .author = ada },
};

/// Every person the issues and the history name, each once, by name, else by e-mail: what each
/// inserts, and its detail.
fn expectEveryone(completion: t.Completion) !void {
    try expectEqualStrings("@", completion.word);
    const inserts = [_][]const u8{ "Ada Lovelace", "bob@example.com", "@grace", "Linus Torvalds" };
    // What the insert doesn't say: the e-mail after a name, nothing after an e-mail, the name and the
    // e-mail after a login.
    const details = [_][]const u8{
        "ada@example.com",
        "",
        "Grace Hopper <grace@users.noreply.github.com>",
        "linus@example.com",
    };
    try expectEqual(inserts.len, completion.items.len);
    for (completion.items, inserts, details) |item, insert, detail| {
        try expectEqual(t.CompletionKind.person, item.kind);
        try expectEqualStrings(insert, item.insert);
        try expectEqualStrings(detail, item.detail);
    }
}

test "an issue's comment and its description complete a person after `@`, each once" {
    const j = try issueSelected();
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = authored }) });
    // Ada, the author, an assignee in other letters and a commit's author, is listed once; Bob by
    // his e-mail, as only an assignment names him; Grace by her login; Linus by his commit.
    typeInDetail(j, .comment, "Thanks @", "Thanks @");
    const everyone = (try listedInDetail(j)).?;
    try expectEqual(t.CompletionField.comment, everyone.completionField);
    try expectEveryone(everyone);
    // By the name, the e-mail address and the login.
    typeInDetail(j, .comment, "Thanks @hop", "Thanks @hop");
    try expectEqualStrings("@grace", (try listedInDetail(j)).?.items[0].insert);
    typeInDetail(j, .comment, "Thanks @bob", "Thanks @bob");
    try expectEqualStrings("bob@example.com", (try listedInDetail(j)).?.items[0].insert);
    typeInDetail(j, .comment, "Thanks @grace", "Thanks @grace");
    try expectEqualStrings("@grace", (try listedInDetail(j)).?.items[0].insert);
    // An e-mail address in the text is no word that starts with `@`.
    typeInDetail(j, .comment, "Mail ada@ex", "Mail ada@ex");
    try expectEqual(null, try listedInDetail(j));
    typeInDetail(j, .comment, "Mail a@b.c", "Mail a@b.c");
    try expectEqual(null, try listedInDetail(j));
    typeInDetail(j, .comment, "Thanks @zzz", "Thanks @zzz");
    try expectEqual(null, try listedInDetail(j));

    j.send(.@"issue.text.edit", .{ .issueText = .description });
    typeInDetail(j, .description, "Fixes #40\nAsk @lin", "Fixes #40\nAsk @lin");
    const linus = (try listedInDetail(j)).?;
    try expectEqual(t.CompletionField.description, linus.completionField);
    try expectEqual(1, linus.items.len);
    try expectEqualStrings("Linus Torvalds", linus.items[0].insert);
    try expectEqual(0, j.unresolved());
}

test "New Issue's description completes a person after `@`, and the commit form none" {
    const j = try Journey.start(.{ .issues = issues });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = authored }) });
    // The commit form names no person, and lists none after `@`.
    const commit_help = (try j.modelOf(.ChangesView)).completionHelp;
    for (commit_help.legend) |entry| try expect(!std.mem.eql(u8, entry.prefix, "@"));
    typeSummary(j, "Thanks @");
    try expectEqual(null, try listed(j));
    typeDescription(j, "Thanks @gra", "Thanks @gra");
    try expectEqual(null, try listed(j));

    j.send(.@"area.select", .{ .area = .issues });
    // The fields of an issue's text name `@` last.
    const detail_help = (try j.modelOf(.IssuesView)).completionHelp;
    try expectEqualStrings("@", detail_help.legend[detail_help.legend.len - 1].prefix);
    try expectEqualStrings("person", detail_help.legend[detail_help.legend.len - 1].word);
    j.send(.@"issue.new.open", {});
    const sheet_help = (try j.modelOf(.NewIssueDialog)).completionHelp;
    try expectEqualStrings(
        "Type # to complete an issue, c: a commit, \\ a file or @ a person",
        sheet_help.sentence,
    );
    typeInSheet(j, "Asks @");
    try expectEveryone((try listedInSheet(j)).?);
    typeInSheet(j, "Asks @ada");
    try expectEqualStrings("Ada Lovelace", (try listedInSheet(j)).?.items[0].insert);
}
