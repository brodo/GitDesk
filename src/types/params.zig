//! The params of a view or a window, the payloads of actions, and what an action is given: what
//! a person picks, names or drops, by the path, the sha, the branch or the choice it carries. The
//! params of a diff's actions are the diff's (diff.zig).

const std = @import("std");
const texts = @import("../texts.zig");
const forms = @import("forms.zig");
const issues = @import("issues.zig");
const MergeOrSquash = forms.MergeOrSquash;
const CommitOrder = @import("status.zig").CommitOrder;
const GitFlowKind = @import("status.zig").GitFlowKind;
const IssueState = issues.IssueState;
const IssuesLayout = issues.IssuesLayout;

pub const Path = struct {
    path: []const u8,

    /// The extension of the file, with its dot: `.txt` of `docs/notes.txt`. A
    /// file without a dot, or whose only dot starts or ends its name, has none.
    pub fn extension(p: Path) ?[]const u8 {
        const whole = std.mem.trimEnd(u8, p.path, "/");
        const file = if (std.mem.findScalarLast(u8, whole, '/')) |slash| whole[slash + 1 ..] else whole;
        const dot = std.mem.findScalarLast(u8, file, '.') orelse return null;
        return if (dot == 0 or dot + 1 == file.len) null else file[dot..];
    }

    /// The folder the file is in, with the slash after it: `docs/api/` of `docs/api/notes.txt`.
    /// A file at the top of the working tree has none. The folder and the name make the path.
    pub fn folder(p: Path) ?[]const u8 {
        const slash = std.mem.findScalarLast(u8, p.path, '/') orelse return null;
        return p.path[0 .. slash + 1];
    }

    /// The name of the file, without its folder: `notes.txt` of `docs/api/notes.txt`.
    pub fn name(p: Path) []const u8 {
        const slash = std.mem.findScalarLast(u8, p.path, '/') orelse return p.path;
        return p.path[slash + 1 ..];
    }
};

/// What kind of file a diff is of, and so which main view shows it: a change of the working
/// tree in `ChangesView`, a file of the selected commits in `HistoryView`, a file of the stash in
/// `StashView`.
pub const FileOf = enum { working, commit, stash };

pub const Branch = struct {
    branch: []const u8,
};

/// A local branch and the branch it is to be stacked on, its parent, or none
/// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub const BranchParentPick = struct {
    branch: []const u8,
    parent: ?[]const u8 = null,
};

/// The branch HEAD is on when a fetch is made, whose remote it fetches; null while HEAD is on no
/// branch, where it fetches the remote a repository has without one
/// (docs/adr/0277-the-status-says-what-head-is-on.md).
pub const HeadBranch = struct {
    branch: ?[]const u8,
};

/// A branch of a remote, as a row of the sidebar's Remote Branches names it: the remote, and the
/// name the remote gives it, `feature/login` of `refs/remotes/origin/feature/login`
/// (docs/adr/index.md#0215).
pub const RemoteBranch = struct {
    remote: []const u8,
    branch: []const u8,
};

/// A remote of the repository, by its name, as a remote's row of the sidebar names it.
pub const Remote = struct {
    remote: []const u8,
};

pub const Commit = struct {
    sha: []const u8,
};

/// The params of the repository settings: they were opened to give the repository a remote, and
/// publish the current branch to it once it is saved.
pub const RepositorySettingsParams = struct {
    publishBranch: ?bool = null,
};

/// Which window of the kind `Repository` it is: the one of the repository at `repository`, by its
/// path in the list, or the one with none, the welcome and the blank slate
/// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
pub const RepositoryWindow = struct {
    repository: ?[]const u8 = null,
};

/// What `help.open` opens: the help is the repository of GitDesk on the web. The keyboard
/// shortcuts are a window of the app (`app.keyboardShortcuts.open`).
pub const HelpTopic = enum {
    /// Help › Report Issue…: the issues of the repository.
    reportIssue,
    /// Help › GitDesk Help: the repository.
    userGuides,
};

pub const HelpOpen = struct {
    topic: HelpTopic,
};

