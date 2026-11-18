# The simulator explores from the prefixes that reached something new

A random session starts at the first view every time
([ADR 0012](0012-invariants-checked-by-simulation.md)). A view behind four right choices is
reached by few seeds, and each of them spends its messages near the start. Nothing says what a
run of seeds never reached, so a part of the machine no session entered looks the same as one
that holds its invariants.

The machine's tables are complete at compile time, so what there is to reach can be counted, and
a session is already kept as steps that replay without the seed.

- **The machine has points, and the simulator counts the ones a session reached.** A point is
  one thing of the tables that happened, `Simulation(M).Point`, a union named with the machine's
  enums:
  - a view was shown,
  - an action a view accepts was sent there while available, where its condition can hold
    ([ADR 0077](0077-a-condition-names-the-variables-it-reads.md)),
  - a case of a route was taken, or its `otherwise`,
  - an effect was asked for, ended with a result, or ended with an error,
  - a call of an operation ended without an error, or the operation took one of its error
    routes,
  - one of the machine's error routes was taken, by any operation,
  - a task was started,
  - a notification of a kind was sent,
  - a form was valid while its view was the top one.

  `Simulation(M).points` lists them all, built at compile time from the tables.
- **A valid form is a point because of what it makes available.** An action that needs a
  valid form is available only while the form is. The message that first makes a form valid
  is the end of a prefix, where that action is available and was never sent, so a round goes
  on from there.
- **The runtime says which way it went.** A view, an action, an effect and its outcome are seen
  from outside. A case of a route, an error route and the end of a call that needed no effect
  are not, so a runtime takes an optional `probe`, which it tells each case and each error
  route it takes and each call that ends without an error. A runtime without one tells
  nothing: a host and the C ABI set none.
- **A prefix is the steps that first reached a point.** When a message reaches a point no
  session reached before, the simulator keeps the steps up to that message, with their
  deferral decisions, as a prefix. A point has one prefix; a shorter session that reaches it
  later takes its place. The start alone is the first prefix, so the corpus holds at most one
  prefix per point.
- **A prefix is also kept where an action was first at hand.** An action point no session
  reached has a prefix of its own up to the message after which the action was first available
  in that view, and one up to the message after which it was first available in any view,
  each replaced by a shorter one. Both are dropped when the point is reached. `Coverage` lists
  only the prefixes of points reached. So a state that makes a rare action available is kept
  though nothing new happened in it, and a round goes on from there. A prefix kept for several
  points or reasons is kept once.
- **A prefix is also kept where values a condition reads were first met**
  ([ADR 0078](0078-the-simulator-keeps-the-prefixes-that-ended-with-new-values.md)): one per
  combination of the values of a condition's input, and a round that meets one first is not
  fruitless.
- **A round replays a prefix and goes on from its end.** `explore(gpa, io, maker, seeds, budget)`
  runs rounds, for each of its seeds
  ([ADR 0180](0180-an-exploration-runs-several-seeds-at-once-and-a-point-any-of-them-reaches-is-reached.md)). Each makes a fresh core, replays one prefix, sends `budget.messages` random
  messages after it and lets every request finish, with the invariants checked after every
  message as in a random session. `budget.rounds` bounds the rounds; the exploration ends
  before that when every point is reached.
- **The choices follow what is left.**
  - **A prefix weighs what is rare at its end.** The simulator counts, for each action point,
    how many messages ended with the action available in that view. An action available at the
    end of a prefix adds `2^24 / (1 + that count)` if it was never sent in that view, and a
    thirty-second of that for each other view that has a point of it and where it was never
    sent. An action that leads to a route counts as never sent while a way of the route was
    never taken
    ([ADR 0095](0095-an-action-counts-as-never-sent-while-its-route-has-a-way-not-taken.md)). A
    prefix weighs 1024 and what its actions add. So an action available once in a thousand
    messages counts a thousand times as much as one every main view offers, and a state where a
    global action is rare counts toward the menus that offer it too.
  - **A dead end is paid for once.** A prefix is chosen, not a point, and each time its round
    reaches no new point, and meets no new combination of values, its weight is divided by one
    more: the points that share a prefix
    share its record. A prefix after which the session finished, or kept for no point any
    more, weighs nothing.
  - **What was never done comes first after the prefix.** Among the available actions those
    never sent in their view come first, and those that count as such (ADR 0095), a `quit`
    among them, which ends the round, and an
    effect that has not ended with an error is held and failed first, with an error it has not
    ended with.
  - **An edit comes first while it may help.** Where the top view accepts an action that needs
    a valid form and was never sent there, and its form is not valid, an edit of that form
    comes first, before an action that is available and was never sent: the tables say an edit
    is what is missing. After four edits of a round that left the form of that view invalid, it
    no longer comes first there for the rest of the round: a world may have no values that make
    the form valid.
  - **The rest stays random,** so the order of results, the other edits and the changes from
    outside vary as before.
- **An edit may fill the whole form.** An edit of a random session sets one field. In an
  exploration one edit in four sets every field, and three in four where an edit comes first,
  as a user fills a form from top to bottom: each field from what the world says a user could
  pick, and from its type otherwise; a field with nothing to pick is left out. It is an `edit`
  step like any other, so it replays and shrinks as one.
- **A prefix that replays differently is a violation.** Every step of a prefix applies when it
  is replayed, and its last message reaches its point again, makes its action available
  again, or first ends with its values again: the core is deterministic. A step that is skipped, or a point that is not reached, is
  reported as two runs that differ are.
