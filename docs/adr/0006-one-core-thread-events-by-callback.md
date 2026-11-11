# One core thread with a mailbox; events reach the shells through a callback

The runtime is synchronous and single-threaded. A request in flight is stored as data, not as a
suspended async function, so no async is needed; Zig has none at the language level anyway.

One core thread owns the runtime and the app core. It handles every message in arrival order:
messages from shells, executors, timers and the file watcher. Concurrency exists only in the
executors.

Background results and progress reports answer no call from a shell. So events reach the shells
through a callback instead of as return values.

## Consequences

- Query calls such as `gd_slice` wait for the core thread. They must therefore never be made from
  inside the event callback.
- A shell that falls behind may drop all but the newest `Shown` event. It must keep every
  shell-effect request.
