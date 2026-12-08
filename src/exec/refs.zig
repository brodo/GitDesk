//! The refs of a repository as the status reads them: its branches with their tips, the times of
//! those and their upstreams, the branches of its remotes, the tags asked about, all from one
//! `git for-each-ref`, the counts of each branch against HEAD, and the branches merged into the
//! default one (docs/architecture-executors.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const gitdesk = @import("gitdesk_machine");
const git = @import("git.zig");
const t = gitdesk.types;
const Run = git.Run;

const refs_args = [_][]const u8{
    "for-each-ref",
    "--format=%(refname)%00%(symref)%00%(upstream)%00%(upstream:track)%00%(objectname)%00%(committerdate:unix)",
    "refs/heads",
    "refs/remotes",
};

/// The arguments of the command that lists the refs: the branches, those of the remotes, and the
/// tags `tags` where the repository has them, each by its full ref.
pub fn refsArgs(a: Allocator, tags: []const []const u8) Allocator.Error![]const []const u8 {
    if (tags.len == 0) return &refs_args;
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &refs_args);
    for (tags) |tag| try args.append(a, try std.mem.concat(a, u8, &.{ "refs/tags/", tag }));
    return args.items;
}

/// Of `tags`, those `refs` lacks.
pub fn goneOf(a: Allocator, refs: Refs, tags: []const []const u8) Allocator.Error![]const []const u8 {
    var gone: std.ArrayList([]const u8) = .empty;
    for (tags) |tag| if (!contains(refs.tags, tag)) try gone.append(a, tag);
    return gone.items;
}

/// The default branch of the repository `r` runs in, as a snapshot names it.
/// `current` is the current branch, null when HEAD is detached.
pub fn defaultBranch(r: *Run, current: ?[]const u8) git.Error![]const u8 {
    const refs = try parseRefs(r.arena, try r.out(&refs_args));
    return refs.default orelse localDefault(refs.branches, current);
}

/// The default branch of a repository whose remote names none: `main` or
/// `master` if there is one, else the current branch, else the first there is.
pub fn localDefault(branches: []const []const u8, current: ?[]const u8) []const u8 {
    for ([_][]const u8{ "main", "master" }) |usual| if (contains(branches, usual)) return usual;
    return current orelse if (branches.len != 0) branches[0] else "main";
}

pub const Refs = struct {
    branches: []const []const u8 = &.{},
    /// The sha of the tip of each of `branches`, in its order: empty where git printed none.
    tips: []const []const u8 = &.{},
    /// When the tip of each of `branches` was committed, in its order, in seconds since
    /// 1970-01-01 00:00 UTC: 0 where git printed none.
    committed: []const i64 = &.{},
    /// The branches whose upstream exists.
    published: []const []const u8 = &.{},
    /// The branch the HEAD of a remote names, of `origin` if it has one.
    default: ?[]const u8 = null,
    /// Whether any branch of a remote is known.
    has_remote_refs: bool = false,
    /// The refs of the remotes' branches, their HEADs among them, in git's order: each without
    /// `refs/remotes/`, with the full ref a symref names.
    remote_refs: []const RemoteRef = &.{},
    /// The local branches that have an upstream, in git's order, each with it as a full ref.
    upstreams: []const Tracking = &.{},
    /// The tags listed, by their names: only those asked for are.
    tags: []const []const u8 = &.{},
};

// ---- the counts of the branches against HEAD ----

