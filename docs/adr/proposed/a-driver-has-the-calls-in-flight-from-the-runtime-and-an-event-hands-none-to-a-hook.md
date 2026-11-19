# A driver has the calls in flight from the runtime, and an event hands none to a hook

The reading hooks `state`, `viewModel` and `project` are handed `running`, the calls in flight,
and read what a call was made with through `Running.call(op)`, which reads the runtime's record
of the call, `made`
([ADR 0131](../0131-a-reading-hook-reads-what-a-call-in-flight-was-made-with.md)). The runtime
builds the list with the records (`runningList`, `runningOf` in `uim/src/runtime.zig`) for each
hook it calls: the live state (`liveState`), each view model of an event (ADR 0169) and each
projection (`answer`).

The `shown` event lists the calls too, as `Entry`s: the fields of a `Running` but `made`, and
`doing`. An event is data a driver copies whole and that outlives the calls it lists, so an
entry holds no record. Yet the event turns its entries back into calls for a hook:
`Entry.data()` is a `Running` with `made` null, and `Shown.calls(a)` the list of them. And
`made` is optional, so a driver builds a `Running` without one. Through either, `call(op)` is
null for every call, and a hook that reads it answers as though no call of `op` were in flight:
what the driver computes differs from what the runtime computed, without a word.

The drivers:

- **The simulator** reads the live state from the runtime (`sim.rt.state()` in `liveState` and
  its generic invariants, `uim/src/sim.zig`), and the view models from the event.
- **The journeys** (`test/journey.zig`) drive a runtime and read its events; where they call a
  hook themselves, they pass no calls (`j.app.viewModel(…, &.{})` in `test/journey_dialogs.zig`).
- **The host** hands events on, and the C ABI copies their entries without the record
  (ADR 0017); a shell runs no hook.
- **A replay of the message log** drives a runtime, whose hooks get the records.
- **GitDesk's worlds** check their invariants on `app.state(arena, shown.calls(arena))`
  (`World.check` in `test/fake_git/world.zig`, and in `test/gitdesk_machine_test.zig`): the
  state of the event's entries, with no record. GitDesk's `state` reads only the operation of
  each call (`App.remoteCall` in `src/app.zig`), so it agrees with the runtime's today; once it
  reads a `call(op)`, the invariants check a state the conditions never read. Its one reader of
  `call(op)` is a view model (`loadsSelected` in `src/app/view_models.zig`), which no driver
  builds from an event.

`Shown.calls` and `Entry.data` have no other caller in the repository; `uim/test/steps_test.zig`
holds that what they give has no call.

## Decision

- **A `Running` is the runtime's.** `made` is a field every `Running` has, not an optional one:
  a driver can't build one, and `call(op)` is null only for a call of another operation.
- **An event hands no call to a hook.** `Entry.data()` and `Shown.calls()` go. An entry is
  what a shell and a driver read of a call: its id, operation, mode, task, subject, effect,
  progress and `doing`. `Entry.of` stays the runtime's way to make one from a `Running`.
- **A driver that wants what a hook says of the calls in flight asks the runtime,** which runs
  the hook with its records: `Runtime.state()` for the live state, `Runtime.answer(p, argument)`
  for a projection, and the event's own view models, built with the same records. Each is the
  runtime's while no message is handled after it.
- **`Runtime.running(a)` hands a driver the list the hooks get,** with the records, valid until
  the next message: for a driver that calls a hook itself, with params of its own, while calls
  are in flight. A driver that calls one with no calls passes `&.{}`, as now.

## Considered options

- **The record in the event.** Refused in ADR 0131: the simulator copies an event whole, and
  the next message frees a call that ended, so a copy would point at freed memory.
- **`Shown.calls` finds the records in the runtime** by the ids of the entries. An event the
  runtime has moved on from lists calls it no longer holds, and a call it holds may have taken
  a step since: what the hook read would be neither the event's nor the runtime's.
- **As it is, with the null documented.** A hook can't tell a call with no record from no call
  of the operation; the difference shows only where a check fails, or doesn't.
- **`made` stays optional for tests.** A `Running` a test builds would answer as one with no
  call, the same silent difference, and no test in the repository needs one but to show that.
- **The world's `check` is handed the live state** beside the event. A world reaches the
  runtime already, as `sim.rt` or the runtime of its core (`Core.check` in
  `test/gitdesk_world.zig` reads `core.runtime.calls`); every world would take one more
  argument for one value the runtime gives.
- **No `Runtime.running`,** so that a hook is run by the runtime alone. A driver that calls a
  view model itself, for params no view has open, would have no way to hand it the calls in
  flight, and would pass none.

## Consequences

- To undo: `Entry.data()` and `Shown.calls()` come back and `made` is optional again; not hard.
  The C header, the format of a log, the settings a shell passes and what a world of the
  simulator implements don't change: an entry's fields are those of the C `app_running`, and
  the check of a log's line hashes them as now.
- `uim/src/runtime.zig`: `Running.made` without a default; `Entry.data`, `Shown.calls` go;
  `runningList` is public as `running`. `uim/test/steps_test.zig` reads a call through
  `Runtime.running` while it waits for its turn, and holds that an `Entry` has no `call`;
  `uim/test/typed_test.zig` builds its entries as `Entry`s, not from a `Running`.
- `uim/docs/architecture.md` §7.1 and `uim/docs/ui-machine-format.md` §10 say that an entry of
  an event is not handed to a hook, and a driver has the calls from the runtime. ADR 0131's
  bullets on `Entry.data()` and on a `Running` a driver builds link here.
- GitDesk: the worlds check their invariants on `Runtime.state()`: `Core.check` of
  `test/gitdesk_world.zig` hands the fake's `check` (`test/fake_git/world.zig`) the state of
  `core.runtime` in place of reading it from the event, and the world of
  `test/gitdesk_machine_test.zig` reads `sim.rt.state()`. TODO.md's entry "The entries of a `Shown` event carry
  no record of their call" goes.
