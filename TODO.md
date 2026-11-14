# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core

- [ ] **Export the C ABI.** The app core is there (`src/app.zig`), but nothing exports `gd_*` yet:
  there is no executor and no `Project` for `uim.abi` (architecture.md, section 6).
- [ ] **Model what the views still show nothing of.** These views have a view model with
  `activity` and `notice` only: the worktree list, the files of a commit and of the stash, the
  lines of a diff, and the About dialog. Including single lines and hunks in a commit changes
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
- [ ] **Simulate through the host.** The simulation drives the runtime; nothing runs GitDesk's
  app core through `uim.Host` with fake executors on threads yet.

### Open questions

- How the Zig executors queue git commands per repository, and whether a fetch started by a task
  should be skipped or wait while another git command runs.
- Whether leaving amend mode, the commit options and the message of the commit form belong to a
  repository. They survive a switch to another one now.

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
  (`src/app/requests.zig:216`, `src/app/requests.zig:250`, `src/app/requests.zig:315`,
  `src/app/reducers.zig:103`). The machine knows which actions reach an operation; the app core
  gets the enum of every action of the machine, and an action it forgets falls into `else`.
- **The payload of an action.** `send` takes any case of `M.Payload`, and the case is named by
  its type, not by the action (`test/journey_changes.zig`: `.{ .Path = .{ .path = … } }`). A
  payload of another type is `rejected` at run time.
- **A result can't be refused.** `apply` returns nothing (`uim/src/runtime.zig:940`), so a
  result that breaks ADR 0038 is dropped with a notice (`src/app.zig:441`) and the machine
  follows the operation's `then` as if it had worked.
- **A request made and then refused.** `prepare` is where the app core learns that a request is
  made, and it changes the model there: the file whose diff is loaded is selected
  (`src/app/requests.zig:336`). The runtime may still refuse a blocking or detached request as
  `Busy` (`uim/src/runtime.zig:1103`); the app core hears of that in `applyError`, for a call
  without a subject. It works because GitDesk's builders that change the model are those of
  concurrent operations, which are never refused.
- **A reducer can't read its request.** `apply` gets the call, not the request `prepare` made
  for it, so a reducer that needs what the request said works it out again from the model:
  which repository is current after a removal (`App.currentWithout`), how a diff is shown after
  its settings are saved (`App.diffSettingsAfter`), and the values of a form that is still open
  (`src/app/reducers.zig:21`). It agrees with the request only while the model stays as it was.

### The simulator

- **Candidates go by the name of a field alone** (`uim/src/sim.zig:905`): `path` is a changed
  file for a payload and a folder for the form of `CreateRepositoryDialog`, and the world can't
  tell which is asked for (`test/gitdesk_world.zig:551`).
- **The default executor and the default failure** answer with `typed.blank` values
  (`uim/src/sim.zig:206`, `:231`), which a core that checks its results refuses, so a world has
  to implement both for every operation.
- **A journey has no way to read a request by its id.** The harness keeps the pointers
  `takeStarted` returns, which are valid while the request is in flight
  (`test/journey.zig:158`).
