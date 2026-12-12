//! Journeys: the area Issues (docs/adr/0286-issues-are-an-area-of-the-window.md). Its row of the
//! sidebar counts the open issues, its milestones show their issues alone, the list nests a
//! sub-issue under its parent and is filtered, and the detail shows the issue selected, whose
//! links select the issues they name. The issues are read as a window opens a working tree, after
//! its status, and again by every refresh, last; the area reads them only where none were read.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const Rt = journey.Rt;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectEqualDeep = std.testing.expectEqualDeep;
const gitdesk_texts = @import("gitdesk_app").texts;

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

/// A session whose window opened `demo`, which keeps `read`, with the area Issues shown, which read
/// HEAD's files.
fn shownWith(read: t.Issues) !*Journey {
    const j = try Journey.start(.{ .issues = read });
    errdefer j.destroy();
    j.send(.@"area.select", .{ .area = .issues });
    try j.readHeadFiles(&.{});
    j.asked.clearRetainingCapacity();
    return j;
}

/// A session whose window read the status of `demo` as it opened, and waits for its issues.
fn opening() !*Journey {
    const j = try Journey.begin();
    errdefer j.destroy();
    const options: journey.Options = .{};
    try j.gitFound(options.git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = j.saved(options) });
    const identity: t.Identity = .{ .name = "Ada", .email = "ada@example.com" };
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{ .identity = identity } });
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{}) });
    return j;
}

/// The row Issues of `sidebar`.
fn issuesRow(sidebar: t.Sidebar) t.AreaItem {
    for (sidebar.areas) |item| if (item.area == .issues) return item;
    unreachable;
}

test "a window reads the issues after its status, and the row Issues counts them from the start" {
    const j = try opening();
    defer j.destroy();
    // The changes show once the status is read; the issues are read after it, beside them.
    try j.expectSteps(&.{ .@"Git.Version", .@"State.Read", .@"Git.Identity", .@"Git.Status", .@"Git.Issues" });
    try j.expectView(.ChangesView);
    try j.expectRunning(&.{.@"Op.ReadIssues"});
    try expectEqualStrings("Reading the issues\u{2026}", (try j.shown()).running[0].doing);
    // Before they were read, the row has no count and no milestone is listed.
    const before = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expectEqual(null, issuesRow(before).badge);
    try expectEqual(0, before.milestones.len);
    try expectEqualStrings("Issues", t.Area.issues.text());
    try expectEqualStrings("Show the issues the repository keeps", t.Area.issues.help());
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = example });
    try expectEqual(0, j.unresolved());

    // The row counts the open issues, and the open milestones are listed under it, with no click.
    const sidebar = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expectEqualStrings("3", issuesRow(sidebar).badge.?);
    try expect(!issuesRow(sidebar).selected);
    try expectEqual(1, sidebar.milestones.len);
    try expectEqualStrings("1.0", sidebar.milestones[0].name);
    try expectEqualStrings("2/4", sidebar.milestones[0].progress);
    try expect(!sidebar.milestones[0].selected);
    // A milestone shows its issues without reading them again; HEAD's files are read.
    j.send(.@"milestone.select", .{ .milestone = next_id });
    try j.expectView(.IssuesView);
    try j.readHeadFiles(&.{});
    try expectEqual(0, j.unresolved());
    try expectRows(j, &.{ parent_id, sub_id });
}

test "Issues shows the issues read at once, and reads none again" {
    const j = try Journey.start(.{ .issues = example });
    defer j.destroy();
    j.asked.clearRetainingCapacity();
    j.send(.@"area.select", .{ .area = .issues });
    try j.expectView(.IssuesView);
    // HEAD's files alone are read, the list shown without them.
    try j.expectSteps(&.{.@"Git.Files"});
    try expect((try issues(j)).rows != null);
    try j.readHeadFiles(&.{});
    try expectEqual(0, j.unresolved());
    // Shown again with HEAD as it was, the area reads nothing.
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"area.select", .{ .area = .issues });
    try expectEqual(0, j.unresolved());
    try j.expectSteps(&.{});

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
    try expectEqualStrings("1.0", (try issues(j)).title);
    try expectRows(j, &.{ parent_id, sub_id });
    const sidebar = (try issues(j)).chrome.sidebar;
    try expect(sidebar.milestones[0].selected and !issuesRow(sidebar).selected);
    // From another area too.
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"milestone.select", .{ .milestone = next_id });
    try j.expectView(.IssuesView);
    try expectRows(j, &.{ parent_id, sub_id });

    // A milestone the issues read have none of shows nothing, and says nothing.
    j.send(.@"milestone.select", .{ .milestone = "m-gone" });
    try j.expectView(.IssuesView);
    try expectEqual(0, j.unresolved());
    try expectEqualStrings("1.0", (try issues(j)).title);

    // Issues shows every milestone's.
    j.send(.@"area.select", .{ .area = .issues });
    try expectEqual(0, j.unresolved());
    try expectEqualStrings("Issues", (try issues(j)).title);
    try expectRows(j, &.{ parent_id, sub_id, blocker_id });
    const all = (try issues(j)).chrome.sidebar;
    try expect(!all.milestones[0].selected and issuesRow(all).selected);
}

/// Whether the sidebar of the changes checks the item of View that shows `section`.
fn checked(sidebar: t.Sidebar, section: t.SidebarSection) bool {
    for (sidebar.sections) |item| if (item.section == section) return item.shown;
    unreachable;
}

fn listsIssues(sidebar: t.Sidebar) bool {
    for (sidebar.areas) |item| if (item.area == .issues) return true;
    return false;
}

test "View hides the Issues with their milestones: a window on them shows the Changes, and nothing leads there" {
    const j = try shownWith(example);
    defer j.destroy();
    try expectEqualStrings("Show Issues in Sidebar", t.SidebarSection.issues.text());
    try expectEqualStrings("Show Milestones in Sidebar", t.SidebarSection.milestones.text());
    j.send(.@"milestone.select", .{ .milestone = next_id });
    try j.expectView(.IssuesView);
    var sidebar = (try issues(j)).chrome.sidebar;
    try expect(checked(sidebar, .issues) and checked(sidebar, .milestones) and checked(sidebar, .reflog));

    // Hidden, at once: the row goes with its count and the milestones, and the window shows the
    // Changes. The settings are saved with it.
    j.send(.@"sidebar.issues.toggle", {});
    try j.expectView(.ChangesView);
    sidebar = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expect(!listsIssues(sidebar));
    try expectEqual(0, sidebar.milestones.len);
    try expect(!checked(sidebar, .issues) and checked(sidebar, .milestones));
    const saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings".settings.?;
    try expect(!saved.showIssues and saved.showMilestones and saved.showReflog);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expect(!j.state().settings.showIssues);

    // Nothing leads there: the area's item stays in the Changes, and a milestone and the item of
    // the milestones are withheld.
    j.send(.@"area.select", .{ .area = .issues });
    try j.expectView(.ChangesView);
    try expect(!try j.can(.@"milestone.select"));
    try expect(!try j.can(.@"sidebar.milestones.toggle"));
    try expect(try j.can(.@"sidebar.issues.toggle"));

    // Shown again, the row is back with its count and the milestones, and selects the area.
    j.send(.@"sidebar.issues.toggle", {});
    try j.finishEmpty(.@"Op.SaveSettings");
    sidebar = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expectEqualStrings("3", issuesRow(sidebar).badge.?);
    try expectEqual(1, sidebar.milestones.len);
    try expect(checked(sidebar, .issues));
    j.send(.@"area.select", .{ .area = .issues });
    try j.expectView(.IssuesView);

    // The milestones hidden alone: the Issues stay, with their count, and the group goes; a window
    // on a milestone stays on its issues, the row Issues selected.
    j.send(.@"milestone.select", .{ .milestone = next_id });
    j.send(.@"sidebar.milestones.toggle", {});
    try j.finishEmpty(.@"Op.SaveSettings");
    try j.expectView(.IssuesView);
    sidebar = (try issues(j)).chrome.sidebar;
    try expectEqual(0, sidebar.milestones.len);
    try expect(issuesRow(sidebar).selected);
    try expect(checked(sidebar, .issues) and !checked(sidebar, .milestones));
    try expect(!try j.can(.@"milestone.select"));
}

test "a save of the sidebar's parts that fails shows them as they were saved, and says so" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"sidebar.issues.toggle", {});
    try j.expectView(.ChangesView);
    try j.fail(.@"Op.SaveSettings", .{ .name = .@"Git.Failed", .cause = "The disk is full." });
    const sidebar = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expect(listsIssues(sidebar) and checked(sidebar, .issues));
    try expect(j.state().settings.showIssues);
}

test "Closed, a label and the search filter the list, and a sub-issue whose parent is hidden stands at the top" {
    const j = try shownWith(example);
    defer j.destroy();
    // Each of Open and Closed has its words and its help.
    try expectEqualStrings("Show the open issues", t.IssueState.open.help());
    try expectEqualStrings("Show the closed issues", t.IssueState.closed.help());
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

    // With no closed issue, which a refresh read, the list says that none is closed.
    const open_only: t.Issues = .{ .issues = example.issues[0..2], .milestones = example.milestones };
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = open_only });
    j.send(.@"issues.state", .{ .state = .closed });
    try expectEqualStrings("No closed issues", (try issues(j)).empty.?);
}

