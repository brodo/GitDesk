//! Journeys: an issue's description and its comments, as they are read, name the issues, the
//! people, the files and the commits they refer to, each one the window knows, in the forms
//! completion inserts them in; a click on one selects the issue, shows the person's commits, the
//! file in the area Files or the commit in the history. What is unknown stays text, and the
//! document edited names nothing (src/app/references.zig, docs/decisions.md). So does the message
//! of the commit the history shows, a path as a whole word (src/app/message.zig).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794839400 };

const words_id = "f0400000-0000-4000-8000-000000000040";
const refers_id = "c1000000-0000-4000-8000-000000000001";

const head_sha = "b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1";
const old_sha = "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0";

const commits = [_]t.CommitInfo{
    .{ .sha = head_sha, .summary = "Add app.js", .pushed = true, .tags = &.{}, .author = ada },
    .{ .sha = old_sha, .summary = "Initial commit", .pushed = true, .tags = &.{}, .author = ada },
};

/// The issue 40 of the default mirror's forge, and one whose description and comment refer to it,
/// to Grace, to `app.js`, which the status lists as modified, and to the commits of the status,
/// beside what the window doesn't know.
const issues: t.Issues = .{
    .issues = &.{
        .{
            .id = words_id,
            .shortId = "f040000",
            .forgeIds = &.{.{ .mirror = "github", .label = "gh", .number = 40 }},
            .number = 40,
            .title = "The diff compares by words",
            .state = .open,
            .author = ada,
        },
        .{
            .id = refers_id,
            .shortId = "c100000",
            .title = "Refer to what is known",
            .state = .open,
            .author = ada,
            .description = "After #40, @grace changed `app.js` in b2c3d4e.\n\n" ++
                "Not #41, @nobody, `gone.js`, `notes.txt` or fffffff.",
            .comments = &.{.{ .author = ada, .text = "Since **a1b2c3d4e5**, see gh#40 and `src/lib/util.js`." }},
        },
    },
    .logins = &.{.{ .email = "grace@users.noreply.github.com", .login = "grace" }},
};

/// A session whose status lists `commits`, showing the area Issues, which read HEAD's files as
/// `entries`, with the issue that refers selected.
fn referringIn(entries: []const t.TreeEntry) !*Journey {
    const j = try Journey.start(.{ .issues = issues });
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = &commits }) });
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ReadHeadFiles", .{ .@"Git.Files" = .{ .rev = "HEAD", .commit = head_sha, .entries = entries } });
    j.send(.@"issue.select", .{ .issue = refers_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    return j;
}

/// The same, HEAD's file `app.js` alone.
fn referring() !*Journey {
    return referringIn(&.{.{ .path = "app.js" }});
}

/// The runs of the block `place` of `document` that refer to something, each its text, kind and
/// what a click sends, in the arena of `j`.
fn referencesOf(j: *Journey, document: t.Document, place: usize) []const t.Run {
    var out: std.ArrayList(t.Run) = .empty;
    for (document.blocks[place].runs) |run| if (run.reference != .none) out.append(j.arena.allocator(), run) catch
        @panic("out of memory");
    return out.items;
}

fn expectReference(run: t.Run, text: []const u8, kind: t.ReferenceKind, to: []const u8) !void {
    try expectEqualStrings(text, run.text);
    try expectEqual(kind, run.reference);
    try expectEqualStrings(to, run.refersTo);
}

test "an issue's description and comment name the issues, people, files and commits the window knows" {
    const j = try referring();
    defer j.destroy();
    const detail = (try j.modelOf(.IssuesView)).issue.?;
    try expectEqual(2, detail.document.blocks.len);
    const first = referencesOf(j, detail.document, 0);
    try expectEqual(4, first.len);
    try expectReference(first[0], "#40", .issue, words_id);
    try expectReference(first[1], "@grace", .person, "grace@users.noreply.github.com");
    try expectReference(first[2], "app.js", .path, "app.js");
    try expect(first[2].code);
    try expectReference(first[3], "b2c3d4e", .commit, head_sha);
    // An issue, a person, a file and a commit the window doesn't know, and a file HEAD lacks.
    try expectEqual(0, referencesOf(j, detail.document, 1).len);
    // The text around a reference keeps its words.
    var text: std.ArrayList(u8) = .empty;
    for (detail.document.blocks[0].runs) |run| try text.appendSlice(j.arena.allocator(), run.text);
    try expectEqualStrings("After #40, @grace changed app.js in b2c3d4e.", text.items);

    // A comment, a reference in bold as bold; a file HEAD's tree as read lacks is not known.
    const comment = referencesOf(j, detail.comments[0].document, 0);
    try expectEqual(2, comment.len);
    try expectReference(comment[0], "a1b2c3d4e5", .commit, old_sha);
    try expect(comment[0].bold);
    try expectReference(comment[1], "gh#40", .issue, words_id);
}

test "the path of a file the status doesn't list is known as the area Issues read HEAD's tree" {
    const j = try referringIn(&.{ .{ .path = "app.js" }, .{ .path = "src/lib/util.js" } });
    defer j.destroy();
    // The area Files was never shown.
    try expectEqual(null, j.app.files.tree.get());
    const comment = referencesOf(j, (try j.modelOf(.IssuesView)).issue.?.comments[0].document, 0);
    try expectEqual(3, comment.len);
    try expectReference(comment[2], "src/lib/util.js", .path, "src/lib/util.js");
    // Shown again with HEAD as it was, the area reads its files no more.
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"area.select", .{ .area = .issues });
    for (j.rt.calls(j.arena.allocator())) |call| try expect(call.request.call.op != .@"Op.ReadHeadFiles");
}

