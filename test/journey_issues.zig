//! Journeys: the area Issues (docs/adr/0286-issues-are-an-area-of-the-window.md). Its row of the
//! sidebar counts the open issues once they were read, its milestones show their issues alone,
//! the list nests a sub-issue under its parent and is filtered, and the detail shows the issue
//! selected, whose links select the issues they name. The issues are read as the area is shown,
//! and again by a refresh once they were.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectEqualDeep = std.testing.expectEqualDeep;

const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794839400, .offset = 60 };
const grace: t.Author = .{ .name = "Grace Hopper", .email = "grace@example.com", .time = 1794843000, .offset = -300 };

const parent_id = "a1000000-0000-4000-8000-000000000001";
const sub_id = "a2000000-0000-4000-8000-000000000002";
const done_sub_id = "a3000000-0000-4000-8000-000000000003";
const blocker_id = "a4000000-0000-4000-8000-000000000004";
const closed_id = "a5000000-0000-4000-8000-000000000005";
const next_id = "m1000000-0000-4000-8000-000000000001";
const old_id = "m0000000-0000-4000-8000-000000000000";

/// The issues of the journeys, newest first: an open parent in the milestone 1.0 with two
/// sub-issues, one open and blocked by an open issue, one closed; the blocker; and a closed issue
/// of 1.0. The labels are `bug` and `ui`, by their places.
const example: t.Issues = .{
    .issues = &.{
        .{
            .id = parent_id,
            .shortId = "a100000",
            .title = "The list shows every issue",
            .state = .open,
            .labels = &.{1},
            .milestone = next_id,
            .workflow = 1,
            .author = ada,
            .description = "Each row is an issue.",
            .comments = &.{.{ .author = grace, .text = "Seen in the second window too." }},
        },
        .{
            .id = sub_id,
            .shortId = "a200000",
            .title = "Rows nest under their parents",
            .state = .open,
            .labels = &.{0},
            .milestone = next_id,
            .parent = parent_id,
            .blockedBy = &.{blocker_id},
            .workflow = 0,
            .author = grace,
        },
        .{
            .id = done_sub_id,
            .shortId = "a300000",
            .title = "A sub-issue that is done",
            .state = .closed,
            .milestone = next_id,
            .parent = parent_id,
            .author = ada,
        },
        .{
            .id = blocker_id,
            .shortId = "a400000",
            .title = "The library reads the issues",
            .state = .open,
            .workflow = 0,
            .author = ada,
        },
        .{
            .id = closed_id,
            .shortId = "a500000",
            .title = "A milestone shows its progress",
            .state = .closed,
            .milestone = next_id,
            .author = grace,
        },
    },
    .milestones = &.{
        .{ .id = old_id, .name = "0.9", .status = .completed, .done = 0, .total = 0 },
        .{ .id = next_id, .name = "1.0", .status = .open, .done = 2, .total = 4 },
    },
    .labels = &.{ "bug", "ui" },
    .workflowStates = &.{ "backlog", "in-progress" },
};

/// The model of the area Issues shown.
fn issues(j: *Journey) !t.IssuesModel {
    return j.modelOf(.IssuesView);
}

/// The ids of the rows of the list shown.
fn rowIds(j: *Journey) ![]const []const u8 {
    const rows = (try issues(j)).rows.?;
    const ids = try j.arena.allocator().alloc([]const u8, rows.len);
    for (ids, rows) |*id, row| id.* = row.id;
    return ids;
}

fn expectRows(j: *Journey, ids: []const []const u8) !void {
    try expectEqualDeep(ids, try rowIds(j));
}

/// A session with the area Issues shown, its issues `read`.
fn shownWith(read: t.Issues) !*Journey {
    const j = try Journey.start(.{});
    errdefer j.destroy();
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = read });
    return j;
}

/// The row Issues of `sidebar`.
fn issuesRow(sidebar: t.Sidebar) t.AreaItem {
    for (sidebar.areas) |item| if (item.area == .issues) return item;
    unreachable;
}

