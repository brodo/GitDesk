# A status read that fails after a command is read again, and then said

An operation that changes a repository ends with `Git.Status`. When that read failed, the call
failed with the read's error: the command had happened, the core kept the status from before it,
and nothing said that what it showed was old. The simulation's invariant skipped a core whose
status was older than the first read since the repository last changed.

- **The status is read once more.** A status read that fails after a command of the call
  happened, one that ended or failed, is asked for again. Loading the app's state, a diff, and
  waiting for a change from outside run no command. A command that was cancelled may have done
  part of its work
  ([ADR 0159](0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)): the user stopped
  the call, so its status is not asked for again, and a read that fails after it is said
  ([ADR 0179](0179-a-cancelled-command-may-have-done-part-of-its-work.md)).
- **A second failure is said.** The call fails with the error of its command, if one failed, and
  else with `Git.Failed` and the words "It was done, but the changes couldn't be read after it:"
  and git's. Where the read was of the working tree shown, the model says its status is unread
  (`App.status_unread`, the state `repo.statusUnread`), and a notice says "Couldn't read the
  changes:" and why, until a status is taken.
- **A way to read it again.** `ErrorDialog` offers `status.readAgain` while the status is unread:
  it closes the dialog and runs `Op.RefreshStatus`. `app.activated` and a change from outside
  read it too ([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)).
- **The invariant says so.** With nothing in flight, a core whose status is older than the first
  read since the repository last changed must say its status is unread. The fake counts as a
  change only an effect that can change what a status holds, not one of the saved state, of
  git's config or of the platform.

## Considered options

- **Say at once that what is shown is old,** without a second read. A failure that a moment
  later is gone, such as a lock another git holds, would end in an error.
- **Read again until it works.** A repository whose status can't be read would never end the
  call.
- **Keep the old status and say nothing** until the next read, as before.
- **A new error name** for the status not read. It would need a route of its own, and a command
  that failed already has the error to say.

## Consequences

- `Kept` has `status_retried` and `status_unread`; `App` has `status_unread`, cleared by a status
  taken and by another working tree opened.
- The machine has the action `status.readAgain` of `ErrorDialog` and the condition
  `statusUnread`; the macOS shell draws "Try Again" for it.
- A status read that fails after the commands of a new repository, made or cloned, ends the call
  with the words above, and the repository is not added
  ([ADR 0138](0138-the-saved-state-names-the-working-tree-the-core-shows.md)).
