//! The types of the values GitDesk's machine describes (machine.zig): the
//! live state, the params and the view model of a view, the items of its
//! lists, the payload of an action, the request, the subject, the result and
//! the progress of an operation, the data of an error and of a notification,
//! and the fields of a form.
//!
//! What a type can't say, such as a path that must not be empty, the app core
//! checks.

pub const Path = struct {
    path: []const u8,
};

pub const Branch = struct {
    branch: []const u8,
};

pub const Commit = struct {
    sha: []const u8,
};

pub const LineRange = struct {
    path: []const u8,
    from: u32,
    to: u32,
};

pub const Hunk = struct {
    path: []const u8,
    hunk: u32,
};

pub const CommitInfo = struct {
    sha: []const u8,
    summary: []const u8,
    pushed: bool,
    tags: []const []const u8,
};

pub const ChangeKind = enum { new, modified, deleted };

pub const Change = struct {
    path: []const u8,
    kind: ChangeKind,
};

pub const Operation = enum { merge, rebase, cherryPick };

pub const Status = struct {
    /// A git status snapshot is versioned: executors return a fresh one with every result, and a
    /// higher version is newer.
    version: u64,
    /// The path of the repository; this identifies it.
    repository: ?[]const u8 = null,
    branch: []const u8,
    defaultBranch: []const u8,
    branches: []const []const u8,
    published: []const []const u8,
    remote: bool,
    ahead: u32,
    behind: u32,
    unpushedTags: u32,
    changes: []const Change,
    stash: bool,
    operation: ?Operation = null,
    conflicts: []const []const u8,
    /// The newest commits (first page); commits[0] is HEAD.
    commits: []const CommitInfo,
    totalCommits: u32,
};

pub const StatusResult = struct {
    status: Status,
};

pub const RepositoryResult = struct {
    status: Status,
    /// The path of the repository the operation made current.
    repository: []const u8,
};

pub const CompareResult = struct {
    status: Status,
    /// The commits the branch has that the compared one hasn't.
    ahead: []const []const u8,
    /// The commits the compared branch has that the branch hasn't.
    behind: []const []const u8,
};

pub const UndoCommitResult = struct {
    status: Status,
    /// The message of the commit that was undone, for the commit form.
    message: []const u8,
};

/// The result of an operation after which no repository may be current.
pub const MaybeStatus = struct {
    /// The status of the repository that is current now, if one is.
    status: ?Status = null,
};

pub const Subject = struct {
    repository: ?[]const u8 = null,
};

pub const Progress = struct {
    phase: ?[]const u8 = null,
    percent: ?f64 = null,
};

pub const InFlight = struct {
    id: u64,
    op: []const u8,
    task: ?[]const u8 = null,
    progress: ?Progress = null,
};

pub const Notice = struct {
    op: []const u8,
    task: ?[]const u8 = null,
    @"error": []const u8,
    cause: []const u8,
};

pub const ViewModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
};

pub const IdentityFields = struct {
    name: ?[]const u8 = null,
    email: ?[]const u8 = null,
};

pub const NameFields = struct {
    name: ?[]const u8 = null,
};

pub const PathFields = struct {
    path: ?[]const u8 = null,
};

pub const CloneFields = struct {
    source: ?[]const u8 = null,
    path: ?[]const u8 = null,
};

pub const RemoteFields = struct {
    remoteUrl: ?[]const u8 = null,
};

pub const AliasFields = struct {
    alias: ?[]const u8 = null,
};

pub const WorktreeFields = struct {
    name: ?[]const u8 = null,
    path: ?[]const u8 = null,
    branch: ?[]const u8 = null,
};

pub const CommitMessageFields = struct {
    summary: ?[]const u8 = null,
    description: ?[]const u8 = null,
};

pub const CreateRepositoryFields = struct {
    name: ?[]const u8 = null,
    path: ?[]const u8 = null,
    description: ?[]const u8 = null,
    readme: ?bool = null,
};

