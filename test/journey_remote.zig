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
    try expectEqualStrings("main", (try j.request(.@"Op.Fetch")).request.@"Op.Fetch".branch.?);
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
    j.send(.@"remote.push", {});
    const publish = try j.step(.@"Op.PublishBranch", .@"Git.Push");
    try expectEqual(.plain, publish.kind);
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
    try expectEqualStrings("feature-y", (try j.request(.@"Op.Fetch")).request.@"Op.Fetch".branch.?);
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
    try expect(j.state().repo.conflicted);
}

// ---- a pull that rebases over changes stashes them first, as a rebase does ----
// docs/adr/index.md#0210, docs/adr/index.md#0218,
// docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md

const made_stash: t.Stashed = .{ .stashed = true };
const credentials: t.GitPrompt = .{ .credentials = .{ .host = "example.com" } };

/// What git says where a pull or a restore of the stash stops at a conflict.
const conflict: journey.Rt.OpError = .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" };

/// The status a restore that conflicts leaves: the conflicts, and nothing that waits.
fn conflictsLeft(j: *Journey) t.Status {
    return j.status(.{ .pullRebases = true, .operation = .conflictsLeft, .conflicts = journey.app_js_conflicted });
}

/// A pull that rebases main, one commit behind, over the changes of the journeys' start: the
/// question of the stash opens over the changes.
fn openPullStashQuestion(j: *Journey) !void {
    j.notify(.{ .status = j.status(.{ .behind = 1, .pullRebases = true }) });
    j.send(.@"remote.pull", {});
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog });
    try j.expectSteps(&.{});
}

test "a pull that rebases over changes asks to stash them, then stashes, pulls and restores them" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openPullStashQuestion(j);
    const asked = (try j.shown()).top().view_model.StashBeforeRebaseDialog.confirmation;
    try expectEqualStrings("Stash Changes and Pull", asked.title);
    try expectEqualStrings("Stash Changes and Pull", asked.primary);
    try expect(!asked.destructive);
    try expectEqual(0, j.unresolved());

    j.send(.@"dialog.submit", {});
    try expectEqualStrings("main", (try j.request(.@"Op.StashAndPull")).request.@"Op.StashAndPull".branch);
    try expectEqualStrings("Stashing the changes\u{2026}", (try j.busy()).?);
    try expectEqual(.busy, j.state().repo.remoteStatus);
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    const pull = try j.step(.@"Op.StashAndPull", .@"Git.Pull");
    try expectEqualStrings("main", pull.branch.?);
    try expect(pull.mayAsk); // asked from a dialog of the window: git may ask
    try expectEqualStrings("Pulling\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Pull" = .{} });
    _ = try j.step(.@"Op.StashAndPull", .@"Git.StashPop");
    try expectEqualStrings("Restoring the stashed changes\u{2026}", (try j.busy()).?);
    try j.finishWith(.@"Op.StashAndPull", j.status(.{ .pullRebases = true }));
    try j.expectSteps(&.{
        .@"Git.StashPush",  .@"Git.Pull",   .@"Git.StashPop",
        .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues",
    });
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).@"error");
    try expect(!j.state().repo.hasStash);
    try expect(j.state().repo.hasChanges);
}

test "a pull asks to stash only where it rebases over changes on a branch, from its button too" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // A pull that merges asks nothing before it: it asks once it fetched, where changes are in the
    // way of its merge.
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    try j.expectStack(&.{.ChangesView});
    try j.finishWith(.@"Op.Pull", j.status(.{}));
    // One that rebases with nothing changed asks nothing either.
    j.notify(.{ .status = j.status(.{ .behind = 1, .pullRebases = true, .changes = no_changes }) });
    j.send(.@"remote.primary", {});
    try j.expectStack(&.{.ChangesView});
    try j.finishWith(.@"Op.Pull", j.status(.{ .pullRebases = true, .changes = no_changes }));
    // Over changes, the remote's button asks as the menu does; cancelled, nothing runs.
    j.notify(.{ .status = j.status(.{ .behind = 1, .pullRebases = true }) });
    j.send(.@"remote.primary", {});
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog });
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.ChangesView});
    try expectEqual(0, j.unresolved());
}

test "a pull over changes on a branch that has a stash asks first to overwrite it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1, .pullRebases = true, .stash = true }) });
    j.send(.@"remote.pull", {});
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog, .ConfirmOverwriteStashDialog });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Pull" = .{} });
    try j.finishWith(.@"Op.StashAndPull", j.status(.{ .pullRebases = true }));
    // Done, both questions close (ADR 0247).
    try j.expectStack(&.{.ChangesView});
}

test "a pull over changes that stops at a conflict keeps the stash, and one whose restore conflicts drops it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openPullStashQuestion(j);
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    // The rebase of the pull stops: the restore is not run, and the stash stays on git's stack.
    const stopped = j.status(.{
        .pullRebases = true,
        .changes = no_changes,
        .stash = true,
        .operation = .rebase,
        .conflicts = journey.app_js_conflicted,
    });
    try j.failWith(.@"Op.StashAndPull", conflict, stopped);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Pull", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    // The conflicts take the question's place.
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    try expectEqual(.rebase, j.app.st().operation.?);
    try expect(j.state().repo.hasStash);
    j.send(.@"dialog.cancel", {});

    // Pulled to its end, the restore conflicts: every dialog closes, the changes show the conflicts
    // with their banner, and no notice: the pull is done (ADR 0248).
    j.notify(.{ .status = j.status(.{ .behind = 1, .pullRebases = true }) });
    j.send(.@"remote.pull", {});
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Pull" = .{} });
    try j.failWith(.@"Op.StashAndPull", conflict, conflictsLeft(j));
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Pull", .@"Git.StashPop", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    try j.expectStack(&.{.ChangesView});
    const changes = (try j.shown()).top().view_model.ChangesView;
    try expect(changes.banner != null);
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expectEqual(null, changes.notice);
    try expect(!j.state().repo.hasStash);
}

test "a pull over changes that fails restores the stash, and a restore that conflicts then says why it failed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openPullStashQuestion(j);
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    // The remote fails, and nothing waits: the stash is restored before the call ends.
    const nothing_waits = j.status(.{ .behind = 1, .pullRebases = true, .changes = no_changes, .stash = true });
    const refused = "fatal: unable to access 'https://example.com/': Could not resolve host";
    try j.failWith(.@"Op.StashAndPull", .{ .name = .@"Remote.Failed", .cause = refused }, nothing_waits);
    _ = try j.step(.@"Op.StashAndPull", .@"Git.StashPop");
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPop" = {} });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Status" = j.status(.{ .behind = 1, .pullRebases = true }) });
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Pull", .@"Git.Status", .@"Git.StashPop", .@"Git.Status" });
    const failure = (try j.shown()).@"error".?;
    try expectEqual(.@"Remote.Failed", failure.name);
    try expect(std.mem.indexOf(u8, failure.cause, refused) != null);
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog, .ErrorDialog });
    try expect(!j.state().repo.hasStash);
    try expect(j.state().repo.hasChanges);
    j.send(.@"dialog.cancel", {});

    // Again, the restore conflicts: the changes show the conflicts, and a notice says why the pull
    // failed (ADR 0248).
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    const locked = "fatal: Unable to create '.git/index.lock': File exists.";
    try j.failWith(.@"Op.StashAndPull", .{ .name = .@"Git.Failed", .cause = locked }, nothing_waits);
    try j.failWith(.@"Op.StashAndPull", conflict, conflictsLeft(j));
    try j.expectStack(&.{.ChangesView});
    const changes = (try j.shown()).top().view_model.ChangesView;
    try expect(changes.banner != null);
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expectEqualStrings("Couldn't pull: " ++ locked ++ "\nCONFLICT in app.js", changes.notice.?.text);
}

