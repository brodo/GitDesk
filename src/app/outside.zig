//! A request from outside GitDesk: the URL the command line tool sends, or a folder the Dock or
//! `open` hands the app, read into what it asks (`read`); and what the window of the repository it
//! found is to show (`Found`), which `Op.OpenFromOutside` leaves for that window once `Git.Locate`
//! said what the folder holds (`located`)
//! (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md). The steps of the calls
//! are in `arrival.zig`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const texts = @import("texts.zig");
const t = core.t;
const eql = core.eql;
const must = uim.must;

/// The scheme of the URLs the command line tool sends, which only the app reads: the app claims
/// it nowhere, and the tool names the app it sends it to.
pub const scheme = "x-gitdesk://";

/// What the request of `url` asks, its values decoded into `a`; null for a URL that is none of the
/// tool's: another scheme or command, a key it doesn't send, a value missing, or a path that is
/// not absolute.
pub fn read(a: Allocator, url: []const u8) ?t.Outside {
    const rest = std.mem.cutPrefix(u8, url, scheme) orelse return null;
    const command, const query = std.mem.cut(u8, rest, "?") orelse return null;
    var path: ?[]const u8 = null;
    var show: ?[]const u8 = null;
    var ref: ?[]const u8 = null;
    var source: ?[]const u8 = null;
    var pairs = std.mem.splitScalar(u8, query, '&');
    while (pairs.next()) |pair| {
        const key, const encoded = std.mem.cut(u8, pair, "=") orelse return null;
        const value = std.Uri.percentDecodeInPlace(must(a.dupe(u8, encoded)));
        const slot = if (eql(key, "path")) &path else if (eql(key, "show")) &show else if (eql(key, "ref"))
            &ref
        else if (eql(key, "url")) &source else return null;
        // A key is sent once.
        if (slot.* != null) return null;
        slot.* = value;
    }
    if (eql(command, "clone")) {
        if (path != null or show != null or ref != null) return null;
        const cloned = source orelse return null;
        return if (cloned.len == 0) null else .{ .shows = .clone, .at = cloned };
    }
    if (!eql(command, "open") or source != null) return null;
    const at = path orelse return null;
    if (!std.fs.path.isAbsolute(at)) return null;
    const shows: t.Shows = if (show) |named| switch (std.meta.stringToEnum(t.Shows, named) orelse return null) {
        .history, .commit, .blame => |shown| shown,
        .repository, .clone => return null,
    } else .repository;
    // A commit is named; a branch may be, of a history alone.
    if (ref) |named| if (named.len == 0 or shows == .repository or shows == .blame) return null;
    if (shows == .commit and ref == null) return null;
    return .{ .shows = shows, .at = at, .ref = ref };
}

/// A folder handed to the app, as the Dock or `open` hands one: its repository, as `gitdesk
/// <folder>` asks for it.
pub fn folder(a: Allocator, path: []const u8) ?t.Outside {
    if (!std.fs.path.isAbsolute(path)) return null;
    return .{ .at = must(a.dupe(u8, path)) };
}

/// What `Git.Locate` is to look for, of what `asked` asks; null for a clone, which looks for
/// nothing.
pub fn locateOf(asked: t.Outside) ?t.LocateRequest {
    return switch (asked.shows) {
        .clone => null,
        .repository => .{ .path = asked.at },
        .history => if (asked.ref) |branch| .{ .path = asked.at, .look = .branch, .ref = branch } else .{
            .path = asked.at,
        },
        .commit => .{ .path = asked.at, .look = .commit, .ref = asked.ref },
        .blame => .{ .path = asked.at, .look = .file },
    };
}

