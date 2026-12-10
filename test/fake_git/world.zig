//! The fake git's world (docs/adr/index.md#0159):
//! its repositories and remotes, the saved state and git's global config, the state a session
//! starts in by its seed, the values a user could pick, and the invariants that need the world.
//! The commands, what changes outside, the causes that last and the repositories themselves are
//! files of their own; the world names their functions as its own.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const invariants = @import("../gitdesk_invariants.zig");
const App = gitdesk_app.App;
const Window = gitdesk_app.Window;
const M = gitdesk_app.M;
const t = gitdesk_app.t;
const Rt = gitdesk_app.Rt;
const eql = gitdesk_app.eql;
const optionalEql = gitdesk_app.optionalEql;
pub const S = uim.sim.Simulation(M);
const repo_file = @import("repository.zig");
/// The time a world starts at, in milliseconds since 1970-01-01 00:00 UTC: when Ada wrote her
/// commits. A core the world is made for is started at it.
pub const started = repo_file.author.time * std.time.ms_per_s;
const Blob = repo_file.Blob;
const Entry = repo_file.Entry;
const Commit = repo_file.Commit;
const Remote = repo_file.Remote;
const Repo = repo_file.Repo;
const LeftFolder = repo_file.LeftFolder;
const author = repo_file.author;
const other_author = repo_file.other_author;
const committed_at_start = repo_file.committed_at_start;
const tracked_odd = repo_file.tracked_odd;
const folders = repo_file.folders;
const unknown_folder = repo_file.unknown_folder;
const outside_branch = repo_file.outside_branch;
const detached = repo_file.detached;
const gone = repo_file.gone;
const demo_url = repo_file.demo_url;
const mainOf = repo_file.mainOf;
const changed = repo_file.changed;
const tipOf = repo_file.tipOf;
const refIn = repo_file.refIn;
const refNames = repo_file.refNames;
const refShas = repo_file.refShas;
const setRef = repo_file.setRef;
const dropRef = repo_file.dropRef;
const tagOf = repo_file.tagOf;
const linkNamed = repo_file.linkNamed;
const entryByPath = repo_file.entryByPath;
const has = repo_file.has;
const resolvedOf = repo_file.resolvedOf;
const unchange = repo_file.unchange;
const commands_file = @import("commands.zig");
const causes_file = @import("causes.zig");
const RemoteTrouble = causes_file.RemoteTrouble;
const GitTrouble = causes_file.GitTrouble;
const causes = causes_file.causes;
const outside_file = @import("outside.zig");
const issues_file = @import("issues.zig");
const syncs_file = @import("syncs.zig");

/// The editors and the terminals of the platform, and an editor the settings may name that is no
/// longer installed.
pub const installed_editors = [_]t.Program{
    .{ .id = "org.example.Write", .name = "Write" },
    .{ .id = "org.example.Code", .name = "Code" },
};
pub const installed_terminals = [_]t.Program{.{ .id = "org.example.Shell", .name = "Shell" }};
pub const gone_editor: t.Program = .{ .id = "org.example.Gone", .name = "Gone" };
/// The diff and merge tools installed, each both, and one the settings may name that is no longer.
pub const installed_tools = [_]t.Program{
    .{ .id = "filemerge", .name = "FileMerge" },
    .{ .id = "vscode", .name = "Visual Studio Code" },
};
pub const gone_tool: t.Program = .{ .id = "kaleidoscope", .name = "Kaleidoscope" };
/// The keys that can sign: one of gpg, one of `~/.ssh` and one the agent alone holds.
pub const installed_keys = [_]t.SigningKey{
    .{
        .key = .{ .id = "3F1C9B2E7A4D5F60818293A4B5C6D7E84AEE18F8" },
        .name = "Ada Lovelace <ada@example.com>",
        .detail = "B5C6D7E84AEE18F8",
    },
    .{
        .key = .{ .format = .ssh, .id = "/Users/ada/.ssh/id_ed25519.pub" },
        .name = "ada@example.com",
        .detail = "~/.ssh/id_ed25519.pub",
    },
    .{ .key = .{ .format = .ssh, .id = "key::ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAda" }, .name = "ada@laptop" },
};
/// The texts of the runs of an issue's text a user could type: none, plain words, marks, a
/// trigger of the completion, and a table's row: opaque, or a cell's text with its pipes.
const document_texts = [_][]const u8{ "", "Plain words", "*marks* and `code`", "See #a0", "| a |" };
/// The ids of the programs and of the keys a user could pick, of any kind.
const program_ids = [_][]const u8{
    gone_editor.id,
    installed_editors[0].id,
    installed_editors[1].id,
    installed_terminals[0].id,
    installed_tools[0].id,
    installed_tools[1].id,
    gone_tool.id,
    installed_keys[0].key.id,
    installed_keys[1].key.id,
    installed_keys[2].key.id,
};

/// The tag of the release of the ordinary state, a few commits back.
const release = "v1.0";

/// The commits of the ordinary history (`World.ordinary`), of each of its lengths and of a
/// repository with or without a `.gitignore`, made once and shared by the worlds of a maker: a
/// commit never changes once it is made, and every world comes to that history in the same
/// state. The first world that makes one keeps a copy here, and the worlds after it take it as
/// it is. The worlds of several threads share it: a history is kept once, by the first world
/// that made it, and never changes after.
pub const Histories = struct {
    slots: [2][2]std.atomic.Value(?*History) = @splat(@splat(.init(null))),

    pub fn deinit(h: *Histories) void {
        for (&h.slots) |*row| for (row) |*each| if (each.load(.acquire)) |history| history.free();
        h.* = undefined;
    }

    /// Where the history of `count` commits is kept, of a repository that ignores files or not.
    fn slot(h: *Histories, ignoring: bool, count: usize) *std.atomic.Value(?*History) {
        std.debug.assert(count == short_history or count == long_history);
        return &h.slots[@intFromBool(ignoring)][@intFromBool(count == long_history)];
    }

    /// Keeps a copy of `made`, the commits of the history of `count` that a world made from
    /// `from` to `to`, where none is kept yet.
    fn keep(h: *Histories, ignoring: bool, count: usize, from: Counters, to: Counters, made: []const *Commit) !void {
        const kept = h.slot(ignoring, count);
        if (kept.load(.acquire) != null) return;
        // Not the world's allocator, which another thread's world may use at once.
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        errdefer arena.deinit();
        const a = arena.allocator();
        const commits = try a.alloc(*Commit, made.len);
        for (commits, made) |*c, each| c.* = try copyCommit(a, each);
        const history = try a.create(History);
        history.* = .{ .arena = arena, .from = from, .to = to, .commits = commits };
        // Another thread's world may have kept one first: they are the same.
        if (kept.cmpxchgStrong(null, history, .acq_rel, .acquire) != null) history.free();
    }
};

/// The lengths of the ordinary history: one session in 36 has the long one (`World.begin`).
const short_history = 70;
const long_history = 3000;

/// A history kept in `Histories`, in an arena of its own, which holds the history too.
const History = struct {
    arena: std.heap.ArenaAllocator,
    /// The world where the history began and where it ended.
    from: Counters,
    to: Counters,
    commits: []const *Commit,

    fn free(history: *History) void {
        var arena = history.arena;
        arena.deinit();
    }
};

/// What makes a commit of a world: the commits made before it, the sha and the content it is
/// given next, and the time.
const Counters = struct {
    made: usize,
    next_sha: u32,
    next_blob: Blob,
    now: i64,

    fn of(world: *const World) Counters {
        return .{
            .made = world.made.items.len,
            .next_sha = world.next_sha,
            .next_blob = world.next_blob,
            .now = world.now,
        };
    }
};

/// A copy of `c` in `a`, with nothing of the world's.
fn copyCommit(a: Allocator, c: *const Commit) !*Commit {
    const copy = try a.create(Commit);
    copy.* = c.*;
    copy.sha = try a.dupe(u8, c.sha);
    copy.parent_ids = try a.dupe(u32, c.parent_ids);
    copy.ancestry = try c.ancestry.clone(a);
    copy.summary = try a.dupe(u8, c.summary);
    copy.description = try a.dupe(u8, c.description);
    copy.author.name = try a.dupe(u8, c.author.name);
    copy.author.email = try a.dupe(u8, c.author.email);
    const parents = try a.alloc([]const u8, c.parents.len);
    for (parents, c.parents) |*p, sha| p.* = try a.dupe(u8, sha);
    copy.parents = parents;
    const tree = try a.dupe(Entry, c.tree);
    for (tree) |*e| e.path = try a.dupe(u8, e.path);
    copy.tree = tree;
    const files = try a.dupe(t.ChangedFile, c.files);
    for (files) |*f| f.path = try a.dupe(u8, f.path);
    copy.files = files;
    return copy;
}

