# An action that is not offered says why, by a reason of its condition

A `Shown` event lists the actions of the top view that are offered, `actions`: those the view
or the global actions define, whose `when` holds, whose form is valid where they submit one,
and that no call in flight keeps out. An action whose condition doesn't hold is absent, and
nothing says why. A shell draws its control disabled, or not at all, and has no words for it.
An app core that wants to say why words it in a field of a view model from the same state the
condition reads: a rule in two places that can disagree, which no check holds together, and
only for an action whose view has a model. A global action of the menu bar has none.

- **A condition may name its reasons:** `Condition.why`, an exhaustive enum of the ways it
  fails, such as `.{ .name = .canContinue, .reads = …, .why = ContinueWithheld }`. Its
  function then returns `uim.Holds(Why)`, `.yes` or `.no` with a reason, not a `bool`. Each way
  it fails names its reason, or it doesn't compile; a condition without `why` returns `bool`,
  as it does.
- **The event lists the actions withheld for a reason:** `Shown.withheld`, an entry for each
  action of the top view, its own and the global ones it accepts, whose `when` names a
  condition with reasons and gives `.no`: the action, the reason, a value of `M.Reason`, and
  `why`, the words. No action is both offered and withheld.
- **Everything else not offered is absent, as now:** an action whose condition has no reasons,
  one whose condition can't hold in the view at all, one kept out by a call in flight, which
  the event's `running` says, and a submit whose form is not valid, whose fields' errors and
  hints say why.
- **The app core words a reason** by the hook `whyNot(arena, comptime condition, reason,
  action) []const u8`, a reading hook, asked once for each entry when a `Shown` event is built,
  as `doing` is asked for each call. It switches over the reasons of the condition, so a reason
  with no words doesn't compile, and words one by the action and the model where they differ.
  A machine with a condition that has reasons and an app core without the hook don't compile.
  The library holds no words.
- **A reason is typed for the core and an id for a shell.** `M.Reason` is a union of the
  conditions with reasons, each the condition's enum; `M.ReasonOf(condition)` is the enum. The
  C ABI has a flat `<p>_reason_id`, a value for each reason of each condition,
  `<P>_REASON_canContinue_changesAtEditStop`, and `<p>_withheld`, `{action_id, reason_id, why}`,
  as `withheld` and `withheld_len` of `<p>_shown`. A shell shows `why` as the help of the
  disabled control, and compares the id with nothing.
- **A reason is known at compile time where the condition is:** a condition that reads few
  values is tried with each, as `canHold` tries it now, and the reasons it gives in a view are
  its reasons there. A view where the condition can't hold gives none: the action is absent
  there. A reason it gives for no value in any view where an action's `when` names it is a
  compile error, as a condition that can't hold is no point of the simulation, and so is a
  condition with reasons that no action names.
- **A condition with reasons is handed every param it reads.** It gives a reason only where
  it is asked, so one that takes a param which its action's view holds as optional doesn't
  compile.
- **The rest of the machine reads a condition with reasons as one that holds or not:** a
  `requires`, a case of a route, a task and a source take `.no` as false.
- **A rejected action names its reason:** an action sent while withheld is rejected as
  `not_available`, and the rejection's detail names the condition and the reason.
- **The simulator holds the list:** a generic invariant checks that `withheld` is exactly the
  actions of the top view whose condition gives `.no`, with that reason, apart from those a
  call in flight keeps out, and that none of them is offered. A project's `check` gets the event, and holds a reason to its world. A reason in
  a view is a point of the coverage, one for the view and the reason whatever the action, so
  an exploration seeks each.
- **The entries of a shown event and the log stay as they are**
  ([ADR 0169](0169-a-shown-event-carries-the-model-of-every-open-view.md)): `withheld` is the
  top view's, as `actions` and the form are, and the check of a log's line hashes it with the
  rest of the event
  ([ADR 0160](0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)). The
  reasons are part of the machine's digest.

## Considered options

- **Leave it to the view models.** It is what makes the rule live twice, and a global action
  has no model to carry its reason.
- **Every action listed, with a flag that it is off and no words.** A shell would know that a
  control is disabled, which it knows from `actions`, and still not why.
- **The shell words a reason** from its id. Wording lives in the core
  ([ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)): three
  shells would word it three times, and no test of the core would see the words.
- **A string returned by the condition.** A condition is a function of the variables it
  names, tried at compile time; it has no arena, no model for the values the words name, and
  no action to word it for. A string can't be switched over, compared by the simulator, or
  counted as a point.
- **A text per reason,** the `text` of its enum, with no hook. Words often carry values, "2
  conflicted files", and a button and a menu item say the same reason differently.
- **A reason per action,** a second condition beside `when` that says why. Two conditions of
  one rule, which is what this removes from the models.
- **Reasons for a busy action and a form that is not valid.** The event already says what
  runs and what is wrong with each field; a reason would say it again.
- **A condition that gives `.no` with no reason,** for a case not worth words. It would let a
  reason be left out by not writing it; a case not worth words is one the model doesn't show.

## Consequences

- To undo: hard. The event, the header and the digest of a machine hold the reasons, each app
  core with a condition that names them has the hook, and a shell shows them; a log recorded
  since would not replay.
- `uim/src/def.zig`: `Condition` gains `why`; `uim.Holds` is new. `uim/src/compile.zig` makes
  `M.Reason`, `M.ReasonOf` and a `when` that gives the reason, and tries the reasons at compile
  time; `uim/src/check.zig` checks the function's type, the hook and the reasons given.
- `uim/src/runtime.zig`: `Shown.withheld`, `Runtime.withheld()` beside `availableActions()`,
  the hook in the `App` and its vtable, and the detail of a rejection. `uim/src/abi.zig`,
  `uim/src/cabi.zig` and `uim/src/header.zig` add the struct and the ids;
  `uim/src/digest.zig` and `uim/src/message_log.zig` take the reasons in.
- `uim/src/sim.zig` gains the invariant and the points; the test machines of `uim/test/` gain
  a condition with reasons, and the tests of the runtime, the header, the simulator and the
  checks hold each part, a condition that doesn't compile among them.
- A log recorded before the change does not replay after it.
- `uim/docs/ui-machine-format.md` says it in sections 3.1, 6, 9 and 10, and
  `uim/docs/architecture.md` in the events, the C ABI and the simulation.
- In GitDesk, `canContinue` names its reasons: nothing waits, the conflicts a command left,
  files still conflicted, changes at an `edit` stop, and the patch not applied of
  [ADR 0177](0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md).
  `ConflictsModel.continueHelp` and `texts.continue_after_edit` go, and the app core's `whyNot`
  words each reason. The other conditions are looked at for a model field that explains one,
  such as `Compare.mergeStatus`, null while `compare.merge` is not offered.
- The macOS shell sets the help of a disabled control from the event's entry, and its smoke
  test reads it on the continue button at an `edit` stop.
- ADR 0168 says that the reason, not a field of the model, says why continuing is not offered.
- The entry "An action that is not offered can't say why" of TODO.md's "Library friction"
  goes.

Unproven, and spiked first on a small machine in `uim/test/`: that a condition returning a
union is tried at compile time within the quota that `canHold` uses for one returning a
`bool`, and that the reasons it gives in each view can be gathered there.