- **A round starts from nothing now and then.** The first does, and one in `budget.starts`
  after it, each with a seed of its own for a world that behaves at random
  ([ADR 0070](0070-the-start-of-a-session-carries-the-seed-of-its-world.md)).
- **A seed drives its exploration.** The choice of prefixes and every message after them come
  from the seed, so the same seed and budget give the same rounds, the same corpus and the same
  result. A violation carries the steps of its round, the prefix and what followed, and
  `shrink` and `replay` take it as they take one of `simulate`.
- **The result says what was not reached.** `explore` returns the violation, if there is one,
  and a `Coverage`: the points reached, with the prefix of each, and the points not reached. A
  project's test says which points it accepts as not reached, as values of `Point`, and fails
  on any other. It lists apart the points no round can reach, with why, and those only the
  budget leaves out. It fails on one of the first that was reached. One of the second may be
  reached: which of them a budget reaches changes with every change to the app core, the
  machine or the simulator.
- **`simulate` stays.** A random session from the start is a round with the first prefix.
  `simulate`, `replay` and `shrink` keep their signatures, and a random session draws from its
  generator what it draws without an exploration: only a round prefers anything.

## Considered options

- **More seeds, or longer sessions.** The messages still spread evenly over the views near the
  start, and still nothing says what was never reached.
- **Points seen from outside only.** Views, actions and effects need no probe. A route and an
  error route are where a machine branches, and a case nobody took is what the count is for.
- **Coverage of the code,** as a fuzzer instruments branches. It follows the compiler and the
  build, not the machine, and a branch says nothing a reader of the machine file can look up.
- **A prefix per state of the core.** The live state and the world are unbounded, so the corpus
  is too, and two states that differ in a commit message count as two places. The tables are
  finite and name what a reader knows.
- **Points of the project,** from a hook of its `World`, such as a repository in a conflict.
  What the world can be is not part of the machine, and a project that needs such a state
  reached states it as an invariant's precondition or writes a journey.
- **A snapshot of the core in place of a replay.** A core, its app core and its world would
  each need a copy that shares nothing. A replay costs the length of the prefix, in a core that
  runs a message in microseconds, and checks that the core is deterministic on the way.
- **Shrink a prefix when it is kept.** Each shrink replays the prefix many times, for every new
  point. A shorter session that reaches the point replaces the prefix for nothing.
- **Fail the test below a share of the points.** A number hides which points are missing, and
  a new view lowers it without anyone deciding to leave the view out.
- **Only weights for the actions, no prefixes.** A session that prefers what is new still
  starts at the first view and has to find its way back with every seed.
- **A point for an invalid form.** Most forms open invalid, so the point is reached by opening
  the view, which is a point already, and its prefix ends where nothing new is available: it
  steers nothing.
- **A hook of the `World` that tells the simulator about forms,** such as which fields an
  action needs. The tables already say which action needs a valid form and which form its
  view has, and the event says whether the form is valid.
- **An edit that fills the whole form every time.** A form that turns invalid again when one
  field changes is a case of its own, and so is one that is valid with a field left as it was.

The numbers below are GitDesk's points reached, the mean of seeds 1 to 8 with 2000 rounds of
20 messages; the choices above reach 1394.3.

- **Rarity with prefixes kept only for points reached.** 1381.6: a point left unreached was an
  action available at no message end in its view, so no prefix ended where it was.
- **A prefix chosen once per point it has.** 1381.1 against 1380.9 once per prefix: no gain.
- **An action's worth split among the prefixes that offer it.** 1391.6 against 1390.8: noise.
- **The never-sent action seen least often sent first.** 1385.0 against 1390.8: it is often one
  no value can be made for.
- **A send first after the prefix** whenever a never-sent action is available. 1391.8 against
  1390.8: noise.
- **A larger share for another view, or one without rarity.** A quarter: 1354.1, the global
  actions of every menu outweigh what is rare; a constant share: 1387.0 against 1395.5.
- **Counting only the messages after the prefix,** not those replayed. 1391.5 against 1393.9:
  noise, and a prefix replayed often with its actions unsent should weigh less.

## Consequences

- `uim/src/sim.zig` gets `Point`, `points`, `Coverage`, `Budget` and `explore`, and
  `uim/src/runtime.zig` the `probe`. `uim/test/sim_test.zig` explores a test machine with a
  view behind several choices, which random sessions of the same number of messages don't
  reach, one whose core answers a prefix differently the second time, and one with a dialog
  whose form has four required fields, which random sessions of the same number of messages
  open and don't fill in, also with a world that has no values that make it valid. It explores
  a machine whose global action is available only in a world one seed in eight starts, and
  whose menu has a door chain behind that action.
- `test/simulation_test.zig` explores GitDesk with one seed and a budget in place of 30 seeds of
  300 messages, lists the points it accepts as not reached, and prints the others with the
  violation's steps when it fails.
- A point GitDesk's fake git can't reach is listed in the test until the world can: the list
  is what the simulation leaves out.
- A new view, action, route case or effect fails the test until a round reaches it or the test
  accepts it.
- `uim/docs/architecture.md` §5.1 and `docs/architecture.md` §5.1 describe points, prefixes and
  rounds, and [ADR 0012](0012-invariants-checked-by-simulation.md) names exploration beside
  the random session.
