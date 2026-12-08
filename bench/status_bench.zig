//! What a read of the status costs against real git with a long history loaded: `zig build
//! bench-status` makes a repository of 10 000 commits, 100 tags and 20 branches, whose branch of
//! a remote is 20 commits behind, in a temporary folder, and deletes it after;
//! `zig build bench-status -- <folder>` reads the repository there instead, and writes nothing to
//! it. `-Doptimize=ReleaseSafe` builds it as the app ships.
//!
//! It times the read of the status `Git.Status` as the app core asks for it after the first one,
//! with the counts it holds and the count of the history known, asking for 50, 500 and 5 000
//! commits of HEAD's history (`StatusRead.commits`, docs/architecture-executors.md). Then it times
//! each command the read runs, alone: those of the history with as many commits, and the one that
//! lists the commits no branch of a remote has also where a remote lacks 9 000 of them.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const core = @import("gitdesk_core");
const exec = core.exec;
const t = exec.t;
const Host = exec.Host;
const Run = exec.git.Run;
const status_of = exec.status;
const refs_of = exec.refs;
const history = exec.history;

/// The commits of the repository made, of which every 100th is tagged.
const total_commits = 10_000;
const tag_every = 100;
const branches = 20;
/// The newest commits of `main` the branch of the remote lacks.
const unpushed = 20;
/// The commits of HEAD's history a read asks for.
const asked = [_]u32{ 50, 500, 5_000 };
/// The runs of each measure, of which the median is printed.
const runs = 11;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = std.heap.smp_allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var buffer: [4096]u8 = undefined;
    var file_writer = Io.File.stdout().writer(io, &buffer);
    const out = &file_writer.interface;

    const env = init.environ_map;
    const tmp = env.get("TMPDIR") orelse "/tmp";
    var random: [8]u8 = undefined;
    io.random(&random);
    const root = try realPath(a, io, try std.fs.path.join(a, &.{ tmp, try a.print("gitdesk-bench-{x}", .{random}) }));
    defer Io.Dir.cwd().deleteTree(io, root) catch {};
    const search_path = env.get("PATH") orelse "/usr/local/bin:/usr/bin:/bin";
    const git_program = try findGit(a, io, search_path) orelse return error.GitNotFound;
    const x = try exec.Executors.create(gpa, io, .{
        .git = git_program,
        .git_environment = .{
            .searchPath = search_path,
            .home = try std.fs.path.join(a, &.{ root, "home" }),
            .xdgConfigHome = try std.fs.path.join(a, &.{ root, "home", ".config" }),
            .noSystemConfig = "1",
            .tempDir = root,
        },
        .state_dir = try std.fs.path.join(a, &.{ root, "state" }),
    });
    defer x.destroy();

    var args = try init.minimal.args.iterateAllocator(a);
    _ = args.skip();
    const repository = if (args.next()) |given|
        try realPath(a, io, given)
    else
        try makeRepository(a, io, x, root);
    const outside: Run = .{ .git = &x.shared.git, .io = io, .arena = a, .cwd = root };
    var r = outside.confined(repository, try x.shared.environments.of(io, repository));

    try out.print("A read of the status of {s}, in ms, the median of {d} runs ({t}).\n", .{
        repository, runs, @import("builtin").mode,
    });
    try out.print("{s}\n", .{std.mem.trimEnd(u8, try r.out(&.{"--version"}), "\n")});
    const count_text = std.mem.trimEnd(u8, try r.out(&history.countArgs("HEAD")), "\n");
    const commits_there = try std.fmt.parseInt(u32, count_text, 10);
    const tags_there = std.mem.count(u8, try r.out(&.{ "for-each-ref", "--format=x", "refs/tags" }), "\n");
    try out.print("{d} commits in HEAD's history, {d} tags\n\n", .{ commits_there, tags_there });
    try out.flush();

    // The first read counts the history and the branches; the app core asks the next with both.
    const first = try readStatus(a, io, x, repository, t.page_size, .{});
    var tips: std.ArrayList(t.TipCount) = .empty;
    for (first.branchCounts) |branch| if (branch.counts) |counts| {
        try tips.append(a, .{ .tip = branch.tip, .counts = counts });
    };
    const counted: t.Counted = .{ .head = first.commits[0].sha, .tips = tips.items };

    try out.print("{s:>8} | {s:>10}\n", .{ "commits", "status" });
    var whole: [asked.len]f64 = undefined;
    for (asked, &whole) |count, *cost| {
        var times: [runs]f64 = undefined;
        for (&times) |*time| {
            const began = Io.Timestamp.now(io, .awake);
            const status = try readStatus(a, io, x, repository, count, counted);
            time.* = ms(began, io);
            std.debug.assert(status.commits.len == @min(count, commits_there));
        }
        cost.* = median(&times);
        try out.print("{d:>8} | {d:>10.1}\n", .{ count, cost.* });
        try out.flush();
    }
    try out.print("5 000 against 50: {d:.1} times\n\n", .{whole[2] / whole[0]});

    try out.print("Each command alone, as the read runs it.\n", .{});
    const fixed = [_]struct { []const u8, []const []const u8 }{
        .{ "status --porcelain=v2", &status_of.status_args },
        .{ "for-each-ref (refs)", try refs_of.refsArgs(a, &.{}) },
        .{ "remote", &status_of.remote_args },
        .{ "rev-parse --git-path", &exec.waiting.operation_args },
        .{ "worktree list", &status_of.worktree_args },
        .{ "config (branches)", &exec.branch_config.branch_remotes_args },
        .{ "rev-list --not --remotes", &history.unpushedArgs("HEAD") },
        .{ "rev-list --count, a new HEAD", &history.countArgs("HEAD") },
        .{ "ahead-behind, a new HEAD", try aheadBehindArgs(a, &r, first.commits[0].sha) },
    };
    for (fixed) |command| try out.print("{s:>28} | {d:>8.1}\n", .{ command[0], try timeCommand(io, &r, command[1]) });

    try out.print("\n{s:>28} | {s:>8} {s:>8} {s:>8}\n", .{ "commits", "50", "500", "5 000" });
    var log_costs: [asked.len]f64 = undefined;
    for (asked, &log_costs) |count, *cost| {
        cost.* = try timeCommand(io, &r, try history.logArgs(a, "HEAD", .{ .limit = count }));
    }
    try out.print("{s:>28} | {d:>8.1} {d:>8.1} {d:>8.1}\n", .{ "log", log_costs[0], log_costs[1], log_costs[2] });

    // As many commits no branch of a remote has as git's walk finds where a remote lacks 9 000.
    if (commits_there > 9_000) {
        const far = &.{ "rev-list", "HEAD", "--not", "HEAD~9000" };
        try out.print("\n{s:>28} | {d:>8.1}\n", .{ "rev-list, 9 000 not pushed", try timeCommand(io, &r, far) });
    }
    try out.flush();
}

