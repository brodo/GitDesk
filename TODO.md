# To do

What is to be done, in the order it is done within each section. What is known and no task is
in [docs/gaps.md](docs/gaps.md), what a person checks by hand in
[docs/manual-checks.md](docs/manual-checks.md), and what is accepted as it is in
[docs/limits.md](docs/limits.md).

## Decided, not built

## To fix

- [ ] **Commits dropped on the row of the branch the history lists cherry-pick them onto it:**
  in History a drop on the current branch's row, from a branch's history a drop on that branch's
  row, runs `Op.CherryPick` of commits the branch has, which git stops on as empty. GitHub
  Desktop does nothing there (`onDropOntoCurrentBranch` of
  `app/src/ui/branches/branches-container.tsx`). The fix: `droppedOnItself` reads a new state
  `history.branch`, the local branch the list shows (the branch shown, else the current one;
  null for a remote's), and holds for a drop on it. Built and tested once, it moved the fixed
  seeds of the exploration off `Git.Revert` and then off `Op.RestoreStash`'s
  `Git.MergeConflict`, so it waits for the exploration's seeds to settle.
- [ ] **A switch to a missing repository leaves the worktree's status stale:** an exploration of
  seed 8 with the trimming below ended at "the status of /r/wt-2 is from before it changed, and
  the core doesn't say so", and its history replayed to it; the explorer as it is doesn't reach
  it. The session, on the fake git's world: Open in Terminal, a new window, a checkout of
  `origin/main`, a new window, Cancel, the History area, then `worktree.select` of `/r/wt-2`;
  its `Op.SwitchWorktree` runs `State.Open` as the shell, a change from outside comes while it
  waits, and the status is notified after it finished. Then `repositoryList.open` and
  `repository.select` of `/r/gitdesk-ux-test`, whose `Op.SwitchRepository` reads the status and
  fails at `State.Open` with `Repository.Missing`; at the next message, a new window, the check
  finds `/r/wt-2` shown with the status read before the change. A journey of these steps comes
  first.
- [ ] **A seed of the exploration replays most of its messages:** with the 900000 messages of
  the suite, seed 3 runs 4779 rounds, replays 78% of its messages in its prefixes and reaches
  1749 points, where seed 4 runs 11258, replays 50% and reaches 1797; of seeds 2 to 13 the
  others reach 1755 (seed 12, 69%) to 1799, and all twelve together 1819; of seeds 14 to 25,
  seed 25 reaches 1751 (83%), the others 1763 to 1798, together 1820. Measured in `ReleaseSafe`
  by `zig build test-sim-daily -Dseeds=2,3,… -Dthin=1`, which reaches the same as `zig build
  test`; which points a seed reaches needs a print of `ex.prefixes()` at the end of
  `exploreScheduledSeed`. The worth of the actions a prefix offers shared by what its round
  replays (`Explorer.weight`) evens the seeds and reaches no more; a round's own messages grown
  to half its prefix (`@max(messages, at / 2)`) takes seed 3 to 1658.
  Trimming was tried as well: a round from a prefix of at least `budget.messages` that reached
  something new is run again with its last turn (seed and `known`) at the place of the prefix's
  last turn, after the turns before it, and again a turn earlier while `keep` keeps a shorter
  prefix for a point. It reaches more: seed 3 1779 (71% replayed), the fewest of seeds 2 to 13
  1772 and of 14 to 25 1778, all 24 together 1820 as now, seeds 2 to 5 together 1819 where they
  reach 1817; it found the violation above. But it lengthens the suite's simulation: 549 s to
  806 s of wall time in Debug, 98 s to 117 s in `ReleaseSafe`, because seed 3's trimmed rounds
  cost 1.4 to 1.7 times as much per message as its other rounds, for a reason not found (not the
  aims of `Known.shells`: a trim that aims at nothing costs as much). With 750000 messages, as
  long as now, the fewest rose by 8 only. Trimming from any prefix reaches more yet (the fewest
  1786) but seeds 2 to 5 miss `stale Git.ResetMixed`; from 50 messages they miss `stale
  Git.Apply`; from 200 seed 12 falls to 1670; a single trim per round, no repeat, raises the
  fewest by 13 or 8. Next: why a trimmed round's messages cost more.

## Worked out, to build as recommended

Each was a proposal, worked out with what git does, the texts and the files to change; its file
is in commit `d046da0` under `docs/adr/proposed/`. What GitHub Desktop does is looked up first
where the entry says so, and holds where it differs.

- [ ] **`Remote.Failed` says that the command failed, and shows git's words as its cause**
  (`remote-failed-says-that-the-command-failed-and-shows-gits-words.md`): "Fetching from the
  remote origin failed. Git said: …" in place of "can't be reached, or it refuses access to
  you", which a clone of a folder that is no repository and a deletion the remote declines are
  worded as. A deletion names the remote of the branch deleted.
- [ ] **A squash merge that waits is named as one**
  (`a-squash-merge-that-waits-is-named-as-one.md`): `Operation.squash`, so that the banner, the
  conflicts dialog and the abort say squash merge, and the abort says what `git reset --merge`
  does. The words are GitHub Desktop's for it, looked up.
- [ ] **The sides of a conflict are named by what they are**
  (`the-sides-of-a-conflict-are-named-by-what-they-are.md`): `head` and `incoming` in place of
  ours and theirs, worded by the operation that waits, so that a rebase names the commit
  applied and no side is `HEAD`. The words are checked against GitHub Desktop's menu of a
  conflicted file.
- [ ] **A stash is of the branch it was made on**
  (`a-stash-is-of-the-branch-it-was-made-on.md`): the stash view shows the current branch's
  stash, where it speaks of the branch and counts the repository's. How GitHub Desktop marks
  its stashes, and whether a branch has one or several, is looked up in
  `app/src/lib/git/stash.ts` of `desktop/desktop` and followed.
- [ ] **After a rejected publish, the fetch makes the remote's branch the upstream**
  (`after-a-rejected-publish-the-fetch-makes-the-remotes-branch-the-upstream.md`): the branch
  then offers Pull and Push, where publishing is rejected again and again. What GitHub Desktop
  does after a publish it rejects is looked up first.
- [ ] **The commit form is of the working tree it commits in**
  (`the-commit-form-is-of-the-working-tree-it-commits-in.md`): a draft per working tree of the
  message, the options and amend mode, kept while the app runs, where a message written in one
  repository is offered in the next. GitHub Desktop keeps the message per repository in its
  app state (`IChangesState.commitMessage` in `app/src/lib/app-state.ts`); nothing found says
  it saves it across a restart, so GitDesk saves none.
- [ ] **A simulated run of a source ends by itself now and then**
  (`a-simulated-run-of-a-source-ends-by-itself-now-and-then.md`): the simulator sends no
  `end_run`, so `onSourceEnded` is reached by tests alone. The world's hook for the data of an
  error has a default, so that no world must implement it.
- [ ] **A continue whose next commit a hook refuses is tried against git,** in
  `test/exec_test.zig` (`a-continue-with-no-commit-picked-is-done-where-one-is-picked-after.md`):
  where git's state says nothing of the stop, the continue fails with git's words.

## The macOS shell against its conventions

Each is settled by [docs/ux/macos-conventions.md](docs/ux/macos-conventions.md), and by what
GitHub Desktop and Tower do where it leaves a choice.

- [ ] **The menu bar** ([the conventions](docs/ux/macos-conventions.md#the-menu-bar)): the App
  menu has no Services, Hide GitDesk, Hide Others or Show All; the File menu has no Close, and
  ⌘W closes nothing; the Edit menu has no Delete and no Find; the View menu has no Show/Hide
  Toolbar; the Help menu has no GitDesk Help; Update from {default} is hidden in the Branch
  menu until a model words it, where an item that is unavailable is disabled.
- [ ] **Create Branch from Commit and View Conflicts open a dialog without an ellipsis,** in the
  menus and on the banner's button
  ([buttons](docs/ux/macos-conventions.md#buttons-text-fields-pop-up-buttons-and-toggles)).
- [ ] **The context menus** ([the conventions](docs/ux/macos-conventions.md#context-menus)):
  most of their items are in no menu of the menu bar, those of a changed file, a commit, a
  worktree and the diff's gutter among them; a commit's menu has four groups, where the
  guidelines give about three.
- [ ] **A confirmation of a destructive action makes Cancel its default button** and the action's
  title red, where the guidelines of an alert never make Cancel the default; and the error
  dialog is titled "Error", with the button OK
  ([the conventions](docs/ux/macos-conventions.md#sheets-popovers-and-alerts)).
- [ ] **⌘P pushes,** a key Apple's table gives Print, and Open in Terminal is ⌃\`, with Control
  ([the conventions](docs/ux/macos-conventions.md#keyboard-shortcuts)).
- [ ] **The repository's button** draws a book for every repository, and its two lines make it
  taller than its bezel, 31 points where the other buttons have 24. The list drawn as a menu
  has no item that adds a repository, which is the File menu's.
- [ ] **The sidebar:** the "+" of the group of worktrees is a borderless symbol at the trailing
  end of its header, shown always; the group Branches has no triangle and doesn't close, the
  marks of a row are secondary text and a checkmark, and a branch's and a folder's rows have
  symbols; Show Sidebar in a window narrower than the three panes widens the window (from 800
  to 1001 points in the smoke test), where Mail's sidebar may float over the list.
- [ ] **A commit moved by the keyboard** shows its place as a line of the shell's own over the
  rows, not the one NSTableView draws for a drag, and reaches no place below the last commit
  that can be written again.

## To build

### The app core and the executors

- [ ] **New Repository in the dialog that adds one carries the path over,** as GitHub Desktop
  does (`onCreateRepositoryClicked` of `app/src/ui/add-repository/add-existing-repository.tsx`
  in `desktop/desktop` passes the resolved path to the popup): the dialog that creates one opens
  with an empty path. A form's value is in no context, so the path reaches no param of the view
  that opens.
- [ ] **The dialog that creates a repository offers to add the folder where it is one already,**
  as GitHub Desktop does ("add this repository", `onAddRepositoryClicked` of
  `app/src/ui/add-repository/create-repository.tsx`, which closes the dialog first and passes
  the path): it only refuses the path.
- [ ] **A pull that rebases over changes offers to stash them first,** as a rebase does: it
  fails as git words it.
- [ ] **A squash has a message a dialog edits:** it takes git's, that of the commit squashed
  into, then the others'; `SquashRequest` has none.
- [ ] **A commit is moved below the oldest one:** `CommitsOnto.onto` is the commit that becomes
  the parent of the moved ones, and a drop below the last loaded row has no target.
- [ ] **The branches to compare with carry their counts** of commits ahead and behind.
- [ ] **A hunk says whether it can still grow up or down:** `canExpand` is of the whole diff,
  so an expansion at the first line of a file changes nothing. Hidden white space is in no
  request.
- [ ] **Unpushed tags:** `Status.unpushedTags` is always 0; finding them means asking the remote.
- [ ] **Credentials:** an askpass helper. git never asks on a terminal
  (`GIT_TERMINAL_PROMPT=0`), so a remote that needs a password works only through a credential
  helper or an SSH agent.
- [ ] **The About dialog's model:** release notes, the third-party notices, and what
  `Op.CheckForUpdates` found, which returns nothing.
- [ ] **A field of `gd_settings` turns git's system config off,** so that the tests and
  `shells/macos/smoke.sh` don't read that of the git they find, such as
  `credential.helper=osxkeychain` of Apple's git (`test/sandbox.zig`).
- [ ] **Windows.** The executors are written for it and have only run on macOS. Not run there:
  - the variables of `gitEnvironment` and the names `USERNAME`, `TEMP` and `TMP`
    (`src/exec/git.zig`), which are cross-compiled, and `git.exe`
  - the test through the C functions, which is skipped there
  - reordering, squashing and a cancelled clone: the steps of the rebase reach git through a
    shell function as its sequence editor
  - the empty tree: the diff of a file on a branch without a commit is against the tree
    `git hash-object -t tree /dev/null` names (`src/exec/changes.zig`)
  - the path of the patch file of picked lines and the quoting of its paths

### The macOS shell

- [ ] **The menu of the diff's text:** `DiffTextContextMenu` is not drawn, so nothing sends
  `diff.text.contextMenu`, `diff.copy` and `diff.expandWholeFile`. `diff.copy` takes no payload
  and nothing sets `CopyParams.text`, the core has no text for the menu's items, and the rows
  of a diff can't be selected.
- [ ] **The help of a withheld action, beyond a button.** An `ActionButton` that stands for an
  action, and a dialog's primary button whose `stands` is set, show the event's `why`; the
  conflicts dialog's continue button is the one so set. The other controls enabled from the
  event and a menu, which leaves out an item not offered, show no reason: none of their
  conditions names one.
- [ ] **A notice is shown by every view:** the menus, the popovers, `WelcomeConfigureGit`,
  `NoRepositoriesView`, `StartErrorView`, `ErrorDialog` and `AboutDialog` show none.
- [ ] **What the macOS shell can't do, so the core doesn't offer it.** The shell names no case
  of `can` ([ADR 0229](docs/adr/0229-what-is-the-cores-and-what-is-a-shells.md)). Each case
  needs its effect run, and then its name in the settings of `Bridge.swift`:
  - `checkForUpdates`, for `about.checkForUpdates`: a feed of GitDesk's releases and a signed
    release to check against, and `Updates.Check` run on them
  - `installCLI`, for `app.cli.install`: a command-line tool of GitDesk's, which doesn't exist,
    and `CLI.Install` to put it on the user's search path; nothing in the menu bar sends it
  - `notify`, for `notifications.grantPermission`: `Notifications.RequestPermission` run with
    the system's notifications, and the section of notifications drawn in the settings, from
    `FormDialogModel.sections`. GitDesk shows no notification yet
  - `chooseProgram`, for `repository.openWith`: the `chooser` of `External.Open`, a panel to
    pick the program a folder opens with, and an item that sends it
- [ ] **Help,** as the user decided: the keyboard shortcuts are shown in the app, and any other
  help is the repository on the web.
  - Help › Keyboard Shortcuts opens a view of the app that lists the actions with their keys.
    The core words the actions; the keys are the shell's, so how the view gets them is worked
    out with the view.
  - Help › GitDesk Help opens `https://github.com/brodo/GitDesk` in the browser, and Help ›
    Report an Issue its issues. The core holds the addresses and words the items, and the
    request of `help.open` carries the address: a shell holds no table of topics.
  - `HelpTopic` has these three and no `contactSupport` and no `logs`. The shell fails
    `help.open` as `Shell.Unsupported` until then.
- [ ] **The split layout pairs a removed line with the added one:** it shows the rows of the
  core one to one, a removed line left and an added one right.
- [ ] **The app is signed and has its icon in layers,** as macOS 26 draws glass: `GitDesk.app`
  has one flat image (`shells/macos/Icon.svg`), is not signed, and is built for the system it
  is built on. The UI script is part of the app in every build. `THIRD_PARTY_NOTICES.md` names
  nightwatch and nothing else `libgitdesk.a` holds: the Zig standard library and compiler-rt
  are not looked at. An app that ships git ships GPL-2.0 code: it needs git's license text and
  an offer of its source.
- [ ] **The Swift shell's layer is checked:** `test/layers_test.zig` checks the Zig files, and
  nothing checks that the shell only draws views and reports what the user does.

### The UI machine library (`uim/`)

- [ ] **Doc comments in the header.** The header is written from the Zig types, and Zig can't
  read a doc comment at compile time, so a struct and a field of the header have none.
- [ ] **The scheduler on Windows.** `uim.sim.Scheduled` runs where the library starts a fiber
  itself, on aarch64 and x86_64 of macOS and Linux. On Windows its tasks are fibers of
  Windows' own (`CreateFiber`, `SwitchToFiber`), which keep the stack bounds of the thread's
  block right at each change, as a second way to start and change a task behind what the
  scheduler has now. To try: the library's tests built for `x86_64-windows` and run under Wine
  on a Linux server (`tools/cloud-run.sh`), then on Windows itself, which no machine here runs.
  After the exploration has moved onto the scheduler
  ([ADR 0243](docs/adr/0243-the-simulation-runs-through-the-host-alone.md)).

## Library friction

Where the library's API got in the way of GitDesk's app core, its executors, its simulation and
the macOS shell. A case is open where no ADR decides it yet; where one does, it is not built.

- **An operation that runs in no window is held to the machine's error routes, whatever routes
  it has.** The checks take the machine's `errors` for every operation the start or an app action
  reaches, an operation that routes `.any` itself too, and refuse a view among them: GitDesk's
  machine has no error routes of its own, and every operation of a window takes those of a window
  after its own (`withWindowErrors` of `src/machine.zig`). The simulator counts each of those
  copies as a point of its own, about 80 more than the two routes of the machine would be: the
  exploration's test accepts the copies an operation misses, and holds each route reached by some
  operation (`windowRoute` of `test/simulation_test.zig`).
- **An app that saves at its quit has no action that quits while a call of the app runs.** The
  action that quits is taken whatever blocks only where its `do` is `.quit`; GitDesk's `app.quit`
  goes to `Op.SaveWindows` first, so it is kept out while the start loads the app's state, and the
  shell then ends the app at once. The simulator finds an action that quits by looking through
  every view, without a quota of its own: with none, `uim/src/sim.zig` exceeds the compiler's
  default of branches on GitDesk's machine, which `StartErrorView`'s `start.quit` avoids.

- **The header exports an enum's `text` and no other of its words.** `Area.help` words the help
  of a row of the sidebar, and the header has `gd_Area_text` but no `gd_Area_help`: a shell
  reads the help of a row from the machine's texts (`GD_TEXT_changes_help`,
  `GD_TEXT_history_help`, `GD_TEXT_stash_help`), picked by the area, as it picks the symbol.
