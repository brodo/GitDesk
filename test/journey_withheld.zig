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
/// detached with changes; a rebase that waits; a branch without a commit that is not the default
/// one. Those on a branch with a commit have a stash, which the stashed changes' view requires;
/// the others have none, as only a branch with a commit has one (ADR 0247).
const states = [_]Over{
    .{ .remote = false, .published = &.{}, .stash = true },
    .{ .published = &.{"feature-x"}, .stash = true },
    .{ .ahead = 1, .stash = true },
    .{ .behind = 1, .stash = true },
    .{ .ahead = 1, .behind = 1, .stash = true },
    .{ .changes = &.{}, .stash = true },
    .{ .tip = .detached, .branch = "" },
    .{ .tip = .detached, .branch = "", .operation = .rebase },
    .{ .tip = .unborn, .branch = "topic", .commits = &.{}, .totalCommits = 0 },
};

/// The status of `demo` as `over` says, which every view the journeys open here stays open over.
/// The stashed changes' view is visited in the states with a stash alone, the menu of a changed
/// file in those with a change, and the menus of a commit and of a file of commits in those with a
/// commit.
fn visit(j: *Journey, view: M.View) !void {
    for (states) |over| {
        if (view == .StashView and !over.stash) continue;
        if (view == .ChangedFileContextMenu and over.changes.len == 0) continue;
        if (view == .CommittedFileContextMenu and over.commits.len == 0) continue;
        if (view == .CommitContextMenu and over.commits.len == 0) continue;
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
/// no changes. The gutter's menu picks lines of a change, which nothing does while an operation
/// waits (`while_waiting`).
fn visitOpening(j: *Journey, view: M.View, while_waiting: bool, open: *const fn (*Journey) void) !void {
    for (states) |over| {
        if (over.changes.len == 0) continue;
        if (over.operation != null and !while_waiting) continue;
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
    j.notify(.{ .status = j.status(.{ .remote = false, .published = &.{} }) });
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
    j.notify(.{ .status = j.status(.{ .tip = .detached, .branch = "" }) });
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
    try visitOpening(j, .DiffSettingsPopover, true, struct {
        fn open(o: *Journey) void {
            o.send(.@"diffSettings.open", {});
        }
    }.open);
    try visitOpening(j, .DiffGutterContextMenu, false, struct {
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
    // A rebase that starts under the menu of a commit's lines leaves it open.
    j.notify(.{ .status = j.status(.{ .changes = &.{}, .tip = .detached, .branch = "", .operation = .rebase }) });
    try j.expectStack(&.{ .HistoryView, .DiffGutterContextMenu });
    j.send(.dismiss, {});
    j.notify(.{ .status = j.status(.{ .stash = true }) });

    // The stashed changes.
    j.send(.@"area.select", .{ .area = .stash });
    try visit(j, .StashView);
}

/// The reasons the view on top gives for the actions it withholds include each of `reasons`.
fn expectReasons(j: *Journey, reasons: []const M.Reason) !void {
    const withheld = (try j.shown()).withheld;
    for (reasons) |reason| {
        for (withheld) |entry| {
            if (std.meta.eql(entry.reason, reason)) break;
        } else {
            std.debug.print("{t} gives no reason {any}\n", .{ (try j.top()).view, reason });
            return error.TestExpectedWithheld;
        }
    }
}

test "the menu of a file of the area Files says why the global actions are not offered, as the menu bar does" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .files });
    const tree: t.FileTree = .{ .rev = "HEAD", .commit = "b2", .entries = &.{.{ .path = "app.js" }} };
    try j.answer(.@"Op.ShowFiles", .{ .@"Git.Files" = tree });
    try visit(j, .FilesView);
    // The tree read stays while the tree of HEAD is read again, and so does the menu of its file.
    j.send(.@"files.file.contextMenu", .{ .path = "app.js" });
    try visit(j, .TreeFileContextMenu);
    const R = M.Reason;
    j.notify(.{ .status = j.status(.{ .remote = false, .published = &.{}, .stash = true }) });
    try expectReasons(j, &.{ R{ .canFetch = .noRemote }, R{ .canPull = .noRemote } });
    j.notify(.{ .status = j.status(.{ .tip = .detached, .branch = "" }) });
    try expectReasons(j, &.{
        R{ .canUseRemote = .detached },        R{ .canPull = .detached },
        R{ .canPush = .detached },             R{ .canRenameBranch = .detached },
        R{ .canDeleteBranch = .detached },     R{ .onBranchWithCommit = .detached },
        R{ .canRebaseBranch = .detached },     R{ .changesOnBranch = .notOnBranch },
        R{ .checkedStashable = .notOnBranch },
    });
    j.notify(.{ .status = j.status(.{ .tip = .unborn, .branch = "topic", .commits = &.{}, .totalCommits = 0 }) });
    try j.expectView(.TreeFileContextMenu);
    try expectReasons(j, &.{
        R{ .canPull = .unborn },         R{ .canPush = .unborn },
        R{ .canCreateBranch = .unborn }, R{ .canRenameBranch = .unborn },
        R{ .canDeleteBranch = .unborn }, R{ .onBranchWithCommit = .unborn },
        R{ .canRebaseBranch = .unborn },
    });
    // A merge stopped at a conflict, on the branch.
    j.notify(.{ .status = j.status(.{ .operation = .merge, .conflicts = journey.app_js_conflicted, .stash = true }) });
    try j.expectView(.TreeFileContextMenu);
    try expectReasons(j, &.{
        R{ .onBranchWithCommit = .waiting }, R{ .canRebaseBranch = .waiting },
        R{ .changesOnBranch = .conflicted }, R{ .changesPatchable = .conflicted },
        R{ .patchApplicable = .conflicted }, R{ .checkedStashable = .conflicted },
    });
}

test "Stashed Changes closes as HEAD leaves the branch, and gives no reason off one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // git names a stash only on a branch with a commit (ADR 0247): a status read after HEAD was
    // detached, a rebase began or a branch without a commit was checked out names none, and the
    // view that requires one shows the changes in the same message. Before that status, the model
    // holds HEAD on the branch.
    const off_branch = [_]Over{
        .{ .tip = .detached, .branch = "" },
        .{ .tip = .detached, .branch = "", .operation = .rebase },
        .{ .tip = .unborn, .branch = "orphan", .commits = &.{}, .totalCommits = 0 },
    };
    for (off_branch) |over| {
        j.notify(.{ .status = j.status(.{ .stash = true }) });
        j.send(.@"area.select", .{ .area = .stash });
        try j.expectView(.StashView);
        j.notify(.{ .status = j.status(over) });
        try j.expectView(.ChangesView);
    }
}

test "Stashed Changes says a new branch waits for a rebase that waits with HEAD on a branch" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    try j.expectView(.StashView);
    // A rebase stopped at a conflict, and a branch was checked out in a terminal while it waits:
    // HEAD is on a branch with a commit, which has a stash.
    j.notify(.{ .status = j.status(.{ .stash = true, .operation = .rebase }) });
    try j.expectView(.StashView);
    for ((try j.shown()).withheld) |entry| {
        if (std.meta.eql(entry.reason, M.Reason{ .canCreateBranch = .rebasing })) break;
    } else return error.TestExpectedWithheld;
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
    j.send(.@"area.select", .{ .area = .history });
    try expectEqualStrings("Choose a branch to compare first", try why(j, .@"compare.merge"));
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const behind_none: t.Compared = .{ .ahead = &.{}, .behind = &.{} };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = behind_none }, j.status(.{}));
    try expectEqualStrings(
        "The current branch has every commit of the branch compared",
        try why(j, .@"compare.merge"),
    );
}

