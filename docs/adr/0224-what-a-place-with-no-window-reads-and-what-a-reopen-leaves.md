# What a place with no window reads, and what a reopen leaves

The runtime with many windows
([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md), its step 4)
is built, and met eight cases the ADRs don't say. Built one way each:

1. A projection can't be read in a place reached in no window: `project` is handed a window.
2. An error of a call made in no window shows in the window the call opens or brings forward;
   with `.openEach`, in the last; with `.stay` or `.quit` it is kept in the app's slot, where a
   route reads it and no event shows it.
3. A source of a kind may start a task of the app; a source of the app starts no task of a kind.
4. An edit that can't be read counts in the window in front, until the C ABI names the window.
5. At a `.reopen`, the window's concurrent calls and tasks go on, with the window they were
   made in, and are not waited for.
6. A `.reopen` reached through an operation's error route while the slot is held fails that
   operation with `Busy`, which is routed again: a machine can go round until it fails with
   `loop`.
7. A window's counts of edits and refusals are kept over a `.reopen`.
8. A cancel of a call of a closing window is taken, though its entry says it can't be cancelled.

## Decision

- **A projection is read with no window too.** `project` is handed the window, or none in a
  place reached in no window; the runtime keeps the answers per window and once for the app. A
  projection is of a param, and is read wherever that param is in the context: one of a param
  that only a window's params give is refused in a place with no window, as any read of that
  param is, and no other rule is added.
- **A `Busy` of a `.reopen` met while an error is routed is not routed again.** The routing
  ends there: the window stays as it is, with the error that was being routed.
- **An error of the app's that no window shows is in the event.** The shown event gains the
  app's error, beside `app_actions`, for a shell to show where it shows what belongs to no
  window; an accepted action clears it, as a window's.
- **A cancel of a call of a closing window is refused,** as its entry says.
- **The rest is as built:** 2 for a call that opens a window, 3, 4, 5 and 7.

## Considered options

- **No projection in a place with no window.** A feature of the library narrowed by how a hook
  is handed its window.
- **The checker refuses a `.reopen` in every error route.** An operation that fails couldn't
  begin its window again, which is what a failed open may want.
- **An error of the app's kept and not shown.** A failure of the start that no one sees.
- **A `.reopen` waits for the window's concurrent calls,** or ends them. A close does; a reopen
  is taken at once where the slot is free, and a read that is under way does no harm to the
  window that begins again.
- **The counts set back at a `.reopen`.** They count what the runtime received in the session.

## Consequences

- To undo: as ADR 0216. The shown event gains a field, which the host and the C ABI hand on
  from step 5; no log's format changes beyond that step's.
- ADR 0216's bullets on the hooks, the targets, a close and the event say it, and the spike of
  the windows tries each.
