//! The app state that survives a restart: whether the onboarding is done,
//! the repositories GitDesk knows, their aliases, the worktree each has open,
//! the windows open at the last quit, how a diff is shown, how the history
//! lists its commits, the app's
//! settings, the tags made in GitDesk that wait for a push and the branches
//! pinned to the top of the sidebar. It is one JSON file, `state.json`, in
//! the folder the core is given
//! (docs/adr/0235-what-gitdesk-saves-on-disk.md,
//! docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md,
//! docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
//!
//! The file is read once and written whole after every change, to a
//! temporary file that is synced to the disk and then takes its place. A file that is missing is a
//! fresh state; one that can't be read fails the start. The store holds no lock: every effect
//! that reads or writes it takes the machine's turn `SavedState`, so one runs at a time, in the
//! order the runtime gives them.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const gitdesk = @import("gitdesk_machine");
const t = gitdesk.types;
const disk = @import("disk.zig");

pub const file_name = "state.json";

/// How the file is read: a field GitDesk doesn't know is skipped, so the file of another version
/// reads.
const read_options: std.json.ParseOptions = .{ .ignore_unknown_fields = true, .allocate = .alloc_always };

/// What the file holds. A field it lacks has its default, and one it has
/// that GitDesk doesn't know is skipped, so the file of another version reads.
pub const Saved = struct {
    welcomeCompleted: bool = false,
    /// The paths of the working trees, in the order they were added.
    repositories: []const []const u8 = &.{},
    /// The repositories open in windows at the last quit, the one in front last; null in a file
    /// that has none, which a quit has not written yet.
    windows: ?[]const []const u8 = null,
    /// The repository that is current in a file of the GitDesk of one window, which names no
    /// windows: its window opens. GitDesk reads it and never writes it (`Store.write`).
    current: ?[]const u8 = null,
    aliases: []const t.RepositoryAlias = &.{},
    diff: t.DiffSettings = .{ .layout = .unified, .hideWhitespace = false },
    /// How the history lists its commits: the graph on or off, and their order.
    history: t.HistoryOptions = .{},
    /// The repositories that have another of their worktrees open in place of their own folder.
    worktrees: []const t.RepositoryWorktree = &.{},
    /// The app's settings; a file without them has the defaults, and a setting it lacks has its
    /// own
    /// (docs/adr/index.md#0119).
    settings: t.StateSettings = .{},
    /// The tags made in GitDesk that wait for the next push, of each repository that has any
    /// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    tagsToPush: []const t.RepositoryTags = &.{},
    /// The branches pinned to the top of the sidebar, of each repository that has any
    /// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
    pinnedBranches: []const t.RepositoryBranches = &.{},
    /// The groups the person made of the repositories, in the order of the settings' pane, an
    /// empty one too (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
    repositoryGroups: []const t.RepositoryGroup = &.{},

    pub fn knows(saved: *const Saved, repository: []const u8) bool {
        for (saved.repositories) |known| if (std.mem.eql(u8, known, repository)) return true;
        return false;
    }

    /// The repositories whose windows the start opens: those a quit saved, or the one a file that
    /// names no windows names as current.
    pub fn windowsToOpen(saved: *const Saved) []const []const u8 {
        if (saved.windows) |windows| return windows;
        if (saved.current == null) return &.{};
        return @as(*const [1][]const u8, &saved.current.?);
    }
};

pub const Error = error{
    /// The file is there and is not what GitDesk wrote.
    StateUnreadable,
} || Allocator.Error || Io.Cancelable || Io.Dir.ReadFileAllocError || Io.Dir.WriteFileError ||
    Io.File.SyncError || Io.Dir.RenameError || Io.Dir.CreateDirPathError;

/// Why the file couldn't be written, `e` being what the write failed with, in words a person reads:
/// what a failure to write the state says after the path of the file. Null for an error that is no
/// failure of the disk, such as one of memory or a cancel. Its folder is GitDesk's own, which a
/// refusal names; the other reasons are those of any file (`disk.why`).
pub fn whyNotWritten(e: anyerror) ?[]const u8 {
    return switch (e) {
        error.AccessDenied, error.PermissionDenied => "GitDesk may not write in its folder",
        error.StateUnreadable => null,
        else => disk.why(e, .write),
    };
}

