# The commit options are a menu whose model says what is on

A commit can bypass the hooks, carry a `Signed-off-by` trailer and be empty. The machine has
the menu, `CommitOptionsMenu`, and `commitOptions.toggle`, and the app core holds the three.
The menu's model is the bare `ViewModel`: it names no option and says of none whether it is on,
and `ChangesModel` says nothing of them either. A shell could draw the items only with words
and a state of its own.

- **The menu has a model, `CommitOptionsModel`:** an item for each option, with the option, a
  `CommitOption`, its label, and whether it is on. The labels are the core's: "Bypass Commit
  Hooks", "Add Signed-off-by", "Allow Empty Commit".
- **A shell draws an item per entry,** with a mark while it is on, and a pick sends
  `commitOptions.toggle` with the option.
- **The commit form says that an option is on:** `ChangesModel.commitOptions` holds the
  options that are on, in the order of the menu, and the label the button of the menu shows
  beside it while there is one: "1 option", "2 options". A user sees that the next commit is not
  a plain one without opening the menu.
- **The button that opens the menu** is by the commit button, sends `commitOptions.open`, and
  its help is a text of the core.

## Considered options

- **A popover with a box per option,** as the filter of the changes has. A box stays open for
  several picks; an option is set now and then, one at a time, and a menu item with a mark is
  the platform's way to say so.
- **Fields of the commit form.** The form is the message: its values are text the user types,
  and an option would be reset with them.
- **The shell keeps what was toggled,** and words the items. A rule and three labels in each
  shell.
- **Only the menu's model, nothing in `ChangesModel`.** A commit that bypasses the hooks would
  look like any other until the menu is opened.
- **The commit button names the options,** "Commit (no hooks)". Its label is the branch and
  the count, and three options would not fit.

## Consequences

- `t.CommitOptionsModel` and its item, the texts of the three labels and of the button's help,
  and `commitOptions` in `ChangesModel`; `src/app/view_models.zig` builds both.
- An invariant of the simulation holds the items against what the core holds, and the request
  of a commit against them.
- The macOS shell draws the button and the menu, and its smoke test toggles an option and
  commits with it.
- Whether the options belong to a repository stays an open question of TODO.md.
