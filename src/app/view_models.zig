//! The view models: what each view renders, built from the model. They
//! point into the model, which stays as it is until the next message; what
//! is computed is allocated in the arena of the event.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const diffs = @import("diffs.zig");
const image_diffs = @import("image_diffs.zig");
const texts = @import("texts.zig");
const dialogs = @import("dialogs.zig");
const message = @import("message.zig");
const fuzzy = @import("fuzzy.zig");
const lfs = @import("lfs.zig");
/// The model of the window a view is shown in (`core.Window`).
const Window = core.Window;
const M = core.M;
const t = core.t;
const shipped = @import("gitdesk_machine").shipped;
const must = uim.must;

/// The view model of `view`: its own content, and the window's notice where the view draws it;
/// the error dialog's from the error it holds, `held`. A view with nothing of its own has no
/// model. The form of a view comes with the
/// event, and the calls in flight, with their progress and what each is doing, with its
/// `running`, which words the remote's button. The times it words are worded by how long before
/// the model's time, `app.shared.now`, they were
/// (docs/adr/index.md#0152).
pub fn of(
    a: Allocator,
    comptime view: M.View,
    params: M.ViewParamsOf(view),
    held: M.ErrorHeld(view),
    app: *const Window,
    running: []const core.Running,
) M.ViewModelOf(view) {
    const Model = M.ViewModelOf(view);
    if (comptime Model == void) return;
    // The cause the error dialog shows, which a notice that says the same is left out beside.
    const shown: ?[]const u8 = if (comptime view == .ErrorDialog) held.cause else null;
    var model: Model = switch (view) {
        .ErrorDialog => .{ .title = texts.errorTitle(held.op), .message = held.cause },
        // What Install Command Line Tool… did (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        .CommandLineToolInstalledDialog => installed: {
            const did = app.tool_installed.get() orelse t.ToolInstalled{ .installed = false };
            const link = if (app.shared.command_line_tool.get()) |tool| tool.link else "";
            break :installed .{
                .title = texts.toolTitle(did.installed),
                .message = texts.toolMessage(a, link, did.installed, did.linksTo),
            };
        },
        // The repository the window was opened for, by its name and its path.
        .MissingRepositoryView => missing: {
            const path = app.opened_for.get() orelse "";
            break :missing .{
                .title = texts.missingTitle(a, app.repositoryName(path)),
                .details = texts.lastSeenAt(a, path),
            };
        },
        .ChangedFileContextMenu => menu: {
            const items = lfsItems(a, app, params.path);
            break :menu .{
                .ignoreExtension = if (params.extension()) |extension| texts.ignoreExtension(a, extension) else null,
                .lfs = items.file,
                .lfsExtension = items.extension,
            };
        },
        .BranchContextMenu => .{
            .parents = parentItems(a, app, params.branch),
            .gitFlowFinish = gitFlowFinishItem(a, app, params.branch),
        },
        .RemoteContextMenu => .{ .fetch = texts.fetchRemote(a, params.remote) },
        .CommitContextMenu => .{
            .reorder = texts.reorderCommits(a, app.reorderedWith(a, params.sha).len),
            .deleteTag = texts.deleteTags(a, app.tagsOf(params.sha)),
            .deleteTags = tagItems(a, app.tagsOf(params.sha)),
            .exportTags = exportItems(a, app.tagsOf(params.sha)),
            .authorCommits = authorItem(a, app, params.sha),
        },
        // The texts the app ships (`src/shipped.zig`), each titled as the button of About that
        // opens it.
        .ReleaseNotesDialog => .{ .title = M.texts.release_notes, .text = shipped.release_notes },
        .ThirdPartyNoticesDialog => .{ .title = M.texts.third_party_notices, .text = shipped.third_party_notices },
        // The lines of the rows the gutter named, which a discard takes back
        // (docs/adr/index.md#0141); over a commit's diff, none.
        .DiffGutterContextMenu => .{
            .discardLines = if (params.sha == null)
                texts.discardLines(a, dialogs.changedLines(a, app, params.from, params.to))
            else
                null,
        },
        else => switch (Model) {
            t.ConfirmModel => dialogs.confirm(a, view, params, app),
            t.DeleteBranchModel => dialogs.deleteBranch(a, params, app),
            t.SwitchBranchModel => dialogs.switchBranch(a, params, app),
            t.FormDialogModel => dialogs.formDialog(a, view, params, app),
            t.BranchPickModel => dialogs.branchPick(a, view, params, app),
            else => content(Model, a, app, running),
        },
    };
    if (comptime @hasField(Model, "notice")) model.notice = app.noticeOf(shown);
    return model;
}

/// What a view model of the type `Model` shows of the model.
fn content(comptime Model: type, a: Allocator, app: *const Window, running: []const core.Running) Model {
    return switch (Model) {
        t.ChangesModel => changes(a, app, running),
        t.HistoryModel => history(a, app, running),
        t.RepositoryListModel => repositoryList(a, app),
        t.CompareListModel => compareList(a, app),
        t.ConflictsModel => conflicts(a, app),
        t.BranchesReviewModel => dialogs.branchesReview(a, app),
        t.AboutModel => .{ .name = texts.about_name, .version = texts.about_version },
        t.KeyboardShortcutsModel => .{ .title = M.texts.keyboard_shortcuts },
        t.StashModel => stash(a, app, running),
        t.IssuesModel => Window.issuesModel(a, app, chrome(a, app, .issues, running), running),
        t.ReflogModel => reflog(a, app, running),
        t.FilesModel => Window.filesModel(a, app, chrome(a, app, .files, running), running),
        t.NewIssueModel => Window.newIssueModel(a, app),
        t.EditColumnsModel => Window.editColumnsModel(a, app),
        t.DiffSettingsModel => diffSettings(a, app),
        t.ChangesFilterModel => changesFilter(a, app),
        t.MergeStrategyModel => mergeStrategies(a, app),
        t.CommitOptionsModel => .{ .items = commitOptionItems(a, app) },
        t.CommitTemplatesModel => .{ .items = commitTemplateItems(a, app) },
        t.RemoteMenuModel => menu: {
            const fetch, const force_push = texts.remoteMenu(a, remoteName(app));
            break :menu .{ .fetch = fetch, .forcePush = force_push };
        },
        else => .{},
    };
}

/// The conflicts dialog, a conflicted file that both sides have with the button that opens it in
/// the merge tool the settings name, where they name one (docs/decisions.md).
fn conflicts(a: Allocator, app: *const Window) t.ConflictsModel {
    var model = texts.conflictsDialog(a, app.st());
    if (app.shared.settings.mergeTool == null) return model;
    const rows = must(a.dupe(t.ConflictedFile, model.conflicts));
    for (rows) |*row| {
        const conflict = app.conflictOf(row.path) orelse continue;
        if (conflict.mergeable()) row.openInMergeTool = M.texts.open_in_merge_tool_ellipsis;
    }
    model.conflicts = rows;
    return model;
}

