//! Journeys: worktrees. The sidebar lists the worktrees of the current
//! repository; one opens in place of the repository's folder, which keeps it
//! open across a switch and a restart; one that is gone gives way to the
//! repository's own folder; a worktree is added with a branch no other has
//! checked out, and removed if it is linked and not the one open
//! (docs/adr/index.md#0115).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const review = "/r/demo-review";
const old = "/r/old/demo-old";

/// The worktrees of `demo`: itself on main, `review` on feature-x, and `old` without a branch,
/// locked and with its folder gone.
const worktrees = [_]t.WorktreeInfo{
    .{ .path = journey.demo, .branch = "main", .head = "b2", .main = true },
    .{ .path = review, .branch = "feature-x", .head = "f1" },
    .{ .path = old, .head = "a1b2c3d4e5", .locked = true, .prunable = true },
};

/// A session in `demo`, whose status lists its worktrees.
fn withWorktrees() !*Journey {
    const j = try Journey.start(.{});
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{ .worktrees = &worktrees }) });
    return j;
}

/// The status of the worktree `review`, read in it.
fn reviewStatus(j: *Journey) t.Status {
    return j.status(.{ .repository = review, .branch = "feature-x", .changes = &.{}, .worktrees = &worktrees });
}

test "the sidebar names each worktree, what it has checked out, and which one is open" {
    const j = try withWorktrees();
    defer j.destroy();
    const items = (try j.modelOf(.ChangesView)).chrome.sidebar.worktrees;
    try expectEqual(3, items.len);
    try expectEqualStrings(journey.demo, items[0].path);
    try expect(items[0].current);
    try expectEqualStrings("main", items[0].checkedOut);
    try expectEqualStrings("demo-review", items[1].name);
    try expectEqualStrings("feature-x", items[1].checkedOut);
    try expect(!items[1].current);
    try expectEqualStrings("Detached at a1b2c3d", items[2].checkedOut);
    try expect(items[2].locked and items[2].prunable);

    // The menu of the main worktree removes nothing; that of a linked one does.
    j.send(.@"worktree.contextMenu", .{ .worktree = journey.demo });
    try expect(!try j.can(.@"worktree.remove"));
    try expect(try j.can(.@"worktree.showInFinder"));
    j.send(.dismiss, {});
    j.send(.@"worktree.contextMenu", .{ .worktree = review });
    try expect(try j.can(.@"worktree.remove"));
    // Its folder is shown in the file manager, the worktree the params name.
    j.send(.@"worktree.showInFinder", {});
    const shown = (try j.request(.@"Op.OpenExternal")).request.@"Op.OpenExternal";
    try expectEqualStrings(review, shown.fileManager);
}

