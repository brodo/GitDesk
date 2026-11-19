# The sidebar lists the branches as a tree, and selecting one shows its history

This builds on [ADR 0213](0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md):
a sidebar of the areas Changes, History and Stashed Changes (`Sidebar`, `AreaItem`), each picked by
the one action `area.select`, which the View menu's entries send too; the list of the area as the
second pane, its detail as the third. It is built after ADR 0213, and changes of it the toolbar's
branch button and View › Show Branches List, which go, and the branches, which are in the sidebar.

The list of branches is a foldout of the toolbar: `BranchListFoldout` in `src/machine.zig`, opened
by `branchList.toggle` (the toolbar's branch button, `Toolbar.swift`) and `branchList.open`, with a
`BranchListModel` (`src/types.zig`): `branches`, a `BranchItem` each (`name`, `current`,
`isDefault`, `published`), and `mergeInto`, the words of its button that opens `MergeDialog`
(`texts.chooseMergeInto`). `branches` in `src/app/view_models.zig` makes the rows from
`Status.branches`, the local branches in the order `git for-each-ref` gives them, a branch without
a commit first. A name is a string; `feature/login` is one row. The foldout has two actions:
`branch.checkout` (payload `Branch`), which goes to `Checkout.Route`, and `branch.contextMenu`,
which opens `BranchContextMenu` (params `Branch`, `global`). While that menu is open,
`App.menu_branch` holds its branch, and the global actions that act on a branch act on it:
`branch.rename.open`, `branch.delete.open` (withheld for the default branch,
`actsOnNonDefaultBranch` reading `repo.actsOnDefaultBranch`), `branch.copyName`; its own action is
`branch.checkoutInWorktree`. The macOS shell draws the foldout as a menu (`Menus.make`): a row per
branch, checked if current, "Default" as its badge, "Not published" as its subtitle (ADR 0192),
then *New Branch…* and the item that merges; a right click on a row asks for its menu, which
shows *Check Out in New Worktree…* and *Copy Branch Name*. The machine has no filter of the
branches; no branch carries counts ahead and behind: only the current branch's are read
(`Status.ahead`, `behind`). [ADR 0209](0209-the-macos-shell-draws-the-lists-of-the-toolbar-as-popovers.md)
draws the lists of the toolbar as popovers, with a row's menu beside its row and a drop of
commits on a row.

The core lists no branch of a remote. The status's `git for-each-ref` reads `refs/heads` and
`refs/remotes` with `%(refname)`, `%(symref)`, `%(upstream:short)` and `%(upstream:track)`
(`refs_args`, `parseRefs` in `src/exec/status.zig`); of `refs/remotes` it keeps whether there is
any (`has_remote_refs`, for marking commits pushed) and the branch `origin/HEAD` names, or another
remote's HEAD, as `Status.defaultBranch`. Of each local branch it keeps whether its upstream is
there (`Status.published`). `git remote` is read for `Status.remoteName`, the remote of the
current branch. `Op.Fetch` (the remote's menu, Repository › Fetch, and the task `AutoFetch`) runs
`git fetch --progress --prune <remote>` for that remote alone (`src/exec/remote.zig`); `Op.Pull`,
`Op.Push`, `Op.ForcePush` and `Op.PublishBranch` change what a remote's branches are known as, and
each reads the status after it. A branch is deleted on a remote only with its local branch:
`DeleteBranchDialog`'s box (`DeleteBranchModel.remoteBranchExists`, `deleteRemote`) makes `delete`
in `src/exec/branches.zig` run `git push <remote> --delete <ref>` on the branch's upstream, and
forget the remote's branch where the remote has lost it already. The fake git keeps the branches
of each remote (`trackingTips` in `test/fake_git/world.zig`) and fills `Status` without them.

Checking out: `Checkout.Route` goes to `Op.CheckoutBranch` without changes; with changes, by the
setting `branchSwitchBehavior` (`ask`, `bring`, `stash`), to `SwitchBranchDialog`, whose choice
goes through `SwitchBranch.Route`, or straight to `Op.CheckoutBranch` or `Op.StashAndCheckout`.
`Git.Switch` (request `Branch`) runs `git switch --quiet --end-of-options <branch>` (`switchTo`,
`src/exec/branches.zig`). A branch another worktree has checked out is offered like any other,
and git refuses it, its words in the error dialog. The status lists each worktree and the branch
it has (`Status.worktrees`, `WorktreeInfo.branch`).

The history is of HEAD only. The status carries its first page (`Status.commits`, `page_size`
50, read by `History.read` with `HEAD`); `history.loadMore` (offered by `historyHasMore`) goes to
`Op.LoadHistory`, whose `Git.Log` reads a `HistoryPage`: `from`, the sha of the newest commit
loaded, an `offset` and a `limit`, so a page continues what is loaded whatever HEAD is now
(`src/app/requests.zig`; `log` in `src/exec/changes.zig`). The fake git's `Git.Log` finds `from`
by `commitOf` (`test/fake_git/commands.zig`). `App.history` (`src/app.zig`) holds the loaded
commits, the comparison (`compare_branch`, `compare_asked`, `ahead`, `behind`, `tab`) and the
commits moved by the keyboard. A comparison is of the current branch with another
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
`toolbar.branch` some twenty times. Its sandbox pushes `main` and `feature` to a bare repository
on the disk, `$tmp/remote.git`, as `origin`.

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

- **The sidebar has two sections under the areas: "Branches" and "Remote Branches".** Branches
  lists the local branches as a tree: a name is split at each `/` into folders, `feature/login`
  a row `login` in a folder `feature`. Remote Branches lists the branches of each remote under a
  row of the remote, then the same folders: `origin` › `feature` › `login`. A remote or a folder
  shows a disclosure triangle and holds the rows under it. This goes past the two levels the
  guidelines advise, as a departure: a branch is what the content list shows the commits of, so
  it is a place to go to, and its folders are a hierarchy of the user's that GitDesk can't
  flatten without losing it; in the content list it would push the commits to the detail. The
  disclosure triangles are what the guidelines give a large hierarchy.
- **The core owns the rows, flat, each with its parent.** `Sidebar` gains `branches` and
  `remoteBranches`, filled by the function that fills the areas, for `ChangesModel`,
  `HistoryModel` and `StashModel`:

  ```zig
  pub const BranchRowKind = enum { remote, folder, branch };

  /// A row of a section of branches, in the order they show, a remote or a folder before what it
  /// holds.
  pub const BranchRow = struct {
      kind: BranchRowKind,
      /// What names the row in the sidebar: its full ref, `refs/heads/feature/login`,
      /// `refs/remotes/origin/feature/login`; of a remote or a folder, with the slash after it,
      /// `refs/remotes/origin/`, `refs/heads/feature/`.
      id: []const u8,
      /// Its title, the last part of the name: `login`, `feature`, `origin`.
      name: []const u8,
      /// The row it is in, by its place in its section; null at the top.
      parent: ?u32 = null,
      /// A branch's name, which its actions carry: a local one's, `feature/login`, or the name a
      /// remote gives it; null for a remote and a folder.
      branch: ?[]const u8 = null,
      /// The remote of a remote's row and of its branches; null in Branches.
      remote: ?[]const u8 = null,
      /// The local branch is checked out in the working tree open: the row is marked.
      current: bool = false,
      /// Marked "Default" (`texts.default_branch`): the default branch, as `BranchItem.isDefault`;
      /// in Remote Branches, the branch the remote's HEAD names.
      isDefault: bool = false,
      /// Marked "Not published" (`texts.not_published`) where false; true for every other row.
      published: bool = true,
      /// Another worktree of the repository has the local branch checked out, in words: "In wt-1".
      worktree: ?[]const u8 = null,
      /// The local branch that tracks the remote's branch, in words: "Tracked by feature".
      trackedBy: ?[]const u8 = null,
      /// The history shows this branch.
      selected: bool = false,
  };
  ```

  The core splits the names; the shell builds its outline's items from `parent` and reads no
  name. A row is told apart by its full ref, so `origin/feature` of the remote is never the
  local branch `origin/feature`, and a folder is never a branch. git keeps no branch `a` beside a
  branch `a/b`, so no name is both. The rows of a section are in the order of their full refs,
  byte by byte, as git sorts refs: a folder stands where its first branch would, and its branches
  follow it together. `refs/remotes/<remote>/HEAD` has no row: the branch it names is marked
  "Default". A remote with no branch known has no row. The worktree's name is the last part of
  its folder, as the worktree list names it; a detached HEAD marks no row. The header has
  `gd_BranchRowKind`, `gd_BranchRow`, `GD_TEXT_branches` and `GD_TEXT_remote_branches`.
- **The status lists the remotes' branches.** `Status` gains `remoteBranches`, a
  `RemoteBranchInfo` each: `remote`, `branch` (the name the remote gives it), `head` (the remote's
  HEAD names it) and `trackedBy` (the local branch whose upstream it is: the current one if it
  is, else the first by name). The status's `git for-each-ref` reads them already: `parseRefs`
  keeps them, the upstream read as the full ref (`%(upstream)`) to find the local branch that
  tracks each; a remote branch's remote is the longest name `git remote` lists that starts its
  ref, so a remote whose name has a slash is cut right. No command is added, and the list is new
  whenever the status is: after a fetch, which prunes the current branch's remote, a pull, a push
  and a publish, and after a change from outside. The remotes `AutoFetch` doesn't fetch are as
  they were last fetched. The fake git fills the list from the branches of each remote it keeps,
  their HEAD and the upstreams of its branches.
- **Which remotes and folders are open is the shell's, as the dividers are.** A click on a
  triangle, the arrows and Option-click open and close them, and no action of the core is sent.
  The macOS shell keeps them with `autosaveExpandedItems`, by the row's `id`, for each
  repository; neither kept nor read while a UI script drives (ADR 0154). A remote or a folder
  starts closed; those that hold the checked-out branch or the selected one are opened when the
  row is shown. A remote or a folder is not selected: a click on it opens or closes it, and it
  has no menu.
- **Selecting a branch shows its history, and touches nothing of the working tree.** A click on a
  local branch's row sends `branch.show` (global, `repositoryOpen`, payload `Branch`), on a remote
  branch's row `remoteBranch.show` (payload `RemoteBranch`, its `remote` and `branch`). Both go to
  `Op.ShowBranch`: concurrent, reading, its effect `Git.Log` with `from` the branch's full ref,
  `refs/heads/<name>` or `refs/remotes/<remote>/<name>`, so a tag of the same name is not read,
  then `.to(.HistoryView)`. A page for a branch not asked for last is not shown, as a comparison
  (ADR 0086). The next pages are `Op.LoadHistory`'s, from the sha of the branch's newest commit
  loaded, as now. For the checked-out branch `Op.ShowBranch` reads nothing: its history is HEAD's,
  from the status. `HistoryPage.from` is a commit's sha or a branch's full ref, and the fake git's
  `Git.Log` reads both.
- **History is HEAD's; a branch's row is that branch's; Changes is always the working tree's.**
  `App.history` gains the branch shown, local or of a remote, and its own loaded commits; none is
  shown after `area.select` of History, after `branch.compare`, and when a repository or a
  worktree opens. The two actions go through `Op.ShowHistory`, which clears the branch shown
  ([ADR 0222](0222-an-operation-goes-back-to-the-history-of-the-branch-checked-out.md)). The row selected in the sidebar is the area History or the branch shown, never
  both. The checked-out branch's row shows what History shows, with its row selected. The state
  gains `history.showsOther`: a branch is shown that is not checked out, which a remote's branch
  always is.
- **The list's header names what it lists:** `HistoryModel.title`, the branch's name, a remote's
  as `origin/feature/login`, or for a detached HEAD "Detached at 4e99f16" (`texts.checkedOut`),
  beside `commitsLabel`. While `Op.ShowBranch` runs for the branch asked, `commits` is null and
  `commitsLabel` says "Loading…".
- **The branch shown follows what happens to it.** Checked out, a local branch stays selected and
  its history is HEAD's. Renamed by `Op.RenameBranch`, the core shows it by its new name. Deleted,
  pruned, or gone from the status otherwise, History is selected. A switch away from the branch
  shown, a call that moves a remote's branch, and a change from outside read its first page
  again: `Op.RefreshStatus`, `Op.CheckoutBranch`, `Op.StashAndCheckout`, `Op.CheckoutCommit`,
  `Op.CherryPick`, `Op.DeleteBranch`, `Op.Fetch`, `Op.Pull`, `Op.Push`, `Op.ForcePush` and
  `Op.PublishBranch` list `Git.Log` after `Git.Status`, read only where a branch not checked out
  is shown.
- **A commit of a branch not checked out, local or a remote's, offers what leaves the current
  branch as it is, and cherry-picking onto it.** Decided by the conditions, each also reading
  `history.showsOther`:
  - `commit.amend`, `commit.reset`, `commit.revert`: withheld. Each writes on the current branch
    from where the commit is in it; a commit shown may be on both, and still is withheld.
  - `commit.reorder`, and `commit.drag` dropped into the list or on a commit: withheld.
    `commitReorderable` reads it; the commits of the branch shown carry `rewritable` false, so a
    shell starts no reorder or squash; `Drag.Route` gains a first case, `droppedInOtherBranch`
    (the payload and the state), to `.stay`. The `reorder.*` are never reached, as no move starts.
  - `commit.checkout`: offered, a detached checkout of any commit, through its prompt as now.
  - `commit.cherryPick`: offered. `CherryPickDialog` lists every local branch but the one the
    history shows: for History, every branch but the current, as now; for another branch, the
    current one first. A drag of commits onto a local branch's row is the drop on a branch, as now;
    a remote's row takes no drop.
  - `commit.createBranch`, `commit.createTag`, `tag.delete`, `tag.deleteOne`, `commit.copySha`,
    `commit.copyTag`, `commit.select`, the files, the diff and its menus, `history.loadMore`:
    offered, as for History.
  - The comparison is History's: `compare.*` and `mergeStrategyMenu.open` are withheld while
    another branch shows, and showing one ends a comparison.
- **Checking out is its own act, three ways.** A double click on a local branch's row sends
  `branch.checkout` with its branch: the action leaves the foldout and becomes global
  (`repositoryOpen`); on a remote's branch it sends `remoteBranch.checkout` with its
  `RemoteBranch`. The row's menu and Branch › Check Out send `branch.checkoutSelected`, without a
  payload: the branch of the row's menu, else the branch shown, local or a remote's; offered by
  `selectedNotCheckedOut`, which reads a new `repo.selectedIsCurrent`. Each goes through
  `Checkout.Route` with `SwitchBranchDialog` and `branchSwitchBehavior` as now. Branch › Check Out
  is first in its menu, worded by the main views' models (`checkoutSelected`, as
  `updateFromDefault`): "Check Out feature/login", "Check Out origin/feature/login", "Check Out
  Branch" while none is selected; it is disabled, not hidden, while withheld; its key is ⇧⌘K. A
  local branch another worktree has is marked and offered as now: git refuses it in words that
  name the worktree.
- **Checking out a remote's branch checks out the local branch that tracks it, or makes one.**
  The app core finds the target: the local branch the status says tracks it (`trackedBy`) is
  checked out as any local branch is. Where none does, a local branch of the remote's name is
  made, tracking it, and checked out, in one command: `Git.Switch`'s request becomes a
  `SwitchRequest` (`branch`, and `track`, the remote's branch to make it from, or null), and with
  `track` the executor runs `git switch --quiet --create <branch> --track
  refs/remotes/<remote>/<name>`. Where a local branch of that name is there and tracks something
  else, or nothing, git refuses, and its words show in the error dialog; nothing changes. With
  changes, `Op.StashAndCheckout` stashes first, and a switch that brings them goes on where git
  can, as for any branch. `Op.CheckoutBranch`, `Op.StashAndCheckout` and `SwitchBranchDialog` take
  the params `CheckoutParams` (`branch`, `remote`), and the dialog names the local branch that
  will be checked out. The guess of `git switch <name>` is not used: it depends on
  `checkout.defaultRemote` and on how many remotes have the name.
- **The row's menu is on its row.** `branch.contextMenu` becomes global and opens
  `BranchContextMenu`, in three groups: *Check Out* (`branch.checkoutSelected`) and *Check Out in
  New Worktree…*; *Rename…* and *Copy Branch Name*; *Delete…* (withheld for the default branch, as
  now). The shell draws the two it leaves out now. `remoteBranch.contextMenu` (global, payload
  `RemoteBranch`) opens `RemoteBranchContextMenu` (params `RemoteBranch`, `global`): *Check Out*
  (`branch.checkoutSelected`) and *Copy Branch Name* (`branch.copyName`, which copies
  `origin/feature/login`). While it is open, `App.menu_remote_branch` holds its branch. It has no
  *Delete*: a remote's branch goes with its local branch, by the box of `DeleteBranchDialog`, as
  now. Each item is in the Branch menu too, but *Check Out in New Worktree…*, which is Repository
  › New Worktree… with the branch filled in.
- **The rest of the foldout goes to the menu bar.** New Branch… ⇧⌘N and Merge into Current
  Branch… ⇧⌘M are in the Branch menu, and only there; the sidebar has no button for them. The
  list's button that merges goes, with `BranchListModel.mergeInto` and `texts.chooseMergeInto`.
  There is no filter: the outline selects the row whose name starts with what is typed. No row
  counts commits ahead or behind.
- **The toolbar's list of branches goes.** `BranchListFoldout`, `BranchListModel`,
  `branchList.toggle`, `branchList.open` and `texts.current_branch_help` leave the machine;
  `BranchItem` stays for the comparison's list. The toolbar's branch button goes, and ADR 0213's
  View › Show Branches List with it. The current branch's name shows by its marked row, by the
  history's header, and by the changes: the commit button names it, and the macOS shell draws
  `ChangesModel.branchLabel` over the changed files, which it leaves out now. ADR 0209's popover
  is for the repositories and the worktrees alone.
- **The sections of branches are each window's.** Each repository has a window of its own
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)): the rows, the folders open,
  the branch shown and its history are those of the window's repository.

