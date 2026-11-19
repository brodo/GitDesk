//! Journeys of quitting (docs/adr/0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md):
//! `app.quit` is taken on every view, a dialog and a call that blocks among them; with nothing in
//! flight the session ends at once, and with a call in flight the core waits for it: no action is
//! offered, the event says what it waits for in the words of each call, and the session ends with
//! the call's report, which asks for no further step.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The core waits for the calls of `ops`, in that order, each with `words`, and offers nothing.
fn expectQuitting(j: *Journey, ops: []const M.Operation, words: []const []const u8) !void {
    const shown = try j.shown();
    try expect(shown.quitting);
    try expectEqual(0, shown.actions.len);
    try j.expectRunning(ops);
    for (shown.running, words) |r, doing| {
        try expect(!r.cancellable);
        try expectEqualStrings(doing, r.doing);
    }
}

test "every view takes the quit, a dialog among them, and a quit with nothing in flight ends at once" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    try j.expectView(.CloneRepositoryDialog);
    try expect(try j.can(.@"app.quit"));
    j.send(.@"app.quit", {});
    try expect(j.ev == .finished);
    try expectEqual(0, j.unresolved());
}

test "a quit during a clone waits for it, from its dialog, and the clone is not opened after it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    const id = try j.idOf(.@"Op.CloneRepository");
    try expect(try j.can(.@"app.quit"));
    j.send(.@"app.quit", {});
    try expectQuitting(j, &.{.@"Op.CloneRepository"}, &.{"Cloning\u{2026}"});
    try j.expectStack(&.{ .ChangesView, .CloneRepositoryDialog });
    // Nothing but its report gets through: a second quit, an edit, a cancel.
    j.send(.@"app.quit", {});
    try j.expectRejected(.busy);
    j.edit(.{ .CloneRepositoryDialog = .{ .path = "/elsewhere" } });
    try j.expectRejected(.busy);
    j.cancel(id);
    try j.expectRejected(.busy);
    // The executor kills the clone, which ends cancelled; no status is read after it.
    try j.fail(.@"Op.CloneRepository", .{ .name = .Cancelled, .cause = "Op.CloneRepository was cancelled" });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{.@"Git.Clone"});
    try expectEqualStrings(journey.demo, j.app.current.get().?);
}

test "a quit during a commit waits for git, and reads no status after it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js" } });
    j.send(.@"commit.submit", {});
    try j.answer(.@"Op.Commit", .{ .@"Git.ResetIndex" = {} });
    try j.answer(.@"Op.Commit", .{ .@"Git.Add" = {} });
    _ = try j.step(.@"Op.Commit", .@"Git.Commit");
    // The commit blocks the window, and the quit still gets through.
    try expectEqualStrings("Committing\u{2026}", (try j.busy()).?);
    j.send(.@"app.quit", {});
    try expectQuitting(j, &.{.@"Op.Commit"}, &.{"Committing\u{2026}"});
    try j.answer(.@"Op.Commit", .{ .@"Git.Commit" = {} });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.ResetIndex", .@"Git.Add", .@"Git.Commit" });
}

test "a quit during a pull waits for it and for a read beside it, each with its words" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    _ = try j.step(.@"Op.LoadDiff", .@"Git.Diff");
    j.send(.@"app.quit", {});
    try expectQuitting(j, &.{ .@"Op.Pull", .@"Op.LoadDiff" }, &.{ "Pulling\u{2026}", "Loading the diff\u{2026}" });
    // The read is killed; the pull, in its merge, runs to its end and reports it.
    try j.fail(.@"Op.LoadDiff", .{ .name = .Cancelled, .cause = "killed" });
    try expectQuitting(j, &.{.@"Op.Pull"}, &.{"Pulling\u{2026}"});
    try j.answer(.@"Op.Pull", .{ .@"Git.Pull" = {} });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.Pull", .@"Git.Diff" });
}
