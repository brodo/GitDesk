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

The machine's types are written in Ziggy schema. `uim-gen` makes Zig types and C structs of them,
and the runtime, the host, the executors, the C ABI and the simulator work on those. The compiler
is a module of its own, and the module an app links reads no Ziggy and holds no JSON.

- [ ] **Out of memory in the host and the C ABI.** `test/oom_test.zig` fails each allocation in
  turn on a session of the runtime, and `test/typed_test.zig` runs one session of the C ABI out
  of memory. Nothing fails each allocation of the host in turn.
- [ ] **Doc comments on types.** Ziggy 0.3.0's schema parser refuses a doc comment above any
  top-level type but the first (`unexpected token`), and Ziggy schema has no other comments, so
  the types of GitDesk's machine have none; their fields do. Report it upstream, and document the
  types once it is fixed.

### Simpler core, fewer copies (ADRs 0030 to 0034)

- [x] **One copy per value** ([ADR 0030](docs/adr/0030-the-runtime-and-the-host-copy-a-value-once.md)).
  One copy of context and payload per request, frames freed when the next message begins,
  counted requests in place of the job's copy, `slice` into the caller's arena, no `shown` in
  `Rejected`.
- [x] **`Payload` as a union** ([ADR 0031](docs/adr/0031-a-payload-is-a-union-of-the-payload-types.md)).
  Generator, runtime, C ABI and simulator; `Schema` becomes a type's index.
- [x] **Requests through `takeStarted` only** ([ADR 0032](docs/adr/0032-requests-leave-the-runtime-one-way.md)).
- [ ] **The compiler's own form of a machine** ([ADR 0033](docs/adr/0033-the-compiler-has-its-own-form-of-a-machine.md)).
  It holds the type docs and the action constants; the tables shrink to what the runtime indexes.
- [ ] **Ids on the C ABI** ([ADR 0034](docs/adr/0034-the-c-abi-takes-ids-not-names.md)). Constants
  for actions, forms, notification kinds and lists in the header; `sendFrom` goes.
- [ ] **Small things.** `Runtime.Options` is empty; the comment at the top of
  `uim/src/compiler/main.zig` still speaks of notes about JSON text.

### Open questions

- Where the constraints of GitDesk's machine go: checks in the app core, a uim annotation on the
  field, or nowhere. The machine had `minLength: 1` ×88, `minimum` ×18, `minItems: 1` ×7 and
  `const` ×1; types that were the same merged, so `grep -rn "constraint:" docs/ux` lists 75 lines
  that hold all of them but one `minLength: 1`, on `topic`, which is now a union.
