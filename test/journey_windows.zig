//! Journeys of windows (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md):
//! a repository opens in a window of its own, one window at most per repository; one picked from
//! the list replaces the one in the window, unless a new window is asked for; the settings and
//! About are windows of their own; a window closes, and the app stays with none.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const t = journey.t;
const demo = journey.demo;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The params of the window `id` of the last event: the repository it is of.
fn repositoryOf(j: *const Journey, id: u64) ?[]const u8 {
    for (j.windows()) |w| if (w.id == id) return w.params.Repository.repository;
    return null;
}

/// The top view of the window `id` of the last event, which the journey need not follow.
fn topOf(j: *const Journey, id: u64) ?M.View {
    for (j.windows()) |w| if (w.id == id) return w.stack[w.stack.len - 1].view;
    return null;
}

test "a repository picked from the list opens in the window, which keeps its id and takes it for its own" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const id = j.window.?;
    try expectEqualStrings(demo, repositoryOf(j, id).?);
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    // The window opens it with the status the switch read: nothing more is read.
    try expectEqual(0, j.unresolved());
    try expectEqual(1, j.windows().len);
    try expectEqual(id, j.window.?);
    try expectEqualStrings("/r/other", repositoryOf(j, id).?);
    try expectEqualStrings("/r/other", j.app.current.get().?);
    try j.expectStack(&.{.ChangesView});
    try expect(!j.state().repo.hasChanges);
    try expectEqualStrings("other", (try j.modelOf(.ChangesView)).chrome.repository.?);
}

test "what a switch read for its window is taken once: a window that opens the repository later reads it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    j.send(.@"window.close", {});
    j.send(.@"window.new", {});
    j.send(.@"repositoryList.open", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try expectEqualStrings("/r/other", (try j.step(.@"Op.OpenWindow", .@"Git.Status")).worktree);
}

test "a repository open in another window comes to the front, and is not opened twice" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try expectEqual(2, j.windows().len);
    const second = j.window.?;
    try expect(second != first);
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/other" }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try j.expectStack(&.{.ChangesView});
    // The first window's list is still open there; demo, picked in the second, brings it forward.
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = demo });
    try expectEqual(0, j.unresolved());
    try expectEqual(2, j.windows().len);
    try expectEqual(first, j.window.?);
    // The list of the second window closed, as it does when a row opens a repository there.
    for (j.windows()) |w| if (w.id == second) try expectEqual(1, w.stack.len);
    try expectEqualStrings("/r/other", repositoryOf(j, second).?);
    try expectEqualStrings("/r/other", j.core.ofId(second).current.get().?);
    // A new window asked for of a repository open brings its window forward too.
    j.sendIn(first, .@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try expectEqual(2, j.windows().len);
    try expectEqual(second, j.window.?);
}

test "Remove of a repository not found that another window opened since brings that window forward" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/other" }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    const second = j.window.?;
    // The first window picks one whose folder is gone, and asks whether to remove it.
    j.sendIn(first, .@"repository.select", .{ .repository = "/r/gone" });
    _ = try j.step(.@"Op.SwitchRepository", .@"Git.Status");
    try j.fail(.@"Op.SwitchRepository", .{ .name = .@"Repository.Missing", .cause = "it doesn't exist" });
    try expectEqual(.RemoveMissingRepositoryDialog, topOf(j, first).?);
    // Its folder is there again, and the second window opens it in a window of its own.
    j.sendIn(second, .@"repositoryList.toggle", {});
    j.sendIn(second, .@"repository.openInNewWindow", .{ .repository = "/r/gone" });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/gone" }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try expectEqual(3, j.windows().len);
    const third = j.window.?;
    const known = j.core.none.repositoryList().len;
    // Remove forgets nothing: the window that shows it comes to the front, and the dialog closes.
    j.sendIn(first, .@"dialog.submit", {});
    try expectEqual(0, j.unresolved());
    try expectEqual(3, j.windows().len);
    try expectEqual(third, j.window.?);
    try expectEqual(known, j.core.none.repositoryList().len);
    try expectEqualStrings("/r/gone", j.core.ofId(third).current.get().?);
    try expect(topOf(j, first).? != .RemoveMissingRepositoryDialog);
}

