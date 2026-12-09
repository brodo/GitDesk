//! The status a window holds of the working tree it has open: the snapshots it takes, from a call
//! or from outside, what it keeps of the model once one is taken, the tags that wait for the next
//! push it counts in it, and what it says where one couldn't be read
//! (docs/adr/index.md#0137). The functions are the window's (`core.Window`), which names each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const check = @import("check.zig");
const commit_list = @import("commit_list.zig");
const forms = @import("forms.zig");
const lines = @import("lines.zig");
const texts = @import("texts.zig");
const t = core.t;
const OpError = core.OpError;
const must = uim.must;
const Always = uim.Always;
const eql = core.eql;
const startsWith = core.startsWith;
/// The model of the window that holds the status.
const Window = core.Window;

/// The status after a command couldn't be read, as `cause` says: the status shown is from
/// before it, which a notice says until a status is taken
/// (docs/adr/index.md#0137). Where `said`, the cause of the call's error, the call fails with
/// that as its only failure and an error dialog says it next, which then shows no notice that
/// repeats it. `call` is the id of the call that couldn't read it.
pub fn statusNotRead(app: *Window, call: u64, cause: []const u8, said: ?[]const u8) void {
    // The status that is not read is of the working tree open.
    Always.at(.status_unread_of_a_working_tree, app.workTree() != null);
    app.status_unread = true;
    const err: OpError = .{ .name = .@"Git.Failed", .cause = cause };
    const text = texts.notice(app.gpa, .@"Op.RefreshStatus", cause);
    defer app.gpa.free(text);
    // A copy of `said`, which points into the call.
    app.notice.set(app.gpa, .{
        .op = .@"Op.RefreshStatus",
        .call = call,
        .err = err,
        .text = text,
        .unread = true,
        .said = said,
    });
}

/// A status from outside: the window takes it if it is of its working tree.
pub fn statusFromOutside(app: *Window, data: t.Status) void {
    if (check.problem(data) != null) return;
    app.takeStatus(data);
    app.dropHiddenSelection();
    app.consistent();
}

/// `status` with the count of the tags of the repository open that wait for its next push, once
/// those it says are gone left them, as GitHub Desktop's `refreshTags` drops a tag deleted
/// outside it (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
fn withTagsWaiting(app: *Window, status: t.Status) t.Status {
    var counted = status;
    const repository = app.current.get() orelse return counted;
    const waiting = app.shared.tagsWaiting(repository);
    var kept: std.ArrayList([]const u8) = .empty;
    defer kept.deinit(app.gpa);
    for (waiting) |tag| if (!forms.contains(status.goneTags, tag)) must(kept.append(app.gpa, tag));
    if (kept.items.len != waiting.len) app.shared.setTagsWaiting(repository, kept.items);
    counted.unpushedTags = @intCast(kept.items.len);
    return counted;
}

/// The branches pinned of the repository open that `status` says are gone, deleted or renamed
/// outside GitDesk, leave the model at once, and the saved state with the next change of them
/// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
fn dropGonePins(app: *Window, status: t.Status) void {
    if (status.gonePinned.len == 0) return;
    const repository = app.current.get() orelse return;
    const pinned = app.shared.pinnedOf(repository);
    var kept: std.ArrayList([]const u8) = .empty;
    defer kept.deinit(app.gpa);
    for (pinned) |branch| if (!forms.contains(status.gonePinned, branch)) must(kept.append(app.gpa, branch));
    if (kept.items.len != pinned.len) app.shared.setPinned(repository, kept.items);
}

/// The counts against its HEAD of the status held, by the tips of its branches, for a read of
/// the working tree `worktree`, in `a`, which answers them as they are, as GitHub Desktop's
/// `AheadBehindStore` keeps a count by the shas of both ends: none where the status held is of
/// another working tree, or has none. The read carries them, so its status is whole whichever
/// window takes it, and whatever that window holds by then.
pub fn countedBranches(app: *const Window, a: Allocator, worktree: []const u8) t.Counted {
    const held = app.status.get() orelse return .{};
    if (!eql(held.repository orelse return .{}, worktree) or held.commits.len == 0) return .{};
    var tips: std.ArrayList(t.TipCount) = .empty;
    for (held.branchCounts) |branch| if (branch.counts) |counts| {
        must(tips.append(a, .{ .tip = branch.tip, .counts = counts }));
    };
    return .{ .head = held.commits[0].sha, .tips = tips.items };
}

