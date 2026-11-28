//! Journeys: why an action whose control is dimmed is not offered, in the app core's words, which
//! a shell shows as the control's help (docs/adr/0230-the-ui-machine-and-its-format.md). A global
//! action is offered by every view of a repository that accepts the global actions, the menus and
//! the popovers among them, so its reasons are given there too.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const Over = journey.Over;
const t = journey.t;
const M = journey.M;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The `why` of `action`, which the top view withholds; an error while it is offered or absent.
fn why(j: *Journey, action: M.Action) ![]const u8 {
    return ((try j.withheld(action)) orelse return error.NotWithheld).why;
}

/// The states of the repository each reason of the global actions' conditions is given in: no
/// remote; a branch not published; ahead, behind and diverged; up to date with no changes; HEAD
/// detached with changes. Each has a stash, which the stashed changes' view requires.
const states = [_]Over{
    .{ .remote = false, .stash = true },
    .{ .published = &.{"feature-x"}, .stash = true },
    .{ .ahead = 1, .stash = true },
    .{ .behind = 1, .stash = true },
    .{ .ahead = 1, .behind = 1, .stash = true },
    .{ .changes = &.{}, .stash = true },
    .{ .branch = t.detached_head, .stash = true },
};

/// The status of `demo` as `over` says, which every view the journeys open here stays open over.
fn visit(j: *Journey, view: M.View) !void {
    for (states) |over| {
        j.notify(.{ .status = j.status(over) });
        expectEqual(view, (try j.top()).view) catch |e| {
            std.debug.print("{t} closed under the status {any}\n", .{ view, over });
            return e;
        };
    }
    // The state the views were opened in again.
    j.notify(.{ .status = j.status(.{ .stash = true }) });
}

/// `view`, which `open` opens over the diff of the changed `app.js`, in each state that has
/// changes: a status closes a view over a diff, as it reloads the diff. The history opens it over
/// no changes (`visitOverCommit`).
fn visitOpening(j: *Journey, view: M.View, open: *const fn (*Journey) void) !void {
    for (states) |over| {
        if (over.changes.len == 0) continue;
        j.notify(.{ .status = j.status(over) });
        try showDiff(j, over);
        // A status without changes left none selected.
        j.send(.@"changes.file.select", .{ .path = "app.js" });
        try showDiff(j, over);
        open(j);
        expectEqual(view, (try j.top()).view) catch |e| {
            std.debug.print("{t} is not open under the status {any}\n", .{ view, over });
            return e;
        };
        j.send(.dismiss, {});
    }
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    try showDiff(j, .{ .stash = true });
}

/// The lines of `app.js`'s one hunk, whose rows, from 1, are the header and these.
const lines: []const t.DiffLine = &.{
    .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "a" },
    .{ .kind = .removed, .oldLine = 2, .text = "let b = 1;" },
    .{ .kind = .added, .newLine = 2, .text = "let b = 3;" },
    .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "d" },
};

const diff: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{.{
    .header = "@@ -1,3 +1,3 @@",
    .oldStart = 1,
    .oldLines = 3,
    .newStart = 1,
    .newLines = 3,
    .lines = lines,
}} };

/// The diff of `app.js` is shown: the loads of it the statuses asked for are answered.
fn showDiff(j: *Journey, over: Over) !void {
    while (j.rt.calls(j.arena.allocator()).len != 0) {
        const r = try j.request(.@"Op.LoadDiff");
        switch (r.waitsFor() orelse return error.TestExpectedStep) {
            .@"Git.Diff" => try j.answer(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff }),
            .@"Git.Status" => try j.answer(.@"Op.LoadDiff", .{ .@"Git.Status" = j.status(over) }),
            else => return error.TestExpectedStep,
        }
    }
}

