//! The app's words that never change, the same on every platform: the
//! machine's `texts`, which the header exports as `GD_TEXT_<name>`. Words
//! with values in them are formatted by the app core (src/app/texts.zig), the
//! label of a field of a form is declared by its fields type (src/types.zig),
//! and the words of a platform stay in its shell.

// The onboarding.
pub const welcome_title = "Welcome to GitDesk";
pub const welcome_explanation = "Git puts a name and an email address on every commit you make.";
pub const name = "Name";
pub const email = "Email";
pub const finish = "Finish";
pub const quit = "Quit";

// The windows: the title of the window that has no repository open
// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
pub const no_repository = "No Repository";

// The blank slate.
pub const no_repositories_title = "No repositories";
pub const no_repositories_explanation = "Add a repository from your disk to see its changes and commit them.";
pub const add_local_repository_ellipsis = "Add Local Repository\u{2026}";

// A start that failed.
pub const start_failed_title = "GitDesk couldn't start";
pub const try_again = "Try Again";

// The alerts of a shell that has no core: one that can't be created, whose message says why by the
// kind the library's `create` gives (docs/adr/0275-the-librarys-create-says-why-it-made-no-core.md),
// and one that has ended with `failed`, whose message is the failure's `cause`. A shell reads them
// as the header's constants, with no core. Their button is the platform's OK
// (docs/adr/index.md#0189).
pub const core_not_created_title = "GitDesk can't start";
pub const core_not_created_settings = "GitDesk's settings could not be read.";
pub const core_not_created_memory = "There is not enough memory to start GitDesk.";
pub const core_not_created_threads = "GitDesk could not start the work it does in the background.";
pub const core_not_created_project = "GitDesk could not be set up with its settings.";
pub const core_not_created_routes = "GitDesk is put together wrongly.";
pub const core_failed_title = "GitDesk stopped working";

// The item of the app's menu that links the command line tool (`commandLineTool.install`), in
// GitHub Desktop's words (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
pub const install_command_line_tool_ellipsis = "Install Command Line Tool\u{2026}";

// A repository that can't be found, as GitHub Desktop words its buttons on macOS.
pub const check_again = "Check Again";
pub const remove = "Remove";

// The error dialog, whose title its model words by what failed. Its button opens another app, so
// it ends with an ellipsis, as an item of a menu that does so doesn't.
pub const open_in_terminal = "Open in Terminal";
pub const open_in_terminal_ellipsis = "Open in Terminal\u{2026}";

// Any dialog: the button of one with nothing to cancel, which closes it (`dialog.cancel`), and what
// a shell says on the placeholder of a view it doesn't draw. OK and Cancel are the platform's
// (docs/adr/index.md#0189).
pub const close = "Close";
pub const view_not_built = "This view is not built yet.";

// The changes view.
pub const commit_summary = "Summary (required)";
pub const commit_description = "Description";
// The help of the controls of a diff's hunk header and of the row after the last hunk
// (`HunkExpansion`): GitHub Desktop's words, in the sentence case of a help tag on macOS.
pub const expand_up = "Expand up";
pub const expand_down = "Expand down";
pub const expand_all = "Expand all";

// The filter of the changed files: the placeholder of its field (`changes.filter`), the help of
// the button that opens its options (`changesFilter.open`), and the button that empties it
// (`changes.filter.clear`), with what VoiceOver says of that button while an option is on
// (`filterOptionOn`) and while none is. An option's words are its case's (`FilterOption.text`),
// and its item in the popover counts its files (docs/adr/index.md#0153).
pub const filter = "Filter";
pub const filter_options_help = "Show only some kinds of changed files";
pub const filter_options_on = "on";
pub const filter_options_off = "off";
pub const clear_filter = "Clear Filter";

