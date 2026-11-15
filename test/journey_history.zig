//! Journeys: the history. Its commits load in pages, which are kept while
//! the first page is unchanged; a branch can be compared; and commits are
//! selected, dragged and reordered.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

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

/// A session in the history of a repository with 70 commits, the first page loaded.
fn inLongHistory() !*Journey {
    const j = try Journey.start(.{});
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 70, 21), .totalCommits = 70 }) });
    j.send(.@"view.history", .none);
    return j;
}

fn loadSecondPage(j: *Journey) !void {
    j.send(.@"history.loadMore", .none);
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    try j.finish(.@"Op.LoadHistory", .{ .@"Op.LoadHistory" = page });
}

test "the history loads in pages, and a window reads what is loaded" {
    const j = try inLongHistory();
    defer j.destroy();
    var list = (try j.shown()).view_model.HistoryView.commits.?;
    try expectEqual(70, list.total);
    try expectEqual(50, list.loaded);
    try expectEqual(50, list.items.len);
    try expect(j.state().history.hasMore);

    j.send(.@"history.loadMore", .none);
    const request = (try j.request(.@"Op.LoadHistory")).payload.@"Op.LoadHistory";
    try expectEqual(50, request.offset);
    try expectEqual(50, request.limit);
    try j.expectStack(&.{.HistoryView}); // the user goes on meanwhile
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    try j.finish(.@"Op.LoadHistory", .{ .@"Op.LoadHistory" = page });

    list = (try j.shown()).view_model.HistoryView.commits.?;
    try expectEqual(70, list.loaded);
    try expectEqual(50, list.items.len); // the view model carries the first window only
    try expect(!j.state().history.hasMore);
    try expect(!try j.can(.@"history.loadMore"));

    const a = j.arena.allocator();
    const window = j.rt.slice(a, .commits, 45, 10, null).?;
    try expectEqual(10, window.len);
    try expectEqualStrings("c25", window[0].commits.sha);
    try expectEqualStrings("c16", window[9].commits.sha);
    try expectEqual(5, j.rt.slice(a, .commits, 65, 10, null).?.len);
    try expectEqual(0, j.rt.slice(a, .commits, 700, 10, null).?.len);
    try expectEqual(null, j.rt.slice(a, .commits, 0, 10, (try j.shown()).revision + 1)); // stale
    j.send(.@"view.changes", .none);
    try expectEqual(null, j.rt.slice(a, .commits, 0, 10, null)); // the view has no such list
}

test "the pages loaded are kept while the first page is unchanged" {
    const j = try inLongHistory();
    defer j.destroy();
    try loadSecondPage(j);

    // The same commits, one of them tagged since.
    const page = j.arena.allocator().dupe(t.CommitInfo, commits(j, 70, 21)) catch @panic("out of memory");
    page[0].tags = &.{"v1"};
    j.notify(.{ .status = j.status(.{ .commits = page, .totalCommits = 70, .unpushedTags = 1 }) });
    var list = (try j.shown()).view_model.HistoryView.commits.?;
    try expectEqual(70, list.loaded);
    try expectEqualStrings("v1", list.items[0].tags[0]);

    // A new commit shifts every page, so loading starts over.
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 1 }) });
    list = (try j.shown()).view_model.HistoryView.commits.?;
    try expectEqual(71, list.total);
    try expectEqual(50, list.loaded);
    try expect(try j.can(.@"history.loadMore"));
}

test "a page that was asked for before the history started over is not added" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.loadMore", .none);
    j.notify(.{ .status = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 1 }) });
    const page: t.HistoryResult = .{ .commits = commits(j, 20, 1), .total = 70 };
    try j.finish(.@"Op.LoadHistory", .{ .@"Op.LoadHistory" = page });
    const list = (try j.shown()).view_model.HistoryView.commits.?;
    try expectEqual(50, list.loaded);
    try expectEqual(71, list.total);
    try expectEqualStrings("c71", list.items[0].sha);
}

