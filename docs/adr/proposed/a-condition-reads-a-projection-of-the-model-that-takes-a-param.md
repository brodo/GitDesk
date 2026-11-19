# A condition reads a projection of the model that takes a param

A condition names the variables it reads
([ADR 0077](../0077-a-condition-names-the-variables-it-reads.md)): a value of the live state by
its path, the live state whole, the top view, a param of the top view, its params whole, and in
a route the context, the payload and the error. The live state is `App.state()`, a projection of
the app core's model that takes no argument
([architecture, section 4](../../../uim/docs/architecture.md)). A fact that depends on a param,
such as "the commit this menu is on can be written again", is none of them. So a machine puts a
whole list into its state, and the condition searches it for the param:

```zig
.{ .name = .commitReorderable, .reads = &.{
    .param(.sha), .state(.@"history.commits"), .state(.@"history.comparing"),
} },
```

GitDesk's state carries `history.commits`, a `KnownCommits` of the commits loaded and of each
side of a comparison, and `repo.worktrees`, a `KnownWorktrees`, which seven conditions search
([ADR 0166](../0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md)). Such a
variable has too many values for the trial at compile time, so each of those conditions is
taken as able to hold in every view that holds the param, and the simulator keeps no prefix by
its values: none by "the menu is on a commit that can be written again". The search is linear,
over slices the `state` hook builds again with every change of the model, while the app core
finds a commit by its sha in `CommitList`'s index.

- **A machine declares projections of the model that take an argument,** beside the live state:
  each with its name, the param it takes, and the type of its answer.

  ```zig
  .projections = &.{
      .{ .name = .commitRewritable, .of = .param(.sha), .type = bool },
      .{ .name = .worktreeRemovable, .of = .param(.worktree), .type = bool },
  },
  .conditions = &.{
      .{ .name = .commitReorderable, .reads = &.{
          .projection(.commitRewritable), .state(.@"history.comparing"),
      } },
  },

  pub const conditions = struct {
      pub fn commitReorderable(rewritable: bool, comparing: bool) bool {
          return rewritable and !comparing;
      }
  };
  ```

- **A condition reads a projection as a variable,** `.projection(.commitRewritable)`, named in
  its `reads` as any other, and its function takes the answer: a parameter of the answer's type,
  or `?` of it. A projection that the machine doesn't declare, and a parameter of another type,
  are compile errors of the machine's checks that name the condition and the variable, as for a
  param: `conditions.commitReorderable: it reads the projection commitRewritable, a bool, but its
  function takes a u8 there`.
- **The argument is a param,** `.of = .param(.sha)`: of the top view in a view's own action, a
  global one and a `requires`, and the field of that name of the context in a route, as
  `.param(.sha)` is. A projection that takes anything else, or nothing, doesn't compile: one that
  takes nothing is the live state. A condition that reads a projection stands only where its
  param could: not in a task or a source, which `tasks.Sync: the condition "x" reads the
  projection commitRewritable, which a task doesn't have` refuses.
- **The answer has few values:** a `bool`, an exhaustive enum, or an optional of one, what
  `uim.compile.valueCount` counts. A projection whose `type` has more values doesn't compile:
  `projections.commitOf: its answer, a ?CommitInfo, has too many values to try; a projection
  answers a bool, an exhaustive enum or an optional of one`. A fact of a list, not the list.
- **A param the top view doesn't hold: the condition doesn't hold,** and neither the condition's
  function nor the app core is asked, as ADR 0077 rules for a param. Where the view holds it as a
  `?T` and it is null, the function's parameter decides: an answer's type `A` doesn't hold, and
  `?A` gets null, and the app core is not asked either way. A condition with reasons
  ([ADR 0178](../0178-an-action-that-is-not-offered-says-why-by-a-reason-of-its-condition.md))
  that takes an `A` where its action's view holds the param as a `?T` doesn't compile, as one
  that takes such a param as a `T` doesn't.
- **The app core answers by a reading hook,** `project(arena, comptime projection, argument:
  M.ArgumentOf(projection), running) M.AnswerOf(projection)`, handed what `state` is handed,
  beside the argument, on a `*const` app core: `App.of` refuses one that takes a pointer it can
  write through, and an app core without it where the machine declares a projection doesn't
  compile. It switches over the projections, so one without an answer doesn't compile.
- **An answer stands as long as the live state does.** The runtime asks for a projection and an
  argument when a condition first reads it, keeps the answer beside the live state, with a copy
  of the argument, and forgets both when it forgets the live state: after a hook that can change
  the model, and when the calls in flight change. Two conditions, or two reads of one, that read
  a projection of one argument while the state stands see one answer, as they see one live
  state; a message that changes the model asks again. The answer is a function of the model and
  the calls in flight, as the live state is, and the library holds the app core to it as it holds
  `state`: the hook only reads, and the simulator runs each seed twice, so a hook that answers by
  anything else takes another course.
