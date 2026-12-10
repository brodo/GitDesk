//! Between git-native-issuez's issues and the machine's types: the module `gitdesk_issues`, which
//! the executors of the issues read and write a repository's issues with over `GitProcess`, and
//! the fake git over `GitSim` (docs/adr/0286-issues-are-an-area-of-the-window.md). A request of a
//! write becomes the library's spec here alone, and a sync the library's sync. It does no IO of its
//! own: the backend it is handed does.

const std = @import("std");
const Allocator = std.mem.Allocator;
const issuez = @import("issuez");
const t = @import("gitdesk_machine").types;

const Projection = issuez.projection.Projection;
const LibraryIssue = issuez.Issue;
const LibraryMilestone = issuez.milestone.Milestone;
const Mirror = issuez.repo_config.Mirror;

/// The issues and milestones of the repository `backend` reads, in the machine's types, in `arena`,
/// with how many are not pushed to `remote`, by its name; none are counted without one.
pub fn read(comptime B: type, arena: Allocator, backend: *B, remote: ?[]const u8) !t.Issues {
    const h = try issuez.open(B, arena, backend);
    const all = try h.repo.loadAll(arena);
    const milestones = try h.milestones().list(arena);
    const projection = try h.milestones().project(arena, all, .{ .milestones = milestones });
    // The mirrors of `.gitissuez`, a file of the work tree, which give the issues' forge ids; none
    // where there is no such file, or it can't be read, as `git issue` reads it.
    const config = issuez.repo_config.load(B, arena, backend) catch null;
    const mirrors = if (config) |c| c.mirrors else &.{};
    var out = try issuesOf(arena, &projection, milestones, mirrors);
    out.logins = if (config) |c| try loginsOf(arena, c, out.issues) else &.{};
    out.workflowSource = try sourceOf(B, arena, backend, config);
    // Those a merge left in conflict, and, of the remote, those it refused.
    var unmerged: Names = .empty;
    for (projection.issues) |issue| {
        if (!issue.deleted and issue.conflicts.len != 0) try unmerged.put(arena, issue.id, {});
    }
    if (remote) |name| {
        const status = try h.sync().status(arena, name);
        out.notPushed = @intCast(status.pending.len);
        for (status.quarantined) |refused| {
            if (refused.namespace == .issues and !refused.kept_local) try unmerged.put(arena, refused.id, {});
        }
    }
    out.unmerged = @intCast(unmerged.count());
    return out;
}

/// Where the workflow states the settings name come from, as git-native-issuez reads them
/// (`settings.read`): git's config, where it sets them, over `config`, the repository's
/// `.gitissuez`, over the defaults. git's config overrides the file even with a value that is
/// empty, which names the defaults; the file's names them too.
fn sourceOf(comptime B: type, arena: Allocator, backend: *B, config: ?issuez.repo_config.RepoConfig) !t.WorkflowSource {
    if (try backend.configGet(arena, issuez.settings.workflow_states_key) != null) return .gitConfig;
    const c = config orelse return .defaults;
    const set = issuez.repo_config.IssueSetting.workflow_states.current(c) orelse return .defaults;
    return if (std.mem.trim(u8, set, " \t").len != 0) .file else .defaults;
}

/// Merges the issues and milestones of `remote`, by its name, into those of the repository
/// `backend` writes to, and pushes them there, as `git issue sync` does: what both sides changed is
/// merged, and an issue the library can't merge by itself is left as it is, which `git issue`
/// resolves. `progress` hears where the sync is.
pub fn sync(
    comptime B: type,
    arena: Allocator,
    backend: *B,
    remote: []const u8,
    progress: ?issuez.sync.Progress,
) !void {
    const h = try issuez.open(B, arena, backend);
    _ = try h.sync().sync(arena, remote, .{ .progress = progress });
}

