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
- [src/core.zig](../src/core.zig): The core as a library with the C ABI, and its executors in
  `src/exec/`
- [adr/](adr/): The reasons behind the design, as architecture decision records

## 1. Layers

Why: [ADR 0001](adr/0001-zig-core-with-native-shells.md) (Zig core, native shells),
[ADR 0003](adr/0003-pure-core-with-injected-io.md) (pure core, injected IO) and
[ADR 0008](adr/0008-ui-machine-library-stays-in-gitdesk.md) (where the library lives).

- Runtime: the library, unchanged
- App core: the model of repositories, the reducers, the git request builders, the view models
  and form validators (`src/app.zig`)
- Host / bridge: the library, with GitDesk's routes and timers
- Executors: Zig executors for git and files (`src/exec/`). They run the `git` command line
  ([ADR 0042](adr/0042-executors-run-the-git-command-line.md)). GitDesk is a client for plain
  git, so there is no executor for a hosting service's API and no account
  ([ADR 0041](adr/0041-gitdesk-is-a-client-for-plain-git.md))
- Shells: AppKit, WinUI 3 and GTK. The AppKit shell exists, in `shells/macos`
  ([ADR 0045](adr/0045-the-macos-shell-is-a-swift-package-with-one-bridge.md))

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
- **Changes from outside**, such as a terminal `git` command. GitDesk has no file watcher. A
  shell sends the action `app.activated` when the app becomes active again, which runs
  `Op.RefreshStatus`: the status is read again, and the diff that is shown with it
  ([ADR 0044](adr/0044-a-shell-asks-for-a-fresh-status-with-an-action.md)). A watcher inside the
  core would report with `notify` and a status snapshot.
- **Background work**: a periodic fetch, as the task `AutoFetch` (§7.1).
- **Values a type can't rule out.** The app core checks a value where it comes in: an empty
  path in a payload fails the operation with `Input.Invalid`, and a result that holds one is
  refused with `Result.Invalid`, like a failure
  ([ADR 0038](adr/0038-the-app-core-checks-what-a-type-cant-say.md)).

## 3. Executors and routing

Why: [ADR 0042](adr/0042-executors-run-the-git-command-line.md).

- core
  - Operations with an executor (`routed` in `src/exec/executors.zig`):
    - the app's state and its repositories: `Op.LoadAppState`, `Op.CompleteWelcome`,
      `Op.SaveAppSettings`, `Op.CreateRepository`, `Op.AddLocalRepository`,
      `Op.SwitchRepository`, `Op.RemoveRepository`, `Op.SetRepositoryAlias`,
      `Op.SaveDiffSettings`
    - the working tree and commits: `Op.LoadDiff`, `Op.RefreshStatus`, `Op.Commit`, `Op.AmendCommit`,
      `Op.DiscardChanges`, `Op.IgnorePath`, `Op.UndoCommit`, `Op.LoadHistory`
    - the remote: `Op.Fetch`, `Op.Pull`, `Op.Push`, `Op.ForcePush`, `Op.PublishBranch`
  - Runs in: a Zig executor on a thread of the host, which runs `git` as a child process
- shell
  - Operations: clipboard, open in browser, editor, terminal or Finder, notification permission,
    checking for updates, installing the command-line helper
  - Runs in: the shell, over the C ABI
  - A request to open something names its target: a path, a help topic or the global git config.
    It carries no URL ([ADR 0040](adr/0040-an-open-request-names-its-target.md))
  - An operation without an executor is a shell effect too: that is the host's rule. The git
    operations that have none yet reach the shell this way, and a shell fails them with
    `gd_resolve`. They are cloning, the repository settings, worktrees, branches, merging,
    rebasing, cherry-picking, conflicts, comparing, the stash, resetting, checking out and
    reverting a commit, reordering and squashing commits, and tags ([TODO.md](../TODO.md)).
- none
  - Operations: include or exclude a file, commit options, merge strategy, entering or leaving
    amend mode
  - Runs in: the app core itself (`prepare` returns `None`)

How an executor works:

