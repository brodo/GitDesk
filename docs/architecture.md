# GitDesk architecture: pure core, injected IO, thin shells

GitDesk has three layers: a Zig core with all logic, IO that is injected into it, and three thin
native shells (AppKit, WinUI 3, GTK). The part that drives the UI is designed as a **reusable
library**; GitDesk is its first user. The design borrows from
[Crux](https://github.com/redbadger/crux), with one big difference: Crux runs all IO in the
shells, while GitDesk runs git and file IO in Zig, injected as **executors**.

The Python prototype in [prototype/uim](../prototype/uim/README.md) is the executable reference
for everything below. The reasons behind the design are recorded as architecture decision records
in [adr/](adr/). The UI machine itself is specified in
[uim/docs/ui-machine-format.md](../uim/docs/ui-machine-format.md).

## 1. Layers

Why: [ADR 0001](adr/0001-zig-core-with-native-shells.md) (Zig core, native shells),
[ADR 0003](adr/0003-pure-core-with-injected-io.md) (pure core, injected IO) and
[ADR 0008](adr/0008-ui-machine-library-stays-in-gitdesk.md) (where the library lives).

```
 shells (AppKit / WinUI 3 / GTK) ── render view models, send actions and form edits,
        │                            run platform effects (clipboard, open URL, pickers)
        │  C ABI: messages in (queued) · events out (callback)   (JSON, generated types)
 ┌──────┴────────────────────────────────────────────────────────────┐
 │ bridge / host: routes each effect request to an executor            │
 │   ├─ Zig executors: git, files, network, clock      ← injected       │
 │   └─ shell executors: platform effects               ← over the ABI  │
 ├────────────────────────────────────────────────────────────────────┤
 │ runtime (generic library, pure): the machine file, view stack,       │
 │   availability, routes, error routing, the requests in flight        │
 ├────────────────────────────────────────────────────────────────────┤
 │ app core (per project, pure): model, reducers, request builders,     │
 │   view models, form validators                                       │
 └────────────────────────────────────────────────────────────────────┘
```

- Runtime
  - Generic or per project: generic (the library)
  - Does IO?: no
  - Prototype: `uim.Runtime`
- App core
  - Generic or per project: per project
  - Does IO?: no
  - Prototype: `gitdesk_app.GitDeskApp` (a `uim.App`)
- Host / bridge
  - Generic or per project: generic
  - Does IO?: no; it calls executors
  - Prototype: `uim.Host`
- Executors
  - Generic or per project: per project (some generic: clock, files)
  - Does IO?: **yes**
  - Prototype: `fake_executors.FakeGit`, `FakeShell`
- Shells
  - Generic or per project: per project and platform
  - Does IO?: UI only
  - Prototype: `demo.py` plays one

"Pure" means no IO, no clock and no randomness. Time and ids come in as data. The runtime plus the
app core is a deterministic function of the messages it receives, so a recorded message log
replays exactly. That makes it useful for bug reports.

## 2. The message cycle

1. The shell sends a user action: `send(action, payload)`.
2. The runtime checks it (is the action available, does the payload match) and resolves the
   machine's targets. Most actions end at a view, and the runtime returns
   `Shown(view, view_model, actions, …)`.
3. If the machine reaches an **operation**, the app core turns it into **exactly one effect
   request** (`App.prepare`). The operation's *mode* says what the machine does meanwhile (§7.1):
   - For a **blocking** operation the runtime returns `Requested(request)` and waits. While it
     waits, `send()` is rejected as *busy*. `Shown` events still arrive (for progress or other
     results) with `busy` set and no actions enabled except quitting.
   - For a **detached** or **concurrent** operation the machine continues at once, so the user
     can go on while the request runs.
   - Some operations need no IO, such as including or excluding a file, or entering amend mode.
     For those, `prepare` returns `None`. The app core applies them immediately and no request is
     made.
   - `prepare` can also fail early by raising `OpError`. For example, it re-checks a form and
     raises `Form.Invalid`.
4. The host passes the request to an executor, chosen by the operation's name.
5. The host reports the outcome with `resolve(id, result=…)` or `resolve(id, error=OpError(…))`.
6. The app core's reducer folds the result into the model (`App.apply` / `App.apply_error`).
   Errors can carry data; a merge conflict, for example, comes with the repository status it left
   behind. After a blocking operation the machine then continues with the operation's `then` or
   its error route, back to step 2.

**One request per operation** keeps the machine simple, and each test step resolves one thing.
Multi-step IO, such as writing the tree, committing and refreshing the status, happens inside one
executor call, which returns one result. Git executors return a fresh **status snapshot** with
every result, the way GitHub Desktop re-reads `git status` after each operation.

**Changes from outside the app** are reported with `notify(kind, data)`: a file watcher, or a
terminal `git` command. The app core folds them in (`App.on_external`), and the runtime shows
the top view again. **Background work that needs IO**, such as a periodic fetch, is a *task*
(§7.1).

**Form edits** go through `edit(form, fields)`, which the runtime hands to the app core
(`App.edit`, §4). They are not actions: they change the model and re-validate it, and the shell
re-renders.

## 3. Executors and routing

The host routes each request to an executor by the operation's name. That mapping is
configuration passed in when the host is built, not part of the machine file, so the format stays
generic:

- core
  - Examples: git, the file system, the GitHub API, sign-in token storage
  - Runs in: Zig executors (thread pool)
- shell
  - Examples: clipboard, open in browser, editor, terminal or Finder, notification permission,
    folder picker
  - Runs in: the shell, over the C ABI
- none
  - Examples: include or exclude a file, commit options, merge strategy, entering or leaving amend
    mode
  - Runs in: the app core itself (`prepare` returns `None`)

Tests inject fake or scripted executors in the same place.

## 4. Where state lives

Why: [ADR 0004](adr/0004-logic-state-in-the-core.md); for forms,
[ADR 0005](adr/0005-form-rules-in-core-view-models.md).

The rule: **state goes in the core if a condition, a route, an operation, a validator or a test
reads it, or if it must survive a restart**. Everything else is visual and stays in the shell.

- Repository facts (status, branches, commits, stash, operation in progress)
  - Owner: core
  - Why: Conditions and operations read them
- Navigation: the view stack and its params
  - Owner: core
  - Why: It *is* the machine
- Selection: the file, commits, compare branch
  - Owner: core
  - Why: Operations act on it
- Form values and validity
  - Owner: core
  - Why: Validators and `validForm` read them; the shell sends field edits
- Settings, last repository, recent branches
  - Owner: core
  - Why: They survive restarts
- Text being typed (IME composition, caret, undo inside a field)
  - Owner: shell
  - Why: Native text handling; only the finished value goes to the core
- Scroll position, focus, hover, column widths, animations
  - Owner: shell
  - Why: Nothing in the logic reads them
- Expanded or collapsed sections, the changes-filter text
  - Owner: shell
  - Why: Nothing reads them yet; they move to the core as soon as a rule does (for example
    `hasChangesHiddenByFilter`)

The app core owns a **model**. Machine conditions read `App.state()`, a projection of that model
that matches the `state` schema in the machine file. Each view gets its own **view model**
(`App.view_model`), so shells render data without computing anything. Each `Shown` event also
carries `actions`, the available actions, so shells enable controls without evaluating any rules.

## 5. Testing

- Runtime
  - What: Format semantics: the stack, availability, payloads, requests and resolve, errors
  - Uses: A toy `App` and executor
  - Prototype: `test_uim.py`
- App core
  - What: **Journeys**: send an action, check the request it makes, resolve it with a prepared
    result, check the view, view model and state
  - Uses: No executors at all
  - Prototype: `test_gitdesk_app.py`
- Integration
  - What: The core and fake executors fit together
  - Uses: `Host` + `FakeGit` + `FakeShell`
  - Prototype: `test_gitdesk_e2e.py`
- Simulation
  - What: Random sessions with invariants checked after every message (§5.1)
  - Uses: `Host` + fakes, driven by a seed
  - Prototype: `sim.py`, `gitdesk_sim.py`, `test_simulation.py`
  - Zig: `uim/src/sim.zig` (the simulator), `uim/test/sim_test.zig`
- Concurrency and scale
  - What: Operation modes, tasks, stale snapshots, progress, cancelling, typed checks, paging
  - Uses: `Host` + fakes; `FakeGit.hold` keeps a request in flight
  - Prototype: `test_gitdesk_concurrency_and_scale.py`
- Host
  - What: The mailbox, the callbacks, executors on worker threads, shell effects, timers and the C
    ABI; messages from many threads at once
  - Uses: `Host` + a toy `App` and executor, on real threads
  - Zig: `uim/test/host_test.zig`
- Executors
  - What: Real git against temporary repositories
  - Uses: Zig tests
- Shells
  - What: Rendering a view model; sending actions
  - Uses: Few, small UI tests

Most tests should be **app-core journeys**. They need no git and no UI, run in milliseconds, and
make the core's requests explicit: "pushing asks for `Op.Push {branch: main}`".

### 5.1 Simulation testing

Why: [ADR 0012](adr/0012-invariants-checked-by-simulation.md).

Journeys test the paths someone thought of. A **simulation** sends random messages and checks
after each one that the invariants still hold. It finds the combinations nobody wrote a journey
for: a result that arrives after the user switched repositories, or a menu-bar action used while
a context menu is open.

- **Messages.** The simulator picks among user actions with generated payloads, form edits,
  results and failures of requests in any order, progress, cancelling, tasks, and changes from
  outside. It also sends what a correct shell wouldn't (an unavailable action, a stale revision,
  a bad payload) and checks that those are rejected and change nothing.
