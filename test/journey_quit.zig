//! Journeys of quitting (docs/adr/index.md#0200,
//! docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md):
//! `app.quit` is taken on every view, a dialog and a call that blocks among them, a window that
//! waits for its repository, and with no window; it saves the windows open, one that waits by the
//! repository it opens, while every action
//! is busy, a second quit among them, then with nothing in flight the session ends at once, and
//! with a call in flight the core waits for it: no action is offered, the event says what it
//! waits for in the words of each call, and the session ends once each call has heard its
//! report: it reads nothing after it, and records what it did, a clone whose git ended, a
//! repository removed or one switched to whose status was read, in the saved state before it
//! ends; a switch stopped before its status records nothing
//! (docs/adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The user quits: the repositories open in windows, `open`, are saved first, and then the core
/// quits (docs/adr/0235-what-gitdesk-saves-on-disk.md).
fn quit(j: *Journey, open: []const []const u8) !void {
    j.send(.@"app.quit", {});
    const saved = try j.step(.@"Op.SaveWindows", .@"State.Windows");
    try expectEqual(open.len, saved.windows.len);
    for (open, saved.windows) |want, got| try expectEqualStrings(want, got);
    try j.answer(.@"Op.SaveWindows", .{ .@"State.Windows" = {} });
}

/// The core waits for the calls of `ops`, in that order, each with `words`, and offers nothing.
fn expectQuitting(j: *Journey, ops: []const M.Operation, words: []const []const u8) !void {
    const shown = try j.shown();
    try expect(shown.quit == .waiting);
    try expectEqual(0, shown.actions.len);
    try j.expectRunning(ops);
    for (shown.running, words) |r, doing| {
        try expect(!r.cancellable);
        try expectEqualStrings(doing, r.doing);
    }
}

// Every view accepts the quit, as the machine's test holds of its tables
// (test/gitdesk_machine_test.zig).
test "a dialog takes the quit, and a quit with nothing in flight ends at once" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    try j.expectView(.CloneRepositoryDialog);
    try expect(try j.can(.@"app.quit"));
    try quit(j, &.{journey.demo});
    try expect(j.ev == .finished);
    try expectEqual(0, j.unresolved());
}

test "a quit saves the windows open, the one acted in last last, and none once every window closed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/other" }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try expectEqual(2, j.windows().len);
    // The first window is acted in last: it is saved last, as the one in front.
    j.sendIn(first, .@"repositoryList.toggle", {});
    try quit(j, &.{ "/r/other", journey.demo });
    try expect(j.ev == .finished);

    const none = try Journey.start(.{});
    defer none.destroy();
    none.send(.@"window.close", {});
    try expectEqual(0, none.windows().len);
    // The app stays with no window, and its actions are offered.
    try expect(none.rt.isAvailable(null, .@"window.new"));
    try expect(none.rt.isAvailable(null, .@"app.quit"));
    none.send(.@"app.quit", {});
    const saved = try none.step(.@"Op.SaveWindows", .@"State.Windows");
    try expectEqual(0, saved.windows.len);
}

test "a window of no repository saves nothing, and the windows acted in after it are saved" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"window.new", {});
    try expectEqual(2, j.windows().len);
    // The window of no repository is acted in first, then the one of the repository.
    j.sendIn(first, .@"repositoryList.toggle", {});
    try quit(j, &.{journey.demo});
}

test "a quit during a clone waits for it, from its dialog, and the clone is not opened after it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    const id = try j.idOf(.@"Op.CloneRepository");
    try expect(try j.can(.@"app.quit"));
    try quit(j, &.{journey.demo});
    try expectQuitting(j, &.{.@"Op.CloneRepository"}, &.{"Cloning\u{2026}"});
    try j.expectStack(&.{ .ChangesView, .CloneRepositoryDialog });
    // Nothing but its report gets through: a second quit, an edit, a cancel.
    j.send(.@"app.quit", {});
    try j.expectRejected(.busy);
    j.edit(.{ .CloneRepositoryDialog = .{ .path = "/elsewhere" } });
    try j.expectRejected(.busy);
    j.cancel(id);
    try j.expectRejected(.busy);
    // The executor kills the clone, which ends cancelled; no status is read after it.
    try j.fail(.@"Op.CloneRepository", .{ .name = .Cancelled, .cause = "Op.CloneRepository was cancelled" });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.Clone", .@"State.Windows" });
    try expectEqualStrings(journey.demo, j.app.current.get().?);
}

