# The main window has a sidebar that navigates, and three panes

The machine has three main views of a repository: `ChangesView` (`ChangesModel`), `HistoryView`
(`HistoryModel`) and `StashView` (`StashModel`, which `requires` `hasStash`), in
`src/machine.zig`. Global actions move between them: `view.changes` (`notInChangesView`),
`view.history` (`notInHistoryView`) and `stash.show` (`hasStashAndNotInStashView`). Three more
main views show no repository: `WelcomeConfigureGit`, `NoRepositoriesView` and `StartErrorView`.

Each model of a repository's main view carries what the toolbar shows
([ADR 0096](0096-the-toolbar-is-worded-by-the-model-of-each-main-view.md)): `repository`,
`branch`, `worktree`, `remote` (a `RemoteButton`) and `updateFromDefault`, which
`src/app/view_models.zig` fills (`remoteButton`, `repositoryButton`, `worktreeButton`). The lists
behind the toolbar's buttons are foldouts: `RepositoryListFoldout` (`repositoryList.toggle`,
`repositoryList.open`), `WorktreeListFoldout` (`worktreeList.toggle`, `worktreeList.open`) and
`BranchListFoldout` (`branchList.toggle`, `branchList.open`); `RemoteActionMenu` is under the
remote's button, `DiffSettingsPopover` under the diff settings (`diffSettings.open`, offered by
`ChangesView` and `HistoryView` while a diff shows).

The macOS shell draws a window titled "GitDesk" (`Shell.init` in
`shells/macos/Sources/GitDesk/Shell.swift`, at least 800 points wide) with a unified `NSToolbar`
(`Toolbar.swift`): the tabs Changes and History (`ViewTabs`, two buttons that stay pressed), a
flexible space, then the repository (`RepositoryButton`), the worktree, the branch, the remote
(`RemoteControl`) and the diff settings, each an item with no `visibilityPriority`. Under it
`renderMain` puts one `Screen` that fills the window. `ChangesScreen`, `HistoryScreen` and
`StashScreen` are each a `SplitView` of two panes: a list on the left (the filter, the changed
files and the commit form; the comparison and the commits; the stash's files with Restore and
Discard) and the detail on the right (the diff; the commit's details, its files and the diff, a
`SplitView` of its own; the diff). The stash is reached by the button "Stashed Changes ›" over the
commit form (`changes.stash`), shown while `stash.show` is offered, and by View › Show Stashed
Changes ⌘3. The View menu (`MainMenu.make` in `Menus.swift`) has Changes ⌘1, History ⌘2, Show
Repository List ⌘T, Show Stashed Changes ⌘3 and View Conflicts; nothing in it opens the list of
branches or of worktrees. A menu entry sends its action through a closure, which can build a
payload as the sends of `Bridge.swift` do, and its identifier is its action's name. Each
`SplitView` keeps its dividers in the user defaults when a drag ends
([ADR 0154](0154-a-shell-remembers-where-the-user-left-its-dividers.md)).

So the toolbar does the navigating between the app's areas, and the leading pane is a list of
content. In a narrow window the items after the flexible space keep their widths and slide over
the list, and none gives way first (TODO.md, "The toolbar in a narrow window"); a tracking
separator was tried, and drew its line away from the divider, since the list is no sidebar of the
window's full height. The window's title is the app's name (TODO.md, "The window's title is the
app's name"). GitHub Desktop has the same layout: `SidebarTabs` with `ChangesTab` (with a count)
and `HistoryTab` over a resizable list, then the main pane (`docs/ux/ui-catalog.md`, section 2),
and "Stashed Changes ›" as a row button of the changes (section 5.1).

What Apple's pages say:

- A sidebar lets people "navigate between areas of your app or top-level collections of content"
  and shows, in general, no more than two levels; deeper data goes into "a content list between
  the sidebar items and detail view"
  ([Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars)).
- In macOS, people hide and show it by a button or by Show Sidebar and Hide Sidebar in the View
  menu; it is not hidden by default; an app may hide it by itself as the window gets smaller, as
  Mail does; nothing critical is at its bottom; its items take familiar symbols, in the accent
  color; sidebars "can float above content in the Liquid Glass layer" (same page).
