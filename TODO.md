# To do

Small things that are known and not done. Larger open questions are in
[docs/architecture.md](docs/architecture.md), section 8.

## UI machine library (`prototype/uim`)

- [ ] **Check param types statically.** The checker verifies that required params are supplied,
  but not that the type a view or payload supplies matches the type the receiving view or
  operation declares. A mismatch shows up at runtime as the error `Internal`.
- [ ] **Decide what a `slice` for an unknown list does.** It fails the machine today. Since the
  shell asks for a list by name, a stale or mistyped name might better be an error for that call
  only.
- [ ] **Shrink simulator violations.** A violation is reported with the whole message log of its
  seed. Reduce it to a shortest sequence that still violates.
- [ ] **Find out why a batch simulation run stalled.** One run of
  `gitdesk_sim.py --seeds 300 --steps 400` didn't finish within ten minutes; the same seeds pass
  one at a time in about a second each.

## UI machine library in Zig (`uim`)

- [ ] **Write the host.** The Zig runtime has no driver yet: the mailbox, the event callback,
  executors on a thread pool, and the C ABI (architecture.md, section 6).
- [ ] **Align `take_started` in the Python reference.** The Zig runtime leaves out a request that
  a newer one replaced before the host took it; `uim.py` still hands it out.
- [ ] **Move the remaining checks into the generator.** Variables against the state schema,
  `$.payload`/`$.error`/`$.params` scoping, required params, dropped params, detached operations
  and reachability are only checked by `prototype/uim/uim.py check`.

## GitDesk app core (`prototype/uim/gitdesk_app.py`)

- [ ] **Highlight a selected file at once.** `selection.file` is set when the diff arrives, so
  the row is highlighted only after `Op.LoadDiff` finishes.
- [ ] **Show repository aliases.** `Op.SetRepositoryAlias` sends the alias to the executor, but
  the repository list still shows the last part of the path.
