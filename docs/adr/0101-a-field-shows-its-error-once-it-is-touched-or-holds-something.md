# A field shows its error once it is touched or holds something

A form opens with empty fields, and an empty field that must be filled has an error at once:
"Required", "Choose a branch". Shown under a field the user has not reached yet, it reads as a
reproach. A shell hid it while the field was empty and nobody had typed in it, a rule about
what the user sees, which is the core's ([ADR 0005](0005-form-rules-in-core-view-models.md)),
and each shell would have had to repeat it.

The library lets a field be quiet: not valid, with nothing to show yet
([ADR 0124](0124-a-field-is-valid-quiet-or-shows-its-error.md)).

- **The app core keeps which fields the user touched:** `App.touched`, a set of fields per
  form. An edit from the shell (the `edit` hook) touches each field it sends, and a submit the
  form refused touches every field
  ([ADR 0126](0126-every-error-of-a-form-shows-after-a-submit-it-refused.md)). Opening or
  closing a form's view, and a step that sets the commit message (a commit, amending, leaving
  amend mode, undoing a commit), leave none touched: the values are the core's then, as the
  shell's rule left them once the core set a field.
- **An empty field that is not touched says nothing yet.** `validate` checks every rule as
  before, then makes such a field quiet (`forms.quietUntouched`): its error is null, the form
  is still not valid, its submit is not offered, and a shell shows nothing under it. A field is
  empty while it is null or holds white space alone.
- **A field that holds something shows its error,** touched or not: a value the core preset,
  such as the identity of git's config with an email that is no address, or a folder that holds
  a repository already.
- **A submit checks the form whole.** The check of the operation behind a submit
  (`App.recheck`) reads every error, and `Form.Invalid` names them all.

## Considered options

- **Keep the rule in the shell.** Each shell would track what was typed and when the core set a
  value, and three shells would decide alike what the user sees.
- **Leave the error out (null) while the field is untouched.** The form would be valid with an
  empty field, its submit offered, and the request builder would refuse it.
- **The errors to show in the view model,** beside the form. A view model can't name a field:
  the enum of a form's fields is the library's, and a dialog's model is shared by many forms
  ([ADR 0075](0075-a-dialog-carries-its-words-in-a-model-of-its-kind.md)).
- **A field touched in the library's form.** The library sees every edit, but not when the
  app core sets a field, after which it counts as untouched; whether a field is quiet is the
  library's to carry and the app core's to decide (ADR 0124).

## Consequences

- `App` has `touched` and `untouch`; `src/app/forms.zig` has `quietUntouched`.
- A journey checks that an empty field is quiet until it is edited, that an edit that empties
  it says "Required", that the form stays invalid meanwhile, and that a commit leaves the
  summary untouched.
- The macOS shell shows the error of every field as the core sends it: `FormField.showsError`
  is gone. A quiet field has no error.
