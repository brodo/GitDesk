# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core

- [ ] **Model what the views still show nothing of.** These views have a view model with a
  `notice` only: the worktree list, the files of a commit and of the stash, and
  the About dialog. `HistoryView` and `StashView` have no view model for the diff they load, so
  its lines reach only `ChangesView`. Including single lines and hunks in a commit changes
  nothing in the model. `Op.CheckForUpdates` returns nothing.
- [ ] **What the dialogs' models leave out**
  ([ADR 0075](docs/adr/0075-a-dialog-carries-its-words-in-a-model-of-its-kind.md)):
  - no confirmation carries "do not show this message again". The prompts come from a
    `notify` and no request saves them ("Settings are not kept"), so an action that turned
    one off would be undone by the next `notify`. Where they are kept is open: the core's
    saved state, or the shell, with a submit that carries the box
  - the box of `RemoveRepositoryDialog` that moves the folder to the trash has no text: the
    trash is the platform's word, which the core would need through its settings
  - `ConflictsDialog` has no count of conflicts per file, and the side of a merge that isn't
    ours doesn't name the branch merged: the status carries neither
  - the status line of `MergeDialog`, `RebaseDialog` and `CherryPickDialog` says what will
    happen and counts no commits: no request counts them for a branch not compared
  - `AboutDialog` has no release notes, and its version is a constant of the core (0.1, as
    the shell's `Info.plist`), while `build.zig.zon` says 0.0.0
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
  simulation's invariant skips a core whose status is older than the first read since the
  repository last changed (`test/gitdesk_world.zig`, `read_at`). Whether to read the status again, or to say that what
  is shown is old, is open.
- [ ] **The rules of `src/app/check.zig` in a union.** A case is checked by the name of the
  field that holds the union, not by the name of the case, so a string case called `path`
  isn't held to the rule of `path`. The cases of `OpenRequest` hold a string; those of
  `DropTarget` hold a struct, whose fields are checked under their own names.
- [ ] **The saved state after a removal that skipped a repository.** `State.Forget` saves the
  repository the request named as the current one. If its folder is gone and
  `Op.RemoveRepository` goes on to the next one that opens, the saved state still names the
  first, until a repository is opened; the next start skips it again.
- [ ] **The empty tree is not tested on Windows.** The diff of a file on a branch without a
  commit is against the tree `git hash-object -t tree /dev/null` names
  (`src/exec/changes.zig`).
- [ ] **A page of the history that is no longer wanted ends as any call.** The status it
  reads is taken, and a failure of it shows as a notice
  ([ADR 0083](docs/adr/0083-a-page-of-the-history-names-the-commit-it-continues.md)).
- [ ] **The warning about a rebase's force push names a base that is gone.** A rebase
  confirmed over a base that no longer exists fails with `Form.Invalid`, and the dialog
  stays with the error; its message still names the base, and the form shows its error only
  after Cancel.
- [ ] **`Op.Merge` and `Op.CherryPick` route no `Form.Invalid`,** which their request
  builders can return. Each is submitted with its valid form in one message, so none
  occurs; one that did would open the ErrorDialog.
- [ ] **Points the exploration's budget leaves out.** One point of `unreached` in
  `test/simulation_test.zig` is reachable: removing a worktree with its prompt turned off.
  The seed of the test, 2, reaches 1411 of the 1412 points in 4000 rounds of 80 messages,
  which take about 38 seconds. Other seeds miss up to six points at that budget, mostly this
  one, an amend that ends and the dialog that says an amend needs a force push. An action
  counts as sent once it was sent, so one that leads to a route whose case no round reached
  gets no more weight; weighing it is untested
  ([ADR 0078](docs/adr/0078-the-simulator-keeps-the-prefixes-that-ended-with-new-values.md)).
  Which of them a round reaches changes with any change to the app core,
  the machine, the simulator or the fake git: the test lets a round reach one, and prints one that
  newly goes unreached, to add to the list.

### Open questions

- Whether leaving amend mode, the commit options and the message of the commit form belong to a
  repository. They survive a switch to another one now.

## GitDesk executors (`src/exec/`)

- [ ] **Opening another worktree.** `Op.SwitchWorktree` asks for `Worktree.Open`, which has no
  executor and reaches the shell, which can only fail it with `Shell.Unsupported`. Then it
  reads the status of the repository that is open, not of the worktree. A core serves one
  window: the app core could make the worktree current, as `Op.SwitchRepository` does with
  `State.Open` and `Git.Status`, or a shell could open it in a window of its own.
- [ ] **A squash takes git's message**: that of the commit squashed into, then the others'.
  `SquashRequest` has no message a dialog could edit.
- [ ] **A commit can't be moved below the oldest one**: `CommitsOnto.onto` is the commit that
  becomes the parent of the moved ones.
- [ ] **Reordering, squashing and a cancelled clone are not run on Windows.** The steps of the
  rebase reach git through a shell function as its sequence editor
  ([ADR 0090](docs/adr/0090-reordering-and-squashing-is-a-rebase-whose-steps-gitdesk-writes.md)).
- [ ] **The fake git and real git differ** (`test/gitdesk_world.zig`):
  - the fake keeps one stash, which a second push joins and a drop or a pop empties; git
    stacks them, so `Status.stash` stays true while an older one is left. Dropping with no
    stash and deleting a tag that isn't there succeed in the fake and fail in git. A merge, a
    pull, a cherry-pick and a revert don't count as commits since the stash, so a pop after
    one never conflicts with it
  - publishing a branch the remote still has, after it was deleted here only, is never
    rejected in the fake
  - the fake picks onto the current branch whatever `CherryPickRequest.branch` says, and
    ignores the strategy of a merge; a squash that conflicts is a `merge` there and
    `conflictsLeft` in git
  - the fake rebases over changes of the working tree, which git refuses, and refuses a reset
    while an operation waits, which git does and so ends the operation
  - the fake compares a branch by its unpushed commits, with none behind; git lists the commits
    each branch has that the other hasn't
  - the fake reorders and squashes over changes of the working tree, which git refuses, and
    moves commits in the order of the request; the executor keeps their order in the history
  - the fake removes the worktree that is open and clones into a folder that holds files; git
    and the executors refuse both
- [ ] **The stash is the repository's.** The stash view speaks of the changes stashed on the
  current branch; `git stash` and the status count the stashes of the whole repository. A
  stash of a branch needs a decision, and a stash message that names the branch.
- [ ] **The diff of the stash shows no new file.** A stash holds its untracked files in a third
  parent, which the diff of the stash doesn't read (`src/exec/changes.zig`).
- [ ] **The order of cherry-picked commits.** They are picked in the order of
  `CherryPickRequest.shas`, which nothing says is oldest first; a selection sent newest first
  conflicts or fails.
- [ ] **A squash that conflicts** leaves the conflicts and no operation: once they are
  resolved the user commits the changes, and git's `SQUASH_MSG` stays behind.
- [ ] **A rebase over changes** of the working tree is refused; nothing offers to stash them
  first, as a switch of branches does.
- [ ] **A merge, rebase, cherry-pick or reset can't be cancelled**: killed halfway, git would
  leave the repository between two states.
- [ ] **Deleting a branch the remote already lost.** `Git.BranchDelete` deletes the branch of
  the remote unless the last fetch saw it gone. If the remote deleted it since, the push fails
  with git's words and the local branch stays.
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
  `ChangesView`, `HistoryView`, `AddLocalRepositoryDialog` and `ErrorDialog`. Every other view
  is a sheet with its name and a button that closes it, so branches, the remote, settings and
  every confirmation are out of reach. The core has the words of every dialog: a
  `ConfirmModel`, a `FormDialogModel` with a label per field of its form
  (`gd_<Form>_label`), a `BranchPickModel`, and the models of `DeleteBranchDialog`,
  `SwitchBranchDialog` and `ConflictsDialog`; the shell draws none of them. There are no menus beside Quit and Edit, no toolbar and no keyboard
  shortcuts.
- [ ] **The history.** It lists the commits by their summary and tags, page by page, and
  sends the selected ones; the pane beside the list is empty. The core lacks what the rest
  needs:
  - the two tabs are symbols: the shell doesn't draw the texts `changes` and `history`
  - a `CommitInfo` doesn't say whether it is selected, so the shell keeps the selection by
    row, which names another commit once the history changes under it; it has no author, time
    or description, and nothing words `total`
  - `HistoryModel` has no diff and no files of a commit ("Model what the views still show
    nothing of" above), so `commit.select` loads a diff that shows in the changes view
  - no item of the commit's context menu has a text, so the menu isn't opened; comparing
    branches has no texts and no branches to compare with
- [ ] **The changes view.** No filter, no undo of the last commit (its prompt is a dialog the
  shell doesn't draw), no discard or ignore in the menu of a file, no including of lines or
  hunks, no banner of a merge in progress, and no way to switch to the split layout, which
  shows only when the saved state names it.
  - the core has the words and the shell doesn't draw them: the items of a file's menu that
    discard and ignore (`ChangedFileMenuModel`), the banner's text, the layouts and "hide
    white space" of `DiffSettingsPopover`, and `ChangesModel.includeAll`, which the shell
    still counts from the rows
  - the filter is the shell's (`docs/architecture.md`, section 4), and
    `ChangesFilterPopover` has no model. Moving it into the core needs a decision: whether
    the filter text moves with the checkboxes, how the options combine, whether
    `CommitSubmit.hasChangesHiddenByFilter` goes, and whether "include all" and a commit act
    on the filtered files
  - the split layout shows the rows of the core one to one, a removed line left and an added
    one right, not paired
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

## UI machine library (`uim/`)

- [ ] **A condition runs at compile time.** One whose variables each have few values is tried
  over all of them when the machine is compiled
  ([ADR 0077](docs/adr/0077-a-condition-names-the-variables-it-reads.md)), so a condition
  that can't run then doesn't compile, with Zig's error and none of the library's.
- [ ] **A session that doesn't quit leaves no log.** The macOS shell writes the log of a
  recorded session when the app quits
  ([ADR 0080](docs/adr/0080-the-macos-shell-records-to-a-file-and-a-tool-replays-a-log-on-the-app-core.md)):
  a crash, or a UI script that fails, writes none, and a message still queued at the quit
  is not in it.
- [ ] **A replay that takes another course.** A log holds messages, not events, the settings or
  the app core's model before `start`: a replay on a core made otherwise, or of an app core
  that isn't deterministic, differs without a word. A float that is NaN or infinite has no
  JSON, and no test writes one.
- [ ] **The C ABI's `progress` and `resolve` don't name their `not_available` refusal.** The
  doc comments in `uim/src/abi.zig` list the other refusals of the two.
- [ ] **An executor's progress from an older job of a call** is not held against the call's
  current job; the runtime refuses only progress of another effect's case (`wrong_payload`).
- [ ] **What the layers check doesn't see**
  ([ADR 0073](docs/adr/0073-the-layers-check-follows-names-across-files-and-checks-types.md)):
  IO behind a function pointer or an `*anyopaque`; an `anytype` parameter, a generic function
  and a type made only inside a function, until a project checks an instance; a constant that
  is an expression and not a chain of names, and `@field` with a computed name; a name a
  module re-exports whose root file isn't listed, and a constant of a nested container.

### The machine in Zig ([ADR 0036](docs/adr/0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md))

- [ ] **Doc comments in the header.** The header is written from the Zig types, and Zig can't
  read a doc comment at compile time, so a struct and a field of the header have none.
- [ ] **The place of a type that crosses is in a list beside it.** `M.crossing_at` names the
  place of each type of `M.crossing` by index (`uim/src/compile.zig`); an entry that holds
  both would need `uim/test/steps_test.zig` to find a type another way.

### Open questions

- None.

## Library friction

Where the library's API got in the way of GitDesk's app core, its executors, its simulation and
the macOS shell. A case is open where no ADR decides it yet; where one does, it is not built.

- [ ] **Many routes pass the compiler's limit of branches** (open). `Host.routesOf` checks for
  an effect listed twice with a loop over all pairs at compile time, which passes the default
  limit at about 45 effects; `Executors.create` raises it with `@setEvalBranchQuota`.
- [ ] **A call that waits says nothing of what it is for** (open). `running` holds the
  operation and the progress of a call, not its request or its action, so a view model can't
  show what a waiting call is about to change, such as the file it will select.
- [ ] **A replay says how its last message ended, not each** (open). `MessageLog(M).replay`
  returns the event of the last message, so `tools/replay.zig` replays a log of one message
  at a time to find the first one refused, and copies each. The type of a failure has no
  name (`Rt.Failed`); the tool takes it from the event's field.
- [ ] **Listing a module's root file means listing all its files** (open). The layers check
  reports an import of a file that isn't listed, so `test/layers_test.zig` repeats the
  library's list of files and breaks when the library adds one. Nothing marks a module's
  files as followed and not checked, or lists a folder under one layer.
- [ ] **The type check of the layers sees public declarations only** (open). The app core's
  private namespaces (`requests`, `steps`, `view_models`, `texts`, `dialogs`) are checked
  only where a public declaration reaches their types. It knows the types of `std` alone, so
  a refused path of `uim` never matches by type.
- [ ] **The environment on Windows** (open). The Windows fields of `gitEnvironment` and the
  names `USERNAME`, `TEMP` and `TMP` (`src/exec/git.zig:42`) are cross-compiled and not run
  ([ADR 0056](docs/adr/0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)).