- **Payloads.** Values come from each action's payload schema. For names that mean something in
  the project, such as `path` or `sha`, the project says what a user could pick right now.
- **One seed.** Every choice comes from one seeded random generator and the core is
  deterministic, so running a seed again reproduces its violation. Each seed runs twice and both
  runs must take the same course.
- **Shrinking.** Each message is also kept as a step that can be replayed without the seed. A
  violation is reported with the shortest sequence of steps the simulator finds that still
  violates: it replays the steps with chunks left out, then single ones (`sim.shrink`).

The simulator is part of the library, in Python (`prototype/uim/sim.py`) and in Zig
(`uim/src/sim.zig`). What it needs to know about GitDesk is in `gitdesk_sim.py`, in Python only.

The invariants live in three places:

- Generic, for every machine
  - Where: The simulator (`sim.Simulator.check`; `Simulator.generic` in Zig)
  - Examples: An available action is never rejected. The machine never fails and no operation ends
    in `Internal`. Every view other than a main view can be left. A request in flight is held by an
    executor. Once every executor has answered, nothing is running
- About the live state
  - Where: The machine file's `invariants` ([format](../uim/docs/ui-machine-format.md), section 7.1)
  - Examples: Conflicted files exist only during a merge, rebase or cherry-pick
- Needing the world
  - Where: The project's simulation code (`gitdesk_sim.GitDeskSim.check`)
  - Examples: The status shown belongs to the current repository. With nothing in flight, the core's
    status equals the repository's. The app core and the runtime agree on what is in flight