/// What frames the main view of the area `shown`: its sidebar, the toolbar and the items of the
/// Branch menu that name a branch, the same for each of the three but for the sidebar's row
/// selected (docs/adr/index.md#0096).
fn chrome(a: Allocator, app: *const Window, shown: t.Area, running: []const core.Running) t.Chrome {
    return .{
        .sidebar = sidebar(a, app, shown),
        .repository = repositoryButton(app),
        .remote = remoteButton(a, app, running),
        .updateFromDefault = texts.updateFrom(a, app.st().defaultBranch),
        .checkoutSelected = texts.checkOut(a, shownName(a, app)),
        .parentBranches = if (app.st().tip == .branch) parentItems(a, app, app.st().branch) else &.{},
        .gitFlowFinish = if (app.st().tip == .branch) gitFlowFinishItem(a, app, app.st().branch) else null,
        .remotes = remoteNames(a, app),
    };
}

/// The items of Repository › Remotes: the remotes' names, in the status's order.
fn remoteNames(a: Allocator, app: *const Window) []const []const u8 {
    const remotes = app.st().remotes;
    const names = must(a.alloc([]const u8, remotes.len));
    for (remotes, names) |remote, *name| name.* = remote.name;
    return names;
}

/// The item that finishes `branch` as git-flow does, which names it by its kind and its name after
/// the prefix: "Finish Feature “login”…"; null for a branch of no kind
/// (docs/adr/0300-branches-follow-a-workflow.md).
fn gitFlowFinishItem(a: Allocator, app: *const Window, branch: []const u8) ?[]const u8 {
    const flow = app.st().gitFlow orelse return null;
    const kind = flow.kindOf(branch) orelse return null;
    return texts.finishGitFlowItem(a, kind, branch[flow.prefixes.of(kind).len..]);
}

/// The items of the submenu Parent Branch of `branch`: None, then each other local branch it can
/// be stacked on, in git's order, the parent it is on checked
/// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
fn parentItems(a: Allocator, app: *const Window, branch: []const u8) []const t.BranchParentItem {
    if (!forms.contains(app.st().branches, branch)) return &.{};
    const parent = app.parentOf(branch);
    var items: std.ArrayList(t.BranchParentItem) = .empty;
    must(items.append(a, .{ .branch = branch, .title = M.texts.none, .checked = parent == null }));
    for (app.st().branches) |name| if (app.canStackOn(branch, name)) must(items.append(a, .{
        .branch = branch,
        .parent = name,
        .title = name,
        .checked = if (parent) |p| core.eql(p, name) else false,
    }));
    return items.items;
}

/// The remote's button of the toolbar, which a main view's `Chrome` carries
/// (docs/adr/index.md#0096), which says as of
/// the model's time when the repository was last fetched.
fn remoteButton(a: Allocator, app: *const Window, running: []const core.Running) t.RemoteButton {
    const s = app.st();
    const action = app.remoteAction();
    const busy = app.remoteCall(running);
    return .{
        .action = action,
        .busy = busy != null,
        .title = texts.remoteButton(a, action, busy, fetchedRemote(running) orelse remoteName(app)),
        .fetched = if (s.remote) texts.lastFetched(a, s.lastFetched, app.shared.now, app.shared.utc_offset) else null,
        .badge = texts.remoteBadge(a, s.ahead + s.unpushedTags, s.behind),
        .help = texts.remoteHelp(a, action, busy != null, .{
            .commits = s.ahead,
            .tags = s.unpushedTags,
        }, s.behind, remoteName(app)),
        .hasMenu = s.remote,
    };
}

/// The rows of the sidebar, which a main view's `Chrome` carries, `shown` the area of that view:
/// Changes, with the count of the changed files, and History while a repository is open,
/// Stashed Changes while the current branch has a stash
/// (docs/adr/index.md#0213), and Issues, with the count of the open ones once they were read,
/// and the open milestones under them (docs/adr/0286-issues-are-an-area-of-the-window.md), and the
/// Reflog: the Issues, the milestones and the Reflog each while View shows it, and which of them
/// it shows (docs/decisions.md); then the local branches pinned, the others, the
/// worktrees (docs/adr/index.md#0225) and the submodules (docs/decisions.md). The row selected is the area
/// shown, or of the history the branch it shows, or of the issues the milestone they show, never
/// two of them (docs/adr/index.md#0215).
fn sidebar(a: Allocator, app: *const Window, shown: t.Area) t.Sidebar {
    var rows = sidebarRows(a, app, shown);
    rows.rowsKey = sidebarKey(rows);
    return rows;
}

/// What the rows of `sidebar` are, as a number (`t.Sidebar.rowsKey`): all of it but its key and
/// which area is selected. Rows that are the same have the same number; different rows have the
/// same number only by a collision of a 64-bit hash.
fn sidebarKey(rows: t.Sidebar) u64 {
    var h: std.hash.Wyhash = .init(0);
    uim.typed.hash(&h, rows.areas.len);
    for (rows.areas) |item| uim.typed.hash(&h, .{ item.area, item.badge });
    uim.typed.hash(&h, .{ rows.repository, rows.pinnedBranches, rows.branches, rows.remoteBranches, rows.worktrees });
    uim.typed.hash(&h, rows.submodules);
    uim.typed.hash(&h, rows.milestones.len);
    for (rows.milestones) |item| uim.typed.hash(&h, .{ item.id, item.name, item.done, item.total });
    for (rows.sections) |item| uim.typed.hash(&h, .{ item.section, item.shown });
    return h.final();
}

/// The rows of `sidebar`, without their key.
fn sidebarRows(a: Allocator, app: *const Window, shown: t.Area) t.Sidebar {
    if (app.workTree() == null) return .{ .areas = &.{}, .rowsKey = undefined };
    const s = app.st();
    const branch_shown: ?core.BranchOf = if (shown == .history) app.shownBranch() else null;
    // A milestone shown while View hides the milestones has no row: the Issues' is selected.
    const milestones_listed = app.shared.shows(.issues) and app.shared.shows(.milestones);
    const milestone_shown = milestones_listed and shown == .issues and app.shownMilestone() != null;
    var areas: std.ArrayList(t.AreaItem) = .empty;
    for (std.enums.values(t.Area)) |area| {
        if (area == .stash and !s.stash) continue;
        if (area == .issues and !app.shared.shows(.issues)) continue;
        if (area == .reflog and !app.shared.shows(.reflog)) continue;
        must(areas.append(a, .{
            .area = area,
            .selected = area == shown and branch_shown == null and !milestone_shown,
            .badge = switch (area) {
                .changes => texts.areaBadge(a, s.changes.len),
                .issues => texts.areaBadge(a, app.openIssues()),
                .history, .stash, .reflog, .files => null,
            },
        }));
    }
    // The worktrees, while the repository has more than the one it was opened in (ADR 0225).
    const more = s.worktrees.len > 1;
    const values = std.enums.values(t.SidebarSection);
    const sections = must(a.alloc(t.SidebarSectionItem, values.len));
    for (sections, values) |*item, section| item.* = .{ .section = section, .shown = app.shared.shows(section) };
    return .{
        .areas = areas.items,
        .repository = app.current.get(),
        .pinnedBranches = pinnedRows(a, app, branch_shown),
        .branches = branchTree(a, app, branch_shown),
        .remoteBranches = remoteTree(a, app, branch_shown),
        .worktrees = if (more) worktrees(a, app) orelse &.{} else &.{},
        .submodules = submodules(a, app),
        .milestones = if (milestones_listed) Window.milestoneItems(a, app, shown == .issues) else &.{},
        .sections = sections,
        .rowsKey = undefined,
    };
}

