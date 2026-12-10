//! Journeys: the board of the area Issues, its second layout beside the list
//! (docs/adr/0286-issues-are-an-area-of-the-window.md). A column per workflow state, in their
//! order, then done work, each with its cards in the person's order, as git-native-issuez's board
//! lays them out; a card moved shows at its place while its write runs, and where it was once the
//! write failed; a move where the card can't land, or would land where it is, writes nothing.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectEqualDeep = std.testing.expectEqualDeep;
const gitdesk_texts = journey.M.texts;

const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794839400, .offset = 60 };

const parent_id = "b1000000-0000-4000-8000-000000000001";
const sub_id = "b2000000-0000-4000-8000-000000000002";
const done_sub_id = "b3000000-0000-4000-8000-000000000003";
const blocker_id = "b4000000-0000-4000-8000-000000000004";
const closed_id = "b5000000-0000-4000-8000-000000000005";
const review_id = "b6000000-0000-4000-8000-000000000006";
const under_closed_id = "b7000000-0000-4000-8000-000000000007";

/// The issues of the board, each made by Ada at the same time: an open parent in progress with
/// two sub-issues, one in the backlog that an open issue blocks, one done; that blocker, in the
/// backlog too, assigned to Ada and to Grace; a done issue, and a done one under it; and one in a
/// workflow state only it names. The parent, the sub-issue and the blocker have keys of the
/// person's order, the blocker's first.
const example: t.Issues = .{
    .issues = &.{
        .{
            .id = parent_id,
            .shortId = "b100000",
            .title = "The board shows the issues",
            .state = .open,
            .labels = &.{1},
            .workflow = 1,
            .rank = "m",
            .author = ada,
        },
        .{
            .id = sub_id,
            .shortId = "b200000",
            .title = "Cards are dragged",
            .state = .open,
            .parent = parent_id,
            .blockedBy = &.{blocker_id},
            .workflow = 0,
            .rank = "t",
            .author = ada,
        },
        .{
            .id = done_sub_id,
            .shortId = "b300000",
            .title = "Columns are named",
            .state = .closed,
            .parent = parent_id,
            .author = ada,
        },
        .{
            .id = blocker_id,
            .shortId = "b400000",
            .title = "The rank is read",
            .state = .open,
            .labels = &.{0},
            .workflow = 0,
            .rank = "c",
            .assignees = &.{ "ada@example.com", "grace@example.com" },
            .author = ada,
        },
        .{ .id = closed_id, .shortId = "b500000", .title = "A list", .state = .closed, .author = ada },
        .{
            .id = review_id,
            .shortId = "b600000",
            .title = "Reviewed by hand",
            .state = .open,
            .workflow = 2,
            .author = ada,
        },
        .{
            .id = under_closed_id,
            .shortId = "b700000",
            .title = "Under a done issue",
            .state = .closed,
            .parent = closed_id,
            .author = ada,
        },
    },
    .labels = &.{ "bug", "ui" },
    .workflowStates = &.{ "backlog", "in-progress", "review" },
    .configuredStates = 2,
    .logins = &.{.{ .email = "ada@example.com", .login = "ada-l" }},
};

/// The model of the area Issues shown.
fn issues(j: *Journey) !t.IssuesModel {
    return j.modelOf(.IssuesView);
}

/// The ids of the cards of each column of the board shown.
fn cardIds(j: *Journey) ![]const []const []const u8 {
    const a = j.arena.allocator();
    const columns = (try issues(j)).columns;
    const out = try a.alloc([]const []const u8, columns.len);
    for (out, columns) |*ids, column| {
        const each = try a.alloc([]const u8, column.cards.len);
        for (each, column.cards) |*id, card| id.* = card.id;
        ids.* = each;
    }
    return out;
}

fn expectCards(j: *Journey, ids: []const []const []const u8) !void {
    try expectEqualDeep(ids, try cardIds(j));
}

/// A session whose window opened `demo`, which keeps `read`, with the area Issues shown as a
/// board.
fn boardOf(read: t.Issues) !*Journey {
    const j = try Journey.start(.{ .issues = read });
    errdefer j.destroy();
    j.send(.@"area.select", .{ .area = .issues });
    try j.readHeadFiles(&.{});
    j.send(.@"issues.layout", .{ .issuesLayout = .board });
    return j;
}

/// The move the newest call of `Op.EditIssue` writes.
fn move(j: *Journey) !t.IssueMove {
    const r = (try j.request(.@"Op.EditIssue")).request;
    return r.@"Op.EditIssue".change.move;
}

/// `example` with the issue `id` in `state`, in the workflow state at `workflow`, with the key `rank`.
fn moved(j: *Journey, id: []const u8, state: t.IssueState, workflow: ?u32, rank: ?[]const u8) !t.Issues {
    const all = try j.arena.allocator().dupe(t.Issue, example.issues);
    for (all) |*issue| if (std.mem.eql(u8, issue.id, id)) {
        issue.state = state;
        issue.workflow = workflow;
        issue.rank = rank;
    };
    var read = example;
    read.issues = all;
    return read;
}

