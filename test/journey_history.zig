//! Journeys: the history. Its commits load in pages, which are kept while
//! the first page is unchanged; a branch can be compared; and commits are
//! selected, dragged and reordered. The reflog lists where HEAD was.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectEqualDeep = std.testing.expectEqualDeep;

const no_changes: []const t.Change = &.{};

/// The commits `newest` down to `oldest`, each with the sha "c<number>".
fn commits(j: *Journey, newest: u32, oldest: u32) []const t.CommitInfo {
    const a = j.arena.allocator();
    const out = a.alloc(t.CommitInfo, newest - oldest + 1) catch @panic("out of memory");
    for (out, 0..) |*commit, i| commit.* = .{
        .sha = a.print("c{d}", .{newest - i}) catch @panic("out of memory"),
        .summary = "A commit",
        .pushed = true,
        .tags = &.{},
    };
    return out;
}

/// The commits with the shas `shas`, as a comparison reads them.
fn listOf(j: *Journey, shas: []const []const u8) []const t.CommitInfo {
    const a = j.arena.allocator();
    const out = a.alloc(t.CommitInfo, shas.len) catch @panic("out of memory");
    for (out, shas) |*commit, sha| commit.* = .{
        .sha = sha,
        .summary = a.print("Commit {s}", .{sha}) catch @panic("out of memory"),
        .pushed = false,
        .tags = &.{},
        .author = .{ .name = "Grace Hopper", .email = "grace@example.com", .time = 1794839400, .offset = -300 },
    };
    return out;
}

/// A session in the history of a repository with 70 commits, the first page loaded.
fn inLongHistory() !*Journey {
    const j = try Journey.start(.{});
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 70, 21), .totalCommits = 70 }) });
    j.send(.@"area.select", .{ .area = .history });
    return j;
}

/// The status of the long history, unchanged.
fn longStatus(j: *Journey) t.Status {
    return j.status(.{ .commits = commits(j, 70, 21), .totalCommits = 70 });
}

fn loadSecondPage(j: *Journey) !void {
    j.send(.@"history.loadMore", {});
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = page }, longStatus(j));
}

test "a commit no remote holds is marked as not pushed, and none is without a remote" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const a = j.arena.allocator();
    const mixed = std.mem.concat(a, t.CommitInfo, &.{ listOf(j, &.{"n1"}), commits(j, 1, 1) }) catch
        @panic("out of memory");
    j.notify(.{ .status = j.status(.{ .commits = mixed, .totalCommits = 2 }) });
    j.send(.@"area.select", .{ .area = .history });
    var items = (try j.shown()).top().view_model.HistoryView.commits.?.items;
    try expect(items[0].unpushed and !items[1].unpushed);
    // Without a remote, there is nowhere to push it
    // (docs/adr/index.md#0147).
    j.notify(.{ .status = j.status(.{
        .commits = mixed,
        .totalCommits = 2,
        .remote = false,
        .remoteName = null,
        .published = &.{},
    }) });
    items = (try j.shown()).top().view_model.HistoryView.commits.?.items;
    try expect(!items[0].unpushed and !items[1].unpushed);
    try expect(!items[0].pushed);
}

test "the history loads in pages, and a range reads what is loaded" {
    const j = try inLongHistory();
    defer j.destroy();
    var list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqual(70, j.app.pagedTotal());
    try expectEqual(50, list.loaded);
    try expectEqual(50, list.items.len);
    try expect(j.state().history.hasMore);

    j.send(.@"history.loadMore", {});
    const request = (try j.request(.@"Op.LoadHistory")).request.@"Op.LoadHistory";
    // The page continues the history of the newest commit loaded, by its sha.
    try expectEqualStrings("c70", request.from);
    try expectEqual(50, request.offset);
    try expectEqual(50, request.limit);
    try j.expectStack(&.{.HistoryView}); // the user goes on meanwhile
    const log = try j.step(.@"Op.LoadHistory", .@"Git.Log");
    try expectEqualStrings("c70", log.from);
    try expectEqual(50, log.offset);
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = page }, longStatus(j));
    try j.expectSteps(&.{ .@"Git.Log", .@"Git.Status" });

    list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqual(70, list.loaded);
    try expectEqual(50, list.items.len); // the view model carries the first range only
    try expect(!j.state().history.hasMore);
    try expect(!try j.can(.@"history.loadMore"));

    const a = j.arena.allocator();
    const range = j.slice(a, .commits, 45, 10, null).?;
    try expectEqual(10, range.len);
    try expectEqualStrings("c25", range[0].commits.sha);
    try expectEqualStrings("c16", range[9].commits.sha);
    try expectEqual(5, j.slice(a, .commits, 65, 10, null).?.len);
    try expectEqual(0, j.slice(a, .commits, 700, 10, null).?.len);
    try expectEqual(null, j.slice(a, .commits, 0, 10, (try j.shown()).revision + 1)); // stale
    // Under the menu of a commit the history is drawn from its entry, its rows too.
    j.send(.@"commit.contextMenu", .{ .sha = "c25" });
    try j.expectStack(&.{ .HistoryView, .CommitContextMenu });
    const under = j.slice(a, .commits, 45, 10, (try j.shown()).revision).?;
    try expectEqualStrings("c25", under[0].commits.sha);
    j.send(.dismiss, {});
    j.send(.@"area.select", .{ .area = .changes });
    try expectEqual(null, j.slice(a, .commits, 0, 10, null)); // the view has no such list
}

test "the pages loaded are kept while the first page is unchanged" {
    const j = try inLongHistory();
    defer j.destroy();
    try loadSecondPage(j);

    // The same commits, one of them tagged since.
    const page = j.arena.allocator().dupe(t.CommitInfo, commits(j, 70, 21)) catch @panic("out of memory");
    page[0].tags = &.{"v1"};
    j.notify(.{ .status = j.status(.{ .commits = page, .totalCommits = 70, .unpushedTags = 1 }) });
    var list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqual(70, list.loaded);
    try expectEqualStrings("v1", list.items[0].tags[0]);

    // A new commit shifts every page, so loading starts over.
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 1 }) });
    list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqual(71, j.app.pagedTotal());
    try expectEqual(50, list.loaded);
    try expect(try j.can(.@"history.loadMore"));
}

test "a status reads every commit loaded again, whose tags and marks of a remote follow it" {
    const j = try inLongHistory();
    defer j.destroy();
    // With the first page loaded, a read of the status reads the first page.
    j.send(.@"app.activated", {});
    try expectEqual(t.page_size, (try j.step(.@"Op.RefreshStatus", .@"Git.Status")).commits);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = longStatus(j) });
    try loadSecondPage(j);

    // Every commit loaded, as GitHub Desktop reads its tags and the commits not pushed again at
    // each refresh (docs/decisions.md).
    j.send(.@"app.activated", {});
    try expectEqual(70, (try j.step(.@"Op.RefreshStatus", .@"Git.Status")).commits);
    // Since the page was read, c10 was tagged outside, and a fetch saw that no remote holds c5 and
    // the commits after it any more.
    const a = j.arena.allocator();
    const read = a.dupe(t.CommitInfo, commits(j, 70, 1)) catch @panic("out of memory");
    read[60].tags = &.{"v2"};
    for (read[65..]) |*commit| commit.pushed = false;
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .commits = read, .totalCommits = 70 }) });
    // The status held has the first page, and the history every commit loaded as it was read.
    try expectEqual(t.page_size, j.app.st().commits.len);
    const rows = j.slice(a, .commits, 0, 70, null).?;
    try expectEqual(70, rows.len);
    try expectEqualStrings("c10", rows[60].commits.sha);
    try expectEqualDeep(@as([]const []const u8, &.{"v2"}), rows[60].commits.tags);
    try expect(rows[64].commits.pushed and !rows[64].commits.unpushed);
    try expect(!rows[65].commits.pushed and rows[65].commits.unpushed);
    j.send(.@"commit.select", .{ .shas = &.{"c10"} });
    try expectEqualDeep(@as([]const []const u8, &.{"v2"}), (try j.modelOf(.HistoryView)).commit.?.tags);

    // A status of the first page alone, as one from outside may be, keeps the rest as read last.
    j.notify(.{ .status = longStatus(j) });
    try expectEqualDeep(@as([]const []const u8, &.{"v2"}), j.slice(a, .commits, 60, 1, null).?[0].commits.tags);
}

/// The `rowsKey` of the history's commits in the event.
fn commitsKey(j: *Journey) !u64 {
    return (try j.modelOf(.HistoryView)).commits.?.rowsKey;
}

test "the rowsKey of the history's commits stays while its rows do, and changes with what a row says" {
    const j = try inLongHistory();
    defer j.destroy();
    var key = try commitsKey(j);
    // The same status read again and a menu over the history change no row.
    j.notify(.{ .status = longStatus(j) });
    try expectEqual(key, try commitsKey(j));
    j.send(.@"commit.contextMenu", .{ .sha = "c60" });
    try expectEqual(key, try commitsKey(j));
    j.send(.dismiss, {});
    // Each of these changes what a row says: a page loaded, a commit selected, a tag that waits
    // for the push, a summary, the model's time a minute later, by which an author's is worded,
    // and no remote.
    const changes = [_]*const fn (*Journey) anyerror!void{
        struct {
            fn f(jj: *Journey) !void {
                try loadSecondPage(jj);
            }
        }.f,
        struct {
            fn f(jj: *Journey) !void {
                jj.send(.@"commit.select", .{ .shas = &.{"c69"} });
            }
        }.f,
        struct {
            fn f(jj: *Journey) !void {
                const page = jj.arena.allocator().dupe(t.CommitInfo, commits(jj, 70, 21)) catch @panic("out of memory");
                page[0].tags = &.{"v1"};
                jj.notify(.{ .status = jj.status(.{ .commits = page, .totalCommits = 70, .unpushedTags = 1 }) });
            }
        }.f,
        struct {
            fn f(jj: *Journey) !void {
                const page = jj.arena.allocator().dupe(t.CommitInfo, commits(jj, 70, 21)) catch @panic("out of memory");
                page[3].summary = "Another summary";
                jj.notify(.{ .status = jj.status(.{ .commits = page, .totalCommits = 70 }) });
            }
        }.f,
        struct {
            fn f(jj: *Journey) !void {
                try jj.post(.{ .minute = .{ .milliseconds = journey.started + std.time.ms_per_min } });
            }
        }.f,
        struct {
            fn f(jj: *Journey) !void {
                jj.notify(.{ .status = jj.status(.{
                    .commits = commits(jj, 70, 21),
                    .totalCommits = 70,
                    .remote = false,
                    .remoteName = null,
                    .published = &.{},
                }) });
            }
        }.f,
    };
    for (changes) |change| {
        try change(j);
        const next = try commitsKey(j);
        try expect(next != key);
        key = next;
    }
}

test "a page that was asked for before the history started over is not added" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.loadMore", {});
    const started_over = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 1 });
    j.notify(.{ .status = started_over });
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = page }, started_over);
    const list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqual(50, list.loaded);
    try expectEqual(71, j.app.pagedTotal());
    try expectEqualStrings("c71", list.items[0].sha);
}

test "a page followed by a status of a history that started over is not kept" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.loadMore", {});
    // A commit was made since the call: the page and the status after it say so.
    const page: t.HistoryResult = .{ .commits = commits(j, 21, 2), .total = 71 };
    const started_over = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 1 });
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = page }, started_over);
    const list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqual(50, list.loaded); // the first page of the new history, without a gap after it
    try expectEqual(71, j.app.pagedTotal());
    try expectEqualStrings("c71", list.items[0].sha);
    try expect(try j.can(.@"history.loadMore"));

    // The next page continues the new history.
    j.send(.@"history.loadMore", {});
    try expectEqual(50, (try j.request(.@"Op.LoadHistory")).request.@"Op.LoadHistory".offset);
    const next: t.HistoryResult = .{ .commits = commits(j, 21, 1), .total = 71 };
    const same = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 1 });
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = next }, same);
    try expectEqual(71, (try j.shown()).top().view_model.HistoryView.commits.?.loaded);
}

test "a page asked for during a push loads while the push runs" {
    const j = try inLongHistory();
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 70, 21), .totalCommits = 70, .ahead = 1 }) });
    j.send(.@"remote.push", {});
    j.send(.@"history.loadMore", {});
    // A page only reads the repository: its call starts beside the push.
    try expect(j.rt.awaits(try j.idOf(.@"Op.LoadHistory")));
    try expectEqual(50, (try j.step(.@"Op.LoadHistory", .@"Git.Log")).offset);
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    const unchanged = j.status(.{ .commits = commits(j, 70, 21), .totalCommits = 70, .ahead = 1 });
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = page }, unchanged);
    try expectEqual(70, (try j.shown()).top().view_model.HistoryView.commits.?.loaded);
    try j.expectRunning(&.{.@"Op.Push"});

    // The push ends with the same history: the pages loaded are kept.
    try j.finishWith(.@"Op.Push", j.status(.{ .commits = commits(j, 70, 21), .totalCommits = 70 }));
    const after = j.slice(j.arena.allocator(), .commits, 49, 2, null).?;
    try expectEqualStrings("c21", after[0].commits.sha);
    try expectEqualStrings("c20", after[1].commits.sha); // no gap
    try expectEqual(70, (try j.shown()).top().view_model.HistoryView.commits.?.loaded);
}

test "a page read while HEAD moves and back continues the history, since it names its commit" {
    const j = try inLongHistory();
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 70, 21), .totalCommits = 70, .behind = 1 }) });
    j.send(.@"remote.pull", {});
    j.send(.@"history.loadMore", {});
    try expectEqualStrings("c70", (try j.step(.@"Op.LoadHistory", .@"Git.Log")).from);
    // A status read during the pull shows HEAD somewhere else, and the history starts over; the
    // pull's own status shows it back where it was, with the first page as before.
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 90, 41), .totalCommits = 90 }) });
    try expectEqualStrings("c90", j.app.loadedCommits()[0].sha);
    try j.finishWith(.@"Op.Pull", longStatus(j));
    // The page is of the history of c70 whatever HEAD was while it was read: it is added.
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = page }, longStatus(j));
    try expectEqual(70, (try j.shown()).top().view_model.HistoryView.commits.?.loaded);
    const after = j.slice(j.arena.allocator(), .commits, 49, 2, null).?;
    try expectEqualStrings("c21", after[0].commits.sha);
    try expectEqualStrings("c20", after[1].commits.sha);
}

test "a page of a commit that is not the newest loaded any more is dropped, as many commits loaded or not" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.loadMore", {});
    // Another history with as many commits loaded: the page continues none of it.
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 80, 31), .totalCommits = 80 }) });
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    const other = j.status(.{ .commits = commits(j, 80, 31), .totalCommits = 80 });
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = page }, other);
    const list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqual(50, list.loaded);
    try expectEqualStrings("c80", list.items[0].sha);
}

test "a page asked for during a push whose status starts the history over is not added" {
    const j = try inLongHistory();
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 70, 21), .totalCommits = 70, .ahead = 1 }) });
    j.send(.@"remote.push", {});
    j.send(.@"history.loadMore", {});
    try expectEqual(50, (try j.step(.@"Op.LoadHistory", .@"Git.Log")).offset);
    // The push ends first, with a history that started over: a commit was made meanwhile.
    const started_over = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71 });
    try j.finishWith(.@"Op.Push", started_over);
    // The page continues the history that was loaded when it was asked for: it is dropped.
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = page }, started_over);
    const list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqual(50, list.loaded);
    try expectEqual(71, j.app.pagedTotal());
    try expectEqualStrings("c71", list.items[0].sha);
    try expect(try j.can(.@"history.loadMore"));
}

test "a page that fails while it is still wanted is a notice" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.loadMore", {});
    try j.failWith(.@"Op.LoadHistory", .{ .name = .@"Git.Failed", .cause = "unreadable" }, longStatus(j));
    const failure = j.app.notice.get().?;
    try expectEqual(.@"Op.LoadHistory", failure.op);
    try expectEqualStrings("unreadable", failure.err.cause);
    try j.expectStack(&.{.HistoryView});
}

test "a page that fails after the history started over ends quietly, and its status is taken" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.loadMore", {});
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 1 }) });
    // The page continues no history loaded: its failure says nothing of what is shown.
    const after = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 2 });
    try j.failWith(.@"Op.LoadHistory", .{ .name = .@"Git.Failed", .cause = "unreadable" }, after);
    try expectEqual(null, j.app.notice.get());
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(2, j.app.st().ahead); // the status it read is the newest
    try expectEqual(50, (try j.shown()).top().view_model.HistoryView.commits.?.loaded);
    try j.expectRunning(&.{});
}

test "a comparison that fails after the user switched away and back ends quietly" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const id = try j.idOf(.@"Op.LoadCompare");
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    try j.switchTo(journey.demo, j.status(.{}));
    // The switch cleared the comparison: the one that fails was asked for before it.
    j.resolve(id, .{ .failure = .{ .name = .@"Git.Failed", .cause = "unknown revision" } });
    j.resolve(id, .{ .result = .{ .@"Git.Status" = j.status(.{}) } });
    try expectEqual(null, j.app.notice.get());
    try expect(!j.app.history.comparing);
    try j.expectRunning(&.{});
}

test "a name typed into the comparison's field that no other branch has compares nothing, and says nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x" } }) });
    j.send(.@"area.select", .{ .area = .history });
    try j.expectView(.HistoryView);
    // Neither a name no branch has nor the current branch, which the field doesn't list.
    for ([_][]const u8{ "feature", "main", "" }) |typed| {
        j.send(.@"compare.branch.select", .{ .branch = typed });
        try j.expectRunning(&.{});
        try expectEqual(null, (try j.shown()).@"error");
        try j.expectStack(&.{.HistoryView});
        try expect(!j.app.history.comparing);
    }
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    try expectEqualStrings("feature-x", (try j.step(.@"Op.LoadCompare", .@"Git.Compare")).branch);
}

test "on a branch without a commit, the menu of a file of a compared commit says why the branch's items wait" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // HEAD moved to a branch without a commit in a terminal, as `git checkout --orphan` leaves it:
    // the history lists no commit of the branch, and a comparison lists those of another.
    const unborn = j.status(.{ .tip = .unborn, .branch = "orphan", .commits = &.{}, .totalCommits = 0 });
    j.notify(.{ .status = unborn });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"b2"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, unborn);
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    const files: []const t.ChangedFile = &.{.{ .path = "app.js", .kind = .new }};
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, unborn);
    j.send(.@"commitFile.contextMenu", .{ .path = "app.js" });
    try j.expectStack(&.{ .HistoryView, .CommittedFileContextMenu });
    // The items of the current branch say why, as the menu bar's do.
    const reasons = [_]M.Reason{
        .{ .canPull = .unborn },         .{ .canPush = .unborn },
        .{ .canCreateBranch = .unborn }, .{ .canRenameBranch = .unborn },
        .{ .canDeleteBranch = .unborn }, .{ .onBranchWithCommit = .unborn },
        .{ .canRebaseBranch = .unborn },
    };
    const shown = try j.shown();
    for (reasons) |reason| {
        for (shown.withheld) |entry| {
            if (std.meta.eql(entry.reason, reason)) break;
        } else {
            std.debug.print("no item is withheld for {any}\n", .{reason});
            return error.TestExpectedWithheld;
        }
    }
}

test "the menu of a commit opens for a commit the history lists, and closes as it goes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    // A row of a commit the history doesn't list opens none.
    j.send(.@"commit.contextMenu", .{ .sha = "gone" });
    try j.expectStack(&.{.HistoryView});
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    try j.expectStack(&.{ .HistoryView, .CommitContextMenu });
    // A reset in a terminal took the commit away: its menu closes.
    const reset: []const t.CommitInfo = &.{
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .commits = reset }) });
    try j.expectStack(&.{.HistoryView});
    // A comparison lists another branch's commits, whose menus open.
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"b2"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{ .commits = reset }));
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    try j.expectStack(&.{ .HistoryView, .CommitContextMenu });
}

test "the list of the branches to compare with filters them, and a pick from it compares and closes it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x", "topic", "fix-topic" } }) });
    j.send(.@"branch.compare", {});
    try j.expectStack(&.{ .HistoryView, .CompareListFoldout });
    var list = try j.modelOf(.CompareListFoldout);
    try expectEqual(3, list.branches.len);
    try expectEqualStrings("feature-x", list.branches[0].name);
    try expectEqual(null, list.compared);
    // The filter keeps the branches whose name it matches, the closest first; one that matches
    // none says so.
    j.send(.@"compareList.filter", .{ .filter = "topic" });
    list = try j.modelOf(.CompareListFoldout);
    try expectEqualStrings("topic", list.filter);
    try expectEqual(2, list.branches.len);
    try expectEqualStrings("topic", list.branches[0].name);
    j.send(.@"compareList.filter", .{ .filter = "zzz" });
    list = try j.modelOf(.CompareListFoldout);
    try expectEqual(0, list.branches.len);
    try expect(list.noneFound);
    j.send(.@"compareList.filter", .{ .filter = "topic" });
    // A row sends the history's action, which closes the list and compares.
    j.send(.@"compare.branch.select", .{ .branch = "topic" });
    try j.expectStack(&.{.HistoryView});
    const compared: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{
        .branches = &.{ "main", "feature-x", "topic", "fix-topic" },
    }));
    try expectEqualStrings("Compare: topic", (try j.shown()).top().view_model.HistoryView.compare.?.title);
    // Opened again, it keeps its text, checks the branch compared, and ends the comparison.
    j.send(.@"compareList.toggle", {});
    list = try j.modelOf(.CompareListFoldout);
    try expectEqualStrings("topic", list.filter);
    try expectEqualStrings("topic", list.compared.?);
    j.send(.@"compare.clear", {});
    try j.expectStack(&.{.HistoryView});
    try j.expectRunning(&.{});
    try expect(!j.app.history.comparing);
    // Its button closes it too.
    j.send(.@"compareList.toggle", {});
    j.send(.@"compareList.toggle", {});
    try j.expectStack(&.{.HistoryView});
}

test "Compare to Branch shows the history, and over it opens the list of the branches to compare with" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x" } }) });
    try j.expectStack(&.{.ChangesView});
    // From another area one press shows the history and opens the list over it, whose filter the
    // shell focuses.
    j.send(.@"branch.compare", {});
    try j.expectStack(&.{ .HistoryView, .CompareListFoldout });
    var list = try j.modelOf(.CompareListFoldout);
    try expectEqual(1, list.branches.len);
    try expectEqualStrings("feature-x", list.branches[0].name);
    // Escape closes the list and leaves the history.
    j.send(.dismiss, {});
    try j.expectStack(&.{.HistoryView});
    // Over the history it opens the list.
    j.send(.@"branch.compare", {});
    try j.expectStack(&.{ .HistoryView, .CompareListFoldout });
    // The list's toggle closes it, as its button does.
    j.send(.@"compareList.toggle", {});
    try j.expectStack(&.{.HistoryView});
    // Over a branch the sidebar shows, which offers no comparison, it shows the history of the
    // branch checked out, which offers one, and opens the list over it.
    try showFeature(j);
    try expect(j.app.showsOther());
    j.send(.@"branch.compare", {});
    try j.expectStack(&.{ .HistoryView, .CompareListFoldout });
    try expect(!j.app.showsOther());
    list = try j.modelOf(.CompareListFoldout);
    try expectEqual(1, list.branches.len);
}