pub const CreateRepositoryMessages = struct {
    name: ?[]const u8 = null,
    path: ?[]const u8 = null,
    description: ?[]const u8 = null,
    readme: ?[]const u8 = null,
};

pub const BranchPickFields = struct {
    branch: ?[]const u8 = null,
};

pub const MergeOrSquash = enum { merge, squash };

pub const MergeFields = struct {
    branch: ?[]const u8 = null,
    strategy: ?MergeOrSquash = null,
};

pub const MergeMessages = struct {
    branch: ?[]const u8 = null,
    strategy: ?[]const u8 = null,
};

pub const IdentityForm = struct {
    valid: bool,
    errors: IdentityFields,
    hints: IdentityFields,
    values: IdentityFields,
};

pub const NameForm = struct {
    valid: bool,
    errors: NameFields,
    hints: NameFields,
    values: NameFields,
};

pub const PathForm = struct {
    valid: bool,
    errors: PathFields,
    hints: PathFields,
    values: PathFields,
};

pub const CloneForm = struct {
    valid: bool,
    errors: CloneFields,
    hints: CloneFields,
    values: CloneFields,
};

pub const RemoteForm = struct {
    valid: bool,
    errors: RemoteFields,
    hints: RemoteFields,
    values: RemoteFields,
};

pub const AliasForm = struct {
    valid: bool,
    errors: AliasFields,
    hints: AliasFields,
    values: AliasFields,
};

pub const WorktreeForm = struct {
    valid: bool,
    errors: WorktreeFields,
    hints: WorktreeFields,
    values: WorktreeFields,
};

pub const CommitMessageForm = struct {
    valid: bool,
    errors: CommitMessageFields,
    hints: CommitMessageFields,
    values: CommitMessageFields,
};

pub const CreateRepositoryForm = struct {
    valid: bool,
    errors: CreateRepositoryMessages,
    hints: CreateRepositoryMessages,
    values: CreateRepositoryFields,
};

pub const BranchPickForm = struct {
    valid: bool,
    errors: BranchPickFields,
    hints: BranchPickFields,
    values: BranchPickFields,
};

pub const MergeForm = struct {
    valid: bool,
    errors: MergeMessages,
    hints: MergeMessages,
    values: MergeFields,
};

pub const Prompts = struct {
    removingRepositories: ?bool = null,
    discardingChanges: ?bool = null,
    discardingChangesPermanently: ?bool = null,
    discardingStash: ?bool = null,
    checkingOutCommit: ?bool = null,
    forcePushing: ?bool = null,
    undoCommit: ?bool = null,
    removingWorktrees: ?bool = null,
    committingHiddenChanges: ?bool = null,
};

pub const BranchSwitchBehavior = enum { ask, bring, stash };

pub const Settings = struct {
    prompts: ?Prompts = null,
    branchSwitchBehavior: ?BranchSwitchBehavior = null,
};

pub const Form = struct {
    valid: bool,
    errors: []const FieldText,
    hints: []const FieldText,
};

pub const App = struct {
    welcomeCompleted: bool,
    hasRepositories: bool,
};

pub const RemoteStatus = enum { noRemote, unpublishedBranch, upToDate, ahead, behind, diverged, busy };

pub const Repo = struct {
    remoteStatus: RemoteStatus,
    hasChanges: bool,
    hasIncludedChanges: bool,
    allowEmptyCommit: bool,
    amending: bool,
    canUndoCommit: bool,
    hasStash: bool,
    branchIsDefault: bool,
    /// The branch that branch actions act on (the one of the open BranchContextMenu, else the
    /// current one) is the default branch.
    actsOnDefaultBranch: bool,
    branchPublished: bool,
    hasRemote: bool,
    operation: ?Operation = null,
    conflictedFiles: u32,
};

