//! Journeys: changes from outside the app, the minute, and a status that can't be read. The
//! source `Folder.Watch` is on for the working tree open, and its run starts `ReadChanges`,
//! which reads what a refresh reads; `Clock.Minute` posts `minute` with the time, which the model
//! keeps and the times are worded by (docs/adr/index.md#0157,
//! docs/adr/index.md#0152,
//! docs/adr/index.md#0158). A status read that fails after a
//! command is read again, and then said
//! (docs/adr/index.md#0137).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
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
    try expectEqualStrings(journey.demo, (try j.step(.@"Op.RefreshStatus", .@"Git.Status")).worktree);
    try expectEqualStrings("Reading the changes\u{2026}", (try j.shown()).running[0].doing);
    // A change while it reads is taken, and starts no second read beside it; a third changes
    // nothing.
    const first = request.call.id;
    j.asked.clearRetainingCapacity();
    try j.startTask(.ReadChanges);
    try j.expectView(.ChangesView);
    try j.startTask(.ReadChanges);
    try j.expectView(.ChangesView);
    try j.expectSteps(&.{});
    try j.expectRunning(&.{.@"Op.RefreshStatus"});

    // The read that ran may have begun before the change: as it ends, after the issues it reads
    // last, the task reads once more.
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .ahead = 2 }) });
    try expectEqual(.ahead, j.state().repo.remoteStatus);
    try j.expectView(.ChangesView);
    try j.expectSteps(&.{.@"Git.Issues"});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{} });
    try j.expectSteps(&.{.@"Git.Status"});
    const again = try j.request(.@"Op.RefreshStatus");
    try expectEqual(.ReadChanges, again.call.task.?);
    try expect(again.call.id > first);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .ahead = 3 }) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{} });
    try j.expectSteps(&.{.@"Git.Issues"});
    try j.expectRunning(&.{});
}

test "a change from outside reads the diff that is shown again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js" } }, j.status(.{}));
    try j.startTask(.ReadChanges);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{}) });
    try expectEqualStrings("app.js", (try j.step(.@"Op.RefreshStatus", .@"Git.Diff")).extent.plain.working.path);
    const hunk: t.DiffHunk = .{
        .header = "@@ -1 +1 @@",
        .oldStart = 1,
        .oldLines = 1,
        .newStart = 1,
        .newLines = 1,
        .lines = &.{.{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "x" }},
        .growsDown = true,
    };
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Diff" = .{ .path = "app.js", .hunks = &.{hunk} } });
    try expect(j.state().selection.diffCanExpand);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{} });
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
    j.postTaskOn(left, .ReadChanges);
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
    try std.testing.expectError(error.SourceOff, blank.post(.{ .minute = .{ .milliseconds = 0 } }));

    const j = try Journey.start(.{});
    defer j.destroy();
    try j.startTask(.ReadChanges);
    try j.fail(.@"Op.RefreshStatus", .{ .name = .@"Git.Failed", .cause = "index file corrupt" });
    try j.expectView(.ChangesView);
    try expectEqualStrings("Couldn't read the changes: index file corrupt", j.app.notice.get().?.text);
    try j.expectRunning(&.{});
}

test "a read that began before the one that failed leaves its notice" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.startTask(.ReadChanges);
    const first = (try j.request(.@"Op.RefreshStatus")).call.id;
    // The index breaks, and the app is made active: its read runs beside the one that began.
    j.send(.@"app.activated", {});
    try expect((try j.request(.@"Op.RefreshStatus")).call.id > first);
    try j.fail(.@"Op.RefreshStatus", .{ .name = .@"Git.Failed", .cause = "index file corrupt" });
    try expect(j.app.notice.get() != null);
    // The read that began sooner read the index as it was, and says nothing of how it is.
    j.resolve(first, .{ .result = .{ .@"Git.Status" = j.status(.{}) } });
    j.resolve(first, .{ .result = .{ .@"Git.Issues" = .{} } });
    try j.expectRunning(&.{});
    try expectEqualStrings("Couldn't read the changes: index file corrupt", j.app.notice.get().?.text);
}

