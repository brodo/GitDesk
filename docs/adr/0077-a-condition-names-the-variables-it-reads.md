# A condition names the variables it reads

A condition is a Zig function of what it may read where it stands: the live state, the top
view, the params, and in a route the payload and the error, in that order, stopping after any
of them. The library calls it and learns nothing else: it can't tell whether a condition reads
a param a view doesn't hold, or holds in some views and in no other. So the simulator has a
point for every action a view accepts, also for one that can never be available there: a
global action on a file in a view that holds no `path`, or one that opens the view it is in.
GitDesk's simulation test accepted 95 such points by hand, and each still added to the weight
of a prefix that ends where its action is available in another view. The next step of the
exploration weighs prefixes by the values of what conditions read, which needs to know what
that is.

- **A machine lists its conditions, each with the variables it reads.**

  ```zig
  .conditions = &.{
      .{ .name = .canPull, .reads = &.{.state(.@"repo.remoteStatus")} },
      .{ .name = .hasPath, .reads = &.{.param(.path)} },
      .{ .name = .notInChangesView, .reads = &.{.view} },
  },
  .holds = conditions,

  pub const conditions = struct {
      pub fn canPull(remoteStatus: RemoteStatus) bool { … }
      pub fn hasPath(path: []const u8) bool { … }
      pub fn notInChangesView(view: View) bool { … }
  };
  ```

  A condition's function is the public function of its name in the namespace `holds`. It
  takes exactly the variables the condition reads, in their order.
- **A variable is one of:** a value of the live state by its path through the state's structs,
  `.state(.@"repo.remoteStatus")`; the live state whole, `.live`, as a `State` or a
  `*const State`; the top view, `.view`, a `View`, or a `?View` in a route; a param of the top
  view by its name, `.param(.path)`, which in a route is the field of the context; the params
  of the top view whole, `.params`, the view's params type in its own action and its
  `requires` and `ViewParams` in a global action; and in a route the context, `.context`, the
  payload, `.payload`, and the error, `.@"error"`. Everything a condition could read before
  stays readable, in every place it could.
- **A parameter has the type of its variable, or `?` of it.** The library builds the arguments
  from the list at compile time. A function whose parameters differ from the variables in
  number or type is a compile error of the machine's checks that names the condition and the
  variable: `conditions.idle: it reads the state sync.status, a Status, but its function takes
  a bool there`. So is a path the state doesn't have, and a param no view, operation or payload
  declares.
- **A condition reads only what its place has.** The context, the payload and the error only in
  a route; no param and no params in a task; no params in a route, which reads the context; in
  a route the view as a `?View`. Anything else is a compile error that names the place, the
  condition and the variable: `tasks.Sync: the condition "hasPath" reads the param path, which a
  task doesn't have`.
- **A param the top view doesn't hold: the condition doesn't hold,** and its function is not
  called. The function's parameter decides what a null param is: a `T` does not hold, a `?T`
  gets the null. So a condition that needs a param takes a `T`, and one that asks whether it is
  set takes a `?T`.
- **A condition that reads nothing but the top view is a constant per view,** worked out at
  compile time wherever the view is known then: in the actions of a view, global ones among
  them, and in its `requires`.
- **A condition that holds for no values of what it reads beside the view can't hold in the
  view.** Where the view is known at compile time, the condition is called with every
  combination of the values of its other variables, if each has few: a `bool`, an exhaustive
  enum, or an optional of one of them. If none holds, it can't hold there. A condition with a
  variable of more values, such as a string, a number, a list or the live state, or with more
  than 1024 combinations (`uim.compile.tried_values`), is taken as able to hold. So
  `stash.show`, whose condition is "there is a stash and the view is not `StashView`", can't
  hold in `StashView`.
- **What can't hold has no point.** An action whose `when` can't hold in a view, by the
  rules above, is never available there: the runtime's availability follows the same rules.
  `Simulation(M).points` has no point for it there, for a view's own action and for a global
  action in each view, so it adds nothing to the weight of a prefix that ends there. The
  simulator checks, as a generic invariant, that no available action is one of them.
