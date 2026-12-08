# A branch is pinned to the top of the sidebar

## What a person sees

**What happens now.** The sidebar's group "Branches" lists the local branches as a tree of
folders, in the order of their names. A branch used every day, such as `release/2026-12` or
`team/alice/review`, sits deep in its folder among the others, and the menu of a branch's row
(Check Out, Check Out in New Worktree…, Rename…, Copy Branch Name, Delete…) has no way to keep
it at hand.

**What GitHub Desktop and Tower do.** GitHub Desktop has no pinned branches: its list of
branches has a group of the default branch and one of the recent branches, which it fills
itself, and nothing a person pins (no such feature in the source of `desktop/desktop`). Tower's
help documents no pinning of branches either: its search finds nothing for "pin", the guides of
Branches & Tags have none, and the release notes of 18.0 and 18.5 name none. So this is GitDesk's
own choice.

**What is recommended.**

- The menu of a local branch's row gets **Pin** for a branch that isn't pinned and **Unpin** for
  one that is, after Copy Branch Name, in the group of Rename… and Copy Branch Name: it changes
  where the branch is shown, not the branch.
- The sidebar gets a group **Pinned** over "Branches", shown while the repository has a pinned
  branch. It lists the pinned branches flat, each by its whole name (`release/2026-12`), in the
  order of their names, each row as a row of "Branches" is: the branch's icon, its marks
  (current, Default, Not published, In wt-1), a click shows its history, and its menu is the
  branch's menu. It opens and closes by its disclosure control as the other groups do.
- A pinned branch leaves the tree of "Branches", so a branch has one row and one row is
  selected while its history is shown; a folder left empty by it is not shown.
- The pins are kept for each repository, across launches and in every window of it. Renaming a
  branch in GitDesk keeps its pin, on the new name; deleting it in GitDesk drops its pin. A
  pinned branch the repository no longer has, deleted or renamed outside GitDesk, is not shown,
  and its pin is dropped at the next save. Removing the repository from the list forgets its
  pins.
- Remote branches and tags are not pinned: the issue asks for the branches a person works on,
  and a remote's branch is checked out as a local one.

It is what Finder's and Mail's sidebars do with their Favorites, a group at the top that the
person fills, in the place macOS users look for it, kept to the two levels of a sidebar by
listing the pinned branches flat.

**Where the pins are kept, and why this waits.** Nothing GitDesk saves today can hold them: what
it keeps per repository is an alias, a worktree and the tags waiting for a push. The pins need a
new key in GitDesk's saved state, `state.json`, which is hard to undo (below). Keeping them in
the saved state, not in git's config, keeps git's config as the person wrote it, as
[ADR 0292](../0292-gitdesk-keeps-commit-templates-of-its-own.md) keeps the commit templates.

## The machine and the types

- The saved state gets `pinnedBranches: []const t.RepositoryBranches`, `RepositoryBranches =
  { repository, branches }`, of each repository that has a pin, as `tagsToPush` holds
  `t.RepositoryTags` (`src/exec/store.zig`, `Saved`). A new effect `State.PinnedBranches` with
  the repository and its branches writes them, in the turn `SavedState`.
- The model holds them in `Shared`, as `tags_to_push` is held, read by `State.Read` at the start;
  the call reads those of its repository as it starts. A status read is handed them and names
  those the repository lacks, which leave the model at once and the file at its next write, as
  `Status.goneTags` does for the tags.
- `Op.PinBranch` and `Op.UnpinBranch`, the actions `branch.pin` and `branch.unpin` of
  `BranchContextMenu`, global, with the conditions `branchPinned` / `branchNotPinned` of the
  menu's branch, so that only one of the two is offered. `Op.RenameBranch` and
  `Op.DeleteBranch` write the pins after their command where the branch was pinned;
  `Op.RemoveRepository` forgets them with the tags.
- `t.Sidebar.pinnedBranches: []const BranchRow`, flat rows of kind `branch` whose `name` is the
  whole name; `branches` leaves them out, and a folder that holds none of the others.
- The shell: a group "Pinned" in `Sidebar.swift` over "Branches", whose rows are drawn by the
  branch cell of `SidebarCells.swift`, and Pin / Unpin in `Menus.swift`; a part `pinned` of the
  smoke test.
- The simulation's worlds implement nothing new: the pins are of the saved state, which the fake
  store holds as it holds the tags waiting for a push.

## Consequences

- To undo: hard. The saved state gets a new key, `pinnedBranches`, a list of a repository and
  its branch names each. A GitDesk without it ignores the key and the pins are lost to it;
  taking the feature out later leaves the key in the files of those who used it.
- The settings the shell passes don't change, and no executor of git changes: a rename and a
  delete are git's commands as they are.
- A pin is by the branch's name. A branch renamed or deleted outside GitDesk loses its pin; one
  made again under the same name outside GitDesk before the next status read keeps it.

## Considered options

- **The pins in git's config of the repository** (`branch.<name>.gitdeskPinned`), which
  `git branch -m` would carry with a rename and `git branch -D` drop. Refused: it writes git's
  config where the person asked for no value of git itself, and other clients show the section.
- **The pins in the shell's user defaults, as the groups closed are kept.** Refused: which rows
  the sidebar has and in what order is the core's; the shell only draws them, and a second shell
  would keep pins of its own.
- **A pinned branch shown in both groups, as Mail's Favorites keep a mailbox in its place.**
  Refused: two rows of one branch, of which only one can be selected while its history is shown.
- **The pinned branches as a tree of folders, as "Branches" is.** Refused: the group is short and
  at hand; whole names are read at a glance and keep the sidebar to two levels.
- **Pinned remote branches and tags.** Refused for now: nothing asks for them, and the group
  would then need a remote's name on each row.