test "Compare to Branch opens the list over the history from each area in one press" {
    const areas = [_]struct { t.Area, M.View }{
        .{ .changes, .ChangesView }, .{ .issues, .IssuesView }, .{ .files, .FilesView }, .{ .history, .HistoryView },
    };
    for (areas) |area| {
        const j = try Journey.start(.{});
        defer j.destroy();
        j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x", "topic" } }) });
        j.send(.@"area.select", .{ .area = area[0] });
        try j.expectView(area[1]);
        j.send(.@"branch.compare", {});
        try j.expectStack(&.{ .HistoryView, .CompareListFoldout });
        const list = try j.modelOf(.CompareListFoldout);
        try expectEqual(2, list.branches.len);
        try expectEqualStrings("feature-x", list.branches[0].name);
        try expectEqualStrings("topic", list.branches[1].name);
        // A row compares and closes the list.
        j.send(.@"compare.branch.select", .{ .branch = "topic" });
        try j.expectStack(&.{.HistoryView});
        try expectEqualStrings("topic", (try j.step(.@"Op.LoadCompare", .@"Git.Compare")).branch);
    }
}

test "Compare to Branch shows the history alone where it offers no comparison" {
    // No other branch: the history shows, without the list; the list's button says why.
    {
        const j = try Journey.start(.{});
        defer j.destroy();
        j.notify(.{ .status = j.status(.{ .branches = &.{"main"} }) });
        j.send(.@"branch.compare", {});
        try j.expectStack(&.{.HistoryView});
        try expect(!try j.can(.@"compareList.toggle"));
        const why = (try j.withheld(.@"compareList.toggle")).?.reason;
        try expectEqualDeep(M.Reason{ .canCompareBranch = .noOtherBranch }, why);
    }
    // A branch without a commit and a detached HEAD, beside another branch: the list opens.
    for ([_]t.Tip{ .unborn, .detached }) |tip| {
        const j = try Journey.start(.{});
        defer j.destroy();
        const branch = if (tip == .unborn) "orphan" else "";
        j.notify(.{ .status = j.status(.{
            .tip = tip,
            .branch = branch,
            .branches = &.{ "main", "feature-x" },
            .commits = &.{},
            .totalCommits = 0,
        }) });
        j.send(.@"branch.compare", {});
        try j.expectStack(&.{ .HistoryView, .CompareListFoldout });
        try expectEqual(2, (try j.modelOf(.CompareListFoldout)).branches.len);
    }
}

test "comparing a branch, picking a strategy and merging it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // A week after the commits were written, a row says their date.
    try j.post(.{ .minute = .{ .milliseconds = week_after } });
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x", "topic" } }) });
    j.send(.@"area.select", .{ .area = .history });
    try j.expectView(.HistoryView);
    try expect(!try j.can(.@"compare.merge"));
    // The branches to compare with are every one but the current, as the branch list has them
    // (docs/adr/index.md#0116).
    var compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqual(2, compare.branches.len);
    try expectEqualStrings("feature-x", compare.branches[0].name);
    try expect(compare.branches[0].published and !compare.branches[0].current);
    try expectEqualStrings("Compare", compare.title);
    try expectEqual(null, compare.behindLabel);
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const request = try j.request(.@"Op.LoadCompare");
    try expectEqualStrings("feature-x", request.call.params.@"Op.LoadCompare".branch.?);
    try expectEqualStrings("feature-x", request.request.@"Op.LoadCompare".branch.?);
    try expectEqualStrings("feature-x", (try j.step(.@"Op.LoadCompare", .@"Git.Compare")).branch);
    const compared: t.Compared = .{ .ahead = listOf(j, &.{"b2"}), .behind = listOf(j, &.{ "f1", "f2" }) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{}));

    var model = (try j.shown()).top().view_model.HistoryView;
    compare = model.compare.?;
    try expect(compare.comparing);
    try expectEqualStrings("feature-x", compare.compareBranch.?);
    try expectEqual(.behind, compare.tab);
    try expectEqual(2, j.app.history.behind.get().?.len);
    try expectEqualStrings("Ahead (1)", compare.aheadLabel.?);
    try expectEqualStrings("Behind (2)", compare.behindLabel.?);
    try expectEqual(null, compare.empty);
    try expectEqualStrings("Create a merge commit", compare.mergeButton);
    try expectEqualStrings("This will merge 2 commits from feature-x into main", compare.mergeStatus.?);
    // The list holds the commits of the tab, as the history lists its own, with nothing to load.
    try expectEqual(2, model.commits.?.loaded);
    try expectEqualStrings("f1", model.commits.?.items[0].sha);
    try expectEqualStrings("Grace Hopper \u{00b7} 2026-11-16 09:30", model.commits.?.items[0].byline.?);
    try expect(!model.commits.?.items[0].rewritable);
    try expect(!j.state().history.hasMore);
    try expect(try j.can(.@"compare.merge"));
    const range = j.app.slice(j.arena.allocator(), .HistoryView, .commits, journey.window_ref, {}, 1, 10).?;
    try expectEqualStrings("f2", range[0].sha);

    // A commit of the comparison shows its details and its files, as one of the history does.
    j.send(.@"commit.select", .{ .shas = &.{"f1"} });
    const files: t.LoadedDiff = .{ .files = &.{.{ .path = "app.js", .kind = .modified }} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = files }, j.status(.{}));
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("Commit f1", model.commit.?.summary);
    try expectEqualStrings("GH", model.commit.?.initials.?);
    try expectEqualStrings("1 changed file", model.filesLabel.?);
    j.send(.@"compare.tab.ahead", {});
    try expectEqual(0, j.unresolved()); // switching the tab needs no request
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(.ahead, model.compare.?.tab);
    try expectEqualStrings("b2", model.commits.?.items[0].sha);
    try expect(model.commits.?.items[0].rewritable); // the history has it, and can write it again

    j.send(.@"mergeStrategyMenu.open", {});
    const strategies = (try j.shown()).top().view_model.MergeStrategyMenu.strategies;
    try expectEqual(3, strategies.len);
    try expect(strategies[0].selected and !strategies[2].selected);
    try expectEqualStrings("Rebase", strategies[2].strategy.text());
    j.send(.@"merge.strategy.select", .{ .strategy = .rebase });
    try j.expectStack(&.{.HistoryView});
    compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqualStrings("Rebase", compare.mergeButton);
    try expectEqualStrings("This will update main by applying its 1 commit on top of feature-x", compare.mergeStatus.?);
    // Without changes, nothing is asked first (docs/adr/index.md#0210); the upstream lacks b2, the
    // one commit the rebase writes again, so it warns of no force push.
    j.notify(.{ .status = j.status(.{
        .changes = no_changes,
        .ahead = 1,
        .branchCounts = &.{.{ .branch = "feature-x", .tip = "f2", .counts = .{ .ahead = 1, .behind = 2 } }},
    }) });
    try expect(!j.state().history.compareRebaseRewritesUpstream);
    j.send(.@"compare.merge", {});
    const merge = (try j.request(.@"Op.Merge")).request.@"Op.Merge";
    try expectEqualStrings("feature-x", merge.branch);
    try expectEqual(.rebase, merge.strategy);
    // Once the merge is done, the comparison is read again: the branch has nothing left to bring.
    try j.answer(.@"Op.Merge", .{ .@"Git.Merge" = {} });
    try j.answer(.@"Op.Merge", .{ .@"Git.Status" = j.status(.{ .ahead = 2 }) });
    try expectEqualStrings("feature-x", (try j.step(.@"Op.Merge", .@"Git.Compare")).branch);
    const merged: t.Compared = .{ .ahead = listOf(j, &.{ "b3", "f2", "f1" }), .behind = &.{} };
    try j.answer(.@"Op.Merge", .{ .@"Git.Compare" = merged });
    try j.expectRunning(&.{});
    j.send(.@"compare.tab.behind", {});
    compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqualStrings("Your branch is up to date with the compared branch (feature-x)", compare.empty.?);
    try expectEqual(null, compare.mergeStatus);
    try expect(!try j.can(.@"compare.merge"));
    try expectEqual(0, (try j.shown()).top().view_model.HistoryView.commits.?.items.len);

    j.send(.@"compare.clear", {});
    compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expect(!compare.comparing and compare.compareBranch == null and compare.behindLabel == null);
    try expectEqual(null, compare.empty);
}

test "the comparison says beforehand whether its merge would conflict, by the strategy picked" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const three = j.status(.{ .branches = &.{ "main", "feature-x", "other" }, .changes = no_changes });
    j.notify(.{ .status = three });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const conflicting: t.Compared = .{
        .ahead = listOf(j, &.{"b2"}),
        .behind = listOf(j, &.{ "f1", "f2" }),
        .merge = .{ .conflicts = 1 },
    };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = conflicting }, three);
    var compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqualStrings("There will be 1 conflicted file when merging feature-x into main", compare.mergeStatus.?);
    try expectEqual(.conflicts, compare.mergePreview.?);
    try expect(try j.can(.@"compare.merge"));
    j.send(.@"mergeStrategyMenu.open", {});
    j.send(.@"merge.strategy.select", .{ .strategy = .rebase });
    compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    const likely = "There will likely be 1 conflicted file when rebasing main onto feature-x";
    try expectEqualStrings(likely, compare.mergeStatus.?);

    // git refuses to merge a branch with no commit in common, and rebases onto it.
    j.send(.@"compare.branch.select", .{ .branch = "other" });
    const unrelated: t.Compared = .{
        .ahead = listOf(j, &.{"b2"}),
        .behind = listOf(j, &.{"f1"}),
        .merge = .unrelated,
    };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = unrelated }, three);
    compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqualStrings("This will update main by applying its 1 commit on top of other", compare.mergeStatus.?);
    try expectEqual(null, compare.mergePreview);
    try expect(try j.can(.@"compare.merge"));
    j.send(.@"mergeStrategyMenu.open", {});
    j.send(.@"merge.strategy.select", .{ .strategy = .merge });
    compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqualStrings("Unable to merge unrelated histories in this repository", compare.mergeStatus.?);
    try expectEqual(.unrelated, compare.mergePreview.?);
    const held = (try j.withheld(.@"compare.merge")).?;
    try expectEqual(M.reasonOf(.canMergeCompared, .unrelated), held.reason);
    try expectEqualStrings("Unable to merge unrelated histories in this repository", held.why);

    // A clean merge says what it brings; a comparison cleared foresees nothing.
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const clean: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}), .merge = .clean };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = clean }, three);
    compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqualStrings("This will merge 1 commit from feature-x into main", compare.mergeStatus.?);
    try expectEqual(.clean, compare.mergePreview.?);
    j.send(.@"compare.clear", {});
    try expectEqual(t.Mergeability.unknown, j.app.history.merge);
    try expectEqual(null, (try j.shown()).top().view_model.HistoryView.compare.?.mergePreview);
}

test "the branches to compare with carry their counts, which a read counts again only once a tip moved" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const branches: []const []const u8 = &.{ "main", "feature-x", "topic" };
    const counted: []const t.BranchCount = &.{
        .{ .branch = "feature-x", .tip = "f2", .counts = .{ .ahead = 1, .behind = 2 } },
        .{ .branch = "topic", .tip = "t1" },
    };
    j.notify(.{ .status = j.status(.{ .branches = branches, .branchCounts = counted }) });
    j.send(.@"area.select", .{ .area = .history });
    // Behind first, as GitHub Desktop's row shows them; a branch git didn't count has none.
    var compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqual(2, compare.branches.len);
    try expectEqualStrings("2\u{2193} 1\u{2191}", compare.branches[0].badge.?);
    try expectEqual(null, compare.branches[1].badge);

    // The next read carries the counts held against HEAD, by the tips of the branches, which the
    // read answers as they are and doesn't count again: the status is taken as it comes.
    j.send(.@"app.activated", {});
    const read = try j.step(.@"Op.RefreshStatus", .@"Git.Status");
    try expectEqualStrings("b2", read.counted.head.?);
    try expectEqual(1, read.counted.tips.len);
    try expectEqualStrings("f2", read.counted.tips[0].tip);
    try expectEqual(t.AheadBehind{ .ahead = 1, .behind = 2 }, read.counted.tips[0].counts);
    const answered: []const t.BranchCount = &.{
        .{ .branch = "feature-x", .tip = "f2", .counts = .{ .ahead = 1, .behind = 2 } },
        .{ .branch = "topic", .tip = "t1", .counts = .{ .ahead = 0, .behind = 4 } },
    };
    const read_counts = j.status(.{ .branches = branches, .branchCounts = answered });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = read_counts });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{} });
    compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqualStrings("2\u{2193} 1\u{2191}", compare.branches[0].badge.?);
    try expectEqualStrings("4\u{2193} 0\u{2191}", compare.branches[1].badge.?);
    j.send(.@"app.activated", {});
    try expectEqual(2, (try j.step(.@"Op.RefreshStatus", .@"Git.Status")).counted.tips.len);
}

test "a read carries the counts of its own working tree only, across a switch of worktree and of repository" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const review = "/r/demo-review";
    const worktrees = [_]t.WorktreeInfo{
        .{ .path = journey.demo, .branch = "main", .head = "b2", .main = true },
        .{ .path = review, .branch = "feature-x", .head = "b2" },
    };
    // Both worktrees are at b2, and list a branch at the same tip, f2: the counts of one are not
    // the other's.
    const of_demo: []const t.BranchCount = &.{
        .{ .branch = "feature-x", .tip = "f2", .counts = .{ .ahead = 1, .behind = 2 } },
    };
    j.notify(.{ .status = j.status(.{ .worktrees = &worktrees, .branchCounts = of_demo }) });
    j.send(.@"worktree.select", .{ .worktree = review });
    const to_review = try j.step(.@"Op.SwitchWorktree", .@"Git.Status");
    try expectEqualStrings(review, to_review.worktree);
    try expectEqual(null, to_review.counted.head);
    try expectEqual(0, to_review.counted.tips.len);
    const of_review: []const t.BranchCount = &.{
        .{ .branch = "main", .tip = "f2", .counts = .{ .ahead = 0, .behind = 5 } },
    };
    const in_review = j.status(.{
        .repository = review,
        .branch = "feature-x",
        .worktrees = &worktrees,
        .branchCounts = of_review,
    });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = in_review });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    j.send(.@"app.activated", {});
    const again = try j.step(.@"Op.RefreshStatus", .@"Git.Status");
    try expectEqualStrings(review, again.worktree);
    try expectEqual(t.AheadBehind{ .ahead = 0, .behind = 5 }, again.counted.tips[0].counts);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = in_review });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{} });

    // Back in the repository's own folder, nothing of review's is carried.
    j.send(.@"worktree.select", .{ .worktree = journey.demo });
    const back = try j.step(.@"Op.SwitchWorktree", .@"Git.Status");
    try expectEqualStrings(journey.demo, back.worktree);
    try expectEqual(0, back.counted.tips.len);
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = j.status(.{
        .worktrees = &worktrees,
        .branchCounts = of_demo,
    }) });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    j.send(.@"area.select", .{ .area = .history });
    const listed = (try j.shown()).top().view_model.HistoryView.compare.?.branches;
    try expectEqualStrings("2\u{2193} 1\u{2191}", listed[0].badge.?);

    // Another repository's read carries nothing of this one's, nor does this one's, read again.
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = "/r/other" });
    const other = try j.step(.@"Op.SwitchRepository", .@"Git.Status");
    try expectEqualStrings("/r/other", other.worktree);
    try expectEqual(0, other.counted.tips.len);
    try j.answer(.@"Op.SwitchRepository", .{ .@"Git.Status" = j.status(.{ .repository = "/r/other" }) });
    try j.answer(.@"Op.SwitchRepository", .{ .@"State.Open" = {} });
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = journey.demo });
    try expectEqual(0, (try j.step(.@"Op.SwitchRepository", .@"Git.Status")).counted.tips.len);
}

test "a rebase from the comparison over changes asks to stash them first, and rebases onto the compared branch" {
    // docs/adr/index.md#0210
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.compare", {});
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{}));
    j.send(.@"mergeStrategyMenu.open", {});
    j.send(.@"merge.strategy.select", .{ .strategy = .rebase });
    // main is published and nothing counts what the rebase writes again: the button warns of the
    // force push first, naming the compared branch.
    try expect(j.state().history.compareRebaseRewritesUpstream);
    j.send(.@"compare.merge", {});
    try j.expectStack(&.{ .HistoryView, .ConfirmRebaseForcePushDialog });
    const warning = (try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.confirmation;
    try expectEqualStrings("Rebase Will Require Force Push", warning.title);
    try expect(std.mem.indexOf(u8, warning.message, "onto feature-x") != null);
    // The changes of the journeys' status are in the way: confirmed, the question takes its place.
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    try expectEqual(.rebaseOntoCompared, (try j.shown()).top().params.StashBeforeRebaseDialog.stashFor);
    try expectEqual(0, j.unresolved());
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("feature-x", (try j.request(.@"Op.StashAndRebase")).request.@"Op.StashAndRebase".branch);
}

test "a rebase from the comparison warned of and confirmed rebases onto the compared branch" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"branch.compare", {});
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{ .changes = no_changes }));
    j.send(.@"mergeStrategyMenu.open", {});
    j.send(.@"merge.strategy.select", .{ .strategy = .rebase });
    j.send(.@"compare.merge", {});
    try j.expectStack(&.{ .HistoryView, .ConfirmRebaseForcePushDialog });
    // Cancelled, nothing runs; confirmed, the rebase is onto the compared branch.
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.HistoryView});
    try expectEqual(0, j.unresolved());
    j.send(.@"compare.merge", {});
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("feature-x", (try j.request(.@"Op.Rebase")).request.@"Op.Rebase".branch);
}

test "a merge that fails reads the comparison again, one that fails to read keeps it, and a switch ends it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.compare", {});
    // One branch but the current one: it is there to compare with, and the button that lists it
    // takes its name once it is compared.
    try expect(try j.can(.@"compareList.toggle"));
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{}));
    // One commit behind: the tab lists it, and says nothing of being up to date.
    try expectEqual(null, (try j.shown()).top().view_model.HistoryView.compare.?.empty);
    try expectEqualStrings("Compare: feature-x", (try j.shown()).top().view_model.HistoryView.compare.?.title);
    j.send(.@"compare.merge", {});
    try j.failWith(.@"Op.Merge", .{ .name = .@"Git.Failed", .cause = "refused" }, j.status(.{}));
    // What the failed command left is compared again
    // (docs/adr/index.md#0149).
    try expectEqualStrings("feature-x", (try j.step(.@"Op.Merge", .@"Git.Compare")).branch);
    try j.fail(.@"Op.Merge", .{ .name = .@"Git.Failed", .cause = "unknown revision" });
    try j.expectRunning(&.{});
    try expect(j.app.history.comparing); // as it was
    try expectEqual(1, j.app.history.behind.get().?.len);
    // The ahead tab of a comparison without commits of its own says so.
    j.send(.@"dialog.cancel", {});
    j.send(.@"compare.tab.ahead", {});
    try expectEqualStrings(
        "The compared branch (feature-x) is up to date with your branch",
        (try j.shown()).top().view_model.HistoryView.compare.?.empty.?,
    );
    // A status of another branch has nothing of the comparison.
    j.notify(.{ .status = j.status(.{ .branch = "feature-x" }) });
    try expect(!j.app.history.comparing);
    try expectEqual(null, j.app.history.compare_asked.get());
    // A repository of one branch has none to compare with.
    j.notify(.{ .status = j.status(.{ .branch = "main", .branches = &.{"main"} }) });
    const compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqual(0, compare.branches.len);
    try expectEqualStrings("Compare", compare.title);
    try expect(!try j.can(.@"compareList.toggle"));
}

test "a commit and a refresh read the comparison again, and a call without one reads none" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    // No comparison is asked for: a refresh reads its status, then the issues.
    j.asked.clearRetainingCapacity();
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{} });
    try j.expectSteps(&.{ .@"Git.Status", .@"Git.Issues" });
    try j.expectRunning(&.{});

    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{}));

    // A commit from the changes view makes the current branch one ahead.
    j.send(.@"area.select", .{ .area = .changes });
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js" } });
    j.send(.@"commit.submit", {});
    try j.answer(.@"Op.Commit", .{ .@"Git.ResetIndex" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Add" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Commit" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Status" = j.status(.{ .ahead = 1, .changes = &.{} }) });
    try expectEqualStrings("feature-x", (try j.step(.@"Op.Commit", .@"Git.Compare")).branch);
    const committed: t.Compared = .{ .ahead = listOf(j, &.{"c3"}), .behind = listOf(j, &.{"f1"}) };
    try j.answer(.@"Op.Commit", .{ .@"Git.Compare" = committed });
    try j.expectRunning(&.{});
    try expectEqual(1, j.app.history.ahead.get().?.len);

    // A change from outside: the other branch took the commit in.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .ahead = 1, .changes = &.{} }) });
    try expectEqualStrings("feature-x", (try j.step(.@"Op.RefreshStatus", .@"Git.Compare")).branch);
    const outside: t.Compared = .{ .ahead = &.{}, .behind = &.{} };
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Compare" = outside });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{} });
    try j.expectRunning(&.{});
    try expectEqual(0, j.app.history.ahead.get().?.len);
    try expectEqual(0, j.app.history.behind.get().?.len);
}

test "a comparison that is still loading doesn't come back after it was cleared" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const three = j.status(.{ .branches = &.{ "main", "feature-x", "topic" } });
    j.notify(.{ .status = three });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const first: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = first }, three);
    j.send(.@"compare.branch.select", .{ .branch = "topic" });
    const late_id = try j.idOf(.@"Op.LoadCompare");
    // The clearing replaced the comparison in flight, which takes no further step, and is done at
    // once beside its effect: a comparison only reads the repository.
    j.send(.@"compare.clear", {});
    try j.expectRunning(&.{});
    try expect(!(try j.shown()).top().view_model.HistoryView.compare.?.comparing);
    try expect(j.rt.awaits(late_id));
    const late: t.Compared = .{ .ahead = listOf(j, &.{"x"}), .behind = &.{} };
    j.resolve(late_id, .{ .result = .{ .@"Git.Compare" = late } });
    try expect(!(try j.shown()).top().view_model.HistoryView.compare.?.comparing);
    try j.expectRunning(&.{});
}

test "a tab picked while a comparison loads leaves the comparison loading" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const three = j.status(.{ .branches = &.{ "main", "feature-x", "topic" } });
    j.notify(.{ .status = three });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const first: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = first }, three);
    j.send(.@"compare.branch.select", .{ .branch = "topic" });
    j.send(.@"compare.tab.ahead", {});
    // The comparison holds both tabs: picking one shows the other at once and loads nothing.
    try expectEqual(.ahead, (try j.shown()).top().view_model.HistoryView.compare.?.tab);
    const loaded: t.Compared = .{ .ahead = listOf(j, &.{ "m1", "m2" }), .behind = &.{} };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = loaded }, three);
    const compare = (try j.shown()).top().view_model.HistoryView.compare.?;
    try expectEqualStrings("topic", compare.compareBranch.?);
    try expectEqual(.ahead, compare.tab);
    try expectEqual(2, j.app.history.ahead.get().?.len);
    try j.expectRunning(&.{});
}

test "a comparison that loads while the user switches away and back is not shown" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const id = try j.idOf(.@"Op.LoadCompare");
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    try j.switchTo(journey.demo, j.status(.{}));
    // The switch cleared the comparison: the one that loads was asked for before it.
    const late: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}) };
    j.resolve(id, .{ .result = .{ .@"Git.Compare" = late } });
    j.resolve(id, .{ .result = .{ .@"Git.Status" = j.status(.{}) } });
    try expect(!j.app.history.comparing);
    try expectEqual(null, j.app.history.compare_branch.get());
    try expectEqual(null, j.app.history.behind.get());
    try j.expectRunning(&.{});
}

