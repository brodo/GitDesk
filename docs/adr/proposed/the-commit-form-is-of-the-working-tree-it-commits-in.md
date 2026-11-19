# The commit form is of the working tree it commits in

The app core holds one commit form for the whole app (`src/app.zig`): the message, the form
`CommitMessageForm` (`t.CommitMessageFields`, `summary` and `description`), which opens with
the app core and outlives its view; the options of the next commit, `App.commit_options`, an
`EnumSet` of `t.CommitOption` that `Op.SetCommitOption` toggles
([ADR 0171](../0171-the-commit-options-are-a-menu-whose-model-says-what-is-on.md)); and amend
mode, `App.amending`, which `Op.BeginAmend` sets with the message of the last commit and
`Op.StopAmend`, `Op.Commit` and `Op.AmendCommit` clear.

`App.setCurrent`, which a switch of repository or of worktree runs, clears `amending` and
leaves the message and the options as they are. A message written for one repository is
offered in the next one opened, with the options on, while amend mode is left; the message of
the commit amended stays in the form, to be committed in another repository as a new commit.
Nothing of the three is saved: a restart opens an empty form with no option on.

## Decision

- **The form is of a working tree.** Each working tree has its own HEAD and index, so amend
  mode, which amends its HEAD, and a message, written for its changes, belong to it: the main
  worktree and each linked worktree of a repository have a form of their own, keyed by the
  path `App.workTree` returns.
- **The app core keeps a draft per working tree:** `App.drafts`, a map from the path to a
  `Draft`, the message's two fields, the options on, and whether amend mode is on. The form, the
  options and `amending` stay where they are and are what the open working tree shows.
- **A switch keeps and brings back.** `App.setCurrent` stores the form, the options and
  `amending` of the working tree it leaves into its draft, and takes those of the one it
  opens from its draft, or an empty form, no option and no amend mode where it has none. The
  fields come back untouched, so a field's error shows as it did.
- **A draft is dropped where its form would be empty:** a commit, an amend, `Op.StopAmend`, or a
  message cleared by hand with no option on leaves no entry. A repository removed from GitDesk
  drops the drafts of its working trees, and so does a worktree removed.
- **A call that ends in a working tree not shown changes that tree's draft,** not the form
  shown: a commit or an amend made there clears its draft.
- **Drafts are saved across a restart.** The saved state, `state.json` (`src/exec/store.zig`),
  gains `drafts`, a list of a working tree's path and its `Draft`, read at the start with the
  rest of the state. They are written by an effect of their own, `State.Drafts`, at a switch of
  working tree and when the app quits, not at each key typed: the store writes and syncs the
  whole file at each write.

## Considered options

- **One form for the app,** as now. A message and options written for one repository are
  committed in another by a click.
- **A draft per repository,** whatever worktree is open. Two worktrees check out two branches
  with their own changes and HEAD; amending in one would be offered in the other.
- **Keep drafts only while the app runs.** It costs no change of the saved state and of the
  header, but a message is lost at a restart, which a crash makes without asking.
- **Save at each edit of the message.** A write and a sync of `state.json` per key typed.
- **Keep the options for the app, and the message per working tree.** An option such as
  bypassing the hooks is chosen for one commit in one place, as the message is.
- **Keep the draft in git,** in `.git/GITDESK_MSG` or `COMMIT_EDITMSG`. The executors would
  write in git's folder by a path git keeps to itself, and `COMMIT_EDITMSG` is git's to
  overwrite.

## Consequences

- To undo: the part kept while the app runs is a change of the app core alone. Saving across a
  restart is hard to undo: `t.SavedState`, the result of `State.Read`, is in the C header and
  gains `drafts`, `State.Drafts` is an effect every world of the simulator implements, and an
  older GitDesk skips the field, as the store reads a file of another version. The saving part
  is put to the user by itself, apart from the rest.
- `src/app.zig`: `drafts`, `Draft`, and `setCurrent` storing and taking; removing a repository
  or a worktree drops its drafts. `src/app/steps.zig`: the ends of `Op.Commit`,
  `Op.AmendCommit`, `Op.StopAmend` and `Op.BeginAmend` act on the draft of their subject where
  it is not the working tree shown.
- `src/types.zig`: `Draft`, and `SavedState.drafts`. `src/exec/store.zig`: `Saved.drafts`, and
  the executor of `State.Drafts`. `src/machine.zig`: `State.Drafts`, among the effects of
  `Op.SwitchRepository`, `Op.SwitchWorktree`, `Op.AddWorktree` and the quit.
- The fake git keeps the drafts of the saved state as it keeps the rest of it.
- The journeys: a message and the options written in one repository are gone in another and
  back on the return; amend mode comes back with its message; a worktree's form is its own;
  a restart brings the drafts back.
- The open question of TODO.md's app core leaves it.

Unproven, and tried first: nothing of git. The quit that saves relies on
[ADR 0174](../0174-a-shell-quits-through-the-core-and-a-call-that-cant-be-cut-short-ends-first.md),
decided and not built: until a shell quits through the core, the draft of the working tree open
at the quit is the one saved at the last switch.

Open for the user:

- Whether the drafts are saved across a restart (recommended, as above), or kept only while
  the app runs, which is not hard to undo.
- Whether a draft is a working tree's (recommended) or a repository's, shared by its
  worktrees.
- Whether amend mode is saved across a restart with the message. Recommended: yes; the form
  says "Amending: {summary}" of the last commit the status reads, which may have changed
  outside GitDesk since.
