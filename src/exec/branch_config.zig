//! What git's config says of the branches: the remote each one's fetch, pull and push use, and how
//! a pull of it brings the commits it fetched (docs/architecture-executors.md).

const std = @import("std");

/// The remote each branch names in git's config, with a branch to merge or without one, and how a
/// pull of each brings the commits it fetched, with the keys a pull falls back on: a key and its
/// value after a line end, which NUL ends; a key set without a value has no line end. git matches
/// keys whose section and name it writes in lower case, and says that none is set with exit code 1.
pub const branch_remotes_args = [_][]const u8{
    "config",
    "--null",
    "--get-regexp",
    "^(branch\\..*\\.(remote|rebase)|pull\\.rebase|rebase\\.autostash)$",
};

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

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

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
