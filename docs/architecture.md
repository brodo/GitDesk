# GitDesk architecture: pure core, injected IO, thin shells

GitDesk has three layers: a Zig core with all logic, IO that is injected into it, and three thin
native shells (AppKit, WinUI 3, GTK). The part that drives the UI is a **reusable library**, the
UI machine library in [uim/](../uim/README.md); GitDesk is its first user.

The library's architecture is described in
[uim/docs/architecture.md](../uim/docs/architecture.md): the layers, the message cycle, executors,
threads, the host, the C ABI, operation modes, cancelling and long lists. This document says how
GitDesk uses it. Its sections have the same numbers as the library's, and each one assumes the
library's section.

- [uim/docs/ui-machine-format.md](../uim/docs/ui-machine-format.md): The machine format
- [src/machine.zig](../src/machine.zig): GitDesk's machine and its conditions, and
  [src/types.zig](../src/types.zig) its types. A machine with a mistake doesn't compile
- [src/app.zig](../src/app.zig): GitDesk's app core, with its request builders, reducers, view
  models and forms in `src/app/`
- [adr/](adr/): The reasons behind the design, as architecture decision records

## 1. Layers

Why: [ADR 0001](adr/0001-zig-core-with-native-shells.md) (Zig core, native shells),
[ADR 0003](adr/0003-pure-core-with-injected-io.md) (pure core, injected IO) and
[ADR 0008](adr/0008-ui-machine-library-stays-in-gitdesk.md) (where the library lives).

- Runtime: the library, unchanged
- App core: the model of repositories, the reducers, the git request builders, the view models
  and form validators (`src/app.zig`)
- Host / bridge: the library, with GitDesk's routes and timers
- Executors: Zig executors for git, files and the clock. GitDesk is a client for plain git, so
  there is no executor for a hosting service's API and no account
  ([ADR 0041](adr/0041-gitdesk-is-a-client-for-plain-git.md))
- Shells: AppKit, WinUI 3 and GTK

## 2. The message cycle

The cycle is the library's. What GitDesk adds:

- **Operations without IO**: including or excluding a file, and entering amend mode.
- **Requests that say everything.** An executor gets the request and its subject, never the
  params of the call, its payload or the model. So every operation that reaches an executor and
  needs more than the repository has a request type, and the request holds the values
  themselves: the checked values of the form that was submitted, the branch, sha or path the
  params stand for, the path a folder and a name make (§7.3).
- **Errors with data.** A merge conflict comes with the repository status it left behind.
- **Status snapshots.** Multi-step git work, such as writing the tree, committing and refreshing
  the status, happens inside one executor call. Git executors return a fresh **status snapshot**
  with every result, the way GitHub Desktop re-reads `git status` after each operation.
- **Changes from outside**: the file watcher, or a terminal `git` command, reported with
  `notify`.
- **Background work**: a periodic fetch, as the task `AutoFetch` (§7.1).
- **Values a type can't rule out.** The app core checks a value where it comes in: an empty
  path in a payload fails the operation with `Input.Invalid`, and a result that holds one is not
  applied ([ADR 0038](adr/0038-the-app-core-checks-what-a-type-cant-say.md)).

## 3. Executors and routing

- core
  - Operations: git, the file system
  - Runs in: Zig executors (thread pool)
- shell
  - Operations: clipboard, open in browser, editor, terminal or Finder, notification permission,
    folder picker
  - Runs in: the shell, over the C ABI
  - A request to open something names its target: a path, a help topic or the global git config.
    It carries no URL ([ADR 0040](adr/0040-an-open-request-names-its-target.md))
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
  - Why: Operations act on it. A file is selected when its diff is asked for, not when the diff
    arrives, so its row is highlighted at once
- Settings, last repository, recent branches
  - Owner: core
  - Why: They survive restarts
- Expanded or collapsed sections, the changes-filter text
  - Owner: shell
  - Why: Nothing reads them yet; they move to the core as soon as a rule does (for example
    `hasChangesHiddenByFilter`)

## 5. Testing

The levels are the library's. GitDesk's tests at each level:

- App core
  - What: Journeys through GitDesk's machine: "pushing asks for `Op.Push {branch: main}`"
  - Uses: `test/journey.zig`, which drives `uim.Runtime(M)` with no host; the journeys are in
    `test/journey_*.zig`, one file per part of the app
- Integration
  - Uses: `Host` + a fake git and a fake shell
- Concurrency and scale
  - What: Operation modes, tasks, stale snapshots, progress, cancelling, typed checks, paging
  - Uses: `Host` + fakes; the fake git keeps a request in flight
- Executors
  - What: Real git against temporary repositories
  - Uses: Zig tests

### 5.1 Simulation testing

Why: [ADR 0012](adr/0012-invariants-checked-by-simulation.md).

The simulator is the library's (`uim/src/sim.zig`). What it needs to know about GitDesk comes
from GitDesk's `World` (`test/gitdesk_world.zig`). `zig build test` runs 30 seeds of 300 messages:

