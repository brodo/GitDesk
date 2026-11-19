//! A spike against real git for docs/adr/0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md:
//! what a `git am` that stopped leaves, in each way it stops. Whether anything tells a patch that
//! didn't apply from one whose conflicts were all resolved to the branch's side; whether
//! `rebase-apply/final-commit` holds the message of the patch that stopped before it is applied;
//! what `git am --continue` and `git am --skip` do; and what skipping and giving up do to what the
//! user changed after the stop. What git does is compared with tables of what it was seen to do,
//! by git 2.54.0 (Apple Git-157).
//!
//! `git help am` names no file of `rebase-apply`: it says `--continue` commits "the current index
//! file" with the message of the e-mail, and `--skip` skips "the current patch", and nothing of
//! what either does to the working tree. Everything below on the folder and on the working tree is
//! observed, not documented.

const std = @import("std");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const repo_name = "work";
const am_folder = repo_name ++ "/.git/rebase-apply";

/// Changes `a.txt` on the topic branch; on main, the same line differs.
const change_a = "../patches/0001-Change-a-on-topic.patch";
/// Adds `e.txt`: it applies to main.
const add_e = "../patches/0002-Add-e-on-topic.patch";
/// Changes `a.txt` of another repository, whose blobs this one lacks.
const alien = "../foreign/0001-Change-alien-a.patch";

/// The five lines of `a.txt`, with `word` the third.
fn linesWith(comptime word: []const u8) []const u8 {
    return "one\ntwo\n" ++ word ++ "\nfour\nfive\n";
}

/// The way a `git am` stops, with or without `--3way`.
const Stop = enum {
    /// (a) Without `--3way`, a patch whose context doesn't match.
    not_applied,
    /// (b) With `--3way`, a patch that conflicts, left conflicted.
    conflicted,
    /// (c) As (b), the conflict resolved to the branch's side: the index holds what HEAD has.
    resolved_ours,
    /// (d) As (b), resolved to the patch's side.
    resolved_theirs,
    /// (d) As (b), resolved by an edit.
    resolved_edit,
    /// (e) With `--3way`, a patch that names blobs the repository lacks: git falls back and fails.
    blob_lacking,
    /// (f) Without `--3way`, a first patch that applies, then one that stops as (a).
    after_applied,
    /// (f) With `--3way`, a first patch that stopped as (c) and was skipped (continuing is
    /// refused), then one that stops as (e), the way a patch stops as (a) under `--3way`.
    after_skipped,
    /// (f) With `--3way`, a first patch that stopped as (d) and was continued, then one that
    /// stops as (e).
    after_continued,
};

/// Runs `git <args>` in the repository: null if it succeeded, or what git said if it failed.
fn tryGit(s: *Sandbox, args: []const []const u8) !?[]const u8 {
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = try s.path(repo_name),
        .env = &s.harness_env,
    };
    _ = run.out(args) catch |e| switch (e) {
        error.GitFailed => return run.cause,
        else => return e,
    };
    return null;
}

fn trimmed(text: []const u8) []const u8 {
    return std.mem.trimEnd(u8, text, "\n");
}

/// The subject of HEAD's commit.
fn headSubject(s: *Sandbox) ![]const u8 {
    return trimmed(try s.git(repo_name, &.{ "log", "-1", "--format=%s" }));
}

/// The repository `work`, whose main conflicts with the patches of its topic branch in `../patches`,
/// and the patch of another repository in `../foreign`. `o.txt` and `p.txt` are files no patch
/// touches.
fn prepare(s: *Sandbox) !void {
    _ = try s.init(repo_name);
    try s.write(repo_name ++ "/a.txt", linesWith("base"));
    try s.write(repo_name ++ "/o.txt", "o\n");
    try s.write(repo_name ++ "/p.txt", "p\n");
    _ = try s.git(repo_name, &.{ "add", "." });
    _ = try s.git(repo_name, &.{ "commit", "--quiet", "-m", "Add a" });
    _ = try s.git(repo_name, &.{ "switch", "--quiet", "-c", "topic" });
    try s.write(repo_name ++ "/a.txt", linesWith("theirs"));
    _ = try s.git(repo_name, &.{
        "commit", "--quiet", "-a", "-m", "Change a on topic", "-m", "The body, line one.", "-m", "Line two.",
    });
    try s.commitFile(repo_name, "e.txt", "e\n", "Add e on topic");
    _ = try s.git(repo_name, &.{ "format-patch", "--quiet", "-o", "../patches", "HEAD~2" });
    _ = try s.git(repo_name, &.{ "switch", "--quiet", "main" });
    try s.commitFile(repo_name, "a.txt", linesWith("ours"), "Change a on main");

    _ = try s.init("foreign");
    try s.commitFile("foreign", "a.txt", linesWith("alien"), "Add alien a");
    try s.commitFile("foreign", "a.txt", linesWith("alien2"), "Change alien a");
    _ = try s.git("foreign", &.{ "format-patch", "--quiet", "-o", "../foreign", "HEAD~1" });
}

