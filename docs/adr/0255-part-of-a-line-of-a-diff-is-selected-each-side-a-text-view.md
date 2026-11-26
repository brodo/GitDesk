# Part of a line of a diff is selected and copied; each side of the diff is a text view

Someone wants to copy a function's name out of a diff, or the new value of a line. A click on a
line's text selects the whole line, a drag selects whole lines, and Copy copies them; a word or
part of a line can't be selected, so it is copied with the rest of its line and cut down where
it is pasted. Nothing shows where a drag would stop inside a line, as no caret or I-beam is
drawn.

GitHub Desktop selects characters, as a page in a browser does: a drag from the middle of one
line to the middle of another selects just that, a double click a word, and Copy copies the
characters without the signs and the line numbers. In the split layout the selection stays in
the column it starts in. Xcode's comparison view and FileMerge do the same, each side a text
view of its own. Tower's help says nothing of selecting a diff's text.

GitDesk does as GitHub Desktop, Xcode and FileMerge do: part of a line is selected and copied,
by drawing each side of the diff as a text that can be selected, its gutter beside it, in place
of a table of rows of labels. The core already holds a selection by the character, so a match
of Find in the diff (issue 610666b) and a selection of characters are the same thing to it.

## Decision

- **Each side of the diff is one text view,** as Xcode and FileMerge draw it: the unified layout
  one, the split layout one per side. TextKit lays out the lines' text, and selects, copies,
  finds (the platform's Find bar, ⌘F, ⌘G) and makes the text accessible by itself.
- **What is not text is drawn beside or under the text, line by line:** the gutter with its line
  numbers and its check column, the tints of a line's kind and of the part that changed, the
  controls of a hunk's header and of the row after the last hunk, and the gaps where a side has
  no line.
- **The selection stays the core's.** The shell sends the characters a text view selects, as
  places of the unified rows: a row and a byte of its text, converted from the text view's UTF-16
  offsets (`diff.text.select`, `DiffTextSelection`), and draws the selection the core gives back
  (`DiffRow.selected`). A copy is the core's words of it (`diff.copy`), without the signs and the
  numbers, one side's lines in the split layout.
- **A long diff is laid out as it scrolls,** by the text view, in place of the table's rows read
  200 at a time.

## Considered options

- **Whole lines, on the table of rows of labels.** Nothing more to build. Part of a line can't
  be copied, and Find can show its match only by tinting the whole line, or by tinting the match
  inside the line's label, which can't be selected.
- **Each row's label made selectable.** Cheap, but a selection ends at its row, only one row can
  hold one, and the label takes the focus from the diff: a drag over lines selects nothing.
- **The selection is the shell's alone, and `diff.copy` carries the text.** The platform's text
  selection is the shell's by nature, but what a copy holds (no signs, no numbers, one side's
  lines) is logic, which is the core's; and Find needs the core to show a match on a row, which
  is a selection too.
- **Copy the whole diff only, from Select All, as Desktop's own copy handler does.** Desktop
  writes the clipboard itself only for a selection of all; any other copy is the browser's.

## Consequences

- To undo: a new drawing of the diff's pane in the macOS shell goes back to the table of rows;
  the core and what a shell sends it stay as they are, since a selection already names a
  character within a line. Nothing on disk, no log, no setting a shell passes and no world of
  the simulator changes.
- The diff's pane, the largest view of the shell, is drawn anew: its rows, its cells, the
  gestures of the gutter, the controls of the headers and the reading of rows as they scroll.
- The conventions of selecting and copying a diff's text follow a text view's: a double click
  selects a word, a triple click a line, and a selection is tinted as the platform tints one.
