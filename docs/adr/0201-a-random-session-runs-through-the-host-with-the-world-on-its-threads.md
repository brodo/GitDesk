# A random session runs through the host, with the world on its threads

The simulator drives a runtime from one thread: it chooses each message, runs the world's
`execute` when it resolves an effect, and checks the invariants after every message, so a seed
replays to the same course and a violation is shrunk
([ADR 0069](0069-the-simulator-explores-from-the-prefixes-that-reached-something-new.md),
[ADR 0180](0180-an-exploration-runs-several-seeds-at-once-and-a-point-any-of-them-reaches-is-reached.md)).
`uim.Host` runs GitDesk's app core with the real executors in `test/host_git_test.zig`, in
journeys a test writes. Nothing runs random sessions through a host, where the executors run on
threads of their own and their outcomes reach the core in the order the threads give.

Three things keep a test of GitDesk from doing it without a choice of the user's:

- **The simulator drives a runtime, not a host.** How it chooses a message, makes a payload from
  its type and an edit from its form, and its generic invariants (an available action is never
  rejected, every view but a main one can be left, `withheld` is what the conditions give) are
  its own, and private. A test that drives a host would write them again, or check less.
- **The fake git is not safe on an executor's thread.** Its `execute` reads the runtime:
  `midway` changes a repository from outside between the stages of a command, and spares the
  worktree a switch is opening, which `opening` reads from `runtime.calls`. Its `disturb`,
  `candidates` and `check` read the app core (`shownRepo`, `app.workTree()`). While a host
  runs, only its core thread may touch either.
- **A session through a host does not replay from its seed.** When an executor runs, and when
  its outcome is handled, goes by the threads, and the fake's repositories change as `execute`
  runs, not when its result is handled. A log
  ([ADR 0160](0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md))
  replays the app core's course without a world, so an invariant that holds the app core to the
  world can't be checked on its replay.

## Decision

- **The simulator has a hosted session:** `Simulation(M).simulateHosted(gpa, io, maker, seed,
  budget)` makes a core with `maker`, and a `Host` on `io` whose executor of every effect is the
  world's `execute`, on the host's threads. The runs of the sources are the shell's
  (`onRun`), and the session posts for them what the world's `post` says. It chooses its
  messages as `simulate` does, among the actions of the last `shown` event, with the same
  payloads and edits, changes from outside and posts; it fails an effect now and then instead
  of executing it, with `fail` and `left` as the simulator does. It chooses on the core thread,
  in the host's event callback, where it may read the runtime and the app core, and queues the
  message it chose. It knows the event that answers its message by the number the event names
  ([ADR 0199](0199-an-event-names-the-message-it-answers.md)), and chooses again at once where
  the host drops the message and returns 0.
- **A session ends with a quit, and needs no clock.** It chooses `quit` among the actions of
  the view, now and then
  ([ADR 0202](0202-a-session-through-the-host-quits-now-and-then.md); an exploration sends it
  as an action never sent in its view, and `simulate` sends none),
  and the session ends there; a session whose budget of messages
  is sent sends a quit of its own. The quit waits for the calls that run
  ([ADR 0200](0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md)), so the
  session ends when the host finishes, and a call that never ends hangs the test, not a limit
  of time that a loaded machine would miss. A machine where no action quits ends when its
  budget is sent and the runtime holds no call.
- **One lock holds the world.** The session takes it around every hook of the world: `execute`
  on an executor's thread, and `candidates`, `disturb`, `post`, `fail`, `left` and `check` on
  the core thread. A world needs no lock of its own. So one `execute` runs in the world at a
  time: a session tests the order in which the host's threads start executors and hand in
  their outcomes, not two executors that work at once.
- **A world's `execute` reads the effect's request and subject and the world, and nothing
  else**, as a host's executor does: not the runtime, not the app core. GitDesk's fake reads
  what a switch is opening from what the core thread saw last: the session hands the world the
  calls the runtime holds as each message that leads to an event ends, under the lock
  (`World.calls`), and `opening` reads those.
