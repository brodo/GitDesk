# An exploration runs several seeds at once, and a point any of them reaches is reached

A simulation test explores from one seed, and holds the points it reached against the list it
accepts as missed
([ADR 0069](0069-the-simulator-explores-from-the-prefixes-that-reached-something-new.md)). A
point a few of thousands of rounds reach comes and goes with any change that moves the
sessions: an error added to the machine, a state the fake world starts in. GitDesk's test lost
and found the end of an amend, a revert that succeeds and a saved alias that way, each looked
into and each no fault, while a pull cancelled halfway and a worktree removed while it opens
were found by seeds the test doesn't run.

- **`explore` takes the seeds, a list,** and runs an exploration for each on a thread of its
  own, with the budget for each. A list of one is the exploration of that seed, on the
  caller's thread.
- **A point is reached where a seed reached it.** The coverage is of all the seeds together:
  a point is missed where every seed missed it. For each point it says how many seeds reached
  it, and by which prefix, the shortest among them.
- **A violation of any seed is the exploration's.** Where several seeds find one, the result
  is that of the first seed in the list that did, whatever ended first, so a run says the same
  twice. It names its seed, and is shrunk and replayed as it is.
- **A point no exploration may reach is held against every seed:** it is reached where any
  seed reached it.
- **The seeds share nothing.** Each has its own world from the maker, its own runtime and its
  own allocator under the one handed in, which has to serve threads. A maker says so by being
  handed to each thread as a constant; one that holds a state of its own doesn't compile into
  several seeds.
- **A test says how thin its coverage is when asked:** the points fewer than a number of seeds
  reached, printed and not failed, so a point one seed in four reaches is seen.

## Considered options

- **A larger budget for one seed.** A point that needs a start the seed's course doesn't draw
  stays missed however long it runs; the time grows on one core.
- **A test that runs `explore` once per seed and merges by hand.** Each project would write
  the merge, the choice among violations and the threads; a coverage is the simulator's.
- **A process per seed, by the build.** The points would be merged from what each prints, and
  a test of one seed would fail on a point another reached.
- **Seeds one after another.** Four seeds take four times as long on a machine that has the
  cores.
- **The violation that ends first.** Which one that is goes by the scheduler, and two runs of
  one tree would say two things.
- **A share of the seeds a point must be reached by.** A point is rare by what it needs, and a
  test would fail again on a point three seeds of four reach by turns.
- **A new seed each run.** A failure could not be run again without the seed, and a change
  could not be held to what it moved.

## Consequences

- `uim/src/sim.zig`: `explore` takes `[]const u64`; `Coverage` gains, for each point reached,
  the number of seeds that reached it and the seed of its prefix; `Explored.violation` names
  its seed. `uim/docs/architecture.md`, section 5.1, says so, and `uim/test/sim_test.zig`
  explores a machine with a point one seed reaches and another misses, and one with two
  violations.
- Unproven until a test runs it under the thread sanitizer: that a world, a fake of the
  effects and the runtime hold nothing two explorations share. The build starts there.
- GitDesk's `test/simulation_test.zig` names its seeds, 2, 3, 4 and 5, with the budget of
  4000 rounds of 80 messages each. Its `unreached` keeps what all four miss, and the entries a
  seed reaches go; `never` is held against all four.
- A run of the test takes the time of its slowest seed, on four cores, and the memory of four
  explorations.
- TODO.md's entry on the points the budget leaves out says which are left, and the entry on
  seeds that find a violation goes once the test runs them.