/// The fake git, with the app core it is checked against.
pub const World = struct {
    /// Holds the repositories; freed with the world.
    arena: std.heap.ArenaAllocator,
    /// The app core, of every window.
    core: *App,
    /// The model of the window `check` checks now, or of the window the user acted in last: what a
    /// user picks from and what changes outside (`model`).
    app: *Window,
    /// The session's seed: what the fake does at random, it works out from it.
    seed: u64 = 0,
    /// The repositories on disk.
    repos: std.ArrayList(*Repo) = .empty,
    /// Every commit made, by its sha, and in the order they were made.
    commits: std.StringHashMapUnmanaged(*Commit) = .empty,
    made: std.ArrayList(*Commit) = .empty,
    /// The repositories elsewhere, by their URLs.
    remotes: std.ArrayList(*Remote) = .empty,
    /// The text of each content someone wrote, and the content of each such text: a content the
    /// fake made up has the text `madeText` makes of its number.
    texts: std.AutoHashMapUnmanaged(Blob, []const u8) = .empty,
    blobs: std.StringHashMapUnmanaged(Blob) = .empty,
    /// The number of the next content a file is given.
    next_blob: Blob = 1,
    /// The folders a clone, a new repository or a worktree that failed left.
    leftovers: std.ArrayList(LeftFolder) = .empty,
    /// The causes that make the effects they touch fail each time, until `disturb` ends them
    /// (docs/adr/index.md#0159); those of one
    /// repository it holds itself.
    remote_trouble: ?RemoteTrouble = null,
    git_trouble: ?GitTrouble = null,
    /// The disk is full: what writes fails, and leaves what it did.
    disk_full: bool = false,
    /// git asks the person in this session, where a command's call can ask; by the seed, one session
    /// in three (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    asks: bool = false,
    /// The commands that asked and wait for the answer, by the id of their call
    /// (`commands.question`).
    waiting: std.ArrayList(commands_file.Waiting) = .empty,
    /// The saved state: the repositories GitDesk knows, those open in windows at the last quit,
    /// the names it shows some under and how it shows a diff.
    known: std.ArrayList([]const u8) = .empty,
    windows: std.ArrayList([]const u8) = .empty,
    aliases: std.ArrayList(t.RepositoryAlias) = .empty,
    diff: t.DiffSettings = .{ .layout = .unified, .hideWhitespace = false },
    /// How the history lists its commits, as the saved state keeps it.
    history_options: t.HistoryOptions = .{},
    /// The repositories that have another of their worktrees open, as the saved state keeps them.
    open_worktrees: std.ArrayList(t.RepositoryWorktree) = .empty,
    /// The app's settings, as the saved state keeps them.
    settings: t.StateSettings = .{},
    /// The tags made in GitDesk that wait for a push, of each repository that has any, as the
    /// saved state keeps them (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    tags_to_push: std.ArrayList(t.RepositoryTags) = .empty,
    /// The branches pinned to the top of the sidebar, of each repository that has any, as the saved
    /// state keeps them (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
    pinned_branches: std.ArrayList(t.RepositoryBranches) = .empty,
    /// The groups of the repositories, as the saved state keeps them
    /// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
    repository_groups: []const t.RepositoryGroup = &.{},
    /// The editors and the terminals the platform has installed, as the shell lists them.
    programs: t.Programs = .{ .editors = &installed_editors, .terminals = &installed_terminals },
    /// The diff and merge tools installed, as the executor of the tools finds them.
    compare_tools: t.CompareTools = .{ .diffTools = &installed_tools, .mergeTools = &installed_tools },
    welcome_completed: bool = true,
    /// The name and email of git's global config, if it has them.
    identity: ?t.Identity = .{ .name = "Ada Lovelace", .email = "ada@example.com" },
    /// The branch a new repository starts on, `init.defaultBranch` of git's global config, if it
    /// names one: `main`, as the global config of the tests against git does.
    default_branch: ?[]const u8 = t.new_repository_branch,
    /// How git's global config signs commits and tags.
    signing: t.Signing = .{},
    /// The keys that can sign, as the executor finds them in gpg, in `~/.ssh` and in the agent.
    signing_keys: t.SigningKeys = .{ .keys = &installed_keys },
    next_sha: u32 = 0x4e99f16,
    /// The number of the last tag or worktree made outside the app.
    made_outside: u32 = 0,
    /// The number of the last status snapshot.
    version: u64 = 0,
    /// Why the effect that runs failed, and the error it fails with.
    cause: []const u8 = "",
    failed_with: M.Error = .@"Git.Failed",
    /// The effect that runs was refused by the executor before git was asked (`refuse`).
    refused: bool = false,
    /// The world's time, in milliseconds since 1970-01-01 00:00 UTC: when a fetch or a commit
    /// made now is made. It starts at the time Ada wrote her commits, and moves as a wall clock
    /// does each time a run of `Clock.Minute` asks for it, which posts it (`post`)
    /// (docs/adr/index.md#0158).
    now: i64,
    /// The model's time as the check last saw it, and the times the world gave a run of
    /// `Clock.Minute` since, oldest first, in `arena`. Once the core got every message, the
    /// model's time is the newest given where its run is on still, and the one it held or one of
    /// those given otherwise (`holdTime`): a time given may never reach the core, as where a
    /// message queued before the post turned the run off, and the runtime refuses a post for a run
    /// that is off. It starts as the time the core was started with.
    held_time: i64,
    given_times: std.ArrayList(i64) = .empty,
    /// The id of the run of `Clock.Minute` the newest time given was posted for, null before the
    /// first (`post`).
    minute_run: ?u64 = null,
    /// An effect the simulator asked for runs: something outside may change between its stages
    /// (`midway`).
    in_flight: bool = false,
    /// The working trees the calls the simulator handed last open (`opening`), in `opening_arena`:
    /// none where no runtime runs, as in a test that holds the fake to git.
    opening_trees: std.ArrayList([]const u8) = .empty,
    opening_arena: std.heap.ArenaAllocator,
    /// How many hooks that may change a repository the simulator handed the world: `execute`,
    /// `leaveWork` and `disturb`.
    changes: u64 = 0,
    /// The statuses `check` took of the repositories since `changes` was last `seen_at`, in
    /// `seen_arena`: the check runs after every event, and most events change no repository.
    seen: std.ArrayList(Seen) = .empty,
    seen_at: u64 = 0,
    seen_arena: std.heap.ArenaAllocator,
    /// The diffs the checks took of the repositories since `changes` was last `seen_at`, in
    /// `seen_arena`, each by the number of what it was asked for with (`checkDiff`).
    seen_diffs: std.ArrayList(SeenDiff) = .empty,
    /// The diffs the fake gave, by the number of what each holds (`commands.diffKey`).
    diffs_given: std.AutoHashMapUnmanaged(u64, void) = .empty,
    /// The histories of the ordinary state the worlds of a maker share, if they share them.
    histories: ?*Histories = null,
    /// The reads of the first page of a branch's history and of a comparison, by what each asked
    /// of which working tree (`readKey`): each read heard, oldest first, with the call it was of
    /// and its answer, null where it failed; and every answer given, oldest first (`heard`).
    reads: std.AutoHashMapUnmanaged(u64, std.ArrayList(Read)) = .empty,
    answers: std.AutoHashMapUnmanaged(u64, std.ArrayList(Answer)) = .empty,
    /// The calls a newer call of their operation and their working tree replaced while their effect
    /// was in flight (docs/adr/0287-latest-wins-of-one-subject.md), as the
    /// runtime's calls handed to the world name them: it hands the outcome of that effect to nobody
    /// (`replaced`, `handCalls`).
    superseded: std.AutoHashMapUnmanaged(u64, void) = .empty,
    /// How each step of a sync of the issues ended, and the notice that the issues were not synced
    /// each window says, as the world holds it from them (`syncs.zig`).
    syncs: syncs_file.Syncs = .{},
    /// The reads of a diff the world heard of, answered or failed, counted (`heard`).
    diff_reads: u64 = 0,
    /// Each diff git gave, with what it was asked for: the working tree, whose diff and whether
    /// white space was hidden (`diffGivenKey`).
    diffs_answered: std.AutoHashMapUnmanaged(u64, void) = .empty,
    /// For whose diff in which working tree, hiding white space or not (`diffAskedKey`), the
    /// count of `diff_reads` at the newest read git answered.
    diff_answered_at: std.AutoHashMapUnmanaged(u64, u64) = .empty,
    /// Whether the model hides white space as the check last saw it, and the count of
    /// `diff_reads` when it saw that last change: a read heard after it was asked with the
    /// setting as it is now, or before it, as one asked before the change and answered after.
    hides_whitespace: bool = false,
    whitespace_since: u64 = 0,

    /// How many reads of `answers` git answered, and that count at the last property of a step held
    /// with nothing in flight: an answer counted past it may reach the core after the picture that
    /// step saw, so a view may show it since (`checkStep`).
    heard_count: u64 = 0,
    delivered_at: u64 = 0,
    /// The diffs git gave since that step, in `arena`, with the file each was asked for.
    diffs_since: std.ArrayList(GivenDiff) = .empty,
    /// What the main view of each window showed at the picture the last property of a step saw, by
    /// the window's id (`checkStep`).
    showing: std.AutoHashMapUnmanaged(u64, Showing) = .empty,

    /// What a read of `reads` answered, as a number: the commits of a page with how many there
    /// are and the count of the history, or the two sides of a comparison. Beside it, what a view
    /// model shows of it (`listedKey`): of a page its first commits, of a comparison each side's
    /// count and first commits; and `at`, its count among the answers (`heard_count`).
    pub const Answer = struct {
        key: u64,
        len: usize = 0,
        total: u32 = 0,
        at: u64 = 0,
        head: u64 = 0,
        ahead: Side = .{},
        behind: Side = .{},
    };

    /// A read the world heard of: the call it was of, and its answer, null where it failed.
    pub const Read = struct { call: u64, answer: ?Answer };

    /// A side of a comparison as a view model shows it: how many commits, and the first of them.
    pub const Side = struct { len: usize = 0, head: u64 = 0 };

    /// A diff git gave, of the file `path`.
    pub const GivenDiff = struct { path: []const u8, diff: t.LoadedDiff };

    /// What a window's main view showed, as a property of a step tells two pictures apart: the
    /// view, the working tree, and the read its history lists, of a branch not checked out or a
    /// comparison (`readKey`), null for none.
    pub const Showing = struct { main: M.View, tree: u64, list: ?Listed };
    pub const Listed = union(enum) { other: u64, compare: u64 };

    /// What a read a view keeps asks: the first page of a branch's history by its full ref, or the
    /// comparison with a branch.
    pub const Asked = union(enum) { log: []const u8, compare: []const u8 };

    /// A diff `check` took of a repository, of the request numbered `key`; null where the fake
    /// failed it.
    pub const SeenDiff = struct {
        repo: *const Repo,
        key: u64,
        diff: ?t.LoadedDiff,
    };

    /// A status `check` took of a repository, with the commits the branches of its remotes reach,
    /// as the last fetch saw them.
    pub const Seen = struct {
        repo: *const Repo,
        status: t.Status,
        pushed: repo_file.Reached,
    };

    pub const Failed = error{ Failed, Rejected };
    pub const Error = Failed || Allocator.Error;

    // ---- the repositories (repository.zig) ----
    pub const linkFor = repo_file.linkFor;
    pub const addWorktree = repo_file.addWorktree;
    pub const dropWorktree = repo_file.dropWorktree;
    pub const checkedOutAt = repo_file.checkedOutAt;
    pub const rebasedAt = repo_file.rebasedAt;
    pub const add = repo_file.add;
    pub const makeRemote = repo_file.makeRemote;
    pub const remoteAt = repo_file.remoteAt;
    pub const remoteOrNew = repo_file.remoteOrNew;
    pub const find = repo_file.find;
    pub const holding = repo_file.holding;
    pub const revisionIn = repo_file.revisionIn;
    pub const addNew = repo_file.addNew;
    pub const addEmpty = repo_file.addEmpty;
    pub const cloneOf = repo_file.cloneOf;
    pub const status = repo_file.status;
    pub const snapshot = repo_file.snapshot;
    pub const defaultOf = repo_file.defaultOf;
    pub const worktreesOf = repo_file.worktreesOf;
    pub const commitOf = repo_file.commitOf;
    pub const headCommit = repo_file.headCommit;
    pub const headTree = repo_file.headTree;
    pub const setTip = repo_file.setTip;
    pub const makeCommit = repo_file.makeCommit;
    pub const madeBy = repo_file.madeBy;
    pub const signsCommits = repo_file.signsCommits;
    pub const signsTags = repo_file.signsTags;
    pub const at = repo_file.at;
    pub const commitOn = repo_file.commitOn;
    pub const commitEdits = repo_file.commitEdits;
    pub const committedOf = repo_file.committedOf;
    pub const committedTree = repo_file.committedTree;
    pub const record = repo_file.record;
    pub const reach = repo_file.reach;
    pub const holds = repo_file.holds;
    pub const walk = repo_file.walk;
    pub const walkIn = repo_file.walkIn;
    pub const searched = repo_file.searched;
    pub const related = repo_file.related;
    pub const firstParents = repo_file.firstParents;
    pub const isAncestor = repo_file.isAncestor;
    pub const mergeBase = repo_file.mergeBase;
    pub const trackingTips = repo_file.trackingTips;
    pub const remoteOf = repo_file.remoteOf;
    pub const setUpstream = repo_file.setUpstream;
    pub const moveTo = repo_file.moveTo;
    pub const checkout = repo_file.checkout;
    pub const dropHidden = repo_file.dropHidden;
    pub const keepWorkingTree = repo_file.keepWorkingTree;
    pub const mergeIn = repo_file.mergeIn;
    pub const dropStash = repo_file.dropStash;
    pub const putAway = repo_file.putAway;
    pub const inHead = repo_file.inHead;
    pub const headIgnored = repo_file.headIgnored;
    pub const written = repo_file.written;
    pub const blobText = repo_file.blobText;
    pub const treeText = repo_file.treeText;
    pub const headText = repo_file.headText;
    pub const madeChange = repo_file.madeChange;
    pub const workingText = repo_file.workingText;
    pub const indexText = repo_file.indexText;
    pub const setWorking = repo_file.setWorking;
    pub const materialize = repo_file.materialize;
    pub const writeText = repo_file.writeText;
    pub const writeFile = repo_file.writeFile;
    pub const writeSpaces = repo_file.writeSpaces;
    pub const ignore = repo_file.ignore;
    pub const settle = repo_file.settle;
    pub const inIndex = repo_file.inIndex;
    pub const mergeTrees = repo_file.mergeTrees;
    pub const markedOf = repo_file.markedOf;
    pub const conflictsOf = repo_file.conflictsOf;
    pub const keepStages = repo_file.keepStages;

    // ---- the commands (commands.zig) ----
    pub const chance = commands_file.chance;
    pub const stopWith = commands_file.stopWith;
    pub const stopToEdit = commands_file.stopToEdit;
    pub const stopNotApplied = commands_file.stopNotApplied;
    pub const stop = commands_file.stop;
    pub const atRestFor = commands_file.atRestFor;
    pub const abandon = commands_file.abandon;
    pub const conflictingText = commands_file.conflictingText;
    pub const rebaseOnto = commands_file.rebaseOnto;
    pub const rebaseOntoCommit = commands_file.rebaseOntoCommit;
    pub const noTrackedChanges = commands_file.noTrackedChanges;
    pub const noRebase = commands_file.noRebase;
    pub const atRest = commands_file.atRest;
    pub const identified = commands_file.identified;
    pub const untouched = commands_file.untouched;
    pub const noneConflicted = commands_file.noneConflicted;
    pub const rewritable = commands_file.rewritable;
    pub const changing = commands_file.changing;
    pub const sharersChanged = commands_file.sharersChanged;
    pub const execute = commands_file.execute;
    pub const leaveWork = commands_file.leaveWork;
    pub const allOf = commands_file.allOf;
    pub const unread = commands_file.unread;
    pub const leave = commands_file.leave;
    pub const leftAt = commands_file.leftAt;
    pub const forgetLeftover = commands_file.forgetLeftover;
    pub const settleSubject = commands_file.settleSubject;
    pub const forgetOpenWorktree = commands_file.forgetOpenWorktree;
    pub const waitsToPush = commands_file.waitsToPush;
    pub const isPinned = commands_file.isPinned;
    pub const subjectRepo = commands_file.subjectRepo;
    pub const issuesOf = commands_file.issuesOf;
    pub const issuesAt = commands_file.issuesAt;
    pub const issuesRemote = commands_file.issuesRemote;
    pub const branchFor = commands_file.branchFor;
    pub const run = commands_file.run;
    pub const switchTo = commands_file.switchTo;
    pub const fetchNow = commands_file.fetchNow;
    pub const reachFetching = commands_file.reachFetching;
    pub const fetchFrom = commands_file.fetchFrom;
    pub const sendTags = commands_file.sendTags;
    pub const push = commands_file.push;
    pub const seconds = commands_file.seconds;
    pub const stashChanges = commands_file.stashChanges;
    pub const filesBetween = commands_file.filesBetween;
    pub const diffOf = commands_file.diffOf;
    pub const question = commands_file.question;
    pub const answered = commands_file.answered;
    pub const waitingOf = commands_file.waitingOf;
    pub const commandAnswered = commands_file.commandAnswered;
    pub const dropWaiting = commands_file.dropWaiting;

    // ---- the causes that last (causes.zig) ----
    pub const toggleCause = causes_file.toggleCause;
    pub const lasting = causes_file.lasting;
    pub const indexFree = causes_file.indexFree;
    pub const reachRemote = causes_file.reachRemote;
    pub const gitVersion = causes_file.version;

    // ---- what changes outside (outside.zig) ----
    pub const pushedElsewhere = outside_file.pushedElsewhere;
    pub const forcedElsewhere = outside_file.forcedElsewhere;
    pub const remoteChanges = outside_file.remoteChanges;
    pub const forcePushedElsewhere = outside_file.forcePushedElsewhere;
    pub const upstreamRemote = outside_file.upstreamRemote;
    pub const stopSomewhere = outside_file.stopSomewhere;
    pub const disturb = outside_file.disturb;
    pub const gitUpdated = outside_file.gitUpdated;
    pub const midway = outside_file.midway;
    pub const changeOutside = outside_file.changeOutside;
    pub const post = outside_file.post;
    pub const tick = outside_file.tick;
    pub const holdTime = outside_file.holdTime;
    pub const Delivered = outside_file.Delivered;

    /// The ordinary state: two repositories, both known, the first with a
    /// history long enough to page. `begin` replaces it with the state of a seed. The world
    /// takes the ordinary history from `histories`, and keeps it there, where it is given one.
    pub fn init(gpa: Allocator, app: *App, histories: ?*Histories) !World {
        var world: World = .{
            .arena = .init(gpa),
            .opening_arena = .init(gpa),
            .seen_arena = .init(gpa),
            .core = app,
            .app = app.none,
            .now = started,
            .held_time = app.shared.now,
            .histories = histories,
        };
        errdefer world.deinit();
        _ = try world.ordinary(false, short_history);
        return world;
    }

    /// The session starts: the world is in the state `seed` gives it, and
    /// works out what it does at random from that seed.
    pub fn begin(world: *World, seed: u64) !void {
        var arena = world.arena;
        var opening_arena = world.opening_arena;
        var seen_arena = world.seen_arena;
        const core = world.core;
        const histories = world.histories;
        _ = arena.reset(.free_all);
        _ = opening_arena.reset(.free_all);
        _ = seen_arena.reset(.free_all);
        // The commits of the state it starts in were made when Ada wrote hers.
        world.* = .{
            .arena = arena,
            .opening_arena = opening_arena,
            .seen_arena = seen_arena,
            .core = core,
            .app = core.none,
            .seed = seed,
            .now = started,
            .held_time = core.shared.now,
            .histories = histories,
        };
        // One session in three starts in the ordinary state.
        var prng: std.Random.DefaultPrng = .init(seed);
        const r = prng.random();
        const varied = r.uintLessThan(u8, 3) != 0;
        // A repository that ignores files has its `.gitignore` from its first commit on.
        const ignoring = varied and one(r, 3);
        // Now and then a history of thousands of commits.
        const commits: usize = if (varied and one(r, 24)) long_history else short_history;
        const first = try world.ordinary(ignoring, commits);
        if (varied) try world.vary(first, r);
        // Drawn apart, as the programs are, so that what the seed draws of the rest stays as it was.
        var asks_prng: std.Random.DefaultPrng = .init(seed ^ 0xbb67ae8584caa73b);
        world.asks = asks_prng.random().uintLessThan(u8, 3) == 0;
    }

    /// Builds the ordinary state, and returns its first repository: on `main`, which its remote
    /// has, with `feature-x` a commit ahead of it, published too, and `count` commits after the
    /// first.
    fn ordinary(world: *World, ignoring: bool, count: usize) !*Repo {
        const a = world.w();
        var start: std.ArrayList(Entry) = .empty;
        for (committed_at_start) |path| try start.append(a, .{ .path = path, .blob = world.blob() });
        const plain = try a.dupe(Entry, start.items);
        std.mem.sort(Entry, plain, {}, entryByPath);
        for (tracked_odd) |path| try start.append(a, .{ .path = path, .blob = world.blob() });
        if (ignoring) try start.append(a, .{ .path = ".gitignore", .blob = try world.text("*.log\n") });
        std.mem.sort(Entry, start.items, {}, entryByPath);
        const first = try world.add("/r/gitdesk-ux-test", start.items);
        if (ignoring) first.ignored = "*.log\n";
        const kept = if (world.histories) |h| h.slot(ignoring, count).load(.acquire) else null;
        if (kept) |history| try world.takeHistory(first, history) else {
            const from: Counters = .of(world);
            for (0..count) |n| {
                const summary = try a.print("Commit {d}", .{n + 1});
                // Each changed one of the files the first commit added; the newest leave `app.js`,
                // which the working tree changes, so a commit among them is checked out with the
                // change.
                const path = if (n + 10 < count)
                    committed_at_start[n % committed_at_start.len]
                else
                    committed_at_start[1 + n % 2];
                const made = try world.commitOn(first, summary, &.{path}, if (n % 3 == 1) other_author else author);
                // A release a few commits back.
                if (n + 4 == count) try setRef(a, &first.git.tags, release, made.sha);
            }
            if (world.histories) |h| try h.keep(ignoring, count, from, .of(world), world.made.items[from.made..]);
        }
        const tip = tipOf(first).?;
        try setRef(a, &first.git.branches, "feature-x", tip);
        first.branch = "feature-x";
        const feature = try world.commitOn(first, "Commit 1 of feature-x", &.{"README.md"}, other_author);
        first.branch = "main";
        // HEAD's reflog holds where it was: the clone, the commit of feature-x and main checked
        // out again.
        try first.reflog.appendSlice(a, &.{
            .{ .sha = tip, .subject = "clone: from " ++ demo_url },
            .{ .sha = feature.sha, .subject = "commit: Commit 1 of feature-x" },
            .{ .sha = tip, .subject = "checkout: moving from feature-x to main" },
        });
        try first.changes.append(a, .{ .path = "app.js", .kind = .modified });
        try first.changes.append(a, .{ .path = "notes.txt", .kind = .new });
        const origin = try world.makeRemote(demo_url);
        origin.declines = true;
        for ([_][]const u8{ "main", "feature-x" }) |branch| try world.published(first, "origin", demo_url, branch);
        try origin.tags.appendSlice(a, first.git.tags.items);
        // It was last fetched when Grace wrote her commits.
        first.fetched = other_author.time;
        const other = try world.add("/work/other", plain);
        try world.published(other, "origin", "https://example.com/ada/other.git", "main");
        try world.known.appendSlice(a, &.{ first.path, other.path });
        // A repository on the disk that GitDesk doesn't know, with no remote, which a user adds.
        _ = try world.add(unknown_folder, plain);
        try world.windows.append(a, first.path);
        // Two linked worktrees, each at the newest commit without a branch.
        for ([_][]const u8{ "/r/wt-1", "/r/wt-2" }) |path| _ = try world.addWorktree(first, path, detached);
        return first;
    }

    /// `repo` has the remote `name` at `url`, whose branch `branch` is that of `repo`, and is its
    /// upstream, as after a clone or a push that published it.
    fn published(world: *World, repo: *Repo, name: []const u8, url: []const u8, branch: []const u8) !void {
        const a = world.w();
        const link = try world.linkFor(repo, name, url);
        const remote = try world.remoteOrNew(link.url);
        const sha = refIn(repo.git.branches.items, branch).?;
        try setRef(a, &remote.branches, branch, sha);
        try setRef(a, &link.tracking, branch, sha);
        if (link.head == null) link.head = remote.head;
        try world.setUpstream(repo, branch, name, branch);
    }

    /// The commits of `history` follow on the first commit of `repo`, as the loop of `ordinary`
    /// that made them left the world: the world is as it was where that loop began.
    fn takeHistory(world: *World, repo: *Repo, history: *const History) !void {
        const a = world.w();
        std.debug.assert(std.meta.eql(Counters.of(world), history.from));
        try world.made.appendSlice(a, history.commits);
        for (history.commits) |c| try world.commits.put(a, c.sha, c);
        world.next_sha = history.to.next_sha;
        world.next_blob = history.to.next_blob;
        const count = history.commits.len;
        try setRef(a, &repo.git.tags, release, history.commits[count - 4].sha);
        try world.setTip(repo, history.commits[count - 1].sha);
        std.debug.assert(std.meta.eql(Counters.of(world), history.to));
    }

    /// Changes the ordinary state by the seed: the welcome and the identity,
    /// which repositories GitDesk knows, and what `repo`, the first of them,
    /// is in the middle of.
    fn vary(world: *World, repo: *Repo, r: std.Random) !void {
        const a = world.w();
        if (one(r, 3)) world.welcome_completed = false;
        // Without an identity, git makes no commit: one session in six has none.
        if (one(r, 6)) world.identity = null;
        switch (r.uintLessThan(u8, 8)) {
            0 => {
                world.known.clearRetainingCapacity();
                world.windows.clearRetainingCapacity();
            },
            1 => world.windows.clearRetainingCapacity(),
            2 => {
                world.windows.clearRetainingCapacity();
                try world.windows.append(a, world.repos.items[1].path);
            },
            // Both repositories open in windows of their own, the other in front.
            3, 4 => try world.windows.append(a, world.repos.items[1].path),
            else => {},
        }
        if (one(r, 3)) {
            try world.known.insert(a, r.uintAtMost(usize, world.known.items.len), gone);
            if (one(r, 2)) try world.windows.append(a, gone);
        }

        if (one(r, 5)) {
            repo.git.remotes.clearRetainingCapacity();
            repo.git.upstreams.clearRetainingCapacity();
        }
        switch (r.uintLessThan(u8, 6)) {
            0, 1 => repo.branch = "feature-x",
            2 => {
                try setRef(a, &repo.git.branches, "topic", tipOf(repo).?);
                repo.branch = "topic";
            },
            3 => {
                repo.detached_at = tipOf(repo).?;
                repo.branch = detached;
            },
            else => {},
        }
        if (one(r, 2)) try setRef(a, &repo.git.branches, outside_branch, tipOf(repo).?);
        // A tag of a branch's name, on another commit, and a branch whose name differs from
        // another's by case only.
        if (one(r, 6)) try setRef(a, &repo.git.tags, "feature-x", world.back(repo, 3));
        if (one(r, 6)) try setRef(a, &repo.git.branches, "Feature-X", world.back(repo, 1));
        for (0..r.uintLessThan(u8, 4)) |n| {
            const summary = try a.print("Local commit {d}", .{n + 1});
            _ = try world.commitOn(repo, summary, &.{"src/main.zig"}, world.madeBy(repo));
        }
        // The remote's branch has commits the branch lacks, which a fetch saw, or one it didn't.
        if (world.upstreamRemote(repo)) |remote| switch (r.uintLessThan(u8, 4)) {
            0, 1 => {
                for (0..2) |n| try world.pushedElsewhere(remote, try a.print("Remote commit {d}", .{n + 1}), r);
                try world.fetchFrom(repo, world.remoteOf(repo.git, repo.branch).?);
            },
            2 => try world.pushedElsewhere(remote, "Remote commit", r),
            else => {},
        };
        // Releases: tags on some of the newest commits, which the remote has, but the newest now and
        // then.
        if (!one(r, 3)) {
            const newest = try world.walk(a, &.{tipOf(repo).?}, 0, 8);
            for (newest, 0..) |c, n| {
                if (one(r, 2)) try setRef(a, &repo.git.tags, try a.print("v1.{d}", .{8 - n}), c.sha);
            }
            if (world.remoteOf(repo.git, repo.branch)) |link| if (world.remoteAt(link.url)) |remote| {
                const tips = try refShas(a, remote.branches.items);
                const there = try world.reach(a, tips);
                for (repo.git.tags.items) |tag| {
                    if (world.holds(there, tag.sha)) try setRef(a, &remote.tags, tag.name, tag.sha);
                }
                // The remote lacks it as one made in GitDesk in a session before, which the saved
                // state keeps as waiting for the next push
                // (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
                if (one(r, 2)) for (newest) |c| {
                    const tag = tagOf(repo.git, c.sha) orelse continue;
                    dropRef(&remote.tags, tag);
                    const waiting = try a.dupe([]const u8, &.{tag});
                    try world.tags_to_push.append(a, .{ .repository = repo.path, .tags = waiting });
                    break;
                };
            };
        }
        // A branch pinned in a session before, or one pinned and since deleted outside GitDesk,
        // which the saved state keeps until its next write
        // (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
        switch (r.uintLessThan(u8, 4)) {
            0 => if (repo.git.branches.items.len != 0) {
                const pinned = try a.dupe([]const u8, &.{repo.git.branches.items[0].name});
                try world.pinned_branches.append(a, .{ .repository = repo.path, .branches = pinned });
            },
            1 => {
                const pinned = try a.dupe([]const u8, &.{"deleted-outside"});
                try world.pinned_branches.append(a, .{ .repository = repo.path, .branches = pinned });
            },
            else => {},
        }
        if (one(r, 2)) {
            // The branch's stash; now and then an older one below it, made in a terminal without
            // GitHub Desktop's marker, which is no branch's (ADR 0247).
            const branch: ?[]const u8 = if (eql(repo.branch, repo_file.detached)) null else repo.branch;
            if (one(r, 3)) try world.putAway(repo, &.{.{ .path = "notes.txt", .kind = .modified }}, null);
            try world.putAway(repo, &.{.{ .path = "README.md", .kind = .modified }}, branch);
            // A commit since the stash changed the file the stash holds.
            if (one(r, 2)) _ = try world.commitOn(repo, "Edit the README", &.{"README.md"}, world.madeBy(repo));
        }
        if (one(r, 3)) while (repo.worktrees.items.len != 0) world.dropWorktree(repo, repo.worktrees.items[0]);
        switch (r.uintLessThan(u8, 6)) {
            0 => repo.changes.clearRetainingCapacity(),
            1 => try world.stopSomewhere(repo, r),
            else => {},
        }
        // A remote that is not called `origin`, or a second one: `upstream`, the repository it was
        // forked from, whose `main` has a commit `origin`'s lacks, and which `main` now and then
        // tracks.
        if (one(r, 4)) {
            if (linkNamed(repo.git, "origin")) |link| {
                link.name = "upstream";
                for (repo.git.upstreams.items) |*up| if (eql(up.remote, "origin")) {
                    up.remote = "upstream";
                };
            }
        } else if (repo.git.remotes.items.len != 0 and one(r, 4)) {
            const url = "https://example.com/grace/demo.git";
            const forked = try world.makeRemote(url);
            try setRef(a, &forked.branches, "main", refIn(repo.git.branches.items, "main").?);
            try world.pushedElsewhere(.{ .remote = forked, .branch = "main" }, "Commit upstream", r);
            try world.fetchFrom(repo, try world.linkFor(repo, "upstream", url));
            if (one(r, 2)) try world.setUpstream(repo, "main", "upstream", "main");
        }
        // The repository was left with a linked worktree open, which may be gone since.
        switch (r.uintLessThan(u8, 6)) {
            0 => if (repo.worktrees.items.len != 0)
                try world.open_worktrees.append(a, .{ .repository = repo.path, .worktree = repo.worktrees.items[0] }),
            1 => try world.open_worktrees.append(a, .{ .repository = repo.path, .worktree = "/r/wt-gone" }),
            else => {},
        }
        // The settings of the last session: one prompt turned off, or each of them, and how a branch
        // switch treats the changes.
        if (one(r, 2)) {
            const names = @typeInfo(t.StatePrompts).@"struct".field_names;
            const which = r.uintLessThan(usize, 2 * names.len);
            inline for (names, 0..) |name, i| {
                if (which == i or which >= names.len) @field(world.settings.prompts, name) = false;
            }
            world.settings.branchSwitchBehavior = @fromBackingInt(@intCast(r.uintLessThan(u8, 3)));
        }
        // The editors and the terminals installed, or none where the shell lists none; the settings
        // name one of them, or an editor that is gone since
        // (docs/adr/index.md#0207).
        // They are drawn apart, so that what the seed draws of the rest stays as it was.
        var programs_prng: std.Random.DefaultPrng = .init(world.seed ^ 0x9e3779b97f4a7c15);
        const p = programs_prng.random();
        if (one(p, 6)) world.programs = .{};
        switch (p.uintLessThan(u8, 4)) {
            0 => world.settings.editor = installed_editors[0],
            1 => world.settings.editor = gone_editor,
            else => {},
        }
        if (one(p, 3)) world.settings.terminal = installed_terminals[0];
        // The diff and merge tools installed, or none; the settings name one of them, or one that
        // is gone since (docs/decisions.md).
        if (one(p, 6)) world.compare_tools = .{};
        if (one(p, 3)) world.settings.diffTool = installed_tools[p.uintLessThan(usize, installed_tools.len)];
        switch (p.uintLessThan(u8, 4)) {
            0 => world.settings.mergeTool = installed_tools[1],
            1 => world.settings.mergeTool = gone_tool,
            else => {},
        }
        // The repository's own name and email.
        if (one(r, 4)) repo.local_identity = .{ .name = "Ada at work", .email = "ada@work.example.com" };
        // A pull that rebases, as one in three repositories' config asks: drawn apart, as the
        // programs are.
        var pull_prng: std.Random.DefaultPrng = .init(world.seed ^ 0xbb67ae8584caa73b);
        if (one(pull_prng.random(), 3)) repo.pull_rebases = true;
        // git's global config signs commits and tags with a key found, or with one that is gone,
        // and the repository's own signs nothing: drawn apart, as the programs are.
        var signing_prng: std.Random.DefaultPrng = .init(world.seed ^ 0x3c6ef372fe94f82b);
        const s = signing_prng.random();
        if (one(s, 4)) world.signing = .{
            .commits = true,
            .tags = s.boolean(),
            .key = if (one(s, 4)) .{ .id = "0000GONE" } else installed_keys[s.uintLessThan(usize, 2)].key,
        };
        if (one(s, 8)) repo.local_signing = .{};
        if (one(s, 8)) world.signing_keys = .{};
        // Now and then a cause that lasts is on from the start.
        if (one(r, 8)) world.toggleCause(repo, r.uintLessThan(u8, causes));
        // The repository was given an alias in a session before, as one in four users have: the
        // saved state holds it while GitDesk knows the repository, which forgetting it removes
        // (docs/adr/index.md#0172).
        if (one(r, 4) and has(world.known.items, repo.path))
            try world.aliases.append(a, .{ .repository = repo.path, .alias = "Demo app" });
        // One of something, which tells a count of one from none and from many: a branch whose name
        // has one character, one changed file in the repository, and in the other, of one commit
        // and one branch, a tag on that commit and a new file of one line. They are drawn apart, as
        // the programs are.
        var ones_prng: std.Random.DefaultPrng = .init(world.seed ^ 0x6a09e667f3bcc909);
        const o = ones_prng.random();
        if (one(o, 5)) if (tipOf(repo)) |tip| try setRef(a, &repo.git.branches, "x", tip);
        if (one(o, 5) and repo.operation == null and repo.conflicts.items.len == 0) {
            while (repo.changes.items.len > 1) unchange(repo, repo.changes.items[repo.changes.items.len - 1].path);
        }
        if (one(o, 3)) {
            const other = world.repos.items[1];
            try setRef(a, &other.git.tags, "v0.1", tipOf(other).?);
            try other.changes.append(a, .{ .path = "TODO", .kind = .new });
            try other.worktree.append(a, .{ .path = "TODO", .text = "Write the tests\n" });
        }
        // Now and then hundreds of branches or of changed files, or a repository without a commit
        // that is current.
        switch (r.uintLessThan(u8, 24)) {
            0 => {
                const newest = try world.walk(a, &.{tipOf(repo) orelse return}, 0, 60);
                for (0..300) |n| {
                    const name = try a.print("branch-{d}", .{n + 1});
                    try setRef(a, &repo.git.branches, name, newest[n % newest.len].sha);
                }
            },
            1 => for (0..300) |n| {
                const path = try a.print("generated/file-{d}.txt", .{n + 1});
                if (!changed(repo, path)) try repo.changes.append(a, .{ .path = path, .kind = .new });
            },
            2 => {
                const empty = try world.addEmpty("/r/empty");
                try world.known.append(a, empty.path);
                world.windows.clearRetainingCapacity();
                try world.windows.append(a, empty.path);
            },
            else => {},
        }
        // Now and then a new file whose diff git answers apart from its lines: one too long to
        // read, or one not in UTF-8. Drawn apart, as the programs are.
        var diffs_prng: std.Random.DefaultPrng = .init(world.seed ^ 0x3c6ef372fe94f82b);
        const d = diffs_prng.random();
        if (one(d, 4) and repo.operation == null and repo.conflicts.items.len == 0) {
            try world.writeFile(repo, if (d.boolean()) repo_file.too_long_file else repo_file.not_utf8_file);
        }
        // One repository in two keeps issues, with ids drawn from the seed. Drawn apart, as the
        // programs are.
        var issues_prng: std.Random.DefaultPrng = .init(world.seed ^ 0xa54ff53a5f1d36f1);
        if (one(issues_prng.random(), 2)) {
            const store = try issues_file.empty(a, world.seed);
            var sim = try issues_file.open(a, store);
            try issues_file.writeExample(@import("issuez").GitSim, a, &sim);
            try sim.commit();
            repo.git.issues = store;
        }
        try world.workflows(repo);
        // The folder `vendor/lib`, which the first commit records as a submodule, is one its
        // working tree lists, cloned or not yet, now and then. Drawn apart, as the programs are.
        var submodules_prng: std.Random.DefaultPrng = .init(world.seed ^ 0x9b05688c2b3e6c1f);
        const sm = submodules_prng.random();
        if (one(sm, 3)) try repo.submodules.append(a, .{
            .path = "vendor/lib",
            .sha = tipOf(repo) orelse "",
            .state = if (sm.boolean()) .notInitialized else .current,
        });
    }

    /// The branches of `repo` follow a workflow now and then, drawn apart as the programs are:
    /// git-flow is set up, `develop` made from `main`, and now and then a feature started from it
    /// checked out (docs/adr/0300-branches-follow-a-workflow.md); and `feature-x` is stacked on
    /// `main` at the commit it was made on, which `main` has moved past now and then, so that a
    /// restack is due, and is checked out in a linked worktree now and then
    /// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
    fn workflows(world: *World, repo: *Repo) !void {
        const a = world.w();
        var prng: std.Random.DefaultPrng = .init(world.seed ^ 0x510e527fade682d1);
        const r = prng.random();
        const at_rest = repo.operation == null and repo.conflicts.items.len == 0;
        if (one(r, 4)) if (refIn(repo.git.branches.items, "main")) |main| {
            try setRef(a, &repo.git.branches, "develop", main);
            repo.git.git_flow = .{ .production = "main", .development = "develop", .prefixes = .{} };
            if (one(r, 2)) {
                try setRef(a, &repo.git.branches, "feature/login", main);
                try repo.git.flow_bases.append(a, .{ .branch = "feature/login", .base = "develop" });
                if (at_rest and eql(repo.branch, "main")) repo.branch = "feature/login";
            }
        };
        if (one(r, 3)) if (refIn(repo.git.branches.items, "feature-x")) |tip| {
            const base = world.commitOf(tip).?.parents[0];
            try repo_file.keepParent(world, repo.git, "feature-x", "main", base);
            if (at_rest and eql(repo.branch, "main") and one(r, 2))
                _ = try world.commitOn(repo, "Commit of main after feature-x", &.{"src/main.zig"}, world.madeBy(repo));
            if (!eql(repo.branch, "feature-x") and one(r, 3)) if (world.find("/r/wt-1")) |linked| {
                linked.branch = "feature-x";
                linked.detached_at = "";
            };
        };
    }

    /// True one time in `n`.
    fn one(r: std.Random, n: u8) bool {
        return r.uintLessThan(u8, n) == 0;
    }

    pub fn deinit(world: *World) void {
        world.seen_arena.deinit();
        world.opening_arena.deinit();
        world.arena.deinit();
        world.* = undefined;
    }

    pub fn w(world: *World) Allocator {
        return world.arena.allocator();
    }

    pub fn newSha(world: *World) ![]const u8 {
        defer world.next_sha += 1;
        return world.w().print("{x:0>7}", .{world.next_sha});
    }

    /// A content no file had.
    pub fn blob(world: *World) Blob {
        defer world.next_blob += 1;
        return world.next_blob;
    }

    /// The content of a file that holds `text`: the one of a text written before, or a new one.
    pub fn text(world: *World, held: []const u8) !Blob {
        if (world.blobs.get(held)) |known| return known;
        const made = world.blob();
        const kept = try world.keep(held);
        try world.texts.put(world.w(), made, kept);
        try world.blobs.put(world.w(), kept, made);
        return made;
    }

    /// `text`, for as long as the world lives.
    pub fn keep(world: *World, kept: []const u8) ![]const u8 {
        return world.w().dupe(u8, kept);
    }

    /// Fails the effect that runs as git does: with `Git.Failed`, or `Repository.Locked` where
    /// another git holds the lock of the index of `repo`, as the executor finds a lock after any
    /// command of git that failed (`lockedAfter`).
    pub fn fail(world: *World, comptime fmt: []const u8, args: anytype) Failed {
        return world.failAs(.@"Git.Failed", fmt, args);
    }

    /// Fails the effect that runs with `err`, as an executor finds it.
    pub fn failAs(world: *World, err: M.Error, comptime fmt: []const u8, args: anytype) Failed {
        world.cause = world.w().print(fmt, args) catch "out of memory";
        world.failed_with = err;
        world.refused = false;
        return error.Failed;
    }

    /// Fails the effect that runs as the executor refuses it before git is asked, in words of
    /// GitDesk's own: `Git.Failed`, whatever is there.
    pub fn refuse(world: *World, comptime fmt: []const u8, args: anytype) Failed {
        const failed = world.fail(fmt, args);
        world.refused = true;
        return failed;
    }

    /// The error an effect in the working tree at `path` that failed as `Git.Failed` ends with:
    /// `Repository.Locked` where a command of git failed and another git holds the lock of its
    /// index, as the executor looks for it
    /// (docs/adr/index.md#0165).
    pub fn lockedAfter(world: *World, path: ?[]const u8) M.Error {
        if (world.failed_with != .@"Git.Failed" or world.refused) return world.failed_with;
        const repo = world.find(path orelse return world.failed_with) orelse return world.failed_with;
        return if (repo.locked and repo.away == null) .@"Repository.Locked" else world.failed_with;
    }

    /// The working tree the app shows, the current repository's or a worktree open in it: what a
    /// user picks from, and what the file watcher watches.
    pub fn shownRepo(world: *World) ?*Repo {
        return world.find(world.model().workTree() orelse return null);
    }

    /// The model of the window the user acted in last, which has a working tree open where one
    /// has; of no window while none is open.
    pub fn model(world: *World) *Window {
        var last: ?*Window = null;
        for (world.core.windows.values()) |open| {
            if (open.workTree() == null) continue;
            if (last == null or open.acted > last.?.acted) last = open;
        }
        world.app = last orelse world.core.none;
        return world.app;
    }

    /// Whether a call in flight opens the working tree at `path`, as the calls the simulator handed
    /// last say: a switch whose status was read and whose saved state doesn't name it yet. A change
    /// from outside spares it as it spares the one the app has open.
    pub fn opening(world: *const World, path: []const u8) bool {
        for (world.opening_trees.items) |tree| if (eql(tree, path)) return true;
        return false;
    }

    /// The simulator hands the calls the runtime holds: the world keeps the working trees they open.
    pub fn handCalls(world: *World, held: []const Rt.InTurn) !void {
        world.opening_trees = .empty;
        _ = world.opening_arena.reset(.retain_capacity);
        const a = world.opening_arena.allocator();
        // A call a newer one replaced is held until its effect ends, and stays so from the
        // message that replaced it to the report of that effect: the world is handed the calls
        // between the two.
        for (held) |in_turn| if (in_turn.turn == .draining) try world.replaced(in_turn.request.call.id);
        for (held) |in_turn| switch (in_turn.request.request) {
            .@"Op.SwitchWorktree", .@"Op.SwitchRepository" => |open| if (open.worktree) |worktree| {
                try world.opening_trees.append(a, try a.dupe(u8, worktree));
            },
            else => {},
        };
    }

    // ---- what a test that holds the fake to real git asks ----

    /// A repository at `path` with a first commit and no remote.
    pub fn addRepository(world: *World, path: []const u8) !*Repo {
        return world.add(path, &.{});
    }

    /// The commit `back` commits before HEAD of `repo`, along the first parents.
    pub fn back(world: *World, repo: *Repo, steps: usize) []const u8 {
        var c = world.headCommit(repo).?;
        for (0..steps) |_| c = world.commitOf(c.parents[0]).?;
        return c.sha;
    }

    /// `repo` has the remote `name` at `url`, where the world holds an empty repository, and
    /// publishes `branch` there, as `git remote add` and `git push --set-upstream` do.
    pub fn publishTo(world: *World, repo: *Repo, name: []const u8, url: []const u8, branch: []const u8) !void {
        try world.published(repo, name, url, branch);
        // A push keeps no HEAD of the remote.
        linkNamed(repo.git, name).?.head = null;
    }

    /// A branch `name` of `repo` at HEAD.
    pub fn makeBranch(world: *World, repo: *Repo, name: []const u8) !void {
        try setRef(world.w(), &repo.git.branches, try world.keep(name), tipOf(repo).?);
    }

    /// Runs `effect` with `request` in the repository at `path`, the way its executor does.
    pub fn perform(
        world: *World,
        a: Allocator,
        comptime effect: M.Effect,
        path: []const u8,
        request: M.RequestOf(effect),
    ) Error!M.ResultOf(effect) {
        return world.performFor(a, effect, .{ .repository = path }, request);
    }

    /// Runs `effect` with `request` for `subject`, as the app core names it: the folder a clone, a
    /// new repository or the top of a working tree is about, or git's global config.
    pub fn performFor(
        world: *World,
        a: Allocator,
        comptime effect: M.Effect,
        subject: M.Subject,
        request: M.RequestOf(effect),
    ) Error!M.ResultOf(effect) {
        if (try world.lasting(a, effect, request, subject, null)) |lasted| {
            world.cause = lasted.cause;
            world.failed_with = lasted.name;
            return error.Failed;
        }
        const ran = world.run(a, effect, request, subject);
        try world.settleSubject(subject);
        return ran catch |e| {
            if (e == error.Failed) world.failed_with = world.lockedAfter(subject.repository);
            return e;
        };
    }

    // ---- what the simulator asks ----

    /// The paths of the files the commits `shas` change, as the history lists them; none where no
    /// commit is named or one is no commit of the world.
    fn filesOfCommits(world: *World, a: Allocator, shas: []const []const u8) ![]const []const u8 {
        if (shas.len == 0) return &.{};
        for (shas) |sha| if (world.commitOf(sha) == null) return &.{};
        const files = world.filesBetween(a, shas) catch |e| switch (e) {
            error.OutOfMemory => return e,
            else => return &.{},
        };
        const paths = try a.alloc([]const u8, files.len);
        for (paths, files) |*p, file| p.* = file.path;
        return paths;
    }

    /// The values a user could pick for the field `field` at `place`, in the window `window`: what
    /// the working tree it shows holds, that of the window acted in last for the app's.
    pub fn candidates(
        world: *World,
        a: Allocator,
        place: S.Place,
        field: []const u8,
        window: ?u64,
    ) !?uim.sim.Candidates {
        const shown: ?*Repo = if (window) |id| shown: {
            const tree = (world.core.windows.get(id) orelse break :shown null).workTree();
            break :shown world.find(tree orelse break :shown null);
        } else world.shownRepo();
        // The `path` of a form is a folder, where a repository is made or found; that of a
        // payload is a file of the repository.
        if (place == .form and eql(field, "path")) return .{ .bytes = &folders };
        // A row of the list of Edit Columns: the states the example names, one of none, one the
        // library refuses and none; the state it was, one of those, or one the settings name not.
        if (place == .form and place.form == .EditColumnsDialog) {
            if (eql(field, "name")) return .{ .bytes = &.{ "ready", "review", "doing", "Bad Name", "" } };
            if (eql(field, "was")) return .{ .bytes = &.{ "backlog", "ready", "in-progress", "review", "gone" } };
        }
        // Who the user is, in the forms that ask, and the name of a branch or a tag the user makes:
        // each now and then of one character.
        if (place == .form and eql(field, "name")) switch (place.form) {
            .WelcomeConfigureGit, .AppSettingsDialog => return .{ .bytes = &.{ "Ada Lovelace", "A", "" } },
            .CreateBranchDialog, .RenameBranchDialog, .CreateTagDialog => return .{ .bytes = &.{ "sample", "y" } },
            else => {},
        };
        // The branch a new repository starts on: the usual ones, one git takes as another name, and
        // none.
        if (place == .form and eql(field, "defaultBranch") and place.form == .AppSettingsDialog)
            return .{ .bytes = &.{ "main", "master", "my trunk", "" } };
        // The description of a new repository: none, one of one character, or more.
        if (place == .form and eql(field, "description") and place.form == .CreateRepositoryDialog)
            return .{ .bytes = &.{ "", "A", "sample" } };
        // The document of an issue's text (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md):
        // its blocks of every kind, opaque ones and a table's cells among them, at most two lists
        // or quotes deep, some naming a block read and some none, a cell in the header's row and
        // column, the next or one further, its column aligned any way; its runs of plain text, of
        // marks, of a trigger of the completion or of what is opaque, with a link now and then
        // (docs/adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md).
        if (place == .form and (place.form == .IssueForm or place.form == .NewIssueDialog)) {
            if (eql(field, "text")) return .{ .bytes = &document_texts };
            if (eql(field, "link") or eql(field, "language")) return .{ .bytes = &.{ "", "", "https://example.com" } };
            // A shell reports no reference: the read view alone names them (src/app/references.zig).
            if (eql(field, "refersTo")) return .{ .bytes = &.{""} };
            if (eql(field, "listDepth") or eql(field, "quoteDepth")) return .{ .int = &.{ 0, 0, 1, 2 } };
            if (eql(field, "level") or eql(field, "number") or eql(field, "readFrom"))
                return .{ .int = &.{ 0, 1, 2, 7 } };
            if (eql(field, "row") or eql(field, "column")) return .{ .int = &.{ 0, 0, 1, 3 } };
        }
        // The editor or the terminal of the settings: those installed, and one that is gone (ADR 0207).
        if (place == .form and eql(field, "program")) return .{ .bytes = &program_ids };
        // The text of the filter of the changed files: none, a text no path holds, and the start of
        // the name of a change, as it is and in capitals
        // (docs/adr/index.md#0153).
        if (eql(field, "filter")) {
            var texts: std.ArrayList([]const u8) = .empty;
            try texts.appendSlice(a, &.{ "", "no path holds this" });
            const changes: []const t.ChangedFile = if (shown) |repo| repo.changes.items else &.{};
            for (changes[0..@min(changes.len, 3)]) |change| {
                const name = std.fs.path.basename(change.path);
                const part = name[0..@min(name.len, 3)];
                try texts.append(a, part);
                try texts.append(a, try std.ascii.allocUpperString(a, part));
            }
            return .{ .bytes = texts.items };
        }
        // The search of the issues: none, a text no issue holds, a word of a title of the example's,
        // in capitals, and the start of an id, with a `#` before it
        // (docs/adr/0286-issues-are-an-area-of-the-window.md); of the history: a word of the
        // summaries the fake writes, in capitals, and the sha of HEAD's commit.
        if (eql(field, "search")) {
            var texts: std.ArrayList([]const u8) = .empty;
            try texts.appendSlice(a, &.{ "", "no issue holds this", "ROWS", "#a000", "COMMIT" });
            if (shown) |repo| if (tipOf(repo)) |sha| try texts.append(a, sha);
            return .{ .bytes = texts.items };
        }
        // An issue and a milestone are of those the window read, and one of none; the milestone,
        // the parent and the blockers of an issue too, the card a card of the board lands before,
        // and a field of a form that names none.
        const reading: ?*const Window = if (window) |id| world.core.windows.get(id) else world.model();
        const issues_read = (if (reading) |picked| picked.issues.get() else null) orelse t.Issues{};
        // A column of the board is one of a workflow state, done work's after them, or one past it.
        if (eql(field, "column")) {
            var places: std.ArrayList(i64) = .empty;
            for (0..issues_read.workflowStates.len + 2) |column| try places.append(a, @intCast(column));
            return .{ .int = places.items };
        }
        // A row of Edit Columns a row moved lands before: one of its rows, or one past them.
        if (eql(field, "beforeColumn")) {
            var rows: usize = 0;
            if (reading) |picked| if (picked.forms.get(.EditColumnsDialog)) |v| {
                if (v.columns) |columns| rows = columns.len;
            };
            var places: std.ArrayList(i64) = .empty;
            for (0..rows + 2) |row| try places.append(a, @intCast(row));
            return .{ .int = places.items };
        }
        const names_issue = eql(field, "issue") or eql(field, "parent") or eql(field, "blockedBy") or
            eql(field, "before");
        if (names_issue or eql(field, "milestone")) {
            var ids: std.ArrayList([]const u8) = .empty;
            if (names_issue) {
                for (issues_read.issues) |issue| try ids.append(a, issue.id);
            } else for (issues_read.milestones) |milestone| try ids.append(a, milestone.id);
            try ids.append(a, "no-such-id");
            if (place == .form and !eql(field, "blockedBy")) try ids.append(a, "");
            return .{ .bytes = ids.items };
        }
        // A label is one of those the window read, by its place, or a place past them; a new one
        // is named, or has a comma, which the library refuses.
        if (eql(field, "labels")) {
            var places: std.ArrayList(i64) = .empty;
            for (0..issues_read.labels.len + 1) |place_of| try places.append(a, @intCast(place_of));
            return .{ .int = places.items };
        }
        if (eql(field, "newLabels")) return .{ .bytes = &.{ "design", "ui", "a,b", " " } };
        // The title of an issue: none, one of one character, or more.
        if (place == .form and place.form == .NewIssueDialog and eql(field, "title"))
            return .{ .bytes = &.{ "", "A", "Rows show their labels" } };
        const repo = shown orelse {
            // Without a repository there is nothing of one to pick.
            for ([_][]const u8{ "from", "to" }) |n| if (eql(n, field)) return .{ .int = &.{} };
            const named = [_][]const u8{
                "path", "sha", "shas", "onto", "branch", "remote", "worktree", "repository", "tag",
            };
            for (named) |n| if (eql(n, field)) return .{ .bytes = &.{} };
            return null;
        };
        // A file of the commits selected in the history is one of the files they change, as the
        // history lists them, and the gutter of its diff is that of the commit selected.
        const selected: ?*const Window = if (window) |id| world.core.windows.get(id) else world.model();
        if (place == .payload and isCommitFileAction(place.payload)) if (selected) |of_window| {
            const shas = of_window.selection.commits.get() orelse &.{};
            if (eql(field, "sha")) return .{ .bytes = try a.dupe([]const u8, shas) };
            if (eql(field, "path")) return .{ .bytes = try world.filesOfCommits(a, shas) };
        };
        if (eql(field, "path")) {
            var paths: std.ArrayList([]const u8) = .empty;
            for (repo.changes.items) |change| try paths.append(a, change.path);
            for (repo.conflicts.items) |c| {
                if (!has(paths.items, c.path)) try paths.append(a, c.path);
            }
            // Undoing is offered on the rows of the files resolved too
            // (docs/adr/index.md#0173).
            if (place == .payload and place.payload == .@"conflict.undo") for (try resolvedOf(a, repo)) |path| {
                if (!has(paths.items, path)) try paths.append(a, path);
            };
            return .{ .bytes = paths.items };
        }
        const tips: []const []const u8 = if (tipOf(repo)) |tip| try a.dupe([]const u8, &.{tip}) else &.{};
        if (eql(field, "sha") or eql(field, "shas") or eql(field, "onto")) {
            const newest = try world.walk(a, tips, 0, 8);
            var shas: std.ArrayList([]const u8) = .empty;
            for (newest) |c| try shas.append(a, c.sha);
            // A commit of an issue's detail is one git found related to it, which may be past
            // the newest, or one it lists not (ADR 0286).
            if (place == .payload and place.payload == .@"issue.commit.select") if (selected) |of_window| {
                const held = of_window.issues_area.commits.get() orelse return .{ .bytes = shas.items };
                for (held.read.commits) |c| if (!has(shas.items, c.sha)) try shas.append(a, c.sha);
            };
            // The menu of a commit is of a row of the history, which a comparison or a branch not
            // checked out fills with commits HEAD may not reach.
            if (place == .payload and place.payload == .@"commit.contextMenu") if (selected) |of_window| {
                const listed = of_window.listedCommits();
                for (listed[0..@min(listed.len, 8)]) |c| if (!has(shas.items, c.sha)) try shas.append(a, c.sha);
            };
            return .{ .bytes = shas.items };
        }
        // A remote's branch is named by its remote and the name the remote gives it, as the last
        // fetch saw them (ADR 0215).
        if (eql(field, "remote")) {
            var names: std.ArrayList([]const u8) = .empty;
            for (repo.git.remotes.items) |link| try names.append(a, link.name);
            return .{ .bytes = names.items };
        }
        if (eql(field, "branch") and place == .payload and isRemoteBranchAction(place.payload)) {
            var names: std.ArrayList([]const u8) = .empty;
            for (repo.git.remotes.items) |link| for (link.tracking.items) |ref| {
                if (!has(names.items, ref.name)) try names.append(a, ref.name);
            };
            return .{ .bytes = names.items };
        }
        // The field of a comparison sends the name typed into it, which may be no branch's.
        if (eql(field, "branch") and place == .payload and place.payload == .@"compare.branch.select") {
            var names: std.ArrayList([]const u8) = .empty;
            try names.appendSlice(a, try refNames(a, repo.git.branches.items));
            try names.append(a, "no-such-branch");
            return .{ .bytes = names.items };
        }
        if (eql(field, "branch")) return .{ .bytes = try refNames(a, repo.git.branches.items) };
        if (eql(field, "repository")) return .{ .bytes = try a.dupe([]const u8, world.known.items) };
        // The worktrees of the repository, the main one first, the one that is open among them.
        if (eql(field, "worktree")) {
            const main = mainOf(repo);
            const all = try a.alloc([]const u8, main.worktrees.items.len + 1);
            all[0] = main.path;
            @memcpy(all[1..], main.worktrees.items);
            return .{ .bytes = all };
        }
        if (eql(field, "from")) return .{ .int = &.{ 1, 2 } };
        if (eql(field, "to")) return .{ .int = &.{ 3, 4 } };
        if (eql(field, "remoteUrl")) return .{ .bytes = &.{ demo_url, "" } };
        if (eql(field, "ignored")) return .{ .bytes = &.{ "*.txt\n", "" } };
        if (eql(field, "year")) return .{ .bytes = &.{ "2026", "", "soon" } };
        // The tags of the newest commits, and one no commit has.
        if (eql(field, "tag")) {
            var tags: std.ArrayList([]const u8) = .empty;
            for (try world.walk(a, tips, 0, 8)) |c| {
                for (repo.git.tags.items) |tag| if (eql(tag.sha, c.sha)) try tags.append(a, tag.name);
            }
            try tags.append(a, "v0.0");
            return .{ .bytes = tags.items };
        }
        if (eql(field, "email")) return .{ .bytes = &.{ "ada@example.com", "not an email", "" } };
        // The person whose commits the history shows: the authors of the world's commits, one in
        // other letters, one who wrote none, and none.
        if (eql(field, "author")) return .{ .bytes = &.{
            author.email, other_author.email, "GRACE@example.com", "nobody@example.com", "",
        } };
        return null;
    }

    /// The newest `count` commits of the history of HEAD of `repo` as a status reads them, in `a`:
    /// each with its tags, and pushed where a branch of a remote reaches it, as the last fetch saw
    /// them (`StatusRead.commits`).
    pub fn headCommits(
        world: *const World,
        a: Allocator,
        repo: *const Repo,
        count: u32,
        order: t.CommitOrder,
    ) ![]const t.CommitInfo {
        const tips: []const []const u8 = if (tipOf(repo)) |sha| try a.dupe([]const u8, &.{sha}) else &.{};
        const log = try world.walkIn(a, tips, 0, count, order);
        const pushed = try world.reach(a, try world.trackingTips(a, repo.git));
        const commits = try a.alloc(t.CommitInfo, log.len);
        for (commits, log) |*info, c| info.* = try repo_file.infoOf(a, repo.git, c, pushed.has(c));
        return commits;
    }

    /// The status of `repo` as git reads it now, for a check: the world stays as it is, and a status
    /// taken since no hook changed a repository is taken once.
    fn seenStatus(world: *World, repo: *Repo) !Seen {
        world.seenSince();
        for (world.seen.items) |seen| if (seen.repo == repo) return seen;
        const a = world.seen_arena.allocator();
        const seen: Seen = .{
            .repo = repo,
            .status = try world.snapshot(a, repo, world.version),
            .pushed = try world.reach(a, try world.trackingTips(a, repo.git)),
        };
        try world.seen.append(a, seen);
        return seen;
    }

    /// What `check` took of the repositories is let go of where a hook changed one since.
    fn seenSince(world: *World) void {
        if (world.seen_at == world.changes) return;
        world.seen = .empty;
        world.seen_diffs = .empty;
        _ = world.seen_arena.reset(.retain_capacity);
        world.seen_at = world.changes;
    }

    /// The diff of `repo` that `request` asks for as git gives it now, for a check, as
    /// `seenStatus` takes a status; null where the fake fails it.
    fn seenDiff(world: *World, repo: *Repo, request: t.DiffRequest) !?t.LoadedDiff {
        world.seenSince();
        const key = commands_file.diffKey(request);
        for (world.seen_diffs.items) |seen| if (seen.repo == repo and seen.key == key) return seen.diff;
        const a = world.seen_arena.allocator();
        // What a failure says is the world's, as an effect's is: it is kept and put back.
        const cause = world.cause;
        const failed_with = world.failed_with;
        const refused = world.refused;
        const diff = world.diffOf(a, repo, request) catch |e| switch (e) {
            error.Failed, error.Rejected => null,
            else => |other| return other,
        };
        world.cause = cause;
        world.failed_with = failed_with;
        world.refused = refused;
        try world.seen_diffs.append(a, .{ .repo = repo, .key = key, .diff = diff });
        return diff;
    }

    /// The world hears how an effect of the call `call` of `subject` asked with `request` ended:
    /// with `result`, or failed where it is null, by the fake or by the simulator. Of a read a view
    /// keeps while a read after it fails, the first page of a branch's history and a comparison, it
    /// keeps each read with its call and every answer given (`reads`), which `check` holds what is
    /// shown to; of a diff, what each git gave was asked for (`heardDiff`).
    pub fn heard(
        world: *World,
        comptime effect: M.Effect,
        call: u64,
        subject: ?t.Subject,
        request: M.RequestOf(effect),
        result: ?M.ResultOf(effect),
    ) !void {
        const tree = (subject orelse return).repository orelse return;
        if (effect == .@"Git.Diff") return world.heardDiff(tree, request, result);
        const asked: Asked, const answer: ?Answer = switch (effect) {
            .@"Git.Log" => if (request.offset == 0 and !request.searches() and
                std.mem.startsWith(u8, request.from, "refs/")) .{
                .{ .log = request.from },
                if (result) |page| .{
                    .key = commitsKey(page.commits),
                    .len = page.commits.len,
                    .total = page.total,
                    .head = listedKey(firstPage(page.commits)),
                } else null,
            } else return,
            .@"Git.Compare" => .{
                .{ .compare = request.branch },
                if (result) |sides| .{
                    .key = comparedKey(sides.ahead, sides.behind),
                    .ahead = .{ .len = sides.ahead.len, .head = listedKey(firstPage(sides.ahead)) },
                    .behind = .{ .len = sides.behind.len, .head = listedKey(firstPage(sides.behind)) },
                } else null,
            },
            else => return,
        };
        const a = world.w();
        const key = readKey(tree, asked);
        const read = try world.reads.getOrPut(a, key);
        if (!read.found_existing) read.value_ptr.* = .empty;
        const given = try world.answers.getOrPut(a, key);
        if (!given.found_existing) given.value_ptr.* = .empty;
        const counted: ?Answer = if (answer) |given_now| counted: {
            world.heard_count += 1;
            var counted = given_now;
            counted.at = world.heard_count;
            try given.value_ptr.append(a, counted);
            break :counted counted;
        } else null;
        try read.value_ptr.append(a, .{ .call = call, .answer = counted });
    }

    /// The answers git gave of what `key` asks that a view may show since the picture the last
    /// property of a step saw: those counted past the last such step with nothing in flight.
    fn answersSince(world: *const World, key: u64) []const Answer {
        const given = (world.answers.get(key) orelse return &.{}).items;
        for (given, 0..) |answer, i| if (answer.at > world.delivered_at) return given[i..];
        return &.{};
    }

    /// A newer call of its operation and its working tree replaced the call `call` while an effect
    /// of it was in flight: the runtime hands the outcome of that effect to nobody.
    pub fn replaced(world: *World, call: u64) !void {
        try world.superseded.put(world.w(), call, {});
    }

    /// Whether the app core may get what the call `call` read: not where a newer call of its
    /// operation and its working tree replaced it while the read was in flight (`replaced`).
    fn reaches(world: *const World, call: u64) bool {
        return !world.superseded.contains(call);
    }

    /// The newest read of what `key` asks whose outcome the app core may get, null for none.
    fn newestRead(world: *const World, key: u64) ?*const Read {
        const heard_reads = (world.reads.getPtr(key) orelse return null).items;
        var i = heard_reads.len;
        while (i > 0) {
            i -= 1;
            if (world.reaches(heard_reads[i].call)) return &heard_reads[i];
        }
        return null;
    }

    /// The number of what a read asked of the working tree `tree`.
    pub fn readKey(tree: []const u8, asked: Asked) u64 {
        var h: std.hash.Wyhash = .init(0);
        uim.typed.hash(&h, .{ tree, asked });
        return h.final();
    }

    /// A read of the diff `request` asked of the working tree `tree` ended: with `result`, or
    /// failed where it is null. The world keeps what each diff git gave was asked for, and when git
    /// last answered for whose diff, hiding white space or not.
    fn heardDiff(world: *World, tree: []const u8, request: t.DiffRequest, result: ?t.LoadedDiff) !void {
        world.diff_reads += 1;
        const diff = result orelse return;
        const a = world.w();
        const of = request.of();
        try world.diffs_answered.put(a, diffGivenKey(tree, of, request.hideWhitespace, diff), {});
        try world.diff_answered_at.put(a, diffAskedKey(tree, of, request.hideWhitespace), world.diff_reads);
        const path = of.path() orelse return;
        try world.diffs_since.append(a, .{ .path = try a.dupe(u8, path), .diff = uim.typed.clone(a, diff) });
    }

    /// The number of a read of the diff of `of` in the working tree `tree`, hiding white space
    /// where `hidden` says, of whatever extent.
    fn diffAskedKey(tree: []const u8, of: t.DiffOf, hidden: bool) u64 {
        var h: std.hash.Wyhash = .init(0);
        uim.typed.hash(&h, .{ tree, of, hidden });
        return h.final();
    }

    /// The number of the diff `diff` git gave for such a read.
    fn diffGivenKey(tree: []const u8, of: t.DiffOf, hidden: bool, diff: t.LoadedDiff) u64 {
        var h: std.hash.Wyhash = .init(0);
        uim.typed.hash(&h, .{ tree, of, hidden, commands_file.diffKey(diff) });
        return h.final();
    }

    /// The check sees whether the model hides white space: where it changed since the check last
    /// saw it, the reads heard so far were asked before.
    fn seeWhitespace(world: *World, hidden: bool) void {
        if (hidden == world.hides_whitespace) return;
        world.hides_whitespace = hidden;
        world.whitespace_since = world.diff_reads;
    }

    /// The answer a view that shows what `key` asks shows once nothing is in flight: that of the
    /// newest read whose outcome the app core may get, where it succeeded; none where git was never
    /// asked or never answered; and null where that read failed, where the property of a step holds
    /// the view to what it showed before (`checkStep`). A read of a call a newer one replaced
    /// reaches no view (`reaches`).
    pub fn mayShow(world: *const World, key: u64) ?[]const Answer {
        const newest = world.newestRead(key) orelse return &.{};
        if (newest.answer) |*answer| return answer[0..1];
        return null;
    }

    /// GitDesk's properties of a step, from the picture `before` the check before saw to `after`,
    /// in each window whose main view shows the same of the same working tree in both: the history
    /// of a branch not checked out, with no search shown, lists what it listed before, or a first
    /// page git gave since; a comparison shows both sides as before, or as git gave them since; and
    /// the diff a main view shows is the one it showed before, or one git gave since. "Since" is
    /// since the last step that saw nothing in flight (`quiet`): an answer git gave before a
    /// picture may reach the core after it. What a window showed is read of the app core as the
    /// step sees each picture.
    pub fn checkStep(
        world: *World,
        quiet: bool,
        before: *const Rt.Shown,
        after: *const Rt.Shown,
        problems: *uim.sim.Problems,
    ) !void {
        const a = problems.arena;
        const Now = struct { id: u64, showing: Showing };
        var now: std.ArrayList(Now) = .empty;
        for (after.windows) |*window| {
            if (window.kind != .Repository or window.stack.len == 0) continue;
            const app = world.core.windows.get(window.id) orelse continue;
            const showing = showingOf(a, app, window) orelse continue;
            try now.append(a, .{ .id = window.id, .showing = showing });
            const was = world.showing.get(window.id) orelse continue;
            const old = before.window(window.id) orelse continue;
            if (old.stack.len == 0 or was.main != showing.main or was.tree != showing.tree) continue;
            var said: uim.sim.Problems = .{ .arena = a };
            if (showing.list) |list| if (std.meta.eql(was.list, showing.list))
                try world.stepList(list, old, window, &said);
            try world.stepDiff(old, window, &said);
            for (said.list.items) |problem|
                try problems.add("in the window {t} #{d}: {s}", .{ window.kind, window.id, problem });
        }
        world.showing.clearRetainingCapacity();
        for (now.items) |n| try world.showing.put(world.w(), n.id, n.showing);
        if (!quiet) return;
        world.delivered_at = world.heard_count;
        world.diffs_since.clearRetainingCapacity();
    }

    /// What the main view of `window` shows, as the app core `app` of it holds it now. While a
    /// search or a file's history is shown, the history lists what it found, which its own
    /// invariant holds to git's log (`checkSearch`): no list of a branch or a comparison.
    fn showingOf(a: Allocator, app: *const Window, window: *const Rt.OpenWindow) ?Showing {
        const tree = app.workTree() orelse return null;
        const compared = if (app.history.comparing) app.history.compare_branch.get() else null;
        const list: ?Listed = if (app.searching())
            null
        else if (app.showsOther())
            .{ .other = readKey(tree, .{ .log = app.shownRef(a).? }) }
        else if (compared) |branch|
            .{ .compare = readKey(tree, .{ .compare = branch }) }
        else
            null;
        return .{ .main = window.stack[0].view, .tree = std.hash.Wyhash.hash(0, tree), .list = list };
    }

    /// The history's list of `list`, a branch not checked out or a comparison, from the window
    /// `old` to `new`: as before, or as git gave it since.
    fn stepList(
        world: *const World,
        list: Listed,
        old: *const Rt.OpenWindow,
        new: *const Rt.OpenWindow,
        problems: *uim.sim.Problems,
    ) !void {
        const a = problems.arena;
        const texts = gitdesk_app.texts;
        const was = old.stack[0].modelOf(.HistoryView) orelse return;
        const is = new.stack[0].modelOf(.HistoryView) orelse return;
        const was_list = was.commits orelse return;
        const is_list = is.commits orelse return;
        const same = listedKey(is_list.items) == listedKey(was_list.items);
        switch (list) {
            .other => |key| {
                if (same and eql(is.commitsLabel, was.commitsLabel)) return;
                for (world.answersSince(key)) |answer| {
                    if (listedKey(is_list.items) == answer.head and
                        eql(is.commitsLabel, texts.commitCount(a, answer.total))) return;
                }
                try problems.add(
                    "the history of {s} lists {s}, and listed {s} before; git gave no such first page of it since",
                    .{ is.title, is.commitsLabel, was.commitsLabel },
                );
            },
            .compare => |key| {
                const was_sides = was.compare orelse return;
                const is_sides = is.compare orelse return;
                const labels = optionalEql(is_sides.aheadLabel, was_sides.aheadLabel) and
                    optionalEql(is_sides.behindLabel, was_sides.behindLabel);
                if (labels and (same or is_sides.tab != was_sides.tab)) return;
                for (world.answersSince(key)) |answer| {
                    const side = if (is_sides.tab == .ahead) answer.ahead else answer.behind;
                    if (optionalEql(is_sides.aheadLabel, texts.compareTab(a, .ahead, answer.ahead.len)) and
                        optionalEql(is_sides.behindLabel, texts.compareTab(a, .behind, answer.behind.len)) and
                        listedKey(is_list.items) == side.head) return;
                }
                try problems.add("the comparison with {?s} shows {?s} and {?s}, and showed {?s} and {?s} before; " ++
                    "git gave no such sides since", .{
                    is_sides.compareBranch, is_sides.aheadLabel,   is_sides.behindLabel,
                    was_sides.aheadLabel,   was_sides.behindLabel,
                });
            },
        }
    }

    /// The diff the main view shows, from the window `old` to `new`: the one it showed before, or
    /// one git gave since, row for row as git gave it.
    fn stepDiff(
        world: *const World,
        old: *const Rt.OpenWindow,
        new: *const Rt.OpenWindow,
        problems: *uim.sim.Problems,
    ) !void {
        const was = diffShown(&old.stack[0]) orelse return;
        const is = diffShown(&new.stack[0]) orelse return;
        if (sameDiffRows(was, is)) return;
        for (world.diffs_since.items) |given| {
            if (!eql(given.path, is.path) or gitdesk_app.diffs.rowCount(given.diff.hunks) != is.lines.total) continue;
            var differs: uim.sim.Problems = .{ .arena = problems.arena };
            for (is.lines.items) |row| try checkRow(given.diff.hunks, row, &differs);
            if (differs.list.items.len == 0) return;
        }
        try problems.add("the diff of {s} shows {d} rows, and showed {d} of {s} before; git gave no such diff since", .{
            is.path, is.lines.total, was.lines.total, was.path,
        });
    }

    /// GitDesk's invariants: those about the live state, and those that need the world.
    /// The saved state names the working tree the window checked shows, with nothing in flight:
    /// its repository, which it knows, and the worktree open in it
    /// (docs/adr/index.md#0138).
    fn checkSaved(world: *World, problems: *uim.sim.Problems) !void {
        const app = world.app;
        const current = app.current.get() orelse return;
        if (!has(world.known.items, current))
            return problems.add("a window shows {s}, and the saved state doesn't know it", .{current});
        const saved_worktree = for (world.open_worktrees.items) |open| {
            if (eql(open.repository, current)) break open.worktree;
        } else null;
        if (!gitdesk_app.optionalEql(saved_worktree, app.worktree.get()))
            try problems.add("the saved state names {?s} open in {s}, and the core shows {?s}", .{
                saved_worktree, current, app.worktree.get(),
            });
    }

    /// Once nothing is in flight, the toolbar names the repository open by the alias the saved state
    /// holds of it, and by the last part of its path where it holds none, as after the alias was
    /// removed (docs/adr/index.md#0172).
    fn checkSavedName(world: *World, main: *const Rt.OpenView, problems: *uim.sim.Problems) !void {
        const said = switch (main.view_model) {
            inline .ChangesView, .HistoryView, .StashView => |of_view| of_view.chrome.repository,
            else => return,
        };
        const open = world.app.current.get() orelse return;
        const named = said orelse return;
        const saved = for (world.aliases.items) |alias| {
            if (eql(alias.repository, open)) break alias.alias;
        } else gitdesk_app.forms.lastPart(open);
        if (!eql(named, saved))
            try problems.add("the toolbar names {s} {s}, and the saved state names it {s}", .{ open, named, saved });
    }

    /// With nothing in flight, diffs are shown as the saved state keeps it: the core's settings,
    /// the diff settings' popover and a diff shown. A start that couldn't read the saved state
    /// holds the defaults, which a saved state nothing wrote holds too. It holds while a window
    /// closes or the app quits too: a save of the diff settings whose write ran hears it, which it
    /// takes into the core (test/journey_windows.zig, "a save of the diff settings whose window
    /// closes shows diffs as it saved, and reads no status").
    fn checkDiffSettings(world: *const World, shown: *const Rt.OpenWindow, problems: *uim.sim.Problems) !void {
        const shared = world.app.shared;
        const saved = world.diff;
        if (shared.layout != saved.layout or shared.hide_whitespace != saved.hideWhitespace)
            try problems.add("diffs are shown {t}, hiding white space {}, and the saved state says {t}, {}", .{
                shared.layout, shared.hide_whitespace, saved.layout, saved.hideWhitespace,
            });
        for (shown.stack) |*open| switch (open.view_model) {
            .DiffSettingsPopover => |popover| {
                for (popover.layouts) |choice| if (choice.selected != (choice.layout == saved.layout))
                    try problems.add("the diff settings mark {t} {}, and diffs are shown {t}", .{
                        choice.layout, choice.selected, saved.layout,
                    });
                if (popover.hideWhitespace != saved.hideWhitespace)
                    try problems.add("the diff settings say white space is hidden: {}", .{popover.hideWhitespace});
            },
            inline .ChangesView, .HistoryView, .StashView => |main| switch (main.diff) {
                .lines => |diff| if (diff.layout != saved.layout)
                    try problems.add("a diff is shown {t}, and the saved state says {t}", .{
                        diff.layout,
                        saved.layout,
                    }),
                else => {},
            },
            else => {},
        };
    }

    /// The filter of the changed files (docs/adr/index.md#0153): a
    /// conflicted file shows; any other shows where it passes each kind of options, none of whose
    /// options is on or one of those that are holds for it, and its path holds the text, whatever
    /// the case of its letters. A file of the working tree that is selected shows. The filter hides
    /// every file while there is a change and none shows, one as much as many, which the live state
    /// `state` says, and the changes view of `shown` but in a window that closes or quits with the
    /// app (`ending`), which shows what it showed before its last call ended.
    fn checkFilter(
        app: *const Window,
        state: t.WindowState,
        shown: *const Rt.OpenWindow,
        ending: bool,
        problems: *uim.sim.Problems,
    ) !void {
        const s = app.st();
        const filter = app.filterText();
        const on = app.filter.options;
        var shows_one = false;
        for (s.changes) |change| {
            const included = app.inclusionOf(change.path) != .none;
            const by_inclusion = !(on.contains(.included) or on.contains(.excluded)) or
                on.contains(if (included) .included else .excluded);
            // A file conflicted or resolved is of no kind of the options, and always shows.
            const of_kind: ?t.FilterOption = switch (rowKind(s, change)) {
                .new => .new,
                .modified => .modified,
                .deleted => .deleted,
                .conflicted, .resolved => null,
            };
            const by_kind = !(on.contains(.new) or on.contains(.modified) or on.contains(.deleted)) or
                (if (of_kind) |kind| on.contains(kind) else false);
            const expected = of_kind == null or
                (by_inclusion and by_kind and holdsIgnoringCase(change.path, filter));
            if (app.shows(change) != expected) try problems.add("{s} shows: {}, and the filter {s} with {} says {}", .{
                change.path, !expected, filter, on.count(), expected,
            });
            shows_one = shows_one or expected;
        }
        const hides_every = s.changes.len != 0 and !shows_one;
        if (state.filter.hidesEveryFile != hides_every) try problems.add(
            "the filter hides every one of {d} changed files: {}, and the live state says {}",
            .{ s.changes.len, hides_every, state.filter.hidesEveryFile },
        );
        if (!ending) if (shown.modelOf(.ChangesView)) |changes| if ((changes.filterHidesAll != null) != hides_every)
            try problems.add("the filter hides every one of {d} changed files: {}, and the changes view says {?s}", .{
                s.changes.len, hides_every, changes.filterHidesAll,
            });
        if (app.selection.file_of == .working) if (app.selection.file.get()) |path| {
            if (app.hides(path)) try problems.add("{s} is selected, and the filter hides it", .{path});
        };
    }

    /// `quiet` says that nothing is in flight, `settled` that
    /// the core got every message the simulator sent, the time a run posted among them, `ending`
    /// that the window closes, or quits with the app, `shown`
    /// is the one window as the last event shows it, with a view open, and `running` the calls in
    /// flight it lists, `state` is the live state as the runtime publishes it, and `calls` are the
    /// calls the runtime holds, with the requests they were made with. `rt` is the runtime, which
    /// a long list of a view is read from as a shell reads it.
    pub fn check(
        world: *World,
        quiet: bool,
        delivered: Delivered,
        ending: bool,
        shown: *const Rt.OpenWindow,
        running: []const Rt.Entry,
        state: t.WindowState,
        calls: []const Rt.InTurn,
        rt: *Rt,
        problems: *uim.sim.Problems,
    ) !void {
        world.app = world.core.ofId(shown.id);
        const app = world.app;
        try invariants.check(state, shown.top().?.view, ending, problems);

        const shown_status = app.status.get();
        if (shown_status) |s| {
            const of = s.repository orelse "";
            const current = app.workTree() orelse "no repository";
            if (!eql(of, current)) try problems.add("the status of {s} is shown for {s}", .{ of, current });
        }

        if (app.notice.get()) |failure| {
            if (failure.err.name == .Internal or failure.err.name == .@"Result.Invalid")
                try problems.add("a notice reports {t} of {t}: {s}", .{
                    failure.err.name, failure.op, failure.err.cause,
                });
        }
        if (shown.@"error") |err| if (err.name == .Internal or err.name == .@"Result.Invalid")
            try problems.add("{t} is shown: {s}", .{ err.name, err.cause });
        // A failure whose cause lasts is said in the app core's words, in a dialog and in a notice
        // alike (docs/adr/index.md#0165): they say what ends it, or, of a command that talks to a
        // remote, that it failed and what git said of why.
        const Told = struct { name: M.Error, cause: []const u8 };
        const told: [2]?Told = .{
            if (shown.@"error") |err| .{ .name = err.name, .cause = err.cause } else null,
            if (app.notice.get()) |failure| .{ .name = failure.err.name, .cause = failure.err.cause } else null,
        };
        for (told) |maybe| if (maybe) |err| if (gitdesk_app.texts.lasts(err.name)) {
            if (err.name == .@"Remote.Failed") {
                const said = std.mem.find(u8, err.cause, " failed. Git said: ") != null or
                    std.mem.find(u8, err.cause, " failed, and git said nothing of why.") != null;
                if (!said) try problems.add("{t} is said without git's words: {s}", .{ err.name, err.cause });
            } else if (std.mem.find(u8, err.cause, "Until ") == null)
                try problems.add("{t} is said without what ends it: {s}", .{ err.name, err.cause });
        };
        // A file the next commit includes in part is a change whose lines can be picked, is not left
        // out, and has some lines picked and some not.
        for (app.partialFiles()) |file| {
            if (!app.linesOfFileCanBePicked(file.path) or app.isExcluded(file.path))
                try problems.add("{s} is included in part, and its lines can't be picked", .{file.path});
            const all = gitdesk_app.lines.inclusionOfAll(problems.arena, file.hunks, file.picks);
            if (all != .some)
                try problems.add("{s} is included in part, and {t} of its lines are", .{ file.path, all });
        }
        try checkFilter(app, state, shown, ending, problems);
        try checkCommitOptions(app, shown, calls, problems);
        // The commits loaded and those of each side of the comparison are found where they are.
        if (!app.commitListsAgree()) try problems.add("a commit of the history is not found where it is", .{});
        // A shell's busy overlay says what the event says a call is doing.
        for (running) |call| if (call.doing.len == 0)
            try problems.add("{t} is in flight, and the app core has no words for what it is doing", .{call.op});
        // The model's time is set by `minute` and by nothing else: once the core got every message,
        // it is the newest the world gave where that reached the core, and the one it held or one
        // the world gave since otherwise.
        if (delivered != .waiting and !world.holdTime(app.shared.now, delivered == .newest)) {
            const last = world.given_times.getLastOrNull() orelse world.held_time;
            try problems.add("the model's time is {d} ms, and the world gave {d} ms last", .{ app.shared.now, last });
        }
        // Each open view is held to the world, a main view under a dialog, a popover or a menu as
        // the top one: it is on screen, and its entry is what a shell draws it from. An app that
        // has finished shows what it showed before its last call ended, and the model went on.
        if (!ending) for (shown.stack) |*open| try checkTimes(open.view_model, app, problems);
        try checkRepositoryName(app, &shown.stack[0], ending, problems);
        // The commit form says it amends while amend mode is on, and only then, but in a window that
        // is going, which shows what it showed before its last call ended.
        if (!ending) if (shown.modelOf(.ChangesView)) |changes| if ((changes.amending != null) != app.amending())
            try problems.add("amend mode is {}, and the commit form says {?s}", .{ app.amending(), changes.amending });
        // Amend mode amends HEAD as the status held names it, and lasts while no conflict waits.
        if (app.amends.get()) |sha| if (app.status.get()) |s| {
            const head = if (s.commits.len != 0) s.commits[0].sha else "none";
            if (!std.mem.eql(u8, head, sha) or s.operation != null or s.conflicts.len != 0)
                try problems.add("amend mode amends {s}, and the status names HEAD {s}, {?t} waiting", .{
                    sha, head, s.operation,
                });
        };

        if (!ending) try checkCreatedBranch(app, shown, calls, problems);
        world.seeWhitespace(app.shared.hide_whitespace);

        if (!quiet) return;
        try world.checkDiffSettings(shown, problems);
        // Until the app's state has loaded, the core knows no repository.
        if (shown.stack[0].view == .StartErrorView) return;
        // A window that is going shows what it showed, whatever a call that stops saved.
        if (!ending) {
            try world.checkSaved(problems);
            try world.checkSavedName(&shown.stack[0], problems);
        }
        const mine_path = app.workTree() orelse return;
        // The repository the core shows is one on disk, and its status is that of the repository.
        const theirs = world.find(mine_path) orelse
            return problems.add("nothing is in flight, but {s} is current and not a repository", .{mine_path});
        const mine = shown_status orelse return;
        // The core holds a status from before the repository last changed only where the status
        // after a command couldn't be read, which it says
        // (docs/adr/index.md#0137). Where no status was read since the last change, the core holds
        // an older one, and says it is unread where the read after a command in it failed: no
        // read may come after one the user stopped, nor after a change it has no call of.
        const read_at = theirs.read_at orelse {
            if (theirs.after_command == .failed and !app.status_unread) try problems.add(
                "the status of {s} couldn't be read after a command, and the core doesn't say so",
                .{mine_path},
            );
            return;
        };
        if (mine.version < read_at) {
            if (!app.status_unread) try problems.add(
                "the status of {s} is from before it changed, and the core doesn't say so",
                .{mine_path},
            );
            return;
        }
        const seen = try world.seenStatus(theirs);
        var fresh = seen.status;
        // A status lists HEAD's first page in the order it was read in, which the window's history
        // took from the options of its last read.
        if (mine.order != fresh.order) {
            fresh.order = mine.order;
            fresh.commits = try world.headCommits(world.seen_arena.allocator(), theirs, t.page_size, mine.order);
        }
        // Every field of the status but its number: one read is all of it.
        inline for (@typeInfo(t.Status).@"struct".field_names) |field| {
            if (comptime eql(field, "version")) continue;
            // The tags that wait for a push are the model's: it counts those the repository has,
            // and a read names those it lacks of those it was asked about (ADR 0253).
            if (comptime eql(field, "goneTags")) continue;
            // So are the branches pinned, of which a read names those the repository lacks (ADR 0293).
            if (comptime eql(field, "gonePinned")) continue;
            if (comptime eql(field, "unpushedTags")) {
                var held: u32 = 0;
                for (app.tagsWaiting()) |tag| if (refIn(theirs.git.tags.items, tag) != null) {
                    held += 1;
                };
                if (mine.unpushedTags != held) try problems.add(
                    "the core counts {d} tags that wait for a push, and the repository has {d} of them",
                    .{ mine.unpushedTags, held },
                );
                continue;
            }
            if (!uim.typed.eql(@field(mine, field), @field(fresh, field))) try problems.add(
                "nothing is in flight, but the core's status differs from the repository in " ++ field,
                .{},
            );
        }
        // What the views draw of the repository is what it holds (docs/architecture-simulation.md).
        try checkViews(world, shown, seen, rt, problems);
        try checkDiff(world, shown, theirs, rt, problems);
        // The conflicts dialog lists the files git holds the conflict of, a row each under the
        // conflicted ones, and no file twice
        // (docs/adr/index.md#0173).
        if (shown.modelOf(.ConflictsDialog)) |dialog| try checkResolvedRows(dialog, fresh, problems);
        if (shown.top().?.view == .ConflictsDialog) try checkContinueAtEdit(shown, fresh, problems);
        try checkPatchNotApplied(shown, fresh, problems);
    }
};

