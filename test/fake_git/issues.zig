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
/// `Git.EditIssue` does, with the same function; a close by HEAD names `head`, the sha HEAD of the
/// repository names, where it names one.
pub fn edit(a: Allocator, store: *Store, request: t.IssueEdit, who: t.Author, head: ?[]const u8) !void {
    var sim = try writer(a, store, who);
    try gitdesk_issues.edit(GitSim, a, &sim, request, head);
    try sim.commit();
}

/// Writes the workflow states of `request` to the `.gitissuez` `store` holds, and moves the issues
/// of a state renamed, by `who` at its time, as the executor of `Git.EditWorkflowStates` does, with
/// the same function: null where it wrote them, else why it wrote nothing.
pub fn editWorkflowStates(
    a: Allocator,
    store: *Store,
    request: t.WorkflowStatesEdit,
    who: t.Author,
) !?gitdesk_issues.Refusal {
    var sim = try writer(a, store, who);
    const refused = try gitdesk_issues.editWorkflowStates(GitSim, a, &sim, request);
    try sim.commit();
    return refused;
}

/// The file of the working tree git-native-issuez reads its settings and mirrors from.
pub const config_file = issuez.repo_config.file_name;

/// The text of `.gitissuez` `store` holds; null for none.
pub fn configOf(store: *const Store) ?[]const u8 {
    for (store.files) |file| if (std.mem.eql(u8, file.path, config_file)) return file.data;
    return null;
}

/// `store` holds `text` as its `.gitissuez`, or none, as the working tree the library reads it in
/// does. `a` holds it, and must outlive the store.
pub fn holdConfig(a: Allocator, store: *Store, text: ?[]const u8) !void {
    var files: std.ArrayList(Store.File) = .empty;
    for (store.files) |file| if (!std.mem.eql(u8, file.path, config_file)) try files.append(a, file);
    if (text) |held| try files.append(a, .{ .path = config_file, .data = try a.dupe(u8, held) });
    store.files = files.items;
}

/// Syncs `local`, what a repository keeps of its issues, with `remote`, what the remote it names
/// `name` keeps, as the executor of `Git.SyncIssues` syncs a real one, with the same function. For
/// the sync both are clones of one world of `GitSim`'s, the remote's at `sim:hub`, as the
/// library's own example of a sync has them; each store takes its clone back after it. `a` holds
/// what the stores keep, and must outlive them.
pub fn sync(a: Allocator, local: *Store, remote: *Store, name: []const u8) !void {
    return through(a, local, remote, name, .sync);
}

/// What a sync of `local` with `remote` that was killed after its merge leaves: the remote's
/// issues merged, and none pushed.
pub fn merge(a: Allocator, local: *Store, remote: *Store, name: []const u8) !void {
    return through(a, local, remote, name, .merge);
}

/// `local` synced with `remote`, or the remote's issues merged alone, as `sync` describes.
fn through(a: Allocator, local: *Store, remote: *Store, name: []const u8, how: enum { sync, merge }) !void {
    const own = local.clones[0];
    var config: std.ArrayList(Store.ConfigEntry) = .empty;
    try config.appendSlice(a, own.config);
    try config.append(a, .{ .key = try std.fmt.allocPrint(a, "remote.{s}.url", .{name}), .value = "sim:hub" });
    var hub = remote.clones[0];
    const hub_name = hub.name;
    hub.name = "hub";
    var mine = own;
    mine.config = config.items;
    var both: Store = local.*;
    both.clones = try a.dupe(Store.Clone, &.{ mine, hub });
    var sim = try GitSim.init(a, &both, 0);
    switch (how) {
        .sync => try gitdesk_issues.sync(GitSim, a, &sim, name, null),
        .merge => _ = try (try issuez.open(GitSim, a, &sim)).sync().merge(a, name, .{}),
    }
    try sim.commit();
    var kept = both.clones[0];
    kept.config = own.config;
    var theirs = both.clones[1];
    theirs.name = hub_name;
    local.seed = both.seed;
    local.clones = try a.dupe(Store.Clone, &.{kept});
    remote.clones = try a.dupe(Store.Clone, &.{theirs});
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
