# The conflicts a stash pop left are resolved, and not aborted

On `main`, Restore in Stashed Changes brings back a change to a file that a commit since the
stash changed too. The stash is dropped, as GitHub Desktop drops it, and "Resolve conflicts" shows
the file conflicted with its two choices and Close. The dialog offers Abort, whose confirmation
says "Aborting puts the conflicted files back as the last commit has them. The changes the command
left in them are lost.": the stash is gone, so what it brought back is then lost for good. The
same holds for the restore after a switch that left the changes, and after a rebase, a reorder or
a squash that stashed them, and for conflicts a stash pop in a terminal left, where git keeps the
stash.

GitHub Desktop, in `desktop/desktop` (branch `development`):

- **Knows the conflicts of a merge, a rebase and a cherry-pick only.** `ConflictState` in
  `app/src/lib/app-state.ts` is a `MergeConflictState`, a `RebaseConflictState` or a
  `CherryPickConflictState`. `getConflictState` in `app/src/lib/stores/updates/changes-state.ts`
  makes one from a rebase's internal state, from `CHERRY_PICK_HEAD`, or from `MERGE_HEAD` or
  `SQUASH_MSG`, and none for conflicted files without them: no conflicts dialog, no banner and
  no abort. The dialogs of `app/src/ui/multi-commit-operation/` and their aborts are of those
  three.
- **Takes a pop that conflicts as one that is done.** `popStashEntry` in
  `app/src/lib/git/stash.ts` drops the stash after a `git stash pop` that exits with 1 and says
  nothing on stderr, and returns; `popStashEntryCore` in `app/src/lib/stores/app-store.ts` and the
  checkout that moves the changes go on as after any pop, and `onGitStoreUpdated` there selects
  the working directory once the stash shown is gone. The files show conflicted in the list of
  changes, and are resolved there.
- **Shows the changes after a checkout that moved them.** `checkoutAndBringChanges` in
  `app-store.ts` stashes, checks out and pops where git refuses to carry the changes, and
  `onSuccessfulCheckout` then calls `_selectWorkingDirectoryFiles`, so the changes show, the
  conflicted files among them, with no dialog. It restores nothing after a checkout that fails,
  and has no stash before a rewrite.

## Decision

- **The conflicts a command left that is over have nothing to abort,** whoever popped the stash:
  "Resolve conflicts" has no Abort and no Continue, only the choices of each file, the editor, the
  command line and Close. Closed, the conflicts stay, the banner "1 conflicted file left" opens
  the dialog again, and no commit is offered while a file is conflicted. The last file resolved,
  nothing is left, and the changes are committed as any.
- **A restore of the stash that conflicts shows the changes, with no dialog,** wherever it came
  from, as GitHub Desktop shows its list of changes after such a pop: the changed files list the
  one conflicted, and the banner says "1 conflicted file left", with "View Conflicts", which
  opens "Resolve conflicts".
  - Restore from Stashed Changes: Stashed Changes is gone from the sidebar, and the Changes view
    takes its place.
  - The restore after a switch that left the changes, which runs where the switch failed
    (ADR 0218): the Switch Branch dialog closes, and "Overwrite Stash?" over it too. The branch
    is the one it was; the notice over the diff says "Couldn't switch branch: …" with git's
    words for the switch and for the restore, as no dialog says it.
  - The restore after a rebase, a reorder or a squash that stashed (ADR 0210, GitDesk's own:
    GitHub Desktop has none): their dialogs close, and the Changes view shows in place of the
    history a reorder or a squash was dropped in, as after a switch. Where the rewrite itself
    failed and the restore ran, the notice says "Couldn't rebase: …", "Couldn't reorder the
    commits: …" or "Couldn't squash the commits: …"; where the rewrite was done, there is none.
    A rewrite that stops at a conflict of its own keeps the stash, and shows "Resolve conflicts"
    over the view it was asked from (ADR 0247).
- **The dialog and the banner stay,** where GitHub Desktop shows neither: they name the files
  left conflicted, which no commit takes until they are resolved
  ([ADR 0071](index.md#0071) named why files are conflicted).
- **A pop in a terminal is no different.** GitHub Desktop has no conflict state for it either;
  git kept the stash there, and it stays.
- **`Git.Abort` fails where nothing waits,** conflicted files or not, and runs nothing: the
  executor gives up no conflicts left, and `git reset --merge` gives up only a squash merge that
  waits. A confirmation of an abort that an outside change left over such conflicts says
  "Nothing waits to be aborted.", as where nothing waits.

## Considered options

- **Abort, worded for what is lost.** The stash is dropped as the pop ends, so what it brought
  back would be lost with nothing to get it back from; GitHub Desktop offers no such loss.
- **Abort while git keeps the stash, after a pop in a terminal.** The dialog would differ by who
  popped the stash, which it doesn't show; GitHub Desktop offers no abort for either.
- **No dialog and no banner, as GitHub Desktop.** The conflicted files would show only in the
  list of changes, with the reason no commit is offered unsaid.
- **"Resolve conflicts" at once after Restore.** It would open over Stashed Changes, empty once
  the stash is dropped and gone from the sidebar, until it closes: the machine leaves a view
  whose stash is gone only while that view is on top, and can't put the changes under a dialog
  in one step.
- **"Resolve conflicts" at once after a switch or a rewrite,** over the view it was asked from.
  The same conflicts would show two ways by where the stash was popped, where GitHub Desktop
  shows its changes after every pop.
- **The error dialog of a switch or a rewrite that failed, over its dialogs, where the restore
  then conflicted.** The conflicts would wait under questions that asked for what is over; the
  notice says why it failed without them.
- **The history after a reorder or a squash whose restore conflicted.** The conflicted files and
  their banner are the changes'; the history doesn't show them.

## Consequences

- To undo: easy. The machine's condition and the view model's field go back, and the executor
  gives the conflicts up again; no log's format, setting a shell passes or effect a world
  implements changes. The C header's `gd_ConflictsModel` gains `has_abortButton`, which the macOS
  shell reads to hide the button.
- `src/machine.zig`: `operation.abort` of `ConflictsDialog` is offered where `canAbort` holds, a
  merge, a rebase, a cherry-pick, a revert or a `git am` that waits. `Op.RestoreStash` and
  `Op.StashAndCheckout` go to `ChangesView` on `Git.MergeConflict`; `StashConflict.Route`, of
  `Op.StashAndRebase`, `Op.StashAndReorder` and `Op.StashAndSquash`, goes there first where the
  condition `restoreConflicted` holds (`conflictsLeft`), and shows the conflicts dialog otherwise.
  `askedToStash` names the question before a rewrite only.
- `src/app.zig`: a call that failed, restored the stash and left conflicts (`Kept.restoring`)
  sets the window's notice; `texts.notice` words it for each operation that stashes.
- `src/types.zig`: `ConflictsModel.abortButton` is null for `conflictsLeft` and where nothing
  waits; `src/app/texts.zig` words neither.
- `src/exec/conflicts.zig`: `abortWaiting` fails without an operation that waits. The fake git
  does as the executor does; a terminal of the simulation still gives up conflicts left.
- The macOS shell hides the abort button of the conflicts dialog while the model has none.
- The row of `docs/decisions.md` names the sources above.