test "a page that loads while the user switches away and back is added if it continues the history loaded" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.loadMore", {});
    const id = try j.idOf(.@"Op.LoadHistory");
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    try expectEqualStrings("b2", j.app.loadedCommits()[0].sha);
    // The switch back loads the first page of the same history: the page names its newest commit
    // and continues it, as it would have before the switch.
    try j.switchTo(journey.demo, longStatus(j));
    j.send(.@"area.select", .{ .area = .history });
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    j.resolve(id, .{ .result = .{ .@"Git.Log" = page } });
    j.resolve(id, .{ .result = .{ .@"Git.Status" = longStatus(j) } });
    try expectEqual(70, (try j.shown()).top().view_model.HistoryView.commits.?.loaded);
    const after = j.slice(j.arena.allocator(), .commits, 49, 2, null).?;
    try expectEqualStrings("c21", after[0].commits.sha);
    try expectEqualStrings("c20", after[1].commits.sha);
}

test "selecting commits and a file of a commit loads their diffs" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{ "b2", "a1" } });
    var request = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    try expectEqualStrings("a1", request.extent.plain.commits.shas[1]);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, j.status(.{}));
    // The diff of commits without a file shows their files, and no diff of a file.
    try expect(j.state().selection.diffOf == null and j.app.selection.file.get() == null);
    try expect(!try j.can(.@"diff.text.contextMenu"));

    // A row of a file the history doesn't list, as one of commits selected before sends, is
    // refused.
    j.send(.@"commitFile.select", .{ .path = "gone.js" });
    try j.expectStack(&.{ .HistoryView, .ErrorDialog });
    try expectEqualStrings("the history lists no such file", (try j.shown()).@"error".?.cause);
    j.send(.@"dialog.cancel", {});
    // Its menu opens for no such row, and for a file the history lists.
    j.send(.@"commitFile.contextMenu", .{ .path = "gone.js" });
    try j.expectStack(&.{.HistoryView});
    j.send(.@"commitFile.contextMenu", .{ .path = "app.js" });
    try j.expectStack(&.{ .HistoryView, .CommittedFileContextMenu });
    j.send(.dismiss, {});

    j.send(.@"commitFile.select", .{ .path = "app.js" });
    request = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    const file = request.extent.plain.commit;
    try expectEqualStrings("app.js", file.path);
    try expectEqual(2, file.shas.len); // a file of the commits that are selected
    try expectEqualStrings("b2", file.shas[0]);
    try expectEqualStrings("app.js", j.app.selection.file.get().?);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
        .path = "app.js",
        .hunks = &.{.{
            .header = "@@ -4 +4 @@",
            .oldStart = 4,
            .oldLines = 1,
            .newStart = 4,
            .newLines = 1,
            .lines = &.{},
            .growsUp = true,
            .growsDown = true,
        }},
    } }, j.status(.{}));
    j.send(.@"diff.expand", .{ .hunk = 0, .direction = .up });
    request = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    // What is expanded: a file of these commits.
    try expectEqualStrings("a1", request.extent.expanded.of.commit.shas[1]);

    j.send(.@"commit.select", .{ .shas = &.{} });
    try j.expectStack(&.{ .HistoryView, .ErrorDialog });
    try expectEqualStrings("shas must not be empty", (try j.shown()).@"error".?.cause);
}

test "a selection that names a commit twice is refused, and the commits selected stay" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{ "b2", "a1" } });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{} }, j.status(.{}));
    // A row of the history is selected once: a shell sends no sha twice.
    j.send(.@"commit.select", .{ .shas = &.{ "a1", "b2", "b2" } });
    try j.expectStack(&.{ .HistoryView, .ErrorDialog });
    try expectEqualStrings("a commit is selected twice", (try j.shown()).@"error".?.cause);
    const selected = j.app.selection.commits.get().?;
    try expectEqual(2, selected.len);
    try expectEqualStrings("b2", selected[0]);
}

test "white space hidden goes with every read of a diff, and hiding it reads a commit's file again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try expect(!(try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff".hideWhitespace);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, j.status(.{}));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    const grows: t.DiffHunk = .{
        .header = "@@ -4 +4 @@",
        .oldStart = 4,
        .oldLines = 1,
        .newStart = 4,
        .newLines = 1,
        .lines = &.{},
        .growsUp = true,
        .growsDown = true,
    };
    const shown: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{grows} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = shown }, j.status(.{}));

    // A change of the layout reads nothing again.
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.layout.set", .{ .layout = .split });
    try j.finishWith(.@"Op.SaveDiffSettings", j.status(.{}));
    // White space hidden: the diff of the commit's file is read again hiding it.
    j.send(.@"diffSettings.hideWhitespace.toggle", {});
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"State.ShowDiffs" = {} });
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Status" = j.status(.{}) });
    const again = try j.step(.@"Op.SaveDiffSettings", .@"Git.Diff");
    try expect(again.hideWhitespace);
    try expectEqualStrings("app.js", again.extent.plain.commit.path);
    try expectEqualStrings("b2", again.extent.plain.commit.shas[0]);
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"Git.Diff" = shown });
    try expectEqual(0, j.unresolved());
    j.send(.dismiss, {});

    // Each read hides it: the expanded, the whole file, the commits' and their file's.
    j.send(.@"diff.expand", .{ .hunk = 0, .direction = .up });
    var request = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    try expect(request.hideWhitespace and request.extent == .expanded);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = shown }, j.status(.{}));
    j.send(.@"diff.text.contextMenu", .{});
    j.send(.@"diff.expandWholeFile", {});
    request = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    try expect(request.hideWhitespace and request.extent == .wholeFile);
    // A file that changes nothing but white space says so.
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js", .onlyWhitespace = true } }, j.status(.{}));
    const area = (try j.modelOf(.HistoryView)).diff;
    try expectEqual(.onlyWhitespace, area);
    try expectEqualStrings("Only whitespace changes found", t.DiffArea.text(area));
    j.send(.@"commit.select", .{ .shas = &.{ "b2", "a1" } });
    try expect((try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff".hideWhitespace);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, j.status(.{}));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try expect((try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff".hideWhitespace);
}

test "what a commit's menu offers depends on the commit" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const tagged: []const t.CommitInfo = &.{
        .{ .sha = "c3", .summary = "Work", .pushed = false, .tags = &.{} },
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{ "v1", "stable" } },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .ahead = 1, .totalCommits = 3, .commits = tagged }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    try expect(try j.can(.@"commit.amend") and try j.can(.@"commit.reset"));
    try expect(!try j.can(.@"commit.checkout") and !try j.can(.@"tag.delete"));
    j.send(.dismiss, {});

    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    try expect(!try j.can(.@"commit.amend") and !try j.can(.@"commit.reset"));
    try expect(try j.can(.@"commit.checkout") and try j.can(.@"tag.delete"));
    j.send(.@"commit.copyTag", {});
    try expectEqualStrings("v1, stable", (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    try j.expectStack(&.{.HistoryView});

    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.copySha", {});
    try expectEqualStrings("b2", (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text);
    try j.finishEmpty(.@"Op.CopyToClipboard");

    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.createTag", {});
    j.edit(.{ .CreateTagDialog = .{ .name = "stable" } });
    const form = try j.form(.CreateTagDialog);
    try expectEqualStrings("A tag named stable already exists", form.errors.name.?);
    j.edit(.{ .CreateTagDialog = .{ .name = "v2" } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("b2", (try j.request(.@"Op.CreateTag")).call.params.@"Op.CreateTag".sha);
    const tag = (try j.request(.@"Op.CreateTag")).request.@"Op.CreateTag";
    try expectEqualStrings("v2", tag.name);
    try expectEqualStrings("b2", tag.sha);
    try j.finishWith(.@"Op.CreateTag", j.status(.{ .ahead = 1, .totalCommits = 3, .commits = tagged }));

    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"tag.delete", {});
    try j.expectStack(&.{ .HistoryView, .ConfirmDeleteTagDialog });
    j.send(.@"dialog.submit", {});
    const tags = (try j.request(.@"Op.DeleteTag")).request.@"Op.DeleteTag".tags;
    try expectEqual(2, tags.len); // the tags of the commit, by their names
    try expectEqualStrings("v1", tags[0]);
    try expectEqualStrings("stable", tags[1]);
}

test "a commit with several tags offers to delete each one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const tagged: []const t.CommitInfo = &.{
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{ "v1", "stable" } },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{"v0"} },
    };
    j.notify(.{ .status = j.status(.{ .commits = tagged }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    var menu = (try j.shown()).top().view_model.CommitContextMenu;
    try expectEqualStrings("Delete Tag v0", menu.deleteTag.?);
    try expectEqual(0, menu.deleteTags.len); // one tag: the item that deletes all of them is it
    j.send(.@"tag.delete", {});
    j.send(.@"dialog.submit", {});
    const one = (try j.step(.@"Op.DeleteTag", .@"Git.TagDelete")).tags;
    try expectEqual(1, one.len);
    try expectEqualStrings("v0", one[0]);
    // A second report of the delete comes late, and changes nothing.
    try j.answerTwice(.@"Op.DeleteTag", .{ .@"Git.TagDelete" = {} });
    try j.finishWith(.@"Op.DeleteTag", j.status(.{ .commits = tagged }));

    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    menu = (try j.shown()).top().view_model.CommitContextMenu;
    try expectEqualStrings("Delete Tags v1 and stable", menu.deleteTag.?);
    try expectEqual(2, menu.deleteTags.len);
    try expectEqualStrings("stable", menu.deleteTags[1].tag);
    try expectEqualStrings("Delete Tag stable", menu.deleteTags[1].title);
    j.send(.@"tag.deleteOne", .{ .tag = "stable" });
    try j.expectStack(&.{ .HistoryView, .ConfirmDeleteTagDialog });
    const asked = (try j.shown()).top().view_model.ConfirmDeleteTagDialog.confirmation;
    try expectEqualStrings("Are you sure you want to delete the tag stable?", asked.message);
    j.send(.@"dialog.submit", {});
    const tags = (try j.step(.@"Op.DeleteTag", .@"Git.TagDelete")).tags;
    try expectEqual(1, tags.len);
    try expectEqualStrings("stable", tags[0]);
    try j.finishWith(.@"Op.DeleteTag", j.status(.{}));

    // A tag the commit doesn't have is refused before any step.
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.notify(.{ .status = j.status(.{ .commits = tagged }) });
    j.send(.@"tag.deleteOne", .{ .tag = "stable" });
    j.send(.@"dialog.submit", {});
    try expectEqual(.@"Input.Invalid", (try j.shown()).@"error".?.name);
    // The dialog says what failed, as it does of a step that failed.
    try expectEqualStrings("Couldn't Delete the Tag", (try j.modelOf(.ErrorDialog)).title);
}

test "a dialog acts on the commit of its own menu, after another's menu and as the history changes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const tagged: []const t.CommitInfo = &.{
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{"v1"} },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .commits = tagged }) });
    j.send(.@"area.select", .{ .area = .history });
    // The menu of the tagged commit opened and closed leaves nothing of it to the next menu
    // (docs/adr/index.md#0166).
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    try expect(try j.can(.@"tag.delete") and try j.can(.@"commit.copyTag"));
    j.send(.dismiss, {});
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try expect(!try j.can(.@"tag.delete") and !try j.can(.@"commit.copyTag"));
    j.send(.@"commit.createTag", {});
    try j.expectStack(&.{ .HistoryView, .CreateTagDialog });
    const at_a1 = "The tag will be added to a1 \u{201c}Initial commit\u{201d}.";
    try expectEqualStrings(at_a1, (try j.shown()).top().view_model.CreateTagDialog.explanation.?);
    // A commit lands on top while the dialog asks: it still tags the commit of its menu.
    const newer: t.CommitInfo = .{ .sha = "c3", .summary = "More", .pushed = false, .tags = &.{} };
    const more = [_]t.CommitInfo{newer} ++ tagged[0..2].*;
    j.notify(.{ .status = j.status(.{ .commits = &more, .totalCommits = 3, .ahead = 1 }) });
    try expectEqualStrings(at_a1, (try j.shown()).top().view_model.CreateTagDialog.explanation.?);
    j.edit(.{ .CreateTagDialog = .{ .name = "v2" } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("a1", (try j.request(.@"Op.CreateTag")).request.@"Op.CreateTag".sha);
    try j.finishWith(.@"Op.CreateTag", j.status(.{ .commits = &more, .totalCommits = 3, .ahead = 1 }));
    try j.expectStack(&.{.HistoryView});

    // A commit selected in the list is not the one a menu acts on: the menu's is.
    j.send(.@"commit.select", .{ .shas = &.{"c3"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = &.{} } }, j.status(.{
        .commits = &more,
        .totalCommits = 3,
        .ahead = 1,
    }));
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.cherryPick", {});
    j.edit(.{ .CherryPickDialog = .{ .branch = "feature-x" } });
    const status = (try j.shown()).top().view_model.CherryPickDialog.status.?;
    try expectEqualStrings("This will apply b2 \u{201c}Add app.js\u{201d} to feature-x", status);
    j.send(.@"dialog.submit", {});
    const picked = (try j.request(.@"Op.CherryPick")).request.@"Op.CherryPick";
    try expectEqual(1, picked.shas.len);
    try expectEqualStrings("b2", picked.shas[0]);
}

test "the menu of the gutter of a commit's diff names the commit, whose tag it copies" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = authored }) });
    j.send(.@"area.select", .{ .area = .history });
    // No diff of a file is shown: there is no gutter.
    try expect(!try j.can(.@"commitDiff.gutter.contextMenu"));
    j.send(.@"commit.select", .{ .shas = &.{"b2c3d4e5f6"} });
    const files: []const t.ChangedFile = &.{.{ .path = "app.js", .kind = .new }};
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, j.status(.{
        .commits = authored,
    }));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    const diff: t.LoadedDiff = .{
        .path = "app.js",
        .hunks = &.{.{
            .header = "@@ -0,0 +1 @@",
            .oldStart = 0,
            .oldLines = 0,
            .newStart = 1,
            .newLines = 1,
            .lines = &.{.{ .kind = .added, .newLine = 1, .text = "let app;" }},
        }},
    };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff }, j.status(.{ .commits = authored }));
    try expect(try j.can(.@"commitDiff.gutter.contextMenu"));
    try expect(!try j.can(.@"diff.gutter.contextMenu")); // the changes view's, whose lines are picked

    j.send(.@"commitDiff.gutter.contextMenu", .{ .sha = "b2c3d4e5f6", .path = "app.js", .from = 2, .to = 2 });
    try j.expectStack(&.{ .HistoryView, .DiffGutterContextMenu });
    // A commit's lines are not discarded.
    try expectEqual(null, (try j.shown()).top().view_model.DiffGutterContextMenu.discardLines);
    try expect(!try j.can(.@"diff.line.discard") and !try j.can(.@"diff.hunk.discard"));
    try expect(try j.can(.@"commit.copySha"));
    j.send(.@"commit.copyTag", {});
    try expectEqualStrings("v1", (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    try j.expectStack(&.{.HistoryView});

    // The menu is of rows of the diff shown: of its commit and its file, up to its last row.
    const gone = [_]t.CommitLines{
        .{ .sha = "a1", .path = "app.js", .from = 2, .to = 2 },
        .{ .sha = "b2c3d4e5f6", .path = "lib.js", .from = 2, .to = 2 },
        .{ .sha = "b2c3d4e5f6", .path = "app.js", .from = 2, .to = 3 },
    };
    for (gone) |rows| {
        j.send(.@"commitDiff.gutter.contextMenu", rows);
        try j.expectStack(&.{.HistoryView});
    }

    // Over the diff of a commit without a tag, none is copied.
    j.send(.@"commit.select", .{ .shas = &.{"a1"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, j.status(.{
        .commits = authored,
    }));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff }, j.status(.{ .commits = authored }));
    j.send(.@"commitDiff.gutter.contextMenu", .{ .sha = "a1", .path = "app.js", .from = 2, .to = 2 });
    try j.expectStack(&.{ .HistoryView, .DiffGutterContextMenu });
    try expect(!try j.can(.@"commit.copyTag"));
    // The history is written again in a terminal, and lists the commit no more: the history
    // shows no diff of it, and the menu closes.
    const rewritten: []const t.CommitInfo = &.{
        .{ .sha = "c3", .summary = "Start over", .pushed = false, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .commits = rewritten }) });
    try j.expectStack(&.{.HistoryView});
}

test "the menu of the gutter of a commit's diff is offered over the diff of one commit only" {
    // docs/adr/index.md#0190
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = authored }) });
    j.send(.@"area.select", .{ .area = .history });
    const files: []const t.ChangedFile = &.{.{ .path = "app.js", .kind = .new }};
    const diff: t.LoadedDiff = .{
        .path = "app.js",
        .hunks = &.{.{
            .header = "@@ -0,0 +1 @@",
            .oldStart = 0,
            .oldLines = 0,
            .newStart = 1,
            .newLines = 1,
            .lines = &.{.{ .kind = .added, .newLine = 1, .text = "let app;" }},
        }},
    };
    // Two commits and a file of theirs: no commit is the one, and the menu is not offered; the
    // diff's other actions are.
    j.send(.@"commit.select", .{ .shas = &.{ "b2c3d4e5f6", "a1" } });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, j.status(.{
        .commits = authored,
    }));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff }, j.status(.{ .commits = authored }));
    try expectEqual(.commit, j.state().selection.diffOf.?);
    try expect(!j.state().selection.diffOfOneCommit);
    try expectEqual(null, (try j.shown()).top().view_model.HistoryView.commit);
    try expect(!try j.can(.@"commitDiff.gutter.contextMenu"));
    try expect(try j.can(.@"diff.text.contextMenu"));
    try expect(try j.can(.@"diffSettings.open"));
    j.send(.@"commitDiff.gutter.contextMenu", .{ .sha = "a1", .path = "app.js", .from = 2, .to = 2 });
    try j.expectRejected(.not_available);

    // One commit and a file: the menu is offered, and names that commit.
    j.send(.@"commit.select", .{ .shas = &.{"b2c3d4e5f6"} });
    try expect(!j.state().selection.diffOfOneCommit); // no file's diff is shown yet
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, j.status(.{
        .commits = authored,
    }));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff }, j.status(.{ .commits = authored }));
    try expect(j.state().selection.diffOfOneCommit);
    try expectEqualStrings("b2c3d4e5f6", (try j.shown()).top().view_model.HistoryView.commit.?.sha);
    try expect(try j.can(.@"commitDiff.gutter.contextMenu"));
    j.send(.@"commitDiff.gutter.contextMenu", .{ .sha = "b2c3d4e5f6", .path = "app.js", .from = 2, .to = 2 });
    try j.expectStack(&.{ .HistoryView, .DiffGutterContextMenu });
    try expectEqualStrings("b2c3d4e5f6", (try j.shown()).top().params.DiffGutterContextMenu.sha.?);
    j.send(.dismiss, {});
}

/// The journeys' status while main has no upstream: no rewrite warns of a force push.
const main_unpublished: []const []const u8 = &.{"feature-x"};

/// Settings › Prompts › Force pushing is off: no rewrite warns of a force push, for the journeys
/// of what follows it.
const no_force_push_prompt: journey.Options = .{ .settings = .{ .prompts = .{ .forcePushing = false } } };

test "a dragged commit is squashed, cherry-picked or reordered by where it lands" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes, .published = main_unpublished }) });
    j.send(.@"area.select", .{ .area = .history });
    // On a commit, the squash asks for its message first.
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commit = .{ .sha = "a1" } } });
    try j.expectStack(&.{ .HistoryView, .SquashDialog });
    try j.expectSteps(&.{});
    j.send(.@"dialog.submit", {});
    const squash = try j.request(.@"Op.SquashCommits");
    try expectEqualStrings("b2", squash.call.params.@"Op.SquashCommits".shas.?[0]);
    try expectEqualStrings("b2", squash.request.@"Op.SquashCommits".shas[0]);
    try expectEqualStrings("a1", squash.request.@"Op.SquashCommits".onto);
    try j.finishWith(.@"Op.SquashCommits", j.status(.{
        .ahead = 1,
        .behind = 2,
        .changes = no_changes,
        .published = main_unpublished,
    }));
    try j.expectStack(&.{.HistoryView});

    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .branch = .{ .branch = "feature-x" } } });
    const pick = try j.request(.@"Op.CherryPick");
    try expectEqualStrings("b2", pick.request.@"Op.CherryPick".shas[0]);
    try expectEqualStrings("feature-x", pick.request.@"Op.CherryPick".branch); // where it was dropped
    try j.finishWith(.@"Op.CherryPick", j.status(.{ .changes = no_changes, .published = main_unpublished }));

    // Dropped into the list under the row of a1, it goes right before a1.
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commitList = .{ .sha = "a1" } } });
    const reorder = try j.request(.@"Op.ReorderCommits");
    try expectEqualStrings("b2", reorder.call.params.@"Op.ReorderCommits".shas.?[0]);
    try expectEqualStrings("b2", reorder.request.@"Op.ReorderCommits".shas[0]);
    try expectEqualStrings("a1", reorder.request.@"Op.ReorderCommits".before.?);
    try j.finishWith(.@"Op.ReorderCommits", j.status(.{ .changes = no_changes, .published = main_unpublished }));
    try j.expectStack(&.{.HistoryView});

    // Dropped over the first row, which names no commit above it, they go to the newest end.
    j.send(.@"commit.drag", .{ .shas = &.{"a1"}, .dropTarget = .{ .commitList = .{} } });
    const moved = (try j.request(.@"Op.ReorderCommits")).request.@"Op.ReorderCommits";
    try expectEqualStrings("a1", moved.shas[0]);
    try expectEqual(null, moved.before);
    try expectEqual(null, (try j.step(.@"Op.ReorderCommits", .@"Git.Reorder")).before);
    try j.finishWith(.@"Op.ReorderCommits", j.status(.{}));
}

/// `four` as the first page of a longer history: a1 is the last row loaded, and has a parent.
fn inFourOfMore() !*Journey {
    const j = try Journey.start(no_force_push_prompt);
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 60, .commits = four, .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .history });
    return j;
}

test "a commit dropped under the last row loaded or under the first commit lands there" {
    // Under the last row loaded, which has a parent: the reorder names that row, a commit
    // loaded, so the core counts the commits written again exactly, and only loaded ones are.
    const j = try inFourOfMore();
    defer j.destroy();
    try expect(j.state().history.hasMore);
    j.send(.@"commit.drag", .{ .shas = &.{"c3"}, .dropTarget = .{ .commitList = .{ .sha = "a1" } } });
    const below = (try j.request(.@"Op.ReorderCommits")).request.@"Op.ReorderCommits";
    try expectEqualStrings("c3", below.shas[0]);
    try expectEqualStrings("a1", below.before.?);
    try expectEqualStrings("a1", (try j.step(.@"Op.ReorderCommits", .@"Git.Reorder")).before.?);
    const moved: []const t.CommitInfo = &.{
        four[0],
        four[2],
        four[3],
        .{ .sha = "c4", .summary = "More work", .pushed = false, .tags = &.{} },
    };
    try j.finishWith(.@"Op.ReorderCommits", j.status(.{ .ahead = 2, .totalCommits = 60, .commits = moved }));
    try j.expectStack(&.{.HistoryView});
    try expect((try j.shown()).@"error" == null);

    // By the keyboard: the place goes down to under the last row, and no further.
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 60, .commits = four, .changes = no_changes }) });
    j.send(.@"commit.contextMenu", .{ .sha = "d4" });
    j.send(.@"commit.reorder", {});
    for (0..4) |_| {
        try expect(try j.can(.@"reorder.down"));
        j.send(.@"reorder.down", {});
    }
    try expectMoving(j, &.{"d4"}, "a1");
    try expect(!try j.can(.@"reorder.down") and !j.state().history.placeByMoved);
    j.send(.@"reorder.drop", {});
    try expectEqualStrings("a1", (try j.step(.@"Op.ReorderCommits", .@"Git.Reorder")).before.?);
    try j.finishWith(.@"Op.ReorderCommits", j.status(.{ .ahead = 2, .totalCommits = 60, .commits = four }));

    // Under the first commit, the last row of a history loaded whole: it goes to the root.
    const root = try inFour();
    defer root.destroy();
    try expect(!root.state().history.hasMore);
    root.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commitList = .{ .sha = "a1" } } });
    try expectEqualStrings("a1", (try root.step(.@"Op.ReorderCommits", .@"Git.Reorder")).before.?);
    try root.finishWith(.@"Op.ReorderCommits", root.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }));
    try expect((try root.shown()).@"error" == null);
}

