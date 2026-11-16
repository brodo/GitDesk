# A squash merge waits as a merge until it is committed

`git merge --squash` puts the changes of a branch in the index and the working tree, writes the
message of the squash to `SQUASH_MSG`, and commits nothing; `Git.Merge` with the strategy
`squash` commits after it, with that message. A squash that conflicts leaves conflicted files,
`SQUASH_MSG` and no `MERGE_HEAD`. Read as conflicts a command left (`conflictsLeft`,
[ADR 0071](0071-the-status-names-why-files-are-conflicted.md)), the status names no operation
once they are resolved: the squash is over before its commit. A commit of the user's then sets
the index back first, and leaves the files the squash added untracked unless the user takes
them. A squash that brings no change commits nothing and leaves `SQUASH_MSG`, which a later
`git commit` in a terminal takes as its message.

- **A squash merge waits for its commit as a merge.** The status executor names `merge` while
  git keeps `SQUASH_MSG` and no file of an operation before it (a rebase, `CHERRY_PICK_HEAD`,
  `MERGE_HEAD`, `REVERT_HEAD`), with or without a conflicted file. While it waits, a commit of
  the user's keeps the index, as during any operation.
- **Continuing commits it with git's message**: `git commit --no-edit`, as a squash that doesn't
  conflict does. With nothing to commit, a `git reset` of the index, which holds what HEAD has,
  ends it. Either removes `SQUASH_MSG`.
- **Giving it up is `git reset --merge`**, as for `conflictsLeft`: the index and the files the
  squash changed are set back, and `SQUASH_MSG` is removed. git has no `merge --abort` without
  `MERGE_HEAD`.
- **A commit of the user's ends it too**: `git commit` removes `SQUASH_MSG`. So do a discard of
  every change (`git reset --hard`) and any reset of the whole index.
- **A squash that brings no change leaves nothing**: the executor resets the index after it,
  which removes `SQUASH_MSG`.

## Considered options

- **Keep `conflictsLeft`.** Nothing offers git's message, the squash's new files are left to be
  added by hand, and `SQUASH_MSG` stays when the files are resolved and discarded one by one.
- **A case of `Operation` of its own, `squash`.** The app core and each shell would word it and
  offer the same as for a merge; the words could say "squash" where they now say "merge". It
  is the better name, and a change of the types, the machine's conditions and the shells, left
  open.
- **Remove `SQUASH_MSG` as a file.** The executors would write into `.git` by a path git keeps
  to itself; a reset does it through git.

## Consequences

- A `SQUASH_MSG` left by a `git merge --squash` in a terminal shows as a merge that waits, until
  it is committed, continued or given up.
- `src/exec/status.zig` looks for `SQUASH_MSG`; `src/exec/conflicts.zig` continues and gives up
  a squash merge; `src/exec/integrate.zig` resets the index after a squash that brings nothing.
- The fake git (`test/gitdesk_world.zig`) names a squash that conflicts a `merge` as git now
  does.