## 6. Threads, the core actor and the C ABI

Why: [ADR 0006](adr/0006-one-core-thread-events-by-callback.md).

### 6.1 The runtime is synchronous

The runtime has no async/await and needs none. Each call takes one message, updates the state and
returns at once; it never waits.

- **Waiting is data.** A request in flight is an entry in a table: the one blocking or detached
  request, and the concurrent requests by id. Each entry stores what happens next: the `then`
  target, the params and the user action. A later `resolve(id, …)` looks the entry up and carries
  on. An async design would keep the same thing in a suspended function.
- **The runtime never starts work.** It hands out requests; executors, shells and timers do the
  work.
- **No language support needed.** Nothing depends on async in the language, which suits Zig: it
  has no language-level async.

The prototype shows this in practice: `FakeGit.hold` keeps requests in flight while a test sends
actions, starts tasks, and reports progress and results in any order, all through plain
synchronous calls.

### 6.2 One core thread with a mailbox

The runtime and the app core aren't thread-safe. A single **core thread** owns them and handles
one message at a time from its **mailbox**:

- `send(action, payload)`, `edit(form, fields)`: Shells, on their UI threads
- `resolve(id, outcome)` for shell effects: Shells, once a platform effect is done
- `resolve(id, outcome)`, `progress(id, data)`: Zig executors, on worker threads
- `start_task(name)`: Timers owned by the core, e.g. every few minutes for `AutoFetch`
- `notify(kind, data)`: The file watcher, or a shell telling the core the app became active again
- `cancel(id)`: Shells (the user pressed Cancel); the core then tells the executor

Messages are handled in arrival order. When results arrive in an awkward order, request ids and
snapshot versions (§7.1) sort it out; no locks around the model are needed.