test "the detail shows the issue selected, and an issue it names selects it" {
    const j = try shownWith(example);
    defer j.destroy();
    // Two hours after Grace commented, three after Ada wrote the issue.
    try j.post(.{ .minute = .{ .milliseconds = (grace.time + 2 * std.time.s_per_hour) * std.time.ms_per_s } });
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
    try expectEqualStrings("3 hours ago", parent.date);
    try expectEqualDeep(@as([]const u32, &.{1}), parent.labels);
    try expectEqualStrings("1.0", parent.milestone.?);
    try expectEqual(null, parent.parent);
    try expectEqual(0, parent.blockedBy.len);
    try expectEqual(0, parent.blocks.len);
    try expectEqualStrings("Each row is an issue.", parent.description);
    try expectEqual(1, parent.comments.len);
    try expectEqualStrings("Grace Hopper", parent.comments[0].author);
    try expectEqualStrings("2 hours ago", parent.comments[0].date);
    try expectEqualStrings("Seen in the second window too.", parent.comments[0].text);

    // From seven days on, the date in the author's time zone, as a commit's row says it.
    try j.post(.{ .minute = .{ .milliseconds = (grace.time + std.time.s_per_week) * std.time.ms_per_s } });
    const later = (try issues(j)).issue.?;
    try expectEqualStrings("2026-11-16 15:30", later.date);
    try expectEqualStrings("2026-11-16 10:30", later.comments[0].date);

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
    const j = try shownWith(.{ .workflowStates = &.{ "backlog", "in-progress" } });
    defer j.destroy();
    const model = try issues(j);
    try expectEqual(0, model.rows.?.len);
    try expectEqual(null, model.empty);
    try expectEqualStrings("0 open issues", model.rowsLabel);
    try expectEqualStrings("No issues yet", model.placeholder.?);
    try expectEqual(null, issuesRow(model.chrome.sidebar).badge);
    try expectEqual(0, model.chrome.sidebar.milestones.len);
}

test "a read as the window opens that fails says nothing, and the area says why once it is shown" {
    const j = try opening();
    defer j.destroy();
    try j.fail(.@"Op.ReadIssues", .{ .name = .@"Git.Failed", .cause = "git issue said no" });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.modelOf(.ChangesView)).notice);
    try expectEqual(null, issuesRow((try j.modelOf(.ChangesView)).chrome.sidebar).badge);

    // None were read: the area reads them as it shows, and a read that fails says so there; the list
    // is not loading.
    j.send(.@"area.select", .{ .area = .issues });
    try j.expectRunning(&.{ .@"Op.ShowIssues", .@"Op.ReadHeadFiles" });
    try expectEqual(null, (try issues(j)).rows);
    try expectEqualStrings("Loading\u{2026}", (try issues(j)).rowsLabel);
    try expectEqual(null, (try issues(j)).placeholder);
    try j.fail(.@"Op.ShowIssues", .{ .name = .@"Git.Failed", .cause = "git issue said no" });
    try j.readHeadFiles(&.{});
    try expectEqualStrings("Couldn't read the issues: git issue said no", (try issues(j)).notice.?.text);
    try expectEqual(null, (try issues(j)).rows);
    try expectEqualStrings("", (try issues(j)).rowsLabel);

    // A refresh reads them still, last, and the list shows them.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = example });
    try expectEqual(0, j.unresolved());
    try expectRows(j, &.{ parent_id, sub_id, blocker_id });
    try expectEqualStrings("3", issuesRow((try issues(j)).chrome.sidebar).badge.?);
}

test "the area shown with no issues read reads them, and HEAD's files beside them, which may come first" {
    const j = try opening();
    defer j.destroy();
    try j.fail(.@"Op.ReadIssues", .{ .name = .@"Git.Failed", .cause = "git issue said no" });
    j.asked.clearRetainingCapacity();
    j.send(.@"area.select", .{ .area = .issues });
    // Both reads begin in the message that shows the area.
    try j.expectSteps(&.{ .@"Git.Issues", .@"Git.Files" });
    try expectEqual(M.Task.ReadHeadFiles, (try j.request(.@"Op.ReadHeadFiles")).call.task.?);
    try expectEqualStrings("HEAD", (try j.step(.@"Op.ReadHeadFiles", .@"Git.Files")).rev);
    try j.readHeadFiles(&.{.{ .path = "app.js" }});
    try expectEqualStrings("app.js", j.app.files.head.get().?.entries[0].path);
    try expectEqual(null, (try issues(j)).rows);
    try j.expectRunning(&.{.@"Op.ShowIssues"});
    try j.answer(.@"Op.ShowIssues", .{ .@"Git.Issues" = example });
    try expectRows(j, &.{ parent_id, sub_id, blocker_id });
    try expectEqual(0, j.unresolved());
}

test "showing the area again while HEAD's files are read leaves that read running" {
    const j = try Journey.start(.{ .issues = example });
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .issues });
    const reading = try j.idOf(.@"Op.ReadHeadFiles");
    // A milestone, then Issues once more: the issues are held, and the read of the files goes on.
    j.asked.clearRetainingCapacity();
    j.send(.@"milestone.select", .{ .milestone = next_id });
    j.send(.@"area.select", .{ .area = .issues });
    try j.expectSteps(&.{});
    try expectEqual(reading, try j.idOf(.@"Op.ReadHeadFiles"));
    try j.expectRunning(&.{.@"Op.ReadHeadFiles"});
    // HEAD did not move meanwhile: the read ends, and none follows it.
    try j.readHeadFiles(&.{.{ .path = "app.js" }});
    try expectEqual(0, j.unresolved());
    try j.expectSteps(&.{});
}

test "a read of HEAD's files that HEAD moved under reads them once more where the area was shown again" {
    const j = try Journey.start(.{ .issues = example });
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .issues });
    const reading = try j.idOf(.@"Op.ReadHeadFiles");
    const before = try j.arena.allocator().dupe(u8, j.app.st().commits[0].sha);
    // HEAD moves while the files are read, and the area is shown again.
    const moved = "c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2";
    const commits = try j.arena.allocator().dupe(t.CommitInfo, j.app.st().commits);
    commits[0].sha = moved;
    j.notify(.{ .status = j.status(.{ .commits = commits }) });
    j.send(.@"area.select", .{ .area = .issues });
    try expectEqual(reading, try j.idOf(.@"Op.ReadHeadFiles"));
    // The read ends with the files of HEAD as it was: they are read once more, of HEAD as it is.
    j.asked.clearRetainingCapacity();
    try j.answer(.@"Op.ReadHeadFiles", .{ .@"Git.Files" = .{ .rev = "HEAD", .commit = before } });
    try j.expectSteps(&.{.@"Git.Files"});
    try expect(reading != try j.idOf(.@"Op.ReadHeadFiles"));
    try j.readHeadFiles(&.{});
    try expectEqualStrings(moved, j.app.files.head.get().?.commit.?);
    try expectEqual(0, j.unresolved());
}

test "every refresh reads the issues again, last, and a read that fails keeps what was read" {
    const j = try Journey.start(.{ .issues = example });
    defer j.destroy();
    // A refresh reads them again, last, in every area, the area Issues shown or not: `git issue`
    // closed the blocker.
    j.asked.clearRetainingCapacity();
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    _ = try j.step(.@"Op.RefreshStatus", .@"Git.Issues");
    try j.expectSteps(&.{ .@"Git.Status", .@"Git.Issues" });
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

test "another repository forgets the issues read, the filter and the issue selected, and reads its own" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"issue.select", .{ .issue = parent_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    j.send(.@"issues.state", .{ .state = .closed });
    j.send(.@"milestone.select", .{ .milestone = next_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = "/r/other" });
    try j.answer(.@"Op.SwitchRepository", .{ .@"Git.Status" = j.status(.{ .repository = "/r/other" }) });
    try j.answer(.@"Op.SwitchRepository", .{ .@"State.Open" = {} });
    try j.expectView(.ChangesView);
    const sidebar = (try j.modelOf(.ChangesView)).chrome.sidebar;
    try expectEqual(null, issuesRow(sidebar).badge);
    try expectEqual(0, sidebar.milestones.len);
    // The window reads the issues of the repository it opened.
    try expectEqualStrings("/r/other", (try j.request(.@"Op.ReadIssues")).subject.?.repository.?);
    const own: t.Issues = .{ .issues = example.issues[3..4] };
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = own });
    try expectEqualStrings("1", issuesRow((try j.modelOf(.ChangesView)).chrome.sidebar).badge.?);
    j.send(.@"area.select", .{ .area = .issues });
    // It forgot HEAD's files of the other, and reads its own.
    try expectEqualStrings("/r/other", (try j.request(.@"Op.ReadHeadFiles")).subject.?.repository.?);
    try j.readHeadFiles(&.{});
    try expectEqual(0, j.unresolved());
    const model = try issues(j);
    try expectEqualStrings("Issues", model.title);
    try expectEqual(.open, model.state);
    try expectEqual(null, model.issue);
    try expectRows(j, &.{blocker_id});
}

// ---- writing the issues ----

const new_id = "a6000000-0000-4000-8000-000000000006";

/// `read` with `issue` first, the newest.
fn withNew(j: *Journey, read: t.Issues, issue: t.Issue) !t.Issues {
    const all = try j.arena.allocator().alloc(t.Issue, read.issues.len + 1);
    all[0] = issue;
    @memcpy(all[1..], read.issues);
    var out = read;
    out.issues = all;
    return out;
}

/// The ids of `links`, the issues of the detail's fields or the matches of a picker.
fn linkIds(j: *Journey, links: anytype) ![]const []const u8 {
    const ids = try j.arena.allocator().alloc([]const u8, links.len);
    for (ids, links) |*id, link| id.* = link.id;
    return ids;
}

