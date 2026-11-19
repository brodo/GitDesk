# The simulator holds an `Internal` error by the call that ended with it

`Internal` is the error of a bug: a crash in an executor, a result of the wrong effect, a step
asked for after an effect that ends its call
([ADR 0204](../0204-a-source-says-how-many-runs-it-has-and-an-effect-whether-it-ends-its-call.md)).
The simulator holds, for every machine, that no operation ends in it. It reads that from the
event: `Simulator.generic` (`uim/src/sim.zig`) reports where the `shown` event's error is named
`Internal`.

An error route can be quiet: the event it leads to carries no error
([ADR 0208](../0208-an-error-route-says-that-its-error-is-not-shown-and-a-cancel-shows-none.md)).
A machine whose route for `Internal`, or whose `.any` route, is quiet hides every such failure
from the check, and an exploration of it passes over a bug it reached. The event is also where
an error stays until the next accepted action, so the check reads the same failure in each
event until then, and an `Internal` a later error replaced before any event carried it is not
read at all.

What the runtime tells a probe of a failed call is the route it followed, by its place
(`Way.op_error`, `Way.machine_error` in `uim/src/runtime.zig`), not the error.

## Decision

- **The runtime tells a probe the error a call ended with:** the ways `op_error` and
  `machine_error` carry it, its name and its cause, beside the operation and the place of the
  route. The cause is the runtime's, valid while the probe is told.
- **The simulator holds that no call ends in `Internal` by that,** as it hears of each way a
  message took, and reports it once, for the message in which the call ended, with the cause
  the runtime routed. What the event carries is not read for it.
- **A quiet route stays any route's to be.** A machine may show nothing of an `Internal` to its
  user; the simulator reports it all the same. A session through the host holds it the same way.

## Considered options

- **Refuse `quiet` on a route for `Internal` and on `.any`,** when the machine is compiled. The
  check stays on the event; but a machine that sends every failure it has no route for to a
  view of its own, quietly, is refused for what its tests need, and the check still reads an
  error each event repeats and misses one that was replaced.
- **As it is.** A quiet `.any` route makes an exploration blind to bugs.
- **The simulator reads the cause from the failure it sends.** It sends the failures of effects;
  an `Internal` the runtime makes itself, as of a step after an effect that ends its call, is
  none it sent.

## Consequences

- To undo: the two ways lose the name, and the check reads the event again. Not hard: the C
  header, the format of a log, the settings a shell passes and what a world implements don't
  change; a probe is a hook of the library's own tests and simulator.
- `uim/src/runtime.zig`: `Way.op_error` and `Way.machine_error` have the error, an `OpError`.
  `uim/src/sim.zig`: the probe keeps an `Internal` it hears of with its cause, `generic` reports
  it and no longer reads the event's error. `uim/test/`: an exploration of a machine whose
  `.any` route is quiet, and whose world ends an operation in `Internal`, reports it; the same
  through a host.
- `uim/docs/architecture.md`, section 5.1, says what the invariant reads.
- GitDesk: nothing; its one quiet route is of `Cancelled`.
