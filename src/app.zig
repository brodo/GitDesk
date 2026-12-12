//! GitDesk's app core: the pure, project-specific part of the core
//! (docs/architecture.md, section 1). It owns the model of repositories and
//! implements the hooks the runtime of the UI machine library calls
//! (`uim.Runtime(M).App.of(&app)`):
//!
//! - `state` projects the model to the live state the machine's conditions read
//! - `prepare` makes the request of a call from the model, once
//! - `subject` names what a call acts on: a repository, or git's global config
//! - `step` orders the steps of a call (app/steps.zig), from the command table
//!   (app/steps/commands.zig), and folds what each brought into the model
//!   (app/steps/folds.zig); it refuses a result that breaks a rule of
//!   `app/check.zig`. `applyError` and `onExternal` fold the errors no step
//!   saw and the changes from outside
//! - `viewModel` and `slice` say what each view renders, and `doing` what a
//!   call is doing
//! - `edit`, `onOpen` and `onClose` keep the values of the forms in a
//!   `uim.FormStore`, and `validate` checks them; `onRefused` and `applyError`
//!   hear of a submit a form refused, after which every error of it shows
//!
//! Each hook is called for one operation, view, form or list, known at
//! compile time, with the types of that one. The calls in flight are the
//! runtime's: `state` and `viewModel` are handed them. The hooks that only
//! read (`state`, `prepare`, `subject`, `viewModel`, `slice`, `doing`,
//! `whyNot`, `validate`) take `*const App`, and hand the model of the window
//! they are about to the functions they call as `*const Window`.
//!
//! No IO happens here. Git facts arrive as data: a `Status` snapshot from the
//! `Git.Status` that ends most operations (types.zig). A repository is
//! identified by the path of its working tree.
//!
//! The model owns its values: a hook copies what it keeps (`Held`), and a
//! view model points into the model, which stays as it is until the next
//! message.
//!
//! This file holds the model of a window (`Window`). What every window shares
//! (`Shared`) is app/shared.zig, and `App`, which the runtime calls, is
//! app/windows.zig; the window's history, selection, lines picked, status,
//! notice, form hooks and draft are a file each in `app/` (`history`,
//! `selection`, `picks`, `status`, `notices`, `form_hooks`, `drafts`), whose
//! functions the window names.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const Always = uim.Always;
const gitdesk = @import("gitdesk_machine");
pub const check = @import("app/check.zig");
pub const forms = @import("app/forms.zig");
pub const diffs = @import("app/diffs.zig");
pub const lines = @import("app/lines.zig");
pub const Held = @import("app/held.zig").Held;
const PathIndex = @import("app/path_index.zig").PathIndex;
const StatusIndex = @import("app/status_index.zig").StatusIndex;
pub const CommitList = @import("app/commit_list.zig").CommitList;
const requests = @import("app/requests.zig");
const steps = @import("app/steps.zig");
const folds = @import("app/steps/folds.zig");
const view_models = @import("app/view_models.zig");
const changes_filter = @import("app/filter.zig");
const keyboard_move = @import("app/move.zig");
const upstream = @import("app/upstream.zig");
const fixups = @import("app/fixups.zig");
const completions = @import("app/completion.zig");
const commit_drafts = @import("app/drafts.zig");
const shared_state = @import("app/shared.zig");
pub const Shared = shared_state.Shared;
const Handoff = shared_state.Handoff;
const commit_history = @import("app/history.zig");
const area_issues = @import("app/issues.zig");
const edit_columns = @import("app/columns.zig");
const message_links = @import("app/links.zig");
const commit_message = @import("app/message.zig");
const area_reflog = @import("app/reflog.zig");
const area_files = @import("app/files.zig");
pub const HistoryModel = commit_history.HistoryModel;
pub const BranchOf = commit_history.BranchOf;
const selections = @import("app/selection.zig");
pub const Selection = selections.Selection;
pub const namesTwice = selections.namesTwice;
const line_picks = @import("app/picks.zig");
const taken_status = @import("app/status.zig");
const notices = @import("app/notices.zig");
pub const Failure = notices.Failure;
const FetchedRemote = notices.FetchedRemote;
const form_hooks = @import("app/form_hooks.zig");
const windows = @import("app/windows.zig");
pub const App = windows.App;
pub const texts = @import("app/texts.zig");
const must = uim.must;

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Rt = uim.Runtime(M);
pub const OpError = Rt.OpError;
/// A request in flight, as the runtime hands it to `state` and `viewModel`.
pub const Running = Rt.Running;

/// The branch the dialog of a merge or of a rebase picked last, and what a merge of it into HEAD
/// would do: null while `Op.PreviewMerge` reads it.
pub const MergePreview = struct {
    branch: []const u8,
    merge: ?t.Mergeability = null,
};

/// How often the current repository is fetched in the background: the interval of `Fetch.Due`.
pub const auto_fetch_every: uim.Every = .minutes(5);
/// How often `Clock.Minute` posts `minute` with the time, for the times worded by how long ago,
/// and at once as a working tree opens, so the first rows are worded by it
/// (docs/adr/index.md#0157,
/// docs/adr/index.md#0158).
pub const minute: uim.Every = uim.Every.minutes(1).atOnce();

/// The oldest git GitDesk runs with: a restack writes the step `update-ref` of a rebase
/// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md). The start ends with `Git.TooOld` on an
/// older one (docs/adr/index.md#0162).
pub const oldest_git: t.Version = .{ .major = 2, .minor = 38, .patch = 0 };

/// What the model holds of a repository before its first status arrives.
pub const empty_status: t.Status = .{
    .version = 0,
    .tip = .unborn,
    .branch = "main",
    .defaultBranch = "main",
    .branches = &.{"main"},
    .published = &.{},
    .remote = false,
    .ahead = 0,
    .behind = 0,
    .unpushedTags = 0,
    .changes = &.{},
    .stash = false,
    .conflicts = &.{},
    .commits = &.{},
    .totalCommits = 0,
};

/// What the selected file is a file of.
pub const FileOf = t.FileOf;

/// The fields of a form the user edited, by their index in the form's fields type.
pub const Touched = std.bit_set.Integer(max_fields);
const max_fields = 32;

comptime {
    for (@typeInfo(M.Form).@"enum".field_names) |name| {
        if (@typeInfo(M.FieldsOf(@field(M.Form, name))).@"struct".field_names.len > max_fields)
            @compileError("the form " ++ name ++ " has more fields than `Touched` holds");
    }
}

