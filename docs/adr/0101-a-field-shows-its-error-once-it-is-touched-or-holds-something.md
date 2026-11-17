# A field shows its error once it is touched or holds something

A form opens with empty fields, and an empty field that must be filled has an error at once:
"Required", "Choose a branch". Shown under a field the user has not reached yet, it reads as a
reproach. A shell hid it while the field was empty and nobody had typed in it, a rule about
what the user sees, which is the core's ([ADR 0005](0005-form-rules-in-core-view-models.md)),
and each shell would have had to repeat it.

The library decides that a form is valid when no field has an error, and a field has one text
for its error: the form of a view crosses with what `validate` said. A form can't be invalid
without an error to say.

- **The app core keeps which fields the user touched:** `App.touched`, a set of fields per
  form. An edit from the shell (the `edit` hook) touches each field it sends. Opening or closing
  a form's view, and a step that sets the commit message (a commit, amending, leaving amend
  mode, undoing a commit), leave none touched: the values are the core's then, as the shell's
  rule left them once the core set a field.
- **An empty field that is not touched says nothing yet.** `validate` checks every rule as
  before, then gives such a field's error the empty text (`forms.hideUntouched`): the form is
  still not valid, its submit is not offered, and a shell shows the text it gets, which is
  nothing. A field is empty while it is null or holds white space alone.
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
- **A field touched or shown in the library's form,** beside its error and its hint, with
  validity apart from what is shown. The cleaner place, and a change of `uim/`, which GitDesk
  doesn't make for itself: it is in TODO.md under "Library friction".
- **Show every error after a submit that was refused.** The runtime refuses a submit of a form
  that is not valid before any hook, and the app core isn't told of a `Form.Invalid` a request
  builder returns. A submit that is refused so is of a field that holds something, whose error
  shows anyway.

## Consequences

- `App` has `touched` and `untouch`; `src/app/forms.zig` has `hideUntouched`.
- A journey checks that an empty field says nothing until it is edited, that an edit that
  empties it says "Required", that the form stays invalid meanwhile, and that a commit leaves
  the summary untouched.
- The macOS shell shows the error of every field as the core sends it: `FormField.showsError`
  is gone.
- An error whose text is empty means "not valid, nothing to say yet" for every form, and a shell
  shows no empty box for it.
