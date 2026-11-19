# Commits are moved by the keyboard in the history, and the place is the core's

Commits are reordered by a drag in the history: `commit.drag` with a drop into the list
([ADR 0090](0090-reordering-and-squashing-is-a-rebase-whose-steps-gitdesk-writes.md),
[ADR 0108](0108-the-core-sends-no-reorder-or-squash-git-refuses.md)). A commit's menu has
"Reorder Commit", `commit.reorder`, which opens a main view of its own, `ReorderMode`, with
`reorder.drag` and `reorder.cancel`. Its model is a `ViewModel` and holds no commits, so a
shell shows a notice and a way back, nothing sends `reorder.drag`, and someone who can't drag
can't reorder.

GitHub Desktop has the item as a mode of its list of commits, an alternative to the drag for
the keyboard: the arrows choose a place, Return moves the commits there, Escape cancels, and a
hint says so while it lasts. It is offered in the history of the current branch and not in a
comparison
([commit-list.tsx](https://github.com/desktop/desktop/blob/development/app/src/ui/history/commit-list.tsx),
[list.tsx](https://github.com/desktop/desktop/blob/development/app/src/ui/lib/list/list.tsx),
[compare.tsx](https://github.com/desktop/desktop/blob/development/app/src/ui/history/compare.tsx)).

- **"Reorder Commit" starts a move in the history,** and opens no view. `commit.reorder` stays
  an action of the commit's menu, offered as now where the commit can be written again; it
  closes the menu and the history is on top, with a move going on.
- **What is moved is the commit of the menu, or the commits selected where it is one of them**
  and each can be written again, as a drag takes them. The item says so: "Reorder Commit", or
  "Reorder 3 Commits…".
- **The place is the core's.** The app core holds which commits are moved and where they would
  go, and the history's model says both: `HistoryModel.moving`, with the place as a drop into
  the list has it, just after a commit or at the newest end, and the words of the hint. The
  place starts where the commits are. A shell draws the place and the hint, and holds none.
- **Four actions of the history move it,** offered while a move goes on: `reorder.up` and
  `reorder.down` take the place one row towards the newest or the oldest commit, `reorder.drop`
  moves the commits there, and `reorder.cancel` ends the move. The place stays among the loaded
  commits that can be written again: at an end, the action that would leave them is not
  offered.
- **A drop by the keyboard is the drop of a drag.** `reorder.drop` leads where `commit.drag`
  with a drop into the list leads: nothing where the commits are dropped next to themselves,
  else `Op.ReorderCommits` with the same request. Either ends the move.
- **The hint's words are the core's and name no key:** what is moved, and the words of the two
  buttons a shell draws with it, "Move Here" and "Cancel". Which keys send the four actions is
  the shell's, as its shortcuts are; the macOS shell binds the arrows, Return and Escape while
  the list has the focus.
- **A move ends with what would make it stale:** the commits listed change, another branch or
  repository is opened, or a comparison is shown. While it goes on, the history offers neither
  `commit.drag` nor a commit's menu. It is not offered in a comparison, whose list holds the
  commits of a tab, not the history the place moves in.
- **`ReorderMode`, `reorder.drag`, `Reorder.Route` and `ReorderDrag` go.**

## Considered options

- **Finish `ReorderMode`:** a model with the commits and a second list to drag in. A view
  that shows what the history shows, for a drag the history already takes, and still nothing
  for the keyboard.
- **Remove "Reorder Commit" and keep the drag alone.** Reordering would need a pointer.
- **The shell holds the place,** as GitHub Desktop's list does, and sends the drop. Which rows
  a place may be at is what the core knows, by the commits that can be written again and those
  loaded; each shell would hold that rule and the state of a mode.
- **"Move Up" and "Move Down" in a commit's menu,** each a rebase. A commit moved five places
  is five rebases, each of which can stop at a conflict.
- **A hint that names the keys.** The keys are a platform's and a shell's choice, and the
  words would be wrong on a shell that binds others.
- **End the move when the list loses the focus,** as GitHub Desktop does. Where the focus is,
  is the shell's to know; a shell that wants it sends `reorder.cancel`.
- **Go on with the move while the commits change,** by the shas. A commit moved or gone from
  outside leaves a place that names nothing.

## Consequences

- To undo: `ReorderMode` and its two actions come back, and `HistoryModel.moving`, the four
  actions and the condition go; each shell draws the view again and drops the hint and the
  keys. Hard to undo: it takes a view and an action from the C header and adds a field and
  actions to it, and a log recorded with one machine doesn't replay on the other.
- `src/machine.zig`: `commit.reorder` leads to the history; `reorder.up`, `reorder.down` and
  `reorder.drop` are new, `reorder.cancel` is the history's; a condition says that a move goes
  on, and two that the place can go up or down; `commit.drag` and `commit.contextMenu` are
  offered while none does. `src/types.zig`: `HistoryModel.moving` and its type; `ReorderDrag`
  goes. `src/app.zig` holds the move and ends it; `src/app/texts.zig` words the item, the hint
  and the buttons.
- The journeys move one commit and several by the four actions, find the place stop at the
  newest end and at the last commit that can be written again, drop next to itself, cancel,
  and find the move ended by a status that changes the commits. The simulation gains the
  points of the new actions, and the fake git changes nothing.
- The macOS shell draws the place as the line a drag shows, and the hint with its buttons;
  it sends the four actions from the keys while the list has the focus, and drops
  `ReorderScreen`. The smoke test moves a commit by the keys and reads git's log.
- `docs/architecture.md`, `docs/ux/ui-catalog.md` and README.md say so; TODO.md's lines on
  `ReorderMode` and `reorder.drag` go.

Unproven, and spiked first in the macOS shell: that the history's table takes the arrows,
Return and Escape for the four actions while a move goes on, and leaves them to the selection
otherwise.
