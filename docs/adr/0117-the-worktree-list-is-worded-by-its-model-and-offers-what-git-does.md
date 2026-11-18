# The worktree list is worded by its model, and offers what git does

The worktree list had a view model with a notice only: nothing said which worktrees a repository
has, what each has checked out, or which one is open. The status didn't list them. Its menu
offered to remove any worktree, the main one and the one open among them, which git refuses, and
the dialog that adds one offered no branch to pick, though git checks a branch out in one
worktree at a time.

- **The status lists the worktrees** (`Status.worktrees`, a `WorktreeInfo` each): the main one
  first, then the linked ones, each with its folder, its branch or none for a detached HEAD, the
  commit it has checked out, and whether git keeps it locked or finds its folder gone
  (prunable). The executor reads them with `git worktree list --porcelain -z`, beside the other
  commands of the status, and names the one it reads in by the path the status names, which may
  differ from git's by a link on the way: `git rev-parse --show-toplevel` says which.
- **The list has a model, `WorktreeListModel`:** the name of the worktree open, and a
  `WorktreeItem` per worktree with its path split into its folder and its name as a file row has
  it ([ADR 0103](0103-a-file-row-carries-its-folder-and-its-name.md)), its branch, what it has
  checked out in words ("Detached at 4e99f16"), whether it is the one open, the main one, locked
  or with its folder gone, and whether its menu offers removing it. The words that never change
  are texts of the machine: the groups (`GD_TEXT_main_worktree`, `GD_TEXT_linked_worktrees`),
  the toolbar's caption (`GD_TEXT_current_worktree`), the marks (`GD_TEXT_locked`,
  `GD_TEXT_folder_missing`), and the items `GD_TEXT_new_worktree_ellipsis` and
  `GD_TEXT_remove_ellipsis`. The item that shows the folder names the platform's file manager,
  a word the shell keeps.
- **The toolbar names the worktree open,** in the model of each main view (`worktree`), while the
  repository has a linked worktree; without one the button is not shown, as GitHub Desktop
  hides it.
- **A worktree is removed if it is linked and not the one open:** `worktree.remove` holds while
  the condition `worktreeRemovable` does, of the worktree the menu names in its params
  ([ADR 0166](0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md)). The menu also offers
  `worktree.showInFinder`, which opens its folder in the file manager.
- **The dialog that adds a worktree offers the branches no worktree has checked out**
  (`FormDialogModel.branches`), and its form refuses one that a worktree has: "Checked out in
  /r/demo-review".

## Considered options

- **The worktrees from an effect of their own,** read when the list opens. A list that opens
  would wait for a read, and the toolbar, which shows the button only with a linked worktree,
  would need it before any list opens.
- **`git worktree list` without `--porcelain`.** Its columns are for people, and a path with a
  space in it can't be told from the next column.
- **Refusing the removal in the steps,** as a commit with conflicted files is refused
  ([ADR 0107](0107-no-commit-is-offered-while-files-are-conflicted.md)). The menu would offer an
  item that only fails; the condition says it before the user picks it.
- **A model of its own for the dialog that adds a worktree.** The shell draws every dialog with a
  form from a `FormDialogModel`; a field of it for the branches a field offers keeps that.

## Consequences

- `src/types.zig` has `WorktreeInfo`, `Status.worktrees`, `WorktreeItem`, `WorktreeListModel`,
  `KnownWorktrees`, `FormDialogModel.branches` and `worktree` in `ChangesModel`,
  `HistoryModel` and `StashModel`; `src/texts.zig` has the words of the list.
- `src/exec/status.zig` reads and parses the worktrees; a snapshot runs one more command.
- `test/journey_worktrees.zig` checks the list's words, the menu of the main and of a linked
  worktree, and the branches the dialog offers; `test/exec_test.zig` and
  `test/fake_git_test.zig` check the worktrees a status lists.
