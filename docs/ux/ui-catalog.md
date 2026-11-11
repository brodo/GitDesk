# GitDesk UI catalog (modelled on GitHub Desktop)

Source: GitHub Desktop for macOS (the build with worktrees and Copilot), explored on 2026-11-11
against the private test repository `brodo/gitdesk-ux-test`
(`~/Documents/GitHub/gitdesk-ux-test`).

Items marked **†** exist in GitHub Desktop but were not exercised in this session. They come from
general knowledge of the app, so check them before relying on the details.

The state machine that wires these names together is [gitdesk-ui.asl.json](gitdesk-ui.asl.json)
(Amazon States Language). Its conventions are described in section 10.

The JSON is generated, so don't edit it by hand. Change
[tools/gen_asl.py](tools/gen_asl.py) and run `python3 docs/ux/tools/gen_asl.py` from the repo
root. That rewrites the JSON and runs [tools/validate_asl.py](tools/validate_asl.py), which checks
that every transition target exists, every state is reachable and every state has its required
fields.

## 1. Naming conventions

| Thing | Convention | Example |
|---|---|---|
| Window, region, view, widget | `PascalCase`, unique across the app | `CommitSummaryField` |
| Kinds | `Window`, `Region`, `View` (fills the main pane), `Foldout` (toolbar drop-down panel), `Popover`, `Menu` (native context or drop-down menu), `Dialog` (modal), `Banner`, `Card` | – |
| User action | `noun.verb`, dotted lowerCamel. This is the string the state machine routes on (`$.ui.action`) | `commit.submit` |
| Git / IO operation | `Op.<Verb><Noun>` (a Task state in the state machine) | `Op.PushBranch` |
| Confirmation prompt | `Confirm<Thing>Dialog`, one for each entry in Settings › Prompts | `ConfirmForcePushDialog` |

## 2. Main window layout

