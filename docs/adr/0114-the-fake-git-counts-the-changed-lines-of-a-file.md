# The fake git counts the changed lines of a file

The fake git of the simulation (`test/gitdesk_world.zig`) knew a change as a path and a kind,
and its diff of a file had no lines: no round could pick a line, commit part of a file or
discard lines ([ADR 0112](0112-the-next-commit-includes-lines-of-a-file.md),
[ADR 0113](0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md)).

- **A change has a number of changed lines,** two to four by its path, or what a partial commit
  or discard left (`Repo.edited`). A file that is no change forgets it, and one changed again
  has its own number.
- **Its diff has them, in one hunk:** the added lines of a new file, the removed lines of a
  deleted one, and for a modified one removed and added lines one after the other between a
  line of context before and after them. A conflicted file has no lines.
- **A patch is counted.** `Git.Apply` to the index adds its changed lines to those the index
  holds of the file (`Repo.partly`); a commit takes them, and the file stays a change with the
  rest, modified, or is no change if none is left. A discard takes them from the file's lines,
  and a modified file with none left is no change. The fake refuses a patch of a file that is no
  change, deleted or conflicted, or of more lines than are left, as git refuses one whose lines
  the file doesn't have, and applies all of it or nothing. Setting the index back forgets what
  it held.

## Considered options

- **The text of each file.** The fake would apply patches as git does, and keep files' content
  through stashes, merges and commits it models by name alone; what the simulation checks, the
  status and the invariants, reads no line of a file.
- **Lines by the seed.** A diff read twice must be the same diff while nothing changed it, or a
  pick made on one would not apply to the next.

## Consequences

- The simulation picks lines and hunks, commits and amends with them and discards them: the
  steps `Git.Apply` of `Op.Commit`, `Op.AmendCommit` and `Op.DiscardChanges` are points it
  reaches.
- The fake can't tell two patches of the same lines apart: one applied twice is refused only
  once the lines are counted out, where git refuses it at once.
- A stash and its pop give a file its own number of lines again.
- `test/fake_git_test.zig` holds the fake and real git to the same status after a commit of some
  lines of a modified and of a new file, and after discards of lines one at a time.
