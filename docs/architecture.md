# GitDesk architecture: pure core, injected IO, thin shells

GitDesk has three layers: a Zig core with all logic, IO that is injected into it, and three thin
native shells (AppKit, WinUI 3, GTK). The part that drives the UI is designed as a **reusable
library**; GitDesk is its first user. The design borrows from
[Crux](https://github.com/redbadger/crux), with one big difference: Crux runs all IO in the
shells, while GitDesk runs git and file IO in Zig, injected as **executors**.

The Python prototype in [prototype/uim](../prototype/uim/README.md) is the executable reference
for everything below. The UI machine itself is specified in
[ux/ui-machine-format.md](ux/ui-machine-format.md).

## 1. Layers

```
 shells (AppKit / WinUI 3 / GTK) ── render view models, send actions and form edits,
        │                            run platform effects (clipboard, open URL, pickers)
        │  C ABI: send · resolve · edit · view       (JSON messages, generated types)
 ┌──────┴────────────────────────────────────────────────────────────┐
 │ bridge / host: routes each effect request to an executor            │
 │   ├─ Zig executors: git, files, network, clock      ← injected       │
 │   └─ shell executors: platform effects               ← over the ABI  │
 ├────────────────────────────────────────────────────────────────────┤
 │ runtime (generic library, pure): the machine file, view stack,       │
 │   availability, routes, error routing, the one pending request       │
 ├────────────────────────────────────────────────────────────────────┤
 │ app core (per project, pure): model, reducers, request builders,     │
 │   view models, form validators                                       │
 └────────────────────────────────────────────────────────────────────┘
```

| Layer | Generic or per project | Does IO? | Prototype |
|---|---|---|---|
| Runtime | generic (the library) | no | `uim.Runtime` |
| App core | per project | no | `gitdesk_app.GitDeskApp` (a `uim.App`) |
| Host / bridge | generic | no; it calls executors | `uim.Host` |
| Executors | per project (some generic: clock, files) | **yes** | `fake_executors.FakeGit`, `FakeShell` |
| Shells | per project and platform | UI only | `demo.py` plays one |

"Pure" means no IO, no clock and no randomness. Time and ids come in as data. The runtime plus the
app core is a deterministic function of the messages it receives, so a recorded message log
replays exactly. That makes it useful for bug reports.

## 2. The message cycle

1. The shell sends a user action: `send(action, payload)`.
2. The runtime checks it (is the action available, does the payload match) and resolves the
   machine's targets. Most actions end at a view, and the runtime returns
   `Shown(view, view_model, actions, …)`.
3. If the machine reaches an **operation**, the app core turns it into **exactly one effect
   request** (`App.prepare`). The runtime returns `Requested(request)` and waits for it:
   - While it waits, `send()` is rejected as *busy*. `Shown` events still arrive (for progress or
     background results) with `busy` set and no actions enabled.
   - Some operations need no IO, such as including or excluding a file, or entering amend mode.
     For those, `prepare` returns `None`. The app core applies them immediately and no request is
     made.
   - `prepare` can also fail early by raising `OpError`. For example, it re-checks a form and
     raises `Form.Invalid`.
4. The host passes the request to an executor, chosen by the operation's name.
5. The host reports the outcome with `resolve(id, result=…)` or `resolve(id, error=OpError(…))`.
6. The app core's reducer folds the result into the model (`App.apply` / `App.apply_error`).
   Errors can carry data; a merge conflict, for example, comes with the repository status it left
   behind. The machine then continues with the operation's `then` or its error route, back to
   step 2.

**One request per operation** keeps the machine simple, and each test step resolves one thing.
Multi-step IO, such as writing the tree, committing and refreshing the status, happens inside one
executor call, which returns one result. Git executors return a fresh **status snapshot** with
every result, the way GitHub Desktop re-reads `git status` after each operation.

**Changes from outside the app** are reported with `notify(kind, data)`: a file watcher, or a
terminal `git` command. The app core folds them in (`App.on_external`), and the runtime shows
the top view again. **Background work that needs IO**, such as a periodic fetch, is a *task*
(§7.1).

**Form edits** go through `edit(form, fields)`, which ends up in the app core's
`edit_form` (§4). They are not actions: they change the model and re-validate it, and the shell
re-renders.

## 3. Executors and routing

The host routes each request to an executor by the operation's name. That mapping is
configuration passed in when the host is built, not part of the machine file, so the format stays
generic:

| Kind | Examples | Runs in |
|---|---|---|
| core | git, the file system, the GitHub API, sign-in token storage | Zig executors (thread pool) |
| shell | clipboard, open in browser, editor, terminal or Finder, notification permission, folder picker | the shell, over the C ABI |
| none | include or exclude a file, commit options, merge strategy, entering or leaving amend mode | the app core itself (`prepare` returns `None`) |

Tests inject fake or scripted executors in the same place.

## 4. Where state lives

The rule: **state goes in the core if a condition, a route, an operation, a validator or a test
reads it, or if it must survive a restart**. Everything else is visual and stays in the shell.

| State | Owner | Why |
|---|---|---|
| Repository facts (status, branches, commits, stash, operation in progress) | core | Conditions and operations read them |
| Navigation: the view stack and its params | core | It *is* the machine |
| Selection: the file, commits, compare branch | core | Operations act on it |
| Form values and validity | core | Validators and `validForm` read them; the shell sends field edits |
| Settings, last repository, recent branches | core | They survive restarts |
| Text being typed (IME composition, caret, undo inside a field) | shell | Native text handling; only the finished value goes to the core |
| Scroll position, focus, hover, column widths, animations | shell | Nothing in the logic reads them |
| Expanded or collapsed sections, the changes-filter text | shell, for now | They move to the core as soon as a rule needs them (for example `hasChangesHiddenByFilter`) |

The app core owns a **model**. Machine conditions read `App.state()`, a projection of that model
that matches the `state` schema in the machine file. Each view gets its own **view model**
(`App.view_model`), so shells render data without computing anything. Each `Shown` event also
carries `actions`, the available actions, so shells enable controls without evaluating any rules.

## 5. Testing

| Layer | What | Uses | Prototype |
|---|---|---|---|
| Runtime | Format semantics: the stack, availability, payloads, requests and resolve, errors | A toy `App` and executor | `test_uim.py` |
| App core | **Journeys**: send an action, check the request it makes, resolve it with a prepared result, check the view, view model and state | No executors at all | `test_gitdesk_app.py` |
| Integration | The core and fake executors fit together | `Host` + `FakeGit` + `FakeShell` | `test_gitdesk_e2e.py` |
| Concurrency and scale | Background tasks, stale snapshots, progress, cancelling, typed checks, paging | `Host` + fakes; `FakeGit.hold` keeps a request in flight | `test_gitdesk_open_questions.py` |
| Executors | Real git against temporary repositories | Zig tests | – |
| Shells | Rendering a view model; sending actions | Few, small UI tests | – |

Most tests should be **app-core journeys**. They need no git and no UI, run in milliseconds, and
make the core's requests explicit: "pushing asks for `Op.Push {branch: main}`". Because the core
is deterministic, randomized tests are cheap too. Good checks are "available actions are never
rejected", "every dialog can be closed" and "the machine never fails".

## 6. The C ABI (sketch)

```c
// all messages are UTF-8 JSON; types for Swift, C# and Vala are generated from the machine file
gd_event* gd_send(gd_core*, const char* action, const char* payload_json);   // Shown | Requested | Rejected | …
gd_event* gd_resolve(gd_core*, uint64_t request_id, const char* outcome_json);
gd_event* gd_edit(gd_core*, const char* form, const char* fields_json);       // form edits re-render
gd_event* gd_notify(gd_core*, const char* kind, const char* data_json);       // changes from outside
gd_event* gd_start_task(gd_core*, const char* task);                         // e.g. "AutoFetch", from a timer
gd_event* gd_progress(gd_core*, uint64_t request_id, const char* data_json);
gd_event* gd_cancel(gd_core*, uint64_t request_id);                          // the executor then fails it: Cancelled
char*     gd_slice(gd_core*, const char* list, uint32_t offset, uint32_t limit); // a window of a long list
void gd_set_shell_executor(gd_core*, gd_shell_executor_fn, void* ctx);       // platform effects
```

The core is a single-threaded actor. Zig executors run on worker threads and post their results
back to it. Events reach the shells on their UI threads. JSON keeps the bridge easy to debug; a
binary encoding can replace it later, behind the generated types.

## 7. Decisions on the former open questions

Each decision below is implemented in the prototype and tested against the fake executors in
`test_gitdesk_open_questions.py`. Generic tests are in `test_uim.py`.

### 7.1 Background work: tasks, beside one foreground request

- **Two kinds of request.** Requests started by user actions are *foreground*: at most one at a
  time, and actions are rejected as busy until it resolves. Requests started by **tasks** are
  *background*: any number can run beside the user and beside a foreground request.
- **Declaring a task.** The machine file declares tasks under `tasks`, for example
  `AutoFetch: {op: Op.Fetch, when: …}`. The host starts them from its timers with
  `start_task(name)`, because time is IO. A task runs only while its `when` holds, and never
  twice at once.
- **No navigation.** A background result or error goes to the app core's reducers, and the top
  view is shown again. Errors become a *notice* in the view model (for example "Couldn't fetch:
  offline"), not a dialog, so an open dialog and its input stay as they are.
- **Repo-wide effects.** In-flight work shows in the state: while a remote operation runs, in the
  foreground or the background, `remoteStatus` is `busy`. That disables Fetch and stops
  `AutoFetch` from starting during a push.
- **Ordering.** Executors number their status snapshots (`version`). The app core ignores a
  snapshot older than the one it holds, so a slow request that finishes late can't undo newer
  facts. Executors still have to serialize git commands per repository; that's their job, not
  the runtime's.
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
     leaves the dialog open with its input, and a cancelled background fetch is silent.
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

### 7.4 Large view models: pages in the core, windows for the shell

- **Small view models.** A view model carries only a first window of a long list, plus counts:
  `commits: {total, loaded, items}`.
- **Windows.** A virtualized list in the shell reads more of what the core already holds with
  `slice(list, offset, limit)`. That's a view-model call with no IO, like a form edit.
- **Loading more.** When the shell scrolls near the end of what's loaded, it sends an action
  (`history.loadMore`, available while `$.history.hasMore`). That runs an operation which loads
  the next page from the executor (`Op.LoadHistory {offset, limit}`).
- **Keeping pages.** Status snapshots carry only the first page. Pages loaded so far are kept as
  long as that first page is unchanged. A new commit shifts every page, so loading starts over.
- Diffs follow the same pattern: a capped first window in the view model, `slice` for the lines
  already loaded, and an operation for more hunks. The executor caps huge diffs and reports that
  it did.

### 7.5 Extracting the library

The library stays inside GitDesk as its own Zig module, with no git names in it, until a second
project uses it. Then the format name changes from `gitdesk-ui-machine/1` to something generic.
The prototype already keeps that split: `uim.py` has no GitDesk logic.

### 7.6 Still open

- Typed error data, and code generation from the schemas.
- Randomized tests over action sequences, with the checks from §5.
- How the Zig executors queue git commands per repository, and whether a background fetch should
  be skipped or wait while a foreground git command runs.