test "a window that opens a repository while its removal runs opens it after, and GitDesk lists it again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/other" }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    const second = j.window.?;
    // The first window removes one whose folder is gone, and its removal runs.
    j.sendIn(first, .@"repository.select", .{ .repository = "/r/gone" });
    _ = try j.step(.@"Op.SwitchRepository", .@"Git.Status");
    try j.fail(.@"Op.SwitchRepository", .{ .name = .@"Repository.Missing", .cause = "it doesn't exist" });
    j.sendIn(first, .@"dialog.submit", {});
    try expectEqualStrings("/r/gone", (try j.step(.@"Op.RemoveRepository", .@"State.Forget")).repository);
    // Its folder is there again, and the second window opens it in a window of its own meanwhile:
    // a call of the repository, which waits for the removal.
    j.sendIn(second, .@"repositoryList.toggle", {});
    j.sendIn(second, .@"repository.openInNewWindow", .{ .repository = "/r/gone" });
    try expectEqual(3, j.windows().len);
    const third = j.windows()[2].id;
    try expect(!j.rt.awaits(try j.idOf(.@"Op.OpenWindow")));
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    try expect(!listed(j, "/r/gone"));
    try j.finishWith(.@"Op.RemoveRepository", j.status(.{}));
    // The window reads it, and saves it as one GitDesk knows before it opens it.
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{ .repository = "/r/gone" }) });
    try expectEqualStrings("/r/gone", (try j.step(.@"Op.OpenWindow", .@"State.Open")).repository);
    try j.answer(.@"Op.OpenWindow", .{ .@"State.Open" = {} });
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try expectEqual(0, j.unresolved());
    try expect(listed(j, "/r/gone"));
    try expectEqualStrings("/r/gone", j.core.ofId(third).current.get().?);
    try expectEqualStrings(demo, j.core.ofId(first).current.get().?);
    try expectEqualStrings("/r/other", j.core.ofId(second).current.get().?);
}

// ---- what a clone, a create or an add made (ADR 0239) ----
// It opens in the window it was made in, which keeps its id and takes it for its own, with the
// status the call read, as a repository picked from the list does: the window of no repository,
// and one that showed another repository.

/// Clones engine.git into /r from the window the journey follows: git, its status, the saved state,
/// and the issues the window reads as it opens it.
fn cloned(j: *Journey) !void {
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.CloneRepository", j.status(.{ .repository = "/r/engine", .changes = &.{} }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
}

/// Creates /r/notes from the window the journey follows: git init, the first commit, its status,
/// the saved state, and the issues the window reads as it opens it.
fn created(j: *Journey) !void {
    j.send(.@"repository.create.open", {});
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Init" = .{ .path = "/r/notes" } });
    try j.finishWith(.@"Op.CreateRepository", j.status(.{ .repository = "/r/notes", .changes = &.{} }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
}

/// Adds /r/other from a folder in it, from the window the journey follows: git's top of the
/// working tree, its status, the saved state, and the issues the window reads as it opens it.
fn added(j: *Journey) !void {
    j.send(.@"repository.addLocal.open", {});
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = "/r/other/src" } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.TopLevel" = .{ .path = "/r/other" } });
    try j.finishWith(.@"Op.AddLocalRepository", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
}

/// The one window, `id`, took `path` for its own and shows its changes with the status the call
/// read: nothing more is read than its issues, and GitDesk lists it beside `before`.
fn tookMade(j: *Journey, id: u64, path: []const u8, before: usize) !void {
    try expectEqual(0, j.unresolved());
    try expectEqual(1, j.windows().len);
    try expectEqual(id, j.window.?);
    try expectEqualStrings(path, repositoryOf(j, id).?);
    try expectEqualStrings(path, j.app.current.get().?);
    try j.expectStack(&.{.ChangesView});
    try expect(!j.state().repo.hasChanges);
    try expectEqual(before + 1, j.app.repositoryList().len);
    try expect(listed(j, path));
}

test "a clone opens in the window of no repository it was made in" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    const id = j.window.?;
    try expectEqual(null, repositoryOf(j, id));
    try cloned(j);
    try tookMade(j, id, "/r/engine", 0);
}

test "a clone opens in the window of another repository it was made in, in place of that one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const id = j.window.?;
    try cloned(j);
    try tookMade(j, id, "/r/engine", 1);
    try expect(listed(j, demo));
}

