//! Journeys: a failure whose cause lasts
//! (docs/adr/index.md#0165). Each is an error of its
//! own, which the app core words: what is wrong, what ends it, and that the same happens until
//! then, with what git said after it; a command that talks to a remote says which failed, and
//! git's words as its cause. It is shown where `Git.Failed` is, and a fetch GitDesk starts by
//! itself says a remote that fails once.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const locked_words = "fatal: Unable to create '/r/demo/.git/index.lock': File exists.";
const unreachable_words = "fatal: unable to access 'https://example.com/ada/engine.git/': Could not resolve host";

/// The error dialog shows `name` with `cause` over the changes, and closes.
fn expectDialog(j: *Journey, name: M.Error, cause: []const u8) !void {
    const shown = (try j.shown()).@"error".?;
    try expectEqual(name, shown.name);
    try expectEqualStrings(cause, shown.cause);
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{.ChangesView});
}

test "a command another git's lock fails says which repository, what ends it, and that it fails until then" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    try j.failWith(.@"Op.StashAll", .{ .name = .@"Repository.Locked", .cause = locked_words }, j.status(.{}));
    try expectDialog(j, .@"Repository.Locked", "Another git program is changing the repository at /r/demo: its git " ++
        "folder holds the file index.lock. Wait until it is done, then try again; if no git is running, delete " ++
        "index.lock. Until then, this fails each time. " ++ locked_words);
    // The status it left is read as after any failure, and nothing waits.
    try expectEqual(0, j.unresolved());
}

test "a repository whose folder is gone says so, and that everything in it fails until it is back" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    const gone = "git could not be started in /r/demo: it doesn't exist";
    try j.fail(.@"Op.StashAll", .{ .name = .@"Repository.Missing", .cause = gone });
    // The status after it fails the same way, and is read once more (ADR 0137).
    try j.fail(.@"Op.StashAll", .{ .name = .@"Repository.Missing", .cause = gone });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Repository.Missing", .cause = gone });
    try expectDialog(j, .@"Repository.Missing", "The repository at /r/demo is not there any more, or its folder " ++
        "holds no repository. Bring it back, or remove it from GitDesk. Until then, everything in it fails this " ++
        "way. " ++ gone);
}

test "a status that fails after a command keeps the error of a cause that lasts" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = .{ .stashed = true } });
    const gone = "git could not be started in /r/demo: it doesn't exist";
    try j.fail(.@"Op.StashAll", .{ .name = .@"Repository.Missing", .cause = gone });
    try j.fail(.@"Op.StashAll", .{ .name = .@"Repository.Missing", .cause = gone });
    const shown = (try j.shown()).@"error".?;
    try expectEqual(.@"Repository.Missing", shown.name);
    try expect(std.mem.startsWith(u8, shown.cause, "It was done, but the changes couldn't be read after it: " ++
        "The repository at /r/demo is not there any more"));
    try expect(j.app.status_unread);
}

test "a fetch whose remote fails says that fetching from the remote failed, and git's words as its cause" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    const refused = "fatal: unable to access 'https://example.com/r/demo.git/': The requested URL returned error: 403";
    try j.failWith(.@"Op.Fetch", .{ .name = .@"Remote.Failed", .cause = refused }, j.status(.{}));
    try expectDialog(j, .@"Remote.Failed", "Fetching from the remote origin failed. Git said: " ++ refused);
}

test "a push whose remote fails names the branch and the remote" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    try j.failWith(.@"Op.Push", .{ .name = .@"Remote.Failed" }, j.status(.{ .ahead = 1 }));
    try expectDialog(j, .@"Remote.Failed", "Pushing main to the remote origin failed, and git said nothing of why.");
}

test "a deletion the remote declines names the branch, and says git's words" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.delete.open", {});
    j.send(.@"branch.delete.submit", .{ .deleteRemote = true });
    const declined = "! [remote rejected] feature-x (deletion prohibited)";
    try j.failWith(.@"Op.DeleteBranch", .{ .name = .@"Remote.Failed", .cause = declined }, j.status(.{}));
    const shown = (try j.shown()).@"error".?;
    try expectEqual(.@"Remote.Failed", shown.name);
    try expectEqualStrings("Deleting feature-x on its remote failed. Git said: " ++ declined, shown.cause);
    try j.expectStack(&.{ .ChangesView, .DeleteBranchDialog, .ErrorDialog });
}

test "a clone whose remote fails names its URL, and the dialog keeps its input" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    try j.fail(.@"Op.CloneRepository", .{ .name = .@"Remote.Failed", .cause = unreachable_words });
    // The status of the folder it was to make is read, twice, and fails: the clone ends with its own
    // error.
    for (0..2) |_| try j.fail(.@"Op.CloneRepository", .{ .name = .@"Repository.Missing", .cause = "it doesn't exist" });
    const shown = (try j.shown()).@"error".?;
    try expectEqual(.@"Remote.Failed", shown.name);
    try expectEqualStrings("Cloning the remote at https://example.com/ada/engine.git failed. Git said: " ++
        unreachable_words, shown.cause);
    try j.expectStack(&.{ .ChangesView, .CloneRepositoryDialog, .ErrorDialog });
    j.send(.@"dialog.submit", {});
    const form = try j.form(.CloneRepositoryDialog);
    try expectEqualStrings("https://example.com/ada/engine.git", form.fields.source.?);
}