/// A branch just created is held for the checkout that follows it, and no longer: while a checkout
/// of the window `app` is held by the runtime, or the dialog that asks how a checkout treats the
/// changes is open, whose checkout may be tried again, or the one that asks to overwrite the
/// branch's stash for it (ADR 0247). Held after, Branch › Check Out would check it out in place of
/// the branch the history shows. `calls` are the calls the runtime holds.
fn checkCreatedBranch(
    app: *const Window,
    shown: *const Rt.OpenWindow,
    calls: []const Rt.InTurn,
    problems: *uim.sim.Problems,
) !void {
    const created = app.created_branch.get() orelse return;
    for (shown.stack) |*open| switch (open.view) {
        .SwitchBranchDialog, .ConfirmOverwriteStashDialog => return,
        else => {},
    };
    for (calls) |held| {
        const of = held.request.call.window orelse continue;
        if (of.id != app.id) continue;
        switch (held.request.request) {
            .@"Op.CheckoutBranch", .@"Op.StashAndCheckout" => return,
            else => {},
        }
    }
    try problems.add("{s} is held as the branch just created, and no checkout of it runs", .{created});
}

/// What the main view draws of the repository is what it holds, once nothing is in flight and the
/// core read its status since it last changed. `seen` is the repository as git reads it now, and
/// the model of the window decides what is shown: the area, the branch the history shows, a
/// comparison, the filter. Of a main view under a dialog, a menu or a popover as of one on top.
/// The core's status was held equal to `seen.status` before: what a view draws is held to the
/// repository itself where the world can say it apart from the status, as the branch checked out,
/// the history's title and which commits a remote has; the rest, as the sidebar and the stash, is
/// held to the status, which holds the view models to it alone.
fn checkViews(
    world: *const World,
    shown: *const Rt.OpenWindow,
    seen: World.Seen,
    rt: *Rt,
    problems: *uim.sim.Problems,
) !void {
    const app = world.app;
    const fresh = seen.status;
    switch (shown.stack[0].view_model) {
        inline .ChangesView, .HistoryView, .StashView, .IssuesView => |model, view| {
            // What HEAD is on, the branch it names, and the remote's button.
            const tip = repo_file.tipStateOf(seen.repo);
            if (fresh.tip != tip)
                try problems.add("the status says HEAD is on {t}, and it is on {t}", .{ fresh.tip, tip });
            const named = if (tip == .detached) "" else seen.repo.branch;
            if (!eql(fresh.branch, named))
                try problems.add("the status names the branch {s}, and {s} is checked out", .{
                    fresh.branch, named,
                });
            const has_remote = seen.repo.git.remotes.items.len != 0;
            if (model.chrome.remote.hasMenu != has_remote)
                try problems.add("the remote's button has a menu: {}, and a remote: {}", .{
                    model.chrome.remote.hasMenu, has_remote,
                });
            try checkSidebar(app, model.chrome.sidebar, fresh, problems);
            switch (view) {
                .ChangesView => try checkChangesView(app, model, fresh, problems),
                .HistoryView => try checkHistoryView(world, model, seen, rt, shown.id, problems),
                .StashView => {
                    const files = model.files orelse &.{};
                    if (files.len != fresh.stashFiles.len)
                        return problems.add("the stash view lists {d} files, and the stash holds {d}", .{
                            files.len, fresh.stashFiles.len,
                        });
                    for (files, fresh.stashFiles) |row, file| if (!eql(row.path, file.path) or row.kind != file.kind)
                        try problems.add("the stash view lists {s} {t}, and the stash holds {s} {t}", .{
                            row.path, row.kind, file.path, file.kind,
                        });
                },
                .IssuesView => try checkIssuesView(world, app, model, seen.repo, problems),
                else => comptime unreachable,
            }
        },
        else => {},
    }
}

