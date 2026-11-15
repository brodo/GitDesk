# The call of a step has its request, and reads as the call of the other hooks

`step` gets the call as `StepCall(op)`, and the other hooks of a call get it as `Call(op)`
([ADR 0063](0063-a-call-keeps-a-value-of-the-app-cores-between-its-steps.md)). Three things an
app core writes around the two types say nothing of the app:

- `StepCall(op).request` is optional, as it is in `Call(op)`, which `prepare` gets before
  there is a request. By the first step `prepare` has made it, so every step reads
  `call.request.?`.
- A function that `step` and another hook both use, such as one that records a failure, gets
  one of two types with the same fields, and takes `call: anytype`.
- `call.effect` names the effect of a step among all effects, but its request is a case of
  `M.StepOf(op)`, so words common to the effects of every operation build an `M.Request` from
  it by the name of its tag.

The decision:

- **`StepCall(op).request` is an `M.OpRequestOf(op)`.** It is not optional: a call takes no
  step before `prepare` made its request. For an operation without a request type it is the
  empty request every such call has.
- **`call.read()` of a `StepCall(op)` is the call as a `Call(op)`:** the same values, with
  `kept` as a `*const` and without `keep`. A function that `step` and another hook use takes a
  `Call(op)`, and `step` hands it `call.read()`.
- **`M.requestOf(comptime op, step: M.StepOf(op)) M.Request`** is the request of a step as one
  of all effects, beside `M.effectOf`
  ([ADR 0063](0063-a-call-keeps-a-value-of-the-app-cores-between-its-steps.md)). It copies
  nothing the step points to.
- **`Call(op)` stays as it is.** `prepare`, `subject` and `applyError` for a call that was not
  prepared get it before there is a request, a subject or a step, so those stay optional
  there.

## Considered options

- **`call: anytype` in the function both use.** Its signature says nothing of what it takes,
  and a field it reads that one of the types lacks is an error where it is called.
- **One call type, with `kept` and `keep` as parameters of `step`.** ADR 0063 put them on the
  call. The request would stay optional in `step`, since the one type also serves `prepare`.
- **A type for each state of a call:** asked for, made, in a step. Every field would be there
  or not by its type. It is three types where two already get in the way, and `applyError`
  hears of a call in either of two states.
- **The `Call(op)` as a field of `StepCall(op)`.** Every read in `step` would be a level
  longer, `call.call.subject`, for the one function that wants the whole.
- **The request of the step as a field of every call,** `call.asked: ?M.Request`. It would be
  built for every hook that gets a call, for the few that read it.

## Consequences

- GitDesk's steps read `call.request`. `failed` in `src/app.zig` takes a `Rt.Call(op)`, and
  `requestOf` in `src/app/steps.zig` goes: `stepFailed` calls `M.requestOf`.
- The library's test apps read `call.request` in `step`.
- ADR 0063 says a function of `step` and another hook gets one of two types; it is brought in
  line, as are the doc comments of `Call` and `StepCall`, `uim/docs/architecture.md` §7.3 and
  `uim/docs/ui-machine-format.md` §10.