test "a fetch GitDesk starts by itself says a remote that fails once, until a fetch ends otherwise" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const failed: journey.Rt.OpError = .{ .name = .@"Remote.Failed", .cause = "Could not resolve host" };
    try j.startTask(.AutoFetch);
    try j.failWith(.@"Op.Fetch", failed, j.status(.{}));
    const said = j.app.notice.get().?;
    try expectEqual(.@"Remote.Failed", said.err.name);
    try expectEqualStrings(
        "Couldn't fetch: Fetching from the remote origin failed. Git said: Could not resolve host",
        said.text,
    );
    try expectEqual(null, (try j.shown()).@"error");

    // Another notice takes its place; the next automatic fetch that fails the same way says
    // nothing new, and leaves it.
    try failRefresh(j);
    try j.startTask(.AutoFetch);
    try j.failWith(.@"Op.Fetch", failed, j.status(.{}));
    try expectEqual(.@"Op.RefreshStatus", j.app.notice.get().?.op);
    try expectEqual(null, (try j.shown()).@"error");

    // One the user starts says it, in the error dialog.
    j.send(.@"remote.fetch", {});
    try j.failWith(.@"Op.Fetch", failed, j.status(.{}));
    try expectEqual(.@"Remote.Failed", (try j.shown()).@"error".?.name);
    j.send(.@"dialog.submit", {});

    // A fetch that succeeds ends it: the next one that fails says it again.
    try j.startTask(.AutoFetch);
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try j.startTask(.AutoFetch);
    try j.failWith(.@"Op.Fetch", failed, j.status(.{}));
    try expectEqual(.@"Remote.Failed", j.app.notice.get().?.err.name);

    // So does one that fails otherwise.
    try j.startTask(.AutoFetch);
    try j.failWith(.@"Op.Fetch", .{ .name = .@"Git.Failed", .cause = "No space left on device" }, j.status(.{}));
    try expectEqual(.@"Git.Failed", j.app.notice.get().?.err.name);
    try j.startTask(.AutoFetch);
    try j.failWith(.@"Op.Fetch", failed, j.status(.{}));
    try expectEqual(.@"Remote.Failed", j.app.notice.get().?.err.name);
}

/// A refresh fails, and its notice is the one shown.
fn failRefresh(j: *Journey) !void {
    j.send(.@"app.activated", {});
    try j.fail(.@"Op.RefreshStatus", .{ .name = .@"Git.Failed", .cause = "unreadable" });
    try expectEqual(.@"Op.RefreshStatus", j.app.notice.get().?.op);
}

test "a failure whose remote the model doesn't name says the remote" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .remoteName = null }) });
    j.send(.@"remote.fetch", {});
    try j.failWith(.@"Op.Fetch", .{ .name = .@"Remote.Failed" }, j.status(.{ .remoteName = null }));
    try expect(std.mem.startsWith(u8, (try j.shown()).@"error".?.cause, "Fetching from the remote failed"));
}

test "a fetch of a branch that is no longer the current one names no remote the model can't tell" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    try expectEqualStrings("main", (try j.step(.@"Op.Fetch", .@"Git.Fetch")).branch.?);
    // While it fetches, a terminal switches to a branch of another remote: the remote of main is
    // not one the model knows any more.
    const switched = j.status(.{ .branch = "feature-x", .remoteName = "upstream" });
    j.notify(.{ .status = switched });
    try j.failWith(.@"Op.Fetch", .{ .name = .@"Remote.Failed" }, switched);
    try expect(std.mem.startsWith(u8, (try j.shown()).@"error".?.cause, "Fetching from the remote failed"));
}

test "a Git LFS that is missing says so in GitDesk's words, and where GitDesk looks for it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    const said = "git-lfs filter-process: git-lfs: command not found";
    for (0..3) |_| try j.fail(.@"Op.StashAll", .{ .name = .@"Lfs.Missing", .cause = said });
    const shown = (try j.shown()).@"error".?;
    try expectEqual(.@"Lfs.Missing", shown.name);
    try expect(std.mem.startsWith(u8, shown.cause, "Git LFS can't be started: the repository at "));
    try expect(std.mem.find(u8, shown.cause, "no git-lfs on the search path it runs git with (PATH)") != null);
    try expect(std.mem.endsWith(u8, shown.cause, "Until Git LFS is there, everything that needs it fails this way. " ++
        said));
}

test "git that goes missing in a session says so where a command fails" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.stashAll", {});
    const missing = "git was not found at /usr/bin/git";
    // The command, then the status after it, twice (ADR 0137).
    for (0..3) |_| try j.fail(.@"Op.StashAll", .{ .name = .@"Git.Missing", .cause = missing });
    try expectDialog(j, .@"Git.Missing", "Git can't be started: GitDesk finds no git it can run. Install git, " ++
        "then try again. Until git is there, everything that needs it fails this way. " ++ missing);
}
