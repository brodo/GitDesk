//! The executors of the stash: putting the changes of the working tree away,
//! and dropping what was put away. Each runs in the working tree of the call's
//! subject and fails with what git said. Restoring the stash can stop at a
//! conflict, and is one of the executors of conflicts.zig.
//!
//! A stash is of the branch it was made on, which its message names with GitHub Desktop's marker,
//! `!!GitHub_Desktop<branch>`; a branch's stash is the newest entry of its name, and an entry
//! without the marker is no branch's
//! (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const shared = @import("shared.zig");
const git = @import("git.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// What GitHub Desktop writes before the branch, in `<` and `>`, into the message of a stash it
/// makes: `createDesktopStashMessage` in `app/src/lib/git/stash.ts` of `desktop/desktop`.
pub const marker = "!!GitHub_Desktop";

/// The message of a stash of `branch`.
pub fn messageOf(a: Allocator, branch: []const u8) Allocator.Error![]const u8 {
    return a.print(marker ++ "<{s}>", .{branch});
}

/// The branch the reflog message of a stash names with the marker, as GitHub Desktop reads it
/// (`/!!GitHub_Desktop<(.+)>$/`): from after the first marker to the `>` that ends the message.
/// Null for a message without the marker or without a branch in it.
pub fn branchOf(message: []const u8) ?[]const u8 {
    const opening = marker ++ "<";
    const at = std.mem.find(u8, message, opening) orelse return null;
    const rest = message[at + opening.len ..];
    if (rest.len < 2 or rest[rest.len - 1] != '>') return null;
    const branch = rest[0 .. rest.len - 1];
    if (std.mem.findScalar(u8, branch, '\n') != null) return null;
    return branch;
}

/// An entry of git's stack of stashes that names a branch.
pub const Entry = struct {
    /// Where it lies on the stack, `refs/stash@{<n>}`: what `git stash pop` and `drop` take.
    place: []const u8,
    /// Its commit, which doesn't move as entries above it come and go.
    sha: []const u8,
    branch: []const u8,
};

/// The entries of git's stack of stashes and their reflog messages, newest first: three fields
/// that NUL ends each, which no message holds.
pub const list_args = [_][]const u8{
    "log",                       "-g",               "-z",         "--no-color", "--no-show-signature",
    "--format=%gD%x00%H%x00%gs", "--end-of-options", "refs/stash", "--",
};

/// The entries of git's stack that name a branch, newest first; none without a stash.
pub fn entries(r: *git.Run) ![]const Entry {
    if (try newest(r) == null) return &.{};
    return parseEntries(r.arena, try r.out(&list_args));
}

/// Reads the output of `list_args`, and keeps the entries that name a branch.
pub fn parseEntries(a: Allocator, text: []const u8) Allocator.Error![]const Entry {
    var list: std.ArrayList(Entry) = .empty;
    var fields = std.mem.splitScalar(u8, text, 0);
    while (fields.next()) |place| {
        const sha = fields.next() orelse break;
        const message = fields.next() orelse break;
        const trimmed = std.mem.trimStart(u8, place, "\r\n");
        if (trimmed.len == 0) continue;
        const branch = branchOf(message) orelse continue;
        try list.append(a, .{ .place = trimmed, .sha = sha, .branch = branch });
    }
    return list.items;
}

/// The newest entry of `branch` among `listed`, null where it has none.
pub fn ofBranch(listed: []const Entry, branch: []const u8) ?Entry {
    for (listed) |entry| if (std.mem.eql(u8, entry.branch, branch)) return entry;
    return null;
}

/// The entry whose commit is `sha` among `listed`.
pub fn bySha(listed: []const Entry, sha: []const u8) ?Entry {
    for (listed) |entry| if (std.mem.eql(u8, entry.sha, sha)) return entry;
    return null;
}

/// The branch HEAD is on, the one without a commit too; null while HEAD is detached.
pub fn currentBranch(r: *git.Run) !?[]const u8 {
    const args: []const []const u8 = &.{ "symbolic-ref", "--quiet", "HEAD" };
    const read = try r.exec(args);
    if (read.code == 1) return null;
    if (read.code != 0) return r.failed(args, read);
    const ref = std.mem.trim(u8, read.stdout, " \r\n");
    const heads = "refs/heads/";
    return if (std.mem.startsWith(u8, ref, heads)) ref[heads.len..] else ref;
}

/// The branch HEAD is on, which a stash is made on and taken from; it fails while HEAD is detached.
fn stashingBranch(r: *git.Run) ![]const u8 {
    return try currentBranch(r) orelse r.fail("HEAD is detached: only a branch has a stash", .{});
}

/// The current branch's stash; it fails where the branch has none.
pub fn ofCurrentBranch(r: *git.Run) !Entry {
    const branch = try stashingBranch(r);
    return ofBranch(try entries(r), branch) orelse r.fail("{s} has no stash", .{branch});
}

/// Puts every change of the working tree on the stash of the current branch, the files git doesn't
/// track too, and leaves the index and the working tree as the last commit has them. Ignored files
/// stay. Without a change there is nothing to put away, and no stash is made. Conflicted files make
/// it fail, and so does a detached HEAD, before git is asked. It says whether it made a stash:
/// `refs/stash` names another commit after it than before, or is there after and not before. A
/// stash another git pushes between the two reads is not told apart from its own
/// (docs/adr/index.md#0218,
/// `test/exec_test.zig`, "a stash push with nothing to put away leaves refs/stash as it was, and one
/// that stashes moves it").
///
/// A branch has one stash: the one it had before is dropped once the new one is made, as GitHub
/// Desktop's `createStashAndDropPreviousEntry` does; the app core asked first
/// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
pub fn push(work: *Work) !t.Stashed {
    try work.inSubject();
    const r = &work.run;
    const branch = try stashingBranch(r);
    const older = ofBranch(try entries(r), branch);
    _ = try pushMarked(r, branch) orelse return .{ .stashed = false };
    if (older) |entry| if (bySha(try entries(r), entry.sha)) |moved| {
        _ = try r.out(&.{ "stash", "drop", "--quiet", moved.place });
    };
    return .{ .stashed = true };
}

/// Puts every change of the working tree on a new stash marked for `branch`, as `push` does, and
/// drops none: the commit of the stash made, null where there was nothing to put away.
pub fn pushMarked(r: *git.Run, branch: []const u8) !?[]const u8 {
    const before = try newest(r);
    _ = try r.out(&.{ "stash", "push", "--quiet", "--include-untracked", "-m", try messageOf(r.arena, branch) });
    const after = try newest(r) orelse return null;
    if (before) |was| if (std.mem.eql(u8, was, after)) return null;
    return after;
}

/// The commit `refs/stash` names, without the end of its line; null where there is none.
fn newest(r: *git.Run) !?[]const u8 {
    const args: []const []const u8 = &.{ "rev-parse", "--verify", "--quiet", "refs/stash" };
    const read = try r.exec(args);
    if (read.code == 1) return null;
    if (read.code != 0) return r.failed(args, read);
    return std.mem.trim(u8, read.stdout, " \r\n");
}

/// Drops the stash of the current branch; without one it fails.
pub fn drop(work: *Work) !void {
    try work.inSubject();
    const entry = try ofCurrentBranch(&work.run);
    _ = try work.run.out(&.{ "stash", "drop", "--quiet", entry.place });
}

/// Gives the stash of the branch `from`, renamed `to`, the new name: its commit is made again with
/// the same tree and parents and a message of `to`, stored on top of the stack, and the old entry
/// dropped, as GitHub Desktop's `moveStashEntry` does. A branch without a stash keeps none
/// (`test/exec_test.zig`, "git keeps the branch a stash names in its message, by place, and a
/// commit stored again").
pub fn move(work: *Work, from: []const u8, to: []const u8) !void {
    const r = &work.run;
    const a = work.arena;
    const entry = ofBranch(try entries(r), from) orelse return;
    const format = "--format=%T%x00%P";
    const read = try r.line(&.{ "log", "-1", "--no-show-signature", format, "--end-of-options", entry.sha });
    var parts = std.mem.splitScalar(u8, read, 0);
    const tree = parts.next() orelse "";
    var parents = std.mem.tokenizeScalar(u8, parts.next() orelse "", ' ');
    const message = try a.print("On {s}: {s}", .{ to, try messageOf(a, to) });
    var args: std.ArrayList([]const u8) = .empty;
    try args.append(a, "commit-tree");
    while (parents.next()) |parent| try args.appendSlice(a, &.{ "-p", parent });
    try args.appendSlice(a, &.{ "-m", message, "--no-gpg-sign", tree });
    const made = try r.line(args.items);
    _ = try r.out(&.{ "stash", "store", "-m", message, made });
    const old = bySha(try entries(r), entry.sha) orelse return;
    _ = try r.out(&.{ "stash", "drop", "--quiet", old.place });
}

test "a stash names its branch with GitHub Desktop's marker, and one without it names none" {
    try std.testing.expectEqualStrings("main", branchOf("On main: !!GitHub_Desktop<main>").?);
    try std.testing.expectEqualStrings("feature/x", branchOf("!!GitHub_Desktop<feature/x>").?);
    // The branch ends at the `>` that ends the message, one in the name too.
    try std.testing.expectEqualStrings("a>b", branchOf("On a>b: !!GitHub_Desktop<a>b>").?);
    try std.testing.expectEqual(null, branchOf("WIP on main: 1234567 Add a"));
    try std.testing.expectEqual(null, branchOf("On main: GitDesk"));
    try std.testing.expectEqual(null, branchOf("On main: !!GitHub_Desktop<>"));
    try std.testing.expectEqual(null, branchOf("On main: !!GitHub_Desktop<main> and more"));
}

test "the entries of the stack are those that name a branch, newest first" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "refs/stash@{0}\x00a1\x00On (no branch): x\x00" ++
        "\nrefs/stash@{1}\x00b2\x00On main: !!GitHub_Desktop<main>\x00" ++
        "\nrefs/stash@{2}\x00c3\x00WIP on main: 1234567 Add a\x00" ++
        "\nrefs/stash@{3}\x00d4\x00On main: !!GitHub_Desktop<main>\x00" ++
        "\nrefs/stash@{4}\x00e5\x00On topic: !!GitHub_Desktop<topic>\x00";
    const listed = try parseEntries(arena.allocator(), text);
    try std.testing.expectEqual(3, listed.len);
    const main = ofBranch(listed, "main").?;
    try std.testing.expectEqualStrings("refs/stash@{1}", main.place);
    try std.testing.expectEqualStrings("b2", main.sha);
    try std.testing.expectEqualStrings("refs/stash@{4}", ofBranch(listed, "topic").?.place);
    try std.testing.expectEqual(null, ofBranch(listed, "other"));
}
