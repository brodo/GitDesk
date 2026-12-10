//! A text of Markdown as a document: a list of blocks in the text's order, each with runs of
//! styled text, which `src/markdown/` reads from Markdown
//! (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).

/// A text as blocks, in the text's order. Containers are not blocks of their own: a block says how
/// deep it is in lists and in quotes, and a quote holds lists, never a list a quote.
pub const Document = struct {
    blocks: []const Block = &.{},
};

pub const BlockKind = enum {
    paragraph,
    heading,
    /// The first paragraph of a list's item, with its marker; a paragraph of the item after it is
    /// a paragraph as deep in lists.
    listItem,
    codeBlock,
    /// A line that divides: a thematic break.
    rule,
    /// What the editor doesn't know, an image, HTML, a footnote, a link by reference and its
    /// definition, and a paragraph that holds one inline: its source, lines whole, as the text
    /// has it.
    @"opaque",
    /// A cell of a table, with its row and column
    /// (docs/adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md). A table is its
    /// cells in the order of the text, the header row's from the left, then each row's; a cell
    /// whose row and column are 0 starts one.
    tableCell,
};

pub const ListMarker = enum { bullet, number, task, taskDone };

/// How a table's column is aligned, as its delimiter row says: `---`, `:---`, `:---:`, `---:`.
pub const ColumnAlign = enum { none, left, center, right };

pub const Block = struct {
    kind: BlockKind,
    /// A heading's level, 1 to 6; 0 for any other block.
    level: u32 = 0,
    /// How many lists the block is in: a list item's is 1 in a list, 2 in a list in an item.
    listDepth: u32 = 0,
    /// How many quotes the block is in.
    quoteDepth: u32 = 0,
    /// A list item's marker; `bullet` for any other block.
    marker: ListMarker = .bullet,
    /// A numbered item's number, as a forge shows it: the list's first number and the items
    /// before it; 0 for any other block.
    number: u32 = 0,
    /// A code block's language, the first word of its fence's info; empty for none.
    language: []const u8 = "",
    /// A cell's row, 0 for the header's; 0 for any other block.
    row: u32 = 0,
    /// A cell's column, from 0; 0 for any other block.
    column: u32 = 0,
    /// The alignment of a cell's column; `none` for any other block.
    columnAlign: ColumnAlign = .none,
    /// The block of the text as read that this one is, by its place among the blocks read; null
    /// for a block the person made. Every cell of a table names the table's first cell.
    readFrom: ?u32 = null,
    /// Its text: an opaque block and a code block have one run, their text, or none where it is
    /// empty. A cell's line breaks are line feeds, as a paragraph's are.
    runs: []const Run = &.{},
};

/// A text with its styles. A soft line break reads as a space, a hard one as a line feed.
pub const Run = struct {
    text: []const u8,
    bold: bool = false,
    italic: bool = false,
    strike: bool = false,
    code: bool = false,
    /// The address the text links to; empty for none.
    link: []const u8 = "",
    /// What the text refers to, in the document of an issue's text a model gives to be read: an
    /// issue, a person, a path or a commit the core knows, which a click goes to. `none` in a
    /// document read to be edited, written or reported by a shell.
    reference: ReferenceKind = .none,
    /// What a click on the reference sends: the issue's id, the person's e-mail address, the path
    /// of the file, the commit's sha; empty for none.
    refersTo: []const u8 = "",
};

/// What a run of an issue's text or a part of a commit's message refers to: an issue by `#40`,
/// `gh#40` or its id, a person by `@login`, a file of the repository by its path, as code in an
/// issue's text and as a whole word in a message, a commit by its sha, as completion inserts each
/// (src/app/references.zig, src/app/message.zig).
pub const ReferenceKind = enum { none, issue, person, path, commit };