test "a new repository opens in the window of no repository it was made in" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    const id = j.window.?;
    try created(j);
    try tookMade(j, id, "/r/notes", 0);
}

test "a new repository opens in the window of another repository it was made in" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const id = j.window.?;
    try created(j);
    try tookMade(j, id, "/r/notes", 1);
}

test "a repository added opens in the window of no repository it was added in" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    const id = j.window.?;
    try added(j);
    try tookMade(j, id, "/r/other", 0);
}

test "a repository added opens in the window of another repository it was added in" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const id = j.window.?;
    try added(j);
    try tookMade(j, id, "/r/other", 1);
    // A new window asked for of the one it showed opens a window of its own.
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = demo });
    try expectEqual(2, j.windows().len);
    try expect(j.window.? != id);
}

test "a repository GitDesk knows, added in the window that shows it, opens there again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const id = j.window.?;
    j.send(.@"repository.addLocal.open", {});
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = demo } });
    j.send(.@"dialog.submit", {});
    j.asked.clearRetainingCapacity();
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.TopLevel" = .{ .path = demo } });
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.Status" = j.status(.{}) });
    // It is recorded already: nothing is saved, and the window reads it anew.
    try j.finishWith(.@"Op.OpenWindow", j.status(.{}));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try j.expectSteps(&.{ .@"Git.Status", .@"Git.Status", .@"Git.Issues" });
    try expectEqual(1, j.windows().len);
    try expectEqual(id, j.window.?);
    try expectEqualStrings(demo, repositoryOf(j, id).?);
    try j.expectStack(&.{.ChangesView});
    try expectEqual(1, j.app.repositoryList().len);
}

test "each window has its own repository, history and selection, and a call of one leaves the other" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/other", .branch = "trunk" }));
    const second = j.window.?;
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    _ = try j.step(.@"Op.LoadDiff", .@"Git.Diff");
    // Each window's model is its own: the selection of the second is not the first's.
    try expectEqualStrings("app.js", j.core.ofId(second).selection.file.get().?);
    try expectEqual(null, j.core.ofId(first).selection.file.get());
    try expectEqualStrings("main", j.core.ofId(first).st().branch);
    try expectEqualStrings("trunk", j.core.ofId(second).st().branch);
    // A status from outside goes to the window of its working tree.
    j.notify(.{ .status = j.status(.{ .branch = "feature-x" }) });
    try expectEqualStrings("feature-x", j.core.ofId(first).st().branch);
    try expectEqualStrings("trunk", j.core.ofId(second).st().branch);
    // Each window watches its own working tree.
    const runs = j.rt.runsOn(j.gpa);
    defer j.gpa.free(runs);
    var watched: usize = 0;
    for (runs) |on| watched += @intFromBool(on.source == .@"Folder.Watch");
    try expectEqual(2, watched);
}

test "the settings are a window of their own, which a change leaves open, and the window of the repository stays" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const repository = j.window.?;
    try j.openSettings(.{});
    try expectEqual(2, j.windows().len);
    try j.expectStack(&.{.AppSettingsDialog});
    // Asked again, the window that is open comes forward: there is one.
    j.sendIn(repository, .@"app.settings.open", {});
    try expectEqual(2, j.windows().len);
    j.edit(.{ .AppSettingsDialog = .{ .undoCommit = false } });
    j.send(.@"settings.apply", .{ .field = .undoCommit });
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(2, j.windows().len);
    try expect(!j.state().settings.prompts.undoCommit);
    // Its close closes it.
    j.send(.@"window.close", {});
    try expectEqual(1, j.windows().len);
    try expectEqual(repository, j.window.?);
}