## Considered options

- **Nested rows,** a `children` slice in each row. The C header would need a type that holds
  itself, which the library's header has not been tried with; a flat list with a parent is what
  every other list of the header is.
- **Rows with a depth,** and no parent. The shell would find each row's folder by walking back
  through the list: a step of its own to rebuild what the core knows.
- **The short name as a row's id.** A remote's `origin/feature` and a local branch of that name
  would be one id; the full ref is what git names each by.
- **The shell splits the names,** from `Status.branches` as rows of `BranchItem`. A name read and
  cut by each shell, and the marks of a folder its own.
- **The open folders in the core,** an action for each click on a triangle. Every click would go
  through the machine and its log for a layout of one shell, as ADR 0154 says of the dividers.
- **The tree in the content list,** the sidebar with a row "Branches" only. The guidelines' two
  levels hold, but the commits of a branch go to the detail, and its diff has no pane.
- **One level of branches, full names, no folders.** Within the guidelines, but the user's own
  hierarchy is gone, and a long list is not shortened.
- **A section per remote,** titled by its name. One level fewer, but a section's title from the
  repository's data, and as many sections as remotes; one remote is the usual case, and its row
  closes like a folder.
- **The remotes' branches with the local ones,** a remote a folder of Branches. A local branch
  `origin/x` and the remote's `x` would sit in one folder.
