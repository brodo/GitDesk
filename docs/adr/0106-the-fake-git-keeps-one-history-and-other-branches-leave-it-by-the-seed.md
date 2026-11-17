# The fake git keeps one history, and other branches leave it by the seed

The fake git of the simulation (`test/gitdesk_world.zig`) keeps one list of commits for a
repository: the history of the current branch. A switch to another branch changes its name, not
its commits. Three effects ask what another branch has: `Git.CherryPick` picks commits onto a
branch the request names, `Git.Compare` lists the commits each branch has that the other
hasn't, and `Git.Merge` brings the changes of a branch. The commits a user can pick come from
that one history, so in git each of them is a commit of the current branch already: a pick of
it onto the current branch brings nothing, and git stops with nothing to commit, the
cherry-pick waiting ([ADR 0092](0092-continuing-with-nothing-to-commit-skips-the-commit.md)).

- **A commit of the history is on the current branch, and on no other.** A pick onto the
  current branch of a commit of its history stops as git does: the cherry-pick waits with no
  conflicted file, `Git.Failed` says the pick is empty, and continuing skips the commit. A pick
  onto another branch switches to it and makes a new commit with the files of the one picked.
  Commits are picked oldest first, as the executor picks them
  ([ADR 0091](0091-commits-are-picked-in-the-order-of-the-history-and-wait-while-some-are-left.md)).
- **Another branch left the history a few commits back, by the seed.** A comparison of the
  current branch with another takes, by the seed, the branch's name and the number of commits,
  where it left the history and how many commits of its own it has, none to two. Those commits
  are kept as git keeps any commit: their history and their files are read by their shas. The
  same comparison gives the same commits until the history changes.
- **A merge brings one file, by the seed.** A merge, a squash merge and a pull change a file of
  the fake's, which a stash made before them merges with on a pop.

## Considered options

- **A history for each branch.** Every command that makes or drops commits, every status and
  every change from outside would act on the history of a branch, and a branch made outside the
  app would need one too. It is a second model of git's graph, for three effects.
- **Pick the commits of the history onto the current branch as new commits.** The simulation
  would prove a course real git never takes, and never meet the empty pick it does.
- **Offer as commits to pick only those of the remote or of a comparison.** The values a user
  can pick for `shas` would depend on what the core loaded, which the world doesn't read.

## Consequences

- A cherry-pick onto the current branch that a session sends with a commit of the history waits
  as an empty pick. A pick onto another branch is the one that makes commits.
- A comparison lists commits the history doesn't hold; a diff or a page of the history of them
  reads them as any commit that left the branch.