test "a pull over changes whose question is cancelled, or that is cancelled, restores the stash and says nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openPullStashQuestion(j);
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    // git asks over the question of the stash; cancelled, git is given up, and the stash restored.
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Pull" = .{ .prompt = credentials } });
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog, .SignInDialog });
    j.send(.@"dialog.cancel", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.GiveUp" = {} });
    const nothing_waits = j.status(.{ .behind = 1, .pullRebases = true, .changes = no_changes, .stash = true });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Status" = nothing_waits });
    _ = try j.step(.@"Op.StashAndPull", .@"Git.StashPop");
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPop" = {} });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Status" = j.status(.{ .behind = 1, .pullRebases = true }) });
    try j.expectSteps(&.{
        .@"Git.StashPush", .@"Git.Pull", .@"Git.GiveUp", .@"Git.Status", .@"Git.StashPop", .@"Git.Status",
    });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
    try expect(!j.state().repo.hasStash);

    // Cancelled while it fetches, it restores the stash the same way.
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    j.cancel(try j.idOf(.@"Op.StashAndPull"));
    try j.fail(.@"Op.StashAndPull", .{ .name = .Cancelled, .cause = "Op.StashAndPull was cancelled" });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Status" = nothing_waits });
    _ = try j.step(.@"Op.StashAndPull", .@"Git.StashPop");
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPop" = {} });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Status" = j.status(.{ .behind = 1, .pullRebases = true }) });
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
    try expect(!j.state().repo.hasStash);
}

// ---- a pull whose merge changes are in the way of asks to stash them before it merges ----

/// A pull that merges main, one commit behind, over the changes of the journeys' start, fetched,
/// and merged nothing: `app.js` is in the way of its merge.
fn pullInTheWay(j: *Journey) !void {
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    try j.expectStack(&.{.ChangesView});
    try j.answer(.@"Op.Pull", .{ .@"Git.Pull" = .{ .inTheWay = &.{"app.js"} } });
    try j.answer(.@"Op.Pull", .{ .@"Git.Status" = j.status(.{ .behind = 1 }) });
}

test "a pull whose merge changes are in the way of fetches, asks to stash them, and then pulls and restores" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try pullInTheWay(j);
    try j.expectSteps(&.{ .@"Git.Pull", .@"Git.Status" });
    // The question opens, and git's refusal is never shown.
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog });
    try expectEqual(null, (try j.shown()).@"error");
    const asked = (try j.shown()).top().view_model.StashBeforeRebaseDialog.confirmation;
    try expectEqualStrings("Stash Changes and Pull", asked.title);
    try expectEqualStrings(
        "The pull would overwrite your changes to app.js. Your changes are stashed on main before the pull, " ++
            "and restored after it. If the pull stops at a conflict, they stay stashed: restore them from the " ++
            "stashed changes once it is done.",
        asked.message,
    );
    try expectEqualStrings("Stash Changes and Pull", asked.primary);

    j.send(.@"dialog.submit", {});
    try expectEqualStrings("main", (try j.request(.@"Op.StashAndPull")).request.@"Op.StashAndPull".branch);
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Pull" = .{} });
    _ = try j.step(.@"Op.StashAndPull", .@"Git.StashPop");
    try j.finishWith(.@"Op.StashAndPull", j.status(.{}));
    try j.expectSteps(&.{
        .@"Git.StashPush",  .@"Git.Pull",   .@"Git.StashPop",
        .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues",
    });
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).@"error");
    try expect(j.state().repo.hasChanges);
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
}

test "a pull whose merge nothing is in the way of asks nothing; one cancelled at the question changes nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // Changes that are not in the way: it pulls as it is, over them.
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    try j.answer(.@"Op.Pull", .{ .@"Git.Pull" = .{} });
    try j.finishWith(.@"Op.Pull", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(0, j.unresolved());

    // Cancelled, the question closes; what the fetch brought shows, and the changes stay.
    try pullInTheWay(j);
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog });
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.ChangesView});
    try expectEqual(0, j.unresolved());
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(.behind, j.state().repo.remoteStatus);
    try expect(j.state().repo.hasChanges);
}

test "a pull whose merge changes are in the way of, on a branch with a stash, asks first to overwrite it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1, .stash = true }) });
    j.send(.@"remote.pull", {});
    try j.answer(.@"Op.Pull", .{ .@"Git.Pull" = .{ .inTheWay = &.{ "app.js", "notes.txt", "a.c", "b.c" } } });
    try j.answer(.@"Op.Pull", .{ .@"Git.Status" = j.status(.{ .behind = 1, .stash = true }) });
    const asked = (try j.shown()).top().view_model.StashBeforeRebaseDialog.confirmation;
    const named = "The pull would overwrite your changes to app.js, notes.txt and 2 other files. ";
    try expect(std.mem.startsWith(u8, asked.message, named));
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog, .ConfirmOverwriteStashDialog });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Pull" = .{} });
    try j.finishWith(.@"Op.StashAndPull", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
}

test "a pull that stashed first, whose merge something is still in the way of, restores the stash and says why" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try pullInTheWay(j);
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPush" = made_stash });
    // A file came back from outside, in the way again: nothing was merged, and the stash comes back.
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Pull" = .{ .inTheWay = &.{"app.js"} } });
    const nothing_waits = j.status(.{ .behind = 1, .stash = true });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Status" = nothing_waits });
    _ = try j.step(.@"Op.StashAndPull", .@"Git.StashPop");
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.StashPop" = {} });
    try j.answer(.@"Op.StashAndPull", .{ .@"Git.Status" = j.status(.{ .behind = 1 }) });
    try j.expectSteps(&.{
        .@"Git.Pull",   .@"Git.Status",   .@"Git.StashPush", .@"Git.Pull",
        .@"Git.Status", .@"Git.StashPop", .@"Git.Status",
    });
    const failure = (try j.shown()).@"error".?;
    try expectEqual(.@"Git.Failed", failure.name);
    const why = "The merge would overwrite your changes to app.js. Commit or stash them first.";
    try expect(std.mem.indexOf(u8, failure.cause, why) != null);
    try j.expectStack(&.{ .ChangesView, .StashBeforeRebaseDialog, .ErrorDialog });
    try expect(!j.state().repo.hasStash);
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
    // (docs/adr/index.md#0121).
    try expectEqual(.noRemote, j.state().repo.remoteStatus);
    try j.loadRepositorySettings(.{});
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
    try expectEqual(.plain, publish.kind);
    try expectEqualStrings("Publishing the branch\u{2026}", (try j.busy()).?);
    // The remote's button is busy as it is for a publish, and no fetch is due meanwhile.
    try expectEqual(.busy, j.state().repo.remoteStatus);
    const button = (try j.shown()).stack[0].view_model.ChangesView.chrome.remote;
    try expect(button.busy);
    try expectEqualStrings("Publishing branch", button.title);
    try std.testing.expectError(error.SourceOff, j.startTask(.AutoFetch));
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.Push" = .{} });
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.Status" = j.status(.{}) });
    try j.expectSteps(&.{
        .@"Git.SigningKeys",
        .@"Git.RepositorySettings",
        .@"Git.SetRemote",
        .@"Git.Push",
        .@"Git.Status",
    });
    try j.expectStack(&.{.ChangesView});
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
}

