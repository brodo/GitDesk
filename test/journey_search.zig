//! Journeys: the search of the history. A text typed lists the commits of the whole history
//! listed that it finds, in pages; the last text typed is the one shown, and no text ends it. A
//! file's history lists the commits that changed it, which a text searches too, and so does one
//! person's commits, which hold with a text. The filter of
//! the list of repositories, which keeps those whose name matches its text.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// Commits named by `prefix` and a number, `first` on, `count` of them, newest first.
fn named(j: *Journey, prefix: []const u8, first: u32, count: u32) []const t.CommitInfo {
    const a = j.arena.allocator();
    const out = a.alloc(t.CommitInfo, count) catch @panic("out of memory");
    for (out, 0..) |*commit, i| commit.* = .{
        .sha = a.print("{s}{d}", .{ prefix, first + i }) catch @panic("out of memory"),
        .summary = "A commit",
        .pushed = true,
        .tags = &.{},
    };
    return out;
}

/// The history of 70 commits, the first page of them loaded: c70 down to c21.
fn longStatus(j: *Journey) t.Status {
    const a = j.arena.allocator();
    const commits = a.dupe(t.CommitInfo, named(j, "c", 21, 50)) catch @panic("out of memory");
    std.mem.reverse(t.CommitInfo, commits);
    return j.status(.{ .commits = commits, .totalCommits = 70 });
}

/// A session in the history of a repository with 70 commits, the first page loaded.
fn inLongHistory() !*Journey {
    const j = try Journey.start(.{});
    errdefer j.destroy();
    j.notify(.{ .status = longStatus(j) });
    j.send(.@"area.select", .{ .area = .history });
    return j;
}

/// The commits a search found, `first` on, each with the sha "f<number>".
fn found(j: *Journey, first: u32, count: u32) []const t.CommitInfo {
    return named(j, "f", first, count);
}

test "a search lists the commits of the whole history it found, in pages, and an empty text ends it" {
    const j = try inLongHistory();
    defer j.destroy();
    try expect(try j.can(.@"history.search"));
    j.send(.@"history.search", .{ .search = " fix " });
    // The history of the newest commit loaded is searched, by the text without its white space.
    const asked = try j.step(.@"Op.SearchHistory", .@"Git.Log");
    try expectEqualStrings("c70", asked.from);
    try expectEqualStrings("fix", asked.search.?);
    try expectEqual(0, asked.offset);
    var model = try j.modelOf(.HistoryView);
    try expectEqual(null, model.commits);
    try expectEqualStrings("Loading\u{2026}", model.commitsLabel);
    try expectEqualStrings("fix", model.search);
    try expect(!j.state().history.hasMore);

    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = found(j, 1, 50), .total = 60 } });
    try j.expectRunning(&.{});
    model = try j.modelOf(.HistoryView);
    try expectEqual(50, model.commits.?.loaded);
    try expectEqualStrings("f1", model.commits.?.items[0].sha);
    try expectEqualStrings("60 commits found", model.commitsLabel);
    try expect(j.state().history.searching and j.state().history.hasMore);
    // The menu of a commit found edits no message: the search lists no branch to write again.
    j.send(.@"commit.contextMenu", .{ .sha = "f1" });
    const held = (try j.withheld(.@"commit.editMessage")) orelse return error.TestExpectedWithheld;
    try expectEqual(journey.M.reasonOf(.canEditMessage, .searching), held.reason);
    j.send(.dismiss, {});
    // A commit found is selected, and shows its details; it is not reordered in the search.
    try expect(!model.commits.?.items[0].rewritable);
    j.send(.@"commit.select", .{ .shas = &.{"f3"} });
    try expectEqualStrings("f3", (try j.modelOf(.HistoryView)).commit.?.sha);
    try expectEqualStrings(
        "Clear the search to change the history's commits",
        (try j.withheld(.@"commit.reorder")).?.why,
    );
    try expectEqualStrings(
        "Clear the search to change the history's commits",
        (try j.withheld(.@"commit.editMessage")).?.why,
    );

    // The next page is of the same search, from where it started.
    j.send(.@"history.loadMore", {});
    const more = try j.step(.@"Op.LoadHistory", .@"Git.Log");
    try expectEqualStrings("c70", more.from);
    try expectEqualStrings("fix", more.search.?);
    try expectEqual(50, more.offset);
    const rest: t.HistoryResult = .{ .commits = found(j, 51, 10), .total = 60 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = rest }, longStatus(j));
    model = try j.modelOf(.HistoryView);
    try expectEqual(60, model.commits.?.loaded);
    try expect(!j.state().history.hasMore);

    // No text lists the history again, and reads nothing.
    j.send(.@"history.search", .{ .search = "  " });
    try j.expectRunning(&.{.@"Op.LoadDiff"});
    model = try j.modelOf(.HistoryView);
    try expectEqualStrings("", model.search);
    try expectEqual(50, model.commits.?.loaded);
    try expectEqualStrings("c70", model.commits.?.items[0].sha);
    try expectEqualStrings("70 commits", model.commitsLabel);
    try expect(!j.state().history.searching and j.state().history.hasMore);
}

