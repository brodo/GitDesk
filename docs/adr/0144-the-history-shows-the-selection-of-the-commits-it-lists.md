# The history shows the selection of the commits it lists

While a comparison is shown, the history's list holds the commits of its tab
([ADR 0116](0116-a-comparison-lists-its-commits-as-the-history-does.md)). The details, the files
and the diff showed the commits selected wherever they were: those of the other tab, and, after a
merge from the comparison, a commit the merge took out of the tab, which the list no longer
showed. `commitsLabel` counted the history's commits while the list showed the tab's.

- **The selection shows while the list shows every commit of it.** `HistoryModel.commit`, `files`
  and `filesLabel` are null, and `diff` is `noCommitSelected`, while a commit selected is not in
  the list: of the tab not shown, or gone from the tab. The selection itself stays: the tab that
  lists it shows it again, as does the history once the comparison ends, if it has the commit
  loaded.
- **`commitsLabel` counts what the list shows:** the commits of the history, or of the tab of the
  comparison shown, as `commits.total` does.
- **The view model decides it,** from the model as it is: no call changes the selection for it,
  so it holds whatever reads the comparison again, and whenever.

## Considered options

- **Clearing the selection when the comparison is read again,** in the step that takes its
  result. It needs the step of every operation that reads a comparison, and a tab switched back
  would show nothing of a commit just picked.
- **Clearing it when the tab changes.** A switch of tabs would lose what the user picked, though
  it loads nothing ([ADR 0085](0085-picking-a-tab-of-a-comparison-loads-nothing.md)).
- **Counting the history while comparing.** The label would count commits the list doesn't show.

## Consequences

- `view_models.history` checks the selection against `App.listedCommits`.
- A journey selects a commit of a tab, switches tabs and merges, and finds the details shown only
  where the tab lists it; the macOS smoke test finds the details gone after a merge from the
  comparison.
