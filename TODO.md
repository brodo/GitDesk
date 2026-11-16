# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core

- [ ] **Model what the views still show nothing of.** These views have a view model with a
  `notice` only: the worktree list, the files of a commit and of the stash, and
  the About dialog. `HistoryView` and `StashView` have no view model for the diff they load, so
  its lines reach only `ChangesView`. Including single lines and hunks in a commit changes
  nothing in the model. `Op.CheckForUpdates` returns nothing.
- [ ] **Worktrees.** `Op.SwitchWorktree` asks the shell for `Worktree.Open`, then reads the
  status of the current repository: nothing makes the worktree current. Nothing says whether a
  `worktree` is named by its path; `Op.OpenExternal` ignores the one of its params and opens the
  repository.
- [ ] **Forms that hold less than their dialog.** A request carries what its form holds, so no
  step asks for the rest: the `.gitignore` and the license of `CreateRepositoryDialog`, the
  ignored files and the git config of `RepositorySettingsDialog`. That dialog doesn't start with
  the remote's URL, which no status carries, so a blank URL leaves the remote as it is.
- [ ] **A repository without a remote.** The remote button and Push open
  `RepositorySettingsDialog`, where the URL of the remote is entered. The dialog doesn't say
  why it opened, and the branch is published in a second step.
- [ ] **Tags of a commit.** `Op.DeleteTag` deletes every tag of its commit; the machine has no
  way to pick one of several.
- [ ] **The message of a commit.** `Op.UndoCommit` puts the summary of the commit it undoes
  back into the commit form, from the commits the model holds, and amend mode starts with the
  summary alone: a `CommitInfo` has no description.
- [ ] **Simulate through the host.** The simulation drives the runtime. The host runs GitDesk's
  app core with the real executors (`test/host_git_test.zig`), but nothing runs random sessions
  through `uim.Host` with the fake git on threads yet.
- [ ] **A status read that fails after a command.** The command happened, but the core keeps
  the status from before it until the next one, and the saved state may already name another
  current repository than the core shows (`State.Open` done, `Git.Status` failed). The
  simulation's invariant skips a repository changed since its last status was read
  (`test/gitdesk_world.zig`, `unread`). Whether to read the status again, or to say that what
  is shown is old, is open.
- [ ] **More values that are one of several things.** `DiffArea` and `OpenRequest` are tagged
  unions ([ADR 0061](docs/adr/0061-a-tagged-union-crosses-the-c-abi-as-a-tag-and-a-pointer-per-case.md)).
  These are still an enum beside optional fields: `DiffRequest` (`kind` with `of`, `path`,
  `shas`, `shown` and `wholeFile`, each for some kinds), `DiscardRequest` (`scope` with `path`,
  `from` and `to`) and the payload `CommitDrag` (`dropTarget` with `onto`, which the machine's
  route conditions read). `DiffRow` and `DiffLine` (`kind` with `oldLine` and `newLine`) are
  items of long lists, which ADR 0061 leaves as they are.
- [ ] **The rules of `src/app/check.zig` in a union.** A case is checked by the name of the
  field that holds the union, not by the name of the case, so a string case called `path`
  isn't held to the rule of `path`.
- [ ] **The saved state after a removal that skipped a repository.** `State.Forget` saves the
  repository the request named as the current one. If its folder is gone and
  `Op.RemoveRepository` goes on to the next one that opens, the saved state still names the
  first, until a repository is opened; the next start skips it again.
- [ ] **Points the exploration's budget leaves out.** 19 points of `unreached` in
  `test/simulation_test.zig` are reachable as far as anyone knows: actions of the worktree's
  context menu that need an unpublished, behind or diverged branch, amending a commit (a pushed
  one among them), a revert that succeeds, fails or stops at a conflict, continuing an
  operation into a conflict again, a form that turns invalid under the dialog that confirms a
  rebase or a commit, a write that fails while a repository is created, and two prompts turned
  off. The seed of the test reaches 1392 of the 1506 points; seeds 1 to 8 reach 1388 to 1401,
  1394 on average. Which of them a round reaches changes with any change to the app core, the
  machine, the simulator or the fake git: the test lets a round reach one, and prints one that
  newly goes unreached, to add to the list.