test "a search typed while a comparison loads keeps the comparison from showing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x" } }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const comparison = try j.idOf(.@"Op.LoadCompare");
    j.send(.@"history.search", .{ .search = "fix" });
    j.resolve(comparison, .{ .result = .{ .@"Git.Compare" = .{ .ahead = &.{}, .behind = found(j, 9, 1) } } });
    try expect(!j.app.history.comparing);
    try expect(j.state().history.searching);
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = found(j, 1, 2), .total = 2 } });
    try expectEqual(2, (try j.modelOf(.HistoryView)).commits.?.loaded);
}

test "a search typed over another shows the last one's commits, and none found says so" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.search", .{ .search = "fi" });
    const first = try j.idOf(.@"Op.SearchHistory");
    j.send(.@"history.search", .{ .search = "fix" });
    // The search of the text before is replaced: no longer in flight, which a host tells to stop,
    // and its git is killed (test/stop_git_test.zig).
    try expect(!j.rt.isInFlight(first));
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = &.{}, .total = 0 } });
    // The commits of the text typed before arrive late: they are dropped.
    j.resolve(first, .{ .result = .{ .@"Git.Log" = .{ .commits = found(j, 1, 3), .total = 3 } } });
    try j.expectRunning(&.{});
    const model = try j.modelOf(.HistoryView);
    try expectEqual(0, model.commits.?.loaded);
    try expectEqualStrings("No commits found", model.commitsLabel);
    try expectEqualStrings("fix", model.search);
}