/// The model of a window: its repository, what it shows of it, and its forms
/// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
/// The app core keeps one per open window, by its id, and one for what runs in
/// no window, the start and the quit.
pub const Window = struct {
    gpa: Allocator,
    /// What every window shares.
    shared: *Shared,
    /// The id of the window; 0 for no window.
    id: u64 = 0,
    /// The repository the window was opened for, its params; null for the window of none.
    opened_for: Held([]const u8) = .{},
    /// The window's start, `Op.OpenWindow`, still opens the repository it was opened for: a quit
    /// saves the window by it, which the start records once it opens.
    opening: bool = false,
    /// The working tree a call read for this window as it opened, which `Op.OpenWindow` takes.
    handed: Held(Handoff) = .{},
    /// A clone, a create or an add made in the window made what another window has open, which
    /// came to the front: its dialog closes. Where the window opens what it made, its views close.
    made: bool = false,
    /// The repository the window was opened for couldn't be opened: `MissingRepositoryView` says
    /// so, until it is opened or removed.
    missing: bool = false,
    /// When the user last acted in the window, as the app core counts what it hears: the one acted
    /// in last is the one a quit saves last, the one in front.
    acted: u64 = 0,

    /// The path of the current repository, as the list holds it.
    current: Held([]const u8) = .{},
    /// The working tree open in the current repository, where it is another of its worktrees than
    /// its own folder: what the calls act on (`workTree`)
    /// (docs/adr/index.md#0115).
    worktree: Held([]const u8) = .{},
    /// The box "Do not show this message again" of the confirmation shown is ticked. A
    /// confirmation opens with it clear.
    dont_show_again: bool = false,
    /// What the repository settings started with, as `Op.LoadRepositorySettings` read it
    /// (docs/adr/index.md#0121).
    repository_settings: Held(t.RepositorySettings) = .{},
    /// What Install Command Line Tool… did, which its alert says
    /// (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    tool_installed: Held(t.ToolInstalled) = .{},
    /// The issues and milestones of the working tree open, as the window's open, a refresh or
    /// `Op.ShowIssues` last read them: none until a read of them succeeded in it
    /// (docs/adr/0286-issues-are-an-area-of-the-window.md).
    issues: Held(t.Issues) = .{},
    /// What the list of the area Issues shows, and the issue selected.
    issues_area: area_issues.IssuesArea = .{},
    /// The newest entries of HEAD's reflog of the working tree open, as `Op.ShowReflog`, a reset to
    /// one of them or a refresh while one was read last read them: none until the area Reflog
    /// was shown in it. The entry selected, by its place, which a read keeps where it holds it.
    reflog: Held(t.Reflog) = .{},
    reflog_selected: ?u32 = null,
    /// The area Reflog is open in the window: the files of its entry are listed while it is, and
    /// not while the history shows a list that lacks the entry's commit.
    reflog_open: bool = false,
    /// The tree of the area Files and the file selected of it, read of the working tree open: none
    /// until the area was shown in it.
    files: area_files.FilesArea = .{},

    /// The newest status snapshot of the current repository.
    status: Held(t.Status) = .{},
    /// The status after a command couldn't be read: `status` is from before it, until one is
    /// taken (docs/adr/index.md#0137).
    status_unread: bool = false,
    /// The changed paths left out of the next commit. Set with `setExcluded`.
    excluded: Held([]const []const u8) = .{},
    /// The changed files the next commit includes some lines of and not others, none of them in
    /// `excluded` (docs/adr/index.md#0112).
    partial: Held([]const lines.PartialFile) = .{},
    /// The paths of `excluded`, for lookups.
    excluded_index: PathIndex = .{},
    /// What is looked up in `status`: its changed and conflicted paths, its published branches and
    /// the worktrees elsewhere by their branch.
    status_index: StatusIndex = .{},
    /// Amend mode: the sha of the commit it amends, HEAD as the status said when it began; null
    /// while it is off. It ends where a status names another HEAD or a conflict waits
    /// (`endAmendOffHead`).
    amends: Held([]const u8) = .{},
    /// The options of the next commit that are on, which `commitOptions.toggle` turns on or off
    /// (docs/adr/index.md#0171).
    commit_options: std.EnumSet(t.CommitOption) = .empty,
    /// The commit message the last pick of a template set: while the form holds it, the model names
    /// its first placeholder for a shell to select, by the number of this pick, its `changes`
    /// (docs/adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md).
    template_pick: Held(t.CommitMessageFields) = .{},
    merge_strategy: t.MergeStrategy = .merge,
    selection: Selection = .{},
    filter: changes_filter.Filter = .{},
    /// The text of the filter of the list of repositories, held only where it has one. It is not
    /// saved, and stays while the window is open, as GitHub Desktop keeps it (docs/decisions.md).
    repository_filter: Held([]const u8) = .{},
    /// The text of the filter of the branches to compare with, held only where it has one, kept
    /// unsaved while the window is open, as that of the repositories is.
    compare_filter: Held([]const u8) = .{},
    /// What a field that completes a word held before its caret as the shell reported it last
    /// (`commit.complete`, `issue.complete`, `issue.new.complete`), with the form of its view, whose
    /// list completes it; null once the list closed.
    completing: Held(completions.Completing) = .{},
    /// The number of the last diff a call asked for. A diff is numbered when
    /// its step asks for it, so one asked for later has a higher number: its
    /// read began later, and what it read is newer.
    diff_reads: u64 = 0,
    history: HistoryModel = .{},
    /// Set by Op.CreateBranch for the checkout that follows it.
    created_branch: Held([]const u8) = .{},
    /// The branches the review of the branches has picked, by name: those fully merged as it
    /// opens, and then those its boxes tick. Only those it lists count (`reviewPicks`).
    review_picks: Held([]const []const u8) = .{},
    /// SwitchBranchDialog is open: the question to overwrite the branch's stash over it goes back
    /// to it, and the branch created stays held (ADR 0247).
    switch_asked: bool = false,
    /// The changes of the working tree in the way of the merge of the last pull, which fetched and
    /// merged nothing (`t.RemoteEnd.inTheWay`), or of the last revert git refused
    /// (`t.PickEnd.inTheWay`): the question to stash them names them, until it closes.
    in_the_way: Held([]const []const u8) = .{},
    /// The branch the dialog of a merge or of a rebase picked last, with what a merge of it into
    /// HEAD would do once `Op.PreviewMerge` read it, until the dialog closes.
    merge_preview: Held(MergePreview) = .{},
    /// The branch of the open BranchContextMenu: branch actions act on it.
    menu_branch: Held([]const u8) = .{},
    /// The branch of the open RemoteBranchContextMenu, which its checkout and the copy of its name
    /// act on (ADR 0215).
    menu_remote_branch: Held(t.RemoteBranch) = .{},
    /// The remote the open RenameRemoteDialog or EditRemoteUrlDialog is of: a new name is another.
    edited_remote: Held([]const u8) = .{},
    /// The kind of git-flow's branch the open GitFlowStartDialog starts, whose prefix comes before
    /// its name (docs/adr/0300-branches-follow-a-workflow.md).
    git_flow_start: ?t.GitFlowKind = null,
    /// The kind of git-flow's branch the open GitFlowFinishDialog finishes: a release and a hotfix
    /// are tagged, and their tag's name is required.
    git_flow_finish: ?t.GitFlowKind = null,

    /// The last failure of a task or a concurrent operation, which no dialog says: the notice.
    notice: Held(Failure) = .{},
    /// The remote whose last fetch ended with `Remote.Failed`: a fetch GitDesk starts by itself
    /// that fails the same way says nothing new
    /// (docs/adr/index.md#0165).
    fetch_failed: Held(FetchedRemote) = .{},
    /// The remote whose last sync of the issues ended with `Remote.Failed`: one behind a fetch
    /// GitDesk starts by itself that fails the same way says nothing new, as that fetch does.
    sync_failed: Held(FetchedRemote) = .{},
    /// The values of each open form. The commit message is always open: it outlives its view.
    forms: uim.FormStore(M),
    /// The fields of each form the user edited since the form opened or the core last set it,
    /// and every field of one whose submit was refused since. A field that is empty is quiet
    /// until it is touched
    /// (docs/adr/index.md#0101).
    touched: std.EnumArray(M.Form, Touched) = .initFill(.empty),
    /// The model was made alone, for a test, with a `Shared` of its own it frees.
    owns_shared: bool = false,

    /// The model of the window `id`, 0 for no window, which reads `shared`.
    pub fn create(gpa: Allocator, shared: *Shared, id: u64) *Window {
        const app = must(gpa.create(Window));
        app.* = .{ .gpa = gpa, .shared = shared, .id = id, .forms = .init(gpa) };
        app.forms.open(.CommitMessageForm);
        app.consistent();
        return app;
    }

    /// What holds of the model between two messages, whatever git, the saved state and the shell
    /// said (docs/adr/0242-the-core-asserts-what-must-hold-where-it-holds.md): the selection and
    /// the history are consistent; a worktree is open in a repository; the status held is of the
    /// working tree open, with the commits loaded starting with its first page and its changed
    /// and conflicted paths in its index, and without one the model holds no commit and its index
    /// nothing; a branch shown that is not checked out
    /// shows no comparison, and no other has commits of its own; no working tree has a status
    /// that is unread; no diff shown was read after the last one asked for; the index of the
    /// paths left out holds no other; a filter's text is held only where it has one; and the
    /// commit message is open.
    pub fn consistent(app: *const Window) void {
        app.selection.consistent(app.gpa);
        app.history.consistent();
        Always.at(.diff_read_was_asked_for, app.selection.diff_read <= app.diff_reads);
        if (app.current.get() == null) Always.at(.worktree_open_in_a_repository, app.worktree.get() == null);
        // A window opens the repository it was opened for, and one it can't find opens no more.
        if (app.opening) Always.at(.window_opens_what_it_was_opened_for, app.opened_for.get() != null and !app.missing);
        const loaded = app.history.commits.get();
        if (app.status.get()) |status| {
            Always.at(.status_of_the_working_tree_open, eql(status.repository.?, app.workTree().?));
            app.status_index.consistent(status);
            Always.at(.commits_loaded_start_with_the_status_page, loaded.?.len >= status.commits.len);
            if (status.commits.len != 0) {
                Always.at(.commits_loaded_start_with_the_status_page, eql(loaded.?[0].sha, status.commits[0].sha));
            }
        } else {
            Always.at(.no_commits_without_a_status, loaded == null and app.history.total == 0);
            Always.at(.no_index_without_a_status, app.status_index.empty());
        }
        // A comparison is of HEAD's history: a branch shown that is not checked out has none, and
        // only such a branch has commits of its own (ADR 0215).
        if (app.showsOther()) {
            Always.at(.comparison_of_head_only, !app.history.comparing);
        } else Always.at(
            .branch_commits_of_another_branch_only,
            app.history.branch_commits.get() == null and app.history.branch_total == 0,
        );
        if (app.workTree() == null) Always.at(.status_unread_of_a_working_tree, !app.status_unread);
        // A notice that the status after a command couldn't be read goes once a status is taken.
        if (app.notice.get()) |failure| {
            if (failure.unread) Always.at(.status_unread_while_its_notice, app.status_unread);
        }
        // Every notice is of a working tree open, but a change of the settings that failed to
        // save, which their window says: a window of none, as the blank slate, the welcome, the
        // start that failed, the repository missing and About, holds none other (ADR 0260).
        if (app.workTree() == null) if (app.notice.get()) |failure| {
            Always.at(.notice_without_a_working_tree_is_of_settings, failure.op == .@"Op.SaveSettings");
        };
        // The next commit leaves out changed files, each once, and a changed file is selected, or
        // a file of the stash: a message that names a file the status doesn't hold is refused,
        // and a status that drops one drops it from both (`takeStatus`).
        const excluded = app.excluded.get() orelse &.{};
        Always.at(.excluded_indexed_once_each, app.excluded_index.count() == excluded.len);
        for (excluded) |path| Always.at(.excluded_file_is_changed, app.isChanged(path));
        if (app.selection.file.get()) |path| switch (app.selection.file_of) {
            .working => Always.at(.selected_file_is_changed, app.isChanged(path)),
            .stash => Always.at(.selected_file_is_of_the_stash, app.stashChanges(path)),
            .commit => {},
        };
        if (app.filter.text.get()) |text| Always.at(.filter_text_held_only_with_text, text.len != 0);
        if (app.repository_filter.get()) |text| Always.at(.filter_text_held_only_with_text, text.len != 0);
        if (app.compare_filter.get()) |text| Always.at(.filter_text_held_only_with_text, text.len != 0);
        Always.at(.commit_message_open, app.forms.get(.CommitMessageForm) != null);
    }

    /// A model of a window alone, with what every window shares of its own, at the start of 1970:
    /// for a test.
    pub fn alone(gpa: Allocator) *Window {
        const shared = must(gpa.create(Shared));
        shared.* = .{ .gpa = gpa, .can = .full, .now = 0 };
        const app = create(gpa, shared, 1);
        app.owns_shared = true;
        return app;
    }

    pub fn destroy(app: *Window) void {
        app.opened_for.clear();
        // What a call read for the window, which its start takes at its first step: a window that
        // closes while its start waits for a call of its repository to end, such as a clone into
        // the same folder whose git asks the person, lets it go untaken.
        app.handed.clear();
        app.current.clear();
        app.worktree.clear();
        app.repository_settings.clear();
        app.tool_installed.clear();
        app.issues.clear();
        app.issues_area.clear();
        app.clearReflog();
        app.files.clear();
        app.status.clear();
        app.excluded.clear();
        app.partial.clear();
        app.amends.clear();
        app.template_pick.clear();
        app.excluded_index.deinit(app.gpa);
        app.status_index.deinit(app.gpa);
        app.selection.file.clear();
        app.selection.diff.clear();
        app.selection.asked.clear();
        app.selection.commits.clear();
        app.selection.commit_files.clear();
        app.selection.signature.clear();
        app.selection.description = .{};
        app.filter.text.clear();
        app.repository_filter.clear();
        app.compare_filter.clear();
        app.completing.clear();
        app.history.commits.deinit(app.gpa);
        app.history.compare_branch.clear();
        app.history.compare_asked.clear();
        app.history.ahead.deinit(app.gpa);
        app.history.behind.deinit(app.gpa);
        app.history.moving.clear();
        app.history.branch.clear();
        app.history.remote.clear();
        app.history.branch_commits.deinit(app.gpa);
        app.history.search.text.clear();
        app.history.search.file.clear();
        app.history.search.author.clear();
        app.history.search.from.clear();
        app.history.search.found.deinit(app.gpa);
        app.history.search.paths.clear();
        app.created_branch.clear();
        app.review_picks.clear();
        app.in_the_way.clear();
        app.merge_preview.clear();
        app.menu_branch.clear();
        app.menu_remote_branch.clear();
        app.edited_remote.clear();
        app.notice.clear();
        app.fetch_failed.clear();
        app.sync_failed.clear();
        app.forms.deinit();
        const gpa = app.gpa;
        if (app.owns_shared) {
            app.shared.deinit();
            gpa.destroy(app.shared);
        }
        gpa.destroy(app);
    }

    // ---- reading the model ----

    /// The status of the current repository, or an empty one.
    pub fn st(app: *const Window) t.Status {
        return app.status.get() orelse empty_status;
    }

    pub fn repositoryList(app: *const Window) []const []const u8 {
        return app.shared.repositories.get() orelse &.{};
    }

    // ---- the history (app/history.zig) ----

    pub const loadedCommits = commit_history.loadedCommits;
    pub const listedCommits = commit_history.listedCommits;
    pub const listedList = commit_history.listedList;
    pub const pagedList = commit_history.pagedList;
    pub const pagedTotal = commit_history.pagedTotal;
    pub const pagedOrder = commit_history.pagedOrder;
    pub const drawsGraph = commit_history.drawsGraph;
    pub const commitOf = commit_history.commitOf;
    pub const tagsOf = commit_history.tagsOf;
    pub const commitListsAgree = commit_history.commitListsAgree;
    pub const commitIndex = commit_history.commitIndex;
    pub const rewritableCount = commit_history.rewritableCount;
    pub const rewritable = commit_history.rewritable;
    pub const clearComparison = commit_history.clearComparison;
    pub const searchText = commit_history.searchText;
    pub const searching = commit_history.searching;
    pub const fileHistory = commit_history.fileHistory;
    pub const authorHistory = commit_history.authorHistory;
    pub const authorShown = commit_history.authorShown;
    pub const authorAsked = commit_history.authorAsked;
    pub const fileAt = commit_history.fileAt;
    pub const madeInHistory = commit_history.madeInHistory;
    pub const searchFrom = commit_history.searchFrom;
    pub const searchedBy = commit_history.searchedBy;
    pub const startSearch = commit_history.startSearch;
    pub const clearSearch = commit_history.clearSearch;

    // ---- the area Reflog (app/reflog.zig) ----

    pub const takeReflog = area_reflog.takeReflog;
    pub const selectReflogEntry = area_reflog.selectReflogEntry;
    pub const selectedReflogEntry = area_reflog.selectedReflogEntry;
    pub const selectedEntryCommit = area_reflog.selectedEntryCommit;
    pub const reflogHolds = area_reflog.reflogHolds;
    pub const clearReflog = area_reflog.clearReflog;
    pub const reflogEntry = area_reflog.reflogEntry;
    pub const entryShowsSelectedCommit = area_reflog.entryShowsSelectedCommit;
    pub const resetToEntryRequest = area_reflog.resetRequest;

    // ---- the area Files (app/files.zig) ----

    pub const filesRev = area_files.filesRev;
    pub const filesShown = area_files.showRequest;
    pub const treeFileRequest = area_files.fileRequest;
    pub const selectTreeFile = area_files.selectTreeFile;
    pub const filesShowStarts = area_files.showStarts;
    pub const takeTree = area_files.takeTree;
    pub const takeFileContent = area_files.takeFileContent;
    pub const takeBlame = area_files.takeBlame;
    pub const treeHolds = area_files.treeHolds;
    pub const headTree = area_files.headTree;
    pub const headTreeWanted = area_files.headTreeWanted;
    pub const takeHeadTree = area_files.takeHeadTree;
    pub const treeAgain = area_files.treeAgain;
    pub const treeFileAgain = area_files.fileAgain;
    pub const selectedTreeFile = area_files.selectedTreeFile;
    pub const blameNames = area_files.blameNames;
    pub const filesModel = area_files.filesModel;

    // ---- the area Issues (app/issues.zig) ----
    // docs/adr/0286-issues-are-an-area-of-the-window.md

    pub const showIssues = area_issues.showIssues;
    pub const issuesShowable = area_issues.showable;
    pub const issueSelectable = area_issues.selectable;
    pub const issuesFilterable = area_issues.filterable;
    pub const selectIssue = area_issues.selectIssue;
    pub const takeIssues = area_issues.takeIssues;
    pub const newIssue = area_issues.newIssue;
    pub const newIssueModel = area_issues.newIssueModel;
    pub const issueTextEditable = area_issues.textEditable;
    pub const editIssueText = area_issues.editIssueText;
    pub const issueEdit = area_issues.issueEdit;
    pub const issueEdited = area_issues.issueEdited;
    pub const issuesLive = area_issues.live;
    pub const commentRequest = area_issues.commentRequest;
    pub const stateRequest = area_issues.stateRequest;
    pub const commented = area_issues.commented;
    pub const descriptionReread = area_issues.descriptionReread;
    pub const filterIssues = area_issues.filterIssues;
    pub const issueOf = area_issues.issueOf;
    pub const shownMilestone = area_issues.shownMilestone;
    pub const showsIssue = area_issues.showsIssue;
    pub const openIssues = area_issues.openIssues;
    pub const milestoneItems = area_issues.milestoneItems;
    pub const issuesModel = area_issues.model;
    pub const issueCommitsRequest = area_issues.commitsRequest;
    pub const takeIssueCommits = area_issues.takeIssueCommits;
    pub const commitShown = area_issues.commitShown;
    pub const showCommit = area_issues.showCommit;
    pub const commitShownBy = area_issues.shownBy;
    pub const issueLinkOf = area_issues.textLink;
    pub const presetColumns = edit_columns.presetColumns;
    pub const columnsEditable = edit_columns.columnsEditable;
    pub const editColumns = edit_columns.editColumns;
    pub const workflowStatesEdit = edit_columns.workflowStatesEdit;
    pub const columnsUnchanged = edit_columns.columnsUnchanged;
    pub const editColumnsModel = edit_columns.editColumnsModel;

    // ---- the links and references of a commit's message (app/message.zig) ----

    pub const linkOf = commit_message.linkOf;
    pub const messageRefersTo = commit_message.refersTo;

    // ---- the branch the sidebar selected (app/history.zig) ----
    // docs/adr/index.md#0215

    pub const shownBranch = commit_history.shownBranch;
    pub const shownLocal = commit_history.shownLocal;
    pub const showsOther = commit_history.showsOther;
    pub const listedBranch = commit_history.listedBranch;
    pub const showHistory = commit_history.showHistory;
    pub const selectedBranch = commit_history.selectedBranch;
    pub const checkoutOf = commit_history.checkoutOf;
    pub const remoteBranchOf = commit_history.remoteBranchOf;
    pub const shownRef = commit_history.shownRef;
    pub const commitIsHead = commit_history.commitIsHead;

    /// The branch the history shows is `shown`, whose history is asked for: none of its commits
    /// is loaded yet. A comparison shown ends, and so do a move of commits by the keyboard and a
    /// search, which was of another history.
    pub fn showBranch(app: *Window, shown: BranchOf) void {
        app.history.branch.set(app.gpa, shown.branch);
        app.history.remote.setMaybe(app.gpa, shown.remote);
        app.history.branch_commits.clear();
        app.history.branch_total = 0;
        app.clearComparison();
        app.endMove();
        app.clearSearch();
        app.history.consistent();
    }

    /// The working tree the calls act on: the worktree open in the current repository, or its own
    /// folder (docs/adr/index.md#0115).
    pub fn workTree(app: *const Window) ?[]const u8 {
        return app.worktree.get() orelse app.current.get();
    }

    /// The worktree the repository `repository` has open in place of its own folder, if any.
    pub fn openWorktreeOf(app: *const Window, repository: []const u8) ?[]const u8 {
        for (app.shared.open_worktrees.get() orelse &.{}) |open| {
            if (eql(open.repository, repository)) return open.worktree;
        }
        return null;
    }

    /// Whether the worktree at `path` can be removed: one the status lists, linked, and not the
    /// one that is open. git removes neither the main worktree nor the one it runs in.
    pub fn worktreeRemovable(app: *const Window, path: []const u8) bool {
        if (app.workTree()) |open| if (eql(open, path)) return false;
        for (app.st().worktrees) |listed| if (eql(listed.path, path)) return !listed.main;
        return false;
    }

    /// Whether the submodule at `path`, relative to the top of the working tree, is one the status
    /// lists as initialized: its folder holds a repository.
    pub fn submoduleInitialized(app: *const Window, path: []const u8) bool {
        for (app.st().submodules) |listed| if (eql(listed.path, path)) return listed.state != .notInitialized;
        return false;
    }

    // ---- commits moved by the keyboard (app/move.zig) ----

    pub const moved = keyboard_move.moved;
    pub const reorderedWith = keyboard_move.reorderedWith;
    pub const beginMove = keyboard_move.beginMove;
    pub const endMove = keyboard_move.endMove;
    pub const placeUp = keyboard_move.placeUp;
    pub const placeDown = keyboard_move.placeDown;
    pub const movePlace = keyboard_move.movePlace;
    pub const placeBefore = keyboard_move.placeBefore;
    pub const placeByMoved = keyboard_move.placeByMoved;

    // ---- what a rewrite writes again of the upstream's (app/upstream.zig) ----

    pub const rebaseRewritesUpstream = upstream.rebaseRewritesUpstream;
    pub const compareRebaseRewritesUpstream = upstream.compareRebaseRewritesUpstream;
    pub const amendRewritesPushed = upstream.amendRewritesPushed;
    pub const commitsRewriteUpstream = upstream.commitsRewriteUpstream;
    pub const dropRewritesUpstream = upstream.dropRewritesUpstream;
    pub const messageEditRewritesPushed = upstream.messageEditRewritesPushed;
    pub const moveRewritesUpstream = upstream.moveRewritesUpstream;
    pub const autosquashRewritesUpstream = upstream.autosquashRewritesUpstream;

    // ---- the `fixup!` and `squash!` commits of the current branch (app/fixups.zig) ----

    pub const hasFixups = fixups.hasFixups;
    pub const oldestFoldedInto = fixups.oldestFoldedInto;
    pub const autosquashFolds = fixups.folds;

    // ---- the word a field of the commit form or of an issue's text completes (app/completion.zig) ----

    pub const completion = completions.completion;
    pub const completionHelp = completions.help;

    // ---- the selection (app/selection.zig) ----

    pub const diffRequest = selections.diffRequest;
    pub const shownHunks = selections.shownHunks;
    pub const diffText = selections.diffText;
    pub const clearFileSelection = selections.clearFileSelection;
    pub const shownDiffOf = selections.shownDiffOf;
    pub const selectedChangedFile = selections.selectedChangedFile;
    pub const selectedCommit = selections.selectedCommit;
    pub const describedCommit = selections.describedCommit;
    const selectedCount = selections.selectedCount;
    const selectedRewritable = selections.selectedRewritable;
    pub const selectedCommitFile = selections.selectedCommitFile;
    const selectedStashFile = selections.selectedStashFile;
    pub const diffShownOf = selections.diffShownOf;
    pub const showsSelectedCommits = selections.showsSelectedCommits;
    pub const listedCommitFiles = selections.listedCommitFiles;
    pub const listsCommitFile = selections.listsCommitFile;
    pub const entryCommitFiles = selections.entryCommitFiles;
    pub const signatureOf = selections.signatureOf;
    const diffIsOfPath = selections.diffIsOfPath;
    const diffIsOfCommit = selections.diffIsOfCommit;
    const diffHasRow = selections.diffHasRow;

    /// Whether the working tree has a change of the file at `path`.
    pub fn isChanged(app: *const Window, path: []const u8) bool {
        return app.status_index.changed.contains(path);
    }

    /// Whether the stash the status read changes the file at `path`.
    pub fn stashChanges(app: *const Window, path: []const u8) bool {
        for (app.st().stashFiles) |file| if (eql(file.path, path)) return true;
        return false;
    }

    /// The conflict of the file at `path`; null where it is not conflicted.
    pub fn conflictOf(app: *const Window, path: []const u8) ?t.Conflict {
        for (app.st().conflicts) |conflict| if (eql(conflict.path, path)) return conflict;
        return null;
    }

    /// Whether the file at `path` is conflicted.
    pub fn isConflicted(app: *const Window, path: []const u8) bool {
        return app.status_index.conflicted.contains(path);
    }

    /// The kind a person sees of the changed file `change`: resolved where its conflict is, while
    /// an operation waits or conflicts are left, conflicted where git holds it so, and else what
    /// its status says, as GitHub Desktop's `mapStatus` words it (docs/decisions.md).
    pub fn kindSeen(app: *const Window, change: t.Change) t.ChangeKind {
        if (app.status_index.resolved.contains(change.path)) return .resolved;
        if (app.isConflicted(change.path)) return .conflicted;
        return change.kind.seen();
    }

    /// Whether the remote has the local branch `branch`.
    pub fn isPublished(app: *const Window, branch: []const u8) bool {
        return app.status_index.published.contains(branch);
    }

    /// The folder of the worktree other than the one open that has `branch` checked out, if one has.
    pub fn otherWorktreeOf(app: *const Window, branch: []const u8) ?[]const u8 {
        return app.status_index.elsewhere.get(branch);
    }

    // ---- what the next commit includes (app/picks.zig) ----

    pub const isExcluded = line_picks.isExcluded;
    pub const setExcluded = line_picks.setExcluded;
    pub const clearExcluded = line_picks.clearExcluded;
    pub const leavePartialOut = line_picks.leavePartialOut;
    pub const partialFiles = line_picks.partialFiles;
    pub const partialOf = line_picks.partialOf;
    pub const setPartial = line_picks.setPartial;
    pub const inclusionOf = line_picks.inclusionOf;
    pub const linesOfFileCanBePicked = line_picks.linesOfFileCanBePicked;
    pub const selectableDiff = line_picks.selectableDiff;
    pub const shownPicks = line_picks.shownPicks;
    pub const picksOf = line_picks.picksOf;
    pub const pickLines = line_picks.pickLines;
    pub const includedCount = line_picks.includedCount;
    pub const marks = line_picks.marks;

    // ---- the filter of the changed files (app/filter.zig) ----

    pub const filterText = changes_filter.filterText;
    pub const optionHolds = changes_filter.optionHolds;
    pub const shows = changes_filter.shows;
    pub const hides = changes_filter.hides;
    pub const shownChanges = changes_filter.shownChanges;
    pub const filterState = changes_filter.filterState;
    pub const dropHiddenSelection = changes_filter.dropHiddenSelection;

    /// What a repository is called in the UI: its alias, or the last part of its path.
    pub fn repositoryName(app: *const Window, path: []const u8) []const u8 {
        return app.aliasOf(path) orelse forms.lastPart(path);
    }

    /// The alias of the repository at `path`; null where it has none.
    pub fn aliasOf(app: *const Window, path: []const u8) ?[]const u8 {
        for (app.shared.aliases.get() orelse &.{}) |alias| if (eql(alias.repository, path)) return alias.alias;
        return null;
    }

    pub fn remoteStatus(app: *const Window, running: []const Running) t.RemoteStatus {
        if (app.remoteCall(running) != null) return .busy;
        const s = app.st();
        if (!s.remote) return .noRemote;
        if (!forms.contains(s.published, s.branch)) return .unpublishedBranch;
        const ahead = s.ahead > 0 or s.unpushedTags > 0;
        if (ahead and s.behind > 0) return .diverged;
        return if (ahead) .ahead else if (s.behind > 0) .behind else .upToDate;
    }

    /// What the remote's button does once no call of the remote runs: the way
    /// `RemoteAction.Route` takes by the status of the remote then. With a remote, on a branch
    /// without a commit it fetches, and on a detached HEAD it says it publishes, dimmed
    /// (`canUseRemote`), as GitHub Desktop's button does.
    pub fn remoteAction(app: *const Window) t.RemoteAction {
        if (app.st().remote) switch (app.st().tip) {
            .unborn => return .fetch,
            .detached => return .publish,
            .branch => {},
        };
        return switch (app.remoteStatus(&.{})) {
            .noRemote => .addRemote,
            .unpublishedBranch => .publish,
            .ahead => .push,
            .behind, .diverged => .pull,
            .upToDate, .busy => .fetch,
        };
    }

    /// The call of the remote that runs, if one does: `remoteStatus` is `busy` while it runs.
    pub fn remoteCall(_: *const Window, running: []const Running) ?M.Operation {
        for (running) |*request| if (isRemoteCall(request)) return request.op;
        return null;
    }

    // ---- hooks: the sources ----

    /// The request of each source of the window, while its condition holds there, each a source
    /// of one run: the interval of the fetch, and the folder of the working tree open, which
    /// `Folder.Watch` watches, none while none is open; another working tree opened is another
    /// run (docs/adr/index.md#0157,
    /// docs/adr/index.md#0204).
    pub fn sourceOf(app: *const Window, comptime source: M.Source) M.SourceRequestsOf(source) {
        return switch (source) {
            .@"Fetch.Due" => auto_fetch_every,
            .@"Clock.Minute" => minute,
            .@"Folder.Watch" => .{ .path = app.workTree() orelse return null },
        };
    }

    // ---- the live state of the window ----

    /// The live state of the window, as the conditions read it with `.window(…)`. `running` are
    /// the calls of the window.
    pub fn windowState(app: *const Window, running: []const Running) t.WindowState {
        const s = app.st();
        const acts_on = app.menu_branch.get() orelse s.branch;
        return .{
            .repositoryOpen = app.workTree() != null,
            .aliases = .{ .open = app.current.get(), .held = app.shared.aliases.get() orelse &.{} },
            .made = app.made,
            .createsKnown = if (app.forms.get(.CreateRepositoryDialog)) |values|
                forms.createsKnown(app.shared.home.get(), app.repositoryList(), values)
            else
                false,
            .missing = app.missing,
            .filesAtCommit = app.files.at.get() != null,
            .headTreeWanted = app.workTree() != null and app.headTreeWanted(),
            .repo = .{
                .remoteStatus = app.remoteStatus(running),
                .hasChanges = s.changes.len != 0,
                .hasTrackedChanges = for (s.changes) |change| {
                    if (change.kind != .untracked) break true;
                } else false,
                .hasIncludedChanges = app.includedCount() != 0,
                .hasExcludedChanges = app.includedCount() != s.changes.len,
                .allowEmptyCommit = app.commit_options.contains(.allowEmpty),
                .amending = app.amending(),
                .canUndoCommit = app.canUndoCommit(),
                .hasStash = s.stash,
                .reviewPicked = app.reviewPicked(),
                .tip = s.tip,
                .pullRebases = s.pullRebases,
                .branchIsDefault = eql(s.branch, s.defaultBranch),
                .actsOnDefaultBranch = eql(acts_on, s.defaultBranch),
                .restack = app.restackWithheld(acts_on),
                .restackRewritesUpstream = app.restackRewritesUpstream(acts_on),
                .gitFlowSetUp = s.gitFlow != null,
                .gitFlowKind = if (s.gitFlow) |flow| flow.kindOf(acts_on) else null,
                .selectedIsCurrent = if (app.selectedBranch()) |selected|
                    selected.remote == null and eql(selected.branch, s.branch)
                else
                    null,
                .branchPublished = forms.contains(s.published, s.branch),
                .rebaseRewritesUpstream = app.rebaseRewritesUpstream(if (app.forms.get(.RebaseDialog)) |picked|
                    picked.branch
                else
                    null),
                .amendRewritesPushed = app.amendRewritesPushed(),
                .hasRemote = s.remote,
                .operation = s.operation,
                .editing = s.editing,
                .patchNotApplied = s.patchNotApplied,
                .conflicted = s.conflicts.len != 0,
                .unresolved = s.unresolved() != 0,
                .statusUnread = app.status_unread,
            },
            .selection = .{
                .commits = app.selectedCount(),
                .commitsRewritable = app.selectedRewritable(),
                .diffOf = app.diffShownOf(),
                .diffCanExpand = app.diffShownOf() != null and app.selection.diff_can_expand,
                .diffExpandedWhole = app.diffShownOf() != null and if (app.selection.asked.get()) |asked|
                    asked.extent == .wholeFile
                else
                    false,
                .diffTextSelected = app.diffShownOf() != null and if (app.diffText()) |text|
                    !diffs.isEmpty(text)
                else
                    false,
                .diffSelectable = app.selectableDiff() != null,
                .diffOfOneCommit = app.diffShownOf() == .commit and
                    if (app.selection.commits.get()) |shas| shas.len == 1 else false,
                .imagesCompared = app.diffShownOf() != null and if (app.selection.diff.get()) |diff|
                    diff.oldImage != null and diff.newImage != null
                else
                    false,
                .descriptionShown = app.describedCommit() != null,
                .descriptionToggles = app.describedCommit() != null and app.selection.description.toggles(),
            },
            .filter = app.filterState(),
            .history = .{
                .comparing = app.history.comparing,
                // While a comparison is shown, the list holds its commits: there is no page to load;
                // while the first page of a branch loads, its history is not known yet.
                .hasMore = !app.history.comparing and app.pagedList().get() != null and
                    app.pagedList().get().?.len < app.pagedTotal(),
                .searching = app.searching(),
                .ofFile = app.fileHistory() != null,
                .byAuthor = app.authorHistory() != null,
                .showsOther = app.showsOther(),
                .hasOtherBranch = for (s.branches) |name| {
                    if (!eql(name, s.branch)) break true;
                } else false,
                .showsBranch = app.shownBranch() != null,
                .branch = app.listedBranch(),
                .compareBehind = app.history.comparing and app.history.behind.get() != null and
                    app.history.behind.get().?.len != 0,
                .compareUnrelated = app.history.comparing and app.history.merge == .unrelated,
                .mergeStrategy = app.merge_strategy,
                .moving = app.moved() != null,
                .placeUp = app.placeUp(),
                .placeDown = app.placeDown(),
                .placeByMoved = app.placeByMoved(),
                .compareRebaseRewritesUpstream = app.compareRebaseRewritesUpstream(),
                .moveRewritesUpstream = app.moveRewritesUpstream(),
                .autosquash = app.hasFixups(),
                .autosquashRewritesUpstream = app.autosquashRewritesUpstream(),
            },
            .issues = app.issuesLive(),
        };
    }

    /// What the model says of the commit or the worktree the top view names, or a route's context
    /// names, as the conditions
    /// read it (docs/adr/index.md#0196).
    /// A commit is found by its sha in the index of each list, as `commitOf` finds it.
    pub fn project(
        app: *const Window,
        comptime projection: M.Projection,
        argument: M.ArgumentOf(projection),
    ) M.AnswerOf(projection) {
        return switch (projection) {
            .commitPushed => if (app.commitOf(argument)) |commit| commit.pushed else false,
            .commitTagged => if (app.commitOf(argument)) |commit| commit.tags.len != 0 else false,
            .commitIsMerge => if (app.commitOf(argument)) |commit| commit.merge else false,
            .commitIsHead => app.commitIsHead(argument),
            .commitRewritable => app.rewritable(argument),
            .commitsRewriteUpstream => app.commitsRewriteUpstream(argument),
            .dropRewritesUpstream => app.dropRewritesUpstream(argument),
            .messageEditRewritesPushed => app.messageEditRewritesPushed(argument),
            .worktreeRemovable => app.worktreeRemovable(argument),
            .worktreeIsOpen => if (app.workTree()) |open| eql(open, argument) else false,
            .submoduleIsInitialized => app.submoduleInitialized(argument),
            .branchIsPinned => forms.contains(app.pinnedBranches(), argument),
            .pathIsChanged => app.isChanged(argument),
            .pathIsOfCommits => app.listsCommitFile(argument),
            .commitIsListed => app.listedList().placeOf(argument) != null,
            .reflogHolds => app.reflogHolds(argument),
            .treeHolds => app.treeHolds(argument),
            .diffIsOfPath => app.diffIsOfPath(argument),
            .diffIsOfCommit => app.diffIsOfCommit(argument),
            .diffHasRow => app.diffHasRow(argument),
            // The app core answers it of every window (`App.project`).
            .repositoryElsewhere => comptime unreachable,
        };
    }

    /// What an action is given where `view` takes it, with the view's params: the menu bar's
    /// items, the file or the one commit selected, which their menus hold as their params; Create
    /// Branch from Commit… of a commit's menu and Create Branch from Entry… of an entry's of the
    /// reflog, its commit as the start; Stash File of a changed file's menu, its file as the one
    /// the stash takes, and of the menu bar the one selected; the file of the stash selected; the
    /// commit of the entry of the reflog selected, the start of a branch made at it; and the dialog
    /// that creates
    /// a repository, opened from the one that adds one, where that one's path says to start
    /// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
    pub fn given(
        app: *const Window,
        comptime view: ?M.View,
        comptime action: M.Action,
        params: M.GivenParamsOf(view),
    ) M.GivenOf(view, action) {
        // No action of the app is given anything.
        return switch (view.?) {
            .ChangesView => switch (action) {
                .@"changes.file.stash" => .{ .stashPath = app.selectedChangedFile() },
                else => .{ .path = app.selectedChangedFile() },
            },
            .StashView => .{ .path = app.selectedStashFile() },
            .FilesView => .{ .path = app.selectedTreeFile() },
            .HistoryView => switch (action) {
                .@"file.reveal",
                .@"file.openInEditor",
                .@"file.openDefault",
                .@"file.openInDiffTool",
                .@"file.copyPath",
                .@"file.copyRelativePath",
                .@"file.history",
                => .{ .path = app.selectedCommitFile() },
                .@"commit.createBranch" => .{ .sha = app.selectedCommit(), .startPoint = app.selectedCommit() },
                else => .{ .sha = app.selectedCommit() },
            },
            .ReflogView => switch (action) {
                .@"reflog.createBranch" => .{
                    .sha = app.selectedEntryCommit(),
                    .startPoint = app.selectedEntryCommit(),
                },
                else => .{ .sha = app.selectedEntryCommit() },
            },
            .CommitContextMenu, .ReflogEntryContextMenu => .{ .startPoint = params.sha },
            // Stash File of a changed file's menu: its file, the one the stash takes.
            .ChangedFileContextMenu => .{ .stashPath = params.path },
            // The path typed so far: its last part is the name, the folder around it the path.
            .AddLocalRepositoryDialog => at: {
                const values = app.forms.get(.AddLocalRepositoryDialog) orelse break :at .{};
                const path = forms.trimmed(values.path);
                if (path.len == 0) break :at .{};
                break :at .{ .name = forms.lastPart(path), .path = forms.folderOf(path) };
            },
            else => comptime unreachable,
        };
    }

    // ---- hooks: forms (app/form_hooks.zig) ----

    pub const edit = form_hooks.edit;
    pub const untouch = form_hooks.untouch;
    pub const onRefused = form_hooks.onRefused;
    const touchAll = form_hooks.touchAll;
    pub const validate = form_hooks.validate;
    const submits = form_hooks.submits;
    const recheck = form_hooks.recheck;
    pub const onOpen = form_hooks.onOpen;
    pub const onClose = form_hooks.onClose;
    pub const applySetting = form_hooks.applySetting;
    pub const showTemplate = form_hooks.showTemplate;
    pub const showGroup = form_hooks.showGroup;
    pub const applyCustomTool = form_hooks.applyCustomTool;
    pub const showCustomTool = form_hooks.showCustomTool;
    const settingsNotSaved = form_hooks.settingsNotSaved;

    // ---- hooks: a call's request, and what it acts on ----

    /// The request of a call, made from the model, which stays as it is: what a
    /// call changes when it starts, its first step changes (ADR 0079).
    pub fn prepare(app: *const Window, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) Rt.Prepared(op) {
        if (check.problem(call.action) orelse check.problem(call.params)) |why|
            return .{ .fail = .{ .name = .@"Input.Invalid", .cause = why } };
        if (app.recheck(a, op, call.form)) |invalid| return .{ .fail = invalid };
        return requests.build(a, op, app, call);
    }

    /// A call acts on the working tree that was open when it was made, if
    /// any: the current repository's, or the worktree open in it. One that
    /// opens, makes or forgets a repository acts on that one, one that opens a
    /// worktree on that worktree, and one that reads or writes git's global
    /// config on that config.
    pub fn subject(app: *const Window, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) t.Subject {
        const named: ?[]const u8 = switch (op) {
            .@"Op.LoadAppState", .@"Op.CompleteWelcome", .@"Op.SaveSettings" => return .{ .globalConfig = true },
            .@"Op.SwitchRepository", .@"Op.RemoveRepository" => call.request.?.repository,
            .@"Op.OpenWindow" => call.params.repository,
            .@"Op.SwitchWorktree", .@"Op.ArriveInWorktree" => call.request.?.worktree orelse call.request.?.repository,
            .@"Op.AddLocalRepository", .@"Op.CreateRepository", .@"Op.CloneRepository" => call.request.?.path,
            else => app.workTree(),
        };
        return .{ .repository = if (named) |path| must(a.dupe(u8, path)) else null };
    }

    // ---- hooks: the steps of a call ----

    /// True if the outcome of a step of `op` says nothing about what is shown
    /// now: the call was made for a working tree that is no longer the one
    /// open. The operations that change the current repository or its open
    /// worktree, and those of git's global config, are exempt. `made_for` is
    /// the subject of the call.
    pub fn dropped(app: *const Window, comptime op: M.Operation, made_for: ?t.Subject) bool {
        const about = made_for orelse return false;
        if (comptime isRepositoryOp(op)) return false;
        if (about.globalConfig) return false;
        const current = app.workTree();
        const same = if (current) |c| (if (about.repository) |f| eql(c, f) else false) else about.repository == null;
        return !same;
    }

    /// Orders the steps of a call (app/steps.zig), and folds what each brought
    /// into the model (app/steps/folds.zig). A result that holds what its type can't rule
    /// out is refused with `Result.Invalid` (ADR 0038). What a call finds on
    /// the way it keeps in `call.kept`, which the runtime frees when the call ends.
    pub fn step(
        app: *Window,
        _: Allocator,
        comptime op: M.Operation,
        call: Rt.StepCall(op),
        last: ?M.Last(op),
    ) M.Next(op) {
        // What a call read for the window is its status until another call takes a step in it: a
        // command of one that ran since may have changed the repository, so the window reads it.
        if (comptime op != .@"Op.OpenWindow") if (last != null) app.handed.clear();
        const asked = steps.next(app, op, call, last);
        // A start that failed is said in the window it opens; one that loaded clears it.
        // The repository a window was opened for that opened none can't be found.
        if (comptime op == .@"Op.OpenWindow") switch (asked) {
            .done => {
                app.missing = call.params.repository != null and app.current.get() == null;
                app.opening = false;
            },
            .fail => app.opening = false,
            else => {},
        };
        if (op == .@"Op.LoadAppState") switch (asked) {
            .done => app.shared.start_failed = false,
            .fail => app.shared.start_failed = true,
            else => {},
        };
        if (asked == .done) {
            if (!app.dropped(op, call.subject)) {
                // It worked this time: a call that began before the one that failed worked before it.
                // The notice that the issues were not synced goes with a sync that goes through.
                if (app.notice.get()) |failure| if (failure.op == op and call.id > failure.call and !failure.issues)
                    app.notice.clear();
                if (op == .@"Op.Fetch") app.fetch_failed.clear();
                folds.finished(app, op, call);
            }
        } else if (asked == .fail) {
            app.failed(op, call.read(), asked.fail);
            if (op == .@"Op.SaveSettings") app.settingsNotSaved();
        }
        // What the step changed may have hidden the file selected: a status, an inclusion, the
        // filter, or a file selected that it hides (ADR 0153).
        app.dropHiddenSelection();
        // What a call read for the window is let go of by the window's start, and by any call
        // that took a step after its first.
        if (op == .@"Op.OpenWindow" or last != null) Always.at(.read_for_the_window_let_go, app.handed.get() == null);
        app.consistent();
        return asked;
    }

    /// An error no step saw: the slot was taken (`Busy`), a newer call replaced this one, or
    /// `prepare` failed it. A form `prepare` found not valid shows every error, as one the runtime
    /// refused does; another error of `prepare` leaves the model as it is.
    pub fn applyError(app: *Window, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
        switch (err.name) {
            .Busy, .Superseded => app.failed(op, call, err),
            .@"Form.Invalid" => if (submits(op, call.form)) |form| app.touchAll(form),
            else => {},
        }
        // A save of the settings that waited for its turn and ends with its window: what waited
        // is not saved. One a newer call replaced is saved by that one.
        if (op == .@"Op.SaveSettings" and err.name != .Superseded) app.settingsNotSaved();
        if (op == .@"Op.OpenWindow") app.opening = false;
    }

    // ---- the notice (app/notices.zig) ----

    pub const noticeOf = notices.noticeOf;
    pub const issuesNotSynced = notices.issuesNotSynced;
    pub const issueNotClosed = notices.issueNotClosed;
    pub const issuesSynced = notices.issuesSynced;
    const failed = notices.failed;

    // ---- the status the window holds (app/status.zig) ----

    pub const statusNotRead = taken_status.statusNotRead;
    pub const statusFromOutside = taken_status.statusFromOutside;
    pub const countedBranches = taken_status.countedBranches;
    pub const commitsToRead = taken_status.commitsToRead;
    pub const recountTagsWaiting = taken_status.recountTagsWaiting;
    pub const tagsWaiting = taken_status.tagsWaiting;
    pub const pinnedBranches = taken_status.pinnedBranches;
    pub const branchTip = taken_status.branchTip;
    pub const parentOf = taken_status.parentOf;
    pub const canStackOn = taken_status.canStackOn;
    pub const restackLine = taken_status.restackLine;
    pub const restackWithheld = taken_status.restackWithheld;
    pub const restackRewritesUpstream = taken_status.restackRewritesUpstream;
    pub const isStale = taken_status.isStale;
    pub const reviewedBranches = taken_status.reviewedBranches;
    pub const reviewPicks = taken_status.reviewPicks;
    pub const toggleReviewPick = taken_status.toggleReviewPick;
    pub const reviewPicked = taken_status.reviewPicked;
    pub const pickMergedForReview = taken_status.pickMergedForReview;
    pub const takeStatus = taken_status.takeStatus;

    /// Makes `path` the current repository, with the worktree `worktree` open in it, or its own
    /// folder for null. What the model holds of the working tree open before is forgotten.
    pub fn setCurrent(app: *Window, path: ?[]const u8, worktree: ?[]const u8) void {
        // A worktree is open in a repository.
        Always.at(.worktree_open_in_a_repository, path != null or worktree == null);
        defer app.consistent();
        const same_repository = optionalEql(app.current.get(), path);
        if (same_repository and optionalEql(app.worktree.get(), worktree)) return;
        app.current.setMaybe(app.gpa, path);
        app.worktree.setMaybe(app.gpa, worktree);
        app.status.clear();
        app.status_unread = false;
        // A notice is of the working tree open before: its diff, its status, its history, the
        // fetch of its branch.
        app.notice.clear();
        app.status_index.clear();
        app.clearExcluded();
        app.clearFileSelection();
        app.selection.commits.clear();
        app.selection.commit_files.clear();
        app.selection.description = .{};
        app.repository_settings.clear();
        app.issues.clear();
        app.issues_area.clear();
        app.clearReflog();
        app.files.clear();
        app.history.commits.clear();
        app.history.total = 0;
        app.clearComparison();
        app.endMove();
        app.showHistory();
        app.filter.text.clear();
        app.filter.options = .empty;
        app.completing.clear();
        app.created_branch.clear();
        // The commit form is that of the working tree opened: its draft, or an empty one.
        app.showDraft(if (app.draftTree()) |tree| app.shared.draftOf(tree) orelse .{} else .{});
    }

    // ---- the commit form of the working tree open ----

    // Its draft (app/drafts.zig).
    pub const draft = commit_drafts.draft;
    pub const showDraft = commit_drafts.showDraft;
    const draftTree = commit_drafts.draftTree;
    pub const keepDraft = commit_drafts.keepDraft;
    pub const takeDraft = commit_drafts.takeDraft;
    pub const showsItsDraft = commit_drafts.showsItsDraft;
    pub const startFromTemplate = commit_drafts.startFromTemplate;
    pub const pickTemplate = commit_drafts.pickTemplate;
    pub const placeholderToSelect = commit_drafts.placeholderToSelect;

    /// HEAD can be undone: it is the most recent local commit, however it was made, as GitHub
    /// Desktop offers Undo (docs/decisions.md). HEAD is on a branch, the branch's upstream lacks
    /// it (no remote's branch holds it where the branch has no upstream), it has no tag, which
    /// would keep it, and neither an amend nor a rebase waits. The first commit of a branch is
    /// undone with nothing waiting at all, as its branch goes
    /// (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md).
    pub fn canUndoCommit(app: *const Window) bool {
        const s = app.st();
        if (s.tip != .branch) return false;
        if (app.amending() or s.operation == .rebase) return false;
        if (s.totalCommits == 1 and s.operation != null) return false;
        const head = s.commits[0];
        if (head.tags.len != 0) return false;
        return if (forms.contains(s.published, s.branch)) s.ahead != 0 else !head.pushed;
    }

    /// Amend mode is on.
    pub fn amending(app: *const Window) bool {
        return app.amends.get() != null;
    }

    /// Amend mode ends where the status held names another HEAD than the commit it amends, or a
    /// conflict waits, and the message stays as it is, as GitHub Desktop drops `commitToAmend`
    /// alone (docs/decisions.md). A window that holds no status yet keeps it.
    pub fn endAmendOffHead(app: *Window) void {
        const sha = app.amends.get() orelse return;
        const s = app.status.get() orelse return;
        const head_is_it = s.commits.len != 0 and eql(s.commits[0].sha, sha);
        if (head_is_it and s.operation == null and s.conflicts.len == 0) return;
        app.amends.clear();
    }

    // ---- hooks: view models ----

    /// What a call in flight is doing, in the app's words: the `doing` of
    /// its entry in the event's `running`. `call.effect` is the effect it waits for.
    pub fn doing(app: *const Window, _: Allocator, comptime op: M.Operation, call: Rt.Call(op)) []const u8 {
        // A call that asks the person waits for no effect (ADR 0252).
        if (call.asking != null) return texts.waiting_for_answer;
        return texts.doing(op, call.effect, app.st().operation);
    }

    /// Why `action` is withheld for `reason` of `condition`, in the app's words: the `why` of its
    /// entry in the event's `withheld`, the help of its disabled control
    /// (docs/adr/index.md#0178).
    pub fn whyNot(
        app: *const Window,
        a: Allocator,
        comptime condition: M.Condition,
        _: M.WindowRef,
        reason: M.ReasonOf(condition),
        action: M.Action,
    ) []const u8 {
        const conflicted: u32 = @intCast(app.st().conflicts.len);
        // A file resolved by hand is left to resolve for no continue and no commit.
        const unresolved = app.st().unresolved();
        return switch (condition) {
            .canContinue => texts.continueWithheld(a, reason, app.st().operation, unresolved),
            .canUseRemote => texts.remoteActionWithheld(reason),
            .canFetch => texts.fetchWithheld(reason),
            .canPull => texts.pullWithheld(reason),
            .canPush => texts.pushWithheld(reason),
            .changesOnBranch => texts.stashWithheld(a, reason, app.st().operation, conflicted),
            .changesPatchable => texts.patchFilesWithheld(a, reason, app.st().operation, conflicted),
            .patchApplicable => texts.patchFilesWithheld(
                a,
                std.meta.stringToEnum(t.ChangesPatchWithheld, @tagName(reason)).?,
                app.st().operation,
                conflicted,
            ),
            .checkedStashable => texts.stashCheckedWithheld(a, reason, app.st().operation, conflicted),
            .canCreateBranch => texts.createBranchWithheld(reason),
            .canCloseIssue => texts.closeIssueWithheld(reason),
            .canReopenIssue => texts.reopenIssueWithheld(reason),
            .canSyncIssues => texts.syncIssuesWithheld(reason),
            .canEditColumns => texts.editColumnsWithheld(reason),
            .canRenameBranch => texts.renameBranchWithheld(reason),
            .canDeleteBranch => texts.deleteBranchWithheld(reason),
            .canRestack => texts.restackWithheld(a, reason, app.st().operation),
            .onBranchWithCommit, .canRebaseBranch => texts.mergeWithheld(a, reason, action, app.st().operation),
            .canCommit => texts.commitWithheld(a, reason, unresolved),
            .canMergeCompared => texts.mergeComparedWithheld(a, reason, app.st().operation),
            .canCompareBranch => texts.compareWithheld(reason),
            .oneCommitSelected,
            .oneCommitOfCurrentSelected,
            .canCherryPick,
            .commitIsHead,
            .commitIsNotHead,
            .commitNotPushed,
            .commitHasTag,
            .commitNotMerge,
            .selectedCommitsReorderable,
            .canEditMessage,
            .canCommitFixup,
            .canAutosquash,
            => texts.selectedCommitsWithheld(a, M.ReasonOf(condition), reason, app.st().operation),
            .entrySelected,
            .canResetToEntry,
            => texts.entryWithheld(a, M.ReasonOf(condition), reason, app.st().operation),
            // Asked only for a condition that names its reasons.
            else => comptime unreachable,
        };
    }

    /// The view model of `view`, with the error it holds, which words its times as of `now`, the
    /// time the model has.
    pub fn viewModel(
        app: *const Window,
        a: Allocator,
        comptime view: M.View,
        _: M.WindowRef,
        params: M.ViewParamsOf(view),
        held: M.ErrorHeld(view),
        running: []const Running,
    ) M.ViewModelOf(view) {
        return view_models.of(a, view, params, held, app, running);
    }

    /// A range of a long list: the commits the history lists, those loaded
    /// so far or those of the comparison's tab, the rows of the diff that
    /// is shown, in the view of its kind, or the rows of the tree of the area Files and the lines
    /// of its file shown. The view model says how many there
    /// are. A commit's byline says how long before the model's time, `now`, it was written.
    pub fn slice(
        app: *const Window,
        a: Allocator,
        comptime view: M.View,
        comptime list: M.List,
        _: M.WindowRef,
        _: M.ViewParamsOf(view),
        offset: usize,
        limit: usize,
    ) ?[]const M.ItemOf(list) {
        switch (list) {
            .commits => {
                if (view != .HistoryView) return null;
                return view_models.listed(a, app, offset, offset +| limit);
            },
            // The rows of the tree of the area Files, and the lines of its file shown.
            .fileTree => return if (view == .FilesView) area_files.treeRows(app, offset, offset +| limit) else null,
            .fileLines => return if (view == .FilesView) area_files.lineRows(a, app, offset, offset +| limit) else null,
            .diffLines, .diffPairs, .diffWords => {
                const of: FileOf = switch (view) {
                    .ChangesView => .working,
                    .HistoryView => .commit,
                    .StashView => .stash,
                    else => return null,
                };
                if (app.shownDiffOf(of) == null) return null;
                const shown = app.marks(a, of);
                return switch (list) {
                    .diffLines => diffs.rows(a, app.shownHunks(), offset, limit, shown),
                    .diffPairs => diffs.pairs(a, app.shownHunks(), offset, limit, shown),
                    .diffWords => diffs.wordRows(a, app.shownHunks(), offset, limit, shown),
                    else => comptime unreachable,
                };
            },
        }
    }
};

