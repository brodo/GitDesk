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

The machine's types are written in Ziggy schema, the loader reads them, the C structs and the
machine's Zig types are made of them, and `uim-gen --json` writes JSON Schema made of them.
The runtime and the host still work on `std.json.Value` and check it against that
JSON Schema.

- [ ] **Typed runtime** ([ADR 0025](docs/adr/0025-the-typed-core-has-one-context-and-no-dynamic-values.md)).
  `Runtime(M)` generic over the generated machine, on Zig structs instead of `std.json.Value`;
  drop the JSON Schema validator and the debug-build checks of the app core. Actions build a
  `Context` and a `Payload` (`typed.merge`, `actionConstants`), views and operations take their
  params from it (`typed.pick`), the App hooks take and return the generated unions (`ViewModel`,
  `Result`, …), and conditions are the generated `conditions`
  ([ADR 0026](docs/adr/0026-the-core-works-on-zig-structs-and-the-abi-converts.md)).
- [ ] **Host and C ABI.** Replace `cstruct.zig`'s conversion with generated functions. `{:}T`
  crosses as a pointer and a count of `{key, value}` entries, so every value with a type is a C
  struct and JSON text leaves the ABI. `uim-gen` writes a copy function per C struct that copies a
  value passed in into core-owned memory and checks what a type can't hold (enum values out of
  range, `NULL` strings, invalid UTF-8) and turns it into the core's Zig struct, and one that
  writes a Zig struct as a C struct into an event's buffers (ADR 0026).
- [ ] **Typed executors.** Drop the adapter of `Executor.typed`; executors take and return the
  generated types.
- [ ] **Simulator.** Make random values from the types.
- [ ] **Tests.** Generate the small machines of the tests at build time instead of loading them
  from strings.
- [ ] **The compiler apart from the runtime** (ADR 0026). `load`, `check`, `types` and `gen*` go
  into a module of `uim-gen` and the checker tests. The `uim` module an app links keeps the
  tables, the runtime, the host, the C ABI and the simulator, without Ziggy, and `m.Machine` drops
  what only a loaded machine needs (the JSON text of `Schema`, `defs`, `doc`).
- [ ] **Doc comments on types.** Ziggy 0.3.0's schema parser refuses a doc comment above any
  top-level type but the first (`unexpected token`), and Ziggy schema has no other comments, so
  the types of GitDesk's machine have none; their fields do. Report it upstream, and document the
  types once it is fixed.

### Open questions

- Where the constraints of GitDesk's machine go: checks in the app core, a uim annotation on the
  field, or nowhere. The machine had `minLength: 1` ×88, `minimum` ×18, `minItems: 1` ×7 and
  `const` ×1; types that were the same merged, so `grep -rn "constraint:" docs/ux` lists 75 lines
  that hold all of them but one `minLength: 1`, on `topic`, which is now a union.