- **It is written on the types of its operation**: it gets the request and returns the
  result, and one that returns the wrong shape doesn't compile. One `Executors` value, with git
  and what it runs with, the queues and the app's state, is the implementation of every
  operation it routes: its `run` takes the operation at compile time, and `Host.routesOf` makes the routes
  ([ADR 0048](adr/0048-a-core-gets-settings-and-a-job-needs-no-host.md),
  [ADR 0051](adr/0051-a-core-reads-nothing-of-its-process-and-the-host-says-its-rules-in-types.md)).
- **It gets the request and its subject**, the path of the repository, and reads nothing else.
  The operations that make a repository current name it in the request instead.
- **It takes the turn of its repository**, runs its git commands in the working tree and ends
  with a status snapshot, all within the turn (§6).
- **The status snapshot** is read with `git status --porcelain=v2 -z --branch --show-stash`,
  `git for-each-ref`, `git remote`, `git rev-list` and `git log` with a format of GitDesk's
  own. It holds the branch, the default branch (the one `origin/HEAD` names, else `main` or
  `master`), the branches and which of them have an upstream, the distance to the upstream,
  the changes, whether there is a stash, the operation in progress and its conflicts, and the
  first page of commits with their tags. A detached HEAD is the branch `HEAD`. A renamed file is
  a deleted and a new one. `unpushedTags` is always 0: which tags the remote lacks is known only
  by asking it.
- **A failure of git** is the error `Git.Failed` with what git printed as its cause. A pull that
  stops at conflicts is `Git.MergeConflict` and a push the remote refuses is `Git.PushRejected`,
  each with the status it left behind.
- **A commit** holds the files its request names and nothing else: the index is set back to the
  last commit and the files are added to it. While a merge, rebase or cherry-pick waits, the
  index holds its result and is kept.
- **Discarding** throws the changes away for good; nothing is moved to the trash. Single lines
  and hunks can't be discarded yet.
- **The remote operations** run git with `--progress`, report the phase and the percentage it
  prints, and kill git when their request is cancelled. They use the remote of the branch's
  upstream, else `origin`.

## 4. Where state lives

Why: [ADR 0004](adr/0004-logic-state-in-the-core.md); for forms,
[ADR 0005](adr/0005-form-rules-in-core-view-models.md) and
[ADR 0046](adr/0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md).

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
- The values of a form
  - Owner: core (the app core), in a `uim.FormStore`. A form opens with the `initial` of its
    fields type (`src/types.zig`); the app core presets it from the model and the view's params,
    and sets it in a reducer: the summary after an undone commit or when amending starts. The
    commit message outlives `ChangesView`; another form is forgotten when its view closes
  - Why: Request builders and reducers read them. Whether the form is valid, its errors, hints
    and edits are the library's: `validate` (`src/app/forms.zig`) is asked for them
- Expanded or collapsed sections, the changes-filter text
  - Owner: shell
  - Why: Nothing reads them yet; they move to the core as soon as a rule does (for example
    `hasChangesHiddenByFilter`)

## 5. Testing

The levels are the library's. GitDesk's tests at each level:

- Layers
  - What: The machine and the app core do no IO and use no host, C ABI or simulator; the
    executors know no app core and no runtime; only `src/core.zig` puts them together; no file
    reads the process ([ADR 0059](adr/0059-a-test-checks-the-layers-from-the-source.md))
  - Uses: `test/layers_test.zig`, which lists every file of `src/` with its layer
- App core
  - What: Journeys through GitDesk's machine: "pushing asks for `Op.Push {branch: main}`"
  - Uses: `test/journey.zig`, which drives `uim.Runtime(M)` with no host; the journeys are in
    `test/journey_*.zig`, one file per part of the app
- Executors
  - What: Each executor against real git in temporary repositories: the status it returns, what
    it leaves in the repository and in the app's state, and how it fails
  - Uses: `test/exec_test.zig`, which calls an executor the way a host does, without one
    (`test/sandbox.zig`). The parsers of git's output have unit tests beside them in `src/exec/`
- Integration
  - What: From the first start to a commit, failures, and fetch, pull and push against a bare
    repository as the remote
  - Uses: `test/host_git_test.zig`: `Host` with the real executors and the test as the shell
- C ABI
  - What: A shell reaches the changes of a real repository through the `gd_` functions
  - Uses: `test/abi_test.zig`, which calls them through the header as a C compiler reads it