// ---- what the operations are ----

/// Whether the call `call` is one of the remote's: while one runs, `remoteStatus` is `busy`. A save
/// of the repository settings is one where it publishes the branch, as GitHub Desktop's publish of
/// a repository pushes with its button busy; a deletion of a branch that deletes it on the remote
/// too is none, as GitHub Desktop deletes it with its button idle. Sync Issues talks to the remote
/// as a fetch and a push do, and is one, as are the fetches of one remote and of all.
pub fn isRemoteCall(call: *const Running) bool {
    if (call.call(.@"Op.SaveRepositorySettings")) |save| return (save.request orelse return false).publish != null;
    return switch (call.op) {
        .@"Op.Fetch",
        .@"Op.FetchRemote",
        .@"Op.FetchAllRemotes",
        .@"Op.Pull",
        .@"Op.StashAndPull",
        .@"Op.Push",
        .@"Op.ForcePush",
        .@"Op.PublishBranch",
        .@"Op.CloneRepository",
        .@"Op.SyncIssues",
        => true,
        else => false,
    };
}

/// Operations that change which repository is current. They make it current
/// before its status is taken, and their outcome is never dropped for the
/// repository it was made for.
pub fn isRepositoryOp(op: M.Operation) bool {
    return switch (op) {
        .@"Op.LoadAppState",
        .@"Op.OpenWindow",
        .@"Op.CreateRepository",
        .@"Op.AddLocalRepository",
        .@"Op.CloneRepository",
        .@"Op.SwitchRepository",
        .@"Op.SwitchWorktree",
        .@"Op.ArriveInWorktree",
        .@"Op.RemoveRepository",
        => true,
        else => false,
    };
}