/// What the command line tool asks of the app, as the URL it sends it through the shell
/// (`app.openRequest`): `x-gitdesk://open?path=…&show=history|commit&ref=…` or
/// `x-gitdesk://clone?url=…`, its values percent-encoded
/// (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
pub const OutsideRequest = struct {
    url: []const u8,
};

/// An option of the filter of the changed files. A file passes a kind of options none of whose
/// options is on, or one of whose options that are on holds for it: `included` and `excluded`
/// are one kind, `new`, `modified` and `deleted` the other
/// (docs/adr/index.md#0153).
pub const FilterOption = enum {
    /// The next commit includes the file, whole or in part.
    included,
    /// The next commit leaves the file out.
    excluded,
    new,
    modified,
    deleted,

    /// The option as the popover offers it, before its count.
    pub fn text(option: FilterOption) []const u8 {
        return switch (option) {
            .included => "Included in commit",
            .excluded => "Excluded from commit",
            .new => "New files",
            .modified => "Modified files",
            .deleted => "Deleted files",
        };
    }
};

/// The text of the filter of the changed files: what `changes.filter` sets it to.
pub const ChangesFilter = struct {
    filter: []const u8,
};

/// The text of the filter of the list of repositories: what `repositoryList.filter` sets it to.
pub const RepositoryFilter = struct {
    filter: []const u8,
};

/// The text of the filter of the branches to compare with: what `compareList.filter` sets it to.
pub const CompareFilter = struct {
    filter: []const u8,
};

/// `changesFilter.toggle`: the option it turns on or off.
pub const FilterOptionToggle = struct {
    filterOption: FilterOption,
};

/// A text field that completes a word as it is typed, by its name in the form of its view: the
/// summary and the description of the commit form, the description edited in an issue's detail
/// and its comment, and the description of the sheet New Issue. A view takes those of its form: a
/// field its form has not completes nothing.
pub const CompletionField = enum { summary, description, comment };

/// `commit.complete`, `issue.complete` and `issue.new.complete`: what a field of the view's form
/// holds before its caret, as the shell reports it with each keystroke, which the view's
/// `completion` completes the word at the end of.
pub const CompletionAt = struct {
    completionField: CompletionField,
    beforeCaret: []const u8,
};

/// What `Op.Complete` reads of its action: where the caret is, or nothing for the list closed.
pub const CompletionParams = struct {
    completionField: ?CompletionField = null,
    beforeCaret: ?[]const u8 = null,
};

/// What `Op.FilterChanges` reads of its action: the text, or the option to toggle.
pub const FilterParams = struct {
    filter: ?[]const u8 = null,
    filterOption: ?FilterOption = null,
};

/// An area of the repository open, a row of the sidebar, in the order of the rows: Issues is the
/// third, which is always there, the stash's comes and goes under it, the Reflog follows, as Tower
/// lists it under its others, and Files is the last, its key the next of the View menu. Its title
/// is `text`
/// (docs/adr/index.md#0213, docs/adr/0286-issues-are-an-area-of-the-window.md, docs/decisions.md).
pub const Area = enum {
    changes,
    history,
    issues,
    stash,
    reflog,
    files,

    /// The title of its row and of its item of the View menu.
    pub fn text(area: Area) []const u8 {
        return switch (area) {
            .changes => texts.changes,
            .history => texts.history,
            .stash => texts.stashed_changes,
            .issues => texts.issues,
            .reflog => texts.reflog,
            .files => texts.files,
        };
    }

    /// The help of its row.
    pub fn help(area: Area) []const u8 {
        return switch (area) {
            .changes => texts.changes_help,
            .history => texts.history_help,
            .stash => texts.stash_help,
            .issues => texts.issues_help,
            .reflog => texts.reflog_help,
            .files => texts.files_help,
        };
    }
};

/// The area `area.select` goes to.
pub const AreaChoice = struct {
    area: Area,
};

/// An entry of the reflog the area Reflog lists, by its place: 0 is the newest, `HEAD@{0}`.
pub const ReflogChoice = struct {
    entry: u32,
};

