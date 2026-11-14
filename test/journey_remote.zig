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
    j.send(.@"remote.push", .none);
    try expectEqualStrings("main", (try j.request(.@"Op.Push")).payload.@"Op.Push".branch);
    const shown = try j.shown();
    try expectEqual(null, shown.busy);
    try j.expectRunning(&.{.@"Op.Push"});
    try expectEqual(.busy, j.state().repo.remoteStatus);
    try expect(!try j.can(.@"remote.push")); // the remote is busy
    try expect(!try j.can(.@"remote.fetch"));
    try expect(!try j.can(.@"changes.stashAll")); // no second git operation beside the push
    j.send(.@"changes.stashAll", .none);
    try j.expectRejected(.busy);

    j.send(.@"changes.file.toggleInclude", .{ .Path = .{ .path = "notes.txt" } }); // needs no request
    try expect(!(try j.shown()).view_model.ChangesView.files.?[1].included);
    j.send(.@"view.history", .none);
    try j.expectView(.HistoryView);

    try j.finishWith(.@"Op.Push", j.status(.{}));
    try j.expectStack(&.{.HistoryView}); // the push ends without navigating
    try j.expectRunning(&.{});
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
    j.send(.@"view.changes", .none);
    try expect(try j.can(.@"changes.stashAll"));
}

test "a push that is rejected late opens over the current view, and offers to fetch" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", .none);
    j.send(.@"view.history", .none);
    try j.fail(.@"Op.Push", .{
        .name = .@"Git.PushRejected",
        .cause = "the remote has newer commits",
        .data = .{ .@"Git.PushRejected" = .{ .status = j.status(.{ .ahead = 1, .branch = "main" }) } },
    });
    try j.expectStack(&.{ .HistoryView, .PushRejectedDialog });
    try expectEqual(.@"Git.PushRejected", (try j.shown()).@"error".?.name);
    try expectEqual(null, (try j.shown()).view_model.PushRejectedDialog.notice); // a dialog says it

    j.send(.@"dialog.submit", .none);
    try expectEqualStrings("main", (try j.request(.@"Op.Fetch")).payload.@"Op.Fetch".branch);
    try j.expectStack(&.{.HistoryView}); // a fetch runs beside the user
    try j.finishWith(.@"Op.Fetch", j.status(.{ .ahead = 1, .behind = 1 }));
    try expectEqual(.diverged, j.state().repo.remoteStatus);
    try expect(try j.can(.@"remote.pull"));
    try expect(try j.can(.@"remote.forcePush"));
}

test "the status that comes with an error is taken" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", .none);
    const conflicted = j.status(.{ .operation = .merge, .conflicts = &.{"app.js"} });
    try j.fail(.@"Op.Pull", .{
        .name = .@"Git.MergeConflict",
        .cause = "1 file",
        .data = .{ .@"Git.MergeConflict" = .{ .status = conflicted } },
    });
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    try expectEqual(.merge, j.state().repo.operation.?);
    try expectEqual(1, j.state().repo.conflictedFiles);
}

test "the primary remote button does what the remote needs" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.primary", .none);
    _ = try j.request(.@"Op.Fetch"); // up to date: fetch
    try j.finishWith(.@"Op.Fetch", j.status(.{ .behind = 2 }));
    j.send(.@"remote.primary", .none);
    _ = try j.request(.@"Op.Pull");
    try j.finishWith(.@"Op.Pull", j.status(.{ .ahead = 1 }));
    j.send(.@"remote.primary", .none);
    _ = try j.request(.@"Op.Push");
    try j.finishWith(.@"Op.Push", j.status(.{ .branch = "topic", .branches = &.{ "main", "topic" } }));
    try expectEqual(.unpublishedBranch, j.state().repo.remoteStatus);
    j.send(.@"remote.primary", .none);
    try expectEqualStrings("topic", (try j.request(.@"Op.PublishBranch")).payload.@"Op.PublishBranch".branch);
    try j.finishWith(.@"Op.PublishBranch", j.status(.{ .remote = false, .published = &.{} }));

    j.send(.@"remote.primary", .none);
    try j.expectStack(&.{ .ChangesView, .PublishRepositoryDialog });
    const form = (try j.shown()).view_model.PublishRepositoryDialog.form.?;
    try expectEqualStrings("demo", form.values.name.?); // the last part of the path
    try expect(form.valid and form.values.keepPrivate.?);
    j.send(.@"dialog.submit", .none);
    try expectEqual(.@"Op.PublishRepository", (try j.shown()).busy.?);
    try j.finishWith(.@"Op.PublishRepository", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
}

test "a pushed commit can't be undone" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update" } });
    j.send(.@"commit.submit", .{ .CommitSubmit = .{} });
    try j.finishWith(.@"Op.Commit", j.status(.{ .changes = &.{}, .ahead = 1 }));
    try expect(try j.can(.@"commit.undo"));
    j.send(.@"remote.push", .none);
    try j.finishWith(.@"Op.Push", j.status(.{ .changes = &.{} }));
    try expect(!try j.can(.@"commit.undo"));
}