test "a file's history lists the commits that changed it, each with the file's diff, until Show All Commits" {
    const j = try inLongHistory();
    defer j.destroy();
    // From the menu of a changed file, while the history shows another branch: HEAD's history.
    j.send(.@"branch.show", .{ .branch = "feature-x" });
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = named(j, "x", 1, 2), .total = 2 } });
    j.send(.@"area.select", .{ .area = .changes });
    try expect(!try j.can(.@"fileHistory.end"));
    j.send(.@"changes.file.contextMenu", .{ .path = "app.js" });
    j.send(.@"file.history", {});
    const asked = try j.step(.@"Op.ShowFileHistory", .@"Git.Log");
    try j.expectStack(&.{.HistoryView});
    try expectEqualStrings("c70", asked.from);
    try expectEqualStrings("app.js", asked.file.?);
    try expectEqual(null, asked.search);
    try expectEqual(null, j.app.shownBranch());
    var model = try j.modelOf(.HistoryView);
    try expectEqualStrings("History of app.js", model.fileHistory.?);
    try expectEqualStrings("Loading\u{2026}", model.commitsLabel);

    // Each commit has the path the file had in it, the oldest another before a rename.
    const paths = [_][]const u8{ "app.js", "app.js", "src/app.js" };
    const changed: t.HistoryResult = .{ .commits = found(j, 1, 3), .total = 3, .paths = &paths };
    try j.answer(.@"Op.ShowFileHistory", .{ .@"Git.Log" = changed });
    model = try j.modelOf(.HistoryView);
    try expectEqual(3, model.commits.?.loaded);
    try expectEqualStrings("3 commits", model.commitsLabel);
    try expect(j.state().history.ofFile and !j.state().history.hasMore);
    try expectEqualStrings(
        "Show all commits to change the history's commits",
        (try j.withheld(.@"commit.editMessage")).?.why,
    );

    // One commit selected shows the diff of the file, by its path in that commit, and no files.
    j.send(.@"commit.select", .{ .shas = &.{"f3"} });
    const diff = try j.step(.@"Op.LoadDiff", .@"Git.Diff");
    try expectEqualStrings("src/app.js", diff.of().commit.path);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "src/app.js" } }, longStatus(j));
    model = try j.modelOf(.HistoryView);
    try expectEqualStrings("f3", model.commit.?.sha);
    try expectEqual(null, model.files);
    try expectEqualStrings("src/app.js", j.app.selectedCommitFile().?);

    // A text searches the file's commits.
    j.send(.@"history.search", .{ .search = "fix" });
    const searched = try j.step(.@"Op.SearchHistory", .@"Git.Log");
    try expectEqualStrings("app.js", searched.file.?);
    try expectEqualStrings("fix", searched.search.?);
    const fixes: t.HistoryResult = .{ .commits = found(j, 2, 1), .total = 1, .paths = paths[1..2] };
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = fixes });
    model = try j.modelOf(.HistoryView);
    try expectEqualStrings("1 commit found", model.commitsLabel);
    try expect(model.fileHistory != null);

    // Show All Commits searches the whole history by the text, and selects nothing.
    j.send(.@"fileHistory.end", {});
    const whole = try j.step(.@"Op.ShowFileHistory", .@"Git.Log");
    try expectEqual(null, whole.file);
    try expectEqualStrings("fix", whole.search.?);
    try expectEqual(null, j.app.selection.commits.get());
    try j.answer(.@"Op.ShowFileHistory", .{ .@"Git.Log" = .{ .commits = found(j, 1, 2), .total = 2 } });
    model = try j.modelOf(.HistoryView);
    try expectEqual(null, model.fileHistory);
    try expectEqualStrings("2 commits found", model.commitsLabel);
    try expect(!j.state().history.ofFile);

    // Without a text, it reads nothing: the history lists its commits again.
    j.send(.@"history.search", .{ .search = "" });
    j.send(.@"commit.select", .{ .shas = &.{"c70"} });
    const files: t.LoadedDiff = .{ .files = &.{.{ .path = "app.js", .kind = .modified }} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = files }, longStatus(j));
    try expect(!try j.can(.@"file.history")); // no file of the commit is selected
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js" } }, longStatus(j));
    j.send(.@"file.history", {});
    try j.answer(.@"Op.ShowFileHistory", .{ .@"Git.Log" = changed });
    try expect(j.state().history.ofFile);
    j.send(.@"fileHistory.end", {});
    try j.expectRunning(&.{});
    try expectEqual(50, (try j.modelOf(.HistoryView)).commits.?.loaded);
    try expect(!j.state().history.searching);
}

