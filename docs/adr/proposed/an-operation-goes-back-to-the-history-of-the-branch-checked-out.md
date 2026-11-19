# An operation goes back to the history of the branch checked out

[ADR 0215](../0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)
shows the history of a branch that is not checked out by `Op.ShowBranch`, and says no branch is
shown "after `area.select` of History, after `branch.compare`". It doesn't say how the app core
hears of those two actions:

- `area.select` goes to `Area.Route`, whose first case is `areaShown` → `.stay`: with
  `HistoryView` on top, the area History counts as shown, and nothing runs.
- `branch.compare` goes to `HistoryView`, whose `onOpen` the app core hears. `Op.ShowBranch` goes
  on to `HistoryView` too, so `onOpen` can't tell the two apart.
- The library tells the app core of no action as such: of an operation's steps, of a view that
  opens or closes, of an edit.

Built as the ADR lists it, a branch once shown stays shown until it is checked out or gone, and
the comparison is withheld meanwhile. The simulation finds it: the point of `CompareMerge.Route`'s
first case is reached in no round.

## Decision

- **`Op.ShowHistory` shows the history of the branch checked out.** A concurrent operation with
  no effect: its step clears the branch shown, and it goes on to `HistoryView`. The list is
  HEAD's, which the app core holds, so nothing is read.
- **`area.select` of History runs it while a branch is shown.** The state gains
  `history.showsBranch`, true while `Op.ShowBranch`'s branch is shown, the one checked out
  included. `areaShown` reads it: the area History is the one shown only while no branch is.
  `Area.Route`'s case of History goes to `Op.ShowHistory` while `history.showsBranch`, and to
  `HistoryView` otherwise.
- **`branch.compare` goes to `Op.ShowHistory`** in place of `HistoryView`.

## Considered options

- **`onOpen` of `HistoryView` clears the branch shown, unless a flag says `Op.ShowBranch` has
  just asked for it.** A flag of the app core's that one step sets for the next hook to read,
  and a branch that stays shown wherever the view doesn't open again.
- **`area.select` of History with `HistoryView` on top closes and opens the view again.** The
  same flag, and a view that flickers for a change of its list.
- **The point in `unreached`.** The simulation is right: nothing leads back.
- **The library tells the app core of every action.** A hook for what an operation already is.

## Consequences

- To undo: as ADR 0215's local tree. The machine gains an operation, a state field and a case
  of `Area.Route`; the digest changes with that step anyway. No effect, so no world of the
  simulator implements anything for it.
- ADR 0215's bullets on what is selected and on `Op.ShowBranch` say it.
- Journeys: History selected after `area.select` and after `branch.compare` from a branch shown,
  with the comparison offered again.