/// The ids of the matches of `picker` the field holds.
fn pickedIds(j: *Journey, picker: t.IssuePicker) ![]const []const u8 {
    var ids: std.ArrayList([]const u8) = .empty;
    for (picker.matches) |match| if (match.picked) try ids.append(j.arena.allocator(), match.id);
    return ids.items;
}

test "New Issue opens a sheet whose title is needed, and the issue it writes is read again and selected" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"issue.new.open", {});
    try j.expectStack(&.{ .IssuesView, .NewIssueDialog });
    const sheet = try j.modelOf(.NewIssueDialog);
    try expectEqualStrings("New Issue", sheet.title);
    try expectEqualStrings("Create Issue", sheet.primary);
    try expectEqual(2, sheet.labels.len);
    try expect(!sheet.labels[0].selected and !sheet.labels[1].selected);
    // The open milestones; the open issues under none that is done can be its parent, and every
    // issue can block it.
    try expectEqual(1, sheet.milestones.len);
    try expectEqualStrings("1.0", sheet.milestones[0].name);
    try expectEqualDeep(
        @as([]const []const u8, &.{ parent_id, sub_id, blocker_id }),
        try linkIds(j, sheet.parentPicker.matches),
    );
    try expectEqual(example.issues.len, sheet.blockerPicker.matches.len);

    // The title is needed: quiet while it was never typed, said once it was.
    var form = try j.form(.NewIssueDialog);
    try expect(!form.valid());
    try expectEqual(null, form.errors.title);
    j.edit(.{ .NewIssueDialog = .{ .title = "  " } });
    try expectEqualStrings("Required", (try j.form(.NewIssueDialog)).errors.title.?);
    j.edit(.{ .NewIssueDialog = .{ .title = "One\nTwo" } });
    try expectEqualStrings("Write the title on one line", (try j.form(.NewIssueDialog)).errors.title.?);
    // A new label has no comma; a milestone is an open one; a parent is no closed issue.
    j.edit(.{ .NewIssueDialog = .{
        .title = "  Rows show their labels ",
        .description = .{ .blocks = &.{
            .{ .kind = .heading, .level = 2, .runs = &.{.{ .text = "How" }} },
            .{ .kind = .paragraph, .runs = &.{
                .{ .text = "As " },
                .{ .text = "tokens", .bold = true },
                .{ .text = "." },
            } },
        } },
        .newLabels = &.{"a,b"},
        .milestone = old_id,
        .parent = closed_id,
        .blockedBy = &.{"gone"},
    } });
    form = try j.form(.NewIssueDialog);
    try expectEqualStrings("A label has no comma or line break", form.errors.newLabels.?);
    try expectEqualStrings("Not an open milestone", form.errors.milestone.?);
    try expectEqualStrings("An open issue can't be under a closed one", form.errors.parent.?);
    try expectEqualStrings("No such issue", form.errors.blockedBy.?);
    j.edit(.{ .NewIssueDialog = .{
        .labels = &.{1},
        .newLabels = &.{ "design", " ", "ui" },
        .milestone = next_id,
        .parent = parent_id,
        .blockedBy = &.{ blocker_id, blocker_id },
    } });
    try expect((try j.form(.NewIssueDialog)).valid());
    const picked = try j.modelOf(.NewIssueDialog);
    try expect(!picked.labels[0].selected and picked.labels[1].selected);
    try expect(picked.milestones[0].selected);

    // The labels by their names, each once; a blank one is none.
    j.send(.@"dialog.submit", {});
    const request = (try j.request(.@"Op.CreateIssue")).request.@"Op.CreateIssue";
    try expectEqualStrings("Rows show their labels", request.title);
    // The description is written as Markdown, in the editor's spelling.
    try expectEqualStrings("## How\n\nAs **tokens**.", request.description);
    try expectEqualDeep(@as([]const []const u8, &.{ "design", "ui" }), request.labels);
    try expectEqualStrings(next_id, request.milestone.?);
    try expectEqualStrings(parent_id, request.parent.?);
    try expectEqualDeep(@as([]const []const u8, &.{blocker_id}), request.blockedBy);
    try expectEqualStrings("Creating the issue\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.CreateIssue", .{ .@"Git.CreateIssue" = .{ .id = new_id } });
    // The issues are read again, and the issue made is selected.
    try expectEqualStrings("Reading the issues\u{2026}", (try j.busy()).?);
    try j.expectStack(&.{ .IssuesView, .NewIssueDialog });
    const made: t.Issue = .{
        .id = new_id,
        .shortId = "a600000",
        .title = "Rows show their labels",
        .state = .open,
        .labels = &.{1},
        .milestone = next_id,
        .parent = parent_id,
        .blockedBy = &.{blocker_id},
        .author = ada,
        .description = "As tokens.",
    };
    try j.answer(.@"Op.CreateIssue", .{ .@"Git.Issues" = try withNew(j, example, made) });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.IssuesView});
    const model = try issues(j);
    try expectEqualStrings(new_id, model.issue.?.id);
    try expectEqualStrings("4", issuesRow(model.chrome.sidebar).badge.?);
    try expectRows(j, &.{ parent_id, new_id, sub_id, blocker_id });

    // Cancel closes the sheet, which writes nothing.
    j.send(.@"issue.new.open", {});
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.IssuesView});
    try expectEqual(0, j.unresolved());
}

test "a parent and a blocker are found by typing some of a title or of an id, the closest first" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"issue.new.open", {});
    // Nothing typed: every issue the field can take, in the list's order, Parent's after None.
    var sheet = try j.modelOf(.NewIssueDialog);
    try expect(sheet.parentPicker.none and !sheet.blockerPicker.none);
    try expectEqual(null, sheet.parentPicker.empty);
    try expectEqual(null, sheet.parent);
    // The characters of a title in their order: one that starts with them, then one that holds them
    // where a word starts, earlier, then later, then one that holds them apart.
    j.edit(.{ .NewIssueDialog = .{ .parentSearch = " rows " } });
    sheet = try j.modelOf(.NewIssueDialog);
    try expectEqualDeep(@as([]const []const u8, &.{sub_id}), try linkIds(j, sheet.parentPicker.matches));
    try expect(!sheet.parentPicker.none);
    j.edit(.{ .NewIssueDialog = .{ .parentSearch = "IS" } });
    try expectEqualDeep(
        @as([]const []const u8, &.{ parent_id, blocker_id, sub_id }),
        try linkIds(j, (try j.modelOf(.NewIssueDialog)).parentPicker.matches),
    );
    // An id that starts with them, with a `#` or not; nothing that matches says so.
    j.edit(.{ .NewIssueDialog = .{ .blockedBySearch = "#A5" } });
    sheet = try j.modelOf(.NewIssueDialog);
    try expectEqualDeep(@as([]const []const u8, &.{closed_id}), try linkIds(j, sheet.blockerPicker.matches));
    j.edit(.{ .NewIssueDialog = .{ .parentSearch = "zzz" } });
    sheet = try j.modelOf(.NewIssueDialog);
    try expectEqual(0, sheet.parentPicker.matches.len);
    try expectEqualStrings("No issue matches", sheet.parentPicker.empty.?);
    // What the fields hold is checked, and named for the buttons that open the pickers.
    j.edit(.{ .NewIssueDialog = .{
        .parentSearch = "",
        .blockedBySearch = "",
        .parent = sub_id,
        .blockedBy = &.{ blocker_id, "gone" },
    } });
    sheet = try j.modelOf(.NewIssueDialog);
    try expectEqualDeep(@as([]const []const u8, &.{sub_id}), try pickedIds(j, sheet.parentPicker));
    try expectEqualDeep(@as([]const []const u8, &.{blocker_id}), try pickedIds(j, sheet.blockerPicker));
    try expectEqualStrings(sub_id, sheet.parent.?.id);
    try expectEqualDeep(@as([]const []const u8, &.{blocker_id}), try linkIds(j, sheet.blockedBy));
    j.send(.@"dialog.cancel", {});

    // The detail finds them the same way, of what it can take, and another issue selected
    // empties its search fields.
    j.send(.@"issue.select", .{ .issue = sub_id });
    j.edit(.{ .IssueForm = .{ .parentSearch = "lib", .blockedBySearch = "done" } });
    var detail = (try issues(j)).issue.?;
    try expectEqualDeep(@as([]const []const u8, &.{blocker_id}), try linkIds(j, detail.parentPicker.matches));
    try expectEqualDeep(@as([]const []const u8, &.{done_sub_id}), try linkIds(j, detail.blockerPicker.matches));
    // It can't be its own parent, nor that of what is under it.
    j.edit(.{ .IssueForm = .{ .parentSearch = "rows" } });
    detail = (try issues(j)).issue.?;
    try expectEqual(0, detail.parentPicker.matches.len);
    try expectEqualStrings("No issue matches", detail.parentPicker.empty.?);
    j.send(.@"issue.select", .{ .issue = parent_id });
    const form = (try j.form(.IssueForm)).fields;
    try expectEqual(null, form.parentSearch);
    try expectEqual(null, form.blockedBySearch);
}