test "a search ends as a comparison is asked for or another branch shown, and is not offered over a comparison" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x" } }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"history.search", .{ .search = "fix" });
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = found(j, 1, 2), .total = 2 } });
    try expect(j.state().history.searching);
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    try expect(!j.state().history.searching);
    try j.answer(.@"Op.LoadCompare", .{ .@"Git.Compare" = .{ .ahead = &.{}, .behind = found(j, 1, 1) } });
    try expect(!try j.can(.@"history.search"));
    j.send(.@"compare.clear", {});
    try expect(try j.can(.@"history.search"));
    j.send(.@"history.search", .{ .search = "fix" });
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = found(j, 1, 2), .total = 2 } });
    j.send(.@"branch.show", .{ .branch = "feature-x" });
    try expect(!j.state().history.searching);
    try expectEqualStrings("", (try j.modelOf(.HistoryView)).search);
}

test "a search is read again from the branch's new tip after a pull moves it, and stays found meanwhile" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.search", .{ .search = "fix" });
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = found(j, 1, 2), .total = 2 } });

    // A pull brings c71: the search reads again from it, as many as it found, and its text.
    j.notify(.{ .status = j.status(.{ .commits = longStatus(j).commits, .totalCommits = 70, .behind = 1 }) });
    j.send(.@"remote.pull", {});
    try j.answer(.@"Op.Pull", .{ .@"Git.Pull" = .{} });
    try j.answer(.@"Op.Pull", .{ .@"Git.SyncIssues" = .{} });
    const a = j.arena.allocator();
    const moved = try std.mem.concat(a, t.CommitInfo, &.{ named(j, "c", 71, 1), longStatus(j).commits[0..49] });
    try j.answer(.@"Op.Pull", .{ .@"Git.Status" = j.status(.{ .commits = moved, .totalCommits = 71 }) });
    const asked = try j.step(.@"Op.Pull", .@"Git.Log");
    try expectEqualStrings("c71", asked.from);
    try expectEqualStrings("fix", asked.search.?);
    try expectEqual(null, asked.file);
    try expectEqual(0, asked.offset);
    try expectEqual(t.page_size, asked.limit);
    // What it found shows until the new page arrives.
    try expectEqual(2, (try j.modelOf(.HistoryView)).commits.?.loaded);

    const again = try std.mem.concat(a, t.CommitInfo, &.{ named(j, "c", 71, 1), found(j, 1, 2) });
    try j.answer(.@"Op.Pull", .{ .@"Git.Log" = .{ .commits = again, .total = 3 } });
    try j.finishWith(.@"Op.Pull", j.status(.{ .commits = moved, .totalCommits = 71 }));
    try expectEqual(0, j.unresolved());
    const model = try j.modelOf(.HistoryView);
    try expectEqual(3, model.commits.?.loaded);
    try expectEqualStrings("c71", model.commits.?.items[0].sha);
    try expectEqualStrings("3 commits found", model.commitsLabel);

    try expect(!j.state().history.hasMore);

    // A refresh that moved nothing reads the search no more.
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .commits = moved, .totalCommits = 71 }) });
    try expectEqual(3, (try j.modelOf(.HistoryView)).commits.?.loaded);
    try j.finishWith(.@"Op.RefreshStatus", j.status(.{ .commits = moved, .totalCommits = 71 }));
    try j.expectRunning(&.{});
}

const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794839400, .offset = 60 };

/// The commits of Ada a search found, `first` on, each with the sha "a<number>".
fn byAda(j: *Journey, first: u32, count: u32) []const t.CommitInfo {
    const a = j.arena.allocator();
    const commits = a.dupe(t.CommitInfo, named(j, "a", first, count)) catch @panic("out of memory");
    for (commits) |*commit| commit.author = ada;
    return commits;
}

