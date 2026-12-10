//! Journeys: the links of the summary and the description of the commit the history shows. An
//! issue of the repository on github.com, a person and an address open in the browser, built from
//! the remote's URL; an issue of the area Issues is selected there (docs/decisions.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794839400, .offset = 60 };
const linked_id = "2c41cac0-0000-4000-8000-000000000001";

const mirrored_id = "f0400000-0000-4000-8000-000000000040";
const numbered_id = "f0410000-0000-4000-8000-000000000041";

/// An open issue, the closed one the commit names, and two that are on the mirror `github`, whose
/// alias is `gh`, the default mirror: as 40 and as 41.
const issues: t.Issues = .{ .issues = &.{
    .{
        .id = "a1000000-0000-4000-8000-000000000001",
        .shortId = "a100000",
        .title = "Open",
        .state = .open,
        .author = ada,
    },
    .{
        .id = linked_id,
        .shortId = "2c41cac",
        .title = "Links in a message",
        .state = .closed,
        .author = ada,
        .fixedBy = "c3d4e5f",
    },
    .{
        .id = mirrored_id,
        .shortId = "f040000",
        .forgeIds = &.{.{ .mirror = "github", .label = "gh", .number = 40 }},
        .number = 40,
        .providerIds = &.{"github:ada/engine#40"},
        .title = "On the forge",
        .state = .open,
        .author = ada,
    },
    .{
        .id = numbered_id,
        .shortId = "f041000",
        .forgeIds = &.{.{ .mirror = "github", .label = "gh", .number = 41 }},
        .number = 41,
        .providerIds = &.{"github:ada/engine#41"},
        .title = "Numbered there too",
        .state = .open,
        .author = ada,
    },
} };

const linked: []const t.CommitInfo = &.{
    .{
        .sha = "b2c3d4e5f6",
        .summary = "Fix the list (#12)",
        .pushed = true,
        .tags = &.{},
        .author = ada,
        .description = "Builds 2c41cac. Thanks @grace!\nSee https://example.com/notes",
    },
    .{
        .sha = "c3d4e5f6a7",
        .summary = "Fix gh#40 and #41, not #12",
        .pushed = true,
        .tags = &.{},
        .author = ada,
        .description = "Also github:ADA/engine#40.",
    },
    .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{}, .author = ada },
};

/// A session whose window shows the history of `demo`, whose remote `origin` is at `url`, with
/// the commit that names links selected.
fn shownWith(url: []const u8) !*Journey {
    const j = try Journey.start(.{ .status = null, .issues = issues });
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{
        .commits = linked,
        .remotes = &.{.{ .name = "origin", .url = url, .trackedBy = &.{"main"} }},
    }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2c3d4e5f6"} });
    return j;
}

fn details(j: *Journey) !t.CommitDetails {
    return (try j.modelOf(.HistoryView)).commit.?;
}

fn expectText(part: t.MessagePart, text: []const u8) !void {
    try expectEqualStrings(text, part.text);
    try expectEqualStrings("", part.link);
    try expectEqual(.none, part.reference);
}

/// What a link of a message is: an address, which its help is, or an issue of the area Issues.
const LinkKind = enum { web, issue };

fn expectLink(part: t.MessagePart, text: []const u8, kind: LinkKind, help: []const u8) !void {
    try expectEqualStrings(text, part.text);
    switch (kind) {
        .web => try expectEqualStrings(help, part.link),
        .issue => {
            try expectEqual(.issue, part.reference);
            try expectEqualStrings("", part.link);
        },
    }
    try expectEqualStrings(help, part.help.?);
}

test "the commit's message has links: an issue, a person and an address of github.com, an issue of the area" {
    const j = try shownWith("git@github.com:ada/engine.git");
    defer j.destroy();
    const commit = try details(j);
    try expectEqualStrings("Fix the list (#12)", commit.summary);
    try expectEqual(3, commit.summaryParts.len);
    try expectText(commit.summaryParts[0], "Fix the list (");
    try expectLink(commit.summaryParts[1], "#12", .web, "https://github.com/ada/engine/issues/12");
    try expectText(commit.summaryParts[2], ")");
    const words = commit.descriptionParts;
    try expectEqual(6, words.len);
    try expectText(words[0], "Builds ");
    try expectLink(words[1], "2c41cac", .issue, "Links in a message");
    try expectText(words[2], ". Thanks ");
    try expectLink(words[3], "@grace", .web, "https://github.com/grace");
    try expectText(words[4], "!\nSee ");
    try expectLink(words[5], "https://example.com/notes", .web, "https://example.com/notes");
}