/// The local branches as rows of a tree, in the order of their full refs, byte by byte: a name is
/// split at each `/` into folders, each a row before what it holds, where its first branch would
/// be. A branch pinned is in the group Pinned instead (`pinnedRows`), and a folder that would hold
/// only such branches is not a row. `selected` is the branch the history shows.
fn branchTree(a: Allocator, app: *const Window, selected: ?core.BranchOf) []const t.BranchRow {
    const s = app.st();
    const pinned = app.pinnedBranches();
    var names: std.ArrayList([]const u8) = .empty;
    for (s.branches) |name| if (!forms.contains(pinned, name)) must(names.append(a, name));
    std.mem.sort([]const u8, names.items, {}, byBytes);
    var rows: std.ArrayList(t.BranchRow) = .empty;
    var open: std.ArrayList(u32) = .empty;
    for (names.items) |name| {
        const parent, const title = placeInTree(a, &rows, &open, local_prefix, null, name);
        must(rows.append(a, localRow(a, app, name, title, parent, selected)));
    }
    return rows.items;
}

/// The local branches pinned to the top of the sidebar, those the repository has, flat, each titled
/// by its whole name, in the order of their names
/// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
fn pinnedRows(a: Allocator, app: *const Window, selected: ?core.BranchOf) []const t.BranchRow {
    const s = app.st();
    var names: std.ArrayList([]const u8) = .empty;
    for (app.pinnedBranches()) |name| if (forms.contains(s.branches, name)) must(names.append(a, name));
    std.mem.sort([]const u8, names.items, {}, byBytes);
    const rows = must(a.alloc(t.BranchRow, names.items.len));
    for (rows, names.items) |*row, name| row.* = localRow(a, app, name, name, null, selected);
    return rows;
}

/// What names a local branch's row before its name: its full ref is `refs/heads/<name>`.
const local_prefix = "refs/heads/";

/// The row of the local branch `name`, titled `title`, under the row `parent`, with its marks: the
/// branch checked out, the default one, one not published, one fully merged, one stale, one behind
/// its parent, one another worktree has checked out, and the one the history shows, `selected`.
fn localRow(
    a: Allocator,
    app: *const Window,
    name: []const u8,
    title: []const u8,
    parent: ?u32,
    selected: ?core.BranchOf,
) t.BranchRow {
    const s = app.st();
    const worktree: ?t.Path = if (app.otherWorktreeOf(name)) |path| .{ .path = path } else null;
    const tip = app.branchTip(name);
    return .{
        .kind = .branch,
        .id = must(a.print("{s}{s}", .{ local_prefix, name })),
        .name = title,
        .parent = parent,
        .branch = name,
        .current = core.eql(name, s.branch),
        .isDefault = core.eql(name, s.defaultBranch),
        .published = app.isPublished(name),
        .merged = if (tip) |known| known.merged else false,
        .stale = if (tip) |known| app.isStale(known) else false,
        .behindParent = if (tip) |known| known.behindParent != 0 else false,
        .worktree = if (worktree) |folder| texts.inWorktree(a, folder.name()) else null,
        .selected = if (selected) |shown| shown.remote == null and core.eql(name, shown.branch) else false,
    };
}

/// The branches of the remotes as rows of trees: a row for each remote, the status's remotes
/// without a branch known among them, titled by its whole name, then its branches split at each
/// `/` into folders, as `branchTree` splits the local ones, all following the remote's row. The
/// remotes are in the order of their refs, and so are the branches of each. A branch is marked
/// "Default" where the remote's HEAD names it, and says which local branch tracks it
/// (docs/adr/index.md#0215).
fn remoteTree(a: Allocator, app: *const Window, selected: ?core.BranchOf) []const t.BranchRow {
    var all: std.ArrayList(t.RemoteBranchInfo) = .empty;
    must(all.appendSlice(a, app.st().remoteBranches));
    // A remote without a branch known stands as one with an empty name, which no branch has.
    for (app.st().remotes) |remote| {
        const has_branch = for (app.st().remoteBranches) |known| {
            if (core.eql(known.remote, remote.name)) break true;
        } else false;
        if (!has_branch) must(all.append(a, .{ .remote = remote.name, .branch = "" }));
    }
    const known = all.items;
    std.mem.sort(t.RemoteBranchInfo, known, {}, byRef);
    var rows: std.ArrayList(t.BranchRow) = .empty;
    var open: std.ArrayList(u32) = .empty;
    var i: usize = 0;
    while (i < known.len) {
        const remote = known[i].remote;
        const prefix = must(a.print("refs/remotes/{s}/", .{remote}));
        const top: u32 = @intCast(rows.items.len);
        must(rows.append(a, .{ .kind = .remote, .id = prefix, .name = remote, .remote = remote }));
        open.clearRetainingCapacity();
        if (known[i].branch.len == 0) {
            i += 1;
            continue;
        }
        while (i < known.len and core.eql(known[i].remote, remote)) : (i += 1) {
            const branch = known[i];
            const parent, const title = placeInTree(a, &rows, &open, prefix, top, branch.branch);
            const shown = if (selected) |picked| if (picked.remote) |r| core.eql(r, remote) and
                core.eql(picked.branch, branch.branch) else false else false;
            must(rows.append(a, .{
                .kind = .branch,
                .id = must(a.print("{s}{s}", .{ prefix, branch.branch })),
                .name = title,
                .parent = parent,
                .branch = branch.branch,
                .remote = remote,
                .isDefault = branch.head,
                .trackedBy = if (branch.trackedBy) |local| texts.trackedBy(a, local) else null,
                .selected = shown,
            }));
        }
    }
    return rows.items;
}

/// Where the row of the branch `name` goes in a tree whose rows are `rows`, under the row `top`, or
/// at the top of its section for null: the folders it opens are added first, each with its id,
/// `prefix` and its part of the name with the slash after it. `open` holds the folders the last
/// row is in, by their places among the rows, outermost first; those it is in too stay open, and
/// the others close. Its parent, and its title, the last part of its name.
fn placeInTree(
    a: Allocator,
    rows: *std.ArrayList(t.BranchRow),
    open: *std.ArrayList(u32),
    prefix: []const u8,
    top: ?u32,
    name: []const u8,
) struct { ?u32, []const u8 } {
    var depth: usize = 0;
    var start: usize = 0;
    while (depth < open.items.len) : (depth += 1) {
        const folder = rows.items[open.items[depth]].name;
        const end = start + folder.len;
        if (end >= name.len or name[end] != '/' or !std.mem.eql(u8, name[start..end], folder)) break;
        start = end + 1;
    }
    open.shrinkRetainingCapacity(depth);
    while (std.mem.findScalarPos(u8, name, start, '/')) |slash| : (start = slash + 1) {
        const parent = if (open.items.len != 0) open.items[open.items.len - 1] else top;
        must(open.append(a, @intCast(rows.items.len)));
        must(rows.append(a, .{
            .kind = .folder,
            .id = must(a.print("{s}{s}", .{ prefix, name[0 .. slash + 1] })),
            .name = name[start..slash],
            .parent = parent,
        }));
    }
    return .{ if (open.items.len != 0) open.items[open.items.len - 1] else top, name[start..] };
}

