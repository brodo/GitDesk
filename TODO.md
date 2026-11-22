# To do

What is to be done, in the order it is done within each section. What is known and no task is
in [docs/gaps.md](docs/gaps.md), what a person checks by hand in
[docs/manual-checks.md](docs/manual-checks.md), and what is accepted as it is in
[docs/limits.md](docs/limits.md).

## Decided, not built

- [ ] **The branches in the sidebar** ([ADR 0215](docs/adr/index.md#0215)): a drop of commits
  on a local branch's row, which cherry-picks them; the macOS shell's section Remote Branches,
  its menu, its double click and its sessions of the smoke test.
- [ ] **The core asserts what must hold**
  ([ADR 0242](docs/adr/0242-the-core-asserts-what-must-hold-where-it-holds.md)), in steps, of
  which the app core's steps, requests and models, their measurement against the planted
  faults (`results/` on the branch `mutants`) and the library's runtime and host are built:
  3. the app that ships built `ReleaseSafe`, by `zig build` and `shells/macos/build.sh`, and
     what the shell does when the core ends;
  4. a simulation that names its session where an assertion fails.
- [ ] **The simulation runs through the host alone**
  ([ADR 0243](docs/adr/0243-the-simulation-runs-through-the-host-alone.md)), in the steps
  that follow its spike (`uim/test/hosted_exploration_spike_test.zig`). What is named `Spike`
  or `spike…` in `uim/src/sim.zig` is the spike's, and goes as each step builds its part:
  2. the points of a session through the host, a session that plays the shell for the effects
     the machine leaves to it, and its late reports. A session reaches the views, the failures
     it decides and what the probe tells. It is to count an action, a task started and a
     notification where the runtime tells its recorder what the message led to, an effect
     asked for and how it ended where its executor runs it, each so that the replay of its
     history counts the same, which counts no failure a session decides; a late report needs
     the effects the session answers as the shell;
  3. the exploration of sessions through the host on the scheduler, and GitDesk's simulation
     test on it, held to the one on one thread by its points, its time and the planted faults
     (`tools/mutants.sh` on the branch `mutants`). A prefix is a seed and a number of messages
     chosen (`Spike.at`, `Spike.then`): the session's generator, its features and the
     scheduler's generator change where the session comes to choose its next message. A place
     past the session's end names nothing, and a prefix of a prefix needs a list of seeds and
     numbers;
  4. `simulate`, `explore`, `replay` and `shrink` removed, and the tests that call them moved,
     and with them what the spike has of shortening (`Spike.left_out`, `Spike.apart`,
     `spikeReplay` with `fits`): a violation through the host is not made shorter.

## To fix

- [ ] **The menu of a remote's branch offers what takes a local branch.** While
  `RemoteBranchContextMenu` is open, the global `branch.rename.open`, `branch.delete.open` and
  `branch.new.open` take its `branch`, the remote's name of the branch, as a local branch's,
  and `branch.checkout` keeps its `remote` beside the payload's `branch`. The machine offers
  none of them there.
- [ ] **A clone cancelled in its `post-checkout` hook leaves the hook's process running:** the
  executor kills git, not the hook git waits for ([test/stop_git_test.zig](test/stop_git_test.zig)).
- [ ] **The main worktree picked through a symlink opens as another worktree:** its path as git
  names it can differ from the path of the list.
- [ ] **The folders open in the sidebar's tree are kept across launches,** with
  `autosaveExpandedItems` for each repository: the main views' models name the repository by
  its alias or the last part of its path, which is no key for it.
- [ ] **`GD_TEXT_show_stashed_changes` is a text of the core no view uses:** the View menu says
  Stashed Changes by `gd_Area_text`.
- [ ] **The build fails with a large diff not committed:** the `build.zig` of the copy of
  nightwatch reads `git diff --stat --patch HEAD` whole. A change to the copy is an ADR.
- [ ] **The smoke test's sessions that discard a line and remove a repository click the
  sheet's button,** as the session of a merge that stops does, now that the test runs only with
  the display awake; and a run leaves no folder `gitdesk-smoke-trash-*` in the user's Trash.
- [ ] **Fourteen lines of the app core can be wrong and nothing fails:** neither `zig build
  test-fast` nor the simulation notices the change named for each. Each wants a journey that
  fails on it, or an invariant, or an assertion (ADR 0242):
  - `src/app.zig`, the field `hide_whitespace: bool = false` of the shared settings: `true`.
  - `src/app.zig`, `failed`: `if (!from_dialog) app.created_branch.clear()` without the `!`.
  - `src/app.zig`, `takeStatus`: `failure.op == .@"Op.RefreshStatus"` as `!=`, before
    `app.notice.clear()`.
  - `src/app.zig`, `projectIn`: `ahead.pushed = true` as `false`.
  - `src/app/commit_list.zig`, `named`: `.pushed = false` as `true`.
  - `src/app/forms.zig`, `check`: `errors.source != null or errors.path != null` with `and`.
  - `src/app/lines.zig`, `endsWithoutNewline`: `removed.noNewline = false` as `true`.
  - `src/app/steps.zig`, `refusal`: `op == .@"Op.StashAndReorder"` as `!=`, in `stashes`.
  - `src/app/steps.zig`, `stepFailed`: `effect == .@"Git.Log"` as `!=`, beside
    `readsBranchAgain(op)`.
  - `src/app/steps.zig`, `shownRemote`: `!s.remote or !eql(s.branch, branch)` with `and`.
  - `src/app/steps.zig`, `recordOf`: `kept.status_read = true` as `false`.
  - `src/app/steps.zig`, `takeStatus`: `eql(shown, r.branch) and forms.contains(…)` with `or`,
    before `app.history.branch.set`.
  - `src/app/steps.zig`, `shows`: `selection.whole_file = true` as `false`.
  - `src/app/view_models.zig`, `historyTitle`: `s.commits.len != 0` as `==`.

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
- [ ] **A call that waited goes on after another has failed the session.** `beginWaiting` of
  `uim/src/runtime.zig` begins the next waiting call after one ended in `failed` or `finished`,
  where `stopCalls` returns: a later call's `then` can quit a session that failed, or start a
  task again. No test reaches it. To do: a test on a small machine that does, the return, and
  then the assertions on the status in `quit` and `beginTask` that it holds off.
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