- Shell
  - What: The macOS app through a first session: the onboarding, a repository, a diff, a commit
  - Uses: `shells/macos/smoke.sh`, which drives the built app with its UI script. It is
    not part of `zig build test`
- Concurrency
  - What: The work of one repository runs one piece at a time, that of two at the same time
  - Uses: The tests in `src/exec/queue.zig`

A test with git runs in a temporary folder outside every repository, with the app's state in a
folder of its own. Its settings give git a home and a config home in the folder, so git reads
and writes a global config of the test's and never the user's; it still reads the system
config. The commands the harness runs itself have `GIT_CEILING_DIRECTORIES`, which keeps git
inside the folder. The harness finds git on the `PATH` of the test process, as a shell would,
and a test is skipped if there is none. A test of one executor runs it on the library's
`TestJob(op)`, which records the progress it reports; the tests of fetch, pull and push read
it. The tests through the C functions fill `gd_settings`, and set nothing in the environment
of the process.

### 5.1 Simulation testing

Why: [ADR 0012](adr/0012-invariants-checked-by-simulation.md).

The simulator is the library's (`uim/src/sim.zig`). What it needs to know about GitDesk comes
from GitDesk's `World` (`test/gitdesk_world.zig`). `zig build test` runs 30 seeds of 300 messages:

- **A fake git** that answers each request from repositories in memory, with a fresh status
  snapshot, on the repository the request names. Like an executor, it reads what to do from the
  request alone, and fails a request with `Git.Failed` or `Git.PushRejected`. It also changes a
  repository from outside, the way a terminal `git` would. It never reports an error only the
  app core raises: `Form.Invalid`, `Input.Invalid` and `Result.Invalid` are the machine's
  `core_errors`.
- **Payloads.** For names such as `path` or `sha`, it says what a user could pick right now, by
  where the value goes: the `path` of a form is a folder, that of a payload a changed file.
- **Invariants about the live state**, in `test/gitdesk_invariants.zig`, which the `check` hook
  of the `World` calls: conflicted files exist only during a merge, rebase or cherry-pick.
- **Invariants needing the world**, in the `check` hook itself: the status shown belongs
  to the current repository. With nothing in flight, the core's status equals the repository's.
  No notice and no error view reports `Internal` or a result that was refused.

## 6. Threads, the core actor and the C ABI

Why: [ADR 0006](adr/0006-one-core-thread-events-by-callback.md).

The core thread, the mailbox, the host and the C ABI are the library's. What GitDesk adds:

- **The project** (`src/core.zig`) is what `uim.abi` builds a core from: the machine, the app
  core, the executors as the host's routes, and one timer.
- **Timers.** A timer starts `AutoFetch` every five minutes.
- **Changes from outside.** There is no file watcher. The status is fresh after each
  operation, and after `Op.RefreshStatus`, which a shell starts with the action `app.activated`
  when the app becomes active again. It takes the turn of the current repository like any other
  work.
- **Git commands are serialized per repository** by the executors, so a fetch started by a task
  and a commit started by the user never touch the same repository at once. Each repository has
  a queue (`src/exec/queue.zig`): an executor waits for the turn of its repository, and the
  work of different repositories runs at the same time. The commands that write git's global
  config have a queue of their own. Finding the working tree of a folder that is added, and
  `git init` for a new one, run before the repository has a queue. Snapshot versions (§7.1)
  sort out results that arrive in an awkward order.
- **`AutoFetch` is skipped, not queued**, while another remote operation runs: its `when` reads
  `remoteStatus`. A fetch that starts waits for the turn of its repository like any other work.
- **The app's state** is the file `state.json` (`src/exec/store.zig`): whether the onboarding
  is done, the repositories, the current one, their aliases and how a diff is shown. The
  executors read it once and write it whole after each change, to a temporary file that then
  takes its place. It lives in the folder the shell names in `gd_settings`, which must be
  absolute. A repository whose
  folder is gone stays in the list, and the first one that still opens is current at the start.
  The identity is `user.name` and `user.email` of git's global config.
