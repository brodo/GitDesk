//! Journeys: what can't start while an operation waits, or conflicted files are left, is withheld,
//! and says why (docs/decisions.md). git refuses a rebase, a reorder, a squash and a cherry-pick
//! then, or runs it beside what waits and drops it; a merge while a merge or a cherry-pick waits;
//! and each of them and a revert while conflicted files are left
//! (test/exec_test.zig, "while another waits").

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const Over = journey.Over;
const t = journey.t;
const M = journey.M;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The `why` of `action`, which the top view withholds; an error while it is offered or absent.
fn why(j: *Journey, action: M.Action) ![]const u8 {
    return ((try j.withheld(action)) orelse return error.NotWithheld).why;
}

const conflicts: []const t.Conflict = &.{.{ .path = "app.js", .head = .modified, .incoming = .modified }};

/// The status of `feature-x`, not the default branch, while `operation` waits with nothing
/// conflicted, or with the conflicted files a restore of the stash left.
fn waiting(operation: ?t.Operation) Over {
    return .{
        .branch = "feature-x",
        .operation = operation,
        .conflicts = if (operation == .conflictsLeft) conflicts else &.{},
    };
}

test "while an operation waits, Rebase, Reorder, a drag and Cherry-pick say why, and Merge where git refuses it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(waiting(null)) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = &.{} } }, j.status(waiting(null)));
    const offered = [_]M.Action{
        .@"branch.rebase.open",
        .@"branch.merge.open",
        .@"branch.squashMerge.open",
        .@"branch.updateFromDefault",
        .@"commit.reorder",
        .@"commit.cherryPick",
        .@"commit.revert",
        .@"commit.drag",
    };
    for (offered) |action| try expect(try j.can(action));

    const cases = [_]struct { t.Operation, []const u8, bool }{
        .{ .merge, "Continue or abort the merge first", false },
        .{ .cherryPick, "Continue or abort the cherry-pick first", false },
        .{ .revert, "Continue or abort the revert first", true },
        .{ .am, "Continue or abort applying patches first", true },
        .{ .conflictsLeft, "Resolve the conflicted files first", false },
    };
    for (cases) |case| {
        const operation, const words, const merges = case;
        errdefer std.debug.print("while {t} waits\n", .{operation});
        j.notify(.{ .status = j.status(waiting(operation)) });
        try j.expectView(.HistoryView);
        try expectEqualStrings(words, try why(j, .@"branch.rebase.open"));
        try expectEqualStrings(words, try why(j, .@"commit.reorder"));
        try expectEqualStrings(words, try why(j, .@"commit.cherryPick"));
        try expect(!try j.can(.@"commit.drag"));
        // git merges beside a revert and a `git am`, and refuses beside a merge or a cherry-pick.
        try expectEqual(merges, try j.can(.@"branch.merge.open"));
        try expectEqual(merges, try j.can(.@"branch.squashMerge.open"));
        try expectEqual(merges, try j.can(.@"branch.updateFromDefault"));
        if (!merges) {
            try expectEqualStrings(words, try why(j, .@"branch.merge.open"));
            try expectEqualStrings(words, try why(j, .@"branch.squashMerge.open"));
        }
        // A revert is refused while conflicted files are left alone.
        if (operation == .conflictsLeft)
            try expectEqualStrings(words, try why(j, .@"commit.revert"))
        else
            try expect(try j.can(.@"commit.revert"));

        // A commit's menu says the same, and leaves Reorder out.
        j.send(.@"commit.contextMenu", .{ .sha = "a1" });
        try expectEqualStrings(words, try why(j, .@"commit.cherryPick"));
        try expect(!try j.can(.@"commit.reorder") and try j.withheld(.@"commit.reorder") == null);
        if (operation == .conflictsLeft) try expectEqualStrings(words, try why(j, .@"commit.revert"));
        j.send(.dismiss, {});
    }

    // Once it is over, each is offered again.
    j.notify(.{ .status = j.status(waiting(null)) });
    for (offered) |action| try expect(try j.can(action));
    // A drag sent while a cherry-pick waits moves nothing.
    j.notify(.{ .status = j.status(waiting(.cherryPick)) });
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commitList = .{ .sha = "a1" } } });
    try j.expectRejected(.not_available);
    try expectEqual(0, j.unresolved());
}

/// The diff of `app.js`, of one line changed.
const diff: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{.{
    .header = "@@ -1,1 +1,1 @@",
    .oldStart = 1,
    .oldLines = 1,
    .newStart = 1,
    .newLines = 1,
    .lines = &.{
        .{ .kind = .removed, .oldLine = 1, .text = "let b = 1;" },
        .{ .kind = .added, .newLine = 1, .text = "let b = 3;" },
    },
}} };

