# The macOS shell draws the lists of the toolbar as popovers

The machine has three lists a button of the toolbar opens: `RepositoryListFoldout`,
`WorktreeListFoldout` and `BranchListFoldout`, each a foldout with a model of its rows and an
action that asks for the menu of a row (`repository.contextMenu`, `worktree.contextMenu`,
`branch.contextMenu`). The macOS shell draws each as a menu of AppKit (`Menus.draws` in
`shells/macos/Sources/GitDesk/Menus.swift`), an item for a row, as ADR 0164 allows a shell to
([ADR 0164](0164-the-toolbar-names-the-repository-and-opens-the-list-of-repositories.md)).

A menu of AppKit shows no menu over itself. So a right click on a branch or a worktree closes
the list and opens the row's menu where the pointer is, with the row it belongs to gone from
the screen. Tried by hand, it reads as a menu of nothing. What else the menu costs is in
TODO.md:

- **A repository's row has no menu:** the shell draws no `RepositoryContextMenu`, so from the
  blank slate a repository whose folder is gone can be picked, and fails, but not removed
  ([ADR 0191](0191-with-no-repository-open-the-blank-slate-shows.md)).
- **Nothing drops on a branch:** a drag of commits can't end on an item of a menu, so the
  machine's drop on a branch, which picks the commits onto it (`DropTarget.branch`), is reached
  by no shell.
- **A worktree shows one mark,** where it is locked and its folder is missing too: an item of a
  menu has one place for it.
- **The list of repositories has no item that adds one,** though its view has the action
  (`addRepositoryMenu.open`).

The models hold what a list of rows needs already: `RepositoryListModel`, `WorktreeListModel`
with each worktree's folder, name, what it has checked out and its marks, and `BranchListModel`
with each branch's marks and the words of the button that merges
([ADR 0192](0192-the-list-of-branches-marks-the-default-branch-and-one-not-published.md)).

## Decision

- **The macOS shell draws the lists of the repositories and of the worktrees as popovers,** each
  under the button of the toolbar that stands for it, or under the blank slate's button for the
  list of repositories: a list of rows from the view's model, the row that is open marked. The
  list of branches is no list of the toolbar: its rows are in the sidebar, with their menu, their
  marks and the drop of commits on a row
  ([ADR 0215](0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)).
  A click on a row sends the view's action for it, a click outside or Escape sends `dismiss`, and
  the button sends its toggle, as now.
- **A right click on a row opens the row's menu beside the row,** and the list stays: the
  shell sends the list's `contextMenu` action, draws the menu the event has on top at the row,
  and keeps the popover open, drawn from its entry of the event
  ([ADR 0169](0169-a-shown-event-carries-the-model-of-every-open-view.md)). The row stays
  highlighted while its menu is open. Closing the menu without a choice sends its `dismiss`,
  and the list is on top again.
- **The shell draws `RepositoryContextMenu`,** from its model, as it draws the menu of a
  worktree.
- **A row shows all its marks:** a worktree its lock and its missing folder.
- **The list of repositories has a button that sends `addRepositoryMenu.open`,** and the shell
  draws the menu it leads to.
- **The keyboard works in a list:** the arrows move, Return picks the row as a click does, and
  typing goes to the row whose name starts with it.
- **The core is as it is.** No view, model, action or text changes for the two popovers; the C
  header is the same.
- **A row of the list of repositories opens it in this window or brings its window forward**
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)): a click shows the row's
  repository in the window, in place of the one it showed, or brings forward the window where
  it is open; the row's menu has Open in New Window, which ⌘-click on the row sends too; a row
  open in another window is marked.

## Considered options

- **As it is.** The menu of a row floats without its row, and the four gaps above stay.
- **A submenu on each row,** with the row's actions. The row and its menu are on screen
  together; but a row that has a submenu doesn't act on a click the way a plain item does, the
  submenu would be filled without the machine's menu view being asked for, and none of the
  other gaps closes.
- **The row's actions as alternate items,** shown while Option is held. Nothing on screen says
  so, and a right click still has nothing to open.
- **A sheet for each list.** A list one picks from in passing would take the whole window, and
  a drag from the history could not reach it.
- **A filter field in each list,** as GitHub Desktop has. The machine has no action that
  filters these lists and the models no filtered rows: it is a decision of the core's, for an
  ADR of its own, which a popover has the place for.

## Consequences

- To undo: the shell draws the two views as menus again, and its smoke test's sessions go
  back. Not hard: the C header, the format of a log, the settings a shell passes and the
  machine don't change.
- `shells/macos/Sources/GitDesk/`: the two popovers and their rows, the row's menu anchored
  at a row, `RepositoryContextMenu` among the menus drawn; `Menus.draws` loses the two foldouts.
  `Shell.swift` keeps a popover open under a menu that is on top, and closes it when its view
  leaves the event.
- `shells/macos/UIScript.swift` and `smoke.sh`: the sessions that pick a repository and a
  worktree, and that ask for a row's menu, drive the popovers; a session removes a repository
  whose folder is gone from the blank slate.
- `docs/architecture.md` and `docs/ux/ui-catalog.md` say how the macOS shell draws the lists.
  ADR 0164's bullet on a shell that draws the list as a menu stays true of a shell that does.
  TODO.md's entries "A row's menu of a list drawn as a menu", "The menu of a repository's row"
  (what is the shell's of it), "Worktrees and comparing branches", and the sentence on the
  list without an item that adds a repository go.
- The list of repositories is not drawn so: its rows have no menu, and it stays a menu
  ([ADR 0223](0223-the-list-of-repositories-has-no-menu-of-its-rows.md)). What this decides of
  it, the row's menu and the button that adds, holds for no list.
- The list of worktrees is a group of the sidebar
  ([ADR 0225](0225-the-sidebar-lists-the-worktrees.md)), so no list is drawn as a popover.
