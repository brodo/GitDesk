//! gitdesk-sample-repos: builds the five sample repositories that people who don't know GitDesk
//! work their tasks in, and checks in git which of those tasks hold.
//!
//!     gitdesk-sample-repos build <dir> [<sample>]
//!     gitdesk-sample-repos check <dir> [<sample>]
//!
//! Each does so for every sample, or for the one named alone.
//! `build` makes each repository anew under `<dir>`, with fixed authors, committers and dates,
//! so that two builds give the same commits, refs and status, and writes the tasks of each to
//! `<dir>/tasks/<name>.md`. The checks are here alone, apart from the tasks, so that who works
//! the tasks can't read what is checked. `zig build sample-repos -- <dir>` and
//! `zig build sample-check -- <dir>` run it (docs/architecture-testing.md, "Sample repositories").

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Environ = std.process.Environ;

const pantry = @import("pantry.zig");
const trailmap = @import("trailmap.zig");
const ledger = @import("ledger.zig");
const kitchen_notes = @import("kitchen_notes.zig");
const kettle = @import("kettle.zig");

const usage =
    \\usage: gitdesk-sample-repos build <dir> [pantry|trailmap|ledger|kitchen-notes|kettle]
    \\       gitdesk-sample-repos check <dir> [pantry|trailmap|ledger|kitchen-notes|kettle]
    \\
;

/// A repository of the samples: how it is built, its tasks, and a check of each.
pub const Sample = struct {
    name: []const u8,
    /// The tasks, as the person who works them reads them.
    tasks: []const u8,
    build: *const fn (r: *Repo) anyerror!void,
    checks: [5]Check,
};

pub const Check = struct {
    /// What holds once the task is done, in a few words, for the report of the checks.
    label: []const u8,
    holds: *const fn (r: *Repo) anyerror!bool,
};

const samples = [_]Sample{ pantry.sample, trailmap.sample, ledger.sample, kitchen_notes.sample, kettle.sample };

/// The people who author the commits and the issues.
pub const Person = struct {
    name: []const u8,
    email: []const u8,

    pub const mara: Person = .{ .name = "Mara Jensen", .email = "mara.jensen@example.org" };
    pub const tomas: Person = .{ .name = "Tomás Ortega", .email = "tomas.ortega@example.org" };
    pub const priya: Person = .{ .name = "Priya Raman", .email = "priya.raman@example.org" };
    pub const lukas: Person = .{ .name = "Lukas Brandt", .email = "lukas.brandt@example.org" };
    pub const aiko: Person = .{ .name = "Aiko Sato", .email = "aiko.sato@example.org" };
};

/// 2026-09-01 09:00 in Central Europe, when the first commit of every sample is made.
const first_commit_time: i64 = 1788246000;

