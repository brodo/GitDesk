# The core sends no reorder or squash git refuses

A reorder and a squash are a rebase whose steps GitDesk writes
([ADR 0090](0090-reordering-and-squashing-is-a-rebase-whose-steps-gitdesk-writes.md)). Its
executor refuses two kinds of request before git runs: commits moved next to one of themselves
or squashed into themselves alone, which say no change, and a range that holds a merge, which
the rebase would leave out. The app core made both: a drag dropped on what it drags, and a drag
of any commit of the history, whose merges it couldn't tell.

- **Commits dropped next to or onto themselves stay where they are.** The condition
  `droppedOnItself` reads the payload: a `commit.drag` into the list just after one of the
  commits dragged, or onto a commit with no other commit dragged, and a `reorder.drag` onto one
  of those it moves. `Drag.Route` and `Reorder.Route`, which `reorder.drag` goes through, take
  it to `.stay`: no call is made, no error is shown, and `ReorderMode` stays open for the next
  drag. A squash of several commits onto one of them squashes the others into it.
- **A commit of the history says whether it is a merge:** `CommitInfo.merge`, a commit of more
  than one parent. The executor of the history reads the parents of each commit (`%P` of
  `git log`), and the fake git keeps the flag it had already.
- **The history says which commits can be written again:** `CommitInfo.rewritable`, which the
  app core adds in the copy it lists: neither the commit nor one after it up to HEAD is a
  merge. The condition `commitRewritable` says it of the commit `CommitContextMenu` names in its
  params, looked up in the state's `history.commits`, and `commit.reorder` is offered only then
  ([ADR 0166](0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md)).
- **A reorder or a squash across a merge fails before git is asked.** The app core works out the
  commits the rebase writes again as the executor does: from the oldest commit named up to
  HEAD, but for that oldest one when a reorder moves commits just after it. If a merge it has
  loaded is among them, the call fails at its first step with `Git.Failed`, "a merge is among
  the commits this would write again, and a rebase leaves merges out", and the error dialog
  shows it. A commit named that is not loaded is older than every loaded one, which are then
  all written again; a merge among the commits not loaded is the executor's to refuse.
- **The check is made when the call starts,** as for a commit
  ([ADR 0107](0107-no-commit-is-offered-while-files-are-conflicted.md)): a call that waited for
  its turn may find a merge that a pull before it made.

## Considered options

- **Refuse a drop on itself in `prepare` with `Input.Invalid`.** The user would see an error
  dialog for a drag that changed nothing, which a list that is dragged in treats as no drag.
- **Not offer `commit.drag` or `reorder.drag`.** Availability never depends on the payload, and
  a drag of any commit is a cherry-pick when it lands on a branch.
- **A count of parents on `CommitInfo`.** The app core and a shell read only whether there is
  more than one.
- **Only `merge`, and a shell that works out what can be written again.** The rule follows the
  executor's range, which is the core's to know; a shell draws what the model says.
- **Leave a drag across a merge to `.stay` as well.** The user would not learn why the drag did
  nothing; the shell that draws `rewritable` starts no such drag, and the dialog explains the
  one that comes anyway.

## Consequences

- `CommitInfo` has `merge` and `rewritable`, and `KnownCommits` has `rewritableCount`; a shell can
  mark a merge and keep a drag of a row without `rewritable` from becoming a reorder or a
  squash.
- `src/machine.zig` has the conditions `droppedOnItself` and `commitRewritable` and the route
  `Reorder.Route`; `src/app/steps.zig` refuses a reorder or a squash that writes a merge again.
- The fake git writes again the commits the executor does: a reorder just after the oldest
  commit named keeps that one, merge or not.
- `test/journey_history.zig` drops commits on themselves and across a merge;
  `test/exec_test.zig` reads a merge from real git; `test/fake_git_test.zig` refuses and makes a
  reorder and a squash around a merge in both.
