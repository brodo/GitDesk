//! What git's config says of the branches and the remotes: the remote each branch's fetch, pull and
//! push use, how a pull of it brings the commits it fetched, the URL of each remote, and the parent
//! each branch is stacked on, with the commits of it the branch lacks
//! (docs/architecture-executors.md, docs/adr/0299-a-branch-is-stacked-on-its-parent.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const t = @import("gitdesk_machine").types;
const git = @import("git.zig");

/// The remote each branch names in git's config, with a branch to merge or without one, and how a
/// pull of each brings the commits it fetched, with the keys a pull falls back on, and the URLs of
/// the remotes, and the parent each branch is stacked on with its base (`stack.zig`), and git-flow's
/// setup and the bases its Starts kept: a key and its
/// value after a line end, which NUL ends; a key set without a value has no line end. git matches
/// keys whose section and name it writes in lower case, and says that none is set with exit code 1.
pub const branch_remotes_args = [_][]const u8{
    "config",
    "--null",
    "--get-regexp",
    "^(branch\\..*\\.(remote|rebase|gitdeskparent|gitdeskbase)|remote\\..*\\.url|pull\\.rebase|rebase\\.autostash" ++
        "|gitflow\\.(branch\\.(master|develop|.*\\.base)|prefix\\..*))$",
};

// ---- git-flow (docs/adr/0300-branches-follow-a-workflow.md) ----

/// The setup of git-flow `configured` holds, git's config as `branch_remotes_args` prints it, with
/// the last value of each key; null unless it names two branches among `branches`, the local
/// branches, that differ, and a prefix, as git-flow AVH's `gitflow_is_initialized` says a
/// repository is set up. A prefix it lacks is git-flow's. Of the bases, those of the local
/// branches, each with its last value.
pub fn gitFlowOf(a: Allocator, configured: []const u8, branches: []const []const u8) Allocator.Error!?t.GitFlow {
    var production: ?[]const u8 = null;
    var development: ?[]const u8 = null;
    var prefixes: t.GitFlowPrefixes = .{};
    var any_prefix = false;
    var bases: std.ArrayList(t.GitFlowBase) = .empty;
    var entries = std.mem.splitScalar(u8, configured, 0);
    while (entries.next()) |entry| {
        const end = std.mem.findScalar(u8, entry, '\n');
        const key = entry[0 .. end orelse entry.len];
        const value = if (end) |at| entry[at + 1 ..] else "";
        if (std.mem.eql(u8, key, "gitflow.branch.master")) {
            production = value;
        } else if (std.mem.eql(u8, key, "gitflow.branch.develop")) {
            development = value;
        } else if (std.mem.cutPrefix(u8, key, "gitflow.branch.")) |rest| {
            const branch = std.mem.cutSuffix(u8, rest, ".base") orelse continue;
            if (!has(branches, branch)) continue;
            const known = for (bases.items) |*b| {
                if (std.mem.eql(u8, b.branch, branch)) break b;
            } else null;
            if (known) |b| b.base = value else try bases.append(a, .{ .branch = branch, .base = value });
        } else if (std.mem.cutPrefix(u8, key, "gitflow.prefix.")) |kind| {
            any_prefix = true;
            inline for (.{ "feature", "bugfix", "release", "hotfix", "support" }) |name| {
                if (std.mem.eql(u8, kind, name)) @field(prefixes, name) = value;
            }
            if (std.mem.eql(u8, kind, "versiontag")) prefixes.versionTag = value;
        }
    }
    const master = production orelse return null;
    const develop = development orelse return null;
    if (!any_prefix or std.mem.eql(u8, master, develop)) return null;
    if (!has(branches, master) or !has(branches, develop)) return null;
    return .{ .production = master, .development = develop, .prefixes = prefixes, .bases = bases.items };
}

/// The commands that write the setup of git-flow `flow`, as `git flow init` writes its keys into
/// the repository's config: each a `git config` with its arguments.
pub fn gitFlowKeys(a: Allocator, flow: t.GitFlow) Allocator.Error![]const []const []const u8 {
    const p = flow.prefixes;
    const pairs = [_][2][]const u8{
        .{ "gitflow.branch.master", flow.production },
        .{ "gitflow.branch.develop", flow.development },
        .{ "gitflow.prefix.feature", p.feature },
        .{ "gitflow.prefix.bugfix", p.bugfix },
        .{ "gitflow.prefix.release", p.release },
        .{ "gitflow.prefix.hotfix", p.hotfix },
        .{ "gitflow.prefix.support", p.support },
        .{ "gitflow.prefix.versiontag", p.versionTag },
    };
    const out = try a.alloc([]const []const u8, pairs.len);
    for (out, pairs) |*args, pair| args.* = try a.dupe([]const u8, &.{ "config", "--local", pair[0], pair[1] });
    return out;
}

