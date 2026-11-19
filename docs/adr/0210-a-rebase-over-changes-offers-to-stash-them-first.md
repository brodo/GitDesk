# A rebase over changes offers to stash them first

`RebaseDialog` leads through `Rebase.Route` (the warning of a force push,
`ConfirmRebaseForcePushDialog`, where the branch is published) to `Op.Rebase`, whose effect
`Git.Rebase` runs `git rebase --end-of-options <branch>` (`src/exec/integrate.zig`). With a
change of the working tree git refuses, and the call ends with git's words in the error
dialog. The comparison's `compare.merge` with the strategy `rebase` runs the same through
`Op.Merge`.

Reordering and squashing commits in the history is a rebase too, whose steps GitDesk writes
([ADR 0090](0090-reordering-and-squashing-is-a-rebase-whose-steps-gitdesk-writes.md)):
`Op.ReorderCommits` (`Git.Reorder`) and `Op.SquashCommits` (`Git.Squash`), which a drag reaches
through `Drag.Route` and a move by the keyboard through `Drop.Route`. git refuses them over a
change the same way. Dragging a commit in the macOS shell with a file changed ends in the error
dialog, with git's "You have unstaged changes".

A switch of branches with changes is offered three ways by `Checkout.Route`, as the setting
`branchSwitchBehavior` says: `ask` opens `SwitchBranchDialog`, whose choice "Leave my changes
on {branch}" leads to `Op.StashAndCheckout` (`Git.StashPush`, `Git.Switch`, `Git.Status`,
`Git.Diff`) and "Bring my changes to {branch}" to `Op.CheckoutBranch`; `bring` and `stash`
go to one of the two without asking. A rebase stays on its branch, so of these only the stash
applies: there is no branch to bring the changes to.

What git does was tried by hand with git 2.54.0:

- `git rebase` with a change not added refuses: "cannot rebase: You have unstaged changes.";
  with one added: "Your index contains uncommitted changes."; with untracked files alone it
  rebases, and fails where one is in the way of a file the base adds.
- A stash made first, `git stash push --include-untracked -m GitDesk`, stays on git's stack while
  the rebase stops at a conflict: it is `On topic: GitDesk` while the status names HEAD
  `(detached)`. `git rebase --abort` puts the branch back, and `git stash pop` brings the
  changes back. After a conflict resolved and `git rebase --continue`, the pop brings them back
  on the rebased branch.
- `git rebase --autostash` keeps its stash in `rebase-merge/autostash`, out of
  `git stash list`, while it waits, and applies it at `--abort` and at the end of
  `--continue` ("Applied autostash."). Where that apply conflicts, git puts it on the stack
  as an entry of its own.
