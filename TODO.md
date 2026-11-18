# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core

- [ ] **Model what the views still show nothing of.** The About dialog's model words its
  button that checks for updates and nothing else, and `Op.CheckForUpdates` returns nothing.
- [ ] **What the worded times leave out**
  ([ADR 0152](docs/adr/0152-a-time-is-worded-by-how-long-ago-it-was.md)):
  - the date of a fetch seven days old or more is in UTC, the only zone a file's time has
  - `FETCH_HEAD` is a linked worktree's own, as git keeps it: a fetch in one worktree leaves
    the others "Never fetched" or older, and a clone is "Never fetched" until its first fetch
- [ ] **What the filter of the changed files leaves out**
  ([ADR 0153](docs/adr/0153-the-app-core-filters-the-changed-files.md)):
  - the text matches whatever the case of letters of ASCII only: a letter beyond them matches in
    its own case alone
  - a renamed file is a deleted and a new one in the status, so `new` and `deleted` hold for its
    two halves, not `modified` as the ADR has it
- [ ] **A `Form.Invalid` of `prepare` shows every error of the form**
  ([ADR 0126](docs/adr/0126-every-error-of-a-form-shows-after-a-submit-it-refused.md)), which
  no journey reaches: no form under a confirmation is invalid through quiet fields alone.
- [ ] **What the dialogs' models leave out**
  ([ADR 0075](docs/adr/0075-a-dialog-carries-its-words-in-a-model-of-its-kind.md)):
  - the setting `discardingChangesPermanently` has no confirmation it turns off, and
    `AmendRequiresForcePushDialog` has no setting, so no box
    ([ADR 0119](docs/adr/0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md)).
    The box of a confirmation is one value of the core, read when its call starts: no path
    opens another confirmation while a confirmed call waits, since such a call blocks and a
    force push needs the remote idle
  - `CreateRepositoryDialog` offers six licenses (MIT, ISC, BSD 2-Clause, Apache-2.0, GPL-3.0,
    MPL-2.0) and five `.gitignore` templates, compiled into the core
    ([ADR 0120](docs/adr/0120-a-new-repositorys-gitignore-and-license-are-templates-of-the-core.md),
    [ADR 0163](docs/adr/0163-apache-gpl-and-mpl-are-offered-as-their-official-texts.md)): its
    model doesn't say whether the license picked names a year, so a shell shows the year's field
    for Apache-2.0, GPL-3.0 and MPL-2.0 too, where the form needs none
  - the local git config that `RepositorySettingsDialog` writes is shared by the linked
    worktrees of the repository
  - `ConflictsDialog` has no count of conflicts per file, and the side of a merge that isn't
    ours doesn't name the branch merged: the status carries neither
  - the status line of `MergeDialog`, `RebaseDialog` and `CherryPickDialog` says what will
    happen and counts no commits: no request counts them for a branch not compared
  - `AboutDialog` has no release notes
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
- [ ] **The branches to compare with carry no counts** of commits ahead and behind
  ([ADR 0116](docs/adr/0116-a-comparison-lists-its-commits-as-the-history-does.md)).
- [ ] **Simulate through the host.** The simulation drives the runtime. The host runs GitDesk's
  app core with the real executors (`test/host_git_test.zig`), but nothing runs random sessions
  through `uim.Host` with the fake git on threads yet. What such a session promises, how its
  failure is reproduced and what a world's `execute` may read are proposed in
  [docs/adr/proposed](docs/adr/proposed/a-random-session-runs-through-the-host-with-the-world-on-its-threads.md),
  which waits for the user. Under `-Dsanitize-thread` the thread sanitizer reports no data race
  in the library's tests of the host and its sources, nor in the core's tests of the host with
  the real executors, the C ABI, the watcher on nightwatch and the replay, each run several
  times; but those tests follow a few fixed courses, and the sanitizer sees only the
  interleavings a run takes. Random sessions through the host would show it more of them.
- [ ] **The empty tree is not tested on Windows.** The diff of a file on a branch without a
  commit is against the tree `git hash-object -t tree /dev/null` names
  (`src/exec/changes.zig`).
