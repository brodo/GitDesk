# The diff compares by words

## What a person sees

**What happens now.** The diff settings offer two ways to show a diff under "Diff display":
Unified and Split. In both a changed line is drawn twice, the line removed in red and the line
added in green, and where the change removes as many lines as it adds, the part between the two
lines' common start and common end is tinted more. A change of one word in a long line of prose
tints most of the line, and a paragraph that was rewrapped shows as every line removed and every
line added again.

**What GitHub Desktop and Tower do.** Neither has such a mode. GitHub Desktop marks the one part
of a changed line that differs, as GitDesk does
(`getModifiedRows` of `app/src/ui/diff/side-by-side-diff.tsx` in `desktop/desktop`, the row in
[docs/decisions.md](../../decisions.md)), and has no setting for it. Tower draws each changed line
twice too and "highlights the exact words that changed inside it" (Help, *Inspecting Changes*,
"Word-Level Highlighting"), with no mode that draws a changed line once. Git itself has one:
`git diff --word-diff` prints a changed line once, with the words removed and the words added
marked within it.

**What is recommended.** The diff settings offer a third choice under "Diff display", after
Unified and Split: **Words**. In it, the lines of a change are drawn once, as the new file has
them, with the words that were removed tinted red and struck through, and the words that were
added tinted green, in place. A line break that was removed is drawn as "⏎", tinted red, so a
joined line reads as such. A line of context is drawn as in Unified. A change too long to compare
word by word (each side longer than 8 KiB) is drawn as in Unified, its lines removed and then its
lines added. Unified and Split stay as they are: their mark of the part of a line that differs is
GitHub Desktop's.

A word is a run of letters, digits and `_`, a run of white space, or any other character alone.
So `count;` changed to `amount;` marks `count` and `amount` and not the `;`, and a change of white
space alone is marked, where `git diff --word-diff` draws such a line as if it were unchanged.

Picking what the next commit includes still works in Words, by the change: the mark in a row's
gutter stands for every line of the change the row is part of, the lines removed and the lines
added between two lines of context, and a click includes or leaves out all of them; the mark of a
hunk's header stands for the hunk, as now. The mark shows "partly included" where some lines of
the change were picked one by one in Unified or Split. Discard from a row's menu discards its
change. Lines picked in one mode are the same lines in another: switching changes nothing that is
included. To pick a single line of a change, the person switches to Unified or Split.

Copy, Select All and Find work on the text as Words draws it, removed words included.

**Why.** The words are compared from the diff GitDesk has already read: switching to Words reads
nothing again, every line keeps its numbers, and the lines a commit includes are the same in all
three modes. Picking by the change is what can be offered exactly: in Words one row can hold the
words of two removed lines, and the lines a row stands for are not next to each other in the
unified diff. Words is a choice of "Diff display" because it is a third way to draw the same diff,
and Split has no meaning for a line drawn once.

**What it costs to undo.** The diff settings are saved, so Words is saved as a field of its own
beside the layout, which says Unified: an older GitDesk, or a GitDesk without Words, opens the
saved diff settings in Unified, and nothing else of the saved state changes. Taking it out again
deletes the comparison of words, the third list of rows and its drawing in the shell, and leaves
the saved field to be skipped. A log recorded with Words chosen replays on a build without it up to
the message that chose it.

## Decision

1. **`t.Layout` gets a third case, `words`, worded "Words"** (`Layout.text`), offered after
   `unified` and `split` in `DiffSettingsModel.layouts`; `diffSettings.layout.set` takes it as it
   takes the others. The macOS shell's popover draws the radio buttons the model lists, so it
   draws the third with no change to its layout
   ([docs/ux/macos-conventions.md](../../ux/macos-conventions.md), "Sheets, popovers and alerts").
2. **The words are compared in the app core, from the hunks held** (`t.LoadedDiff.hunks`), in
   `src/app/diffs.zig` beside `changedParts`. No executor, effect or request changes, and no world
   of the simulation. A run of changed lines, as `Run` finds it between two lines of context, is
   compared whole: its removed lines joined by their line breaks against its added lines joined
   so, each cut into words as above, a line break a word of its own, and the two sequences compared
   by Myers' algorithm. A run whose removed or added text is 8 KiB or longer (`word_limit`) is not
   compared, and its rows are those of the unified layout.
3. **The rows of Words follow the new file's lines.** A run with added lines is as many rows as it
   adds, each the words of that added line with the removed words that fall before its line break;
   a run without added lines is its removed lines, each a row wholly removed. So the number of rows
   is counted without comparing, and only the rows of the page asked for are compared, as
   `rows` and `pairs` make a page today. A row's `newLine` is its added line's number, its
   `oldLine` that of the removed line its first word belongs to, where that word is not added.
