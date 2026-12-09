//! Scripts of sessions against the fake git (`S.Script`, uim's docs/architecture.md section 5.1):
//! each brings a session, by steps named by what they are, to a place the exploration comes to
//! by a rare conjunction of choices, and the exploration goes on from its end (the maker's
//! `scripts`, test/gitdesk_world.zig). Each is a place, not a point: the rounds that go on from
//! it reach the points there. A step a change of the machine or of the fake git leaves behind
//! fails the test of the scripts (test/simulation_test.zig), naming the step and what was shown.
//!
//! Each script's seed is that of the fake git's state to start in: 0 opens the window of the
//! first repository on its changes, the welcome done, with `main` checked out, `feature-x` a
//! commit ahead of it, and two files changed. Each script checks that after its first settle
//! (`opened`), and a step that relies on more of the state checks that too (`S.Check`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const world_file = @import("fake_git/world.zig");
const repo_file = @import("fake_git/repository.zig");
const outside = @import("fake_git/outside.zig");
const gitdesk_world = @import("gitdesk_world.zig");
const S = world_file.S;
const Rt = S.Rt;
const M = @import("gitdesk_app").M;

/// The window of the fake git's first repository, where `shown` shows it.
fn firstWindow(world: *anyopaque, shown: *const Rt.Shown) ?*const Rt.OpenWindow {
    const core: *gitdesk_world.Core = @ptrCast(@alignCast(world));
    const first = core.git.repos.items[0].path;
    for (shown.windows) |*w| if (w.kind == .Repository) {
        const path = w.params.Repository.repository orelse continue;
        if (std.mem.eql(u8, path, first)) return w;
    };
    return null;
}

/// The first repository's window shows its changes: the welcome is done, as no view of it is on
/// top.
fn onChanges(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    const w = firstWindow(world, shown) orelse return "no window is open on the first repository";
    const top = w.top() orelse return "the first repository's window shows no view";
    if (top.view != .ChangesView) return try std.fmt.allocPrint(a, "its window shows {t}", .{top.view});
    return null;
}

/// The check each script takes after its first settle.
const opened: S.Step = .{ .check = .{
    .what = "the first repository's window is open on its changes, the welcome done",
    .problem = onChanges,
} };

/// The row of the diff of `app.js` the script of picked lines picks.
const picked_row = 4;

/// The diff of `app.js` shows a changed line at `picked_row`, which the pick left out of the next
/// commit.
fn rowPicked(a: Allocator, world: *anyopaque, rt: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    const w = firstWindow(world, shown) orelse return "no window is open on the first repository";
    const model = (w.top() orelse return "the first repository's window shows no view").modelOf(.ChangesView) orelse
        return "the first repository's window doesn't show its changes";
    const diff = switch (model.diff) {
        .lines => |lines| lines,
        else => |area| return try std.fmt.allocPrint(a, "the diff area shows {t}", .{area}),
    };
    if (!std.mem.eql(u8, diff.name, "app.js")) return try std.fmt.allocPrint(a, "the diff is of {s}", .{diff.name});
    const items = rt.slice(a, w.id, .diffLines, picked_row - 1, 1, null) orelse return "the diff has no rows";
    if (items.len == 0) return try std.fmt.allocPrint(a, "the diff of app.js has no row {d}", .{picked_row});
    const row = items[0].diffLines;
    if (row.kind != .added and row.kind != .removed)
        return try std.fmt.allocPrint(a, "row {d} of the diff of app.js is a row of {t}", .{ picked_row, row.kind });
    if (row.inclusion != .none)
        return try std.fmt.allocPrint(a, "the pick left row {d} {?t}", .{ picked_row, row.inclusion });
    return null;
}

/// The repository settings opened, the URL of the remote blank: their submit removes the remote.
const settings_without_url: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"repository.settings.open", .window = .Repository } },
    .settle,
    .{ .edit = .{ .fields = .{ .RepositorySettingsDialog = .{ .remoteUrl = "" } } } },
};

/// The remote removed, and the settings opened again to give the repository its first remote: the
/// dialog holds the URL, and its submit sets the remote and publishes the branch, whose push asks
/// where a round aims it at a question.
const first_remote: []const S.Step = settings_without_url ++ &[_]S.Step{
    .{ .send = .{ .action = .@"dialog.submit" } },
    .settle,
    .{ .send = .{ .action = .@"remote.primary", .window = .Repository } },
    .settle,
    .{ .edit = .{ .fields = .{ .RepositorySettingsDialog = .{ .remoteUrl = repo_file.demo_url } } } },
};