- [ ] **Points few seeds of the exploration reach.** The test's seeds, 2 to 5, each run 4000
  rounds of 80 messages, and together reach every point but those no round can reach:
  `unreached` in `test/simulation_test.zig` is empty. Some are reached by few of the four
  (`zig build test -Dthin=4` lists them): the stale step of `State.Forget` by one seed; the
  four points of `Git.Apply` and the end of `Op.AmendCommit` by two; and the result of
  `Git.Tag`, the end of `Op.CreateTag` and `repository.alias.remove` in `ReorderMode` by
  three. Which of them a seed reaches
  changes with any change to the app core, the machine, the simulator or the fake git; a point
  every seed misses fails the test, to be looked into and added to `unreached` with what a round
  needs to reach it.
- [ ] **A long list of changes, and a long comparison, cost each event what grows with them.**
  `zig build bench` (`-Doptimize=ReleaseFast` for a release build) times the view models; the
  runtime adds 0.1 to 2 µs around the hooks (`cd uim; zig build bench`). The changes view lists
  every changed file with no window: 1.8 ms in a release build and 31 ms in Debug for 100 000
  files, the C conversion not included. The history's model carries the sha of every commit of
  the comparison (`Compare.ahead`, `Compare.behind`): 0.09 ms in a release build and 0.6 ms in
  Debug with 50 000 behind; the history alone takes 4 µs and 0.1 ms however many commits are
  loaded. What is left of the history is the check of a tag's name against the tags of every
  commit loaded (`forms.hasTag`). The conditions
  of a commit's menu look its sha up in the live state's `KnownCommits` one commit at a time.

### Open questions

- Whether leaving amend mode, the commit options and the message of the commit form belong to a
  repository. They survive a switch to another one now.

## GitDesk executors (`src/exec/`)

- [ ] **A squash takes git's message**: that of the commit squashed into, then the others'.
  `SquashRequest` has no message a dialog could edit.
- [ ] **A commit can't be moved below the oldest one**: `CommitsOnto.onto` is the commit that
  becomes the parent of the moved ones.
- [ ] **Reordering, squashing and a cancelled clone are not run on Windows.** The steps of the
  rebase reach git through a shell function as its sequence editor
  ([ADR 0090](docs/adr/0090-reordering-and-squashing-is-a-rebase-whose-steps-gitdesk-writes.md)).
- [ ] **A full disk is worded as git's.** It ends an effect with `Git.Failed` and git's words,
  as any git that failed: nothing but those words tells it from another failure
  ([ADR 0165](docs/adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)).
- [ ] **Any command of git that fails while another git holds the lock is `Repository.Locked`**,
  as the executor finds the lock after the failure: a rebase onto a branch that is not there, or
  a squash of a commit that is not there, is worded as a lock while one is held. The fake git
  does the same (`World.lockedAfter`), and refuses with `Git.Failed` only what the executor
  refuses before git is asked (`World.refuse`)
  ([ADR 0165](docs/adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)).
- [ ] **`Remote.Failed` is known by the command, so a refusal that is no failure of the remote
  is worded as one.** A clone and a deletion on the remote fail as `Remote.Failed` whatever git
  said, such as a source that is no repository, or a remote that declines a deletion (a hook,
  `receive.denyDeletes`), which says "can't be reached, or it refuses access to you"; the
  executors refuse before git is asked only a branch without a commit to push and a folder to
  clone into that holds something. A deletion on the remote names "the remote", not the remote
  of the branch deleted, which the model doesn't hold
  ([ADR 0165](docs/adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)).
- [ ] **The fake git and real git differ** (`test/fake_git/`). The random test names
  what it finds: a command stops at a conflict by the seed, not by what the files hold; the
  diff of a change has lines of the fake's own; lines of `.gitignore` discarded leave the fake's
  `.gitignore` with the text it had, since it holds which lines changed and not what they say.
  Since the fake stops at a conflict by the seed, and in a file of its own, the two sides part
  at each conflict, and the random test takes no step while a file is conflicted: what is done
  to one, such as `Git.Add` and `Git.ResetIndex`, is held to git only by `fake_git_test.zig`.
- [ ] **The stash is the repository's.** The stash view speaks of the changes stashed on the
  current branch; `git stash` and the status count the stashes of the whole repository. A
  stash of a branch needs a decision, and a stash message that names the branch.