/// Resolves the conflicted `a.txt` to `side`, as a user in a terminal would.
fn take(s: *Sandbox, side: []const u8) !void {
    _ = try s.git(repo_name, &.{ "checkout", "--quiet", side, "--", "a.txt" });
    _ = try s.git(repo_name, &.{ "add", "--", "a.txt" });
}

/// A prepared repository whose `git am` stopped the way `stop`.
fn makeStop(s: *Sandbox, stop: Stop) !void {
    try prepare(s);
    switch (stop) {
        .not_applied => try s.gitFails(repo_name, &.{ "am", "--quiet", change_a }),
        .conflicted, .resolved_ours, .resolved_theirs, .resolved_edit => {
            try s.gitFails(repo_name, &.{ "am", "--quiet", "--3way", change_a });
            switch (stop) {
                .resolved_ours => try take(s, "--ours"),
                .resolved_theirs => try take(s, "--theirs"),
                .resolved_edit => {
                    try s.write(repo_name ++ "/a.txt", linesWith("edited"));
                    _ = try s.git(repo_name, &.{ "add", "--", "a.txt" });
                },
                else => {},
            }
        },
        .blob_lacking => try s.gitFails(repo_name, &.{ "am", "--quiet", "--3way", alien }),
        .after_applied => try s.gitFails(repo_name, &.{ "am", "--quiet", add_e, change_a }),
        .after_skipped, .after_continued => {
            try s.gitFails(repo_name, &.{ "am", "--quiet", "--3way", change_a, alien });
            if (stop == .after_skipped) {
                try take(s, "--ours");
                // Continuing is refused here, as in (c); skipping goes on, and the next one stops.
                try s.gitFails(repo_name, &.{ "am", "--continue" });
                try s.gitFails(repo_name, &.{ "am", "--skip" });
            } else {
                try take(s, "--theirs");
                try s.gitFails(repo_name, &.{ "am", "--continue" });
                try expectEqualStrings("Change a on topic", try headSubject(s));
            }
        },
    }
    try expect(try s.exists(am_folder ++ "/applying"));
}

/// The unmerged entries of `git status --porcelain=v2 -z`, as `XY path`, joined by commas.
fn unmerged(s: *Sandbox) ![]const u8 {
    const out = try s.git(repo_name, &.{ "status", "--porcelain=v2", "-z" });
    var list: std.ArrayList(u8) = .empty;
    var entries = std.mem.splitScalar(u8, out, 0);
    while (entries.next()) |entry| {
        if (!std.mem.startsWith(u8, entry, "u ")) continue;
        // `u XY sub m1 m2 m3 mW h1 h2 h3 path`
        var at: usize = 0;
        for (0..10) |_| at = std.mem.findScalarPos(u8, entry, at, ' ').? + 1;
        if (list.items.len != 0) try list.append(s.arena(), ',');
        try list.print(s.arena(), "{s} {s}", .{ entry[2..4], entry[at..] });
    }
    return dash(list.items);
}

/// Whether `git diff-index --cached --quiet HEAD` says the index holds what HEAD has.
fn indexIsHead(s: *Sandbox) !bool {
    return null == try tryGit(s, &.{ "diff-index", "--cached", "--quiet", "HEAD", "--" });
}

