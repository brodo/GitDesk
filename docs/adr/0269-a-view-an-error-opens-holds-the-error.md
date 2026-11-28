# A view an error opens holds the error

## What a person sees

This is about a person who writes a machine and its app core against the library, and, where
noted, about what the app's user sees.

When a command fails, the machine opens the view its route names, such as an error dialog, and
the app core builds what that view shows. The dialog's title says what failed, "Couldn't Push",
as Apple's guidelines ask and GitHub Desktop titles its errors by what failed. Some of its items
are offered for some failures alone, such as GitDesk's "Open in Terminal" for a failure of git.

**What happens now.** The code that builds what a view shows is told nothing of the failure that
opened it: not which command failed, not the failure, not the data it carries. Nor can the
conditions of the view's items read it. The author keeps a copy of what the library holds
already: each time a command fails, the app core notes which one, why, and whether git failed,
and the dialog's title and its items are worded from the note.

- **The note is a second record of what failed,** and has to tell by itself which failures open
  the dialog: not a cancel, not a form that is not valid, not a command that runs beside the
  person's, not a failure that another route shows. GitDesk's core sorts them by hand.
- **The message and the title come from two places.** The message is the window's error, which
  the next action the person takes clears, while the title is the note: while a command that an
  item of the dialog started runs, the dialog shows its title without its message.
- **An item offered for some failures alone** needs a third copy, in the live state, since its
  condition reads no error.

The app's user of GitDesk sees the right titles, as its core keeps the note right, and the
message gone from the dialog for as long as its "Open in Terminal" takes to open the terminal.

**What is recommended.**

1. **A view an error route opens holds the error, with its params, until it closes:** which
   command failed, the error, its cause and its data. A dialog on top that a route shows again
   takes the newer error; a view the route only shows again, by staying or going back, holds
   none, as no error opened it.
2. **What builds a view's model is handed the error the view holds,** typed per view as its
   params are: none for a view no error opens, the error for one that only an error opens, and an
   error or none for one opened otherwise too. The command is one of those whose failure can
   open the view, so a title is worded for each of them, every one is worded, and a command that
   newly opens the dialog doesn't compile until it is. The code that sets a view up as it opens,
   such as a form a sign-in dialog fills from the failure's data, and the one that reads a long
   list of the view are handed it too.
3. **The conditions of the view's items read it,** as a route reads the error that led to it, so
   an item offered for some failures alone needs no copy in the live state.

Why: the error is the view's, as its params are, and lives as long as it does; the library holds
it already, so the app core keeps no table of its own, as it keeps none of the calls in flight.
Other apps want the same: a sync app's conflict dialog that lists the notes of the conflict from
the failure's data; a sign-in dialog that an expired session opens, with the account filled in;
a "Couldn't Save" alert whose button retries only where the disk was full.

**What the app's user sees:** in GitDesk, the same titles and items, each worded from the failure
the dialog holds, and a message that stays with its title for as long as the dialog is open.

**What it costs to undo:** every app core's code for a view's model, its setup and its long lists
takes the error, which it then gives up again; GitDesk's core keeps its note again. Nothing on disk,
nothing a shell passes and nothing a world of the simulator implements changes.

## Decision

- **A view an error route opens holds the error.** The views the routing of an error shows,
  through routes, a `.replace` and the target of an `.openAt`, before it reaches an operation,
  hold it as their frame holds
  their params: the operation whose call failed, the error's name, its cause and its data, copied
  into the frame. A dialog on top that the routing shows again takes the newer error. A view on
  top at a `.stay`, and one a `.back` or a `.home` uncovers, hold none. The window's error in the
  event is unchanged: the error that led to the top view, until an accepted action clears it.
- **`viewModel`, `onOpen` and `slice` are handed it, as `M.ErrorOf(view)`.** It is a struct of the
  operation, of the enum of the operations whose error routes open the view where they run
  (`M.FailedInto(view)`, as `M.ActionOf(op)` names the actions that reach an operation), the
  error's name, its cause and its data (`?M.Failure`). The hooks take `void` for a view no error
  route opens, `M.ErrorOf(view)` for one only error routes open, and `?M.ErrorOf(view)` for one
  reached otherwise too, as the checks know of a required param. A concurrent operation is among
  them where its error routes open the view, as an error `prepare` returns, and one `step`
  answers with at the first step, follow the route at once in every mode; an operation's route
  that never takes an error opens no view.
- **`.@"error"` is read in the `when` of a view's own actions and in its `requires`:** the error
  the view holds, `?ErrorInfo`, null where it holds none. In a view no error route opens it
  never holds, so such an action is never available there.