test "HEAD's files are read again as HEAD moved, and a read that fails says nothing" {
    const j = try referring();
    defer j.destroy();
    const moved = "c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2";
    j.notify(.{ .status = j.status(.{ .commits = &.{
        .{ .sha = moved, .summary = "Add util.js", .pushed = false, .tags = &.{}, .author = ada },
        commits[0],
        commits[1],
    } }) });
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"area.select", .{ .area = .issues });
    try expectEqualStrings("HEAD", (try j.step(.@"Op.ReadHeadFiles", .@"Git.Files")).rev);
    try j.answer(.@"Op.ReadHeadFiles", .{ .@"Git.Files" = .{ .rev = "HEAD", .commit = moved, .entries = &.{
        .{ .path = "app.js" },
        .{ .path = "src/lib/util.js" },
    } } });
    try expectEqualStrings(moved, j.app.files.head.get().?.commit.?);
    // HEAD moves again: a read that fails keeps what was read, and the area says nothing.
    j.notify(.{ .status = j.status(.{ .commits = &commits }) });
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"area.select", .{ .area = .issues });
    const id = try j.idOf(.@"Op.ReadHeadFiles");
    j.resolve(id, .{ .failure = .{ .name = .@"Git.Failed", .cause = "fatal: bad tree" } });
    try expectEqualStrings(moved, j.app.files.head.get().?.commit.?);
    try expectEqual(null, (try j.modelOf(.IssuesView)).notice);
}

test "a file of HEAD's tree is known once the area Files read it" {
    const j = try referring();
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .files });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = .{ .rev = "HEAD", .commit = head_sha, .entries = &.{
        .{ .path = "app.js" },
        .{ .path = "src/lib/util.js" },
    } } });
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    const comment = referencesOf(j, (try j.modelOf(.IssuesView)).issue.?.comments[0].document, 0);
    try expectEqual(3, comment.len);
    try expectReference(comment[2], "src/lib/util.js", .path, "src/lib/util.js");
}

