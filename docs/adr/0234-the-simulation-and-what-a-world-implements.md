# The simulation and what a world implements

A machine is tested by a simulator in `uim`, which sends random messages to a core and checks
invariants after each one. This ADR says where the invariants are stated, and what a project's
`World`, the stand-in for its executors and for everything outside the app, implements and may
not do. How an exploration chooses where to go on and how it runs its seeds is the simulator's
inside, and is not decided here.

## Decision

### Invariants

- **Invariants are checked by simulation, not enforced by the runtime.** The core is
  deterministic and its IO is injected
  ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)), so a random session is cheap
  and a failing one is reproduced. Journeys cover only the paths someone thought of. A runtime
  that fails a user's session over a violated invariant makes the bug worse.
- **Invariants are stated in three places.** Generic ones are built into the simulator (an
  available action is never rejected, what a correct shell wouldn't send changes nothing).
  Those about the live state are conditions in the machine file
  ([ADR 0230](0230-the-ui-machine-and-its-format.md)), where whoever edits the machine sees them
  and the checker verifies the variables they read. Those that need the world are code, the
  world's `check`. Generic ones alone say nothing of the project; all in the machine file turns
  its condition language into an expression language; all in code hides them from the machine.
- **Every message of a session, and every hook of the world, is an entry of its history, which
  replays without the seed** to the same violation; a violation is not made shorter
  ([ADR 0243](0243-the-simulation-runs-through-the-host-alone.md)).

### What a world implements

- **A world is told where a value goes.** `candidates` gets, beside the field's name, a
  `Simulation(M).Place`: the payload of an action, a field of a form, or the progress data of an
  effect, each named with the machine's enums. The world tells a `path` that is a file from one
  that is a folder by the place. Naming the place by the view makes the world repeat the
  machine; a type per meaning reaches every struct, the header and the shells for the
  simulator's sake.
- **The simulator invents no result.** A world's `execute` is typed per effect, hands back the
  result of the effect's type or fails the job, as an executor of a host does, and a world
  without it does not compile for a machine with a result type. An app core that checks its
  results refuses a blank one, so a default only turns a forgotten effect into a failed seed.
- **A world builds the data of an error that carries data.** `fail` hands it back, or null where
  an executor could not fail with that error now, and the effect is then not failed. The hook is
  required exactly where an effect can end with such an error, and the compile error names one;
  a default that answers nothing hides that the hook is missing. An error without data needs
  nothing from the world.
- **The simulator fails an effect only with an error an executor can raise.** A machine lists
  the errors only its app core raises (`core_errors`); the simulator never fails with one of
  them, nor with the runtime's `Busy` and `Superseded`, and the runtime turns such a failure
  from any driver into `Internal`. The rule has one place, for a host's executors, a shell over
  the C ABI and the simulator.
- **`disturb` says whether it changed the world.** It hands back `.unchanged`, `.changed`, or
  `.notified` with a notification. A change is a step of the session with its seed, with a
  notification or none, and a replay makes it again; `.unchanged` is no step. A change without
  a notification sends the core nothing, and the invariants are checked after it. An optional
  notification loses the silent change on replay; a notification kind for "something changed"
  makes a machine declare a kind for its tests.
- **A world is asked only for what it uses.** `World.of` takes the hooks the implementation
  declares; `execute` and `fail` are required where the machine needs them, and `disturb`,
  `post`, `left`, `begin`, `candidates`, `calls` and `check` have defaults.
- **What a world does at random comes from seeds it is handed.** `begin` gets the seed of the
  session's start, `disturb`, `post` and `left` a generator of their own step, and the world
  draws from nothing else. Otherwise a replay of the steps takes another course.
- **A world sees the windows the last event shows.** `candidates` is told the window of its
  place and `check` gets the event with every window
  ([ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)).

### A session through the host

- **The simulator runs sessions through a host, with the world's `execute` as the executor of
  an effect, or as what the shell runs for it, on the host's threads or on a scheduler of the
  simulator's.** It chooses its messages on the core thread, in the host's event callback, and
  keeps its generic invariants. A driver of a project's own writes the simulator again and
  checks less; an `Io` of one thread tests nothing of the threads.
- **A world's `execute` reads the effect's request, the call's subject and the world, and
  nothing else:** not the runtime, not the app core, as a host's executor does. What it needs to
  know of the calls in flight the world copies from `calls(held)`, which the simulator hands it.
  While a host runs, only its core thread may touch the runtime or the app core.
- **One lock of the session holds the world,** around every hook. A world needs no lock of its
  own, and one `execute` runs in it at a time: a session tests the order in which the host's
  threads start executors and hand in outcomes, not two executors that work at once. A lock of
  the world's own leaves the session without the order the world changed in.
- **A session through the host ends with a quit and needs no clock.** The quit waits for the
  calls that run, so a call that never ends hangs the test; a limit of time fails on a machine
  under load.
- **Its failure is reproduced by its history, not by its seed.** The session records each
  message the core handled and each hook that took the lock, in one sequence, and
  `replayHosted` runs it from one thread to the same violation. Whether a seed fails again goes
  by the scheduler, and the log of a session
  ([ADR 0233](0233-the-log-of-a-session-and-its-replay.md)) replays the app core without the
  world, where a project's invariants look.
- **A session through the host promises** the invariants that hold in any order, the world's
  `check` (told whether the runtime is settled), no `failed` event, a quit that finishes, no
  leak and no data race under the thread sanitizer, and reaches the points of the machine as an
  exploration counts them; it is the exploration's round
  ([ADR 0243](0243-the-simulation-runs-through-the-host-alone.md)). On real threads it promises
  no same course twice, and it shrinks nothing.

## Consequences

- To undo: every world of every project changes, the library's test worlds and GitDesk's fake
  git among them: the signatures of `candidates`, `execute`, `fail` and `disturb`, and what
  `execute` may read. Recorded sessions with a change that notified nothing replay to another
  course. `core_errors` is part of the machine format, and the runtime's turning of such a
  failure into `Internal` reaches a shell over the C ABI. No header and no log of a shell
  changes otherwise.
- A project keeps its world up with its executors: it says which values a user could pick and
  how the world changes from outside, and that code is part of its test suite.
- The simulator finds only what an invariant states. A new kind of bug needs a new invariant.
- A new effect with a result type, or a new error with data an executor raises, does not compile
  until every world answers it.