test "the sidebar lists the worktrees under the branches, and its rows switch and open their menu" {
    // docs/adr/index.md#0225
    const j = try withWorktrees();
    defer j.destroy();
    const rows = (try j.modelOf(.ChangesView)).chrome.sidebar.worktrees;
    try expectEqual(3, rows.len);
    try expectEqualStrings(journey.demo, rows[0].path);
    try expect(rows[0].current);
    try expectEqualStrings("demo-review", rows[1].name);
    try expectEqualStrings("feature-x", rows[1].checkedOut);
    try expect(!rows[1].current);
    try expect(rows[2].locked and rows[2].prunable);
    // The three main views carry them.
    j.send(.@"area.select", .{ .area = .history });
    try expectEqual(3, (try j.modelOf(.HistoryView)).chrome.sidebar.worktrees.len);

    // A row's menu is global. Its first item is withheld on the worktree open, and offered on one
    // whose folder is missing.
    j.send(.@"worktree.contextMenu", .{ .worktree = journey.demo });
    try expect(!try j.can(.@"worktree.switch"));
    j.send(.dismiss, {});
    j.send(.@"worktree.contextMenu", .{ .worktree = old });
    try expect(try j.can(.@"worktree.switch"));
    j.send(.dismiss, {});
    // It switches to the row's worktree.
    j.send(.@"worktree.contextMenu", .{ .worktree = review });
    try j.expectStack(&.{ .HistoryView, .WorktreeContextMenu });
    try expect(try j.can(.@"worktree.switch") and try j.can(.@"worktree.remove"));
    j.send(.@"worktree.switch", {});
    const to = (try j.request(.@"Op.SwitchWorktree")).request.@"Op.SwitchWorktree";
    try expectEqualStrings(journey.demo, to.repository);
    try expectEqualStrings(review, to.worktree.?);
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = reviewStatus(j) });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    try j.expectStack(&.{.ChangesView});
    // Then the issues are read, of the worktree open (docs/adr/0286-issues-are-an-area-of-the-window.md).
    try expectEqualStrings(review, (try j.request(.@"Op.ReadIssues")).subject.?.repository.?);
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    const switched = (try j.modelOf(.ChangesView)).chrome.sidebar.worktrees;
    try expect(!switched[0].current and switched[1].current);
    // The sidebar names the repository by its path in the list, whichever worktree is open: the
    // shell keeps the folders open by it (docs/adr/index.md#0215).
    try expectEqualStrings(journey.demo, (try j.modelOf(.ChangesView)).chrome.sidebar.repository.?);

    // A double click on the row of the worktree open changes nothing, as the area shown stays.
    j.asked.clearRetainingCapacity();
    j.send(.@"worktree.select", .{ .worktree = review });
    try expectEqual(0, j.unresolved());
    try j.expectSteps(&.{});
    try j.expectStack(&.{.ChangesView});

    // A double click on a row of the sidebar switches, with no list open.
    j.send(.@"worktree.select", .{ .worktree = journey.demo });
    const back = (try j.request(.@"Op.SwitchWorktree")).request.@"Op.SwitchWorktree";
    try expectEqual(null, back.worktree);
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = j.status(.{ .worktrees = &worktrees }) });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try expectEqualStrings(journey.demo, j.app.workTree().?);
}

test "the sidebar shows no worktrees while the repository has only its own, nor without one open" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .worktrees = worktrees[0..1] }) });
    try expectEqual(0, (try j.modelOf(.ChangesView)).chrome.sidebar.worktrees.len);
    j.notify(.{ .status = j.status(.{ .worktrees = worktrees[0..2] }) });
    try expectEqual(2, (try j.modelOf(.ChangesView)).chrome.sidebar.worktrees.len);

    const blank = try Journey.start(.{ .blank = true });
    defer blank.destroy();
    try expect(!try blank.can(.@"worktree.select") and !try blank.can(.@"worktree.contextMenu"));
}