test "a prompt turned off in a repository's window shows off in the settings open beside it" {
    const j = try Journey.start(.{ .settings = .{ .pane = .prompts } });
    defer j.destroy();
    const repository = j.window.?;
    try j.openSettings(.{});
    const settings = j.window.?;
    try expect(settings != repository);
    try expect((try j.form(.AppSettingsDialog)).fields.discardingChanges.?);
    // In the repository's window, a discard confirmed with "Do not show this message again".
    j.ev = j.eventOf(j.rt.send(repository, .@"changes.file.contextMenu", .{ .path = "notes.txt" }, null));
    j.ev = j.eventOf(j.rt.send(repository, .@"changes.file.discard", {}, null));
    j.ev = j.eventOf(j.rt.send(repository, .@"prompt.dontShowAgain.toggle", {}, null));
    j.ev = j.eventOf(j.rt.send(repository, .@"dialog.submit", {}, null));
    try j.answer(.@"Op.DiscardChanges", .{ .@"State.PromptOff" = {} });
    try expect(!j.state().settings.prompts.discardingChanges);
    // The settings' form shows it off at once, and an edit of another field there keeps it so.
    const form = j.core.ofId(settings).forms.get(.AppSettingsDialog).?;
    try expect(!form.discardingChanges.?);
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));
    j.ev = j.eventOf(j.rt.edit(settings, .{ .AppSettingsDialog = .{ .undoCommit = false } }, null));
    j.ev = j.eventOf(j.rt.send(settings, .@"settings.apply", .{ .field = .undoCommit }, null));
    const saved = (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings".settings.?;
    try expect(!saved.prompts.discardingChanges and !saved.prompts.undoCommit);
}

test "the settings open at the pane shown last, after a restart too" {
    const j = try Journey.start(.{ .settings = .{ .pane = .git } });
    defer j.destroy();
    try j.openSettings(.{});
    var model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqual(.git, model.pane.?);
    try expectEqualStrings("Git", model.title);
    j.send(.@"settings.pane.select", .{ .pane = .prompts });
    try j.finishEmpty(.@"Op.SaveSettings");
    // The next start reads the pane the settings saved.
    const k = try Journey.start(.{ .settings = j.state().settings });
    defer k.destroy();
    try k.openSettings(.{});
    model = (try k.shown()).top().view_model.AppSettingsDialog;
    try expectEqual(.prompts, model.pane.?);
    try expectEqualStrings("Prompts", model.title);
}

test "About is a window of its own, which closes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"app.about.open", {});
    try expectEqual(2, j.windows().len);
    try j.expectStack(&.{.AboutDialog});
    j.send(.@"window.close", {});
    try expectEqual(1, j.windows().len);
    try j.expectStack(&.{.ChangesView});
}

test "a window closes, and with none open the app offers its actions; a new window is the blank slate" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expectEqualStrings("No Repository", M.texts.no_repository);
    j.send(.@"window.close", {});
    try expectEqual(0, j.windows().len);
    try expect(j.ev == .waiting);
    try expect(j.rt.isAvailable(null, .@"window.new"));
    try expect(!j.rt.isAvailable(null, .@"repository.create.open"));
    j.send(.@"window.new", {});
    try expectEqual(1, j.windows().len);
    try j.expectStack(&.{.NoRepositoriesView});
    try expectEqual(null, repositoryOf(j, j.window.?));
    // The list of the blank slate opens a repository in this window.
    j.send(.@"repositoryList.open", {});
    try j.switchToFromList(demo, j.status(.{}));
    try expectEqualStrings(demo, repositoryOf(j, j.window.?).?);
    try j.expectStack(&.{.ChangesView});
}

test "a window closed while it reads its repository closes once the read ends, a quit beside it" {
    const j = try Journey.begin();
    defer j.destroy();
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = j.saved(.{}) });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    const first = j.windows()[0].id;
    j.sendIn(first, .@"app.settings.open", {});
    j.sendIn(first, .@"window.close", {});
    try expect(j.windows()[0].closing);
    j.sendIn(j.windows()[1].id, .@"app.quit", {});
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{}) });
    for (j.windows()) |w| try expect(w.id != first);
}

test "a quit while the windows still read their repositories saves each by the one it opens" {
    const j = try Journey.begin();
    defer j.destroy();
    try j.gitFound(journey.new_git);
    var saved = j.saved(.{});
    saved.repositories = &.{ demo, "/r/other", "/r/gone" };
    saved.windows = &.{ demo, "/r/other" };
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try expectEqual(2, j.windows().len);
    j.sendIn(null, .@"app.quit", {});
    const windows = (try j.step(.@"Op.SaveWindows", .@"State.Windows")).windows;
    try expectEqual(2, windows.len);
    for ([_][]const u8{ demo, "/r/other" }) |path| {
        for (windows) |named| {
            if (std.mem.eql(u8, named, path)) break;
        } else return error.TestExpectedWindowSaved;
    }
}