pub const Store = struct {
    gpa: Allocator,
    /// The folder of the file, absolute.
    dir: []const u8,
    /// The state as JSON text, as it is in the file; null until it is read.
    text: ?[]u8 = null,

    pub fn init(gpa: Allocator, dir: []const u8) Allocator.Error!Store {
        return .{ .gpa = gpa, .dir = try gpa.dupe(u8, dir) };
    }

    pub fn deinit(store: *Store) void {
        if (store.text) |text| store.gpa.free(text);
        store.gpa.free(store.dir);
        store.* = undefined;
    }

    /// The state as it is now, allocated in `arena`. The caller has the turn `SavedState`.
    pub fn read(store: *Store, arena: Allocator, io: Io) Error!Saved {
        return store.parsed(arena, io);
    }

    /// Lets `change` alter the state and writes it. `change` is called with
    /// the state, an arena that lives until the state is written, and `args`. The caller has the
    /// turn `SavedState`.
    pub fn update(store: *Store, io: Io, comptime change: anytype, args: anytype) Error!void {
        var scratch: std.heap.ArenaAllocator = .init(store.gpa);
        defer scratch.deinit();
        const arena = scratch.allocator();
        var saved = try store.parsed(arena, io);
        try @call(.auto, change, .{ &saved, arena } ++ args);
        try store.write(arena, io, saved);
    }

    fn parsed(store: *Store, arena: Allocator, io: Io) Error!Saved {
        if (store.text == null) {
            const path = try std.fs.path.join(arena, &.{ store.dir, file_name });
            const limit: Io.Limit = .limited(64 * 1024 * 1024);
            store.text = Io.Dir.cwd().readFileAlloc(io, path, store.gpa, limit) catch |e| switch (e) {
                error.FileNotFound => try store.gpa.dupe(u8, "{}"),
                else => |other| return other,
            };
        }
        var saved = std.json.parseFromSliceLeaky(Saved, arena, store.text.?, read_options) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                // The next start reads the file again.
                store.gpa.free(store.text.?);
                store.text = null;
                return error.StateUnreadable;
            },
        };
        // GitDesk writes a repository once; a file edited by hand may name one twice, which is
        // the one it names first.
        saved.repositories = try withoutDoubles(arena, saved.repositories);
        saved.repositoryGroups = try groupsOfKnown(arena, &saved);
        saved.diff = shown(saved.diff);
        saved.settings.commitTemplates = try withStarterOfNow(arena, saved.settings.commitTemplates);
        return saved;
    }

    /// Writes `saved`, with no current repository: the file names the windows instead.
    fn write(store: *Store, arena: Allocator, io: Io, saved: Saved) Error!void {
        var written = saved;
        written.windows = saved.windowsToOpen();
        written.current = null;
        written.diff = onDisk(saved.diff);
        const options: std.json.Stringify.Options = .{ .whitespace = .indent_2, .emit_null_optional_fields = false };
        const text = try std.json.Stringify.valueAlloc(store.gpa, written, options);
        errdefer store.gpa.free(text);
        const cwd = Io.Dir.cwd();
        try cwd.createDirPath(io, store.dir);
        const path = try std.fs.path.join(arena, &.{ store.dir, file_name });
        const temporary = try std.fs.path.join(arena, &.{ store.dir, file_name ++ ".tmp" });
        {
            // The text is on the disk before the file takes the place of the old one: a crash
            // in between leaves the old state, not an empty file that fails the next start.
            var file = try cwd.createFile(io, temporary, .{});
            defer file.close(io);
            try file.writeStreamingAll(io, text);
            try file.sync(io);
        }
        try cwd.rename(temporary, cwd, path, io);
        if (store.text) |old| store.gpa.free(old);
        store.text = text;
    }
};

/// The diff settings `settings` as the file holds them: the layout Words as `unified` with
/// `words`, which a GitDesk without Words reads as the unified layout
/// (docs/adr/0289-the-diff-compares-by-words.md).
fn onDisk(settings: t.DiffSettings) t.DiffSettings {
    var written = settings;
    written.words = settings.layout == .words;
    if (written.words) written.layout = .unified;
    return written;
}

/// The diff settings `settings` of the file as the app core has them: `words` is the layout.
fn shown(settings: t.DiffSettings) t.DiffSettings {
    var read = settings;
    if (settings.words) read.layout = .words;
    read.words = false;
    return read;
}

