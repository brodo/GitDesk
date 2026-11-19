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
    try expectEqual(.none, (try j.shown()).top().view_model.ChangesView.files.?[1].inclusion);
    j.send(.@"area.select", .{ .area = .history });
    try j.expectView(.HistoryView);

    try j.finishWith(.@"Op.Push", j.status(.{}));
    try j.expectStack(&.{.HistoryView}); // the push ends without navigating
    try j.expectRunning(&.{});
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
    j.send(.@"area.select", .{ .area = .changes });
    try expect(try j.can(.@"changes.stashAll"));
}

test "a push that is rejected late opens over the current view, and offers to fetch" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    j.send(.@"area.select", .{ .area = .history });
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
    try expectEqual(null, (try j.shown()).top().view_model.PushRejectedDialog.notice); // a dialog says it
    try expectEqualStrings(
        "The remote has commits that main doesn't have. Fetch them, then push again.",
        (try j.shown()).top().view_model.PushRejectedDialog.confirmation.message,
    );

    j.send(.@"dialog.submit", {});
    try expectEqualStrings("main", (try j.request(.@"Op.Fetch")).request.@"Op.Fetch".branch);
    try j.expectStack(&.{.HistoryView}); // a fetch runs beside the user
    try j.finishWith(.@"Op.Fetch", j.status(.{ .ahead = 1, .behind = 1 }));
    try expectEqual(.diverged, j.state().repo.remoteStatus);
    try expect(try j.can(.@"remote.pull"));
    try expect(try j.can(.@"remote.forcePush"));
}

test "a publish the remote rejects offers to fetch, in words of a publish" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const branches: []const []const u8 = &.{ "main", "feature-y" };
    j.notify(.{ .status = j.status(.{ .branch = "feature-y", .branches = branches, .published = &.{"main"} }) });
    j.send(.@"branch.publish", {});
    const publish = try j.step(.@"Op.PublishBranch", .@"Git.Push");
    try expectEqual(.publish, publish.kind);
    try j.failWith(
        .@"Op.PublishBranch",
        .{ .name = .@"Git.PushRejected", .cause = "the remote has newer commits" },
        j.status(.{ .branch = "feature-y", .branches = branches, .published = &.{"main"} }),
    );
    try j.expectStack(&.{ .ChangesView, .PushRejectedDialog });
    try expectEqual(.@"Git.PushRejected", (try j.shown()).@"error".?.name);
    const asked = (try j.shown()).top().view_model.PushRejectedDialog.confirmation;
    try expectEqualStrings(
        "The remote already has a branch feature-y, with commits this one doesn't have. Fetch them, or rename " ++
            "this branch and publish it under another name.",
        asked.message,
    );
    try expectEqualStrings("Fetch", asked.primary);

    j.send(.@"dialog.submit", {});
    try expectEqualStrings("feature-y", (try j.request(.@"Op.Fetch")).request.@"Op.Fetch".branch);
    try j.expectStack(&.{.ChangesView});
}

test "a pull that stops at conflicts reads the status they left, and fails as a conflict" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    const conflicted = j.status(.{ .operation = .merge, .conflicts = journey.app_js_conflicted });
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

    j.asked.clearRetainingCapacity();
    j.send(.@"remote.primary", {});
    // Without a remote, the button leads to where its URL is entered, which says why it opened
    // (docs/adr/0121-the-repository-settings-start-with-what-the-repository-has.md).
    try expectEqual(.noRemote, j.state().repo.remoteStatus);
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = .{} });
    try j.expectStack(&.{ .ChangesView, .RepositorySettingsDialog });
    const why = (try j.shown()).top().view_model.RepositorySettingsDialog;
    try expectEqualStrings(
        "This repository has no remote. Enter the URL of one, and main is published to it once you save.",
        why.explanation.?,
    );
    try expectEqualStrings("Save and Publish Branch", why.primary);
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "https://example.com/ada/demo.git" } });
    j.send(.@"dialog.submit", {});
    try expectEqual(.@"Op.SaveRepositorySettings", (try j.shown()).blocking().?.op);
    const saved = (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings";
    try expectEqualStrings("https://example.com/ada/demo.git", saved.remoteUrl.?);
    try expectEqualStrings("main", saved.publish.?);
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.SetRemote" = {} });
    // The branch is published in the same call, which says so while it pushes.
    const publish = try j.step(.@"Op.SaveRepositorySettings", .@"Git.Push");
    try expectEqualStrings("main", publish.branch);
    try expectEqual(.publish, publish.kind);
    try expectEqualStrings("Publishing the branch\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.Push" = {} });
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.Status" = j.status(.{}) });
    try j.expectSteps(&.{ .@"Git.RepositorySettings", .@"Git.SetRemote", .@"Git.Push", .@"Git.Status" });
    try j.expectStack(&.{.ChangesView});
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
}

