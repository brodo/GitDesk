//! The executors of the stash: putting the changes of the working tree away, all of them or
//! some files', bringing one file's back, and dropping what was put away. Each runs in the working
//! tree of the call's subject and fails with what git said. Restoring the stash can stop at a
//! conflict, and is one of the executors of conflicts.zig.
//!
//! A stash is of the branch it was made on, as GitHub Desktop marks it, and git's stack of stashes
//! is read as `stash_entries.zig` reads it.

const std = @import("std");
const Io = std.Io;
const shared = @import("shared.zig");
const git = @import("git.zig");
const stash_entries = @import("stash_entries.zig");
const Work = @import("work.zig").Work;
const t = shared.t;
const Entry = stash_entries.Entry;
const messageOf = stash_entries.messageOf;
const ofBranch = stash_entries.ofBranch;
const bySha = stash_entries.bySha;

/// The entries of git's stack that name a branch, newest first; none without a stash.
pub fn entries(r: *git.Run) ![]const Entry {
    if (try newest(r) == null) return &.{};
    return stash_entries.parseEntries(r.arena, try r.out(&stash_entries.list_args));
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
    return pushOf(work, null);
}

/// Puts the changes of the files at `paths` on the stash of the current branch, as `push` puts
/// every change, and leaves the others as they are, in the index and the working tree: files git
/// doesn't track too, as Stash All Changes takes those, as Tower's "Stash <file>" takes the files
/// selected alone (docs/decisions.md, `test/exec_test.zig`, "a stash of one file leaves the
/// others, and one file of a stash is brought back with the stash kept", "a stash of some files
/// leaves the others").
pub fn pushFiles(work: *Work, paths: []const []const u8) !t.Stashed {
    return pushOf(work, paths);
}

/// `push`, of every change or of those at `paths`.
fn pushOf(work: *Work, paths: ?[]const []const u8) !t.Stashed {
    try work.inSubject();
    const r = &work.run;
    const branch = try stashingBranch(r);
    const older = ofBranch(try entries(r), branch);
    const made = if (paths) |some| try pushAlone(work, branch, some) else try pushMarkedOf(r, branch, null);
    _ = made orelse return .{ .stashed = false };
    if (older) |entry| if (bySha(try entries(r), entry.sha)) |moved| {
        _ = try r.out(&.{ "stash", "drop", "--quiet", moved.place });
    };
    return .{ .stashed = true };
}

/// Puts every change of the working tree on a new stash marked for `branch`, as `push` does, and
/// drops none: the commit of the stash made, null where there was nothing to put away.
pub fn pushMarked(r: *git.Run, branch: []const u8) !?[]const u8 {
    return pushMarkedOf(r, branch, null);
}

/// `pushMarked`, of every change or of the files the pathspec file `from` names, as
/// `--pathspec-from-file=<file>` says.
fn pushMarkedOf(r: *git.Run, branch: []const u8, from: ?[]const u8) !?[]const u8 {
    const before = try newest(r);
    const message = try messageOf(r.arena, branch);
    const args = [_][]const u8{
        "stash", "push", "--quiet", "--include-untracked", "-m", message, from orelse "", "--pathspec-file-nul",
    };
    _ = try r.out(if (from != null) &args else args[0 .. args.len - 2]);
    const after = try newest(r) orelse return null;
    if (before) |was| if (std.mem.eql(u8, was, after)) return null;
    return after;
}

/// Puts the changes of the files at `paths` on a new stash marked for `branch`, and drops none.
/// git records the whole index in a stash of some paths, so the changes the index holds of the
/// other files would be in the stash too, and come back with it: the index is set to the last
/// commit but for `paths` while the stash is made, and put back after it, with `paths` as the last
/// commit has them where a stash was made. The paths go to git in a file, as many as there are,
/// each named as it is by its magic: under `--literal-pathspecs` a stash of every change leaves a
/// change in the working tree (`test/exec_test.zig`, "a stash of one file leaves the others, and
/// one file of a stash is brought back with the stash kept", "a stash of some files leaves the
/// others").
fn pushAlone(work: *Work, branch: []const u8, paths: []const []const u8) !?[]const u8 {
    const r = &work.run;
    var text: std.Io.Writer.Allocating = .init(work.arena);
    for (paths) |path| try text.writer.print(":(literal){s}\x00", .{path});
    const where = try work.writeInGitFolder(git.paths_file, "the paths", text.written());
    defer Io.Dir.cwd().deleteFile(work.io, where) catch {};
    const from = try work.arena.print("--pathspec-from-file={s}", .{where});

    const index = try r.line(&.{"write-tree"});
    const made = pushOfIndex(r, branch, paths, from, index) catch |e| {
        // The index as it was, and the words of what failed.
        const cause = r.cause;
        _ = r.exec(&.{ "read-tree", index }) catch {};
        r.cause = cause;
        return e;
    };
    _ = try r.out(&.{ "read-tree", index });
    if (made != null) _ = try r.out(&.{ "reset", "--quiet", from, "--pathspec-file-nul" });
    return made;
}