/// The starter's text with angle brackets for its placeholders, which a saved state may hold.
const angled_starter_text =
    \\<type>(<optional scope>): <description>
    \\
    \\<Optional body: explain what changed and why.>
    \\
    \\<Optional footer(s), e.g. Refs: #123>
    \\
    \\# Type: what kind of change it is. feat adds a
    \\# feature, fix mends a bug; or build, chore, ci,
    \\# docs, perf, refactor, style, test.
    \\# Scope: the part of the project it touches, such
    \\# as (parser). Without one, remove
    \\# "(<optional scope>)" and keep the colon.
    \\# A breaking change has "!" before the colon, as in
    \\# "feat(api)!: ...", or a footer that starts with
    \\# "BREAKING CHANGE: " and says what breaks.
    \\
;

/// The commit templates `templates`, each whose text is the starter's with angle brackets,
/// unchanged, with the starter's text of placeholders; any other as it was written, its angle
/// brackets plain text
/// (docs/adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md).
fn withStarterOfNow(arena: Allocator, templates: []const t.CommitTemplate) Allocator.Error![]const t.CommitTemplate {
    const read = try arena.dupe(t.CommitTemplate, templates);
    for (read) |*template| {
        if (std.mem.eql(u8, template.text, angled_starter_text)) template.text = t.CommitTemplate.starter.text;
    }
    return read;
}

/// The groups of `saved`, each with the repositories of it the state knows and no group before it
/// names: a file edited by hand may name a repository twice, or one it doesn't list.
fn groupsOfKnown(arena: Allocator, saved: *const Saved) Allocator.Error![]const t.RepositoryGroup {
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    const groups = try arena.alloc(t.RepositoryGroup, saved.repositoryGroups.len);
    for (groups, saved.repositoryGroups) |*out, group| {
        var kept: std.ArrayList([]const u8) = .empty;
        for (group.repositories) |path| {
            if (!saved.knows(path) or (try seen.getOrPut(arena, path)).found_existing) continue;
            try kept.append(arena, path);
        }
        out.* = .{ .name = group.name, .repositories = kept.items };
    }
    return groups;
}

/// `paths` in their order, each where it is named first.
fn withoutDoubles(arena: Allocator, paths: []const []const u8) Allocator.Error![]const []const u8 {
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    var out: std.ArrayList([]const u8) = .empty;
    for (paths) |path| if (!(try seen.getOrPut(arena, path)).found_existing) try out.append(arena, path);
    return out.items;
}

// ---- the changes to the state ----

/// `opened.repository` is one GitDesk knows, with `opened.worktree` open in it, or its own folder.
pub fn open(saved: *Saved, arena: Allocator, opened: t.OpenRepository) Allocator.Error!void {
    const repository = opened.repository;
    if (!saved.knows(repository)) {
        saved.repositories = try std.mem.concat(arena, []const u8, &.{ saved.repositories, &.{repository} });
    }
    var worktrees = try withoutWorktreeOf(saved, arena, repository);
    if (opened.worktree) |worktree| try worktrees.append(arena, .{ .repository = repository, .worktree = worktree });
    saved.worktrees = worktrees.items;
}

/// The repositories that have a worktree open, but `repository`.
fn withoutWorktreeOf(
    saved: *const Saved,
    arena: Allocator,
    repository: []const u8,
) Allocator.Error!std.ArrayList(t.RepositoryWorktree) {
    var rest: std.ArrayList(t.RepositoryWorktree) = .empty;
    for (saved.worktrees) |open_one| {
        if (!std.mem.eql(u8, open_one.repository, repository)) try rest.append(arena, open_one);
    }
    return rest;
}

/// GitDesk forgets `forgotten.repository`.
pub fn forget(saved: *Saved, arena: Allocator, forgotten: t.ForgetRepository) Allocator.Error!void {
    const repository = forgotten.repository;
    var rest: std.ArrayList([]const u8) = .empty;
    for (saved.repositories) |known| {
        if (!std.mem.eql(u8, known, repository)) try rest.append(arena, known);
    }
    saved.repositories = rest.items;
    var aliases: std.ArrayList(t.RepositoryAlias) = .empty;
    for (saved.aliases) |alias| {
        if (!std.mem.eql(u8, alias.repository, repository)) try aliases.append(arena, alias);
    }
    saved.aliases = aliases.items;
    saved.worktrees = (try withoutWorktreeOf(saved, arena, repository)).items;
    try saveTagsToPush(saved, arena, .{ .repository = repository });
    try savePinnedBranches(saved, arena, .{ .repository = repository });
    // It leaves its group, which stays.
    const groups = try arena.alloc(t.RepositoryGroup, saved.repositoryGroups.len);
    for (groups, saved.repositoryGroups) |*out, group| {
        var kept: std.ArrayList([]const u8) = .empty;
        for (group.repositories) |path| if (!std.mem.eql(u8, path, repository)) try kept.append(arena, path);
        out.* = .{ .name = group.name, .repositories = kept.items };
    }
    saved.repositoryGroups = groups;
}