test "a publish the remote rejects after the URL is saved asks to fetch in place of the settings" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remote = false, .published = &.{} }) });
    j.send(.@"remote.push", {});
    try j.loadRepositorySettings(.{});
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
    try j.loadRepositorySettings(.{});
    try expectEqualStrings("Save", (try j.shown()).top().view_model.RepositorySettingsDialog.primary);
    j.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "https://example.com/ada/demo.git" } });
    j.send(.@"dialog.submit", {});
    try expectEqual(null, (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings".publish);
    // A save that publishes nothing is no call of the remote.
    try expectEqual(.noRemote, j.state().repo.remoteStatus);
}

test "a pushed commit can't be undone" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update" } });
    j.send(.@"commit.submit", {});
    const made: t.CommitInfo = .{ .sha = "c3", .summary = "Update", .pushed = false, .tags = &.{} };
    try j.finishWith(.@"Op.Commit", j.status(.{ .changes = &.{}, .ahead = 1, .commits = &.{made} }));
    try expect(try j.can(.@"commit.undo"));
    var pushed = made;
    pushed.pushed = true;
    j.send(.@"remote.push", {});
    try j.finishWith(.@"Op.Push", j.status(.{ .changes = &.{}, .commits = &.{pushed} }));
    try expect(!try j.can(.@"commit.undo"));
}

test "a commit is undone only while it is HEAD" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update" } });
    j.send(.@"commit.submit", {});
    const made: t.CommitInfo = .{ .sha = "c3", .summary = "Update", .pushed = false, .tags = &.{} };
    try j.finishWith(.@"Op.Commit", j.status(.{ .changes = &.{}, .ahead = 1, .commits = &.{made} }));
    try expect(try j.can(.@"commit.undo"));
    // Another branch checked out outside GitDesk: its HEAD is no commit made here, and the
    // changes view names none.
    const other: t.CommitInfo = .{ .sha = "f1", .summary = "Feature", .pushed = true, .tags = &.{} };
    j.notify(.{ .status = j.status(.{ .branch = "feature-x", .changes = &.{}, .commits = &.{other} }) });
    try expect(!try j.can(.@"commit.undo"));
    try expectEqual(null, (try j.shown()).top().view_model.ChangesView.lastCommit);
}

/// A commit made outside GitDesk, which no remote holds.
const outside: t.CommitInfo = .{ .sha = "c4", .summary = "Made in a terminal", .pushed = false, .tags = &.{} };
const pushed_head: t.CommitInfo = .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{} };

test "Undo is offered for the most recent local commit, however it was made" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(!try j.can(.@"commit.undo")); // HEAD is on origin
    // A commit made in a terminal, ahead of the branch's upstream.
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = &.{ outside, pushed_head }, .totalCommits = 3 }) });
    try expect(try j.can(.@"commit.undo"));
    try expectEqualStrings("Committed: Made in a terminal", (try j.modelOf(.ChangesView)).lastCommit.?);
    // A branch without an upstream: its HEAD is local while no remote's branch holds it.
    const unpublished: []const []const u8 = &.{"main"};
    const work: []const t.CommitInfo = &.{ outside, pushed_head };
    j.notify(.{ .status = j.status(.{ .branch = "work", .published = unpublished, .commits = work }) });
    try expect(try j.can(.@"commit.undo"));
    j.notify(.{ .status = j.status(.{ .branch = "work", .published = unpublished }) });
    try expect(!try j.can(.@"commit.undo"));
    // A detached HEAD offers none.
    j.notify(.{ .status = j.status(.{ .tip = .detached, .branch = "", .commits = &.{ outside, pushed_head } }) });
    try expect(!try j.can(.@"commit.undo"));
    // The first commit of a branch, which has no parent to go back to, is undone as its branch
    // goes (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md); a
    // remote's branch that holds it keeps it.
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = &.{outside}, .totalCommits = 1 }) });
    try expect(try j.can(.@"commit.undo"));
    try expectEqualStrings("Committed: Made in a terminal", (try j.modelOf(.ChangesView)).lastCommit.?);
    j.notify(.{ .status = j.status(.{ .commits = &.{pushed_head}, .totalCommits = 1 }) });
    try expect(!try j.can(.@"commit.undo"));
}

test "Undo is hidden for the first commit of a branch while something waits, which its branch would leave" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const file: t.Conflict = .{ .path = "app.js", .head = .modified, .incoming = .modified };
    const waits = [_]struct { ?t.Operation, []const t.Conflict }{
        .{ .merge, &.{file} },
        .{ .cherryPick, &.{} },
        .{ .conflictsLeft, &.{file} },
    };
    for (waits) |w| {
        j.notify(.{ .status = j.status(.{
            .ahead = 1,
            .operation = w[0],
            .conflicts = w[1],
            .commits = &.{outside},
            .totalCommits = 1,
        }) });
        try expect(!try j.can(.@"commit.undo"));
    }
    // A commit with a parent is offered while a merge waits, as GitHub Desktop offers it.
    j.notify(.{ .status = j.status(.{
        .ahead = 1,
        .operation = .merge,
        .conflicts = &.{file},
        .commits = &.{ outside, pushed_head },
        .totalCommits = 3,
    }) });
    try expect(try j.can(.@"commit.undo"));
}

test "Undo is hidden for a commit with a tag, which would keep it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    var head = outside;
    head.tags = &.{"v2"};
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = &.{ head, pushed_head }, .totalCommits = 3 }) });
    try expect(!try j.can(.@"commit.undo"));
    try expectEqual(null, (try j.modelOf(.ChangesView)).lastCommit);
    // The first commit of a branch too.
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = &.{head}, .totalCommits = 1 }) });
    try expect(!try j.can(.@"commit.undo"));
}

test "Undo is hidden while a rebase waits at a conflict" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const file: t.Conflict = .{ .path = "app.js", .head = .modified, .incoming = .modified };
    j.notify(.{ .status = j.status(.{
        .ahead = 1,
        .operation = .rebase,
        .conflicts = &.{file},
        .commits = &.{ outside, pushed_head },
        .totalCommits = 3,
    }) });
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
    try expectEqualStrings("main", request.request.@"Op.Fetch".branch.?);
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
    try j.answer(.@"Op.Fetch", .{ .@"Git.Fetch" = .{} });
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
    try expectEqualStrings("/r/engine", request.request.@"Op.CloneRepository".path);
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
    try j.finishWith(.@"Op.CloneRepository", j.status(.{ .repository = "/r/engine", .changes = &.{} }));
    // The window opens it, and reads its issues after it.
    try j.expectSteps(&.{
        .@"Git.Clone", .@"Git.Status", .@"Git.Clone", .@"Git.Status", .@"State.Open", .@"Git.Issues",
    });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("/r/engine", j.app.current.get().?);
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
            .action = .@"remote.push",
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
    try j.loadRepositorySettings(.{});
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
        .{
            .over = .{ .remote = false, .remoteName = null, .published = &.{} },
            .action = .addRemote,
            .title = "Add remote",
            .op = null,
        },
        // A status that names no remote: the button says the verb alone.
        .{ .over = .{ .remoteName = null }, .action = .fetch, .title = "Fetch", .op = .@"Op.Fetch" },
    };
    for (cases) |case| {
        j.notify(.{ .status = j.status(case.over) });
        const button = (try j.shown()).top().view_model.ChangesView.chrome.remote;
        try expectEqual(case.action, button.action);
        try expectEqualStrings(case.title, button.title);
        try expect(!button.busy);
        j.send(.@"remote.primary", {});
        if (case.op) |op| {
            try j.finishWith(op, j.status(case.over));
        } else {
            try j.loadRepositorySettings(.{});
            try j.expectStack(&.{ .ChangesView, .RepositorySettingsDialog });
            j.send(.@"dialog.cancel", {});
        }
    }
}

