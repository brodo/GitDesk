//! Journeys: the menu bar's items of a stack, of git-flow, of the files checked, of the file
//! selected and of the repository open act from every view of a repository that accepts the global
//! actions, the menus and the popovers among them, and say there why they are not offered
//! (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const Over = journey.Over;
const t = journey.t;
const M = journey.M;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// `feature/ui` stacked on `feature/api`, stacked on `main`, beside git-flow's `develop`.
const branches: []const []const u8 = &.{ "main", "develop", "feature/api", "feature/ui" };
const flow: t.GitFlow = .{ .production = "main", .development = "develop", .prefixes = .{} };

/// The tips of the stack, whose middle moved on: `feature/ui` was made on `feature/api` at `a1`,
/// which is at `a2` now.
const behind_tips: []const t.BranchTip = &.{
    .{ .branch = "main", .committed = 0 },
    .{ .branch = "feature/api", .committed = 0, .parent = "main", .base = "m1" },
    .{ .branch = "feature/ui", .committed = 0, .parent = "feature/api", .base = "a1", .behindParent = 1 },
};
/// Each branch of the stack on its parent's tip.
const restacked_tips: []const t.BranchTip = &.{
    .{ .branch = "main", .committed = 0 },
    .{ .branch = "feature/api", .committed = 0, .parent = "main", .base = "m1" },
    .{ .branch = "feature/ui", .committed = 0, .parent = "feature/api", .base = "a2" },
};
const counts: []const t.BranchCount = &.{
    .{ .branch = "main", .tip = "m1" },
    .{ .branch = "feature/api", .tip = "a2" },
    .{ .branch = "feature/ui", .tip = "u1" },
};
const submodules = [_]t.SubmoduleInfo{
    .{ .path = "libs/core", .sha = "1eaabe34fc6f486367a176207420378f587d3b48", .state = .current },
};

/// The repository the views open over: the feature `feature/ui` checked out, behind its parent,
/// published nowhere, with the changes of `app.js` and `notes.txt`, a stash and a submodule.
const behind: Over = .{
    .branch = "feature/ui",
    .branches = branches,
    .published = &.{"main"},
    .branchTips = behind_tips,
    .branchCounts = counts,
    .gitFlow = flow,
    .stash = true,
    .stashFiles = journey.app_js_modified,
    .submodules = &submodules,
};

/// The files of HEAD the area Files lists.
const tree: t.FileTree = .{ .rev = "HEAD", .commit = "b2", .entries = &.{
    .{ .path = "README.md" },
    .{ .path = "app.js" },
} };

/// Where HEAD was: the commit of `main` it is on.
const reflog: t.Reflog = .{ .entries = &.{.{
    .commit = .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{} },
    .subject = "checkout: moving from main to feature/ui",
    .time = 1794839400,
}} };

/// The one hunk of `app.js`, whose rows, from 1, are the header and these lines.
const diff: t.LoadedDiff = .{ .path = "app.js", .hunks = &.{.{
    .header = "@@ -1,3 +1,3 @@",
    .oldStart = 1,
    .oldLines = 3,
    .newStart = 1,
    .newLines = 3,
    .lines = &.{
        .{ .kind = .context, .oldLine = 1, .newLine = 1, .text = "a" },
        .{ .kind = .removed, .oldLine = 2, .text = "let b = 1;" },
        .{ .kind = .added, .newLine = 2, .text = "let b = 3;" },
        .{ .kind = .context, .oldLine = 3, .newLine = 3, .text = "d" },
    },
}} };

/// Each read that waits is answered as the repository `over` holds it: a diff of `app.js`, the
/// tree, the reflog, the status.
fn settle(j: *Journey, over: Over) !void {
    while (true) {
        const calls = j.rt.calls(j.arena.allocator());
        const call = for (calls) |c| {
            if (j.rt.awaits(c.request.call.id)) break c;
        } else return;
        const id = call.request.call.id;
        const result: M.Result = switch (call.request.waitsFor().?) {
            .@"Git.Diff" => .{ .@"Git.Diff" = diff },
            .@"Git.Status" => .{ .@"Git.Status" = j.status(over) },
            .@"Git.Files" => .{ .@"Git.Files" = tree },
            .@"Git.Reflog" => .{ .@"Git.Reflog" = reflog },
            .@"Git.Issues" => .{ .@"Git.Issues" = .{} },
            .@"Git.Log" => .{ .@"Git.Log" = .{ .commits = j.status(over).commits, .total = 2 } },
            else => |effect| {
                std.debug.print("{t} waits for {t}\n", .{ call.request.call.op, effect });
                return error.TestUnexpectedStep;
            },
        };
        j.resolve(id, .{ .result = result });
    }
}

