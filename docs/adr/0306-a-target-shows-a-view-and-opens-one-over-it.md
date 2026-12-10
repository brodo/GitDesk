# A target shows a view and opens one over it

## What a person sees

**Without it.** In the Changes, Branch › Compare to Branch ⇧⌘B shows the History, and nothing
more: the list of the branches to compare with stays shut, and the focus stays where it was.
Chosen a second time, with the History shown, it opens the list with the focus in its filter.
From the History itself one press is enough. So from every area but the History the command
takes two presses.

**What GitHub Desktop and Tower do.** GitHub Desktop's Compare to Branch shows the History and
opens its list of branches, the focus in the filter, in one step, from any area: its menu event
`compare-to-branch` calls `showHistory(false, true)` (lines 503–504 of `app/src/ui/app.tsx` in
`desktop/desktop`), which closes the foldout open, shows the History tab and sets the compare
form's `showBranchList` with an empty filter (lines 898–927). Tower has no such command: two
branches are compared by selecting both in the sidebar and choosing Compare from their context
menu, which opens the diff tool, or by the Compare button of a branch's history (Help, *Comparing
Branches & Revisions*, Mac). GitDesk follows GitHub Desktop, as the row of `docs/decisions.md` on
Compare to Branch says it means to.

**What is decided.** One press of Compare to Branch, from any area, shows the History and opens
the list over it with the focus in its filter, as GitHub Desktop does. Where the list can't be
offered once the History shows (the button sits in the toolbar's overflow menu, or no other
branch exists) the History shows alone. Nothing else in GitDesk changes for a person.

The library GitDesk's screens are described in, uim, gets one new kind of step for this: "show
this screen, and then go on over it", in one go. The same step serves any app built on the
library: an eBook reader's Search command, given in a book, shows the library and opens the
search over it.

The user chose this on 2026-12-10.

## Decision

**A target may show a view and then go on at a second target in the same window, over it:**
`.over(.View, target)`. The view is shown as `.to(.View)` shows it, by its kind; then `target` is
resolved in the same message, in the same window, with the same context, the view now on top. It
is a target like `.openAt(.Kind, target)`, which opens a window and goes on in it: here the first
part is a view instead of a window.

```zig
// An eBook reader: Search, given anywhere, shows the library with the search over it, where the
// library holds a book to search.
.{ .name = .@"library.search", .do = .over(.LibraryView, .to(.@"Search.Route")) },
.{ .name = .@"Search.Route", .cases = &.{
    .{ .when = .libraryHasBooks, .do = .to(.SearchPopover) },
}, .otherwise = .stay },
```

- **Where it may stand:** wherever a target stands that acts in a window: an action's `do`, the
  `then` of an action whose `do` is an operation, a route's case and `otherwise`, an operation's
  `then` and its error routes, the target of an `.openAt` and of another `.over`. So it follows a
  call too: the `then` of a blocking operation shows the view and goes on over it when the call
  ends, and not where it fails; that of a concurrent one, when the call is made. An action whose
  `do` is an `.over` has no `then`, which needs a `do` that is an operation, as before.