test "the remote's button words its help and its counts" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 2, .behind = 1 }) });
    var button = (try j.shown()).top().view_model.ChangesView.chrome.remote;
    try expectEqualStrings("2\u{2191} 1\u{2193}", button.badge.?);
    // Its help says what a click does, and the button of its menu is shown with a remote
    // (docs/adr/index.md#0104).
    try expectEqualStrings("Pull 1 commit from origin", button.help);
    try expect(button.hasMenu);
    j.notify(.{ .status = j.status(.{ .published = &.{} }) });
    button = (try j.shown()).top().view_model.ChangesView.chrome.remote;
    try expectEqualStrings("Publish branch", button.title);
    try expectEqualStrings("Publish this branch to origin", button.help);
    try expectEqual(null, button.badge);
    try expect(button.hasMenu); // fetching is offered for a branch not published
    j.notify(.{ .status = j.status(.{ .remote = false, .remoteName = null, .published = &.{} }) });
    button = (try j.shown()).top().view_model.ChangesView.chrome.remote;
    try expectEqualStrings("Add remote", button.title);
    try expectEqualStrings("Add the URL of a remote, to publish this repository", button.help);
    try expect(!button.hasMenu);
    try expect(!try j.can(.@"remote.fetch") and !try j.can(.@"remote.forcePush"));
}

/// What the remote's button of the changes view shown says of the last fetch.
fn fetched(j: *Journey) !?[]const u8 {
    return (try j.shown()).top().view_model.ChangesView.chrome.remote.fetched;
}

test "the remote's button says when the repository was last fetched, by the status after a fetch" {
    // The shell's time zone is an hour ahead of UTC.
    var given: journey.App.Given = .every(journey.started);
    given.utc_offset = 3600;
    const j = try Journey.start(.{ .given = given });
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
    // A repository last fetched long before says the date, in the person's zone.
    j.notify(.{ .status = j.status(.{ .lastFetched = at - 30 * std.time.s_per_day }) });
    try expectEqualStrings("Last fetched 2026-10-18 14:03", (try fetched(j)).?);
    // Without a remote nothing is fetched, and the button says nothing of it.
    j.notify(.{ .status = j.status(.{ .remote = false, .remoteName = null, .published = &.{}, .lastFetched = at }) });
    try expectEqual(null, try fetched(j));
}

test "while a call of the remote runs, the button says which, in every main view" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    var button = (try j.shown()).top().view_model.ChangesView.chrome.remote;
    try expect(button.busy);
    try expectEqualStrings("Pushing to origin", button.title);
    try expectEqualStrings("Hang on\u{2026}", button.help);
    try expectEqual(.push, button.action); // what a click does once the push is over
    try expect(!try j.can(.@"remote.primary"));

    j.send(.@"area.select", .{ .area = .history });
    try expectEqualStrings("Pushing to origin", (try j.shown()).top().view_model.HistoryView.chrome.remote.title);
    try j.finishWith(.@"Op.Push", j.status(.{}));
    button = (try j.shown()).top().view_model.HistoryView.chrome.remote;
    try expect(!button.busy);
    try expectEqualStrings("Fetch origin", button.title);

    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    j.send(.@"remote.fetch", {});
    try expectEqualStrings("Fetching origin", (try j.shown()).top().view_model.StashView.chrome.remote.title);
}

// ---- the remotes' branches in the sidebar ----
// docs/adr/index.md#0215

test "the remotes' branches are a tree under each remote, apart from a local branch of the same name" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{
        .branches = &.{ "main", "origin/x" },
        .published = &.{"main"},
        .remoteBranches = &.{
            .{ .remote = "origin", .branch = "feature/a" },
            .{ .remote = "origin", .branch = "feature/b/c", .trackedBy = "main" },
            .{ .remote = "origin", .branch = "main", .head = true, .trackedBy = "main" },
            .{ .remote = "origin", .branch = "x" },
            .{ .remote = "upstream", .branch = "main", .head = true },
        },
    }) });
    const sidebar = (try j.shown()).top().view_model.ChangesView.chrome.sidebar;
    const Want = struct { kind: t.BranchRowKind, id: []const u8, name: []const u8, parent: ?u32 };
    const want = [_]Want{
        .{ .kind = .remote, .id = "refs/remotes/origin/", .name = "origin", .parent = null },
        .{ .kind = .folder, .id = "refs/remotes/origin/feature/", .name = "feature", .parent = 0 },
        .{ .kind = .branch, .id = "refs/remotes/origin/feature/a", .name = "a", .parent = 1 },
        .{ .kind = .folder, .id = "refs/remotes/origin/feature/b/", .name = "b", .parent = 1 },
        .{ .kind = .branch, .id = "refs/remotes/origin/feature/b/c", .name = "c", .parent = 3 },
        .{ .kind = .branch, .id = "refs/remotes/origin/main", .name = "main", .parent = 0 },
        .{ .kind = .branch, .id = "refs/remotes/origin/x", .name = "x", .parent = 0 },
        .{ .kind = .remote, .id = "refs/remotes/upstream/", .name = "upstream", .parent = null },
        .{ .kind = .branch, .id = "refs/remotes/upstream/main", .name = "main", .parent = 7 },
    };
    const rows = sidebar.remoteBranches;
    try expectEqual(want.len, rows.len);
    for (want, rows) |w, row| {
        try expectEqual(w.kind, row.kind);
        try expectEqualStrings(w.id, row.id);
        try expectEqualStrings(w.name, row.name);
        try expectEqual(w.parent, row.parent);
        try expect(!row.current and !row.selected and row.published);
        try expectEqual(null, row.worktree);
    }
    // A remote's row and its branches carry the remote; a folder, a remote and a branch's own
    // name as `branch.copyName` and the actions want it.
    try expectEqualStrings("origin", rows[0].remote.?);
    try expectEqual(null, rows[0].branch);
    try expectEqual(null, rows[1].branch);
    try expectEqualStrings("feature/b/c", rows[4].branch.?);
    try expectEqualStrings("upstream", rows[8].remote.?);
    // The marks: the branch each remote's HEAD names, and the local branch that tracks one.
    try expect(rows[5].isDefault and rows[8].isDefault and !rows[2].isDefault);
    try expectEqualStrings("Tracked by main", rows[5].trackedBy.?);
    try expectEqualStrings("Tracked by main", rows[4].trackedBy.?);
    try expectEqual(null, rows[6].trackedBy);
    // The local `origin/x` is a folder and a branch of Branches, by other ids.
    const local = sidebar.branches;
    try expectEqual(3, local.len);
    try expectEqualStrings("refs/heads/origin/", local[1].id);
    try expectEqualStrings("refs/heads/origin/x", local[2].id);
    try expectEqual(null, local[2].remote);
    // A status without a remote's branch has the remote's row alone, and one without a remote none.
    j.notify(.{ .status = j.status(.{ .remoteBranches = &.{} }) });
    try expectEqual(1, (try j.shown()).top().view_model.ChangesView.chrome.sidebar.remoteBranches.len);
    j.notify(.{ .status = j.status(.{ .remoteBranches = &.{}, .remotes = &.{} }) });
    try expectEqual(0, (try j.shown()).top().view_model.ChangesView.chrome.sidebar.remoteBranches.len);
}

