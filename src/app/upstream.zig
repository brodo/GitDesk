//! What the upstream of the current branch holds of what a rewrite writes again: a rewrite that
//! writes again a commit it holds needs a force push afterwards, which it warns of first, as
//! GitHub Desktop's `warnAboutRemoteCommits` asks git (docs/decisions.md). The model tells it from
//! what the status counts, where the branch has not diverged from its upstream; where it can't
//! be told, the rewrite warns. The functions are the window's (`core.Window`), which names each.

const core = @import("../app.zig");
const forms = @import("forms.zig");
const t = core.t;
/// The model of the window whose branch is rewritten.
const Window = core.Window;

/// Whether a rebase of the current branch onto the local branch `base` writes again a commit its
/// upstream holds, as GitHub Desktop asks whether the upstream has a commit the base hasn't: false
/// for a branch without an upstream, true where it can't be told. The upstream has none of its own
/// (`Status.behind` is 0), and the newest commits it lacks (`Status.ahead`) are no merge: its tip
/// is the commit under them, which the base has where the commits HEAD has that the base hasn't
/// are no more than those, and lacks where they are more.
pub fn rebaseRewritesUpstream(app: *const Window, base: ?[]const u8) bool {
    if (!hasUpstream(app)) return false;
    const s = app.st();
    if (s.behind != 0 or s.ahead > app.rewritableCount()) return true;
    const counts = forms.countsOf(s.branchCounts, base orelse return true) orelse return true;
    return counts.ahead > s.ahead;
}

/// Whether an amend of HEAD writes again a commit a remote holds, as GitHub Desktop tells a commit
/// that is not local (`loadLocalCommits`): the upstream holds HEAD where the branch has one, as it
/// lacks none of HEAD's commits (`Status.ahead` is 0), else a branch of a remote holds it. False
/// off a branch, where GitHub Desktop warns of nothing.
pub fn amendRewritesPushed(app: *const Window) bool {
    const s = app.st();
    if (s.tip != .branch or s.commits.len == 0) return false;
    if (hasUpstream(app)) return s.ahead == 0;
    return s.commits[0].pushed;
}

/// Whether the rebase onto the compared branch writes again a commit the upstream holds, as
/// `rebaseRewritesUpstream` tells it; false while no comparison is shown.
pub fn compareRebaseRewritesUpstream(app: *const Window) bool {
    const compared = app.history.compare_branch.get() orelse return false;
    return app.rebaseRewritesUpstream(compared);
}

/// Whether a reorder or a squash of the commits `shas` writes again a commit the upstream holds:
/// it writes again those from the oldest of them up to HEAD.
pub fn commitsRewriteUpstream(app: *const Window, shas: []const []const u8) bool {
    return rewritesUpstreamFrom(app, oldestOf(app, shas));
}

/// Whether an edit of the message of the commit `sha` writes again a commit a remote holds: HEAD's
/// is amended, as `amendRewritesPushed` tells it; an older commit's is written again with those
/// after it, as a reorder of it.
pub fn messageEditRewritesPushed(app: *const Window, sha: []const u8) bool {
    if (app.commitIsHead(sha)) return app.amendRewritesPushed();
    return app.commitsRewriteUpstream(&.{sha});
}

/// Whether a drop of commits at `target` writes again a commit the upstream holds through the
/// commit it names: the one a reorder moves them right before, the one a squash squashes them
/// into, from which the rewrite writes up to HEAD. A drop at the newest end names none.
pub fn dropRewritesUpstream(app: *const Window, target: t.DropTarget) bool {
    const sha = switch (target) {
        .commitList => |place| place.sha orelse return false,
        .commit => |onto| onto.sha,
        .branch => return false,
    };
    return rewritesUpstreamFrom(app, app.commitIndex(sha));
}

/// Whether a drop of the commits moved by the keyboard at their place writes again a commit the
/// upstream holds: false while none are moved.
pub fn moveRewritesUpstream(app: *const Window) bool {
    const moved = app.moved() orelse return false;
    const oldest = oldestOf(app, moved) orelse return rewritesUpstreamFrom(app, null);
    // The place is under the row of the commit the moved ones go right before (`placeBefore`).
    return rewritesUpstreamFrom(app, @max(oldest, app.history.place -| 1));
}

/// Whether the autosquash of the current branch writes again a commit the upstream holds: from
/// the oldest commit it folds a commit into; false where it folds none.
pub fn autosquashRewritesUpstream(app: *const Window) bool {
    return rewritesUpstreamFrom(app, app.oldestFoldedInto() orelse return false);
}

/// Whether a reorder or a squash that writes again the loaded commits from the one at `oldest` up
/// to HEAD writes again one the upstream holds: false for a branch without an upstream, true where
/// it can't be told, for a commit not loaded among them. The upstream has none of its own, and
/// those commits are no merge, as a reorder and a squash write none again: the upstream holds the
/// oldest of them where it lacks fewer of HEAD's newest commits than they are.
fn rewritesUpstreamFrom(app: *const Window, oldest: ?usize) bool {
    if (!hasUpstream(app)) return false;
    const s = app.st();
    const at = oldest orelse return true;
    if (s.behind != 0 or at >= app.rewritableCount()) return true;
    return at >= s.ahead;
}

/// The place of the oldest of the loaded commits `shas` among those loaded; null where one of them
/// is not loaded.
fn oldestOf(app: *const Window, shas: []const []const u8) ?usize {
    var oldest: usize = 0;
    for (shas) |sha| oldest = @max(oldest, app.commitIndex(sha) orelse return null);
    return oldest;
}

/// The current branch tracks a branch of a remote that the status found: a push of it after a
/// rewrite of what it holds is a force push.
fn hasUpstream(app: *const Window) bool {
    const s = app.st();
    return s.tip == .branch and forms.contains(s.published, s.branch);
}
