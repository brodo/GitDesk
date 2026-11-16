# A hook is called with the types of its case

The result and the progress data a hook is handed are an effect's, in the hook `step`, which
takes the place of `apply`
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md));
that each hook has the types of its case stands.

A hook of the app core took and returned tagged unions over the machine's views, operations,
lists and forms. The compiler checked the type of each case, but not that a hook built or read
the case it was called for, so the runtime checked that at run time and GitDesk's app core named
every operation twice. The hooks are now typed per case, and four things the app core had to
work around go with it. Nothing changes for a shell.

- **A hook is called for one case, known at compile time.** A hook that is about an operation, a
  view, a list, a form or a notification kind takes it as a `comptime` parameter and gets and
  returns the types the machine names for it: `prepare(arena, comptime op, call: Call(op))
  Prepared(op)`, `apply(comptime op, call, result: ?M.ResultOf(op)) ?OpError`,
  `applyError(comptime op, call, err)`, `onProgress(comptime op, call, data: M.ProgressOf(op))`, `subject(arena, comptime
  op, call) M.Subject`, `viewModel(arena, comptime view, params, running) M.ViewModelOf(view)`,
  `slice(arena, comptime view, comptime list, params, offset, limit) ?[]const M.ItemOf(list)`,
  `edit(comptime form, fields)`, `onOpen` and `onClose(comptime view, params)` and
  `onExternal(comptime kind, data)`. `App.of` calls them from an `inline else` over the union the
  runtime holds. There is still one hook of each kind. This replaces "App hooks" of
  [ADR 0025](0025-the-typed-core-has-one-context-and-no-dynamic-values.md).
- **The unions stay where a value is stored or comes in from outside.** The runtime, the host,
  the C ABI and the simulator's `World` hold `M.Request`, `M.Result`, `M.ViewModel` and the
  others. A driver's `resolve` and `progress` are still checked: a result of another operation
  is the error `Internal`, progress data of another operation is `rejected`.
- **The checks of a hook's case go.** A request, a subject, a view model or an item of another
  operation, view or list doesn't compile, so the runtime no longer turns the first into
  `Internal` or fails the machine for the others, and `slice` can't fail the machine.
  `Executor.of`, the executor on the unions, goes too: `Executor.typed` is the executor.
- **The machine names one subject type.** `Machine.subject` is the type, and an operation says
  with `subject = true` that its requests have one; `Request.subject` is `?M.Subject`. This
  replaces the subject type per operation that
  [ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md) kept. Progress data
  keeps a type per operation ([ADR 0027](0027-progress-data-has-a-type.md)). The effect callback
  of the C ABI gets the same pointer as before.
- **A call carries the form its action submitted:** the form of the view the action was sent
  in, for an action with `valid_form`. Only the first operation the action runs has it, like the
  action's `then`.
- **The runtime's requests in flight are the only table.** `state` and `viewModel` are handed
  `running`: each request with its id, operation, task, mode, subject and the data of its latest
  progress report, which the runtime now keeps. A call that made a request carries the subject
  too. This replaces "the app core keeps its record of a request in flight under the request's
  id" of [ADR 0015](0015-requests-name-their-subject-and-are-tracked-by-id.md).
- **The live state is built once per message,** and again after a hook that can change the
  model or when the requests in flight change. `state`, `viewModel` and `slice` must not change
  the model, and get a const app core
  ([ADR 0062](0062-a-hook-that-only-reads-gets-a-const-app-core.md)).
- **`typed.clone` aborts when memory runs out,** like the runtime and the host
  ([ADR 0037](0037-the-runtime-aborts-without-memory-refuses-one-way-and-builds-nothing-at-run-time.md)),
  and returns its value.

## Considered options

- **One hook per name** (`prepareOpFetch`, found with `@hasDecl`). ADR 0025 refused it: a
  declaration per view and operation, and a missing one falls back without a word. A `comptime`
  parameter gives each case its types with one hook, and a `switch` on it compiles only the
  branch of the case.
- **Keep the unions and the run-time checks.** GitDesk's request builders named each operation
  twice, its `subject` built 63 cases of one type, and reading `call.params.@"Op.X"` in the
  reducer of another operation compiled and panicked.
- **A table of hooks per operation, like the routes of the host.** An operation without an entry
  would have to fall back or be a compile error of the library's own making, and the app core
  would be split into 68 values.
- **Keep the subject type per operation.** GitDesk names one type on every operation that has a
  subject, and the hook had to wrap it in the case of each. An app whose operations act on
  different kinds of things gives its one subject type a field for each.
- **The call carries the form of the view for every action.** An action that is not a submit
  would then look like one, and the app core would compare action names again. Carrying it on
  every operation of a chain would check a form again after the first operation changed what it
  is checked against.
- **Hand `running` to every hook.** Only `state` and the view models read it in GitDesk. What a
  reducer needs of its own request, the request and its subject, is on the call
  ([ADR 0047](0047-a-reducer-gets-its-request-and-an-action-has-the-types-of-its-case.md)).
- **Build the live state once per message without telling when it is stale.** A route after an
  operation reads what `apply` just changed, so the runtime has to build it again there.

## Consequences

- GitDesk's app core has no table of the requests in flight, no `submittedForm`, no `onProgress`
  and no case of a union by name. Only the latest request of a concurrent operation is in
  flight: a page of the history is checked against the commits loaded when it arrives
  ([ADR 0083](0083-a-page-of-the-history-names-the-commit-it-continues.md)), and a comparison
  that is given up was replaced by the call that cleared it
  ([ADR 0084](0084-a-comparison-that-is-given-up-is-a-call-that-was-replaced.md)).
- The simulation's invariant that the app core and the runtime agree on what is in flight goes,
  as do the tests of a hook that returns another case.
- A hook is compiled once per case it is called for. A hook that only makes sense for some
  cases says so with a `switch` on its `comptime` parameter.
- `Failed.internal` is left for a view that may not be shown with no view below it and for a
  missing param.
- An app core written against the unions doesn't compile and is ported hook by hook.