/// The first remote given with a name and email of the repository's own config: the submit sets
/// the remote and the config, which the session ends as the shell, and asks for the push that
/// publishes the branch, which it holds, so the call waits there past the script, where a report
/// late for the config reaches the runtime and is refused as stale.
const first_remote_and_config: []const S.Step = first_remote ++ &[_]S.Step{
    .{ .edit = .{ .fields = .{ .RepositorySettingsDialog = .{
        .gitConfig = .local,
        .name = "Ada Lovelace",
        .email = "ada@example.com",
    } } } },
    .{ .send = .{ .action = .@"dialog.submit" } },
    .{ .effect = .{ .effect = .@"Git.SetLocalConfig" } },
    .{ .hold = .@"Git.Push" },
};

/// The repository has an alias, and the diff of a changed file is shown: its menus offer to remove
/// the alias, and its gutter to discard lines.
const alias_and_diff: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"repository.alias.edit", .window = .Repository } },
    .{ .edit = .{ .fields = .{ .CreateAliasDialog = .{ .alias = "demo" } } } },
    .{ .send = .{ .action = .@"dialog.submit" } },
    .settle,
    .{ .send = .{ .action = .@"changes.file.select", .payload = .{ .Path = .{ .path = "app.js" } } } },
    .settle,
};

/// Lines of the diff of a changed file are picked to commit, and the message is written: the
/// commit applies them to the index first, and the gutter's menu discards lines.
const lines_to_commit: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"changes.file.select", .payload = .{ .Path = .{ .path = "app.js" } } } },
    .settle,
    .{ .send = .{
        .action = .@"diff.line.toggleInclude",
        .payload = .{ .LineRange = .{ .path = "app.js", .from = picked_row, .to = picked_row } },
    } },
    .settle,
    .{ .check = .{ .what = "the pick left a changed line of app.js out of the commit", .problem = rowPicked } },
    .{ .edit = .{ .fields = .{ .CommitMessageForm = .{ .summary = "Pick a line" } } } },
};

/// Those lines committed: the commit applies them to the index, which the session ends as the
/// shell, and asks for the commit itself, which it holds, so the commit's call waits there past
/// the script, where a report late for the apply reaches the runtime and is refused as stale.
const lines_committing: []const S.Step = lines_to_commit ++ &[_]S.Step{
    .{ .send = .{ .action = .@"commit.submit" } },
    .{ .effect = .{ .effect = .@"Git.Apply" } },
    .{ .hold = .@"Git.Commit" },
};

/// The history compares `feature-x`, which has a commit to bring, and the strategy is a rebase,
/// with the files changed: the comparison's button asks to stash them first.
const compare_rebase: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"area.select", .payload = .{ .AreaChoice = .{ .area = .history } } } },
    .settle,
    .{ .send = .{ .action = .@"compare.branch.select", .payload = .{ .Branch = .{ .branch = "feature-x" } } } },
    .settle,
    .{ .send = .{ .action = .@"mergeStrategyMenu.open" } },
    .{ .send = .{
        .action = .@"merge.strategy.select",
        .payload = .{ .MergeStrategyChoice = .{ .strategy = .rebase } },
    } },
    .settle,
};

/// The menu of a commit of the history, which makes and deletes tags, amends the newest commit and
/// checks out another, with no prompt first: the settings turned it off.
const commit_menu: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"app.settings.open" } },
    .settle,
    .{ .edit = .{ .fields = .{ .AppSettingsDialog = .{ .checkingOutCommit = false } }, .window = .Settings } },
    .{ .send = .{
        .action = .@"settings.apply",
        .payload = .{ .SettingsApply = .{ .field = .checkingOutCommit } },
        .window = .Settings,
    } },
    .settle,
    .{ .send = .{ .action = .@"window.close", .window = .Settings } },
    .settle,
    .{ .send = .{ .action = .@"area.select", .payload = .{ .AreaChoice = .{ .area = .history } } } },
    .settle,
    .{ .send = .{ .action = .@"commit.contextMenu" } },
    .settle,
};

/// The changes from outside a script names (`outside.Change`).
const Change = gitdesk_world.Core.Change;

/// The repository GitDesk knows beside the first, which no window shows at the start.
const other_repo = "/work/other";

