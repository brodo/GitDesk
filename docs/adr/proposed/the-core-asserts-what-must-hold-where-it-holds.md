# The core asserts what must hold, where it holds

## What a person sees

Nothing changes in the app that ships. What changes is what someone who runs the tests gets
from a fault.

Now a fault in the core shows only where an invariant of the simulation, an assertion of a
journey or a unit test happens to look. Of 90 faults planted in the app core, one changed
operator each, the simulation found 16 and the journeys and unit tests 73; 17 passed everything
(`results/` on the branch `mutants`). The simulation checks after a message, from outside, what
its world can tell: a wrong value that no invariant reads goes on, and one that is read shows
many steps after the line that made it.

GitHub Desktop and Tower state nothing of the kind in their code that a test could lean on.
TigerBeetle does: every function asserts what it needs and what it leaves, and its simulator
finds what its assertions state.

**Recommended: the library, the host and the app core state what a function needs before it
runs and what it leaves, in the function, and every test runs with those assertions on.** A
fault then fails at its line, in the exploration, in a session through the host, in a journey
and in the smoke test alike, and on the scheduler by its seed. The app that ships is built with
them off: a session of a person's is not ended over one.

To undo costs little: the calls go, one at a time or all of them. Nothing written, no header and
no world changes.

## Decision

- **`uim.holds(ok)` states what must hold.** Where assertions are on and `ok` is false, the
  process ends with a stack trace at the line. Where they are off it is nothing: the condition
  is not evaluated, and the compiler is told nothing of it. It is not `std.debug.assert`, whose
  failure is undefined behaviour in a build without safety checks.
- **Assertions are on in every test and in a build for debugging, and off in the app that
  ships,** by an option of the build that the library, the core and the shell's build read.
  [ADR 0234](../0234-the-simulation-and-what-a-world-implements.md) says the runtime fails no
  session of a user's over an invariant: that holds for what ships, and no longer for a test.
- **A function that changes state says what it needs and what it leaves.** In the library's
  runtime and host, in the app core's steps, requests and models: what a message needs of the
  window it names, what a step leaves of its call, that a list stays sorted, a count within its
  bound, an id known. Where one function hands a value to another, both state it, each at its
  end.
- **A function that only words or draws states nothing.** `texts.zig` and the view models that
  read a model and write a view are held by their tests.
- **An assertion reads what its function has at hand, and nothing else:** no IO, no allocation,
  no walk of a list the function does not walk itself. The core stays pure
  ([ADR 0228](../0228-the-core-is-pure-and-executors-do-its-io.md)).
- **In a simulation a failed assertion prints the session before the process ends:** its seed,
  and the steps or the history up to the message that failed, which replay to it.
- **What an executor reads from git is not asserted but refused:** it is input, and wrong input
  is an error of the effect, as it is now.

## Considered options

- **`std.debug.assert`.** It is what Zig's own code uses, and in a build without safety checks a
  failed one is undefined behaviour: the compiler may take the condition as true. A core that
  ships with assertions off must not be changed by them.
- **Assertions on in the app that ships,** as TigerBeetle has them. A database must stop before
  it writes what is wrong. An app with a window loses what a person typed, over a fault that may
  have shown as a wrong label.
- **More invariants in the world's `check`, and none in the code.** They state what the world
  can tell from outside, after the message. What a function leaves inside the core, between two
  of its steps, no world reads.
- **A failed assertion as a violation the simulator returns,** in place of the end of the
  process. Zig has no way back out of a function that failed halfway, and the state it leaves
  is the fault's.

## Consequences

- To undo: the calls of `uim.holds` go, and the option of the build. Nothing written with them
  reads otherwise without them.
- The first sentence of ADR 0234's decision on invariants holds for the app that ships alone.
- The suites take longer by what the assertions cost. It is measured as they are added, and one
  that costs more than it finds goes.
- A journey or a unit test that reaches a state the core never makes fails at an assertion, and
  is a test to change.
- What it relies on is tried before it is decided: that `uim.holds` off leaves the code of a
  release build as it is without the call; and, for a first set of assertions in the app core's
  steps, how many of the 74 planted faults the simulation missed it then finds, and what the
  exploration's time is with them.
