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
    j.send(.@"changes.file.select", .{ .path = "app.js" });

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
}

/// A diff of `app.js` with two hunks: the lines 7 to 13 and 50 to 57 of the new file.
const two_hunks: t.LoadedDiff = .{
    .path = "app.js",
    .canExpand = true,
    .hunks = &.{
        .{
            .header = "@@ -7,7 +7,7 @@ function main() {",
            .oldStart = 7,
            .oldLines = 7,
            .newStart = 7,
            .newLines = 7,
            .lines = &.{
                .{ .kind = .context, .oldLine = 7, .newLine = 7, .text = "  const a = 1;" },
                .{ .kind = .context, .oldLine = 8, .newLine = 8, .text = "  const b = 2;" },
                .{ .kind = .context, .oldLine = 9, .newLine = 9, .text = "" },
                .{ .kind = .removed, .oldLine = 10, .text = "  return a;" },
                .{ .kind = .added, .newLine = 10, .text = "  return a + b;" },
                .{ .kind = .context, .oldLine = 11, .newLine = 11, .text = "}" },
                .{ .kind = .context, .oldLine = 12, .newLine = 12, .text = "" },
                .{ .kind = .context, .oldLine = 13, .newLine = 13, .text = "main();" },
            },
        },
        .{
            .header = "@@ -50,7 +50,8 @@",
            .oldStart = 50,
            .oldLines = 7,
            .newStart = 50,
            .newLines = 8,
            .lines = &.{
                .{ .kind = .context, .oldLine = 50, .newLine = 50, .text = "// end" },
                .{ .kind = .added, .newLine = 51, .text = "// really", .noNewline = true },
            },
        },
    },
};

test "the lines of a diff are kept, and the view lists them as rows" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = two_hunks } });
    const diff = (try j.shown()).view_model.ChangesView.diff.?;
    try expectEqual(.text, diff.content);
    try expectEqual(12, diff.lines.total); // two headers and ten lines
    try expectEqual(12, diff.lines.items.len);
    const rows = diff.lines.items;
    try expectEqual(.hunk, rows[0].kind);
    try expectEqualStrings("@@ -7,7 +7,7 @@ function main() {", rows[0].text);
    try expectEqual(.{ .removed, 10, null }, .{ rows[4].kind, rows[4].oldLine, rows[4].newLine });
    try expectEqual(.{ .added, null, 10 }, .{ rows[5].kind, rows[5].oldLine, rows[5].newLine });
    try expectEqualStrings("  return a + b;", rows[5].text);
    try expectEqual(.{ .hunk, 1 }, .{ rows[9].kind, rows[9].hunk });
    try expect(rows[11].noNewline);

    // Any window of them, through `slice`.
    const a = j.arena.allocator();
    const window = j.rt.slice(a, .diffLines, 8, 3, null).?;
    try expectEqual(3, window.len);
    try expectEqualStrings("main();", window[0].diffLines.text);
    try expectEqual(.hunk, window[1].diffLines.kind);
    try expectEqual(0, j.rt.slice(a, .diffLines, 12, 5, null).?.len);

    // Another file is selected: its lines are gone until its diff arrives.
    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
    try expectEqual(null, (try j.shown()).view_model.ChangesView.diff);
    try expectEqual(null, j.rt.slice(a, .diffLines, 0, 5, null));
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{
        .diff = .{ .path = "notes.txt", .canExpand = false, .content = .binary },
    } });
    const binary = (try j.shown()).view_model.ChangesView.diff.?;
    try expectEqual(.binary, binary.content);
    try expectEqual(0, binary.lines.total);
}