pub const Selection = struct {
    file: ?[]const u8 = null,
    diffShown: bool,
    diffCanExpand: bool,
    commitIsHead: bool,
    commitPushed: bool,
    commitHasTag: bool,
};

pub const History = struct {
    comparing: bool,
    hasMore: bool,
};

pub const StatePrompts = struct {
    removingRepositories: bool,
    discardingChanges: bool,
    discardingChangesPermanently: bool,
    discardingStash: bool,
    checkingOutCommit: bool,
    forcePushing: bool,
    undoCommit: bool,
    removingWorktrees: bool,
    committingHiddenChanges: bool,
};

pub const StateSettings = struct {
    prompts: StatePrompts,
    branchSwitchBehavior: BranchSwitchBehavior,
};

pub const Forms = struct {
    WelcomeConfigureGit: ?Form = null,
    CreateRepositoryDialog: ?Form = null,
    AddLocalRepositoryDialog: ?Form = null,
    CloneRepositoryDialog: ?Form = null,
    RepositorySettingsDialog: ?Form = null,
    CreateAliasDialog: ?Form = null,
    AddWorktreeDialog: ?Form = null,
    CreateBranchDialog: ?Form = null,
    RenameBranchDialog: ?Form = null,
    MergeDialog: ?Form = null,
    RebaseDialog: ?Form = null,
    CreateTagDialog: ?Form = null,
    CherryPickDialog: ?Form = null,
    AppSettingsDialog: ?Form = null,
    CommitMessageForm: ?Form = null,
};

pub const State = struct {
    app: App,
    repo: Repo,
    selection: Selection,
    history: History,
    settings: StateSettings,
    forms: Forms,
};

pub const HelpTopic = enum { reportIssue, contactSupport, userGuides, keyboardShortcuts, logs };

pub const HelpOpen = struct {
    topic: HelpTopic,
};

pub const IdentityModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?IdentityForm = null,
};

pub const FileChange = struct {
    path: []const u8,
    kind: ChangeKind,
    included: bool,
    selected: bool,
};

pub const Layout = enum { unified, split };

pub const DiffLineKind = enum { context, added, removed };

/// A line of a hunk, without the sign in front of it.
pub const DiffLine = struct {
    kind: DiffLineKind,
    /// The number of the line in the old file; an added line has none.
    oldLine: ?u32 = null,
    /// The number of the line in the new file; a removed line has none.
    newLine: ?u32 = null,
    text: []const u8,
    /// The file ends with this line, and without a line break.
    noNewline: bool = false,
};

/// A hunk of the diff of one file: where it starts in the old and the new
/// file, how many lines of each it holds, and its lines.
pub const DiffHunk = struct {
    /// The line that begins the hunk in a patch: `@@ -4,7 +4,8 @@ fn main()`.
    header: []const u8,
    oldStart: u32,
    oldLines: u32,
    newStart: u32,
    newLines: u32,
    lines: []const DiffLine,
};

/// What a diff holds: the lines of a text file, or none, because the file
/// is binary or its patch is longer than the executor reads.
pub const DiffContent = enum { text, binary, tooLong };

pub const DiffRowKind = enum { hunk, context, added, removed };

/// A row of a diff as a view lists it: the header of a hunk, then its lines.
pub const DiffRow = struct {
    kind: DiffRowKind,
    /// The index of the hunk the row belongs to: what `diff.expand` names.
    hunk: u32,
    oldLine: ?u32 = null,
    newLine: ?u32 = null,
    /// The header of the hunk, or the line without its sign.
    text: []const u8,
    noNewline: bool = false,
};

/// The rows of a diff: how many there are, and the first of them. The
/// list `diffLines` has them all.
pub const DiffRows = struct {
    total: u32,
    items: []const DiffRow,
};

pub const DiffView = struct {
    /// Null for the diff of a commit.
    path: ?[]const u8 = null,
    canExpand: bool,
    layout: Layout,
    hideWhitespace: bool,
    content: DiffContent,
    lines: DiffRows,
};