fn byBytes(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.order(u8, x, y) == .lt;
}

/// The order of the full refs of two branches of remotes, byte by byte, with each remote's
/// branches together: by `<remote>/` first, then by the name.
fn byRef(_: void, x: t.RemoteBranchInfo, y: t.RemoteBranchInfo) bool {
    const remotes = orderWithSlash(x.remote, y.remote);
    if (remotes != .eq) return remotes == .lt;
    return std.mem.order(u8, x.branch, y.branch) == .lt;
}

/// The order of `x` and `y`, each with a slash after it.
fn orderWithSlash(x: []const u8, y: []const u8) std.math.Order {
    const common = @min(x.len, y.len);
    const first = std.mem.order(u8, x[0..common], y[0..common]);
    if (first != .eq or x.len == y.len) return first;
    // The shorter one has its slash where the longer one goes on.
    return if (x.len < y.len) std.math.order('/', y[common]) else std.math.order(x[common], '/');
}

/// The remote the branch's fetch, pull and push use, by its name, if the status names it.
fn remoteName(app: *const Window) ?[]const u8 {
    const s = app.st();
    return if (s.remote) s.remoteName else null;
}

/// The remote a fetch of one remote that runs fetches, by its name; null while none runs.
fn fetchedRemote(running: []const core.Running) ?[]const u8 {
    for (running) |*call| if (call.call(.@"Op.FetchRemote")) |fetch| return fetch.params.remote;
    return null;
}

/// The commits the history lists from the `from`-th up to `to`, those loaded or those of the
/// comparison's tab: each says whether it is selected, whether it is marked as not pushed, whether
/// a reorder or a squash can write it again, who wrote it how long before the model's time, and
/// its row of the graph where the history draws one.
pub fn listed(a: Allocator, app: *const Window, from: usize, to: usize) []const t.CommitInfo {
    const shown = app.listedCommits();
    const graph = app.drawsGraph();
    const start = @min(from, shown.len);
    const picked = app.selection.commits.get() orelse &.{};
    const rewritable = app.rewritableCount();
    const has_remote = app.st().remote;
    const waiting = app.tagsWaiting();
    const out = must(a.dupe(t.CommitInfo, shown[start..@max(start, @min(to, shown.len))]));
    for (out, start..) |*commit, place| {
        commit.selected = forms.contains(picked, commit.sha);
        // Without a remote, nothing is to be pushed (ADR 0147); a commit with a tag that waits for
        // the push is marked as GitHub Desktop marks it (ADR 0253).
        commit.unpushed = has_remote and (!commit.pushed or holdsAny(commit.tags, waiting));
        // A commit of a comparison is written again as the history has it; one the history hasn't
        // loaded by none.
        const index = if (app.history.comparing) app.commitIndex(commit.sha) else place;
        // Nor is a commit of a branch not checked out (ADR 0215), nor one a search found, whose
        // list is not the history a drop moves commits in.
        commit.rewritable = if (index) |i| i < rewritable and !app.showsOther() and !app.searching() else false;
        commit.byline = if (commit.author) |author| texts.byline(a, author, app.shared.now) else null;
        commit.initials = if (commit.author) |author| texts.initials(a, author.name) else null;
        commit.graph = if (graph) app.listedList().rowAt(place) else null;
    }
    return out;
}

/// What the rows `listed` makes are made of, as a number (`t.CommitList.rowsKey`): each thing it
/// reads of the model, the commits by what their lists hold (`CommitList.key`). The history's own
/// commits are in it beside those listed, as a commit of a comparison is written again as the
/// history has it. Rows made of the same have the same number; different rows have the same
/// number only by a collision of a 64-bit hash.
fn commitsKey(app: *const Window) u64 {
    var h: std.hash.Wyhash = .init(0);
    const parts = .{
        app.listedList().key,
        app.history.commits.key,
        app.history.comparing,
        app.showsOther(),
        app.drawsGraph(),
        app.selection.commits.get(),
        app.st().remote,
        app.tagsWaiting(),
        app.shared.now,
    };
    uim.typed.hash(&h, parts);
    return h.final();
}

/// Whether one of `tags` is among `waiting`.
fn holdsAny(tags: []const []const u8, waiting: []const []const u8) bool {
    for (tags) |tag| if (forms.contains(waiting, tag)) return true;
    return false;
}

/// The diff of a file of `kind` as the view of that kind shows it, or why there is none: `loading`
/// while a call of `running` reads the diff of what is selected there, and `none` while no such
/// diff is shown otherwise. Where its view offers `diff.expand`, the header of a hunk has the
/// controls of the lines hidden above it, and a row after the last hunk grows it down.
fn diffArea(
    a: Allocator,
    app: *const Window,
    kind: core.FileOf,
    none: t.DiffArea,
    running: []const core.Running,
) t.DiffArea {
    const loaded = app.shownDiffOf(kind) orelse return if (loadsSelected(app, kind, running)) .loading else none;
    const hunks = loaded.hunks;
    const file: t.Path = .{ .path = app.selection.file.get().? };
    if (loaded.content == .image) return .{ .image = image_diffs.view(a, file, loaded, app.shared.image_compare) };
    if (loaded.content == .lfs) return .{ .lfs = .{ .text = lfs.diffText(a, loaded.lfsSizes) } };
    const marks = app.marks(a, kind);
    const shown: t.DiffView = .{
        .path = file.path,
        .folder = file.folder(),
        .name = file.name(),
        .layout = app.shared.layout,
        .lines = .{
            .total = diffs.rowCount(hunks),
            .items = diffs.rows(a, hunks, 0, diffs.range, marks),
        },
        .pairs = switch (app.shared.layout) {
            .unified, .words => .{ .total = 0, .items = &.{} },
            .split => .{ .total = diffs.pairCount(hunks), .items = diffs.pairs(a, hunks, 0, diffs.range, marks) },
        },
        .words = switch (app.shared.layout) {
            .unified, .split => .{ .total = 0, .items = &.{} },
            .words => .{ .total = diffs.wordCount(hunks), .items = diffs.wordRows(a, hunks, 0, diffs.range, marks) },
        },
        .end = diffs.endRow(hunks, marks),
        .selectable = kind == .working and app.selectableDiff() != null,
        .rowsKey = diffs.rowsKey(app.selection.diff.changes, kind, marks),
    };
    return diffs.area(shown, loaded);
}

