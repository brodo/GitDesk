# A reading hook reads what a call in flight was made with

The hooks `state` and `viewModel` are handed `running`, the calls in flight as data: the id, the
operation, the mode, the task, the subject, the effect a call waits for and its progress
([ADR 0064](0064-an-entry-of-running-carries-its-progress-and-its-words-are-built-once.md)).
Not the action that led to a call, its payload, its params or the request `prepare` made, which
`step`, `doing` and the other hooks of a call get in `Call(op)`
([ADR 0047](0047-a-reducer-gets-its-request-and-an-action-has-the-types-of-its-case.md)). So a
view model could not say what a call in flight is for: which file a call that reads a diff
reads, or what a call that waits for its turn
([ADR 0079](0079-prepare-only-reads-and-a-call-changes-the-model-in-its-first-step.md)) is
about to change. The app core keeps no table of the calls
([ADR 0039](0039-a-hook-is-called-with-the-types-of-its-case.md)), and `prepare` writes nothing,
so the model can't say it either.

- **`Running.call(comptime op)` is the call as the other hooks of a call get it:** a `?Call(op)`,
  with its action and the payload, its params, the request `prepare` made, its subject, the
  step it waits for and what it kept, read-only. It is null for a call of another operation. An
  app core reads it where it names the operation, so every value has the type of that one.
- **It reads the runtime's record of the call.** A `Running` the runtime hands a hook holds a
  pointer to its call, `made`, which `call` reads; what it reads lives as long as the call, so
  for the hook it was handed to, as every value a hook is handed. Only the runtime makes a
  `Running`, and every one has the record; a driver has the list from the runtime
  ([ADR 0203](0203-a-driver-has-the-calls-in-flight-from-the-runtime-and-an-event-hands-none-to-a-hook.md)).
- **A call waiting for its turn has all of it but a step.** It was prepared when it was made,
  so its request is there before its first step: `call.request` is set for every call in
  `running`, and `call.step` and `call.effect` are null until its turn comes.
- **It reads, and writes nothing.** `Call(op)` holds `kept` as a `*const`, as `doing` gets it
  ([ADR 0063](0063-a-call-keeps-a-value-of-the-app-cores-between-its-steps.md)); `state` and
  `viewModel` are reading hooks on a `*const` app core
  ([ADR 0062](0062-a-hook-that-only-reads-gets-a-const-app-core.md)), and keep nothing of a call
  past the hook. The runtime stays the one table of calls.
- **The event holds no record.** An entry of the `shown` event's `running` has the fields of a
  `Running` but `made`, and what the call is doing: an event is data a driver copies whole,
  such as the simulator, and it outlives the calls it lists. An entry is not handed to a hook:
  a driver that wants what a hook says of the calls asks the runtime
  ([ADR 0203](0203-a-driver-has-the-calls-in-flight-from-the-runtime-and-an-event-hands-none-to-a-hook.md)).
  Nothing of it crosses the C ABI: the request of an operation stays in the core
  ([ADR 0017](0017-how-a-value-crosses-the-c-abi.md)).

In GitDesk:

- The diff area says the changes load while the call made for the selection reads them: the
  view model finds the `Op.LoadDiff` in `running` whose request is the diff of the file
  selected, or of the commits selected
  ([ADR 0133](0133-the-diff-area-says-the-changes-load-while-a-call-reads-them.md)).
- A file is selected when the call that loads its diff starts, which is at once, since the call
  only reads the repository and waits for no turn
  ([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). The case of a file
  that a waiting call will select doesn't arise in GitDesk; a view model of another app reads
  it the same way.

## Considered options

- **The request, the action and the payload as fields of `Running`,** on the runtime's unions:
  `request: M.OpRequest`, `action: ?M.Action`, `payload: M.Payload`. An app core would name the
  case of a union by the name of an operation, which ADR 0039 ended: a request of another
  operation would compile.
- **A type of its own of what a call was made with,** `Made(op)`: its action, its params and
  its request. A third type of a call beside `Call(op)` and `StepCall(op)`, whose two already
  get in the way
  ([ADR 0067](0067-the-call-of-a-step-has-its-request-and-reads-as-the-call-of-the-other-hooks.md)),
  and a function a view model shares with `doing` would take one of two. `Call(op)` is what a
  reading hook of a call gets already.
- **A hook per call for the view model,** handed `Call(op)` for each call in flight. A view
  model is built per view, and what it shows of the calls is the view's to decide; one hook per
  call would build what the view then merges.
- **The app core keeps what a call is for in the model,** when the call is made. `prepare` only
  reads (ADR 0079), a call that waits changes nothing until its first step, and a table by the
  call's id is the one ADR 0039 removed.
- **The record of the call in the event too.** The simulator copies an event whole, and an
  event outlives the calls it lists: the next message frees a call that ended. A shell reads no
  request, and a Zig driver that wants one asks the runtime, `Runtime.request(id)`.
- **The request over the C ABI.** It has no C layout to have, and a shell shows what a view
  model says.

## Consequences

- `uim/src/runtime.zig`: `Running` has `made` and `call`; `Entry` holds the fields of a
  `Running` but `made`; the function that makes a `Call(op)` of a call is the runtime's, which
  `App.of` and `Running.call` share.
- `uim/test/steps_test.zig` reads, in `state`, what a save that waits for its turn was made with
  and what a pull in flight was, and that an entry of the event has none (ADR 0203).
- `uim/docs/architecture.md` §7.1 and `uim/docs/ui-machine-format.md` §10 say what a reading
  hook reads of a call in flight.
- ADR 0063 says what a call keeps is no field of `running` and a reading hook reads it through
  `call`; ADR 0064 says a `Running` reads what its call was made with; ADR 0079 refuses its
  option of a selection made from the calls in flight for what the model would then not say.
