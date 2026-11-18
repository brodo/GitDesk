# A rebase that applies patches skips a patch that is not applied by its own action

A rebase that applies patches (`rebase-apply` without `applying`: `git rebase --apply`, or
`git rebase` where `rebase.backend = apply`) runs `git am --rebasing`, which falls back to a
three-way merge whatever `am.threeWay` says. A patch whose content meets the branch's stops
conflicted. It stops with no file conflicted and the index as HEAD has it, the patch not
applied, where the merge can't be built or can't run: a change of the mode alone of a file the
new base deleted, which names no blob; a patch `git apply` refuses, with `--whitespace=error` or
`apply.whitespace = error`; and a patch that adds a file an untracked file is in the way of
(`test/rebase_apply_stop_test.zig`, git 2.54). GitDesk's own rebase, `git rebase <branch>`, runs
the apply backend where the user's config asks for it, and so stops in the first two ways too.

There, `git rebase --continue` is refused with "No changes", and `git rebase --skip` drops the
commit and goes on. GitDesk's status says a rebase with every conflict resolved; the banner
offers continuing, and `Git.Continue` finds nothing to commit and runs `git rebase --skip`
([ADR 0092](0092-continuing-with-nothing-to-commit-skips-the-commit.md)): a commit of the
user's branch is left out of it, and nothing said so. It is what
[ADR 0177](0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md) found for a
`git am`, on the user's own commits.

- **The status says that the patch is not applied** while a rebase that applies patches waits
  as it does while a `git am` waits: `Status.patchNotApplied`, set where no file is conflicted
  and the index holds what HEAD has, and `Status.patch`, the first line of
  `rebase-apply/final-commit`, which is the subject of the commit picked.
- **It covers a commit resolved to the branch's side,** as ADR 0177 does: nothing tells the two
  apart. `rebase-apply/patch-merge-index` is there where `git apply` refused a patch
  (whitespace), and is left from an earlier patch (an untracked file in the way); `threeway` is
  always `t`.
- **Skipping is the action of ADR 0177,** `operation.skip`, `Op.SkipPatch` and `Git.Skip`,
  which runs `git rebase --skip` for a rebase, with the same question first: the index holds
  what HEAD has, so nothing added is dropped.
- **Continuing is not offered while the patch is not applied,** and `Git.Continue` skips no
  rebase that applies patches: where it finds nothing to commit, it fails and runs nothing.
  ADR 0092 keeps the cherry-pick and the revert.
- **The words name a commit,** since a rebase picks the user's commits: "The commit “Make a
  executable” is not applied: skip it, or abort the rebase", and the dialog's summary "None of
  the changes of “Make a executable” are in the base: they don't apply to its files, or each
  conflict was resolved to the base's side." The base is named as the dialog names a rebase's
  side: while a rebase waits HEAD is detached, so the status names no branch, and
  `rebase-apply` keeps the base by its commit only.

## Considered options

- **Keep skipping on continue** (ADR 0092). A commit of the user's branch is dropped by a button
  that says "Continue". A rebase by the sequencer drops a commit resolved to the branch's side on
  continue too, but it never stops at a commit it didn't apply: it stops conflicted.
- **Run GitDesk's own rebase with `--merge`,** whatever `rebase.backend` says. It removes the
  stops of the rebases GitDesk starts, which is worth its own decision, but not those of a
  rebase started in a terminal, which GitDesk finds and continues.
- **Tell a patch that didn't apply from one resolved to ours** by `patch-merge-index` or
  `threeway`. Neither says it, as above.
- **Retry the patch with other options,** `git am --retry` without `--whitespace=error`. It
  changes what the user asked git to do, and helps neither the mode of a deleted file nor the
  untracked file.

## Consequences

- To undo: a change of the executors and the machine's conditions, and of the fake git's
  states; the C header is not changed, as `patchNotApplied`, `patch` and `skipButton` are there.
  The fake git's starting states gain a rebase that applies patches stopped at a patch not
  applied, which every world of the simulator then has.
- `src/exec/status.zig` reads `patchNotApplied` and `patch` for `rebase_apply` as for `am`;
  `src/exec/conflicts.zig` fails `Git.Continue` for `rebase_apply` with nothing to commit, and
  `skipPatch` runs `git rebase --skip` for it.
- The machine's condition `patchNotApplied` holds for a rebase; `src/app/texts.zig` words the
  banner, the title, the summary and the button for one.
- ADR 0092 and ADR 0177 say that a rebase that applies patches is not skipped by continuing,
  and link here; `docs/architecture.md` says so where it lists what continuing runs.
- `test/rebase_apply_stop_test.zig` changes where it states what GitDesk does: `Git.Continue`
  fails at each stop, and `Git.Skip` drops the commit as `git rebase --skip` does.
- A commit resolved to the branch's side in a rebase that applies patches is skipped by
  "Skip", where a rebase by the sequencer drops it on "Continue".
