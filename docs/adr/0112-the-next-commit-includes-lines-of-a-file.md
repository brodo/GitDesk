# The next commit includes lines of a file

The changes view offered `diff.line.toggleInclude` and `diff.hunk.toggleInclude`, and the model
kept only which files were left out of the next commit: a toggle of a line changed nothing, and
a row of the diff said nothing of the commit. GitHub Desktop, the reference for what a user
sees, lets the gutter of a diff include and leave out single lines and hunks, shows a file
whose lines are partly included with a mixed checkbox, and turns the gutter off while white
space is hidden.

- **The app core keeps the lines of a file included in part.** `App.partial` holds, per file of
  which some changed lines are included and others not, the hunks of its diff as it was read
  last, whether each line is picked, and the default: what the file's lines were before one was
  picked, all included or none. A file is in `excluded`, in `partial`, or included whole, never
  in two. A pick that comes to all lines or none makes the file whole again, included or left
  out (`App.pickLines`).
- **A file, a hunk and a row say how much is included,** as `Inclusion`: `all`, `some` or
  `none`. `FileChange.inclusion` is the file's checkbox, and says whether the next commit
  includes any of it
  ([ADR 0194](0194-a-changed-file-says-how-much-is-included-once.md)). A `DiffRow` of the changes view has `inclusion`, `all` or `none` for an added
  or a removed line, how many of its changed lines for the header of a hunk, and null for a line
  of context; and `toggles`, whether a click in its gutter toggles it. A diff of the history or
  the stash says nothing of the commit: null and false. `ChangesModel.includeAll` is `on` only
  while every file is included whole.
- **Rows are named by their place in the list `diffLines`, the first being 1.** `LineRange.from`
  and `to`, of `diff.line.toggleInclude` and `diff.gutter.contextMenu`, are rows, as a shell has
  them: a removed line has no number in the new file and an added one none in the old, so a
  line number names no row of both. `diff.hunk.toggleInclude` names a hunk by its index.
- **A toggle follows the gutter of GitHub Desktop.** A line's click picks it or leaves it out;
  rows dragged over follow the first changed line among them, all picked if it was not, all
  left out if it was; a hunk is included whole unless it is, and then left out. A file's
  checkbox includes the file whole unless it is included whole, and then leaves it out; the
  checkbox of all files includes every file whole unless each is. A toggle that names a file
  whose diff is not shown with lines to pick, or rows or a hunk the diff hasn't, is refused with
  `Input.Invalid` (ADR 0038).
- **Lines can be picked in the diff of a change, shown in the changes view, of a file that is
  new or modified and not conflicted, with lines changed, while no operation waits and white
  space is shown.** The state says so with `selection.diffSelectable`, and the condition
  `diffSelectable` offers the line and hunk toggles and the gutter's menu by it and the view;
  `DiffView.selectable` says the same to a shell. A binary file, one beyond the cap and one
  without a changed line have no lines; a renamed file is a deleted and a new one in the status;
  a deleted file is included whole, and so is one with a line that is not UTF-8
  ([ADR 0150](0150-no-line-is-picked-in-a-file-whose-lines-are-not-utf-8.md)); while white
  space is hidden the rows keep saying what is
  included, as GitHub Desktop keeps the selection, and nothing toggles.
- **A file that changes keeps its picks by line.** When the diff of a file included in part is
  read again, by a refresh, an operation or another selection of it, each changed line keeps its
  pick if the old diff had a changed line of its kind and text with as many such lines before
  it; another line takes the default. A diff without lines includes the file whole. A status in
  which the file is no change, is deleted or conflicted, or in which an operation waits, includes
  it whole, and a commit includes every file whole after it.

## Considered options

- **Rows by their index from 0, as `slice` counts them.** The check of `src/app/check.zig` holds
  every `from` and `to` to count from 1, a line number and a page offset alike; one rule is
  simpler than an exception for one payload.
- **Lines by their numbers in the old or the new file.** A removed and an added line can have
  the same number, and a payload would need the side too; a shell has rows.
- **The selection by the index of a line in the diff,** as GitHub Desktop keeps it. A line
  added above shifts every index, and a picked line would name another one.
- **The selection by a line's number and text.** A line added above shifts the numbers of the
  added lines, and the picks of the lines under it are lost; its text and its place among lines
  of the same text survive that.
- **A bool pair per file, `included` and `partial`.** Three states in four values; an enum says
  the three.
- **Keep the picks of a file in a conflict or during an operation.** The index holds the result
  of the operation, and a commit adds whole files to it; the picks would show what no commit
  takes.
- **Reset the picks when white space is hidden.** The rows are those of the same diff, and the
  user would lose what they picked by looking at it another way.

## Consequences

- `src/types.zig` has `Inclusion`, `FileChange.inclusion`, `DiffRow.inclusion` and `toggles`,
  `DiffView.selectable` and `Selection.diffSelectable`. The C header has them as fields added to
  their structs.
- `src/app/lines.zig` holds the picks and what is done with them, without IO: rows to lines,
  toggles, the picks of a diff read again, and the patches of
  [ADR 0113](0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md).
- `src/machine.zig` has the condition `diffSelectable`; the menu of the gutter opens only where
  lines can be picked, so `conflicts.view` from that menu needs an operation to start from
  outside while it is open, and the simulation lists it as a point its budget doesn't reach.
- A discard confirmed from the gutter's menu names rows of the diff shown when it is confirmed.
- `test/journey_changes.zig` checks the toggles, the inclusion of rows, hunks and files, a diff
  read again, and the files and states where no line is picked.
