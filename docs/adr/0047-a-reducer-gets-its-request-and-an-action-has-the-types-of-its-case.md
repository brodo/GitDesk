# A reducer gets its request, and an action has the types of its case

The reducer is the hook `step`, which folds the outcome of each effect and refuses a result by
failing the operation
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md));
that a call carries its request, and what `Call(op).action` names, stand.

A reducer got the call and the result, not the request `prepare` made, so GitDesk's app core
worked the request out again from the model, and it could not refuse a result. The action of a
call was any action of the machine, and `send` took any payload. Now a call carries its request
and the actions that can reach its operation, a reducer may refuse a result, and `send` in Zig
takes the payload of the action it names.

- **A call carries its request.** `Call(op).request` is the `?M.RequestOf(op)` that `prepare`
  made: set for `subject`, `apply`, `applyError` and `onProgress`, null in `prepare` and for a
  call that made none. For an operation without a request type it is `?void` and says only
  whether a request was made. It lives as long as the request is in flight, which covers every
  hook that gets it.
- **The id of a call orders its requests.** Ids grow with each request the runtime makes, so a
  reducer tells which of two requests is newer by `call.id`. GitDesk keeps the id of the request
  whose diff is shown, and a refresh older than it leaves the diff alone.
- **`apply` may refuse a result.** It returns `?Rt.OpError`, an error of the machine as
  `prepare`'s `fail` is, or null; an app core that never refuses may return `void`. A refused
  result is a failure of the request: the runtime checks its data like an executor's, calls
  `applyError` with it, and follows the operation's error route in the modes that follow one.
  A call that made no request may be refused too, and follows the error route at once.
- **`Busy` is decided before `prepare`.** A blocking or detached operation reached while the
  slot is taken is not prepared: the call fails with `Busy`, and `applyError` gets it with no
  request and no subject. So `prepare` only runs for a call whose request the runtime then
  makes. `applyError` hears of every error of a call but the one its own `prepare` returned.
- **A driver reads a request in flight by its id.** `Runtime.request(id)` returns it while it is
  in flight, and null after.
- **`Call(op).action` names only the actions that can reach `op`.** `M.ActionOf(op)` is a union
  of them, each case holding the payload of its action
  ([ADR 0050](0050-an-action-has-one-payload-type-and-a-call-carries-it-with-its-action.md)),
  and the field is `?M.ActionOf(op)` if the operation can also run without an action:
  on the way from `start`, or as the operation of a task (`M.CallAction(op)` is the field's
  type). The checks find the set by following
  targets as the runtime does: from an action's `do`, with its `then` in place of the first
  operation's, through every case of a route, the `then` and the error routes of an operation
  (its own and the machine's), up to a view; a task reaches its operation only. An app core
  switches over it without an `else`, so an action that newly reaches an operation doesn't
  compile until the app core handles it. An operation one action reaches has an enum of one.
- **`send` in Zig takes the payload of its action.** `M.PayloadOf(action)` is the payload type
  the action names, `void` for none; an action has one in the whole machine
  ([ADR 0050](0050-an-action-has-one-payload-type-and-a-call-carries-it-with-its-action.md)).
  `Runtime.send` and `Host.send` take the action at compile time; `sendAny` takes an
  `M.Action` and an `M.Payload` for a value that arrives at run time, from the C ABI or the
  simulator, and refuses a payload of the wrong type as `wrong_payload`.
- **What of [ADR 0038](0038-the-app-core-checks-what-a-type-cant-say.md) this replaces:** that a
  result which breaks a rule is dropped with a notice while the machine goes on as the
  operation says. GitDesk's `apply` refuses it with `Result.Invalid`, one of the machine's
  errors, so it follows the operation's error route like a failure, and a concurrent request
  shows it as a notice.
- **What of [ADR 0039](0039-a-hook-is-called-with-the-types-of-its-case.md) this replaces:**
  that `apply` returns nothing, that the subject is what a reducer needs of its own request, and
  that `call.action` is an `?M.Action`.
- **What of [ADR 0040](0040-an-open-request-names-its-target.md) this replaces:** the
  consequence that a reducer works out again what its request said.

## Considered options

- **The request as a parameter of `apply` and `applyError`.** The subject is already on the
  call, and `onProgress` and `subject` would need it too; one field reaches every hook.
- **Keep the request in the model under its id.** That is the table of requests in flight that
  ADR 0039 removed, kept by every app core.
- **A refused result that skips `applyError`.** The app core would show the failure of a
  concurrent request twice over: once where it refuses, once for every other failure.
- **Refuse `Busy` after `prepare`, and tell the app core to undo.** Every builder that changes
  the model would need an undo, and GitDesk's would be untested: only concurrent operations,
  which are never refused, change the model in `prepare`.
- **One enum per operation that names `start` and the tasks beside the actions.** A name could
  clash with an action, and `call.task` already says which task it was. Zig can't switch on an
  optional, so an operation that runs without an action costs an `orelse` before the switch.
- **The superset the params check follows**, which starts from an action's `do` and its `then`
  both. It would name actions that never reach the operation, and the app core would handle
  them for nothing.
- **`PayloadOf` of an action with several types as `M.Payload`.** A wrong type for every view
  would compile again.

## Consequences

- GitDesk's reducers work nothing out again: which repository is current after a removal is
  decided once, by the request builder, and they read it, the alias, the created branch, the
  identity and the kind of a diff from the request.
- Every switch over `call.action` in GitDesk's app core is exhaustive. `Op.Merge` has no params:
  the constant `mergeFrom` only told the app core which action it was.
- A test sends `send(.@"changes.file.select", .{ .path = "app.js" })`, and `{}` for an action
  without a payload.
- `Result.Invalid` is one of GitDesk's `core_errors`
  ([ADR 0052](0052-the-simulator-says-where-a-value-goes-and-invents-no-result.md)); a blocking
  operation with a result that breaks a rule opens the error dialog.
