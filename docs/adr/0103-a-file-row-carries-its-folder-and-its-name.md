# A file row carries its folder and its name

A list of files shows each row as GitHub Desktop does: the folder in a lighter colour, then the
name. A row had only its path, and a shell would split it at its last slash itself, a rule of
paths every shell would repeat. The list of changes had no count of its files in words, which
the history's has (`HistoryModel.filesLabel`).

- **Every file row has `folder` and `name`** beside its `path`: a changed file (`FileChange`),
  a file of the selected commits or of the stash (`CommittedFile`), a conflicted file
  (`ConflictedFile`, a row of `ConflictsModel.conflicts`), and the file a diff is of
  (`DiffView`). `folder` is the part up to the last slash, with the slash, null for a file at the
  top of the working tree; `name` is the rest. The folder and the name make the path:
  `src/app/` and `main.zig`. `Path.folder` and `Path.name` (`src/types.zig`) split it.
- **The changes view counts its files:** `ChangesModel.filesLabel`, "3 changed files", worded as
  the history's.
- **The menu of a committed file keeps `ViewModel`.** Its items name no value: copying the path
  and the relative path and opening in the editor are texts of the machine, revealing in the
  file manager and opening with the default program are the platform's words
  ([ADR 0098](0098-the-app-names-its-own-menus.md)). The menu of a changed file has a model for
  the one item that names the file's extension, and that of a commit for the one that names its
  tags.

## Considered options

- **The folder without its slash.** The folder and the name would not make the path, and a
  shell would put a separator of its own between them.
- **A struct of the folder and the name, held by every row.** One more level for a shell to
  read, and the conflicted files would still be a list of paths. The rows hold the fields as
  they hold `path` and `kind`.
- **A model for the menu of a committed file** with its items as `MenuItem`s. The words that
  never change would cross in every event, which ADR 0058 refuses, and a model with no field of
  its own says nothing.

## Consequences

- `FileChange`, `CommittedFile` and `DiffView` have `folder` and `name`; `ConflictsModel`
  lists `ConflictedFile`s; `ChangesModel` has `filesLabel`.
- A journey checks a file in a folder and one at the top, and the count of the changes.
- The macOS shell reads the path of a conflicted file from its row; drawing the folder and the
  name apart is the shell's to do.