**Concurrency lives only in the executors.** Git, file and network work runs on a Zig thread pool,
or whatever IO mechanism the executors use, and posts its outcome back to the mailbox. Executors
serialize git commands per repository, so a fetch started by a task and a commit started by the user never
touch the same repository at once (§8). Timers belong to the core's host side, not to the runtime: tests
skip them and call `start_task` directly.

### 6.3 Events are pushed to the shells

Many events don't answer a shell call. A background fetch finishes, a clone reports progress, the
file watcher reports a change. So the core delivers events through a **callback** instead of
return values:

- **Where it runs.** The callback runs on the core thread. Each shell immediately hands the event
  to its UI thread: `DispatchQueue.main.async` on macOS, `DispatcherQueue.TryEnqueue` in WinUI 3,
  `GLib.Idle.add` in GTK.
- **Dropping events.** `Shown` events are complete snapshots, so a shell that falls behind may
  drop all but the newest. It must not drop shell-effect requests.
- **Stale messages.** A shell acts on the last `Shown` it rendered, and the core may be ahead of
  it. Every `Shown` carries a `revision` that changes whenever the view stack changes. The shell
  passes it back with `gd_send`, `gd_edit` and `gd_slice`. A message sent for an older view stack
  is refused, so a second click on a dialog's button can't confirm the dialog that opened in
  between. The shell drops the refusal without telling the user. New data in the same views
  doesn't change the revision, so progress reports never invalidate a click.
- **No deadlocks.** Message calls (`gd_send`, `gd_edit`, …) only queue a message, so they are
  safe from anywhere, including inside the callback. Query calls like `gd_slice` wait for the core
  thread, so they must be made from the UI thread, never from inside the callback.

### 6.4 The host

Why: [ADR 0016](adr/0016-the-host-runs-on-std-io.md).

`uim.Host` (`uim/src/host.zig`) is the core thread. It is built from a runtime, an `Io`, the
routes, the timers and two callbacks, and it has one function per message of §6.2.

- **The mailbox** is an unbounded queue. A message call copies its data, queues it and returns;
  it never waits for the core thread.
- **Executors.** A route names the executor of an operation. The host copies the request into a
  *job* and runs the executor on a thread of the `Io`. The executor returns the outcome or reports
  progress through the job. A request that is cancelled, or that a newer one replaced, has its job
  marked as cancelled, and the executor is told.
- **Shell effects.** An operation without a route goes to the effect callback. The shell reports
  its outcome with `resolve`.
- **Timers.** A timer names a task and an interval. The host starts the task at each interval; a
  task that can't start then is skipped without an event.
- **Events.** Each message ends in at most one event for the callback: `shown`, `rejected`,
  `finished` or `failed`. While the machine waits for a blocking request, the event is a `shown`
  with `busy` set.
- **Wrong calls.** A message that breaks the runtime's contract (an action before `start`,
  cancelling an operation that isn't cancellable, text that isn't JSON) ends in `rejected`. A
  result, a progress report or a cancel for a request that is no longer in flight is dropped.
- **Out of memory.** If the host can't queue or handle a message, it reports `failed` with the
  error `OutOfMemory` once and handles nothing after that.
- **Shutting down.** Destroying the host handles the messages queued so far, tells every executor
  to stop, and waits for them.

### 6.5 C ABI

Why the memory rules: [ADR 0017](adr/0017-strings-across-the-c-abi.md).

```c
// All strings are UTF-8; payloads are JSON. Types for Swift, C# and Vala are generated from the machine file.
typedef void (*gd_event_fn)(void* ctx, const char* event_json);    // shown | rejected | finished | failed
typedef void (*gd_effect_fn)(void* ctx, uint64_t request_id,        // a shell effect to run, e.g.
                             const char* op, const char* payload_json,  // Op.CopyToClipboard {"text": …}
                             const char* subject_json);             // what it acts on (§7.1)

gd_core* gd_create(gd_event_fn on_event, gd_effect_fn on_effect, void* ctx);  // NULL if it fails
void     gd_destroy(gd_core*);  // stops every thread; not from inside a callback

// Messages: queued for the core thread; they return immediately. Outcomes arrive via on_event.
void gd_start (gd_core*);
// `revision` is that of the shown event the user acted on; a stale message is refused (§6.3).
void gd_send  (gd_core*, uint64_t revision, const char* action, const char* payload_json);
void gd_edit  (gd_core*, uint64_t revision, const char* form, const char* fields_json);  // form field edits
// The outcome of a shell effect: {"result": …} or {"error": {"name": …, "cause": …, "data": …}}
void gd_resolve(gd_core*, uint64_t request_id, const char* outcome_json);
void gd_cancel(gd_core*, uint64_t request_id);
void gd_notify(gd_core*, const char* kind, const char* data_json);         // e.g. "appActivated"

// Queries: answered by the core thread from memory (never IO). Call from the UI thread, not from a callback.
char* gd_slice(gd_core*, uint64_t revision, const char* list,                 // a window of a long list;
               uint32_t offset, uint32_t limit);                              // NULL if the revision is stale
                                                                              // or the view has no such list
void  gd_free (gd_core*, char*);                                              // frees what gd_slice returned
```