/// The remotes `remotes` lists, as `git remote` printed them, each with its first URL and the
/// local branches whose config names it, sorted by name, as `configured`, what
/// `branch_remotes_args` printed, says.
pub fn remotesOf(a: Allocator, configured: []const u8, remotes: []const u8) Allocator.Error![]const t.RemoteInfo {
    var out: std.ArrayList(t.RemoteInfo) = .empty;
    var names = std.mem.tokenizeAny(u8, remotes, " \r\n");
    while (names.next()) |name| {
        var url: ?[]const u8 = null;
        var tracking: std.ArrayList([]const u8) = .empty;
        var entries = std.mem.splitScalar(u8, configured, 0);
        while (entries.next()) |entry| {
            const end = std.mem.findScalar(u8, entry, '\n') orelse continue;
            const key = entry[0..end];
            const value = entry[end + 1 ..];
            if (std.mem.cutPrefix(u8, key, "remote.")) |subsection| {
                const of = std.mem.cutSuffix(u8, subsection, ".url") orelse continue;
                if (url == null and std.mem.eql(u8, of, name)) url = value;
            } else if (std.mem.cutPrefix(u8, key, "branch.")) |subsection| {
                const branch = std.mem.cutSuffix(u8, subsection, ".remote") orelse continue;
                if (!std.mem.eql(u8, value, name)) continue;
                // git takes the last value of a key that is set more than once: a branch is listed
                // once, where its last value names the remote.
                if (lastRemoteOf(configured, branch)) |last| if (!std.mem.eql(u8, last, name)) continue;
                const listed = for (tracking.items) |known| {
                    if (std.mem.eql(u8, known, branch)) break true;
                } else false;
                if (!listed) try tracking.append(a, branch);
            }
        }
        std.mem.sort([]const u8, tracking.items, {}, struct {
            fn lessThan(_: void, x: []const u8, y: []const u8) bool {
                return std.mem.lessThan(u8, x, y);
            }
        }.lessThan);
        try out.append(a, .{ .name = name, .url = url, .trackedBy = tracking.items });
    }
    return out.items;
}

/// The last remote `configured` names for `branch`; null for none.
fn lastRemoteOf(configured: []const u8, branch: []const u8) ?[]const u8 {
    var named: ?[]const u8 = null;
    var entries = std.mem.splitScalar(u8, configured, 0);
    while (entries.next()) |entry| {
        const end = std.mem.findScalar(u8, entry, '\n') orelse continue;
        const subsection = std.mem.cutPrefix(u8, entry[0..end], "branch.") orelse continue;
        const of = std.mem.cutSuffix(u8, subsection, ".remote") orelse continue;
        if (std.mem.eql(u8, of, branch)) named = entry[end + 1 ..];
    }
    return named;
}

/// The remote that fetch, pull and push of `branch` use: the one `branch.<name>.remote` names,
/// with a branch to merge or without one, else `origin`, else the first there is
/// (docs/adr/index.md#0148).
/// `configured` is what `branch_remotes_args` printed, `remotes` what `git remote` printed, and
/// `branch` is null when HEAD is detached. Null without a remote.
pub fn remoteNameOf(configured: []const u8, branch: ?[]const u8, remotes: []const u8) ?[]const u8 {
    var names = std.mem.tokenizeAny(u8, remotes, " \r\n");
    const first = names.peek() orelse return null;
    // git takes the last value of a key that is set more than once.
    var named: ?[]const u8 = null;
    var entries = std.mem.splitScalar(u8, configured, 0);
    if (branch) |current| while (entries.next()) |entry| {
        const end = std.mem.findScalar(u8, entry, '\n') orelse continue;
        const subsection = std.mem.cutPrefix(u8, entry[0..end], "branch.") orelse continue;
        const of = std.mem.cutSuffix(u8, subsection, ".remote") orelse continue;
        if (std.mem.eql(u8, of, current)) named = entry[end + 1 ..];
    };
    // A remote `.` is the repository itself, which is none.
    if (named) |remote| if (remote.len != 0 and !std.mem.eql(u8, remote, ".")) return remote;
    while (names.next()) |name| if (std.mem.eql(u8, name, "origin")) return name;
    return first;
}

/// How a pull brings the commits it fetched: a merge, or a rebase of one of git's kinds.
pub const PullBy = enum { merge, rebase, rebase_merges, interactive };

