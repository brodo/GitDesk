//! The executors that talk to a remote: clone, fetch, pull and push, and the
//! ones of the repository settings: the URL of `origin`, set or removed, what the settings start
//! with, and the repository's own name and email. Those that talk to it report the
//! progress git prints and stop when their call is cancelled. A push the
//! remote refuses for commits it has that the push lacks (`rejected`) fails as `Git.PushRejected`,
//! and any other failure of the command that talks
//! to the remote as `Remote.Failed` (`Run.talk`,
//! docs/adr/index.md#0165); what the status says
//! after a failure is the app core's to read.

const std = @import("std");
const Io = std.Io;
const shared = @import("shared.zig");
const branches = @import("branches.zig");
const disk = @import("disk.zig");
const branch_config = @import("branch_config.zig");
const stash = @import("stash.zig");
const signing = @import("signing.zig");
const submodules = @import("submodules.zig");
const lfs = @import("lfs.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

pub const Error = error{
    /// The remote refused the push, as it has commits the push lacks.
    Rejected,
};

/// The remote of `branch`, as the status names it (`branch_config.remoteNameOf`): the one its config
/// names, else `origin`, else the first there is; for no branch, null, one of the last two.
pub fn remoteOf(work: *Work, branch: ?[]const u8) ![]const u8 {
    return try remoteNamed(work, branch) orelse work.run.fail("the repository has no remote", .{});
}

/// The remote of `branch`, as `remoteOf` finds it; null where the repository has none.
pub fn remoteNamed(work: *Work, branch: ?[]const u8) !?[]const u8 {
    const remotes = try work.run.out(&.{"remote"});
    return branch_config.remoteNameOf(try branchesConfigured(work), branch, remotes);
}

/// What git's config says of the remotes and the pulls of the branches, as `branch_config.branch_remotes_args`
/// prints it; nothing where none of its keys is set.
fn branchesConfigured(work: *Work) ![]const u8 {
    return try work.run.config(&branch_config.branch_remotes_args) orelse "";
}

/// Clones `request.source` into the folder `request.path`, absolute, which
/// must be missing or empty; git makes it, and the folders on the way to it
/// are made first. A folder that holds something is refused before git is
/// asked, so a clone that fails is one of the remote. A clone that fails leaves
/// the folder as it was: git deletes what it made, and a clone that is
/// cancelled is killed, so the folder is deleted here, or emptied if it was
/// there before.
pub fn clone(work: *Work, request: t.CloneRequest) !void {
    const path = request.path;
    if (!std.fs.path.isAbsolute(path)) return work.run.fail("{s} is not an absolute path", .{path});
    const parent = std.fs.path.dirname(path) orelse return work.run.fail("{s} has no folder around it", .{path});
    const cwd = Io.Dir.cwd();
    cwd.createDirPath(work.io, parent) catch |e| {
        const why = disk.why(e, .make) orelse return e;
        return work.run.fail("the folder {s} can't be created, as {s}", .{ parent, why });
    };
    const before = try folderOf(work.io, path);
    if (before == .full) return work.run.fail("{s} already exists, and is no empty folder", .{path});
    // The folder around the clone, with the environment of the repository it becomes.
    work.run = work.run.confined(parent, try work.environmentOf(path));
    if (work.command) |command| command.talksTo(request.source);
    work.watch();
    // Its submodules come along, and theirs, as GitHub Desktop clones (docs/decisions.md).
    _ = work.run.talk(&.{ "clone", "--progress", "--recurse-submodules", "--", request.source, path }) catch |e| {
        if (e == error.Canceled) {
            cwd.deleteTree(work.io, path) catch {};
            if (before == .empty) cwd.createDirPath(work.io, path) catch {};
        }
        // A clone whose files are stored with Git LFS stops at their checkout where git-lfs is
        // not there to fetch them.
        if (e == error.RemoteFailed and work.lfsMissing(path)) return error.LfsNotFound;
        return e;
    };
    // As GitHub Desktop's Initialize Git LFS does, without asking (docs/decisions.md).
    try lfs.installInClone(work, path);
}

/// What a folder holds.
const Folder = enum { missing, empty, full };

fn folderOf(io: Io, path: []const u8) !Folder {
    var dir = Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch |e| return switch (e) {
        error.FileNotFound => .missing,
        // A file, or a folder that can't be read: nothing of it is touched.
        else => .full,
    };
    defer dir.close(io);
    var entries = dir.iterate();
    return if (try entries.next(io) == null) .empty else .full;
}

/// Sets the URL of the remote `request.remote` to `request.remoteUrl`, and adds the remote if the
/// repository has none of that name. Without a URL nothing changes.
pub fn setRemote(work: *Work, request: t.RemoteSettings) !void {
    try work.inSubject();
    const url = request.remoteUrl orelse return;
    const r = &work.run;
    var names = std.mem.tokenizeAny(u8, try r.out(&.{"remote"}), "\r\n");
    const known = while (names.next()) |name| {
        if (std.mem.eql(u8, name, request.remote)) break true;
    } else false;
    _ = try r.out(&.{ "remote", if (known) "set-url" else "add", "--", request.remote, url });
}

/// Renames the remote `request.remote` to `request.name`, with the branches git keeps of it and
/// the upstreams of the local branches that track it; git refuses a name another remote has.
pub fn renameRemote(work: *Work, request: t.RenameRemoteRequest) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "remote", "rename", "--", request.remote, request.name });
}

