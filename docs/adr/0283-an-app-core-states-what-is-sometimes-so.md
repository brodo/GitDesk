# An app core states what is sometimes so

## What a person sees

The person here writes an app on the library and runs its simulation: sessions of random
messages, and an exploration of many seeds that says what of the app no seed reached.

**What happens now.** The simulation counts what happened of the machine: a view shown, an
action sent, a route taken, an effect that failed, a task started. A test fails where no seed and
no journey reached one of them. What happens inside the app's own code is not counted. The person
can't say "a list sometimes runs to more than one page", "a read is sometimes tried again", "this
branch of the merge is sometimes taken", and so can't learn that no session ever got there: a
simulation that never fills a second page passes as one that does. What must always be so the
person states with Zig's own assertion; what must sometimes be so has no way to be said.

**What GitHub Desktop and Tower do.** Nothing of the kind: they are no libraries and have no
simulation. The idea follows Antithesis's SDK, which has assertions that are always so and
assertions that are sometimes so, the second counted across a run and reported where nothing
reached it.

**What is recommended.** The person names, beside the machine, what the app's code states is
sometimes so, and writes one line where it holds, in whatever function it holds, however far down:

```zig
fn pagesOf(rows: u32, per: u32) u32 {
    const pages = std.math.divCeil(u32, rows, per) catch unreachable;
    Sometimes.at(.many_pages, pages > 1);
    return pages;
}
```

The simulation counts each name as it counts a view or a route: an exploration seeks it, and a
test that holds what was missed fails on it, with a line such as

```text
sometimes many_pages: no seed reached it
```

A journey's counter counts it too. In the app as it ships the line is nothing.

Why: a branch that only a rare course reaches is where a fault hides, and the person knows where
those are; the simulation can only tell what of the machine it reached. The line reads as an
assertion does, needs nothing handed to the function it is in, and costs nothing outside a test.

**What it costs to undo.** Each line that states a name goes, with the list of names. No hook, no
function of the app core and no function of the C ABI changes, now or then.

## Decision

1. **The machine names what its app core states is sometimes so,** a list of names, as it names
   its views and its routes. A name that no line states is a name no seed reaches, and is
   reported so. The names are not in the header: a shell has nothing to do with them.
2. **The library offers one call for it,** `uim.Sometimes(M).at(.name, condition)`, which any
   function of the app core may make, with no runtime in reach. A name the machine does not list
   does not compile.
3. **The record is the runtime's.** While it calls the app core, at each message it receives, the
   runtime puts a pointer to its record in a variable of the thread, and puts back what was there
   after. The call writes through that pointer, where there is one; the app core reads nothing of
   it, and what it does is the same whether it is there or not.
4. **The runtime tells its probe each name stated in a message,** as it tells it the ways it went.
   A session counts it as a point (`Point.sometimes`), in the message that stated it, so an
   exploration's prefixes and preferences follow it, and a `Counter` counts it for a journey.
   `Simulation(M).points` lists the names, and `Coverage.writeMissed` writes those no seed reached.
5. **Outside a test it is nothing.** The call is `inline`, and returns at once where the library is
   built without it: no variable of the thread is made, nothing is stored, and the runtime installs
   nothing. A build is with it where `builtin.is_test` is true.

## Consequences

- To undo: the lines that state a name go, and the machine's list of names, and the library's call,
  its point and the runtime's record with them. No signature of a hook or of an app core's function
  changes, and nothing written on disk holds a name. Moving from this decision to a table in a
  variable of the thread (below) changes the library alone, as the line is the same in both. Moving
  to a value handed down is the costly way, in either direction: it runs through the signature of
  every function between a hook and the line that states, and of every hook, in every app on the
  library.
- The app core writes, in a build with the call on, a variable of the thread that it never reads.
  What it decides, and a replay of its log, are the same with it and without it.
- The condition is an argument, so the line works it out: one with no side effects is left out by
  the optimizer where the call is nothing. One that is costly, such as a walk of a list, is worked
  out in a Debug build of the app too. A condition reads what its function has at hand, as an
  assertion does ([ADR 0242](0242-the-core-asserts-what-must-hold-where-it-holds.md)).
