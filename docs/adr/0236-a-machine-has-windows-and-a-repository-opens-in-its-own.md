# A machine has windows, and a repository opens in a window of its own

Superseded by [ADR 0237](0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md)
where a window closes and the app quits while calls run.

This ADR covers what a window is in the UI machine library: a machine's kinds of window, what each
window has of its own, the app's actions, the turn of an effect, how a window closes and how an app
quits. It also covers GitDesk's use of it: one core for the app, and a window per repository. The
format is in [ADR 0230](0230-the-ui-machine-and-its-format.md), the hooks in
[ADR 0231](0231-the-hooks-an-app-core-is-written-against.md), the C side in
[ADR 0232](0232-the-c-abi-and-the-header.md).

## Decision

### One core, many windows

- **One core, one machine and one session serve every window of an app.** An app has one list of
  documents, one set of settings and one saved state, which cores side by side would each read and
  write; one log replays what happened between two windows; one quit waits for every call; and a
  call, a task or a source may belong to no window, as a clock does. A core per window is refused.
- **A window is of a kind the machine names, and is known by its kind and its params.** A kind has
  a name, the type of its params, the type of its live state and the target a new window starts at.
  No two windows of a kind have equal params: the params are what the window shows, so opening one
  that is open brings it to the front. A kind without params has one window at most.
- **The runtime gives each window an id, which grows and is never given again.** Messages and events
  name a window by it, 0 over the C ABI meaning none. A window can take new params and keep its id,
  and a C shell compares no params to find its window; windows open and close by the messages, so a
  replay hands out the same ids.
- **A window has its own stack of views, revision, error, form and slot of blocking and detached
  calls.** A blocking call keeps out the actions of its window and of no other. One stack with the
  windows interleaved is refused: a `back` would skip other windows' views, and one window's
  revision would change with another's.
- **Views belong to no kind.** The checker follows the targets from each kind's start and knows the
  kinds each view is shown in; a view reached in none doesn't compile. A view that lists its kinds
  is refused: a new dialog that forgets one is not offered there.
- **A window's params are the bottom of every context in it,** below the top view's, the action's
  constants and its payload, so an operation gets its window's identity by naming a param.
- **Targets open, change and close windows:** `.open`, `.openAt`, `.openEach` (a window for each
  params the app core's `opens` hook gives: those a session restores), `.reopen` (new params, the
  same id) and `.close`. Windows the app core lists after each message are refused: a close the
  user asked for would be the model's to grant. A kind's start begins with the window's params and
  nothing else, however the window opened.
- **The live state is two: the app's, and each kind's for its windows.** A condition reads the one
  with `.state(…)` and the other with `.window(…)`, which doesn't compile where no window is. One
  state per window with the app's facts in it is refused: an action of the app could read a
  window's fact and get a default.
- **Each hook of the app core is handed the window it is about, or none,** and is told when a window
  opens and closes; the app core keeps what is a window's by its id. Every hook stays pure
  ([ADR 0231](0231-the-hooks-an-app-core-is-written-against.md)).
- **A call, a source and a task are a window's or the app's.** A call made in a window goes on there
  and ends before the window closes. The machine's start, an action of the app and a task of the app
  are made in no window, in a slot of the app's that keeps out no window's action. A source of a
  kind is on per window of it; one of the app is on with no window open.
- **The app has actions of its own, offered whatever window is in front and with none.** They are
  sent naming no window or to the window in front, where a window's action of the same name wins;
  they read nothing of a window and are checked against no revision. The shell does not tell the
  core which window is key: sending an action to the window in front says it without a fact only
  the shell can keep right.
- **No window is a normal state; a window with no view and no blocking call of its own fails the
  machine with `no_view`.** A start that waits is a shown event with no window; a window whose
  blocking start runs is listed with an empty stack, and offers the action that closes and the
  app's. An empty window drawn with no way on, or one that closes by itself, hides a mistake of the
  machine's.
- **One shown event holds every open window, the app's actions, the app's error and every running
  call.** It stays a whole snapshot a shell may drop for a newer one; an event per changed window is
  refused, since a dropped one loses a window. Which window comes forward is a number per window
  that grows, not a field naming one, so a dropped event loses nothing. A shell makes the windows
  the event lists and closes those it doesn't.