- [ ] **A status read the core drops clears `unread`.** The fake git marks a repository read
  whenever a `Git.Status` runs on it (`test/gitdesk_world.zig`, `status`), also when the core
  drops the result, as it does for a `Op.LoadCompare` that a newer one abandoned. After a pull
  whose status read failed, such a read makes the invariant compare the core's old status with
  the repository. The committed seed and budget don't reach it; the shortest session known has
  11 messages: `notify status`, `branch.compare`, `remote.primary`, finish `Git.Pull`, fail
  the status with `Git.Failed`, `dialog.submit`, `compare.branch.select main`,
  `compare.tab.ahead`, finish the first `Op.LoadCompare`'s status, and the core's `behind`
  differs from the repository's.
- [ ] **The fake git's stash pop.** It stops at a conflict in `app.js` by the seed alone, also
  when the stash doesn't touch that file, and pops over a changed file that real git would
  refuse to overwrite.

### Open questions

- Whether leaving amend mode, the commit options and the message of the commit form belong to a
  repository. They survive a switch to another one now.

## GitDesk executors (`src/exec/`)

- [ ] **Executors for the other git operations.** Their steps are ordered in the app core, but
  these effects have no executor, so they reach the shell, which can only fail them:
  `Git.Clone`, `Git.SetRemote`, `Worktree.Open`, `Git.WorktreeAdd`, `Git.WorktreeRemove`,
  `Git.Branch`, `Git.Switch`, `Git.BranchRename`, `Git.BranchDelete`, `Git.Merge`,
  `Git.Rebase`, `Git.CherryPick`, `Git.Compare`, `Git.StashPush`, `Git.StashDrop`,
  `Git.ResetMixed`, `Git.CheckoutDetached`, `Git.Reorder`, `Git.Squash`, `Git.Tag` and
  `Git.TagDelete`. Each is one effect for now: deleting a branch and its remote branch may
  want two steps. A shell fails each with `Shell.Unsupported`, which the core words as
  "Couldn't do this: GitDesk can't do this here.": the words name no command.
- [ ] **Continuing with nothing to commit.** A revert or a cherry-pick whose conflicts are all
  resolved to what the branch has leaves nothing to commit: `git revert --continue` fails, the
  operation still waits, and GitDesk offers no skip (`--skip`); only aborting ends it.
- [ ] **Ours and theirs.** `Git.ResolveFile` takes git's sides as they are: in a rebase, ours is
  the branch rebased onto, not the one rebased. A file deleted on one side has no version on
  that side, and taking it fails.
- [ ] **Several commits of a cherry-pick or a revert.** The status finds `CHERRY_PICK_HEAD` and
  `REVERT_HEAD`, not git's sequencer: once the commit that stopped is committed by hand, the
  commits left to pick wait, and the status names no operation.
- [ ] **Giving up the conflicts a stash pop left** is `git reset --merge`: a change that was in
  the index before the pop is lost, and a file the stash had untracked stays
  ([ADR 0071](docs/adr/0071-the-status-names-why-files-are-conflicted.md)). GitDesk leaves
  nothing in the index between its calls, so only a change added outside it is lost.
- [ ] **Changes from outside.** There is no file watcher. A change made in a terminal shows
  when the shell sends `app.activated`, which a dialog doesn't offer, or after the next
  operation. A refresh made while an expansion is in flight waits for it, and asks for the
  diff as it was shown before, so its diff is dropped and the expansion's result is what shows.
- [ ] **A diff waits behind a fetch.** A read waits for the call of its repository before it,
  so the diff of a file selected while a fetch or a push runs loads when that ends.
- [ ] **Discarding.** Single lines and hunks can't be discarded (`Git.Failed`). What is discarded
  is gone, not moved to the trash, and `Op.RemoveRepository` fails if it is asked to move the
  folder there: the trash is the platform's.
