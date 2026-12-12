# GitDesk UI catalog (modelled on GitHub Desktop)

Source: GitHub Desktop for macOS (the build with worktrees and Copilot), explored on 2026-11-11
against the private test repository `brodo/gitdesk-ux-test`
(`~/Documents/GitHub/gitdesk-ux-test`).

Items marked **†** exist in GitHub Desktop but are described from general knowledge of the app,
not from that exploration. Check them before relying on the details.

The state machine that wires these names together is [src/machine.zig](../../src/machine.zig),
with its views and operations by area in [src/machine/](../../src/machine/) and the types of
its values in [src/types.zig](../../src/types.zig). It is written in Zig, in the format
specified in [ui-machine-format.md](https://github.com/brodo/uim/blob/main/docs/ui-machine-format.md). A machine
with a mistake doesn't compile; after every edit, check it:

```bash
zig build test
```

Section 11 lists the GitDesk-specific conventions the machine follows. GitDesk is a client for
plain git ([ADR 0041](../adr/index.md#0041)): the catalog names the
parts GitDesk has, and section 12 lists what it leaves out of GitHub Desktop. Section 7, the
area Issues, is GitDesk's own: GitHub Desktop has none.

## 1. Naming conventions

- Window, region, view, widget
  - Convention: `PascalCase`, unique across the app
  - Example: `CommitSummaryField`
- Kinds
  - Convention: `Window`, `Region`, `View` (fills the main pane), `Foldout` (toolbar drop-down
    panel), `Popover`, `Menu` (native context or drop-down menu), `Dialog` (modal), `Banner`, `Card`
- User action
  - Convention: `noun.verb`, dotted lowerCamel. The action name a view accepts in the state machine
  - Example: `commit.submit`
- Git / IO operation
  - Convention: `Op.<Verb><Noun>` (an operation in the state machine)
  - Example: `Op.PushBranch`
- Confirmation prompt
  - Convention: `Confirm<Thing>Dialog`, one for each entry in Settings › Prompts
  - Example: `ConfirmForcePushDialog`

## 2. Main window layout

```
MainWindow
├─ Toolbar
│  ├─ RepositoryButton          → RepositoryListFoldout
│  ├─ WorktreeButton            → WorktreeListFoldout   (only shown when there are linked worktrees
│  │                                                      or "Always show worktree list" is on)
│  ├─ BranchButton              → BranchListFoldout
│  ├─ RemoteActionButton        (Add remote / Publish branch / Fetch / Pull / Push; changes with the repo state)
│  └─ RemoteActionMenuButton    → RemoteActionMenu      (hidden while the mode is plain "Fetch")
├─ BannerSlot                   (MergeConflictsBanner | SuccessBanner | …)
├─ Sidebar (resizable, ⇔ ResizeHandle)
│  ├─ SidebarTabs: ChangesTab (count badge) | HistoryTab
│  ├─ ChangesSidebar            (when ChangesTab is active)
│  └─ HistorySidebar            (when HistoryTab is active)
└─ MainPane: one of
   NoChangesView | WorkingDiffView | StashView | CommitDetailsView | CompareEmptyView | MultiCommitDiffView†
```

All toolbar buttons are separated by `ToolbarResizeHandle`s. The toolbar items can be resized
by dragging.

The macOS shell's window of a repository has three panes, an `NSSplitViewController`
([ADR 0213](../adr/index.md#0213)):

```
MainWindow                      (titled by the repository open; the toolbar doesn't show the title)
├─ Toolbar
│  ├─ ToggleSidebar             (over the sidebar; View › Show/Hide Sidebar, ⌃⌘S)
│  ├─ SidebarTrackingSeparator
│  └─ one section beside it ([ADR 0219](../adr/index.md#0219)):
│     flexible space, RepositoryButton, DiffSettingsButton, RemoteActionButton
├─ Sidebar                      (the window's full height: the rows of the model's `sidebar`)
│  ├─ Changes (count badge) | History | Issues (count badge) | Stashed Changes (while there is a stash)
│  ├─ Milestones                (a group: the open milestones, once the issues were read)
│  ├─ Branches                  (a group: the local branches, folders split at each `/`)
│  ├─ Worktrees                 (a group, with "+": the worktrees, while there is more than one)
│  └─ Submodules                (a group: the submodules of the working tree, while it has any)
├─ List                         (ChangesSidebar | HistorySidebar | the stash's files | IssueList)
└─ Detail                       (the diff | CommitDetailsView over the files and the diff | IssueDetail)
```

A row of the sidebar sends `area.select` with its area. The sidebar collapses in a window
narrower than the three panes at their least, and a main view of no repository fills the window
alone. The model's `sidebar.branches` holds the local branches as a tree under the title
"Branches" (`GD_TEXT_branches`): a click on a branch's row sends `branch.show`, which shows its
history, titled by it (`HistoryModel.title`); a double click `branch.checkout`, and a right click
`branch.contextMenu`. A folder's row opens and closes on a click and is never selected. A
branch's row has its marks: a checkmark where it is checked out, "Default", "Not published" and
the worktree that has it ("In wt-1"). In the macOS shell the worded marks show only while the
row has room for the whole name beside them, giving way one by one from the last, and the name
is cut in the middle only once none is left; the checkmark stays, and the row's help is the
whole name. The toolbar has no button of the branch: the current branch shows by its marked
row, by the history's header and by the changes, whose header names it (`branchLabel`, "Branch:
main") and whose commit button too
([ADR 0215](../adr/index.md#0215)).
`sidebar.remoteBranches` is the section Remote Branches (`GD_TEXT_remote_branches`): a row of
each remote with a branch known (`GD_BranchRowKind_remote`, its whole name, `origin`), then its
branches as a tree as the local ones are, each row with its `remote`, marked "Default" where the
remote's HEAD names it and with the local branch that tracks it ("Tracked by feature",
`trackedBy`). A click on a branch's row sends `remoteBranch.show`, a double click
`remoteBranch.checkout`, and a right click `remoteBranch.contextMenu`, each with the remote and
the branch; the history's title is `origin/feature`. A remote's row opens and closes as a
folder's, and a remote's branch takes no drop. The macOS shell doesn't draw the section.
Under them, `sidebar.worktrees` holds the worktrees under the title "Worktrees"
(`GD_TEXT_worktrees`), while the repository has more than the one it was opened in: each a
`WorktreeItem` with its folder's name, its branch, its marks and the one open `current`. A
worktree's row is never selected: a double click on it sends `worktree.select`, a right click
`worktree.contextMenu`, and the group's header has a button "+" that sends `worktree.new.open`,
its help `GD_TEXT_new_worktree_ellipsis`. The macOS shell draws a row with a tree's symbol, the
folder's name, its path as its help, and its marks in secondary text, as a branch's: what it has
checked out (`checkedOut`), "Locked" and "Folder missing", giving way one by one from the last,
and a checkmark on the one open ([ADR 0225](../adr/index.md#0225)).
Under them, `sidebar.submodules` holds the submodules of the working tree open under the title
"Submodules" (`GD_TEXT_submodules`), while it has any, as Tower's sidebar lists them: each a
`SubmoduleItem` with its path, its folder, the short sha of the commit it has checked out and its
`state` against the commit the repository records. The macOS shell draws a row with the icon of a
submodule, the path as its title, its folder as its help, and its marks in secondary text: the
commit, then "Not initialized" (`GD_TEXT_not_initialized`), "New commits" (`GD_TEXT_new_commits`)
or "Conflicted" (`GD_TEXT_submodule_conflicted`) where it is not at the commit recorded; a
submodule's row is never selected ([decisions](../decisions.md)). A double click sends
`submodule.select`, which opens one initialized in a window of its own, and a right click
`submodule.contextMenu`, each with its path and its folder.

## 3. Toolbar

- `RepositoryButton`
  - Kind: toolbar drop-down, the first of the toolbar's group at its trailing edge
    ([ADR 0226](../adr/index.md#0226))
  - Content and states: Caption "Current Repository" (`GD_TEXT_current_repository`) over the name
    of the repository open, its alias or the last part of its path, as the list names it. The model
    of each main view names it as `repository`, null while no repository is open (after the
    current one was removed and no other opened), when the button shows the caption alone and
    opens the list all the same. GitDesk has no `RepositoryKindIcon`: the macOS shell draws one
    symbol, a book, for every repository, and the remote's button says whether it has a remote
    ([ADR 0164](../adr/index.md#0164))
  - Actions: `repositoryList.toggle`; the list opens under the button, which closes it while it is
    open
- `WorktreeButton`
  - Kind: toolbar drop-down
  - Content and states: Caption "Current Worktree", the name of the worktree's folder, folder
    icon. GitDesk has no such button: the sidebar's group Worktrees lists them, the one open
    marked (section 2, [ADR 0225](../adr/index.md#0225))
  - Actions: none in GitDesk
- `BranchButton`
  - Kind: toolbar drop-down
  - Content and states: Caption "Current Branch", branch name (a short SHA when HEAD is detached).
    GitDesk has no such button: the sidebar's group Branches lists the branches, the current one
    marked (section 2)
  - Actions: none in GitDesk
- `RemoteActionButton`
  - Kind: toolbar button
  - Content and states: See the mode table below
  - Actions: `remote.primary`
- `RemoteActionMenuButton`
  - Kind: toolbar drop-down arrow
  - Content and states: Shown in every mode except plain fetch
  - Actions: `remoteMenu.toggle`

### 3.1 `RemoteActionButton` modes

One mode per value of `repo.remoteStatus` of the state. GitHub Desktop draws a second line under
the title, its subtitle; a toolbar's button of macOS has one line
([macos-conventions.md](macos-conventions.md), Toolbars), so GitDesk says "Last fetched …"
beside the title and what the subtitle says otherwise in the button's help:

- `noRemote`
  - Title: Add remote
  - Help: Add the URL of a remote, to publish this repository
  - Icon: upload
  - `remote.primary` resolves to: `RepositorySettingsDialog`, once `Op.LoadRepositorySettings`
    read what it starts with; saved with a URL, it publishes the branch. This mode is GitDesk's
    own
- `unpublishedBranch`
  - Title: Publish branch
  - Help: Publish this branch to {remote}
  - Beside the title: Last fetched {relative time}
  - Icon: upload
  - `remote.primary` resolves to: `Op.PublishBranch`
  - On a detached HEAD (`repo.tip`), with a remote: dimmed, with the help "Cannot publish
    detached HEAD", or "Rebase in progress" while a rebase waits, as GitHub Desktop's
    `detachedHeadButton`
- On a branch without a commit (`repo.tip`), with a remote: the mode `upToDate`, whatever the
  status of the remote, as GitHub Desktop's button fetches there
- `upToDate`
  - Title: Fetch {remote}
  - Help: Fetch the latest changes from {remote}
  - Beside the title: Last fetched {relative time}
  - Icon: sync
  - `remote.primary` resolves to: `Op.Fetch`
- `ahead`
  - Title: Push {remote}
  - Help: Push N commits (and M tags) to {remote}
  - Beside the title: Last fetched …
  - Icon: ↑
  - Badge: `N ↑` (commits and/or tags)
  - `remote.primary` resolves to: `Op.Push`
- `behind`
  - Title: Pull {remote}
  - Help: Pull N commits from {remote}
  - Beside the title: Last fetched …
  - Icon: ↓
  - Badge: `N ↓`
  - `remote.primary` resolves to: `Pull.Route`: `Op.Pull`, or `StashBeforeRebaseDialog` where a
    pull that rebases is over changes
- `diverged`
  - Title: Pull {remote}
  - Help: Pull M commits from {remote}
  - Beside the title: Last fetched …
  - Icon: ↓
  - Badge: `N ↑ M ↓`
  - `remote.primary` resolves to: `Pull.Route`, as `behind`
- `busy`
  - Title: Fetching / Pushing to / Pulling / Publishing branch
  - Help: Hang on…
  - Icon: spinner
  - `remote.primary` resolves to: disabled, with the reason `busy`, worded as the help; Fetch,
    Pull and Push of the menus are dimmed too, "Wait for the operation with the remote to
    finish", while a fetch of `AutoFetch` runs as well, as GitHub Desktop's menu turns them off
    while `networkActionInProgress`

`{remote}` is the tracking remote of the current branch. On a fork it is `upstream/<branch>`,
as in "Fetch upstream/videotoolbox".

The model of each main view (`ChangesModel`, `HistoryModel`, `StashModel`) carries the button as
`chrome.remote`, a `RemoteButton`: `action`, what a click does (`addRemote`, `publish`, `push`, `pull`
or `fetch`, the way `RemoteAction.Route` takes), `busy`, the `title` worded above with the
remote the status names ("Fetch origin"), `fetched`, when the repository was last fetched
("Last fetched 5 minutes ago", null without a remote), and `badge`, the commits ahead and
behind in words ("2↑ 1↓"). While a call of the remote runs, the title says which
("Pushing to origin") ([ADR 0096](../adr/index.md#0096)). Its `help`
says what a click does with the commits and the remote ("Push 2 commits to origin"), and "Hang
on…" while a call of the remote runs; `hasMenu` says that the button of the menu under it is
shown: while the repository has a remote. The help of the other buttons of the toolbar is a text of the machine
(`GD_TEXT_changes_help`, `GD_TEXT_history_help`, `GD_TEXT_current_repository_help`,
`GD_TEXT_remote_menu_help`, `GD_TEXT_diff_settings_help`,
[ADR 0104](../adr/index.md#0104)).

### 3.2 `RemoteActionMenu` (drop-down under `RemoteActionMenuButton`)

- `FetchMenuItem`
  - Label / description: Fetch {remote} – "Fetch the latest changes from {remote}"
  - Visible when: always
  - Action: `remote.fetch`
- `ForcePushMenuItem`
  - Label / description: Force push {remote} – "Overwrite any changes on {remote} with your local
    changes"
  - Visible when: diverged
  - Action: `remote.forcePush`

Its model, `RemoteMenuModel`, words both items, `fetch` and `forcePush`, each a `MenuItem` of a
title and a description. An item is there while the event offers its action.

## 4. Foldouts (toolbar drop-down panels)

### 4.1 `RepositoryListFoldout`

- `RepositoryFilterField`
  - Kind: search field
  - Notes: Filters the list
  - Actions: `repositoryList.filter`
- The items that add a repository, after the repositories
  - Kind: menu items
  - Notes: *Clone Repository…*, *New Repository…*, *Add Local Repository…*, the File menu's
  - Actions: `repository.clone.open`, `repository.create.open`, `repository.addLocal.open`
- *Edit Groups…*, last
  - Kind: menu item
  - Notes: Opens the settings at the pane Repositories (GitDesk's own)
  - Actions: `repositoryList.editGroups`
- `RepositoryGroupHeader`
  - Kind: header
  - Notes: Grouped by owner (`brodo`) or "Other"
- `RepositoryRow`
  - Kind: list row
  - Notes: `RepositoryKindIcon`, name, `RepositoryStatusIndicator` (blue dot = uncommitted changes,
    `↓`/`↑` pill = behind/ahead), checked/selected = current
  - Actions: `repository.select`

In GitDesk the list's model, `RepositoryListModel`, has a `RepositoryItem` per repository, its
`name` (its alias or the last part of its path, as the toolbar names the open one) and its `path`,
which tells two of one name apart, in `sections`, one per group the person named that holds one,
under its name, then those of no group, under "Other" where any group holds one and with no
header while none does; `current`, the path of the one open; `filter`, the text of its filter,
and `noneFound`, while that text matches no repository. The filter keeps in each section the
repositories whose name or folder's name it matches, the closest first, and drops a section it
leaves empty. The groups are kept in the settings' pane Repositories
([ADR 0296](../adr/0296-repositories-are-kept-in-groups-the-person-names.md)), not by owner. The
macOS shell draws the list as a menu under `RepositoryButton`: the filter's search field at its
top, then each section, after a separator and under a section header where it has one, an item
per repository with its name and its path under it, the one open checked, or the core's "Sorry,
I can't find that repository"; then the items that add a repository, and Edit Groups…
(`repositoryList.editGroups`), which opens the pane. It has no kind icon and no status
indicators; adding a repository is the File menu's too, and what is done to the open one the
Repository menu's. *Show Repository List* of the View menu opens it too
([ADR 0164](../adr/index.md#0164)).

A row has no menu
([ADR 0223](../adr/index.md#0223)): what is done to a
repository is done to the one open, from the Repository menu. A row whose folder is gone, or holds
no repository, picked, opens `RemoveMissingRepositoryDialog` (section 8.1).

### 4.2 `BranchListFoldout`

- `BranchFilterField`
  - Kind: search field
  - Actions: `branchList.filter`
- `NewBranchButton`
  - Kind: button
  - Actions: `branch.new.open`
- `BranchGroupHeader`
  - Kind: header
  - Notes: "Default Branch", "Recent Branches", "Other Branches"†
- `BranchRow`
  - Kind: row
  - Notes: Check mark on the current branch, branch icon, name, relative time of the last commit
  - Actions: `branch.checkout`, `branch.contextMenu`
- `MergeIntoCurrentButton`
  - Kind: footer button
  - Notes: "Choose a branch to merge into **{current}**"
  - Actions: `branch.merge.open`

GitDesk has no such foldout: the sidebar's group Branches lists the branches (section 2), whose
rows send `branch.show`, `branch.checkout` and `branch.contextMenu`, all global
([ADR 0215](../adr/index.md#0215)).
A row of the default branch is marked "Default" (`GD_TEXT_default_branch`, where
`BranchRow.isDefault`) and one the remote doesn't have "Not published" (`GD_TEXT_not_published`,
where `BranchRow.published` is false); a row can have both
([ADR 0192](../adr/index.md#0192)).
There is no filter, no groups by recency and no time of the last commit. A new branch and a
merge into the current one are Branch › New Branch… ⇧⌘N (`branch.new.open`) and Merge into
Current Branch… ⇧⌘M (`branch.merge.open`), with no button in the window.

`BranchContextMenu`, of a row of the sidebar's Branches, in three groups:
*Check Out* (`branch.checkoutSelected`, `GD_TEXT_check_out`; absent for the branch checked out)
and *Check Out in New Worktree…* (`branch.checkoutInWorktree`); *Rename…* (`branch.rename.open`)
and *Copy Branch Name* (`branch.copyName`); *Delete…* (`branch.delete.open`, absent for the
default branch)
([ADR 0215](../adr/index.md#0215)).
GitHub Desktop's has *Rename…*, *Copy Branch Name*, *Checkout in New Worktree…* and *Delete…*,
for the default branch too.

`RemoteBranchContextMenu`, of a row of a remote's branch, params `RemoteBranch` (`remote`,
`branch`): *Check Out* (`branch.checkoutSelected`), which checks out the local branch that
tracks it, or makes one of its name that does, and *Copy Branch Name* (`branch.copyName`),
which copies `origin/feature`; no *Delete*, as a remote's branch goes with its local branch
([ADR 0215](../adr/index.md#0215)).

`RemoteContextMenu`, of a remote's row, params `Remote` (`remote`), model
`RemoteContextMenuModel`: *Fetch upstream* (`remote.fetchRemote`, `Op.FetchRemote`), which fetches
the remote while a fetch can be made, and Repository › Fetch All Remotes (`remote.fetchAll`,
`Op.FetchAllRemotes`) every remote; *Rename…* (`remote.rename.open`, `RenameRemoteDialog`),
*Edit URL…* (`remote.editUrl.open`, `EditRemoteUrlDialog`), and *Remove…* (`remote.remove.open`), which leads to
`ConfirmRemoveRemoteDialog`, naming the local branches that track the remote; each of the three
carries the remote, and Repository › Remotes sends them from a main view for each remote of
`Chrome.remotes`. The header of the
group Remote Branches has a button, *Add Remote…* (`remote.add.open`, `AddRemoteDialog`, Name
and URL), which Repository › Add Remote… sends too ([decisions](../decisions.md)).

### 4.3 `WorktreeListFoldout`

`WorktreeFilterField`, `NewWorktreeButton` (`worktree.new.open`), group header "Main Worktree" or
"Linked Worktrees", and `WorktreeRow` (check mark, folder name, checked-out branch on the right)
→ `worktree.select`, `worktree.contextMenu`. GitDesk has no such foldout: the sidebar's group
Worktrees lists the worktrees, with no filter and no groups, and its header's button sends
`worktree.new.open` (section 2, [ADR 0225](../adr/index.md#0225)).
`WorktreeContextMenu`, of a row, holds *Switch to Worktree* (`worktree.switch`,
`GD_TEXT_switch_to_worktree`, absent on the worktree open; `worktree.select` of the one open
changes nothing), then *Remove…* (`worktree.remove`), which leads to
`ConfirmRemoveWorktreeDialog`, and *Show in Finder* (`worktree.showInFinder`, the platform's
words), which opens the worktree's folder.
`SubmoduleContextMenu`, of a row of the group Submodules, holds *Open in New Window*
(`submodule.open`, `GD_TEXT_open_in_new_window`, absent on one not initialized), then *Update*
(`submodule.update`, `GD_TEXT_update_submodule`, Tower's word), which clones one not initialized
and checks out the commit recorded, asking as a fetch does, then *Remove…* (`submodule.remove`),
which leads to `ConfirmRemoveSubmoduleDialog` ([decisions](../decisions.md)). The header of the
group Submodules has a button, and the Repository menu an item *Add Submodule…*, which send
`submodule.add.open`: `AddSubmoduleDialog` asks for the URL and the path within the working tree.

`worktree.select` opens the worktree in place of the repository's folder: the calls act on it,
the views show it, and the repository keeps it open across a switch and a restart; the main
worktree is the repository's own folder
([ADR 0115](../adr/index.md#0115)). Each
`WorktreeItem` of the sidebar, the main one first, has its `path` and its folder's `name`, what
it has checked out in words (`checkedOut`, "Detached at 4e99f16"), and whether it is `current`,
`locked` and `prunable` (its folder is gone).
*Remove…* is offered for a linked worktree that is not the one open (the projection
`worktreeRemovable` of its `worktree`). The marks and the items are texts of the machine
(`GD_TEXT_locked`, `GD_TEXT_folder_missing`, `GD_TEXT_new_worktree_ellipsis`,
`GD_TEXT_remove_ellipsis`)
([ADR 0117](../adr/index.md#0117)).

## 5. Changes tab

### 5.1 `ChangesSidebar`

- `ChangesFilterOptionsButton`
  - Kind: icon drop-down
  - Notes: Opens `ChangesFilterPopover`; shows whether an option is on (`filterOptionOn`)
  - Actions: `changesFilter.open`
- `ChangesFilterField`
  - Kind: text field "Filter"
  - Notes: Filters file paths; the core holds the text (`filter`) and filters
    ([ADR 0153](../adr/index.md#0153)). While it hides every
    file, the list says so (`filterHidesAll`) with a button *Clear Filter*
  - Actions: `changes.filter` (the text as its payload), `changes.filter.clear`
- `SelectAllChangesCheckbox`
  - Kind: tri-state checkbox
  - Notes: "N changed files", or "3 of 12 changed files" while the filter hides some, the view
    model's `filesLabel`; on, off or mixed (some files, or some lines of a file, included) for
    the files that show, as the view model's `includeAll` says. The macOS shell names the branch
    the changes are on at the header's trailing end, the view model's `branchLabel` ("Branch:
    main")
  - Actions: `changes.includeAll.toggle`
- `ChangedFileList`
  - Kind: list
- `ChangedFileRow`
  - Kind: row
  - Notes: `IncludeCheckbox`, a tri-state checkbox as the row's `inclusion` says (`all`, `some`
    lines, `none`); a click includes the file whole unless it is, and then leaves it out
    ([ADR 0112](../adr/index.md#0112)). Path as its `folder`
    and `name` ([ADR 0103](../adr/index.md#0103)),
    `FileStatusIcon` as the row's `kind` says, with its words as its help and its label (new =
    green ⊞, modified = yellow ⊡, deleted†, renamed†; conflicted = orange ⚠ "Conflicted" while the
    file has a conflict left, resolved = green ✓ "Resolved" once a side was taken or its markers
    edited out, while the operation waits, as GitHub Desktop's `mapStatus` and `iconForStatus`
    say). A conflicted or resolved file is of no kind of the filter's options, and always shows
  - Actions: `changes.file.select`, `changes.file.toggleInclude`, `changes.file.contextMenu`;
    and, from the menu bar, the items of its menu for the changed file selected: `file.copyPath`,
    `file.copyRelativePath`, `file.reveal`, `file.openInEditor`, `file.openDefault`,
    `file.openInDiffTool`, `changes.file.discard`, `changes.file.ignore`, `changes.file.ignoreExtension`,
    `changes.file.lfs` and `changes.file.lfsExtension`, offered
    while one is selected and acting on it, as its menu acts on its file
    ([ADR 0259](../adr/0259-the-menu-bar-acts-on-what-is-selected.md))
- `StashedChangesButton`
  - Kind: row button "Stashed Changes ›"
  - Notes: Only when a stash exists for this branch. GitDesk has no such button: the sidebar's
    row Stashed Changes, there while the model's `sidebar` lists the stash, shows it
    ([ADR 0213](../adr/index.md#0213))
  - Actions: `area.select` with the area `stash`
- `CommitMessageForm`
  - Kind: region
- `CommitAuthorAvatar`
  - Kind: avatar button
  - Notes: Shows the commit author
  - Actions: `commit.author.show`
- `CommitSummaryField`
  - Kind: combo field
  - Notes: Placeholder "Summary (required)". When one file is included, a summary is suggested, e.g.
    "Create notes.txt" or "Update app.js"
  - Actions: `commit.summary.edit`
- `CommitDescriptionField`
  - Kind: text area "Description"
  - Actions: `commit.description.edit`
- `AddCoAuthorsButton`
  - Kind: icon toggle
  - Notes: Shows `CoAuthorsField` ("Co-Authors", by name and email) above the commit button
  - Actions: `commit.coAuthors.toggle`
- `CommitOptionsButton`
  - Kind: icon button by `CommitButton`, with a count beside it
  - Notes: Opens `CommitOptionsMenu`. While an option is on, it shows how many, "1 option", "2
    options", as `ChangesModel.commitOptions` says, with the options on in the menu's order; its
    help is "Options of the next commit"
    ([ADR 0171](../adr/index.md#0171))
  - Actions: `commitOptions.open`
- `CommitTemplatesButton`
  - Kind: button "Templates" with the symbol of a document, under `CommitDescriptionField`
  - Notes: Opens `CommitTemplatesMenu`; its help is "Fill the message from a template". GitHub
    Desktop has no commit templates; Tower's button "Commit template" is in the toolbar under the
    description ([ADR 0292](../adr/0292-gitdesk-keeps-commit-templates-of-its-own.md))
  - Actions: `commitTemplates.open`
- `CommitButton`
  - Kind: primary button
  - Notes: "Commit N files to **{branch}**", "Commit to **{branch}**" when disabled, "Amend last
    commit" in amend mode. Disabled while a file is conflicted, which the conflicts banner says
    ([ADR 0107](../adr/index.md#0107))
  - Actions: `commit.submit`
- `AmendModeNotice`
  - Kind: info text
  - Notes: "Your changes will modify your **most recent commit**. *Stop amending* to make these
    changes as a new commit."
  - Actions: `amend.stop`
- `UndoCommitBar`
  - Kind: footer
  - Notes: "Committed just now" with the last summary, plus `UndoCommitButton`
  - Actions: `commit.undo`

`ChangesFilterPopover`: checkboxes *Included in commit (n)*, *Excluded from commit (n)*, *New files
(n)*, *Modified files (n)*, *Deleted files (n)*, each counting the changed files it holds for
without the filter, and *Clear Filter* while an option is on; its model is
`ChangesFilterModel`, and a toggle leaves it open. Actions: `changesFilter.toggle`,
`changes.filter.clear`, and `dismiss`, which closes it.

`CommitOptionsMenu` (toggle items): *Bypass Commit Hooks*, *Add Signed-off-by*, *Allow Empty
Commit*, each checked while it is on → `commitOptions.toggle`, which closes the menu. Its model is
`CommitOptionsModel`: an item per option with the option, its words and whether it is on.

`CommitTemplatesMenu`: *Git's Template* while git's `commit.template` names one the status read,
GitDesk's templates by their names, each → `commitTemplate.pick` with the `CommitTemplatePick` its
item holds, which fills the summary and the description with it, comments taken out, in place of
what the form held, and closes the menu; a separator, and *Edit Templates…*
(`commitTemplates.edit`), which closes the menu and opens the settings at the pane Templates. Its
model is `CommitTemplatesModel` ([ADR 0292](../adr/0292-gitdesk-keeps-commit-templates-of-its-own.md)).

`ChangedFileContextMenu`: *Discard Changes…* (`changes.file.discard`), *Stash File*
(`changes.file.stash`, which stashes the file alone, as the branch's stash), *Stash Checked Files*
(`changes.stashChecked`, while some boxes are checked and not all), *Ignore File (Add to
.gitignore)* (`changes.file.ignore`), *Ignore All \*.{ext} Files (Add to .gitignore)*
(`changes.file.ignoreExtension`, only for a file with an extension, which the view model's
`ignoreExtension` names), *Track with Git LFS* (`changes.file.lfs`, the
file by its name, or *Untrack from Git LFS* where `.gitattributes` tracks it so) and *Track All
\*.{ext} Files with Git LFS* (`changes.file.lfsExtension`, only for a file with an extension, or
*Untrack All \*.{ext} Files from Git LFS* where `.gitattributes` tracks them), which the view
model's `lfs` and `lfsExtension` word, as Tower's menu of a file of the working copy tracks it
with Git LFS, *Copy File Path* (`file.copyPath`), *Copy Relative File Path*
(`file.copyRelativePath`), *Reveal in Finder* (`file.reveal`), *Open in {Editor}*
(`file.openInEditor`), *Open with Default Program* (`file.openDefault`), *Open in Diff Tool*
(`file.openInDiffTool`, only while the settings name a diff tool, as the menu of a file of a
commit has it too). With several files selected the labels become plural†.

### 5.2 Main pane on the Changes tab

**`NoChangesView`**: heading "No local changes" with the line "There are no uncommitted changes in
this repository. Here are some friendly suggestions for what to do next." It holds a stack of
`SuggestionCard`s. The first card is highlighted and depends on the repo state:

- `AddRemoteCard`
  - Shown when: repo has no remote
  - Button → action: Add remote → `remote.push`, which leads to `RepositorySettingsDialog` and
    publishes the branch once the URL is saved. This card is GitDesk's own
  - Shortcut hint: ⌘P
- `PublishBranchCard`
  - Shown when: branch not on remote
  - Button → action: Publish branch → `remote.push`, which publishes it
  - Shortcut hint: ⌘P
- `PushCommitsCard`
  - Shown when: local commits ahead
  - Button → action: Push origin → `remote.push`
  - Shortcut hint: ⌘P
- `PushTagsCard`
  - Shown when: unpushed tags
  - Button → action: Push origin → `remote.push`
  - Shortcut hint: ⌘P
- `PullCommitsCard`
  - Shown when: remote commits behind
  - Button → action: Pull origin → `remote.pull`
  - Shortcut hint: ⌘⇧P
- `ViewStashCard`
  - Shown when: stash exists
  - Button → action: View stash → `area.select` with the area `stash`
- `OpenInEditorCard`
  - Shown when: always
  - Button → action: Open in {Editor} → `repository.openInEditor`. "Select your editor in
    *Settings*" link → `app.settings.open`
  - Shortcut hint: ⌘⇧A
- `ShowInFinderCard`
  - Shown when: always
  - Button → action: Show in Finder → `repository.showInFinder`
  - Shortcut hint: ⌘⇧F

**`WorkingDiffView`**: diff of the selected changed file.

- `DiffHeader`
  - Kind: bar
  - Notes: File path, `DiffSettingsButton` (gear ▾), `FileStatusIcon`
  - Actions: `diffSettings.open`
- `HunkHeader`
  - Kind: row
  - Notes: `@@ -a,b +c,d @@ context`
- `ExpandContextButton`
  - Kind: ↑ / ↓ / ⇕ gutter buttons
  - Notes: Load more context lines above or below
  - Actions: `diff.expand`
- `DiffLineGutter`
  - Kind: old/new line-number columns with check marks
  - Notes: A check mark per row as its `inclusion` says, where its `toggles` is set: an added or
    a removed line, and a hunk's header, all, some or none of its lines. Click on a line toggles
    it; drag over rows toggles their changed lines as the first of them says; click on the hunk
    area includes the hunk unless it is, and then leaves it out. Rows are named from 1, as the
    list `diffLines` holds them. Unchecked lines are shown grey. A mark's help is
    `Inclusion.text` of its case, what it says and what a click does (ADR 0141). Offered while the diff's
    `selectable` is set: a new or modified file, not conflicted, no operation waiting, white
    space shown ([ADR 0112](../adr/index.md#0112)). In the layout Words a row's mark stands for
    its whole change, the rows of `diffLines` its `lines` names, which a click and the menu send
    ([ADR 0289](../adr/0289-the-diff-compares-by-words.md))
  - Actions: `diff.line.toggleInclude`, `diff.hunk.toggleInclude`, `diff.gutter.contextMenu`
- `DiffLine`
  - Kind: code row
  - Notes: `+` green, `-` red, context white; syntax highlighted. In the layout Words, the rows of
    the list `diffWords`: a changed line once, without its sign, its removed words struck through
    over red and its added words over green
    ([conventions](macos-conventions.md#a-diff-by-words)). Each side is a text view: a drag
    selects characters, from part of a line to many lines, a double click a word, of the side it
    starts in in the split layout, tinted as the platform tints a selection. Edit › Find opens the
    platform's find bar over the side that has the focus, whose match is a selection
    ([conventions](macos-conventions.md#finding-in-a-view-of-text))
  - Actions: `diff.text.select`, `diff.text.contextMenu`
- `DiffGutterContextMenu`
  - Kind: menu
  - Notes: *Discard Line…* / *Discard 3 Lines…*, which `DiffGutterMenuModel.discardLines`
    counts, null for rows without a changed line, and *Discard Hunk…*
    (`GD_TEXT_discard_hunk_ellipsis`) ([ADR 0141](../adr/index.md#0141)).
    The changed lines of the rows, or the hunk of the first row, are taken back out of the working
    tree; all the changed lines of a file discard the file
    ([ADR 0113](../adr/index.md#0113)).
    Over the diff of a commit's file in the history, `commitDiff.gutter.contextMenu` opens it
    with the commit in its params: it discards nothing, `discardLines` is null, and it copies the
    commit's sha and tag
    ([ADR 0166](../adr/index.md#0166)),
    while the diff shown is of a file of one commit; over the diff of several commits' file it is
    not offered
    ([ADR 0190](../adr/index.md#0190))
  - Actions: `diff.line.discard`, `diff.hunk.discard`, `commit.copySha`, `commit.copyTag`
- `DiffTextContextMenu`
  - Kind: menu
  - Notes: *Copy*, dimmed while no text is selected, and *Select All*, the platform's words, of
    the side the menu was opened on (its params); *Expand Whole File* while a hunk grows, or
    *Collapse Expanded Lines* once the file was asked for whole
    ([conventions](macos-conventions.md#selecting-and-copying-a-diffs-text))
  - Actions: `diff.copy`, `diff.text.selectAll`, `diff.expandWholeFile`, `diff.collapseExpanded`
- The diff of a file stored with Git LFS (`DiffArea.lfs`)
  - Kind: placeholder
  - Notes: "This file is stored with Git LFS", over "Size: 4.2 MiB" for a file added or deleted,
    or "Size: 1 KiB → 4.2 MiB" for one changed, in place of the lines of the pointer git holds
- `BinaryOrLargeFilePlaceholder`†
  - Kind: placeholder
  - Notes: "This diff is too large / binary file…", with *Show diff anyway*
  - Actions: `diff.forceShow`

`DiffSettingsPopover`: section *Whitespace* with `HideWhitespaceCheckbox` (help text: "Interacting
with individual lines or hunks will be disabled while hiding whitespace"), and section *Diff display*
with `DiffDisplayRadio` (Unified | Split | Words). The view model lists the layouts, each with whether it is
selected, and whether white space is hidden. Turned on or off, white space hidden reads the diff
shown again, and a file of white space alone says "Only whitespace changes found" in place of its
rows. Actions: `diffSettings.hideWhitespace.toggle`,
`diffSettings.layout.set`, and `dismiss`, which closes it.

**`StashView`**: title "Stashed changes", `DiscardStashButton` (`stash.discard`),
`RestoreStashButton` (`stash.restore`), the help text "**Restore** will move your stashed files to
the Changes list.", `StashFileList` (`stashFile.select`), whose row's menu, `StashFileContextMenu`
(`stashFile.contextMenu`), has Restore File (`stashFile.restore`), which brings that file's change
back and keeps the stash, and a diff. When the stash is gone, for example
dropped in a terminal, the view gives way to `ChangesView`. A restore that conflicts drops the
stash and shows `ChangesView` too, with no dialog: its banner, "1 conflicted file left", opens
the conflicts. So does the restore after a switch or a rewrite that stashed, whose dialogs close;
where the switch or the rewrite failed, the notice over the diff says why ("Couldn't switch
branch: …")
([ADR 0248](../adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md)). The title, the buttons and
the help text are texts of the machine; `StashModel` has the `files` of the stash, each with whether it
is selected, and the `diff` of the one picked, a `DiffArea` as the changes view has.

**Conflicted file in the list**: the row shows red ⚠, and the diff shows the conflict markers
(`<<<<<<< HEAD`, `||||||| base`, `=======`, `>>>>>>> main`).

## 6. History tab

### 6.1 `HistorySidebar`

- `CompareBranchButton`
  - Kind: pull-down button
  - Notes: "Compare" while nothing is compared, "Compare: topic" while the branch `topic` is: the
    model's `compare.title`. Shown while the repository has a branch to compare with. Opens
    `CompareListFoldout`, whose model, `CompareListModel`, has the `branches` the filter keeps of
    the history's `compare.branches`, every branch but the current one, as the branch list has
    them, ranked as the list of repositories ranks them; the branch `compared`; the `filter`'s
    text, kept while the window is open; and `noneFound`, which says "Sorry, I can't find that
    branch" as GitHub Desktop does. Each row shows the commits it has that the current branch
    hasn't and those the current one has that it hasn't, behind first, as GitHub Desktop's row
    does: "2↓ 1↑", the item's `badge`; a branch not counted shows none. After a separator, *End
    Comparison* while a comparison is shown
  - Actions: `compareList.toggle`, `compareList.filter`; a row and *End Comparison* send the
    history's `compare.branch.select` and `compare.clear`, which close the list first
- `CompareTabs`
  - Kind: segmented control
  - Notes: *Behind (n)* / *Ahead (n)*, shown while comparing: `compare.behindLabel`,
    `compare.aheadLabel`; the tab shown is `compare.tab`
  - Actions: `compare.tab.behind`, `compare.tab.ahead`
- `CompareEmptyState`
  - Kind: text
  - Notes: "Your branch is up to date with the compared branch (main)" on the behind tab, "The
    compared branch (main) is up to date with your branch" on the ahead tab: `compare.empty`,
    while the tab lists no commit
- `AuthorFilterBar`
  - Kind: bar over the list, under the search field
  - Notes: While the list holds the commits of one person, `HistoryModel.authorFilter` names who,
    "Commits by Ada Lovelace", beside the button *Show Everyone's Commits*
    (`GD_TEXT_show_everyones_commits`); the count says "2 commits by Ada Lovelace" or "No commits
    by Ada Lovelace" (`commitsLabel`). It holds with the search's text and a file's history. View
    has the same item, dimmed while the list holds everyone's
  - Actions: `history.author.clear`; `history.author` with `AuthorChoice`, the e-mail address,
    from a commit's menu
- `CommitList`
  - Kind: list
  - Notes: Multi-select with ⇧/⌘†. Supports drag and drop for reorder, squash and cherry-pick†.
    While a comparison is shown it lists the commits of its tab, which are selected and show
    their details as those of the history do
    ([ADR 0116](../adr/index.md#0116)).
    While commits are moved by the keyboard, `HistoryModel.moving` holds them, newest first, and
    the place they would go, as a drop into the list has it: just after a commit, over its row,
    or at the newest end; a shell draws it as the line a drag shows. The place starts just over
    the newest commit moved and stays among the loaded commits that can be written again;
    `reorder.up` and `reorder.down` take it a row, and are not offered at an end. A shell binds
    keys to them, and to `reorder.drop` and `reorder.cancel`, while the list has the focus: the
    macOS shell the arrows, Return and Escape. Meanwhile neither `commit.drag` nor
    `commit.contextMenu` is offered. A drop next to a commit moved moves nothing; a move ends
    once the commits loaded change, another branch or working tree opens, or a comparison is
    shown
    ([ADR 0184](../adr/index.md#0184))
  - Actions: `commit.select`, `commit.contextMenu`, `commit.drag`, `reorder.up`, `reorder.down`,
    `reorder.drop`, `reorder.cancel`; and, from the menu bar, the items of a commit's menu for
    the one commit selected, which each is given, offered by its menu's condition, and
    `commit.reorder` for the commits selected, worded by `HistoryModel.reorder` and `deleteTag`;
    none while commits are moved by the keyboard
    ([ADR 0259](../adr/0259-the-menu-bar-acts-on-what-is-selected.md),
    [ADR 0267](../adr/0267-an-action-takes-what-the-app-core-gives-it.md))
- `CommitRow`
  - Kind: row
  - Notes: Summary, `AuthorAvatar`, author name · relative time, `TagBadge` (e.g. `v0.1`),
    `UnpushedIndicator` (↑ pill). A `CommitInfo` says whether it is `selected`, and has the
    author and the time in words as `byline`, "Ada Lovelace · 2026-11-17 14:03": GitDesk's core
    has no clock, so the time is the date, not how long ago
    ([ADR 0097](../adr/index.md#0097)).
    Its `initials` ("AL") are the avatar's
    ([ADR 0105](../adr/index.md#0105)). `merge` says
    the commit has more than one parent, whose mark has the help `GD_TEXT_merge_commit_help`, and
    `rewritable` that a reorder or a squash can write it
    again: a row without it starts no reorder or squash, and takes no squash
    ([ADR 0108](../adr/index.md#0108))
- `CommitGraph`
  - Kind: drawing at the leading side of each `CommitRow`
  - Notes: The graph of the history's branches and merges, as Tower draws it
    ([decisions](../decisions.md), "The graph of the history"). The core lays it out:
    `CommitInfo.graph` is the row's lane of the dot, its colour, and the lines of its upper and
    lower halves, each from a lane to a lane in a colour numbered up to `graph_colors`;
    `HistoryModel.graphLanes` is the width of the column, 0 while no graph is drawn: the graph
    is off, or the list is a search's, a file's history or a comparison. A shell draws the
    numbers in colours of its own
  - Actions: from View in the menu bar, `history.graph.toggle` (Show Commit Graph, checked while
    `HistoryModel.showsGraph`) and `history.order.set` with `CommitOrder` (Sort Commits by Date,
    Sort Commits by Topology, the one of `HistoryModel.order` checked), then
    `history.author.clear` (Show Everyone's Commits)
- `CompareMergeButton`
  - Kind: split button
  - Notes: Footer while comparing: "Create a merge commit ▾", the strategy picked
    (`compare.mergeButton`, `MergeStrategy.text`), and what it does: "This will merge 2 commits
    from feature-x into main" (`compare.mergeStatus`). `compare.merge` is offered while the
    compared branch has commits the current one hasn't; once the merge is done the comparison is
    read again. `MergeStrategyMenu` has a `MergeStrategyModel`: each strategy, and the one picked
  - Actions: `compare.merge`, `mergeStrategyMenu.open`

`CommitContextMenu` (items are enabled according to the commit state), in three groups: from
Amend Commit… to Cherry-pick Commit…, what writes a branch with the commit; from Create Branch
from Commit… to the items that delete tags, what makes a branch or a tag of it; and copying:

| Item                      | Action                | Enabled when               |
| ------------------------- | --------------------- | -------------------------- |
| Amend Commit…             | `commit.amend`        | HEAD commit only           |
| Reset to Commit…          | `commit.reset`        | the commit is not pushed   |
| Check Out Commit          | `commit.checkout`     | not HEAD                   |
| Reorder Commit, Reorder {n} Commits… | `commit.reorder` | no merge from it to HEAD, and no comparison shown |
| Edit Commit Message…      | `commit.editMessage`  | as Reorder Commit, of one commit |
| Revert Changes in Commit  | `commit.revert`       | –                          |
| Cherry-pick Commit…       | `commit.cherryPick`   | –                          |
| Create Branch from Commit… | `commit.createBranch` | –                         |
| Create Tag…               | `commit.createTag`    | –                          |
| Delete tag {name}         | `tag.delete`          | the commit has a local tag |
| Delete Tag {name}, a tag each | `tag.deleteOne` {tag} | the commit has several tags |
| Copy SHA                  | `commit.copySha`      | –                          |
| Copy Tag                  | `commit.copyTag`      | the commit has a tag       |
| Show Commits by {author}  | `history.author` {author} of `HistoryView` | the author is known, and the history lists everyone's commits or another's |

The items are texts of the machine (`GD_TEXT_amend_commit_ellipsis`, …) but those that delete
tags, which name them: `CommitMenuModel.deleteTag`, "Delete Tags v1 and v2", which deletes them
all, and for a commit with several, `deleteTags`, an item per tag ("Delete Tag v1") whose
`tag.deleteOne` carries it
([ADR 0123](../adr/index.md#0123)); and the one
that moves commits, `CommitMenuModel.reorder`, which counts them: the commit of the menu, or the
commits selected where it is one of them and each can be written again. It starts a move in the
history and opens no view
([ADR 0184](../adr/index.md#0184)). The last item, in a group of its own, is
`CommitMenuModel.authorCommits`: its title names the commit's author, "Show Commits by Ada
Lovelace", and it sends the history's `history.author` with `author`, the author's e-mail
address; it is null where the author is not known and while the history lists that person's
commits already.

### 6.2 `CommitDetailsView` (main pane, History tab)

- `CommitSummaryTitle`
  - Kind: heading
  - Notes: Its parts (`summaryParts`) as `CommitDescription` draws them
- `CommitDescription`
  - Kind: text in a box of a few lines that scrolls, whole when expanded
  - Notes: The shell measures it collapsed, at the width it draws it, and reports whether it is
    longer than its box where the model says otherwise
  - Actions: `commitDescription.measured`
- `CommitMessageLink`
  - Kind: link (AXLink), in the summary and the description
  - Notes: A part with an address (`MessagePart.link`), in the link color, underlined, the
    address its tooltip
  - Actions: `commit.link.open`
- `CommitMessageReference`
  - Kind: chip (AXLink), in the summary and the description, drawn as `IssueReference`
  - Notes: A part that refers to an issue, a person, a file or a commit
    (`MessagePart.reference`, `refersTo`), in the font of its text, the summary's larger and
    bolder; its tooltip the part's `help`, the issue's title, the person's address, the commit's
    summary, else the path. Where the view withholds its kind's action, the chip is dimmed, does
    nothing, and has the view's reason as its tooltip. Copied as its words; Tab, ⇧Tab and Return
    as in an issue's text
  - Actions: `commit.link.issue`, `history.author`, `commit.link.path`, `commit.link.commit`
- `ExpandCommitDescriptionButton`
  - Kind: disclosure button
  - Notes: Shown while `CommitDetails.toggle` is there: the description is expanded, or longer
    than its box; its help and label are the toggle's ("Expand", "Expand commit description").
    Other commits selected collapse it
  - Actions: `commitDescription.toggle`
- `CommitAuthorLine`
  - Kind: avatar + name
- `CommitShaLabel` + `CopyShaButton`
  - Kind: text + icon
  - Notes: Short SHA
  - Actions: `commit.copySha`
- `CommitTagLabel`
  - Kind: tag icon + names
- `CommitSignatureLabel`
  - Kind: seal icon, coloured by `SignatureLine.standing`, + text
  - Notes: Shown where the commit is signed: `text` ("Good signature", "Bad signature", "Signed,
    and can't be checked: git has no allowed signers file", …) and `detail`, the signer and the
    key, in secondary text (docs/decisions.md)
- `LinesChangedSummary`
  - Kind: `+3 −0`
- `CommitFileListHeader`
  - Kind: "N changed files"
- `CommittedFileRow`
  - Kind: row
  - Notes: path as its `folder` and `name`, and `FileStatusIcon`
  - Actions: `commitFile.select`, `commitFile.contextMenu`; and, from the menu bar, the items of
    its menu for the file of a commit selected: `file.copyPath`, `file.copyRelativePath`,
    `file.reveal`, `file.openInEditor`, `file.openDefault` and `file.openInDiffTool`
    ([ADR 0259](../adr/0259-the-menu-bar-acts-on-what-is-selected.md))
- `CommitDiff`
  - Kind: diff
  - Notes: Read-only, so no gutter check marks
  - Actions: `diffSettings.open`

`CommittedFileContextMenu`: *Reveal in Finder*, *Open in {Editor}*, *Open with Default Program*,
*Copy File Path*, *Copy Relative File Path*. Its items name no value, so it has no model: the
texts of the machine and the platform's words word it
([ADR 0103](../adr/index.md#0103)).

`HistoryModel` has what the pane shows: `commit`, the `CommitDetails` of the one commit selected
(its sha and its first characters, summary, description and the `toggle` of it, the author's `authorName`,
`authorEmail` and `initials`, the date in the author's time zone, the
tags and the `signature`, which the diff of the one commit without a file reads, as git checks
it, and is null where it is not signed), the `files` of the selected commits with `filesLabel`
("3 changed files"), and the `diff` of the file picked, a `DiffArea` whose case
`noCommitSelected` says "No commit selected", and whose case `loading` says "Loading the
changes…" while the files of the selected commits, or the diff of the file picked, are read
([ADR 0133](../adr/index.md#0133)), as
the changes view's and the stash's do. It also has the current `branch`, the remote's
button and `commitsLabel`, the count of the commits in words, which the macOS shell draws over
the commits after `title`, the name of the branch whose history is listed.

`CompareEmptyView`: illustration with "No commit selected".

### 6.3 `ReflogView`

The area Reflog, the last row of the sidebar (`Area.reflog`) and View › Reflog ⌘5, is
`ReflogView`, with a `ReflogModel`: where HEAD was, as Tower's Reflog shows it
([decisions](../decisions.md)). GitHub Desktop has none. `Op.ShowReflog` shows it as the call is
made and reads the newest 500 entries (`Git.Reflog`); the list says "Loading…" (`count`) until
the first read is in, and a read that fails says so in the notice. View › Show Reflog in Sidebar
(`sidebar.reflog.toggle`), checked while it is shown, hides it (`settings.showReflog`): the
sidebar lists it no more, View › Reflog is dimmed, and `ReflogView` requires `reflogShown`, so a
window on it shows `HistoryView`. View › Show Issues in Sidebar (`sidebar.issues.toggle`) hides
the Issues so, with their count and the group Milestones, and `IssuesView` requires
`issuesShown`, so a window on them shows `ChangesView`; while they are hidden a milestone
(`milestone.select`), Show Milestones in Sidebar and a link of a commit's message to an issue
(`commit.link.issue`) are withheld, and a message links no issue of the area. View › Show
Milestones in Sidebar (`sidebar.milestones.toggle`) hides the group Milestones alone
(`SidebarSection`, `Sidebar.sections`).

- `ReflogRow`
  - Kind: row
  - Notes: The initials of the author of the entry's commit, what moved HEAD there (`subject`,
    as git words it: "commit: Fix the parser", "checkout: moving from main to topic") and the
    commit's tags, over its short sha, summary and when HEAD moved (`byline`). The header counts
    them, "12 entries"
  - Actions: `reflog.entry.select` with the entry's place, `reflog.entry.contextMenu` with its
    commit; the view takes the history's actions of a commit's file and its diff
- The detail: the `CommitDetails` of the entry selected (`commit`), without the toggle of its
  description, and what moved HEAD to it and when (`moved`), over the files of its commit
  (`files`, `filesLabel`) beside the diff of the one selected (`diff`), as the history shows a
  commit's: `reflog.entry.select` is an `Op.LoadDiff` that selects the entry's commit as the
  window's selection, as `commit.select` does, and reads its diff without a file, whose files it
  lists; `commitFile.select` reads a file's, an image in the image viewer, and a merge commit,
  the first commit and a commit git no longer has read and fail as the history's do. A commit
  selected in the history leaves no entry selected. The icon of Reflog over "No entry selected"
  (`placeholder`) while none is.

`ReflogEntryContextMenu`: *Create Branch from Entry…*, which opens `CreateBranchDialog` at the
entry's commit, and *Reset to Entry…*, absent while something waits, which asks in
`ConfirmResetToEntryDialog` ("Reset to Entry", destructive) and resets the current branch to it
as `git reset --keep` does (`Op.ResetToEntry`, `Git.ResetKeep`). The menu of a commit the reflog
no longer lists goes.

## 7. Issues

The issues a repository keeps under `refs/issues/`, as `git issue`
([git-native-issuez](https://github.com/EuroZig/git-native-issuez)) writes them, are the area
Issues, `IssuesView`, with an `IssuesModel`
([ADR 0286](../adr/0286-issues-are-an-area-of-the-window.md)). GitHub Desktop has no such area.
The issues are read as a window opens a working tree, once its changes show, and again by every
refresh, last, so a change `git issue` makes from outside shows in every area; another working
tree forgets them, with the filter and the issue selected, and reads its own. Its row of the
sidebar, the third (`Area.issues`), counts the open issues from the start (`AreaItem.badge`), and
has no count while none were read and in a repository with none. `sidebar.milestones` is the
group Milestones (`GD_TEXT_milestones`) under the areas: the open milestones by their names, each
a `MilestoneItem` with how many of its issues are done, "2/4" (`progress`). A click on the row
Issues sends `area.select` with `issues`, which shows every milestone's issues; one on a
milestone `milestone.select` with its id, which shows its issues alone, titled by its name
(`IssuesModel.title`), the milestone's row selected in place of the area's. Either shows the
issues read at once. A read as the window opens that fails says nothing; where none were read,
the area reads them as it shows: the list says "Loading…" (`rowsLabel`) and has no rows
meanwhile, and a read that fails says so in the notice.

### 7.1 `IssueList`

- `IssueSearchField`
  - Kind: search field
  - Notes: Placeholder `GD_TEXT_search_issues`; its text is `IssuesModel.search`. A row shows an
    issue whose title holds it, whatever the case of its letters, or whose id starts with it,
    with a `#` before it or not
  - Actions: `issues.search`
- `IssueStateControl`
  - Kind: segmented control
  - Notes: Open and Closed (`IssueState.text`), each with its help, "Show the open issues",
    "Show the closed issues" (`IssueState.help`), the one shown `IssuesModel.state`
  - Actions: `issues.state`
- `IssueLabelMenu`
  - Kind: pop-up menu
  - Notes: Titled `GD_TEXT_label`; its first item `GD_TEXT_all_labels`, then the labels the
    issues have (`IssuesModel.labels`), the one the list is filtered by checked. A label is named
    by its place in that list
  - Actions: `issues.label` (with none for every label)
- `IssueRow`
  - Kind: row of an outline
  - Notes: The title, and under it the short id (`shortId`), the labels by their places and
    "Blocked" (`GD_TEXT_blocked`) where an open issue blocks it. A sub-issue's row is under its
    parent's (`parent`, `depth`) where the filter shows the parent, and at the top where it
    doesn't. A parent's row (`folder`) opens and closes as a folder of branches does, the shell
    keeping which are open, and says how many of its sub-issues are done, "1/3" (`progress`),
    whichever the filter shows. The rows are in the order `git issue ls` lists the issues,
    newest first, those under a parent too. The header counts them, "3 open issues"
    (`rowsLabel`); with none shown, though the repository has some, the list says why
    (`IssuesModel.empty`): "No open issues", "No closed issues", "No issue matches the filter"
  - Actions: `issue.select`
- `IssuesNotPushed`
  - Kind: text
  - Notes: The line under the list, "3 issues not pushed" (`IssuesModel.notPushed`), as
    `git issue status` counts them against the remote a fetch of the current branch uses: while
    any are not pushed and the repository has a remote
- `IssuesUnmerged`
  - Kind: text
  - Notes: The line under that, "2 issues could not be merged by themselves: resolve them with
    git issue" (`IssuesModel.unmerged`): the issues a merge left with changes in conflict, and
    those of the remote git-native-issuez refused to merge, while there are any. GitDesk
    resolves neither, as ADR 0286 leaves quarantined issues to `git issue`
- `IssuesLayoutControl`
  - Kind: segmented control of the toolbar, and View's items
  - Notes: List and Board (`IssuesLayout.text`), each segment's help its item of View, "Show as
    List", "Show as Board" (`IssuesLayout.item`), which are checked as the issues are laid out
    (`IssuesModel.layout`); while the area Issues is shown. A choice of the window, kept while it
    is open, not saved
  - Actions: `issues.layout`

### 7.1.1 `IssueBoard`

The issues the filter shows, laid out as a board in place of the list: the search, Open and
Closed and the label's pop-up over it in one row, and the header and the status lines as the
list has them. While an issue is selected, its `IssueDetail` stands beside the board; while none
is, the board fills the window beside the sidebar. At the trailing end of the row of the search,
a button of a slider symbol, its help "Edit Columns…" (`GD_TEXT_edit_columns_item`), opens
`EditColumnsDialog` (`issues.columns.open`), as View › Edit Columns… and the context menu of a
column's header do; each is dimmed, with the reason as its help, where `canEditColumns` doesn't
hold: before the issues are read, and where git's config sets `issue.workflowStates`.

- `IssueColumn`
  - Kind: list, of a fixed width, which scrolls its cards; the board scrolls sideways
  - Notes: A workflow state, in their order, then done work (`IssuesModel.columns`), titled by
    its `name` with its `count`. Done work has a checkmark before its name; a state only an issue
    names (`takesCards` false) has no fill and its name in italics. With no card, its `empty`:
    "No issues", "Done work is hidden", "Open work is hidden"
- `IssueCard`
  - Kind: selectable card
  - Notes: The title on two lines at most, the short id and the forge ids, how many sub-issues
    are done (`progress`), the labels and "Blocked" as a row has them, the people it is assigned
    to ("@ada"); the one `selected` drawn as a selected row. The arrow keys move the selection
    within a column and to the next column with cards. Dragged to a place in its column or in
    another, a line shows where it lands, and none where it can't (its own place, `takesCards`
    false from another column, done work for `staysOpen`, a state for `staysDone`). Its context
    menu and the menu bar's Issue have Move to, with the columns, its own checked and those it
    can't go to dimmed, and Move Up and Move Down (⌥⌘↑, ⌥⌘↓ in the menu bar), "Move to", "Move
    Up", "Move Down"; a card moved to another column lands last
  - Actions: `issue.select`; `issue.move` where it is dropped or moved from a menu

### 7.2 `IssueDetail`

- `IssueTitle`
  - Kind: heading
- `IssueStateLine`
  - Kind: text
  - Notes: The short id, Open or Closed, the workflow state ("in-progress"; none for an issue
    that is done), the author and when the issue was written, as a commit's row says it: "3
    hours ago", and from seven days on the date in the author's time zone
- `IssueFields`
  - Kind: form of labels and values
  - Notes: Labels, Milestone, Parent, Blocked by and Blocks (`GD_TEXT_labels`,
    `GD_TEXT_milestone`, `GD_TEXT_parent_issue`, `GD_TEXT_blocked_by`, `GD_TEXT_blocks`). An
    issue named there is an `IssueLink`, whose click selects it, the filter showing it or not.
    Labels, Milestone, Parent and Blocked by are changed there, each written as it is picked:
    the labels of `IssuesModel.labels` by their places and new ones by their names
    (`issue.labels`), which gives and takes away only what changed, so a label another gave
    meanwhile stays; an open milestone of `IssueDetails.milestones`, or none, not even the
    parent's (`issue.milestone`); a parent of `parentPicker`, none under the issue and, for an
    open one, none that is done or under one that is, or none (`issue.parent`); and the blockers
    of `blockerPicker`, none the issue blocks itself or through others (`issue.blockedBy`), given
    and taken away as the labels are. The parent and the blockers are found by typing some
    characters of a title or of a short id in the search field of each (`IssueForm`'s
    `parentSearch` and `blockedBySearch`, placeholder "Search by title or ID"), an
    `IssuePicker`: the issues the field can take that match, the closest first, as
    `IssuePicker.matches` ranks them, those the issue has checked, None first in Parent's while
    nothing is typed, and "No issue matches" while none does. Another issue selected empties
    both. What the issues read hold none of, or no change, writes nothing and says nothing
  - Actions: `issue.select`, `issue.labels`, `issue.milestone`, `issue.parent`, `issue.blockedBy`
- `IssueTitle` and `IssueDescription` edited
  - Kind: text field, text view
  - Notes: `issue.text.edit` with `title` or `description` begins an edit in place: the form
    `IssueForm` holds the text as it is (`IssueDetails.editingTitle`, `editingDescription`),
    `issue.text.save` writes what it holds, and `issue.text.cancel` ends the edit unwritten.
    The title is needed and one line, which its field says, and a save of one that is not
    writes nothing; another issue selected ends an edit. A description another edited since the
    edit began is not written over: the save fails ("The description changed since you began
    editing it…", in `ErrorDialog` and in `IssueDetails.descriptionChanged` over the field), the
    detail shows the description as it is now and the field keeps the text typed, and a save
    after that writes it over what is shown. A change of the labels, the milestone, the parent,
    the blockers or the state applies as it is
  - Actions: `issue.text.edit`, `issue.text.save`, `issue.text.cancel`
- `IssueDescription`, `IssueComment`
  - Kind: text
  - Notes: As they were written, Markdown shown as text; the comments oldest first, each with
    its author and when it was written, worded as the issue's is. A table of the text is a grid in
    it (`IssueTable`), and a reference of it a chip (`IssueReference`)
- `IssueReference`
  - Kind: chip (AXLink), in the text and in a table's cells
  - Notes: A run of the document read that names an issue, a person, a file or a commit the core
    knows (`Run.reference`, `Run.refersTo`): its words on a rounded fill after its kind's symbol,
    in the link color, what it refers to its tooltip, its kind (`GD_TEXT_reference_issue`,
    `_person`, `_path`, `_commit`) its accessibility label and its words its value. A click, or
    Return once Tab selected it, sends its kind's action with `refersTo`; where the view withholds
    it, the chip is dimmed, does nothing, and has the view's reason as its tooltip. Copied as its
    words; the editor shows the words as text
  - Actions: `issue.select`, `history.author`, `issue.path.show`, `issue.commit.select`
- `IssueTable`
  - Kind: table (AXTable of rows and cells), in the text
  - Notes: The cells of a table of the document
    ([ADR 0304](../adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md)), its header
    row the column headers, each cell's text with its runs and links; a link of a cell is counted
    among the text's links in the order of the blocks and sends `issue.link.open` as the text's do.
    Where the text is edited, its cells are edited in place, and Format › Table and a cell's
    context menu insert a table, add and delete its rows and columns and align a column; each
    edit is sent with the document, the cells its blocks
  - Actions: `issue.link.open`
- `IssueCommentField`, `IssueCommentButton`, `IssueStateButton`
  - Kind: text view, push buttons
  - Notes: The field "Add a comment" is the form `IssueForm`'s `comment` (its placeholder
    `GD_IssueForm_placeholder`); *Comment* (`GD_TEXT_comment`) writes it, offered while it holds
    more than white space, and empties it once written; another issue selected empties it too.
    *Close Issue* (`GD_TEXT_close_issue`) on an open issue, *Reopen Issue*
    (`GD_TEXT_reopen_issue`) on a closed one: Close is withheld while a sub-issue, or one under
    it, is open ("A sub-issue is open: close the sub-issues first"), and Reopen while its parent,
    or one above it, is closed ("Its parent is closed: reopen the parent first"), as
    git-native-issuez refuses them (`canCloseIssue`, `canReopenIssue`)
  - Actions: `issue.comment`, `issue.close`, `issue.reopen`

`IssuesModel.issue` is the `IssueDetails` of the issue selected. While none is, the detail says
`placeholder`: "No issues yet" (`GD_TEXT_no_issues_yet`) in a repository with none, else "No
issue selected" (`GD_TEXT_no_issue_selected`). New Issue (`GD_TEXT_new_issue`) in the toolbar
while the area is shown, and the button of "No issues yet", send `issue.new.open`, which opens the
sheet `NewIssueDialog` (8.6); the issue it writes is selected once the issues are read again.
Each change of the detail is written by git's identity, and the issues are read again after it,
whether it failed or not, so the list, the counts and the milestones' progress follow; a
failure shows in `ErrorDialog`.

Sync Issues (`GD_TEXT_sync_issues`) in the toolbar while the area is shown sends `issues.sync`:
it merges the issues of the remote a fetch of the current branch uses and pushes them, as
`git issue sync` does, then reads the issues again, whether it failed or not. It is offered with
a remote, while no call of the remote runs (`canSyncIssues`: "The repository has no remote to
sync the issues with", "Wait for the operation with the remote to finish"), and keeps the
remote's actions busy as a fetch does. Its progress says where it is ("Fetching issues",
"Merging issues", "Pushing issues"), it is cancelled as a fetch is, git asks through the dialogs
a push asks with, and a failure shows in `ErrorDialog` in a fetch's words: "Syncing the issues
with the remote origin failed. Git said: …".

Fetch, Pull, Push, Force Push and Publish Branch sync the issues too, after the command went
through, with the remote it used, and the busy entry says "Syncing the issues…" meanwhile; so
does the fetch GitDesk starts by itself, whose sync asks nothing, as its fetch asks nothing. A
call whose window closes or whose app quits syncs nothing. Where the sync fails, the fetch, the
pull or the push is done, no dialog opens, and each main view's notice says "The issues were not
synced: Syncing the issues with the remote origin failed. Git said: …"; the line of what is not
pushed stays. Behind the background's fetch, a sync that fails with the remote as the last one
did says nothing new, as that fetch does.

The macOS shell draws the row Issues with an icon of its own, a circle with a dot, and each
milestone's row with a signpost and its `progress` as its badge, the one the model selects
selected in place of the row Issues. Over the list, the search field, then Open and Closed as a
segmented control and the labels as a pop-up button whose first item is "All Labels"; the
header names the list (`title`) and counts it (`rowsLabel`), and `empty` stands under it in
secondary text. A row is two lines: the title, and the short id, the labels on gray capsules
and "Blocked" on an orange one; a parent's row has its triangle and `progress` at its trailing
end, starts closed, and opens where it holds the issue selected. The detail is a page that
scrolls: the title, the line of the short id, Open or Closed on a green or purple capsule, the
workflow state, the author and the date, the fields in a grid of labels and values, Blocks left
out where it names none, each issue named a line of its mark of Open or Closed, its short id and
its title as a link, and each field but Blocks ending in a small pull-down button of its picks,
those in effect checked, None first for Milestone and Parent; then the description under its
heading, and the comments, each under its author and date, apart by separators, and the comment
field with Close Issue or Reopen Issue and Comment under it; the placeholder in the middle of the
pane while no issue is selected, with *New Issue…* under "No issues yet"
([conventions](macos-conventions.md#a-detail-of-labelled-fields)). The title and the description
each have Edit beside them, which turns them into a field with Cancel and Save
([conventions](macos-conventions.md#a-text-edited-in-place)). The toolbar's New Issue is a symbol,
and Repository › New Issue… is ⌘I. Sync Issues follows it in the toolbar, two arrows in a
circle, a spinner in its place while the sync runs, and Repository › Sync Issues, ⌘R. Edit › Find
› Search Issues, ⌥⌘F, takes the focus to the search field over the list
([conventions](macos-conventions.md#keyboard-shortcuts)).
Under the list, after a rule, the lines of what is not pushed, after an upload's symbol, and of
what could not be merged, after a yellow warning symbol, in small secondary text
([conventions](macos-conventions.md#a-status-line-under-a-list)).

## 8. Dialogs

Every dialog has a title bar with a close ✕ (`dialog.cancel`), a body, and a footer with Cancel
(`dialog.cancel`) and a primary button (`dialog.submit`, which carries nothing). The primary
button is disabled until the form is valid. A dialog whose primary button carries a choice has
an action of its own for it, named below. Below, only the fields and any extra actions are listed.
A dialog with nothing to cancel, `ConflictsDialog`, `ReleaseNotesDialog` and
`ThirdPartyNoticesDialog`, words its `dialog.cancel` *Close* (`GD_TEXT_close`); the placeholder of a view a
shell doesn't draw says *This view is not built yet.* (`GD_TEXT_view_not_built`) and closes with *Close*
([ADR 0189](../adr/index.md#0189)).

The core gives each dialog its words in a model of its kind
([ADR 0075](../adr/index.md#0075)). A dialog with a
form has a `FormDialogModel`: the title, the text of the primary button and an explanation
beside the fields ("Your new branch will be based on your currently checked out branch (main), and
stacked on it.",
"main is on the remote. Renaming it here doesn't rename the branch on the remote."). `MergeDialog`,
`RebaseDialog` and `CherryPickDialog` have a `BranchPickModel`: the title and the primary button
with what they name, the branches to pick from (all but the current one), and a status line once
a branch is picked, with the commits the status counted, as GitHub Desktop's dialogs word it:
"This will merge 2 commits from feature-x into main", "This will fast-forward main by 3 commits
to match feature-x", "main is already up to date with feature-x"; without counts, what it does
alone ("This will merge feature-x into main"). Where the counts say the branch picked brings no
commit, the merge and the rebase dialogs' forms are not valid, with nothing said of an error but
the status line, so their primary button is off, as GitHub Desktop's is. The label of a field is declared by
the form's fields type ([ADR 0076](../adr/index.md#0076)):
`gd_CloneRepositoryDialog_label(GD_CloneRepositoryDialog_source)` is "URL". A confirmation has
the model section 8.4 names.

### 8.1 Repository

- `CreateRepositoryDialog`
  - Title: Create a New Repository
  - Fields / widgets: Name, Local Path + *Choose…* (`path.choose`), Description, ☐ Initialize this
    repository with a README, Git Ignore (popup of `GitIgnore`), License (popup of `License`),
    Year of the License, preview line "The repository will be created at {path}"
  - Primary: Create Repository
  - Params: `name` and `path`, each optional, which fill the fields of their names: where it
    takes the place of the dialog that adds one, the path typed there
    ([ADR 0267](../adr/0267-an-action-takes-what-the-app-core-gives-it.md))
  - The templates are the core's: a few `.gitignore` files and six licenses, each case worded
    by its `text`. MIT, ISC and BSD 2-Clause name the year of the form, which the core can't read
    off a clock ("Enter the year the license names" while one is picked without one), and the
    author of git's identity; Apache-2.0, GPL-3.0 and MPL-2.0 are their official texts and name
    no one. The first commit takes the README, `.gitignore` and `LICENSE` written
    ([ADR 0120](../adr/index.md#0120),
    [ADR 0163](../adr/index.md#0163))
  - Year of the License is shown only while the license picked names a year, as
    `FormDialogModel.licenseNamesYear` says; hidden, it keeps what was typed
    ([ADR 0193](../adr/index.md#0193))
  - *Open Repository* beside Cancel while the folder it names holds a repository GitDesk knows
    (section 8.7)
- `AddLocalRepositoryDialog`
  - Title: Add Local Repository
  - Fields / widgets: Local Path + *Choose…*, plus an inline warning when the folder is not a repo
    ("…create a repository here instead?")†
  - Primary: Add Repository; Open Repository, with the hint "GitDesk has this repository
    already", while the path is one of the list, which Add only opens
- `CloneRepositoryDialog`
  - Title: Clone a Repository
  - Fields / widgets: URL, Local Path + *Choose…*
  - Primary: Clone
- `CloneProgressView`†
  - Fields / widgets: Progress bar while cloning
- `RepositorySettingsDialog`
  - Title: Repository Settings
  - Fields / widgets: Side tabs: *Remote* (Primary Remote Repository (origin) URL), *Ignored Files*
    (`.gitignore` editor), *Git Config* (◉ Use my global Git config / ○ Use a local Git config,
    Name, Email, Sign commits, Sign tags and Signing key, a choice of
    `FormDialogModel.signingKeys` as the settings' pane Git words it, and Allowed signers file, a
    path with Choose…, as the pane words it; `GitConfigScope.text`;
    they are read-only while the global config is picked, and show its values, as
    `FormDialogModel.identityEditable` says:
    [ADR 0143](../adr/index.md#0143); docs/decisions.md).
    A repository without a remote gets one here: the remote
    button and Push open this dialog
  - Primary: Save; "Save and Publish Branch" where it was opened to give the repository a remote
  - Opens with what the repository has, which `Op.LoadRepositorySettings` reads first, after the
    keys that sign (`Git.SigningKeys`): the URL of `origin`, `.gitignore`, and the repository's own
    name and email and signing; a local config is picked where it has either. A save writes what
    changed: the signing (`Git.SetLocalSigning`) only where it differs from what the dialog opened
    with, the global config's where the repository has none, and the name and email not where the
    local config was picked for the signing alone;
    an emptied URL removes `origin`, which the field's hint says ("Saving removes the remote
    origin"). Opened by the remote's button or Push without a remote (param `publishBranch`, which
    the case of their route for a repository without a remote sets), it
    says why ("This repository has no remote. Enter the URL of one, and main is published to it
    once you save.") and publishes the branch in the same call
    ([ADR 0121](../adr/index.md#0121))
- `RemoveRepositoryDialog`
  - Title: Remove Repository
  - Fields / widgets: Warning text, path, ☐ Also move this repository to the Trash (the Recycle
    Bin on Windows), ☐ Do not show this message again
  - Primary: Remove (secondary style; Cancel is the default), `repository.remove.submit` with
    the choice
  - Model: `ConfirmModel`, whose message names the repository and its path, and whose
    `moveToTrash` words the box that moves the folder, with the name of the trash of the
    platform the core is built for
    ([ADR 0256](../adr/0256-the-core-words-the-remove-dialogs-box.md)); the shell moves the
    folder (`Folder.Trash`), and a folder it can't move keeps the repository
    ([ADR 0122](../adr/index.md#0122)).
    It removes the repository open (`repository.remove.open`)
- `RemoveMissingRepositoryDialog`
  - Title: Repository Not Found
  - Fields / widgets: a message that names the repository and its folder: "other can't be
    opened: its folder /r/other is not there any more, or holds no repository. Do you want to
    remove it from GitDesk?"
  - Primary: Remove (the default; nothing on the disk goes), `dialog.submit`, which runs
    `Op.RemoveRepository` for the repository of its param; Cancel keeps it
  - Opened where `Op.SwitchRepository`, a row of the list picked, fails with
    `Repository.Missing`, by a quiet error route: it shows no error box. Model: `ConfirmModel`,
    with no setting
    ([ADR 0223](../adr/index.md#0223))
- `AddWorktreeDialog`
  - Title: Add Worktree
  - Fields / widgets: Worktree Name, Local Path + *Choose…*, Branch Name (combo of the branches no
    worktree has checked out, `FormDialogModel.branches`; one a worktree has is refused: "Checked
    out in /r/demo-review")
  - Primary: Create Worktree

### 8.2 Branch, merge and rebase

- `CreateBranchDialog`
  - Title: Create a Branch
  - Fields / widgets: Name. Live sanitizing warning "⚠ Will be created as feature-x". Help text
    "Your new branch will be based on your currently checked out branch (main), and stacked on it.
    main is the *default
    branch*…". When opened from a commit, the help text names the commit instead
  - Primary: Create Branch
- `GitFlowSetupDialog`, of Branch › Git-Flow › Set Up Git-Flow… (`gitflow.setup.open`) and Edit
  Git-Flow… (`gitflow.edit.open`)
  - Title: Set Up Git-Flow, or Edit Git-Flow where the repository is set up
  - Fields / widgets: Production Branch, Development Branch; Feature, Bugfix, Release, Hotfix and
    Version Tag Prefix, opened with git-flow's defaults or the setup the repository keeps. Help
    text: where it is kept, and that the development branch is made where it is missing
  - Primary: Set Up, or Save
  ([ADR 0300](../adr/0300-branches-follow-a-workflow.md))
- `GitFlowStartDialog`, of Branch › Git-Flow › Start Feature… and the others
  (`gitflow.start.open` with the kind)
  - Title: Start Feature
  - Fields / widgets: Name, after the kind's prefix as text, "feature/" (`namePrefix`); a name
    taken is refused. Help text "feature/login will be made from develop, stacked on it, and checked
    out."
  - Primary: Start Feature, then the checkout as after New Branch…
- `GitFlowFinishDialog`, of Branch › Git-Flow › Finish Feature “login”… and of a branch's menu
  (`gitflow.finish.open`), for a branch of a kind
  - Title: Finish Feature “login”, Finish Release “1.4”
  - Message: "Merges feature/login into develop and deletes it.", without "and deletes it" while
    the box is off; for a release or a hotfix "Merges release/1.4 into main and tags it, merges
    the tag into develop, and deletes the branch."
  - Fields / widgets: for a release or a hotfix, Tag Name (the version tag's prefix and the
    version, "v1.4"; required; a tag of that name already there is kept, as its hint says) and Tag
    Message, several lines; ☑ Delete the branch
  - Primary: Finish Feature, Finish Release; a conflict shows the conflicts dialog, and Finish
    again, once the merge is committed, goes on past the steps done: the merges, the tag
- `SwitchBranchDialog`
  - Title: Switch Branch
  - Fields / widgets: "You have changes on this branch. What would you like to do with them?" ◉
    *Leave my changes on {current}* (stash) / ○ *Bring my changes to {target}*
  - Primary: Switch Branch, `branch.switch.submit` with the choice
  - Model: `SwitchBranchModel`, a `confirmation` and `changes`, a choice per case of
    `LeaveOrBring` with the branch it names, the first chosen when the dialog opens.
    `LeaveOrBring.text` is a choice without its branch
- `RenameBranchDialog`
  - Title: Rename Branch
  - Fields / widgets: Warning when the branch tracks a remote, Name
  - Primary: Rename {branch}
- `DeleteBranchDialog`
  - Title: Delete Branch
  - Fields / widgets: "This action cannot be undone." ☐ Yes, delete this branch on the remote (when
    it exists there)
  - Primary: Delete (secondary; Cancel is the default), `branch.delete.submit` with the choice
  - Model: `DeleteBranchModel`, a `confirmation`, the text of the box, and
    `remoteBranchExists`, without which the box is not shown
- `MergeDialog`
  - Title: Merge into {current}
  - Fields / widgets: `BranchPickerList` with filter, a status line ("⚠ There will be 1 conflicted
    file when merging main into feature-x", "This will merge N commits", "already up to date"), and
    a split button with `MergeStrategyMenu`
  - Primary: Create a merge commit / Squash and merge / Rebase; off where the branch picked is
    "already up to date"
- `MergeStrategyMenu`
  - Fields / widgets: ✓ *Create a merge commit* – "The commits of feature-x are added to main
    with a merge commit" · *Squash and merge* – "The commits of feature-x are combined into one
    commit on main" · *Rebase* – "The commits of main are applied again on top of feature-x":
    each `MergeStrategyItem.description`
    ([ADR 0142](../adr/index.md#0142)) →
    `merge.strategy.select`
- `RebaseDialog`†
  - Title: Rebase {current}
  - Fields / widgets: Branch picker. Status "This will update {current} by applying its N commits on
    top of {base}", "This will fast-forward {current} by N commits to match {base}" where it has
    none of its own, "{current} is already up to date with {base}" where the base has none
  - Primary: Start Rebase; off where the base has no commit of its own
- `ConfirmRebaseForcePushDialog`†
  - Title: Rebase Will Require Force Push / Reorder Will Require Force Push / Squash Will Require
    Force Push / Edit Will Require Force Push
  - Primary: Begin Rebase / Begin Reorder / Begin Squash / Begin Edit
  - Fields / widgets: the box "Do not show this message again", which, ticked, turns Settings ›
    Prompts › Force pushing off as the warning is confirmed, before the question to stash
  - Opened where the upstream of the current branch holds a commit the rewrite writes again, or
    it can't be told, and Settings › Prompts › Force pushing is on: by the rebase dialog's
    submit, the comparison's button with the strategy *Rebase*, a drop into the list, by a drag
    or by the keyboard, the squash dialog's submit, and the submit of `EditCommitMessageDialog`,
    each before the question to stash.
    Cancelling goes back to what opened it; a move by the keyboard goes on
- `StashBeforeRebaseDialog`
  - Opened by a rebase over changes of the working tree, from `RebaseDialog` or from the
    comparison's button with the strategy *Rebase*, by a reorder or a squash over changes, by a
    drag or by the keyboard, each after `ConfirmRebaseForcePushDialog` where it opens, whose place
    it takes
    ([ADR 0210](../adr/index.md#0210)), by a pull that rebases over changes, from the menu or
    the remote's button, and by a pull that merges, once it fetched, where changes are in the way
    of its merge, over whatever the window shows
  - Title: Stash Changes and Rebase / Stash Changes and Reorder / Stash Changes and Squash /
    Stash Changes and Edit Message / Stash Changes and Pull
  - Fields / widgets: "Your changes are stashed on {current} before the rebase, and restored after
    it. If the rebase stops at a conflict, they stay stashed: restore them from the stashed changes
    once it is done." For a pull that merges, first "The pull would overwrite your changes to
    {files}. ", up to three files named, else two and "{N} other files". No box "Do not show this
    message again"
  - Primary: as the title. Cancel goes back to what asked: the rebase dialog, the squash dialog,
    or the history with the commits where they were and a move by the keyboard ended
- `ConflictsDialog`
  - Title: Resolve conflicts before {Merge / Rebase / Cherry-pick / Revert / Applying Patches}
  - Fields / widgets: Banner "✓ All conflicted files have been resolved" when done, "N conflicted
    file(s)", which counts the conflicted files alone, a `ConflictedFileRow` for each conflicted
    file, with a split button *Open in {Editor}* ▾ `ConflictedFileMenu`, and under them a
    `ResolvedFileRow` for each file resolved: path, a green ✓ "Resolved" and an *Undo* button
    (`conflict.undo`), which makes the file conflicted again and moves it back up; a file resolved
    outside GitDesk is listed too
    ([ADR 0173](../adr/index.md#0173)).
    Footer note "Resolve the files with your tool of choice, or close this dialog to resolve them
    later." while a file is conflicted. Where no file was conflicted, at an `edit` step of a rebase
    and at a pick of a cherry-pick that brings nothing, the dialog has neither the summary nor the
    note, and its title stays "Resolve conflicts before Rebase" or "… before Cherry-pick"
    ([ADR 0188](../adr/index.md#0188)).
  - Primary: Continue Merge (enabled when 0 conflicts), plus *Abort Merge*
  - The same for a revert, and for a `git am` that stopped (`am`), whose sides are the current
    branch and "the patch". For the conflicts a command left that is over, such as a stash pop
    (`conflictsLeft`), there is nothing to continue or abort: resolving the last file ends them,
    with no row of a file resolved, and the dialog has neither button, as GitHub Desktop offers
    neither for them
    ([ADR 0071](../adr/index.md#0071),
    [ADR 0248](../adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md)). A rebase stopped at
    an `edit` step is continued only once the working tree has no change
    ([ADR 0168](../adr/index.md#0168)).
    While continuing is not offered, the button's help is the reason the event withholds it
    for, in the app core's words: "Commit or discard your changes to continue the rebase",
    "Resolve 2 conflicted files first", "Nothing waits to be continued"
    ([ADR 0178](../adr/index.md#0178))
  - A `git am` stopped at a patch that is not applied, one that didn't apply or whose conflicts
    were all resolved to the branch's side: title "Patch Not Applied", the summary "None of the
    changes of “Change a on topic” are in main: they don't apply to its files, or each conflict
    was resolved to main's side." ("of the current patch" where its subject can't be read), no
    rows, *Skip Patch* (`operation.skip`) in place of continuing, which is withheld with "None of
    the patch's changes are applied: skip it instead", and *Abort Applying Patches*
    ([ADR 0177](../adr/index.md#0177))
  - A rebase that applies patches stopped there, at a commit of the branch: title "Commit not
    applied", the summary "None of the changes of “Make a executable” are in the base: they don't
    apply to its files, or each conflict was resolved to the base's side." ("of the current
    commit" without a subject), *Skip Commit*, continuing withheld with "None of the commit's
    changes are applied: skip it instead", and *Abort Rebase*
    ([ADR 0181](../adr/index.md#0181))
  - After *Skip* or *Continue*, the dialog stays where the next step stops with a file conflicted
    or a patch not applied, and shows that stop, with no failure: the skip or the continue did what
    it was asked. Where nothing is left to resolve or skip, it closes (`Stopped.Route`,
    [ADR 0187](../adr/index.md#0187))
  - Each row says what each side did to the file, "Modified on main, deleted on the merged
    branch", and words the choice of a side by it: "Use the modified file from {side}", "Use the
    added file from {side}", "Delete the file, as {side} did". A side is named by the operation,
    by a branch where GitHub Desktop names one: the current branch and the one local branch at
    the commit merged, else "the merged branch", for a merge; "the base" and the branch rebased,
    else "the commit applied", for a rebase; the current branch and "the picked commit", "the
    revert", "the patch", or "the incoming changes" for `conflictsLeft`. No side is named
    `HEAD`. Where both sides deleted the file, the row offers one choice, "Delete the file"
    ([ADR 0167](../adr/index.md#0167),
    [ADR 0246](../adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md))
  - Model: `ConflictsModel`, the operation and the conflicted files, and the words that name
    them: `title`, `summary` ("1 conflicted file"), null where no file was conflicted and no
    patch is not applied, `elsewhere`, the footer note, null where no file is conflicted,
    `abortButton`, which is null where nothing waits to be aborted, `continueButton`, which is
    null where nothing waits to be continued. A row
    (`ConflictedFile`) has `conflict`, what each side did, and
    `useHead` and `useIncoming`, the words of its choices, of what HEAD holds (git's ours) and
    of what the operation brings in (git's theirs); `useIncoming` is null where both sides
    deleted the file and `useHead` is the one choice. `resolved` are the rows of the files
    resolved (`ResolvedFile`), each with its path, folder and name and `resolution`, "Resolved".
    *Undo* and *Open in Command Line…* are texts of the machine
- `ConflictedFileMenu`
  - Fields / widgets: *Open with Default Program*, *Reveal in Finder*, and the row's choices of a
    side
- `ConfirmAbortMergeDialog`†
  - Title: Abort Merge
  - Primary: Abort Merge

### 8.3 Commits and tags

- `CreateTagDialog`
  - Title: Create a Tag
  - Fields / widgets: Name (validated)
  - Primary: Create Tag
- `CherryPickDialog`
  - Title: Cherry-pick N Commit(s) to a Branch
  - Fields / widgets: `BranchPickerList` with filter and *New Branch* button (create the target
    branch)
  - Primary: Cherry-pick N Commit(s)
- `SquashDialog`
  - Opened by commits dragged onto a commit of the history (params: the commits and the drop),
    before anything is squashed, as GitHub Desktop's `CommitMessageDialog`
  - Title: Squash N Commits, the commit dropped on counted
  - Fields / widgets: Summary (required; a hint past 50 characters, as the commit form's) and
    Description, of several lines. They open with GitHub Desktop's message: the summary of the
    commit dropped on; its description, then the summary and the description of each commit
    dropped, newest first, a blank line between, and the `Co-authored-by` lines of all of them,
    each co-author once, at the end
  - Primary: Squash N Commits, which goes on to `StashBeforeRebaseDialog` over changes of the
    working tree, over this dialog, whose Cancel goes back to it; Cancel squashes nothing
- `EditCommitMessageDialog`
  - Opened by Edit Commit Message… of a commit's menu or the Commit menu (params: the commit)
  - Title: Edit Commit Message
  - Fields / widgets: Summary (required; a hint past 50 characters, as the commit form's) and
    Description, of several lines, which open with the commit's message; under them "{commit}
    and the commits after it are written again with the new message.", or for HEAD "The message
    of {commit}, the last commit, is amended."
  - Primary: Save Message, which goes on to `ConfirmRebaseForcePushDialog` where a remote holds
    a commit written again, and for a commit older than HEAD to `StashBeforeRebaseDialog` over
    changes of the working tree; HEAD's message is amended over them. Cancel writes nothing
- `AmendRequiresForcePushDialog`
  - Title: Amend Will Require Force Push
  - Fields / widgets: Explanation; the box "Do not show this message again", which, ticked,
    turns Settings › Prompts › Force pushing off as it is confirmed
  - Primary: Begin Amend
  - Opened by Amend Commit… where a remote holds HEAD: its upstream, or a remote's branch where
    it has none, and Settings › Prompts › Force pushing is on

### 8.4 Confirmation prompts

These can be turned off in *Settings › Prompts*. Each has ☐ "Do not show this message again". No
button of a destructive one is the default, so Return confirms nothing; Cancel never is.

Every dialog that asks before it acts and whose submit carries no choice the core words, these and
`ConfirmRebaseForcePushDialog`, `StashBeforeRebaseDialog`, `AmendRequiresForcePushDialog`,
`ConfirmAbortOperationDialog`, `PushRejectedDialog` and `RemoveMissingRepositoryDialog`, has the
view model `ConfirmModel`. Its `confirmation` holds the
title, the message, the text of the primary button and `destructive`: whether the primary
button destroys what can't be got back, so that no button is the default. The message names what the dialog
acts on: "Are you sure you want to discard the changes to lines 3–5 of app.js?", "Reset main to
a1 “Initial commit”?", "…delete the tags v1.0 and v1.1?"
([ADR 0075](../adr/index.md#0075)). A confirmation
with a setting key carries the box in `dontShowAgain`: "Do not show this message again", and
whether it is ticked. `prompt.dontShowAgain.toggle` ticks and clears it, and the
confirmation opens with it clear; confirming with it ticked turns the setting off first
(`State.PromptOff`), and *Settings › Prompts* turns it on again. The settings are the core's,
kept with its saved state
([ADR 0119](../adr/index.md#0119)).

- `ConfirmRemoveRepositoryDialog` (= `RemoveRepositoryDialog`)
  - Setting key: `removingRepositories`
  - Primary: Remove
- `ConfirmDiscardChangesDialog`
  - Setting key: `discardingChanges`
  - Primary: Discard Changes
- `ConfirmDiscardStashDialog`†
  - Setting key: `discardingStash`
  - Primary: Discard
- `ConfirmCheckoutCommitDialog`†
  - Setting key: `checkingOutCommit`
  - Primary: Check Out Commit
- `ConfirmForcePushDialog`
  - Setting key: `forcePushing`
  - Primary: Force Push
- `ConfirmUndoCommitDialog`†
  - Setting key: `undoCommit`
  - Primary: Undo
- `ConfirmRemoveWorktreeDialog`†
  - Setting key: `removingWorktrees`
  - Primary: Remove
- `ConfirmCommitFilteredChangesDialog`†
  - Setting key: `committingHiddenChanges`
  - Primary: Commit

Others: `ConfirmDeleteTagDialog`†, `ConfirmResetToCommitDialog`†, `ConfirmDiscardAllChangesDialog`
(Branch › Discard All Changes…), `ConfirmRemoveRemoteDialog` (GitDesk's, which GitHub Desktop
lacks).

### 8.5 `AppSettingsDialog` (⌘,)

The dialog has side tabs; Save writes all of them at once.

- Integrations: External Editor (popup), Shell (popup)
- Git: Sub-tabs *Author* (Name, Email popup, "edit your global Git config file" link), *Default
  branch* (default branch name for new repositories), *Hooks* (☐ Load Git hook environment variables
  from shell)
- Appearance: Theme cards Light / Dark / System. Formatting: Date Format, Time Format, Number
  Format, ☐ Prefer absolute dates over relative. Miscellaneous: Diff Tab Size, ☐ Always show
  worktree list
- Notifications: ☑ Enable notifications, *grant permission* link
- Prompts: Confirmation checkboxes (section 8.4). "If I have changes and I switch branches…" ◉ Ask
  me where I want the changes to go / ○ Always bring my changes to my new branch / ○ Always stash
  and leave my changes on the current branch. Commit Length: ☑ Show commit length warning

GitDesk's settings are a window with a pane each for Integrations, Git, Prompts, Templates and
Repositories, the pane Templates the list of GitDesk's commit templates with + and −, and the
name and the message of the one selected (ADR 0292), the pane Repositories the groups of the
repositories with + and −, the name of the one selected, and each repository with a pop-up of
its group, None or a group, and a row dragged onto a group moves it there (`settings.group.add`,
`.remove`, `.select`, `settings.repository.group`; ADR 0296); the pane
shown picked by `settings.pane.select` with a `SettingsPane` and saved with the settings, so they
open at it, after a restart too; the window is titled by it (`FormDialogModel.panes`, `.pane`,
`.title`). There is no Save and no Cancel: each control applies its field at once with
`settings.apply` and the field (`SettingsField`), a checkbox, a pop-up button and a radio button
as they change, a text field once it is left or Return is pressed, and only a value that is
valid; what is applied waits to be saved and `Op.SaveSettings` writes it, the identity to git's
global config and the settings to the core's saved state (`State.Settings`). A change that fails
to save is the notice of the pane, "Couldn't save the settings: …", and the fields show what was
saved
([ADR 0119](../adr/index.md#0119),
[ADR 0260](../adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md)).
The form, `AppSettingsFields`, holds the editor and the terminal, the Author's name and
email, `defaultBranch` ("Default branch name for new repositories"), a box per setting key of
section 8.4 (labelled by `Prompt.text`), `branchSwitchBehavior` (worded by
`BranchSwitchBehavior.text`), and opens with what the core keeps.
`defaultBranch` opens with the branch `init.defaultBranch` of git's global config names, which
`Git.Identity` reads, else `main`; a name git doesn't take has the hint "Will be saved as …",
an empty one the error "Required", and it is written (`Git.SetGlobalConfig`,
`initDefaultBranch`) only where it changed, as GitHub Desktop does (docs/decisions.md).
`app.settings.open` first runs `Op.ListPrograms`, which reads the diff and merge tools installed
(`Git.CompareTools`, which leaves none where it fails) and asks the shell for the editors and the
terminals installed (`External.Programs`; "Opening the settings…" while it runs), and the dialog
opens once they are read. A read that fails opens it all the same, with no error: each choice
shows "Default", and a program the settings name is listed and chosen without a mark.
Its panes, each named by `SettingsPane.text`:
"Integrations" with "External editor" and "Terminal", each a choice of `FormDialogModel.editors`
or `.terminals`: "Default" first, the system's, then the programs the shell found by their
names, and a program the settings name that the shell didn't find, by the name kept with it and
marked "Not found". A choice of none of them says "GitDesk didn't find this program". An open in
an editor or a terminal, and git's config, open with the program chosen; one that is gone fails
with `Program.Missing`, which says to choose another in the settings
([ADR 0207](../adr/index.md#0207)). It goes on with "Diff tool" and "Merge tool", each a choice of
`FormDialogModel.diffTools` or `.mergeTools` worded the same, "None" first; `Op.OpenInDiffTool`
and `Op.OpenInMergeTool` open a file in the tool chosen (docs/decisions.md).
"Git" with the name, the email, the default branch, "Sign commits" and "Sign tags"
(`signCommits`, `signTags`), "Signing key" (`signingKey`), a choice of
`FormDialogModel.signingKeys`: "None" first, then the keys found, each by its name, marked with
its kind and what tells it from the others ("GPG · 4AEE18F83AFDEB23", "SSH · ~/.ssh/id_ed25519.pub",
"SSH · Agent"), and a key git's config names that none found is, by its id, marked "Not found";
"Allowed signers file" (`allowedSigners`), a path typed or picked with Choose…, an open panel of
files, whose hint says what the file is for, as GitDesk writes none of its lines;
then "Edit Your Global Git Config File…" (`git.config.edit`). The signing is git's global config's,
`commit.gpgSign`, `tag.gpgSign`, `user.signingKey`, `gpg.format` and `gpg.ssh.allowedSignersFile`,
which `Git.Identity` reads and `Git.SetGlobalConfig` writes, None unsetting the key and its kind,
and an empty path the file; `Op.ListPrograms` reads the
keys first (`Git.SigningKeys`: GPG's secret keys that sign, the SSH keys of `~/.ssh/*.pub` and
those the agent alone holds; none where the read fails) (docs/decisions.md). "Prompts" with the boxes, under the label
`GD_TEXT_show_confirmation_before`, and the branch switch. The settings have no pane of
notifications: GitDesk shows no notification, so it asks for no permission to
([ADR 0257](../adr/0257-gitdesk-asks-for-no-permission-to-notify.md)). GitHub Desktop's
other tabs have no pane of GitDesk's yet.
- Advanced: Background updates: ☑ Show status icons in the repository list. Usage: ☑ Help GitHub
  Desktop improve by submitting usage stats. Network and credentials: ☐ Use Git Credential Manager
- Accessibility: ☑ Underline links, ☑ Show check marks in the diff

### 8.6 Other†

`WelcomeConfigureGit` (the onboarding on the first run: the name and email of the Git author, with
*Finish* and *Quit*), `NoRepositoriesView` (blank slate, while no repository is open: Create /
Clone / Add buttons, and *Show Repository List* (`repositoryList.open`) while GitDesk keeps a
repository, [ADR 0191](../adr/index.md#0191)),
`AboutDialog` (the view of the window About: the app's name and version, which its
`AboutModel` carries, and *Release Notes…* and *Third-Party Notices…*, which open
`ReleaseNotesDialog` and `ThirdPartyNoticesDialog` over it, each a `ShippedTextModel` with its
title, the text the app ships and *Close*; the version is the core's, as `build.zig.zon` states
it, and GitDesk checks for no updates,
[ADR 0254](../adr/0254-gitdesk-checks-for-no-updates.md)),
`KeyboardShortcutsDialog` (the view of the window Keyboard Shortcuts, which Help › Show Keyboard
Shortcuts opens (`app.keyboardShortcuts.open`): its `KeyboardShortcutsModel` words the title, and
the shell lists under it the items of its menus that have a key with their keys, which are the
shell's; it offers only its close),
`ErrorDialog` (titled by what failed, "Couldn't Push", which its model, `ErrorModel`, words from
the error the dialog holds, the operation whose call failed; the message, that error's cause; the
window's notice, but where its error says
the same or has the same cause; *Close*; *Open in Terminal…* where a command of
git failed in the working tree open (`failedInGit`) / *Try
Again*), `PushRejectedDialog`
("Newer commits on remote" with *Fetch*, after a push or a publish the remote rejected; for a
publish it offers to rename the branch too
([ADR 0109](../adr/index.md#0109))).

git's questions, which a clone, a fetch, a pull, a push or a deletion on the remote asks while git
waits, over whatever the window shows; only such a call opens them, and *Cancel* gives git up
([ADR 0252](../adr/0252-git-asks-for-credentials-in-a-dialog.md)):
`SignInDialog` ("Sign in to example.com", *Username*, *Password*, *Cancel* and *Sign In*; the
username the URL names is not asked for), `PassphraseDialog` ("Enter the passphrase for the key
~/.ssh/id_ed25519", *Passphrase*, *Cancel* and *Unlock*), `TrustHostDialog` ("Trust
example.com?", the key's type and fingerprint as ssh prints them, *Cancel* and *Trust*) and
`GitQuestionDialog` (any other question, git's words, one field, *Cancel* and *OK*).

`NewIssueDialog` is the sheet New Issue of the area Issues
([ADR 0286](../adr/0286-issues-are-an-area-of-the-window.md)): its `NewIssueModel` words the
title, "New Issue", and the primary button, *Create Issue* (`GD_TEXT_create_issue`), and lists
what its fields pick from: the labels the issues have, by their names (`labels`), the open
milestones (`milestones`, each a `MilestoneOption`), the issues it can be a sub-issue of, the open
ones under none that is done (`parentPicker`), and those that can block it, every one
(`blockerPicker`), each an `IssuePicker` of the issues that match what is typed in its search
field, as the detail's are; `parent` and `blockedBy` name the issues the form holds.
Its form, `NewIssueFields`, has *Title*, which is needed and one line, *Description*, *Labels*,
those the issues have by their places in `labels`, which a read of the issues while the sheet is
open keeps on their labels, *New Labels* by their names, with no comma or line break, *Milestone*
and *Parent* by their ids, empty for none, *Blocked by*, and the text typed to find a parent and a
blocker, `parentSearch` and `blockedBySearch`. *Create Issue* writes it as git's
identity names, then reads the issues again, whether the write failed or not, and selects the
issue made; a failure shows in `ErrorDialog` over the sheet, which keeps what was typed, and where
git names no one it says so in git's words, as a commit's does.

`EditColumnsDialog` is the sheet Edit Columns of the board: its `EditColumnsModel` words the
title, "Edit Columns", and *Save*, and has a row per workflow state of its form's list
(`EditColumnsFields.columns`, each name with the state it was as the sheet opened), the row's
refusal where its name is none of a workflow state's or is named twice, whether − removes
(`removes`, false while one row is left), and the note on the states it removes that open issues
are in (`note`). A name is edited in place, each keystroke sent as an edit of the whole list; +
(`issues.columns.add`, "Add Column") adds "new-state" last, − (`issues.columns.remove`, "Remove
Column") removes the row selected, and a drag, a row's menu (Move Up, Move Down, Remove Column)
and ⌥⌘↑, ⌥⌘↓ move a row (`issues.columns.move`). *Save* writes `.gitissuez` and moves the issues
of a state renamed; *Cancel* writes nothing.

`StartErrorView` is GitDesk's own: when the app's state can't be loaded at start, or the git it
finds is older than 2.38, it shows the error with *Try Again* (`start.retry`) and *Quit*
(`app.quit`)
([ADR 0162](../adr/index.md#0162)).

### 8.7 Dialog-specific actions

These are in addition to `dialog.submit` (or the primary action named in 7.1 and 7.2) and
`dialog.cancel`.

- `AddLocalRepositoryDialog`: `repository.create.open` (from the "create a repository here" hint),
  which opens `CreateRepositoryDialog` in its place with the path as its name and folder
- `CreateRepositoryDialog`: `repository.openKnown`, *Open Repository*, while the folder it names
  holds a repository GitDesk knows, which opens that repository as Add opens one GitDesk knows
  (`Op.AddLocalRepository`): its window comes to the front, else this window opens it
- `CherryPickDialog`: `branch.new.open`, which opens `CreateBranchDialog` over it, whose submit
  makes the branch and picks the commit onto it
- `ConflictsDialog`: `conflict.useHead`, `conflict.useIncoming`, `conflict.undo`,
  `conflict.openInEditor`, `conflict.openDefault`, `conflict.reveal`, `conflict.openCommandLine`,
  `conflict.openInMergeTool` (where `ConflictedFile.openInMergeTool` words it: a merge tool named
  in the settings, and a file both sides have), `operation.abort`, `operation.continue`, `operation.skip`
- `AppSettingsDialog`: `settings.pane.select`, `settings.apply`, `git.config.edit`,
  `settings.template.add`, `settings.template.remove` and `settings.template.select`, in place of
  `dialog.submit` and `dialog.cancel`, which it hasn't: `window.close` closes it (ADR 0260)
- `AboutDialog`†: `about.releaseNotes.open`, `about.notices.open`
- `ErrorDialog`†: `error.openInTerminal`
- `WelcomeConfigureGit`†: `app.quit` in place of `dialog.cancel`

## 9. Banners and in-progress states

- `MergeConflictsBanner`
  - Text: "⚠ Resolve 2 conflicted files to continue the merge", "All conflicts are resolved:
    continue the merge" when none is left, and *View Conflicts…*
    (`GD_TEXT_view_conflicts_ellipsis`), which opens the conflicts dialog. The view model's
    `banner.text` words the text
  - Actions: `conflicts.view`
- `RebaseConflictsBanner`†, `CherryPickConflictsBanner`†
  - Text: Same, for rebase, cherry-pick or revert, and "… to continue applying patches" for a
    `git am`; "1 conflicted file left" for conflicts a command left that is over, such as a
    stash pop; "The rebase stopped so that you can change a commit. Commit or discard your
    changes, then continue." for a rebase stopped at an `edit` step; "The patch “Change a on
    topic” is not applied: skip it, or abort applying patches" for a `git am` stopped at a patch
    that is not applied, "The current patch is not applied: …" where its subject can't be read;
    "The commit “Make a executable” is not applied: skip it, or abort the rebase" for a rebase
    that applies patches stopped there, "The current commit is not applied: …" without a subject
  - Actions: `conflicts.view`
- `SuccessBanner`
  - Text: "✓ Successfully merged **main** into **feature-x**", plus a close ✕. Variants for rebase,
    squash, cherry-pick, revert, reorder
  - Actions: `banner.dismiss`
- `MoveHint`
  - Text: Over the commits of the history while commits are moved by the keyboard: what is
    moved, `HistoryModel.moving.hint`, "Moving: Fix it" or "Moving 3 commits", which names no
    key, with the buttons *Move Here* (`GD_TEXT_move_here`) and *Cancel* (`GD_TEXT_cancel`)
    ([ADR 0184](../adr/index.md#0184))
  - Actions: `reorder.drop`, `reorder.cancel`
- `AmendModeNotice`
  - Text: See section 5.1
  - Actions: `amend.stop`

## 10. Application menu bar (macOS)

- GitHub Desktop: About (`app.about.open`), Settings… ⌘, (`app.settings.open`), Hide / Quit
  (`app.quit`). It has no Install Command Line Tool…: GitDesk ships no command-line tool
  ([ADR 0258](../adr/0258-gitdesk-ships-no-command-line-tool.md))
- File: New Repository… (`repository.create.open`), Add Local Repository…
  (`repository.addLocal.open`), Clone Repository… (`repository.clone.open`); and, GitDesk's own,
  for the changed file or the file of a commit selected, Open File in Editor
  (`file.openInEditor`, `GD_TEXT_open_file_in_editor`), Open File with Default Program
  (`file.openDefault`), Open File in Diff Tool (`file.openInDiffTool`,
  `GD_TEXT_open_file_in_diff_tool`), Reveal File in Finder (`file.reveal`), Copy File Path (`file.copyPath`)
  and Copy Relative File Path (`file.copyRelativePath`)
  ([ADR 0259](../adr/0259-the-menu-bar-acts-on-what-is-selected.md))
- Edit: Standard text editing items (no app-specific actions)
- View: Show Changes ⌘1 and Show History ⌘2 (`area.select` with the area `changes`, `history`),
  Show Repository List (`repositoryList.open`), Show Branches List, Show Worktrees List, Go to
  Summary (`commit.summary.focus`), Show Stashed Changes (`area.select` with the area `stash`),
  Hide / Show Changes Filter (`changesFilter.visibility.toggle`), Toggle Full Screen, Reset Zoom /
  Zoom In / Zoom Out (`view.zoom`), Expand / Contract Active Resizable (`view.resize`), Toggle
  Developer Tools
- Repository: Push ⌘P (`remote.push`), Pull ⇧⌘P (`remote.pull`), Fetch ⇧⌘T (`remote.fetch`), Remove…
  (`repository.remove.open`), Edit Alias… (`repository.alias.edit`), Remove Alias
  (`repository.alias.remove`), Open in Terminal, which has no key, where GitHub Desktop's ⌃\`
  takes Control; Show in Finder ⌘⇧F, Open in {Editor} ⌘⇧A, Open
  With… ⌥⇧⌘A (`repository.openWith`, offered while the shell names `chooseProgram`), New
  Worktree… (`worktree.new.open`), Repository Settings… (`repository.settings.open`)
- Branch: Check Out {branch} ⇧⌘K (`branch.checkoutSelected`, worded by the main views'
  `chrome.checkoutSelected`, "Check Out Branch" while no branch is selected; GitDesk's own,
  [ADR 0215](../adr/index.md#0215)),
  New Branch… (`branch.new.open`), Rename… (`branch.rename.open`), Copy Branch Name
  (`branch.copyName`, the current branch's; GitDesk's own, as a branch's menu has it), Delete…
  (`branch.delete.open`), Discard All Changes… (`changes.discardAll`), Stash All Changes
  (`changes.stashAll`), Stash Checked Files (`changes.stashChecked`, Tower's), Create Patch…
  (`changes.createPatch`) and Apply Patch… (`changes.applyPatch`), as Tower saves and applies a
  patch, Update from {upstream/default} (`branch.updateFromDefault`), Compare to Branch
  (`branch.compare`), Merge into Current Branch… ⌘⇧M (`branch.merge.open`), Squash and Merge into
  Current Branch… (`branch.squashMerge.open`), Rebase Current Branch… (`branch.rebase.open`);
  and, GitDesk's own, for the changed file selected, Discard Changes… (`changes.file.discard`),
  Ignore File (Add to .gitignore) (`changes.file.ignore`) and Ignore All *.txt Files (Add to
  .gitignore) (`changes.file.ignoreExtension`, worded by `ChangesModel.ignoreExtension`,
  `GD_TEXT_ignore_extension_of_selected` while no file with an extension is selected)
- Commit (`GD_TEXT_commit_menu`), GitDesk's own, for the commit the history has selected: Amend
  Commit… (`commit.amend`), Reset to Commit… (`commit.reset`), Check Out Commit
  (`commit.checkout`), Reorder Commit (`commit.reorder`, for the commits selected, worded by
  `HistoryModel.reorder`), Edit Commit Message… (`commit.editMessage`), Revert Changes in Commit
  (`commit.revert`), Cherry-pick Commit…
  (`commit.cherryPick`); Create Branch from Commit… (`commit.createBranch`), Create
  Tag… (`commit.createTag`), Delete Tag (`tag.delete`, worded by `HistoryModel.deleteTag`,
  `GD_TEXT_delete_tag` while the commit selected has none); Copy SHA (`commit.copySha`), Copy Tag
  (`commit.copyTag`) ([ADR 0259](../adr/0259-the-menu-bar-acts-on-what-is-selected.md))
- Issue (`GD_TEXT_issue_menu`), GitDesk's own, for the card the board has selected: Move to
  (`GD_TEXT_move_to`, a submenu of the columns, each `issue.move` last there, dimmed with no
  submenu while no card is selected), Move Up ⌥⌘↑ and Move Down ⌥⌘↓ (`GD_TEXT_move_up`,
  `GD_TEXT_move_down`, `issue.move` within its column, dimmed at its column's ends)
- Window: Standard macOS items
- Help: GitDesk Help (topic `userGuides`), then after a separator Show Keyboard Shortcuts
  (`app.keyboardShortcuts.open`, an action of the app that opens the window Keyboard Shortcuts,
  or brings it to the front) and Report Issue… (`reportIssue`); GitDesk Help and Report Issue…
  → `help.open` (with a `topic`), an action of the app, offered whatever window is in front and
  with none, whose request is the page of the web the core names: the repository,
  `https://github.com/brodo/GitDesk`, and its issues. A page that doesn't open is the app's error,
  in an alert titled "Couldn't Open the Page" whose informative text is the cause, "Couldn't
  open https://github.com/brodo/GitDesk/issues: the system didn't do it.", and whose OK sends
  `app.error.dismiss`. AppKit adds the search of the menus. There is no Contact
  Support and no Show Logs ([decisions](../decisions.md))

The menus Repository and Branch, and the items of each that are the app's, are texts of the
machine: `GD_TEXT_repository_menu`, `GD_TEXT_branch_menu`, `GD_TEXT_push`, `GD_TEXT_pull`,
`GD_TEXT_fetch`, `GD_TEXT_remove_ellipsis`, `GD_TEXT_new_worktree_ellipsis`,
`GD_TEXT_repository_settings_ellipsis`, `GD_TEXT_new_branch_ellipsis`, `GD_TEXT_rename_ellipsis`,
`GD_TEXT_copy_branch_name`, `GD_TEXT_delete_ellipsis`, `GD_TEXT_discard_all_changes_ellipsis`,
`GD_TEXT_stash_all_changes`,
`GD_TEXT_compare_to_branch`, `GD_TEXT_merge_into_current_branch_ellipsis`,
`GD_TEXT_squash_and_merge_into_current_branch_ellipsis` and
`GD_TEXT_rebase_current_branch_ellipsis`, and so are File › New Repository…,
`GD_TEXT_new_repository_ellipsis`, and View › Show Repository List ⌘T,
`GD_TEXT_show_repository_list`, which is there while the event offers `repositoryList.open`
([ADR 0164](../adr/index.md#0164)).
The macOS shell's View menu is: Show Sidebar or Hide Sidebar ⌃⌘S, the platform's item, as the
sidebar is, disabled while no repository is open; Changes ⌘1, History ⌘2, Issues ⌘3 and Stashed
Changes ⌘4, as the sidebar lists them, worded by `gd_Area_text`, each sending `area.select` with
its area, enabled while the event offers `area.select` and the main view's `sidebar` lists its
area, the stash's while there is one, and enabled on the area shown; Show Repository List ⌘T; Diff Settings…,
`GD_TEXT_diff_settings_ellipsis`, which sends `diffSettings.open`; and View Conflicts…
([ADR 0213](../adr/index.md#0213)). No
item lists the branches or the worktrees, which are the sidebar's
([ADR 0215](../adr/index.md#0215),
[ADR 0225](../adr/index.md#0225)).
Repository › Edit Alias…, `GD_TEXT_edit_alias_ellipsis`, offered while a repository is open,
opens the alias dialog for it, its field starting with the alias the repository has, empty where
it has none. The dialog's model words it: "Edit Alias" with the button "Save" for a repository
that has an alias, "Create Alias" with the button "Create Alias" for one without. Repository ›
Remove Alias, `GD_TEXT_remove_alias`, offered while the repository open
has an alias, names it by the last part of its path again
([ADR 0172](../adr/index.md#0172)).
The app menu, File, Edit, View, Window and Help are named
by the platform ([ADR 0098](../adr/index.md#0098)). *Update from
{default}* names a branch: the main views' models carry it as `chrome.updateFromDefault`, "Update from
main" ([ADR 0123](../adr/index.md#0123)).

## 11. State machine conventions ([src/machine.zig](../../src/machine.zig))

The format itself (views, the view stack, actions, routes, operations, conditions, forms) is
specified in [ui-machine-format.md](https://github.com/brodo/uim/blob/main/docs/ui-machine-format.md).
GitDesk's machine follows these conventions on top of it:

* **View kinds.** `ChangesView`, `HistoryView`, `StashView`, `NoRepositoriesView`,
  `StartErrorView` and the onboarding `WelcomeConfigureGit` are `main` views. Toolbar drop-downs are
  `foldout`s. Context and drop-down menus are `menu`s. The changes filter and diff settings are `popover`s. Everything
  modal is a `dialog`.
* **Leaving a view.** Dialogs accept `dialog.cancel` → `back`. Foldouts, popovers and menus accept
  `dismiss` → `back` (Escape or a click outside), and foldouts also accept their toolbar toggle.
* **Global actions.** The menu bar, toolbar and keyboard shortcuts are the top-level `global`
  actions. Main views, foldouts and most menus accept them; dialogs and the blank slate don't.
  Those that act on the repository open are offered only while one is: their conditions read
  `app.repositoryOpen` ([ADR 0191](../adr/index.md#0191)).
* **Availability** is the condition an action names as its `when`, a function of `conditions`:
  `diff.expand` names `diffCanExpand`, which reads the top view and `selection.diffOf` and
  `selection.diffCanExpand` of the state, so a diff's actions are offered in the view that
  shows it ([ADR 0102](../adr/index.md#0102)). A
  route reads the view too: `area.select` goes to `Area.Route`, whose case `areaShown` reads its
  payload, the top view and `history.showsBranch`, and stays on the area shown
  ([ADR 0213](../adr/index.md#0213)); History
  while a branch is shown goes to `Op.ShowHistory`, and `branch.compare` to `Op.CompareToBranch`,
  which shows the history and opens the list of the branches to compare with over it
  ([ADR 0222](../adr/index.md#0222),
  [ADR 0306](../adr/0306-a-target-shows-a-view-and-opens-one-over-it.md)).
* **Payloads.** Actions that act on an item say which one: `path`, `branch`, `sha`/`shas`,
  `repository`, `worktree`, or a line range. Shared shapes are types of `types.zig`
  (`Path`, `Branch`, `Commit`, `LineRange`, `Hunk`). Context menus get the item as params and pass it on to
  confirmation dialogs and operations.
* **Requests.** An operation that needs more than the repository names the type of its
  `request`, and the request holds the values themselves: what the form holds, checked and
  cleaned (`CreateRepositoryRequest`, `RenameBranchRequest`, `TagRequest`), and what the params
  and the payload stand for (`DeleteBranchRequest` with the branch by its name, `DiscardRequest`
  with a case for what it throws away: `all`, `file`, or `lines`, the patch of the lines of a file).
  `diff.hunk.discard` sets the param `wholeHunk`, so the confirmation dialog passes on that the hunk
  is meant. Everything opened
  outside GitDesk is an `OpenRequest` with a `target`: `editor`, `terminal`, `fileManager`,
  `defaultProgram` or `chooser` for a path; `web` for the address of a page of the help; `gitConfig`
  ([ADR 0040](../adr/index.md#0040)).
* **Results.** A git operation returns a `StatusResult`, or a type that holds a status and
  more: `Op.UndoCommit` the message of the commit it undid, for the commit form, and
  `Op.RemoveRepository` the status of the repository that is current afterwards,
  a `MaybeStatus`.
* **Error routes.** These apply on top of the top-level default `.any` → `ErrorDialog`:
  * `Git.MergeConflict` → `.replace(.ConflictsDialog)`, so the conflicts dialog takes the
    place of the merge, rebase or cherry-pick dialog that caused it
  * `Git.PushRejected` → `PushRejectedDialog`, of a push and of a publish
  * `Form.Invalid` → `.stay`
  * `Cancelled` → `.stay`, quiet: the view a cancelled call was made from comes back as it was,
    and its event carries no error, so a dialog shows what it held and no error box
    ([ADR 0208](../adr/index.md#0208))
  * Any error of `Op.LoadAppState`, `Git.TooOld` among them, opens the window of no repository
    (`.open(.Repository)`), which shows `StartErrorView` while the start failed
* **Error data.** `Git.TooOld` carries the git the start found, a `GitVersion`: its program and
  its version, declared in `error_data`
  ([ADR 0162](../adr/index.md#0162)).
  No other error carries data.
* **Prompts.** The `Prompt.*` routes read `settings.prompts.<key>` of the state and either show
  the `Confirm…Dialog` or run the operation straight away. Each such dialog has
  `prompt.dontShowAgain.toggle`, and the operation it submits lists `State.PromptOff` first.
* **Two meanings, two names.** `CherryPickDialog` holds the `sha` of the commit to pick, and
  `CreateBranchDialog` the `startPoint` of the branch it creates. `commit.createBranch` is given
  the commit as its `startPoint`; `branch.new.open` of `CherryPickDialog` hands no
  `startPoint` on, so that branch starts at the current branch, not at the commit to pick. It
  hands on the `sha` to pick and `picksCommit`, so the submit (`CreateBranch.Route`) makes the
  branch without checking it out and picks the commit onto it,
  `Op.CreateBranchAndCherryPick`, as GitHub Desktop's `startCherryPickWithBranchName` does;
  a pick that stops at a conflict closes both dialogs and shows `ConflictsDialog`.
* **Forms.** Each form step has its own form id, a field of the state's `forms`, and its submit
  has `valid_form = true`. The commit form is `CommitMessageForm` on `ChangesView`. The rules live in the
  core (see the format spec, section 9).
* **Live state** is the type `State` of `types.zig`:
  * `app.{welcomeCompleted, hasRepositories, repositoryOpen}`
  * `repo.{remoteStatus, hasChanges, hasIncludedChanges, allowEmptyCommit, amending,
    canUndoCommit, hasStash, operation, editing, patchNotApplied, conflicted, branchIsDefault,
    actsOnDefaultBranch, branchPublished, hasRemote}`
  * `selection.{file, diffOf, diffCanExpand, diffSelectable}`
  * `history.{comparing, hasMore, compareBehind}`
  * `filter.{optionOn, hidesEveryFile, hidesIncluded}`
  * `settings.{prompts.*, branchSwitchBehavior}`
  * `forms.<FormId>`
* **Projections** of the model that take a param, which the conditions of a commit's or a
  worktree's actions read for the param of their view: `commitPushed`, `commitTagged`,
  `commitIsHead` and `commitRewritable` of `sha`, and `worktreeRemovable` and `worktreeIsOpen`
  of `worktree`
  ([ADR 0196](../adr/index.md#0196)).
* **Numbers.** A count, a line number and a page offset are `u32`,
  and the version of a status snapshot and the id of a request `u64`: none is ever negative.
* **Out of scope.** Background fetch, window chrome, and view-local state such as the text of a
  foldout's filter and tab selection inside a foldout stay inside the view. They are not actions.
  The filter of the changed files is the core's (ADR 0153).

## 12. What GitDesk leaves out of GitHub Desktop

GitDesk has no account and nothing that needs a hosting service
([ADR 0041](../adr/index.md#0041)). These parts of GitHub Desktop have
no name here and nothing in the machine:

- Signing in and out: the sign-in step of the onboarding, the sign-in dialog, the *Accounts* tab
  of the settings
- Pull requests: the tab in the branch list, checking one out, *Preview Pull Request* and *Create
  Pull Request*
- Copilot: the generated commit message with its prompt, *Resolve with Copilot*, the *Copilot*
  tab of the settings
- Pages on GitHub: *View on GitHub* for a repository, a branch, a commit and a file, *Compare on
  GitHub*, *Create Issue on GitHub*
- The account's repositories: the *GitHub.com* and *GitHub Enterprise* tabs of the clone dialog,
  `username/repository` as its source, the "Your repositories" list of the blank slate
- *Publish Repository*, which creates the repository on GitHub. In GitDesk a repository gets its
  remote as a URL in `RepositorySettingsDialog`
- What only the API knows of a repository: whether it is private, public or a fork
