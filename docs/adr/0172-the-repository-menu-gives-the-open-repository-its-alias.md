# The Repository menu gives the open repository its alias

A repository can be shown under an alias. The action that opens the dialog,
`repository.alias.create`, is an item of `RepositoryContextMenu`, the menu of a row of the list
of repositories. A shell that draws the list as a menu has no menu of a row, and so no way to
the dialog. The dialog's field starts empty also where the repository has an alias, and an
alias, once given, can be changed and not removed.

- **A global action opens the dialog for the open repository:** `repository.alias.edit`,
  offered while a repository is open, for the open repository. The
  menu bar's Repository menu has it, worded by a text of the core, "Edit Alias…".
- **The dialog starts with the alias the repository has,** and with an empty field where it
  has none.
- **The dialog is worded by whether the repository has an alias:** for one that has, its title
  is "Edit Alias" and its submit button "Save"; for one without, both are "Create Alias". The
  model of the dialog words it, for the open one.
- **An alias is removed by its own action:** `repository.alias.remove`, global, offered while
  the open repository has an alias, a condition of the machine. The Repository menu has it,
  "Remove Alias". The repository is named by the last part of its path again.
- **The Repository menu alone gives a repository its alias,** the one open: a row of the list
  has no menu ([ADR 0223](0223-the-list-of-repositories-has-no-menu-of-its-rows.md)).

## Considered options

- **An empty field removes the alias.** The form says a field is required or not, and an alias
  of nothing would be a third thing a submit means.
- **A submenu of each item of the list.** A menu of repositories whose every item opens
  another menu, to reach one dialog.
- **The alias in the repository settings dialog.** Those are git's settings of the repository;
  the alias is GitDesk's and is saved with the app's state.

## Consequences

- The machine gains the two global actions and the condition; `Op.RemoveAlias`, or the alias
  operation with a request that names none, removes it from the saved state.
- `src/app/forms.zig` fills the field from the alias when the dialog opens.
- The texts of the two items; the journeys and the fake world's invariant on the repository's
  name cover a removal.
- The macOS shell adds the two items to the Repository menu.