/// Whether the commits `list` start with those of `start`, by their shas.
pub fn startsWith(list: []const t.CommitInfo, start: []const t.CommitInfo) bool {
    if (list.len < start.len) return false;
    for (start, list[0..start.len]) |first, other| if (!eql(first.sha, other.sha)) return false;
    return true;
}

/// Whether `a` and `b` are both null, or the same text.
pub fn optionalEql(a: ?[]const u8, b: ?[]const u8) bool {
    const x = a orelse return b == null;
    return eql(x, b orelse return false);
}

/// Two values of one field of the settings say the same.
pub fn sameSetting(x: anytype, y: @TypeOf(x)) bool {
    const T = @TypeOf(x);
    if (T == []const u8) return eql(x, y);
    if (T == t.ProgramChoice) return switch (x) {
        .default => y == .default,
        .program => |id| switch (y) {
            .default => false,
            .program => |other| eql(id, other),
        },
    };
    return x == y;
}

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// A commit of the tests, named `sha`.
pub fn testCommit(sha: []const u8) t.CommitInfo {
    return .{ .sha = sha, .summary = sha, .pushed = false, .tags = &.{} };
}

/// An app core of the tests with the repository `/r` open, and a status listing `commits` of
/// `total`.
pub fn testApp(commits: []const t.CommitInfo, total: u32) *Window {
    const app = Window.alone(std.testing.allocator);
    app.setCurrent("/r", null);
    app.takeStatus(testStatus(1, commits, total));
    return app;
}