- **What a hosted session promises:** after each event, the generic invariants that hold in any
  order and the world's `check`, with `quiet` true while the runtime holds no call and no message
  the session sent waits in the host's mailbox (`settled`): what a world's `disturb` or `post`
  gave reaches the core after the world gave it, so a check of GitDesk's that holds the model's
  time to the world's holds only once it did; no `failed`
  event; the quit that ends it finishes, with every call ended; nothing leaks; and under
  `-Dsanitize-thread`, no data race. It does not promise the same course twice, nor that two
  executors may work at once, and it reaches no `Point`, keeps no prefix and shrinks nothing.
- **A failure is reproduced by its history, which is serial at the lock.** Every change of the
  world happens under the lock, and every message of the runtime on the core thread, so the
  session records one sequence: each message the core handled, as the log has it, and each hook
  of the world that took the lock, between the messages it came between. `replayHosted(gpa,
  maker, history)` runs it on a fresh core and world from one thread, each `execute` where it
  took the lock and its outcome where the core handled it, and checks the invariants as the
  session did: the same violation, every time. A violation prints its history.
- **GitDesk's test** runs a fixed list of seeds, each a session of a few hundred messages,
  through `simulateHosted` with the fake git, in well under a minute, beside the exploration of
  `test/simulation_test.zig`, which keeps its seeds, its budget, `never` and `unreached`.

## Considered options

- **A driver of GitDesk's own in `test/`,** which sends the actions of each event that need no
  payload or whose payload the world's `candidates` fill, and checks the world's invariants. It
  writes again what the simulator does, checks none of the generic invariants, and the library
  would hold no test of a hosted session.
- **Reproducing by the seed:** running a failing seed again until it fails. Whether it does goes
  by the scheduler: the test would fail by turns, and a fix could not be told from luck.
- **Reproducing by the log alone.** It replays the app core, and leaves the world out, which is
  where most of GitDesk's invariants look.
- **An `Io` of one thread, which runs each executor in turn.** The order is the simulator's
  again, and nothing of the threads is tested.
- **A lock of the fake git's own, per repository.** A command of the fake touches several: a
  remote, the worktrees that share one git folder. And the session would not know the order the
  world changed in.
- **A limit of time for the calls to end** once the budget is sent. It fails on a machine
  under load, and the quit says the same without a clock.
- **Keeping `quit` for the end of a session,** never chosen among the actions. A quit while
  calls run on threads is what the host's quit is for, and a session would send it only when
  most calls have ended.
- **A change midway spares every linked worktree** while a session runs through a host, in place
  of what the core thread saw last: no session through a host would remove a worktree from
  outside while a command runs, which the simulation finds faults by.
- **Choosing on the test's thread** from a copy of each event. The world's `candidates` and
  `disturb` read the app core, and the copy lags the core: an action of a view the core has
  closed since is rejected as stale, which the session would have to tell from a fault.

## Consequences

- To undo: the hosted session, its replay and their tests go from the library, and GitDesk's
  test with them. The rule that a world's `execute` reads neither the runtime nor the app core
  binds every world of the simulator, and GitDesk's fake reads what a switch opens from the
  calls it is handed: hard to undo, and so put to the user by itself. No header, log, setting a
  shell passes or `Point` changes.
- `uim/src/sim.zig`: `simulateHosted`, the history of a hosted session and `replayHosted`; the
  documentation of `World.execute` says what it may read. `uim/docs/architecture.md`, section
  5.1, says what a hosted session promises, and section 5's list names its test. A test in
  `uim/test/` runs hosted sessions of a small machine whose world fails with a fault planted to
  show only in some orders, and replays the history of the one it finds, under
  `-Dsanitize-thread` too.
- GitDesk: `test/fake_git/` reads `opening` from the calls the session hands it, and reads no
  runtime in `execute`; `test/gitdesk_world.zig` gives the `Core` what the hosted session needs;
  a test in `test/` runs the seeds through `simulateHosted`. README.md and
  `docs/architecture.md` say what the tests cover, and TODO.md's entry on simulating through the
  host goes.
- A run of `zig build test` takes the time of the hosted seeds beside the exploration's; a
  session waits for its executors' threads, so it is slower per message than the simulator.
