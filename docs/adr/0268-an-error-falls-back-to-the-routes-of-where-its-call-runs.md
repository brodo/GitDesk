# An error falls back to the routes of where its call runs

## What a person sees

This is about a person who writes a machine and its app core against the library. The app's
user sees nothing of it, but where noted below.

A machine says where the failure of a command goes in two places: a command names the failures
it handles itself, and the machine names what becomes of every other failure. In an app with
windows, the author wants a failure in a window to open that window's error dialog, and the
failure of what runs in no window, such as the start before any window is open, or an item of
the menu bar with no window in front, to stay the app's: there is no window to show a dialog in.

**What happens now.** The library takes the machine's routes as a way on from every command,
also from one that handles every failure itself and so never reaches them. A machine whose
routes open a dialog therefore doesn't compile as soon as any command runs in no window, even
where that command handles every failure itself. The author leaves the machine's routes empty
and copies the window's routes into every command of a window, by hand or with a helper.

- **A command that runs both in a window and in none can't do both.** It handles every failure
  the way the place with no window needs, and in a window too: its failure there stays the app's
  instead of opening the window's dialog.
- **Every kind of window shows its failures one way,** the machine's: a document window that
  opens a dialog and a small panel that shows its error inline can't each have their own, but
  by a route in every command.
- **The exploration counts each copy as something to reach,** once per command: in GitDesk
  about 80 more than the two routes of a window are, which its test accepts as missed one by one
  while it holds that each route is reached by some command.

**What is recommended.**

1. **A failure falls back only where its command leaves it.** A command's own route for the
   failure comes first, then its route for any failure; only a failure it has neither for falls
   back. The library routes so already when it runs; the checks, the list of the stacks a window
   can hold and the exploration follow the same rule, so a fallback is a way on only from a
   command that leaves a failure to it.
2. **A kind of window names its own fallback routes,** taken after a command's own and before
   the machine's, for a call made in a window of the kind. The machine's routes are the last,
   for every place: a call made in no window falls back to them alone. A machine with no windows
   is unchanged: its routes are those of its one window.
3. **A fallback route is something to reach once per place,** the routes of a kind once for the
   kind and the machine's once, where some command reached there leaves a failure to it, and not
   once per command. A fallback route no command leaves a failure to anywhere is refused, as a
   view that nothing reaches is.

Why: the library then holds a machine to what it does, so the rule that what runs in no window
opens no view refuses only a machine that would. Where a failure goes is said once per place
it is shown in, and a command goes where its call runs, so one command serves a window and the
menu bar. Other apps want the same: a document app opens a dialog in a document's window and
keeps a failure of "Check for Updates" with no window the app's; a palette or an inspector
window, with no room for a dialog, shows its failure inline with its view; a settings window
shows it in its own sheet. An app with one window writes what it writes now.

**What the app's user sees:** in GitDesk, nothing at once. A command that runs from a window and
from the menu bar, such as one that opens a page in the browser, can then open the window's
error dialog where it runs in a window, and keep its failure the app's where it runs in none.

**What it costs to undo:** the routes of a kind go from the format, and a machine that names them
puts them back into each command; the checks, the list of stacks and the exploration go back to
following every fallback from every command. Nothing on disk, nothing a shell passes and nothing
a world of the simulator implements changes.

## Decision

- **An error falls back only where its operation leaves it.** The routes of an operation are
  taken first, by its error's name, then its `.any`; an error it has neither for is left to the
  fallbacks. Every reader of the tables follows a fallback route from an operation only where
  some error of the machine, a closed set, reaches it there: the checks (reachability, the
  places a node is reached in, what runs in no window, the error routes of a detached
  operation, where a `.reopenWith` stands, and `call.action`), the listing of `uim.stacks`
  and the simulator.
- **A kind of window has `errors`,** a list of error routes as an operation's: the fallback of a
  call made in a window of the kind, before the machine's `errors`. A call made in no window
  falls back to the machine's alone. The rules of an operation's routes hold for them per place:
  a detached operation reached in a window of the kind takes no route of the kind that closes a
  view, and what runs in no window takes no route of the machine's to a view.
- **The machine's `errors` are the last fallback everywhere.** In a machine that names no windows
  they are its one window's, and the kind `main` has no routes of its own.
- **A fallback route is a point once per place.** The simulator counts a route of a kind once for
  the kind, a route of the machine's once, each where some operation reached there leaves an
  error to it; a route of an operation is a point of the operation, as it is. A fallback route
  that no operation leaves an error to, in any place it is reached in, is refused at compile
  time, such as `windows.Panel.errors.any: no operation of a window of Panel leaves an error to
  it`.

## Considered options

- **Follow a fallback only where an operation leaves an error to it, with no routes per kind.**
  It ends the refusal of a machine whose no-window operations route every error themselves, but
  an operation still picks one way for every place it runs in, and two kinds of windows still
  show their errors by a route in each operation. The fallback stays the operation's to choose,
  not the place's.