test "the board has a column per workflow state, then done work, each with its cards in the person's order" {
    const j = try boardOf(example);
    defer j.destroy();
    const model = try issues(j);
    try expectEqual(.board, model.layout);
    try expectEqual(4, model.columns.len);
    for (model.columns, [_][]const u8{ "backlog", "in-progress", "review", gitdesk_texts.done_work }) |c, name|
        try expectEqualStrings(name, c.name);
    // Those with a key by their keys; the open ones alone, as the filter shows them.
    try expectCards(j, &.{ &.{ blocker_id, sub_id }, &.{parent_id}, &.{review_id}, &.{} });
    const backlog = model.columns[0];
    try expectEqual(2, backlog.count);
    try expectEqual(null, backlog.empty);
    try expect(backlog.takesCards);
    // A state only an issue names takes no card of another column.
    try expect(!model.columns[2].takesCards);
    const done = model.columns[3];
    try expect(done.done and done.takesCards);
    try expectEqual(0, done.count);
    try expectEqualStrings(gitdesk_texts.done_work_hidden, done.empty.?);
    // A card has what a row has, and who it is assigned to, by the login the issues know.
    const blocker = backlog.cards[0];
    try expectEqualDeep(@as([]const []const u8, &.{ "@ada-l", "@grace" }), blocker.assignees);
    try expectEqualDeep(@as([]const u32, &.{0}), blocker.labels);
    try expect(backlog.cards[1].blocked);
    const parent = model.columns[1].cards[0];
    try expectEqualStrings("1/2", parent.progress.?);
    // Done work takes not the parent, whose sub-issue is open.
    try expect(parent.staysOpen and !parent.staysDone);
    // The list's rows are there all the same.
    try expectEqual(4, model.rows.?.len);

    // The closed ones: done work, the oldest made first and then by id, and the states say so.
    j.send(.@"issues.state", .{ .state = .closed });
    try expectCards(j, &.{ &.{}, &.{}, &.{}, &.{ done_sub_id, closed_id, under_closed_id } });
    const closed = try issues(j);
    try expectEqualStrings(gitdesk_texts.open_work_hidden, closed.columns[0].empty.?);
    try expectEqual(null, closed.columns[3].empty);
    // No state's column takes the one under a done issue.
    try expect(closed.columns[3].cards[2].staysDone);
    try expect(!closed.columns[3].cards[0].staysDone);

    // The label and the search filter the cards as they filter the rows; a column they leave empty
    // says so.
    j.send(.@"issues.state", .{ .state = .open });
    j.send(.@"issues.label", .{ .label = 0 });
    try expectCards(j, &.{ &.{blocker_id}, &.{}, &.{}, &.{} });
    try expectEqualStrings(gitdesk_texts.no_cards, (try issues(j)).columns[1].empty.?);
    j.send(.@"issues.label", .{ .label = null });
    j.send(.@"issues.search", .{ .search = "drag" });
    try expectCards(j, &.{ &.{sub_id}, &.{}, &.{}, &.{} });
    j.send(.@"issues.search", .{ .search = "" });

    // A card selected is the issue selected, which the detail shows.
    j.send(.@"issue.select", .{ .issue = sub_id });
    try j.answer(.@"Op.ReadIssueCommits", .{ .@"Git.IssueCommits" = .{} });
    try expect((try issues(j)).columns[0].cards[1].selected);
    try expectEqualStrings(sub_id, (try issues(j)).issue.?.id);
}

test "the layout is the window's: it stays as another area is shown, and the list has no columns" {
    const j = try boardOf(example);
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"area.select", .{ .area = .issues });
    try expectEqual(.board, (try issues(j)).layout);
    try expectEqual(4, (try issues(j)).columns.len);
    j.send(.@"issues.layout", .{ .issuesLayout = .list });
    const list = try issues(j);
    try expectEqual(.list, list.layout);
    try expectEqual(0, list.columns.len);
    try expectEqual(0, j.unresolved());
}