test "a reorder that stops at a conflict shows the conflicts it left" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commitList = .{ .sha = "a1" } } });
    _ = try j.request(.@"Op.ReorderCommits");
    const stopped = j.status(.{ .changes = no_changes, .operation = .rebase, .conflicts = journey.app_js_conflicted });
    try j.failWith(.@"Op.ReorderCommits", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, stopped);
    try j.expectStack(&.{ .HistoryView, .ConflictsDialog });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
}

test "commits dropped next to or onto themselves stay where they are" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commit = .{ .sha = "b2" } } });
    try j.expectStack(&.{.HistoryView});
    j.send(.@"commit.drag", .{ .shas = &.{ "b2", "a1" }, .dropTarget = .{ .commitList = .{ .sha = "a1" } } });
    try j.expectStack(&.{.HistoryView});
    try expect((try j.shown()).@"error" == null);

    // A commit dropped on another of those dragged is squashed with the others: two commits.
    j.send(.@"commit.drag", .{ .shas = &.{ "b2", "a1" }, .dropTarget = .{ .commit = .{ .sha = "a1" } } });
    try expectEqualStrings("Squash 2 Commits", (try j.shown()).top().view_model.SquashDialog.title);
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("a1", (try j.request(.@"Op.SquashCommits")).request.@"Op.SquashCommits".onto);
}

test "a squash asks for its message, which starts as GitHub Desktop's and is what the squash makes" {
    const j = try inFour();
    defer j.destroy();
    const described: []const t.CommitInfo = &.{
        .{
            .sha = "d4",
            .summary = "Work",
            .description = "Co-authored-by: Bo <bo@example.com>",
            .pushed = false,
            .tags = &.{},
        },
        four[1],
        .{ .sha = "b2", .summary = "Add app.js", .description = "The app", .pushed = true, .tags = &.{} },
        four[3],
    };
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = described, .changes = no_changes }) });
    // d4 and c3 dropped on b2: three commits, b2's summary, then its description and the others'
    // messages newest first, as the history lists them, and the co-author at the end.
    j.send(.@"commit.drag", .{ .shas = &.{ "c3", "d4" }, .dropTarget = .{ .commit = .{ .sha = "b2" } } });
    try j.expectStack(&.{ .HistoryView, .SquashDialog });
    const model = (try j.shown()).top().view_model.SquashDialog;
    try expectEqualStrings("Squash 3 Commits", model.title);
    try expectEqualStrings("Squash 3 Commits", model.primary);
    const opened = try j.form(.SquashDialog);
    try expect(opened.valid());
    try expectEqualStrings("Add app.js", opened.fields.summary.?);
    try expectEqualStrings(
        "The app\n\nWork\n\nMore work\n\nCo-authored-by: Bo <bo@example.com>",
        opened.fields.description.?,
    );

    // Without a summary it can't be submitted; with one of its own it squashes with it.
    j.edit(.{ .SquashDialog = .{ .summary = " " } });
    try expect(!(try j.form(.SquashDialog)).valid());
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .SquashDialog = .{ .summary = "Add the app", .description = "All of it" } });
    j.send(.@"dialog.submit", {});
    const squash = (try j.request(.@"Op.SquashCommits")).request.@"Op.SquashCommits";
    try expectEqualStrings("b2", squash.onto);
    try expectEqualStrings("Add the app", squash.summary);
    try expectEqualStrings("All of it", squash.description);
    const step = try j.step(.@"Op.SquashCommits", .@"Git.Squash");
    try expectEqualStrings("Add the app", step.summary);
    try j.finishWith(.@"Op.SquashCommits", j.status(.{ .ahead = 2, .totalCommits = 2, .changes = no_changes }));
    try j.expectStack(&.{.HistoryView});

    // Cancelled, nothing is squashed.
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commit = .{ .sha = "b2" } } });
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.HistoryView});
    try expectEqual(0, j.unresolved());
}

/// Four commits none of which is a merge, newest first: each can be written again.
const four: []const t.CommitInfo = &.{
    .{ .sha = "d4", .summary = "Work", .pushed = false, .tags = &.{} },
    .{ .sha = "c3", .summary = "More work", .pushed = false, .tags = &.{} },
    .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{} },
    .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
};

/// A session in the history of `four`, without changes of the working tree, where a rewrite warns
/// of no force push.
fn inFour() !*Journey {
    return inFourWith(no_force_push_prompt);
}

/// A session in the history of `four`, without changes of the working tree, started with `options`.
fn inFourWith(options: journey.Options) !*Journey {
    const j = try Journey.start(options);
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four, .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .history });
    return j;
}

test "a reorder or a squash warns of the force push only where it writes again a commit the upstream holds" {
    // `four`: the upstream lacks d4 and c3, and holds b2 and a1.
    const j = try inFourWith(.{});
    defer j.destroy();
    // Dropped right before c3, d4 writes again c3 and d4: nothing the upstream holds.
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commitList = .{ .sha = "c3" } } });
    _ = try j.request(.@"Op.ReorderCommits");
    try j.finishWith(.@"Op.ReorderCommits", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }));
    // Dropped right before b2, it writes b2 again: the warning first, which names the reorder.
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four, .changes = no_changes }) });
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commitList = .{ .sha = "b2" } } });
    try j.expectStack(&.{ .HistoryView, .ConfirmRebaseForcePushDialog });
    const reorder = (try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.confirmation;
    try expectEqualStrings("Reorder Will Require Force Push", reorder.title);
    try expectEqualStrings("Begin Reorder", reorder.primary);
    try expectEqual(0, j.unresolved());
    // Confirmed, the drop the warning holds is reordered.
    j.send(.@"dialog.submit", {});
    const moved = (try j.request(.@"Op.ReorderCommits")).request.@"Op.ReorderCommits";
    try expectEqualStrings("d4", moved.shas[0]);
    try expectEqualStrings("b2", moved.before.?);
    try j.finishWith(.@"Op.ReorderCommits", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }));
    try j.expectStack(&.{.HistoryView});
    // c3 dragged, the oldest of the commits written again, is held by none: the drop at the
    // newest end warns of nothing; b2 dragged there warns.
    try expect(!j.app.commitsRewriteUpstream(&.{"c3"}));
    try expect(j.app.commitsRewriteUpstream(&.{ "d4", "b2" }));
    try expect(!j.app.dropRewritesUpstream(.{ .commitList = .{} }));
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commitList = .{} } });
    try j.expectStack(&.{ .HistoryView, .ConfirmRebaseForcePushDialog });
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.HistoryView});
    try expectEqual(0, j.unresolved());

    // A squash: of d4 into c3, nothing held; into b2, the warning comes after the message, and
    // confirmed it squashes with the message of the dialog under it.
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four, .changes = no_changes }) });
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commit = .{ .sha = "c3" } } });
    j.send(.@"dialog.submit", {});
    _ = try j.request(.@"Op.SquashCommits");
    try j.finishWith(.@"Op.SquashCommits", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }));
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four, .changes = no_changes }) });
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commit = .{ .sha = "b2" } } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .SquashDialog, .ConfirmRebaseForcePushDialog });
    const squash = (try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.confirmation;
    try expectEqualStrings("Squash Will Require Force Push", squash.title);
    try expectEqualStrings("Begin Squash", squash.primary);
    j.send(.@"dialog.submit", {});
    const squashed = (try j.request(.@"Op.SquashCommits")).request.@"Op.SquashCommits";
    try expectEqualStrings("b2", squashed.onto);
    try expectEqualStrings("Add app.js", squashed.summary);
    try j.finishWith(.@"Op.SquashCommits", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }));
    try j.expectStack(&.{.HistoryView});

    // By the keyboard: a place over b2 warns of nothing, one under it warns; cancelled, the move
    // goes on, and dropped back over b2 it moves with no warning.
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four, .changes = no_changes }) });
    j.send(.@"commit.contextMenu", .{ .sha = "d4" });
    j.send(.@"commit.reorder", {});
    j.send(.@"reorder.down", {});
    j.send(.@"reorder.down", {});
    try expectMoving(j, &.{"d4"}, "c3");
    try expect(!j.state().history.moveRewritesUpstream);
    j.send(.@"reorder.down", {});
    try expectMoving(j, &.{"d4"}, "b2");
    try expect(j.state().history.moveRewritesUpstream);
    j.send(.@"reorder.drop", {});
    try j.expectStack(&.{ .HistoryView, .ConfirmRebaseForcePushDialog });
    j.send(.@"dialog.cancel", {});
    try expect(j.state().history.moving);
    j.send(.@"reorder.up", {});
    j.send(.@"reorder.drop", {});
    try expectEqualStrings("c3", (try j.request(.@"Op.ReorderCommits")).request.@"Op.ReorderCommits".before.?);
    try j.finishWith(.@"Op.ReorderCommits", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }));

    // Diverged from its upstream, any rewrite warns; without an upstream, none does.
    j.notify(.{ .status = j.status(.{ .ahead = 2, .behind = 1, .totalCommits = 4, .commits = four }) });
    try expect(j.app.commitsRewriteUpstream(&.{"d4"}));
    j.notify(.{ .status = j.status(.{ .totalCommits = 4, .commits = four, .published = main_unpublished }) });
    try expect(!j.app.commitsRewriteUpstream(&.{"a1"}));
}

test "a commit's menu edits its message: the dialog opens with it, and saving writes the commit again" {
    const j = try inFourWith(.{});
    defer j.destroy();
    const described: []const t.CommitInfo = &.{
        four[0],
        .{ .sha = "c3", .summary = "More work", .description = "Why", .pushed = false, .tags = &.{} },
        four[2],
        four[3],
    };
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = described, .changes = no_changes }) });
    // Of c3, which the upstream lacks: the dialog holds its message, and saving rewords it.
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    try expect(try j.can(.@"commit.editMessage"));
    j.send(.@"commit.editMessage", {});
    try j.expectStack(&.{ .HistoryView, .EditCommitMessageDialog });
    const model = (try j.shown()).top().view_model.EditCommitMessageDialog;
    try expectEqualStrings("Edit Commit Message", model.title);
    try expectEqualStrings("Save Message", model.primary);
    const opened = try j.form(.EditCommitMessageDialog);
    try expectEqualStrings("More work", opened.fields.summary.?);
    try expectEqualStrings("Why", opened.fields.description.?);
    // Without a summary it can't be saved.
    j.edit(.{ .EditCommitMessageDialog = .{ .summary = " " } });
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .EditCommitMessageDialog = .{ .summary = "Better work", .description = "Because" } });
    j.send(.@"dialog.submit", {});
    const edit = (try j.request(.@"Op.EditCommitMessage")).request.@"Op.EditCommitMessage";
    try expectEqualStrings("c3", edit.sha);
    try expectEqualStrings("Better work", edit.summary);
    try expectEqualStrings("Because", edit.description);
    try expectEqualStrings("Better work", (try j.step(.@"Op.EditCommitMessage", .@"Git.Reword")).summary);
    try expectEqualStrings("Editing the commit message\u{2026}", (try j.busy()).?);
    try j.finishWith(.@"Op.EditCommitMessage", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }));
    try j.expectStack(&.{.HistoryView});

    // Of b2, which the upstream holds: the warning of the force push first, then the edit.
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four, .changes = no_changes }) });
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.editMessage", {});
    j.edit(.{ .EditCommitMessageDialog = .{ .summary = "Add the app" } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .EditCommitMessageDialog, .ConfirmRebaseForcePushDialog });
    const warned = (try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.confirmation;
    try expectEqualStrings("Edit Will Require Force Push", warned.title);
    try expectEqualStrings("Begin Edit", warned.primary);
    j.send(.@"dialog.submit", {});
    const pushed = (try j.request(.@"Op.EditCommitMessage")).request.@"Op.EditCommitMessage";
    try expectEqualStrings("b2", pushed.sha);
    try expectEqualStrings("Add the app", pushed.summary);
    try j.finishWith(.@"Op.EditCommitMessage", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }));
    try j.expectStack(&.{.HistoryView});

    try j.expectSteps(&.{ .@"Git.Reword", .@"Git.Status", .@"Git.Reword", .@"Git.Status" });

    // Cancelled, nothing is written.
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four, .changes = no_changes }) });
    j.send(.@"commit.contextMenu", .{ .sha = "d4" });
    j.send(.@"commit.editMessage", {});
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.HistoryView});
    try j.expectSteps(&.{});

    // While commits are moved, the Commit menu's item is withheld.
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.reorder", {});
    try expect(j.state().history.moving);
    try expectEqualStrings("Finish moving the commits first", (try j.withheld(.@"commit.editMessage")).?.why);
    try expectEqual(0, j.unresolved());
}

test "an older commit's message edited over changes asks to stash them first; HEAD's is amended over them" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    // a1, older than HEAD: the question of the stash, then the stash, the edit and the restore.
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.editMessage", {});
    j.edit(.{ .EditCommitMessageDialog = .{ .summary = "The start" } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .EditCommitMessageDialog, .StashBeforeRebaseDialog });
    const asked = try stashAsked(j);
    try expectEqualStrings("Stash Changes and Edit Message", asked.title);
    j.send(.@"dialog.submit", {});
    const stashed = (try j.request(.@"Op.StashAndEditMessage")).request.@"Op.StashAndEditMessage";
    try expectEqualStrings("a1", stashed.sha);
    try expectEqualStrings("The start", stashed.summary);
    try j.answer(.@"Op.StashAndEditMessage", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try expectEqualStrings("a1", (try j.step(.@"Op.StashAndEditMessage", .@"Git.Reword")).sha);
    try j.answer(.@"Op.StashAndEditMessage", .{ .@"Git.Reword" = {} });
    try j.finishWith(.@"Op.StashAndEditMessage", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Reword", .@"Git.StashPop", .@"Git.Status" });
    try j.expectStack(&.{.HistoryView});

    // b2, HEAD: amended at once, and the changes stay where they are.
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.editMessage", {});
    const explained = (try j.shown()).top().view_model.EditCommitMessageDialog.explanation.?;
    try expect(std.mem.endsWith(u8, explained, ", the last commit, is amended."));
    j.edit(.{ .EditCommitMessageDialog = .{ .summary = "Last" } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("b2", (try j.request(.@"Op.EditCommitMessage")).request.@"Op.EditCommitMessage".sha);
    try j.finishWith(.@"Op.EditCommitMessage", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Reword", .@"Git.Status" });
    try j.expectStack(&.{.HistoryView});
}

test "an older commit's message edited over changes whose restore conflicts shows the changes and their banner" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.editMessage", {});
    j.edit(.{ .EditCommitMessageDialog = .{ .summary = "The start" } });
    j.send(.@"dialog.submit", {});
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndEditMessage", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.answer(.@"Op.StashAndEditMessage", .{ .@"Git.Reword" = {} });
    // The message is written, and the restore leaves conflicts, as a reorder's does (ADR 0248).
    const left = j.status(.{ .operation = .conflictsLeft, .conflicts = journey.app_js_conflicted });
    try j.failWith(.@"Op.StashAndEditMessage", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, left);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Reword", .@"Git.StashPop", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    try j.expectStack(&.{.ChangesView});
    try expect((try j.shown()).top().view_model.ChangesView.banner != null);
}

test "while the last commit is amended, no fixup or squash of a commit is made" {
    const head: t.CommitInfo = .{ .sha = "c3", .summary = "Add notes", .pushed = false, .tags = &.{} };
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = &.{head}, .totalCommits = 1 }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.amend", {});
    try expect(j.state().repo.amending);
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"c3"} });
    try expectEqual(.amending, (try j.withheld(.@"commit.createFixup")).?.reason.canCommitFixup);
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    try expectEqual(.amending, (try j.withheld(.@"commit.createSquash")).?.reason.canCommitFixup);
}

test "a commit's menu commits the changes checked as its fixup or its squash, and Autosquash folds them in" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    // A fixup takes no message: the form keeps what was typed.
    j.edit(.{ .CommitMessageForm = .{ .summary = "Half typed" } });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try expect(try j.can(.@"commit.createFixup"));
    try expectEqualStrings(
        "The branch has no fixup or squash commit to fold in",
        (try j.withheld(.@"history.autosquash")).?.why,
    );
    j.send(.@"commit.createFixup", {});
    const fixup = (try j.request(.@"Op.CommitFixup")).request.@"Op.CommitFixup";
    try expectEqual(t.FixupKind.fixup, fixup.fixup.?.how);
    try expectEqualStrings("a1", fixup.fixup.?.sha);
    try expectEqualStrings("", fixup.summary);
    try expectEqualStrings("app.js", fixup.paths[0]);
    try j.answer(.@"Op.CommitFixup", .{ .@"Git.ResetIndex" = {} });
    try j.answer(.@"Op.CommitFixup", .{ .@"Git.Add" = {} });
    try expectEqualStrings("a1", (try j.step(.@"Op.CommitFixup", .@"Git.Commit")).fixup.?.sha);
    const with_fixup: []const t.CommitInfo = &.{
        .{ .sha = "c3", .summary = "fixup! Initial commit", .pushed = false, .tags = &.{} },
        four[2],
        four[3],
    };
    try j.finishWith(.@"Op.CommitFixup", j.status(.{ .ahead = 1, .totalCommits = 3, .commits = with_fixup }));

    // A squash takes the form's message, kept by the fixup, and clears it.
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.createSquash", {});
    const squash = (try j.request(.@"Op.CommitFixup")).request.@"Op.CommitFixup";
    try expectEqual(t.FixupKind.squash, squash.fixup.?.how);
    try expectEqualStrings("Half typed", squash.summary);
    const with_both: []const t.CommitInfo = &.{
        .{ .sha = "d4", .summary = "squash! Add app.js", .pushed = false, .tags = &.{} },
        with_fixup[0],
        four[2],
        four[3],
    };
    try j.finishWith(.@"Op.CommitFixup", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = with_both }));
    try expectEqualStrings("", j.app.forms.get(.CommitMessageForm).?.summary orelse "");

    // Autosquash folds each into the commit it names, oldest first; the changes left are stashed
    // first.
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = with_both, .changes = no_changes }) });
    j.send(.@"commit.contextMenu", .{ .sha = "d4" });
    try expect(try j.can(.@"history.autosquash"));
    j.send(.@"history.autosquash", {});
    const folds = (try j.request(.@"Op.Autosquash")).request.@"Op.Autosquash".folds;
    try expectEqual(2, folds.len);
    try expectEqualStrings("a1", folds[0].onto);
    try expectEqualStrings("c3", folds[0].commits[0].sha);
    try expectEqual(t.FixupKind.fixup, folds[0].commits[0].how);
    try expectEqualStrings("b2", folds[1].onto);
    try expectEqualStrings("d4", folds[1].commits[0].sha);
    try expectEqual(t.FixupKind.squash, folds[1].commits[0].how);
    try expectEqualStrings("Folding in the fixup commits\u{2026}", (try j.busy()).?);
    try j.finishWith(.@"Op.Autosquash", j.status(.{ .totalCommits = 2, .changes = no_changes }));
    try j.expectSteps(&.{
        .@"Git.ResetIndex", .@"Git.Add",    .@"Git.Commit", .@"Git.Status",
        .@"Git.ResetIndex", .@"Git.Add",    .@"Git.Commit", .@"Git.Status",
        .@"Git.Autosquash", .@"Git.Status",
    });
    try expectEqual(0, j.unresolved());
}

test "a fixup is withheld without changes checked, and Autosquash over changes stashes them first" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.toggleInclude", .{ .path = "app.js" });
    j.send(.@"changes.file.toggleInclude", .{ .path = "notes.txt" });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try expectEqualStrings(
        "Include one or more changed files to commit",
        (try j.withheld(.@"commit.createFixup")).?.why,
    );
    j.notify(.{ .status = j.status(.{ .ahead = 1, .totalCommits = 3, .commits = &.{
        .{ .sha = "c3", .summary = "fixup! Add app.js", .pushed = false, .tags = &.{} },
        four[2],
        four[3],
    } }) });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    // b2 is on the remote: the warning of the force push first, then the stash.
    j.send(.@"history.autosquash", {});
    try j.expectStack(&.{ .HistoryView, .ConfirmRebaseForcePushDialog });
    const warned = (try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.confirmation;
    try expectEqualStrings("Autosquash Will Require Force Push", warned.title);
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    try expectEqualStrings("Stash Changes and Autosquash", (try stashAsked(j)).title);
    j.send(.@"dialog.submit", {});
    const folds = (try j.request(.@"Op.StashAndAutosquash")).request.@"Op.StashAndAutosquash".folds;
    try expectEqualStrings("b2", folds[0].onto);
    try j.answer(.@"Op.StashAndAutosquash", .{ .@"Git.StashPush" = .{ .stashed = true } });
    // A second report of the autosquash comes late, and changes nothing.
    try j.answerTwice(.@"Op.StashAndAutosquash", .{ .@"Git.Autosquash" = {} });
    try j.finishWith(.@"Op.StashAndAutosquash", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Autosquash", .@"Git.StashPop", .@"Git.Status" });
    try j.expectStack(&.{.HistoryView});
}

test "Autosquash of commits not pushed over changes and a stash asks to stash and to overwrite it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 3, .totalCommits = 3, .stash = true, .commits = &.{
        .{ .sha = "c3", .summary = "fixup! Add app.js", .pushed = false, .tags = &.{} },
        .{ .sha = "b2", .summary = "Add app.js", .pushed = false, .tags = &.{} },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = false, .tags = &.{} },
    } }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    // No commit is on the remote: no warning of a force push, the question of the stash at once.
    j.send(.@"history.autosquash", {});
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    j.send(.@"dialog.submit", {});
    // The branch has a stash, which the new one would overwrite.
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog, .ConfirmOverwriteStashDialog });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndAutosquash", .{ .@"Git.StashPush" = .{ .stashed = true } });
    const stopped = j.status(.{
        .changes = no_changes,
        .stash = true,
        .operation = .rebase,
        .conflicts = journey.app_js_conflicted,
    });
    try j.failWith(.@"Op.StashAndAutosquash", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, stopped);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Autosquash", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
}

test "Autosquash with no changes that stops at a conflict shows it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 3, .totalCommits = 3, .changes = no_changes, .commits = &.{
        .{ .sha = "c3", .summary = "fixup! Add app.js", .pushed = false, .tags = &.{} },
        .{ .sha = "b2", .summary = "Add app.js", .pushed = false, .tags = &.{} },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = false, .tags = &.{} },
    } }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"history.autosquash", {});
    _ = try j.step(.@"Op.Autosquash", .@"Git.Autosquash");
    const stopped = j.status(.{ .changes = no_changes, .operation = .rebase, .conflicts = journey.app_js_conflicted });
    try j.failWith(.@"Op.Autosquash", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, stopped);
    try j.expectSteps(&.{ .@"Git.Autosquash", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
}

/// The commits moved by the keyboard and the commit their place is right before, the one of the
/// row above it, as the history's model says them.
fn expectMoving(j: *Journey, shas: []const []const u8, before: ?[]const u8) !void {
    const moving = (try j.modelOf(.HistoryView)).moving orelse return error.TestExpectedMove;
    try expectEqual(shas.len, moving.shas.len);
    for (shas, moving.shas) |wanted, got| try expectEqualStrings(wanted, got);
    if (before) |sha| try expectEqualStrings(sha, moving.place.sha.?) else try expectEqual(null, moving.place.sha);
}

test "the menu of a diff's gutter opens while a commit is moved, and no tag is copied then" {
    const j = try inFour();
    defer j.destroy();
    const status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four, .changes = no_changes });
    const files: []const t.ChangedFile = &.{.{ .path = "app.js", .kind = .new }};
    j.send(.@"commit.select", .{ .shas = &.{"c3"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, status);
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
        .path = "app.js",
        .hunks = &.{.{
            .header = "@@ -0,0 +1 @@",
            .oldStart = 0,
            .oldLines = 0,
            .newStart = 1,
            .newLines = 1,
            .lines = &.{.{ .kind = .added, .newLine = 1, .text = "let app;" }},
        }},
    } }, status);
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.reorder", {});
    try expect(j.state().history.moving);
    j.send(.@"commitDiff.gutter.contextMenu", .{ .sha = "c3", .path = "app.js", .from = 1, .to = 1 });
    try j.expectStack(&.{ .HistoryView, .DiffGutterContextMenu });
    try expect(j.state().history.moving);
    try expectEqualStrings("Finish moving the commits first", (try j.withheld(.@"commit.copyTag")).?.why);
}

