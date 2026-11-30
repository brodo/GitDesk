# An action cancels the calls of an operation

## What a person sees

In an app built on the library, the one Cancel a person can press for work that runs is the one
the shell draws beside the work's progress, and the Cancel of a dialog that asks a question of the
work. Anything else that should stop work is not possible, or is written in the shell:

- **A Stop item in the menu bar,** such as Stop Syncing with Command-Period, is not one of the
  app's actions: the shell enables it by reading the work that runs, and stops it itself.
- **A question before stopping,** such as "Stop syncing? What was uploaded stays." with Stop and
  Keep Syncing, can be shown, but its Stop can only close the dialog: the shell has to stop the
  sync beside it, and know which sync the dialog was about.
- **A Stop button beside a search or a page that loads,** work that runs beside everything else,
  is the shell's in the same way.

In GitDesk the person sees no difference: each Cancel it has is the progress's or a question's. A
Stop item for the menu bar, as Xcode and Finder's copy have, could not be offered from the core.

A person who writes a machine can name every other thing a control does, with when it is offered
and where it leads, but not that it stops work.

**What a reference app does.** GitHub Desktop and Tower are no libraries. Apple's platforms give
Command-Period and Escape to "stop what runs" in the window in front, which an app offers in its
menus when there is something to stop.

**What ADR 0251 answers, and what is left.**
[ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md) gives the dialog that asks
a question of a call an action that cancels that call (`.cancel`), which answers what issue
12d30b7 was raised for: the Cancel of a dialog that asks for a password. Left is every action that
cancels work and is no answer to a question: a menu item, a toolbar button, the Stop of a question
before stopping.

**What it costs to undo.** A machine that names the new target no longer compiles: its Stop items
go back to the shell, and a question before stopping can't stop.

## Decision

**An action may cancel the calls of an operation the machine names, and go on to a target.** The
action stops the work of that kind that runs in its window, as the progress's Cancel stops it,
and then leads where its target says: back, for the Stop of "Stop syncing?"; nowhere, for a
toolbar button or a menu item.

- **It is offered only while there is something to stop:** a call of that operation in the window
  that is not being cancelled yet. A menu item dims by itself when the sync ends, and the question
  before stopping is offered only while the sync runs.
- **It reaches work beside the views too:** a load that runs beside everything, and the same load
  started in the background, which are the calls of one operation a window can have at once beside
  the one that holds its place for long work.
- **It is offered beside long work that lets the person go on, and not while the window waits:**
  work that holds the window, such as a clone, takes no action, and its progress's Cancel stays
  what stops it.
- **The work ends later, as after any cancel:** the command is told to stop, and the call ends by
  its own route for a cancel. The target runs at once, beside the call that is ending.

For someone writing a machine: one target, with the operation and where to go after:
`.cancelOf(.@"Op.Sync", .back)`. The progress's Cancel stays the shell's, by the id of the call it
draws, which no action replaces: a list of work with a Cancel per entry names each by its id.

Why: what a control does, when it is offered and where it leads is the machine's, for every
control but this one. With the operation named, the checks know that it can be cancelled and the
simulator reaches the action where such a call runs; a question before stopping and a menu item
need no code in a shell.

## Consequences

- To undo: the target leaves the format, and a machine that names it no longer compiles; its
  Stop items go back to the shell, and a question before stopping can't stop. No line of a log,
  no function of the C ABI and no world of the simulator changes; the digest of a machine that
  names it does.
- Work that holds the window is stopped only by the progress's Cancel.
- An action that cancels and an action that goes to work of its own can't be one action where the
  work needs the window's place: the call that is ending holds it until it ends.

## Considered options

- **The call's id in the action's payload or a view's params.** Refused: the shell picks the id
  from the calls it draws, which is the driver's cancel in the clothes of an action; the checks
  can't say which call an id names, and the simulator can't make one.
- **A target that cancels the call holding the window's place for long work,** with no operation
  named. Refused: it reaches no work that runs beside the views, such as a load, and a dialog
  about the sync would stop whatever holds the place.
