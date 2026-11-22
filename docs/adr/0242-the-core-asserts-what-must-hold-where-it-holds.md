# The core asserts what must hold, where it holds

## What a person sees

Where the core finds itself in a state it can't be in, GitDesk ends at once, with a report of
the crash, and does nothing more to the repository. It opens again on the repository as git
left it. What was typed and not committed in that moment is lost.

Now a fault in the core goes on from where it happened: a wrong value is handed to the next
step, and what git is then asked to do is the fault's. It shows only where an invariant of the
simulation, an assertion of a journey or a unit test happens to look. Of 90 faults planted in
the app core, one changed operator each, the simulation found 16 and the journeys and unit
tests 73; 17 passed everything (`results/` on the branch `mutants`). The simulation checks after
a message, from outside, what its world can tell: a wrong value that no invariant reads goes on,
and one that is read shows many steps after the line that made it.

GitHub Desktop and Tower state nothing of the kind in their code. TigerBeetle does: every
function asserts what it needs and what it leaves, in what ships too, and its simulator finds
what its assertions state.

**The library, the host and the app core state what a function needs before it runs and what
it leaves, in the function, and they are checked in every test and in the app that ships.** A
fault fails at its line: in the exploration, in a session through the host, in a journey and in
the smoke test, on the scheduler by its seed, and in a person's session before it reaches the
repository.

## Decision

- **An assertion is `std.debug.assert`,** as in Zig's own code.
- **The app that ships is built with Zig's safety checks on** (`ReleaseSafe`), where a failed
  assertion ends the process. A build without them (`ReleaseFast`, `ReleaseSmall`) takes an
  assertion as true, and one that fails there is undefined behaviour: GitDesk is not shipped so.
- **A core that ends is better than one that goes on wrong.** The first of the invariants'
  decisions of [ADR 0234](0234-the-simulation-and-what-a-world-implements.md), that the runtime
  fails no session of a user's over an invariant, holds no longer: a session that ends has
  asked git for nothing wrong, and one that goes on may.
- **A function that changes state says what it needs and what it leaves.** In the library's
  runtime and host, in the app core's steps, requests and models: what a message needs of the
  window it names, what a step leaves of its call, that a list stays sorted, a count within its
  bound, an id known. Where one function hands a value to another, both state it, each at its
  end.
- **A function that only words or draws states nothing.** `texts.zig` and the view models that
  read a model and write a view are held by their tests.
- **An assertion reads what its function has at hand, and nothing else:** no IO, no allocation,
  no walk of a list the function does not walk itself. The core stays pure
  ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)).
- **What comes from outside is refused, not asserted:** what an executor reads from git, what a
  shell sends, what a saved state holds. It is input, and wrong input is an error of the effect
  or a message refused, as it is now. An assertion is of what the core's own code made.
- **In a simulation a failed assertion names its session,** on the standard error, after Zig's
  panic line and stack trace: its kind, its seed, and its messages or its history up to the
  message that failed. A session on one thread and one on the scheduler print the call that
  runs them again to the assertion, with the seed and what else it takes. A round of an
  exploration prints the call of its exploration and its number: it runs again with the rounds
  before it. A session on real threads prints its history for reading and the call that runs
  its seed on the scheduler, which takes a course of its own: nothing it prints runs it again
  ([uim/docs/architecture.md](../../uim/docs/architecture.md), section 5.1).

## Considered options

- **A function of the library's that is nothing where assertions are off, and the app shipped
  with them off.** A session of a person's is then never ended over an assertion, and a fault
  the tests missed goes on to the repository.
- **`std.debug.assert`, and the app shipped without safety checks.** A failed assertion is
  undefined behaviour there: the compiler takes the condition as true.
- **More invariants in the world's `check`, and none in the code.** They state what the world
  can tell from outside, after the message. What a function leaves inside the core, between two
  of its steps, no world reads.
- **A failed assertion as a violation the simulator returns,** in place of the end of the
  process. Zig has no way back out of a function that failed halfway, and the state it leaves
  is the fault's.

## Consequences

- To undo: the calls of `std.debug.assert` go, one at a time or all of them. Nothing written
  with them reads otherwise without them, no header and no world changes.
- A wrong assertion ends the app for a person where the code was right. Each is of what the
  core's own code made, and is run by the simulation before it ships.
- The app that ships pays for the safety checks and the assertions in time. It is measured as
  they are added, and one that costs more than it finds goes.
- A journey or a unit test that reaches a state the core never makes fails at an assertion, and
  is a test to change.
- How the shell reports a core that ended, and what of a person's typing it keeps, is the
  shell's and the saved state's, and is not decided here.