/// How a pull brings the commits it fetched, as `value`, the value of `branch.<name>.rebase` or of
/// `pull.rebase`, says: a merge where it is not set. A key set without a value is true.
pub fn pullByOf(value: ?[]const u8) PullBy {
    const set = value orelse return .merge;
    const is = std.ascii.eqlIgnoreCase;
    if (is(set, "merges") or is(set, "m")) return .rebase_merges;
    if (is(set, "interactive") or is(set, "i")) return .interactive;
    return if (isFalse(set)) .merge else .rebase;
}

/// Whether a value of git's config is false, as git reads a boolean.
pub fn isFalse(value: []const u8) bool {
    const is = std.ascii.eqlIgnoreCase;
    if (is(value, "false") or is(value, "no") or is(value, "off")) return true;
    return if (std.fmt.parseInt(i64, value, 10)) |number| number == 0 else |_| false;
}

/// How a pull of a branch goes, as git's config says.
pub const PullConfig = struct {
    by: PullBy,
    /// git's rebase stashes the changes of the working tree itself (`rebase.autoStash`).
    autostash: bool,

    /// A pull that rebases, which git refuses over a change of a file it tracks.
    pub fn refusesChanges(config: PullConfig) bool {
        return config.by != .merge and !config.autostash;
    }
};

/// How a pull of `branch` goes, as `configured`, what `branch_remotes_args` printed, says:
/// `branch.<name>.rebase`, else `pull.rebase`, and `rebase.autoStash`. git takes the last value of
/// a key that is set more than once.
pub fn pullConfigOf(configured: []const u8, branch: []const u8) PullConfig {
    var of_branch: ?[]const u8 = null;
    var of_pull: ?[]const u8 = null;
    var autostash: ?[]const u8 = null;
    var entries = std.mem.splitScalar(u8, configured, 0);
    while (entries.next()) |entry| {
        const end = std.mem.findScalar(u8, entry, '\n');
        const key = entry[0 .. end orelse entry.len];
        // A key set without a value is true, as git reads a boolean.
        const value = if (end) |at| entry[at + 1 ..] else "true";
        if (std.mem.eql(u8, key, "pull.rebase")) {
            of_pull = value;
        } else if (std.mem.eql(u8, key, "rebase.autostash")) {
            autostash = value;
        } else if (std.mem.cutPrefix(u8, key, "branch.")) |subsection| {
            const of = std.mem.cutSuffix(u8, subsection, ".rebase") orelse continue;
            if (std.mem.eql(u8, of, branch)) of_branch = value;
        }
    }
    return .{
        .by = pullByOf(of_branch orelse of_pull),
        .autostash = if (autostash) |stashes| !isFalse(stashes) else false,
    };
}

// ---- tests ----

// ---- the branches stacked on one another ----

/// A branch whose config names a parent (`branch.<name>.gitdeskParent`), with the base it names
/// (`branch.<name>.gitdeskBase`), if any.
pub const Stacked = struct {
    branch: []const u8,
    parent: []const u8,
    base: ?[]const u8 = null,
};

/// The branches `configured` names a parent of, git's config as `branch_remotes_args` prints it,
/// each once, in the order git lists them, with the last value of each key, as git reads a key set
/// more than once. A parent the same as its branch is none.
pub fn stackedOf(a: Allocator, configured: []const u8) Allocator.Error![]const Stacked {
    var out: std.ArrayList(Stacked) = .empty;
    var bases: std.ArrayList(Stacked) = .empty;
    var entries = std.mem.splitScalar(u8, configured, 0);
    while (entries.next()) |entry| {
        const end = std.mem.findScalar(u8, entry, '\n') orelse continue;
        const subsection = std.mem.cutPrefix(u8, entry[0..end], "branch.") orelse continue;
        const value = entry[end + 1 ..];
        if (std.mem.cutSuffix(u8, subsection, ".gitdeskparent")) |branch| {
            if (value.len == 0 or std.mem.eql(u8, value, branch)) continue;
            for (out.items) |*known| {
                if (std.mem.eql(u8, known.branch, branch)) {
                    known.parent = value;
                    break;
                }
            } else try out.append(a, .{ .branch = branch, .parent = value });
        } else if (std.mem.cutSuffix(u8, subsection, ".gitdeskbase")) |branch| {
            try bases.append(a, .{ .branch = branch, .parent = "", .base = value });
        }
    }
    for (out.items) |*stacked| for (bases.items) |base| {
        if (std.mem.eql(u8, base.branch, stacked.branch)) stacked.base = base.base;
    };
    return out.items;
}

