# A call keeps a value of the app core's between its steps

`step` is handed the step that just ended and nothing of those before it
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
What a call found on the way, such as the top of a working tree, the error a command failed
with or how many commands ended, has no place on the call, so an app core keeps a table by the
call's id and frees an entry when it hears the call ended or was replaced. The runtime already
keeps every call in one table, with its request and the effect it waits for.

- **An operation names the type of what its calls keep,** with `keeps`, as it names `request`
  and says `subject`. `M.KeptOf(op)` is that type, and `void` for an operation without one.
  Every field of it has a default: a call starts with `.{}`.
- **The runtime holds the value on the call.** `step` reads and writes it through `call.kept`,
  a `*M.KeptOf(op)`. It is there from the first step to the end of the call.
- **A call has an arena for it.** `call.keep` is an allocator whose memory lives as long as the
  call: what `step` puts into `call.kept` is copied with it. The runtime frees it when the call
  ends, with `done`, with an error, or as a call a newer one replaced.
- **Only `step` writes it.** `doing` and `applyError` get the call with a `*const` to what it
  kept ([ADR 0062](0062-a-hook-that-only-reads-gets-a-const-app-core.md)). `prepare` runs
  before the call is made and sees none.
- **It stays in the core.** It is no part of `running`, crosses no C ABI and needs no C layout
  ([ADR 0055](0055-a-machine-needs-a-c-layout-only-where-the-c-abi-is-built.md)). An executor
  and a shell never see it, and the simulator makes no value of it: it is what `step` wrote.
- **A call names the effect it waits for as an `M.Effect`.** `call.effect` is that effect, null
  where `call.step` is null, and `M.effectOf(op, e)` is the `M.Effect` of a case of
  `M.EffectOf(op)`, for the tag of `last`. Words common to every operation read it without a
  switch over the effects of one.

## Considered options

- **A table in the app core, by the call's id.** It is a second table of calls beside the
  runtime's, and the app core has to hear of every way a call ends to free its entry.
- **`last` holds every step that ended, not the latest.** The runtime would keep every result
  of a call, and `step` would work out again at each step what it already knew.
- **In the operation's `request`.** The request is what the call is to do, made once by
  `prepare` and read by every step. A value that changes on the way is not that.
- **In the model, by the call's subject.** Two calls of one subject wait for each other but
  both exist, and a call without a subject has no place.
- **One type for every operation of the machine.** Each operation would see the fields of the
  others. The machine types every other value of an operation per operation.

## Consequences

- GitDesk's `Kept`, `App.calls`, `App.kept`, `freeKept` and `forget` go: the operations name
  `keeps`, and `src/app/steps.zig` reads `call.kept`.
- `applyError` frees nothing for a call that was replaced.
- `doing` in `src/app.zig` reads `call.effect`.
- A call is larger by its kept value and an arena, which an operation without `keeps` doesn't
  have.
- `uim/docs/architecture.md` §7.1, "One table", lists what a call kept among what the runtime
  holds, and `uim/docs/ui-machine-format.md` gets `keeps`.
