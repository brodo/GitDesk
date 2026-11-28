# A quit runs the machine's quit operation, whatever blocks

## What a person sees

GitDesk saves the repositories open in its windows when it quits, so that the next start opens
them again. Someone presses ⌘Q:

- **While GitDesk starts and still loads what it knows** (the repositories, the settings, git's
  version), before any window shows: GitDesk vanishes at once. Nothing it knows is lost, since
  nothing was opened yet, but GitDesk did not decide it: the part of the app that decides keeps
  Quit out while the start runs, and the window part, finding no Quit to ask for, ends the app
  by itself. The same happens when the Mac logs out or shuts down then.
- **While GitDesk saves its windows** after a first ⌘Q, which takes a moment: a second ⌘Q, or a
  logout, makes GitDesk vanish at once. The window part is not told that a quit is on its way, and
  Quit is kept out while the save runs, so it ends the app itself. "Quitting…", which waits for a
  push, a clone or a commit to end, never shows. A command that runs is told to stop as the app
  ends and nobody hears how it ended: a clone whose git had finished is not in the list at the
  next start, as it is after a quit that waits. The windows may stay frozen on screen until a
  command that writes has run to its end.

Any ⌘Q at any other time is taken: GitDesk saves its windows, then waits for what runs, showing
"Quitting…", and ends.

**What the Mac expects.** AppKit asks an app whether it may end
(`applicationShouldTerminate`), and the app answers now, cancel, or later. Later is for an app
that has to save or ask first; it then says yes or no once it knows (AppKit's header gives
`NSTerminateLater` to an app that shows document sheets before it decides to quit). An app that
asks "Save changes?" and hears Cancel answers no, and keeps running. Apple's online pages could
not be read; AppKit's headers in the SDK say the above.

**What GitHub Desktop does.** It quits at once, whatever runs: its main process's `before-quit`
only notes that the app is quitting, waits for nothing, and asks nothing; the one thing that
holds a quit is an update being installed. GitDesk waits for the calls that run instead
([ADR 0237](0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md)), and this
decision keeps that.

**What a person who writes a machine sees.** The library takes the action that quits on every
view, whatever blocks, only where that action quits and does nothing else. An app that saves at
its quit, or asks "Save changes?", has to give the action another target: an operation that saves
and then quits, or a route to its question. That action is then an action like any other: a call
that blocks keeps it out, and the start is such a call. The library's simulator doesn't know it
quits either: it finds the action that quits by its target alone, so it never sends the app's
⌘Q as the quit it ends a session with, and it searches every view's actions for one, which
exceeds the compiler's limit on a large machine that has none.

**Recommended.** A machine names the operation a quit runs first. ⌘Q is the one action that quits
again, taken whatever blocks: it starts that operation beside whatever runs, while the app takes
nothing else and says that a quit is on its way. The operation saves, or asks with a dialog, as
any call does; where its question is cancelled, the quit is withdrawn and the app goes on, and
the window part answers the Mac no. Otherwise the quit waits for what runs, as it does now. For
GitDesk the person sees: ⌘Q is always taken, during the start too; a second ⌘Q or a logout waits
for the same "Quitting…" as the first. Undoing it changes what every shell reads of a quit and
the format of every machine that names the operation.

## Decision

- **A machine names its quit's operation, `at_quit`.** It is optional; a machine without it quits
  as it does now. Its `then` is `.quit`, which says what follows it, and it has no error routes.
  No action, route, `then` or task reaches it: it runs at a quit and nowhere else.
- **The action that quits is the action whose `do` is `.quit`,** an app or a global action, taken
  on every view whatever blocks, as it is now. An app that saves or asks names it so and puts the
  saving and the asking in its quit's operation, not in a route of the action.
- **Every way to a quit runs it:** the action, and a route, a `then` or an error route that goes
  to `.quit`. A quit reached while the quit's call runs, or after it, is refused as `busy`.
- **The quit's call runs beside every call and holds no slot,** as a task's call holds none: it is
  made whatever blocks, the start among it (tried below). It is made in the window the quit was
  sent to, also for an app action sent to the window in front, and in no window for one sent to
  the app. It follows no target; its `step` hears every outcome, and may ask with the views of its
  `asks` in its window as any call that asks does
  ([ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md)). A quit's call of no
  window asks nothing: a question there fails it with `Internal`, as it fails any call of no
  window.
