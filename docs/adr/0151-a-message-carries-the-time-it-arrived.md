# A message carries the time it arrived

An app core words things by the time: how long ago something happened, when something was last
done. A runtime and an app core are pure
([ADR 0127](0127-the-layers-check-names-what-does-io-and-std-time-does-none.md) lets them
compute with times, not read one), so neither asks the system what time it is. The time comes in with the messages.

- **A runtime has a time, which a driver sets.** `rt.setTime(at)` sets it, in milliseconds since
  the Unix epoch, UTC; it starts at 0. Every message the runtime receives after it, an action or
  the result or progress of an effect, arrives at that time, until the driver sets another.
- **A step and a reading hook read it as `now`.** A hook handed a call reads `call.now`, and so
  does what reads a call in flight (`Running.call(op).now`). A hook without a call, such as
  `state` and `viewModel`, may take `now: i64` as its last parameter, and one that words no time
  leaves it out. It is the time of the message being handled: within one message it does not
  change.
- **The host sets it from a clock the project passes.** `uim.Host` takes a clock among its
  options, a function that returns the time, and sets the runtime's time from it for each
  message it hands over; `uim.host.wallClock` is the system's. A host without a clock leaves
  the runtime's time as it is. The host is where the threads and the IO are; the runtime reads
  no clock.
- **The log records the time of each message**, as `"at"` in its line, left out at 0, and a
  replay sets it before handing the message over, so a replay words what the session worded.
- **An exploration draws the times from its seed**, with a generator of their own, so the other
  choices of a seed are what they are without the times. Between two messages the simulator
  moves the time forward by a drawn amount, and now and then back: a wall clock is set, and
  jumps. An invariant may read the time, and a message that is refused is held against the view
  at its own time.
- **The C ABI has no time.** A shell sends its actions as before; the project whose functions
  are exported may declare a `clock`, which the host is given.
- **The time is not monotonic.** An app core that subtracts two times takes a negative
  difference as none.

## Considered options

- **An effect that asks for the time**, answered by an executor. Every text worded by the time
  would wait for a result, and a view model has no effect to ask with.
- **The time as a param of the actions that need it.** The time between two of them is the time
  of the last, however old, and every shell has to send it.
- **A time parameter on every function that sends**, in Zig and in C. It says the same, and
  breaks every caller: journeys, the simulator, each shell.
- **The runtime reads a clock it is given**, a function in its options. A runtime that calls out
  is not a function of its messages: a replay would need the clock replayed too, and the layers
  check would have a call to excuse.
- **A monotonic time.** It says how long ago within a run, and nothing about a date read from
  outside, which is what an app core compares with.

## Consequences

- A driver that sets no time has a runtime whose time stays at 0: tests that word nothing by
  the time stay as they are, and one that does sets the time it needs.
- A log written before a time was recorded replays with the time at 0.
- A text worded by the time is as old as the last message. An app core that wants it fresh
  needs a message now and then, which is its to arrange.
