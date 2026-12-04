//! The executor of the issues a repository keeps under `refs/issues/`: git-native-issuez's module
//! `issuez` reads them, over `GitProcess`, which runs the git of the settings with the environment
//! of the working tree of the call's subject and stops once the call is told to
//! (docs/adr/0286-issues-are-an-area-of-the-window.md). What it read is answered in the machine's
//! types, and nothing of the library's leaves this file.

const std = @import("std");
const Allocator = std.mem.Allocator;
const issuez = @import("issuez");
const shared = @import("shared.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

const GitProcess = issuez.GitProcess;
const Projection = issuez.projection.Projection;
const LibraryIssue = issuez.Issue;
const LibraryMilestone = issuez.milestone.Milestone;

/// The issues and milestones of the repository of the call's subject (`t.Issues`).
pub fn read(work: *Work) !t.Issues {
    try work.inSubject();
    const tree = work.repository.?;
    var git = GitProcess.open(work.io, work.x.git.gpa, .{
        .path = tree,
        .environ_map = work.run.env.?,
        .git = work.x.git.program,
        .cancel = &work.job.cancelled,
    }) catch |e| return failed(work, e, "");
    defer git.close();
    // Open checks the flag and keeps it not: each request of git after it does.
    git.cancel = &work.job.cancelled;
    return readOpen(work.arena, &git) catch |e| failed(work, e, git.lastStderr());
}

fn readOpen(arena: Allocator, git: *GitProcess) !t.Issues {
    const h = try issuez.open(GitProcess, arena, git);
    const all = try h.repo.loadAll(arena);
    const milestones = try h.milestones().list(arena);
    const projection = try h.milestones().project(arena, all, .{ .milestones = milestones });
    return issuesOf(arena, &projection, milestones);
}

/// The error of the work a failure of the library is: one of git, which `Work.failure` makes the
/// machine's by what is there after it, or one the library words.
fn failed(work: *Work, e: anyerror, said: []const u8) anyerror {
    const r = &work.run;
    switch (e) {
        error.OutOfMemory, error.Canceled => return e,
        error.GitSpawnFailed => {
            r.cause = try work.arena.print("git was not found at {s}", .{work.x.git.program});
            r.git_failed = false;
            return error.GitNotFound;
        },
        error.GitFailed => if (said.len != 0) {
            r.cause = try work.arena.dupe(u8, std.mem.trim(u8, said, " \t\r\n"));
            r.git_failed = true;
            return error.GitFailed;
        },
        else => {},
    }
    const why = issuez.errors.describe(e) orelse return e;
    return r.fail("the issues of {s} can't be read: {s}", .{ work.repository.?, why });
}

/// What `projection` holds of the issues that are not deleted, and of `milestones`, in the machine's
/// types.
fn issuesOf(arena: Allocator, projection: *const Projection, milestones: []const LibraryMilestone) !t.Issues {
    const all = projection.issues;
    var kept: std.ArrayList(u32) = .empty;
    for (all, 0..) |issue, i| if (!issue.deleted) try kept.append(arena, @intCast(i));

    var named: Names = .empty;
    for (kept.items) |i| for (all[i].labels) |label| try named.put(arena, label, {});
    std.mem.sort([]const u8, named.keys(), {}, lessThan);
    const labels = try placesOf(arena, named.keys());

    // The states git's config names, else the library's, then those only an issue names.
    named = .empty;
    for (projection.options.workflow) |state| try named.put(arena, state, {});
    const configured = named.count();
    for (kept.items) |i| if (projection.workflow(i)) |state| try named.put(arena, state, {});
    std.mem.sort([]const u8, named.keys()[configured..], {}, lessThan);
    const states = try placesOf(arena, named.keys());

    const issues = try arena.alloc(t.Issue, kept.items.len);
    for (issues, kept.items) |*out, i| {
        const issue = all[i];
        const own = try arena.alloc(u32, issue.labels.len);
        for (own, issue.labels) |*place, label| place.* = @intCast(labels.getIndex(label).?);
        std.mem.sort(u32, own, {}, std.sort.asc(u32));
        var blockers: std.ArrayList([]const u8) = .empty;
        for (projection.blockers[i]) |b| if (!all[b].deleted) try blockers.append(arena, all[b].id);
        out.* = .{
            .id = issue.id,
            .title = issue.title,
            .state = if (projection.isDone(i)) .closed else .open,
            .labels = own,
            .milestone = projection.milestone[i],
            .parent = parentOf(projection, i),
            .blockedBy = blockers.items,
            .workflow = if (projection.workflow(i)) |state| @intCast(states.getIndex(state).?) else null,
            .author = authorOf(issue.author),
            .description = issue.description,
            .comments = try commentsOf(arena, issue),
        };
    }

    const sorted = try arena.dupe(LibraryMilestone, milestones);
    std.mem.sort(LibraryMilestone, sorted, {}, milestoneLess);
    const out_milestones = try arena.alloc(t.Milestone, sorted.len);
    for (out_milestones, sorted) |*out, m| {
        const progress = try projection.milestoneProgress(arena, m.id);
        out.* = .{
            .id = m.id,
            .name = m.name,
            .status = switch (m.status) {
                .open => .open,
                .completed => .completed,
                .retired => .retired,
            },
            .done = progress.closed,
            .total = progress.total,
        };
    }
    return .{
        .issues = issues,
        .milestones = out_milestones,
        .labels = labels.keys(),
        .workflowStates = states.keys(),
    };
}

/// Names, each once, by their places.
const Names = std.StringArrayHashMapUnmanaged(void);

/// Each of `names` by its place in them.
fn placesOf(arena: Allocator, names: []const []const u8) Allocator.Error!Names {
    var places: Names = .empty;
    for (names) |name| try places.put(arena, name, {});
    return places;
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

/// By name, and by id where two have the same.
fn milestoneLess(_: void, a: LibraryMilestone, b: LibraryMilestone) bool {
    return switch (std.mem.order(u8, a.name, b.name)) {
        .lt => true,
        .gt => false,
        .eq => std.mem.lessThan(u8, a.id, b.id),
    };
}

/// The id of the parent the projection found for issue `i`: one that is there, makes no cycle and
/// is not deleted.
fn parentOf(projection: *const Projection, i: u32) ?[]const u8 {
    const p = projection.parent[i];
    if (p >= projection.issues.len) return null;
    const parent = projection.issues[p];
    return if (parent.deleted) null else parent.id;
}

fn authorOf(who: issuez.Signature) t.Author {
    return .{ .name = who.name, .email = who.email, .time = who.time, .offset = who.tz_offset_minutes };
}

/// What was written on `issue`, oldest first: no change of a field or of the state alone, no merge
/// and no comment deleted.
fn commentsOf(arena: Allocator, issue: LibraryIssue) ![]const t.IssueComment {
    var out: std.ArrayList(t.IssueComment) = .empty;
    for (issue.comments) |c| {
        if (c.kind != .comment or c.deleted or c.is_merge) continue;
        try out.append(arena, .{ .author = authorOf(c.author), .text = try commentText(arena, c) });
    }
    return out.items;
}

/// A comment as it was written: its first paragraph, then the rest without git's trailers, as
/// git-native-issuez's own front end shows it.
fn commentText(arena: Allocator, c: issuez.model.issue.Comment) ![]const u8 {
    const rest = try std.mem.join(arena, "\n", c.body);
    if (std.mem.trim(u8, rest, " \n").len == 0) return c.head;
    return std.mem.trimEnd(u8, try std.mem.concat(arena, u8, &.{ c.head, "\n\n", rest }), "\n");
}
