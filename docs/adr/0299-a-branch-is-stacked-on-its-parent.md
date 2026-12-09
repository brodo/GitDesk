# A branch is stacked on its parent

## What a person sees

**What happens now.** New Branch… makes a branch from the branch checked out ("Your new branch
will be based on your currently checked out branch (feature/login)."), and GitDesk keeps nothing
of where it came from. A person who splits a change into pull requests that build on one another,
`main` ← `feature/api` ← `feature/ui`, sees nothing in the sidebar when `feature/api` gets new
commits, a review's fixes, and `feature/ui` lacks them. To bring them over they check out
`feature/ui` and pick Rebase Current Branch… onto `feature/api`, and again for each branch above
it. Once `feature/api` is squashed into `main` on GitHub, the rebase of `feature/ui` onto `main`
replays the commits of `feature/api` that `main` holds only as a squash, and stops on conflicts
the person has to resolve by hand, or skip one by one.

**What GitHub Desktop does.** Nothing of it: no branch has a parent, and no command of
`app/src/lib/git/` of `desktop/desktop` rebases more than the branch checked out. Its source
names no parent branch, git-flow, stack or `--update-refs`.

**What Tower does.** A branch has a parent branch (Help, *Branch Dependencies*, *Working with
Stacked Branches*, Mac):

- "When you create a branch from another branch, Tower sets the starting point as the parent
  automatically"; the menu of a branch in the sidebar changes it, "Track Parent Branch", and
  offers "base branches and direct ancestors", any other branch through a dialog.
- When a parent gets new commits, Tower marks its children as needing a restack, by an icon on
  their row in the sidebar and a hint over their history.
- **Restack**, in the menu of a branch, "rebases each child branch onto its parent, continuing up
  to the trunk branch": the branch and those under it, down to `main`.
- Compare preselects the parent; Settings › General › "Stack branches under parent branches"
  shows the children under their parent in the sidebar. Stacks are kept on the Mac alone, "can't
  be shared with teammates". Its help doesn't say where Tower keeps a parent.

## Decision

Tower's three parts, in GitDesk's words:

- **A parent kept as the branch is made.** New Branch… keeps the branch it is based on, the one
  checked out, as the new branch's parent; its explanation says so: "Your new branch will be
  based on your currently checked out branch (feature/api), and stacked on it." A branch made
  from a commit (Create Branch from Commit…, Create Branch from Entry…), from a detached HEAD or
  from a remote's branch has none.
- **Parent Branch** in the menu of a local branch's row, a submenu: **None**, then the other
  local branches, the parent checked. A choice keeps it at once. A branch stacked on the branch,
  or on one stacked on it, is not offered: a stack has no loop. Branch › Parent Branch is the
  same submenu for the branch checked out, as the menu bar lists every item of a context menu.
- **The mark "Behind parent"** on the row of a branch whose parent has commits it lacks, beside
  "Not published" and "Fully merged", where the parent is another branch than the default one.
  Every branch made from `main` lacks its newest commits most of the time, and Update from main
  is there for it; the mark says that a stack needs a restack. The history of such a branch
  shows a bar over its commits, "feature/ui is 2 commits behind its parent feature/api.", with
  the button Restack.
- **Restack**, in the menu of a branch's row and in the bar while the branch or a branch under it
  is behind its parent, and Branch › Restack for the branch checked out, dimmed otherwise. It
  brings each branch of the line from the branch down to the first one whose parent has no
  parent onto its parent, the lowest first, each with its own commits alone: those its parent and
  the commit it was last on its parent at don't have. It is one rebase: a conflict stops it as a
  rebase stops, with Continue and Abort as GitDesk has them, and Abort leaves every branch as it
  was. Where a branch of it is on the remote it warns of a force push first, as a rebase does,
  and changes are stashed first, as there. The branch checked out before is checked out again
  after it. A branch of the line checked out in another worktree keeps it from starting.
- **The stack holds through what GitDesk does to it.** Renaming a branch in GitDesk renames it as
  the parent of the branches stacked on it. Deleting a branch in GitDesk stacks its children on
  its parent, or on none: after `feature/api` is merged and deleted, `feature/ui` is on `main`,
  and Restack brings it there with its own commits alone, the squash of `feature/api`
  notwithstanding. A parent deleted or renamed outside GitDesk leaves its children with no
  parent until one is picked.

It is what a person who stacks pull requests needs: the stack is kept, its state shows, and one
action brings it up to date. Showing the children under their parent, Tower's setting, is a step
of its own, later.

**Where the parent is kept.** In git's config of the repository, as git keeps a branch's
upstream: `branch.feature/ui.gitdeskParent = feature/api`, and the commit the branch was last on
its parent at, `branch.feature/ui.gitdeskBase`, which Restack leaves out with the parent's
commits. git renames, copies and deletes the section `branch.<name>` with the branch, a key git
doesn't know too, so a stack holds through `git branch -m` and `git branch -D` in a terminal
([test/exec_test.zig](../../test/exec_test.zig), "stacked branches: a key of a branch's own in
git's config goes with it as git renames, copies and deletes it"). The pins and the commit
templates are kept in GitDesk's saved state, to keep git's config as the person wrote it
([ADR 0293](0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md),
[ADR 0292](0292-gitdesk-keeps-commit-templates-of-its-own.md)); a parent is no way of GitDesk's
showing a branch but a fact of the branch, as its upstream is, which git-flow keeps there as
well (`gitflow.branch.<name>.base`), and which every worktree of the repository shares.

## The machine and the types

- **What git's status says.** `t.BranchTip` gets `parent: ?[]const u8`, the parent its config
  names where that branch exists, `base: ?[]const u8`, and `behindParent: u32`, the commits of
  the parent the branch lacks (`git rev-list --count <branch>..<parent>`), counted where the
  parent is another branch than the default one. The keys are read with the config the status
  reads now (`branch_config.zig`, `branch\..*\.gitdesk(parent|base)`); git lists them in lower
  case. `src/exec/stack.zig` writes them.
- **Making a branch.** `CreateBranchRequest` gets `parent: ?[]const u8`, set by the app core
  where the new branch is based on the branch checked out; `Git.Branch` writes the two keys after
  the branch is made, the base its tip.
- **The parent changed.** The action `branch.parent.set` of `BranchContextMenu` and of the Branch
  menu, with the branch and the parent, or none (`t.BranchParentPick`), and `Op.SetParentBranch`,
  whose effect `Git.SetParent` writes `gitdeskParent`, and as `gitdeskBase` the base kept where
  it is in the branch's history, else the merge base with the parent; none unsets both. The
  submenu's items are of the menu's model (`BranchParentItem`).
- **Rename and delete.** `Git.BranchRename` writes the new name into the `gitdeskParent` of the
  branches whose parent was the old one; `Git.BranchDelete` stacks the branches whose parent is
  the deleted one on its parent, or unsets theirs, each with the merge base of the deleted branch
  and its own as its base, before git's deletion.
- **The views.** `t.BranchRow.behindParent: bool`, marked "Behind parent"
  (`texts.behind_parent`); the history's model gets `behindParent: ?t.BehindParentBar`, the
  sentence, while the branch it shows is behind its parent.
- **Restack.** The actions `branch.restack` of `BranchContextMenu` and of the bar, and Branch ›
  Restack; `Restack.Route` warns of a force push and asks to stash as `Rebase.Route` does, then
  `Op.Restack` or `Op.StashAndRestack` run `Git.Restack` with `t.RestackRequest = { steps:
  []const RestackStep, back: ?[]const u8 }`, `RestackStep = { branch, parent, base }`, the lowest
  first, and the branch to check out again. The executor writes the steps of one interactive
  rebase as `rewrite.zig` writes them for a reorder: each branch's own commits, `git rev-list
  --reverse --no-merges <branch> ^<parent> ^<base>`, each a `pick`, then `update-ref
  refs/heads/<branch>` for every branch but the last, which the rebase itself moves, a `label`
  where each but the lowest starts, and at the end one `exec` that keeps as each one's
  `gitdeskBase` the commit it went onto: its label, the parent's tip for the lowest; `git rebase
  -i --onto <parent of the lowest> <last> <last>` runs them. git writes the refs of `update-ref`
  once the rebase ends, and the `exec` runs last, so Abort leaves every branch and base as it was
  ([test/exec_test.zig](../../test/exec_test.zig), "stacked branches: after its parent is
  squashed into the trunk, a stack restacks by the commits it was on" and "a restack aborted on a
  conflict leaves every branch of it where it was"). A stop on a conflict is the rebase that
  waits, as GitDesk shows it now.
- **git 2.38.** The step `update-ref` of a rebase is git 2.38's; the oldest git GitDesk runs with
  is 2.38.
- **The simulation's worlds** keep `parent` and `base` per branch in the fake git, write them as
  the executors do, and restack as git does.
- **The shell:** the mark of a row in `Sidebar.swift`, the submenu and Restack in `Menus.swift`,
  the bar of the history; parts `stacked`, `parent-branch` and `restack` of the smoke test.

## Consequences

- To undo: hard. Two keys per branch of a stack in git's config of each repository, which a
  GitDesk without the feature leaves there and other clients list; every world of the simulation
  keeps and restacks them; GitDesk needs git 2.38.
- No setting the shell passes changes. The executors of a branch's creation, rename and deletion
  write git's config besides git's command, and a new executor restacks.
- A parent is a local branch, by its name; a remote's branch is no parent. A stack is kept in
  each clone by itself, as Tower's is: a colleague's clone has none of it.
- A merge commit on a stacked branch is not picked again by Restack: the branch's commits are
  picked one by one.

## Considered options

- **The parent in GitDesk's saved state,** `state.json`, per repository, as the pins are
  ([ADR 0293](0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md)). It keeps git's config as the
  person wrote it. Refused by the user: the parent is a fact of the branch, which git moves and
  drops with it in a terminal, where the saved state keeps a name that names another branch or
  none.
- **The parent as the branch's upstream,** `git branch --set-upstream-to=feature/api`, which
  sets `branch.<name>.remote = .` and `branch.<name>.merge`. Refused: a branch has one upstream,
  and a stacked branch needs it for the remote's branch its pull request is pushed to.
- **git-flow's key, `gitflow.branch.<name>.base`.** Refused: `git branch -m` leaves it under the
  old name (the test above), git-flow unsets it as it finishes a branch, and it puts git-flow's
  section in every repository that stacks.
- **The parent found from the history, with no key,** as `git merge-base --fork-point` finds a
  base by the reflog. Refused: two branches at one commit, a parent that moved on, and a parent
  squashed and deleted all leave it unknown or wrong, and the reflog expires.
- **Restack by `git rebase --update-refs` of the last branch onto the default branch,** with no
  base kept. Refused: it replays every commit between, and once a parent is squashed into `main`
  those commits conflict with the squash (the test above); `--update-refs` also leaves a branch
  beside the line where it was ("stacked branches: rebase --update-refs moves the branches of a
  line onto the trunk, not one beside it").
- **A rebase per branch, one after the other.** Refused: a conflict in the middle leaves the lower
  branches restacked and the upper ones not, and Abort undoes only the last.
- **Restack of the branches stacked on the branch too,** Graphite's "Restack Full Stack".
  Refused: Tower's Restack goes down to the trunk, and restacking the top of the stack brings
  every branch of it.
- **The mark for every branch behind its parent, the default branch too.** Refused by the user:
  nearly every branch would carry it after each pull of `main`.
- **Restack only where git is 2.38 or newer, with an older git otherwise.** Refused by the user:
  GitDesk needs 2.38.
- **Parent Branch offering only the branches in the branch's history,** Tower's "direct
  ancestors". Refused: the menu would need a read of git as it opens, and a parent that moved on
  is no ancestor any more.
- **The children under their parent in the sidebar,** Tower's setting. Refused for now: the
  sidebar's branches are a tree of folders, and a tree by parents beside it is a choice of its own.