test "a link to an address opens it in the browser, and the history stays" {
    const j = try shownWith("https://github.com/ada/engine.git");
    defer j.destroy();
    j.send(.@"commit.link.open", .{ .message = .summary, .part = 1 });
    const request = try j.request(.@"Op.OpenLink");
    try expectEqualStrings("https://github.com/ada/engine/issues/12", request.request.@"Op.OpenLink".web);
    try j.finishEmpty(.@"Op.OpenLink");
    try j.expectStack(&.{.HistoryView});

    // A part that is text, or a link of an issue, opens nothing, and says nothing.
    const calls = j.unresolved();
    j.send(.@"commit.link.open", .{ .message = .summary, .part = 0 });
    j.send(.@"commit.link.open", .{ .message = .description, .part = 1 });
    j.send(.@"commit.link.open", .{ .message = .description, .part = 40 });
    try j.expectStack(&.{.HistoryView});
    try expectEqual(calls, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");

    // A page that doesn't open says so, titled by what failed.
    j.send(.@"commit.link.open", .{ .message = .description, .part = 5 });
    try expectEqualStrings("https://example.com/notes", (try j.request(.@"Op.OpenLink")).request.@"Op.OpenLink".web);
    try j.fail(.@"Op.OpenLink", .{ .name = .@"Shell.Refused", .cause = "No browser is set." });
    try j.expectStack(&.{ .HistoryView, .ErrorDialog });
    try expectEqualStrings("Couldn't Open the Link", (try j.modelOf(.ErrorDialog)).title);
}

test "a link to an issue of the area Issues selects it there, the list showing it" {
    const j = try shownWith("https://github.com/ada/engine.git");
    defer j.destroy();
    // The list showed the open issues found by a search.
    j.send(.@"area.select", .{ .area = .issues });
    j.send(.@"issues.search", .{ .search = "Open" });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2c3d4e5f6"} });

    // A part that is no link of an issue selects nothing.
    j.send(.@"commit.link.issue", .{ .message = .description, .part = 3 });
    try j.expectStack(&.{.HistoryView});

    j.send(.@"commit.link.issue", .{ .message = .description, .part = 1 });
    try j.expectStack(&.{.IssuesView});
    const model = try j.modelOf(.IssuesView);
    try expectEqualStrings(linked_id, model.issue.?.id);
    try expectEqual(.closed, model.state);
    try expectEqualStrings("", model.search);
    try expectEqual(1, model.rows.?.len);
    try expectEqualStrings(linked_id, model.rows.?[0].id);
}

test "while View hides the Issues, a message links none of them, and `#41` is the hosting service's" {
    const j = try shownWith("https://github.com/ada/engine.git");
    defer j.destroy();
    j.send(.@"sidebar.issues.toggle", {});
    try j.finishEmpty(.@"Op.SaveSettings");
    try j.expectStack(&.{.HistoryView});
    try expectText((try details(j)).descriptionParts[0], "Builds 2c41cac. Thanks ");
    try expect(!try j.can(.@"commit.link.issue"));

    j.send(.@"commit.select", .{ .shas = &.{"c3d4e5f6a7"} });
    const words = (try details(j)).summaryParts;
    try expectLink(words[3], "#41", .web, "https://github.com/ada/engine/issues/41");
    for (words) |part| try expect(part.reference != .issue);

    // Shown again, they link the issues again.
    j.send(.@"sidebar.issues.toggle", {});
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectLink((try details(j)).summaryParts[3], "#41", .issue, "Numbered there too");
    try expect(try j.can(.@"commit.link.issue"));
}

test "an issue's id on a forge selects it in the area Issues, `#41` of the default mirror's also on github.com" {
    const j = try shownWith("https://github.com/ada/engine.git");
    defer j.destroy();
    j.send(.@"commit.select", .{ .shas = &.{"c3d4e5f6a7"} });
    const commit = try details(j);
    const words = commit.summaryParts;
    try expectEqual(6, words.len);
    try expectText(words[0], "Fix ");
    try expectLink(words[1], "gh#40", .issue, "On the forge");
    try expectText(words[2], " and ");
    try expectLink(words[3], "#41", .issue, "Numbered there too");
    try expectText(words[4], ", not ");
    // A number no issue has on the default mirror is the hosting service's.
    try expectLink(words[5], "#12", .web, "https://github.com/ada/engine/issues/12");
    try expectEqual(3, commit.descriptionParts.len);
    try expectLink(commit.descriptionParts[1], "github:ADA/engine#40", .issue, "On the forge");

    j.send(.@"commit.link.issue", .{ .message = .summary, .part = 3 });
    try j.expectStack(&.{.IssuesView});
    var model = try j.modelOf(.IssuesView);
    try expectEqualStrings(numbered_id, model.issue.?.id);
    try expectEqualStrings("gh#41", model.issue.?.forgeIds.?);
    for (model.rows.?) |row| if (std.mem.eql(u8, row.id, mirrored_id)) {
        try expectEqualStrings("gh#40", row.forgeIds.?);
    } else if (!std.mem.eql(u8, row.id, numbered_id)) try expectEqual(null, row.forgeIds);

    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.link.issue", .{ .message = .description, .part = 1 });
    model = try j.modelOf(.IssuesView);
    try expectEqualStrings(mirrored_id, model.issue.?.id);
}

test "of a remote not on github.com, an address and an issue of the area are links, a number is not" {
    const j = try shownWith("https://example.com/ada/engine.git");
    defer j.destroy();
    const commit = try details(j);
    try expectEqual(1, commit.summaryParts.len);
    try expectText(commit.summaryParts[0], "Fix the list (#12)");
    const words = commit.descriptionParts;
    try expectEqual(4, words.len);
    try expectText(words[0], "Builds ");
    try expectLink(words[1], "2c41cac", .issue, "Links in a message");
    try expectText(words[2], ". Thanks @grace!\nSee ");
    try expectLink(words[3], "https://example.com/notes", .web, "https://example.com/notes");
}

// ---- the commits related to an issue ----

/// A commit past those the history loaded, whose summary names the linked issue by its id.
const older: t.CommitInfo = .{
    .sha = "d4e5f6a7b8",
    .summary = "Start on 2c41cac",
    .pushed = true,
    .tags = &.{},
    .author = ada,
};

test "an issue lists the commit its Fixed-By names and those whose message names it" {
    const j = try shownWith("https://github.com/ada/engine.git");
    defer j.destroy();
    // The area shown with no issue selected reads nothing of the commits.
    j.send(.@"area.select", .{ .area = .issues });
    try j.expectStack(&.{.IssuesView});
    try expect(!j.holds(.@"Op.ReadIssueCommits"));

    // An issue selected searches HEAD's history by what names it, and its Fixed-By.
    j.send(.@"issue.select", .{ .issue = linked_id });
    const asked = (try j.request(.@"Op.ReadIssueCommits")).request.@"Op.ReadIssueCommits";
    try expectEqualStrings(linked_id, asked.issue);
    try expectEqualStrings("b2c3d4e5f6", asked.from);
    try expectEqualStrings("c3d4e5f", asked.fixedBy.?);
    try expectEqualStrings("2c41cac", asked.prefix);
    try expectEqual(0, asked.numbers.len);
    try expectEqual(0, (try j.modelOf(.IssuesView)).issue.?.commits.len);

    // git's search finds more than names it: a word that goes on, `x2c41cac`, names no issue.
    const decoy: t.CommitInfo = .{
        .sha = "e5f6a7b8c9",
        .summary = "Not x2c41cac",
        .pushed = true,
        .tags = &.{},
        .author = ada,
    };
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{
        .fixedBy = "c3d4e5f6a7",
        .commits = &.{ linked[1], linked[0], decoy, older },
    } });
    const commits = (try j.modelOf(.IssuesView)).issue.?.commits;
    try expectEqual(3, commits.len);
    try expectEqualStrings("c3d4e5f6a7", commits[0].sha);
    try expect(commits[0].fixes);
    try expectEqualStrings("Fix gh#40 and #41, not #12", commits[0].summary);
    try expectEqualStrings("b2c3d4e5f6", commits[1].sha);
    try expect(!commits[1].fixes);
    try expectEqualStrings("b2c3d4e", commits[1].shortSha);
    try expectEqualStrings("Ada Lovelace", commits[1].author);
    try expect(commits[1].date.len != 0);
    try expectEqualStrings("d4e5f6a7b8", commits[2].sha);

    // Another issue shows none of them; its own are read by its number on the forge.
    j.send(.@"issue.select", .{ .issue = mirrored_id });
    try expectEqual(0, (try j.modelOf(.IssuesView)).issue.?.commits.len);
    const numbers = (try j.request(.@"Op.ReadIssueCommits")).request.@"Op.ReadIssueCommits".numbers;
    try std.testing.expectEqualSlices(u64, &.{40}, numbers);
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{ .commits = &.{linked[1]} } });
    try expectEqual(1, (try j.modelOf(.IssuesView)).issue.?.commits.len);
}

