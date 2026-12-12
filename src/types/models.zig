//! The view models: what each view renders, with the items of its lists and menus, as the app
//! core words them. The view models of a diff and its rows are the diff's (diff.zig).

const status = @import("status.zig");
const diff = @import("diff.zig");
const params = @import("params.zig");
const settings = @import("settings.zig");
const state = @import("state.zig");
const issues = @import("issues.zig");
const IssueState = issues.IssueState;
const IssuesLayout = issues.IssuesLayout;
const Document = @import("documents.zig").Document;
const ReferenceKind = @import("documents.zig").ReferenceKind;
const CommitInfo = status.CommitInfo;
const CommitOrder = status.CommitOrder;
const ChangeKind = status.ChangeKind;
const Inclusion = diff.Inclusion;
const DiffArea = diff.DiffArea;
const TextSpan = diff.TextSpan;
const FilterOption = params.FilterOption;
const Area = params.Area;
const MaybeSha = params.MaybeSha;
const CommitOption = params.CommitOption;
const CompletionField = params.CompletionField;
const MergeStrategy = params.MergeStrategy;
const LeaveOrBring = params.LeaveOrBring;
const SettingsPane = settings.SettingsPane;
const ProgramChoice = settings.ProgramChoice;
const RemoteAction = state.RemoteAction;

/// A concurrent request failed, and no dialog says so. Which call failed, and
/// with which error, the app core keeps (`Failure`, src/app/notices.zig).
pub const Notice = struct {
    /// What failed and why, in the app's words: "Couldn't load the diff: …".
    text: []const u8,
};

/// The remote's button of the toolbar, as the model of a main view carries it
/// (docs/adr/index.md#0096).
pub const RemoteButton = struct {
    /// What a click does once no call of the remote runs; `remote.primary` is offered while none does.
    action: RemoteAction,
    /// A call of the remote runs: the title says which.
    busy: bool,
    /// "Fetch origin", "Push origin", "Publish branch", "Pushing to origin".
    title: []const u8,
    /// When the repository was last fetched, in words, worded as a commit's time is: "Last fetched
    /// 5 minutes ago", "Never fetched"; null without a remote
    /// (docs/adr/index.md#0152).
    fetched: ?[]const u8 = null,
    /// The commits the branch has that its upstream hasn't, and its upstream has that the branch
    /// hasn't, in words: "2↑ 1↓"; null while both are 0.
    badge: ?[]const u8 = null,
    /// What a click does, as the button's help: "Push 2 commits to origin", "Publish this branch
    /// to origin"; "Hang on…" while a call of the remote runs.
    help: []const u8,
    /// The button of the menu under it is shown: false without a remote, where the menu has no
    /// item to offer (docs/adr/index.md#0104).
    hasMenu: bool,
};

/// An item of a menu whose words have values in them.
pub const MenuItem = struct {
    title: []const u8,
    /// What the item does, in words; null for nothing.
    description: ?[]const u8 = null,
};

/// The view model of the menu under the remote's button. An item is there while the event offers
/// its action: `remote.fetch`, `remote.forcePush`.
pub const RemoteMenuModel = struct {
    /// "Fetch origin", "Fetch the latest changes from origin".
    fetch: MenuItem,
    /// "Force push origin", "Overwrite any changes on origin with your local changes".
    forcePush: MenuItem,
};

/// The view model of the menu of a remote's row. Its other items are texts of the machine.
pub const RemoteContextMenuModel = struct {
    /// Its item that fetches the remote, which names it: "Fetch upstream" (`remote.fetchRemote`).
    fetch: []const u8,
};

/// A choice of the editor, the terminal or a diff or merge tool, as the settings list it: "Default",
/// or "None" of a tool, first, then the programs the shell or the executor of the tools found, and
/// a program the settings name that it didn't find.
pub const ProgramItem = struct {
    /// What picking it sets the field to.
    choice: ProgramChoice,
    /// "Default", "None", or what the system calls the program; for one that wasn't found, the
    /// name the settings kept with it.
    name: []const u8,
    /// The mark of a program the settings name that the shell didn't find, "Not found"; null for
    /// the others.
    mark: ?[]const u8 = null,
    /// The form holds it.
    chosen: bool = false,
};

/// A changed file, as the list of the changes shows it. Its path is the folder and the name
/// (docs/adr/index.md#0103).
pub const FileChange = struct {
    path: []const u8,
    /// The folder it is in, with the slash after it: `docs/`; null at the top of the working tree.
    folder: ?[]const u8 = null,
    /// Its name without the folder: `notes.txt`.
    name: []const u8,
    kind: ChangeKind,
    /// How much of its changes the next commit includes, as its checkbox shows it: all, some
    /// lines, or none (docs/adr/index.md#0112,
    /// docs/adr/index.md#0194).
    inclusion: Inclusion = .all,
    selected: bool,
};

/// The view model of the menu of a changed file.
pub const ChangedFileMenuModel = struct {
    /// The item that ignores every file of the file's extension, in words:
    /// "Ignore All *.txt Files (Add to .gitignore)". Null for a file without
    /// one, which the menu doesn't offer to ignore by its extension.
    ignoreExtension: ?[]const u8 = null,
    /// The item that tracks the file with Git LFS, "Track with Git LFS", or "Untrack from Git LFS"
    /// where `.gitattributes` tracks it by its name.
    lfs: []const u8 = "",
    /// The item that tracks every file of its extension with Git LFS: "Track All *.psd Files with
    /// Git LFS", or "Untrack All *.psd Files from Git LFS" where `.gitattributes` tracks them. Null
    /// for a file without one.
    lfsExtension: ?[]const u8 = null,
};

/// An operation that waits to be continued, or conflicted files a command left.
pub const Banner = struct {
    /// What waits and what is left to do, in words: "Resolve 2 conflicted
    /// files to continue the merge".
    text: []const u8,
};

/// Which changed files the next commit includes, as the checkbox that
/// includes them all shows it: every one whole, none, or some files or lines.
pub const IncludeAll = enum { on, off, mixed };

/// An option of the filter as its popover offers it.
pub const FilterChoice = struct {
    option: FilterOption,
    /// Its words with how many changed files of the working tree it holds for, counted without
    /// the filter: "New files (3)".
    title: []const u8,
    on: bool,
};

/// The view model of `ChangesFilterPopover`: the options of the filter, in the order of
/// `FilterOption`. The button under it that opens it reads `ChangesModel.filterOptionOn` of the
/// same event.
pub const ChangesFilterModel = struct {
    options: []const FilterChoice,
};

/// A row of the sidebar.
pub const AreaItem = struct {
    area: Area,
    /// The main view shown is this area's.
    selected: bool,
    /// The count beside the title, in words: "12" changed files; null for none.
    badge: ?[]const u8 = null,
};

/// The rows of the sidebar, in order; an area that is not listed has no row. A main view's model
/// carries it in its `Chrome`, beside the toolbar: Changes and History while a repository is open,
/// Stashed Changes while the current branch has a stash, and none while no repository is open.
pub const Sidebar = struct {
    areas: []const AreaItem,
    /// The repository open, by its path as the list of repositories holds it, whichever of its
    /// worktrees is open: what a shell keeps of the rows, the folders open, it keeps for it
    /// (docs/adr/index.md#0215). Null while none is open.
    repository: ?[]const u8 = null,
    /// The group Pinned (`texts.pinned`) over Branches: the local branches pinned, flat, each a row
    /// of kind `branch` titled by its whole name, in the order of their names; empty while the
    /// repository open has none pinned, and while none is open
    /// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
    pinnedBranches: []const BranchRow = &.{},
    /// The section Branches (`texts.branches`): the local branches as a tree, a name split at each
    /// `/` into folders, but those pinned, and a folder that would hold only those; empty while no
    /// repository is open
    /// (docs/adr/index.md#0215).
    branches: []const BranchRow = &.{},
    /// The section Remote Branches (`texts.remote_branches`): a row for each remote, and under it
    /// its branches known as a tree, as `branches` has the local ones; empty while no repository is
    /// open (ADR 0215). A remote's row has a menu (`remote.contextMenu`).
    remoteBranches: []const BranchRow = &.{},
    /// The group Worktrees (`texts.worktrees`) under the branches: the worktrees of the repository
    /// open, in the status's order, the main one first, the one open `current`; empty while the
    /// repository has only the one it was opened in, and while none is open
    /// (docs/adr/index.md#0225).
    worktrees: []const WorktreeItem = &.{},
    /// The group Submodules (`texts.submodules`) under the worktrees: the submodules of the working
    /// tree open, in the status's order; empty while it has none, and while none is open, as
    /// Tower's sidebar lists them (docs/decisions.md).
    submodules: []const SubmoduleItem = &.{},
    /// The group Milestones (`texts.milestones`) under the areas: the open milestones of the
    /// repository open, by their names, once its issues were read; empty before, and while none is
    /// open (docs/adr/0286-issues-are-an-area-of-the-window.md).
    milestones: []const MilestoneItem = &.{},
    /// The parts of the sidebar View shows or hides, each with whether it is shown, which checks
    /// its item there; empty while no repository is open (docs/decisions.md).
    sections: []const SidebarSectionItem = &.{},
    /// What the rows are, as a number: the same in two events of a window only where the
    /// repository, each area and its badge, the sections shown, and every field of the rows of
    /// `pinnedBranches`, `branches`,
    /// `remoteBranches`, `worktrees`, `submodules` and `milestones` but which is selected are the same, so a
    /// shell that holds the rows reads them again only where it differs. Which area or milestone
    /// is selected is not in it: a shell reads the areas and the milestones, which are few, in
    /// every event (`view_models.sidebarKey`).
    rowsKey: u64,
};