/// origin's branches: `feature-x` and `main`, each tracked by the local branch of its name, and
/// `topic`, which none tracks.
const with_topic: []const t.RemoteBranchInfo = &.{
    .{ .remote = "origin", .branch = "feature-x", .trackedBy = "feature-x" },
    .{ .remote = "origin", .branch = "main", .head = true, .trackedBy = "main" },
    .{ .remote = "origin", .branch = "topic" },
};

const no_changes: []const t.Change = &.{};

/// The switch the newest checkout asks for is to `branch`, made from origin's `track` where it is
/// not null.
fn expectSwitch(j: *Journey, op: journey.M.Operation, branch: []const u8, track: ?[]const u8) !void {
    const asked = switch (op) {
        .@"Op.CheckoutBranch" => (try j.request(op)).request.@"Op.CheckoutBranch",
        .@"Op.StashAndCheckout" => (try j.request(op)).request.@"Op.StashAndCheckout",
        else => return error.TestExpectedCheckout,
    };
    try expectEqualStrings(branch, asked.branch);
    if (track) |name| {
        try expectEqualStrings("origin", asked.track.?.remote);
        try expectEqualStrings(name, asked.track.?.branch);
    } else try expectEqual(null, asked.track);
}

test "a double click on a remote's branch checks out the local branch that tracks it, or makes one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes, .remoteBranches = with_topic }) });
    // Tracked: the local branch is checked out, as any is.
    j.send(.@"remoteBranch.checkout", .{ .remote = "origin", .branch = "feature-x" });
    try expectSwitch(j, .@"Op.CheckoutBranch", "feature-x", null);
    try j.finishWith(.@"Op.CheckoutBranch", j.status(.{
        .branch = "feature-x",
        .changes = no_changes,
        .remoteBranches = with_topic,
    }));
    // Tracked by none: a branch of its name is made, tracking it, and checked out, in one switch.
    j.send(.@"remoteBranch.checkout", .{ .remote = "origin", .branch = "topic" });
    const asked = try j.step(.@"Op.CheckoutBranch", .@"Git.Switch");
    try expectEqualStrings("topic", asked.branch);
    try expectEqualStrings("origin", asked.track.?.remote);
    try expectEqualStrings("topic", asked.track.?.branch);
    try j.finishWith(.@"Op.CheckoutBranch", j.status(.{
        .branch = "topic",
        .branches = &.{ "main", "feature-x", "topic" },
        .changes = no_changes,
        .remoteBranches = &.{
            .{ .remote = "origin", .branch = "feature-x", .trackedBy = "feature-x" },
            .{ .remote = "origin", .branch = "main", .head = true, .trackedBy = "main" },
            .{ .remote = "origin", .branch = "topic", .trackedBy = "topic" },
        },
    }));
    const rows = (try j.shown()).top().view_model.ChangesView.chrome.sidebar.remoteBranches;
    try expectEqualStrings("Tracked by topic", rows[3].trackedBy.?);
}

test "a local branch of a remote's name that tracks nothing makes git refuse, in its words" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const taken: t.Status = j.status(.{
        .branches = &.{ "main", "feature-x", "topic" },
        .changes = no_changes,
        .remoteBranches = with_topic,
    });
    j.notify(.{ .status = taken });
    j.send(.@"remoteBranch.checkout", .{ .remote = "origin", .branch = "topic" });
    try expectSwitch(j, .@"Op.CheckoutBranch", "topic", "topic");
    const refused = "fatal: a branch named 'topic' already exists";
    try j.failWith(.@"Op.CheckoutBranch", .{ .name = .@"Git.Failed", .cause = refused }, j.status(.{
        .branches = &.{ "main", "feature-x", "topic" },
        .changes = no_changes,
        .remoteBranches = with_topic,
    }));
    try j.expectView(.ErrorDialog);
    try expectEqualStrings("main", j.app.st().branch);
}

test "a remote's branch is checked out and its name copied from its row's menu" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes, .remoteBranches = with_topic }) });
    j.send(.@"remoteBranch.contextMenu", .{ .remote = "origin", .branch = "topic" });
    try j.expectView(.RemoteBranchContextMenu);
    // A remote's branch is never the one checked out.
    try expect(try j.can(.@"branch.checkoutSelected"));
    try expectEqual(false, j.state().repo.selectedIsCurrent.?);
    j.send(.@"branch.copyName", {});
    try expectEqualStrings("origin/topic", (try j.step(.@"Op.CopyToClipboard", .@"Clipboard.Copy")).text);
    try j.finishEmpty(.@"Op.CopyToClipboard");
    j.send(.@"remoteBranch.contextMenu", .{ .remote = "origin", .branch = "topic" });
    j.send(.@"branch.checkoutSelected", {});
    try expectSwitch(j, .@"Op.CheckoutBranch", "topic", "topic");
}

test "the menu of a remote's branch offers nothing that takes a local branch" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes, .remoteBranches = with_topic }) });
    j.send(.@"remoteBranch.contextMenu", .{ .remote = "origin", .branch = "feature-x" });
    try j.expectView(.RemoteBranchContextMenu);
    try expect(!try j.can(.@"branch.new.open"));
    try expect(!try j.can(.@"branch.rename.open"));
    try expect(!try j.can(.@"branch.delete.open"));
    try expect(!try j.can(.@"branch.checkout"));
    // Sent all the same, they are refused.
    j.send(.@"branch.rename.open", {});
    try j.expectRejected(.not_available);
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    try j.expectRejected(.not_available);
    // Closed, the menu leaves them offered again; the published default branch is renamed by no
    // item of the menu bar, as GitHub Desktop's is not.
    j.send(.dismiss, {});
    try j.expectView(.ChangesView);
    try expect(try j.withheld(.@"branch.rename.open") != null);
    try expect(try j.can(.@"branch.checkout"));
    j.notify(.{ .status = j.status(.{ .branch = "feature-x", .changes = no_changes, .remoteBranches = with_topic }) });
    try expect(try j.can(.@"branch.rename.open"));
}

test "the menu bar checks out the remote's branch shown, and the dialog over changes names the local one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remoteBranches = with_topic }) });
    j.send(.@"remoteBranch.show", .{ .remote = "origin", .branch = "feature-x" });
    j.send(.@"branch.checkoutSelected", {});
    try j.expectView(.SwitchBranchDialog);
    const dialog = (try j.shown()).top().view_model.SwitchBranchDialog;
    try expectEqualStrings("Bring my changes to feature-x", dialog.changes[1].text);
    // Leaving the changes stashes them first.
    j.send(.@"branch.switch.submit", .{ .changes = .leave });
    try expectSwitch(j, .@"Op.StashAndCheckout", "feature-x", null);
}

