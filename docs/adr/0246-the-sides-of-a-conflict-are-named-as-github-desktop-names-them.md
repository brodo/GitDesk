# The sides of a conflict are named as GitHub Desktop names them

In a rebase of topic onto main that stops at a file changed on both sides, the conflicts dialog
says "Modified on the base and on HEAD", and its menu offers "Use the modified file from the
base" and "Use the modified file from HEAD": the second is the user's own commit, and while a
rebase waits HEAD is detached, so the branch the status names is `HEAD`. In a merge the menu
offers "Use the modified file from main" and "Use the modified file from the merged branch",
whatever branch was merged.

In the code the two sides are git's `ours` and `theirs`: `t.Conflict.ours` and `theirs`, the
actions `conflict.useOurs` and `conflict.useTheirs`, `ConflictedFile.useOurs` and `useTheirs`,
and `t.ConflictChoice` `ours`, `theirs` or `undo`
([ADR 0167](index.md#0167)). In a rebase git's ours is the branch rebased onto, and its theirs
the commit of the user's branch being applied: the names say the opposite of what a user means
by them.

GitHub Desktop, in `desktop/desktop` (branch `development`):

- Words a choice of a conflicted file "Use the added file from X", "Use the modified file from
  X" or "Do not include this file on X", and without X "Use the modified file"
  (`getLabelForManualResolutionOption` in `app/src/lib/status.ts`, used by
  `getManualResolutionMenuItems` in `app/src/ui/lib/conflicts/unmerged-file.tsx`).
- Names X by a branch, per operation (the conflicts flow in `app/src/lib/stores/app-store.ts`,
  with `getMergeConflictsTheirBranch`, and `getConflictState` in
  `app/src/lib/stores/updates/changes-state.ts`):
  - a merge: ours is the current branch; theirs the branch it merged, or else the one local
    branch at `MERGE_HEAD` (`getBranchesPointedAt(repository, 'MERGE_HEAD')`, used where it
    finds exactly one); a squash merge started outside it has none;
  - a rebase: theirs is the branch being rebased, which `getRebaseInternalState` in
    `app/src/lib/git/rebase.ts` reads from `rebase-merge/head-name` without `refs/heads/`; ours,
    the base branch, is never read from disk, and has no name;
  - a cherry-pick: ours is the current branch; theirs the branch it picked from, which it keeps
    in memory, else none.
- Has no conflicts dialog of a revert, a `git am` or a stash pop: its `ConflictState` is a
  merge, a rebase or a cherry-pick (`app/src/lib/app-state.ts`).

What git keeps, tried with git 2.54.0, a file changed on both sides (`test/exec_test.zig`, "the
sides of a conflict are named by the branches git keeps"):

- In every operation git's ours, stage 2, is what HEAD holds; theirs, stage 3, is what is
  brought in.
- A rebase by the sequencer keeps the branch rebased in `rebase-merge/head-name`
  (`refs/heads/topic`), and one that applies patches in `rebase-apply/head-name`; a rebase
  started on a detached HEAD writes `detached HEAD` there.
- `git for-each-ref --points-at MERGE_HEAD refs/heads/` lists the local branches at the commit a
  merge brings: none where it is no branch's tip, several where branches share it. A squash merge
  keeps no `MERGE_HEAD`.

## Decision

- **A side is named by where it stands, the same in every operation:** `head`, what HEAD holds,
  git's ours, and `incoming`, what the operation brings in, git's theirs. git's sides are not
  turned round: `head` is stage 2 in a rebase too. The actions are `conflict.useHead` and
  `conflict.useIncoming`; `t.Conflict` has `head` and `incoming`, `ConflictedFile` has
  `useHead` and `useIncoming`, and `t.ConflictChoice` is `head`, `incoming` or `undo`.
  `Git.ResolveFile` runs `git checkout --ours` for `head` and `--theirs` for `incoming`.
- **The dialog names each side by a branch where GitHub Desktop names one,** and keeps GitDesk's
  words where it names none, since the line that says what each side did needs a name:

  | Operation | `head` | `incoming` |
  | --- | --- | --- |
  | merge, squash merge | the current branch | the one local branch at `MERGE_HEAD`, else "the merged branch" |
  | rebase | "the base" | the branch rebased, else "the commit applied" |
  | cherry-pick | the current branch | "the picked commit" |
  | revert | the current branch | "the revert" |
  | `git am` | the current branch | "the patch" |
  | conflicts left | the current branch | "the incoming changes" |

- **The status says which branches those are,** where git keeps them: `Status.rebasedBranch`,
  the branch of `head-name` in `rebase-merge` or `rebase-apply` without `refs/heads/`, null
  where the rebase started on a detached HEAD; and `Status.mergedBranch`, the one local branch
  `git for-each-ref --points-at MERGE_HEAD refs/heads/` lists while a merge waits, null where it
  lists none or several. `Status.patch` stays, the subject that "Commit not applied" and "Patch
  not applied" name.
- **No side is named `HEAD`.** Neither of a rebase's sides is the current branch.

## Considered options

- **Name the commit a rebase or a cherry-pick applies by its subject,** "Use the modified file
  from “Change f on topic”", read from `rebase-merge/message`, `rebase-apply/final-commit` and
  `git log -1 --format=%s CHERRY_PICK_HEAD`, in a `Status.incoming` that would replace `patch`.
  GitHub Desktop names the branch.
- **Drop "from …" where no branch is known,** as GitHub Desktop does: "Use the modified file".
  The line under the file's name, "Modified on main, deleted on the merged branch", would have
  no name for the side.
- **Turn git's sides round in a rebase,** so that ours is always the user's branch. A rebase's
  ours and theirs would mean the opposite of git's, of the markers in the file, and of every
  tool the user opens the file in.
- **Keep `ours` and `theirs` in the code and name them only in the words.** The names of the
  actions, the fields and the request are what the C header, the logs and a shell's code read,
  and there "ours" means what git means.
- **`current` and `incoming`.** In a rebase the current branch is the one rebased, whose commit
  is the incoming side.
- **Name the base by the branch the rebase was started with.** git keeps only its commit;
  GitDesk would have to remember it across a restart, and a rebase started in a terminal would
  have none. GitHub Desktop gives it no name either.

## Consequences

- To undo: hard. The C header changes: the two actions, the fields of `ConflictedFile` and
  `t.Conflict`, `t.ConflictChoice`, and `t.Status`, which gains `rebasedBranch` and
  `mergedBranch`; a log recorded before names `conflict.useOurs` and replays no more. The fake
  git keeps the branch of a rebase and answers which branches a merge's commit is the tip of.
- `src/types.zig`, `src/machine.zig`, `src/app/requests.zig`: the names above.
  `src/app/texts.zig`: `conflictsDialog` takes the table above.
- `src/exec/status.zig` reads `head-name` while a rebase waits, and runs `git for-each-ref
  --points-at MERGE_HEAD refs/heads/` beside the other commands while a merge waits.
  `src/exec/conflicts.zig` maps the choice to `--ours` and `--theirs`, and to stages 2 and 3.
- `test/fake_git/`: the status of a rebase names its branch, and that of a merge the one branch
  whose tip is the commit it brings.
- The macOS shell: `Sheets.swift` sends `gd_send_conflict_useHead` and
  `gd_send_conflict_useIncoming` and draws `useHead` and `useIncoming`; `shells/macos/smoke.sh`
  clicks the buttons by their new identifiers.
- The row of `docs/decisions.md` names the sources above.
