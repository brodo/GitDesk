//! What the upstream of the current branch holds of what a rewrite writes again: a rewrite that
//! writes again a commit it holds needs a force push afterwards, which it warns of first, as
//! GitHub Desktop's `warnAboutRemoteCommits` asks git (docs/decisions.md). The model tells it from
//! what the status counts, where the branch has not diverged from its upstream; where it can't
//! be told, the rewrite warns. The functions are the window's (`core.Window`), which names each.

const core = @import("../app.zig");
const forms = @import("forms.zig");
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

/// The current branch tracks a branch of a remote that the status found: a push of it after a
/// rewrite of what it holds is a force push.
fn hasUpstream(app: *const Window) bool {
    const s = app.st();
    return s.tip == .branch and forms.contains(s.published, s.branch);
}
