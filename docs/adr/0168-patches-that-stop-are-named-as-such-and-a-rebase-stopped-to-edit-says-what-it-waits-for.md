# Patches that stop are named as such, and a rebase stopped to edit says what it waits for

GitDesk starts neither, but finds both in a repository worked on in a terminal. A `git am` that
stops at a patch leaves the folder `rebase-apply`, as an older kind of rebase does, and the
status calls it a rebase: the banner and the dialog say "rebase", though the executors continue
it and give it up with `git am`. A rebase stopped at an `edit` step waits with no conflicted
file; continued while a change is not added, git refuses with words about merge conflicts that
are not there.

- **`Operation` has `am`:** the status names it where `rebase-apply` holds `applying`, which
  is how git tells the two apart. The words say "applying patches": the banner, the dialog's
  title, continuing and giving up.
- **Its sides are named as a cherry-pick's are:** ours is the current branch, theirs the
  patch.
- **A status says that a rebase waits to be edited:** `Status.editing`, set where a rebase
  waits and the step it stopped at is an `edit`, which the files of `rebase-merge` say. It is
  not an operation of its own: it is continued and given up as a rebase.
- **While it is set, the banner says what to do:** "The rebase stopped so that you can change
  a commit. Commit or discard your changes to tracked files, then continue." (ADR 0185)
- **Continuing is offered once no file git tracks is changed**
  ([ADR 0185](0185-continuing-at-an-edit-stop-goes-on-over-an-untracked-file.md)). GitDesk
  leaves nothing in the index between its calls, so a change of a tracked file at that stop is
  one git would refuse: the user commits it or discards it first. git goes on over an
  untracked file and keeps it untracked. While it is not offered, the condition says why by a reason of its
  own, changes at an `edit` stop, which the event lists continuing as withheld for and the app
  core words, the help of the disabled control
  ([ADR 0178](0178-an-action-that-is-not-offered-says-why-by-a-reason-of-its-condition.md)).

## Considered options

- **Call a stopped `git am` a rebase,** as its folder suggests. The user ran no rebase.
- **Add the changes and continue,** so that git amends nothing and goes on. Whether a change
  at an `edit` stop belongs in the commit, in a new one or nowhere is the user's to say.
- **Amend the commit with the changes on continue,** as `git commit --amend` at the stop does.
  The same: one of three things the user may mean.
- **Word git's refusal.** It would read git's words.
- **`Operation.edit`, a case of its own.** Everything a rebase does holds for it; one more
  case would be handled as `rebase` at each place.

## Consequences

- `t.Operation` gains `am`, with its wording in `src/app/texts.zig`, and `t.Status` gains
  `editing`.
- `src/exec/status.zig` reports both; `src/exec/conflicts.zig` has continued and given up a
  `git am` with `git am` since it was found.
- The machine's condition for continuing reads the changes while `editing` is set, and gives
  the reason `changesAtEditStop` for them; no field of the conflicts dialog's model says it.
- The fake git has a `git am` that stops and a rebase stopped to edit among the states a
  session starts in, and the tests against git, which make both, check the words.
- The macOS shell draws the banner's text, offers what the event offers, and shows the words of
  a withheld action as the help of its control (ADR 0178).
- The two entries of TODO.md on a `git am` that stops and on continuing at an `edit` stop go.