test "a write that fails reads the issues again, and says why; with no identity, as git says it" {
    const j = try shownWith(.{ .workflowStates = &.{"backlog"} });
    defer j.destroy();
    // The detail's button of "No issues yet" opens the sheet as the toolbar's does.
    try expectEqualStrings("No issues yet", (try issues(j)).placeholder.?);
    j.send(.@"issue.new.open", {});
    j.edit(.{ .NewIssueDialog = .{ .title = "The first issue" } });
    j.send(.@"dialog.submit", {});
    const unknown = "Author identity unknown\n\n*** Please tell me who you are.";
    try j.fail(.@"Op.CreateIssue", .{ .name = .@"Git.Failed", .cause = unknown });
    // Another may have written one meanwhile: the issues are read again, and the call fails then.
    _ = try j.step(.@"Op.CreateIssue", .@"Git.Issues");
    try j.answer(.@"Op.CreateIssue", .{ .@"Git.Issues" = example });
    try j.expectStack(&.{ .IssuesView, .NewIssueDialog, .ErrorDialog });
    const shown = try j.modelOf(.ErrorDialog);
    try expectEqualStrings("Couldn't Create the Issue", shown.title);
    try expectEqualStrings(unknown, shown.message);
    try expectEqualStrings("3", issuesRow((try issues(j)).chrome.sidebar).badge.?);
    // The sheet keeps what was typed.
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{ .IssuesView, .NewIssueDialog });
    try expectEqualStrings("The first issue", (try j.form(.NewIssueDialog)).fields.title.?);

    // A read after a write that failed fails with the write's error.
    j.send(.@"dialog.submit", {});
    try j.fail(.@"Op.CreateIssue", .{ .name = .@"Git.Failed", .cause = "the referenced issue doesn't exist" });
    try j.fail(.@"Op.CreateIssue", .{ .name = .@"Git.Failed", .cause = "git issue said no" });
    try expectEqualStrings("the referenced issue doesn't exist", (try j.modelOf(.ErrorDialog)).message);
    j.send(.@"dialog.cancel", {});
    // A read after a write that ended that fails ends the call: the sheet closes, and the issues
    // read stay. The write's report comes again once the call reads, and is refused as stale.
    j.send(.@"dialog.submit", {});
    try j.answerTwice(.@"Op.CreateIssue", .{ .@"Git.CreateIssue" = .{ .id = new_id } });
    try j.fail(.@"Op.CreateIssue", .{ .name = .@"Git.Failed", .cause = "git issue said no" });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.IssuesView});
    try expectEqualStrings("3", issuesRow((try issues(j)).chrome.sidebar).badge.?);
}

test "a read while the sheet is open keeps its labels by their names" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"issue.new.open", {});
    j.edit(.{ .NewIssueDialog = .{ .title = "Labels move", .labels = &.{ 0, 1 } } });
    // `git issue` gave an issue the label `api`, before the others, and took `bug` off every one.
    var changed = example.issues[0..].*;
    changed[0].labels = &.{ 0, 1 };
    changed[1].labels = &.{};
    const moved: t.Issues = .{
        .issues = &changed,
        .milestones = example.milestones,
        .labels = &.{ "api", "ui" },
        .workflowStates = example.workflowStates,
    };
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = moved });
    const form = (try j.form(.NewIssueDialog)).fields;
    try expectEqualDeep(@as([]const u32, &.{1}), form.labels.?);
    try expectEqualDeep(@as([]const []const u8, &.{"bug"}), form.newLabels.?);
    const sheet = try j.modelOf(.NewIssueDialog);
    try expect(!sheet.labels[0].selected and sheet.labels[1].selected);
    j.send(.@"dialog.submit", {});
    try expectEqualDeep(
        @as([]const []const u8, &.{ "bug", "ui" }),
        (try j.request(.@"Op.CreateIssue")).request.@"Op.CreateIssue".labels,
    );
}

/// A session with the area Issues shown and `id` selected, which no commit names.
fn selected(id: []const u8) !*Journey {
    const j = try shownWith(example);
    errdefer j.destroy();
    j.send(.@"issue.select", .{ .issue = id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    return j;
}

/// The change the newest call of `Op.EditIssue` writes.
fn change(j: *Journey) !t.IssueChange {
    return changeOf(j, .@"Op.EditIssue");
}

/// The change the newest call of `op`, which writes one, writes.
fn changeOf(j: *Journey, comptime op: M.Operation) !t.IssueChange {
    const r = (try j.request(op)).request;
    return @field(r, @tagName(op)).change;
}

test "the title and the description are edited in place, and the title is needed" {
    const j = try selected(parent_id);
    defer j.destroy();
    try expect(!(try issues(j)).issue.?.editingTitle);
    // Begun, the field holds the title as it is.
    j.send(.@"issue.text.edit", .{ .issueText = .title });
    try expect((try issues(j)).issue.?.editingTitle);
    try expectEqualStrings("The list shows every issue", (try j.form(.IssueForm)).fields.title.?);
    j.edit(.{ .IssueForm = .{ .title = " " } });
    try expectEqualStrings("Required", (try j.form(.IssueForm)).errors.title.?);
    // A title that is not valid stays in its field, and nothing is written.
    j.send(.@"issue.text.save", .{ .issueText = .title });
    try expectEqual(0, j.unresolved());
    try expect((try issues(j)).issue.?.editingTitle);
    j.edit(.{ .IssueForm = .{ .title = "  Every issue is a row " } });
    j.send(.@"issue.text.save", .{ .issueText = .title });
    try expectEqualStrings(parent_id, (try j.request(.@"Op.EditIssue")).request.@"Op.EditIssue".issue);
    try expectEqualStrings("Every issue is a row", (try change(j)).title);
    try expectEqualStrings("Changing the issue\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    var renamed = example.issues[0..].*;
    renamed[0].title = "Every issue is a row";
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = .{
        .issues = &renamed,
        .milestones = example.milestones,
        .labels = example.labels,
        .workflowStates = example.workflowStates,
    } });
    try expectEqual(0, j.unresolved());
    // Written, the edit ends, and the detail shows what was read.
    const detail = (try issues(j)).issue.?;
    try expect(!detail.editingTitle);
    try expectEqualStrings("Every issue is a row", detail.title);
    try expectEqual(null, (try j.form(.IssueForm)).fields.title);

    // The description, which Cancel ends unwritten; another issue selected ends an edit too.
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    const read = (try j.form(.IssueForm)).fields.description.?.blocks;
    try expectEqual(1, read.len);
    try expectEqual(.paragraph, read[0].kind);
    try expectEqual(0, read[0].readFrom.?);
    try expectEqualStrings("Each row is an issue.", read[0].runs[0].text);
    j.edit(.{ .IssueForm = .{ .description = j.plain("Rows.") } });
    j.send(.@"issue.text.cancel", .{ .issueText = .description });
    try expect(!(try issues(j)).issue.?.editingDescription);
    try expectEqual(null, (try j.form(.IssueForm)).fields.description);
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    j.send(.@"issue.select", .{ .issue = sub_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    try expect(!(try issues(j)).issue.?.editingDescription);
    try expectEqual(null, (try j.form(.IssueForm)).fields.description);
    // A save of a text not edited does nothing, and says nothing.
    j.send(.@"issue.text.save", .{ .issueText = .description });
    try expectEqual(0, j.unresolved());
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    j.edit(.{ .IssueForm = .{ .description = j.plain("Under its parent.") } });
    j.send(.@"issue.text.save", .{ .issueText = .description });
    try expectEqualStrings("Under its parent.", (try change(j)).description.text);
}

test "the labels, the milestone, the parent and the blockers are changed as they are picked" {
    const j = try selected(sub_id);
    defer j.destroy();
    // What the menus offer: the open milestones; no parent under it or done; no blocker it blocks.
    const detail = (try issues(j)).issue.?;
    try expectEqual(1, detail.milestones.len);
    try expect(detail.milestones[0].selected);
    try expectEqualDeep(
        @as([]const []const u8, &.{ parent_id, blocker_id }),
        try linkIds(j, detail.parentPicker.matches),
    );
    try expectEqualDeep(
        @as([]const []const u8, &.{ parent_id, done_sub_id, blocker_id, closed_id }),
        try linkIds(j, detail.blockerPicker.matches),
    );
    try expectEqualDeep(@as([]const []const u8, &.{parent_id}), try pickedIds(j, detail.parentPicker));
    try expectEqualDeep(@as([]const []const u8, &.{blocker_id}), try pickedIds(j, detail.blockerPicker));
    // Labels given and taken away, by their names: `bug` off, `ui` and `design` on.
    j.send(.@"issue.labels", .{ .labels = &.{1}, .newLabels = &.{ "design", "" } });
    const labels = (try change(j)).labels;
    try expectEqualDeep(@as([]const []const u8, &.{ "ui", "design" }), labels.add);
    try expectEqualDeep(@as([]const []const u8, &.{"bug"}), labels.remove);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = example });
    // A milestone, none, a parent, none.
    j.send(.@"issue.milestone", .{ .milestone = null });
    try expectEqual(null, (try change(j)).milestone.id);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = example });
    j.send(.@"issue.parent", .{ .parent = blocker_id });
    try expectEqualStrings(blocker_id, (try change(j)).parent.id.?);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = example });
    // The blockers: the one it has stays, another is added.
    j.send(.@"issue.blockedBy", .{ .blockedBy = &.{ blocker_id, closed_id } });
    const blockers = (try change(j)).blockedBy;
    try expectEqualDeep(@as([]const []const u8, &.{closed_id}), blockers.add);
    try expectEqual(0, blockers.remove.len);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = example });

    // What can't be written does nothing, and says nothing: a label that is not there, a comma, a
    // milestone that is done, a parent under it, a blocker it blocks, and no change at all.
    j.send(.@"issue.labels", .{ .labels = &.{9} });
    j.send(.@"issue.labels", .{ .newLabels = &.{"a,b"} });
    j.send(.@"issue.milestone", .{ .milestone = old_id });
    j.send(.@"issue.parent", .{ .parent = sub_id });
    j.send(.@"issue.blockedBy", .{ .blockedBy = &.{blocker_id} });
    j.send(.@"issue.select", .{ .issue = blocker_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    j.send(.@"issue.blockedBy", .{ .blockedBy = &.{sub_id} });
    try expectEqual(0, j.unresolved());
}

/// The workflow state the detail of the issue selected offers by `name`.
fn workflowOption(j: *Journey, name: []const u8) !t.WorkflowOption {
    for ((try issues(j)).issue.?.workflowStates) |option| if (std.mem.eql(u8, option.name, name)) return option;
    return error.TestUnexpectedResult;
}

/// `read` with the issue `id` in the workflow state at `workflow`.
fn inState(j: *Journey, read: t.Issues, id: []const u8, workflow: u32) !t.Issues {
    const all = try j.arena.allocator().dupe(t.Issue, read.issues);
    for (all) |*issue| if (std.mem.eql(u8, issue.id, id)) {
        issue.workflow = workflow;
    };
    var out = read;
    out.issues = all;
    return out;
}

test "the issue selected in the list moves to another workflow state by Move to and by its detail's pop-up" {
    var read = example;
    read.configuredStates = 2;
    const j = try shownWith(read);
    defer j.destroy();
    j.send(.@"issue.select", .{ .issue = blocker_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    try expectEqual(.list, (try issues(j)).layout);
    // The board's columns, its own checked: each other one moves it there, last.
    const states = (try issues(j)).issue.?.workflowStates;
    try expectEqual(3, states.len);
    for (states, [_][]const u8{ "backlog", "in-progress", M.texts.done_work }) |option, name|
        try expectEqualStrings(name, option.name);
    try expect(states[0].selected and states[0].move == null);
    try expect(!states[1].selected and !states[1].done);
    try expect(states[2].done);
    try expectEqualDeep(t.IssueMoveChoice{ .issue = blocker_id, .column = 2 }, states[2].move.?);

    // Issue › Move to › in-progress: the move its item sends.
    j.send(.@"issue.move", (try workflowOption(j, "in-progress")).move.?);
    const to = (try change(j)).move;
    try expectEqualStrings("in-progress", to.to.workflow);
    try expectEqual(.last, to.place);
    // While it is written, the detail shows it where it goes.
    try expect((try workflowOption(j, "in-progress")).selected);
    try expect((try workflowOption(j, "backlog")).move != null);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    read = try inState(j, read, blocker_id, 1);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = read });
    try expectEqualStrings("in-progress", (try issues(j)).issue.?.workflow.?);
    try expectEqual(0, j.unresolved());

    // The pop-up of the state of another issue in the backlog, in its detail.
    j.send(.@"issue.select", .{ .issue = sub_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    j.send(.@"issue.move", (try workflowOption(j, "in-progress")).move.?);
    try expectEqualStrings(sub_id, (try j.request(.@"Op.EditIssue")).request.@"Op.EditIssue".issue);
    try expectEqualStrings("in-progress", (try change(j)).move.to.workflow);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = try inState(j, read, sub_id, 1) });
    try expectEqualStrings("in-progress", (try issues(j)).issue.?.workflow.?);
    try expectEqual(0, j.unresolved());

    // A parent with an open sub-issue is not done: Done offers it nothing.
    j.send(.@"issue.select", .{ .issue = parent_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    try expectEqual(null, (try workflowOption(j, M.texts.done_work)).move);
}

test "a description another edited since it was read is not written over, and the field keeps mine" {
    var edited_once = example.issues[0..].*;
    edited_once[0].descriptionEdits = 1;
    const j = try shownWith(.{
        .issues = &edited_once,
        .milestones = example.milestones,
        .labels = example.labels,
        .workflowStates = example.workflowStates,
    });
    defer j.destroy();
    j.send(.@"issue.select", .{ .issue = parent_id });
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    // Another edits it meanwhile, which a refresh reads: the edit expects it as it was begun.
    var edited_twice = edited_once;
    edited_twice[0].description = "Theirs.";
    edited_twice[0].descriptionEdits = 2;
    const theirs: t.Issues = .{
        .issues = &edited_twice,
        .milestones = example.milestones,
        .labels = example.labels,
        .workflowStates = example.workflowStates,
    };
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = theirs });
    j.edit(.{ .IssueForm = .{ .description = j.plain("Mine.") } });
    j.send(.@"issue.text.save", .{ .issueText = .description });
    try expectEqual(1, (try change(j)).description.edits);
    try j.fail(.@"Op.EditIssue", .{ .name = .@"Issue.Changed", .cause = "the issue changed since it was read" });
    // The issues are read again, and the call fails then, worded for the person.
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = theirs });
    const said = try j.modelOf(.ErrorDialog);
    try expectEqualStrings("Couldn't Change the Issue", said.title);
    try expectEqualStrings(gitdesk_texts.description_changed, said.message);
    j.send(.@"dialog.cancel", {});
    // The detail shows their text, says why, and the field keeps mine.
    const detail = (try issues(j)).issue.?;
    try expect(detail.editingDescription);
    try expectEqualStrings("Theirs.", detail.description);
    try expectEqualStrings(gitdesk_texts.description_changed, detail.descriptionChanged.?);
    try expectEqualStrings("Mine.", (try j.form(.IssueForm)).fields.description.?.blocks[0].runs[0].text);
    // Saved again, it writes mine over theirs, which the person has seen.
    j.send(.@"issue.text.save", .{ .issueText = .description });
    try expectEqual(2, (try change(j)).description.edits);
    try expectEqualStrings("Mine.", (try change(j)).description.text);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = theirs });
    const done = (try issues(j)).issue.?;
    try expect(!done.editingDescription);
    try expectEqual(null, done.descriptionChanged);

    // A change of the labels applies as it is, whatever changed meanwhile: it expects nothing.
    j.send(.@"issue.labels", .{ .labels = &.{ 0, 1 } });
    try expectEqualDeep(@as([]const []const u8, &.{"bug"}), (try change(j)).labels.add);
}

