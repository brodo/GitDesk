# Picking a tab of a comparison loads nothing

Comparing the current branch with another is `Op.LoadCompare`, a concurrent call that only reads
its subject ([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). A newer call
of it replaces the older one, which takes no step after it
([ADR 0084](0084-a-comparison-that-is-given-up-is-a-call-that-was-replaced.md)). Picking the tab
of the commits ahead or behind was a call of `Op.LoadCompare` too, with no branch in its request
and no effect. So a tab picked while the comparison with a newly picked branch loaded replaced
that load: the comparison with the branch never arrived, and the one before stayed shown.

- **A comparison holds both tabs.** `Git.Compare` reads the commits ahead and the commits behind
  in one result, and the model keeps both (`HistoryModel.ahead`, `HistoryModel.behind`). Which of
  them the view shows is the model's `tab`, and picking one reads nothing.
- **Picking a tab is `Op.ShowCompareTab`,** a concurrent operation without a subject, a request or
  an effect, which the app core does itself: when it is done, the model's `tab` is the one its
  action names (`compare.tab.ahead`, `compare.tab.behind`). It replaces no call of
  `Op.LoadCompare`, so a comparison that loads goes on, and arrives under the tab picked last.
- **`Op.LoadCompare` is what changes the comparison:** picking a branch, which reads it, and
  clearing it, which reads nothing and replaces a comparison still loading.

## Considered options

- **The tab's call asks for the comparison wanted now,** the branch that loads if one does, and
  the branch shown otherwise, so that replacing the load loses nothing. Every tab picked would
  read the comparison again, though the one shown holds both tabs.
- **The request names the branch, and a result is shown if it is of the branch wanted,** as a
  page of the history names the commit it continues
  ([ADR 0083](0083-a-page-of-the-history-names-the-commit-it-continues.md)). A replaced call takes
  no step, whatever its result: the tab's call would still replace the load.
- **A payload on one action, `compare.tab.select {tab}`.** The two actions are what the shell
  sends from its two segments, and the operation reads the tab from the action as
  `Op.LoadCompare` does.

## Consequences

- `src/machine.zig` has `Op.ShowCompareTab`, which `compare.tab.ahead` and `compare.tab.behind`
  call; `src/app/steps.zig` sets the tab when it is done, and `src/app/requests.zig` makes the
  request of `Op.LoadCompare` from `compare.branch.select` and `compare.clear` alone.
- `test/journey_history.zig` picks a tab while a comparison loads, and the comparison arrives
  under that tab.
- In the app, a tab picked while a comparison loads shows the comparison of the branch picked
  when it arrives.