/// Writes `request` as a new issue of the repository `backend` writes to, by whom git's identity
/// names, now: `error.IdentityUnknown` where git names no one.
pub fn create(comptime B: type, arena: Allocator, backend: *B, request: t.NewIssue) !t.CreatedIssue {
    const h = try issuez.open(B, arena, backend);
    const made = try h.repo.create(arena, .{
        .title = request.title,
        .body = request.description,
        .labels = request.labels,
        .milestone = if (request.milestone) |id| issuez.MilestoneEdit.linked(id) else null,
        .parent = request.parent,
        .blocked_by = request.blockedBy,
    }, .{});
    return .{ .id = made.id };
}

/// Writes the change `request` of an issue of the repository `backend` writes to, by whom git's
/// identity names, now. `head` is the sha HEAD names, which a close by it names, where it names
/// one.
pub fn edit(comptime B: type, arena: Allocator, backend: *B, request: t.IssueEdit, head: ?[]const u8) !void {
    const h = try issuez.open(B, arena, backend);
    switch (request.change) {
        .move => |to| try move(B, arena, h.repo, request.issue, to),
        else => _ = try h.repo.update(arena, request.issue, .{ .edit = editOf(request.change, head) }, .{}),
    }
}

/// Why an edit of the workflow states is refused, before it writes anything, with the name it is
/// refused for, where one is.
pub const Refusal = struct {
    reason: Reason,
    name: []const u8 = "",

    pub const Reason = enum {
        /// A name is not one of a workflow state, or the list names none.
        invalid,
        /// A state is renamed to one the list doesn't hold.
        unlisted,
        /// A name is in the list twice, or two renames are of one state or to one.
        repeated,
        /// The repository has no working tree, whose `.gitissuez` holds them.
        no_work_tree,
        /// git's config sets them, which overrides `.gitissuez`.
        overridden,
    };

    /// Why, in words.
    pub fn text(refusal: Refusal, arena: Allocator) Allocator.Error![]const u8 {
        return switch (refusal.reason) {
            .invalid => if (refusal.name.len == 0)
                "the list names no workflow state"
            else
                std.fmt.allocPrint(arena, "{s} is not a workflow state: {s}, a letter first", .{
                    refusal.name,
                    issuez.settings.workflow_states_rule,
                }),
            .unlisted => std.fmt.allocPrint(arena, "a state is renamed to {s}, which the list doesn't hold", .{
                refusal.name,
            }),
            .repeated => std.fmt.allocPrint(arena, "{s} is named twice", .{refusal.name}),
            .no_work_tree => "the repository has no working tree, whose .gitissuez holds the workflow states",
            .overridden => "git's config sets issue.workflowStates, which overrides .gitissuez",
        };
    }
};

/// Writes the workflow states of `request` to `[issue] workflowStates` of the work tree's
/// `.gitissuez` of the repository `backend` writes to, keeping its comments and order, and unset
/// where they are the defaults, as git-native-issuez's terminal UI writes them; then moves, in one
/// batch, all or none, every issue in a state renamed to its new name. Null where it wrote them,
/// else why it wrote nothing.
///
/// The file is written first: the library takes a workflow state for an issue only where the
/// settings name it, and the new names are there once the file is. Where the batch fails after
/// it, the issues are where they were, in states only they name, which the list shows apart, and
/// the same edit again moves them.
pub fn editWorkflowStates(comptime B: type, arena: Allocator, backend: *B, request: t.WorkflowStatesEdit) !?Refusal {
    if (refusalOf(request)) |refusal| return refusal;
    if (try backend.configGet(arena, issuez.settings.workflow_states_key) != null) return .{ .reason = .overridden };
    const before = (try issuez.open(B, arena, backend)).repo.settings.workflow_states;
    const setting = issuez.repo_config.issueSettingEdit(
        arena,
        .workflow_states,
        try std.mem.join(arena, ",", request.states),
    ) catch |e| switch (e) {
        error.InvalidValue => return .{ .reason = .invalid },
        error.OutOfMemory => return error.OutOfMemory,
    };
    // Written where it changes: no file is made only to unset what it doesn't set.
    const text = try backend.repoFile(arena, issuez.repo_config.file_name) orelse "";
    if (!std.mem.eql(u8, text, try issuez.format.gitconfig.edit(arena, text, &.{setting}))) {
        issuez.repo_config.editFile(B, arena, backend, &.{setting}) catch |e| switch (e) {
            error.NoWorkTree => return .{ .reason = .no_work_tree },
            else => |other| return other,
        };
    }
    if (request.renames.len == 0) return null;

    // Opened again, the settings name the new states.
    const h = try issuez.open(B, arena, backend);
    const done = h.repo.doneStates();
    var edits: std.ArrayList(issuez.Repo(B).BatchEdit) = .empty;
    for (try h.repo.loadAll(arena)) |issue| {
        if (issue.deleted) continue;
        // An open issue that names none is in the first state the settings named.
        const current = issue.workflow orelse if (issue.state.isDone(done) or before.len == 0)
            continue
        else
            before[0];
        for (request.renames) |rename| {
            if (!std.mem.eql(u8, rename.from, current) or std.mem.eql(u8, rename.from, rename.to)) continue;
            try edits.append(arena, .{
                .ref_name = try refOf(arena, issue.id),
                .spec = .{ .workflow = .{ .set = rename.to } },
            });
            break;
        }
    }
    if (edits.items.len != 0) _ = try h.repo.editBatch(arena, edits.items, .{});
    return null;
}