test "a worktree opens in place of the repository's folder, and the repository keeps it" {
    const j = try withWorktrees();
    defer j.destroy();
    j.send(.@"worktree.select", .{ .worktree = review });
    const request = try j.request(.@"Op.SwitchWorktree");
    const to = request.request.@"Op.SwitchWorktree";
    try expectEqualStrings(journey.demo, to.repository);
    try expectEqualStrings(review, to.worktree.?);
    // It acts on the worktree it opens, which the saved state names with the repository.
    try expectEqualStrings(review, request.subject.?.repository.?);
    // The status is read in the worktree, of the repository of the list (ADR 0244).
    const read = try j.step(.@"Op.SwitchWorktree", .@"Git.Status");
    try expectEqualStrings(review, read.worktree);
    try expectEqualStrings(journey.demo, read.repository);
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = reviewStatus(j) });
    try expectEqualStrings(review, (try j.step(.@"Op.SwitchWorktree", .@"State.Open")).worktree.?);
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    try j.expectView(.ChangesView);
    try expectEqualStrings("feature-x", j.app.st().branch);

    // The repository is the one of the list; the calls act on the worktree.
    j.send(.@"repositoryList.toggle", {});
    try expectEqualStrings(journey.demo, (try j.shown()).top().view_model.RepositoryListFoldout.current.?);
    j.send(.dismiss, {});
    j.send(.@"remote.fetch", {});
    try expectEqualStrings(review, (try j.request(.@"Op.Fetch")).subject.?.repository.?);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    // The issues are synced with the worktree's remote too.
    try expectEqualStrings(review, (try j.request(.@"Op.Fetch")).subject.?.repository.?);
    try j.answer(.@"Op.Fetch", .{ .@"Git.SyncIssues" = .{} });
    const fetched = try j.step(.@"Op.Fetch", .@"Git.Status");
    try expectEqualStrings(review, fetched.worktree);
    try expectEqualStrings(journey.demo, fetched.repository);
    try j.finishWith(.@"Op.Fetch", reviewStatus(j));
    j.send(.@"repository.showInFinder", {});
    try expectEqualStrings(review, (try j.request(.@"Op.OpenExternal")).request.@"Op.OpenExternal".fileManager);
    try j.finishEmpty(.@"Op.OpenExternal");
    j.send(.@"repository.copyPath", {});
    try expectEqualStrings(review, (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    j.send(.@"repository.copyName", {});
    try expectEqualStrings("demo", (try j.request(.@"Op.CopyToClipboard")).request.@"Op.CopyToClipboard".text);
    try j.finishEmpty(.@"Op.CopyToClipboard");

    // Another repository and back: the repository opens with its worktree.
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    try expectEqual(null, j.app.worktree.get());
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = journey.demo });
    const back = (try j.request(.@"Op.SwitchRepository")).request.@"Op.SwitchRepository";
    try expectEqualStrings(review, back.worktree.?);
    const again = try j.step(.@"Op.SwitchRepository", .@"Git.Status");
    try expectEqualStrings(review, again.worktree);
    try expectEqualStrings(journey.demo, again.repository);
    try j.answer(.@"Op.SwitchRepository", .{ .@"Git.Status" = reviewStatus(j) });
    try j.answer(.@"Op.SwitchRepository", .{ .@"State.Open" = {} });
    try expectEqualStrings(review, j.app.workTree().?);

    // The main worktree is the repository's own folder: none takes its place.
    j.send(.@"worktree.select", .{ .worktree = journey.demo });
    const home = (try j.request(.@"Op.SwitchWorktree")).request.@"Op.SwitchWorktree";
    try expectEqual(null, home.worktree);
    try j.finishWith(.@"Op.SwitchWorktree", j.status(.{ .worktrees = &worktrees }));
    try expectEqualStrings(journey.demo, j.app.workTree().?);
    try expectEqual(null, j.app.openWorktreeOf(journey.demo));
}

test "another worktree opened shows no comparison, no commit and no filter of the one before" {
    // docs/adr/index.md#0153
    const j = try withWorktrees();
    defer j.destroy();
    j.send(.@"changesFilter.open", {});
    j.send(.@"changesFilter.toggle", .{ .filterOption = .new });
    j.send(.dismiss, {});
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    const files: t.LoadedDiff = .{ .files = &.{.{ .path = "app.js", .kind = .modified }} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = files }, j.status(.{ .worktrees = &worktrees }));
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const compared: t.Compared = .{ .ahead = &.{}, .behind = j.status(.{}).commits[0..1] };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = compared }, j.status(.{ .worktrees = &worktrees }));
    try expect((try j.modelOf(.HistoryView)).compare.?.comparing);

    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", reviewStatus(j));
    try expect(!(try j.modelOf(.ChangesView)).filterOptionOn);
    j.send(.@"area.select", .{ .area = .history });
    const model = try j.modelOf(.HistoryView);
    try expect(!model.compare.?.comparing);
    try expectEqual(null, model.files);
    try expect(!j.state().history.comparing);
    try expectEqual(null, j.app.selection.commit_files.get());
    // None is asked for: one that arrives is dropped.
    try expectEqual(null, j.app.history.compare_asked.get());
}