- **The compiled machine says what each condition reads.** `M.Condition` is the enum of the
  conditions; `M.Variable` that of every variable a condition reads, named
  `state.repo.remoteStatus`, `param.path`, `view`, …; `M.ValueOf(variable)` the type of a
  variable's value.
  `M.conditions.reads(condition)` lists a condition's variables, `whenOf(view, action)`,
  `requiresOf(view)`, `caseOf(route, case)` and `taskWhenOf(task)` name the condition that
  stands in a place, `canHold(view, source, place)` says whether an action's condition can hold
  in a view, and `valueOf(variable, state)` reads a variable of the state from a live state. A
  simulator and a tool enumerate the variables with their types and read their values.
- **The machine names the functions' namespace, and holds no function.** A function that names
  a type of the compiled machine, such as `View` or `Payload`, can't be a value of the machine:
  the machine would hold the function, whose type needs the compiled machine, which needs the
  machine. Zig reports the loop. A namespace is a type, which the machine holds without reading
  its declarations.

## Considered options

- **The function itself in the condition's entry,** `.holds = conditions.canPull`. A spike
  showed the dependency loop above for every function that takes a `View`, a `Payload` or
  another type of the compiled machine; only conditions on plain state values would compile.
- **The function's one parameter a struct whose fields name the variables,**
  `fn canPull(v: struct { @"repo.remoteStatus": RemoteStatus }) bool`. Refused for the list in
  the machine: a reader of the machine sees what each condition reads where the conditions are
  named, and the function stays a function of plain values.
- **Positional arguments,** the state, the view, the params, the payload and the error in that
  order. The library can't tell what a condition reads, so it can't rule a point out or name a
  variable, and a condition takes the whole state for one flag.
- **Reads inferred from the function.** Zig has no parameter names at compile time, and two
  values of one type, such as two flags of the state, can't be told apart by their types.
- **A `T` parameter that holds for a null param,** or a null that fails the call. A condition
  that needs the param would have to take a `?T` and say so in its body; the parameter's type
  already says it.
- **A condition tried only where it reads nothing but the view.** A condition that reads a
  flag beside the view, as `stash.show`'s does, keeps a point in a view where no value of the
  flag makes it hold, and a test has to accept that point by hand.
- **Every combination, without a bound.** A condition that reads several enums beside the view
  multiplies their values, and each combination is a call at compile time in every view that
  accepts its action.
- **Sampled values of a type with many,** such as a few strings or numbers. A sample that
  doesn't hold says nothing of the values left out, so a point with an action that can be
  available would be dropped.
- **Derived flags in the app core's `state` to keep the lists short.** A condition's logic
  would move into the `state` hook, and its variables would say less about what it depends on.

## Consequences

- `uim/src/def.zig` has `Condition` and `Read`, and `Machine.conditions` is the list beside
  `Machine.holds`. `uim/src/check.zig` checks the declarations first and each place,
  `uim/src/compile.zig` builds the arguments, tries the values of few-valued variables, and has
  `Condition`, `Variable`, `ValueOf` and the queries of `conditions`, the runtime hands a
  route's condition `context` in place of `params`, and `uim/src/sim.zig` builds no point for
  an action whose condition can't hold in a view.
- Every test machine of `uim/test/` declares its conditions with what they read;
  `uim/test/sim_machines.zig` has a machine whose global actions read a path and the view, and
  one whose global actions read a flag, an optional enum, or three enums of sixteen values,
  beside the view,
  `uim/test/check_test.zig` tests each problem, and `uim/test/refused/` has a condition whose
  function takes another type and one that reads a param in a task.
- `uim/docs/ui-machine-format.md`, sections 1, 6 and 9, and `uim/docs/architecture.md`, section
  5.1, describe the variables and the rules.
- GitDesk's `src/machine.zig` declares each condition with the values of the state, the view
  or the param it reads. Its simulation has 1411 points in place of 1506: the actions on a file
  or a commit in a view that holds no `path` or `sha`, and those that open the view they are
  in, have none. `test/simulation_test.zig` lists no point no round can reach in place of 95.
  The seed reaches 1398 points in place of 1389.
- The TODO item "Points no session can reach" closes. The simulator keeps a prefix where the
  values a condition reads were first met
  ([ADR 0078](0078-the-simulator-keeps-the-prefixes-that-ended-with-new-values.md)).