test "Issues is a row of the sidebar, and shows the issues read once it is shown" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // Before they were read, the row has no count and no milestone is listed.
    const before = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expectEqual(null, issuesRow(before).badge);
    try expectEqual(0, before.milestones.len);
    try expectEqualStrings("Issues", t.Area.issues.text());
    try expectEqualStrings("Show the issues the repository keeps", t.Area.issues.help());

    // The area shows at once, and reads them.
    j.send(.@"area.select", .{ .area = .issues });
    try j.expectView(.IssuesView);
    try j.expectRunning(&.{.@"Op.ShowIssues"});
    try expectEqual(null, (try issues(j)).rows);
    try expectEqualStrings("Loading\u{2026}", (try issues(j)).rowsLabel);
    try expectEqual(null, (try issues(j)).placeholder);
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = example });

    const model = try issues(j);
    try expectEqualStrings("Issues", model.title);
    try expectEqual(.open, model.state);
    try expectEqualStrings("3 open issues", model.rowsLabel);
    try expectEqual(null, model.empty);
    // The parent, with its open sub-issue under it, and the blocker; the closed ones are hidden.
    try expectRows(j, &.{ parent_id, sub_id, blocker_id });
    const rows = model.rows.?;
    try expect(rows[0].folder and rows[0].depth == 0 and rows[0].parent == null);
    try expectEqualStrings("1/2", rows[0].progress.?);
    try expectEqual(1, rows[0].subIssuesDone);
    try expectEqual(2, rows[0].subIssuesTotal);
    try expectEqualStrings("a100000", rows[0].shortId);
    try expectEqualDeep(@as([]const u32, &.{1}), rows[0].labels);
    try expect(!rows[1].folder and rows[1].depth == 1 and rows[1].parent.? == 0);
    try expect(rows[1].blocked and !rows[0].blocked and !rows[2].blocked);
    try expectEqual(null, rows[1].progress);
    try expect(!rows[2].folder and rows[2].depth == 0);
    // The menu Label lists the labels by their names, none checked.
    try expectEqual(2, model.labels.len);
    try expectEqualStrings("bug", model.labels[0].name);
    try expect(!model.labels[0].selected and !model.labels[1].selected);
    // No issue is selected.
    try expectEqual(null, model.issue);
    try expectEqualStrings("No issue selected", model.placeholder.?);

    // The row counts the open issues, selected; the open milestones are listed under it.
    const sidebar = model.chrome.sidebar;
    try expectEqualStrings("3", issuesRow(sidebar).badge.?);
    try expect(issuesRow(sidebar).selected);
    try expectEqual(1, sidebar.milestones.len);
    try expectEqualStrings("1.0", sidebar.milestones[0].name);
    try expectEqualStrings("2/4", sidebar.milestones[0].progress);
    try expect(!sidebar.milestones[0].selected);
    // In every area.
    j.send(.@"area.select", .{ .area = .changes });
    const in_changes = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expectEqualStrings("3", issuesRow(in_changes).badge.?);
    try expect(!issuesRow(in_changes).selected);
    try expectEqual(1, in_changes.milestones.len);
    try expect(!in_changes.milestones[0].selected);
}

test "a milestone shows its issues alone, and Issues every one" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"milestone.select", .{ .milestone = next_id });
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = example });
    try expectEqualStrings("1.0", (try issues(j)).title);
    try expectRows(j, &.{ parent_id, sub_id });
    const sidebar = (try issues(j)).chrome.sidebar;
    try expect(sidebar.milestones[0].selected and !issuesRow(sidebar).selected);
    // From another area too.
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"milestone.select", .{ .milestone = next_id });
    try j.expectView(.IssuesView);
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = example });
    try expectRows(j, &.{ parent_id, sub_id });

    // A milestone the issues read have none of shows nothing, and says nothing.
    j.send(.@"milestone.select", .{ .milestone = "m-gone" });
    try j.expectView(.IssuesView);
    try expectEqual(0, j.unresolved());
    try expectEqualStrings("1.0", (try issues(j)).title);

    // Issues shows every milestone's, and reads them again.
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = example });
    try expectEqualStrings("Issues", (try issues(j)).title);
    try expectRows(j, &.{ parent_id, sub_id, blocker_id });
    const all = (try issues(j)).chrome.sidebar;
    try expect(!all.milestones[0].selected and issuesRow(all).selected);
}