test "AutoFetch fetches in the background and never navigates" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.new.open", .none);
    j.edit(.{ .CreateBranchDialog = .{ .name = "topic" } });
    j.startTask(.AutoFetch);
    const request = try j.request(.@"Op.Fetch");
    try expectEqual(.AutoFetch, request.call.task.?);
    try expectEqualStrings("main", request.payload.@"Op.Fetch".branch);
    try expectEqual(.busy, j.state().repo.remoteStatus);
    try expectEqualStrings("AutoFetch", (try j.shown()).view_model.CreateBranchDialog.activity.?[0].task.?);
    j.startTask(.AutoFetch);
    try j.expectRejected(.already_running);

    try j.fail(.@"Op.Fetch", .{ .name = .@"Git.Failed", .cause = "offline" });
    try j.expectStack(&.{ .ChangesView, .CreateBranchDialog }); // the dialog and its input stay
    const model = (try j.shown()).view_model.CreateBranchDialog;
    try expectEqualStrings("topic", model.form.?.values.name.?);
    try expectEqualStrings("AutoFetch", model.notice.?.task.?);
    try expectEqualStrings("offline", model.notice.?.cause);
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
    j.send(.@"remote.push", .none);
    j.startTask(.AutoFetch);
    try j.expectRejected(.not_available);
    try j.finishWith(.@"Op.Push", j.status(.{ .remote = false, .published = &.{} }));
    j.startTask(.AutoFetch);
    try j.expectRejected(.not_available);
}

test "progress shows as activity" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", .none);
    const id = try j.idOf(.@"Op.Fetch");
    try expectEqual(null, (try j.shown()).view_model.ChangesView.activity.?[0].progress);
    j.progress(id, .{ .@"Op.Fetch" = .{ .phase = "Receiving objects", .percent = 40 } });
    const activity = (try j.shown()).view_model.ChangesView.activity.?;
    try expectEqual(id, activity[0].id);
    try expectEqualStrings("Receiving objects", activity[0].progress.?.phase.?);
    try expectEqual(40, activity[0].progress.?.percent.?);
    j.progress(id, .{ .@"Op.Push" = .{} }); // the data of another operation
    try j.expectRejected(.wrong_payload);
}

test "activity lists the requests in the order they were made" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    j.send(.@"remote.fetch", .none);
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
    j.send(.@"remote.fetch", .none);
    const id = try j.idOf(.@"Op.Fetch");
    j.cancel(id);
    try expect((try j.shown()).running[0].cancelling);
    try j.fail(.@"Op.Fetch", .{ .name = .Cancelled, .cause = "Op.Fetch was cancelled" });
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).view_model.ChangesView.notice);
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
    try expectEqual(null, (try j.shown()).view_model.ChangesView.activity);
}

test "a cancelled clone leaves the dialog open with its input" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", .none);
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", .none);
    const request = try j.request(.@"Op.CloneRepository");
    try expect(request.cancellable);
    try expectEqual(.busy, j.state().repo.remoteStatus);
    j.progress(request.call.id, .{ .@"Op.CloneRepository" = .{ .percent = 10 } });
    j.cancel(request.call.id);
    try j.fail(.@"Op.CloneRepository", .{ .name = .Cancelled });
    try j.expectStack(&.{ .ChangesView, .CloneRepositoryDialog });
    const form = (try j.shown()).view_model.CloneRepositoryDialog.form.?;
    try expectEqualStrings("https://example.com/ada/engine.git", form.values.source.?);

    j.send(.@"dialog.submit", .none);
    const cloned: t.RepositoryResult = .{
        .status = j.status(.{ .repository = "/r/engine.git", .changes = &.{} }),
        .repository = "/r/engine.git",
    };
    try j.finish(.@"Op.CloneRepository", .{ .@"Op.CloneRepository" = cloned });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("/r/engine.git", j.app.current.get().?);
    try expectEqual(2, j.app.repositoryList().len);
}

test "an operation that needs an account leads to the sign-in" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", .none);
    try j.fail(.@"Op.Fetch", .{ .name = .@"Auth.Required", .cause = "no token" });
    try j.expectStack(&.{ .ChangesView, .SignInDialog });
    try expect((try j.shown()).view_model.SignInDialog.form.?.valid);
    j.edit(.{ .SignInDialog = .{ .enterprise = true } });
    try expectEqualStrings("Required", (try j.shown()).view_model.SignInDialog.form.?.errors.host.?);
    j.edit(.{ .SignInDialog = .{ .host = "git.example.com" } });
    j.send(.@"dialog.submit", .none);
    try j.finishEmpty(.@"Op.SignIn");
    try j.expectStack(&.{.ChangesView});
}
