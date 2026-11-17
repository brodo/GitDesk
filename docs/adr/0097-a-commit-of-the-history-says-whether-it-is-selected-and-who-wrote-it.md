# A commit of the history says whether it is selected and who wrote it

The history listed commits by their summary and tags. A shell kept the selection by row, which
names another commit once a new commit shifts the rows, and the pane beside the list had
nothing to show: no author, no time, no description, no files of a commit, and a diff of a
commit's file that only the changes view showed.

- **An item of the history says whether its commit is selected:** `CommitInfo.selected`, by
  the shas `commit.select` named, so the selection stays with the commit when the history
  changes under it. The view model's first window and every window `slice` reads say it.
- **A commit has its author and description,** as git keeps them: `CommitInfo.author`, an
  `Author` of a name, an email, the time in seconds since 1970 and the author's time zone in
  minutes, and `description`, the message after the summary. The executors of `Git.Status` and
  `Git.Log` read them; each is null where none was read.
- **The app core words them:** `byline`, "Ada Lovelace · 2026-11-17 14:03", in the author's
  time zone, which needs no clock and no zone of the machine it runs on. The core has neither,
  so it says no "3 hours ago".
- **One type crosses for a commit,** `CommitInfo`, which the executors fill and the app core
  adds `selected` and `byline` to in the copy it lists. A result leaves them false and null.
- **The pane shows the selected commit:** `HistoryModel.commit`, its `CommitDetails` while one
  commit is selected; `files`, the files the selected commits change, with `filesLabel`; and
  `diff`, a `DiffArea` as the changes view has, whose case `noCommitSelected` says that none is.
  The files come with the diff `commit.select` loads, of the commits without a file:
  `LoadedDiff.files`, which the executor of `Git.Diff` fills for that diff. The app core keeps
  them while a file of theirs is picked.
- **A diff is shown in the view of its file's kind:** that of a change in `ChangesView`, of a
  commit's file in `HistoryView`, of a file of the stash in `StashView`, each with the list
  `diffLines`. `StashModel` has the files of the stash, `Status.stashFiles`, which the executor
  of `Git.Status` reads, and the diff of the one picked.
- **Amending and undoing a commit bring its description back** into the commit form, beside
  its summary.

## Considered options

- **A type of its own for an item of the history,** with `selected` and `byline`, and
  `CommitInfo` for what the executors read. The list `commits` and the view model's
  `CommitList` cross as `gd_CommitInfo`, which the macOS shell reads: a new item type would
  rename what it reads.
- **The selected shas in the view model,** beside the commits. The shell would compare each
  row's sha with the list: the core already knows which rows are selected.
- **The date as git formats it,** a string the executor returns. The executor would decide the
  words, and git's local time zone is the process's, which the core reads nothing of.
- **A relative time from a clock the shell hands in,** with each event or in a notification.
  The time would go stale between events, and a replay of a session would differ by when it
  runs.
- **The files of a commit from an effect of their own.** `commit.select` reads the diff of the
  commits already, whose command lists the files it changes.

## Consequences

- `CommitInfo` has `author`, `description`, `selected` and `byline`; `Status` has
  `stashFiles`; `LoadedDiff` has `files`; `DiffArea` has `noCommitSelected`.
- `HistoryModel` has `commitsLabel`, `commit`, `files`, `filesLabel` and `diff`; `StashModel`
  has `files` and `diff`; `CommitContextMenu` has `CommitMenuModel`, whose `deleteTag` names
  the commit's tags.
- The executors of `Git.Status`, `Git.Log` and `Git.Diff` fill the new fields; until they do,
  the byline, the details' author and the files are null.
- A diff's actions are offered in the view that shows it, which the state's `selection.diffOf`
  and the conditions that read the view say
  ([ADR 0102](0102-a-diffs-actions-belong-to-the-view-that-shows-it.md)).
