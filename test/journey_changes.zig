//! Journeys: the changes of a repository. Selecting a file loads its diff,
//! files are included in or left out of the next commit, and the commit
//! form makes the commit.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

fn diffOf(path: ?[]const u8, can_expand: bool) journey.M.Result {
    return .{ .@"Op.LoadDiff" = .{ .diff = .{ .path = path, .canExpand = can_expand } } };
}

test "selecting a file highlights it at once and asks for its diff" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(!try j.can(.@"diff.expand"));
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });

    const request = try j.request(.@"Op.LoadDiff");
    try expectEqual(.working, request.payload.@"Op.LoadDiff".kind);
    try expectEqualStrings("app.js", request.payload.@"Op.LoadDiff".path.?);
    try expectEqualStrings(journey.demo, request.subject.?.repository.?);
    var model = (try j.shown()).view_model.ChangesView;
    try expect(model.files.?[0].selected and !model.files.?[1].selected); // before the diff arrives
    try expectEqual(null, model.diff);
    try expectEqualStrings("Op.LoadDiff", model.activity.?[0].op);
    try expectEqualStrings("app.js", j.state().selection.file.?);

    try j.finish(.@"Op.LoadDiff", diffOf("app.js", true));
    model = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("app.js", model.diff.?.path.?);
    try expect(model.diff.?.canExpand and model.activity == null);
    try expect(try j.can(.@"diff.expand"));

    j.send(.@"diff.expand", .{ .ExpandDiff = .{ .hunk = 2, .direction = .down } });
    const expand = (try j.request(.@"Op.LoadDiff")).payload.@"Op.LoadDiff";
    try expectEqual(.expand, expand.kind);
    try expectEqual(.working, expand.of.?); // the diff that gets more context
    try expectEqual(null, expand.shas);
    try expectEqualStrings("app.js", expand.path.?);
    try expectEqual(2, expand.hunk.?);
    try expectEqual(false, expand.wholeFile.?);
}

test "a diff that comes with a status in which its file is no change is not shown" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    // The change was taken back outside the app; the executor's status says so.
    const only_notes: []const t.Change = &.{.{ .path = "notes.txt", .kind = .new }};
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{
        .diff = .{ .path = "app.js", .canExpand = false },
        .status = j.status(.{ .changes = only_notes }),
    } });
    const model = (try j.shown()).view_model.ChangesView;
    try expectEqual(1, model.files.?.len);
    try expect(!model.files.?[0].selected);
    try expectEqual(null, model.diff);
    try expectEqual(null, j.state().selection.file);
    try expect(!j.state().selection.diffShown);
}

test "the latest file selection wins" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    const first = try j.idOf(.@"Op.LoadDiff");
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "notes.txt" } });
    const second = try j.idOf(.@"Op.LoadDiff");
    try expectEqual(1, (try j.shown()).running.len); // the newer request replaced the older one
    try expectEqual(1, (try j.shown()).view_model.ChangesView.activity.?.len);

    j.resolve(first, .{ .result = diffOf("app.js", true) });
    try expectEqual(null, (try j.shown()).view_model.ChangesView.diff); // the late result is ignored
    j.resolve(second, .{ .result = diffOf("notes.txt", false) });
    const model = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("notes.txt", model.diff.?.path.?);
    try expect(model.files.?[1].selected and !model.files.?[0].selected);
    try expectEqual(null, model.activity);
}

test "a diff that can't be loaded is a notice, not a dialog" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    try j.fail(.@"Op.LoadDiff", .{ .name = .@"Git.Failed", .cause = "unreadable" });
    try j.expectStack(&.{.ChangesView});
    const shown = try j.shown();
    try expectEqual(null, shown.@"error");
    const notice = shown.view_model.ChangesView.notice.?;
    try expectEqualStrings("Op.LoadDiff", notice.op);
    try expectEqualStrings("Git.Failed", notice.@"error");
    try expectEqualStrings("unreadable", notice.cause);

    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    try j.finish(.@"Op.LoadDiff", diffOf("app.js", true));
    try expectEqual(null, (try j.shown()).view_model.ChangesView.notice); // the next load that works clears it
}