- **Every message that acts in a window names it,** in the runtime's API, over the C ABI
  ([ADR 0232](0232-the-c-abi-and-the-header.md)) and in the log
  ([ADR 0233](0233-the-log-of-a-session-and-its-replay.md)). One to a window that closed is refused
  as `stale`, one to an id never handed out as `unknown_request`: no new reason crosses the header.
  In the header "window" means a window alone; a part of a long list is a range (`app_range`).
- **A place with no window reads projections too:** `project` is handed the window or none, so the
  feature is not narrowed by how a hook is handed its window.
- **The simulator sends to any window and to the app, and holds its invariants per window**
  ([ADR 0234](0234-the-simulation-and-what-a-world-implements.md)).
- **A machine that names no windows has one kind with one window,** opened at its start and never
  closed, so a small machine needs none of this.

### The turn of an effect

- **Calls of one subject run one at a time across every window.** The turn is the subject's, held
  for the whole call, not the window's.
- **An effect may take a turn the machine names,** for what calls of different subjects touch for
  one step, such as a file of the app's. A step waits until no effect of that turn asked for before
  it is in flight, and holds the turn only while its effect runs, so no two calls wait on each
  other. A lock in the executor is refused: the order would be the threads', which no simulation
  could hold and no log record. A second subject per call is refused: it would be held for the
  whole call.

### Closing and quitting

- **The action that quits and the action that closes a window are named once in the machine, and
  taken on every view,** whatever is on top and whatever blocks: the ones whose `do` is `.quit` and
  `.close` themselves. Listing them on each dialog is refused. An app that asks first gives its
  shell another action with a route to its question, which a blocking call keeps out.
- **A shell reports a close or a quit, and the core decides.** The shell ends nothing by itself: it
  keeps a window until it leaves the event, and destroys the core at `finished`.
- **A quit waits for every call that runs, and a close for those of its window.** The runtime
  refuses every action there, tells each effect to stop, takes each call's report and lets it take
  no further step; the other windows go on during a close. A close that never waits would drop the
  error routes of its calls, and one refused while a call runs would leave the close button dead.
- **What stopping means is the executor's:** it ends at once or runs to the end of what it does,
  since whether stopping is safe is known where the command runs
  ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)). In GitDesk a git command that
  writes the repository runs to its end, and a transfer or a read is killed.
- **The event says what is waited for:** `quitting` with the calls that run, and `closing` on a
  window. A shell draws it as a blocking call with nothing to cancel. A second quit, and a cancel
  of a call of a closing window, are refused; what ends an app whose command never ends is the
  system's.

### GitDesk

- **A repository opens in a window of its own, on the one core.** The kinds are `Repository`, whose
  params are the repository's path or none (the blank slate and the welcome), `Settings` and
  `About`. A repository is open in one window at most: two would be two models of one working tree
  writing one index. A linked worktree opens in its repository's window.
- **Opening a repository replaces the one in the window, unless a new window is asked for,** as
  Apple's guidelines advise against new windows by default. A window's state is its repository's;
  the app's is the list of repositories, the identity, the settings and what the shell can do.
- **The saved state is a turn, and the executors hold no lock.** Every effect that reads or writes
  it takes the turn for its step; a clone holds it while it saves, not while git clones.
- **The core opens the windows a session restores,** from what a quit saves
  ([ADR 0235](0235-what-gitdesk-saves-on-disk.md)); the system's restoration is off. Tabs, the
  Window menu and each window's frame are the shell's and the system's
  ([ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md)).
- **Closing a window closes it, and every way to quit sends the action that quits.** On macOS the
  app stays with no window open; on a platform whose apps end with their last window, the shell
  sends the quit there.

## Consequences

- To undo: the C header changes (every send, edit and slice, the shown event and its readers, the
  window kinds, `quitting`), with every shell's drawing of windows and of a wait; the log's format
  and the machine's digest, so no recorded log replays; what every world of the simulator
  implements; every hook of an app core; and GitDesk's saved state, which names windows.
- The view models of every open view of every window are built with each event.
- A hook that never ends holds a quit open until the system ends the app, which then kills a
  command that writes, and the lock it holds stays.