test "a reference clicked selects its issue, shows the person's commits, the file or the commit" {
    const j = try referring();
    defer j.destroy();
    const first = referencesOf(j, (try j.modelOf(.IssuesView)).issue.?.document, 0);

    // The issue: selected, its detail shown.
    j.send(.@"issue.select", .{ .issue = first[0].refersTo });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    try expectEqualStrings(words_id, (try j.modelOf(.IssuesView)).issue.?.id);
    j.send(.@"issue.select", .{ .issue = refers_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });

    // The person: the history of HEAD lists their commits.
    j.send(.@"history.author", .{ .author = first[1].refersTo });
    try j.expectStack(&.{.HistoryView});
    const page = try j.step(.@"Op.ShowAuthorHistory", .@"Git.Log");
    try expectEqualStrings("grace@users.noreply.github.com", page.author.?);
    try expectEqualStrings(head_sha, page.from);
    try j.answer(.@"Op.ShowAuthorHistory", .{ .@"Git.Log" = .{ .commits = &.{}, .total = 0 } });

    // The file: the area Files reads HEAD's tree, with it selected.
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    j.send(.@"issue.path.show", .{ .path = first[2].refersTo });
    try j.expectStack(&.{.FilesView});
    const shown = (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles";
    try expectEqualStrings("HEAD", shown.rev);
    try expectEqualStrings("app.js", shown.path.?);
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = .{ .rev = "HEAD", .commit = head_sha, .entries = &.{
        .{ .path = "app.js" },
    } } });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.FileContent" = .{ .rev = head_sha, .path = "app.js" } });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Blame" = .{ .rev = head_sha, .path = "app.js" } });
    try expectEqualStrings("app.js", j.app.files.selected.get().?);

    // The commit: selected in the history, which loaded it.
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    j.send(.@"issue.commit.select", .{ .sha = first[3].refersTo });
    try j.expectStack(&.{.HistoryView});
    try expectEqual(null, (try j.request(.@"Op.ShowCommit")).request.@"Op.ShowCommit".page);
    try j.answer(.@"Op.ShowCommit", .{ .@"Git.Diff" = .{} });
    try expectEqualStrings(head_sha, (try j.modelOf(.HistoryView)).commit.?.sha);
}

// ---- a commit's message ----

/// HEAD's commit, whose message names issue 40, Grace, the older commit, `app.js`, which the
/// status lists as modified, and `src/lib/util.js`, beside what the window doesn't know.
const citing = [_]t.CommitInfo{
    .{
        .sha = head_sha,
        .summary = "Fix #40 for @grace",
        .description = "Since a1b2c3d4e5, app.js and (src/lib/util.js) changed.\nNot #41, @nobody, fffffff or gone.js.",
        .pushed = true,
        .tags = &.{},
        .author = ada,
    },
    commits[1],
};

/// A session whose history shows the commit that cites, the area Issues and the area Files never
/// shown.
fn cited() !*Journey {
    const j = try Journey.start(.{ .issues = issues });
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = &citing }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{head_sha} });
    return j;
}

/// The parts of the summary and the description of the commit the history shows that refer to
/// something, in the arena of `j`.
fn citedBy(j: *Journey) ![]const t.MessagePart {
    const details = (try j.modelOf(.HistoryView)).commit.?;
    var out: std.ArrayList(t.MessagePart) = .empty;
    for ([_][]const t.MessagePart{ details.summaryParts, details.descriptionParts }) |parts| for (parts) |part| {
        if (part.reference != .none) try out.append(j.arena.allocator(), part);
    };
    return out.items;
}

fn expectCited(part: t.MessagePart, text: []const u8, kind: t.ReferenceKind, to: []const u8) !void {
    try expectEqualStrings(text, part.text);
    try expectEqual(kind, part.reference);
    try expectEqualStrings(to, part.refersTo);
}

test "a commit's message names the issues, people, commits and files the window knows, the rest is text" {
    const j = try cited();
    defer j.destroy();
    var parts = try citedBy(j);
    try expectEqual(4, parts.len);
    try expectCited(parts[0], "#40", .issue, words_id);
    try expectEqualStrings("The diff compares by words", parts[0].help.?);
    try expectCited(parts[1], "@grace", .person, "grace@users.noreply.github.com");
    try expectCited(parts[2], "a1b2c3d4e5", .commit, old_sha);
    try expectEqualStrings("Initial commit", parts[2].help.?);
    try expectCited(parts[3], "app.js", .path, "app.js");
    // The text around them keeps its words.
    var text: std.ArrayList(u8) = .empty;
    for ((try j.modelOf(.HistoryView)).commit.?.descriptionParts) |part|
        try text.appendSlice(j.arena.allocator(), part.text);
    try expectEqualStrings(citing[0].description.?, text.items);

    // A file of HEAD the status doesn't list is known once the area Files read HEAD's tree.
    j.send(.@"area.select", .{ .area = .files });
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = .{ .rev = "HEAD", .commit = head_sha, .entries = &.{
        .{ .path = "app.js" },
        .{ .path = "src/lib/util.js" },
    } } });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{head_sha} });
    parts = try citedBy(j);
    try expectEqual(5, parts.len);
    try expectCited(parts[4], "src/lib/util.js", .path, "src/lib/util.js");
}