/// A part of the sidebar View shows or hides, and whether it is shown, which checks its item.
pub const SidebarSectionItem = struct {
    section: settings.SidebarSection,
    shown: bool,
};

/// A milestone as a row of the sidebar shows it: a click sends `milestone.select` with its id.
pub const MilestoneItem = struct {
    id: []const u8,
    name: []const u8,
    /// How many of its issues are done, of how many, as `Milestone.done` and `Milestone.total`
    /// count them, and in words: "3/9".
    done: u32,
    total: u32,
    progress: []const u8,
    /// The list of issues shows this milestone's alone.
    selected: bool,
};

pub const BranchRowKind = enum { remote, folder, branch };

/// A row of a section of branches, in the order they show, a remote or a folder before what it
/// holds. The rows of a section are in the order of their full refs, byte by byte, as git sorts
/// refs: a folder stands where its first branch would, and its branches follow it together.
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
    /// The local branch is checked out in the working tree open: the row is marked. A detached
    /// HEAD marks no row.
    current: bool = false,
    /// Marked "Default" (`texts.default_branch`): the default branch, as `BranchItem.isDefault`;
    /// in Remote Branches, the branch the remote's HEAD names.
    isDefault: bool = false,
    /// Marked "Not published" (`texts.not_published`) where false; true for every other row.
    published: bool = true,
    /// Marked "Fully merged" (`texts.fully_merged`): the local branch is fully merged into the
    /// default one (`BranchTip.merged`) (docs/decisions.md).
    merged: bool = false,
    /// Marked "Stale" (`texts.stale`): the local branch's tip was committed six months or more
    /// before the model's time, as Tower marks a branch stale (docs/decisions.md).
    stale: bool = false,
    /// Marked "Behind parent" (`texts.behind_parent`): the branch the local branch is stacked on, if
    /// not the default one, has commits it lacks (`BranchTip.behindParent`)
    /// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    behindParent: bool = false,
    /// Another worktree of the repository has the local branch checked out, in words: "In wt-1",
    /// the last part of its folder, as the worktree list names it.
    worktree: ?[]const u8 = null,
    /// The local branch that tracks the remote's branch, in words: "Tracked by feature".
    trackedBy: ?[]const u8 = null,
    /// The history shows this branch.
    selected: bool = false,
};

/// What frames a main view of a repository, which the model of each of the three carries as its
/// `chrome`: the rows of the sidebar, the toolbar's buttons and the items of the Branch menu that
/// name a branch (docs/adr/index.md#0096).
pub const Chrome = struct {
    /// The rows of the sidebar, the main view's own area among them.
    sidebar: Sidebar,
    /// The repository that is open, by the name the list of repositories gives it: its alias, or
    /// the last part of its path. The toolbar's repository button shows it
    /// (docs/adr/index.md#0164).
    /// Null while none is open: after the current one was removed, until another opens; the
    /// button is shown all the same, and opens the list.
    repository: ?[]const u8 = null,
    remote: RemoteButton,
    /// The item of the Branch menu that merges the default branch into the current one, which
    /// names it: "Update from main" (docs/adr/index.md#0123).
    updateFromDefault: []const u8,
    /// Branch › Check Out (`branch.checkoutSelected`), which names the branch the history shows:
    /// "Check Out feature/login", of a remote's "Check Out origin/feature/login", or "Check Out
    /// Branch" while it shows none
    /// (docs/adr/index.md#0215).
    checkoutSelected: []const u8 = "",
    /// The items of Branch › Parent Branch, for the branch checked out; none on no branch
    /// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    parentBranches: []const BranchParentItem = &.{},
    /// Branch › Git-Flow › Finish of the branch checked out, which names it: "Finish Feature
    /// “login”…"; null where it is of no kind of git-flow's
    /// (docs/adr/0300-branches-follow-a-workflow.md).
    gitFlowFinish: ?[]const u8 = null,
    /// The items of Repository › Remotes: the remotes of the repository open, by their names, in
    /// the status's order, each of which `remote.rename.open`, `remote.editUrl.open` and
    /// `remote.remove.open` carry; empty while it has none, and while none is open.
    remotes: []const []const u8 = &.{},
};

pub const ChangesModel = struct {
    notice: ?Notice = null,
    chrome: Chrome,
    /// Branch › Ignore All *.txt Files (Add to .gitignore), which names the extension of the
    /// changed file selected; null while no changed file with one is, and the item says
    /// `ignore_extension_of_selected`
    /// (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
    ignoreExtension: ?[]const u8 = null,
    /// Branch › the items that track the changed file selected with Git LFS, and every file of its
    /// extension, as its menu words them (`ChangedFileMenuModel`); null while no changed file is
    /// selected, or none with an extension, and the items say `track_with_git_lfs` and
    /// `lfs_extension_of_selected`.
    lfs: ?[]const u8 = null,
    lfsExtension: ?[]const u8 = null,
    /// Which branch the changes are on, in words: "Branch: main", "Rebasing topic" while a rebase of
    /// it waits, "On 4e99f16" on no branch.
    branchLabel: ?[]const u8 = null,
    /// The changed files the filter shows.
    files: ?[]const FileChange = null,
    /// How many files changed, in words, and how many of them show while the filter hides some:
    /// "12 changed files", "3 of 12 changed files".
    filesLabel: []const u8,
    /// The text of the filter, which the field shows.
    filter: []const u8 = "",
    /// An option of the filter is on, as the button that opens its popover shows it.
    filterOptionOn: bool = false,
    /// Why no file shows while the working tree has changes and the filter hides them all, in
    /// words: "None of the 12 changed files matches the filter". `changes.filter.clear` is
    /// offered meanwhile.
    filterHidesAll: ?[]const u8 = null,
    /// Whether the next commit includes every changed file that shows, none or some; off
    /// when none shows.
    includeAll: IncludeAll,
    diff: DiffArea,
    /// The title of the commit button: what a click commits, and where to.
    commitButton: []const u8,
    /// The options of the next commit that are on, which the button of their menu shows by the
    /// commit button (docs/adr/index.md#0171).
    commitOptions: CommitOptionsOn = .{},
    /// What the commit form amends while amend mode is on, in words: "Amending: Fix it"; null
    /// otherwise. `amend.stop` is offered meanwhile, and its control is worded `cancel_amend`.
    amending: ?[]const u8 = null,
    /// The commit just made, while it can be undone, in words: "Committed: Fix it".
    lastCommit: ?[]const u8 = null,
    banner: ?Banner = null,
    /// The list under the caret of a field of the commit form, of what completes the word being
    /// typed there; null while none shows (docs/decisions.md).
    completion: ?Completion = null,
    /// What the summary and the description say of the prefixes they complete: an issue, a commit
    /// and a changed file.
    completionHelp: CompletionHelp,
    /// The placeholders of the summary and of the description as the form holds them, in their
    /// order, which a shell draws as pills
    /// (docs/adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md).
    summaryPlaceholders: []const Placeholder = &.{},
    descriptionPlaceholders: []const Placeholder = &.{},
    /// The placeholder a shell selects, with the focus in its field, after a template that holds
    /// one was picked; null where none is to be.
    selectPlaceholder: ?PlaceholderSelection = null,
};

/// A placeholder of a text, `<#name#>`: `<#` and `#>` on one line, with a name between them that
/// is not empty and holds neither, which the person fills in or removes, as Xcode's are
/// (docs/adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md).
pub const Placeholder = struct {
    /// Its bytes in the text, from its `<#` to after its `#>`, as each span of a text the core
    /// sends counts them: a shell that counts in UTF-16 turns them into its own offsets.
    span: TextSpan,
    /// What is between its marks, which a pill shows alone: "optional scope".
    name: []const u8,
};

/// A field of the commit form that holds placeholders.
pub const CommitMessageField = enum { summary, description };

/// The placeholder a shell selects after a template was picked: the field it is in, which takes
/// the focus, and its place among that field's placeholders. It stays while the form holds what
/// the pick set; a shell follows it once, the first time it sees its `pick`.
pub const PlaceholderSelection = struct {
    field: CommitMessageField,
    place: u32,
    /// Which pick of the window it follows: a later pick has a higher number, the same template
    /// picked again too.
    pick: u64,
};

/// What a row of a completion list stands for: `keyword` a closing word before an issue, "Closes #".
pub const CompletionKind = enum { issue, commit, file, person, keyword };

/// What the fields of a view that complete a word say of the prefixes they take, each prefix of
/// the field's and no other: a legend the shell shows by the fields, and a sentence, its tooltip
/// and the fields' help for VoiceOver.
pub const CompletionHelp = struct {
    /// Each prefix with its word, in the order the fields take them: `#` issue, `c:` commit.
    legend: []const CompletionPrefix,
    /// "Type # to complete an issue, c: a commit or \ a changed file".
    sentence: []const u8,
};

/// A prefix of the legend of `CompletionHelp`, which the shell draws as a key, and its word.
pub const CompletionPrefix = struct {
    /// "#", "c:", "\".
    prefix: []const u8,
    /// What it completes: "issue".
    word: []const u8,
};

/// What completes the word at the caret of a field of a view's form, as the shell reported it last
/// (`commit.complete`, `issue.complete`, `issue.new.complete`): after `#` an issue, after `c:` a
/// commit of the current branch, in the commit form after `\` a changed file, and in an issue's
/// text after `@` a person, the word starting the text, a line, or after a space or a tab.
pub const Completion = struct {
    /// The field the caret is in.
    completionField: CompletionField,
    /// The word at the end of the text before the caret, its trigger with it, which a row
    /// replaces: "#wor".
    word: []const u8,
    /// What completes it, the closest first, 25 at most, as GitHub Desktop lists them; never
    /// empty.
    items: []const CompletionItem,
};