/// The names in `rebase-apply`, sorted, joined by commas.
fn amFiles(s: *Sandbox) ![]const u8 {
    var dir = try std.Io.Dir.cwd().openDir(s.io, try s.path(am_folder), .{ .iterate = true });
    defer dir.close(s.io);
    var names: std.ArrayList([]const u8) = .empty;
    var entries = dir.iterate();
    while (try entries.next(s.io)) |entry| try names.append(s.arena(), try s.arena().dupe(u8, entry.name));
    std.mem.sort([]const u8, names.items, {}, lessThan);
    return std.mem.join(s.arena(), ",", names.items);
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

fn amFile(s: *Sandbox, name: []const u8) ![]const u8 {
    return s.read(try std.fs.path.join(s.arena(), &.{ am_folder, name }));
}

/// The paths `git ls-files --resolve-undo` lists, once each, joined by commas.
fn resolveUndo(s: *Sandbox) ![]const u8 {
    const out = try s.git(repo_name, &.{ "ls-files", "--resolve-undo", "-z" });
    var paths: std.ArrayList(u8) = .empty;
    var last: []const u8 = "";
    var entries = std.mem.splitScalar(u8, out, 0);
    while (entries.next()) |entry| {
        const tab = std.mem.findScalar(u8, entry, '\t') orelse continue;
        const path = entry[tab + 1 ..];
        if (std.mem.eql(u8, path, last)) continue;
        if (paths.items.len != 0) try paths.append(s.arena(), ',');
        try paths.appendSlice(s.arena(), path);
        last = path;
    }
    return dash(paths.items);
}

fn dash(text: []const u8) []const u8 {
    return if (text.len == 0) "-" else text;
}

/// Everything of the repository a command could change: HEAD, the index, the working tree, the
/// conflicts git holds of resolved files, and `rebase-apply` with its place in the series.
fn snapshot(s: *Sandbox) ![]const u8 {
    const waits = try s.exists(am_folder);
    return s.arena().print("{s}|{s}|{s}|{s}|{s}|{s}|{s}", .{
        try s.git(repo_name, &.{ "rev-parse", "HEAD" }),
        try s.git(repo_name, &.{ "ls-files", "--stage" }),
        try s.git(repo_name, &.{ "status", "--porcelain=v2", "--untracked-files=all" }),
        try s.read(repo_name ++ "/a.txt"),
        try resolveUndo(s),
        if (waits) try amFiles(s) else "-",
        if (waits) try amFile(s, "next") else "-",
    });
}

/// What `rebase-apply` holds that is the same at every stop: checks it.
fn expectCommonFiles(s: *Sandbox) !void {
    // `applying` marks a `git am`; it and `apply-opt`, `scissors` and `quoted-cr` are empty.
    for ([_][]const u8{ "applying", "apply-opt", "scissors", "quoted-cr" }) |name| {
        try expectEqualStrings("", try amFile(s, name));
    }
    try expectEqualStrings("f\n", try amFile(s, "sign"));
    try expectEqualStrings("t\n", try amFile(s, "utf8"));
    try expectEqualStrings("f\n", try amFile(s, "keep"));
    try expectEqualStrings("f\n", try amFile(s, "messageid"));
    // The tests run `git am --quiet`.
    try expectEqualStrings("t\n", try amFile(s, "quiet"));
    // The commit HEAD was at when git stopped; `--abort` rewinds only if HEAD is still there.
    try expectEqualStrings(try s.git(repo_name, &.{ "rev-parse", "HEAD" }), try amFile(s, "abort-safety"));
    // The patch that stopped, as a diff, and the message it would be committed with.
    try expect(std.mem.startsWith(u8, try amFile(s, "patch"), "---\n") or
        std.mem.find(u8, try amFile(s, "patch"), "diff --git") != null);
    // `msg` is the body alone; `final-commit` the subject, and the body after a blank line.
    try expect(std.mem.endsWith(u8, try amFile(s, "final-commit"), try amFile(s, "msg")));
}

/// What a stop leaves, as `unmerged:<entries> index:<same|differs> files:<names> threeway:<t|f>
/// at:<next>/<last> subject:<first line of final-commit> resolve-undo:<paths>`.
fn describe(s: *Sandbox) ![]const u8 {
    try expectCommonFiles(s);
    const final = try amFile(s, "final-commit");
    const end = std.mem.findScalar(u8, final, '\n') orelse final.len;
    return s.arena().print("unmerged:{s} index:{s} files:{s} threeway:{s} at:{s}/{s} subject:{s} resolve-undo:{s}", .{
        try unmerged(s),
        if (try indexIsHead(s)) "same" else "differs",
        try amFiles(s),
        trimmed(try amFile(s, "threeway")),
        trimmed(try amFile(s, "next")),
        trimmed(try amFile(s, "last")),
        final[0..end],
        try resolveUndo(s),
    });
}

/// What `git am --continue` or `--skip` did: `ok` or `fails:<why>`, whether it changed nothing
/// (`same`), and after it, `waits` or `over` with HEAD's subject and the third line of `a.txt`.
fn afterCommand(s: *Sandbox, command: []const u8) ![]const u8 {
    const before = try snapshot(s);
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = try s.path(repo_name),
        .env = &s.harness_env,
    };
    // git says why on stderr and stdout both: the hints on the one, the reason on the other.
    const output = try run.exec(&.{ "am", command });
    const failure: ?[]const u8 = if (output.code == 0) null else try s.arena().print("{s}{s}", .{
        output.stdout,
        output.stderr,
    });
    const why: []const u8 = if (failure) |cause|
        if (std.mem.find(u8, cause, "No changes - did you forget to use 'git add'?") != null)
            "fails:no-changes"
        else if (std.mem.find(u8, cause, "You still have unmerged paths in your index.") != null)
            "fails:unmerged"
        else if (std.mem.find(u8, cause, "could not build fake ancestor") != null)
            "fails:next-lacks-blobs"
        else
            cause
    else
        "ok";
    const same = std.mem.eql(u8, before, try snapshot(s));
    const a_file = try s.read(repo_name ++ "/a.txt");
    var a_lines = std.mem.splitScalar(u8, a_file, '\n');
    _ = a_lines.next();
    _ = a_lines.next();
    const a_word = if (std.mem.find(u8, a_file, "<<<<<<<") != null) "markers" else a_lines.next().?;
    return s.arena().print("{s}{s} {s} head:{s} a:{s}", .{
        why,
        if (same) " same" else "",
        if (try s.exists(am_folder)) "waits" else "over",
        trimmed(try s.git(repo_name, &.{ "log", "-1", "--format=%s" })),
        a_word,
    });
}