test "a page that comes with a status of a history that started over is not added" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.loadMore", .none);
    // The executor read the page and the status in one turn: a commit was made since the request.
    const page: t.HistoryResult = .{
        .commits = commits(j, 21, 2),
        .total = 71,
        .status = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 1 }),
    };
    try j.finish(.@"Op.LoadHistory", .{ .@"Op.LoadHistory" = page });
    const list = (try j.shown()).view_model.HistoryView.commits.?;
    try expectEqual(50, list.loaded); // the first page of the new history, without a gap after it
    try expectEqual(71, list.total);
    try expectEqualStrings("c71", list.items[0].sha);
    try expect(try j.can(.@"history.loadMore"));

    // The next page continues the new history.
    j.send(.@"history.loadMore", .none);
    try expectEqual(50, (try j.request(.@"Op.LoadHistory")).payload.@"Op.LoadHistory".offset);
    const next: t.HistoryResult = .{
        .commits = commits(j, 21, 1),
        .total = 71,
        .status = j.status(.{ .commits = commits(j, 71, 22), .totalCommits = 71, .ahead = 1 }),
    };
    try j.finish(.@"Op.LoadHistory", .{ .@"Op.LoadHistory" = next });
    try expectEqual(71, (try j.shown()).view_model.HistoryView.commits.?.loaded);
}

test "comparing a branch, picking a strategy and merging it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.compare", .none);
    try j.expectView(.HistoryView);
    try expect(!try j.can(.@"compare.merge"));
    j.send(.@"compare.branch.select", .{ .Branch = .{ .branch = "feature-x" } });
    const request = try j.request(.@"Op.LoadCompare");
    try expectEqualStrings("feature-x", request.call.params.@"Op.LoadCompare".branch.?);
    try expectEqualStrings("feature-x", request.payload.@"Op.LoadCompare".branch);
    const compared: t.CompareResult = .{ .status = j.status(.{}), .ahead = &.{"b2"}, .behind = &.{ "f1", "f2" } };
    try j.finish(.@"Op.LoadCompare", .{ .@"Op.LoadCompare" = compared });

    var compare = (try j.shown()).view_model.HistoryView.compare.?;
    try expect(compare.comparing);
    try expectEqualStrings("feature-x", compare.compareBranch.?);
    try expectEqual(.behind, compare.tab);
    try expectEqual(2, compare.behind.len);
    j.send(.@"compare.tab.ahead", .none);
    try expectEqual(0, j.unresolved()); // switching the tab needs no request
    try expectEqual(.ahead, (try j.shown()).view_model.HistoryView.compare.?.tab);

    j.send(.@"mergeStrategyMenu.open", .none);
    j.send(.@"merge.strategy.select", .{ .MergeStrategyChoice = .{ .strategy = .rebase } });
    try j.expectStack(&.{.HistoryView});
    j.send(.@"compare.merge", .none);
    const merge = (try j.request(.@"Op.Merge")).payload.@"Op.Merge";
    try expectEqualStrings("feature-x", merge.branch);
    try expectEqual(.rebase, merge.strategy);
    try j.finishWith(.@"Op.Merge", j.status(.{ .ahead = 2 }));

    j.send(.@"compare.clear", .none);
    compare = (try j.shown()).view_model.HistoryView.compare.?;
    try expect(!compare.comparing and compare.compareBranch == null and compare.behind.len == 0);
}

test "a comparison that is still loading doesn't come back after it was cleared" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"view.history", .none);
    j.send(.@"compare.branch.select", .{ .Branch = .{ .branch = "feature-x" } });
    const first: t.CompareResult = .{ .status = j.status(.{}), .ahead = &.{}, .behind = &.{"f1"} };
    try j.finish(.@"Op.LoadCompare", .{ .@"Op.LoadCompare" = first });
    j.send(.@"compare.branch.select", .{ .Branch = .{ .branch = "main" } });
    j.send(.@"compare.clear", .none);
    try j.expectRunning(&.{.@"Op.LoadCompare"});
    const late: t.CompareResult = .{ .status = j.status(.{}), .ahead = &.{"x"}, .behind = &.{} };
    try j.finish(.@"Op.LoadCompare", .{ .@"Op.LoadCompare" = late });
    try expect(!(try j.shown()).view_model.HistoryView.compare.?.comparing);
    try expectEqual(null, (try j.shown()).view_model.HistoryView.activity);
}

