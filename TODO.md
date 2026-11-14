# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core

- [ ] **Write the app core in Zig and export the C ABI.** The host and `uim.abi` are there, and
  `zig build header` writes the header, but nothing exports `gd_*` yet: there is no Zig app core
  and no executor (architecture.md, section 6). The app core is ported from `gitdesk_app.py`,
  which git's history has
  ([ADR 0036](docs/adr/0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md)).
- [ ] **Simulate GitDesk.** A `World` with the values a user could pick and the invariants that
  need the world; `test/gitdesk_invariants.zig` has those about the live state.
- [ ] **Validate what a type can't say.** A path, a name or a sha that must not be empty, a line
  number or a page size that must be at least 1, a count that must not be negative and a list of
  shas that must not be empty are not in the types. The app core checks them where a value comes
  in: a payload, the fields of a form, a result.
- [ ] **Highlight a selected file at once.** `selection.file` is set when the diff arrives, so
  the row is highlighted only after `Op.LoadDiff` finishes.
- [ ] **Show repository aliases.** `Op.SetRepositoryAlias` sends the alias to the executor, but
  the repository list still shows the last part of the path.

### Open questions

- How the Zig executors queue git commands per repository, and whether a fetch started by a task
  should be skipped or wait while another git command runs.

## UI machine library (`uim/`)

### Several windows ([ADR 0023](docs/adr/0023-windows-share-one-core-with-a-view-stack-each.md))

- [ ] **Runtime.** A view stack, revision and blocking slot per window; one model and one table of
  requests in flight. A request remembers its window, and its routes open views there.
- [ ] **Messages and events.** `open_window` and `close_window`; `send`, `edit`, `slice` and
  `Shown` name their window. Tasks and `notify` show every window's top view again.
- [ ] **Closing a window.** Decide per mode what happens to its requests in flight (cancel a
  blocking one, let concurrent ones finish), and test it.
- [ ] **Host, C ABI and header.** A window id on the functions and on `app_shown`.
- [ ] **Simulation.** The simulator opens and closes windows and acts in any of them; a generic
  invariant: a blocking request blocks only its own window.
- [ ] **One-window apps stay simple.** `start` opens the first window, so an app with one window,
  like GitDesk, needs no `open_window`; check that GitDesk's machine needs no other change.

### A smaller runtime ([ADR 0037](docs/adr/0037-the-runtime-aborts-without-memory-refuses-one-way-and-builds-nothing-at-run-time.md))

- [ ] **Abort when memory runs out.** Hooks and message functions lose their error unions; the
  OOM test and its machine go.
- [ ] **Refuse with `rejected` only.** No error set in the runtime; a reason enum on `rejected`,
  in the runtime, the host, the C ABI and the header; `cancel` returns an event.
- [ ] **Tables complete at compile time.** The actions of each view with what the runtime
  looks up; no `Runtime.compile`, no lists of names in `Tables`, one `reachesExclusive`.

### The machine in Zig ([ADR 0036](docs/adr/0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md))

- [ ] **Doc comments in the header.** The header is written from the Zig types, and Zig can't
  read a doc comment at compile time, so a struct and a field of the header have none.
- [ ] **Tests of what doesn't compile.** `test/check_test.zig` reads the problem of a machine
  that the library's checks refuse. Nothing tests what Zig's compiler or the header refuse: an
  unknown target, a type without a C layout, two things that need one C name.

### Open questions

- None.
