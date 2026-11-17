# No line is picked in a file whose lines are not UTF-8

The text of a line of a diff is UTF-8: the parser of a patch replaces each byte that is not with
U+FFFD, so a view can show it. Picked lines are a patch the app core builds from that text
([ADR 0113](0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md)): in a file
with a line in Latin-1, say, the patch names a line the file doesn't have, and git refuses it.
A commit of picked lines of such a file failed, and so did a discard of its lines.

- **A diff says when a line of it is not UTF-8:** `LoadedDiff.notUtf8`, which the executor of
  `Git.Diff` sets when the parser replaced a byte of a line of the file. The header of a hunk is
  no line of the file and counts for nothing.
- **No line of such a diff can be picked or discarded on its own:** `App.selectableDiff` is null
  for it, so `selection.diffSelectable` and `DiffView.selectable` are false, the gutter offers
  nothing, and the file is included or left out whole, as a binary file is.
- **A file included in part whose diff, read again, is not UTF-8 is included whole,** as one
  whose diff has no lines.
- An expanded diff is cut out of the patch of the whole file, so a line that is not UTF-8
  anywhere in the file makes it not selectable, shown or not.

## Considered options

- **Keep the bytes of a line beside its text,** for the patch. Every `DiffLine` would cross the
  C ABI with a second copy of its text where it differs, the app core would carry it into
  `FilePatch`, and a shell would show one and the core apply the other.
- **Read the diff in the file's encoding.** git doesn't know it, and neither does the core.
- **Let the commit fail with git's words.** The user picks lines that can never be committed,
  and learns it only after the commit.

## Consequences

- `src/types.zig` has `LoadedDiff.notUtf8`; `src/exec/patch.zig` says when it replaced a byte,
  and `src/exec/changes.zig` passes it on; `App.selectableDiff` reads it.
- `test/exec_test.zig` reads such a diff and shows that the patch of its text doesn't apply;
  `test/journey_changes.zig` checks that its lines can't be picked and its file is included
  whole.
- [ADR 0113](0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md) says the same.