test "the comparison's field says why it is not offered in a repository of one branch" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    try expect(try j.can(.@"compare.branch.select"));
    j.notify(.{ .status = j.status(.{ .branches = &.{"main"} }) });
    try expectEqualStrings("The repository has no other branch to compare with", try why(j, .@"compare.branch.select"));
}

test "on a detached HEAD the remote's button says Publish branch, dimmed, and Push and Pull say why" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .tip = .detached, .branch = "" }) });
    // GitHub Desktop's `detachedHeadButton`: "Publish branch", disabled, "Cannot publish detached HEAD".
    const button = (try j.modelOf(.ChangesView)).chrome.remote;
    try expectEqual(t.RemoteAction.publish, button.action);
    try expectEqualStrings("Publish branch", button.title);
    try expectEqualStrings("Cannot publish detached HEAD", try why(j, .@"remote.primary"));
    try expectEqualStrings("HEAD is detached: check out a branch to push it", try why(j, .@"remote.push"));
    try expectEqualStrings("HEAD is detached: check out a branch to pull into it", try why(j, .@"remote.pull"));
    try expect(try j.can(.@"remote.fetch"));
    // No text names HEAD as a branch: the commit button commits to none, and the branch's label
    // names the commit HEAD is at, as GitHub Desktop's do.
    const changes = try j.modelOf(.ChangesView);
    try expectEqualStrings("Commit", changes.commitButton);
    try expectEqualStrings("On b2", changes.branchLabel.?);
    // Sent all the same, nothing is published.
    j.send(.@"remote.primary", {});
    try j.expectRejected(.not_available);
    try expectEqual(0, j.unresolved());
    // A fetch names no branch, and fetches the remote the repository has without one.
    j.send(.@"remote.fetch", {});
    try expectEqual(null, (try j.step(.@"Op.Fetch", .@"Git.Fetch")).branch);
    try j.finishWith(.@"Op.Fetch", j.status(.{ .tip = .detached, .branch = "" }));

    // A rebase that waits leaves HEAD detached, and the button says so, as GitHub Desktop's does.
    j.notify(.{ .status = j.status(.{ .tip = .detached, .branch = "", .operation = .rebase }) });
    try expectEqualStrings("Rebase in progress", try why(j, .@"remote.primary"));
    try expectEqualStrings("Continue or abort the rebase first", try why(j, .@"remote.push"));
}

