# The sidebar lists the branches as a tree, and selecting one shows its history

This builds on the proposal of the sidebar
([proposed](the-main-window-has-a-sidebar-that-navigates-and-three-panes.md)): a sidebar of the
areas Changes, History and Stashed Changes (`Sidebar`, `AreaItem`, `area.select`), the list of the
area as the second pane, its detail as the third. It is built after that one, and changes nothing
of it but the branch's button of the toolbar and the View menu's item that opens the list of
branches.

The list of branches is a foldout of the toolbar: `BranchListFoldout` in `src/machine.zig`, opened
by `branchList.toggle` (the toolbar's branch button, `Toolbar.swift`) and `branchList.open`, with a
`BranchListModel` (`src/types.zig`): `branches`, a `BranchItem` each (`name`, `current`,
`isDefault`, `published`), and `mergeInto`, the words of its button that opens `MergeDialog`
(`texts.chooseMergeInto`). `branches` in `src/app/view_models.zig` makes the rows from
`Status.branches`, the local branches in the order `git for-each-ref` gives them
(`parseRefs` in `src/exec/status.zig`), a branch without a commit first. A name is a string;
`feature/login` is one row. The foldout has two actions: `branch.checkout` (payload `Branch`),
which goes to `Checkout.Route`, and `branch.contextMenu`, which opens `BranchContextMenu`
(params `Branch`, `global`). While that menu is open, `App.menu_branch` holds its branch, and
the global actions that act on a branch act on it: `branch.rename.open`, `branch.delete.open`
(withheld for the default branch, `actsOnNonDefaultBranch` reading `repo.actsOnDefaultBranch`),
`branch.copyName`; its own action is `branch.checkoutInWorktree`. The macOS shell draws the
foldout as a menu (`Menus.make`): a row per branch, checked if current, "Default" as its badge,
"Not published" as its subtitle (ADR 0192), then *New Branch…* and the item that merges; a right
click on a row asks for its menu, which shows *Check Out in New Worktree…* and *Copy Branch Name*.
The machine has no filter of the branches (ADR 0209 left one to an ADR of its own); no branch
carries counts ahead and behind: only the current branch's are read (`Status.ahead`, `behind`).
[ADR 0209](../0209-the-macos-shell-draws-the-lists-of-the-toolbar-as-popovers.md) decided to draw
the list as a popover, with a row's menu beside its row and a drop of commits on a row; it is
not built.

Checking out: `Checkout.Route` goes to `Op.CheckoutBranch` without changes; with changes, by the
setting `branchSwitchBehavior` (`ask`, `bring`, `stash`), to `SwitchBranchDialog`, whose choice
goes through `SwitchBranch.Route`, or straight to `Op.CheckoutBranch` or `Op.StashAndCheckout`.
`Git.Switch` runs `git switch --quiet --end-of-options <branch>` (`switchTo`,
`src/exec/branches.zig`). A branch another worktree has checked out is offered like any other,
and git refuses it, its words in the error dialog. The status lists each worktree and the branch
it has (`Status.worktrees`, `WorktreeInfo.branch`).

The history is of HEAD only. The status carries its first page (`Status.commits`, `page_size`
50, read by `History.read` with `HEAD`); `history.loadMore` (offered by `historyHasMore`) goes to
`Op.LoadHistory`, whose `Git.Log` reads a `HistoryPage`: `from`, the sha of the newest commit
loaded, an `offset` and a `limit`, so a page continues what is loaded whatever HEAD is now
(`src/app/requests.zig`; `log` in `src/exec/changes.zig`). `App.history` (`src/app.zig`) holds the
loaded commits, the comparison (`compare_branch`, `compare_asked`, `ahead`, `behind`, `tab`) and
the commits moved by the keyboard. A comparison is of the current branch with another
(`compare.branch.select`, `Op.LoadCompare`, `Git.Compare`; ADR 0116), read again after the calls
ADR 0149 names. `HistoryModel.branch` is the current branch; `commitsLabel` counts the commits.

What a commit of the history offers, by its condition: in `CommitContextMenu` (params `Commit`),
`commit.amend` (`commitIsHead`), `commit.reset` (`commitNotPushed`), `commit.checkout`
(`commitIsNotHead`), `commit.reorder` (`commitReorderable`: `commitRewritable` and no comparison),
`commit.revert`, `commit.createBranch`, `commit.createTag`, `commit.cherryPick` (to
`CherryPickDialog`, whose `BranchPickModel` lists every branch but the current one), `tag.delete`
and `tag.deleteOne` (`commitHasTag`); and globally `commit.copySha` (`hasSha`) and `commit.copyTag`.
In `HistoryView`: `commit.select`, `commitFile.select`, `diff.expand`, `commit.contextMenu` and
`commit.drag` (`notMoving`), the menus of a file, of a gutter and of the text, `history.loadMore`,
the four `reorder.*`, and the comparison's `compare.*` and `mergeStrategyMenu.open`. The
projections answer for the commit a view names (ADR 0196): `commitIsHead` is the status's first
commit, `commitRewritable` one of the loaded commits newer than the newest merge. `Drag.Route`
reorders a drop into the list, squashes a drop on a commit, and cherry-picks a drop on a branch
(`DropTarget.branch`); the cherry-pick's executor switches to the branch first where it is not the
current one (`cherryPick`, `src/exec/integrate.zig`).

The Branch menu (`MainMenu.make`, `shells/macos/Sources/GitDesk/Menus.swift`) has New Branch… ⇧⌘N,
Rename… ⇧⌘R, Delete… ⇧⌘D, Discard All Changes… ⇧⌘⌫, Stash All Changes ⇧⌘S, Update from {default}
⇧⌘U (hidden until a model words it), Compare to Branch ⇧⌘B, Merge into Current Branch… ⇧⌘M,
Squash and Merge… ⇧⌘H and Rebase Current Branch… ⇧⌘E. `shells/macos/smoke.sh` opens the list from
`toolbar.branch`, reads the badge and the subtitle of `branch:main`, picks `menu.newBranch`, opens
a row's menu with `rightpick` and picks `menu.copyBranchName`, and reads the current branch from
`toolbar.branch` some twenty times.

GitHub Desktop (`docs/ux/ui-catalog.md`, section 4.2): a filter field, a button for a new branch,
the groups "Default Branch", "Recent Branches", "Other Branches" (†), rows with the check mark
and the time of the last commit, a click checking the branch out, and the row's menu *Rename…*,
*Copy Branch Name*, *Checkout in New Worktree…*, *Delete…*.

What Apple's pages say:

- "In general, show no more than two levels of hierarchy in a sidebar"; a deeper hierarchy goes to
  a content list between the sidebar and the detail; "Group hierarchy with disclosure controls if
  your app has a lot of content"; nothing critical at a sidebar's bottom
  ([Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars)).
- An outline view's parent containers have disclosure triangles; Option-click on one expands all
  its subfolders; "Retain people's expansion choices"; a cell can respond differently to a double
  click than to a click, as a file opens on a double click; a lengthy outline view can have a
  search field, often in the toolbar
  ([Outline views](https://developer.apple.com/design/human-interface-guidelines/outline-views)).
- A context menu's items are available in the main interface too, in macOS in the menu bar; it
  hides an item that is unavailable; it has few items, about three groups at most
  ([Context menus](https://developer.apple.com/design/human-interface-guidelines/context-menus)).
- The menu bar lists every command, also those available elsewhere; it keeps the same items and
  disables one that can't act, not hiding it
  ([The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)).
- The standard shortcuts give Shift-Command-C to the Colors window, -A to deselecting, -P to Page
  Setup, -S to Save As, -G, -V, -W, -Z; Command-K and Shift-Command-K are not among them. A custom
  shortcut takes Command, with Shift as a second modifier
  ([Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)).
- AppKit: `NSOutlineView.autosaveExpandedItems` keeps the expanded items across launches, through
  the data source's `outlineView(_:persistentObjectForItem:)` and
  `outlineView(_:itemForPersistentObject:)`; an item must stay the same object between reloads
  for its state to stay
  ([NSOutlineView](https://developer.apple.com/documentation/appkit/nsoutlineview),
  [NSOutlineViewDataSource](https://developer.apple.com/documentation/appkit/nsoutlineviewdatasource)).

From memory: Mail's sidebar shows mailboxes nested in mailboxes, each with a disclosure triangle,
deeper than two levels.

## Decision

- **The sidebar has a section "Branches" under the areas,** the local branches of the repository
  open as a tree: a name is split at each `/` into folders, `feature/login` a row `login` in a
  folder `feature`. A folder shows a disclosure triangle and holds the rows whose names start with
  it. This goes past the two levels the guidelines advise, as a departure: a branch is what the
  content list shows the commits of, so it is a place to go to, and its folders are a hierarchy of
  the user's that GitDesk can't flatten without losing it; in the content list it would push the
  commits to the detail. The disclosure triangles are what the guidelines give a large hierarchy.
- **The core owns the rows, flat, each with its parent.** `Sidebar` gains `branches`, filled by
  the function that fills the areas, for `ChangesModel`, `HistoryModel` and `StashModel`:

  ```zig
  pub const BranchRowKind = enum { folder, branch };

  /// A row of the sidebar's branches, in the order they show, a folder before what it holds.
  pub const BranchRow = struct {
      kind: BranchRowKind,
      /// What names the row: a branch's full name, `feature/login`, which its actions carry; a
      /// folder's, with the slash after it, `feature/`.
      id: []const u8,
      /// Its title, the last part of the name: `login`, `feature`.
      name: []const u8,
      /// The folder it is in, by its place in `branches`; null at the top.
      parent: ?u32 = null,
      /// The branch is checked out in the working tree open: the row is marked.
      current: bool = false,
      /// Marked "Default" (`texts.default_branch`), as `BranchItem.isDefault`.
      isDefault: bool = false,
      /// Marked "Not published" (`texts.not_published`) where false; a folder is true.
      published: bool = true,
      /// Another worktree of the repository has the branch checked out, in words: "In wt-1".
      worktree: ?[]const u8 = null,
      /// The history shows this branch.
      selected: bool = false,
  };
  ```

  The core splits the names; the shell builds its outline's items from `parent` and reads no
  name. A folder is named by its path and the slash, so it is never the id of a branch. git keeps
  no branch `a` beside a branch `a/b`, so no row is both a branch and a folder. The rows are in
  the order of the full names, byte by byte, as git sorts refs: a folder stands where its first
  branch would, and its branches follow it together. The marks are those of ADR 0192, and the
  worktree's name is the last part of its folder, as the worktree list names it. A detached HEAD
  marks no row. The header has `gd_BranchRowKind`, `gd_BranchRow` and `GD_TEXT_branches`, the
  section's title.
- **Which folders are open is the shell's, as the dividers are.** A click on a triangle, the
  arrows and Option-click open and close them, and no action of the core is sent. The macOS shell
  keeps them with `autosaveExpandedItems`, by the folder's `id`, for each repository; neither kept
  nor read while a UI script drives (ADR 0154). A folder starts closed; the folders of the
  checked-out branch and of the selected one are opened when the row is shown. A folder is not
  selected: a click on it opens or closes it, and it has no menu.
- **Selecting a branch shows its history, and touches nothing of the working tree.** A click on a
  branch's row sends `branch.show` (global, `repositoryOpen`, payload `Branch`), which goes to
  `Op.ShowBranch`: concurrent, reading, its effect `Git.Log` with `from` the branch's full ref,
  `refs/heads/<name>`, so a tag of the same name is not read, then `.to(.HistoryView)`. A page
  for a branch not asked for last is not shown, as a comparison (ADR 0086). The next pages are
  `Op.LoadHistory`'s, from the sha of the branch's newest commit loaded, as now. For the
  checked-out branch `Op.ShowBranch` reads nothing: its history is HEAD's, from the status.
  `HistoryPage.from` is a commit's sha or a branch's full name; no effect is added.
- **History is HEAD's; a branch's row is that branch's; Changes is always the working tree's.**
  `App.history` gains the branch shown and its own loaded commits; none is shown after
  `area.select` of History, after `branch.compare`, and when a repository or a worktree opens.
  The row selected in the sidebar is the area History or the branch shown, never both. The
  checked-out branch's row shows what History shows, with its row selected. The state gains
  `history.showsOther`: a branch is shown that is not checked out.
- **The list's header names what it lists:** `HistoryModel.title`, the branch's name, or for a
  detached HEAD "Detached at 4e99f16" (`texts.checkedOut`), beside `commitsLabel`. While
  `Op.ShowBranch` runs for the branch asked, `commits` is null and `commitsLabel` says "Loading…".
- **The branch shown follows what happens to it.** Checked out, it stays selected and its history
  is HEAD's. Renamed by `Op.RenameBranch`, the core shows it by its new name. Deleted, or gone
  from the status, History is selected. A switch away from the branch shown, and a change from
  outside, read its first page again: `Op.RefreshStatus`, `Op.CheckoutBranch`,
  `Op.StashAndCheckout`, `Op.CheckoutCommit`, `Op.CherryPick` and `Op.DeleteBranch` list `Git.Log`
  after `Git.Status`, read only where a branch not checked out is shown.
- **A commit of a branch not checked out offers what leaves the current branch as it is, and
  cherry-picking onto it.** Decided by the conditions, each also reading `history.showsOther`:
  - `commit.amend`, `commit.reset`, `commit.revert`: withheld. Each writes on the current branch
    from where the commit is in it; a commit shown may be on both, and still is withheld.
  - `commit.reorder`, and `commit.drag` dropped into the list or on a commit: withheld.
    `commitReorderable` reads it; the commits of the shown branch carry `rewritable` false, so a
    shell starts no reorder or squash; `Drag.Route` gains a first case, `droppedInOtherBranch`
    (the payload and the state), to `.stay`. The `reorder.*` are never reached, as no move starts.
  - `commit.checkout`: offered, a detached checkout of any commit, through its prompt as now.
  - `commit.cherryPick`: offered. `CherryPickDialog` lists every branch but the one the history
    shows: for History, every branch but the current, as now; for another branch, the current one
    first. A drag of commits onto a branch's row is the drop on a branch, as now.
  - `commit.createBranch`, `commit.createTag`, `tag.delete`, `tag.deleteOne`, `commit.copySha`,
    `commit.copyTag`, `commit.select`, the files, the diff and its menus, `history.loadMore`:
    offered, as for History.
  - The comparison is History's: `compare.*` and `mergeStrategyMenu.open` are withheld while
    another branch shows, and showing one ends a comparison.
- **Checking out is its own act, three ways.** A double click on a branch's row sends
  `branch.checkout` with the row's branch: the action leaves the foldout and becomes global
  (`repositoryOpen`). The row's menu and Branch › Check Out send `branch.checkoutSelected`, without
  a payload: the branch of the row's menu, else the branch shown; offered by
  `selectedNotCheckedOut`, which reads a new `repo.selectedIsCurrent`. Both go through
  `Checkout.Route` with `SwitchBranchDialog` and `branchSwitchBehavior` as now. The Branch menu's
  item is first in its menu, "Check Out feature/login", "Check Out Branch" while none is selected,
  worded by the main views' models (`checkoutSelected`, as `updateFromDefault`), and disabled, not
  hidden, while withheld; its key is ⇧⌘K, which neither the system nor the shell uses. A branch
  another worktree has is marked and offered as now: git refuses it in words that name the
  worktree.
- **The row's menu is `BranchContextMenu`, opened on its row:** `branch.contextMenu` becomes
  global. Its items, in three groups: *Check Out* (`branch.checkoutSelected`) and *Check Out in New
  Worktree…*; *Rename…* and *Copy Branch Name*; *Delete…* (withheld for the default branch, as
  now). The shell draws the two it leaves out now. Each is in the Branch menu too, but *Check Out in
  New Worktree…*, which is Repository › New Worktree… with the branch filled in.
- **The rest of the foldout goes to the menu bar.** New Branch… ⇧⌘N and Merge into Current
  Branch… ⇧⌘M stay where they are, and are the only ways; the list's button that merges goes, with
  `BranchListModel.mergeInto` and `texts.chooseMergeInto`. There is no filter, as now: the outline
  selects the row whose name starts with what is typed.
- **The toolbar's list of branches goes.** `BranchListFoldout`, `BranchListModel`,
  `branchList.toggle`, `branchList.open` and `texts.current_branch_help` leave the machine;
  `BranchItem` stays for the comparison's list. The toolbar's branch button goes, and the first
  proposal's View › Show Branches List with it. The current branch's name shows by its marked row,
  by the history's header, and by the changes: the commit button names it, and the macOS shell
  draws `ChangesModel.branchLabel` over the changed files, which it leaves out now. ADR 0209's
  popover is for the repositories and the worktrees alone.
- **Remote branches later, in an ADR of their own.** The status reads `refs/remotes` and keeps
  only the default branch of it and whether there are any, so a section needs the status to carry
  them, which the fake git of every world fills. Selecting one would show `git log
  refs/remotes/<remote>/<name>` through the same `Git.Log`; checking one out is not in the core
  today: `branch.checkout` with its short name would run `git switch <name>`, which git turns into
  a new branch tracking the remote's where exactly one remote has it.

## Considered options

- **Nested rows,** a `children` slice in each row. The C header would need a type that holds
  itself, which the library's header has not been tried with; a flat list with a parent is what
  every other list of the header is.
- **Rows with a depth,** and no parent. The shell would find each row's folder by walking back
  through the list: a step of its own to rebuild what the core knows.
- **The shell splits the names,** from `Status.branches` as rows of `BranchItem`. A name read and
  cut by each shell, and the marks of a folder its own.
- **The open folders in the core,** an action for each click on a triangle. Every click would go
  through the machine and its log for a layout of one shell, as ADR 0154 says of the dividers.
- **The tree in the content list,** the sidebar with a row "Branches" only. The guidelines' two
  levels hold, but the commits of a branch go to the detail, and its diff has no pane.
- **One level of branches, full names, no folders.** Within the guidelines, but the user's own
  hierarchy is gone, and a long list is not shortened.
- **A click checks out,** as GitHub Desktop's list does. A click in a sidebar goes somewhere; a
  checkout runs git, can ask and can fail.
- **Only a double click checks out.** Nothing on screen says so, and the keyboard can't do it.
- **A view of its own for a branch's history,** beside `HistoryView`, offering only the actions
  that fit. The shell would draw a second history; the commits, their details, files and diff,
  their projections and `FileOf.commit` would be split in two. One view and a state that withholds
  is how the machine withholds elsewhere.
- **The projections answer false for a commit of another branch,** with no new state. A commit
  can be on both branches; `commitIsHead` would turn `commit.checkout` on for HEAD's commit.
- **Allow revert and reset of a commit shown,** git can revert any commit. It writes on the current
  branch a change made elsewhere; from History it is clear where the commit is.
- **Keep the comparison while another branch shows,** comparing it with the current one. That is
  what History's comparison is for; two ways to read the same.
- **Return checks out,** in the sidebar. A key in a list that runs git by mistake; Return in an
  outline is for editing a name.
- **⇧⌘C or ⇧⌘O for Check Out.** ⇧⌘C is the Colors window, ⇧⌘O is Clone Repository….
- **Offer no checkout of a branch another worktree has,** a condition on the payload. A
  condition of a global action reads no payload; a route case could lead to that worktree, a
  dialog of its own to decide.
- **Ahead and behind on each row.** `git for-each-ref` reads them with the upstream, but the status
  would carry them, which every world of the simulator fills: hard to undo, for another ADR.
- **A filter field now,** in the sidebar or the toolbar. The machine has none, and filtered rows
  with their folders open are a decision of the core's of their own.
- **A button "+" by the section's title.** None of the pages read gives a sidebar's section a
  button; the Branch menu has the item with its key.
- **The branch as the window's subtitle.** The first proposal hides the title in the toolbar.
- **The remote branches as a second section now.** It changes the status and needs a decision of
  what checking one out makes; the local tree is useful alone.
- **Keep `BranchListFoldout` for other shells.** No shell would draw it, and the sidebar's rows
  are in every main view's model.

## Consequences

- To undo: hard for the core's part. The machine gains `branch.show`, `branch.checkoutSelected`,
  `Op.ShowBranch`, the state `history.showsOther` and `repo.selectedIsCurrent`, the conditions and
  the case of `Drag.Route`, and loses `BranchListFoldout` and its actions: the C header changes,
  and the machine's digest changes, so a log recorded before replays no more, nor one recorded
  after once it is undone. No settings a shell passes, no saved state and no effect any world of
  the simulator implements change; the fake git's `Git.Log` reads a branch's full name too. Put to
  the user by itself. The shell's part, undone alone, is not hard.
- `src/types.zig`: `BranchRowKind`, `BranchRow`, `Sidebar.branches`, `HistoryModel.title`,
  `checkoutSelected` in the three models, `History.showsOther`, `Repo.selectedIsCurrent`;
  `HistoryPage.from` says it takes a full ref; `BranchListModel` goes. `src/machine.zig`: the
  actions, `Op.ShowBranch`, `Git.Log` in the operations above, the conditions, the case of
  `Drag.Route`, `branch.contextMenu` and `branch.checkout` global, `compare.*` withheld.
  `src/app.zig`: the branch shown, asked and its commits; `listedCommits`, `commitOf` and the
  projections read them; the shown branch renamed, deleted or gone. `src/app/view_models.zig`:
  the tree, the title, the marks; `branches` stays for the comparison. `src/app/requests.zig`:
  the page of `Op.ShowBranch`, and `Op.LoadHistory` from the list shown. `src/app/steps.zig`: the
  steps, `Git.Log` only where a branch not checked out is shown. `src/app/dialogs.zig`:
  `CherryPickDialog` lists all but the branch shown. `src/texts.zig` and `src/app/texts.zig`:
  `branches`, "Check Out …", "In {worktree}", "Loading…"; `chooseMergeInto` and
  `current_branch_help` go.
- The journeys (`test/journey_branches.zig`, `test/journey_history.zig`): the tree of
  `feature/a`, `feature/b/c` and `main`, its parents and order, its marks and a branch of another
  worktree; showing a branch reads its page and pages on, is replaced by the one asked last, and
  doesn't change the status; the conditions above, each way; checking out by each of the three
  ways, through the dialog and the setting; the branch shown renamed, deleted, checked out and
  switched away from; History selected after `area.select` and `branch.compare`; the cherry-pick
  dialog's list. The journeys that open `branchList.toggle` send the actions themselves.
  `test/abi_test.zig` reads the new types. The simulation's points grow by the actions, the
  operation and its steps, the route's case; none goes into `never` or `unreached` without the
  user.
- `shells/macos/Sources/GitDesk/`: the sidebar view of the first proposal gains the section, an
  `NSOutlineView` whose items are made once per `id` and kept between events; a click sends
  `branch.show`, a double click `branch.checkout`, a right click `branch.contextMenu` with the menu
  at its row, a drop of commits the drop on a branch; `Menus.swift` draws the row's menu and the
  Branch menu's *Check Out* ⇧⌘K; `HistoryScreen.swift` draws the title; `ChangesScreen.swift`
  draws `branchLabel`; `Toolbar.swift` loses the branch button; `Menus.draws` loses the foldout.
- `shells/macos/UIScript.swift` and `smoke.sh`: commands that select an outline's row by its id,
  double-click it, open or close a folder by its id, and read a row's marks; the sessions that
  read `toolbar.branch` read the current row (`branch:<name>`); one session makes `feature/a` and
  `feature/b`, opens the folder, shows `feature/a`'s commits, cherry-picks one onto the current
  branch from the dialog, checks a branch out by a double click, the row's menu and ⇧⌘K, and
  deletes the branch shown; the session of the row's menu opens it in the sidebar. The window's
  snapshots are looked at and shown to the user before the shell's part is merged.
- Docs: `docs/ux/macos-conventions.md` gains sections on outline views, context menus, the menu
  bar and the keyboard from the pages above, and its "GitDesk:" lines say the tree and the
  departure; `docs/ux/ui-catalog.md` sections 4.2, 6 and 9; `docs/architecture.md` the tree's
  model and the history of a branch. Accepted ADRs brought in line: ADR 0209 (the branch list
  leaves it), ADR 0192 (the marks are a row's of the sidebar), ADR 0096 and ADR 0164 (the toolbar
  names no branch), and the first proposal's bullets on branches and on the View menu.
- TODO.md: "A row's menu of a list drawn as a menu" keeps the worktrees; "The history" loses the
  sentence on dropping on a branch; the item on `branchList.open` goes; the counts of what a
  control or a key reaches change. Remote branches in the sidebar go into TODO.md as a decision to
  propose.
- Built in steps, each leaving the app working, after the first proposal's two: first the tests
  against git below; then the core, with the foldout still there; then the shell's section, its
  menu, the double click and ⇧⌘K, the toolbar's button still there; last the foldout and the
  button go, `branchLabel` is drawn, and the smoke test and the docs follow.

Unproven, and tried first, in [`test/exec_test.zig`](../../../test/exec_test.zig): "a branch `a`
and a branch `a/b` can't both be made, either way", with the ref store git makes by default and
with `--ref-format=reftable` where the git of the test has it; "no branch name git takes has an
empty part between slashes"; "a page of the history named by a branch's full ref reads the
branch where a tag has its name, and the next page from its newest sha continues it after the
branch moved"; "a switch to a branch another worktree has checked out is refused, and changes
nothing"; and, for the proposal of the remote branches, "`git switch <name>` makes a branch that
tracks the one remote that has the name".