/// Removes the remote `request.remote`, with the branches git keeps of it and the upstreams of the
/// local branches that track it; a repository without one fails.
pub fn removeRemote(work: *Work, request: t.Remote) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "remote", "remove", "--", request.remote });
}

/// What the repository settings start with: the URL of `origin`, what `.gitignore` at the top of
/// the working tree holds, and the name and email and the signing of the repository's own config
/// (docs/adr/index.md#0121).
pub fn readSettings(work: *Work) !t.RepositorySettings {
    try work.inSubject();
    const url = try work.run.configLine(&.{ "config", "--get", "remote.origin.url" });
    const name = try work.run.configLine(&.{ "config", "--local", "--get", "user.name" });
    const email = try work.run.configLine(&.{ "config", "--local", "--get", "user.email" });
    const path = try std.fs.path.join(work.arena, &.{ work.repository.?, ".gitignore" });
    const limit: Io.Limit = .limited(16 * 1024 * 1024);
    const ignored = Io.Dir.cwd().readFileAlloc(work.io, path, work.arena, limit) catch |e| switch (e) {
        error.FileNotFound => "",
        else => return work.run.fail(".gitignore can't be read, as {s}", .{disk.why(e, .read) orelse return e}),
    };
    return .{
        .remoteUrl = url,
        .ignored = ignored,
        .identity = if (name == null and email == null) null else .{ .name = name orelse "", .email = email orelse "" },
        .signing = try signing.configured(&work.run, "--local"),
    };
}

/// Sets the name and email of the repository's own config, or unsets both for none, so that git's
/// global config names the author.
pub fn setLocalConfig(work: *Work, request: t.LocalConfig) !void {
    try work.inSubject();
    const r = &work.run;
    if (request.identity) |who| {
        _ = try r.out(&.{ "config", "--local", "user.name", who.name });
        _ = try r.out(&.{ "config", "--local", "user.email", who.email });
        return;
    }
    // git says a key that is not set with exit code 5.
    for ([_][]const u8{ "user.name", "user.email" }) |key| {
        const args = [_][]const u8{ "config", "--local", "--unset-all", key };
        const output = try r.exec(&args);
        if (output.code != 0 and output.code != 5) return r.failed(&args, output);
    }
}

/// Fetches the remotes `request.remotes` names: the remote of `request.branch`, one by its name, or
/// every one.
pub fn fetch(work: *Work, request: t.FetchRequest) !void {
    try work.inSubject();
    work.watch();
    switch (request.remotes) {
        .ofBranch => _ = try fetchRemote(work, request.branch),
        .named => |remote| try fetchNamed(work, remote),
        // Each remote in the order git lists them, as `git fetch --all` fetches them; the first that
        // fails ends the fetch, those before it fetched.
        .all => {
            var remotes = std.mem.tokenizeAny(u8, try work.run.out(&.{"remote"}), " \r\n");
            while (remotes.next()) |remote| try fetchNamed(work, remote);
        },
    }
}

