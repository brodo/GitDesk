# A window's stack of views has a bound the machine declares

## What a person sees

Nothing changes in GitDesk as it is: a dialog opens over a dialog as before, and the deepest a
window gets is a view with a few dialogs over it. What changes is that this is held: no order of
clicks, failures and commands that end late piles dialogs up without end, and a machine that
would allow it is refused before it reaches a person.

A window keeps a stack of views, each with its params
([uim/docs/ui-machine-format.md](../../uim/docs/ui-machine-format.md), section 3). A main view
replaces the stack, and a foldout, a popover and a menu close those of their rank and above, so
only a dialog opened over a dialog makes it deeper, and nothing limits that: two dialogs that
each open the other grow the stack for as long as they are sent.

**Recommended: the machine declares the most views a window's stack holds, and the library
holds every machine to it.** With the bound, the views of a machine and what they lead to are
a finite-state machine: every stack a window can hold can be listed, the runtime keeps a stack
in an array, and the simulator can be told how deep a session may get.

## Decision

- **A machine declares `max_depth`,** the most views one window's stack holds, the main view
  counted: 8 where it declares none.
- **The library lists the stacks a window of each kind can hold,** from the machine's tables
  alone, and refuses a machine where one is deeper than `max_depth`, naming that stack. It
  follows what the runtime does, with what it can't know taken every way:
  - a condition holds or doesn't, so every case of a route and every action of the top view is
    taken, and a view's `requires` fails;
  - an operation ends with `then`, with each of its error routes and with each of the machine's;
  - the slot of the window is followed: an action that could start a blocking or a detached
    operation is not taken while a detached call holds it, such an operation reached there fails,
    and a detached call ends, with its error route, from every stack reached while it runs;
  - the target of an `.openAt` of the kind is followed from every stack of it whose slot is free,
    and a `.reopen` begins at the kind's `start`;
  - a call that waited for the turn of its subject begins, and may end, inside the message that
    freed the turn, so what it leads to is taken between two steps of that message.
- **The check is a function of the library that a test of the project calls,** as it calls
  `expectTypes` for its layers. It allocates nothing, so it runs when a machine is compiled as
  well, for a machine small enough to afford it.
- **The runtime holds the bound too:** a window's stack is an array of `max_depth` views, and a
  view that would be one more is a broken machine, `Failed`, as a view opened with a param of
  the wrong type is.
- **The simulator holds it after every message,** so a stack the check does not list and a
  session reaches is a violation with a history that replays to it.
- **GitDesk declares 6,** the deepest stack the check lists for it.

## Considered options

- **Refuse a cycle among the dialogs that open over each other,** with no number declared: a
  graph of the views that does not follow the slot takes the error route of a detached call
  from every view, so two dialogs that such routes lead to open over each other without end,
  and GitDesk's machine, whose stacks are bounded, is refused.
- **Run the check whenever the machine is compiled:** on GitDesk's machine it lists 1585 states
  and takes about 25 seconds at compile time, beside 22 for the test that compiles the
  machine, and a few milliseconds when a test runs it.
- **Go back to a dialog that is in the stack already, in place of opening it again:** the
  stack is bounded by the number of dialogs, and an action does something other than what the
  machine says for it.
- **Hold the bound in the runtime alone, and withhold an action that would pass it:** whether an
  action is offered then rests on how deep the stack is, which no view model says, and the
  mistake in the machine shows only to the person who gets that deep.

## Consequences

- To undo: the machine's `max_depth` and the check go, the runtime's stack is a list again, and
  the simulator drops the invariant. No log, header or setting holds the bound, so nothing
  written with it reads otherwise without it.
- The bound is of what the machine allows, not of what happens: the check takes every error
  route from every operation, so GitDesk's deepest stack, the changes with five dialogs over
  them, is one no session of git reaches.
- A machine that opens a dialog over the one that led to it, where it could take its place with
  `.replace`, pays for it in depth, and the stack the check names says where.
- What it relies on is tried first, on GitDesk's machine: the stacks of each kind of window are
  listed with the slot followed, none reaches the depth the listing stops at, and the same
  listing runs at compile time
  ([test/gitdesk_machine_test.zig](../../test/gitdesk_machine_test.zig), "the stacks a window
  of GitDesk can hold are within its max_depth, and one is that deep").