- Two runtimes driven on one thread, as a test that drives two cores has them, each count only
  what their own hooks stated.
- A program that runs sessions outside a test, such as one that ends in a session, counts no name
  unless it says so, by the option below.

## Considered options

- **A value handed down.** The runtime hands each hook a value that states, and each function
  between the hook and the line takes it as a parameter. It needs no variable of the thread. Its
  value is of no size where it is off, so it costs nothing outside a test. Refused: every function
  on the way takes one more parameter, and every hook of every app on the library one more too;
  `viewModel`, `validate` and `prepare` are handed the core as `*const`, so the value must hold a
  pointer to a record outside the model. Undone, or chosen later, every such function changes.
- **A table of the names in a variable of the thread, which the simulation empties after each
  message.** The line is the same as the decision's. Refused: two runtimes on one thread share
  one record, and what a replay of a session's log states, on a fresh core on the same thread, is
  left for whoever empties the table next. The simulator and a journey's counter would each have
  to empty it after every message, where the decision's runtime tells its probe, which both listen
  to already.

**The point that was weighed.** The core reads nothing from its process: what it decides comes
from the messages it receives. In the decision and in the table, the app core *writes*, in a test
build only, a variable of the thread that it never reads. "The core reads nothing from its process"
allows that: nothing the core decides depends on it. Had it not, only the value handed down would
be left, at the cost above.

## Left open for the build

- **Where the names are declared:** in the machine, as recommended, so that the simulation and a
  counter, which are typed on the machine, list them at compile time. Which field of the machine,
  and how a name is checked, are the build's.
- **An option beside `builtin.is_test`,** so that a program that runs sessions outside a test
  counts the names too: a declaration in the program's root file, which is per program and needs
  nothing of the build, or an option of the build.
- **The rule on a costly condition,** above: it reads what its function has at hand
  ([ADR 0242](0242-the-core-asserts-what-must-hold-where-it-holds.md)).
- **The named assertion that is always so, beside it:** a call of the library's, written as this
  one is, that ends the process where its condition fails and names the assertion, as the
  simulator already names the session. It needs no record and no pointer. Then GitDesk's core and
  the library use the pair in place of `std.debug.assert`.

## In the code

- **The library:** a new file of the call and the record; `uim/src/machine.zig` and
  `uim/src/compile.zig`, the list of names; `uim/src/runtime.zig`, the record, its installing at
  each message it receives and the probe's new way; `uim/src/sim.zig`, `Point.sometimes`, the
  points, the tally and `writeMissed`.
- **The docs:** `uim/docs/architecture.md`, section 5.1, the points; `uim/docs/hooks.md`, what a
  hook may do; `uim/docs/ui-machine-format.md`, the list of names.

## Tried

The spike, `uim/test/sometimes_spike_test.zig` of commit 72db40bd, whose machine
[`uim/test/sometimes_machine.zig`](../../uim/test/sometimes_machine.zig) holds with the record
installed by the runtime, tries the three ways on one small machine. An app core shows its rows
four to a page, and states, three calls down from `viewModel`, that they are sometimes on more
than one page, and on more than a thousand, which no session reaches. For each way, eight seeds
on the scheduler and eight through a host on real threads count what was stated and name the one
no seed reached. Two runtimes on one thread each keep what their own hooks stated, where the
record is the runtime's. Off, each way runs at compile time, which a store to a variable of the
thread can't, and the value handed down has no size. In the spike the hooks install the record
themselves, in place of the runtime, and the world's check counts it in place of the simulator.

## Relations

- Answers the issue 3c78237, "The library has assertions that are always so and that are sometimes
  so".
- Rests on [ADR 0242](0242-the-core-asserts-what-must-hold-where-it-holds.md), the assertions
  of the core, and on [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md), the core
  that is pure.
- Impacts [a world may hold a property of a step](proposed/a-world-may-hold-a-property-of-a-step.md): a
  name stated sometimes is the reach half of what a property over time says.
