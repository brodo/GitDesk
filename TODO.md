# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core

- [ ] **Model what the views still show nothing of.** The About dialog has a view model
  with a `notice` only, and `Op.CheckForUpdates` returns nothing.
- [ ] **What the worded times leave out**
  ([ADR 0152](docs/adr/0152-a-time-is-worded-by-how-long-ago-it-was.md)):
  - the date of a fetch seven days old or more is in UTC, the only zone a file's time has
  - `FETCH_HEAD` is a linked worktree's own, as git keeps it: a fetch in one worktree leaves
    the others "Never fetched" or older, and a clone is "Never fetched" until its first fetch
  - a fetch outside GitDesk that changes no ref shows at the next status read: the watcher
    takes a write of `FETCH_HEAD` alone for noise (`src/exec/watcher.zig`)
  - the macOS shell shows "Last fetched …" as a small label beside the button's title, which
    no one has looked at in the app, and `shells/macos/smoke.sh` reads nothing of it
- [ ] **A `Form.Invalid` of `prepare` shows every error of the form**
  ([ADR 0126](docs/adr/0126-every-error-of-a-form-shows-after-a-submit-it-refused.md)), which
  no journey reaches: no form under a confirmation is invalid through quiet fields alone.
- [ ] **What the dialogs' models leave out**
  ([ADR 0075](docs/adr/0075-a-dialog-carries-its-words-in-a-model-of-its-kind.md)):
  - the setting `discardingChangesPermanently` has no confirmation it turns off, and
    `AmendRequiresForcePushDialog` has no setting, so no box
    ([ADR 0119](docs/adr/0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md)).
    The box of a confirmation is read when its call starts, which is not tested for a call
    that waits for its subject
  - `CreateRepositoryDialog` offers three licenses (MIT, ISC, BSD 2-Clause) and five
    `.gitignore` templates, compiled into the core
    ([ADR 0120](docs/adr/0120-a-new-repositorys-gitignore-and-license-are-templates-of-the-core.md)):
    Apache-2.0, GPL-3.0 and MPL-2.0 are to be added, about 60 KB of text
  - the local git config that `RepositorySettingsDialog` writes is shared by the linked
    worktrees of the repository
  - `ConflictsDialog` has no count of conflicts per file, and the side of a merge that isn't
    ours doesn't name the branch merged: the status carries neither
  - the status line of `MergeDialog`, `RebaseDialog` and `CherryPickDialog` says what will
    happen and counts no commits: no request counts them for a branch not compared
  - `AboutDialog` has no release notes, and its version is a constant of the core (0.1, as
    the shell's `Info.plist`), while `build.zig.zon` says 0.0.0
- [ ] **A merge in a page of the history that isn't loaded.** The core refuses a reorder or a
  squash that would write a loaded merge again
  ([ADR 0108](docs/adr/0108-the-core-sends-no-reorder-or-squash-git-refuses.md)); one beyond
  the loaded commits is the executor's to refuse, with git's words.
- [ ] **After a rejected publish and its fetch,** nothing brings the remote's branch of that
  name into the branch or makes it the upstream: renaming the branch is the only way to
  publish it
  ([ADR 0109](docs/adr/0109-a-rejected-publish-asks-to-fetch-as-a-rejected-push-does.md)).
- [ ] **Worktrees**
  ([ADR 0115](docs/adr/0115-a-worktree-is-the-working-tree-a-repository-has-open.md)):
  - the subject of `Op.SwitchRepository` is the repository's path, also when it opens a
    worktree
  - through a symlink, the main worktree's path as git names it can differ from the path of
    the list, so picking it from a linked worktree opens it as another worktree
  - `Selection.worktree`, set when the worktree's menu opens, is never cleared, as
    `Selection.commit` is not
- [ ] **The branches to compare with carry no counts** of commits ahead and behind
  ([ADR 0116](docs/adr/0116-a-comparison-lists-its-commits-as-the-history-does.md)).
- [ ] **Simulate through the host.** The simulation drives the runtime. The host runs GitDesk's
  app core with the real executors (`test/host_git_test.zig`), but nothing runs random sessions
  through `uim.Host` with the fake git on threads yet.
- [ ] **The rules of `src/app/check.zig` in a union.** A case is checked by the name of the
  field that holds the union, not by the name of the case, so a string case called `path`
  isn't held to the rule of `path`. The cases of `OpenRequest` hold a string; those of
  `DropTarget` hold a struct, whose fields are checked under their own names.
- [ ] **The empty tree is not tested on Windows.** The diff of a file on a branch without a
  commit is against the tree `git hash-object -t tree /dev/null` names
  (`src/exec/changes.zig`).
- [ ] **Points the exploration's budget leaves out.** The seed of the test, 2, runs 4000 rounds of 80
  messages. Beside the points no round can reach, the test accepts seven it reached or missed
  by turns (`unreached` in `test/simulation_test.zig`): viewing the conflicts and copying a tag
  from the menu of the diff's gutter, `Form.Invalid` of a commit under its confirmation, the
  three points of `Git.Apply`, and removing a worktree without its confirmation. The rounds of
  seed 2 reach all of them but the two of the gutter's menu.
  Which of them a round reaches changes with any change to the app core,
  the machine, the simulator or the fake git: the test lets a round reach one, and prints one that
  newly goes unreached, to add to the list.

### Open questions

- Whether leaving amend mode, the commit options and the message of the commit form belong to a
  repository. They survive a switch to another one now.

## GitDesk executors (`src/exec/`)

- [ ] **The fake git's worktrees**
  ([ADR 0118](docs/adr/0118-the-fake-gits-linked-worktree-is-a-repository-its-main-one-lists.md)):
  the commits, the branches and the stash of one worktree aren't seen in the others.
- [ ] **A squash takes git's message**: that of the commit squashed into, then the others'.
  `SquashRequest` has no message a dialog could edit.
- [ ] **A commit can't be moved below the oldest one**: `CommitsOnto.onto` is the commit that
  becomes the parent of the moved ones.
- [ ] **Reordering, squashing and a cancelled clone are not run on Windows.** The steps of the
  rebase reach git through a shell function as its sequence editor
  ([ADR 0090](docs/adr/0090-reordering-and-squashing-is-a-rebase-whose-steps-gitdesk-writes.md)).
- [ ] **A failure of a cause that lasts is worded as git's** (open). Git that is not there, a
  remote that can't be reached or refuses, a lock of the index, a folder that is gone and a full
  disk each end an effect with `Git.Failed` and git's words, as any git that failed: nothing
  tells the user what to do about one, or that trying again won't help until it ends. A case
  needs an error of the machine and its wording
  ([ADR 0159](docs/adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)).
- [ ] **The fake git keeps one history** (decided, built in part). It is held
  against git by random sequences (`test/fake_git_random_test.zig`), refuses what git refuses,
  leaves what a failure did, and fails for causes that last; it is still to keep its history as
  a graph, be in more states and be a folder: steps 5 to 8 of
  [ADR 0159](docs/adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md). A switch
  over changes it would overwrite is not refused: in one history, no switch changes a file.
- [ ] **The fake git and real git differ** (`test/gitdesk_world.zig`). The random test names
  what it finds: a command stops at a conflict by the seed, not by what the files hold; a
  checkout of a branch or a commit keeps the one history; a comparison draws what the other
  branch has; the diff of a change has lines of the fake's own. Beside them, a pull adds no
  commit to the history; a repository has one remote; and every branch shares one history
  ([ADR 0106](docs/adr/0106-the-fake-git-keeps-one-history-and-other-branches-leave-it-by-the-seed.md)).
- [ ] **A squash merge of a branch the current one has** commits what the index holds with no
  message, which git refuses (`Git.Merge`, `src/exec/integrate.zig`): `git merge --squash`
  writes no `SQUASH_MSG` when there is nothing to merge, and the executor commits whenever the
  index differs from the last commit.
- [ ] **The stash is the repository's.** The stash view speaks of the changes stashed on the
  current branch; `git stash` and the status count the stashes of the whole repository. A
  stash of a branch needs a decision, and a stash message that names the branch.
- [ ] **A squash merge waits as a merge.** The status names `merge` while git keeps
  `SQUASH_MSG`
  ([ADR 0100](docs/adr/0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)), so the
  words say merge; a case `Operation.squash` would need its wording, the machine's conditions
  and the shells.
- [ ] **The oldest git the executors run with is not known.** The files of a commit and of the
  stash are read with `--diff-merges`, which git has since 2.31, and the status lists the
  worktrees with `git worktree list --porcelain -z`, which git has since 2.36: an older git
  fails the whole status. The tests ran with 2.54.
- [ ] **What waits is not tested in every form**: an `edit` stop of a rebase, the
  `rebase-apply` of `git am`, a `SQUASH_MSG` left from outside with nothing to commit, and a
  hard reset during a pick of several commits, after which git keeps its sequencer.
- [ ] **A rebase over changes** of the working tree is refused; nothing offers to stash them
  first, as a switch of branches does.
- [ ] **A merge, rebase, cherry-pick or reset can't be cancelled**: killed halfway, git would
  leave the repository between two states.
- [ ] **Deleting a branch the remote already lost.** `Git.BranchDelete` deletes the branch of
  the remote unless the last fetch saw it gone. If the remote deleted it since, the push fails
  with git's words and the local branch stays.
- [ ] **Ours and theirs.** `Git.ResolveFile` takes git's sides as they are: in a rebase, ours is
  the branch rebased onto, not the one rebased. A file deleted on one side has no version on
  that side, and taking it fails.
- [ ] **Giving up the conflicts a stash pop left** is `git reset --merge`: a change that was in
  the index before the pop is lost, and a file the stash had untracked stays
  ([ADR 0071](docs/adr/0071-the-status-names-why-files-are-conflicted.md)). GitDesk leaves
  nothing in the index between its calls, so only a change added outside it is lost.
- [ ] **The watcher of the working tree**
  ([ADR 0136](docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)):
  - the patch of the copy of nightwatch
    ([ADR 0155](docs/adr/0155-nightwatch-is-a-copy-in-the-repository-with-a-patch.md)) is not
    in nightwatch itself
  - the license of hexops' `xcode-frameworks`, which nightwatch fetches to build on macOS, is
    not checked
  - an ignored file that changes costs a status read
- [ ] **Picked lines**
  ([ADR 0113](docs/adr/0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md)):
  - a commit takes the lines as their diff was last read: the patch fails if the last commit
    or the file's lines changed since
  - while white space is hidden, no line can be picked: hidden white space is in no request
  - a discard confirmed in its dialog names rows of the diff shown when it is confirmed
  - a new file whose patch fails keeps its intent-to-add entry until the commit's
    `Git.ResetIndex`
  - the path of the patch file and the quoting of paths are not run on Windows
  - `FileChange.included` says what `inclusion` says, for a shell that reads no `inclusion`
- [ ] **Discarding.** What is discarded is gone, not moved to the trash. A removed
  repository's folder goes there through the shell's `Folder.Trash`
  ([ADR 0122](docs/adr/0122-a-removed-repository-goes-to-the-trash-through-the-shell.md)),
  which no shell has run and the fake git doesn't model.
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
  `ChangesView`, `HistoryView`, `StashView`, every dialog with a `ConfirmModel`, a
  `FormDialogModel` or a `BranchPickModel`, `SwitchBranchDialog`, `DeleteBranchDialog`,
  `ConflictsDialog`, `ErrorDialog` and `AboutDialog`, the menus of a changed file, a commit
  and a branch, `RemoteActionMenu`, `BranchListFoldout` as a menu and `DiffSettingsPopover`.
  Any other view is a sheet that can only be closed. It draws neither
  `ChangesModel.branchLabel` nor `RemoteButton.subtitle`: the toolbar names the branch, and a
  toolbar button has one line. ⇧⌘N and ⌘N were not pressed on a real keyboard: the UI script's
  ⇧⌘N opens the dialog of ⌘N.
- [ ] **The layout.** Panes are split views the user resizes, and the dividers stay where a drag
  left them ([ADR 0154](docs/adr/0154-a-shell-remembers-where-the-user-left-its-dividers.md)):
  no drag with a real mouse was made, so that was never seen. Menu items have no
  symbols: none drew on the system they were tried on.
- [ ] **Worktrees and comparing branches.** The list of worktrees is a menu, whose item has
  one mark: a worktree that is locked and whose folder is missing shows the missing folder
  only.
- [ ] **The history.** Commits are reordered by a drop between rows and squashed by a drop on a row, from and onto
  `rewritable` rows only. `ReorderMode` is a sheet that can only be closed; nothing drops on
  a branch to cherry-pick, since the list of branches is a menu; and a drop below the last loaded
  row has no target (`DropTarget.commitList` names the commit that becomes the parent).
- [ ] **The changes view.** No filter.
  - the filter is the shell's (`docs/architecture.md`, section 4), and
    `ChangesFilterPopover` has no model. Decided, not built: the app core filters the files
    ([ADR 0153](docs/adr/0153-the-app-core-filters-the-changed-files.md))
  - the split layout shows the rows of the core one to one, a removed line left and an added
    one right, not paired
- [ ] **Not run by anyone.** The folder picker, the four items of a file's menu that open or
  copy something, and so the effects behind them, were never clicked: the UI script can't
  drive a panel another process draws, and the effects reach outside the app. Nor were a
  branch's menu opened with a real right click in the list of branches (the UI script asks
  for it as the click does), the items that copy a sha, a tag or a branch's name, the items
  of a committed file's menu, which the smoke test lists and never picks, a drag of commits
  in the history, which the UI script can't make, a drag and a right click in the diff's
  gutter with a real mouse, the combo boxes of a worktree's branch and of a comparison with a
  real mouse, showing a worktree in the Finder, the popups and radio buttons of the forms
  with a real mouse, *Update from {default}* and its shortcut, a `Folder.Trash` that fails,
  and the
  shortcut ⌘⌫ of Remove…, which takes the key from a text field. No tooltip was seen on
  hover.
