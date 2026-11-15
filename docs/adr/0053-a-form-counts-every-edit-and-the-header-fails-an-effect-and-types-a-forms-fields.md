# A form counts every edit, and the header fails an effect and types a form's fields

The macOS shell still builds or tracks three things by hand over the C ABI
([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)): the
number of edits it sent less those refused, the outcome of an effect that failed, and the index
of a field in a form's errors. The library takes them over. Two costs stay.

- **`edits` counts every edit the runtime received for the form while it is open,** refused
  ones too. A shell counts what it sends and compares; it takes nothing back on a `rejected`
  event. This replaces "a refused edit is not counted" of ADR 0046.
- **The header fails and resolves every effect.** `<p>_fail(core, id, error, cause)` fails a
  request with an error that carries no data, and `<p>_resolve_<Op>` exists for an operation
  without a result type too, without a result argument. A shell builds no `<p>_outcome`.
- **The fields of a form are an enum of their own,** `<p>_<Form>_field`, and
  `<p>_<Form>_error(form, field)` and `<p>_<Form>_hint(form, field)` read the text of one. A
  shell doesn't index `errors` with a number.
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
  `GD_FIELD_` constants go.
- The runtime counts an edit before it decides whether to apply it.
- The C99 and C++17 test shells of the header fail an effect and read a field's error through
  the new functions.
