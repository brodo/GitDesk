//! The branches stacked on one another, as making, renaming and deleting a branch write them: the
//! parent each local branch is stacked on, and the commit it was last on its parent at, in git's
//! config as `branch.<name>.gitdeskParent` and `branch.<name>.gitdeskBase`, which the status reads
//! (`branch_config.zig`); and the restack that brings a line of them onto their parents
//! (docs/adr/0299-a-branch-is-stacked-on-its-parent.md, docs/architecture-executors.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const git = @import("git.zig");
const branch_config = @import("branch_config.zig");
const rewrite = @import("rewrite.zig");
const Work = @import("work.zig").Work;
const Run = git.Run;
const Stacked = branch_config.Stacked;
const t = @import("shared.zig").t;

/// The keys of a branch's section, as GitDesk writes them; git lists them in lower case.
const parent_key = "gitdeskParent";
const base_key = "gitdeskBase";

/// The keys of every branch's parent and base, a key and its value after a line end, which NUL
/// ends.
const stacked_args = [_][]const u8{ "config", "--null", "--get-regexp", "^branch\\..*\\.gitdesk(parent|base)$" };

/// Keeps `parent` as the parent of `branch`, with `base` as the commit it is on it at, or, with
/// none, unsets both.
pub fn keep(work: *Work, branch: []const u8, parent: ?[]const u8, base: ?[]const u8) !void {
    const r = &work.run;
    const parent_name = try keyOf(work.arena, branch, parent_key);
    const base_name = try keyOf(work.arena, branch, base_key);
    if (parent) |name| {
        _ = try r.out(&.{ "config", parent_name, name });
    } else try unset(r, parent_name);
    if (parent != null and base != null) {
        _ = try r.out(&.{ "config", base_name, base.? });
    } else try unset(r, base_name);
}

/// Stacks `request.branch` on `request.parent`, or on none: its base stays where it is in the
/// branch's history, and is otherwise the commit the branch and the parent last shared.
pub fn setParent(work: *Work, request: t.BranchParentPick) !void {
    try work.inSubject();
    const parent = request.parent orelse return keep(work, request.branch, null, null);
    const a = work.arena;
    const branch_ref = try a.print("refs/heads/{s}", .{request.branch});
    const parent_ref = try a.print("refs/heads/{s}", .{parent});
    // Both are branches of the repository, as `git branch` would say.
    _ = try work.run.out(&.{ "rev-parse", "--verify", "--quiet", branch_ref });
    _ = try work.run.out(&.{ "rev-parse", "--verify", "--quiet", parent_ref });
    const kept = for (try read(work)) |s| {
        if (std.mem.eql(u8, s.branch, request.branch)) break s.base;
    } else null;
    if (kept) |base| {
        if (try work.run.succeeds(&.{ "merge-base", "--is-ancestor", base, branch_ref })) {
            return keep(work, request.branch, parent, base);
        }
    }
    const shared_base = try work.run.exec(&.{ "merge-base", parent_ref, branch_ref });
    const base = if (shared_base.code == 0) std.mem.trim(u8, shared_base.stdout, " \r\n") else null;
    try keep(work, request.branch, parent, base);
}

/// Restacks the branches of `request.steps`, the lowest first, each onto its parent with its own
/// commits alone: those neither its parent nor its base has, merges left out. It is one
/// interactive rebase of the last branch onto the lowest one's parent, whose steps GitDesk writes
/// as `rewrite.zig` writes a reorder's: each branch's commits, an `update-ref` of each but the
/// last, which the rebase itself moves, and a `label` where each but the lowest starts, which an
/// `exec` at the end keeps as its base, the lowest one's being its parent's tip. git writes the
/// refs of `update-ref` once the rebase ends, and the `exec` runs last, so a rebase that stops at
/// a conflict and is aborted leaves every branch and base as it was. The branch or commit
/// `request.back` is checked out again after it, where it doesn't stop.
pub fn restack(work: *Work, request: t.RestackRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const a = work.arena;
    if (request.steps.len == 0) return r.fail("no branch to restack is named", .{});
    const lowest = request.steps[0];
    const last = request.steps[request.steps.len - 1].branch;
    const onto = std.mem.trim(u8, try r.out(&.{
        "rev-parse",
        "--verify",
        "--quiet",
        try a.print("refs/heads/{s}^{{commit}}", .{lowest.parent}),
    }), " \r\n");

    var todo: std.Io.Writer.Allocating = .init(a);
    const w = &todo.writer;
    var bases: std.Io.Writer.Allocating = .init(a);
    for (request.steps, 0..) |step, i| {
        if (i != 0) try w.print("label gitdesk-restack-{d}\n", .{i});
        if (i != 0) try bases.writer.writeAll(" && ");
        try bases.writer.print("git config {s} ", .{try quoted(a, try keyOf(a, step.branch, base_key))});
        if (i == 0) {
            try bases.writer.writeAll(onto);
        } else try bases.writer.print("\"$(git rev-parse refs/rewritten/gitdesk-restack-{d})\"", .{i});
        for (try ownCommits(work, step)) |sha| try w.print("pick {s}\n", .{sha});
        if (i + 1 != request.steps.len) try w.print("update-ref refs/heads/{s}\n", .{step.branch});
    }
    try w.print("exec {s}\n", .{bases.written()});
    try rewrite.rebaseOf(work, &.{ "--onto", onto, try a.print("refs/heads/{s}", .{last}), last }, todo.written());
    if (request.back) |back| _ = try r.out(&.{ "checkout", "--quiet", back, "--" });
}

