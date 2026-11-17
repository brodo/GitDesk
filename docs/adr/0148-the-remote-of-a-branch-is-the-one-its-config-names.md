# The remote of a branch is the one its config names

Fetching, pulling and pushing a branch use the remote `branch.<name>.remote` names, else
`origin`, else the first there is (`src/exec/remote.zig`). The status named the remote of the
branch's upstream with `%(upstream:remotename)`, which is empty unless git's config names both
a remote and a branch to merge (`branch.<name>.merge`): a branch with a remote and no branch to
merge was said to use `origin`, while the commands used its own remote.

- **The remote of a branch is the one `branch.<name>.remote` names,** with a branch to merge or
  without one, and the last value where the config names several, as git reads it; else
  `origin`, else the first there is. The remote `.`, the repository itself, is none. A detached
  HEAD has no branch, and uses `origin`, else the first.
- **The status reads it as the commands do:** `git config --null --get-regexp` of
  `branch.*.remote`, beside the other reads of the snapshot, and `Status.remoteName` is the
  remote the branch's fetch, pull and push use.
- **A push uses the same remote.** `branch.<name>.pushRemote` and `remote.pushDefault` are not
  read: GitDesk names one remote for a branch, which the toolbar words.

## Considered options

- **`%(push:remotename)` of `git for-each-ref`.** It reads `pushRemote` and `pushDefault`, so it
  names where a plain `git push` would go, but fetch and pull use another remote then, and the
  status has one name for all three.
- **`git config --get branch.<name>.remote` after the status.** It needs the branch the status
  reads first, so it would run after it; the read of every branch's remote runs beside it.

## Consequences

- `src/exec/status.zig` reads the remotes of the branches from git's config; its
  `git for-each-ref` reads no `%(upstream:remotename)`.
- `test/exec_test.zig` checks the remote of a branch with a remote and no branch to merge, and
  that its fetch goes there.
- The fake git has one remote per repository, so it is unchanged.