test "a close while a call of the window runs waits for it, and the other window goes on" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/other" }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    const second = j.window.?;
    j.send(.@"remote.fetch", {});
    _ = try j.step(.@"Op.Fetch", .@"Git.Fetch");
    j.send(.@"window.close", {});
    // The window waits for its call, closing, and offers the quit alone.
    const closing = for (j.windows()) |w| {
        if (w.id == second) break w;
    } else return error.TestExpectedWindow;
    try expect(closing.closing);
    try std.testing.expectEqualSlices(M.Action, &.{.@"app.quit"}, closing.actions);
    // The other window takes actions meanwhile.
    j.sendIn(first, .@"repositoryList.toggle", {});
    try expect(j.ev == .shown);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
    try expectEqual(1, j.windows().len);
    try expectEqual(first, j.window.?);
}

// ---- a close while a call of the window runs (ADR 0237) ----
// The window closes once its call heard how its effect ended: the call reads nothing more, and
// records what it did in the saved state and in the list every window shares; no window opens
// what it made.

/// Closes the window the journey follows, and returns its id: it waits for its call, closing.
fn close(j: *Journey) !u64 {
    const id = j.window.?;
    j.sendIn(id, .@"window.close", {});
    const closing = for (j.windows()) |w| {
        if (w.id == id) break w;
    } else return error.TestExpectedWindow;
    try expect(closing.closing);
    return id;
}

fn listed(j: *const Journey, path: []const u8) bool {
    for (j.core.none.repositoryList()) |known| if (std.mem.eql(u8, known, path)) return true;
    return false;
}

test "a clone whose window closes records the clone once its git ends, and opens no window" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    _ = try close(j);
    try j.answer(.@"Op.CloneRepository", .{ .@"Git.Clone" = .{} });
    try expect((try j.request(.@"Op.CloneRepository")).stopping);
    try expectEqualStrings("/r/engine", (try j.step(.@"Op.CloneRepository", .@"State.Open")).repository);
    try j.answer(.@"Op.CloneRepository", .{ .@"State.Open" = {} });
    try expectEqual(0, j.windows().len);
    try expect(listed(j, "/r/engine"));
    try expectEqual(0, j.unresolved());
}

test "an addition whose window closes records the repository added, and reads no status" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.addLocal.open", {});
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = "/r/other/src" } });
    j.send(.@"dialog.submit", {});
    _ = try close(j);
    j.asked.clearRetainingCapacity();
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.TopLevel" = .{ .path = "/r/other" } });
    try j.answer(.@"Op.AddLocalRepository", .{ .@"State.Open" = {} });
    try j.expectSteps(&.{.@"State.Open"});
    try expectEqual(0, j.windows().len);
    try expect(listed(j, "/r/other"));
}

/// A session whose window has the worktree /r/wt-1 of demo open, and a window of no repository in
/// front of it, where the dialog that adds a repository names demo.
fn addingKnown() !*Journey {
    const j = try Journey.start(.{ .worktrees = &.{.{ .repository = demo, .worktree = "/r/wt-1" }} });
    errdefer j.destroy();
    try expectEqualStrings("/r/wt-1", j.app.workTree().?);
    j.send(.@"window.new", {});
    try j.expectStack(&.{.NoRepositoriesView});
    j.send(.@"repository.addLocal.open", {});
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = demo } });
    j.send(.@"dialog.submit", {});
    j.asked.clearRetainingCapacity();
    return j;
}

