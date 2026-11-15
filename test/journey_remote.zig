//! Journeys: the remote. Fetch, pull and push run beside the user, show in
//! the state while they run, report progress and can be cancelled;
//! `AutoFetch` fetches in the background.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "the user can go on while pushing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    try expectEqual(.ahead, j.state().repo.remoteStatus);
    j.send(.@"remote.push", {});
    try expectEqualStrings("main", (try j.request(.@"Op.Push")).request.@"Op.Push".branch);
    const shown = try j.shown();
    try expectEqual(null, shown.blocking());
    try j.expectRunning(&.{.@"Op.Push"});
    try expectEqual(.busy, j.state().repo.remoteStatus);
    try expect(!try j.can(.@"remote.push")); // the remote is busy
    try expect(!try j.can(.@"remote.fetch"));
    try expect(!try j.can(.@"changes.stashAll")); // no second git operation beside the push
    j.send(.@"changes.stashAll", {});
    try j.expectRejected(.busy);

    j.send(.@"changes.file.toggleInclude", .{ .path = "notes.txt" }); // needs no request
    try expect(!(try j.shown()).view_model.ChangesView.files.?[1].included);
    j.send(.@"view.history", {});
    try j.expectView(.HistoryView);

    try j.finishWith(.@"Op.Push", j.status(.{}));
    try j.expectStack(&.{.HistoryView}); // the push ends without navigating
    try j.expectRunning(&.{});
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
    j.send(.@"view.changes", {});
    try expect(try j.can(.@"changes.stashAll"));
}

test "a push that is rejected late opens over the current view, and offers to fetch" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    j.send(.@"view.history", {});
    const push = try j.step(.@"Op.Push", .@"Git.Push");
    try expectEqualStrings("main", push.branch);
    try expectEqual(.plain, push.kind);
    try j.failWith(
        .@"Op.Push",
        .{ .name = .@"Git.PushRejected", .cause = "the remote has newer commits" },
        j.status(.{ .ahead = 1, .branch = "main" }),
    );
    try j.expectSteps(&.{ .@"Git.Push", .@"Git.Status" });
    try j.expectStack(&.{ .HistoryView, .PushRejectedDialog });
    try expectEqual(.@"Git.PushRejected", (try j.shown()).@"error".?.name);
    try expectEqual(null, (try j.shown()).view_model.PushRejectedDialog.notice); // a dialog says it

    j.send(.@"dialog.submit", {});
    try expectEqualStrings("main", (try j.request(.@"Op.Fetch")).request.@"Op.Fetch".branch);
    try j.expectStack(&.{.HistoryView}); // a fetch runs beside the user
    try j.finishWith(.@"Op.Fetch", j.status(.{ .ahead = 1, .behind = 1 }));
    try expectEqual(.diverged, j.state().repo.remoteStatus);
    try expect(try j.can(.@"remote.pull"));
    try expect(try j.can(.@"remote.forcePush"));
}

test "a pull that stops at conflicts reads the status they left, and fails as a conflict" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    const conflicted = j.status(.{ .operation = .merge, .conflicts = &.{"app.js"} });
    try j.failWith(.@"Op.Pull", .{ .name = .@"Git.Failed", .cause = "1 file" }, conflicted);
    try j.expectSteps(&.{ .@"Git.Pull", .@"Git.Status" });
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    try expectEqual(.merge, j.state().repo.operation.?);
    try expectEqual(1, j.state().repo.conflictedFiles);
}

test "the primary remote button does what the remote needs" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.primary", {});
    _ = try j.request(.@"Op.Fetch"); // up to date: fetch
    try j.finishWith(.@"Op.Fetch", j.status(.{ .behind = 2 }));
    j.send(.@"remote.primary", {});
    _ = try j.request(.@"Op.Pull");
    try j.finishWith(.@"Op.Pull", j.status(.{ .ahead = 1 }));
    j.send(.@"remote.primary", {});
    _ = try j.request(.@"Op.Push");
    try j.finishWith(.@"Op.Push", j.status(.{ .branch = "topic", .branches = &.{ "main", "topic" } }));
    try expectEqual(.unpublishedBranch, j.state().repo.remoteStatus);
    j.send(.@"remote.primary", {});
    try expectEqualStrings("topic", (try j.request(.@"Op.PublishBranch")).request.@"Op.PublishBranch".branch);
    try j.finishWith(.@"Op.PublishBranch", j.status(.{ .remote = false, .published = &.{} }));

    j.send(.@"remote.primary", {});
    // Without a remote, the button leads to where its URL is entered.
    try expectEqual(.noRemote, j.state().repo.remoteStatus);
    try j.expectStack(&.{ .ChangesView, .RepositorySettingsDialog });
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "https://example.com/ada/demo.git" } });
    j.send(.@"dialog.submit", {});
    try expectEqual(.@"Op.SaveRepositorySettings", (try j.shown()).blocking().?.op);
    const saved = (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings";
    try expectEqualStrings("https://example.com/ada/demo.git", saved.remoteUrl.?);
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{ .published = &.{} }));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(.unpublishedBranch, j.state().repo.remoteStatus); // the branch is published next
    try expect(try j.can(.@"branch.publish"));
}

test "a pushed commit can't be undone" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update" } });
    j.send(.@"commit.submit", .{});
    try j.finishWith(.@"Op.Commit", j.status(.{ .changes = &.{}, .ahead = 1 }));
    try expect(try j.can(.@"commit.undo"));
    j.send(.@"remote.push", {});
    try j.finishWith(.@"Op.Push", j.status(.{ .changes = &.{} }));
    try expect(!try j.can(.@"commit.undo"));
}