/// What a tour does in each view it opens.
const Act = *const fn (*Journey, M.View) anyerror!void;

/// The views the tour opens, each from the changes, in the order it opens them.
const toured = [_]M.View{
    .ChangesView,          .ChangesFilterPopover,    .ChangedFileContextMenu, .DiffTextContextMenu,
    .DiffSettingsPopover,  .DiffGutterContextMenu,   .RemoteActionMenu,       .RepositoryListFoldout,
    .BranchContextMenu,    .RemoteBranchContextMenu, .RemoteContextMenu,      .WorktreeContextMenu,
    .SubmoduleContextMenu, .HistoryView,             .CommitContextMenu,      .CommittedFileContextMenu,
    .StashView,            .StashFileContextMenu,    .ReflogView,             .FilesView,
    .TreeFileContextMenu,  .IssuesView,
};

/// Opens `view` from the changes, the repository as `over` holds it.
fn open(j: *Journey, view: M.View, over: Over) !void {
    switch (view) {
        .ChangesView => {},
        .ChangesFilterPopover => j.send(.@"changesFilter.open", {}),
        .ChangedFileContextMenu => j.send(.@"changes.file.contextMenu", .{ .path = "notes.txt" }),
        .DiffTextContextMenu, .DiffSettingsPopover, .DiffGutterContextMenu => {
            j.send(.@"changes.file.select", .{ .path = "app.js" });
            try settle(j, over);
            switch (view) {
                .DiffTextContextMenu => j.send(.@"diff.text.contextMenu", .{}),
                .DiffSettingsPopover => j.send(.@"diffSettings.open", {}),
                else => j.send(.@"diff.gutter.contextMenu", .{ .path = "app.js", .from = 3, .to = 4 }),
            }
        },
        .RemoteActionMenu => j.send(.@"remoteMenu.toggle", {}),
        .RepositoryListFoldout => j.send(.@"repositoryList.toggle", {}),
        .BranchContextMenu => j.send(.@"branch.contextMenu", .{ .branch = "feature/ui" }),
        .RemoteBranchContextMenu => j.send(.@"remoteBranch.contextMenu", .{ .remote = "origin", .branch = "main" }),
        .RemoteContextMenu => j.send(.@"remote.contextMenu", .{ .remote = "origin" }),
        .WorktreeContextMenu => j.send(.@"worktree.contextMenu", .{ .worktree = journey.demo }),
        .SubmoduleContextMenu => j.send(.@"submodule.contextMenu", .{
            .submodule = submodules[0].path,
            .repository = journey.demo ++ "/" ++ submodules[0].path,
        }),
        .HistoryView, .CommitContextMenu, .CommittedFileContextMenu => {
            j.send(.@"area.select", .{ .area = .history });
            try settle(j, over);
            switch (view) {
                .CommitContextMenu => j.send(.@"commit.contextMenu", .{ .sha = "b2" }),
                .CommittedFileContextMenu => {
                    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
                    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
                        .files = journey.app_js_modified,
                    } }, j.status(over));
                    j.send(.@"commitFile.contextMenu", .{ .path = "app.js" });
                },
                else => {},
            }
        },
        .StashView, .StashFileContextMenu => {
            j.send(.@"area.select", .{ .area = .stash });
            try settle(j, over);
            if (view == .StashFileContextMenu) j.send(.@"stashFile.contextMenu", .{ .path = "app.js" });
        },
        .ReflogView => j.send(.@"area.select", .{ .area = .reflog }),
        .FilesView, .TreeFileContextMenu => {
            j.send(.@"area.select", .{ .area = .files });
            try settle(j, over);
            if (view == .TreeFileContextMenu) j.send(.@"files.file.contextMenu", .{ .path = "app.js" });
        },
        .IssuesView => j.send(.@"area.select", .{ .area = .issues }),
        else => unreachable,
    }
    try settle(j, over);
    expectEqual(view, (try j.top()).view) catch |e| {
        std.debug.print("the tour opened {t}, not {t}\n", .{ (try j.top()).view, view });
        return e;
    };
}

