# A stash is of the branch it was made on, as GitHub Desktop marks it

On `feature`, Switch Branch to `main` with "Leave my changes on feature": `main` then shows
Stashed Changes, the changes left on `feature`. Restoring them there puts them on `main`, and
discarding them asks "Are you sure you want to discard the stash of main?". A stash made in a
terminal shows the same way, and Restore pops it. Stash All Changes where Stashed Changes is
shown makes a second stash without a word, and the view shows only the newest of the repository.

In the code: `Git.StashPush` runs `git stash push --quiet --include-untracked`, and
`Git.StashPop` and `Git.StashDrop` take `stash@{0}`, whoever made it. The status counts every
entry from `# stash <n>` of `git status --porcelain=v2 --show-stash`, and reads `stashFiles` from
`stash@{0}`.

GitHub Desktop, in `desktop/desktop` (branch `development`):

- **Marks its stashes by the branch, in the message.** `createDesktopStashEntry` in
  `app/src/lib/git/stash.ts` runs `git stash push -m '!!GitHub_Desktop<branch>'`
  (`createDesktopStashMessage`). `getStashes` lists the entries with
  `git log -g refs/stash --` and the fields `%gD`, `%H`, `%gs`, `%T` and `%P`, and keeps those
  whose message matches `/!!GitHub_Desktop<(.+)>$/` (`extractBranchFromMessage`): any other is
  not shown, restored or dropped, and only counted for its statistics.
- **Shows one stash of a branch, the newest.** `getLastDesktopStashEntryForBranch`, and
  `loadStashEntriesReadCore` in `app/src/lib/stores/git-store.ts`, keeps the first entry of each
  branch; `currentBranchStashEntry` is that of the current branch, read only where the tip is a
  branch (`TipState.Valid`).
- **Overwrites it after asking.** Stashing where the current branch has one,
  `createStashForCurrentBranchCore` and `checkoutAndLeaveChanges` in
  `app/src/lib/stores/app-store.ts`, first shows `ConfirmOverwriteStash`
  (`app/src/ui/stash-changes/overwrite-stashed-changes-dialog.tsx`): "Overwrite Stash?", "Are
  you sure you want to proceed? This will overwrite your existing stash with your current
  changes.", and a destructive "Overwrite". Confirmed, `createStashAndDropPreviousEntry` makes
  the new stash and then drops the old one. A switch of branches asks it too, from the dialog
  that offers to leave the changes (`stash-and-switch-branch-dialog.tsx`) and from the setting
  that always leaves them.
- **Makes none on a detached HEAD or before the first commit.** `createStashForCurrentBranchCore`
  stashes nothing without a branch, and `_checkoutBranch` brings the changes along where the tip
  is not a branch (`UncommittedChangesStrategy.MoveToNewBranch`).
- **Pops and drops by place, found by the commit.** `popStashEntry` and `dropDesktopStashEntry`
  look the entry up by its commit among the entries listed, and run `git stash pop` or
  `git stash drop` with its place, `stash@{<n>}`.
- **Takes the stash along when a branch is renamed.** `renameBranchCore` calls `moveStashEntry`
  with the branch's entry: `git commit-tree` with its tree and parents and the message
  `On <new>: !!GitHub_Desktop<new>`, `git stash store -m` that message, and the drop of the old
  entry.
- **Leaves the stash of a branch that is deleted** (`deleteBranchCore` touches no stash).