test "Closed, a label and the search filter the list, and a sub-issue whose parent is hidden stands at the top" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"issues.state", .{ .state = .closed });
    try expectEqual(.closed, (try issues(j)).state);
    try expectRows(j, &.{ done_sub_id, closed_id });
    try expectEqualStrings("2 closed issues", (try issues(j)).rowsLabel);
    const closed_rows = (try issues(j)).rows.?;
    try expect(closed_rows[0].depth == 0 and closed_rows[0].parent == null);

    j.send(.@"issues.state", .{ .state = .open });
    j.send(.@"issues.label", .{ .label = 0 });
    try expect((try issues(j)).labels[0].selected);
    try expectRows(j, &.{sub_id});
    try expectEqual(0, (try issues(j)).rows.?[0].depth);
    try expectEqualStrings("1 open issue", (try issues(j)).rowsLabel);

    // The search holds in the title, whatever the case, or starts the id, with a `#` or not.
    j.send(.@"issues.label", .{ .label = null });
    j.send(.@"issues.search", .{ .search = "  LIBRARY " });
    try expectEqualStrings("LIBRARY", (try issues(j)).search);
    try expectRows(j, &.{blocker_id});
    j.send(.@"issues.search", .{ .search = "#a2" });
    try expectRows(j, &.{sub_id});
    j.send(.@"issues.search", .{ .search = "a1" });
    try expectRows(j, &.{parent_id});

    // Nothing matches: the list says so.
    j.send(.@"issues.label", .{ .label = 0 });
    try expectRows(j, &.{});
    try expectEqualStrings("No issue matches the filter", (try issues(j)).empty.?);
    j.send(.@"issues.search", .{ .search = "" });
    j.send(.@"issues.label", .{ .label = null });
    try expectEqualStrings("", (try issues(j)).search);
    try expectRows(j, &.{ parent_id, sub_id, blocker_id });

    // A label the issues read have none of filters nothing, and says nothing.
    j.send(.@"issues.label", .{ .label = 9 });
    try expectEqual(0, j.unresolved());
    try expectRows(j, &.{ parent_id, sub_id, blocker_id });

    // With no closed issue in the milestone, the list says that none is closed.
    const open_only: t.Issues = .{ .issues = example.issues[0..2], .milestones = example.milestones };
    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = open_only });
    j.send(.@"issues.state", .{ .state = .closed });
    try expectEqualStrings("No closed issues", (try issues(j)).empty.?);
}

test "the detail shows the issue selected, and an issue it names selects it" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"issue.select", .{ .issue = parent_id });
    const model = try issues(j);
    try expect(model.rows.?[0].selected and !model.rows.?[1].selected);
    try expectEqual(null, model.placeholder);
    const parent = model.issue.?;
    try expectEqualStrings("The list shows every issue", parent.title);
    try expectEqualStrings("a100000", parent.shortId);
    try expectEqual(.open, parent.state);
    try expectEqualStrings("Open", parent.state.text());
    try expectEqualStrings("in-progress", parent.workflow.?);
    try expectEqualStrings("Ada Lovelace", parent.author);
    try expectEqualStrings("2026-11-16 15:30 +0100", parent.date);
    try expectEqualDeep(@as([]const u32, &.{1}), parent.labels);
    try expectEqualStrings("1.0", parent.milestone.?);
    try expectEqual(null, parent.parent);
    try expectEqual(0, parent.blockedBy.len);
    try expectEqual(0, parent.blocks.len);
    try expectEqualStrings("Each row is an issue.", parent.description);
    try expectEqual(1, parent.comments.len);
    try expectEqualStrings("Grace Hopper", parent.comments[0].author);
    try expectEqualStrings("2026-11-16 10:30 -0500", parent.comments[0].date);
    try expectEqualStrings("Seen in the second window too.", parent.comments[0].text);

    // The sub-issue names its parent and its blocker, each a link.
    j.send(.@"issue.select", .{ .issue = sub_id });
    const sub = (try issues(j)).issue.?;
    try expectEqualStrings(parent_id, sub.parent.?.id);
    try expectEqualStrings("a100000", sub.parent.?.shortId);
    try expectEqual(1, sub.blockedBy.len);
    try expectEqualStrings(blocker_id, sub.blockedBy[0].id);
    try expectEqualStrings("backlog", sub.workflow.?);
    j.send(.@"issue.select", .{ .issue = sub.blockedBy[0].id });
    const blocker = (try issues(j)).issue.?;
    try expectEqual(1, blocker.blocks.len);
    try expectEqualStrings(sub_id, blocker.blocks[0].id);

    // An issue the filter hides is shown too, as a link selects it; a closed one has no workflow.
    j.send(.@"issue.select", .{ .issue = closed_id });
    const closed = (try issues(j)).issue.?;
    try expectEqual(.closed, closed.state);
    try expectEqual(null, closed.workflow);
    for ((try issues(j)).rows.?) |row| try expect(!row.selected);

    // An issue the issues read hold none of selects nothing, and says nothing.
    j.send(.@"issue.select", .{ .issue = "gone" });
    try expectEqualStrings(closed_id, (try issues(j)).issue.?.id);
}