test "one person's commits, asked for in the Issues, are HEAD's, in pages, until Show Everyone's Commits" {
    const j = try inLongHistory();
    defer j.destroy();
    // From the Issues, while the history shows another branch: HEAD's history, in History.
    j.send(.@"branch.show", .{ .branch = "feature-x" });
    try j.answer(.@"Op.ShowBranch", .{ .@"Git.Log" = .{ .commits = named(j, "x", 1, 2), .total = 2 } });
    j.send(.@"area.select", .{ .area = .issues });
    try j.readHeadFiles(&.{});
    try expect(!try j.can(.@"history.author.clear"));
    j.send(.@"history.author", .{ .author = " ada@example.com " });
    const asked = try j.step(.@"Op.ShowAuthorHistory", .@"Git.Log");
    try j.expectStack(&.{.HistoryView});
    try expectEqualStrings("c70", asked.from);
    try expectEqualStrings("ada@example.com", asked.author.?);
    try expectEqual(null, asked.search);
    try expectEqual(null, asked.file);
    try expectEqual(null, j.app.shownBranch());
    var model = try j.modelOf(.HistoryView);
    // Until their commits arrive, they are named by their address.
    try expectEqualStrings("Commits by ada@example.com", model.authorFilter.?);
    try expectEqualStrings("Loading\u{2026}", model.commitsLabel);

    try j.answer(.@"Op.ShowAuthorHistory", .{ .@"Git.Log" = .{ .commits = byAda(j, 1, 50), .total = 55 } });
    model = try j.modelOf(.HistoryView);
    try expectEqual(50, model.commits.?.loaded);
    try expectEqualStrings("Commits by Ada Lovelace", model.authorFilter.?);
    try expectEqualStrings("55 commits by Ada Lovelace", model.commitsLabel);
    try expect(j.state().history.byAuthor and j.state().history.searching and j.state().history.hasMore);
    j.send(.@"commit.select", .{ .shas = &.{"a3"} });
    try expectEqualStrings(
        "Show everyone's commits to change the history's commits",
        (try j.withheld(.@"commit.editMessage")).?.why,
    );

    // The next page is of the same person, from where it started.
    j.send(.@"history.loadMore", {});
    const more = try j.step(.@"Op.LoadHistory", .@"Git.Log");
    try expectEqualStrings("c70", more.from);
    try expectEqualStrings("ada@example.com", more.author.?);
    try expectEqual(50, more.offset);
    const rest: t.HistoryResult = .{ .commits = byAda(j, 51, 5), .total = 55 };
    try j.finishRead(.@"Op.LoadHistory", .{ .@"Git.Log" = rest }, longStatus(j));
    try expectEqual(55, (try j.modelOf(.HistoryView)).commits.?.loaded);

    // Show Everyone's Commits reads nothing without a text: the history lists its commits again, and
    // the commit selected stays, its diff still read.
    j.send(.@"history.author.clear", {});
    try j.expectRunning(&.{.@"Op.LoadDiff"});
    model = try j.modelOf(.HistoryView);
    try expectEqual(null, model.authorFilter);
    try expectEqual(50, model.commits.?.loaded);
    try expectEqualStrings("70 commits", model.commitsLabel);
    try expect(!j.state().history.searching);
    try expectEqualStrings("a3", j.app.selection.commits.get().?[0]);
}

test "a commit's menu shows its author's commits, and names nobody while the history shows theirs" {
    const j = try inLongHistory();
    defer j.destroy();
    // A commit whose author is not known has no such item.
    j.send(.@"commit.contextMenu", .{ .sha = "c70" });
    try expectEqual(null, (try j.modelOf(.CommitContextMenu)).authorCommits);
    j.send(.dismiss, {});

    // Over every author's commits, the item names the author, and sends their address; the menu
    // closes as it is sent.
    j.send(.@"history.search", .{ .search = "fix" });
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = byAda(j, 1, 2), .total = 2 } });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    const item = (try j.modelOf(.CommitContextMenu)).authorCommits.?;
    try expectEqualStrings("Show Commits by Ada Lovelace", item.title);
    try expectEqualStrings("ada@example.com", item.author);
    j.send(.@"history.author", .{ .author = item.author });
    try j.expectStack(&.{.HistoryView});
    try j.answer(.@"Op.ShowAuthorHistory", .{ .@"Git.Log" = .{ .commits = byAda(j, 1, 2), .total = 2 } });
    try expectEqualStrings("Commits by Ada Lovelace", (try j.modelOf(.HistoryView)).authorFilter.?);

    // The menu of one of their commits has no item of theirs while the history lists them.
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try expectEqual(null, (try j.modelOf(.CommitContextMenu)).authorCommits);
}