test "a commit an issue lists is selected in the history, by a search of its sha where it is not loaded" {
    const j = try shownWith("https://github.com/ada/engine.git");
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .issues });
    j.send(.@"issue.select", .{ .issue = linked_id });
    // A search that fails lists none of its commits.
    try j.fail(.@"Op.ReadIssueCommits", .{ .name = .@"Git.Failed", .cause = "git log failed" });
    try expectEqual(0, (try j.modelOf(.IssuesView)).issue.?.commits.len);
    j.send(.@"issue.select", .{ .issue = mirrored_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    j.send(.@"issue.select", .{ .issue = linked_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{ .commits = &.{ linked[0], older } } });

    // A commit it doesn't list selects nothing, and says nothing.
    const calls = j.unresolved();
    j.send(.@"issue.commit.select", .{ .sha = "a1" });
    try j.expectStack(&.{.IssuesView});
    try expectEqual(calls, j.unresolved());

    // A file's history shown ends, as another branch shown ends it.
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"changes.file.contextMenu", .{ .path = "app.js" });
    j.send(.@"file.history", {});
    try j.answer(.@"Op.ShowFileHistory", .{ .@"Git.Log" = .{ .commits = &.{linked[0]}, .total = 1 } });
    try expectEqualStrings("History of app.js", (try j.modelOf(.HistoryView)).fileHistory.?);
    // The menu of a commit of a file's history edits no message: the list is no branch's.
    j.send(.@"commit.contextMenu", .{ .sha = linked[0].sha });
    const held = (try j.withheld(.@"commit.editMessage")) orelse return error.TestExpectedWithheld;
    try expectEqual(journey.M.reasonOf(.canEditMessage, .fileHistory), held.reason);
    j.send(.dismiss, {});
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{ .commits = &.{ linked[0], older } } });

    // One the history loaded is selected there, and its diff read.
    j.send(.@"issue.commit.select", .{ .sha = "b2c3d4e5f6" });
    try j.expectStack(&.{.HistoryView});
    const loaded = (try j.request(.@"Op.ShowCommit")).request.@"Op.ShowCommit";
    try expectEqual(null, loaded.page);
    try j.answer(.@"Op.ShowCommit", .{ .@"Git.Diff" = .{} });
    var history = try j.modelOf(.HistoryView);
    try expectEqualStrings("b2c3d4e5f6", history.commit.?.sha);
    try expectEqualStrings("", history.search);
    try expectEqual(null, history.fileHistory);
    try expectEqual(3, history.commits.?.items.len);

    // One it didn't load: the history is searched by its sha, which lists it, selected.
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{ .commits = &.{ linked[0], older } } });
    j.send(.@"issue.commit.select", .{ .sha = "d4e5f6a7b8" });
    try j.expectStack(&.{.HistoryView});
    const page = try j.step(.@"Op.ShowCommit", .@"Git.Log");
    try expectEqualStrings("d4e5f6a7b8", page.search.?);
    try expectEqualStrings("b2c3d4e5f6", page.from);
    try expectEqualStrings("d4e5f6a7b8", (try j.modelOf(.HistoryView)).search);
    try j.answer(.@"Op.ShowCommit", .{ .@"Git.Log" = .{ .commits = &.{older}, .total = 1 } });
    try j.answer(.@"Op.ShowCommit", .{ .@"Git.Diff" = .{} });
    history = try j.modelOf(.HistoryView);
    try expectEqualStrings("d4e5f6a7b8", history.commit.?.sha);
    try expectEqualStrings("Start on 2c41cac", history.commit.?.summary);
    try expectEqual(1, history.commits.?.items.len);
}