/// Why `request` is refused for what it holds alone; null where it holds what it may.
fn refusalOf(request: t.WorkflowStatesEdit) ?Refusal {
    if (request.states.len == 0) return .{ .reason = .invalid };
    for (request.states, 0..) |state, i| {
        if (!issuez.format.fields.isSlug(state)) return .{ .reason = .invalid, .name = state };
        for (request.states[0..i]) |before| {
            if (std.mem.eql(u8, before, state)) return .{ .reason = .repeated, .name = state };
        }
    }
    for (request.renames, 0..) |rename, i| {
        if (!issuez.format.fields.isSlug(rename.from)) return .{ .reason = .invalid, .name = rename.from };
        // A state is renamed to one of the list.
        for (request.states) |state| {
            if (std.mem.eql(u8, state, rename.to)) break;
        } else return .{ .reason = .unlisted, .name = rename.to };
        for (request.renames[0..i]) |before| {
            if (std.mem.eql(u8, before.from, rename.from)) return .{ .reason = .repeated, .name = rename.from };
            if (std.mem.eql(u8, before.to, rename.to)) return .{ .reason = .repeated, .name = rename.to };
        }
    }
    return null;
}

/// Moves the issue of `id` as `to` says, in one write, all or none, as git-native-issuez's board
/// writes a card dropped in a column: closed where it goes to done work, and open again where it
/// leaves it; its workflow state where it changes; its key, and the keys of those above it that
/// have none. Before or after another issue, the order is that issue's column's
/// (`Repo.reorderBeside`); last, after every other issue of the column it goes to.
fn move(comptime B: type, arena: Allocator, repo: issuez.Repo(B), id: []const u8, to: t.IssueMove) !void {
    const all = try repo.loadAll(arena);
    const moved = for (all) |issue| {
        if (!issue.deleted and std.mem.eql(u8, issue.id, id)) break issue;
    } else return error.IssueDisappeared;
    const columns: Columns = .{ .done = repo.doneStates(), .workflow = repo.settings.workflow_states };
    var spec: issuez.EditSpec = .{};
    const done = moved.state.isDone(columns.done);
    switch (to.to) {
        .done => if (!done) {
            spec.state = .closed;
        },
        .workflow => |name| {
            if (done) spec.state = .open;
            // A done issue keeps the state it had for when it is open again.
            const current = if (done) moved.workflow orelse "" else columns.workflowOf(moved);
            if (!std.mem.eql(u8, current, name)) spec.workflow = .{ .set = name };
        },
    }
    const ref = try refOf(arena, id);
    switch (to.place) {
        .before, .after => |anchor| _ = try repo.reorderBeside(
            arena,
            ref,
            spec,
            try refOf(arena, anchor),
            to.place == .after,
            .{},
        ),
        .last => {
            const Placed = issuez.Repo(B).Reorder.Placed;
            var others: std.ArrayList(LibraryIssue) = .empty;
            for (all) |issue| {
                if (issue.deleted or std.mem.eql(u8, issue.id, id) or !columns.holds(to.to, issue)) continue;
                try others.append(arena, issue);
            }
            std.mem.sort(LibraryIssue, others.items, {}, rankLess);
            const column = try arena.alloc(Placed, others.items.len);
            for (column, others.items) |*placed, issue| {
                placed.* = .{ .ref_name = try refOf(arena, issue.id), .rank = issue.rank, .expect = issue.tip };
            }
            _ = try repo.reorder(arena, .{ .ref_name = ref, .spec = spec, .column = column, .at = column.len }, .{});
        },
    }
}