/// Back to the changes from what an act left open: a dialog is cancelled, a menu dismissed.
fn home(j: *Journey, over: Over) !void {
    for (0..4) |_| {
        const top = (try j.top()).view;
        if (top == .ChangesView) return;
        if (try j.can(.@"dialog.cancel")) {
            j.send(.@"dialog.cancel", {});
        } else if (try j.can(.dismiss)) {
            j.send(.dismiss, {});
        } else {
            j.send(.@"area.select", .{ .area = .changes });
        }
        try settle(j, over);
    }
    try j.expectView(.ChangesView);
}

/// Opens each view of `toured` over the repository as `over` holds it, and does `act` there.
fn tour(j: *Journey, over: Over, act: Act) !void {
    j.notify(.{ .status = j.status(over) });
    try settle(j, over);
    for (toured) |view| {
        try open(j, view, over);
        try act(j, view);
        try home(j, over);
    }
}

/// Sends `action` where it is offered, and cancels the dialog it opens: an error where it isn't.
fn sendAndCancel(j: *Journey, view: M.View, comptime action: M.Action, payload: M.PayloadOf(action)) !void {
    if (!try j.can(action)) {
        std.debug.print("{t} is not offered in {t}\n", .{ action, view });
        return error.TestExpectedOffered;
    }
    j.send(action, payload);
    try expect(try j.can(.@"dialog.cancel"));
    j.send(.@"dialog.cancel", {});
}

fn restackAndGitFlow(j: *Journey, view: M.View) !void {
    // The changes are stashed first, which the dialog asks.
    try sendAndCancel(j, view, .@"branch.restack", {});
    try home(j, behind);
    try open(j, view, behind);
    try sendAndCancel(j, view, .@"gitflow.finish.open", {});
    try home(j, behind);
    try open(j, view, behind);
    try sendAndCancel(j, view, .@"gitflow.start.open", .{ .kind = .feature });
    try home(j, behind);
    try open(j, view, behind);
    try sendAndCancel(j, view, .@"gitflow.edit.open", {});
}

fn stashChecked(j: *Journey, view: M.View) !void {
    // The branch has a stash: the files checked are stashed once the person says so.
    try sendAndCancel(j, view, .@"changes.stashChecked", {});
}

test "Restack and the items of git-flow act from every view of a repository" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try tour(j, behind, restackAndGitFlow);
}

test "Stash Checked Files acts from every view of a repository, and says there why not" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(behind) });
    j.send(.@"changes.file.toggleInclude", .{ .path = "notes.txt" });
    try tour(j, behind, stashChecked);
    // No file checked.
    j.send(.@"changes.file.toggleInclude", .{ .path = "app.js" });
    try tour(j, behind, struct {
        fn act(o: *Journey, _: M.View) !void {
            const held = (try o.withheld(.@"changes.stashChecked")) orelse return error.TestExpectedWithheld;
            try expectEqual(M.Reason{ .checkedStashable = .noneChecked }, held.reason);
        }
    }.act);
}

/// Restack is withheld for `reason` in the view on top.
fn restackWithheld(j: *Journey, reason: t.RestackWithheld) !void {
    const held = (try j.withheld(.@"branch.restack")) orelse return error.TestExpectedWithheld;
    try expectEqual(M.reasonOf(.canRestack, reason), held.reason);
}

test "Restack says why not in every view of a repository: a branch of the stack elsewhere, or none behind" {
    const j = try Journey.start(.{});
    defer j.destroy();
    var elsewhere = behind;
    elsewhere.worktrees = &.{
        .{ .path = journey.demo, .branch = "feature/ui", .main = true },
        .{ .path = "/r/demo-api", .branch = "feature/api" },
    };
    try tour(j, elsewhere, struct {
        fn act(o: *Journey, _: M.View) !void {
            try restackWithheld(o, .inWorktree);
        }
    }.act);
    var restacked = behind;
    restacked.branchTips = restacked_tips;
    try tour(j, restacked, struct {
        fn act(o: *Journey, _: M.View) !void {
            try restackWithheld(o, .upToDate);
        }
    }.act);
}

test "Push says why not in every view of a repository whose branch is behind its upstream" {
    const j = try Journey.start(.{});
    defer j.destroy();
    var pulled = behind;
    pulled.published = &.{ "main", "feature/ui" };
    pulled.behind = 1;
    try tour(j, pulled, struct {
        fn act(o: *Journey, _: M.View) !void {
            const held = (try o.withheld(.@"remote.push")) orelse return error.TestExpectedWithheld;
            try expectEqual(M.reasonOf(.canPush, .behind), held.reason);
        }
    }.act);
}

const vscode: t.Program = .{ .id = "vscode", .name = "Visual Studio Code" };

