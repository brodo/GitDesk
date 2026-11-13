# GitDesk architecture: pure core, injected IO, thin shells

GitDesk has three layers: a Zig core with all logic, IO that is injected into it, and three thin
native shells (AppKit, WinUI 3, GTK). The part that drives the UI is a **reusable library**, the
UI machine library in [uim/](../uim/README.md); GitDesk is its first user.

The library's architecture is described in
[uim/docs/architecture.md](../uim/docs/architecture.md): the layers, the message cycle, executors,
threads, the host, the C ABI, operation modes, cancelling and long lists. This document says how
GitDesk uses it. Its sections have the same numbers as the library's, and each one assumes the
library's section.

- [uim/docs/ui-machine-format.md](../uim/docs/ui-machine-format.md): The machine file format
- [ux/gitdesk-ui.ziggy](ux/gitdesk-ui.ziggy): GitDesk's machine, and
  [ux/gitdesk-ui.ziggy-schema](ux/gitdesk-ui.ziggy-schema) its types. `zig build fmt` lays both
  out with `ziggy fmt`, and `zig build test` fails when they aren't laid out that way.
  [ux/gitdesk-ui.json](ux/gitdesk-ui.json) is its JSON form, which the prototype reads;
  `zig build json` writes it, and `zig build test` fails when the two differ
- [prototype/uim](../prototype/uim/README.md): The Python prototype, the executable reference for
  both documents
- [adr/](adr/): The reasons behind the design, as architecture decision records

## 1. Layers

Why: [ADR 0001](adr/0001-zig-core-with-native-shells.md) (Zig core, native shells),
[ADR 0003](adr/0003-pure-core-with-injected-io.md) (pure core, injected IO) and
[ADR 0008](adr/0008-ui-machine-library-stays-in-gitdesk.md) (where the library lives).

- Runtime
  - In GitDesk: the library, unchanged
  - Prototype: `uim.Runtime`
- App core
  - In GitDesk: the model of repositories, the reducers, the git request builders, the view models
    and form validators
  - Prototype: `gitdesk_app.GitDeskApp` (a `uim.App`)
- Host / bridge
  - In GitDesk: the library, with GitDesk's routes and timers
  - Prototype: `uim.Host`
- Executors
  - In GitDesk: Zig executors for git, files, the GitHub API and the clock
  - Prototype: `fake_executors.FakeGit`, `FakeShell`
- Shells
  - In GitDesk: AppKit, WinUI 3 and GTK
  - Prototype: `demo.py` plays one

## 2. The message cycle

The cycle is the library's. What GitDesk adds:

- **Operations without IO**: including or excluding a file, and entering amend mode.
- **Errors with data.** A merge conflict comes with the repository status it left behind.
- **Status snapshots.** Multi-step git work, such as writing the tree, committing and refreshing
  the status, happens inside one executor call. Git executors return a fresh **status snapshot**
  with every result, the way GitHub Desktop re-reads `git status` after each operation.
- **Changes from outside**: the file watcher, or a terminal `git` command, reported with
  `notify`.
- **Background work**: a periodic fetch, as the task `AutoFetch` (§7.1).

## 3. Executors and routing

- core
  - Operations: git, the file system, the GitHub API, sign-in token storage
  - Runs in: Zig executors (thread pool)
- shell
  - Operations: clipboard, open in browser, editor, terminal or Finder, notification permission,
    folder picker
  - Runs in: the shell, over the C ABI
- none
  - Operations: include or exclude a file, commit options, merge strategy, entering or leaving
    amend mode
  - Runs in: the app core itself (`prepare` returns `None`)

## 4. Where state lives

Why: [ADR 0004](adr/0004-logic-state-in-the-core.md); for forms,
[ADR 0005](adr/0005-form-rules-in-core-view-models.md).

The library's rule, applied to GitDesk:

- Repository facts (status, branches, commits, stash, operation in progress)
  - Owner: core
  - Why: Conditions and operations read them
- Selection: the file, commits, compare branch
  - Owner: core
  - Why: Operations act on it
- Settings, last repository, recent branches
  - Owner: core
  - Why: They survive restarts
- Expanded or collapsed sections, the changes-filter text
  - Owner: shell
  - Why: Nothing reads them yet; they move to the core as soon as a rule does (for example
    `hasChangesHiddenByFilter`)

## 5. Testing

The levels are the library's. GitDesk's tests at each level:

- Runtime
  - Prototype: `test_uim.py`
- App core
  - What: Journeys through GitDesk's machine: "pushing asks for `Op.Push {branch: main}`"
  - Prototype: `test_gitdesk_app.py`
- Integration
  - Uses: `Host` + `FakeGit` + `FakeShell`
  - Prototype: `test_gitdesk_e2e.py`
- Simulation
  - Prototype: `sim.py`, `gitdesk_sim.py`, `test_simulation.py`
- Concurrency and scale
  - What: Operation modes, tasks, stale snapshots, progress, cancelling, typed checks, paging
  - Uses: `Host` + fakes; `FakeGit.hold` keeps a request in flight
  - Prototype: `test_gitdesk_concurrency_and_scale.py`
- Executors
  - What: Real git against temporary repositories
  - Uses: Zig tests

### 5.1 Simulation testing

Why: [ADR 0012](adr/0012-invariants-checked-by-simulation.md).