- **`origin/HEAD` as a row.** It names a branch that has its own row; the mark says it.
- **A new effect that lists the remotes' branches,** read after the status. A command more after
  every status, and a result every world fills all the same; the status's `for-each-ref` reads
  them already.
- **Read them only after a fetch.** A push, a publish, a prune and a fetch from a terminal change
  them as well, and the status is read after each.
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
- **`git switch <name>` for a remote's branch,** git's guess. It makes a tracking branch only where
  exactly one remote has the name, or `checkout.defaultRemote` names one, and switches to a local
  branch of that name that tracks something else; what a double click does would hang on config.
- **`git branch --track` then `Op.CheckoutBranch`,** through `Op.CreateBranch`. Two commands for
  one, and a branch made and left behind where the switch fails.
- **A local branch of the name that tracks another, checked out all the same,** or a dialog that
  asks for another name. The first checks out commits the user didn't pick; the second is a form
  of its own, where New Branch… from a commit of the remote's branch does it now.
- **Delete on a remote's row.** It deletes a branch others may share, by a push that talks to the
  remote: an operation, a confirmation and a prompt setting of their own. Deleting the local
  branch with its box does it now.
- **Return checks out,** in the sidebar. A key in a list that runs git by mistake; Return in an
  outline is for editing a name.
