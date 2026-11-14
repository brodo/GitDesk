# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core

- [ ] **Export the C ABI.** The app core is there (`src/app.zig`), but nothing exports `gd_*` yet:
  there is no executor and no `Project` for `uim.abi` (architecture.md, section 6).
- [ ] **Give every operation the request its executor needs.** An executor gets the request and
  the subject of an operation, not the params of its call. These operations have no `request`
  type in `src/machine.zig`, so `prepare` sends nothing and their executor can't know what to do:
  - what a form holds: `Op.CompleteWelcome`, `Op.SignIn`, `Op.SaveAppSettings`,
    `Op.CreateRepository`, `Op.AddLocalRepository`, `Op.CloneRepository`, `Op.PublishRepository`,
    `Op.SaveRepositorySettings`, `Op.AddWorktree`, `Op.RenameBranch`, `Op.Rebase`,
    `Op.CherryPick`, `Op.CreateTag`, `Op.AmendCommit`
  - what the call's params or payload hold: `Op.OpenExternal`, `Op.OpenConflictExternally`,
    `Op.RemoveRepository`, `Op.SwitchRepository`, `Op.SwitchWorktree`, `Op.RemoveWorktree`,
    `Op.CheckoutPullRequest`, `Op.DeleteBranch`, `Op.LoadCompare`, `Op.LoadPullRequestPreview`,
    `Op.SaveDiffSettings`, `Op.DiscardChanges`, `Op.IgnorePath`, `Op.GenerateCommitMessage`,
    `Op.ResetToCommit`, `Op.CheckoutCommit`, `Op.RevertCommit`, `Op.ReorderCommits`,
    `Op.SquashCommits`, `Op.DeleteTag`

  The fake git of the simulation makes up what it can't read (`test/gitdesk_world.zig`).
- [ ] **Give these operations a result.** `Op.SignIn` returns no account, so the model's account
  is the one loaded at start. `Op.GenerateCommitMessage` returns no message. `Op.RemoveRepository`
  returns no status, so the repository that becomes current is shown without one until the file
  watcher reports.
- [ ] **Model what the views still show nothing of.** These views have a view model with
  `activity` and `notice` only: the worktree list, the pull requests of the branch list, the
  pull request preview, the files of a commit and of the stash, the lines of a diff, the remote
  repositories of the clone dialog, and the About dialog. Including single lines and hunks in a
  commit changes nothing in the model.
- [ ] **Worktrees.** `Op.SwitchWorktree` returns the status of the worktree, whose path is not
  the current repository's, so it is ignored.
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

- **Which action led to an operation.** `Op.LoadDiff`, `Op.CopyToClipboard`, `Op.Merge` and
  `Op.LoadCompare` do something else for each action that reaches them, so the app core
  compares `call.action` (`src/app/requests.zig:57`, `src/app/requests.zig:116`,
  `src/app/reducers.zig:104`). The machine knows which actions reach an operation; the app core
  gets the enum of every action of the machine, and an action it forgets falls into `else`.
- **The payload of an action.** `send` takes any case of `M.Payload`, and the case is named by
  its type, not by the action (`test/journey_changes.zig`: `.{ .Path = .{ .path = … } }`). A
  payload of another type is `rejected` at run time.
- **A result can't be refused.** `apply` returns nothing (`uim/src/runtime.zig:940`), so a
  result that breaks ADR 0038 is dropped with a notice (`src/app.zig:427`) and the machine
  follows the operation's `then` as if it had worked.
- **A request made and then refused.** `prepare` is where the app core learns that a request is
  made, and it changes the model there: the file whose diff is loaded is selected
  (`src/app/requests.zig:129`). The runtime may still refuse a blocking or detached request as
  `Busy` (`uim/src/runtime.zig:1103`); the app core hears of that in `applyError`, for a call
  without a subject. It works because GitDesk's builders that change the model are those of
  concurrent operations, which are never refused.

### The simulator

- **Candidates go by the name of a field alone** (`uim/src/sim.zig:905`): `path` is a changed
  file for a payload and a folder for the form of `CreateRepositoryDialog`, and the world can't
  tell which is asked for (`test/gitdesk_world.zig:515`).
- **The default executor and the default failure** answer with `typed.blank` values
  (`uim/src/sim.zig:206`, `:231`), which a core that checks its results refuses, so a world has
  to implement both for every operation.
- **A journey has no way to read a request by its id.** The harness keeps the pointers
  `takeStarted` returns, which are valid while the request is in flight
  (`test/journey.zig:157`).
