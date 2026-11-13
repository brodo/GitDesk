# To do

Small things that are known and not done. Larger open questions are in
section 8 of [docs/architecture.md](docs/architecture.md) and of
[uim/docs/architecture.md](uim/docs/architecture.md).

## GitDesk app core (`prototype/uim/gitdesk_app.py`)

- [ ] **Port the app core to Zig and export the C ABI.** The host and `uim.abi` are there, and
  `zig build header` writes the header, but nothing exports `gd_*` yet: there is no Zig app core
  and no executor (architecture.md, section 6).
- [ ] **Highlight a selected file at once.** `selection.file` is set when the diff arrives, so
  the row is highlighted only after `Op.LoadDiff` finishes.
- [ ] **Show repository aliases.** `Op.SetRepositoryAlias` sends the alias to the executor, but
  the repository list still shows the last part of the path.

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