/// Open in Diff Tool, where a file is selected or the menu is of one.
fn compare(j: *Journey, view: M.View) !void {
    switch (view) {
        // A file of the stash or of a tree has nothing to be compared with.
        .StashFileContextMenu, .TreeFileContextMenu => try expect(!try j.can(.@"file.openInDiffTool")),
        else => if (try j.can(.@"file.openInDiffTool")) {
            j.send(.@"file.openInDiffTool", {});
            const call = (try j.request(.@"Op.OpenInDiffTool")).request.@"Op.OpenInDiffTool";
            // The gutter of the changes' diff compares the change of the working tree.
            if (view == .DiffGutterContextMenu) try std.testing.expectEqualStrings("app.js", call.of.working.path);
            try j.answer(.@"Op.OpenInDiffTool", .{ .@"Git.DiffTool" = {} });
        },
    }
}

test "Open in Diff Tool acts from the views of a file of the changes or of the commits selected" {
    const j = try Journey.start(.{ .settings = .{ .diffTool = vscode } });
    defer j.destroy();
    try tour(j, behind, compare);
    // The history with a file of its commit selected.
    j.send(.@"area.select", .{ .area = .history });
    try settle(j, behind);
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, j.status(behind));
    j.send(.@"commitFile.select", .{ .path = "app.js" });
    try settle(j, behind);
    try expect(try j.can(.@"file.openInDiffTool"));
    j.send(.@"file.openInDiffTool", {});
    const call = (try j.request(.@"Op.OpenInDiffTool")).request.@"Op.OpenInDiffTool";
    try std.testing.expectEqualStrings("app.js", call.of.commit.path);
    try j.answer(.@"Op.OpenInDiffTool", .{ .@"Git.DiffTool" = {} });
}

test "Force Push acts from the menu of a diff's gutter of a branch that diverged from its upstream" {
    const j = try Journey.start(.{});
    defer j.destroy();
    var diverged = behind;
    diverged.published = branches;
    diverged.ahead = 1;
    diverged.behind = 1;
    j.notify(.{ .status = j.status(diverged) });
    try settle(j, diverged);
    try open(j, .DiffGutterContextMenu, diverged);
    try sendAndCancel(j, .DiffGutterContextMenu, .@"remote.forcePush", {});
}

test "Remove Alias acts from the stash, the area Files, the changes' filter and the menus of their files" {
    const views = [_]M.View{
        .StashView,
        .StashFileContextMenu,
        .CommittedFileContextMenu,
        .TreeFileContextMenu,
        .ChangesFilterPopover,
    };
    for (views) |view| {
        const j = try Journey.start(.{ .aliases = &.{.{ .repository = journey.demo, .alias = "Demo app" }} });
        defer j.destroy();
        j.notify(.{ .status = j.status(behind) });
        try settle(j, behind);
        try open(j, view, behind);
        try expect(try j.can(.@"repository.alias.remove"));
        j.send(.@"repository.alias.remove", {});
        try j.finishWith(.@"Op.RemoveAlias", j.status(behind));
        try expectEqual(0, j.app.shared.aliases.get().?.len);
    }
}

test "Delete Branch and Update from Default Branch act from the menu of a stashed file" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(behind) });
    try settle(j, behind);
    try open(j, .StashFileContextMenu, behind);
    try sendAndCancel(j, .StashFileContextMenu, .@"branch.delete.open", {});
    try home(j, behind);
    try open(j, .StashFileContextMenu, behind);
    try expect(try j.can(.@"branch.updateFromDefault"));
    j.send(.@"branch.updateFromDefault", {});
    try expect(j.unresolved() != 0);
}

fn checkOutSelected(j: *Journey, view: M.View) !void {
    if (!try j.can(.@"branch.checkoutSelected")) {
        std.debug.print("branch.checkoutSelected is not offered in {t}\n", .{view});
        return error.TestExpectedOffered;
    }
    j.send(.@"branch.checkoutSelected", {});
}

test "Check Out of the branch the history shows acts from the stash, Files, the changes' filter, the diff, menus" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(behind) });
    const views = [_]M.View{
        .StashView,
        .StashFileContextMenu,
        .FilesView,
        .TreeFileContextMenu,
        .DiffGutterContextMenu,
        .DiffSettingsPopover,
        .ChangesFilterPopover,
    };
    for (views) |view| {
        j.send(.@"branch.show", .{ .branch = "develop" });
        try settle(j, behind);
        try home(j, behind);
        try open(j, view, behind);
        try checkOutSelected(j, view);
        try home(j, behind);
    }
}