- **While the quit's call runs, the app is deciding to quit.** The runtime refuses every action as
  `busy`, a second quit and a close among them, but the actions of the view the quit's call asks
  with and the edits of its form; it refuses a notification, a cancel of another call and a start
  of a task, and turns the runs of the sources off, as at a quit now. The other calls go on and
  are not told to stop: a call that ends meanwhile follows no target, so the windows stay as the
  quit found them and nothing opens over its question.
- **The quit's call decides by how it ends.** With `Cancelled`, its question cancelled or its
  `step` ending it so, the quit is withdrawn: the runtime takes actions again, the windows are
  shown as the model says, the runs of the sources are turned on again where they hold, and the
  event counts the quit withdrawn. Every other end, `done` or an error, goes on to the quit as it
  is now: every call stops and is waited for, and `finished` follows the last, or the quit's own
  end where none runs.
- **The event says which part of a quit the app is in:** none, deciding, or waiting for the calls
  that run, and how many quits were withdrawn in the session, a number that grows, so a shell that
  drops an event for a newer one misses none. A shell answers the platform's question at the end:
  yes at `finished`, no where the count grew since it asked.
- **The simulator reads the action that quits from the app and the global actions,** within the
  compiler's default limit of branches, and sends it as the quit it does now: once in
  `quit_weight` sends of an action, and as its last. A machine with a quit's operation has the
  points of the quit's call, and of a quit withdrawn where that operation asks; the simulator
  answers the question of the quit's call as it answers any, and holds that a call that ends while
  the app decides follows no target, and that after a withdrawal the actions are offered again.

## Tried

A spike on the runtime before this decision, on a machine whose start is a blocking call in no
window and which quits two ways: an app action that saves and then quits, as GitDesk's ⌘Q is
written, and one whose `do` is `.quit`. It became
[uim/test/at_quit_test.zig](../../uim/test/at_quit_test.zig), the test of what is built, which
holds the facts below as they are now.

- While the start runs, the action that quits is taken, and the one that saves first is refused as
  `busy`.
- While the save runs, the runtime is not quitting: a second ⌘Q is refused as `busy`, in a window
  and with none, and the event's `quitting` is false. The action that quits is taken.
- A task's call of the app starts while the start runs, holds no slot, follows no target, and the
  quit waits for it: the runtime already makes a call beside a blocking call of the app's slot, so
  the quit's call needs no slot of its own.
- Whether a machine quits is read from its app and global actions within the compiler's default
  limit of branches on a machine whose 41 views accept 1240 actions, none of which quits. The
  simulator's search of every view's actions on that machine exceeds it, at
  `uim/src/sim.zig:275`: "evaluation exceeded 1000 backwards branches", in a case of
  `uim/test/refused/` the library's build expected to fail so; that machine's simulator now
  compiles, in the test above. GitDesk's machine compiled its simulator because a view early in
  its list, the start that failed, had a button whose `do` is `.quit`.

Tried once built, in the same test: a question of the quit's call, which holds no slot, over a
window whose blocking call runs. It opens over the window and takes its answer and its cancel,
while the window's own actions stay out; a question another call asks meanwhile opens once the
quit is withdrawn.

## Considered options

- **The action that quits is taken whatever blocks wherever its target leads to a quit,** through
  an operation whose `then` is `.quit`. The operation is then reached while a slot is taken and
  fails with `Busy`, and a route to a question reaches a view that blocks open in no slot. It needs
  the quit's call of this decision and hides it behind a reading of targets. Refused.
- **An action marked to be taken whatever blocks,** beside the action whose `do` is `.quit`. The
  machine then has two quits, the simulator still can't tell which one ends a session, and the
  operation the marked one reaches must still run outside every slot. Refused.
- **The quit's operation runs after the calls have stopped and ended.** An app that asks "Save
  changes?" asks before anything stops, as its Cancel leaves everything running; asked after, a
  Cancel finds the fetch it stopped gone. For GitDesk the saved windows are the same either way.
  Refused.
- **A hook of the app core that the runtime calls at a quit,** handing back effects. A hook that
  orders effects, asks and keeps what it found is an operation with steps; a second kind of call
  is a second table of calls. Refused.
- **The targets of the calls that end while the app decides are held, and followed after a
  withdrawal.** A target followed late opens a view or an error over a model that moved on, a
  minute after its call ended. Refused: such a call's window shows its views again, as at `.stay`,
  and the model has what its `step` heard.
- **The shell ends the app itself where the core offers no quit,** as GitDesk's does now. The core
  decides a close and a quit
  ([ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)), and a shell
  that ends the app kills what runs without the core hearing it. Refused.
