# A call the core has no words for runs unseen

A shell shows each call that runs beside the user with what its entry's `doing` says, the macOS
shell as a row of its activity pill, once the call has run for a moment
([ADR 0064](0064-an-entry-of-running-carries-its-progress-and-its-words-are-built-once.md)). The
call of `WatchChanges` waits as long as a working tree is open
([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)).

- **An empty `doing` means unseen.** The app core's `doing` hook says nothing of a call it doesn't
  show, and a shell draws no row and no overlay for an entry without words. Today that is a call
  of `Op.WatchChanges` while it waits for `Folder.Watch`; once it reads, it says "Reading the
  changes…" as a refresh does.
- **Which call is seen is the core's.** A shell knows no operation or task by name for it.

## Considered options

- **The shell leaves out the task `WatchChanges`.** The shell would decide what is shown.
- **A flag of the library on an entry of `running`.** The library would change for one app's
  wish; the words already say whether there is anything to show.
- **Words for the wait,** "Watching for changes". A row that never goes away.

## Consequences

- The simulation's invariant that every call in flight has words leaves out a call that waits for
  `Folder.Watch`.
- `Shown.beside` of the macOS shell leaves out the entries without words.
