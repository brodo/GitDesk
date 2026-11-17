# Picked lines are a patch the app core builds and git applies

A commit asked for `Git.ResetIndex`, `Git.Add` of the files it includes and `Git.Commit`: it
took files whole. Lines included in part
([ADR 0112](0112-the-next-commit-includes-lines-of-a-file.md)) have to reach the index without
the rest of their file, and a discard from the gutter's menu has to take lines out of the
working tree without the others; both failed with `Git.Failed` before any step. GitDesk leaves
nothing in the index between its calls
([ADR 0071](0071-the-status-names-why-files-are-conflicted.md)), but a commit whose command
failed after `Git.Add` left the files it added there.

- **The app core builds the patch, as hunks of lines.** A `FilePatch` is a file's path and the
  hunks of its diff against the last commit, with the numbers git reads. For the index, the
  picked lines stay changes, a removed line that is not picked stays as context, and an added
  one is left out: the old side is the last commit's. For a discard, the picked lines stay
  changes, an added line that is not picked stays as context, and a removed one is left out:
  the new side is the working tree's. A hunk without a picked line is left out, and the starts
  of the hunks after one are moved by the lines it adds or removes. A file's last line without
  a line break, made context while lines of the other side follow it, becomes a removed and an
  added line, so that it gets its break where it is no longer last (`src/app/lines.zig`).
- **`Git.Apply` applies it,** with a `Patch`: its files, and its `action`. `stage` adds it to the
  index with `git apply --cached`, after `git add --intent-to-add` of its files, which adds a
  file git doesn't track with no lines and leaves a tracked one alone; `discard` takes it back
  out of the working tree with `git apply --reverse`. The executor writes the patch to the file
  `GITDESK_PATCH` of the git folder, which `git rev-parse --git-path` names, with each path in
  double quotes, a quote, a backslash and a control character escaped, and deletes it after.
  git applies all of it or nothing, and refuses lines a file doesn't have any more: a commit or
  a discard of lines read before the last commit or the file changed fails with git's words.
- **A commit takes the lines its request holds.** `CommitRequest.lines` holds the patch of each
  file included in part, built from its hunks as they were read last, and `paths` the files
  included whole. The steps are `Git.ResetIndex`, `Git.Add {paths}` if there are any,
  `Git.Apply {lines, stage}` if there are any, `Git.Commit` and `Git.Status`. An amend and the
  commit's options go as with whole files. While an operation waits the index is kept, no line
  is picked, and every file is included whole.
- **A discard of lines takes the lines its request holds.** `DiscardRequest.lines` is the patch
  of the changed lines of the rows the gutter's menu names, or of the hunk of the row `from`
  with `wholeHunk`, built from the diff shown; rows without a changed line are refused with
  `Input.Invalid`, and rows that hold every changed line of the file discard the file. The step
  is `Git.Apply {discard}`, and the index stays as it is.
- **A commit that fails sets the index back.** Once `Git.Add`, `Git.Apply` or `Git.Commit`
  fails, or the model refuses the next command after the commit began to fill the index
  ([ADR 0107](0107-no-commit-is-offered-while-files-are-conflicted.md)), the step after it is
  `Git.ResetIndex`, then the status; the call fails with the first error, also when the reset
  fails. A commit that keeps the index of an operation sets nothing back.

## Considered options

- **A blob the executor makes, with `git update-index --cacheinfo`.** The executor would read the
  file of the last commit and of the working tree and put the picked lines together itself:
  the line breaks of the last line, the mode of a new file and the check that the lines are
  still there would be its own, where `git apply` has them.
- **The selection in the request, the patch the executor's.** The executor would decide what a
  pick means; it runs one effect and decides nothing.
- **The patch on git's standard input.** The runner of git has no input for a child; a file of
  the git folder needs none, and the calls of a repository that change it run one at a time.
- **The diff read again by the executor, the lines named by number.** It would apply lines the
  user didn't see if the file changed since its diff was read; a patch of the lines seen fails
  then.
- **Leave a failed commit's index to the next commit.** The next `Git.ResetIndex` would set it
  back, but a terminal, a stash and a status read between would see a commit half made.

## Consequences

- `src/machine.zig` has the effect `Git.Apply` with `Patch`; `Op.Commit`, `Op.AmendCommit` and
  `Op.DiscardChanges` list it. `src/exec/changes.zig` runs it.
- The text of a line is what the parser of a patch read: a line that is not UTF-8 had its bytes
  replaced, and its patch doesn't apply, so no line of its file is picked
  ([ADR 0150](0150-no-line-is-picked-in-a-file-whose-lines-are-not-utf-8.md)).
- A commit of lines of a file git doesn't track makes it a tracked file with those lines; the
  others are a change of it, as git shows them.
- `test/exec_test.zig` commits and discards picked lines against real git: in a hunk and across
  hunks, of a new file, of a file without its last line break, of CRLF lines and with an amend,
  and a patch git refuses. `test/journey_changes.zig` checks the steps, and the index set back
  after a command fails.
