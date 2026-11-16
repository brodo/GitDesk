# A call that only reads its subject takes no turn

The calls of one subject run one at a time: a call whose subject equals that of a call that has
begun waits for it to end before its first step
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
So no other call's command comes between two steps of a call, and a commit's status comes after
its commit. The rule treats every call as one that changes its subject. In GitDesk the subject is
the repository, and `Op.LoadDiff`, a `git diff` of one file, waited behind a fetch or a push:
the diff of a file clicked during a long fetch loaded, and its row was highlighted
([ADR 0079](0079-prepare-only-reads-and-a-call-changes-the-model-in-its-first-step.md)), only once
the fetch ended. Opening a file in an editor and copying a sha waited the same way, though they
touch nothing of the repository.

- **An operation says that it only reads its subject: `reads = true`,** a field beside `subject`.
  A call of it neither waits for the turn of its subject nor holds it: it begins when it is made,
  beside the calls of its subject that run, and beside the other readers. Only the other calls,
  the writers, take the turn, one at a time, in the order they were made; a writer waits for a
  writer, never for a reader. A reader's `turn` (`calls()`) is `begun` or `draining`, never
  `waiting`.
- **An operation that reads has a subject.** One with `reads` and without `subject` is refused:
  `operations.Op.X: it reads its subject, but has none: set "subject", or leave out "reads"`. A
  call without a subject already waits for none, so the field would say nothing. `reads` and
  `mode` are independent: the mode says what the view does while the call runs, `reads` what the
  call does to its subject. A blocking reader blocks the view as any blocking call does, and
  begins at once.
- **The library guarantees the order of the writers, and nothing of what a reader sees.** No
  writer's effect comes between two steps of another writer of its subject, as before. A reader's
  effect may run while a writer of its subject is half done, before it begins or after it ends,
  and its outcome is handed to `step` whenever it arrives. What the reader read may be a state
  between two commands of a writer. The app makes its readers fit that: it names what it reads so
  that the answer is the same whenever it is read, or it drops or sets right what a half-done
  state brought, which the writer's own end is the place for. The executors' reads must not get
  in a writer's way, such as by taking a lock it needs.
- **Latest wins as before.** A newer call of a concurrent operation replaces the older one, which
  takes no further step; a replaced reader's effect in flight holds nothing, and the newer reader
  begins at once beside it. Its outcome ends it, and is handed to no step.
- **`running` lists readers as any call**, with the effect each waits for. A reader beside a
  blocking writer leaves the view blocked, and the blocking entry of the event is still the
  writer's: what the shell shows of it does not change. A reader that ends while a blocking
  writer runs shows the top view again, still blocked.
- **The simulator checks the turns of writers.** Of the writers that hold the turn, no two have
  one subject, a writer waits only behind a writer of its subject, and a reader never waits. The
  simulator ends the effects it holds in any order, so it ends a reader's before, between and
  after the steps of the writer beside it.

In GitDesk:

- **The readers.** An operation reads the repository if none of its effects writes the working
  tree, the index, a ref, git's config or the saved state:
  - `Op.LoadDiff`, `Op.LoadHistory`, `Op.LoadCompare` and `Op.RefreshStatus`: diffs, pages of
    the history, a comparison and the status, with the status after each.
  - `Op.LoadAppState`: the saved state, git's identity and a status, of git's global config.
  - `Op.OpenExternal`, `Op.OpenConflictExternally`, `Op.CopyToClipboard`,
    `Op.RequestNotificationPermission`, `Op.CheckForUpdates` and `Op.InstallCLI`: effects of the
    shell that touch nothing of the repository.

  Every other operation with a subject is a writer, those whose commands read among them:
  `Op.AddLocalRepository` reads where a working tree's top is and then writes the saved state, as
  `Op.SwitchRepository`, `Op.RemoveRepository`, `Op.SetRepositoryAlias` and `Op.SaveDiffSettings`
  do; `Op.SwitchWorktree` makes another working tree current.
