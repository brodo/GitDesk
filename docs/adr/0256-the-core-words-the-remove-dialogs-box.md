# The core words the remove dialog's box

Someone chooses Repository › Remove…. The dialog asks whether to remove the repository, and has
a box, "Also move this repository to the Trash". On Windows the same box says "Also move this
repository to the Recycle Bin". The sentence is the same in every shell, and only the name of
the trash is the platform's.

GitHub Desktop builds the box's label from one sentence and a name it picks when it is built:
`'Also move this repository to ' + TrashNameLabel`
(`app/src/ui/remove-repository/confirm-remove-repository.tsx`), where `TrashNameLabel` is
"Recycle Bin" in a build for Windows and "Trash" in any other (`app/src/ui/lib/context-menu.ts`).

Decided: the core words the box, and picks the name of the trash by the platform it is built
for, as GitHub Desktop does. The user decided so on 2026-11-26.

To undo: the label leaves the dialog's model and each shell writes the sentence itself; the
header loses a field of one view model. Nothing on disk, no log, no setting a shell passes and
no world of the simulation changes.

## Decision

- **The label of the box is a text of the dialog's model,** built by the app core: one sentence
  with the name of the trash in it. A shell shows it and writes no word of its own.
- **The name of the trash is chosen at compile time from the target the core is built for:**
  "Recycle Bin" for Windows, "Trash" for any other. It is a function of the target's operating
  system, so a test names a platform and reads its word. The core reads nothing from its
  process for it ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)).
- **This is the one word of a platform the core holds.** Of what
  [ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md) leaves in a shell, the name of the
  trash moves to the core where a sentence of the app carries it; the items of the standard
  menus, the standard buttons, the name of the file manager and of the system's settings, and
  the labels of the platform's own panels stay the shell's. The core still words a failure of
  `Folder.Trash` without the name.
- **The Swift layer check has no exception for the box**
  (`test/swift_layer_test.zig`): the shell's sources hold no worded literal.

## Considered options

- **The shell passes the platform's name of the trash in the settings it creates the core
  with.** The word would be the shell's own and the sentence the core's. It adds a field to
  what every shell passes and to the first line of every log
  ([ADR 0233](0233-the-log-of-a-session-and-its-replay.md)), which is hard to undo, for a word
  the target already decides.
- **The shell words the whole box,** as it did (docs/adr/index.md#0122). A sentence of the app
  is then written once per shell, a journey can't read it, and the layer check carries an
  exception.
- **The core says "the trash" on every platform.** Windows has no trash by that name.

## Consequences

- To undo: as above; a shell and the header change with it.
- A journey reads the box's label, since it is a value of a view model.
- A core built for one platform says that platform's word wherever it runs; a shell of another
  platform is built with a core of its own target, so the two agree.