test "a commit's menu moves it by the keyboard: the place goes up and down, and a drop moves it there" {
    const j = try inFour();
    defer j.destroy();
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    try expectEqualStrings("Reorder Commit", (try j.modelOf(.CommitContextMenu)).reorder);
    j.send(.@"commit.reorder", {});
    // The history is on top, and the place is where the commit is, just over its row, right
    // before the commit above (docs/adr/index.md#0184).
    try j.expectStack(&.{.HistoryView});
    try expectMoving(j, &.{"c3"}, "d4");
    try expectEqualStrings("Moving: More work", (try j.modelOf(.HistoryView)).moving.?.hint);
    try j.expectSteps(&.{});
    // While it goes on, neither a drag nor a commit's menu is offered.
    try expect(!try j.can(.@"commit.drag") and !try j.can(.@"commit.contextMenu"));
    try expect(try j.can(.@"reorder.drop") and try j.can(.@"reorder.cancel"));
    try expect(try j.can(.@"commit.select"));

    // Up to the newest end, where it stops.
    j.send(.@"reorder.up", {});
    try expectMoving(j, &.{"c3"}, null);
    try expect(!try j.can(.@"reorder.up") and try j.can(.@"reorder.down"));
    // Down to under the last commit that can be written again, where it stops.
    j.send(.@"reorder.down", {});
    j.send(.@"reorder.down", {});
    try expectMoving(j, &.{"c3"}, "c3");
    j.send(.@"reorder.down", {});
    try expectMoving(j, &.{"c3"}, "b2");
    j.send(.@"reorder.down", {});
    try expectMoving(j, &.{"c3"}, "a1");
    try expect(!try j.can(.@"reorder.down") and try j.can(.@"reorder.up"));
    j.send(.@"reorder.up", {});

    // A drop is a drag's drop into the list there, and ends the move.
    j.send(.@"reorder.drop", {});
    const reorder = (try j.request(.@"Op.ReorderCommits")).request.@"Op.ReorderCommits";
    try expectEqualStrings("c3", reorder.shas[0]);
    try expectEqual(1, reorder.shas.len);
    try expectEqualStrings("b2", reorder.before.?);
    try expectEqual(null, (try j.modelOf(.HistoryView)).moving);
    const moved: []const t.CommitInfo = &.{ four[0], four[2], four[1], four[3] };
    try j.finishWith(.@"Op.ReorderCommits", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = moved }));
    try j.expectStack(&.{.HistoryView});
    try expect(!j.state().history.moving and try j.can(.@"commit.drag"));
}

test "the commits selected are moved together by the keyboard, where the menu's is one of them" {
    const j = try inFour();
    defer j.destroy();
    j.send(.@"commit.select", .{ .shas = &.{ "a1", "c3" } });
    // The menu of a commit not selected moves that one.
    j.send(.@"commit.contextMenu", .{ .sha = "d4" });
    try expectEqualStrings("Reorder Commit", (try j.modelOf(.CommitContextMenu)).reorder);
    j.send(.dismiss, {});
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try expectEqualStrings("Reorder 2 Commits\u{2026}", (try j.modelOf(.CommitContextMenu)).reorder);
    j.send(.@"commit.reorder", {});
    // Newest first, the place just over the newest of them.
    try expectMoving(j, &.{ "c3", "a1" }, "d4");
    try expectEqualStrings("Moving 2 commits", (try j.modelOf(.HistoryView)).moving.?.hint);
    j.send(.@"reorder.up", {});
    j.send(.@"reorder.drop", {});
    const reorder = (try j.request(.@"Op.ReorderCommits")).request.@"Op.ReorderCommits";
    try expectEqual(2, reorder.shas.len);
    try expectEqualStrings("c3", reorder.shas[0]);
    try expectEqualStrings("a1", reorder.shas[1]);
    try expectEqual(null, reorder.before); // the newest end
}

test "commits moved by the keyboard and dropped next to themselves stay, and a move is cancelled" {
    const j = try inFour();
    defer j.destroy();
    // The place starts where the commit is: a drop there moves nothing, and ends the move.
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.reorder", {});
    j.send(.@"reorder.drop", {});
    try j.expectSteps(&.{});
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.modelOf(.HistoryView)).moving);
    try j.expectStack(&.{.HistoryView});

    // HEAD at the newest end is where it is.
    j.send(.@"commit.contextMenu", .{ .sha = "d4" });
    j.send(.@"commit.reorder", {});
    try expectMoving(j, &.{"d4"}, null);
    try expect(j.state().history.placeByMoved);
    j.send(.@"reorder.drop", {});
    try j.expectSteps(&.{});
    try expect(!j.state().history.moving);

    // Cancelled, nothing moves.
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.reorder", {});
    j.send(.@"reorder.up", {});
    j.send(.@"reorder.cancel", {});
    try j.expectSteps(&.{});
    try expectEqual(null, (try j.modelOf(.HistoryView)).moving);
    try expect(!try j.can(.@"reorder.drop") and !try j.can(.@"reorder.cancel") and !try j.can(.@"reorder.up"));
}

test "a move by the keyboard ends once the commits listed change, another branch is current or a comparison is shown" {
    const j = try inFour();
    defer j.destroy();
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.reorder", {});
    // The same commits: the move goes on.
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }) });
    try expectMoving(j, &.{"c3"}, "d4");
    // A commit more: it ends.
    const more: []const t.CommitInfo = &.{
        .{ .sha = "e5", .summary = "New", .pushed = false, .tags = &.{} },
        four[0],
        four[1],
        four[2],
        four[3],
    };
    j.notify(.{ .status = j.status(.{ .ahead = 3, .totalCommits = 5, .commits = more }) });
    try expectEqual(null, (try j.modelOf(.HistoryView)).moving);

    // Another branch with the same commits.
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.reorder", {});
    try expect(j.state().history.moving);
    j.notify(.{ .status = j.status(.{ .branch = "topic", .ahead = 3, .totalCommits = 5, .commits = more }) });
    try expect(!j.state().history.moving);

    // A comparison shown; while it is, a commit's menu moves none.
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.reorder", {});
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = listOf(j, &.{"e5"}), .behind = &.{} };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{
        .branch = "topic",
        .ahead = 3,
        .totalCommits = 5,
        .commits = more,
    }));
    try expect(!j.state().history.moving);
    j.send(.@"commit.contextMenu", .{ .sha = "e5" });
    try expect(!try j.can(.@"commit.reorder"));
}

test "a reorder or a squash that would write a merge again is not offered, or fails before git is asked" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    const merged: []const t.CommitInfo = &.{
        .{ .sha = "d4", .summary = "Work", .pushed = false, .tags = &.{} },
        .{ .sha = "c3", .summary = "More work", .pushed = false, .tags = &.{} },
        .{ .sha = "m2", .summary = "Merge feature-x", .pushed = true, .tags = &.{}, .merge = true },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = merged, .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .history });
    const items = (try j.shown()).top().view_model.HistoryView.commits.?.items;
    try expect(items[0].rewritable and items[1].rewritable);
    try expect(!items[2].rewritable and !items[3].rewritable);
    try expect(items[2].merge and !items[1].merge);

    j.send(.@"commit.contextMenu", .{ .sha = "m2" });
    try expect(!try j.can(.@"commit.reorder"));
    j.send(.dismiss, {});
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try expect(!try j.can(.@"commit.reorder"));
    j.send(.dismiss, {});
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    try expect(try j.can(.@"commit.reorder"));
    // Moved by the keyboard, its place stops under the last commit that can be written again,
    // its own row, over the merge's (docs/adr/index.md#0184).
    j.send(.@"commit.reorder", {});
    try expectMoving(j, &.{"c3"}, "d4");
    j.send(.@"reorder.down", {});
    try expectMoving(j, &.{"c3"}, "c3");
    try expect(!try j.can(.@"reorder.down") and try j.can(.@"reorder.up"));
    j.send(.@"reorder.cancel", {});

    // Squashed into the merge, the merge would be written again: its message asked for, it fails
    // over the dialog, which keeps the message.
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commit = .{ .sha = "m2" } } });
    j.send(.@"dialog.submit", {});
    try j.expectSteps(&.{});
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{ .HistoryView, .SquashDialog, .ErrorDialog });
    const failure = (try j.shown()).@"error".?;
    try expectEqual(.@"Git.Failed", failure.name);
    try expectEqualStrings(
        "a merge is among the commits this would write again, and a rebase leaves merges out",
        failure.cause,
    );
    j.send(.@"dialog.cancel", {});
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.HistoryView});

    // So would a commit that is not loaded, older than all those loaded.
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commitList = .{ .sha = "0ld" } } });
    try j.expectStack(&.{ .HistoryView, .ErrorDialog });
    j.send(.@"dialog.cancel", {});
    // And a commit moved that is not loaded, wherever it lands.
    j.send(.@"commit.drag", .{ .shas = &.{"0ld"}, .dropTarget = .{ .commitList = .{ .sha = "d4" } } });
    try j.expectSteps(&.{});
    try j.expectStack(&.{ .HistoryView, .ErrorDialog });
    try expectEqualStrings(
        "a merge is among the commits this would write again, and a rebase leaves merges out",
        (try j.shown()).@"error".?.cause,
    );
    j.send(.@"dialog.cancel", {});

    // Moved under the merge's row, right before the merge, the merge would be written again: the
    // row a drop names is written again too.
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commitList = .{ .sha = "m2" } } });
    try j.expectSteps(&.{});
    try j.expectStack(&.{ .HistoryView, .ErrorDialog });
    j.send(.@"dialog.cancel", {});

    // Moved right before c3, over the merge's row, the commits after the merge are written again,
    // and the merge is not.
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commitList = .{ .sha = "c3" } } });
    try expectEqualStrings("c3", (try j.step(.@"Op.ReorderCommits", .@"Git.Reorder")).before.?);
}

test "a commit dropped on a commit without a sha can't be squashed" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .history });
    // No commit gives the dialog a message to start with; given one, the squash fails before git
    // is asked.
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commit = .{ .sha = "" } } });
    try j.expectStack(&.{ .HistoryView, .SquashDialog });
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .SquashDialog = .{ .summary = "Squashed" } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .SquashDialog, .ErrorDialog });
    try expectEqual(.@"Input.Invalid", (try j.shown()).@"error".?.name);
    try expectEqualStrings("sha must not be empty", (try j.shown()).@"error".?.cause);
    try expectEqual(0, j.unresolved());
}

// ---- a rewrite over changes stashes them first ----
// docs/adr/index.md#0210

/// What the question of the stash on top says.
fn stashAsked(j: *Journey) !t.Confirmation {
    return (try j.shown()).top().view_model.StashBeforeRebaseDialog.confirmation;
}

test "a reorder and a squash dragged over changes ask to stash them first, and restore them after" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    // A reorder: asked, the commits move, and the changes come back.
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commitList = .{ .sha = "a1" } } });
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    try expectEqual(0, j.unresolved());
    var asked = try stashAsked(j);
    try expectEqualStrings("Stash Changes and Reorder", asked.title);
    try expectEqualStrings("Stash Changes and Reorder", asked.primary);
    try expectEqualStrings(
        "Your changes are stashed on main before the reorder, and restored after it. If the reorder stops at a " ++
            "conflict, they stay stashed: restore them from the stashed changes once it is done.",
        asked.message,
    );
    j.send(.@"dialog.submit", {});
    const reorder = try j.request(.@"Op.StashAndReorder");
    try expectEqualStrings("b2", reorder.request.@"Op.StashAndReorder".shas[0]);
    try expectEqualStrings("a1", reorder.request.@"Op.StashAndReorder".before.?);
    try expectEqualStrings("Stashing the changes\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try expectEqualStrings("a1", (try j.step(.@"Op.StashAndReorder", .@"Git.Reorder")).before.?);
    try expectEqualStrings("Reordering the commits\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.Reorder" = {} });
    try expectEqualStrings("Restoring the stashed changes\u{2026}", (try j.busy()).?);
    try j.finishWith(.@"Op.StashAndReorder", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Reorder", .@"Git.StashPop", .@"Git.Status" });
    try j.expectStack(&.{.HistoryView});

    // A squash, its message asked for first; cancelled, the question of the stash goes back to the
    // message, and nothing moves.
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commit = .{ .sha = "a1" } } });
    try j.expectStack(&.{ .HistoryView, .SquashDialog });
    j.edit(.{ .SquashDialog = .{ .summary = "One commit" } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .SquashDialog, .StashBeforeRebaseDialog });
    asked = try stashAsked(j);
    try expectEqualStrings("Stash Changes and Squash", asked.title);
    try expectEqualStrings("Stash Changes and Squash", asked.primary);
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{ .HistoryView, .SquashDialog });
    try expectEqualStrings("One commit", (try j.form(.SquashDialog)).fields.summary.?);
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.HistoryView});
    try j.expectSteps(&.{});

    // Asked again and confirmed, it squashes with the message of the dialog under the question, and
    // stops at a conflict: the restore is not run, and the stash stays.
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commit = .{ .sha = "a1" } } });
    j.edit(.{ .SquashDialog = .{ .summary = "One commit" } });
    j.send(.@"dialog.submit", {});
    j.send(.@"dialog.submit", {});
    const squash = (try j.request(.@"Op.StashAndSquash")).request.@"Op.StashAndSquash";
    try expectEqualStrings("b2", squash.shas[0]);
    try expectEqualStrings("a1", squash.onto);
    try expectEqualStrings("One commit", squash.summary);
    try j.answer(.@"Op.StashAndSquash", .{ .@"Git.StashPush" = .{ .stashed = true } });
    const stopped = j.status(.{
        .changes = no_changes,
        .stash = true,
        .operation = .rebase,
        .conflicts = journey.app_js_conflicted,
    });
    try j.failWith(.@"Op.StashAndSquash", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, stopped);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Squash", .@"Git.Status" });
    // Over the squash dialog, as the conflicts of a rebase from its dialog are over that dialog.
    try j.expectStack(&.{ .HistoryView, .SquashDialog, .ConflictsDialog });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    try expect(j.state().repo.hasStash);
}

test "a reorder over changes whose restore conflicts shows the changes and their banner, and no dialog" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commitList = .{ .sha = "a1" } } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.Reorder" = {} });
    // The reorder is done, and the restore leaves conflicts: the stash is dropped, the question and
    // the history give way to the changes, whose banner opens the conflicts (ADR 0248).
    const left = j.status(.{ .operation = .conflictsLeft, .conflicts = journey.app_js_conflicted });
    try j.failWith(.@"Op.StashAndReorder", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, left);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Reorder", .@"Git.StashPop", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    try j.expectStack(&.{.ChangesView});
    const changes = (try j.shown()).top().view_model.ChangesView;
    try expect(changes.banner != null);
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expectEqual(null, changes.notice);
    try expect(!j.state().repo.hasStash);
}

test "commits moved by the keyboard over changes ask to stash them first, and cancelling ends the move" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.reorder", {});
    j.send(.@"reorder.down", {});
    j.send(.@"reorder.down", {});
    j.send(.@"reorder.drop", {});
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    try expectEqualStrings("Stash Changes and Reorder", (try stashAsked(j)).title);
    try expectMoving(j, &.{"c3"}, "b2"); // the history under the question still shows the move
    // Cancelled: the commits stay where they are, and the move ends.
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.HistoryView});
    try j.expectSteps(&.{});
    try expectEqual(null, (try j.modelOf(.HistoryView)).moving);
    try expect(!j.state().history.moving);

    // Moved again and confirmed: the commits moved, to the place the move left them.
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.reorder", {});
    j.send(.@"reorder.down", {});
    j.send(.@"reorder.down", {});
    j.send(.@"reorder.drop", {});
    j.send(.@"dialog.submit", {});
    const reorder = (try j.request(.@"Op.StashAndReorder")).request.@"Op.StashAndReorder";
    try expectEqual(1, reorder.shas.len);
    try expectEqualStrings("c3", reorder.shas[0]);
    try expectEqualStrings("b2", reorder.before.?);
    try expect(!j.state().history.moving);
    const moved: []const t.CommitInfo = &.{ four[0], four[2], four[1], four[3] };
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.finishWith(.@"Op.StashAndReorder", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = moved }));
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Reorder", .@"Git.StashPop", .@"Git.Status" });
    try j.expectStack(&.{.HistoryView});
}

test "a move by the keyboard over changes where the branch has a stash asks to overwrite it" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = four, .stash = true }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.reorder", {});
    j.send(.@"reorder.down", {});
    j.send(.@"reorder.down", {});
    j.send(.@"reorder.drop", {});
    j.send(.@"dialog.submit", {});
    // The question to stash, then the one to overwrite the branch's stash (ADR 0247); cancelled,
    // the first is asked again, with the move kept.
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog, .ConfirmOverwriteStashDialog });
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    try expectMoving(j, &.{"c3"}, "b2");
    j.send(.@"dialog.submit", {});
    j.send(.@"dialog.submit", {});
    const reorder = (try j.request(.@"Op.StashAndReorder")).request.@"Op.StashAndReorder";
    try expectEqualStrings("c3", reorder.shas[0]);
    try expectEqualStrings("b2", reorder.before.?);
    const moved: []const t.CommitInfo = &.{ four[0], four[2], four[1], four[3] };
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.finishWith(.@"Op.StashAndReorder", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = moved }));
    try j.expectStack(&.{.HistoryView});
}

test "a squash over changes where the branch has a stash asks to overwrite it, then stashes and squashes" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commit = .{ .sha = "a1" } } });
    j.edit(.{ .SquashDialog = .{ .summary = "One commit" } });
    j.send(.@"dialog.submit", {});
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .SquashDialog, .StashBeforeRebaseDialog, .ConfirmOverwriteStashDialog });
    j.send(.@"dialog.submit", {});
    const squash = (try j.request(.@"Op.StashAndSquash")).request.@"Op.StashAndSquash";
    try expectEqualStrings("b2", squash.shas[0]);
    try expectEqualStrings("a1", squash.onto);
    try expectEqualStrings("One commit", squash.summary);
    try j.answer(.@"Op.StashAndSquash", .{ .@"Git.StashPush" = .{ .stashed = true } });
    const squashed: []const t.CommitInfo = &.{.{ .sha = "s1", .summary = "One commit", .pushed = false, .tags = &.{} }};
    const after = j.status(.{ .ahead = 1, .behind = 2, .totalCommits = 1, .commits = squashed });
    try j.finishWith(.@"Op.StashAndSquash", after);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Squash", .@"Git.StashPop", .@"Git.Status" });
    try j.expectStack(&.{.HistoryView});
}

test "the comparison's rebase over changes asks to stash them first, and its merge asks nothing" {
    const j = try Journey.start(no_force_push_prompt);
    defer j.destroy();
    j.send(.@"branch.compare", {});
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = listOf(j, &.{"b2"}), .behind = listOf(j, &.{"f1"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{}));
    // A merge over changes is git's to refuse or not: nothing is asked.
    j.send(.@"compare.merge", {});
    try expectEqual(.merge, (try j.request(.@"Op.Merge")).request.@"Op.Merge".strategy);
    try j.answer(.@"Op.Merge", .{ .@"Git.Merge" = {} });
    try j.answer(.@"Op.Merge", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.Merge", .{ .@"Git.Compare" = compared });
    try j.expectStack(&.{.HistoryView});

    j.send(.@"mergeStrategyMenu.open", {});
    j.send(.@"merge.strategy.select", .{ .strategy = .rebase });
    j.send(.@"compare.merge", {});
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    try expectEqualStrings("Stash Changes and Rebase", (try stashAsked(j)).title);
    j.send(.@"dialog.submit", {});
    // The base is the compared branch.
    try expectEqualStrings("feature-x", (try j.request(.@"Op.StashAndRebase")).request.@"Op.StashAndRebase".branch);
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try expectEqualStrings("feature-x", (try j.step(.@"Op.StashAndRebase", .@"Git.Rebase")).branch);
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.Rebase" = {} });
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPop" = {} });
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.Status" = j.status(.{ .ahead = 2 }) });
    // The comparison is read again after it.
    try expectEqualStrings("feature-x", (try j.step(.@"Op.StashAndRebase", .@"Git.Compare")).branch);
    const rebased: t.Compared = .{ .ahead = listOf(j, &.{ "b3", "f1" }), .behind = &.{} };
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.Compare" = rebased });
    try j.expectRunning(&.{});
    try j.expectStack(&.{.HistoryView});
}

test "a reorder refused once the changes are stashed restores them, and fails with the refusal" {
    // docs/adr/index.md#0218
    const j = try Journey.start(.{});
    defer j.destroy();
    const merged: []const t.CommitInfo = &.{
        .{ .sha = "d4", .summary = "Work", .pushed = false, .tags = &.{} },
        .{ .sha = "c3", .summary = "More work", .pushed = false, .tags = &.{} },
        .{ .sha = "m2", .summary = "Merge feature-x", .pushed = true, .tags = &.{}, .merge = true },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = merged }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commitList = .{ .sha = "c3" } } });
    j.send(.@"dialog.submit", {});
    _ = try j.step(.@"Op.StashAndReorder", .@"Git.StashPush");
    // While the changes are stashed, a read beside the call finds c3 gone from the history: moved
    // right before it, the merge would be written again, and the reorder is refused.
    const without_c3: []const t.CommitInfo = &.{ merged[0], merged[2], merged[3] };
    j.notify(.{ .status = j.status(.{ .ahead = 1, .totalCommits = 3, .commits = without_c3 }) });
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.StashPush" = .{ .stashed = true } });
    const stashed_status = j.status(.{ .ahead = 1, .totalCommits = 3, .commits = without_c3, .changes = no_changes });
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.Status" = stashed_status });
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.StashPop" = {} });
    try j.answer(.@"Op.StashAndReorder", .{
        .@"Git.Status" = j.status(.{ .ahead = 1, .totalCommits = 3, .commits = without_c3 }),
    });
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Status", .@"Git.StashPop", .@"Git.Status" });
    const failure = (try j.shown()).@"error".?;
    try expectEqual(.@"Git.Failed", failure.name);
    try expectEqualStrings(
        "a merge is among the commits this would write again, and a rebase leaves merges out",
        failure.cause,
    );
    try expect(j.state().repo.hasChanges);
}