pub const CompletionItem = struct {
    kind: CompletionKind,
    /// What the row inserts in place of the word: an issue as a commit's message links it ("#40",
    /// "gh#40", "#2c41cac"), a commit's short sha, a changed file's path, a person's login on the default
    /// mirror's forge ("@ada"), else their name, else their e-mail address, a closing word and its
    /// `#` ("Closes #").
    insert: []const u8,
    /// What the row says after it: an issue's title, a commit's summary, what a closing word does;
    /// of a person what the insert doesn't say, their name and e-mail address after a login ("Ada
    /// Lovelace <ada@example.com>"), their e-mail address after their name; empty for a file and
    /// a person inserted by their e-mail address.
    detail: []const u8,
    /// Whether a space follows what the row inserts: none after a closing word, so that the list of
    /// the issues opens at once after its `#`.
    spaced: bool = true,
    /// Whether what the row inserts is code: a path in an issue's text, which the editor sets as a
    /// code span, the Markdown keeps byte for byte, whatever spaces or markup the path holds.
    code: bool = false,
};

pub const CommitList = struct {
    loaded: u32,
    /// The first page; slice reads the others.
    items: []const CommitInfo,
    /// What the rows of the list `commits` are made of, as a number: the same in two events of a
    /// window only where every row loaded is the same, so a shell that holds the rows read reads
    /// them again only where it differs. Rows that are the same may have another one, where a
    /// minute passed or the history of a comparison changed. It is made of what `listed` makes
    /// the rows of: the commits listed and those of the history, every field of each, the commits
    /// selected, whether the repository has a remote, the tags that wait for a push, whether a
    /// comparison or another branch is shown, and the model's time (`view_models.commitsKey`).
    rowsKey: u64,
};

pub const CompareTab = enum { ahead, behind };

/// The comparison of the current branch with another, as the history shows it
/// (docs/adr/index.md#0116). While one is shown, the
/// history's list `commits` holds the commits of the tab shown.
pub const Compare = struct {
    comparing: bool,
    /// The branch compared with.
    compareBranch: ?[]const u8 = null,
    tab: CompareTab,
    /// The branches to compare with, every one but the current, as the branch list has them.
    branches: []const BranchItem = &.{},
    /// The title of the button that opens the list of the branches to compare with
    /// (`compareList.toggle`): "Compare: topic" while the branch `topic` is compared, "Compare"
    /// while none is.
    title: []const u8 = "",
    /// The tabs, with their counts: "Ahead (1)", "Behind (2)"; null while nothing is compared.
    aheadLabel: ?[]const u8 = null,
    behindLabel: ?[]const u8 = null,
    /// What the tab shown says while it lists no commit: "Your branch is up to date with the
    /// compared branch (main)"; null while it lists some, or nothing is compared.
    empty: ?[]const u8 = null,
    /// The button that brings the compared branch into the current one, as the strategy picked
    /// says it: "Create a merge commit".
    mergeButton: []const u8 = "",
    /// What it does: "This will merge 2 commits from feature-x into main", or "There will be 1
    /// conflicted file when merging feature-x into main"; null while it would bring nothing, and
    /// `compare.merge` is not offered.
    mergeStatus: ?[]const u8 = null,
    /// What git foresees of it, which the symbol before `mergeStatus` shows; null where it
    /// foresees nothing.
    mergePreview: ?MergePreview = null,
};

/// The view model of the list of the branches to compare with, which the history's button of the
/// comparison opens (`compareList.toggle`).
pub const CompareListModel = struct {
    /// The branches to compare with the filter shows: every one but the current while it has no
    /// text, else those whose name it matches, the closest first.
    branches: []const BranchItem = &.{},
    /// The branch compared, while one is.
    compared: ?[]const u8 = null,
    /// The text of the filter, which `compareList.filter` sets; empty for none.
    filter: []const u8 = "",
    /// The filter has a text that matches no branch: the list says so in the machine's words,
    /// "Sorry, I can't find that branch" (`texts.no_branch_found`).
    noneFound: bool = false,
};

/// What git foresees of a merge or a rebase of a branch picked, before it starts, as GitHub
/// Desktop's `ComputedAction` (docs/decisions.md, "A merge says beforehand whether it conflicts").
pub const MergePreview = enum {
    /// git is working it out: "Checking for ability to merge automatically…".
    loading,
    /// It brings the commits without a conflict.
    clean,
    /// Files will conflict.
    conflicts,
    /// It can't be done: the branches have no commit in common.
    unrelated,
};

pub const HistoryModel = struct {
    notice: ?Notice = null,
    chrome: Chrome,
    /// The items of the menu Commit whose words have values, for the commits selected, as the
    /// menu of a commit words them for its commit: Reorder counts the commits it moves, "Reorder
    /// Commit" with none or one selected, "Reorder 3 Commits…"; the item that deletes the tags of
    /// the one commit selected names them, and is null while it has none, or none or several are
    /// selected (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
    reorder: []const u8,
    deleteTag: ?[]const u8 = null,
    /// What the list lists, by name: the branch the sidebar selected, or of History the current
    /// branch, or for a detached HEAD "Detached at 4e99f16"
    /// (docs/adr/index.md#0215).
    title: []const u8 = "",
    /// The commits the list shows: the history of the current branch, of the branch the sidebar
    /// selected, or while a comparison is shown the commits of its tab, or those a search found.
    /// Null while the first page of the branch selected loads, or of a search.
    commits: ?CommitList = null,
    /// How many lanes the graph of the commits listed has, the most a row of it reaches: the
    /// width of the column a shell draws it in. 0 while no graph is drawn: the graph is off, or
    /// the list is no whole history, a search's, a file's or a comparison's.
    graphLanes: u32 = 0,
    /// The graph is on (View › Show Commit Graph), and the commits' order, as View has them
    /// (docs/decisions.md, "The graph of the history").
    showsGraph: bool = true,
    order: CommitOrder = .date,
    /// How many commits the list shows, in words: "70 commits" of the history, or of the tab of the
    /// comparison shown (docs/adr/index.md#0144);
    /// "Loading…" while the first page of the branch selected loads; of a search, how many commits
    /// it found, "2 commits found", or "No commits found"; while the list shows one person's
    /// commits, "2 commits by Ada Lovelace", or "No commits by Ada Lovelace".
    commitsLabel: []const u8,
    /// The text of the search field, which `history.search` sets: while it holds one, the list
    /// shows the commits the search found, of the whole history listed; empty for none.
    search: []const u8 = "",
    /// While the list shows the commits that changed a file, its renames followed (`file.history`),
    /// what it is the history of: "History of src/app.zig", over the button that ends it
    /// (`fileHistory.end`); null while it shows every commit. One commit selected shows the diff of
    /// that file alone, and no list of its files.
    fileHistory: ?[]const u8 = null,
    /// While the list shows the commits of one person, their author (`history.author`), who it
    /// names: "Commits by Ada Lovelace", by the name of their commits found or loaded, else by the
    /// e-mail address asked for, which `history.author.clear` ends; null while it shows everyone's. It
    /// holds with the search's text and a file's history, and lists the commits each finds.
    authorFilter: ?[]const u8 = null,
    compare: ?Compare = null,
    /// The commit selected, when it is one and the list shows it.
    commit: ?CommitDetails = null,
    /// The files the selected commits change, as their diff without a file read them; null while
    /// the list doesn't show every commit selected, as are `filesLabel` and the diff.
    files: ?[]const CommittedFile = null,
    /// How many, in words: "3 changed files"; null while no commit is selected.
    filesLabel: ?[]const u8 = null,
    /// The diff of the selected file of the selected commits, or why there is none.
    diff: DiffArea,
    /// The commits moved by the keyboard and where they would go, while a move goes on; null
    /// otherwise.
    moving: ?Moving = null,
    /// The bar over the commits while the history shows the current branch and it is behind its
    /// parent, with the button Restack (`branch.restack`); null otherwise.
    behindParent: ?BehindParentBar = null,
};

/// The bar over the history of a branch behind its parent
/// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub const BehindParentBar = struct {
    /// "feature/ui is 2 commits behind its parent feature/api."
    text: []const u8,
};

/// Commits moved by the keyboard in the history: the app core holds which and where, and a shell
/// draws the place and the hint
/// (docs/adr/index.md#0184).
pub const Moving = struct {
    /// The commits moved, newest first.
    shas: []const []const u8,
    /// Where they would go, as a drop into the list has it: right before the commit `sha`, so just
    /// under its row, or at the newest end, over the first row, without one. A shell draws it as
    /// the line a drag shows.
    place: MaybeSha,
    /// What is moved, in words: "Moving: Fix it", "Moving 3 commits". The buttons drawn with it
    /// are worded `move_here` (`reorder.drop`) and `cancel` (`reorder.cancel`).
    hint: []const u8,
};

/// A file of the selected commits or of the stash.
pub const CommittedFile = struct {
    path: []const u8,
    /// The folder it is in, with the slash after it; null at the top of the working tree.
    folder: ?[]const u8 = null,
    /// Its name without the folder.
    name: []const u8,
    kind: ChangeKind,
    /// Its diff is the one shown.
    selected: bool,
};

