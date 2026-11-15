# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core

- [ ] **Model what the views still show nothing of.** These views have a view model with
  `activity` and `notice` only: the worktree list, the files of a commit and of the stash, and
  the About dialog. `HistoryView` and `StashView` have no view model for the diff they load, so
  its lines reach only `ChangesView`. Including single lines and hunks in a commit changes
  nothing in the model. `Op.CheckForUpdates` returns nothing.
- [ ] **Worktrees.** `Op.SwitchWorktree` returns the status of the worktree, whose path is not
  the current repository's, so it is ignored. Nothing says whether a `worktree` is named by its
  path; `Op.OpenExternal` ignores the one of its params and opens the repository.
- [ ] **Forms that hold less than their dialog.** A request carries what its form holds, so the
  executor is not told: the `.gitignore` and the license of `CreateRepositoryDialog`, the
  ignored files and the git config of `RepositorySettingsDialog`. That dialog doesn't start with
  the remote's URL, which no status carries, so a blank URL leaves the remote as it is.
- [ ] **A repository without a remote.** The remote button and Push open
  `RepositorySettingsDialog`, where the URL of the remote is entered. The dialog doesn't say
  why it opened, and the branch is published in a second step.
- [ ] **Tags of a commit.** `Op.DeleteTag` deletes every tag of its commit; the machine has no
  way to pick one of several.
- [ ] **The message of a commit.** `Op.UndoCommit` returns one `message`, which goes into the
  summary of the commit form, and amend mode starts with the summary alone: a `CommitInfo` has
  no description.
- [ ] **Simulate through the host.** The simulation drives the runtime. The host runs GitDesk's
  app core with the real executors (`test/host_git_test.zig`), but nothing runs random sessions
  through `uim.Host` with the fake git on threads yet.

### Open questions

- Whether leaving amend mode, the commit options and the message of the commit form belong to a
  repository. They survive a switch to another one now.

## GitDesk executors (`src/exec/`)

- [ ] **Executors for the other git operations.** These make a request and have no executor, so
  they reach the shell as an effect it can only fail: `Op.CloneRepository`,
  `Op.SaveRepositorySettings`, `Op.SwitchWorktree`, `Op.AddWorktree`, `Op.RemoveWorktree`,
  `Op.CreateBranch`, `Op.CheckoutBranch`, `Op.StashAndCheckout`, `Op.RenameBranch`,
  `Op.DeleteBranch`, `Op.Merge`, `Op.Rebase`, `Op.CherryPick`, `Op.ResolveConflictedFile`,
  `Op.ContinueOperation`, `Op.AbortOperation`, `Op.LoadCompare`, `Op.StashAll`,
  `Op.RestoreStash`, `Op.DiscardStash`, `Op.ResetToCommit`, `Op.CheckoutCommit`,
  `Op.RevertCommit`, `Op.ReorderCommits`, `Op.SquashCommits`, `Op.CreateTag` and `Op.DeleteTag`.
- [ ] **Changes from outside.** There is no file watcher. A change made in a terminal shows
  when the shell sends `app.activated`, which a dialog doesn't offer, or after the next
  operation. A refresh that finishes after a newer expansion of the same diff replaces it:
  a reducer can't tell which of the two requests is newer.
- [ ] **Discarding.** Single lines and hunks can't be discarded (`Git.Failed`). What is discarded
  is gone, not moved to the trash, and `Op.RemoveRepository` fails if it is asked to move the
  folder there: the trash is the platform's.
- [ ] **Settings are not kept.** The prompts and the branch-switch behavior come from a `notify`
  and are in no request, so `state.json` doesn't hold them. How a diff is shown is saved, but
  `AppState` has no field to load it with.
- [ ] **Diffs.** `canExpand` is of the whole diff: nothing says whether one hunk can still grow
  up or down, so an expansion at the first line of a file changes nothing. A diff of commits
  without a file has no lines. An expansion reads the patch of the whole file. Hidden white
  space is in no request. The diff of several commits
  takes them as the history lists them, newest first, and fails if the oldest is the first
  commit of the repository.
- [ ] **Unpushed tags.** `Status.unpushedTags` is always 0: finding them means asking the remote.
- [ ] **Conflicts without an operation.** A `git stash pop` that conflicts leaves conflicted
  files and no merge, rebase or cherry-pick, which the invariant of the simulation rules out.
- [ ] **Very many files in one commit.** The paths of a commit are arguments of `git add`, so
  their total length is limited by the system.
- [ ] **Credentials.** git never asks on a terminal (`GIT_TERMINAL_PROMPT=0`), and GitDesk has no
  askpass helper: a remote that needs a password works only through a credential helper or an
  SSH agent.
- [ ] **The cost of a status.** A snapshot is up to seven git commands after every operation.
- [ ] **Windows.** The executors are written for it (the environment, `git.exe`, `%APPDATA%`)
  but have only run on macOS, and the test through the C functions is skipped there.

## macOS shell (`shells/macos`)