/// What tells the columns of the issues apart, as git-native-issuez's board does: the states that
/// are done besides `closed`, and the workflow states of git's config.
const Columns = struct {
    done: []const []const u8,
    workflow: []const []const u8,

    /// The workflow state of `issue`, which is open: its own, else the first of git's config.
    fn workflowOf(columns: Columns, issue: LibraryIssue) []const u8 {
        return issue.workflow orelse if (columns.workflow.len != 0) columns.workflow[0] else "";
    }

    /// Whether `issue` is in `column`.
    fn holds(columns: Columns, column: t.IssueColumn, issue: LibraryIssue) bool {
        const done = issue.state.isDone(columns.done);
        return switch (column) {
            .done => done,
            .workflow => |name| !done and std.mem.eql(u8, columns.workflowOf(issue), name),
        };
    }
};

/// The order of `git issue ls --sort rank` (`Issue.rank`).
fn rankLess(_: void, a: LibraryIssue, b: LibraryIssue) bool {
    return issuez.order.compare(.of(a), .of(b)) == .lt;
}

/// The ref of the issue of `id`.
fn refOf(arena: Allocator, id: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "{s}{s}", .{ issuez.engine.issue_ref_prefix, id });
}

/// The library's edit of `change`, which is no move.
fn editOf(change: t.IssueChange, head: ?[]const u8) issuez.EditSpec {
    return switch (change) {
        .title => |title| .{ .title = title },
        .description => |edit_of| .{ .description = edit_of.text, .expect_edits = edit_of.edits },
        .labels => |labels| .{ .add_labels = labels.add, .remove_labels = labels.remove },
        .milestone => |milestone| .{ .milestone = if (milestone.id) |id|
            issuez.MilestoneEdit.linked(id)
        else
            .{ .link = .none } },
        .parent => |parent| .{ .parent = if (parent.id) |id| .{ .set = id } else .clear },
        .blockedBy => |blockers| .{ .add_blocked_by = blockers.add, .remove_blocked_by = blockers.remove },
        .comment => |text| .{ .comment = text },
        .state => |state| .{ .state = switch (state) {
            .open => .open,
            .closed => .closed,
        } },
        .closedByHead => .{ .state = .closed, .fixed_by = head },
        .move => unreachable,
    };
}

