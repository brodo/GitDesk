# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them. What is not done and accepted as it is, is in [docs/limits.md](docs/limits.md).

## How the work is done

- [ ] **Split this file:** the tasks, in the order they are done, with the ADRs decided and not
  built first; the gaps that are known and no task; and what a person checks by hand, walked
  once per milestone.
- [ ] **A fast step of the tests** for a step in the making and for a sub-agent: the unit tests
  and the journeys, without the simulation and real git. The whole suite runs once on `main`
  before a branch is fast-forwarded into it.
- [ ] **The smoke test captures the window from the screen** (`screencapture -l`), which draws
  the glass and the sidebar that `cacheDisplay` leaves blank.
- [ ] **Hooks hold the rules of [CLAUDE.md](CLAUDE.md):** no `zig build test` or smoke test
  outside `tools/slot.sh`, no edit by `sed` or `python3`, no line over 120 characters. The
  brief of a sub-agent is an agent of `.claude/agents/`.
- [ ] **Split [docs/architecture.md](docs/architecture.md) by area,** so that a brief names
  the file to read.
- [ ] **The nine proposals of `docs/adr/proposed/`** are sorted again by
  [CLAUDE.md](CLAUDE.md)'s three kinds, and those that stay are written to start with what a
  person sees.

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
  Proposed, waiting for the user:
  [the fetch makes it the upstream](docs/adr/proposed/after-a-rejected-publish-the-fetch-makes-the-remotes-branch-the-upstream.md).
- [ ] **Worktrees**
  ([ADR 0115](docs/adr/0115-a-worktree-is-the-working-tree-a-repository-has-open.md)):
  - the subject of `Op.SwitchRepository` is the repository's path, also when it opens a
    worktree
  - through a symlink, the main worktree's path as git names it can differ from the path of
    the list, so picking it from a linked worktree opens it as another worktree
- [ ] **The branches to compare with carry no counts** of commits ahead and behind
  ([ADR 0116](docs/adr/0116-a-comparison-lists-its-commits-as-the-history-does.md)).
- [ ] **Points few seeds of the exploration reach.** The test's seeds, 2 to 5, each run 4000
  rounds of 80 messages, and together reach every point but those no round can reach and four
  that `unreached` in `test/simulation_test.zig` accepts: the stale step of `State.Forget`,
  which a journey of `test/journey_start.zig` holds, and which all four seeds reach;
  `Git.MergeConflict` of `Op.ContinueOperation`, which a journey of `test/journey_branches.zig`
  holds, and which two seeds reach; `Git.MergeConflict` of `Op.StashAndCheckout`, a restore
  after a failed switch that conflicts, which a journey of `test/journey_branches.zig` holds, and
  which no seed reaches; and the comparison's rebase over changes (the first case of
  `CompareMerge.Route`), which a journey of `test/journey_history.zig` holds, and which no seed
  reaches. Some are reached by few of the four (`zig build test -Dthin=4` lists them): the end
  of `Op.AmendCommit` by two. Which of them a seed
  reaches changes with any change to the app core, the machine, the simulator or the fake git; a point
  every seed misses fails the test, to be looked into and added to `unreached` with what a round
  needs to reach it.
- [ ] **A long list of changes, and a long comparison, cost each event what grows with them.**
  `zig build bench` (`-Doptimize=ReleaseFast` for a release build) times the view models; the
  runtime adds 0.1 to 2 µs around the hooks (`cd uim; zig build bench`). The changes view lists
  every changed file with no range: 1.8 ms in a release build and 31 ms in Debug for 100 000
  files, the C conversion not included. The history's model carries the sha of every commit of
  the comparison (`Compare.ahead`, `Compare.behind`): 0.09 ms in a release build and 0.6 ms in
  Debug with 50 000 behind; the history alone takes 4 µs and 0.1 ms however many commits are
  loaded. What is left of the history is the check of a tag's name against the tags of every
  commit loaded (`forms.hasTag`).

### Open questions

- Whether leaving amend mode, the commit options and the message of the commit form belong to a
  repository. They survive a switch to another one now. Proposed, waiting for the user:
  [the commit form is of its working tree](docs/adr/proposed/the-commit-form-is-of-the-working-tree-it-commits-in.md).

## GitDesk executors (`src/exec/`)

- [ ] **A squash takes git's message**: that of the commit squashed into, then the others'.
  `SquashRequest` has no message a dialog could edit.