/// The status of `repository` as the executor reads it, with `commits` of HEAD's history.
fn readStatus(
    a: Allocator,
    io: Io,
    x: *exec.Executors,
    repository: []const u8,
    commits: u32,
    counted: t.Counted,
) !t.Status {
    const read: t.StatusRead = .{
        .worktree = repository,
        .repository = repository,
        .counted = counted,
        .commits = commits,
    };
    const job = Host.TestJob(.@"Git.Status").create(a, io, read, null);
    for (x.routes) |route| if (route.effect == .@"Git.Status") return job.run(route.executor);
    unreachable;
}

/// The median of `runs` runs of `git <args>`, in ms.
fn timeCommand(io: Io, r: *Run, args: []const []const u8) !f64 {
    var times: [runs]f64 = undefined;
    for (&times) |*time| {
        const began = Io.Timestamp.now(io, .awake);
        // `git config` exits with 1 where no key matches, and costs the same.
        _ = try r.exec(args);
        time.* = ms(began, io);
    }
    return median(&times);
}

/// The command that counts each local branch against `head`, as `refs.countBranches` runs it for
/// a HEAD whose counts the app core doesn't hold.
fn aheadBehindArgs(a: Allocator, r: *Run, head: []const u8) ![]const []const u8 {
    var args: std.ArrayList([]const u8) = .empty;
    const format = try a.print("--format=%(refname)%00%(objectname)%00%(ahead-behind:{s})", .{head});
    try args.appendSlice(a, &.{ "for-each-ref", format });
    const listed = try r.out(&.{ "for-each-ref", "--format=%(refname)", "refs/heads" });
    var lines = std.mem.tokenizeScalar(u8, listed, '\n');
    while (lines.next()) |ref| try args.append(a, ref);
    return args.items;
}