/// `pushAlone` with the index of the last commit but for `paths`, which the pathspec file `from`
/// names, as `index`, the tree of the index, holds them, or not at all where it holds one git
/// tracks nothing of. A file the index deleted keeps the last commit's in it, and is put away as a
/// file deleted in the working tree: git's stash of paths refuses a path the index and the working
/// tree both lack (`test/exec_test.zig`, "a stash of some files leaves the others").
fn pushOfIndex(
    r: *git.Run,
    branch: []const u8,
    paths: []const []const u8,
    from: []const u8,
    index: []const u8,
) !?[]const u8 {
    _ = try r.out(&.{ "read-tree", "HEAD" });
    _ = try r.out(&.{ "reset", "--quiet", index, from, "--pathspec-file-nul" });
    const deleted = try r.out(&.{
        "diff-tree", "-r", "-z", "--name-only", "--no-renames", "--diff-filter=D", "HEAD", index,
    });
    var back: std.ArrayList([]const u8) = .empty;
    try back.appendSlice(r.arena, &.{ "reset", "--quiet", "HEAD", "--" });
    var names = std.mem.splitScalar(u8, deleted, 0);
    while (names.next()) |name| for (paths) |path| if (std.mem.eql(u8, name, path)) {
        try back.append(r.arena, try r.arena.print(":(literal){s}", .{path}));
    };
    if (back.items.len > 4) _ = try r.out(back.items);
    return pushMarkedOf(r, branch, from);
}

/// Brings the change the stash of the current branch holds of the file at `path` back into the
/// working tree, and keeps the stash, as Tower applies a file of a stash: the stash's patch of the
/// file, from the commit it was made on, or, for a file git didn't track, the file it put away, is
/// applied to the working tree alone, whole or not at all. A file the working tree changed where
/// the patch changes it, or a new one that is there, is refused with git's words, and nothing of
/// the working tree is lost (docs/decisions.md, `test/exec_test.zig`, "a stash of one file leaves
/// the others, and one file of a stash is brought back with the stash kept").
pub fn restoreFile(work: *Work, path: []const u8) !void {
    try work.inSubject();
    const r = &work.run;
    const a = work.arena;
    const entry = try ofCurrentBranch(r);
    // Its third parent holds the files git didn't track, which its first doesn't have.
    const untracked = try r.succeeds(&.{ "cat-file", "-e", try a.print("{s}^3:{s}", .{ entry.sha, path }) });
    const base = try a.print("{s}^1", .{entry.sha});
    const tip = if (untracked) try a.print("{s}^3", .{entry.sha}) else entry.sha;
    const patch = try r.out(&.{
        git.literal,    "diff",            "--binary",        "--no-color", "--no-ext-diff", "--no-textconv",
        "--no-renames", "--src-prefix=a/", "--dst-prefix=b/", base,         tip,             "--",
        path,
    });
    if (patch.len == 0) return r.fail("the stash holds no change of {s}", .{path});
    const where = try work.writeInGitFolder(git.patch_file, "the patch", patch);
    defer Io.Dir.cwd().deleteFile(work.io, where) catch {};
    _ = try r.out(&.{ "apply", "--whitespace=nowarn", "--", where });
}

/// The commit `refs/stash` names, without the end of its line; null where there is none.
fn newest(r: *git.Run) !?[]const u8 {
    const args: []const []const u8 = &.{ "rev-parse", "--verify", "--quiet", "refs/stash" };
    const read = try r.exec(args);
    if (read.code == 1) return null;
    if (read.code != 0) return r.failed(args, read);
    return std.mem.trim(u8, read.stdout, " \r\n");
}

/// Drops the stash of the current branch. A branch without one, and a detached HEAD, which has
/// none, drop nothing: the stash shown went meanwhile, and GitHub Desktop's
/// `dropDesktopStashEntry` drops nothing where no stash matches either (docs/decisions.md).
pub fn drop(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    const branch = try currentBranch(r) orelse return;
    const entry = ofBranch(try entries(r), branch) orelse return;
    _ = try r.out(&.{ "stash", "drop", "--quiet", entry.place });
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