- [ ] **Views.** It draws `WelcomeConfigureGit`, `NoRepositoriesView`, `StartErrorView`,
  `ChangesView`, `AddLocalRepositoryDialog` and `ErrorDialog`. Every other view is a sheet with
  its name and a button that closes it, so the history, branches, the remote, settings and
  every confirmation are out of reach. There are no menus beside Quit and Edit, no toolbar and
  no keyboard shortcuts.
- [ ] **The changes view.** No "include all" checkbox, no filter, no undo of the last commit
  (its prompt is a dialog the shell doesn't draw), no discard or ignore in the menu of a file,
  no including of lines or hunks, no split layout, no banner of a merge in progress. A long
  line of a diff is cut off at the edge: the list doesn't scroll sideways. The description of
  a commit is a one-line field.
- [ ] **Not run by anyone.** The folder picker, the four items of a file's menu that open or
  copy something, and so the effects behind them, were never clicked: the UI script can't
  drive a panel another process draws, and the effects reach outside the app.
- [ ] **Activity.** A request beside the user (a diff that loads, a refresh) shows nothing; only
  a blocking operation has an overlay. Progress and cancelling have no view.
- [ ] **A failed effect is `Git.Failed`.** The machine has no error for "the shell could not do
  it", so an effect this shell doesn't run fails with a git error and a cause that says so.
- [ ] **The app.** `GitDesk.app` has no icon, is not signed, and is built for the system it is
  built on. The UI script is part of the app in every build.
- [ ] **The smoke test** is a script beside the package, not a step of `zig build test`.

## UI machine library (`uim/`)

### Several windows ([ADR 0023](docs/adr/0023-windows-share-one-core-with-a-view-stack-each.md))

- [ ] **Runtime.** A view stack, revision and blocking slot per window; one model and one table of
  requests in flight. A request remembers its window, and its routes open views there.
- [ ] **Messages and events.** `open_window` and `close_window`; `send`, `edit`, `slice` and
  `Shown` name their window. Tasks and `notify` show every window's top view again.
- [ ] **Closing a window.** Decide per mode what happens to its requests in flight (cancel a
  blocking one, let concurrent ones finish), and test it.
- [ ] **Host, C ABI and header.** A window id on the functions and on `app_shown`.
- [ ] **Simulation.** The simulator opens and closes windows and acts in any of them; a generic
  invariant: a blocking request blocks only its own window.
- [ ] **One-window apps stay simple.** `start` opens the first window, so an app with one window,
  like GitDesk, needs no `open_window`; check that GitDesk's machine needs no other change.

### The machine in Zig ([ADR 0036](docs/adr/0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md))

- [ ] **Doc comments in the header.** The header is written from the Zig types, and Zig can't
  read a doc comment at compile time, so a struct and a field of the header have none.
- [ ] **Tests of what doesn't compile.** `test/check_test.zig` reads the problem of a machine
  that the library's checks refuse. Nothing tests what Zig's compiler or the header refuse: an
  unknown target, a type without a C layout, two things that need one C name.

### Open questions

- None.

## Library friction

Where the library's API got in the way of GitDesk's app core. Each case is finished in the app
core as it is; the list decides the next change to `uim/`.

### A check that only exists at run time

- **Which action led to an operation.** `Op.LoadDiff`, `Op.CopyToClipboard`, `Op.Merge`,
  `Op.LoadCompare`, `Op.IgnorePath`, `Op.OpenExternal` and `Op.OpenConflictExternally` do
  something else for each action that reaches them, so the app core compares `call.action`
  (`src/app/requests.zig:219`, `src/app/requests.zig:293`, `src/app/requests.zig:319`,
  `src/app/reducers.zig:106`). The machine knows which actions reach an operation; the app core
  gets the enum of every action of the machine, and an action it forgets falls into `else`.
- **The payload of an action.** `send` takes any case of `M.Payload`, and the case is named by
  its type, not by the action (`test/journey_changes.zig`: `.{ .Path = .{ .path = … } }`). A
  payload of another type is `rejected` at run time.
- **A result can't be refused.** `apply` returns nothing (`uim/src/runtime.zig:940`), so a
  result that breaks ADR 0038 is dropped with a notice (`src/app.zig:459`) and the machine
  follows the operation's `then` as if it had worked.
- **A request made and then refused.** `prepare` is where the app core learns that a request is
  made, and it changes the model there: the file whose diff is loaded is selected
  (`src/app/requests.zig:334`). The runtime may still refuse a blocking or detached request as
  `Busy` (`uim/src/runtime.zig:1103`); the app core hears of that in `applyError`, for a call
  without a subject. It works because GitDesk's builders that change the model are those of
  concurrent operations, which are never refused.
- **A reducer can't read its request.** `apply` gets the call, not the request `prepare` made
  for it, so a reducer that needs what the request said works it out again from the model:
  which repository is current after a removal (`App.currentWithout`), how a diff is shown after
  its settings are saved (`App.diffSettingsAfter`), and the values of a form that is still open
  (`src/app/reducers.zig:21`). It agrees with the request only while the model stays as it was.
  A diff is expanded if the action was `diff.expand` (`src/app/reducers.zig:149`), and a diff
  that a refresh read again is compared with the selection (`src/app/reducers.zig:156`), not
  with what was asked for.

### The host and the C ABI

- **`create` takes no settings.** `gd_create` gets the callbacks and a context
  (`uim/src/abi.zig:336`), and `Project.create` an allocator and an `Io`
  (`uim/src/abi.zig:358`). So where the app's state lives can't be said by the shell: the core
  reads the environment variable `GITDESK_STATE_DIR` (`src/core.zig:78`), which a test sets for
  the whole process.
- **The `Io` of a core knows no environment.** The ABI creates its `Io.Threaded` without one
  (`uim/src/abi.zig:346`), so a child process started through it gets an empty environment and
  is looked up on a default `PATH`. The executors read the environment from libc
  (`src/exec/git.zig:80`), pass it to every command and look git up themselves
  (`src/exec/git.zig:64`), and the core links libc for it.
- **An implementation per operation.** `Executor.typed` wraps a pointer to a type with one
  `run` (`uim/src/host.zig:188`). GitDesk's 21 executors share one value, so each is an opaque
  type that is a view of it (`src/exec/executors.zig:106`), and the routes are built with a
  pointer cast (`src/exec/executors.zig:91`).
- **A job belongs to a host.** A `Job` holds its host, and `progress` goes through it
  (`uim/src/host.zig:115`, `:132`). A test that calls one executor builds a job by hand with no
  host (`test/sandbox.zig:202`), and can't call an executor that reports progress: those are
  tested through a host and the app core, where the result is seen only as a view model.

### The simulator

- **Candidates go by the name of a field alone** (`uim/src/sim.zig:905`): `path` is a changed
  file for a payload and a folder for the form of `CreateRepositoryDialog`, and the world can't
  tell which is asked for (`test/gitdesk_world.zig:552`).
- **The default executor and the default failure** answer with `typed.blank` values
  (`uim/src/sim.zig:206`, `:231`), which a core that checks its results refuses, so a world has
  to implement both for every operation.
- **A journey has no way to read a request by its id.** The harness keeps the pointers
  `takeStarted` returns, which are valid while the request is in flight
  (`test/journey.zig:158`).

### The C ABI from Swift

Where the C-struct ABI ([ADR 0017](docs/adr/0017-how-a-value-crosses-the-c-abi.md)) made the
macOS shell write something once per type. The shell is finished as it is. Of its about 1,580
lines of Swift without the UI script, about 300 are copying written by hand: 250 in
`shells/macos/Sources/GitDesk/Values.swift`, which is nothing else, and 50 in the message
functions of `Bridge.swift`. They read or build about 20 of the header's 122 structs: 4 of the
17 view-model types, 3 of the 15 forms, 3 payloads of actions and the payloads of 2 effects.

- **A `const void *` is cast by hand, by its id.** The view model of an event is read with a
  `switch` over the view (`Values.swift:227`), and the views that share `gd_ViewModel` are
  listed by name (`Values.swift:238`); the payload of an effect with a `switch` over the
  operation (`Values.swift:284`); the items of a window by the list that was asked for
  (`Bridge.swift:178`). The header says which struct belongs to which id in a comment, which
  no compiler reads: a wrong cast compiles and reads garbage.
- **Every struct is copied field by field** (`Values.swift:75` and each `init(_:)` after it). A
  `?T` is two fields, `has_x` and `x`, and each use repeats the test (`Values.swift:204`); a
  list is a pointer and a count that must not be read at 0, behind one helper
  (`Values.swift:63`).
- **Forms of one shape are three structs.** `gd_IdentityForm`, `gd_PathForm` and
  `gd_CommitMessageForm` differ in their fields type alone, so the same initializer is written
  three times (`Values.swift:104`) and a function per fields type turns the fields into text
  by name (`Values.swift:122`).
- **An edit of one field fills a struct of all of them.** `gd_edit` takes the fields struct of
  its form with one `has_x` set, so there is a case per form and field (`Bridge.swift:124`),
  and nothing ties the id of the form to the struct beside it.
- **A payload is a struct per action**, built by hand and passed as a pointer with the action's
  id (`Bridge.swift:101`, `:110`), also for a payload that says nothing (`Bridge.swift:116`).
  The wrong struct for an action compiles.
- **Ids are untyped numbers.** The constants are anonymous C enums, which Swift reads as `Int`,
  while the fields and the functions take `uint32_t`: every constant is converted where it is
  used (`Values.swift:14`), and a view id passes for an action id.
- **The name tables are tuples in Swift.** `gd_view_names` and the others are C arrays without
  a length Swift could index, so a name is read through raw memory (`Values.swift:45`).
- **An event doesn't say which edits it includes.** Each keystroke is an edit and comes back
  as a `shown` with the value, after the user has typed on. The field keeps what it sent to
  tell such an echo from a value the core set (`shells/macos/Sources/GitDesk/Controls.swift:24`).
- **The context of the callbacks is needed before the object that owns the core exists**, so
  it is a box that is filled afterwards (`Bridge.swift:48`).
