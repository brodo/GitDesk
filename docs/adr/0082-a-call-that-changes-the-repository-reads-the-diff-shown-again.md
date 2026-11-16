# A call that changes the repository reads the diff shown again

A call that only reads the repository runs beside one that changes it
([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). The status a writer ends
with is newer than any read beside it, and replaces what such a read showed. The diff of the file
that is shown had nothing of the kind: a diff loaded during a pull could show the file as the pull
left it half way, and a diff loaded before the pull showed the file as it was before it, both for
as long as the file stayed selected. A refresh read the diff again, but asked for it as `prepare`
saw the selection, and a diff it read was kept only if it came from a newer call than the diff
shown, so a diff loaded during a writer, by a newer call, was never replaced.

- **An operation that can change what a diff of the working tree or of the stash shows lists
  `Git.Diff` after its `Git.Status`,** and reads the diff that is shown again once its status is
  read: a pull, a checkout, a merge, a rebase, a cherry-pick, a revert, resolving a conflict,
  continuing or aborting, discarding, ignoring a path, undoing a commit, resetting to or checking
  out a commit, reordering and squashing, and the stash's push, pop and drop. A commit clears the
  selection when it is done, and reads none. `Op.RefreshStatus` reads it the same way.
- **That step asks for the diff as the selection asks for it then,** not as the request of the
  call says. It is the one step that reads the model: what it reads again is what is shown when
  the writer ends, which is not what was shown when it was made. The model keeps the request of
  the diff of the selection as it was asked for last (`Selection.asked`), set when a call of
  `Op.LoadDiff` starts: the file, and how far it is expanded. A diff that is still loading is asked
  for too, since the call that loads it may have read the file half way. The diff that call loads
  is shown only if it is still the one asked for
  ([ADR 0086](0086-a-comparison-or-a-diff-is-shown-if-it-is-what-was-asked-for-last.md)).
- **It asks for none** when no file is selected, when the file of the working tree is no change
  any more (the status cleared the selection), when there is no stash any more (the status clears
  the selection of a file of the stash too), and for the diff of commits, which names them by their
  shas and reads the same whenever it is read.
- **Diffs are numbered as they are asked for.** The app core counts the diffs its steps ask for
  (`App.diff_reads`), keeps the number with the call (`Kept.diff_read`) and with the diff shown
  (`Selection.diff_read`). A diff asked for later was read later, so a diff with a lower number than
  the one shown is dropped, whichever call asked for it. A diff read again replaces the one shown if
  its file is still selected, of the same kind, and shows it if it is still loading.
- **The diff stays shown while it is read again.** The model changes only when the new diff
  arrives, so the rows don't flicker.
- **A diff read again that fails says nothing of the writer's commands:** the diff stays as it is,
  and the call ends as its commands did, with their error if one failed. A refresh fails with it,
  as it fails with the status.

## Considered options

- **The machine continues a writer with `Op.LoadDiff`.** `then` says where the view goes; a call
  of another operation after it would be a second call, with its own slot, mode and error route,
  for one step.
- **Reading the diff again in every writer,** a fetch, a push and a tag among them. They change no
  file, HEAD or the index, and each would read a diff for nothing.
- **Numbering a diff by the id of its call,** as before. A diff a reader loads during a writer
  comes from a newer call than the writer, and the writer's diff, read after its commands, would
  be dropped.
- **Asking for the diff as it is shown,** from the hunks shown, as a refresh did. While a diff loads
  or an expansion is in flight, what is shown is not what the user asked for, and the read would
  show the older diff over it, or be dropped.

## Consequences

- `src/machine.zig` lists `Git.Diff` for those operations, and `Op.RefreshStatus` has no request.
- `src/app/steps.zig` asks for the diff after the status (`shownAgain`), numbers each diff it asks
  for, and shows a diff read again with `diffRefreshed`; `src/app.zig` keeps `Selection.asked` and
  clears the selection of a file of a stash that is gone.
- In the app, the diff of a file a pull, a checkout or a discard changed is current when the call
  ends, and a diff loaded during one of them is replaced when it ends.
- Each such call reads one more diff when one is shown: one `git diff` of one file.
- `test/simulation_test.zig` keeps its seed and budget; seed 2 reaches 1392 of 1411 points in
  place of 1396, as the course of its rounds moved, and its list of points the budget leaves out
  changes with it.