- [ ] **Activity.** The overlay of a blocking call has a Cancel that nothing drives: the one
  blocking call that can be cancelled is a clone, which no view of the shell starts.
- [ ] **The look on screen is not checked.** The PNGs of the smoke test come from
  `cacheDisplay`, which draws no glass
  ([ADR 0087](docs/adr/0087-the-macos-shell-is-drawn-with-liquid-glass-and-needs-macos-26.md)):
  they show the shapes of the glass views, not their material, and a hidden one as a faint
  shape. Each view, dialog and menu was captured from the screen by hand once, in light and
  in dark mode (the UI script's `appearance` sets the app's); hover states, tooltips,
  dragging a divider and the popups of the forms were not looked at.
- [ ] **The app.** `GitDesk.app` has an icon drawn as one flat image
  (`shells/macos/Icon.svg`, made into `GitDesk.icns` by `shells/macos/icon.sh`), not in the
  layers macOS 26 draws as glass, and it was not looked at in the Dock. It is not signed, and is built for the system it is
  built on, which is macOS 26 at least. The UI script is part of the app in every build.
  The executors use nightwatch (MIT), which no notice of the app names. An app that ships git ships
  GPL-2.0 code: it needs git's license text and an offer of its source, and the About
  dialog a place for them.
- [ ] **The smoke test** is the step `zig build smoke`
  ([ADR 0140](docs/adr/0140-the-smoke-test-is-a-build-step-apart-from-the-tests.md)), not part of
  `zig build test`. It
  fails while the display is asleep or the screen is locked: a sheet that follows another
  never shows. A click the UI script posts on a sheet's button with a destructive action
  does nothing while the display is asleep and works while it is awake; the sessions that
  discard a line and remove a repository send the action or press the button instead, which
  they need no more once the test runs only with the display awake. Each run leaves a folder
  `gitdesk-smoke-trash-*` in the user's Trash: the session that removes a repository moves
  it there.
