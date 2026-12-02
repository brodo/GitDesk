# An exploration has directed rounds

## What a person sees

The person here writes an app on the library and runs its simulation: an exploration of a few
seeds, each in rounds of random messages, which says what of the app no seed reached.

**What happens now.** Each round goes on from a place where an earlier one reached something new,
and chooses at random, preferring an action never sent in the view on top. Where every action in
view was sent before, it wanders: it opens a dialog that undoes what the round came for as often
as it takes the one step on to where something is left. A spot five steps away, behind a state a
step on the way can undo, is reached by luck. GitDesk's four seeds of the suite each choose 900000
messages, and still differ by 16 points; the brief exploration of `test-fast` reaches far fewer.

**What GitHub Desktop and Tower do.** Nothing of the kind: they are no libraries and have no
simulation. The idea is a directed fuzzer's (AFLGo's distance to a target, and the shortest path of
model-based testing tools such as GraphWalker), on the graph of screens the machine already
declares.

**What is recommended.** One round in two is directed: where nothing in view is new, it sends the
action that leads nearest, in the machine's graph of views, to a view where something is still to
be reached, and goes on choosing at random for everything the graph does not say. The person sets
it in the exploration's budget, as one number. With it, GitDesk's seeds 2 to 5 together reach in
600000 messages each what they reach in 900000 without it, and each seed reaches more at every
budget tried. On a small machine built for it, an exploration reaches everything in an eighth of
the messages. A run of every round directed found a point the world names as one no round can
reach, which 900000 random messages a seed had not.

Why: the exploration knows where it has not been and the machine's graph says how to get there;
following it costs nothing a round doesn't spend anyway, and the random rounds stay for the order
of things only chance finds.

**What it costs to undo.** The number in the budget goes; an exploration without it runs as it
runs now. Nothing written on disk, no hook of a world or an app core and no function of the C ABI
changes.

## Decision

1. **The budget of an exploration names how often a round is directed,** `Budget.directed`, one
   round in that many, 0 for none, from the round's last turn on. A turn holds whether it is
   directed (`Known.directed`), so a prefix runs again as it went.
2. **The graph is the machine's, built at compile time:** for each action of each view, the views
   its `do` and its `then` may lead to, through every way of its routes, every end of its
   operations, their error routes, those of the kinds and the machine's, and the views an
   operation asks with; and whether it goes back or home, which the window's stack resolves.
3. **A directed turn sends what leads nearer.** Where no action in view is one the session prefers
   now, it sends, among the actions offered, one that leads to a view fewer actions from one where
   something is not reached yet than the view on top is: the view, an action of it a round prefers,
   or its form valid. The distances are worked out again where the session reached a point new to
   it. The random choice fills in the payload, the edits, the outcomes of effects and every other
   kind of message, as in any round.
4. **GitDesk runs one round in two directed,** and keeps its budget of 900000 messages a seed, so
   its seeds reach more; a later change may lower the budget by a third for the same reach.

## Consequences

- To undo: `Budget.directed` and `Known.directed` go, with the graph and the choice of
  `Simulator.toward`; GitDesk's budget loses the number. Nothing kept on disk changes: a kept
  history holds the turns, and a turn that is directed is one more field of what it knew.
- A directed round takes another course than a random one of the same seed, so the seeds of the
  suite reach other points and a run of the day finds other things; a seed's course stays fixed.
- The run gets cheaper: a directed round replays less of its prefix, and the 900000 messages a seed
  took 163 s instead of 200 s, and 595 s of CPU instead of 707 s, in `ReleaseSafe`.
- What the graph can't plan stays to chance: an action withheld by a condition on the way, an
  effect that must end with an error for its route, and a reason an action is withheld for, which
  only a state of the world gives. Most of what no seed reaches is of these kinds (below), so
  directed rounds even the seeds out more than they reach the last points.

## Considered options

- **Every round directed.** Reaches 600000 messages' points as one in two does, and found the point
  named as unreachable; refused as the default, since a round that only heads somewhere leaves the
  order of things, a stale report, a quit during a call, to the rounds that remain. One in four
  reaches about what one in two does (below).
- **Aiming the outcome of an effect at the error a route needs,** so a path can go through an error
  route. Left for the build: the simulator fails an effect with an error never tried already, and
  the graph names the error of each route, so the step is small; the spike did not try it.
