# An exploration records every change from outside, and asks a world only for what it uses

The simulator asks an exploration's world to change something outside the app, `disturb`, and
records the step when the world hands back a notification. A world that changed something and
has nothing to notify hands back none: the step is not recorded, a replay does not make the
change again, and the replayed session parts from the one that ran. A world works around it by
notifying something the core ignores.

The simulator also asks every world of a machine with `error_data` for the hook `fail`, which
makes the data of an error it fails an effect with. A machine whose errors with data are all
raised by its app core never has an effect failed with one, and its worlds write a hook that
answers nothing.

- **`disturb` says whether it changed the world,** and what the core is told of it, if
  anything: nothing happened; something changed; something changed and this is the
  notification. A change is a step of the session with its seed, with or without a
  notification, and a replay makes it again.
- **A change without a notification sends the core nothing.** The step is in the session's
  log as what it is, and the invariants are checked after it as after any step: what the app
  shows must still hold against a world that changed behind it, where an invariant says so.
- **A point of the coverage is a change that notified nothing,** one for the machine, beside
  the points of its notifications.
- **A world has `fail` where an effect can end with an error that carries data:** an error of
  `error_data` that is among those an executor fails with. The check that refuses a world
  without the hook names such an error. For a machine that has none, no world needs the hook.

## Considered options

- **Record `disturb` whatever it hands back.** A step that changed nothing would fill the
  sessions, and the shortest session that still violates would keep them.
- **A notification of the machine for "something changed",** which every app core takes and
  ignores. A machine would declare a kind for its tests.
- **The world keeps its changes from outside to itself,** in a list a replay is handed. Two
  places would say what a session did.
- **A default `fail` that answers nothing,** for every world. An effect failed with an error
  whose data the core reads would fail without them, and nothing would say that the hook is
  missing.

## Consequences

- To undo: every world that has `disturb` changes again, and a session recorded with a change
  that notified nothing replays to another one. The worlds are tests, so no shell and no log of
  a shell is touched.
- `disturb` of a world returns a value of three cases in place of an optional notification,
  and every world that has the hook changes. `uim/src/sim.zig` records a step for the two
  cases that changed something.
- The points of an exploration gain one, and a simulation test that lists the points it
  accepts sees it reached or not.
- The check of a world's hooks reads which errors an executor fails with.
- `uim/docs/architecture.md`, section 5.1, says what the hooks hand back and when each is
  needed.
- In GitDesk the fake git's update of git hands back a change without a notification, the
  worlds lose their empty `fail`, and the two entries under "Library friction" in TODO.md go.