// The areas of the repository open, which `area.select` goes to: the titles of the rows of the
// sidebar and of the View menu's items, and the help of the rows (`Area.text`, `Area.help`)
// (docs/adr/index.md#0213). The stash's
// title is `stashed_changes`.
pub const changes = "Changes";
pub const history = "History";
pub const changes_help = "Show the changes of the working tree";
pub const history_help = "Show the history of the current branch";
pub const stash_help = "Show the changes stashed on the current branch";
// The area Reflog: the title and the help of its row, the title of its list, what its list says
// with no entry, what its detail says while none is selected, and the items of an entry's menu
// (`reflog.createBranch`, `reflog.reset`), worded as Tower's are (docs/decisions.md).
pub const reflog = "Reflog";
pub const reflog_help = "Show where HEAD was, to restore a lost commit or a deleted branch";
pub const no_reflog_entries = "No entries";
pub const no_reflog_entry_selected = "No entry selected";
pub const create_branch_from_entry_ellipsis = "Create Branch from Entry\u{2026}";
pub const reset_to_entry_ellipsis = "Reset to Entry\u{2026}";
// The area Files: the title and the help of its row, which is the title of its list too, and
// what its list says with no file (docs/decisions.md).
pub const files = "Files";
pub const files_help = "Show the files of the last commit, each line beside the commit that last changed it";
pub const no_files = "No files";
// What the gutter of the file shown says while the commit of each line is read.
pub const loading_blame = "Loading the blame\u{2026}";
// The area Issues (docs/adr/0286-issues-are-an-area-of-the-window.md): the title and the help of
// its row, the title of the sidebar's group of milestones (`Sidebar.milestones`), the placeholder
// of the list's search field (`issues.search`), the menu of its labels and its item of every label
// (`issues.label`), Open and Closed (`IssueState.text`) and their help (`IssueState.help`), the
// mark of a row an open issue blocks (`IssueRow.blocked`), the titles of the detail's fields, and
// what the detail says while no issue is selected (`IssuesModel.placeholder`).
pub const issues = "Issues";
pub const issues_help = "Show the issues the repository keeps";
pub const milestones = "Milestones";
pub const search_issues = "Search";
// The item of Edit › Find that takes the focus to the search field of the issues.
pub const search_issues_item = "Search Issues";
pub const label = "Label";
pub const all_labels = "All Labels";
pub const issue_open = "Open";
pub const issue_closed = "Closed";
pub const issue_open_help = "Show the open issues";
pub const issue_closed_help = "Show the closed issues";
pub const blocked = "Blocked";
// How the area lays out the issues (`IssuesLayout.text`, `IssuesLayout.item`): the toolbar's
// choice and the items of View; and the board's column of done work (`IssueColumnItem`), what it
// says while the filter shows the open issues, what a workflow state's says while it shows the
// closed ones, and what a column says while the filter shows none of its issues.
pub const issues_list = "List";
pub const issues_board = "Board";
pub const show_as_list = "Show as List";
pub const show_as_board = "Show as Board";
pub const done_work = "Done";
pub const done_work_hidden = "Done work is hidden";
pub const open_work_hidden = "Open work is hidden";
pub const no_cards = "No issues";
// View › Edit Columns… and the board's button that opens the dialog Edit Columns, its title, and
// the button that writes the workflow states it holds (`EditColumnsModel`), and what + and − under
// its list do, their help.
pub const edit_columns_item = "Edit Columns…";
pub const edit_columns = "Edit Columns";
pub const save_columns = "Save";
pub const add_column = "Add Column";
pub const remove_column = "Remove Column";
pub const labels = "Labels";
pub const milestone = "Milestone";
pub const parent_issue = "Parent";
pub const blocked_by = "Blocked by";
pub const blocks = "Blocks";
// The detail's section of the commits related to the issue, and the mark of the one it was closed
// with (`IssueCommitItem.fixes`).
pub const issue_commits = "Commits";
pub const fixed_by = "Fixed by";
// The kind of what a reference of an issue's text read refers to (`Run.reference`), which a shell
// says before its words to accessibility and in its help: "Issue #40", "Commit 1a2b3c4".
pub const reference_issue = "Issue";
pub const reference_person = "Person";
pub const reference_path = "File";
pub const reference_commit = "Commit";
pub const no_issues_yet = "No issues yet";
pub const no_issue_selected = "No issue selected";
// The toolbar's button that opens the sheet New Issue (`issue.new.open`), the sheet's title and
// its button that writes it; a menu's item and the button of "No issues yet" that open it end in
// an ellipsis.
pub const new_issue = "New Issue";
pub const new_issue_ellipsis = "New Issue\u{2026}";
pub const create_issue = "Create Issue";
// The toolbar's button that syncs the issues with the remote (`issues.sync`), and its help.
pub const sync_issues = "Sync Issues";
pub const sync_issues_help = "Merge the issues of the remote, and push yours to it";
// The detail's button that begins the edit of the title or of the description
// (`issue.text.edit`) and the one that writes it (`issue.text.save`), and the choice of no
// milestone, no parent, no label and no blocker where one is picked.
pub const edit = "Edit";
pub const save = "Save";
pub const none = "None";
// The detail's buttons that write the comment "Add a comment" holds (`issue.comment`), close the
// issue selected (`issue.close`) and open a closed one again (`issue.reopen`).
pub const comment = "Comment";
pub const close_issue = "Close Issue";
pub const reopen_issue = "Reopen Issue";
// The commands that format an issue's text edited as rich text, in the Format menu and the bar of
// controls over the text: the kinds of its paragraph, its styles and its link, the field of the
// link's address and the button that applies it, and the labels of the bar and its pop-up button
// (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
pub const body = "Body";
pub const heading_1 = "Heading 1";
pub const heading_2 = "Heading 2";
pub const heading_3 = "Heading 3";
pub const bulleted_list = "Bulleted List";
pub const numbered_list = "Numbered List";
pub const checklist = "Checklist";
pub const quote = "Quote";
pub const code_block = "Code Block";
pub const bold = "Bold";
pub const italic = "Italic";
pub const strikethrough = "Strikethrough";
pub const code = "Code";
pub const add_link_ellipsis = "Add Link\u{2026}";
pub const add_link = "Add Link";
pub const link_address = "Address";
pub const paragraph_style = "Paragraph Style";
// The title of the pop-up button of a paragraph's style where the selection's paragraphs are of
// several, or of one it doesn't list, as a pane of the system shows a value that is mixed.
pub const mixed_paragraph_styles = "\u{2014}";
pub const format_bar = "Format";
// The commands of a table of an issue's text edited as rich text, in the Format menu's Table and in
// a cell's context menu (docs/adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md).
pub const table = "Table";
pub const insert_table = "Insert Table";
pub const add_row_above = "Add Row Above";
pub const add_row_below = "Add Row Below";
pub const add_column_before = "Add Column Before";
pub const add_column_after = "Add Column After";
pub const delete_row = "Delete Row";
pub const delete_column = "Delete Column";
pub const align_column_left = "Align Column Left";
pub const align_column_center = "Align Column Center";
pub const align_column_right = "Align Column Right";
// The titles of the sidebar's sections of the local branches (`Sidebar.branches`) and of the
// remotes' (`Sidebar.remoteBranches`)
// (docs/adr/index.md#0215).
pub const branches = "Branches";
pub const remote_branches = "Remote Branches";
// The title of the sidebar's group of the branches pinned (`Sidebar.pinnedBranches`), over Branches,
// and the items of a branch's menu that pin and unpin it (`branch.pin`, `branch.unpin`)
// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
pub const pinned = "Pinned";
pub const pin = "Pin";
pub const unpin = "Unpin";
// The submenu of a branch's menu and of the Branch menu that stacks it on another branch, whose
// first item is `none` (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub const parent_branch = "Parent Branch";
pub const restack = "Restack";
// Branch › Git-Flow, a submenu: the setup of git-flow, a branch of each kind started, and one
// finished, which the model names while the branch checked out is of a kind
// (docs/adr/0300-branches-follow-a-workflow.md).
pub const git_flow = "Git-Flow";
pub const set_up_git_flow_ellipsis = "Set Up Git-Flow\u{2026}";
pub const edit_git_flow_ellipsis = "Edit Git-Flow\u{2026}";
pub const start_feature_ellipsis = "Start Feature\u{2026}";
pub const start_bugfix_ellipsis = "Start Bugfix\u{2026}";
pub const start_release_ellipsis = "Start Release\u{2026}";
pub const start_hotfix_ellipsis = "Start Hotfix\u{2026}";
pub const finish_branch_ellipsis = "Finish Branch\u{2026}";

