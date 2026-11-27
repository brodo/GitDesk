//! Scripts of sessions against the fake git (`S.Script`, uim/docs/architecture.md section 5.1):
//! each brings a session, by steps named by what they are, to a place the exploration comes to
//! by a rare conjunction of choices, and the exploration goes on from its end (the maker's
//! `scripts`, test/gitdesk_world.zig). Each is a place, not a point: the rounds that go on from
//! it reach the points there. A step a change of the machine or of the fake git leaves behind
//! fails the test of the scripts (test/simulation_test.zig), naming the step and what was shown.
//!
//! Each script's seed is that of the fake git's state to start in: 0 opens the window of the
//! first repository on its changes, the welcome done, with `main` checked out, `feature-x` a
//! commit ahead of it, and two files changed.

const std = @import("std");
const world_file = @import("fake_git/world.zig");
const repo_file = @import("fake_git/repository.zig");
const S = world_file.S;

/// The repository settings opened, the URL of the remote blank: their submit removes the remote.
const settings_without_url: []const S.Step = &.{
    .settle,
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
    .{ .send = .{ .action = .@"changes.file.select", .payload = .{ .Path = .{ .path = "app.js" } } } },
    .settle,
    .{ .send = .{
        .action = .@"diff.line.toggleInclude",
        .payload = .{ .LineRange = .{ .path = "app.js", .from = 4, .to = 4 } },
    } },
    .settle,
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
};