/// The local branches of `refs` but `current`, each with its tip and the commits it and `head`, the
/// commit HEAD is at, each have that the other hasn't: those `counted` names with `head` have the
/// counts it names, and a branch at `head` has none. git counts the others with one `git for-each-ref` and its
/// `%(ahead-behind:)`, as GitHub Desktop's `getAheadBehind` counts one with `git rev-list
/// --left-right --count`, which a git older than 2.41, which has no such field, runs for each. A
/// branch git can't count has no counts, and the status reads on.
pub fn countBranches(
    r: *Run,
    refs: Refs,
    head: []const u8,
    current: ?[]const u8,
    counted: t.Counted,
) git.Error![]const t.BranchCount {
    const a = r.arena;
    var known: std.StringHashMapUnmanaged(t.AheadBehind) = .empty;
    if (counted.head) |of| if (std.mem.eql(u8, of, head)) {
        for (counted.tips) |tip| try known.put(a, tip.tip, tip.counts);
    };
    var out: std.ArrayList(t.BranchCount) = .empty;
    var asked: std.ArrayList(usize) = .empty;
    for (refs.branches, 0..) |branch, i| {
        const tip = if (i < refs.tips.len) refs.tips[i] else "";
        if (tip.len == 0) continue;
        if (current) |name| if (std.mem.eql(u8, name, branch)) continue;
        const none: t.AheadBehind = .{ .ahead = 0, .behind = 0 };
        const counts = if (std.mem.eql(u8, tip, head)) none else known.get(tip);
        if (counts == null) try asked.append(a, out.items.len);
        try out.append(a, .{ .branch = branch, .tip = tip, .counts = counts });
    }
    if (asked.items.len == 0) return out.items;

    var args: std.ArrayList([]const u8) = .empty;
    const format = try a.print("--format=%(refname)%00%(objectname)%00%(ahead-behind:{s})", .{head});
    try args.appendSlice(a, &.{ "for-each-ref", format });
    for (asked.items) |i| try args.append(a, try std.mem.concat(a, u8, &.{ "refs/heads/", out.items[i].branch }));
    if (r.out(args.items)) |text| {
        readAheadBehind(text, out.items, asked.items);
        return out.items;
    } else |e| if (e != error.GitFailed) return e;
    // A git older than 2.41 counts a branch at a time.
    for (asked.items) |i| {
        const branch = &out.items[i];
        const range = try a.print("{s}...{s}", .{ head, branch.tip });
        const text = r.out(&.{ "rev-list", "--left-right", "--count", "--end-of-options", range, "--" }) catch |e| {
            if (e != error.GitFailed) return e;
            continue;
        };
        var words = std.mem.tokenizeAny(u8, text, " \t\r\n");
        const ahead = std.fmt.parseInt(u32, words.next() orelse continue, 10) catch continue;
        const behind = std.fmt.parseInt(u32, words.next() orelse continue, 10) catch continue;
        branch.counts = .{ .ahead = ahead, .behind = behind };
    }
    return out.items;
}

/// Sets the counts of the branches of `counts` at `asked` from `text`, a line per ref of
/// `%(refname)%00%(objectname)%00%(ahead-behind:<head>)`: the commits the ref has that HEAD hasn't,
/// a space, and those HEAD has that it hasn't. A ref that moved since its tip was read takes the
/// tip counted. git lists the refs in the order of `asked`, its own, and may list more: a ref asked
/// for is a prefix of those under it.
pub fn readAheadBehind(text: []const u8, counts: []t.BranchCount, asked: []const usize) void {
    var next: usize = 0;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, 0);
        const branch = cut(fields.next() orelse continue, "refs/heads/") orelse continue;
        const tip = fields.next() orelse continue;
        var words = std.mem.tokenizeScalar(u8, fields.next() orelse continue, ' ');
        const theirs = std.fmt.parseInt(u32, words.next() orelse continue, 10) catch continue;
        const ours = std.fmt.parseInt(u32, words.next() orelse continue, 10) catch continue;
        for (asked[next..], next..) |i, at| if (std.mem.eql(u8, counts[i].branch, branch)) {
            counts[i].tip = tip;
            counts[i].counts = .{ .ahead = ours, .behind = theirs };
            next = at + 1;
            break;
        };
    }
}

// ---- the marks of the branches against the default one ----

/// The local branches the local branch `default` has every commit of, itself among them, as
/// `git branch --merged` lists them, by their full refs, a line each.
pub fn mergedInto(r: *Run, default: []const u8) git.Error![]const u8 {
    const into = try std.mem.concat(r.arena, u8, &.{ "--merged=refs/heads/", default });
    return r.out(&.{ "for-each-ref", "--format=%(refname)", into, "refs/heads" });
}

/// Each local branch of `refs` with a commit, in git's order, with when its tip was committed and
/// whether it is fully merged into the local branch `default`: `merged`, the output of
/// `mergedInto`, lists it, and it is neither `default` nor at its tip, as Tower marks no branch
/// at the commit of the branch it is compared with (docs/decisions.md).
pub fn branchTipsOf(
    a: Allocator,
    refs: Refs,
    default: []const u8,
    merged: []const u8,
) Allocator.Error![]const t.BranchTip {
    var default_tip: []const u8 = "";
    for (refs.branches, 0..) |branch, i| if (std.mem.eql(u8, branch, default) and i < refs.tips.len) {
        default_tip = refs.tips[i];
    };
    var out: std.ArrayList(t.BranchTip) = .empty;
    for (refs.branches, 0..) |branch, i| {
        const tip = if (i < refs.tips.len) refs.tips[i] else "";
        if (tip.len == 0) continue;
        const listed = listed: {
            var lines = std.mem.tokenizeAny(u8, merged, "\r\n");
            while (lines.next()) |line| {
                if (std.mem.eql(u8, cut(line, "refs/heads/") orelse continue, branch)) break :listed true;
            }
            break :listed false;
        };
        try out.append(a, .{
            .branch = branch,
            .committed = if (i < refs.committed.len) refs.committed[i] else 0,
            .merged = listed and !std.mem.eql(u8, branch, default) and !std.mem.eql(u8, tip, default_tip),
        });
    }
    return out.items;
}