test "a reorder over changes restores them once it rewrote, whatever the history read beside it says" {
    // docs/adr/index.md#0210
    const j = try Journey.start(.{});
    defer j.destroy();
    const merged: []const t.CommitInfo = &.{
        .{ .sha = "d4", .summary = "Work", .pushed = false, .tags = &.{} },
        .{ .sha = "c3", .summary = "More work", .pushed = false, .tags = &.{} },
        .{ .sha = "m2", .summary = "Merge feature-x", .pushed = true, .tags = &.{}, .merge = true },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = merged }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.drag", .{ .shas = &.{"d4"}, .dropTarget = .{ .commitList = .{ .sha = "c3" } } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.StashPush" = .{ .stashed = true } });
    _ = try j.step(.@"Op.StashAndReorder", .@"Git.Reorder");
    // While the reorder runs, a read beside it finds the history it wrote: c3 is gone, and a
    // reorder of d4 right before it would write the merge again. The pop that restores the changes is no
    // rewrite, and runs.
    const rewritten: []const t.CommitInfo = &.{
        .{ .sha = "c5", .summary = "More work", .pushed = false, .tags = &.{} },
        .{ .sha = "d5", .summary = "Work", .pushed = false, .tags = &.{} },
        merged[2],
        merged[3],
    };
    const after = j.status(.{ .ahead = 2, .totalCommits = 4, .commits = rewritten, .changes = no_changes });
    j.notify(.{ .status = after });
    try j.answer(.@"Op.StashAndReorder", .{ .@"Git.Reorder" = {} });
    _ = try j.step(.@"Op.StashAndReorder", .@"Git.StashPop");
    try j.finishWith(.@"Op.StashAndReorder", j.status(.{ .ahead = 2, .totalCommits = 4, .commits = rewritten }));
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Reorder", .@"Git.StashPop", .@"Git.Status" });
    try expectEqual(null, (try j.shown()).@"error");
    try expect(j.state().repo.hasChanges);
}

test "a cherry-pick over changes is not asked about them" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .branch = .{ .branch = "feature-x" } } });
    try expectEqualStrings("feature-x", (try j.request(.@"Op.CherryPick")).request.@"Op.CherryPick".branch);
    try j.finishWith(.@"Op.CherryPick", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.CherryPick", .@"Git.Status" });

    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.cherryPick", {});
    j.edit(.{ .CherryPickDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("feature-x", (try j.request(.@"Op.CherryPick")).request.@"Op.CherryPick".branch);
}

test "resetting to, checking out and reverting a commit name it by its sha" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .totalCommits = 3, .commits = &.{
        .{ .sha = "c3", .summary = "Work", .pushed = false, .tags = &.{} },
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{} },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    } }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.reset", {});
    try j.expectStack(&.{ .HistoryView, .ConfirmResetToCommitDialog });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("c3", (try j.request(.@"Op.ResetToCommit")).request.@"Op.ResetToCommit".sha);
    // A second report of the reset comes late, and changes nothing.
    try j.answerTwice(.@"Op.ResetToCommit", .{ .@"Git.ResetMixed" = {} });
    try j.finishWith(.@"Op.ResetToCommit", j.status(.{}));
    try j.expectStack(&.{.ChangesView});

    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.revert", {});
    try expectEqualStrings("a1", (try j.request(.@"Op.RevertCommit")).request.@"Op.RevertCommit".sha);
    // A second report of the revert comes late, and changes nothing.
    try j.answerTwice(.@"Op.RevertCommit", .{ .@"Git.Revert" = .{} });
    try j.finishWith(.@"Op.RevertCommit", j.status(.{ .ahead = 1 }));

    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.checkout", {});
    try j.expectStack(&.{ .HistoryView, .ConfirmCheckoutCommitDialog }); // Settings › Prompts asks first
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("a1", (try j.request(.@"Op.CheckoutCommit")).request.@"Op.CheckoutCommit".sha);
}

test "a revert git refuses over changes in its way asks to stash them, then reverts and restores them" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.revert", {});
    try j.answer(.@"Op.RevertCommit", .{ .@"Git.Revert" = .{ .inTheWay = &.{"app.js"} } });
    try j.answer(.@"Op.RevertCommit", .{ .@"Git.Status" = j.status(.{}) });
    try j.expectSteps(&.{ .@"Git.Revert", .@"Git.Status" });
    // The question opens, in the app's words, and git's refusal is never shown.
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    try expectEqual(null, (try j.shown()).@"error");
    const asked = (try j.shown()).top().view_model.StashBeforeRebaseDialog.confirmation;
    try expectEqualStrings("Stash Changes and Revert", asked.title);
    try expectEqualStrings(
        "The revert would overwrite your changes to app.js. Your changes are stashed on main before the revert, " ++
            "and restored after it. If the revert stops at a conflict, they stay stashed: restore them from the " ++
            "stashed changes once it is done.",
        asked.message,
    );
    try expectEqualStrings("Stash Changes and Revert", asked.primary);

    j.send(.@"dialog.submit", {});
    try expectEqualStrings("b2", (try j.request(.@"Op.StashAndRevert")).request.@"Op.StashAndRevert".sha);
    try j.answer(.@"Op.StashAndRevert", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.answer(.@"Op.StashAndRevert", .{ .@"Git.Revert" = .{} });
    _ = try j.step(.@"Op.StashAndRevert", .@"Git.StashPop");
    try j.finishWith(.@"Op.StashAndRevert", j.status(.{ .ahead = 1 }));
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Revert", .@"Git.StashPop", .@"Git.Status" });
    try j.expectStack(&.{.HistoryView});
    try expectEqual(null, (try j.shown()).@"error");
    try expect(j.state().repo.hasChanges);
}

test "a revert refused over changes on a branch with a stash asks to overwrite it, then stashes and reverts" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.revert", {});
    try j.answer(.@"Op.RevertCommit", .{ .@"Git.Revert" = .{ .inTheWay = &.{"app.js"} } });
    try j.answer(.@"Op.RevertCommit", .{ .@"Git.Status" = j.status(.{ .stash = true }) });
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog });
    // The branch has a stash: the stash that would take its place asks first (ADR 0247).
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .HistoryView, .StashBeforeRebaseDialog, .ConfirmOverwriteStashDialog });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("b2", (try j.request(.@"Op.StashAndRevert")).request.@"Op.StashAndRevert".sha);
    try j.answer(.@"Op.StashAndRevert", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.answer(.@"Op.StashAndRevert", .{ .@"Git.Revert" = .{} });
    _ = try j.step(.@"Op.StashAndRevert", .@"Git.StashPop");
    try j.finishWith(.@"Op.StashAndRevert", j.status(.{ .ahead = 1 }));
    try j.expectStack(&.{.HistoryView});
    try expectEqual(null, (try j.shown()).@"error");
}

test "a revert refused again once stashed, or a cherry-pick refused, says why in the app's words" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.revert", {});
    try j.answer(.@"Op.RevertCommit", .{ .@"Git.Revert" = .{ .inTheWay = &.{"app.js"} } });
    try j.answer(.@"Op.RevertCommit", .{ .@"Git.Status" = j.status(.{}) });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndRevert", .{ .@"Git.StashPush" = .{ .stashed = true } });
    // A file came back from outside, in the way again: nothing was reverted, and the stash comes back.
    try j.answer(.@"Op.StashAndRevert", .{ .@"Git.Revert" = .{ .inTheWay = &.{"app.js"} } });
    try j.answer(.@"Op.StashAndRevert", .{ .@"Git.Status" = j.status(.{ .stash = true }) });
    _ = try j.step(.@"Op.StashAndRevert", .@"Git.StashPop");
    try j.answer(.@"Op.StashAndRevert", .{ .@"Git.StashPop" = {} });
    try j.answer(.@"Op.StashAndRevert", .{ .@"Git.Status" = j.status(.{}) });
    const failure = (try j.shown()).@"error".?;
    try expectEqual(.@"Git.Failed", failure.name);
    const why = "The revert would overwrite your changes to app.js. Commit or stash them first.";
    try expectEqualStrings(why, failure.cause);
    const dialog = (try j.shown()).top().view_model.ErrorDialog;
    try expectEqualStrings("Couldn't Revert the Commit", dialog.title);
    try expect(!j.state().repo.hasStash);

    // A cherry-pick git refuses so fails in the same words, and asks nothing.
    j.send(.@"dialog.cancel", {});
    j.send(.@"dialog.cancel", {});
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .branch = .{ .branch = "feature-x" } } });
    try j.answer(.@"Op.CherryPick", .{ .@"Git.CherryPick" = .{ .inTheWay = &.{ "app.js", "notes.txt" } } });
    try j.answer(.@"Op.CherryPick", .{ .@"Git.Status" = j.status(.{}) });
    const refused = (try j.shown()).@"error".?;
    try expectEqual(.@"Git.Failed", refused.name);
    try expectEqualStrings(
        "The cherry-pick would overwrite your changes to app.js and notes.txt. Commit or stash them first.",
        refused.cause,
    );
}

/// Three commits, the newest of which no remote holds and `v1` points at.
fn threeCommits(j: *Journey) t.Status {
    return j.status(.{ .ahead = 1, .totalCommits = 3, .commits = &.{
        .{ .sha = "c3", .summary = "Work", .pushed = false, .tags = &.{"v1"} },
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{} },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    } });
}

/// Selects the commits `shas` in the history, and shows their files.
fn selectCommits(j: *Journey, shas: []const []const u8) !void {
    j.send(.@"commit.select", .{ .shas = shas });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{} }, threeCommits(j));
}

test "Commit › Amend Commit… of a commit a remote holds warns of the force push" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{} }, j.status(.{}));
    j.send(.@"commit.amend", {});
    try j.expectStack(&.{ .HistoryView, .AmendRequiresForcePushDialog });
}

test "the items of the menu bar act on the commit selected, and Reorder on the commits selected" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = threeCommits(j) });
    j.send(.@"area.select", .{ .area = .history });
    const items = [_]M.Action{
        .@"commit.amend",     .@"commit.reset",        .@"commit.checkout",
        .@"commit.reorder",   .@"commit.revert",       .@"commit.cherryPick",
        .@"commit.createTag", .@"commit.createBranch", .@"tag.delete",
        .@"commit.copySha",   .@"commit.copyTag",
    };
    // Nothing is selected: none is offered, and the items are worded all the same, by the model.
    for (items) |action| try expect(!try j.can(action));
    const none = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("Reorder Commit", none.reorder);
    try expectEqualStrings("Update from main", none.chrome.updateFromDefault);

    // HEAD, which no remote holds and a tag points at.
    try selectCommits(j, &.{"c3"});
    var model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("Reorder Commit", model.reorder);
    try expectEqualStrings("Delete Tag v1", model.deleteTag.?);
    const of_c3 = [_]M.Action{
        .@"commit.amend", .@"commit.reset",   .@"commit.reorder",
        .@"tag.delete",   .@"commit.copyTag",
    };
    for (of_c3) |action| try expect(try j.can(action));
    try expect(!try j.can(.@"commit.checkout")); // HEAD
    j.send(.@"commit.copySha", {});
    try expectEqualStrings("c3", (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    j.send(.@"commit.copyTag", {});
    try expectEqualStrings("v1", (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    j.send(.@"commit.reset", {});
    const reset = (try j.shown()).top().view_model.ConfirmResetToCommitDialog.confirmation;
    try expect(std.mem.indexOf(u8, reset.message, "Work") != null);
    j.send(.@"dialog.cancel", {});
    j.send(.@"commit.createTag", {});
    const tag = (try j.shown()).top().view_model.CreateTagDialog;
    try expect(std.mem.indexOf(u8, tag.explanation.?, "Work") != null);
    j.send(.@"dialog.cancel", {});
    j.send(.@"tag.delete", {});
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("v1", (try j.request(.@"Op.DeleteTag")).request.@"Op.DeleteTag".tags[0]);
    try j.finishWith(.@"Op.DeleteTag", threeCommits(j));

    // A commit a remote holds, not HEAD: checked out, not reset to or amended.
    try selectCommits(j, &.{"b2"});
    try expect(!try j.can(.@"commit.amend") and !try j.can(.@"commit.reset") and !try j.can(.@"tag.delete"));
    j.send(.@"commit.revert", {});
    try expectEqualStrings("b2", (try j.request(.@"Op.RevertCommit")).request.@"Op.RevertCommit".sha);
    try j.finishWith(.@"Op.RevertCommit", threeCommits(j));
    j.send(.@"commit.checkout", {});
    try j.expectStack(&.{ .HistoryView, .ConfirmCheckoutCommitDialog });
    const checkout = (try j.shown()).top().view_model.ConfirmCheckoutCommitDialog.confirmation;
    try expect(std.mem.indexOf(u8, checkout.message, "b2") != null);
    j.send(.@"dialog.cancel", {});
    j.send(.@"commit.createBranch", {});
    try j.expectStack(&.{ .HistoryView, .CreateBranchDialog });
    try expectEqualStrings(
        "Your new branch will be based on the commit b2 \u{201c}Add app.js\u{201d}.",
        (try j.shown()).top().view_model.CreateBranchDialog.explanation.?,
    );
    j.send(.@"dialog.cancel", {});
    j.send(.@"commit.cherryPick", {});
    try j.expectStack(&.{ .HistoryView, .CherryPickDialog });
    j.edit(.{ .CherryPickDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    const picked = (try j.request(.@"Op.CherryPick")).request.@"Op.CherryPick";
    try expectEqualStrings("b2", picked.shas[0]);
    try expectEqual(1, picked.shas.len);
    try j.finishWith(.@"Op.CherryPick", threeCommits(j));

    // Several commits: Reorder moves them together, and the items of one commit are not offered.
    try selectCommits(j, &.{ "c3", "b2" });
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("Reorder 2 Commits\u{2026}", model.reorder);
    try expectEqual(null, model.deleteTag);
    for (items) |action| try expect(try j.can(action) == (action == .@"commit.reorder"));
    j.send(.@"commit.reorder", {});
    try expectEqual(2, j.app.moved().?.len);
    // While they are moved, none is offered.
    for (items) |action| try expect(!try j.can(action));
}

/// Who wrote the commits of `authored`: 2026-11-17 13:03 UTC, at +0100.
const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794920580, .offset = 60 };

/// A time, as a runtime has it in milliseconds, a week after Ada wrote her commits: a row says the
/// date of a commit written before it.
const week_after: i64 = (ada.time + std.time.s_per_week) * std.time.ms_per_s;

/// Two commits of Ada's, the newest with a description and a tag.
const authored: []const t.CommitInfo = &.{
    .{
        .sha = "b2c3d4e5f6",
        .summary = "Add app.js",
        .pushed = true,
        .tags = &.{"v1"},
        .author = ada,
        .description = "Why.",
    },
    .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{}, .author = ada },
};

test "the history names its branch, counts its commits and says who wrote each how long ago" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branch = "feature-x", .commits = authored }) });
    // Three hours after Ada wrote them.
    try j.post(.{ .minute = .{ .milliseconds = (ada.time + 3 * std.time.s_per_hour) * std.time.ms_per_s } });
    j.send(.@"area.select", .{ .area = .history });
    const model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("feature-x", j.app.st().branch);
    try expectEqualStrings("2 commits", model.commitsLabel);
    const first = model.commits.?.items[0];
    try expectEqualStrings("Ada Lovelace \u{00b7} 3 hours ago", first.byline.?);
    try expectEqualStrings("AL", first.initials.?);
    try expectEqualStrings("Why.", first.description.?);
    try expect(!first.selected);
    try expectEqual(.noCommitSelected, std.meta.activeTag(model.diff));
    try expectEqual(null, model.files);
    try expectEqual(null, model.commit);
}

test "a commit says whether it is selected, by its sha, as the history changes under it" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    try j.post(.{ .minute = .{ .milliseconds = week_after } });
    j.notify(.{ .status = j.status(.{ .commits = authored }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"a1"} });
    var items = (try j.shown()).top().view_model.HistoryView.commits.?.items;
    try expect(!items[0].selected and items[1].selected); // at once, before the diff arrives
    // A new commit shifts the rows: the selection stays with the commit.
    const newer: t.CommitInfo = .{ .sha = "c9", .summary = "More", .pushed = false, .tags = &.{} };
    const more = [_]t.CommitInfo{newer} ++ authored[0..2].*;
    j.notify(.{ .status = j.status(.{ .commits = &more, .totalCommits = 3, .ahead = 1 }) });
    items = (try j.shown()).top().view_model.HistoryView.commits.?.items;
    try expect(!items[1].selected and items[2].selected);
    const range = j.slice(j.arena.allocator(), .commits, 1, 2, null).?;
    try expect(!range[0].commits.selected and range[1].commits.selected);
    try expectEqualStrings("Ada Lovelace \u{00b7} 2026-11-17 14:03", range[1].commits.byline.?);
    try expectEqualStrings("AL", range[1].commits.initials.?);
}

test "a selected commit shows its details, its files, and the diff of the file picked" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = authored }) });
    try j.post(.{ .minute = .{ .milliseconds = (ada.time + 5 * std.time.s_per_min) * std.time.ms_per_s } });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2c3d4e5f6"} });
    var model = (try j.shown()).top().view_model.HistoryView;
    // The row says how old, the details say when.
    try expectEqualStrings("Ada Lovelace \u{00b7} 5 minutes ago", model.commits.?.items[0].byline.?);
    const details = model.commit.?;
    try expectEqualStrings("b2c3d4e", details.shortSha);
    try expectEqualStrings("Add app.js", details.summary);
    try expectEqualStrings("Why.", details.description.?);
    try expectEqualStrings("Ada Lovelace", details.authorName.?);
    try expectEqualStrings("ada@example.com", details.authorEmail.?);
    try expectEqualStrings("AL", details.initials.?);
    try expectEqualStrings("2026-11-17 14:03 +0100", details.date.?);
    try expectEqualStrings("v1", details.tags[0]);
    try expectEqual(null, model.files); // the files come with the diff of the commit
    try expectEqual(null, model.filesLabel);
    // The call that reads them is in flight, and the diff area says so.
    try expectEqual(.loading, std.meta.activeTag(model.diff));

    const files: []const t.ChangedFile = &.{
        .{ .path = "app.js", .kind = .new },
        .{ .path = "notes.txt", .kind = .modified },
    };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, j.status(.{
        .commits = authored,
    }));
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(2, model.files.?.len);
    try expectEqualStrings("app.js", model.files.?[0].path);
    try expectEqual(.new, model.files.?[0].kind);
    try expect(!model.files.?[0].selected);
    try expectEqualStrings("2 changed files", model.filesLabel.?);
    try expectEqual(.nothingSelected, std.meta.activeTag(model.diff));

    j.send(.@"commitFile.select", .{ .path = "app.js" });
    model = (try j.shown()).top().view_model.HistoryView;
    try expect(model.files.?[0].selected); // at once
    try expectEqual(.loading, std.meta.activeTag(model.diff));
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
        .path = "app.js",
        .hunks = &.{.{
            .header = "@@ -3,0 +4 @@",
            .oldStart = 3,
            .oldLines = 0,
            .newStart = 4,
            .newLines = 1,
            .lines = &.{.{ .kind = .added, .newLine = 4, .text = "let app;" }},
            .growsUp = true,
            .growsDown = true,
        }},
    } }, j.status(.{ .commits = authored }));
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(2, model.files.?.len); // the files of the commit stay
    const diff = switch (model.diff) {
        .lines => |shown| shown,
        else => return error.TestExpectedLines,
    };
    try expectEqualStrings("app.js", diff.path);
    try expectEqualStrings("app.js", diff.name);
    try expectEqual(null, diff.folder);
    try expectEqual(2, diff.lines.total);
    try expectEqualStrings("let app;", diff.lines.items[1].text);
    const rows = j.slice(j.arena.allocator(), .diffLines, 1, 5, null).?;
    try expectEqualStrings("let app;", rows[0].diffLines.text);
    // The history expands the diff of a commit's file, and offers the menu over its text.
    try expectEqual(.{ .up, .down }, .{ diff.lines.items[0].expansion, diff.end.?.expansion });
    try expect(try j.can(.@"diff.expand"));
    try expect(try j.can(.@"diff.text.contextMenu"));

    // The changes view shows the diffs of its own files only, and offers no action of another's
    // (docs/adr/index.md#0102).
    j.send(.@"area.select", .{ .area = .changes });
    try expectEqual(.nothingSelected, std.meta.activeTag((try j.shown()).top().view_model.ChangesView.diff));
    try expectEqual(null, j.slice(j.arena.allocator(), .diffLines, 0, 5, null));
    inline for (.{
        .@"diff.expand",
        .@"diff.line.toggleInclude",
        .@"diff.hunk.toggleInclude",
        .@"diff.gutter.contextMenu",
        .@"diff.text.contextMenu",
        .@"diffSettings.open",
    }) |action| try expect(!try j.can(action));

    // Two commits selected have no details of one, and their files come with their diff.
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{ "b2c3d4e5f6", "a1" } });
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(null, model.commit);
    try expectEqual(null, model.files);
}

test "a description longer than its box has a button that shows it whole, which another commit collapses" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    const other: t.CommitInfo = .{
        .sha = "c3",
        .summary = "More",
        .pushed = true,
        .tags = &.{},
        .description = "Long.",
    };
    const three = [_]t.CommitInfo{other} ++ authored[0..2].*;
    j.notify(.{ .status = j.status(.{ .commits = &three, .totalCommits = 3 }) });
    j.send(.@"area.select", .{ .area = .history });
    // No commit selected has no description to measure.
    try expect(!try j.can(.@"commitDescription.measured"));
    j.send(.@"commit.select", .{ .shas = &.{"b2c3d4e5f6"} });
    // A description that fits its box has no button.
    try expect(try j.can(.@"commitDescription.measured"));
    try expect(!try j.can(.@"commitDescription.toggle"));
    try expectEqual(null, (try j.shown()).top().view_model.HistoryView.commit.?.toggle);

    // The shell measured it longer than its box: the button expands it.
    j.send(.@"commitDescription.measured", .{ .overflows = true });
    var toggle = (try j.shown()).top().view_model.HistoryView.commit.?.toggle.?;
    try expect(!toggle.expanded);
    try expectEqualStrings("Expand", toggle.help);
    try expectEqualStrings("Expand commit description", toggle.label);
    j.send(.@"commitDescription.toggle", {});
    toggle = (try j.shown()).top().view_model.HistoryView.commit.?.toggle.?;
    try expect(toggle.expanded);
    try expectEqualStrings("Collapse", toggle.help);
    try expectEqualStrings("Collapse commit description", toggle.label);
    // The same commit selected again stays expanded.
    j.send(.@"commit.select", .{ .shas = &.{"b2c3d4e5f6"} });
    try expect((try j.shown()).top().view_model.HistoryView.commit.?.toggle.?.expanded);
    j.send(.@"commitDescription.toggle", {});
    try expect(!(try j.shown()).top().view_model.HistoryView.commit.?.toggle.?.expanded);
    j.send(.@"commitDescription.toggle", {});

    // Another commit collapses it, and its own description is measured anew.
    j.send(.@"commit.select", .{ .shas = &.{"c3"} });
    try expectEqual(null, (try j.shown()).top().view_model.HistoryView.commit.?.toggle);
    try expect(!try j.can(.@"commitDescription.toggle"));
    j.send(.@"commit.select", .{ .shas = &.{"b2c3d4e5f6"} });
    try expectEqual(null, (try j.shown()).top().view_model.HistoryView.commit.?.toggle);

    // A commit without a description has none to measure.
    j.send(.@"commit.select", .{ .shas = &.{"a1"} });
    try expect(!try j.can(.@"commitDescription.measured"));
    try expect(!try j.can(.@"commitDescription.toggle"));
}

test "the items of a commit's menu that name its tags are its model's" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    const tagged = [_]t.CommitInfo{
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{ "v1", "stable" } },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .commits = &tagged }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    try expectEqualStrings("Delete Tags v1 and stable", (try j.shown()).top().view_model.CommitContextMenu.deleteTag.?);
    j.send(.dismiss, {});
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try expectEqual(null, (try j.shown()).top().view_model.CommitContextMenu.deleteTag);
}