/// The status of `/r`, numbered `version`, with `commits` as its first page of `total`.
pub fn testStatus(version: u64, commits: []const t.CommitInfo, total: u32) t.Status {
    var status = empty_status;
    status.version = version;
    status.repository = "/r";
    status.commits = commits;
    status.totalCommits = total;
    return status;
}

test "a status sets the commits loaded and their places, and keeps the pages after an unchanged first one" {
    const app = testApp(&.{ testCommit("c2"), testCommit("c1") }, 4);
    defer app.destroy();
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(1, app.commitIndex("c1"));
    app.history.commits.set(app.gpa, &.{ testCommit("c2"), testCommit("c1"), testCommit("c0") });
    // The same first page: the commit loaded after it stays, at its place.
    app.takeStatus(testStatus(2, &.{ testCommit("c2"), testCommit("c1") }, 4));
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(2, app.commitIndex("c0"));
    // Another first page: the history starts over.
    app.takeStatus(testStatus(3, &.{ testCommit("d3"), testCommit("c2") }, 5));
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(0, app.commitIndex("d3"));
    try std.testing.expectEqual(1, app.commitIndex("c2"));
    try std.testing.expectEqual(null, app.commitIndex("c0"));
    // A branch without a commit, as `git checkout --orphan` leaves HEAD: no commit stays.
    app.takeStatus(testStatus(4, &.{}, 0));
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(0, app.loadedCommits().len);
    try std.testing.expectEqual(null, app.commitIndex("d3"));
}