```
MainWindow
├─ Toolbar
│  ├─ RepositoryButton          → RepositoryListFoldout
│  ├─ WorktreeButton            → WorktreeListFoldout   (only shown when there are linked worktrees or "Always show worktree list" is on)
│  ├─ BranchButton              → BranchListFoldout
│  ├─ RemoteActionButton        (Publish / Fetch / Pull / Push; changes with the repo state)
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

## 3. Toolbar

| ID | Kind | Content and states | Actions |
|---|---|---|---|
| `RepositoryButton` | toolbar drop-down | Caption "Current Repository", repository name, and a `RepositoryKindIcon`: monitor (local only), lock (private), book (public), fork (fork) | `repositoryList.toggle` |
| `WorktreeButton` | toolbar drop-down | Caption "Current Worktree", worktree folder name, folder icon | `worktreeList.toggle` |
| `BranchButton` | toolbar drop-down | Caption "Current Branch", branch name (a short SHA when HEAD is detached†) | `branchList.toggle` |
| `RemoteActionButton` | toolbar button | See the mode table below | `remote.primary` |
| `RemoteActionMenuButton` | toolbar drop-down arrow | Shown in every mode except plain fetch | `remoteMenu.toggle` |

### 3.1 `RemoteActionButton` modes

| Mode (`$.repo.remoteStatus`) | Title | Subtitle | Icon | Badge | `remote.primary` resolves to |
|---|---|---|---|---|---|
| `unpublishedRepository` | Publish repository | Publish this repository to GitHub | upload | – | `PublishRepositoryDialog` |
| `unpublishedBranch` | Publish branch | Publish this branch to GitHub | upload | – | `Op.PublishBranch` |
| `upToDate` | Fetch {remote} | Last fetched {relative time} | sync | – | `Op.Fetch` |
| `ahead` | Push {remote} | Last fetched … | ↑ | `N ↑` (commits and/or tags) | `Op.Push` |
| `behind` | Pull {remote} | Last fetched … | ↓ | `N ↓` | `Op.Pull` |
| `diverged` | Pull {remote} | Last fetched … | ↓ | `N ↑ M ↓` | `Op.Pull` |
| `busy` | Fetching / Pushing to / Publishing / Refreshing Repository | Hang on… | spinner | – | disabled |

`{remote}` is the tracking remote of the current branch. On a fork it is `upstream/<branch>`,
as in "Fetch upstream/videotoolbox".

### 3.2 `RemoteActionMenu` (drop-down under `RemoteActionMenuButton`)

| ID | Label / description | Visible when | Action |
|---|---|---|---|
| `FetchMenuItem` | Fetch {remote} – "Fetch the latest changes from {remote}" | always | `remote.fetch` |
| `ForcePushMenuItem` | Force push {remote} – "Overwrite any changes on {remote} with your local changes" | diverged | `remote.forcePush` |

## 4. Foldouts (toolbar drop-down panels)

### 4.1 `RepositoryListFoldout`

| ID | Kind | Notes | Actions |
|---|---|---|---|
| `RepositoryFilterField` | search field | Filters the list | `repositoryList.filter` |
| `AddRepositoryButton` | drop-down button "Add ▾" | Opens `AddRepositoryMenu` | `addRepositoryMenu.open` |
| `RepositoryGroupHeader` | header | Grouped by owner (`brodo`) or "Other" | – |
| `RepositoryRow` | list row | `RepositoryKindIcon`, name, `RepositoryStatusIndicator` (blue dot = uncommitted changes, `↓`/`↑` pill = behind/ahead), checked/selected = current | `repository.select`, `repository.contextMenu` |

`AddRepositoryMenu`: *Clone Repository…* (`repository.clone.open`), *Create New Repository…*
(`repository.create.open`), *Add Existing Repository…* (`repository.addLocal.open`).

`RepositoryContextMenu`: *Create Alias* (`repository.alias.create`†), *Show Worktrees*
(`worktreeList.open`), *New Worktree…* (`worktree.new.open`), *Copy Repo Name*
(`repository.copyName`), *Copy Repo Path* (`repository.copyPath`), *View on GitHub*
(`repository.viewOnGitHub`), *Open in Terminal* (`repository.openInTerminal`), *Reveal in Finder*
(`repository.showInFinder`), *Open in {Editor}* (`repository.openInEditor`), *Remove…*
(`repository.remove.open`).

### 4.2 `BranchListFoldout`

| ID | Kind | Notes | Actions |
|---|---|---|---|
| `BranchesTab` / `PullRequestsTab` | tabs | – | `branchList.tab.branches`, `branchList.tab.pullRequests` |
| `BranchFilterField` | search field | – | `branchList.filter` |
| `NewBranchButton` | button | – | `branch.new.open` |
| `BranchGroupHeader` | header | "Default Branch", "Recent Branches", "Other Branches"† | – |
| `BranchRow` | row | Check mark on the current branch, branch icon, name, relative time of the last commit | `branch.checkout`, `branch.contextMenu` |
| `MergeIntoCurrentButton` | footer button | "Choose a branch to merge into **{current}**" | `branch.merge.open` |
| `PullRequestFilterField` | search field | PR tab | `pullRequestList.filter` |
| `RefreshPullRequestsButton` | icon button | PR tab | `pullRequestList.refresh` |
| `PullRequestRow`† | row | Title, number, author, CI status | `pullRequest.checkout` |
| `PullRequestEmptyState` | text and link | "…create a new branch" link | `branch.new.open` |

`BranchContextMenu`: *Rename…* (`branch.rename.open`), *Copy Branch Name* (`branch.copyName`),
*Checkout in New Worktree…* (`branch.checkoutInWorktree`), *Delete…* (`branch.delete.open`).
GitHub Desktop shows the same menu for the default branch.

### 4.3 `WorktreeListFoldout`

`WorktreeFilterField`, `NewWorktreeButton` (`worktree.new.open`), group header "Main Worktree" or
"Linked Worktrees"†, and `WorktreeRow` (check mark, folder name, checked-out branch on the right)
→ `worktree.select`, `worktree.contextMenu`†. The context menu holds *Remove…*
(`worktree.remove`), which leads to `ConfirmRemoveWorktreeDialog`.

## 5. Changes tab

### 5.1 `ChangesSidebar`

| ID | Kind | Notes | Actions |
|---|---|---|---|
| `ChangesFilterOptionsButton` | icon drop-down | Opens `ChangesFilterPopover` | `changesFilter.open` |
| `ChangesFilterField` | text field "Filter" | Filters file paths | `changes.filter` |
| `SelectAllChangesCheckbox` | tri-state checkbox | "N changed files"; mixed state when partly included | `changes.includeAll.toggle` |
| `ChangedFileList` | list | – | – |
| `ChangedFileRow` | row | `IncludeCheckbox`, path, `FileStatusIcon` (added = green ⊞, modified = yellow ⊡, deleted†, renamed†, conflicted = red ⚠) | `changes.file.select`, `changes.file.toggleInclude`, `changes.file.contextMenu` |
| `StashedChangesButton` | row button "Stashed Changes ›" | Only when a stash exists for this branch | `stash.show` |
| `CommitMessageForm` | region | – | – |
| `CommitAuthorAvatar` | avatar button | Shows the commit author | `commit.author.show` |
| `CommitSummaryField` | combo field | Placeholder "Summary (required)". When one file is included, a summary is suggested, e.g. "Create notes.txt" or "Update app.js" | `commit.summary.edit` |
| `CommitDescriptionField` | text area "Description" | – | `commit.description.edit` |
| `AddCoAuthorsButton` | icon toggle | Shows `CoAuthorsField` ("Co-Authors @username") above the commit button | `commit.coAuthors.toggle` |
| `CopilotCommitMessageButton` | icon button with "New" pill | Disabled when nothing is included | `commit.message.generate` |
| `CommitOptionsButton` | gear | Opens `CommitOptionsMenu` | `commitOptions.open` |
| `CommitButton` | primary button | "Commit N files to **{branch}**", "Commit to **{branch}**" when disabled, "Amend last commit" in amend mode | `commit.submit` |
| `AmendModeNotice` | info text | "Your changes will modify your **most recent commit**. *Stop amending* to make these changes as a new commit." | `amend.stop` |
| `UndoCommitBar` | footer | "Committed just now" with the last summary, plus `UndoCommitButton` | `commit.undo` |

`ChangesFilterPopover`: checkboxes *Included in commit (n)*, *Excluded from commit (n)*, *New files
(n)*, *Modified files (n)*, *Deleted files (n)*, plus a close ✕. Actions: `changesFilter.toggle`,
`changesFilter.close`.

`CommitOptionsMenu` (toggle items): *Bypass Commit Hooks*, *Add Signed-off-by Trailer*, *Allow Empty
Commit* → `commitOptions.toggle`.

`ChangedFileContextMenu`: *Discard Changes…* (`changes.file.discard`), *Ignore File (Add to
.gitignore)* (`changes.file.ignore`), *Ignore All .{ext} Files (Add to .gitignore)*
(`changes.file.ignoreExtension`), *Copy File Path* (`file.copyPath`), *Copy Relative File Path*
(`file.copyRelativePath`), *Reveal in Finder* (`file.reveal`), *Open in {Editor}*
(`file.openInEditor`), *Open with Default Program* (`file.openDefault`). With several files
selected the labels become plural†.

### 5.2 Main pane on the Changes tab

**`NoChangesView`**: heading "No local changes" with the line "There are no uncommitted changes in
this repository. Here are some friendly suggestions for what to do next." It holds a stack of
`SuggestionCard`s. The first card is highlighted and depends on the repo state:

| Card | Shown when | Button → action | Shortcut hint |
|---|---|---|---|
| `PublishRepositoryCard` | repo has no remote | Publish repository → `repository.publish.open` | ⌘P |
| `PublishBranchCard` | branch not on remote | Publish branch → `branch.publish` | ⌘P |
| `PushCommitsCard` | local commits ahead | Push origin → `remote.push` | ⌘P |
| `PushTagsCard` | unpushed tags | Push origin → `remote.push` | ⌘P |
| `PullCommitsCard` | remote commits behind | Pull origin → `remote.pull` | ⌘⇧P |
| `PreviewPullRequestCard` | branch published, not default | Preview Pull Request (split button with ▾ → *Create Pull Request*) → `pullRequest.preview` / `pullRequest.create` | ⌘⌥P |
| `ViewStashCard` | stash exists | View stash → `stash.show` | – |
| `OpenInEditorCard` | always | Open in {Editor} → `repository.openInEditor`. "Select your editor in *Settings*" link → `app.settings.open` | ⌘⇧A |
| `ShowInFinderCard` | always | Show in Finder → `repository.showInFinder` | ⌘⇧F |
| `ViewOnGitHubCard` | repo has a GitHub remote | View on GitHub → `repository.viewOnGitHub` | ⌘⇧G |

**`WorkingDiffView`**: diff of the selected changed file.

| ID | Kind | Notes | Actions |
|---|---|---|---|
| `DiffHeader` | bar | File path, `DiffSettingsButton` (gear ▾), `FileStatusIcon` | `diffSettings.open` |
| `HunkHeader` | row | `@@ -a,b +c,d @@ context` | – |
| `ExpandContextButton` | ↑ / ↓ / ⇕ gutter buttons | Load more context lines above or below | `diff.expand` |
| `DiffLineGutter` | old/new line-number columns with check marks | Click toggles that line's inclusion. Click on the hunk area toggles the hunk. Drag selects a range. Unchecked lines are shown grey | `diff.line.toggleInclude`, `diff.hunk.toggleInclude`, `diff.gutter.contextMenu` |
| `DiffLine` | code row | `+` green, `-` red, context white; syntax highlighted | `diff.text.contextMenu` |
| `DiffGutterContextMenu` | menu | *Discard Added Line…* / *Discard Removed Line…* / *Discard Hunk…*† | `diff.line.discard`, `diff.hunk.discard` |
| `DiffTextContextMenu` | menu | *Copy*, *Select All*, *Expand Whole File* | `diff.copy`, `diff.selectAll`, `diff.expandWholeFile` |
| `BinaryOrLargeFilePlaceholder`† | placeholder | "This diff is too large / binary file…", with *Show diff anyway* | `diff.forceShow` |

`DiffSettingsPopover`: section *Whitespace* with `HideWhitespaceCheckbox` (help text: "Interacting
with individual lines or hunks will be disabled while hiding whitespace"), and section *Diff display*
with `DiffDisplayRadio` (Unified | Split). Actions: `diffSettings.hideWhitespace.toggle`,
`diffSettings.layout.set`, `diffSettings.close`.

**`StashView`**: title "Stashed changes", `DiscardStashButton` (`stash.discard`),
`RestoreStashButton` (`stash.restore`), the help text "**Restore** will move your stashed files to
the Changes list.", `StashFileList` (`stashFile.select`), and a diff.

**Conflicted file in the list**: the row shows red ⚠, and the diff shows the conflict markers
(`<<<<<<< HEAD`, `||||||| base`, `=======`, `>>>>>>> main`).

## 6. History tab

### 6.1 `HistorySidebar`

| ID | Kind | Notes | Actions |
|---|---|---|---|
| `CompareBranchField` | search field | Placeholder "Select Branch to Compare…" ("No Branches to Compare" when there is only one branch). Focus opens `CompareBranchList` (groups as in the branch list, each row with `0 ↓ 3 ↑` counts) | `compare.branch.select`, `compare.clear` (✕) |
| `CompareTabs` | segmented control | *Behind (n)* / *Ahead (n)*, shown while comparing | `compare.tab.behind`, `compare.tab.ahead` |
| `CompareEmptyState` | text | "Your branch is up to date with the compared branch (main)" | – |
| `CommitList` | list | Multi-select with ⇧/⌘†. Supports drag and drop for reorder, squash and cherry-pick† | `commit.select`, `commit.contextMenu`, `commit.drag` |
| `CommitRow` | row | Summary, `AuthorAvatar`, author name · relative time, `TagBadge` (e.g. `v0.1`), `UnpushedIndicator` (↑ pill) | – |
| `CompareMergeButton` | split button | Footer while comparing: "Create a merge commit ▾" | `compare.merge`, `mergeStrategyMenu.open` |

`CommitContextMenu` (items are enabled according to the commit state):

| Item | Action | Enabled when |
|---|---|---|
| Amend Commit… | `commit.amend` | HEAD commit only |
| Reset to Commit… | `commit.reset` | the commit is not pushed |
| Checkout Commit | `commit.checkout` | not HEAD |
| Reorder Commit | `commit.reorder` | – |
| Revert Changes in Commit | `commit.revert` | – |
| Create Branch from Commit | `commit.createBranch` | – |
| Create Tag… | `commit.createTag` | – |
| Delete tag {name} | `tag.delete` | the commit has a local tag |
| Cherry-pick Commit… | `commit.cherryPick` | – |
| Copy SHA | `commit.copySha` | – |
| Copy Tag | `commit.copyTag` | the commit has a tag |
| View on GitHub | `commit.viewOnGitHub` | the commit is pushed |

### 6.2 `CommitDetailsView` (main pane, History tab)

| ID | Kind | Notes | Actions |
|---|---|---|---|
| `CommitSummaryTitle` | heading | – | – |
| `ExpandCommitDetailsButton` | ⇕ icon | Expanded: full author `Name <email>`, full SHA, "+N added lines −M removed lines" | `commitDetails.toggle` |
| `CommitAuthorLine` | avatar + name | – | – |
| `CommitShaLabel` + `CopyShaButton` | text + icon | Short SHA | `commit.copySha` |
| `CommitTagLabel` | tag icon + names | – | – |
| `LinesChangedSummary` | `+3 −0` | – | – |
| `CommitFileListHeader` | "N changed files" | – | – |
| `CommittedFileRow` | row | path and `FileStatusIcon` | `commitFile.select`, `commitFile.contextMenu` |
| `CommitDiff` | diff | Read-only, so no gutter check marks | `diffSettings.open` |

`CommittedFileContextMenu`: *Reveal in Finder*, *Open in {Editor}*, *Open with Default Program*,
*Copy File Path*, *Copy Relative File Path*, *View on GitHub*.

`CompareEmptyView`: illustration with "No commit selected".

## 7. Dialogs

Every dialog has a title bar with a close ✕ (`dialog.cancel`), a body, and a footer with Cancel
(`dialog.cancel`) and a primary button (`dialog.submit`). The primary button is disabled until the
form is valid. Below, only the fields and any extra actions are listed.

### 7.1 Repository

| Dialog | Title | Fields / widgets | Primary |
|---|---|---|---|
| `CreateRepositoryDialog` | Create a New Repository | Name, Local Path + *Choose…* (`path.choose`), Description, ☐ Initialize this repository with a README, Git Ignore (popup), License (popup), preview line "The repository will be created at {path}" | Create Repository |
| `AddLocalRepositoryDialog` | Add Local Repository | Local Path + *Choose…*, plus an inline warning when the folder is not a repo ("…create a repository here instead?")† | Add Repository |
| `CloneRepositoryDialog` | Clone a Repository | Tabs *GitHub.com* (filter, refresh, "Your Repositories" list), *GitHub Enterprise* (Sign In), *URL* ("URL or username/repository", hint `hubot/cool-repo`). Local Path + *Choose…* | Clone |
| `CloneProgressView`† | – | Progress bar while cloning | – |
| `PublishRepositoryDialog` | Publish Repository | Tabs *GitHub.com* / *GitHub Enterprise*. Name, Description, ☑ Keep this code private, Organization (popup). Inputs are disabled and a spinner shows while publishing | Publish Repository |
| `RepositorySettingsDialog` | Repository Settings | Side tabs: *Remote* (Primary Remote Repository (origin) URL), *Ignored Files* (`.gitignore` editor), *Git Config* (◉ Use my global Git config / ○ Use a local Git config, Name, Email) | Save |
| `RemoveRepositoryDialog` | Remove Repository | Warning text, path, ☐ Also move this repository to Trash | Remove (secondary style; Cancel is the default) |
| `AddWorktreeDialog` | Add Worktree | Worktree Name, Local Path + *Choose…*, Branch Name (combo) | Create Worktree |

### 7.2 Branch, merge and rebase

| Dialog | Title | Fields / widgets | Primary |
|---|---|---|---|
| `CreateBranchDialog` | Create a Branch | Name. Live sanitizing warning "⚠ Will be created as feature-x". Help text "Your new branch will be based on your currently checked out branch (main). main is the *default branch*…". When opened from a commit, the help text names the commit instead | Create Branch |
| `SwitchBranchDialog` | Switch Branch | "You have changes on this branch. What would you like to do with them?" ◉ *Leave my changes on {current}* (stash) / ○ *Bring my changes to {target}* | Switch Branch |
| `RenameBranchDialog` | Rename Branch | Warning when the branch tracks a remote, Name | Rename {branch} |
| `DeleteBranchDialog` | Delete Branch | "This action cannot be undone." ☐ Yes, delete this branch on the remote (when it exists there) | Delete (secondary; Cancel is the default) |
| `MergeDialog` | Merge into {current} | `BranchPickerList` with filter, a status line ("⚠ There will be 1 conflicted file when merging main into feature-x", "This will merge N commits", "already up to date"), and a split button with `MergeStrategyMenu` | Create a merge commit / Squash and merge / Rebase |
| `MergeStrategyMenu` | – | ✓ *Create a merge commit* – "The commits from the selected branch will be added to the current branch via a merge commit." · *Squash and merge* – "…combined into one commit in the current branch." · *Rebase* – "…rebased and added to the current branch." → `merge.strategy.select` | – |
| `RebaseDialog`† | Rebase {current} | Branch picker. Status "This will update {current} by applying its N commits on top of {base}" | Start rebase |
| `ConfirmRebaseForcePushDialog`† | Rebase will require force push | – | Begin rebase |
| `ConflictsDialog` | Resolve conflicts before {Merge / Rebase / Cherry-pick} | Banner "✓ All conflicted files have been resolved" when done, "N conflicted file(s)", and a `ConflictedFileRow` for each file: path, "N conflicts" in red or a green "Using the modified file from main" with an Undo button (`conflict.undo`) and ✓. Each row has a split button *Open in {Editor}* ▾ `ConflictedFileMenu`. Footer note "*Open in command line*, your tool of choice, or close to resolve manually." "New" *Resolve with Copilot* button | Continue Merge (enabled when 0 conflicts), plus *Abort Merge* |
| `ConflictedFileMenu` | – | *Open with Default Program*, *Reveal in Finder*, *Use the modified file from {ours}*, *Use the modified file from {theirs}* | – |
| `ConfirmAbortMergeDialog`† | Abort merge | – | Abort merge |

### 7.3 Commits, tags and pull requests

| Dialog | Title | Fields / widgets | Primary |
|---|---|---|---|
| `CreateTagDialog` | Create a Tag | Name (validated) | Create Tag |
| `CherryPickDialog` | Cherry-pick N commit(s) to a branch | `BranchPickerList` with filter and *New Branch* button (create the target branch) | Cherry-pick N commit(s) |
| `AmendRequiresForcePushDialog` | Amend Will Require Force Push | Explanation, ☐ Do not show this message again | Begin Amend |
| `PreviewPullRequestDialog` | Open a Pull Request | "Merge N commits into `base: main ▾` from `feature-x`." The base branch picker is `PullRequestBaseBranchButton`. "+N added lines, −M removed lines". "Showing changes from all commits", file list, diff with settings gear. Mergeability footer, e.g. "✕ **Can't automatically merge.** Don't worry, you can still create the pull request." | Create Pull Request (opens the browser) |

### 7.4 Confirmation prompts

These can be turned off in *Settings › Prompts*. Each has ☐ "Do not show this message again". The
safe button (Cancel) is the default; the destructive button has the secondary style.

| Dialog | Setting key | Primary |
|---|---|---|
| `ConfirmRemoveRepositoryDialog` (= `RemoveRepositoryDialog`) | `removingRepositories` | Remove |
| `ConfirmDiscardChangesDialog` | `discardingChanges` | Discard Changes |
| `ConfirmDiscardChangesPermanentlyDialog`† | `discardingChangesPermanently` | Permanently discard |
| `ConfirmDiscardStashDialog`† | `discardingStash` | Discard |
| `ConfirmCheckoutCommitDialog`† | `checkingOutCommit` | Checkout commit |
| `ConfirmForcePushDialog` | `forcePushing` | I'm sure |
| `ConfirmUndoCommitDialog`† | `undoCommit` | Undo |
| `ConfirmOverrideCommitMessageDialog`† | `overridingCommitMessage` | Override |
| `ConfirmRemoveWorktreeDialog`† | `removingWorktrees` | Remove |
| `ConfirmCommitFilteredChangesDialog`† | `committingHiddenChanges` | Commit |

Others: `ConfirmDeleteTagDialog`†, `ConfirmResetToCommitDialog`†, `ConfirmDiscardAllChangesDialog`
(Branch › Discard All Changes…).

### 7.5 `AppSettingsDialog` (⌘,)

The dialog has side tabs; Save writes all of them at once.

| Tab | Content |
|---|---|
| Accounts | GitHub.com: avatar, name, @login, *Sign Out*. GitHub Enterprise: *Sign Into GitHub Enterprise* |
| Integrations | External Editor (popup), Shell (popup) |
| Copilot | Account, usage meters (Chat messages, Code completions), model list ("No Copilot models available.") |
| Git | Sub-tabs *Author* (Name, Email popup, "edit your global Git config file" link), *Default branch* (default branch name for new repositories), *Hooks* (☐ Load Git hook environment variables from shell) |
| Appearance | Theme cards Light / Dark / System. Formatting: Date Format, Time Format, Number Format, ☐ Prefer absolute dates over relative. Miscellaneous: Diff Tab Size, ☐ Always show worktree list |
| Notifications | ☑ Enable notifications, *grant permission* link |
| Prompts | Confirmation checkboxes (section 7.4). "If I have changes and I switch branches…" ◉ Ask me where I want the changes to go / ○ Always bring my changes to my new branch / ○ Always stash and leave my changes on the current branch. Commit Length: ☑ Show commit length warning |
| Advanced | Background updates: ☑ Show status icons in the repository list. Usage: ☑ Help GitHub Desktop improve by submitting usage stats. Network and credentials: ☐ Use Git Credential Manager |
| Accessibility | ☑ Underline links, ☑ Show check marks in the diff |

### 7.6 Other†

`WelcomeFlow` (Sign in to GitHub.com / Sign in to Enterprise / Skip, then Configure Git), `SignInDialog`,
`NoRepositoriesView` (blank slate: Create / Clone / Add buttons plus a "Your repositories" list),
`AboutDialog` (version, *Check for Updates*, release notes), `InstallCLIResultDialog`,
`ErrorDialog` (title "Error", message, optional *Open in Terminal* / *Retry*), `PushRejectedDialog`
("Newer commits on remote" with *Fetch*), and `UpdateAvailableBanner`.

### 7.7 Dialog-specific actions

These are in addition to `dialog.submit` and `dialog.cancel`.

| Dialog | Actions |
|---|---|
| `CloneRepositoryDialog` | `clone.list.refresh`, `signIn.enterprise` |
| `PublishRepositoryDialog` | `signIn.enterprise` |
| `AddLocalRepositoryDialog` | `repository.create.open` (from the "create a repository here" hint) |
| `CherryPickDialog` | `branch.new.open` |
| `PreviewPullRequestDialog` | `pullRequest.base.select`, `commitFile.select` |
| `ConflictsDialog` | `conflict.useOurs`, `conflict.useTheirs`, `conflict.undo`, `conflict.openInEditor`, `conflict.openDefault`, `conflict.reveal`, `conflict.openCommandLine`, `conflict.resolveWithCopilot`, `operation.abort`, `operation.continue` |
| `AppSettingsDialog` | `account.signIn`, `account.signOut`, `signIn.enterprise`, `notifications.grantPermission`, `git.config.edit` |
| `AboutDialog`† | `about.checkForUpdates` |
| `ErrorDialog`† | `error.openInTerminal` |
| `WelcomeFlow`† | `welcome.signIn`, `welcome.signInEnterprise`, `welcome.skip` |

## 8. Banners and in-progress states

| ID | Text | Actions |
|---|---|---|
| `MergeConflictsBanner` | "⚠ Resolve conflicts to continue merge into **{branch}**. *View conflicts*" | `conflicts.view` |
| `RebaseConflictsBanner`†, `CherryPickConflictsBanner`† | Same, for rebase or cherry-pick | `conflicts.view` |
| `SuccessBanner` | "✓ Successfully merged **main** into **feature-x**", plus a close ✕. Variants for rebase, squash, cherry-pick, revert, reorder | `banner.dismiss` |
| `ReorderModeBanner`† | Drag hint while reordering | `reorder.cancel` |
| `AmendModeNotice` | See section 5.1 | `amend.stop` |

## 9. Application menu bar (macOS)

| Menu | Items → action |
|---|---|
| GitHub Desktop | About (`app.about.open`), Settings… ⌘, (`app.settings.open`), Install Command Line Tool… (`app.cli.install`), Hide / Quit (`app.quit`) |
| File | New Repository… (`repository.create.open`), Add Local Repository… (`repository.addLocal.open`), Clone Repository… (`repository.clone.open`) |
| Edit | Standard text editing items (no app-specific actions) |
| View | Show Changes ⌘1 (`view.changes`), Show History ⌘2 (`view.history`), Show Repository List (`repositoryList.open`), Show Branches List (`branchList.open`), Show Worktrees List (`worktreeList.open`), Go to Summary (`commit.summary.focus`), Show Stashed Changes (`stash.show`), Hide / Show Changes Filter (`changesFilter.visibility.toggle`), Toggle Full Screen, Reset Zoom / Zoom In / Zoom Out (`view.zoom`), Expand / Contract Active Resizable (`view.resize`), Toggle Developer Tools |
| Repository | Push ⌘P (`remote.push`), Pull ⌘⇧P (`remote.pull`), Fetch (`remote.fetch`), Remove… (`repository.remove.open`), View on GitHub ⌘⇧G, Open in Terminal, Show in Finder ⌘⇧F, Open in {Editor} ⌘⇧A, Open With… (`repository.openWith`), Create Issue on GitHub (`issue.create`), New Worktree… (`worktree.new.open`), Repository Settings… (`repository.settings.open`) |
| Branch | New Branch… (`branch.new.open`), Rename… (`branch.rename.open`), Delete… (`branch.delete.open`), Discard All Changes… (`changes.discardAll`), Stash All Changes (`changes.stashAll`), Update from {upstream/default} (`branch.updateFromDefault`), Compare to Branch (`branch.compare`), Merge into Current Branch… ⌘⇧M (`branch.merge.open`), Squash and Merge into Current Branch… (`branch.squashMerge.open`), Rebase Current Branch… (`branch.rebase.open`), Compare on GitHub (`branch.compareOnGitHub`), View Branch on GitHub (`branch.viewOnGitHub`), Preview Pull Request ⌘⌥P (`pullRequest.preview`), Create Pull Request (`pullRequest.create`) |
| Window | Standard macOS items |
| Help | Report Issue…, Contact GitHub Support…, Show User Guides, Show Keyboard Shortcuts, Show Logs in Finder → `help.open` (with a `topic`) |

## 10. State machine conventions ([gitdesk-ui.asl.json](gitdesk-ui.asl.json))

* **Views wait for the user.** Every screen, foldout, menu or dialog is a `Task` state with
  `Resource: "gitdesk:ui/<ID>"`. The shell renders `<ID>` from the state input and completes the
  task with `{"action": "<action id>", ...payload}` once the user acts. The result lands in `$.ui`.
* **Routing.** Each view `X` is followed by a `Choice` state `X.Route` that switches on
  `$.ui.action`.
  * In main-window views, unknown actions fall through to `Global.Route`, which handles the menu
    bar, toolbar and shortcuts.
  * In dialogs, unknown actions fall back to the dialog itself.
  * In menus and foldouts, unknown actions dismiss the menu or foldout.
* **Operations.** Git and IO work is a `Task` with `Resource: "gitdesk:op/<Name>"`. Results go to
  `$.result`. Typed errors are routed with `Catch`:
  * `Git.MergeConflict` → `ConflictsDialog`
  * `Git.PushRejected` → `PushRejectedDialog`
  * `Auth.Required` → `SignInDialog`
  * `States.ALL` → `ErrorDialog`
* **Navigation memory.** `Pass` states `Nav.*` write the current sidebar view into `$.nav.view`.
  `Main.Return` clears `$.error` and then routes back to that view after a dialog closes.
* **Prompts.** `Prompt.*` `Choice` states read `$.settings.prompts.<key>` and either show the
  confirmation dialog or go straight to the operation.
* **Availability.** An action that only makes sense in some states is routed through a guard,
  a `Choice` state named `Guard.<action>`. Example: `Guard.diff.expand` checks
  `$.selection.diffCanExpand`. When the check fails, the guard goes to `Action.Disabled`;
  `operation.continue` is the one exception and goes back to its dialog. Actions that the view
  and `Global.Route` don't know also go to `Action.Disabled`.
  * Runtimes do not run disabled actions. Before sending, they dry-run the side-effect-free
    states (`Choice` and `Pass`) up to the first `Task`. The action is disabled if that run
    reaches `Action.Disabled` or comes straight back to the same view.
  * Shells use the same check to grey out or hide widgets, so availability is defined only here.
  * The guards are listed in `GUARDS` in [tools/gen_asl.py](tools/gen_asl.py). The reference
    runtime is `Execution.is_available` in
    [prototype/aslrun](../../prototype/aslrun/README.md).
* **Forms.** The form *rules* live in the core's view models, shared by all three shells, and not
  in this machine. The machine only reads one validity flag per step.
  * Field edits are view-model calls over the C ABI, not state-machine steps. After each edit the
    core re-validates and publishes `$.forms.<FormId> = {valid, errors, hints, values}`.
  * In multi-step flows each step has its own form, e.g. `WelcomeConfigureGit`.
  * The `dialog.submit` of every form step goes through `Guard.<Step>.submit`. That guard checks
    `$.forms.<FormId>.valid` and keeps the dialog open when the flag is false. A missing flag
    counts as invalid. The commit form is `CommitMessageForm`, which `Guard.commit.submit` checks
    together with the commit conditions.
  * The operation behind a submit validates again: shell payloads aren't trusted, and the world can
    change while a dialog is open, for example a branch created in a terminal. If that check fails,
    the operation raises `Form.Invalid`. A `Catch` returns to the same step with `$.error` set,
    and the input is kept.
  * The form steps and their operations are listed in `FORMS` and `FORM_OPS` in
    [tools/gen_asl.py](tools/gen_asl.py).
* **Errors are cleared on arrival.** `Main.Return`, every `Nav.*` state and a successful sign-in
  reset `$.error` to `null`, so a handled error never shows up in a later view.
* **Expected input shape** (the core keeps it current):
  * `$.app.{welcomeCompleted, hasRepositories}`
  * `$.repo.{remoteStatus, hasChanges, hasIncludedChanges, allowEmptyCommit, amending, canUndoCommit, hasStash, operation, conflictedFiles, branchIsDefault, branchPublished, hasGitHubRemote}`.
    `remoteStatus` is one of `unpublishedRepository`, `unpublishedBranch`, `upToDate`, `ahead`,
    `behind`, `diverged` or `busy`. `operation` is `null`, `"merge"`, `"rebase"` or
    `"cherryPick"`.
  * `$.selection.{diffShown, diffCanExpand, commitIsHead, commitPushed, commitHasTag}`
  * `$.history.comparing`
  * `$.forms.<FormId>.{valid, errors, hints, values}` for every form step that is open (the
    machine reads only `valid`)
  * `$.settings.prompts.*`, `$.settings.branchSwitchBehavior` (`ask`, `bring` or `stash`)
  * `$.nav.view`
* **Out of scope.** Background fetch, window chrome and pure text-editing actions (filter typing,
  checkbox toggles that only change view-model state) are handled inside a view. They do not move
  the machine. They are listed in the catalog for completeness.
