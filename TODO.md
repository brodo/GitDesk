# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core

- [ ] **Model what the views still show nothing of.** The About dialog has a view model
  with a `notice` only, and `Op.CheckForUpdates` returns nothing.
- [ ] **No clock.** A commit's time is a date in the author's zone, not how long ago, and the
  remote's button has no "Last fetched".
- [ ] **Words without a model.** The branch foldout doesn't word "Choose a branch to merge
  into {current}" ([ADR 0098](docs/adr/0098-the-app-names-its-own-menus.md)).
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
  - the saved state names a worktree whose folder is gone until another is opened in that
    repository, and each start tries it again
  - the subject of `Op.SwitchRepository` is the repository's path, also when it opens a
    worktree
  - through a symlink, the main worktree's path as git names it can differ from the path of
    the list, so picking it from a linked worktree opens it as another worktree
  - `Selection.worktree`, set when the worktree's menu opens, is never cleared, as
    `Selection.commit` is not
- [ ] **A comparison goes stale**
  ([ADR 0116](docs/adr/0116-a-comparison-lists-its-commits-as-the-history-does.md)): it is
  read again only after a merge from it, and ends when the branch changes; a commit, a pull
  or a reset leaves its lists as they were. The branches to compare with carry no counts of
  commits ahead and behind.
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
- [ ] **Points the exploration's budget leaves out.** The seed of the test, 2, reaches every
  point but the two no round can reach (1446 of 1448) in 4000 rounds of 80 messages. The
  test accepts three more it reached or missed by turns (`unreached` in
  `test/simulation_test.zig`): viewing the conflicts and copying a tag from the menu of the
  diff's gutter, and `Form.Invalid` of a commit under its confirmation. Of the
  seeds 1 to 40, five miss one point: an amend that ends, a reset to a commit, or
  `Form.Invalid` of a commit under its confirmation.
  Which of them a round reaches changes with any change to the app core,
  the machine, the simulator or the fake git: the test lets a round reach one, and prints one that
  newly goes unreached, to add to the list.

### Open questions

- Whether leaving amend mode, the commit options and the message of the commit form belong to a
  repository. They survive a switch to another one now.

## GitDesk executors (`src/exec/`)

- [ ] **The fake git's worktrees**
  ([ADR 0118](docs/adr/0118-the-fake-gits-linked-worktree-is-a-repository-its-main-one-lists.md)):
  the commits, the branches and the stash of one worktree aren't seen in the others, and a
  switch to a branch checked out in another worktree is not refused.
- [ ] **A squash takes git's message**: that of the commit squashed into, then the others'.
  `SquashRequest` has no message a dialog could edit.
- [ ] **A commit can't be moved below the oldest one**: `CommitsOnto.onto` is the commit that
  becomes the parent of the moved ones.
- [ ] **Reordering, squashing and a cancelled clone are not run on Windows.** The steps of the
  rebase reach git through a shell function as its sequence editor
  ([ADR 0090](docs/adr/0090-reordering-and-squashing-is-a-rebase-whose-steps-gitdesk-writes.md)).
- [ ] **The fake git and real git differ** (`test/gitdesk_world.zig`): giving up what waits
  clears every change in the fake, where git keeps the ones that have nothing to do with it;
  the fake never refuses a merge over local changes, a commit with nothing staged or a commit
  without an identity; a pull adds no commit to the history; a repository has one remote; and
  every branch shares one history
  ([ADR 0106](docs/adr/0106-the-fake-git-keeps-one-history-and-other-branches-leave-it-by-the-seed.md)).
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
- [ ] **A branch with a remote and no branch to merge.** The status names `origin` for it
  (`%(upstream:remotename)` needs both), while fetch, pull and push use the remote it has.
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
- [ ] **Changes from outside.** There is no file watcher. A change made in a terminal shows
  when the shell sends `app.activated`, which a dialog doesn't offer, or after the next
  operation.
- [ ] **The diff of a file of a merge commit** has no lines for a file the merge brings: it is
  read against no parent a line differs from; against the first parent it would show them.