- [ ] **A commit can't be moved below the oldest one**: `CommitsOnto.onto` is the commit that
  becomes the parent of the moved ones.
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
  Proposed, waiting for the user:
  [the words say the command failed](docs/adr/proposed/remote-failed-says-that-the-command-failed-and-shows-gits-words.md).
- [ ] **The fake git and real git differ** (`test/fake_git/`). The random test names
  what it finds: a command stops at a conflict by the seed, not by what the files hold; the
  diff of a change has lines of the fake's own; lines of `.gitignore` discarded leave the fake's
  `.gitignore` with the text it had, since it holds which lines changed and not what they say.
  Since the fake stops at a conflict by the seed, and in a file of its own, the two sides part
  at each conflict, and the random test takes no step while a file is conflicted: what is done
  to one, such as `Git.Add` and `Git.ResetIndex`, is held to git only by `fake_git_test.zig`.
- [ ] **The stash is the repository's.** The stash view speaks of the changes stashed on the
  current branch; `git stash` and the status count the stashes of the whole repository. A
  stash of a branch needs a decision, and a stash message that names the branch. Proposed,
  waiting for the user:
  [a stash is of its branch](docs/adr/proposed/a-stash-is-of-the-branch-it-was-made-on.md).
- [ ] **A squash merge waits as a merge.** The status names `merge` while git keeps
  `SQUASH_MSG`
  ([ADR 0100](docs/adr/0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)), so the
  words say merge; a case `Operation.squash` would need its wording, the machine's conditions
  and the shells. Proposed, waiting for the user:
  [`Operation.squash`](docs/adr/proposed/a-squash-merge-that-waits-is-named-as-one.md).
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
  the status tells an `edit` step by `amend` in `rebase-merge` and an `edit` as the last step of
  `done`, as git 2.54 writes them; no older git was tried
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
  - `shells/macos/smoke.sh` skips patches of a `git am`, one whose next patch doesn't apply
    either, and commits of a rebase that applies patches at the changes of the mode of a file the
    base deleted, one whose next commit doesn't apply either; it continues no series to the next
    patch's conflict; it clicks neither abort, and makes neither the whitespace stops nor the
    untracked file in the way
- [ ] **A pull that rebases over changes** fails as git words it; whether it offers to stash them
  first, as a rebase does
  ([ADR 0210](docs/adr/0210-a-rebase-over-changes-offers-to-stash-them-first.md)), is not
  decided.
- [ ] **Ours and theirs.** `Git.ResolveFile` takes git's sides as they are, and the conflicts
  dialog words whichever side git names
  ([ADR 0167](docs/adr/0167-the-status-says-what-each-side-did-to-a-conflicted-file.md)): in a
  rebase, ours is the branch rebased onto, not the one rebased; whether GitDesk turns the words
  round is not decided. Proposed, waiting for the user:
  [`head` and `incoming`](docs/adr/proposed/the-sides-of-a-conflict-are-named-by-what-they-are.md).
  In a rebase the dialog names the commit applied `HEAD` now: `s.branch` is `HEAD` while HEAD
  is detached.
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
  - the simulation's changes from outside resolve no file: a file resolved outside GitDesk is
    held only against git
- [ ] **The watcher of the working tree**
  ([ADR 0136](docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)):
  - the patch of the copy of nightwatch
    ([ADR 0155](docs/adr/0155-nightwatch-is-a-copy-in-the-repository-with-a-patch.md)) is not
    in nightwatch itself
  - an ignored file that changes costs a status read
- [ ] **Picked lines**
  ([ADR 0113](docs/adr/0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md)):
  - a discard confirmed in its dialog names rows of the diff shown when it is confirmed
  - a new file whose patch fails keeps its intent-to-add entry until the commit's
    `Git.ResetIndex`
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
- [ ] **Windows.** The executors are written for it and have only run on macOS. Not run there:
  - the variables of `gitEnvironment` and the names `USERNAME`, `TEMP` and `TMP`
    (`src/exec/git.zig:42`), which are cross-compiled
    ([ADR 0056](docs/adr/0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)),
    and `git.exe`
  - the test through the C functions, which is skipped there
  - reordering, squashing and a cancelled clone: the steps of the rebase reach git through a
    shell function as its sequence editor
    ([ADR 0090](docs/adr/0090-reordering-and-squashing-is-a-rebase-whose-steps-gitdesk-writes.md))
  - the empty tree: the diff of a file on a branch without a commit is against the tree
    `git hash-object -t tree /dev/null` names (`src/exec/changes.zig`)
  - the path of the patch file of picked lines and the quoting of its paths
