# The saved state names the working tree the core shows

An operation that opens a working tree wrote `State.Open` and then read its status. A status that
failed left the saved state naming another current repository than the core showed. A start or a
switch whose saved worktree was gone opened the repository's own folder, and the saved state kept
naming the worktree, which each start tried again. A removal saved the repository its request
named as current before it read it, and when that one's folder was gone and the next opened, the
saved state still named the first.

- **The status first, then the save, then the model.** `Op.SwitchRepository`,
  `Op.SwitchWorktree`, `Op.AddLocalRepository`, `Op.CreateRepository` and `Op.CloneRepository`
  read the status of the working tree they open, then ask for `State.Open` of it; the model
  takes the status, held in `Kept.held`, once that is done. A read that fails, or a save that
  fails, leaves the model and the saved state as they were.
- **A start saves what opened.** `Op.LoadAppState` asks for `State.Open` after the status of the
  working tree that opened, where the saved state named another: a repository whose worktree is
  gone is saved with its own folder, and one that opened in place of a repository that is gone
  is saved as current. A start where none opens leaves the saved state as it is: the repository
  it names opens once its folder is back, such as a disk plugged in again.
- **A removal is saved once it is known what opens.** Removing the current repository reads the
  candidates first, skipping one that fails whatever the error, and then asks for
  `State.Forget` with the one that opened as current, with its worktree, or with none. The model
  forgets the repository as the saved state does. A repository that is not the current one is
  forgotten at once, with the current one and its worktree as current. `ForgetRepository` has
  `worktree`. A folder that stays, or a forgetting that fails, ends the call with nothing read
  ([ADR 0122](0122-a-removed-repository-goes-to-the-trash-through-the-shell.md)).
- **The invariant.** With nothing in flight, the saved state of the fake names the current
  repository of the core and the worktree open in it; while the core shows none, it names none,
  or one whose folder is gone.
- **The saved state names the windows open at the last quit,** in place of a current repository
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)): a call that opens a
  repository in a window saves it among the repositories, with its worktree, after its status;
  the start opens a window for each repository saved, and its writes take the turn
  `SavedState`.

## Considered options

- **Save first, and save back what the core shows when the read fails.** A second write that can
  fail, and `State.Open` can't name none.
- **A save after the status of the repository that is current only.** Opening needs the model
  changed before its status is taken; holding the status keeps the two in step.
- **Let a start forget a current repository that is gone.** An unplugged disk would lose its
  place as the current one.
- **Forget first, as before, and forget again with none current** when no repository opens. A
  second write; one that fails leaves the two apart.

## Consequences

- `Kept` has `saved`, what the saved state names as far as the call knows, and `held`.
- `Op.LoadAppState` lists `State.Open`. `store.forget` takes a `ForgetRepository`.
- A switch whose status can't be read leaves the saved state on the repository shown; a new
  repository whose status can't be read is not added to the list
  ([ADR 0137](0137-a-status-read-that-fails-after-a-command-is-read-again-and-then-said.md)).
- A removal of the current repository reads the next one while the model still shows the one
  removed.
- A worktree whose folder can't be read for a moment, at a start or a switch, is no longer the
  one its repository opens: the saved state names the repository's own folder, as the model
  does. [ADR 0115](0115-a-worktree-is-the-working-tree-a-repository-has-open.md) refused that,
  and the status that failed after `State.Open` with it.
