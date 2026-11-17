# A comparison lists its commits as the history does

The history compares the current branch with another, as GitHub Desktop does: a field picks the
branch, two tabs list the commits the compared branch has that the current one hasn't (behind)
and those the current one has that it hasn't (ahead), and a button merges the compared branch in.
`Git.Compare` read the shas of both lists, and the history's model carried them with the branch
and the tab, and nothing else: no branches to pick from, no words for the tabs, no commit to show
in a row, nothing that said what the button does.

- **A comparison reads its commits as the history reads them:** `Compared.ahead` and
  `Compared.behind` are `CommitInfo`s, newest first. The executor reads them with one `git log
  --left-right` of `HEAD...<branch>` in the history's format, marked by side, and which of them
  a branch of a remote has with `git name-rev`, as a page of the history.
- **While a comparison is shown, the history's list holds the commits of its tab.** The list
  `commits` and the model's `commits` are the commits ahead or behind, all of them, each with
  whether it is selected, who wrote it and whether a reorder can write it again, as the history
  has it; `history.hasMore` is false. A commit of the comparison is selected, shows its details,
  its files and the diff of a file as a commit of the history does
  ([ADR 0097](0097-a-commit-of-the-history-says-whether-it-is-selected-and-who-wrote-it.md)), and
  its menu offers what the history offers for it: one the history hasn't loaded is written again
  by no reorder.
- **The model words the comparison** (`Compare`): the `branches` to compare with, every one but
  the current, as the branch list has them; the `placeholder` of the field, "Select Branch to
  Compare…", or "No Branches to Compare" without another branch; the tabs with their counts,
  "Ahead (1)" and "Behind (2)"; what the tab shown says while it lists no commit, "Your branch is
  up to date with the compared branch (main)"; and the button, worded by the strategy picked
  (`MergeStrategy.text`, "Create a merge commit"), with what it does, "This will merge 2 commits
  from feature-x into main". The shas of both lists stay beside them.
- **The button is offered while it brings something:** `compare.merge` holds while a comparison
  is shown and the compared branch has commits the current one hasn't
  (`history.compareBehind`). The menu of the strategies has a model, `MergeStrategyModel`, with
  each strategy and the one picked.
- **A merge reads the comparison again.** `Op.Merge` asks for `Git.Compare` of the branch
  compared after its status and the diff shown, so the tabs say what is left; so does every
  call that can change the commits of a branch
  ([ADR 0149](0149-a-comparison-is-read-again-whenever-a-call-can-have-changed-its-commits.md)).
  A status of another branch than the one held ends the comparison, as a
  switch of repositories does
  ([ADR 0086](0086-a-comparison-or-a-diff-is-shown-if-it-is-what-was-asked-for-last.md)): a
  comparison that arrives after it is not shown.

## Considered options

- **The commits of the comparison in the model beside the history's list,** a list of their
  own. A comparison can be as long as a history, and a shell would draw a second list of commits
  with the same rows.
- **The counts of every branch in the field's list,** as GitHub Desktop shows "0↓ 3↑" beside each.
  Each would be a comparison of its own, read for every branch whenever the history opens.
- **The shas of a comparison, and a read of each commit when its row is drawn.** A row would wait
  for a read, and a shell would ask for what the core can read at once.
- **Comparing again after every call that reads the status.** A push, a stash or a tag moves no
  commit of a branch; the calls that can are those
  [ADR 0149](0149-a-comparison-is-read-again-whenever-a-call-can-have-changed-its-commits.md)
  names.

## Consequences

- `src/types.zig` has `Compared` of `CommitInfo`s, the words of `Compare`, `History.compareBehind`,
  `MergeStrategy.text`, `MergeStrategyItem` and `MergeStrategyModel`; `MergeStrategyMenu` has
  that model, and `compare.merge` the condition `canMergeCompared`.
- `src/exec/branches.zig` reads the comparison with `git log`; `src/app/view_models.zig` lists
  the commits of the tab shown, and `App.commitOf` finds a commit of the history or of the
  comparison.
- `Op.Merge` lists `Git.Compare` among its effects, as the operations of ADR 0149 do.
- `test/journey_history.zig` compares, picks a commit of the comparison, a strategy and merges,
  and checks the words; `test/exec_test.zig` reads the commits of a comparison.