- [ ] **A squash merge waits as a merge.** The status names `merge` while git keeps
  `SQUASH_MSG`
  ([ADR 0100](docs/adr/0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)), so the
  words say merge; a case `Operation.squash` would need its wording, the machine's conditions
  and the shells.
- [ ] **What needs which git.** GitDesk runs with git 2.36, and the start ends on an older one
  ([ADR 0162](docs/adr/0162-gitdesk-names-the-oldest-git-it-runs-with-and-checks-it-at-start.md)):
  the status lists the worktrees with `git worktree list --porcelain -z` (2.36). The stash
  shows from 2.35 (`# stash` of `--porcelain=v2`); the files of a commit and of the stash
  (`--diff-merges`) and the watcher (`rev-parse --path-format`) need 2.31; the diff of several
  commits 2.30 (`rev-parse --end-of-options`), below which it is taken against the empty tree;
  the paths of `git add` 2.25 (`--pathspec-from-file`). The worktrees read without `-z` and the
  stash counted from `refs/stash` would bring the whole app to 2.31, for a shell on a system
  whose git is older than 2.36; Ubuntu 22.04 has 2.34. The tests ran with 2.54, and their
  sandbox needs 2.28 (`init.defaultBranch`).
- [ ] **A rebase stopped at an `edit` step, and a `git am` that stopped**
  ([ADR 0168](docs/adr/0168-patches-that-stop-are-named-as-such-and-a-rebase-stopped-to-edit-says-what-it-waits-for.md)):
  - continuing at an `edit` step waits for every change to be committed or discarded, an
    untracked file's too, though git goes on over one and keeps it untracked (`test/exec_test.zig`;
    [docs/adr/proposed](docs/adr/proposed/continuing-at-an-edit-stop-goes-on-over-an-untracked-file.md))
  - the conflicts dialog, which the banner's *View Conflicts* opens, says "All conflicted files
    have been resolved" at an `edit` step, where no file was conflicted
  - the status tells an `edit` step by `amend` in `rebase-merge` and an `edit` as the last step
    of `done`, as git 2.54 writes them; no older git was tried
- [ ] **A patch that is not applied**
  ([ADR 0177](docs/adr/0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md),
  [ADR 0181](docs/adr/0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md)):
  - the random test runs no rebase that applies patches, so nothing holds the fake's to git: the
    fake keeps the branch named while it waits, where git detaches HEAD, and the fake's own
    rebase, `Git.Rebase`, never runs the apply backend, as `rebase.backend = apply` makes git's
  - the conflicts dialog of a rebase's commit not applied names "the base", not the branch
    rebased onto: the status of a rebase names no branch, as HEAD is detached, and
    `rebase-apply` keeps the base by its commit only
  - the random test runs no `git am` with `--3way`, so only `test/fake_git_test.zig` holds the
    fake to git there: the files resolved kept past a continue where the next patch is not
    applied
  - the words of the reason `patchNotApplied` are shown nowhere in the macOS shell: the
    conflicts dialog draws no continue button while the patch is not applied, so nothing carries
    them as its help
  - the macOS shell's conflicts dialog says "Resolve the files with your tool of choice, or close
    this dialog to resolve them later" (`GD_TEXT_resolve_elsewhere`, drawn always) at a patch that
    is not applied and at an `edit` stop, where no file is to be resolved
  - `shells/macos/smoke.sh` skips patches of a `git am`, one whose next patch doesn't apply
    either, and a commit of a rebase that applies patches at the change of the mode of a file the
    base deleted; it clicks neither abort, and makes neither the whitespace stops nor the
    untracked file in the way
  - after a skip that stops at the next patch, the conflicts dialog shows the output of
    `git am --skip` as the failure's cause, git's hints with it, among them to run
    `git am --continue`, which GitDesk does not offer there
- [ ] **A rebase over changes** of the working tree is refused; nothing offers to stash them
  first, as a switch of branches does.
- [ ] **A merge, rebase, cherry-pick or reset can't be cancelled**: killed halfway, git would
  leave the repository between two states.
- [ ] **Ours and theirs.** `Git.ResolveFile` takes git's sides as they are, and the conflicts
  dialog words whichever side git names
  ([ADR 0167](docs/adr/0167-the-status-says-what-each-side-did-to-a-conflicted-file.md)): in a
  rebase, ours is the branch rebased onto, not the one rebased; whether GitDesk turns the words
  round is not decided.
