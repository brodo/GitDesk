# A stash push says whether it stashed, and a stash is restored where nothing was rewritten

`Git.StashPush` has no result (`.{ .name = .@"Git.StashPush" }` in `src/machine.zig`). Its
executor runs `git stash push --quiet --include-untracked` (`push` in `src/exec/stash.zig`):
"Without a change there is nothing to put away, and no stash is made", and the effect ends
the same whether one was made or not. git runs with `LC_ALL=C` (`src/exec/git.zig`), and
`--quiet` keeps it from saying which.

Four kinds of operation ask for it (`command` in `src/app/steps.zig`):

- `Op.StashAll`: `Git.StashPush`, then the status. Nothing after the push relies on it.
- `Op.StashAndCheckout`: `Git.StashPush`, `Git.Switch`, then the status. A switch that fails
  leaves what the push stashed on git's stack, and the call fails with git's words.
- `Op.StashAndRebase`, `Op.StashAndReorder` and `Op.StashAndSquash`
  ([ADR 0210](0210-a-rebase-over-changes-offers-to-stash-them-first.md)): `Git.StashPush`,
  the rewrite (`Git.Rebase`, `Git.Reorder`, `Git.Squash`), `Git.StashPop`, then the status.

A step that fails ends the commands: `stepFailed` keeps the error in `Kept.failure` and asks for
the status, and `conflictOr` makes it `Git.MergeConflict` where the status has conflicts or a
patch not applied. So:

- **Nothing stashed, something popped.** Where the changes are gone between the question of
  ADR 0210 and its submit, committed or discarded in a terminal, the push makes no stash, the
  rewrite runs, and `Git.StashPop` pops the newest stash there is: one the user made before,
  for this branch or another. With no stash at all the pop fails with "No stash entries
  found.", and the call fails though the rewrite was done.
- **A rewrite that fails outright leaves the changes stashed.** One that git refuses before it
  begins, such as a base that is gone, an index another git locked, or no one to commit as,
  rewrites nothing and stops at nothing; the pop is not run, and the changes stay on the
  stack, though no rebase waits. ADR 0210 decides only the one that stops.
- **A refusal after the push leaves the changes stashed.** `refusal` in `src/app/steps.zig` is
  asked before each command: a reorder or a squash that would write a merge again, as the
  model says, fails as `Git.Failed`. A status read beside the call can make it true between
  the push and the rewrite; the call then reads the status and fails, with the stash made.
- **A switch that fails** leaves the stash in the same way, though nothing was switched.

## Decision

- **`Git.StashPush` says whether it made a stash.** Its result is `t.Stashed`,
  `struct { stashed: bool }`. The executor reads `refs/stash` before and after the push, with
  `git rev-parse --verify --quiet refs/stash`, which prints its commit or nothing: a ref that is
  there after and was not before, or names another commit after, is a stash made; one that is
  the same, or absent both times, is none. The push is `git stash push --quiet
  --include-untracked`, as now, and a failure of it or of a read is as now.
- **A stash another git pushes between the two reads is not told apart** from one the push
  made: the ref moved, and the result says a stash was made. It is accepted: the reads are
  right before and after the one command, in one executor, and the pop that follows takes the
  newest stash whatever the push said, so a stash pushed from outside meanwhile is the one it
  takes either way. The result narrows what the pop can take wrongly, a stash made long before,
  to one made in that moment.
- **A pop runs only after a push that stashed.** The call keeps what the push said
  (`Kept.stashed`), and the `Git.StashPop` that restores what the call's own push stashed is
  asked for only where it is true. Where it is false, the command after the push runs on a
  working tree with nothing to restore, and the call ends after it as one without a stash.
- **A command after the push that fails without stopping restores the stash:** nothing was
  rewritten or switched, and nothing waits. Once the command fails, the status is read as
  now; where it names no operation waiting, no conflicted file and no patch not applied, and
  the push stashed, the pop is asked for, and the status is read again after it. Where the
  status says the command stopped, the stash stays, as ADR 0210 decides.
- **A refusal between the push and the command restores the stash the same way:** the call
  fails with the refusal, the pop runs, then the status.
- **Where both fail, the call ends with the command's error,** the first, as a command and the
  index set back after it do now (`stepFailed`). Its cause has git's words of the command, then
  those of the pop. Where the pop leaves conflicts, the status names them, the error is
  `Git.MergeConflict` (`conflictOr`), and the conflicts dialog shows them; the stash is kept, as
  a pop that conflicts keeps it.