test "on a branch without a commit the remote's button fetches, and Push and Pull say why" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{
        .tip = .unborn,
        .branches = &.{},
        .published = &.{},
        .commits = &.{},
        .totalCommits = 0,
    }) });
    // GitHub Desktop's button fetches on an unborn branch (`TipState.Unborn`).
    const button = (try j.modelOf(.ChangesView)).chrome.remote;
    try expectEqual(t.RemoteAction.fetch, button.action);
    try expectEqualStrings("Fetch origin", button.title);
    try expectEqualStrings("The branch has no commits yet: commit to it first", try why(j, .@"remote.push"));
    try expectEqualStrings(
        "The branch has no commits yet: commit to it and publish it first",
        try why(j, .@"remote.pull"),
    );
    j.send(.@"remote.primary", {});
    _ = try j.step(.@"Op.Fetch", .@"Git.Fetch");

    // Without a remote, the button adds one, as GitHub Desktop's publishes the repository.
    const k = try Journey.start(.{});
    defer k.destroy();
    k.notify(.{ .status = k.status(.{
        .tip = .unborn,
        .remote = false,
        .branches = &.{},
        .published = &.{},
        .commits = &.{},
    }) });
    try expectEqual(t.RemoteAction.addRemote, (try k.modelOf(.ChangesView)).chrome.remote.action);
    try expect(try k.can(.@"remote.primary"));
    try expectEqualStrings("The branch has no commits yet: commit to it first", try why(k, .@"remote.push"));
}

test "while a fetch runs in the background, Fetch, Pull and Push wait for it and say so" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .behind = 1 }) });
    try expect(try j.can(.@"remote.fetch"));
    try expect(try j.can(.@"remote.pull"));
    try j.startTask(.AutoFetch);
    _ = try j.step(.@"Op.Fetch", .@"Git.Fetch");
    const busy = "Wait for the operation with the remote to finish";
    try expectEqualStrings(busy, try why(j, .@"remote.fetch"));
    try expectEqualStrings(busy, try why(j, .@"remote.pull"));
    try expectEqualStrings(busy, try why(j, .@"remote.push"));
    try expectEqualStrings("Hang on\u{2026}", try why(j, .@"remote.primary"));
    j.send(.@"remote.fetch", {});
    try j.expectRejected(.not_available);
    try j.finishWith(.@"Op.Fetch", j.status(.{ .ahead = 1 }));
    try expect(try j.can(.@"remote.fetch"));
    try expect(try j.can(.@"remote.push"));
}

