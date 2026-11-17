# Every error of a form shows after a submit it refused

A field that is empty and untouched says nothing of its error, and a field that holds something
shows its error
([ADR 0101](0101-a-field-shows-its-error-once-it-is-touched-or-holds-something.md)). GitDesk
said nothing with the empty text, the only way the library had. The library now has a field
that is quiet ([ADR 0124](0124-a-field-is-valid-quiet-or-shows-its-error.md)) and tells the app
core of a submit its form refused
([ADR 0125](0125-a-form-refuses-a-submit-and-the-app-core-hears-of-it.md)).

- **An empty field that is not touched is quiet.** `validate` checks every rule, then
  `forms.quietUntouched` quiets each field that is empty and not touched: its error is null,
  and the form is still not valid. What ADR 0101 shows stays: nothing under such a field, the
  error of a field that holds something, and no submit offered.
- **A submit the form refused touches every field.** `App.onRefused` marks every field of the
  form as touched, so every error shows. So does `App.applyError` for a `Form.Invalid` of
  `prepare`, for the form the call submits: the one its action submitted, or the one under the
  confirmation it was confirmed in (`App.submits`).
- **The fields count as touched until the form starts over:** when its view opens or closes,
  or when a step sets the commit message, as an edit's touch does.
- **`applyError` folds `Busy` and `Superseded` as before.** Another error of `prepare`, such as
  `Input.Invalid`, changes nothing in the model.

## Considered options

- **A set of forms whose errors all show,** beside `touched`. It would be cleared where
  `touched` is, and read beside it; touching every field says the same with what is there.
- **Show every error only until the next edit.** An error that comes back as soon as the user
  types elsewhere would read as a flicker; one that goes when its field is fixed does so anyway.
- **Keep the submit out of reach while a field is quiet, and nothing more.** The macOS shell
  greys the submit, so a refused submit is rare there; a shell that sends one from a key, or
  another shell, would show nothing.

## Consequences

- `src/app/forms.zig` has `quietUntouched` in place of `hideUntouched`; `src/app.zig` has
  `onRefused`, `touchAll` and `submits`, and its `applyError` reads the error's name.
- Journeys check that an untouched empty field is quiet (`test/journey_dialogs.zig`,
  `test/journey_branches.zig`, `test/journey_changes.zig`), that a refused submit of the
  worktree dialog shows "Required" until the dialog opens again, that a refused commit shows
  that its summary is required until a commit sets the message, and that the welcome dialog
  counts a refused submit and runs nothing (`test/journey_start.zig`).
- The macOS shell shows an error where there is one, as before; the header's error of a quiet
  field is `NULL`.