/// The groups of the repositories are `saved_groups.groups` from now on
/// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
pub fn saveRepositoryGroups(saved: *Saved, _: Allocator, saved_groups: t.RepositoryGroups) Allocator.Error!void {
    saved.repositoryGroups = saved_groups.groups;
}

/// The branches of `pinned.repository` pinned to the top of the sidebar are `pinned.branches`:
/// none of it is held where they are none.
pub fn savePinnedBranches(saved: *Saved, arena: Allocator, pinned: t.RepositoryBranches) Allocator.Error!void {
    var rest: std.ArrayList(t.RepositoryBranches) = .empty;
    for (saved.pinnedBranches) |held| {
        if (!std.mem.eql(u8, held.repository, pinned.repository)) try rest.append(arena, held);
    }
    if (pinned.branches.len != 0) try rest.append(arena, pinned);
    saved.pinnedBranches = rest.items;
}

/// The tags of `waiting.repository` that wait for its next push are `waiting.tags`: none of it is
/// held where they are none.
pub fn saveTagsToPush(saved: *Saved, arena: Allocator, waiting: t.RepositoryTags) Allocator.Error!void {
    var rest: std.ArrayList(t.RepositoryTags) = .empty;
    for (saved.tagsToPush) |held| {
        if (!std.mem.eql(u8, held.repository, waiting.repository)) try rest.append(arena, held);
    }
    if (waiting.tags.len != 0) try rest.append(arena, waiting);
    saved.tagsToPush = rest.items;
}

/// The windows open now are those of `open_now.windows`: what a quit saves.
pub fn saveWindows(saved: *Saved, _: Allocator, open_now: t.OpenWindows) Allocator.Error!void {
    saved.windows = open_now.windows;
    saved.current = null;
}

/// `renamed.repository` is shown as `renamed.alias`, or by the last part of its path where that is
/// null: the state holds no alias of it.
pub fn rename(saved: *Saved, arena: Allocator, renamed: t.RepositoryRename) Allocator.Error!void {
    var aliases: std.ArrayList(t.RepositoryAlias) = .empty;
    for (saved.aliases) |held| {
        if (!std.mem.eql(u8, held.repository, renamed.repository)) try aliases.append(arena, held);
    }
    if (renamed.alias) |alias| try aliases.append(arena, .{ .repository = renamed.repository, .alias = alias });
    saved.aliases = aliases.items;
}

pub fn welcomed(saved: *Saved, _: Allocator) Allocator.Error!void {
    saved.welcomeCompleted = true;
}

pub fn showDiffs(saved: *Saved, _: Allocator, settings: t.DiffSettings) Allocator.Error!void {
    saved.diff = settings;
}

/// The history lists its commits with the graph on or off, in the order `options` name.
pub fn listHistory(saved: *Saved, _: Allocator, options: t.HistoryOptions) Allocator.Error!void {
    saved.history = options;
}

/// The app's settings are `settings` from now on.
pub fn saveSettings(saved: *Saved, _: Allocator, settings: t.StateSettings) Allocator.Error!void {
    saved.settings = settings;
}

/// The confirmation of `off.prompt` is not shown.
pub fn promptOff(saved: *Saved, _: Allocator, off: t.PromptOff) Allocator.Error!void {
    switch (off.prompt) {
        inline else => |prompt| @field(saved.settings.prompts, @tagName(prompt)) = false,
    }
}