fn ms(began: Io.Timestamp, io: Io) f64 {
    const ns = began.durationTo(Io.Timestamp.now(io, .awake)).nanoseconds;
    return @as(f64, @floatFromInt(ns)) / 1_000_000.0;
}

fn median(times: []f64) f64 {
    std.mem.sort(f64, times, {}, std.sort.asc(f64));
    return times[times.len / 2];
}

/// `path`, made where it isn't there, without the links on the way to it, as git names a folder.
fn realPath(a: Allocator, io: Io, path: []const u8) ![]const u8 {
    const cwd = Io.Dir.cwd();
    try cwd.createDirPath(io, path);
    var dir = try cwd.openDir(io, path, .{});
    defer dir.close(io);
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    return a.dupe(u8, buffer[0..try dir.realPath(io, &buffer)]);
}

/// The first file named `git` in a folder of `search_path` that can be run.
fn findGit(a: Allocator, io: Io, search_path: []const u8) !?[]const u8 {
    var folders = std.mem.tokenizeScalar(u8, search_path, ':');
    while (folders.next()) |folder| {
        if (!std.fs.path.isAbsolute(folder)) continue;
        const file = try std.fs.path.join(a, &.{ folder, "git" });
        Io.Dir.cwd().access(io, file, .{ .execute = true }) catch continue;
        return file;
    }
    return null;
}

/// A repository in `root` of `total_commits` commits on `main`, each of which changes one of 200
/// files, every `tag_every`th tagged, `branches` branches along it, and a remote whose branch
/// lacks the newest `unpushed`, which `main` tracks. git's fast-import makes it.
fn makeRepository(a: Allocator, io: Io, x: *exec.Executors, root: []const u8) ![]const u8 {
    const repository = try std.fs.path.join(a, &.{ root, "repository" });
    var r: Run = .{ .git = &x.shared.git, .io = io, .arena = a, .cwd = root };
    _ = try r.out(&.{ "init", "--quiet", "--initial-branch=main", repository });

    var stream: std.ArrayList(u8) = .empty;
    for (1..total_commits + 1) |i| {
        const time = 1_700_000_000 + i * 60;
        try stream.print(a, "commit refs/heads/main\nmark :{d}\n", .{i});
        try stream.print(a, "author Ada <ada@example.com> {d} +0100\n", .{time});
        try stream.print(a, "committer Ada <ada@example.com> {d} +0100\n", .{time});
        const summary = try a.print("Change {d}: make the thing that was asked for work as it should", .{i});
        try stream.print(a, "data {d}\n{s}\n", .{ summary.len, summary });
        const data = try a.print("{d}\n", .{i});
        try stream.print(a, "M 644 inline f{d}.txt\ndata {d}\n{s}\n", .{ i % 200, data.len, data });
    }
    for (1..total_commits / tag_every + 1) |n| {
        try stream.print(a, "reset refs/tags/v{d}\nfrom :{d}\n\n", .{ n, n * tag_every });
    }
    for (1..branches + 1) |n| {
        try stream.print(a, "reset refs/heads/b{d}\nfrom :{d}\n\n", .{ n, total_commits - n * 37 });
    }
    try stream.print(a, "reset refs/remotes/origin/main\nfrom :{d}\n\n", .{total_commits - unpushed});
    const stream_path = try std.fs.path.join(a, &.{ root, "stream" });
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = stream_path, .data = stream.items });

    var file = try Io.Dir.cwd().openFile(io, stream_path, .{});
    defer file.close(io);
    var child = try std.process.spawn(io, .{
        .argv = &.{ x.shared.git.program, "fast-import", "--quiet" },
        .cwd = .{ .path = repository },
        .environ_map = &x.shared.git.env,
        .stdin = .{ .file = file },
        .stdout = .ignore,
        .stderr = .inherit,
    });
    switch (try child.wait(io)) {
        .exited => |code| if (code != 0) return error.FastImportFailed,
        else => return error.FastImportFailed,
    }
    var in_repository = r.in(repository);
    _ = try in_repository.out(&.{ "reset", "--quiet", "--hard", "main" });
    _ = try in_repository.out(&.{ "remote", "add", "origin", "https://example.invalid/repository.git" });
    _ = try in_repository.out(&.{ "branch", "--quiet", "--set-upstream-to=origin/main", "main" });
    return repository;
}
