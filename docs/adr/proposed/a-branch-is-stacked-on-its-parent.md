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
`app/src/lib/git/` of `desktop/desktop` rebases more than the branch checked out. Its search
finds no parent branch, git-flow, stack or `--update-refs`.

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
  be shared with teammates". Its help doesn't say where Tower keeps a parent; its release notes
  say only that the pinned branches are kept in git's config.

**What is recommended.** Tower's three parts, in GitDesk's words, and no more in this step:

- **A parent kept as the branch is made.** New Branch… keeps the branch it is based on, the one
  checked out, as the new branch's parent; its explanation says so: "Your new branch will be
  based on feature/api, and stacked on it." A branch made from a commit (Create Branch from
  Commit…, Create Branch from Entry…) or from a remote's branch has none.
- **Parent Branch** in the menu of a branch's row, a submenu: **None**, then the default branch
  and the local branches whose tip is in the branch's history, the parent checked. A choice keeps
  it at once. A branch stacked on the branch, or on one stacked on it, is not offered: a stack
  has no loop. Branch › Parent Branch is the same submenu for the branch checked out, as the menu
  bar lists every item of a context menu.
- **The mark "Behind parent"** on the row of a branch whose parent has commits it lacks, beside
  "Not published" and "Fully merged", where the parent is another branch than the default one.
  Every branch made from `main` lacks its newest commits most of the time, and Update from main
  is there for it; the mark says that a stack needs a restack. The history of such a branch
  shows a bar over its commits, "feature/ui is 2 commits behind its parent feature/api.", with
  the button Restack.
- **Restack**, in the menu of a branch with a parent, in the bar, and Branch › Restack for the
  branch checked out, while it or a branch under it is behind its parent. It brings each branch
  of the line from the branch down to the default branch onto its parent, the lowest first, each
  with its own commits alone: those made on it since it was last on its parent. It is one
  rebase: a conflict stops it as a rebase stops, with Continue and Abort as GitDesk has them,
  and Abort leaves every branch as it was. It asks first where a branch of it is on the remote,
  as Edit Commit Message… warns of a force push, and changes are stashed first as there. A
  branch of the line checked out in another worktree keeps it from starting, and the dialog
  names it.
- **The stack holds through what GitDesk does to it.** Renaming a branch in GitDesk renames it as
  the parent of the branches stacked on it. Deleting a branch in GitDesk stacks its children on
  its parent: after `feature/api` is merged and deleted, `feature/ui` is on `main`, and Restack
  brings it there with its own commits alone, the squash of `feature/api` notwithstanding.
  A parent deleted or renamed outside GitDesk leaves its children with no parent.

It is what a person who stacks pull requests needs, the first step of the issue that is useful
alone: the stack is kept, its state shows, and one action brings it up to date. Showing the
children under their parent, Tower's setting, is a later step of its own (below).