// ---- tests ----

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "the changes to the state keep the list of repositories and their aliases" {
    var scratch: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    var saved: Saved = .{};
    try open(&saved, arena, .{ .repository = "/r/one" });
    try open(&saved, arena, .{ .repository = "/r/two", .worktree = "/r/two-review" });
    try open(&saved, arena, .{ .repository = "/r/one", .worktree = "/r/one-fix" });
    try expectEqual(2, saved.repositories.len);
    try expectEqual(null, saved.current);
    // Each repository keeps the worktree it has open, and its own folder takes its place.
    try expectEqual(2, saved.worktrees.len);
    try open(&saved, arena, .{ .repository = "/r/one" });
    try expectEqual(1, saved.worktrees.len);
    try expectEqualStrings("/r/two-review", saved.worktrees[0].worktree);

    try rename(&saved, arena, .{ .repository = "/r/two", .alias = "second" });
    try rename(&saved, arena, .{ .repository = "/r/two", .alias = "other" });
    try expectEqual(1, saved.aliases.len);
    try expectEqualStrings("other", saved.aliases[0].alias);
    // Without an alias, the state holds none of it.
    try rename(&saved, arena, .{ .repository = "/r/two" });
    try expectEqual(0, saved.aliases.len);
    try rename(&saved, arena, .{ .repository = "/r/two", .alias = "third" });

    try forget(&saved, arena, .{ .repository = "/r/two" });
    try expectEqual(1, saved.repositories.len);
    try expectEqual(0, saved.aliases.len);
    try expectEqual(0, saved.worktrees.len);
    // Another repository forgotten leaves the worktree one keeps open.
    try open(&saved, arena, .{ .repository = "/r/one", .worktree = "/r/one-fix" });
    try open(&saved, arena, .{ .repository = "/r/two" });
    try forget(&saved, arena, .{ .repository = "/r/two" });
    try expectEqualStrings("/r/one-fix", saved.worktrees[0].worktree);
    try forget(&saved, arena, .{ .repository = "/r/one" });
    try expect(!saved.knows("/r/one"));
}

test "the tags that wait for a push are kept per repository, and go with it" {
    var scratch: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    var saved: Saved = .{};
    try open(&saved, arena, .{ .repository = "/r/one" });
    try open(&saved, arena, .{ .repository = "/r/two" });
    try saveTagsToPush(&saved, arena, .{ .repository = "/r/one", .tags = &.{"v1"} });
    try saveTagsToPush(&saved, arena, .{ .repository = "/r/two", .tags = &.{"v2"} });
    try saveTagsToPush(&saved, arena, .{ .repository = "/r/one", .tags = &.{ "v1", "v1.1" } });
    try expectEqual(2, saved.tagsToPush.len);
    try expectEqualStrings("v1.1", saved.tagsToPush[1].tags[1]);
    // Written and read back; a file without them has none.
    const options: std.json.ParseOptions = .{ .ignore_unknown_fields = true, .allocate = .alloc_always };
    const written = try std.json.Stringify.valueAlloc(arena, saved, .{});
    const back = try std.json.parseFromSliceLeaky(Saved, arena, written, options);
    try expectEqualStrings("/r/one", back.tagsToPush[1].repository);
    try expectEqual(0, (try std.json.parseFromSliceLeaky(Saved, arena, "{}", options)).tagsToPush.len);
    // None left of a repository pushed, and none of one forgotten.
    try saveTagsToPush(&saved, arena, .{ .repository = "/r/one" });
    try expectEqual(1, saved.tagsToPush.len);
    try forget(&saved, arena, .{ .repository = "/r/two" });
    try expectEqual(0, saved.tagsToPush.len);
}

test "the branches pinned are kept per repository, and go with it" {
    var scratch: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    var saved: Saved = .{};
    try open(&saved, arena, .{ .repository = "/r/one" });
    try open(&saved, arena, .{ .repository = "/r/two" });
    try savePinnedBranches(&saved, arena, .{ .repository = "/r/one", .branches = &.{"main"} });
    try savePinnedBranches(&saved, arena, .{ .repository = "/r/two", .branches = &.{"release/2026-12"} });
    try savePinnedBranches(&saved, arena, .{ .repository = "/r/one", .branches = &.{ "main", "team/review" } });
    try expectEqual(2, saved.pinnedBranches.len);
    try expectEqualStrings("team/review", saved.pinnedBranches[1].branches[1]);
    // Written and read back under `pinnedBranches`; a file without them has none.
    const options: std.json.ParseOptions = .{ .ignore_unknown_fields = true, .allocate = .alloc_always };
    const written = try std.json.Stringify.valueAlloc(arena, saved, .{});
    try expect(std.mem.find(u8, written, "\"pinnedBranches\":[") != null);
    const back = try std.json.parseFromSliceLeaky(Saved, arena, written, options);
    try expectEqualStrings("/r/one", back.pinnedBranches[1].repository);
    try expectEqual(0, (try std.json.parseFromSliceLeaky(Saved, arena, "{}", options)).pinnedBranches.len);
    // None left of a repository whose last pin went, and none of one forgotten.
    try savePinnedBranches(&saved, arena, .{ .repository = "/r/one" });
    try expectEqual(1, saved.pinnedBranches.len);
    try forget(&saved, arena, .{ .repository = "/r/two" });
    try expectEqual(0, saved.pinnedBranches.len);
}