test "the view model says what the diff area shows" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const area = struct {
        fn of(at: *const Journey) !t.DiffArea {
            return (try at.shown()).view_model.ChangesView.diffArea;
        }
    }.of;
    try expectEqual(.nothingSelected, try area(j));
    // What a shell shows in place of the rows is the text of the case.
    try expectEqualStrings("Select a file to see its changes", (try area(j)).text());
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try expectEqual(.nothingSelected, try area(j)); // until the diff arrives
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = two_hunks } });
    try expectEqual(.lines, try area(j));
    try expectEqualStrings("", (try area(j)).text()); // the rows say it

    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
    try j.finish(.@"Op.LoadDiff", diffOf("notes.txt", false));
    try expectEqual(.noLinesChanged, try area(j));
    try expectEqualStrings("No lines changed", (try area(j)).text());

    const kinds = [_]struct { t.DiffContent, t.DiffArea, []const u8 }{
        .{ .binary, .binary, "This is a binary file" },
        .{ .tooLong, .tooLong, "This diff is too long to show" },
    };
    for (kinds) |kind| {
        j.send(.@"changes.file.select", .{ .path = "notes.txt" });
        try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{
            .diff = .{ .path = "notes.txt", .canExpand = false, .content = kind[0] },
        } });
        try expectEqual(kind[1], try area(j));
        try expectEqualStrings(kind[2], (try area(j)).text());
    }

    // The file is no change any more, and neither is any other.
    j.notify(.{ .status = j.status(.{ .changes = &.{} }) });
    try expectEqual(.noChanges, try area(j));
    try expectEqualStrings("No local changes", (try area(j)).text());
}

test "a long diff shows its first rows, and the list has the rest" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const a = j.arena.allocator();
    const lines = try a.alloc(t.DiffLine, 500);
    for (lines, 1..) |*line, n| line.* = .{ .kind = .added, .newLine = @intCast(n), .text = "line" };
    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = .{
        .path = "notes.txt",
        .canExpand = false,
        .hunks = &.{.{
            .header = "@@ -0,0 +1,500 @@",
            .oldStart = 0,
            .oldLines = 0,
            .newStart = 1,
            .newLines = 500,
            .lines = lines,
        }},
    } } });
    const diff = (try j.shown()).view_model.ChangesView.diff.?;
    try expectEqual(501, diff.lines.total);
    try expectEqual(200, diff.lines.items.len);
    const rest = j.rt.slice(a, .diffLines, 200, 1000, null).?;
    try expectEqual(301, rest.len);
    try expectEqual(200, rest[0].diffLines.newLine.?);
    try expectEqual(500, rest[300].diffLines.newLine.?);
}

test "expanding a diff asks for the lines its hunk grows by in the direction named" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = two_hunks } });

    j.send(.@"diff.expand", .{ .hunk = 1, .direction = .down });
    var expand = (try j.request(.@"Op.LoadDiff")).payload.@"Op.LoadDiff";
    try expectEqual(.expand, expand.kind);
    try expectEqual(.working, expand.of.?); // the diff that gets more context
    try expectEqual(null, expand.shas);
    try expectEqualStrings("app.js", expand.path.?);
    try expectEqual(false, expand.wholeFile.?);
    // The first hunk as it is shown, the second with twenty lines more below it.
    try std.testing.expectEqualSlices(
        t.LineSpan,
        &.{ .{ .from = 7, .to = 13 }, .{ .from = 50, .to = 77 } },
        expand.shown.?,
    );

    // The executor answers with the hunks as they are now; the next expansion starts from them.
    var grown = two_hunks;
    var hunks = two_hunks.hunks[0..2].*;
    hunks[1].newLines = 28;
    grown.hunks = &hunks;
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = grown } });
    j.send(.@"diff.expand", .{ .hunk = 0, .direction = .up });
    expand = (try j.request(.@"Op.LoadDiff")).payload.@"Op.LoadDiff";
    try std.testing.expectEqualSlices(
        t.LineSpan,
        &.{ .{ .from = 1, .to = 13 }, .{ .from = 50, .to = 77 } },
        expand.shown.?,
    );
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = grown } });

    // Without a direction it grows both ways; a hunk the diff doesn't have is refused.
    j.send(.@"diff.expand", .{ .hunk = 1 });
    expand = (try j.request(.@"Op.LoadDiff")).payload.@"Op.LoadDiff";
    try expectEqual(.{ 30, 97 }, .{ expand.shown.?[1].from, expand.shown.?[1].to });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = grown } });
    j.send(.@"diff.expand", .{ .hunk = 2 });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{ .ChangesView, .ErrorDialog });
    try expectEqualStrings("the diff has no such hunk", (try j.shown()).@"error".?.cause);
}

