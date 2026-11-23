# The simulation runs through the host alone

## What a person sees

Nothing changes in the app. What changes is what the tests run.

Now there are two simulations. The exploration drives the runtime on one thread and plays the
executors itself: it knows which point of the machine each round reached, starts rounds from the
steps that reached something new, and makes a violation shorter. The sessions through the host
run the core as the app does, with the host, its mailbox and its executors, and on the scheduler
the same seed takes the same course
([ADR 0241](0241-a-session-through-the-host-runs-on-a-scheduler-the-simulator-controls.md));
they know no points, start from nothing each time, and shorten nothing. What is built for the
simulation is built twice, as leaving features out was, or for one of them only.

They were two because a session on real threads takes another course each time, so nothing
could be kept of one. On the scheduler that reason is gone.

**Recommended: the exploration moves onto the host and the scheduler, and the simulation on
one thread without a host goes, once the one through the host does all it did.** There is then
one simulation, of the code the app runs, and a point reached, a violation and its shortest
steps are of that code.

It is hard to undo: the library loses `simulate`, `explore`, `replay` and `shrink`, which 79
calls in 19 test files of the library and of GitDesk use, and every project that tests with them
changes its tests.

## What the exploration has that a session through the host has not

Each is built for the sessions through the host before anything is removed.

- **Points.** The runtime's probe tells the exploration which views, actions, routes, effects
  and errors a round reached, and the test fails on a point no seed reached. A session through
  the host hears none.
- **Rounds that start from a prefix.** On the scheduler a seed and a number of messages name a
  place a session reached: the same seed replays to it, and another generator goes on from
  there. A session that prefers what the exploration never reached also needs what the
  exploration had reached as its round began: with that, a list of seeds and numbers names a
  place.
- **A violation made shorter.** The exploration drops steps that the violation doesn't need. A
  history of a session through the host replays, and is not shortened.
- **The outcomes of an effect, chosen.** The exploration finishes an effect, reports its
  progress and reports late for a step its call has left, when it chooses. Through the host an
  executor does the first two as it runs, and the scheduler chooses when; a late report comes
  only where a call went on while its executor ran.
- **An effect the shell answers.** A host hands an effect that has no executor to the shell,
  which reports its outcome. A session through the host runs the world as the executor of every
  effect, so nothing plays the shell.
- **Every architecture.** The exploration runs wherever Zig does. The scheduler runs on aarch64
  and x86_64, and with another first function of a fiber on Windows.

## Decision

- **The exploration is of sessions through the host on the scheduler:** each round a fresh core
  and host, a prefix that is a list of turns, each a seed, a number of messages and what the
  exploration had reached as the round that made it began, and messages chosen from there,
  with the points the runtime's probe tells of.
- **A session plays the shell for the effects the machine leaves to it,** and reports late for
  a step its call has left, as the exploration does.
- **A violation of a session through the host is not made shorter.** Its seed runs it again on
  the scheduler, and its history replays to it. The two ways tried, dropping entries of the
  history and running the seed again with choices left out, are in the last of the
  consequences.
- **`simulate`, `explore`, `replay` and `shrink` go** when the exploration through the host
  reaches every point the one on one thread reaches for GitDesk and for the library's machines,
  with the same budget of time, and finds every planted fault that one finds
  (`tools/mutants.sh` on the branch `mutants`). At 9000 rounds a seed the exploration through
  the host reached 1819 of the 1820 points of GitDesk's machine the one on one thread reached in
  6000, in about its time, all but the report late for the write of the diff settings; the
  planted faults were not run against it. The user accepted both, and the two went.
- **A session on real threads stays** (`simulateHosted`), for the thread sanitizer, with
  `replayHosted` for its history.

## Considered options

- **Remove the simulation on one thread now.** The sessions through the host find 7 of 86
  planted faults where the exploration finds 12, none that it misses, and the test that every
  point is reached goes with it.
- **Keep both.** Each new part of the simulation is built twice or for one, and what the
  exploration reaches is reached without the host, whose orders it never tries.
- **The exploration on one thread, with the scheduler choosing the order of the outcomes.** It
  is the host's code that is not run then, which is what a session through the host is for.

## Consequences

- To undo: the simulation on one thread is written again, or taken from the history of the
  repository and brought up to what changed since; every test that was moved is moved back.
- Sections of ADR 0234 on what a session through the host promises change: it reaches the
  points.
- With `shrink` gone, no violation of a simulation is made shorter: one is read from the
  history of its whole session.
- On a machine where the scheduler has no fibers, the exploration does not run. What it finds
  on another holds there too: the runtime, the host and the app core are the same code on every
  platform, and what differs by platform, the executors and the shells, no simulation runs.
- A round costs a host and a scheduler. GitDesk's 128 sessions of 400 messages through the host
  take two seconds, about as much a message as the exploration's.
- What it relies on is tried on aarch64, on the machine and the world of `uim/test/hosted_test.zig`,
  in `uim/test/hosted_exploration_spike_test.zig`, which went with the shortening it tried and is
  in the history of the repository (commit 4d825a2),
  and on those of `uim/test/hosted_points_test.zig` in
  [uim/test/hosted_exploration_test.zig](../../uim/test/hosted_exploration_test.zig):
  - a seed and a number of messages name a place: where the session comes to choose its next
    message with that many chosen. From there its generator, its features and the scheduler's
    generator are another seed's. Places of 40 seeds, each continued with two seeds, take the
    same course twice, history by history and task by task, and keep the invariants; up to the
    place the session is the plain session of the seed; 105 of 120 pairs of seeds to go on with
    take two courses. A session of an exploration prefers what the exploration had not reached,
    which changes from round to round, so each turn holds what the exploration had reached as
    its round began; with it, each point's prefix runs again to the point;
  - what a session through the host reaches, the replay of its history on one thread reaches:
    the same points in 64 of 64 sessions
    ([uim/test/hosted_points_test.zig](../../uim/test/hosted_points_test.zig));
  - on that test's machine 64 sessions through the host reach every kind of point, and 41 of
    the 42 points an exploration on one thread reaches: an action, a task started and a
    notification counted where the runtime tells its recorder what the message led to, an
    effect asked for and how it ended where it is run;
  - a history with an entry dropped replays to the same violation for 525 of 729 entries, to
    another violation, which says that it no longer fits, for 169, and to none for 35; none
    hangs. As `replayHosted` replays it, a history is shortened to three entries, with an
    `execute` no call asked for, which is no session; held to an effect a call asked for and an
    outcome an executor made, to 12 of 43, as an entry names a call by its id and a message its
    revision;
  - a session run again on the scheduler with choices left out, each choice drawn from a
    generator of the seed and its number, finds the same violation with 2 of 10 choices, and
    its history has 13 entries of 46.
