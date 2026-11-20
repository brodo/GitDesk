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
    try expectEqualStrings("other", (try j.modelOf(.ChangesView)).repository.?);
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
    try j.expectStack(&.{.ChangesView});
    // The first window's list is still open there; demo, picked in the second, brings it forward.
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = demo });
    try expectEqual(0, j.unresolved());
    try expectEqual(2, j.windows().len);
    try expectEqual(first, j.window.?);
    try expectEqualStrings("/r/other", repositoryOf(j, second).?);
    try expectEqualStrings("/r/other", j.core.ofId(second).current.get().?);
    // A new window asked for of a repository open brings its window forward too.
    j.ev = j.eventOf(j.rt.send(first, .@"repository.openInNewWindow", .{ .repository = "/r/other" }, null));
    try expectEqual(2, j.windows().len);
    try expectEqual(second, j.window.?);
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

test "the settings are a window of their own, which Save closes, and the window of the repository stays" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const repository = j.window.?;
    try j.openSettings(.{});
    try expectEqual(2, j.windows().len);
    try j.expectStack(&.{.AppSettingsDialog});
    // Asked again, the window that is open comes forward: there is one.
    j.ev = j.eventOf(j.rt.send(repository, .@"app.settings.open", {}, null));
    try expectEqual(2, j.windows().len);
    j.edit(.{ .AppSettingsDialog = .{ .undoCommit = false } });
    j.send(.@"dialog.submit", {});
    try j.finishEmpty(.@"Op.SaveAppSettings");
    try expectEqual(1, j.windows().len);
    try expectEqual(repository, j.window.?);
    try expect(!j.state().settings.prompts.undoCommit);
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
    j.ev = j.eventOf(j.rt.send(first, .@"app.settings.open", {}, null));
    j.ev = j.eventOf(j.rt.send(first, .@"window.close", {}, null));
    try expect(j.windows()[0].closing);
    j.ev = j.eventOf(j.rt.send(j.windows()[1].id, .@"app.quit", {}, null));
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{}) });
    for (j.windows()) |w| try expect(w.id != first);
}

test "a close while a call of the window runs waits for it, and the other window goes on" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.openInNewWindow", .{ .repository = "/r/other" });
    try j.finishWith(.@"Op.OpenWindow", j.status(.{ .repository = "/r/other" }));
    const second = j.window.?;
    j.send(.@"remote.fetch", {});
    _ = try j.step(.@"Op.Fetch", .@"Git.Fetch");
    j.send(.@"window.close", {});
    // The window waits for its call, closing, and offers nothing.
    const closing = for (j.windows()) |w| {
        if (w.id == second) break w;
    } else return error.TestExpectedWindow;
    try expect(closing.closing);
    try expectEqual(0, closing.actions.len);
    // The other window takes actions meanwhile.
    j.ev = j.eventOf(j.rt.send(first, .@"repositoryList.toggle", {}, null));
    try expect(j.ev == .shown);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = {} });
    try expectEqual(1, j.windows().len);
    try expectEqual(first, j.window.?);
}