test "the minute comes from its source while a working tree is open, and words the times again" {
    // A commit written, and the repository fetched, at 2026-11-17 13:03 UTC.
    const at: i64 = 1794920580;
    const written: t.CommitInfo = .{
        .sha = "b2",
        .summary = "Add app.js",
        .pushed = true,
        .tags = &.{},
        .author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = at, .offset = 60 },
    };
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = &.{written}, .totalCommits = 1, .lastFetched = at }) });
    j.send(.@"area.select", .{ .area = .history });
    // The minute asks for the time as its run is turned on, and every minute after.
    const minute = j.runOf(.@"Clock.Minute").?;
    try expectEqual(60_000, minute.request.@"Clock.Minute".milliseconds);
    try expect(minute.request.@"Clock.Minute".at_once);
    // Before a minute passes, the times are worded as of when the shell started the core, two
    // weeks after: a date says when.
    const dated = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("Ada Lovelace \u{00b7} 2026-11-17 14:03", dated.commits.?.items[0].byline.?);
    try expectEqualStrings("Last fetched 2026-11-17 13:03", dated.chrome.remote.fetched.?);

    // The time the run posts at once: the times are worded by it.
    try j.post(.{ .minute = .{ .milliseconds = (at + 30) * std.time.ms_per_s } });
    const revision = (try j.shown()).revision;
    const before = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("Ada Lovelace \u{00b7} just now", before.commits.?.items[0].byline.?);
    try expectEqualStrings("Last fetched just now", before.chrome.remote.fetched.?);

    // A minute later the same history is worded again, and nothing else happens.
    try j.post(.{ .minute = .{ .milliseconds = (at + 90) * std.time.ms_per_s } });
    try j.expectView(.HistoryView);
    try expectEqual(revision, (try j.shown()).revision);
    const after = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("Ada Lovelace \u{00b7} 1 minute ago", after.commits.?.items[0].byline.?);
    try expectEqualStrings("Last fetched 1 minute ago", after.chrome.remote.fetched.?);
    try expectEqualStrings("Fetch origin", after.chrome.remote.title);
    try j.expectSteps(&.{});
    try j.expectRunning(&.{});
    // A wall clock set back: a time after the model's is the present.
    try j.post(.{ .minute = .{ .milliseconds = (at - 600) * std.time.ms_per_s } });
    const back = (try j.shown()).top().view_model.HistoryView;
    try expectEqualStrings("Ada Lovelace \u{00b7} just now", back.commits.?.items[0].byline.?);
    try expectEqualStrings("Last fetched just now", back.chrome.remote.fetched.?);
    // A kind a source posts comes with a run of it.
    j.notify(.{ .minute = .{ .milliseconds = at * std.time.ms_per_s } });
    try j.expectRejected(.wrong_source);
}

test "a status that fails after a command is read again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try expectEqualStrings(journey.demo, (try j.step(.@"Op.StashAll", .@"Git.Status")).worktree);
    try j.answer(.@"Op.StashAll", .{ .@"Git.Status" = j.status(.{ .changes = &.{}, .stash = true }) });
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).@"error");
    try expect(j.state().repo.hasStash and !j.state().repo.statusUnread);
}

test "a status that fails twice after a command is said, with a way to read it again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = .{ .stashed = true } });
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
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .changes = &.{}, .stash = true }) });
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Issues" = .{} });
    try expect(!j.state().repo.statusUnread and j.state().repo.hasStash);
    try expectEqual(null, j.app.notice.get());
}

test "a notice that the changes couldn't be read goes with the working tree it was of" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const listed = [_]t.WorktreeInfo{
        .{ .path = journey.demo, .branch = "main", .head = "b2", .main = true },
        .{ .path = "/r/wt-2", .head = "b2" },
    };
    j.notify(.{ .status = j.status(.{ .worktrees = &listed }) });
    j.send(.@"changes.stashAll", {});
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = .{ .stashed = true } });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Failed", .cause = "index.lock exists" });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("Couldn't read the changes: index.lock exists", j.app.notice.get().?.text);
    // Another worktree opens in the window: its changes are read, and nothing says otherwise.
    j.send(.@"worktree.select", .{ .worktree = "/r/wt-2" });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = j.status(.{ .repository = "/r/wt-2" }) });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    try expectEqualStrings("/r/wt-2", j.app.workTree().?);
    try expect(!j.state().repo.statusUnread);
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