test "Push, Pull, Fetch and Stash All Changes say why they are not offered, in every view of a repository" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });

    // The words of each reason, in the changes.
    j.notify(.{ .status = j.status(.{ .remote = false }) });
    try expectEqualStrings("The repository has no remote to fetch from", try why(j, .@"remote.fetch"));
    try expectEqualStrings("The repository has no remote to pull from", try why(j, .@"remote.pull"));
    try expect(try j.can(.@"remote.push")); // which adds a remote first
    j.notify(.{ .status = j.status(.{ .published = &.{"feature-x"} }) });
    try expectEqualStrings("The branch is not published: publish it first", try why(j, .@"remote.pull"));
    j.notify(.{ .status = j.status(.{ .changes = &.{} }) });
    try expectEqualStrings("The branch is up to date: there is nothing to pull", try why(j, .@"remote.pull"));
    try expectEqualStrings("The branch is up to date: there is nothing to push", try why(j, .@"remote.push"));
    try expectEqualStrings("There are no changes to stash", try why(j, .@"changes.stashAll"));
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    try expectEqualStrings("The remote has no commits to pull: push yours instead", try why(j, .@"remote.pull"));
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    try expectEqualStrings("The remote has commits the branch doesn't: pull them first", try why(j, .@"remote.push"));
    j.notify(.{ .status = j.status(.{ .ahead = 1, .behind = 1 }) });
    try expectEqualStrings("The branch and its remote have diverged: pull first", try why(j, .@"remote.push"));
    try expect(try j.can(.@"remote.pull"));
    j.notify(.{ .status = j.status(.{ .branch = t.detached_head }) });
    try expectEqualStrings(
        "Changes are stashed on a branch with a commit: check one out first",
        try why(j, .@"changes.stashAll"),
    );
    // The default branch is the current one.
    j.notify(.{ .status = j.status(.{}) });
    try expectEqualStrings("The default branch can't be deleted", try why(j, .@"branch.delete.open"));
    j.notify(.{ .status = j.status(.{ .branch = "feature-x" }) });
    try expect(try j.can(.@"branch.delete.open"));
    j.notify(.{ .status = j.status(.{ .stash = true }) });

    // The views of the changes and the menus and popovers over them.
    try visit(j, .ChangesView);
    j.send(.@"changesFilter.open", {});
    try visit(j, .ChangesFilterPopover);
    j.send(.dismiss, {});
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    try visit(j, .ChangedFileContextMenu);
    j.send(.dismiss, {});
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Status" = j.status(.{ .stash = true }) });
    j.send(.@"diff.text.contextMenu", .{});
    try visit(j, .DiffTextContextMenu);
    j.send(.dismiss, {});
    try showDiff(j, .{ .stash = true });
    try visitOpening(j, .DiffSettingsPopover, struct {
        fn open(o: *Journey) void {
            o.send(.@"diffSettings.open", {});
        }
    }.open);
    try visitOpening(j, .DiffGutterContextMenu, struct {
        fn open(o: *Journey) void {
            o.send(.@"diff.gutter.contextMenu", .{ .path = "app.js", .from = 3, .to = 4 });
        }
    }.open);
    j.send(.@"remoteMenu.toggle", {});
    try visit(j, .RemoteActionMenu);
    j.send(.dismiss, {});
    j.send(.@"repositoryList.toggle", {});
    try visit(j, .RepositoryListFoldout);
    j.send(.dismiss, {});
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    try visit(j, .BranchContextMenu);
    j.send(.dismiss, {});
    j.send(.@"remoteBranch.contextMenu", .{ .remote = "origin", .branch = "feature-x" });
    try visit(j, .RemoteBranchContextMenu);
    j.send(.dismiss, {});
    j.send(.@"worktree.contextMenu", .{ .worktree = journey.demo });
    try visit(j, .WorktreeContextMenu);
    j.send(.dismiss, {});

    // The history, a commit's menu and the menu of a file of a commit.
    j.send(.@"area.select", .{ .area = .history });
    try visit(j, .HistoryView);
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try visit(j, .CommitContextMenu);
    j.send(.dismiss, {});
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    const files: []const t.ChangedFile = &.{.{ .path = "app.js", .kind = .new }};
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, j.status(.{ .stash = true }));
    j.send(.@"commitFile.contextMenu", .{ .path = "app.js" });
    try visit(j, .CommittedFileContextMenu);
    j.send(.dismiss, {});

    // Over the diff of a file of a commit, with no changes: the popover of the diff's settings and
    // the menu of its gutter.
    const none: Over = .{ .changes = &.{}, .stash = true };
    j.notify(.{ .status = j.status(none) });
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff }, j.status(none));
    j.send(.@"diffSettings.open", {});
    try j.expectStack(&.{ .HistoryView, .DiffSettingsPopover });
    j.send(.dismiss, {});
    j.send(.@"commitDiff.gutter.contextMenu", .{ .sha = "b2", .path = "app.js", .from = 3, .to = 4 });
    try j.expectStack(&.{ .HistoryView, .DiffGutterContextMenu });
    j.send(.dismiss, {});
    j.notify(.{ .status = j.status(.{ .stash = true }) });

    // The stashed changes.
    j.send(.@"area.select", .{ .area = .stash });
    try visit(j, .StashView);
}