/// One stop: what it leaves, then in a sandbox each, what continuing and skipping do.
fn observe(stop: Stop) ![]const u8 {
    const gpa = std.testing.allocator;
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);
    {
        const s = try Sandbox.create();
        defer s.destroy();
        try makeStop(s, stop);
        try result.appendSlice(gpa, try describe(s));
        try result.print(gpa, "\n  continue: {s}", .{try afterCommand(s, "--continue")});
    }
    {
        const s = try Sandbox.create();
        defer s.destroy();
        try makeStop(s, stop);
        try result.print(gpa, "\n  skip: {s}", .{try afterCommand(s, "--skip")});
        try result.print(gpa, " resolve-undo:{s}", .{try resolveUndo(s)});
    }
    return result.toOwnedSlice(gpa);
}

/// The files of `rebase-apply` at a single patch's stop, without and with the index of the
/// three-way merge git built for it.
const files_head = "abort-safety,apply-opt,applying,author-script,final-commit,info,keep,last,messageid,msg," ++
    "next,patch,";
const files_one = "0001," ++ files_head ++ "quiet,quoted-cr,scissors,sign,threeway,utf8";
const files_one_merged = "0001," ++ files_head ++ "patch-merge-index,quiet,quoted-cr,scissors,sign,threeway,utf8";
/// The same at the second patch of a series.
const files_two = "0001,0002," ++ files_head ++ "quiet,quoted-cr,scissors,sign,threeway,utf8";
const files_two_merged = "0001,0002," ++ files_head ++ "patch-merge-index,quiet,quoted-cr,scissors,sign,threeway,utf8";