/// The answer of the projection `p` for `argument` in the window of `app`.
fn projectIn(
    app: *const Window,
    _: Allocator,
    comptime p: M.Projection,
    argument: M.ArgumentOf(p),
    _: []const Running,
) M.AnswerOf(p) {
    return app.project(p, argument);
}

test "a commit is found among those loaded first, then those ahead, then those behind, as the hook answers" {
    var loaded = testCommit("x");
    loaded.summary = "loaded";
    var ahead = testCommit("x");
    ahead.summary = "ahead";
    ahead.pushed = true;
    ahead.tags = &.{"v1"};
    var behind = testCommit("y");
    behind.summary = "behind";
    behind.pushed = true;
    behind.tags = &.{"v2"};
    var pushed = testCommit("w");
    pushed.pushed = true;
    pushed.tags = &.{"v0"};
    const app = testApp(&.{ loaded, pushed }, 2);
    defer app.destroy();
    app.history.comparing = true;
    app.history.ahead.set(app.gpa, &.{ ahead, testCommit("y") });
    app.history.behind.set(app.gpa, &.{behind});
    try std.testing.expectEqualStrings("loaded", app.commitOf("x").?.summary);
    try std.testing.expectEqualStrings("y", app.commitOf("y").?.summary);
    try std.testing.expectEqual(null, app.commitOf("z"));
    // The answers are those of the commit found: of "x" the history's, of "y" the side ahead's.
    const a = std.testing.allocator;
    try std.testing.expect(!projectIn(app, a, .commitPushed, "x", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitTagged, "x", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitPushed, "y", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitTagged, "y", &.{}));
    try std.testing.expect(projectIn(app, a, .commitPushed, "w", &.{}) and projectIn(app, a, .commitTagged, "w", &.{}));
    // HEAD is the status's first commit; a reorder writes again the loaded ones before a merge.
    try std.testing.expect(projectIn(app, a, .commitIsHead, "x", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitIsHead, "w", &.{}));
    try std.testing.expect(projectIn(app, a, .commitRewritable, "w", &.{}));
    try std.testing.expect(!projectIn(app, a, .commitRewritable, "y", &.{}));
    // A commit nothing has loaded is none of them.
    inline for (.{ .commitPushed, .commitTagged, .commitIsHead, .commitRewritable }) |p|
        try std.testing.expect(!projectIn(app, a, p, "z", &.{}));
}