/// The diff the main view shows is one git gave of the file it names: what the fake answers now
/// for what the core asked for last, or a diff the fake gave before, as one the core keeps where
/// reading it again after a command failed. Its rows, in either layout, are the header of each of
/// its hunks and its lines, each of the kind, the text and the numbers git gave it, and where it
/// has none, the view says why: a binary, a patch too long to read, white space hidden of a file
/// that changes nothing else, or no lines; the history shows none while it doesn't list every
/// commit selected. The history lists the files of the commits selected as git does, and their
/// diff without a file names them; it marks those commits selected, and no other.
/// The diff shown was asked for as the view shows what is selected: the file its row marks, of
/// the working tree in the changes, of the stash in the stash, and of the commits the history
/// marks, of the tab of a comparison shown among them, in the history. git gave it for that file,
/// and for white space hidden as the model hides it, where git answered such a read since the
/// model last hid or showed it; else for white space either way, as a diff whose read after the
/// change failed is kept as it was.
fn checkDiff(world: *World, shown: *const Rt.OpenWindow, repo: *Repo, rt: *Rt, problems: *uim.sim.Problems) !void {
    const app = world.app;
    if (shown.stack[0].modelOf(.HistoryView)) |history| if (history.files) |files| {
        const shas = app.selection.commits.get() orelse
            return problems.add("the history lists files of no commit", .{});
        if (try markedCommits(problems.arena, rt, shown.id, history)) |marked| if (!sameShas(marked, shas))
            try problems.add("the history marks {d} commits selected, and lists the files of {d}", .{
                marked.len, shas.len,
            });
        const listed = world.filesBetween(problems.arena, shas) catch |e| switch (e) {
            error.Failed, error.Rejected => return problems.add("the history lists files of no commit of git's", .{}),
            else => |other| return other,
        };
        if (files.len != listed.len) try problems.add("the history lists {d} files of the commits, and git {d}", .{
            files.len, listed.len,
        }) else for (files, listed) |row, file| if (!eql(row.path, file.path) or row.kind != file.kind)
            try problems.add("the history lists {s} {t} of the commits, and git {s} {t}", .{
                row.path, row.kind, file.path, file.kind,
            });
    };
    const of = app.diffShownOf() orelse return;
    const loaded = app.selection.diff.get() orelse return;
    const asked = app.selection.asked.get() orelse return;
    const path = asked.of().path() orelse return;
    const fresh = try world.seenDiff(repo, asked);
    const given = if (fresh) |diff| commands_file.diffKey(diff) == commands_file.diffKey(loaded) else false;
    if (!given and !world.diffs_given.contains(commands_file.diffKey(loaded)))
        return problems.add("the diff of {s} shown is none git gave", .{path});
    const area: t.DiffArea = switch (shown.stack[0].view_model) {
        inline .ChangesView, .HistoryView, .StashView => |model, view| area: {
            const shows: gitdesk_app.FileOf = switch (view) {
                .ChangesView => .working,
                .HistoryView => .commit,
                .StashView => .stash,
                else => comptime unreachable,
            };
            if (shows != of) return;
            break :area model.diff;
        },
        else => return,
    };
    // The history shows no commit, and so no diff of one, while it doesn't list every commit
    // selected, as a tab of the comparison that holds none of them (docs/adr/index.md#0144).
    if (of == .commit) if (app.selection.commits.get()) |picked| for (picked) |sha| {
        if (app.listedList().placeOf(sha) != null) continue;
        if (area != .noCommitSelected)
            try problems.add("the history shows a diff of commits it doesn't list, as {t}", .{area});
        return;
    };
    try checkAsked(world, shown, rt, asked, loaded, problems);
    const rows = gitdesk_app.diffs.rowCount(loaded.hunks);
    const expected: std.meta.Tag(t.DiffArea) = if (rows != 0) .lines else switch (loaded.content) {
        .text => if (loaded.onlyWhitespace) .onlyWhitespace else .noLinesChanged,
        .binary => .binary,
        .image => .image,
        .tooLong => .tooLong,
        .lfs => .lfs,
    };
    if (area != expected) return problems.add("the diff of {s} has {d} rows, and the view shows {t}", .{
        path, rows, area,
    });
    const view = switch (area) {
        .lines => |lines| lines,
        else => return,
    };
    if (!eql(view.path, path)) try problems.add("the diff of {s} is shown as one of {s}", .{ path, view.path });
    if (view.lines.total != rows)
        try problems.add("the diff of {s} has {d} rows, and the view {d}", .{ path, rows, view.lines.total });
    for (view.lines.items) |row| try checkRow(loaded.hunks, row, problems);
    for (view.pairs.items) |pair| for ([_]?t.DiffRow{ pair.header, pair.left, pair.right }) |side| {
        if (side) |row| try checkRow(loaded.hunks, row, problems);
    };
    for (view.words.items) |row| try checkWordRow(loaded.hunks, row, problems);
}

