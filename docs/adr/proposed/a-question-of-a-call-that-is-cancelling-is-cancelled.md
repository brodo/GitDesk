# A question of a call that is being cancelled is cancelled

## What a person sees now

Someone fetches, and presses Cancel in the progress just as the server asks for a password. The
progress takes the Cancel away, as for any call being cancelled, and then the dialog "Sign in to
example.com" opens over the window, after Cancel was pressed. Its Cancel has to be pressed a
second time; only then does the fetch end, quietly, as a cancelled fetch does. The same holds
for a pull, a push and a clone, for the passphrase of a key and for a host seen for the first
time, and in every app built on the library whose command can ask: a sync whose server wants a
passphrase asks for it after the sync was cancelled.

It happens where the question and the cancel cross. git has asked, and the command's step ends
with "this is asked" before the cancel reaches it; the app goes on as with any question, since
nothing it is handed says that Cancel was pressed.

A person who writes a machine and its app core can't avoid it: the step that asks is told how the
command ended and what the call was made with, and not that the call is being cancelled. Only the
list of the calls that run says so, which the hooks that draw the views read and the step does not.

## What a reference app does

GitHub Desktop and Tower are no libraries, and the question is not what an app shows but what the
library does with a cancel it already knows of. The library answers it for a command: a command
asked for after a cancel, and before the call ended, starts cancelled. A question asked so is the
one thing of a call that a cancel does not reach.

## What ADR 0251 answers, and what is left

[ADR 0251](../0251-a-call-asks-the-person-and-waits-for-the-answer.md) ends a question that is
open with every cancel: the dialog's Cancel, the driver's cancel, the close of the window and a
quit. It fails a question asked right after a question that was cancelled. What is left is a
cancel that comes before the question, while the command that asks is still running.

## What is recommended

**One Cancel is enough: a question asked while its call is being cancelled is cancelled at
once.** No dialog opens. The app core is told that the question was cancelled, in the same
message, as if the person had pressed the dialog's Cancel the moment it opened, and does what it
does there: it gives up what the command left waiting, and the call ends as a cancelled call does.
This is the rule a command asked for after a cancel already follows, carried over to a question.

**And every hook of a call says whether it is being cancelled.** A step that is handed a result
that came too late for the cancel, such as an upload that finished as Cancel was pressed, can go
straight to what it does after a cancel, in place of asking for the next upload and waiting for it
to fail. A text that says what a call is doing can say "Cancelling…" from the call itself.

Why both: the first makes one Cancel work in every app that asks, with nothing for its author to
write and nothing to forget. The second gives the step the one fact it lacks, which the list of the
calls in flight already has; neither alone does both.

A person who writes a machine writes nothing new. An app core that asks handles the cancelled
question as it handles the dialog's Cancel today, and may read the new fact where it decides by it.

## Considered options

- **Only the fact, and the app core gives up in place of asking.** Every app core that asks writes
  the same check, and one that forgets opens the dialog after Cancel. The library knows of the
  cancel, and already applies it to a command asked for after it.
- **The runtime refuses the question as one that can't be asked,** and fails the call with an
  internal error. The call then ends with a failure in place of a cancel, takes the error's route
  in place of the quiet one, and what the command left waiting, such as git waiting for a password,
  is never given up.
- **The mark of a cancel ends with the command in flight, whatever it ends with.** A command asked
  for after a result that came too late would then run as if nothing was cancelled, so a late
  Cancel would be lost everywhere, not only at a question.
- **The dialog opens, and the call's entry says it is being cancelled,** for the shell to draw the
  dialog's Cancel pressed. A rule of the library in each shell, and the dialog still opens.

## Consequences

- To undo: the question opens again over a call being cancelled, and the field leaves the call as
  its hooks get it, so an app core that reads it no longer compiles. No format of the machine, no
  line of a log, no function of the C ABI and no world of the simulator changes; a log recorded
  where a question met a cancel replays otherwise after the change, either way.
- A question asked and cancelled at once opens no view: the app core hears neither its open nor
  its close, and no form of it opens.
- No entry of the calls in flight is both asking and being cancelled.

## In the code

- **The runtime** (`uim/src/runtime.zig`, `advance`, its `.ask`): where the call is in
  `rt.cancelling`, the question is not shown. The probe hears `question` and `question_cancelled`,
  the mark goes, and `step` is handed `.asked = .cancelled` at once, with the cause "the call was
  cancelled before it asked with <view>", as `askEnded` hands it. What `step` answers then is
  taken as after any cancelled question: an effect, which is handed out unmarked, `done`, or an
  error; another `ask` fails the call with `Internal`. `onOpen` and `onClose` of the view are not
  called.
- **The hooks** (ADR 0231): `Call(op)` and `StepCall(op)` get `cancelling: bool = false`, the mark
  as `Running.cancelling` has it: from `cancel(id)` until a step ends with `Cancelled` or a question
  ends. `read()` copies it. `doing`, `applyError` and the other hooks of a call see it too.
- **The format** (`uim/docs/ui-machine-format.md`, section 5, "A cancel ends it", and section 10,
  `cancel`) and the architecture (section 7.2, step 4): a question asked while the mark holds is
  cancelled at once, as an effect asked for so starts cancelled.
- **The checks:** none change.
- **The simulator:** no world implements anything. The session holds one invariant more: no entry
  of `running` is both `asking` and `cancelling`. Its points are those it has; a question
  cancelled at once counts as a question and a question cancelled.
- **The header and the C ABI:** unchanged; an entry has `cancelling` already.
- **GitDesk** drops nothing and writes nothing: `canAsk` in `src/app/steps.zig` reads no mark, and
  `questionEnded` gives git up (`Git.GiveUp`) for a cancelled question whichever way it came.

## Tried

[uim/test/cancel_mark_spike_test.zig](../../../uim/test/cancel_mark_spike_test.zig), on a detached
and a blocking operation that ask:

- a cancel while the command runs, and a result that asks: `step` asks, the dialog opens, the
  call's entry says both `asking` and `cancelling`, and the dialog's Cancel ends the call;
- `StepCall(op)` and `Call(op)` have no `cancelling`, and `Running` has it;
- a result that came too late, after which `step` asks for another command: it is handed out with
  the mark held, which a host starts cancelled, and the mark holds until a step ends with
  `Cancelled`;
- the driver's cancel sent right after the question ends the call as the one Cancel should: `step`
  is handed `Cancelled`, asks for the command that gives up, unmarked, and the call ends by its
  quiet route with the views as they were. The recommended rule does in the message that asked
  what this does in the next, without the dialog opening between.

## Relations

- Rests on [ADR 0251](../0251-a-call-asks-the-person-and-waits-for-the-answer.md) and
  [ADR 0231](../0231-the-hooks-an-app-core-is-written-against.md); answers issue 3a44e75.
- Impacts the proposal [an action cancels the calls of an operation](an-action-cancels-the-calls-of-an-operation.md):
  a cancel by an action marks the calls as `cancel(id)` does, and a question that meets it follows
  this rule.