test "AutoFetch fetches in the background and never navigates" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.new.open", {});
    j.edit(.{ .CreateBranchDialog = .{ .name = "topic" } });
    j.startTask(.AutoFetch);
    const request = try j.request(.@"Op.Fetch");
    try expectEqual(.AutoFetch, request.call.task.?);
    try expectEqualStrings("main", request.request.@"Op.Fetch".branch);
    try expectEqual(.busy, j.state().repo.remoteStatus);
    try expectEqualStrings("AutoFetch", (try j.shown()).view_model.CreateBranchDialog.activity.?[0].task.?);
    j.startTask(.AutoFetch);
    try j.expectRejected(.already_running);

    try j.failWith(.@"Op.Fetch", .{ .name = .@"Git.Failed", .cause = "offline" }, j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .CreateBranchDialog }); // the dialog and its input stay
    const model = (try j.shown()).view_model.CreateBranchDialog;
    try expectEqualStrings("topic", (try j.form(.CreateBranchDialog)).fields.name.?);
    try expectEqualStrings("AutoFetch", model.notice.?.task.?);
    try expectEqualStrings("offline", model.notice.?.cause);
    try expectEqualStrings("Couldn't fetch: offline", model.notice.?.text);
    try expectEqual(null, (try j.shown()).@"error");

    j.startTask(.AutoFetch);
    try j.finishWith(.@"Op.Fetch", j.status(.{ .behind = 3 }));
    try expectEqual(null, (try j.shown()).view_model.CreateBranchDialog.notice); // it worked this time
    try expectEqual(.behind, j.state().repo.remoteStatus);
}

test "AutoFetch doesn't start during a push, or without a remote" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    j.startTask(.AutoFetch);
    try j.expectRejected(.not_available);
    try j.finishWith(.@"Op.Push", j.status(.{ .remote = false, .published = &.{} }));
    j.startTask(.AutoFetch);
    try j.expectRejected(.not_available);
}

test "progress shows as activity" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    const id = try j.idOf(.@"Op.Fetch");
    try expectEqual(null, (try j.shown()).view_model.ChangesView.activity.?[0].progress);
    j.progress(id, .{ .@"Git.Fetch" = .{ .phase = "Receiving objects", .percent = 40 } });
    const activity = (try j.shown()).view_model.ChangesView.activity.?;
    try expectEqual(id, activity[0].id);
    try expectEqualStrings("Receiving objects", activity[0].progress.?.phase.?);
    try expectEqual(40, activity[0].progress.?.percent.?);
    j.progress(id, .{ .@"Git.Push" = .{} }); // the data of another effect than the one in flight
    try j.expectRejected(.wrong_payload);
    // The status after the fetch reports none.
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = {} });
    try expectEqual(null, (try j.shown()).view_model.ChangesView.activity.?[0].progress);
}

test "activity lists the requests in the order they were made" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    j.send(.@"remote.fetch", {});
    // The runtime lists the request the machine keeps a slot for first.
    try j.expectRunning(&.{ .@"Op.Fetch", .@"Op.LoadDiff" });
    const activity = (try j.shown()).view_model.ChangesView.activity.?;
    try expectEqualStrings("Op.LoadDiff", activity[0].op);
    try expectEqualStrings("Op.Fetch", activity[1].op);
    try expectEqual(.busy, j.state().repo.remoteStatus);
}

test "a cancelled fetch is silent" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    const id = try j.idOf(.@"Op.Fetch");
    j.cancel(id);
    try expect((try j.shown()).running[0].cancelling);
    // What the fetch left is read before the operation ends as cancelled.
    try j.failWith(.@"Op.Fetch", .{ .name = .Cancelled, .cause = "Op.Fetch was cancelled" }, j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).view_model.ChangesView.notice);
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
    try expectEqual(null, (try j.shown()).view_model.ChangesView.activity);
}

test "a cancelled clone leaves the dialog open with its input" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    const request = try j.request(.@"Op.CloneRepository");
    try expect(request.cancellable);
    try expectEqualStrings("https://example.com/ada/engine.git", request.request.@"Op.CloneRepository".source);
    try expectEqualStrings("/r/engine.git", request.request.@"Op.CloneRepository".path);
    try expectEqual(.busy, j.state().repo.remoteStatus);
    j.progress(request.call.id, .{ .@"Git.Clone" = .{ .percent = 10 } });
    j.cancel(request.call.id);
    try j.fail(.@"Op.CloneRepository", .{ .name = .Cancelled });
    // A clone that stopped has no status to read either; the operation ends as cancelled.
    try j.fail(.@"Op.CloneRepository", .{ .name = .@"Git.Failed", .cause = "not a git repository" });
    try j.expectStack(&.{ .ChangesView, .CloneRepositoryDialog });
    const form = try j.form(.CloneRepositoryDialog);
    try expectEqualStrings("https://example.com/ada/engine.git", form.fields.source.?);

    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.CloneRepository", j.status(.{ .repository = "/r/engine.git", .changes = &.{} }));
    try j.expectSteps(&.{
        .@"Git.Clone", .@"Git.Status", .@"Git.Clone", .@"State.Open", .@"Git.Status",
    });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("/r/engine.git", j.app.current.get().?);
    try expectEqual(2, j.app.repositoryList().len);
}
