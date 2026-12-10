# An issue's text is a document the core reads from Markdown and writes back

## What a person sees

**What happens now.** An issue's description, a comment and the description of New Issue are
written in a plain text view, in the system font. What is typed is the Markdown that is stored:
a heading is typed as `## `, bold as `**…**`, and the marks stay visible. A description and a
comment that are read show the same marks, as plain text.

**What GitHub Desktop and Tower do.** Neither has issues. GitHub's page of an issue has a
Markdown field with a toolbar that inserts the marks and a Preview tab; Notes, Mail and Pages
edit rich text in place, with ⌘B and ⌘I, and show no marks.

**What is recommended.** The text is edited as it looks, in the platform's own text view: a
heading is large, bold is bold, a list has its bullets, a link is a link, code is in the
monospaced font. ⌘B, ⌘I and the Format menu set them. What is stored stays Markdown, and a text
nobody changed stays byte for byte as it was: a paragraph that was not edited is written back as
it was read. What the editor doesn't know, a table, an image, HTML, stands in the text as its
Markdown source, in the monospaced font, and can be edited as such. A description and a comment
that are read are drawn the same way, so what was written looks the same after Save.

The editor knows:

| In the text | As Markdown |
|---|---|
| a paragraph, with line breaks | text; a break is a backslash at the line's end |
| a heading of level 1 to 6 | `#` to `######` (one underlined with `===` or `---` is read too) |
| a bullet list and a numbered list, nested | `-`, `1.`, indented under the item above |
| a task of a list, done or not | `- [ ]`, `- [x]` |
| a quote, which may hold the above | `>` |
| a code block, with its language | three backticks (an indented one is read too) |
| a line that divides | `---` |
| bold, italic, struck through, code | `**a**`, `*a*`, `~~a~~`, `` `a` `` |
| a link with its address, and a bare address | `[a](url)`, `<url>`, `https://…` |

Everything else stays its source: a table, an image, HTML, a footnote, a link by reference and
its definition, and a paragraph that holds one of them inline.

**What it costs to undo.** The stored text is Markdown before and after, so no issue changes
its format: a GitDesk without the editor reads every text a GitDesk with it wrote. What goes is
the C ABI's document, which each shell that draws it reads and writes, and the core's parser.
A block that was edited is written in the editor's one spelling (`*a*`, `-`, `#`), which a
person who wrote `_a_` in that paragraph sees in a diff of the text; that is not taken back.

## Decision

