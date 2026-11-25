//! The executors of branches: making one, switching to one, renaming and
//! deleting one, comparing the current one with another, and checking out a
//! commit without one. Each runs in the working tree of the call's subject
//! and fails with what git said: a name that is taken, changes a switch would
//! overwrite, a branch that is not there. A name is given to git after
//! `--end-of-options`, so none is read as an option.

const std = @import("std");
const executors = @import("executors.zig");
const status = @import("status.zig");
const changes = @import("changes.zig");
const stash = @import("stash.zig");
const Work = executors.Work;
const t = executors.t;

/// The name git reads as the branch `branch`: its own, or its full name where a tag has the same
/// name, which git would take first.
pub fn refOf(work: *Work, branch: []const u8) ![]const u8 {
    const tag = try work.arena.print("refs/tags/{s}", .{branch});
    if (!try work.run.succeeds(&.{ "show-ref", "--verify", "--quiet", tag })) return branch;
    return work.arena.print("refs/heads/{s}", .{branch});
}

/// Makes the branch `request.name` at `request.from`, or at the current commit.
/// It is not checked out.
pub fn create(work: *Work, request: t.CreateBranchRequest) !void {
    try work.inSubject();
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ "branch", "--end-of-options", request.name });
    if (request.from) |from| try args.append(work.arena, from);
    _ = try work.run.out(args.items);
}

/// Checks out the branch `request.branch`; with `request.track`, makes it first from that branch of
/// a remote, by its full ref, with it as its upstream, whatever the config says of upstreams, in
/// one command, which git refuses where the name is taken or the remote's branch is not there.
/// Changes of the working tree come along; one the switch would overwrite makes it fail, and
/// nothing changes
/// (docs/adr/index.md#0215).
pub fn switchTo(work: *Work, request: t.SwitchRequest) !void {
    try work.inSubject();
    const track = request.track orelse {
        _ = try work.run.out(&.{ "switch", "--quiet", "--end-of-options", request.branch });
        return;
    };
    const ref = try work.arena.print("refs/remotes/{s}/{s}", .{ track.remote, track.branch });
    // `--create` takes the name as its value, and the start point is a full ref: neither is read as
    // an option.
    _ = try work.run.out(&.{ "switch", "--quiet", "--create", request.branch, "--track", ref });
}

/// Checks out the commit `sha` without a branch. Changes of the working tree
/// come along, as they do to a branch.
pub fn checkoutDetached(work: *Work, sha: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "switch", "--quiet", "--detach", "--end-of-options", sha });
}

/// Renames the branch `request.branch` to `request.name`, which must not be
/// taken. The branch keeps its commits and its stash, and leaves its upstream: under the new
/// name it is unpublished, and the branch of the remote stays as it is
/// (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
pub fn rename(work: *Work, request: t.RenameBranchRequest) !void {
    try work.inSubject();
    const r = &work.run;
    _ = try r.out(&.{ "branch", "--move", "--end-of-options", request.branch, request.name });
    if ((try upstreamOf(work, request.name)).ref.len != 0) {
        _ = try r.out(&.{ "branch", "--unset-upstream", "--end-of-options", request.name });
    }
    if (!std.mem.eql(u8, request.branch, request.name)) try stash.move(work, request.branch, request.name);
}

/// Deletes the branch `request.branch`, merged or not, and with
/// `request.deleteRemote` the branch of the remote its upstream names, if
/// the remote has it. The current branch is left for the default branch
/// first; the default branch is not deleted.
///
/// The remote's branch goes before the local one, so a remote that refuses
/// leaves the local branch with its upstream, and the deletion can be tried
/// again; it fails as `Remote.Failed`. A branch without an upstream has nothing on the remote to delete,
/// and neither has one whose branch the remote lost since the last fetch.
///
/// Told to stop, it runs to its end, the deletion on the remote too: killed after its switch or
/// after the remote's branch went, it would leave a deletion half done (`executors.stoppingOf`).
pub fn delete(work: *Work, request: t.DeleteBranchRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const branch = request.branch;
    const current = try currentBranch(work);
    const default = try status.defaultBranch(r, current);
    if (std.mem.eql(u8, branch, default)) return r.fail("{s} is the default branch, and is not deleted", .{branch});
    if (current) |on| if (std.mem.eql(u8, on, branch)) {
        _ = try r.out(&.{ "switch", "--quiet", "--end-of-options", default });
    };
    if (request.deleteRemote) {
        const upstream = try upstreamOf(work, branch);
        if (upstream.remote.len != 0 and !upstream.gone and !std.mem.eql(u8, upstream.remote, ".")) {
            try work.talksTo(upstream.remote);
            const push = [_][]const u8{ "push", "--quiet", upstream.remote, "--delete", upstream.ref };
            const pushed = try r.exec(&push);
            if (pushed.code != 0) {
                // The remote may have lost the branch since the last fetch: `ls-remote` exits
                // with 2 where it has no such ref. What this repository still holds of it goes.
                // Else the deletion on the remote failed
                // (docs/adr/index.md#0165).
                const there = try r.exec(&.{ "ls-remote", "--exit-code", upstream.remote, upstream.ref });
                if (there.code != 2) return r.failedTalking(&push, pushed);
                const tracking = try r.exec(&.{
                    "rev-parse", "--symbolic-full-name", try work.arena.print("{s}@{{upstream}}", .{branch}),
                });
                const ref = std.mem.trim(u8, tracking.stdout, "\r\n");
                if (tracking.code == 0 and ref.len != 0) _ = try r.out(&.{ "update-ref", "-d", ref });
            }
        }
    }
    _ = try r.out(&.{ "branch", "--delete", "--force", "--end-of-options", branch });
}