test "the app became active: the status is read again, and the diff that is shown with it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(try j.can(.@"app.activated"));
    // Nothing is selected: the status alone.
    j.send(.@"app.activated", {});
    var request = try j.request(.@"Op.RefreshStatus");
    try expectEqual(null, request.payload.@"Op.RefreshStatus".diff);
    try expectEqualStrings(journey.demo, request.subject.?.repository.?);
    const more: []const t.Change = &.{
        .{ .path = "app.js", .kind = .modified },
        .{ .path = "notes.txt", .kind = .new },
        .{ .path = "todo.md", .kind = .new },
    };
    try j.finish(.@"Op.RefreshStatus", .{ .@"Op.RefreshStatus" = .{ .status = j.status(.{ .changes = more }) } });
    try j.expectView(.ChangesView);
    try expectEqual(3, (try j.shown()).view_model.ChangesView.files.?.len);

    // A diff is shown and was expanded: it is asked for again as it is shown.
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = two_hunks } });
    j.send(.@"app.activated", {});
    request = try j.request(.@"Op.RefreshStatus");
    try expectEqual(.working, request.payload.@"Op.RefreshStatus".diff.?.kind);
    try expectEqualStrings("app.js", request.payload.@"Op.RefreshStatus".diff.?.path.?);
    try j.finish(.@"Op.RefreshStatus", .{ .@"Op.RefreshStatus" = .{ .status = j.status(.{ .changes = more }) } });
    j.send(.@"diff.expand", .{ .hunk = 0, .direction = .up });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = two_hunks } });
    j.send(.@"app.activated", {});
    const again = (try j.request(.@"Op.RefreshStatus")).payload.@"Op.RefreshStatus".diff.?;
    try expectEqual(.expand, again.kind);
    try expectEqual(2, again.shown.?.len);

    // The file was edited outside: the fresh diff replaces the one shown.
    var edited = two_hunks;
    edited.hunks = two_hunks.hunks[0..1];
    edited.canExpand = false;
    try j.finish(.@"Op.RefreshStatus", .{ .@"Op.RefreshStatus" = .{
        .status = j.status(.{ .changes = more }),
        .diff = edited,
    } });
    var diff = (try j.shown()).view_model.ChangesView.diff.?;
    try expectEqual(9, diff.lines.total);
    try expect(!diff.canExpand);

    // A fresh diff of a file that is not the selected one any more is dropped.
    j.send(.@"app.activated", {});
    const id = try j.idOf(.@"Op.RefreshStatus");
    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
    try j.finish(.@"Op.LoadDiff", diffOf("notes.txt", false));
    j.resolve(id, .{ .result = .{ .@"Op.RefreshStatus" = .{
        .status = j.status(.{ .changes = more }),
        .diff = two_hunks,
    } } });
    diff = (try j.shown()).view_model.ChangesView.diff.?;
    try expectEqualStrings("notes.txt", diff.path.?);
    try expectEqual(0, diff.lines.total);

    // The selected file is no change any more: nothing is selected, and no diff is shown.
    j.send(.@"app.activated", {});
    try j.finish(.@"Op.RefreshStatus", .{ .@"Op.RefreshStatus" = .{
        .status = j.status(.{ .changes = more[0..1] }),
    } });
    try expectEqual(null, (try j.shown()).view_model.ChangesView.diff);
    try expectEqual(null, j.state().selection.file);
}

test "a refresh asked for before an expansion of the same diff leaves it alone when it finishes after it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = two_hunks } });
    var first = two_hunks;
    first.hunks = two_hunks.hunks[0..1];
    j.send(.@"diff.expand", .{ .hunk = 0, .direction = .up });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = first } });
    try expectEqual(9, (try j.shown()).view_model.ChangesView.diff.?.lines.total);

    // The refresh asks for the expanded diff as it is shown now; then it is expanded further.
    j.send(.@"app.activated", {});
    const refresh = try j.idOf(.@"Op.RefreshStatus");
    try expectEqual(.expand, (try j.request(.@"Op.RefreshStatus")).payload.@"Op.RefreshStatus".diff.?.kind);
    j.send(.@"diff.expand", .{ .hunk = 0, .direction = .down });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = two_hunks } });
    const further = (try j.shown()).view_model.ChangesView.diff.?.lines.total;
    try expect(further > 9);

    // The refresh is older than the expansion: its diff is dropped, its status taken.
    j.resolve(refresh, .{ .result = .{ .@"Op.RefreshStatus" = .{
        .status = j.status(.{ .branch = "fresh" }),
        .diff = first,
    } } });
    try expectEqualStrings("fresh", j.app.st().branch);
    try expectEqual(further, (try j.shown()).view_model.ChangesView.diff.?.lines.total);

    // A refresh asked for after the expansion replaces it.
    j.send(.@"app.activated", {});
    try j.finish(.@"Op.RefreshStatus", .{ .@"Op.RefreshStatus" = .{ .status = j.status(.{}), .diff = first } });
    try expectEqual(9, (try j.shown()).view_model.ChangesView.diff.?.lines.total);
}