test "a repository with no issues shows the row without a count, an empty list and how to start" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .issues });
    const none: t.Issues = .{ .workflowStates = &.{ "backlog", "in-progress" } };
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = none });
    const model = try issues(j);
    try expectEqual(0, model.rows.?.len);
    try expectEqual(null, model.empty);
    try expectEqualStrings("0 open issues", model.rowsLabel);
    try expectEqualStrings("No issues yet", model.placeholder.?);
    try expectEqual(null, issuesRow(model.chrome.sidebar).badge);
    try expectEqual(0, model.chrome.sidebar.milestones.len);
}

test "a refresh reads the issues again once they were read, and a read that fails says so" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // Before the area was shown, a refresh reads none.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try expectEqual(0, j.unresolved());

    // The read fails: the notice says so, and the list is not loading.
    j.send(.@"area.select", .{ .area = .issues });
    try j.fail(.@"Op.ShowIssues", .{ .name = .@"Git.Failed", .cause = "git issue said no" });
    try expectEqualStrings("Couldn't read the issues: git issue said no", (try issues(j)).notice.?.text);
    try expectEqual(null, (try issues(j)).rows);
    try expectEqualStrings("", (try issues(j)).rowsLabel);
    // Not read, a refresh still reads none.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try expectEqual(0, j.unresolved());

    j.send(.@"area.select", .{ .area = .issues });
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = example });
    try expectEqual(null, (try issues(j)).notice);
    // Once read, a refresh reads them again, last, in every area: `git issue` closed the blocker.
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    _ = try j.step(.@"Op.RefreshStatus", .@"Git.Issues");
    try expectEqualStrings("Reading the issues\u{2026}", (try j.shown()).running[0].doing);
    var closed = example;
    var changed = example.issues[0..].*;
    changed[3].state = .closed;
    closed.issues = &changed;
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = closed });
    try expectEqual(0, j.unresolved());
    try expectEqualStrings("2", issuesRow((try j.modelOf(.ChangesView)).chrome.sidebar).badge.?);

    // A read again that fails keeps what was read, and says nothing.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try j.fail(.@"Op.RefreshStatus", .{ .name = .@"Git.Failed", .cause = "git issue said no" });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.modelOf(.ChangesView)).notice);
    try expectEqualStrings("2", issuesRow((try j.modelOf(.ChangesView)).chrome.sidebar).badge.?);
}

test "another repository forgets the issues read, the filter and the issue selected" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"issue.select", .{ .issue = parent_id });
    j.send(.@"issues.state", .{ .state = .closed });
    j.send(.@"milestone.select", .{ .milestone = next_id });
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = example });
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other" }));
    try j.expectView(.ChangesView);
    const sidebar = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expectEqual(null, issuesRow(sidebar).badge);
    try expectEqual(0, sidebar.milestones.len);
    j.send(.@"area.select", .{ .area = .issues });
    const model = try issues(j);
    try expectEqualStrings("Issues", model.title);
    try expectEqual(.open, model.state);
    try expectEqual(null, model.issue);
}
