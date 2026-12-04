//! The issues a repository of the fake git keeps: git-native-issuez's own repository in memory,
//! `GitSim`, under the library's `Repo`, which reads them as the executor of `Git.Issues` reads
//! a real one through `GitProcess` (docs/adr/0286-issues-are-an-area-of-the-window.md). Its time
//! and the ids it makes come from the world's seed. The issues of a repository the fake makes are
//! those of `writeExample`, which a test against git writes into a real one too.

const std = @import("std");
const Allocator = std.mem.Allocator;
const issuez = @import("issuez");
const gitdesk_app = @import("gitdesk_app");
const repo_file = @import("repository.zig");
const t = gitdesk_app.t;

const GitSim = issuez.GitSim;
const Projection = issuez.projection.Projection;
const LibraryIssue = issuez.Issue;
const LibraryMilestone = issuez.milestone.Milestone;

/// What a repository keeps of its issues: the one clone of a world of `GitSim`'s.
pub const Store = GitSim.World;

/// A repository with no issue, whose new ones are made when Ada wrote her commits, by her, with
/// ids drawn from `seed`.
pub fn empty(a: Allocator, seed: u64) !*Store {
    const store = try a.create(Store);
    store.* = .{
        .seed = seed,
        .clock = .{ .now = repo_file.author.time, .tz_offset_minutes = repo_file.author.offset },
        .identity = .{ .name = repo_file.author.name, .email = repo_file.author.email },
        .clones = try a.dupe(Store.Clone, &.{.{ .name = "repository" }}),
    };
    return store;
}

/// The library over `store`, whose writes `GitSim.commit` keeps, in `a`, which must outlive them.
pub fn open(a: Allocator, store: *Store) !GitSim {
    return GitSim.init(a, store, 0);
}

/// The issues and milestones of `store`, as the executor of `Git.Issues` answers them.
pub fn read(a: Allocator, store: *Store) !t.Issues {
    var sim = try open(a, store);
    const h = try issuez.open(GitSim, a, &sim);
    const all = try h.repo.loadAll(a);
    const milestones = try h.milestones().list(a);
    const projection = try h.milestones().project(a, all, .{ .milestones = milestones });
    return issuesOf(a, &projection, milestones);
}

// ---- the issues of a repository the fake makes ----

/// The ids `writeExample` gives its issues.
pub const example_ids = [_][]const u8{
    "a0000000-0000-4000-8000-000000000001",
    "a0000000-0000-4000-8000-000000000002",
    "a0000000-0000-4000-8000-000000000003",
    "a0000000-0000-4000-8000-000000000004",
    "a0000000-0000-4000-8000-000000000005",
};

/// Writes, through the library over `backend`, two milestones and five issues of each kind
/// `Git.Issues` tells apart: with labels, a milestone and a comment; a sub-issue blocked by a
/// closed one; one in a workflow state git's config names no longer; and one done in a state of
/// its own. Each is written by Ada or Grace at the time of the commits of theirs, so that a
/// repository of the fake and one of git read the same, but for the ids of the milestones.
pub fn writeExample(comptime B: type, a: Allocator, backend: *B) !void {
    const h = try issuez.open(B, a, backend);
    const repo = h.repo;
    const catalog = h.milestones();
    const ada = signature(repo_file.author);
    const grace = signature(repo_file.other_author);
    const next = try catalog.create(a, .{ .name = "1.0", .author = ada }, .{});
    _ = try catalog.create(a, .{ .name = "0.9", .author = ada, .status = .completed }, .{});
    const ids = example_ids;
    _ = try repo.create(a, .{
        .id = ids[2],
        .title = "The library reads the issues",
        .author = ada,
    }, .{});
    _ = try repo.setState(a, ids[2], .{ .state = .closed, .author = ada }, .{});
    _ = try repo.create(a, .{
        .id = ids[0],
        .title = "The list shows every issue",
        .body = "Each row is an issue.\n\nA sub-issue is a row under its parent.",
        .labels = &.{ "ui", "bug" },
        .milestone = .{ .link = .{ .id = next.id } },
        .workflow = "in-progress",
        .author = ada,
    }, .{});
    const seen = "Seen in the second window too.\n\nAnd in the first.";
    _ = try repo.comment(a, ids[0], .{ .text = seen, .author = grace }, .{});
    _ = try repo.create(a, .{
        .id = ids[1],
        .title = "Rows nest under their parents",
        .labels = &.{"ui"},
        .parent = ids[0],
        .blocked_by = &.{ids[2]},
        .author = grace,
    }, .{});
    _ = try repo.create(a, .{
        .id = ids[3],
        .title = "A milestone shows its progress",
        .milestone = .{ .link = .{ .id = next.id } },
        .workflow = "review",
        .author = grace,
    }, .{});
    _ = try repo.create(a, .{ .id = ids[4], .title = "Issues sync by themselves", .author = ada }, .{});
    _ = try repo.setState(a, ids[4], .{ .state = .{ .other = "wontfix" }, .author = ada }, .{});
    // git's config names the states without the one an issue is in.
    try backend.configAdd("issue.workflowStates", "backlog,ready,in-progress");
}

