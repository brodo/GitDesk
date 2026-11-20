//! GitDesk's app core: the pure, project-specific part of the core
//! (docs/architecture.md, section 1). It owns the model of repositories and
//! implements the hooks the runtime of the UI machine library calls
//! (`uim.Runtime(M).App.of(&app)`):
//!
//! - `state` projects the model to the live state the machine's conditions read
//! - `prepare` makes the request of a call from the model, once
//! - `subject` names what a call acts on: a repository, or git's global config
//! - `step` orders the steps of a call and folds what each brought into the
//!   model (app/steps.zig); it refuses a result that breaks a rule of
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
//! read (`state`, `subject`, `viewModel`, `slice`, `doing`, `validate`) take
//! `*const App`, and so do the functions they call.
//!
//! No IO happens here. Git facts arrive as data: a `Status` snapshot from the
//! `Git.Status` that ends most operations (types.zig). A repository is
//! identified by the path of its working tree.
//!
//! The model owns its values: a hook copies what it keeps (`Held`), and a
//! view model points into the model, which stays as it is until the next
//! message.

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
pub const check = @import("app/check.zig");
pub const forms = @import("app/forms.zig");
pub const diffs = @import("app/diffs.zig");
pub const lines = @import("app/lines.zig");
pub const Held = @import("app/held.zig").Held;
const PathIndex = @import("app/path_index.zig").PathIndex;
pub const CommitList = @import("app/commit_list.zig").CommitList;
const requests = @import("app/requests.zig");
const steps = @import("app/steps.zig");
const view_models = @import("app/view_models.zig");
pub const texts = @import("app/texts.zig");
const must = uim.must;

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Rt = uim.Runtime(M);
pub const OpError = Rt.OpError;
/// A request in flight, as the runtime hands it to `state` and `viewModel`.
pub const Running = Rt.Running;

/// How often the current repository is fetched in the background: the interval of `Fetch.Due`.
pub const auto_fetch_every: uim.Every = .minutes(5);
/// How often `Clock.Minute` posts `minute` with the time, for the times worded by how long ago,
/// and at once as a working tree opens, so the first rows are worded by it
/// (docs/adr/0157-the-watcher-and-the-tick-are-sources.md,
/// docs/adr/0158-a-source-posts-the-time-and-a-message-carries-none.md).
pub const minute: uim.Every = uim.Every.minutes(1).atOnce();

/// The oldest git GitDesk runs with: the status lists the worktrees with
/// `git worktree list --porcelain -z`. The start ends with `Git.TooOld` on an older one
/// (docs/adr/0162-gitdesk-names-the-oldest-git-it-runs-with-and-checks-it-at-start.md).
pub const oldest_git: t.Version = .{ .major = 2, .minor = 36, .patch = 0 };