test "a selected file that is no longer changed is not selected" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "notes.txt" } });
    try j.finish(.@"Op.LoadDiff", diffOf("notes.txt", true));
    j.notify(.{ .status = j.status(.{ .changes = &.{.{ .path = "app.js", .kind = .modified }} }) });
    const state = j.state();
    try expectEqual(null, state.selection.file);
    try expect(!state.selection.diffShown and !state.selection.diffCanExpand);
}

test "leaving a file out needs no request and shapes the commit" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expectEqualStrings("Commit 2 files to main", (try j.shown()).view_model.ChangesView.commitButton.?);
    j.send(.@"changes.file.toggleInclude", .{ .Path = .{ .path = "notes.txt" } });
    try expectEqual(0, j.unresolved());
    const model = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("Commit 1 file to main", model.commitButton.?);
    try expect(model.files.?[0].included and !model.files.?[1].included);

    try expect(!try j.can(.@"commit.submit")); // no summary yet
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js" } });
    j.send(.@"commit.submit", .{ .CommitSubmit = .{} });
    const request = (try j.request(.@"Op.Commit")).payload.@"Op.Commit";
    try expectEqualStrings("Update app.js", request.summary);
    try expectEqualStrings("", request.description);
    try expectEqual(1, request.paths.len);
    try expectEqualStrings("app.js", request.paths[0]);
    try expect(!request.allowEmpty and request.options.len == 0);

    try j.finishWith(.@"Op.Commit", j.status(.{
        .ahead = 1,
        .changes = &.{.{ .path = "notes.txt", .kind = .new }},
        .commits = &.{.{ .sha = "c3", .summary = "Update app.js", .pushed = false, .tags = &.{} }},
    }));
    const after = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("", after.form.?.values.summary.?); // the form is cleared
    try expectEqualStrings("Update app.js", after.lastCommit.?);
    try expect(after.files.?[0].included); // what was left out is forgotten
    try expect(try j.can(.@"commit.undo"));
    try expectEqual(.ahead, j.state().repo.remoteStatus);
}

test "a file that goes away is no longer left out when it comes back" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.toggleInclude", .{ .Path = .{ .path = "notes.txt" } });
    j.notify(.{ .status = j.status(.{ .changes = &.{.{ .path = "app.js", .kind = .modified }} }) });
    j.notify(.{ .status = j.status(.{}) });
    const files = (try j.shown()).view_model.ChangesView.files.?;
    try expect(files[0].included and files[1].included);
}

test "including all toggles between every file and none" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.includeAll.toggle", .none);
    try expect(!j.state().repo.hasIncludedChanges);
    try expectEqualStrings("Commit to main", (try j.shown()).view_model.ChangesView.commitButton.?);
    try expect(!try j.can(.@"commit.submit"));
    j.send(.@"changes.includeAll.toggle", .none);
    try expect(j.state().repo.hasIncludedChanges);
}

test "commit options allow an empty commit and reach the request" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = &.{} }) });
    j.edit(.{ .CommitMessageForm = .{ .summary = "Empty", .description = "Nothing changed." } });
    try expect(!try j.can(.@"commit.submit"));
    j.send(.@"commitOptions.open", .none);
    j.send(.@"commitOptions.toggle", .{ .CommitOptionToggle = .{ .option = .allowEmpty } });
    try j.expectStack(&.{.ChangesView}); // the menu closes
    j.send(.@"commitOptions.open", .none);
    j.send(.@"commitOptions.toggle", .{ .CommitOptionToggle = .{ .option = .signedOffBy } });
    try expect(try j.can(.@"commit.submit"));

    j.send(.@"commit.submit", .{ .CommitSubmit = .{} });
    const request = (try j.request(.@"Op.Commit")).payload.@"Op.Commit";
    try expect(request.allowEmpty and request.paths.len == 0);
    try expectEqualStrings("Nothing changed.", request.description);
    try expectEqual(1, request.options.len);
    try expectEqual(.signedOffBy, request.options[0]);
}

test "a commit that hides changes behind the filter asks first" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update" } });
    j.send(.@"commit.submit", .{ .CommitSubmit = .{ .hasChangesHiddenByFilter = true } });
    try j.expectStack(&.{ .ChangesView, .ConfirmCommitFilteredChangesDialog });
    try expectEqual(0, j.unresolved());
    j.send(.@"dialog.submit", .none);
    try expectEqual(2, (try j.request(.@"Op.Commit")).payload.@"Op.Commit".paths.len);
    try j.finishWith(.@"Op.Commit", j.status(.{ .changes = &.{}, .ahead = 1 }));
    try j.expectStack(&.{.ChangesView});
}