/// An issue, by its id: the row of the list, or an issue the detail names, that `issue.select`
/// selects (docs/adr/0286-issues-are-an-area-of-the-window.md).
pub const IssueChoice = struct {
    issue: []const u8,
};

/// The title or the description of the issue selected, which the detail edits in place:
/// `issue.text.edit` begins, `issue.text.save` writes what the form `IssueForm` holds of it, and
/// `issue.text.cancel` ends without writing.
pub const IssueTextChoice = struct {
    issueText: issues.IssueText,
};

/// The labels the issue selected is to have (`issue.labels`): those the issues have, by their
/// places in `IssuesModel.labels`, and new ones by their names.
pub const IssueLabels = struct {
    labels: []const u32 = &.{},
    newLabels: []const []const u8 = &.{},
};

/// The milestone the issue selected is to be in (`issue.milestone`): an open one, by its id; null
/// for none.
pub const IssueMilestone = struct {
    milestone: ?[]const u8 = null,
};

/// The issue the issue selected is to be a sub-issue of (`issue.parent`), by its id; null for none.
pub const IssueParent = struct {
    parent: ?[]const u8 = null,
};

/// The issues that are to block the issue selected (`issue.blockedBy`), by their ids.
pub const IssueBlockers = struct {
    blockedBy: []const []const u8 = &.{},
};

/// A milestone of the sidebar, by its id, whose issues `milestone.select` shows.
pub const MilestoneChoice = struct {
    milestone: []const u8,
};

/// The text of the issues' search field, which `issues.search` sets; empty for none.
pub const IssueSearch = struct {
    search: []const u8,
};

/// The text of the history's search field, which `history.search` sets; empty for none.
pub const HistorySearch = struct {
    search: []const u8,
};

/// The person whose commits the history lists (`history.author`), by their e-mail address, as a
/// commit's author has it (docs/decisions.md).
pub const AuthorChoice = struct {
    author: []const u8,
};

/// What the list of issues shows: the open ones or the closed ones (`issues.state`).
pub const IssueStateChoice = struct {
    state: IssueState,
};

/// How the area Issues lays out the issues (`issues.layout`): as a list, or as a board.
pub const IssuesLayoutChoice = struct {
    issuesLayout: IssuesLayout,
};

/// A card of the board moved (`issue.move`), or the issue selected by its workflow state's pop-up
/// or Issue › Move to (`WorkflowOption.move`): the issue, by its id, the column it goes to, by its
/// place among the board's columns, as `IssuesModel.columns` lists them, and the card it lands
/// right before there, by its id; none for after every other card of the column.
pub const IssueMoveChoice = struct {
    issue: []const u8,
    column: u32,
    before: ?[]const u8 = null,
};

/// A row of the dialog Edit Columns, by its place in `EditColumnsFields.columns`, which
/// `issues.columns.remove` removes.
pub const ColumnChoice = struct {
    column: u32,
};

/// A row of the dialog Edit Columns moved (`issues.columns.move`), by Move Up, Move Down or a drag:
/// the row, by its place, and the row it lands right before, by its place among the rows as they
/// are; none for after every other row.
pub const ColumnMove = struct {
    column: u32,
    beforeColumn: ?u32 = null,
};

/// The label the list of issues is filtered by (`issues.label`): its place in the repository's
/// labels, as `IssuesModel.labels` lists them; null for every label.
pub const LabelChoice = struct {
    label: ?u32 = null,
};

/// A tag of a commit, by its name.
pub const Tag = struct {
    tag: []const u8,
};

/// The params of the confirmation that deletes tags: the commit, and the one tag of it to delete,
/// or null for all of them.
pub const DeleteTagParams = struct {
    sha: []const u8,
    tag: ?[]const u8 = null,
};

pub const Shas = struct {
    shas: []const []const u8,
};

/// What a shell measured of the description of the commit the history shows, collapsed: it is
/// longer than the box it is drawn in, which shows the rest as it scrolls.
pub const DescriptionMeasured = struct {
    overflows: bool,
};