/// What git was seen to do, at each stop.
const seen = [_]struct { Stop, []const u8 }{
    // (a) Nothing conflicted, the index is HEAD's. Continuing is refused and changes nothing;
    // skipping ends the `git am` and leaves main as it was.
    .{ .not_applied, "unmerged:- index:same files:" ++ files_one ++
        " threeway:f at:1/1 subject:Change a on topic resolve-undo:-" ++
        "\n  continue: fails:no-changes same waits head:Change a on main a:ours" ++
        "\n  skip: ok over head:Change a on main a:ours resolve-undo:-" },
    // (b) Continuing is refused with other words; skipping puts the conflicted file back as HEAD
    // has it, without markers.
    .{ .conflicted, "unmerged:UU a.txt index:differs files:" ++ files_one_merged ++
        " threeway:t at:1/1 subject:Change a on topic resolve-undo:-" ++
        "\n  continue: fails:unmerged same waits head:Change a on main a:markers" ++
        "\n  skip: ok over head:Change a on main a:ours resolve-undo:-" },
    // (c) As (a) to `status` and `diff-index`, and continuing is refused with the same words.
    // Surprising: two things differ from (a), `patch-merge-index`, the index of the three-way merge,
    // which is there, and `threeway`; and git holds the conflict of the resolved file. Skipping
    // forgets that conflict.
    .{ .resolved_ours, "unmerged:- index:same files:" ++ files_one_merged ++
        " threeway:t at:1/1 subject:Change a on topic resolve-undo:a.txt" ++
        "\n  continue: fails:no-changes same waits head:Change a on main a:ours" ++
        "\n  skip: ok over head:Change a on main a:ours resolve-undo:-" },
    // (d) The index differs from HEAD: continuing commits the patch, and git keeps the conflict
    // of the resolved file past the commit (ADR 0173). Skipping drops the resolution.
    .{ .resolved_theirs, "unmerged:- index:differs files:" ++ files_one_merged ++
        " threeway:t at:1/1 subject:Change a on topic resolve-undo:a.txt" ++
        "\n  continue: ok over head:Change a on topic a:theirs" ++
        "\n  skip: ok over head:Change a on main a:ours resolve-undo:-" },
    .{ .resolved_edit, "unmerged:- index:differs files:" ++ files_one_merged ++
        " threeway:t at:1/1 subject:Change a on topic resolve-undo:a.txt" ++
        "\n  continue: ok over head:Change a on topic a:edited" ++
        "\n  skip: ok over head:Change a on main a:ours resolve-undo:-" },
    // (e) As (a), but `threeway` is `t`, and no `patch-merge-index`: git could build no merge.
    .{ .blob_lacking, "unmerged:- index:same files:" ++ files_one ++
        " threeway:t at:1/1 subject:Change alien a resolve-undo:-" ++
        "\n  continue: fails:no-changes same waits head:Change a on main a:ours" ++
        "\n  skip: ok over head:Change a on main a:ours resolve-undo:-" },
    // (f) The second patch of a series stops as (a). Skipping it ends the series with the first.
    .{ .after_applied, "unmerged:- index:same files:" ++ files_two ++
        " threeway:f at:2/2 subject:Change a on topic resolve-undo:-" ++
        "\n  continue: fails:no-changes same waits head:Add e on topic a:ours" ++
        "\n  skip: ok over head:Add e on topic a:ours resolve-undo:-" },
    // (f) Surprising: after a first patch stopped as (c) and was skipped, the second, which
    // stopped as (e), has `patch-merge-index`: the first's, left over. Skipping forgot the
    // conflict git held of the first.
    .{ .after_skipped, "unmerged:- index:same files:" ++ files_two_merged ++
        " threeway:t at:2/2 subject:Change alien a resolve-undo:-" ++
        "\n  continue: fails:no-changes same waits head:Change a on main a:ours" ++
        "\n  skip: ok over head:Change a on main a:ours resolve-undo:-" },
    // (f) Surprising: after a first patch stopped as (d) and was continued, the second stopped as
    // (e) with the first's `patch-merge-index` and the conflict git held of the first's file: as
    // (c) in all that this spike reads but `threeway`, which is `t` in both.
    .{ .after_continued, "unmerged:- index:same files:" ++ files_two_merged ++
        " threeway:t at:2/2 subject:Change alien a resolve-undo:a.txt" ++
        "\n  continue: fails:no-changes same waits head:Change a on topic a:theirs" ++
        "\n  skip: ok over head:Change a on topic a:theirs resolve-undo:-" },
};

test "what a git am that stopped leaves, and what continuing and skipping do" {
    var mismatches: usize = 0;
    for (seen) |case| {
        const stop, const expected = case;
        const got = try observe(stop);
        defer std.testing.allocator.free(got);
        if (!std.mem.eql(u8, expected, got)) {
            mismatches += 1;
            std.debug.print("{t}:\nexpected \"{s}\"\n     got \"{s}\"\n", .{ stop, expected, got });
        }
    }
    try expectEqual(0, mismatches);
}