- **The simulator holds it:** a view only error routes open holds an error whenever it is shown,
  and the view model is built with it.

## Considered options

- **Hand every view model the window's error.** The next accepted action clears it while the
  view it opened stays, a view under the dialog reads an error that isn't its own, and no type
  says which views get one.
- **Put the operation into the window's error, and leave the hooks as they are.** The view model
  is still handed nothing, and the error's struct in the C header changes for every shell.
- **A view declares that errors open it.** The checks know which views the error routes open
  already; a declaration repeats it and has to be kept true.
- **The operation as one of all the machine's.** An operation that newly fails into the dialog
  compiles with no words of its own, and the words of operations that never open it are written
  to make the switch whole.
- **The app core's note, as it is.** A second table of what the runtime holds, which sorts the
  failures that open the dialog by a rule of its own.

## Consequences

- To undo: the hooks `viewModel`, `onOpen` and `slice` of every app core lose the error again,
  and the condition of a view's action reads no `.@"error"`; an app core that words a view by its
  failure keeps a note of its own again. The frame of a view holds its params alone again. No
  format of the machine, no header, no log line and no world changes, and a log replays the same.
- Every app core's `viewModel`, `onOpen` and `slice` take one more parameter, `void` for most
  views.
- The runtime copies the cause and the data of an error into the frame of each view it opens, as
  it copies its params.
- What it relies on is tried first, on a small machine of an error dialog, a dialog a route opens
  and one opened otherwise too
  ([uim/test/view_error_test.zig](../../uim/test/view_error_test.zig)): the enum
  of the operations whose error routes open a view is worked out from the compiled tables at
  compile time, through a route's case that replaces and its otherwise, with the concurrent
  operation, whose error at once follows the machine's routes, and without the one whose own
  `.any` stays; the type is `void`, the error or `?` of it by how
  the view is reached; and a view model words each operation in a `switch` with no `else`, the
  data of a declared error among what it reads.

## In the library and in GitDesk

**The format** (`uim/docs/ui-machine-format.md`, sections 3.4, 5, 6 and 10): no field changes. The
table of section 6 gives `.@"error"` in a view's own actions and its `requires`; section 5 says
which views hold the error; section 10 hands the hooks of a view the error.

**The compiled machine** (`compile.zig`): `FailedInto(view)`, `ErrorOf(view)` and `ErrorHeld(view)`
(`void`, the error or `?` of it), from the routes each operation takes where it runs
([the fallbacks](0268-an-error-falls-back-to-the-routes-of-where-its-call-runs.md)).

**The runtime** (`runtime.zig`): `onError` keeps the operation beside the error it routes, and the
frame a view opens with while an error is routed holds the error, with its cause and data in the
frame's arena; `makeShown`, `slice` and `onOpen` hand it to the hooks. The conditions of a view's
actions read it as `.@"error"`.

**The checks** (`check.zig`): `.@"error"` is no longer refused in the `when` of a view's action or
its `requires`, and `App.of` checks the hooks' new parameter.

**The simulator** (`sim.zig`): the invariant that a view only error routes open holds an error.

**GitDesk** (`src/app.zig`, `src/app/view_models.zig`, `src/app/texts.zig`, `src/machine.zig`):
`failed_op`, `failed_cause`, `failed_in_git` and `noteFailed` go; `texts.errorTitle` takes the
operation of `M.ErrorOf(.ErrorDialog)`, loses "Something Went Wrong" and the operations that never
open the dialog; `ErrorModel` carries the message beside the title, from the error the dialog
holds, so the shell reads no window's error for it; the condition `failedInGit` reads
`.@"error"`, and `WindowState.failedInGit` goes. The notice beside the dialog compares its cause
with the one the dialog holds (`noticeOf`).

**Relations:**

- impacted by 4e7a779 "An operation that runs in no window is held to the machine's error
  routes, whatever routes it has": the operations that open a view are those that take a route to
  it where they run
  ([the proposal](0268-an-error-falls-back-to-the-routes-of-where-its-call-runs.md)), decided first.
- impacts 5e9e320 "The app's error can be titled by what failed": the app's error is the same
  value, for the operations whose error stays the app's
  ([ADR 0270](0270-the-apps-error-has-a-model-the-app-core-builds.md)).
- impacts 90ffce9 "A notice is shown by every view": the model of `ErrorDialog` carries its
  message, and the notice beside it is compared with the error it holds.
- [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md): the hooks of a view are handed
  the error it holds, and "The runtime is the one table of calls" holds of failures too.