/// What the window a request from outside GitDesk found is to show, until it shows it: the
/// window of `repository`, of the list, or the window of none for null.
pub const Found = struct {
    repository: ?[]const u8 = null,
    /// The working tree of `repository` that holds the folder, a worktree of it or its own
    /// folder, which the window opens before it shows the rest; null for the window of none.
    worktree: ?[]const u8 = null,
    shows: t.Arrival,
    /// The history: the branch it names, null for that of the branch checked out.
    branch: ?[]const u8 = null,
    /// The history: the commit selected, by its full sha; null for none.
    sha: ?[]const u8 = null,
    /// The history: the commit is held by what is checked out, else by the local branches
    /// `holders` names.
    in_head: bool = false,
    holders: []const []const u8 = &.{},
    /// The history: why it can't be shown, which is the window's error: a branch or a commit the
    /// repository doesn't have.
    problem: ?[]const u8 = null,
    /// The dialog that adds a repository: its folder; the dialog that clones one: its URL.
    value: ?[]const u8 = null,
    /// The area Files: the file selected, by its path from the top of the working tree; null for
    /// none, where a folder was named.
    file: ?[]const u8 = null,
};

/// What the window of the repository `asked` found is to show, of what `Git.Locate` found, and
/// the repository of the list whose window shows it; null for the window of none. `known` is the
/// list; the words of a problem are allocated in `a`.
pub fn located(a: Allocator, known: []const []const u8, asked: t.Outside, locate: ?t.Located) Found {
    const where = locate orelse return .{ .shows = .clone, .value = asked.at };
    // A folder in no working tree, or in one that is none of the list, is added.
    const top = where.top orelse return .{ .shows = .addLocal, .value = asked.at };
    const repository = listed(known, top) orelse if (where.main) |main| listed(known, main) else null;
    const listed_as = repository orelse return .{ .shows = .addLocal, .value = top };
    var shown: Found = .{ .repository = listed_as, .worktree = top, .shows = .none };
    const name = forms.lastPart(listed_as);
    switch (asked.shows) {
        .clone, .repository => {},
        .history => {
            shown.shows = .history;
            if (asked.ref) |branch| {
                shown.branch = branch;
                if (!where.branch) shown.problem = texts.noBranch(a, branch, name);
            }
        },
        .commit => {
            shown.shows = .history;
            const sha = where.sha orelse {
                shown.problem = texts.noCommit(a, asked.ref.?, name);
                return shown;
            };
            shown.sha = sha;
            shown.in_head = where.inHead;
            shown.holders = where.holders;
            if (!where.inHead and where.holders.len == 0) shown.problem = texts.noBranchHolds(a, sha);
        },
        .blame => {
            shown.shows = .files;
            shown.file = where.file;
        },
    }
    return shown;
}

/// The repository of the list at `path`; null where the list holds none there.
fn listed(known: []const []const u8, path: []const u8) ?[]const u8 {
    for (known) |repository| if (eql(repository, path)) return repository;
    return null;
}

/// What the window of the repository `repository`, null for the window of none, is to show of
/// `arriving`, with the working tree `open` open in it: first the working tree the request came
/// from, where it is another.
pub fn shownIn(arriving: ?Found, repository: ?[]const u8, open: ?[]const u8) t.Arrival {
    const arrival = arriving orelse return .none;
    if (!core.optionalEql(arrival.repository, repository)) return .none;
    if (arrival.worktree) |tree| if (!core.optionalEql(tree, open)) return .worktree;
    return arrival.shows;
}

/// The working tree `Op.ArriveInWorktree` opens in the window of `arrival`'s repository: a worktree
/// of it, or its own folder, which is no worktree.
pub fn worktreeOf(arrival: Found) t.OpenRepository {
    const repository = arrival.repository.?;
    const tree = arrival.worktree.?;
    return .{ .repository = repository, .worktree = if (eql(tree, repository)) null else tree };
}

