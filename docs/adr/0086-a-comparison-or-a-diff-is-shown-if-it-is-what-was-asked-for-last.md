# A comparison or a diff is shown if it is what was asked for last

A call belongs to the repository that was current when it was made, and the app core takes
nothing of a step that ends while another repository is current (`App.dropped`). Switching the
repository forgets what the model holds of the one before (`App.setCurrent`): the comparison and
the selection among it. A read of repository A that loads while the user switches to B and back
to A ends while A is current again: a comparison of A was shown though the switch had cleared
it, and so was the diff of a file of A, which selected the file again.
[ADR 0084](0084-a-comparison-that-is-given-up-is-a-call-that-was-replaced.md) refused naming the
comparison in its request on the ground that only a newer call changes what is wanted; a switch
away and back changes it too, and is no call of `Op.LoadCompare`.

- **The model keeps what was asked for last.** `HistoryModel.compare_asked` is the branch of the
  comparison, set when a call of `Op.LoadCompare` starts, to none when it clears the comparison.
  `Selection.asked` is the diff of the selection, set when a call of `Op.LoadDiff` starts
  ([ADR 0082](0082-a-call-that-changes-the-repository-reads-the-diff-shown-again.md)). A call that
  only reads the repository starts when it is made
  ([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)), so both say what the
  user asked for last. Switching the repository clears both; a status that says the file selected
  is no change any more, and a commit that is done, clear the selection.
- **A comparison is shown if its branch, which its request names, is `compare_asked`.** A diff
  that `Op.LoadDiff` loads is shown if its request is `Selection.asked`, and not older than the
  diff shown (ADR 0082). Anything else is dropped: what was asked for was cleared since. A call
  whose result would be dropped so ends quietly, and its failure is no notice
  ([ADR 0094](0094-a-read-that-is-not-wanted-ends-quietly.md)). A newer call of either
  operation replaces the older one, which takes no step, as before.
- **The other reads hold across a switch away and back as they are.** A page of the history is
  added if it continues the commits loaded when it arrives
  ([ADR 0083](0083-a-page-of-the-history-names-the-commit-it-continues.md)): after the switch
  back, those are the first page the switch read, and a page that continues them is the page the
  history needs. A status read is numbered when it begins, and the switch back reads one after
  it, which the app core holds: the read before is older, and dropped.
- **`App.dropped` stays as it is.** It keeps out what a call reads of a repository that is not the
  current one, its status and its failure among it, for every operation.

## Considered options

- **Counting the switches of the current repository,** with each call keeping the count of when
  it was made, and dropping every call made before the last switch. It covers every operation at
  once, but drops what still applies, such as a page that continues the history loaded, and it
  needs a count kept for each call where the model already says what is wanted.
- **The count in the subject.** Calls with equal subjects take turns
  ([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)): a writer of A made before
  the switches and one made after would run at once.
- **Showing the branch picked at once,** with the lists empty until they load, and checking the
  result against the branch shown. The view would show an empty comparison while one loads and
  after one fails, which reads as a branch with nothing ahead or behind.

## Consequences

- `src/app.zig` has `HistoryModel.compare_asked`, which `setCurrent` clears;
  `src/app/steps.zig` sets it when a call of `Op.LoadCompare` starts, and shows a comparison
  (`compared`) and a diff (`diffLoaded`) only if each is what was asked for last.
- `test/journey_history.zig` and `test/journey_changes.zig` switch away and back while a
  comparison, a diff, a page of the history and the status load.
- In the app, coming back to a repository shows no comparison and no file the user didn't pick
  since; a page of its history that was loading is still added.
- `test/simulation_test.zig` keeps its seed and budget; seed 2 reaches 1393 of 1412 points, with
  the operation of [ADR 0085](0085-picking-a-tab-of-a-comparison-loads-nothing.md), and the same
  19 points go unreached.