// The help of the toolbar's buttons: the current repository (`repositoryList.toggle`), the button of
// the remote's menu (`remoteMenu.toggle`) and the diff settings (`diffSettings.open`). The help of
// the remote's button names the remote and is its model's (`RemoteButton.help`).
pub const current_repository_help = "Switch to another repository, or add one";
pub const remote_menu_help = "More actions of the remote";
pub const diff_settings_help = "Change how diffs are shown";
// What VoiceOver says of the toolbar's buttons that show a symbol alone: the button of the remote's
// menu and the diff settings, in GitHub Desktop's words on macOS.
pub const remote_menu = "Push, pull, fetch options";
pub const diff_settings = "Diff Settings";

// The changes view: undoing the commit just made (`commit.undo`), and leaving amend mode
// (`amend.stop`), which the model words as `ChangesModel.amending`.
pub const undo = "Undo";
pub const cancel_amend = "Cancel Amend";

// The help of the button by the commit button that opens the menu of the options of the next commit
// (`commitOptions.open`). Its items and how many options are on are the models'
// (docs/adr/index.md#0171).
pub const commit_options_help = "Options of the next commit";

// The button under the commit's description that opens the menu of the commit templates
// (`commitTemplates.open`), its help, the item of git's template, which the menu lists first while
// git's `commit.template` names one, and the item that opens the settings at the pane Templates
// (`commitTemplates.edit`). GitDesk's templates are named by the settings
// (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
pub const commit_templates = "Templates";
pub const commit_templates_help = "Fill the message from a template";
pub const gits_template = "Git's Template";
pub const edit_templates_ellipsis = "Edit Templates\u{2026}";

