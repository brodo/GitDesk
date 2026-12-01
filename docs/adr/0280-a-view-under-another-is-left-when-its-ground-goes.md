# A view under another is left when its ground goes

## What a person sees

**Stashed Changes under "Discard Stash".** A person shows the Stashed Changes of main and clicks
Discard; the sheet asks "Are you sure you want to discard the stash of main? Its changes are
lost." Meanwhile a terminal drops the stash. The sidebar no longer lists Stashed Changes, but
behind the sheet the window still shows the stash, empty. Discard then fails with "Couldn't
Discard the Stash", as there is none left; Cancel shows the changes. The same happens under any
sheet the menu bar opens over Stashed Changes, such as Repository Settings: the empty stash stays
behind it until it closes.

**What happens now.** A part of the window that rests on something, as Stashed Changes rests on
the branch's stash, is left by itself as soon as that is gone, but only while it is on top.
Under a sheet, a menu or a popover it stays, drawn from what the app says of it now, which is
nothing, and it is left once what is over it closes. An app on the library that wants the sheet
to go with it has to give every sheet that may open over it the same rule; GitDesk does so for
its menus and popovers, which close when the repository goes.

**What GitHub Desktop does.** When the stash goes while it is shown, the list switches to the
changes at once (`app/src/lib/stores/app-store.ts`: "the stash entry has just disappeared so we
need to switch back over to the working directory"), whatever dialog is open; the dialog stays
over the changes. Its Discard then drops nothing, as no stash matches
(`dropDesktopStashEntry` in `app/src/lib/git/stash.ts`), and closes. Tower was not looked up, as
GitHub Desktop has the feature.

**What is recommended.** A part of the window is left as soon as its ground goes, wherever it is:
on top, or under a sheet, a menu or a popover. Stashed Changes gives way to the changes under the
sheet, and the sheet stays, as in GitHub Desktop; what the sheet does then is GitDesk's to decide
afterwards. A sheet that rests on the same thing, and says so, closes first by its own rule. A
sheet the person types in never closes because something under it changed.

**What it costs to undo.** It changes what a view's `requires` means in the library, and so the
course of every session the simulator explores, the stacks a machine can hold and the docs; no
log, no function of the C ABI and no world of the simulator. It is put to the user because it
changes what `requires` means for every app on the library.

## Decision

**After each message the runtime checks the `requires` of every open view of a window, from the
top down. A view whose condition no longer holds is left where it is, and the views over it
stay.**

1. **Every view is checked,** not the top alone, where the top is checked today: after every
   message, in every window, but while it waits for a blocking call, a close waits, or the app
   decides to quit or quits, as now. A dialog the model opens is checked by its condition, as
   now, wherever it is.
2. **From the top down,** so that a view over another that rests on the same ground, and says so
   in its own `requires`, leaves by its own `otherwise` first, as GitDesk's menus do when the
   repository goes. Each change of the stack starts the check again from the top, with the bound
   of steps the runtime has.
3. **Left in place.** A view under others whose condition fails is left as its `otherwise` says,
   and the views over it stay:
   - `.back` takes it out of the stack: the views over it are over the view under it;
   - `.home` takes it out with every view between it and the main view;
   - a view it names of the same kind takes its place: a main view, which a main view's
     `otherwise` names, takes the place of the main view at the bottom, under the views over it;
     a dialog takes the place of the dialog left. A main view a dialog's `otherwise` names
     replaces the whole stack, as it does on top.
   The top view is left by the same rule, as nothing is over it: as before, but that a view it
   names that would open over it, a dialog it names of its kind or a transient view of a higher
   rank, takes its place or opens once it is out, since the view left would otherwise stay under
   the one it named and be left again. The app core hears `onClose` of each
   view taken out and `onOpen` of each that takes a place, and the revision of the window changes.
4. **A view a call asks with stays on top,** as [ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md)
   keeps it: it rests on its call, and a view under it that is left leaves it where it is.
5. **The checks:** a main view's `otherwise` names a main view, so that one takes the place of the
   other at the bottom.

Why: a view under a dialog, a popover or a menu is on screen and drawn from its entry with every
event ([ADR 0169](index.md#0169)), so "the view is shown only while the condition holds" is
true of it only if it is checked. Leaving it in place keeps what the person is doing over it, as
GitHub Desktop keeps its dialog; a view over it that rests on the same ground says so and goes
first.

## Consequences

- To undo: the runtime checks the top view alone again, and a view under another is left when it
  is on top again; `uim.stacks` lists no stack with a view taken out or put in place, and a
  machine that relied on it gives its dialogs a `requires` again. No line of a log, no function
  of the C ABI and no world of the simulator changes either way; the courses of explorations do.
- A message costs the `requires` of every open view: a stack is a main view and the few views
  over it, and each already costs a view model with every event.
- `uim.stacks` lists the stacks the rule makes: each stack with a view taken out, and with a main
  view in the place of one whose `otherwise` names it. None is deeper than the one it comes from,
  but a dialog the model opens that is taken out from under a dialog it opened over itself may
  open again over it, deeper each time: a machine whose stacks were within `max_depth` may no
  longer be, and the listing says so (`uim/test/model_opens_test.zig` gives its dialog a popover
  to open over itself for that reason). GitDesk's listing holds more states than a listing holds
  by default, and its test names a larger one.
- The simulator's session holds that the `requires` of every open view holds wherever nothing
  keeps the check out, not of the top one alone.
- GitDesk: under "Discard Stash", Stashed Changes gives way to the changes when the stash goes,
  and the sheet stays. What Discard does then is GitDesk's next step, as GitHub Desktop answers
  it: it drops nothing where the branch has no stash, and closes. The menus and popovers keep
  their `requires` of the repository, which leave them first.
- A view under another no longer shows a model without its ground: an app core builds no view
  model for a view whose `requires` does not hold, but while a blocking call waits, a close
  waits or the app quits.

## Considered options

- **Only the top view is checked, as now: a view under another is checked once it is on top
  again.** Refused: the view is drawn meanwhile from a model that lacks what it rests on, as the
  empty stash behind the sheet; and every view that may open over it must repeat its `requires`,
  which a menu or a dialog of a library or of another part of the app does not.
- **Every view is checked, and the views over one that is left close with it.** Refused: a sheet
  the person types in, such as Repository Settings over Stashed Changes, closes because something
  under it changed, which GitHub Desktop doesn't do; and a question of a call over it would
  close, which [ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md) refuses.
- **From the bottom up.** Refused: a menu over a main view that rests on the repository would be
  put over the blank slate before its own `requires` closes it, and then close; from the top
  down, it closes first and the main view gives way after, as now.
- **A view under another is checked only where a dialog covers it.** Refused: a menu or a popover
  covers it as much, and the rule would depend on what is over a view, not on what it rests on.
- **The entry of a view whose ground is gone says so, and the shell draws it as it likes.**
  Refused: what the window shows then is the shell's decision, and the view stays in the stack
  with actions that act on nothing.

## In the code

- **The runtime** (`uim/src/runtime.zig`): `leaveViewsThatLostTheirGround` goes through the stack
  from the top down (`groundLost`), and `leave` takes a view under others out or replaces it at
  its place (`takeOut` and `putIn`, a `pop` and a `push` at an index, each calling `onClose` and
  `onOpen` and changing the revision); the check starts again from the top after each change.
- **`uim.stacks`** (`uim/src/stacks.zig`): it follows a `requires` of every view of a stack, not
  of the top one alone, with the stacks the rule makes.
- **The checks** (`uim/src/check.zig`): a main view's `otherwise` names a main view.
- **The simulator** (`uim/src/sim.zig`): the session holds every open view's `requires`.
- **The docs:** `uim/docs/ui-machine-format.md` sections 3.3 and 3, the view the model opens;
  `uim/docs/architecture.md` section 2.
- **GitDesk:** nothing in the machine; the next step makes Discard drop nothing where the branch
  has no stash.

## Tried

The spike `uim/test/under_spike_test.zig` read the main view's `requires` with the compiled
conditions from its own entry while a dialog was on top: it held, and then stopped holding when
the item it rests on went. What is built is held by
[uim/test/under_test.zig](../../uim/test/under_test.zig): each kind of `otherwise` under other
views, a question of a call that stays on top, and a view over another that leaves first; the
stacks the listing names; and the simulator's invariant
([uim/test/invariant_faults_test.zig](../../uim/test/invariant_faults_test.zig), "the ground's").

The check of a main view's `otherwise` refuses what two spikes tried, a main view whose
`requires` leads to a dialog: `uim/test/question_spike_test.zig` and
`uim/test/model_opens_spike_test.zig` leave the library with this decision, the features they led
to being built (`asks` and `opens`).

## Relations

- Answers gap f7ea08c, "Stashed Changes under a dialog outlives its stash".
- Conflict: [ADR 0014](index.md#0014), "The runtime checks the top view before showing it";
  `uim/docs/ui-machine-format.md`, section 3.3, "Only the top view is checked".
- Rests on [ADR 0169](index.md#0169), [ADR 0251](0251-a-call-asks-the-person-and-waits-for-the-answer.md)
  and [ADR 0274](0274-a-dialog-opens-over-the-window-when-the-model-says-so.md).
- Impacts [ADR 0279](0279-each-open-view-says-what-it-offers.md), each open view says what it offers:
  a view left in place changes what covers the views over it.
- Needs a decision.