test "a double click on a remote's branch over changes asks, and brings them to the branch it makes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remoteBranches = with_topic }) });
    j.send(.@"remoteBranch.checkout", .{ .remote = "origin", .branch = "topic" });
    try j.expectView(.SwitchBranchDialog);
    const dialog = (try j.shown()).top().view_model.SwitchBranchDialog;
    try expectEqualStrings("Bring my changes to topic", dialog.changes[1].text);
    j.send(.@"branch.switch.submit", .{ .changes = .bring });
    try expectSwitch(j, .@"Op.CheckoutBranch", "topic", "topic");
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

// ---- the tags made in GitDesk wait for the next push
// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md) ----

/// The commits of `demo` with the tags `tags` on its tip, which origin holds.
fn tagged(tags: []const []const u8) []const t.CommitInfo {
    const S = struct {
        var commits: [2]t.CommitInfo = undefined;
    };
    S.commits = .{
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = tags },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    };
    return &S.commits;
}

/// Makes the tag `name` on b2 from its menu in the history, and returns the request of the step
/// that saves the tags waiting after it.
fn makeTag(j: *Journey, name: []const u8) !t.RepositoryTags {
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.createTag", {});
    j.edit(.{ .CreateTagDialog = .{ .name = name } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.CreateTag", .{ .@"Git.Tag" = {} });
    return j.step(.@"Op.CreateTag", .@"State.TagsToPush");
}

test "a tag made is counted by a status read from outside before it was saved, though the next read fails" {
    const j = try Journey.start(.{});
    defer j.destroy();
    _ = try makeTag(j, "v2");
    // A change from outside reads the status beside the call, before the tag waits.
    j.notify(.{ .status = j.status(.{ .commits = tagged(&.{"v2"}) }) });
    try expectEqual(0, j.app.st().unpushedTags);
    try j.answer(.@"Op.CreateTag", .{ .@"State.TagsToPush" = {} });
    try expectEqual(1, j.app.st().unpushedTags);
    try j.fail(.@"Op.CreateTag", .{ .name = .@"Repository.Locked" });
    try expectEqual(1, j.app.st().unpushedTags);
}

test "a tag made waits for the next push, which names it, and is counted and marked until it succeeds" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const saved = try makeTag(j, "v2");
    try expectEqualStrings(journey.demo, saved.repository);
    try expectEqual(1, saved.tags.len);
    try expectEqualStrings("v2", saved.tags[0]);
    try j.answer(.@"Op.CreateTag", .{ .@"State.TagsToPush" = {} });
    // The status asks which of the tags that wait are gone.
    const read = try j.step(.@"Op.CreateTag", .@"Git.Status");
    try expectEqualStrings("v2", read.tags[0]);
    try j.answer(.@"Op.CreateTag", .{ .@"Git.Status" = j.status(.{ .commits = tagged(&.{"v2"}) }) });
    try expectEqual(1, j.app.st().unpushedTags);
    try expectEqual(.ahead, j.state().repo.remoteStatus);
    var button = (try j.shown()).top().view_model.HistoryView.chrome.remote;
    try expectEqual(.push, button.action);
    try expectEqualStrings("1\u{2191}", button.badge.?);
    try expectEqualStrings("Push 1 tag to origin", button.help);
    // The commit of the tag is marked as not pushed, though a branch of the remote holds it.
    const items = (try j.shown()).top().view_model.HistoryView.commits.?.items;
    try expect(items[0].unpushed and items[0].pushed and !items[1].unpushed);
    // With a commit ahead, both are counted.
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = tagged(&.{"v2"}) }) });
    button = (try j.shown()).top().view_model.HistoryView.chrome.remote;
    try expectEqualStrings("2\u{2191}", button.badge.?);
    try expectEqualStrings("Push 1 commit and 1 tag to origin", button.help);

    // A push that fails keeps them.
    j.send(.@"remote.push", {});
    try expectEqualStrings("v2", (try j.step(.@"Op.Push", .@"Git.Push")).tags[0]);
    try j.failWith(.@"Op.Push", .{ .name = .@"Remote.Failed", .cause = "no network" }, j.status(.{
        .ahead = 1,
        .commits = tagged(&.{"v2"}),
    }));
    try expectEqual(1, j.app.st().unpushedTags);
    try j.expectView(.ErrorDialog);
    j.send(.@"dialog.cancel", {});
    j.asked.clearRetainingCapacity();

    // One that succeeds takes them, and the saved state forgets them.
    j.send(.@"remote.push", {});
    try j.answer(.@"Op.Push", .{ .@"Git.Push" = .{} });
    const forgotten = try j.step(.@"Op.Push", .@"State.TagsToPush");
    try expectEqual(0, forgotten.tags.len);
    try j.finishWith(.@"Op.Push", j.status(.{ .commits = tagged(&.{"v2"}) }));
    try j.expectSteps(&.{ .@"Git.Push", .@"State.TagsToPush", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });
    try expectEqual(0, j.app.st().unpushedTags);
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
    try expect(!(try j.shown()).top().view_model.HistoryView.commits.?.items[0].unpushed);
    // The next push names none, and saves nothing.
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    try expectEqual(0, (try j.step(.@"Op.Push", .@"Git.Push")).tags.len);
    try j.finishWith(.@"Op.Push", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Push", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });
}

test "a tag deleted waits no more, and one deleted that doesn't wait saves nothing" {
    const j = try Journey.start(.{ .tags_to_push = &.{.{ .repository = journey.demo, .tags = &.{ "v1", "v2" } }} });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = tagged(&.{ "v1", "v2", "old" }) }) });
    try expectEqual(2, j.app.st().unpushedTags);
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"tag.deleteOne", .{ .tag = "v1" });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.DeleteTag", .{ .@"Git.TagDelete" = {} });
    const left = try j.step(.@"Op.DeleteTag", .@"State.TagsToPush");
    try expectEqual(1, left.tags.len);
    try expectEqualStrings("v2", left.tags[0]);
    try j.finishWith(.@"Op.DeleteTag", j.status(.{ .commits = tagged(&.{ "v2", "old" }) }));
    try expectEqual(1, j.app.st().unpushedTags);
    j.asked.clearRetainingCapacity();

    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"tag.deleteOne", .{ .tag = "old" });
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.DeleteTag", j.status(.{ .commits = tagged(&.{"v2"}) }));
    try j.expectSteps(&.{ .@"Git.TagDelete", .@"Git.Status" });
    try expectEqual(1, j.app.st().unpushedTags);
}

test "a tag that waits and is deleted outside GitDesk leaves the tags that wait at the next status" {
    const j = try Journey.start(.{ .tags_to_push = &.{.{ .repository = journey.demo, .tags = &.{ "v1", "v2" } }} });
    defer j.destroy();
    try expectEqual(2, j.app.st().unpushedTags);
    j.send(.@"app.activated", {});
    const read = try j.step(.@"Op.RefreshStatus", .@"Git.Status");
    try expectEqual(2, read.tags.len);
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .goneTags = &.{"v1"} }) });
    try expectEqual(1, j.app.st().unpushedTags);
    // The push names the one left, and the next status asks of it alone.
    j.send(.@"remote.push", {});
    const pushed = (try j.step(.@"Op.Push", .@"Git.Push")).tags;
    try expectEqual(1, pushed.len);
    try expectEqualStrings("v2", pushed[0]);
}