- [ ] **The shell's layer is not checked.** `test/layers_test.zig` checks the Zig files; nothing
  checks that the Swift shell only draws views and reports what the user does.

## UI machine library (`uim/`)

- [ ] **A condition runs at compile time.** One whose variables each have few values is tried
  over all of them when the machine is compiled
  ([ADR 0077](docs/adr/0077-a-condition-names-the-variables-it-reads.md)), so a condition
  that can't run then doesn't compile, with Zig's error and none of the library's.
- [ ] **A way of a route that no round can take keeps its action first.** An exploration
  sends an action again while a case of the route it leads to was never taken
  ([ADR 0095](docs/adr/0095-an-action-counts-as-never-sent-while-its-route-has-a-way-not-taken.md));
  nothing tells it that a case can't be taken.
- [ ] **A session that doesn't quit leaves no log.** The macOS shell writes the log of a
  recorded session when the app quits
  ([ADR 0080](docs/adr/0080-the-macos-shell-records-to-a-file-and-a-tool-replays-a-log-on-the-app-core.md)):
  a crash, or a UI script that fails, writes none, and a message still queued at the quit
  is not in it.
- [ ] **A replay that takes another course.** A log holds messages, not events, the settings or
  the app core's model before `start`: a replay on a core made otherwise, or of an app core
  that isn't deterministic, differs without a word. A float that is NaN or infinite has no
  JSON, and no test writes one. Decided for this entry and the one above, not built: a log is
  handed out line by line, names its machine and holds its settings, and a replay stops at
  the first message that led elsewhere
  ([ADR 0160](docs/adr/0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)).