test "selecting commits and a file of a commit loads their diffs" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"view.history", .none);
    j.send(.@"commit.select", .{ .Shas = .{ .shas = &.{ "b2", "a1" } } });
    var request = (try j.request(.@"Op.LoadDiff")).payload.@"Op.LoadDiff";
    try expectEqual(.commits, request.kind);
    try expectEqualStrings("a1", request.shas.?[1]);
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = .{ .canExpand = false } } });
    try expect(j.state().selection.diffShown and j.state().selection.file == null);

    j.send(.@"commitFile.select", .{ .Path = .{ .path = "app.js" } });
    request = (try j.request(.@"Op.LoadDiff")).payload.@"Op.LoadDiff";
    try expectEqual(.commit, request.kind);
    try expectEqualStrings("app.js", request.path.?);
    try expectEqual(2, request.shas.?.len); // a file of the commits that are selected
    try expectEqualStrings("b2", request.shas.?[0]);
    try expectEqualStrings("app.js", j.state().selection.file.?);
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = .{
        .path = "app.js",
        .canExpand = true,
        .hunks = &.{.{
            .header = "@@ -4 +4 @@",
            .oldStart = 4,
            .oldLines = 1,
            .newStart = 4,
            .newLines = 1,
            .lines = &.{},
        }},
    } } });
    j.send(.@"diff.expand", .{ .ExpandDiff = .{ .hunk = 0 } });
    request = (try j.request(.@"Op.LoadDiff")).payload.@"Op.LoadDiff";
    try expectEqual(.expand, request.kind);
    try expectEqual(.commit, request.of.?); // what is expanded: a file of these commits
    try expectEqualStrings("a1", request.shas.?[1]);

    j.send(.@"commit.select", .{ .Shas = .{ .shas = &.{} } });
    try j.expectStack(&.{ .HistoryView, .ErrorDialog });
    try expectEqualStrings("shas must not be empty", (try j.shown()).@"error".?.cause);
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
    j.send(.@"view.history", .none);
    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "c3" } });
    try expect(try j.can(.@"commit.amend") and try j.can(.@"commit.reset"));
    try expect(!try j.can(.@"commit.checkout") and !try j.can(.@"tag.delete"));
    j.send(.dismiss, .none);

    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "b2" } });
    try expect(!try j.can(.@"commit.amend") and !try j.can(.@"commit.reset"));
    try expect(try j.can(.@"commit.checkout") and try j.can(.@"tag.delete"));
    j.send(.@"commit.copyTag", .none);
    try expectEqualStrings("v1, stable", (try j.request(.@"Op.CopyToClipboard")).payload.@"Op.CopyToClipboard".text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    try j.expectStack(&.{.HistoryView});

    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "b2" } });
    j.send(.@"commit.copySha", .none);
    try expectEqualStrings("b2", (try j.request(.@"Op.CopyToClipboard")).payload.@"Op.CopyToClipboard".text);
    try j.finishEmpty(.@"Op.CopyToClipboard");

    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "b2" } });
    j.send(.@"commit.createTag", .none);
    j.edit(.{ .CreateTagDialog = .{ .name = "stable" } });
    const form = (try j.shown()).view_model.CreateTagDialog.form.?;
    try expectEqualStrings("A tag named stable already exists", form.errors.name.?);
    j.edit(.{ .CreateTagDialog = .{ .name = "v2" } });
    j.send(.@"dialog.submit", .none);
    try expectEqualStrings("b2", (try j.request(.@"Op.CreateTag")).call.params.@"Op.CreateTag".sha.?);
    const tag = (try j.request(.@"Op.CreateTag")).payload.@"Op.CreateTag";
    try expectEqualStrings("v2", tag.name);
    try expectEqualStrings("b2", tag.sha);
    try j.finishWith(.@"Op.CreateTag", j.status(.{ .ahead = 1, .totalCommits = 3, .commits = tagged }));

    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "b2" } });
    j.send(.@"tag.delete", .none);
    try j.expectStack(&.{ .HistoryView, .ConfirmDeleteTagDialog });
    j.send(.@"dialog.submit", .none);
    const tags = (try j.request(.@"Op.DeleteTag")).payload.@"Op.DeleteTag".tags;
    try expectEqual(2, tags.len); // the tags of the commit, by their names
    try expectEqualStrings("v1", tags[0]);
    try expectEqualStrings("stable", tags[1]);
}

