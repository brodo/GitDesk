# The conflicts dialog lists the files resolved, and undoing is theirs

The conflicts dialog has a row for each file that is still conflicted. A file whose side was
taken leaves the list, and `conflict.undo`, which makes its conflict again, has no row to be
sent from: a side taken by mistake stays taken, unless the whole operation is given up.

- **The status names the files that were resolved,** while an operation waits or conflicts
  are left: `Status.resolved`, the paths git still holds the conflict of. Git records it when
  a conflicted file is added or removed, and `git ls-files --resolve-undo -z` lists them, a
  line for each stage. Git keeps them past the end of the operation, so the status reads them
  only while something waits, and names none otherwise.
- **The dialog lists them under the conflicted ones,** each a row of `ConflictsModel.resolved`
  with its path and the words of what it is, "Resolved". The summary counts the conflicted
  files, as it does.
- **A resolved row offers the undo,** and nothing else of a conflicted row: `conflict.undo`
  with its path. The file is conflicted again and moves back up.
- **A file resolved outside GitDesk is listed too,** in an editor and a terminal: the list is
  git's, not what the app core remembers.
- **The undo puts the stages back and writes the file again:** `git update-index --unresolve`
  for every kind of conflict, then `git checkout -m` where both sides have the file, which
  writes it with its markers. Where a side deleted the file, the stages come back and the file
  stays as the resolution left it.
- **A git older than 2.43 can't make the conflict of a removed file again.** The undo fails
  there with git's words, as any git that failed.
- **The last file of a stash pop has no row:** once it is resolved nothing waits, and the
  dialog is over.

## Considered options

- **The app core remembers what it resolved.** It would miss a file resolved outside, keep one
  whose resolution was undone outside, and forget all of them with a restart.
- **The row stays where it is, marked resolved.** The list is read for what is left to do; the
  resolved ones under it are found when looked for.
- **Undo as an item of the changed file's menu,** in the list of changes. A resolved file with
  no change against the last commit is not in that list.
- **No undo; giving up the operation is the way back.** It loses every other file's
  resolution.

## Consequences

- `test/resolve_undo_test.zig` holds git to what this relies on: for each operation, each kind
  of conflict and each way a side is taken, what git lists, which command makes the conflict
  again, and when git forgets it.
- `t.Status` gains `resolved`, read in `src/exec/status.zig` in a round the status already
  runs while an operation waits; `ConflictsModel` gains its rows; the undo of
  `src/exec/conflicts.zig` runs the two commands.
- The fake git holds what was resolved while an operation waits, and its random test compares
  the list with git's.
- The macOS shell draws the rows and their button.
- The sentence of TODO.md that a file whose side was taken has no row to undo from goes.
