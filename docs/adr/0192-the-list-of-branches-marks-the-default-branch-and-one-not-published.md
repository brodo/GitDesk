# The list of branches marks the default branch and one not published

`BranchListModel.branches` lists the branches of the repository as `BranchItem`s (`src/types.zig`),
each with `current`, `isDefault`, the default branch the status names (`Status.defaultBranch`),
and `published`, a branch the remote has (`Status.published`); `branches` in
`src/app/view_models.zig` sets them. The macOS shell draws the list as a menu
(`shells/macos/Sources/GitDesk/Menus.swift`): the current branch has the check mark, and the two
other marks are not shown. The core has no words for them. The worktree list marks its rows by
two texts of the machine, `GD_TEXT_locked` and `GD_TEXT_folder_missing`, which the shell shows by
the row's bools
([ADR 0117](0117-the-worktree-list-is-worded-by-its-model-and-offers-what-git-does.md)).

- **The core words both marks as texts of the machine,** as the worktrees' are:
  `texts.default_branch = "Default"` and `texts.not_published = "Not published"` in
  `src/texts.zig`, `GD_TEXT_default_branch` and `GD_TEXT_not_published` in the header. A row
  carries the bools it has; a branch can have both marks.
- **A branch that is not published is marked, and a published one is not:** "Not published"
  shows where the row's `published` is false. Most branches of a repository with a remote are
  published, so a mark of the few that are not says more.
- **A shell shows them,** each where its row says so. The branches are rows of the sidebar, whose
  `BranchRow` carries the same marks, "Default" also on the branch a remote's HEAD names
  ([ADR 0215](0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)).

## Considered options

- **A field of words per row,** `BranchItem.mark: ?[]const u8`. A row has two marks that can both
  hold, and the words never change: a constant of the header with the row's bool, as the
  worktrees have it.
- **One mark, the default branch's,** and nothing for publishing. Whether a branch is on the
  remote is what the list says nothing of otherwise.
- **Mark a published branch,** "Published", in place of one that is not. It marks most rows of a
  repository with a remote, and the mark says least where it shows most.
- **Both marks in the badge,** "Default · Not published". The shell would join words, and a menu
  item's badge is short.

## Consequences

- To undo: hard. The header gains two constants, and the macOS shell reads them; undone, they go
  from both.
- `src/texts.zig` gains the two texts; `src/types.zig` says of `isDefault` and `published` which
  text marks them, and that "Not published" marks a row whose `published` is false.
- `shells/macos/Sources/GitDesk/Menus.swift` passes the badge and the subtitle in the items of
  `BranchListFoldout`; the smoke test reads them on the default branch, published and not.
- `docs/architecture.md` says how the list of branches marks a row.
- TODO.md's line on `BranchItem.isDefault` and `published` under "Drawn, and something is dropped"
  goes.
