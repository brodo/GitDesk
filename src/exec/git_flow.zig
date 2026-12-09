//! git-flow, done by git's own commands in git-flow's keys of the repository's config, as git-flow
//! AVH writes and reads them: the setup `git flow init` writes, which the status reads
//! (`branch_config.zig`), the base of a branch a Start makes, and a Finish
//! (docs/adr/0300-branches-follow-a-workflow.md, docs/architecture-executors.md).

const std = @import("std");
const branch_config = @import("branch_config.zig");
const stack = @import("stack.zig");
const stash = @import("stash.zig");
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
    _ = try work.run.out(&.{ "config", "--local", try baseKey(work, branch), base });
}

/// After `from` was renamed `to`: the base git-flow keeps of it is kept of `to`, as
/// `git flow feature rename` keeps it.
pub fn followRename(work: *Work, from: []const u8, to: []const u8) !void {
    if (std.mem.eql(u8, from, to)) return;
    const r = &work.run;
    const args: []const []const u8 = &.{ "config", "--local", "--get", try baseKey(work, from) };
    const read = try r.exec(args);
    // git says with 1 that the key is not set.
    if (read.code == 1) return;
    if (read.code != 0) return r.failed(args, read);
    try keepBase(work, to, std.mem.trim(u8, read.stdout, " \r\n"));
    try forgetBase(work, from);
}

/// The base git-flow keeps of `branch` goes, as the branch is deleted.
pub fn forgetBase(work: *Work, branch: []const u8) !void {
    const r = &work.run;
    const args: []const []const u8 = &.{ "config", "--local", "--unset-all", try baseKey(work, branch) };
    const unset = try r.exec(args);
    // git says with 5 that the key was not set.
    if (unset.code != 0 and unset.code != 5) return r.failed(args, unset);
}

/// Finishes `request.branch` as `git flow <kind> finish` does: its base is checked out and the
/// branch merged into it, a feature or a bugfix fast-forwarded where it brings one commit and any
/// other with a merge commit. A release and a hotfix are then tagged on the base with an annotated
/// tag, and the tag merged into the development branch with a merge commit. Last the branch is
/// deleted with its base where `request.deleteBranch` says so, the branches stacked on it stacked
/// on its parent. A step done already is skipped: a branch or a tag merged is not merged again, a
/// tag there is kept, and a branch deleted has nothing left to finish. A conflict stops it as it
/// stops a merge.
pub fn finish(work: *Work, request: t.GitFlowFinish) !void {
    try work.inSubject();
    const r = &work.run;
    const a = work.arena;
    if (!try r.succeeds(&.{ "rev-parse", "--verify", "--quiet", try a.print("refs/heads/{s}", .{request.branch}) })) {
        return;
    }
    try switchTo(work, request.base);
    const branch = try mergedName(work, "heads", request.branch);
    if (!try r.succeeds(&.{ "merge-base", "--is-ancestor", branch, "HEAD" })) {
        const lacked = try a.print("HEAD..{s}", .{branch});
        const brought = try r.line(&.{ "rev-list", "--count", "--max-count=2", lacked });
        const how = if (request.tag == null and std.mem.eql(u8, brought, "1")) "--ff" else "--no-ff";
        _ = try r.out(&.{ "merge", "--no-edit", how, "--end-of-options", branch });
    }
    if (request.tag) |tag| {
        const ref = try a.print("refs/tags/{s}", .{tag.name});
        if (!try r.succeeds(&.{ "show-ref", "--verify", "--quiet", ref })) {
            const message = try a.print("--message={s}", .{tag.message});
            _ = try r.out(&.{ "tag", "--annotate", message, "--end-of-options", tag.name, "HEAD" });
        }
        try switchTo(work, tag.into);
        const merged = try mergedName(work, "tags", tag.name);
        if (!try r.succeeds(&.{ "merge-base", "--is-ancestor", ref, "HEAD" })) {
            _ = try r.out(&.{ "merge", "--no-edit", "--no-ff", "--end-of-options", merged });
        }
    }
    if (!request.deleteBranch) return;
    try stack.beforeDelete(work, request.branch);
    // Merged into HEAD: its upstream, which `--delete` alone would ask about, may lack the merge.
    _ = try r.out(&.{ "branch", "--delete", "--force", "--end-of-options", request.branch });
    try forgetBase(work, request.branch);
}

/// Checks out the local branch `branch` where another is checked out.
fn switchTo(work: *Work, branch: []const u8) !void {
    const current = try stash.currentBranch(&work.run);
    if (current != null and std.mem.eql(u8, current.?, branch)) return;
    _ = try work.run.out(&.{ "switch", "--quiet", "--end-of-options", branch });
}

/// The name a merge is given of the ref `refs/<kind>/<name>`, which its message names: the name
/// alone, or the full name where a ref of the other kind has the name, which git would take
/// first or find ambiguous, as `branches.refOf` names it.
fn mergedName(work: *Work, comptime kind: []const u8, name: []const u8) ![]const u8 {
    const other = comptime if (std.mem.eql(u8, kind, "heads")) "tags" else "heads";
    const a = work.arena;
    const clash = try a.print("refs/" ++ other ++ "/{s}", .{name});
    if (!try work.run.succeeds(&.{ "show-ref", "--verify", "--quiet", clash })) return name;
    return a.print("refs/" ++ kind ++ "/{s}", .{name});
}

/// git-flow's key of the base of `branch`.
fn baseKey(work: *Work, branch: []const u8) ![]const u8 {
    return work.arena.print("gitflow.branch.{s}.base", .{branch});
}
