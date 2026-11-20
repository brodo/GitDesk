# Known limits

What GitDesk does not do, and is not planned to: each is a limit the user accepted. A limit
is accepted where GitHub Desktop has it too; anything else that is known and not done is in
[TODO.md](../TODO.md).

## Operations

- **A merge, a rebase, a cherry-pick and a reset can't be cancelled.** Killed halfway, git
  would leave the repository between two states.
- **A full disk is worded as git's.** It ends an effect with `Git.Failed` and git's words, as
  any git that failed: nothing but those words tells it from another failure
  ([ADR 0165](adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)).
- **Giving up the conflicts a stash pop left** is `git reset --merge`: a change that was in the
  index before the pop is lost, and a file the stash had untracked stays
  ([ADR 0071](adr/0071-the-status-names-why-files-are-conflicted.md)). GitDesk leaves nothing
  in the index between its calls, so only a change added outside it is lost.

## The status

- **A snapshot is up to seven git commands after every operation,** run in three rounds that
  each wait for their slowest command.
- **A commit whose date is more than a day after a commit made later shows as unpushed.**
  `git name-rev` marks the commits of a page that a branch of a remote holds, and walks only
  the commits less than a day older than the oldest of them.
- **A renamed file is a deleted and a new one** in the changes, so the filter's `new` and
  `deleted` hold for its two halves
  ([ADR 0153](adr/0153-the-app-core-filters-the-changed-files.md)).

## Branches

- **A remote's branch checked out where two remotes' fetch refspecs cover its ref** (`team` and
  `team/one`, which `git remote add` refuses and a config edited by hand can have): `git switch
  --create --track` fails with "ambiguous information for ref" and leaves the new branch made,
  with no upstream and not checked out
  ([ADR 0215](adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)).

## Picked lines

- **A commit takes the lines as their diff was last read:** the patch fails if the last commit
  or the file's lines changed since
  ([ADR 0113](adr/0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md)).
- **While white space is hidden, no line can be picked:** hidden white space is in no request.

## The macOS shell

- **Menu items have no symbols.**