- **⇧⌘C or ⇧⌘O for Check Out.** ⇧⌘C is the Colors window, ⇧⌘O is Clone Repository….
- **Offer no checkout of a branch another worktree has,** a condition on the payload. A
  condition of a global action reads no payload; git's refusal names the worktree.
- **Ahead and behind on each row.** The status would carry the counts of every branch.
- **A filter field,** in the sidebar or the toolbar, and a button "+" by a section's title. The
  Branch menu has New Branch… with its key, and the outline selects by typing.
- **The branch as the window's subtitle.** ADR 0213 hides the title in the toolbar.
- **Keep `BranchListFoldout` for other shells.** No shell would draw it, and the sidebar's rows
  are in every main view's model.

## Consequences

- To undo: hard, in two parts. The local tree: the machine gains
  `branch.show`, `branch.checkoutSelected`, `Op.ShowBranch`, the state `history.showsOther` and
  `repo.selectedIsCurrent`, the conditions and the case of `Drag.Route`, and loses
  `BranchListFoldout` and its actions; the C header changes, and the machine's digest changes, so
  a log recorded before replays no more, nor one recorded after once it is undone; no settings a
  shell passes and no saved state change; the fake git's `Git.Log` reads a full ref. The remotes'
  branches change what every world of the simulator implements: `Status` gains `remoteBranches`,
  which every world fills, and `Git.Switch` takes a `SwitchRequest`, which every world runs, so a
  log of a status or a switch recorded before reads no more. The shell's part, undone alone, is
  not hard.
