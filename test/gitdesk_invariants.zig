//! GitDesk's invariants about the live state: what must hold after every
//! message the core handles. GitDesk's simulation checks them in the `check`
//! hook of its `World` (uim/docs/architecture.md, section 5.1).

const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const g = gitdesk.M;

/// Adds each invariant that doesn't hold for `state` while `view` is on top
/// to `problems`.
pub fn check(state: gitdesk.types.State, view: g.View, problems: *uim.sim.Problems) !void {
    const repo = state.repo;
    if (repo.hasIncludedChanges and !repo.hasChanges)
        try problems.add("IncludedChangesAreChanges: only a changed file can be included in a commit", .{});
    if (state.selection.diffCanExpand and state.selection.diffOf == null)
        try problems.add("ExpandNeedsDiff: a diff can only be expanded while the diff of a file is shown", .{});
    if (state.selection.diffSelectable and (state.selection.diffOf != .working or repo.operation != null))
        try problems.add("PickedLinesAreChanges: lines are picked in the diff of a change while nothing waits", .{});
    if (repo.conflictedFiles > 0 and repo.operation == null) try problems.add(
        "ConflictsNeedOperation: conflicted files exist only while the status names an operation",
        .{},
    );
    if (repo.branchPublished and !repo.hasRemote)
        try problems.add("PublishedBranchNeedsRemote: a branch can only be published to a remote that exists", .{});
    const of_repository = switch (view) {
        .ChangesView, .HistoryView, .StashView, .ReorderMode => true,
        else => false,
    };
    if (of_repository and !state.app.hasRepositories) try problems.add(
        "RepositoryViewsNeedRepository: the repository's main views are only shown while a repository is open",
        .{},
    );
}