test "the items of the current branch follow what HEAD is on, as GitHub Desktop's Branch menu does" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // A detached HEAD: a branch is made from it, and nothing else acts on the current branch.
    j.notify(.{ .status = j.status(.{ .tip = .detached, .branch = "" }) });
    try expect(try j.can(.@"branch.new.open"));
    try expectEqualStrings("HEAD is detached: check out a branch to rename it", try why(j, .@"branch.rename.open"));
    try expectEqualStrings("HEAD is detached: check out a branch to delete it", try why(j, .@"branch.delete.open"));
    const merge_into = "HEAD is detached: check out a branch to merge into";
    try expectEqualStrings(merge_into, try why(j, .@"branch.merge.open"));
    try expectEqualStrings(merge_into, try why(j, .@"branch.squashMerge.open"));
    try expectEqualStrings("HEAD is detached: check out a branch to rebase it", try why(j, .@"branch.rebase.open"));
    try expect(!try j.can(.@"branch.updateFromDefault"));
    // A row's menu renames and deletes its own branch.
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    try expect(try j.can(.@"branch.rename.open"));
    try expect(try j.can(.@"branch.delete.open"));
    j.send(.dismiss, {});

    // A rebase that waits.
    j.notify(.{ .status = j.status(.{ .tip = .detached, .branch = "", .operation = .rebase }) });
    const rebase_waits = "Continue or abort the rebase first";
    try expectEqualStrings(rebase_waits, try why(j, .@"branch.new.open"));
    try expectEqualStrings(rebase_waits, try why(j, .@"branch.rename.open"));
    try expectEqualStrings(rebase_waits, try why(j, .@"branch.merge.open"));

    // A branch without a commit.
    j.notify(.{ .status = j.status(.{ .tip = .unborn, .branch = "topic", .commits = &.{}, .totalCommits = 0 }) });
    const no_commits = "The branch has no commits yet: commit to it first";
    try expectEqualStrings(
        "The branch has no commits yet: a new branch starts at a commit",
        try why(j, .@"branch.new.open"),
    );
    try expectEqualStrings(no_commits, try why(j, .@"branch.rename.open"));
    try expectEqualStrings(no_commits, try why(j, .@"branch.delete.open"));
    try expectEqualStrings(no_commits, try why(j, .@"branch.rebase.open"));
    try expect(!try j.can(.@"branch.updateFromDefault"));

    // The default branch, published, is not renamed; one not published is.
    j.notify(.{ .status = j.status(.{}) });
    try expectEqualStrings("The default branch is published and can't be renamed", try why(j, .@"branch.rename.open"));
    j.notify(.{ .status = j.status(.{ .published = &.{"feature-x"} }) });
    try expect(try j.can(.@"branch.rename.open"));
    try expect(try j.can(.@"branch.merge.open"));
}

test "Stash All Changes and the stashes before a rewrite leave conflicted files alone" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const conflicts: []const t.Conflict = &.{.{ .path = "app.js", .head = .modified, .incoming = .modified }};
    j.notify(.{ .status = j.status(.{ .operation = .merge, .conflicts = conflicts }) });
    try expectEqualStrings("Resolve 1 conflicted file first", try why(j, .@"changes.stashAll"));
    // Resolved, the merge still waits.
    j.notify(.{ .status = j.status(.{ .operation = .merge }) });
    try expectEqualStrings("Continue or abort the merge first", try why(j, .@"changes.stashAll"));

    // The conflicts a restore of the stash left: a pull that rebases is not preceded by a stash,
    // which git refuses over them; git's refusal of the pull says why.
    const left: Over = .{ .operation = .conflictsLeft, .conflicts = conflicts, .pullRebases = true, .behind = 1 };
    j.notify(.{ .status = j.status(left) });
    try expectEqualStrings("Resolve 1 conflicted file first", try why(j, .@"changes.stashAll"));
    j.send(.@"remote.pull", {});
    try j.expectView(.ChangesView);
    _ = try j.step(.@"Op.Pull", .@"Git.Pull");
}
