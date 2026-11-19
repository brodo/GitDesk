# The ways of a route are tried, and a project names the points no round can reach

An action that leads to a route counts as never sent while a way of the route was never taken
([ADR 0095](../0095-an-action-counts-as-never-sent-while-its-route-has-a-way-not-taken.md)).
In `uim/src/sim.zig`, `leads_to` holds for each action point the cases and the `otherwise` of
every route its `do` goes through before a view is shown or an operation runs (`routePoints`,
through `.route` and `.replace`). While one of them is a point no round reached,
`Explorer.leadsOn` is true, and:

- `Explorer.wants` puts the action among those that come first wherever it is available
  (`Simulator.pickSend`, `fresh`), in every round of every seed;
- `Explorer.worths` gives it its full worth at the end of a prefix where it is available, and
  `Explorer.weight` never lets a prefix forget it.

So a way no round can take keeps its action first for good: it is sent before the actions of
the menu and the global ones, again in each round that reaches its view, and the prefixes that
end where it is available keep their weight. Its point is missed, which the project lists, and
an exploration with a point it misses runs every round of its budget: `explore` goes on while
`ex.count() < points.len`. A way that one action can't take and another can is paid for until
the other takes it: `leads_to` is of each action, and the point of a way is of the machine.

The library doesn't try a route's conditions. `trial` (`uim/src/compile.zig`) tries a condition
only in a view it is given, and `routeCase` calls `holds(c.when, .route, null, cx)`, with none.
`Runtime.resolveTarget` takes the first case whose condition holds, with the top view, the
action's context and the constants of the ways taken before it, the payload and the error; a
`replace` pops the top view first where it is not a main view.

What the machine says:

- **From an action of a view,** the route sees that view on top, where no `replace` on the way
  popped it, and the constants set on the way. Each case's condition can be tried in order over
  the values of the rest of what it reads, as ADR 0077 tries an action's condition
  ([ADR 0077](../0077-a-condition-names-the-variables-it-reads.md)): a way is taken from there
  where some combination makes it the first that holds, the `otherwise` where none holds. A
  spike outside the repository tries a route of four cases over a three-valued enum, a flag and
  the view, at compile time: the case after one that always holds, and the `otherwise`, are
  taken by no combination, and a case that reads the view is decided by the view of the action.
- **From another place,** an operation's `then`, an error route or the start, the view is any,
  or none.
- `uim/test/many_actions_machine.zig` has a route of 1099 cases whose condition holds for no
  values, then one that always holds: none of the 1099 and not its `otherwise` can be taken.

What the machine doesn't say: a way the app core keeps out, as a combination of flags it never
makes, or one whose conditions read a value of many values, such as a string of the payload.
A point of another kind is out of reach the same way: GitDesk's test lists `Form.Invalid` of
`Op.Merge` and `Op.CherryPick`, which its app core checks in the message that submits the form.
The exploration learns of none of them: the test lists them and fails on one a round reaches,
after the exploration.

## Decision

- **The library tries the ways of a route.** For each place the route is reached from, an action
  of a view through the routes and the `replace`s its `do` goes through, an operation's `then`,
  its error routes, the machine's error routes and the start: the variables the conditions of
  its cases read are tried over every combination of their values, the view fixed for an action
  where no `replace` popped it and any otherwise, and the constants set on the way fixed. A way
  is taken from there where a combination makes it the first that holds. The values tried are
  those `trial` tries, few for each variable and at most `uim.compile.tried_values`
  combinations; where they are more, each case is tried alone, and a case whose condition holds
  for no values, and every way after one whose condition holds for every value, is not taken. A
  way of a route whose conditions read a variable of many values is taken.
- **A way no place takes has no point,** as an action whose condition can't hold in a view has
  none. `M.conditions` gives the ways each place takes, at compile time.
- **An action leads to the ways it takes:** `leads_to` holds those of its place alone.
- **A project names the points no round can reach** by what its app core does: its maker
  declares them, `pub const never = [_]S.Point{ … }`, and `explore` reads them at compile time.
  A value that is not a point of the machine, or is named twice, doesn't compile. A maker
  without `never` names none.
- **An exploration takes a point named as settled:** where the explorer asks whether a point was
  reached to choose what comes first (`Explorer.reached`, `reachedAt`, `leadsOn`), a point named
  counts as reached, so an action that leads to a way named is not first for it. The exploration
  ends once every other point is reached. `Coverage.missed` leaves the points
  named out. A round that reaches one is a violation, with its steps, which `shrink` shortens.
