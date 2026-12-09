//! Journeys: a request from outside GitDesk, from the command line tool or a folder the Dock or
//! `open` hands the app, and the command line tool's install
//! (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md). The request is the app's
//! action; `Git.Locate` says what its folder holds; the window of the repository it found comes to
//! the front, or opens, and shows what it asks for.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const M = journey.M;
const demo = journey.demo;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// Sends the URL `url` of the command line tool to the app, and answers its `Git.Locate` with
/// `found`. What it asked `Git.Locate` is copied to the journey's arena, as the call's ends with it.
fn arrive(j: *Journey, url: []const u8, found: t.Located) !t.LocateRequest {
    j.sendIn(null, .@"app.openRequest", .{ .url = url });
    const step = try j.step(.@"Op.OpenFromOutside", .@"Git.Locate");
    const a = j.arena.allocator();
    const asked: t.LocateRequest = .{
        .path = try a.dupe(u8, step.path),
        .look = step.look,
        .ref = if (step.ref) |ref| try a.dupe(u8, ref) else null,
    };
    try j.answer(.@"Op.OpenFromOutside", .{ .@"Git.Locate" = found });
    return asked;
}

test "gitdesk in a folder of a repository open brings its window to the front as it is" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const asked = try arrive(j, "x-gitdesk://open?path=/r/demo/src", .{ .top = demo });
    try expectEqualStrings("/r/demo/src", asked.path);
    try expectEqual(.folder, asked.look);
    try expectEqual(1, j.windows().len);
    try j.expectStack(&.{.ChangesView});
    try j.expectRunning(&.{});
}

test "gitdesk over the list of repositories with a filter keeps it, and its text stays as history shows" {
    const j = try Journey.start(.{ .repositories = &.{ demo, "/r/engine" } });
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repositoryList.filter", .{ .filter = "eng" });
    try j.expectStack(&.{ .ChangesView, .RepositoryListFoldout });
    // The window comes to the front as it is, the list open with its text.
    _ = try arrive(j, "x-gitdesk://open?path=/r/demo", .{ .top = demo });
    try j.expectStack(&.{ .ChangesView, .RepositoryListFoldout });
    try expectEqualStrings("eng", (try j.modelOf(.RepositoryListFoldout)).filter);
    try j.expectRunning(&.{});
    // A request that shows the history closes it; the text is there the next time it opens.
    _ = try arrive(j, "x-gitdesk://open?path=/r/demo&show=history", .{ .top = demo });
    try j.expectView(.HistoryView);
    j.send(.@"repositoryList.open", {});
    try expectEqualStrings("eng", (try j.modelOf(.RepositoryListFoldout)).filter);
    try expectEqual(1, (try j.modelOf(.RepositoryListFoldout)).sections[0].repositories.len);
}

