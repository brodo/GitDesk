# The simulator keeps the prefixes that ended with new values

An exploration keeps a prefix where a round reached a point first, or first made an action
available that was never sent
([ADR 0069](0069-the-simulator-explores-from-the-prefixes-that-reached-something-new.md)). A
state that makes no point reachable yet looks to it like every other: a prompt turned off in
the settings, an amend begun, a commit with a tag selected. The points left after an
exploration of GitDesk are mostly behind such a state and a few messages more. A condition
names the variables it reads
([ADR 0077](0077-a-condition-names-the-variables-it-reads.md)), so the simulator can tell
which values of the state make a difference to the machine.

- **A condition has an input: what it reads of the view and of the state, where that has few
  values.** The view, and each value of the state that is a `bool`, an exhaustive enum or an
  optional of one, that the condition reads, in its order. An input with more than
  `uim.compile.tried_values` (1024) combinations of values, or with none of these variables,
  is left out; conditions that read the same have one input. A param, the params, the live
  state whole, the payload, the context and the error are not read: their values are many, or
  only a route has them. GitDesk's conditions have 31 inputs with 257 combinations.
- **The simulator reads the inputs after every message of an exploration,** from the live
  state and the top view, as it reads the actions available there.
- **A message that first ends with a combination of values of an input ends a prefix.** Each
  combination has one, replaced by a shorter one that ends with it later, and never dropped:
  the corpus holds at most one prefix per combination beside those of the points. A round that
  meets a combination no round met is not fruitless, as one that reaches a point first is not.
- **A prefix kept for values weighs as any other.** It weighs 1024 and what the actions
  available at its end add; the combination adds nothing. ADR 0069's weighting is unchanged.
  An action whose route has a way no round took weighs as one never sent
  ([ADR 0095](0095-an-action-counts-as-never-sent-while-its-route-has-a-way-not-taken.md)):
  a prompt turned off is a combination of values, and sending the action again from there takes
  the other way.
- **A replayed prefix ends with its values again,** first at its last message: anything else is
  a violation, as a point not reached again is.

## Measurements

GitDesk's points reached with 2000 rounds of 20 messages, after the points that can't hold
were ruled out (ADR 0077: 1411 points). Each seed's course moves with any change, so one seed
says little: a seed's count varies by about 4.5 between changes that do nothing on average. The
acceptance is the mean of seeds 1 to 8, checked against seeds 9 to 80.

| | seeds 1–8 | mean 1–8 | mean 1–40 | mean 41–80 |
|---|---|---|---|---|
| Without values | 1393 1398 1391 1397 1396 1396 1385 1393 | 1393.6 | 1393.1 | 1393.2 |
| A prefix per new combination | 1396 1399 1394 1402 1402 1392 1394 1397 | 1397.0 | 1396.0 | 1394.7 |

An exploration takes the same time within the noise of the measure (0.72 s against 0.74 s for
2000 rounds, built with `ReleaseSafe`); GitDesk keeps about 250 prefixes more, beside some
3000, and its corpus grows by a few percent.

## Considered options

Each measured as in the table, means of points reached; the choice above is 1397.0 on seeds 1
to 8 and 1396.0 on seeds 1 to 40.

- **A combination weighs by how seldom a message ended with it,** `2^20 / (1 + count)`, with the
  prefixes kept as above: 1394.9 on seeds 1 to 8, 1395.2 on seeds 9 to 40; `2^16`: 1392.0;
  `2^22`: 1394.9; `2^24`: 1395.0. Without the prefixes for values, `2^20`: 1395.0 and 1393.8.
  The weight pulls rounds to the states seldom met, most of which lead nowhere new.
- **A round that only meets a new combination counts as fruitless:** 1395.5 on seeds 1 to 40.
- **The inputs without the view:** 1395.4 on seeds 1 to 40, 1393.7 on seeds 41 to 80. A flag
  that matters to an action in one view is met in another view first.
- **Each variable on its own,** not a condition's combination: 1394.5 on seeds 1 to 40. With
  both: 1395.8, as without them.
- **Aim:** for each point not reached whose condition reads only such values, an action's
  `when` or the cases of a route up to one, give the prefixes at whose end it holds a weight
  that they share, more the fewer moves between views (seen in earlier rounds) they are from
  where the action is, or from a view whose action goes to the route. With the prefixes for
  values, on seeds 1 to 40: `2^18`: 1396.4; `2^20`: 1395.9; `2^24`: 1393.2; `2^28`: 1307.3;
  each prefix the whole weight in place of a share, `2^20`: 1335.9; only route cases, `2^22`:
  1393.8; only actions, `2^22`: 1394.5; without the prefixes for values, `2^24`: 1390.4. No
  better than without it at any strength, and an exploration takes 75 % longer or more. Most
  points left need a condition and something besides it: a form that turns invalid under a
  dialog, an effect that ends with a result after an amend, a menu opened on a tagged commit.
  A weight on the condition alone sends rounds to prefixes whose condition already held
  without that.
- **Values of a param, a string or a list,** or their presence: a param's values are paths and
  hashes, and a condition that reads one reads whether the view holds it, which its point
  already says.

## Consequences

- `uim/src/sim.zig` has the inputs of the conditions, reads them after each message of an
  exploration, and keeps a prefix for each combination met first; `uim/src/compile.zig` has
  `valueCount`, `valueAt`, `valueIndex` and `conditions.kindOf`.
- `uim/test/sim_test.zig` explores a machine whose action needs a dial turned five steps
  without a step back, which random sessions of as many messages don't do and an exploration
  that keeps only the prefixes of points doesn't in as many rounds.
- `uim/docs/architecture.md` §5.1 and `docs/architecture.md` §5.1 describe the prefixes for
  values, and ADR 0069 names them.
- `test/simulation_test.zig` keeps its seed and budget; seed 2 reaches 1399 of 1411 points in
  place of 1398, and its list of points the budget leaves out changes as the course of its
  rounds moved.
