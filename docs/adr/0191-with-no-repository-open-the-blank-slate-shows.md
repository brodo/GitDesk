# With no repository open, the blank slate shows

`App.Route` (`src/machine.zig`) follows the start, the welcome and a removal: it shows
`WelcomeConfigureGit` while the welcome is pending, `NoRepositoriesView` while the list of
repositories is empty (`noRepositories`, reading `app.hasRepositories`), and `ChangesView`
otherwise. A list that holds repositories none of which opens, as after the open one is removed
and the others' folders are gone, or at a start where none of the saved ones opens
([ADR 0138](0138-the-saved-state-names-the-working-tree-the-core-shows.md)), leads to
`ChangesView` with no repository open: no changes, a toolbar whose repository button has its
caption alone, and the actions of a repository absent (`test/journey_start.zig`, "a removal after
which no repository opens saves none as current").

`NoRepositoriesView` is no global view: the menu bar's global actions are not offered on it. The
list of repositories is `RepositoryListFoldout`, a foldout opened by the global actions
`repositoryList.toggle` and `repositoryList.open`; it is global, and so is the menu of its row,
`RepositoryContextMenu`, whose global `repository.remove.open` removes the row's repository.
Five more global actions act on the row there, as their requests take the view's `repository`
before the one open (`src/app/requests.zig`): `repository.copyName`, `repository.copyPath`,
`repository.openInEditor`, `repository.showInFinder` and `repository.openInTerminal`.

- **The blank slate shows while no repository is open,** as it does at a start with none:
  `App.Route`'s case is `noRepositoryOpen`, reading `app.repositoryOpen`, which the app core sets
  where a working tree is open. The condition `noRepositories` goes.
- **It offers the list of the repositories kept,** so that one whose folder is gone can be
  removed from it: `NoRepositoriesView` has the action `repositoryList.open`, to
  `RepositoryListFoldout`, `.when = .hasRepositories`, a condition reading `app.hasRepositories`.
  The blank slate stays a view that is not global; the foldout opens over it, as over any main
  view. Its row's menu removes a repository through `Prompt.RemoveRepository`, whose operation
  ends in `App.Route`: the blank slate again, or the changes of a repository that opens. A row
  whose folder is back opens through `repository.select`.
- **Over the blank slate, the global actions of the repository open are not offered.** The list
  and its row's menu are global views, and offer the menu bar's actions while they are over the
  blank slate: those that act on the repository open hold only while one is open, their
  conditions reading `app.repositoryOpen`. The app's own (the settings, About, Quit, creating,
  cloning and adding a repository, the list itself, the help) and `repository.remove.open`, which
  in the row's menu acts on the row, stay as they are.
- **It is the blank slate as it is otherwise,** `NoRepositoriesView` with its model `ViewModel`:
  creating, cloning and adding a repository, the settings, About and Quit.
- **The repositories kept stay in the saved state,** as they do now: one whose folder is back
  opens at the next start.
- **The blank slate is the window of no repository**
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)): one at most, titled "No
  Repository", which File › New Window opens or brings forward, and which a start opens where
  no window saved opens.

## Considered options

- **Keep the changes view with none open.** It shows a view of a repository that isn't there, under
  a toolbar with no repository.
- **A view of its own,** listing the repositories kept whose folders are gone, each to remove or to
  look for again. It is a new view, a model and a shell's drawing for a state the user reaches by
  removing repositories, and the list of repositories already offers both.
- **The blank slate only where the list is empty, and the list of repositories shown otherwise.**
  The list is a foldout of the toolbar of a main view; it would need a main view under it.
- **The blank slate as a global view.** It would offer the whole menu bar, and every global action
  of a repository would need a condition all the same; the list is the one global thing it needs.
- **A foldout and a row's menu of the blank slate's own,** views that are not global, with the
  removal as their action. They copy the list and its menu to keep the menu bar's actions out,
  where a condition on those actions says the rule once, for every view.

## Consequences

- To undo: a condition of `App.Route`, an action of the blank slate, and the conditions of the
  global actions of a repository; not hard. The C header, the logs' format and the settings stay
  as they are: `repositoryList.open` and `app.repositoryOpen` are there already.
- `src/machine.zig`: `App.Route` reads `noRepositoryOpen`, and `noRepositories` goes;
  `NoRepositoriesView` gains `repositoryList.open` `.when = .hasRepositories`; the global actions
  that act on the repository open read `app.repositoryOpen` in their conditions, in one of their
  own or beside what they read. `src/types.zig` keeps `hasRepositories` in the live state, for the
  blank slate's action.
- `test/journey_start.zig`: the removal after which none opens ends on `NoRepositoriesView`, and a
  start whose saved repositories are all gone does too; a journey opens the list from the blank
  slate, removes a repository whose folder is gone and ends on the blank slate, and finds the
  global actions of a repository not offered while the list is open there. Without a repository
  kept, the blank slate doesn't offer the list. The invariant `RepositoryViewsNeedRepository`
  (`test/gitdesk_invariants.zig`) reads `repositoryOpen` in place of `hasRepositories`, as it
  says.
- The simulation's points change: the blank slate has one more action, and the global actions of
  a repository one more condition.
- `shells/macos/Sources/GitDesk/Screens.swift`: `NoRepositoriesScreen` gains a button that sends
  `repositoryList.open`, worded `GD_TEXT_show_repository_list`, under which the list is drawn as
  the menu it is under the toolbar's button; the smoke test, which removes a repository while
  another is open, is not changed.
- TODO.md's entry "A main view with no repository open" goes.