/// The commit selected in the history, as its details show it.
pub const CommitDetails = struct {
    sha: []const u8,
    /// The first characters of the sha.
    shortSha: []const u8,
    summary: []const u8,
    description: ?[]const u8 = null,
    /// The summary and the description as a shell draws them: in parts, text and the links in it,
    /// which make the whole text but for an address of an issue shown as its number; the
    /// description's are empty where it has none (`MessagePart`).
    summaryParts: []const MessagePart = &.{},
    descriptionParts: []const MessagePart = &.{},
    /// The button that shows the whole description or collapses it again, as GitHub Desktop's
    /// expander does: null while the description, collapsed, fits the box it is drawn in, which a
    /// shell measures and reports with `commitDescription.measured`, and where there is none.
    /// Collapsed, a shell draws the description in a box of a few lines that scrolls; expanded,
    /// whole. Selecting other commits collapses it.
    toggle: ?DescriptionToggle = null,
    /// The author's name and email apart, and the initials of the name, for an avatar
    /// (docs/adr/index.md#0105); null where the
    /// history doesn't know the author, and the initials where the name is blank.
    authorName: ?[]const u8 = null,
    authorEmail: ?[]const u8 = null,
    initials: ?[]const u8 = null,
    /// When it was written, in the author's time zone: "2026-11-17 14:03 +0100".
    date: ?[]const u8 = null,
    tags: []const []const u8,
    /// Its signature, as git checked it; null for a commit that is not signed, and until the
    /// diff of the commit without a file was read (docs/decisions.md).
    signature: ?SignatureLine = null,
};

/// A commit's signature as its details show it: a mark of how it stands, and words.
pub const SignatureLine = struct {
    standing: SignatureStanding,
    /// What git says of it: "Good signature", "Signed with a key that is not trusted".
    text: []const u8,
    /// By whom and with what: "Ada Lovelace <ada@example.com> · SSH key SHA256:…"; empty where git
    /// names neither.
    detail: []const u8,
};

/// How a signature stands, which its mark shows as Tower's does: green, yellow or red.
pub const SignatureStanding = enum {
    /// Good, by a key that is trusted.
    good,
    /// Good but not trusted, expired, or not checked.
    doubtful,
    /// Bad, or by a key that was revoked.
    bad,
};

/// A part of a commit's summary or description, as the details draw it: text, an address, or a
/// reference to what the window knows, as a run of an issue's text names one
/// (src/app/message.zig, docs/decisions.md). A click on an address sends `commit.link.open`, on an
/// issue `commit.link.issue`, each with the field and the part's place among the field's parts; on
/// a person `history.author` with their e-mail address, on a commit `commit.link.commit` with its
/// sha, on a file `commit.link.path` with its path.
pub const MessagePart = struct {
    text: []const u8,
    /// The address of the web the part links to, which opens in the default browser; empty for
    /// none.
    link: []const u8 = "",
    /// What the part refers to: an issue of the area Issues, a person, a file of HEAD, a commit.
    reference: ReferenceKind = .none,
    /// What a click on the reference sends: the issue's id, the person's e-mail address, the
    /// path of the file, the commit's sha; empty for none.
    refersTo: []const u8 = "",
    /// Its help: the address, the title of the issue, the person's e-mail address, the commit's
    /// summary; null for text and a file.
    help: ?[]const u8 = null,
};

/// The button of a commit's description, which sends `commitDescription.toggle`.
pub const DescriptionToggle = struct {
    /// The description is shown whole.
    expanded: bool,
    /// Its help: "Expand", "Collapse".
    help: []const u8,
    /// What VoiceOver says of it: "Expand commit description", "Collapse commit description".
    label: []const u8,
};

/// The view model of the menu of a commit. Its other items are texts of the machine.
pub const CommitMenuModel = struct {
    /// The item that starts moving commits by the keyboard (`commit.reorder`): "Reorder Commit"
    /// for the commit of the menu, "Reorder 3 Commits…" for the commits selected where it is one
    /// of them and each can be written again.
    reorder: []const u8,
    /// The item that deletes the commit's tags: "Delete Tag v1.0", "Delete Tags v1 and v2"; null for
    /// a commit without one. It sends `tag.delete`.
    deleteTag: ?[]const u8 = null,
    /// For a commit with more than one tag, an item per tag that deletes that one: it sends
    /// `tag.deleteOne` with the tag (docs/adr/index.md#0123).
    deleteTags: []const TagItem = &.{},
    /// An item per tag of the commit that exports the files of that tag: "Export v1.0 as ZIP…". It
    /// sends `tag.exportZip` with the tag.
    exportTags: []const TagItem = &.{},
    /// The item that lists the commits of the commit's author alone: "Show Commits by Ada
    /// Lovelace". It sends `history.author` with `author`. Null where the author is not known, and
    /// while the history lists that person's commits already.
    authorCommits: ?AuthorItem = null,
};

/// An item of a menu that shows the commits of one person: the e-mail address its action carries,
/// and the item's words.
pub const AuthorItem = struct {
    author: []const u8,
    /// "Show Commits by Ada Lovelace".
    title: []const u8,
};

/// The view model of the menu of a local branch. Its other items are texts of the machine.
pub const BranchMenuModel = struct {
    /// The items of its submenu Parent Branch (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    parents: []const BranchParentItem = &.{},
    /// Its item Finish of git-flow, which names the branch: "Finish Feature “login”…"; null for a
    /// branch of no kind of git-flow's (docs/adr/0300-branches-follow-a-workflow.md).
    gitFlowFinish: ?[]const u8 = null,
};

/// An item of the submenu Parent Branch: None, then each local branch the branch can be stacked
/// on, the parent it is on checked. It sends `branch.parent.set` with the branch and `parent`.
pub const BranchParentItem = struct {
    /// The branch the item stacks.
    branch: []const u8,
    /// The branch the item stacks it on; null for None.
    parent: ?[]const u8 = null,
    /// "None", "feature/api".
    title: []const u8,
    checked: bool = false,
};

/// An item of a menu that acts on one tag: the tag its action carries, and the item's words.
pub const TagItem = struct {
    tag: []const u8,
    /// "Delete Tag v1.0", "Export v1.0 as ZIP…".
    title: []const u8,
};

pub const StashModel = struct {
    notice: ?Notice = null,
    chrome: Chrome,
    /// The files the stash holds.
    files: ?[]const CommittedFile = null,
    /// The diff of the selected file of the stash, or why there is none.
    diff: DiffArea,
};

/// The area Reflog: where HEAD was, the newest entry first, and the entry selected
/// (docs/decisions.md). A row sends `reflog.entry.select` with its place, and its menu
/// `reflog.entry.contextMenu` with its commit.
pub const ReflogModel = struct {
    notice: ?Notice = null,
    chrome: Chrome,
    /// The entries, newest first; null until the reflog of the working tree open was read.
    rows: ?[]const ReflogRow = null,
    /// What the rows are, as a number: rows that are the same have the same key, so a shell that
    /// drew them draws them again only where it changed.
    rowsKey: u64 = 0,
    /// How many entries the list shows, in words: "12 entries"; "Loading…" while the first read
    /// runs; `texts.no_reflog_entries` with none.
    count: []const u8,
    /// The commit of the entry selected, as the history's details show one; null while none is.
    commit: ?CommitDetails = null,
    /// What moved HEAD to the entry selected, and when: "reset: moving to HEAD~1 · 3 hours ago";
    /// null while none is.
    moved: ?[]const u8 = null,
    /// The files the commit of the entry selected changes, as the history lists a commit's, and
    /// how many in words; null until its diff without a file is read, and while none is selected.
    files: ?[]const CommittedFile = null,
    filesLabel: ?[]const u8 = null,
    /// The diff of the file selected of the commit, or why there is none, as the history's.
    diff: DiffArea = .nothingSelected,
    /// What the detail says while no entry is selected: `texts.no_reflog_entry_selected`.
    placeholder: []const u8,
};

/// An entry of the reflog as its row shows it.
pub const ReflogRow = struct {
    /// Its place: 0 for the newest, `HEAD@{0}`, which `reflog.entry.select` sends.
    entry: u32,
    /// The commit HEAD was at, which its menu names.
    sha: []const u8,
    /// What moved HEAD there, in git's words: "checkout: moving from main to topic".
    subject: []const u8,
    /// The commit's short sha and summary, and how long ago HEAD moved there:
    /// "4e99f16 Fix it · 3 hours ago", in the words of the history's bylines (`texts.byline`).
    byline: []const u8,
    /// The initials of the commit's author, for an avatar; null where the name is not known.
    initials: ?[]const u8 = null,
    /// The tags of the commit.
    tags: []const []const u8 = &.{},
    selected: bool = false,
};

