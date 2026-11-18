# What a menu was opened on is in its params, and nowhere else

The menu of a commit and the menu of a worktree are opened on one, which the menu's params
hold: `sha`, `worktree`. The app core also writes it into its model as the menu opens,
`Selection.commit` and `Selection.worktree`, and never clears it. A dialog or a request that is
handed no `sha` reads the model's, so what it acts on is the commit of whichever menu opened
last, also after that menu has closed and the history has changed.

- **A view and an operation that act on a commit declare `sha`,** and one that acts on a
  worktree `worktree`. The action's context carries the top view's params to what it leads to,
  so a dialog opened from the menu of a commit takes the commit from there, and the operation
  after it from the dialog.
- **The model holds neither.** `Selection.commit` and `Selection.worktree` are gone. The model
  of a menu and the conditions of its actions read the menu's params.
- **Nothing falls back.** A reading function is handed the commit it reads. A view or an
  operation that needs one and gets none in its context does not compile: the library refuses
  a param that no sender supplies.
- **An action is offered where its commit is.** One that acts on a commit sits in a view whose
  params name it. The menu of the diff's gutter is opened on lines; over the diff of a commit
  its params name that commit too, and `commit.copyTag` is offered there by it, and not over
  the diff of the working tree.
- **What is selected in a list stays in the model:** the commits selected in the history and
  the file selected among the changes are the user's selection, shown while no menu is open.

## Considered options

- **Clear the model's commit when its menu closes.** A dialog opens as the menu closes, and
  would find none; clearing it later needs to know when the last view that reads it is gone.
- **Clear it when the status changes.** It would still be the commit of the last menu until
  then, for a view that was not opened from one.
- **Keep the fallback for views that have no commit of their own.** It is what lets an action
  act on a commit the user is not looking at.
- **The commit as a payload of each action of the menu.** The shell would send back what the
  core told it; the menu's params already hold it.

## Consequences

- `src/machine.zig`: the views and operations reached from `CommitContextMenu` and
  `WorktreeContextMenu` declare the param, and `DiffGutterContextMenu` has `sha`, set where
  the diff is a commit's.
- `src/app.zig` and `src/app/`: the selection loses the two fields, `on_open` no longer writes
  them, and the functions that read a commit's tags and a worktree's state take the value.
- The gutter menu's `commit.copyTag` is reached by opening the menu over a commit's diff: the
  simulation's list of points it accepts as not reached is looked at again for it.
- A journey opens a dialog from the menu of one commit after the menu of another was open, and
  finds the dialog on the commit of its own menu.
- The entry of TODO.md on `Selection.worktree` and `Selection.commit` goes.