/// A window of a repository other than the first shows `other_repo`.
fn otherWindow(world: *anyopaque, shown: *const Rt.Shown) ?*const Rt.OpenWindow {
    const first = firstWindow(world, shown);
    for (shown.windows) |*w| if (w.kind == .Repository and w != first) {
        const path = w.params.Repository.repository orelse continue;
        if (std.mem.eql(u8, path, other_repo)) return w;
    };
    return null;
}

/// The first repository's window asks whether to remove `other_repo`, whose folder is gone.
fn asksToRemove(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    const w = firstWindow(world, shown) orelse return "no window is open on the first repository";
    const top = w.top() orelse return "the first repository's window shows no view";
    const params = top.paramsOf(.RemoveMissingRepositoryDialog) orelse
        return try std.fmt.allocPrint(a, "its window shows {t}", .{top.view});
    if (!std.mem.eql(u8, params.repository, other_repo))
        return try std.fmt.allocPrint(a, "it asks to remove {s}", .{params.repository});
    return null;
}

/// The first repository's window asks whether to remove `other_repo`, which another window shows.
fn asksWhileShown(a: Allocator, world: *anyopaque, rt: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    if (try asksToRemove(a, world, rt, shown)) |problem| return problem;
    if (otherWindow(world, shown) == null) return "no other window shows " ++ other_repo;
    return null;
}

/// Remove brought the window of `other_repo` to the front and kept it: the first repository's
/// window asks no more, and GitDesk knows the repository still.
fn broughtForward(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    const core: *gitdesk_world.Core = @ptrCast(@alignCast(world));
    const first = firstWindow(world, shown) orelse return "no window is open on the first repository";
    if (first.find(.RemoveMissingRepositoryDialog) != null) return "the first repository's window still asks";
    const other = otherWindow(world, shown) orelse return "no other window shows " ++ other_repo;
    for (shown.windows) |*w| if (w.front > other.front)
        return try std.fmt.allocPrint(a, "a window of {t} is in front of it", .{w.kind});
    for (core.app.none.repositoryList()) |known| if (std.mem.eql(u8, known, other_repo)) return null;
    return "GitDesk no longer knows " ++ other_repo;
}

/// The folder of the other repository is gone, and the first repository's window picks it from
/// the list: it asks whether to remove it. The folder is there again, and a new window opens it:
/// Remove brings that window to the front, and forgets nothing (`RemoveMissing.Route`).
const repository_gone: []const S.Step = &.{
    .settle,
    opened,
    .{ .change = .as(Change.repository_gone) },
    .{ .send = .{ .action = .@"repositoryList.toggle", .window = .Repository } },
    .{ .send = .{ .action = .@"repository.select", .payload = .{ .Repository = .{ .repository = other_repo } } } },
    .settle,
    .{ .check = .{ .what = "the first repository's window asks to remove " ++ other_repo, .problem = asksToRemove } },
    .{ .change = .as(Change.folders_back) },
    .{ .send = .{ .action = .@"window.new" } },
    .settle,
    .{ .send = .{ .action = .@"repositoryList.open", .window = .Repository } },
    .{ .send = .{ .action = .@"repository.select", .payload = .{ .Repository = .{ .repository = other_repo } } } },
    .settle,
    .{ .check = .{
        .what = "the first repository's window asks to remove " ++ other_repo ++ ", which another window shows",
        .problem = asksWhileShown,
    } },
    .{ .send = .{ .action = .@"dialog.submit" } },
    .settle,
    .{ .check = .{ .what = "the window of " ++ other_repo ++ " came to the front", .problem = broughtForward } },
};

/// The first repository's window shows the rebase dialog under the warning of a force push, and
/// the dialog's base is not valid: the rebase failed before any step with `Form.Invalid`.
fn baseInvalid(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    const w = firstWindow(world, shown) orelse return "no window is open on the first repository";
    const top = w.top() orelse return "the first repository's window shows no view";
    if (top.view != .RebaseDialog) return try std.fmt.allocPrint(a, "its window shows {t}", .{top.view});
    const failure = w.@"error" orelse return "the rebase dialog shows no error";
    if (failure.name != .@"Form.Invalid") return try std.fmt.allocPrint(a, "it shows {t}", .{failure.name});
    return null;
}

/// The first repository's window shows the warning of a force push over the rebase dialog.
fn warns(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    const w = firstWindow(world, shown) orelse return "no window is open on the first repository";
    const top = w.top() orelse return "the first repository's window shows no view";
    if (top.view != .ConfirmRebaseForcePushDialog)
        return try std.fmt.allocPrint(a, "its window shows {t}", .{top.view});
    if (w.find(.RebaseDialog) == null) return "the warning is over no rebase dialog";
    return null;
}

