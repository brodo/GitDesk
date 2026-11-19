# Each operation declares whether the machine waits for it: blocking, detached or concurrent

An operation's `mode` in the machine file says what happens while its call runs, whatever
steps the call takes
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)). A `blocking`
operation makes the machine wait, and its outcome navigates. A `detached` operation lets the user
go on and only keeps other blocking and detached operations out; its `then` runs at once, and
only a failure navigates later, by opening a dialog on top. A `concurrent` operation runs beside
everything, its outcome never navigates, and its latest request wins.

This replaces the rule in [ADR 0007](0007-foreground-and-background-requests.md) that every
request started by a user action blocks all actions. Under that rule a push froze navigation and
quitting, and selecting a second file while the first diff loaded was rejected. Tasks and
versioned snapshots from ADR 0007 stay as they are; a task runs its operation as a concurrent
request.

## Considered options

- **Keep blocking, but let navigation through.** When the request ends, its `then` (often `back`)
  would act on a view stack the user has changed since, and close the wrong view.
- **Nothing blocks; conditions in the machine keep operations apart.** Every action that starts
  a git operation would need a `when` for every other one, and forgetting one lets two git
  operations run at once.
- **Two modes, blocking and concurrent.** Fetch, pull and push need both: the user should go on,
  yet no second git operation may start, and a rejected push must still open its dialog.
- **Deciding per action which operations it can run beside.** More precise, but the machine file
  would carry a compatibility table.

## Consequences

- A detached operation closes its menu or dialog when it starts, not when it ends. Its error
  routes can only open views, because the view it started from may be gone.
- Failures of concurrent operations have no dialog. The app core shows them as a notice.
- The slot is a window's: a blocking or detached call keeps out the operations of its own window,
  and the app has a slot of its own for its calls made in no window
  ([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)).
- Whether an action is kept out by the slot is decided from the machine file alone, over every
  case of the routes it passes. An action can therefore be unavailable although its route would
  have led to a dialog this time.
- The driver gets requests in two ways: `Requested` for the one the machine waits for, and the
  started list for the others.