- **Every operation that pushes a stash:**
  - `Op.StashAndRebase`, `Op.StashAndReorder`, `Op.StashAndSquash`: all of the above.
  - `Op.StashAndCheckout`: a switch that fails restores the stash, and the call fails with the
    switch's error, so the user stays on the branch they were on, with their changes. A switch
    that is done leaves the stash on the branch it was made on, as now.
  - `Op.StashAll`: takes the result and relies on nothing; a push that stashed nothing ends the
    call as now, and the status says nothing is stashed.

## Considered options

- **Read git's words:** `git stash push` without `--quiet` says "No local changes to save" where
  it makes no stash, and runs with `LC_ALL=C`. What a push answers would hang on a sentence git
  may change in any version, and on whether every case with nothing to save, ignored files
  alone among them, prints it.
- **Compare `git stash list` before and after the push.** A list of every stash read twice,
  where the ref names the newest one.
- **`git stash create` and `git stash store`.** `create` makes the commit without touching the
  working tree, and its output, empty or a sha, says whether there was anything; `store` puts it
  on the stack, and a third command must then set the working tree back as `push` does, with the
  untracked files handled by hand: a stash GitDesk assembles, three commands where git has one.
- **Check `hasChanges` again before the push**, from a status read first. A change made, or one
  gone, between that read and the push is the same race, one step later.
- **Pop only where the status after the push names a stash newer than before.** The status
  names the newest stash's files, not which stash it is, and two stashes of the same files look
  the same.
- **Leave a stash a failed command left, and say so in the error.** The user would restore by
  hand what GitDesk can restore itself, where nothing waits that needs the working tree clean.
- **Keep `Op.StashAndCheckout` as it is.** A switch and a rewrite that fail would then differ in
  what they leave, though in both the command after the push did nothing.
- **End a call where both fail with the pop's error.** The pop failed where the command left
  things, or because of the stash; the command is what the user asked for, and its words say
  why it did not happen.

## Consequences

- To undo: hard. `Git.StashPush` gains a result, so the C header changes, and every world of the
  simulator answers it with one: the fake git, and any world that answers effects (the hosted
  session routes it to an executor). A log recorded with the result void replays no more.
- `src/types.zig`: `Stashed`. `src/machine.zig`: `Git.StashPush` with `.result = t.Stashed`,
  `Kept.stashed`, and `Op.StashAndCheckout` lists `Git.StashPop`. `src/exec/stash.zig`: `push`
  reads `refs/stash` before and after and returns the result; its comment says so.
  `src/exec/executors.zig`: the route of `Git.StashPush` returns it.
- `src/app/steps.zig`: `fold` keeps the result; `command` asks for the call's `Git.StashPop` only
  where the push stashed; `stepFailed` and `taken` ask for the pop after the status of a command
  that failed without stopping, and the status again after it; a `refusal` after the push goes
  the same way; the cause joins the command's words and the pop's. `src/app/texts.zig`: the
  `doing` of `Op.StashAndCheckout`'s pop, "Restoring the stashed changes…".
- The fake git (`test/fake_git/commands.zig`): `Git.StashPush` answers `stashed` false where the
  repository has no change, as `stashChanges` returns without one, else true;
  `test/fake_git_test.zig` holds the answer to git's.
- Journeys: a question of ADR 0210 confirmed after the changes are gone rewrites and pops
  nothing; a rebase whose base is gone, a reorder refused after the push, and a switch that fails
  each restore the stash and fail with their error; a command and a pop that both fail end with
  the command's error and both words; one whose pop conflicts ends at the conflicts with the
  stash kept. The journeys that answer `Git.StashPush` with `{}` answer it with a result.
- ADR 0210 says that a rewrite that fails without stopping restores the stash, that the pop
  runs only after a push that stashed, and that the fake git answers the push's result, linking
  this ADR. `docs/architecture.md`: the bullets "A rewrite over changes stashes them first" and
  "The stash and tags" say what a push answers and when a stash is restored.

Unproven, and tried first: that a push with nothing to put away makes no stash and leaves
`refs/stash` as it was, with and without untracked files and with only ignored files, and that
a push that stashes moves it, in `test/exec_test.zig`, "a stash push with nothing to put away
leaves refs/stash as it was, and one that stashes moves it"; and that a rebase whose base is gone
and a reorder over an index another git locked leave nothing waiting, in "a rebase and a reorder
git refuses before they begin leave nothing waiting, and the stash pops after them".
