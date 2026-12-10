# A target shows a view and opens one over it

## What a person sees

**What happens now.** In the Changes, Branch › Compare to Branch ⇧⌘B shows the History, and
nothing more: the list of the branches to compare with stays shut, and the focus stays where it
was. Chosen a second time, now that the History is shown, it opens the list with the focus in its
filter. From the History itself one press is enough. So the command does one thing or the other
depending on where the person is, and from every area but the History it takes two presses.

**What GitHub Desktop and Tower do.** GitHub Desktop's Compare to Branch shows the History and
opens its list of branches, the focus in the filter, in one step, from any area: its menu event
`compare-to-branch` calls `showHistory(false, true)` (lines 503–504 of `app/src/ui/app.tsx` in
`desktop/desktop`), which closes the foldout open, shows the History tab and sets the compare
form's `showBranchList` with an empty filter (lines 898–927). Tower has no such command: two
branches are compared by selecting both in the sidebar and choosing Compare from their context
menu, which opens the diff tool, or by the Compare button of a branch's history (Help, *Comparing
Branches & Revisions*, Mac). GitDesk follows GitHub Desktop, as the row of `docs/decisions.md` on
Compare to Branch says it means to.

**What is recommended.** One press of Compare to Branch, from any area, shows the History and
opens the list over it with the focus in its filter, as GitHub Desktop does. Where the list can't
be offered once the History shows (the button sits in the toolbar's overflow menu, or no other
branch exists) the History shows alone, as it does today. Nothing else in GitDesk changes for a
person.

The library GitDesk's screens are described in gets one new kind of step for this: "show this
screen, and then open that one over it", in one go. The same step serves any app built on the
library: an eBook reader's Search command, given in a book, shows the library and opens the
search over it; on iPad a keyboard shortcut or a link from Spotlight does the same.

**What it costs to undo.** A machine that uses the new step no longer compiles: each place that
uses it goes back to a single screen, and GitDesk's Compare to Branch back to two presses from
other areas. No line of a recorded session, no function a shell calls and nothing the shells
draw changes either way; the fingerprint of a machine that uses it does.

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

- **Where it may stand:** wherever a target stands that acts in a window: an action's `do` and
  `then`, a route's case and `otherwise`, an operation's `then` and an error route, the `at` of an
  `.openAt`. So it follows a call too: the `then` of a blocking operation shows the view and opens
  the one over it when the call ends, and that of a concurrent one when the call is made.
