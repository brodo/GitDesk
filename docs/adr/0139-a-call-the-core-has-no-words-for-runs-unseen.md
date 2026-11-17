# A call the core has no words for runs unseen

A shell shows each call that runs beside the user with what its entry's `doing` says, the macOS
shell as a row of its activity pill, once the call has run for a moment
([ADR 0064](0064-an-entry-of-running-carries-its-progress-and-its-words-are-built-once.md)). A
call can have nothing the user needs to see.

- **An empty `doing` means unseen.** The app core's `doing` hook says nothing of a call it doesn't
  show, and a shell draws no row and no overlay for an entry without words. Every call of
  GitDesk's has words: nothing waits in a call for a change from outside, whose watcher is a
  source that starts a read, which says "Reading the changes…" as a refresh does
  ([ADR 0157](0157-the-watcher-and-the-tick-are-sources.md)).
- **Which call is seen is the core's.** A shell knows no operation or task by name for it.

## Considered options

- **The shell leaves out a task by its name.** The shell would decide what is shown.
- **A flag of the library on an entry of `running`.** The library would change for one app's
  wish; the words already say whether there is anything to show.
- **Words for a call that waits for a change,** "Watching for changes". A row that never goes
  away.

## Consequences

- The simulation's invariant holds that every call in flight has words.
- `Shown.beside` of the macOS shell leaves out the entries without words.