- A pop that conflicts keeps the stash
  ([the proposal of the branch's stash](proposed/a-stash-is-of-the-branch-it-was-made-on.md)
  relies on the same).

## Decision

- **A rebase over changes asks first.** Where the working tree has a change, the rebase
  opens `StashBeforeRebaseDialog`, a confirmation: "Stash Changes and Rebase", "Your changes are
  stashed on {branch} before the rebase, and restored after it. If the rebase stops at a
  conflict, they stay stashed: restore them from the stashed changes once it is done." Its
  primary button leads to `Op.StashAndRebase`; cancelling goes back to the rebase's dialog.
  It is asked after the warning of a force push, where that is shown, so the rebase is
  confirmed once for each.
- **`Op.StashAndRebase` stashes, rebases, and restores:** `Git.StashPush`, `Git.Rebase`,
  `Git.StashPop`, `Git.Status`, `Git.Diff`, `Git.Compare`, with the errors of `Op.Rebase`. The
  stash is the one a switch makes. Untracked files are stashed with the
  rest, so none is in the way. The pop runs only after a push that stashed
  ([ADR 0218](0218-a-stash-push-says-whether-it-stashed-and-a-stash-is-restored-where-nothing-was-rewritten.md)).
- **A rebase that ends restores the changes** in the same call. Where the pop conflicts, the
  call ends with `Git.MergeConflict`, as `Op.RestoreStash` does, the files are conflicts left
  and the stash is kept.
- **A rebase that stops keeps the stash.** The call ends at the conflict, and the pop is not
  run. The stash is on git's stack; the conflicts dialog and the banner are as for any rebase.
  Continuing to the end, or giving up, leaves it there, and the user restores it from the
  stash view, as after a switch that left changes. GitDesk restores no stash by itself then, as
  `--autostash` would. A rebase that fails without stopping, which rewrote nothing and leaves
  nothing waiting, restores the changes in the same call, as does a refusal between the stash
  and the rebase (ADR 0218).
- **The setting of a switch of branches is not asked.** `branchSwitchBehavior = stash` skips no
  question here: the setting is about a switch, and the dialog has no box that turns it off.
- **A pull that rebases is as it is.** `pull.rebase` over changes fails as git words it; whether
  it is offered the same is a decision of its own.
- **The same holds for every rebase of the current branch GitDesk starts:** `compare.merge`
  with the strategy `rebase` asks the same, and leads to `Op.StashAndRebase` with the compared
  branch.
- **A reorder and a squash over changes ask the same.** Where the working tree has a change,
  `Drag.Route` and `Drop.Route` lead to the same dialog in place of `Op.ReorderCommits` and
  `Op.SquashCommits`, worded by what was asked: "Stash Changes and Reorder", "Stash Changes and
  Squash". Its primary button leads to `Op.StashAndReorder` or `Op.StashAndSquash`, which stash,
  run the command and restore as `Op.StashAndRebase` does, with the errors of the operation
  they stand for; one that stops at a conflict keeps the stash. Cancelling goes back to the
  history, with the commits where they were and, for a move by the keyboard, the move ended.
- **A cherry-pick is not asked.** git picks a commit over changes that are not in its way, and
  refuses, with its words, where they are.

## Considered options

- **`git rebase --autostash`.** git restores the changes at the end and at an abort, which
  this decision doesn't; but while the rebase waits they are in `rebase-merge/autostash`,
  which no list shows: the changes are gone from GitDesk until the rebase ends, and a conflict
  of their apply puts them on the stack under git's message, not the branch's.
- **Restore the stash when GitDesk continues or aborts the rebase.** The app core would have to
  remember, past the call and past a restart, that the branch's newest stash was made for this
  rebase; a rebase continued in a terminal would leave it all the same.
- **Bring the changes along,** `git rebase` over them. git refuses.
- **Offer the setting `branchSwitchBehavior` for a rebase.** Of its three answers only the
  stash fits a rebase.
- **Leave the refusal as git words it.** The user has to stash by hand and come back, which is
  what this offers in one step.

## Consequences

- To undo: hard. The machine gains a view, an operation and a route, and the C header has the
  view and its action; a log recorded before replays no more. Put to the user by itself.
- `src/machine.zig`: `StashBeforeRebaseDialog` (a `ConfirmModel`), `Op.StashAndRebase`,
  `Op.StashAndReorder` and `Op.StashAndSquash`, and the routes: `Rebase.Route` and the force
  push dialog's submit go to the dialog where `hasChanges` holds, `compare.merge` where the
  strategy is `rebase` and `hasChanges` holds, and `Drag.Route` and `Drop.Route` for a reorder
  and a squash where it holds. The dialog's params hold what was asked, a rebase's base or a
  drop, and its submit routes by it.
- `src/app/steps.zig` orders the three commands; `src/app/requests.zig` makes its request, the
  base, from the rebase's form or the comparison; `src/app/dialogs.zig` and
  `src/app/texts.zig` word the dialog and the `doing` "Stashing the changes…", then
  "Rebasing…", then "Restoring the stashed changes…".
- The executors are those of the stash and of the rebase, unchanged.
- The fake git: `Op.StashAndRebase` needs no new effect; a rebase over changes is refused as git
  refuses it (`Please commit or stash them`), which the fake does now. It answers whether a push
  stashed (ADR 0218).
- The macOS shell draws the dialog where it draws every `ConfirmModel`.
- The journeys: a rebase over changes asks, stashes, rebases and restores; one that stops keeps
  the stash; cancelling changes nothing; a reorder and a squash over changes, by a drag and by
  the keyboard, the same; a cherry-pick over changes is not asked. `shells/macos/smoke.sh`
  moves a commit by the keyboard over a change and confirms the dialog. `docs/architecture.md`
  lists the operations; the entry "A rebase over changes" leaves TODO.md.

Tried against git, in [`test/exec_test.zig`](../../test/exec_test.zig): "a rebase is refused
over a change, added or not, and goes on over an untracked file alone"; "a stash made before a
rebase stays while it stops, and pops after an abort or a continue", with the stash a switch
makes; and "a reorder and a squash are refused over a change, added or not, and go on over an
untracked file alone", for the rebase GitDesk writes.

Left to the proposal of the branch's stash: while a rebase waits HEAD is detached, so a stash
view of the branch would show the stashes of no branch, not the one made for the rebase. Where
a stash is of its branch, the status takes the branch `rebase-merge/head-name` names as the
stash's while a rebase waits.
