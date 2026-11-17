# A field is valid, quiet or shows its error

A form's `validate` hook returns an error and a hint per field, and the library decides that a
form is valid when no field has an error
([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)). So a field
can't be invalid without an error to show. An app that keeps a required field silent until the
user reaches it has to give it an error all the same, and has nothing to give but a text that
means "nothing": GitDesk gave such a field the empty text
([ADR 0101](0101-a-field-shows-its-error-once-it-is-touched-or-holds-something.md)), and every
shell had to read an empty error as none. A string stood where a state fits.

- **A field has one of three states,** `uim.runtime.FieldState`: `valid`; `quiet`, not valid
  with nothing to show yet; and `error`, not valid with its error to show. A form is valid when
  every field is.
- **`validate` says it beside the errors.** `Runtime(M).Checked(form)` has `quiet`, a flag per
  field (`M.FlagsOf(form)`, every flag false by default), beside `errors` and `hints`. A field
  with an error is in `error`; one without an error whose flag is set is quiet; any other is
  valid. `state(field)` reads it, and `quieten(field)` turns a field with an error into a quiet
  one: its error goes and its flag is set, so a validator writes its rules once and then says
  which fields keep quiet. An app core that sets no flag validates as it did.
- **What crosses is what to show.** The form of a `Shown` keeps `valid`, and the error of a
  quiet field is null, as that of a valid one: over the C ABI `<p>_<Form>_error` returns `NULL`
  for both. A shell shows an error where there is one and needs no state to do so; the header
  is unchanged for it. `Form.state(form, field)` reads the state of a field of the form of an
  event, for a test and the simulator.
- **When a field keeps quiet is the app core's.** The library sees every edit, but not when the
  app core sets a field from its model, after which a field counts as not edited again, nor
  whether an app shows its errors at once. The app core decides it in `validate`, from what it
  keeps.

## Considered options

- **A state per field as a union in place of `errors`,** `{ valid, quiet, @"error": text }`.
  One place says everything of a field, but every validator of every app core changes, for a
  state most fields never have. Errors as they are, with a flag beside them, change nothing for
  a form that has no quiet field.
- **The state as an array of the form over the C ABI,** `states` beside `errors`, read with a
  `<p>_<Form>_state`. A shell draws a quiet field as a valid one, and the error says what it
  shows; the array would carry, per field, what the error and `valid` already say.
- **A quiet field with the text it will show,** which the runtime reveals by itself after a
  submit is refused. The library would decide when an error shows, which is a rule of the app's
  (ADR 0101 shows one at once where the field holds something), and a text would cross the core
  to be hidden.
- **The library keeps which fields were edited** and quiets the empty ones that were not. It
  doesn't know when the app core sets a field, which makes a field untouched again, nor what
  "empty" means for a field of another type than a text; and it would narrow `validate` to one
  rule of showing.
- **Validity apart, errors as they were:** a `valid` the app core returns beside the errors. A
  form could then be valid with an error shown, or invalid with no field to blame, and a
  submit's refusal would name no field.

## Consequences

- `uim/src/compile.zig` has `Flags` and `M.FlagsOf(form)`; `uim/src/runtime.zig` has
  `FieldState`, and `Checked(form)` has `quiet`, `state` and `quieten`; `Form` has `state`.
- `uim/test/runtime_test.zig` checks that a quiet field keeps its form from being valid and
  shows no error, and the states a field takes; `uim/test/typed_test.zig` that a quiet field has
  no error over the C ABI.
- `uim/docs/ui-machine-format.md`, section 8, and `uim/docs/architecture.md`, sections 4 and
  6.5, say what a field's state is and what crosses.
- GitDesk's empty fields that are untouched are quiet
  ([ADR 0126](0126-every-error-of-a-form-shows-after-a-submit-it-refused.md)).