pub const Banner = struct {
    operation: Operation,
    conflicts: u32,
};

pub const ChangesModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    branch: ?[]const u8 = null,
    files: ?[]const FileChange = null,
    diff: ?DiffView = null,
    commitButton: ?[]const u8 = null,
    lastCommit: ?[]const u8 = null,
    banner: ?Banner = null,
    form: ?CommitMessageForm = null,
};

pub const Direction = enum { up, down };

pub const ExpandDiff = struct {
    hunk: u32,
    direction: ?Direction = null,
};

pub const CommitSubmit = struct {
    hasChangesHiddenByFilter: ?bool = null,
};

pub const CommitList = struct {
    total: u32,
    loaded: u32,
    /// The first page; slice reads the others.
    items: []const CommitInfo,
};

pub const CompareTab = enum { ahead, behind };

pub const Compare = struct {
    comparing: bool,
    compareBranch: ?[]const u8 = null,
    tab: CompareTab,
    ahead: []const []const u8,
    behind: []const []const u8,
};

pub const HistoryModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    commits: ?CommitList = null,
    compare: ?Compare = null,
};

pub const Shas = struct {
    shas: []const []const u8,
};

pub const DropTarget = enum { commitList, commit, branch };

pub const CommitDrag = struct {
    shas: []const []const u8,
    dropTarget: DropTarget,
    onto: ?[]const u8 = null,
};

pub const StashModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    branch: ?[]const u8 = null,
    hasStash: ?bool = null,
};

pub const ReorderDrag = struct {
    shas: []const []const u8,
    onto: []const u8,
};

pub const RepositoryItem = struct {
    path: []const u8,
    name: []const u8,
};

pub const RepositoryListModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    repositories: ?[]const RepositoryItem = null,
    current: ?[]const u8 = null,
};

pub const Repository = struct {
    repository: []const u8,
};

pub const BranchItem = struct {
    name: []const u8,
    current: bool,
    isDefault: bool,
    published: bool,
};

pub const BranchListModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    branches: ?[]const BranchItem = null,
};

pub const Worktree = struct {
    worktree: []const u8,
};

pub const DiffLayout = struct {
    layout: Layout,
};

pub const CommitOption = enum { bypassHooks, signedOffBy, allowEmpty };

pub const CommitOptionToggle = struct {
    option: CommitOption,
};

pub const MergeStrategy = enum { merge, squash, rebase };

pub const MergeStrategyChoice = struct {
    strategy: MergeStrategy,
};

pub const CreateRepositoryModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?CreateRepositoryForm = null,
};

pub const PathModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?PathForm = null,
};

pub const CloneModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?CloneForm = null,
};

pub const RemoteModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?RemoteForm = null,
};

pub const RemoveRepositoryChoice = struct {
    moveToTrash: ?bool = null,
};

pub const AliasModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?AliasForm = null,
};

pub const MaybeBranch = struct {
    branch: ?[]const u8 = null,
};

pub const WorktreeModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?WorktreeForm = null,
};

pub const MaybeSha = struct {
    sha: ?[]const u8 = null,
};

pub const NameModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?NameForm = null,
};

pub const LeaveOrBring = enum { leave, bring };

pub const SwitchBranchChoice = struct {
    changes: LeaveOrBring,
};

pub const DeleteBranchChoice = struct {
    deleteRemote: ?bool = null,
};

pub const MergeParams = struct {
    branch: ?[]const u8 = null,
    strategy: ?MergeStrategy = null,
};

pub const MergeModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?MergeForm = null,
};

pub const BranchPickModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    form: ?BranchPickForm = null,
};

pub const ConflictsModel = struct {
    activity: ?[]const InFlight = null,
    notice: ?Notice = null,
    operation: ?Operation = null,
    conflicts: ?[]const []const u8 = null,
};

