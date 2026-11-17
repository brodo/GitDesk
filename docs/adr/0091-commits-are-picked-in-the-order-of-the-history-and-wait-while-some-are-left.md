# Commits are picked in the order of the history, and wait while some are left

`Git.CherryPick` picks the commits of `CherryPickRequest.shas` onto a branch. git picks them in
the order it is given them, and a selection named newest first, as the history lists it, picks
a commit before the one it builds on: it conflicts, or fails. A pick of several commits, and a
revert of several, keep git's sequencer (`sequencer/todo`) while commits are left. When the
commit that stopped at a conflict is committed by hand, git removes `CHERRY_PICK_HEAD` or
`REVERT_HEAD`, and the sequencer alone says that commits wait.

- **Commits are picked oldest first, in the order of the history.** The executor reads the full
  sha of each commit named (`git rev-list --no-walk=unsorted`), each once, and walks the history
  from them back to the newest commit they all descend from (`git merge-base --octopus`,
  `git rev-list --topo-order --reverse`), so that a commit comes after those it descends from.
  Commits of two lines of the history keep the order of each line. Commits with no history in
  common are walked to their first commits. A name that is no commit fails the effect before
  the branch is switched.
- **The sequencer is an operation that waits.** The status executor looks for `SQUASH_MSG` after
  `REVERT_HEAD` ([ADR 0100](0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)),
  and then reads `sequencer/todo`: a list whose first step is `pick` is a `cherryPick`, one
  whose first step is `revert` is a `revert`. The status names it while commits are left, with
  or without a conflicted file.
- **Continuing runs the command of the sequencer.** `git cherry-pick --continue` or
  `git revert --continue` takes the commit made by hand as the one that stopped, and goes on
  with the commits left.
- **Giving up runs its `--abort`, as git does it.** While the commit that stopped waits, the
  branch is set back to where it was before the pick. After a commit was made by hand, git keeps
  the commits made, and that one, and ends the sequence: it doesn't set back a branch that moved
  since the pick stopped.

## Considered options

- **Leave the order to the app core.** The request would say oldest first, and every caller
  would sort by a history it holds a page of; the executor is where the whole history is.
- **Sort by the date of the commits** (`git rev-list --no-walk=sorted`). Commits made within the
  same second, or rewritten, have dates out of the order of the history.
- **Compare each pair of commits** (`git merge-base --is-ancestor`). A command for each pair.
- **Commit by hand ends what is left**: run `git cherry-pick --quit` after a commit of the
  user's. The commits left would never be picked, and the user asked for them.
- **Set the branch back to where it was before the pick on giving up, also after a commit by
  hand** (`git reset --merge` to `sequencer/head`). It would throw away a commit the user made,
  which git refuses to.

## Consequences

- A pick of commits costs three git commands before the pick, and a walk of the history between
  the commits.
- `Operation` keeps its cases: the status names a cherry-pick or a revert while the sequencer
  has commits left, and the conflicts dialog and the banner offer continuing and giving up.
- The fake git (`test/gitdesk_world.zig`) picks oldest first, and keeps a pick or a revert of
  several commits waiting while commits are left
  ([ADR 0106](0106-the-fake-git-keeps-one-history-and-other-branches-leave-it-by-the-seed.md)).