/// The changes are stashed, and someone pushed to `main`'s upstream, which a fetch saw: a rebase
/// of `main` onto `feature-x` writes again what its upstream holds, so the rebase dialog warns of
/// the force push. `feature-x` is deleted in a terminal while the warning is open, and the warning
/// confirmed: the rebase finds its base gone (`Form.Invalid` of `Op.Rebase`).
const base_deleted: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"changes.stashAll", .window = .Repository } },
    .settle,
    .{ .change = .as(Change.upstream_moved) },
    .settle,
    .{ .send = .{ .action = .@"branch.rebase.open", .window = .Repository } },
    .settle,
    .{ .edit = .{ .fields = .{ .RebaseDialog = .{ .branch = "feature-x" } } } },
    .settle,
    .{ .send = .{ .action = .@"dialog.submit" } },
    .settle,
    .{ .check = .{ .what = "the warning of a force push is open over the rebase dialog", .problem = warns } },
    // The first branch that is not checked out is the base, `feature-x`.
    .{ .change = .as(Change.other_branch_deleted) },
    .settle,
    .{ .send = .{ .action = .@"dialog.submit" } },
    .settle,
    .{ .check = .{ .what = "the rebase dialog shows that its base is not valid", .problem = baseInvalid } },
};

/// The folder of the other repository is gone, and Remove forgets it: the saved state forgets it,
/// which the session ends as the shell, and the status of the first repository's window is read
/// next, which it holds, so the call waits there past the script, where a report late for the
/// forget reaches the runtime and is refused as stale.
const gone_forgotten: []const S.Step = &.{
    .settle,
    opened,
    .{ .change = .as(Change.repository_gone) },
    .{ .send = .{ .action = .@"repositoryList.toggle", .window = .Repository } },
    .{ .send = .{ .action = .@"repository.select", .payload = .{ .Repository = .{ .repository = other_repo } } } },
    .settle,
    .{ .check = .{ .what = "the first repository's window asks to remove " ++ other_repo, .problem = asksToRemove } },
    .{ .send = .{ .action = .@"dialog.submit" } },
    .{ .effect = .{ .effect = .@"State.Forget" } },
    .{ .hold = .@"Git.Status" },
};

/// The first repository's HEAD is on `orphan`, a branch without a commit, which is not the default
/// branch: the first repository's window shows `view` on top.
fn onOrphan(a: Allocator, world: *anyopaque, shown: *const Rt.Shown, view: M.View) Allocator.Error!?[]const u8 {
    const core: *gitdesk_world.Core = @ptrCast(@alignCast(world));
    const tip = repo_file.tipStateOf(core.git.repos.items[0]);
    if (tip != .unborn) return try std.fmt.allocPrint(a, "HEAD is {t}", .{tip});
    const w = firstWindow(world, shown) orelse return "no window is open on the first repository";
    const top = w.top() orelse return "the first repository's window shows no view";
    if (top.view != view) return try std.fmt.allocPrint(a, "its window shows {t}", .{top.view});
    return null;
}

fn gutterOnOrphan(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    return onOrphan(a, world, shown, .DiffGutterContextMenu);
}

fn commitMenuOnOrphan(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    return onOrphan(a, world, shown, .CommitContextMenu);
}

/// HEAD moved to a branch without a commit in a terminal, and the menu of the gutter of a changed
/// file's diff is open: no branch can be deleted, as HEAD is on none with a commit.
const gutter_on_orphan: []const S.Step = &.{
    .settle,
    opened,
    .{ .change = .as(Change.orphan_branch) },
    .settle,
    .{ .send = .{ .action = .@"changes.file.select", .payload = .{ .Path = .{ .path = "app.js" } } } },
    .settle,
    .{ .send = .{
        .action = .@"diff.gutter.contextMenu",
        .payload = .{ .LineRange = .{ .path = "app.js", .from = 2, .to = 2 } },
    } },
    .settle,
    .{ .check = .{
        .what = "the gutter's menu is open, with HEAD on a branch without a commit",
        .problem = gutterOnOrphan,
    } },
};