// Commits moved by the keyboard in the history: the buttons drawn with the hint, which moves them
// to the place (`reorder.drop`) and which ends the move (`reorder.cancel`). The hint is the model's
// (`HistoryModel.moving`), and names no key
// (docs/adr/index.md#0184).
pub const move_here = "Move Here";
pub const cancel = "Cancel";

// The menus of the menu bar that are the app's (docs/adr/index.md#0098).
// The app menu, File, Edit, View, Window and Help are the platform's.
pub const repository_menu = "Repository";
pub const branch_menu = "Branch";
// The menu of the commit selected, after Branch, with the items of a commit's menu
// (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
pub const commit_menu = "Commit";
// The menu of the card the board has selected, after Commit, and the items it and a card's menu
// have: Move to, a submenu of the board's columns, and Move Up and Move Down within its column,
// each sending `issue.move` (docs/ux/macos-conventions.md, "A board of cards"). Move to is also
// the menu of the workflow state in the detail, and Issue › Move to offers the columns for the
// issue the list has selected too (`IssueDetails.workflowStates`).
pub const issue_menu = "Issue";
pub const move_to = "Move to";
pub const move_up = "Move Up";
pub const move_down = "Move Down";

// Items of the menus that open a dialog.
// File › New Repository… and Clone Repository… (`repository.create.open`, `repository.clone.open`),
// and the blank slate's buttons.
pub const new_repository_ellipsis = "New Repository\u{2026}";
/// The button of the dialogs that create and add a repository where the folder holds one GitDesk
/// knows: it opens that one.
pub const open_repository = "Open Repository";
pub const clone_repository_ellipsis = "Clone Repository\u{2026}";
pub const new_branch_ellipsis = "New Branch\u{2026}";
pub const discard_all_changes_ellipsis = "Discard All Changes\u{2026}";
// Branch › … (`branch.rename.open`, `branch.delete.open`), and the menu of a branch.
pub const rename_ellipsis = "Rename\u{2026}";
pub const delete_ellipsis = "Delete\u{2026}";
// Branch › … (`branch.merge.open`, `branch.squashMerge.open`, `branch.rebase.open`).
pub const merge_into_current_branch_ellipsis = "Merge into Current Branch\u{2026}";
pub const squash_and_merge_into_current_branch_ellipsis = "Squash and Merge into Current Branch\u{2026}";
pub const rebase_current_branch_ellipsis = "Rebase Current Branch\u{2026}";
// Repository › … (`repository.remove.open`, `worktree.new.open`, `repository.settings.open`).
pub const remove_ellipsis = "Remove\u{2026}";
pub const new_worktree_ellipsis = "New Worktree\u{2026}";
pub const repository_settings_ellipsis = "Repository Settings\u{2026}";
// Repository › Add Remote… and the button of the sidebar's group of the remotes (`remote.add.open`);
// the menu of a remote's row: Fetch {remote}, of its view model, Rename… (`rename_ellipsis`), Edit
// URL… and Remove…
// (`remove_ellipsis`) (`remote.rename.open`, `remote.editUrl.open`, `remote.remove.open`), which
// Repository › Remotes has for each remote.
pub const add_remote_ellipsis = "Add Remote\u{2026}";
pub const edit_url_ellipsis = "Edit URL\u{2026}";
pub const remotes = "Remotes";
// Repository › … for the repository open (`repository.alias.edit`, `repository.alias.remove`)
// (docs/adr/index.md#0172).
pub const edit_alias_ellipsis = "Edit Alias\u{2026}";
pub const remove_alias = "Remove Alias";
// The menu of a branch: checking the branch of the menu out (`branch.checkoutSelected`), which
// Branch › Check Out does with the words of the main views' models (`Chrome.checkoutSelected`), and
// checking it out in a new worktree (`branch.checkoutInWorktree`)
// (docs/adr/index.md#0215).
pub const check_out = "Check Out";
// Branch › Update from {default} while no main view's model words it (`Chrome.updateFromDefault`), as
// GitHub Desktop words it with no repository.
pub const update_from_default_branch = "Update from Default Branch";
// "Check Out" is a verb, as Apple's style writes it, where GitHub Desktop's menus write
// "Checkout" (docs/decisions.md).
pub const checkout_in_new_worktree_ellipsis = "Check Out in New Worktree\u{2026}";