4. **A row of Words is a `t.DiffRow`** of a fourth kind, `changed`, whose new field
   `words: []const WordMark` lists its marks, each a `TextSpan` with `removed` or `added`; its
   `changed` field stays null. The list is `diffWords`, `DiffView.words`, beside `lines` and
   `pairs`, filled while the layout is `words`, and `rowsKey` covers it.
5. **A row's mark in the gutter stands for its run.** Its `inclusion` is over the run's lines,
   `some` where they differ, and `toggles` names the run by the existing `t.LineRange`, from the
   run's first row to its last of the unified list, where a run's lines are adjacent however its
   removed and added lines interleave:
   `diff.line.toggleInclude` and the menu of the gutter take it unchanged. A hunk's header is as
   in the other layouts. `selectable` is unchanged: Hide Whitespace still turns picking off.
6. **The text selected and found in Words names rows of `diffWords`**: `DiffTextSelection` with no
   side, its rows those of the list shown, as the split layout's sides name theirs; the text is the
   row's as drawn.
7. **The saved diff settings get `words: bool = false`** (`t.DiffSettings`), and the store saves
   `layout = words` as `layout: unified` with `words: true` and reads it back so. A new value of
   `layout` would fail every older GitDesk's start, as a file it can't read
   ([ADR 0235](../0235-what-gitdesk-saves-on-disk.md): a change adds a field with a default).
8. **The macOS shell draws a row of Words** as a row of the unified layout without its sign, the
   removed words over the system's red at the opacity of a changed part and struck through, the
   added ones over the system's green; the strike is the mark that is no colour
   ([docs/ux/macos-conventions.md](../../ux/macos-conventions.md), "A diff side by side": color is
   never the only way). Its section is written there first.

## Consequences

- To undo: `t.Layout.words`, `DiffView.words`, the comparison of words and the shell's drawing of
  the list go; `t.DiffSettings.words` stays in files already written and is skipped by the reader.
  No executor, effect, world of the simulation or C settings change either way. A log that chose
  Words replays on a build without it up to that message
  ([ADR 0281](../0281-a-log-names-the-build-it-was-recorded-on.md)).
- The core compares words of the page shown, a run at a time and each side under 8 KiB, on the
  thread that makes the view models; a page of the list holds at most `diffs.range` rows.
- What a word is, is GitDesk's and the same for every file: the `diff.wordRegex` of the person's
  config and the `diff=<driver>` of `.gitattributes`, which `git diff --word-diff` honours, are not
  read.
- A line of Words that holds the words of two removed lines shows one old number.
- The syntax colours of a file's lines
  ([ADR 0288](../0288-the-diff-is-coloured-by-its-language.md), issue c53cdda) lie under the marks
  of words as they lie under the part of a line that differs.

## Choices easy to undo, as recommended

- **What a word is,** a function of the app core: a run of letters, digits and `_`, bytes from
  0x80 counting as letters so a word of UTF-8 stays whole, a run of white space, or any other
  character alone.
- **The limit of 8 KiB a side** past which a run is drawn as in Unified.
- **A removed line break drawn as "⏎"** among the removed words, and the word "Words".
- **Copy and Find over the text as drawn,** removed words included.

No reference app answers any of these: GitHub Desktop has no such mode, and Tower's word-level
highlighting marks words within the two lines of a change, which GitDesk's Unified and Split mark
as GitHub Desktop does.

## Considered options

- **An executor reads `git diff --word-diff=porcelain`.** Refused: git's output names no old line
  number for a row, the hunks' lines are counted again from `~`, a second read of every diff in
  Words is a new effect every world of the simulation implements, the expanded and the whole-file
  diff are read a second way, and a change of white space alone is drawn as an unchanged line of a
  hunk (tried on git 2.54: `alpha beta` to `alpha  beta` prints ` alpha  beta` and `~`). It would
  honour the person's `diff.wordRegex` and their `.gitattributes` drivers.
- **Words as the mark within the two lines of Unified and Split, as Tower highlights them.**
  Refused: the mark there is GitHub Desktop's one part, which GitDesk follows, and a rewrapped
  paragraph still draws every line twice.
- **Words saved as a value of `layout`.** Refused: an older GitDesk fails its start on the file.
- **Words as a box beside Hide Whitespace, with either layout.** Refused: a line drawn once has no
  side, so Split with it is Unified.
- **No picking in Words, as with Hide Whitespace.** Refused: Hide Whitespace reads other hunks, so
  no pick of the full diff applies; Words draws the same hunks, whose picks stay exact.
- **Each row's mark stands for the lines of its own row.** Refused: a removed line's words can lie
  in two rows, so a row's lines are no set of their own, and they are not adjacent in the unified
  list, which every action on lines names by a range.
- **git's word, a run of characters that are not white space.** Refused: `count;` to `amount;`
  marks the `;` too, and white space between words is never marked.

Relations: issue 5491d7b; issue c53cdda (the syntax colours, whose spans lie under these marks);
[ADR 0235](../0235-what-gitdesk-saves-on-disk.md); docs/decisions.md, the row of the part of a
changed line that differs.