/// The area Issues: the list of the issues the filter shows, and the issue selected
/// (docs/adr/0286-issues-are-an-area-of-the-window.md). The list's controls send `issues.search`,
/// `issues.state` and `issues.label`, a row and an issue the detail names `issue.select`.
pub const IssuesModel = struct {
    notice: ?Notice = null,
    chrome: Chrome,
    /// What the list lists: "Issues" (`texts.issues`), or the name of the milestone the sidebar
    /// selected.
    title: []const u8,
    /// The text of the search field: a row shows an issue whose title holds it, whatever the case
    /// of its letters, or whose id starts with it, with a `#` before it or not.
    search: []const u8 = "",
    /// Which issues the list shows, Open or Closed (`IssueState.text`).
    state: IssueState = .open,
    /// How the issues the filter shows are laid out, as a list (`rows`) or as a board (`columns`),
    /// which `issues.layout` changes: a choice of the window, kept while it is open, whatever
    /// repository it opens; the item of View that names it is checked.
    layout: IssuesLayout = .list,
    /// The items of the menu Label (`texts.label`), the labels the issues have, by their names;
    /// a row names its labels by their places here. Its first item, `texts.all_labels`, sends
    /// `issues.label` with none, and is checked while no label is.
    labels: []const LabelItem = &.{},
    /// The issues the filter shows, a sub-issue under its parent where the filter shows that, and
    /// at the top where it doesn't; null until the issues of the working tree open were read.
    rows: ?[]const IssueRow = null,
    /// The board, while it is the layout and the issues of the working tree open were read: a
    /// column per workflow state, in their order, then done work; empty otherwise. The search, the
    /// state and the label filter it as they filter the list. A card dropped sends `issue.move`.
    columns: []const IssueColumnItem = &.{},
    /// How many issues the list shows, in words: "3 open issues"; "Loading…" while the first read
    /// runs, and empty where it failed, which the notice says.
    rowsLabel: []const u8,
    /// What the list says while it shows no row, though the repository has issues: "No open
    /// issues", "No issue matches the filter"; null while it shows some, and while it has none.
    empty: ?[]const u8 = null,
    /// The line under the list of how many issues are not pushed to the remote, "3 issues not
    /// pushed"; null while all are, and where the repository has no remote.
    notPushed: ?[]const u8 = null,
    /// The line under it of how many issues git-native-issuez could not merge by itself, which
    /// `git issue` resolves: "2 issues could not be merged by themselves: resolve them with git
    /// issue"; null while there are none. The toolbar's Sync Issues (`issues.sync`) merges the
    /// remote's issues and pushes them.
    unmerged: ?[]const u8 = null,
    /// The issue selected, while the issues that were read hold it.
    issue: ?IssueDetails = null,
    /// The list under the caret of the description edited in the detail or of its comment, of
    /// what completes the word being typed there; null while none shows (docs/decisions.md).
    completion: ?Completion = null,
    /// What the description edited and the comment field say of the prefixes they complete: an
    /// issue, a commit, a changed file and a person.
    completionHelp: CompletionHelp,
    /// What the detail says while no issue is selected: "No issues yet" (`texts.no_issues_yet`)
    /// where the repository has none, else "No issue selected" (`texts.no_issue_selected`); null
    /// while one is, and while the issues are not read.
    placeholder: ?[]const u8 = null,
};

/// A label as the menu Label lists it.
pub const LabelItem = struct {
    name: []const u8,
    /// The list shows the issues with this label alone: the item is checked.
    selected: bool,
};

/// An issue as a row of the list shows it, in the order the rows show, a parent before its
/// sub-issues. A shell draws the rows under a parent as a folder of branches draws its own, and
/// keeps which are open as it keeps those (`Sidebar.repository`).
pub const IssueRow = struct {
    /// What `issue.select` names it by.
    id: []const u8,
    /// Its short id, which the row shows under its title: "a1b2c3d".
    shortId: []const u8,
    /// Its ids on the forges the repository mirrors its issues to, which the row shows after the
    /// short id: "gh#40, codeberg#7"; null where it has none.
    forgeIds: ?[]const u8 = null,
    title: []const u8,
    state: IssueState,
    /// Its labels, by their places in `IssuesModel.labels`.
    labels: []const u32 = &.{},
    /// The row of its parent, by its place in the rows; null for a row at the top.
    parent: ?u32 = null,
    /// How many rows it is under: 0 at the top.
    depth: u32 = 0,
    /// Rows of its sub-issues follow it: it opens and closes as a folder.
    folder: bool = false,
    /// How many of its sub-issues are done, of how many, the filter showing them or not, and in
    /// words: "1/3"; null where it has none.
    subIssuesDone: u32 = 0,
    subIssuesTotal: u32 = 0,
    progress: ?[]const u8 = null,
    /// An open issue blocks it: the row is marked "Blocked" (`texts.blocked`).
    blocked: bool = false,
    /// It is the issue selected.
    selected: bool = false,
};

/// A column of the board: the open issues in a workflow state, or done work, last.
pub const IssueColumnItem = struct {
    /// The workflow state's name, as git's config or an issue names it: "in-progress"; "Done"
    /// (`texts.done_work`) for done work.
    name: []const u8,
    /// It is done work's: a card dropped there is closed, and one taken out of it open again.
    done: bool = false,
    /// How many cards it shows.
    count: u32,
    /// The issues the filter shows in it, in the order the person gave them (`Issue.rank`): those
    /// with a key by their keys, then those without, the oldest made first. A card moved shows at
    /// its place while its write runs, and where it was once the write failed.
    cards: []const IssueCard = &.{},
    /// What it says while it shows no card: "Done work is hidden" (`texts.done_work_hidden`) for
    /// done work while the filter shows the open issues, "Open work is hidden"
    /// (`texts.open_work_hidden`) for a workflow state while it shows the closed ones, and else
    /// "No issues" (`texts.no_cards`); null while it shows some.
    empty: ?[]const u8 = null,
    /// A card of another column lands in it: false for a workflow state git's config names not,
    /// which only an issue is in (past `Issues.configuredStates`), as git-native-issuez's board takes no
    /// card there; its own cards move within it all the same.
    takesCards: bool = true,
};

/// An issue as a card of the board shows it.
pub const IssueCard = struct {
    /// What `issue.select` and `issue.move` name it by.
    id: []const u8,
    /// Its short id, and its ids on the forges, as a row shows them.
    shortId: []const u8,
    forgeIds: ?[]const u8 = null,
    title: []const u8,
    state: IssueState,
    /// Its labels, by their places in `IssuesModel.labels`.
    labels: []const u32 = &.{},
    /// Who it is assigned to, in their order, each by the login of the default mirror's forge
    /// where the issues read know it, else by the part of the e-mail address before its `@`, as
    /// git-native-issuez's board names them: "@ada".
    assignees: []const []const u8 = &.{},
    /// How many of its sub-issues are done, of how many, and in words, as a row says them.
    subIssuesDone: u32 = 0,
    subIssuesTotal: u32 = 0,
    progress: ?[]const u8 = null,
    /// An open issue blocks it: the card is marked "Blocked" (`texts.blocked`).
    blocked: bool = false,
    /// It is the issue selected.
    selected: bool = false,
    /// Where it lands not, as git-native-issuez closes and opens issues: done work, while an
    /// issue under it is open; and a workflow state's column, while it is done and an issue above
    /// it is closed.
    staysOpen: bool = false,
    staysDone: bool = false,
};

/// An issue the detail names, as Parent, Blocked by and Blocks list it: a link that sends
/// `issue.select` with its id.
pub const IssueLink = struct {
    id: []const u8,
    shortId: []const u8,
    title: []const u8,
    state: IssueState,
};

/// A comment on an issue, as the detail shows it, oldest first.
pub const IssueCommentItem = struct {
    author: []const u8,
    /// When it was written, as the history words a commit's time as of the model's time: "3 hours
    /// ago", and from seven days on the date in the author's time zone: "2026-11-17 14:03".
    date: []const u8,
    /// As it was written, in Markdown, for a shell that draws it as text.
    text: []const u8,
    /// `text` read as a document, for a shell that draws it styled
    /// (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
    document: Document = .{},
};

/// A commit related to the issue selected, as the detail lists it.
pub const IssueCommitItem = struct {
    sha: []const u8,
    /// The first characters of the sha.
    shortSha: []const u8,
    summary: []const u8,
    /// Who wrote it, and when, as the history words a commit's time; empty where the history
    /// doesn't know the author.
    author: []const u8,
    date: []const u8,
    /// The issue was closed with it, as its `Fixed-By` says: the row says so (`fixed_by`).
    fixes: bool = false,
};

/// The issue selected, as the detail shows it. The titles of its fields are the machine's texts:
/// `labels`, `milestone`, `parent_issue`, `blocked_by` and `blocks`.
pub const IssueDetails = struct {
    id: []const u8,
    shortId: []const u8,
    /// Its ids on the forges the repository mirrors its issues to, which the detail shows after the
    /// short id: "gh#40, codeberg#7"; null where it has none.
    forgeIds: ?[]const u8 = null,
    title: []const u8,
    /// Open or Closed (`IssueState.text`).
    state: IssueState,
    /// Its workflow state, as git's config or the issue names it: "in-progress"; null for one that
    /// is done.
    workflow: ?[]const u8 = null,
    /// The columns of the board it can be moved to, in the board's order, the one it is in checked,
    /// as the pop-up of its workflow state and Issue › Move to offer them, in the list as on the
    /// board; a move of it that runs shows it in the column it goes to.
    workflowStates: []const WorkflowOption = &.{},
    /// Who wrote it, and when, as the history words a commit's time as of the model's time: "3
    /// hours ago", and from seven days on the date in their time zone: "2026-11-17 14:03".
    author: []const u8,
    date: []const u8,
    /// Its labels, by their places in `IssuesModel.labels`.
    labels: []const u32 = &.{},
    /// The name of its milestone; null for none.
    milestone: ?[]const u8 = null,
    parent: ?IssueLink = null,
    /// The issues that block it, and those it blocks, in the list's order.
    blockedBy: []const IssueLink = &.{},
    blocks: []const IssueLink = &.{},
    /// The text under its title, as it was written, in Markdown; empty for none.
    description: []const u8 = "",
    /// `description` read as a document, for a shell that draws it styled
    /// (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
    document: Document = .{},
    comments: []const IssueCommentItem = &.{},
    /// The commits of the history of the branch checked out related to it: first the one its
    /// `Fixed-By` names, then, newest first, those whose message names it as a link of a commit's
    /// message does, by its id or its id on a forge. A shell draws them as the last of its fields,
    /// titled `issue_commits`, which it leaves out where there are none; a click on one sends
    /// `issue.commit.select` with its sha, which selects it in the history.
    commits: []const IssueCommitItem = &.{},
    /// The title and the description are edited in place: the form `IssueForm` holds the title
    /// typed and the description's document, `issue.text.save` writes it and `issue.text.cancel`
    /// ends the edit.
    editingTitle: bool = false,
    editingDescription: bool = false,
    /// While the description is edited, after a write of it failed as another edited it since it
    /// was read: what the detail says over it, "The description changed since you began…".
    /// `description` is the text as it is now, and the field keeps the document edited; a save
    /// writes that over the text shown. A field whose document is as it was read, nothing in it
    /// edited, takes the description as it is now.
    descriptionChanged: ?[]const u8 = null,
    /// What its fields offer, each of which writes as it is picked: the open milestones, its own
    /// checked (`issue.milestone`); the issues it can be a sub-issue of, none under it, and none
    /// that is done or under one that is where it is open, that match the form's `parentSearch`
    /// (`issue.parent`); and the issues that can block it, none it blocks, itself or through
    /// others, that match `blockedBySearch` (`issue.blockedBy`). Its labels are picked of
    /// `IssuesModel.labels` (`issue.labels`).
    milestones: []const MilestoneOption = &.{},
    parentPicker: IssuePicker,
    blockerPicker: IssuePicker,
};