test "gitdesk history in a linked worktree switches the window to it and shows its branch's history" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const listed = [_]t.WorktreeInfo{
        .{ .path = demo, .branch = "main", .head = "b2", .main = true },
        .{ .path = "/r/wt-2", .branch = "fix", .head = "c3" },
    };
    j.notify(.{ .status = j.status(.{ .worktrees = &listed }) });
    _ = try arrive(j, "x-gitdesk://open?path=/r/wt-2/src&show=history", .{ .top = "/r/wt-2", .main = demo });
    try expectEqual(1, j.windows().len);
    // The worktree opens as Repository › Worktrees opens it, before the history is shown.
    try expectEqual(t.Arrival.worktree, j.state().window.arrival);
    const opens = (try j.request(.@"Op.ArriveInWorktree")).request.@"Op.ArriveInWorktree";
    try expectEqualStrings(demo, opens.repository);
    try expectEqualStrings("/r/wt-2", opens.worktree.?);
    try expectEqualStrings("/r/wt-2", (try j.step(.@"Op.ArriveInWorktree", .@"Git.Status")).worktree);
    try j.answer(.@"Op.ArriveInWorktree", .{ .@"Git.Status" = j.status(.{
        .repository = "/r/wt-2",
        .branch = "fix",
        .worktrees = &listed,
    }) });
    try expectEqualStrings("/r/wt-2", (try j.step(.@"Op.ArriveInWorktree", .@"State.Open")).worktree.?);
    try j.answer(.@"Op.ArriveInWorktree", .{ .@"State.Open" = {} });
    try expectEqualStrings("/r/wt-2", j.app.workTree().?);
    // The history is the worktree's: of the branch checked out there. Its issues are read beside it.
    try j.expectView(.HistoryView);
    try j.answer(.@"Op.ReadArrivedIssues", .{ .@"Git.Issues" = .{} });
    try expectEqualStrings("fix", j.app.st().branch);
    try expectEqual(t.Arrival.none, j.state().window.arrival);
    try j.expectRunning(&.{});

    // gitdesk in the repository's own folder switches back to it.
    _ = try arrive(j, "x-gitdesk://open?path=/r/demo", .{ .top = demo });
    try expectEqual(null, (try j.request(.@"Op.ArriveInWorktree")).request.@"Op.ArriveInWorktree".worktree);
    try j.finishWith(.@"Op.ArriveInWorktree", j.status(.{ .worktrees = &listed }));
    try j.answer(.@"Op.ReadArrivedIssues", .{ .@"Git.Issues" = .{} });
    try j.expectRunning(&.{});
    try expectEqualStrings(demo, j.app.workTree().?);
    try expectEqual(t.Arrival.none, j.state().window.arrival);
}

test "gitdesk blame shows the file in the area Files, each line beside the commit that last changed it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const asked = try arrive(j, "x-gitdesk://open?path=/r/demo/src/app.js&show=blame", .{
        .top = demo,
        .file = "src/app.js",
    });
    try expectEqual(.file, asked.look);
    try j.expectView(.FilesView);
    const shown = (try j.request(.@"Op.ShowFiles")).request.@"Op.ShowFiles";
    try expectEqualStrings("src/app.js", shown.path.?);
    try expectEqualStrings("src/app.js", j.app.files.selected.get().?);
    try expectEqualStrings("HEAD", (try j.step(.@"Op.ShowFiles", .@"Git.Files")).rev);
    // Shown once.
    try expectEqual(t.Arrival.none, j.state().window.arrival);
}

test "gitdesk history shows the history of the branch checked out in the repository's window" {
    const j = try Journey.start(.{});
    defer j.destroy();
    _ = try arrive(j, "x-gitdesk://open?path=/r/demo&show=history", .{ .top = demo });
    try j.expectView(.HistoryView);
    try j.expectRunning(&.{});
}

test "gitdesk history of a branch shows that branch's history, and of none, the window's error" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const asked = try arrive(j, "x-gitdesk://open?path=/r/demo&show=history&ref=feature-x", .{
        .top = demo,
        .branch = true,
    });
    try expectEqual(.branch, asked.look);
    try expectEqualStrings("feature-x", asked.ref.?);
    const log = try j.step(.@"Op.Arrive", .@"Git.Log");
    try expectEqualStrings("refs/heads/feature-x", log.from);
    try j.answer(.@"Op.Arrive", .{ .@"Git.Log" = .{ .commits = &.{}, .total = 0 } });
    try j.expectView(.HistoryView);

    _ = try arrive(j, "x-gitdesk://open?path=/r/demo&show=history&ref=feature%2Fy", .{ .top = demo });
    try j.expectView(.ErrorDialog);
    try expectEqualStrings("There is no branch \"feature/y\" in demo.", (try j.modelOf(.ErrorDialog)).message);
}

test "gitdesk commit selects the commit in the history that holds it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const asked = try arrive(j, "x-gitdesk://open?path=/r/demo&show=commit&ref=HEAD~1", .{
        .top = demo,
        .sha = "a1",
        .inHead = true,
    });
    try expectEqual(.commit, asked.look);
    const diff = try j.step(.@"Op.Arrive", .@"Git.Diff");
    _ = diff;
    try j.answer(.@"Op.Arrive", .{ .@"Git.Diff" = .{ .path = "app.js" } });
    try j.expectView(.HistoryView);
    try expectEqualStrings("a1", j.app.selectedCommit().?);
}