/// Fetches the remote of `branch`, and prunes the branches it no longer has; the remote's name.
fn fetchRemote(work: *Work, branch: ?[]const u8) ![]const u8 {
    const remote = try remoteOf(work, branch);
    try fetchNamed(work, remote);
    return remote;
}

/// Fetches the remote `remote`, and prunes the branches it no longer has. A name git doesn't know
/// fails as git says, "does not appear to be a git repository".
fn fetchNamed(work: *Work, remote: []const u8) !void {
    try work.talksTo(remote);
    _ = try work.run.talk(&.{ "fetch", "--progress", "--prune", "--", remote });
}

/// Pulls the upstream of the current branch from the remote of `request.branch`, as `git pull`
/// does, in two commands: the fetch, then the merge of what the fetch marked for the current branch
/// in `FETCH_HEAD`, or a rebase onto its upstream where git's config asks for one for the current
/// branch (`pullsBy`). The fetch is
/// apart, so a remote that fails is told from a merge that does
/// (docs/adr/index.md#0165). Told to stop, by its
/// Cancel or a quit, it kills its fetch, and stops between the fetch and the merge, leaving what a
/// fetch leaves; once git merges or rebases, it runs to its end, shielded from the cancel of its
/// task, and reports what it did
/// (docs/adr/index.md#0200). Once merged or rebased, the submodules initialized are brought to the
/// commits recorded, as `git pull --recurse-submodules` brings them, which GitHub Desktop runs
/// (`submodules.zig`).
///
/// A merge that git would refuse over changes of the working tree is not run: the pull ends having
/// fetched, with the changes in its way (`t.RemoteEnd.inTheWay`, `branches.inTheWayOfMerge`), so
/// the app core can offer to stash them before it pulls again.
pub fn pull(work: *Work, request: t.FetchRequest) !t.RemoteEnd {
    try work.inSubject();
    work.watch();
    const r = &work.run;
    const remote = try fetchRemote(work, request.branch);
    if (!try fetchedForMerge(work)) {
        try nothingToPull(work, remote);
        return .{};
    }
    var args: std.ArrayList([]const u8) = .empty;
    const by = try pullsBy(work);
    switch (by) {
        .merge => {
            try args.appendSlice(work.arena, &.{ "merge", "--no-edit" });
            const ff = try configOf(work, "pull.ff");
            var ff_only = false;
            var no_ff = false;
            if (ff) |value| {
                ff_only = std.ascii.eqlIgnoreCase(value, "only");
                no_ff = isFalse(value);
                if (ff_only) try args.append(work.arena, "--ff-only");
                if (no_ff) try args.append(work.arena, "--no-ff");
            }
            try args.append(work.arena, "FETCH_HEAD");
            const in_the_way = try branches.inTheWayOfMerge(work, "FETCH_HEAD", ff_only, no_ff);
            if (in_the_way.len != 0) return .{ .inTheWay = in_the_way };
        },
        .rebase => try args.append(work.arena, "rebase"),
        .rebase_merges => try args.appendSlice(work.arena, &.{ "rebase", "--rebase-merges" }),
        .interactive => try args.appendSlice(work.arena, &.{ "rebase", "--interactive" }),
    }
    if (work.job.isCancelled()) return error.Canceled;
    r.stop = null;
    const was = work.io.swapCancelProtection(.blocked);
    defer _ = work.io.swapCancelProtection(was);
    _ = try r.out(args.items);
    try submodules.bringAlong(r, if (by == .merge) .checkout else .rebase);
    return .{};
}

/// How a pull brings the commits it fetched, as git's config says for the current branch, as the
/// status reads it (`branch_config.pullConfigOf`): `branch.<name>.rebase`, else `pull.rebase`; a merge
/// where neither says anything, and on a detached HEAD.
fn pullsBy(work: *Work) !branch_config.PullBy {
    const branch = try stash.currentBranch(&work.run) orelse return .merge;
    return branch_config.pullConfigOf(try branchesConfigured(work), branch).by;
}

const isFalse = branch_config.isFalse;

