//! Journeys: changes from outside the app, and a status that can't be read.
//! `WatchChanges` waits for a change the executors' watcher sees and reads
//! what a refresh reads
//! (docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md);
//! a status read that fails after a command is read again, and then said
//! (docs/adr/0137-a-status-read-that-fails-after-a-command-is-read-again-and-then-said.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const changed: t.Watched = .{ .seen = .changed };
const moved: t.Watched = .{ .seen = .moved };

test "a change from outside is read as a refresh reads it, and the call waits again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.startTask(.WatchChanges);
    const request = try j.request(.@"Op.WatchChanges");
    try expectEqual(.WatchChanges, request.call.task.?);
    try expectEqualStrings(journey.demo, request.subject.?.repository.?);
    try expectEqual(.@"Folder.Watch", request.waitsFor().?);
    // It waits unseen: the core has no words for it.
    const waiting = (try j.shown()).running[0];
    try expectEqual(0, waiting.doing.len);
    try j.startTask(.WatchChanges);
    try j.expectRejected(.already_running);

    try j.answer(.@"Op.WatchChanges", .{ .@"Folder.Watch" = changed });
    try expectEqualStrings(journey.demo, (try j.step(.@"Op.WatchChanges", .@"Git.Status")).repository);
    try expectEqualStrings("Reading the changes\u{2026}", (try j.shown()).running[0].doing);
    try j.answer(.@"Op.WatchChanges", .{ .@"Git.Status" = j.status(.{ .ahead = 2 }) });
    try expectEqual(.ahead, j.state().repo.remoteStatus);
    try j.expectView(.ChangesView);
    // The same call waits for the next change.
    try expectEqual(.@"Folder.Watch", (try j.request(.@"Op.WatchChanges")).waitsFor().?);
    try expectEqual(request.call.id, try j.idOf(.@"Op.WatchChanges"));
}

test "a change from outside reads the diff that is shown again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js", .canExpand = false } }, j.status(.{}));
    try j.startTask(.WatchChanges);
    try j.answer(.@"Op.WatchChanges", .{ .@"Folder.Watch" = changed });
    try j.answer(.@"Op.WatchChanges", .{ .@"Git.Status" = j.status(.{}) });
    try expectEqualStrings("app.js", (try j.step(.@"Op.WatchChanges", .@"Git.Diff")).plain.working.path);
    try j.answer(.@"Op.WatchChanges", .{ .@"Git.Diff" = .{ .path = "app.js", .canExpand = true } });
    try expect(j.state().selection.diffCanExpand);
    try expectEqual(.@"Folder.Watch", (try j.request(.@"Op.WatchChanges")).waitsFor().?);
}

test "the wait ends once the watcher moved, or another repository is open" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.startTask(.WatchChanges);
    try j.answer(.@"Op.WatchChanges", .{ .@"Folder.Watch" = moved });
    try j.expectRunning(&.{});
    try expectEqual(null, j.app.notice.get());

    // A change of the repository left says nothing of the one open: nothing is read.
    try j.startTask(.WatchChanges);
    const left = try j.idOf(.@"Op.WatchChanges");
    try j.switchTo("/r/other", j.status(.{ .repository = "/r/other", .changes = &.{} }));
    j.asked.clearRetainingCapacity();
    j.resolve(left, .{ .result = .{ .@"Folder.Watch" = changed } });
    try j.expectSteps(&.{});
    try j.expectRunning(&.{});
    // The next one waits on the repository open.
    try j.startTask(.WatchChanges);
    try expectEqualStrings("/r/other", (try j.request(.@"Op.WatchChanges")).subject.?.repository.?);
}

test "no wait starts while no repository is open, and a status it can't read is a notice" {
    const blank = try Journey.start(.{ .blank = true });
    defer blank.destroy();
    // Its source is off.
    try std.testing.expectError(error.SourceOff, blank.startTask(.WatchChanges));

    const j = try Journey.start(.{});
    defer j.destroy();
    try j.startTask(.WatchChanges);
    try j.answer(.@"Op.WatchChanges", .{ .@"Folder.Watch" = changed });
    try j.fail(.@"Op.WatchChanges", .{ .name = .@"Git.Failed", .cause = "index file corrupt" });
    try j.expectView(.ChangesView);
    try expectEqualStrings("Couldn't read the changes: index file corrupt", j.app.notice.get().?.text);
    try j.expectRunning(&.{});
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