test "undoing a commit puts its message back into the form" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js" } });
    j.send(.@"commit.submit", .{ .CommitSubmit = .{} });
    try j.finishWith(.@"Op.Commit", j.status(.{ .changes = &.{}, .ahead = 1 }));

    j.send(.@"commit.undo", .none);
    try j.expectStack(&.{ .ChangesView, .ConfirmUndoCommitDialog }); // Settings › Prompts asks first
    j.send(.@"dialog.submit", .none);
    _ = try j.request(.@"Op.UndoCommit");
    try j.finish(.@"Op.UndoCommit", .{ .@"Op.UndoCommit" = .{ .status = j.status(.{}), .message = "Update app.js" } });
    try j.expectStack(&.{.ChangesView});
    const model = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("Update app.js", model.form.?.values.summary.?);
    try expectEqual(null, model.lastCommit);
    try expect(!try j.can(.@"commit.undo"));
}

test "amending starts with the message of the last commit" {
    const head: t.CommitInfo = .{ .sha = "c3", .summary = "Add notes", .pushed = false, .tags = &.{} };
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = &.{head}, .totalCommits = 1 }) });
    j.send(.@"view.history", .none);
    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "c3" } });
    try expect(j.state().selection.commitIsHead);
    j.send(.@"commit.amend", .none);
    try j.expectStack(&.{.ChangesView});
    try expectEqual(0, j.unresolved()); // entering amend mode needs no request
    var model = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("Amend last commit", model.commitButton.?);
    try expectEqualStrings("Add notes", model.form.?.values.summary.?);

    j.edit(.{ .CommitMessageForm = .{ .description = "With the notes." } });
    j.send(.@"commit.submit", .{ .CommitSubmit = .{} });
    const amend = (try j.request(.@"Op.AmendCommit")).payload.@"Op.AmendCommit";
    try expectEqualStrings("Add notes", amend.summary); // what a commit sends
    try expectEqualStrings("With the notes.", amend.description);
    try expectEqual(2, amend.paths.len);
    try j.finishWith(.@"Op.AmendCommit", j.status(.{ .ahead = 1, .changes = &.{}, .commits = &.{head} }));
    model = (try j.shown()).view_model.ChangesView;
    try expect(!j.state().repo.amending and !j.state().repo.canUndoCommit);
    try expectEqualStrings("", model.form.?.values.summary.?);
}

test "amending a pushed commit warns first, and can be left" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"view.history", .none);
    j.send(.@"commit.contextMenu", .{ .Commit = .{ .sha = "b2" } });
    j.send(.@"commit.amend", .none);
    try j.expectStack(&.{ .HistoryView, .AmendRequiresForcePushDialog });
    j.send(.@"dialog.submit", .none);
    try j.expectStack(&.{.ChangesView});
    try expect(j.state().repo.amending);
    j.send(.@"amend.stop", .none);
    try expect(!j.state().repo.amending);
    try expectEqualStrings("", (try j.shown()).view_model.ChangesView.form.?.values.summary.?);
}

test "the path of a context menu reaches the discard" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "notes.txt" } });
    j.send(.@"changes.file.discard", .none);
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardChangesDialog });
    j.send(.@"dialog.submit", .none);
    const request = try j.request(.@"Op.DiscardChanges");
    try expectEqualStrings("notes.txt", request.call.params.@"Op.DiscardChanges".path.?);
    try expectEqual(.file, request.payload.@"Op.DiscardChanges".scope);
    try expectEqualStrings("notes.txt", request.payload.@"Op.DiscardChanges".path.?);
    try expectEqual(null, request.payload.@"Op.DiscardChanges".from);
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{ .changes = &.{.{ .path = "app.js", .kind = .modified }} }));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(1, (try j.shown()).view_model.ChangesView.files.?.len);
}