/// The value of `key` in git's config of the repository, null where it is not set.
fn configOf(work: *Work, key: []const u8) !?[]const u8 {
    return work.run.configLine(&.{ "config", "--get", key });
}

/// Whether the last fetch marked a branch to be merged in `FETCH_HEAD`: a line whose second field,
/// which says `not-for-merge` of the others, is empty. A fetch marks the upstream of the current
/// branch, where it is a branch of the remote fetched.
fn fetchedForMerge(work: *Work) !bool {
    const path = try work.run.gitPath("FETCH_HEAD");
    const limit: Io.Limit = .limited(64 * 1024 * 1024);
    const text = Io.Dir.cwd().readFileAlloc(work.io, path, work.arena, limit) catch |e| switch (e) {
        error.FileNotFound => return false,
        else => return work.run.fail("FETCH_HEAD can't be read, as {s}", .{disk.why(e, .read) orelse return e}),
    };
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, '\t');
        _ = fields.next();
        if ((fields.next() orelse continue).len == 0) return true;
    }
    return false;
}

/// Fails a pull whose fetch brought nothing to merge into the current branch, as the branch's
/// config says why: HEAD is on no branch, the branch has no upstream on `remote`, or the remote no
/// longer has it.
fn nothingToPull(work: *Work, remote: []const u8) !void {
    const r = &work.run;
    const branch = try stash.currentBranch(r) orelse
        return r.fail("HEAD is on no branch: there is no branch to pull into", .{});
    const merge = try configOf(work, try work.arena.print("branch.{s}.merge", .{branch}));
    const of_branch = try configOf(work, try work.arena.print("branch.{s}.remote", .{branch}));
    if (merge != null and of_branch != null and std.mem.eql(u8, of_branch.?, remote)) {
        const heads = "refs/heads/";
        const name = if (std.mem.startsWith(u8, merge.?, heads)) merge.?[heads.len..] else merge.?;
        return r.fail("{s} has no branch {s} any more to pull into {s}", .{ remote, name, branch });
    }
    return r.fail("{s} has no upstream on {s} to pull from", .{ branch, remote });
}

/// Pushes `request.branch` with the annotated tags of its commits (`--follow-tags`) and the tags
/// `request.tags` to its remote, as GitHub Desktop pushes (docs/decisions.md): a branch whose
/// upstream is on that remote to the upstream's branch, whatever its name, by force where the
/// request says so; one without, of any kind, to its own name, which becomes its upstream. Both
/// sides are named by their full refs, so a branch named like a tag or starting with `+` is
/// itself. A branch without a commit is refused before git is asked: a push that fails is one of
/// the remote.
pub fn push(work: *Work, request: t.PushRequest) !void {
    try work.inSubject();
    work.watch();
    const r = &work.run;
    const a = work.arena;
    const local = try a.print("refs/heads/{s}", .{request.branch});
    if (!try r.succeeds(&.{ "show-ref", "--verify", "--quiet", local }))
        return r.fail("{s} has no commit to push", .{request.branch});
    const remote = try remoteOf(work, request.branch);
    try work.talksTo(remote);
    const upstream = try branches.upstreamOf(work, request.branch);
    const tracked = upstream.ref.len != 0 and std.mem.eql(u8, upstream.remote, remote);
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "push", "--porcelain", "--progress", "--follow-tags" });
    if (!tracked) {
        try args.append(a, "--set-upstream");
    } else if (request.kind == .force) try args.append(a, "--force-with-lease");
    const refspec = if (tracked) try std.mem.concat(a, u8, &.{ local, ":", upstream.ref }) else local;
    try args.appendSlice(a, &.{ "--", remote, refspec });
    // The tags made in GitDesk that wait for the push go by their names, whatever their commit and
    // their kind (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
    for (request.tags) |tag| try args.append(work.arena, try std.mem.concat(work.arena, u8, &.{ "refs/tags/", tag }));
    const output = try r.exec(args.items);
    if (output.code == 0) return;
    const failure = r.failedTalking(args.items, output);
    if (failure != error.RemoteFailed) return failure;
    if (rejected(output.stdout)) return error.Rejected;
    // Why the remote refused a ref is said on stdout alone, under `--porcelain`.
    const why = try refusals(a, output.stdout);
    if (why.len != 0) r.cause = try std.mem.concat(a, u8, &.{ r.cause, "\n", why });
    return failure;
}

