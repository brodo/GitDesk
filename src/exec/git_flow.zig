//! git-flow, done by git's own commands in git-flow's keys of the repository's config, as git-flow
//! AVH writes and reads them: the setup `git flow init` writes, which the status reads
//! (`branch_config.zig`), and the base of a branch a Start makes
//! (docs/adr/0300-branches-follow-a-workflow.md, docs/architecture-executors.md).

const std = @import("std");
const branch_config = @import("branch_config.zig");
const Work = @import("work.zig").Work;
const t = @import("shared.zig").t;

/// Writes the setup `flow` into the repository's config, as `git flow init` does, and makes its
/// development branch from its production branch where the repository lacks it.
pub fn setUp(work: *Work, flow: t.GitFlow) !void {
    try work.inSubject();
    const r = &work.run;
    const a = work.arena;
    const production = try a.print("refs/heads/{s}", .{flow.production});
    const development = try a.print("refs/heads/{s}", .{flow.development});
    _ = try r.out(&.{ "rev-parse", "--verify", "--quiet", production });
    if (!try r.succeeds(&.{ "rev-parse", "--verify", "--quiet", development })) {
        _ = try r.out(&.{ "branch", "--no-track", "--end-of-options", flow.development, flow.production });
    }
    for (try branch_config.gitFlowKeys(a, flow)) |args| _ = try r.out(args);
}

/// Keeps `base` as the branch `branch` is merged into as it finishes, git-flow's key
/// `gitflow.branch.<name>.base`, as `git flow feature start` keeps it.
pub fn keepBase(work: *Work, branch: []const u8, base: []const u8) !void {
    const key = try work.arena.print("gitflow.branch.{s}.base", .{branch});
    _ = try work.run.out(&.{ "config", "--local", key, base });
}