test "a commit no local branch holds is the window's error" {
    const j = try Journey.start(.{});
    defer j.destroy();
    _ = try arrive(j, "x-gitdesk://open?path=/r/demo&show=commit&ref=c3", .{ .top = demo, .sha = "c3" });
    try j.expectView(.ErrorDialog);
}

test "a folder in no repository of the list opens Add Local Repository with the folder" {
    const j = try Journey.start(.{});
    defer j.destroy();
    _ = try arrive(j, "x-gitdesk://open?path=/r/elsewhere", .{ .top = "/r/elsewhere" });
    try expectEqual(2, j.windows().len);
    try j.expectView(.AddLocalRepositoryDialog);
    try expectEqualStrings("/r/elsewhere", (try j.form(.AddLocalRepositoryDialog)).fields.path.?);
}

test "a folder from the Dock opens as gitdesk does, and gitdesk clone opens Clone with the URL" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    j.sendIn(null, .@"app.openFolder", .{ .path = "/r/demo" });
    try expectEqualStrings("/r/demo", (try j.step(.@"Op.OpenFromOutside", .@"Git.Locate")).path);
    try j.answer(.@"Op.OpenFromOutside", .{ .@"Git.Locate" = .{} });
    try j.expectView(.AddLocalRepositoryDialog);
    j.send(.@"dialog.cancel", {});

    j.sendIn(null, .@"app.openRequest", .{ .url = "x-gitdesk://clone?url=https%3A//example.com/a.git" });
    try j.expectView(.CloneRepositoryDialog);
    try expectEqualStrings("https://example.com/a.git", (try j.form(.CloneRepositoryDialog)).fields.source.?);
}

test "a folder from the Dock that git can't look into says why, and opens nothing" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    j.sendIn(null, .@"app.openFolder", .{ .path = "/r/locked" });
    try j.fail(.@"Op.OpenFromOutside", .{ .name = .@"Git.Failed", .cause = "Permission denied" });
    // It acted in no window: the app says it, over the window that is there.
    try expect(j.last.?.app_error_model != null);
    try expectEqual(1, j.windows().len);
    try j.expectStack(&.{.NoRepositoriesView});
    try expectEqual(0, j.unresolved());
}

/// Hands the folder of the repository open in `repository` to the app in the window `in`, and
/// answers its `Git.Locate`: the window of the repository comes to the front as it is.
fn handFolder(j: *Journey, in: u64, repository: u64) !void {
    j.sendIn(in, .@"app.openFolder", .{ .path = demo });
    try expectEqualStrings(demo, (try j.step(.@"Op.OpenFromOutside", .@"Git.Locate")).path);
    try j.answer(.@"Op.OpenFromOutside", .{ .@"Git.Locate" = .{ .top = demo } });
    try expectEqual(repository, j.window.?);
    try j.expectStack(&.{.ChangesView});
}

test "a folder from the Dock over About, Keyboard Shortcuts or the settings brings its window to the front" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const repository = j.window.?;
    // About comes to the front as it was left, over the window of the repository.
    j.send(.@"app.about.open", {});
    try j.expectStack(&.{.AboutDialog});
    try handFolder(j, j.window.?, repository);
    j.send(.@"app.about.open", {});
    j.send(.@"about.releaseNotes.open", {});
    try j.expectStack(&.{ .AboutDialog, .ReleaseNotesDialog });
    try handFolder(j, j.window.?, repository);
    j.send(.@"app.about.open", {});
    j.send(.@"dialog.cancel", {});
    j.send(.@"about.notices.open", {});
    try j.expectStack(&.{ .AboutDialog, .ThirdPartyNoticesDialog });
    try handFolder(j, j.window.?, repository);

    j.send(.@"app.keyboardShortcuts.open", {});
    try j.expectStack(&.{.KeyboardShortcutsDialog});
    try handFolder(j, j.window.?, repository);

    try j.openSettings(.{});
    try handFolder(j, j.window.?, repository);
    j.send(.@"app.settings.open", {});
    j.send(.@"customTools.open", {});
    try j.expectStack(&.{ .AppSettingsDialog, .CustomToolsDialog });
    try handFolder(j, j.window.?, repository);
}

