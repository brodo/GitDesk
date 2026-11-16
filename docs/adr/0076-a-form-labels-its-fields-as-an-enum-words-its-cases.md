# A form labels its fields as an enum words its cases

A dialog's form shows a label beside each field. The label never changes, it is the app's word
([ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)), and a shell
draws a form's fields by the enum `<p>_<Form>_field` that `_error` and `_hint` take. The label
belongs to the form, and the library writes it into the header beside them.

- **A form's fields type declares the label of each field,**
  `pub fn label(field: std.meta.FieldEnum(@This())) []const u8`, as an enum declares
  `pub fn text(value: @This()) []const u8` for its cases and a fields type declares its
  `initial` ([ADR 0054](0054-the-library-builds-the-store-of-an-app-cores-forms.md)). A reader
  learns one idiom: a type says the words of what it names, and the header has a function for
  them. Forms of one fields type have the same labels, as they start alike.
- **Every field or none.** A fields type that declares `label` labels every field: the
  function takes every field, and a label that is empty is a compile error of the machine's
  checks that names the form and the field, `forms.<Form>.label: of <field>: the label is empty;
  a form that declares labels labels every field`. A label is a text: one that is not UTF-8 or
  holds a zero byte is refused as a text is, and so is a `label` of another type. A fields type
  that declares none has no labels.
- **The compiled machine reads them.** `M.FieldOf(form)` is the enum of the fields of a form,
  `std.meta.FieldEnum` of its type, and `M.labelOf(form, field)` the label of a field, null for
  a form without labels: for an app core, a test and the simulator.
- **The header has `<p>_<Form>_label(field)`,** a `static inline` function that takes the
  `<p>_<Form>_field` and returns the label, written when the header is, and `NULL` for a value
  that is no field, as `<p>_<Enum>_text` does. It needs no form: a label is static data, and no
  event carries it. A form without labels has no such function.
- **A placeholder is not part of it.** A placeholder is often absent, often depends on the model
  (a suggested name), and is not the text of every field; a text with values in it is a field
  of a view model. A form that needs a constant placeholder per field gets it from a decision
  of its own.

## Considered options

- **Labels in the machine's `forms` entry,** `.{ .name = .Rename, .type = RenameFields,
  .labels = .{ .name = "New name" } }`. The machine names types and holds no values of them
  anywhere else; the words of a type are declared by the type, as the text of an enum is.
- **A constant of labels on the fields type,** `pub const labels = .{ .name = "New name" }`. A
  second idiom beside `text`, and a field without a label is found by the checks only, where a
  `switch` over the fields finds it in the compiler too.
- **Texts of the machine named by the form and the field,** `<Form>_<field>` in `texts`. A
  convention the library doesn't know: a shell maps a field to a constant by name, a check of
  the app's own finds a missing one, and a field renamed leaves its text behind.
- **The labels in the form of each `Shown`,** a list beside `errors` and `hints`. Every event
  would copy words that never change, and a shell could not draw a form before its event.
- **Labels optional per field,** a `?[]const u8`. A form with labels and a field without one is
  a field the shell draws with no word; a field that shows none, such as a checkbox whose label
  is its text, still has a label to say what it is.

## Consequences

- `uim.check.labels` checks the labels of every form after the texts; `uim/test/refused/` has a
  form with a field it doesn't label.
- `uim/docs/ui-machine-format.md`, section 8, and `uim/docs/architecture.md`, section 6.5, say how
  a form declares its labels and what the header has for them.
- GitDesk's fields types in `src/types.zig` declare `label`, its machine has no texts named by a
  form and a field, and the header has `gd_<Form>_label` for each form. The rebase and the
  cherry-pick dialogs label their one field apart ("Base branch", "Target branch"), so each has
  a fields type of its own, `RebaseFields` and `CherryPickFields`.
