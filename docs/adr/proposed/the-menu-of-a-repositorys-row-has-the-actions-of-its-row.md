# The menu of a repository's row has the actions of its row

The global actions that act on the repository open are offered only while one is open
([ADR 0191](../0191-with-no-repository-open-the-blank-slate-shows.md)). Five of them act on the
row in `RepositoryContextMenu`, as their requests take the view's `repository` before the one
open (`src/app/requests.zig`): `repository.copyName`, `repository.copyPath`,
`repository.openInEditor`, `repository.showInFinder` and `repository.openInTerminal`. Over the
blank slate the menu of a row offers none of them, though each names its repository by the row
and needs none open. A condition that reads the `repository` param can't be theirs as global
actions: it holds in no view without that param, and the menu bar offers them everywhere.

`repository.remove.open` is offered from the menu bar over the list on the blank slate, with no
row named and none open, and fails with `Input.Invalid`.

## Decision

- **`RepositoryContextMenu` has actions of its own for the five,** as it has for the alias
  ([ADR 0172](../0172-the-repository-menu-gives-the-open-repository-its-alias.md)): in the menu
  of a row they stand in place of the global ones, with no condition on a repository open, and
  act on the row's.
- **`repository.remove.open` is the menu's own there too,** and the global one reads
  `app.repositoryOpen` as the other global actions of a repository do: the menu bar's Remove…
  is not offered while none is open.

## Considered options

- **As it is.** A row's menu over the blank slate copies no path and shows no folder in the
  Finder, for a repository whose folder a person may be looking for.
- **A condition reading the `repository` param on the global actions.** It holds in no view
  without the param, so the menu bar would lose them.

## Consequences

- To undo: the menu's own actions go, and the global ones are offered in it again. The C header
  keeps its actions' names, as a view's own action of a global one's name is that action; not
  hard.
- `src/machine.zig`: `RepositoryContextMenu` gains the six actions; `repository.remove.open`
  among the global ones reads `repositoryOpen`. `test/journey_start.zig`: over the blank slate,
  a row's menu offers the six, and the menu bar no removal.
- The simulation's points change: the menu has six more actions.