- **What git runs with** is named in `gd_settings`
  ([ADR 0056](adr/0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)): the
  core reads nothing of the process, links no libc for it, and its `Io` holds no environment.
  git is the file `git` names, started by that path with no search (`src/exec/git.zig`); a file
  that is missing fails the operation as `Git.Failed`, with a cause that names the path. A
  child gets the variables of the fields of `gitEnvironment` that are set, and those GitDesk
  sets on purpose (`GIT_TERMINAL_PROMPT=0`, `LC_ALL=C`, `LANGUAGE=C`, `GIT_PAGER=cat`,
  `GIT_EDITOR=true`, `GIT_MERGE_AUTOEDIT=no`), and nothing else. A shell fills each field from a
  variable of its own environment, the same one the core sets for git:

  | Field            | macOS and Linux   | Windows              |
  | ---------------- | ----------------- | -------------------- |
  | `searchPath`     | `PATH`            | `PATH`               |
  | `home`           | `HOME`            | `HOME`               |
  | `user`           | `USER`            | `USERNAME`           |
  | `tempDir`        | `TMPDIR`          | `TEMP` (set as `TEMP` and `TMP`) |
  | `sshAgentSocket` | `SSH_AUTH_SOCK`   | `SSH_AUTH_SOCK`      |
  | `xdgConfigHome`  | `XDG_CONFIG_HOME` | `XDG_CONFIG_HOME`    |
  | `userProfile`    | ignored           | `USERPROFILE`        |
  | `appData`        | ignored           | `APPDATA`            |
  | `localAppData`   | ignored           | `LOCALAPPDATA`       |
  | `systemRoot`     | ignored           | `SYSTEMROOT`         |
  | `programData`    | ignored           | `PROGRAMDATA`        |

  A field that is unset leaves its variable out. The
  map for the commands in a repository, with `GIT_CEILING_DIRECTORIES` beside those, is built
  once, when the queue of the repository is made, and kept beside its turn
  (`src/exec/queue.zig`); it never changes after, so concurrent pieces of work read it without
  a lock and it lives as long as the executors.
- **C ABI.** GitDesk exports the library's functions under the prefix `gd`: `gd_create`,
  which takes a `gd_settings` (the machine's `CoreSettings`) and nothing else, `gd_start`,
  which takes the callbacks and before which every message is dropped, `gd_send`,
  `gd_slice`, `gd_release_event` and so on. `zig build` writes the core as
  `zig-out/lib/libgitdesk.a` and as a dynamic library, and their C header, with the event
  structs, an id type per kind (`gd_view_id` with the `GD_VIEW_*` constants, `gd_op_id`, …), a
  struct for each type a value of the ABI has and the typed inline functions for GitDesk's
  machine (`gd_send_commit_submit`, `gd_edit_CommitMessageForm_summary`, `gd_shown_ChangesView`,
  …), as `zig-out/include/gitdesk.h`. None of them is checked in. Every value of GitDesk's
  machine that crosses is a struct; `zig build test` compares the header's structs and constants
  with the Zig side ([ADR 0017](adr/0017-how-a-value-crosses-the-c-abi.md),
  [ADR 0046](adr/0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)).
- **Typed executors.** The machine names the Zig types of each operation's request and result
  and of each error's data. GitDesk's executors are written on them, so one that returns the
  wrong shape doesn't compile
  ([ADR 0036](adr/0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md)).

### 6.6 The macOS shell

Why: [ADR 0045](adr/0045-the-macos-shell-is-a-swift-package-with-one-bridge.md).

- **Build.** `shells/macos` is a Swift package. Its target `CGitDesk` is a module map for
  `zig-out/include/gitdesk.h`, and the app links `zig-out/lib/libgitdesk.a`. `zig build shell`
  builds both and wraps the app as `shells/macos/.build/GitDesk.app`; `zig build run` runs it.
- **Bridge.** `Bridge.swift` owns the `gd_core`. It fills `gd_settings` from
  `ProcessInfo.processInfo.environment`: the folder `GITDESK_STATE_DIR` names, if that is set,
  else `GitDesk` in the user's Application Support folder; the first executable `git` in an
  absolute folder of its `PATH`, else `/usr/bin/git`; and `PATH`, `HOME`, `USER`, `TMPDIR`,
  `SSH_AUTH_SOCK` and `XDG_CONFIG_HOME` for git, each left out if it is not set. It passes
  itself as the context of the callbacks with `gd_start`; the core holds it until `gd_destroy`. Each callback puts its event or effect into an
  object of `Values.swift` that owns it and releases it in `deinit`, and queues the object for
  the main thread; of the `shown` events that wait, the newest is kept. The views read the C
  structs through the header's typed functions (`gd_shown_ChangesView`, `gd_form_…`) for as
  long as they keep the event. Every message is a typed `gd_send_<action>` or
  `gd_edit_<Form>_<field>` with the revision of the `shown` delivered last.
  `gd_slice` is called on the main thread, and a window is kept like an event.
- **Views.** `Shell.swift` shows the main view of the last event, a sheet for a dialog, an
  `NSMenu` for the menu of a changed file, and an overlay while a request in the event's
  `running` is blocking, which `gd_blocking` finds. The overlay says what the request is
  doing: the `doing` of that entry, the words of the app core's `doing` hook, whatever the
  view. It draws `WelcomeConfigureGit`, `NoRepositoriesView`, `StartErrorView`,
  `ChangesView`, `AddLocalRepositoryDialog` and `ErrorDialog`. Any other view is a sheet that
  can only be closed.
- **The changes view** lists the files with a checkbox each, the diff of the selected file and
  the commit form. The diff is a table that makes views for the rows on screen: the event
  carries the first rows, and a row beyond them is read with `gd_slice`, 200 at a time. The
  header of a hunk has a button for each direction of `diff.expand`. What the diff area shows
  is the view model's `diffArea`: the rows, or why there are none (no changes, no file selected,
  a binary file, a diff too long, no lines changed). The shell shows `gd_DiffArea_text` of it,
  which is empty for the rows, and the commit button's title is the view model's
  `commitButton`.