- **git takes no lock it can do without.** Every command runs with `GIT_OPTIONAL_LOCKS=0`. The
  diff of a file of the working tree is read with `git diff-index -p`: `git diff` refreshes the
  index and writes it under its lock, optional locks or not, and a commit beside it would find the
  lock taken.
- **A status read beside a writer may show a half-done state, until the writer's own.** The
  executor numbers a snapshot when its read begins, and every writer ends with a status read
  after its commands, so its snapshot is newer than any read beside it, and the app core keeps
  the newest. A reader's snapshot that arrives later is older, and dropped.
- **A page of the history names the commit it continues**
  ([ADR 0083](0083-a-page-of-the-history-names-the-commit-it-continues.md)): the newest commit
  loaded, by its sha, not `HEAD`. It reads the same whatever `HEAD` is while it runs, and is added
  only if that commit is still the newest loaded, with as many commits loaded as it skips.
- **A writer that can change the diff shown reads it again after its status**
  ([ADR 0082](0082-a-call-that-changes-the-repository-reads-the-diff-shown-again.md)). The status
  it ends with clears the selection of a file that is no change any more; the diff of one that
  still is is read again, newer than a diff read beside the writer or before it. The diffs of
  commits name them by their sha, and read the same whenever they are read.
- **The results that no longer apply are dropped as before:** `dropped` (another repository is
  current), a comparison a newer call replaced
  ([ADR 0084](0084-a-comparison-that-is-given-up-is-a-call-that-was-replaced.md)), a page that continues no history
  loaded (ADR 0083), a diff asked for before the one shown (ADR 0082), and a comparison or a diff
  that is not what was asked for last, after a switch away and back
  ([ADR 0086](0086-a-comparison-or-a-diff-is-shown-if-it-is-what-was-asked-for-last.md)).

## Considered options

- **Deriving it from the effects,** each declared as a read or a write, with an operation a
  reader if all its effects are reads. The turn also keeps writers from coming between the steps
  of one call: two reads that must see one state of the subject, such as a diff and the status
  that says whether its file is still a change, are one call that takes the turn. Only the app
  knows whether a call needs that, so it is a choice per operation. An effect of the shell that
  touches no subject, such as copying to the clipboard, would also have to be declared a read.
- **One enum in place of `subject: bool`,** `none`, `writes` or `reads`. It makes the refused
  combination unwritable, but every operation with a subject would change, and whether a call
  names what it acts on (for its executors, the `subject` hook and the C header) and whether it
  takes the turn are two things.
- **A mode,** `.reading` beside `.concurrent`. A mode says what the view does while a call runs;
  a reader can be blocking or concurrent, and a writer concurrent.
- **Writers wait for the readers before them.** Readers would still run together, but a commit
  would wait for a diff, and it would buy nothing: a reader made while a writer runs sees it half
  done all the same.
- **Reading the history from a named commit,** `git log` from the sha of the first commit loaded
  in place of `HEAD`, so that a page read beside a writer always continues the history loaded.
  [ADR 0083](0083-a-page-of-the-history-names-the-commit-it-continues.md) takes it, for a writer
  that moves `HEAD` and back within one call while a page is read.

## Consequences

- `uim/src/def.zig` and `uim/src/machine.zig` have `reads`, `uim/src/check.zig` refuses it
  without a subject (`uim/test/refused/reads_without_subject.zig`), `uim/src/runtime.zig`'s
  `turnTaken` skips readers, and `uim/src/sim.zig`'s `turns` checks the writers.
- `uim/test/steps_test.zig` runs a reader beside a writer, readers together, a blocking reader,
  and a newer reader beside the effect of the one it replaced; `uim/test/sim_test.zig` sees a
  reader's effect in flight beside a writer's.
- In GitDesk, a file selected during a fetch or a push is highlighted at once and its diff loads
  while it runs; so do a page of the history, a comparison, the status when the app becomes
  active, opening a file and copying a name. The status a reader reads during a pull may show the
  pull half done until the pull's own status arrives.
- `test/simulation_test.zig` keeps its seed and budget; seed 2 reaches 1396 of 1411 points in
  place of 1394, and its list of points the budget leaves out changes as the course of its rounds
  moved.
