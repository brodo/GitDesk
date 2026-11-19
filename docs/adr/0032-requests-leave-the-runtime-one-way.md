# Requests leave the runtime one way

The runtime handed a blocking request to its driver as the event `requested`, and a detached or
concurrent one through `takeStarted`. The host ran the first, then asked the runtime to `refresh`
for the event it could show, then ran the others. `snapshot` and the C ABI's event buffer each
had a case for an event that never reaches a shell.

Every request a message starts is returned by `takeStarted`, in any mode: the first effect of a
call, and the next one after a `resolve`
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
A message returns the
event the shell sees: `shown`, with the blocking request in `running` while the machine waits for one,
`rejected`, `finished` or `failed`. While the machine waits and no window is open, as it can at
`start`, the event is a `shown` with no window and the call in `running`
([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)).

## Considered options

- **Return the requests with the event,** as a list beside it. One call instead of two, but every
  caller of every message would take the list apart, also those that start no request.
- **Keep `requested`.** A driver without a host, such as a test, gets a blocking request without
  a second call, but two ways out stay, and the host's `refresh` with them.

## Consequences

- `Event.requested` goes, and with it the second `refresh` per blocking request in the host.
- A driver calls `takeStarted` after every message and runs what it returns.
- The tests of the runtime and the simulator take a blocking request from `takeStarted`.