/// A link of the commit the history shows, clicked: the field it is in and its place among the
/// field's parts (`CommitDetails.summaryParts`, `descriptionParts`).
pub const MessageLinkChoice = struct {
    message: MessageField,
    part: u32,
};

pub const MessageField = enum { summary, description };

/// A link of the text of the issue selected, clicked (`issue.link.open`): of its description, or of
/// the comment at this place in the thread, and the link's place among the links of that text, in
/// their order. A link is the runs of a block, one after another, that link to the same address.
pub const IssueLinkChoice = struct {
    comment: ?u32 = null,
    link: u32,
};

/// Where dragged commits were dropped.
pub const DropTarget = union(enum) {
    /// Into the list of commits: right before the commit `sha`, the one of the row above the place,
    /// so under it, or at the newest end, over the first row, without one.
    commitList: MaybeSha,
    /// On a commit, which they are squashed into.
    commit: Commit,
    /// On a branch, which they are picked onto.
    branch: Branch,
};

pub const CommitDrag = struct {
    shas: []const []const u8,
    dropTarget: DropTarget,
};

/// What a confirmation that stashes the changes of the working tree was opened for: the rewrite of
/// the current branch that runs once they are stashed
/// (docs/adr/index.md#0210), a pull that rebases among them, a pull whose merge they are in the way
/// of, and, for the one that overwrites the branch's stash, the stash alone or the switch that
/// leaves the changes
/// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
pub const StashFor = enum {
    /// The rebase of the rebase dialog, onto the base its form holds.
    rebase,
    /// The rebase onto the compared branch, which the comparison's button starts with the strategy
    /// `rebase`.
    rebaseOntoCompared,
    /// A reorder: of the commits a drag dropped into the list, or of those moved by the keyboard.
    reorder,
    /// A squash of the commits a drag dropped on a commit.
    squash,
    /// The message of an older commit edited, which writes it and those after it again.
    editMessage,
    /// The autosquash of the current branch's `fixup!` and `squash!` commits.
    autosquash,
    /// The restack of a branch and those under it onto their parents
    /// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    restack,
    /// Stash All Changes: the stash and nothing after it.
    stash,
    /// A switch of branches that leaves the changes on the branch left.
    checkout,
    /// A pull that rebases the current branch (`Status.pullRebases`).
    pull,
    /// A pull that merges, which fetched and merged nothing: changes are in the way of its merge
    /// (`RemoteEnd.inTheWay`).
    pullMerge,
    /// A revert of a commit, which git refused over changes in its way (`PickEnd.inTheWay`).
    revert,
};

/// The params of `ConfirmOverwriteStashDialog`: what the stash is made for, the branch a switch
/// goes to, the commits a drag dropped and where, and the commit whose message is edited
/// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
pub const OverwriteStashParams = struct {
    stashFor: StashFor,
    branch: ?[]const u8 = null,
    remote: ?[]const u8 = null,
    shas: ?[]const []const u8 = null,
    dropTarget: ?DropTarget = null,
    sha: ?[]const u8 = null,
    /// The file a stash of `stash` takes alone.
    stashPath: ?[]const u8 = null,
    /// A stash of `stash` takes the files whose boxes are checked alone, where it is true.
    stashChecked: ?bool = null,
};

/// The params of `StashBeforeRebaseDialog`: what it was opened for, the commits a drag dropped
/// and where, for a reorder or a squash a drag asked for, the commit whose message is edited, and
/// the branch a restack is of, that of a branch's menu, null for the current branch. A move by the
/// keyboard is the app core's, and names neither. `ConfirmRebaseForcePushDialog` holds them too, of
/// the rewrite it warns of, one of the rebases, a reorder, a squash, an edit of a message or a
/// restack, which hands them to the question that follows it.
pub const StashBeforeRebaseParams = struct {
    stashFor: StashFor,
    shas: ?[]const []const u8 = null,
    dropTarget: ?DropTarget = null,
    sha: ?[]const u8 = null,
    branch: ?[]const u8 = null,
};

/// The params of `Op.Restack` and `Op.StashAndRestack`: the branch of a branch's menu, null for
/// the current branch (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub const RestackParams = struct {
    branch: ?[]const u8 = null,
};