- [ ] **The files resolved**
  ([ADR 0173](docs/adr/0173-the-conflicts-dialog-lists-the-files-resolved-and-undoing-is-theirs.md)):
  - git keeps the conflict of a file resolved past a commit and past the end of the operation,
    until the index is set back or a command stops at a conflict again; the status reads it only
    while something waits, so a resolution is not undone once the operation is continued to its
    end, though git could
  - a stop that writes no index, such as a `git am` at a patch it doesn't apply, lists a file
    resolved at a patch before it, whose undo would make that older conflict again; the dialog
    of a patch that is not applied has no rows (ADR 0177), so nothing offers it there, nor the
    undo of a conflict of that patch resolved to the branch's side by mistake
  - undoing a file git holds no conflict of fails with the executor's words, not git's
  - the simulation's changes from outside resolve no file: a file resolved outside GitDesk is
    held only against git
- [ ] **Giving up the conflicts a stash pop left** is `git reset --merge`: a change that was in
  the index before the pop is lost, and a file the stash had untracked stays
  ([ADR 0071](docs/adr/0071-the-status-names-why-files-are-conflicted.md)). GitDesk leaves
  nothing in the index between its calls, so only a change added outside it is lost.
- [ ] **The watcher of the working tree**
  ([ADR 0136](docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)):
  - the patch of the copy of nightwatch
    ([ADR 0155](docs/adr/0155-nightwatch-is-a-copy-in-the-repository-with-a-patch.md)) is not
    in nightwatch itself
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
  takes them as the history lists them, newest first.
- [ ] **Unpushed tags.** `Status.unpushedTags` is always 0: finding them means asking the remote.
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
  `ChangesView`, `HistoryView`, `StashView`, `ReorderMode`, every dialog with a `ConfirmModel`, a
  `FormDialogModel` or a `BranchPickModel`, `SwitchBranchDialog`, `DeleteBranchDialog`,
  `ConflictsDialog`, `ErrorDialog` and `AboutDialog`, the menus of a changed file, a commit
  and a branch, `RemoteActionMenu`, `BranchListFoldout` and `RepositoryListFoldout` as menus,
  `DiffSettingsPopover` and `ChangesFilterPopover`. Any other view is a sheet that can only be
  closed. It draws neither `ChangesModel.branchLabel` nor `RemoteButton.subtitle`: the toolbar
  names the branch, and the remote's button has one line. ⌘N and ⌘T were not pressed on a real
  keyboard.
- [ ] **A click on the abort's confirmation did nothing** in `shells/macos/smoke.sh`, twice, right
  after a side of `numbers.txt` was taken and undone in the conflicts dialog: the script closed
  the dialog, opened it again from the banner, clicked *Abort Merge*, found the title "Abort
  merge" and clicked its submit, and the sheet stayed, with the merge and its conflict as they
  were. The core gives up such a merge (`test/host_git_test.zig`). Neither a stale revision nor
  a sheet built again explains it: a status read changes no revision (the runtime counts it up
  only when a view opens or closes), and the shell keeps the sheet of a view that stays on top
  and draws it again (`Shell.render`); a `busy` or `not available` refusal would be logged, and
  the output of those runs was not kept. The same step failed twice more without the undo
  before it, and passed with the display kept awake (`caffeinate -u`), so the sleeping display
  is the likely cause, as for the other sheets listed under the smoke test. The script waits for
  nothing after the undo, and passes with the display awake.
- [ ] **The help of a withheld action, beyond a button**
  ([ADR 0178](docs/adr/0178-an-action-that-is-not-offered-says-why-by-a-reason-of-its-condition.md)).
  An `ActionButton` that stands for an action, and a dialog's primary button whose `stands` is
  set, show the event's `why` as their help while the action is withheld; the conflicts dialog's
  continue button is the one so set. The other controls enabled from the event (the primary
  button of `ConfirmSheet` and the other dialogs, the radios and boxes of a popover, the buttons
  of the start and welcome screens) and a menu, which leaves out an item not offered, show no
  reason: none of their conditions names one yet.
- [ ] **The repository button.** It draws a book for every repository: GitDesk has no symbol of a
  repository's kind
  ([ADR 0164](docs/adr/0164-the-toolbar-names-the-repository-and-opens-the-list-of-repositories.md)).
  Its two lines make it taller than its bezel, 31 points where the other buttons have 24. The
  list drawn as a menu has no item that adds a repository, which is the File menu's.
