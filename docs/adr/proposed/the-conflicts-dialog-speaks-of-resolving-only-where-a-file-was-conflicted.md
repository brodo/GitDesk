# The conflicts dialog speaks of resolving only where a file was conflicted

The banner's *View Conflicts* opens the conflicts dialog whenever an operation waits. Its model,
`ConflictsModel`, is made by `texts.conflictsDialog` (`src/app/texts.zig`): its `summary` is
"All conflicted files have been resolved" wherever no file is conflicted, also where none ever
was: at an `edit` step of a rebase (`Status.editing`), and at a pick of a cherry-pick whose
changes the branch has already, where git stops with no conflict
([ADR 0092](../0092-continuing-with-nothing-to-commit-skips-the-commit.md)). The macOS shell's
`ConflictsSheet` (`shells/macos/Sources/GitDesk/Sheets.swift`) draws `GD_TEXT_resolve_elsewhere`,
"Resolve the files with your tool of choice, or close this dialog to resolve them later.", under
the rows in every state of the dialog: there too, and at a patch that is not applied, whose dialog
has no rows ([ADR 0177](../0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md)).
Whether the line applies is a rule, and the shell holds it by not holding it.

- **The model carries the line where a file is conflicted:** `ConflictsModel.elsewhere`, "Resolve
  the files with your tool of choice, or close this dialog to resolve them later.", while
  `conflicts` has a row; null otherwise: once every file is resolved, at an `edit` step, at a pick
  that brings nothing, and at a patch not applied. `GD_TEXT_resolve_elsewhere` goes from the
  machine's texts (`src/texts.zig`); the words are `texts.resolve_elsewhere` of the app core.
- **The summary is null where no file was conflicted:** `ConflictsModel.summary` is optional, and
  null where the dialog has neither a conflicted row nor a resolved one and no patch is not
  applied: at an `edit` step, and at a pick that brings nothing. It says "All conflicted files
  have been resolved" where files were and all are, as `resolved` lists them, and "2 conflicted
  files" and the summary of a patch not applied as now.
- **A shell draws what the model has.** `ConflictsSheet` draws the line from `elsewhere` and hides
  it where it is null, as it hides `skipButton`; the message of `DialogFrame` is hidden where the
  summary is null, as `show` hides an empty one.

## Considered options

- **A bool, `resolveElsewhere`, and the constant kept.** A shell would pick a constant by a flag,
  two values for one line; an optional text is how the model says it of `continueButton` and
  `skipButton`.
- **The shell hides the line where `conflicts` is empty.** It is the rule this takes out of the
  shell, and a shell would need `patchNotApplied` and `editing`, which the model doesn't carry,
  to hide it there alone.
- **Hide the line only at an `edit` step and a patch not applied,** and keep it once every file
  is resolved. "Resolve them later" says nothing where none is left.
- **An empty summary in place of null.** A shell would tell "no line" by an empty string, which no
  other field of a model does.
- **The banner's words at an `edit` step in the summary:** "The rebase stopped so that you can
  change a commit. Commit or discard your changes, then continue." It says it twice, in the banner
  and the dialog opened from it; it is open below.

## Consequences

- To undo: hard. `GD_TEXT_resolve_elsewhere` goes from the C header, `gd_ConflictsModel` gains
  `elsewhere` and `has_elsewhere`, and `summary` gains `has_summary`; the macOS shell reads them.
- `src/types.zig`: `ConflictsModel.elsewhere` and an optional `summary`. `src/app/texts.zig`:
  `conflictsDialog` sets both by the rows and `Status.editing`.
- `src/texts.zig` loses `resolve_elsewhere`; `zig build header` drops the constant.
- `shells/macos/Sources/GitDesk/Sheets.swift`: `ConflictsSheet` sets its label from the model; the
  smoke test looks for the line in a merge's dialog and its absence at an `edit` step and at a
  patch not applied.
- `test/journey_branches.zig` keeps "All conflicted files have been resolved" where a merge's
  files are all resolved, and finds no summary and no line at an `edit` step; the journeys of a
  patch not applied find no line.
- TODO.md's entries on the dialog at an `edit` step and on `GD_TEXT_resolve_elsewhere` go.

Open for the user:

- Whether the line goes once every conflicted file is resolved, as recommended, or only at an
  `edit` step and a patch not applied.
- Whether at an `edit` step the summary is null, as the one line accepted says, or says what the
  banner says.
- The title at an `edit` step is "Resolve conflicts before Rebase" too, and a pick that brings
  nothing is "Resolve conflicts before Cherry-pick"; this proposal leaves the titles as they are.