test "an outcome for a repository that is no longer current is dropped" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    const diff = try j.idOf(.@"Op.LoadDiff");

    j.send(.@"repositoryList.toggle", .none);
    j.send(.@"repository.select", .{ .Repository = .{ .repository = "/r/other" } });
    // The switch itself was made for the repository it leaves, and is applied all the same.
    const switching = try j.request(.@"Op.SwitchRepository");
    try expectEqualStrings("/r/other", switching.payload.@"Op.SwitchRepository".repository);
    try expectEqualStrings(journey.demo, switching.subject.?.repository.?);
    const other: t.RepositoryResult = .{
        .status = j.status(.{ .repository = "/r/other", .branch = "trunk", .changes = &.{} }),
        .repository = "/r/other",
    };
    try j.finish(.@"Op.SwitchRepository", .{ .@"Op.SwitchRepository" = other });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("trunk", (try j.shown()).view_model.ChangesView.branch.?);
    try expectEqual(null, j.state().selection.file); // what was selected belongs to the repository left

    j.resolve(diff, .{ .result = .{ .@"Op.LoadDiff" = .{
        .diff = .{ .path = "app.js", .canExpand = true },
        .status = j.status(.{ .branch = "late" }),
    } } });
    try expectEqual(null, (try j.shown()).view_model.ChangesView.diff);
    try expectEqualStrings("trunk", j.app.st().branch);
    try expectEqual(null, (try j.shown()).view_model.ChangesView.activity);
    try expectEqual(2, j.app.repositoryList().len);
}

test "a payload that holds what its type can't rule out fails the operation" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "" } });
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    const err = (try j.shown()).@"error".?;
    try expectEqual(.@"Input.Invalid", err.name);
    try expectEqualStrings("path must not be empty", err.cause);
    try expectEqual(0, j.unresolved());
    try expectEqual(null, j.state().selection.file);
}

test "a discard says how much it throws away" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    try j.finish(.@"Op.LoadDiff", diffOf("app.js", true));
    j.send(.@"diff.gutter.contextMenu", .{ .LineRange = .{ .path = "app.js", .from = 3, .to = 5 } });
    j.send(.@"diff.line.discard", .none);
    j.send(.@"dialog.submit", .none);
    var discard = (try j.request(.@"Op.DiscardChanges")).payload.@"Op.DiscardChanges";
    try expectEqual(.lines, discard.scope);
    try expectEqualStrings("app.js", discard.path.?);
    try expectEqual(3, discard.from.?);
    try expectEqual(5, discard.to.?);
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));

    // The whole hunk around the lines, through the dialog that asks first.
    j.send(.@"changes.file.select", .{ .Path = .{ .path = "app.js" } });
    try j.finish(.@"Op.LoadDiff", diffOf("app.js", true));
    j.send(.@"diff.gutter.contextMenu", .{ .LineRange = .{ .path = "app.js", .from = 3, .to = 5 } });
    j.send(.@"diff.hunk.discard", .none);
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardChangesDialog });
    j.send(.@"dialog.submit", .none);
    discard = (try j.request(.@"Op.DiscardChanges")).payload.@"Op.DiscardChanges";
    try expectEqual(.hunk, discard.scope);
    try expectEqual(3, discard.from.?);
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));

    j.send(.@"changes.discardAll", .none);
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardAllChangesDialog });
    j.send(.@"dialog.submit", .none);
    discard = (try j.request(.@"Op.DiscardChanges")).payload.@"Op.DiscardChanges";
    try expectEqual(.all, discard.scope);
    try expectEqual(null, discard.path);
}

test "ignoring a file or its extension sends the line for .gitignore" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "docs/notes.txt" } });
    j.send(.@"changes.file.ignore", .none);
    try expectEqualStrings("docs/notes.txt", (try j.request(.@"Op.IgnorePath")).payload.@"Op.IgnorePath".pattern);
    try j.finishWith(.@"Op.IgnorePath", j.status(.{}));
    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "docs/notes.txt" } });
    j.send(.@"changes.file.ignoreExtension", .none);
    try expectEqualStrings("*.txt", (try j.request(.@"Op.IgnorePath")).payload.@"Op.IgnorePath".pattern);
    try j.finishWith(.@"Op.IgnorePath", j.status(.{}));

    j.send(.@"changes.file.contextMenu", .{ .Path = .{ .path = "Makefile" } });
    j.send(.@"changes.file.ignoreExtension", .none);
    try expectEqual(.@"Input.Invalid", (try j.shown()).@"error".?.name); // it has none
    try expectEqual(0, j.unresolved());
}