- [ ] **A main view with no repository open.** After the open one is removed and no other
  opens, the changes are shown with none open, under a toolbar whose repository button has its
  caption alone. Whether the blank slate belongs there is not decided.
- [ ] **The layout.** Menu items have no symbols: none drew on the system they were tried on.
- [ ] **The main view under a view over it.** It is drawn from its entry of every event
  ([ADR 0169](docs/adr/0169-a-shown-event-carries-the-model-of-every-open-view.md)), and its
  controls stay enabled as the last event that had it on top said: the event's `actions` are the
  top view's, and a control drawn disabled under a popover or a menu would flicker each time one
  opens. A click on one while a popover is open is refused by the core, which the shell logs.
  A sheet that is under a menu or a popover is closed, not drawn from its entry.
- [ ] **Worktrees and comparing branches.** The list of worktrees is a menu, whose item has
  one mark: a worktree that is locked and whose folder is missing shows the missing folder
  only.
- [ ] **The gutter of a commit's diff.** The history offers `commitDiff.gutter.contextMenu`
  over the diff of the selected commits' file while several are selected, and its payload names
  one commit: `HistoryModel.commit` is null then, and the shell, which sends the sha it names,
  asks for no menu
  ([ADR 0166](docs/adr/0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md)).
- [ ] **The history.** Commits are reordered by a drop between rows and squashed by a drop on a row, from and onto
  `rewritable` rows only. `ReorderMode` shows its notice and a button back to the history, and
  no commits: its model has none, so nothing sends `reorder.drag`, and its toolbar is empty;
  nothing drops on
  a branch to cherry-pick, since the list of branches is a menu; and a drop below the last loaded
  row has no target (`DropTarget.commitList` names the commit that becomes the parent).
- [ ] **The changes view.**
  - the split layout shows the rows of the core one to one, a removed line left and an added
    one right, not paired
  - the filter's field, its popover and the button that clears it were not looked at on screen;
    `shells/macos/smoke.sh` drives them