test "a worktree can be removed where the status lists it, linked, and it is not the one open" {
    const app = testApp(&.{testCommit("c1")}, 1);
    defer app.destroy();
    var status = testStatus(2, &.{testCommit("c1")}, 1);
    status.worktrees = &.{ .{ .path = "/r", .main = true }, .{ .path = "/r-fix" }, .{ .path = "/r-open" } };
    app.takeStatus(status);
    const a = std.testing.allocator;
    try std.testing.expect(!projectIn(app, a, .worktreeRemovable, "/r", &.{}));
    try std.testing.expect(projectIn(app, a, .worktreeRemovable, "/r-fix", &.{}));
    try std.testing.expect(!projectIn(app, a, .worktreeRemovable, "/elsewhere", &.{}));
    // The worktree open is the working tree the status is of.
    app.setCurrent("/r", "/r-open");
    status.repository = "/r-open";
    app.takeStatus(status);
    try std.testing.expect(!projectIn(app, a, .worktreeRemovable, "/r-open", &.{}));
    try std.testing.expect(projectIn(app, a, .worktreeRemovable, "/r-fix", &.{}));
    // The repository keeps the worktree open, which every window shares.
    app.shared.open_worktrees.set(app.gpa, &.{.{ .repository = "/r", .worktree = "/r-open" }});
    try std.testing.expectEqualStrings("/r-open", app.openWorktreeOf("/r").?);
    try std.testing.expectEqual(null, app.openWorktreeOf("/r-fix"));
}

test {
    _ = check;
    _ = forms;
    _ = diffs;
    _ = @import("app/image_diffs.zig");
    _ = @import("app/held.zig");
    _ = @import("app/fuzzy.zig");
    _ = message_links;
    _ = commit_message;
    _ = @import("app/path_index.zig");
    _ = @import("app/status_index.zig");
    _ = @import("app/commit_list.zig");
    _ = @import("app/graph.zig");
    _ = commit_history;
    _ = fixups;
    _ = completions;
    _ = @import("app/references.zig");
    _ = line_picks;
    _ = windows;
    _ = steps;
    _ = folds;
    _ = @import("app/steps/commands.zig");
    _ = requests;
    _ = @import("app/templates.zig");
    _ = @import("app/texts.zig");
    _ = area_files;
    _ = @import("app/lfs.zig");
    _ = @import("app_types_test.zig");
}