- [ ] **Without a remote, every commit of the history is marked as not pushed.**
- [ ] **Picked lines**
  ([ADR 0113](docs/adr/0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md)):
  - a line that isn't UTF-8 has its bytes replaced in the diff, so a patch of it doesn't apply
  - a commit takes the lines as their diff was last read: the patch fails if the last commit
    or the file's lines changed since
  - while white space is hidden, no line can be picked: hidden white space is in no request
  - a discard confirmed in its dialog names rows of the diff shown when it is confirmed
  - a new file whose patch fails keeps its intent-to-add entry until the commit's
    `Git.ResetIndex`
  - the fake git can't tell two patches of the same lines apart; git refuses the second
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
  Any other view is a sheet that can only be closed. It lists the views of each kind of view
  model ("Library friction"). It draws neither `ChangesModel.branchLabel` nor
  `RemoteButton.subtitle`: the toolbar names the branch, and a toolbar button has one line.
  The core lacks what the rest needs: the menu bar has no Window or Help menu and no item that makes a
  repository, for which the core has no words; Show Stashed Changes has no shortcut; the
  sections of `AppSettingsDialog` have no titles; and nothing says whether the name and the
  email of `RepositorySettingsDialog` apply while the global config is picked, so they stay
  editable.
- [ ] **The layout.** Panes are split views the user resizes, which start at fixed widths and
  don't remember them. The core lacks a relative date of a commit, which needs a clock. Menu items have no
  symbols: none drew on the system they were tried on.
- [ ] **Worktrees and comparing branches.** The list of worktrees is a menu, whose item has
  one mark: a worktree that is locked and whose folder is missing shows the missing folder
  only. The core lacks words for the button that ends a comparison and a description of each
  merge strategy; `commitsLabel` counts the history while a comparison shows, and after a
  merge from a comparison the details still show the commit selected before it.
- [ ] **The history.** Commits are reordered by a drop between rows and squashed by a drop on a row, from and onto
  `rewritable` rows only. `ReorderMode` is a sheet that can only be closed; nothing drops on
  a branch to cherry-pick, since the list of branches is a menu; a drop below the last loaded
  row has no target (`DropTarget.commitList` names the commit that becomes the parent); and
  the mark of a merge has no help, for which the core has no words.
- [ ] **The changes view.** No filter. The menu of the diff's gutter has one item, with the
  words of discarding changes, and none for a hunk: `DiffGutterContextMenu` has no model with
  words. The marks of the gutter have no help.
  - the filter is the shell's (`docs/architecture.md`, section 4), and
    `ChangesFilterPopover` has no model. Moving it into the core needs a decision: whether
    the filter text moves with the checkboxes, how the options combine, whether
    `CommitSubmit.hasChangesHiddenByFilter` goes, and whether "include all" and a commit act
    on the filtered files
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
- [ ] **The app.** `GitDesk.app` has no icon, is not signed, and is built for the system it is
  built on, which is macOS 26 at least. The UI script is part of the app in every build.
  The core, `uim` and the shell have no third-party code. An app that ships git ships
  GPL-2.0 code: it needs git's license text and an offer of its source, and the About
  dialog a place for them.
- [ ] **The smoke test** is a script beside the package, not a step of `zig build test`. It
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

- [ ] **An event doesn't name the type of its view model** (open). The header ties a view to
  its view model only by a comment of `gd_view_id`, and reads a call's progress by its type
  (`gd_progress_as_<Type>`) but no view model so: a shell that draws every view with a
  `ConfirmModel`, a `FormDialogModel` or a `BranchPickModel` with one piece of code lists the
  views of each. A `gd_shown_as_<Type>(event)`, NULL for a view whose view model is of another
  type, would let it name none.
- [ ] **A field can't be invalid without an error to show** (open). A form is valid when no
  field has an error, and a field has no state of being touched or shown: the app core keeps
  which fields were edited, and gives a field that is empty and untouched an empty error
  ([ADR 0101](docs/adr/0101-a-field-shows-its-error-once-it-is-touched-or-holds-something.md)).
- [ ] **The app core is not told of a submit that was refused** (open). Neither the
  runtime's refusal of a form that isn't valid nor a `Form.Invalid` of `prepare` reaches the
  app core, so it can't show every error after one.
- [ ] **A case of a route can't set a param** (open). The constant `publishBranch` sits on
  the actions `remote.primary` and `remote.push`, so every call they lead to carries it,
  though only the repository settings read it.
- [ ] **The layers check refuses `std.time` whole** (open), the calendar of `std.time.epoch`
  too, which does no IO: the app core words a commit's date with a `civil` of its own
  (`src/app/texts.zig`).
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
