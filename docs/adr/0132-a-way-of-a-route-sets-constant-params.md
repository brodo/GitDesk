# A way of a route sets constant params

An action's `params` add constants to its context, which the views and operations it leads to
take as their params where they declare them
([ADR 0009](0009-views-and-operations-declare-their-params.md),
[ADR 0049](0049-a-constant-sets-a-param-a-blocking-request-is-in-running-and-a-core-serves-one-window.md)).
A route only chooses: its cases set nothing. So a param that one way of a route needs sat on the
action, and every way of it carried the param. GitDesk's `publishBranch` tells the repository
settings that they were opened to give the repository a remote
([ADR 0121](0121-the-repository-settings-start-with-what-the-repository-has.md)); only the case
of `RemoteAction.Route` and `Push.Route` that leads there needs it, yet it sat on the actions
`remote.primary` and `remote.push`, and the context of every fetch, pull and push they lead to
held it.

- **A case of a route has `params`,** constants as an action's are: `.params = .of(.{
  .publishBranch = true })`. A route has `otherwise_params` for its `otherwise`.
- **The way taken adds them to the context.** When the runtime takes a case, or the
  `otherwise`, it merges its constants into the action's context, and what follows reads that
  context: the view or the operation the way leads to, the routes after it, and an operation's
  `then` and error routes. Later ones win, as they do in an action's context, so a case's
  constant wins over the action's constant and the payload's field of the same name.
- **Constants only.** A constant is known when the machine is compiled, so the checks know what
  each way supplies; a constant sets a value, never null.
- **The checks follow each way with what it sets.** A required param counts as supplied on a
  way if the sender supplies it or a case or an `otherwise` on the way sets it: the check of
  params follows each way with what it was given so far, and a way that reaches a view, a route
  or an operation with less than one before it is followed again from there. A constant of a
  way names a param some view or operation declares, and is not null; the compile error names
  the case, such as `routes.Pick.cases[0]: the constant "id" is null; a constant sets a value`.
- **The tables don't change.** `M.routeConstants(route, case)` is the context a way adds, with
  `case` null for the `otherwise`, built at compile time from the machine as
  `M.actionConstants` is.

In GitDesk:

- `remote.primary` and `remote.push` set no param. The case `hasNoRemote` of
  `RemoteAction.Route` and of `Push.Route`, which leads to `Op.LoadRepositorySettings`, sets
  `publishBranch`, and the settings dialog its `then` opens holds it.

## Considered options

- **Values from the payload,** a case that sets a param to a field of the payload. A field of
  the payload already enters the context by its name; the case would only rename it, which
  [ADR 0049](0049-a-constant-sets-a-param-a-blocking-request-is-in-running-and-a-core-serves-one-window.md)
  refuses for an action: a second way for a param to enter a context, under another name.
- **Values from the state,** a case that sets a param to a value of the live state. A param
  would copy the model when the route is taken, and a view model, a condition or `prepare`
  reads the model itself; what the copy said would go stale while the view is open, and the
  checks could not say whether it is ever null.
- **Params on every target,** `.to(.Name)` with constants, on a case, an `otherwise`, a `then`,
  an error route and a `requires`. Every place that leads somewhere would supply params, and the
  checks would follow each; an operation's `then` and error routes lead on with the context of
  the action already. A route is where a way is chosen, so it is where a way says more.
- **A case without an `otherwise` of its own,** constants on the cases only. A machine whose
  `otherwise` needs a param would write a case whose condition always holds; the `otherwise` is
  a way like a case.
- **The `otherwise` as a struct of a target and its params.** Every machine's routes would
  change for a field most leave out; `otherwise_params` beside it leaves them as they are.
- **Leave it on the action,** as it was. Every call the action leads to carries the param, and
  a reader of the machine finds the param far from the one way that needs it.

## Consequences

- `uim/src/def.zig`: `Case.params` and `Route.otherwise_params`. `uim/src/compile.zig`:
  `routeConstants`, and the check that a constant of a way names a param that is declared.
  `uim/src/check.zig`: no constant of a way is null, and the check of params follows each way
  with what it supplies. `uim/src/runtime.zig` merges the constants of the way it takes.
- `uim/test/check_test.zig` checks a required param a case supplies and its `otherwise` doesn't,
  one both supply, one through an operation's `then` and a second route, a way that reaches a
  node with less than one before it, and a null constant of a case and of an `otherwise`;
  `uim/test/runtime_test.zig` that a view gets the param of the way taken and that a case's
  constant wins over the action's and reaches an operation.
- `uim/docs/ui-machine-format.md` §3.2, §4 and §9 say what a way of a route sets.
- ADR 0121 says the case of the route sets `publishBranch`.
