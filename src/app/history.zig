//! The history a window shows: the commits loaded of HEAD, of the branch the sidebar selected and
//! of each side of a comparison (`HistoryModel`), the branch shown (`BranchOf`), and what is read
//! of them. The functions are the window's (`core.Window`), which names each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const Always = uim.Always;
const core = @import("../app.zig");
const Held = @import("held.zig").Held;
const CommitList = @import("commit_list.zig").CommitList;
const M = core.M;
const t = core.t;
const must = uim.must;
const eql = core.eql;
/// The model of the window whose history it is.
const Window = core.Window;

pub const HistoryModel = struct {
    /// The commits loaded so far, newest first. They, and those of each side of the comparison,
    /// are found by their sha in constant time.
    commits: CommitList = .{},
    total: u32 = 0,
    comparing: bool = false,
    /// The branch the comparison shown is of.
    compare_branch: Held([]const u8) = .{},
    /// The branch the comparison was asked for last, none once it is cleared or another
    /// repository is current: a comparison that arrives is shown if it is of this branch.
    compare_asked: Held([]const u8) = .{},
    tab: t.CompareTab = .behind,
    ahead: CommitList = .{},
    behind: CommitList = .{},
    /// The commits moved by the keyboard, newest first, while a move goes on
    /// (docs/adr/index.md#0184).
    moving: Held([]const []const u8) = .{},
    /// Where they would go: the row of the loaded commits the place is just over, or the count of
    /// them for the place under the last. Over the first row it is the newest end, else right
    /// before the commit of the row above, which a drop into the list names. It stays under rows
    /// of the commits that can be written again; the move ends once the loaded commits are not
    /// those it started with, or more after them.
    place: usize = 0,
    /// The branch the sidebar selected, whose history is shown: the one asked for last, none for
    /// History; a local one, or by the name its remote gives it a remote's. Checked out, a local
    /// one's history is HEAD's, the commits above
    /// (docs/adr/index.md#0215).
    branch: Held([]const u8) = .{},
    /// The remote of `branch` where it is a remote's; null for a local one.
    remote: Held([]const u8) = .{},
    /// The commits of `branch` loaded so far, newest first, while it is not checked out; none
    /// while its first page loads.
    branch_commits: CommitList = .{},
    branch_total: u32 = 0,

    /// What holds of the history between two messages: a comparison shown is of a branch and has
    /// both its sides, and none shown has neither; a remote is that of a branch shown, and no
    /// branch shown has no commits of its own; the commits moved are some, their place under none
    /// of the commits loaded or one that can be written again, and no move has no place.
    pub fn consistent(h: *const HistoryModel) void {
        Always.at(.comparison_with_its_branch_and_sides, h.comparing == (h.compare_branch.get() != null));
        Always.at(.comparison_with_its_branch_and_sides, h.comparing == (h.ahead.get() != null));
        Always.at(.comparison_with_its_branch_and_sides, h.comparing == (h.behind.get() != null));
        if (h.branch.get() == null) {
            Always.at(.remote_of_a_branch_shown, h.remote.get() == null);
            Always.at(
                .branch_commits_of_another_branch_only,
                h.branch_commits.get() == null and h.branch_total == 0,
            );
        }
        if (h.moving.get()) |moved| {
            Always.at(.commits_moved_are_some, moved.len != 0);
            Always.at(.move_placed_before_the_first_merge, h.place <= h.commits.before_merge);
        } else Always.at(.no_move_no_place, h.place == 0);
    }
};

/// A branch the sidebar names: a local one, or with `remote` one of that remote, by the name the
/// remote gives it
/// (docs/adr/index.md#0215).
pub const BranchOf = struct {
    branch: []const u8,
    remote: ?[]const u8 = null,

    /// The branch an action of `Op.ShowBranch` names: a local one, or a remote's.
    pub fn shownBy(action: M.CallAction(.@"Op.ShowBranch")) BranchOf {
        return switch (action) {
            .@"branch.show" => |shown| .{ .branch = shown.branch },
            .@"remoteBranch.show" => |shown| .{ .branch = shown.branch, .remote = shown.remote },
        };
    }

    /// Its full ref: `refs/heads/<branch>`, or `refs/remotes/<remote>/<branch>`.
    pub fn ref(b: BranchOf, a: Allocator) []const u8 {
        if (b.remote) |remote| return must(a.print("refs/remotes/{s}/{s}", .{ remote, b.branch }));
        return must(a.print("refs/heads/{s}", .{b.branch}));
    }

    /// Its name as a person reads it: `feature/login`, or of a remote's `origin/feature/login`.
    pub fn name(b: BranchOf, a: Allocator) []const u8 {
        const remote = b.remote orelse return b.branch;
        return must(a.print("{s}/{s}", .{ remote, b.branch }));
    }
};

