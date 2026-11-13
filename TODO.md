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
- For several windows: what they share of a repository's model.

## UI machine library (`uim/`)

- [ ] **Test the C structs on a 32-bit target.** The header test compares sizes and field offsets
  with the Zig side on the native 64-bit target only.
- [ ] **Test a struct payload on an operation an executor runs.** The session test sends structs
  only through operations the shell resolves.
- [ ] **Test the out-of-memory event through an exported core.** `EventBuffer.fill` under failing
  allocations and the static event are tested separately, not the path through `onEvent`.
- [ ] **Format a machine file.** `uim.py fmt` lays out the JSON form only; nothing lays out a
  `.ziggy` file.
- [ ] **Check that a machine file writes structs and dictionaries where the format says.** The
  loader reads Ziggy's dynamic value, which doesn't keep the difference; `ziggy.Ast` does.

### Open questions

- Typed error data, and typed executor interfaces in Zig generated from the schemas.
- Schemas for view models, subjects, `notify` data, form fields and list windows. They have none
  in the machine file, so they cross the C ABI as JSON text
  ([architecture.md, section 6.5](uim/docs/architecture.md#65-c-abi)).
- How several windows share a core: one view stack per window or one core per window, and what
  they share (the model, requests in flight, settings).