pub const DiscardParams = struct {
    path: ?[]const u8 = null,
    from: ?u32 = null,
    to: ?u32 = null,
    /// The whole hunk around the lines `from` to `to` is meant, not the lines alone.
    wholeHunk: ?bool = null,
};

/// How much of the changes a discard throws away.
pub const DiscardScope = enum { all, file, lines, hunk };

pub const DiscardRequest = struct {
    scope: DiscardScope,
    /// The changed file, for every scope but `all`.
    path: ?[]const u8 = null,
    /// The lines of the diff, for `lines`; for `hunk`, lines of the hunk.
    from: ?u32 = null,
    to: ?u32 = null,
};

pub const AppState = struct {
    welcomeCompleted: bool,
    repositories: []const []const u8,
    current: ?[]const u8 = null,
    status: ?Status = null,
    /// The name and email of git's config.
    identity: ?Identity = null,
    /// What is left out keeps its default.
    settings: ?Settings = null,
    /// The repositories that are shown under another name than the last part of their path.
    aliases: []const RepositoryAlias = &.{},
};

pub const RepositoryAlias = struct {
    /// The path of the repository.
    repository: []const u8,
    alias: []const u8,
};

pub const Identity = struct {
    name: []const u8,
    email: []const u8,
};

pub const OpenExternalParams = struct {
    path: ?[]const u8 = null,
    repository: ?[]const u8 = null,
    worktree: ?[]const u8 = null,
    topic: ?HelpTopic = null,
};

pub const CopyParams = struct {
    path: ?[]const u8 = null,
    sha: ?[]const u8 = null,
    branch: ?[]const u8 = null,
    repository: ?[]const u8 = null,
    text: ?[]const u8 = null,
};

pub const ClipboardText = struct {
    text: []const u8,
};

pub const CreateBranchRequest = struct {
    name: []const u8,
    from: ?[]const u8 = null,
};

pub const CheckoutRequest = struct {
    branch: []const u8,
    stash: bool,
};

pub const From = enum { default };

pub const MergeFrom = struct {
    mergeFrom: ?From = null,
};

pub const MergeRequest = struct {
    branch: []const u8,
    strategy: MergeStrategy,
};

pub const CherryPickParams = struct {
    sha: ?[]const u8 = null,
    shas: ?[]const []const u8 = null,
    onto: ?[]const u8 = null,
};

pub const ConflictChoice = enum { ours, theirs, undo };

pub const ResolveConflictRequest = struct {
    path: []const u8,
    choice: ConflictChoice,
};

pub const MaybePath = struct {
    path: ?[]const u8 = null,
};

pub const LoadDiffParams = struct {
    path: ?[]const u8 = null,
    shas: ?[]const []const u8 = null,
    hunk: ?u32 = null,
    direction: ?Direction = null,
};

pub const DiffKind = enum { working, commit, commits, stash, expand };

pub const DiffRequest = struct {
    kind: DiffKind,
    /// For `expand`: the kind of the diff that is shown, which gets more context.
    of: ?DiffKind = null,
    path: ?[]const u8 = null,
    /// The selected commits: for `commits`, for `commit` (a file of them) and for expanding either.
    shas: ?[]const []const u8 = null,
    /// For `expand`: the lines of the new file to show, beside the changes
    /// and the context around them.
    shown: ?[]const LineSpan = null,
    wholeFile: ?bool = null,
};

/// The lines `from` to `to` of a file, counted from 1.
pub const LineSpan = struct {
    from: u32,
    to: u32,
};

/// The diff of one file. A diff of commits without a file has no hunks.
pub const LoadedDiff = struct {
    path: ?[]const u8 = null,
    canExpand: bool,
    content: DiffContent = .text,
    hunks: []const DiffHunk = &.{},
};

/// What a refresh reads beside the status: the diff that is shown, again.
pub const RefreshRequest = struct {
    diff: ?DiffRequest = null,
};

