//! Journeys: the notice, which says that a call failed with no dialog to say so. Every view of a
//! window that shows a working tree carries it; a window of none holds none.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const offline = "Couldn't fetch: offline";

/// An automatic fetch fails: the window's notice says so.
fn fetchFails(j: *Journey) !void {
    try j.startTask(.AutoFetch);
    try j.failWith(.@"Op.Fetch", .{ .name = .@"Git.Failed", .cause = "offline" }, j.status(.{}));
    try expectEqualStrings(offline, j.app.notice.get().?.text);
}

/// The next automatic fetch works: the notice it set goes.
fn fetchWorks(j: *Journey) !void {
    try j.startTask(.AutoFetch);
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try expectEqual(null, j.app.notice.get());
}

test "the error dialog shows the notice the window holds, which goes once the call that set it works" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try fetchFails(j);
    j.send(.@"changes.stashAll", {});
    try j.failWith(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "no" }, j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    const shown = try j.shown();
    try expectEqualStrings(offline, shown.top().view_model.ErrorDialog.notice.?.text);
    try expectEqualStrings(offline, shown.modelOf(.ChangesView).?.notice.?.text);
    // The fetch works while the dialog is open: the notice goes from it.
    try fetchWorks(j);
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    try expectEqual(null, (try j.shown()).top().view_model.ErrorDialog.notice);
}

test "an error dialog leaves out a notice of another failure whose cause is its own, and shows one that differs" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const broken = "fatal: .git/index: index file smaller than expected";
    j.send(.@"app.activated", {});
    try j.fail(.@"Op.RefreshStatus", .{ .name = .@"Git.Failed", .cause = broken });
    try expectEqualStrings("Couldn't read the changes: " ++ broken, j.app.notice.get().?.text);
    // git says the same of the stash: the dialog says it once.
    j.send(.@"changes.stashAll", {});
    try j.failWith(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = broken }, j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    try expectEqualStrings(broken, (try j.shown()).@"error".?.cause);
    try expectEqual(null, (try j.shown()).top().view_model.ErrorDialog.notice);
    try expect((try j.shown()).modelOf(.ChangesView).?.notice != null); // the changes under it say it
    j.send(.@"dialog.submit", {});
    // git says something else of the next one: the dialog shows the notice under it.
    j.send(.@"changes.stashAll", {});
    try j.failWith(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "no" }, j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    const notice = (try j.shown()).top().view_model.ErrorDialog.notice.?;
    try expectEqualStrings("Couldn't read the changes: " ++ broken, notice.text);
}

test "an error dialog that says the changes couldn't be read shows no notice that repeats it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    const why = "It was done, but the changes couldn't be read after it: index.lock exists";
    const unread = "Couldn't read the changes: index.lock exists";
    try expectEqualStrings(why, (try j.shown()).@"error".?.cause);
    try expectEqual(null, (try j.shown()).top().view_model.ErrorDialog.notice);
    // The changes under it say it, as they do once it closes.
    try expectEqualStrings(unread, (try j.shown()).modelOf(.ChangesView).?.notice.?.text);
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings(unread, (try j.shown()).top().view_model.ChangesView.notice.?.text);
    // The dialog of another failure says that the changes shown are from before.
    j.send(.@"changes.stashAll", {});
    try j.failWith(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "no" }, j.status(.{ .stash = true }));
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    try expectEqual(null, (try j.shown()).top().view_model.ErrorDialog.notice); // the status it read took it
}

test "an error dialog over changes that couldn't be read says so" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    j.send(.@"dialog.submit", {});
    // Another command fails, and the status after it can't be read either.
    j.send(.@"changes.stashAll", {});
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "no" });
    _ = try j.step(.@"Op.StashAll", .@"Git.Status");
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try j.expectView(.ErrorDialog);
    try expectEqualStrings("no", (try j.shown()).@"error".?.cause);
    const notice = (try j.shown()).top().view_model.ErrorDialog.notice.?;
    try expectEqualStrings("Couldn't read the changes: index.lock exists", notice.text);
}

test "a notice that comes while a menu or a popover is open is the main view's under it, and goes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changesFilter.open", {});
    try j.expectStack(&.{ .ChangesView, .ChangesFilterPopover });
    try fetchFails(j);
    // The popover stays open; the changes under it, drawn from their entry, show the notice.
    try j.expectStack(&.{ .ChangesView, .ChangesFilterPopover });
    try expectEqualStrings(offline, (try j.shown()).modelOf(.ChangesView).?.notice.?.text);
    try fetchWorks(j);
    try expectEqual(null, (try j.shown()).modelOf(.ChangesView).?.notice);
    j.send(.dismiss, {});

    // The list of the repositories, which stays open too.
    j.send(.@"repositoryList.toggle", {});
    try j.expectStack(&.{ .ChangesView, .RepositoryListFoldout });
    try fetchFails(j);
    try j.expectStack(&.{ .ChangesView, .RepositoryListFoldout });
    try expectEqualStrings(offline, (try j.shown()).modelOf(.ChangesView).?.notice.?.text);
    j.send(.dismiss, {});
    try fetchWorks(j);

    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try j.expectStack(&.{ .HistoryView, .CommitContextMenu });
    try fetchFails(j);
    try j.expectStack(&.{ .HistoryView, .CommitContextMenu });
    try expectEqualStrings(offline, (try j.shown()).modelOf(.HistoryView).?.notice.?.text);
    // The menu closes as it acts; the history it closes to still says it.
    j.send(.dismiss, {});
    try expectEqualStrings(offline, (try j.shown()).top().view_model.HistoryView.notice.?.text);
}

test "a notice goes with the repository it was of: the blank slate after a removal holds none" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .removingRepositories = false } } });
    defer j.destroy();
    try fetchFails(j);
    j.send(.@"repository.remove.open", {});
    _ = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    try j.expectStack(&.{.NoRepositoriesView});
    try expectEqual(null, j.app.notice.get());
}

test "a notice goes with the working tree it was of" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const listed = [_]t.WorktreeInfo{
        .{ .path = journey.demo, .branch = "main", .head = "b2", .main = true },
        .{ .path = "/r/wt-2", .head = "b2" },
    };
    j.notify(.{ .status = j.status(.{ .worktrees = &listed }) });
    try fetchFails(j);
    j.send(.@"worktree.select", .{ .worktree = "/r/wt-2" });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = j.status(.{ .repository = "/r/wt-2" }) });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    try expectEqualStrings("/r/wt-2", j.app.workTree().?);
    try expectEqual(null, (try j.shown()).top().view_model.ChangesView.notice);
}
