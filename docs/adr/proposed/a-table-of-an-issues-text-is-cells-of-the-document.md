# A table of an issue's text is cells of the document

## What a person sees

**What happens now.** A table in an issue's description or in a comment stands as its Markdown
source, pipes and dashes in the monospaced font, where the text is read and where it is edited.

**What GitHub Desktop and Tower do.** Neither has issues. GitHub's page of an issue draws a
table as a grid, its header row bold and each column aligned as its delimiter row says; Notes
and Pages draw and edit a grid.

**What is recommended.** A table that is read is drawn as a grid: a header row, its rows, each
column aligned left, centre or right as written, and a cell's text with its bold, italic, code
and links. What is stored stays the Markdown of the table, and a table nobody changed stays byte
for byte as it was. How a table is edited, as a grid or as its source, is a choice of each shell
and of its own step: the document carries the cells either way.

**What it costs to undo.** The stored text is Markdown before and after. What goes is one kind
of block and three of its fields in the C ABI's document, and the parser's reading of a table: a
table is an opaque block again, and each shell draws its source.

## Decision

- **The core reads a table as GitHub's extension defines it:** a header row, a delimiter row of
  as many cells, and the rows after it, up to a blank line or the start of another block. A row
  with fewer cells than the header is filled with empty ones, and what it has more is left out,
  as a forge draws it. What the parser is not sure of stays an opaque block.
- **A table is its cells, each a block, in the order of the text:** the header row's from the
  left, then each row's. The document stays a list, with no list within a block.
- **A cell is a block of the kind `tableCell`.** It has its row, 0 for the header's, its column
  from 0, the alignment of its column (none, left, centre, right, an enum), and its runs. A cell
  whose row and column are 0 starts a table. A cell holds runs alone: a line break in it is read
  from and written as `<br>`, and a pipe in it as `\|`.
- **A table is in a list or in a quote as a paragraph is:** its cells have the depths.
- **Every cell of a table names the same block it was read from,** the table. The core writes
  the table as it was read where every cell is as it was read and the rows and columns are as
  many, and anew where one differs: one row a line, a cell padded with one space, the delimiter
  row as `---`, `:---`, `:---:` or `---:`.
- **A shell that edits plain Markdown** reports a table within its one opaque block, as today.

## The machine and the types

- `BlockKind.tableCell`; `Block.row`, `Block.column`, `Block.columnAlign` of the new enum
  `ColumnAlign { none, left, center, right }`, each 0 or `none` for any other block.
- `gitdesk.h`: `GD_BlockKind_tableCell`, and `row`, `column`, `columnAlign` in `gd_Block`.
- `src/markdown/`: the reading and the writing of a table, with the examples of
  [GitHub's specification](https://github.github.com/gfm/#tables-extension-) as its tests.
- The simulation's candidates for a document field hold cells.

## Considered options

- **A table as one block with rows of cells of runs:** what a table is. The C ABI would carry a
  list of lists of lists within a block, for one kind alone. A shell that draws a table as a
  view of its own gathers the cells that follow each other into it, which the row and the
  column of each make a loop of a few lines.
- **A block that starts a table, with its number of columns and its alignments, before its
  cells:** the alignments in one place. A block without text that a shell must not draw as a
  paragraph, and a second way to say how many columns there are, which can disagree with the
  cells.
- **The shell reads the opaque block's source into a grid:** no change to the document. Each
  shell would parse Markdown, which is the core's, and each would do it its own way.
- **A row names the line it was read from,** so that a row nobody edited is written as read:
  less of an edited table changes in a diff. A column added or removed rewrites every row
  anyway, and the padding that lined the pipes up would hold for some rows and not for others.

## Consequences

- To undo: the kind and its three fields leave the document and the header, and the parser
  reads a table as an opaque block. No stored text changes.
- A table one cell of which was edited is written anew whole: the padding that lined its pipes
  up goes, and a diff of the text shows every line of it.
- The macOS shell draws a table as a view of its own that stands in the text at the place of
  one character, with a text view per cell, where the text is read and where it is edited. Two
  spikes compared it with AppKit's text tables: the view fits its columns to their content,
  breaks no word and scrolls a wide table sideways, which a text table does not. Its costs: a
  selection is within one cell or takes the whole table, the find bar needs a client of the
  shell's own, and the code is some 700 lines to read a table and 450 more to edit it.
- [ADR 0303](../0303-an-issues-text-is-a-document-read-from-markdown.md): the document this adds
  to, whose list of what stays source loses the table.