test "a switch whose save fails leaves the window the status it read of the worktree it shows" {
    const j = try withWorktrees();
    defer j.destroy();
    j.send(.@"worktree.select", .{ .worktree = review });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = reviewStatus(j) });
    // A change from outside comes while the saved state is made to name the worktree: the
    // status the watcher read is of the folder still open, and the worktree's changed too.
    const outside = j.status(.{ .worktrees = &worktrees });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    j.notify(.{ .status = outside });
    try expectEqualStrings(review, j.app.workTree().?);
    const before = j.app.status.get().?.version;

    // The repository picked again from the list reads the worktree it keeps open, which is the
    // one shown, and the saved state can't be made to name it.
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = journey.demo });
    try expectEqualStrings(review, (try j.step(.@"Op.SwitchRepository", .@"Git.Status")).worktree);
    const read = j.status(.{ .repository = review, .branch = "feature-x", .ahead = 2, .worktrees = &worktrees });
    try j.answer(.@"Op.SwitchRepository", .{ .@"Git.Status" = read });
    _ = try j.step(.@"Op.SwitchRepository", .@"State.Open");
    try j.fail(.@"Op.SwitchRepository", .{ .name = .@"Repository.Missing", .cause = "/r/demo is gone" });
    // The window shows the worktree it showed, with the status read of it since.
    try expectEqualStrings(review, j.app.workTree().?);
    try expect(j.app.status.get().?.version > before);
    try expectEqual(read.version, j.app.status.get().?.version);
    try expectEqual(.ahead, j.state().repo.remoteStatus);
}

test "the row of the main worktree, read in a linked one, opens the repository itself" {
    const j = try withWorktrees();
    defer j.destroy();
    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", reviewStatus(j));
    try expectEqualStrings(review, j.app.workTree().?);
    // The status read in the worktree names the main one as the list names the repository
    // (ADR 0244), and its row is that of the repository's own folder.
    const items = (try j.modelOf(.ChangesView)).chrome.sidebar.worktrees;
    try expectEqualStrings(journey.demo, items[0].path);
    try expect(!items[0].current);
    j.send(.@"worktree.select", .{ .worktree = items[0].path });
    const home = try j.request(.@"Op.SwitchWorktree");
    try expectEqualStrings(journey.demo, home.request.@"Op.SwitchWorktree".repository);
    try expectEqual(null, home.request.@"Op.SwitchWorktree".worktree);
    const read = try j.step(.@"Op.SwitchWorktree", .@"Git.Status");
    try expectEqualStrings(journey.demo, read.worktree);
    try expectEqualStrings(journey.demo, read.repository);
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = j.status(.{ .worktrees = &worktrees }) });
    const saved = try j.step(.@"Op.SwitchWorktree", .@"State.Open");
    try expectEqualStrings(journey.demo, saved.repository);
    try expectEqual(null, saved.worktree);
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    try expectEqualStrings(journey.demo, j.app.workTree().?);
    try expectEqual(null, j.app.worktree.get());
    try expectEqual(null, j.app.openWorktreeOf(journey.demo));
}

test "a read of the worktree left behind is dropped" {
    const j = try withWorktrees();
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    const id = try j.idOf(.@"Op.LoadDiff");
    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", reviewStatus(j));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    j.resolve(id, .{ .result = .{ .@"Git.Diff" = .{ .path = "app.js" } } });
    j.resolve(id, .{ .result = .{ .@"Git.Status" = j.status(.{ .worktrees = &worktrees }) } });
    try expectEqual(null, j.app.selection.file.get());
    try expectEqualStrings("feature-x", j.app.st().branch); // the status of demo is not taken
    try j.expectRunning(&.{});
}