/// Whether a call of `running` reads the diff of what is selected in the view of `kind`: the
/// selected file, or the selected commits while none of their files is. What the call was made
/// for is its request, read while it waits for the diff.
fn loadsSelected(app: *const Window, kind: core.FileOf, running: []const core.Running) bool {
    const selection = &app.selection;
    const file = if (selection.file_of == kind) selection.file.get() else null;
    for (running) |*r| {
        const call = r.call(.@"Op.LoadDiff") orelse continue;
        const diff = (call.request orelse continue).of();
        const diff_of: core.FileOf = switch (diff) {
            .working => .working,
            .commit, .commits => .commit,
            .stash => .stash,
        };
        if (diff_of != kind) continue;
        const path = diff.path() orelse return kind == .commit and file == null and selection.commits.get() != null;
        if (file) |selected| if (core.eql(selected, path)) return true;
    }
    return false;
}

/// `changed` as files of the commits or of the stash, as `kind` says, the selected one marked so.
fn committedFiles(
    a: Allocator,
    app: *const Window,
    kind: core.FileOf,
    changed: []const t.ChangedFile,
) []const t.CommittedFile {
    const selection = &app.selection;
    const selected: ?[]const u8 = if (selection.file_of == kind) selection.file.get() else null;
    const out = must(a.alloc(t.CommittedFile, changed.len));
    for (out, changed) |*file, change| {
        const named: t.Path = .{ .path = change.path };
        file.* = .{
            .path = change.path,
            .folder = named.folder(),
            .name = named.name(),
            .kind = change.kind,
            .selected = if (selected) |path| core.eql(path, change.path) else false,
        };
    }
    return out;
}

/// The options of the filter of the changed files, in their order: each with its words, how many
/// changed files it holds for, counted without the filter, and whether it is on
/// (docs/adr/index.md#0153).
fn changesFilter(a: Allocator, app: *const Window) t.ChangesFilterModel {
    const options = std.enums.values(t.FilterOption);
    const choices = must(a.alloc(t.FilterChoice, options.len));
    for (choices, options) |*choice, option| {
        var count: u32 = 0;
        for (app.st().changes) |change| count += @intFromBool(app.optionHolds(option, change));
        choice.* = .{
            .option = option,
            .title = texts.filterOption(a, option, count),
            .on = app.filter.options.contains(option),
        };
    }
    return .{ .options = choices };
}

/// The options of the next commit as their menu offers them, in their order, each with its words
/// and whether it is on (docs/adr/index.md#0171).
fn commitOptionItems(a: Allocator, app: *const Window) []const t.CommitOptionItem {
    const options = std.enums.values(t.CommitOption);
    const items = must(a.alloc(t.CommitOptionItem, options.len));
    for (items, options) |*item, option| item.* = .{
        .option = option,
        .label = texts.commitOption(option),
        .on = app.commit_options.contains(option),
    };
    return items;
}

/// The commit templates the menu of the commit form offers: git's, first, while the status read
/// one, then GitDesk's in the settings' order
/// (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
fn commitTemplateItems(a: Allocator, app: *const Window) []const t.CommitTemplateItem {
    var items: std.ArrayList(t.CommitTemplateItem) = .empty;
    const gits = if (app.status.get()) |s| s.commitTemplate != null else false;
    if (gits) must(items.append(a, .{ .pick = .{ .source = .git }, .name = M.texts.gits_template }));
    for (app.shared.templates(), 0..) |template, place| must(items.append(a, .{
        .pick = .{ .source = .gitdesk, .place = @intCast(place) },
        .name = template.name,
    }));
    return items.items;
}

/// The options of the next commit that are on, in the order of their menu, and how many, in words,
/// while one is.
fn commitOptionsOn(a: Allocator, app: *const Window) t.CommitOptionsOn {
    var on: std.ArrayList(t.CommitOption) = .empty;
    for (std.enums.values(t.CommitOption)) |option| {
        if (app.commit_options.contains(option)) must(on.append(a, option));
    }
    return .{
        .options = on.items,
        .label = if (on.items.len != 0) texts.commitOptionsOn(a, on.items.len) else null,
    };
}

fn diffSettings(a: Allocator, app: *const Window) t.DiffSettingsModel {
    const layouts = std.enums.values(t.Layout);
    const choices = must(a.alloc(t.LayoutChoice, layouts.len));
    for (choices, layouts) |*choice, layout| choice.* = .{ .layout = layout, .selected = layout == app.shared.layout };
    return .{ .layouts = choices, .hideWhitespace = app.shared.hide_whitespace };
}

/// The changes view lists the files the filter shows, counts them against all, and says how the
/// next commit includes those (docs/adr/index.md#0153).
fn changes(a: Allocator, app: *const Window, running: []const core.Running) t.ChangesModel {
    const s = app.st();
    const selection = &app.selection;
    const selected: ?[]const u8 = if (selection.file_of == .working) selection.file.get() else null;
    const shown = app.shownChanges(a);
    const files = must(a.alloc(t.FileChange, shown.len));
    var shown_included: usize = 0;
    var shown_whole: usize = 0;
    for (files, shown) |*file, change| {
        const named: t.Path = .{ .path = change.path };
        file.* = .{
            .path = change.path,
            .folder = named.folder(),
            .name = named.name(),
            .kind = app.kindSeen(change),
            .inclusion = app.inclusionOf(change.path),
            .selected = if (selected) |path| core.eql(path, change.path) else false,
        };
        shown_included += @intFromBool(file.inclusion != .none);
        shown_whole += @intFromBool(file.inclusion == .all);
    }
    const included = app.includedCount();
    const hides_all = s.changes.len != 0 and shown.len == 0;
    const on_branch: ?[]const u8 = if (s.tip == .detached) null else s.branch;
    const selected_lfs = if (app.selectedChangedFile()) |path| lfsItems(a, app, path) else null;
    // The placeholders of the message, and the one a pick selects (ADR 0307).
    const typed = app.forms.get(.CommitMessageForm).?;
    const summary_placeholders = forms.placeholders(a, typed.summary orelse "");
    const description_placeholders = forms.placeholders(a, typed.description orelse "");
    return .{
        .chrome = chrome(a, app, .changes, running),
        .ignoreExtension = if (app.selectedChangedFile()) |path|
            if ((t.Path{ .path = path }).extension()) |extension| texts.ignoreExtension(a, extension) else null
        else
            null,
        .lfs = if (selected_lfs) |items| items.file else null,
        .lfsExtension = if (selected_lfs) |items| items.extension else null,
        // A rebase that waits names the branch it rebases, which git keeps (`Status.rebasedBranch`).
        .branchLabel = texts.branchLabel(
            a,
            on_branch,
            if (s.operation == .rebase) s.rebasedBranch else null,
            if (s.commits.len != 0) s.commits[0].sha else null,
        ),
        .files = files,
        .filesLabel = texts.shownFiles(a, shown.len, s.changes.len),
        .filter = app.filterText(),
        .filterOptionOn = app.filter.options.count() != 0,
        .filterHidesAll = if (hides_all) texts.filterHidesAll(a, s.changes.len) else null,
        .includeAll = if (shown_included == 0) .off else if (shown_whole == shown.len) .on else .mixed,
        .diff = diffArea(a, app, .working, if (s.changes.len != 0) .nothingSelected else .noChanges, running),
        .commitButton = texts.commitButton(a, app.amending(), included, on_branch),
        .commitOptions = commitOptionsOn(a, app),
        // The commit amended by its summary, where the status held names it HEAD.
        .amending = if (app.amends.get()) |sha| texts.amendingCommit(
            a,
            if (s.commits.len != 0 and std.mem.eql(u8, s.commits[0].sha, sha)) s.commits[0].summary else null,
        ) else null,
        .lastCommit = if (app.canUndoCommit())
            texts.lastCommit(a, s.commits[0].summary)
        else
            null,
        .banner = if (s.operation) |operation| .{
            .text = if (s.patchNotApplied)
                texts.patchNotApplied(a, operation, s.patch)
            else
                texts.banner(a, operation, s.unresolved(), s.editing),
        } else null,
        .completion = Window.completion(a, app, .CommitMessageForm),
        .completionHelp = Window.completionHelp(.CommitMessageForm),
        .summaryPlaceholders = summary_placeholders,
        .descriptionPlaceholders = description_placeholders,
        .selectPlaceholder = app.placeholderToSelect(summary_placeholders, description_placeholders),
    };
}

