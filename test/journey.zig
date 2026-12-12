//! Drives GitDesk's app core through `uim.Runtime(M)` with no host: a test
//! sends an action, checks each effect its call asks for, resolves it with a
//! prepared result, and checks the view, the view model and the state. The
//! test is the shell and the executors.
//!
//! A counter of the simulator's listens to each journey's runtime (`S.Counter`), and counts the
//! points of the machine the journey reaches: where `gathered` is set, a journey adds them to it
//! as it ends, which the coverage test of the exploration holds beside what the exploration
//! reached (test/simulation_test.zig).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
pub const App = gitdesk_app.App;
pub const Window = gitdesk_app.Window;
pub const M = gitdesk_app.M;
pub const t = gitdesk_app.t;
pub const Rt = gitdesk_app.Rt;
pub const S = uim.sim.Simulation(M);
const must = uim.must;
const invariants = @import("gitdesk_invariants.zig");

/// The points the journeys that ended reached, where a test gathers them: null for none.
pub var gathered: ?*S.PointSet = null;

/// A window of a repository, as a hook of a window's model is handed it: the model reads nothing
/// of it.
pub const window_ref: M.WindowRef = .{ .id = 1, .window = .{ .Repository = .{} } };

/// The live state as a journey reads it: the app's, and that of the window the journey follows.
pub const State = struct {
    app: t.App,
    settings: t.StateSettings,
    window: t.WindowState,
    repo: t.Repo,
    selection: t.Selection,
    history: t.History,
    filter: t.Filter,
};

/// The repository the journeys start in.
pub const demo = "/r/demo";

/// The conflict of a status where both sides modified `app.js`.
pub const app_js_conflicted: []const t.Conflict = &.{.{ .path = "app.js", .head = .modified, .incoming = .modified }};

/// The files of a stash or of commits that modify `app.js`.
pub const app_js_modified: []const t.ChangedFile = &.{.{ .path = "app.js", .kind = .modified }};

/// When the shell of a journey started the core, in UTC, in milliseconds since 1970-01-01 00:00
/// UTC: 2026-12-01 00:00, two weeks after the commits of the journeys, whose times it words by
/// their dates until a minute passes.
pub const started: i64 = 1796083200 * std.time.ms_per_s;

/// The git the journeys run, and a version of it new enough.
pub const git_program = "/usr/bin/git";
pub const new_git: t.Version = .{ .major = 2, .minor = 54, .patch = 0 };

/// The diff the changes view shows with its rows: the case `lines` of its diff area.
pub fn linesOf(model: t.ChangesModel) !t.DiffView {
    return switch (model.diff) {
        .lines => |diff| diff,
        else => error.TestExpectedLines,
    };
}

pub const Options = struct {
    /// The version of `git_program`.
    git: t.Version = new_git,
    welcome_completed: bool = true,
    /// Start without a repository.
    blank: bool = false,
    /// The status of `demo`; `Journey.status(.{})` if null.
    status: ?t.Status = null,
    /// The issues `demo` keeps, which its window reads after its status.
    issues: t.Issues = .{},
    /// The settings the saved state holds.
    settings: t.StateSettings = .{},
    /// How the saved state says diffs are shown.
    diff: t.DiffSettings = .{ .layout = .unified, .hideWhitespace = false },
    /// How the saved state says the history lists its commits.
    history: t.HistoryOptions = .{},
    aliases: []const t.RepositoryAlias = &.{},
    /// The repositories the saved state keeps, `demo` among them; `demo` alone if null.
    repositories: ?[]const []const u8 = null,
    /// The repositories the saved state says have another of their worktrees open.
    worktrees: []const t.RepositoryWorktree = &.{},
    /// The tags the saved state says wait for a push.
    tags_to_push: []const t.RepositoryTags = &.{},
    /// The branches the saved state says are pinned.
    pinned_branches: []const t.RepositoryBranches = &.{},
    /// The groups of the repositories the saved state keeps.
    repository_groups: []const t.RepositoryGroup = &.{},
    /// The branch a new repository starts on that git's global config names, if any.
    new_repository_branch: ?[]const u8 = null,
    /// What the app core is created with: a shell that can do every case, unless a journey of what
    /// a shell can do says otherwise (ADR 0175).
    given: App.Given = .every(started),
};

