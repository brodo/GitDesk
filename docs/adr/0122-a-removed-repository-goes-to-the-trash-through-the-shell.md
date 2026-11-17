# A removed repository goes to the trash through the shell

`RemoveRepositoryDialog` has a box "Also move this repository to the Trash", whose state its
submit carries (`RemoveRepositoryChoice.moveToTrash`). The trash is the platform's: its name
(Trash, Recycle Bin, Wastebasket) and how a folder is moved there. `Op.RemoveRepository`
refused a submit with the box ticked before any step.

- **The shell words the box,** as it words Finder and the default program: the trash is a word
  of its platform ([ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)).
  The dialog's model is the `ConfirmModel` of any confirmation, which says nothing of the box.
- **Moving the folder is an effect the shell runs,** `Folder.Trash` with the path of the
  repository, which no executor routes. A removal with the box ticked asks for it before
  `State.Forget`, and after the step that turns the prompt off where the dialog's "Do not show
  this message again" is ticked
  ([ADR 0119](0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md)).
- **A folder that doesn't go to the trash keeps the repository.** The effect fails with an
  error of the platform, which the core words without naming the trash: "Couldn't remove the
  folder /r/demo: the system didn't do it." The call fails there: nothing is forgotten, and no
  status is read. A folder moved and a state that can't be written leaves a repository in the
  list whose folder is gone, which the list keeps as any other. "Remove the folder" is true
  on every platform.

## Considered options

- **The word through `gd_settings`.** A field every shell fills for a box whose words are
  otherwise all the core's; the shell keeps the name of its file manager the same way already.
- **Forget first, then move the folder.** A folder the platform refuses to move would be
  forgotten and stay where it was.
- **The executors move the folder,** with `rename` into a folder of the platform's trash. Each
  platform keeps the trash its own way, with what it needs to put the folder back.
- **Keep refusing.** The box would be one no shell can offer.

## Consequences

- `src/machine.zig` has the effect `Folder.Trash`, the shell's; `Op.RemoveRepository` lists it.
- A shell that doesn't move folders fails the effect with `Shell.Unsupported`, and the
  repository stays.
- The simulation's fake answers `Folder.Trash` as any effect of the platform: nothing it holds
  changes.
- The linked worktrees of a repository whose folder goes to the trash are left where they are.
