# A session through the host runs on a scheduler the simulator controls

## What a person sees

Nothing changes in GitDesk's window. What changes is what someone who runs the tests gets from a
session through the host that fails.

Now such a session prints its seed and its history. The history replays to the failure on one
thread; the seed does not: run again, the same seed may pass, because the operating system
decides which of the host's threads goes next, and what the session chooses after that follows
from what it sees. A failure that shows once in a hundred runs is found once in a hundred runs,
it can't be made shorter, and a session whose threads all wait for each other hangs the test
with nothing printed.

GitHub Desktop and Tower have no such test. The tools that do are of two kinds. FoundationDB
and TigerBeetle run the whole system on one thread with a simulated scheduler and a simulated
clock, so a seed is a failure. Loom and Shuttle, for Rust, keep the program's threads and let
one of them run at a time, chosen by the test at every point where a thread could wait, so a
seed is an order of the threads.

**Recommended: an `Io` of the library's on which the simulator decides which of the host's
threads runs next, by the seed, beside the sessions on real threads.** A session on it takes
the same course every time its seed is run. A failure is reproduced by its seed, a session in
which every thread waits ends as a violation that says who waits for what, and a run of an
interval is tested without waiting for it, as the time is the scheduler's. The sessions on real
threads stay, fewer of them, for what only real threads show: a data race, under the thread
sanitizer.

To undo costs little: the `Io` goes and the seeds run on real threads again. No log, no header,
no setting and no world changes either way.

## Decision

- **The library has `uim.sim.Scheduled`, an `std.Io` made with a seed.** The host does all of
  its threading through the one `Io` it is created with (`uim/src/host.zig`): the core thread
  by `io.concurrent`, each executor's job and each run of a source by `Io.Group.concurrent`,
  the mailbox by `Io.Mutex` and `Io.Condition`, a query and a run turned off by `Io.Event`, the
  time by `Io.Clock.real.now` and an interval by a wait with a timeout. So the host, the
  runtime and a world run on it as they are.
- **One task runs at a time, and the scheduler chooses the next where a task could wait:** as
  a task is started, awaited or cancelled, at a lock that is taken or let go, at a wait for a
  condition or an event and at its signal, at a sleep, and as a task ends. It chooses among the
  tasks that can go on, with a generator of its own seed, and nothing else decides an order.
- **Each task is a thread that runs only while it holds the turn.** A task keeps its own stack
  with no code of the library's for switching stacks, on every platform, and what a debugger
  and a stack trace show is a thread. The scheduler hands the turn over with a real futex; the
  tasks' own waits are the scheduler's and reach no real futex.
- **The time is the scheduler's.** `now` answers a time that starts at a fixed instant and
  moves only when no task can go on and one sleeps or waits with a timeout: then it is the time
  the earliest of them wakes at. A session needs no real clock and waits for none.
- **Where no task can go on, none sleeps and the session has not ended, it is a violation,**
  "every task waits", with each task and what it waits for, in place of a test that hangs.
- **It is an `Io` for threading and the time, and for nothing else.** It starts from
  `std.Io.failing`: a file, a process, the network and randomness fail on it. A world reads
  none of them (ADR 0234), and an executor that does is not run in a simulation.
- **`simulateHosted` takes it as it takes any `Io`.** The session's seed seeds the scheduler
  too. On `Scheduled`, a session's seed gives its course, the simulator's promise for a session
  on one thread; the history is kept and replays as before.
- **GitDesk runs its hosted seeds on `Scheduled`,** and a share of them on `std.testing.io`
  as well. `-Dsanitize-thread` runs those on real threads.

The sentences of [ADR 0234](../0234-the-simulation-and-what-a-world-implements.md) on a session
through the host hold for one on real threads. Two of them say otherwise for one on
`Scheduled`: a failure is reproduced by its seed as well as its history, and a session takes
the same course twice.

## What it does not find

The scheduler changes tasks only where a task calls the `Io`. Two threads that write the same
memory without a lock between them never run at once on it, so it finds no data race: the
thread sanitizer on real threads does. It finds the orders in which tasks start, take locks,
queue messages and end, which is what a session through the host is for.

## Considered options

- **An `Io` of one thread that runs each task to its end as it is started.** There is one
  order, the one in which the tasks are started, and ADR 0234 refuses it for that: it tests
  nothing of the threads.
- **Tasks as fibers on one thread.** A change of task costs far less than a thread's, and the
  library then holds code that switches stacks, or leans on `std.Io.fiber`, which std supports
  on some targets and keeps to its own `Io`s. A session through the host is a few hundred
  messages; it is not held back by the turn's futex.
- **Record the order of a threaded session and force it on a second run,** with no scheduler:
  the history does that already for the core and the world, on one thread. The order inside the
  host, between two history entries, is what a seed can't bring back, and forcing it needs the
  same points of waiting this `Io` has.
- **Run every hosted session on `Scheduled` and none on real threads.** The suite is then
  deterministic throughout, and nothing runs the host's locks as a shell does, nor gives the
  thread sanitizer two threads at once.
- **Explore through the host,** with prefixes and points as the exploration on one thread has.
  A seed that gives a course makes it possible. It is a second decision, for after this one
  has shown what sessions on `Scheduled` find.

## Consequences

- To undo: `uim.sim.Scheduled` and its tests go, and `test/hosted_simulation_test.zig` passes
  `std.testing.io` for every seed. Nothing written with it reads otherwise without it.
- `std.Io`'s table has 106 functions, and the host reaches about a dozen: `concurrent`,
  `await`, `cancel`, the four of a group, the three of a futex, the cancel protection, `now`
  and `sleep`. A new version of Zig that changes the table changes this `Io`, as it changes
  `Io.Threaded`.
- A session on `Scheduled` is slower per message than one on real threads by the turns it
  hands over, and takes no time for an interval or a timeout.
- A world still runs one `execute` at a time, under the session's lock. On `Scheduled` that
  lock is one more point where the scheduler chooses.
- What it relies on is not tried yet, and is tried before this is decided, on a small machine
  in `uim/test/`: that `Io.Mutex`, `Io.Condition` and `Io.Event` wait only through the futex
  functions of the table, so the scheduler sees every wait; that a host created on `Scheduled`
  runs a session to its quit; that one seed gives the same history twice and two seeds give
  two orders of the same executors; that two tasks which wait for each other end as "every
  task waits"; and that a run of `every` posts at the scheduler's time without a real wait.
