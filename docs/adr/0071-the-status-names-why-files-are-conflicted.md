# The status names why files are conflicted

A status holds the conflicted files and the operation in progress, and the conflicts dialog, the
banner, continuing and aborting read the operation. git leaves conflicted files behind two
commands that GitDesk runs and that are not a merge, a rebase or a cherry-pick: a `git revert`
that stops at a conflict, and a `git stash pop` that conflicts. After the revert git keeps
`REVERT_HEAD` and waits to be continued, as after a cherry-pick. After the stash pop it keeps
nothing: the pop is over, the files are unmerged, the stash is kept in the stash list, and
`git status` names no operation. A status that holds conflicted files and names no operation
can't say what they are for, nor what giving up does.

- **The status names why there are conflicted files.** Whenever a status holds a conflicted
  file, its `operation` is set. `Operation` is `merge`, `rebase`, `cherryPick`, `revert`, `am`
  ([ADR 0168](0168-patches-that-stop-are-named-as-such-and-a-rebase-stopped-to-edit-says-what-it-waits-for.md))
  or `conflictsLeft`.
- **A revert that stops at a conflict is an operation in progress,** like a cherry-pick. The
  status executor finds it by `REVERT_HEAD`, after the folders of a rebase,
  `CHERRY_PICK_HEAD` and `MERGE_HEAD`, and before `SQUASH_MSG`, a squash merge that waits as a
  merge ([ADR 0100](0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)), and git's
  sequencer, a cherry-pick or a revert with commits left
  ([ADR 0091](0091-commits-are-picked-in-the-order-of-the-history-and-wait-while-some-are-left.md)).
  A revert of one commit, which is what `Op.RevertCommit` asks for, keeps no sequencer.
- **Conflicted files with no git operation behind them are `conflictsLeft`:** unmerged paths a
  command left that is over, such as a `git stash pop` that conflicted. The status executor
  names it when the working tree has a conflicted file and git keeps no file or folder of an
  operation.
- **Resolving a file works as in any other case.** Taking ours or theirs checks that version out
  and adds the file, or removes it where that side deleted it
  ([ADR 0167](0167-the-status-says-what-each-side-did-to-a-conflicted-file.md)); undoing the
  choice makes the conflict again from what git keeps of it, with `git update-index --unresolve`
  and, where both sides have the file, `git checkout -m`
  ([ADR 0173](0173-the-conflicts-dialog-lists-the-files-resolved-and-undoing-is-theirs.md)),
  also after a stash pop while one of its files is still conflicted.
- **A `conflictsLeft` has nothing to continue.** Once no file is conflicted, the status names no
  operation: the state is over. The conflicts dialog offers to continue only while an operation
  that git continues waits and no file is conflicted, and to abort only while the status names
  an operation.
- **Continuing and aborting run the command of the operation git keeps.** The executors of
  `Git.Continue` and `Git.Abort` find it in the repository as the status does, and run
  `git merge`, `git rebase`, `git cherry-pick`, `git revert` or `git am` with `--continue` or
  `--abort`;
  a commit of a cherry-pick or a revert that brings nothing once resolved is skipped
  with `--skip` ([ADR 0092](0092-continuing-with-nothing-to-commit-skips-the-commit.md)); a
  `git am` and a rebase that applies patches are not skipped by continuing, and their patch
  that is not applied is skipped by an action of its own
  ([ADR 0177](0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md),
  [ADR 0181](0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md)); and a squash merge
  is committed or given up as [ADR 0100](0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)
  says. `Git.Continue` fails where git keeps no operation.
- **Giving up a `conflictsLeft` is `git reset --merge`.** It sets the index back to the last
  commit and the files the command changed with it, and keeps the changes of the working tree
  that were never added to the index. After a stash pop the working tree is as it was before
  it, and the stash is still in the stash list. What is lost: a change that was in the index
  before the pop, of any file, which the pop doesn't refuse. GitDesk itself leaves nothing in
  the index between its calls, so such a change was added outside it. A file the stash had as
  untracked stays in the working tree. A file with changes both in the index and beyond it
  makes git refuse, and nothing is given up.
- **`Op.RevertCommit` and `Op.RestoreStash` end with `Git.MergeConflict`** when their command
  stops at a conflict, as a merge does: the status read after it has conflicted files.
- **The invariant `ConflictsNeedOperation`** of the simulation holds as it is: conflicted files
  exist only while the status names an operation, the new cases counted.

## Considered options

- **Leave it to the invariant to skip such states.** The invariant would say nothing where the
  status says nothing, and the conflicts dialog would show files without an operation, whose
  abort has no command to run.
- **Drop the stash when its pop conflicts.** git keeps it so that nothing of it is lost while
  the conflicts are open; dropping it would make giving up lose the stash, and differ from what
  the user's git does in a terminal.
- **Model the stash pop as a merge.** The status would name a merge that git doesn't have:
  continuing it would run `git merge --continue`, which fails without `MERGE_HEAD`, and aborting
  it `git merge --abort`, which fails the same way.
- **Name the case after the stash.** The status reads what git keeps, and git keeps nothing of
  the stash pop; other commands leave unmerged paths the same way (`git checkout -m`,
  `git apply --3way`), and the status can't tell them apart.
- **Give up a `conflictsLeft` by checking out the conflicted files only.** The changes of the
  stash that merged without a conflict would stay in the index and the working tree, beside the
  stash that still holds them.

## Consequences

- `src/types.zig`: `Operation` has `revert` and `conflictsLeft`. The C header names them.
- `src/exec/status.zig` looks for `REVERT_HEAD` and names `conflictsLeft`. `src/exec/conflicts.zig`
  runs `Git.Revert`, `Git.StashPop`, `Git.ResolveFile`, `Git.Continue` and `Git.Abort`, which
  are routed to the executors.
- The machine's condition `canContinue` holds while an operation other than `conflictsLeft`
  waits and no file is conflicted, and at an `edit` step of a rebase, once the working tree has
  no change ([ADR 0168](0168-patches-that-stop-are-named-as-such-and-a-rebase-stopped-to-edit-says-what-it-waits-for.md));
  `operation.abort` needs `operationInProgress`.
- The fake git (`test/gitdesk_world.zig`) lets a revert and a stash pop stop at a conflict of
  their own, by the seed, and its status names the operation as the executor does. Its starting
  state and its changes from outside may leave a repository in either.
- `test/exec_test.zig` proves on real git what each command leaves, continues, resolves and
  gives up; the journeys state what the core does with each.
