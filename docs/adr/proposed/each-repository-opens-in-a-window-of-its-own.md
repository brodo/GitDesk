# Each repository opens in a window of its own

GitDesk has one window. The machine (`src/machine.zig`) starts at `Op.LoadAppState`, which reads
the saved state and goes on to `App.Route`: `WelcomeConfigureGit` while the welcome is pending,
`NoRepositoriesView` while no repository is open, `ChangesView` otherwise
([ADR 0191](../0191-with-no-repository-open-the-blank-slate-shows.md)); a start that fails shows
`StartErrorView`. A row of `RepositoryListFoldout` sends `repository.select`, which runs
`Op.SwitchRepository` (`State.Open`, then `Git.Status`) and shows `ChangesView` in place of the
repository open. The saved state, `state.json` (`src/exec/store.zig`), names the repositories,
the current one, the worktree each has open in place of its own folder
([ADR 0115](../0115-a-worktree-is-the-working-tree-a-repository-has-open.md),
[ADR 0138](../0138-the-saved-state-names-the-working-tree-the-core-shows.md)), and the settings;
the executors read it once and write it whole after each change. `Store` holds an `Io.Mutex`
around each read and each change (`read`, `update`), so two effects of the state that run at once
each read the file and write it whole in turn; which comes first is the threads'.

Eight effects read or write it, `State.Read`, `State.Welcomed`, `State.Open`, `State.Forget`,
`State.Rename`, `State.ShowDiffs`, `State.Settings` and `State.PromptOff`, in eighteen
operations. Each has one subject, the one `t.Subject` the `subject` hook gives
(`src/app.zig`): `{globalConfig}` for `Op.LoadAppState` (which `reads`, and saves the working
tree it opens), `Op.CompleteWelcome` and `Op.SaveAppSettings`; the repository it acts on for
`Op.CreateRepository`, `Op.AddLocalRepository`, `Op.CloneRepository`, `Op.SwitchRepository`,
`Op.SwitchWorktree`, `Op.RemoveRepository`, `Op.SetRepositoryAlias`, `Op.RemoveAlias` and
`Op.SaveDiffSettings`, and for those that turn a confirmation off with `State.PromptOff`:
`Op.RemoveWorktree`, `Op.ForcePush`, `Op.DiscardChanges`, `Op.Commit`, `Op.UndoCommit`,
`Op.DiscardStash` and `Op.CheckoutCommit`. The runtime compares one subject with another for
equality (`sameSubject` in `uim/src/runtime.zig`): a call has one subject, held from its first
step to its end. Today the one slot keeps the blocking ones among these calls apart, and the
mutex the others. The live state, `t.State`
(`src/types.zig`), is `app`, `repo`, `selection`, `history`, `filter` and `settings`; the app
core (`src/app.zig`) keeps one repository's status, selection, filter, history and forms.

The sources are `Folder.Watch` (`when = .repositoryOpen`, a `t.Folder`, starts `ReadChanges`),
`Fetch.Due` (`when = .hasRemoteAndRemoteIdle`, an interval, starts `AutoFetch`) and
`Clock.Minute` (`when = .repositoryOpen`, posts `minute`). The global actions hold the app's
own (`app.settings.open`, which runs `Op.ListPrograms` and opens `AppSettingsDialog`;
`app.about.open`, `AboutDialog`; `app.quit`; `app.activated`, which the shell sends when the app
becomes active and runs `Op.RefreshStatus`) beside those of the repository open. The settings
and About are sheets on the one window.

The macOS shell (`shells/macos/Sources/GitDesk/`) has one window: `windowShouldClose` sends
`app.quit` and keeps the window until the core is done, and
`applicationShouldTerminateAfterLastWindowClosed` answers true (`main.swift`). The File menu has
New Repository… ⌘N, Add Local Repository… ⌘O and Clone Repository… ⇧⌘O (`Menus.swift`); the
Window menu has Minimize, Zoom and Bring All to Front. ADR 0213 titles the window by the
repository open and puts a sidebar of its areas at its full height.

What Apple's pages say:

