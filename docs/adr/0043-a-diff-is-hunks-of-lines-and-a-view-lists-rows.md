# A diff is hunks of lines, and a view lists rows

The lines of a diff have a type in the machine. A diff is of one file.

- **The result and the model hold hunks.** `Op.LoadDiff` returns a `LoadedDiff`: the path, whether
  it can be expanded, its `content` (`text`, `binary` or `tooLong`) and its `hunks`. A `DiffHunk`
  has its `header` as git wrote it, where it starts in the old and the new file, how many lines
  of each it holds, and its `lines`. A `DiffLine` has a `kind` (`context`, `added`, `removed`),
  its number in the old and in the new file, where it has one, its text without the sign, and
  whether the file ends with it without a line break. The app core keeps the diff that is shown.
- **A view lists rows.** The view model of `ChangesView` carries `diff.lines`: how many rows the
  diff is and the first 200 of them. A `DiffRow` is the header of a hunk or one of its lines,
  with the index of its hunk. The list `diffLines` of `ChangesView` has every row for `slice`.
- **Only the diff of one file has lines.** The diff of commits without a file is a patch of
  several files; it has no hunks and can't be expanded.
- **Expanding names lines, not a hunk.** `diff.expand` names a hunk and a direction. The app core
  works out which lines of the new file the diff shows afterwards: every hunk as it is, and the
  one named grown by 20 lines up, down or both ways. The request carries them as `shown`. The
  executor reads the patch of the whole file and cuts the hunks out of it: every change, three
  lines of context around it, and the lines of `shown`. It says the diff can be expanded while a
  line of the file is left out.
- **What is not UTF-8 in a line is replaced** by the executor, since a string of the ABI is UTF-8.

## Considered options

- **Rows in the result.** The executor would flatten the hunks. But expanding reads where each
  hunk starts and ends, and a partial commit will name hunks and lines: the app core needs the
  structure, and the flat list is one view of it.
- **Hunks in the view model.** A shell would get lists in a list and flatten them itself, and
  `slice` has one list of items to give a window of. A virtualized list wants rows.
- **The patch as text.** One string is the least to pass, and each of the three shells would
  parse it.
- **The hunk and the direction in the request.** The executor would have to know how the diff
  is shown now, which a request doesn't say: the same hunk index means other lines after each
  expansion. With the lines in the request the executor needs nothing but the request, and a
  refresh asks for the diff as it is shown with the same request.
- **More context for the whole patch** (`-U20`), as before. It ignores which hunk was meant and
  grows every hunk at once.
- **A diff of several files.** Files of hunks of lines would be the whole shape of a patch. No
  view lists the files of a commit yet, and a view shows the diff of one file at a time.

## Consequences

- A header the executor makes for a hunk it cut out has no function name after the second `@@`.
- An expansion reads the whole file's patch, up to the cap of 4 MiB; beyond it the diff is
  `tooLong` and has no lines.
- Whether a hunk can still grow in one direction is not said: `canExpand` is of the whole diff.
