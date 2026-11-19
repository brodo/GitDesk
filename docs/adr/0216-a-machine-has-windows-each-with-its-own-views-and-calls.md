# A machine has windows, each with its own views and calls

A core serves one window: "it has one view stack, and its messages and events name no window. An
app with several windows creates a core for each" (`uim/docs/architecture.md`, section 4). The
runtime (`uim/src/runtime.zig`) holds one of each of the things a window has:

- `stack`, the open views, and `revision`, which counts its changes; `send`, `edit` and `slice`
  are refused as `stale` for another revision, and `send` for an action the top view doesn't
  accept.
- `err` and `err_quiet`, the error shown until an accepted action clears it; `form`, what
  `validate` said of the form of the top view, and `edits` and `refused`, per form.
- `pending`, the one slot of the blocking and detached calls ("two of them never run at once"),
  beside `background`, `draining` and `cancelling`, which hold every other call.
- `status`: `new`, `running`, `quitting`, `finished` or `failed`. A quit (`quit`,
  `endQuitting`) waits for every call.

What reads the top view: an action's `when`, a `requires` (`leaveViewsThatLostTheirGround`, top
view only), a route (`RouteCx.view`, null before any view), a task's `when` (`beginTask` reads
`rt.top().?`, and `startTaskInner` refuses a start as `busy` with no view open) and a source's
condition (`updateSources` turns every run off while no view is open). `OpCall` names the `view`
and the `stack` a call was made from, and a detached call's failure "opens over whatever is
shown". The machine's `global` actions are offered by a view with `global = true`, and the one
whose `do` is `.quit` by every view, whatever is on top and whatever blocks
([ADR 0200](0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md)).

`Shown` (`stack`, `error`, `form`, `actions`, `withheld`, `running`, `revision`, `quitting`)
has a stack that is "never empty"; with no view open and a blocking call the event is `waiting`,
and with no view open and none the machine fails with `no_view` (`snapshot`). The app core's
hooks (`Runtime(M).App.VTable`) name no window: `state(arena, running)` is the one live state
every condition reads, `viewModel`, `validate`, `edit`, `onOpen`, `onClose`, `onExternal`,
`sources` and `project` are handed what they are about and nothing of where.

Over the C ABI (`uim/src/abi.zig`, `uim/src/header.zig`), `app_send(core, revision, action,
payload)`, `app_edit` and `app_slice` name no window, and `app_effect` and `app_run` none. The
header uses the word for a part of a long list: `slice` returns an `app_window`, released with
`app_release_window` and read by `app_items_<list>(const app_window *)`; `abi.Window` in Zig.

A log line (`uim/src/message_log.zig`) holds a `Runtime(M).Input`: `send` with its action,
payload and revision, `edit` with its fields and revision, and the other messages, each with a
check of what it led to. The simulator (`uim/src/sim.zig`) chooses among the actions of the last
shown event; a world's `candidates(arena, place, field, shown)` and `check` read that event, and
its points (`Simulation(M).Point`) name views, actions, routes, effects, tasks and sources.

A machine knows its windows: one core, one machine and one session for the whole app, which
opens a window per document and many at once. This is the library's part;
[ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)
builds on it.

## Decision

- **A window is of a kind the machine names, and is known by its kind and its params.** The
  machine lists its kinds in `windows`, each with a name, the type of its `params` (a struct, as
  a view's are; none for a kind with at most one window), the type of its live `state` (none for
  a kind with no state of its own) and its `start`, the target a new window of it begins at:

  ```zig
  .windows = &.{
      .{ .name = .Notebook, .params = NotebookRef, .state = NotebookState, .start = .to(.@"Op.OpenNotebook") },
      .{ .name = .Settings, .start = .to(.SettingsView) },
  },
  ```

  Two windows of one kind never have equal params: the params are what the window shows, and
  opening one that is open brings that one to the front. A kind without params has one window
  at most. The runtime gives each window it opens an id, which grows and is never given again,
  as a run's is; messages and events name a window by it. `M.Window` is the union of the kinds,
  each holding its params, and `M.WindowRef` a window: its id and its `M.Window`.
- **A window has what the runtime has once today:** its stack of views and its revision, its
  error shown, the form of its top view with the edits and refusals of each form, and its slot
  of blocking and detached calls. A blocking call keeps out the actions of its window and of no
  other, so two windows each run a blocking or detached call at once. The calls of one subject
  still run one at a time across every window: the turn is the subject's, not the window's.
