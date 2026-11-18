# The conflicts dialog lists the files resolved, and undoing is theirs

The conflicts dialog has a row for each file that is still conflicted. A file whose side was
taken leaves the list, and `conflict.undo`, which makes its conflict again, has no row to be
sent from: a side taken by mistake stays taken, unless the whole operation is given up.

- **The status names the files that were resolved:** `Status.resolved`, the paths git still
  holds the conflict of. Git records it when a conflicted file is added, and
  `git ls-files --resolve-undo` lists them; it forgets them when the operation ends.
- **The dialog lists them under the conflicted ones,** each a row of `ConflictsModel.resolved`
  with its path and the words of what it is, "Resolved". The summary counts the conflicted
  files, as it does.
- **A resolved row offers the undo,** and nothing else of a conflicted row: `conflict.undo`
  with its path. The file is conflicted again and moves back up.
- **A file resolved outside GitDesk is listed too,** in an editor and a terminal: the list is
  git's, not what the app core remembers.
- **Where git can't make the conflict again,** the undo fails with git's words, as any git
  that failed.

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

- Unproven until a test against git shows it: that `git ls-files --resolve-undo` names the
  file after each way a side is taken, also a side that deleted it, and which command makes
  each kind of conflict again. The build starts there, and stops if git doesn't.
- `t.Status` gains `resolved`, read in `src/exec/status.zig` in a round the status already
  runs while an operation waits; `ConflictsModel` gains its rows.
- The fake git holds what was resolved, forgets it as git does, and its random test compares
  the list with git's.
- The macOS shell draws the rows and their button.
- The sentence of TODO.md that a file whose side was taken has no row to undo from goes.
