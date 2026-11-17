# A dialog carries its words in a model of its kind

A shell only draws views and reports what the user does, so it can draw a dialog only from what
the core gives it. GitDesk has many dialogs of few kinds: seventeen ask before they act and
differ mostly in their words, and the message of most names what the dialog acts on.

- **A confirmation's view model is `ConfirmModel`,** one type for every dialog that asks before
  it acts and whose submit carries no choice the core words. Its `confirmation`, a `Confirmation`, holds the
  `title`, the `message`, the text of the `primary` button and whether that button destroys
  something (`destructive`): then it has the secondary style and Cancel is the default button,
  otherwise the primary button is. A shell draws every confirmation with one piece of code and
  switches over no view: the header reads the model by its type, `gd_shown_as_ConfirmModel`,
  whichever view has it ([ADR 0130](0130-the-header-reads-a-view-model-by-its-type-too.md)).
- **The model carries the words, those that never change too.** The app core writes them
  (`src/app/texts.zig`, `texts.confirmation`), and the message names what the dialog acts on:
  a path, lines of a file, a commit, tags, a worktree, a branch or the operation that is
  aborted. Cancel is the platform's word and stays in the shell.
- **A confirmation whose submit carries a choice adds the words of the choice** to its
  `confirmation`: `DeleteBranchModel` the text of its box and whether the remote has the
  branch, without which the box is not shown, and `SwitchBranchModel` a choice per case of
  `LeaveOrBring` with the branch it names ("Leave my changes on main"), the first chosen when it
  opens. An enum a submit carries has a text of its own (`LeaveOrBring.text`,
  `MergeOrSquash.text`). The box of `RemoveRepositoryDialog` names the trash of the platform,
  a word the shell keeps, as it keeps the name of its file manager: that dialog has a
  `ConfirmModel`, and the shell words the box
  ([ADR 0122](0122-a-removed-repository-goes-to-the-trash-through-the-shell.md)).
- **A dialog with a form has a `FormDialogModel`:** its `title`, the text of its `primary`
  button and an `explanation` beside its fields, such as where a new branch starts or that a
  rename leaves the branch of the remote as it is, and the `branches` its field `branch` offers
  where it has one: those no worktree has checked out, for a new worktree
  ([ADR 0117](0117-the-worktree-list-is-worded-by-its-model-and-offers-what-git-does.md)). A
  dialog that picks a branch has a
  `BranchPickModel`: the title and the primary button, which name the current branch, the
  strategy or the number of commits ("Merge into main", "Squash and merge"), the `branches` to
  pick from, every one but the current, and a `status` that says what a submit does with the
  branch the form holds.
- **The label of a field is declared by the form's fields type,** which the header has as
  `gd_<Form>_label(field)`, taking the field's `GD_<Form>_<field>`
  ([ADR 0076](0076-a-form-labels-its-fields-as-an-enum-words-its-cases.md)). A label never
  changes, and a view model can't name a field: the enum of a form's fields is the library's.
  The form of every dialog labels each of its fields.
- **A dialog of its own kind carries the words that have values in them,** and reads the others
  from the header as any view does: `ConflictsModel` the title, the count of the files, the items
  that take one side and the buttons, which name the operation and the branch; `AboutDialog` has
  constants only. Its version, `GD_TEXT_about_version`, is the core's: the core reads nothing of
  its process, and a version passed in with the settings would be a field every shell fills
  with what the core knows when it is built.
- **The box "Do not show this message again" is in the model** of a confirmation a setting can
  turn off: `ConfirmModel.dontShowAgain`, its words and whether it is ticked. The settings are
  the core's, kept in its saved state, and the box's action is the machine's
  ([ADR 0119](0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md)).

## Considered options

- **Constants per dialog in the header,** `GD_TEXT_<dialog>_title` and so on, as
  [ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md) has the words
  that never change. A shell would pick the constants of the view it shows with a switch over
  the views, the switch ADR 0058 refuses, and every message and several titles have values in
  them anyway.
- **A view model per dialog.** Fourteen types with the same fields, which a shell draws one by
  one.
- **The words in the view model of every view,** as ADR 0058 refuses. A view a shell draws with
  code of its own, such as the changes view, reads its constant words from the header; a model
  shared by a kind of dialog is the place where one piece of code finds the words of many views.
- **The labels of the fields in the view model,** a list in the order of the fields. Only the
  order would tie a label to its field, and every event would copy them.
- **A text of the machine per label, named by the form and the field,** `GD_TEXT_<Form>_<field>`.
  A convention the library doesn't know, which a check of the app's own keeps whole; ADR 0076
  gives the form its labels.
- **The box's words in the shell.** "Do not show this message again" is the app's, the same on
  every platform, and only the core knows which confirmations have a setting.

## Consequences

- The confirmations of `src/machine.zig` name `t.ConfirmModel` as their view model, and
  `src/app/dialogs.zig` finds the values their words name in the params of the view and the
  model.
- A journey checks the words of every confirmation and of every dialog with a form, and that
  every view with a `ConfirmModel` or a `FormDialogModel` is in its table.
- The fields types of `src/types.zig` declare a label per field of every dialog's form; a
  journey checks that every field of a dialog's form has one.
- `docs/architecture.md` and `docs/ux/ui-catalog.md` say which model each kind of dialog has.
