# Invariants are stated in three places and checked by simulation

A simulator sends random messages to the core and checks invariants after each one. The
invariants come from three places: generic ones are built into the simulator, invariants about
the live state are conditions in the machine file, and those that need the repository are code in
the project's simulation.

The core is deterministic and its IO is injected, so a random session is cheap to run and a
failing one is a seed that reproduces it. Hand-written journeys only cover the paths someone
thought of; the bugs found by review were all combinations nobody had written a journey for.

Beside the random session, which starts at the first view, the simulator explores: it replays
the steps that first reached each point of the machine and goes on from there, and says which
points no session reached
([ADR 0069](0069-the-simulator-explores-from-the-prefixes-that-reached-something-new.md)).

## Considered options

- **Only generic invariants.** They need no specification, but they can't say anything about
  GitDesk, such as which repository a status belongs to.
- **All invariants in the machine file.** The condition language reads one variable at a time.
  Comparing two values, looking into a list or asking the repository would turn it into an
  expression language, which [ADR 0005](0005-form-rules-in-core-view-models.md) already declined
  for form rules.
- **All invariants in code.** The ones about live state would then be invisible to whoever edits
  the machine file, and the checker couldn't verify the variables they read.
- **Enforcing invariants in the runtime.** A violated invariant is a bug to find in tests; failing
  a user's session over it would make the bug worse.

## Consequences

- The project has to say which payload values a user could pick, and how the world changes from
  outside. That code is part of the test suite and has to be kept up with the fake executors.
- To shrink a violation, every message is kept as a step that can be replayed without the seed.
  A step names a request by its operation and its place among the held ones, not by its id, so it
  keeps its meaning when earlier steps are dropped.
- The simulator only finds what an invariant states. A new kind of bug needs a new invariant.