- **Let the action through while the window waits,** as the actions that quit and close are.
  Refused: it breaks "nothing moves while a blocking call runs" for a second kind of action, its
  target can't lead anywhere while the window waits, and the progress the shell draws has its
  Cancel already.
- **An effect or a step that cancels another call.** Refused: the app core would name calls by
  their ids, a table of calls in its model, which
  [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md) refuses.
- **The action closes its view by itself,** as the question's Cancel does. Refused: a toolbar
  button and a menu item of a main view have none to close, and a target says where to go, as
  `.openAt` does after it opens a window.
- **Nothing: the progress's Cancel is the one way.** Refused: the question before stopping can't
  be built, and a Stop item is the shell's rule.

## In the code

- **The format** (`uim/src/def.zig`, `Target`): `.cancelOf(op, target)`, a case `cancel_of` with
  the operation's name and the target after it, held as `.openAt` holds its target.
  `uim/docs/ui-machine-format.md`, section 2, and section 3.1 on availability: a fifth condition,
  "a call of the operation is in flight in the window and not cancelling"; such an action is absent
  from `actions` otherwise, with no reason, as one a call keeps out.
- **The runtime:** sending it marks each call of `op` made in the window it is sent in, or in none
  for an app action, that is in flight, not cancelling and not of a closing window, as
  `cancelMessage` does: one that asks has its question end with `Cancelled`, and one whose step
  waits for its turn has that step end so. Then the target is resolved as any. Under a blocking
  call that asks nothing, it is `busy` as every action.
- **The host:** after each message it tells the job of each call marked as cancelling that was not
  told yet, as it tells one at `cancel(id)`: `toStop` in `uim/src/host.zig` reads
  `isCancelling` too. A shell's effect of such a call is told to stop as at `cancel(id)`.
- **The checks:** the operation exists and is `cancellable`, such as `views.Home.actions.stop: a
  call of Op.Sync can't be cancelled, so no action cancels it`; it is made in a kind of window the
  view is shown in, or in no window for an app action; the target after it is checked as the `do`
  of the action, and one that leads to a blocking or detached operation is refused where `op` is
  blocking or detached (`its call holds the window's slot until it ends`). `.cancelOf` stands as
  the `do` of an action only, and not in a view an operation asks with, whose `.cancel` it is.
- **`uim.stacks`:** the target is followed as any; the cancel changes no stack.
- **The simulator:** no world implements anything. Sending the action is what its `cancel` choice
  does for each call it marks: the executor gives up, the world's `left` is asked what the effect
  left. The action is a point as any action, reached where a call of the operation runs.
- **The header and the C ABI:** unchanged; the action is an action like any.
- **GitDesk** drops nothing: its progress's and its activity's Cancel stay `cancel(id)`
  (`Shell.swift`), and its questions keep `.cancel`. A Stop item for the menu bar becomes a choice
  it can make in the core.

## Tried

[uim/test/cancel_by_action_spike_test.zig](../../uim/test/cancel_by_action_spike_test.zig), with
the messages there were before the target, what one action does:

- a "Stop syncing?" dialog over a detached call stops it in two messages, the driver's cancel with
  the id the shell read and the dialog's action; the condition that offers the question follows
  the mark, worked out by the app core from the calls in flight, which is the runtime's rule
  written again;
- between the two messages the call may end, and the late cancel is ignored;
- a window has a concurrent call and a task's call of one operation at once, each cancelled by its
  id, which the target names together;
- under a blocking call no action of a view is taken, and the driver's cancel is.

The rest relies on a target that holds a target (`.openAt`), and the runtime's mark of a cancel,
which the host reads after each message to tell the jobs of calls that stop.

## Relations

- Answers issue 12d30b7; rests on [ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md),
  [ADR 0230](0230-the-ui-machine-and-its-format.md) and
  [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md).
- Impacted by [ADR 0266](0266-a-question-of-a-call-that-is-cancelling-is-cancelled.md): a cancel by
  this action meets a question as `cancel(id)` does.
- Impacts the proposal [a dialog opens over the window when the model says so][dialog]: such a
  dialog may stop the work it is about with this target.

[dialog]: proposed/a-dialog-opens-over-the-window-when-the-model-says-so.md
