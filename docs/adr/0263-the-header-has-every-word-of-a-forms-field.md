# The header has every word of a form's field

Someone writes a shell. The commit form has a field for the summary, which shows "Summary
(required)" while it is empty, and one for the description. The label of a field comes from the
header as `gd_<Form>_label(field)`; the word an empty field shows comes as
`gd_<Form>_placeholder(field)` too, where the form's fields type declares it, so the shell
picks no constant text per field, and a field the form gains gets its word in every shell
without a change to any of them.

[ADR 0261](0261-the-header-has-every-word-of-an-enum.md) has the header carry every word of
an enum's case, each public function of the type that takes a case alone and returns a string;
[ADR 0076](index.md#0076) has a form's fields type declare `label`, which the header has as
`<p>_<Form>_label`. Neither says what of a field other than its label the header has. This ADR
says it by the rule of ADR 0261, over the fields of the form.

## Decision

- **A word of a form's field is each public function of its fields type that takes a field
  alone and returns a `[]const u8`:** `fn (std.meta.FieldEnum(F)) []const u8`. `label` is one
  of them, and keeps what the library requires of it: it labels every field with a text that
  is not empty. `uim.check.fieldWordsOf(F)` lists them, in the order the type declares them.
- **The header has `<p>_<Form>_<word>(field)` per word,** a `static inline` function that
  returns the word of the field, written when the header is, and `NULL` for a value that is no
  field, with the doc comment of its function above it
  ([ADR 0262](0262-the-header-carries-the-doc-comments-of-the-source.md)).
- **The library checks every word as it checks a text:** UTF-8, and no zero byte, for each
  field. A word other than the label may be empty: a field that needs none of it, such as a
  checkbox without a placeholder, has the empty text. A word whose C name the header has
  already, such as one called `hint` or `error`, which read a field's hint and error, doesn't
  compile.
- **A function that takes more than the field, or returns something else, is no word,** and the
  header leaves it out. A text that depends on the model, such as a suggested name, is a field
  of a view model, as ADR 0076 has it.

## Considered options

- **A label and nothing else, with a constant text per field for the rest.** That is what a
  shell picks by the field: `GD_TEXT_name` for the placeholder of the field `name`, which the
  rule of ADR 0261 refuses for an enum's cases.
- **A list of words the fields type declares, `pub const words = .{ .label, .placeholder }`.**
  It says which functions cross where the signature already does, and is a second place to keep
  in step with them, as ADR 0261 found for an enum.
- **A word may not be empty, as a label may not.** A placeholder or a help is for some fields
  of a form and not others; the empty text is how a field says it has none, where the label of
  every field is drawn.

## Consequences

- To undo: the header loses the functions of the words other than `label`, and a shell that
  calls one picks its text by the field again; nothing else reads them, and no log, message,
  event or world changes either way.
- A public helper of a fields type with the signature of a word is in the header, and is
  checked as a word.
- The macOS shell still picks the placeholders of the welcome screen and of the commit's
  summary from texts of the machine; the forms can declare `placeholder` and the shell read it,
  a change of the shell of its own.