/// The kind of git-flow's branch Start makes: the payload of `gitflow.start.open` and the params of
/// `GitFlowStartDialog` (docs/adr/0300-branches-follow-a-workflow.md).
pub const GitFlowStart = struct {
    kind: GitFlowKind,
};

/// The params of `Op.StashAndRebase`: whether its base is the rebase dialog's or the compared branch.
pub const StashForParams = struct {
    stashFor: StashFor,
};

/// The params of `Op.Rebase`: its base is the compared branch for `rebaseOntoCompared`, which the
/// warning of a force push confirmed; else the rebase dialog's.
pub const RebaseParams = struct {
    stashFor: ?StashFor = null,
};

/// The params of `Op.ReorderCommits`, `Op.StashAndReorder` and `Op.StashAndSquash`: the commits a
/// drag dropped and where; neither for commits moved by the keyboard.
pub const StashedDrop = struct {
    shas: ?[]const []const u8 = null,
    dropTarget: ?DropTarget = null,
};

/// The params of `SquashDialog` and `Op.SquashCommits`: the commits a drag dropped and the commit
/// it dropped them on, which every way to them gives.
pub const SquashDrop = struct {
    shas: ?[]const []const u8 = null,
    dropTarget: ?DropTarget = null,
};

pub const Repository = struct {
    repository: []const u8,
};

/// The repository a view or a call is about, or none for the current one.
pub const MaybeRepository = struct {
    repository: ?[]const u8 = null,
};

/// A worktree of the current repository, named by the absolute path of its folder, as
/// `git worktree list` names it and `WorktreeInfo.path` has it: the main one or a linked one
/// (docs/adr/index.md#0115).
pub const Worktree = struct {
    worktree: []const u8,
};

/// A submodule of the working tree open, as a row of the sidebar names it (`SubmoduleItem`): its
/// folder relative to the top of the working tree, and the same folder absolute, the repository a
/// window of its own opens.
pub const Submodule = struct {
    submodule: []const u8,
    repository: []const u8,
};

/// An option of the next commit, which `commitOptions.toggle` turns on or off, in the order of
/// the menu that offers them
/// (docs/adr/index.md#0171).
pub const CommitOption = enum { bypassHooks, signedOffBy, allowEmpty };

pub const CommitOptionToggle = struct {
    option: CommitOption,
};

/// Whose a commit template is: git's, the file `commit.template` names, or GitDesk's, kept with the
/// settings (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
pub const CommitTemplateSource = enum { git, gitdesk };

/// A commit template the menu of the commit form offers, which `commitTemplate.pick` fills the form
/// with: git's, or GitDesk's by its place in the settings' list.
pub const CommitTemplatePick = struct {
    source: CommitTemplateSource,
    /// The place of GitDesk's in the settings' list; 0 for git's.
    place: u32 = 0,
};

pub const MergeStrategy = enum {
    merge,
    squash,
    rebase,

    /// The strategy as the menu under the comparison's button offers it, and the button while it
    /// is picked.
    pub fn text(strategy: MergeStrategy) []const u8 {
        return switch (strategy) {
            .merge => "Create a merge commit",
            .squash => "Squash and merge",
            .rebase => "Rebase",
        };
    }
};

pub const MergeStrategyChoice = struct {
    strategy: MergeStrategy,
};

pub const RemoveRepositoryChoice = struct {
    moveToTrash: ?bool = null,
};

pub const MaybeBranch = struct {
    branch: ?[]const u8 = null,
};

/// The branch a checkout goes to, as the action or the menu that asked for it names it: a local
/// one, or with `remote` a remote's, whose local branch is checked out or made; neither for the
/// one the history shows, or the one just created
/// (docs/adr/index.md#0215).
pub const CheckoutParams = struct {
    branch: ?[]const u8 = null,
    remote: ?[]const u8 = null,
};

/// A commit that may be named; what the menu bar's items of a commit are given: the one commit
/// the history has selected, null while none or several are
/// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub const MaybeSha = struct {
    sha: ?[]const u8 = null,
};