test "a publish the remote rejects after the URL is saved asks to fetch in place of the settings" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remote = false, .published = &.{} }) });
    j.send(.@"remote.push", {});
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = .{} });
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "https://example.com/ada/demo.git" } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.SetRemote" = {} });
    try j.failWith(
        .@"Op.SaveRepositorySettings",
        .{ .name = .@"Git.PushRejected", .cause = "fetch first" },
        j.status(.{ .published = &.{} }),
    );
    try j.expectStack(&.{ .ChangesView, .PushRejectedDialog });
    // Opened from the menu, the settings publish nothing.
    j.send(.@"dialog.cancel", {});
    j.notify(.{ .status = j.status(.{ .remote = false, .published = &.{} }) });
    j.send(.@"repository.settings.open", {});
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = .{} });
    try expectEqualStrings("Save", (try j.shown()).top().view_model.RepositorySettingsDialog.primary);
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "https://example.com/ada/demo.git" } });
    j.send(.@"dialog.submit", {});
    try expectEqual(null, (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings".publish);
}

test "a pushed commit can't be undone" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update" } });
    j.send(.@"commit.submit", {});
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
    try j.startTask(.AutoFetch);
    const request = try j.request(.@"Op.Fetch");
    try expectEqual(.AutoFetch, request.call.task.?);
    try expectEqualStrings("main", request.request.@"Op.Fetch".branch);
    try expectEqual(.busy, j.state().repo.remoteStatus);
    try expectEqual(.AutoFetch, (try j.shown()).running[0].task.?);
    // Its source is off while the remote is busy, the fetch's own call among what keeps it busy.
    try std.testing.expectError(error.SourceOff, j.startTask(.AutoFetch));

    try j.failWith(.@"Op.Fetch", .{ .name = .@"Git.Failed", .cause = "offline" }, j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .CreateBranchDialog }); // the dialog and its input stay
    const model = (try j.shown()).top().view_model.CreateBranchDialog;
    try expectEqualStrings("topic", (try j.form(.CreateBranchDialog)).fields.name.?);
    try expectEqual(.AutoFetch, j.app.notice.get().?.task.?);
    try expectEqualStrings("offline", j.app.notice.get().?.err.cause);
    try expectEqualStrings("Couldn't fetch: offline", model.notice.?.text);
    try expectEqual(null, (try j.shown()).@"error");

    try j.startTask(.AutoFetch);
    try j.finishWith(.@"Op.Fetch", j.status(.{ .behind = 3 }));
    try expectEqual(null, (try j.shown()).top().view_model.CreateBranchDialog.notice); // it worked this time
    try expectEqual(.behind, j.state().repo.remoteStatus);
}

test "AutoFetch doesn't start during a push, or without a remote" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    // The source that starts it is off: its condition is the task's.
    try std.testing.expectError(error.SourceOff, j.startTask(.AutoFetch));
    try j.finishWith(.@"Op.Push", j.status(.{ .remote = false, .published = &.{} }));
    try std.testing.expectError(error.SourceOff, j.startTask(.AutoFetch));
}

