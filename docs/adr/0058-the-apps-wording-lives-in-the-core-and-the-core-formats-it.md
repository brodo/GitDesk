# The app's wording lives in the core, and the core formats it

What an app says to its user is the same on every platform, so it is written once, in the core.
A shell shows the text it is given and writes only the words of its platform.

- **Text that never changes is a constant of the header.** A machine names a namespace of
  texts, `texts`, whose declarations are text: `pub const commit = "Commit";`. The header has
  `<P>_TEXT_<name>` for each, a string constant, static data of no event.
- **A case of an enum has a text.** An enum among the machine's types may declare
  `pub fn text(value: @This()) []const u8`. The header has `<p>_<Enum>_text(value)`, which
  returns the constant text of the case and NULL for a value that is none. A shell shows it and
  switches over the cases for nothing.
- **Text with values in it is formatted by the core.** It is a function of the app core, such
  as `texts.commitButton(count, branch)`, and a view model carries the result. The header
  exports no template, and a shell substitutes nothing and knows no plural.
- **What a request is doing is a text of its entry in `running`.** An app core may declare
  the hook `doing(arena, comptime op, call) []const u8`
  ([ADR 0039](0039-a-hook-is-called-with-the-types-of-its-case.md)). The runtime calls it once
  for every request in flight when it builds a `shown` event, and the event's entry carries the
  text as `doing` ("Committing…"), a C string of `<p>_running` in the header; the `running` the
  hooks get holds no words
  ([ADR 0064](0064-an-entry-of-running-carries-its-progress-and-its-words-are-built-once.md)).
  Without the hook the text is empty. A shell's busy overlay shows `<p>_blocking(event)->doing`
  ([ADR 0049](0049-a-constant-sets-a-param-a-blocking-request-is-in-running-and-a-core-serves-one-window.md))
  and reads no view model for it, so a shell relies on no field that every view model has.
- **The words of a platform stay in the shell:** the items of its standard menus, what it
  calls its file manager and its settings, the labels of its own panels.
- **A journey checks wording** where it matters, since the text is a value of the view model
  or a constant of the machine.

Two things are not built and have their place: a text a shell must style or link in part is a
list of pieces in the view model, each with its kind, built by the core; and a second language
is a locale in the settings, by which the core's functions pick their words.

## Considered options

- **Wording in each shell.** A shell maps an enum to its text with a `switch`, three times, and
  the three drift apart. No test of the core sees what a user reads.
- **Templates in the header, filled by the shell,** `"Commit {count} files to {branch}"` with
  the values in the view model. Substitution, plurals and escaping are then written in three
  shells, and nothing ties a template to its values.
- **Every text in the view model,** constant ones too. Each event would copy words that never
  change, and a shell could not show one before the first event.
- **What a request is doing in the view model,** in a list every view model begins with. A
  shell that shows it of any view reads the view model as a type the header doesn't tie to the
  view, and only a test of the app keeps the fields in place. The event lists the requests in
  flight already, the same for every view.
- **One type every view model begins with, declared by the machine,** with a typed function
  of the header for it. It is a second place for what the event says of every view, and each
  view model would repeat its fields.
- **A text per action and operation in the machine,** as their label. A label depends on where
  it stands: a button, a menu item and a busy overlay say the same action differently. A view
  model or a named text says which.

## Consequences

- GitDesk's `DiffArea` has a `text`, empty for `lines`, whose rows say it; and
  `ChangesScreen.placeholder` and the fallback `"Commit"` of the macOS shell go: the view
  model's `commitButton` is always there.
- A text is a `#define` of a string literal, which C99, C++17 and Swift read as a constant.
  The header generator calls `text` for every case at compile time and writes the result as a
  C string, every byte outside printable ASCII as an octal escape; a text that is not UTF-8,
  or holds a zero byte, is a compile error, and so is a `text` of another type than
  `fn (E) []const u8`.
- The busy overlay shows no name of an operation's id: the app core says what each operation
  is doing, with one word for those it has none of its own for.
- GitDesk's view models carry the branch (`branchLabel`), the commit that was just made
  (`lastCommit`) and a notice (`notice.text`) as the app core words them, and the macOS shell
  shows each as it is. A view model lists no calls: what a call is doing, and the progress it
  reported last, come with its entry in the event's `running`
  ([ADR 0064](0064-an-entry-of-running-carries-its-progress-and-its-words-are-built-once.md)).
- A shell that localizes later uses nothing of this ADR's constants as they are: the core
  picks the words.
- `docs/architecture.md` says which words are the app's and which the platform's.