/// A ref under `refs/remotes/`, without that, and the full ref it names where it is a symref.
pub const RemoteRef = struct { ref: []const u8, symref: []const u8 = "" };

/// A local branch, and its upstream as a full ref: `refs/remotes/origin/main`.
pub const Tracking = struct { branch: []const u8, upstream: []const u8 };

/// Reads the output of `git for-each-ref` with the format
/// `%(refname)%00%(symref)%00%(upstream)%00%(upstream:track)%00%(objectname)%00%(committerdate:unix)`.
pub fn parseRefs(a: Allocator, text: []const u8) Allocator.Error!Refs {
    var refs: Refs = .{};
    var branches: std.ArrayList([]const u8) = .empty;
    var tips: std.ArrayList([]const u8) = .empty;
    var committed: std.ArrayList(i64) = .empty;
    var published: std.ArrayList([]const u8) = .empty;
    var remote_refs: std.ArrayList(RemoteRef) = .empty;
    var upstreams: std.ArrayList(Tracking) = .empty;
    var tags: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, 0);
        const name = fields.next() orelse continue;
        const symref = fields.next() orelse "";
        const upstream = fields.next() orelse "";
        const track = fields.next() orelse "";
        const tip = fields.next() orelse "";
        const date = std.mem.trimEnd(u8, fields.next() orelse "", "\r");
        if (cut(name, "refs/heads/")) |branch| {
            try branches.append(a, branch);
            try tips.append(a, tip);
            try committed.append(a, std.fmt.parseInt(i64, date, 10) catch 0);
            if (upstream.len != 0) try upstreams.append(a, .{ .branch = branch, .upstream = upstream });
            if (upstream.len != 0 and !std.mem.eql(u8, track, "[gone]")) try published.append(a, branch);
        } else if (cut(name, "refs/remotes/")) |remote_ref| {
            refs.has_remote_refs = true;
            try remote_refs.append(a, .{ .ref = remote_ref, .symref = symref });
            // `origin/HEAD` points to `refs/remotes/origin/main`.
            const slash = std.mem.findScalar(u8, remote_ref, '/') orelse continue;
            if (!std.mem.eql(u8, remote_ref[slash + 1 ..], "HEAD")) continue;
            const remote = remote_ref[0..slash];
            const target = cut(symref, "refs/remotes/") orelse continue;
            if (target.len <= remote.len + 1 or !std.mem.startsWith(u8, target, remote)) continue;
            if (refs.default == null or std.mem.eql(u8, remote, "origin")) refs.default = target[remote.len + 1 ..];
        } else if (cut(name, "refs/tags/")) |tag| try tags.append(a, tag);
    }
    refs.tags = tags.items;
    refs.branches = branches.items;
    refs.tips = tips.items;
    refs.committed = committed.items;
    refs.published = published.items;
    refs.remote_refs = remote_refs.items;
    refs.upstreams = upstreams.items;
    return refs;
}

/// The branches of the remotes that `refs` holds, in git's order, of the remotes `remotes` lists,
/// as `git remote` printed them: a ref's remote is the longest of them that starts it, followed by
/// a slash, so a remote whose name has one is cut right; a ref no remote starts is left out, and so
/// is the HEAD of each, a symref, which marks the branch it names. Each says which local branch tracks it:
/// `current` if it does, else the first in git's order
/// (docs/adr/index.md#0215).
pub fn remoteBranchesOf(
    a: Allocator,
    refs: Refs,
    remotes: []const u8,
    current: ?[]const u8,
) Allocator.Error![]const t.RemoteBranchInfo {
    var out: std.ArrayList(t.RemoteBranchInfo) = .empty;
    for (refs.remote_refs) |remote_ref| {
        const remote = remoteOf(remote_ref.ref, remotes) orelse continue;
        const branch = remote_ref.ref[remote.len + 1 ..];
        // A HEAD names a branch, which has its own row.
        if (std.mem.eql(u8, branch, "HEAD") or remote_ref.symref.len != 0) continue;
        const full = try std.mem.concat(a, u8, &.{ "refs/remotes/", remote_ref.ref });
        try out.append(a, .{
            .remote = remote,
            .branch = branch,
            .head = namedByHead(refs.remote_refs, remote, full),
            .trackedBy = trackerOf(refs.upstreams, full, current),
        });
    }
    return out.items;
}