- **A fake git** that answers each request from repositories in memory, with a fresh status
  snapshot, on the repository the request names. Like an executor, it reads what to do from the
  request alone. It also changes a repository from outside, the way a terminal `git` would.
- **Payloads.** For names such as `path` or `sha`, it says what a user could pick right now.
- **Invariants about the live state**, in `test/gitdesk_invariants.zig`, which the `check` hook
  of the `World` calls: conflicted files exist only during a merge, rebase or cherry-pick.
- **Invariants needing the world**, in the `check` hook itself: the status shown belongs
  to the current repository. With nothing in flight, the core's status equals the repository's.
  No notice reports `Internal` or a result that was refused.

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
  ([ADR 0017](adr/0017-how-a-value-crosses-the-c-abi.md)).
- **Typed executors.** The machine names the Zig types of each operation's request and result
  and of each error's data. GitDesk's executors are written on them with `Executor.typed`, so one that returns the wrong shape doesn't compile
  ([ADR 0036](adr/0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md)).

## 7. Requests beside the user, cancelling, typed requests and long lists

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
  made. What the model holds of a repository (its status, the selection, the history) is
  forgotten when another becomes current. If another repository is current when its outcome arrives, the app core drops the whole
  outcome: status, result and error. It also ignores a snapshot of a repository that isn't
  current, such as a late report from a file watcher. Only the operations that change the current
  repository (open, create, clone, switch, remove) are exempt.
- **Requests name their repository.** The `subject` of every request, a `Subject`, holds the
  path of the repository that was current when it was made, if one was
  ([ADR 0015](adr/0015-requests-name-their-subject-and-are-tracked-by-id.md)). `Subject` is the
  machine's one subject type; the five operations the app core does itself have none.
- **The requests in flight are the runtime's.** The app core keeps no table of them: the live
  state reads `remoteStatus` and the view models read `activity` from the list the runtime
  hands them, and a reducer reads the repository of its request from the call
  ([ADR 0039](adr/0039-a-hook-is-called-with-the-types-of-its-case.md)).
- **Repository identity.** A repository is identified by the path of its working tree,
  everywhere: in the model, in snapshots, in params and requests. Its name in the UI is its
  alias, or the last part of the path, so two repositories may share a name
  ([ADR 0013](adr/0013-repositories-are-identified-by-path.md)).
- **File watching** stays `notify`, of the kind `status`. It needs no request and no result, only
  "something changed, here is the new status".

### 7.2 Progress and cancelling

- **Progress** shows in view models as `activity`, from the latest progress data the runtime
  keeps with each request.
- **Cancellable operations**: clone, fetch, pull, push, force push and publishing a branch.
- **`Cancelled`** is routed to `stay`, so a cancelled clone leaves the dialog open with its
  input, and a cancelled fetch is silent.

### 7.3 Typed requests and results

GitDesk shares one `Status` type across all git results. In the C header it is the struct
`gd_Status`. Every value GitDesk's machine describes becomes a struct: its view models,
lists, payloads, requests, subjects, results, error data, notifications and form fields. A test
checks that none crosses as JSON text.

- **Requests** are built in `src/app/requests.zig`. Operations of one shape share a type:
  - `Branch`: the current branch for fetch, pull, push, force push and publishing a branch; the
    base of a rebase; the branch to compare with.
  - `Commit`, `Repository`, `Worktree`, `Path`: the commit to reset to, check out or revert, the
    repository to switch to, the worktree to switch to or remove, the folder to add.
  - `Identity`: the name and email of the onboarding and of the app settings.
  - `CommitRequest`: a commit and an amended commit.
  - `OpenRequest`: everything opened outside GitDesk, by its `target`.
  - A form with a folder and a name sends the path they make: `CreateRepositoryRequest`,
    `CloneRequest` and `AddWorktreeRequest`.
  - What a request can't hold makes no request: a squash without a commit to squash into, or a
    file without an extension whose extension is to be ignored, fails with `Input.Invalid`.
- **Results beside the status.** `Op.UndoCommit` returns the message of the commit it undid,
  which goes into the commit form. `Op.RemoveRepository` returns the status of the repository its request names as current
  afterwards, so that one is shown with its status at once; without one left, the result holds
  no status.
- **The diff of a commit** is asked for with the commits that are selected: the request of a
  file of theirs, and of more context for a diff, carries their shas and says which diff it
  expands.

### 7.4 Long lists: pages in the core, windows for the shell

- **History.** The view model carries `commits: {total, loaded, items}`, and `HistoryView`
  declares the list `commits` of `CommitInfo` items for `slice`. Near the end of what's
  loaded, the shell sends `history.loadMore`, available while `history.hasMore` of the state. That runs
  `Op.LoadHistory {offset, limit}`.
- **Keeping pages.** Status snapshots carry only the first page. Pages loaded so far are kept as
  long as that first page is unchanged. A new commit shifts every page, so loading starts over,
  and a page that is still loading then is dropped.
- **Diffs** follow the same pattern: a capped first window in the view model, `slice` for the
  lines already loaded, and an operation for more hunks. The executor caps huge diffs and reports
  that it did.
