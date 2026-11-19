# A shell quits through the core, and a call that can't be cut short ends first

[ADR 0200](0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md) takes the place of this ADR.

The machine has `app.quit`, a global action that gets through while a call blocks the UI. The
macOS shell's Quit item ends the process itself: the core hears nothing, a recorded session
ends without its last message, and a git command that runs is left to whatever ends the
process. A merge, a rebase, a cherry-pick or a reset killed halfway leaves the repository
between two states.

- **Every way to quit sends `app.quit`:** the Quit item, its key, closing the last window
  where that ends the app, and the system asking the app to end. The shell ends nothing by
  itself.
- **The shell ends the app at the core's quit event,** by destroying the core and then leaving.
- **Destroying the core lets a call that can't be cut short end.** An executor that is told to
  stop cancels what cancelling is safe for, a clone, a fetch, a push, a pull's fetch, and waits
  for a git command that rewrites the repository to end by itself.
- **The UI says so while it waits:** the quit event's last shown event blocks, with the words
  of the call, as the overlay of a blocking call has them. The window stays until the core is
  gone.
- **The system's deadline holds.** Where the system ends an app that takes too long, it does;
  the wait is for the seconds a command needs, not a promise.

## Considered options

- **Ask before quitting while a call runs.** A dialog between the user and leaving, for a wait
  of a moment; and the calls that can be cancelled need no question.
- **Refuse to quit while a call runs.** A push to a remote that doesn't answer would hold the
  app open.
- **Kill everything, as now.** Git is left to recover from a lock file and a half-done
  rebase.
- **The shell decides by the names of the running calls.** A rule about git in the shell.
- **Let the git commands run on after the app is gone.** Nothing would report how they ended,
  and the next start would read a repository that is still changing.

## Consequences

- The macOS shell's Quit item, `applicationShouldTerminate` and the window's close send
  `app.quit`, and end the app on the quit event; the word of the item is a text of the core.
- `src/exec/` says for each command whether stopping kills it or waits for it, by the list
  that says which calls can be cancelled, and a test against git quits during a rebase and
  reads a repository that is whole.
- A log recorded by the shell ends with the quit.
- Whether `uim`'s host hands the shell an event while it shuts down is checked first; if it
  doesn't, what is missing goes under "Library friction" in TODO.md.
- The sentence of TODO.md that quitting ends the app without `app.quit` goes.