fn history(a: Allocator, app: *const Window, running: []const core.Running) t.HistoryModel {
    const h = &app.history;
    const shown = app.listedCommits();
    const picked = app.selection.commits.get() orelse &.{};
    const shows_picked = app.showsSelectedCommits();
    const files = app.listedCommitFiles();
    // While a comparison is shown, the list holds the commits of its tab, all of them.
    const total = if (h.comparing) shown.len else app.pagedTotal();
    // The first page of a branch not checked out loads (ADR 0215), or of a search.
    const loading = app.listedList().get() == null and (app.showsOther() or app.searching());
    return .{
        .chrome = chrome(a, app, .history, running),
        .reorder = texts.reorderCommits(a, @max(1, picked.len)),
        .deleteTag = if (app.selectedCommit()) |sha| texts.deleteTags(a, app.tagsOf(sha)) else null,
        .title = historyTitle(a, app),
        .commits = if (loading) null else .{
            .loaded = @intCast(shown.len),
            .items = listed(a, app, 0, t.page_size),
            .rowsKey = commitsKey(app),
        },
        .graphLanes = if (!loading and app.drawsGraph()) app.listedList().lanes else 0,
        .showsGraph = app.shared.history_options.graph,
        .order = app.shared.history_options.order,
        .commitsLabel = if (loading)
            texts.loading
        else if (app.authorShown()) |who|
            texts.commitsBy(a, total, who)
        else if (app.searchText() != null)
            texts.commitsFound(a, total)
        else
            texts.commitCount(a, total),
        .search = app.searchText() orelse "",
        .fileHistory = if (app.fileHistory()) |path| texts.fileHistory(a, path) else null,
        .authorFilter = if (app.authorShown()) |who| texts.authorFilter(a, who) else null,
        .compare = comparison(a, app),
        .commit = if (shows_picked and picked.len == 1) details(a, app, picked[0]) else null,
        .files = if (files) |changed| committedFiles(a, app, .commit, changed) else null,
        .filesLabel = if (files) |changed| texts.changedFiles(a, changed.len) else null,
        .diff = if (shows_picked)
            diffArea(a, app, .commit, .nothingSelected, running)
        else if (picked.len == 0)
            diffArea(a, app, .commit, .noCommitSelected, running)
        else
            .noCommitSelected,
        .moving = moving(a, app),
        .behindParent = behindParent(a, app),
    };
}

/// The bar of the history of the current branch while it is behind its parent, as its row's mark
/// says.
fn behindParent(a: Allocator, app: *const Window) ?t.BehindParentBar {
    const s = app.st();
    if (s.tip != .branch or app.showsOther()) return null;
    const tip = app.branchTip(s.branch) orelse return null;
    if (tip.behindParent == 0) return null;
    return .{ .text = texts.behindParent(a, s.branch, tip.behindParent, tip.parent orelse return null) };
}

/// The name of the branch the history shows, a remote's as `origin/feature/login`; null for History.
fn shownName(a: Allocator, app: *const Window) ?[]const u8 {
    return (app.shownBranch() orelse return null).name(a);
}

/// What the history lists, by name: the branch the sidebar selected, else the current branch, or
/// for a detached HEAD the commit it is at (ADR 0215).
fn historyTitle(a: Allocator, app: *const Window) []const u8 {
    if (shownName(a, app)) |shown| return shown;
    const s = app.st();
    if (s.tip != .detached) return s.branch;
    return texts.checkedOut(a, null, if (s.commits.len != 0) s.commits[0].sha else null);
}

/// The commits moved by the keyboard, where they would go and the hint that says what is moved,
/// while a move goes on
/// (docs/adr/index.md#0184).
fn moving(a: Allocator, app: *const Window) ?t.Moving {
    const moved = app.moved() orelse return null;
    const one = if (moved.len == 1) app.commitOf(moved[0]) else null;
    return .{
        .shas = moved,
        .place = .{ .sha = app.placeBefore() },
        .hint = texts.moving(a, moved.len, if (one) |commit| commit.summary else null),
    };
}

/// Whether `commits` holds every commit of `picked`.
/// The comparison of the current branch with another, and the words of its field, its tabs, its
/// empty tab and its button (docs/adr/index.md#0116).
fn comparison(a: Allocator, app: *const Window) t.Compare {
    const h = &app.history;
    const s = app.st();
    const ahead = h.ahead.get() orelse &.{};
    const behind = h.behind.get() orelse &.{};
    const others = branches(a, app, s.branch);
    const compared = if (h.comparing) h.compare_branch.get() else null;
    const empty = switch (h.tab) {
        .ahead => ahead.len == 0,
        .behind => behind.len == 0,
    };
    // What git foresees of the merge, of commits to bring alone.
    const brings = compared != null and behind.len != 0;
    const foreseen = if (brings) dialogs.previewOf(h.merge, app.merge_strategy) else null;
    return .{
        .comparing = h.comparing,
        .compareBranch = h.compare_branch.get(),
        .tab = h.tab,
        .branches = others,
        .title = texts.compareTitle(a, compared),
        .aheadLabel = if (compared != null) texts.compareTab(a, .ahead, ahead.len) else null,
        .behindLabel = if (compared != null) texts.compareTab(a, .behind, behind.len) else null,
        .empty = if (compared) |branch| (if (empty) texts.compareEmpty(a, h.tab, branch) else null) else null,
        .mergeButton = app.merge_strategy.text(),
        .mergeStatus = if (compared) |branch| (if (behind.len != 0)
            dialogs.foreseenText(a, foreseen, app.merge_strategy, branch, s.branch) orelse
                texts.compareMerge(a, app.merge_strategy, behind.len, ahead.len, branch, s.branch)
        else
            null) else null,
        .mergePreview = if (foreseen) |said| said.preview else null,
    };
}