test "one person's commits hold with a search by a text, and Show Everyone's Commits keeps the text" {
    const j = try inLongHistory();
    defer j.destroy();
    j.send(.@"history.search", .{ .search = "fix" });
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = found(j, 1, 3), .total = 3 } });
    // In the history, the person's commits the text finds.
    j.send(.@"history.author", .{ .author = "ada@example.com" });
    const asked = try j.step(.@"Op.ShowAuthorHistory", .@"Git.Log");
    try expectEqualStrings("fix", asked.search.?);
    try expectEqualStrings("ada@example.com", asked.author.?);
    try j.answer(.@"Op.ShowAuthorHistory", .{ .@"Git.Log" = .{ .commits = byAda(j, 1, 2), .total = 2 } });
    var model = try j.modelOf(.HistoryView);
    try expectEqualStrings("fix", model.search);
    try expectEqualStrings("2 commits by Ada Lovelace", model.commitsLabel);

    // Another text keeps the person; with none of their commits found or loaded, their address
    // names them.
    j.send(.@"history.search", .{ .search = "typo" });
    const typed = try j.step(.@"Op.SearchHistory", .@"Git.Log");
    try expectEqualStrings("typo", typed.search.?);
    try expectEqualStrings("ada@example.com", typed.author.?);
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = &.{}, .total = 0 } });
    model = try j.modelOf(.HistoryView);
    try expectEqualStrings("No commits by ada@example.com", model.commitsLabel);

    // An empty text keeps the person's commits, all of them.
    j.send(.@"history.search", .{ .search = "" });
    const all = try j.step(.@"Op.SearchHistory", .@"Git.Log");
    try expectEqual(null, all.search);
    try expectEqualStrings("ada@example.com", all.author.?);
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = byAda(j, 1, 4), .total = 4 } });
    try expectEqualStrings("4 commits by Ada Lovelace", (try j.modelOf(.HistoryView)).commitsLabel);

    // Show Everyone's Commits with a text searches every author's commits by it.
    j.send(.@"history.search", .{ .search = "fix" });
    try j.answer(.@"Op.SearchHistory", .{ .@"Git.Log" = .{ .commits = byAda(j, 1, 1), .total = 1 } });
    j.send(.@"history.author.clear", {});
    const everyone = try j.step(.@"Op.ShowAuthorHistory", .@"Git.Log");
    try expectEqualStrings("fix", everyone.search.?);
    try expectEqual(null, everyone.author);
    try j.answer(.@"Op.ShowAuthorHistory", .{ .@"Git.Log" = .{ .commits = found(j, 1, 3), .total = 3 } });
    model = try j.modelOf(.HistoryView);
    try expectEqual(null, model.authorFilter);
    try expectEqualStrings("3 commits found", model.commitsLabel);
    try expect(!j.state().history.byAuthor and j.state().history.searching);
}

test "one person's commits end a comparison, and name nobody where no address is given" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x" } }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    try j.answer(.@"Op.LoadCompare", .{ .@"Git.Compare" = .{ .ahead = &.{}, .behind = found(j, 1, 1) } });
    try expect(j.app.history.comparing);
    j.send(.@"history.author", .{ .author = "grace@example.com" });
    try expect(!j.app.history.comparing);
    try j.answer(.@"Op.ShowAuthorHistory", .{ .@"Git.Log" = .{ .commits = &.{}, .total = 0 } });
    try expectEqualStrings("No commits by grace@example.com", (try j.modelOf(.HistoryView)).commitsLabel);
    // An address of white space names nobody: it is refused, and the history stays as it is.
    j.send(.@"history.author", .{ .author = "  " });
    try expectEqual(.@"Input.Invalid", (try j.shown()).@"error".?.name);
    try expectEqualStrings("Commits by grace@example.com", (try j.modelOf(.HistoryView)).authorFilter.?);
}