- **Make the machine's `errors` those of the app alone, with no window, in a machine with
  windows.** One field then means its one window's routes in a machine without windows and no
  window's in one with them, and a route every place shares is written once per kind.
- **Error routes per view, for the calls made from it.** A detached call's view may be gone when
  it fails, and one view is shown in several kinds.
- **Leave it to the app, as a helper that copies a window's routes into its operations.** Every
  app with windows writes it, an operation of a window and of the app still can't do both, and
  the simulator counts each copy as a point of its own.
- **Take the machine's routes after an operation's own `.any` too.** An `.any` takes every
  error, so a route after it is never taken.

## Consequences

- To undo: `errors` of a kind goes from the format, a machine that names it moves those routes
  into its operations again, and the checks, `uim.stacks` and the simulator follow every
  fallback from every operation again. The digest of a machine takes in the routes of its kinds.
  No log line, no header, no setting and no world changes.
- A machine that compiled compiles the same, but for a fallback route no operation leaves an
  error to, which is refused; its places, its deepest stacks and `call.action` of an operation
  are the same or fewer, as fewer ways are followed.
- A machine refused for a fallback route that opens a view in no window, reached only from
  operations that route every error themselves, compiles.
- The exploration has fewer points: a fallback route is no longer a point per operation.
- What it relies on is tried first, on a small machine of a window and the app
  ([uim/test/fallbacks_spike_test.zig](../../uim/test/fallbacks_spike_test.zig)): the
  library's `check.places` reaches the window's error dialog in no window from operations that
  route every error themselves, the same tables read with a fallback followed only where an
  operation leaves an error reach it in the window alone, an operation of a window and of the
  app takes the kind's routes in the window and the machine's in none, and the fallbacks are
  three points by place where the copies are five routes of operations. It is worked out from
  the compiled tables at compile time, as the checks are, and allocates nothing.

## In the library and in GitDesk

**The format** (`uim/docs/ui-machine-format.md`, sections 3.5, 5, 5.2 and 9): `def.Window` gains
`errors: []const ErrorRoute`, and `m.WindowKind` its routes as indices. The order of section 5
becomes the operation's entry for the error, its `.any`, the kind's entry, the kind's `.any`,
the machine's entry and the machine's `.any`.

**The runtime** (`runtime.zig`, `onError`): it looks up the kind of the window the call was made
in between the operation's routes and the machine's, and tells its probe `kind_error` with the
kind and the route, beside `op_error` and `machine_error`.

**The checks** (`check.zig`): `successorsOf` takes the place a node is reached in, and of an
operation returns its `then`, its routes and the fallbacks it takes there, which a function of
the tables works out per operation and place over the machine's `Error`. `places`,
`reachability`, `windows` (what runs in no window), the rule of a detached operation's routes,
`reopensWith` and `reaching` read the routes so; `allTargets` keeps every route, so that a
target that isn't defined is still named. A fallback that no operation takes in any place it is
reached in is refused.

**The listing of stacks** (`stacks.zig`, `failed`): an operation fails at a stack with the
routes it takes in the kind of the stack.

**The simulator** (`sim.zig`): `Point.kind_error` with the kind and the error of the route, and
`machine_error` only for a route some operation leaves an error to; `unfailed` and `pickFail`
read the routes of the call's place, so an effect is failed with the errors its call routes
where it runs.

**GitDesk** (`src/machine.zig`): `withWindowErrors`, `window_errors` as a copy and
`takesWindowRoute` go; each kind whose windows run operations, `Repository` and `Settings` among
them, names `.errors` with the window's two routes, a cancel that stays quietly and any other
error to `ErrorDialog`; the machine's `errors` take any error to `.stay`, the app's, which
`Op.OpenHelp` then leaves its errors to. `Op.LoadAppState` and `Op.SaveWindows` keep their own
routes.
`test/simulation_test.zig` drops `WindowRoute` and `windowRoute`: the exploration's test holds
every point again, and the gap of the points few seeds reach (3644a14) loses its copies.

**Relations:**

- impacts 3a0633e "The view model of a view an error route opens can't read the error": the
  operations whose errors reach a view are those that take a route to it where they run, which
  types the error the view is handed
  ([the proposal](proposed/a-view-an-error-opens-holds-the-error.md)).
- impacts 5e9e320 "The app's error can be titled by what failed": the operations whose error
  stays the app's are those that take a route of no window to `.stay` or `.quit`
  ([the proposal](proposed/the-apps-error-has-a-model-the-app-core-builds.md)).
- [ADR 0230](0230-the-ui-machine-and-its-format.md): "A detached operation's error routes only
  open views" holds per place, of the routes the operation takes there.
- [ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md): a kind of window
  gains routes of its own, beside its params, its state and its start.
- [ADR 0240](0240-a-windows-stack-of-views-has-a-bound-the-machine-declares.md): the listing
  takes the error routes an operation takes where it runs, not each of the machine's from every
  operation.
- gap 3644a14 "Points few seeds of the exploration reach": the copies of a window's routes go.