test "the next start opens the worktree the repository had open, or its own folder if it is gone" {
    const kept = try Journey.begin();
    defer kept.destroy();
    try kept.gitFound(journey.new_git);
    try kept.answer(.@"Op.LoadAppState", .{ .@"State.Read" = kept.saved(.{
        .worktrees = &.{.{ .repository = journey.demo, .worktree = review }},
    }) });
    try kept.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try expectEqualStrings(review, (try kept.step(.@"Op.OpenWindow", .@"Git.Status")).worktree);
    try kept.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = reviewStatus(kept) });
    try expectEqualStrings(journey.demo, kept.app.current.get().?);
    try expectEqualStrings(review, kept.app.workTree().?);

    const gone = try Journey.begin();
    defer gone.destroy();
    try gone.gitFound(journey.new_git);
    try gone.answer(.@"Op.LoadAppState", .{ .@"State.Read" = gone.saved(.{
        .worktrees = &.{.{ .repository = journey.demo, .worktree = "/r/gone" }},
    }) });
    try gone.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try expectEqualStrings("/r/gone", (try gone.step(.@"Op.OpenWindow", .@"Git.Status")).worktree);
    try gone.fail(.@"Op.OpenWindow", .{ .name = .@"Git.Failed", .cause = "not a git repository" });
    try expectEqualStrings(journey.demo, (try gone.step(.@"Op.OpenWindow", .@"Git.Status")).worktree);
    try gone.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = gone.status(.{}) });
    // The saved state names its own folder from now on, so no start tries the worktree again
    // (docs/adr/index.md#0138).
    const own = try gone.step(.@"Op.OpenWindow", .@"State.Open");
    try expectEqualStrings(journey.demo, own.repository);
    try expectEqual(null, own.worktree);
    try gone.answer(.@"Op.OpenWindow", .{ .@"State.Open" = {} });
    try gone.expectView(.ChangesView);
    try expectEqualStrings(journey.demo, gone.app.workTree().?);
    try expectEqual(null, gone.app.openWorktreeOf(journey.demo));
}

test "a switch to a repository whose worktree is gone opens its own folder" {
    const j = try Journey.start(.{ .worktrees = &.{.{ .repository = "/r/other", .worktree = "/r/gone" }} });
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = "/r/other" });
    try expectEqualStrings("/r/gone", (try j.step(.@"Op.SwitchRepository", .@"Git.Status")).worktree);
    try j.fail(.@"Op.SwitchRepository", .{ .name = .@"Git.Failed", .cause = "not a git repository" });
    try expectEqualStrings("/r/other", (try j.step(.@"Op.SwitchRepository", .@"Git.Status")).worktree);
    try j.answer(.@"Op.SwitchRepository", .{ .@"Git.Status" = j.status(.{ .repository = "/r/other" }) });
    // The saved state names its own folder from now on, so no start tries the worktree again
    // (docs/adr/index.md#0138).
    const saved = try j.step(.@"Op.SwitchRepository", .@"State.Open");
    try expectEqualStrings("/r/other", saved.repository);
    try expectEqual(null, saved.worktree);
    try j.answer(.@"Op.SwitchRepository", .{ .@"State.Open" = {} });
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqualStrings("/r/other", j.app.workTree().?);
    try expectEqual(null, j.app.openWorktreeOf("/r/other"));
    // A worktree picked that is gone fails, and the one open stays, in the model and the saved state.
    j.asked.clearRetainingCapacity();
    j.send(.@"worktree.select", .{ .worktree = "/r/gone" });
    try j.fail(.@"Op.SwitchWorktree", .{ .name = .@"Git.Failed", .cause = "not a git repository" });
    try j.expectView(.ErrorDialog);
    try j.expectSteps(&.{.@"Git.Status"});
    try expectEqualStrings("/r/other", j.app.workTree().?);
}

test "a worktree is added with a branch no worktree has checked out" {
    const j = try withWorktrees();
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x", "topic" }, .worktrees = &worktrees }) });
    j.send(.@"worktree.new.open", {});
    const model = (try j.shown()).top().view_model.AddWorktreeDialog;
    try expectEqual(1, model.branches.?.len);
    try expectEqualStrings("topic", model.branches.?[0]);
    j.edit(.{ .AddWorktreeDialog = .{ .name = "fix", .path = "/r", .branch = "feature-x" } });
    try expectEqualStrings("Checked out in /r/demo-review", (try j.form(.AddWorktreeDialog)).errors.branch.?);
    j.edit(.{ .AddWorktreeDialog = .{ .branch = "main" } });
    try expectEqualStrings("Checked out in /r/demo", (try j.form(.AddWorktreeDialog)).errors.branch.?);
    j.edit(.{ .AddWorktreeDialog = .{ .branch = "topic" } });
    try expect((try j.form(.AddWorktreeDialog)).valid());
    j.send(.@"dialog.submit", {});
    const added = (try j.request(.@"Op.AddWorktree")).request.@"Op.AddWorktree";
    try expectEqualStrings("topic", added.branch);
    // A second report of the worktree added comes late, and changes nothing.
    try j.answerTwice(.@"Op.AddWorktree", .{ .@"Git.WorktreeAdd" = {} });
    try j.finishWith(.@"Op.AddWorktree", j.status(.{ .worktrees = &worktrees }));
}