/// The commits of `step.branch` its parent and its base lack, oldest first, by their full shas,
/// merges left out.
fn ownCommits(work: *Work, step: t.RestackStep) ![]const []const u8 {
    const a = work.arena;
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{
        "rev-list",
        "--reverse",
        "--no-merges",
        try a.print("refs/heads/{s}", .{step.branch}),
        try a.print("^refs/heads/{s}", .{step.parent}),
    });
    if (step.base) |base| try args.append(a, try a.print("^{s}", .{base}));
    try args.append(a, "--");
    var commits: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.tokenizeAny(u8, try work.run.out(args.items), "\r\n");
    while (lines.next()) |sha| try commits.append(a, sha);
    return commits.items;
}

/// `text` as one word of the shell that runs a rebase's `exec`, in single quotes.
fn quoted(a: Allocator, text: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.append(a, '\'');
    for (text) |c| if (c == '\'') try out.appendSlice(a, "'\\''") else try out.append(a, c);
    try out.append(a, '\'');
    return out.items;
}

/// The parents and bases of the repository's branches, as its config names them.
pub fn read(work: *Work) ![]const Stacked {
    const configured = try work.run.config(&stacked_args) orelse return &.{};
    return branch_config.stackedOf(work.arena, configured);
}

/// After `from` is renamed `to`: the branches stacked on it are stacked on `to`. git moved the
/// branch's own section with it.
pub fn followRename(work: *Work, from: []const u8, to: []const u8) !void {
    if (std.mem.eql(u8, from, to)) return;
    for (try read(work)) |s| if (std.mem.eql(u8, s.parent, from)) {
        _ = try work.run.out(&.{ "config", try keyOf(work.arena, s.branch, parent_key), to });
    };
}

/// Before `branch` is deleted: the branches stacked on it are stacked on its parent, or on none,
/// each with the commit it and the branch deleted last shared as its base, which keeps the
/// commits it has of the branch deleted out of a restack.
pub fn beforeDelete(work: *Work, branch: []const u8) !void {
    const stacked = try read(work);
    var grandparent: ?[]const u8 = null;
    for (stacked) |s| if (std.mem.eql(u8, s.branch, branch)) {
        grandparent = s.parent;
    };
    for (stacked) |s| if (std.mem.eql(u8, s.parent, branch)) {
        const parent = grandparent orelse {
            try keep(work, s.branch, null, null);
            continue;
        };
        const shared = try work.run.exec(&.{
            "merge-base",
            try work.arena.print("refs/heads/{s}", .{branch}),
            try work.arena.print("refs/heads/{s}", .{s.branch}),
        });
        const base = if (shared.code == 0) std.mem.trim(u8, shared.stdout, " \r\n") else s.base;
        try keep(work, s.branch, parent, base);
    };
}

/// The key `name` of the section of `branch`.
fn keyOf(a: Allocator, branch: []const u8, name: []const u8) Allocator.Error![]const u8 {
    return a.print("branch.{s}.{s}", .{ branch, name });
}

/// Unsets every value of `key`; one not set is no failure, as `git config` says with exit code 5.
fn unset(r: *Run, key: []const u8) !void {
    const args = [_][]const u8{ "config", "--unset-all", key };
    const out = try r.exec(&args);
    if (out.code != 0 and out.code != 5) return r.failed(&args, out);
}