pub const RefreshResult = struct {
    status: Status,
    /// The diff the request asked for, if its file is still a change.
    diff: ?LoadedDiff = null,
};

pub const DiffResult = struct {
    diff: LoadedDiff,
    status: ?Status = null,
};

pub const SaveDiffSettingsParams = struct {
    layout: ?Layout = null,
};

pub const SetCommitOptionParams = struct {
    option: CommitOption,
};

pub const SetMergeStrategyParams = struct {
    strategy: MergeStrategy,
};

pub const CommitFlag = enum { bypassHooks, signedOffBy };

pub const CommitRequest = struct {
    summary: []const u8,
    description: []const u8,
    paths: []const []const u8,
    allowEmpty: bool,
    options: []const CommitFlag,
};

pub const CommitsOnto = struct {
    shas: []const []const u8,
    onto: ?[]const u8 = null,
};

pub const HistoryPage = struct {
    offset: u32,
    limit: u32,
};

pub const HistoryResult = struct {
    commits: []const CommitInfo,
    total: u32,
    status: ?Status = null,
};

// ---- requests: what an executor is handed, beside the repository of the subject ----

pub const CreateRepositoryRequest = struct {
    /// Where the repository is created: the folder of the form and the name in it.
    path: []const u8,
    description: []const u8,
    readme: bool,
};

pub const CloneRequest = struct {
    /// The URL git clones from.
    source: []const u8,
    /// Where the clone goes: the folder of the form and the last part of the source in it.
    path: []const u8,
};

pub const RemoteSettings = struct {
    /// The URL of origin; null leaves the remote as it is.
    remoteUrl: ?[]const u8 = null,
};

pub const RemoveRepositoryRequest = struct {
    /// The path of the repository GitDesk forgets.
    repository: []const u8,
    moveToTrash: bool,
    /// The repository that is current afterwards, whose status the result carries; null if none is.
    current: ?[]const u8 = null,
};

pub const AddWorktreeRequest = struct {
    /// Where the worktree is created: the folder of the form and the name in it.
    path: []const u8,
    /// The branch it checks out.
    branch: []const u8,
};

pub const RenameBranchRequest = struct {
    branch: []const u8,
    /// Its new name.
    name: []const u8,
};

pub const DeleteBranchRequest = struct {
    branch: []const u8,
    deleteRemote: bool,
};

pub const CherryPickRequest = struct {
    shas: []const []const u8,
    /// The branch the commits are picked onto.
    branch: []const u8,
};

pub const SquashRequest = struct {
    shas: []const []const u8,
    /// The commit they are squashed into.
    onto: []const u8,
};

pub const TagRequest = struct {
    name: []const u8,
    /// The commit that is tagged.
    sha: []const u8,
};

pub const Tags = struct {
    tags: []const []const u8,
};

/// How a diff is shown.
pub const DiffSettings = struct {
    layout: Layout,
    hideWhitespace: bool,
};

pub const IgnoreRequest = struct {
    /// The line added to `.gitignore`: a path, or `*.ext`.
    pattern: []const u8,
};

/// What is opened outside GitDesk, and with what
/// (docs/adr/0040-an-open-request-names-its-target.md).
pub const ExternalTarget = enum {
    /// `path` in the editor, in a terminal, in the file manager (a file is revealed), with the
    /// default program of its type, or with a program the user picks.
    editor,
    terminal,
    fileManager,
    defaultProgram,
    chooser,
    /// The help page or folder of `topic`.
    help,
    /// The global git config file, in the editor.
    gitConfig,
};

pub const OpenRequest = struct {
    target: ExternalTarget,
    /// The folder or file, absolute.
    path: ?[]const u8 = null,
    topic: ?HelpTopic = null,
};

/// What a form says about one of its fields.
pub const FieldText = struct { field: []const u8, text: []const u8 };
