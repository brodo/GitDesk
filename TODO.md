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

### Typed error data ([ADR 0020](docs/adr/0020-error-data-schemas-are-declared-by-error-name.md))

- [ ] **Declare error data in the format.** A top-level map from error name to schema in the
  machine file, the format doc, `ui-machine.schema.json`, `load.zig` and `check.zig`.
- [ ] **Check error data in the runtime.** Data that doesn't match its schema turns the failure
  into `Internal`, as a bad result does.
- [ ] **Send error data as a struct.** `app_op_error.data` becomes a `const void *` selected by an
  error id, with an `APP_ERROR_` constant per declared name; JSON text for undeclared ones.
- [ ] **Type GitDesk's error data.** `Git.MergeConflict`, `Git.PushRejected` and the other errors
  in `docs/ux/gitdesk-ui.ziggy` that carry data.

### Typed Zig executors ([ADR 0021](docs/adr/0021-uim-gen-writes-typed-zig-executor-interfaces.md))

- [ ] **Generate Zig types.** `uim-gen --zig` writes a struct per request, result and error data
  schema, by the C naming rules, and a build step that writes it next to the header.
- [ ] **Typed executor adapter.** `Executor.typed(Op, impl)` parses the job's payload into the
  request struct, calls `run(job, request) !Result` and turns the result back into a value;
  a typed error carries its data struct.
- [ ] **Test it.** A test executor on the generated types runs through `Host`, and a schema outside
  the struct subset stays `std.json.Value`.

### Schemas for the remaining JSON text ([ADR 0022](docs/adr/0022-every-value-crossing-the-abi-has-a-schema.md))

- [ ] **Format.** Add `view_model` and `lists` per view, `subject` per operation, top-level
  `notifications` by kind and `fields` per form, in the format doc, the JSON schema, `load.zig`
  and `check.zig`.
- [ ] **Runtime checks.** Check notify data and form fields always (reject an unknown notify
  kind); check view models, list items and subjects only in debug builds, tests and `sim`.
- [ ] **C ABI.** Make each of them a struct in `gen_c.zig` and `abi.zig`: `app_shown.view_model`,
  the subject of an effect, `app_notify`, `app_edit` and the items `app_slice` returns.
- [ ] **Docs.** Update architecture.md §6.5 (the "JSON text" bullet) and ADR 0019's consequences
  that still list these values as text.
- [ ] **GitDesk machine.** Write the schemas for every view model, subject, notify kind, form and
  list in `docs/ux/gitdesk-ui.ziggy`, and make the prototype check them.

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
