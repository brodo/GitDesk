# An action counts as never sent while its route has a way not taken

An exploration weighs a prefix by the actions available at its end, and prefers, after it, the
actions never sent in their view
([ADR 0069](0069-the-simulator-explores-from-the-prefixes-that-reached-something-new.md)). Once
an action was sent in a view, its point is reached, and it adds no more than a thirty-second for
the views where it was never sent. An action that leads to a route takes one of its ways, a case
or the `otherwise`, by the state when it is sent. The first time it is sent takes one way; the
others need it sent again in another state, and nothing weighs that. In GitDesk, the menu of a
worktree has `worktree.remove`, which goes to `Prompt.RemoveWorktree`: it asks while the prompt
is on, and removes the worktree at once otherwise. The prompt is on when a session starts, so
the first round that sends it asks; a round that turns the prompt off and then sends it from
that menu, among the menu's other actions and the global ones, is rare. Seed 2 of
`test/simulation_test.zig` reached every point but that `otherwise`.

- **An action that leads to a route counts as never sent while a way of it was never taken.**
  For each action point, the machine's tables say the routes its `do` goes to before a view is
  shown or an operation runs, through a route's cases and its `otherwise` and through a
  `replace` (`leads_to`, built at compile time). While a case or the `otherwise` of one of them
  is a point no round reached, the action adds to the weight of a prefix at whose end it is
  available as an action never sent in that view does, and it comes first among the actions
  available after the prefix as such an action does. The weight of a prefix forgets an action
  only once it was sent in every view that accepts it and its routes took every way.
- **Nothing else changes.** An action never sent in a view weighs and comes first as before;
  the share for the other views counts the views where it was never sent; the choice of `send`
  over the other kinds of message, and the edit that comes first where an action needs a valid
  form, read only whether an action was never sent. The points, the prefixes and their reasons
  are those of ADR 0069 and
  [ADR 0078](0078-the-simulator-keeps-the-prefixes-that-ended-with-new-values.md).
- **An action leads to the ways it takes from its view, and a way no round can take is not
  sought.** The library tries the ways of each route from each place it is reached from, and a
  way no place takes has no point; a point the project names as one no round can reach counts as
  reached
  ([ADR 0205](0205-the-ways-of-a-route-are-tried-and-a-project-names-the-points-no-round-can-reach.md)).

## Measurements

GitDesk with 4000 rounds of 80 messages, 1414 points of which two no round can reach
(`Form.Invalid` of `Op.Merge` and `Op.CherryPick`): the most a seed reaches is 1412. Built with
`ReleaseSafe`, an exploration of one seed takes 3.3 s with and without the change.

| | seed 2 | seeds 1–8 | mean 1–8 | mean 1–40 | seeds of 1–40 at 1412 |
|---|---|---|---|---|---|
| Without | 1408 | 1412 1408 1408 1407 1410 1411 1412 1407 | 1409.4 | 1410.15 | 13 |
| With | 1412 | 1411 1412 1412 1412 1412 1410 1412 1412 | 1411.6 | 1411.85 | 35 |

Without the change, the points seeds 1 to 40 leave out are mostly the two ways of
`Prompt.RemoveWorktree` (21 seeds), an amend that ends and its case of `Commit.Route` (7), and
the ways of `Amend.Route`, one of which is the dialog that says an amend needs a force push (4);
with it, the routes' ways are all taken, and an amend that ends (2), a reset to a commit (1) and
`Form.Invalid` of a commit under its confirmation (2) are what is left.

## Considered options

Each measured as in the table.

- **Only the weight,** with the actions after the prefix chosen as before: 1410.6 on seeds 1
  to 8, 1410.90 on seeds 1 to 40, 16 seeds at 1412. A prefix that ends where the action is
  available is chosen, but the action is then one among those of the menu and the global ones.
- **The weight, first place, and `send` preferred over the other kinds of message** while such
  an action is available, as for one never sent: 1411.70 on seeds 1 to 40, 32 seeds at 1412.
- **Following an operation's `then` and its error routes too.** What a call does after the
  action is sent depends on how its effects end, which the simulator chooses, not on the state
  when the action is sent; their routes are taken by the calls of any action that leads to the
  operation.
- **A weight on the state a route's condition reads,** as ADR 0078's considered "Aim": it sends
  rounds to prefixes whose condition holds without the action at hand.

## Consequences

- `uim/src/sim.zig` has `leads_to` and `Explorer.leadsOn`; `worths`, `weight` and `pickSend`
  read it, through `Explorer.wants` for the actions that come first.
- `uim/test/sim_test.zig` explores `machines.prompted`, a menu whose `go` asks while a switch is
  on and opens a vault otherwise: with seed 1, 40 rounds of 20 messages open the vault, which
  they don't without the change, and seeds 1 to 40 all do, against 28 of them without.
- `uim/docs/architecture.md` §5.1 and `docs/architecture.md` §5.1 say so, and ADR 0069 and ADR
  0078 name it.
- `test/simulation_test.zig` keeps its seed and budget; seed 2 reaches every point but the two
  no round can reach, and its list of points the budget leaves out is empty.