- [ ] **Not run by anyone.** The folder picker, the four items of a file's menu that open or
  copy something, and so the effects behind them, were never clicked: the UI script can't
  drive a panel another process draws, and the effects reach outside the app. Nor were a
  branch's menu opened with a real right click in the list of branches (the UI script asks
  for it as the click does), the items of a commit's menu that copy its sha and its tag (those
  of the menu of its diff's gutter are picked), the item that copies a branch's name, the items
  of a committed file's menu, which the smoke test lists and never picks, a drag of commits
  in the history, which the UI script can't make, a drag and a right click in the diff's
  gutter with a real mouse, the combo boxes of a worktree's branch and of a comparison with a
  real mouse, showing a worktree in the Finder, the popups and radio buttons of the forms
  with a real mouse, *Update from {default}* and its shortcut, a `Folder.Trash` that fails,
  and the
  shortcut ⌘⌫ of Remove…, which takes the key from a text field. Nor were the Repository menu's
  items that open the repository in the editor, in Terminal and in the Finder, and the settings'
  button that opens git's global config: their effects reach outside the app; nor the shortcuts
  ⇧⌘O, ⌃`, ⇧⌘F and ⇧⌘A on a real keyboard. No tooltip was seen on hover.
- [ ] **Activity.** The overlay of a blocking call has a Cancel that nothing drives: the one
  blocking call that can be cancelled is a clone, which the smoke test doesn't run: it opens the
  clone dialog and cancels it.
- [ ] **The look on screen is not checked.** The PNGs of the smoke test come from
  `cacheDisplay`, which draws no glass
  ([ADR 0087](docs/adr/0087-the-macos-shell-is-drawn-with-liquid-glass-and-needs-macos-26.md)):
  they show the shapes of the glass views, not their material, and a hidden one as a faint
  shape. Each view, dialog and menu was captured from the screen by hand once, in light and
  in dark mode (the UI script's `appearance` sets the app's); hover states, tooltips
  and the popups of the forms were not looked at.
- [ ] **The app.** `GitDesk.app` has an icon drawn as one flat image
  (`shells/macos/Icon.svg`, made into `GitDesk.icns` by `shells/macos/icon.sh`), not in the
  layers macOS 26 draws as glass. It is not signed, and is built for the system it is
  built on, which is macOS 26 at least. The UI script is part of the app in every build.
  `THIRD_PARTY_NOTICES.md` names nightwatch (MIT), which the executors use, with its copyright
  and license as `third_party/nightwatch/LICENSE` has them, and `shells/macos/build.sh` copies it
  into `GitDesk.app/Contents/Resources/`; no view of the app shows it: the About dialog needs a
  model and a decision for that. It names nothing else that `libgitdesk.a` holds: the Zig
  standard library and Zig's compiler-rt, which the build bundles, are not looked at. An app
  that ships git ships GPL-2.0 code: it needs git's license text and an offer of its source, and
  the About dialog a place for them.
- [ ] **The smoke test** is the step `zig build smoke`
  ([ADR 0140](docs/adr/0140-the-smoke-test-is-a-build-step-apart-from-the-tests.md)), not part of
  `zig build test`. It
  fails while the display is asleep or the screen is locked: a sheet that follows another
  never shows. A click the UI script posts on a sheet's button with a destructive action
  does nothing while the display is asleep and works while it is awake; the sessions that
  discard a line and remove a repository send the action or press the button instead, which
  they need no more once the test runs only with the display awake. The session of a merge that
  stops on a conflict still clicks the button of `Abort merge`, and fails there while the
  display is asleep. Each run leaves a folder
  `gitdesk-smoke-trash-*` in the user's Trash: the session that removes a repository moves
  it there.
- [ ] **The shell's layer is not checked.** `test/layers_test.zig` checks the Zig files; nothing
  checks that the Swift shell only draws views and reports what the user does.

- [ ] **What a person can't reach in the shell.** Of the machine's 57 views it draws 54, and
  of its 147 actions a control sends 130, `about.checkForUpdates` among them, whose button shows
  only where the core offers it. Nothing sends the three of the cases the shell can't do, below,
  nor:
  - `diff.text.contextMenu`, `diff.copy` and `diff.expandWholeFile`: `DiffTextContextMenu` is not
    drawn. `diff.copy` takes no payload and nothing sets `CopyParams.text`, so the text a person
    selects can't reach the core and the copy is always empty; the core has no text for the
    menu's items (copying, expanding the whole file), and the rows of a diff can't be selected
  - `help.open`: its request names a `HelpTopic` and no place (ADR 0040), and no place of
    GitDesk's help is decided: no page, no URL, no folder of the logs; nor has a topic a text for
    an item of the Help menu. The shell fails the request as `Shell.Unsupported`. There is no
    help to open: no guide is written, no page lists the shortcuts, and the repository has no
    place to report an issue to. A proposal for where pages would be is in
    [docs/adr/proposed](docs/adr/proposed/the-settings-say-where-the-help-is-and-the-core-turns-a-topic-into-a-place.md);
    the shortcuts could be a view the core fills from the machine's actions
  - `reorder.drag`: the model of `ReorderMode` is a `ViewModel` and holds no commits to drag
- [ ] **What the macOS shell can't do, so the core doesn't offer it.** The shell names no case
  of `can`
  ([ADR 0175](docs/adr/0175-a-shell-says-what-it-can-do-and-the-core-offers-nothing-it-cant.md)).
  Each case needs its effect run, and then its name in the settings of `Bridge.swift`:
  - `checkForUpdates`, for `about.checkForUpdates`: a feed of GitDesk's releases and a signed
    release to check against, and `Updates.Check` run on them. The About dialog draws its button
    where the model words it; `Op.CheckForUpdates` returns nothing to say what was found
  - `installCLI`, for `app.cli.install`: a command-line tool of GitDesk's, which doesn't exist,
    and `CLI.Install` to put it on the user's search path; nothing in the menu bar sends it
  - `notify`, for `notifications.grantPermission`: `Notifications.RequestPermission` run with
    the system's notifications, and the section of notifications drawn in the settings, from
    `FormDialogModel.sections`; the settings sheet draws its two sections without reading them.
    GitDesk shows no notification yet
  - `chooseProgram`, for `repository.openWith`: the `chooser` of `External.Open`, a panel to
    pick the program a folder opens with, and an item that sends it
- [ ] **Drawn, and something is dropped.**
  - a notice is not shown by the menus, the popovers, `WelcomeConfigureGit`,
    `NoRepositoriesView`, `StartErrorView`, `ErrorDialog` and `AboutDialog`
  - `BranchItem.isDefault` and `published` are not shown in the list of branches: a menu item
    can carry a badge or a subtitle, as the worktrees' do, and the core has no text for either
    mark
  - the buttons of a conflicted file that open it with the default program and reveal it in the
    Finder were not clicked: their effects reach outside the app
- [ ] **Rules the shell holds.** Quitting ends the app without `app.quit`; decided, not built:
  a shell quits through the core
  ([ADR 0174](docs/adr/0174-a-shell-quits-through-the-core-and-a-call-that-cant-be-cut-short-ends-first.md)).
  What a probe against real git found, which the ADR has to be brought in line with before it
  is built; a proposal that takes its place is in
  [docs/adr/proposed](docs/adr/proposed/a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md):
  - destroying the core kills the git it runs and waits for none: a clone, fetch, push or pull
    at the quit message, since the host cancels every job then, and any other command at
    `destroy`, with `SIGTERM`; a hook git runs outlives it. A rebase killed in a hook stays in
    progress with picks left, and a commit killed in a hook leaves no commit and no lock
    ([test/stop_git_test.zig](test/stop_git_test.zig))
  - an executor that doesn't watch its job and runs under `Io.swapCancelProtection(.blocked)`
    runs its git to the end through `app.quit` and `destroy`, which returns once git ended: the
    commit is made, the rebase applies every pick. The test wraps the app's executor so; none of
    the app's executors is shielded (test/stop_git_test.zig)
  - a read of the status takes no lock of the index (`GIT_OPTIONAL_LOCKS=0`): it leaves a stale
    index unwritten and a lock another command holds as it is, so one killed halfway leaves none;
    and git killed with `SIGTERM` removes an `index.lock` it holds. The kill at the right moment
    of a read is not tried: it can't be timed (test/stop_git_test.zig)
  - a pull told to stop is killed where it is: in its fetch it fetched nothing; between its fetch
    and its merge (the commands that read `FETCH_HEAD` and `pull.rebase`) the remote's branch is
    fetched and nothing merged, as after a fetch; in its merge (a `pre-merge-commit` hook) the
    remote's files are staged with no `MERGE_HEAD`, which the status shows as changes with no
    operation; in its rebase the rebase stays in progress with its picks left. None leaves
    `index.lock` (test/stop_git_test.zig)
  - `app.quit` is refused while a dialog is on top, a rebase or a merge started from its dialog
    among them (`rejected busy`): a dialog takes no global action
  - no event reaches the shell after `finished`, so it can't say what it waits for (under
    "Library friction")
  - the word of the Quit item is the platform's by
    [ADR 0098](docs/adr/0098-the-app-names-its-own-menus.md) and the core's by ADR 0174
  - a pull is one effect that is cancelled as a whole, its merge or rebase too
  The field of a comparison accepts a typed branch
  only if the list has it. The editor is the default program for plain text and the terminal
  Terminal.app, by the shell's choice. Where git's global config is, which the settings' button
  opens, the shell works out as git does from `HOME` and `XDG_CONFIG_HOME`; a file that isn't
  there yet fails as `Path.Missing`. The word "Close" is the shell's. The blank slate's
  "Settings…", the Repository menu's "Show in Finder" and a conflicted file's "Reveal in Finder"
  and "Open with Default Program" are the platform's words, as the menus have them
  ([ADR 0098](docs/adr/0098-the-app-names-its-own-menus.md)).

## UI machine library (`uim/`)

- [ ] **A condition runs at compile time.** One whose variables each have few values is tried
  over all of them when the machine is compiled
  ([ADR 0077](docs/adr/0077-a-condition-names-the-variables-it-reads.md)), so a condition
  that can't run then doesn't compile, with Zig's error and none of the library's.
- [ ] **A way of a route that no round can take keeps its action first.** An exploration
  sends an action again while a case of the route it leads to was never taken
  ([ADR 0095](docs/adr/0095-an-action-counts-as-never-sent-while-its-route-has-a-way-not-taken.md));
  nothing tells it that a case can't be taken.
- [ ] **The digest names the machine, not the code that runs on it** (open). `M.digest` hashes
  the machine's names, types and tables
  ([ADR 0160](docs/adr/0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)),
  not the functions of its conditions, the app core or the library's runtime: a log recorded
  before a change to one of them is not refused, and its replay stops at the first message
  whose check differs. The check of an event hashes a `rejected` event's `detail` too, which
  the runtime words for logs, so a change to that wording alone stops a replay at the first
  refused message.
- [ ] **A report late for a step is a point of every effect**
  ([ADR 0161](docs/adr/0161-an-effect-asked-for-has-its-number-in-its-call.md)). An effect
  that is the last step of every call that asks for it, as the one effect of an operation is,
  has a point no round can reach: a step is late only while its call is at a later one.
  GitDesk's simulation test lists nine such points among those no round can reach.
- [ ] **Compile-time work that grows faster than the machine**
  ([ADR 0134](docs/adr/0134-the-library-checks-routes-in-one-pass-and-raises-the-branch-limit-its-own-work-needs.md)):
  the lookups by name, the lists of names built again and the checks in pairs of
  `uim/src/compile.zig` and `uim/src/check.zig`, and `reaching`, which walks the graph from
  each action. They cost compile time. `compile.actionConstants` and
  `compile.routeConstants` raise no limit of branches, which about a thousand actions pass.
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

### Open questions

- None.

## Library friction

Where the library's API got in the way of GitDesk's app core, its executors, its simulation and
the macOS shell. A case is open where no ADR decides it yet; where one does, it is not built.

- [ ] **A condition looks a param up in lists the live state carries** (open). A condition
  reads the live state and the params, not the model, so the conditions of a commit's menu and
  of a worktree's read the sha or the path of their view and search the model's lists, which
  the state carries for them: `history.commits` (`KnownCommits`) and `repo.worktrees`
  (`KnownWorktrees`)
  ([ADR 0166](docs/adr/0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md)).
  The simulator takes such a condition as able to hold, and keeps no prefix by its values.
- [ ] **The check by type has a fixed budget at compile time** (open).
  `typeViolationsKnowing` sets a quota of 1 000 000 branches, and its walk looks each type up in
  a list of those seen, which grows with every type: the app core's namespaces in one walk
  outgrew it as ADR 0181's functions were added, so `test/layers_test.zig` walks them in two.
- [ ] **The layers test compiles the app core a second time** (open). Zig reflects public
  declarations only, so the private files of the app core are checked by type through an
  import of their copy beside the test
  ([ADR 0129](docs/adr/0129-the-check-by-type-knows-the-modules-a-project-names.md)), whose
  tests run there again.
- [ ] **The check by type has a branch quota the app core is at the edge of** (open).
  `uim.layers` walks the types at compile time with a quota of 1 000 000 backwards branches, and
  the list of types it has seen is searched for each type: a public function of a new type in
  the app core, such as a `CommitList.beforeMerge`, makes `test/layers_test.zig` exceed it, so
  `CommitList.before_merge` is a field the app core reads.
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
- [ ] **The simulator can't drive a host** (open). It chooses messages, makes payloads and
  edits, and checks its generic invariants on a runtime it drives itself, all privately, so a
  test that runs random sessions through `uim.Host` would write them again. Its world's
  `execute` takes the runtime's request of the call, where a host's job carries only the
  effect's request and subject; and GitDesk's fake git reads the runtime in `execute` (`midway`
  through `opening`) and the app core in `disturb`, `candidates` and `check`, which no thread
  but the host's core thread may. A session through a host doesn't replay from its seed, and
  its log replays no world
  ([proposal](docs/adr/proposed/a-random-session-runs-through-the-host-with-the-world-on-its-threads.md)).
- [ ] **The host hands the shell no event after `quit`** (open). `finished` carries no running
  calls or their words, and the outcomes after it are dropped, so a shell can't say what it
  waits for while `destroy` lets a command end
  ([ADR 0174](docs/adr/0174-a-shell-quits-through-the-core-and-a-call-that-cant-be-cut-short-ends-first.md)).
- [ ] **The environment on Windows** (open). The Windows fields of `gitEnvironment` and the
  names `USERNAME`, `TEMP` and `TMP` (`src/exec/git.zig:42`) are cross-compiled and not run
  ([ADR 0056](docs/adr/0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)).