- **An effect may take a turn of its own,** for what many calls of different subjects touch for
  one step, such as a file of the app's that calls of several documents write. A call has one
  subject (`subject`, compared by `sameSubject`), held from its first step to its end; with one
  slot per window, the calls that touch such a thing no longer wait for each other. The machine
  names its `turns`, and an effect names the one it takes, `Effect.turn`:

  ```zig
  .turns = &.{.Library},
  .effects = &.{.{ .name = .@"Library.Save", .request = Library, .turn = .Library }},
  ```

  A step that asks for an effect of a turn waits until no effect of that turn asked for before
  it is in flight, in the order the steps asked, across every call and window; it holds the turn
  while its effect runs, and no longer. A call that waits so is at its step with no effect
  handed out, as one that waits for its subject is before its first: `takeStarted` hands the
  effect out when the turn is its, `running` lists the call with no effect, and its `doing` is
  worded by the step it waits to take. The turn of a call's subject is unchanged, and the two
  never wait for each other: a step holds a turn only while its effect is in flight, when it
  waits for nothing, so no two calls wait on each other through them. A quit and a close end a
  call that waits for a turn at once, as they end one that waits for its subject. A cancel of
  such a call ends it at its step with `Cancelled`, its effect never asked of an executor.
- **A window's params are the bottom of every context in it.** An action's context is the
  window's params, then the top view's, then the action's constants, then its payload. A view or
  an operation takes from it the params it declares, so an operation of a window gets the
  window's identity by naming the param, as it gets a view's. A param of a window has one type
  with every param and payload field of its name (section 3.2's rule, extended).
- **Views belong to no kind; the checker finds where each is reached.** Following targets from
  each kind's `start`, from the targets that open a window at a target and from the actions of
  the views it reaches, the checker knows the kinds each view is shown in (`M.kindsOf(view)`). A
  view reached in no kind doesn't compile, as an unreachable view doesn't now.
- **Targets open, change and close windows:**
  - `.open(.Kind)`: the window of `Kind` with the params of the context; where one is open, it
    is brought to the front and nothing else changes; where none is, it opens and begins at its
    kind's `start`, with its params as the context and nothing else (ADR 0221).
  - `.openAt(.Kind, target)`: as `.open`, and then the machine goes on in that window at
    `target`, whether it opened or was open: a clone dialog in a window of no document. Where a
    blocking call holds the window's slot, the window comes to the front and the target is not
    followed; the checker refuses a kind whose `start` can block before a view
    ([ADR 0221](0221-what-a-busy-window-takes-and-what-a-message-to-no-window-is.md)).
  - `.openEach(.Kind)`: a window of `Kind` for each params the app core's reading hook
    `opens(arena, comptime kind)` gives, in its order, each that is not open beginning at the
    kind's `start`: the windows a session restores. The last is brought to the front last.
  - `.reopen(.Kind)`: the window the action is in takes the params of the context, of `Kind`,
    keeping its id: its views close and it begins at the kind's `start`. Where another window has
    those params, that one is brought to the front and this one stays as it is. An action that
    leads to it is not offered while the window's slot is taken, as one that could start a
    blocking call isn't, and one reached from an operation's `then` fails that operation with
    `Busy`; the checker refuses it anywhere else (ADR 0221).
  - `.close`: closes the window it is reached in (below).
  - `.back`, `.home`, `.stay`, `.replace` and a view act in the window the machine is in, as
    they act on the one stack now. A call made in no window (below) goes on only to `.open`,
    `.openAt`, `.openEach`, `.quit`, `.stay` (show the windows again), a route or an operation:
    the checker refuses `.back`, `.home`, `.replace`, `.reopen`, `.close` and a view there.
- **The machine's `start` runs in no window,** as the start runs before any view now. Its
  operation is the app's (below), and it goes on to a target that opens windows, `.openEach` for
  those a session restores. The event of a start that waits shows no window.
- **The app has actions of its own, `app`, offered whatever window is in front and with none.**
  They are the menu bar's items that need no window: a new window, opening a document, the
  settings, About, quitting. An `app` action is sent naming no window; its condition reads the
  app's state and nothing of a window, and its context starts empty. No call of a window keeps
  it out. Every view of every window accepts it too, beside its own, so the menu bar sends an
  item to the window in front where one is and the event lists it there: a `global` or a view's
  own action of the same name wins in its window, as a view's wins over a global one now. Sent
  to a window where no action of the window has its name, it is the app's, acting in no window.
  The action whose `do` is `.quit` is one of `app`, or of `global`, where it is offered in a
  window only. An `app` action is checked against no revision (ADR 0221).
- **A machine names the action that closes a window, once, among its `global` actions:** the
  one whose `do` is `.close`. Every view of every window takes it, one without `global`
  too, whatever is on top and whatever blocks in the window, as the quit is taken now. An app
  that asks before a window closes gives its shell another action for the close, with a route to
  its question, which a blocking call keeps out
  ([ADR 0220](0220-a-window-with-no-view-the-close-that-asks-and-the-steps-of-the-windows.md)).
- **A close waits for the calls of its window,** as a quit waits for every call. With none, the
  window closes at the message. With some, the window is `closing`: it takes no action, the
  driver tells each of its calls' effects to stop, as at a quit, and each call ends with the
  report of the effect it is at, taking no further step; the window closes when the last ends.
  Its runs of sources are turned off at the close. The other windows go on meanwhile. A call a
  newer one replaced, whose effect is still in flight, is waited for too, and a window with no
  view offers the action that closes and the app's actions (ADR 0221).
- **A window's live state is the app core's, of its kind's type; the app has one too.** The
  machine's `state` is the app's live state, read by `.state(.@"a.b")` as now; a kind's `state`
  is its windows', read by a new variable `.window(.@"a.b")` where a window is: a view's
  actions and `requires`, a route reached in a window, a task or a source of a window kind. A
  condition that reads `.window(…)` in a view shown in two kinds reads a path both states have
  with one type, or it doesn't compile; one that reads it where no window is, in an `app`
  action or a source of the app, doesn't compile. The app core gives a window's live state with
  `windowState(arena, comptime kind, window, running)`; the runtime builds it once per message
  for each window a condition reads it in, and forgets it with the app's.
- **What a place with no window reads, what a `.reopen` leaves, and the app's error in the
  event** are in [ADR 0224](0224-what-a-place-with-no-window-reads-and-what-a-reopen-leaves.md):
  `project` is handed the window or none, a `Busy` of a `.reopen` met while an error is routed
  is not routed again, and a cancel of a call of a closing window is refused.
- **Each hook of the app core is handed the window it is about, or none:** `viewModel`,
  `validate`, `edit`, `onRefused`, `onOpen`, `onClose`, `whyNot`, `project` and `slice` get the
  `M.WindowRef` of the view's window; a call has `call.window`, the window it was made in or
  null, which `prepare`, `step`, `subject`, `doing`, `applyError` and `onProgress` read;
  `onExternal` and `onSourceEnded` get the window of the run, null for a source of the app or a
  `notify`. Two new hooks are told of a window: `onOpenWindow(window)` before its first view
  opens, and `onCloseWindow(window)` after its last view closed, a `.reopen` being a close and
  an open of the same id. The app core keeps what is a window's, a form store among it, by the
  window's id. Every hook stays pure: a window is data it is handed.
- **A call is made in a window, or in none.** A call of an action sent in a window, of an
  operation that action leads to, and of a task of a window kind is that window's: its `then`
  and its error routes go on there, a detached one's failure over whatever that window shows. A
  call of the `start`, of an `app` action and of a task of the app is made in no window: the
  app has a slot of its own for its blocking and detached calls, which keeps out no action of a
  window. An error of a call made in no window that is routed to a window's target is shown in
  the window it opens. A window's calls end before it closes, so no call outlives its window.
- **A source and a task are the app's or a window kind's.** `Source.window` and `Task.window`
  name a kind, or none for the app's. A source of a kind is on per window of that kind, while its
  condition holds there, reading that window's state and top view; the `sources` hook is asked
  per window with the window, and each run belongs to it. A task of a kind runs in a window,
  once per window at most: a run of a window starts it there, and `start_task(window, task)`
  names the window. A source and a task of the app read the app's state, and are on and start
  with no window open: the app stays in the menu bar with its clock going.
- **No window is a normal state.** The event then lists no window and the app's actions, and
  the event `waiting` goes: a start that waits is a shown event with no window and its call in
  `running`, and a window whose own blocking call runs before its first view is listed with an
  empty stack. A window with no view and no blocking call of its own fails the machine with
  `no_view` (ADR 0220). What a platform whose apps end with
  their last window does is its shell's: it sends the action that quits where the user closes
  the last window, as ADR 0200 has it.
- **One shown event holds every open window,** in the order they opened, each an `OpenWindow`:
  its id, its kind, its params, its stack, its error, its form, its `actions` (its top view's,
  its global ones and the app's) and `withheld`, its `revision`, whether it is `closing`, and
  `front`, a number below. The event also holds `app_actions`, those offered with no window,
  `running`, every call with its window or none, and `quitting`. It stays a complete snapshot
  that a shell may drop for a newer one. The view models of every open view of every window are
  built with each event, as those of every open view are now.
- **The core says which window comes to the front by a number, not an order.** The app counts
  each window it opens or brings to the front, and a window's `front` is that count at its last
  time. A shell brings forward, in the order of their numbers, the windows whose number grew
  since it drew them, so a dropped event loses nothing. Which window is key or main is the
  shell's to know and the core's not to: a shell sends an item of the menu bar to the window in
  front, and an action of a window to that window.
- **A shell reports a close, and the core decides.** The user's close of a window is the close
  action sent to it; the shell keeps the window until it leaves the event (`windowShouldClose`
  answers false). A window the event lists that the shell doesn't have, it makes; one it has
  that the event doesn't list, it closes.
- **The runtime's API names the window:** `send(window, action, payload, revision)` with
  `window` null for the app, `edit(window, fields, revision)`, `slice(window, list, offset,
  limit, revision)`, `startTask(window, task)` with `window` null for a task of the app;
  `top(window)`, `depth(window)`, `windows()`, `windowOf(id)`. `resolve`, `progress`,
  `cancel`, `post`, `post_task`, `end_run` and `notify` name a call, a run or a kind, as now.
  A message to a window that closed is `stale`, to an id never handed out `unknown_request`,
  and a `startTask` with a window for a task of the app, or none for one of a kind,
  `not_available` (ADR 0221).
- **Over the C ABI:** `app_window_id` is a `uint64_t`, 0 for no window. `app_send(core, window,
  revision, action, payload)`, `app_edit(core, window, revision, form, fields)` and
  `app_slice(core, window, revision, list, offset, limit)`; the typed `app_send_<action>` and
  `app_edit_<Form>_<field>` take the window after the core. `app_shown` holds `windows` and
  `windows_len`, each an `app_window` (`id`, `kind`, `params`, `stack`, `stack_len`, `error`,
  `form`, `actions`, `withheld`, `revision`, `front`, `closing`), and `app_actions`, `running`
  and `quitting`; `app_running`, `app_effect` and `app_run` gain `window`. The functions that
  read a view of an event read it of a window: `app_top(window)`, `app_find_view(window,
  view)`, `app_shown_<View>(window)`, `app_params_<View>(window)`, `app_form_<Form>(window)`,
  `app_shown_as_<Type>(window)`; `app_blocking(event, window)` finds that window's blocking
  call, and `app_find_window(event, id)` a window. `app_window_kind_id` names the kinds
  (`APP_WINDOW_<Kind>`), `app_window_params_<Kind>(window)` reads the params.
- **A part of a long list is a range:** `app_slice` returns an `app_range`, released with
  `app_release_range` and read by `app_items_<list>(const app_range *)`; `abi.Window` is
  `abi.Range`. "Window" is the window's alone, in the header, the code and the docs, whose
  section 7.4 says "ranges for the shell".
- **The log holds the window of each message.** `Input.send` gains `window`, as `edit` and
  `start_task` do; a check's event hash takes in every window. A window opens and closes by the
  messages, so a replay gives the same ids. The digest takes in the kinds, the `app` actions and
  the new targets, so a log recorded before replays no more.
- **The simulator sends to any window.** It chooses a window among those of the last event, or
  the app, and an action offered there; it sends the close of a window as any action, and edits,
  slices and stale revisions per window. A world's `candidates` gets the window of its place,
  and `check` the event with every window. Points: `window_opened`, `window_closed` and
  `window_reopened` per kind, and `closing`, a close that waited for calls; a view, an action
  and a reason stay points of a view, whichever window shows it. Its generic invariants hold per
  window: a window's actions are its top view's and the app's, a blocking call keeps out the
  actions of its window only, a closing window takes none and closes when its calls end, no two
  windows of a kind have equal params, and no call outlives its window. Of the turns of effects:
  no two effects of one turn are in flight at once, a step waits for its turn only behind steps
  of the turn that asked before it, and every one is handed out once the turn is its. A step
  that waited for its turn is a point of the turn (`turn_waited`).
- **A machine that names no `windows` has one kind,** `main`, without params or state of its
  own, opened at the start at the machine's `start` and never closed; its `global` action that
  quits is taken as now. Its runtime, events and log are those of a machine of one kind and one
  window, so a small machine needs none of the above.

## Considered options

- **A core per window,** each window's app a core of its own. The app has one list of
  documents, one set of settings and one saved state, which cores side by side would each read
  and write; one log of a session, not one per window, so a bug report replays what happened
  between two windows; one quit, which waits for every window's calls; and calls, tasks and
  sources that are the app's, such as a clock, which no window owns, or that two windows would
  run twice, such as a watcher of a document open in both.
- **One stack with a window field on each view,** the windows interleaved. A `back` and a
  dialog's rank would have to skip other windows' views, and the revision of one window would
  change with another's.
- **One live state built per window,** the app's facts and the window's in one type, with
  `state(arena, window, running)`. Conditions would not change, but a condition of an `app`
  action could read a window's fact and get a default with no window, and every kind would carry
  the fields of every other; the type says which is whose.
- **One event per window that changed.** A shell would merge them, a dropped one would lose a
  window, and which windows a message changed is not known: a change of the model may change
  every view model.
- **The shell tells the core which window is key,** the app's actions acting there. A message
  each time the user clicks a window, a log full of them, and a model with a fact that only the
  shell can keep right; sending to the window in front says the same with the action.
- **An `app` action takes the window in front as an optional param,** to open in it or in a new
  one. A condition and a route would read whether there is a window; one name accepted by the
  window and by the app says it with the layering the machine has.
- **Windows the app core lists, as sources' runs are,** opened and closed after each message
  by what a hook says. A window opened by an action would wait for a hook to agree, and a close
  the user asked for would be the model's to grant.
- **A close that never waits:** the window closes, its calls go on as the app's, their `then`
  and error routes dropped. A failure of a push would show nowhere.
- **A close refused while its window has a call.** The close button would do nothing for as
  long as a clone runs, with nothing to say why.
- **Window ids the app core makes,** or windows named by their params alone. A `.reopen` keeps
  the window and changes its params, and a C shell would compare params to find its window.
- **`front` as a field of the event naming one window.** A shell that drops an event would lose
  it.
- **The kinds a view is shown in, declared by each view.** Every dialog would list its kinds,
  and a new one that forgets one is not offered there; the checker follows the targets already.
- **A lock in the executor of what many calls touch.** The order of their effects would be the
  threads': no test, simulation or log could say it, and executors would order what the
  runtime orders for every other subject.
- **Several subjects per call,** the turns taken by calls whose subjects share one. Waiting only
  for calls made before it, no two would wait on each other; but a call would hold every subject
  from its first step to its end, so one that touches the shared thing at its last step would
  keep it from every other call for as long as it runs.
- **The subject of a step, any value of `M.Subject`,** each step taking the turn of the subject
  its effect names, beside the call's. A step's subject equal to a call's would have to wait for
  the whole call, and two calls could each hold a subject the other's step waits for. A turn the
  machine names, which only effects take, can't meet a call's subject.
- **Each effect that touches the shared thing as an operation of its own,** queued after the
  call. An operation's `then` follows success alone, the call and its write would be two calls
  with others between them, and the operation queued needs a turn all the same.
- **Keep `app_window` for a part of a list, and call a window something else** (`app_frame`,
  `app_pane`). A window is what every platform and Apple's pages call it; a part of a list is
  the library's own word, and "range" says what it is.

## Consequences

- To undo: hard. It changes the C header (every send, edit and slice, the shown event, the
  typed readers), the format of a log, which replays no older one, and what every world of the
  simulator implements (`candidates` and `check` read windows). The turns of effects, undone
  alone, change the digest, so a log recorded with them replays no more, and the simulator's
  points; a machine that names a turn would order its writes some other way again.
- `uim/src/def.zig`: `Machine.windows` and `Machine.app`; `Window` (`name`, `params`, `state`,
  `start`); `Target.open`, `openAt`, `openEach`, `reopen` and `close`; `Read.window`;
  `Source.window` and `Task.window`; `Machine.turns` and `Effect.turn`. `uim/src/machine.zig`:
  the tables of the kinds, the targets, per view the kinds it is shown in, and per effect its
  turn. `uim/src/compile.zig` and `uim/src/check.zig`:
  `M.WindowKind`, `M.Window`, `M.WindowRef`, `M.WindowParamsOf`, `M.WindowStateOf`,
  `M.kindsOf`, the reach from each kind, the checks above, and the default kind of a machine
  without `windows`; the digest takes in the kinds.
- `uim/src/runtime.zig`: a `Window` struct with what a window has; `windows`, the app's slot,
  `closing` per window; the hooks with their window; `Shown` with `OpenWindow`s, `app_actions`,
  `front`; `Event.waiting` goes; `Running`, `Entry`, `OpCall` and `Run` gain `window`; `Input`
  gains it on `send`, `edit` and `start_task`; `Probe` and `Way` gain the window points. A call
  that waits at a step for the turn of its effect, beside `Turn.waiting` for its subject, and
  `beginWaiting` handing out the effects whose turn came; `calls()` says which turn each waits
  for, which the simulator checks. `M.Turn`, the enum of the turns, is in the digest.
- `uim/src/host.zig`: messages that name a window; at a close, it tells the jobs and the shell
  effects of that window's calls to stop. `uim/src/abi.zig`, `uim/src/cabi.zig`,
  `uim/src/header.zig`: the C side above, `Range` for the part of a list.
  `uim/src/message_log.zig`: the window on each line. `uim/src/sim.zig`: choosing a window, the
  points and the invariants above; `simulateHosted` sends to windows too.
- Tests: `uim/test/` gains a machine of two kinds, with journeys that open, bring to the front,
  reopen and close windows, a blocking call in each of two windows at once, a writer of one
  subject in one window waiting for one in another, a close that waits, an `app` action with no
  window, a source and a task per window and of the app, and a start with nothing restored;
  steps of one turn in calls of two subjects and two windows, which wait in the order asked, a
  call that waits for a turn quit, closed and cancelled, and a call holding its subject while
  its step waits for a turn another call's step holds;
  `test/refused/` gains the checks above; `test/header/` reads windows in C and C++; the logs,
  the large machine and the many actions keep compiling and replaying. The machines of the
  library's tests that name no windows don't change.
- Docs: `uim/docs/architecture.md` section 4 says that a core serves every window of the app;
  sections 2, 5.1, 5.2, 6.3, 6.5, 7.1 and 7.4 say the above; `uim/docs/ui-machine-format.md`
  gains a section on windows, and sections 2, 3, 3.1, 5.1, 5.2, 6, 7.3, 9 and 10 say the above.
  `uim/README.md` says what a machine with windows is.
- Built in steps, each leaving the library's tests and GitDesk passing:
  1. The turns of effects, in the format, the checker, the runtime and the simulator, on the
     one window of today; it needs no window, and changes the digest but not the header.
  2. The part of a list is `app_range` (`abi.Range`), the header and the shell renamed. No
     machine changes.
  3. The runtime keeps its one stack, revision, error, form and slot in one `Window`, a machine
     without `windows` having its one kind, and its API, events, log and header as they are.
  4. `windows`, `app`, the new targets and `.window` in the format and the checker, the runtime
     with many windows, their API and their event, and the log with the window; the host and the
     C ABI hand a machine of one kind the event they hand it now (ADR 0220).
  5. The host, the C ABI and the header with windows; the C header's readers of a
     window; GitDesk passes its one window's id.
  6. The simulator with windows, its points and invariants; the worlds' hooks with the window.

Unproven, and tried first: on a spike machine in `uim/test/` of three kinds and some sixty
views, that the reach from each kind and the check of `.window(…)` against each kind's state
compile within the branch limit the library raises itself (ADR 0134); that a window's params at
the bottom of the context, and `typed.eql` of an `M.Window`, keep the rule of one type per name;
that the subject's turn holds across windows and a close that waits hands a waiting writer of
another window its turn; that a source of a kind turns a window's runs off at its close and its
`.reopen`; that a replay hands out the same window ids; that `front` survives events a shell
drops; that a step's turn of an effect never waits on a call's subject or on another step that
waits, held by an exploration of a spike machine whose calls of two subjects each ask for
effects of one turn at several steps, with quits, cancels and replaced calls among them, where
no session ends with a call left waiting; and the cost of building every window's view models
with each event, measured on GitDesk with three windows of a repository.