test "progress comes with the call's entry in the event" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    const id = try j.idOf(.@"Op.Fetch");
    try expectEqual(null, (try j.shown()).running[0].progress);
    j.progress(id, .{ .@"Git.Fetch" = .{ .phase = "Receiving objects", .percent = 40 } });
    const entry = (try j.shown()).running[0];
    try expectEqual(id, entry.id);
    try expectEqualStrings("Receiving objects", entry.progress.?.@"Git.Fetch".phase.?);
    try expectEqual(40, entry.progress.?.@"Git.Fetch".percent.?);
    j.progress(id, .{ .@"Git.Push" = .{} }); // the data of another effect than the one in flight
    try j.expectRejected(.wrong_payload);
    // The status after the fetch reports none.
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = {} });
    try expectEqual(null, (try j.shown()).running[0].progress);
}

test "the event lists the request the machine keeps a slot for first" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    j.send(.@"remote.fetch", {});
    try j.expectRunning(&.{ .@"Op.Fetch", .@"Op.LoadDiff" });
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
    try expectEqual(null, (try j.shown()).top().view_model.ChangesView.notice);
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
    try j.expectRunning(&.{});
}

test "a status that can't be read after a cancelled pull is said, and not read again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    const id = try j.idOf(.@"Op.Pull");
    j.cancel(id);
    // The pull may have fetched or merged before it stopped: what it left is read.
    try j.fail(.@"Op.Pull", .{ .name = .Cancelled, .cause = "Op.Pull was cancelled" });
    j.cancel(id);
    try j.fail(.@"Op.Pull", .{ .name = .Cancelled, .cause = "Op.Pull was cancelled" });
    // The user stopped it: the status isn't read again, and what is shown is from before the pull,
    // which the core says.
    try j.expectSteps(&.{ .@"Git.Pull", .@"Git.Status" });
    try j.expectRunning(&.{});
    try j.expectStack(&.{.ChangesView});
    try expect(j.state().repo.statusUnread);
    try expectEqualStrings("Couldn't read the changes: Op.Pull was cancelled", j.app.notice.get().?.text);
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
    try expectEqual(null, (try j.shown()).@"error"); // a cancel shows no error
    const form = try j.form(.CloneRepositoryDialog);
    try expectEqualStrings("https://example.com/ada/engine.git", form.fields.source.?);

    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.CloneRepository", j.status(.{ .repository = "/r/engine.git", .changes = &.{} }));
    try j.expectSteps(&.{
        .@"Git.Clone", .@"Git.Status", .@"Git.Clone", .@"Git.Status", .@"State.Open",
    });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("/r/engine.git", j.app.current.get().?);
    try expectEqual(2, j.app.repositoryList().len);
}

/// The newest call of `op` runs up to `effect`, each step before it ending without a result, and
/// is cancelled there: that step fails with `Cancelled`, and what is left of the call reads `left`.
fn cancelAt(j: *Journey, op: journey.M.Operation, effect: journey.M.Effect, left: t.Status) !void {
    const id = try j.idOf(op);
    while (true) {
        const r = j.rt.request(id) orelse return error.TestCallNotInFlight;
        const waits = r.waitsFor().?;
        if (waits == effect) break;
        switch (waits) {
            inline else => |e| if (journey.M.ResultOf(e) == void)
                j.resolve(id, .{ .result = @unionInit(journey.M.Result, @tagName(e), {}) })
            else
                return error.TestStepHasAResult,
        }
    }
    j.cancel(id);
    try j.fail(op, .{ .name = .Cancelled, .cause = "" });
    if (j.rt.awaits(id)) try j.finishWith(op, left);
    try j.expectRunning(&.{});
}

