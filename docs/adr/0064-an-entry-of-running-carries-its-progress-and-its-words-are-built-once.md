# An entry of `running` carries its progress, and its words are built once

The event lists the calls in flight, the same for every view, with what each is doing
([ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)). The data of
a call's latest progress report is not in that list: its type differs by effect
([ADR 0027](0027-progress-data-has-a-type.md)), and `<p>_running` is one struct for every
machine. So an app core lists the calls a second time, in every view model, for the progress
alone, and repeats the id, the operation and the task of each. The runtime also asks the
`doing` hook twice, once for the `running` it hands the `state` hook, which reads no words.

- **An entry of the event's `running` carries the progress data of its effect.** `<p>_running`
  has `has_progress` and `progress`, a `const void *` to the data of the latest report, written
  into the arena of the event. A call that reported nothing, and one whose effect has no
  progress type, has none.
- **The header reads it through a typed function per effect with a progress type** that passes
  something, as for the other typed functions (a struct without fields passes nothing):
  `<p>_progress_<Effect>(running)`, `static inline`, which returns the data as its struct, and
  NULL for an entry that waits for another effect or has no progress
  ([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)). The
  entry's `effect` says which it is. The header reads a progress by its type too,
  `<p>_progress_as_<Type>(running)` for every effect that reports the type
  ([ADR 0068](0068-the-header-reads-the-progress-of-a-call-by-its-type-too.md)).
- **The words are the event's.** The `Running` the runtime hands to `state` and `viewModel` is
  data: the id, the operation, the mode, the task, the subject, the effect and its progress,
  and `call(op)` reads what the call was made with
  ([ADR 0131](0131-a-reading-hook-reads-what-a-call-in-flight-was-made-with.md)). It has no
  `doing`. The runtime asks the `doing` hook once per call, when it builds the event, and the
  entry of the event holds the text.
- **A view model lists no calls.** What a view shows of a call that every view could show, its
  words, its progress, whether it can be cancelled, a shell reads from the event. A view model
  still says what only its view knows of a call, such as the row a load belongs to.

## Considered options

- **The calls in every view model.** The option ADR 0058 refused for `doing` holds for
  progress too: a shell that shows it of any view reads a field nothing ties to the view.
- **The progress as a tagged union in the entry**
  ([ADR 0061](0061-a-tagged-union-crosses-the-c-abi-as-a-tag-and-a-pointer-per-case.md)).
  `<p>_running` would have a pointer per effect with progress and so a layout per machine,
  where the structs of the library's own are the same for every machine. The entry already
  holds the tag, its `effect`.
- **One progress type for the whole machine.** ADR 0027 refused it.
- **An event of its own for a progress report.** A shell would keep the latest report of each
  call beside the event it renders, which is state a shell doesn't hold.
- **`doing` asked lazily, by a function of the `Running` a hook gets.** The hook that reads
  state would hold a way to call a hook of the app core, for words no condition reads.

## Consequences

- GitDesk's `InFlight`, the `activity` of every view model and `activity` in
  `src/app/view_models.zig` go. `t.ViewModel` holds a `notice` alone.
- The macOS shell reads the phase and the percent of a call with `gd_progress_as_Progress`
  ([ADR 0068](0068-the-header-reads-the-progress-of-a-call-by-its-type-too.md)).
- An event is larger by the progress data of each call that reported some.
- The tests of the header read a progress through the new functions in C99 and C++17, and
  compare the layout of `<p>_running` with the Zig side.
- ADR 0058 says a view model's `activity` lists the requests with their progress; it is
  brought in line, as are `uim/docs/architecture.md` §6.5 and §7.2 and `docs/architecture.md`.
