//! Journeys: the links of the summary and the description of the commit the history shows. An
//! issue of the repository on github.com, a person and an address open in the browser, built from
//! the remote's URL; an issue of the area Issues is selected there (docs/decisions.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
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
    .{ .id = linked_id, .shortId = "2c41cac", .title = "Links in a message", .state = .closed, .author = ada },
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
    try expectEqual(null, part.link);
}

fn expectLink(part: t.MessagePart, text: []const u8, kind: t.LinkKind, help: []const u8) !void {
    try expectEqualStrings(text, part.text);
    try expectEqual(kind, part.link.?);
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