- A primary window "presents the main navigation and content of an app"; "Avoid opening new
  windows as default behavior unless it makes sense for your app"; "Consider letting people view
  content in a new window using a command in a context menu or in the File menu"
  ([Windows](https://developer.apple.com/design/human-interface-guidelines/windows)). On a Mac
  "people typically run several apps at the same time" and switch between windows; the main
  window is the frontmost one, the key window the one that "accepts people's input", and there
  is one of each (same page).
- File: New Item "Creates a new document, file, or window"; Open; Open Recent; Close "Closes
  the current window or document", Option making it Close All; Close Tab. Window: Minimize, Zoom,
  Show Previous Tab, Show Next Tab, Move Tab to New Window, Merge All Windows, Bring All to Front,
  and the open windows, each by its name, "in alphabetical order". View: Show/Hide Tab Bar and
  Show All Tabs. "Provide a Window menu even if your app has only one window"; an item that can't
  act is disabled, not hidden
  ([The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)).
- Settings are a window, opened by the Settings item of the app menu with Command-Comma, a
  toolbar of panes, the title the pane shown, minimize and zoom dimmed, the last pane shown again;
  settings of a document go in the File menu
  ([Settings](https://developer.apple.com/design/human-interface-guidelines/settings)). The page
  doesn't say whether a change applies at once.
- AppKit: `NSWindow.tabbingMode` is `automatic` by default, which follows the user's preference
  for tabs ([tabbingMode](https://developer.apple.com/documentation/appkit/nswindow/tabbingmode-swift.property));
  `newWindowForTab(_:)` is called "when the user clicks the plus button in a tabbed window"
  ([newWindowForTab](https://developer.apple.com/documentation/appkit/nsresponder/newwindowfortab(_:)));
  `windowShouldClose(_:)` answers whether a close the user attempted goes on, and is not called
  when the app quits
  ([windowShouldClose](https://developer.apple.com/documentation/appkit/nswindowdelegate/windowshouldclose(_:)));
  `applicationShouldTerminateAfterLastWindowClosed(_:)` answering false keeps the app running
  ([NSApplicationDelegate](https://developer.apple.com/documentation/appkit/nsapplicationdelegate));
  a titled window `isRestorable` by default, and the system recreates it at the next launch
  ([isRestorable](https://developer.apple.com/documentation/appkit/nswindow/isrestorable)).

From memory: windows with one `tabbingIdentifier` tab together, AppKit adds the tab items of
the Window and View menus to an app whose windows can tab, and Close All calls a close on each
window; ⌘-click in the Finder's sidebar and in Safari opens in a new window or tab. GitHub
Desktop has one window (`docs/ux/ui-catalog.md`, section 2, `MainWindow`).

The user decided that GitDesk opens one window per repository and many windows at once, with one
core and one machine for the app. It is built on
[the library's windows](../0216-a-machine-has-windows-each-with-its-own-views-and-calls.md).

## Decision

- **A window of a repository is known by its repository.** The machine's kinds of window:
  `Repository`, whose params are `RepositoryWindow { repository: ?[]const u8 }`, the path of the
  repository, null for a window of none; `Settings`, without params; `About`, without params.
  One repository is open in one window at most: opening it again brings its window to the front.
  A window of no repository, the blank slate or the welcome, is one at most for the same reason.
- **A linked worktree opens in its repository's window,** by the worktree's button as now: it is
  the working tree the repository has open (ADR 0115), not a repository of its own. The window
  keeps its params when its worktree changes.
- **What is a window's and what is the app's.** A repository window's live state, its kind's
  `state`, is `repo`, `selection`, `history`, `filter` and `repositoryOpen`; the app's, the
  machine's `state`, is the welcome, the repositories kept and their aliases, the identity, the
  settings and what the shell can do. The app core keeps per window, by its id, the status, the
  selection, the filter, the commit options, amend mode, the history and the forms, and for the
  app the rest. A condition that reads a repository's fact reads `.window(…)`, one that reads the
  settings or the list `.state(…)`.
- **Opening a repository replaces the one in the window, unless a new window is asked for.** A
  row of the list of repositories sends `repository.select`, which `.reopen`s the window with
  the row's repository; a row of a repository open in another window brings that window to the
  front. The row's menu has Open in New Window (`repository.openInNewWindow`, `.open`), and so
  has ⌘-click on a row, which sends it. Creating, cloning and adding open the repository made in
  the window they were asked in. The list of repositories stays the toolbar's popover
  ([ADR 0209](../0209-the-macos-shell-draws-the-lists-of-the-toolbar-as-popovers.md)); its rows
  mark one open in another window.
- **A window begins where its repository is.** `Repository`'s `start` is `Window.Route`: the
  welcome while it is pending, the blank slate for a window of no repository, else the operation
  that reads the repository's status, saves it among the repositories and shows `ChangesView`.
  A repository that can't be read shows its error over the blank slate in its window.
- **The app's own actions are the app's, offered with no window:** `app.quit`, `app.about.open`
  (`.open(.About)`), `app.settings.open` (`.open(.Settings)`), `app.cli.install`, `help.open`,
  File › New Window (`window.new`, `.open(.Repository)` with no repository: the blank window,
  brought forward where it is open), and New Repository…, Add Local Repository… and Clone
  Repository…, which with no window open the blank window at their dialog (`.openAt`). In a
  repository window the last three are its own, and open their dialog over it.
- **Settings are a window.** `Settings`' `start` is `Op.ListPrograms`, then `AppSettingsView`, a
  main view with the form and the sections it has now, as the panes of its toolbar; the window is
  titled by the pane, and its minimize and zoom are dimmed. `AboutDialog` becomes `AboutView`,
  the main view of the `About` window. The repository's settings stay a sheet of its window.
- **The saved state names the windows.** `state.json` holds `windows`, the repositories open in
  windows at the last quit, the one in front last, in place of `current`. `app.quit` runs an
  operation of the app that saves them (`State.Windows`) and then quits, taken whatever is on top
  in any window and whatever blocks. The start's operation, `Op.LoadAppState`, goes on to
  `.openEach(.Repository)` with the windows saved, or with the window of no repository where none
  is saved or none of them opens. Where each window was and how large is the shell's.
- **The saved state takes turns of its own, the runtime's.** With a slot per window, calls of
  two windows ask for effects of the state at once. The machine names the saved state as a turn,
  `SavedState`, and each effect that reads or writes it, `State.Read`, `State.Welcomed`,
  `State.Open`, `State.Forget`, `State.Rename`, `State.ShowDiffs`, `State.Settings`,
  `State.PromptOff` and `State.Windows`, names that turn: the library's turn of an effect (the
  library's proposal). A step that asks for one waits until no step of the turn asked before it
  is in flight, and holds the turn while its effect runs and no longer. Each operation keeps its
  subject as it is, the repository it acts on or `{globalConfig}`, held for the whole call: a
  clone takes the state's turn for its `State.Open` alone, not while git clones, and a removal
  for its `State.PromptOff` and its `State.Forget`, each at its step. `Store` loses its mutex,
  and the executors hold no lock, as `docs/architecture.md` says: the order of the writes is the
  runtime's, which the simulator checks and a log records.
- **While a write waits for its turn, every window shows what the model holds.** The app
  core's model takes a change of the state where the step of its effect ends, as it does now:
  until then each window shows the list, the aliases and the settings as before the write, and
  the window whose call waits shows that call as it shows any call in flight, its `doing` worded
  by the step it waits to take. The file is read once, at the start, by `State.Read`, which takes
  the turn too: no read sees half a write.
- **Closing a window closes it, and the app stays.** `window.close`, the global action that
  closes, is sent by the window's close button and File › Close ⌘W; Close All is the system's,
  closing each. A close waits for the window's calls, which are told to stop as at a quit, and
  says so as a quit does. With no window, the app shows none, its menu bar offering the app's
  actions; `applicationShouldTerminateAfterLastWindowClosed` answers false. A platform whose
  apps end with their last window sends `app.quit` there (ADR 0200).
- **The sources are each repository's, but the clock.** `Folder.Watch` and `Fetch.Due` are of
  the `Repository` kind, on per window of a repository, and start `ReadChanges` and `AutoFetch`
  in it; two repositories fetch at once. `Clock.Minute` is the app's, on while a window of a
  repository is open, and posts `minute` for every window.
- **A window coming to the front reads its status again.** The shell sends `window.activated`
  to the window that becomes key, in place of `app.activated` at the app's activation
  ([ADR 0044](../0044-a-shell-asks-for-a-fresh-status-with-an-action.md)): coming back to the
  app makes its front window key, and the other windows have their watchers.
- **Removing a repository open in a window closes that window.** Removed from its own window,
  the window closes; removed from the list in another window, its window is brought to the front
  and the removal asks there. A repository open in no window is removed where it is asked.
- **Window tabs are the system's.** Every window of a repository has one `tabbingIdentifier`
  and the `automatic` tabbing mode, so they tab where the user prefers tabs; Settings and About
  don't tab. The tab bar's plus button (`newWindowForTab(_:)`) sends `window.new`, and the shell
  adds the window that answers it as a tab. Show Previous Tab, Show Next Tab, Move Tab to New
  Window, Merge All Windows, Show/Hide Tab Bar, Minimize, Zoom, Bring All to Front and the list
  of windows are AppKit's, none an action of the core, and take no key of their own.
- **The shell keeps the frames, as it keeps the dividers.** A repository window's place and size
  are kept in the user defaults under its repository's path, and a new window cascades from the
  front one; no window is restorable by the system, since the core opens the windows a session
  restores. The sidebar and dividers stay one per user
  ([ADR 0154](../0154-a-shell-remembers-where-the-user-left-its-dividers.md)).
- **A window's title is its repository's name** (ADR 0213), the Settings window's its pane's,
  About's the app's; the title of a window of no repository is a text of the core.

## Considered options

- **A core per window.** Refused by the user, for the reasons the library's proposal gives:
  one list of repositories, one set of settings, one saved state, one log, one quit.
- **One window, the repositories switched in it,** as now and as GitHub Desktop. Two
  repositories could not be seen side by side, nor fetch while the other is worked in.
- **Every opening in a new window.** The guidelines advise against new windows by default, and
  a click on a row of the list would pile windows up.
- **A worktree in a window of its own.** Two working trees of one repository side by side; but
  the repository's list, alias and settings are the repository's, and ADR 0115 makes a worktree
  the working tree its repository has open: two windows of one repository would share them.
- **The same repository in two windows.** Two models of one working tree, each with its own
  selection and form, writing one index: the subject keeps their commands apart, not what each
  shows.
- **Settings as a sheet,** as now. Apple's page makes them a window, and with no window open
  there would be nothing to put the sheet on.
- **Save the open windows at each open and close.** A close that runs an operation is a close
  that can be busy; what a session restores is what was open at the quit.
- **AppKit's window restoration.** It would restore windows the core didn't open, by params the
  shell would have to keep.
- **`app.activated` sent to every window.** Every repository's status read at each return to
  the app, where the watchers already report changes.
- **A removal leaves the window with the blank slate.** A window of a repository that no longer
  is in the list, when no other is asked for.
- **A lock in the store executor,** the `Io.Mutex` `Store` holds now. Which write comes first
  would be the threads', not the machine's: the simulator could not hold the order, a log would
  not say it, and "the executors hold no lock" would hold for every executor but one.
- **The saved state as a second subject of each call that writes it,** taken for the whole
  call. A clone would hold the state from its first step, and every other window could open no
  repository and save no setting until git had cloned; a commit with its prompt turned off would
  hold it while it commits.
- **The saved state as the one subject of those calls.** A call that writes the state also
  writes its repository, whose turn it would then not take: a removal and a commit of one
  repository could interleave.
- **Each write as an operation of its own, queued after the call.** Eighteen operations would
  each gain one; an operation's `then` follows success only, so a prompt turned off before a
  force push that fails would not be saved; the status read before `State.Open` and the save
  after it (ADR 0138) would be two calls, with another window's call between them; and the
  operation queued would need the state as its subject all the same.

## Consequences

- To undo: hard. It rests on the library's windows, changes `state.json` (`windows` in place of
  `current`, read by an older core as a state without a current repository), the C header (the
  window kinds, `window.new`, `window.close`, `window.activated`, `repository.openInNewWindow`,
  the settings' and About's views), the format of a log and GitDesk's world of the simulator.
  Put to the user with the library's proposal, built after it and after a yes.
- `src/machine.zig`: `windows` with `Repository`, `Settings` and `About`; `app` actions; the
  global `window.close` and `window.activated`; `Window.Route` in place of `App.Route`;
  `repository.select` to `.reopen`, `repository.openInNewWindow`; conditions of a repository
  read `.window(…)`; the sources of a kind; `AppSettingsView` and `AboutView`; the removal's
  route. `src/types.zig`: `RepositoryWindow`, the window's state type split from `State`, a mark
  of a row open elsewhere. `src/app.zig` and `src/app/`: the model per window, `windowState`,
  `opens`, `onOpenWindow` and `onCloseWindow`, the hooks with their window. `src/exec/store.zig`:
  `windows` and `State.Windows`, and `Store` without its mutex; the effects of the state name the
  turn `SavedState` in `src/machine.zig`. `src/texts.zig`: the new items and titles.
- Tests: `test/journey.zig` sends to a window; journeys open two repositories in two windows, run
  a blocking call in one while the other acts, fetch in both at once, open a repository open in
  another window and find that window in front, reopen a window with another repository, close
  one with a push running and find the push told to stop, remove a repository open in another
  window, quit with two windows and start with them again, and start with nothing saved; one
  window adds a repository while another saves the settings, the second write waiting at its
  step for the first and the file holding both;
  `test/host_git_test.zig` runs two repositories through the host at once; the fake git serves
  two repositories in one session; `test/gitdesk_world.zig` and `test/gitdesk_invariants.zig`
  hold per window that its views need its repository, and that no two windows show one
  repository. The simulation's points change by the windows; what of them `never` names and
  whether a budget grows is found by building and put to the user.
- `shells/macos/`: a window per window of the event, made and closed as the event lists them,
  each with its toolbar, sidebar and sheets; `Bridge.swift` sends to a window; the menu bar sends
  to the key window or the app; `windowShouldClose` sends `window.close`; the tabbing identifier,
  the frames kept, `window.new` from the plus button, a Settings window with panes and an About
  window. `UIScript.swift` gains a command that names the window the commands after it act in, by
  its title; `smoke.sh` opens a repository in a new window from a row's menu, finds two windows in
  the Window menu, closes one with ⌘W, closes the last and opens a window from the File menu,
  and quits with two windows and finds both at the next start.
- The ADRs this changes say so: ADR 0200 (closing a window closes it; the quit saves the
  windows; the quit is the app's), ADR 0191 (the blank slate is the window of no repository),
  ADR 0138 (the saved state names the windows), ADR 0119 (the settings are a window), ADR 0044
  (`window.activated`), ADR 0156 and ADR 0157 (the sources of a window), ADR 0154 (the frames),
  ADR 0209 (the row's mark and its menu's Open in New Window), ADR 0213 (the sidebar and the
  title are each window's; nothing else) and
  [ADR 0215](../0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)
  (the sections of branches, which folders are open and the branch shown are each window's;
  nothing else). The proposal on the menu of a repository's row changes nothing but that what
  it shows is a window's.
- `docs/architecture.md` sections 2, 4, 6 and 6.6, `docs/ux/ui-catalog.md` sections 2 and 9 and
  `docs/ux/macos-conventions.md` (a section on windows, from the pages above) say the windows.
  TODO.md lists this ADR as decided and not built, after the library's.
- The turn of the saved state is built with the library's turns of effects, before its
  windows: the effects of the state name it, and `Store` loses its mutex, on one window. A test
  against the executors runs two writes of the state from two calls of different repositories,
  through a host, and reads both in the file.
- Built after the library's steps, each step leaving the app working: the app core's model per
  window with the one window of today; the kinds, the sources and the app's actions in the
  machine, the shell still drawing one window; the saved windows; the shell's windows, tabs,
  Settings and About windows, menus, UI script and smoke test.
