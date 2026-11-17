# A diff's actions belong to the view that shows it

The model holds one diff, of one file: a change of the working tree, a file of the selected
commits or a file of the stash, and each is shown in the main view of its kind
([ADR 0097](0097-a-commit-of-the-history-says-whether-it-is-selected-and-who-wrote-it.md)). The
state said whether a diff was shown and whether it could be expanded, whatever its kind: with a
commit's diff selected in the history, the changes view offered to include its lines in the next
commit and to discard them, and the stash view's model said its diff could be expanded where
nothing expands. The header over a diff took its path from the list of files, since the diff of
a commit's file said none.

- **The state says the kind of the file whose diff is shown:** `selection.diffOf`, a `FileOf`
  (`working`, `commit`, `stash`), null while no file's diff is, as when the diff of commits
  without a file shows their files. `selection.diffCanExpand` holds only while it is set.
- **A diff's conditions read the view.** `diffShown` holds in the main view of the diff's kind
  (`showsDiffOf`): the changes view offers the menu over the text and the diff settings only for
  a change of the working tree, and the history the menu over the text and the settings only for
  a file of the selected commits. Including a line or a hunk and the menu of the gutter are
  offered by `diffSelectable`, in the changes view while the lines of the change shown can be
  picked ([ADR 0112](0112-the-next-commit-includes-lines-of-a-file.md)).
  `diffCanExpand` holds in that view, and in the menu over the text it opens, while the diff
  has lines of its file it doesn't show.
- **The stash view expands nothing.** It offers no `diff.expand`, and its `DiffView.canExpand`
  is false. The history expands the diff of a commit's file, as the changes view expands a
  change.
- **A `DiffView` names its file:** `path`, never null, with its `folder` and `name` as a file
  row has them ([ADR 0103](0103-a-file-row-carries-its-folder-and-its-name.md)), so a header over
  the diff needs no other source.

## Considered options

- **Clear the diff when another main view is shown.** The history would lose the diff of the
  file picked when the user looks at the changes and back.
- **One flag per view in the state,** `changesDiffShown` and so on. Three flags for one fact,
  which must agree; a condition that reads the view says it once.
- **The main view under a menu in the state,** for the menu over the text. The app core would
  keep the view stack, the runtime's; the menu opens only from a view that offers it, and
  closes before another main view is shown.

## Consequences

- `Selection` has `diffOf` in place of `diffShown`; `FileOf` is a type of the machine.
- `DiffView.path` is not optional, and `DiffView` has `folder` and `name`.
- A journey checks that the changes view offers no action of a commit's diff, that the history
  offers expanding it, and that the stash view's diff can't be expanded.
- The simulation's invariant reads `diffOf`: a diff can be expanded only while a file's diff is
  shown.