- **What the second target may do:** open a view over the first (a dialog, a foldout, a popover,
  a menu, by its kind's rules), go through a route, run an operation, or `.stay`, which shows the
  first view alone. The checks refuse a second target that would undo the first in the same
  message: `.back`, `.home`, `.replace`, a main view, a target of the windows, `.quit`, and a
  route or an operation whose ways in that message reach one of those.
- **Conditions and reasons.** A target that names a view opens it without asking its condition,
  as `.to` does today; a condition belongs to the way. So where what opens over the view depends
  on the model, the second target is a route, whose cases read the live state, the window's and
  the view on top, which is now the first view. Where none holds, its `otherwise` is `.stay`: the
  view shows alone, and nothing is withheld or refused, since the action the person took was
  available and did what it could. After the message, every open view's `requires` is checked as
  after any message, the one opened over too: one whose ground is gone is left as its `otherwise`
  says, before the shell sees anything.
- **Errors.** An operation the second target runs routes its errors as any call in the window
  does, the first view shown under them.
- **Params.** Each view takes its declared params from the one context, as two views a route
  shows one after the other in two messages would; a main view takes none from it but its own.

Why: the step is one target, so it stands wherever a target stands and nothing else of the format
changes: no field of an action, a route's case and an operation each, no state the window holds
between messages. It says in one place what a person sees in one step. The checks, the stacks a
window can hold and the simulation follow it as they follow `.openAt`, the nested target they
know.

## The machine and the types

### The library, uim

- **The format** (`src/def.zig`): `Target.over(view: Name, comptime at: Target) Target`, a new
  `where` case `over`, holding the view in `name` and the second target in `at`, as `openAt` holds
  its own. `docs/ui-machine-format.md`, section 2, lists it beside `.openAt`; section 3 says what
  the view stack does with it.
- **The compiled machine** (`src/machine.zig`): `Target.over: Over`, `Over = struct { view: Index,
  target: *const Target }`; `src/compile.zig` lowers it and walks its second target in
  `everyWay`, as it walks an `.openAt`'s.
- **The checks** (`src/check.zig`): the first is a view of the machine; the second is none of the
  targets above that undo it, through its routes and the `then` of its operations followed in the
  same message; the params each view requires are supplied, as for any way to a view; a view the
  model opens or an operation asks with is named by neither part, as by no target.
- **The runtime** (`src/runtime.zig`, `resolveTarget`): the case `over` calls `show` for the view,
  as the case `view` does, then goes on at the second target in the same loop and the same
  message, with the same context. The `requires` of the open views and the views the model opens
  are checked after it, in `makeShown`, as now. One `Shown` event carries the stack with both
  views.
- **The stacks** (`src/stacks.zig`): the stacks a window can hold count the first view with what
  the second target opens over it.
- **The simulation** (`src/sim.zig`): no world implements anything. The ways of a route reached
  through the second target are points as every way is; the session's check that the top view is
  what the last target showed holds for the view opened over.
- **The log and the replay:** unchanged. A log holds messages, and a replay resolves the same
  target again. The digest of a machine that uses `.over` changes, as for any change of its table.
- **The C ABI and the header:** unchanged. A shell sees a stack whose top is a foldout over a main
  view, as after a second press today.

### GitDesk

- `CompareToBranch.Route` (`src/machine.zig`) keeps its case for the History on top, and its
  `otherwise` reaches an operation that reads the History as `Op.ShowHistory` does, whose `then`
  is `.over(.HistoryView, .to(.@"CompareList.Route"))`. That route opens `CompareListFoldout`
  where `historyComparable` holds, the History now on top, and `.stay`s otherwise.
- `docs/decisions.md`: the row on Compare to Branch loses "GitDesk opens the list over the History
  alone: from another area the command shows the History, and given again opens the list".
- The part `compare` of the smoke test gives the command in the Changes and checks the list open
  and the focus in its filter.

## Considered options

- **(a) A target that shows a view and opens one over it.** Recommended, above.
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
  case of either app needs it. Runtime, checks, stacks and simulation change as for (a), with more
  places to walk. To undo: as (a).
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
  fact holds, a menu over the History among them. Runtime: `openWhatTheModelSays` would open
  transient views; checks would lift the rule that such a view is a dialog; the simulation would
  need the fact as a variable of the world. The C ABI: unchanged. To undo: the fact and its
  clearing leave the app core, and the foldouts lose the field.
  GitHub Desktop's own answer is of this kind, since its list is a flag of the History's form; in a
  library whose views are a checked table, the flag is the view itself.
- **(d) Leave it at two presses,** GitDesk differing from GitHub Desktop, accepted in
  `docs/limits.md`. Nothing of the library, the runtime, the simulation, the log or the C ABI
  changes. Refused, though it costs least: the command behaves differently in the History and
  elsewhere, and the eBook reader meets the same case ("Search" from a book, "Contents" from the
  library) with no way to say it. To undo: the limit leaves `docs/limits.md`.
- **A sequence of targets,** `.seq(&.{ .to(.HistoryView), .to(.CompareListFoldout) })`. Refused:
  every pair of targets would be legal, `.back` then a view, an operation then a window, and the
  checks would have to reason about each; (a) is the one sequence with a meaning a person sees.
- **The list is a part of the History's own model,** drawn inside the History as GitHub Desktop
  draws its list under the field. Refused for GitDesk: on macOS the list is the menu of a toolbar
  button, a transient view that closes as a click falls outside it, which the library's foldout
  already is (the sections Toolbars and Combo boxes of `docs/ux/macos-conventions.md`).

## One design for issue 7bb7890?

Issue 7bb7890, "An action can start a concurrent read beside the call it reaches", is another
friction of what one action can start. It is about calls, not views: a read whose end routes
nowhere and that the chain of calls after it doesn't wait for, so its question is the outcome of
an operation and the order of turns among calls. This proposal is about the view stack within one
message. Under (a), `.over(.IssuesView, .to(.@"Op.ReadFiles"))` with a concurrent `Op.ReadFiles`
whose `then` is `.stay` is a legal target, and starts a call once the view is shown; but it leaves
open what 7bb7890 asks: an end that routes nowhere, an error that shows nothing, and a call that
the views' chain doesn't hold for. A target that forks calls would make the second part of
`.over` the place where calls split, which it is not for, and would carry the questions of turns
and subjects into a decision about views. So the two stay apart, each with its own proposal; this
one neither helps nor hinders the other.

## To be tried before it is decided

A spike on a small machine in uim's `test/`, `test/over_spike_test.zig`, not built yet, of an
eBook reader with two main views, `LibraryView` and `BookView`, a popover `SearchPopover` that
`requires` a book in the library, and a concurrent operation `Op.OpenLibrary`:

- **At compile time:** `.over(.LibraryView, .to(.@"Search.Route"))` as an action's `do`, as a
  route's case and as an operation's `then`, the second target held by a pointer at compile time
  as `openAt` holds its own, read back by the compile step and walked by `everyWay`.
- **The runtime's order of placing:** from `BookView`, the action shows `LibraryView` (the book's
  view closes, `onClose` before `onOpen`), then the route reads `LibraryView` on top and opens
  `SearchPopover`, in one message and one `Shown` event; with the library empty the route stays
  and `LibraryView` shows alone; with `SearchPopover`'s `requires` failing after the message, it is
  left before the `Shown`.
- **Through a call:** as the `then` of a concurrent operation, both views show when the call is
  made; as that of a blocking one, when it ends, and not where it fails.
- **The checks:** a second target of `.back`, of a main view and of a route that reaches `.home`
  are refused, each with its message.

Where the spike fails, the proposal stops there and says why.

## Steps once accepted

1. **uim: the target, its checks and the runtime.** `def.zig`, `machine.zig`, `compile.zig`,
   `check.zig`, `runtime.zig`, `docs/ui-machine-format.md` (sections 2 and 3) and
   `docs/architecture.md` where it places views; `test/over_test.zig` from the spike. Done when
   uim's suite passes in a slot and GitDesk's `zig build test-fast --fork=…` passes.
2. **uim: the stacks and the simulation.** `stacks.zig` counts the stacks `.over` makes,
   `sim.zig` reaches the ways of its second target; a test of each. Done when uim's suite passes.
3. **GitDesk: issue 67f57ee,** on the new commit of uim: the operation and the route above, the
   row of `docs/decisions.md`, and the part `compare` of the smoke test, run in a slot with the
   focus checked after the command given in the Changes.

## Relations

- Answers issue 4041d7b; issue 67f57ee waits for it.
- Rests on ADR 0230 (the machine's format) and on the target `.openAt` of ADR 0236; ADR 0274's
  refused option, a view the app core opens, is refused here as (c) for the same reason.
- Apart from issue 7bb7890, above.
