# The gutter words its menu and its marks

Where a diff of the working tree is `selectable`, its gutter includes lines and hunks in the next
commit and leaves them out, and its menu discards them
([ADR 0112](0112-the-next-commit-includes-lines-of-a-file.md),
[ADR 0113](0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md)). The menu,
`DiffGutterContextMenu`, had a `ViewModel` with no words: a shell offered the item of
`diff.line.discard` with the words of a file's menu, and left out `diff.hunk.discard`. The marks of
the check column said nothing of what a click on them does.

- **The menu has a `DiffGutterMenuModel`.** Its `discardLines` counts the changed lines of the rows
  the gutter named, the lines a discard takes back: "Discard Line…", "Discard 3 Lines…". It is
  null where the rows hold no changed line, such as a line of context, and the menu offers the
  hunk alone. The count is the one the confirmation names (`dialogs.changedLines`).
- **The item of the hunk is a text of the machine,** `GD_TEXT_discard_hunk_ellipsis`, "Discard
  Hunk…": it names no value ([ADR 0098](0098-the-app-names-its-own-menus.md),
  [ADR 0123](0123-a-menu-item-that-names-a-value-is-worded-by-a-model.md)).
- **A mark's help is its case's text,** `Inclusion.text`, which the header has as
  `gd_Inclusion_text`: what the mark says and what a click on it does, as
  `diff.line.toggleInclude` and `diff.hunk.toggleInclude` toggle: "Included in the next commit:
  click to leave it out", "Partly included in the next commit: click to include all of it", "Left
  out of the next commit: click to include it". A shell gives it to the mark of a row that
  `toggles`.

## Considered options

- **Constant items, "Discard Lines…" and "Discard Hunk…".** One line and several would have the
  same words, and the menu would offer lines where the rows hold none.
- **The help in each `DiffRow`.** Every row of every window would carry a text the case already
  says, and a row is read 200 at a time.
- **One help for the whole gutter,** a text of the machine. It can't say what the mark under the
  pointer means, nor what a click on it does, which differs by the case.

## Consequences

- `src/types.zig` has `DiffGutterMenuModel` and `Inclusion.text`; `src/texts.zig` has
  `discard_hunk_ellipsis`.
- A journey checks the count of the menu, and the item missing for a row of context.
- The macOS shell draws both items while the event offers their actions, and the help on the mark;
  its smoke test reads them.
