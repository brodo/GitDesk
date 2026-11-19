# An error route says that its error is not shown, and a cancel shows none

A call that fails follows an error route, and the error, `{name, cause}`, is attached to every
`Shown` event until the user's next accepted action clears it (`uim/docs/ui-machine-format.md`,
section 5.1): a view the failure leads to, such as an error dialog, receives it. An
`ErrorRoute` (`uim/src/def.zig`) names the error and where to go, and nothing else.

A call the user cancels ends with the error `Cancelled`, whose cause is empty. GitDesk's machine
routes it to `stay` for every operation (`.errors` in `src/machine.zig`), so the view the call
was made from is shown again, with `Cancelled` attached. A dialog of the macOS shell draws the
error of its event in a box (`DialogFrame.show` in `shells/macos/Sources/GitDesk/Sheets.swift`):
after a clone is cancelled, the clone dialog comes back with an empty red box, which
`shells/macos/smoke.sh` reaches and holds nothing of. Seven operations of GitDesk can be
cancelled: the clone, the fetch, the pull, the push, the force push, publishing a branch, and
saving the repository settings, which publishes the branch where a remote was set.

The app core takes a cancel as no failure where it decides: a concurrent call that was cancelled
sets no notice (`App.failed` in `src/app.zig`). What an event carries is the runtime's, by the
machine.

## Decision

- **An error route says whether its error is shown:** `def.ErrorRoute.quiet`, `false` by
  default. The event a quiet route leads to carries no error, nor do those after it:

  ```zig
  .errors = &.{ .{ .name = .Cancelled, .do = .stay, .quiet = true }, .{ .name = .any, .do = .to(.ErrorDialog) } },
  ```

- **A quiet route clears the error attached before it,** as an accepted action does: the call
  it ends was made by one, and what the view shows after it is the view alone.
- **The app core is handed the error as before.** `step` and the hook of a failed call get
  `Cancelled` with what the call left; only the event differs.
- **In GitDesk, a cancel shows no error:** its route for `Cancelled` is quiet. A dialog a
  cancelled call comes back to shows what it held, as the clone dialog keeps its URL, and no
  box.
- **A shell draws the error of its event,** whatever it is, and holds no rule of its own on
  which errors show.

## Considered options

- **The shell leaves out `Cancelled`,** or hides a box whose cause is empty. A rule on what is
  shown, held in each shell: a shell draws what the event has.
- **The runtime attaches no `Cancelled` to any event.** The library would decide for every
  project that a cancel says nothing; one that routes it to a view of its own, to say what was
  left half done, would have no error to show there.
- **The core words it,** "The clone was cancelled". A person who pressed Cancel is told so in
  the colour of a failure.
- **A dialog's model carries its error,** worded by the app core, and the event none. It moves
  every dialog's error from the event into a model, for the one error that is not shown.
- **`quiet` on the operation,** beside `cancellable`. Which error is not shown is a matter of the
  error and where it leads, which a route names; an operation would say it for one error only.

## Consequences

- To undo: `quiet` goes, and the event of every error route carries its error. Not hard: the C
  header, the format of a log, the settings a shell passes and what a world implements don't
  change, as an event's error is optional already. The digest of a machine with a quiet route
  changes with its tables, and the check of a logged event that carried `Cancelled` differs, so
  a log recorded on one side stops in a replay on the other at such an event.
- `uim/src/def.zig`: `ErrorRoute.quiet`. `uim/src/compile.zig` and `uim/src/digest.zig`: the
  routes' table holds it. `uim/src/runtime.zig`: following a quiet route attaches no error and
  clears the one attached. `uim/test/`: a call that fails by a quiet route shows its view with
  no error, also where one was attached before, and `step` is handed the error all the same.
  `uim/docs/ui-machine-format.md`, section 5.1, and `uim/docs/architecture.md` say it.
- `src/machine.zig`: the route for `Cancelled` is quiet. `test/`: a journey cancels a clone and
  each of the other six, and the event after it carries no error.
  `shells/macos/smoke.sh`: the clone dialog a cancelled clone comes back to has no error box.
  TODO.md's entry "Activity" goes.