/// The remote of `ref`, a ref without `refs/remotes/`: the longest of `remotes` that starts it,
/// followed by a slash and a name; null where none does.
fn remoteOf(ref: []const u8, remotes: []const u8) ?[]const u8 {
    var longest: ?[]const u8 = null;
    var names = std.mem.tokenizeAny(u8, remotes, " \r\n");
    while (names.next()) |name| {
        const rest = std.mem.cutPrefix(u8, ref, name) orelse continue;
        if (rest.len < 2 or rest[0] != '/') continue;
        if (longest == null or name.len > longest.?.len) longest = name;
    }
    return longest;
}

/// Whether the HEAD of `remote` among `remote_refs` names the full ref `full`.
fn namedByHead(remote_refs: []const RemoteRef, remote: []const u8, full: []const u8) bool {
    for (remote_refs) |remote_ref| {
        const rest = std.mem.cutPrefix(u8, remote_ref.ref, remote) orelse continue;
        if (std.mem.eql(u8, rest, "/HEAD")) return std.mem.eql(u8, remote_ref.symref, full);
    }
    return false;
}

/// The local branch of `upstreams` whose upstream is the full ref `full`: `current` if it is one,
/// else the first.
fn trackerOf(upstreams: []const Tracking, full: []const u8, current: ?[]const u8) ?[]const u8 {
    var first: ?[]const u8 = null;
    for (upstreams) |tracking| if (std.mem.eql(u8, tracking.upstream, full)) {
        if (current) |on| if (std.mem.eql(u8, tracking.branch, on)) return tracking.branch;
        if (first == null) first = tracking.branch;
    };
    return first;
}

/// What follows `prefix` in `text`, such as the name of a branch after `refs/heads/`, or a field
/// of a record after its name; null where `text` doesn't start with it or holds nothing more.
pub fn cut(text: []const u8, prefix: []const u8) ?[]const u8 {
    return if (std.mem.startsWith(u8, text, prefix) and text.len > prefix.len) text[prefix.len..] else null;
}

/// Whether `list` holds `item`.
pub fn contains(list: []const []const u8, item: []const u8) bool {
    for (list) |other| if (std.mem.eql(u8, other, item)) return true;
    return false;
}

// ---- tests ----

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "the refs say which branches there are, which are published and which is the default" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "refs/heads/feature/x\x00\x00\x00\n" ++
        "refs/heads/local\x00\x00refs/heads/main\x00\n" ++
        "refs/heads/main\x00\x00refs/remotes/origin/main\x00[ahead 1]\n" ++
        "refs/heads/old\x00\x00refs/remotes/fork/old\x00[gone]\n" ++
        "refs/remotes/fork/HEAD\x00refs/remotes/fork/dev\x00\x00\n" ++
        "refs/remotes/origin/HEAD\x00refs/remotes/origin/trunk\x00\x00\n" ++
        "refs/remotes/origin/main\x00\x00\x00\n";
    const refs = try parseRefs(arena.allocator(), text);
    try expectEqual(4, refs.branches.len);
    try expectEqualStrings("feature/x", refs.branches[0]);
    try expectEqual(2, refs.published.len);
    try expectEqualStrings("main", refs.published[1]);
    try expectEqualStrings("trunk", refs.default.?);
    try expect(refs.has_remote_refs);

    const local = try parseRefs(arena.allocator(), "refs/heads/main\x00\x00\x00\n");
    try expectEqual(null, local.default);
    try expect(!local.has_remote_refs);
}