- An accepted limit, for `docs/limits.md` with the step that checks out a remote's branch: where
  the fetch refspecs of two remotes cover one ref (`team` and `team/one`, which `git remote add`
  refuses and a config edited by hand can have), `git switch --create --track` fails with
  "ambiguous information for ref" and leaves the new branch made, with no upstream and not
  checked out. The test of a remote's name with a slash holds it.
- `src/types.zig`: `BranchRowKind`, `BranchRow`, `Sidebar.branches` and `remoteBranches`,
  `RemoteBranch`, `RemoteBranchInfo`, `Status.remoteBranches`, `SwitchRequest`, `CheckoutParams`,
  `HistoryModel.title`, `checkoutSelected` in the three models, `History.showsOther`,
  `Repo.selectedIsCurrent`; `HistoryPage.from` says it takes a full ref; `BranchListModel` goes.
  `src/machine.zig`: the actions, `Op.ShowBranch`, `RemoteBranchContextMenu`, `Git.Log` in the
  operations above, the conditions, the case of `Drag.Route`, `branch.contextMenu` and
  `branch.checkout` global, `compare.*` withheld, `Git.Switch`'s request. `src/app.zig`: the
  branch shown, asked and its commits, the menu's remote branch; `listedCommits`, `commitOf` and
  the projections read them; the branch shown renamed, deleted or gone. `src/app/view_models.zig`:
  the two trees, the title, the marks; `branches` stays for the comparison.
  `src/app/requests.zig`: the page of `Op.ShowBranch`, `Op.LoadHistory` from the list shown, the
  target of a checkout. `src/app/steps.zig`: `Git.Log` only where a branch not checked out is
  shown. `src/app/dialogs.zig`: `CherryPickDialog` lists all but the branch shown;
  `SwitchBranchDialog` names the target. `src/texts.zig` and `src/app/texts.zig`: `branches`,
  `remote_branches`, "Check Out …", "In {worktree}", "Tracked by {branch}", "Loading…";
  `chooseMergeInto` and `current_branch_help` go. `src/exec/status.zig`: `parseRefs` keeps the
  remotes' branches; `src/exec/branches.zig`: `switchTo` with `track`.
