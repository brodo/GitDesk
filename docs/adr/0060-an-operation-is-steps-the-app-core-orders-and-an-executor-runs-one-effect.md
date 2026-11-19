# An operation is steps the app core orders, and an executor runs one effect

Work of several steps, such as a commit that sets the index back, adds the files, commits and
reads the status, is logic: which step follows which, what a failed step leaves to do, and
what the model takes from each. It belongs to the pure core, where a journey states it and the
simulation runs it. An executor does one piece of IO and decides nothing.

- **The machine declares effects.** An effect is one piece of IO, with a name and the types of
  its `request`, its `result` and its `progress`: `Git.Add`, `Git.Commit`, `Git.Status`. An
  operation lists the effects it may ask for, in `effects`.
- **An operation keeps its `request`**: what the call is to do, with every value it needs,
  which `prepare` takes from the model once. No executor gets it. It stays on the call, and
  every step reads it, so a step never reads a model that changed while the call ran. An
  operation has no `result` and no `progress` of its own.
- **The app core orders the steps** in the hook `step(op, call, last)`. `last` is null for the
  first step; after that it is the effect that ended, with its result or its error. The hook
  folds that into the model and answers with the request of the next effect, with `done`, or
  with an error that fails the operation. `last` is a union of the effects the operation
  lists, each with its types, and the app core switches over it without a default.
- **A failed step is handed to `step`** like a result. The app core may go on, to read the
  status a conflict left behind, and fail the operation after.
- **One effect of a call is in flight at a time.** The runtime keeps the call with its request
  and the effect it waits for: waiting is data, as it is for one request.
- **An operation has one outcome**, that of its last step. Its mode, `then`, its error routes,
  the slot of its window and latest-wins are the operation's and read no step
  ([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)). A call that a newer one
  replaced, and a task that may not go on, takes no further step.
- **The calls of one subject run one at a time.** A call whose subject equals that of a call
  that has begun waits for it to end before its first step is handed out, so no fetch comes
  between the add and the commit of another call. The order is the runtime's, and data: the
  simulation sees it. A call without a subject waits for none, and a call of an operation that
  only reads its subject waits for none and holds no turn
  ([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). The turn of a subject
  is taken across every window, and an effect that names a turn of the machine's waits at its
  step for that turn, held while it runs, beside the call's subject (ADR 0216).
- **Cancelling** tells the executor of the effect in flight. The step ends with `Cancelled`,
  which `step` is handed, so the app core says what is left to do before the operation ends.
- **An executor is written on the types of one effect**, and the host routes by effect:
  `Executor.typed(effect, &impl)`, `Host.routesOf(effects, &impl)`. An effect without a route
  is the shell's, and `app_effect` and `app_resolve_<Effect>` name the effect.
- **`running`** lists the calls, each with the effect it waits for and that effect's latest
  progress; `doing(op, call)` words the step.
- **The checks** refuse an effect no operation lists, an operation that lists one the machine
  doesn't have, and an app core without `step` for a machine with effects.

In GitDesk an effect is about one git command, or one read of several such as the status. The
order of a commit, the status after every operation and what follows a conflict are in
`src/app/`, and the per-repository queue of `src/exec/queue.zig` is the runtime's order of
calls. A journey reads: "committing asks for `Git.ResetIndex`, then `Git.Add {paths}`, then
`Git.Commit {message}`, then `Git.Status`".

## Considered options

- **One request per operation, and the steps in the executor.** The machine is simpler and a
  test step resolves one thing. The steps run in no journey and no seed: the fake git of the
  simulation's `World` does them a second time, and nothing holds the two together.
- **That, with a test that runs the fake and the executors side by side** and compares their
  outcomes. It finds a difference after it was written, and the order of the steps is still
  code that needs git to test.
- **Commands the app core composes**, as Crux's `Command` does: chained, joined and streamed,
  written as async code. Zig has no async in the language, and the runtime is synchronous on
  purpose ([ADR 0006](0006-one-core-thread-events-by-callback.md)). A hook that is asked for
  the next step says the same sequence as data.
- **Several effects of a call in flight at once.** `step` would be handed outcomes in any
  order and the app core would join them. No machine needs it; two things at once are two
  concurrent operations.
- **The steps as operations of the machine, chained by `then`.** Each step would have a mode,
  an error route and a state between it and the next that the user can see and act in.
- **The turn of a subject held by the executors or the host.** The steps of a call would hold
  a lock across messages, outside the core, where no seed can order it.
- **Every step declared in the machine**, as a list per operation. What follows a failed step
  depends on the error and the model, which would make the list a language.

## Consequences

- An operation takes as many messages as it has steps, each a hop to a worker thread and back.
  Beside a child process that is nothing.
- The fake git answers effects, each about one command, and `test/exec_test.zig` tests the
  executor of each against real git. What can still differ is one command, not an order.
- The simulation fails any step, holds any in flight and changes the repository between two:
  a call that stops half way is a case it finds.
- The runtime compares subjects, so a subject is a value that can be compared, and what is
  serialized apart from a repository, such as git's global config, says so in its subject.
- A call waits for the call before it on its repository, unless its operation says that it only
  reads it (ADR 0081): a diff loads beside a fetch.
- An error needs no status as its data where `step` reads the status before it fails the
  operation.
- The request a shell sees of an effect is the effect's, not the operation's.
- This replaces "one request per operation" of
  [ADR 0003](0003-pure-core-with-injected-io.md), the queue per repository of
  [ADR 0042](0042-executors-run-the-git-command-line.md), and `apply` with its result of an
  operation in [ADR 0039](0039-a-hook-is-called-with-the-types-of-its-case.md) and
  [ADR 0047](0047-a-reducer-gets-its-request-and-an-action-has-the-types-of-its-case.md).