test "nothing a stop leaves tells a patch that didn't apply from one resolved to the branch's side" {
    // What GitDesk could read: the status' conflicts, `diff-index`, the resolve-undo list, and
    // whether `rebase-apply` has `patch-merge-index`. A patch that didn't apply under `--3way`
    // (e, after a series) reads as one resolved to ours (c), and one resolved to ours after a
    // skip reads as one that didn't apply (a, e).
    const Read = struct { Stop, []const u8 };
    var reads: std.ArrayList(Read) = .empty;
    defer {
        for (reads.items) |r| std.testing.allocator.free(r[1]);
        reads.deinit(std.testing.allocator);
    }
    for ([_]Stop{ .not_applied, .resolved_ours, .blob_lacking, .after_skipped, .after_continued }) |stop| {
        const s = try Sandbox.create();
        defer s.destroy();
        try makeStop(s, stop);
        const read = try std.testing.allocator.dupe(u8, try s.arena().print("{s} {s} {s} {s}", .{
            try unmerged(s),
            if (try indexIsHead(s)) "same" else "differs",
            try resolveUndo(s),
            if (try s.exists(am_folder ++ "/patch-merge-index")) "merge-index" else "-",
        }));
        try reads.append(std.testing.allocator, .{ stop, read });
    }
    const not_applied = reads.items[0][1];
    const resolved_ours = reads.items[1][1];
    const blob_lacking = reads.items[2][1];
    const after_skipped = reads.items[3][1];
    const after_continued = reads.items[4][1];
    try expectEqualStrings("- same - -", not_applied);
    try expectEqualStrings("- same a.txt merge-index", resolved_ours);
    try expectEqualStrings(not_applied, blob_lacking);
    // A patch that didn't apply, read as one resolved to ours.
    try expectEqualStrings(resolved_ours, after_continued);
    // And with its merge index alone, as neither.
    try expectEqualStrings("- same - merge-index", after_skipped);
}

/// What `git am --skip` did: `exit:<code> at:<next>` or `over`, and the conflicted files.
fn skipped(s: *Sandbox) ![]const u8 {
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = try s.path(repo_name),
        .env = &s.harness_env,
    };
    const output = try run.exec(&.{ "am", "--skip" });
    const at = if (try s.exists(am_folder)) trimmed(try amFile(s, "next")) else "over";
    return s.arena().print("exit:{d} at:{s} unmerged:{s}", .{ output.code, at, try unmerged(s) });
}

test "a skip whose next patch stops too exits non-zero, and the place is the next patch" {
    // With `--3way`, a first patch that is not applied, as (e); skipped, the next one stops: one
    // that is not applied either, as (e), or one that conflicts, as (b). git exits non-zero, and
    // `next` names the second patch (docs/adr/0187-a-skip-or-a-continue-that-stops-at-the-next-step-has-succeeded.md).
    const cases = [_]struct { []const u8, []const u8 }{
        .{ alien, "exit:128 at:2 unmerged:-" },
        .{ change_a, "exit:128 at:2 unmerged:UU a.txt" },
    };
    for (cases) |case| {
        const second, const expected = case;
        const s = try Sandbox.create();
        defer s.destroy();
        try prepare(s);
        try s.gitFails(repo_name, &.{ "am", "--quiet", "--3way", alien, second });
        try expectEqualStrings("1", trimmed(try amFile(s, "next")));
        try expectEqualStrings(expected, try skipped(s));
    }
}