- [ ] **The C ABI's `progress` and `resolve` don't name their `not_available` refusal.** The
  doc comments in `uim/src/abi.zig` list the other refusals of the two.
- [ ] **An executor's progress from an older job of a call** is not held against the call's
  current job; the runtime refuses only progress of another effect's case (`wrong_payload`).
  Decided, not built: an effect asked for has its number in its call, which a result and a
  progress report name
  ([ADR 0161](docs/adr/0161-an-effect-asked-for-has-its-number-in-its-call.md)).
- [ ] **Compile-time work that grows faster than the machine**
  ([ADR 0134](docs/adr/0134-the-library-checks-routes-in-one-pass-and-raises-the-branch-limit-its-own-work-needs.md)):
  the lookups by name, the lists of names built again and the checks in pairs of
  `uim/src/compile.zig` and `uim/src/check.zig`, and `reaching`, which walks the graph from
  each action. They cost compile time. `compile.actionConstants` and
  `compile.routeConstants` raise no limit of branches, which about a thousand actions pass.
- [ ] **Refusals without a test in `uim/test/refused/`**: a `shown_as_<Type>` whose name
  another name of the header has
  ([ADR 0130](docs/adr/0130-the-header-reads-a-view-model-by-its-type-too.md)), and a constant of
  a route's way that names a param no target declares
  ([ADR 0132](docs/adr/0132-a-way-of-a-route-sets-constant-params.md)).