/// The commits the current branch has that `branch` hasn't, and those
/// `branch` has that the current one hasn't, each newest first, as the
/// history reads a commit: its full sha, author, summary, tags, description,
/// whether it is a merge and whether a branch of a remote has it. A branch
/// without a commit has none of its own. It reads the commits and takes no lock.
pub fn compare(work: *Work, branch: []const u8) !t.Compared {
    try work.inSubject();
    const r = &work.run;
    const a = work.arena;
    // `%m` marks a commit of the left side only, HEAD, with `<`, and one of the right side only with
    // `>`; without `--left-right`, every commit with `>`.
    const unborn = !try changes.hasHead(r);
    const full = try refOf(work, branch);
    const range = if (unborn) full else try a.print("HEAD...{s}", .{full});
    const text = try r.out(&.{
        "log",              "-z",              "--left-right", "--format=%m" ++ status.History.fields_format,
        "--date=raw",       "--decorate=full", "--no-color",   "--no-show-signature",
        "--end-of-options", range,             "--",
    });
    const commits = try status.parseLog(a, text);
    const left = try a.alloc(bool, commits.len);
    for (commits, left) |*commit, *of_head| {
        of_head.* = std.mem.startsWith(u8, commit.sha, "<");
        commit.sha = std.mem.trimStart(u8, commit.sha, "<>-");
    }
    if (commits.len != 0) try status.History.markPushed(r, commits);
    var ahead: std.ArrayList(t.CommitInfo) = .empty;
    var behind: std.ArrayList(t.CommitInfo) = .empty;
    for (commits, left) |commit, of_head| try (if (of_head) &ahead else &behind).append(a, commit);
    return .{ .ahead = ahead.items, .behind = behind.items };
}

/// The current branch, or null when HEAD is detached. A branch without a commit is current too.
pub fn currentBranch(work: *Work) !?[]const u8 {
    const output = try work.run.exec(&.{ "symbolic-ref", "--quiet", "--short", "HEAD" });
    if (output.code != 0) return null;
    return std.mem.trimEnd(u8, output.stdout, "\r\n");
}

/// Where the upstream of a branch is.
const Upstream = struct {
    /// The remote, or `.` for a branch of the same repository; empty without an upstream.
    remote: []const u8 = "",
    /// The ref on the remote, such as `refs/heads/main`; empty without an upstream.
    ref: []const u8 = "",
    /// The remote no longer has it, as the last fetch saw.
    gone: bool = false,
};

/// The upstream of the branch `branch`, as git's config names it.
fn upstreamOf(work: *Work, branch: []const u8) !Upstream {
    const full = try work.arena.print("refs/heads/{s}", .{branch});
    const text = try work.run.out(&.{
        "for-each-ref",
        "--format=%(refname)%00%(upstream:remotename)%00%(upstream:remoteref)%00%(upstream:track)",
        full,
    });
    return parseUpstream(text, full);
}

/// The upstream of the ref `full` in the output of `git for-each-ref`, whose
/// pattern also matches the refs below it.
fn parseUpstream(text: []const u8, full: []const u8) Upstream {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, 0);
        if (!std.mem.eql(u8, fields.next() orelse continue, full)) continue;
        return .{
            .remote = fields.next() orelse "",
            .ref = fields.next() orelse "",
            .gone = std.mem.eql(u8, fields.next() orelse "", "[gone]"),
        };
    }
    return .{};
}

test "the upstream of a branch is on its own line, and may be gone" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualStrings = std.testing.expectEqualStrings;
    const text = "refs/heads/topic\x00origin\x00refs/heads/topic\x00[ahead 1]\n" ++
        "refs/heads/topic/x\x00\x00\x00\n";
    const topic = parseUpstream(text, "refs/heads/topic");
    try expectEqualStrings("origin", topic.remote);
    try expectEqualStrings("refs/heads/topic", topic.ref);
    try expectEqual(false, topic.gone);
    try expectEqualStrings("", parseUpstream(text, "refs/heads/topic/x").ref);
    try expectEqualStrings("", parseUpstream(text, "refs/heads/other").remote);
    const old = "refs/heads/old\x00origin\x00refs/heads/old\x00[gone]\n";
    try std.testing.expect(parseUpstream(old, "refs/heads/old").gone);
}
