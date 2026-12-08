//! The executors that write commits of the call's subject to a file the person picked, outside
//! GitDesk: the files of a commit as a ZIP, and commits as patches. Each runs in the working tree
//! of the subject, gives git a sha or a ref after `--end-of-options`, so none is read as an option,
//! and fails with what git said: a commit or a ref that is not there, a file that can't be
//! written.

const std = @import("std");
const Io = std.Io;
const shared = @import("shared.zig");
const disk = @import("disk.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// Writes the files of `request.rev` to `request.path`, as `git archive --format=zip` writes
/// them: the tree of the commit, with no folder around it. git makes the file before it reads
/// what to write, so the tree is found first: a rev that names none writes no file.
pub fn archive(work: *Work, request: t.ArchiveRequest) !void {
    try work.inSubject();
    const tree = try std.fmt.allocPrint(work.arena, "{s}^{{tree}}", .{request.rev});
    const found = try work.run.exec(&.{ "rev-parse", "--verify", "--quiet", "--end-of-options", tree });
    if (found.code != 0) return work.run.fail("There is no commit {s}", .{request.rev});
    const output = try std.fmt.allocPrint(work.arena, "--output={s}", .{request.path});
    _ = try work.run.out(&.{ "archive", "--format=zip", output, "--end-of-options", request.rev });
}

/// Writes the commits `request.shas`, the oldest first, to `request.path`, as
/// `git format-patch --stdout` writes each, one after the other: a mail of each, which `git am`
/// applies in their order.
pub fn formatPatch(work: *Work, request: t.PatchRequest) !void {
    try work.inSubject();
    var text: std.ArrayList(u8) = .empty;
    for (request.shas) |sha| {
        const patch = try work.run.out(&.{ "format-patch", "--stdout", "-1", "--end-of-options", sha });
        try text.appendSlice(work.arena, patch);
    }
    Io.Dir.cwd().writeFile(work.io, .{ .sub_path = request.path, .data = text.items }) catch |e|
        return work.run.fail("{s} can't be written, as {s}", .{ request.path, disk.why(e, .write) orelse return e });
}
