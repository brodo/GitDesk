# The fake git counts the changed lines of a file

The fake git of the simulation (`test/gitdesk_world.zig`) knew a change as a path and a kind,
and its diff of a file had no lines: no round could pick a line, commit part of a file or
discard lines ([ADR 0112](0112-the-next-commit-includes-lines-of-a-file.md),
[ADR 0113](0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md)).

- **A change holds which of its lines changed, by number**
  ([ADR 0159](0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)): the first two
  to four by its path, or what a partial commit or discard left (`Repo.edited`). A file that is
  no change forgets them, and one changed again has its own. A write of a file the index holds
  as it is adds a line the index doesn't hold.
- **Its diff has them, in one hunk:** the added lines of a new file, the removed lines of a
  deleted one, and for a modified one a removed line for an odd number and an added one for an
  even number, between a line of context before and after them. Each changed line says its
  number. A conflicted file has no lines.
- **A patch names its lines by number.** `Git.Apply` to the index adds the lines of the patch to
  those the index holds of the file (`Repo.partly`); a commit takes them, and the file stays a
  change with the rest, modified, or is no change if none is left. A discard takes them from the
  file's lines, and a modified file with none left is no change. The fake refuses a patch of a
  file that is no change, deleted or conflicted, of a line the file doesn't have, or, to the
  index, of a line the index already holds, as git refuses a patch that doesn't apply; it
  applies all of it or nothing. Setting the index back forgets what it held.

## Considered options

- **The text of each file.** The fake would apply patches as git does, and keep files' content
  through stashes, merges and commits it models by name alone; what the simulation checks, the
  status and the invariants, reads no line of a file.
- **Lines by the seed.** A diff read twice must be the same diff while nothing changed it, or a
  pick made on one would not apply to the next.
- **A number of changed lines**, which a patch is counted against: two patches of the same
  lines are not told apart, and the second is refused only once the lines are counted out.

## Consequences

- The simulation picks lines and hunks, commits and amends with them and discards them: the
  steps `Git.Apply` of `Op.Commit`, `Op.AmendCommit` and `Op.DiscardChanges` are points it
  reaches.
- A stash and its pop give a file its own lines again.
- `test/fake_git_test.zig` holds the fake and real git to the same status after a commit of some
  lines of a modified and of a new file, and after discards of lines one at a time, and to the
  same refusal of a patch of lines the index already holds.