test "amending and undoing a commit bring back its description too" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = authored, .ahead = 1 }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "b2c3d4e5f6" });
    j.send(.@"commit.amend", {});
    // The upstream lacks HEAD: nothing warns of a force push.
    try j.expectStack(&.{.ChangesView});
    var message = (try j.form(.CommitMessageForm)).fields;
    try expectEqualStrings("Add app.js", message.summary.?);
    try expectEqualStrings("Why.", message.description.?);
    j.send(.@"amend.stop", {});

    j.edit(.{ .CommitMessageForm = .{ .summary = "Fix it", .description = "Because." } });
    j.send(.@"commit.submit", {});
    const made = [_]t.CommitInfo{
        .{ .sha = "c3", .summary = "Fix it", .pushed = false, .tags = &.{}, .description = "Because." },
    } ++ authored[0..2].*;
    try j.finishWith(.@"Op.Commit", j.status(.{ .commits = &made, .totalCommits = 3, .ahead = 1, .changes = &.{} }));
    j.send(.@"commit.undo", {});
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.UndoCommit", j.status(.{ .commits = authored }));
    message = (try j.form(.CommitMessageForm)).fields;
    try expectEqualStrings("Fix it", message.summary.?);
    try expectEqualStrings("Because.", message.description.?);
}

test "the history shows the selection of the commits it lists, counts them, and words the strategies" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.compare", {});
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = listOf(j, &.{"b2"}), .behind = listOf(j, &.{ "f1", "f2" }) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{}));
    // The label counts the commits of the tab shown
    // (docs/adr/index.md#0144).
    var model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("2 commits", model.commitsLabel);

    // Each strategy says what it does with the branches compared
    // (docs/adr/index.md#0142).
    j.send(.@"mergeStrategyMenu.open", {});
    const strategies = (try j.shown()).top().view_model.MergeStrategyMenu.strategies;
    try expectEqualStrings("The commits of feature-x are added to main with a merge commit", strategies[0].description);
    try expectEqualStrings("The commits of feature-x are combined into one commit on main", strategies[1].description);
    try expectEqualStrings("The commits of main are applied again on top of feature-x", strategies[2].description);
    j.send(.dismiss, {});

    j.send(.@"commit.select", .{ .shas = &.{"f1"} });
    const files: t.LoadedDiff = .{ .files = &.{.{ .path = "app.js", .kind = .modified }} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = files }, j.status(.{}));
    try expectEqualStrings("Commit f1", (try j.shown()).top().view_model.HistoryView.commit.?.summary);
    // A file of the one commit picked shows its diff.
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    const hunk: t.DiffHunk = .{
        .header = "@@ -4 +4 @@",
        .oldStart = 4,
        .oldLines = 1,
        .newStart = 4,
        .newLines = 1,
        .lines = &.{},
    };
    const diff: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{hunk} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff }, j.status(.{}));
    try expect(std.meta.activeTag((try j.shown()).top().view_model.HistoryView.diff) != .noCommitSelected);
    // The tab that doesn't list it shows nothing of it, and the one that does shows it again.
    j.send(.@"compare.tab.ahead", {});
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("1 commit", model.commitsLabel);
    try expectEqual(null, model.commit);
    try expectEqual(null, model.files);
    try expectEqual(.noCommitSelected, std.meta.activeTag(model.diff));
    j.send(.@"compare.tab.behind", {});
    try expectEqualStrings("1 changed file", (try j.shown()).top().view_model.HistoryView.filesLabel.?);

    // A merge takes the commit out of the tab: its details don't show after it.
    j.send(.@"compare.merge", {});
    try j.answer(.@"Op.Merge", .{ .@"Git.Merge" = {} });
    try j.answer(.@"Op.Merge", .{ .@"Git.Status" = j.status(.{ .ahead = 2 }) });
    const merged: t.Compared = .{ .ahead = listOf(j, &.{ "b2", "f2", "f1" }), .behind = &.{} };
    try j.answer(.@"Op.Merge", .{ .@"Git.Compare" = merged });
    try j.expectRunning(&.{});
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("0 commits", model.commitsLabel);
    try expectEqual(null, model.commit);
    try expectEqual(null, model.filesLabel);
    try expectEqual(.noCommitSelected, std.meta.activeTag(model.diff));
}

// ---- the history of a branch the sidebar selected ----
// docs/adr/index.md#0215

/// The row of the sidebar's branches whose branch is `branch`.
fn branchRow(model: t.HistoryModel, branch: []const u8) !t.BranchRow {
    for (model.chrome.sidebar.branches) |row| if (row.branch) |name| if (std.mem.eql(u8, name, branch)) return row;
    return error.TestExpectedRow;
}

/// The history of feature-x, which is not checked out, shown with its first page: the commits
/// "f2" and "b2" of 70.
fn showFeature(j: *Journey) !void {
    j.send(.@"branch.show", .{ .branch = "feature-x" });
    const asked = try j.step(.@"Op.ShowBranch", .@"Git.Log");
    try expectEqualStrings("refs/heads/feature-x", asked.from);
    try expectEqual(0, asked.offset);
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{ "f2", "b2" }), .total = 70 } });
    try j.expectSteps(&.{.@"Git.Log"});
}

test "selecting a branch shows its history, read by its full ref, and touches nothing else" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.show", .{ .branch = "feature-x" });
    try j.expectStack(&.{.HistoryView});
    // While its first page loads, the list is empty and says so; the branch's row is selected.
    var model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(null, model.commits);
    try expectEqualStrings("Loading\u{2026}", model.commitsLabel);
    try expectEqualStrings("feature-x", model.title);
    try expect((try branchRow(model, "feature-x")).selected);
    for (model.chrome.sidebar.areas) |area| try expect(!area.selected);
    try expect(j.state().history.showsOther);
    try expectEqualStrings("Check Out feature-x", model.chrome.checkoutSelected);
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{ "f2", "b2" }), .total = 70 } });
    // The page alone: no status is read.
    try j.expectSteps(&.{.@"Git.Log"});
    try expectEqual(0, j.unresolved());
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("f2", model.commits.?.items[0].sha);
    try expectEqualStrings("70 commits", model.commitsLabel);
    try expect(!model.commits.?.items[0].rewritable);
    try expect(j.state().history.hasMore);
    // It pages on from the newest commit of the branch loaded.
    j.send(.@"history.loadMore", {});
    const next = (try j.request(.@"Op.LoadHistory")).request.@"Op.LoadHistory";
    try expectEqualStrings("f2", next.from);
    try expectEqual(2, next.offset);
    const last_page: t.HistoryResult = .{ .commits = listOf(j, &.{"f0"}), .total = 3 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = last_page }, j.status(.{}));
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(3, model.commits.?.loaded);
    try expect(!j.state().history.hasMore);
    // The changes are the working tree's still.
    j.send(.@"area.select", .{ .area = .changes });
    const changes = (try j.shown()).top().view_model.ChangesView;
    try expectEqualStrings("main", j.app.st().branch);
    for (changes.chrome.sidebar.branches) |row| try expect(!row.selected);
}

test "the branch asked for last is shown, and the checked-out one shows HEAD's history" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.show", .{ .branch = "feature-x" });
    // The checked-out branch reads nothing: its history is HEAD's, and its row is selected.
    j.send(.@"branch.show", .{ .branch = "main" });
    try j.expectSteps(&.{.@"Git.Log"});
    // The call for feature-x was replaced: its page, once read, is not handed to the app core.
    const model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("b2", model.commits.?.items[0].sha);
    try expectEqualStrings("main", model.title);
    try expect((try branchRow(model, "main")).selected and !(try branchRow(model, "feature-x")).selected);
    try expect(!j.state().history.showsOther);
    try expect(!try j.can(.@"branch.checkoutSelected"));
    // A branch the status doesn't list is not shown.
    j.send(.@"branch.show", .{ .branch = "gone" });
    try j.expectView(.ErrorDialog);
}

/// The history the window `id` of the last event shows on top.
fn historyIn(j: *const Journey, id: u64) !t.HistoryModel {
    for (j.windows()) |w| if (w.id == id) return w.stack[w.stack.len - 1].view_model.HistoryView;
    return error.TestExpectedWindow;
}

test "a refresh of another window leaves a window's refresh to its end, which shows the branch it read" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    // /r/other opens in a window of its own; the first window shows feature-x.
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/other" }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    const second = j.window.?;
    j.sendIn(first, .@"repositoryList.toggle", {});
    j.sendIn(first, .@"branch.show", .{ .branch = "feature-x" });
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{ "f2", "b2" }), .total = 70 } });
    try expectEqualStrings("f2", (try historyIn(j, first)).commits.?.items[0].sha);
    // The person comes back: the first window's refresh has read the status, and waits for the
    // first page of feature-x.
    j.sendIn(first, .@"app.activated", {});
    const refresh = try j.idOf(.@"Op.RefreshStatus");
    j.resolve(refresh, .{ .result = .{ .@"Git.Status" = j.status(.{}) } });
    try expectEqual(.@"Git.Log", j.rt.request(refresh).?.waitsFor().?);
    // The second window refreshes meanwhile: a call of another repository, which ends the first
    // window's in no way.
    j.sendIn(second, .@"app.activated", {});
    const other = try j.idOf(.@"Op.RefreshStatus");
    try expect(other != refresh);
    try expectEqualStrings("/r/other", (try j.step(.@"Op.RefreshStatus", .@"Git.Status")).worktree);
    try expect(j.rt.request(refresh) != null);
    // The first window's page arrives, and the first window shows it.
    const page: t.HistoryResult = .{ .commits = listOf(j, &.{ "f3", "f2", "b2" }), .total = 71 };
    j.resolve(refresh, .{ .result = .{ .@"Git.Log" = page } });
    const shown = try historyIn(j, first);
    try expectEqualStrings("f3", shown.commits.?.items[0].sha);
    try expectEqualStrings("71 commits", shown.commitsLabel);
    // Its issues last.
    j.resolve(refresh, .{ .result = .{ .@"Git.Issues" = .{} } });
    try expectEqual(null, j.rt.request(refresh));
    // The second window's refresh goes on to its end.
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .repository = "/r/other", .changes = &.{} }) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{} });
    try expectEqual(0, j.unresolved());
}

test "a commit of a branch not checked out offers what leaves the current branch as it is" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = listOf(j, &.{ "b2", "a1" }) }) });
    try showFeature(j);
    // f2 is the branch's own; b2 is HEAD, which both have.
    for ([_][]const u8{ "f2", "b2" }) |sha| {
        j.send(.@"commit.contextMenu", .{ .sha = sha });
        try expect(!try j.can(.@"commit.amend") and !try j.can(.@"commit.reset"));
        try expect(!try j.can(.@"commit.revert") and !try j.can(.@"commit.reorder"));
        try expect(try j.can(.@"commit.cherryPick") and try j.can(.@"commit.createBranch"));
        try expectEqual(std.mem.eql(u8, sha, "f2"), try j.can(.@"commit.checkout"));
        j.send(.dismiss, {});
    }
    // No comparison, and a drag into the list or on a commit moves nothing.
    try expect(!try j.can(.@"compare.branch.select"));
    j.send(.@"commit.drag", .{ .shas = &.{"f2"}, .dropTarget = .{ .commitList = .{ .sha = "b2" } } });
    j.send(.@"commit.drag", .{ .shas = &.{"f2"}, .dropTarget = .{ .commit = .{ .sha = "b2" } } });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.HistoryView});
    // A drag on a branch's row cherry-picks, as in History, but on the row of the branch shown.
    j.send(.@"commit.drag", .{ .shas = &.{"f2"}, .dropTarget = .{ .branch = .{ .branch = "feature-x" } } });
    try expectEqual(0, j.unresolved());
    j.send(.@"commit.drag", .{ .shas = &.{"f2"}, .dropTarget = .{ .branch = .{ .branch = "main" } } });
    try expectEqualStrings("main", (try j.request(.@"Op.CherryPick")).request.@"Op.CherryPick".branch);
}

test "commits dropped on the row of the branch the history lists stay where they are" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .history });
    // History lists the current branch's: a drop on its row does nothing, as in GitHub Desktop.
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .branch = .{ .branch = "main" } } });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.HistoryView});
    // The current branch's row shows what History shows.
    j.send(.@"branch.show", .{ .branch = "main" });
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .branch = .{ .branch = "main" } } });
    try expectEqual(0, j.unresolved());
    // A remote's branch is no local one: a drop on any local branch picks onto it.
    j.send(.@"remoteBranch.show", .{ .remote = "origin", .branch = "main" });
    _ = try j.step(.@"Op.ShowBranch", .@"Git.Log");
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{"b2"}), .total = 2 } });
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .branch = .{ .branch = "main" } } });
    try expectEqualStrings("main", (try j.request(.@"Op.CherryPick")).request.@"Op.CherryPick".branch);
}

test "the cherry-pick dialog lists every branch but the one the history shows, the current one first" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{ "feature-x", "main", "other" } }) });
    try showFeature(j);
    j.send(.@"commit.contextMenu", .{ .sha = "f2" });
    j.send(.@"commit.cherryPick", {});
    const listed_ones = (try j.shown()).top().view_model.CherryPickDialog.branches;
    try expectEqual(2, listed_ones.len);
    try expectEqualStrings("main", listed_ones[0]);
    try expectEqualStrings("other", listed_ones[1]);
    j.edit(.{ .CherryPickDialog = .{ .branch = "feature-x" } });
    try expectEqualStrings("Already on feature-x", (try j.form(.CherryPickDialog)).errors.branch.?);
    j.edit(.{ .CherryPickDialog = .{ .branch = "main" } });
    try expect((try j.form(.CherryPickDialog)).valid());
}

test "the branch shown is checked out by the menu bar over the menu of a changed file too" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    try showFeature(j);
    j.send(.@"area.select", .{ .area = .changes });
    j.notify(.{ .status = j.status(.{}) });
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    try j.expectView(.ChangedFileContextMenu);
    try expect(try j.can(.@"branch.checkoutSelected"));
    j.send(.@"branch.checkoutSelected", {});
    try expect((try j.top()).view != .ChangedFileContextMenu);
}

test "a branch shown is checked out by the menu bar, follows a switch away, a rename and a deletion" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    try showFeature(j);
    // Branch › Check Out checks out the branch shown.
    try expect(try j.can(.@"branch.checkoutSelected"));
    j.send(.@"branch.checkoutSelected", {});
    try expectEqualStrings("feature-x", (try j.request(.@"Op.CheckoutBranch")).request.@"Op.CheckoutBranch".branch);
    try j.finishWith(.@"Op.CheckoutBranch", j.status(.{ .branch = "feature-x", .changes = no_changes }));
    // Checked out, it stays selected, and its history is HEAD's: no page is read.
    try j.expectSteps(&.{ .@"Git.Switch", .@"Git.Status" });
    var model = (try j.shown()).top().view_model.HistoryView;
    try expect((try branchRow(model, "feature-x")).selected);
    try expect(!j.state().history.showsOther);
    // Switched away from, its first page is read again after the status.
    j.send(.@"branch.checkout", .{ .branch = "main" });
    _ = try j.step(.@"Op.CheckoutBranch", .@"Git.Switch");
    try j.answer(.@"Op.CheckoutBranch", .{ .@"Git.Switch" = {} });
    try j.answer(.@"Op.CheckoutBranch", .{ .@"Git.Status" = j.status(.{ .changes = no_changes }) });
    const again = try j.step(.@"Op.CheckoutBranch", .@"Git.Log");
    try expectEqualStrings("refs/heads/feature-x", again.from);
    try j.answer(.@"Op.CheckoutBranch", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{"f3"}), .total = 1 } });
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("f3", model.commits.?.items[0].sha);
    // Renamed, it is shown by its new name.
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.rename.open", {});
    j.edit(.{ .RenameBranchDialog = .{ .name = "feature-y" } });
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.RenameBranch", j.status(.{ .branches = &.{ "main", "feature-y" }, .changes = no_changes }));
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("feature-y", model.title);
    try expect((try branchRow(model, "feature-y")).selected);
    try expectEqualStrings("f3", model.commits.?.items[0].sha);
    // Deleted, History is selected.
    j.notify(.{ .status = j.status(.{ .branches = &.{"main"}, .changes = no_changes }) });
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("main", model.title);
    try expect(!j.state().history.showsOther);
    for (model.chrome.sidebar.areas) |area| try expectEqual(area.area == .history, area.selected);
    try expectEqualStrings("Check Out Branch", model.chrome.checkoutSelected);
    try expect(!try j.can(.@"branch.checkoutSelected"));
}

test "another branch renamed leaves the branch shown as it is" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    try showFeature(j);
    j.send(.@"branch.contextMenu", .{ .branch = "main" });
    j.send(.@"branch.rename.open", {});
    j.edit(.{ .RenameBranchDialog = .{ .name = "trunk" } });
    j.send(.@"dialog.submit", {});
    const renamed = j.status(.{ .branch = "trunk", .branches = &.{ "trunk", "feature-x" }, .changes = no_changes });
    try j.finishWith(.@"Op.RenameBranch", renamed);
    const model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("feature-x", model.title);
    try expect((try branchRow(model, "feature-x")).selected);
    try expect(!(try branchRow(model, "trunk")).selected);
    try expect(j.state().history.showsOther);
}

test "History, and Compare to Branch, go back from a branch shown to the history checked out" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try showFeature(j);
    try expect(!try j.can(.@"compare.branch.select"));
    // History from the sidebar: no branch is shown, and nothing is read
    // (docs/adr/index.md#0222).
    j.send(.@"area.select", .{ .area = .history });
    try j.expectSteps(&.{});
    try j.expectStack(&.{.HistoryView});
    var model = (try j.shown()).top().view_model.HistoryView;
    for (model.chrome.sidebar.areas) |area| try expectEqual(area.area == .history, area.selected);
    for (model.chrome.sidebar.branches) |row| try expect(!row.selected);
    try expectEqualStrings("main", model.title);
    try expectEqualStrings("b2", model.commits.?.items[0].sha);
    try expect(!j.state().history.showsBranch and try j.can(.@"compare.branch.select"));
    // Selected again, History stays as it is.
    j.send(.@"area.select", .{ .area = .history });
    try j.expectStack(&.{.HistoryView});
    // The branch checked out shown counts as a branch: History goes back from it too.
    j.send(.@"branch.show", .{ .branch = "main" });
    try expect(j.state().history.showsBranch and !j.state().history.showsOther);
    j.send(.@"area.select", .{ .area = .history });
    try expect(!j.state().history.showsBranch);
    // Branch › Compare to Branch, from the changes, with a branch shown.
    try showFeature(j);
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"branch.compare", {});
    try j.expectStack(&.{ .HistoryView, .CompareListFoldout });
    j.send(.dismiss, {});
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("main", model.title);
    try expect(!j.state().history.showsBranch and try j.can(.@"compare.branch.select"));
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    try expectEqualStrings("feature-x", (try j.step(.@"Op.LoadCompare", .@"Git.Compare")).branch);
    const compared: t.Compared = .{ .ahead = &.{}, .behind = listOf(j, &.{"f1"}) };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{}));
    try expect(j.state().history.comparing);
    // A branch shown ends the comparison, the one checked out too, whose history is HEAD's.
    j.send(.@"branch.show", .{ .branch = "main" });
    try expect(j.state().history.showsBranch and !j.state().history.comparing);
    j.send(.@"area.select", .{ .area = .history });
    try expect(!j.state().history.comparing);
}

test "a row's menu checks out its branch, and another repository opens with History" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    try expect(try j.can(.@"branch.checkoutSelected"));
    j.send(.@"branch.checkoutSelected", {});
    try expectEqualStrings("feature-x", (try j.request(.@"Op.CheckoutBranch")).request.@"Op.CheckoutBranch".branch);
    try j.finishWith(.@"Op.CheckoutBranch", j.status(.{ .branch = "feature-x", .changes = no_changes }));
    j.send(.@"branch.show", .{ .branch = "main" });
    try expect(j.state().history.showsOther);
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other" }));
    try expectEqual(null, j.app.shownBranch());
}

// ---- the history of a remote's branch ----

/// origin's `topic`, which no local branch tracks, beside the branches every status has.
const with_topic: []const t.RemoteBranchInfo = &.{
    .{ .remote = "origin", .branch = "feature-x", .trackedBy = "feature-x" },
    .{ .remote = "origin", .branch = "main", .head = true, .trackedBy = "main" },
    .{ .remote = "origin", .branch = "topic" },
};

/// The row of the sidebar's remote branches of `remote`'s `branch`.
fn remoteRow(model: t.HistoryModel, remote: []const u8, branch: []const u8) !t.BranchRow {
    for (model.chrome.sidebar.remoteBranches) |row| if (row.branch) |name| {
        if (std.mem.eql(u8, name, branch) and std.mem.eql(u8, row.remote.?, remote)) return row;
    };
    return error.TestExpectedRow;
}

/// The history of origin's `topic` shown with its first page: "t1" and "b2" of 3.
fn showTopic(j: *Journey) !void {
    j.send(.@"remoteBranch.show", .{ .remote = "origin", .branch = "topic" });
    const asked = try j.step(.@"Op.ShowBranch", .@"Git.Log");
    try expectEqualStrings("refs/remotes/origin/topic", asked.from);
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{ "t1", "b2" }), .total = 3 } });
}

test "selecting a remote's branch shows its history, read by refs/remotes, and pages on" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remoteBranches = with_topic }) });
    j.send(.@"remoteBranch.show", .{ .remote = "origin", .branch = "topic" });
    try j.expectStack(&.{.HistoryView});
    var model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(null, model.commits);
    try expectEqualStrings("origin/topic", model.title);
    try expectEqualStrings("Check Out origin/topic", model.chrome.checkoutSelected);
    try expect((try remoteRow(model, "origin", "topic")).selected);
    for (model.chrome.sidebar.branches) |row| try expect(!row.selected);
    for (model.chrome.sidebar.areas) |area| try expect(!area.selected);
    try expect(j.state().history.showsOther and j.state().history.showsBranch);
    try expect(try j.can(.@"branch.checkoutSelected"));
    const asked = try j.step(.@"Op.ShowBranch", .@"Git.Log");
    try expectEqualStrings("refs/remotes/origin/topic", asked.from);
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{ "t1", "b2" }), .total = 3 } });
    try j.expectSteps(&.{.@"Git.Log"});
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("t1", model.commits.?.items[0].sha);
    j.send(.@"history.loadMore", {});
    const next = (try j.request(.@"Op.LoadHistory")).request.@"Op.LoadHistory";
    try expectEqualStrings("t1", next.from);
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{"a1"}), .total = 3 } }, j.status(.{
        .remoteBranches = with_topic,
    }));
    try expectEqual(3, (try j.shown()).top().view_model.HistoryView.commits.?.loaded);

    // The remote's branch the current one tracks is read too: it is no local branch.
    j.send(.@"remoteBranch.show", .{ .remote = "origin", .branch = "main" });
    try expectEqualStrings("refs/remotes/origin/main", (try j.step(.@"Op.ShowBranch", .@"Git.Log")).from);
    // A local branch asked for last replaces it: its page, once read, is not shown.
    j.send(.@"branch.show", .{ .branch = "main" });
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("main", model.title);
    try expect(!j.state().history.showsOther);
    for (model.chrome.sidebar.remoteBranches) |row| try expect(!row.selected);
    // A remote's branch the status doesn't list is not shown.
    j.send(.@"remoteBranch.show", .{ .remote = "origin", .branch = "gone" });
    try j.expectView(.ErrorDialog);
}