/// The row `row` of the layout Words a view draws of the diff of `hunks` stands for rows of the
/// unified layout and draws one of them: the header of a hunk, or a line of its kind, text and
/// numbers, or of a changed row an added line, its words without those removed
/// (docs/adr/0289-the-diff-compares-by-words.md).
fn checkWordRow(hunks: []const t.DiffHunk, row: t.DiffRow, problems: *uim.sim.Problems) !void {
    const span = row.lines orelse return problems.add("the row {d} of Words names no rows of the diff", .{row.row});
    if (span.from > span.to) return problems.add("the row {d} of Words names the rows {d} to {d}", .{
        row.row, span.from, span.to,
    });
    if (row.kind != .changed) {
        // The row is one of those it names, as the unified layout has it.
        var r = span.from;
        while (r <= span.to) : (r += 1) {
            var own = row;
            own.row = r;
            var differs: uim.sim.Problems = .{ .arena = problems.arena };
            try checkRow(hunks, own, &differs);
            if (differs.list.items.len == 0) return;
        }
        return problems.add("the row {d} of Words, {t} {s}, is none of the rows {d} to {d}", .{
            row.row, row.kind, row.text, span.from, span.to,
        });
    }
    var kept: std.ArrayList(u8) = .empty;
    var at: u32 = 0;
    for (row.words) |mark| if (mark.kind != .added) {
        try kept.appendSlice(problems.arena, row.text[at..mark.span.start]);
        at = mark.span.end;
    };
    try kept.appendSlice(problems.arena, row.text[at..]);
    var r = span.from;
    while (r <= span.to) : (r += 1) {
        const place = gitdesk_app.lines.rowPlace(hunks, r) orelse break;
        const line = hunks[place.hunk].lines[place.line orelse continue];
        if (line.kind == .added and line.newLine == row.newLine and eql(line.text, kept.items)) return;
    }
    try problems.add("the row {d} of Words draws {s} of the new file, which none of the rows {d} to {d} adds", .{
        row.row, kept.items, span.from, span.to,
    });
}

