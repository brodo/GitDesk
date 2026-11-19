# A stash is of the branch it was made on

git keeps one stack of stashes for the whole repository, shared by its worktrees.
`Git.StashPush` runs `git stash push --quiet --include-untracked` (`src/exec/stash.zig`),
`Git.StashPop` `git stash pop --quiet` and `Git.StashDrop` `git stash drop --quiet`, each on
the newest entry, `stash@{0}`, whoever made it. The status counts every entry from the line
`# stash <n>` of `git status --porcelain=v2 --show-stash`, sets `Status.stash` when there is
one, and reads `Status.stashFiles` from `stash@{0}` (`stash_files_args` in
`src/exec/status.zig`). The stash view speaks of the current branch: `StashModel.branch` is
the current branch, and `ConfirmDiscardStashDialog` asks "Are you sure you want to discard the
stash of {branch}?" (`texts.Asked.discardStash`).

A switch of branches that leaves the changes behind, `Op.StashAndCheckout`, runs
`Git.StashPush` and then `Git.Switch`, from `SwitchBranchDialog`'s "Leave my changes on
{branch}" or from the setting `branchSwitchBehavior = stash` (`Checkout.Route`). Nothing
brings the stash back on a return to that branch. On the branch switched to, the stash view
shows those changes as the stash of that branch, restoring them pops them there, and
discarding them names that branch.

What git does was tried by hand with git 2.54.0, in a repository of its own:

- `git stash push -m <message>` writes the entry's reflog message as `On <branch>: <message>`,
  and without `-m` as `WIP on <branch>: <sha> <subject>`; with HEAD detached the branch is
  `(no branch)`. A branch's name can't hold `:` (`git check-ref-format --branch 'a:b'`
  fails), so the name ends at the first `: `.
- `git stash list --format='%gd%x09%H%x09%gs'` lists each entry's place `stash@{<n>}`, its
  commit and that message, the newest first.
- `git stash pop stash@{<n>}` and `git stash drop stash@{<n>}` take an entry below the newest.
  Given the entry's commit in place of its place, both fail: "is not a stash reference".
- `git branch -m` leaves the message as it was. `git stash drop` of the entry, then
  `git stash store -m 'On <new>: <message>' <commit>`, puts the same commit back on top with
  the new name; `store` writes the message as it is given.
- A pop that stops at a conflict keeps the entry, as GitDesk's `conflictsLeft` has it.

## Decision

- **GitDesk's stash is named by its message.** `Git.StashPush` runs
  `git stash push --quiet --include-untracked -m GitDesk`, and git lists it as
  `On <branch>: GitDesk`. An entry is GitDesk's where its message is exactly that, and it is the
  stash of the branch it names. One made outside GitDesk, with git's `WIP on …` or with another
  message, is no stash of any branch to GitDesk: it is not counted, shown, restored or dropped,
  and stays on git's stack as it is.
- **The status reads the current branch's stashes.** Where `# stash` counts any entry, the
  executor of `Git.Status` lists them (`git stash list --format=…`, beside the history, as the
  files of the stash are read now) and keeps those of the current branch. `Status.stash` says
  that the current branch has one; `Status.stashFiles` are the files of its newest, read by its
  commit (`<sha>`, `^<sha>^1`, `^<sha>^2`) in place of `stash@{0}`.
- **A branch can have several,** as git stacks them: a stash made where the branch has one
  goes on top of it. The view shows the newest of the current branch; restoring and
  discarding take that one, and the next of the branch is shown after it.
- **Restoring and discarding find the entry first.** `Git.StashPop` and `Git.StashDrop` list
  the entries, find the newest of the current branch, and pop or drop it by its place,
  `stash@{<n>}`; without one they fail and run nothing. git takes no commit there, so the
  place is found in the same work, right before the command.
- **A detached HEAD's stash is `(no branch)`'s,** as git names it: every stash GitDesk made
  while HEAD was detached is one stash of that name. A rebase that waits detaches HEAD, so its
  stash is not the branch rebased while it waits.
- **A switch that leaves the changes keeps them on the branch left,** as `Op.StashAndCheckout`
  does now: they are the stash of that branch, shown when it is checked out again, and not on
  the branch switched to. Nothing restores them by itself on the return.
