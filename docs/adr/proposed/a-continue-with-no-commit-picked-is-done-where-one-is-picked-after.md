# A continue with no commit picked is done where one is picked after it

A skip or a continue that stops at the next step has succeeded
([ADR 0187](../0187-a-skip-or-a-continue-that-stops-at-the-next-step-has-succeeded.md)): the
executor reads the place of the operation before the command and after it, and takes a
non-zero exit as done where the place moved on (`Place.past` in `src/exec/status.zig`).

ADR 0187 does not say what the place is where a cherry-pick or a revert of several commits
waits with none picked: after `git reset --hard`, `CHERRY_PICK_HEAD` or `REVERT_HEAD` is
absent, and the commits left are in the sequencer's list. A continue then picks the next
commit, which may stop at a conflict, and exits 1 with the file there
(`test/exec_test.zig`).

As built, the place read before is "none", and a commit picked after it is past it: the
continue is done, and the conflicts dialog stays with that stop.

A second case is not tried against git: a cherry-pick of several commits whose next commit
applies and is refused by a hook. The place moves on, so the continue counts as done and the
dialog closes, with the banner left to say that the operation waits.

## Decision

- **A place of none is before any commit picked.** A continue that leaves `CHERRY_PICK_HEAD`
  or `REVERT_HEAD` where none was is done, as the build has it.
- **A continue whose next commit a hook refuses is tried against git first,** in
  `test/exec_test.zig`. Where git stops at that commit with its `*_HEAD` there, the continue is
  done and the banner says what waits; where git's state says nothing of the stop, the
  continue fails with git's words.

## Considered options

- **A place of none can't be compared,** and the continue fails with git's words as before
  ADR 0187. The fake git would hold whether a commit was picked, and a person would read an
  error for a continue that did what git does.
- **Read the sequencer's list as the place,** by the commits left in `sequencer/todo`. It is
  the more exact place; it is a second file read, and git rewrites the list while it runs.

## Consequences

- To undo: `Place.past` takes none as unreadable, and the fake git ends such a continue as
  failed. No header, log format, setting or world of the simulator changes: not hard to undo.
- `test/exec_test.zig` gains the test of the hook; `docs/architecture.md` says what a place of
  none is.
