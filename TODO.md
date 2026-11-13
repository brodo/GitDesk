# To do

Everything that is known and not done: small tasks as checkboxes, larger open questions
below them.

## GitDesk app core (`prototype/uim/gitdesk_app.py`)

- [ ] **Port the app core to Zig and export the C ABI.** The host and `uim.abi` are there, and
  `zig build header` writes the header, but nothing exports `gd_*` yet: there is no Zig app core
  and no executor (architecture.md, section 6).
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
  like GitDesk, needs no `open_window`; check that GitDesk's machine and prototype need no other
  change.

### Types in Ziggy schema ([ADR 0024](docs/adr/0024-machine-types-are-written-in-ziggy-schema.md))

- [ ] **Loader.** Read a `.ziggy-schema` file beside the machine; the machine names types where it
  embeds JSON Schema now. Reject unions with payloads.
- [ ] **Checker.** Param compatibility and the state variables of conditions look types up.
- [ ] **Generators.** One set of `extern struct`s for the header and the Zig side, named after the
  types instead of invented for inline objects; conditions and invariants as Zig code.
- [ ] **Typed runtime.** `Runtime(M)` generic over the generated machine, on Zig structs instead of
  `std.json.Value`; drop the JSON Schema validator and the debug-build checks of the app core.
- [ ] **Host and C ABI.** Pass the structs through without `cstruct.zig`'s conversion; check only
  what a type can't hold (enum values out of range, `NULL` strings, invalid UTF-8).
- [ ] **Typed executors.** Drop the adapter of `Executor.typed`; executors take and return the
  generated types.
- [ ] **Simulator.** Make random values from the types.
- [ ] **Tests.** Generate the small machines of the tests at build time instead of loading them
  from strings.
- [ ] **`uim-gen --json`.** Write JSON Schema made from the types, for the Python prototype and for
  editors.
- [ ] **Convert GitDesk's machine.** Name every inline schema, and keep each constraint as a
  `/// constraint: …` doc comment on its field; `grep -rn "constraint:"` must then list all 114.

### Open questions

- Where the constraints of GitDesk's machine go (`minLength: 1` ×88, `minimum` ×18, `minItems: 1`
  ×7, `const` ×1): checks in the app core, a uim annotation on the field, or nowhere.