/// A field that finds an issue by some characters of its title or of its short id, typed in its
/// search field, a field of the form of its view: the issues it can take that match what is typed,
/// the closest first, which a pick sets or adds and takes away.
pub const IssuePicker = struct {
    /// The issues the field can take whose title holds the characters typed in their order, or
    /// whose id starts with them, with a `#` before them or not, the closest first: a title or an
    /// id that starts with them, then a title that holds them whole where a word starts, then
    /// whole elsewhere, then apart, those nearer each other first, and in each the earlier they
    /// start, then in the list's order; every one it can take, in the list's order, while
    /// nothing is typed.
    matches: []const IssueMatch = &.{},
    /// The list starts with None (`texts.none`), which takes away the issue the field holds: the
    /// field holds one issue at most, and nothing is typed.
    none: bool = false,
    /// What the list says while it lists nothing: "No issue matches" where something is typed,
    /// else "No issue can be picked"; null while it lists one, or None.
    empty: ?[]const u8 = null,
};

/// An issue a field that finds issues lists.
pub const IssueMatch = struct {
    id: []const u8,
    shortId: []const u8,
    title: []const u8,
    state: IssueState,
    /// The field holds it: the row is checked.
    picked: bool = false,
};

/// A milestone an issue can be put in, as a menu of milestones offers it: an open one.
pub const MilestoneOption = struct {
    id: []const u8,
    name: []const u8,
    /// The issue is in it: the item is checked.
    selected: bool = false,
};

/// A column of the board as the issue selected can be moved to: a workflow state, or done work,
/// last.
pub const WorkflowOption = struct {
    /// The workflow state's name, as git's config or an issue names it: "in-progress"; "Done"
    /// (`texts.done_work`) for done work.
    name: []const u8,
    /// It is done work's: the issue moved there is closed, and one moved out of it open again.
    done: bool = false,
    /// The issue is in it: the item is checked.
    selected: bool = false,
    /// What a pick of it sends, `issue.move` with the issue last in that column; null, the item
    /// dimmed, for the column it is in and one it lands not in, as a card of the board lands not
    /// (`IssueColumnItem.takesCards`, `IssueCard.staysOpen`, `IssueCard.staysDone`).
    move: ?params.IssueMoveChoice = null,
};

/// The sheet New Issue, which `NewIssueFields` fills and `dialog.submit` writes
/// (docs/adr/0286-issues-are-an-area-of-the-window.md): what its fields offer to pick from.
pub const NewIssueModel = struct {
    notice: ?Notice = null,
    /// "New Issue".
    title: []const u8,
    /// The button that writes it: "Create Issue".
    primary: []const u8,
    /// The labels the issues have, by their names, those of the field `labels` checked; the field
    /// names them by their places here.
    labels: []const LabelItem = &.{},
    /// The open milestones, by their names, the one of the field `milestone` checked.
    milestones: []const MilestoneOption = &.{},
    /// The issue of the field `parent`, and those of `blockedBy`, in the field's order, as the
    /// buttons that open their pickers name them; one the issues read hold none of is left out.
    parent: ?IssueLink = null,
    blockedBy: []const IssueLink = &.{},
    /// The issues it can be a sub-issue of, the open ones under no issue that is done, which an
    /// open issue can't be under, that match the field `parentSearch`; and those that can block
    /// it, every one, that match `blockedBySearch`.
    parentPicker: IssuePicker,
    blockerPicker: IssuePicker,
    /// The list under the caret of the field `description`, of what completes the word being typed
    /// there; null while none shows (docs/decisions.md).
    completion: ?Completion = null,
    /// What the field `description` says of the prefixes it completes: an issue, a commit, a
    /// changed file and a person.
    completionHelp: CompletionHelp,
};

/// The dialog Edit Columns, which `EditColumnsFields` fills and `dialog.submit` writes: the workflow
/// states the settings name, a column each of the board, written to the work tree's `.gitissuez`
/// with the issues of a state renamed (`Git.EditWorkflowStates`).
pub const EditColumnsModel = struct {
    notice: ?Notice = null,
    /// "Edit Columns".
    title: []const u8,
    /// The button that writes them: "Save".
    primary: []const u8,
    /// A row per state of the field `columns`, in its order.
    columns: []const ColumnRow = &.{},
    /// − removes the row selected (`issues.columns.remove`): false while the list has one row, as
    /// it names one state at least.
    removes: bool = false,
    /// Under the list: where a state removed has issues, how many, and that they show in a column
    /// of their own then, which takes no card; null while none has.
    note: ?[]const u8 = null,
};

/// A row of the dialog Edit Columns: the name of its state, and why it is refused, in the words of
/// the executor's refusal (`WorkflowRefusal.text`); null while it is not.
pub const ColumnRow = struct {
    name: []const u8,
    refused: ?[]const u8 = null,
};

/// A repository of the list: its path, which tells two of one name apart, and its name, its alias
/// or the last part of its path, as `Chrome.repository` names the one open.
pub const RepositoryItem = struct {
    path: []const u8,
    name: []const u8,
    /// The row's alternate, with Option held, which opens it in a window of its own: "demo in New
    /// Window".
    inNewWindow: []const u8,
};

/// The view model of the list of repositories, which the toolbar's repository button opens
/// (docs/adr/index.md#0164).
pub const RepositoryListModel = struct {
    /// The repositories the filter shows, by section: the groups in their order, each with a
    /// header, then the repositories of none under "Other"; one section with no header while no
    /// group holds a repository. A section has all of its repositories, in the order they are
    /// kept, while the filter has no text, else those whose name or folder's name it matches, the
    /// closest first; a section with none is not listed
    /// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
    sections: []const RepositorySection = &.{},
    /// The path of the repository that is open.
    current: ?[]const u8 = null,
    /// The text of the filter, which `repositoryList.filter` sets; empty for none.
    filter: []const u8 = "",
    /// The filter has a text that matches no repository: the list says so in the machine's
    /// words, "Sorry, I can't find that repository" (`texts.no_repository_found`).
    noneFound: bool = false,
};

/// A section of the list of repositories: the name of its group, or "Other", over its rows; null
/// where the list has one section.
pub const RepositorySection = struct {
    header: ?[]const u8 = null,
    repositories: []const RepositoryItem,
};

/// A branch as the comparison lists it to compare with
/// (docs/adr/index.md#0116). Its marks are texts of the
/// machine, each shown where its bool says so, both where both hold
/// (docs/adr/index.md#0192).
pub const BranchItem = struct {
    name: []const u8,
    /// It is checked out: the row has the check mark.
    current: bool,
    /// It is the default branch the status names (`Status.defaultBranch`), marked "Default"
    /// (`texts.default_branch`).
    isDefault: bool,
    /// The remote has it (`Status.published`). A row whose `published` is false is marked "Not
    /// published" (`texts.not_published`); a published one has no mark.
    published: bool,
    /// The commits the current branch has that it hasn't, and it has that the current one hasn't,
    /// behind first, as GitHub Desktop's row counts and shows them: "0↓ 3↑"; null while they are
    /// not counted.
    badge: ?[]const u8 = null,
};

/// A worktree as a row of the sidebar shows it (docs/adr/index.md#0225).
pub const WorktreeItem = struct {
    /// The folder of the worktree, absolute: what `worktree.select` and the menu of the row name.
    path: []const u8,
    /// The name of its folder: `wt-1`.
    name: []const u8,
    /// What it has checked out, in words: the branch, or "Detached at 4e99f16".
    checkedOut: []const u8,
    /// It is the one that is open: the row has the check mark.
    current: bool,
    /// git keeps it from being removed until it is unlocked.
    locked: bool = false,
    /// Its folder is gone.
    prunable: bool = false,
};