test "a refresh that finishes after an expansion it didn't ask for as expanded leaves the diff alone" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = two_hunks } });

    // The expansion is in flight when the refresh is asked for, so the refresh is newer
    // but asks for the diff as it was shown before.
    j.send(.@"diff.expand", .{ .hunk = 0, .direction = .up });
    j.send(.@"app.activated", {});
    const refresh = try j.idOf(.@"Op.RefreshStatus");
    var grown = two_hunks;
    grown.hunks = two_hunks.hunks[0..1];
    try j.finish(.@"Op.LoadDiff", .{ .@"Op.LoadDiff" = .{ .diff = grown } });
    j.resolve(refresh, .{ .result = .{ .@"Op.RefreshStatus" = .{ .status = j.status(.{}), .diff = two_hunks } } });
    try expectEqual(9, (try j.shown()).view_model.ChangesView.diff.?.lines.total);
}

test "a refresh that fails is a notice, and a dialog doesn't offer it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"app.activated", {});
    try j.fail(.@"Op.RefreshStatus", .{ .name = .@"Git.Failed", .cause = "not a git repository" });
    try j.expectView(.ChangesView);
    try expectEqualStrings("Op.RefreshStatus", (try j.shown()).view_model.ChangesView.notice.?.op);
    j.send(.@"repository.addLocal.open", {});
    try expect(!try j.can(.@"app.activated"));
}

test "a diff that comes with a status in which its file is no change is not shown" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "app.js" });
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
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    const first = try j.idOf(.@"Op.LoadDiff");
    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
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
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.fail(.@"Op.LoadDiff", .{ .name = .@"Git.Failed", .cause = "unreadable" });
    try j.expectStack(&.{.ChangesView});
    const shown = try j.shown();
    try expectEqual(null, shown.@"error");
    const notice = shown.view_model.ChangesView.notice.?;
    try expectEqualStrings("Op.LoadDiff", notice.op);
    try expectEqualStrings("Git.Failed", notice.@"error");
    try expectEqualStrings("unreadable", notice.cause);
    try expectEqualStrings("Couldn't load the diff: unreadable", notice.text); // what a shell shows

    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finish(.@"Op.LoadDiff", diffOf("app.js", true));
    try expectEqual(null, (try j.shown()).view_model.ChangesView.notice); // the next load that works clears it
}

test "a selected file that is no longer changed is not selected" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.select", .{ .path = "notes.txt" });
    try j.finish(.@"Op.LoadDiff", diffOf("notes.txt", true));
    j.notify(.{ .status = j.status(.{ .changes = &.{.{ .path = "app.js", .kind = .modified }} }) });
    const state = j.state();
    try expectEqual(null, state.selection.file);
    try expect(!state.selection.diffShown and !state.selection.diffCanExpand);
}

test "leaving a file out needs no request and shapes the commit" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expectEqualStrings("Commit 2 files to main", (try j.shown()).view_model.ChangesView.commitButton);
    j.send(.@"changes.file.toggleInclude", .{ .path = "notes.txt" });
    try expectEqual(0, j.unresolved());
    const model = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("Commit 1 file to main", model.commitButton);
    try expect(model.files.?[0].included and !model.files.?[1].included);

    try expect(!try j.can(.@"commit.submit")); // no summary yet
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js" } });
    j.send(.@"commit.submit", .{});
    const request = (try j.request(.@"Op.Commit")).payload.@"Op.Commit";
    try expectEqualStrings("Update app.js", request.summary);
    try expectEqualStrings("", request.description);
    try expectEqual(1, request.paths.len);
    try expectEqualStrings("app.js", request.paths[0]);
    try expect(!request.allowEmpty and request.options.len == 0);
    try expectEqualStrings("Committing\u{2026}", (try j.busy()).?); // the words of the busy overlay

    try j.finishWith(.@"Op.Commit", j.status(.{
        .ahead = 1,
        .changes = &.{.{ .path = "notes.txt", .kind = .new }},
        .commits = &.{.{ .sha = "c3", .summary = "Update app.js", .pushed = false, .tags = &.{} }},
    }));
    const after = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("", (try j.form(.CommitMessageForm)).fields.summary.?); // the form is cleared
    try expectEqualStrings("Committed: Update app.js", after.lastCommit.?); // the words of the label
    try expect(after.files.?[0].included); // what was left out is forgotten
    try expect(try j.can(.@"commit.undo"));
    try expectEqual(.ahead, j.state().repo.remoteStatus);
}

