# Each open view says what it offers

## What a person sees

**The filter's options over the changes.** A person opens the options of the filter of the changed
files and turns off every kind of file. The list says that no file matches and offers Clear
Filter, but the button is greyed out until the popover is closed: it was not there to press as the
popover opened, and the window keeps every button under the popover as it was then. Each button of
the changes, the history and Stashed Changes behaves so under the diff settings and the filter's
options: it keeps the state it had as the popover opened, whatever was changed in the popover.

**A click under a popover.** With the diff settings open, a click on "Commit 2 files to main"
closes the popover and commits nothing. The person has to click a second time.

**What happens now.** With every change the app tells the window what each open part shows, the
list under a popover or a dialog among them, but which buttons work only for the part on top. The
macOS window fills the gap itself: it keeps the buttons of the part underneath as they were the
last time that part was on top, and it closes a dialog when a menu or a popover opens over one.
No screen of GitDesk opens a menu or a popover over a dialog today; another app on the library
may. A GTK window would have to make the same guesses, or others.

**What GitHub Desktop does.** Under its diff settings and the options of its filter, the list and
the commit area are drawn from what holds now: Clear Filter can be pressed as soon as the filter
hides every file. A click outside the popover closes it and does what was clicked, in one click:
the popover listens for a press anywhere outside it (`onMousedownOutside` and `onClickOutside` in
`app/src/ui/diff/diff-options.tsx` and `app/src/ui/changes/changes-list-filter-options.tsx`,
handled in `app/src/ui/lib/popover.tsx`) and does not stop it from reaching what was clicked.
Under a dialog its window takes no click, and is still drawn from what holds now. Tower was not
looked up, as GitHub Desktop has the feature.

**What is recommended.** Every open part says what it offers now, by its own rules, and what
covers it: nothing, only menus and popovers, or a dialog. A button under a popover is drawn as it
stands now, and a click on it closes the popover and does what was clicked, as in GitHub Desktop.
Under a dialog nothing is taken, and each button still shows its state, so nothing flickers as a
dialog opens. The window draws each part from what the app says of it, and guesses nothing.

**What it costs to undo.** It changes what every window is told: the C ABI, the header, the macOS
shell, and what the simulator may send. Undoing it changes them all back, so it is decided
before a second shell reads the event.

## Decision

**Each entry of a window's stack says what its view offers, what covers it, and its form. An
action of a view that only foldouts, popovers and menus cover is taken: the runtime closes them
and takes it, in one message.**

1. **What a view offers.** Each entry of `Shown.stack`, `app_open_view` over the C ABI, carries
   `actions`, the actions its view offers now by its own `when`, read with its own params, the
   error it holds and what the app core gives an action of it, the global ones it takes and the
   app's among them; `withheld`, those withheld for a reason with their words; and `form`, the
   form of its view where it has one, as `validate` says it now. A call in flight keeps an action
   out of every entry alike. The top entry's are what a window offers today.
2. **What covers it.** Each entry carries `covered`: `none` for the top one, `transient` where
   only foldouts, popovers and menus are over it, `dialog` where a dialog is over it.
3. **A view under transient views takes its actions.** An action sent to a window that its top
   view doesn't take is taken where the nearest view under it that offers it is covered only by
   transient views: the runtime closes the transient views over it, each as `.back` closes a
   view, and takes the action there, in the same message, under the revision the shell drew. The
   top view's action wins where both take one name, as today. A view under a dialog takes nothing.
   The window's `actions` are what a send to it takes now, these among them.
4. **The window keeps what is the window's:** `actions`, `error`, `revision`, `front` and
   `closing`. `withheld` and `form` move to the entries, as they are a view's.
5. **A condition reads the view it is of,** its params, error and given, wherever the view is in
   the stack: the format says "the view" where it says "the top view" of a `when`.

