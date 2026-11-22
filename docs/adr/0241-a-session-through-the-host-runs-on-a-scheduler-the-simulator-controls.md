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

**Recommended: an `Io` of the library's that runs the host's tasks on one thread, where the
simulator decides which goes next, by the seed, beside the sessions on real threads.** A
session on it takes
the same course every time its seed is run. A failure is reproduced by its seed, a session in
which every task waits ends as a violation that says who waits for what, and a run of an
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
- **One task runs at a time, and the scheduler chooses the next where a task calls the `Io`:**
  as a task is started, awaited or cancelled, at a wait for a lock that is held, for a condition
  or for an event, as one of those wakes a task that waits, at a sleep, and as a task ends. It
  chooses among the tasks that can go on, with a generator of its own seed, and nothing else
  decides an order.
- **A session gives the scheduler a turn at every event it is handed and around every hook of
  the world.** A lock taken free and a signal no task waits for never reach the `Io`, and the
  core thread waits for nothing while its mailbox holds a message, which a session sees to: on
  the `Io`'s points alone it handles message after message while the executors it started wait
  (5 tasks in a session of 150 messages, where the turns make it 44).
- **Each task is a fiber, and all of them run on the thread that runs the test.** The host is
  written to wait: its core loop for a message, a run of an interval for its time, so a task is
  left in the middle of a function and needs a stack of its own. The library allocates it and
  changes from one to the next with `std.Io.fiber.contextSwitch`, which std's own evented
  `Io`s use. No task waits at a real futex and no thread is started, so nothing but the seed
  decides an order.
- **It compiles on aarch64 and x86_64,** two of the three architectures std has fibers for
  (`std.Io.fiber.supported`), and a test on it is skipped elsewhere. The first function of a
  fiber returns to the address 0, where a walk of its stack ends: the allocator that checks
  for leaks walks the stack at every allocation.
- **The time is the scheduler's.** `now` answers a time that starts at a fixed instant and
  moves only when no task can go on and one sleeps or waits with a timeout: then it is the time
  the earliest of them wakes at. A session needs no real clock and waits for none.
- **Where no task can go on, none sleeps and the session has not ended, it is a violation,**
  "every task waits", with each task and what it waits for, in place of a test that hangs.
- **It is an `Io` for threading and the time, and for nothing else.** It starts from
  `std.Io.failing`: a file, a process, the network and randomness fail on it. A world reads
  none of them (ADR 0234), and an executor that does is not run in a simulation.
- **`simulateScheduled(gpa, maker, seed, budget)` runs a session through a host on a
  `Scheduled` it makes of the seed,** so a caller handles no `Io` and the session knows the
  scheduler it gives turns to. Its seed gives its course, the simulator's promise for a session
  on one thread; the history is kept and replays as before. `simulateHosted` stays, for an `Io`
  of real threads.
- **GitDesk runs its hosted seeds on `Scheduled`,** and a share of them on `std.testing.io`
  as well. `-Dsanitize-thread` runs those on real threads.

The sentences of [ADR 0234](0234-the-simulation-and-what-a-world-implements.md) on a session
through the host hold for one on real threads. Two of them say otherwise for one on
`Scheduled`: a failure is reproduced by its seed as well as its history, and a session takes
the same course twice.

## What it does not find

The scheduler changes tasks only where a task calls the `Io` or a session gives it a turn. Two
tasks that write the same
memory without a lock between them never run at once on it, so it finds no data race: the
thread sanitizer on real threads does. It finds the orders in which tasks start, take locks,
queue messages and end, which is what a session through the host is for.

## Considered options

- **An `Io` of one thread that runs each task to its end as it is started.** There is one
  order, the one in which the tasks are started, and ADR 0234 refuses it for that: it tests
  nothing of the threads.
- **Each task a real thread that runs only while it holds the turn,** as Loom and Shuttle have
  it. It needs no fibers and runs on every target, and a stack trace shows a thread. The order
  then rests on the turn being handed over rightly between real threads, each change of task
  costs a wake of a thread, and the session starts as many threads as it has tasks. It is what
  is built if the fibers fail their trial.
- **The host's core loop as a function that handles one message, and each executor run to its
  end when it is chosen,** which needs no stack per task. The host then has a second way to
  run for the test's sake, its real loop is not the one tested, and no order inside a task is
  tried, such as a cancel that arrives between an executor's check and its outcome.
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
- A session on `Scheduled` takes no time for an interval or a timeout, and uses one core.
- The first context of a fiber is set up per architecture, in the library, for aarch64 and
  x86_64. The thread sanitizer does not follow a change of stack, so a build with it runs no
  session on `Scheduled`.
- A world still runs one `execute` at a time, under the session's lock, around which the
  session gives the scheduler a turn.
- What it relies on is tried on aarch64, under the allocator that checks for leaks, in
  [uim/test/scheduled_test.zig](../../uim/test/scheduled_test.zig) and, for a host on it, in
  `uim/test/hosted_test.zig` and `uim/test/time_test.zig`:
  - a fiber started and left with `std.Io.fiber.contextSwitch` runs a task to its end and
    hands its result back;
  - `Io.Mutex`, `Io.Condition` and `Io.Event` wait only through the futex functions of the
    table: a queue of two producers and a consumer ends on fifty seeds, with no real futex;
  - one seed gives the same order twice, and other seeds other orders;
  - tasks that wait for each other end as "every task waits", and a session whose core thread
    waits for what never comes ends as that violation;
  - two hours of sleep take no time, and the clock says they passed;
  - a host created on it runs sessions to their quit: 40 seeds of 150 messages keep the
    invariants, each the same course twice, history by history, 40 orders among them;
  - the fault of `hosted_test.zig`, which shows only in some orders, is found by 42 of 64
    seeds, the same ones each time;
  - a run of `every` posts at the scheduler's time: three ticks of a minute, each a minute
    after the one before to the millisecond, with no real wait.
- Not tried: a run on x86_64, as the machine it was tried on runs no x86_64 binary. The
  library and its tests compile for it.