/// The issues of `example`, the parent's description `text`, edited `edits` times.
fn describedAs(issues_of: *[example.issues.len]t.Issue, text: []const u8, edits: u32) t.Issues {
    issues_of.* = example.issues[0..].*;
    issues_of[0].description = text;
    issues_of[0].descriptionEdits = edits;
    return .{
        .issues = issues_of,
        .milestones = example.milestones,
        .labels = example.labels,
        .workflowStates = example.workflowStates,
    };
}

test "a description is edited as a document: a block edited is written anew, the others as they were" {
    const as_read = "First _one_.\n\n* a\n* b\n\nLast _one_.\n";
    var issues_of: [example.issues.len]t.Issue = undefined;
    const j = try shownWith(describedAs(&issues_of, as_read, 0));
    defer j.destroy();
    j.send(.@"issue.select", .{ .issue = parent_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    // The model has the Markdown and its document.
    const detail = (try issues(j)).issue.?;
    try expectEqualStrings(as_read, detail.description);
    try expectEqual(4, detail.document.blocks.len);
    try expectEqual(.listItem, detail.document.blocks[1].kind);

    // Begun, the form holds the document read, each block naming its place.
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    const read = (try j.form(.IssueForm)).fields.description.?.blocks;
    try expectEqual(4, read.len);
    for (read, 0..) |block, i| try expectEqual(i, block.readFrom.?);
    // Cancelled, nothing is written, and the form holds nothing.
    j.edit(.{ .IssueForm = .{ .description = j.plain("Gone.") } });
    j.send(.@"issue.text.cancel", .{ .issueText = .description });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.form(.IssueForm)).fields.description);

    // The first paragraph edited: it alone is written anew, in the editor's spelling.
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    const a = j.arena.allocator();
    const blocks = try a.dupe(t.Block, (try j.form(.IssueForm)).fields.description.?.blocks);
    blocks[0].runs = &.{ .{ .text = "First " }, .{ .text = "two", .italic = true }, .{ .text = "." } };
    j.edit(.{ .IssueForm = .{ .description = .{ .blocks = blocks } } });
    j.send(.@"issue.text.save", .{ .issueText = .description });
    try expectEqualStrings("First *two*.\n\n* a\n* b\n\nLast _one_.\n", (try change(j)).description.text);
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = example });
    try expectEqual(0, j.unresolved());
}

