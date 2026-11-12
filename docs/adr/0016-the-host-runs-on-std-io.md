# The host runs on `std.Io`; its mailbox never blocks a sender

The host takes an `Io`. The core thread and the timers are concurrent tasks of it, and each
request runs its executor as a task in one `Io.Group`. The mailbox is the host's own unbounded
queue, guarded by an `Io.Mutex`: a sender allocates its message, links it in and returns.

A caller that breaks the runtime's contract gets a `rejected` event, because a queued message has
no return value to carry an error. If memory runs out, the host reports `failed` once and stops.

## Considered options

- **A thread pool of the host's own.** `Io` already has one, and executors need an `Io` for files,
  processes and the network anyway. Tests pass a different `Io` in the same place.
- **`Io.Queue` as the mailbox.** It has a fixed size, so a full queue would block the sender. A
  shell calls from its UI thread and from inside the event callback, where blocking on the core
  thread is a deadlock.
- **Cancelling an executor through `Io`.** Cancelling a future waits for the task, which would
  block the core thread. A job carries a flag instead, and the executor may declare `cancel`.

## Consequences

- The allocator must be thread-safe.
- The number of worker threads is the `Io`'s setting, not the host's.
- An executor works on a copy of its request, because the runtime frees a request that a newer one
  replaced.
- A message the host can't allocate is lost, and with it the session: the host fails instead of
  running on without it.