- **A path through a condition's reason,** planned by which values of the state a condition reads.
  Refused for now: the graph doesn't know which action sets a value; the issue that a machine
  declares how values of its state go together (5dbcb3c) would tell it.
- **Weighing prefixes by their distance to what is left,** in place of a directed turn. Refused:
  the prefixes are weighed by rarity already, and a round from a rare prefix still wanders after
  its first message, which is where the spike's machine loses its state.

## Left open for the build

- How a directed round treats a closing window and an app action, which the spike leaves to chance.
- Whether the brief exploration of `test-fast` is directed too, and the budget of the suite.
- A test of the library's in place of the spike's, and the line of `uim/docs/simulation.md`.

## In the code

- **The library:** `uim/src/sim.zig`: `Budget.directed`, `Known.directed`, the graph
  (`action_reach`), `Simulator.toward` and its use in `pickSend` and `weights`.
- **GitDesk:** `test/simulation_seeds.zig`, the budget; `docs/architecture-simulation.md`.
- **The docs:** `uim/docs/architecture.md`, section 5.1, directed rounds; `uim/docs/simulation.md`,
  section 4.

## Tried

The spike, `uim/test/directed_spike_test.zig` of commit 337e819e, whose machine
[`uim/test/directed_test.zig`](../../uim/test/directed_test.zig) holds with a call on the way, builds directed
rounds behind `Budget.directed` and tries them on a machine whose action `fire` needs a state that
one view sets and five distractions in each of four views on the way clear. Seeds 1 to 8 reach every
point in 52860 messages at random and in 6265 with one round in two directed; with 3000 messages
each, 2 of them fire at random and 8 directed.

On GitDesk's machine (2877 points) the spike ran `zig build test-sim-daily -Dseeds=2,3,4,5`, in
`ReleaseSafe`, with the budget's `total_messages` and `directed` set by a change of
`test/simulation_test.zig` that was not kept. Points each seed reached, and all four together:

| messages a seed | directed | seed 2 | seed 3 | seed 4 | seed 5 | mean | together |
|----------------:|---------:|-------:|-------:|-------:|-------:|-----:|---------:|
| 100000 | none | 2157 | 2064 | 2097 | 2174 | 2123 | 2512 |
| 100000 | 1 in 2 | 2203 | 2136 | 2180 | 2078 | 2149 | 2533 |
| 300000 | none | 2634 | 2655 | 2410 | 2601 | 2575 | 2759 |
| 300000 | 1 in 2 | 2602 | 2720 | 2452 | 2667 | 2610 | 2798 |
| 600000 | none | 2750 | 2756 | 2707 | 2762 | 2744 | 2821 |
| 600000 | 1 in 4 | 2760 | 2760 | 2799 | 2793 | 2778 | 2830 |
| 600000 | 1 in 2 | 2783 | 2793 | 2740 | 2775 | 2773 | 2831 |
| 900000 | none | 2791 | 2775 | 2791 | 2784 | 2785 | 2831 |
| 900000 | 1 in 2 | 2807 | 2807 | 2801 | 2791 | 2802 | 2834 |

Together the seeds reach with one round in two directed in 600000 messages what they reach in
900000 at random; each seed reaches the mean of 900000 random messages at about 720000. One run per
row: at 300000 messages the seeds differ by up to 245 points, at 600000 by up to 55, so a
difference of ten between two rows is within chance. What
900000 messages miss, directed or not, is mostly reasons (36 of 43), then error routes of the
operations, stale reports and closing a window. With every round directed, the run of 600000
messages ended at a violation: the reason `.rebasing` of `canCreateBranch` in the Stashed Changes
view, which the maker names as one no round can reach, is reached after a reorder fails with
`Git.Failed` and leaves a rebase that waits, and the stash is then selected (issue 15234af).

## Relations

- Answers the issue f2aee76, "An exploration has rounds that follow the shortest path to a point
  not yet reached".
- Impacts 0e72371, "Seeds of the exploration reach uneven numbers of points": directed rounds raise
  the seeds' counts and keep their spread.
- Impacted by 5dbcb3c: a machine that declares how values of its state go together would let a
  path plan through a condition.
- Impacts 3c78237: a point stated as sometimes so has no edge of the graph, and stays to chance.
