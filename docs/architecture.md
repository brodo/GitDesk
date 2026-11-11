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
   - While it waits, `send()` is rejected as *busy*, and the shell can show progress.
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

**Changes from outside the app** are reported with `notify(kind, data)`: a file watcher, a
terminal `git` command, a background fetch. The app core folds them in (`App.on_external`), and
the runtime shows the top view again, unless a request is pending.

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
void gd_set_shell_executor(gd_core*, gd_shell_executor_fn, void* ctx);       // platform effects
```

The core is a single-threaded actor. Zig executors run on worker threads and post their results
back to it. Events reach the shells on their UI threads. JSON keeps the bridge easy to debug; a
binary encoding can replace it later, behind the generated types.

## 7. Open questions

- **Background work.** A background fetch, or a file watcher running while the user works, would
  need more than one request in flight, or a separate channel for external events. Today only one
  request at a time is modelled, plus `notify`.
- **Progress and cancelling.** Clone, fetch and push need streamed progress and a `cancel` action.
- **Typed requests and results.** Operations could declare `request` and `result` schemas, the way
  actions declare `payload`. Then the bridge could validate requests and results, and code
  generation could give executors typed interfaces.
- **Large view models.** A large diff or log needs paging or a slice-by-id request, not a full
  re-send on every render.
- **Extracting the library.** It stays inside GitDesk as its own Zig module, with no git
  names in it, until a second project uses it. Then the format name changes from
  `gitdesk-ui-machine/1` to something generic.