test "a card moved within its column shows at its place at once, and the write puts it there" {
    const j = try boardOf(example);
    defer j.destroy();
    // The sub-issue before the blocker: written before it, in the backlog.
    j.send(.@"issue.move", .{ .issue = sub_id, .column = 0, .before = blocker_id });
    const before = try move(j);
    try expectEqualStrings("backlog", before.to.workflow);
    try expectEqualStrings(blocker_id, before.place.before);
    try expectCards(j, &.{ &.{ sub_id, blocker_id }, &.{parent_id}, &.{review_id}, &.{} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try expectCards(j, &.{ &.{ sub_id, blocker_id }, &.{parent_id}, &.{review_id}, &.{} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = try moved(j, sub_id, .open, 0, "a") });
    try expectCards(j, &.{ &.{ sub_id, blocker_id }, &.{parent_id}, &.{review_id}, &.{} });
    try expectEqual(0, j.unresolved());
    // Last of its column: after every other card.
    j.send(.@"issue.move", .{ .issue = sub_id, .column = 0 });
    try expectEqual(.last, (try move(j)).place);
    try expectCards(j, &.{ &.{ blocker_id, sub_id }, &.{parent_id}, &.{review_id}, &.{} });
}

test "a card moved to another column goes back where it was once the write failed" {
    const j = try boardOf(example);
    defer j.destroy();
    j.send(.@"issue.move", .{ .issue = blocker_id, .column = 1 });
    const to = try move(j);
    try expectEqualStrings("in-progress", to.to.workflow);
    try expectEqual(.last, to.place);
    try expectCards(j, &.{ &.{sub_id}, &.{ parent_id, blocker_id }, &.{review_id}, &.{} });
    try j.fail(.@"Op.EditIssue", .{ .name = .@"Git.Failed", .cause = "cannot lock ref" });
    // The issues are read again, as they are: the card is where it was, and the write says why.
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = example });
    try expectCards(j, &.{ &.{ blocker_id, sub_id }, &.{parent_id}, &.{review_id}, &.{} });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{ .IssuesView, .ErrorDialog });
    try expectEqualStrings("cannot lock ref", (try j.modelOf(.ErrorDialog)).message);
}

test "a card moved to done work is closed, and one moved out of it open again" {
    const j = try boardOf(example);
    defer j.destroy();
    // Done work is hidden while the filter shows the open issues: the card leaves the board.
    j.send(.@"issue.move", .{ .issue = sub_id, .column = 3 });
    try expectEqual(.done, (try move(j)).to);
    try expectCards(j, &.{ &.{blocker_id}, &.{parent_id}, &.{review_id}, &.{} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = try moved(j, sub_id, .closed, null, "z") });
    // Among the closed ones, before the oldest done one.
    j.send(.@"issues.state", .{ .state = .closed });
    try expectCards(j, &.{ &.{}, &.{}, &.{}, &.{ sub_id, done_sub_id, closed_id, under_closed_id } });
    j.send(.@"issue.move", .{ .issue = done_sub_id, .column = 3, .before = sub_id });
    try expectCards(j, &.{ &.{}, &.{}, &.{}, &.{ done_sub_id, sub_id, closed_id, under_closed_id } });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = try moved(j, sub_id, .closed, null, "z") });

    // Out of done work, to the backlog's end: open again, and gone from the closed ones.
    j.send(.@"issue.move", .{ .issue = closed_id, .column = 0 });
    const out = try move(j);
    try expectEqualStrings("backlog", out.to.workflow);
    try expectEqual(.last, out.place);
    try expectCards(j, &.{ &.{}, &.{}, &.{}, &.{ sub_id, done_sub_id, under_closed_id } });
    try j.answer(.@"Op.EditIssue", .{ .@"Git.EditIssue" = {} });
    // Read as the example, with that issue in the backlog, last.
    try j.answer(.@"Op.EditIssue", .{ .@"Git.Issues" = try moved(j, closed_id, .open, 0, "x") });
    j.send(.@"issues.state", .{ .state = .open });
    try expectCards(j, &.{ &.{ blocker_id, sub_id, closed_id }, &.{parent_id}, &.{review_id}, &.{} });
}

test "a move where the card can't land, or would land where it is, writes nothing and says nothing" {
    const j = try boardOf(example);
    defer j.destroy();
    // Done work takes no issue with an open sub-issue, and no state's column one under a done
    // issue; a state only an issue names takes no card of another column.
    j.send(.@"issue.move", .{ .issue = parent_id, .column = 3 });
    j.send(.@"issue.move", .{ .issue = under_closed_id, .column = 0 });
    j.send(.@"issue.move", .{ .issue = blocker_id, .column = 2 });
    // No such column, issue, or card of the column; before itself.
    j.send(.@"issue.move", .{ .issue = blocker_id, .column = 4 });
    j.send(.@"issue.move", .{ .issue = "no-such-id", .column = 0 });
    j.send(.@"issue.move", .{ .issue = blocker_id, .column = 1, .before = sub_id });
    j.send(.@"issue.move", .{ .issue = blocker_id, .column = 0, .before = blocker_id });
    // Where it is: last of its column, or right before the card after it.
    j.send(.@"issue.move", .{ .issue = sub_id, .column = 0 });
    j.send(.@"issue.move", .{ .issue = blocker_id, .column = 0, .before = sub_id });
    j.send(.@"issue.move", .{ .issue = review_id, .column = 2 });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try issues(j)).notice);
    try expectCards(j, &.{ &.{ blocker_id, sub_id }, &.{parent_id}, &.{review_id}, &.{} });
}