- **Words** ([ADR 0058](adr/0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)).
  The app's words are the core's, the same on every platform. What never changes is a text of
  the machine (`src/texts.zig`), a `GD_TEXT_<name>` of the header: the titles, explanations,
  labels, placeholders and buttons of the views, and the items of the menu of a changed file
  that are the app's own. A case of an enum has its text (`DiffArea.text`). What has values in
  it is formatted by the app core (`src/app/texts.zig`): the commit button, the branch, the
  commit just made and a notice, which the view model carries, and what a request in flight
  is doing, which its entry in the event's `running` carries. The shell keeps the words of its platform: the
  app and Edit menus, Finder and the default program in the file menu, the standard buttons
  (OK, Cancel, Choose…), its alerts when the core can't start or stops, and the causes it gives
  for an effect of the platform that failed, the path it failed for among them. It also says
  that a view or an effect is not built yet, with the name of its id.
- **Rules.** A control is enabled if the event lists its action. A field of a form sends an
  edit with every keystroke and shows the value and the error the core answers with, once the
  form's `edits` count every edit the bridge sent for the form: the core counts the ones it
  refuses too. It reads the error of a field with `gd_<Form>_error`.
- **Effects.** The shell copies text to the clipboard and opens a path in Finder, the default
  program, the editor for plain text or Terminal, and resolves each with `gd_resolve_<Op>`. It
  fails every other effect at once with `gd_fail`.
- **Becoming active.** The shell sends `app.activated` when the app becomes active and the
  event lists the action.
- **The folder picker** fills the path field of `AddLocalRepositoryDialog` as an edit.

## 7. Requests beside the user, cancelling, typed requests and long lists

### 7.1 Operation modes and tasks

Why: [ADR 0010](adr/0010-operation-modes.md) and, for tasks and snapshot versions,
[ADR 0007](adr/0007-foreground-and-background-requests.md).

- `blocking`: Commit, checkout, merge, clone: work with a dialog or a view that waits for it
- `detached`: Fetch, pull, push
- `concurrent`: Loading diffs, history and comparisons; reading the status again; operations
  that need no request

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
  current, such as a `notify` that arrives late. Only the operations that change the current
  repository (open, create, clone, switch, remove) are exempt.
- **Requests name their repository.** The `subject` of every request, a `Subject`, holds the
  path of the repository that was current when it was made, if one was
  ([ADR 0015](adr/0015-requests-name-their-subject-and-are-tracked-by-id.md)). `Subject` is the
  machine's one subject type; the five operations the app core does itself have none.