- **The trial tries each answer.** Where the view is known at compile time, a variable of a
  projection is tried with each value of its answer, of `?A` where the view holds the param as a
  `?T` and the function takes a `?A`, with the other variables' values, within
  `uim.compile.tried_values` combinations. A condition over a projection that holds for no
  answer in a view can't hold there: the action has no point there, and the runtime never makes
  it available there. A view that doesn't hold the param can't hold it at all.
- **The compiled machine says what a projection is.** `M.Projection` is the enum of the
  projections, `M.ArgumentOf(p)` the type of the param it takes, without `?`, and `M.AnswerOf(p)`
  the type of its answer. A projection read by a condition is a variable, `M.Variable` names it
  `projection.commitRewritable`, `M.conditions.kindOf` says `.projection`, and its `M.ValueOf` is
  `?M.AnswerOf(p)`: the answer, null where the top view holds no argument, as the `ValueOf` of a
  param is the `?T` of the context. `M.conditions.argumentOf(p, params)` reads the argument the
  params of a view hold, null for none, and `Runtime(M).answer(p, argument)` is a query of the
  answer, kept or asked for, beside `state()`.
- **The simulator reads a projection as it reads a value of the state with few values.** At the
  end of a message it reads the answer for the argument the top view holds, null where it holds
  none, so an input of a condition takes it in: a prefix is kept where a message first ended with
  the menu on a commit that can be written again
  ([ADR 0078](../0078-the-simulator-keeps-the-prefixes-that-ended-with-new-values.md)). It weighs
  a prefix by those values as by any. A step is replayed and shrunk as it is: the runtime asks the
  app core as it handles the messages, and the world answers nothing new. No world implements
  anything for it.
- **A shell and a log see nothing of it.** The C ABI has no query of a projection, as it has
  none of the live state or of a condition: the header doesn't change. A log records the
  messages, and the check of a line hashes the event, whose `actions` and `withheld` follow the
  answers: its format doesn't change. A replay asks the app core as the session did. The digest
  of a machine takes in its projections, each with its param and the type of its answer, as it
  takes in its conditions.

## Considered options

- **The conditions read the view model,** everywhere or in a view's own actions. A view model
  is built for a `Shown` event, once a message is done, and a route's conditions run in the
  middle of one, before any. It is the shell's contract, a struct of the C header that every
  shell reads, so a fact for a condition would be a field of it that no shell draws. And it
  holds what the view shows: a history holds a window of its long list, by `slice`, not the
  commit a menu over it is on. A global action's condition has no view model of its own.
- **The conditions read the model itself.** The machine can't name the app core's types: they
  are in a layer above it, which the layers check refuses the machine to import, and the
  header's generator compiles the machine alone
  ([ADR 0183](../0183-a-machines-header-is-generated-with-the-modules-its-build-names.md)). And
  the library could neither enumerate what a condition reads, nor compare or print it: no trial,
  no input of the simulator, no message that names it.
- **The live state carries the lists, as now.** Each such condition is taken as able to hold,
  the simulator keeps no prefix by it, the `state` hook builds the lists into the state with
  every change of the model, and the search is linear beside an index the app core has. A
  condition holds what a list is, which belongs to the app core, and does in its function what
  the app core does better.
- **The live state is handed the top view's params,** `state(arena, running, top)`, so it can
  carry the commit the menu is on. ADR 0166 took that commit out of the model because one
  global value of "what the menu is on" outlived its menu and spoke for views that weren't
  opened on it; a state built from the top view's params is that value again, a field null in
  every view without the param. A route reads the context, which may name another commit than
  the top view's, so one live state can't serve a route and the view under it. It would be
  built again as the stack changes, not only as the model does, and each of its fields would
  read as of whichever view is on top.
- **The argument named where the projection is read,** `.projection(.commitRewritable,
  .param(.sha))`. One projection read with two params would be two variables of one name, for
  the simulator and in `M.Variable`; nothing reads one so. A projection that needs another param
  is another projection.
- **A projection whose answer has many values,** such as the `?CommitInfo` of the sha. The trial
  and the simulator need few values, and a condition would work out a fact from a record the app
  core holds better: a projection states the fact.
- **The hook asked each time a condition reads it.** Two conditions over one projection read in
  one evaluation would ask twice, and each of a message's evaluations again, for an answer that
  can't change until the model does; and nothing would keep two reads in one message alike. The
  spike asks so, twice for the two conditions of one event.
- **The answers kept for the whole message.** A step that changes the model in the middle of a
  message changes the answers, as it changes the live state: a route after it reads the new one.
- **A projection whose argument is the payload or the context,** in a route. The payload is the
  union of every action's payload, the context the struct of every param: a projection over
  either switches over what the machine knows, as a condition can. A field of the payload would
  be a new kind of variable, which ADR 0077 doesn't have and no machine needs yet.
- **Derived flags in the live state,** such as `history.menuCommitRewritable`. A flag of the
  state is one value per state; a fact of each commit is one per commit, and which one a
  condition needs is in its view's params. It is the option above with the params handed in.

## Consequences