test "a repository added that GitDesk knows opens as it is: its window comes forward with its worktree" {
    const j = try addingKnown();
    defer j.destroy();
    const first = j.windows()[0].id;
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.TopLevel" = .{ .path = demo } });
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.Status" = j.status(.{}) });
    // It is recorded already, with the worktree it keeps open: nothing is saved.
    try j.expectSteps(&.{.@"Git.Status"});
    try expectEqual(0, j.unresolved());
    try expectEqual(2, j.windows().len);
    try expectEqual(first, j.window.?);
    try expectEqualStrings("/r/wt-1", j.core.ofId(first).workTree().?);
    try expectEqualStrings("/r/wt-1", j.core.none.openWorktreeOf(demo).?);
    // The dialog of the other window closed.
    for (j.windows()) |w| if (w.id != first) try expectEqual(1, w.stack.len);
}

test "Open Repository of the dialog that creates one brings the window of the repository forward" {
    const j = try Journey.start(.{ .worktrees = &.{.{ .repository = demo, .worktree = "/r/wt-1" }} });
    defer j.destroy();
    const first = j.windows()[0].id;
    j.send(.@"window.new", {});
    j.send(.@"repository.create.open", {});
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "demo", .path = "/r" } });
    j.send(.@"repository.openKnown", {});
    j.asked.clearRetainingCapacity();
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.TopLevel" = .{ .path = demo } });
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.Status" = j.status(.{}) });
    // Nothing is recorded again; its window comes forward with its worktree, and the dialog closes.
    try j.expectSteps(&.{.@"Git.Status"});
    try expectEqual(2, j.windows().len);
    try expectEqual(first, j.window.?);
    try expectEqualStrings("/r/wt-1", j.core.ofId(first).workTree().?);
    for (j.windows()) |w| if (w.id != first) try expectEqual(1, w.stack.len);
}

test "an addition of a repository GitDesk knows whose window closes records nothing" {
    const j = try addingKnown();
    defer j.destroy();
    _ = try close(j);
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.TopLevel" = .{ .path = demo } });
    try j.expectSteps(&.{});
    try expectEqual(0, j.unresolved());
    try expectEqual(1, j.windows().len);
    try expectEqualStrings("/r/wt-1", j.core.none.openWorktreeOf(demo).?);
}

test "a new repository whose window closes is recorded once git made it" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    j.send(.@"repository.create.open", {});
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    _ = try close(j);
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Init" = .{ .path = "/r/notes" } });
    try expectEqualStrings("/r/notes", (try j.step(.@"Op.CreateRepository", .@"State.Open")).repository);
    try j.answer(.@"Op.CreateRepository", .{ .@"State.Open" = {} });
    try expectEqual(0, j.windows().len);
    try expect(listed(j, "/r/notes"));
}

test "a removal whose window closes forgets the repository once its folder is in the trash" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.remove.open", {});
    j.send(.@"repository.remove.submit", .{ .moveToTrash = true });
    _ = try close(j);
    try j.answer(.@"Op.RemoveRepository", .{ .@"Folder.Trash" = {} });
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    try expectEqual(0, j.windows().len);
    try expect(!listed(j, demo));
    try expectEqual(0, j.unresolved());
}

test "a switch whose window closes records what it read, and no window opens it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = "/r/other" });
    _ = try close(j);
    try j.answer(.@"Op.SwitchRepository", .{ .@"Git.Status" = j.status(.{ .repository = "/r/other" }) });
    try expect((try j.request(.@"Op.SwitchRepository")).stopping);
    try j.answer(.@"Op.SwitchRepository", .{ .@"State.Open" = {} });
    try expectEqual(0, j.windows().len);
    try expect(listed(j, "/r/other"));
    try expectEqual(null, j.core.shared.handoff.get());
}

test "a rename whose window closes keeps the alias saved, and reads no status" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.alias.edit", {});
    j.edit(.{ .CreateAliasDialog = .{ .alias = "Demo app" } });
    j.send(.@"dialog.submit", {});
    _ = try close(j);
    j.asked.clearRetainingCapacity();
    try j.answer(.@"Op.SetRepositoryAlias", .{ .@"State.Rename" = {} });
    try j.expectSteps(&.{});
    try expectEqual(0, j.windows().len);
    try expectEqualStrings("Demo app", j.core.shared.aliases.get().?[0].alias);
}

