//! The app state that survives a restart: whether the onboarding is done,
//! the repositories GitDesk knows, the current one, their aliases, the
//! worktree each has open, how a diff is shown and the app's settings. It is one JSON file,
//! `state.json`, in the folder the core
//! is given (docs/adr/0042-executors-run-the-git-command-line.md).
//!
//! The file is read once and written whole after every change, to a
//! temporary file that is synced to the disk and then takes its place. A file that is missing is a
//! fresh state; one that can't be read fails the start.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const gitdesk = @import("gitdesk_machine");
const t = gitdesk.types;

pub const file_name = "state.json";

/// What the file holds. A field it lacks has its default, and one it has
/// that GitDesk doesn't know is skipped, so the file of another version reads.
pub const Saved = struct {
    welcomeCompleted: bool = false,
    /// The paths of the working trees, in the order they were added.
    repositories: []const []const u8 = &.{},
    current: ?[]const u8 = null,
    aliases: []const t.RepositoryAlias = &.{},
    diff: t.DiffSettings = .{ .layout = .unified, .hideWhitespace = false },
    /// The repositories that have another of their worktrees open in place of their own folder.
    worktrees: []const t.RepositoryWorktree = &.{},
    /// The app's settings; a file written before they were kept has the defaults, and a setting
    /// it lacks has its own
    /// (docs/adr/0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md).
    settings: t.StateSettings = .{},

    pub fn knows(saved: *const Saved, repository: []const u8) bool {
        for (saved.repositories) |known| if (std.mem.eql(u8, known, repository)) return true;
        return false;
    }
};

pub const Error = error{
    /// The file is there and is not what GitDesk wrote.
    StateUnreadable,
} || Allocator.Error || Io.Cancelable || Io.Dir.ReadFileAllocError || Io.Dir.WriteFileError ||
    Io.File.SyncError || Io.Dir.RenameError || Io.Dir.CreateDirPathError;

pub const Store = struct {
    gpa: Allocator,
    /// The folder of the file, absolute.
    dir: []const u8,
    mutex: Io.Mutex = .init,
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

    /// The state as it is now, allocated in `arena`.
    pub fn read(store: *Store, arena: Allocator, io: Io) Error!Saved {
        try store.mutex.lock(io);
        defer store.mutex.unlock(io);
        return store.parsed(arena, io);
    }

    /// Lets `change` alter the state and writes it. `change` is called with
    /// the state, an arena that lives until the state is written, and `args`.
    pub fn update(store: *Store, io: Io, comptime change: anytype, args: anytype) Error!void {
        try store.mutex.lock(io);
        defer store.mutex.unlock(io);
        var scratch: std.heap.ArenaAllocator = .init(store.gpa);
        defer scratch.deinit();
        const arena = scratch.allocator();
        var saved = try store.parsed(arena, io);
        try @call(.auto, change, .{ &saved, arena } ++ args);
        try store.write(arena, io, saved);
    }

    /// The caller holds the mutex.
    fn parsed(store: *Store, arena: Allocator, io: Io) Error!Saved {
        if (store.text == null) {
            const path = try std.fs.path.join(arena, &.{ store.dir, file_name });
            const limit: Io.Limit = .limited(64 * 1024 * 1024);
            store.text = Io.Dir.cwd().readFileAlloc(io, path, store.gpa, limit) catch |e| switch (e) {
                error.FileNotFound => try store.gpa.dupe(u8, "{}"),
                else => |other| return other,
            };
        }
        return std.json.parseFromSliceLeaky(Saved, arena, store.text.?, .{
            .ignore_unknown_fields = true,
            .allocate = .alloc_always,
        }) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                // The next start reads the file again.
                store.gpa.free(store.text.?);
                store.text = null;
                return error.StateUnreadable;
            },
        };
    }

    /// The caller holds the mutex.
    fn write(store: *Store, arena: Allocator, io: Io, saved: Saved) Error!void {
        const text = try std.json.Stringify.valueAlloc(store.gpa, saved, .{ .whitespace = .indent_2 });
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

// ---- the changes to the state ----

/// `opened.repository` is one GitDesk knows, and the current one, with `opened.worktree` open in it,
/// or its own folder.
pub fn open(saved: *Saved, arena: Allocator, opened: t.OpenRepository) Allocator.Error!void {
    const repository = opened.repository;
    if (!saved.knows(repository)) {
        saved.repositories = try std.mem.concat(arena, []const u8, &.{ saved.repositories, &.{repository} });
    }
    saved.current = repository;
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

/// GitDesk forgets `forgotten.repository`; `forgotten.current` is the current one afterwards, with
/// `forgotten.worktree` open in it, or its own folder.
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
    saved.current = forgotten.current;
    const current = forgotten.current orelse return;
    var worktrees = try withoutWorktreeOf(saved, arena, current);
    if (forgotten.worktree) |worktree| try worktrees.append(arena, .{ .repository = current, .worktree = worktree });
    saved.worktrees = worktrees.items;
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

/// The app's settings are `settings` from now on.
pub fn saveSettings(saved: *Saved, _: Allocator, settings: t.StateSettings) Allocator.Error!void {
    saved.settings = settings;
}

/// The confirmation of `off.prompt` is not shown any more.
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
    try expectEqualStrings("/r/one", saved.current.?);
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

    try forget(&saved, arena, .{ .repository = "/r/two", .current = "/r/one" });
    try expectEqual(1, saved.repositories.len);
    try expectEqual(0, saved.aliases.len);
    try expectEqual(0, saved.worktrees.len);
    // The one current afterwards keeps the worktree it opens in.
    try open(&saved, arena, .{ .repository = "/r/two" });
    try forget(&saved, arena, .{ .repository = "/r/two", .current = "/r/one", .worktree = "/r/one-fix" });
    try expectEqualStrings("/r/one-fix", saved.worktrees[0].worktree);
    try forget(&saved, arena, .{ .repository = "/r/one" });
    try expectEqual(null, saved.current);
    try expect(!saved.knows("/r/one"));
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
    // Without the editor and the terminal, each is the default
    // (docs/adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md).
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

    var saved: Saved = .{};
    try promptOff(&saved, arena, .{ .prompt = .removingWorktrees });
    try expect(!saved.settings.prompts.removingWorktrees and saved.settings.prompts.undoCommit);
    try saveSettings(&saved, arena, .{ .branchSwitchBehavior = .bring });
    try expect(saved.settings.prompts.removingWorktrees);
}
