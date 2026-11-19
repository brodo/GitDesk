# A worktree is the working tree a repository has open

A repository of git can have more than one working tree: the main one, whose folder holds the
repository, and linked ones that `git worktree add` makes, each with a branch, an index and
changes of its own. GitDesk added and removed worktrees, and its worktree list offered to switch
to one: `Op.SwitchWorktree` asked the shell for `Worktree.Open`, an effect without an executor
that a shell could only fail, and then read the status of the folder that was open. A core
serves one window ([ADR 0049](0049-a-constant-sets-a-param-a-blocking-request-is-in-running-and-a-core-serves-one-window.md)),
so a worktree is opened in that window or nowhere.

- **The app core makes a worktree current, as a switch of repositories does.** The list of
  repositories holds a repository once, by the path it was added with
  ([ADR 0013](0013-repositories-are-identified-by-path.md)), and the repository has one of its
  worktrees open: its own folder, or another (`App.worktree`). The calls act on the working
  tree that is open (`App.workTree`): it is their subject, the status is read there, and the
  views show it. `Op.SwitchWorktree` asks for `Git.Status` of the worktree, then for `State.Open`
  with the repository and the worktree
  ([ADR 0138](0138-the-saved-state-names-the-working-tree-the-core-shows.md)); when it ends, the
  worktree is open, and what the model
  held of the one before is forgotten, as a switch of repositories forgets it. Its subject is
  the worktree it opens, and it is one of the operations that change what is current
  (`isRepositoryOp`), whose steps no switch drops.
- **A worktree is named by its folder:** `Worktree.worktree` is the absolute path, as
  `git worktree list` names it and the status lists it (`WorktreeInfo.path`). The main worktree
  is the repository's own folder: picking it opens no other. A worktree the list holds as a
  repository of its own, added by its path, is a repository whose main worktree is another.
- **The repository keeps the worktree it has open, saved with it.** `State.Open` takes an
  `OpenRepository`, the repository and the worktree open in it or none, and the saved state
  keeps the worktree of each repository that has another one open (`SavedState.worktrees`). A
  switch to a repository opens it with the worktree it had open, and so does the next start, for
  the repository that was current and for each one tried after it.
- **A worktree whose folder is gone gives way to the repository's own folder.** At the start, in
  a switch of repositories and after a removal, the status of the worktree is read first; if git
  fails to read it, the status of the repository's folder is, and the repository has its own
  folder open from then on, in the model and in the saved state (ADR 0138). A worktree picked in
  the list whose folder is gone fails the switch with git's words, and the working tree open
  stays.
- **`Worktree.Open` is gone.** Nothing needs the shell to open a worktree: the core opens it.
- **What is opened or copied of the repository is of the working tree open:** opening it in the
  editor, a terminal or the file manager, copying its path, and the path of a file. Its name is
  the repository's, its alias or the last part of its path. `Op.OpenExternal` opens the worktree
  its params name, from the menu of a worktree (`worktree.showInFinder`).
- **A worktree opens in its repository's window**
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)): the window keeps its
  repository when the worktree changes, and two worktrees of one repository are not open side
  by side.

## Considered options

- **A worktree is a repository of its own in the list,** opened by `State.Open` of its path as
  any repository. The core would need nothing new, but the list would hold one row per worktree,
  each a repository GitDesk knows and must forget, and the worktree list would be another way to
  add to the list of repositories.
- **A shell opens a worktree in a window of its own.** The shell would start a second core for
  it, with a saved state of its own, and every shell would decide when to. One core serves every
  window ([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)); whether
  a worktree opens in a window of its own there is a decision of the app's.
- **One worktree saved for the current repository only.** A switch to another repository and
  back would open the repository's own folder, and the worktree that was open would be lost.
- **Saving the repository's own folder when its worktree is gone.** The status that fails comes
  after `State.Open`; writing the state again in the same call would make a read of the status a
  reason to write it, and a worktree whose folder is only unreachable for a moment would be
  forgotten. ADR 0138 takes it, with the status read first.
- **Reading the status before `State.Open`.** The saved state would name only what opened, but a
  switch of repositories asked for `State.Open` first. ADR 0138 takes it for every operation
  that opens a working tree.

## Consequences

- `src/types.zig` has `OpenRepository`, `RepositoryWorktree` and `SavedState.worktrees`;
  `Op.SwitchRepository` and `Op.SwitchWorktree` have the request `OpenRepository`, and
  `State.Open` takes it. `src/machine.zig` has no `Worktree.Open`.
- `src/app.zig` has `App.worktree`, `App.open_worktrees` and `App.workTree`, which `subject`,
  `dropped` and `takeStatus` read; `setCurrent` takes the repository and its worktree.
  `Kept.candidates` names a repository and its worktree, and `Op.SwitchRepository` has
  candidates too.
- `src/exec/store.zig` saves the worktree of each repository, and forgets it with the
  repository.
- `test/journey_worktrees.zig` opens a worktree, switches away and back, starts again with one
  whose folder is gone, and checks what the calls act on.