/// A repository being built or checked: git run in its folder, its files read and written.
pub const Repo = struct {
    arena: Allocator,
    io: Io,
    /// The folder the samples are built in.
    root: []const u8,
    /// The repository's folder, absolute.
    path: []const u8,
    env: *Environ.Map,
    /// The time of the next commit, in seconds since 1970.
    clock: i64 = first_commit_time,

    /// The repository at `sub` of the samples' folder, with the same environment.
    pub fn other(r: *Repo, sub: []const u8) !Repo {
        return .{ .arena = r.arena, .io = r.io, .root = r.root, .path = try r.under(sub), .env = r.env };
    }

    /// The absolute path of `sub` in the samples' folder.
    pub fn under(r: *Repo, sub: []const u8) ![]const u8 {
        return std.fs.path.join(r.arena, &.{ r.root, sub });
    }

    /// Deletes the folder at `sub` of the samples' folder, where there is one.
    pub fn deleteUnder(r: *Repo, sub: []const u8) !void {
        var dir = try Io.Dir.cwd().openDir(r.io, r.root, .{});
        defer dir.close(r.io);
        try dir.deleteTree(r.io, sub);
    }

    pub fn write(r: *Repo, sub: []const u8, data: []const u8) !void {
        var dir = try Io.Dir.cwd().openDir(r.io, r.path, .{});
        defer dir.close(r.io);
        if (std.fs.path.dirname(sub)) |parent| try dir.createDirPath(r.io, parent);
        try dir.writeFile(r.io, .{ .sub_path = sub, .data = data });
    }

    pub fn delete(r: *Repo, sub: []const u8) !void {
        var dir = try Io.Dir.cwd().openDir(r.io, r.path, .{});
        defer dir.close(r.io);
        try dir.deleteFile(r.io, sub);
    }

    /// The file of the working tree at `sub`, null where there is none.
    pub fn read(r: *Repo, sub: []const u8) !?[]const u8 {
        var dir = try Io.Dir.cwd().openDir(r.io, r.path, .{});
        defer dir.close(r.io);
        return dir.readFileAlloc(r.io, sub, r.arena, .unlimited) catch |err| switch (err) {
            error.FileNotFound => null,
            else => err,
        };
    }

    /// What `git <args>` printed, without the line break at its end, or null where it failed.
    pub fn tryGit(r: *Repo, args: []const []const u8) !?[]const u8 {
        return std.mem.trimEnd(u8, try r.output(args) orelse return null, "\n");
    }

    /// What `git <args>` printed, as it printed it, or null where it failed.
    fn output(r: *Repo, args: []const []const u8) !?[]const u8 {
        const argv = try std.mem.concat(r.arena, []const u8, &.{ &.{"git"}, args });
        const result = try std.process.run(r.arena, r.io, .{
            .argv = argv,
            .cwd = .{ .path = r.path },
            .environ_map = r.env,
        });
        if (!result.term.success()) return null;
        return result.stdout;
    }

    /// What `git <args>` printed; it fails with what git said where git failed.
    pub fn git(r: *Repo, args: []const []const u8) ![]const u8 {
        const argv = try std.mem.concat(r.arena, []const u8, &.{ &.{"git"}, args });
        const result = try std.process.run(r.arena, r.io, .{
            .argv = argv,
            .cwd = .{ .path = r.path },
            .environ_map = r.env,
        });
        if (!result.term.success()) {
            std.debug.print("in {s}: git {s} failed:\n{s}{s}\n", .{
                r.path,
                try std.mem.join(r.arena, " ", args),
                result.stdout,
                result.stderr,
            });
            return error.GitFailed;
        }
        return std.mem.trimEnd(u8, result.stdout, "\n");
    }

    /// Runs `git <args>`, which is to fail, as a merge that conflicts does.
    pub fn gitFails(r: *Repo, args: []const []const u8) !void {
        if (try r.tryGit(args) != null) {
            std.debug.print("in {s}: git {s} was to fail\n", .{ r.path, try std.mem.join(r.arena, " ", args) });
            return error.GitDidNotFail;
        }
    }

    /// Makes `who` the author and committer of what git writes next, `minutes` after the last.
    pub fn as(r: *Repo, who: Person, minutes: i64) !void {
        r.clock += minutes * 60;
        const date = try std.fmt.allocPrint(r.arena, "{d} +0200", .{r.clock});
        try r.env.put("GIT_AUTHOR_NAME", who.name);
        try r.env.put("GIT_AUTHOR_EMAIL", who.email);
        try r.env.put("GIT_AUTHOR_DATE", date);
        try r.env.put("GIT_COMMITTER_NAME", who.name);
        try r.env.put("GIT_COMMITTER_EMAIL", who.email);
        try r.env.put("GIT_COMMITTER_DATE", date);
    }

    /// Commits all that changed, as `who`, `minutes` after the last commit.
    pub fn commit(r: *Repo, who: Person, minutes: i64, message: []const u8) !void {
        try r.as(who, minutes);
        _ = try r.git(&.{ "add", "--all" });
        _ = try r.git(&.{ "commit", "--quiet", "--message", message });
    }

    /// Writes the files and commits them.
    pub fn commitFiles(r: *Repo, who: Person, minutes: i64, message: []const u8, files: []const File) !void {
        for (files) |file| try r.write(file.path, file.data);
        try r.commit(who, minutes, message);
    }

    /// Creates an issue with `git issue create <args>` and gives it an id made from `seed`, in
    /// place of the random one `git issue` gives, so that two builds write the same refs.
    /// Returns the id.
    pub fn createIssue(r: *Repo, who: Person, new: NewIssue) ![]const u8 {
        try r.as(who, 37);
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(r.arena, &.{ "--label", new.label });
        if (new.milestone) |id| try args.appendSlice(r.arena, &.{ "--milestone-id", id });
        if (new.parent) |id| try args.appendSlice(r.arena, &.{ "--parent", id });
        for (new.description) |paragraph| try args.appendSlice(r.arena, &.{ "--message", paragraph });
        try args.append(r.arena, new.title);
        return r.fixId("refs/issues/", new.title, &.{ "issue", "create" }, args.items);
    }

    /// Creates a milestone named `name`, with an id made from its name.
    pub fn createMilestone(r: *Repo, who: Person, name: []const u8, description: []const u8) ![]const u8 {
        try r.as(who, 11);
        const command: []const []const u8 = &.{ "issue", "milestone", "create" };
        return r.fixId("refs/milestones/", name, command, &.{ "--description", description, name });
    }

    fn fixId(
        r: *Repo,
        prefix: []const u8,
        seed: []const u8,
        command: []const []const u8,
        args: []const []const u8,
    ) ![]const u8 {
        const before = try r.git(&.{ "for-each-ref", "--format=%(refname)", prefix });
        _ = try r.git(try std.mem.concat(r.arena, []const u8, &.{ command, args }));
        const after = try r.git(&.{ "for-each-ref", "--format=%(refname)", prefix });
        var made: ?[]const u8 = null;
        var refs = std.mem.tokenizeScalar(u8, after, '\n');
        while (refs.next()) |ref| {
            if (std.mem.indexOf(u8, before, ref) == null) made = ref;
        }
        const ref = made orelse return error.NoRefMade;
        const id = try uuid(r.arena, seed);
        const fixed = try std.mem.concat(r.arena, u8, &.{ prefix, id });
        _ = try r.git(&.{ "update-ref", fixed, ref });
        _ = try r.git(&.{ "update-ref", "-d", ref });
        return id;
    }

    // What the checks read.

    /// The commit `rev` names, or null where it names none.
    pub fn commitOf(r: *Repo, rev: []const u8) !?[]const u8 {
        const commit_rev = try std.mem.concat(r.arena, u8, &.{ rev, "^{commit}" });
        return r.tryGit(&.{ "rev-parse", "--verify", "--quiet", commit_rev });
    }

    /// The commits `rev` reaches, newest first.
    pub fn commits(r: *Repo, rev: []const u8) ![]const []const u8 {
        return lines(r.arena, try r.tryGit(&.{ "rev-list", rev }) orelse "");
    }

    /// The commit `rev` reaches whose subject is `wanted`, the newest where there are more.
    pub fn findCommit(r: *Repo, rev: []const u8, wanted: []const u8) !?[]const u8 {
        const log = try r.tryGit(&.{ "log", "--format=%H %s", rev }) orelse return null;
        var it = std.mem.tokenizeScalar(u8, log, '\n');
        while (it.next()) |line| {
            if (line.len > 41 and std.mem.eql(u8, line[41..], wanted)) return line[0..40];
        }
        return null;
    }

    pub fn subject(r: *Repo, commit_id: []const u8) ![]const u8 {
        return r.git(&.{ "log", "-1", "--format=%s", commit_id });
    }

    /// The files a commit changed against its first parent, or of its tree for a root commit.
    pub fn changedIn(r: *Repo, commit_id: []const u8) ![]const []const u8 {
        return lines(r.arena, try r.git(&.{
            "diff-tree", "--root", "--no-commit-id", "--name-only", "-r", "--first-parent", commit_id,
        }));
    }

    /// Whether `commit_id` changed `paths` and no other file.
    pub fn changedOnly(r: *Repo, commit_id: []const u8, paths: []const []const u8) !bool {
        const changed = try r.changedIn(commit_id);
        if (changed.len != paths.len) return false;
        for (paths) |path| {
            for (changed) |c| {
                if (std.mem.eql(u8, c, path)) break;
            } else return false;
        }
        return true;
    }

    /// The file at `path` in `rev`, null where it has none.
    pub fn fileAt(r: *Repo, rev: []const u8, path: []const u8) !?[]const u8 {
        return r.output(&.{ "show", try std.mem.concat(r.arena, u8, &.{ rev, ":", path }) });
    }

    pub fn isAncestor(r: *Repo, ancestor: []const u8, of: []const u8) !bool {
        return try r.tryGit(&.{ "merge-base", "--is-ancestor", ancestor, of }) != null;
    }

    /// The lines `git status --porcelain` prints.
    pub fn status(r: *Repo) ![]const []const u8 {
        return lines(r.arena, try r.git(&.{ "status", "--porcelain" }));
    }

    /// The issues `git issue ls --all --json` lists.
    pub fn issues(r: *Repo) ![]const std.json.Value {
        const text = try r.git(&.{ "issue", "ls", "--all", "--json" });
        const value = try std.json.parseFromSliceLeaky(std.json.Value, r.arena, text, .{});
        return value.array.items;
    }

    /// The issue whose title holds `words`, ignoring case.
    pub fn issue(r: *Repo, words: []const u8) !?std.json.ObjectMap {
        for (try r.issues()) |item| {
            const title = item.object.get("title").?.string;
            if (std.ascii.findIgnoreCase(title, words) != null) return item.object;
        }
        return null;
    }
};