test "a push whose status can't be read after it counts no tag it took" {
    const j = try Journey.start(.{ .tags_to_push = &.{.{ .repository = journey.demo, .tags = &.{"v2"} }} });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = tagged(&.{"v2"}) }) });
    try expectEqual(1, j.app.st().unpushedTags);
    j.send(.@"remote.push", {});
    try j.answer(.@"Op.Push", .{ .@"Git.Push" = .{} });
    try j.answer(.@"Op.Push", .{ .@"State.TagsToPush" = {} });
    try j.fail(.@"Op.Push", .{ .name = .@"Git.Missing", .cause = "git was not found at /usr/bin/git" });
    try expectEqual(0, j.app.st().unpushedTags);
    try expectEqual(0, j.app.tagsWaiting().len);
}

test "a file clicked while a push takes its tags shows its diff, by the changes of the status held" {
    const j = try Journey.start(.{ .tags_to_push = &.{.{ .repository = journey.demo, .tags = &.{"v2"} }} });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = tagged(&.{"v2"}) }) });
    j.send(.@"remote.push", {});
    try j.answer(.@"Op.Push", .{ .@"Git.Push" = .{} });
    // The tags pushed wait no more, and the status held counts none.
    try j.answer(.@"Op.Push", .{ .@"State.TagsToPush" = {} });
    try expectEqual(0, j.app.st().unpushedTags);
    // While the push reads its status, a file clicked loads its diff, which is of a file the status
    // held names changed.
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.answer(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js", .onlyWhitespace = true } });
    try expectEqualStrings("app.js", j.app.selection.file.get().?);
    try expectEqual(.onlyWhitespace, (try j.shown()).top().view_model.ChangesView.diff);
    try j.finishWith(.@"Op.Push", j.status(.{ .commits = tagged(&.{"v2"}) }));
}

test "the tags that wait survive a quit, and are counted when the window opens again" {
    const j = try Journey.begin();
    defer j.destroy();
    const options: journey.Options = .{ .tags_to_push = &.{
        .{ .repository = journey.demo, .tags = &.{"v1"} },
        .{ .repository = "/r/other", .tags = &.{"v9"} },
    } };
    try j.gitFound(options.git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = j.saved(options) });
    const identity: t.Identity = .{ .name = "Ada", .email = "ada@example.com" };
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{ .identity = identity } });
    // The window's status asks of its repository's tags alone.
    const read = try j.step(.@"Op.OpenWindow", .@"Git.Status");
    try expectEqual(1, read.tags.len);
    try expectEqualStrings("v1", read.tags[0]);
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{ .commits = tagged(&.{"v1"}) }) });
    try expectEqual(1, j.app.st().unpushedTags);
    try expectEqualStrings("1\u{2191}", (try j.shown()).top().view_model.ChangesView.chrome.remote.badge.?);
}

test "a remote is added under a name of its own, and with none, origin is proposed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.add.open", {});
    try j.expectView(.AddRemoteDialog);
    try expectEqualStrings("", (try j.form(.AddRemoteDialog)).fields.name.?); // origin is taken
    j.edit(.{ .AddRemoteDialog = .{ .name = "origin" } });
    try expectEqualStrings("A remote named origin already exists", (try j.form(.AddRemoteDialog)).errors.name.?);
    j.edit(.{ .AddRemoteDialog = .{ .name = "up stream", .url = "" } });
    const form = try j.form(.AddRemoteDialog);
    try expectEqualStrings("Will be added as up-stream", form.hints.name.?);
    try expectEqualStrings("Required", form.errors.url.?);
    j.edit(.{ .AddRemoteDialog = .{ .url = "https://example.com/ada/fork.git" } });
    j.send(.@"dialog.submit", {});
    const added = try j.step(.@"Op.AddRemote", .@"Git.SetRemote");
    try expectEqualStrings("up-stream", added.remote);
    try expectEqualStrings("https://example.com/ada/fork.git", added.remoteUrl.?);
    try j.finishWith(.@"Op.AddRemote", j.status(.{}));
    try j.expectView(.ChangesView);

    // A repository with no remote proposes origin, the name a publish gives it.
    const none = j.status(.{
        .remote = false,
        .remoteName = null,
        .published = &.{},
        .remotes = &.{},
        .remoteBranches = &.{},
    });
    j.notify(.{ .status = none });
    j.send(.@"remote.add.open", {});
    try expectEqualStrings("origin", (try j.form(.AddRemoteDialog)).fields.name.?);
}

test "a remote's menu renames it, edits its URL and removes it, asking first" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.contextMenu", .{ .remote = "origin" });
    try j.expectView(.RemoteContextMenu);
    j.send(.@"remote.rename.open", .{ .remote = "origin" });
    const opened = try j.form(.RenameRemoteDialog);
    try expectEqualStrings("origin", opened.fields.name.?);
    try expect(!try j.can(.@"dialog.submit")); // the same name renames nothing
    // It says so once the name is edited, and not before.
    try expectEqual(null, opened.errors.name);
    j.edit(.{ .RenameRemoteDialog = .{ .name = "origi" } });
    j.edit(.{ .RenameRemoteDialog = .{ .name = "origin" } });
    try expectEqualStrings("Enter a new name", (try j.form(.RenameRemoteDialog)).errors.name.?);
    j.edit(.{ .RenameRemoteDialog = .{ .name = "mine" } });
    j.send(.@"dialog.submit", {});
    const renamed = try j.step(.@"Op.RenameRemote", .@"Git.RenameRemote");
    try expectEqualStrings("origin", renamed.remote);
    try expectEqualStrings("mine", renamed.name);
    // A second report of the rename comes late, and changes nothing.
    try j.answerTwice(.@"Op.RenameRemote", .{ .@"Git.RenameRemote" = {} });
    try j.finishWith(.@"Op.RenameRemote", j.status(.{}));

    j.send(.@"remote.contextMenu", .{ .remote = "origin" });
    j.send(.@"remote.editUrl.open", .{ .remote = "origin" });
    try expectEqualStrings("https://example.com/ada/demo.git", (try j.form(.EditRemoteUrlDialog)).fields.url.?);
    j.edit(.{ .EditRemoteUrlDialog = .{ .url = "git@example.com:ada/demo.git" } });
    j.send(.@"dialog.submit", {});
    const edited = try j.step(.@"Op.EditRemoteUrl", .@"Git.SetRemote");
    try expectEqualStrings("origin", edited.remote);
    try expectEqualStrings("git@example.com:ada/demo.git", edited.remoteUrl.?);
    try j.finishWith(.@"Op.EditRemoteUrl", j.status(.{}));

    j.send(.@"remote.contextMenu", .{ .remote = "origin" });
    j.send(.@"remote.remove.open", .{ .remote = "origin" });
    try j.expectView(.ConfirmRemoveRemoteDialog);
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("origin", (try j.step(.@"Op.RemoveRemote", .@"Git.RemoveRemote")).remote);
    const removed = j.status(.{
        .remote = false,
        .remoteName = null,
        .published = &.{},
        .remotes = &.{},
        .remoteBranches = &.{},
    });
    try j.finishWith(.@"Op.RemoveRemote", removed);
    try j.expectView(.ChangesView);
}

