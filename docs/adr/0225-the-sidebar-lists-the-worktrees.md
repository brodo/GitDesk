# The sidebar lists the worktrees

[ADR 0213](0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md) kept the
worktrees out of the sidebar: switching to one changes what the areas show, so a group of them
under the areas is "a sibling of what it contains". They are a list behind a button of the
toolbar, which [ADR 0209](0209-the-macos-shell-draws-the-lists-of-the-toolbar-as-popovers.md)
draws as a popover. Since then the sidebar has a group of branches under the areas
([ADR 0215](0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)),
where a click shows a branch's history and a double click checks it out: a group whose rows
change what the areas show is there already. A popover of worktrees needs a reading of Apple's
rule that nothing is shown over a popover, for its rows' menus, and a place for "New Worktree…".

`WorktreeListFoldout` lists the worktrees (`WorktreeItem`: its folder's name, its branch, the
current one, locked, missing), a click sends `worktree.select` (`Op.SwitchWorktree`, blocking), a
row's menu is `WorktreeContextMenu` (Remove…, Show in Finder), and `worktree.new.open` opens the
dialog of a new one.

## Decision

- **The sidebar has a group "Worktrees" under the branches,** one row per worktree of the
  repository open, in the status's order, shown while the repository has more than the one it
  was opened in. A row has the folder's name, its branch as a mark, and the marks locked and
  missing; the row of the worktree open has the checkmark the checked-out branch has. The macOS
  shell draws a row with the symbol of a tree (`tree`), which no other row of the sidebar has.
- **A double click switches to a worktree,** as it checks out a branch; so does Switch to
  Worktree, the first item of the row's menu. A single click selects nothing: a worktree has
  nothing to show but itself, and the sidebar's one selection is the area or the branch shown.
- **The worktree open is not switched to.** Switch to Worktree is withheld on its row, a
  condition read from the menu's worktree beside the one that withholds its removal
  (`worktreeIsOpen`, as `worktreeRemovable`), and `worktree.select` of it stays, as `area.select`
  of the area shown does. A worktree whose folder is missing is offered as any other.
- **The row's menu is `WorktreeContextMenu`,** opened for the row clicked, and the group's
  header has the button that adds one (`worktree.new.open`), as a group of the Finder's sidebar
  has its own.
- **The core owns the rows:** `Sidebar.worktrees` in the three main models, of `WorktreeItem`.
  `worktree.select` and `worktree.contextMenu` are global, as the branches' are.
- **The toolbar's worktree button, `WorktreeListFoldout` and its actions go,** and View › Show
  Worktrees List with them. No list is drawn as ADR 0209's popover then: the list of
  repositories stays a menu
  ([ADR 0223](0223-the-list-of-repositories-has-no-menu-of-its-rows.md)).

## Considered options

- **The worktrees as a popover** (ADR 0209). A second list beside the sidebar for what is a
  place in the repository, as a branch is.
- **A single click switches.** The sidebar would have two selections, the area and the
  worktree, and a click that blocks the window and replaces every row under it.
- **The group shown with one worktree.** A row that says where the user is and leads nowhere;
  the menu bar's Branch › Check Out in New Worktree… makes the first.
- **The worktrees over the areas, as a level of their own.** Every area would be a child of
  each, three levels deep.

## Consequences

- To undo: hard for the core's part, as ADR 0215's local tree: the models, the header and the
  machine's digest change. No log's format, no setting and no effect of a world changes.
- ADR 0213's bullet on what is not in the sidebar says the repositories alone, and ADR 0209
  that no list is drawn so.
- `docs/ux/macos-conventions.md` first: a group's header with a button, from Apple's pages.
- Built in two steps: the core with the foldout still there, then the shell's group, and the
  foldout, the button and the menu item gone.