test "a quit saves the windows open, and a file of one window opens the window of its current one" {
    var scratch: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const options: std.json.ParseOptions = .{ .ignore_unknown_fields = true, .allocate = .alloc_always };
    const older = try std.json.parseFromSliceLeaky(Saved, arena, "{\"current\":\"/r/one\"}", options);
    try expectEqualStrings("/r/one", older.windowsToOpen()[0]);
    const fresh = try std.json.parseFromSliceLeaky(Saved, arena, "{}", options);
    try expectEqual(0, fresh.windowsToOpen().len);
    var saved = older;
    try saveWindows(&saved, arena, .{ .windows = &.{ "/r/two", "/r/one" } });
    try expectEqual(2, saved.windowsToOpen().len);
    try expectEqualStrings("/r/one", saved.windowsToOpen()[1]);
    // None open at the quit: none opens again, whatever the file named as current.
    try saveWindows(&saved, arena, .{ .windows = &.{} });
    try expectEqual(0, saved.windowsToOpen().len);
}

test "a file without settings has the defaults, and one with some has the rest by default" {
    var scratch: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const options: std.json.ParseOptions = .{ .ignore_unknown_fields = true, .allocate = .alloc_always };
    const older = try std.json.parseFromSliceLeaky(Saved, arena, "{\"welcomeCompleted\":true}", options);
    try expectEqual(t.StateSettings{}, older.settings);
    try expect(older.settings.prompts.forcePushing);
    try expectEqual(.ask, older.settings.branchSwitchBehavior);
    const some = try std.json.parseFromSliceLeaky(Saved, arena,
        \\{"settings":{"prompts":{"undoCommit":false,"gone":true},"branchSwitchBehavior":"stash"}}
    , options);
    try expect(!some.settings.prompts.undoCommit and some.settings.prompts.discardingStash);
    try expectEqual(.stash, some.settings.branchSwitchBehavior);
    // A field GitDesk doesn't keep, such as one of notifications, is skipped as the store reads the
    // file, and the rest read (docs/adr/0257-gitdesk-asks-for-no-permission-to-notify.md).
    const notified = try std.json.parseFromSliceLeaky(Saved, arena,
        \\{"welcomeCompleted":true,"notifications":{"enabled":true},
        \\"settings":{"notifications":true,"branchSwitchBehavior":"bring"}}
    , read_options);
    try expect(notified.welcomeCompleted);
    try expectEqual(.bring, notified.settings.branchSwitchBehavior);
    // So is a prompt GitDesk has no confirmation of, such as discarding changes permanently.
    const permanently = try std.json.parseFromSliceLeaky(Saved, arena,
        \\{"settings":{"prompts":{"discardingChangesPermanently":false,"undoCommit":false}}}
    , read_options);
    try expect(!permanently.settings.prompts.undoCommit and permanently.settings.prompts.discardingChanges);
    // Without the editor and the terminal, each is the default
    // (docs/adr/index.md#0207).
    try expectEqual(null, some.settings.editor);
    try expectEqual(null, some.settings.terminal);

    // The editor and the terminal written, read back, and skipped by a GitDesk that doesn't know them.
    const chosen: Saved = .{ .settings = .{ .editor = .{ .id = "dev.zed.Zed", .name = "Zed" } } };
    const written = try std.json.Stringify.valueAlloc(arena, chosen, .{});
    const back = try std.json.parseFromSliceLeaky(Saved, arena, written, options);
    try expectEqualStrings("Zed", back.settings.editor.?.name);
    try expectEqual(null, back.settings.terminal);
    const Older = struct {
        settings: struct { prompts: t.StatePrompts = .{}, branchSwitchBehavior: t.BranchSwitchBehavior = .ask } = .{},
    };
    const older_reads = try std.json.parseFromSliceLeaky(Older, arena, written, options);
    try expectEqual(.ask, older_reads.settings.branchSwitchBehavior);

    // The pane the settings showed last: a file without it opens at the first, it is written and
    // read back, an older GitDesk skips it, and one this GitDesk doesn't know reads as the first,
    // so a file of a newer GitDesk still starts
    // (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
    try expectEqual(.integrations, older.settings.pane);
    const paned = try std.json.Stringify.valueAlloc(arena, Saved{ .settings = .{ .pane = .prompts } }, .{});
    try expectEqual(.prompts, (try std.json.parseFromSliceLeaky(Saved, arena, paned, read_options)).settings.pane);
    _ = try std.json.parseFromSliceLeaky(Older, arena, paned, options);
    const newer = try std.json.parseFromSliceLeaky(Saved, arena,
        \\{"welcomeCompleted":true,"settings":{"pane":"accounts","branchSwitchBehavior":"stash"}}
    , read_options);
    try expectEqual(.integrations, newer.settings.pane);
    try expectEqual(.stash, newer.settings.branchSwitchBehavior);
    const value = try std.json.parseFromSliceLeaky(std.json.Value, arena, "\"accounts\"", .{});
    try expectEqual(.integrations, try std.json.parseFromValueLeaky(t.SettingsPane, arena, value, .{}));

    // GitDesk's commit templates: a file without the list has the starter, a list saved empty
    // stays empty, they are written and read back in their order, and an older GitDesk skips them
    // (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
    try expectEqual(1, older.settings.commitTemplates.len);
    try expectEqualStrings("Conventional Commits", older.settings.commitTemplates[0].name);
    const emptied = try std.json.Stringify.valueAlloc(arena, Saved{ .settings = .{ .commitTemplates = &.{} } }, .{});
    const none = (try std.json.parseFromSliceLeaky(Saved, arena, emptied, read_options)).settings;
    try expectEqual(0, none.commitTemplates.len);
    const templates: []const t.CommitTemplate = &.{
        .{ .name = "Fix", .text = "fix: \n\n# What broke\n" },
        .{ .name = "Docs", .text = "docs: " },
    };
    const with_templates: Saved = .{ .settings = .{ .commitTemplates = templates } };
    const templated = try std.json.Stringify.valueAlloc(arena, with_templates, .{});
    const read_back = (try std.json.parseFromSliceLeaky(Saved, arena, templated, read_options)).settings;
    try expectEqual(2, read_back.commitTemplates.len);
    try expectEqualStrings("Fix", read_back.commitTemplates[0].name);
    try expectEqualStrings("fix: \n\n# What broke\n", read_back.commitTemplates[0].text);
    try expectEqualStrings("Docs", read_back.commitTemplates[1].name);
    _ = try std.json.parseFromSliceLeaky(Older, arena, templated, options);

    // Whether the sidebar lists the Issues, the milestones and the Reflog: a file without them, an
    // older GitDesk's, shows them; hidden, they are written and read back, and an older GitDesk
    // skips them (docs/decisions.md).
    for (std.enums.values(t.SidebarSection)) |section| {
        try expect(older.settings.shows(section));
        try expect(some.settings.shows(section));
        var settings: t.StateSettings = .{};
        settings.setShows(section, false);
        const hidden = try std.json.Stringify.valueAlloc(arena, Saved{ .settings = settings }, .{});
        const parsed = (try std.json.parseFromSliceLeaky(Saved, arena, hidden, read_options)).settings;
        for (std.enums.values(t.SidebarSection)) |other| try expectEqual(other != section, parsed.shows(other));
        _ = try std.json.parseFromSliceLeaky(Older, arena, hidden, options);
    }

    // The tools the person added: a file without the list has none, they are written and read back
    // in their order, a command not written is none, and an older GitDesk skips them
    // (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
    try expectEqual(0, older.settings.customTools.len);
    const tools: []const t.CustomTool = &.{
        .{ .id = "custom-1", .name = "Beyond Compare", .diff = "bcomp \"$LOCAL\" \"$REMOTE\"" },
        .{ .id = "custom-2", .name = "P4Merge", .merge = "p4merge \"$BASE\"", .trustsExitCode = true },
    };
    const tooled = try std.json.Stringify.valueAlloc(arena, Saved{ .settings = .{ .customTools = tools } }, .{});
    const tools_back = (try std.json.parseFromSliceLeaky(Saved, arena, tooled, read_options)).settings.customTools;
    try expectEqual(2, tools_back.len);
    try expectEqualStrings("custom-1", tools_back[0].id);
    try expectEqualStrings("bcomp \"$LOCAL\" \"$REMOTE\"", tools_back[0].diff.?);
    try expectEqual(null, tools_back[0].merge);
    try expect(!tools_back[0].trustsExitCode);
    try expectEqualStrings("P4Merge", tools_back[1].name);
    try expect(tools_back[1].trustsExitCode);
    const sparse = try std.json.parseFromSliceLeaky(Saved, arena,
        \\{"settings":{"customTools":[{"id":"custom-1","name":"Mine"}]}}
    , read_options);
    try expectEqual(null, sparse.settings.customTools[0].diff);
    _ = try std.json.parseFromSliceLeaky(Older, arena, tooled, options);

    var saved: Saved = .{};
    try promptOff(&saved, arena, .{ .prompt = .removingWorktrees });
    try expect(!saved.settings.prompts.removingWorktrees and saved.settings.prompts.undoCommit);
    try saveSettings(&saved, arena, .{ .branchSwitchBehavior = .bring });
    try expect(saved.settings.prompts.removingWorktrees);
}

