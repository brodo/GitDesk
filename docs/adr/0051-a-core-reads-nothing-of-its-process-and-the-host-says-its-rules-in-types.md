# A core reads nothing of its process, and the host says its rules in types

An executor's `run` takes an effect where this says an operation, and the environment of git is
built once per repository without a queue
([ADR 0059](0059-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
The rest stands.

A core reads nothing of the process it runs in: what it uses of the shell's environment, the
shell hands it in the settings
([ADR 0056](0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)). Five rules
of the host and the C ABI that a comment, an assertion or the number of a function's
parameters told become something the compiler or the function says.

- **A core links no libc.** Nothing in the library or in GitDesk's core reads `environ` or any
  other global of the process, and GitDesk's build asks for no libc. On macOS Zig links
  libSystem into every program, so there the link stays; on Linux the core builds without libc.
- **A message before `start` is dropped where it is sent.** `<p>_start` sets a flag before it
  queues anything. Every other message function but `<p>_destroy` returns at once while the flag
  is not set, so such a message is never queued and never delivered late; `<p>_slice` returns
  `NULL`.
- **`Executor.typed` serves one operation, `Host.routesOf` many.** `typed` takes an
  implementation with `run(job, request)`; `routesOf` takes one with
  `run(comptime op, job, request)`. Neither looks at how many parameters `run` has: the type
  of its first parameter after the implementation, the job or the operation, tells the form,
  and the wrong form is a compile error that names the form it wants.
- **A test job is typed by its operation.** `Host(M).TestJob(op)` is created for an operation
  and runs an executor of it; `run` takes no operation, and the assertion that the two agree
  goes.
- **The settings are `<p>_settings` in the header,** whatever the Zig type is called. A
  machine's other types keep the name of their Zig type.
- **GitDesk builds the environment of git once per repository.** `environ_map` of
  `std.process.spawn` replaces the environment of a child. The map with the variables of the
  settings and those GitDesk sets on purpose, `GIT_CEILING_DIRECTORIES` among them, is kept beside the lock of its
  repository ([ADR 0042](0042-executors-run-the-git-command-line.md)), not copied for each piece
  of work: the queue builds it when it first meets the repository, before any piece of work can
  see the entry, and never changes it after, so concurrent pieces of work read it without a
  lock. It lives as long as the queues.

## Considered options

- **The core reads libc's `environ`.** It is the one place a library can read the
  environment on a POSIX system, and it costs a link that macOS makes anyway. The core then
  depends on the process it is loaded into, and a test sets variables for the whole process
  to reach it.
- **Refuse a message before `start` with an event.** There is no callback to give it to.
- **Queue a message before `start` and deliver its event after.** That is what happens by
  accident when `start` comes in between; a shell can't rely on it and doesn't need it.
- **A return value on every message function.** A queued message has none
  ([ADR 0016](0016-the-host-runs-on-std-io.md)).
- **Only the form of `run` that takes the operation.** An executor for one operation then
  takes a parameter it never reads.
- **The header names a struct with its namespace.** Every name of every machine gets longer
  for one clash.

## Consequences

- The tests through the C functions call no `setenv`.
- GitDesk's `CoreSettings` reaches a shell as `gd_settings`.
- The tests of a message before `start` check that nothing arrives.
- `test/sandbox.zig` and the library's host tests name an operation once per job.
