# The app's error has a model the app core builds

## What a person sees

This is about what the app's user sees when a command run with no window in front fails, and
about the person who writes the machine and its app core against the library.

A command can run in no window: the start, before any window opens, and an item of the menu bar
that needs no window, such as a topic of GitDesk's Help menu, which opens a page in the browser.
Its failure, where its route goes on in no window, is the app's: no window's dialog shows it,
and the shell shows it where it shows what belongs to no window, in macOS an alert.

**What happens now.** The app's failure is a name and a cause, and nothing else: no view opens
for it, so nothing in the app core builds what it shows. The macOS shell shows the cause as the
alert's title, a whole sentence in bold:

> Couldn't open https://github.com/brodo/GitDesk/issues: the system didn't do it.

Apple's guidelines ask an alert for a short title that says what happened, and an informative
text where it adds something ([the conventions](../ux/macos-conventions.md#sheets-popovers-and-alerts));
GitDesk titles a window's error dialog by what failed, as GitHub Desktop titles its errors.
"Couldn't Open the Page" would title this one, the cause under it. The core can't give that
title: the shell would have to word it by the command's number, which puts the app's words in
the shell.

**What is recommended.** The app's failure has a model, as a view has: the machine names its
type, the app core builds it from the failure, which command failed, the error, its cause and its
data, and the shell draws the alert from it. The command is one of those whose failure can stay
the app's, so each of them is worded, and one that newly can doesn't compile until it is.

Why: the words of a failure are the core's, on every platform, and a model is how the core says
what a shell draws; a title alone is the library's guess at what every app's alert holds. Other
apps want the same: "Couldn't Check for Updates" with the server's answer under it, "Couldn't
Open 'Report.txt'" for a document the system handed the app with no window open, an alert whose
model says which of its buttons to show.

**What the app's user sees:** in GitDesk, an alert titled "Couldn't Open the Page", with the
cause as its informative text, in place of the cause as its title.

**What it costs to undo:** the type and its hook go from the machine and the app core, the event
and the C header lose the model, and every shell draws the app's failure from its cause again.
It changes what a shell reads of every event, so each platform's shell changes with it. Nothing
on disk and nothing a world of the simulator implements changes.

## Decision

- **The machine names `app_error_model`,** the type of the model of the app's error, a struct
  that crosses the C ABI as a view model does. It is optional, as a view's `view_model` is: a
  machine that names none has no model of its app's error, and its shell shows the cause alone.
- **The app core's reading hook `appErrorModel(arena, err: M.AppError) M.AppErrorModel` builds
  it,** asked once when an event that carries the app's error is built. `M.AppError` is a struct
  of the operation, of the enum of the operations whose error can stay the app's
  (`M.FailedInTheApp`): an operation reached in no window, in any mode, as an error `prepare`
  returns, and one at the first step, follow the route of a concurrent call too (format, section
  5.2), with a route it takes there, not quiet, that goes on in no window: to `.stay` or `.quit`,
  to an operation, whose call the app waits for with the error shown, to an `.openEach`, which
  may open no window, or to a route with such a way; the error's name, its cause and its data
  (`?M.Failure`), as a view an error opens holds them
  ([ADR 0269](0269-a-view-an-error-opens-holds-the-error.md)).
- **The app's error keeps its operation,** beside its name and cause, until an accepted action of
  the app clears it, and the event carries the model beside it: `Shown.app_error_model` in Zig,
  `app_shown.error_model` in C, which `<p>_app_error_model(shown)` reads as the C struct of its
  type, NULL where there is no app's error. `app_error_info` is unchanged.
- **`App.of` requires the hook** of a machine that names the type, as a compile error that names
  it, such as ``App has no `appErrorModel` hook for the machine's app_error_model``. A machine that
  names the type and has no operation whose error can stay the app's is refused, as the model
  would never be built: `app_error_model: no operation's error stays the app's`.

## Considered options

- **A title the app core words, carried by the event beside the cause.** It fixes what an alert
  of every app holds: one that wants an informative text worded otherwise, a button's label or a
  help anchor needs another field of the library each.
- **The app has views of its own, which a route of no window opens.** A second stack, the app's,
  with its revision, forms, questions and slot, for one alert; a shell already has a place for
  the app's error.
- **The shell words the title by the error's operation.** The words are then the shell's, on each
  platform.
- **The app's error opens a window to show it in.** A failed page opens a window it has nothing
  to do with.
- **A model of every error an event carries, a window's too.** A window's error is shown by the
  view its route opens, or by its top view, whose model is handed it
  ([ADR 0269](0269-a-view-an-error-opens-holds-the-error.md)).

## Consequences

- To undo: `app_error_model` goes from the format and `appErrorModel` from the hooks; the event
  and the C header lose the model and its reader, and every shell draws the app's failure from its
  cause again; the digest of a machine takes in the type. No log line and no world changes: a log
  replays to events with the same model on a core that words it the same.
- The shell of a machine that names the type reads the model of the app's error, which the C
  header has a typed reader for; a machine whose operations' errors never stay the app's names
  nothing, and nor does one content with the cause.
- An action of the app still reads no error in its condition: one offered beside the app's
  failure alone, such as Try Again, is a proposal of its own.
- What it relies on is tried first, on a small machine of a window and the operations of its
  app's actions ([uim/test/app_error_test.zig](../../uim/test/app_error_test.zig)): the enum
  of the operations whose error can stay the app's is worked out from the compiled tables at
  compile time, without the start, whose error opens a window, and the window's operation, a quiet
  route left out; the hook words each in a `switch` with no `else`; and the model crosses as a
  view model does, written by the C ABI's writer and read back by its reader.

## In the library and in GitDesk

**The format** (`uim/docs/ui-machine-format.md`, sections 1, 3.5, 9 and 10): the field
`app_error_model`, which operations' errors are the app's, the check, and the hook.

**The compiled machine** (`compile.zig`): `FailedInTheApp`, `AppError` and `AppErrorModel`, from the
routes each operation takes in no window
([the fallbacks](0268-an-error-falls-back-to-the-routes-of-where-its-call-runs.md)).

**The runtime** (`runtime.zig`): the app's slot keeps the operation with its error, and
`makeShown` asks `appErrorModel` for the event.

**The C ABI and the header** (`abi.zig`, `header.zig`, `uim/docs/architecture.md`, section 6.5):
`app_shown.error_model` and `<p>_app_error_model`.

**The checks** (`check.zig`, `appCore`): the hook where the machine names the type, and a type
named where no operation's error stays the app's.

**The simulator** (`sim.zig`): the model of the app's error is built whenever an event carries it,
and none is built where none does.

**GitDesk:** `src/types.zig` gains `AppErrorModel`, a title and an informative text;
`src/machine.zig` names it; the app core's `appErrorModel` titles `Op.OpenHelp` "Couldn't Open the
Page", the one operation whose error can stay the app's, from a function of `src/app/texts.zig`
beside `errorTitle`, which words none of them. `Op.SaveWindows` is the operation a quit runs
first, which takes no error route
([ADR 0265](0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md)), so its error is
never the app's. `shells/macos/Sources/GitDesk/AppError.swift` sets the
alert's title from the model and its informative text from the model's text, and finds the
message for a UI script by it. `docs/manual-checks.md` gains the alert's look, and the smoke test
of the help's failure reads the title.

**Relations:**

- impacted by 4e7a779 "An operation that runs in no window is held to the machine's error
  routes, whatever routes it has": the operations whose error stays the app's are those that take
  a route of no window to `.stay` or `.quit`, which the checks read only once a fallback is
  followed where an operation leaves an error to it
  ([ADR 0268](0268-an-error-falls-back-to-the-routes-of-where-its-call-runs.md)).
- impacted by 3a0633e "The view model of a view an error route opens can't read the error": the
  app's error is the same value as the one a view holds
  ([ADR 0269](0269-a-view-an-error-opens-holds-the-error.md)).
- [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md): a reading hook more, with the
  types of its case.
- [ADR 0232](0232-the-c-abi-and-the-header.md): `app_shown` carries the model of the app's error.
- [ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md): "One shown event
  holds every open window, the app's actions, the app's error and every running call": the app's
  error with its model.
