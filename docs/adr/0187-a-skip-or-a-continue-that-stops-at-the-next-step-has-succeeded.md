# A skip or a continue that stops at the next step has succeeded

`Git.Skip` runs `git am --skip` or `git rebase --skip` where a `git am` or a rebase that applies
patches waits at a patch that is not applied
([ADR 0177](0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md),
[ADR 0181](0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md)).
The patch is left out, and git goes on with the next one; where that one is not applied either or
conflicts, git stops there and exits non-zero (`test/patch_not_applied_test.zig`, stop
`after_skipped`: `rebase-apply/next` goes from 1 to 2). `r.out` in `src/exec/conflicts.zig`
fails the effect as `Git.Failed` with git's output, `stepFailed` in `src/app/steps.zig` reads
the status, and `conflictOr` turns the failure into `Git.MergeConflict`, as the status has a
patch not applied or conflicted files. `Op.SkipPatch` routes that error to
`.replace(.ConflictsDialog)`: the dialog shows the next stop, and under it, in the red box of
`DialogFrame`, `shown.error.cause`, git's output, with its hints, among them to run
`git am --continue`, which GitDesk doesn't offer there. The skip did what it was asked to do.

A continue is treated the same way now. `Git.Continue` runs `--continue` (or `--skip` for a
cherry-pick or a revert whose commit brings nothing,
[ADR 0092](0092-continuing-with-nothing-to-commit-skips-the-commit.md)); where git commits the
step that waited and stops at a conflict of the next one, a pick of a rebase, a cherry-pick or a
revert of several commits, or a patch of a series, it exits non-zero, and `Op.ContinueOperation`
ends in the same `Git.MergeConflict` with git's output in the dialog. ADR 0092 notes that such a
`--continue` "may have committed the commit that stopped and stopped at the next one".

- **A skip that leaves out its patch has succeeded,** wherever git stops after it. `Git.Skip`
  reads `rebase-apply/next` before it runs the command; where the command exits non-zero and
  `rebase-apply` is still there with a greater `next`, the executor returns as after a skip that
  ended the series. Where `next` is the same, or can't be read, it fails with git's words as now.
- **A continue that goes past the step it waited at has succeeded** in the same way. `Git.Continue`
  reads the place of what waits before it runs its command, and where the command exits
  non-zero and the same operation waits at a later place, it returns. The place is
  `rebase-apply/next` for a `git am` and a rebase that applies patches, `rebase-merge/msgnum` for
  a rebase by the sequencer, and the commit picked, `CHERRY_PICK_HEAD` or `REVERT_HEAD`, for a
  cherry-pick or a revert with commits left. A merge and a squash merge have no next step: a
  `--continue` of them that fails, fails.
- **The status read after it says where the series stands.** The call reads the status as every
  call that changes the repository does; the banner and the conflicts dialog word the next stop
  from it. No failure is shown: no red box, no notice.
- **The dialog stays where something is left to resolve or skip.** `Op.SkipPatch` and
  `Op.ContinueOperation` go on to a route, `Stopped.Route`: where the status has a conflicted
  file or a patch not applied, `.replace(.ConflictsDialog)`, which shows the next stop; otherwise
  `.home`, as now when the operation is over or a rebase stops at an `edit` step. The condition is
  `stoppedAtConflict`, reading `repo.conflictedFiles` and `repo.patchNotApplied`.
- **A command that fails at the step itself fails as now,** with git's words: a hook that refuses
  the commit of a continue, a lock, a skip git refuses. Where the status after it has conflicts or
  a patch not applied, it is `Git.MergeConflict` over the dialog, as now.

## Considered options

- **Only the skip,** and a continue as it is. The user would see a stop reached by "Skip Patch"
  as the next step, and the same stop reached by "Continue Rebase" as a failure with git's
  hints, though git did the same thing in both.
- **The core decides by the status after the failure:** a stop at a conflict or a patch not
  applied after a skip is a success. After a skip that failed at its own patch, the status still
  says a patch is not applied, as it does at the next one; the subject can't tell them apart, as
  two patches can have one subject, and it is null where `final-commit` can't be read. Only the
  executor sees the place before and after.
- **Keep the failure, and word git's output in the core:** a sentence "Skipped; the next patch
  stops too" over the dialog. It is a failure's box for something that went as asked, and the
  dialog already says what the next stop is.
- **Strip git's hints from the cause.** The words would still be shown as a failure.
- **Close the dialog after every skip and continue,** `.home` alone, and let the banner say where
  it stands. A series of patches that don't apply would need *View Conflicts* again for each.

## Consequences

- To undo: a change of two executors, the fake git's commands, one route and one condition of
  the machine; not hard. The C header, the logs' format, the settings and what every world of the
  simulator implements stay as they are.
- `src/exec/conflicts.zig`: `skipPatch` and `continueWaiting` read the place before their command
  and again after one that fails, one read of a file each, and return where it moved on;
  `src/exec/status.zig` gives the place of each `Waiting`.
- `src/machine.zig`: `Stopped.Route` and `stoppedAtConflict`; `Op.SkipPatch` and
  `Op.ContinueOperation` go on to the route, and keep their error `Git.MergeConflict`.
- `test/fake_git/commands.zig`: `Git.Skip` and `Git.Continue` end as done where `nextPatches` or
  `world.stop` stops at the next step, and fail as now where the step itself fails.
- `test/journey_changes.zig` ("a git am stopped at a patch that is not applied … skips the
  patch") skips to the next patch with the call done, no error, and the dialog on top; a journey
  continues a rebase to the next conflict the same way. `test/exec_test.zig` skips a `git am` to a
  next patch that doesn't apply, and continues one to a next patch that conflicts.
- ADR 0177's "A patch skipped next stops as any" and ADR 0092's "The question comes before the
  command" link here; `docs/architecture.md` says it where it lists what continuing and skipping
  run.
- TODO.md's entry that the dialog shows git's output after a skip or a continue that stops at
  the next step goes.

Tried first, against git 2.54:

- `git rebase --skip` of a rebase that applies patches exits 1 and leaves `rebase-apply/next` at
  the next commit where that one stops, not applied or conflicted; `git am --skip` with `--3way`
  exits 128 and does the same where the next patch is not applied or conflicts
  (`test/rebase_apply_stop_test.zig`, "a skip whose next commit stops too";
  `test/patch_not_applied_test.zig`, "a skip whose next patch stops too").
- `git rebase --continue`, by the sequencer and by the apply backend, `git am --continue`,
  `git cherry-pick --continue` and `git revert --continue` commit the step and stop at the next
  one's conflict, and exit non-zero, `git am` with 128, the others with 1;
  `rebase-merge/msgnum`, `rebase-apply/next`, `CHERRY_PICK_HEAD` and `REVERT_HEAD` then name the
  next step. Where `--continue` fails at its own step, the place is the same: a `pre-commit` or
  `commit-msg` hook that refuses the commit of a cherry-pick or a revert, a `pre-applypatch` hook
  that refuses the patch of a `git am` or a rebase that applies patches, and a lock of the index
  for each. A rebase by the sequencer runs no hook of a commit on continue, and a `git am` neither
  `pre-commit` nor `commit-msg`. The exit codes don't tell a stop at the next step from a
  failure at the step itself. A `--skip` of a cherry-pick or a revert whose step brings nothing
  goes on in the same way, and so does a `--continue` after a hard reset left commits to pick
  with none picked, where `CHERRY_PICK_HEAD` or `REVERT_HEAD` is there only after it
  (`test/exec_test.zig`, "a continue that commits its step and stops at the next one's
  conflict", and the two tests after it).
