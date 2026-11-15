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
- [ ] **The steps of an operation in the app core**
  ([ADR 0060](docs/adr/0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
  An operation makes one request and its executor does every step, so no journey and no seed
  runs the order of a commit: the fake git of `test/gitdesk_world.zig` does it a second time.
  The library has no effects, no `step` hook and no order of calls by subject. Spike the types
  of `step` on a small machine in `uim/test/` first. The older ADRs say it already; the docs
  follow when it is built.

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
  operation. A refresh made while an expansion is in flight asks for the diff as it was shown
  before, so its diff is dropped and the expansion's result is what shows.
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
- [ ] **Windows.** The executors are written for it (the variables of `gitEnvironment`,
  `git.exe`) but have only run on macOS, and the test through the C functions is skipped there.
- [ ] **The system config of git in tests.** No field of `gd_settings` turns it off, so the
  tests and `shells/macos/smoke.sh` read the system config of the git they find, such as
  `credential.helper=osxkeychain` of Apple's git (`test/sandbox.zig:97`).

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
- [ ] **The shell's layer is not checked.** `test/layers_test.zig` checks the Zig files; nothing
  checks that the Swift shell only draws views and reports what the user does.

## UI machine library (`uim/`)

- [ ] **Record and replay a message log.** The runtime plus an app core is deterministic, which
  the simulator relies on, but nothing records the messages of a session or replays them, as a
  bug report would need.
- [ ] **Tagged unions across the C ABI**
  ([ADR 0061](docs/adr/0061-a-tagged-union-crosses-the-c-abi-as-a-tag-and-a-pointer-per-case.md)).
  A `union(enum)` has no C layout yet, so a value that is one of several things is an enum
  beside optional fields, as GitDesk's `DiffArea` beside its `diff`.
- [ ] **Reading hooks on a const app core**
  ([ADR 0062](docs/adr/0062-a-hook-that-only-reads-gets-a-const-app-core.md)). `App.of` calls
  `state`, `viewModel`, `validate`, `doing`, `slice` and `subject` on a `*T`, and GitDesk's
  take `*App`: that they change nothing is only said.
- [ ] **Layers by name, not by type.** `uim.layers` reads the names a file uses. A value of
  `std.Io` that reaches a pure layer under another name, or IO behind a function pointer, is
  not seen ([ADR 0059](docs/adr/0059-a-test-checks-the-layers-from-the-source.md)).

### The machine in Zig ([ADR 0036](docs/adr/0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md))

- [ ] **Doc comments in the header.** The header is written from the Zig types, and Zig can't
  read a doc comment at compile time, so a struct and a field of the header have none.
- [ ] **Tests of what doesn't compile.** `test/check_test.zig` reads the problem of a machine
  that the library's checks refuse. Nothing tests what Zig's compiler, the C ABI or the header
  refuse: an unknown target, a type without a C layout, two things that need one C name, an
  executor whose `run` has the wrong form for `Executor.typed` or `Host.routesOf`
  (`uim/src/host.zig`, `requireRun`).

### Open questions

- None.

## Library friction

Where the library's API got in the way of GitDesk's app core, its executors, its simulation and
the macOS shell. Each case is open: no ADR decides it yet.

- [ ] **Progress that only a view model carries** (open). An entry of the event's `running`
  crosses the C ABI without the data of its latest progress report (`uim/src/abi.zig:169`),
  whose type differs by operation, so every view model of GitDesk still lists the requests
  in flight as `activity` (`src/types.zig:163`, `src/app/view_models.zig:118`) for the phase
  and the percent alone, and repeats the id, operation and task of `running`.
- [ ] **`doing` is asked for the live state too** (open). The runtime builds `running` for the
  `state` hook and again for the event (`uim/src/runtime.zig:1513`, `:1580`), and asks the
  `doing` hook each time, though `state` reads no words.
- [ ] **The causes of a shell effect** (open). The macOS shell words the cause of an effect
  of the platform that failed around its path (`shells/macos/Sources/GitDesk/Effects.swift:32`,
  `:36`, `:41`): the error dialog shows it as it shows what git said, and no text of the core
  covers a cause a shell finds.
- [ ] **A form preset from its view's params** (open). `onOpen` copies each param of the view
  into the field of the same name and type by hand (`src/app.zig:340`), a loop any app core
  whose dialogs open with what they are about would write again.
- [ ] **The environment on Windows** (open). The Windows fields of `gitEnvironment` and the
  names `USERNAME`, `TEMP` and `TMP` (`src/exec/git.zig:42`) are cross-compiled and not run
  ([ADR 0056](docs/adr/0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)).
- [ ] **Optional text from Swift** (open). Each optional field of `gd_settings` is a `has_` flag
  and a pointer that must outlive `gd_create`, so the bridge copies every string with `strdup`
  and frees it after the call (`shells/macos/Sources/GitDesk/Bridge.swift:56`).