Why: a shell draws each view from its entry, as [ADR 0169](index.md#0169) has it for the
models, and the buttons are part of what it draws. The rule of what a click under a popover does
is the core's, written once, and the event says it; a shell that lets the click through, as the
macOS popover and GitHub Desktop do, sends it, and one whose platform stops it, as a modal menu
does, never sends it.

## Consequences

- To undo: the fields leave `app_open_view`, `withheld` and `form` go back to `app_window`, the
  runtime refuses an action of a view under transient views again, and the macOS shell keeps the
  last event that had its main view on top again. The header, the C ABI's tests, the macOS shell,
  the simulator's choice of what to send and GitDesk's exploration courses change both ways. No
  line of a log and no world of the simulator changes.
- A `Shown` costs the conditions of every open view's actions, and a `validate` of every form
  open: a stack is a main view and the few views over it, and each already costs a view model.
- What the app core gives an action is asked of a view under another, with that view's params:
  the `given` hook already takes the view's params; the runtime keeps an answer per place in the
  stack and action, not per view and action.
- A shell draws each view's controls from its entry, `covered` aside: under a sheet the window
  takes no click anyway, and under a popover the click goes through where the platform lets it.
  The macOS shell drops `mainOnTop` and `Shown.under(enabledAs:)`, reads `can` and `why` of the
  entry it draws, the commit form from the main view's entry, and keeps a sheet under a menu or a
  popover open, drawn from its entry, with the menu or the popover over it.
- The simulator sends the actions of a view covered by transient views too, and holds that what
  an entry offers is what its view offers once the views over it close.
- The library's checklist for a shell (`uim/docs/shells.md`, sections 6 and 7) says to draw each
  view's controls from its entry and to send an action of a view under transient views.

## Considered options

- **Leave it, and each shell keeps the actions of the last event that had a view on top.**
  Refused: what it draws is stale wherever the popover changes the model, as Clear Filter shows,
  a click under a popover is lost, and every shell writes the same guess.
- **The entries say what each view offers, and an action of a view under a popover is refused
  as now.** Refused: the buttons are right, but the click is still lost; a shell that wants it
  must dismiss the popover and send again, after the event of the dismiss, whose revision is new.
  That is a rule written in each shell.
- **A view under another is drawn disabled.** Refused: every button greys out as a popover or a
  sheet opens and comes back as it closes; GitHub Desktop and macOS sheets keep them as they are.
- **A query, `app_offered(window, index)`, in place of fields of the event.** Refused: a query
  waits for the core thread and answers for a picture newer than the event drawn; the event is a
  whole snapshot.
- **A view under a dialog takes its actions too.** Refused: a dialog is modal to its window, as
  a sheet is in macOS and a dialog in GitHub Desktop.
- **Every entry carries the window's actions, and the view's own are found by the view's
  table.** Refused: a shell would evaluate which action belongs to which view, and an action
  global to both a popover and the view under it could not be told apart.

## In the code

- **The runtime** (`uim/src/runtime.zig`): `offerAt` takes a place in the window's stack, not
  its top, and `takenIn` makes the window's actions of what the entries offer;
  `givenContext` asks for the frame it is handed and keeps an answer per place in the stack;
  `formAt` is the form of a frame; `picture` fills each entry; `sendInner` looks under the top
  for a view covered by transient views that offers the action (`takerUnder`), pops the views
  over it and takes it there. `Runtime(M)` gains `offeredAt`, `withheldAt` and `givenAt`, per
  entry, for the tests and the simulator.
- **The C ABI and the header** (`uim/src/abi.zig`, `uim/src/cabi.zig`, `uim/src/header.zig`):
  `app_open_view` gains `actions`, `actions_len`, `withheld`, `withheld_len`, `form` and
  `covered` (`app_covered`: `APP_COVERED_NONE`, `_TRANSIENT`, `_DIALOG`); `app_window` loses
  `withheld` and `form`; `app_form_<Form>(window)` reads the form of the entry that has it.
- **The simulator** (`uim/src/sim.zig`): it picks actions from every entry not covered by a
  dialog.
- **The docs:** `uim/docs/architecture.md` sections 4 and 6.5, `uim/docs/ui-machine-format.md`
  sections 3.1 and 8, `uim/docs/shells.md` sections 6 and 7; `docs/architecture-macos-shell.md`.
- **The macOS shell:** `Shell.swift` and `Values.swift` (`Shown.can`, `Shown.why`, the form),
  `ChangesScreen.swift`.

## Tried

A spike, `uim/test/under_spike_test.zig`, read the `when` of an action of a main view under a
popover with the compiled conditions from the main view's own entry, the runtime's answers of
its projections and the app core's `given` hook asked with its params: it followed a change made
in the popover, and a dialog under the popover offered what its own params said; an action of
the main view sent with the popover on top was refused, and taken once the popover was
dismissed first. What is built is held by
[uim/test/offers_test.zig](../../uim/test/offers_test.zig), on a machine with a main view, a
popover that makes changes and has an action of a name the main view has too, a dialog of an
item and a dialog with a form, each of which opens the popover over itself:

- each entry offers what its view offers by its own rules, follows a change made in the popover,
  and says what covers it;
- what the app core gives an action of a view under the popover is asked with its params;
- an action of the main view under the popover is taken in one message, the popover closed;
  the popover's own wins where both take a name, and a view under a dialog takes nothing;
- a submit under the popover whose form is not valid closes the popover and is refused by the
  form, and one typed valid under it is taken;
- an exploration sends what views under transient views offer, and keeps every invariant.

The C ABI's entries are held by `uim/test/typed_test.zig` and `uim/test/host_test.zig`, the
macOS shell's by the smoke test's part `under-popovers`.

## Relations

- Answers gap 1f47d7f, "The main view under a view over it".
- Conflict: [ADR 0232](0232-the-c-abi-and-the-header.md), "The form and the actions are the
  top view's"; the format's "the top view" of a `when` (section 3.1).
- Rests on [ADR 0169](index.md#0169) and [ADR 0230](0230-the-ui-machine-and-its-format.md).
- Impacts [ADR 0280](0280-a-view-under-another-is-left-when-its-ground-goes.md), a view under
  another is left when its ground goes:
  both are of a view that is not on top, and a view left in place changes what the entries over
  it are covered by.
- Impacts todo 90ffce9, "A notice is shown by every view": a notice under a menu or a popover is
  drawn from the entry of the view that shows it.
- Needs a decision.