/// A status snapshot without its version: `demo` with two changed files and two pushed commits.
pub const Over = struct {
    repository: ?[]const u8 = demo,
    tip: t.Tip = .branch,
    branch: []const u8 = "main",
    defaultBranch: []const u8 = "main",
    branches: []const []const u8 = &.{ "main", "feature-x" },
    published: []const []const u8 = &.{ "main", "feature-x" },
    remote: bool = true,
    remoteName: ?[]const u8 = "origin",
    ahead: u32 = 0,
    behind: u32 = 0,
    unpushedTags: u32 = 0,
    goneTags: []const []const u8 = &.{},
    gonePinned: []const []const u8 = &.{},
    branchTips: []const t.BranchTip = &.{},
    lastFetched: ?i64 = null,
    pullRebases: bool = false,
    changes: []const t.Change = &.{
        .{ .path = "app.js", .kind = .modified },
        .{ .path = "notes.txt", .kind = .untracked },
    },
    stash: bool = false,
    stashFiles: []const t.ChangedFile = &.{},
    operation: ?t.Operation = null,
    editing: bool = false,
    patchNotApplied: bool = false,
    patch: ?[]const u8 = null,
    rebasedBranch: ?[]const u8 = null,
    mergedBranch: ?[]const u8 = null,
    conflicts: []const t.Conflict = &.{},
    resolved: []const []const u8 = &.{},
    commits: []const t.CommitInfo = &.{
        .{ .sha = "b2", .summary = "Add app.js", .pushed = true, .tags = &.{} },
        .{ .sha = "a1", .summary = "Initial commit", .pushed = true, .tags = &.{} },
    },
    order: t.CommitOrder = .date,
    totalCommits: u32 = 2,
    worktrees: []const t.WorktreeInfo = &.{},
    submodules: []const t.SubmoduleInfo = &.{},
    /// origin's branches, each tracked by the local branch of its name, `main` its HEAD's.
    remoteBranches: []const t.RemoteBranchInfo = &.{
        .{ .remote = "origin", .branch = "feature-x", .trackedBy = "feature-x" },
        .{ .remote = "origin", .branch = "main", .head = true, .trackedBy = "main" },
    },
    /// origin, which `feature-x` and `main` track.
    remotes: []const t.RemoteInfo = &.{.{
        .name = "origin",
        .url = "https://example.com/ada/demo.git",
        .trackedBy = &.{ "feature-x", "main" },
    }},
    branchCounts: []const t.BranchCount = &.{},
    commitTemplate: ?[]const u8 = null,
    lfsPatterns: []const []const u8 = &.{},
    gitFlow: ?t.GitFlow = null,
};

/// An effect a call asked for.
pub const Asked = struct {
    id: u64,
    op: M.Operation,
    effect: M.Effect,
};