- [ ] **No run of an exploration ends by itself**
  ([ADR 0156](docs/adr/0156-the-machine-names-its-sources-and-the-host-runs-them.md)). A
  world says what a run posts, the time an interval posts among it, and any other interval
  posts by itself, but the simulator sends no
  `end_run`, so `onSourceEnded` is reached by tests alone, and a log of a simulated session
  holds none.
- [ ] **A source on twice is a point of every source with a type of request.** An app core
  that gives one request, as one of an interval does, has a point no round can reach, which
  its simulation test accepts.
- [ ] **A shell's runs at `destroy`.** The C ABI tells the shell of no run turned off when the
  core is destroyed: the shell stops its own runs.
- [ ] **The entries of a `Shown` event carry no record of their call**
  ([ADR 0131](docs/adr/0131-a-reading-hook-reads-what-a-call-in-flight-was-made-with.md)):
  a driver that hands them to `state` or `viewModel` gets no `call(op)`.
- [ ] **What the layers check doesn't see**
  ([ADR 0073](docs/adr/0073-the-layers-check-follows-names-across-files-and-checks-types.md)):
  IO behind a function pointer or an `*anyopaque`; an `anytype` parameter, a generic function
  and a type made only inside a function, until a project checks an instance; an instance of
  a generic type of a module a project names, which is looked into and not known by the path
  of its function; a private declaration whose type no public declaration reaches
  ([ADR 0129](docs/adr/0129-the-check-by-type-knows-the-modules-a-project-names.md)); a
  constant that is an expression and not a chain of names, and `@field` with a computed name;
  a name a module re-exports whose root file is neither listed nor read from a folder, and a
  constant of a nested container.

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

- [ ] **The layers test compiles the app core a second time** (open). Zig reflects public
  declarations only, so the private files of the app core are checked by type through an
  import of their copy beside the test
  ([ADR 0129](docs/adr/0129-the-check-by-type-knows-the-modules-a-project-names.md)), whose
  tests run there again.
- [ ] **A run of a source hears nothing of the task it starts** (open). `Run.start` returns
  nothing, and the host drops the refusal of a task that can't start now, so the watcher of the
  working tree can't tell a start refused while `ReadChanges` runs from one taken: it starts the
  task again each second while no status read covers the change, by the reads it counts
  ([ADR 0157](docs/adr/0157-the-watcher-and-the-tick-are-sources.md)).
- [ ] **The runtime records a `post_task` that can't start** (open). A recorded session logs a
  `ReadChanges` of `Folder.Watch` per change from outside and one each second while the change
  stays uncovered, also those refused while `ReadChanges` runs, and a `minute` each minute.
- [ ] **A shell can't tell what led to a `shown` event** (open). The run of `Clock.Minute`
  posts as a working tree opens, so a test that drives the C functions an event at a time
  (`test/abi_test.zig`, `test/replay_test.zig`) records the session and waits until the log
  holds the minute, then for a query, before it reads on (`sandbox.awaitMinute`); a minute
  after it, in a session that lasts a minute, would come between two of its events again.
- [ ] **The environment on Windows** (open). The Windows fields of `gitEnvironment` and the
  names `USERNAME`, `TEMP` and `TMP` (`src/exec/git.zig:42`) are cross-compiled and not run
  ([ADR 0056](docs/adr/0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)).