/// What `projection` holds of the issues that are not deleted, and of `milestones`, in the machine's
/// types, with the issues' ids on the forges of `mirrors`.
fn issuesOf(
    arena: Allocator,
    projection: *const Projection,
    milestones: []const LibraryMilestone,
    mirrors: []const Mirror,
) !t.Issues {
    const all = projection.issues;
    var kept: std.ArrayList(u32) = .empty;
    for (all, 0..) |issue, i| if (!issue.deleted) try kept.append(arena, @intCast(i));
    std.mem.sort(u32, kept.items, all, newestFirst);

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
            .shortId = issuez.shortId(issue.id),
            .forgeIds = try forgeIdsOf(arena, mirrors, issue.provider_ids),
            .number = issuez.forge_ids.numberOnDefault(mirrors, issue.provider_ids),
            .providerIds = issue.provider_ids,
            .title = issue.title,
            .state = if (projection.isDone(i)) .closed else .open,
            .labels = own,
            .milestone = projection.milestone[i],
            .parent = parentOf(projection, i),
            .blockedBy = blockers.items,
            .workflow = if (projection.workflow(i)) |state| @intCast(states.getIndex(state).?) else null,
            .rank = issue.rank,
            .author = authorOf(issue.author),
            .assignees = try assigneesOf(arena, issue),
            .description = issue.description,
            .descriptionEdits = editsOf(issue.description_history),
            .comments = try commentsOf(arena, issue),
            .fixedBy = fixedByOf(issue),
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
        .configuredStates = @intCast(configured),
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

/// The order `git issue ls` lists issues in by default (`query.Order`): the newest made first, and
/// by id where two were made in the same second. `a` and `b` are places in `all`.
fn newestFirst(all: []const LibraryIssue, a: u32, b: u32) bool {
    if (all[a].created != all[b].created) return all[a].created > all[b].created;
    return std.mem.lessThan(u8, all[a].id, all[b].id);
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

/// The ids on the forges of `mirrors` an issue with `provider_ids` has, as the library finds them.
fn forgeIdsOf(arena: Allocator, mirrors: []const Mirror, provider_ids: []const []const u8) ![]const t.ForgeId {
    const found = try issuez.forge_ids.of(arena, mirrors, provider_ids);
    const out = try arena.alloc(t.ForgeId, found.len);
    for (out, found) |*id, f| id.* = .{ .mirror = f.mirror, .label = f.label, .number = f.number };
    return out;
}

/// The commit `issue` was closed with, as its field `Fixed-By` names it, without the white space
/// around it; null for none, and for one that is empty.
fn fixedByOf(issue: LibraryIssue) ?[]const u8 {
    const named = std.mem.trim(u8, issue.field("Fixed-By") orelse return null, " \t\r\n");
    return if (named.len == 0) null else named;
}

/// How many of `revisions` are edits, as the library counts them for `expect_edits`.
fn editsOf(revisions: []const issuez.model.issue.Revision) u32 {
    var edits: u32 = 0;
    for (revisions) |r| edits += @intFromBool(r.kind == .edit);
    return edits;
}

fn authorOf(who: issuez.Signature) t.Author {
    return .{ .name = who.name, .email = who.email, .time = who.time, .offset = who.tz_offset_minutes };
}

/// The e-mail addresses of the people `issue` is assigned to, in their order.
fn assigneesOf(arena: Allocator, issue: LibraryIssue) ![]const []const u8 {
    const out = try arena.alloc([]const u8, issue.assignees.len);
    for (out, issue.assignees) |*email, assignee| email.* = assignee.email;
    return out;
}

/// The logins on the default mirror's forge of `config` of the people `issues` name, each e-mail
/// once whatever its case, as git-native-issuez's mirror finds a person's login there: their
/// `[person]`'s, else the one the forge's noreply address names. None without a default mirror.
fn loginsOf(arena: Allocator, config: issuez.repo_config.RepoConfig, issues: []const t.Issue) ![]const t.Login {
    const default = config.defaultMirror() orelse return &.{};
    const forge = default.repository() catch null;
    var emails: std.ArrayList([]const u8) = .empty;
    for (issues) |issue| {
        try emails.append(arena, issue.author.email);
        for (issue.comments) |comment| try emails.append(arena, comment.author.email);
        try emails.appendSlice(arena, issue.assignees);
    }
    var seen: Names = .empty;
    var out: std.ArrayList(t.Login) = .empty;
    for (emails.items) |email| {
        if ((try seen.getOrPut(arena, try std.ascii.allocLowerString(arena, email))).found_existing) continue;
        const by_person = if (config.personByEmail(email)) |person| person.loginOn(default.name) else null;
        const login = by_person orelse
            if (forge) |r| issuez.mirror.exporter.noreplyLogin(r, email) else null;
        if (login) |l| try out.append(arena, .{ .email = email, .login = l });
    }
    return out.items;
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