- [ ] **The system config of git in tests.** No field of `gd_settings` turns it off, so the
  tests and `shells/macos/smoke.sh` read the system config of the git they find, such as
  `credential.helper=osxkeychain` of Apple's git (`test/sandbox.zig:97`).

## macOS shell (`shells/macos`)

- [ ] **Views.** It draws `WelcomeConfigureGit`, `NoRepositoriesView`, `StartErrorView`,
  `ChangesView`, `HistoryView`, `StashView`, every dialog with a `ConfirmModel`, a
  `FormDialogModel` or a `BranchPickModel`, `SwitchBranchDialog`, `DeleteBranchDialog`,
  `ConflictsDialog`, `ErrorDialog` and `AboutDialog`, the menus of a changed file, a commit
  and a branch, `RemoteActionMenu`, `BranchListFoldout` and `RepositoryListFoldout` as menus,
  `DiffSettingsPopover` and `ChangesFilterPopover`. Any other view is a sheet that can only be
  closed. It draws neither `ChangesModel.branchLabel` nor `RemoteButton.subtitle`: the toolbar
  names the branch, and the remote's button has one line. ⌘N and ⌘T were pressed as keys the UI
  script posts, not on a real keyboard.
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
- [ ] **A repository whose folder is gone** asks to be removed in `RemoveMissingRepositoryDialog`,
  which the shell draws as any `ConfirmModel`
  ([ADR 0223](docs/adr/0223-the-list-of-repositories-has-no-menu-of-its-rows.md)): no session of
  `shells/macos/smoke.sh` opens it, and it was not looked at on screen.
- [ ] **The main view under a view over it.** It is drawn from its entry of every event
  ([ADR 0169](docs/adr/0169-a-shown-event-carries-the-model-of-every-open-view.md)), and its
  controls stay enabled as the last event that had it on top said: the event's `actions` are the
  top view's, and a control drawn disabled under a popover or a menu would flicker each time one
  opens. A click on one while a popover is open is refused by the core, which the shell logs.
  A sheet that is under a menu or a popover is closed, not drawn from its entry.
- [ ] **Worktrees and comparing branches.** The list of worktrees is a menu, whose item has
  one mark: a worktree that is locked and whose folder is missing shows the missing folder
  only.
- [ ] **The window of a repository**
  ([ADR 0213](docs/adr/0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md)).
  - The toolbar's button of the branch stays, after the worktree's, beside the branches' rows of
    the sidebar, until ADR 0215's fourth step takes it away ([ADR 0215](docs/adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)),
    and no item of the menu bar opens the list of branches meanwhile.
  - Show Sidebar in a window narrower than the three panes at their least shows the sidebar and
    AppKit widens the window to make room for it (from 800 to 1001 points in the smoke test, in
    the changes and in the history), where Mail's sidebar may float over the list instead: not
    decided.
  - The smoke test's snapshots, drawn off screen, leave the sidebar's glass blank, its rows too:
    the rows are checked through the view tree. A hidden glass pill of the diff's notice and of
    the calls that run shows as an empty shape in them.
  - Not looked at on a screen: the toolbar's items in the overflow menu as the window narrows, a
    list or the diff settings opened from an item there (they open where the pointer is), and a
    drag of the window's edge or of a divider by a person; the UI script narrows the window as a
    drag does, through the window's delegate.
  - `GD_TEXT_show_stashed_changes` is a text of the core no view uses: the View menu says
    Stashed Changes by `gd_Area_text`.
