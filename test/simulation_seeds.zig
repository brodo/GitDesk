//! The fixed seeds of the simulation and the budget of each: those of the exploration of
//! test/simulation_test.zig and of the sessions through a host of test/hosted_simulation_test.zig,
//! which the probe for a planted fault runs too (test/mutant_probe_test.zig). They are fixed, so
//! that a run of `zig build test` repeats.

const world = @import("gitdesk_world.zig");
const S = world.S;

/// The seeds of the exploration `zig build test` runs, each on a thread of its own, and the budget
/// of each (docs/adr/index.md#0180). Each round leaves out features of its own, one in three none
/// (`uim.sim.Swarm`): such a round runs longer, as it leaves out `app.quit` and the actions that
/// leave a view, and reaches more in fewer rounds.
/// The budget is in messages, those a round replays up to its last turn too, so each seed takes
/// about as long: in rounds, a seed whose prefixes are long takes twice as long as the others. No
/// seed comes to the rounds. `zig build test -Dthin=N` prints the points fewer than N seeds
/// reached, and the rounds and messages of each seed. 900000 messages a seed, in 6624 to 8356
/// rounds, reach 2304 to 2314 of the 2360 points, 2333 together, in 566 s and 2014 s of CPU in
/// Debug on 8 cores, and in 79 s and 249 s with `-Doptimize=ReleaseSafe`
/// (docs/adr/0243-the-simulation-runs-through-the-host-alone.md).
/// One round in four is replayed through its message log on a fresh app core
/// (docs/adr/0249-a-value-says-what-a-log-holds-of-it.md): a replay costs about what its round
/// does, as the brief exploration takes 14 s with none, 17 s with one in four and 27 s to 30 s
/// with every round, so one in four adds about a fifth.
/// One round in two is directed (docs/adr/0282-an-exploration-has-directed-rounds.md): where
/// nothing in view is new, it heads by the machine's graph for a view where something is left.
/// Together the seeds reach so in 600000 messages what they reach in 900000 at random, and a
/// directed round replays less of its prefix, so the run is cheaper too.
pub const seeds = [_]u64{ 2, 3, 4, 5 };
pub const budget: S.Budget = .{
    .rounds = 20_000,
    .messages = 100,
    .total_messages = 900_000,
    .directed = 2,
    .replay_every = 4,
};

/// The seeds of the sessions through a host, 1 to `sessions`, and how many messages each chooses
/// before it sends a quit of its own. A session chooses `app.quit` once in `quit_weight` sends of
/// an action (docs/adr/index.md#0202): it runs a few hundred messages, and some reach their
/// budget.
pub const sessions = 128;
pub const session_budget = 400;