pub const Journey = struct {
    gpa: Allocator,
    arena: std.heap.ArenaAllocator,
    /// The app core, of every window.
    core: *App,
    /// The model of the window the journey follows (`window`), or of no window.
    app: *Window,
    rt: *Rt,
    /// The window the journey follows: the one in front, as a person sees it; null with none.
    window: ?u64 = null,
    /// What the last message led to, as the event of the window in front reads it, the shape of
    /// the event of a machine of one window (`Rt.One`).
    ev: Rt.One.Event = .waiting,
    /// The last event shown, whole: every window.
    last: ?*const Rt.Shown = null,
    /// The effects asked for since `expectSteps` read them last.
    asked: std.ArrayList(Asked) = .empty,
    /// The step of the last effect each call asked for, by the id of the call: what an executor
    /// reports under.
    handed: std.AutoHashMapUnmanaged(u64, u32) = .empty,
    /// Counts the status snapshots, as an executor does.
    version: u64 = 0,
    /// Counts the points the journey reaches.
    counter: S.Counter,
    /// The rows of the diff each window showed last, by the window's id (`checkRows`).
    rows_shown: std.AutoHashMapUnmanaged(u64, RowsShown) = .empty,
    /// The commits of the history each window showed last, by the window's id (`checkLists`).
    commits_shown: std.AutoHashMapUnmanaged(u64, CommitsShown) = .empty,
    /// The sidebar each window showed last, by the window's id (`checkLists`).
    sidebars_shown: std.AutoHashMapUnmanaged(u64, SidebarShown) = .empty,
    /// Set by a journey that shows `Internal` or `Result.Invalid` on purpose: else an event that
    /// shows one, as the error of a window or in its notice, ends the journey (`checkShown`).
    expects_internal: bool = false,

    /// The rows of both lists of the diff a window showed, in a view, and their `rowsKey`.
    const RowsShown = struct {
        arena: std.heap.ArenaAllocator,
        view: M.View,
        key: u64,
        lines: []const M.Item,
        pairs: []const M.Item,
        words: []const M.Item,
    };

    /// The rows of the list `commits` a window's history showed, every one loaded, and their
    /// `rowsKey`.
    const CommitsShown = struct {
        arena: std.heap.ArenaAllocator,
        key: u64,
        items: []const M.Item,
    };

    /// The sidebar a window showed, with its `rowsKey`.
    const SidebarShown = struct {
        arena: std.heap.ArenaAllocator,
        sidebar: t.Sidebar,
    };

    /// A session that has loaded its state: in `ChangesView` of `demo`, unless `options` say otherwise.
    pub fn start(options: Options) !*Journey {
        const j = try beginWith(options.given);
        errdefer j.destroy();
        try j.load(options);
        j.asked.clearRetainingCapacity();
        return j;
    }

    /// A session whose first call, which loads the app's state, asks for its first step.
    pub fn begin() !*Journey {
        return beginWith(.every(started));
    }

    fn beginWith(given: App.Given) !*Journey {
        const gpa = std.testing.allocator;
        const j = try gpa.create(Journey);
        const core = App.create(gpa, given);
        j.* = .{
            .gpa = gpa,
            .arena = .init(gpa),
            .core = core,
            .app = core.none,
            .rt = undefined,
            .counter = .init(gpa),
        };
        j.rt = Rt.create(gpa, .of(j.core));
        j.counter.listen(j.rt);
        j.ev = j.eventOf(j.rt.start());
        j.collect();
        return j;
    }

    /// `ev` as the window in front reads it, which the journey follows from now on.
    pub fn eventOf(j: *Journey, ev: Rt.Event) Rt.One.Event {
        return switch (ev) {
            .rejected => |r| .{ .rejected = r },
            .finished => .finished,
            .failed => |f| .{ .failed = f },
            .shown => |s| {
                j.last = s;
                j.checkShown(s);
                j.checkRows(s);
                j.checkLists(s);
                var front: ?*const Rt.OpenWindow = null;
                for (s.windows) |*w| {
                    if (front == null or w.front > front.?.front) front = w;
                }
                const w = front orelse {
                    j.window = null;
                    j.app = j.core.none;
                    return .waiting;
                };
                j.window = w.id;
                j.app = j.core.ofId(w.id);
                if (w.stack.len == 0) return .waiting;
                const out = must(j.arena.allocator().create(Rt.One.Shown));
                const on_top = w.top().?;
                out.* = .{
                    .stack = w.stack,
                    .@"error" = w.@"error",
                    .form = on_top.form,
                    .actions = w.actions,
                    .withheld = on_top.withheld,
                    .running = s.running,
                    .revision = w.revision,
                    .quit = s.quit,
                    .withdrawn = s.withdrawn,
                };
                return .{ .shown = out };
            },
        };
    }

    /// Holds every window that shows a view to GitDesk's invariants (test/gitdesk_invariants.zig),
    /// after every event of a journey, as the simulation does; and, unless the journey expects one
    /// (`expects_internal`), to showing no `Internal` and no `Result.Invalid`, as the error of the
    /// window or in its notice: each is a fault of the app core, or of the journey's answers.
    fn checkShown(j: *Journey, s: *const Rt.Shown) void {
        var arena: std.heap.ArenaAllocator = .init(j.gpa);
        defer arena.deinit();
        var problems: uim.sim.Problems = .{ .arena = arena.allocator() };
        for (s.windows) |*w| {
            const top_view = w.top() orelse continue;
            const window_state: t.WindowState = switch (j.rt.stateOfWindow(w.id).*) {
                inline else => |of_kind| of_kind,
            };
            must(invariants.check(window_state, top_view.view, w.closing or s.quit != .none, &problems));
            if (j.expects_internal) continue;
            if (w.@"error") |err| if (isFault(err.name))
                must(problems.add("{t} is shown: {s}", .{ err.name, err.cause }));
            const model = j.core.windows.get(w.id) orelse continue;
            const failure = model.notice.get() orelse continue;
            if (isFault(failure.err.name)) must(problems.add("a notice reports {t} of {t}: {s}", .{
                failure.err.name, failure.op, failure.err.cause,
            }));
        }
        if (problems.list.items.len == 0) return;
        for (problems.list.items) |problem| std.debug.print("  {s}\n", .{problem});
        std.debug.panic("the event broke what must hold after every event", .{});
    }

    /// Is `name` an error that shows a fault, of the app core or of what it was handed?
    fn isFault(name: M.Error) bool {
        return name == .Internal or name == .@"Result.Invalid";
    }

    /// Holds `DiffView.rowsKey` to what it says, after every event of a journey: where a window
    /// shows the diff of a view with the same key as the last event that showed one, in the same
    /// view, the rows of both lists, read whole as a shell reads them, are the same as then. A
    /// key that changed says nothing: the rows may be the same.
    fn checkRows(j: *Journey, s: *const Rt.Shown) void {
        for (s.windows) |*w| {
            const view, const diff = shownDiff(w) orelse continue;
            var arena: std.heap.ArenaAllocator = .init(j.gpa);
            const a = arena.allocator();
            const all = std.math.maxInt(u32);
            const lines = uim.typed.clone(a, j.rt.slice(a, w.id, .diffLines, 0, all, w.revision) orelse &.{});
            const pairs = uim.typed.clone(a, j.rt.slice(a, w.id, .diffPairs, 0, all, w.revision) orelse &.{});
            const words = uim.typed.clone(a, j.rt.slice(a, w.id, .diffWords, 0, all, w.revision) orelse &.{});
            // The arena moves into what is kept once nothing more is made in it.
            const next: RowsShown = .{
                .arena = arena,
                .view = view,
                .key = diff.rowsKey,
                .lines = lines,
                .pairs = pairs,
                .words = words,
            };
            const entry = must(j.rows_shown.getOrPut(j.gpa, w.id));
            if (entry.found_existing) {
                const before = entry.value_ptr;
                if (before.view == view and before.key == diff.rowsKey) {
                    if (!uim.typed.eql(before.lines, next.lines) or !uim.typed.eql(before.pairs, next.pairs) or
                        !uim.typed.eql(before.words, next.words))
                    {
                        std.debug.panic("the rows of the diff of {t} changed, and its rowsKey did not", .{view});
                    }
                }
                before.arena.deinit();
            }
            entry.value_ptr.* = next;
        }
    }

    /// Holds `CommitList.rowsKey` and `Sidebar.rowsKey` to what they say, after every event of a
    /// journey: where a window's history lists commits with the same key as the last event that
    /// listed some, every row loaded, read whole as a shell reads them, is the same as then; and
    /// where its sidebar has the same key as the last one it showed, so is every row of it but
    /// which area is selected. A key that changed says nothing: the rows may be the same.
    fn checkLists(j: *Journey, s: *const Rt.Shown) void {
        for (s.windows) |*w| {
            const history = mainModel(w, t.HistoryModel);
            if (history) |model| if (model.commits) |list| {
                var arena: std.heap.ArenaAllocator = .init(j.gpa);
                const a = arena.allocator();
                const read = j.rt.slice(a, w.id, .commits, 0, std.math.maxInt(u32), w.revision) orelse &.{};
                const items = uim.typed.clone(a, read);
                // The arena moves into what is kept once nothing more is made in it.
                const next: CommitsShown = .{ .arena = arena, .key = list.rowsKey, .items = items };
                const entry = must(j.commits_shown.getOrPut(j.gpa, w.id));
                if (entry.found_existing) {
                    const before = entry.value_ptr;
                    if (before.key == list.rowsKey and !uim.typed.eql(before.items, next.items)) {
                        std.debug.panic("the commits of the history changed, and their rowsKey did not", .{});
                    }
                    before.arena.deinit();
                }
                entry.value_ptr.* = next;
            };
            const sidebar = if (mainModel(w, t.ChangesModel)) |model|
                model.chrome.sidebar
            else if (history) |model|
                model.chrome.sidebar
            else if (mainModel(w, t.StashModel)) |model|
                model.chrome.sidebar
            else
                continue;
            var arena: std.heap.ArenaAllocator = .init(j.gpa);
            const copy = uim.typed.clone(arena.allocator(), sidebar);
            const next: SidebarShown = .{ .arena = arena, .sidebar = copy };
            const entry = must(j.sidebars_shown.getOrPut(j.gpa, w.id));
            if (entry.found_existing) {
                const before = entry.value_ptr;
                if (before.sidebar.rowsKey == sidebar.rowsKey and !sameRows(before.sidebar, sidebar)) {
                    std.debug.panic("the rows of the sidebar changed, and its rowsKey did not", .{});
                }
                before.arena.deinit();
            }
            entry.value_ptr.* = next;
        }
    }

    /// Whether the sidebars `x` and `y` have the same rows, whichever area each selects.
    fn sameRows(x: t.Sidebar, y: t.Sidebar) bool {
        if (x.areas.len != y.areas.len) return false;
        for (x.areas, y.areas) |p, q| if (p.area != q.area or !uim.typed.eql(p.badge, q.badge)) return false;
        return uim.typed.eql(x.repository, y.repository) and uim.typed.eql(x.branches, y.branches) and
            uim.typed.eql(x.remoteBranches, y.remoteBranches) and uim.typed.eql(x.worktrees, y.worktrees);
    }

    /// The model of the type `Model` of the view of `w` nearest its bottom that has one.
    fn mainModel(w: *const Rt.OpenWindow, comptime Model: type) ?Model {
        for (w.stack) |*open| switch (open.view_model) {
            inline else => |model| if (comptime @TypeOf(model) == Model) return model,
        };
        return null;
    }

    /// The view of `w` nearest its top that shows the rows of a diff, and the diff.
    fn shownDiff(w: *const Rt.OpenWindow) ?struct { M.View, t.DiffView } {
        var i = w.stack.len;
        while (i > 0) {
            i -= 1;
            const open = &w.stack[i];
            switch (open.view_model) {
                inline else => |model| {
                    const Model = @TypeOf(model);
                    if (comptime @typeInfo(Model) == .@"struct" and @hasField(Model, "diff") and
                        @FieldType(Model, "diff") == t.DiffArea)
                    {
                        switch (model.diff) {
                            .lines => |diff| return .{ open.view, diff },
                            else => return null,
                        }
                    }
                },
            }
        }
        return null;
    }

    /// The windows the last event shown lists, in the order they opened.
    pub fn windows(j: *const Journey) []const Rt.OpenWindow {
        return (j.last orelse return &.{}).windows;
    }

    /// Ends the journey: the points it reached go to `gathered`, where it is set.
    pub fn destroy(j: *Journey) void {
        if (gathered) |set| set.add(&j.counter.reached);
        j.rt.destroy();
        j.counter.deinit();
        j.core.destroy();
        j.asked.deinit(j.gpa);
        j.handed.deinit(j.gpa);
        var kept = j.rows_shown.valueIterator();
        while (kept.next()) |rows| rows.arena.deinit();
        j.rows_shown.deinit(j.gpa);
        var commits = j.commits_shown.valueIterator();
        while (commits.next()) |kept_commits| kept_commits.arena.deinit();
        j.commits_shown.deinit(j.gpa);
        var sidebars = j.sidebars_shown.valueIterator();
        while (sidebars.next()) |kept_sidebar| kept_sidebar.arena.deinit();
        j.sidebars_shown.deinit(j.gpa);
        j.arena.deinit();
        j.gpa.destroy(j);
    }

    /// The steps of Op.LoadAppState, answered as the executors do with the state `options` say.
    pub fn load(j: *Journey, options: Options) !void {
        try j.gitFound(options.git);
        try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = j.saved(options) });
        const identity: t.Identity = .{ .name = "Ada", .email = "ada@example.com" };
        try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{
            .identity = identity,
            .defaultBranch = options.new_repository_branch,
        } });
        // The window a quit saved opens, and reads its repository, then its issues.
        if (!options.blank) {
            try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = options.status orelse j.status(.{}) });
            try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = options.issues });
        }
    }

    /// The first step of Op.LoadAppState, git's version, answered as `version` of `git_program`.
    pub fn gitFound(j: *Journey, version: t.Version) !void {
        try j.answer(.@"Op.LoadAppState", .{ .@"Git.Version" = .{ .program = git_program, .version = version } });
    }

    /// What `State.Read` reads at start.
    pub fn saved(_: *Journey, options: Options) t.SavedState {
        return .{
            .welcomeCompleted = options.welcome_completed,
            .repositories = if (options.blank) &.{} else options.repositories orelse &.{demo},
            .windows = if (options.blank) &.{} else &.{demo},
            .aliases = options.aliases,
            .diff = options.diff,
            .history = options.history,
            .worktrees = options.worktrees,
            .settings = options.settings,
            .tagsToPush = options.tags_to_push,
            .pinnedBranches = options.pinned_branches,
            .repositoryGroups = options.repository_groups,
        };
    }

    /// A fresh status snapshot, newer than every one before it: that of
    /// `demo` as the journeys start in it, with the fields `over` names. A field of the status
    /// that `Over` doesn't name has its default, and one without a default fails to compile.
    pub fn status(j: *Journey, over: Over) t.Status {
        comptime for (@typeInfo(Over).@"struct".field_names) |name| {
            if (!@hasField(t.Status, name)) @compileError("Journey.Over." ++ name ++ " is no field of t.Status");
        };
        j.version += 1;
        var s: t.Status = undefined;
        const fields = @typeInfo(t.Status).@"struct";
        inline for (fields.field_names, fields.field_types, fields.field_attrs) |name, T, attrs| {
            @field(s, name) = if (comptime std.mem.eql(u8, name, "version"))
                j.version
            else if (@hasField(Over, name))
                @field(over, name)
            else if (comptime attrs.defaultValue(T)) |default|
                default
            else
                @compileError("t.Status." ++ name ++ " has no default: Journey.Over names it");
        }
        return s;
    }

    // ---- messages ----

    /// Sends `action` with the payload of its type, `{}` for none.
    pub fn send(j: *Journey, comptime action: M.Action, payload: M.PayloadOf(action)) void {
        j.ev = j.eventOf(j.rt.send(j.window, action, payload, null));
        j.collect();
    }

    /// Sends `action` for the view stack of `revision`, as a shell that acted on it.
    pub fn sendAt(j: *Journey, comptime action: M.Action, payload: M.PayloadOf(action), revision: u64) void {
        j.ev = j.eventOf(j.rt.send(j.window, action, payload, revision));
        j.collect();
    }

    /// Sends `action` in the window `window`, or to the app with none, as a shell of several
    /// windows does.
    pub fn sendIn(j: *Journey, window: ?u64, comptime action: M.Action, payload: M.PayloadOf(action)) void {
        j.ev = j.eventOf(j.rt.send(window, action, payload, null));
        j.collect();
    }

    /// A range of `list`, as a shell reads one (`Runtime.slice`).
    pub fn slice(
        j: *Journey,
        arena: Allocator,
        list: M.List,
        offset: usize,
        limit: usize,
        revision: ?u64,
    ) ?[]const M.Item {
        return j.rt.slice(arena, j.window orelse return null, list, offset, limit, revision);
    }

    pub fn edit(j: *Journey, fields: M.Fields) void {
        j.ev = j.eventOf(j.rt.edit(j.window.?, fields, null));
        j.collect();
    }

    /// An issue's text as a shell that edits its Markdown as plain text reports it: one opaque
    /// block of `text`, or no block where it is empty
    /// (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
    pub fn plain(j: *Journey, text: []const u8) t.Document {
        if (text.len == 0) return .{};
        const a = j.arena.allocator();
        const runs = must(a.dupe(t.Run, &.{.{ .text = must(a.dupe(u8, text)) }}));
        return .{ .blocks = must(a.dupe(t.Block, &.{.{ .kind = .@"opaque", .runs = runs }})) };
    }

    /// Picks a branch in the merge or the rebase dialog: the edit of its field, and the read of
    /// what a merge of it would do that the edit starts, where it starts one, which git can't
    /// say, so that the dialog words what the counts say (`Op.PreviewMerge`, ADR 0298). The read
    /// is left out of the steps `expectSteps` reads.
    pub fn pick(j: *Journey, fields: M.Fields) !void {
        j.edit(fields);
        for ((try j.shown()).running) |r| if (r.op == .@"Op.PreviewMerge") {
            try j.answer(.@"Op.PreviewMerge", .{ .@"Git.MergeTree" = .unknown });
            break;
        };
        var i: usize = 0;
        while (i < j.asked.items.len) {
            if (j.asked.items[i].op == .@"Op.PreviewMerge") _ = j.asked.orderedRemove(i) else i += 1;
        }
    }

    /// Opens the app's settings, which read the diff and merge tools installed and the programs the
    /// shell finds first: none, and `programs` (docs/adr/index.md#0207).
    pub fn openSettings(j: *Journey, programs: t.Programs) !void {
        try j.openSettingsWith(.{}, programs);
    }

    /// Opens the app's settings, which find no key that signs, the diff and merge tools `tools` and
    /// the programs `programs` (docs/decisions.md).
    pub fn openSettingsWith(j: *Journey, tools: t.CompareTools, programs: t.Programs) !void {
        try j.openSettingsKeys(.{}, tools, programs);
    }

    /// Opens the app's settings, which find the keys that sign `keys`, the diff and merge tools
    /// `tools` and the programs `programs` (docs/decisions.md).
    pub fn openSettingsKeys(j: *Journey, keys: t.SigningKeys, tools: t.CompareTools, programs: t.Programs) !void {
        j.send(.@"app.settings.open", {});
        try j.listPrograms(keys, tools, programs);
    }

    /// The settings that open find the keys that sign `keys`, the diff and merge tools `tools` and
    /// the programs `programs`.
    pub fn listPrograms(j: *Journey, keys: t.SigningKeys, tools: t.CompareTools, programs: t.Programs) !void {
        try j.answer(.@"Op.ListPrograms", .{ .@"Git.SigningKeys" = keys });
        try j.answer(.@"Op.ListPrograms", .{ .@"Git.CompareTools" = tools });
        try j.answer(.@"Op.ListPrograms", .{ .@"External.Programs" = programs });
    }

    /// The repository settings that opened read the keys that sign, none, and then what the
    /// repository has, `read`.
    pub fn loadRepositorySettings(j: *Journey, read: t.RepositorySettings) !void {
        try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.SigningKeys" = .{} });
        try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = read });
    }

    pub fn notify(j: *Journey, notification: M.Notification) void {
        j.ev = j.eventOf(j.rt.notify(notification));
        j.collect();
    }

    /// The run of the source that starts `task` starts it, as its runner does: an interval that
    /// is due, or the watcher of a working tree that changed. `error.SourceOff` while no run of
    /// the source is on.
    pub fn startTask(j: *Journey, task: M.Task) !void {
        const on = j.runOf(M.sourceOfTask(task).?) orelse return error.SourceOff;
        j.postTaskOn(on.id, task);
    }

    /// The run `run_id` starts `task`, whether it is on or not.
    pub fn postTaskOn(j: *Journey, run_id: u64, task: M.Task) void {
        j.ev = j.eventOf(j.rt.postTask(run_id, task));
        j.collect();
    }

    /// The run of the source that posts `notification` posts it, as its runner does.
    /// `error.SourceOff` while no run of the source is on.
    pub fn post(j: *Journey, notification: M.Notification) !void {
        const on = j.runOf(M.sourceOfKind(std.meta.activeTag(notification)).?) orelse return error.SourceOff;
        j.ev = j.eventOf(j.rt.post(on.id, notification));
        j.collect();
    }

    /// The run of `source` that is on, if one is.
    pub fn runOf(j: *Journey, source: M.Source) ?Rt.Run {
        const runs = j.rt.runsOn(j.gpa);
        defer j.gpa.free(runs);
        for (runs) |on| if (on.source == source) return on;
        return null;
    }

    /// An executor reports progress for the last effect the call `id` asked for, under its step.
    pub fn progress(j: *Journey, id: u64, data: M.Progress) void {
        j.ev = j.eventOf(j.rt.progress(id, j.stepOf(id), data));
        j.collect();
    }

    /// The step of the last effect the call `id` asked for; 1 for a call that asked for none.
    pub fn stepOf(j: *const Journey, id: u64) u32 {
        return j.handed.get(id) orelse 1;
    }

    /// The user asks to cancel the call `id`.
    pub fn cancel(j: *Journey, id: u64) void {
        j.ev = j.eventOf(j.rt.cancel(id));
        j.collect();
    }

    /// Shows the top view again.
    pub fn refresh(j: *Journey) void {
        j.ev = j.eventOf(j.rt.refresh());
        j.collect();
    }

    fn collect(j: *Journey) void {
        for (j.rt.takeStarted()) |r| {
            must(j.asked.append(j.gpa, .{ .id = r.call.id, .op = r.call.op, .effect = r.waitsFor().? }));
            must(j.handed.put(j.gpa, r.call.id, r.step));
        }
        // The runs of the sources are read from the runtime, when a journey asks for one.
        _ = j.rt.takeSources();
    }

    /// Switches to the repository `path`, whose status is `snapshot`.
    pub fn switchTo(j: *Journey, path: []const u8, snapshot: t.Status) !void {
        j.send(.@"repositoryList.toggle", {});
        try j.switchToFromList(path, snapshot);
    }

    /// Picks the repository `path` from the list open, whose status is `snapshot` and which keeps
    /// no issues: it opens in the window, in place of the one it shows, and its issues are read.
    pub fn switchToFromList(j: *Journey, path: []const u8, snapshot: t.Status) !void {
        j.send(.@"repository.select", .{ .repository = path });
        try j.answer(.@"Op.SwitchRepository", .{ .@"Git.Status" = snapshot });
        try j.answer(.@"Op.SwitchRepository", .{ .@"State.Open" = {} });
        try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    }

    // ---- calls and their steps ----

    /// Whether the runtime holds a call of `op`: a test that expects none asks this, which
    /// prints nothing, rather than `idOf`, which prints why it fails.
    pub fn holds(j: *Journey, op: M.Operation) bool {
        for (j.rt.calls(j.arena.allocator())) |held| if (held.request.call.op == op) return true;
        return false;
    }

    /// The newest call of `op` the runtime holds: in flight, waiting for its
    /// subject, or replaced with an effect in flight.
    pub fn idOf(j: *Journey, op: M.Operation) !u64 {
        const calls = j.rt.calls(j.arena.allocator());
        var i = calls.len;
        while (i > 0) {
            i -= 1;
            if (calls[i].request.call.op == op) return calls[i].request.call.id;
        }
        std.debug.print("expected a call of {t}; the last event was {t}\n", .{ op, j.ev });
        if (j.ev == .rejected) std.debug.print("  {t}: {s}\n", .{ j.ev.rejected.reason, j.ev.rejected.detail });
        return error.TestExpectedCall;
    }

    /// The newest call of `op`, which must be in flight. Its `request` is
    /// the operation's, its `effect` that of the step it waits for. It is
    /// valid until the next message.
    pub fn request(j: *Journey, op: M.Operation) !*const Rt.Request {
        return j.rt.request(try j.idOf(op)) orelse error.TestCallNotInFlight;
    }

    /// The request of the effect `effect` the newest call of `op` waits for.
    pub fn step(j: *Journey, op: M.Operation, comptime effect: M.Effect) !M.RequestOf(effect) {
        const r = try j.request(op);
        const waits = r.waitsFor() orelse {
            std.debug.print("{t} waits for a call of its subject, not for {t}\n", .{ op, effect });
            return error.TestExpectedStep;
        };
        if (waits != effect) {
            std.debug.print("{t} waits for {t}, not for {t}\n", .{ op, waits, effect });
            return error.TestExpectedStep;
        }
        return @field(r.effect.?, @tagName(effect));
    }

    /// The effects asked for since the last time, in their order, are `effects`.
    pub fn expectSteps(j: *Journey, effects: []const M.Effect) !void {
        defer j.asked.clearRetainingCapacity();
        const got = try j.arena.allocator().alloc(M.Effect, j.asked.items.len);
        for (got, j.asked.items) |*e, a| e.* = a.effect;
        std.testing.expectEqualSlices(M.Effect, effects, got) catch |e| {
            for (j.asked.items) |a| std.debug.print("  asked: {d} {t} {t}\n", .{ a.id, a.op, a.effect });
            return e;
        };
    }

    /// How many calls the runtime holds.
    pub fn unresolved(j: *Journey) usize {
        return j.rt.calls(j.arena.allocator()).len;
    }

    /// Resolves the last effect the call `id` asked for the way an executor reports its outcome,
    /// under its step.
    pub fn resolve(j: *Journey, id: u64, outcome: Rt.Outcome) void {
        j.resolveAt(id, j.stepOf(id), outcome);
    }

    /// Resolves the effect at `at`, a step of the call `id`: one of a step the call has left comes late.
    pub fn resolveAt(j: *Journey, id: u64, at: u32, outcome: Rt.Outcome) void {
        j.ev = j.eventOf(j.rt.resolve(id, at, outcome));
        j.collect();
    }

    /// The area Issues shown reads HEAD's files beside the issues, which an issue's text completes
    /// and refers to: the call of the task `ReadHeadFiles` reads `entries` as the files of HEAD as
    /// the status names it.
    pub fn readHeadFiles(j: *Journey, entries: []const t.TreeEntry) !void {
        const commits = j.app.st().commits;
        const commit: ?[]const u8 = if (commits.len != 0) commits[0].sha else null;
        const read: t.FileTree = .{ .rev = "HEAD", .commit = commit, .entries = entries };
        try j.answer(.@"Op.ReadHeadFiles", .{ .@"Git.Files" = read });
    }

    /// The step the newest call of `op` waits for ends with `result`.
    /// `result` is of the effect the step waits for: a result of another is refused.
    pub fn answer(j: *Journey, op: M.Operation, result: M.Result) !void {
        const id = try j.idOf(op);
        if (!j.rt.awaits(id)) return error.TestCallWaitsForItsSubject;
        const waits = (j.rt.request(id) orelse return error.TestCallNotInFlight).waitsFor().?;
        if (!std.mem.eql(u8, @tagName(waits), @tagName(std.meta.activeTag(result)))) {
            std.debug.print("{t} waits for {t}, and is answered with a result of {t}\n", .{ op, waits, result });
            return error.TestResultOfAnotherEffect;
        }
        j.resolve(id, .{ .result = result });
    }

    /// The step the newest call of `op` waits for ends with `result`, and its report comes again
    /// once the call went on, as an executor's may: the second is refused as stale. The call must
    /// go on to a step after it.
    pub fn answerTwice(j: *Journey, op: M.Operation, result: M.Result) !void {
        const id = try j.idOf(op);
        const at = j.stepOf(id);
        try j.answer(op, result);
        j.resolveAt(id, at, .{ .result = result });
        try j.expectRejected(.stale);
    }

    /// The newest call of `op` reads `result`, then the status `after`: how a read ends.
    pub fn finishRead(j: *Journey, op: M.Operation, result: M.Result, after: t.Status) !void {
        try j.answer(op, result);
        _ = try j.step(op, .@"Git.Status");
        try j.answer(op, .{ .@"Git.Status" = after });
    }

    /// The step the newest call of `op` waits for fails, with an error an effect can end with: one
    /// only the runtime or the app core raises is refused (`M.reportable`).
    pub fn fail(j: *Journey, op: M.Operation, err: Rt.OpError) !void {
        const id = try j.idOf(op);
        if (!j.rt.awaits(id)) return error.TestCallWaitsForItsSubject;
        if (!M.reportable(err.name)) {
            std.debug.print("{t} fails with {t}, which no effect ends with\n", .{ op, err.name });
            return error.TestErrorNoEffectEndsWith;
        }
        j.resolve(id, .{ .failure = err });
    }

    /// The step the newest call of `op` waits for fails, and the status it left is `left`.
    pub fn failWith(j: *Journey, op: M.Operation, err: Rt.OpError, left: t.Status) !void {
        try j.fail(op, err);
        _ = try j.step(op, .@"Git.Status");
        try j.answer(op, .{ .@"Git.Status" = left });
    }

    /// The newest call of `op` takes its steps to the end: each effect
    /// without a result ends, and `Git.Status` reads `snapshot`.
    pub fn finishWith(j: *Journey, op: M.Operation, snapshot: t.Status) !void {
        try j.run(op, snapshot);
    }

    /// The newest call of `op`, whose effects have no result and which reads no status, ends.
    pub fn finishEmpty(j: *Journey, op: M.Operation) !void {
        try j.run(op, null);
    }

    fn run(j: *Journey, op: M.Operation, snapshot: ?t.Status) !void {
        const id = try j.idOf(op);
        while (j.rt.awaits(id)) {
            const r = j.rt.request(id) orelse return error.TestCallNotInFlight;
            const result: M.Result = switch (r.waitsFor().?) {
                inline else => |effect| if (effect == .@"Git.Status")
                    .{ .@"Git.Status" = snapshot orelse return error.TestStatusNotExpected }
                else if (M.ResultOf(effect) == void)
                    @unionInit(M.Result, @tagName(effect), {})
                    // A command that talks to a remote ends with no question of git's.
                else if (M.ResultOf(effect) == t.RemoteEnd)
                    @unionInit(M.Result, @tagName(effect), .{})
                    // A revert or a cherry-pick goes through, as nothing is in its way.
                else if (M.ResultOf(effect) == t.PickEnd)
                    @unionInit(M.Result, @tagName(effect), .{})
                    // The issues read again after a fetch or a push are those the window holds.
                else if (effect == .@"Git.Issues")
                    .{ .@"Git.Issues" = uim.typed.clone(j.arena.allocator(), j.app.issues.get() orelse t.Issues{}) }
                    // So is the reflog read again after a command.
                else if (effect == .@"Git.Reflog")
                    .{ .@"Git.Reflog" = uim.typed.clone(j.arena.allocator(), j.app.reflog.get() orelse t.Reflog{}) }
                else {
                    std.debug.print("{t} has a result: answer it\n", .{effect});
                    return error.TestStepHasAResult;
                },
            };
            j.resolve(id, .{ .result = result });
        }
    }

    // ---- what is shown ----

    pub fn shown(j: *const Journey) !*const Rt.One.Shown {
        switch (j.ev) {
            .shown => |s| return s,
            .rejected => |r| std.debug.print("expected shown, got rejected: {t} ({s})\n", .{ r.reason, r.detail }),
            .failed => |f| std.debug.print("expected shown, got failed: {t} ({s})\n", .{ f.reason, f.cause }),
            else => std.debug.print("expected shown, got {t}\n", .{j.ev}),
        }
        return error.TestExpectedShown;
    }

    /// The top view of the event, which takes the input.
    pub fn top(j: *const Journey) !*const Rt.OpenView {
        return (try j.shown()).top();
    }

    /// The view model of `view` in the event, wherever it is in the stack.
    pub fn modelOf(j: *const Journey, comptime view: M.View) !M.ViewModelOf(view) {
        return (try j.shown()).modelOf(view) orelse {
            std.debug.print("expected {t} to be open, the top view is {t}\n", .{ view, (try j.top()).view });
            return error.TestExpectedView;
        };
    }

    pub fn expectView(j: *const Journey, view: M.View) !void {
        try std.testing.expectEqual(view, (try j.top()).view);
    }

    pub fn expectStack(j: *const Journey, views: []const M.View) !void {
        const stack = (try j.shown()).stack;
        var open: [16]M.View = undefined;
        for (open[0..stack.len], stack) |*view, entry| view.* = entry.view;
        try std.testing.expectEqualSlices(M.View, views, open[0..stack.len]);
    }

    pub fn expectRejected(j: *const Journey, reason: uim.runtime.RejectedReason) !void {
        if (j.ev != .rejected) {
            std.debug.print("expected rejected, got {t}\n", .{j.ev});
            return error.TestExpectedRejected;
        }
        try std.testing.expectEqual(reason, j.ev.rejected.reason);
    }

    /// The form `f` of the view shown nearest the top that has it, as the app core's `validate`
    /// said it last: its values, and an error and a hint per field. The form of a view under a
    /// popover is read from its entry, as a shell reads it.
    pub fn form(j: *const Journey, comptime f: M.Form) !Rt.Checked(f) {
        const stack = (try j.shown()).stack;
        var i = stack.len;
        while (i > 0) {
            i -= 1;
            const shown_form = stack[i].form orelse continue;
            if (shown_form.form() == f) return @field(shown_form.checked, @tagName(f));
        }
        std.debug.print("expected the form {t}, but no view shown has it\n", .{f});
        return error.TestExpectedForm;
    }

    /// What a shell's busy overlay says while the machine waits for a
    /// blocking call: the `doing` of that call in the event's `running`.
    /// Null while nothing blocks.
    pub fn busy(j: *const Journey) !?[]const u8 {
        const blocking = (try j.shown()).blocking() orelse return null;
        return blocking.doing;
    }

    /// Is `action` available in the view shown?
    pub fn can(j: *const Journey, action: M.Action) !bool {
        return std.mem.findScalar(M.Action, (try j.shown()).actions, action) != null;
    }

    /// The entry of `action` among the actions the view shown withholds for a reason of their
    /// condition, with the reason and its words; null while it is not withheld.
    pub fn withheld(j: *const Journey, action: M.Action) !?Rt.Withheld {
        for ((try j.shown()).withheld) |entry| if (entry.action == action) return entry;
        return null;
    }

    /// The live state of the app and of the window the journey follows, valid until the next
    /// message. A window of none, and no window, has none open.
    pub fn state(j: *Journey) State {
        const app = j.rt.state().*;
        const window: t.WindowState = if (j.window) |id| switch (j.rt.stateOfWindow(id).*) {
            inline else => |of_kind| of_kind,
        } else j.app.windowState(&.{});
        return .{
            .app = app.app,
            .settings = app.settings,
            .window = window,
            .repo = window.repo,
            .selection = window.selection,
            .history = window.history,
            .filter = window.filter,
        };
    }

    /// The operations of the calls in flight, as the view shown lists them.
    pub fn expectRunning(j: *const Journey, ops: []const M.Operation) !void {
        const running = (try j.shown()).running;
        try std.testing.expectEqual(ops.len, running.len);
        for (ops, running) |op, r| try std.testing.expectEqual(op, r.op);
    }
};