/// How many commits of HEAD's history a read of the working tree `worktree` reads: the first
/// page, or every commit the window holds loaded of it where the status held is of that working
/// tree and more are loaded, whose tags and marks of a remote it then reads again
/// (docs/decisions.md).
pub fn commitsToRead(app: *const Window, worktree: []const u8) u32 {
    const held = app.status.get() orelse return t.page_size;
    if (!eql(held.repository orelse return t.page_size, worktree)) return t.page_size;
    return @max(t.page_size, @as(u32, @intCast(app.loadedCommits().len)));
}

/// The tags of `repository` that wait for its next push changed: the status held counts them
/// anew where it is that repository's, whether or not a read of the status follows.
pub fn recountTagsWaiting(app: *Window, repository: []const u8) void {
    const current = app.current.get() orelse return;
    if (!eql(current, repository)) return;
    var held = app.status.get() orelse return;
    held.unpushedTags = @intCast(app.shared.tagsWaiting(repository).len);
    holdStatus(app, held);
}

/// The status held is a copy of `status` from now on, and its index points into it: the one
/// place that sets the status.
fn holdStatus(app: *Window, status: t.Status) void {
    app.status.set(app.gpa, status);
    app.status_index.reset(app.gpa, app.status.get().?, app.workTree().?);
}

/// The tags of the repository open that wait for its next push.
pub fn tagsWaiting(app: *const Window) []const []const u8 {
    return app.shared.tagsWaiting(app.current.get() orelse return &.{});
}

/// The branches of the repository open pinned to the top of the sidebar.
pub fn pinnedBranches(app: *const Window) []const []const u8 {
    return app.shared.pinnedOf(app.current.get() orelse return &.{});
}

/// How long a branch goes without a commit before it is stale: six months, Tower's default
/// (docs/decisions.md).
pub const stale_after: i64 = 183 * std.time.ms_per_day;

/// What the status says of the tip of the local branch `branch`: when it was committed and whether
/// it is fully merged into the default branch; null for a branch without a commit.
pub fn branchTip(app: *const Window, branch: []const u8) ?t.BranchTip {
    for (app.st().branchTips) |tip| if (eql(tip.branch, branch)) return tip;
    return null;
}

/// The branch the local branch `branch` is stacked on, its parent, as git's config names it; null
/// for none (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub fn parentOf(app: *const Window, branch: []const u8) ?[]const u8 {
    return (branchTip(app, branch) orelse return null).parent;
}

/// Whether `branch` can be stacked on `parent`: another local branch, not stacked on `branch`,
/// itself or through others, as a stack has no loop.
pub fn canStackOn(app: *const Window, branch: []const u8, parent: []const u8) bool {
    if (eql(branch, parent) or !forms.contains(app.st().branches, parent)) return false;
    var at: []const u8 = parent;
    // Each step goes down to a parent; a loop in git's config, which GitDesk wrote not, ends it.
    for (0..app.st().branchTips.len + 1) |_| {
        at = parentOf(app, at) orelse return true;
        if (eql(at, branch)) return false;
    }
    return false;
}

/// The branches a restack of `branch` brings onto their parents, the lowest first: `branch` and
/// those under it, down to the first whose parent has no parent; none where `branch` has none.
pub fn restackLine(app: *const Window, a: Allocator, branch: []const u8) []const t.RestackStep {
    var line: std.ArrayList(t.RestackStep) = .empty;
    var at = branch;
    // Each step goes down to a parent; a loop in git's config, which GitDesk wrote not, ends it.
    for (0..app.st().branchTips.len) |_| {
        const tip = branchTip(app, at) orelse break;
        const parent = tip.parent orelse break;
        must(line.append(a, .{ .branch = at, .parent = parent, .base = tip.base }));
        if (parentOf(app, parent) == null) break;
        at = parent;
    }
    std.mem.reverse(t.RestackStep, line.items);
    return line.items;
}

/// What keeps a restack of `branch` from starting: none to restack, a
/// branch of its line checked out in another worktree, which git's rebase can't check out, or
/// every branch of it on its parent's tip, at the commit it was last on its parent at; null where
/// nothing does.
pub fn restackWithheld(app: *const Window, branch: []const u8) ?t.RestackWithheld {
    const s = app.st();
    var at = branch;
    if (parentOf(app, at) == null) return .noParent;
    var behind = false;
    // As `restackLine` walks it.
    for (0..s.branchTips.len) |_| {
        const tip = branchTip(app, at) orelse break;
        const parent = tip.parent orelse break;
        if (!eql(at, s.branch)) for (s.worktrees) |worktree| {
            if (eql(worktree.branch orelse continue, at)) return .inWorktree;
        };
        if (!eql(tipOf(app, parent), tip.base orelse "")) behind = true;
        if (parentOf(app, parent) == null) break;
        at = parent;
    }
    return if (behind) null else .upToDate;
}