test "a save of the diff settings whose window closes shows diffs as it saved, and reads no status" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    const loaded: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = loaded }, j.status(.{}));
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.layout.set", .{ .layout = .split });
    _ = try close(j);
    j.asked.clearRetainingCapacity();
    // The write runs to its end, and the call hears it: diffs are shown as the saved state says.
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"State.ShowDiffs" = {} });
    try j.expectSteps(&.{});
    try expectEqual(0, j.unresolved());
    try expectEqual(0, j.windows().len);
    try expectEqual(.split, j.core.shared.layout);
}

test "a save of the diff settings under a quit shows diffs as it saved" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    const loaded: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{} };
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = loaded }, j.status(.{}));
    j.send(.@"diffSettings.open", {});
    j.send(.@"diffSettings.hideWhitespace.toggle", {});
    j.sendIn(null, .@"app.quit", {});
    try j.answer(.@"Op.SaveDiffSettings", .{ .@"State.ShowDiffs" = {} });
    try expect(j.core.shared.hide_whitespace);
}

test "a save of the settings whose window closes saves them to the end" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.openSettings(.{});
    j.edit(.{ .AppSettingsDialog = .{ .undoCommit = false } });
    j.send(.@"settings.apply", .{ .field = .undoCommit });
    try j.finishEmpty(.@"Op.SaveSettings");
    j.edit(.{ .AppSettingsDialog = .{ .name = "Ada Lovelace" } });
    j.send(.@"settings.apply", .{ .field = .name });
    _ = try close(j);
    try expectEqual(2, j.windows().len); // closing, until its call is done
    try j.answer(.@"Op.SaveSettings", .{ .@"Git.SetGlobalConfig" = {} });
    try expectEqual(1, j.windows().len);
    try expect(!j.state().settings.prompts.undoCommit);
    try expectEqualStrings("Ada Lovelace", j.core.shared.identity.get().?.name);
}

// ---- the commit form of a working tree ----

test "a message written in one repository is not offered in the next, and is back on the return" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js", .description = "Why." } });
    j.send(.@"commitOptions.open", {});
    j.send(.@"commitOptions.toggle", .{ .option = .signedOffBy });
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other" }));
    try expectEqualStrings("", (try j.form(.CommitMessageForm)).fields.summary.?);
    try expectEqualStrings("", (try j.form(.CommitMessageForm)).fields.description.?);
    try expectEqual(0, (try j.modelOf(.ChangesView)).commitOptions.options.len);

    try j.switchTo(demo, j.status(.{}));
    try expectEqualStrings("Update app.js", (try j.form(.CommitMessageForm)).fields.summary.?);
    try expectEqualStrings("Why.", (try j.form(.CommitMessageForm)).fields.description.?);
    try expectEqual(.signedOffBy, (try j.modelOf(.ChangesView)).commitOptions.options[0]);
    // A message emptied by hand with no option on keeps no draft.
    j.edit(.{ .CommitMessageForm = .{ .summary = "", .description = "" } });
    j.send(.@"commitOptions.open", {});
    j.send(.@"commitOptions.toggle", .{ .option = .signedOffBy });
    try expectEqual(null, j.core.shared.draftOf(demo));
}

test "a window closed keeps the message of its repository, which the window that opens it next shows" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Half done" } });
    j.send(.@"window.close", {});
    j.send(.@"window.new", {});
    j.send(.@"repositoryList.open", {});
    try j.switchToFromList(demo, j.status(.{}));
    try expectEqualStrings("Half done", (try j.form(.CommitMessageForm)).fields.summary.?);
}

test "a commit empties the form of its working tree, and the message of another repository stays" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/other" }));
    const second = j.window.?;
    j.edit(.{ .CommitMessageForm = .{ .summary = "Other's" } });
    // The first window's form is its own.
    try expectEqualStrings("", j.core.ofId(first).draft().summary);
    // The list stays open in the first window, over its form.
    _ = j.rt.send(first, .dismiss, {}, null);
    _ = j.rt.edit(first, .{ .CommitMessageForm = .{ .summary = "Demo's" } }, null);
    try expectEqualStrings("Other's", j.core.ofId(second).draft().summary);
    try expectEqualStrings("Demo's", j.core.ofId(first).draft().summary);
    j.send(.@"commit.submit", {});
    try j.finishWith(.@"Op.Commit", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    try expectEqual(null, j.core.shared.draftOf("/r/other"));
    try expectEqualStrings("Demo's", j.core.shared.draftOf(demo).?.summary);
}