/// The list of the branches to compare with as its filter shows them: every one but the current in
/// the status's order while it has no text, else those whose name it matches as `fuzzy` ranks them,
/// the closest first and those as close in that order, as GitHub Desktop's list of branches filters
/// them.
fn compareList(a: Allocator, app: *const Window) t.CompareListModel {
    const h = &app.history;
    const text = forms.trimmed(app.compare_filter.get());
    const Ranked = struct {
        score: fuzzy.Score,
        item: t.BranchItem,

        fn closer(_: void, x: @This(), y: @This()) bool {
            return x.score.closer(y.score);
        }
    };
    var ranked: std.ArrayList(Ranked) = .empty;
    for (branches(a, app, app.st().branch)) |item| {
        const score = fuzzy.score(item.name, text) orelse continue;
        must(ranked.append(a, .{ .score = score, .item = item }));
    }
    // Stable: those as close as each other stay in the status's order.
    std.mem.sort(Ranked, ranked.items, {}, Ranked.closer);
    const shown = must(a.alloc(t.BranchItem, ranked.items.len));
    for (shown, ranked.items) |*item, r| item.* = r.item;
    return .{
        .branches = shown,
        .compared = if (h.comparing) h.compare_branch.get() else null,
        .filter = app.compare_filter.get() orelse "",
        .noneFound = text.len != 0 and shown.len == 0,
    };
}

/// The details of the commit `sha`, if the history has loaded it or the comparison lists it.
fn details(a: Allocator, app: *const Window, sha: []const u8) ?t.CommitDetails {
    const commit = app.commitOf(sha) orelse return null;
    var out = commitDetails(a, app, commit);
    if (app.describedCommit() != null and app.selection.description.toggles()) {
        out.toggle = texts.descriptionToggle(app.selection.description.expanded);
    }
    return out;
}

/// The details of `commit`, its message with its links and references, without the button of its
/// description: the history's, and the reflog's of the commit of the entry selected.
pub fn commitDetails(a: Allocator, app: *const Window, commit: t.CommitInfo) t.CommitDetails {
    return .{
        .sha = commit.sha,
        .shortSha = texts.shortSha(commit.sha),
        .summary = commit.summary,
        .description = commit.description,
        .summaryParts = message.detailParts(a, app, commit.summary),
        .descriptionParts = if (commit.description) |text| message.detailParts(a, app, text) else &.{},
        .authorName = if (commit.author) |author| author.name else null,
        .authorEmail = if (commit.author) |author| author.email else null,
        .initials = if (commit.author) |author| texts.initials(a, author.name) else null,
        .date = if (commit.author) |author| texts.date(a, author, true) else null,
        .tags = commit.tags,
        .signature = if (app.signatureOf(commit.sha)) |signature| texts.signatureLine(a, signature) else null,
    };
}

fn stash(a: Allocator, app: *const Window, running: []const core.Running) t.StashModel {
    const s = app.st();
    return .{
        .chrome = chrome(a, app, .stash, running),
        .files = committedFiles(a, app, .stash, s.stashFiles),
        .diff = diffArea(a, app, .stash, .nothingSelected, running),
    };
}

/// The area Reflog: the entries read, each with how long ago HEAD moved there as of the model's
/// time, and the commit of the one selected with its files and the diff of the file selected;
/// "Loading…" while the first read runs.
fn reflog(a: Allocator, app: *const Window, running: []const core.Running) t.ReflogModel {
    var out: t.ReflogModel = .{
        .chrome = chrome(a, app, .reflog, running),
        .count = M.texts.no_reflog_entries,
        .placeholder = M.texts.no_reflog_entry_selected,
    };
    const read = app.reflog.get() orelse {
        for (running) |*r| if (r.call(.@"Op.ShowReflog") != null) {
            out.count = texts.loading;
        };
        return out;
    };
    const selected = app.selectedReflogEntry();
    const rows = must(a.alloc(t.ReflogRow, read.entries.len));
    var h: std.hash.Wyhash = .init(0);
    for (rows, read.entries, 0..) |*row, entry, place| {
        const commit = entry.commit;
        const moved = movedAt(a, app, entry);
        row.* = .{
            .entry = @intCast(place),
            .sha = commit.sha,
            .subject = entry.subject,
            .byline = texts.reflogByline(a, texts.shortSha(commit.sha), commit.summary, moved),
            .initials = if (commit.author) |author| texts.initials(a, author.name) else null,
            .tags = commit.tags,
            .selected = selected == place,
        };
        uim.typed.hash(&h, row.*);
    }
    out.rows = rows;
    out.rowsKey = h.final();
    out.count = texts.reflogCount(a, rows.len);
    if (selected) |place| {
        const entry = read.entries[place];
        out.commit = commitDetails(a, app, entry.commit);
        out.moved = texts.reflogMoved(a, entry.subject, movedAt(a, app, entry));
        // Its commit's files and the diff of the one selected, as the history shows a commit's.
        if (app.entryCommitFiles()) |changed| {
            out.files = committedFiles(a, app, .commit, changed);
            out.filesLabel = texts.changedFiles(a, changed.len);
        }
        if (app.entryShowsSelectedCommit()) out.diff = diffArea(a, app, .commit, .nothingSelected, running);
    }
    return out;
}

/// When HEAD moved to `entry`, as of the model's time: "3 hours ago", from seven days on the date in
/// the time zone of whoever moved it.
fn movedAt(a: Allocator, app: *const Window, entry: t.ReflogEntry) []const u8 {
    return texts.when(a, .{ .name = "", .email = "", .time = entry.time, .offset = entry.offset }, app.shared.now);
}

/// An item per tag of `tags` that deletes that one, for a commit with more than one: one tag is
/// deleted with all of them (docs/adr/index.md#0123).
/// The items that track the changed file at `path` with Git LFS, and every file of its extension,
/// each "Untrack …" where `.gitattributes` tracks it so, as the request of `Op.TrackWithLfs` asks.
fn lfsItems(a: Allocator, app: *const Window, path: []const u8) struct { file: []const u8, extension: ?[]const u8 } {
    const patterns = app.st().lfsPatterns;
    const extension = (t.Path{ .path = path }).extension();
    return .{
        .file = texts.lfsFile(lfs.tracked(patterns, lfs.pattern(a, path))),
        .extension = if (extension) |dot|
            texts.lfsExtension(a, dot, lfs.tracked(patterns, lfs.extensionPattern(a, dot)))
        else
            null,
    };
}

fn tagItems(a: Allocator, tags: []const []const u8) []const t.TagItem {
    if (tags.len < 2) return &.{};
    const out = must(a.alloc(t.TagItem, tags.len));
    for (out, tags) |*item, tag| item.* = .{ .tag = tag, .title = texts.deleteTags(a, &.{tag}).? };
    return out;
}

/// An item per tag of `tags` that exports the files of that one.
fn exportItems(a: Allocator, tags: []const []const u8) []const t.TagItem {
    const out = must(a.alloc(t.TagItem, tags.len));
    for (out, tags) |*item, tag| item.* = .{ .tag = tag, .title = texts.exportTag(a, tag) };
    return out;
}

/// The item of the menu of the commit `sha` that lists its author's commits, by the author's name,
/// or by the address where the name is blank; null where the author is not known, and while the
/// history lists that person's commits already.
fn authorItem(a: Allocator, app: *const Window, sha: []const u8) ?t.AuthorItem {
    const author = (app.commitOf(sha) orelse return null).author orelse return null;
    if (author.email.len == 0) return null;
    if (app.authorHistory()) |shown| if (std.ascii.eqlIgnoreCase(shown, author.email)) return null;
    const who = if (author.name.len != 0) author.name else author.email;
    return .{ .author = author.email, .title = texts.showCommitsBy(a, who) };
}

