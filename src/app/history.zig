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
    /// The order `commits` are in: the one the status they came with was read in. The next pages
    /// continue them in it, and a status read in the order the history options name since starts
    /// them over in that one.
    order: t.CommitOrder = .date,
    comparing: bool = false,
    /// The branch the comparison shown is of.
    compare_branch: Held([]const u8) = .{},
    /// The branch the comparison was asked for last, none once it is cleared or another
    /// repository is current: a comparison that arrives is shown if it is of this branch.
    compare_asked: Held([]const u8) = .{},
    tab: t.CompareTab = .behind,
    ahead: CommitList = .{},
    behind: CommitList = .{},
    /// What a merge of the branch compared into HEAD would do, as the comparison shown read it.
    merge: t.Mergeability = .unknown,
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
    /// The order `branch_commits` are in, that of their first page, as `order` is of `commits`.
    branch_order: t.CommitOrder = .date,
    /// The search of the history listed, while its field holds a text, a file's history is shown
    /// or one person's commits are.
    search: Search = .{},

    /// A search of the history: the text asked for last, the file whose history is shown, the
    /// person whose commits are, the history it searches, and the commits it found so far, a page
    /// at a time, as `HistoryPage.search`, `HistoryPage.file` and `HistoryPage.author` list them.
    pub const Search = struct {
        /// The text of the search field, without the white space around it; none while no
        /// search by a text is.
        text: Held([]const u8) = .{},
        /// The file whose history is shown, by its path in the history listed; none while the
        /// history of every file is.
        file: Held([]const u8) = .{},
        /// The e-mail address of the author whose commits are shown; none while everyone's are.
        author: Held([]const u8) = .{},
        /// What the pages are read of: the sha of the newest commit of the history listed as the
        /// search started, or the full ref of a branch whose first page had not arrived; null for
        /// a history without a commit, which has nothing to find.
        from: Held([]const u8) = .{},
        /// The commits found so far; none while the first page loads.
        found: CommitList = .{},
        /// Of a file's history, the path the file has in each commit found, beside it.
        paths: Held([]const []const u8) = .{},
        total: u32 = 0,
    };

    /// What holds of the history between two messages: a comparison shown is of a branch and has
    /// both its sides, and none shown has neither; a remote is that of a branch shown, and no
    /// branch shown has no commits of its own; the commits moved are some, their place under none
    /// of the commits loaded or one that can be written again, and no move has no place; no search
    /// has no history it searches nor commits found, and none is shown with a comparison; a file's
    /// history has a path for each commit found, and no other search has paths.
    pub fn consistent(h: *const HistoryModel) void {
        if (h.search.text.get() == null and h.search.file.get() == null and h.search.author.get() == null) {
            Always.at(.search_with_its_text, h.search.from.get() == null and h.search.found.get() == null);
            Always.at(.search_with_its_text, h.search.total == 0);
        } else Always.at(.search_not_beside_a_comparison, !h.comparing);
        if (h.search.file.get() == null) {
            Always.at(.paths_of_a_file_history_only, h.search.paths.get() == null);
        } else {
            const found = if (h.search.found.get()) |commits| commits.len else 0;
            const paths = if (h.search.paths.get()) |each| each.len else 0;
            Always.at(.paths_of_a_file_history_only, found == paths);
        }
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

/// The list of `listedCommits`, which finds them by their sha: those a search found while one
/// is, else those of the branch shown, of the comparison's tab or of HEAD.
pub fn listedList(app: *const Window) *const CommitList {
    const h = &app.history;
    if (app.searching()) return &h.search.found;
    if (app.showsOther()) return &h.branch_commits;
    if (!h.comparing) return &h.commits;
    return switch (h.tab) {
        .ahead => &h.ahead,
        .behind => &h.behind,
    };
}

/// The history lists the commits a search found, or those loaded of HEAD, or of a branch not
/// checked out: the list the next page continues; while a comparison is shown, no page is to
/// load.
pub fn pagedList(app: *const Window) *const CommitList {
    if (app.searching()) return &app.history.search.found;
    return historyList(app);
}

/// The commits loaded of the history listed, whatever a search found: HEAD's, or those of the
/// branch shown where it is not checked out.
fn historyList(app: *const Window) *const CommitList {
    return if (app.showsOther()) &app.history.branch_commits else &app.history.commits;
}

/// How many commits the history of `pagedList` has.
pub fn pagedTotal(app: *const Window) u32 {
    if (app.searching()) return app.history.search.total;
    return if (app.showsOther()) app.history.branch_total else app.history.total;
}

/// The order the commits of `pagedList` are in, which its next page continues: that of HEAD's
/// history or of the branch shown. A search lists those it found in git's own order whatever it
/// is.
pub fn pagedOrder(app: *const Window) t.CommitOrder {
    return if (app.showsOther()) app.history.branch_order else app.history.order;
}

/// The history draws the graph beside its commits: the options have it on, and it lists a whole
/// history, HEAD's or the branch's shown, and no search, file's history or comparison.
pub fn drawsGraph(app: *const Window) bool {
    return app.shared.history_options.graph and !app.history.comparing and !app.searching();
}

/// The commit `sha`, of the history loaded, of the branch shown, of the comparison shown or of
/// the search; null if none has it: the history's first, then the branch's, then each side's,
/// then the search's. A view names a commit by its sha
/// (docs/adr/index.md#0166).
pub fn commitOf(app: *const Window, sha: []const u8) ?t.CommitInfo {
    const h = &app.history;
    return h.commits.of(sha) orelse h.branch_commits.of(sha) orelse h.ahead.of(sha) orelse
        h.behind.of(sha) orelse h.search.found.of(sha);
}

// ---- the search ----

/// The text the history is searched by; null while it is not.
pub fn searchText(app: *const Window) ?[]const u8 {
    return app.history.search.text.get();
}

/// The history lists the commits a search found: by a text, those that changed a file, or those of
/// one person.
pub fn searching(app: *const Window) bool {
    return app.searchText() != null or app.fileHistory() != null or app.authorHistory() != null;
}

/// The file whose history is shown, by its path in the history listed; null while the history of
/// every file is.
pub fn fileHistory(app: *const Window) ?[]const u8 {
    return app.history.search.file.get();
}

/// The e-mail address of the person whose commits the history lists; null while it lists
/// everyone's.
pub fn authorHistory(app: *const Window) ?[]const u8 {
    return app.history.search.author.get();
}

/// Who the history lists the commits of, by name: that of the author of the first commit found
/// whose address is the one asked for, whatever the case of its letters, or where none was found of
/// the first such commit of the history listed; else the address itself. Null while it lists
/// everyone's.
pub fn authorShown(app: *const Window) ?[]const u8 {
    const email = app.authorHistory() orelse return null;
    return nameIn(app.history.search.found.get() orelse &.{}, email) orelse
        nameIn(historyList(app).get() orelse &.{}, email) orelse email;
}

/// The name of the author of the first of `commits` whose address is `email`, whatever the case of
/// its letters; null where none has a name.
fn nameIn(commits: []const t.CommitInfo, email: []const u8) ?[]const u8 {
    for (commits) |commit| {
        const by = commit.author orelse continue;
        if (by.name.len != 0 and std.ascii.eqlIgnoreCase(by.email, email)) return by.name;
    }
    return null;
}

/// The e-mail address `typed` names a person by, without the white space around it; null for one
/// that is empty or spans lines, which names nobody.
pub fn authorAsked(typed: []const u8) ?[]const u8 {
    const email = std.mem.trim(u8, typed, " \t\r\n");
    if (email.len == 0 or std.mem.findAny(u8, email, "\r\n<>") != null) return null;
    return email;
}

/// Whether a call whose views were `stack` was made in the history, whose list it acts on: a
/// file's history asked for there is of the history listed, and in the changes of HEAD's.
pub fn madeInHistory(stack: []const M.View) bool {
    return std.mem.findScalar(M.View, stack, .HistoryView) != null;
}

/// The path of the file whose history is shown in the commit `sha` it lists, which a rename
/// before may have given it another; null for a commit it doesn't list, or no file's history.
pub fn fileAt(app: *const Window, sha: []const u8) ?[]const u8 {
    if (app.fileHistory() == null) return null;
    const place = app.history.search.found.placeOf(sha) orelse return null;
    const paths = app.history.search.paths.get() orelse return null;
    return if (place < paths.len) paths[place] else null;
}

/// What a search starts from: the sha of the newest commit of the history listed, or the full
/// ref of the branch shown while its first page loads, which the search reads by its own; null
/// for a history without a commit.
pub fn searchFrom(app: *const Window, a: Allocator) ?[]const u8 {
    const loaded = historyList(app).get() orelse return if (app.showsOther()) app.shownRef(a) else null;
    return if (loaded.len != 0) loaded[0].sha else null;
}

/// What the history is searched by, of the text of the search field: the text without the white
/// space around it; null for none, which ends the search.
pub fn searchedBy(typed: []const u8) ?[]const u8 {
    const text = std.mem.trim(u8, typed, " \t\r\n");
    return if (text.len == 0) null else text;
}

/// The history is searched as `page` asks, by its text, of its file and by its author, from
/// `from`: the commits found so far are none, and those of a history without a commit, `from`
/// null, are all there are. None of them ends the search.
pub fn startSearch(app: *Window, page: t.HistoryPage, from: ?[]const u8) void {
    if (!page.searches()) return app.clearSearch();
    const file = page.file;
    const search = &app.history.search;
    search.text.setMaybe(app.gpa, page.search);
    search.file.setMaybe(app.gpa, file);
    search.author.setMaybe(app.gpa, page.author);
    search.from.setMaybe(app.gpa, from);
    search.found.clear();
    search.paths.clear();
    search.total = 0;
    if (from == null) {
        search.found.set(app.gpa, &.{});
        if (file != null) search.paths.set(app.gpa, &.{});
    }
}

/// No search is, nor a file's history, nor one person's: the history lists its commits again.
pub fn clearSearch(app: *Window) void {
    const search = &app.history.search;
    search.text.clear();
    search.file.clear();
    search.author.clear();
    search.from.clear();
    search.found.clear();
    search.paths.clear();
    search.total = 0;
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

/// The history shows no branch the sidebar selected: History is selected, without a search.
pub fn showHistory(app: *Window) void {
    app.history.branch.clear();
    app.history.remote.clear();
    app.history.branch_commits.clear();
    app.history.branch_total = 0;
    app.clearSearch();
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

/// Whether the commits loaded, those of each side of the comparison and those a search found are
/// found where they are, and each list counts its commits before the first merge as they are.
pub fn commitListsAgree(app: *const Window) bool {
    const h = &app.history;
    return h.commits.agrees() and h.branch_commits.agrees() and h.ahead.agrees() and h.behind.agrees() and
        h.search.found.agrees();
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
    history.merge = .unknown;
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