// The toolbar's repository button (`repositoryList.toggle`): its caption, over the name of the
// repository open, which is the main views' model's (`Chrome.repository`)
// (docs/adr/index.md#0164).
pub const current_repository = "Current Repository";
// What the list of repositories says while its filter (`repositoryList.filter`, whose
// placeholder is `filter`) matches none of them (`RepositoryListModel.noneFound`), in GitHub
// Desktop's words (docs/decisions.md).
pub const no_repository_found = "Sorry, I can't find that repository";
// The header of the section of the repositories of no group, last, as GitHub Desktop names its last
// group; and the item that ends the list and opens the settings at the pane Repositories
// (`repositoryList.editGroups`) (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
pub const other_repositories = "Other";
pub const edit_groups_ellipsis = "Edit Groups\u{2026}";

// The marks of a branch's row of the sidebar: the default branch (`BranchRow.isDefault`), and a
// branch the remote doesn't have (`BranchRow.published` false)
// (docs/adr/index.md#0192).
pub const default_branch = "Default";
pub const not_published = "Not published";
// The marks of a local branch's row against the default branch, as Tower marks a branch: fully
// merged into it (`BranchRow.merged`), and without a commit for six months (`BranchRow.stale`)
// (docs/decisions.md).
pub const fully_merged = "Fully merged";
pub const stale = "Stale";
// The mark of a local branch's row whose parent, not the default branch, has commits it lacks
// (`BranchRow.behindParent`) (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub const behind_parent = "Behind parent";
// Branch › Review Branches… (`branch.review.open`): the dialog that lists the branches fully merged
// and stale, and deletes those picked, as Tower's Branches Review (docs/decisions.md).
pub const review_branches_ellipsis = "Review Branches\u{2026}";
// What VoiceOver says of the checkmark in the place of the symbol of a row of the sidebar: the
// branch checked out (`BranchRow.current`), and the worktree open (`WorktreeItem.current`).
pub const current_branch = "Current branch";
pub const current_worktree = "Current worktree";

// The worktrees: the marks of a row of the sidebar (`WorktreeItem.locked`, `WorktreeItem.prunable`).
// The button of the group that adds one is `new_worktree_ellipsis` (`worktree.new.open`), and the
// item of a row's menu that removes it `remove_ellipsis` (`worktree.remove`); the item that shows
// its folder names the platform's file manager (`worktree.showInFinder`).
pub const locked = "Locked";
pub const folder_missing = "Folder missing";
// The title of the sidebar's group of the worktrees (`Sidebar.worktrees`), and the first item of a
// row's menu, which switches to its worktree (`worktree.switch`)
// (docs/adr/index.md#0225).
pub const worktrees = "Worktrees";
pub const switch_to_worktree = "Switch to Worktree";

