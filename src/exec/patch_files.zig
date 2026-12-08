//! The executors of patch files outside GitDesk, in a place the person picked: the changes a
//! commit would take written to one, and the patch one holds applied to the working tree of the
//! call's subject, or as commits where `git format-patch` wrote it. Each fails with what git said:
//! a patch that doesn't apply, a file that can't be read or written.

const std = @import("std");
const Io = std.Io;
const shared = @import("shared.zig");
const git = @import("git.zig");
const disk = @import("disk.zig");
const changes = @import("changes.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// The files of the git folder that a patch of the changes is made with, apart from those of a
/// commit, so a commit made meanwhile uses its own: the index of the patch, the paths it adds and
/// the lines it takes.
const patch_index = "GITDESK_PATCH_INDEX";
const patch_paths = "GITDESK_PATCH_PATHS";
const patch_lines = "GITDESK_PATCH_LINES";

/// Writes the changes `request` names to `request.path`, as `git diff --binary` writes them against
/// the last commit: the files `paths` whole, those git doesn't track too, and the lines `lines` of
/// the others, as a commit takes them. They are put in an index of their own, which holds the last
/// commit, or nothing on a branch without one, and is deleted after: the index of the working tree
/// stays as it is (`test/exec_test.zig`, "patch: the changes included are written as a patch").
pub fn create(work: *Work, request: t.ChangesPatchRequest) !void {
    try work.inSubject();
    const a = work.arena;
    const head = try changes.hasHead(&work.run);
    const index = try work.run.gitPath(patch_index);
    Io.Dir.cwd().deleteFile(work.io, index) catch {};
    defer Io.Dir.cwd().deleteFile(work.io, index) catch {};
    // The commands below use the index of the patch; the work's own environment is back after them,
    // and the words of a failure stay.
    const own = work.run.env;
    var env = try (own orelse &work.run.git.env).clone(a);
    try env.put("GIT_INDEX_FILE", index);
    work.run.env = &env;
    defer work.run.env = own;

    const r = &work.run;
    if (head) _ = try r.out(&.{ "read-tree", "HEAD" });
    if (request.paths.len != 0) try changes.addPaths(work, request.paths, patch_paths);
    if (request.lines.len != 0) try changes.stage(work, request.lines, patch_lines);
    const patch = try r.out(&.{
        "diff",            "--cached",        "--binary", "--no-color", "--no-ext-diff", "--no-textconv",
        "--src-prefix=a/", "--dst-prefix=b/",
    });
    if (patch.len == 0) return r.fail("the changes included are no change of the last commit", .{});
    Io.Dir.cwd().writeFile(work.io, .{ .sub_path = request.path, .data = patch }) catch |e|
        return r.fail("{s} can't be written, as {s}", .{ request.path, disk.why(e, .write) orelse return e });
}

/// Applies the patch the file at `path` holds. One `git format-patch` wrote, a mail of each commit,
/// is applied as those commits with `git am`, and one that stops is given up, HEAD and the working
/// tree as they were; any other patch is applied to the working tree with `git apply`, whole or not
/// at all. A patch whose lines are not those of the files is refused with git's words, and nothing
/// of it is applied (`test/exec_test.zig`, "patch: a patch is applied to the working tree, and
/// commits as commits").
pub fn apply(work: *Work, path: []const u8) !void {
    try work.inSubject();
    const r = &work.run;
    const text = Io.Dir.cwd().readFileAlloc(work.io, path, work.arena, .limited(git.Run.default_limit)) catch |e|
        return r.fail("{s} can't be read, as {s}", .{ path, disk.why(e, .read) orelse return e });
    if (!ofCommits(text)) {
        _ = try r.out(&.{ "apply", "--whitespace=nowarn", "--", path });
        return;
    }
    // A `git am` that waits is the person's: it is neither added to nor given up.
    const waiting = try r.gitPath("rebase-apply");
    if (Io.Dir.cwd().access(work.io, waiting, .{})) |_| {
        return r.fail("git am or a rebase waits in this repository: finish it before a patch is applied", .{});
    } else |_| {}
    const args: []const []const u8 = &.{ "am", "--quiet", "--", path };
    const applied = try r.exec(args);
    if (applied.code == 0) return;
    const failure = r.failed(args, applied);
    const cause = r.cause;
    _ = r.exec(&.{ "am", "--abort" }) catch {};
    r.cause = cause;
    r.git_failed = true;
    return failure;
}

/// The patch `text` is what `git format-patch` writes: a mail of each commit, whose first line is
/// "From <sha> Mon Sep 17 00:00:00 2001".
fn ofCommits(text: []const u8) bool {
    const from = "From ";
    if (!std.mem.startsWith(u8, text, from)) return false;
    const rest = text[from.len..];
    const end = std.mem.findScalar(u8, rest, ' ') orelse return false;
    const sha = rest[0..end];
    if (sha.len != 40 and sha.len != 64) return false;
    for (sha) |c| if (!std.ascii.isHex(c)) return false;
    return true;
}

test "a patch of git format-patch is told by its first line" {
    const sha1 = "0123456789abcdef0123456789abcdef01234567";
    const sha256 = sha1 ++ "0123456789abcdef01234567";
    try std.testing.expect(ofCommits("From " ++ sha1 ++ " Mon Sep 17 00:00:00 2001\nFrom: A <a@b>\n"));
    try std.testing.expect(ofCommits("From " ++ sha256 ++ " Mon Sep 17 00:00:00 2001\n"));
    try std.testing.expect(!ofCommits("diff --git a/a.txt b/a.txt\n"));
    try std.testing.expect(!ofCommits("From g123456789abcdef0123456789abcdef01234567 Mon\n"));
    try std.testing.expect(!ofCommits("From abc Mon\n"));
    try std.testing.expect(!ofCommits(""));
}
