# The list of repositories has no menu of its rows

`RepositoryListFoldout` lists the repositories; a click on a row sends `repository.select`, and
`repository.contextMenu` opens `RepositoryContextMenu` for a row: Edit Alias…, Remove Alias,
Show Worktrees List, and the global actions Copy Repository Name, Copy Repository Path, Show in
Finder, Open in Editor, Open in Terminal and Remove…, which act on the row there
(`src/machine.zig`). The macOS shell draws the list as a menu and has never drawn the row's
menu: a menu has no menu of its own. [ADR 0209](0209-the-macos-shell-draws-the-lists-of-the-toolbar-as-popovers.md)
draws the list as a popover so that a row's menu can open with its row in sight; a menu over a
popover is against Apple's "Don't show another view over a popover"
([Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers)), unless
that is read as not said of menus.

Every item of the row's menu is in the Repository menu for the repository open, but for Show
Worktrees List, which the View menu has. What only the row's menu does is act on a repository
that is not open: its alias, its folder, its removal. One case needs that: a repository whose
folder is gone can be picked from the list, fails to open, and can't be removed from it
(TODO.md, "The menu of a repository's row").

## Decision

- **A row of the list of repositories has no menu.** `repository.contextMenu` and
  `RepositoryContextMenu` leave the machine. The list switches to a repository and adds one;
  what is done to a repository is done to the one open, from the Repository menu.
- **The macOS shell draws the list as a menu,** as it does: ADR 0209 is not built for it.
- **A repository that can't be opened because its folder is gone asks whether to remove it from
  the list.** Where `Op.SwitchRepository` fails so, the machine goes to a dialog that names the
  folder and offers Remove and Cancel; Remove runs `Op.RemoveRepository` for it.
- **The dialog shows no error.** The error route from `Repository.Missing` to it is quiet
  ([ADR 0208](0208-an-error-route-says-that-its-error-is-not-shown-and-a-cancel-shows-none.md)):
  the dialog says what failed, and the event carries no error the shell would draw beside it.

## Considered options

- **The menu over a popover, by a reading of the guideline** (ADR 0209 and the proposal on what
  opens from a popover). A reading of Apple's words, and a second kind of list, for actions the
  menu bar has.
- **The repositories as the top level of the sidebar,** whose rows have menus.
  [ADR 0213](0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md) refused
  it as the larger change, and each repository gets a window of its own
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)).
- **No way to remove a repository that is gone.** A row that fails for good.
- **A repository that is gone removed without asking.** A folder on a disk that is not plugged
  in would lose its row.

## Consequences

- To undo: hard, as the machine loses a view and an action and gains a dialog and a route: the
  header and the digest change. No log's format beyond that, no setting and no effect change.
- ADR 0172's alias and ADR 0191's removal say the Repository menu alone; ADR 0209 says the list
  of worktrees alone, or nothing where the sidebar lists them.
- Open in New Window of ADR 0217 is its ⌘-click on a row; the item of the row's menu goes.
- Journeys: the list offers no menu; a repository whose folder is gone asks, is removed by
  Remove and kept by Cancel.
