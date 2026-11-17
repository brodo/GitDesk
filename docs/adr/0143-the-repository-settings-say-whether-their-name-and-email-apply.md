# The repository settings say whether their name and email apply

The repository settings pick whose name and email the commits of a repository have: git's global
config, or the repository's own, which the fields `name` and `email` hold
([ADR 0121](0121-the-repository-settings-start-with-what-the-repository-has.md)). While the
global config is picked, the fields show its name and email, a save unsets the repository's own,
and nothing told a shell so: the fields stayed editable, and an edit there did nothing.

- **The model says whether they can be edited:** `FormDialogModel.identityEditable`, true while
  the form's `gitConfig` is `local`, false while it is `global`, and null for every dialog
  without such fields. A shell draws the two fields read-only while it is false.
- **The fields keep their values.** They open with the repository's own name and email, else the
  global config's, and a switch to `local` starts from what they show.
- **Validation follows the same rule:** the name and the email are checked only while `local` is
  picked, as they were.

## Considered options

- **The shell reads `gitConfig` and disables the fields.** It would decide which field applies when,
  logic that belongs in the core, and every shell would repeat it.
- **A model of its own for the dialog,** `RepositorySettingsModel`. The dialog would leave the
  shells' one piece of code that draws every `FormDialogModel`, for one flag. `branches` is
  already a field that one dialog of the kind fills.
- **A list of the fields that are read-only.** A view model can't name a field of a form: the
  enum of a form's fields is the library's
  ([ADR 0075](0075-a-dialog-carries-its-words-in-a-model-of-its-kind.md)).
- **Hiding the fields while the global config is picked.** The user would not see whose name the
  commits get; GitHub Desktop shows them greyed.

## Consequences

- `FormDialogModel` has `identityEditable`, which `dialogs.formDialog` sets for
  `RepositorySettingsDialog` from the form's values.
- A journey checks it both ways; the macOS shell disables the two fields, and its smoke test finds
  them disabled until a local config is picked.