test "a URL of the tool reads as what it asks, and one of another's as nothing" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const opened = read(a, "x-gitdesk://open?path=%2Fr%2Fmy%20app").?;
    try std.testing.expectEqual(t.Shows.repository, opened.shows);
    try std.testing.expectEqualStrings("/r/my app", opened.at);
    const commit = read(a, "x-gitdesk://open?path=%2Fr&show=commit&ref=HEAD~3").?;
    try std.testing.expectEqual(t.Shows.commit, commit.shows);
    try std.testing.expectEqualStrings("HEAD~3", commit.ref.?);
    const history = read(a, "x-gitdesk://open?path=%2Fr&show=history").?;
    try std.testing.expectEqual(t.Shows.history, history.shows);
    try std.testing.expectEqual(null, history.ref);
    const blame = read(a, "x-gitdesk://open?path=%2Fr%2Fsrc%2Fa.txt&show=blame").?;
    try std.testing.expectEqual(t.Shows.blame, blame.shows);
    try std.testing.expectEqualStrings("/r/src/a.txt", blame.at);
    const clone = read(a, "x-gitdesk://clone?url=https%3A%2F%2Fexample.com%2Fa.git").?;
    try std.testing.expectEqualStrings("https://example.com/a.git", clone.at);
    for ([_][]const u8{
        "x-github-client://open?path=%2Fr",
        "x-gitdesk://open?path=r",
        "x-gitdesk://open?path=%2Fr&path=%2Fs",
        "x-gitdesk://open?path=%2Fr&show=commit",
        "x-gitdesk://open?path=%2Fr&ref=main",
        "x-gitdesk://open?path=%2Fr%2Fa.txt&show=blame&ref=main",
        "x-gitdesk://open?path=%2Fr&color=red",
        "x-gitdesk://clone?url=",
        "x-gitdesk://push?path=%2Fr",
        "x-gitdesk://open",
    }) |url| try std.testing.expectEqual(null, read(a, url));
}

test "a folder in no repository of the list is added, and one of a worktree opens its repository" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const known: []const []const u8 = &.{ "/r/app", "/r/lib" };
    const nowhere = located(a, known, .{ .at = "/tmp/x" }, .{});
    try std.testing.expectEqual(t.Arrival.addLocal, nowhere.shows);
    try std.testing.expectEqualStrings("/tmp/x", nowhere.value.?);
    const unknown = located(a, known, .{ .at = "/r/new/src" }, .{ .top = "/r/new" });
    try std.testing.expectEqualStrings("/r/new", unknown.value.?);
    const worktree = located(a, known, .{ .at = "/r/app-fix" }, .{ .top = "/r/app-fix", .main = "/r/app" });
    try std.testing.expectEqualStrings("/r/app", worktree.repository.?);
    try std.testing.expectEqual(t.Arrival.none, worktree.shows);
    // Its window switches to the worktree first, and then shows what was asked; the window of
    // another working tree of it switches to that one.
    try std.testing.expectEqual(t.Arrival.worktree, shownIn(worktree, "/r/app", "/r/app"));
    try std.testing.expectEqual(t.Arrival.none, shownIn(worktree, "/r/app", "/r/app-fix"));
    try std.testing.expectEqualStrings("/r/app-fix", worktreeOf(worktree).worktree.?);
    const own = located(a, known, .{ .at = "/r/app" }, .{ .top = "/r/app" });
    try std.testing.expectEqual(t.Arrival.worktree, shownIn(own, "/r/app", "/r/app-fix"));
    try std.testing.expectEqual(null, worktreeOf(own).worktree);
    const branch = located(a, known, .{ .shows = .history, .at = "/r/lib", .ref = "x" }, .{ .top = "/r/lib" });
    try std.testing.expectEqualStrings("There is no branch \"x\" in lib.", branch.problem.?);
    const orphan = located(a, known, .{ .shows = .commit, .at = "/r/lib", .ref = "v1" }, .{
        .top = "/r/lib",
        .sha = "1a2b3c4d5e6f",
    });
    try std.testing.expectEqualStrings("No branch holds the commit 1a2b3c4.", orphan.problem.?);
    try std.testing.expectEqual(t.Arrival.history, shownIn(orphan, "/r/lib", "/r/lib"));
    try std.testing.expectEqual(t.Arrival.none, shownIn(orphan, null, null));
    const cloned = located(a, known, .{ .shows = .clone, .at = "https://h/a.git" }, null);
    try std.testing.expectEqual(t.Arrival.clone, shownIn(cloned, null, null));
    const blamed = located(a, known, .{ .shows = .blame, .at = "/r/lib/src/a.txt" }, .{
        .top = "/r/lib",
        .file = "src/a.txt",
    });
    try std.testing.expectEqual(t.Arrival.files, shownIn(blamed, "/r/lib", "/r/lib"));
    try std.testing.expectEqualStrings("src/a.txt", blamed.file.?);
}