fn signature(who: t.Author) issuez.Signature {
    return .{ .name = who.name, .email = who.email, .time = who.time, .tz_offset_minutes = who.offset };
}

// ---- what the executor answers of them, as src/exec/issues.zig makes it ----

fn issuesOf(a: Allocator, projection: *const Projection, milestones: []const LibraryMilestone) !t.Issues {
    const all = projection.issues;
    var kept: std.ArrayList(u32) = .empty;
    for (all, 0..) |issue, i| if (!issue.deleted) try kept.append(a, @intCast(i));

    var labels: std.ArrayList([]const u8) = .empty;
    for (kept.items) |i| for (all[i].labels) |label| if (placeOf(labels.items, label) == null) {
        try labels.append(a, label);
    };
    std.mem.sort([]const u8, labels.items, {}, lessThan);

    var states: std.ArrayList([]const u8) = .empty;
    for (projection.options.workflow) |state| if (placeOf(states.items, state) == null) try states.append(a, state);
    const configured = states.items.len;
    for (kept.items) |i| if (projection.workflow(i)) |state| if (placeOf(states.items, state) == null) {
        try states.append(a, state);
    };
    std.mem.sort([]const u8, states.items[configured..], {}, lessThan);

    const issues = try a.alloc(t.Issue, kept.items.len);
    for (issues, kept.items) |*out, i| {
        const issue = all[i];
        const own = try a.alloc(u32, issue.labels.len);
        for (own, issue.labels) |*place, label| place.* = placeOf(labels.items, label).?;
        std.mem.sort(u32, own, {}, std.sort.asc(u32));
        var blockers: std.ArrayList([]const u8) = .empty;
        for (projection.blockers[i]) |b| if (!all[b].deleted) try blockers.append(a, all[b].id);
        var comments: std.ArrayList(t.IssueComment) = .empty;
        for (issue.comments) |c| if (c.kind == .comment and !c.deleted and !c.is_merge) {
            const rest = try std.mem.join(a, "\n", c.body);
            const text = if (std.mem.trim(u8, rest, " \n").len == 0)
                c.head
            else
                std.mem.trimEnd(u8, try std.mem.concat(a, u8, &.{ c.head, "\n\n", rest }), "\n");
            try comments.append(a, .{ .author = authorOf(c.author), .text = text });
        };
        const p = projection.parent[i];
        out.* = .{
            .id = issue.id,
            .title = issue.title,
            .state = if (projection.isDone(i)) .closed else .open,
            .labels = own,
            .milestone = projection.milestone[i],
            .parent = if (p < all.len and !all[p].deleted) all[p].id else null,
            .blockedBy = blockers.items,
            .workflow = if (projection.workflow(i)) |state| placeOf(states.items, state).? else null,
            .author = authorOf(issue.author),
            .description = issue.description,
            .comments = comments.items,
        };
    }

    const sorted = try a.dupe(LibraryMilestone, milestones);
    std.mem.sort(LibraryMilestone, sorted, {}, milestoneLess);
    const out_milestones = try a.alloc(t.Milestone, sorted.len);
    for (out_milestones, sorted) |*out, m| {
        const progress = try projection.milestoneProgress(a, m.id);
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
    return .{ .issues = issues, .milestones = out_milestones, .labels = labels.items, .workflowStates = states.items };
}

fn placeOf(names: []const []const u8, name: []const u8) ?u32 {
    for (names, 0..) |each, i| if (std.mem.eql(u8, each, name)) return @intCast(i);
    return null;
}

fn lessThan(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.lessThan(u8, x, y);
}

fn milestoneLess(_: void, x: LibraryMilestone, y: LibraryMilestone) bool {
    return switch (std.mem.order(u8, x.name, y.name)) {
        .lt => true,
        .gt => false,
        .eq => std.mem.lessThan(u8, x.id, y.id),
    };
}

fn authorOf(who: issuez.Signature) t.Author {
    return .{ .name = who.name, .email = who.email, .time = who.time, .offset = who.tz_offset_minutes };
}