/// What the model holds of a repository before its first status arrives.
pub const empty_status: t.Status = .{
    .version = 0,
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
const max_fields = 16;

comptime {
    for (@typeInfo(M.Form).@"enum".field_names) |name| {
        if (@typeInfo(M.FieldsOf(@field(M.Form, name))).@"struct".field_names.len > max_fields)
            @compileError("the form " ++ name ++ " has more fields than `Touched` holds");
    }
}

pub const Selection = struct {
    file: Held([]const u8) = .{},
    file_of: FileOf = .working,
    diff_shown: bool = false,
    diff_can_expand: bool = false,
    /// The diff that is shown, with its hunks.
    diff: Held(t.LoadedDiff) = .{},
    /// The number of the read of the diff that is shown (`App.diff_reads`): a
    /// diff asked for before it is older than what is shown.
    diff_read: u64 = 0,
    /// The diff of the selection as it was asked for last: the file, and how
    /// far it is expanded. A call that reads the diff that is shown again
    /// asks for this.
    asked: Held(t.DiffRequest) = .{},
    /// The diff that is shown was expanded: hunk by hunk, or to the whole file.
    expanded: bool = false,
    whole_file: bool = false,
    /// The commits selected in the history: the diff of a file of theirs is asked for with them.
    commits: Held([]const []const u8) = .{},
    /// The files the selected commits change, once their diff without a file arrived.
    commit_files: Held([]const t.ChangedFile) = .{},
};

/// The filter of the changed files of the working tree open: a text and the options that are on.
/// It is not saved, and is empty again when another working tree opens
/// (docs/adr/0153-the-app-core-filters-the-changed-files.md).
pub const Filter = struct {
    text: Held([]const u8) = .{},
    options: std.EnumSet(t.FilterOption) = .empty,
};

pub const HistoryModel = struct {
    /// The commits loaded so far, newest first. They, and those of each side of the comparison,
    /// are found by their sha in constant time.
    commits: CommitList = .{},
    total: u32 = 0,
    comparing: bool = false,
    /// The branch the comparison shown is of.
    compare_branch: Held([]const u8) = .{},
    /// The branch the comparison was asked for last, none once it is cleared or another
    /// repository is current: a comparison that arrives is shown if it is of this branch.
    compare_asked: Held([]const u8) = .{},
    tab: t.CompareTab = .behind,
    ahead: CommitList = .{},
    behind: CommitList = .{},
    /// The commits moved by the keyboard, newest first, while a move goes on
    /// (docs/adr/0184-commits-are-moved-by-the-keyboard-in-the-history-and-the-place-is-the-cores.md).
    moving: Held([]const []const u8) = .{},
    /// Where they would go: the row of the loaded commits the place is just over. Over the first
    /// row it is the newest end, over another just after that row's commit. It stays among the
    /// rows of the commits that can be written again; the move ends once the loaded commits are not
    /// those it started with, or more after them.
    place: usize = 0,
    /// The branch the sidebar selected, whose history is shown: the one asked for last, none for
    /// History; a local one, or by the name its remote gives it a remote's. Checked out, a local
    /// one's history is HEAD's, the commits above
    /// (docs/adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md).
    branch: Held([]const u8) = .{},
    /// The remote of `branch` where it is a remote's; null for a local one.
    remote: Held([]const u8) = .{},
    /// The commits of `branch` loaded so far, newest first, while it is not checked out; none
    /// while its first page loads.
    branch_commits: CommitList = .{},
    branch_total: u32 = 0,
};

/// A branch the sidebar names: a local one, or with `remote` one of that remote, by the name the
/// remote gives it
/// (docs/adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md).
pub const BranchOf = struct {
    branch: []const u8,
    remote: ?[]const u8 = null,

    /// Its full ref: `refs/heads/<branch>`, or `refs/remotes/<remote>/<branch>`.
    pub fn ref(b: BranchOf, a: Allocator) []const u8 {
        if (b.remote) |remote| return must(a.print("refs/remotes/{s}/{s}", .{ remote, b.branch }));
        return must(a.print("refs/heads/{s}", .{b.branch}));
    }

    /// Its name as a person reads it: `feature/login`, or of a remote's `origin/feature/login`.
    pub fn name(b: BranchOf, a: Allocator) []const u8 {
        const remote = b.remote orelse return b.branch;
        return must(a.print("{s}/{s}", .{ remote, b.branch }));
    }
};

/// A call that failed with no dialog to say so: what a notice shows.
pub const Failure = struct {
    op: M.Operation,
    /// The task that made the call, if one did.
    task: ?M.Task = null,
    err: OpError,
    /// What failed and why, in the app's words: the `text` of the notice.
    text: []const u8,
};

/// The remote a fetch reached for: the working tree it was made for, and the remote of its branch,
/// as the status names it.
pub const FetchedRemote = struct {
    work_tree: []const u8,
    remote: ?[]const u8,

    fn eql(x: FetchedRemote, y: FetchedRemote) bool {
        return std.mem.eql(u8, x.work_tree, y.work_tree) and optionalEql(x.remote, y.remote);
    }
};

pub const App = struct {
    gpa: Allocator,
    /// What the shell can do, as the settings the app core was created with say. It doesn't change
    /// while the app core lives
    /// (docs/adr/0175-a-shell-says-what-it-can-do-and-the-core-offers-nothing-it-cant.md).
    can: std.EnumSet(t.ShellCan),

    welcome_completed: bool = false,
    /// The paths of the repositories GitDesk knows.
    repositories: Held([]const []const u8) = .{},
    aliases: Held([]const t.RepositoryAlias) = .{},
    /// The path of the current repository, as the list holds it.
    current: Held([]const u8) = .{},
    /// The working tree open in the current repository, where it is another of its worktrees than
    /// its own folder: what the calls act on (`workTree`)
    /// (docs/adr/0115-a-worktree-is-the-working-tree-a-repository-has-open.md).
    worktree: Held([]const u8) = .{},
    /// The repositories of the list that have another of their worktrees open, as the saved state
    /// keeps them: a switch to one opens it there.
    open_worktrees: Held([]const t.RepositoryWorktree) = .{},
    identity: Held(t.Identity) = .{},
    /// The app's settings, as the saved state holds them: the defaults until it is read
    /// (docs/adr/0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md).
    settings: t.StateSettings = .{},
    /// What the texts of `settings` point into: the settings as `keepSettings` was last handed them.
    settings_held: Held(t.StateSettings) = .{},
    /// The box "Do not show this message again" of the confirmation shown is ticked. A
    /// confirmation opens with it clear.
    dont_show_again: bool = false,
    /// What the repository settings started with, as `Op.LoadRepositorySettings` read it
    /// (docs/adr/0121-the-repository-settings-start-with-what-the-repository-has.md).
    repository_settings: Held(t.RepositorySettings) = .{},
    /// The editors and the terminals the shell found, as `Op.ListPrograms` read them before the
    /// settings opened
    /// (docs/adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md).
    programs: Held(t.Programs) = .{},

    /// The newest status snapshot of the current repository.
    status: Held(t.Status) = .{},
    /// The status after a command couldn't be read: `status` is from before it, until one is
    /// taken (docs/adr/0137-a-status-read-that-fails-after-a-command-is-read-again-and-then-said.md).
    status_unread: bool = false,
    /// The changed paths left out of the next commit. Set with `setExcluded`.
    excluded: Held([]const []const u8) = .{},
    /// The changed files the next commit includes some lines of and not others, none of them in
    /// `excluded` (docs/adr/0112-the-next-commit-includes-lines-of-a-file.md).
    partial: Held([]const lines.PartialFile) = .{},
    /// The paths of `excluded`, and of the changes of `status`, for lookups.
    excluded_index: PathIndex = .{},
    changed_index: PathIndex = .{},
    amending: bool = false,
    /// The options of the next commit that are on, which `commitOptions.toggle` turns on or off
    /// (docs/adr/0171-the-commit-options-are-a-menu-whose-model-says-what-is-on.md).
    commit_options: std.EnumSet(t.CommitOption) = .empty,
    can_undo_commit: bool = false,
    merge_strategy: t.MergeStrategy = .merge,
    selection: Selection = .{},
    filter: Filter = .{},
    /// The number of the last diff a call asked for. A diff is numbered when
    /// its step asks for it, so one asked for later has a higher number: its
    /// read began later, and what it read is newer.
    diff_reads: u64 = 0,
    history: HistoryModel = .{},
    /// Set by Op.CreateBranch for the checkout that follows it.
    created_branch: Held([]const u8) = .{},
    /// The branch of the open BranchContextMenu: branch actions act on it.
    menu_branch: Held([]const u8) = .{},
    /// The branch of the open RemoteBranchContextMenu, which its checkout and the copy of its name
    /// act on (ADR 0215).
    menu_remote_branch: Held(t.RemoteBranch) = .{},
    layout: t.Layout = .unified,
    hide_whitespace: bool = false,
    /// The time, in milliseconds since 1970-01-01 00:00 UTC, as `minute` last carried it, which
    /// the times of the view models are worded against; null before the first, when a time is
    /// worded by its date (docs/adr/0158-a-source-posts-the-time-and-a-message-carries-none.md).
    now: ?i64 = null,

    /// The last failure of a task or a concurrent operation, shown as a banner.
    notice: Held(Failure) = .{},
    /// The remote whose last fetch ended with `Remote.Failed`: a fetch GitDesk starts by itself
    /// that fails the same way says nothing new
    /// (docs/adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md).
    fetch_failed: Held(FetchedRemote) = .{},
    /// The values of each open form. The commit message is always open: it outlives its view.
    forms: uim.FormStore(M),
    /// The fields of each form the user edited since the form opened or the core last set it,
    /// and every field of one whose submit was refused since. A field that is empty is quiet
    /// until it is touched
    /// (docs/adr/0101-a-field-shows-its-error-once-it-is-touched-or-holds-something.md).
    touched: std.EnumArray(M.Form, Touched) = .initFill(.empty),

    /// What the app core is created with: what it uses of the settings a shell creates the core
    /// with. The core's project hands it to `create`, made from those settings by `of`, and so does
    /// a replay from the settings of a log's first line
    /// (docs/adr/0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md).
    pub const Given = struct {
        /// What the shell can do (ADR 0175).
        can: std.EnumSet(t.ShellCan),

        /// What the app core uses of `settings`. It keeps nothing of them that it doesn't copy.
        pub fn of(settings: t.CoreSettings) Given {
            return .{ .can = .initMany(settings.can) };
        }

        /// A shell that can do every case: the one the simulation explores, so it reaches every
        /// action, and the one of the tests that don't look at what a shell can do.
        pub const every: Given = .{ .can = .full };
    };

    pub fn create(gpa: Allocator, given: Given) *App {
        const app = must(gpa.create(App));
        app.* = .{ .gpa = gpa, .can = given.can, .forms = .init(gpa) };
        app.forms.open(.CommitMessageForm);
        return app;
    }

    pub fn destroy(app: *App) void {
        app.repositories.clear();
        app.aliases.clear();
        app.current.clear();
        app.worktree.clear();
        app.open_worktrees.clear();
        app.identity.clear();
        app.repository_settings.clear();
        app.programs.clear();
        app.settings_held.clear();
        app.status.clear();
        app.excluded.clear();
        app.partial.clear();
        app.excluded_index.deinit(app.gpa);
        app.changed_index.deinit(app.gpa);
        app.selection.file.clear();
        app.selection.diff.clear();
        app.selection.asked.clear();
        app.selection.commits.clear();
        app.selection.commit_files.clear();
        app.filter.text.clear();
        app.history.commits.deinit(app.gpa);
        app.history.compare_branch.clear();
        app.history.compare_asked.clear();
        app.history.ahead.deinit(app.gpa);
        app.history.behind.deinit(app.gpa);
        app.history.moving.clear();
        app.history.branch.clear();
        app.history.remote.clear();
        app.history.branch_commits.deinit(app.gpa);
        app.created_branch.clear();
        app.menu_branch.clear();
        app.menu_remote_branch.clear();
        app.notice.clear();
        app.fetch_failed.clear();
        app.forms.deinit();
        const gpa = app.gpa;
        gpa.destroy(app);
    }

    // ---- reading the model ----

    /// The status of the current repository, or an empty one.
    pub fn st(app: *const App) t.Status {
        return app.status.get() orelse empty_status;
    }

    pub fn repositoryList(app: *const App) []const []const u8 {
        return app.repositories.get() orelse &.{};
    }

    pub fn loadedCommits(app: *const App) []const t.CommitInfo {
        return app.history.commits.get() orelse &.{};
    }

    /// The commits the history lists: those of the tab shown while a comparison is, else those
    /// loaded (docs/adr/0116-a-comparison-lists-its-commits-as-the-history-does.md).
    pub fn listedCommits(app: *const App) []const t.CommitInfo {
        return app.listedList().get() orelse &.{};
    }

    /// The list of `listedCommits`, which finds them by their sha.
    pub fn listedList(app: *const App) *const CommitList {
        const h = &app.history;
        if (app.showsOther()) return &h.branch_commits;
        if (!h.comparing) return &h.commits;
        return switch (h.tab) {
            .ahead => &h.ahead,
            .behind => &h.behind,
        };
    }

    /// The history lists the commits loaded of HEAD, or of a branch not checked out: the list the
    /// next page continues; while a comparison is shown, no page is to load.
    pub fn pagedList(app: *const App) *const CommitList {
        return if (app.showsOther()) &app.history.branch_commits else &app.history.commits;
    }

    /// How many commits the history of `pagedList` has.
    pub fn pagedTotal(app: *const App) u32 {
        return if (app.showsOther()) app.history.branch_total else app.history.total;
    }

    /// The commit `sha`, of the history loaded, of the branch shown or of the comparison shown;
    /// null if none has it: the history's first, then the branch's, then each side's. A view names
    /// a commit by its sha
    /// (docs/adr/0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md).
    pub fn commitOf(app: *const App, sha: []const u8) ?t.CommitInfo {
        const h = &app.history;
        return h.commits.of(sha) orelse h.branch_commits.of(sha) orelse h.ahead.of(sha) orelse h.behind.of(sha);
    }

    // ---- the branch the sidebar selected ----
    // docs/adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md

    /// The branch whose history is shown, local or a remote's; null for History.
    pub fn shownBranch(app: *const App) ?BranchOf {
        return .{ .branch = app.history.branch.get() orelse return null, .remote = app.history.remote.get() };
    }

    /// The local branch whose history is shown; null for History and for a remote's branch.
    pub fn shownLocal(app: *const App) ?[]const u8 {
        const shown = app.shownBranch() orelse return null;
        return if (shown.remote == null) shown.branch else null;
    }

    /// The history shows a branch that is not checked out, which a remote's branch never is.
    pub fn showsOther(app: *const App) bool {
        const shown = app.shownBranch() orelse return false;
        return shown.remote != null or !eql(shown.branch, app.st().branch);
    }

    /// The branch the history shows is `shown`, whose history is asked for: none of its commits
    /// is loaded yet. A comparison shown ends, and so does a move of commits by the keyboard.
    pub fn showBranch(app: *App, shown: BranchOf) void {
        app.history.branch.set(app.gpa, shown.branch);
        app.history.remote.setMaybe(app.gpa, shown.remote);
        app.history.branch_commits.clear();
        app.history.branch_total = 0;
        app.clearComparison();
        app.endMove();
    }

    /// The history shows no branch the sidebar selected: History is selected.
    pub fn showHistory(app: *App) void {
        app.history.branch.clear();
        app.history.remote.clear();
        app.history.branch_commits.clear();
        app.history.branch_total = 0;
    }

    /// The branch selected: the one of the open BranchContextMenu or RemoteBranchContextMenu, else
    /// the one the history shows.
    pub fn selectedBranch(app: *const App) ?BranchOf {
        if (app.menu_branch.get()) |branch| return .{ .branch = branch };
        if (app.menu_remote_branch.get()) |of| return .{ .branch = of.branch, .remote = of.remote };
        return app.shownBranch();
    }

    /// What a checkout goes to: the branch `picked` in the UI, local or a remote's, the one
    /// Op.CreateBranch just created, which continues with the checkout, or the one the history
    /// shows, which Branch › Check Out names; else the current one. It points into the model.
    pub fn checkoutOf(app: *const App, picked: t.CheckoutParams) t.SwitchRequest {
        if (picked.branch) |branch| return app.switchTo(.{ .branch = branch, .remote = picked.remote });
        if (app.created_branch.get()) |created| return .{ .branch = created };
        if (app.shownBranch()) |shown| return app.switchTo(shown);
        return .{ .branch = app.st().branch };
    }

    /// The switch that checks out `target`: a local branch itself; of a remote's, the local branch
    /// the status says tracks it, or one of its name made from it and tracking it (ADR 0215).
    fn switchTo(app: *const App, target: BranchOf) t.SwitchRequest {
        const remote = target.remote orelse return .{ .branch = target.branch };
        if (app.remoteBranchOf(remote, target.branch)) |known| if (known.trackedBy) |local| return .{ .branch = local };
        return .{ .branch = target.branch, .track = .{ .remote = remote, .branch = target.branch } };
    }

    /// The branch `branch` of the remote `remote`, as the status lists it; null where it doesn't.
    pub fn remoteBranchOf(app: *const App, remote: []const u8, branch: []const u8) ?t.RemoteBranchInfo {
        for (app.st().remoteBranches) |known| {
            if (eql(known.remote, remote) and eql(known.branch, branch)) return known;
        }
        return null;
    }

    /// The full ref of the branch the history shows, which its pages are read by.
    pub fn shownRef(app: *const App, a: Allocator) ?[]const u8 {
        return (app.shownBranch() orelse return null).ref(a);
    }

    /// Whether the commit `sha` is loaded or of the comparison shown, and is HEAD.
    pub fn commitIsHead(app: *const App, sha: []const u8) bool {
        const commits = app.st().commits;
        if (commits.len == 0 or !eql(commits[0].sha, sha)) return false;
        return app.commitOf(sha) != null;
    }

    /// The working tree the calls act on: the worktree open in the current repository, or its own
    /// folder (docs/adr/0115-a-worktree-is-the-working-tree-a-repository-has-open.md).
    pub fn workTree(app: *const App) ?[]const u8 {
        return app.worktree.get() orelse app.current.get();
    }

    /// The worktree the repository `repository` has open in place of its own folder, if any.
    pub fn openWorktreeOf(app: *const App, repository: []const u8) ?[]const u8 {
        for (app.open_worktrees.get() orelse &.{}) |open| if (eql(open.repository, repository)) return open.worktree;
        return null;
    }

    /// Whether the worktree at `path` can be removed: one the status lists, linked, and not the
    /// one that is open. git removes neither the main worktree nor the one it runs in.
    pub fn worktreeRemovable(app: *const App, path: []const u8) bool {
        if (app.workTree()) |open| if (eql(open, path)) return false;
        for (app.st().worktrees) |listed| if (eql(listed.path, path)) return !listed.main;
        return false;
    }

    /// Whether the commits loaded and those of each side of the comparison are found where they are,
    /// and each list counts its commits before the first merge as they are.
    pub fn commitListsAgree(app: *const App) bool {
        const h = &app.history;
        return h.commits.agrees() and h.branch_commits.agrees() and h.ahead.agrees() and h.behind.agrees();
    }

    /// The place of the commit `sha` among the loaded commits, HEAD's being 0; null if it is not
    /// loaded.
    pub fn commitIndex(app: *const App, sha: []const u8) ?usize {
        return app.history.commits.placeOf(sha);
    }

    /// How many of the loaded commits, from HEAD, a reorder or a squash can write again: those
    /// newer than the newest merge
    /// (docs/adr/0108-the-core-sends-no-reorder-or-squash-git-refuses.md).
    pub fn rewritableCount(app: *const App) usize {
        return app.history.commits.before_merge;
    }

    /// Whether a reorder or a squash can write the commit `sha` again: it is loaded, among the
    /// first `rewritableCount`.
    pub fn rewritable(app: *const App, sha: []const u8) bool {
        return (app.commitIndex(sha) orelse return false) < app.rewritableCount();
    }

    // ---- commits moved by the keyboard ----
    // docs/adr/0184-commits-are-moved-by-the-keyboard-in-the-history-and-the-place-is-the-cores.md

    /// The commits moved by the keyboard, newest first; null while no move goes on.
    pub fn moved(app: *const App) ?[]const []const u8 {
        return app.history.moving.get();
    }

    /// The commits `commit.reorder` moves from the menu of the commit `sha`, newest first: the
    /// commits selected, where it is one of them and each can be written again, as a drag takes
    /// them; else that commit.
    pub fn reorderedWith(app: *const App, a: Allocator, sha: []const u8) []const []const u8 {
        const picked = app.selection.commits.get() orelse &.{};
        const all_rewritable = for (picked) |one| {
            if (!app.rewritable(one)) break false;
        } else true;
        if (!forms.contains(picked, sha) or !all_rewritable) return must(a.dupe([]const u8, &.{sha}));
        var out: std.ArrayList([]const u8) = .empty;
        for (app.loadedCommits()[0..app.rewritableCount()]) |commit| {
            if (forms.contains(picked, commit.sha)) must(out.append(a, commit.sha));
        }
        return out.items;
    }

    /// Starts moving the commits `commit.reorder` moves from the menu of the commit `sha`: the
    /// place is where they are, just over the newest of them.
    pub fn beginMove(app: *App, sha: []const u8) void {
        if (!app.rewritable(sha)) return;
        var arena: ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const shas = app.reorderedWith(arena.allocator(), sha);
        app.history.moving.set(app.gpa, shas);
        app.history.place = app.commitIndex(shas[0]).?;
    }

    /// No commits are moved by the keyboard.
    pub fn endMove(app: *App) void {
        app.history.moving.clear();
        app.history.place = 0;
    }

    /// The place can go one row towards the newest commit.
    pub fn placeUp(app: *const App) bool {
        return app.moved() != null and app.history.place > 0;
    }

    /// The place can go one row towards the oldest commit: it stays among the rows of the commits
    /// that can be written again.
    pub fn placeDown(app: *const App) bool {
        return app.moved() != null and app.history.place + 1 < app.rewritableCount();
    }

    /// The place goes one row towards the newest commit (`up`) or the oldest, as far as it can.
    pub fn movePlace(app: *App, up: bool) void {
        if (up and app.placeUp()) app.history.place -= 1;
        if (!up and app.placeDown()) app.history.place += 1;
    }

    /// The commit the place is just after, as a drop into the list names it: null at the newest
    /// end, and while no move goes on.
    pub fn placeAfter(app: *const App) ?[]const u8 {
        if (app.moved() == null or app.history.place == 0) return null;
        const loaded = app.loadedCommits();
        return if (app.history.place < loaded.len) loaded[app.history.place].sha else null;
    }

    /// The place is just after one of the commits moved, or at the newest end while HEAD is one of
    /// them: a drop there moves nothing, as a drag's drop next to itself.
    pub fn placeByMoved(app: *const App) bool {
        const shas = app.moved() orelse return false;
        const loaded = app.loadedCommits();
        if (app.history.place >= loaded.len) return false;
        return forms.contains(shas, loaded[app.history.place].sha);
    }

    /// The hunks of the diff that is shown.
    pub fn shownHunks(app: *const App) []const t.DiffHunk {
        return if (app.selection.diff.get()) |diff| diff.hunks else &.{};
    }

    pub fn isExcluded(app: *const App, path: []const u8) bool {
        return app.excluded_index.contains(path);
    }

    /// Whether the working tree has a change of the file at `path`.
    pub fn isChanged(app: *const App, path: []const u8) bool {
        return app.changed_index.contains(path);
    }

    /// Leaves the files of `paths` out of the next commit, and no others.
    pub fn setExcluded(app: *App, paths: []const []const u8) void {
        app.excluded.set(app.gpa, paths);
        app.excluded_index.reset(app.gpa, app.excluded.get().?);
    }

    /// The next commit includes every changed file, whole.
    pub fn clearExcluded(app: *App) void {
        app.excluded.clear();
        app.excluded_index.clear();
        app.partial.clear();
    }

    /// The files the next commit includes some lines of and not others.
    pub fn partialFiles(app: *const App) []const lines.PartialFile {
        return app.partial.get() orelse &.{};
    }

    /// The lines the next commit includes of the file at `path`, if it includes some and not others.
    pub fn partialOf(app: *const App, path: []const u8) ?lines.PartialFile {
        for (app.partialFiles()) |file| if (eql(file.path, path)) return file;
        return null;
    }

    /// The files of `partial` but the one at `path`, which is `file` if it is not null.
    pub fn setPartial(app: *App, path: []const u8, file: ?lines.PartialFile) void {
        var rest: std.ArrayList(lines.PartialFile) = .empty;
        defer rest.deinit(app.gpa);
        for (app.partial.get() orelse &.{}) |held| if (!eql(held.path, path)) must(rest.append(app.gpa, held));
        if (file) |f| must(rest.append(app.gpa, f));
        app.partial.set(app.gpa, rest.items);
    }

    /// How much of the changes of the file at `path` the next commit includes.
    pub fn inclusionOf(app: *const App, path: []const u8) t.Inclusion {
        if (app.isExcluded(path)) return .none;
        return if (app.partialOf(path) != null) .some else .all;
    }

    /// Whether lines of the changed file at `path` can be picked one by one: one that is new or
    /// modified and not conflicted, while no operation waits, whose index holds its result
    /// (docs/adr/0112-the-next-commit-includes-lines-of-a-file.md).
    pub fn linesOfFileCanBePicked(app: *const App, path: []const u8) bool {
        const s = app.st();
        if (s.operation != null or s.conflicted(path)) return false;
        for (s.changes) |change| if (eql(change.path, path)) return change.kind != .deleted;
        return false;
    }

    /// The diff of a change shown in the changes view, if its lines can be picked: it has
    /// changed lines, its file can have lines picked, white space is shown, and its lines are
    /// UTF-8: a patch of a line whose bytes were replaced doesn't apply (ADR 0150).
    pub fn selectableDiff(app: *const App) ?t.LoadedDiff {
        const diff = app.shownDiffOf(.working) orelse return null;
        if (app.hide_whitespace or diff.content != .text or diff.notUtf8) return null;
        const path = app.selection.file.get() orelse return null;
        if (!app.linesOfFileCanBePicked(path)) return null;
        for (diff.hunks) |hunk| for (hunk.lines) |line| if (lines.isChange(line)) return diff;
        return null;
    }

    /// Whether the next commit includes each line of the diff of a change that is shown, in the
    /// order of its lines; null while none is shown.
    pub fn shownPicks(app: *const App, a: Allocator) ?[]const bool {
        const diff = app.shownDiffOf(.working) orelse return null;
        const path = app.selection.file.get() orelse return null;
        return app.picksOf(a, path, diff.hunks);
    }

    /// Whether the next commit includes each line of `hunks`, the diff of the file at `path`.
    pub fn picksOf(app: *const App, a: Allocator, path: []const u8, hunks: []const t.DiffHunk) []bool {
        if (app.partialOf(path)) |file| {
            if (lines.lineCount(file.hunks) == lines.lineCount(hunks)) return must(a.dupe(bool, file.picks));
            return lines.rekeyed(a, file, hunks);
        }
        return lines.filled(a, hunks, !app.isExcluded(path));
    }

    /// The next commit includes the lines `picks` picks of `hunks`, the diff of the file at `path`
    /// as it was read last: all of them, none, or some, with `default` for a changed line a diff
    /// read again brings.
    pub fn pickLines(app: *App, path: []const u8, hunks: []const t.DiffHunk, picks: []const bool, default: bool) void {
        var arena: ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const all = lines.inclusionOfAll(arena.allocator(), hunks, picks);
        var others: std.ArrayList([]const u8) = .empty;
        defer others.deinit(app.gpa);
        for (app.excluded.get() orelse &.{}) |other| if (!eql(other, path)) must(others.append(app.gpa, other));
        if (all == .none) must(others.append(app.gpa, path));
        app.setExcluded(others.items);
        app.setPartial(path, if (all == .some) .{
            .path = path,
            .hunks = hunks,
            .picks = picks,
            .default = default,
        } else null);
    }

    /// How many changed files the next commit includes.
    pub fn includedCount(app: *const App) usize {
        var n: usize = 0;
        for (app.st().changes) |change| n += @intFromBool(!app.isExcluded(change.path));
        return n;
    }

    // ---- the filter of the changed files (docs/adr/0153-the-app-core-filters-the-changed-files.md) ----

    /// The text of the filter, empty for none.
    pub fn filterText(app: *const App) []const u8 {
        return app.filter.text.get() orelse "";
    }

    /// The filter holds something: a text, or an option that is on.
    pub fn filtering(app: *const App) bool {
        return app.filterText().len != 0 or app.filter.options.count() != 0;
    }

    /// Whether `option` holds for the changed file `change`, whatever the filter. The options of
    /// a kind read the kind a person sees.
    pub fn optionHolds(app: *const App, option: t.FilterOption, change: t.Change) bool {
        return switch (option) {
            .included => app.inclusionOf(change.path) != .none,
            .excluded => app.inclusionOf(change.path) == .none,
            .new => change.kind.seen() == .new,
            .modified => change.kind.seen() == .modified,
            .deleted => change.kind.seen() == .deleted,
        };
    }

    /// Whether the changed file `change` shows. A conflicted file always does. Else it passes each
    /// kind of options, `included` and `excluded` one and `new`, `modified` and `deleted` the
    /// other, when none of the kind's options is on or one that is holds for it, and holds the
    /// text anywhere in its path, whatever the case of its letters.
    pub fn shows(app: *const App, change: t.Change) bool {
        if (app.st().conflicted(change.path)) return true;
        const kinds = [_][]const t.FilterOption{ &.{ .included, .excluded }, &.{ .new, .modified, .deleted } };
        for (kinds) |kind| {
            var on = false;
            var holds = false;
            for (kind) |option| if (app.filter.options.contains(option)) {
                on = true;
                holds = holds or app.optionHolds(option, change);
            };
            if (on and !holds) return false;
        }
        const text = app.filterText();
        return text.len == 0 or std.ascii.findIgnoreCase(change.path, text) != null;
    }

    /// Whether the changed file at `path` is one the filter hides.
    pub fn hides(app: *const App, path: []const u8) bool {
        for (app.st().changes) |change| if (eql(change.path, path)) return !app.shows(change);
        return false;
    }

    /// The changed files that show, in the order of the status.
    pub fn shownChanges(app: *const App, a: Allocator) []const t.Change {
        var out: std.ArrayList(t.Change) = .empty;
        for (app.st().changes) |change| if (app.shows(change)) must(out.append(a, change));
        return out.items;
    }

    /// What the filter hides, as the conditions read it.
    pub fn filterState(app: *const App) t.Filter {
        var shown: usize = 0;
        var hides_included = false;
        for (app.st().changes) |change| {
            if (app.shows(change)) {
                shown += 1;
            } else if (app.inclusionOf(change.path) != .none) hides_included = true;
        }
        return .{
            .optionOn = app.filter.options.count() != 0,
            .hidesEveryFile = app.st().changes.len != 0 and shown == 0,
            .hidesIncluded = hides_included,
        };
    }

    /// A file of the working tree selected that the filter hides is selected no more, and the diff
    /// shows none.
    pub fn dropHiddenSelection(app: *App) void {
        if (app.selection.file_of != .working) return;
        const path = app.selection.file.get() orelse return;
        if (app.hides(path)) app.clearFileSelection();
    }

    /// What a repository is called in the UI: its alias, or the last part of its path.
    pub fn repositoryName(app: *const App, path: []const u8) []const u8 {
        return app.aliasOf(path) orelse forms.lastPart(path);
    }

    /// The alias of the repository at `path`; null where it has none.
    pub fn aliasOf(app: *const App, path: []const u8) ?[]const u8 {
        for (app.aliases.get() orelse &.{}) |alias| if (eql(alias.repository, path)) return alias.alias;
        return null;
    }

    pub fn remoteStatus(app: *const App, running: []const Running) t.RemoteStatus {
        if (app.remoteCall(running) != null) return .busy;
        const s = app.st();
        if (!s.remote) return .noRemote;
        if (!forms.contains(s.published, s.branch)) return .unpublishedBranch;
        const ahead = s.ahead > 0 or s.unpushedTags > 0;
        if (ahead and s.behind > 0) return .diverged;
        return if (ahead) .ahead else if (s.behind > 0) .behind else .upToDate;
    }

    /// What the remote's button does once no call of the remote runs: the way
    /// `RemoteAction.Route` takes by the status of the remote then.
    pub fn remoteAction(app: *const App) t.RemoteAction {
        return switch (app.remoteStatus(&.{})) {
            .noRemote => .addRemote,
            .unpublishedBranch => .publish,
            .ahead => .push,
            .behind, .diverged => .pull,
            .upToDate, .busy => .fetch,
        };
    }

    /// The call of the remote that runs, if one does: `remoteStatus` is `busy` while it runs.
    pub fn remoteCall(_: *const App, running: []const Running) ?M.Operation {
        for (running) |request| if (isRemoteOp(request.op)) return request.op;
        return null;
    }

    fn facts(app: *const App) forms.Facts {
        const s = app.st();
        return .{
            .branch = s.branch,
            .branches = s.branches,
            .shown = if (app.showsOther()) app.shownLocal() else null,
            .showsRemote = if (app.shownBranch()) |shown| shown.remote != null else false,
            .repositories = app.repositoryList(),
            .commits = app.loadedCommits(),
            .worktrees = s.worktrees,
            .remoteUrl = if (app.repository_settings.get()) |read| read.remoteUrl else null,
            .programs = app.programs.get() orelse t.Programs{},
            .settings = app.settings,
        };
    }

    // ---- hooks: the sources ----

    /// The request of each source, while its condition holds, each a source of one run: the
    /// interval of the fetch and of the minute, and the folder of the working tree open, which
    /// `Folder.Watch` watches, none while none is open; another working tree opened is another
    /// run (docs/adr/0157-the-watcher-and-the-tick-are-sources.md,
    /// docs/adr/0204-a-source-says-how-many-runs-it-has-and-an-effect-whether-it-ends-its-call.md).
    pub fn sources(
        app: *const App,
        _: Allocator,
        comptime source: M.Source,
        _: ?M.WindowRef,
    ) M.SourceRequestsOf(source) {
        return switch (source) {
            .@"Fetch.Due" => auto_fetch_every,
            .@"Clock.Minute" => minute,
            .@"Folder.Watch" => .{ .path = app.workTree() orelse return null },
        };
    }

    // ---- hooks: the live state ----

    pub fn state(app: *const App, _: Allocator, running: []const Running) t.State {
        const s = app.st();
        const acts_on = app.menu_branch.get() orelse s.branch;
        return .{
            .app = .{
                .welcomeCompleted = app.welcome_completed,
                .hasRepositories = app.repositoryList().len != 0,
                .repositoryOpen = app.workTree() != null,
                .can = shellCans(app.can),
                .aliases = .{ .open = app.current.get(), .held = app.aliases.get() orelse &.{} },
            },
            .repo = .{
                .remoteStatus = app.remoteStatus(running),
                .hasChanges = s.changes.len != 0,
                .hasTrackedChanges = for (s.changes) |change| {
                    if (change.kind != .untracked) break true;
                } else false,
                .hasIncludedChanges = app.includedCount() != 0,
                .allowEmptyCommit = app.commit_options.contains(.allowEmpty),
                .amending = app.amending,
                .canUndoCommit = app.can_undo_commit,
                .hasStash = s.stash,
                .branchIsDefault = eql(s.branch, s.defaultBranch),
                .actsOnDefaultBranch = eql(acts_on, s.defaultBranch),
                .selectedIsCurrent = if (app.selectedBranch()) |selected|
                    selected.remote == null and eql(selected.branch, s.branch)
                else
                    null,
                .branchPublished = forms.contains(s.published, s.branch),
                .hasRemote = s.remote,
                .operation = s.operation,
                .editing = s.editing,
                .patchNotApplied = s.patchNotApplied,
                .conflictedFiles = @intCast(s.conflicts.len),
                .statusUnread = app.status_unread,
            },
            .selection = .{
                .file = app.selection.file.get(),
                .diffOf = app.diffShownOf(),
                .diffCanExpand = app.diffShownOf() != null and app.selection.diff_can_expand,
                .diffSelectable = app.selectableDiff() != null,
                .diffOfOneCommit = app.diffShownOf() == .commit and
                    if (app.selection.commits.get()) |shas| shas.len == 1 else false,
            },
            .filter = app.filterState(),
            .history = .{
                .comparing = app.history.comparing,
                // While a comparison is shown, the list holds its commits: there is no page to load;
                // while the first page of a branch loads, its history is not known yet.
                .hasMore = !app.history.comparing and app.pagedList().get() != null and
                    app.pagedList().get().?.len < app.pagedTotal(),
                .showsOther = app.showsOther(),
                .showsBranch = app.shownBranch() != null,
                .compareBehind = app.history.comparing and app.history.behind.get() != null and
                    app.history.behind.get().?.len != 0,
                .mergeStrategy = app.merge_strategy,
                .moving = app.moved() != null,
                .placeUp = app.placeUp(),
                .placeDown = app.placeDown(),
                .placeByMoved = app.placeByMoved(),
            },
            .settings = app.settings,
        };
    }

    /// What the model says of the commit or the worktree the top view names, or a route's context
    /// names, as the conditions
    /// read it (docs/adr/0196-a-condition-reads-a-projection-of-the-model-that-takes-a-param.md).
    /// A commit is found by its sha in the index of each list, as `commitOf` finds it.
    pub fn project(
        app: *const App,
        _: Allocator,
        comptime projection: M.Projection,
        _: ?M.WindowRef,
        argument: M.ArgumentOf(projection),
        _: []const Running,
    ) M.AnswerOf(projection) {
        return switch (projection) {
            .commitPushed => if (app.commitOf(argument)) |commit| commit.pushed else false,
            .commitTagged => if (app.commitOf(argument)) |commit| commit.tags.len != 0 else false,
            .commitIsHead => app.commitIsHead(argument),
            .commitRewritable => app.rewritable(argument),
            .worktreeRemovable => app.worktreeRemovable(argument),
            .worktreeIsOpen => if (app.workTree()) |open| eql(open, argument) else false,
        };
    }

    // ---- hooks: forms ----

    /// Field edits from the shell: each field an edit sends is touched. The steps of a call edit
    /// the forms too, through the store, which touches nothing.
    pub fn edit(app: *App, comptime form: M.Form, _: M.WindowRef, fields: M.FieldsOf(form)) void {
        app.forms.edit(form, fields);
        const touched = app.touched.getPtr(form);
        inline for (@typeInfo(M.FieldsOf(form)).@"struct".field_names, 0..) |name, i| {
            if (@field(fields, name) != null) touched.set(i);
        }
    }

    /// The fields of `form` are as the core set them: none is touched.
    pub fn untouch(app: *App, comptime form: M.Form) void {
        app.touched.set(form, .empty);
    }

    /// A submit of `form` was refused because it is not valid: every field counts as touched, so
    /// every error shows, until the form closes or the core sets it
    /// (docs/adr/0126-every-error-of-a-form-shows-after-a-submit-it-refused.md).
    pub fn onRefused(app: *App, comptime form: M.Form, _: M.WindowRef) void {
        app.touchAll(form);
    }

    /// Every field of `form` counts as touched.
    fn touchAll(app: *App, form: M.Form) void {
        app.touched.set(form, .full);
    }

    /// The values of `form` as the model holds them, checked against the
    /// model as it is now. The runtime asks for the form of the top view,
    /// which is open. A field that is empty and untouched is quiet: it says
    /// nothing yet, and the form is still not valid.
    pub fn validate(app: *const App, a: Allocator, comptime form: M.Form, _: M.WindowRef) Rt.Checked(form) {
        const values = app.forms.get(form) orelse uim.FormStore(M).initial(form);
        var checked = forms.validate(a, form, app.facts(), values);
        forms.quietUntouched(form, &checked, app.touched.get(form));
        return checked;
    }

    /// The form a call of `op` submits: the one its action submitted, `submitted`, or the one a
    /// confirmation in between leaves under it. Null for a call that submits none.
    fn submits(comptime op: M.Operation, submitted: ?M.Form) ?M.Form {
        return submitted orelse switch (op) {
            // A commit confirmed in a dialog is still made from the commit message,
            // and a rebase confirmed in one onto the base its dialog holds.
            .@"Op.Commit", .@"Op.AmendCommit" => .CommitMessageForm,
            .@"Op.Rebase", .@"Op.StashAndRebase" => .RebaseDialog,
            else => null,
        };
    }

    /// Checks the form the call of `op` submits again, as the request is
    /// built (ADR 0005). The error to fail with, if it is not valid.
    fn recheck(app: *const App, a: Allocator, comptime op: M.Operation, submitted: ?M.Form) ?OpError {
        const form = submits(op, submitted) orelse return null;
        switch (form) {
            inline else => |f| {
                const values = app.forms.get(f) orelse return null;
                const checked = forms.validate(a, f, app.facts(), values);
                if (checked.valid()) return null;
                return .{ .name = .@"Form.Invalid", .cause = forms.errorText(a, checked.errors) };
            },
        }
    }

    pub fn onOpen(app: *App, comptime view: M.View, _: M.WindowRef, params: M.ViewParamsOf(view)) void {
        // The commit message outlives its view: it opens with the app core.
        if (comptime M.formOf(view)) |form| if (form != .CommitMessageForm) {
            app.forms.openFor(view, params);
            app.untouch(form);
        };
        // A confirmation opens with its box "Do not show this message again" clear.
        if (comptime M.ViewModelOf(view) == t.ConfirmModel) app.dont_show_again = false;
        switch (view) {
            // What the model knows: the identity from git's config, loaded at start.
            .WelcomeConfigureGit => if (app.identity.get()) |identity| {
                app.forms.edit(.WelcomeConfigureGit, .{ .name = identity.name, .email = identity.email });
            },
            // The settings the core keeps, and the identity (ADR 0119).
            .AppSettingsDialog => {
                var fields: t.AppSettingsFields = .{
                    .editor = forms.choiceOf(app.settings.editor),
                    .terminal = forms.choiceOf(app.settings.terminal),
                    .branchSwitchBehavior = app.settings.branchSwitchBehavior,
                };
                if (app.identity.get()) |identity| {
                    fields.name = identity.name;
                    fields.email = identity.email;
                }
                inline for (@typeInfo(t.StatePrompts).@"struct".field_names) |name| {
                    @field(fields, name) = @field(app.settings.prompts, name);
                }
                app.forms.edit(.AppSettingsDialog, fields);
            },
            // What the repository has, as it was read just before (ADR 0121).
            .RepositorySettingsDialog => if (app.repository_settings.get()) |read| {
                const local = read.identity;
                app.forms.edit(.RepositorySettingsDialog, .{
                    .remoteUrl = read.remoteUrl orelse "",
                    .ignored = read.ignored,
                    .gitConfig = if (local != null) .local else .global,
                    .name = if (local) |who| who.name else if (app.identity.get()) |who| who.name else "",
                    .email = if (local) |who| who.email else if (app.identity.get()) |who| who.email else "",
                });
            },
            // The alias the repository open has; else the field stays empty
            // (docs/adr/0172-the-repository-menu-gives-the-open-repository-its-alias.md).
            .CreateAliasDialog => if (app.current.get()) |repository| {
                app.forms.edit(.CreateAliasDialog, .{ .alias = app.aliasOf(repository) });
            },
            .BranchContextMenu => app.menu_branch.set(app.gpa, params.branch),
            .RemoteBranchContextMenu => app.menu_remote_branch.set(app.gpa, params),
            else => {},
        }
    }

    pub fn onClose(app: *App, comptime view: M.View, _: M.WindowRef, params: M.ViewParamsOf(view)) void {
        if (comptime M.formOf(view)) |form| {
            if (form != .CommitMessageForm) {
                app.forms.close(form);
                app.untouch(form);
            }
        }
        switch (view) {
            .BranchContextMenu => app.menu_branch.clear(),
            .RemoteBranchContextMenu => app.menu_remote_branch.clear(),
            // The checkout it asked about is over, or was cancelled.
            .SwitchBranchDialog => app.created_branch.clear(),
            // A reorder by the keyboard it asked about runs, or was cancelled: the move ends
            // (docs/adr/0210-a-rebase-over-changes-offers-to-stash-them-first.md).
            .StashBeforeRebaseDialog => if (params.stashFor == .reorder and params.dropTarget == null) app.endMove(),
            else => {},
        }
    }

    // ---- hooks: a call's request, and what it acts on ----

    /// The request of a call, made from the model, which stays as it is: what a
    /// call changes when it starts, its first step changes (ADR 0079).
    pub fn prepare(app: *const App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) Rt.Prepared(op) {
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
    pub fn subject(app: *const App, a: Allocator, comptime op: M.Operation, call: Rt.Call(op)) t.Subject {
        const named: ?[]const u8 = switch (op) {
            .@"Op.LoadAppState", .@"Op.CompleteWelcome", .@"Op.SaveAppSettings" => return .{ .globalConfig = true },
            .@"Op.SwitchRepository", .@"Op.RemoveRepository" => call.request.?.repository,
            .@"Op.SwitchWorktree" => call.request.?.worktree orelse call.request.?.repository,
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
    pub fn dropped(app: *const App, comptime op: M.Operation, made_for: ?t.Subject) bool {
        const about = made_for orelse return false;
        if (comptime isRepositoryOp(op)) return false;
        if (about.globalConfig) return false;
        const current = app.workTree();
        const same = if (current) |c| (if (about.repository) |f| eql(c, f) else false) else about.repository == null;
        return !same;
    }

    /// Orders the steps of a call, and folds what each brought into the
    /// model (app/steps.zig). A result that holds what its type can't rule
    /// out is refused with `Result.Invalid` (ADR 0038). What a call finds on
    /// the way it keeps in `call.kept`, which the runtime frees when the call ends.
    pub fn step(
        app: *App,
        _: Allocator,
        comptime op: M.Operation,
        call: Rt.StepCall(op),
        last: ?M.Last(op),
    ) M.Next(op) {
        const asked = steps.next(app, op, call, last);
        if (asked == .done) {
            if (!app.dropped(op, call.subject)) {
                // It worked this time.
                if (app.notice.get()) |failure| if (failure.op == op) app.notice.clear();
                if (op == .@"Op.Fetch") app.fetch_failed.clear();
                steps.finished(app, op, call);
            }
        } else if (asked == .fail) {
            app.failed(op, call.read(), asked.fail);
        }
        // What the step changed may have hidden the file selected: a status, an inclusion, the
        // filter, or a file selected that it hides (ADR 0153).
        app.dropHiddenSelection();
        return asked;
    }

    /// An error no step saw: the slot was taken (`Busy`), a newer call replaced this one, or
    /// `prepare` failed it. A form `prepare` found not valid shows every error, as one the runtime
    /// refused does; another error of `prepare` leaves the model as it is.
    pub fn applyError(app: *App, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
        switch (err.name) {
            .Busy, .Superseded => app.failed(op, call, err),
            .@"Form.Invalid" => if (submits(op, call.form)) |form| app.touchAll(form),
            else => {},
        }
    }

    /// The call of `op` failed with `err`: its subject, stack, mode and task
    /// are read. `step` hands it `call.read()`.
    fn failed(app: *App, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
        if (app.dropped(op, call.subject)) return;
        // A read whose result would be dropped ends quietly: what it was for is not wanted (ADR 0094).
        if (call.request) |request| if (!steps.wanted(app, op, request)) return;
        const from_dialog = std.mem.findScalar(M.View, call.stack, .SwitchBranchDialog) != null;
        if (comptime isCheckout(op)) if (!from_dialog) app.created_branch.clear();
        if (op == .@"Op.Fetch" and app.fetchFailedAgain(call.task, err)) return;
        // No dialog shows the failure of a concurrent call.
        if (call.mode == .concurrent and err.name != .Cancelled and err.name != .Superseded)
            app.setNotice(op, call.task, err);
    }

    /// A fetch of the working tree shown failed with `err`: whether it is one GitDesk started by
    /// itself, `task`, that fails as the last fetch of its remote did, with `Remote.Failed`, and so
    /// says nothing new. A fetch that failed otherwise ends that; one that didn't run leaves it
    /// (docs/adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md).
    fn fetchFailedAgain(app: *App, task: ?M.Task, err: OpError) bool {
        switch (err.name) {
            .@"Remote.Failed" => {},
            .Cancelled, .Busy, .Superseded => return false,
            else => {
                app.fetch_failed.clear();
                return false;
            },
        }
        const now: FetchedRemote = .{ .work_tree = app.workTree() orelse "", .remote = app.st().remoteName };
        const again = if (app.fetch_failed.get()) |last| last.eql(now) else false;
        app.fetch_failed.set(app.gpa, now);
        return again and task == .AutoFetch;
    }

    fn setNotice(app: *App, op: M.Operation, task: ?M.Task, err: OpError) void {
        const text = texts.notice(app.gpa, op, err.cause);
        defer app.gpa.free(text);
        app.notice.set(app.gpa, .{ .op = op, .task = task, .err = err, .text = text });
    }

    /// The status after a command couldn't be read, as `cause` says: the status shown is from
    /// before it, which a notice says until a status is taken
    /// (docs/adr/0137-a-status-read-that-fails-after-a-command-is-read-again-and-then-said.md).
    pub fn statusNotRead(app: *App, cause: []const u8) void {
        app.status_unread = true;
        app.setNotice(.@"Op.RefreshStatus", null, .{ .name = .@"Git.Failed", .cause = cause });
    }

    pub fn onExternal(
        app: *App,
        comptime kind: M.NotificationKind,
        _: ?M.WindowRef,
        data: M.NotificationOf(kind),
    ) void {
        switch (kind) {
            .status => if (check.problem(data) == null) {
                app.takeStatus(data);
                app.dropHiddenSelection();
            },
            // A minute passed: the model keeps the time it carries, and the view shown again
            // after it words its times by it
            // (docs/adr/0152-a-time-is-worded-by-how-long-ago-it-was.md).
            .minute => app.now = data.milliseconds,
        }
    }

    /// The app's settings are `settings` from now on, a copy of them.
    pub fn keepSettings(app: *App, settings: t.StateSettings) void {
        app.settings_held.set(app.gpa, settings);
        app.settings = app.settings_held.get().?;
    }

    /// The confirmation of `prompt` is shown, or not, from now on.
    pub fn setPrompt(app: *App, prompt: t.Prompt, on: bool) void {
        switch (prompt) {
            inline else => |p| @field(app.settings.prompts, @tagName(p)) = on,
        }
    }

    /// Folds a status snapshot into the model. A snapshot of a repository
    /// that is not the current one is ignored (a file watcher that reports
    /// late), and so is one older than the snapshot held (a slow request
    /// that finished after a newer one).
    pub fn takeStatus(app: *App, status: t.Status) void {
        const current = app.workTree() orelse return;
        if (!eql(status.repository orelse return, current)) return;
        if (app.status.get()) |held| {
            if (status.version < held.version) return;
            // A comparison is of the branch that was current: another one has nothing of it, nor
            // has a move of its commits (ADR 0184).
            if (!eql(held.branch, status.branch)) {
                app.clearComparison();
                app.endMove();
            }
        }
        app.status.set(app.gpa, status);
        if (app.status_unread) {
            app.status_unread = false;
            if (app.notice.get()) |failure| if (failure.op == .@"Op.RefreshStatus") app.notice.clear();
        }
        const s = app.status.get().?;
        app.changed_index.clear();
        for (s.changes) |change| app.changed_index.add(app.gpa, change.path);

        // The pages loaded so far are kept while the first page is unchanged. A page still
        // loading continues a history that is gone once it starts over (`historyLoaded`).
        const loaded = app.loadedCommits();
        const same_history = startsWith(loaded, s.commits);
        // A move of commits by the keyboard ends once the commits listed change: those loaded are
        // kept, or more come after them (ADR 0184).
        if (!same_history and !startsWith(s.commits, loaded)) app.endMove();
        if (same_history) {
            const merged = must(std.mem.concat(app.gpa, t.CommitInfo, &.{ s.commits, loaded[s.commits.len..] }));
            defer app.gpa.free(merged);
            app.history.commits.set(app.gpa, merged);
        } else app.history.commits.set(app.gpa, s.commits);
        app.history.total = s.totalCommits;

        // The branch the history shows: deleted, pruned or gone otherwise, History is selected;
        // checked out, a local one's history is HEAD's (ADR 0215).
        if (app.shownBranch()) |shown| {
            const gone = if (shown.remote) |remote|
                app.remoteBranchOf(remote, shown.branch) == null
            else
                !forms.contains(s.branches, shown.branch);
            if (gone) {
                app.showHistory();
            } else if (shown.remote == null and eql(shown.branch, s.branch)) {
                app.history.branch_commits.clear();
                app.history.branch_total = 0;
            }
        }

        // A file that is no longer changed is neither excluded nor selected.
        var still: std.ArrayList([]const u8) = .empty;
        defer still.deinit(app.gpa);
        for (app.excluded.get() orelse &.{}) |path| {
            if (app.isChanged(path)) must(still.append(app.gpa, path));
        }
        app.setExcluded(still.items);
        // Nor does it include some lines of it: a file no longer changed, or whose lines can't be
        // picked now, such as one that is conflicted, is included whole.
        var partly: std.ArrayList(lines.PartialFile) = .empty;
        defer partly.deinit(app.gpa);
        for (app.partial.get() orelse &.{}) |file| {
            if (app.linesOfFileCanBePicked(file.path)) must(partly.append(app.gpa, file));
        }
        app.partial.set(app.gpa, partly.items);
        if (app.selection.file_of == .working) if (app.selection.file.get()) |path| {
            if (!app.isChanged(path)) app.clearFileSelection();
        };
        // Nor is a file of a stash that is gone.
        if (app.selection.file_of == .stash and !s.stash) app.clearFileSelection();
    }

    pub fn clearFileSelection(app: *App) void {
        app.selection.file.clear();
        app.selection.file_of = .working;
        app.selection.diff_shown = false;
        app.selection.diff_can_expand = false;
        app.selection.diff.clear();
        app.selection.diff_read = 0;
        app.selection.asked.clear();
        app.selection.expanded = false;
        app.selection.whole_file = false;
    }

    /// No comparison is shown, and none is asked for: one that arrives is dropped.
    pub fn clearComparison(app: *App) void {
        const history = &app.history;
        history.comparing = false;
        history.compare_branch.clear();
        history.compare_asked.clear();
        history.ahead.clear();
        history.behind.clear();
    }

    /// Makes `path` the current repository, with the worktree `worktree` open in it, or its own
    /// folder for null. What the model holds of the working tree open before is forgotten.
    pub fn setCurrent(app: *App, path: ?[]const u8, worktree: ?[]const u8) void {
        const same_repository = optionalEql(app.current.get(), path);
        if (same_repository and optionalEql(app.worktree.get(), worktree)) return;
        app.current.setMaybe(app.gpa, path);
        app.worktree.setMaybe(app.gpa, worktree);
        app.status.clear();
        app.status_unread = false;
        app.changed_index.clear();
        app.clearExcluded();
        app.clearFileSelection();
        app.selection.commits.clear();
        app.selection.commit_files.clear();
        app.repository_settings.clear();
        app.history.commits.clear();
        app.history.total = 0;
        app.clearComparison();
        app.endMove();
        app.showHistory();
        app.filter.text.clear();
        app.filter.options = .empty;
        app.amending = false;
        app.can_undo_commit = false;
        app.created_branch.clear();
    }

    // ---- hooks: view models ----

    /// What a call in flight is doing, in the app's words: the `doing` of
    /// its entry in the event's `running`. `call.effect` is the effect it waits for.
    pub fn doing(app: *const App, _: Allocator, comptime op: M.Operation, call: Rt.Call(op)) []const u8 {
        return texts.doing(op, call.effect, app.st().operation);
    }

    /// Why `action` is withheld for `reason` of `condition`, in the app's words: the `why` of its
    /// entry in the event's `withheld`, the help of its disabled control
    /// (docs/adr/0178-an-action-that-is-not-offered-says-why-by-a-reason-of-its-condition.md).
    pub fn whyNot(
        app: *const App,
        a: Allocator,
        comptime condition: M.Condition,
        _: M.WindowRef,
        reason: M.ReasonOf(condition),
        _: M.Action,
    ) []const u8 {
        return switch (condition) {
            .canContinue => texts.continueWithheld(a, reason, app.st().operation, @intCast(app.st().conflicts.len)),
            // Asked only for a condition that names its reasons.
            else => comptime unreachable,
        };
    }

    /// The view model of `view`, which words its times as of `now`, the time the model has.
    pub fn viewModel(
        app: *const App,
        a: Allocator,
        comptime view: M.View,
        _: M.WindowRef,
        params: M.ViewParamsOf(view),
        running: []const Running,
    ) M.ViewModelOf(view) {
        return view_models.of(a, view, params, app, running);
    }

    /// What the rows of the diff of a file of `of` say of the next commit: whether it includes
    /// each line, and whether a click in the gutter toggles it. Only a change has them.
    pub fn marks(app: *const App, a: Allocator, of: FileOf) diffs.Marks {
        if (of != .working) return .{};
        return .{ .picks = app.shownPicks(a), .toggles = app.selectableDiff() != null };
    }

    /// The diff that is shown, if it is of a file of `of`: the view of that
    /// kind shows it with its rows. The diff of commits without a file shows
    /// their files, and no rows.
    pub fn shownDiffOf(app: *const App, of: FileOf) ?t.LoadedDiff {
        if (app.diffShownOf() != of) return null;
        return app.selection.diff.get();
    }

    /// The kind of the file whose diff is shown, which says the view that shows it; null while
    /// the diff of no file is: the diff of commits without a file shows their files.
    pub fn diffShownOf(app: *const App) ?FileOf {
        const selection = &app.selection;
        if (!selection.diff_shown or selection.file.get() == null) return null;
        return selection.file_of;
    }

    /// A range of a long list: the commits the history lists, those loaded
    /// so far or those of the comparison's tab, or the rows of the diff that
    /// is shown, in the view of its kind. The view model says how many there
    /// are. A commit's byline says how long before the model's time, `now`, it was written.
    pub fn slice(
        app: *const App,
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
            .diffLines => {
                const of: FileOf = switch (view) {
                    .ChangesView => .working,
                    .HistoryView => .commit,
                    .StashView => .stash,
                    else => return null,
                };
                if (app.shownDiffOf(of) == null) return null;
                return diffs.rows(a, app.shownHunks(), offset, limit, app.marks(a, of));
            },
        }
    }
};

// ---- what the operations are ----

/// Operations that talk to the remote: while one runs, `remoteStatus` is `busy`.
pub fn isRemoteOp(op: M.Operation) bool {
    return switch (op) {
        .@"Op.Fetch",
        .@"Op.Pull",
        .@"Op.Push",
        .@"Op.ForcePush",
        .@"Op.PublishBranch",
        .@"Op.CloneRepository",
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
        .@"Op.CreateRepository",
        .@"Op.AddLocalRepository",
        .@"Op.CloneRepository",
        .@"Op.SwitchRepository",
        .@"Op.SwitchWorktree",
        .@"Op.RemoveRepository",
        => true,
        else => false,
    };
}

/// Whether the commits `list` start with those of `start`, by their shas.
fn startsWith(list: []const t.CommitInfo, start: []const t.CommitInfo) bool {
    if (list.len < start.len) return false;
    for (start, list[0..start.len]) |first, other| if (!eql(first.sha, other.sha)) return false;
    return true;
}

/// Whether `a` and `b` are both null, or the same text.
pub fn optionalEql(a: ?[]const u8, b: ?[]const u8) bool {
    const x = a orelse return b == null;
    return eql(x, b orelse return false);
}

fn isCheckout(op: M.Operation) bool {
    return op == .@"Op.CheckoutBranch" or op == .@"Op.StashAndCheckout";
}

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// Whether the shell can, case by case, as the live state says it.
fn shellCans(can: std.EnumSet(t.ShellCan)) t.ShellCans {
    var cans: t.ShellCans = .{};
    inline for (comptime std.enums.values(t.ShellCan)) |case| @field(cans, @tagName(case)) = can.contains(case);
    return cans;
}

test "a shell that names a case can, and one that names none can't" {
    const twice: []const t.ShellCan = &.{ .notify, .notify };
    const named = App.Given.of(.{ .stateDir = "/s", .git = "/g", .gitEnvironment = .{}, .can = twice });
    const cans = shellCans(named.can);
    try std.testing.expect(cans.notify);
    try std.testing.expect(!cans.checkForUpdates and !cans.installCLI and !cans.chooseProgram);
    const none = App.Given.of(.{ .stateDir = "/s", .git = "/g", .gitEnvironment = .{} });
    try std.testing.expectEqual(0, none.can.count());
}

/// A commit of the tests, named `sha`.
pub fn testCommit(sha: []const u8) t.CommitInfo {
    return .{ .sha = sha, .summary = sha, .pushed = false, .tags = &.{} };
}

/// An app core of the tests with the repository `/r` open, and a status listing `commits` of
/// `total`.
pub fn testApp(commits: []const t.CommitInfo, total: u32) *App {
    const app = App.create(std.testing.allocator, .every);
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
}

test "a comparison cleared and another repository opened leave no commit to find" {
    const app = testApp(&.{testCommit("c1")}, 1);
    defer app.destroy();
    app.history.comparing = true;
    app.history.ahead.set(app.gpa, &.{testCommit("a1")});
    app.history.behind.set(app.gpa, &.{ testCommit("b2"), testCommit("b1") });
    try std.testing.expectEqualStrings("b1", app.commitOf("b1").?.sha);
    try std.testing.expect(app.commitListsAgree());
    app.clearComparison();
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(null, app.commitOf("a1"));
    try std.testing.expectEqual(null, app.commitOf("b1"));
    try std.testing.expectEqualStrings("c1", app.commitOf("c1").?.sha);
    app.setCurrent("/other", null);
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(null, app.commitOf("c1"));
    try std.testing.expectEqual(null, app.commitIndex("c1"));
}

/// The answer of the projection `p` for `argument` in GitDesk's one window.
fn projectIn(
    app: *const App,
    a: Allocator,
    comptime p: M.Projection,
    argument: M.ArgumentOf(p),
    running: []const Running,
) M.AnswerOf(p) {
    const window: M.WindowRef = .{ .id = uim.runtime.main_window, .window = .{ .main = {} } };
    return app.project(a, p, window, argument, running);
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
}

test {
    _ = check;
    _ = forms;
    _ = diffs;
    _ = @import("app/held.zig");
    _ = @import("app/path_index.zig");
    _ = @import("app/commit_list.zig");
    _ = steps;
    _ = @import("app/templates.zig");
    _ = @import("app/texts.zig");
    _ = @import("app_types_test.zig");
}