test "the counts of ahead-behind are of the branches asked, theirs second, with the tip git counted" {
    var counts = [_]t.BranchCount{
        .{ .branch = "a", .tip = "a1" },
        .{ .branch = "b", .tip = "b1", .counts = .{ .ahead = 0, .behind = 0 } },
        .{ .branch = "c", .tip = "c1" },
        .{ .branch = "d", .tip = "d1" },
    };
    // `b` is not asked about, `d` git can't count, and `c` moved since its tip was read.
    const text = "refs/heads/a\x00a1\x003 1\n" ++ "refs/heads/c\x00c2\x000 2\n" ++ "refs/heads/d\x00d1\x00\n";
    readAheadBehind(text, &counts, &.{ 0, 2, 3 });
    try expectEqual(t.AheadBehind{ .ahead = 1, .behind = 3 }, counts[0].counts.?);
    try expectEqual(t.AheadBehind{ .ahead = 0, .behind = 0 }, counts[1].counts.?);
    try expectEqual(t.AheadBehind{ .ahead = 2, .behind = 0 }, counts[2].counts.?);
    try expectEqualStrings("c2", counts[2].tip);
    try expectEqual(null, counts[3].counts);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const refs = try parseRefs(arena.allocator(), "refs/heads/main\x00\x00\x00\x00f00d\x001794920580\n");
    try expectEqualStrings("f00d", refs.tips[0]);
    try expectEqual(1794920580, refs.committed[0]);
}

test "a branch is fully merged where the default branch has its commits and another tip" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = "refs/heads/done\x00\x00\x00\x00d1\x00100\n" ++
        "refs/heads/main\x00\x00\x00\x00m1\x00300\n" ++
        "refs/heads/new\x00\x00\x00\x00m1\x00300\n" ++
        "refs/heads/wip\x00\x00\x00\x00w1\x00200\n";
    const refs = try parseRefs(a, text);
    // `new` is at main's tip, as a branch just made: not merged, as main is not.
    const merged = "refs/heads/done\nrefs/heads/main\nrefs/heads/new\n";
    const tips = try branchTipsOf(a, refs, "main", merged);
    try expectEqual(4, tips.len);
    const Want = struct { []const u8, i64, bool };
    const wanted = [_]Want{
        .{ "done", 100, true },
        .{ "main", 300, false },
        .{ "new", 300, false },
        .{ "wip", 200, false },
    };
    for (wanted, tips) |want, got| {
        try expectEqualStrings(want[0], got.branch);
        try expectEqual(want[1], got.committed);
        try expectEqual(want[2], got.merged);
    }
}

test "the remotes' branches are cut by the longest remote, marked by its HEAD, and say who tracks them" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = "refs/heads/a\x00\x00refs/remotes/team/one/main\x00\n" ++
        "refs/heads/b\x00\x00refs/remotes/team/one/main\x00\n" ++
        "refs/heads/main\x00\x00refs/remotes/origin/main\x00\n" ++
        "refs/remotes/gone/x\x00\x00\x00\n" ++
        "refs/remotes/origin/HEAD\x00refs/remotes/origin/main\x00\x00\n" ++
        "refs/remotes/origin/feature/x\x00\x00\x00\n" ++
        "refs/remotes/origin/main\x00\x00\x00\n" ++
        "refs/remotes/team/main\x00\x00\x00\n" ++
        "refs/remotes/team/one/HEAD\x00refs/remotes/team/one/side\x00\x00\n" ++
        "refs/remotes/team/one/main\x00\x00\x00\n" ++
        "refs/remotes/team/one/side\x00\x00\x00\n";
    const refs = try parseRefs(a, text);
    const Want = struct { []const u8, []const u8, bool, ?[]const u8 };
    const wanted = [_]Want{
        .{ "origin", "feature/x", false, null },
        .{ "origin", "main", true, "main" },
        .{ "team", "main", false, null },
        .{ "team/one", "main", false, "a" },
        .{ "team/one", "side", true, null },
    };
    // `gone` is no remote `git remote` lists: its ref is left out.
    const listed = try remoteBranchesOf(a, refs, "origin\nteam\nteam/one\n", "main");
    try expectEqual(wanted.len, listed.len);
    for (wanted, listed) |want, got| {
        try expectEqualStrings(want[0], got.remote);
        try expectEqualStrings(want[1], got.branch);
        try expectEqual(want[2], got.head);
        if (want[3]) |by| try expectEqualStrings(by, got.trackedBy.?) else try expectEqual(null, got.trackedBy);
    }
    // The current branch tracks it before the first by name.
    const on_b = try remoteBranchesOf(a, refs, "origin\nteam\nteam/one\n", "b");
    try expectEqualStrings("b", on_b[3].trackedBy.?);
    // Without `team/one`, its refs are `team`'s.
    const one_less = try remoteBranchesOf(a, refs, "origin\nteam\n", null);
    try expectEqualStrings("one/main", one_less[3].branch);
    try expectEqual(0, (try remoteBranchesOf(a, refs, "", null)).len);
}