test "a file that goes away is no longer left out when it comes back" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.toggleInclude", .{ .path = "notes.txt" });
    j.notify(.{ .status = j.status(.{ .changes = &.{.{ .path = "app.js", .kind = .modified }} }) });
    j.notify(.{ .status = j.status(.{}) });
    const files = (try j.shown()).view_model.ChangesView.files.?;
    try expect(files[0].included and files[1].included);
}

test "including all toggles between every file and none" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.includeAll.toggle", {});
    try expect(!j.state().repo.hasIncludedChanges);
    try expectEqualStrings("Commit to main", (try j.shown()).view_model.ChangesView.commitButton);
    try expect(!try j.can(.@"commit.submit"));
    j.send(.@"changes.includeAll.toggle", {});
    try expect(j.state().repo.hasIncludedChanges);
}

test "commit options allow an empty commit and reach the request" {
    const j = try Journey.start(.{ .status = null });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = &.{} }) });
    j.edit(.{ .CommitMessageForm = .{ .summary = "Empty", .description = "Nothing changed." } });
    try expect(!try j.can(.@"commit.submit"));
    j.send(.@"commitOptions.open", {});
    j.send(.@"commitOptions.toggle", .{ .option = .allowEmpty });
    try j.expectStack(&.{.ChangesView}); // the menu closes
    j.send(.@"commitOptions.open", {});
    j.send(.@"commitOptions.toggle", .{ .option = .signedOffBy });
    try expect(try j.can(.@"commit.submit"));

    j.send(.@"commit.submit", .{});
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
    j.send(.@"commit.submit", .{ .hasChangesHiddenByFilter = true });
    try j.expectStack(&.{ .ChangesView, .ConfirmCommitFilteredChangesDialog });
    try expectEqual(0, j.unresolved());
    j.send(.@"dialog.submit", {});
    try expectEqual(2, (try j.request(.@"Op.Commit")).payload.@"Op.Commit".paths.len);
    try j.finishWith(.@"Op.Commit", j.status(.{ .changes = &.{}, .ahead = 1 }));
    try j.expectStack(&.{.ChangesView});
}

test "undoing a commit puts its message back into the form" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update app.js" } });
    j.send(.@"commit.submit", .{});
    try j.finishWith(.@"Op.Commit", j.status(.{ .changes = &.{}, .ahead = 1 }));

    j.send(.@"commit.undo", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmUndoCommitDialog }); // Settings › Prompts asks first
    j.send(.@"dialog.submit", {});
    _ = try j.request(.@"Op.UndoCommit");
    try j.finish(.@"Op.UndoCommit", .{ .@"Op.UndoCommit" = .{ .status = j.status(.{}), .message = "Update app.js" } });
    try j.expectStack(&.{.ChangesView});
    const model = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("Update app.js", (try j.form(.CommitMessageForm)).fields.summary.?);
    // The core set the summary: the form had no edit since the one the shell sent.
    try expectEqual(1, (try j.shown()).form.?.edits);
    try expectEqual(null, model.lastCommit);
    try expect(!try j.can(.@"commit.undo"));
}