/// A submodule as a row of the sidebar shows it (docs/decisions.md).
pub const SubmoduleItem = struct {
    /// Its folder, relative to the top of the working tree: its title, and what its actions name.
    path: []const u8,
    /// Its folder, absolute: its help, and the repository a window of its own opens.
    folder: []const u8,
    /// The commit it has checked out, or of one not initialized the commit recorded, short:
    /// `4e99f16`.
    commit: []const u8,
    /// Where it stands against the commit recorded, which a row marks but where it is `current`:
    /// "Not initialized" (`texts.not_initialized`), "New commits" (`texts.new_commits`),
    /// "Conflicted" (`texts.submodule_conflicted`).
    state: status.SubmoduleState,
};

/// An option of the next commit as its menu offers it.
pub const CommitOptionItem = struct {
    option: CommitOption,
    /// Its words: "Bypass Commit Hooks".
    label: []const u8,
    on: bool,
};

/// The view model of `CommitOptionsMenu`: an item for each option, in the order of
/// `CommitOption`.
pub const CommitOptionsModel = struct {
    items: []const CommitOptionItem,
};

/// The options of the next commit that are on, as the commit form shows them beside the button
/// that opens their menu.
pub const CommitOptionsOn = struct {
    /// The options that are on, in the order of the menu.
    options: []const CommitOption = &.{},
    /// How many are on, in words, while one is: "1 option", "2 options".
    label: ?[]const u8 = null,
};

/// A commit template the menu of the commit form offers: what a pick of it sends, and its name.
pub const CommitTemplateItem = struct {
    pick: params.CommitTemplatePick,
    /// "Git's Template" for git's, else the name the settings give it.
    name: []const u8,
};

/// The view model of `CommitTemplatesMenu`: git's template while the status read one, then
/// GitDesk's in the settings' order; Edit Templates… is the shell's item after them
/// (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
pub const CommitTemplatesModel = struct {
    items: []const CommitTemplateItem,
};

/// A strategy the menu under the comparison's button offers, and whether it is the one picked.
pub const MergeStrategyItem = struct {
    strategy: MergeStrategy,
    selected: bool,
    /// What it does with the branches of the comparison: "The commits of feature-x are combined
    /// into one commit on main" (docs/adr/index.md#0142).
    description: []const u8 = "",
};

/// The view model of the menu that picks how the comparison's button brings the compared branch in.
pub const MergeStrategyModel = struct {
    /// Every strategy, in the order the menu offers them; one is selected.
    strategies: []const MergeStrategyItem,
};

/// The view model of a dialog with a form. The label of a field is the
/// text `<Form>_<field>` of the machine.
pub const FormDialogModel = struct {
    notice: ?Notice = null,
    title: []const u8,
    /// The text of the primary button, which submits the form.
    primary: []const u8,
    /// What the dialog says between its title and its fields, as an alert's informative text over
    /// its text field: the question of git's it asks; null for nothing.
    message: ?[]const u8 = null,
    /// What the dialog says under its fields, such as where a new branch
    /// starts; null for nothing.
    explanation: ?[]const u8 = null,
    /// The prefix the dialog puts before its field `name`, which a shell shows as text before the
    /// field: git-flow's prefix of the kind a Start makes, "feature/"; null for none
    /// (docs/adr/0300-branches-follow-a-workflow.md).
    namePrefix: ?[]const u8 = null,
    /// Where the form finishes a branch of git-flow, whether the finish tags: true for a release and
    /// a hotfix, whose fields `tagName` and `tagMessage` a shell shows only while it is true. Null
    /// for another dialog (docs/adr/0300-branches-follow-a-workflow.md).
    finishTags: ?bool = null,
    /// The branches its field `branch` offers to pick from, where the form has one: those of
    /// `AddWorktreeDialog` that no worktree has checked out. Null for a dialog that offers none.
    branches: ?[]const []const u8 = null,
    /// Where the form has the name and the email of a repository's own config, whether they and
    /// the fields of its signing can be edited: false while git's global config is picked, whose
    /// values they show read-only. Null for a dialog without them
    /// (docs/adr/index.md#0143).
    identityEditable: ?bool = null,
    /// Where the form picks the license of a new repository, whether the license picked names a
    /// year (`License.namesHolder`): a shell shows the field `year` only while it is true. Null for
    /// a dialog without a license
    /// (docs/adr/index.md#0193).
    licenseNamesYear: ?bool = null,
    /// Where the form signs in to a remote for git, whether it asks for the username: false where
    /// the URL names it, which git asks no more for, and a shell leaves the field out, as GitHub
    /// Desktop does. Null for a dialog that signs in to none
    /// (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    asksUsername: ?bool = null,
    /// Whether the dialog opens with the focus in its first empty field that shows, as one of git's
    /// question does, a sign-in, a passphrase or another answer; false where the platform starts it
    /// (docs/ux/macos-conventions.md, "Dialogs that ask for a password").
    focusesFirstEmpty: bool = false,
    /// The panes of the app's settings, every one in their order, each a button of the window's
    /// toolbar; null for another dialog.
    panes: ?[]const SettingsPane = null,
    /// The pane of the app's settings shown, which titles the window; null for another dialog
    /// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
    pane: ?SettingsPane = null,
    /// The choices of the app's settings for the editor and for the terminal, "Default" first;
    /// null for another dialog
    /// (docs/adr/index.md#0207).
    editors: ?[]const ProgramItem = null,
    terminals: ?[]const ProgramItem = null,
    /// The choices of the diff tool and of the merge tool, "None" first; null for another dialog
    /// (docs/decisions.md).
    diffTools: ?[]const ProgramItem = null,
    mergeTools: ?[]const ProgramItem = null,
    /// The choices of the key that signs, of the app's settings and of the repository settings:
    /// "None" first, then the keys found, each with its kind and what tells it from the others as
    /// its mark, "GPG · 4AEE18F83AFDEB23"; the key the config names where none found is it, marked
    /// "Not found". Null for another dialog (docs/decisions.md).
    signingKeys: ?[]const ProgramItem = null,
    /// The names of GitDesk's commit templates, a row each of the pane Templates in their order;
    /// null for another dialog (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
    templates: ?[]const []const u8 = null,
    /// The place of the template selected, whose name and message the pane shows; null while none
    /// is, when the two fields can't be edited.
    selectedTemplate: ?u32 = null,
    /// The placeholders of the message of the template selected as the form holds it, in their
    /// order, which a shell draws as pills as soon as one's `#>` is typed; null for another dialog
    /// (docs/adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md).
    templatePlaceholders: ?[]const Placeholder = null,
    /// The names of the groups of the repositories, a row each of the pane Repositories in their
    /// order, and an item each of a repository's pop-up button after "None"; null for another dialog
    /// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
    groups: ?[]const []const u8 = null,
    /// The place of the group selected, whose name the pane shows; null while none is, when the
    /// name can't be edited.
    selectedGroup: ?u32 = null,
    /// The repositories GitDesk keeps, in the order they were added, each with the group it is in;
    /// null for another dialog.
    groupedRepositories: ?[]const GroupedRepository = null,
    /// The names of the tools the person added, a row each of the sheet Custom Tools in their
    /// order; null for another dialog
    /// (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
    customTools: ?[]const []const u8 = null,
    /// The place of the tool selected, whose fields the sheet shows; null while none is, when they
    /// can't be edited.
    selectedCustomTool: ?u32 = null,
};

/// A repository of the pane Repositories: its path, which its help shows, its name, and the place
/// of its group, null for none.
pub const GroupedRepository = struct {
    path: []const u8,
    name: []const u8,
    group: ?u32 = null,
};

/// The view model of `MissingRepositoryView`: the repository of the window that can't be found,
/// as GitHub Desktop says it.
pub const MissingRepositoryModel = struct {
    /// "Can't find "demo"".
    title: []const u8,
    /// "It was last seen at /r/demo."
    details: []const u8,
};

/// The view model of `AboutDialog`: the app's name and its version, as `build.zig.zon` states it
/// (`src/shipped.zig`), which the app core words. It offers the release notes
/// and the third-party notices, and no check for updates
/// (docs/adr/0254-gitdesk-checks-for-no-updates.md).
pub const AboutModel = struct {
    /// "GitDesk".
    name: []const u8 = "",
    /// "Version 0.1.0".
    version: []const u8 = "",
};

/// The view model of `KeyboardShortcutsDialog`, the view of the window Keyboard Shortcuts: its
/// title. The shell lists in it the items of its menus that have a key, by the titles and with
/// the keys its menus are made with: the keys are the shell's, and the core holds none of them.
pub const KeyboardShortcutsModel = struct {
    /// "Keyboard Shortcuts".
    title: []const u8 = "",
};

/// The view model of a dialog that shows a text the app ships, `ReleaseNotesDialog` and
/// `ThirdPartyNoticesDialog`: its title, and the text, Markdown the shell shows as plain text
/// (`src/shipped.zig`).
pub const ShippedTextModel = struct {
    /// "Release Notes".
    title: []const u8 = "",
    text: []const u8 = "",
};

/// The view model of `ErrorDialog`, worded from the error the dialog holds: its title says what
/// failed, as "Couldn't Push", and its message why, the error's cause.
pub const ErrorModel = struct {
    notice: ?Notice = null,
    title: []const u8 = "",
    message: []const u8 = "",
};

/// The model of the alert Install Command Line Tool… ends with: its title, and what it made or
/// what it left as it was (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
pub const ToolInstalledModel = struct {
    title: []const u8,
    message: []const u8,
};

/// The model of the app's error, which no window shows: an alert's title, which says what failed,
/// as "Couldn't Open the Page", and its informative text, the error's cause
/// (docs/adr/0270-the-apps-error-has-a-model-the-app-core-builds.md).
pub const AppErrorModel = struct {
    title: []const u8,
    text: []const u8,
};