/// A repository whose `git am` stopped without `--3way` at a patch of `message` that changes
/// `a.txt`; the subject git gives the commit it was made from.
fn stopWithMessage(s: *Sandbox, message: []const []const u8) ![]const u8 {
    try prepare(s);
    _ = try s.git(repo_name, &.{ "switch", "--quiet", "-c", "messages", "main~1" });
    try s.write(repo_name ++ "/a.txt", linesWith("message"));
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(s.arena(), &.{ "commit", "--quiet", "-a" });
    for (message) |paragraph| try args.appendSlice(s.arena(), &.{ "-m", paragraph });
    _ = try s.git(repo_name, args.items);
    const subject = trimmed(try s.git(repo_name, &.{ "log", "-1", "--format=%s" }));
    _ = try s.git(repo_name, &.{ "format-patch", "--quiet", "-o", "../messages", "HEAD~1" });
    _ = try s.git(repo_name, &.{ "switch", "--quiet", "main" });
    var dir = try std.Io.Dir.cwd().openDir(s.io, try s.path("messages"), .{ .iterate = true });
    defer dir.close(s.io);
    var entries = dir.iterate();
    const name = (try entries.next(s.io)).?.name;
    try s.gitFails(repo_name, &.{ "am", "--quiet", try std.fs.path.join(s.arena(), &.{ "../messages", name }) });
    return subject;
}

test "final-commit holds the message of the patch that stopped, before it is applied, its subject first" {
    const cases = [_]struct { []const []const u8, []const u8 }{
        // A subject and a body of two paragraphs: the message as the commit had it.
        .{ &.{ "Change a", "The body, line one.", "Line two." }, "Change a\n\nThe body, line one.\n\nLine two.\n" },
        // No body: the subject alone.
        .{ &.{"Change a"}, "Change a\n" },
        // A first paragraph of two lines: git makes it the subject, one line, in the patch's
        // `Subject:` and in `final-commit`, as `%s` shows the commit's.
        .{ &.{ "First line\nsecond line", "Body." }, "First line second line\n\nBody.\n" },
        // A subject longer than a header line, which format-patch folds: unfolded.
        .{
            &.{"A very long subject line that goes on and on well past the width at which format-patch folds a line"},
            "A very long subject line that goes on and on well past the width at which format-patch folds a line\n",
        },
        // Surprising: a subject that starts with a `[...]` of its own loses it, as `[PATCH]` is
        // stripped (git am without `-k`): the subject is not the one the commit had.
        .{ &.{"[docs] Change a"}, "Change a\n" },
    };
    for (cases) |case| {
        const message, const expected = case;
        const s = try Sandbox.create();
        defer s.destroy();
        const subject = try stopWithMessage(s, message);
        // The patch is not applied: HEAD and the index are main's.
        try expectEqualStrings("Change a on main", trimmed(try s.git(repo_name, &.{ "log", "-1", "--format=%s" })));
        try expect(try indexIsHead(s));
        const final = try amFile(s, "final-commit");
        try expectEqualStrings(expected, final);
        const first = final[0..std.mem.findScalar(u8, final, '\n').?];
        // The first line is the subject `info` holds, the one the commit would get.
        const info = try amFile(s, "info");
        const at = std.mem.find(u8, info, "\nSubject: ").? + "\nSubject: ".len;
        try expectEqualStrings(first, info[at .. at + std.mem.findScalar(u8, info[at..], '\n').?]);
        if (message[0][0] != '[') {
            try expectEqualStrings(subject, first);
        } else {
            try expectEqualStrings("[docs] Change a", subject);
        }
    }
}

/// A change the user makes after the stop.
const Change = enum {
    /// A new file, not added.
    untracked,
    /// `o.txt`, which no patch touches, edited and not added.
    edit_other,
    /// `a.txt`, which the patch changes, edited and not added.
    edit_patched,
    /// A new file, added.
    staged_new,
    /// `p.txt`, which no patch touches, edited and added.
    staged_edit,

    fn file(change: Change) []const u8 {
        return switch (change) {
            .untracked => "u.txt",
            .edit_other => "o.txt",
            .edit_patched => "a.txt",
            .staged_new => "s.txt",
            .staged_edit => "p.txt",
        };
    }
};

