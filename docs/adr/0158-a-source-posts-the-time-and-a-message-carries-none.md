# A source posts the time, and a message carries none

An app core words things by the time, and neither it nor the runtime reads a clock
([ADR 0127](0127-the-layers-check-names-what-does-io-and-std-time-does-none.md)). The time is
a fact from outside, and a machine names what posts such facts: its sources
([ADR 0156](0156-the-machine-names-its-sources-and-the-host-runs-them.md)). A time on every
message is carried by every driver, hook, log and exploration, also of an app that words none.

- **A message carries no time.** The runtime has none, a hook is handed none, and a line of the
  log has none. What an app core knows of the time is in its model, as what it knows of
  anything outside.
- **An interval posts the time.** The one kind a source run by `uim.host.every` posts carries
  nothing or a time, `uim.Instant`, in milliseconds since the Unix epoch, UTC. For a kind that
  carries one, the run reads the clock of the host's `Io` as it posts. The host is where the
  IO is; it reads no clock but there.
- **An interval says whether it posts at once.** `uim.Every` has `at_once`: a run that is
  turned on posts then, and after each interval; without it, after each interval only. An app
  core that needs the time from its first view asks for it at once.
- **The time of one event is an effect's result.** An app core that needs to know when
  something happened, closer than its interval, asks an executor, as for anything else.
- **The log holds the time as what was posted**, the data of a notification, so a replay words
  what the session worded.
- **An exploration's world says the time.** It is asked what a run of an interval posts whose
  kind carries a time, as it is asked for any source, and so it knows the time its fakes stamp
  with. The simulator has no time of its own, and an invariant reads the world's or the model's.
- **The time posted is not monotonic.** A wall clock is set, and jumps: an app core that
  subtracts two times takes a negative difference as none.

## Considered options

- **A message carries the time it arrived**: a time of the runtime that a driver sets, `now` in
  a call and as a last parameter of the hooks without one, `"at"` in each line of the log, a
  clock among the host's options and of a project, and times an exploration draws with a
  generator of their own. Every part of the library carries it for an app that may word no
  time, and an exploration's world is not told the time it has to stamp with.
- **The shell posts the time**, through a source without a route. Every shell would build the
  clock, where the host has an `Io`.
- **An interval always posts at once.** A task an interval starts would run as its source is
  turned on, also where the app has just done that work.
- **An interval never posts at once**, and the app core has no time until the first interval
  has passed. Its first views would word no time.
- **The simulator draws the times** and hands them to the world. Two places would know the
  time, and the world's is the one its fakes need.
- **The host writes the time beside a line of the log**, for who reads it. A log is what the
  core was sent, and replays by that alone.

## Consequences

- `rt.setTime`, the runtime's time, `call.now`, the parameter `now` of a hook, `"at"` of the
  log, the host's option `clock`, `uim.host.wallClock`, a project's `clock`, the simulator's
  generator of times and `sim.now()` are gone, and with them
  [ADR 0151](0151-a-message-carries-the-time-it-arrived.md), whose file the change that builds
  this removes. A log with `"at"` is refused, as one with any member unknown.
- `uim/src/check.zig` refuses a source run by `uim.host.every` whose kind carries anything but
  a `uim.Instant`. A source that starts a task posts no time.
- `uim/docs/architecture.md` and `uim/docs/ui-machine-format.md` say where an app core gets the
  time, in the sections on sources, the host, the log and the simulator.
- A text worded by the time is as old as the last time posted, at most the interval. An app
  core words a time after the one it has as it words the present.
- A test sets the time by posting it for the run, and a test of the host that needs a time of
  its own routes the source to a runner of its own.
- In GitDesk the notification `minute` carries the time, `Clock.Minute` asks for it at once,
  and the model keeps it: the view models read it there
  ([ADR 0152](0152-a-time-is-worded-by-how-long-ago-it-was.md),
  [ADR 0157](0157-the-watcher-and-the-tick-are-sources.md)). The world of its simulation has
  the time, and its fake git stamps with it.
