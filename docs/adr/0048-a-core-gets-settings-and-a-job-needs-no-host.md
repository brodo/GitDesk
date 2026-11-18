# A core gets settings, and a job needs no host

An executor, a route and a job are of an effect, not of an operation
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)):
`Host.routesOf(effects, &impl)` and `TestJob(effect)`. The rest stands.

A shell creates a core with settings of a type the machine names. One implementation serves many operations as typed executors,
and a job reaches the outside through a small interface, so an executor runs in a test without
a host.

- **The machine names the type of its settings.** `Machine.settings` is a struct, which crosses
  the C ABI like the machine's other types and is a struct of the header. `<p>_create` takes a
  pointer to it and nothing else; a machine that names no settings takes `NULL`, and one that
  names them refuses `NULL` and settings it can't read: `create` returns `NULL`.
  `Project.create(gpa, io, settings)` gets them as their Zig type, valid during the call.
- **The callbacks come with `start`.** `<p>_start(core, on_event, on_effect, ctx)` passes the
  callbacks and their context and begins the session, so the context can be the object that
  owns the core. A message before `start` is dropped where it is sent
  ([ADR 0051](0051-a-core-reads-nothing-of-its-process-and-the-host-says-its-rules-in-types.md)).
  A shell effect while the shell gave no `on_effect` fails as `Internal`.
- **A core gets no environment.** What it uses of the shell's is a field of the settings, and
  the `Io.Threaded` the C ABI makes for the core holds none
  ([ADR 0056](0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)).
- **GitDesk's settings are `CoreSettings`**: `stateDir`, the folder of the app's state, `git`,
  the git program, and `gitEnvironment`, what git runs with (ADR 0056); a relative folder or
  program fails `gd_create`. The type is not called `Settings` because the app's settings are.
  The macOS shell passes the folder `GITDESK_STATE_DIR` names, if it is set: that is how
  `smoke.sh`, the UI script and a development run keep away from the user's state. The core
  reads no variable of its own. A Zig test passes the folder to the executors, or in
  `gd_settings`, instead of setting a variable of the process.
- **git is started by the path the settings name.** GitDesk's executors start that file through
  the `Io` of the job, with the variables of the settings and what they set on purpose:
  `GIT_TERMINAL_PROMPT=0`, `LC_ALL=C`, no pager and no editor, and `GIT_CEILING_DIRECTORIES` in a
  repository.
- **One implementation serves many operations.** An implementation declares
  `run(impl, comptime op, job, request: M.RequestOf(op)) !M.ResultOf(op)`, and
  `Host.routesOf(ops, impl)` makes a route for each operation of the list `ops`, as `App.of`
  calls a hook with the case it is called for (ADR 0039). An operation not in the list is a
  shell effect; one the machine doesn't have, a `run` that takes or returns the wrong types,
  and an operation listed twice don't compile. `Executor.typed(op, impl)` takes a `run`
  without `op`, for a single operation
  ([ADR 0051](0051-a-core-reads-nothing-of-its-process-and-the-host-says-its-rules-in-types.md)).
- **A job holds no host.** A `Job` is the request (id, step
  ([ADR 0161](0161-an-effect-asked-for-has-its-number-in-its-call.md)), operation, payload,
  subject), its arena
  and `Io`, the flag that says it is cancelled, and a `Reporter`, the interface that takes its
  progress. The host implements it, and keeps what only it needs beside the job. `Executor.run`
  runs an executor on a job. `Host(M).TestJob(op)` is a job of `op` for a test: it records the
  progress it is told, can be cancelled, and returns the result of the operation or
  `error.OpFailed`.

This replaces "the app's state is `state.json` in the folder `GITDESK_STATE_DIR` names", the
consequence "a test sets `GITDESK_STATE_DIR` before `gd_create`" and the option "pass the
folder of the state to `gd_create`" of [ADR 0042](0042-executors-run-the-git-command-line.md);
its "an executor starts `git` through the `Io` of its job" stays.

## Considered options

- **Settings declared by the project type outside the machine.** The ABI would read
  `Project.Settings` and the header generator, which sees only the machine, would need a second
  declaration of the same type.
- **Settings as an environment variable or as strings by name.** The core would read the
  process for something only the shell knows, and a test would set it for every thread at
  once.
- **The callbacks with `create`, and a box for the context filled afterwards.** Swift can't
  hand `self` to a function before every property of `self` is set, and the core is one of
  them.
- **A method per operation found by name**, like `@"Op.Fetch"`. ADR 0039 refused that for hooks:
  a name that is misspelt or missing is silently a shell effect.
- **`Executor.of(op, impl, function)`.** A function per route, still listed one by one, and
  GitDesk's 22 would each be a declaration.
- **A test host for a test of one executor.** A host needs a runtime, an app core and a thread,
  and shows a result only as a view model.

## Consequences

- A test can call any executor with a `TestJob(op)`, also one that reports progress, and read
  the progress it reported.
- A variable the shell sets after `<p>_create` is not seen by the core or by its children; a
  test passes what git should read in the settings when it creates the core.
