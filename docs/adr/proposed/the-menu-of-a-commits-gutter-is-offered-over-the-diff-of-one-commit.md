# The menu of a commit's gutter is offered over the diff of one commit

The history shows the diff of a file of the commits selected, `DiffOf.commit`, whose
`CommitsFile.shas` holds one sha or several. Its gutter has a menu, `commitDiff.gutter.contextMenu`
of `HistoryView`, offered `.when = .diffShown`; its payload, `CommitLines`, names one commit by
`sha`, which `DiffGutterContextMenu` takes as its `GutterParams.sha`
([ADR 0166](../0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md)) and its
global actions, such as `commit.copyTag`, act on. While several commits are selected the event
offers the action all the same, and no commit is the one: `HistoryModel.commit` is null then, and
the macOS shell, which sends the sha `HistoryModel.commit` names (`HistoryScreen.swift`,
`Diff.swift`'s `commitOfMenu`), asks for no menu. The rule is the shell's.

- **The action is offered over the diff of one commit only:** `commitDiff.gutter.contextMenu`
  is `.when = .diffOfOneCommitShown`, a condition that reads `.view`, `selection.diffOf` and
  `selection.diffOfOneCommit`, and holds in `HistoryView` while the diff shown is of a file of one
  commit.
- **The live state says it:** `Selection.diffOfOneCommit`, set by the app core where the diff
  shown is `DiffOf.commit` with one sha; false otherwise. `diffOf` stays as it is, the kind of the
  file whose diff is shown, which the other actions of a diff read.
- **The rest of the diff's actions stay as they are** over the diff of several commits:
  `diff.expand`, `diff.text.contextMenu` and `diffSettings.open` act on the diff, not a commit.
- **The shell sends the action where the event offers it,** with the sha of `HistoryModel.commit`,
  which is there whenever the action is offered.

## Considered options

- **Keep it offered, and let the shell ask for no menu.** It is the rule this takes from the
  shell; a second shell would have to find it.
- **A payload with every sha selected,** `CommitLines.shas`, and a menu over several commits. Its
  commit's items, the tag to copy, are of one commit; over several they would need a commit
  picked, which the gutter's row doesn't say.
- **A condition that reads the selection of the history,** the commits selected in the list. The
  diff shown can be of other commits than the ones selected while the next diff loads; the
  condition reads what is shown, as `diffShown` does.
- **A count in the live state,** the number of commits of the diff. A condition that reads a
  value with many values is tried over fewer at compile time; one bool says what the action needs.

## Consequences

- To undo: a field of the live state, a condition, and the action's `when`; not hard. The C header
  doesn't hold the live state, and the action is in it as it is.
- `src/types.zig`: `Selection.diffOfOneCommit`. `src/machine.zig`: the condition, its reads, and
  the action's `when`. `src/app.zig`: the live state sets it from the diff shown.
- A journey selects two commits and a file of theirs, and finds the action not offered; one
  commit and a file, and finds it offered with that commit.
- The macOS shell is not changed: `commitOfMenu` in `Diff.swift` asks the event, and finds the
  action absent where it found no commit before.
- The simulation's points change: the action's view has one more condition to reach.
- TODO.md's entry "The gutter of a commit's diff" goes.
