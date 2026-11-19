# A squash merge that waits is named as one

A squash merge that stops at a conflict leaves conflicted files and `SQUASH_MSG`, and no
`MERGE_HEAD`. The executor of `Git.Status` finds it as `Waiting.squash_merge` and names it
`t.Operation.merge` ([ADR 0100](../0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)),
so every word of it says merge: the banner "Resolve 2 conflicted files to continue the merge",
the conflicts dialog "Resolve conflicts before Merge" and "Continue Merge", and the
confirmation "Abort merge", whose message says "puts the branch and its files back as they were
before it", while what the abort runs is `git reset --merge`. A squash merge commits once, with
`SQUASH_MSG`, and makes no merge commit. ADR 0100 left the case of `Operation` open.

What git leaves was tried by hand with git 2.54.0, a file changed on both sides:

- `git merge --squash topic` that conflicts writes `SQUASH_MSG` ("Squashed commit of the
  following:" and the commits), `MERGE_MSG`, which holds only the list of conflicts, and
  `AUTO_MERGE`; no `MERGE_HEAD`. `git status` says "Unmerged paths" and no merge.
- `git commit --no-edit` commits with `SQUASH_MSG` and removes it; so do `git reset --merge`,
  `git reset` of the index and `git reset --hard`, and `git stash push`, which resets the
  working tree.
- No file names the branch squashed.

## Decision

- **`t.Operation` gains `squash`,** as its last case, so the numbers of the others stay. The
  executor of `Git.Status` names
  `Waiting.squash_merge` so; nothing else changes in how it is found.
- **It is worded as a squash merge:** the banner "Resolve 2 conflicted files to continue the
  squash merge" and "All conflicts are resolved: continue the squash merge"; the conflicts
  dialog "Resolve conflicts before Squash Merge", "Abort Squash Merge" and "Continue Squash
  Merge"; the confirmation "Abort squash merge", "Aborting the squash merge puts the files back
  as the last commit has them. What you resolved is lost.", as `git reset --merge` does; the
  `doing` of continuing it "Committing the squash merge…". Its sides are named as a merge's:
  the current branch, and "the merged branch".
- **The machine offers for it what it offers for a merge.** `operationInProgress` holds, and
  `canContinue` reads it as any operation that waits: once no file is conflicted, it is
  continued. No condition names `merge`, so none changes.
- **The executors do as they do now:** continuing commits with `--no-edit`, or resets the index
  where nothing is left to commit; aborting runs `git reset --merge`
  (`src/exec/conflicts.zig`).

## Considered options

- **Keep `merge`** (ADR 0100). The words promise a merge commit, and an abort that puts the
  branch back as before a merge, neither of which a squash has.
- **A flag beside `merge`,** `Status.squashing`. Every place that words an operation would ask
  two fields, and a shell or a test would read `merge` where it is no merge.
- **Name the branch squashed.** git keeps no name of it: `SQUASH_MSG` lists commits.

## Consequences

- To undo: hard. `t.Operation` is an enum of the C header (`GD_Operation`), which gains
  `GD_Operation_squash`; the machine's digest changes, so a log recorded before replays no
  more. Put to the user by itself.
- `src/types.zig`: `Operation.squash`, with a doc comment that links here.
  `src/exec/status.zig`: `Waiting.operation` names `squash_merge` `squash`.
- `src/app/texts.zig`: `banner`, `abort`, `conflictsDialog` and `doing` word it, and their tests
  cover it.
- `src/machine.zig`: no condition changes; `canContinue`'s comment names it among what waits.
- The fake git: `repo.squashing` goes, and a squash merge that conflicts sets
  `repo.operation = .squash` (`test/fake_git/commands.zig`, `repository.zig`); the states a
  session starts in (`test/fake_git/outside.zig`) gain a squash merge stopped from a terminal.
  The random test holds the fake's operation to git's for it.
- The macOS shell reads no `GD_Operation` case; it is built again with the header.
- ADR 0100 says that the squash merge is named so, and links here; `docs/architecture.md` lists
  the case where it lists the operations; the entry "A squash merge waits as a merge" leaves
  TODO.md.
- The journeys of a squash merge that conflicts expect the words above.

Unproven, and tried first: a test in `test/exec_test.zig` that stops a squash merge at a
conflict and holds that git writes `SQUASH_MSG` and no `MERGE_HEAD`, and that a commit,
`git reset --merge`, a reset of the index, `git reset --hard` and `git stash push` each remove
it; the status names `squash` until then.

Open for the user:

- Whether a squash merge is "squash merge" in the words, or "squash and merge", as the Branch
  menu's item "Squash and Merge into Current Branch…" has it. Recommended: "squash merge".