test "the layout Words is saved as the unified layout with a field of its own, and read back" {
    var scratch: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const words: t.DiffSettings = .{ .layout = .words, .hideWhitespace = true };
    const written = try std.json.Stringify.valueAlloc(arena, Saved{ .diff = onDisk(words) }, .{});
    try expect(std.mem.find(u8, written, "\"layout\":\"unified\"") != null);
    try expect(std.mem.find(u8, written, "\"words\":true") != null);
    // This GitDesk reads it back as Words.
    const back = shown((try std.json.parseFromSliceLeaky(Saved, arena, written, read_options)).diff);
    try expectEqual(t.DiffSettings{ .layout = .words, .hideWhitespace = true }, back);
    // A GitDesk without Words reads the unified layout, and skips the field.
    const Older = struct {
        diff: struct { layout: enum { unified, split }, hideWhitespace: bool },
    };
    const older = try std.json.parseFromSliceLeaky(Older, arena, written, read_options);
    try expectEqual(.unified, older.diff.layout);
    try expect(older.diff.hideWhitespace);
    // A file without the field, as such a GitDesk writes it, reads as it says, and is written so.
    const before = try std.json.parseFromSliceLeaky(Saved, arena,
        \\{"diff":{"layout":"split","hideWhitespace":false}}
    , read_options);
    const split = shown(before.diff);
    try expectEqual(t.DiffSettings{ .layout = .split, .hideWhitespace = false }, split);
    try expectEqual(split, onDisk(split));
}

