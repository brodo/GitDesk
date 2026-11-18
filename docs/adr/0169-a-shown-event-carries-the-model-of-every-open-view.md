# A shown event carries the model of every open view

A `Shown` event names the open views, the stack, and carries the params and the view model of
the top one. A view under it stays on screen: the main view under a dialog, a popover or a
menu. Its model is not in the event, so a shell draws it as the last event that had it on top
said, while what it shows changes: a list under the popover that filters it, a toolbar under a
dialog while a call ends. An app core that wants the view under to follow puts parts of it into
the model of the view on top.

- **The event has an entry for each open view,** the bottom one first and the top one last:
  the view, its kind, its params and its view model. The stack of the event is these entries.
- **The runtime asks for each model with every event.** The hook that builds a view model is
  asked for each open view, as it is for the top one, with the view's own params.
- **The form and the actions are the top view's,** as they are: a view under takes no input
  until what is over it closes. The global actions are offered as they are.
- **A shell draws each view from its entry,** every time. What is under a transient view shows
  what the model says now.
- **The C ABI has the entries** in the shown event, each with its ids, its params and its
  model, and the functions that read a model by a view's name or by its type find the entry of
  that view wherever it is in the stack. A function gives the top entry.
- **A list is read from the view that has it,** wherever it is in the stack: `slice` gives the
  rows of the open view nearest the top that declares the list, with that view's params, so a
  shell that draws a long list under a dialog or a menu reads the rows past the event's first
  window.
- **The simulator hands an invariant every entry,** so an invariant holds a view under to the
  world as it holds the top one.
- **The check of a log's line hashes every entry,** as part of the event
  ([ADR 0160](0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)).

## Considered options

- **The model of the main view alone,** beside the top one's. A dialog under a confirmation
  and a popover under a menu stay on screen too.
- **The app core says which views changed,** and the event carries those. The core would keep
  what each view showed last to compare; building a model is what it does anyway.
- **An event of its own for a view under,** `updated`. A shell would put two events together
  to draw one frame, and draw a frame between them.
- **The shell asks for a model** when it wants one. A shell hears of the core through events
  alone, each of one message; a call that reads would run beside the core's thread.
- **The model of the top view carries what is under it,** as an app core does now. Each
  transient view would repeat the views it can be over.
- **Models only for the views a shell says it draws.** One more thing a shell declares, to
  save building a model.

## Consequences

- To undo: hard. The event's shape is read by the header, each shell, the hosts, the journeys
  and the simulator, a shell draws the views under the top one from it, and every log recorded
  since would stop at its first message.
- `Shown` in `uim/src/runtime.zig`, the C structs and the header change, and every driver with
  them: the hosts, the journeys, the simulator, the test shells and each shell. The event has
  the entries alone: its top view, with its kind, params and model, is its last entry.
- A message costs a view model for each open view. A stack is a main view and what is over
  it, a few at most.
- A log recorded before the change stops at its first message on a replay: its checks were of
  the top view alone.
- `uim/docs/architecture.md` and `uim/docs/ui-machine-format.md` say so where they describe
  the events, the hook, the C ABI and the simulator.
- In GitDesk the macOS shell draws the main view and the toolbar from their entry in every
  event, ADR 0096 no longer says the toolbar keeps what the main view's model said last, and
  the list of changed files follows the options of the filter while its popover is open
  ([ADR 0153](0153-the-app-core-filters-the-changed-files.md)).