test "the menu bar's items of the commits selected say why they are not offered" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    // Nothing is selected.
    try expectEqualStrings("Select one commit", try why(j, .@"commit.cherryPick"));
    try expectEqualStrings("Select one commit", try why(j, .@"commit.reset"));
    try expectEqualStrings("Select the commits to reorder", try why(j, .@"commit.reorder"));
    try expectEqualStrings("Only the latest commit of the branch can be amended", try why(j, .@"commit.amend"));

    // The latest commit, which a remote has.
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = &.{} } }, j.status(.{}));
    try expectEqualStrings("The latest commit of the branch is checked out already", try why(j, .@"commit.checkout"));
    try expectEqualStrings(
        "The remote has this commit: reset to one that is not pushed",
        try why(j, .@"commit.reset"),
    );
    try expectEqualStrings("The commit has no tag", try why(j, .@"tag.delete"));

    // A merge commit is the latest: none under it is written again.
    const merged: []const t.CommitInfo = &.{
        .{ .sha = "m3", .summary = "Merge feature-x", .pushed = true, .tags = &.{}, .merge = true },
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{} },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    j.notify(.{ .status = j.status(.{ .commits = merged, .totalCommits = 3 }) });
    try expectEqualStrings(
        "A merge commit is in the way: reorder commits after the last merge",
        try why(j, .@"commit.reorder"),
    );
}

test "a commit's menu says why its items are not offered, with the reasons of the menu bar's" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    // The latest commit, which a remote has and no tag points at: one condition says the menu's
    // item and the menu bar's, with one reason.
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    try expectEqualStrings("The latest commit of the branch is checked out already", try why(j, .@"commit.checkout"));
    try expectEqualStrings(
        "The remote has this commit: reset to one that is not pushed",
        try why(j, .@"commit.reset"),
    );
    try expectEqualStrings("The commit has no tag", try why(j, .@"tag.delete"));
    j.send(.dismiss, {});
    // An older commit is not amended.
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try expectEqualStrings("Only the latest commit of the branch can be amended", try why(j, .@"commit.amend"));
}

test "the commit button and the comparison's merge say why they are not offered" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // No changed file is included.
    j.send(.@"changes.includeAll.toggle", {});
    try expectEqualStrings("Include one or more changed files to commit", try why(j, .@"commit.submit"));

    // No branch is compared yet, and then one whose commits the current branch has.
    j.send(.@"branch.compare", {});
    try expectEqualStrings("Choose a branch to compare first", try why(j, .@"compare.merge"));
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const behind_none: t.Compared = .{ .ahead = &.{}, .behind = &.{} };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = behind_none }, j.status(.{}));
    try expectEqualStrings(
        "The current branch has every commit of the branch compared",
        try why(j, .@"compare.merge"),
    );
}