- **A branch GitDesk renames takes its stashes along.** `Git.BranchRename`, after
  `git branch -m`, drops each of the branch's entries and stores its commit again with the new
  name, oldest first, so their order among themselves is kept; they move to the top of git's
  stack. A branch renamed outside GitDesk leaves its stashes under the old name, shown again
  once a branch of that name is checked out.
- **A branch deleted keeps its stashes on git's stack.** GitDesk neither shows nor drops them;
  a branch made later with the same name has them.

## Considered options

- **The repository's stash, as now.** The view of one branch shows and restores what was put
  away on another, and the discard names the wrong branch.
- **Name the branch in the message ourselves,** `-m "GitDesk: <branch>"`. git names it already,
  in every entry; a second name could differ from git's.
- **Find the stash by `%gs` alone, any entry of the branch.** A stash the user made in a
  terminal would be restored or dropped by a button that knows nothing of it.
- **Keep the branch in GitDesk's saved state,** a table from stash commits to branches. It is lost
  with the state file, and falls out of step with git's stack as soon as a terminal pops or
  drops an entry.
- **One stash per branch,** refusing to stash where the branch has one. A switch that leaves
  changes would fail on a branch that has a stash, and git can't merge two stashes.
- **Pop the branch's stash on a return to it.** A switch then changes the working tree beyond
  what was asked, and can stop at a conflict.
- **Drop the stashes of a branch deleted.** Changes would be lost by a deletion whose dialog
  is about commits.
- **Find the entry by its commit,** which doesn't move. git refuses it to `pop` and `drop`.
- **A notes ref or a ref of GitDesk's own** (`refs/gitdesk/stash/<branch>`). A stash git
  doesn't list, which a terminal's `git stash` doesn't see or restore.

## Consequences

- To undo: a change of the executors, the status and the fake git; the stashes GitDesk made
  stay on git's stack, ordinary stashes with the message `GitDesk`. Not hard to undo: the C
  header, the logs, the settings a shell passes and the effects every world implements stay
  as they are.
- `src/exec/stash.zig`: `push` passes `-m GitDesk`; `drop` finds the entry. `src/exec/conflicts.zig`:
  `stashPop` finds it. `src/exec/branches.zig`: the rename stores the branch's entries again.
  A function shared by them lists the entries and parses `On <branch>: GitDesk`.
- `src/exec/status.zig` lists the entries where `# stash` counts one, keeps the current
  branch's and reads the files of its newest by commit; `Status.stash` and `stashFiles` say so
  in their doc comments. `Status.stash` stays a `bool`.
- `src/machine.zig`: the comment of `StashView` and `Op.StashAll` say the stash of the current
  branch; no condition changes.
- The fake git: a `Stash` of `test/fake_git/repository.zig` holds the branch it was made on;
  `stashChanges`, `newestStash` and `dropStash` take the current branch's; a rename moves them;
  a stash made outside (`test/fake_git/outside.zig`, case 7) is sometimes the user's own,
  which the status leaves out.
- `docs/architecture.md` says so where it describes the stash and the status snapshot;
  README.md where it lists the stash;
  [ADR 0162](../0162-gitdesk-names-the-oldest-git-it-runs-with-and-checks-it-at-start.md) is
  unchanged: `# stash` still tells whether to list the entries.
- The journeys of the stash and of a switch that leaves changes check that the view of the
  branch switched to shows no stash, and that the branch left shows it again.

Unproven, and tried first: a test in `test/exec_test.zig` that holds what is listed above
against git: the message `On <branch>: GitDesk` and `(no branch)`, a pop and a drop by place
below the newest, both refused by commit, the message kept by `git branch -m`, and
`git stash store` that names the new branch.

Open for the user:

- Whether a stash GitDesk didn't make is shown at all, for example in a list of the
  repository's stashes apart from the branch's. Recommended: no, as decided above.
- Whether a deleted branch's stashes stay (recommended, as above) or are dropped with it, or
  the dialog offers a box for it. Either way, whether `DeleteBranchDialog` says that the branch
  has stashed changes: the status would carry the branches that have one, and `t.Status` is in
  the C header, so that part is hard to undo and would be put apart.
- Whether the stash view says how many older stashes the branch has, which needs a count in
  `StashModel` and so a change of the header. Recommended: not now.
- Whether a stash made while HEAD is detached is `(no branch)`'s (recommended, as above), or
  stashing is not offered while HEAD is detached.