/// The view model of a dialog that picks a branch: to merge into the current
/// one, to rebase it onto, or to pick a commit onto.
pub const BranchPickModel = struct {
    notice: ?Notice = null,
    /// "Merge into main".
    title: []const u8,
    /// The text of the primary button, which submits the form.
    primary: []const u8,
    /// The branches to pick from: every branch but the current one.
    branches: []const []const u8,
    /// What a submit does with the branch picked: "This will merge
    /// feature-x into main". Null while no branch to pick is picked.
    status: ?[]const u8 = null,
    /// What git foresees of a merge or a rebase of the branch picked, which the symbol before
    /// `status` shows; null for a cherry-pick, while none is picked, and where git foresees
    /// nothing.
    preview: ?MergePreview = null,
};

/// What a dialog that asks before it acts says, and how its primary button
/// looks. Cancel is the shell's word.
pub const Confirmation = struct {
    title: []const u8,
    /// What the dialog asks or warns of, with what it names in it: a path,
    /// lines, a commit, a tag, a worktree, a branch or the operation.
    message: []const u8,
    /// The text of the primary button, which submits.
    primary: []const u8,
    /// The primary button destroys what can't be got back: no button is the
    /// default, so people read before they confirm. Otherwise the primary
    /// button is the default.
    destructive: bool,
};

/// The view model of a dialog that asks before it acts. The submit of
/// `RemoveRepositoryDialog` carries whether the repository goes to the trash,
/// the state of the box `moveToTrash` words (ADR 0256).
pub const ConfirmModel = struct {
    notice: ?Notice = null,
    confirmation: Confirmation,
    /// The box of `RemoveRepositoryDialog` that also moves the folder to the trash: "Also move this
    /// repository to the Trash", with the name of the trash of the platform the core is built for;
    /// null for any other confirmation (ADR 0256). A confirmation that has it submits with
    /// `repository.remove.submit` and the box's state, any other with `dialog.submit`.
    moveToTrash: ?[]const u8 = null,
    /// The box "Do not show this message again", for a confirmation a setting can turn off; null
    /// for one that has no setting
    /// (docs/adr/index.md#0119).
    dontShowAgain: ?DontShowAgain = null,
};

/// The box of a confirmation that turns its prompt off once the dialog is confirmed.
pub const DontShowAgain = struct {
    /// "Do not show this message again".
    text: []const u8,
    /// The box is ticked: `prompt.dontShowAgain.toggle` ticks it and clears it.
    checked: bool,
};

/// The view model of the dialog that deletes a branch.
pub const DeleteBranchModel = struct {
    notice: ?Notice = null,
    confirmation: Confirmation,
    /// The remote has a branch of the name: only then the dialog shows the
    /// box whose state the submit carries as `deleteRemote`.
    remoteBranchExists: bool,
    /// The text of that box.
    deleteRemote: []const u8,
};

/// The view model of the review of the branches, as Tower's Branches Review: the local branches
/// fully merged into the default one or stale, each with a box, and a button that deletes those
/// picked (docs/decisions.md).
pub const BranchesReviewModel = struct {
    notice: ?Notice = null,
    /// "Review Branches".
    title: []const u8,
    /// What the review lists, and what deleting does.
    message: []const u8,
    /// The branches, in git's order: neither the default one, nor one checked out in a working
    /// tree, which git deletes not.
    rows: []const ReviewedBranch,
    /// What the review says where `rows` is empty; null while it lists a branch.
    empty: ?[]const u8 = null,
    /// Under the list, after a warning symbol, while a branch not fully merged is picked: deleting
    /// it loses commits, and can't be undone. Null while none is.
    warning: ?[]const u8 = null,
    /// "Delete 2 Branches", which `branchesReview.delete` sends while a branch is picked.
    primary: []const u8,
    /// A branch not fully merged is picked: the primary button is not the default one, so Return
    /// deletes nothing, as a confirmation of a deletion that can't be undone has it.
    destructive: bool,
};

/// A row of the review of the branches: a box that `branchesReview.toggle` ticks and clears, the
/// branch's name, its marks, and when its tip was committed.
pub const ReviewedBranch = struct {
    branch: []const u8,
    /// Marked "Fully merged" (`texts.fully_merged`), as `BranchRow.merged`.
    merged: bool,
    /// Marked "Stale" (`texts.stale`), as `BranchRow.stale`.
    stale: bool,
    /// "Last commit 7 months ago", "Last commit 2026-03-10 15:03".
    lastCommit: []const u8,
    /// The box is ticked: the branch is deleted by the primary button. The review opens with the
    /// branches fully merged picked.
    picked: bool,
};

/// A choice of the dialog that switches branches with changes, in words
/// that name the branches.
pub const LeaveOrBringChoice = struct {
    changes: LeaveOrBring,
    /// "Leave my changes on main", "Bring my changes to feature-x".
    text: []const u8,
    /// What the choice overwrites, shown under it while it is chosen: the branch's stash, which
    /// leaving the changes overwrites; null where it overwrites nothing
    /// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
    warning: ?[]const u8 = null,
};

/// The view model of the dialog that asks where the changes go when the
/// branch is switched.
pub const SwitchBranchModel = struct {
    notice: ?Notice = null,
    confirmation: Confirmation,
    /// What the submit can carry as `changes`, in the order the dialog
    /// offers them; the first is chosen when it opens.
    changes: []const LeaveOrBringChoice,
};

/// A conflicted file, as a row of the conflicts dialog shows it: what the conflict is, and the
/// choices of a side, each worded by what that side did to the file
/// (docs/adr/index.md#0167).
pub const ConflictedFile = struct {
    path: []const u8,
    /// The folder it is in, with the slash after it; null at the top of the working tree.
    folder: ?[]const u8 = null,
    /// Its name without the folder.
    name: []const u8,
    /// What each side did to it: "Modified on main, deleted on the merged branch".
    conflict: []const u8,
    /// How many conflicts git's markers mark in it, as GitHub Desktop says it: "1 conflict",
    /// "3 conflicts". Null where it has none to count: a side deleted it, or it is binary
    /// (`Conflict.marked`). Once its markers are all gone, it is a resolved row.
    marked: ?[]const u8 = null,
    /// The choice that takes the head side (`conflict.useHead`): "Use the modified file from
    /// main", "Use the added file from main", "Delete the file, as main did". Where both sides
    /// deleted the file, the one choice the row offers: "Delete the file"
    /// (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
    useHead: []const u8,
    /// The choice that takes the incoming side (`conflict.useIncoming`), worded as `useHead`;
    /// null where both sides deleted the file, and `useHead` is the one choice.
    useIncoming: ?[]const u8 = null,
    /// The button that opens it in the merge tool the settings name (`conflict.openInMergeTool`),
    /// "Open in Merge Tool…"; null where they name none, or a side deleted the file, which git
    /// asks about on a terminal and hands no tool (docs/decisions.md).
    openInMergeTool: ?[]const u8 = null,
};

/// A file whose conflict was resolved, as a row of the conflicts dialog shows it under the
/// conflicted ones: it offers `conflict.undo` with its path where `undo` says so, and nothing else
/// (docs/adr/index.md#0173).
pub const ResolvedFile = struct {
    path: []const u8,
    /// The folder it is in, with the slash after it; null at the top of the working tree.
    folder: ?[]const u8 = null,
    /// Its name without the folder.
    name: []const u8,
    /// What it is: "Resolved", or "No conflicts remaining" for a file whose markers were all
    /// edited out (`Conflict.resolvedByHand`), as GitHub Desktop says it.
    resolution: []const u8,
    /// It offers `conflict.undo`: git holds it resolved. False for a file resolved by hand, which
    /// git holds conflicted still and a continue adds, as GitHub Desktop offers no undo of it.
    undo: bool = true,
};

/// The view model of the conflicts dialog: the conflicted files, the files resolved, and the
/// words that name the operation.
pub const ConflictsModel = struct {
    notice: ?Notice = null,
    /// The files that are still conflicted, a row each: all but those resolved by hand.
    conflicts: []const ConflictedFile = &.{},
    /// The files whose conflict was resolved while the operation waits, a row each under the
    /// conflicted ones: those resolved by hand first, then those git holds resolved.
    resolved: []const ResolvedFile = &.{},
    /// "Resolve conflicts before Merge".
    title: []const u8,
    /// How many files are left: "2 conflicted files", "All conflicted files have been resolved"
    /// where files were and all are, as `resolved` lists them, by hand or by git; what a patch not
    /// applied is. Null
    /// where no file was conflicted and no patch is not applied: at an `edit` step, and at a pick
    /// that brings nothing
    /// (docs/adr/index.md#0188).
    summary: ?[]const u8 = null,
    /// "Resolve the files with your tool of choice, or close this dialog to resolve them later.",
    /// while `conflicts` has a row; null otherwise.
    elsewhere: ?[]const u8 = null,
    /// The button that aborts: "Abort Merge"; null where nothing waits, and for the conflicts a
    /// command left that is over, which have nothing to abort
    /// (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
    abortButton: ?[]const u8 = null,
    /// The button that continues: "Continue Merge"; null where nothing waits
    /// to be continued, and while the patch a `git am` stopped at is not applied.
    continueButton: ?[]const u8 = null,
    /// The button that skips the patch a `git am` or a rebase that applies patches stopped at
    /// (`operation.skip`): "Skip Patch", or "Skip Commit" for a rebase, while it is not applied;
    /// null otherwise
    /// (docs/adr/index.md#0177,
    /// docs/adr/index.md#0181).
    skipButton: ?[]const u8 = null,
};