/// What the toolbar's repository button names: the repository that is open, by the name the list
/// gives it (docs/adr/index.md#0164);
/// null while none is.
fn repositoryButton(app: *const Window) ?[]const u8 {
    return app.repositoryName(app.current.get() orelse return null);
}

/// The list of repositories as its filter shows it, each by its path and the name the toolbar
/// names the open one by. While the filter has a text, the list keeps the repositories whose name
/// or folder's name it matches as `fuzzy` ranks them, the closest first and those as close in the
/// order they are kept, as GitHub Desktop's filter matches a repository's title and its name and
/// ranks them (docs/decisions.md). The groups of the repositories are its sections, under their
/// names, and those of no group the last, under "Other", as the filter shows them in each; while no
/// group holds a repository, it is one section with no header, and a section the filter leaves
/// empty, or an empty group, is none
/// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
fn repositoryList(a: Allocator, app: *const Window) t.RepositoryListModel {
    const text = forms.trimmed(app.repository_filter.get());
    const kept = app.repositoryList();
    const groups = app.shared.repositoryGroups();
    var sections: std.ArrayList(t.RepositorySection) = .empty;
    var grouped: std.ArrayList([]const u8) = .empty;
    for (groups) |group| {
        // The repositories of a group in the order they are kept, each in its first group.
        var paths: std.ArrayList([]const u8) = .empty;
        for (kept) |path| if (forms.contains(group.repositories, path) and !forms.contains(grouped.items, path)) {
            must(paths.append(a, path));
            must(grouped.append(a, path));
        };
        const shown = filtered(a, app, paths.items, text);
        if (shown.len != 0) must(sections.append(a, .{ .header = group.name, .repositories = shown }));
    }
    var others: std.ArrayList([]const u8) = .empty;
    for (kept) |path| if (!forms.contains(grouped.items, path)) must(others.append(a, path));
    const rest = filtered(a, app, others.items, text);
    const header: ?[]const u8 = if (grouped.items.len != 0) M.texts.other_repositories else null;
    if (rest.len != 0) must(sections.append(a, .{ .header = header, .repositories = rest }));
    return .{
        .sections = sections.items,
        .current = app.current.get(),
        .filter = app.repository_filter.get() orelse "",
        .noneFound = text.len != 0 and sections.items.len == 0,
    };
}

/// The repositories of `paths` the filter's text `text` shows: all of them in their order while it
/// is empty, else those whose name or folder's name it matches, the closest first.
fn filtered(a: Allocator, app: *const Window, paths: []const []const u8, text: []const u8) []const t.RepositoryItem {
    const Ranked = struct {
        score: fuzzy.Score,
        item: t.RepositoryItem,

        fn closer(_: void, x: @This(), y: @This()) bool {
            return x.score.closer(y.score);
        }
    };
    var ranked: std.ArrayList(Ranked) = .empty;
    for (paths) |path| {
        const name = app.repositoryName(path);
        const score = closerOf(fuzzy.score(name, text), fuzzy.score(forms.lastPart(path), text)) orelse continue;
        const item: t.RepositoryItem = .{ .path = path, .name = name, .inNewWindow = texts.inNewWindow(a, name) };
        must(ranked.append(a, .{ .score = score, .item = item }));
    }
    // Stable: those as close as each other stay in the order they are kept.
    std.mem.sort(Ranked, ranked.items, {}, Ranked.closer);
    const out = must(a.alloc(t.RepositoryItem, ranked.items.len));
    for (out, ranked.items) |*item, r| item.* = r.item;
    return out;
}

/// The closer of two matches, either of which may be none.
fn closerOf(x: ?fuzzy.Score, y: ?fuzzy.Score) ?fuzzy.Score {
    const a = x orelse return y;
    const b = y orelse return x;
    return if (b.closer(a)) b else a;
}

/// The branches of the current repository but `except`, in the status's order, for the comparison,
/// each with its counts against the current branch where the status has them.
fn branches(a: Allocator, app: *const Window, except: []const u8) []const t.BranchItem {
    const s = app.st();
    var out: std.ArrayList(t.BranchItem) = .empty;
    // The counts are in the order of the branches, without some of them: each is looked for from
    // where the last was found.
    var next: usize = 0;
    for (s.branches) |name| {
        if (core.eql(name, except)) continue;
        const counts: ?t.AheadBehind = for (s.branchCounts[next..], next..) |branch, at| {
            if (core.eql(branch.branch, name)) {
                next = at + 1;
                break branch.counts;
            }
        } else null;
        must(out.append(a, .{
            .name = name,
            .current = core.eql(name, s.branch),
            .isDefault = core.eql(name, s.defaultBranch),
            .published = app.isPublished(name),
            .badge = if (counts) |c| texts.compareBadge(a, c) else null,
        }));
    }
    return out.items;
}

/// The worktrees of the current repository as the sidebar shows them, the main one first.
fn worktrees(a: Allocator, app: *const Window) ?[]const t.WorktreeItem {
    const open = app.workTree() orelse return null;
    const listed_ones = app.st().worktrees;
    const out = must(a.alloc(t.WorktreeItem, listed_ones.len));
    for (out, listed_ones) |*item, worktree| {
        const folder: t.Path = .{ .path = worktree.path };
        item.* = .{
            .path = worktree.path,
            .name = folder.name(),
            .checkedOut = texts.checkedOut(a, worktree.branch, worktree.head),
            .current = core.eql(worktree.path, open),
            .locked = worktree.locked,
            .prunable = worktree.prunable,
        };
    }
    return out;
}

/// The submodules of the working tree open as the sidebar shows them, in the status's order.
fn submodules(a: Allocator, app: *const Window) []const t.SubmoduleItem {
    const open = app.workTree() orelse return &.{};
    const listed_ones = app.st().submodules;
    const out = must(a.alloc(t.SubmoduleItem, listed_ones.len));
    for (out, listed_ones) |*item, submodule| item.* = .{
        .path = submodule.path,
        .folder = must(std.fs.path.join(a, &.{ open, submodule.path })),
        .commit = texts.shortSha(submodule.sha),
        .state = submodule.state,
    };
    return out;
}

/// The strategies the menu under the comparison's button offers, the one picked selected, each with
/// what it does with the branches compared
/// (docs/adr/index.md#0142).
fn mergeStrategies(a: Allocator, app: *const Window) t.MergeStrategyModel {
    const strategies = std.enums.values(t.MergeStrategy);
    const out = must(a.alloc(t.MergeStrategyItem, strategies.len));
    const compared = (if (app.history.comparing) app.history.compare_branch.get() else null) orelse
        texts.the_compared_branch;
    for (out, strategies) |*item, strategy| {
        item.* = .{
            .strategy = strategy,
            .selected = strategy == app.merge_strategy,
            .description = texts.strategyDescription(a, strategy, compared, app.st().branch),
        };
    }
    return .{ .strategies = out };
}
