//! The branches stacked on one another, as making, renaming and deleting a branch write them: the
//! parent each local branch is stacked on, and the commit it was last on its parent at, in git's
//! config as `branch.<name>.gitdeskParent` and `branch.<name>.gitdeskBase`, which the status reads
//! (`branch_config.zig`) (docs/adr/0299-a-branch-is-stacked-on-its-parent.md,
//! docs/architecture-executors.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const git = @import("git.zig");
const branch_config = @import("branch_config.zig");
const Work = @import("work.zig").Work;
const Run = git.Run;
const Stacked = branch_config.Stacked;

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