/// HEAD moved to a branch without a commit in a terminal, whose history lists no commit, and the
/// history compares `feature-x`, whose commits it lists: the menu of one is open, and no branch
/// can be deleted.
const commit_menu_on_orphan: []const S.Step = &.{
    .settle,
    opened,
    .{ .change = .as(Change.orphan_branch) },
    .settle,
    .{ .send = .{ .action = .@"area.select", .payload = .{ .AreaChoice = .{ .area = .history } } } },
    .settle,
    .{ .send = .{ .action = .@"compare.branch.select", .payload = .{ .Branch = .{ .branch = "feature-x" } } } },
    .settle,
    .{ .send = .{ .action = .@"commit.contextMenu" } },
    .settle,
    .{ .check = .{
        .what = "a compared commit's menu is open, with HEAD on a branch without a commit",
        .problem = commitMenuOnOrphan,
    } },
};

fn fileMenuOnOrphan(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    return onOrphan(a, world, shown, .HistoryView);
}

/// The menu of a file of a commit of the history is open, and HEAD moves to a branch without a
/// commit in a terminal: the history lists no file any more, and the menu of one closes.
const file_menu_on_orphan: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"area.select", .payload = .{ .AreaChoice = .{ .area = .history } } } },
    .settle,
    .{ .send = .{ .action = .@"commit.select" } },
    .settle,
    .{ .send = .{ .action = .@"commitFile.contextMenu" } },
    .settle,
    .{ .change = .as(Change.orphan_branch) },
    .settle,
    .{ .check = .{
        .what = "the menu of a file of a commit closed, with HEAD on a branch without a commit",
        .problem = fileMenuOnOrphan,
    } },
};

/// The commit `described_commit` makes, by the fake's count of commits made from the state of
/// seed 0. A change of that state moves it: the check after its selection then names the commit
/// HEAD names.
const described_sha = "4e99f60";

/// The history shows the commit made with a description, `described_sha`, which HEAD names.
fn describedShown(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    const core: *gitdesk_world.Core = @ptrCast(@alignCast(world));
    const head = repo_file.tipOf(core.git.repos.items[0]) orelse "none";
    if (!std.mem.eql(u8, head, described_sha))
        return try std.fmt.allocPrint(a, "HEAD names {s}, not {s}", .{ head, described_sha });
    const w = firstWindow(world, shown) orelse return "no window is open on the first repository";
    const top = w.top() orelse return "the first repository's window shows no view";
    const model = top.modelOf(.HistoryView) orelse
        return try std.fmt.allocPrint(a, "its window shows {t}", .{top.view});
    const commit = model.commit orelse return "the history shows no commit's details";
    if (commit.description == null) return "the commit shown has no description";
    // Both changes committed: the files of the commit selected are several, which the check holds
    // to git's list in its order.
    const files = model.files orelse return "the history lists no files of the commit";
    if (files.len < 2) return try std.fmt.allocPrint(a, "the history lists {d} files of the commit", .{files.len});
    return null;
}

/// A commit of both changes is made with a description, and the history shows it, its files
/// listed, which the shell measured longer than its box: its button shows it whole.
const described_commit: []const S.Step = &.{
    .settle,
    opened,
    .{ .edit = .{ .fields = .{ .CommitMessageForm = .{
        .summary = "Describe the change",
        .description = "Why it changed, in more lines than the box shows.",
    } } } },
    .{ .send = .{ .action = .@"commit.submit" } },
    .settle,
    .{ .send = .{ .action = .@"area.select", .payload = .{ .AreaChoice = .{ .area = .history } } } },
    .settle,
    .{ .send = .{ .action = .@"commit.select", .payload = .{ .Shas = .{ .shas = &.{described_sha} } } } },
    .settle,
    .{ .check = .{
        .what = "the history shows the commit made with a description, and its files",
        .problem = describedShown,
    } },
    .{ .send = .{
        .action = .@"commitDescription.measured",
        .payload = .{ .DescriptionMeasured = .{ .overflows = true } },
    } },
    .{ .send = .{ .action = .@"commitDescription.toggle" } },
};

/// The first repository's window shows its changes, of which the filter hides the one there is.
fn hidesTheOne(a: Allocator, world: *anyopaque, _: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    const w = firstWindow(world, shown) orelse return "no window is open on the first repository";
    const top = w.top() orelse return "the first repository's window shows no view";
    const model = top.modelOf(.ChangesView) orelse
        return try std.fmt.allocPrint(a, "its window shows {t}", .{top.view});
    const said = model.filterHidesAll orelse return "the filter hides no change";
    const one = "The changed file doesn't match the filter";
    if (!std.mem.eql(u8, said, one)) return try std.fmt.allocPrint(a, "the changes say \"{s}\"", .{said});
    return null;
}

