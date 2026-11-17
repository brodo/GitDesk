# The diff of a file of a merge commit is against its first parent

The list of a merge commit's files is what the merge changed on its first parent: `git show
--diff-merges=first-parent`, so a file the merged branch brought is listed. The diff of one of
those files was read with a plain `git show`, whose diff of a merge is git's dense combined
diff: it leaves out a file that matches one of the parents, so a file the merge brought, which
is the same as on the merged branch, had no lines.

- **The diff of a file of one commit is against its first parent,** a merge commit's too:
  `git show --diff-merges=first-parent`, as its list of files is read. A file the list names
  has the lines that differ from the first parent; the first commit of a repository is against
  nothing.
- The diff of a file of several commits is from before the oldest to the newest.

## Considered options

- **The combined diff,** git's default for `git show`. It shows a line once per parent it differs
  from, with a column of signs for each; a file that matches one parent has none, which is the
  file the list shows. Neither the rows of `DiffView` nor a shell has a column per parent.
- **Against each parent,** a diff per parent beside each other. The list of files is of the first
  parent alone, the view shows one diff, and a merge brings what the branch had: against the
  branch merged in, a file it brought shows no change.

## Consequences

- `src/exec/changes.zig` reads the diff of a file of one commit with
  `--diff-merges=first-parent`, which git has since 2.31, as the list of files does.
- `test/exec_test.zig` reads the diff of a file a merge brought.
