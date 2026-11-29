//! GitDesk's invariants about the live state: what must hold after every
//! message the core handles. GitDesk's simulation checks them in the `check`
//! hook of its `World` (uim/docs/architecture.md, section 5.1).

const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const g = gitdesk.M;

/// Adds each invariant that doesn't hold for `state`, the live state of a window, while `view` is
/// on top in it to `problems`. `held` says that the views stay as they are, the window closing or
/// the app quitting: a call that ends meanwhile follows no target, and the model may have moved on
/// from what they show
/// (docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md).
pub fn check(state: gitdesk.types.WindowState, view: g.View, held: bool, problems: *uim.sim.Problems) !void {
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
    const history = state.history;
    if (history.moving and history.comparing) try problems.add(
        "MoveNotInComparison: commits are moved by the keyboard in the history, and a comparison ends a move",
        .{},
    );
    if ((history.placeUp or history.placeDown or history.placeByMoved) and !history.moving)
        try problems.add("PlaceNeedsMove: the place of a move is only while commits are moved", .{});
    // Each requires it, and is left where it doesn't hold, once the views move again.
    if (gitdesk.conditions.showsRepository(view) and !state.repositoryOpen and !held) try problems.add(
        "RepositoryViewsNeedRepository: the repository's main views, and the menus and popovers over them, " ++
            "are only shown while a repository is open",
        .{},
    );
}