test "a link of the description or of a comment as read opens its page, and one of no page opens nothing" {
    // The links of the description, in their order: one whose runs differ in style but not in
    // address, one of mail, a bare address, one relative and one of a program's scheme. A link of
    // no page of the web opens nothing, as GitHub Desktop opens one of its Markdown.
    const description =
        \\Read [the **guide**](https://example.com/guide) or <mailto:ada@example.com>.
        \\
        \\- See https://example.com/list and [here](docs/notes.md).
        \\
        \\```
        \\[not](https://example.com/code)
        \\```
        \\
        \\[Run](file:///Applications/Calculator.app)
    ;
    var issues_of: [example.issues.len]t.Issue = undefined;
    var read = describedAs(&issues_of, description, 0);
    issues_of[0].comments = &.{
        .{ .author = grace, .text = "No link." },
        .{ .author = ada, .text = "[One](https://example.com/one) and [two](https://example.com/two)" },
    };
    read.issues = &issues_of;
    const j = try shownWith(read);
    defer j.destroy();
    j.send(.@"issue.select", .{ .issue = parent_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    const opened = [_]struct { comment: ?u32, link: u32, web: []const u8 }{
        .{ .comment = null, .link = 0, .web = "https://example.com/guide" },
        .{ .comment = null, .link = 2, .web = "https://example.com/list" },
        .{ .comment = 1, .link = 1, .web = "https://example.com/two" },
    };
    for (opened) |link| {
        j.send(.@"issue.link.open", .{ .comment = link.comment, .link = link.link });
        try expectEqualStrings(link.web, (try j.request(.@"Op.OpenLink")).request.@"Op.OpenLink".web);
        try j.finishEmpty(.@"Op.OpenLink");
        try j.expectStack(&.{.IssuesView});
    }

    // A link of no page of the web, a place past the links, a comment with none, and a comment
    // past the thread open nothing, and say nothing.
    const calls = j.unresolved();
    j.send(.@"issue.link.open", .{ .link = 1 });
    j.send(.@"issue.link.open", .{ .link = 3 });
    j.send(.@"issue.link.open", .{ .link = 4 });
    j.send(.@"issue.link.open", .{ .link = 5 });
    j.send(.@"issue.link.open", .{ .comment = 0, .link = 0 });
    j.send(.@"issue.link.open", .{ .comment = 2, .link = 0 });
    try j.expectStack(&.{.IssuesView});
    try expectEqual(calls, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
}

test "a description begun and not edited takes the text another wrote since" {
    var once: [example.issues.len]t.Issue = undefined;
    const j = try shownWith(describedAs(&once, "Mine.", 1));
    defer j.destroy();
    j.send(.@"issue.select", .{ .issue = parent_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    j.send(.@"issue.text.edit", .{ .issueText = .description });
    // Another writes it meanwhile; a save of the document as read fails, as it expects the text
    // as it was begun.
    var twice: [example.issues.len]t.Issue = undefined;
    const theirs = describedAs(&twice, "Theirs.", 2);
    j.send(.@"issue.text.save", .{ .issueText = .description });
    try expectEqualStrings("Mine.", (try change(j)).description.text);
    try j.fail(.@"Op.EditIssue", .{ .name = .@"Issue.Changed", .cause = "the issue changed since it was read" });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = theirs });
    j.send(.@"dialog.cancel", {});
    // Nothing was typed: the field takes theirs, which a save writes as it is.
    try expectEqualStrings(gitdesk_texts.description_changed, (try issues(j)).issue.?.descriptionChanged.?);
    const now = (try j.form(.IssueForm)).fields.description.?.blocks;
    try expectEqualStrings("Theirs.", now[0].runs[0].text);
    j.send(.@"issue.text.save", .{ .issueText = .description });
    try expectEqual(2, (try change(j)).description.edits);
    try expectEqualStrings("Theirs.", (try change(j)).description.text);
}

test "a comment of known blocks is written as Markdown in the editor's spelling" {
    const j = try selected(blocker_id);
    defer j.destroy();
    j.edit(.{ .IssueForm = .{ .comment = .{ .blocks = &.{
        .{ .kind = .paragraph, .runs = &.{
            .{ .text = "Seen " },
            .{ .text = "here", .bold = true },
            .{ .text = ":" },
        } },
        .{ .kind = .listItem, .listDepth = 1, .runs = &.{.{ .text = "one" }} },
        .{ .kind = .listItem, .listDepth = 1, .runs = &.{.{ .text = "two", .code = true }} },
    } } } });
    try expect(try j.can(.@"issue.comment"));
    j.send(.@"issue.comment", {});
    try expectEqualStrings("Seen **here**:\n\n- one\n- `two`", (try changeOf(j, .@"Op.CommentOnIssue")).comment);
}

test "Comment writes the comment typed, which is needed, and the field is empty again" {
    const j = try selected(blocker_id);
    defer j.destroy();
    // An empty field says nothing, and Comment is not offered.
    try expect(!(try j.can(.@"issue.comment")));
    try expectEqual(null, (try j.form(.IssueForm)).fields.comment);
    j.edit(.{ .IssueForm = .{ .comment = j.plain("  ") } });
    try expectEqualStrings("Required", (try j.form(.IssueForm)).errors.comment.?);
    try expect(!(try j.can(.@"issue.comment")));
    // A document of no block, and of an empty paragraph, is as empty.
    j.edit(.{ .IssueForm = .{ .comment = .{} } });
    try expectEqualStrings("Required", (try j.form(.IssueForm)).errors.comment.?);
    j.edit(.{ .IssueForm = .{ .comment = .{ .blocks = &.{.{ .kind = .paragraph }} } } });
    try expectEqualStrings("Required", (try j.form(.IssueForm)).errors.comment.?);
    try expect(!(try j.can(.@"issue.comment")));
    j.edit(.{ .IssueForm = .{ .comment = j.plain(" Seen here too.\n") } });
    try expect(try j.can(.@"issue.comment"));
    j.send(.@"issue.comment", {});
    try expectEqualStrings("Seen here too.", (try changeOf(j, .@"Op.CommentOnIssue")).comment);
    try expectEqualStrings("Commenting\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.CommentOnIssue", .{ .@"Git.EditIssue" = {} });
    var commented = example.issues[0..].*;
    commented[3].comments = &.{.{ .author = ada, .text = "Seen here too." }};
    try j.answer(.@"Op.CommentOnIssue", .{ .@"Git.Issues" = .{
        .issues = &commented,
        .milestones = example.milestones,
        .labels = example.labels,
        .workflowStates = example.workflowStates,
    } });
    try expectEqual(0, j.unresolved());
    try expectEqual(1, (try issues(j)).issue.?.comments.len);
    // Written, the field is empty again, and says nothing.
    const form = try j.form(.IssueForm);
    try expectEqual(null, form.fields.comment);
    try expect(!(try j.can(.@"issue.comment")));

    // A comment that fails stays in its field; one typed for another issue goes with it.
    j.edit(.{ .IssueForm = .{ .comment = j.plain("Again.") } });
    j.send(.@"issue.comment", {});
    try j.fail(.@"Op.CommentOnIssue", .{ .name = .@"Git.Failed", .cause = "git issue said no" });
    try j.answer(.@"Op.CommentOnIssue", .{ .@"Git.Issues" = example });
    try expectEqualStrings("Couldn't Comment", (try j.modelOf(.ErrorDialog)).title);
    j.send(.@"dialog.cancel", {});
    try expectEqualStrings("Again.", (try j.form(.IssueForm)).fields.comment.?.blocks[0].runs[0].text);
    j.send(.@"issue.select", .{ .issue = parent_id });
    try expectEqual(null, (try j.form(.IssueForm)).fields.comment);
}

test "Close Issue closes an open issue with no open sub-issue, and Reopen Issue one under no closed issue" {
    const j = try selected(blocker_id);
    defer j.destroy();
    // An open issue: Close, and no Reopen.
    try expect(try j.can(.@"issue.close"));
    try expectEqualStrings("The issue is open", (try j.withheld(.@"issue.reopen")).?.why);
    j.send(.@"issue.close", {});
    try expectEqual(.closed, (try changeOf(j, .@"Op.CloseIssue")).state);
    try expectEqualStrings("Closing the issue\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.CloseIssue", .{ .@"Git.EditIssue" = {} });
    var closed = example.issues[0..].*;
    closed[3].state = .closed;
    closed[3].workflow = null;
    const after: t.Issues = .{
        .issues = &closed,
        .milestones = example.milestones,
        .labels = example.labels,
        .workflowStates = example.workflowStates,
    };
    try j.answer(.@"Op.CloseIssue", .{ .@"Git.Issues" = after });
    try expectEqual(0, j.unresolved());
    // The list and the count follow: the issue is closed, and the area shows the open ones.
    try expectEqual(.closed, (try issues(j)).issue.?.state);
    try expectEqualStrings("2", issuesRow((try issues(j)).chrome.sidebar).badge.?);
    try expectRows(j, &.{ parent_id, sub_id });
    try expectEqualStrings("The issue is closed", (try j.withheld(.@"issue.close")).?.why);
    j.send(.@"issue.reopen", {});
    try expectEqual(.open, (try changeOf(j, .@"Op.ReopenIssue")).state);
    try expectEqualStrings("Reopening the issue\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.ReopenIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.ReopenIssue", .{ .@"Git.Issues" = example });

    // A parent with an open sub-issue is not closed; a sub-issue under a closed one not reopened.
    j.send(.@"issue.select", .{ .issue = parent_id });
    try expectEqualStrings(
        "A sub-issue is open: close the sub-issues first",
        (try j.withheld(.@"issue.close")).?.why,
    );
    var under_closed = example.issues[0..].*;
    under_closed[0].state = .closed;
    under_closed[1].state = .closed;
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{
        .issues = &under_closed,
        .milestones = example.milestones,
        .labels = example.labels,
        .workflowStates = example.workflowStates,
    } });
    j.send(.@"issue.select", .{ .issue = sub_id });
    try expectEqualStrings(
        "Its parent is closed: reopen the parent first",
        (try j.withheld(.@"issue.reopen")).?.why,
    );
    try expect(try j.can(.@"issue.reopen") == false);
}

test "a report of the write of an issue that comes once the call read the issues again is refused as stale" {
    const j = try selected(blocker_id);
    defer j.destroy();
    j.send(.@"issue.close", {});
    const id = try j.idOf(.@"Op.CloseIssue");
    _ = try j.step(.@"Op.CloseIssue", .@"Git.EditIssue");
    const writing = j.stepOf(id);
    try j.answer(.@"Op.CloseIssue", .{ .@"Git.EditIssue" = {} });
    // The close reads the issues after it; a second report of the write comes late, as an
    // executor's may, and changes nothing.
    _ = try j.step(.@"Op.CloseIssue", .@"Git.Issues");
    j.resolveAt(id, writing, .{ .result = .{ .@"Git.EditIssue" = {} } });
    try j.expectRejected(.stale);
    j.resolveAt(id, writing, .{ .failure = .{ .name = .@"Git.Failed", .cause = "late" } });
    try j.expectRejected(.stale);
    try j.answer(.@"Op.CloseIssue", .{ .@"Git.Issues" = example });
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(0, j.unresolved());
}

// ---- a commit that closes issues ----

/// `read` with the issues `ids` closed.
fn closing(j: *Journey, read: t.Issues, ids: []const []const u8) !t.Issues {
    const all = try j.arena.allocator().dupe(t.Issue, read.issues);
    for (all) |*issue| for (ids) |id| if (std.mem.eql(u8, issue.id, id)) {
        issue.state = .closed;
    };
    var out = read;
    out.issues = all;
    return out;
}

/// The form's message committed, the files of `demo` taken whole: the call waits for its first
/// command after `Git.Commit`.
fn committed(j: *Journey, summary: []const u8, description: []const u8) !t.CommitRequest {
    j.edit(.{ .CommitMessageForm = .{ .summary = summary, .description = description } });
    j.send(.@"commit.submit", {});
    const request = (try j.request(.@"Op.Commit")).request.@"Op.Commit";
    try j.answer(.@"Op.Commit", .{ .@"Git.ResetIndex" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Add" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Commit" = {} });
    return request;
}

const after_commit: journey.Over = .{
    .ahead = 1,
    .changes = &.{},
    .commits = &.{.{ .sha = "c3", .summary = "Closes", .pushed = false, .tags = &.{} }},
};

test "a commit whose message says Closes, Fixes or Resolves before an issue closes it after the commit" {
    // The parent is numbered 40 on the default mirror's forge, GitHub's.
    var all = example.issues[0..].*;
    all[0].number = 40;
    all[0].forgeIds = &.{.{ .mirror = "github", .label = "gh", .number = 40 }};
    var read = example;
    read.issues = &all;
    const j = try Journey.start(.{ .issues = read });
    defer j.destroy();
    // A closing word before each, any case, a `:` or not; a mention, and a closed issue, are left.
    const request = try committed(
        j,
        "Closes #40",
        "FIXES: #a200000, see #a400000, and resolves #a500000.\nFixes gh#40 again.",
    );
    try expectEqualDeep(@as([]const []const u8, &.{ parent_id, sub_id }), request.closes);
    // Each is closed after the commit, with the commit HEAD names as its Fixed-By.
    const first = try j.step(.@"Op.Commit", .@"Git.EditIssue");
    try expectEqualStrings(parent_id, first.issue);
    try expectEqual(.closedByHead, std.meta.activeTag(first.change));
    try j.answer(.@"Op.Commit", .{ .@"Git.EditIssue" = {} });
    try expectEqualStrings(sub_id, (try j.step(.@"Op.Commit", .@"Git.EditIssue")).issue);
    try j.answer(.@"Op.Commit", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Status" = j.status(after_commit) });
    // The issues are read again, last: the count of the sidebar follows.
    try j.answer(.@"Op.Commit", .{ .@"Git.Issues" = try closing(j, read, &.{ parent_id, sub_id }) });
    try j.expectSteps(&.{
        .@"Git.ResetIndex", .@"Git.Add",    .@"Git.Commit", .@"Git.EditIssue", .@"Git.EditIssue",
        .@"Git.Status",     .@"Git.Issues",
    });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqualStrings("", (try j.form(.CommitMessageForm)).fields.summary.?);
    for (j.app.issues.get().?.issues) |issue| if (std.mem.eql(u8, issue.id, parent_id)) {
        try expectEqual(.closed, issue.state);
    };
}

test "a commit that only mentions an issue, or closes one that is closed, closes nothing" {
    const j = try Journey.start(.{ .issues = example });
    defer j.destroy();
    for ([_][]const u8{ "See #a100000", "Fixes #a500000", "Fixing #a100000", "Fixes 9" }) |summary| {
        const request = try committed(j, summary, "");
        try expectEqual(0, request.closes.len);
        try j.answer(.@"Op.Commit", .{ .@"Git.Status" = j.status(.{}) });
        try expectEqual(0, j.unresolved());
        try j.expectSteps(&.{ .@"Git.ResetIndex", .@"Git.Add", .@"Git.Commit", .@"Git.Status" });
        try expectEqual(null, (try j.shown()).@"error");
    }
}

test "a close that fails leaves the commit done, and a notice says which issue was not closed" {
    const j = try Journey.start(.{ .issues = example });
    defer j.destroy();
    _ = try committed(j, "Closes #a100000", "Fixes #a400000");
    try j.fail(.@"Op.Commit", .{ .name = .@"Git.Failed", .cause = "fatal: cannot lock ref" });
    // The next close follows, and the commit ends as one that went through.
    try expectEqualStrings(blocker_id, (try j.step(.@"Op.Commit", .@"Git.EditIssue")).issue);
    try j.answer(.@"Op.Commit", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Status" = j.status(after_commit) });
    try j.answer(.@"Op.Commit", .{ .@"Git.Issues" = try closing(j, example, &.{blocker_id}) });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqualStrings("", (try j.form(.CommitMessageForm)).fields.summary.?);
    const changes = (try j.shown()).top().view_model.ChangesView;
    try expectEqualStrings("Couldn't close the issue #a100000: fatal: cannot lock ref", changes.notice.?.text);
}

test "the line under the list says how many issues are not pushed, while there are any and a remote" {
    var unpushed = example;
    unpushed.notPushed = 3;
    const j = try shownWith(unpushed);
    defer j.destroy();
    try expectEqualStrings("3 issues not pushed", (try issues(j)).notPushed.?);
    // Without a remote, nothing is pushed anywhere, and the line says nothing.
    j.notify(.{ .status = j.status(.{ .remote = false, .remoteName = null, .published = &.{} }) });
    try expectEqual(null, (try issues(j)).notPushed);
    // With a remote again, and one issue left after a refresh read them.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    unpushed.notPushed = 1;
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = unpushed });
    try expectEqualStrings("1 issue not pushed", (try issues(j)).notPushed.?);
    // All pushed: no line.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = example });
    try expectEqual(null, (try issues(j)).notPushed);
}

test "Sync Issues syncs with the remote a fetch uses, reads the issues again, and says what it left" {
    var unpushed = example;
    unpushed.notPushed = 2;
    const j = try shownWith(unpushed);
    defer j.destroy();
    try expect(try j.can(.@"issues.sync"));
    j.send(.@"issues.sync", {});
    // Of the current branch, whose remote a fetch uses; the person synced, so git may ask.
    const asked = try j.step(.@"Op.SyncIssues", .@"Git.SyncIssues");
    try expectEqualStrings("main", asked.branch.?);
    try expect(asked.mayAsk);
    try expectEqualStrings("Syncing the issues\u{2026}", (try j.shown()).running[0].doing);
    // It talks to the remote, whose actions wait for it, and holds the window's slot as a fetch does.
    try expectEqual(.busy, j.state().repo.remoteStatus);
    try expect(!try j.can(.@"issues.sync"));
    // Where the library is, as the progress says it.
    const id = try j.idOf(.@"Op.SyncIssues");
    j.progress(id, .{ .@"Git.SyncIssues" = .{ .phase = "Pushing issues" } });
    try expectEqualStrings("Pushing issues", (try j.shown()).running[0].progress.?.@"Git.SyncIssues".phase.?);
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.SyncIssues" = .{} });
    try expectEqualStrings("Reading the issues\u{2026}", (try j.shown()).running[0].doing);
    var synced = example;
    synced.unmerged = 2;
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.Issues" = synced });
    try j.expectSteps(&.{ .@"Git.SyncIssues", .@"Git.Issues" });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
    // All pushed, and two the library couldn't merge by itself, which `git issue` resolves.
    const model = try issues(j);
    try expectEqual(null, model.notPushed);
    try expectEqualStrings(
        "2 issues could not be merged by themselves: resolve them with git issue",
        model.unmerged.?,
    );
}

test "Sync Issues is withheld without a remote, asks as a fetch does, and fails in a fetch's words" {
    const j = try shownWith(example);
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remote = false, .remoteName = null, .published = &.{} }) });
    try expectEqualStrings(
        "The repository has no remote to sync the issues with",
        (try j.withheld(.@"issues.sync")).?.why,
    );
    j.notify(.{ .status = j.status(.{}) });
    j.send(.@"issues.sync", {});
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.SyncIssues" = .{ .prompt = .{ .credentials = .{
        .host = "example.com",
        .username = "ada",
    } } } });
    try j.expectStack(&.{ .IssuesView, .SignInDialog });
    j.edit(.{ .SignInDialog = .{ .password = .{ .text = "secret" } } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("ada", (try j.step(.@"Op.SyncIssues", .@"Git.Answer")).credentials.username);
    // A password the remote refuses fails the sync, in a fetch's words, once the issues are read.
    try j.fail(.@"Op.SyncIssues", .{
        .name = .@"Remote.Failed",
        .cause = "fatal: Authentication failed for 'https://example.com/'",
    });
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.Issues" = example });
    try j.expectSteps(&.{ .@"Git.SyncIssues", .@"Git.Answer", .@"Git.Issues" });
    const failed = (try j.shown()).@"error".?;
    try expectEqual(.@"Remote.Failed", failed.name);
    try expectEqualStrings(
        "Syncing the issues with the remote origin failed. Git said: " ++
            "fatal: Authentication failed for 'https://example.com/'",
        failed.cause,
    );

    // Cancelled as git asks, git is given up, the issues are read again, and nothing is said.
    j.send(.@"dialog.submit", {});
    j.send(.@"issues.sync", {});
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.SyncIssues" = .{ .prompt = .{ .passphrase = .{
        .key = "/Users/ada/.ssh/id_ed25519",
    } } } });
    j.send(.@"dialog.cancel", {});
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.GiveUp" = {} });
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.Issues" = example });
    try j.expectSteps(&.{ .@"Git.SyncIssues", .@"Git.GiveUp", .@"Git.Issues" });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
    try j.expectStack(&.{.IssuesView});
    // Answered, the passphrase goes to git, and the sync goes on.
    j.send(.@"issues.sync", {});
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.SyncIssues" = .{ .prompt = .{ .passphrase = .{
        .key = "/Users/ada/.ssh/id_ed25519",
    } } } });
    j.edit(.{ .PassphraseDialog = .{ .passphrase = .{ .text = "pass phrase" } } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.Answer" = .{} });
    try j.answer(.@"Op.SyncIssues", .{ .@"Git.Issues" = example });
    try expectEqual(0, j.unresolved());
    j.asked.clearRetainingCapacity();

    // While a fetch in the background talks to the remote, Sync Issues waits for it, and says so.
    try j.startTask(.AutoFetch);
    try expectEqualStrings("Wait for the operation with the remote to finish", (try j.withheld(.@"issues.sync")).?.why);
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });
}

