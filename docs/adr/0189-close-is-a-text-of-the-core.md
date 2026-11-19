# "Close" is a text of the core

A dialog with nothing to cancel has a button that closes it, `dialog.cancel`, titled "Close". The
word is the macOS shell's: `shells/macos/Sources/GitDesk/Sheets.swift` writes it as the
`cancelTitle` of `ConflictsSheet` and `AboutSheet`, and as the primary button of `UnbuiltSheet`,
which sends `dialog.cancel` or `dismiss`. `UnbuiltSheet`, the sheet of a view the shell doesn't
draw, says "This view is not built yet.", a sentence of the shell's own too. `docs/architecture.md`
lists the platform's words a shell keeps, the standard buttons OK, Cancel and Choose… among them
([ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md),
[ADR 0098](0098-the-app-names-its-own-menus.md)); neither is one of them, and TODO.md
("Rules the shell holds") says "Close" is the shell's.

- **"Close" is a text of the machine:** `texts.close = "Close"` in `src/texts.zig`,
  `GD_TEXT_close` in the header. It is the word of the button that closes a dialog with nothing to
  cancel, whichever dialog it is.
- **So is the sentence of a view not drawn:** `texts.view_not_built = "This view is not built
  yet."` in `src/texts.zig`, `GD_TEXT_view_not_built` in the header. It is what a shell says on
  the placeholder of a view it doesn't draw.
- **The macOS shell draws them from there:** `ConflictsSheet` and `AboutSheet` pass `GD_TEXT_close`
  as their `cancelTitle`, and `UnbuiltSheet` as its primary button; `UnbuiltSheet` shows
  `GD_TEXT_view_not_built` as its message.
- **OK and Cancel stay the platform's,** as `docs/architecture.md` says: they are AppKit's standard
  buttons, which the platform names in its own language.

## Considered options

- **A field of each dialog's model,** `ConflictsModel.closeButton`. The word never changes, and a
  constant text is a constant of the header (ADR 0058); `AboutModel` and the view of an unbuilt
  sheet would each need one.
- **Cancel in its place.** The conflicts dialog and the About dialog cancel nothing: closing the
  conflicts dialog leaves the operation waiting.
- **OK and Cancel as texts of the core too.** They are the platform's standard buttons, which it
  words; that is a decision of its own.
- **The placeholder's sentence kept as the shell's,** a word for a view it can't draw. It is
  shown to the user as any other sentence of the app, whose words are the core's (ADR 0058).

## Consequences

- To undo: the two constants go from `src/texts.zig` and the header, and the shell has the words
  again. A change of the C header, so hard by the rule, though only a shell's four lines read it.
- `src/texts.zig` gains `close` and `view_not_built`; `zig build header` writes `GD_TEXT_close`
  and `GD_TEXT_view_not_built`.
- `shells/macos/Sources/GitDesk/Sheets.swift` reads `GD_TEXT_close` in its three places and
  `GD_TEXT_view_not_built` in `UnbuiltSheet`.
- `docs/architecture.md` says that "Close" and the placeholder's sentence are the core's where it
  lists the shell's words, and TODO.md's sentence "The word "Close" is the shell's" goes.
