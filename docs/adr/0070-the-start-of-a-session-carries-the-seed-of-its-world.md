# The start of a session carries the seed of its world

A world answers effects, and a real one does not answer the same way every time: a merge stops
at a conflict or doesn't, an app starts with its welcome finished or not. A world that behaves
at random needs a source for it. A prefix is replayed on a fresh core and must take the same
course ([ADR 0069](0069-the-simulator-explores-from-the-prefixes-that-reached-something-new.md)),
`simulate` runs a seed twice and compares, and `replay` and `shrink` have steps and no seed
([ADR 0012](0012-invariants-checked-by-simulation.md)). So the source is part of the session.

- **The `start` step holds a seed for the world.** `Step.start` is a `u64`. A session that
  replays nothing draws it from the simulator's generator: a random session, and a round of an
  exploration that starts from nothing. A replayed `start` hands over the one it recorded. So a
  prefix, a replay and a shrunk session give the world the seed of the session they come from.
- **A world is told the seed when the session starts.** `World` has an optional hook,
  `begin(seed) !void`, called once, before the runtime's `start`. A world without it behaves
  the same in every session.
- **A world behaves at random by that seed and by nothing else.** It seeds its own generator
  in `begin` and draws from it for the state it starts in and in `execute`, which run again,
  in the same order, when the steps are replayed. `candidates`, and a `fail` that returns null,
  run while a message is chosen and not when its step is replayed: what they do at random they
  work out from the seed, without moving a generator on.
- **`disturb` keeps the seed of its step.** A change from outside is a message of its own, and
  its `notify` step carries what drives it.
- **An exploration starts from nothing more than once.** Every prefix begins with the `start`
  of the round it comes from, so rounds that only replay prefixes meet the worlds of the seeds
  in the corpus. One round in `Budget.starts` (16 unless a project says otherwise; 0 for the
  first alone) starts from nothing, with a seed for the world drawn from the exploration's
  generator. Its prefixes enter the corpus as any others do, when they reach a point first or
  in fewer steps.
- **One seed still drives everything.** The seeds of the worlds come from the generator the
  seed of `simulate` or `explore` starts, so the same seed and budget give the same sessions.

## Considered options

- **A seed for `maker.make()`.** The maker makes the cores of `replay` and `shrink` too, which
  have steps and no seed, so the seed would have to be in the steps anyway.
- **A generator handed to `execute` with each call.** The outcome of an effect would depend on
  which step finished it, and each `finish` step would need a seed of its own to replay.
- **The world reads the simulator's generator.** A replay has none: it runs steps.
- **The world's seed is the session's seed.** Every round of an exploration has a seed of its
  own for its messages, and replays the prefix of another round: the world would start
  differently than it did when the prefix was found.
- **Only the first round starts from nothing.** Every prefix descends from the first round, so
  an exploration would know one world: one starting state, whatever the budget.
- **A hook for the starting state alone.** A world that starts differently and answers the same
  needs the seed once, and one that answers differently needs it later too; one seed serves both.

## Consequences

- `uim/src/sim.zig`: `Step.start` holds the seed, `World.of` takes `begin`, and `Budget` has
  `starts`. `simulate`, `replay`, `shrink` and `explore` keep their signatures.
- `uim/test/sim_test.zig` has a world that behaves by its seed: a seed that runs again takes
  the same course, an exploration meets worlds of several seeds and replays the prefix of each
  to its point, a violation violates again from its steps, and a world that draws from
  elsewhere is reported as two runs that differ.
- A shrunk session keeps the `start` and so the world's seed. What a world draws from a
  generator in `execute` moves when a step before it is dropped, so a world shrinks best when
  it works out what an effect does from the seed and the effect's request.
- GitDesk's fake git starts in a state its seed gives it and lets the commands that can stop at
  a conflict do so, by the seed and what the command names (`test/gitdesk_world.zig`,
  `docs/architecture.md` §5.1).