test "a fetch and a push of the branch sync the issues with their remote, and read them again" {
    var unpushed = example;
    unpushed.notPushed = 2;
    const j = try shownWith(unpushed);
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    // Of the branch the fetch was of, whose remote it fetched; asking as the fetch does.
    const synced = try j.step(.@"Op.Fetch", .@"Git.SyncIssues");
    try expectEqualStrings("main", synced.branch.?);
    try expect(synced.mayAsk);
    try expectEqualStrings("Syncing the issues\u{2026}", (try j.shown()).running[0].doing);
    try j.answer(.@"Op.Fetch", .{ .@"Git.SyncIssues" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.Fetch", .{ .@"Git.Issues" = example });
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try issues(j)).notPushed);

    // A push syncs them after it, once the tags that wait are taken.
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    try j.answer(.@"Op.Push", .{ .@"Git.Push" = .{} });
    try expectEqualStrings("main", (try j.step(.@"Op.Push", .@"Git.SyncIssues")).branch.?);
    try j.finishWith(.@"Op.Push", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Push", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });

    // A push that failed syncs nothing, and reads no issues.
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    try j.failWith(.@"Op.Push", .{ .name = .@"Remote.Failed", .cause = "fatal: no" }, j.status(.{ .ahead = 1 }));
    try j.expectSteps(&.{ .@"Git.Push", .@"Git.Status" });
    try expectEqual(0, j.unresolved());
}

test "the background's fetch syncs the issues asking nothing, and a sync that fails says so once" {
    var unpushed = example;
    unpushed.notPushed = 2;
    const j = try shownWith(unpushed);
    defer j.destroy();
    try j.startTask(.AutoFetch);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try expect(!(try j.step(.@"Op.Fetch", .@"Git.SyncIssues")).mayAsk);
    try j.answer(.@"Op.Fetch", .{ .@"Git.SyncIssues" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.Fetch", .{ .@"Git.Issues" = example });
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });
    try expectEqual(null, (try issues(j)).notPushed);

    // Its sync fails as a background fetch fails: the notice says so, and no dialog.
    try j.startTask(.AutoFetch);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.fail(.@"Op.Fetch", .{ .name = .@"Remote.Failed", .cause = "remote: Permission denied." });
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expectEqual(null, (try j.shown()).@"error");
    const said = "The issues were not synced: Syncing the issues with the remote origin failed. " ++
        "Git said: remote: Permission denied.";
    try expectEqualStrings(said, (try issues(j)).notice.?.text);
    // The next that fails the same way says nothing new, as the background's fetch does; the
    // notice it said stays.
    try j.startTask(.AutoFetch);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.fail(.@"Op.Fetch", .{ .name = .@"Remote.Failed", .cause = "remote: Permission denied." });
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expectEqualStrings(said, (try issues(j)).notice.?.text);

    // One that syncs ends it.
    try j.startTask(.AutoFetch);
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expectEqual(null, (try issues(j)).notice);

    // A question of its sync's git is given up: the fetch is done, and the notice says what git
    // asked.
    try j.startTask(.AutoFetch);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.SyncIssues" = .{ .prompt = .{ .credentials = .{ .host = "example.com" } } } });
    try j.expectStack(&.{.IssuesView});
    _ = try j.step(.@"Op.Fetch", .@"Git.GiveUp");
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try j.expectRunning(&.{});
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqualStrings(
        "The issues were not synced: Syncing the issues with the remote origin failed. Git said: it asked " ++
            "for a username and a password for example.com, and nothing answered.",
        (try issues(j)).notice.?.text,
    );
}

test "a pull syncs the issues after it, and a sync that fails leaves the pull done with a notice" {
    const j = try shownWith(example);
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    try j.answer(.@"Op.Pull", .{ .@"Git.Pull" = .{} });
    const synced = try j.step(.@"Op.Pull", .@"Git.SyncIssues");
    try expectEqualStrings("main", synced.branch.?);
    try expect(synced.mayAsk);
    try j.fail(.@"Op.Pull", .{ .name = .@"Remote.Failed", .cause = "remote: Permission denied." });
    try j.finishWith(.@"Op.Pull", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Pull", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
    try expect(std.mem.startsWith(u8, (try issues(j)).notice.?.text, "The issues were not synced: "));
}

test "a fetch whose sync of the issues fails is done, and a notice says the issues were not synced" {
    var unpushed = example;
    unpushed.notPushed = 2;
    const j = try shownWith(unpushed);
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.fail(.@"Op.Fetch", .{ .name = .@"Remote.Failed", .cause = "remote: Permission denied." });
    // The fetch is done: its status and the issues are read, and no dialog says anything.
    try j.answer(.@"Op.Fetch", .{ .@"Git.Status" = j.status(.{ .behind = 1 }) });
    try j.answer(.@"Op.Fetch", .{ .@"Git.Issues" = unpushed });
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(.behind, j.state().repo.remoteStatus);
    const model = try issues(j);
    try expectEqualStrings(
        "The issues were not synced: Syncing the issues with the remote origin failed. " ++
            "Git said: remote: Permission denied.",
        model.notice.?.text,
    );
    // What is not pushed stays said.
    try expectEqualStrings("2 issues not pushed", model.notPushed.?);

    // The answer to a question of the sync that fails leaves the fetch done the same way; one that
    // syncs ends the notice.
    j.send(.@"remote.fetch", {});
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.SyncIssues" = .{ .prompt = .{ .other = .{ .text = "Code: " } } } });
    j.edit(.{ .GitQuestionDialog = .{ .answer = .{ .text = "1234" } } });
    j.send(.@"dialog.submit", {});
    try j.fail(.@"Op.Fetch", .{ .name = .@"Remote.Failed", .cause = "fatal: wrong code" });
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expectEqual(null, (try j.shown()).@"error");
    try expect(std.mem.endsWith(u8, (try issues(j)).notice.?.text, "Git said: fatal: wrong code"));
    j.send(.@"remote.fetch", {});
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expectEqual(null, (try issues(j)).notice);
}

test "the repository picked again opens its window anew, with no notice of a sync that failed" {
    const j = try shownWith(example);
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.fail(.@"Op.Fetch", .{ .name = .@"Issue.Changed", .cause = "the issues changed meanwhile" });
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expect(std.mem.startsWith(u8, (try issues(j)).notice.?.text, "The issues were not synced: "));
    // The window reopens on the repository it shows: its model is new, and says nothing of before.
    try j.switchTo(journey.demo, j.status(.{}));
    j.send(.@"area.select", .{ .area = .issues });
    try expectEqual(null, (try issues(j)).notice);
}

test "a sync that goes through ends the notice that the issues were not synced, whatever call made it" {
    const j = try shownWith(example);
    defer j.destroy();
    const denied: Rt.OpError = .{ .name = .@"Remote.Failed", .cause = "remote: Permission denied." };
    const not_synced = "The issues were not synced: ";
    j.send(.@"remote.fetch", {});
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.fail(.@"Op.Fetch", denied);
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expect(std.mem.startsWith(u8, (try issues(j)).notice.?.text, not_synced));
    // A push whose sync goes through ends it, though the fetch made it.
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    try j.answer(.@"Op.Push", .{ .@"Git.Push" = .{} });
    try j.finishWith(.@"Op.Push", j.status(.{}));
    try expectEqual(null, (try issues(j)).notice);

    // The background's sync fails, and then its fetch: the notice says the fetch failed.
    try j.startTask(.AutoFetch);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.fail(.@"Op.Fetch", denied);
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expect(std.mem.startsWith(u8, (try issues(j)).notice.?.text, not_synced));
    try j.startTask(.AutoFetch);
    try j.failWith(.@"Op.Fetch", denied, j.status(.{}));
    try expect(!std.mem.startsWith(u8, (try issues(j)).notice.?.text, not_synced));
    // A fetch that goes through ends that notice, though its sync fails as the last did, which says
    // nothing new.
    try j.startTask(.AutoFetch);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.fail(.@"Op.Fetch", denied);
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expectEqual(null, (try issues(j)).notice);
}