What git does, tried with git 2.54.0 (`test/exec_test.zig`, "git keeps the branch a stash names in
its message, by place, and a commit stored again"): `-m '!!GitHub_Desktop<main>'` is listed as
`On main: !!GitHub_Desktop<main>`, and two of them lie one above the other; without `-m` it is
`WIP on main: …`, and on a detached HEAD `On (no branch): …`. A stash below the newest is popped
and dropped by its place; by its commit, git refuses. `git branch -m` leaves the message as it
was; the commit made again with `git commit-tree` and stored with `git stash store` is the newest
entry, and pops as the one it was made from.

## Decision

- **GitDesk marks a stash as GitHub Desktop does,** with GitHub Desktop's own marker:
  `Git.StashPush` runs `git stash push --quiet --include-untracked -m '!!GitHub_Desktop<branch>'`
  on the current branch. An entry is a branch's where its message ends with
  `!!GitHub_Desktop<branch>`; one GitHub Desktop made is GitDesk's too, and the other way round.
  An entry without the marker, made in a terminal or by another app, is no branch's: it is not
  counted, shown, restored or dropped, and stays on git's stack.
- **A branch has one stash, the newest of its name,** which Stashed Changes shows. `Status.stash`
  says that the current branch has one, and `Status.stashFiles` are its files, read by its
  commit; the diff of one of them is read from that commit.
- **Stashing where the branch has one asks "Overwrite Stash?"** in `ConfirmOverwriteStashDialog`:
  "Are you sure you want to proceed? This will overwrite the stash of {branch} with your current
  changes.", with "Overwrite", which destroys what can't be got back. It asks before Stash All
  Changes, before a switch that leaves the changes, chosen in the dialog or by the setting, and
  before the stash a rebase, a reorder or a squash makes first (ADR 0210). Confirmed, the
  executor of `Git.StashPush` makes the new stash and then drops the branch's older one, which
  it found before the push; a push that stashes nothing drops nothing.
- **No stash off a branch.** While HEAD is detached or the branch has no commit, Stash All
  Changes is not offered, a switch brings the changes along without asking, and a rewrite over
  changes is not offered a stash: it goes as without one, and git refuses it.
  `Git.StashPush` fails there before git is asked.
- **Restoring and discarding find the entry first,** and pop or drop it by its place
  `refs/stash@{<n>}`, in the same work; where the branch has none they fail and run nothing.
- **A rename takes the branch's stash along,** as GitHub Desktop's `moveStashEntry` does: after
  `git branch -m`, its newest entry is made again with `git commit-tree`, stored with the message
  of the new name, and dropped. It becomes the newest of git's stack.
- **A branch deleted keeps its stash** on git's stack; a branch made later with its name has it.

## Considered options

- **The repository's stash, as it was.** A branch shows and restores what was put away on
  another, and the discard names the wrong branch.
- **`-m GitDesk`, the branch read from git's `On <branch>: `.** No branch name of GitDesk's own,
  and several stashes per branch. GitHub Desktop names the branch in its marker, keeps one per
  branch, and reads neither the other's stashes.
- **A marker of GitDesk's own,** `!!GitDesk<branch>`. In a repository also opened in GitHub
  Desktop, a branch would have two stashes, one of each app, each unseen by the other.
- **Several stashes of a branch, the newest shown.** GitHub Desktop asks and overwrites; one of
  several older ones could be reached by neither app.
- **Find the stash by `%gs` alone, any entry that names the branch.** A stash made in a terminal
  would be restored or dropped by a button that knows nothing of it.
- **Keep the branch in GitDesk's saved state.** It falls out of step with git's stack as soon as
  a terminal pops or drops an entry, and is lost with the state file.
- **A stash of `(no branch)` on a detached HEAD.** GitHub Desktop makes none there.

## Consequences

- To undo: hard. The marker is a format on disk: GitDesk writes it into git's stash list, and a
  GitDesk that read another would no longer show, restore or overwrite the stashes made before.
  The C header gains the view `ConfirmOverwriteStashDialog`, the cases `stash` and `checkout` of
  `StashFor` and the state `repo.onBranch`; the settings a shell passes and the effects every
  world implements stay as they are.
- `src/exec/stash.zig`: the marker, the list of the entries and the branch's entry; `push`
  stashes with the marker and drops the older entry; `drop` and `stashPop`
  (`src/exec/conflicts.zig`) take the branch's entry by place; `branches.rename` moves it.
  `src/exec/status.zig` lists the entries where `# stash` counts one, and reads the files of the
  branch's by its commit; `src/exec/changes.zig` reads the diff of a file of it.
- `src/machine.zig`: `ConfirmOverwriteStashDialog` and the routes to it (`StashAll.Route`,
  `Checkout.Route`, `SwitchBranch.Route`, `StashBeforeRebase.Route`, `OverwriteStash.Route`); the
  conditions `changesOnBranch`, `notOnBranch`, `leavesChangesOverStash`, `stashesForCheckout`
  and `stashesForRebase`. `Op.StashAndCheckout` closes every dialog when it is done, the one
  that overwrites over the switch's.
- The fake git: a `Stash` names its branch, or none for a stash made outside without the marker;
  the status, a pop and a drop take the current branch's newest; a push drops the older; a rename
  moves it; a stash from outside is now and then the user's own.
- The row of `docs/decisions.md` names the sources above.