- [ ] **Several windows.** One machine that knows its windows, and a window per repository.
  Decided, not built:
  [ADR 0216](docs/adr/0216-a-machine-has-windows-each-with-its-own-views-and-calls.md), its
  step 5 (the host, the C ABI and the header with windows and the app's error of
  [ADR 0224](docs/adr/0224-what-a-place-with-no-window-reads-and-what-a-reopen-leaves.md);
  GitDesk passes its one window's id), with which a session of the simulator through a host
  (`simulateHosted`) sends to windows too: it runs a machine of one kind until then, and reads
  the runtime's event of every window from its recorder; then
  [ADR 0217](docs/adr/0217-each-repository-opens-in-a-window-of-its-own.md).
  Its cost of building every window's view models with each event is to be measured on GitDesk
  with three windows of a repository.
- [ ] **The branches in the sidebar.** Decided:
  [ADR 0215](docs/adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md).
  Its tests against git, its spike of the library and the local tree in the core are there
  (`Sidebar.branches`, `branch.show`, `Op.ShowBranch`, `branch.checkoutSelected`, and
  `Op.ShowHistory` of
  [ADR 0222](docs/adr/0222-an-operation-goes-back-to-the-history-of-the-branch-checked-out.md));
  The macOS shell's Branches section, its menu, the double click and ⇧⌘K are there too. Left to
  build, from its fourth step on: the foldout and the toolbar's button go, `branchLabel` is
  drawn, and a drop of commits on a local branch's row; then the remotes' branches. The step that
  checks out a remote's branch adds the limit the ADR's consequences name to
  [docs/limits.md](docs/limits.md).
  - The folders open are kept by the row's id while the app runs, not across launches with
    `autosaveExpandedItems` for each repository, as the ADR has it: the main views' models name
    the repository by its alias or the last part of its path, which is no key for it.
  - The group Branches has no triangle and doesn't close, the marks of a row are secondary text
    and a checkmark, and a branch's and a folder's rows have symbols: not decided.
  - The keyboard in the tree is AppKit's, not looked at by a person: whether the arrows close a
    folder from a branch in it, where a folder is never selected.
- [ ] **Update from {default} is hidden in the Branch menu** until a model words it, where the
  guidelines of the menu bar say an item that is unavailable is disabled, not hidden.
- [ ] **The window of no repository is titled "GitDesk",** the app's name, which the guidelines of
  a toolbar advise against ([the conventions](docs/ux/macos-conventions.md#toolbars)): the core
  has no text "No Repository" yet, which
  [ADR 0217](docs/adr/0217-each-repository-opens-in-a-window-of-its-own.md) gives it.
- [ ] **Most items of the context menus are in no menu of the menu bar,** those of a changed
  file, a commit, a worktree and the diff's gutter among them
  ([the conventions](docs/ux/macos-conventions.md#context-menus)).
- [ ] **A commit's menu has four groups,** where the guidelines give about three
  ([the conventions](docs/ux/macos-conventions.md#context-menus)).
- [ ] **The App menu has no Services, Hide GitDesk, Hide Others or Show All**
  ([the conventions](docs/ux/macos-conventions.md#the-menu-bar)).
- [ ] **The File menu has no Close,** and ⌘W closes nothing
  ([the conventions](docs/ux/macos-conventions.md#the-menu-bar)).
- [ ] **The Edit menu has no Delete and no Find**
  ([the conventions](docs/ux/macos-conventions.md#the-menu-bar)).
- [ ] **The View menu has no Show/Hide Toolbar**
  ([the conventions](docs/ux/macos-conventions.md#the-menu-bar)).
- [ ] **The Help menu has no GitDesk Help**
  ([the conventions](docs/ux/macos-conventions.md#the-menu-bar)).
- [ ] **Create Branch from Commit and View Conflicts open a dialog without an ellipsis,** in the
  menus and on the banner's button
  ([the conventions](docs/ux/macos-conventions.md#the-menu-bar),
  [buttons](docs/ux/macos-conventions.md#buttons-text-fields-pop-up-buttons-and-toggles)).
- [ ] **About and Settings are sheets of the window,** where the guidelines of the menu bar and
  of settings make each a window of its own
  ([the conventions](docs/ux/macos-conventions.md#settings)). Decided, not built:
  [ADR 0217](docs/adr/0217-each-repository-opens-in-a-window-of-its-own.md).
- [ ] **A confirmation of a destructive action makes Cancel its default button** and the action's
  title red, where the guidelines of an alert never make Cancel the default, and style an action
  the user chose as no destructive one
  ([the conventions](docs/ux/macos-conventions.md#sheets-popovers-and-alerts)).
- [ ] **The error dialog is titled "Error"** and its button OK, a title the guidelines of an alert
  advise against ([the conventions](docs/ux/macos-conventions.md#sheets-popovers-and-alerts)).
- [ ] **⌘P pushes,** a key Apple's table gives Print and which is not one of the four keys the
  conventions name as GitDesk's
  ([the conventions](docs/ux/macos-conventions.md#keyboard-shortcuts)).
- [ ] **Open in Terminal is ⌃\`,** with Control, a modifier the guidelines of the keyboard advise
  against ([the conventions](docs/ux/macos-conventions.md#keyboard-shortcuts)).
- [ ] **A row's menu of a list drawn as a menu.** A right click on a worktree in its list closes
  the list and opens the row's menu where the pointer is, with the row gone from the screen: a
  menu of AppKit shows no menu over itself. Decided: the worktrees are a group of the sidebar
  ([ADR 0225](docs/adr/0225-the-sidebar-lists-the-worktrees.md)). The core's step is there
  (`Sidebar.worktrees`, `worktree.select` and `worktree.contextMenu` global, `worktree.switch`
  first in the row's menu); left to build, its second step: the shell's group, conventions
  first, with Switch to Worktree in the row's menu, which the shell doesn't draw yet, and
  `WorktreeListFoldout`, its actions, the toolbar's button and View › Show Worktrees List gone.
- [ ] **The history.** Commits are reordered by a drop between rows and squashed by a drop on a row, from and onto
  `rewritable` rows only. Nothing drops on
  a branch to cherry-pick, since the list of branches is a menu; and a drop below the last loaded
  row has no target (`DropTarget.commitList` names the commit that becomes the parent). Commits
  moved by the keyboard
  ([ADR 0184](docs/adr/0184-commits-are-moved-by-the-keyboard-in-the-history-and-the-place-is-the-cores.md))
  were moved with keys the UI script posts, not on a real keyboard; their place is a line of
  the shell's own over the rows, which is not the one NSTableView draws for a drag, and a drop
  by the keyboard reaches no place a drag reaches below the last commit that can be written
  again, just after the first one that can't.
- [ ] **The changes view.**
  - the split layout shows the rows of the core one to one, a removed line left and an added
    one right, not paired
  - the filter's field, its popover and the button that clears it were not looked at on screen;
    `shells/macos/smoke.sh` drives them
- [ ] **Not run by anyone.** What reaches outside the app was run by hand alone, which no test
  repeats: the folder picker, a panel another process draws; the three items of the menu of a
  changed or a committed file that open it (in the Finder, the editor and the default program);
  the Repository menu's items that open the repository in the editor, in Terminal and in the
  Finder, by the menu and by ⇧⌘A, ⌃` and ⇧⌘F; showing a worktree in the Finder; the
  settings' button that opens git's global config; and the error dialog's *Open in Terminal*.
  The items that copy are picked by the UI script, which reads what they copied from the
  clipboard; with a real mouse, a file's path and relative path, a branch's name and a
  commit's sha and tag were copied. A branch's menu was opened with a real right click in the
  list of branches, and commits were dragged in the history, between rows and onto one, which
  the UI script can't do, with no file changed; lines were picked by a drag in the diff's gutter, and its menu opened
  by a right click. Not done with a real mouse: the combo boxes of a worktree's branch and of a comparison, and the popups and radio buttons
  of the forms. Of the
  shortcuts the smoke test presses as keys the UI script posts, made from their codes on a US
  keyboard, ⌘1, ⌘2, ⌘3, ⌘,, ⌘N, ⌘T, ⇧⌘O, ⇧⌘U and ⌘⌫ were pressed on a real keyboard, and ⌘O;
  ⇧⌘E was not. While a text is edited ⌘⌫ is the text's, which was tried by hand; the smoke test
  holds it by the dialog that doesn't open, not by the text deleted. Of the section Integrations
  of the settings no program was picked with a real mouse, and no editor or terminal it lists
  was opened with, so whether kitty, WezTerm and Warp open a folder handed to them is not known,
  and no program that is gone was met by the macOS shell. Alacritty is not among the terminals
  it knows: its bundle identifier is not known for sure. No tooltip was seen on
  hover: the smoke test reads a control's help as text.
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

- [ ] **What a person can't reach in the shell.** Of the machine's 56 views it draws 54, and
  of its 149 actions a control or a key sends 136, `about.checkForUpdates` among them, whose button shows
  only where the core offers it. Nothing sends the three of the cases the shell can't do, below,
  nor:
  - `branchList.open`: the View menu has items for the lists of repositories and of worktrees,
    and none for the list of branches, which only the toolbar's button opens, until the list
    goes with the button, the branches being rows of the sidebar
    ([ADR 0215](docs/adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md))
  - `worktree.switch`: the menu of a worktree's row is drawn without Switch to Worktree until the
    worktrees are rows of the sidebar ([ADR 0225](docs/adr/0225-the-sidebar-lists-the-worktrees.md))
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
  - the buttons of a conflicted file that open it with the default program and reveal it in the
    Finder were not clicked: their effects reach outside the app
- [ ] **What a quit leaves that is not tried against git.** A kill in the middle of a read of the
  status (it can't be timed), a push or a clone killed in a hook, and whether a task a shielded
  executor starts is shielded with it. A clone cancelled in its `post-checkout` hook, as the
  smoke test cancels one, leaves the hook's process running: the executor kills git, not the
  hook git waits for
  ([ADR 0200](docs/adr/0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md),
  [test/stop_git_test.zig](test/stop_git_test.zig)).
- [ ] **Rules the shell holds.** The field of a comparison accepts a typed branch
  only if the list has it. Where git's global config is, which the settings' button
  opens, the shell works out as git does from `HOME` and `XDG_CONFIG_HOME`; a file that isn't
  there yet fails as `Path.Missing`. The blank slate's
  "Settings…", the Repository menu's "Show in Finder" and a conflicted file's "Reveal in Finder"
  and "Open with Default Program" are the platform's words, as the menus have them
  ([ADR 0098](docs/adr/0098-the-app-names-its-own-menus.md)).

## UI machine library (`uim/`)

- [ ] **A condition runs at compile time.** One whose variables each have few values is tried
  over all of them when the machine is compiled
  ([ADR 0077](docs/adr/0077-a-condition-names-the-variables-it-reads.md)), so a condition
  that can't run then doesn't compile, with Zig's error and none of the library's.
- [ ] **The digest names the machine, not the code that runs on it** (open). `M.digest` hashes
  the machine's names, types and tables
  ([ADR 0160](docs/adr/0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)),
  not the functions of its conditions, the app core or the library's runtime: a log recorded
  before a change to one of them is not refused, and its replay stops at the first message
  whose check differs. The check of an event hashes a `rejected` event's `detail` too, which
  the runtime words for logs, so a change to that wording alone stops a replay at the first
  refused message.
- [ ] **Compile-time work that grows faster than the machine**
  ([ADR 0134](docs/adr/0134-the-library-checks-routes-in-one-pass-and-raises-the-branch-limit-its-own-work-needs.md)):
  `reaching` and the check of the params (`follow` in `uim/src/check.zig`), which each walk
  the graph from each action; the trial of the ways of the routes, which tries each route
  from each place it is reached from
  ([ADR 0205](docs/adr/0205-the-ways-of-a-route-are-tried-and-a-project-names-the-points-no-round-can-reach.md));
  the names compared in pairs on short lists (the views, routes and operations, the effects,
  the conditions a `when` names) and the lists grown by a copy per item. Analysed alone on a
  clean cache without code (`zig test -fno-emit-bin`), GitDesk's machine takes about 2.4 s
  for its tables and checks, 0.9 s of them in the check of the params, 0.55 s in the parts and
  0.3 s in the reachability, and its digest, a byte at a time, about 1 s more; the machine of
  1100 actions takes about 4 s, 1 s of them in the check of the params. A machine of 1100
  actions in a view and 1100 cases in a route compiles, runs, writes its header, replays its
  log and has its points (`uim/test/many_actions_test.zig`); an exploration of it is not tried
  at that size.
- [ ] **No run of an exploration ends by itself**
  ([ADR 0156](docs/adr/0156-the-machine-names-its-sources-and-the-host-runs-them.md)). A
  world says what a run posts, the time an interval posts among it, and any other interval
  posts by itself, but the simulator sends no
  `end_run`, so `onSourceEnded` is reached by tests alone, and a log of a simulated session
  holds none. Proposed, waiting for the user:
  [a simulated run ends by itself](docs/adr/proposed/a-simulated-run-of-a-source-ends-by-itself-now-and-then.md).
- [ ] **A call marked to run once more that ends without a resolve keeps its mark.** The
  simulator checks a marked call where a resolve ends it (`endedMarked`,
  [ADR 0198](docs/adr/0198-a-task-asked-for-while-it-runs-runs-once-more-where-it-says-so.md));
  one that ends another way, such as cancelled while it waits for its turn, is checked at the
  next resolve, by that message. And that a start of such a task is not refused as running has
  no test that fails: a runtime that refuses one was not made.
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

- **The header exports an enum's `text` and no other of its words.** `Area.help` words the help
  of a row of the sidebar
  ([ADR 0213](docs/adr/0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md)),
  and the header has `gd_Area_text` but no `gd_Area_help`: a shell reads the help of a row from
  the machine's texts (`GD_TEXT_changes_help`, `GD_TEXT_history_help`, `GD_TEXT_stash_help`),
  picked by the area, as it picks the symbol.

