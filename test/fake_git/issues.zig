//! The issues a repository of the fake git keeps: git-native-issuez's own repository in memory,
//! `GitSim`, which the module `gitdesk_issues` reads as the executor of `Git.Issues` reads a real
//! one through `GitProcess`, with the same function
//! (docs/adr/0286-issues-are-an-area-of-the-window.md). Its time and the ids it makes come from
//! the world's seed. The issues of a repository the fake makes are those of `writeExample`, which
//! a test against git writes into a real one too.

const std = @import("std");
const Allocator = std.mem.Allocator;
const issuez = @import("issuez");
const gitdesk_app = @import("gitdesk_app");
const gitdesk_issues = @import("gitdesk_issues");
const repo_file = @import("repository.zig");
const t = gitdesk_app.t;

const GitSim = issuez.GitSim;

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

/// The issues and milestones of `store`, as the executor of `Git.Issues` answers them, with how
/// many are not pushed to `remote`, by its name.
pub fn read(a: Allocator, store: *Store, remote: ?[]const u8) !t.Issues {
    var sim = try open(a, store);
    return gitdesk_issues.read(GitSim, a, &sim, remote);
}

/// Writes `request` as a new issue of `store`, by `who` at its time, as the executor of
/// `Git.CreateIssue` writes one through `GitProcess`, with the same function. `a` holds what the
/// store keeps, and must outlive it.
pub fn create(a: Allocator, store: *Store, request: t.NewIssue, who: t.Author) !t.CreatedIssue {
    var sim = try writer(a, store, who);
    const made = try gitdesk_issues.create(GitSim, a, &sim, request);
    try sim.commit();
    return made;
}

/// Writes the change `request` of an issue of `store`, by `who` at its time, as the executor of
/// `Git.EditIssue` does, with the same function.
pub fn edit(a: Allocator, store: *Store, request: t.IssueEdit, who: t.Author) !void {
    var sim = try writer(a, store, who);
    try gitdesk_issues.edit(GitSim, a, &sim, request);
    try sim.commit();
}

/// The library over `store`, writing as `who` at its time.
fn writer(a: Allocator, store: *Store, who: t.Author) !GitSim {
    store.identity = .{ .name = who.name, .email = who.email };
    store.clock = .{ .now = who.time, .tz_offset_minutes = @intCast(who.offset) };
    return open(a, store);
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