/// The refs `git push --porcelain` says were refused, each on a line as git says it to a person:
/// `! [remote rejected] refs/heads/main -> refs/heads/main (pre-receive hook declined)`.
fn refusals(a: std.mem.Allocator, porcelain: []const u8) ![]const u8 {
    var said: std.ArrayList(u8) = .empty;
    var lines = std.mem.tokenizeAny(u8, porcelain, "\r\n");
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "!\t")) continue;
        var fields = std.mem.splitScalar(u8, line, '\t');
        _ = fields.next();
        const refs = fields.next() orelse continue;
        const summary = fields.next() orelse continue;
        const colon = std.mem.findScalar(u8, refs, ':') orelse refs.len;
        const to = if (colon < refs.len) refs[colon + 1 ..] else refs;
        const paren = std.mem.find(u8, summary, " (") orelse summary.len;
        if (said.items.len != 0) try said.append(a, '\n');
        try said.print(a, "! {s} {s} -> {s}{s}", .{ summary[0..paren], refs[0..colon], to, summary[paren..] });
    }
    return said.items;
}

test "a ref the remote refused is said as git says it to a person" {
    const a = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(a);
    defer arena.deinit();
    try std.testing.expectEqualStrings(
        "! [remote rejected] refs/heads/main -> refs/heads/main (pre-receive hook declined)\n" ++
            "! [rejected] refs/tags/v1 -> refs/tags/v1 (already exists)",
        try refusals(arena.allocator(), "To /tmp/origin\n" ++
            "!\trefs/heads/main:refs/heads/main\t[remote rejected] (pre-receive hook declined)\n" ++
            "*\trefs/heads/b:refs/heads/b\t[new branch]\n" ++
            "!\trefs/tags/v1:refs/tags/v1\t[rejected] (already exists)\nDone\n"),
    );
}

/// Whether the output of `git push --porcelain` holds a ref the remote refused as it has commits the
/// push lacks: a line that starts with `!` and a tab, whose summary is `[rejected]` for `fetch first`
/// or `non-fast-forward`, or for `stale info` of a push by force whose lease the remote's branch
/// broke. A fetch is what ends those. Any other refusal, a hook's or a protected branch's
/// (`[remote rejected]`) or a tag the remote has already (`already exists`), is not: the push fails
/// as one of the remote, with git's words, as GitHub Desktop shows it (docs/decisions.md).
pub fn rejected(porcelain: []const u8) bool {
    var lines = std.mem.tokenizeAny(u8, porcelain, "\r\n");
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "!\t")) continue;
        var fields = std.mem.splitScalar(u8, line, '\t');
        _ = fields.next();
        _ = fields.next();
        const summary = fields.next() orelse continue;
        inline for (.{ "fetch first", "non-fast-forward", "stale info" }) |reason| {
            if (std.mem.eql(u8, summary, "[rejected] (" ++ reason ++ ")")) return true;
        }
    }
    return false;
}

test "a push the remote refused for commits it has has a line that says so, and no other refusal does" {
    const expect = std.testing.expect;
    const to = "To /tmp/origin\n";
    try expect(rejected(to ++ "!\trefs/heads/main:refs/heads/main\t[rejected] (fetch first)\nDone\n"));
    try expect(rejected(to ++ "!\trefs/heads/main:refs/heads/main\t[rejected] (non-fast-forward)\nDone\n"));
    try expect(rejected(to ++ "!\trefs/heads/main:refs/heads/main\t[rejected] (stale info)\nDone\n"));
    try expect(!rejected(to ++ "!\trefs/heads/main:refs/heads/main\t[remote rejected] (pre-receive hook declined)\n"));
    try expect(!rejected(to ++ "*\trefs/heads/main:refs/heads/main\t[new branch]\n" ++
        "!\trefs/tags/v1:refs/tags/v1\t[rejected] (already exists)\nDone\n"));
    try expect(!rejected(to ++ "*\trefs/heads/main:refs/heads/main\t[new branch]\nDone\n"));
    try expect(!rejected(""));
}