test "a worktree is removed by its own menu, after another's menu and as the list changes" {
    const j = try withWorktrees();
    defer j.destroy();
    // The menu of a linked worktree opened and closed leaves nothing of it to the next menu
    // (docs/adr/index.md#0166).
    j.send(.@"worktree.contextMenu", .{ .worktree = review });
    try expect(try j.can(.@"worktree.remove"));
    j.send(.dismiss, {});
    j.send(.@"worktree.contextMenu", .{ .worktree = journey.demo });
    try expect(!try j.can(.@"worktree.remove"));
    j.send(.dismiss, {});
    j.send(.@"worktree.contextMenu", .{ .worktree = review });
    j.send(.@"worktree.remove", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmRemoveWorktreeDialog });
    // The list changes while it asks: it removes the worktree of its menu.
    const reordered = [_]t.WorktreeInfo{ worktrees[0], worktrees[2], worktrees[1] };
    j.notify(.{ .status = j.status(.{ .worktrees = &reordered }) });
    j.send(.@"dialog.submit", {});
    const removed = (try j.request(.@"Op.RemoveWorktree")).request.@"Op.RemoveWorktree";
    try expectEqualStrings(review, removed.worktree);
    // A second report of the removal comes late, and changes nothing.
    try j.answerTwice(.@"Op.RemoveWorktree", .{ .@"Git.WorktreeRemove" = {} });
    try j.finishWith(.@"Op.RemoveWorktree", j.status(.{ .worktrees = &.{ worktrees[0], worktrees[2] } }));
}

test "a linked worktree is removed by what its row names it, after the prompt" {
    const j = try withWorktrees();
    defer j.destroy();
    j.send(.@"worktree.contextMenu", .{ .worktree = review });
    j.send(.@"worktree.remove", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmRemoveWorktreeDialog }); // Settings › Prompts asks first
    j.send(.@"dialog.submit", {});
    const removed = (try j.request(.@"Op.RemoveWorktree")).request.@"Op.RemoveWorktree";
    try expectEqualStrings(review, removed.worktree);
    try j.finishWith(.@"Op.RemoveWorktree", j.status(.{ .worktrees = worktrees[0..1] }));
    try expectEqual(0, (try j.modelOf(.ChangesView)).chrome.sidebar.worktrees.len);
}

// ---- the commit form of a worktree ----

test "the commit form is of the worktree it was written in, and comes back with it" {
    const j = try withWorktrees();
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Fix the main", .description = "Why." } });
    j.send(.@"commitOptions.open", {});
    j.send(.@"commitOptions.toggle", .{ .option = .bypassHooks });
    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", reviewStatus(j));
    // The worktree opened has a form of its own: empty at first, with no option on.
    try expectEqualStrings("", (try j.form(.CommitMessageForm)).fields.summary.?);
    try expectEqual(0, (try j.modelOf(.ChangesView)).commitOptions.options.len);
    // A summary emptied by hand says it is required, and says so again once it is back.
    j.edit(.{ .CommitMessageForm = .{ .summary = "", .description = "In review." } });
    try expectEqual(.@"error", (try j.form(.CommitMessageForm)).state(.summary));

    j.send(.@"worktree.select", .{ .worktree = journey.demo });
    try j.finishWith(.@"Op.SwitchWorktree", j.status(.{ .worktrees = &worktrees }));
    const back = try j.form(.CommitMessageForm);
    try expectEqualStrings("Fix the main", back.fields.summary.?);
    try expectEqualStrings("Why.", back.fields.description.?);
    try expectEqual(.bypassHooks, (try j.modelOf(.ChangesView)).commitOptions.options[0]);

    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", reviewStatus(j));
    const again = try j.form(.CommitMessageForm);
    try expectEqualStrings("In review.", again.fields.description.?);
    try expectEqual(.@"error", again.state(.summary));
    try expectEqual(0, (try j.modelOf(.ChangesView)).commitOptions.options.len);
}