test "a dragged commit is squashed, cherry-picked or reordered by where it lands" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"view.history", .none);
    j.send(.@"commit.drag", .{ .CommitDrag = .{ .shas = &.{"b2"}, .dropTarget = .commit, .onto = "a1" } });
    const squash = try j.request(.@"Op.SquashCommits");
    try expectEqualStrings("b2", squash.call.params.@"Op.SquashCommits".shas[0]);
    try expectEqualStrings("a1", squash.call.params.@"Op.SquashCommits".onto.?);
    try expectEqualStrings("b2", squash.payload.@"Op.SquashCommits".shas[0]);
    try expectEqualStrings("a1", squash.payload.@"Op.SquashCommits".onto);
    try j.finishWith(.@"Op.SquashCommits", j.status(.{ .ahead = 1, .behind = 2 }));
    try j.expectStack(&.{.HistoryView});

    j.send(.@"commit.drag", .{ .CommitDrag = .{ .shas = &.{"b2"}, .dropTarget = .branch, .onto = "feature-x" } });
    const pick = try j.request(.@"Op.CherryPick");
    try expectEqualStrings("feature-x", pick.call.params.@"Op.CherryPick".onto.?);
    try expectEqualStrings("b2", pick.payload.@"Op.CherryPick".shas[0]);
    try expectEqualStrings("feature-x", pick.payload.@"Op.CherryPick".branch); // where it was dropped
    try j.finishWith(.@"Op.CherryPick", j.status(.{}));

    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "b2" } });
    j.send(.@"commit.reorder", .none);
    try j.expectStack(&.{.ReorderMode});
    j.send(.@"commit.drag", .{ .ReorderDrag = .{ .shas = &.{"b2"}, .onto = "a1" } });
    const reorder = (try j.request(.@"Op.ReorderCommits")).payload.@"Op.ReorderCommits";
    try expectEqualStrings("b2", reorder.shas[0]);
    try expectEqualStrings("a1", reorder.onto.?);
    try j.finishWith(.@"Op.ReorderCommits", j.status(.{}));
    try j.expectStack(&.{.HistoryView});
}

test "a commit dropped on nothing can't be squashed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"view.history", .none);
    j.send(.@"commit.drag", .{ .CommitDrag = .{ .shas = &.{"b2"}, .dropTarget = .commit } });
    try j.expectStack(&.{ .HistoryView, .ErrorDialog });
    try expectEqual(.@"Input.Invalid", (try j.shown()).@"error".?.name);
    try expectEqual(0, j.unresolved());
}

test "resetting to, checking out and reverting a commit name it by its sha" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .totalCommits = 3, .commits = &.{
        .{ .sha = "c3", .summary = "Work", .pushed = false, .tags = &.{} },
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{} },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    } }) });
    j.send(.@"view.history", .none);
    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "c3" } });
    j.send(.@"commit.reset", .none);
    try j.expectStack(&.{ .HistoryView, .ConfirmResetToCommitDialog });
    j.send(.@"dialog.submit", .none);
    try expectEqualStrings("c3", (try j.request(.@"Op.ResetToCommit")).payload.@"Op.ResetToCommit".sha);
    try j.finishWith(.@"Op.ResetToCommit", j.status(.{}));
    try j.expectStack(&.{.ChangesView});

    j.send(.@"view.history", .none);
    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "a1" } });
    j.send(.@"commit.revert", .none);
    try expectEqualStrings("a1", (try j.request(.@"Op.RevertCommit")).payload.@"Op.RevertCommit".sha);
    try j.finishWith(.@"Op.RevertCommit", j.status(.{ .ahead = 1 }));

    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "a1" } });
    j.send(.@"commit.checkout", .none);
    try j.expectStack(&.{ .HistoryView, .ConfirmCheckoutCommitDialog }); // Settings › Prompts asks first
    j.send(.@"dialog.submit", .none);
    try expectEqualStrings("a1", (try j.request(.@"Op.CheckoutCommit")).payload.@"Op.CheckoutCommit".sha);
}