pub const File = struct { path: []const u8, data: []const u8 };

pub const NewIssue = struct {
    title: []const u8,
    label: []const u8,
    milestone: ?[]const u8 = null,
    parent: ?[]const u8 = null,
    description: []const []const u8,
};

/// The string `key` of an issue's JSON, null where it is null or missing.
pub fn field(object: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const value = object.get(key) orelse return null;
    return switch (value) {
        .string => |s| s,
        else => null,
    };
}

pub fn contains(haystack: ?[]const u8, needle: []const u8) bool {
    return std.mem.indexOf(u8, haystack orelse return false, needle) != null;
}

fn lines(arena: Allocator, text: []const u8) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var it = std.mem.tokenizeScalar(u8, text, '\n');
    while (it.next()) |line| try list.append(arena, line);
    return list.items;
}

/// An id in the form of a random UUID, made from `seed`.
fn uuid(arena: Allocator, seed: []const u8) ![]const u8 {
    var digest: [std.crypto.hash.Sha1.digest_length]u8 = undefined;
    std.crypto.hash.Sha1.hash(seed, &digest, .{});
    const hex = std.fmt.bytesToHex(digest[0..16], .lower);
    return std.fmt.allocPrint(arena, "{s}-{s}-4{s}-8{s}-{s}", .{
        hex[0..8], hex[8..12], hex[13..16], hex[17..20], hex[20..32],
    });
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 3 and args.len != 4) {
        std.debug.print(usage, .{});
        return 2;
    }
    const building = std.mem.eql(u8, args[1], "build");
    if (!building and !std.mem.eql(u8, args[1], "check")) {
        std.debug.print(usage, .{});
        return 2;
    }
    // Every sample, or the one named.
    const chosen: []const Sample = if (args.len == 3) &samples else for (&samples) |*sample| {
        if (std.mem.eql(u8, sample.name, args[3])) break sample[0..1];
    } else {
        std.debug.print("gitdesk-sample-repos: no sample {s}\n" ++ usage, .{args[3]});
        return 2;
    };
    const cwd = Io.Dir.cwd();
    if (building) try cwd.createDirPath(io, args[2]);
    var dir = cwd.openDir(io, args[2], .{}) catch |err| {
        std.debug.print("gitdesk-sample-repos: can't open {s}: {t}\n", .{ args[2], err });
        return 1;
    };
    defer dir.close(io);
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const root = try arena.dupe(u8, buffer[0..try dir.realPath(io, &buffer)]);

    var env = Environ.Map.init(arena);
    try env.put("PATH", init.environ_map.get("PATH") orelse "/usr/local/bin:/usr/bin:/bin");
    try env.put("LC_ALL", "C");
    if (building) {
        // The samples are no repository's files: in one, git would see them as its own.
        var probe: Repo = .{ .arena = arena, .io = io, .root = root, .path = root, .env = &env };
        if (try probe.tryGit(&.{ "rev-parse", "--show-toplevel" })) |top| {
            std.debug.print("gitdesk-sample-repos: {s} is in the repository {s}; name a folder outside it\n", .{
                root,
                top,
            });
            return 1;
        }
        // git reads a config of the build's alone, none of the person's or the machine's.
        const home = try std.fs.path.join(arena, &.{ root, ".build-home" });
        try dir.deleteTree(io, ".build-home");
        try dir.createDirPath(io, ".build-home");
        try dir.writeFile(io, .{ .sub_path = ".build-home/gitconfig", .data = build_config });
        try env.put("HOME", home);
        try env.put("XDG_CONFIG_HOME", home);
        try env.put("GIT_CONFIG_GLOBAL", try std.fs.path.join(arena, &.{ home, "gitconfig" }));
        try env.put("GIT_CONFIG_NOSYSTEM", "1");
    } else if (init.environ_map.get("HOME")) |home| try env.put("HOME", home);

    var stdout_buffer: [4096]u8 = undefined;
    var stdout = Io.File.stdout().writer(io, &stdout_buffer);
    const out = &stdout.interface;

    if (building) {
        try dir.createDirPath(io, "tasks");
        for (chosen) |sample| {
            try dir.deleteTree(io, sample.name);
            try dir.createDirPath(io, sample.name);
            var repo: Repo = .{
                .arena = arena,
                .io = io,
                .root = root,
                .path = try std.fs.path.join(arena, &.{ root, sample.name }),
                .env = &env,
            };
            try sample.build(&repo);
            const tasks = try std.mem.concat(arena, u8, &.{ "tasks/", sample.name, ".md" });
            try dir.writeFile(io, .{ .sub_path = tasks, .data = sample.tasks });
            try out.print("{s}: built, its tasks in {s}/{s}\n", .{ sample.name, root, tasks });
            try out.flush();
        }
        try dir.deleteTree(io, ".build-home");
        return 0;
    }

    var held: usize = 0;
    for (chosen) |sample| {
        try out.print("{s}\n", .{sample.name});
        var repo: Repo = .{
            .arena = arena,
            .io = io,
            .root = root,
            .path = try std.fs.path.join(arena, &.{ root, sample.name }),
            .env = &env,
        };
        for (sample.checks, 1..) |check, number| {
            const holds = check.holds(&repo) catch |err| blk: {
                try out.print("  {d} can't be checked: {t}\n", .{ number, err });
                break :blk false;
            };
            if (holds) held += 1;
            const verdict = if (holds) "holds        " else "does not hold";
            try out.print("  {d} {s}  {s}\n", .{ number, verdict, check.label });
        }
    }
    try out.print("{d} of {d} tasks hold\n", .{ held, chosen.len * 5 });
    try out.flush();
    return 0;
}

const build_config =
    \\[init]
    \\defaultBranch = main
    \\[core]
    \\autocrlf = false
    \\[advice]
    \\detachedHead = false
    \\[merge]
    \\conflictStyle = merge
    \\[commit]
    \\gpgSign = false
    \\[tag]
    \\gpgSign = false
    \\
;