/// Makes `change`, then runs `git am <command>`: `<index before> <ok|fails> <kept|absent|head>`,
/// where `head` is the file as HEAD has it, and after it `staged` if the index still has the change.
fn userChange(stop: Stop, change: Change, command: []const u8) ![]const u8 {
    const s = try Sandbox.create();
    defer s.destroy();
    try makeStop(s, stop);
    const file = change.file();
    const sub = try std.fs.path.join(s.arena(), &.{ repo_name, file });
    const mine = "the user's\n";
    try s.write(sub, mine);
    if (change == .staged_new or change == .staged_edit) _ = try s.git(repo_name, &.{ "add", "--", file });
    const index = if (try indexIsHead(s)) "same" else "differs";
    const failure = try tryGit(s, &.{ "am", command });
    const head = try tryGit(s, &.{ "cat-file", "-e", try s.arena().print("HEAD:{s}", .{file}) }) == null;
    const at_head = if (head) try s.git(repo_name, &.{ "show", try s.arena().print("HEAD:{s}", .{file}) }) else "";
    const state: []const u8 = if (!try s.exists(sub))
        "absent"
    else if (std.mem.eql(u8, mine, try s.read(sub)))
        "kept"
    else if (head and std.mem.eql(u8, try s.read(sub), at_head))
        "head"
    else
        "other";
    const staged = try s.git(repo_name, &.{ "diff", "--cached", "--name-only", "--", file });
    return std.testing.allocator.dupe(u8, try s.arena().print("{s} {s} {s}{s}", .{
        index,
        if (failure == null) "ok" else "fails",
        state,
        if (staged.len != 0) " staged" else "",
    }));
}

test "what skipping, giving up and continuing do to what the user changed after the stop" {
    // Surprising: skipping and giving up never refuse, and lose what the user added to the index,
    // a new file from the disk too; an edit not added is kept, but for a file that is conflicted.
    // A change added makes the index differ from HEAD: it is no patch that is not applied.
    const expected = [_]struct { Stop, []const u8, Change, []const u8 }{
        .{ .not_applied, "--skip", .untracked, "same ok kept" },
        .{ .not_applied, "--skip", .edit_other, "same ok kept" },
        .{ .not_applied, "--skip", .edit_patched, "same ok kept" },
        .{ .not_applied, "--skip", .staged_new, "differs ok absent" },
        .{ .not_applied, "--skip", .staged_edit, "differs ok head" },
        .{ .not_applied, "--abort", .untracked, "same ok kept" },
        .{ .not_applied, "--abort", .edit_other, "same ok kept" },
        .{ .not_applied, "--abort", .edit_patched, "same ok kept" },
        .{ .not_applied, "--abort", .staged_new, "differs ok absent" },
        .{ .not_applied, "--abort", .staged_edit, "differs ok head" },
        // Continuing with nothing added is refused and keeps the change; with a change added, it
        // commits it with the patch's message.
        .{ .not_applied, "--continue", .untracked, "same fails kept" },
        .{ .not_applied, "--continue", .edit_other, "same fails kept" },
        .{ .not_applied, "--continue", .edit_patched, "same fails kept" },
        .{ .not_applied, "--continue", .staged_new, "differs ok kept" },
        .{ .not_applied, "--continue", .staged_edit, "differs ok kept" },
        // The conflicted file's edit is lost: it is put back as HEAD has it.
        .{ .conflicted, "--skip", .untracked, "differs ok kept" },
        .{ .conflicted, "--skip", .edit_other, "differs ok kept" },
        .{ .conflicted, "--skip", .edit_patched, "differs ok head" },
        .{ .conflicted, "--skip", .staged_new, "differs ok absent" },
        .{ .conflicted, "--skip", .staged_edit, "differs ok head" },
        .{ .conflicted, "--abort", .untracked, "differs ok kept" },
        .{ .conflicted, "--abort", .edit_other, "differs ok kept" },
        .{ .conflicted, "--abort", .edit_patched, "differs ok head" },
        .{ .conflicted, "--abort", .staged_new, "differs ok absent" },
        .{ .conflicted, "--abort", .staged_edit, "differs ok head" },
        .{ .resolved_ours, "--skip", .untracked, "same ok kept" },
        .{ .resolved_ours, "--skip", .edit_other, "same ok kept" },
        .{ .resolved_ours, "--skip", .edit_patched, "same ok kept" },
        .{ .resolved_ours, "--skip", .staged_new, "differs ok absent" },
        .{ .resolved_ours, "--skip", .staged_edit, "differs ok head" },
    };
    var mismatches: usize = 0;
    for (expected) |case| {
        const stop, const command, const change, const want = case;
        const got = try userChange(stop, change, command);
        defer std.testing.allocator.free(got);
        if (!std.mem.eql(u8, want, got)) {
            mismatches += 1;
            std.debug.print("{t} {s} {t}: expected \"{s}\", got \"{s}\"\n", .{ stop, command, change, want, got });
        }
    }
    try expectEqual(0, mismatches);
}