- **The requests in flight are the runtime's.** The app core keeps no table of them: the live
  state reads `remoteStatus` and the view models read `activity` from the list the runtime
  hands them, the `doing` hook words each request for that list, and a reducer reads its request and the repository of it from the call
  ([ADR 0039](adr/0039-a-hook-is-called-with-the-types-of-its-case.md),
  [ADR 0047](adr/0047-a-reducer-gets-its-request-and-an-action-has-the-types-of-its-case.md)).
  A reducer takes what the request said, such as the alias that was set, the repository that is
  current after a removal or how a diff is shown after its settings are saved, and doesn't work
  it out again from the model, which may have changed while the request was in flight.
- **Which action led to an operation** is `call.action`, an enum of the actions that can
  reach that operation. The request builders and the reducers switch over it without an
  `else`, so an action that newly reaches an operation doesn't compile until it is handled.
- **Repository identity.** A repository is identified by the path of its working tree,
  everywhere: in the model, in snapshots, in params and requests. Its name in the UI is its
  alias, or the last part of the path, so two repositories may share a name
  ([ADR 0013](adr/0013-repositories-are-identified-by-path.md)).
- **A change from outside** that a watcher inside the core sees is a `notify` of the kind
  `status`. It needs no request and no result, only "something changed, here is the new
  status". A shell has no status to report: it asks for one with `app.activated`.

### 7.2 Progress and cancelling

- **Progress** shows in view models as `activity`, from the latest progress data the runtime
  keeps with each request: the requests in flight in the order they were made, each with its
  id, operation, task and progress. What a request is doing is not there but in the event's
  `running`.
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
- **An expanded diff** is asked for with the lines of the new file it shows: `shown` in the
  request. The app core works them out from the hunks it holds, the hunk the action names and
  its direction (`src/app/diffs.zig`).
- **A refresh** asks for the status and for the diff of the working tree that is shown, with
  the request that would load it as it is shown. Its diff replaces the one shown only if it
  was asked for as that one is shown, of the same file and expanded as far, by a request newer
  than the one that read the diff shown: the model keeps that request's id.
- **A result that breaks a rule** of `src/app/check.zig` is refused: `apply` returns
  `Result.Invalid`, and the operation goes the way of a failure, to its error route or, for a
  concurrent request, to a notice
  ([ADR 0038](adr/0038-the-app-core-checks-what-a-type-cant-say.md)).

### 7.4 Long lists: pages in the core, windows for the shell

- **History.** The view model carries `commits: {total, loaded, items}`, and `HistoryView`
  declares the list `commits` of `CommitInfo` items for `slice`. Near the end of what's
  loaded, the shell sends `history.loadMore`, available while `history.hasMore` of the state. That runs
  `Op.LoadHistory {offset, limit}`.
- **Keeping pages.** A page is `page_size` commits, a constant of the data beside the types
  (`src/types.zig`). Status snapshots carry only the first page, which the executors read with
  it, and the app core asks for the next pages with it. Pages loaded so far are kept as long as
  that first page is unchanged. A new commit shifts every page, so loading starts over, and a
  page that is still loading then is dropped.
- **A page comes with a status.** The executor reads both in one turn. If that status starts
  the history over, the page continues a history that is gone and is not added.
- **Diffs.** Why: [ADR 0043](adr/0043-a-diff-is-hunks-of-lines-and-a-view-lists-rows.md). A
  diff is of one file. The executor reads its patch up to a cap of 4 MiB into hunks of lines
  (`src/exec/patch.zig`): each line with its kind and its numbers in the old and the new file.
  The app core keeps the hunks of the diff that is shown. The view model of `ChangesView`
  carries `diff.lines: {total, items}`, the first 200 rows, where a row is the header of a hunk
  or one of its lines, and `ChangesView` declares the list `diffLines` of `DiffRow` items for
  `slice`. A binary file and a patch beyond the cap have no lines, which `diff.content` says.
- **Expanding a diff.** The executor reads the patch of the whole file and cuts out the hunks
  that show its changes, three lines of context around them and the lines the request names. A
  diff can be expanded while a line of its file is not shown: not a file that is new or
  deleted, not a binary one, not a diff of the whole file, and not one beyond the cap. The diff
  of commits without a file is of several files: it has no lines and can't be expanded.
- A diff that comes with a status in which its file is no change any more is not shown.