test "Repository › Remotes renames a remote, edits its URL and removes it, by its name" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = withFork(j, false) });
    const remotes = (try j.shown()).top().view_model.ChangesView.chrome.remotes;
    try expectEqual(2, remotes.len);
    try expectEqualStrings("fork", remotes[0]);
    try expectEqualStrings("origin", remotes[1]);

    j.send(.@"remote.rename.open", .{ .remote = "fork" });
    try j.expectStack(&.{ .ChangesView, .RenameRemoteDialog });
    try expectEqualStrings("fork", (try j.form(.RenameRemoteDialog)).fields.name.?);
    j.edit(.{ .RenameRemoteDialog = .{ .name = "mine" } });
    j.send(.@"dialog.submit", {});
    const renamed = try j.step(.@"Op.RenameRemote", .@"Git.RenameRemote");
    try expectEqualStrings("fork", renamed.remote);
    try expectEqualStrings("mine", renamed.name);
    try j.finishWith(.@"Op.RenameRemote", withFork(j, false));
    try j.expectView(.ChangesView);

    j.send(.@"remote.editUrl.open", .{ .remote = "fork" });
    try j.expectStack(&.{ .ChangesView, .EditRemoteUrlDialog });
    try expectEqualStrings("https://example.com/ada/fork.git", (try j.form(.EditRemoteUrlDialog)).fields.url.?);
    j.edit(.{ .EditRemoteUrlDialog = .{ .url = "git@example.com:ada/fork.git" } });
    j.send(.@"dialog.submit", {});
    const edited = try j.step(.@"Op.EditRemoteUrl", .@"Git.SetRemote");
    try expectEqualStrings("fork", edited.remote);
    try expectEqualStrings("git@example.com:ada/fork.git", edited.remoteUrl.?);
    try j.finishWith(.@"Op.EditRemoteUrl", withFork(j, false));
    try j.expectView(.ChangesView);

    j.send(.@"remote.remove.open", .{ .remote = "fork" });
    try j.expectStack(&.{ .ChangesView, .ConfirmRemoveRemoteDialog });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("fork", (try j.step(.@"Op.RemoveRemote", .@"Git.RemoveRemote")).remote);
    try j.finishWith(.@"Op.RemoveRemote", j.status(.{}));
    try j.expectView(.ChangesView);
    const left = (try j.shown()).top().view_model.ChangesView.chrome.remotes;
    try expectEqual(1, left.len);
    try expectEqualStrings("origin", left[0]);
}

test "a remote with no branches yet has a row of its own" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remotes = &.{
        .{ .name = "fork", .url = "https://example.com/ada/fork.git" },
        .{ .name = "origin", .url = "https://example.com/ada/demo.git", .trackedBy = &.{ "feature-x", "main" } },
    } }) });
    const rows = (try j.shown()).top().view_model.ChangesView.chrome.sidebar.remoteBranches;
    try expectEqual(.remote, rows[0].kind);
    try expectEqualStrings("fork", rows[0].remote.?);
    try expectEqualStrings("refs/remotes/fork/", rows[0].id);
    try expectEqualStrings("origin", rows[1].remote.?);
    try expectEqual(.remote, rows[1].kind);
}

/// A status with the remote fork beside origin: without branches, or with `main` once fetched.
fn withFork(j: *Journey, fork_fetched: bool) t.Status {
    return j.status(.{
        .remotes = &.{
            .{ .name = "fork", .url = "https://example.com/ada/fork.git" },
            .{ .name = "origin", .url = "https://example.com/ada/demo.git", .trackedBy = &.{"main"} },
        },
        .remoteBranches = if (fork_fetched) &.{
            .{ .remote = "fork", .branch = "main", .head = true },
            .{ .remote = "origin", .branch = "main", .head = true, .trackedBy = "main" },
        } else &.{
            .{ .remote = "origin", .branch = "main", .head = true, .trackedBy = "main" },
        },
    });
}

test "a remote's menu fetches it, which shows its branches, as a fetch talks to the remote" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = withFork(j, false) });
    j.send(.@"remote.contextMenu", .{ .remote = "fork" });
    try expectEqualStrings("Fetch fork", (try j.shown()).top().view_model.RemoteContextMenu.fetch);
    try expect(try j.can(.@"remote.fetchRemote"));
    j.send(.@"remote.fetchRemote", {});
    try j.expectView(.ChangesView);
    // The fetch names the remote, and git may ask, as the person made it.
    const fetch = try j.step(.@"Op.FetchRemote", .@"Git.Fetch");
    try expectEqualStrings("fork", fetch.remotes.named);
    try expect(fetch.mayAsk);
    // The remote is busy while it runs, and the button says which remote it talks to.
    try expectEqual(.busy, j.state().repo.remoteStatus);
    const button = (try j.shown()).top().view_model.ChangesView.chrome.remote;
    try expectEqualStrings("Fetching fork", button.title);
    try expect(!try j.can(.@"remote.fetch"));
    try expect(!try j.can(.@"remote.fetchAll"));
    j.send(.@"remote.contextMenu", .{ .remote = "origin" });
    try expect(!try j.can(.@"remote.fetchRemote")); // the item is hidden while the remote is busy
    j.send(.dismiss, {});
    try j.finishWith(.@"Op.FetchRemote", withFork(j, true));
    // The status read after it lists the remote's branch, and no issues are synced.
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.Status" });
    const rows = (try j.shown()).top().view_model.ChangesView.chrome.sidebar.remoteBranches;
    try expectEqualStrings("refs/remotes/fork/main", rows[1].id);
    try expectEqualStrings("Fetch origin", (try j.shown()).top().view_model.ChangesView.chrome.remote.title);
}

test "Fetch All Remotes fetches every remote, and a failure says which command failed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = withFork(j, false) });
    j.send(.@"remote.fetchAll", {});
    const fetch = try j.step(.@"Op.FetchAllRemotes", .@"Git.Fetch");
    try expectEqual(.all, std.meta.activeTag(fetch.remotes));
    try expectEqualStrings("Fetching all remotes", (try j.shown()).top().view_model.ChangesView.chrome.remote.title);
    try j.finishWith(.@"Op.FetchAllRemotes", withFork(j, true));
    try j.expectView(.ChangesView);

    j.send(.@"remote.fetchAll", {});
    const offline = "fatal: unable to access 'https://example.com/ada/fork.git/': Could not resolve host";
    try j.failWith(.@"Op.FetchAllRemotes", .{ .name = .@"Remote.Failed", .cause = offline }, withFork(j, true));
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    try expectEqualStrings("Couldn't Fetch", (try j.shown()).top().view_model.ErrorDialog.title);
    // git's words name the remote that failed among them.
    const failed = (try j.shown()).@"error".?;
    try expect(std.mem.startsWith(u8, failed.cause, "Fetching from the remote failed. Git said: fatal: "));
}

test "a remote's fetch that fails names the remote it fetched" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = withFork(j, false) });
    j.send(.@"remote.contextMenu", .{ .remote = "fork" });
    j.send(.@"remote.fetchRemote", {});
    const gone = "fatal: repository 'https://example.com/ada/fork.git/' not found";
    try j.failWith(.@"Op.FetchRemote", .{ .name = .@"Remote.Failed", .cause = gone }, withFork(j, false));
    const failed = (try j.shown()).@"error".?;
    try expect(std.mem.startsWith(u8, failed.cause, "Fetching from the remote fork failed. Git said: fatal: "));
}

test "Fetch All Remotes is withheld without a remote" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{
        .remote = false,
        .remoteName = null,
        .published = &.{},
        .remotes = &.{},
        .remoteBranches = &.{},
    }) });
    try expect(!try j.can(.@"remote.fetchAll"));
}
