# To do

Small things that are known and not done. Larger open questions are in
[docs/architecture.md](docs/architecture.md), section 8.

## UI machine library in Zig (`uim`)

- [ ] **Move the remaining checks into the generator.** Variables against the state schema,
  `$.payload`/`$.error`/`$.params` scoping, required params and their types, dropped params,
  detached operations and reachability are only checked by `prototype/uim/uim.py check`.

## GitDesk app core (`prototype/uim/gitdesk_app.py`)

- [ ] **Port the app core to Zig and export the C ABI.** The host and `uim.abi` are there, but
  nothing exports `gd_*` yet: there is no Zig app core and no executor (architecture.md,
  section 6.5).
- [ ] **Highlight a selected file at once.** `selection.file` is set when the diff arrives, so
  the row is highlighted only after `Op.LoadDiff` finishes.
- [ ] **Show repository aliases.** `Op.SetRepositoryAlias` sends the alias to the executor, but
  the repository list still shows the last part of the path.