The functions are `uim.abi.Abi(Project)` (`uim/src/abi.zig`), generic over the project's app
core, routes and timers. `uim.abi.exportAll(Project, "gd")` exports them under a prefix. The
machine is compiled into the core, so the shell doesn't pass it.

- **Strings.** A string passed to a callback is valid only during the callback; the shell copies
  what it keeps. A string passed to a function is copied before the function returns. The string
  `gd_slice` returns belongs to the shell until it calls `gd_free`. A payload may be `NULL`.
- **Events** are one JSON object each, with a `type`:
  - `shown`: `view`, `kind`, `params`, `stack`, `error`, `viewModel`, `actions`, `busy`, `running`
    and `revision`
  - `rejected`: `action` and `reason`
  - `finished`
  - `failed`: `error` and `cause`

Several things stay inside the Zig core and have no ABI functions:
- the Zig executors, which return outcomes and report progress
- the file watcher, which posts `notify`
- the timers, which start tasks

The shells see only the events and the shell effects. JSON keeps the bridge easy to debug; a
binary encoding can replace it later, behind the generated types.

**In the prototype**, `uim.Host` stands in for the core thread. It turns `Requested` events into
executor calls and resolves them synchronously, or later with `DEFER`. It doesn't model threads.

## 7. Requests beside the user, cancelling, typed requests and long lists

The prototype tests all of this against the fake executors in `test_gitdesk_concurrency_and_scale.py`,
and generically in `test_uim.py`.

### 7.1 Operation modes and tasks

Why: [ADR 0010](adr/0010-operation-modes.md) and, for tasks and snapshot versions,
[ADR 0007](adr/0007-foreground-and-background-requests.md).

Each operation has a **mode** in the machine file. It says what the machine does while the
request runs:

- `blocking` (default)
  - The user meanwhile: Waits: actions are rejected as busy, only quitting gets through
  - `then`: Followed when the result arrives
  - A failure: Follows the error route
  - GitDesk uses it for: Commit, checkout, merge, clone: work with a dialog or a view that waits for
    it
- `detached`
  - The user meanwhile: Goes on, but can't start another blocking or detached operation
  - `then`: Followed at once
  - A failure: Follows the error route when it arrives, and opens over whatever is shown
  - GitDesk uses it for: Fetch, pull, push
- `concurrent`
  - The user meanwhile: Goes on freely
  - `then`: Followed at once
  - A failure: Goes to the app core, which shows a notice
  - GitDesk uses it for: Loading diffs, history and comparisons; operations that need no request

- **One slot.** Blocking and detached operations share one slot, so two git operations that
  change the repository never run at once. The `actions` of a `Shown` event leave out every
  action that could start one while the slot is taken.
- **Latest wins.** A newer request for a concurrent operation replaces an older one. Selecting
  three files in a row starts three diff requests, and only the last result is applied. The app
  core hears of each replaced request as the error `Superseded`.
- **Tracked by id.** The app core keeps what it knows about a request in flight (operation,
  task, progress, repository) under the request's id, so two requests of one operation never
  share an entry.
- **Tasks.** The machine file declares tasks under `tasks`, for example
  `AutoFetch: {op: Op.Fetch, when: …}`. The host starts them from its timers with
  `start_task(name)`, because time is IO. A task runs its operation as a concurrent request,
  only while its `when` holds, and never twice at once.
- **No navigation without the user.** The outcome of a concurrent request or a task goes to the
  app core's reducers, and the top view is shown again. Errors become a *notice* in the view
  model (for example "Couldn't fetch: offline"), not a dialog, so an open dialog and its input
  stay as they are. Only the failure of a detached operation opens a dialog later, and it opens
  on top.