test "a branch's history pages on from a first page of one commit" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remoteBranches = with_topic }) });
    j.send(.@"remoteBranch.show", .{ .remote = "origin", .branch = "topic" });
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{"t1"}), .total = 3 } });
    j.send(.@"history.loadMore", {});
    const next = (try j.request(.@"Op.LoadHistory")).request.@"Op.LoadHistory";
    try expectEqualStrings("t1", next.from);
    try expectEqual(1, next.offset);
    const rest: t.HistoryResult = .{ .commits = listOf(j, &.{ "b2", "a1" }), .total = 3 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = rest }, j.status(.{ .remoteBranches = with_topic }));
    // The second page follows the first.
    const model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(3, model.commits.?.loaded);
    try expectEqualStrings("t1", model.commits.?.items[0].sha);
    try expectEqualStrings("a1", model.commits.?.items[2].sha);
}

test "a branch shown is read again with every commit loaded of it, whose tags follow" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remoteBranches = with_topic }) });
    j.send(.@"remoteBranch.show", .{ .remote = "origin", .branch = "topic" });
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = commits(j, 70, 21), .total = 70 } });
    j.send(.@"history.loadMore", {});
    const rest: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = rest }, j.status(.{ .remoteBranches = with_topic }));
    j.send(.@"remote.fetch", {});
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.SyncIssues" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.Status" = j.status(.{ .remoteBranches = with_topic }) });
    const asked = try j.step(.@"Op.Fetch", .@"Git.Log");
    try expectEqual(.{ 0, 70 }, .{ asked.offset, asked.limit });
    const a = j.arena.allocator();
    const read = a.dupe(t.CommitInfo, commits(j, 70, 1)) catch @panic("out of memory");
    read[60].tags = &.{"v2"};
    try j.answer(.@"Op.Fetch", .{ .@"Git.Log" = .{ .commits = read, .total = 70 } });
    const row = j.slice(a, .commits, 60, 1, null).?[0].commits;
    try expectEqualStrings("c10", row.sha);
    try expectEqualDeep(@as([]const []const u8, &.{"v2"}), row.tags);
}

test "a remote's branch shown is read again after a fetch, and pruned, History is selected" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remoteBranches = with_topic }) });
    try showTopic(j);
    j.send(.@"remote.fetch", {});
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.SyncIssues" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.Status" = j.status(.{ .remoteBranches = with_topic }) });
    try expectEqualStrings("refs/remotes/origin/topic", (try j.step(.@"Op.Fetch", .@"Git.Log")).from);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Log" = .{ .commits = listOf(j, &.{ "t2", "t1", "b2" }), .total = 4 } });
    var model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("t2", model.commits.?.items[0].sha);
    // A fetch that prunes it, or a change from outside: History is selected.
    j.notify(.{ .status = j.status(.{}) });
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("main", model.title);
    try expect(!j.state().history.showsBranch);
    for (model.chrome.sidebar.areas) |area| try expectEqual(area.area == .history, area.selected);
}

test "a branch shown that can't be read again after a fetch leaves the fetch done, and its history as it was" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remoteBranches = with_topic }) });
    try showTopic(j);
    const before = (try j.modelOf(.HistoryView)).commits.?.items.len;
    j.send(.@"remote.fetch", {});
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.SyncIssues" = .{} });
    try j.answer(.@"Op.Fetch", .{ .@"Git.Status" = j.status(.{ .remoteBranches = with_topic }) });
    _ = try j.step(.@"Op.Fetch", .@"Git.Log");
    try j.fail(.@"Op.Fetch", .{ .name = .@"Git.Failed", .cause = "fatal: bad object" });
    try j.answer(.@"Op.Fetch", .{ .@"Git.Issues" = .{} });
    try j.expectRunning(&.{});
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(null, j.app.notice.get());
    const model = try j.modelOf(.HistoryView);
    try expectEqualStrings("origin/topic", model.title);
    try expectEqual(before, model.commits.?.items.len);
}

test "a commit of a remote's branch offers what leaves the current branch, and picks onto any local branch" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remoteBranches = with_topic }) });
    try showTopic(j);
    // b2 is HEAD, which the remote's branch has too.
    for ([_][]const u8{ "t1", "b2" }) |sha| {
        j.send(.@"commit.contextMenu", .{ .sha = sha });
        try expect(!try j.can(.@"commit.amend") and !try j.can(.@"commit.reset"));
        try expect(!try j.can(.@"commit.revert") and !try j.can(.@"commit.reorder"));
        try expect(try j.can(.@"commit.cherryPick") and try j.can(.@"commit.createBranch"));
        j.send(.dismiss, {});
    }
    try expect(!try j.can(.@"compare.branch.select"));
    // The cherry-pick dialog lists every local branch, the current one first.
    j.send(.@"commit.contextMenu", .{ .sha = "t1" });
    j.send(.@"commit.cherryPick", {});
    const listed_ones = (try j.shown()).top().view_model.CherryPickDialog.branches;
    try expectEqual(2, listed_ones.len);
    try expectEqualStrings("main", listed_ones[0]);
    try expectEqualStrings("feature-x", listed_ones[1]);
    j.edit(.{ .CherryPickDialog = .{ .branch = "main" } });
    try expect((try j.form(.CherryPickDialog)).valid());
}

/// Where HEAD was: a commit undone, which no branch holds any more, and the commit before it.
const moved_head: t.Reflog = .{ .entries = &.{
    .{
        .commit = .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
        .subject = "reset: moving to HEAD~1",
        .time = 1794839400,
    },
    .{
        .commit = .{ .sha = "lost", .summary = "Fix the parser", .pushed = false, .tags = &.{} },
        .subject = "commit: Fix the parser",
        .time = 1794839300,
    },
} };

test "the reflog lists where HEAD was, and an entry selected shows its commit and what moved HEAD there" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .reflog });
    try j.expectStack(&.{.ReflogView});
    try expectEqualStrings("Loading\u{2026}", (try j.modelOf(.ReflogView)).count);
    try expectEqual(null, (try j.modelOf(.ReflogView)).rows);
    try j.expectRunning(&.{.@"Op.ShowReflog"});
    try j.answer(.@"Op.ShowReflog", .{ .@"Git.Reflog" = moved_head });
    try expectEqual(0, j.unresolved());

    var model = try j.modelOf(.ReflogView);
    try expectEqualStrings("2 entries", model.count);
    try expectEqual(2, model.rows.?.len);
    try expectEqualStrings("commit: Fix the parser", model.rows.?[1].subject);
    try expectEqual(null, model.commit);
    try expectEqualStrings("No entry selected", model.placeholder);

    j.send(.@"reflog.entry.select", .{ .entry = 1 });
    model = try j.modelOf(.ReflogView);
    try expect(model.rows.?[1].selected and !model.rows.?[0].selected);
    try expectEqualStrings("lost", model.commit.?.sha);
    try expect(std.mem.startsWith(u8, model.moved.?, "commit: Fix the parser"));
    // Its commit's files are read with its diff, as a commit of the history's are.
    try expectEqual(null, model.files);
    const asked = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff";
    try expectEqualStrings("lost", asked.extent.plain.commits.shas[0]);
    const clean = j.status(.{ .changes = no_changes });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, clean);
    model = try j.modelOf(.ReflogView);
    try expectEqual(journey.app_js_modified.len, model.files.?.len);
    try expectEqualStrings("app.js", model.files.?[0].path);
    try expect(std.mem.endsWith(u8, model.filesLabel.?, "changed file"));
    try expectEqual(.nothingSelected, std.meta.activeTag(model.diff));
    // A file picked shows its diff, of the entry's commit.
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    const file = (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff".extent.plain.commit;
    try expectEqualStrings("app.js", file.path);
    try expectEqualStrings("lost", file.shas[0]);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
        .path = "app.js",
        .hunks = &.{.{
            .header = "@@ -4 +4 @@",
            .oldStart = 4,
            .oldLines = 1,
            .newStart = 4,
            .newLines = 1,
            .lines = &.{},
        }},
    } }, clean);
    model = try j.modelOf(.ReflogView);
    try expect(model.files.?[0].selected);
    try expectEqual(.lines, std.meta.activeTag(model.diff));
    try expectEqualStrings("lost", model.commit.?.sha);
    // An entry the reflog doesn't hold is refused, as a file the history doesn't list is: the
    // one selected stays.
    j.send(.@"reflog.entry.select", .{ .entry = 2 });
    try expectEqualStrings("the reflog has no such entry", (try j.shown()).@"error".?.cause);
    j.send(.@"dialog.cancel", {});
    try expectEqualStrings("lost", (try j.modelOf(.ReflogView)).commit.?.sha);

    // A commit selected in the history is the window's selection: the entry is so no more.
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"a1"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, clean);
    j.send(.@"area.select", .{ .area = .reflog });
    try j.answer(.@"Op.ShowReflog", .{ .@"Git.Reflog" = moved_head });
    model = try j.modelOf(.ReflogView);
    try expectEqual(null, model.commit);
    try expectEqual(null, model.files);
    j.send(.@"reflog.entry.select", .{ .entry = 1 });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, clean);
    try expectEqualStrings("lost", (try j.modelOf(.ReflogView)).commit.?.sha);

    // A refresh reads it again, and the entry selected stays selected where it is still listed.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .changes = no_changes }) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Reflog" = moved_head });
    // The issues follow, last.
    try j.finishWith(.@"Op.RefreshStatus", j.status(.{ .changes = no_changes }));
    try expectEqual(0, j.unresolved());
    try expectEqualStrings("lost", (try j.modelOf(.ReflogView)).commit.?.sha);
}

test "the files of an entry's commit are listed in the Reflog, and not in a history that lacks it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const clean = j.status(.{ .changes = no_changes });
    j.notify(.{ .status = clean });
    j.send(.@"area.select", .{ .area = .reflog });
    try j.answer(.@"Op.ShowReflog", .{ .@"Git.Reflog" = moved_head });
    j.send(.@"reflog.entry.select", .{ .entry = 1 });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, clean);
    try expectEqual(1, (try j.modelOf(.ReflogView)).files.?.len);
    // The history of HEAD lists no commit `lost`, nor its files: a file of it has no menu.
    j.send(.@"area.select", .{ .area = .history });
    try j.expectStack(&.{.HistoryView});
    try expectEqual(null, (try j.modelOf(.HistoryView)).files);
    j.send(.@"commitFile.contextMenu", .{ .path = "app.js" });
    try j.expectStack(&.{.HistoryView});
}

test "a commit made while the reflog was read reads it again, and one before it was read reads none" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // Committed before the reflog is read: no reflog is read after it.
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js" } });
    j.asked.clearRetainingCapacity();
    j.send(.@"commit.submit", {});
    try j.finishWith(.@"Op.Commit", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.ResetIndex", .@"Git.Add", .@"Git.Commit", .@"Git.Status" });

    j.send(.@"area.select", .{ .area = .reflog });
    try j.answer(.@"Op.ShowReflog", .{ .@"Git.Reflog" = moved_head });
    j.send(.@"area.select", .{ .area = .changes });
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update notes" } });
    j.send(.@"commit.submit", {});
    _ = try j.step(.@"Op.Commit", .@"Git.ResetIndex");
    j.asked.clearRetainingCapacity();
    try j.answer(.@"Op.Commit", .{ .@"Git.ResetIndex" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Add" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Commit" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Status" = j.status(.{ .changes = no_changes }) });
    // The reflog read again holds the commit as its newest entry.
    const committed: t.Reflog = .{ .entries = &.{ .{
        .commit = .{ .sha = "c3", .summary = "Update notes", .pushed = false, .tags = &.{} },
        .subject = "commit: Update notes",
        .time = 1794839500,
    }, moved_head.entries[0], moved_head.entries[1] } };
    try j.answer(.@"Op.Commit", .{ .@"Git.Reflog" = committed });
    try j.expectSteps(&.{ .@"Git.Add", .@"Git.Commit", .@"Git.Status", .@"Git.Reflog" });
    try expectEqual(0, j.unresolved());
    j.send(.@"area.select", .{ .area = .reflog });
    try expectEqualStrings("3 entries", (try j.modelOf(.ReflogView)).count);
}

/// Whether the sidebar of the main view on top lists the area `area`.
fn sidebarLists(j: *Journey, area: t.Area) !bool {
    const top = (try j.top()).view_model;
    const chrome = switch (top) {
        inline .ChangesView, .HistoryView, .ReflogView => |model| model.chrome,
        else => return error.TestExpectedView,
    };
    for (chrome.sidebar.areas) |item| if (item.area == area) return true;
    return false;
}

/// Whether the sidebar of the main view shown checks View › Show Reflog in Sidebar.
fn reflogChecked(j: *Journey) !bool {
    const chrome = switch ((try j.top()).view_model) {
        inline .ChangesView, .HistoryView, .ReflogView => |model| model.chrome,
        else => return error.TestExpectedView,
    };
    for (chrome.sidebar.sections) |item| if (item.section == .reflog) return item.shown;
    return error.TestExpectedSection;
}

/// View › Show Reflog in Sidebar is chosen, which shows the Reflog at once where it was hidden and
/// hides it where it was shown, and the settings are saved with it.
fn showReflog(j: *Journey, shown: bool) !void {
    try expectEqual(!shown, try reflogChecked(j));
    j.send(.@"sidebar.reflog.toggle", {});
    try expectEqual(shown, j.state().settings.showReflog);
    const saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings".settings.?;
    try expectEqual(shown, saved.showReflog);
    try expect(saved.showIssues and saved.showMilestones);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(shown, j.state().settings.showReflog);
    try expectEqual(shown, try reflogChecked(j));
}

test "View hides the Reflog: the sidebar lists it no more, and a window on it shows the History" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    try expectEqualStrings("Show Reflog in Sidebar", t.SidebarSection.reflog.text());
    try expect(try sidebarLists(j, .reflog));
    try expect(try reflogChecked(j));
    j.send(.@"area.select", .{ .area = .reflog });
    try j.answer(.@"Op.ShowReflog", .{ .@"Git.Reflog" = moved_head });
    try j.expectStack(&.{.ReflogView});

    try showReflog(j, false);
    try j.expectStack(&.{.HistoryView});
    try expect(!try sidebarLists(j, .reflog));
    try expect(try sidebarLists(j, .history));

    // Shown again, the row is back, and selects it.
    try showReflog(j, true);
    try j.expectStack(&.{.HistoryView});
    try expect(try sidebarLists(j, .reflog));
    j.send(.@"area.select", .{ .area = .reflog });
    try j.answer(.@"Op.ShowReflog", .{ .@"Git.Reflog" = moved_head });
    try j.expectStack(&.{.ReflogView});
}

test "a branch is made from an entry of the reflog, and the current branch reset to one once confirmed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .reflog });
    try j.answer(.@"Op.ShowReflog", .{ .@"Git.Reflog" = moved_head });

    // The menu of an entry starts the dialog of a new branch at its commit.
    j.send(.@"reflog.entry.contextMenu", .{ .sha = "lost" });
    try j.expectStack(&.{ .ReflogView, .ReflogEntryContextMenu });
    j.send(.@"reflog.createBranch", {});
    try j.expectStack(&.{ .ReflogView, .CreateBranchDialog });
    j.edit(.{ .CreateBranchDialog = .{ .name = "parser" } });
    j.send(.@"dialog.submit", {});
    const create = (try j.request(.@"Op.CreateBranch")).request.@"Op.CreateBranch";
    try expectEqualStrings("parser", create.name);
    try expectEqualStrings("lost", create.from.?);
    try j.finishWith(.@"Op.CreateBranch", j.status(.{ .changes = no_changes }));
    // It is checked out, and the reflog read again after the status, as it lists the checkout.
    const branches: []const []const u8 = &.{ "main", "feature-x", "parser" };
    _ = try j.step(.@"Op.CheckoutBranch", .@"Git.Switch");
    j.asked.clearRetainingCapacity();
    const on_parser = j.status(.{ .changes = no_changes, .branches = branches, .branch = "parser" });
    try j.finishWith(.@"Op.CheckoutBranch", on_parser);
    try j.expectSteps(&.{ .@"Git.Status", .@"Git.Reflog" });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.ReflogView});

    // A reset asks first, and names the branch and the commit.
    j.send(.@"reflog.entry.contextMenu", .{ .sha = "lost" });
    j.send(.@"reflog.reset", {});
    try j.expectStack(&.{ .ReflogView, .ConfirmResetToEntryDialog });
    const asked = (try j.modelOf(.ConfirmResetToEntryDialog)).confirmation;
    try expectEqualStrings("Reset to Entry", asked.title);
    try expect(std.mem.startsWith(u8, asked.message, "Reset parser to lost \u{201c}Fix the parser\u{201d}?"));
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("lost", (try j.step(.@"Op.ResetToEntry", .@"Git.ResetKeep")).sha);
    try expectEqualStrings("Resetting to the entry\u{2026}", (try j.busy()).?);
    try j.finishWith(.@"Op.ResetToEntry", j.status(.{ .changes = no_changes }));
    try j.expectStack(&.{.ReflogView});

    // The menu of a commit the reflog doesn't list closes.
    j.send(.@"reflog.entry.contextMenu", .{ .sha = "gone" });
    try j.expectStack(&.{.ReflogView});
}

/// The app's actions, which every view takes, the menu of an entry of the reflog among them.
const of_the_app = [_]M.Action{
    .@"window.close",
    .@"app.quit",
    .@"app.settings.open",
    .@"app.about.open",
    .@"window.new",
    .@"help.open",
    .@"app.error.dismiss",
    .@"app.keyboardShortcuts.open",
    .@"app.openRequest",
    .@"app.openFolder",
    .dismiss,
};

test "the menu of an entry of the reflog takes the app's actions, and is dismissed" {
    inline for (of_the_app) |action| {
        const j = try Journey.start(.{});
        defer j.destroy();
        j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
        j.send(.@"area.select", .{ .area = .reflog });
        try j.answer(.@"Op.ShowReflog", .{ .@"Git.Reflog" = moved_head });
        j.send(.@"reflog.entry.contextMenu", .{ .sha = "lost" });
        try j.expectStack(&.{ .ReflogView, .ReflogEntryContextMenu });
        try expect(try j.can(action));
        j.send(action, switch (action) {
            .@"help.open" => .{ .topic = .userGuides },
            .@"app.openRequest" => .{ .url = "x-gitdesk://open?path=" ++ journey.demo },
            .@"app.openFolder" => .{ .path = journey.demo },
            else => {},
        });
        if (action == .dismiss) try j.expectStack(&.{.ReflogView});
    }
}

// ---- the graph of the history and its options ----

/// A commit `sha` made on `parents`, as a log reads it.
fn madeOn(sha: []const u8, parents: []const []const u8) t.CommitInfo {
    return .{ .sha = sha, .summary = sha, .pushed = true, .tags = &.{}, .parents = parents, .merge = parents.len > 1 };
}

/// A history in which `m` merges `f` into `b`, both made on `a`.
const branched: []const t.CommitInfo = &.{
    madeOn("m", &.{ "b", "f" }),
    madeOn("f", &.{"a"}),
    madeOn("b", &.{"a"}),
    madeOn("a", &.{}),
};

test "the history draws a lane for each branch of a merge, and none with the graph off or for a search" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = branched, .totalCommits = 4 }) });
    j.send(.@"area.select", .{ .area = .history });
    var model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(2, model.graphLanes);
    try expect(model.showsGraph);
    const rows = model.commits.?.items;
    // The merge goes on in its lane to b, and opens one to f, where f's dot is.
    try expectEqual(0, rows[0].graph.?.lane);
    try expectEqual(2, rows[0].graph.?.below.len);
    try expectEqual(1, rows[1].graph.?.lane);
    // b's line goes on in its lane to a, where f's lane joins it.
    try expectEqualDeep(t.GraphLine{ .from = 0, .to = 0, .color = 0 }, rows[2].graph.?.below[1]);
    try expectEqualDeep(t.GraphLine{ .from = 1, .to = 0, .color = 1 }, rows[3].graph.?.above[1]);
    // A range reads the rows with their graph too.
    const a = j.arena.allocator();
    try expectEqual(1, j.slice(a, .commits, 1, 1, null).?[0].commits.graph.?.lane);

    // View › Show Commit Graph hides it, saved, and reads nothing.
    j.send(.@"history.graph.toggle", {});
    const saved = (try j.request(.@"Op.SaveHistoryOptions")).request.@"Op.SaveHistoryOptions";
    try expect(!saved.graph and saved.order == .date);
    try j.answer(.@"Op.SaveHistoryOptions", .{ .@"State.HistoryOptions" = {} });
    try j.expectSteps(&.{.@"State.HistoryOptions"});
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(0, model.graphLanes);
    try expect(!model.showsGraph);
    try expectEqual(null, model.commits.?.items[0].graph);

    // On again, a search lists no graph: its commits are no whole history.
    j.send(.@"history.graph.toggle", {});
    try j.answer(.@"Op.SaveHistoryOptions", .{ .@"State.HistoryOptions" = {} });
    try expectEqual(2, (try j.shown()).top().view_model.HistoryView.graphLanes);
    j.send(.@"history.search", .{ .search = "f" });
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = branched[1..2], .total = 1 } });
    model = (try j.shown()).top().view_model.HistoryView;
    try expectEqual(0, model.graphLanes);
    try expectEqual(null, model.commits.?.items[0].graph);
}

test "the options saved list the history so from the start" {
    const j = try Journey.start(.{ .history = .{ .graph = false, .order = .topology } });
    defer j.destroy();
    // The status of the window reads the history in the order saved.
    try expectEqual(.topology, j.app.shared.history_options.order);
    j.send(.@"app.activated", {});
    try expectEqual(.topology, (try j.step(.@"Op.RefreshStatus", .@"Git.Status")).order);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .commits = branched, .order = .topology }) });
    j.send(.@"area.select", .{ .area = .history });
    const model = (try j.shown()).top().view_model.HistoryView;
    try expect(!model.showsGraph and model.order == .topology);
    try expectEqual(0, model.graphLanes);
}

test "an order picked reads the history again in it, and what was read in the other is dropped" {
    const j = try inLongHistory();
    defer j.destroy();
    // A page asked for before the order changed.
    j.send(.@"history.loadMore", {});
    try expectEqual(.date, (try j.request(.@"Op.LoadHistory")).request.@"Op.LoadHistory".order);

    j.send(.@"history.order.set", .{ .order = .topology });
    const saved = (try j.request(.@"Op.SaveHistoryOptions")).request.@"Op.SaveHistoryOptions";
    try expect(saved.graph and saved.order == .topology);
    try j.answer(.@"Op.SaveHistoryOptions", .{ .@"State.HistoryOptions" = {} });
    try expectEqual(.topology, (try j.shown()).top().view_model.HistoryView.order);
    const read = try j.step(.@"Op.SaveHistoryOptions", .@"Git.Status");
    try expectEqual(.topology, read.order);

    // The status read in the order picked starts the history over in it; then the page by date
    // continues no history loaded, and a status by date read before leaves the history as it is.
    const reordered = j.arena.allocator().dupe(t.CommitInfo, commits(j, 70, 21)) catch @panic("out of memory");
    std.mem.swap(t.CommitInfo, &reordered[1], &reordered[2]);
    try j.answer(.@"Op.SaveHistoryOptions", .{
        .@"Git.Status" = j.status(.{ .commits = reordered, .totalCommits = 70, .order = .topology }),
    });
    try expectEqual(.topology, j.app.history.order);
    var list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqualStrings("c68", list.items[1].sha);
    try j.answer(.@"Op.LoadHistory", .{ .@"Git.Log" = .{ .commits = commits(j, 20, 1), .total = 70 } });
    try expectEqual(50, (try j.shown()).top().view_model.HistoryView.commits.?.loaded);
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 70, 21), .totalCommits = 70 }) });
    list = (try j.shown()).top().view_model.HistoryView.commits.?;
    try expectEqualStrings("c68", list.items[1].sha);

    // The next page continues the history in its order.
    j.send(.@"history.loadMore", {});
    try expectEqual(.topology, (try j.request(.@"Op.LoadHistory")).request.@"Op.LoadHistory".order);
}
