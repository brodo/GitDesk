# A core gets settings and the environment, and a job needs no host

A shell creates a core with settings of a type the machine names, and the core's `Io` has the
environment of the process. One implementation serves many operations as typed executors, and
a job reaches the outside through a small interface, so an executor runs in a test without a
host.

- **The machine names the type of its settings.** `Machine.settings` is a struct, which crosses
  the C ABI like the machine's other types and is a struct of the header. `<p>_create` takes a
  pointer to it and nothing else; a machine that names no settings takes `NULL`, and one that
  names them refuses `NULL` and settings it can't read: `create` returns `NULL`.
  `Project.create(gpa, io, env, settings)` gets them as their Zig type, valid during the call.
- **The callbacks come with `start`.** `<p>_start(core, on_event, on_effect, ctx)` passes the
  callbacks and their context and begins the session, so the context can be the object that
  owns the core. No function but `destroy` may be called before `start` has returned. A shell
  effect while the shell gave no `on_effect` fails as `Internal`.
- **The environment of a core is a copy of the process's.** The C ABI copies the environment
  when it creates a core: libc's `environ` on a POSIX system, which needs libc linked, or the
  process's block on Windows. The `Io.Threaded` it makes for the core has the copy, so a child
  process started through it inherits it and its program is looked up on its `PATH`.
  `Project.create` gets the copy as an `Environ.Map`, as `main` does in `std.process.Init`.
- **GitDesk's settings are `CoreSettings.stateDir`**, the folder of the app's state, or null for
  GitDesk's folder where the platform keeps the data of an app; a relative folder fails
  `gd_create`. The type is not called `Settings` because the app's settings are. The macOS
  shell passes the
  folder `GITDESK_STATE_DIR` names, if it is set: that is how `smoke.sh`, the UI script and a
  development run keep away from the user's state. The core reads no variable of its own. A
  Zig test passes the folder to the executors, or in `gd_CoreSettings`, instead of setting a
  variable of the process.
- **git is started by its name.** GitDesk's executors start `git` through the `Io` of the job,
  which finds it on the `PATH`. They pass an environment only to add what they set on purpose:
  `GIT_TERMINAL_PROMPT=0`, `LC_ALL=C`, no pager and no editor, and `GIT_CEILING_DIRECTORIES` in a
  repository.
- **One implementation serves many operations.** An implementation declares
  `run(impl, comptime op, job, request: M.RequestOf(op)) !M.ResultOf(op)`, and
  `Host.routesOf(ops, impl)` makes a route for each operation of the list `ops`, as `App.of`
  calls a hook with the case it is called for (ADR 0039). An operation not in the list is a
  shell effect; one the machine doesn't have, a `run` that takes or returns the wrong types,
  and an operation listed twice don't compile. `Executor.typed(op, impl)` takes either that
  `run` or one without `op` for a single operation.
- **A job holds no host.** A `Job` is the request (id, operation, payload, subject), its arena
  and `Io`, the flag that says it is cancelled, and a `Reporter`, the interface that takes its
  progress. The host implements it, and keeps what only it needs beside the job. `Executor.run`
  runs an executor on a job. `Host(M).TestJob` is a job for a test: it records the progress it
  is told, can be cancelled, and returns the result of the operation or `error.OpFailed`.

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
- **The shell passes the environment to `create`.** Every shell would hand over what the
  process already has; a child inherits the process's environment anyway.
- **The `Io` without an environment, and executors that pass it to each command and look the
  program up.** That is what every project that starts a process would repeat.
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

- A test can call any executor with a `TestJob`, also one that reports progress, and read the
  progress it reported.
- The core reads the environment once. A variable set after `<p>_create` is not seen by it or
  by its children; a test sets what git should read before it creates the core.
- A core on a POSIX system other than macOS, where libc is always linked, has no environment
  unless it links libc. GitDesk's core links it for that.
- A shell that calls a message function before `start` has returned breaks the contract; the
  core doesn't check it.