test "amend mode is of the worktree it began in, and comes back with its message" {
    const head: t.CommitInfo = .{ .sha = "c3", .summary = "Add notes", .pushed = false, .tags = &.{} };
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = &.{head}, .totalCommits = 1, .worktrees = &worktrees }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.amend", {});
    try expect(j.state().repo.amending);

    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", reviewStatus(j));
    // The other worktree amends nothing, and offers no message of the commit amended.
    try expect(!j.state().repo.amending);
    try expectEqual(null, (try j.modelOf(.ChangesView)).amending);
    try expectEqualStrings("", (try j.form(.CommitMessageForm)).fields.summary.?);

    j.send(.@"worktree.select", .{ .worktree = journey.demo });
    const status = j.status(.{ .ahead = 1, .commits = &.{head}, .totalCommits = 1, .worktrees = &worktrees });
    try j.finishWith(.@"Op.SwitchWorktree", status);
    try expect(j.state().repo.amending);
    try expectEqualStrings("Amending: Add notes", (try j.modelOf(.ChangesView)).amending.?);
    try expectEqualStrings("Add notes", (try j.form(.CommitMessageForm)).fields.summary.?);
    // Left, amend mode keeps no draft.
    j.send(.@"amend.stop", {});
    try expectEqual(null, j.core.shared.draftOf(journey.demo));
}

test "a working tree whose HEAD moved while its draft waited comes back out of amend mode" {
    const head: t.CommitInfo = .{ .sha = "c3", .summary = "Add notes", .pushed = false, .tags = &.{} };
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = &.{head}, .totalCommits = 1, .worktrees = &worktrees }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    j.send(.@"commit.amend", {});
    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", reviewStatus(j));
    // The draft left behind amends the commit it began on.
    try expectEqualStrings("c3", j.core.shared.draftOf(journey.demo).?.amends.?);

    // A commit made in a terminal there meanwhile.
    const newer: t.CommitInfo = .{ .sha = "c4", .summary = "Made in a terminal", .pushed = false, .tags = &.{} };
    j.send(.@"worktree.select", .{ .worktree = journey.demo });
    const status = j.status(.{ .ahead = 2, .commits = &.{ newer, head }, .totalCommits = 2, .worktrees = &worktrees });
    try j.finishWith(.@"Op.SwitchWorktree", status);
    try expect(!j.state().repo.amending);
    try expectEqual(null, (try j.modelOf(.ChangesView)).amending);
    // The message stays, and the draft amends nothing.
    try expectEqualStrings("Add notes", (try j.form(.CommitMessageForm)).fields.summary.?);
    try expectEqual(null, j.core.shared.draftOf(journey.demo).?.amends);
}

test "a worktree removed takes its commit form with it" {
    const j = try withWorktrees();
    defer j.destroy();
    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", reviewStatus(j));
    j.edit(.{ .CommitMessageForm = .{ .summary = "Review" } });
    j.send(.@"worktree.select", .{ .worktree = journey.demo });
    try j.finishWith(.@"Op.SwitchWorktree", j.status(.{ .worktrees = &worktrees }));
    try expectEqualStrings("Review", j.core.shared.draftOf(review).?.summary);

    j.send(.@"worktree.contextMenu", .{ .worktree = review });
    j.send(.@"worktree.remove", {});
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.RemoveWorktree", j.status(.{ .worktrees = worktrees[0..1] }));
    try expectEqual(null, j.core.shared.draftOf(review));
}