- **Repo-wide effects.** In-flight work shows in the state: while a remote operation runs,
  started by the user or by a task, `remoteStatus` is `busy`. That disables Fetch and stops
  `AutoFetch` from starting during a push.
- **Ordering.** Executors number the status snapshots of each repository (`version`). The app
  core ignores a snapshot older than the one it holds for that repository, so a slow request that
  finishes late can't undo newer facts. Executors still have to serialize git commands per
  repository; that's their job, not the runtime's.
- **Switching repositories.** A request belongs to the repository that was current when it was
  made. If another repository is current when its outcome arrives, the app core drops the whole
  outcome: status, result and error. It also ignores a snapshot of a repository that isn't
  current, such as a late report from a file watcher. Only the operations that change the current
  repository (open, create, clone, switch, remove) are exempt.
- **Requests name their repository.** Every request carries the path of the repository that
  was current when it was made (`subject`). An executor acts on that repository, not on the one
  that is current when it runs
  ([ADR 0015](adr/0015-requests-name-their-subject-and-are-tracked-by-id.md)).
- **Repository identity.** A repository is identified by the path of its working tree,
  everywhere: in the model, in snapshots, in params and requests. Its name in the UI is the last
  part of the path, so two repositories may share a name
  ([ADR 0013](adr/0013-repositories-are-identified-by-path.md)).
- **File watching** stays `notify`. It needs no request and no result, only "something changed,
  here is the new status".

### 7.2 Progress and cancelling

- **Progress.** An executor reports progress for any request in flight with
  `progress(id, data)`. The app core stores it (`App.on_progress`), and view models show it as
  `activity`.
- **Cancelling.** Operations marked `cancellable` in the machine file (clone, fetch, pull, push,
  publish) can be cancelled with `cancel(id)`:
  1. The runtime marks the request as cancelling, and `Shown.running` shows that.
  2. The host tells the executor.
  3. The executor stops and fails the request with the error `Cancelled`, or resolves it normally
     if it was too late.
  4. `Cancelled` is routed like any other error. GitDesk routes it to `stay`, so a cancelled clone
     leaves the dialog open with its input, and a cancelled fetch is silent.
- **Late messages.** `progress`, `cancel` and `resolve` for a request that is no longer in flight
  are ignored. They are ordinary races: the user presses Cancel as the result arrives, or a newer
  request replaced the one that just finished.
- **What the shell sees.** `Requested.request.cancellable` and `Shown.running`, which lists every
  request in flight with `cancellable` and `cancelling`. The shell uses them to show Cancel
  buttons.

### 7.3 Typed requests and results

- **Declaring them.** Operations may declare `request` and `result` JSON Schemas. GitDesk shares
  one `Status` schema (`$defs.Status`) across all git results.
- **Requests.** The runtime checks a request before it leaves the core. A bad request is an app-core
  bug: it becomes the error `Internal` and never reaches an executor.
- **Results.** The runtime checks a result when it is resolved. A bad result is an executor bug: it
  becomes `Internal` and isn't applied.
- **Errors** carry a name and optional data; their data isn't typed yet.
- **Next.** The same schemas will drive code generation for typed executor interfaces in Zig and
  typed results in the shells.

### 7.4 Long lists: pages in the core, windows for the shell

- **Small view models.** A view model carries only a first window of a long list, plus counts:
  `commits: {total, loaded, items}`.
- **Windows.** A virtualized list in the shell reads more of what the core already holds with
  `slice(list, offset, limit, revision)`. That's a view-model call with no IO, like a form edit.
- **Loading more.** When the shell scrolls near the end of what's loaded, it sends an action
  (`history.loadMore`, available while `$.history.hasMore`). That runs an operation which loads
  the next page from the executor (`Op.LoadHistory {offset, limit}`).
- **Keeping pages.** Status snapshots carry only the first page. Pages loaded so far are kept as
  long as that first page is unchanged. A new commit shifts every page, so loading starts over.
- Diffs follow the same pattern: a capped first window in the view model, `slice` for the lines
  already loaded, and an operation for more hunks. The executor caps huge diffs and reports that
  it did.

## 8. Open questions

- Typed error data, and code generation from the schemas.
- How the Zig executors queue git commands per repository, and whether a fetch started by a task
  should be skipped or wait while another git command runs.
- How several windows share a core: one view stack per window or one core per window, and what
  they share (the model of a repository, requests in flight, settings).
