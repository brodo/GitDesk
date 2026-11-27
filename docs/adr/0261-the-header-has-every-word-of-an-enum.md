# The header has every word of an enum

Someone writes a shell. A row of the sidebar names its area, Changes, History or Stashed
Changes, and has a help, "Show the history of the current branch". The title comes from the
header as `gd_Area_text(area)`; the help comes as `gd_Area_help(area)` too, so the shell writes no
`switch` over the areas to pick `GD_TEXT_history_help` and its siblings, and a fourth area gets
its help in every shell without a change to any of them.

[ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md) has a case of an enum reach a shell
by the enum's `text`, a function of the header, and refuses a `switch` per platform that words
what the core words; [ADR 0232](0232-the-c-abi-and-the-header.md) has the header written from
the machine's types. Neither says what of an enum other than its `text` the header has: `Area`
declares `help` beside `text`, and the header had `gd_Area_text` alone. This ADR says the rest.

To undo: the header loses the functions of the words other than `text`, and a shell that calls
one picks the text by the case again, as the macOS shell's sidebar did; nothing else reads them.

## Decision

- **A word of an enum is each public function of its type that takes a case alone and returns a
  `[]const u8`:** `fn (E) []const u8`, and for a tagged union, whose words are those of its case,
  `fn (std.meta.Tag(U)) []const u8`. `text` is one of them, and keeps the signature the library
  requires of it. `uim.check.wordsOf(E)` lists them, in the order the type declares them.
- **The header has `<p>_<Type>_<word>(value)` per word,** a `static inline` function that
  returns the word of the case, written when the header is, and `NULL` for a value that is no
  case: `gd_Area_help` beside `gd_Area_text`. A union's takes the tag.
- **The library checks every word as it checks a text:** UTF-8, and no zero byte, for each case.
  A word whose C name another name of the header has, such as a union's word called `tag`,
  doesn't compile.
- **A function that takes more than the case, or returns something else, is no word**, and the
  header leaves it out. A string of a case that is no word of the app, such as an argument of a
  command line, belongs to the code that uses it, an executor, and not on a type that crosses.

## Considered options

- **A list of words the type declares, `pub const words = .{ .text, .help }`.** It says which
  functions cross where the signature already does, and is a second place to keep in step with
  the functions: a word left off the list is a `switch` in each shell again.
- **Only `text`, and a named text per case for the rest.** That is what a shell had to switch
  over: the machine's texts `changes_help`, `history_help`, `stash_help`, picked by the area in
  each shell, which ADR 0229 refuses.
- **A view model field per row for its help.** The help of an area never changes and needs no
  event, as a title of a case doesn't; the header's function gives it before the first event.

## Consequences

- To undo: as above; the header and the shells that call a word other than `text` change.
- A public helper of a type that crosses with the signature of a word is in the header, and is
  checked as a word: an enum's `fn (E) []const u8` is what the type says of its cases.
- The macOS shell's sidebar takes its help from `gd_Area_help`.