/// That the list of repositories, which no group divides, shows `expected`, by their paths, in its
/// order: one section with no header, or none.
fn expectListed(j: *Journey, expected: []const []const u8) !void {
    const sections = (try j.modelOf(.RepositoryListFoldout)).sections;
    try expectEqual(@intFromBool(expected.len != 0), sections.len);
    if (expected.len == 0) return;
    try expectEqual(null, sections[0].header);
    try expectEqual(expected.len, sections[0].repositories.len);
    for (expected, sections[0].repositories) |path, item| try expectEqualStrings(path, item.path);
}

test "the filter of the list of repositories keeps those whose name or folder it matches, the closest first" {
    const j = try Journey.start(.{
        .repositories = &.{ journey.demo, "/r/engine", "/r/old-demo", "/r/random" },
        .aliases = &.{.{ .repository = "/r/engine", .alias = "Motor" }},
    });
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    try expectListed(j, &.{ journey.demo, "/r/engine", "/r/old-demo", "/r/random" });
    // A name that starts with the text first, then one that holds it where a word starts.
    j.send(.@"repositoryList.filter", .{ .filter = "DEMO" });
    try expectListed(j, &.{ journey.demo, "/r/old-demo" });
    try expectEqualStrings("DEMO", (try j.modelOf(.RepositoryListFoldout)).filter);
    try expect(!(try j.modelOf(.RepositoryListFoldout)).noneFound);
    // The alias that starts with it before the names that hold it within a word.
    j.send(.@"repositoryList.filter", .{ .filter = "mo" });
    try expectListed(j, &.{ "/r/engine", journey.demo, "/r/old-demo" });
    // A repository is found by its folder's name too, where its alias is another.
    j.send(.@"repositoryList.filter", .{ .filter = " engine " });
    try expectListed(j, &.{"/r/engine"});
    try expectEqualStrings("Motor", (try j.modelOf(.RepositoryListFoldout)).sections[0].repositories[0].name);
    // Characters apart, in their order.
    j.send(.@"repositoryList.filter", .{ .filter = "rnd" });
    try expectListed(j, &.{"/r/random"});
    // A text that matches none says so.
    j.send(.@"repositoryList.filter", .{ .filter = "xyz" });
    try expectListed(j, &.{});
    try expect((try j.modelOf(.RepositoryListFoldout)).noneFound);
    // No text shows them all again, in the order they are kept.
    j.send(.@"repositoryList.filter", .{ .filter = "" });
    try expectListed(j, &.{ journey.demo, "/r/engine", "/r/old-demo", "/r/random" });
    try expect(!(try j.modelOf(.RepositoryListFoldout)).noneFound);
    try expectEqual(null, j.app.repository_filter.get());
}

test "the filter of the list of repositories stays while the list is closed and opened again" {
    const j = try Journey.start(.{ .repositories = &.{ journey.demo, "/r/engine" } });
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repositoryList.filter", .{ .filter = "eng" });
    try j.expectStack(&.{ .ChangesView, .RepositoryListFoldout });
    j.send(.@"repositoryList.toggle", {});
    try j.expectStack(&.{.ChangesView});
    j.send(.@"repositoryList.open", {});
    try expectEqualStrings("eng", (try j.modelOf(.RepositoryListFoldout)).filter);
    try expectListed(j, &.{"/r/engine"});
    // A repository picked from it opens, the text kept for the next time.
    j.send(.@"repository.select", .{ .repository = "/r/engine" });
    try expectEqualStrings("eng", j.app.repository_filter.get().?);
}
