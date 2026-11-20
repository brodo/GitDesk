# GitDesk

GitDesk is a native desktop Git client for macOS, Windows and Linux, modelled on GitHub Desktop.
It is a client for plain git: it works with any remote git can reach, has no account and no
sign-in, and uses no hosting service's API
([ADR 0041](docs/adr/0041-gitdesk-is-a-client-for-plain-git.md)). All of its logic lives in
one Zig core with headless view models, reached through a small message-passing C ABI. Each
platform gets a thin native shell that only draws views and reports what the user does:

- macOS: Swift with AppKit
- Windows: C# with WinUI 3
- Linux: Vala with GTK

Issues come from [git-native-issuez](https://github.com/EuroZig/git-native-issuez), a Zig library.

## How it works

The UI is described by a **UI machine**: Zig data, [src/machine.zig](src/machine.zig), that
declares the views, the actions available in each, the operations they start, where results and
errors lead, and background tasks. The types of the values it describes are plain Zig types,
[src/types.zig](src/types.zig). A runtime runs that machine against GitDesk's app core, which
holds the model of repositories and builds requests, the steps of each operation, view models
and form validators. An operation is steps the app core orders, each asking for one effect: one
git command, one read such as the status, or one change of the saved state
([ADR 0060](docs/adr/0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
The app core is pure: git and the file system are executors injected into it, one per effect,
which run the `git` command line
([ADR 0042](docs/adr/0042-executors-run-the-git-command-line.md)), and platform effects such as
the clipboard or a folder picker are handed to the shell.

The runtime, the machine format, its checks, the simulator, the core thread and the C ABI form a
reusable library, [uim](uim/README.md). It has no git-specific names; GitDesk is its first user.

- [docs/architecture.md](docs/architecture.md): How GitDesk uses the library
- [uim/docs/architecture.md](uim/docs/architecture.md): The library's architecture
- [uim/docs/ui-machine-format.md](uim/docs/ui-machine-format.md): The machine format
- [docs/ux/ui-catalog.md](docs/ux/ui-catalog.md): GitHub Desktop's UI, the names GitDesk
  gives the parts it has, and the parts it leaves out
- [docs/ux/macos-conventions.md](docs/ux/macos-conventions.md): What Apple's guidelines say of
  the components the macOS shell draws, and what GitDesk does with each
- [docs/adr/](docs/adr/): The reasons behind the design, as architecture decision records

## State of the implementation

GitDesk runs on macOS: the onboarding, adding a local repository, its changed files, the diff
of a file, a commit and its undo, the history with the files and the diff of a commit,
branches, merging, rebasing and their conflicts, the stash, and fetch, pull and push. Its
core, a library with a C ABI that a shell links, is further along than the shell.

- **The UI machine** of GitDesk is complete for the UI the catalog names: 56 views, 69 operations,
  64 effects, 15 forms, two background tasks (`AutoFetch` and `ReadChanges`) and three sources:
  `Fetch.Due`, an interval that starts `AutoFetch`; `Folder.Watch`, the executors' watcher of
  the working tree open, which starts `ReadChanges` once for a change from outside, a start
  while it reads running it once more
  ([ADR 0198](docs/adr/0198-a-task-asked-for-while-it-runs-runs-once-more-where-it-says-so.md)); and
  `Clock.Minute`, which posts `minute` with the time as a working tree opens and each minute
  while it is open ([ADR 0157](docs/adr/0157-the-watcher-and-the-tick-are-sources.md),
  [ADR 0158](docs/adr/0158-a-source-posts-the-time-and-a-message-carries-none.md)). It
  compiles, so it
  passes the library's checks.
- **The uim library in Zig** is written and tested: the machine as Zig data and its checks at
  compile time, the runtime, the simulator, the host (the core thread with executors, shell
  effects, the runs of sources, each on a thread of its own, `uim.host.every` for an interval,
  and cancelling, and a quit that waits for the calls that run and says what it waits for) and
  the C ABI. `uim-gen` writes a C header with a struct for
  every value that crosses the ABI, a C enum for each kind of id, and typed inline functions
  that read and send each value as its struct; a shell keeps each event until it releases it
  ([ADR 0046](docs/adr/0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)).
  The host numbers each message, a message function returns its number, and each event names
  the message it answers, with who sent it and what it was about
  ([ADR 0199](docs/adr/0199-an-event-names-the-message-it-answers.md)).
  A tagged union crosses as a tag and a pointer per case, NULL but for the case the tag names
  ([ADR 0061](docs/adr/0061-a-tagged-union-crosses-the-c-abi-as-a-tag-and-a-pointer-per-case.md)),
  as GitDesk's diff area and the request to open something outside do.
  The app's words are in the core: the machine's texts and the text of an enum's or a union's
  case are constants of the header, and a view model carries the words with values in them
  ([ADR 0058](docs/adr/0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)).
  The library holds the envelope of a form, builds the store an app core keeps the values of
  its forms in, and the app core validates the fields
  ([ADR 0054](docs/adr/0054-the-library-builds-the-store-of-an-app-cores-forms.md)). The core
  works on the machine's Zig types from the app core
  to the executors; a value crosses the ABI as the C struct of its type
  ([ADR 0017](docs/adr/0017-how-a-value-crosses-the-c-abi.md),
  [ADR 0036](docs/adr/0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md)). A hook
  of an app core is called for one operation, view, list or form with the types of that one
  ([ADR 0039](docs/adr/0039-a-hook-is-called-with-the-types-of-its-case.md)), and a hook that
  only reads, such as `viewModel`, on a `*const` app core
  ([ADR 0062](docs/adr/0062-a-hook-that-only-reads-gets-a-const-app-core.md)); a call carries
  its request and the action behind it, as one of the actions that can reach its operation,
  and `step` is handed each effect that ended and may refuse its result; what it finds on the
  way it keeps on the call, which the runtime frees when the call ends
  ([ADR 0063](docs/adr/0063-a-call-keeps-a-value-of-the-app-cores-between-its-steps.md)). In
  `step` the call always has its request, and reads as the call the other hooks get
  ([ADR 0067](docs/adr/0067-the-call-of-a-step-has-its-request-and-reads-as-the-call-of-the-other-hooks.md)).
  The calls of one subject run one at a time, but for those of an operation that only reads
  it, which run beside the others
  ([ADR 0081](docs/adr/0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). Each effect
  a call asks for has its number in the call, which a result, a failure and a progress report
  name with the call's id: one of a step the call has left is refused as stale and dropped by the
  host, and the simulator sends such reports and counts each effect so reported as a point
  ([ADR 0161](docs/adr/0161-an-effect-asked-for-has-its-number-in-its-call.md)). `send` in Zig
  takes the payload of its action
  ([ADR 0047](docs/adr/0047-a-reducer-gets-its-request-and-an-action-has-the-types-of-its-case.md)),
  which has one payload type in the whole machine and reaches the app core in the case of its
  action ([ADR 0050](docs/adr/0050-an-action-has-one-payload-type-and-a-call-carries-it-with-its-action.md)).
  A machine has windows, each of a kind it names with its own views and calls, and the app's
  actions, which act in no window: the runtime, its log and the simulator, which sends to any
  window, holds its invariants per window and counts per kind a window opened, closed and
  reopened and a close that waited, run them, and so do the host and the C ABI, whose messages
  name their window by its id and whose shown event holds every window, the app's actions and
  the app's error; the header reads a window of an event and the views of a window
  ([ADR 0216](docs/adr/0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)).
  GitDesk's machine names no windows: its one window opens at the start, and the shell names it
  by the id the events give it.
- **GitDesk's Zig build** compiles the machine, writes `gitdesk.h`, and tests that the header
  agrees with the Zig types, and that the runtime, the C ABI and the simulator run the machine.
  A test reads every file of `src/` and of the library's `src/` and checks that it keeps to its
  layer: what it imports and how much IO it does
  ([ADR 0059](docs/adr/0059-a-test-checks-the-layers-from-the-source.md)).

- **The app core** in Zig is written (`src/app.zig`): the model of repositories, a request
  builder and the steps of every operation (`src/app/steps.zig`), a view model for every view
  and a validator for every form. It filters the changed files by a text and five options, and
  "include all" and the question before a commit go by what the filter hides
  ([ADR 0153](docs/adr/0153-the-app-core-filters-the-changed-files.md)). It holds the options of
  the next commit, which their menu's model words and marks and the commit form counts
  ([ADR 0171](docs/adr/0171-the-commit-options-are-a-menu-whose-model-says-what-is-on.md)). It
  words a commit's time, and when the repository was last fetched, by how long before the time
  the model keeps it was, which `minute` posts each minute
  ([ADR 0152](docs/adr/0152-a-time-is-worded-by-how-long-ago-it-was.md),
  [ADR 0158](docs/adr/0158-a-source-posts-the-time-and-a-message-carries-none.md)). The model
  of each main view of a repository carries the rows of the sidebar, its areas, the one shown
  selected and the changes with their count, and the stash while there is one; `area.select`
  goes to the area its payload names, and stays on the one shown, History only while no branch
  is shown
  ([ADR 0213](docs/adr/0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md)), and
  the local branches as a tree of folders split at each `/`, with their marks; `branch.show`
  shows a branch's history, read by its full ref, which offers its commits what leaves the current
  branch as it is, and `branch.checkoutSelected` checks out the branch of a row's menu or the one
  shown; and the remotes' branches, which the status lists, as a tree under each remote, marked
  by the remote's HEAD and by the local branch that tracks each, whose history
  `remoteBranch.show` shows, and whose checkout checks out the local branch that tracks it or
  makes one, in one `git switch --create --track`
  ([ADR 0215](docs/adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)),
  and the worktrees while the repository has more than one, whose row switches to its worktree
  and opens its menu, Switch to Worktree its first item
  ([ADR 0225](docs/adr/0225-the-sidebar-lists-the-worktrees.md));
  History and Compare to Branch go back to the history of the branch checked out
  ([ADR 0222](docs/adr/0222-an-operation-goes-back-to-the-history-of-the-branch-checked-out.md)).
  A row of the list of repositories has no menu, and a repository picked from it whose folder is
  gone asks whether to remove it from the list
  ([ADR 0223](docs/adr/0223-the-list-of-repositories-has-no-menu-of-its-rows.md)).
  The commit or the worktree a menu was opened on is in the params of the menu and of what it opens, which
  act on it whatever opened since
  ([ADR 0166](docs/adr/0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md)),
  and the conditions of its actions read what the app core answers of that commit or worktree,
  found by its index
  ([ADR 0196](docs/adr/0196-a-condition-reads-a-projection-of-the-model-that-takes-a-param.md)). A
  request holds everything its steps need
  ([ADR 0040](docs/adr/0040-an-open-request-names-its-target.md)). Journey tests drive it through
  the runtime without a host and state the steps of each call, and the simulator explores it
  against a fake git that answers each effect on every `zig build test`, from the prefixes that
  reached something new, with four seeds at once, and fails on a point of the machine no round
  of any seed reached that the test does not accept
  ([ADR 0180](docs/adr/0180-an-exploration-runs-several-seeds-at-once-and-a-point-any-of-them-reaches-is-reached.md)),
  and on a round that reaches a point the world's maker names as one no round can reach
  ([ADR 0205](docs/adr/0205-the-ways-of-a-route-are-tried-and-a-project-names-the-points-no-round-can-reach.md)).
  Random sessions run through `uim.Host` too, with the fake git as the executor of every effect
  on the host's threads, and check the same invariants in the orders the threads take; a
  violation prints the session's history, which replays to it
  ([ADR 0201](docs/adr/0201-a-random-session-runs-through-the-host-with-the-world-on-its-threads.md)).
  A session of a few hundred messages quits now and then, with calls in flight or none
  ([ADR 0202](docs/adr/0202-a-session-through-the-host-quits-now-and-then.md)).
  Random sequences of effects hold the fake against real git, and fail on a difference the test
  doesn't name
  ([ADR 0159](docs/adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)).
- **The executors** (`src/exec/`) run real git, one effect each:
  the app's saved state with its settings, the identity in git's global config, the status of
  a repository, the top of a working tree, a new repository with a `.gitignore` and a
  license, a clone, the settings of a repository (the remote's URL, the ignored files, its
  own identity), when a repository was last fetched, a file of the working tree, the diff of a
  file with
  its lines, expanded hunk by hunk, the pages of the history, the index, a commit of whole files and of
  picked lines, throwing changes away, whole or by the line, undoing a commit, fetch, pull and
  push with progress and cancelling, making,
  switching, renaming and deleting a branch, checking out a commit, merging, rebasing,
  cherry-picking, resetting to a commit, reverting a commit, comparing branches, reordering and
  squashing commits, a rebase, a reorder or a squash over changes that stashes them first and
  restores them after
  ([ADR 0210](docs/adr/0210-a-rebase-over-changes-offers-to-stash-them-first.md)), listing, adding and removing worktrees, stashing, restoring and dropping
  the stash, making and deleting a tag, and resolving, continuing and giving up the conflicts
  these leave. They run the source that watches the working tree that is open, with
  [nightwatch](https://github.com/neurocyte/nightwatch), and starts a read of a change made
  outside GitDesk, so it shows
  ([ADR 0136](docs/adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md),
  [ADR 0157](docs/adr/0157-the-watcher-and-the-tick-are-sources.md)).
  A status names why files are conflicted
  ([ADR 0071](docs/adr/0071-the-status-names-why-files-are-conflicted.md)) and what each side
  did to each, modified, added or deleted, by which the conflicts dialog words its choices
  ([ADR 0167](docs/adr/0167-the-status-says-what-each-side-did-to-a-conflicted-file.md)), and
  while something waits the files resolved, whose conflict git still holds, which the dialog
  lists under the conflicted ones and makes conflicted again on undo, a file resolved outside
  GitDesk too
  ([ADR 0173](docs/adr/0173-the-conflicts-dialog-lists-the-files-resolved-and-undoing-is-theirs.md));
  it names a `git am` that stopped as such, and says when a rebase stopped at an `edit` step, which is continued
  once no file git tracks is changed, over an untracked file
  ([ADR 0168](docs/adr/0168-patches-that-stop-are-named-as-such-and-a-rebase-stopped-to-edit-says-what-it-waits-for.md),
  [ADR 0185](docs/adr/0185-continuing-at-an-edit-stop-goes-on-over-an-untracked-file.md)).
  The conflicts dialog speaks of resolving only where a file was conflicted
  ([ADR 0188](docs/adr/0188-the-conflicts-dialog-speaks-of-resolving-only-where-a-file-was-conflicted.md)).
  A patch a `git am` stopped at that is not applied is said to be so, by its subject, and is
  skipped by an action of its own, not by continuing
  ([ADR 0177](docs/adr/0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md)), and
  so is a commit a rebase that applies patches stopped at
  ([ADR 0181](docs/adr/0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md)).
  A skip or a continue that goes past its step and stops at the next one has done what it was
  asked: no failure is shown, and the conflicts dialog stays with the next stop
  ([ADR 0187](docs/adr/0187-a-skip-or-a-continue-that-stops-at-the-next-step-has-succeeded.md)).
  While continuing is not offered, its button's help says why, by a reason of its condition
  that the app core words
  ([ADR 0178](docs/adr/0178-an-action-that-is-not-offered-says-why-by-a-reason-of-its-condition.md)).
  A failure whose cause lasts is an error of its own, which they find by what is there and
  the app core words with what ends it: git that can't be started, a repository whose folder
  is gone or holds none, another git's lock of the index, and a remote that can't be reached or
  refuses, which a fetch GitDesk starts by itself says once; a pull is a fetch and then a merge
  ([ADR 0165](docs/adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)).
  They are tested against real git in temporary repositories.
- **The core as a library** (`src/core.zig`) exports the `gd_*` functions. `zig build` writes
  `libgitdesk.a`, a dynamic library and `gitdesk.h`. Tests drive it from the first start to a
  commit through the host, and to the changes of a real repository through the C functions.

- **The macOS shell** (`shells/macos`) is a Swift package with AppKit views, drawn with Liquid
  Glass on macOS 26 and later
  ([ADR 0087](docs/adr/0087-the-macos-shell-is-drawn-with-liquid-glass-and-needs-macos-26.md)):
  the onboarding, the blank slate, shown while no repository is open, with a button that opens the
  list of the repositories kept, the changes view with the filter and its options and the file
  list, the diff as a
  virtualized list whose gutter includes and discards lines and hunks, and the commit form with
  its hints and amend mode, which it says it is in and can leave, and the menu of the options of
  the next commit by the commit button, whose button counts those on
  ([ADR 0171](docs/adr/0171-the-commit-options-are-a-menu-whose-model-says-what-is-on.md)), the
  history with its commits, which a drag reorders and squashes and the keys move: the arrows
  take the place of the commits a commit's menu moves, drawn as a drag's line under a hint with
  its buttons, Return moves them there and Escape ends the move
  ([ADR 0184](docs/adr/0184-commits-are-moved-by-the-keyboard-in-the-history-and-the-place-is-the-cores.md)),
  cloning a repository, the details, files and
  diff of a commit and the menus of a commit, of its files and of its diff's gutter, which is
  offered over the diff of one commit
  ([ADR 0190](docs/adr/0190-the-menu-of-a-commits-gutter-is-offered-over-the-diff-of-one-commit.md)), the stashed
  changes, the worktrees with switching, adding and removing, a comparison of branches with a
  merge from it, the settings with the editor and the terminal chosen among those installed
  ([ADR 0207](docs/adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md)), a
  confirmation's box that turns its prompt off, the settings of a repository, a file
  with its folder apart from its name, an author's initials, the dialogs
  (confirmations, forms, the pick of a branch, conflicts, errors), a window of three panes titled
  by the repository open: a sidebar of the repository's areas, Changes with the count of the
  changed files, History and Stashed Changes while there is a stash, which collapses in a narrow
  window and is hidden and shown by the toolbar's button, the View menu and ⌃⌘S, the list and
  the detail
  ([ADR 0213](docs/adr/0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md));
  under the areas the local branches as a tree of folders that open and close, with their marks,
  the default one and those not published among them
  ([ADR 0192](docs/adr/0192-the-list-of-branches-marks-the-default-branch-and-one-not-published.md)),
  where a click shows a branch's history, titled by it, a double click checks it out, a right
  click opens its menu, and Branch › Check Out ⇧⌘K checks out the branch shown
  ([ADR 0215](docs/adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md));
  under them the worktrees with their marks, where a double click or Switch to Worktree of a
  row's menu switches to one and the group's button adds one
  ([ADR 0225](docs/adr/0225-the-sidebar-lists-the-worktrees.md)); a
  toolbar of one section beside the sidebar's
  ([ADR 0219](docs/adr/0219-the-toolbar-has-one-section-beside-the-sidebars.md)), whose items
  give way to the system's overflow menu as the window narrows: the
  repository open, which opens the list of repositories, the diff settings and the remote's
  button with when the repository was last fetched and its menu
  ([ADR 0226](docs/adr/0226-the-repositorys-button-is-at-the-toolbars-trailing-edge.md)); the
  branch the changes are on named over them; a menu bar with the
  menus File, Edit, View, Repository, Branch, Window and Help and GitHub Desktop's shortcuts, with
  the Repository menu's items that copy the name and path of the repository open, open it in
  an editor, a terminal or the Finder, and give it an alias or remove its alias, the
  state of a blocking operation with its progress, and the calls that run beside the user,
  which can be cancelled. Every way to quit asks the core, which takes it on every view and
  waits for the calls that run, a command that writes the repository run to its end, while the
  shell says what it waits for
  ([ADR 0200](docs/adr/0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md)).
  One file
  bridges the core's callbacks to the main thread
  ([ADR 0045](docs/adr/0045-the-macos-shell-is-a-swift-package-with-one-bridge.md)). It tells
  the core when the app becomes active, so a change made elsewhere shows, and records a
  session to a file on request. It draws the main view and the toolbar from the main view's
  entry of every event, so under a dialog, a menu or a popover they show what the model says
  now: the list of changed files follows an option of the filter while its popover is open
  ([ADR 0169](docs/adr/0169-a-shown-event-carries-the-model-of-every-open-view.md)).

Not there yet:

- **The shells.** A view the macOS shell doesn't draw is a sheet that can only be closed; some
  actions have no control. The Windows and the
  Linux shell don't exist.

[TODO.md](TODO.md) lists everything that is known and not done, with the open questions, and
[docs/limits.md](docs/limits.md) the limits that are accepted as they are.

## Repository layout

- `docs/`: GitDesk's architecture, ADRs and the UI catalog
- `src/`: GitDesk's machine, its types and its app core; `src/core.zig` is the core as a
  library with the C ABI, and `src/exec/` its executors
- `shells/macos/`: The macOS shell, a Swift package
- `third_party/`: nightwatch, with a patch
  ([ADR 0155](docs/adr/0155-nightwatch-is-a-copy-in-the-repository-with-a-patch.md)), which
  `THIRD_PARTY_NOTICES.md` names with its license; the macOS app carries that file among its
  resources
- `tools/`: The replay of a recorded session
- `uim/`: The UI machine library, a Zig package with its own docs and tests
- `test/`: Tests of GitDesk's machine and header, the journeys through its app core, its
  simulation with a fake git, and the executors, the host and the C ABI against real git
- `build.zig`: Builds and tests GitDesk's Zig side

## Building and testing

It needs Zig 0.17.1, and `git` on the `PATH` for the tests that run it; without git they are
skipped. The tests give git a home of their own in a temporary folder, so they never read or
write your global git config.

```bash
zig build test
```

```bash
cd uim; zig build test
```

### Running the app on macOS

It needs macOS 26 or later and Xcode's Swift toolchain with the SDK of macOS 27. GitDesk runs
with git 2.36 or newer, and its start says so where the git it finds is older
([ADR 0162](docs/adr/0162-gitdesk-names-the-oldest-git-it-runs-with-and-checks-it-at-start.md)).
One command builds the core and the shell and runs GitDesk:

```bash
zig build run
```

`zig build shell` builds it without running it, as `shells/macos/.build/GitDesk.app`. To try it
without touching the state of an installed GitDesk or your global git config, give it a folder
for its state and a home of its own, where git keeps the global config:

```bash
mkdir -p /tmp/gitdesk/home
GITDESK_STATE_DIR=/tmp/gitdesk/state HOME=/tmp/gitdesk/home XDG_CONFIG_HOME=/tmp/gitdesk/home/.config \
  shells/macos/.build/GitDesk.app/Contents/MacOS/GitDesk
```

`zig build smoke` builds the app and runs `shells/macos/smoke.sh`, which runs 22 sessions of
the built app without a person, in a temporary folder: the onboarding, a repository, the filter
of its changes, a diff and a commit; an empty commit allowed in the menu of the commit options;
a diff side by side; the history; a `git am` stopped at a patch that is not applied, which is
skipped, and then at the next one, which is skipped too; the help of continuing withheld at a
rebase's `edit` stop;
a rebase that applies patches stopped at a commit not applied, which is skipped, and then at the
next one, which is skipped too;
the menus, the dialogs, a merge with a conflict, branches and a push that is cancelled; and
the remote's button and menu, a rebase from the Branch menu, a commit with its files, diff and
menu, its sha and tag copied from the menu of its diff's gutter, and the stash; what the menus
of a changed file, a branch, a commit and a committed file copy, the help of some controls and
of continuing a merge stopped on conflicts, ⌘T, ⇧⌘O and ⌘⌫ as keys the UI script posts, and
*Update from main* from the Branch menu and by its shortcut; a clone a hook holds, cancelled
from the overlay, and a move to the Trash the system refuses; and two
repositories more, the filter with a selection and a commit of a file it hides, and switching
between them from the list of repositories, which the toolbar's
repository button and the View menu open, the button naming the one open, with a PNG of each
step. It needs the display awake. A failure names the
line of `smoke.sh` and the folder of the run, and a failed session the command of its UI script
and why, with a PNG of the window.

When `GITDESK_RECORD` names a file, GitDesk records the session there, a line as each message
is done, so a session that crashes leaves every message but the last
([ADR 0080](docs/adr/0080-the-macos-shell-records-to-a-file-and-a-tool-replays-a-log-on-the-app-core.md),
[ADR 0160](docs/adr/0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)).
The log replays on the app core alone, without git, and the replay says where it ended, and
at which message it took another course than the session, if it did. A log recorded on
another build of the machine is refused:

```bash
zig build replay -- session.log
```

Other build steps:

- `zig build`: Writes the core for a shell to link: `zig-out/lib/libgitdesk.a`, the dynamic
  library beside it (`libgitdesk.dylib`, `libgitdesk.so` or `gitdesk.dll`) and
  `zig-out/include/gitdesk.h`
- `zig build header`: Writes `zig-out/include/gitdesk.h` alone
- `zig build bench`: Measures what the view models of the history, a commit's menu and the
  changes view cost with a long history or many changed files (`bench/view_models_bench.zig`);
  `-Doptimize=ReleaseFast` measures a release build

### Linking the core

A shell includes `gitdesk.h` and links one of the libraries. With a C compiler:

```bash
cc shell.c -Izig-out/include zig-out/lib/libgitdesk.a -o shell
```

```bash
cc shell.c -Izig-out/include -Lzig-out/lib -lgitdesk -Wl,-rpath,zig-out/lib -o shell
```

A shell creates the core with `gd_create`, whose `gd_settings` are all the core gets: the
folder of the app's state and the git program, both absolute paths, and in `gitEnvironment`
what git runs with, field by field: the search path, the home folder and the others, each from
a variable of the shell's environment (docs/architecture.md, section 6, has the table). The
core reads nothing of the process itself, and git gets only those variables and the ones
GitDesk sets. In `can` a shell names what it can do of what a shell may lack, cases of
`gd_ShellCan`: checking for updates, installing the command-line tool, the system's
notifications and a chooser of the program a folder opens with. The core offers no action that
needs a case the shell doesn't name
([ADR 0175](docs/adr/0175-a-shell-says-what-it-can-do-and-the-core-offers-nothing-it-cant.md)),
and the macOS shell names none. It names the folder `GITDESK_STATE_DIR` names, if it is set, else
`~/Library/Application Support/GitDesk`, and the first `git` on its `PATH`, else
`/usr/bin/git`. The callbacks come with `gd_start`; a message sent before it is dropped.