// The title of the sidebar's group of the submodules (`Sidebar.submodules`), and the marks of a
// row where it has not the commit recorded checked out (`SubmoduleItem.state`), "New commits" as
// `git status` words a submodule at another commit (docs/decisions.md).
pub const submodules = "Submodules";
pub const not_initialized = "Not initialized";
pub const new_commits = "New commits";
pub const submodule_conflicted = "Conflicted";
// The items of a submodule's menu: Update, as Tower's menu words it, which clones one not
// initialized and checks out the commit recorded (`submodule.update`), and the item that opens it
// in a window of its own (`submodule.open`).
pub const update_submodule = "Update";
pub const open_in_new_window = "Open in New Window";
// Repository › Add Submodule…, and the help of the button of the sidebar's group Submodules.
pub const add_submodule_ellipsis = "Add Submodule\u{2026}";

// Items of the menus that act at once.
// Repository › … (`remote.push`, `remote.pull`, `remote.fetch`, `remote.fetchAll`).
pub const push = "Push";
pub const pull = "Pull";
pub const fetch = "Fetch";
pub const fetch_all_remotes = "Fetch All Remotes";
// Branch › … (`changes.stashAll`, `branch.compare`), and the menu of a branch (`branch.copyName`).
pub const stash_all_changes = "Stash All Changes";
// Branch › … that write the changes included to a patch and apply one to the working tree
// (`changes.createPatch`, `changes.applyPatch`): the save panel and the open panel each opens are
// titled by these, and the open panel's button is worded so.
pub const create_patch_ellipsis = "Create Patch\u{2026}";
pub const apply_patch_ellipsis = "Apply Patch\u{2026}";
pub const create_patch = "Create Patch";
pub const apply_patch = "Apply Patch";
pub const apply_button = "Apply";
pub const compare_to_branch = "Compare to Branch";
pub const copy_branch_name = "Copy Branch Name";
// Repository › … for the repository open (`repository.openInEditor`, `repository.openInTerminal`,
// `repository.copyName`, `repository.copyPath`), with `open_in_editor` and `open_in_terminal`; the
// item that shows its folder names the platform's file manager (`repository.showInFinder`). Open
// With… opens it with a program the person picks in the shell's chooser (`repository.openWith`),
// in GitHub Desktop's words.
pub const copy_repository_name = "Copy Repository Name";
pub const copy_repository_path = "Copy Repository Path";
pub const open_with_ellipsis = "Open With\u{2026}";
// View › … (`repositoryList.open`, `diffSettings.open`). Its items of the areas are worded as the
// sidebar's rows are (`gd_Area_text`).
pub const show_repository_list = "Show Repository List";
pub const diff_settings_ellipsis = "Diff Settings\u{2026}";
// View › … of the history's options (`history.graph.toggle`, `history.order.set`), each checked
// while it is so, with Tower's words of its orders: by date, and the topology's, which keeps each
// branch's commits together.
pub const show_commit_graph = "Show Commit Graph";
pub const sort_commits_by_date = "Sort Commits by Date";
pub const sort_commits_by_topology = "Sort Commits by Topology";

// The menu of a commit. The item that deletes its tags names them and is its model's, and so is
// the one that moves commits (`commit.reorder`), which counts them; `reorder_commit` words it
// for one.
pub const amend_commit_ellipsis = "Amend Commit\u{2026}";
pub const reset_to_commit_ellipsis = "Reset to Commit\u{2026}";
pub const checkout_commit = "Check Out Commit";
pub const reorder_commit = "Reorder Commit";
// Tower's item, "Edit Commit Message", which asks for the message (`commit.editMessage`).
pub const edit_commit_message_ellipsis = "Edit Commit Message\u{2026}";
// The changes included committed as a `fixup!` or a `squash!` of the commit (`commit.createFixup`,
// `commit.createSquash`), and those of the branch folded in, Tower's "Autosquash"
// (`history.autosquash`).
pub const create_fixup_commit = "Create Fixup Commit";
pub const create_squash_commit = "Create Squash Commit";
pub const autosquash = "Autosquash";
pub const revert_changes_in_commit = "Revert Changes in Commit";
pub const create_branch_from_commit_ellipsis = "Create Branch from Commit\u{2026}";
pub const create_tag_ellipsis = "Create Tag\u{2026}";
pub const cherry_pick_commit_ellipsis = "Cherry-pick Commit\u{2026}";
pub const copy_sha = "Copy SHA";
pub const copy_tag = "Copy Tag";
// What a commit's and a branch's menus write to a file: the files as a ZIP, the commits as a patch,
// each in the save panel, which these title and whose button they word; the item that exports a
// tag's files names it and is its model's.
pub const export_as_zip_ellipsis = "Export as ZIP\u{2026}";
pub const save_as_patch_ellipsis = "Save as Patch\u{2026}";
pub const export_as_zip = "Export as ZIP";
pub const save_as_patch = "Save as Patch";
pub const export_button = "Export";
pub const save_button = "Save";