- **The core reads Markdown with a parser of its own, written in Zig,** in `src/markdown/`. It
  is pure: it takes a text and gives a document, and takes a document and gives a text, with no
  executor and no call. It reads the constructs of the table above as
  [CommonMark 0.31](https://spec.commonmark.org/0.31.2/) and GitHub's extensions for a task and
  for text struck through define them; whatever else a line starts, and whatever it is not sure
  of, is an opaque block. Its tests hold the examples of the specification for each construct it
  knows.
- **A document is a list of blocks, in the text's order,** not a tree: a block says how deep it
  is in lists and in quotes. A text view's paragraphs and a terminal's lines are lists too.
- **A block is** a paragraph, a heading, a list item, a code block, a rule or an opaque block,
  an enum. It has its level (a heading's 1 to 6), its depth in lists and its depth in quotes, a
  list item's marker (bullet, number, task, task done, an enum) and number, a code block's
  language, and its runs. An opaque block and a code block have one run, their text.
- **A run is** a text with its styles: bold, italic, struck through, code, each a flag, and a
  link's address, empty for none.
- **A block names the block it was read from,** by its place in the text as read, or none for a
  block the person made. The shell keeps that with the paragraph it draws and gives it back;
  it says nothing of whether the block was edited.
- **The core writes a block as it was read where its content is as it was read,** and anew
  where it differs or is new: it reads the stored text again and compares. An opaque block is
  written as its text. Blocks are joined as they were, by the blank lines between them, and new
  ones by one blank line.
- **The form of an issue's text holds the document,** in place of its text: the shell reports
  it as the person edits, as it reports a field's text, and Save, Comment and Create Issue write
  what the form holds. What the core says of the text, that it is empty, that the description
  changed since the edit began, it says of the document.
- **A model keeps the text as Markdown beside its document.** A shell draws one of them: the
  macOS shell the document; the terminal shell the Markdown, which it edits as plain text and
  reports as a document of one opaque block.
- **The shell of Windows and Linux edits the Markdown as plain text** until its text entry
  holds runs: dvui's `TextEntryWidget` is one buffer of bytes in one style, with spans drawn in
  other styles over it, and no style a person sets. It draws the document where a text is read.

## The machine and the types

- `src/markdown/`: `Document`, `Block`, `BlockKind`, `ListMarker`, `Run` in `src/types/`, by
  their role; `read(gpa, text) !Document` and `write(gpa, document, as_read: []const u8) ![]u8`.
  The layers' rules let the app core import it and nothing else.
- `IssueForm` and the form of New Issue: `description` and `comment` are a `Document`.
  `IssueDetailModel.description` and `IssueCommentItem.text` stay, and get `document` beside.
- `gitdesk.h` carries a document as it carries a list of structs with lists: `gd_Document` with
  `blocks` and `blocks_len`, `gd_Block` with `kind`, `level`, `listDepth`, `quoteDepth`,
  `marker`, `number`, `language`, `readFrom`, `has_readFrom`, `runs`, `runs_len`, and `gd_Run`
  with `text`, `bold`, `italic`, `strike`, `code`, `link`.
- The completion of a word in an issue's text (`#`, `c:`) takes the text before the caret
  within its block, as the shell reports it, and inserts text into the block.

## Considered options

- **md4c, a copy under `third_party/`:** a complete CommonMark parser in C, fast and small. It
  calls back per block and span without the place of a block in the source, which the write of
  an unedited block needs; the core would link C, which the executors alone do, or the reading
  would be a call of an executor, where it is a pure function the journeys and the simulation
  run thousands of times.
- **cmark or cmark-gfm under `third_party/`:** it names each block's lines. The same cost of C
  in the core, for a tree that holds far more than the editor knows.
- **The parser of Zig's own docs** (`lib/docs/wasm/markdown/`), copied: Zig, MIT, some 3000
  lines. It reads a dialect of its own, says where it leaves CommonMark, keeps no place of a
  block in the source and has no opaque block: a table and what it doesn't know become
  paragraphs.
- **A document as a tree** (a quote that holds a list that holds paragraphs): what Markdown is.
  Each shell would flatten it to draw it and build it again to report it, and the C ABI would
  carry lists within lists of the same type. The depths say the same for what the editor knows.
- **The shell says which blocks were edited:** a flag a shell can get wrong, and logic outside
  the core. The core compares, as it has the text as read.
- **The whole text written anew on Save:** every `_a_` becomes `*a*` and every `*` bullet a `-`
  in a description where one word changed, and a mirror on a forge shows the whole text edited.
- **The core owns the edit,** a shell reporting each keystroke and selection: works against
  the native text view, whose typing, selection, undo and input methods are the platform's.
- **The document only in Save's payload,** the form holding nothing while the person types:
  the core could not say that a comment is empty or keep what was typed while another issue is
  shown, which it does for the plain text.
- **A text that is read stays plain:** the marks a person never typed would show after Save.

## Consequences

- To undo: the fields of the forms become texts again and the models lose `document`; the
  shells' fields become plain text views. No stored text changes.
- The parser is GitDesk's to keep in line with CommonMark for what it knows. Where it reads a
  construct otherwise than a forge, the forge's page and the editor differ; an opaque block is
  what it falls back to.
- A text with a reference link, a table or HTML in most paragraphs is mostly source in the
  editor.
- `docs/ux/macos-conventions.md` (A text edited in place, A comment field under a text) says
  how the editor is drawn, written from Apple's pages before it is built; the read text drawn
  from the document is a step of its own.
- [ADR 0006](index.md#0006): the C ABI it adds to.
