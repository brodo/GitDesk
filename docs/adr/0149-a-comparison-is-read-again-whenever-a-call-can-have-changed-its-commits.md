# A comparison is read again whenever a call can have changed its commits

A comparison of the current branch with another was read again only after a merge from it
([ADR 0116](0116-a-comparison-lists-its-commits-as-the-history-does.md)). A commit, an amend, an
undone commit, a pull, a rebase, a cherry-pick, a revert, a reset, a reorder or a squash, and a
change from outside that a refresh reads, change the commits of one branch or of both, and left
the tabs listing what was there before, with counts and a merge button to match.

- **A call that can change the commits of a branch reads the comparison again** after its status
  and the diff shown, where it reads one, while a comparison is asked for: `Op.Commit`, `Op.AmendCommit`,
  `Op.UndoCommit`, `Op.ResetToCommit`, `Op.Pull`, `Op.Merge`, `Op.Rebase`, `Op.CherryPick`,
  `Op.RevertCommit`, `Op.ContinueOperation`, `Op.AbortOperation`, `Op.ReorderCommits`,
  `Op.SquashCommits` and `Op.RefreshStatus`. Each lists `Git.Compare` among its effects, and the
  app core asks for it after the status of a call of any operation that does but
  `Op.LoadCompare`, whose own read it is.
- **Whether the command failed or not:** a cherry-pick of several commits that stops at the
  second has made the first, and the status after a failure is read too.
- **A comparison that fails to read is kept as it was,** and the call ends as its commands did,
  as the diff that is shown is.
- A switch of the branch ends the comparison, so a call that switches reads none.
- A fetch reads none: the branches to compare with are the repository's own, which a fetch
  leaves.

## Considered options

- **After a merge from the comparison alone.** The comparison went stale after every other call
  that moves a branch.
- **After every call that reads the status.** A push, a stash, a tag or a change of a file moves
  no commit of a local branch, and the comparison would be read for nothing.
- **When the history is shown again.** A comparison stays on screen while a commit or a pull of
  the toolbar runs, and would stay stale there.

## Consequences

- `src/machine.zig` lists `Git.Compare` among the effects of the operations above;
  `src/app/steps.zig` reads the comparison again after the status of a call of any operation
  that lists it.
- `test/journey_history.zig` reads it again after a commit, a refresh and a merge that failed.
- [ADR 0116](0116-a-comparison-lists-its-commits-as-the-history-does.md) says the same.