// The stash view (`stash.restore`, `stash.discard`).
pub const stashed_changes = "Stashed Changes";
pub const restore = "Restore";
pub const discard = "Discard";
pub const restore_explanation = "Restore will move your stashed files to the Changes list.";
// The menu of a changed file (`changes.file.stash`) and of a file of the stash
// (`stashFile.restore`).
pub const stash_file = "Stash File";
pub const restore_file = "Restore File";
// The menu of a changed file and Branch › … (`changes.stashChecked`).
pub const stash_checked_files = "Stash Checked Files";

// The banner's button of an operation that waits, or of conflicted files a command left, and View
// › View Conflicts…: each opens the conflicts dialog.
pub const view_conflicts_ellipsis = "View Conflicts\u{2026}";

// The conflicts dialog. Its title, the count of the files, the items that take one side, its
// buttons and the line under its rows are its model's; undoing a choice is `undo`.
pub const open_in_command_line_ellipsis = "Open in Command Line\u{2026}";

// The about dialog. Its name and version are its model's (`AboutModel`). Its buttons open the
// release notes and the third-party notices, each in a dialog titled as the button without its
// ellipsis.
pub const about_title = "About GitDesk";
pub const release_notes = "Release Notes";
pub const release_notes_ellipsis = "Release Notes\u{2026}";
pub const third_party_notices = "Third-Party Notices";
pub const third_party_notices_ellipsis = "Third-Party Notices\u{2026}";

// The items of the Help menu that open a page of the web (`help.open`): the help, which the
// guidelines make the menu's first item, and the issues, in GitHub Desktop's words on macOS. The
// addresses are the app core's (`requests.helpPage`).
pub const gitdesk_help = "GitDesk Help";
pub const report_issue_ellipsis = "Report Issue\u{2026}";
// The item of the Help menu that opens the window of the keyboard shortcuts, in GitHub Desktop's
// words on macOS, and the window's title. The shell lists the items of its menus with their keys
// in it, as its menus have them.
pub const show_keyboard_shortcuts = "Show Keyboard Shortcuts";
pub const keyboard_shortcuts = "Keyboard Shortcuts";

// The settings, whose panes are named by `SettingsPane.text`: the button that opens git's global
// config in another app, in title case and with its ellipsis, and the label of the confirmations'
// boxes. The choices of the editor and the terminal, with their words, are their model's
// (`FormDialogModel.editors`, `.terminals`, docs/adr/index.md#0207).
pub const edit_git_config = "Edit Your Global Git Config File\u{2026}";
pub const show_confirmation_before = "Show a confirmation dialog before";
// The buttons + and − under the list of the pane Templates, by what VoiceOver says of them and their
// help (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
pub const add_template = "Add Template";
pub const remove_template = "Remove Template";
// The pane Repositories: + and − under the list of the groups, the label of the repositories, and
// the item of a repository's pop-up button that puts it in no group
// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
pub const add_group = "Add Group";
pub const remove_group = "Remove Group";
pub const group_repositories = "Repositories";
pub const no_group = "None";
// The button under the pop-ups of the diff and the merge tool that opens the sheet Custom Tools
// (`customTools.open`), and the buttons + and − under its list and Done, which closes it
// (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md). Its title, which names its
// list too, is `custom_tools`.
pub const custom_tools = "Custom Tools";
pub const custom_tools_ellipsis = custom_tools ++ "\u{2026}";
pub const add_tool = "Add Tool";
pub const remove_tool = "Remove Tool";
pub const done = "Done";