- **A quit's call that asks in every window,** one question per document. The quit's call asks in
  its own window; an app with several documents to save asks about all of them in one dialog, as
  the Mac's alert that offers to review the changes of several documents does. Not built.

## Consequences

- To undo: the format loses `at_quit`, and every machine that names it gives its action that quits
  a route again; the runtime's quit loses its deciding part; the event and the C header lose the
  part of a quit and the count of quits withdrawn, which every shell reads; a log's check of each
  event changes, so a log recorded before does not replay its checks; the simulator's quit and its
  points change, which every world meets. It is hard to undo.
- A quit is never kept out while the core lives: a shell always sends it, and asks the platform to
  wait. A shell ends the app by itself only where the core failed.
- The quit's call runs beside the start: an app core decides what it saves before its state has
  loaded, and saves nothing there, since a model that loaded nothing would overwrite what is saved.
- A call that ends while the app decides follows no `then`: after a withdrawn quit, a clone that
  finished meanwhile is in the list and its window didn't switch to it.
- The quit's question opens over the window the quit was sent to, also over a call that blocks it;
  a shell draws the dialog above the call's progress.

## In the library and in GitDesk

- **Format** (`uim/src/def.zig`, ui-machine-format.md sections 1, 3, 5 and 10): `Machine.at_quit:
  ?Name`, an operation. Section 3's rule on the action that quits loses "an app that asks before
  it quits gives that action a route to its question"; section 5.2 says the quit's call holds no
  slot; section 10 gives `Shown.quit: Quit` (`none`, `deciding`, `waiting`) in place of
  `quitting: bool`, and `Shown.withdrawn: u32`.
- **Checks** (`uim/src/check.zig`, `uim/test/refused/`): `at_quit` names an operation whose `then`
  is `.quit`, with no error routes, that no action, route, `then`, error route or task reaches,
  and that asks only where it is `cancellable`, as any operation that asks. The tables record the
  action that quits as they build the app and global actions (`M.quit_action`), which the
  simulator reads in place of a search of every view; the refused case
  `quit_searched_in_every_view` becomes a test that compiles that machine's simulator.
- **Runtime** (`uim/src/runtime.zig`): `quitPhase()` in place of `quitting()`; the quit's call made
  as a task's call is made, in the window of the quit, with `Call.quitting` true for its `step`;
  the gate of a message while deciding; the end of the quit's call, which withdraws the quit at
  `Cancelled` or goes on to today's quit. A replay makes the quit's call from the `send` of the
  quit, so the log's lines are those it has; the check of an event hashes the new fields.
- **Host and C ABI** (`uim/src/host.zig`, `uim/src/abi.zig`, uim-gen): `gd_shown.quit`, an enum of
  the header, and `gd_shown.withdrawn`. The host tells no job to stop while the app decides, and
  every job at the waiting part, as at a quit now.
- **Simulator** (`uim/src/sim.zig`): the action that quits from `M.quit_action`; the points
  `quit_called` and, where `at_quit` asks, `quit_withdrawn`; the invariants of the deciding part
  (only the question's actions offered, no target followed, no job told to stop) and of a
  withdrawal (actions offered again, `withdrawn` one more); a session that withdraws its own last
  quit sends it again, as one not taken.
- **GitDesk's machine** (`src/machine.zig`): `app.quit` is `.do = .quit`; `.at_quit =
  .@"Op.SaveWindows"`, whose `then` is `.quit` and which loses its error route; `StartErrorView`
  loses `start.quit`, its Quit button sending `app.quit`.
- **GitDesk's app core** (`src/app/steps.zig`): `Op.SaveWindows` is done without saving while the
  start has not loaded the app's state, as it is now after a start that failed.
- **GitDesk's macOS shell** (`shells/macos/Sources/GitDesk/main.swift`, `Windows.swift`): the Quit
  item sends `app.quit` itself, unless a quit is on its way, and so does
  `applicationShouldTerminate`, which answers later, or later again while a quit is on its way; it
  replies yes at `finished` and no where `withdrawn` grew. (The Quit item can't be AppKit's
  `terminate:`, as written first: AppKit's `terminate:` does nothing while a window has a sheet,
  which every dialog of GitDesk is, as the smoke test's first session found.) The branch that
  ends the app at once where the
  core offers no quit goes; `Windows.quit` reads `quit` of the event.

Relations: [ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md) (its
rule on the quit, "an app that asks first"),
[ADR 0237](0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md),
[ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md),
[ADR 0235](0235-what-gitdesk-saves-on-disk.md); issue eadfec5 and the gap 442616b.