- [ ] **Settings are not kept.** The prompts and the branch-switch behavior come from a `notify`
  and are in no request, so `state.json` doesn't hold them. How a diff is shown is saved and
  loaded.
- [ ] **Diffs.** `canExpand` is of the whole diff: nothing says whether one hunk can still grow
  up or down, so an expansion at the first line of a file changes nothing. A diff of commits
  without a file has no lines. An expansion reads the patch of the whole file. Hidden white
  space is in no request. The diff of several commits
  takes them as the history lists them, newest first, and fails if the oldest is the first
  commit of the repository.
- [ ] **Unpushed tags.** `Status.unpushedTags` is always 0: finding them means asking the remote.
- [ ] **Very many files in one commit.** The paths of a commit are arguments of `git add`, so
  their total length is limited by the system.
- [ ] **Credentials.** git never asks on a terminal (`GIT_TERMINAL_PROMPT=0`), and GitDesk has no
  askpass helper: a remote that needs a password works only through a credential helper or an
  SSH agent.
- [ ] **The cost of a status.** A snapshot is up to seven git commands after every operation, run
  in three rounds that each wait for their slowest command.
- [ ] **Pushed commits and clock skew.** `git name-rev` marks the commits of a page that a branch
  of a remote holds, and walks only the commits less than a day older than the oldest of them:
  a commit whose date is more than a day after a commit made later shows as unpushed.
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
- [ ] **Activity.** A request beside the user (a diff that loads, a refresh, a fetch) shows
  nothing; only a blocking operation has an overlay, which shows the phase and the percent of
  its progress. The progress of a detached call, and cancelling, have no view.
- [ ] **The app.** `GitDesk.app` has no icon, is not signed, and is built for the system it is
  built on. The UI script is part of the app in every build.
- [ ] **The smoke test** is a script beside the package, not a step of `zig build test`.
- [ ] **The shell's layer is not checked.** `test/layers_test.zig` checks the Zig files; nothing
  checks that the Swift shell only draws views and reports what the user does.
- [ ] **Text passed to the core.** Swift lends a C pointer to a `String` only inside a closure,
  so the bridge copies every string of `gd_settings` with `strdup` and frees it after
  `gd_create` (`shells/macos/Sources/GitDesk/Bridge.swift:57`). A helper that owns the copies
  for the length of one call would serve every struct with text the shell passes.

## UI machine library (`uim/`)

- [ ] **Record and replay a message log.** The runtime plus an app core is deterministic, which
  the simulator relies on, but nothing records the messages of a session or replays them, as a
  bug report would need.
- [ ] **Progress of a shell effect.** Only an executor reports progress: the C ABI exports no
  function that reports it (`function_names`, `uim/src/abi.zig`), so the progress type of an
  effect a shell runs is never filled, though the event would carry it.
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
  (`uim/src/host.zig`, `requireRun`), a param of a view whose form has a field of its name and
  another type (`uim/src/form_store.zig`, `checkParams`).

### Open questions

- None.

## Library friction

Where the library's API got in the way of GitDesk's app core, its executors, its simulation and
the macOS shell. A case is open where no ADR decides it yet; where one does, it is not built.

- [ ] **The environment on Windows** (open). The Windows fields of `gitEnvironment` and the
  names `USERNAME`, `TEMP` and `TMP` (`src/exec/git.zig:42`) are cross-compiled and not run
  ([ADR 0056](docs/adr/0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)).
- [ ] **Points no session can reach** (open). `Simulation(M).points` has a point for every
  action a view accepts, also a global one whose condition can't hold in that view: one that
  reads a `path` or a `sha` the view's params don't have, or one that opens the view it is in.
  `test/simulation_test.zig` accepts 95 of them by hand. The conditions are code, so the tables
  can't tell. A point of an action that is available in another view still counts toward the
  weight of a prefix that ends there, though no round can send it in its own view.