// The menu of a changed file. The item that ignores its extension is the view model's.
pub const discard_changes = "Discard Changes\u{2026}";
// Branch › the item that ignores the extension of the changed file selected, while none with one
// is: the changes' model names the extension otherwise (`ChangesModel.ignoreExtension`)
// (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
pub const ignore_extension_of_selected = "Ignore All Files of Its Extension (Add to .gitignore)";
// Branch › the items that track the changed file selected with Git LFS, and every file of its
// extension, while none is, or none with an extension: the changes' model words them otherwise
// (`ChangesModel.lfs`, `ChangesModel.lfsExtension`).
pub const track_with_git_lfs = "Track with Git LFS";
pub const lfs_extension_of_selected = "Track All Files of Its Extension with Git LFS";
// File › the item that opens the file selected in the editor, named apart from Repository › Open
// in Editor, which opens the repository's folder. Its neighbours that reveal the file and open it
// with the default program name the platform's file manager, and are the shell's words.
pub const open_file_in_editor = "Open File in Editor";
// A file's menu and File: the items that compare the file in the diff tool the settings name
// (`file.openInDiffTool`); the button of a conflicted file of the conflicts dialog that merges it
// in the merge tool they name, which opens another app (`conflict.openInMergeTool`), in Tower's
// words (docs/decisions.md).
pub const open_in_diff_tool = "Open in Diff Tool";
pub const open_file_in_diff_tool = "Open File in Diff Tool";
pub const open_in_merge_tool_ellipsis = "Open in Merge Tool\u{2026}";
// Commit › the item that deletes the tags of the commit selected, while it has none or none is
// selected: `HistoryModel.deleteTag` names them otherwise.
pub const delete_tag = "Delete Tag";

// The menu of a diff's gutter: the item that discards the hunk (`diff.hunk.discard`). The one that
// discards the lines counts them and is its model's.
pub const discard_hunk_ellipsis = "Discard Hunk\u{2026}";

// The menu of a diff's text, and View in the menu bar: the items that show the whole file
// (`diff.expandWholeFile`) and hide again what it showed (`diff.collapseExpanded`), in GitHub
// Desktop's words. Copy and Select All are the platform's.
pub const expand_whole_file = "Expand Whole File";
pub const collapse_expanded_lines = "Collapse Expanded Lines";

// The history: the help of the mark of a merge commit (`CommitInfo.merge`), the help of the mark
// of a commit not pushed (`CommitInfo.unpushed`), in GitHub Desktop's words. What VoiceOver says
// of the button by a comparison's merge button that opens the menu of its strategies
// (`mergeStrategyMenu.open`), a symbol alone, is GitHub Desktop's. The item that ends a comparison
// (`compare.clear`) in the list of the branches to compare with, and in the submenu that stands
// for its button in the toolbar's overflow menu.
pub const merge_commit_help = "A merge commit: it has more than one parent";
pub const unpushed_commit_help = "This commit has not been pushed to the remote repository";
pub const end_comparison_item = "End Comparison";
// What the list of the branches to compare with says while its filter (`compareList.filter`)
// matches none of them (`CompareListModel.noneFound`), in GitHub Desktop's words.
pub const no_branch_found = "Sorry, I can't find that branch";
pub const merge_options = "Merge options";
// The placeholder of the history's search field (`history.search`), which says what it searches.
pub const search_history = "Search by message or SHA";
// The item of a file's menu that lists the commits that changed it (`file.history`), and the
// button over that list that lists every commit again (`fileHistory.end`).
pub const show_file_history = "Show File History";
pub const show_all_commits = "Show All Commits";
// What ends the list of one person's commits (`history.author.clear`): the help and the label of
// the button of its filter.
pub const show_everyones_commits = "Show Everyone's Commits";
// The item of a commit's menu that shows the files as they were at it (`commit.viewFiles`), and
// the button over them that shows HEAD's again (`files.end`).
pub const view_repository_at_commit = "View Repository at Commit";
pub const show_current_files = "Show Current Files";
pub const ignore_file = "Ignore File (Add to .gitignore)";
pub const open_in_editor = "Open in Editor";
/// The button of a conflicted file of the conflicts dialog, which opens another app.
pub const open_in_editor_ellipsis = "Open in Editor\u{2026}";
pub const copy_path = "Copy File Path";
pub const copy_relative_path = "Copy Relative File Path";

// The diff settings. A layout's text is its case's (`Layout.text`).
pub const whitespace = "Whitespace";
pub const hide_whitespace = "Hide Whitespace";
pub const diff_display = "Diff display";