pub fn loadedCommits(app: *const Window) []const t.CommitInfo {
    return app.history.commits.get() orelse &.{};
}

/// The commits the history lists: those of the tab shown while a comparison is, else those
/// loaded (docs/adr/index.md#0116).
pub fn listedCommits(app: *const Window) []const t.CommitInfo {
    return app.listedList().get() orelse &.{};
}

/// The list of `listedCommits`, which finds them by their sha.
pub fn listedList(app: *const Window) *const CommitList {
    const h = &app.history;
    if (app.showsOther()) return &h.branch_commits;
    if (!h.comparing) return &h.commits;
    return switch (h.tab) {
        .ahead => &h.ahead,
        .behind => &h.behind,
    };
}

/// The history lists the commits loaded of HEAD, or of a branch not checked out: the list the
/// next page continues; while a comparison is shown, no page is to load.
pub fn pagedList(app: *const Window) *const CommitList {
    return if (app.showsOther()) &app.history.branch_commits else &app.history.commits;
}

/// How many commits the history of `pagedList` has.
pub fn pagedTotal(app: *const Window) u32 {
    return if (app.showsOther()) app.history.branch_total else app.history.total;
}

/// The commit `sha`, of the history loaded, of the branch shown or of the comparison shown;
/// null if none has it: the history's first, then the branch's, then each side's. A view names
/// a commit by its sha
/// (docs/adr/index.md#0166).
pub fn commitOf(app: *const Window, sha: []const u8) ?t.CommitInfo {
    const h = &app.history;
    return h.commits.of(sha) orelse h.branch_commits.of(sha) orelse h.ahead.of(sha) orelse h.behind.of(sha);
}

/// The tags of the commit `sha`, where a list `commitOf` reads holds it; none otherwise.
pub fn tagsOf(app: *const Window, sha: []const u8) []const []const u8 {
    return if (app.commitOf(sha)) |commit| commit.tags else &.{};
}

// ---- the branch the sidebar selected ----
// docs/adr/index.md#0215

/// The branch whose history is shown, local or a remote's; null for History.
pub fn shownBranch(app: *const Window) ?BranchOf {
    return .{ .branch = app.history.branch.get() orelse return null, .remote = app.history.remote.get() };
}

/// The local branch whose history is shown; null for History and for a remote's branch.
pub fn shownLocal(app: *const Window) ?[]const u8 {
    const shown = app.shownBranch() orelse return null;
    return if (shown.remote == null) shown.branch else null;
}

/// The history shows a branch that is not checked out, which a remote's branch never is.
pub fn showsOther(app: *const Window) bool {
    const shown = app.shownBranch() orelse return false;
    return shown.remote != null or !eql(shown.branch, app.st().branch);
}

/// The local branch the history is of: the branch shown, else the current one, in a
/// comparison too; null for a remote's branch. Commits dropped on its row stay where they are,
/// those of the compared branch among them, as GitHub Desktop's drop on the current branch.
pub fn listedBranch(app: *const Window) ?[]const u8 {
    const shown = app.shownBranch() orelse return app.st().branch;
    return if (shown.remote == null) shown.branch else null;
}

/// The history shows no branch the sidebar selected: History is selected.
pub fn showHistory(app: *Window) void {
    app.history.branch.clear();
    app.history.remote.clear();
    app.history.branch_commits.clear();
    app.history.branch_total = 0;
}

/// The branch selected: the one of the open BranchContextMenu or RemoteBranchContextMenu, else
/// the one the history shows.
pub fn selectedBranch(app: *const Window) ?BranchOf {
    if (app.menu_branch.get()) |branch| return .{ .branch = branch };
    if (app.menu_remote_branch.get()) |of| return .{ .branch = of.branch, .remote = of.remote };
    return app.shownBranch();
}

/// What a checkout goes to: the branch `picked` in the UI, local or a remote's, the one
/// Op.CreateBranch just created, which continues with the checkout, or the one the history
/// shows, which Branch › Check Out names; else the current one. It points into the model.
pub fn checkoutOf(app: *const Window, picked: t.CheckoutParams) t.SwitchRequest {
    if (picked.branch) |branch| return switchTo(app, .{ .branch = branch, .remote = picked.remote });
    if (app.created_branch.get()) |created| return .{ .branch = created };
    if (app.shownBranch()) |shown| return switchTo(app, shown);
    return .{ .branch = app.st().branch };
}

