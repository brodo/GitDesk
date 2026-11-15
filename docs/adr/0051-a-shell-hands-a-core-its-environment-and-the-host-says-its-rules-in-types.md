# A shell hands a core its environment, and the host says its rules in types

A core reads nothing of the process it runs in: the shell hands it the environment, as it hands
it the settings. Five rules of the host and the C ABI that a comment, an assertion or the
number of a function's parameters told become something the compiler or the function says.

- **`<p>_create` takes the environment.** Its second argument is a null-terminated array of
  `NAME=value` strings, the shape of C's `environ`, which a shell passes as it has it or builds
  from what its platform gives. `NULL` is an empty environment. Each string is UTF-8; an entry
  that is not, that has no `=` or whose name is empty is left out, and of two entries of one
  name the later one counts. The core copies it during the call. This replaces "the ABI copies
  the environment when the core is created" of
  [ADR 0048](0048-a-core-gets-settings-and-the-environment-and-a-job-needs-no-host.md).
- **A core links no libc.** Nothing in the library or in GitDesk's core reads `environ` or any
  other global of the process, and GitDesk's build asks for no libc. On macOS Zig links
  libSystem into every program, so there the link stays; on Linux the core builds without libc.
  On Windows the shell passes the environment too, as UTF-8 it converts from the process's
  UTF-16 block.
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
  `std.process.spawn` replaces the environment of a child. The map with the variables GitDesk
  sets on purpose, `GIT_CEILING_DIRECTORIES` among them, is kept beside the lock of its
  repository ([ADR 0042](0042-executors-run-the-git-command-line.md)), not copied for each piece
  of work: the queue builds it when it first meets the repository, before any piece of work can
  see the entry, and never changes it after, so concurrent pieces of work read it without a
  lock. It lives as long as the queues.

## Considered options

- **The core reads libc's `environ`.** It is the one place a library can read the
  environment on a POSIX system, and it costs a link that macOS makes anyway. The core then
  depends on the process it is loaded into, and a test sets variables for the whole process
  to reach it.
- **The environment as a field of the settings.** The settings are the project's type; every
  core that starts a child needs the environment, so it is the library's argument.
- **Only the variables git needs.** The list is git's and its helpers', not GitDesk's to know.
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

- The macOS shell passes `environ`; the tests through the C functions pass an array with
  `GIT_CONFIG_GLOBAL` and the others, and call no `setenv`.
- On Windows the `Io` of Zig's standard library holds either the process's environment or none,
  so the core's holds none: a child gets the shell's environment only through `environ_map`,
  which GitDesk passes to every command, and the standard library looks a program up on the
  process's `PATH`.
- GitDesk's `CoreSettings` reaches a shell as `gd_settings`.
- The tests of a message before `start` check that nothing arrives.
- `test/sandbox.zig` and the library's host tests name an operation once per job.