test "a quit during a clone whose git ends records the clone, told to stop, and reads no status" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    try quit(j, &.{journey.demo});
    try expectQuitting(j, &.{.@"Op.CloneRepository"}, &.{"Cloning\u{2026}"});
    // git had ended: the saved state names the clone, and the executor of that step is told to
    // stop as it starts, which runs a write of the saved state to its end.
    try j.answer(.@"Op.CloneRepository", .{ .@"Git.Clone" = .{} });
    try expectEqualStrings("/r/engine", (try j.step(.@"Op.CloneRepository", .@"State.Open")).repository);
    try expect((try j.request(.@"Op.CloneRepository")).stopping);
    try j.answer(.@"Op.CloneRepository", .{ .@"State.Open" = {} });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.Clone", .@"State.Windows", .@"State.Open" });
    // The list of repositories holds it, and no window opened it: the window shows what it did.
    try expectEqual(2, j.app.repositoryList().len);
    try expectEqualStrings("/r/engine", j.app.repositoryList()[1]);
    try expectEqualStrings(journey.demo, j.app.current.get().?);
}

test "a quit during the removal of the current repository forgets it once its folder is moved" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.addLocal.open", {});
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = "/r/other" } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.TopLevel" = .{ .path = "/r/other" } });
    const other = j.status(.{ .repository = "/r/other", .changes = &.{} });
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.Status" = other });
    try j.answer(.@"Op.AddLocalRepository", .{ .@"State.Open" = {} });
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try expectEqualStrings("/r/other", j.app.current.get().?);
    j.asked.clearRetainingCapacity();
    j.send(.@"repository.remove.open", {});
    j.send(.@"repository.remove.submit", .{ .moveToTrash = true });
    try expectEqualStrings("/r/other", (try j.step(.@"Op.RemoveRepository", .@"Folder.Trash")).path);
    // The window, which took the repository added, is saved with it: the removal has forgotten
    // nothing yet.
    try quit(j, &.{"/r/other"});
    try expect((try j.shown()).quit == .waiting);
    // The folder is in the trash: the saved state forgets the repository, and no status is read.
    // A second report of the trash comes late, and changes nothing.
    try j.answerTwice(.@"Op.RemoveRepository", .{ .@"Folder.Trash" = {} });
    const forget = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try expectEqualStrings("/r/other", forget.repository);
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Folder.Trash", .@"State.Windows", .@"State.Forget" });
    try expectEqual(1, j.app.repositoryList().len);
    try expectEqualStrings(journey.demo, j.app.repositoryList()[0]);
}

/// A removal of the window's repository, with no confirmation, waits for the saved state to forget
/// it as the quit is sent, and the saved state forgets it while the app decides to quit.
fn removedWhileDeciding() !*Journey {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .removingRepositories = false } } });
    errdefer j.destroy();
    j.send(.@"repository.remove.open", {});
    _ = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    j.send(.@"app.quit", {});
    _ = try j.step(.@"Op.SaveWindows", .@"State.Windows");
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    // The model forgot it; the window shows its views as the quit found them.
    try expectEqual(.deciding, (try j.shown()).quit);
    try expect(!j.state().window.repositoryOpen);
    try j.expectStack(&.{.ChangesView});
    return j;
}

test "a removal that ends while the app decides to quit leaves the blank slate once the quit is withdrawn" {
    const j = try removedWhileDeciding();
    defer j.destroy();
    // The save is cancelled: the quit is withdrawn, and the window shows what the model says.
    try j.fail(.@"Op.SaveWindows", .{ .name = .Cancelled, .cause = "killed" });
    const shown = try j.shown();
    try expectEqual(.none, shown.quit);
    try expectEqual(1, shown.withdrawn);
    try j.expectStack(&.{.NoRepositoriesView});
    try expect(!j.state().window.repositoryOpen);
    try expectEqual(0, j.app.repositoryList().len);
}

test "a removal that ends while the app decides to quit is forgotten, and the quit goes on" {
    const j = try removedWhileDeciding();
    defer j.destroy();
    try j.answer(.@"Op.SaveWindows", .{ .@"State.Windows" = {} });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"State.Forget", .@"State.Windows" });
    try expectEqual(0, j.app.repositoryList().len);
}

test "while the quit saves the windows, every action is busy, and a save that fails quits all the same" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .removingRepositories = false } } });
    defer j.destroy();
    j.send(.@"app.quit", {});
    _ = try j.step(.@"Op.SaveWindows", .@"State.Windows");
    const deciding = try j.shown();
    try expectEqual(.deciding, deciding.quit);
    try expectEqual(0, deciding.actions.len);
    try expect(!j.rt.isAvailable(null, .@"app.quit"));
    // A removal with no confirmation, and a second quit, are refused while the windows are saved.
    j.send(.@"repository.remove.open", {});
    try j.expectRejected(.busy);
    j.send(.@"app.quit", {});
    try j.expectRejected(.busy);
    // The save fails; the app quits all the same.
    try j.fail(.@"Op.SaveWindows", .{ .name = .@"Repository.Missing", .cause = "" });
    try expect(j.ev == .finished);
    try expectEqual(1, j.app.repositoryList().len);
}

