# Continuing with nothing to commit skips the commit

A cherry-pick or a revert whose conflicts are all resolved to what the branch has leaves
nothing to commit, and so does a pick of a commit whose changes the branch has already: git
stops with no conflict. `git cherry-pick --continue` and `git revert --continue` then fail with
"nothing to commit", and the operation still waits; git's advice is `--skip`. A rebase by git's
sequencer (`rebase-merge`) drops such a commit on `--continue`; a rebase that applies patches
(`rebase-apply`, `rebase.backend = apply`) stops as a cherry-pick does. `Operation` has no case
for a commit that brings nothing, and the conflicts dialog offers continuing and giving up only.

- **`Git.Continue` skips a commit that brings nothing.** While a cherry-pick (`CHERRY_PICK_HEAD`)
  or a revert (`REVERT_HEAD`) waits, the executor asks whether the
  index holds what HEAD has (`git diff-index --cached --quiet HEAD`). If it does, it runs the
  operation's command with `--skip`: the commit is left out, and what is left of the operation
  goes on, or it is over. Otherwise it runs `--continue`, which fails with git's words while a
  file is conflicted.
- **A `git am` is not skipped by continuing.** Where the patch it stopped at is not applied,
  `Git.Continue` fails and runs nothing, and the patch is skipped by an action of its own
  ([ADR 0177](0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md)).
- **A rebase that applies patches is not skipped by continuing** either: it stops at a commit
  it didn't apply as a `git am` does, and the commit is skipped by the same action
  ([ADR 0181](0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md)).
- **A rebase by the sequencer, a merge, and commits left after one committed by hand are
  continued** with `--continue` as they are. The rebase drops the commit itself; a merge commit
  may bring no change; and nothing has stopped when only the sequencer's list is left
  ([ADR 0091](0091-commits-are-picked-in-the-order-of-the-history-and-wait-while-some-are-left.md)).
- **A squash merge that brings nothing ends** without a commit
  ([ADR 0100](0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)).
- **The question comes before the command.** A `--continue` that fails is not followed by a
  `--skip`: it may have committed the commit that stopped and stopped at the next one, which the
  user hasn't seen. Such a continue has done what it was asked
  ([ADR 0187](0187-a-skip-or-a-continue-that-stops-at-the-next-step-has-succeeded.md)).

## Considered options

- **Commit it empty** (`git commit --allow-empty`). A commit that changes nothing, with the
  message of a commit whose changes the branch has, in the history for good.
- **Leave it to the user.** The operation waits and only giving up ends it, which undoes the
  commits picked before it too.
- **An operation of its own, or a skip offered beside continuing.** It needs a case of
  `Operation` or a request, a condition of the machine and a button of each shell, for what
  continuing does in the one way that leaves something done.
- **Try `--continue`, then `--skip` if it failed.** See the last point above.

## Consequences

- `Git.Continue` costs one more git command where a commit stopped.
- Continuing after resolving every file to the branch's side ends with no commit for it: the
  history says nothing of the commit left out.
- The fake git (`test/gitdesk_world.zig`) skips a pick, a revert or a step of a rebase that
  brings nothing, and stops a pick of a commit the branch already has, or of changes it has, as
  an empty one ([ADR 0159](0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)).