test "a cancelled push, force push, publish, fetch, pull or save of the settings shows no error" {
    const branches: []const []const u8 = &.{ "main", "feature-y" };
    const Case = struct { over: journey.Over, action: journey.M.Action, op: journey.M.Operation };
    const cases = [_]Case{
        .{ .over = .{}, .action = .@"remote.fetch", .op = .@"Op.Fetch" },
        .{ .over = .{ .behind = 1 }, .action = .@"remote.pull", .op = .@"Op.Pull" },
        .{ .over = .{ .ahead = 1 }, .action = .@"remote.push", .op = .@"Op.Push" },
        .{ .over = .{ .ahead = 1, .behind = 1 }, .action = .@"remote.forcePush", .op = .@"Op.ForcePush" },
        .{
            .over = .{ .branch = "feature-y", .branches = branches, .published = &.{"main"} },
            .action = .@"branch.publish",
            .op = .@"Op.PublishBranch",
        },
    };
    inline for (cases) |case| {
        const j = try Journey.start(.{});
        defer j.destroy();
        j.notify(.{ .status = j.status(case.over) });
        j.send(case.action, {});
        if (case.op == .@"Op.ForcePush") {
            try j.expectStack(&.{ .ChangesView, .ConfirmForcePushDialog });
            j.send(.@"dialog.submit", {});
        }
        const effect: journey.M.Effect = switch (case.op) {
            .@"Op.Fetch" => .@"Git.Fetch",
            .@"Op.Pull" => .@"Git.Pull",
            else => .@"Git.Push",
        };
        try cancelAt(j, case.op, effect, j.status(case.over));
        try j.expectStack(&.{.ChangesView});
        try expectEqual(null, (try j.shown()).@"error");
    }

    // Saving the settings publishes the branch where a remote was set: the dialog stays, with its URL.
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    const no_remote: journey.Over = .{ .remote = false, .published = &.{} };
    j.notify(.{ .status = j.status(no_remote) });
    j.send(.@"remote.push", {});
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = .{} });
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "https://example.com/ada/demo.git" } });
    j.send(.@"dialog.submit", {});
    try cancelAt(j, .@"Op.SaveRepositorySettings", .@"Git.Push", j.status(.{ .published = &.{} }));
    try j.expectStack(&.{ .ChangesView, .RepositorySettingsDialog });
    try expectEqual(null, (try j.shown()).@"error");
    const form = try j.form(.RepositorySettingsDialog);
    try expectEqualStrings("https://example.com/ada/demo.git", form.fields.remoteUrl.?);
}

test "the remote's button says what a click does, as the route takes it, and counts the commits" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const Case = struct { over: journey.Over, action: t.RemoteAction, title: []const u8, op: ?journey.M.Operation };
    const cases = [_]Case{
        .{ .over = .{}, .action = .fetch, .title = "Fetch origin", .op = .@"Op.Fetch" },
        .{ .over = .{ .ahead = 2 }, .action = .push, .title = "Push origin", .op = .@"Op.Push" },
        .{ .over = .{ .behind = 1 }, .action = .pull, .title = "Pull origin", .op = .@"Op.Pull" },
        .{ .over = .{ .ahead = 2, .behind = 1 }, .action = .pull, .title = "Pull origin", .op = .@"Op.Pull" },
        .{ .over = .{ .published = &.{} }, .action = .publish, .title = "Publish branch", .op = .@"Op.PublishBranch" },
        .{ .over = .{ .remote = false, .remoteName = null }, .action = .addRemote, .title = "Add remote", .op = null },
        // A status that names no remote: the button says the verb alone.
        .{ .over = .{ .remoteName = null }, .action = .fetch, .title = "Fetch", .op = .@"Op.Fetch" },
    };
    for (cases) |case| {
        j.notify(.{ .status = j.status(case.over) });
        const button = (try j.shown()).top().view_model.ChangesView.remote;
        try expectEqual(case.action, button.action);
        try expectEqualStrings(case.title, button.title);
        try expect(!button.busy);
        try expectEqual(case.over.ahead, button.ahead);
        try expectEqual(case.over.behind, button.behind);
        j.send(.@"remote.primary", {});
        if (case.op) |op| {
            try j.finishWith(op, j.status(case.over));
        } else {
            try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = .{} });
            try j.expectStack(&.{ .ChangesView, .RepositorySettingsDialog });
            j.send(.@"dialog.cancel", {});
        }
    }
}