/// Of `stacked`, those whose branch and parent are both among `branches`, the local branches of a
/// status: a parent deleted or renamed outside GitDesk leaves its branch with none.
pub fn presentOf(a: Allocator, stacked: []const Stacked, branches: []const []const u8) Allocator.Error![]const Stacked {
    var out: std.ArrayList(Stacked) = .empty;
    for (stacked) |s| if (has(branches, s.branch) and has(branches, s.parent)) try out.append(a, s);
    return out.items;
}

/// For each of `stacked`, the commits of its parent it lacks; 0 where the parent is `default`, the
/// default branch, whose newest commits a branch lacks most of the time.
pub fn countBehind(r: *git.Run, stacked: []const Stacked, default: []const u8) git.Error![]const u32 {
    const a = r.arena;
    const counts = try a.alloc(u32, stacked.len);
    for (stacked, counts) |s, *count| {
        count.* = 0;
        if (std.mem.eql(u8, s.parent, default)) continue;
        const range = try a.print("refs/heads/{s}..refs/heads/{s}", .{ s.branch, s.parent });
        const text = try r.out(&.{ "rev-list", "--count", range });
        count.* = std.fmt.parseInt(u32, std.mem.trim(u8, text, " \r\n"), 10) catch 0;
    }
    return counts;
}

/// `tips` with the parent of each branch `stacked` names, and the commits of it the branch lacks,
/// `behind`, in the order of `stacked`.
pub fn markTips(
    a: Allocator,
    tips: []const t.BranchTip,
    stacked: []const Stacked,
    behind: []const u32,
) Allocator.Error![]const t.BranchTip {
    const out = try a.dupe(t.BranchTip, tips);
    for (out) |*tip| for (stacked, 0..) |s, i| if (std.mem.eql(u8, s.branch, tip.branch)) {
        tip.parent = s.parent;
        tip.base = s.base;
        tip.behindParent = if (i < behind.len) behind[i] else 0;
    };
    return out;
}

fn has(names: []const []const u8, name: []const u8) bool {
    for (names) |known| if (std.mem.eql(u8, known, name)) return true;
    return false;
}

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "the parents and bases of the branches are read from git's config, the last value of each key" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const configured = "branch.main.remote\norigin\x00" ++
        "branch.feature/ui.gitdeskparent\nfeature/api\x00" ++
        "branch.feature/ui.gitdeskbase\nb1\x00" ++
        "branch.feature/api.gitdeskparent\nmain\x00" ++
        "branch.self.gitdeskparent\nself\x00" ++
        "branch.feature/api.gitdeskparent\nmaster\x00";
    const stacked = try stackedOf(a, configured);
    try expectEqual(2, stacked.len);
    try expectEqualStrings("feature/ui", stacked[0].branch);
    try expectEqualStrings("feature/api", stacked[0].parent);
    try expectEqualStrings("b1", stacked[0].base.?);
    try expectEqualStrings("master", stacked[1].parent);
    try expectEqual(null, stacked[1].base);
    // A parent the repository lacks is none.
    const present = try presentOf(a, stacked, &.{ "main", "feature/api", "feature/ui" });
    try expectEqual(1, present.len);
    const tips = try markTips(a, &.{
        .{ .branch = "feature/api", .committed = 1 },
        .{ .branch = "feature/ui", .committed = 2 },
    }, present, &.{3});
    try expectEqual(null, tips[0].parent);
    try expectEqualStrings("feature/api", tips[1].parent.?);
    try expectEqual(3, tips[1].behindParent);
}

test "git-flow is set up where its two branches differ and are there and a prefix is set; bases of branches" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const branches: []const []const u8 = &.{ "main", "develop", "feature/a.b", "hotfix/1" };
    const configured = "gitflow.branch.master\nmain\x00gitflow.branch.develop\ndevelop\x00" ++
        "gitflow.prefix.feature\nf/\x00gitflow.prefix.versiontag\nv\x00" ++
        "gitflow.branch.feature/a.b.base\nmain\x00gitflow.branch.feature/a.b.base\ndevelop\x00" ++
        "gitflow.branch.gone.base\ndevelop\x00gitflow.branch.hotfix/1.base\nmain\x00";
    const flow = (try gitFlowOf(a, configured, branches)).?;
    try expectEqualStrings("main", flow.production);
    try expectEqualStrings("f/", flow.prefixes.feature);
    try expectEqualStrings("bugfix/", flow.prefixes.bugfix);
    try expectEqualStrings("v", flow.prefixes.versionTag);
    // The last value of each, of a local branch, a name with a dot too.
    try expectEqual(2, flow.bases.len);
    try expectEqualStrings("develop", flow.finishesInto("feature/a.b"));
    try expectEqualStrings("main", flow.finishesInto("hotfix/1"));
    try expectEqualStrings("develop", flow.finishesInto("f/x"));
    try expectEqual(.hotfix, flow.kindOf("hotfix/1").?);
    try expectEqual(null, flow.kindOf("f/"));
    try expectEqual(null, flow.kindOf("develop"));
    // No prefix set, or one branch missing: not set up.
    const unprefixed = "gitflow.branch.master\nmain\x00gitflow.branch.develop\ndevelop\x00";
    try expectEqual(null, try gitFlowOf(a, unprefixed, branches));
    try expectEqual(null, try gitFlowOf(a, configured, &.{"main"}));
}