/// The row `row` a view draws of the diff of `hunks` is the one git gave at its place: the header
/// of a hunk, or a line of it of its kind, text and numbers.
fn checkRow(hunks: []const t.DiffHunk, row: t.DiffRow, problems: *uim.sim.Problems) !void {
    var at: u32 = 1;
    for (hunks) |hunk| {
        if (row.row == at) {
            if (row.kind != .hunk or !eql(row.text, hunk.header))
                try problems.add("the row {d} of a diff is {t} {s}, and git's is the header {s}", .{
                    row.row, row.kind, row.text, hunk.header,
                });
            return;
        }
        if (row.row <= at + hunk.lines.len) {
            const line = hunk.lines[row.row - at - 1];
            const kind: t.DiffRowKind = switch (line.kind) {
                .context => .context,
                .added => .added,
                .removed => .removed,
            };
            const same = row.kind == kind and eql(row.text, line.text) and row.noNewline == line.noNewline and
                row.oldLine == line.oldLine and row.newLine == line.newLine;
            if (!same) try problems.add("the row {d} of a diff is {t} {?d} {?d} {s}, and git's {t} {?d} {?d} {s}", .{
                row.row, row.kind, row.oldLine, row.newLine, row.text, kind, line.oldLine, line.newLine, line.text,
            });
            return;
        }
        at += @intCast(1 + hunk.lines.len);
    }
    try problems.add("the row {d} of a diff is past its last, {d}", .{ row.row, at - 1 });
}

/// The diff shown, `loaded`, which `asked` asked for last, is of what the main view of `shown`
/// shows selected, and git gave it for that, hiding white space as the model hides it where git
/// answered such a read since the model last hid or showed it (`checkDiff`).
fn checkAsked(
    world: *const World,
    shown: *const Rt.OpenWindow,
    rt: *Rt,
    asked: t.DiffRequest,
    loaded: t.LoadedDiff,
    problems: *uim.sim.Problems,
) !void {
    const a = problems.arena;
    const app = world.app;
    const of = asked.of();
    const path = of.path().?;
    const selected: []const []const u8, const kind: std.meta.Tag(t.DiffOf) = switch (shown.stack[0].view_model) {
        .ChangesView => |model| .{ try selectedPaths(a, model.files orelse &.{}), .working },
        .HistoryView => |model| .{ try selectedPaths(a, model.files orelse &.{}), .commit },
        .StashView => |model| .{ try selectedPaths(a, model.files orelse &.{}), .stash },
        else => return,
    };
    if (std.meta.activeTag(of) != kind)
        return problems.add("the {t} shows the diff of {s} asked of {t}", .{ kind, path, std.meta.activeTag(of) });
    if (selected.len != 1 or !eql(selected[0], path))
        try problems.add("the diff of {s} is shown, and the view marks {d} files selected, the first {s}", .{
            path, selected.len, if (selected.len != 0) selected[0] else "none",
        });
    if (of == .commit) if (shown.stack[0].modelOf(.HistoryView)) |history| {
        if (try markedCommits(a, rt, shown.id, history)) |marked| if (!sameShas(marked, of.commit.shas))
            try problems.add("the diff of {s} of {d} commits is shown, and the history marks {d}", .{
                path, of.commit.shas.len, marked.len,
            });
    };
    const tree = app.workTree() orelse return;
    const hidden = app.shared.hide_whitespace;
    const answered = world.diff_answered_at.get(World.diffAskedKey(tree, of, hidden)) orelse 0;
    if (world.diffs_answered.contains(World.diffGivenKey(tree, of, hidden, loaded))) return;
    if (answered > world.whitespace_since)
        return problems.add("the diff of {s} shown was read hiding white space: {}, and the model hides it: {}", .{
            path, !hidden, hidden,
        });
    if (!world.diffs_answered.contains(World.diffGivenKey(tree, of, !hidden, loaded)))
        try problems.add("the diff of {s} shown is none git gave of it", .{path});
}

/// The paths of the rows of `rows` marked selected, in `a`.
fn selectedPaths(a: Allocator, rows: anytype) ![]const []const u8 {
    var paths: std.ArrayList([]const u8) = .empty;
    for (rows) |row| if (row.selected) try paths.append(a, row.path);
    return paths.items;
}

/// The commits the history's list `model` marks selected, as a shell reads the rows of the window
/// `window` from `rt`; null while the list loads.
fn markedCommits(a: Allocator, rt: *Rt, window: u64, model: t.HistoryModel) !?[]const []const u8 {
    const list = model.commits orelse return null;
    const items = rt.slice(a, window, .commits, 0, list.loaded, null) orelse return null;
    var marked: std.ArrayList([]const u8) = .empty;
    for (items) |item| if (item.commits.selected) try marked.append(a, item.commits.sha);
    return marked.items;
}

/// Whether `x` and `y` name the same commits, in whatever order.
fn sameShas(x: []const []const u8, y: []const []const u8) bool {
    if (x.len != y.len) return false;
    for (x) |sha| if (!has(y, sha)) return false;
    return true;
}

/// The sidebar: an area for the changes, counting them, for the history, for the issues and the
/// Reflog each while View shows it, and one for the stash while there is one; a row for each
/// local branch, the one checked out marked current and the default one default, each published
/// as git says; a row for each branch of a remote, as the last
/// fetch saw them; and the worktrees, while there are more than one. Held to the status `fresh`,
/// which equals the core's: it holds the sidebar's model to it.
fn checkSidebar(app: *const Window, sidebar: t.Sidebar, fresh: t.Status, problems: *uim.sim.Problems) !void {
    // A row for each area, and none twice.
    var areas: std.EnumArray(t.Area, usize) = .initFill(0);
    for (sidebar.areas) |row| {
        areas.getPtr(row.area).* += 1;
        if (row.area != .changes) continue;
        const count = if (row.badge) |badge| std.fmt.parseInt(usize, badge, 10) catch null else 0;
        if (count != fresh.changes.len)
            try problems.add("the changes' area counts {?s}, and {d} files changed", .{ row.badge, fresh.changes.len });
    }
    var expected: std.EnumArray(t.Area, usize) = .initFill(0);
    expected.set(.changes, 1);
    expected.set(.history, 1);
    if (app.shared.shows(.issues)) expected.set(.issues, 1);
    if (app.shared.shows(.reflog)) expected.set(.reflog, 1);
    expected.set(.files, 1);
    if (fresh.stash) expected.set(.stash, 1);
    if (!std.mem.eql(usize, &areas.values, &expected.values))
        try problems.add("the sidebar has {d} areas, and the stash is there: {}", .{ sidebar.areas.len, fresh.stash });

    // The row Issues counts the open issues the core read, and the group Milestones lists the open
    // milestones of them, by their names (docs/adr/0286-issues-are-an-area-of-the-window.md).
    const read = app.issues.get() orelse t.Issues{};
    var open_issues: usize = 0;
    for (read.issues) |issue| open_issues += @intFromBool(issue.state == .open);
    for (sidebar.areas) |row| if (row.area == .issues) {
        const count = if (row.badge) |badge| std.fmt.parseInt(usize, badge, 10) catch null else 0;
        if (count != open_issues)
            try problems.add("the issues' area counts {?s}, and {d} issues are open", .{ row.badge, open_issues });
    };
    // None while View hides the Issues or the milestones.
    const listed = app.shared.shows(.issues) and app.shared.shows(.milestones);
    var milestones: usize = 0;
    if (listed) for (read.milestones) |milestone| if (milestone.status == .open) {
        if (milestones >= sidebar.milestones.len or !eql(sidebar.milestones[milestones].id, milestone.id))
            try problems.add("the sidebar doesn't list the milestone {s} in its place", .{milestone.name});
        milestones += 1;
    };
    if (sidebar.milestones.len != milestones)
        try problems.add("the sidebar lists {d} milestones, and {d} are open", .{ sidebar.milestones.len, milestones });

    // The rows of the local branches are git's branches, each once, in Pinned or in Branches
    // (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
    const groups = [_][]const t.BranchRow{ sidebar.pinnedBranches, sidebar.branches };
    for (fresh.branches) |name| {
        var rows: usize = 0;
        for (groups) |group| for (group) |row| {
            rows += @intFromBool(eql(row.branch orelse continue, name));
        };
        if (rows != 1) try problems.add("the sidebar lists the branch {s} {d} times", .{ name, rows });
    }
    for (groups) |group| for (group) |row| {
        const name = row.branch orelse continue;
        if (!has(fresh.branches, name)) try problems.add("the sidebar lists the branch {s}, which git hasn't", .{name});
        if (row.current != eql(name, fresh.branch))
            try problems.add("the branch {s} is marked current: {}, and {s} is checked out", .{
                name, row.current, fresh.branch,
            });
        if (row.isDefault != eql(name, fresh.defaultBranch))
            try problems.add("the branch {s} is marked default: {}", .{ name, row.isDefault });
        if (row.published != has(fresh.published, name))
            try problems.add("the branch {s} is marked published: {}", .{ name, row.published });
        // Fully merged where the default branch has its commits at another tip; stale where its tip
        // was committed six months or more before the core's time (docs/decisions.md).
        const tip: ?t.BranchTip = for (fresh.branchTips) |known| {
            if (eql(known.branch, name)) break known;
        } else null;
        const merged = if (tip) |known| known.merged else false;
        const stale = if (tip) |known|
            known.committed != 0 and app.shared.now - known.committed * std.time.ms_per_s >= 183 * std.time.ms_per_day
        else
            false;
        if (row.merged != merged) try problems.add("the branch {s} is marked fully merged: {}", .{ name, row.merged });
        if (row.stale != stale) try problems.add("the branch {s} is marked stale: {}", .{ name, row.stale });
        // Behind its parent where the parent, not the default branch, has commits it lacks
        // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
        const behind = if (tip) |known| known.behindParent != 0 else false;
        if (row.behindParent != behind)
            try problems.add("the branch {s} is marked behind its parent: {}", .{ name, row.behindParent });
    };

    // The rows of the remotes' branches are those the last fetch saw, each once.
    for (fresh.remoteBranches) |ref| {
        var rows: usize = 0;
        for (sidebar.remoteBranches) |row| {
            const name = row.branch orelse continue;
            rows += @intFromBool(eql(ref.remote, row.remote orelse "") and eql(ref.branch, name));
        }
        if (rows != 1) try problems.add("the sidebar lists {s}/{s} {d} times", .{ ref.remote, ref.branch, rows });
    }
    for (sidebar.remoteBranches) |row| {
        const name = row.branch orelse continue;
        const known = for (fresh.remoteBranches) |ref| {
            if (eql(ref.remote, row.remote orelse "") and eql(ref.branch, name)) break ref;
        } else {
            try problems.add("the sidebar lists {?s}/{s}, which the last fetch didn't see", .{ row.remote, name });
            continue;
        };
        if (row.isDefault != known.head)
            try problems.add("{?s}/{s} is marked default: {}", .{ row.remote, name, row.isDefault });
    }

    const worktrees: []const t.WorktreeInfo = if (fresh.worktrees.len > 1) fresh.worktrees else &.{};
    if (sidebar.worktrees.len != worktrees.len)
        return problems.add("the sidebar lists {d} worktrees, and {d} of git's are listed", .{
            sidebar.worktrees.len, worktrees.len,
        });
    const open = app.workTree() orelse "";
    for (sidebar.worktrees, worktrees) |row, worktree| {
        if (!eql(row.path, worktree.path) or row.current != eql(worktree.path, open))
            try problems.add("the sidebar lists the worktree {s}, and git {s}", .{ row.path, worktree.path });
    }
}