test "a quit while a window opens its repository is taken, and saves the window by the one it opens" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    // The new window waits for its repository with no view; the quit is taken all the same, and
    // saves both windows, the new one by the repository it opens, which the list doesn't hold yet.
    j.sendIn(null, .@"app.quit", {});
    const saved = try j.step(.@"Op.SaveWindows", .@"State.Windows");
    try expectEqual(2, saved.windows.len);
    try expectEqualStrings(journey.demo, saved.windows[0]);
    try expectEqualStrings("/r/other", saved.windows[1]);
    try j.answer(.@"Op.SaveWindows", .{ .@"State.Windows" = {} });
    try expectEqual(.waiting, j.rt.quitPhase());
    // Its status read, stopping, it records the repository it opened, and the session ends.
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{ .repository = "/r/other" }) });
    try expectEqualStrings("/r/other", (try j.step(.@"Op.OpenWindow", .@"State.Open")).repository);
    try j.answer(.@"Op.OpenWindow", .{ .@"State.Open" = {} });
    try expect(j.ev == .finished);
    try expect(listed(j, "/r/other"));
}

test "a quit while a window opens a repository whose status is killed saves it, and the list doesn't hold it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try quit(j, &.{ journey.demo, "/r/other" });
    // It records nothing: the next start opens the windows of the repositories the list holds.
    try j.fail(.@"Op.OpenWindow", .{ .name = .Cancelled, .cause = "killed" });
    try expect(j.ev == .finished);
    try expect(!listed(j, "/r/other"));
}

test "a quit during a switch whose status is killed records nothing, and the repository before stays" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = "/r/other" });
    try expectEqualStrings("/r/other", (try j.step(.@"Op.SwitchRepository", .@"Git.Status")).worktree);
    try quit(j, &.{journey.demo});
    try expect((try j.shown()).quit == .waiting);
    // The switch wrote nothing and showed nothing: the saved state names what was shown.
    try j.fail(.@"Op.SwitchRepository", .{ .name = .Cancelled, .cause = "killed" });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.Status", .@"State.Windows" });
    try expectEqualStrings(journey.demo, j.app.current.get().?);
}

test "a quit during a switch whose status was read records what opens, told to stop" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = "/r/other" });
    try quit(j, &.{journey.demo});
    try j.answer(.@"Op.SwitchRepository", .{ .@"Git.Status" = j.status(.{ .repository = "/r/other" }) });
    try expectEqualStrings("/r/other", (try j.step(.@"Op.SwitchRepository", .@"State.Open")).repository);
    try expect((try j.request(.@"Op.SwitchRepository")).stopping);
    try j.answer(.@"Op.SwitchRepository", .{ .@"State.Open" = {} });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.Status", .@"State.Windows", .@"State.Open" });
    // The list holds it; the window, quitting, opens nothing.
    try expect(listed(j, "/r/other"));
    try expectEqualStrings(journey.demo, j.app.current.get().?);
}

fn listed(j: *Journey, path: []const u8) bool {
    for (j.app.repositoryList()) |known| if (std.mem.eql(u8, known, path)) return true;
    return false;
}

test "a quit during a commit waits for git, and reads no status after it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js" } });
    j.send(.@"commit.submit", {});
    try j.answer(.@"Op.Commit", .{ .@"Git.ResetIndex" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Add" = {} });
    _ = try j.step(.@"Op.Commit", .@"Git.Commit");
    // The commit blocks the window, and the quit still gets through.
    try expectEqualStrings("Committing\u{2026}", (try j.busy()).?);
    try quit(j, &.{journey.demo});
    try expectQuitting(j, &.{.@"Op.Commit"}, &.{"Committing\u{2026}"});
    try j.answer(.@"Op.Commit", .{ .@"Git.Commit" = {} });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.ResetIndex", .@"Git.Add", .@"Git.Commit", .@"State.Windows" });
}

test "a quit during a pull waits for it and for a read beside it, each with its words" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    _ = try j.step(.@"Op.LoadDiff", .@"Git.Diff");
    try quit(j, &.{journey.demo});
    try expectQuitting(j, &.{ .@"Op.Pull", .@"Op.LoadDiff" }, &.{ "Pulling\u{2026}", "Loading the diff\u{2026}" });
    // The read is killed; the pull, in its merge, runs to its end and reports it.
    try j.fail(.@"Op.LoadDiff", .{ .name = .Cancelled, .cause = "killed" });
    try expectQuitting(j, &.{.@"Op.Pull"}, &.{"Pulling\u{2026}"});
    try j.answer(.@"Op.Pull", .{ .@"Git.Pull" = .{} });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.Pull", .@"Git.Diff", .@"State.Windows" });
}