test "the remote's button words its subtitle and its counts" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 2, .behind = 1 }) });
    var button = (try j.shown()).top().view_model.ChangesView.remote;
    try expectEqualStrings("2\u{2191} 1\u{2193}", button.badge.?);
    try expectEqual(null, button.subtitle);
    // Its help says what a click does, and the button of its menu is shown with a remote
    // (docs/adr/0104-the-toolbar-words-its-help-and-the-remotes-menu.md).
    try expectEqualStrings("Pull 1 commit from origin", button.help);
    try expect(button.hasMenu);
    j.notify(.{ .status = j.status(.{ .published = &.{} }) });
    button = (try j.shown()).top().view_model.ChangesView.remote;
    try expectEqualStrings("Publish this branch to origin", button.subtitle.?);
    try expectEqualStrings("Publish this branch to origin", button.help);
    try expectEqual(null, button.badge);
    try expect(button.hasMenu); // fetching is offered for a branch not published
    j.notify(.{ .status = j.status(.{ .remote = false, .remoteName = null }) });
    button = (try j.shown()).top().view_model.ChangesView.remote;
    try expectEqualStrings("Enter the URL of this repository's remote", button.subtitle.?);
    try expect(!button.hasMenu);
    try expect(!try j.can(.@"remote.fetch") and !try j.can(.@"remote.forcePush"));
}

/// What the remote's button of the changes view shown says of the last fetch.
fn fetched(j: *Journey) !?[]const u8 {
    return (try j.shown()).top().view_model.ChangesView.remote.fetched;
}

test "the remote's button says when the repository was last fetched, by the status after a fetch" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // A repository git never fetched: no `FETCH_HEAD`.
    try expectEqualStrings("Never fetched", (try fetched(j)).?);

    // 2026-11-17 13:03 UTC.
    const at: i64 = 1794920580;
    try j.post(.{ .minute = .{ .milliseconds = at * std.time.ms_per_s } });
    j.send(.@"remote.fetch", {});
    try j.finishWith(.@"Op.Fetch", j.status(.{ .lastFetched = at }));
    try expectEqualStrings("Last fetched just now", (try fetched(j)).?);
    // Hours on, the minute words it again.
    try j.post(.{ .minute = .{ .milliseconds = (at + 5 * std.time.s_per_hour) * std.time.ms_per_s } });
    try expectEqualStrings("Last fetched 5 hours ago", (try fetched(j)).?);
    // A repository last fetched long before says the date, in UTC.
    j.notify(.{ .status = j.status(.{ .lastFetched = at - 30 * std.time.s_per_day }) });
    try expectEqualStrings("Last fetched 2026-10-18 13:03 UTC", (try fetched(j)).?);
    // Without a remote nothing is fetched, and the button says nothing of it.
    j.notify(.{ .status = j.status(.{ .remote = false, .remoteName = null, .lastFetched = at }) });
    try expectEqual(null, try fetched(j));
}

test "while a call of the remote runs, the button says which, in every main view" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    var button = (try j.shown()).top().view_model.ChangesView.remote;
    try expect(button.busy);
    try expectEqualStrings("Pushing to origin", button.title);
    try expectEqualStrings("Hang on\u{2026}", button.subtitle.?);
    try expectEqual(.push, button.action); // what a click does once the push is over
    try expect(!try j.can(.@"remote.primary"));

    j.send(.@"area.select", .{ .area = .history });
    try expectEqualStrings("Pushing to origin", (try j.shown()).top().view_model.HistoryView.remote.title);
    try j.finishWith(.@"Op.Push", j.status(.{}));
    button = (try j.shown()).top().view_model.HistoryView.remote;
    try expect(!button.busy);
    try expectEqualStrings("Fetch origin", button.title);

    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    j.send(.@"remote.fetch", {});
    try expectEqualStrings("Fetching origin", (try j.shown()).top().view_model.StashView.remote.title);
}

test "the menu under the remote's button words its items with the remote" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .behind = 1 }) });
    j.send(.@"remoteMenu.toggle", {});
    try j.expectView(.RemoteActionMenu);
    const menu = (try j.shown()).top().view_model.RemoteActionMenu;
    try expectEqualStrings("Fetch origin", menu.fetch.title);
    try expectEqualStrings("Fetch the latest changes from origin", menu.fetch.description.?);
    try expectEqualStrings("Force push origin", menu.forcePush.title);
    try expectEqualStrings("Overwrite any changes on origin with your local changes", menu.forcePush.description.?);
    try expect(try j.can(.@"remote.fetch"));
    try expect(try j.can(.@"remote.forcePush")); // diverged
}