/// The area Issues shows what the repository keeps (docs/adr/0286-issues-are-an-area-of-the-window.md):
/// the issues the core read are those the library reads of `repo` now, or ones a read of them
/// answered before a write, which a window keeps until it reads them again; the list has a row for
/// each issue its filter shows, once, a sub-issue under the row of its parent where that is listed
/// and at the top where it isn't; and the detail is of the issue selected.
fn checkIssuesView(
    world: *const World,
    app: *const Window,
    model: t.IssuesModel,
    repo: *const Repo,
    problems: *uim.sim.Problems,
) !void {
    const read = app.issues.get() orelse {
        if (model.rows != null) try problems.add("the list of issues has rows, and no issues were read", .{});
        return;
    };
    const a = problems.arena;
    const store = repo.git.issues orelse try issues_file.empty(a, world.seed);
    const kept = try issues_file.read(a, store, world.issuesRemote(repo));
    const answered = for (repo.git.issues_answered.items) |was| {
        if (uim.typed.eql(read, was)) break true;
    } else false;
    if (!uim.typed.eql(read, kept) and !answered)
        try problems.add("the issues the core read differ from those {s} keeps, now and before", .{repo.path});
    const rows = model.rows orelse return problems.add("the issues were read, and the list has no rows", .{});
    var shown: usize = 0;
    for (read.issues) |issue| shown += @intFromBool(app.showsIssue(issue));
    if (rows.len != shown) try problems.add("the list has {d} rows, and the filter shows {d} issues", .{
        rows.len, shown,
    });
    for (rows, 0..) |row, i| {
        const issue = app.issueOf(row.id) orelse {
            try problems.add("the list has a row of {s}, which the issues read hold none of", .{row.shortId});
            continue;
        };
        if (!app.showsIssue(issue)) try problems.add("the list shows {s}, which the filter hides", .{row.shortId});
        for (rows[0..i]) |before| if (eql(before.id, row.id))
            try problems.add("the list shows {s} twice", .{row.shortId});
        const parent_row = if (row.parent) |p| (if (p < i) rows[p] else null) else null;
        if (row.parent != null and parent_row == null)
            try problems.add("the row of {s} is under no row before it", .{row.shortId});
        // A sub-issue is under its parent where the list shows that, and at the top where not.
        const parent_listed = if (issue.parent) |id| for (rows) |other| {
            if (eql(other.id, id)) break true;
        } else false else false;
        if (parent_listed != (parent_row != null) or
            (if (parent_row) |p| !eql(p.id, issue.parent.?) or row.depth != p.depth + 1 else row.depth != 0))
            try problems.add("the row of {s} is not where its parent is listed", .{row.shortId});
    }
    try checkBoard(app, model, read, shown, problems);
    if (model.issue) |detail| if (!eql(detail.id, app.issues_area.selected.get() orelse ""))
        try problems.add("the detail shows {s}, which is not the issue selected", .{detail.shortId});
    // The line under the list counts what the issues read say is not pushed, while the status
    // names a remote.
    const unpushed: u32 = if (app.st().remote) read.notPushed else 0;
    const said = model.notPushed orelse "";
    if ((unpushed == 0) != (said.len == 0) or (unpushed != 0 and !std.mem.startsWith(
        u8,
        said,
        try a.print("{d} ", .{unpushed}),
    ))) try problems.add("the list says \"{s}\", and {d} issues are not pushed", .{ said, unpushed });
    // And how many the library could not merge by itself.
    const left = model.unmerged orelse "";
    if ((read.unmerged == 0) != (left.len == 0) or (read.unmerged != 0 and !std.mem.startsWith(
        u8,
        left,
        try a.print("{d} ", .{read.unmerged}),
    ))) try problems.add("the list says \"{s}\", and {d} issues could not be merged", .{ left, read.unmerged });
}

/// The board, while it is the layout, has a column per workflow state of `read`, then done work,
/// and a card for each of the `shown` issues the filter shows, once: an open one in its workflow
/// state's column, a done one in done work's, each column's in the order of `git issue ls --sort
/// rank`. With nothing in flight, no move is on its way.
fn checkBoard(
    app: *const Window,
    model: t.IssuesModel,
    read: t.Issues,
    shown: usize,
    problems: *uim.sim.Problems,
) !void {
    if (model.layout == .list) {
        if (model.columns.len != 0) try problems.add("the list has the board's columns", .{});
        return;
    }
    const states = read.workflowStates.len;
    if (model.columns.len != states + 1)
        return problems.add("the board has {d} columns, and {d} workflow states", .{ model.columns.len, states });
    var cards: usize = 0;
    for (model.columns, 0..) |column, c| {
        cards += column.cards.len;
        if (column.count != column.cards.len) try problems.add("the column {s} counts {d} of {d} cards", .{
            column.name, column.count, column.cards.len,
        });
        for (column.cards, 0..) |card, i| {
            const issue = app.issueOf(card.id) orelse {
                try problems.add("the board has a card of {s}, which no issue read is", .{card.shortId});
                continue;
            };
            if (!app.showsIssue(issue))
                try problems.add("the board shows {s}, which the filter hides", .{card.shortId});
            const at: usize = if (issue.state == .closed) states else issue.workflow orelse 0;
            if (at != c) try problems.add("the card of {s} is in the column {s}", .{ card.shortId, column.name });
            if (i != 0) if (!rankBefore(app.issueOf(column.cards[i - 1].id) orelse continue, issue))
                try problems.add("the card of {s} is in the column {s} out of order", .{ card.shortId, column.name });
        }
    }
    if (cards != shown) try problems.add("the board has {d} cards, and the filter shows {d} issues", .{ cards, shown });
}

/// Whether `x` comes before `y` in the order of `git issue ls --sort rank`: those with a key first,
/// by their keys' bytes, then those without, the oldest made first, by id where two are the same.
fn rankBefore(x: t.Issue, y: t.Issue) bool {
    if (x.rank) |one| if (y.rank) |other| {
        const by = std.mem.order(u8, one, other);
        return if (by != .eq) by == .lt else std.mem.lessThan(u8, x.id, y.id);
    };
    if (x.rank != null or y.rank != null) return x.rank != null;
    if (x.author.time != y.author.time) return x.author.time < y.author.time;
    return std.mem.lessThan(u8, x.id, y.id);
}

/// The kind a row of the changes view says of git's change `change` of the status `s`: resolved
/// where git holds it resolved, or conflicted with no marker left; conflicted where git holds it
/// so; and else the kind git says.
fn rowKind(s: t.Status, change: t.Change) t.ChangeKind {
    for (s.resolved) |path| if (eql(path, change.path)) return .resolved;
    for (s.conflicts) |c| if (eql(c.path, change.path)) return if (c.marked == 0) .resolved else .conflicted;
    return change.kind.seen();
}

/// The changes view lists the changes git sees that the filter shows, in git's order, each of the
/// kind `rowKind` says, and a banner while an operation waits or conflicts are left. Held to the status
/// `fresh`, which equals the core's, and filtered by the model's `shows`, which `checkFilter` holds
/// to a rule of its own.
fn checkChangesView(app: *const Window, model: t.ChangesModel, fresh: t.Status, problems: *uim.sim.Problems) !void {
    const files = model.files orelse &.{};
    var i: usize = 0;
    for (fresh.changes) |change| {
        if (!app.shows(change)) continue;
        if (i == files.len or !eql(files[i].path, change.path) or files[i].kind != rowKind(fresh, change))
            return problems.add("the changes view lists {d} files, and git's change {s} {t} isn't the next", .{
                files.len, change.path, change.kind,
            });
        i += 1;
    }
    if (i != files.len) try problems.add("the changes view lists {d} files, and {d} of git's show", .{ files.len, i });
    if (model.banner == null) {
        if (fresh.operation) |operation|
            try problems.add("{t} waits, and the changes view has no banner", .{operation});
    } else if (fresh.operation == null) try problems.add("the changes view has a banner, and nothing waits", .{});
}

/// The history is titled by the branch it shows, else the current one, or for a detached HEAD by
/// the commit it is at; listing the current branch's history, every commit it loaded, as a shell
/// reads the rows of the window `window` from `rt`, is git's log of HEAD in its order, each with
/// its summary, its author and its description, those of the first page with their tags and
/// whether a remote has them, and it counts git's commits. The title, the commits after the first
/// page and which commits a remote has are the repository's, the count the status's; a remote's
/// branch is named by its remote and its name, and a commit is marked as not pushed where the
/// repository has a remote and no branch of one, as the last fetch saw it, reaches the commit
/// (docs/adr/index.md#0147). The details of the commit selected are held by `checkDetails`.
fn checkHistoryView(
    world: *const World,
    model: t.HistoryModel,
    seen: World.Seen,
    rt: *Rt,
    window: u64,
    problems: *uim.sim.Problems,
) !void {
    const a = problems.arena;
    const app = world.app;
    const repo = seen.repo;
    const fresh = seen.status;
    const title = if (app.shownBranch()) |branch| title: {
        // The branch shown is one the repository has: a ref, or the branch HEAD names that has no
        // commit yet, as after the one checked out was deleted outside.
        const there = if (branch.remote) |remote| for (repo.git.remotes.items) |link| {
            if (eql(link.name, remote)) break refIn(link.tracking.items, branch.branch) != null;
        } else false else refIn(repo.git.branches.items, branch.branch) != null or eql(repo.branch, branch.branch);
        if (!there) try problems.add("the history shows {?s} {s}, which the repository hasn't", .{
            branch.remote, branch.branch,
        });
        break :title if (branch.remote) |remote| try a.print("{s}/{s}", .{ remote, branch.branch }) else branch.branch;
    } else if (!eql(repo.branch, detached))
        repo.branch
    else
        // HEAD names a commit: the wording is the app's, the commit the repository's.
        gitdesk_app.texts.checkedOut(a, null, tipOf(repo));
    if (!eql(model.title, title)) try problems.add("the history is titled {s}, not {s}", .{ model.title, title });
    const heads = !app.history.comparing and !app.showsOther() and !app.searching();
    if (model.commit) |details| try checkDetails(world, details, seen, heads, problems);
    if (app.searching()) return checkSearch(world, model, rt, window, problems);
    if (app.showsOther()) try checkOtherBranch(world, repo, problems);
    if (app.history.comparing) try checkComparison(world, problems);
    if (!heads) return;
    const list = model.commits orelse return problems.add("the history of the current branch lists nothing", .{});
    if (app.history.total != fresh.totalCommits)
        try problems.add("the history counts {d} commits, and git {d}", .{ app.history.total, fresh.totalCommits });
    if (list.items.len < fresh.commits.len)
        return problems.add("the history lists {d} commits, and git's first page {d}", .{
            list.items.len, fresh.commits.len,
        });
    // Every commit loaded, as a shell reads the rows: git's first page and each page after it, in
    // git's order, each commit as the fake gives it for the pages the core asked for. A page
    // continues the newest commit loaded, which is HEAD while the first page is git's, so the
    // commits loaded are git's log of HEAD up to their count.
    const items = rt.slice(a, window, .commits, 0, list.loaded, null) orelse return;
    const rows = try a.alloc(t.CommitInfo, items.len);
    for (rows, items) |*row, item| row.* = item.commits;
    if (rows.len != list.loaded)
        try problems.add("the history loaded {d} commits, and a shell reads {d}", .{ list.loaded, rows.len });
    const tips: []const []const u8 = if (tipOf(repo)) |sha| try a.dupe([]const u8, &.{sha}) else &.{};
    // In the order the commits loaded were read in.
    const log = try world.walkIn(a, tips, 0, rows.len, app.history.order);
    if (rows.len != log.len)
        try problems.add("the history lists {d} commits, and git's log has {d}", .{ rows.len, log.len });
    const has_remote = repo.git.remotes.items.len != 0;
    for (rows[0..@min(rows.len, log.len)], log) |row, c| {
        const commit = try repo_file.infoOf(a, repo.git, c, seen.pushed.has(c));
        const same = eql(row.sha, commit.sha) and eql(row.summary, commit.summary) and
            uim.typed.eql(row.author, commit.author) and
            uim.typed.eql(row.description, commit.description) and row.merge == commit.merge;
        if (!same) try problems.add("the history lists {s} {s}, and git {s} {s}", .{
            row.sha, row.summary, commit.sha, commit.summary,
        });
        if (!uim.typed.eql(row.tags, commit.tags)) try problems.add(
            "the history lists {s} with the tags {any}, and git {any}",
            .{ row.sha, row.tags, commit.tags },
        );
        const pushed = if (world.commitOf(row.sha)) |of| seen.pushed.has(of) else false;
        if (row.pushed != pushed) try problems.add("{s} is said pushed: {}, and a remote has it: {}", .{
            row.sha, row.pushed, pushed,
        });
        // A commit with a tag that waits for a push is marked too (ADR 0253).
        const waits = for (commit.tags) |tag| {
            if (has(app.tagsWaiting(), tag)) break true;
        } else false;
        if (row.unpushed != (has_remote and (!pushed or waits))) try problems.add(
            "{s} is marked not pushed: {}, a remote has it: {}, a tag of it waits: {}",
            .{ row.sha, row.unpushed, pushed, waits },
        );
    }
}

/// The commits a search of the history found, as a shell reads the rows, are those git finds by
/// its text and of its file in the history of the commit it started from, in git's order, as many
/// as are loaded,
/// and it counts them as git does: a commit never changes, so neither does what a search from it
/// finds. A search from a branch's ref, whose first page had not arrived, is of the branch as it
/// was read.
fn checkSearch(
    world: *const World,
    model: t.HistoryModel,
    rt: *Rt,
    window: u64,
    problems: *uim.sim.Problems,
) !void {
    const a = problems.arena;
    const search = world.app.history.search;
    const text = search.text.get();
    if (!eql(model.search, text orelse ""))
        try problems.add("the search field says {s}, and the search {s}", .{ model.search, text orelse "" });
    // A file's history names its file over the list.
    const file = search.file.get();
    if ((model.fileHistory != null) != (file != null))
        try problems.add("the history names a file's history while it shows none, or none while it does", .{});
    // One person's commits name who they are over the list.
    const by = search.author.get();
    if ((model.authorFilter != null) != (by != null))
        try problems.add("the history names one person's commits while it shows everyone's, or not while not", .{});
    const list = model.commits orelse return;
    const from = world.commitOf(search.from.get() orelse return) orelse return;
    const found = try world.searched(a, from, text, file, by);
    if (search.total != found.len)
        try problems.add("the search counts {d} commits, and git finds {d}", .{ search.total, found.len });
    const items = rt.slice(a, window, .commits, 0, list.loaded, null) orelse return;
    if (items.len > found.len)
        return problems.add("the search lists {d} commits, and git finds {d}", .{ items.len, found.len });
    for (items, found[0..items.len]) |item, c| if (!eql(item.commits.sha, c.sha))
        try problems.add("the search lists {s}, and git finds {s}", .{ item.commits.sha, c.sha });
}

/// The history of a branch not checked out starts with the first page git gave it last, every
/// field of each commit, and counts the commits git counted; where the newest read of it failed
/// after a command, the property of a step holds it to what it listed before (`World.mayShow`,
/// `World.checkStep`): a read that fails leaves it as it was (docs/adr/index.md#0215). A read of
/// a call a newer one replaced, whose outcome the core never gets, counts for neither. That read
/// holds every commit loaded before it. The
/// commits loaded after it are git's log from its newest, in its order, each with its summary,
/// author and description; their tags and the marks of a remote are those their page was read with.
fn checkOtherBranch(world: *const World, repo: *const Repo, problems: *uim.sim.Problems) !void {
    const a = problems.arena;
    const app = world.app;
    const h = &app.history;
    const list = h.branch_commits.get() orelse return;
    const ref = app.shownRef(a).?;
    const tree = app.workTree() orelse return;
    const key = World.readKey(tree, .{ .log = ref });
    const shown = if (world.mayShow(key)) |answers| for (answers) |answer| {
        if (answer.len <= list.len and answer.total == h.branch_total and
            commitsKey(list[0..answer.len]) == answer.key) break true;
    } else false else true;
    if (!shown) try problems.add("the history of {s} lists {d} commits of {d}, and git answered otherwise ({?any})", .{
        ref, list.len, h.branch_total, if (world.newestRead(key)) |read| read.answer else null,
    });
    if (list.len == 0) return;
    const from = world.commitOf(list[0].sha) orelse
        return problems.add("the history of {s} lists {s}, which git hasn't", .{ ref, list[0].sha });
    const log = try world.walkIn(a, &.{from.sha}, 0, list.len, h.branch_order);
    if (log.len != list.len)
        try problems.add("the history of {s} lists {d} commits, and git's log {d}", .{ ref, list.len, log.len });
    for (list[0..@min(list.len, log.len)], log) |row, c| {
        const commit = try repo_file.infoOf(a, repo.git, c, false);
        if (!eql(row.sha, c.sha) or !eql(row.summary, c.summary) or !uim.typed.eql(row.author, commit.author) or
            !uim.typed.eql(row.description, commit.description) or row.merge != commit.merge)
            try problems.add("the history of {s} lists {s} {s}, and git {s} {s}", .{
                ref, row.sha, row.summary, c.sha, c.summary,
            });
    }
}

/// The comparison shown, both its sides, is the one git gave last of the branch compared; where
/// the newest read of it failed after a command, the property of a step holds it to what it showed
/// before (`World.mayShow`, `World.checkStep`): a read that fails leaves it as it was
/// (docs/adr/index.md#0116).
fn checkComparison(world: *const World, problems: *uim.sim.Problems) !void {
    const app = world.app;
    const h = &app.history;
    const branch = h.compare_branch.get().?;
    const tree = app.workTree() orelse return;
    const ahead = h.ahead.get().?;
    const behind = h.behind.get().?;
    const key = comparedKey(ahead, behind);
    const answers = world.mayShow(World.readKey(tree, .{ .compare = branch })) orelse return;
    for (answers) |answer| {
        if (answer.key == key) return;
    }
    try problems.add("the comparison with {s} shows {d} ahead and {d} behind, which git didn't answer", .{
        branch, ahead.len, behind.len,
    });
}

/// The commits a view model lists, by what git gave of each, as a number: every field but those
/// the app core adds as it lists them (`view_models.listed`): whether one is selected, marked not
/// pushed or can be written again, its byline and its initials.
fn listedKey(commits: []const t.CommitInfo) u64 {
    var h: std.hash.Wyhash = .init(0);
    for (commits) |c| uim.typed.hash(&h, .{ c.sha, c.summary, c.pushed, c.tags, c.author, c.description, c.merge });
    return h.final();
}

/// The commits of `commits` a view model lists first, a page of them.
fn firstPage(commits: []const t.CommitInfo) []const t.CommitInfo {
    return commits[0..@min(commits.len, t.page_size)];
}

/// The rows of the diff the main view `open` shows, null where it shows none.
fn diffShown(open: *const Rt.OpenView) ?t.DiffView {
    const area = switch (open.view_model) {
        inline .ChangesView, .HistoryView, .StashView => |model| model.diff,
        else => return null,
    };
    return switch (area) {
        .lines => |lines| lines,
        else => null,
    };
}

/// Do `a` and `b` show one diff of one file: as many rows, each of the kind, the text and the
/// numbers of the other?
fn sameDiffRows(a: t.DiffView, b: t.DiffView) bool {
    if (!eql(a.path, b.path) or a.lines.total != b.lines.total or a.lines.items.len != b.lines.items.len) return false;
    for (a.lines.items, b.lines.items) |x, y| {
        if (x.row != y.row or x.kind != y.kind or !eql(x.text, y.text) or x.noNewline != y.noNewline or
            x.oldLine != y.oldLine or x.newLine != y.newLine) return false;
    }
    return true;
}