/// The commit a new branch starts at.
pub const StartPoint = struct {
    startPoint: []const u8,
};

/// The commit a new branch starts at, or none for the current branch.
pub const MaybeStartPoint = struct {
    startPoint: ?[]const u8 = null,
};

/// What the dialog that creates a branch holds: the commit it starts at, or none for the current
/// branch; and opened from the cherry-pick dialog (`picksCommit`), the commit that dialog picks,
/// which the branch made takes, as GitHub Desktop's `startCherryPickWithBranchName` does.
pub const NewBranchParams = struct {
    startPoint: ?[]const u8 = null,
    sha: ?[]const u8 = null,
    picksCommit: ?bool = null,
};

/// What Commit › Create Branch from Commit… is given: the one commit the history has selected,
/// which its condition reads, as the start of the branch; null while none or several are
/// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub const SelectedStart = struct {
    sha: ?[]const u8 = null,
    startPoint: ?[]const u8 = null,
};

/// Where the changes go when the branch is switched: they stay on the
/// branch, stashed, or come along.
pub const LeaveOrBring = enum {
    leave,
    bring,

    /// The choice without the branches it names, which the dialog's model words.
    pub fn text(choice: LeaveOrBring) []const u8 {
        return switch (choice) {
            .leave => "Leave my changes",
            .bring => "Bring my changes",
        };
    }
};

pub const SwitchBranchChoice = struct {
    changes: LeaveOrBring,
};

pub const DeleteBranchChoice = struct {
    deleteRemote: ?bool = null,
};

/// What the merge dialog opens with: each fills the field of its name.
pub const MergeParams = struct {
    branch: ?[]const u8 = null,
    mergeOrSquash: ?MergeOrSquash = null,
};

pub const OpenExternalParams = struct {
    path: ?[]const u8 = null,
    worktree: ?[]const u8 = null,
};

pub const CopyParams = struct {
    path: ?[]const u8 = null,
    sha: ?[]const u8 = null,
    branch: ?[]const u8 = null,
    /// The remote of the branch of a remote's row menu: its name is copied as `origin/feature`.
    remote: ?[]const u8 = null,
};

/// What Export as ZIP… writes the files of: the tag an item of a commit's menu carries, else the
/// branch of a branch's menu, else the commit of a commit's menu.
pub const ExportParams = struct {
    sha: ?[]const u8 = null,
    branch: ?[]const u8 = null,
    tag: ?[]const u8 = null,
};

pub const CherryPickParams = struct {
    sha: ?[]const u8 = null,
    shas: ?[]const []const u8 = null,
};

/// A file that may be named; what the menu bar's items of a file are given: the changed file
/// selected in the changes, the file of a commit selected in the history, null while none is
/// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub const MaybePath = struct {
    path: ?[]const u8 = null,
};

/// The file a stash takes alone, the changed file whose menu stashes it, as Tower's "Stash
/// <file>" does, or the files whose boxes are checked; neither where a stash takes every change
/// (docs/decisions.md).
pub const StashPath = struct {
    stashPath: ?[]const u8 = null,
    stashChecked: ?bool = null,
};

/// The files a stash takes alone, the others left; null where it takes every change
/// (docs/decisions.md).
pub const StashFiles = struct {
    paths: ?[]const []const u8 = null,
};

/// Where the dialog that creates a repository starts, its folder and its name, from the path the
/// dialog that adds one holds, which its "create a repository" takes the place of; and what that
/// action is given (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub const NewRepositoryAt = struct {
    name: ?[]const u8 = null,
    path: ?[]const u8 = null,
};

pub const SetCommitOptionParams = struct {
    option: CommitOption,
};

pub const SetMergeStrategyParams = struct {
    strategy: MergeStrategy,
};

/// The order of the commits of the history picked, which `history.order.set` carries.
pub const HistoryOrder = struct {
    order: CommitOrder,
};

/// What `Op.SaveHistoryOptions` changes: the order it names, or with none the graph shown or
/// hidden.
pub const SaveHistoryOptionsParams = struct {
    order: ?CommitOrder = null,
};
