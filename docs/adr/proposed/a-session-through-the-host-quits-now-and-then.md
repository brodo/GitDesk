# A session through the host quits now and then

A session through `uim.Host` (`Simulation(M).simulateHosted`,
[ADR 0201](../0201-a-random-session-runs-through-the-host-with-the-world-on-its-threads.md))
chooses `quit` like any action of the view, and ends at the `finished` that follows it. The
simulator's choosing sends an action of the view as `simulate` does: it shuffles the actions
available and sends the first it can make a payload for, so `quit` comes first once in as many
sends as the view offers actions. GitDesk's views offer `app.quit` on every view among a few
dozen. Of 416 sessions of GitDesk with a budget of 300 messages, half ended within 7 messages,
nine in ten within 23, the longest after 73, and none reached its budget.
`test/hosted_simulation_test.zig` runs 512 seeds, in a second or two, to make up for it; but a
short session reaches few of the states a long one does, where a quit while calls run, a change
from outside between the stages of a command, or a result that comes after the user moved on
show their orders.

ADR 0201 refused keeping `quit` for the end of a session, never chosen: a quit while calls run
on threads is what the host's quit is for.

## Decision

- **A session through a host chooses `quit` once in `quit_weight` sends**, among the actions of
  the view, and as the simulator chooses any other action otherwise: a session of a few hundred
  messages quits about once, at a time of its choosing, with calls in flight or none, and sends
  a quit of its own when its budget is sent, as now.

## Considered options

- **As now, with many seeds.** Most sessions are a start, a few actions and a quit.
- **A quit only at the end of the budget.** Refused in ADR 0201.
- **A quit chosen with a weight of its own among the kinds of message** (`send`, `edit`, …): the
  same effect, with a kind that isn't a message of its own.

## Consequences

- To undo: the weight goes from `uim/src/sim.zig`. Nothing else changes: no header, log,
  setting a shell passes or `Point`.
- `test/hosted_simulation_test.zig` runs fewer seeds of a few hundred messages each, in the same
  time or less.