/// The commits of a page, every field of each, as a number.
fn commitsKey(commits: []const t.CommitInfo) u64 {
    var h: std.hash.Wyhash = .init(0);
    uim.typed.hash(&h, commits);
    return h.final();
}

/// The two sides of a comparison, every field of each commit, as a number.
fn comparedKey(ahead: []const t.CommitInfo, behind: []const t.CommitInfo) u64 {
    var h: std.hash.Wyhash = .init(0);
    uim.typed.hash(&h, .{ ahead, behind });
    return h.final();
}

/// The details the history shows are of the one commit selected, as the repository holds it: its
/// sha and the start of it, its summary, its description, its author's name, email and initials,
/// and the date it was written in the author's zone, in the app core's words; and, where the
/// history lists HEAD's and the commit is of its first page (`heads`), its tags as git has them
/// now. A comparison and a branch not checked out list what a read gave, which a read
/// that failed since leaves as it was, so their tags are held with the rows. The model holds no
/// parents of a commit.
fn checkDetails(
    world: *const World,
    details: t.CommitDetails,
    seen: World.Seen,
    heads: bool,
    problems: *uim.sim.Problems,
) !void {
    const a = problems.arena;
    const texts = gitdesk_app.texts;
    const picked = world.app.selection.commits.get() orelse &.{};
    if (picked.len != 1 or !eql(picked[0], details.sha))
        try problems.add("the history shows the details of {s}, and {d} commits are selected", .{
            details.sha, picked.len,
        });
    const c = world.commitOf(details.sha) orelse
        return problems.add("the history shows the details of {s}, which git hasn't", .{details.sha});
    const commit = try repo_file.infoOf(a, seen.repo.git, c, false);
    const by = c.author;
    const same = eql(details.shortSha, texts.shortSha(c.sha)) and eql(details.summary, c.summary) and
        gitdesk_app.optionalEql(details.description, commit.description) and
        gitdesk_app.optionalEql(details.authorName, by.name) and
        gitdesk_app.optionalEql(details.authorEmail, by.email) and
        gitdesk_app.optionalEql(details.initials, texts.initials(a, by.name)) and
        gitdesk_app.optionalEql(details.date, texts.date(a, by, true));
    if (!same) try problems.add("the details of {s} say {s} {s} by {?s} <{?s}> on {?s}, and git {s} by {s} <{s}>", .{
        details.sha,  details.shortSha, details.summary, details.authorName, details.authorEmail,
        details.date, c.summary,        by.name,         by.email,
    });
    if (heads and !uim.typed.eql(details.tags, commit.tags)) try problems.add(
        "the details of {s} name the tags {any}, and git {any}",
        .{ details.sha, details.tags, commit.tags },
    );
}

/// While the repository, whose status is `status`, is a `git am` or a rebase that applies patches
/// stopped at a patch that is not applied, and only then: the banner says so, the conflicts dialog
/// offers to skip the patch, by the button its model words, and has no button to continue, and
/// continuing is withheld for that reason, in the app core's words
/// (docs/adr/index.md#0177,
/// docs/adr/index.md#0181).
fn checkPatchNotApplied(shown: *const Rt.OpenWindow, status: t.Status, problems: *uim.sim.Problems) !void {
    const not_applied = status.patchNotApplied;
    const not = if (not_applied) "not " else "";
    const a = problems.arena;
    for (shown.stack) |*open| if (open.modelOf(.ChangesView)) |changes| if (changes.banner) |banner| {
        const says = eql(banner.text, gitdesk_app.texts.patchNotApplied(a, status.operation, status.patch));
        if (says != not_applied)
            try problems.add("the patch is {s}applied, and the banner says {s}", .{ not, banner.text });
    };
    if (shown.top().?.view != .ConflictsDialog) return;
    const dialog = shown.top().?.modelOf(.ConflictsDialog).?;
    if ((dialog.skipButton != null) != not_applied or (not_applied and dialog.continueButton != null))
        try problems.add("the patch is {s}applied, and the dialog's buttons are skip {?s}, continue {?s}", .{
            not, dialog.skipButton, dialog.continueButton,
        });
    const skips = std.mem.findScalar(M.Action, shown.actions, .@"operation.skip") != null;
    if (skips != not_applied)
        try problems.add("the patch is {s}applied, and skipping it is offered: {}", .{ not, skips });
    const held: ?Rt.Withheld = for (shown.top().?.withheld) |entry| {
        if (entry.action == .@"operation.continue") break entry;
    } else null;
    const patch_reason = M.reasonOf(.canContinue, .patchNotApplied);
    const for_patch = if (held) |entry| uim.typed.eql(entry.reason, patch_reason) else false;
    if (for_patch != not_applied)
        try problems.add("the patch is {s}applied, and continuing is withheld for it: {}", .{ not, for_patch });
    const words = gitdesk_app.texts.continueWithheld(a, .patchNotApplied, status.operation, 0);
    if (for_patch and !eql(held.?.why, words))
        try problems.add("continuing is withheld for the patch not applied, and says {s}", .{held.?.why});
}

/// Continuing is withheld for the changes at an `edit` stop, in the app core's words, while the
/// repository, whose status is `status`, is a rebase stopped at an `edit` step with a change of a
/// file git tracks and no file conflicted, and for that reason at no other time
/// (docs/adr/index.md#0178,
/// docs/adr/index.md#0185).
fn checkContinueAtEdit(shown: *const Rt.OpenWindow, status: t.Status, problems: *uim.sim.Problems) !void {
    const tracked = for (status.changes) |change| {
        if (change.kind != .untracked) break true;
    } else false;
    const at_edit = status.editing and tracked and status.conflicts.len == 0;
    const changes_at_edit = M.reasonOf(.canContinue, .changesAtEditStop);
    const top = shown.top() orelse return;
    const entry: ?Rt.Withheld = for (top.withheld) |held| {
        if (held.action == .@"operation.continue") break held;
    } else null;
    const held = entry orelse {
        if (at_edit) try problems.add("a rebase stopped to edit has a tracked file changed, and continuing " ++
            "is not withheld", .{});
        return;
    };
    const for_changes = uim.typed.eql(held.reason, changes_at_edit);
    if (for_changes != at_edit) return problems.add("continuing is withheld for {s}, and the repository {s}", .{
        M.reason_names[M.reasonId(held.reason)],
        if (at_edit) "stopped to edit with a tracked file changed" else "has no tracked file changed at an edit stop",
    });
    const words = gitdesk_app.texts.continueWithheld(problems.arena, .changesAtEditStop, status.operation, 0);
    if (for_changes and !eql(held.why, words))
        try problems.add("continuing is withheld for the changes at an edit stop, and says {s}", .{held.why});
}

/// The options of the next commit are those the app core holds
/// (docs/adr/index.md#0171): their menu has an
/// item for each, in their order, worded and marked on while it is; the commit form names those on
/// in that order and counts them while one is; and a commit in flight asks git for an empty commit
/// and for its flags as they are on. A commit blocks the user, so none is toggled while it runs.
/// `calls` are the calls the runtime holds; those of the window `app` are checked, since each
/// window holds options of its own.
fn checkCommitOptions(
    app: *const Window,
    shown: *const Rt.OpenWindow,
    calls: []const Rt.InTurn,
    problems: *uim.sim.Problems,
) !void {
    const on = app.commit_options;
    const options = std.enums.values(t.CommitOption);
    if (shown.modelOf(.CommitOptionsMenu)) |menu| {
        if (menu.items.len != options.len)
            try problems.add("the menu of the commit options has {d} items, not {d}", .{ menu.items.len, options.len });
        for (menu.items, options[0..@min(options.len, menu.items.len)]) |item, option| {
            if (item.option != option)
                try problems.add("the commit options' menu has {t} where {t} is", .{ item.option, option });
            if (item.label.len == 0) try problems.add("the commit option {t} has no words", .{item.option});
            if (item.on != on.contains(item.option))
                try problems.add("the commit option {t} is marked {}, and is {}", .{
                    item.option, item.on, on.contains(item.option),
                });
        }
    }
    var held: std.ArrayList(t.CommitOption) = .empty;
    for (options) |option| if (on.contains(option)) try held.append(problems.arena, option);
    for (shown.stack) |*open| {
        const said = (open.modelOf(.ChangesView) orelse continue).commitOptions;
        if (!std.mem.eql(t.CommitOption, said.options, held.items)) try problems.add(
            "the commit form names {d} options on, and {d} are",
            .{ said.options.len, held.items.len },
        );
        const counted = if (said.label) |label|
            std.fmt.parseInt(usize, label[0 .. std.mem.indexOfScalar(u8, label, ' ') orelse label.len], 10) catch null
        else
            0;
        if (counted != held.items.len) try problems.add(
            "the commit form says {?s} of the options on, and {d} are",
            .{ said.label, held.items.len },
        );
    }
    var flags: std.ArrayList(t.CommitFlag) = .empty;
    if (on.contains(.bypassHooks)) try flags.append(problems.arena, .bypassHooks);
    if (on.contains(.signedOffBy)) try flags.append(problems.arena, .signedOffBy);
    for (calls) |held_call| {
        const of = held_call.request.call.window orelse continue;
        if (of.id != app.id) continue;
        const made = switch (held_call.request.request) {
            .@"Op.Commit", .@"Op.AmendCommit" => |request| request,
            else => continue,
        };
        if (made.allowEmpty != on.contains(.allowEmpty) or !std.mem.eql(t.CommitFlag, made.options, flags.items))
            try problems.add("a commit asks for an empty commit: {}, with {d} flags, and the options on say {}, {d}", .{
                made.allowEmpty, made.options.len, on.contains(.allowEmpty), flags.items.len,
            });
    }
}
/// The rows of the conflicts dialog `dialog` are the repository's, whose status is `status`: a
/// conflicted row for each conflicted file with a conflict left, which counts the conflicts its
/// markers mark; then a resolved row for each file whose markers were all edited out, with no undo,
/// and one for each file git holds the conflict of while something waits, with one, in the order
/// git lists them
/// (docs/decisions.md).
fn checkResolvedRows(dialog: t.ConflictsModel, status: t.Status, problems: *uim.sim.Problems) !void {
    const conflicts = dialog.conflicts;
    if (conflicts.len != status.unresolved())
        try problems.add("the conflicts dialog has {d} conflicted rows, and {d} files are left to resolve", .{
            conflicts.len, status.unresolved(),
        });
    // Each conflicted row counts the conflicts git's markers mark in its file, where the file
    // has markers to count, as GitHub Desktop does (docs/decisions.md).
    for (conflicts) |row| {
        const c = for (status.conflicts) |c| {
            if (eql(c.path, row.path)) break c;
        } else continue;
        if (c.resolvedByHand()) try problems.add("{s} has no marker left, and is a conflicted row", .{row.path});
        const words: ?[]const u8 = if (c.marked) |n| switch (n) {
            0 => null,
            1 => "1 conflict",
            else => try problems.arena.print("{d} conflicts", .{n}),
        } else null;
        if (!uim.typed.eql(words, row.marked))
            try problems.add("the conflicted row {s} says {?s} of its markers, and git counts {?d}", .{
                row.path, row.marked, c.marked,
            });
    }
    // At a patch that is not applied the dialog has no rows: it says what the patch is
    // (docs/adr/index.md#0177).
    var by_hand: std.ArrayList([]const u8) = .empty;
    for (status.conflicts) |c| if (c.resolvedByHand()) try by_hand.append(problems.arena, c.path);
    const resolved: []const []const u8 = if (status.patchNotApplied) &.{} else status.resolved;
    if (dialog.resolved.len != by_hand.items.len + resolved.len)
        return problems.add("the conflicts dialog has {d} resolved rows, {d} files have no marker left, " ++
            "and git holds {d} files resolved", .{ dialog.resolved.len, by_hand.items.len, resolved.len });
    for (dialog.resolved, 0..) |row, i| {
        const hand = i < by_hand.items.len;
        const path = if (hand) by_hand.items[i] else resolved[i - by_hand.items.len];
        const says = if (hand) "No conflicts remaining" else "Resolved";
        if (!eql(row.path, path)) try problems.add("a resolved row is {s}, and git holds {s}", .{ row.path, path });
        if (!eql(row.resolution, says))
            try problems.add("the resolved row {s} says {s}", .{ row.path, row.resolution });
        if (row.undo == hand) try problems.add("the resolved row {s} offers undo: {}", .{ row.path, row.undo });
        for (conflicts) |c| if (eql(c.path, row.path))
            try problems.add("{s} is a conflicted row and a resolved one", .{row.path});
    }
}

/// The toolbar of a main view names the repository that is open as the list of repositories names
/// it, and none while none is open, as after the current one was removed and no other opened
/// (docs/adr/index.md#0164), also
/// under a dialog, a popover or a menu. `main` is the entry of the main view. A window that closes,
/// or quits with the app (`ending`), shows its repository to the end, which a removal that stops
/// forgot in the list alone
/// (docs/adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md).
fn checkRepositoryName(
    app: *const Window,
    main: *const Rt.OpenView,
    ending: bool,
    problems: *uim.sim.Problems,
) !void {
    const said = switch (main.view_model) {
        inline .ChangesView, .HistoryView, .StashView => |model| model.chrome.repository,
        else => return,
    };
    const open = app.current.get() orelse {
        if (said) |named| try problems.add("the toolbar names {s}, and no repository is open", .{named});
        return;
    };
    const named = said orelse return problems.add("{s} is open, and the toolbar names no repository", .{open});
    // The model reads nothing of the window it is handed.
    const any: M.WindowRef = .{ .id = app.id, .window = .{ .Repository = .{} } };
    const list = app.viewModel(problems.arena, .RepositoryListFoldout, any, {}, {}, &.{});
    const item = found: {
        for (list.sections) |section| {
            for (section.repositories) |item| if (eql(item.path, open)) break :found item;
        }
        if (ending) return;
        // A filter's text may hide it from the list shown, not from the list kept.
        const filtering = std.mem.trim(u8, list.filter, " \t\n").len != 0;
        if (filtering) for (app.repositoryList()) |path| if (eql(path, open)) return;
        return problems.add("{s} is open, and the list of repositories doesn't hold it", .{open});
    };
    if (!eql(named, item.name))
        try problems.add("the toolbar names {s}, and the list names the repository open {s}", .{ named, item.name });
}

/// A time is worded by how long before the model's time it was
/// (docs/adr/index.md#0152,
/// docs/adr/index.md#0158): each row of the history
/// shown says how long ago its commit was written, the detail of an issue when the issue and each
/// comment were, and the remote's button when the status was last fetched, as of the model's time.
/// `view_model` is that of an open view of `app`.
fn checkTimes(view_model: M.ViewModel, app: *const Window, problems: *uim.sim.Problems) !void {
    const status = app.st();
    const now = app.shared.now;
    switch (view_model) {
        inline else => |model| {
            const Model = @TypeOf(model);
            if (comptime @typeInfo(Model) != .@"struct") return;
            if (comptime @hasField(Model, "chrome") and @FieldType(Model, "chrome") == t.Chrome) {
                const said = model.chrome.remote.fetched;
                if (said == null and status.remote)
                    try problems.add("the remote's button doesn't say when the repository was fetched", .{});
                if (said != null and !status.remote)
                    try problems.add("the remote's button says {s}, without a remote", .{said.?});
                if (said) |words| if (!fetchedAgrees(words, status.lastFetched, now))
                    try problems.add("the remote's button says {s}, fetched at {?d} s, at {d} ms", .{
                        words, status.lastFetched, now,
                    });
            }
            if (comptime Model == t.HistoryModel) {
                const list = model.commits orelse return;
                for (list.items) |commit| {
                    const who = commit.author orelse continue;
                    const byline = commit.byline orelse
                        return problems.add("{s} has an author and no byline", .{commit.sha});
                    const prefix = try problems.arena.print("{s} \u{00b7} ", .{who.name});
                    if (!std.mem.startsWith(u8, byline, prefix) or !agesAgree(byline[prefix.len..], who.time, now))
                        try problems.add("{s} says {s}, written at {d} s, at {d} ms", .{
                            commit.sha, byline, who.time, now,
                        });
                }
            }
            if (comptime Model == t.IssuesModel) {
                const detail = model.issue orelse return;
                const issue = app.issueOf(detail.id) orelse return;
                if (!agesAgree(detail.date, issue.author.time, now))
                    try problems.add("issue {s} says {s}, written at {d} s, at {d} ms", .{
                        detail.shortId, detail.date, issue.author.time, now,
                    });
                if (detail.comments.len != issue.comments.len)
                    return problems.add("issue {s} shows {d} comments of {d}", .{
                        detail.shortId, detail.comments.len, issue.comments.len,
                    });
                for (detail.comments, issue.comments) |shown_comment, comment| {
                    if (!agesAgree(shown_comment.date, comment.author.time, now))
                        try problems.add("a comment on {s} says {s}, written at {d} s, at {d} ms", .{
                            detail.shortId, shown_comment.date, comment.author.time, now,
                        });
                }
            }
        },
    }
}

/// Whether the words of the remote's button say what `fetched` is as of `now`.
fn fetchedAgrees(words: []const u8, fetched: ?i64, now: i64) bool {
    const at = fetched orelse return eql(words, "Never fetched");
    const lead = "Last fetched ";
    if (!std.mem.startsWith(u8, words, lead)) return false;
    // From seven days on, the date in the person's zone.
    return agesAgree(words[lead.len..], at, now);
}

/// Whether `words` say how long before `now` (milliseconds) the time `at` (seconds) was: "just now"
/// under a minute and for a time after `now`, whole minutes, hours or days counted down below
/// seven days, and a date from then on.
fn agesAgree(words: []const u8, at: i64, now: i64) bool {
    const past = now -| at *| std.time.ms_per_s;
    if (eql(words, "just now")) return past < std.time.ms_per_min;
    if (isDate(words)) return past >= std.time.ms_per_week;
    var parts = std.mem.splitScalar(u8, words, ' ');
    const count = std.fmt.parseInt(u32, parts.next() orelse return false, 10) catch return false;
    const unit = parts.next() orelse return false;
    if (!eql(parts.next() orelse return false, "ago") or parts.next() != null) return false;
    const units = [_]struct { []const u8, []const u8, i64, u32 }{
        .{ "minute", "minutes", std.time.ms_per_min, 59 },
        .{ "hour", "hours", std.time.ms_per_hour, 23 },
        .{ "day", "days", std.time.ms_per_day, 6 },
    };
    for (units) |u| {
        const one, const more, const length, const most = u;
        if (!eql(unit, if (count == 1) one else more)) continue;
        const n: i64 = count;
        return count >= 1 and count <= most and past >= n * length and past < (n + 1) * length;
    }
    return false;
}

/// Whether `path` holds `text` anywhere, the letters of either in any case.
fn holdsIgnoringCase(path: []const u8, held: []const u8) bool {
    if (held.len > path.len) return false;
    var at: usize = 0;
    while (at + held.len <= path.len) : (at += 1) {
        for (path[at..][0..held.len], held) |p, x| {
            if (std.ascii.toLower(p) != std.ascii.toLower(x)) break;
        } else return true;
    }
    return false;
}

/// Whether `words` are a date as a row says it: "2026-11-17 14:03".
fn isDate(words: []const u8) bool {
    if (words.len < 16) return false;
    const shape = words[words.len - 16 ..];
    return shape[4] == '-' and shape[7] == '-' and shape[10] == ' ' and shape[13] == ':';
}

/// An action on a file of the commits selected in the history, or on the gutter of its diff.
fn isCommitFileAction(action: M.Action) bool {
    return switch (action) {
        .@"commitFile.select", .@"commitFile.contextMenu", .@"commitDiff.gutter.contextMenu" => true,
        else => false,
    };
}

/// Whether `action` names a remote's branch, by its remote and the name the remote gives it.
fn isRemoteBranchAction(action: M.Action) bool {
    return switch (action) {
        .@"remoteBranch.show", .@"remoteBranch.checkout", .@"remoteBranch.contextMenu" => true,
        else => false,
    };
}
