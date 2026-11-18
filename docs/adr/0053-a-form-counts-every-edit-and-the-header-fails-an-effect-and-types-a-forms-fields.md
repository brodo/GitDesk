# A form counts every edit, and the header fails an effect and types a form's fields

The macOS shell still builds or tracks three things by hand over the C ABI
([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)): the
number of edits it sent less those refused, the outcome of an effect that failed, and the index
of a field in a form's errors. The library takes them over. Two costs stay.

- **`edits` counts every edit of the form the runtime received while the session runs,**
  whatever it made of it: one it applied, one sent for an older revision, one for a form no
  open view has, and one whose fields the C ABI could not read, if it names a form of the
  machine. The count belongs to the form for the whole session, so it also holds across a
  view that closes and opens the form again. A shell counts what it sends for each form and
  compares with `edits` of the form it renders; it takes nothing back on a `rejected` event.
  What is not counted no event shows: an edit sent before `<p>_start` is dropped where it is
  sent, one after the session finished or failed comes when no form is shown any more, and one
  with an id of no form names none. This replaces "a refused edit is not counted" of ADR 0046.
- **The header fails and resolves every effect.** `<p>_fail(core, id, step, error, cause)`,
  under the step of the effect
  ([ADR 0161](0161-an-effect-asked-for-has-its-number-in-its-call.md)), fails a
  request with an error that carries no data. It is exported, like `<p>_resolve`, and takes no
  operation id; an error with data, an unknown error id and a cause that is not UTF-8 fail the
  request as `Internal`. `<p>_resolve_<Op>` exists for an operation without a result type too,
  without a result argument. A shell builds no `<p>_outcome`.
- **The fields of a form are an enum of their own,** `<p>_<Form>_field`, a plain `typedef
  enum` with a constant `<P>_<Form>_<field>` per field, as the enums of the machine's types are
  ([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)).
  `<p>_<Form>_error(form, field)` and `<p>_<Form>_hint(form, field)` take the `<p>_form` of an
  event and read the text of one field: NULL for none, for a NULL form and for another form. A
  shell doesn't index `errors` with a number. A form whose fields type has no fields has none
  of the three.
- **A `?T` stays two fields and a list a pointer with a count**
  ([ADR 0017](0017-how-a-value-crosses-the-c-abi.md)). A shell reads them through two helpers
  of its own, about twenty lines.
- **What an event points to lives as long as the event.** A view that keeps a row keeps the
  event it came from. The header says so on `<p>_release_event`; nothing checks it.

## Considered options

- **Keep counting only the edits that were applied.** The shell then has to pair each refusal
  with the edit it belongs to, which is what the count was meant to save.
- **A sequence number the shell gives each edit,** echoed in the form. It is exact, and one
  more argument on every typed edit function for what a count already tells.
- **An accessor per optional field and per list.** The header would grow by a function for
  most fields of 99 structs to replace two helpers.
- **Rows that own their memory.** A row would be an allocation of its own to release, for a
  rule that a table already follows by keeping its event.
- **A typed fail per operation and error.** An error with data is rare in a shell's effects;
  such a shell builds the outcome by hand, as now.

## Consequences

- `Bridge.swift` loses the count it takes back and the outcome it builds, and the
  `GD_FIELD_` constants go. An effect the shell runs is resolved with the typed function of
  its operation or failed with `gd_fail`.
- The runtime counts an edit before it decides whether to apply it. A message the C ABI can't
  read reaches the runtime as one it refuses (`Runtime.refuse`), which counts an edit of a form
  of the machine.
- The C99 and C++17 test shells of the header fail an effect and read a field's error through
  the new functions.