test "the remote of a branch is the one its config names, the last if it names several, else origin" {
    const configured = "branch.old.remote\nup\x00branch.old.remote\nfork\x00branch.local.remote\n.\x00" ++
        "branch.a.b.remote\nup\x00branch.Main.remote\nup\x00";
    try expectEqualStrings("fork", remoteNameOf(configured, "old", "fork\norigin\nup\n").?);
    try expectEqualStrings("up", remoteNameOf(configured, "a.b", "fork\norigin\nup\n").?);
    try expectEqualStrings("origin", remoteNameOf(configured, "local", "fork\norigin\n").?);
    try expectEqualStrings("origin", remoteNameOf(configured, "main", "fork\norigin\n").?);
    try expectEqualStrings("origin", remoteNameOf(configured, null, "fork\norigin\n").?);
    // Else the first there is.
    try expectEqualStrings("fork", remoteNameOf("", "feature/x", "fork\n").?);
    try expectEqual(null, remoteNameOf(configured, "old", ""));
}

test "each remote has its first URL and the branches whose last remote names it, by name" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const configured = "remote.origin.url\nhttps://e.com/a.git\x00remote.origin.url\nhttps://e.com/b.git\x00" ++
        "remote.team.one.url\ngit@e.com:t.git\x00branch.topic.remote\norigin\x00branch.main.remote\norigin\x00" ++
        "branch.old.remote\norigin\x00branch.old.remote\nteam.one\x00pull.rebase\ntrue\x00";
    const remotes = try remotesOf(a, configured, "bare\norigin\nteam.one\n");
    try expectEqual(3, remotes.len);
    try expectEqualStrings("bare", remotes[0].name);
    try expectEqual(null, remotes[0].url);
    try expectEqual(0, remotes[0].trackedBy.len);
    try expectEqualStrings("https://e.com/a.git", remotes[1].url.?);
    try expectEqual(2, remotes[1].trackedBy.len);
    try expectEqualStrings("main", remotes[1].trackedBy[0]);
    try expectEqualStrings("topic", remotes[1].trackedBy[1]);
    try expectEqualStrings("git@e.com:t.git", remotes[2].url.?);
    try expectEqual(1, remotes[2].trackedBy.len);
    try expectEqualStrings("old", remotes[2].trackedBy[0]);
}

test "a pull rebases as the branch's key, else pull.rebase, says, the last value of each, unless git stashes" {
    // The keys of the remotes are no rebase's; the branch's own key wins.
    const configured = "branch.main.remote\norigin\x00pull.rebase\ntrue\x00branch.main.rebase\nfalse\x00" ++
        "branch.topic.rebase\nmerges\x00branch.topic.rebase\ni\x00";
    try expectEqual(.merge, pullConfigOf(configured, "main").by);
    try expectEqual(.interactive, pullConfigOf(configured, "topic").by);
    try expectEqual(.rebase, pullConfigOf(configured, "other").by);
    try expect(pullConfigOf(configured, "other").refusesChanges());
    try expect(!pullConfigOf(configured, "main").refusesChanges());
    // A key set without a value is true; a branch named as a key's part is not that key's.
    try expectEqual(.rebase, pullConfigOf("pull.rebase\x00", "main").by);
    try expectEqual(.merge, pullConfigOf("branch.main.rebase.x.rebase\nfalse\x00", "main").by);
    try expectEqual(.merge, pullConfigOf("", "main").by);
    // git's rebase stashes the changes itself where rebase.autoStash is true.
    try expect(!pullConfigOf("pull.rebase\n1\x00rebase.autostash\x00", "main").refusesChanges());
    try expect(pullConfigOf("pull.rebase\n1\x00rebase.autostash\noff\x00", "main").refusesChanges());
}