- In a split view "the leading pane lists the top-level items or collections in an app, and the
  secondary and optional tertiary panes can present child collections and item details"; each
  pane that leads to the detail keeps its selection highlighted; panes have least and greatest
  sizes that keep the divider in sight; a hidden pane comes back by a toolbar button, a menu
  command and a shortcut; the divider is the thin one
  ([Split views](https://developer.apple.com/design/human-interface-guidelines/split-views)).
- The toolbar's leading edge has the controls that "show or hide a sidebar", then the title; the
  center the common controls, which go to the system's overflow menu as the window shrinks; the
  trailing edge what must stay, visible at all sizes. An app says which items give way. "Don't
  title windows with your app name"; a title that is redundant can be left empty. Every item is
  also a command of the menu bar
  ([Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)).
- The View menu's standard items include Show/Hide Sidebar, whose title says the present state
  ([The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)).
  The standard shortcuts give Command-T to the Fonts window and Option-Command-T to showing or
  hiding a toolbar, and list no key for the sidebar
  ([Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)).
- AppKit: `NSSplitViewItem(sidebarWithViewController:)` and
  `NSSplitViewItem(contentListWithViewController:)`; `allowsFullHeightLayout`, true by default
  for a sidebar, lays it out at the window's full height; `NSSplitViewController.toggleSidebar(_:)`
  collapses or expands the first sidebar; `NSTrackingSeparatorToolbarItem(identifier:splitView:
  dividerIndex:)` keeps toolbar items "above the content" on either side of a divider, and the
  standard identifiers `.toggleSidebar` and `.sidebarTrackingSeparator` are configured by AppKit
  ([NSSplitViewItem](https://developer.apple.com/documentation/appkit/nssplitviewitem),
  [NSSplitViewController](https://developer.apple.com/documentation/appkit/nssplitviewcontroller),
  [NSTrackingSeparatorToolbarItem](https://developer.apple.com/documentation/appkit/nstrackingseparatortoolbaritem),
  [NSToolbarItem.Identifier](https://developer.apple.com/documentation/appkit/nstoolbaritem/identifier)).
  `NSWindow.subtitle` is a second line of the title.

From memory: Mail's window is a sidebar of mailboxes, the list of messages and the message; its
sidebar shows a count beside a mailbox; Finder and Mail hide the sidebar with ⌃⌘S.

## Decision

- **The sidebar lists the areas of the repository open, one level, no groups:** Changes, History
  and Stashed Changes. Changes and History are always there while a repository is open; Stashed
  Changes is there while the current branch has a stash (`repo.hasStash`), as GitHub Desktop's
  button is. The row of the main view shown is selected. Changes has a badge, the count of the
  changed files; the others have none.
- **The repositories are not in the sidebar.** They change what the whole window shows, the
  areas included; under the areas they would be a third level, over them every area would be
  a child of each. Their list stays the toolbar's, a menu
  ([ADR 0223](0223-the-list-of-repositories-has-no-menu-of-its-rows.md)). The worktrees are a
  group of the sidebar under the branches, where a double click switches to one
  ([ADR 0225](0225-the-sidebar-lists-the-worktrees.md)). The
  branches are in the sidebar, in sections of their own under the areas, where selecting one
  shows its history and checking one out is an act of its own
  ([ADR 0215](0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)).
- **The core owns the rows, in the model of each main view of a repository.** As the toolbar is
  (ADR 0096), `ChangesModel`, `HistoryModel` and `StashModel` gain `sidebar: Sidebar`, which one
  function of `src/app/view_models.zig` fills for the three:

  ```zig
  /// An area of the repository open, a row of the sidebar. Its title is `text`.
  pub const Area = enum { changes, history, stash };

  pub const AreaItem = struct {
      area: Area,
      /// The main view shown is this area's.
      selected: bool,
      /// The count beside the title, in words: "12" changed files; null for none.
      badge: ?[]const u8 = null,
  };

  /// The rows of the sidebar, in order; an area that is not listed has no row.
  pub const Sidebar = struct { areas: []const AreaItem };
  ```

  `Area.text` words each row ("Changes", "History", "Stashed Changes") and `Area.help` its help
  (`texts.changes_help`, `history_help`, and one for the stash), so the header has
  `gd_Area_text` as it has `gd_Layout_text`, and the help as the texts `GD_TEXT_changes_help`,
  `GD_TEXT_history_help` and `GD_TEXT_stash_help`: the header exports an enum's `text` and no
  other function of it (TODO.md, "Library friction"). The shell picks a symbol by the
  area, as it picks the remote's by `RemoteAction`. Nothing of it is in `uim/`: the areas are
  GitDesk's, and a model per main view is what the library has.
- **One action goes to an area: `area.select`,** global, offered while a repository is open
  (`repositoryOpen`), with the payload `AreaChoice { area: Area }`, as `worktree.select` names its
  row. The sidebar's rows and the View menu's entries both send it. It goes to `Area.Route`:
  `stay` where the area is the one shown, else the area's view. `StashView` keeps its `requires`,
  so an `area.select` of the stash sent once the stash is gone shows `ChangesView`.
  `view.changes`, `view.history` and `stash.show` leave the machine, and with them their
  conditions `notInChangesView`, `notInHistoryView` and `hasStashAndNotInStashView`.
- **The window is an `NSSplitViewController` of three items:** a sidebar item at the window's
  full height (`allowsFullHeightLayout`), a content list item, and the detail. A `Screen` of a
  repository gives two views, its list and its detail, and the controller puts them in the second
  and the third item when the main view changes: the left pane of `ChangesScreen`,
  `HistoryScreen` and `StashScreen` is the list, their right pane the detail. History's detail
  keeps its own split of the files and the diff. The button "Stashed Changes ›" over the commit
  form goes: the sidebar's row is the way to the stash.
- **A main view of no repository has no sidebar and no panes:** the onboarding, the blank slate
  and a start that failed fill the window, the toolbar shows none of its items, and Show Sidebar
  is disabled. A main view of a repository whose model has no `sidebar` is not drawn with one
  either.
- **Widths, the shell's choice, as the pages give none:** the sidebar at least 180 points, at
  most 280, 200 to begin with; the list at least 260 (240 in the history), at most 480; the
  detail at least 360 (520 in the history, for its files and diff). The window keeps its least
  width of 800: below the width of the three, the sidebar collapses, as Mail's does, and comes
  back as the window widens unless the user hid it. The shell collapses it: asked for a frame
  narrower than its panes' least widths, AppKit kept the window at their sum (801 points, 941 in
  the history) with the sidebar shown. The shell sets the widths the panes begin with after the
  first layout, where AppKit begins with the least.
- **Hiding the sidebar is the shell's, as the dividers are.** The toolbar's `.toggleSidebar`
  item, View › Show Sidebar / Hide Sidebar, worded by its state, and ⌃⌘S, the key of the
  system's own apps, all send `toggleSidebar(_:)`; none is an action of the core. Whether it is
  hidden and the widths of the three panes are kept in the user defaults when the user changes
  them, and neither kept nor read while a UI script drives the app (ADR 0154). The list's width
  is one for the three areas.
- **The toolbar has the sidebar's section and one more**
  ([ADR 0219](0219-the-toolbar-has-one-section-beside-the-sidebars.md)). Over the sidebar:
  `.toggleSidebar`, then `.sidebarTrackingSeparator`. Over the list and the detail: a flexible
  space, the repository, the diff settings, then the remote's button, the primary action, which
  stays at every width
  ([ADR 0226](0226-the-repositorys-button-is-at-the-toolbars-trailing-edge.md)); once an item has
  given way, the system's overflow button is at the trailing edge, after it. The tabs, the
  branch's button (ADR 0215) and the worktree's button
  ([ADR 0225](0225-the-sidebar-lists-the-worktrees.md)) leave the toolbar. As the window narrows
  the diff settings give way first, then the repository (`visibilityPriority` high), into the
  system's overflow menu.
- **The window's title is the repository open,** by `repository` of the main view's model; the
  window of no repository is titled "No Repository", a text of the core
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)). The toolbar doesn't show
  it (`titleVisibility` hidden), since the
  repository's button names it; the Window menu, Mission Control and the accessibility read it.
- **Every item of the toolbar is a command of the menu bar.** The View menu is: Show/Hide
  Sidebar; Changes ⌘1, History ⌘2, Stashed Changes ⌘3, each sending `area.select` with its area;
  Show Repository List; the branches and the worktrees have no entry, as they are rows of the
  sidebar (ADR 0215, ADR 0225); Diff Settings…
  (`diffSettings.open`); View
  Conflicts. Whether an action is offered doesn't depend on its payload, so an entry of an area
  is enabled while `area.select` is offered and the model's `sidebar` lists its area: Stashed
  Changes only while there is a stash. The entry of the area shown stays enabled and stays on
  it, as its row does. The remote's button has Repository › Push, Pull and Fetch.
- **Each repository has a window of its own,** and each window its sidebar, its panes and its
  toolbar (ADR 0217). The toolbar's repository button opens the list of repositories, where a
  click on a row shows that repository in this window, in place of the one it showed.

## Considered options

- **The tabs where they are, the list as it is.** The toolbar keeps navigating, the window keeps
  two panes, and the narrow window and the title stay as TODO.md says.
- **The sidebar beside the tabs:** a sidebar of the branches or the worktrees, the tabs kept in
  the toolbar. Two ways to move between areas, and the sidebar would hold actions.
- **A section of branches, a click checking one out.** A click on a row of a sidebar goes
  somewhere; here it would run git, ask to stash and fail at times. A click that shows the
  branch's history and checks out nothing is what ADR 0215 decided.
- **A section of worktrees, a click switching to one.** Switching changes the areas themselves;
  as a group over them it is a level above, as a group under them a sibling of what it contains.
- **The repositories as the sidebar's top level, the areas under the one open,** as Mail's
  accounts have mailboxes. Two levels the guidelines allow; but every main view's model would
  carry the list of repositories, the areas would move down as repositories are added, and the
  list of repositories, its menu and its button that adds would leave ADR 0209's popover for a
  sidebar of their own. It is the larger change for a choice made once in a while; it can follow
  in an ADR of its own.
- **The shell lists the rows itself,** the three areas fixed. Which rows exist would be the
  shell's, and it couldn't tell whether there is a stash, since `area.select` is offered whatever
  area it names; and the count of the changed files is in no model of the history or the stash.
- **Four actions: `area.select` for the rows, and `view.changes`, `view.history` and
  `stash.show` kept for the View menu and its keys.** Two ways to say the same thing: a journey,
  a log and a shell would have two names for going to one area, and the menu's entries would be
  enabled by conditions the rows don't read.
- **Three actions, the rows sending the View menu's,** the shell mapping an area to one of them.
  A table of the shell's, and a row whose action is withheld while it is selected; one action
  whose payload names the row is how the machine's other lists are picked from.
- **A model of the window beside the stack, in `uim`,** filled once for every event, for the
  sidebar and the toolbar alike. It would change the event of the library and every shell's
  reading of it, which ADR 0096 refused for the toolbar; the three models carry it as they carry
  the toolbar.
- **The hidden sidebar and the widths in the core's settings.** They are a layout of one shell,
  in its points, as ADR 0154 says of the dividers.
- **`NSSplitView`'s autosave name.** ADR 0154 refused it: it keeps what a resize and a collapse
  do, not what the user chose.
- **The repository's button over the sidebar,** under the toggle. Over the sidebar is the
  toggle's place, which can't be customized; and the button would leave with a hidden sidebar.
- **The branch as the window's subtitle.** The sidebar marks the current branch's row (ADR 0215),
  and a subtitle is a second line the toolbar's items would share their height with.
- **The window's title shown in the toolbar,** beside the repository's button. It would say the
  same name twice.

## Consequences

- To undo: hard for the core's part. The three models gain `sidebar`, and the machine gains
  `area.select`, `Area.Route`, its conditions and the texts of the View menu, and loses
  `view.changes`, `view.history` and `stash.show` with their conditions: the C header grows
  (`gd_Area`, `gd_AreaItem`, `gd_Sidebar`, `gd_AreaChoice`, the action, the texts) and loses
  `GD_ACTION_view_changes`, `GD_ACTION_view_history`, `GD_ACTION_stash_show` and their
  `gd_send_` functions, and the machine's digest changes, so a log recorded before replays no
  more, nor one recorded after once it is undone. No settings a shell passes, no saved state and
  no effect any world of the simulator implements change. The shell's part, undone alone, is not
  hard: the window goes back to one screen under the toolbar.
- `src/types.zig`: `Area` with `text` and `help`, `AreaItem`, `Sidebar`, `AreaChoice`, and the
  field `sidebar` of `ChangesModel`, `HistoryModel` and `StashModel`. `src/machine.zig`:
  `area.select` among the global actions, `Area.Route`, and the conditions it reads (the payload
  and the view); `view.changes`, `view.history`, `stash.show`, `notInChangesView`,
  `notInHistoryView` and `hasStashAndNotInStashView` go. `src/texts.zig`: the help of the
  stash's row, `show_worktrees_list` and the item of the diff settings; the
  comments that name the tabs' actions and `stash.show` name `area.select`.
  `src/app/view_models.zig`: one function that fills the sidebar for the three models, the badge
  from the count of the changed files.
- The journeys: the sidebar of each area lists Changes and History, and Stashed Changes while a
  stash is there and not after it is restored; the row of the view shown is selected;
  `area.select` goes to each area and stays on the one shown, and one of the stash with no stash
  shows the changes; the badge counts the changed files, and is null without one. Every send of
  `view.changes`, `view.history` and `stash.show` in `test/journey_*.zig` and
  `test/host_git_test.zig` sends `area.select` with its area; the lists of actions in
  `test/journey_start.zig` name `area.select`; where a journey checks that `stash.show` is not
  offered, it checks that the sidebar has no row of the stash. `test/abi_test.zig` reads the new
  types. The simulation's points change by the actions and the route.
- `shells/macos/Sources/GitDesk/`: `Shell.swift` makes the window's content an
  `NSSplitViewController` of three items, puts a screen's list and detail in the second and the
  third, and sets the window's title; `Screen` gives a list and a detail, and the three screens
  of a repository give up their outer `SplitView`; a new sidebar view, an `NSOutlineView` in the
  sidebar style, draws the rows of `sidebar` and sends `area.select`; `Toolbar.swift` loses
  `ViewTabs` and gains the toggle, the sidebar's tracking separator and the priorities;
  `ChangesScreen.swift` loses the stash's button. `Menus.swift` has the View menu above: its
  entries Changes, History and Stashed Changes keep ⌘1, ⌘2 and ⌘3, and each sends `area.select`
  with `AreaChoice` from its closure; since an entry's identifier is its action's name, the three
  add their area to it (`menubar.area.select.changes`), and they are enabled by the rows of the
  model's `sidebar`. What the sidebar relies on of AppKit, its full height under the unified
  toolbar, the separator lining up with the sidebar's divider, and the collapse on a narrow window, is
  tried first in the shell, and the build stops and reports where it fails.
- `shells/macos/smoke.sh` and `UIScript.swift`: the clicks on `tab.changes` and `tab.history`,
  and `help tab.changes` and `help tab.history`, become clicks on the rows `sidebar.changes`,
  `sidebar.history` and `sidebar.stash` and help of them (the UI script gains a command that
  selects a row of a table by its id, where a posted click doesn't); `menubar menubar.view.changes`
  becomes `menubar menubar.area.select.changes`; the session of the stash reaches it by its row
  too, and reads the badge of Changes; one session hides and shows the sidebar from the View menu
  and opens the list of worktrees from it. The window's snapshots are looked at,
  and shown to the user, in a wide window and in one of 800 points, before the shell's part is
  merged.
- `docs/ux/macos-conventions.md` first gains what this relies on, from the pages above: the
  sidebar's symbols and color, its collapse with a narrow window, the View menu's Show/Hide
  Sidebar, the standard keys (Command-T is the Fonts window); then its "GitDesk:" lines say the
  three panes and the toolbar over them. `docs/ux/ui-catalog.md` section 2 says the macOS shell's
  window; sections 5 and 5.2 lose `stash.show` and the stash's button; section 9 says the View
  menu with `area.select`, and its example of a condition that reads the view names
  `area.select`'s route instead of `notInHistoryView`. `docs/architecture.md` says the sidebar's
  model, and its example of a condition that reads a flag beside the view takes one the machine
  has in place of `stash.show`'s.
- The accepted ADRs this changes say so: ADR 0087's first bullet (the toolbar holds no tabs; the
  sidebar is a pane of navigation, and its refused "sidebar of the split view" is the list,
  which stays content without glass); ADR 0096's first sentence (the toolbar has no tabs, and
  the models carry the sidebar too); ADR 0154 (the window's three panes and the hidden sidebar
  are kept as the dividers are). ADR 0209's popovers of the repositories and the worktrees are as
  it decided; the list of branches is the sidebar's (ADR 0215).
- TODO.md: "The toolbar in a narrow window", "The window's title is the app's name", and the item
  on `branchList.open` and `worktreeList.open` go; the count of what a control or a key reaches
  changes.
- Built in two steps, each leaving the app working: first the core, with the shell drawing its
  tabs, the stash's button and its View menu by `area.select`; then the shell's window, toolbar, View menu, smoke
  test and docs.