- The fake git (`test/fake_git/`): the status lists each remote's branches, its HEAD and the
  local branch that tracks each; `Git.Log` reads a full ref; `Git.Switch` with `track` makes the
  branch with its upstream, and refuses where the name is taken or the remote's branch is gone,
  in git's words.
- The journeys (`test/journey_branches.zig`, `test/journey_history.zig`, `test/journey_remote.zig`):
  the trees of `feature/a`, `feature/b/c` and `main`, and of `origin` and `upstream`, their
  parents and order, their marks, a branch of another worktree, `origin/HEAD` left out, a local
  `origin/x` beside the remote's `x`; showing a local and a remote's branch reads its page and
  pages on, is replaced by the one asked last, and changes no status; the conditions above, each
  way; checking out by each of the three ways, through the dialog and the setting; a remote's
  branch tracked, not tracked, and of a name taken; the branch shown renamed, deleted, pruned,
  checked out and switched away from; History selected after `area.select` and `branch.compare`;
  the cherry-pick dialog's list. The journeys that open `branchList.toggle` send the actions
  themselves. `test/abi_test.zig` reads the new types. The simulation's points grow by the
  actions, the operation and its steps, the route's case and the menu; none goes into `never` or
  `unreached` without the user.
- What the library relies on is tried first on a small machine in `uim/test/`: a route reached by
  two actions whose payloads differ, `Branch` and `RemoteBranch`, hands the operations and the
  dialog after it the params each payload fills
  ([`uim/test/two_payloads_spike_test.zig`](../../uim/test/two_payloads_spike_test.zig)).