test "amending starts with the message of the last commit" {
    const head: t.CommitInfo = .{ .sha = "c3", .summary = "Add notes", .pushed = false, .tags = &.{} };
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .commits = &.{head}, .totalCommits = 1 }) });
    j.send(.@"view.history", {});
    j.send(.@"commit.contextMenu", .{ .sha = "c3" });
    try expect(j.state().selection.commitIsHead);
    j.send(.@"commit.amend", {});
    try j.expectStack(&.{.ChangesView});
    try expectEqual(0, j.unresolved()); // entering amend mode needs no request
    var model = (try j.shown()).view_model.ChangesView;
    try expectEqualStrings("Amend last commit", model.commitButton);
    try expectEqualStrings("Add notes", (try j.form(.CommitMessageForm)).fields.summary.?);

    j.edit(.{ .CommitMessageForm = .{ .description = "With the notes." } });
    j.send(.@"commit.submit", .{});
    const amend = (try j.request(.@"Op.AmendCommit")).payload.@"Op.AmendCommit";
    try expectEqualStrings("Add notes", amend.summary); // what a commit sends
    try expectEqualStrings("With the notes.", amend.description);
    try expectEqual(2, amend.paths.len);
    try j.finishWith(.@"Op.AmendCommit", j.status(.{ .ahead = 1, .changes = &.{}, .commits = &.{head} }));
    model = (try j.shown()).view_model.ChangesView;
    try expect(!j.state().repo.amending and !j.state().repo.canUndoCommit);
    try expectEqualStrings("", (try j.form(.CommitMessageForm)).fields.summary.?);
}

test "amending a pushed commit warns first, and can be left" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"view.history", {});
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.amend", {});
    try j.expectStack(&.{ .HistoryView, .AmendRequiresForcePushDialog });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{.ChangesView});
    try expect(j.state().repo.amending);
    j.send(.@"amend.stop", {});
    try expect(!j.state().repo.amending);
    try expectEqualStrings("", (try j.form(.CommitMessageForm)).fields.summary.?);
}

test "the path of a context menu reaches the discard" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    j.send(.@"changes.file.discard", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardChangesDialog });
    j.send(.@"dialog.submit", {});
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
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    const diff = try j.idOf(.@"Op.LoadDiff");

    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.select", .{ .repository = "/r/other" });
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
    j.send(.@"changes.file.select", .{ .path = "" });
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
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finish(.@"Op.LoadDiff", diffOf("app.js", true));
    j.send(.@"diff.gutter.contextMenu", .{ .path = "app.js", .from = 3, .to = 5 });
    j.send(.@"diff.line.discard", {});
    j.send(.@"dialog.submit", {});
    var discard = (try j.request(.@"Op.DiscardChanges")).payload.@"Op.DiscardChanges";
    try expectEqual(.lines, discard.scope);
    try expectEqualStrings("app.js", discard.path.?);
    try expectEqual(3, discard.from.?);
    try expectEqual(5, discard.to.?);
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));

    // The whole hunk around the lines, through the dialog that asks first.
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finish(.@"Op.LoadDiff", diffOf("app.js", true));
    j.send(.@"diff.gutter.contextMenu", .{ .path = "app.js", .from = 3, .to = 5 });
    j.send(.@"diff.hunk.discard", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardChangesDialog });
    j.send(.@"dialog.submit", {});
    discard = (try j.request(.@"Op.DiscardChanges")).payload.@"Op.DiscardChanges";
    try expectEqual(.hunk, discard.scope);
    try expectEqual(3, discard.from.?);
    try j.finishWith(.@"Op.DiscardChanges", j.status(.{}));

    j.send(.@"changes.discardAll", {});
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardAllChangesDialog });
    j.send(.@"dialog.submit", {});
    discard = (try j.request(.@"Op.DiscardChanges")).payload.@"Op.DiscardChanges";
    try expectEqual(.all, discard.scope);
    try expectEqual(null, discard.path);
}

test "ignoring a file or its extension sends the line for .gitignore" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"changes.file.contextMenu", .{ .path = "docs/notes.txt" });
    j.send(.@"changes.file.ignore", {});
    try expectEqualStrings("docs/notes.txt", (try j.request(.@"Op.IgnorePath")).payload.@"Op.IgnorePath".pattern);
    try j.finishWith(.@"Op.IgnorePath", j.status(.{}));
    j.send(.@"changes.file.contextMenu", .{ .path = "docs/notes.txt" });
    j.send(.@"changes.file.ignoreExtension", {});
    try expectEqualStrings("*.txt", (try j.request(.@"Op.IgnorePath")).payload.@"Op.IgnorePath".pattern);
    try j.finishWith(.@"Op.IgnorePath", j.status(.{}));

    j.send(.@"changes.file.contextMenu", .{ .path = "Makefile" });
    j.send(.@"changes.file.ignoreExtension", {});
    try expectEqual(.@"Input.Invalid", (try j.shown()).@"error".?.name); // it has none
    try expectEqual(0, j.unresolved());
}
