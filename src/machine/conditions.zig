//! The functions of GitDesk's conditions, which the machine declares in `conditions` with the
//! variables each reads (src/machine.zig, uim's docs/ui-machine-format.md, section 6). Each takes
//! the variables its condition reads, in their order.

const std = @import("std");
const uim = @import("uim");
const t = @import("../types.zig");

/// The functions of the conditions, on the types of the compiled machine `M`: its views, the
/// payloads of its actions and its errors. The machine names `Of` as its `holds_of`, so the
/// library hands it the compiled machine, and this file imports no machine.
pub fn Of(comptime M: type) type {
    return struct {
        const View = M.View;
        const Payload = M.Payload;

        pub fn hasNoRemote(remoteStatus: t.RemoteStatus) bool {
            return remoteStatus == .noRemote;
        }

        // The conditions of the global actions that act on the repository open hold only while one is
        // (docs/adr/index.md#0191).

        /// The area `area.select` names is the one whose main view is on top; History only while the
        /// history shows no branch the sidebar selected (ADR 0222).
        pub fn areaShown(payload: Payload, view: ?View, showsBranch: bool) bool {
            const area = areaOf(payload) orelse return false;
            if (area == .history and showsBranch) return false;
            return view == @as(View, switch (area) {
                .changes => .ChangesView,
                .history => .HistoryView,
                .stash => .StashView,
                // Issues reads them again, and shows every milestone's; the Reflog and Files read
                // theirs again.
                .issues, .reflog, .files => return false,
            });
        }

        pub fn areaIsFiles(payload: Payload) bool {
            return areaOf(payload) == .files;
        }

        /// The menu of a file of the area Files is of one the tree read holds.
        pub fn treeFileListed(open: bool, held: bool) bool {
            return open and held;
        }

        /// The area Files shows the files of a commit a commit's menu named.
        pub fn showsFilesAtCommit(atCommit: bool) bool {
            return atCommit;
        }

        pub fn areaIsHistory(payload: Payload) bool {
            return areaOf(payload) == .history;
        }

        pub fn areaIsHistoryWhileBranchShown(payload: Payload, showsBranch: bool) bool {
            return showsBranch and areaOf(payload) == .history;
        }

        pub fn areaIsStash(payload: Payload) bool {
            return areaOf(payload) == .stash;
        }

        pub fn areaIsIssues(payload: Payload, showIssues: bool) bool {
            return showIssues and areaOf(payload) == .issues;
        }

        pub fn areaIsReflog(payload: Payload, showReflog: bool) bool {
            return showReflog and areaOf(payload) == .reflog;
        }

        /// The Issues show a repository open while View shows them in the sidebar; a window on
        /// them moves to the Changes when it hides them.
        pub fn issuesShown(open: bool, showIssues: bool) bool {
            return open and showIssues;
        }

        /// The sidebar lists the milestones of a repository open while View shows them and the
        /// Issues.
        pub fn milestonesShown(open: bool, showIssues: bool, showMilestones: bool) bool {
            return open and showIssues and showMilestones;
        }

        /// The Reflog shows a repository open while View shows it in the sidebar; a window on it
        /// moves to the History when it hides it.
        pub fn reflogShown(open: bool, showReflog: bool) bool {
            return open and showReflog;
        }

        // A condition with reasons of a global action gives `noRepository` in the list of repositories
        // alone: every other view that accepts the global actions shows a repository, which is open
        // there (`showsRepository`), so no reason is given there that can't be.
        //
        // The remote's actions are withheld while a call of the remote runs (`busy`), the user's or
        // `AutoFetch`'s, whose call is concurrent and keeps no action out by itself, as GitHub
        // Desktop's menu turns Push, Pull and Fetch off while `networkActionInProgress`
        // (docs/decisions.md). What needs HEAD on a branch with a commit is withheld on a detached
        // HEAD, while a rebase waits, and on a branch without a commit (`offBranch`), as GitHub
        // Desktop's `menu-update.ts` and `push-pull-button.tsx` read its `TipState`.

        /// No repository is open in the window of `view`: the list of repositories over the blank
        /// slate, or a route reached with no view open yet. A route reads some of these conditions too.
        fn noneOpen(view: ?View, open: bool) bool {
            return !open and !(if (view) |shown| showsRepository(shown) else false);
        }

        /// Why HEAD is not on a branch with a commit; null where it is. A rebase that waits leaves
        /// HEAD detached, and says so.
        fn offBranch(tip: t.Tip, operation: ?t.Operation) ?OffBranch {
            return switch (tip) {
                .branch => null,
                .unborn => .unborn,
                .detached => if (operation == .rebase) .rebasing else .detached,
            };
        }

        /// The reason of `Why` of the same name as `off`.
        fn offReason(comptime Why: type, off: OffBranch) Why {
            return switch (off) {
                inline else => |o| @field(Why, @tagName(o)),
            };
        }

        /// The remote's button: what it does is the route's (`RemoteAction.Route`). Without a remote
        /// it adds one, and on a branch without a commit it fetches, as GitHub Desktop's does; on a
        /// detached HEAD it says "Publish branch", dimmed, as GitHub Desktop's `detachedHeadButton`.
        pub fn canUseRemote(
            view: ?View,
            remoteStatus: t.RemoteStatus,
            tip: t.Tip,
            operation: ?t.Operation,
            open: bool,
        ) uim.Holds(t.RemoteActionWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (remoteStatus == .busy) return .{ .no = .busy };
            if (remoteStatus == .noRemote) return .yes;
            return switch (offBranch(tip, operation) orelse return .yes) {
                .unborn => .yes,
                .rebasing => .{ .no = .rebasing },
                .detached => .{ .no = .detached },
            };
        }

        /// Sync Issues of the area Issues, which a repository open shows: with a remote, while no
        /// call of the remote runs.
        pub fn canSyncIssues(remoteStatus: t.RemoteStatus) uim.Holds(t.SyncIssuesWithheld) {
            return switch (remoteStatus) {
                .noRemote => .{ .no = .noRemote },
                .busy => .{ .no = .busy },
                else => .yes,
            };
        }

        pub fn canFetch(view: ?View, remoteStatus: t.RemoteStatus, open: bool) uim.Holds(t.FetchWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            return switch (remoteStatus) {
                .noRemote => .{ .no = .noRemote },
                .busy => .{ .no = .busy },
                else => .yes,
            };
        }

        /// Pull needs the branch published, which GitHub Desktop's `hasPublishedBranch` is only on
        /// a branch with a commit.
        pub fn canPull(
            view: ?View,
            remoteStatus: t.RemoteStatus,
            tip: t.Tip,
            operation: ?t.Operation,
            open: bool,
        ) uim.Holds(t.PullWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            switch (remoteStatus) {
                .noRemote => return .{ .no = .noRemote },
                .busy => return .{ .no = .busy },
                else => {},
            }
            if (offBranch(tip, operation)) |off| return .{ .no = offReason(t.PullWithheld, off) };
            return switch (remoteStatus) {
                .behind, .diverged => .yes,
                .unpublishedBranch => .{ .no = .unpublished },
                .upToDate => .{ .no = .upToDate },
                .ahead => .{ .no = .ahead },
                .noRemote, .busy => unreachable,
            };
        }

        /// Push adds a remote, publishes or pushes, on a branch with a commit alone, as GitHub
        /// Desktop's menu offers it.
        pub fn canPush(
            view: ?View,
            remoteStatus: t.RemoteStatus,
            tip: t.Tip,
            operation: ?t.Operation,
            open: bool,
        ) uim.Holds(t.PushWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (offBranch(tip, operation)) |off| return .{ .no = offReason(t.PushWithheld, off) };
            return switch (remoteStatus) {
                .ahead, .unpublishedBranch, .noRemote => .yes,
                .busy => .{ .no = .busy },
                .upToDate => .{ .no = .upToDate },
                .behind => .{ .no = .behind },
                .diverged => .{ .no = .diverged },
            };
        }

        /// HEAD is on a branch without a commit: the remote's button fetches, as GitHub Desktop's
        /// does.
        pub fn tipUnborn(tip: t.Tip) bool {
            return tip == .unborn;
        }

        pub fn remoteDiverged(remoteStatus: t.RemoteStatus, open: bool) bool {
            return open and remoteStatus == .diverged;
        }

        pub fn branchUnpublished(remoteStatus: t.RemoteStatus, open: bool) bool {
            return open and remoteStatus == .unpublishedBranch;
        }

        pub fn actsOnLocalBranch(view: View, open: bool) bool {
            return open and view != .RemoteBranchContextMenu;
        }

        // What takes a local branch, the one of a row's menu, else the current one: over the menu of a
        // remote's branch it holds for no value, so it can't hold there, and its item is absent with
        // no reason. A row's menu names a branch with a commit, which `tip` doesn't say.

        /// New Branch… needs a commit to start the branch at, and no rebase that waits, as GitHub
        /// Desktop's `create-branch` item.
        pub fn canCreateBranch(
            view: View,
            tip: t.Tip,
            operation: ?t.Operation,
            open: bool,
        ) uim.Holds(t.CreateBranchWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (view == .RemoteBranchContextMenu) return .{ .no = .unborn };
            if (operation == .rebase) return .{ .no = .rebasing };
            if (tip == .unborn) return .{ .no = .unborn };
            return .yes;
        }

        /// The current branch can't be renamed off a branch with a commit, nor where it is the
        /// default branch and published, as GitHub Desktop's `rename-branch` item; a row's menu
        /// renames its branch, as GitHub Desktop's menu of a branch does.
        pub fn canRenameBranch(
            view: View,
            actsOnDefaultBranch: bool,
            published: bool,
            tip: t.Tip,
            operation: ?t.Operation,
            open: bool,
        ) uim.Holds(t.RenameBranchWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (view == .RemoteBranchContextMenu) return .{ .no = .detached };
            if (view == .BranchContextMenu) return .yes;
            if (offBranch(tip, operation)) |off| return .{ .no = offReason(t.RenameBranchWithheld, off) };
            if (actsOnDefaultBranch and published) return .{ .no = .defaultPublished };
            return .yes;
        }

        /// The default branch can't be deleted, nor the current branch off a branch with a commit, as
        /// GitHub Desktop's `delete-branch` item.
        pub fn canDeleteBranch(
            view: View,
            actsOnDefaultBranch: bool,
            tip: t.Tip,
            operation: ?t.Operation,
            open: bool,
        ) uim.Holds(t.DeleteBranchWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (actsOnDefaultBranch or view == .RemoteBranchContextMenu) return .{ .no = .defaultBranch };
            if (view == .BranchContextMenu) return .yes;
            if (offBranch(tip, operation)) |off| return .{ .no = offReason(t.DeleteBranchWithheld, off) };
            return .yes;
        }

        /// Merge and Squash and Merge act on the current branch, which is one with a commit, as
        /// GitHub Desktop's items need `onBranch`, and git refuses them while a merge or a
        /// cherry-pick waits (`mergeRefused`).
        pub fn onBranchWithCommit(
            view: View,
            tip: t.Tip,
            operation: ?t.Operation,
            open: bool,
        ) uim.Holds(t.MergeWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (offBranch(tip, operation)) |off| return .{ .no = offReason(t.MergeWithheld, off) };
            if (mergeRefused(operation)) return .{ .no = .waiting };
            return .yes;
        }

        /// Rebase acts on the current branch, which is one with a commit, and while nothing waits
        /// (`rewriteRefused`).
        pub fn canRebaseBranch(
            view: View,
            tip: t.Tip,
            operation: ?t.Operation,
            open: bool,
        ) uim.Holds(t.MergeWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (offBranch(tip, operation)) |off| return .{ .no = offReason(t.MergeWithheld, off) };
            if (rewriteRefused(operation)) return .{ .no = .waiting };
            return .yes;
        }

        /// git refuses a merge while a merge or a cherry-pick waits, and while conflicted files are
        /// left; it merges beside a revert and a `git am` that wait (test/exec_test.zig, "while
        /// another waits").
        fn mergeRefused(operation: ?t.Operation) bool {
            return switch (operation orelse return false) {
                .merge, .cherryPick, .conflictsLeft => true,
                .rebase, .revert, .am => false,
            };
        }

        /// A rebase, a reorder, a squash and a cherry-pick can't start while anything waits: git
        /// refuses them, or starts them beside what waits, which it then drops or keeps waiting
        /// with a step it can't take, as a squash that can't amend beside a cherry-pick
        /// (test/exec_test.zig, "while another waits"). GitHub Desktop's history offers none of
        /// them while a merge, a rebase or a cherry-pick waits (docs/decisions.md).
        fn rewriteRefused(operation: ?t.Operation) bool {
            return operation != null;
        }

        /// The current branch is one with a commit, and not the default branch: it is updated from
        /// the default branch, as GitHub Desktop's item needs `onBranch`, by a merge, which git
        /// refuses while a merge or a cherry-pick waits.
        pub fn branchIsNotDefault(branchIsDefault: bool, tip: t.Tip, operation: ?t.Operation, open: bool) bool {
            return open and tip == .branch and !branchIsDefault and !mergeRefused(operation);
        }

        /// A branch is selected, by a row's menu or by the history, and it is not the current one.
        pub fn selectedNotCheckedOut(selectedIsCurrent: ?bool, open: bool) bool {
            return open and selectedIsCurrent == false;
        }

        pub fn canCompareBranch(showsOther: bool, hasOtherBranch: bool) uim.Holds(t.CompareWithheld) {
            if (showsOther) return .{ .no = .showsOther };
            if (!hasOtherBranch) return .{ .no = .noOtherBranch };
            return .yes;
        }

        pub fn historyComparable(view: ?View, showsOther: bool, hasOtherBranch: bool) bool {
            return view == .HistoryView and canCompareBranch(showsOther, hasOtherBranch).holds();
        }

        /// Commits of a branch not checked out were dropped into the list or on a commit: a reorder or
        /// a squash would write the current branch, which is not the one they are on (ADR 0215).
        pub fn droppedInOtherBranch(payload: Payload, showsOther: bool) bool {
            if (!showsOther) return false;
            return switch (payload) {
                .CommitDrag => |p| p.dropTarget != .branch,
                else => false,
            };
        }

        pub fn hasChanges(value: bool, open: bool) bool {
            return open and value;
        }

        pub fn operationInProgress(operation: ?t.Operation, open: bool) bool {
            return open and operation != null;
        }

        /// A merge, rebase, cherry-pick, revert or `git am` waits: the conflicts a command left that
        /// is over, such as a stash pop, have nothing to abort, as GitHub Desktop offers none for them
        /// (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
        pub fn canAbort(operation: ?t.Operation, open: bool) bool {
            const waiting = operation orelse return false;
            return open and waiting != .conflictsLeft;
        }

        /// The top view holds a path, of the repository open: one that holds none, or holds it null,
        /// doesn't call it.
        pub fn hasPath(_: []const u8, open: bool) bool {
            return open;
        }

        /// That file opens in the diff tool the settings name: with none named, no file's menu
        /// offers it, and the menu bar's item is off (docs/decisions.md). It is a file of the
        /// changes or of the commits selected, of their lists, their menus or the gutter of their
        /// diff: a file of the stash or of the area Files has nothing to be compared with.
        pub fn fileForDiffTool(view: ?View, _: []const u8, open: bool, of: ?t.FileOf, tool: ?t.Program) bool {
            const compared = if (view) |shown| switch (shown) {
                .ChangesView, .ChangedFileContextMenu, .HistoryView, .CommittedFileContextMenu => true,
                .DiffGutterContextMenu => of == .working or of == .commit,
                else => false,
            } else false;
            return compared and open and tool != null;
        }

        /// The settings name a merge tool, which a conflicted file opens in.
        pub fn mergeToolChosen(tool: ?t.Program) bool {
            return tool != null;
        }

        /// The file of the menu of a changed file has an extension to ignore.
        pub fn pathHasExtension(path: []const u8) bool {
            const named: t.Path = .{ .path = path };
            return named.extension() != null;
        }

        // What fails for the whole history comes first, the commit last: commits moved by the
        // keyboard, then the history of a branch not checked out, then the comparison. The commit is
        // the menu's, or the one the history has selected, which the menu bar's item is given: none
        // while none or several are (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).

        /// A commit is named, and none is moved by the keyboard.
        pub fn oneCommitSelected(sha: ?[]const u8, isMoving: bool) uim.Holds(t.OneCommitWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (sha == null) return .{ .no = .notOne };
            return .yes;
        }

        /// A commit is named, of the history of the current branch. git refuses a revert while
        /// conflicted files are left, and reverts beside an operation that waits
        /// (test/exec_test.zig, "while another waits").
        pub fn oneCommitOfCurrentSelected(
            sha: ?[]const u8,
            showsOther: bool,
            isMoving: bool,
            operation: ?t.Operation,
        ) uim.Holds(t.RevertWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (operation == .conflictsLeft) return .{ .no = .waiting };
            if (showsOther) return .{ .no = .otherBranch };
            if (sha == null) return .{ .no = .notOne };
            return .yes;
        }

        /// A commit is named to pick, and none is moved by the keyboard, while nothing waits
        /// (`rewriteRefused`).
        pub fn canCherryPick(
            sha: ?[]const u8,
            isMoving: bool,
            operation: ?t.Operation,
        ) uim.Holds(t.CherryPickWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (rewriteRefused(operation)) return .{ .no = .waiting };
            if (sha == null) return .{ .no = .notOne };
            return .yes;
        }

        /// The commits selected can be moved by the keyboard, as `commitReorderable` holds of the
        /// commit of a menu.
        pub fn selectedCommitsReorderable(
            commits: u32,
            rewritable: bool,
            isComparing: bool,
            isSearching: bool,
            ofFile: bool,
            byAuthor: bool,
            showsOther: bool,
            isMoving: bool,
            operation: ?t.Operation,
        ) uim.Holds(t.ReorderWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (rewriteRefused(operation)) return .{ .no = .waiting };
            if (showsOther) return .{ .no = .otherBranch };
            if (isComparing) return .{ .no = .comparing };
            if (ofFile) return .{ .no = .fileHistory };
            if (byAuthor) return .{ .no = .byAuthor };
            if (isSearching) return .{ .no = .searching };
            if (commits == 0) return .{ .no = .noneSelected };
            if (!rewritable) return .{ .no = .notRewritable };
            return .yes;
        }

        /// The rebase writes again a commit the upstream holds, and Settings › Prompts says to
        /// confirm a force push: it warns of the one it will require.
        pub fn rebaseWarnsOfForcePush(rewritesUpstream: bool, promptIsOn: bool) bool {
            return rewritesUpstream and promptIsOn;
        }

        /// The comparison's button rebases onto the compared branch, and the rebase warns of the
        /// force push it will require, as `rebaseWarnsOfForcePush`.
        pub fn compareRebaseWarnsOfForcePush(
            strategy: t.MergeStrategy,
            rewritesUpstream: bool,
            promptIsOn: bool,
        ) bool {
            return strategy == .rebase and rewritesUpstream and promptIsOn;
        }

        /// A reorder or a squash writes again a commit the upstream holds, and Settings › Prompts
        /// says to confirm a force push: of the commits a drag dropped, the oldest of them or the
        /// commit it dropped them on or right before; without them, of those moved by the keyboard.
        pub fn rewriteWarnsOfForcePush(dropped: ?bool, dropTarget: ?bool, moved: bool, promptIsOn: bool) bool {
            if (!promptIsOn) return false;
            const of_dropped = dropped orelse return moved;
            return of_dropped or dropTarget == true;
        }

        /// The amend writes again HEAD, which a remote holds, and Settings › Prompts says to
        /// confirm a force push: it warns of the one it will require.
        pub fn amendWarnsOfForcePush(rewritesPushed: bool, promptIsOn: bool) bool {
            return rewritesPushed and promptIsOn;
        }

        /// The message of the one commit named can be edited: a reorder could write it again, as
        /// `commitReorderable` holds of the commit of a menu.
        pub fn canEditMessage(
            sha: ?[]const u8,
            rewritable: ?bool,
            isComparing: bool,
            isSearching: bool,
            ofFile: bool,
            byAuthor: bool,
            showsOther: bool,
            isMoving: bool,
            operation: ?t.Operation,
        ) uim.Holds(t.EditMessageWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (rewriteRefused(operation)) return .{ .no = .waiting };
            if (showsOther) return .{ .no = .otherBranch };
            if (isComparing) return .{ .no = .comparing };
            if (ofFile) return .{ .no = .fileHistory };
            if (byAuthor) return .{ .no = .byAuthor };
            if (isSearching) return .{ .no = .searching };
            if (sha == null) return .{ .no = .notOne };
            if (rewritable != true) return .{ .no = .afterMerge };
            return .yes;
        }

        /// The changes included can be committed as a `fixup!` or a `squash!` of the one commit
        /// named, of the current branch, as `canCommit` holds of a commit: no amend runs, something
        /// is included or an empty commit allowed, and nothing waits, as no rewrite starts beside
        /// it (`rewriteRefused`). An autosquash writes it and those after it again, as a reorder
        /// does: none is a merge.
        pub fn canCommitFixup(
            sha: ?[]const u8,
            rewritable: ?bool,
            showsOther: bool,
            isMoving: bool,
            operation: ?t.Operation,
            isAmending: bool,
            hasIncludedChanges: bool,
            allowEmptyCommit: bool,
        ) uim.Holds(t.FixupWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (rewriteRefused(operation)) return .{ .no = .waiting };
            if (showsOther) return .{ .no = .otherBranch };
            if (sha == null) return .{ .no = .notOne };
            if (isAmending) return .{ .no = .amending };
            if (!(hasIncludedChanges or allowEmptyCommit)) return .{ .no = .nothingIncluded };
            if (rewritable != true) return .{ .no = .pastMerge };
            return .yes;
        }

        /// The loaded commits of the current branch hold a `fixup!` or a `squash!` commit to fold
        /// in, and nothing waits, as no rewrite starts beside it (`rewriteRefused`).
        pub fn canAutosquash(
            hasFixups: bool,
            showsOther: bool,
            isMoving: bool,
            operation: ?t.Operation,
        ) uim.Holds(t.AutosquashWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (rewriteRefused(operation)) return .{ .no = .waiting };
            if (showsOther) return .{ .no = .otherBranch };
            if (!hasFixups) return .{ .no = .noFixups };
            return .yes;
        }

        /// The autosquash writes again a commit the upstream holds, and Settings › Prompts says to
        /// confirm a force push: it warns of the one it will require.
        pub fn autosquashWarnsOfForcePush(rewritesUpstream: bool, promptIsOn: bool) bool {
            return rewritesUpstream and promptIsOn;
        }

        /// A restack can start: a repository is open, nothing waits, as no rewrite starts beside it
        /// (`rewriteRefused`), and the app core holds nothing that keeps it from it
        /// (`WindowState.repo.restack`).
        pub fn canRestack(
            view: ?View,
            withheld: ?t.RestackHeld,
            operation: ?t.Operation,
            open: bool,
        ) uim.Holds(t.RestackWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (rewriteRefused(operation)) return .{ .no = .waiting };
            if (withheld) |why| return .{ .no = switch (why) {
                inline else => |reason| @field(t.RestackWithheld, @tagName(reason)),
            } };
            return .yes;
        }

        /// Set Up Git-Flow… needs a branch with a commit, which its development branch starts from,
        /// and a repository not set up yet; Edit Git-Flow… one that is
        /// (docs/adr/0300-branches-follow-a-workflow.md).
        pub fn canSetUpGitFlow(setUp: bool, tip: t.Tip, open: bool) bool {
            return open and !setUp and tip == .branch;
        }

        pub fn gitFlowSetUp(setUp: bool, open: bool) bool {
            return open and setUp;
        }

        /// A Start of git-flow makes a branch as New Branch… does: not while a rebase waits.
        pub fn canStartGitFlowBranch(setUp: bool, operation: ?t.Operation, open: bool) bool {
            return open and setUp and operation != .rebase;
        }

        /// A Finish of git-flow merges as a merge does: not while anything waits.
        pub fn canFinishGitFlowBranch(kind: ?t.GitFlowKind, operation: ?t.Operation, open: bool) bool {
            return open and operation == null and kind != null;
        }

        /// The restack writes again a branch a remote has, and Settings › Prompts says to confirm a
        /// force push: it warns of the one it will require.
        pub fn restackWarnsOfForcePush(rewritesUpstream: bool, promptIsOn: bool) bool {
            return rewritesUpstream and promptIsOn;
        }

        /// The edit of a commit's message writes again a commit a remote holds, and Settings ›
        /// Prompts says to confirm a force push: it warns of the one it will require.
        pub fn editWarnsOfForcePush(rewritesPushed: ?bool, promptIsOn: bool) bool {
            return rewritesPushed == true and promptIsOn;
        }

        /// The commit whose message is edited is older than HEAD, and changes of the working tree
        /// are in the way of the rebase that writes it again: they are stashed first, as
        /// `changesOnBranch` stashes them. HEAD's message is amended over them.
        pub fn editsOlderOverChanges(
            head: ?bool,
            view: ?View,
            changes: bool,
            conflicted: bool,
            operation: ?t.Operation,
            tip: t.Tip,
            open: bool,
        ) bool {
            if (head != false) return false;
            return changesOnBranch(view, changes, conflicted, operation, tip, open) == .yes;
        }

        /// The warning of a force push was of an edit of HEAD's message, which runs over changes.
        pub fn editsHeadMessage(stashFor: t.StashFor, head: ?bool) bool {
            return stashFor == .editMessage and head == true;
        }

        /// The top view holds a commit's sha, of the repository open: one that holds none doesn't call
        /// it.
        pub fn hasSha(_: []const u8, open: bool) bool {
            return open;
        }

        /// The menu of a diff's gutter is over a change of the working tree: it names no commit.
        pub fn linesOfWorkingTree(sha: ?[]const u8) bool {
            return sha == null;
        }

        /// A tag points at the commit named.
        pub fn commitHasTag(sha: ?[]const u8, tagged: ?bool, isMoving: bool) uim.Holds(t.TagWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (sha == null) return .{ .no = .notOne };
            if (tagged != true) return .{ .no = .untagged };
            return .yes;
        }

        /// The diff of a file is shown in this view, and lines of its file it doesn't show can be shown
        /// there: in the view that shows it, or in the menu over its text. The stash view expands
        /// nothing (docs/adr/index.md#0102).
        pub fn diffCanExpand(view: View, of: ?t.FileOf, canExpand: bool) bool {
            const shown = of orelse return false;
            if (!canExpand or shown == .stash) return false;
            return view == .DiffTextContextMenu or showsDiffOf(view, shown);
        }

        /// The diff shown was asked for whole, and the lines around its hunks can be hidden again: in
        /// the view that shows it, or in the menu over its text, as `diffCanExpand`.
        pub fn diffExpandedWhole(view: View, of: ?t.FileOf, whole: bool) bool {
            return diffCanExpand(view, of, whole);
        }

        /// The diff of a file is shown in this view, the one of the file's kind.
        pub fn diffShown(view: View, of: ?t.FileOf) bool {
            return showsDiffOf(view, of orelse return false);
        }

        /// The text of the diff of a file is in this view: the view that shows it, or the menu over
        /// its text.
        pub fn diffTextShown(view: View, of: ?t.FileOf) bool {
            const shown = of orelse return false;
            return view == .DiffTextContextMenu or showsDiffOf(view, shown);
        }

        /// Text of the diff of a file is selected, in the view that shows it or the menu over its text.
        pub fn diffTextSelected(view: View, of: ?t.FileOf, selected: bool) bool {
            return selected and diffTextShown(view, of);
        }

        /// The diff of a file of one commit is shown in this view, the history: the menu of its gutter
        /// names that commit
        /// (docs/adr/index.md#0190).
        pub fn diffOfOneCommitShown(view: View, of: ?t.FileOf, oneCommit: bool) bool {
            return oneCommit and of == .commit and showsDiffOf(view, .commit);
        }

        /// The view shows the diff of an image with both its versions, which are compared.
        pub fn imagesCompared(view: View, of: ?t.FileOf, compared: bool) bool {
            return compared and showsDiffOf(view, of orelse return false);
        }

        /// The lines of the diff of a change can be picked, and the changes view shows it
        /// (docs/adr/index.md#0112).
        pub fn diffSelectable(view: View, selectable: bool) bool {
            return selectable and view == .ChangesView;
        }

        /// There is something to commit, and no file is conflicted but those resolved by hand, which
        /// the commit adds: git commits no index that holds a conflict (docs/adr/index.md#0107).
        pub fn canCommit(
            isAmending: bool,
            hasIncludedChanges: bool,
            allowEmptyCommit: bool,
            unresolved: bool,
        ) uim.Holds(t.CommitWithheld) {
            if (unresolved) return .{ .no = .conflicted };
            if (!(isAmending or hasIncludedChanges or allowEmptyCommit)) return .{ .no = .nothingIncluded };
            return .yes;
        }

        pub fn canUndoCommit(value: bool) bool {
            return value;
        }

        pub fn amending(value: bool) bool {
            return value;
        }

        pub fn comparing(value: bool) bool {
            return value;
        }

        /// A comparison is shown, and the compared branch has commits to bring into the current one.
        /// The comparison's button merges, squashes or rebases by the strategy picked, as Merge,
        /// Squash and Merge and Rebase do (`mergeRefused`, `rewriteRefused`). git refuses to merge
        /// a branch with no commit in common with the current one, and rebases onto it, as GitHub
        /// Desktop's comparison offers it.
        pub fn canMergeCompared(
            isComparing: bool,
            compareBehind: bool,
            compareUnrelated: bool,
            strategy: t.MergeStrategy,
            operation: ?t.Operation,
        ) uim.Holds(t.MergeComparedWithheld) {
            if (!isComparing) return .{ .no = .notComparing };
            const refused = if (strategy == .rebase) rewriteRefused(operation) else mergeRefused(operation);
            if (refused) return .{ .no = .waiting };
            if (!compareBehind) return .{ .no = .nothingBehind };
            if (compareUnrelated and strategy != .rebase) return .{ .no = .unrelated };
            return .yes;
        }

        pub fn worktreeRemovable(removable: bool) bool {
            return removable;
        }

        /// The submodule of a row or of its menu is initialized: Open in New Window is offered.
        pub fn submoduleInitialized(initialized: bool) bool {
            return initialized;
        }

        /// The worktree of a row's menu is not the one open: Switch to Worktree is offered (ADR 0225).
        pub fn worktreeNotOpen(open: bool) bool {
            return !open;
        }

        /// The branch of a row's menu is pinned to the top of the sidebar: Unpin is offered
        /// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
        pub fn branchPinned(pinned: bool) bool {
            return pinned;
        }

        /// The branch of a row's menu is not pinned: Pin is offered.
        pub fn branchNotPinned(pinned: bool) bool {
            return !pinned;
        }

        /// The file of the menu of a changed file is a change the status holds.
        pub fn changedFileListed(open: bool, changed: bool) bool {
            return open and changed;
        }

        /// The file of the menu of a file of commits is one the history lists of those selected.
        pub fn commitFileListed(open: bool, listed: bool) bool {
            return open and listed;
        }

        /// The commit of the menu of a commit is one the history lists.
        pub fn commitListed(open: bool, listed: bool) bool {
            return open and listed;
        }

        /// The menu of an entry of the reflog is of a commit the reflog read holds.
        pub fn entryListed(open: bool, held: bool) bool {
            return open and held;
        }

        /// An entry of the reflog is named: the one selected, which the menu bar's item is given.
        pub fn entrySelected(sha: ?[]const u8) uim.Holds(t.EntryWithheld) {
            return if (sha == null) .{ .no = .noEntry } else .yes;
        }

        /// An entry of the reflog is named, and nothing waits, which git refuses a reset --keep in
        /// the middle of.
        pub fn canResetToEntry(sha: ?[]const u8, operation: ?t.Operation) uim.Holds(t.ResetToEntryWithheld) {
            if (operation != null) return .{ .no = .waiting };
            if (sha == null) return .{ .no = .noEntry };
            return .yes;
        }

        /// Nothing waits: no merge, rebase, cherry-pick, revert or `git am`, and no conflicts a
        /// command left.
        pub fn nothingWaits(operation: ?t.Operation, open: bool) bool {
            return open and operation == null;
        }

        /// The rows of the menu of a diff's gutter are of the diff shown: of a change of the working
        /// tree where the menu names no commit, and else of a file of the one commit it names.
        pub fn gutterRowsShown(open: bool, of: ?t.FileOf, file: bool, commit: ?bool, row: bool) bool {
            const diff = if (commit) |shown| shown else of == .working;
            return open and diff and file and row;
        }

        /// The worktree `worktree.select` names is the one open: nothing changes (ADR 0225).
        pub fn worktreeShown(open: ?bool) bool {
            return open == true;
        }

        pub fn historyHasMore(hasMore: bool) bool {
            return hasMore;
        }

        /// The history shows the details of one commit with a description, which a shell measures.
        pub fn descriptionShown(shown: bool) bool {
            return shown;
        }

        /// The description shown has its button: it is expanded, or longer than its box collapsed.
        pub fn descriptionToggles(toggles: bool) bool {
            return toggles;
        }

        pub fn hasStash(value: bool) bool {
            return value;
        }

        /// The review of the branches has a branch picked: its Delete is offered.
        pub fn reviewHasPicks(picked: bool) bool {
            return picked;
        }

        /// The issue selected is open, and no issue under it is.
        pub fn canCloseIssue(selected: ?t.IssueState, openSubIssues: bool) uim.Holds(t.CloseIssueWithheld) {
            const state = selected orelse return .{ .no = .noIssue };
            if (state == .closed) return .{ .no = .closed };
            if (openSubIssues) return .{ .no = .openSubIssues };
            return .yes;
        }

        /// The issues were read, and their workflow states are not git's config's. A window has a
        /// working tree open, whose `.gitissuez` holds them, so none is withheld for want of one.
        pub fn canEditColumns(workflowSource: ?t.WorkflowSource) uim.Holds(t.EditColumnsWithheld) {
            const source = workflowSource orelse return .{ .no = .unread };
            return if (source == .gitConfig) .{ .no = .overridden } else .yes;
        }

        /// The issue selected is closed, and no issue above it is.
        pub fn canReopenIssue(selected: ?t.IssueState, closedAbove: bool) uim.Holds(t.ReopenIssueWithheld) {
            const state = selected orelse return .{ .no = .noIssue };
            if (state == .open) return .{ .no = .open };
            if (closedAbove) return .{ .no = .closedAbove };
            return .yes;
        }

        /// A relation: a stash is only there while HEAD is on a branch with a commit, as git
        /// names one only there (ADR 0247).
        pub fn stashOnBranch(stash: bool, tip: t.Tip) bool {
            return !stash or tip == .branch;
        }

        /// A relation: a file the status lists as changed is a change of the repository. The file
        /// of a view that holds none is no change.
        pub fn changedFileIsChange(changed: ?bool, changes: bool) bool {
            return changed != true or changes;
        }

        /// The working tree has changes git can stash, and HEAD is on a branch with a commit, which
        /// alone has a stash (ADR 0247): no file is conflicted, and nothing waits, as GitHub Desktop's
        /// `stash-all-changes` item needs no conflicts and no rebase. A route that stashes first
        /// reads it too.
        pub fn changesOnBranch(
            view: ?View,
            changes: bool,
            conflicted: bool,
            operation: ?t.Operation,
            tip: t.Tip,
            open: bool,
        ) uim.Holds(t.StashWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (!changes) return .{ .no = .noChanges };
            if (conflicted) return .{ .no = .conflicted };
            if (operation != null) return .{ .no = .waiting };
            if (tip != .branch) return .{ .no = .notOnBranch };
            return .yes;
        }

        /// Stash File names a changed file, the one its menu is of or the one the changes have
        /// selected, and the changes can be stashed, as `changesOnBranch` holds: with no file named,
        /// the menu bar's item doesn't call it (docs/decisions.md).
        pub fn fileStashable(
            _: []const u8,
            view: ?View,
            changes: bool,
            conflicted: bool,
            operation: ?t.Operation,
            tip: t.Tip,
            open: bool,
        ) bool {
            return changesOnBranch(view, changes, conflicted, operation, tip, open) == .yes;
        }

        /// Create Patch… writes the changes a commit would take: some are included, none is
        /// conflicted and nothing waits, as the index of an operation that waits is no change of the
        /// person's (docs/decisions.md).
        pub fn changesPatchable(
            view: ?View,
            open: bool,
            included: bool,
            conflicted: bool,
            operation: ?t.Operation,
        ) uim.Holds(t.ChangesPatchWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (!included) return .{ .no = .nothingIncluded };
            return switch (patchApplicable(view, open, conflicted, operation)) {
                .yes => .yes,
                .no => |why| .{ .no = switch (why) {
                    .noRepository => .noRepository,
                    .conflicted => .conflicted,
                    .waiting => .waiting,
                } },
            };
        }

        /// Apply Patch… applies a patch to the working tree, or as commits: none is conflicted and
        /// nothing waits, as `git am` of a patch would stop in the middle of what waits.
        pub fn patchApplicable(
            view: ?View,
            open: bool,
            conflicted: bool,
            operation: ?t.Operation,
        ) uim.Holds(t.ApplyPatchWithheld) {
            if (noneOpen(view, open)) return .{ .no = .noRepository };
            if (conflicted) return .{ .no = .conflicted };
            if (operation != null) return .{ .no = .waiting };
            return .yes;
        }

        /// Stash Checked Files: the changes can be stashed, as `changesOnBranch` holds, and some
        /// changed files are included in the next commit, whole or in part, and not all of them,
        /// which Stash All Changes stashes (docs/decisions.md).
        pub fn checkedStashable(
            view: ?View,
            changes: bool,
            conflicted: bool,
            operation: ?t.Operation,
            tip: t.Tip,
            open: bool,
            included: bool,
            excluded: bool,
        ) uim.Holds(t.StashCheckedWithheld) {
            switch (changesOnBranch(view, changes, conflicted, operation, tip, open)) {
                .yes => {},
                .no => |why| return .{ .no = switch (why) {
                    inline else => |reason| @field(t.StashCheckedWithheld, @tagName(reason)),
                } },
            }
            if (!included) return .{ .no = .noneChecked };
            if (!excluded) return .{ .no = .allChecked };
            return .yes;
        }

        /// HEAD is detached, or on a branch without a commit: no stash is made (ADR 0247).
        pub fn notOnBranch(tip: t.Tip) bool {
            return tip != .branch;
        }

        /// The working tree has changes a stash can take before a rewrite: on a branch with a commit,
        /// with no file conflicted and nothing waiting, as `changesOnBranch` holds.
        fn stashable(changes: bool, conflicted: bool, operation: ?t.Operation, tip: t.Tip) bool {
            return changes and !conflicted and operation == null and tip == .branch;
        }

        /// The switch dialog's choice leaves the changes, and the branch has a stash, which the new one
        /// overwrites (ADR 0247).
        pub fn leavesChangesOverStash(payload: Payload, stash: bool) bool {
            return stash and choseToLeaveChanges(payload);
        }

        /// The top view is the question that stashes the changes before a rewrite (ADR 0247).
        pub fn askedToStash(view: ?View) bool {
            return view == .StashBeforeRebaseDialog;
        }

        /// The conflicted files are those a restore of the stash left, and nothing waits
        /// (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
        pub fn restoreConflicted(operation: ?t.Operation) bool {
            return operation == .conflictsLeft;
        }

        /// The commit named is HEAD, of the history of the current branch: it is amended.
        pub fn commitIsHead(
            sha: ?[]const u8,
            head: ?bool,
            showsOther: bool,
            isMoving: bool,
        ) uim.Holds(t.AmendWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (showsOther) return .{ .no = .otherBranch };
            if (sha == null or head != true) return .{ .no = .notHead };
            return .yes;
        }

        /// No remote holds the commit named, of the history of the current branch: it is reset to.
        pub fn commitNotPushed(
            sha: ?[]const u8,
            pushed: ?bool,
            showsOther: bool,
            isMoving: bool,
        ) uim.Holds(t.ResetWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (showsOther) return .{ .no = .otherBranch };
            if (sha == null) return .{ .no = .notOne };
            if (pushed == true) return .{ .no = .pushed };
            return .yes;
        }

        /// One commit is named, and it is no merge: git writes a patch of it. Not while commits are
        /// moved by the keyboard.
        pub fn commitNotMerge(sha: ?[]const u8, merge: ?bool, isMoving: bool) uim.Holds(t.PatchWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (sha == null) return .{ .no = .notOne };
            if (merge != false) return .{ .no = .merge };
            return .yes;
        }

        /// The commit named is not HEAD: it is checked out.
        pub fn commitIsNotHead(sha: ?[]const u8, head: ?bool, isMoving: bool) uim.Holds(t.CheckoutCommitWithheld) {
            if (isMoving) return .{ .no = .moving };
            if (sha == null) return .{ .no = .notOne };
            if (head == true) return .{ .no = .head };
            return .yes;
        }

        /// A merge, rebase, cherry-pick, revert or `git am` waits, and no file is conflicted but those
        /// resolved by hand, which the continue adds, as GitHub Desktop's does; a rebase
        /// stopped at an `edit` step, once no file git tracks is changed: an untracked file stays
        /// untracked past the continue
        /// (docs/adr/index.md#0168,
        /// docs/adr/index.md#0185);
        /// a `git am` or a rebase that applies patches, once the patch it stopped at is applied
        /// (docs/adr/index.md#0177,
        /// docs/adr/index.md#0181).
        /// Each way it fails is a reason, which the app core words
        /// (docs/adr/index.md#0178).
        pub fn canContinue(
            operation: ?t.Operation,
            unresolved: bool,
            editing: bool,
            trackedChanges: bool,
            notApplied: bool,
        ) uim.Holds(t.ContinueWithheld) {
            const waiting = operation orelse return .{ .no = .nothingWaits };
            if (waiting == .conflictsLeft) return .{ .no = .conflictsLeft };
            if (unresolved) return .{ .no = .conflicted };
            if (editing and trackedChanges) return .{ .no = .changesAtEditStop };
            if (notApplied) return .{ .no = .patchNotApplied };
            return .yes;
        }

        /// A `git am` or a rebase that applies patches waits at a patch that is not applied: skipping
        /// it is offered.
        pub fn patchNotApplied(notApplied: bool) bool {
            return notApplied;
        }

        /// What waits stopped where something is left to resolve or skip: a file is conflicted, or a
        /// patch is not applied
        /// (docs/adr/index.md#0187).
        pub fn stoppedAtConflict(conflicted: bool, notApplied: bool) bool {
            return conflicted or notApplied;
        }

        pub fn welcomePending(welcomeCompleted: bool) bool {
            return !welcomeCompleted;
        }

        pub fn welcomeDone(welcomeCompleted: bool) bool {
            return welcomeCompleted;
        }

        pub fn startFailed(failed: bool) bool {
            return failed;
        }

        /// A window has a working tree open.
        pub fn anyRepositoryOpen(open: bool) bool {
            return open;
        }

        /// The repository picked is open in another window.
        pub fn repositoryElsewhere(elsewhere: bool) bool {
            return elsewhere;
        }

        pub fn notMade(made: bool) bool {
            return !made;
        }

        pub fn createsKnown(known: bool) bool {
            return known;
        }

        pub fn repositoryMissing(missing: bool) bool {
            return missing;
        }

        pub fn noRepositoryOpen(open: bool) bool {
            return !open;
        }

        /// GitDesk keeps a repository, open or not.
        pub fn hasRepositories(value: bool) bool {
            return value;
        }

        /// The commit takes a file the filter hides, and asks first
        /// (docs/adr/index.md#0153).
        pub fn commitHidesChangesAndPromptIsOn(hidesIncluded: bool, promptIsOn: bool) bool {
            return hidesIncluded and promptIsOn;
        }

        /// The working tree has changes, and the filter shows some of them.
        pub fn changesShow(changes: bool, hidesEveryFile: bool) bool {
            return changes and !hidesEveryFile;
        }

        pub fn filterHidesEveryFile(value: bool) bool {
            return value;
        }

        pub fn filterOptionOn(value: bool) bool {
            return value;
        }

        pub fn droppedOnCommitList(payload: Payload) bool {
            return (switch (payload) {
                .CommitDrag => |p| p.dropTarget == .commitList,
                else => false,
            });
        }

        pub fn droppedOnCommit(payload: Payload) bool {
            return (switch (payload) {
                .CommitDrag => |p| p.dropTarget == .commit,
                else => false,
            });
        }

        /// The dragged commits were dropped into the list just under one of themselves, onto the one
        /// commit dragged (docs/adr/index.md#0108), or on the row of the branch the history is of
        /// (`history.branch`): the current one in History and in a comparison, where GitHub Desktop
        /// does nothing either (docs/decisions.md, docs/adr/index.md#0215). Nothing moves.
        pub fn droppedOnItself(payload: Payload, listed: ?[]const u8) bool {
            return switch (payload) {
                .CommitDrag => |p| switch (p.dropTarget) {
                    .commitList => |place| if (place.sha) |sha| contains(p.shas, sha) else false,
                    .commit => |target| for (p.shas) |sha| {
                        if (!eql(sha, target.sha)) break false;
                    } else true,
                    .branch => |target| if (listed) |branch| eql(target.branch, branch) else false,
                },
                else => false,
            };
        }

        /// A reorder can write the commit of the view again: it is no merge and none comes after it up
        /// to HEAD. Commits are moved by the keyboard in the history, and not in a comparison, whose
        /// list is not the history the place moves in
        /// (docs/adr/index.md#0184),
        /// nor in the history of a branch not checked out (ADR 0215), nor in the commits a search
        /// found, nor while something waits (`rewriteRefused`).
        pub fn commitReorderable(
            rewritable: bool,
            isComparing: bool,
            isSearching: bool,
            showsOther: bool,
            operation: ?t.Operation,
        ) bool {
            return !isComparing and !isSearching and !showsOther and rewritable and !rewriteRefused(operation);
        }

        /// The history is searched while no comparison is shown, whose tabs are lists of their own,
        /// and no commits are moved, whose place is among the rows of the whole history.
        pub fn canSearchHistory(isComparing: bool, isMoving: bool) bool {
            return !isComparing and !isMoving;
        }

        /// The history lists the commits that changed a file, its renames followed.
        pub fn showsFileHistory(ofFile: bool) bool {
            return ofFile;
        }

        /// The history lists the commits of one person.
        pub fn showsAuthorHistory(byAuthor: bool) bool {
            return byAuthor;
        }

        pub fn moving(value: bool) bool {
            return value;
        }

        pub fn notMoving(value: bool) bool {
            return !value;
        }

        /// Commits are dragged to reorder, squash or cherry-pick them: not while they are moved by
        /// the keyboard, nor while something waits (`rewriteRefused`), as GitHub Desktop's rows
        /// are not draggable while a multi-commit operation is in progress.
        pub fn dragsCommits(isMoving: bool, operation: ?t.Operation) bool {
            return !isMoving and !rewriteRefused(operation);
        }

        pub fn placeCanGoUp(value: bool) bool {
            return value;
        }

        pub fn placeCanGoDown(value: bool) bool {
            return value;
        }

        pub fn placeByMoved(value: bool) bool {
            return value;
        }

        /// The comparison's button rebases, and the working tree has changes on a branch, which can
        /// stash them
        /// (docs/adr/index.md#0210, ADR 0247).
        pub fn rebasesOverChanges(
            strategy: t.MergeStrategy,
            changes: bool,
            conflicted: bool,
            operation: ?t.Operation,
            tip: t.Tip,
        ) bool {
            return strategy == .rebase and stashable(changes, conflicted, operation, tip);
        }

        /// The dialog that creates a branch was opened from the cherry-pick dialog, whose commit is
        /// picked onto the branch it makes.
        pub fn picksOntoNewBranch(picksCommit: ?bool) bool {
            return picksCommit == true;
        }

        /// The dialog that stashes the changes first was opened for a reorder.
        pub fn stashesForReorder(stashFor: t.StashFor) bool {
            return stashFor == .reorder;
        }

        /// The dialog that stashes the changes first was opened for a squash.
        pub fn stashesForSquash(stashFor: t.StashFor) bool {
            return stashFor == .squash;
        }

        /// The dialog that stashes the changes first was opened for an edit of a commit's message.
        pub fn stashesForEditMessage(stashFor: t.StashFor) bool {
            return stashFor == .editMessage;
        }

        /// The dialog that stashes the changes first was opened for an autosquash.
        pub fn stashesForAutosquash(stashFor: t.StashFor) bool {
            return stashFor == .autosquash;
        }

        /// The dialog that stashes the changes first was opened for a restack.
        pub fn stashesForRestack(stashFor: t.StashFor) bool {
            return stashFor == .restack;
        }

        /// The dialog that stashes the changes was opened for a rebase, onto a base or the compared branch.
        pub fn stashesForRebase(stashFor: t.StashFor) bool {
            return stashFor == .rebase or stashFor == .rebaseOntoCompared;
        }

        /// The dialog that stashes the changes was opened for a pull: one that rebases, or one whose
        /// merge they are in the way of.
        pub fn stashesForPull(stashFor: t.StashFor) bool {
            return stashFor == .pull or stashFor == .pullMerge;
        }

        /// A pull of the current branch rebases it, which git refuses over changes, and the working
        /// tree has changes on a branch with a commit, which alone has a stash
        /// (docs/adr/index.md#0210, ADR 0247).
        pub fn pullRebasesOverChanges(
            rebases: bool,
            changes: bool,
            conflicted: bool,
            operation: ?t.Operation,
            tip: t.Tip,
        ) bool {
            return rebases and stashable(changes, conflicted, operation, tip);
        }

        /// The dialog that stashes the changes was opened for a switch that leaves them (ADR 0247).
        pub fn stashesForCheckout(stashFor: t.StashFor) bool {
            return stashFor == .checkout;
        }

        /// The dialog that stashes the changes was opened for a revert they are in the way of.
        pub fn stashesForRevert(stashFor: t.StashFor) bool {
            return stashFor == .revert;
        }

        pub fn remoteAhead(remoteStatus: t.RemoteStatus) bool {
            return remoteStatus == .ahead;
        }

        pub fn noChanges(changes: bool) bool {
            return !changes;
        }

        pub fn asksOnBranchSwitch(behavior: t.BranchSwitchBehavior) bool {
            return behavior == .ask;
        }

        pub fn bringsChangesOnBranchSwitch(behavior: t.BranchSwitchBehavior) bool {
            return behavior == .bring;
        }

        pub fn choseToLeaveChanges(payload: Payload) bool {
            return (switch (payload) {
                .SwitchBranchChoice => |p| p.changes == .leave,
                else => false,
            });
        }

        pub fn promptsDiscardingChanges(value: bool) bool {
            return value;
        }

        pub fn promptsDiscardingStash(value: bool) bool {
            return value;
        }

        pub fn promptsCheckingOutCommit(value: bool) bool {
            return value;
        }

        pub fn promptsForcePushing(value: bool) bool {
            return value;
        }

        pub fn promptsUndoCommit(value: bool) bool {
            return value;
        }

        pub fn promptsRemovingWorktrees(value: bool) bool {
            return value;
        }

        pub fn promptsRemovingRepositories(value: bool) bool {
            return value;
        }

        pub fn hasRemoteAndRemoteIdle(hasRemote: bool, remoteStatus: t.RemoteStatus) bool {
            return hasRemote and remoteStatus != .busy;
        }

        pub fn repositoryOpen(open: bool) bool {
            return open;
        }

        pub fn headTreeWanted(wanted: bool) bool {
            return wanted;
        }

        pub fn templateSelected(selected: bool) bool {
            return selected;
        }

        pub fn groupSelected(selected: bool) bool {
            return selected;
        }

        pub fn customToolSelected(selected: bool) bool {
            return selected;
        }

        /// A failure of a command of git in the working tree: git failed or stopped at conflicts, its
        /// index is locked, its remote failed, or changes are in the way of a pull or a revert. Git that
        /// can't be started, a repository that is gone, and the platform's failures are not.
        pub fn failedInGit(err: ?M.ErrorInfo, open: bool) bool {
            const failed = err orelse return false;
            return open and switch (failed.name) {
                .@"Git.Failed",
                .@"Git.MergeConflict",
                .@"Repository.Locked",
                .@"Remote.Failed",
                .@"Pull.ChangesInTheWay",
                .@"Revert.ChangesInTheWay",
                => true,
                else => false,
            };
        }

        pub fn openRepositoryHasAlias(aliases: t.KnownAliases, open: bool) bool {
            return open and aliases.openHasOne();
        }

        pub fn statusUnread(unread: bool) bool {
            return unread;
        }

        // What the shell can do (ADR 0175). An action whose effect needs a case the shell can't is
        // absent, with no reason: it is not withheld, and no model shows it.

        /// The shell chooses a program, and a repository is open to open with it.
        pub fn shellChoosesProgram(can: bool, open: bool) bool {
            return can and open;
        }

        pub fn shipsCommandLineTool(ships: bool) bool {
            return ships;
        }

        // What a request from outside GitDesk shows in the window it brought to the front. A window
        // with a dialog open comes to the front with it, and shows nothing else, as a window with a
        // sheet takes nothing else on macOS.

        pub fn arrivesInWorktree(view: ?View, arrival: t.Arrival) bool {
            return arrival == .worktree and !dialogOnTop(view);
        }

        pub fn arrivesInHistory(view: ?View, arrival: t.Arrival) bool {
            return arrival == .history and !dialogOnTop(view);
        }

        pub fn arrivesToAdd(view: ?View, arrival: t.Arrival) bool {
            return arrival == .addLocal and !dialogOnTop(view);
        }

        pub fn arrivesToClone(view: ?View, arrival: t.Arrival) bool {
            return arrival == .clone and !dialogOnTop(view);
        }

        pub fn arrivesInFiles(view: ?View, arrival: t.Arrival) bool {
            return arrival == .files and !dialogOnTop(view);
        }

        fn dialogOnTop(view: ?View) bool {
            const top = view orelse return false;
            return M.definition.views[@backingInt(top)].kind == .dialog;
        }

        /// The area a payload of `area.select` names; null for another payload.
        fn areaOf(payload: Payload) ?t.Area {
            return switch (payload) {
                .AreaChoice => |choice| choice.area,
                else => null,
            };
        }

        /// Whether `view` shows the repository open in its window: a main view of it, or a menu or a
        /// popover over one. Of the views that accept the global actions, the list of repositories alone
        /// shows over the blank slate too, with none open (test/gitdesk_invariants.zig). Each requires a
        /// repository open (`of_repository`, `over_repository`), the stash by its stash.
        pub fn showsRepository(view: View) bool {
            return switch (view) {
                .ChangesView,
                .HistoryView,
                .StashView,
                .ReflogView,
                .FilesView,
                .IssuesView,
                .TreeFileContextMenu,
                .RemoteActionMenu,
                .BranchContextMenu,
                .RemoteBranchContextMenu,
                .RemoteContextMenu,
                .WorktreeContextMenu,
                .SubmoduleContextMenu,
                .ChangedFileContextMenu,
                .StashFileContextMenu,
                .CommittedFileContextMenu,
                .DiffGutterContextMenu,
                .DiffTextContextMenu,
                .CommitContextMenu,
                .ChangesFilterPopover,
                .DiffSettingsPopover,
                => true,
                else => false,
            };
        }

        /// Whether `view` is the main view that shows the diff of a file of the kind `of`.
        pub fn showsDiffOf(view: View, of: t.FileOf) bool {
            return switch (of) {
                .working => view == .ChangesView,
                .commit => view == .HistoryView,
                .stash => view == .StashView,
            };
        }
    };
}

/// Why HEAD is not on a branch with a commit, as the conditions' reasons of the same names say it.
const OffBranch = enum { rebasing, detached, unborn };

fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn contains(list: []const []const u8, wanted: []const u8) bool {
    for (list) |item| if (eql(item, wanted)) return true;
    return false;
}