test "a folder from the Dock over the start's error offers to add the repository it holds" {
    const j = try Journey.begin();
    defer j.destroy();
    try j.gitFound(journey.new_git);
    try j.fail(.@"Op.LoadAppState", .{ .name = .@"Git.Failed", .cause = "the settings can't be read" });
    try j.expectView(.StartErrorView);
    j.sendIn(j.window, .@"app.openFolder", .{ .path = demo });
    try expectEqualStrings(demo, (try j.step(.@"Op.OpenFromOutside", .@"Git.Locate")).path);
    try j.answer(.@"Op.OpenFromOutside", .{ .@"Git.Locate" = .{ .top = demo } });
    // The start read no list of repositories, which knows none: the window adds it.
    try expectEqual(1, j.windows().len);
    try j.expectView(.AddLocalRepositoryDialog);
    try expectEqualStrings(demo, (try j.form(.AddLocalRepositoryDialog)).fields.path.?);
}

test "a folder from the Dock over a repository gone opens its repository" {
    const j = try Journey.begin();
    defer j.destroy();
    var saved = j.saved(.{});
    saved.repositories = &.{ "/r/gone", demo };
    saved.windows = &.{"/r/gone"};
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    _ = try j.step(.@"Op.OpenWindow", .@"Git.Status");
    try j.fail(.@"Op.OpenWindow", .{ .name = .@"Repository.Missing", .cause = "it doesn't exist" });
    try j.expectView(.MissingRepositoryView);
    j.sendIn(j.window, .@"app.openFolder", .{ .path = demo });
    try expectEqualStrings(demo, (try j.step(.@"Op.OpenFromOutside", .@"Git.Locate")).path);
    try j.answer(.@"Op.OpenFromOutside", .{ .@"Git.Locate" = .{ .top = demo } });
    // A window of its own opens on it, beside the one whose repository is gone.
    try expectEqual(2, j.windows().len);
    try expectEqualStrings(demo, (try j.step(.@"Op.OpenWindow", .@"Git.Status")).worktree);
}

test "a URL the app can't read is the app's error" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.sendIn(null, .@"app.openRequest", .{ .url = "x-gitdesk://blame?path=/r/demo" });
    const model = j.last.?.app_error_model.?;
    try expectEqualStrings("Couldn't Open in GitDesk", model.title);
}

test "Install Command Line Tool… links the tool and says where it is" {
    var given: journey.App.Given = .every(journey.started);
    given.command_line_tool = .{ .tool = "/Applications/GitDesk.app/Contents/Helpers/gitdesk", .link = "/x/gitdesk" };
    const j = try Journey.start(.{ .given = given });
    defer j.destroy();
    j.send(.@"commandLineTool.install", {});
    const asked = try j.step(.@"Op.InstallCommandLineTool", .@"CommandLineTool.Install");
    try expectEqualStrings("/x/gitdesk", asked.link);
    try j.answer(.@"Op.InstallCommandLineTool", .{ .@"CommandLineTool.Install" = .{ .installed = true } });
    try j.expectView(.CommandLineToolInstalledDialog);
    const model = try j.modelOf(.CommandLineToolInstalledDialog);
    try expectEqualStrings("Command Line Tool Installed", model.title);
    j.send(.@"dialog.submit", {});
    try j.expectView(.ChangesView);
}

test "a shell that ships no command line tool offers no install" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(!try j.can(.@"commandLineTool.install"));
}