- **What the second target may do:** open a view over the first (a dialog, a foldout, a popover,
  a menu, by its kind's rules), go through a route, run an operation, or `.stay`, which shows the
  first view alone.
- **What the checks refuse:** a second target that undoes the first in the same message:
  `.back`, `.home`, `.replace`, `.quit`, `.close`, a target of the windows, a main view, and a view
  whose kind closes the first as it opens (a dialog over a transient view, a transient view over
  one of its rank or higher); and a route or an operation that reaches one of those through the
  cases and `otherwise` of its routes and the `then` of its operations of every mode, a blocking
  one's once its call ends. The error routes of those operations are not followed: one that goes
  `.back` closes the view the `.over` showed, as it closes any view. A name in `.over` that is no
  view does not compile.
- **Conditions.** A target that names a view opens it without asking its condition, as `.to`
  does; a condition belongs to the way. So where what opens over the view depends on the model,
  the second target is a route, whose cases read the live state, the window's and the view on
  top, which is now the first view. Where none holds, its `otherwise` is `.stay`: the view shows
  alone, and nothing is withheld or refused. After the message, every open view's `requires` is
  checked as after any message, the one opened over too.
- **Errors.** As an error route, both views hold the error, and the `Shown` carries it. An
  operation the second target runs routes its errors as any call in the window does, the first
  view shown under them.
- **Params.** Each view takes its declared params from the one context, and every way to either
  supplies those it requires; a main view takes none from it but its own.

Why: the step is one target, so it stands wherever a target stands and nothing else of the format
changes: no field of an action, a route's case and an operation each, no state the window holds
between messages. It says in one place what a person sees in one step. The checks, the stacks a
window can hold and the simulation follow it as they follow `.openAt`, the nested target they
know.

### The library, uim

- **The format** (`src/def.zig`): `Target.over(view: Name, comptime at: Target) Target`, the
  `where` case `over`, holding the view in `name` and the second target in `at`, as `openAt` holds
  its own. `docs/ui-machine-format.md` lists it among the targets (section 2), says what the view
  stack does with it (section 3) and what the checks refuse (section 9).
- **The compiled machine** (`src/machine.zig`): `Target.over: Over`, `Over = struct { view: Index,
  target: *const Target }`; `src/compile.zig` lowers it and walks its second target with the view
  on top, so a route's case that reads the view on top is taken there.
- **The checks** (`src/check.zig`, `overs`): as above, beside the params of each view on every
  way, the windows a target needs and the views of the error routes.
- **The runtime** (`src/runtime.zig`, `resolveTarget`): the case `over` calls `show` for the view,
  as the case `view` does, then goes on at the second target in the same loop and message. One
  `Shown` carries the stack with both views.
- **The stacks** (`src/stacks.zig`): the listing shows the view and follows the second target over
  the stack that makes, and tells two stacks of one depth reached from one state apart.
- **The simulation** (`src/sim.zig`): no world implements anything. The view of an `.over` and
  what its second target reaches are among where an action may lead.
- **The log and the replay:** unchanged. A log holds messages, and a replay resolves the same
  target again.
- **The C ABI and the header:** unchanged. A shell sees a stack whose top is a foldout over a main
  view, as after a second press.

### GitDesk

- `CompareToBranch.Route` (`src/machine.zig`) keeps its case for the History on top, and its
  `otherwise` reaches an operation that reads the History as `Op.ShowHistory` does, whose `then`
  is `.over(.HistoryView, .to(.@"CompareList.Route"))`. That route opens `CompareListFoldout`
  where `historyComparable` holds, the History now on top, and `.stay`s otherwise.
- `docs/decisions.md`: the row on Compare to Branch loses "GitDesk opens the list over the History
  alone: from another area the command shows the History, and given again opens the list".
- The part `compare` of the smoke test gives the command in the Changes and checks the list open
  and the focus in its filter.

## Consequences

- To undo: a machine that uses `.over` no longer compiles: each place that uses it goes back to
  a single view, and GitDesk's Compare to Branch back to two presses from other areas. No line of
  a recorded session, no function a shell calls and nothing the shells draw changes either way;
  the fingerprint of a machine that uses it does.
- A Zig consumer that switches over `uim.machine.Target` exhaustively gains a case: GitDesk's
  `checkTarget` in `test/gitdesk_machine_test.zig`.
- An operation reached through the second target may still close the first view by an error
  route; the checks don't follow error routes, as for any target.

## What was tried

`test/over_test.zig` in uim, on a small eBook reader with the main views `LibraryView`,
`BookView` and `ShelfView`, the popovers `SearchPopover` and `ShelfSearch` and the foldout
`SortFoldout`: the second target held by a pointer in an action's `do`, a route's case, an
operation's `then` and an error route; from the book, the book's view closing before the library
opens and the search opening over it in one message; a route that reads the view on top and stays
where no case holds; a view opened over whose `requires` fails, left before the `Shown`; both
views taking their params from one context; a concurrent and a blocking operation's `then`, and an
error route with the error shown; the checks refusing each target above and a param unsupplied;
the listing of the stacks holding the stacks an `.over` makes; a simulation reaching what the
second target shows with no violation; and a log of a session that replays to the same events.

## Considered options

- **(a) A target that shows a view and opens one over it.** Chosen, above.
- **(b) An operation's `then` that goes on after its view is shown:** a second field beside
  `then`,
  ```zig
  .{ .name = .@"Op.ShowHistory", .then = .to(.HistoryView), .then_over = .to(.CompareListFoldout), … },
  ```
  Refused: what opens over the view belongs to the way that leads there, not to the operation:
  Area › History reaches the same operation and must not open the list. So the field would be
  needed on an action (where `then` replaces the operation's), on a route's case and its
  `otherwise`, and on an error route as well: four fields where (a) is one target. Where the `then`
  is a route that ends in one of several views, which one the field goes on over is a question of
  its own. A variant that shows the view at once and opens the second when a blocking call ends
  would hold a continuation in the window between messages, as `.openWith` does, with its own
  rules for an error, a cancel and a close in between, and points of the simulation for each: no
  case of either app needs it. To undo: as (a).
- **(c) The model opens the view over the main view,** as `View.opens` opens a dialog, extended to
  foldouts:
  ```zig
  .{
      .name = .CompareListFoldout,
      .kind = .foldout,
      .opens = .{ .when = .compareListAsked, .in = &.{.Repository} },
      …
  },
  ```
  with a fact of the model, set by the operation and cleared once the list closes. Refused: a fact
  that says "the list is open" is navigation written in the app core, which ADR 0230 refuses for a
  table the library checks, and ADR 0274 refused for the same reason. A view the model opens is
  left only when its condition stops holding, and no action of it goes `.back`; a foldout is left
  by `.back`, by a click on what is under it, which the runtime closes it for, and by a view that
  opens over it. Each of those would have to clear the fact through a hook, or the foldout opens
  again at once. A foldout, unlike such a dialog, would also open over whatever is on top while the
  fact holds, a menu over the History among them. To undo: the fact and its clearing leave the app
  core, and the foldouts lose the field. GitHub Desktop's own answer is of this kind, since its
  list is a flag of the History's form; in a library whose views are a checked table, the flag is
  the view itself.
- **(d) Leave it at two presses,** GitDesk differing from GitHub Desktop, accepted in
  `docs/limits.md`. Refused, though it costs least: the command behaves differently in the History
  and elsewhere, and the eBook reader meets the same case ("Search" from a book, "Contents" from
  the library) with no way to say it. To undo: the limit leaves `docs/limits.md`.
- **A sequence of targets,** `.seq(&.{ .to(.HistoryView), .to(.CompareListFoldout) })`. Refused:
  every pair of targets would be legal, `.back` then a view, an operation then a window, and the
  checks would have to reason about each; (a) is the one sequence with a meaning a person sees.
- **The list is a part of the History's own model,** drawn inside the History as GitHub Desktop
  draws its list under the field. Refused for GitDesk: on macOS the list is the menu of a toolbar
  button, a transient view that closes as a click falls outside it, which the library's foldout
  already is (the sections Toolbars and Combo boxes of `docs/ux/macos-conventions.md`).
- **One design with issue 7bb7890,** "An action can start a concurrent read beside the call it
  reaches". Refused: that issue is about calls, a read whose end routes nowhere and that the chain
  of calls after it doesn't wait for; this one is about the view stack within one message. Under
  (a), `.over(.IssuesView, .to(.@"Op.ReadFiles"))` with a concurrent `Op.ReadFiles` whose `then`
  is `.stay` is a legal target, but it leaves open what 7bb7890 asks, and a target that forks
  calls would make the second part of `.over` the place where calls split. The two stay apart.

## Relations

- Answers issue 4041d7b; issue 67f57ee waits for it.
- Rests on ADR 0230 (the machine's format) and on the target `.openAt` of ADR 0236; ADR 0274's
  refused option, a view the app core opens, is refused here as (c) for the same reason.
- Apart from issue 7bb7890, above.