test "a commit whose window closed while it ran empties the form of its working tree" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js" } });
    j.send(.@"commitOptions.open", {});
    j.send(.@"commitOptions.toggle", .{ .option = .bypassHooks });
    j.send(.@"commit.submit", {});
    _ = try j.idOf(.@"Op.Commit");
    // The close waits for the commit: the window's model takes its end, as it would without one.
    j.send(.@"window.close", {});
    try j.finishWith(.@"Op.Commit", j.status(.{ .changes = &.{} }));
    const left = j.core.shared.draftOf(demo).?;
    try expectEqualStrings("", left.summary);
    try expect(left.options.contains(.bypassHooks));
}

test "two windows on one working tree show one commit form" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    const review = "/r/demo-review";
    const worktrees = [_]t.WorktreeInfo{
        .{ .path = demo, .branch = "main", .head = "b2", .main = true },
        .{ .path = review, .branch = "feature-x", .head = "f1" },
    };
    j.notify(.{ .status = j.status(.{ .worktrees = &worktrees }) });
    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", j.status(.{ .repository = review, .worktrees = &worktrees }));
    // The worktree, opened as a repository of its own in another window.
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = review });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = review, .worktrees = &worktrees }));
    const second = j.window.?;
    try expect(second != first);
    j.edit(.{ .CommitMessageForm = .{ .summary = "Reviewed" } });
    try expectEqualStrings("Reviewed", j.core.ofId(first).draft().summary);
    j.send(.@"commitOptions.open", {});
    j.send(.@"commitOptions.toggle", .{ .option = .allowEmpty });
    try expect(j.core.ofId(first).commit_options.contains(.allowEmpty));
}

// The form under the confirmation about hidden changes is not valid through a field that says
// nothing yet: a commit of the other window on its working tree emptied the message, and touched
// none of it. The commit confirmed fails with `Form.Invalid`, and the message shows its error.
test "a message another window's commit emptied under the confirmation shows its error once confirmed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    const review = "/r/demo-review";
    const worktrees = [_]t.WorktreeInfo{
        .{ .path = demo, .branch = "main", .head = "b2", .main = true },
        .{ .path = review, .branch = "feature-x", .head = "f1" },
    };
    j.notify(.{ .status = j.status(.{ .worktrees = &worktrees }) });
    j.send(.@"worktree.select", .{ .worktree = review });
    try j.finishWith(.@"Op.SwitchWorktree", j.status(.{ .repository = review, .worktrees = &worktrees }));
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    j.edit(.{ .CommitMessageForm = .{ .summary = "Reviewed" } });
    j.send(.@"changes.filter", .{ .filter = "app" });
    j.send(.@"commit.submit", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmCommitFilteredChangesDialog });
    // The worktree, opened as a repository of its own in another window, which commits.
    j.sendIn(null, .@"window.new", {});
    const second = j.window.?;
    try expect(second != first);
    j.send(.@"repositoryList.open", {});
    try j.switchToFromList(review, j.status(.{ .repository = review, .worktrees = &worktrees }));
    try expectEqualStrings("Reviewed", (try j.form(.CommitMessageForm)).fields.summary.?);
    j.send(.@"commit.submit", {});
    try j.finishWith(.@"Op.Commit", j.status(.{ .repository = review, .worktrees = &worktrees }));
    // Closed, it leaves the first window in front, whose message is empty and says nothing yet:
    // its form is not valid.
    j.send(.@"window.close", {});
    try expectEqual(first, j.window.?);
    try j.expectStack(&.{ .ChangesView, .ConfirmCommitFilteredChangesDialog });
    const quiet = try j.form(.CommitMessageForm);
    try expectEqualStrings("", quiet.fields.summary.?);
    try expectEqual(null, quiet.errors.summary);
    try expect(!quiet.valid());
    j.send(.@"dialog.submit", {});
    try expectEqual(0, j.unresolved()); // git is asked for nothing
    try j.expectStack(&.{.ChangesView});
    try expectEqual(.@"Form.Invalid", (try j.shown()).@"error".?.name);
    try expectEqualStrings("Required", (try j.form(.CommitMessageForm)).errors.summary.?);
}