test "a saved template with the starter's text in angle brackets, unchanged, is read as the starter" {
    var scratch: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const templates: []const t.CommitTemplate = &.{
        .{ .name = "Conventional", .text = angled_starter_text },
        .{ .name = "Edited", .text = angled_starter_text ++ "# Mine\n" },
        .{ .name = "Fix", .text = "fix(<scope>): \n" },
    };
    const saved: Saved = .{ .settings = .{ .commitTemplates = templates } };
    const written = try std.json.Stringify.valueAlloc(arena, saved, .{});
    const parsed = try std.json.parseFromSliceLeaky(Saved, arena, written, read_options);
    const read = try withStarterOfNow(arena, parsed.settings.commitTemplates);
    try expectEqual(3, read.len);
    // Its name is the person's, kept.
    try expectEqualStrings("Conventional", read[0].name);
    try expectEqualStrings(t.CommitTemplate.starter.text, read[0].text);
    // Another, the starter's edited too, keeps its angle brackets as plain text.
    try expectEqualStrings(angled_starter_text ++ "# Mine\n", read[1].text);
    try expectEqualStrings("fix(<scope>): \n", read[2].text);
}

test "how images are compared is saved in the diff settings, read back, and side by side without it" {
    var scratch: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    var saved: Saved = .{};
    try showDiffs(&saved, arena, .{ .layout = .split, .hideWhitespace = false, .imageCompare = .onionSkin });
    const written = try std.json.Stringify.valueAlloc(arena, Saved{ .diff = onDisk(saved.diff) }, .{});
    try expect(std.mem.find(u8, written, "\"imageCompare\":\"onionSkin\"") != null);
    const back = shown((try std.json.parseFromSliceLeaky(Saved, arena, written, read_options)).diff);
    try expectEqual(t.DiffSettings{ .layout = .split, .hideWhitespace = false, .imageCompare = .onionSkin }, back);
    // A GitDesk that doesn't know the field skips it.
    const Older = struct {
        diff: struct { layout: enum { unified, split }, hideWhitespace: bool, words: bool = false },
    };
    const older = try std.json.parseFromSliceLeaky(Older, arena, written, read_options);
    try expectEqual(.split, older.diff.layout);
    // A file without it, as such a GitDesk writes it, compares the images side by side.
    const before = try std.json.parseFromSliceLeaky(Saved, arena,
        \\{"diff":{"layout":"unified","hideWhitespace":true}}
    , read_options);
    try expectEqual(.twoUp, shown(before.diff).imageCompare);
}