/// The changes but `app.js` committed, and a filter that matches no file: it hides the one change
/// left.
const filter_hides_the_one: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"changes.file.toggleInclude", .payload = .{ .Path = .{ .path = "app.js" } } } },
    .settle,
    .{ .edit = .{ .fields = .{ .CommitMessageForm = .{ .summary = "Leave app.js" } } } },
    .{ .send = .{ .action = .@"commit.submit" } },
    .settle,
    .{ .send = .{
        .action = .@"changes.filter",
        .payload = .{ .ChangesFilter = .{ .filter = "matches-nothing" } },
    } },
    .settle,
    .{ .check = .{ .what = "the filter hides the one changed file", .problem = hidesTheOne } },
};

/// The first repository is on `main` with nothing waiting, has a stash and the branch
/// `outside.diverged_branch`, and its window shows its changes.
fn divergedOverStash(a: Allocator, world: *anyopaque, rt: *Rt, shown: *const Rt.Shown) Allocator.Error!?[]const u8 {
    const core: *gitdesk_world.Core = @ptrCast(@alignCast(world));
    const repo = core.git.repos.items[0];
    if (!std.mem.eql(u8, repo.branch, "main")) return try std.fmt.allocPrint(a, "HEAD is on {s}", .{repo.branch});
    if (repo.operation) |waits| return try std.fmt.allocPrint(a, "a {t} waits", .{waits});
    if (repo.git.stashes.items.len == 0) return "the repository has no stash";
    if (repo_file.refIn(repo.git.branches.items, outside.diverged_branch) == null)
        return "the repository has no branch " ++ outside.diverged_branch;
    return onChanges(a, world, rt, shown);
}

/// The changes are stashed, and `main` and a new branch each get a commit that changes the lines
/// of `app.js` its own way: a merge, a rebase or a pick of one onto the other stops at their
/// conflict, and a restore of the stash, whose change of `app.js` conflicts with the commit of
/// `main`, stops at its own. Behind those are the reasons an operation that waits gives, its
/// continue, skip and abort, which a seed that comes to no such state by chance misses whole.
const diverged_over_stash: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"changes.stashAll", .window = .Repository } },
    .settle,
    .{ .change = .as(Change.diverged) },
    .settle,
    .{ .check = .{
        .what = "main and another branch changed app.js each its own way, over a stash",
        .problem = divergedOverStash,
    } },
};

/// Add Submodule… open with its URL and path written: its submit clones the submodule, which asks
/// where a round aims it at a question, as a fetch does.
const submodule_to_add: []const S.Step = &.{
    .settle,
    opened,
    .{ .send = .{ .action = .@"submodule.add.open", .window = .Repository } },
    .settle,
    .{ .edit = .{ .fields = .{ .AddSubmoduleDialog = .{ .url = "https://example.com/ada/lib.git", .path = "lib" } } } },
};

pub const all = [_]S.Script{
    .{ .name = "the repository settings remove the remote", .steps = settings_without_url },
    .{ .name = "the repository settings give the repository its first remote", .steps = first_remote },
    .{
        .name = "the repository settings set the first remote and the config, and wait for the push",
        .steps = first_remote_and_config,
    },
    .{ .name = "the repository has an alias, and a diff of a change is shown", .steps = alias_and_diff },
    .{ .name = "the history compares a branch to rebase onto, over changes", .steps = compare_rebase },
    .{ .name = "the menu of a commit of the history is open", .steps = commit_menu },
    .{ .name = "lines of a changed file are picked to commit", .steps = lines_to_commit },
    .{ .name = "the commit of picked lines applied them and waits for its commit", .steps = lines_committing },
    .{ .name = "the repository goes missing", .steps = repository_gone },
    .{ .name = "the base branch is deleted", .steps = base_deleted },
    .{ .name = "a repository gone is forgotten, and the status waits", .steps = gone_forgotten },
    .{ .name = "the gutter's menu is open on a branch without a commit", .steps = gutter_on_orphan },
    .{
        .name = "on a branch without a commit, the menu of a compared commit is open",
        .steps = commit_menu_on_orphan,
    },
    .{
        .name = "the menu of a file of a commit closes as HEAD moves to a branch without a commit",
        .steps = file_menu_on_orphan,
    },
    .{ .name = "the history shows a description longer than its box", .steps = described_commit },
    .{ .name = "the filter hides the one changed file", .steps = filter_hides_the_one },
    .{ .name = "two branches changed app.js each its own way, over a stash", .steps = diverged_over_stash },
    .{ .name = "Add Submodule… holds a URL and a path", .steps = submodule_to_add },
};
