# A comparison that is given up is a call that was replaced

Comparing the current branch with another is `Op.LoadCompare`, a concurrent call that only reads
its subject ([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). Its actions
are picking a branch, which reads the comparison, and clearing it, which reads nothing; picking a
tab is an operation of its own, which replaces no comparison
([ADR 0085](0085-picking-a-tab-of-a-comparison-loads-nothing.md)). The app core kept a flag,
`compare_abandoned`, that dropped every step of a call of `Op.LoadCompare` after the comparison
was cleared, and the first step of a call cleared it again.

Every way the flag was set is a call of `Op.LoadCompare` itself: `compare.clear`. The runtime
replaces each older call of a concurrent operation when a newer one is made, and a replaced call
takes no step after it, whether its effect is still in flight or not. So a comparison still
loading when the user clears it never reaches a step, with the flag or without it, and the flag
dropped nothing.

- **No flag says that a comparison was given up.** Clearing it is a call of the operation that
  loads it, and the call it replaced takes no step. `App.dropped` drops the steps of a call made
  for a repository that is no longer the current one, for every operation alike.
- **A comparison loaded for another repository is dropped as any read of it.** Switching the
  repository clears the comparison (`App.setCurrent`), and the call that loads one was made for
  the repository before. One that arrives after a switch back is shown only if it is the
  comparison asked for last
  ([ADR 0086](0086-a-comparison-or-a-diff-is-shown-if-it-is-what-was-asked-for-last.md)).

## Considered options

- **Keeping the flag, as a guard should the runtime change.** It guards a case that can't happen
  while a concurrent call replaces the older one, which is what a concurrent operation is
  (`uim/docs/architecture.md`); a test of the runtime would fail first.
- **Naming the comparison in the request, and applying a result only if it is still wanted,** as
  a page of the history names the commit it continues
  ([ADR 0083](0083-a-page-of-the-history-names-the-commit-it-continues.md)). A page needs it
  because the calls of `Op.LoadHistory` are what HEAD and the status make of them, not only what
  replaces them; here only a newer call changes what is wanted, and the runtime has dropped the
  older one by then. A switch to another repository and back changes it too:
  [ADR 0086](0086-a-comparison-or-a-diff-is-shown-if-it-is-what-was-asked-for-last.md) takes it,
  with the branch asked for last kept in the model.

## Consequences

- `src/app.zig` has no `HistoryModel.compare_abandoned`, and `App.dropped` only compares the
  call's subject with the current repository; `src/app/steps.zig` neither clears the flag when a
  call of `Op.LoadCompare` starts nor sets it when the comparison is cleared.
- `test/journey_history.zig` keeps its journey of a comparison that is cleared while it loads:
  the call it replaced is resolved, and the comparison stays cleared.
- `test/simulation_test.zig` keeps its seed and budget; seed 2 reaches the same 1392 of 1411
  points.