- **One mechanism for what no round can reach, in two places.** What the machine says makes no
  point: an action whose condition can't hold in a view, a way no place takes, and, in
  [the proposal on sources and effects](a-source-says-how-many-runs-it-has-and-an-effect-whether-it-ends-its-call.md),
  a source of one run on twice and a report late for an effect that ends its call. What only
  the app core keeps out, the project names in `never`.

In GitDesk:

- **Its maker names `Form.Invalid` of `Op.Merge` and `Op.CherryPick`.** Without the proposal on
  sources and effects, it names the 12 points of the sources on twice and the late reports too,
  14 in all.
- **`test/simulation_test.zig` keeps its list of the points its budget leaves out,** with no
  list of those no round can reach, no test that they are points of the machine and no replay of
  one a round reached.
- **Its exploration ends early:** each seed ends once it reached every other point, where it now
  runs its 4000 rounds.
- **No point of its routes goes:** its seeds take every way of every route, and a way taken is a
  way some place takes. Which actions the trial takes out of `leads_to`, where a case reads the
  view, is not counted here.

## Considered options

- **As it is.** A way no round can take keeps its action first in every round, the project
  lists the points no round can reach, and an exploration with one runs every round.
- **The trial alone.** A way the app core keeps out keeps its action first, and the exploration
  still runs every round.
- **The list alone,** with no trial. A way the machine shows can't be taken is listed by hand,
  and an action that can't take a way another action takes is first until the other takes it.
- **An action gives up on a way after it was sent so many times without taking it.** A rare
  way, which ADR 0095 is for, would be given up on as one that can't be taken.
- **A way no place takes doesn't compile.** ADR 0077 makes no error of an action whose condition
  can't hold in a view, a route reached from several places has ways only some take, and an
  error would follow from the function of a condition, which can change without the machine.
- **A case declares that no round takes it.** A case the app core never lets hold is one the
  machine needn't have; where it is kept for a state that can come, a round can take it.
- **`never` as an argument of `explore` or a field of `Budget`.** A list at run time is checked
  when the exploration runs, not when it compiles, and `Budget` says how much to run, not what
  can be reached.
- **A point named and reached is recorded in `Coverage`,** as the test checks now. The test
  would replay its prefix itself; a violation is shrunk, and the exploration stops on it.
- **The points named leave `points`.** A round that reaches one could not be told.

## Consequences

- To undo: the trial and `never` go, every way has a point again, and the project's test lists
  what no round can reach. Not hard: the C header, the format of a log, the settings a shell
  passes and what a world implements don't change. A maker's `never` is a declaration of the
  project's test.
- `uim/src/compile.zig`: the ways each place of a route takes, from `trial`'s values, with its
  own limit of branches
  ([ADR 0134](../0134-the-library-checks-routes-in-one-pass-and-raises-the-branch-limit-its-own-work-needs.md));
  the work grows with the places, the cases and the combinations, beside TODO.md's entry on
  compile-time work that grows faster than the machine.
- `uim/src/sim.zig`: `layout`, `points` and `pointIndex` leave out a way no place takes;
  `routePoints` gives the ways of an action's place; `explore` reads the maker's `never`, the
  explorer counts those points as settled where it reads what was reached, its loop ends without
  them, `Coverage.missed` leaves them out, and reaching one is a violation.
- `uim/test/`: an exploration of a machine with a way one action takes and another can't, and a
  way none takes; a maker that names a point, which a round never seeks and which ends the
  exploration early; `test/refused/` gains a maker naming a value that is not a point and one
  naming a point twice. The points of `many_actions_machine.zig` lose 1100 ways.
- `uim/docs/architecture.md` §5.1 says it under the points, the rounds and the coverage;
  ADR 0095's "A way no round can take keeps its action first", and ADR 0180's coverage, where
  the project's test lists the points no round can reach, are brought in line.
- In GitDesk, `test/gitdesk_world.zig`'s `Maker` names the points; `test/simulation_test.zig`
  and `docs/architecture.md` §5.1 change with it. TODO.md's entry "A way of a route that no round
  can take keeps its action first" goes.

Tried first, in a spike outside the repository:

- Trying a route's cases in order at compile time, over a three-valued enum, a flag and the
  view: the ways no combination takes are found, and a case that reads the view is decided by
  the view of the action that leads to it.
- A maker's `never` read through `@TypeOf(maker.*)` at compile time, an absent one read as none,
  and a point named twice refused with a compile error of the library's.