/// Whether a restack of `branch` writes again a branch of its line that tracks a branch of a
/// remote, as a rebase warns of the force push a push of it then requires; false for none.
pub fn restackRewritesUpstream(app: *const Window, branch: []const u8) bool {
    const s = app.st();
    var at = branch;
    // As `restackLine` walks it.
    for (0..s.branchTips.len) |_| {
        const parent = parentOf(app, at) orelse break;
        if (forms.contains(s.published, at)) return true;
        if (parentOf(app, parent) == null) break;
        at = parent;
    }
    return false;
}

/// The commit the local branch `branch` points to, as the status counted it; empty where it
/// didn't.
fn tipOf(app: *const Window, branch: []const u8) []const u8 {
    for (app.st().branchCounts) |count| if (eql(count.branch, branch)) return count.tip;
    return "";
}

/// The tip `tip` was committed `stale_after` or more before the model's time.
pub fn isStale(app: *const Window, tip: t.BranchTip) bool {
    return tip.committed != 0 and app.shared.now -| tip.committed *| std.time.ms_per_s >= stale_after;
}

/// The branches the review of the branches lists, in git's order: those fully merged into the
/// default one and those stale, but the default one and those a working tree has checked out,
/// the one open or another, which git deletes not (docs/decisions.md).
pub fn reviewedBranches(app: *const Window, a: Allocator) []const t.BranchTip {
    var out: std.ArrayList(t.BranchTip) = .empty;
    for (app.st().branchTips) |tip| if (reviews(app, tip)) must(out.append(a, tip));
    return out.items;
}

/// The branches the review of the branches has picked that it lists, in its order.
pub fn reviewPicks(app: *const Window, a: Allocator) []const t.BranchTip {
    const picks = app.review_picks.get() orelse &.{};
    var out: std.ArrayList(t.BranchTip) = .empty;
    for (app.reviewedBranches(a)) |tip| if (forms.contains(picks, tip.branch)) must(out.append(a, tip));
    return out.items;
}

/// The review of the branches opens with the branches it lists that are fully merged picked, as
/// Tower deletes those with one click.
pub fn pickMergedForReview(app: *Window) void {
    var merged: std.ArrayList([]const u8) = .empty;
    defer merged.deinit(app.gpa);
    for (app.st().branchTips) |tip| if (tip.merged and reviews(app, tip)) must(merged.append(app.gpa, tip.branch));
    app.review_picks.set(app.gpa, merged.items);
}

/// The review of the branches has a branch picked that it lists.
pub fn reviewPicked(app: *const Window) bool {
    const picks = app.review_picks.get() orelse return false;
    for (app.st().branchTips) |tip| if (forms.contains(picks, tip.branch) and reviews(app, tip)) return true;
    return false;
}

/// The review of the branches lists the branch of `tip`: fully merged or stale, and neither the
/// default branch nor one a working tree has checked out.
fn reviews(app: *const Window, tip: t.BranchTip) bool {
    const s = app.st();
    if (!tip.merged and !app.isStale(tip)) return false;
    if (eql(tip.branch, s.defaultBranch) or eql(tip.branch, s.branch)) return false;
    return app.otherWorktreeOf(tip.branch) == null;
}

/// The box of `branch` in the review of the branches ticked, or cleared where it is ticked. A
/// branch the review doesn't list is left as it is.
pub fn toggleReviewPick(app: *Window, branch: []const u8) void {
    const tip = app.branchTip(branch) orelse return;
    if (!reviews(app, tip)) return;
    const picked = forms.contains(app.review_picks.get() orelse &.{}, branch);
    app.review_picks.setAllBut(app.gpa, &.{}, branch, if (picked) null else branch);
}

