# The toolbar names the repository, and opens the list of repositories

GitDesk keeps several repositories and shows one. The machine has the list of them,
`RepositoryListFoldout`, whose `repository.select` opens another, and the actions
`repositoryList.toggle` and `repositoryList.open` that show it. No model names the repository
that is open, and a shell has no control that sends either action: a user with two repositories
sees neither which one is open nor a way to the other.

- **The model of each main view names the repository:** `ChangesModel`, `HistoryModel` and
  `StashModel` have `repository`, the name the list gives the open one, its alias where it has
  one. It is beside `branch` and `worktree`, as the toolbar's other words are
  ([ADR 0096](0096-the-toolbar-is-worded-by-the-model-of-each-main-view.md)), and is there
  while a repository is open, whether the list holds one or several.
- **While none is open it is null,** as after the open one was removed and until another
  opens. The button shows its caption alone then, and opens the list as ever.
- **The toolbar has a button of the repository,** before the worktree's; the toolbar has no
  button of the branch
  ([ADR 0215](0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)). It
  shows the caption "Current Repository" and the name, and a click sends
  `repositoryList.toggle`. Its help says what it does, a text of the core as the help of the
  other buttons is
  ([ADR 0104](0104-the-toolbar-words-its-help-and-the-remotes-menu.md)).
- **The menu bar's View menu has "Show Repository List",** which sends `repositoryList.open`,
  worded by a text of the core. It is there while the event offers the action, so also where
  no toolbar is.
- **The list names each repository and marks the open one,** by `RepositoryListModel`: the
  name, the path, which tells two of one name apart, and `current`. A shell that draws the list
  as a menu draws an item for each. Adding a repository is the File menu's, and what is done to
  the open one the Repository menu's.
- **The button stands for the list while it is open,** as the worktree's does for its own: a
  shell that anchors the list anchors it there.

## Considered options

- **The shell names the repository,** by the path it was last told or by the list's model. The
  list's model comes only while the list is open, and the name may be an alias: a rule and a
  word the shell would hold.
- **The window's title names it, and the menu bar alone opens the list.** A title opens
  nothing, and a user looks for the repository where the branch is.
- **A submenu of the Repository menu lists the repositories.** The menu bar would need the
  list's model in every event, and the list would be in two places.
- **A model of the toolbar apart from the main views' models.** The toolbar is worded by the
  model of each main view; a second model for one more name is a second way.
- **A list of repositories always shown,** a column beside the changes. Another layout of the
  window, for a list a user opens now and then.
- **`repository` null while there is one repository,** and the button hidden then, as the
  worktree's is without a linked worktree. The button is also where a second repository is
  added from, and names what the window shows.
- **A symbol of the repository's kind on the button,** one with a remote and one without. The
  remote's button says so beside it.

## Consequences

- `ChangesModel`, `HistoryModel` and `StashModel` gain `repository`, and the texts
  `current_repository`, its help and `show_repository_list`. An invariant of the simulation
  holds the name against the list's name of the open repository, and holds it null exactly
  while none is open.
- The macOS shell draws the button `toolbar.repository` and the item of the View menu, and its
  smoke test opens the list by each, where it sends the action now.
- ADR 0096 names the repository among what the models carry, and `docs/ux/ui-catalog.md` and
  `docs/architecture.md` say what the button and the list show.
- The View menu's items for the lists of branches and of worktrees are not part of this: the
  toolbar's buttons open those.