/// The switch that checks out `target`: a local branch itself; of a remote's, the local branch
/// the status says tracks it, or one of its name made from it and tracking it (ADR 0215).
fn switchTo(app: *const Window, target: BranchOf) t.SwitchRequest {
    const remote = target.remote orelse return .{ .branch = target.branch };
    if (app.remoteBranchOf(remote, target.branch)) |known| if (known.trackedBy) |local| return .{ .branch = local };
    return .{ .branch = target.branch, .track = .{ .remote = remote, .branch = target.branch } };
}

/// The branch `branch` of the remote `remote`, as the status lists it; null where it doesn't.
pub fn remoteBranchOf(app: *const Window, remote: []const u8, branch: []const u8) ?t.RemoteBranchInfo {
    for (app.st().remoteBranches) |known| {
        if (eql(known.remote, remote) and eql(known.branch, branch)) return known;
    }
    return null;
}

/// The full ref of the branch the history shows, which its pages are read by.
pub fn shownRef(app: *const Window, a: Allocator) ?[]const u8 {
    return (app.shownBranch() orelse return null).ref(a);
}

/// Whether the commit `sha` is loaded or of the comparison shown, and is HEAD.
pub fn commitIsHead(app: *const Window, sha: []const u8) bool {
    const commits = app.st().commits;
    if (commits.len == 0 or !eql(commits[0].sha, sha)) return false;
    return app.commitOf(sha) != null;
}

/// Whether the commits loaded and those of each side of the comparison are found where they are,
/// and each list counts its commits before the first merge as they are.
pub fn commitListsAgree(app: *const Window) bool {
    const h = &app.history;
    return h.commits.agrees() and h.branch_commits.agrees() and h.ahead.agrees() and h.behind.agrees();
}

/// The place of the commit `sha` among the loaded commits, HEAD's being 0; null if it is not
/// loaded.
pub fn commitIndex(app: *const Window, sha: []const u8) ?usize {
    return app.history.commits.placeOf(sha);
}

/// How many of the loaded commits, from HEAD, a reorder or a squash can write again: those
/// newer than the newest merge
/// (docs/adr/index.md#0108).
pub fn rewritableCount(app: *const Window) usize {
    return app.history.commits.before_merge;
}

/// Whether a reorder or a squash can write the commit `sha` again: it is loaded, among the
/// first `rewritableCount`.
pub fn rewritable(app: *const Window, sha: []const u8) bool {
    return (app.commitIndex(sha) orelse return false) < app.rewritableCount();
}

/// No comparison is shown, and none is asked for: one that arrives is dropped.
pub fn clearComparison(app: *Window) void {
    const history = &app.history;
    history.comparing = false;
    history.compare_branch.clear();
    history.compare_asked.clear();
    history.ahead.clear();
    history.behind.clear();
}

const testApp = core.testApp;
const testCommit = core.testCommit;

test "a comparison cleared and another repository opened leave no commit to find" {
    const app = testApp(&.{testCommit("c1")}, 1);
    defer app.destroy();
    app.history.comparing = true;
    app.history.ahead.set(app.gpa, &.{testCommit("a1")});
    app.history.behind.set(app.gpa, &.{ testCommit("b2"), testCommit("b1") });
    try std.testing.expectEqualStrings("b1", app.commitOf("b1").?.sha);
    try std.testing.expect(app.commitListsAgree());
    app.clearComparison();
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(null, app.commitOf("a1"));
    try std.testing.expectEqual(null, app.commitOf("b1"));
    try std.testing.expectEqualStrings("c1", app.commitOf("c1").?.sha);
    app.setCurrent("/other", null);
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(null, app.commitOf("c1"));
    try std.testing.expectEqual(null, app.commitIndex("c1"));
}

test "the commit lists agree only while each of them does" {
    const app = testApp(&.{testCommit("c1")}, 1);
    defer app.destroy();
    app.history.ahead.set(app.gpa, &.{testCommit("a1")});
    app.history.behind.set(app.gpa, &.{testCommit("b1")});
    app.history.branch_commits.set(app.gpa, &.{testCommit("o1")});
    try std.testing.expect(app.commitListsAgree());
    const h = &app.history;
    for ([_]*CommitList{ &h.commits, &h.branch_commits, &h.ahead, &h.behind }) |list| {
        // A count before the first merge that is not the list's.
        list.before_merge += 1;
        try std.testing.expect(!app.commitListsAgree());
        list.before_merge -= 1;
        try std.testing.expect(app.commitListsAgree());
    }
}
