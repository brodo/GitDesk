//! Journeys: changes from outside the app, the minute, and a status that can't be read. The
//! source `Folder.Watch` is on for the working tree open, and its run starts `ReadChanges`,
//! which reads what a refresh reads; `Clock.Minute` posts `minute`
//! (docs/adr/0157-the-watcher-and-the-tick-are-sources.md). A status read that fails after a
//! command is read again, and then said
//! (docs/adr/0137-a-status-read-that-fails-after-a-command-is-read-again-and-then-said.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The folder the run of `Folder.Watch` that is on watches.
fn watched(j: *Journey) ![]const u8 {
    const on = j.runOf(.@"Folder.Watch") orelse return error.TestExpectedRun;
    return on.request.@"Folder.Watch".path;
}

test "a change from outside is read as a refresh reads it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expectEqualStrings(journey.demo, try watched(j));
    try j.startTask(.ReadChanges);
    const request = try j.request(.@"Op.RefreshStatus");
    try expectEqual(.ReadChanges, request.call.task.?);
    try expectEqualStrings(journey.demo, request.subject.?.repository.?);
    try expectEqualStrings(journey.demo, (try j.step(.@"Op.RefreshStatus", .@"Git.Status")).repository);
    try expectEqualStrings("Reading the changes\u{2026}", (try j.shown()).running[0].doing);
    // A change while it reads starts no second read: the run starts it again once this one ended.
    try j.startTask(.ReadChanges);
    try j.expectRejected(.already_running);

    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .ahead = 2 }) });
    try expectEqual(.ahead, j.state().repo.remoteStatus);
    try j.expectView(.ChangesView);
    try j.expectRunning(&.{});
}

test "a change from outside reads the diff that is shown again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js", .canExpand = false } }, j.status(.{}));
    try j.startTask(.ReadChanges);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try expectEqualStrings("app.js", (try j.step(.@"Op.RefreshStatus", .@"Git.Diff")).plain.working.path);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Diff" = .{ .path = "app.js", .canExpand = true } });
    try expect(j.state().selection.diffCanExpand);
    try j.expectRunning(&.{});
}

test "another working tree opened is another run, and what the run left posts late is refused" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const left = j.runOf(.@"Folder.Watch").?.id;
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    const opened = j.runOf(.@"Folder.Watch").?;
    try expect(opened.id != left);
    try expectEqualStrings("/r/other", opened.request.@"Folder.Watch".path);

    // A change of the working tree left says nothing of the one open: nothing is read.
    j.asked.clearRetainingCapacity();
    j.ev = j.rt.postTask(left, .ReadChanges);
    try j.expectRejected(.run_off);
    try j.expectSteps(&.{});
    try expectEqual(0, j.unresolved());
    // The run of the one open reads it.
    try j.startTask(.ReadChanges);
    try expectEqualStrings("/r/other", (try j.request(.@"Op.RefreshStatus")).subject.?.repository.?);
}

test "no run is on while no working tree is open, and a status it can't read is a notice" {
    const blank = try Journey.start(.{ .blank = true });
    defer blank.destroy();
    try std.testing.expectError(error.SourceOff, blank.startTask(.ReadChanges));
    try std.testing.expectError(error.SourceOff, blank.post(.{ .minute = .{} }));

    const j = try Journey.start(.{});
    defer j.destroy();
    try j.startTask(.ReadChanges);
    try j.fail(.@"Op.RefreshStatus", .{ .name = .@"Git.Failed", .cause = "index file corrupt" });
    try j.expectView(.ChangesView);
    try expectEqualStrings("Couldn't read the changes: index file corrupt", j.app.notice.get().?.text);
    try j.expectRunning(&.{});
}

test "the minute comes from its source while a working tree is open, and changes nothing shown" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const minute = j.runOf(.@"Clock.Minute").?;
    try expectEqual(60_000, minute.request.@"Clock.Minute".milliseconds);
    const before = try j.shown();
    const view = before.view;
    const files = try j.arena.allocator().dupe(u8, before.view_model.ChangesView.filesLabel);
    try j.post(.{ .minute = .{} });
    try j.expectView(view);
    try expectEqualStrings(files, (try j.shown()).view_model.ChangesView.filesLabel);
    try j.expectRunning(&.{});
    // A kind a source posts comes with a run of it.
    j.notify(.{ .minute = .{} });
    try j.expectRejected(.wrong_source);
}

test "a status that fails after a command is read again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = {} });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try expectEqualStrings(journey.demo, (try j.step(.@"Op.StashAll", .@"Git.Status")).repository);
    try j.answer(.@"Op.StashAll", .{ .@"Git.Status" = j.status(.{ .changes = &.{}, .stash = true }) });
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).@"error");
    try expect(j.state().repo.hasStash and !j.state().repo.statusUnread);
}

test "a status that fails twice after a command is said, with a way to read it again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = {} });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try j.expectView(.ErrorDialog);
    const why = "It was done, but the changes couldn't be read after it: index.lock exists";
    try expectEqualStrings(why, (try j.shown()).@"error".?.cause);
    // What is shown is from before the stash, and the core says so.
    try expect(j.state().repo.statusUnread and !j.state().repo.hasStash);
    try expectEqualStrings("Couldn't read the changes: index.lock exists", j.app.notice.get().?.text);
    try expect(try j.can(.@"status.readAgain"));

    j.send(.@"status.readAgain", {});
    try j.expectStack(&.{.ChangesView});
    try j.finishWith(.@"Op.RefreshStatus", j.status(.{ .changes = &.{}, .stash = true }));
    try expect(!j.state().repo.statusUnread and j.state().repo.hasStash);
    try expectEqual(null, j.app.notice.get());
}

test "an error after which the status was read offers no reading again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    try j.failWith(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "no local changes" }, j.status(.{}));
    try j.expectView(.ErrorDialog);
    try expect(!try j.can(.@"status.readAgain"));
}
