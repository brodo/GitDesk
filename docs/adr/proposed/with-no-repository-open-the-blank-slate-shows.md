# With no repository open, the blank slate shows

`App.Route` (`src/machine.zig`) follows the start, the welcome and a removal: it shows
`WelcomeConfigureGit` while the welcome is pending, `NoRepositoriesView` while the list of
repositories is empty (`noRepositories`, reading `app.hasRepositories`), and `ChangesView`
otherwise. A list that holds repositories none of which opens, as after the open one is removed
and the others' folders are gone, or at a start where none of the saved ones opens
([ADR 0138](../0138-the-saved-state-names-the-working-tree-the-core-shows.md)), leads to
`ChangesView` with no repository open: no changes, a toolbar whose repository button has its
caption alone, and the actions of a repository absent (`test/journey_start.zig`, "a removal after
which no repository opens saves none as current").

- **The blank slate shows while no repository is open,** as it does at a start with none:
  `App.Route`'s case is `noRepositoryOpen`, reading `app.repositoryOpen`, which the app core sets
  where a working tree is open. `noRepositories` and `app.hasRepositories` go: no other condition
  reads them.
- **It is the blank slate as it is,** `NoRepositoriesView` with its model `ViewModel`: creating,
  cloning and adding a repository, the settings, About and Quit.
- **The repositories kept stay in the saved state,** as they do now: one whose folder is back
  opens at the next start.

## Considered options

- **Keep the changes view with none open.** It shows a view of a repository that isn't there, under
  a toolbar with no repository.
- **A view of its own,** listing the repositories kept whose folders are gone, each to remove or to
  look for again. It is a new view, a model and a shell's drawing for a state the user reaches by
  removing repositories, and the blank slate already offers adding one.
- **The blank slate only where the list is empty, and the list of repositories shown otherwise.**
  The list is a foldout of the toolbar of a main view; it would need a main view under it.

## Consequences

- To undo: a condition of `App.Route` and the live state's field; not hard. The C header, the logs'
  format and the settings stay as they are.
- `src/machine.zig`: `App.Route` reads `noRepositoryOpen`; `src/types.zig` loses
  `hasRepositories` from the live state, and `src/app.zig` stops setting it.
- `test/journey_start.zig`: the removal after which none opens ends on `NoRepositoriesView`, and a
  start whose saved repositories are all gone does too; the journeys and
  `test/gitdesk_machine_test.zig` that read `hasRepositories` read `repositoryOpen`.
- The shell draws `NoRepositoriesView` already; the smoke test, which removes a repository while
  another is open, is not changed.
- TODO.md's entry "A main view with no repository open" goes.

Open for the user:

- The blank slate is no global view: the menu bar's global actions are not offered on it, so the
  list of repositories, and the repositories kept whose folders are gone, can't be reached from it
  until a start opens one. Whether `NoRepositoriesView` offers the list of repositories is left
  out of this proposal.