The simulator is the library's, in Python (`prototype/uim/sim.py`) and in Zig
(`uim/src/sim.zig`). What it needs to know about GitDesk is in `gitdesk_sim.py`, in Python only:

- **Payloads.** For names such as `path` or `sha`, it says what a user could pick right now.
- **Invariants about the live state**, in the machine file's `invariants`: conflicted files exist
  only during a merge, rebase or cherry-pick.
- **Invariants needing the world**, in `gitdesk_sim.GitDeskSim.check`: the status shown belongs
  to the current repository. With nothing in flight, the core's status equals the repository's.
  The app core and the runtime agree on what is in flight.

## 6. Threads, the core actor and the C ABI

Why: [ADR 0006](adr/0006-one-core-thread-events-by-callback.md).

The core thread, the mailbox, the host and the C ABI are the library's. What GitDesk adds:

- **Timers.** A timer starts `AutoFetch` every few minutes.
- **The file watcher** posts `notify`. A shell also posts it when the app becomes active again.
- **Git commands are serialized per repository** by the executors, so a fetch started by a task
  and a commit started by the user never touch the same repository at once (how they queue is an open question in [TODO.md](../TODO.md)). Snapshot
  versions (§7.1) sort out results that arrive in an awkward order.
- **C ABI.** GitDesk exports the library's functions under the prefix `gd`: `gd_create`,
  `gd_send`, `gd_slice` and so on. `zig build header` writes their C header, with the event
  structs, the `GD_VIEW_*` and `GD_OP_*` constants and a struct for each type a value of the ABI
  has, to `zig-out/include/gitdesk.h`. It is not checked in. Every value of GitDesk's machine
  that crosses is a struct; `zig build test` compares the header's structs and constants with the Zig side
  ([ADR 0019](adr/0019-events-and-values-with-a-schema-cross-the-c-abi-as-structs.md),
  [ADR 0017](adr/0017-strings-across-the-c-abi.md)).
- **Typed executors.** The same step writes `zig-out/include/gitdesk_types.zig`, the Zig types of
  each operation's request and result and of each error's data. GitDesk's executors are written
  on them with `Executor.typed`, so one that returns the wrong shape doesn't compile
  ([ADR 0021](adr/0021-uim-gen-writes-typed-zig-executor-interfaces.md)).
- **In the prototype**, `uim.Host` stands in for the core thread. It turns `Requested` events
  into executor calls and resolves them synchronously, or later with `DEFER`. It doesn't model
  threads.

## 7. Requests beside the user, cancelling, typed requests and long lists

The prototype tests all of this against the fake executors in
`test_gitdesk_concurrency_and_scale.py`.

### 7.1 Operation modes and tasks

Why: [ADR 0010](adr/0010-operation-modes.md) and, for tasks and snapshot versions,
[ADR 0007](adr/0007-foreground-and-background-requests.md).

- `blocking`: Commit, checkout, merge, clone: work with a dialog or a view that waits for it
- `detached`: Fetch, pull, push
- `concurrent`: Loading diffs, history and comparisons; operations that need no request

- **One slot** means two git operations that change the repository never run at once.
- **Latest wins.** Selecting three files in a row starts three diff requests, and only the last
  result is applied.
- **Tasks.** `AutoFetch: {op: Op.Fetch, when: …}`. Its errors become a notice such as "Couldn't
  fetch: offline".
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
- **Requests name their repository.** The `subject` of every request, `$defs.Subject`, holds the
  path of the repository that was current when it was made, if one was
  ([ADR 0015](adr/0015-requests-name-their-subject-and-are-tracked-by-id.md)).
- **Repository identity.** A repository is identified by the path of its working tree,
  everywhere: in the model, in snapshots, in params and requests. Its name in the UI is the last
  part of the path, so two repositories may share a name
  ([ADR 0013](adr/0013-repositories-are-identified-by-path.md)).
- **File watching** stays `notify`, of the kind `status`. It needs no request and no result, only
  "something changed, here is the new status".

### 7.2 Progress and cancelling

- **Progress** shows in view models as `activity`.
- **Cancellable operations**: clone, fetch, pull, push and publish.
- **`Cancelled`** is routed to `stay`, so a cancelled clone leaves the dialog open with its
  input, and a cancelled fetch is silent.

### 7.3 Typed requests and results

GitDesk shares one `Status` type across all git results. In the C header it is the struct
`gd_Status`. Every value GitDesk's machine describes becomes a struct: its view models,
lists, payloads, requests, subjects, results, error data, notifications and form fields. A test
checks that none crosses as JSON text.

### 7.4 Long lists: pages in the core, windows for the shell

- **History.** The view model carries `commits: {total, loaded, items}`, and `HistoryView`
  declares the list `commits` of `$defs.CommitInfo` items for `slice`. Near the end of what's
  loaded, the shell sends `history.loadMore`, available while `$.history.hasMore`. That runs
  `Op.LoadHistory {offset, limit}`.
- **Keeping pages.** Status snapshots carry only the first page. Pages loaded so far are kept as
  long as that first page is unchanged. A new commit shifts every page, so loading starts over.
- **Diffs** follow the same pattern: a capped first window in the view model, `slice` for the
  lines already loaded, and an operation for more hunks. The executor caps huge diffs and reports
  that it did.
