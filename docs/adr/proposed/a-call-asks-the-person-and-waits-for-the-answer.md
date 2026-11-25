# A call asks the person and waits for the answer

Someone starts a sync in an app built on the library, and halfway through, the server wants a
passphrase. The command that runs has to stop, ask, and go on with what was typed. Today an app
can't say that. While a command blocks, nothing opens and nothing can be clicked until it ends;
while one runs beside the views, only an action opens a view, so a dialog appears by a
condition of the view that happens to be on top, and waits unseen under another dialog. Its
Cancel can't end the command, since no action cancels one. So the command fails, the person is
asked in a dialog after it, and it runs again from the start.

GitHub Desktop and Tower are no libraries; where git asks for a password in the middle of a
clone, a fetch or a push, both show a dialog over the window while the command waits, and go on
with the answer or end the command on Cancel. GitDesk's dialogs for git's questions
([proposal](git-asks-for-credentials-in-a-dialog.md)) need the same, and a clone blocks.

Recommended: a command may ask. What it does for the person looks the same in every app: a
dialog opens over the window, whatever is shown there, the command waits, the dialog's button
hands the answer on and the command goes on where it was, and its Cancel ends the command as
the Cancel of its progress does. A command the app started by itself asks nothing.

To undo: the machines that ask go back to failing and asking after; the field of a call a shell
reads to know that it waits for the person leaves the header. No log changes its format, and
no world of the simulator implements anything for it.

## Decision

### Asking

- **`step` may answer with a question: `ask`, with one of the views the operation names in
  `asks` and that view's params.** It answers so where it is handed how an effect ended, as it
  answers with the next effect: the effect before ended with "this is asked" as its result, in
  the app's own types. The call is then at its step with no effect handed out, as one that waits
  for a turn is; its entry in `running` says `asking` with the view, and `doing` is handed it.
- **The runtime opens the view over the call's window, on top of whatever is shown,** as its
  kind opens, with the params `step` gave. An error route of a detached call opens a dialog so.
  The view is a dialog.
- **A call that asks blocks nothing but its slot.** A blocking call that asks lets the actions
  of the view it asked with through, and holds the slot as a detached call does. When it is
  answered it blocks again.
- **Only a blocking or a detached operation names `asks`.** They share the slot of their
  window, so one call of a window asks at a time, and the actions of the view name no call. A
  task runs its operation as a concurrent call, which never navigates: `step` sees `call.task`
  and asks nothing, and a question from a call of a task or of no window fails the call with
  `Internal`.

### Answering and cancelling

- **Two targets, for the actions of a view an operation asks with: `.answer` and `.cancel`.**
  A view named in an `asks` has an action of each, and its other actions lead to no view,
  route or operation, so it is left only by one of the two, by the end of its call, or with
  its window.
- **`.answer` closes the view and hands the call on.** `step` is handed `answered`, with the
  view, the payload of the action and the form it submitted (`valid_form` as for any submit),
  and answers with the next step: an effect that carries the answer, another question, `done`
  or an error.
- **`.cancel` cancels the call, as the driver's `cancel(id)` does,** and closes the view. No
  effect is in flight, so `step` is handed `Cancelled` at once, and may ask for one more
  effect that gives up what the effect before left waiting, before it ends the call with
  `Cancelled`. An operation whose `asks` names a view is `cancellable`.
- **The driver's `cancel(id)`, the close of the window and a quit reach a call that asks as
  they reach one that waits for a turn:** its step ends with `Cancelled`, with `stopping` at a
  close or a quit, and the view closes with it.
- **The view stays on top while the call asks.** Its slot is taken, so no other blocking or
  detached call ends over it; a concurrent call and a task never navigate.

### What rests unchanged

- **A log has the lines it has.** A question is what `step` answered to a `resolve`, and an
  answer is a `send`: the check of each line holds the view opened and closed. A secret typed
  into the view is a `uim.Secret` ([ADR 0249](../0249-a-value-says-what-a-log-holds-of-it.md)).
- **No executor and no world of the simulator knows of a question.** The effect that led to it
  ended, with a result; the one that carries the answer is an effect like any. What an executor
  keeps alive between the two, by the id of the call, is its own.
- **The stacks a window can hold count a view asked with** over every stack its operation's
  call can be in flight under, and `uim.stacks.expectBounded` lists them.

## To try before this is decided

- A spike on a branch: a small machine in `uim/test/` with a blocking and a detached operation
  that ask, an answer with a secret, a second question after a first answer, Cancel with one
  more effect after it, the driver's `cancel`, the close of the window, a task that asks
  nothing, the bound of the stacks, a session in the simulator, and a log that replays.

## Considered options

- **A view the machine opens while a condition holds, and a target that cancels a call**
  (issues 423cac9 and 12d30b7), with the question as progress of the effect in flight and the
  answer as a second, concurrent call. Under a blocking call nothing moves and no action is
  taken, so it needs that rule broken for such a view; the answer and the question belong to
  two calls, which the app core ties together by an id in its model.
- **An effect that asks while it runs:** a report like progress in, an answer back to the
  executor. It is the least work for an executor, and adds a kind of message to the log, a
  function to the C ABI and to every driver, and a question to every world of the simulator.
- **Fail, ask, and run again,** as an error route to a dialog does today. A clone that asked
  after ten minutes starts over, and a command that changed something before it asked can't.

## Consequences

- To undo: `asks`, `ask`, `.answer` and `.cancel` leave the format and the runtime, `asking`
  leaves a call's entry in `running` and the header, and each machine that asks fails and asks
  after.
- An executor whose command waits for an answer keeps it alive between two effects of one
  call, and is asked for the effect that gives it up after a cancel: an app core that asks for
  none leaves the command waiting.
- A blocking call that asks is the one case of a blocking call with actions taken.
- The issues 423cac9 and 12d30b7 stay what they are: a dialog by a condition and a cancel by
  an action, for what is no question of a call.
