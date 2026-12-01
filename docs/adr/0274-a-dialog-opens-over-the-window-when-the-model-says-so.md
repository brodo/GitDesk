# A dialog opens over the window when the model says so

## What a person sees

In an app built on the library, a dialog appears by itself only where a person did something, a
command asks a question, or work that ran beside the views failed. A fact that arrives from
outside, or from work that ran in the background, can't bring one up over what the window shows:

- **A document changed on disk by another app.** A text editor would ask "The document "Notes"
  was changed by another application. Keep Your Version / Revert". In an app built on the
  library, the question appears only if the view on top was written to leave for it. With a menu
  open it waits until the menu is closed; with another dialog open, one that rests on something
  of its own, it waits until that one closes; while a command blocks the window, it waits until
  the command ends.
- **A sign-in that ran out,** "Your session ended. Sign in again", from a source that watches the
  account; **a reminder that is due,** from an interval; **a background download that needs a
  decision,** "The disk is full. Free space or stop", from a task: the same.
- **Going back from such a dialog while the fact still holds** shows it again at once, from the
  view under it that leaves for it; only an action that changes the fact leaves it.

In GitDesk the person sees no difference: what it asks while a command runs is a question of the
command ([ADR 0252](0252-git-asks-for-credentials-in-a-dialog.md)), and nothing it shows rests on a
fact from outside that wants a dialog.

A person who writes a machine has one way: give every view that may be on top a condition that
leaves for the dialog. A view has one such condition, and a menu or a dialog of a library or of
another part of the app may have none.

**What a reference app does.** GitHub Desktop and Tower are no libraries. On macOS such an alert
is a sheet over its window, as TextEdit and Xcode ask about a document changed on disk; a window
that shows a sheet already shows the second when the first ends, or over it where it is critical.
How a shell draws a dialog over a dialog is its own, as for a question of a command.

**What ADR 0251 answers, and what is left.**
[ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md) opens a dialog over whatever
the window shows where a call asks a question, which answers what issue 423cac9 was raised for:
the dialogs that ask for a password while a fetch, a pull or a push runs. Left is a dialog that
rests on a fact of the model and on no call: one a notification, a source, a task or the result of
work beside the views makes true.

**What it costs to undo.** A machine that names the new field no longer compiles: its dialogs go
back to a condition on every view that may be on top.

## Decision

**A dialog may say the condition it opens on, and the kinds of window it opens in.** After every
message, in each such window where the condition holds, the dialog opens over whatever is shown,
as a dialog opens: a menu, a popover or a foldout on top closes, and a dialog on top stays under
it, with what was typed into it. When the condition stops holding, the dialog closes by itself.

- **It waits where nothing may open:** while a command blocks the window and asks nothing, while a
  question of a command is on top, and while the window closes. It opens when that ends, if the
  model still says so.
- **One at a time in a window,** in the order the machine lists them, as a window shows one sheet
  of this kind at a time: a second waits until the first closes.
- **It is left when the model says so.** Its actions change the model, through an operation, open
  a view over it, stay, quit or close the window; going back from it is refused when the machine
  is compiled, since it would open again at once.
- **It is opened by its condition alone:** no action leads to it, and it holds no params but its
  window's.

For someone writing a machine, one field of the dialog:

```zig
.{ .name = .ChangedOnDisk, .kind = .dialog, .opens = .{ .when = .changedOnDisk, .in = &.{.Document} }, … },
```

with `.in` left out in a machine that names no windows.

Why: the dialog says when it is shown, as a view says what it requires; the views it may open over
say nothing of it, so a menu or a dialog written without it is no place it waits under. The checks
know where it can open, the stacks a window can hold count it, and the simulator reaches it where
the model makes its condition hold, as it reaches any condition.

## Consequences

- To undo: the field leaves the format, and a machine that names it no longer compiles; its dialogs
  go back to a condition on every view that may be on top. No line of a log, no function of the C
  ABI and no world of the simulator changes; the digest of a machine that names it does.
- A dialog may appear over another dialog without an action, as one of a failed command or of a
  question does: a shell draws it as any dialog over a dialog.
- A dialog that a condition opens has no `requires` of its own: its condition is that.
- A fact of the app's that wants a dialog in no window of its own, such as an update ready for the
  whole app, has none: it names the kinds it opens in, and opens in each window of them where it
  holds.
- A dialog a condition opens about work that runs, such as "The server is not answering. Keep
  Waiting / Stop", stops it with the target `.cancelOf` of
  [ADR 0273](0273-an-action-cancels-the-calls-of-an-operation.md).

