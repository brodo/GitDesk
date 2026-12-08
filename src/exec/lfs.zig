//! The executors of Git LFS: a pattern tracked with it, or untracked, in the top `.gitattributes`
//! of the working tree of the call's subject. `git lfs` is run where `git-lfs` is on the search
//! path git runs with, and fails as `LfsNotFound` where it is not (`lfs_patterns.program`).

const std = @import("std");
const Io = std.Io;
const shared = @import("shared.zig");
const git = @import("git.zig");
const disk = @import("disk.zig");
const lfs_patterns = @import("lfs_patterns.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// Tracks `request.pattern` with Git LFS, `git lfs track`, which adds its line to `.gitattributes`
/// and installs Git LFS's hooks in the repository, a file by its name (`--filename`), which Git
/// LFS writes as a pattern of it alone; or untracks it, taking out its lines as `git lfs untrack`
/// does, which needs no git-lfs: of a name with a character Git LFS escapes, `git lfs untrack`
/// takes out nothing (`test/exec_test.zig`, "a file and an extension are tracked with Git LFS,
/// and untracked").
pub fn track(work: *Work, request: t.LfsTrackRequest) !void {
    try work.inSubject();
    if (request.untrack) return untrack(work, request.pattern);
    const r = &work.run;
    try need(work);
    // Without Git LFS's filters in git's config, as before a `git lfs install`, git would commit the
    // files whole: the repository gets them, as `git lfs install --local` writes them.
    if (try r.config(&.{ "config", "--get", "filter.lfs.process" }) == null)
        _ = try r.out(&.{ "lfs", "install", "--local" });
    if (request.file) |file|
        _ = try r.out(&.{ "lfs", "track", "--filename", "--", file })
    else
        _ = try r.out(&.{ "lfs", "track", "--", request.pattern });
}

/// Gives the clone at `path`, which git made, Git LFS's hooks and its filters where it stores files
/// with Git LFS and `git-lfs` is on the search path, `git lfs install --local`, so that a push
/// takes its files along; and, where git's config set no filter of Git LFS as git checked it out,
/// its files, `git lfs pull`, in place of the pointers git checked out. Nothing where it stores
/// none, or where git-lfs is not there, where git checked out the pointers.
pub fn installInClone(work: *Work, path: []const u8) !void {
    if ((try lfs_patterns.read(work.io, work.arena, path)).len == 0) return;
    if (try work.run.git.searched(work.io, work.arena, lfs_patterns.program) == null) return;
    try work.in(path);
    const r = &work.run;
    const filtered = try r.config(&.{ "config", "--get", "filter.lfs.process" }) != null;
    _ = try r.out(&.{ "lfs", "install", "--local" });
    if (!filtered) _ = try r.talk(&.{ "lfs", "pull" });
}

/// Takes the lines of `pattern` that set `filter=lfs` out of the top `.gitattributes`; the others
/// stay as they are.
fn untrack(work: *Work, pattern: []const u8) !void {
    const r = &work.run;
    const cwd = Io.Dir.cwd();
    const path = try std.fs.path.join(work.arena, &.{ work.repository.?, ".gitattributes" });
    const old = cwd.readFileAlloc(work.io, path, work.arena, .limited(16 * 1024 * 1024)) catch |e| {
        if (e == error.FileNotFound) return r.fail("{s} is not tracked with Git LFS", .{pattern});
        const why = disk.why(e, .read) orelse return e;
        return r.fail(".gitattributes can't be read, as {s}", .{why});
    };
    var kept: std.ArrayList(u8) = .empty;
    var taken = false;
    var lines = std.mem.splitScalar(u8, old, '\n');
    var first = true;
    while (lines.next()) |line| {
        if (std.mem.eql(u8, lfs_patterns.patternOf(line) orelse "", pattern)) {
            taken = true;
            continue;
        }
        if (!first) try kept.append(work.arena, '\n');
        first = false;
        try kept.appendSlice(work.arena, line);
    }
    if (!taken) return r.fail("{s} is not tracked with Git LFS", .{pattern});
    cwd.writeFile(work.io, .{ .sub_path = path, .data = kept.items }) catch |e|
        return r.fail(".gitattributes can't be written, as {s}", .{disk.why(e, .write) orelse return e});
}

/// Fails as `LfsNotFound` where the search path holds no `git-lfs`, which `git lfs` runs: with no
/// cause, as no git ran to say one, and the words of the failure say it all.
fn need(work: *Work) git.Error!void {
    const r = &work.run;
    if (try r.git.searched(work.io, work.arena, lfs_patterns.program) != null) return;
    r.cause = "";
    r.git_failed = false;
    return error.LfsNotFound;
}