- `shells/macos/Sources/GitDesk/`: the sidebar view of ADR 0213 gains the two sections, an
  `NSOutlineView` whose items are made once per `id` and kept between events; a click sends the
  row's show, a double click its checkout, a right click its menu at its row, a drop of commits on
  a local branch the drop on a branch; `Menus.swift` draws the rows' menus and Branch › Check Out
  ⇧⌘K; `HistoryScreen.swift` draws the title; `ChangesScreen.swift` draws `branchLabel`;
  `Toolbar.swift` loses the branch button; `Menus.draws` loses the foldout.
- `shells/macos/UIScript.swift` and `smoke.sh`: commands that select an outline's row by its id,
  double-click it, open or close a row by its id, and read a row's marks; the sessions that read
  `toolbar.branch` read the current row (`refs/heads/<name>`). One session makes `feature/a` and
  `feature/b`, opens the folder, shows `feature/a`'s commits, cherry-picks one onto the current
  branch from the dialog, checks a branch out by a double click, the row's menu and ⇧⌘K, and
  deletes the branch shown. With the sandbox's `$tmp/remote.git`: `origin/feature` is marked as
  tracked by `feature`, and its double click checks `feature` out; a branch pushed there as
  `topic/x` and fetched shows its commits, and its double click makes `topic/x` tracking it, which
  git confirms; a local branch of a remote's name that tracks nothing shows git's refusal. The
  window's snapshots are looked at and shown to the user before the shell's part is merged.
- Docs: `docs/ux/macos-conventions.md` gains sections on outline views, context menus, the menu
  bar and the keyboard from the pages above, and its "GitDesk:" lines say the trees and the
  departure; `docs/ux/ui-catalog.md` sections 4.2, 6 and 9; `docs/architecture.md` the trees'
  model, the remotes' branches of the status, and the history of a branch. Accepted ADRs brought
  in line: ADR 0209 (the branch list leaves it), ADR 0192 (the marks are a row's of the sidebar),
  ADR 0096, ADR 0104 and ADR 0164 (the toolbar names no branch), ADR 0116 (the comparison's
  branches are `BranchItem`s), and ADR 0213's bullets on branches, the toolbar and the View menu.
- TODO.md: "A row's menu of a list drawn as a menu" keeps the worktrees; "The history" loses the
  sentence on dropping on a branch; the item on `branchList.open` goes; the counts of what a
  control or a key reaches change.
- Built in steps, each leaving the app working: first the tests against git below and the spike
  of the library; then the local tree in the core, with the foldout still there; then the shell's
  Branches section, its menu, the double click and ⇧⌘K, the toolbar's button still there; then
  the foldout and the button go, `branchLabel` is drawn, and the smoke test and the docs follow;
  then the remotes' branches in the status, the executors and the fake git, the sidebar's model
  listing them; last the section Remote Branches in the shell, its menu, its checkout, and its
  sessions of the smoke test.

Tried against git, in [`test/exec_test.zig`](../../test/exec_test.zig): "a branch `a` and a
branch `a/b` can't both be made, either way", with the ref store git makes by default and with
`--ref-format=reftable` where the git of the test has it; "no branch name git takes has an empty
part between slashes"; "a page named by a branch's full ref reads the branch, not a tag of its
name, and the next page continues it", after the branch moved; "a page named by
refs/remotes/<remote>/<name> reads the remote's branch, and the next page continues it"; "a
switch to a branch another worktree has checked out is refused, and changes nothing"; "for-each-ref
lists a remote's branches, its HEAD as a symref, and a local branch's upstream as a full ref",
in the order of their full refs, byte by byte; "a remote's name may hold a slash, and its
branches' refs are cut by the remotes `git remote` lists"; "a fetch with `--prune` drops the
remote's branch the remote no longer has"; "a switch --create --track makes the branch with that
upstream, checks it out and brings the changes along", run as `git switch --quiet --create <name>
--track refs/remotes/<remote>/<name>`; "a switch --create --track is refused where the name is
taken or the remote's branch is not, and changes nothing", nor where a change is in its way; and
"a switch --create --track makes that upstream whatever branch.autoSetupMerge and
checkout.defaultRemote say".