## Considered options

- **The window's kind requires a condition, and leaves for the dialog otherwise.** Refused: the
  dialog is then the one view on top that may fail the condition, an exception every check and the
  runtime write once more, and the requirement of a window is "nothing is due", which says nothing
  of what the dialog is about.
- **A notification or a source names a target,** and the dialog opens when it posts. Refused: a
  fact outlives the message that brought it. Posted while a command blocks, the target has nowhere
  to go; the dialog can't close when the fact goes; and a task's result or a notification the app
  core folds into a fact it already has opens nothing. The exploration can't tell when a post leads
  to it.
- **A hook of the app core returns the view to open.** Refused: navigation written in the app core,
  which [ADR 0230](0230-the-ui-machine-and-its-format.md) refuses for a table the library checks.
- **Every view that may be on top requires the condition,** as now. Refused: a view has one
  `requires`, a menu has to be written for it, and going back from the dialog shows it again.
- **It opens over another such dialog.** Refused: two facts would stack two dialogs, and a window's
  stack would grow with each kind; on macOS such sheets come one after the other.
- **It opens over a question of a command.** Refused:
  [ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md) keeps the question on top
  while it asks, so its answer is never given in a dialog the person did not see.

## In the code

- **The format** (`uim/src/def.zig`, `View`): `opens: ?Opens`, with `when`, a condition, and `in`,
  kinds of windows, required where the machine names windows. `uim/docs/ui-machine-format.md`,
  section 3, beside "A view an operation asks with", and section 3.3: such a view `requires` its
  `when`, with `.back`.
- **The runtime:** after each message, where it checks the top view's `requires`, it goes through
  each open window of a kind that has such views, with a view open, not closing, whose slot holds
  no blocking call that asks nothing, whose top is no view a call asks with, and where no view
  opened by a condition is open: the first such view whose condition holds there opens, as a
  dialog does, with the window's params, and the `requires` of the new top is checked as after any
  open. Its condition reads what a `requires` reads, but a param of the top view: the live state,
  the window's state and the view on top.
- **The checks:** a view that names `opens` is a dialog, has no `requires` and is the `do` of no
  target; its condition reads no param, params or projection; `in` names kinds the machine has,
  and is left out where it names none; no action of it goes `.back`, `.home` or `.replace`s
  (`views.ChangedOnDisk.actions.later: a view the model opens is left when its condition stops
  holding`); it is no view of an operation's `asks`.
- **`uim.stacks`:** such a view opens over every stack of its kinds that holds no view of its kind,
  where the slot holds no blocking call that asks nothing and no question is on top, and its
  actions are followed from there.
- **The simulator:** no world implements anything. Its points are those it has, the view shown
  among them; an exploration reaches it where its condition's variables take the values that make
  it hold. The session holds that such a view is open in a window where its condition holds and
  nothing keeps it out, and in no other.
- **The header and the C ABI:** unchanged; the view is a dialog of the stack, which a shell draws.
- **GitDesk** drops nothing: no view of its machine leaves for a dialog by a condition today.

## Tried

The spike `uim/test/model_opens_spike_test.zig`, with the `requires` there were before the field,
on a machine whose notification says that something is due (it left the library with
[ADR 0280](0280-a-view-under-another-is-left-when-its-ground-goes.md), whose check refuses its
main view's `requires` that leads to a dialog; what is built is held by
[uim/test/model_opens_test.zig](../../uim/test/model_opens_test.zig)):

- over the main view the dialog opens in the message that brought the notification;
- over a menu without the condition it waits until the menu closes, and over a dialog whose one
  `requires` rests on something else it waits until that one closes;
- going back from it while the model says so shows it again at once, and an action that changes the
  model leaves it;
- under a blocking call nothing moves, and it opens when the call ends.

The rest relies on what is built: the runtime opens a dialog over whatever is shown inside any
message, the transient views closing, as a question does
([uim/test/asks_test.zig](../../uim/test/asks_test.zig)), and it checks a `requires` after every
message.

## Relations

- Answers issue 423cac9; rests on [ADR 0230](0230-the-ui-machine-and-its-format.md) and
  [ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md).
- Impacted by [ADR 0273](0273-an-action-cancels-the-calls-of-an-operation.md): a dialog a
  condition opens about work that runs stops it with the target `.cancelOf`.
- Impacts issue 3a0633e, "The view model of a view an error route opens can't read the error":
  both are about a view opened by something other than an action.
