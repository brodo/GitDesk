# A merge strategy says what it does with the branches

The menu under the comparison's merge button picks how the compared branch comes in: a merge
commit, a squash, or a rebase ([ADR 0116](0116-a-comparison-lists-its-commits-as-the-history-does.md)).
`MergeStrategyModel` named each strategy (`MergeStrategy.text`) and which one is picked, and said
nothing of what each does. The words of a rebase in particular don't say which branch moves.

- **Each item of the menu has a `description`,** which names the branches of the comparison: "The
  commits of feature-x are added to main with a merge commit", "The commits of feature-x are
  combined into one commit on main", "The commits of main are applied again on top of
  feature-x". The app core words it (`texts.strategyDescription`); a shell shows it under the
  item's title.
- **It counts no commits.** What a merge of the strategy picked brings, with its count, is the
  comparison's `mergeStatus` already; the menu says what each strategy does whatever the
  commits are, so it reads the same while the compared branch has nothing to bring.
- **The button that ends a comparison** is an icon whose words are its help, a text of the
  machine: `GD_TEXT_end_comparison`.

## Considered options

- **Constant descriptions,** texts of the machine, as GitHub Desktop words them ("The commits from
  the selected branch will be added to the current branch via a merge commit"). They name no
  branch, and a rebase's words don't say which one moves.
- **The `mergeStatus` of each strategy,** with the counts. It says nothing where the compared
  branch has no commits to bring, while the menu is still offered, and repeats the line under the
  button for the strategy picked.

## Consequences

- `MergeStrategyItem` has `description`; `src/texts.zig` has `end_comparison`.
- A journey checks the descriptions; the macOS smoke test reads one in the menu, and the help of
  the button that ends a comparison.