- To undo: the projections go from `uim/src/def.zig`, `compile.zig`, `check.zig`, `runtime.zig`
  and `sim.zig`, from the library's docs and tests; a machine that declares them puts the lists
  back into its state, and its app core drops `project`. No header, format of a log, setting of
  a shell or hook of a world changes: not hard to undo. A log recorded with projections is
  refused after it by its digest, as one of any other machine is.
- `uim/src/def.zig`: `Machine.projections`, `Projection`, and `Read.projection`.
  `uim/src/compile.zig`: `M.Projection`, `M.ArgumentOf`, `M.AnswerOf`, the unions of the
  arguments and the answers that the app core's vtable takes, the variable in `M.Variable`,
  `M.ValueOf`, the trial and the call of a condition, and `M.conditions.argumentOf`.
  `uim/src/check.zig`: the declarations, the reads of a condition and their places, the type of
  an answer, and the hook. `uim/src/runtime.zig`: the hook, the answers kept beside the live
  state, and `Runtime.answer`; every context a condition is evaluated in carries them.
  `uim/src/sim.zig`: a projection is an input of the conditions that read it.
  `uim/src/digest.zig` takes in the projections.
- `uim/test/` gains a machine whose conditions read a projection, in a view's own action, a
  global one, a `requires` and a case of a route, of a param held as a `T` and as a `?T`, and
  its tests: an action gated by the answer for the param of the top view; a condition over it
  that can't hold in a view that holds the param, and so has no point there; one in a view
  without the param that doesn't hold, the hook not asked; the hook asked once per argument
  while the live state stands, and again after a change; an exploration that reaches every
  point, keeps a prefix by an answer, and replays its log with every check holding.
  `uim/test/check_test.zig` and `uim/test/refused/` hold each mistake: a projection not
  declared, an answer of many values, an argument that is not a param, a projection read in a
  task, an app core without the hook.
- `uim/docs/ui-machine-format.md`, sections 1, 6 and 9, and `uim/docs/architecture.md`,
  sections 4, 5.1 and 7.3, describe the projections, the hook among the reading hooks and the
  simulator's inputs.
- In GitDesk, `src/machine.zig` declares `commitPushed`, `commitTagged`, `commitIsHead` and
  `commitRewritable` of `sha`, and `worktreeRemovable` of `worktree`, each a `bool`.
  `commitPushed`, `commitNotPushed`, `commitHasTag`, `commitIsHead`, `commitIsNotHead`,
  `commitReorderable` and `worktreeRemovable` read them, and their functions take the flags.
  `KnownCommits` and `KnownWorktrees` go from `src/types.zig`, and `history.commits` and
  `repo.worktrees` from the state. The app core's `project` answers from `CommitList`'s index,
  the history's list first, then each side's, as `App.commitOf` finds a commit, and
  `rewritableCount`; and from the worktrees of the status and the one open. `knownCommits` and
  `knownWorktrees` go from `src/app.zig`, and its tests ask the hook.
- GitDesk's simulation tries the seven conditions, and keeps prefixes by their answers: the
  lists of `test/simulation_test.zig` are looked at again for what that moves.
- TODO.md's entry "A condition looks a param up in lists the live state carries" goes.

Open for the user:

- The hook is handed what `state` is, the arena and the calls in flight, beside the argument.
  An answer of few values needs no arena, and GitDesk's read no call in flight; I recommend
  keeping both, so that a projection can say what the state could, of one argument.
- The argument is a param only. I recommend leaving a field of the payload out until a machine
  needs it; GitDesk's drop of a commit, whose sha is the payload's, is checked by `prepare`.
- GitDesk's facts of a commit are four projections of `bool`, not one of an enum or of a struct
  of flags: `valueCount` counts no struct, and four flags are what the seven conditions read. I
  recommend the four.
- The library holds the app core to "the same model, the same answer" as it holds `state`, by
  the `*const` and the run of each seed twice. A generic invariant of the simulator could ask the
  hook again at the end of each message and compare it with the answer the runtime kept; I
  recommend not adding one, as there is none for `state`.

Unproven, and tried first: a spike on a copy of the library (on the branch of this proposal,
not to be merged) adds the variable, `def.Projection`, the hook in the vtable through a union of
the arguments and one of the answers, and the trial, and tests in
`uim/test/projections_test.zig` that a condition reading it gates an action by the param of the
top view and, in a route, by the context's; that the trial finds a condition over it that can't
hold in a view that holds the param, and no point is made for it; that where the view holds no
param, or a null one, the condition doesn't hold and the hook is not asked; and that an
exploration of 200 rounds reaches every action's point and a random session finds no violation,
with the projection an input of the simulator. The library's tests pass with it. The spike asks
the hook each time a condition reads it, and passes the answers through every context of a
condition, with a fallback for contexts the library's tests build without them. The build is to
show the answers kept beside the live state and forgotten with it, the checks and their words,
the projection in a `requires`, the digest, a log recorded and replayed with every check
holding, and GitDesk's simulation test with its conditions moved over.