**Where the parent is kept.** In git's config of the repository, as git keeps a branch's
upstream: `branch.feature/ui.gitdeskParent = feature/api`, and the commit the branch was last on
its parent at, `branch.feature/ui.gitdeskBase`, which Restack starts from. git renames, copies
and deletes the section `branch.<name>` with the branch, a key git doesn't know too, so a stack
holds through `git branch -m` and `git branch -D` in a terminal
(`test/exec_test.zig`, "stacked branches: a key of a branch's own in git's config goes with it
as git renames, copies and deletes it"). The pins and the commit templates are kept in GitDesk's
saved state, to keep git's config as the person wrote it
([ADR 0293](../0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md),
[ADR 0292](../0292-gitdesk-keeps-commit-templates-of-its-own.md)); a parent is no way of
GitDesk's showing a branch but a fact of the branch, as its upstream is, which git-flow keeps
there as well (`gitflow.branch.<name>.base`), and which every worktree of the repository and
every copy of GitDesk on the Mac then share. GitDesk's saved state is the other place (below):
a stack would then break on the first rename in a terminal.

**What it costs to undo.** Hard. The keys land in `.git/config` of each repository where a
branch was made from another: a GitDesk without the feature leaves them there, and git and other
clients ignore them, but `git config --list` shows them, and taking the feature out cleans none
of them up. Moving them later into GitDesk's saved state, or the other way, means reading the
old place once and writing the new one. Every world of the simulation keeps a parent and a base
per branch, and restacks.

## The machine and the types

- **What git's status says.** `t.BranchTip` gets `parent: ?[]const u8`, the parent its config
  names where that branch exists, `base: ?[]const u8`, and `behindParent: u32`, the commits of the
  parent the branch lacks (`git rev-list --count <branch>..<parent>`), counted where the parent is
  another branch than the default one, beside the counts the status keeps by tips. The read of
  the config is `branch_config.zig`'s, its pattern gaining `branch\..*\.gitdesk(parent|base)`;
  git lists the keys in lower case.
- **Making a branch.** `CreateBranchRequest` gets `parent: ?[]const u8`, set by the app core
  where the new branch is based on the branch checked out; `Git.CreateBranch` writes the two keys
  after the branch is made.
- **The parent changed.** The action `branch.parent.set` of `BranchContextMenu`, with the
  branch and the parent, or none (`t.BranchParentPick`), and `Op.SetParentBranch`, whose effect
  `Git.SetParent` writes `gitdeskParent` and the merge base as `gitdeskBase`, or unsets both. The
  submenu's items are of the menu's model, `BranchMenuModel.parents`, read by `git for-each-ref
  --merged <branch> refs/heads/` as the menu opens, without the branches stacked on it.
- **Rename and delete.** `Op.RenameBranch` and `Op.DeleteBranch` hand `Git.RenameBranch` and
  `Git.DeleteBranch` the children of the branch, whose `gitdeskParent` the executor writes after
  git's command: the new name, or the deleted branch's parent, its base kept.
- **The views.** `t.BranchRow.behindParent: bool`, marked "Behind parent"
  (`texts.behind_parent`); the history's model gets `behindParent: ?t.BehindParentBar`, the
  sentence and the branch, while the branch it shows is behind its parent.
- **Restack.** The actions `branch.restack` of `BranchContextMenu` and of the bar, and
  `Chrome.restack` for Branch › Restack, `.when = .restackable`; `Op.Restack`, which asks as
  `Op.EditCommitMessage` asks where a branch of it is published, stashes as it stashes, and runs
  `Git.Restack` with `t.RestackRequest = { steps: []const RestackStep }`, `RestackStep = {
  branch, parent, base }`, the lowest first. The executor writes the steps of one interactive
  rebase as `rewrite.zig` writes them for a reorder: for each branch its own commits,
  `git rev-list --reverse <base>..<branch>`, each a `pick`, then `update-ref refs/heads/<branch>`
  for every branch but the last, which the rebase itself moves; `git rebase -i --onto <parent of
  the lowest> <last> <last>` runs them, the steps handed in as GitDesk's sequence editor hands
  them now. git writes the refs of `update-ref` once the rebase ends, so Abort leaves them all as
  they were (`test/exec_test.zig`, "stacked branches: after its parent is squashed into the
  trunk, a stack restacks by the commits it was on" and "a restack aborted on a conflict leaves
  every branch of it where it was"). After it ends, each branch's `gitdeskBase` is its
  parent's new tip. A stop on a conflict is the rebase that waits, as GitDesk shows it now; a
  Continue in GitDesk writes the bases once it ends.
- **git 2.38.** The step `update-ref` of a rebase is git 2.38's; GitDesk runs with git 2.36 or
  newer ([ADR 0162](../index.md#0162)), which this raises to 2.38.
- **The simulation's worlds** keep `parent` and `base` per branch, write them as the executors
  do, and restack as git does: the fake git's branches and its rebase.
- **The shell:** the mark of a row in `SidebarCells.swift`, the submenu and Restack in
  `Menus.swift`, the bar of the history as the bar of View Repository at Commit is drawn; a part
  `stacked` of the smoke test.

## Steps

Each a commit, with what is shown to the person:

1. **The parent is kept and the mark shows.** New Branch… keeps the parent and says so; the
   row's mark "Behind parent"; rename and delete keep the stack. Shown: the sidebar with a stack
   of three, the middle one marked, and the dialog's explanation.
2. **Parent Branch.** The submenu of a branch's row. Shown: the menu open on a branch.
3. **Restack.** The item of the menu and of the Branch menu, the bar over the history with its
   button, the question of a force push, and git 2.38 as the oldest GitDesk runs with. Shown: the
   bar, and the sidebar before and after a restack.

## Consequences

- To undo: hard. Two keys per branch of a stack in git's config of each repository, which a
  GitDesk without the feature leaves there and other clients list; every world of the simulation
  keeps and restacks them.
- No setting the shell passes changes. The executors of a branch's creation, rename and
  deletion write git's config after git's command, and a new executor restacks.
- GitDesk needs git 2.38 or newer.
- A parent is a local branch, by its name; a remote's branch is no parent. A stack is kept in
  each clone by itself, as Tower's is: a colleague's clone has none of it.

## Considered options

- **The parent in GitDesk's saved state,** `state.json`, per repository, as the pins are
  ([ADR 0293](../0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md)). It keeps git's config as
  the person wrote it. Refused as the recommendation: the parent is a fact of the branch, which
  git moves and drops with it in a terminal, where the saved state keeps a name that names
  another branch or none; a stacker renames and deletes branches in the terminal as often as in
  the app, and `gh pr merge --delete-branch` deletes them there. It is the user's choice to make
  (the question below).
- **The parent as the branch's upstream,** `git branch --set-upstream-to=feature/api`, which
  sets `branch.<name>.remote = .` and `branch.<name>.merge`: git's own words, `git status` says
  "behind 'feature/api'", and `git rebase` with no argument rebases onto it. Refused: a branch has
  one upstream, and a stacked branch needs it for the remote's branch its pull request is pushed
  to, which GitDesk counts ahead and behind against and pulls from.
- **git-flow's key, `gitflow.branch.<name>.base`,** which git-flow AVH writes as it starts a
  branch and merges into as it finishes it. Refused: `git branch -m` leaves it under the old name
  (the test above), git-flow AVH unsets it as it finishes a branch, and it puts git-flow's
  section in every repository that stacks.
- **The parent found from the history, with no key:** the nearest branch whose tip is in the
  branch's history, as `git merge-base --fork-point` finds a base by the reflog. Refused: two
  branches at one commit, a parent that moved on, and a parent squashed and deleted all leave it
  unknown or wrong, and the reflog expires.
- **Restack by `git rebase --update-refs` of the last branch onto the default branch,** with no
  base kept. Refused: it replays every commit between, and once a parent is squashed into
  `main` those commits conflict with the squash (`test/exec_test.zig`, "stacked branches: after
  its parent is squashed into the trunk, a stack restacks by the commits it was on"); a branch
  amended in the middle of the line breaks it too. GitDesk writes the steps itself and keeps
  `update-ref`, which writes the refs only at the end. `--update-refs` alone moves the branches of
  a line, and leaves a branch beside it where it was ("stacked branches: rebase --update-refs
  moves the branches of a line onto the trunk, not one beside it").
- **A rebase per branch, one after the other.** Refused: a conflict in the middle leaves the
  lower branches restacked and the upper ones not, and Abort undoes only the last.
- **Restack of the branches stacked on the branch too,** Graphite's "Restack Full Stack", a tree
  of rebases. Refused for now: Tower's Restack goes down to the trunk, and restacking the top of
  the stack brings every branch of it.
- **The mark for every branch behind its parent, the default branch too.** Refused: nearly every
  branch would carry it after each pull of `main`.
- **The children under their parent in the sidebar,** Tower's setting "Stack branches under
  parent branches". Refused for this step: the sidebar's branches are a tree of folders, and a
  tree by parents beside it is a choice of its own; it can follow once stacks exist.
- **Compare that starts with the parent,** as Tower's does. Refused for this step: Branch ›
  Compare to Branch starts with the default branch as GitHub Desktop's does; it is a small step
  that can follow.

## Questions for the user

- Where the parent is kept: git's config of the repository (recommended), or GitDesk's saved
  state as the pins are.
- Whether the mark "Behind parent" is left off where the parent is the default branch
  (recommended), or shown for every branch.
- Whether GitDesk then needs git 2.38, or Restack is offered only where git is 2.38 or newer.