test "a reference of a commit's message clicked shows the issue, the person's commits, the commit or the file" {
    {
        // The issue: selected in the area Issues, as a link of a message selects it.
        const j = try cited();
        defer j.destroy();
        j.send(.@"commit.link.issue", .{ .message = .summary, .part = 1 });
        try j.expectStack(&.{.IssuesView});
        try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
        try expectEqualStrings(words_id, (try j.modelOf(.IssuesView)).issue.?.id);
    }
    {
        // The person: the history lists their commits.
        const j = try cited();
        defer j.destroy();
        j.send(.@"history.author", .{ .author = (try citedBy(j))[1].refersTo });
        try j.expectStack(&.{.HistoryView});
        const page = try j.step(.@"Op.ShowAuthorHistory", .@"Git.Log");
        try expectEqualStrings("grace@users.noreply.github.com", page.author.?);
        try j.answer(.@"Op.ShowAuthorHistory", .{ .@"Git.Log" = .{ .commits = &.{}, .total = 0 } });
    }
    {
        // The commit: selected in the history, which loaded it.
        const j = try cited();
        defer j.destroy();
        j.send(.@"commit.link.commit", .{ .sha = (try citedBy(j))[2].refersTo });
        try j.expectStack(&.{.HistoryView});
        try expectEqual(null, (try j.request(.@"Op.ShowCommit")).request.@"Op.ShowCommit".page);
        try j.answer(.@"Op.ShowCommit", .{ .@"Git.Diff" = .{} });
        try expectEqualStrings(old_sha, (try j.modelOf(.HistoryView)).commit.?.sha);
    }
    {
        // The file: the area Files reads HEAD's tree, with it selected.
        const j = try cited();
        defer j.destroy();
        j.send(.@"commit.link.path", .{ .path = (try citedBy(j))[3].refersTo });
        try j.expectStack(&.{.FilesView});
        const shown = (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles";
        try expectEqualStrings("HEAD", shown.rev);
        try expectEqualStrings("app.js", shown.path.?);
        try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = .{ .rev = "HEAD", .commit = head_sha, .entries = &.{
            .{ .path = "app.js" },
        } } });
        try j.answer(.@"Op.ShowFiles", .{ .@"Git.FileContent" = .{ .rev = head_sha, .path = "app.js" } });
        try j.answer(.@"Op.ShowFiles", .{ .@"Git.Blame" = .{ .rev = head_sha, .path = "app.js" } });
        try expectEqualStrings("app.js", j.app.files.selected.get().?);
    }
}

test "a commit or a file a commit's message doesn't name shows nothing of it" {
    const j = try cited();
    defer j.destroy();
    // A commit the message doesn't name, though the history loaded it, selects nothing.
    const calls = j.unresolved();
    j.send(.@"commit.link.commit", .{ .sha = head_sha });
    j.send(.@"commit.link.commit", .{ .sha = "fffffff" });
    try j.expectStack(&.{.HistoryView});
    try expectEqual(calls, j.unresolved());
    try expectEqualStrings(head_sha, (try j.modelOf(.HistoryView)).commit.?.sha);
    // A file the window doesn't know: HEAD's tree, no file selected.
    j.send(.@"commit.link.path", .{ .path = "gone.js" });
    try j.expectStack(&.{.FilesView});
    try expectEqual(null, (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles".path);
}

test "a commit or a file the text doesn't refer to shows nothing of it, and the edited text names nothing" {
    const j = try referring();
    defer j.destroy();
    // A commit neither the text nor the detail names selects nothing, and says nothing.
    const calls = j.unresolved();
    j.send(.@"issue.commit.select", .{ .sha = "fffffff" });
    try j.expectStack(&.{.IssuesView});
    try expectEqual(calls, j.unresolved());
    // A file the window doesn't know: HEAD's tree, no file selected.
    j.send(.@"issue.path.show", .{ .path = "gone.js" });
    try j.expectStack(&.{.FilesView});
    try expectEqual(null, (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles".path);
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = .{ .rev = "HEAD", .commit = head_sha } });

    // The description edited is its Markdown's document, which refers to nothing.
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    const edited = j.app.forms.get(.IssueForm).?.description.?;
    for (edited.blocks) |block| for (block.runs) |run| {
        try expectEqual(t.ReferenceKind.none, run.reference);
        try expectEqualStrings("", run.refersTo);
    };
}
