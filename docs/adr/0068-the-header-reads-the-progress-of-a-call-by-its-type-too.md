# The header reads the progress of a call by its type too

An entry of the event's `running` carries the latest progress of its effect, and the header
reads it through `<p>_progress_<Effect>(running)`, a function per effect
([ADR 0064](0064-an-entry-of-running-carries-its-progress-and-its-words-are-built-once.md)).
Several effects often report one type: a clone, a fetch, a pull and a push each report a phase
and a percent. A shell that shows the progress of whatever call the machine waits for doesn't
ask which effect it is. It tries the function of each effect that reports the type, and an
effect added to the machine with that type shows nothing until the shell tries it too.

- **The header has a function per progress type:** `<p>_progress_as_<Type>(running)`, `static
  inline`, for each type that an effect of the machine names as its `progress` and that passes
  something. `<Type>` is the name the type's struct has in the header, without the prefix.
- **It returns the data as that type's struct** for an entry whose effect reports the type and
  has reported, and NULL for an entry that waits for an effect with another progress type or
  none, for one that reported nothing, for one that waits for no effect, and for NULL. For a
  type that is an enum it returns the pointer to its `uint32_t`, as the function of an effect
  does.
- **The header generator lists the effects.** The function compares the entry's `effect` with
  each effect of the machine that reports the type. A shell names no effect, and an effect
  added to the machine with the type is read without a change to a shell.
- **The functions per effect stay.** `<p>_progress_<Effect>` reads the progress of one effect,
  for a shell that shows a fetch apart from a clone.
- **A type one effect reports has its function too.** The two then read the same entries; a
  shell uses the one that says what it means.
- **The names are checked with the others.** `progress_as_<Type>` is one of the names of the
  header, and two things that need one C name don't compile
  ([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)).

## Considered options

- **The functions per effect alone.** A shell lists the effects of a type, a fact of the
  machine, and nothing tells it when the list grows.
- **One function for every effect, `<p>_progress_any`.** The types differ by effect
  ([ADR 0027](0027-progress-data-has-a-type.md)), so it would return a `const void *` for the
  shell to cast, which is what the entry's `progress` is and what the typed functions are
  there to end.
- **The functions per type in place of those per effect.** A shell that tells a fetch from a
  clone would compare the entry's `effect` itself and then read by type, two steps for what
  one function says. Both are a few lines of an inline function.
- **`<p>_progress_<Type>`, without `as`.** An effect and a type of one C name would need one
  function name. The check would refuse the machine for a name it has no way to change but to
  rename one of the two.
- **One progress type for the whole machine.** ADR 0027 refused it.
- **A function only for a type that several effects report.** A second effect that reports
  the type would add the function, and a shell written for the first would not use it.

## Consequences

- The macOS shell's `busyProgress` reads `gd_progress_as_Progress` and names no effect.
- The header is longer by a function per progress type: one for GitDesk.
- The tests of the header read a progress by its type in the C99 and the C++17 shell, for a
  struct and an enum, for a type two effects report and for the NULL cases.
- `uim/docs/architecture.md` §6.5 lists the function beside `<p>_progress_<Effect>`, and ADR
  0064 says the header reads a progress by effect and by type.
