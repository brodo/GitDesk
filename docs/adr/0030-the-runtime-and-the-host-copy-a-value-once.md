# The runtime and the host copy a value once

[ADR 0026](0026-the-core-works-on-zig-structs-and-the-abi-converts.md) copies a value once in
each direction at the C ABI. Inside the core it was copied more often: an action's payload up to
five times in one `send`, a request once more for its job, the items of a window twice, and a
view's params for every `Shown`. This decides who owns a value, so that each copy that is left
has a reason.

- **A request in flight owns one copy.** The runtime copies an action's context and payload once,
  into the memory of the request they lead to. The request's call, its `then` and its error
  routes read that copy. `Box` holds no second `action` and `payload` beside those of its call.
- **A closed view lives until the message ends.** A frame that is popped while a message is
  handled is freed when the next message begins. The context of an action can then point into
  the top view's params without a copy.
- **A request is counted, not copied.** The runtime and the host each hold a request while they
  need it, and it is freed when both let go. A job reads the payload and the subject of the
  runtime's request. The count changes on the core thread only; a worker only reads.
- **A window is built in the caller's memory.** `Runtime.slice` takes the arena the items go
  into, and the `slice` hook allocates there. The caller of `Host.slice` waits, so the core
  thread may use its arena.
- **`Rejected` doesn't carry the last `Shown`.** A `Shown` then lives until the next call that
  changes the runtime, like every other event, so its params point into the frame and the
  runtime keeps one arena for it instead of two.
- **An error's name and cause are copied once,** into the memory that holds the error that led
  to a view. An executor builds the data of `job.fail` in the job's arena itself.

The copy between a Zig struct and its C struct stays, as ADR 0026 decides it.

## Considered options

- **The `extern struct`s in the core,** so that nothing is converted at the ABI. ADR 0026 refused
  it, and the copies removed here cost more than that one.
- **Keep copying a request for its job.** Nothing to count, but every request is copied whether
  or not a newer one ever replaces it.
- **The host writes the C structs of a window on the core thread.** One copy less than building
  the window in the caller's arena, but the host would know the C ABI.

## Consequences

- An app core that keeps a value a hook was handed still copies it, as before.
- A `slice` hook takes the arena of the query, not one of the runtime.
- The simulator remembers the stack of the last `Shown` itself.
- [ADR 0028](0028-every-type-has-a-c-struct.md)'s "a window of a list is still copied twice" no
  longer holds: a window is built once and converted once.