/// Folds a status snapshot into the model. A snapshot of another working tree than the one open is
/// not the window's: a status from outside goes to every window, and the window that shows its
/// working tree takes it (`App.onExternal`). One older than the snapshot held is not taken either:
/// a read that ended after a newer one did.
pub fn takeStatus(app: *Window, status: t.Status) void {
    defer app.consistent();
    // The status held is never older after it than before.
    const held_version = if (app.status.get()) |held| held.version else 0;
    defer Always.at(
        .status_held_never_older,
        if (app.status.get()) |held| held.version >= held_version else held_version == 0,
    );
    const current = app.workTree() orelse return;
    if (!eql(status.repository orelse return, current)) return;
    if (app.status.get()) |held| {
        if (status.version < held.version) return;
        // A comparison is of the branch that was current: another one has nothing of it, nor
        // has a move of its commits (ADR 0184).
        if (!eql(held.branch, status.branch)) {
            app.clearComparison();
            app.endMove();
        }
    }
    // The status held has the first page; the commits read after it are of the history loaded.
    const read = status.commits;
    var first = status;
    first.commits = read[0..@min(read.len, t.page_size)];
    holdStatus(app, withTagsWaiting(app, first));
    dropGonePins(app, first);
    // A commit, a checkout or a reset made outside GitDesk ends amend mode, one made while the
    // working tree's draft waited too, once it is open again.
    app.endAmendOffHead();
    app.startFromTemplate();
    if (app.status_unread) {
        app.status_unread = false;
        if (app.notice.get()) |failure| if (failure.op == .@"Op.RefreshStatus") app.notice.clear();
    }
    const s = app.status.get().?;

    // The pages loaded so far are kept while the first page is unchanged, and has a commit: a
    // branch without one has no history to keep. A page still loading continues a history that
    // is gone once it starts over (`historyLoaded`). The commits the status read are those of the
    // pages loaded with their tags and marks of a remote as they are now, as GitHub Desktop reads
    // its tags and the commits not pushed again at each refresh (docs/decisions.md); those loaded
    // after the read was asked for are as the page they came with read them.
    //
    // The commits are of the order they were read in: one of the order the history options name
    // starts the history over in it where the commits loaded are of the other, and one read in
    // the other before the options changed leaves them as they are.
    const loaded = app.loadedCommits();
    const ordered = status.order == app.history.order;
    if (ordered or status.order == app.shared.history_options.order) {
        const same_history = ordered and s.commits.len != 0 and startsWith(loaded, s.commits);
        // A move of commits by the keyboard ends once the commits listed change: those loaded
        // are kept, or more come after them (ADR 0184).
        if (!same_history and !startsWith(s.commits, loaded)) app.endMove();
        if (same_history) {
            const rest = loaded[@min(read.len, loaded.len)..];
            const merged = commit_list.joined(app.gpa, read, rest);
            defer app.gpa.free(merged);
            app.history.commits.set(app.gpa, merged);
        } else app.history.commits.set(app.gpa, s.commits);
        app.history.order = status.order;
    }
    app.history.total = s.totalCommits;

    // The branch the history shows: deleted, pruned or gone otherwise, History is selected;
    // checked out, a local one's history is HEAD's (ADR 0215).
    if (app.shownBranch()) |shown| {
        const gone = if (shown.remote) |remote|
            app.remoteBranchOf(remote, shown.branch) == null
        else
            !forms.contains(s.branches, shown.branch);
        if (gone) {
            app.showHistory();
        } else if (shown.remote == null and eql(shown.branch, s.branch)) {
            app.history.branch_commits.clear();
            app.history.branch_total = 0;
        }
    }

    // A file that is no longer changed is neither excluded nor selected.
    var still: std.ArrayList([]const u8) = .empty;
    defer still.deinit(app.gpa);
    for (app.excluded.get() orelse &.{}) |path| {
        if (app.isChanged(path)) must(still.append(app.gpa, path));
    }
    app.setExcluded(still.items);
    // Nor does it include some lines of it: a file no longer changed, or whose lines can't be
    // picked now, such as one that is conflicted, is included whole.
    var partly: std.ArrayList(lines.PartialFile) = .empty;
    defer partly.deinit(app.gpa);
    for (app.partial.get() orelse &.{}) |file| {
        if (app.linesOfFileCanBePicked(file.path)) must(partly.append(app.gpa, file));
    }
    app.partial.set(app.gpa, partly.items);
    if (app.selection.file_of == .working) if (app.selection.file.get()) |path| {
        if (!app.isChanged(path)) app.clearFileSelection();
    };
    // Nor is a file the stash doesn't change, of a stash that is gone or another.
    if (app.selection.file_of == .stash) if (app.selection.file.get()) |path| {
        if (!app.stashChanges(path)) app.clearFileSelection();
    };
}