/// While a cherry-pick waits, the view on top says why Merge and Rebase are not offered.
fn saysWhy(j: *Journey, view: M.View) !void {
    errdefer std.debug.print("in {t}\n", .{view});
    try j.expectView(view);
    const words = "Continue or abort the cherry-pick first";
    try expectEqualStrings(words, try why(j, .@"branch.merge.open"));
    try expectEqualStrings(words, try why(j, .@"branch.rebase.open"));
}

test "while a cherry-pick waits, every view of a repository says why Merge and Rebase are not offered" {
    // Merge and Rebase are global actions, which every view of a repository that accepts them
    // withholds: the menus and the popovers among them.
    const j = try Journey.start(.{});
    defer j.destroy();
    const pick: Over = .{ .operation = .cherryPick, .stash = true };
    j.notify(.{ .status = j.status(pick) });

    // The changes, and the menus and popovers over them.
    try saysWhy(j, .ChangesView);
    j.send(.@"changesFilter.open", {});
    try saysWhy(j, .ChangesFilterPopover);
    j.send(.dismiss, {});
    j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" });
    try saysWhy(j, .ChangedFileContextMenu);
    j.send(.dismiss, {});
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff }, j.status(pick));
    j.send(.@"diff.text.contextMenu", .{});
    try saysWhy(j, .DiffTextContextMenu);
    j.send(.dismiss, {});
    j.send(.@"diffSettings.open", {});
    try saysWhy(j, .DiffSettingsPopover);
    j.send(.dismiss, {});
    j.send(.@"remoteMenu.toggle", {});
    try saysWhy(j, .RemoteActionMenu);
    j.send(.dismiss, {});
    j.send(.@"repositoryList.toggle", {});
    try saysWhy(j, .RepositoryListFoldout);
    j.send(.dismiss, {});
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    try saysWhy(j, .BranchContextMenu);
    j.send(.dismiss, {});
    j.send(.@"remoteBranch.contextMenu", .{ .remote = "origin", .branch = "feature-x" });
    try saysWhy(j, .RemoteBranchContextMenu);
    j.send(.dismiss, {});
    j.send(.@"worktree.contextMenu", .{ .worktree = journey.demo });
    try saysWhy(j, .WorktreeContextMenu);
    j.send(.dismiss, {});

    // The history, a commit's menu, the menu of a file of a commit and the menu of its gutter.
    j.send(.@"area.select", .{ .area = .history });
    try saysWhy(j, .HistoryView);
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    try saysWhy(j, .CommitContextMenu);
    j.send(.dismiss, {});
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    const files: []const t.ChangedFile = &.{.{ .path = "app.js", .kind = .modified }};
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = files } }, j.status(pick));
    j.send(.@"commitFile.contextMenu", .{ .path = "app.js" });
    try saysWhy(j, .CommittedFileContextMenu);
    j.send(.dismiss, {});
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = diff }, j.status(pick));
    j.send(.@"commitDiff.gutter.contextMenu", .{ .sha = "b2", .path = "app.js", .from = 2, .to = 3 });
    try saysWhy(j, .DiffGutterContextMenu);
    j.send(.dismiss, {});

    // The stashed changes.
    j.send(.@"area.select", .{ .area = .stash });
    try saysWhy(j, .StashView);
}

test "the comparison's button says why it merges nothing where git refuses it, by the strategy picked" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.compare", {});
    j.send(.@"compare.branch.select", .{ .branch = "feature-x" });
    const fix: t.CommitInfo = .{
        .sha = "f1",
        .summary = "Fix the build",
        .pushed = true,
        .tags = &.{},
        .author = .{ .name = "Grace Hopper", .email = "grace@example.com", .time = 1794839400, .offset = -300 },
    };
    const behind: t.Compared = .{ .ahead = &.{}, .behind = &.{fix} };
    try j.finishRead(.@"Op.LoadCompare", .{ .@"Git.Compare" = behind }, j.status(.{}));
    try expect(try j.can(.@"compare.merge"));
    // A merge beside a revert that waits is git's to make; a rebase is not.
    j.notify(.{ .status = j.status(.{ .operation = .revert }) });
    try expect(try j.can(.@"compare.merge"));
    j.send(.@"mergeStrategyMenu.open", {});
    j.send(.@"merge.strategy.select", .{ .strategy = .rebase });
    try expectEqualStrings("Continue or abort the revert first", try why(j, .@"compare.merge"));
    // Beside a cherry-pick, neither.
    j.notify(.{ .status = j.status(.{ .operation = .cherryPick }) });
    try expectEqualStrings("Continue or abort the cherry-pick first", try why(j, .@"compare.merge"));
    j.send(.@"mergeStrategyMenu.open", {});
    j.send(.@"merge.strategy.select", .{ .strategy = .merge });
    try expectEqualStrings("Continue or abort the cherry-pick first", try why(j, .@"compare.merge"));
    j.notify(.{ .status = j.status(.{}) });
    try expect(try j.can(.@"compare.merge"));
}
